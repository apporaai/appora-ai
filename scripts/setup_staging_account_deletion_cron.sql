-- MANUAL STAGING-ONLY OPERATIONS SCRIPT.
-- Do not run against Production. First deploy the Staging migration and
-- process-account-deletion Edge Function, then store these two secrets in Vault:
--   appora_staging_supabase_url
--   appora_account_deletion_worker_secret
--
-- The Edge Function secret APPORA_ACCOUNT_DELETION_WORKER_SECRET must contain
-- the same high-entropy value as the Vault secret above. Never commit either value.
-- This script only schedules the worker; it does not create deletion requests.

create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

do $$
declare
  v_url text;
  v_worker_secret text;
  v_job_id bigint;
begin
  select decrypted_secret into v_url
    from vault.decrypted_secrets
   where name = 'appora_staging_supabase_url';
  select decrypted_secret into v_worker_secret
    from vault.decrypted_secrets
   where name = 'appora_account_deletion_worker_secret';

  if coalesce(v_url,'') = '' or coalesce(v_worker_secret,'') = '' then
    raise exception 'Required Staging Vault secrets are missing';
  end if;
  if v_url !~ '^https://[a-z0-9-]+\.supabase\.co$' then
    raise exception 'Staging Supabase URL has an unexpected format';
  end if;
  if length(v_worker_secret) < 32 then
    raise exception 'Worker secret must contain at least 32 characters';
  end if;

  -- Replace only this named APPORA account-deletion job.
  perform cron.unschedule(jobid)
    from cron.job
   where jobname = 'appora-staging-account-deletion-worker';

  select cron.schedule(
    'appora-staging-account-deletion-worker',
    '*/5 * * * *',
    $command$
      select net.http_post(
        url := (
          select decrypted_secret from vault.decrypted_secrets
           where name = 'appora_staging_supabase_url'
        ) || '/functions/v1/process-account-deletion',
        headers := jsonb_build_object(
          'Content-Type','application/json',
          'x-appora-deletion-worker-secret',(
            select decrypted_secret from vault.decrypted_secrets
             where name = 'appora_account_deletion_worker_secret'
          )
        ),
        body := '{}'::jsonb,
        timeout_milliseconds := 10000
      );
    $command$
  ) into v_job_id;

  raise notice 'Scheduled Staging account-deletion worker job id %', v_job_id;
end;
$$;

-- Verify the schedule without exposing the secret:
select jobid, jobname, schedule, active
  from cron.job
 where jobname = 'appora-staging-account-deletion-worker';
