# APPORA AI — Customer Account Deletion (Staging Design)

Status: partial implementation committed on the feature branch; not deployed to Staging and not yet safe to advertise as an available customer feature.

Target branch: `feature/account-deletion-staging`
Base branch: `staging/appora-staging`

## Verified Staging facts

- The Staging Supabase project has one private Storage bucket named `customer-apps`.
- Customer launcher icons use paths shaped like `{user_id}/{app_id}/launcher-icon.{ext}`.
- APK build output uses paths shaped like `{user_id}/{app_id}/{job_id}/app.apk`.
- Customer HTML is uploaded to the same `customer-apps` bucket.
- Customer app records are held in `public.user_apps`; app data is held in `public.appora_app_data`.
- `public.customer_profiles` stores name, email, optional phone, and creation time.
- `public.support_messages` stores customer support messages.
- `public.payment_orders` contains payment/order identifiers, amount, status, capture and fulfillment fields.
- Staging FK inspection found that the user-owned app, profile, support, notification, AI job/usage, APK job, and credit tables reference `auth.users` with `ON DELETE CASCADE`.
- Important exception: `public.payment_orders.user_id` references `auth.users(id)` with `ON DELETE RESTRICT`. Also, `appora_private.billing_subscriptions.payment_order_id` and `appora_private.app_entitlements.payment_order_id` reference payment orders with `ON DELETE RESTRICT`. Payment rows also have an app FK with `ON DELETE SET NULL`.
- App-child relationships include cascading deletion from `public.user_apps` to APK jobs, edit jobs, app data and app entitlements; generation/edit job saved-app references use `ON DELETE SET NULL`.
- Existing Staging triggers create notifications on AI/APK job insert/update and credit-ledger insert. No delete trigger was found on the inspected public/appora_private tables.
- Generated customer apps use a local-first browser data layer (IndexedDB) and then synchronize to `public.appora_app_data`. Deleting the APPORA creator account can remove cloud data, but cannot remotely erase local browser data already stored on every end-user device/browser. This limitation must be explained clearly; do not claim complete remote erasure of those local copies.
- Supabase Auth deletion must be server-side and Storage objects owned by a user must be removed before deleting that Auth user. Existing JWTs may remain valid until expiry after Auth deletion.

## Proposed deletion flow

1. Customer signs in and requests deletion from account settings; require recent authentication/reauthentication where supported.
2. Show a clear irreversible-action confirmation, explain what will be deleted and what limited records may be retained, and disclose the local-browser-data limitation where relevant.
3. Create a deletion request with a random request ID and minimal status metadata; do not accept a target user ID from the browser.
4. A trusted server-side Edge Function derives the user ID from the verified bearer token. Never expose the service-role key to Streamlit or the browser.
5. Mark the request as processing and prevent new app-generation, editing, APK-build, or data-write jobs for that account while deletion runs.
6. Enumerate and delete only that user's objects in the private `customer-apps` bucket, including HTML, APKs, and launcher icons. Verify the prefix/object ownership; never delete shared assets or another user's objects.
7. Resolve all customer-owned database dependencies in a documented order. Delete customer app data, app records, support content and notifications; remove/anonymize eligible credit and subscription records.
8. Handle payment/order records through an explicit retention map. Because payment orders restrict Auth deletion and are referenced by subscription/entitlement rows, decide which accounting evidence must be retained, which direct identifiers can lawfully be pseudonymized, and how dependent subscription/entitlement rows are handled. Do not blindly cascade-delete or retain all fields. Do not delete payment evidence until the retention policy and legal/accounting requirements are reviewed.
9. Delete the Auth user only after owned Storage objects and dependent rows have been handled successfully.
10. Record completion with a non-identifying request ID/status, clear the session client-side, and tell the customer the request is complete.
11. Make retries idempotent. If a step fails, keep a recoverable status and retry safely; do not report success until Auth deletion is confirmed.

## Required validation before coding is considered complete

- Inspect every table, foreign key, trigger, RPC, Edge Function and Storage object path that can reference the customer.
- Define and review the payment-order retention/minimization map before changing schema or deletion logic.
- Decide and document how the product communicates and handles generated-app local browser data that cannot be remotely erased by APPORA.
- Test with disposable synthetic Staging accounts only.
- Verify customer A cannot delete customer B, unauthenticated requests fail, and another customer's rows/files remain unchanged.
- Test partial failures and retries at each step.
- Confirm no Production branch/project, customer data, pricing, credit rules, payment mode, or settings are touched.

