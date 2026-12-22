-- Staging-only account-deletion safety gate.
-- This migration is intentionally additive: it does not delete customer data or deploy itself.
create schema if not exists appora_private;
revoke all on schema appora_private from public, anon, authenticated;
grant usage on schema appora_private to service_role;

create table if not exists appora_private.account_deletion_requests (
  user_id uuid primary key references auth.users(id) on delete cascade,
  request_id uuid not null unique default gen_random_uuid(),
  status text not null default 'requested'
    check (status in ('requested','processing','completed','failed')),
  requested_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  completed_at timestamptz,
  last_error_code text
);
alter table appora_private.account_deletion_requests enable row level security;
revoke all on appora_private.account_deletion_requests from public, anon, authenticated;
grant select, insert, update, delete on appora_private.account_deletion_requests to service_role;

create or replace function appora_private.is_account_deletion_pending(p_user_id uuid)
returns boolean
language sql volatile security definer set search_path = ''
as $$
  select exists (
    select 1 from appora_private.account_deletion_requests r
    where r.user_id = p_user_id and r.status in ('requested','processing')
  );
$$;

create or replace function appora_private.request_account_deletion(p_user_id uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare v_request appora_private.account_deletion_requests%rowtype;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null then raise exception 'invalid_user'; end if;

  -- Serialize the request with job creation and all guarded writes.
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into v_request
    from appora_private.account_deletion_requests
   where user_id = p_user_id
   for update;
  if found then
    if v_request.status in ('requested','processing') then
      return jsonb_build_object('ok',true,'duplicate',true,'request_id',v_request.request_id,'status',v_request.status);
    end if;
    if v_request.status = 'completed' then
      return jsonb_build_object('ok',true,'duplicate',true,'request_id',v_request.request_id,'status','completed');
    end if;
    update appora_private.account_deletion_requests
       set request_id = gen_random_uuid(), status = 'requested',
           requested_at = now(), updated_at = now(), completed_at = null, last_error_code = null
     where user_id = p_user_id
     returning * into v_request;
  else
    insert into appora_private.account_deletion_requests(user_id)
    values (p_user_id) returning * into v_request;
  end if;
  return jsonb_build_object('ok',true,'duplicate',false,'request_id',v_request.request_id,'status',v_request.status);
end;
$$;

create or replace function public.appora_is_account_deletion_pending(p_user_id uuid)
returns boolean
language sql security definer set search_path = ''
as $$ select appora_private.is_account_deletion_pending(p_user_id); $$;

create or replace function public.appora_request_account_deletion(p_user_id uuid)
returns jsonb
language sql security definer set search_path = ''
as $$ select appora_private.request_account_deletion(p_user_id); $$;

revoke all on function appora_private.is_account_deletion_pending(uuid) from public, anon, authenticated;
revoke all on function appora_private.request_account_deletion(uuid) from public, anon, authenticated;
revoke all on function public.appora_is_account_deletion_pending(uuid) from public, anon, authenticated;
revoke all on function public.appora_request_account_deletion(uuid) from public, anon, authenticated;
grant execute on function appora_private.is_account_deletion_pending(uuid) to service_role;
grant execute on function appora_private.request_account_deletion(uuid) to service_role;
grant execute on function public.appora_is_account_deletion_pending(uuid) to service_role;
grant execute on function public.appora_request_account_deletion(uuid) to service_role;

-- A common write guard closes the race between a deletion request and job creation.
-- It intentionally blocks INSERT/UPDATE, but allows DELETE so the deletion worker can clean up.
create or replace function appora_private.guard_account_deletion_write()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare v_user_id uuid;
begin
  v_user_id := nullif(to_jsonb(new)->>'user_id','')::uuid;
  if v_user_id is null then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));
  if appora_private.is_account_deletion_pending(v_user_id) then
    raise exception using errcode = '55000', message = 'account_deletion_in_progress';
  end if;
  return new;
end;
$$;
revoke all on function appora_private.guard_account_deletion_write() from public, anon, authenticated;
grant execute on function appora_private.guard_account_deletion_write() to service_role;

drop trigger if exists guard_account_deletion_user_apps on public.user_apps;
create trigger guard_account_deletion_user_apps
before insert or update on public.user_apps
for each row execute function appora_private.guard_account_deletion_write();

drop trigger if exists guard_account_deletion_ai_generation_jobs on public.ai_generation_jobs;
create trigger guard_account_deletion_ai_generation_jobs
before insert or update on public.ai_generation_jobs
for each row execute function appora_private.guard_account_deletion_write();

drop trigger if exists guard_account_deletion_ai_edit_jobs on public.ai_edit_jobs;
create trigger guard_account_deletion_ai_edit_jobs
before insert or update on public.ai_edit_jobs
for each row execute function appora_private.guard_account_deletion_write();

drop trigger if exists guard_account_deletion_apk_build_jobs on public.apk_build_jobs;
create trigger guard_account_deletion_apk_build_jobs
before insert or update on public.apk_build_jobs
for each row execute function appora_private.guard_account_deletion_write();

drop trigger if exists guard_account_deletion_app_data on public.appora_app_data;
create trigger guard_account_deletion_app_data
before insert or update on public.appora_app_data
for each row execute function appora_private.guard_account_deletion_write();


-- Extend the write gate to remaining customer-owned mutable records.
-- Payment orders and billing subscriptions are deliberately excluded so verified
-- payment-provider reconciliation can finish and legal/accounting evidence is retained.
do $$
declare t record;
begin
  for t in
    select * from (values
      ('public','ai_usage_events'),
      ('public','app_notifications'),
      ('public','customer_profiles'),
      ('public','support_messages'),
      ('appora_private','ai_credit_reservations'),
      ('appora_private','ai_edit_failure_limits'),
      ('appora_private','credit_accounts'),
      ('appora_private','credit_grants'),
      ('appora_private','credit_ledger')
    ) as x(schema_name, table_name)
  loop
    execute format('drop trigger if exists guard_account_deletion_write on %I.%I', t.schema_name, t.table_name);
    execute format(
      'create trigger guard_account_deletion_write before insert or update on %I.%I for each row execute function appora_private.guard_account_deletion_write()',
      t.schema_name, t.table_name
    );
  end loop;
end;
$$;
