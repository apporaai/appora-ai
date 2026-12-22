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
  worker_token uuid,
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
  return jsonb_build_object('ok',true,'user_id',v.user_id,'status',v.status,'request_id',v.request_id,'worker_token',v.worker_token);
end;
$$;

create or replace function public.appora_get_account_deletion_request(p_request_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$ select appora_private.get_account_deletion_request(p_request_id); $$;

create or replace function appora_private.update_account_deletion_request(
  p_request_id uuid, p_status text, p_error_code text default null, p_worker_token uuid default null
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
         completed_at=null,
         worker_token=case when p_status='processing' then worker_token else null end
   where request_id=p_request_id
     and status='processing'
     and worker_token=p_worker_token
     and p_worker_token is not null
   returning * into v;
  if not found then return jsonb_build_object('ok',false,'reason','request_not_found'); end if;
  return jsonb_build_object('ok',true,'status',v.status,'request_id',v.request_id);
end;
$$;

create or replace function public.appora_update_account_deletion_request(
  p_request_id uuid, p_status text, p_error_code text default null, p_worker_token uuid default null
)
returns jsonb
language sql
security definer
set search_path = ''
as $$ select appora_private.update_account_deletion_request($1,$2,$3,$4); $$;

revoke all on function appora_private.get_account_deletion_request(uuid) from public, anon, authenticated;
revoke all on function public.appora_get_account_deletion_request(uuid) from public, anon, authenticated;
revoke all on function appora_private.update_account_deletion_request(uuid,text,text,uuid) from public, anon, authenticated;
revoke all on function public.appora_update_account_deletion_request(uuid,text,text,uuid) from public, anon, authenticated;
grant execute on function appora_private.get_account_deletion_request(uuid) to service_role;
grant execute on function public.appora_get_account_deletion_request(uuid) to service_role;
grant execute on function appora_private.update_account_deletion_request(uuid,text,text,uuid) to service_role;
grant execute on function public.appora_update_account_deletion_request(uuid,text,text,uuid) to service_role;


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
     set status='processing', updated_at=now(), last_error_code=null, worker_token=gen_random_uuid()
   where request_id=p_request_id
     and (status='requested' or (status='processing' and updated_at < now()-interval '5 minutes'))
   returning * into v;
  if not found then
    select * into v from appora_private.account_deletion_requests where request_id=p_request_id;
    if not found then return jsonb_build_object('ok',false,'reason','request_not_found'); end if;
    return jsonb_build_object('ok',false,'reason','already_processing','status',v.status);
  end if;
  return jsonb_build_object('ok',true,'user_id',v.user_id,'status',v.status,'request_id',v.request_id,'worker_token',v.worker_token);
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

-- Refresh the five-minute processing lease during long Storage cleanup. Without
-- heartbeats, a second queue tick could reclaim a still-running large deletion.
create or replace function appora_private.touch_account_deletion_request(p_request_id uuid,p_worker_token uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare v_count integer;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;
  update appora_private.account_deletion_requests
     set updated_at=clock_timestamp()
   where request_id=p_request_id and status='processing' and worker_token=p_worker_token and p_worker_token is not null;
  get diagnostics v_count = row_count;
  return v_count=1;
end;
$$;

create or replace function public.appora_touch_account_deletion_request(p_request_id uuid,p_worker_token uuid)
returns boolean
language sql
security definer
set search_path = ''
as $$ select appora_private.touch_account_deletion_request($1,$2); $$;

revoke all on function appora_private.touch_account_deletion_request(uuid,uuid) from public, anon, authenticated;
revoke all on function public.appora_touch_account_deletion_request(uuid,uuid) from public, anon, authenticated;
grant execute on function appora_private.touch_account_deletion_request(uuid,uuid) to service_role;
grant execute on function public.appora_touch_account_deletion_request(uuid,uuid) to service_role;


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



-- Trusted worker failure callbacks must be able to terminally fail an in-flight
-- job and restore its reserved Credits while deletion is pending. This is a
-- transaction-local, service-role-only exception with strict row-transition
-- checks; customer writes and successful app saves remain blocked.
create or replace function appora_private.guard_account_deletion_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid;
  v_worker_refund boolean;
begin
  v_user_id := nullif(to_jsonb(new)->>'user_id','')::uuid;
  if v_user_id is null then return new; end if;

  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));
  if not appora_private.is_account_deletion_pending(v_user_id) then
    return new;
  end if;

  v_worker_refund :=
    coalesce(auth.jwt()->>'role','') = 'service_role'
    and coalesce(current_setting('appora.account_deletion_worker_refund', true),'') = 'on';

  if v_worker_refund and tg_op = 'UPDATE' then
    if tg_table_schema = 'public' and tg_table_name = 'ai_generation_jobs'
       and old.status in ('queued','running') and new.status = 'failed'
       and (to_jsonb(new) - 'status' - 'github_run_id' - 'error_code' - 'updated_at')
           = (to_jsonb(old) - 'status' - 'github_run_id' - 'error_code' - 'updated_at') then
      return new;
    end if;

    if tg_table_schema = 'public' and tg_table_name = 'ai_edit_jobs'
       and old.status in ('queued','running') and new.status = 'failed'
       and (to_jsonb(new) - 'status' - 'github_run_id' - 'error_code' - 'updated_at')
           = (to_jsonb(old) - 'status' - 'github_run_id' - 'error_code' - 'updated_at') then
      return new;
    end if;

    if tg_table_schema = 'public' and tg_table_name = 'apk_build_jobs'
       and old.status in ('queued','building') and new.status = 'failed'
       and new.credits_refunded = (new.credits_charged > 0)
       and (to_jsonb(new) - 'status' - 'error_code' - 'credits_refunded' - 'updated_at')
           = (to_jsonb(old) - 'status' - 'error_code' - 'credits_refunded' - 'updated_at') then
      return new;
    end if;

    if tg_table_schema = 'appora_private' and tg_table_name = 'ai_credit_reservations'
       and old.status = 'reserved' and new.status = 'released'
       and (to_jsonb(new) - 'status' - 'updated_at')
           = (to_jsonb(old) - 'status' - 'updated_at') then
      return new;
    end if;

    if tg_table_schema = 'appora_private' and tg_table_name = 'credit_accounts'
       and new.balance > old.balance
       and (to_jsonb(new) - 'balance' - 'updated_at')
           = (to_jsonb(old) - 'balance' - 'updated_at') then
      return new;
    end if;

    if tg_table_schema = 'appora_private' and tg_table_name = 'credit_grants'
       and new.remaining_amount > old.remaining_amount
       and (to_jsonb(new) - 'remaining_amount')
           = (to_jsonb(old) - 'remaining_amount') then
      return new;
    end if;
  end if;

  if v_worker_refund and tg_op = 'INSERT' then
    if tg_table_schema = 'appora_private' and tg_table_name = 'credit_grants'
       and new.grant_type = 'refund' and new.source = 'apk_build_failed'
       and new.granted_amount > 0 and new.remaining_amount = new.granted_amount then
      return new;
    end if;

    if tg_table_schema = 'appora_private' and tg_table_name = 'credit_ledger'
       and (
         (new.entry_type = 'refund' and new.source in (
           'ai_generation_failed_release','ai_edit_failed_release',
           'ai_stale_interrupted_request_release'
         ))
         or (new.entry_type = 'grant' and new.source = 'apk_build_failed')
       ) then
      return new;
    end if;
  end if;

  raise exception using errcode = '55000', message = 'account_deletion_in_progress';
end;
$$;

-- The only AI credit-release path that may write during deletion is an
-- idempotent refund/release, never a new reservation or customer app save.
create or replace function appora_private.release_ai_credits(
  p_user_id uuid,
  p_request_id uuid,
  p_reason text default 'failed'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_restored bigint;
  v_balance bigint;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  perform set_config('appora.account_deletion_worker_refund','on',true);

  select * into v_res
    from appora_private.ai_credit_reservations
   where request_id=p_request_id and user_id=p_user_id
   for update;

  if not found then
    return jsonb_build_object('ok',true,'duplicate',false,'status','not_found','restored_credits',0);
  end if;

  if v_res.status='released' then
    select balance into v_balance from appora_private.credit_accounts where user_id=p_user_id;
    return jsonb_build_object('ok',true,'duplicate',true,'status','released','balance',v_balance);
  end if;

  if v_res.status<>'reserved' then
    raise exception 'ai_reservation_already_settled';
  end if;

  v_restored := appora_private.restore_ai_reservation_credits(
    p_user_id,p_request_id,v_res.reserved_credits,p_reason
  );

  update appora_private.ai_credit_reservations
     set status='released',updated_at=now()
   where request_id=p_request_id and user_id=p_user_id;

  select balance into v_balance from appora_private.credit_accounts where user_id=p_user_id;
  return jsonb_build_object(
    'ok',true,'duplicate',false,'status','released',
    'restored_credits',v_restored,'balance',v_balance
  );
end;
$function$;

-- A queued Generate worker can fail before it ever claims the job. Bind its
-- verified workflow run in the same terminal UPDATE, avoiding an intermediate
-- non-terminal write while deletion is pending.
create or replace function appora_private.fail_ai_generation_job(
  p_job_id uuid, p_github_run_id bigint, p_error_code text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_job public.ai_generation_jobs%rowtype;
  v_res appora_private.ai_credit_reservations%rowtype;
  v_release jsonb;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;

  select * into v_job from public.ai_generation_jobs where id=p_job_id for update;
  if not found then return jsonb_build_object('ok',false,'reason','job_not_found'); end if;

  if v_job.github_run_id is null then
    if v_job.status <> 'queued' then raise exception 'ai_generation_runner_mismatch'; end if;
  elsif v_job.github_run_id is distinct from p_github_run_id then
    raise exception 'ai_generation_runner_mismatch';
  end if;

  if v_job.status='succeeded' then
    return jsonb_build_object('ok',true,'status','succeeded','already_saved',true);
  end if;
  if v_job.status='failed' then
    return jsonb_build_object('ok',true,'status','failed','duplicate',true);
  end if;

  perform set_config('appora.account_deletion_worker_refund','on',true);

  select * into v_res from appora_private.ai_credit_reservations
   where request_id=v_job.request_id and user_id=v_job.user_id for update;
  if found and v_res.status='reserved' then
    v_release := appora_private.release_ai_credits(v_job.user_id,v_job.request_id,'generation_failed');
  elsif found and v_res.status='settled' then
    raise exception 'cannot_fail_settled_generation';
  end if;

  update public.ai_generation_jobs
     set status='failed',
         github_run_id=coalesce(github_run_id,p_github_run_id),
         error_code=left(coalesce(nullif(p_error_code,''),'generation_failed'),80),
         updated_at=now()
   where id=p_job_id;

  return jsonb_build_object('ok',true,'status','failed',
    'credits_released',coalesce(v_release->>'status','not_reserved'));
end;
$function$;

-- Queued Edit jobs may fail at claim time when deletion has already started.
-- Permit a verified run to bind and fail that queued job, and skip per-app
-- failure counters for accounts that are already being deleted.
create or replace function appora_private.fail_ai_edit_job(
  p_job_id uuid, p_github_run_id bigint, p_error_code text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_job public.ai_edit_jobs%rowtype;
  v_res appora_private.ai_credit_reservations%rowtype;
  v_release jsonb;
  v_code text;
  v_limit jsonb;
  v_deleting boolean;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then raise exception 'not_authorized'; end if;

  select * into v_job from public.ai_edit_jobs where id=p_job_id for update;
  if not found then return jsonb_build_object('ok',false,'reason','job_not_found'); end if;

  if v_job.github_run_id is null then
    if v_job.status <> 'queued' then raise exception 'ai_edit_runner_mismatch'; end if;
  elsif v_job.github_run_id is distinct from p_github_run_id then
    raise exception 'ai_edit_runner_mismatch';
  end if;

  if v_job.status='succeeded' then
    return jsonb_build_object('ok',true,'status','succeeded','already_saved',true);
  end if;
  if v_job.status='failed' then
    return jsonb_build_object('ok',true,'status','failed','duplicate',true);
  end if;

  v_deleting := appora_private.is_account_deletion_pending(v_job.user_id);
  if v_deleting then perform set_config('appora.account_deletion_worker_refund','on',true); end if;

  select * into v_res from appora_private.ai_credit_reservations
   where request_id=v_job.request_id and user_id=v_job.user_id for update;
  if found and v_res.status='reserved' then
    v_release := appora_private.release_ai_credits(v_job.user_id,v_job.request_id,'edit_failed');
  elsif found and v_res.status='settled' then
    raise exception 'cannot_fail_settled_edit';
  end if;

  v_code:=left(coalesce(nullif(p_error_code,''),'edit_failed'),80);
  if not v_deleting then
    if v_code='provider_temporary_failure' then
      perform appora_private.set_ai_edit_provider_cooldown(v_job.user_id,v_job.app_id);
    elsif v_code not in ('workflow_dispatch_failed','worker_failed','runner_timeout','provider_usage_metadata_missing') then
      v_limit:=appora_private.record_ai_edit_failure(v_job.user_id,v_job.app_id);
    end if;
  end if;

  update public.ai_edit_jobs
     set status='failed',
         github_run_id=coalesce(github_run_id,p_github_run_id),
         error_code=v_code,
         updated_at=now()
   where id=p_job_id;

  return jsonb_build_object('ok',true,'status','failed',
    'credits_released',coalesce(v_release->>'status','not_reserved'),
    'failure_counted',v_limit is not null,
    'failure_count',v_limit->'consecutive_failures',
    'blocked',v_limit->'blocked');
end;
$function$;

-- APK failure RPCs are invoked only from a server-side path or a workflow
-- whose repository, branch, event and workflow file were verified by its Edge
-- Function. A queued job is a valid failure/refund target too.
create or replace function public.fail_customer_apk_build_job(
  p_job_id uuid, p_error_code text default 'apk_build_failed'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_job public.apk_build_jobs%rowtype;
  v_refund jsonb;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  select * into v_job from public.apk_build_jobs where id=p_job_id for update;
  if not found then return jsonb_build_object('ok',false,'reason','job_not_found'); end if;
  if v_job.status='completed' then
    return jsonb_build_object('ok',true,'status','completed','refunded',false);
  end if;
  if v_job.status='failed' and v_job.credits_refunded then
    return jsonb_build_object('ok',true,'status','failed','refunded',true,'duplicate',true);
  end if;

  perform set_config('appora.account_deletion_worker_refund','on',true);

  if v_job.credits_charged>0 and not v_job.credits_refunded then
    v_refund := appora_private.grant_credits(
      v_job.user_id,v_job.credits_charged,'refund','apk_build_failed',
      'apk-build-refund:'||v_job.id::text,null,
      jsonb_build_object('job_id',v_job.id,'app_id',v_job.app_id,
        'reason',coalesce(p_error_code,'apk_build_failed'))
    );
  end if;

  update public.apk_build_jobs
     set status='failed',
         error_code=coalesce(nullif(trim(p_error_code),''),'apk_build_failed'),
         credits_refunded=(credits_charged>0),
         updated_at=now()
   where id=p_job_id;

  return jsonb_build_object('ok',true,'status','failed',
    'refunded',(v_job.credits_charged>0),'refund',coalesce(v_refund,'{}'::jsonb));
end;
$function$;


-- Payment-order INSERTs are new customer actions and must stop during deletion.
-- UPDATEs remain allowed so captured payments/webhooks can reconcile existing orders.
create or replace function appora_private.guard_account_deletion_payment_order_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.user_id is null then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 0));
  if appora_private.is_account_deletion_pending(new.user_id) then
    raise exception using errcode = '55000', message = 'account_deletion_in_progress';
  end if;
  return new;
end;
$$;

revoke all on function appora_private.guard_account_deletion_payment_order_insert() from public, anon, authenticated;
grant execute on function appora_private.guard_account_deletion_payment_order_insert() to service_role;

drop trigger if exists guard_account_deletion_payment_order_insert on public.payment_orders;
create trigger guard_account_deletion_payment_order_insert
before insert on public.payment_orders
for each row execute function appora_private.guard_account_deletion_payment_order_insert();


-- Storage policies must reject the old authenticated session during the
-- pending-request window as well as after Auth deletion, when only the
-- tombstone remains.
create or replace function public.appora_is_account_deletion_blocked()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null and (
    exists (
      select 1 from appora_private.account_deletion_requests r
      where r.user_id=auth.uid() and r.status in ('requested','processing')
    )
    or exists (
      select 1 from appora_private.account_deletion_tombstones t
      where t.user_id=auth.uid() and t.expires_at>now()
    )
  );
$$;


-- Serialize Storage object creation/renaming against the deletion request lock.
-- RLS blocks ordinary pending requests; this trigger closes the race where an
-- upload passes RLS just before the request is committed.
create or replace function appora_private.guard_customer_app_storage_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner_folder text;
  v_user_id uuid;
begin
  if new.bucket_id <> 'customer-apps' then return new; end if;

  v_owner_folder := (storage.foldername(new.name))[1];
  if v_owner_folder is null
     or v_owner_folder !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
    return new;
  end if;

  v_user_id := v_owner_folder::uuid;
  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));
  if appora_private.is_account_deletion_pending(v_user_id) then
    raise exception using errcode = '55000', message = 'account_deletion_in_progress';
  end if;
  return new;
end;
$$;

revoke all on function appora_private.guard_customer_app_storage_write() from public, anon, authenticated;
grant execute on function appora_private.guard_customer_app_storage_write() to service_role;

drop trigger if exists guard_customer_app_storage_write on storage.objects;
create trigger guard_customer_app_storage_write
before insert or update on storage.objects
for each row execute function appora_private.guard_customer_app_storage_write();


-- Expired tombstones contain only a user UUID and expiry. This service-only
-- cleanup RPC is called by the deletion worker; a daily scheduler can invoke it
-- later without changing the deletion flow.
create or replace function appora_private.cleanup_expired_account_deletion_tombstones()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_deleted integer;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  delete from appora_private.account_deletion_tombstones
   where expires_at <= now();
  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$$;

create or replace function public.appora_cleanup_expired_account_deletion_tombstones()
returns integer
language sql
security definer
set search_path = ''
as $$ select appora_private.cleanup_expired_account_deletion_tombstones(); $$;

revoke all on function appora_private.cleanup_expired_account_deletion_tombstones() from public, anon, authenticated;
revoke all on function public.appora_cleanup_expired_account_deletion_tombstones() from public, anon, authenticated;
grant execute on function appora_private.cleanup_expired_account_deletion_tombstones() to service_role;
grant execute on function public.appora_cleanup_expired_account_deletion_tombstones() to service_role;


-- Read session expiry through row JSON so this remains compatible with Auth
-- schema versions where sessions.not_after is absent; when present it is used.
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
  select greatest(
    coalesce(max(nullif(to_jsonb(s)->>'not_after','')::timestamptz),now()),
    now()+interval '24 hours'
  ) into v_expiry
  from auth.sessions s where s.user_id=p_user_id;

  insert into appora_private.account_deletion_tombstones(user_id,expires_at)
  values(p_user_id,v_expiry)
  on conflict(user_id) do update set expires_at=greatest(
    appora_private.account_deletion_tombstones.expires_at,excluded.expires_at
  );
  return jsonb_build_object('ok',true,'expires_at',v_expiry);
end;
$$;


-- Use JSON row inspection in this generic trigger. A trigger record has a
-- table-specific shape, so referencing OLD.status in a boolean expression for
-- another table can raise "record OLD has no field status" before short-circuiting.
create or replace function appora_private.guard_account_deletion_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_new jsonb;
  v_old jsonb;
  v_user_id uuid;
  v_old_user_id uuid;
  v_lock_id uuid;
  v_worker_refund boolean;
begin
  v_new := to_jsonb(new);
  v_user_id := nullif(v_new->>'user_id','')::uuid;
  if tg_op = 'UPDATE' then
    v_old := to_jsonb(old);
    v_old_user_id := nullif(v_old->>'user_id','')::uuid;
  end if;
  if v_user_id is null and v_old_user_id is null then return new; end if;

  -- Lock both owners in deterministic UUID order. This prevents a row from
  -- being moved out of a deleting account (or into one) while its cleanup runs.
  for v_lock_id in
    select distinct owner_id
      from unnest(array[v_user_id,v_old_user_id]) as owners(owner_id)
     where owner_id is not null
     order by owner_id
  loop
    perform pg_advisory_xact_lock(hashtextextended(v_lock_id::text, 0));
  end loop;

  if (v_user_id is null or not appora_private.is_account_deletion_pending(v_user_id))
     and (v_old_user_id is null or not appora_private.is_account_deletion_pending(v_old_user_id)) then
    return new;
  end if;

  v_worker_refund :=
    coalesce(auth.jwt()->>'role','') = 'service_role'
    and coalesce(current_setting('appora.account_deletion_worker_refund', true),'') = 'on';

  if v_worker_refund and tg_op = 'UPDATE' then
    v_old := to_jsonb(old);

    if tg_table_schema = 'public' and tg_table_name in ('ai_generation_jobs','ai_edit_jobs') then
      if v_old->>'status' in ('queued','running')
         and v_new->>'status' = 'failed'
         and (v_new - 'status' - 'github_run_id' - 'error_code' - 'updated_at')
             = (v_old - 'status' - 'github_run_id' - 'error_code' - 'updated_at') then
        return new;
      end if;
    elsif tg_table_schema = 'public' and tg_table_name = 'apk_build_jobs' then
      if v_old->>'status' in ('queued','building')
         and v_new->>'status' = 'failed'
         and v_new->>'credits_refunded' = ((v_new->>'credits_charged')::bigint > 0)::text
         and (v_new - 'status' - 'error_code' - 'credits_refunded' - 'updated_at')
             = (v_old - 'status' - 'error_code' - 'credits_refunded' - 'updated_at') then
        return new;
      end if;
    elsif tg_table_schema = 'appora_private' and tg_table_name = 'ai_credit_reservations' then
      if v_old->>'status' = 'reserved'
         and v_new->>'status' = 'released'
         and (v_new - 'status' - 'updated_at') = (v_old - 'status' - 'updated_at') then
        return new;
      end if;
    elsif tg_table_schema = 'appora_private' and tg_table_name = 'credit_accounts' then
      if (v_new->>'balance')::bigint > (v_old->>'balance')::bigint
         and (v_new - 'balance' - 'updated_at') = (v_old - 'balance' - 'updated_at') then
        return new;
      end if;
    elsif tg_table_schema = 'appora_private' and tg_table_name = 'credit_grants' then
      if (v_new->>'remaining_amount')::bigint > (v_old->>'remaining_amount')::bigint
         and (v_new - 'remaining_amount') = (v_old - 'remaining_amount') then
        return new;
      end if;
    end if;
  end if;

  if v_worker_refund and tg_op = 'INSERT' then
    if tg_table_schema = 'appora_private' and tg_table_name = 'credit_accounts' then
      -- grant_credits uses INSERT ... ON CONFLICT DO NOTHING before updating
      -- an existing account. Permit only the no-op conflict case.
      if exists (
        select 1 from appora_private.credit_accounts a where a.user_id=v_user_id
      ) then
        return new;
      end if;
    elsif tg_table_schema = 'appora_private' and tg_table_name = 'credit_grants' then
      if v_new->>'grant_type' = 'refund'
         and v_new->>'source' = 'apk_build_failed'
         and (v_new->>'granted_amount')::bigint > 0
         and v_new->>'remaining_amount' = v_new->>'granted_amount' then
        return new;
      end if;
    elsif tg_table_schema = 'appora_private' and tg_table_name = 'credit_ledger' then
      if (
        (v_new->>'entry_type' = 'refund' and v_new->>'source' in (
          'ai_generation_failed_release','ai_edit_failed_release',
          'ai_stale_interrupted_request_release'
        ))
        or (v_new->>'entry_type' = 'grant' and v_new->>'source' = 'apk_build_failed')
      ) then
        return new;
      end if;
    end if;
  end if;

  raise exception using errcode = '55000', message = 'account_deletion_in_progress';
end;
$$;

-- The scheduled queue runner can discover work without exposing request rows to clients.
-- Only service_role may list pending requests; each request is still claimed atomically
-- by appora_claim_account_deletion_request before any destructive operation.
create or replace function appora_private.list_pending_account_deletion_requests(p_limit integer default 5)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_requests jsonb;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 20 then
    raise exception 'invalid_limit';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('request_id',q.request_id) order by q.requested_at), '[]'::jsonb)
    into v_requests
    from (
      select request_id, requested_at
        from appora_private.account_deletion_requests
       where status='requested'
          or (status='processing' and updated_at < now()-interval '5 minutes')
       order by requested_at
       limit p_limit
    ) q;
  return v_requests;
end;
$$;

create or replace function public.appora_list_pending_account_deletion_requests(p_limit integer default 5)
returns jsonb
language sql
security definer
set search_path = ''
as $$ select appora_private.list_pending_account_deletion_requests(p_limit); $$;

revoke all on function appora_private.list_pending_account_deletion_requests(integer) from public, anon, authenticated;
revoke all on function public.appora_list_pending_account_deletion_requests(integer) from public, anon, authenticated;
grant execute on function appora_private.list_pending_account_deletion_requests(integer) to service_role;
grant execute on function public.appora_list_pending_account_deletion_requests(integer) to service_role;