## Important limitation

This document is a design specification, not an active deletion mechanism. Do not publish a promise that automated deletion is available until implementation and Staging acceptance tests pass.


## Existing Staging request paths that must be guarded

- `stage-ai-generation` verifies the bearer token with Supabase Auth, derives the user ID from the verified user, creates the job through `appora_create_ai_generation_job`, and dispatches the Staging GitHub workflow.
- `stage-ai-edit` similarly verifies the user, creates the edit job through `appora_create_ai_edit_job`, and dispatches the Staging edit workflow.
- `stage-customer-app-for-apk` verifies the user, checks ownership of the app, stages HTML in `customer-apps`, creates the APK job, and dispatches the Staging APK workflow.
- `appora-ai-credit-billing` verifies the bearer token and user identity, then performs credit reservation/settlement/release and app-save RPC operations.
- Therefore, a deletion-in-progress guard must be enforced in the trusted database/RPC layer and relevant Edge Function entry points—not only by hiding buttons in Streamlit. Completion callbacks/workers must also be inspected so an already-running job cannot recreate rows or files after deletion begins.
- No account-deletion Edge Function was present in the Staging function inventory at the time of inspection.


## Implemented on the feature branch (not deployed)

- Added `supabase/migrations/20261222100000_staging_account_deletion_write_guard.sql`.
- Added a minimal private `appora_private.account_deletion_requests` table with request ID, status and timestamps only; it does not copy profile data or store a customer-provided target user ID.
- Added service-role-only RPCs to record a deletion request and query whether deletion is pending. The request RPC takes the same per-user advisory transaction lock as the database write guard, serializing the request against guarded job/data writes.
- Added database BEFORE INSERT/UPDATE guards for `user_apps`, AI generation jobs, AI edit jobs, APK build jobs and `appora_app_data`. DELETE remains permitted so a future cleanup worker can remove owned data.
- Added authenticated Edge Function `request-account-deletion`. It verifies the bearer session and derives the user ID from Supabase Auth; the browser cannot select another account. It returns HTTP 202 and explicitly says cleanup has not completed.
- Added deletion-state checks to the Staging APK claim and completion Edge Functions. APK completion re-checks after Storage upload and removes the just-uploaded artifact if deletion began during the upload.


- Added a preflight and post-HTML-upload deletion-state check to `stage-customer-app-for-apk`. If deletion begins while the HTML object is being staged, the function attempts to remove that user's staged object and does not dispatch a new build run. This change is on the feature branch only and has not been runtime-tested.
- A fresh read-only Staging schema inspection confirmed all tables targeted by the current write-guard migration exist and expose a `user_id` column. The Auth-user FK inventory confirms `public.payment_orders.user_id` is the only APPORA-owned FK to `auth.users` with `ON DELETE RESTRICT`; its `user_id` and `receipt` columns are currently NOT NULL. The payment-order table also has restrictive references from billing subscriptions and app entitlements. Therefore, a retention/anonymization schema decision is a hard prerequisite to deleting accounts with payment history; no payment schema or records have been changed.
- The Staging APK workflow has a failure handler, while AI Generate and AI Edit workers also have completion/failure callbacks. Deletion orchestration must not simply cancel runs: it must first account for any active run, then ensure failure callbacks/refund behavior cannot conflict with deletion guards. Existing workflows currently declare only `actions: read`; cancellation must use the trusted server-side GitHub token and be checked for sufficient permission before relying on it.


## Payment/accounting retention proposal (design only; not deployed)

A read-only inspection of the Staging project found five payment orders: all INR and captured/paid, with three fulfilled and two still marked fulfillment-pending. The aggregate recorded amount is ₹305. One active monthly Basic subscription references a payment order. This is Staging data only; no rows were changed.

Relevant constraints:
- `public.payment_orders.user_id` is NOT NULL and references `auth.users(id)` with `ON DELETE RESTRICT`.
- `payment_orders.app_id` is nullable and becomes NULL when the linked app is deleted.
- `appora_private.billing_subscriptions.user_id` and `app_entitlements.user_id` cascade on Auth deletion, but both tables reference `payment_orders(id)` with `ON DELETE RESTRICT`.
- Credit accounts, credit grants, credit ledger, and app entitlements have Auth-user cascade FKs. Credit-ledger grant references become NULL when a grant is deleted.
- `appora_private.razorpay_webhook_events` has no user FK; its JSON result payload may contain more data than is necessary for a minimal financial audit trail and needs separate inspection/redaction rules.

