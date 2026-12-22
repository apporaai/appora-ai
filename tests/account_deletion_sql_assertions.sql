\set ON_ERROR_STOP on
begin;

do $$
declare
  u1 uuid := '11111111-1111-4111-8111-111111111111';
  u2 uuid := '22222222-2222-4222-8222-222222222222';
  u3 uuid := '33333333-3333-4333-8333-333333333333';
  active_job uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4';
  active_req uuid := 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb3';
  gen_job uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1';
  edit_job uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2';
  apk_job uuid := 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3';
  gen_req uuid := 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1';
  edit_req uuid := 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2';
  gen_grant uuid := 'cccccccc-cccc-4ccc-8ccc-ccccccccccc1';
  edit_grant uuid := 'cccccccc-cccc-4ccc-8ccc-ccccccccccc2';
  cleanup_req uuid;
  result jsonb;
  pending jsonb;
  blocked boolean;
  n integer;
  balance_now bigint;
begin
  insert into auth.users(id,aud,role,email,encrypted_password,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
  values
    (u1,'authenticated','authenticated','deletion-test-1@example.invalid','{}','{}','{}',now(),now()),
    (u2,'authenticated','authenticated','deletion-test-2@example.invalid','{}','{}','{}',now(),now()),
    (u3,'authenticated','authenticated','deletion-test-3@example.invalid','{}','{}','{}',now(),now());

  perform set_config('request.jwt.claims','{"role":"service_role"}',true);

  -- Seed a payment order and mutable customer data before deletion is requested.
  insert into public.payment_orders(user_id,product_code,amount_paise,currency,razorpay_order_id,receipt)
  values(u1,'monthly_basic',24900,'INR','order-test-u1','receipt-test-u1');
  insert into public.user_apps(user_id,app_name,app_idea,html_content)
  values(u1,'Before delete','test app','<html></html>');
  insert into public.appora_app_data(user_id,app_id,record_key,record_data)
  values(u1,gen_random_uuid(),'test-record','{"x":1}');

  -- Seed two reserved AI operations and one queued APK build.
  insert into appora_private.credit_accounts(user_id,balance) values(u1,0);
  insert into appora_private.credit_grants(id,user_id,grant_type,source,granted_amount,remaining_amount,idempotency_key)
  values
    (gen_grant,u1,'monthly_plan','test-gen',100,0,'test-gen-grant'),
    (edit_grant,u1,'monthly_plan','test-edit',100,0,'test-edit-grant');
  insert into appora_private.ai_credit_reservations(request_id,user_id,operation_type,reserved_credits,status,allocations)
  values
    (gen_req,u1,'generate',100,'reserved',jsonb_build_array(jsonb_build_object('grant_id',gen_grant::text,'amount',100))),
    (edit_req,u1,'edit',100,'reserved',jsonb_build_array(jsonb_build_object('grant_id',edit_grant::text,'amount',100)));
  insert into public.ai_generation_jobs(id,request_id,user_id,status)
  values(gen_job,gen_req,u1,'queued');
  insert into public.ai_edit_jobs(id,request_id,user_id,app_id,status)
  values(edit_job,edit_req,u1,gen_random_uuid(),'queued');
  insert into public.apk_build_jobs(id,user_id,app_id,status,credits_charged,credits_refunded)
  values(apk_job,u1,gen_random_uuid(),'queued',100,false);

  result := public.appora_request_account_deletion(u1);
  if result->>'status' <> 'requested' then raise exception 'request did not enter requested state: %', result; end if;
  cleanup_req := (result->>'request_id')::uuid;
  pending := public.appora_list_pending_account_deletion_requests(5);
  if not (pending @> jsonb_build_array(jsonb_build_object('request_id',cleanup_req::text))) then
    raise exception 'service queue did not return the pending deletion request: %', pending;
  end if;
  perform set_config('request.jwt.claims','{"role":"authenticated"}',true);
  begin
    perform public.appora_list_pending_account_deletion_requests(5);
    raise exception 'expected customer role to be blocked from queue discovery';
  exception when others then
    if sqlerrm <> 'not_authorized' then raise; end if;
  end;
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  result := public.appora_claim_account_deletion_request(cleanup_req);
  if result->>'status' <> 'processing' then raise exception 'payment-bearing deletion request was not claimed: %', result; end if;

  -- Direct customer writes and new payment orders are blocked after request.
  begin
    insert into public.user_apps(user_id,app_name,app_idea,html_content)
    values(u1,'Blocked','blocked','<html></html>');
    raise exception 'expected user_apps insert to be blocked';
  exception when sqlstate '55000' then null; end;

  begin
    update public.user_apps set app_name='Blocked update' where user_id=u1;
    raise exception 'expected user_apps update to be blocked';
  exception when sqlstate '55000' then null; end;

  -- Seed a row owned by the non-pending user so the inbound-transfer UPDATE
  -- affects a real row (an UPDATE matching zero rows is not a guard test).
  insert into public.user_apps(user_id,app_name,app_idea,html_content)
  values(u2,'Transfer test','test','<html></html>');

  -- A row must not be reassigned away from a deleting user to evade cleanup.
  begin
    update public.user_apps set user_id=u2 where user_id=u1;
    raise exception 'expected user ownership transfer out of pending account to be blocked';
  exception when sqlstate '55000' then null; end;

  -- A row must not be reassigned into an account whose deletion is pending.
  begin
    update public.user_apps set user_id=u1 where user_id=u2;
    raise exception 'expected user ownership transfer into pending account to be blocked';
  exception when sqlstate '55000' then null; end;
  delete from public.user_apps where user_id=u2 and app_name='Transfer test';

  begin
    insert into public.appora_app_data(user_id,app_id,record_key,record_data)
    values(u1,gen_random_uuid(),'blocked','{}');
    raise exception 'expected app data insert to be blocked';
  exception when sqlstate '55000' then null; end;

  begin
    insert into public.payment_orders(user_id,product_code,amount_paise,currency,razorpay_order_id,receipt)
    values(u1,'monthly_basic',24900,'INR','order-blocked','receipt-blocked');
    raise exception 'expected payment order insert to be blocked';
  exception when sqlstate '55000' then null; end;

  -- Existing payment-order UPDATEs remain available for reconciliation.
  update public.payment_orders
     set status='captured',payment_captured=true,updated_at=now()
   where user_id=u1 and razorpay_order_id='order-test-u1';
  if not found then raise exception 'existing payment order update was unexpectedly blocked'; end if;

  begin
    insert into storage.objects(bucket_id,name)
    values('customer-apps',u1::text||'/app-test/index.html');
    raise exception 'expected customer-apps object insert to be blocked';
  exception when sqlstate '55000' then null; end;

  -- New AI reservations, job claims, successful settlement and balance reductions
  -- are blocked; only terminal failure/refund transitions are allowed.
  begin
    insert into appora_private.ai_credit_reservations(request_id,user_id,operation_type,reserved_credits,status)
    values(gen_random_uuid(),u1,'generate',100,'reserved');
    raise exception 'expected new AI reservation to be blocked';
  exception when sqlstate '55000' then null; end;

  begin
    update public.ai_generation_jobs set status='running',github_run_id=999 where id=gen_job;
    raise exception 'expected AI job claim to be blocked';
  exception when sqlstate '55000' then null; end;

  begin
    update appora_private.ai_credit_reservations set status='settled' where request_id=gen_req;
    raise exception 'expected successful AI settlement to be blocked';
  exception when sqlstate '55000' then null; end;

  begin
    update appora_private.credit_accounts set balance=0 where user_id=u1;
    raise exception 'expected credit balance reduction to be blocked';
  exception when sqlstate '55000' then null; end;

  -- Trusted failure RPCs must still refund and terminally fail queued jobs.
  result := appora_private.fail_ai_generation_job(gen_job,101,'test_generation_failure');
  if result->>'status' <> 'failed' then raise exception 'AI Generate failure callback did not fail job: %', result; end if;
  if (select status from public.ai_generation_jobs where id=gen_job) <> 'failed' then
    raise exception 'AI Generate job status did not become failed';
  end if;
  if (select status from appora_private.ai_credit_reservations where request_id=gen_req) <> 'released' then
    raise exception 'AI Generate reservation was not released';
  end if;

  result := appora_private.fail_ai_edit_job(edit_job,202,'test_edit_failure');
  if result->>'status' <> 'failed' then raise exception 'AI Edit failure callback did not fail queued job: %', result; end if;
  if (select github_run_id from public.ai_edit_jobs where id=edit_job) <> 202 then
    raise exception 'AI Edit failure callback did not bind the queued runner ID';
  end if;
  if (select status from appora_private.ai_credit_reservations where request_id=edit_req) <> 'released' then
    raise exception 'AI Edit reservation was not released';
  end if;

  result := public.fail_customer_apk_build_job(apk_job,'test_apk_failure');
  if result->>'status' <> 'failed' or result->>'refunded' <> 'true' then
    raise exception 'Queued APK failure callback did not refund: %', result;
  end if;
  if (select status from public.apk_build_jobs where id=apk_job) <> 'failed'
     or (select credits_refunded from public.apk_build_jobs where id=apk_job) is not true then
    raise exception 'APK job did not become failed/refunded';
  end if;

  select balance into balance_now from appora_private.credit_accounts where user_id=u1;
  if balance_now <> 300 then raise exception 'Expected 300 refunded Credits, found %', balance_now; end if;

  begin
    perform public.appora_cleanup_account_deletion_data(u1);
    raise exception 'expected payment retention review to block deletion';
  exception when others then
    if sqlerrm <> 'payment_retention_review_required' then raise; end if;
  end;

  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u1::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is not true then raise exception 'Storage RLS helper did not block pending deletion'; end if;

  -- A second user exercises the full database cleanup and tombstone lifecycle.
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  insert into public.user_apps(user_id,app_name,app_idea,html_content) values(u2,'Cleanup','test','<html></html>');
  insert into public.appora_app_data(user_id,app_id,record_key,record_data) values(u2,gen_random_uuid(),'k','{}');
  insert into public.customer_profiles(user_id,full_name,email) values(u2,'Test User','deletion-test-2@example.invalid');
  insert into public.support_messages(user_id,category,message) values(u2,'test','test');
  insert into public.app_notifications(user_id,category,title,message,dedupe_key) values(u2,'test','test','test','u2-test');
  insert into public.ai_usage_events(user_id,operation_type,model_id) values(u2,'generate','test');
  insert into appora_private.credit_accounts(user_id,balance) values(u2,10);
  insert into appora_private.credit_grants(user_id,grant_type,source,granted_amount,remaining_amount,idempotency_key)
  values(u2,'subscription','test',10,10,'u2-grant');
  insert into appora_private.credit_ledger(user_id,entry_type,amount,balance_after,source,idempotency_key)
  values(u2,'grant',10,10,'test','u2-ledger');
  insert into appora_private.ai_credit_reservations(request_id,user_id,operation_type,reserved_credits,status)
  values(gen_random_uuid(),u2,'generate',10,'released');
  insert into appora_private.ai_edit_failure_limits(user_id,app_id) values(u2,gen_random_uuid());
  insert into appora_private.app_entitlements(user_id,app_id,payment_order_id) values(u2,gen_random_uuid(),gen_random_uuid());
  insert into appora_private.billing_subscriptions(user_id,payment_order_id) values(u2,gen_random_uuid());

  result := public.appora_request_account_deletion(u2);
  cleanup_req := (result->>'request_id')::uuid;
  result := public.appora_claim_account_deletion_request(cleanup_req);
  if result->>'status' <> 'processing' then raise exception 'cleanup request was not claimed: %', result; end if;
  if coalesce(result->>'worker_token','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}  if public.appora_touch_account_deletion_request(cleanup_req,(result->>'worker_token')::uuid) is not true then
    raise exception 'processing deletion lease heartbeat did not refresh';
  end if;
  if public.appora_touch_account_deletion_request(cleanup_req,gen_random_uuid()) is not false then
    raise exception 'stale worker token unexpectedly refreshed deletion lease';
  end if;
  result := public.appora_cleanup_account_deletion_data(u2);
  if result->>'status' <> 'database_rows_cleaned' then raise exception 'database cleanup failed: %', result; end if;

  if exists(select 1 from public.user_apps where user_id=u2)
     or exists(select 1 from public.appora_app_data where user_id=u2)
     or exists(select 1 from public.customer_profiles where user_id=u2)
     or exists(select 1 from public.support_messages where user_id=u2)
     or exists(select 1 from public.app_notifications where user_id=u2)
     or exists(select 1 from public.ai_usage_events where user_id=u2)
     or exists(select 1 from appora_private.credit_accounts where user_id=u2)
     or exists(select 1 from appora_private.credit_grants where user_id=u2)
     or exists(select 1 from appora_private.credit_ledger where user_id=u2)
     or exists(select 1 from appora_private.ai_credit_reservations where user_id=u2)
     or exists(select 1 from appora_private.ai_edit_failure_limits where user_id=u2)
     or exists(select 1 from appora_private.app_entitlements where user_id=u2)
     or exists(select 1 from appora_private.billing_subscriptions where user_id=u2) then
    raise exception 'database cleanup left user-owned rows';
  end if;

  result := public.appora_mark_account_deletion_tombstone(u2);
  if result->>'ok' <> 'true' then raise exception 'tombstone creation failed: %', result; end if;
  delete from auth.users where id=u2;

  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u2::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is not true then raise exception 'post-Auth tombstone did not block stale JWT'; end if;

  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  update appora_private.account_deletion_tombstones set expires_at=now()-interval '1 second' where user_id=u2;
  n := public.appora_cleanup_expired_account_deletion_tombstones();
  if n <> 1 then raise exception 'expired tombstone cleanup expected 1 row, got %',n; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u2::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is true then raise exception 'expired tombstone remained active'; end if;

  -- A separate account proves the DB cleanup RPC refuses active jobs, then
  -- accepts the trusted terminal failure callback and can safely retry.
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  insert into public.ai_generation_jobs(id,request_id,user_id,status,github_run_id)
  values(active_job,active_req,u3,'running',303);
  result := public.appora_request_account_deletion(u3);
  cleanup_req := (result->>'request_id')::uuid;
  result := public.appora_claim_account_deletion_request(cleanup_req);
  if result->>'status' <> 'processing' then raise exception 'active-job request was not claimed'; end if;

  begin
    perform public.appora_cleanup_account_deletion_data(u3);
    raise exception 'expected active job to block deletion';
  exception when others then
    if sqlerrm <> 'active_jobs_pending' then raise; end if;
  end;

  result := appora_private.fail_ai_generation_job(active_job,303,'test_active_job_failure');
  if result->>'status' <> 'failed' then raise exception 'active generation job could not be terminally failed: %',result; end if;
  result := public.appora_cleanup_account_deletion_data(u3);
  if result->>'status' <> 'database_rows_cleaned' then raise exception 'cleanup retry after terminal failure failed: %',result; end if;
  perform public.appora_mark_account_deletion_tombstone(u3);
  delete from auth.users where id=u3;
end;
$$;

rollback;
 then raise exception 'claim did not return a valid worker lease token'; end if;
  if public.appora_touch_account_deletion_request(cleanup_req,(result->>'worker_token')::uuid) is not true then
    raise exception 'processing deletion lease heartbeat did not refresh';
  end if;
  if public.appora_touch_account_deletion_request(cleanup_req,gen_random_uuid()) is not false then
    raise exception 'stale worker token unexpectedly refreshed deletion lease';
  end if;
  result := public.appora_cleanup_account_deletion_data(u2);
  if result->>'status' <> 'database_rows_cleaned' then raise exception 'database cleanup failed: %', result; end if;

  if exists(select 1 from public.user_apps where user_id=u2)
     or exists(select 1 from public.appora_app_data where user_id=u2)
     or exists(select 1 from public.customer_profiles where user_id=u2)
     or exists(select 1 from public.support_messages where user_id=u2)
     or exists(select 1 from public.app_notifications where user_id=u2)
     or exists(select 1 from public.ai_usage_events where user_id=u2)
     or exists(select 1 from appora_private.credit_accounts where user_id=u2)
     or exists(select 1 from appora_private.credit_grants where user_id=u2)
     or exists(select 1 from appora_private.credit_ledger where user_id=u2)
     or exists(select 1 from appora_private.ai_credit_reservations where user_id=u2)
     or exists(select 1 from appora_private.ai_edit_failure_limits where user_id=u2)
     or exists(select 1 from appora_private.app_entitlements where user_id=u2)
     or exists(select 1 from appora_private.billing_subscriptions where user_id=u2) then
    raise exception 'database cleanup left user-owned rows';
  end if;

  result := public.appora_mark_account_deletion_tombstone(u2);
  if result->>'ok' <> 'true' then raise exception 'tombstone creation failed: %', result; end if;
  delete from auth.users where id=u2;

  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u2::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is not true then raise exception 'post-Auth tombstone did not block stale JWT'; end if;

  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  update appora_private.account_deletion_tombstones set expires_at=now()-interval '1 second' where user_id=u2;
  n := public.appora_cleanup_expired_account_deletion_tombstones();
  if n <> 1 then raise exception 'expired tombstone cleanup expected 1 row, got %',n; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u2::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is true then raise exception 'expired tombstone remained active'; end if;

  -- A separate account proves the DB cleanup RPC refuses active jobs, then
  -- accepts the trusted terminal failure callback and can safely retry.
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  insert into public.ai_generation_jobs(id,request_id,user_id,status,github_run_id)
  values(active_job,active_req,u3,'running',303);
  result := public.appora_request_account_deletion(u3);
  cleanup_req := (result->>'request_id')::uuid;
  result := public.appora_claim_account_deletion_request(cleanup_req);
  if result->>'status' <> 'processing' then raise exception 'active-job request was not claimed'; end if;

  begin
    perform public.appora_cleanup_account_deletion_data(u3);
    raise exception 'expected active job to block deletion';
  exception when others then
    if sqlerrm <> 'active_jobs_pending' then raise; end if;
  end;

  result := appora_private.fail_ai_generation_job(active_job,303,'test_active_job_failure');
  if result->>'status' <> 'failed' then raise exception 'active generation job could not be terminally failed: %',result; end if;
  result := public.appora_cleanup_account_deletion_data(u3);
  if result->>'status' <> 'database_rows_cleaned' then raise exception 'cleanup retry after terminal failure failed: %',result; end if;
  perform public.appora_mark_account_deletion_tombstone(u3);
  delete from auth.users where id=u3;
end;
$$;

rollback;
 then
    raise exception 'claim did not return a valid worker lease token';
  end if;
  if public.appora_touch_account_deletion_request(cleanup_req,(result->>'worker_token')::uuid) is not true then
    raise exception 'processing deletion lease heartbeat did not refresh';
  end if;
  if public.appora_touch_account_deletion_request(cleanup_req,gen_random_uuid()) is not false then
    raise exception 'stale worker token unexpectedly refreshed deletion lease';
  end if;
  result := public.appora_cleanup_account_deletion_data(u2);
  if result->>'status' <> 'database_rows_cleaned' then raise exception 'database cleanup failed: %', result; end if;

  if exists(select 1 from public.user_apps where user_id=u2)
     or exists(select 1 from public.appora_app_data where user_id=u2)
     or exists(select 1 from public.customer_profiles where user_id=u2)
     or exists(select 1 from public.support_messages where user_id=u2)
     or exists(select 1 from public.app_notifications where user_id=u2)
     or exists(select 1 from public.ai_usage_events where user_id=u2)
     or exists(select 1 from appora_private.credit_accounts where user_id=u2)
     or exists(select 1 from appora_private.credit_grants where user_id=u2)
     or exists(select 1 from appora_private.credit_ledger where user_id=u2)
     or exists(select 1 from appora_private.ai_credit_reservations where user_id=u2)
     or exists(select 1 from appora_private.ai_edit_failure_limits where user_id=u2)
     or exists(select 1 from appora_private.app_entitlements where user_id=u2)
     or exists(select 1 from appora_private.billing_subscriptions where user_id=u2) then
    raise exception 'database cleanup left user-owned rows';
  end if;

  result := public.appora_mark_account_deletion_tombstone(u2);
  if result->>'ok' <> 'true' then raise exception 'tombstone creation failed: %', result; end if;
  delete from auth.users where id=u2;

  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u2::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is not true then raise exception 'post-Auth tombstone did not block stale JWT'; end if;

  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  update appora_private.account_deletion_tombstones set expires_at=now()-interval '1 second' where user_id=u2;
  n := public.appora_cleanup_expired_account_deletion_tombstones();
  if n <> 1 then raise exception 'expired tombstone cleanup expected 1 row, got %',n; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u2::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is true then raise exception 'expired tombstone remained active'; end if;

  -- A separate account proves the DB cleanup RPC refuses active jobs, then
  -- accepts the trusted terminal failure callback and can safely retry.
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  insert into public.ai_generation_jobs(id,request_id,user_id,status,github_run_id)
  values(active_job,active_req,u3,'running',303);
  result := public.appora_request_account_deletion(u3);
  cleanup_req := (result->>'request_id')::uuid;
  result := public.appora_claim_account_deletion_request(cleanup_req);
  if result->>'status' <> 'processing' then raise exception 'active-job request was not claimed'; end if;

  begin
    perform public.appora_cleanup_account_deletion_data(u3);
    raise exception 'expected active job to block deletion';
  exception when others then
    if sqlerrm <> 'active_jobs_pending' then raise; end if;
  end;

  result := appora_private.fail_ai_generation_job(active_job,303,'test_active_job_failure');
  if result->>'status' <> 'failed' then raise exception 'active generation job could not be terminally failed: %',result; end if;
  result := public.appora_cleanup_account_deletion_data(u3);
  if result->>'status' <> 'database_rows_cleaned' then raise exception 'cleanup retry after terminal failure failed: %',result; end if;
  perform public.appora_mark_account_deletion_tombstone(u3);
  delete from auth.users where id=u3;
end;
$$;

rollback;
 then raise exception 'claim did not return a valid worker lease token'; end if;
  if public.appora_touch_account_deletion_request(cleanup_req,(result->>'worker_token')::uuid) is not true then
    raise exception 'processing deletion lease heartbeat did not refresh';
  end if;
  if public.appora_touch_account_deletion_request(cleanup_req,gen_random_uuid()) is not false then
    raise exception 'stale worker token unexpectedly refreshed deletion lease';
  end if;
  result := public.appora_cleanup_account_deletion_data(u2);
  if result->>'status' <> 'database_rows_cleaned' then raise exception 'database cleanup failed: %', result; end if;

  if exists(select 1 from public.user_apps where user_id=u2)
     or exists(select 1 from public.appora_app_data where user_id=u2)
     or exists(select 1 from public.customer_profiles where user_id=u2)
     or exists(select 1 from public.support_messages where user_id=u2)
     or exists(select 1 from public.app_notifications where user_id=u2)
     or exists(select 1 from public.ai_usage_events where user_id=u2)
     or exists(select 1 from appora_private.credit_accounts where user_id=u2)
     or exists(select 1 from appora_private.credit_grants where user_id=u2)
     or exists(select 1 from appora_private.credit_ledger where user_id=u2)
     or exists(select 1 from appora_private.ai_credit_reservations where user_id=u2)
     or exists(select 1 from appora_private.ai_edit_failure_limits where user_id=u2)
     or exists(select 1 from appora_private.app_entitlements where user_id=u2)
     or exists(select 1 from appora_private.billing_subscriptions where user_id=u2) then
    raise exception 'database cleanup left user-owned rows';
  end if;

  result := public.appora_mark_account_deletion_tombstone(u2);
  if result->>'ok' <> 'true' then raise exception 'tombstone creation failed: %', result; end if;
  delete from auth.users where id=u2;

  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u2::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is not true then raise exception 'post-Auth tombstone did not block stale JWT'; end if;

  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  update appora_private.account_deletion_tombstones set expires_at=now()-interval '1 second' where user_id=u2;
  n := public.appora_cleanup_expired_account_deletion_tombstones();
  if n <> 1 then raise exception 'expired tombstone cleanup expected 1 row, got %',n; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('role','authenticated','sub',u2::text)::text,true);
  blocked := public.appora_is_account_deletion_blocked();
  if blocked is true then raise exception 'expired tombstone remained active'; end if;

  -- A separate account proves the DB cleanup RPC refuses active jobs, then
  -- accepts the trusted terminal failure callback and can safely retry.
  perform set_config('request.jwt.claims','{"role":"service_role"}',true);
  insert into public.ai_generation_jobs(id,request_id,user_id,status,github_run_id)
  values(active_job,active_req,u3,'running',303);
  result := public.appora_request_account_deletion(u3);
  cleanup_req := (result->>'request_id')::uuid;
  result := public.appora_claim_account_deletion_request(cleanup_req);
  if result->>'status' <> 'processing' then raise exception 'active-job request was not claimed'; end if;

  begin
    perform public.appora_cleanup_account_deletion_data(u3);
    raise exception 'expected active job to block deletion';
  exception when others then
    if sqlerrm <> 'active_jobs_pending' then raise; end if;
  end;

  result := appora_private.fail_ai_generation_job(active_job,303,'test_active_job_failure');
  if result->>'status' <> 'failed' then raise exception 'active generation job could not be terminally failed: %',result; end if;
  result := public.appora_cleanup_account_deletion_data(u3);
  if result->>'status' <> 'database_rows_cleaned' then raise exception 'cleanup retry after terminal failure failed: %',result; end if;
  perform public.appora_mark_account_deletion_tombstone(u3);
  delete from auth.users where id=u3;
end;
$$;

rollback;
