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


-- Final database cleanup is deliberately separate from Auth deletion and Storage removal.
-- It refuses to proceed when payment evidence or active jobs still exist.
create or replace function appora_private.cleanup_account_deletion_data(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_active_count integer;
  v_payment_count integer;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null then raise exception 'invalid_user'; end if;

  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  if not exists (
    select 1 from appora_private.account_deletion_requests r
    where r.user_id = p_user_id and r.status = 'processing'
  ) then
    raise exception 'account_deletion_not_processing';
  end if;

  select count(*) into v_payment_count
  from public.payment_orders where user_id = p_user_id;
  if v_payment_count > 0 then raise exception 'payment_retention_review_required'; end if;

  select
    (select count(*) from public.ai_generation_jobs
      where user_id=p_user_id and status not in ('succeeded','failed')) +
    (select count(*) from public.ai_edit_jobs
      where user_id=p_user_id and status not in ('succeeded','failed')) +
    (select count(*) from public.apk_build_jobs
      where user_id=p_user_id and status not in ('completed','failed'))
  into v_active_count;
  if v_active_count > 0 then raise exception 'active_jobs_pending'; end if;

  -- These two private tables have user_id but no Auth FK; delete explicitly.
  delete from appora_private.ai_credit_reservations where user_id=p_user_id;
  delete from appora_private.ai_edit_failure_limits where user_id=p_user_id;

  -- Remove user-linked financial entitlements/credits only when no payment order
  -- remains. Payment-bearing accounts are held for the reviewed retention path.
  delete from appora_private.app_entitlements where user_id=p_user_id;
  delete from appora_private.billing_subscriptions where user_id=p_user_id;
  delete from appora_private.credit_ledger where user_id=p_user_id;
  delete from appora_private.credit_grants where user_id=p_user_id;
  delete from appora_private.credit_accounts where user_id=p_user_id;

  delete from public.ai_edit_jobs where user_id=p_user_id;
  delete from public.ai_generation_jobs where user_id=p_user_id;
  delete from public.apk_build_jobs where user_id=p_user_id;
  delete from public.ai_usage_events where user_id=p_user_id;
  delete from public.support_messages where user_id=p_user_id;
  delete from public.app_notifications where user_id=p_user_id;
  delete from public.customer_profiles where user_id=p_user_id;
  delete from public.appora_app_data where user_id=p_user_id;
  delete from public.user_apps where user_id=p_user_id;

  return jsonb_build_object('ok',true,'status','database_rows_cleaned');
end;
$$;

create or replace function public.appora_cleanup_account_deletion_data(p_user_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$ select appora_private.cleanup_account_deletion_data(p_user_id); $$;

revoke all on function appora_private.cleanup_account_deletion_data(uuid) from public, anon, authenticated;
revoke all on function public.appora_cleanup_account_deletion_data(uuid) from public, anon, authenticated;
grant execute on function appora_private.cleanup_account_deletion_data(uuid) to service_role;
grant execute on function public.appora_cleanup_account_deletion_data(uuid) to service_role;


create or replace function appora_private.get_account_deletion_request(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v appora_private.account_deletion_requests%rowtype;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  select * into v from appora_private.account_deletion_requests where request_id=p_request_id;
  if not found then return jsonb_build_object('ok',false,'reason','request_not_found'); end if;
  return jsonb_build_object('ok',true,'user_id',v.user_id,'status',v.status,'request_id',v.request_id);
end;
$$;

create or replace function public.appora_get_account_deletion_request(p_request_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$ select appora_private.get_account_deletion_request(p_request_id); $$;

create or replace function appora_private.update_account_deletion_request(
  p_request_id uuid, p_status text, p_error_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v appora_private.account_deletion_requests%rowtype;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  if p_status not in ('requested','processing','failed') then raise exception 'invalid_deletion_status'; end if;
  update appora_private.account_deletion_requests
     set status=p_status, updated_at=now(), last_error_code=left(p_error_code,80),
         completed_at=null
   where request_id=p_request_id
   returning * into v;
  if not found then return jsonb_build_object('ok',false,'reason','request_not_found'); end if;
  return jsonb_build_object('ok',true,'status',v.status,'request_id',v.request_id);
end;
$$;

create or replace function public.appora_update_account_deletion_request(
  p_request_id uuid, p_status text, p_error_code text default null
)
returns jsonb
language sql
security definer
set search_path = ''
as $$ select appora_private.update_account_deletion_request($1,$2,$3); $$;

revoke all on function appora_private.get_account_deletion_request(uuid) from public, anon, authenticated;
revoke all on function public.appora_get_account_deletion_request(uuid) from public, anon, authenticated;
revoke all on function appora_private.update_account_deletion_request(uuid,text,text) from public, anon, authenticated;
revoke all on function public.appora_update_account_deletion_request(uuid,text,text) from public, anon, authenticated;
grant execute on function appora_private.get_account_deletion_request(uuid) to service_role;
grant execute on function public.appora_get_account_deletion_request(uuid) to service_role;
grant execute on function appora_private.update_account_deletion_request(uuid,text,text) to service_role;
grant execute on function public.appora_update_account_deletion_request(uuid,text,text) to service_role;


create or replace function appora_private.claim_account_deletion_request(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v appora_private.account_deletion_requests%rowtype;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  update appora_private.account_deletion_requests
     set status='processing', updated_at=now(), last_error_code=null
   where request_id=p_request_id
     and (status='requested' or (status='processing' and updated_at < now()-interval '5 minutes'))
   returning * into v;
  if not found then
    select * into v from appora_private.account_deletion_requests where request_id=p_request_id;
    if not found then return jsonb_build_object('ok',false,'reason','request_not_found'); end if;
    return jsonb_build_object('ok',false,'reason','already_processing','status',v.status);
  end if;
  return jsonb_build_object('ok',true,'user_id',v.user_id,'status',v.status,'request_id',v.request_id);
end;
$$;

create or replace function public.appora_claim_account_deletion_request(p_request_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$ select appora_private.claim_account_deletion_request($1); $$;

revoke all on function appora_private.claim_account_deletion_request(uuid) from public, anon, authenticated;
revoke all on function public.appora_claim_account_deletion_request(uuid) from public, anon, authenticated;
grant execute on function appora_private.claim_account_deletion_request(uuid) to service_role;
grant execute on function public.appora_claim_account_deletion_request(uuid) to service_role;


-- Retain a short-lived, non-profile tombstone until the maximum Auth session
-- lifetime has passed. This prevents still-valid JWTs from recreating user data
-- or uploading new customer-app objects after Auth deletion.
create table if not exists appora_private.account_deletion_tombstones (
  user_id uuid primary key,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
alter table appora_private.account_deletion_tombstones enable row level security;
revoke all on appora_private.account_deletion_tombstones from public, anon, authenticated, service_role;
grant usage on schema appora_private to service_role;

create or replace function appora_private.mark_account_deletion_tombstone(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_expiry timestamptz;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  if p_user_id is null then raise exception 'invalid_user'; end if;
  select greatest(coalesce(max(s.not_after), now()), now()+interval '24 hours')
    into v_expiry from auth.sessions s where s.user_id=p_user_id;
  insert into appora_private.account_deletion_tombstones(user_id,expires_at)
  values(p_user_id,v_expiry)
  on conflict(user_id) do update set expires_at=greatest(
    appora_private.account_deletion_tombstones.expires_at,excluded.expires_at
  );
  return jsonb_build_object('ok',true,'expires_at',v_expiry);
end;
$$;

create or replace function public.appora_mark_account_deletion_tombstone(p_user_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$ select appora_private.mark_account_deletion_tombstone($1); $$;

create or replace function public.appora_is_account_deletion_blocked()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null and exists (
    select 1 from appora_private.account_deletion_tombstones t
    where t.user_id=auth.uid() and t.expires_at>now()
  );
$$;

create or replace function appora_private.is_account_deletion_pending(p_user_id uuid)
returns boolean
language sql
volatile
security definer
set search_path = ''
as $$
  select exists (
    select 1 from appora_private.account_deletion_requests r
    where r.user_id=p_user_id and r.status in ('requested','processing')
  ) or exists (
    select 1 from appora_private.account_deletion_tombstones t
    where t.user_id=p_user_id and t.expires_at>now()
  );
$$;

create or replace function appora_private.guard_account_deletion_write()
returns trigger
language plpgsql
security definer
set search_path = ''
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

-- Existing per-user Storage policies must also reject requests carrying a
-- still-valid JWT for a deleted account.
create or replace function public.appora_is_account_deletion_blocked()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null and exists (
    select 1 from appora_private.account_deletion_tombstones t
    where t.user_id=auth.uid() and t.expires_at>now()
  );
$$;

revoke all on function appora_private.mark_account_deletion_tombstone(uuid) from public, anon, authenticated;
revoke all on function public.appora_mark_account_deletion_tombstone(uuid) from public, anon, authenticated;
revoke all on function public.appora_is_account_deletion_blocked() from public, anon;
grant execute on function appora_private.mark_account_deletion_tombstone(uuid) to service_role;
grant execute on function public.appora_mark_account_deletion_tombstone(uuid) to service_role;
grant execute on function public.appora_is_account_deletion_blocked() to authenticated;

drop policy if exists customer_apps_insert_own_folder on storage.objects;
create policy customer_apps_insert_own_folder on storage.objects
for insert to authenticated
with check (
  bucket_id='customer-apps'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and not public.appora_is_account_deletion_blocked()
);

drop policy if exists customer_apps_select_own_folder on storage.objects;
create policy customer_apps_select_own_folder on storage.objects
for select to authenticated
using (
  bucket_id='customer-apps'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and not public.appora_is_account_deletion_blocked()
);

drop policy if exists customer_apps_update_own_folder on storage.objects;
create policy customer_apps_update_own_folder on storage.objects
for update to authenticated
using (
  bucket_id='customer-apps'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and not public.appora_is_account_deletion_blocked()
)
with check (
  bucket_id='customer-apps'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and not public.appora_is_account_deletion_blocked()
);