- A read-only inspection of `appora_private.razorpay_webhook_events` found four rows and columns for provider event/payment IDs, amount, currency, payment status/capture state, processing status, timestamps, and a JSONB `result`. Inspecting JSON object keys only (not values) found keys `balance`, `bonus_credits`, `credits`, `duplicate`, `ok`, `reason`, and `status`; no customer name/email key was exposed by that key-only query. This does not prove the values are non-identifying, so payload values must remain uninspected until a controlled redaction review. Webhook rows have no direct `user_id` column or Auth FK in the inspected schema.
- The current migration's write gate covers all mutable user-owned tables except `payment_orders` and `billing_subscriptions`. That exclusion is intentional for payment reconciliation, but it creates a required orchestration condition: deletion must wait for any in-flight checkout/webhook fulfillment to reach a terminal, reconciled state before anonymizing payment evidence or deleting the Auth user. The current implementation does not yet detect or wait for that condition.
- The full FK inventory confirms user-owned AI usage, support, notifications, profiles, AI/APK jobs, app records, and credit records cascade from Auth deletion. The special payment-order restriction remains the only APPORA-owned Auth FK using RESTRICT. The private reservation/failure-limit tables expose `user_id` but have no FK to Auth in the inspected constraint inventory; cleanup must explicitly delete their rows rather than relying on Auth cascade.

Proposed approach for account deletion, subject to legal/accounting review and explicit approval before implementation:
1. Keep the minimum payment evidence needed for reconciliation/accounting: internal order reference, product/plan code, amount, currency, payment/fulfillment state, captured/paid/created timestamps, and necessary Razorpay transaction references.
2. Remove the direct account link from retained payment evidence: make `payment_orders.user_id` nullable, then set it to NULL during deletion; set `app_id` to NULL as app data is removed. Replace the potentially identifying `receipt` value with a non-identifying deletion marker or random retention reference. Do not store a reversible mapping back to the deleted user.
3. Keep payment orders as the parent audit record so the restrictive subscription/entitlement payment-order references remain valid. User-linked subscription and entitlement rows can then be removed by their existing Auth cascade when the Auth user is deleted.
4. Delete user-linked credit balances/grants/ledger, app data, support content, notifications, usage records, and Storage objects, unless a separately documented legal obligation requires a specific minimal record. Do not preserve raw prompts or customer app content as accounting evidence.
5. Inspect and minimize `razorpay_webhook_events.result`; retain only required provider event/payment references, amount/currency, event type/status, and timestamps. Remove payload fields that identify the customer or contain unnecessary personal data.
6. Make this a transactional, idempotent pre-Auth cleanup step with verification queries. If any retention/anonymization step fails, stop before deleting the Auth user and leave the request retryable.

Important: this is a technical proposal, not a conclusion about the exact retention period or legal necessity under Indian tax/GST/payment rules. The operator should confirm the required retention period and fields with an Indian accountant/legal professional before publishing a fixed promise in APPORA's Privacy Policy. No schema, data, or account has been modified as part of this review.

## Remaining implementation and safety work

- The migration and Edge Functions above exist only on `feature/account-deletion-staging`; they have not been deployed or run against the Staging Supabase project.
- The current request endpoint only records a request and activates write guards. It does not yet enumerate/delete Storage objects, clean customer rows, resolve payment-order RESTRICT dependencies, cancel/wait for all in-flight GitHub runs, delete the Supabase Auth user, or mark completion.
- Review trigger coverage against the complete live Staging schema, especially any tables where user ownership is represented by a column other than `user_id`.
- Add safe cleanup orchestration and worker cancellation/waiting before enabling the customer-facing request UI.
- Validate SQL syntax and function permissions in an isolated disposable Supabase environment first. Then test with disposable synthetic Staging accounts only.
- No Production branch/project, customer data, pricing, credit rules, payment mode, or settings have been changed.


## Follow-up review (2026-12-22)

