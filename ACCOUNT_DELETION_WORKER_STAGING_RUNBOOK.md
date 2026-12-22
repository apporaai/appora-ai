# APPORA account-deletion worker — Staging runbook

This is a Staging-only operational guide. It does not authorize deployment or execution.
Do not run these steps against Production.

## Current implementation

- Customer request endpoint: `request-account-deletion`. It validates the caller with Supabase Auth and requires a sign-in within the last 10 minutes.
- Processor: `process-account-deletion`. It requires the dedicated `x-appora-deletion-worker-secret` header. JWT verification is disabled for this function only because the dedicated high-entropy secret is its authentication mechanism.
- Single-request mode: POST `{"request_id":"<uuid>"}`.
- Queue mode: POST `{}`. It lists at most five requested or stale-processing requests, then dispatches each to single-request mode. The database claim RPC is the concurrency gate.
- Cron setup script: `scripts/setup_staging_account_deletion_cron.sql`. It schedules queue mode every five minutes through Supabase Cron + pg_net.
- The request endpoint does not invoke the processor directly. The queue scheduler is required before enabling any customer-facing delete control.

## Required Staging-only setup (not yet performed)

1. Confirm the target Supabase project is the designated APPORA Staging project. Do not use the old or New Production project.
2. Review the pending migration and deploy it to Staging only after explicit deployment approval.
3. Deploy `request-account-deletion` and `process-account-deletion` to Staging. Set the Edge Function secret `APPORA_ACCOUNT_DELETION_WORKER_SECRET` to a randomly generated value of at least 32 characters.
4. In the Staging SQL editor, store the exact Staging project URL and the same worker secret in Supabase Vault under:
   - `appora_staging_supabase_url`
   - `appora_account_deletion_worker_secret`
   Never put either secret in Git, Streamlit source, or customer-visible UI.
5. Review `scripts/setup_staging_account_deletion_cron.sql` line by line and execute it only in the confirmed Staging SQL editor.
6. Verify the named cron job is active. Inspect cron run history and pg_net response status without printing secret values.
7. Invoke queue mode manually with an empty JSON body using the worker secret and confirm it returns an empty batch when no requests exist.
8. Use disposable test accounts with no payment history and no active jobs for end-to-end tests. Verify Storage prefix removal, database cleanup, tombstone creation, and Auth deletion.
9. Test partial Storage failure, database cleanup failure, stale processing lease recovery, duplicate cron invocations, and concurrent claims. Do not use real customer accounts.
10. Keep customer-facing deletion UI disabled until the complete Staging test matrix passes and the payment-retention policy is approved.

## Safety behavior and limitations

- The queue processes no more than five requests per invocation.
- A request is claimed atomically; duplicate scheduler runs should not process the same active lease concurrently.
- Active AI/APK jobs are blocked. Payment-bearing accounts are blocked until a legally/accounting-reviewed retention design is approved.
- A blocked request does not get silently deleted. The worker returns a blocked result and records a reason code.
- Storage deletion is scoped to `customer-apps/{user_id}/` and has a 10,000-object safety cap.
- Auth deletion is last, after Storage/database cleanup and session tombstone creation.
- Local IndexedDB, browser downloads, and copies already downloaded to customer devices cannot be remotely erased.
- A completed request row currently cascades with Auth deletion; a separate non-identifying audit/status strategy must be reviewed before promising customers a persistent completed status.
- The queue worker's internal secret is a high-value credential. Rotate it immediately if exposed. Restrict Vault and Edge Function secret access to authorized operators.

## Explicit approval gates

No migration deployment, Edge Function deployment, Vault secret creation, cron scheduling, real account deletion, PR merge, or Production change has been performed by this implementation work. Each remains subject to explicit approval.