- Confirmed the Staging schema contains the five original guarded tables and that each has a `user_id` column.
- Expanded the pending-deletion gate to the remaining mutable customer-owned profile, support, notification, AI usage, and credit tables. Payment orders and billing subscriptions remain excluded so payment reconciliation can finish and financial evidence is retained.
- Added pending-deletion checks to the Staging AI Generate, AI Edit, and credit-billing Edge Function entry points, in addition to the authenticated deletion-request endpoint and APK worker checks.
- The account-deletion request endpoint still only records a request and returns HTTP 202; it does not claim that deletion is complete.
- The deletion processor is still not implemented. In particular, it must safely coordinate/cancel in-flight GitHub Actions workers before cleanup, handle reserved credits and job state, recursively remove the user's private Storage prefix, apply a documented payment-record retention/minimization strategy, delete remaining owned rows, revoke sessions as supported, and delete the Auth user last.
- Important platform limitation: deleting APPORA cloud records cannot erase IndexedDB/local browser copies or previously downloaded HTML/APK files on customer devices.
- Validation remains pending: no migration deployed, no Edge Function deployed, no SQL runtime test, no TypeScript/Deno checks, and no destructive synthetic-account test have been run. This branch is development-only.


## Deletion processor implementation (feature branch only; not deployed)

Added `supabase/functions/process-account-deletion/index.ts` and supporting service-role-only RPCs in the existing Staging migration.

Processor behavior:
- Requires an internal `APPORA_ACCOUNT_DELETION_WORKER_SECRET` header; it is not a customer-facing endpoint.
- Atomically claims a request using a five-minute processing lease, so interrupted work can be retried without two workers running concurrently.
- Checks all three job tables for non-terminal jobs. If any exist, it marks the request failed with `active_jobs_pending` and stops before deleting anything. The customer must submit a fresh request after the jobs finish.
- Checks payment orders. If any exist, it marks the request failed with `payment_retention_review_required` and stops before deleting Storage or database records. This is intentionally conservative until the retention schema is approved.
- Recursively lists and removes only the exact `customer-apps/{user_id}/` Storage prefix, in batches. A partial Storage failure leaves the request processing for retry; database cleanup does not begin until Storage removal succeeds.
- Calls a service-role-only SQL cleanup RPC. The RPC repeats the payment and active-job checks inside the database transaction, then explicitly removes non-FK private reservation/failure-limit rows and customer-owned credit, subscription/entitlement (only when no payment order exists), app, usage, support, notification, profile, and job rows.
- Creates a tombstone before deleting Auth. Its expiry is based on the latest `auth.sessions.not_after` value, with a 24-hour minimum. The database write gate and Storage SELECT/INSERT/UPDATE policies consult this tombstone so a still-valid old JWT cannot recreate APPORA data or upload new customer-app objects after Auth deletion.
- Deletes the Supabase Auth user last. If Auth deletion fails, the request remains processing and can be retried; it does not report success.

Important deliberate limitations:
- Accounts with any payment order are not deleted by this processor yet. The retention/anonymization migration and its accounting/legal approval are still outstanding.
- Requests with active AI/APK jobs are paused rather than cancelled. The user must re-submit after the jobs become terminal. This avoids unsafe cancellation/refund races.
- The processor is not automatically invoked by the customer request endpoint. A trusted server-side scheduler/operator must invoke it with the request ID and internal secret after the migration and function have been deployed.
- The tombstone table stores the user UUID and expiry only, without profile/payment fields, until the maximum session lifetime has passed. A later cleanup job should remove expired tombstones.
- Local IndexedDB data and previously downloaded HTML/APK files on customer devices remain outside APPORA's remote deletion control.

Validation status:
- Code and SQL have been committed to `feature/account-deletion-staging` only.
- No migration has been applied; no Edge Function has been deployed.
- GitHub reported no workflow runs for the latest commit, so there is no CI/runtime test result yet.
- SQL syntax/privileges, Deno type-checking, Storage recursion, RLS policy behavior, and destructive tests with a disposable synthetic Staging account remain mandatory before merging or enabling the feature.


## Trusted worker failure settlement during deletion

The deletion write guard remains closed to customer writes and successful app saves. A
narrow transaction-local exception is used only by service-role failure RPCs to:

- transition a queued/running Generate or Edit job to FAILED;
- transition a queued/building APK job to FAILED;
- release an existing AI credit reservation; or
- issue the existing APK build refund.

The exception is gated by the service-role JWT and a transaction-local setting set inside
the trusted failure RPC. The trigger validates the exact terminal transition and the
credit-row direction/type; it does not permit new reservations, app writes, successful
settlement, or arbitrary balance reductions.

Additional callback corrections:
- Generate failure callback now verifies ai-generation-staging.yml.
- APK failure callback accepts a still-queued job when the verified runner could not claim it.
- AI Edit failure RPC accepts a queued job with no runner ID and binds the verified run while
  making the terminal failure transition.
- If account deletion races with APK HTML staging, the staged object is removed and the
  queued build is failed/refunded instead of being left active.
- AI billing blocks new reservations/settlement during deletion but still permits the
  authenticated user's own idempotent release and stale-reservation recovery.

These changes are feature-branch code only. The migration has not been applied to Staging,
Edge Functions have not been deployed, and no runtime test is claimed as passed.


## Staging migration-history reconciliation blocker

A read-only comparison of the live APPORA-Staging migration history with the SQL files
present on both the Staging and account-deletion feature branches found multiple
database-applied migration versions that have no matching SQL file in those branches,
including the durable AI Edit jobs, APK refund/recovery, and AI reservation foundations.
Some related migration files also use timestamps that differ from the versions recorded
in the database.

Before this PR can be deployed, the repository's migration history must be reconciled
against the actual Staging schema. Do not blindly replay, rename, or recreate those
migrations: first recover the authoritative SQL from Git history/backups or reconstruct
and compare it against the live definitions. This is a deployment blocker, not a reason
to change the live Staging database during this review.


Additional payment-write protection: new checkout creation is rejected by the
create-payment-order Edge Function while deletion is pending, and a database BEFORE
INSERT trigger on payment_orders closes the race between that preflight check and order
insertion. Existing payment-order UPDATEs remain allowed for captured-payment and webhook
reconciliation; the deletion processor still refuses accounts with any payment-order rows.
The legacy paid app-edit endpoint also returns a deletion-in-progress response before
attempting to update the saved app.


The APK status endpoint now checks deletion state before creating any new signed download
URLs, so a pending deletion cannot mint fresh APK download links through its service-role
client. Existing short-lived signed URLs already issued before the request cannot be
remotely recalled, which should be included in the product's deletion disclosure.


Storage race protection is also enforced in the database: a BEFORE INSERT/UPDATE trigger
on storage.objects extracts the customer UUID from customer-apps object paths, takes the
same per-user advisory lock as the deletion request, and rejects uploads/renames once
deletion is pending. The Storage RLS helper separately blocks authenticated reads and
writes during pending deletion and while a post-deletion tombstone remains active.


Expired tombstones now have a service-role-only cleanup RPC. The deletion processor invokes
it opportunistically at the start of each run; failure to clean expired rows is logged but
does not stop an otherwise valid deletion. A daily scheduled invocation remains optional
future maintenance, not a prerequisite for blocking active tombstones.


The request Edge Function now requires a verified Supabase JWT whose auth_time is within
the previous 10 minutes. A refreshed long-lived session alone is not sufficient for this
irreversible action; the future customer UI must prompt the user to sign in again when
the endpoint returns reauthentication_required.


## Disposable automated validation

GitHub Actions run 50984033464 completed successfully on 2026-12-22:
- Deno type-check passed for all affected Edge Functions.
- Python syntax, pricing unit tests, and offline-runtime contract checks passed.
- PostgreSQL parser accepted the migration and SQL test fixtures.
- A disposable local Supabase stack applied the account-deletion migration successfully.
- SQL integration assertions passed for pending-write blocks, payment-order insert vs update behavior, Storage object-write serialization, AI Generate/Edit/APK terminal failure/refund transitions, payment-retention blocking, full database cleanup, active-job hold/retry, stale-JWT tombstone blocking, and expired-tombstone cleanup.

The local fixture uses isolated synthetic users and credit RPC fixtures aligned to the inspected Staging credit RPC definitions. This is not a live Staging test and does not validate Edge Function deployment, real Storage API/RLS behavior, or Auth Admin deletion over the network.

Still required before deployment: reconcile the missing/timestamp-mismatched Staging migration history; obtain accounting/legal approval for payment retention and implement that path; configure the trusted worker invocation/scheduler; add the customer-facing reauthentication/deletion/status UI; and run a disposable synthetic-account end-to-end test in Staging after explicit approval. No live Staging or Production migration/function has been deployed.


## Staging migration-history reconciliation blocker

A read-only comparison on 2026-12-22 found 55 applied migration records in the Staging
project and 42 SQL files in this branch. Only 12 local files have exact version matches.
The remaining applied versions are either absent or represented by differently timestamped
local files; 22 timestamped local files do not match a remote version, and the original
base migrations are stored locally without timestamp prefixes. Several important remote
versions (including AI Edit durable jobs and APK recovery) have no corresponding local
migration file. Do not run `supabase db push` or attempt to repair the remote migration
ledger by renaming files blindly. Reconcile from an authoritative schema/migration snapshot
and compare each SQL definition before any deployment.
