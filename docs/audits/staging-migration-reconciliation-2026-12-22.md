# APPORA Staging migration reconciliation

Audit date: 2026-12-22  
Target: Staging project `gamffvewzbxexsdqwlda`  
Source of historical SQL: `supabase_migrations.schema_migrations.statements`  
Recovery archive: `docs/audits/staging-migration-history-2026-12-22.json`  
Feature branch: `feature/account-deletion-staging`

This is a read-only reconciliation report. "Exact" means the repository SQL equals the recorded applied SQL after normalizing CRLF line endings and trimming outer whitespace. It does not mean the migration is safe to replay.

## Summary

| Category | Count |
|---|---:|
| Remote applied migration records | 55 |
| Exact SQL match in current repository | 17 |
| Same-name repository file, SQL differs | 20 |
| Remote record has no same-name repository file | 18 |
| Repository SQL migration files in feature branch | 42 |
| Repository migration stems with no remote same-name record | 5 |

The archive contains 55 original SQL statement strings (219,531 SQL characters). It is JSON outside `supabase/migrations`, not an executable migration.


### Secondary drift triage (heuristic, not a SQL semantic proof)
A second pass removed line comments and block comments, collapsed whitespace, and lowercased text for the 20 content-drift cases. **5 of 20** then normalized equal (likely formatting/comment-only differences); **15 of 20** still differ after that normalization and require actual SQL review. This heuristic does not parse SQL literals or prove semantic equivalence, so none of the 20 should be auto-replaced or replayed.

A separate read-only catalog inspection of the live Staging function definitions verified these current behavior markers:
- `fulfill_payment_order`: 24-hour top-up fallback without an active subscription; top-ups follow active subscription expiry; launch plan credit mappings include monthly Basic 800, Pro 1,700, Business 3,500 and yearly Business 16,000.
- `expire_credit_grants`: subscription/yearly/bonus grants use the 7-day grace boundary; top-ups expire at their own expiry.
- `get_billing_summary`: returns `grace_deadline` and `grace_active` fields.

These are live function-definition checks only, not customer transaction tests or proof that every historical migration is reconciled.

## Remote-to-repository mapping

| Remote version | Remote migration name | Repository file | SQL comparison |
|---|---|---|---|
| 20261215180418 | 001_user_apps | 001_user_apps.sql | Exact |
| 20261215180421 | 002_customer_profiles_admin | 002_customer_profiles_admin.sql | Exact |
| 20261215180424 | 002_customer_apk_build_jobs | 002_customer_apk_build_jobs.sql | Exact |
| 20261215180427 | 003_generated_app_cloud_data | 003_generated_app_cloud_data.sql | Exact |
| 20261215180430 | 004_public_product_roadmap | 004_public_product_roadmap.sql | Exact |
| 20261215180432 | 005_customer_app_icons | 005_customer_app_icons.sql | Exact |
| 20261215180437 | 006_appora_credit_wallet | 006_appora_credit_wallet.sql | Exact |
| 20261215180440 | 007_ai_usage_events | 007_ai_usage_events.sql | Exact |
| 20261215180458 | 008_staging_security_hardening | — | Missing |
| 20261215180509 | 009_staging_support_and_storage | — | Missing |
| 20261215180520 | 010_staging_policy_performance_cleanup | — | Missing |
| 20261215180525 | 011_staging_ai_usage_policy_cleanup | — | Missing |
| 20261216040531 | create_razorpay_test_payment_orders | — | Missing |
| 20261216090609 | staging_billing_fulfillment_v1 | 20261216090609_staging_billing_fulfillment_v1.sql | Content drift |
| 20261216090623 | staging_billing_legacy_order_guard | 20261216090623_staging_billing_legacy_order_guard.sql | Content drift |
| 20261216090820 | staging_billing_summary_rpc | 20261216090712_staging_billing_summary_rpc.sql | Content drift; timestamp differs |
| 20261216090929 | staging_billing_fulfillment_balance_fix | 20261216090929_staging_billing_fulfillment_balance_fix.sql | Content drift |
| 20261216091041 | staging_paid_app_edit_entitlement | 20261216091041_staging_paid_app_edit_entitlement.sql | Content drift |
| 20261216091119 | staging_billing_summary_edit_usage | 20261216091119_staging_billing_summary_edit_usage.sql | Content drift |
| 20261216100000 | staging_razorpay_webhook | 20261216100000_staging_razorpay_webhook.sql | Content drift |
| 20261216124921 | add_new_topup_credit_packs | — | Missing |
| 20261216131630 | apk_build_credits_100_and_failure_refunds | — | Missing |
| 20261216151854 | ai_credit_reservations_foundation | — | Missing |
| 20261216151900 | ai_credit_service_rpc_wrappers | — | Missing |
| 20261216154911 | atomic_ai_generation_save_and_settlement | — | Missing |
| 20261216154944 | lock_down_atomic_ai_generation_rpc | — | Missing |
| 20261217015236 | approved_topup_credit_validity_later_of_seven_days_or_plan_expiry | — | Missing |
| 20261217015615 | restore_original_24_hour_topup_validity | 20261217113000_restore_original_24_hour_topup_validity.sql | Formatting/comment-only difference (heuristic normalized equal); timestamp differs |
| 20261217020334 | safe_release_when_ai_reservation_missing | 20261217133000_safe_release_when_ai_reservation_missing.sql | Exact; timestamp differs |
| 20261217020502 | fix_ai_credit_refund_ledger_entry_type | 20261217140000_fix_ai_credit_refund_ledger_entry_type.sql | Exact; timestamp differs |
| 20261217033440 | per_app_ai_edit_failure_limit | 20261217160000_per_app_ai_edit_failure_limit.sql | Content drift; timestamp differs |
| 20261217033724 | expose_service_only_ai_edit_limit_rpcs | 20261217161500_expose_service_only_ai_edit_limit_rpcs.sql | Exact; timestamp differs |
| 20261217033910 | add_ai_edit_provider_cooldown | 20261217163000_add_ai_edit_provider_cooldown.sql | Exact; timestamp differs |
| 20261217070048 | recover_stale_ai_credit_reservations | 20261217130000_recover_stale_ai_credit_reservations.sql | Exact; timestamp differs |
| 20261217091611 | durable_ai_generation_jobs | 20261217150000_durable_ai_generation_jobs.sql | Content drift; timestamp differs |
| 20261217091739 | harden_ai_generation_job_claims | 20261217151000_harden_ai_generation_job_claims.sql | Exact; timestamp differs |
| 20261217092159 | ai_generation_jobs_service_role_policy | 20261217152000_ai_generation_jobs_service_role_policy.sql | Exact; timestamp differs |
| 20261217130734 | durable_ai_edit_jobs | — | Missing |
| 20261217131111 | ai_edit_job_failure_and_success_limits | — | Missing |
| 20261217131403 | exclude_usage_metadata_failure_from_customer_counter | — | Missing |
| 20261217131421 | protect_active_ai_edit_job_reservations | — | Missing |
| 20261217143741 | serialize_customer_ai_generate_and_edit | — | Missing |
| 20261217153652 | admin_billing_report_private_schema_rpc | 20261217210000_admin_billing_report_private_schema_rpc.sql | Formatting/comment-only difference (heuristic normalized equal); timestamp differs |
| 20261218031910 | apk_build_single_active_job_and_recovery | — | Missing |
| 20261218065625 | customer_credit_history | 20261218120000_customer_credit_history.sql | Content drift; timestamp differs |
| 20261218132258 | customer_in_app_notifications | 20261218150000_customer_in_app_notifications.sql | Content drift; timestamp differs |
| 20261218132344 | harden_notification_read_state | 20261218153000_harden_notification_read_state.sql | Formatting/comment-only difference (heuristic normalized equal); timestamp differs |
| 20261219024007 | launch_pricing_and_signup_welcome_bonus | 20261219080900_launch_pricing_and_signup_welcome_bonus.sql | Formatting/comment-only difference (heuristic normalized equal); timestamp differs |
| 20261219090015 | subscription_credit_7_day_grace_and_100_bonus | 20261219090015_subscription_credit_7_day_grace_and_100_bonus.sql | Content drift |
| 20261219090024 | fix_credit_expiry_accounting | 20261219090024_fix_credit_expiry_accounting.sql | Content drift |
| 20261219090049 | backfill_signup_bonus_expiry_and_grace_boundary | 20261219090049_backfill_signup_bonus_expiry_and_grace_boundary.sql | Content drift |
| 20261219090641 | customer_subscription_expiry_and_grace_visibility | 20261219090110_customer_subscription_expiry_and_grace_visibility.sql | Content drift; timestamp differs |
| 20261219125352 | add_missing_foreign_key_covering_indexes | 20261219125352_add_missing_foreign_key_covering_indexes.sql | Exact |
| 20261219125737 | grant_customer_notification_read_state_update | 20261219125737_grant_customer_notification_read_state_update.sql | Formatting/comment-only difference (heuristic normalized equal) |
| 20261219131132 | harden_private_schema_function_execute_permissions | 20261219131132_harden_private_schema_function_execute_permissions.sql | Exact |

## Repository-only migration stems

These five repository migration stems do not have an exact same-name remote history record:
- `20261216103000_staging_topup_plan_expiry.sql`
- `20261216120000_staging_atomic_ai_generation_save.sql`
- `20261217100000_approved_topup_credit_validity.sql`
- `20261217170000_serialize_customer_ai_operations.sql`
- `20261222100000_staging_account_deletion_write_guard.sql` (new account-deletion feature; not deployed)

## Interpretation and next safe steps

1. Preserve the JSON archive as immutable evidence of the exact SQL text recorded as applied on Staging.
2. For each of the 20 content-drift cases, inspect the SQL diff and determine whether the repository file was intentionally edited after application, replaced by another migration, or is an accidental mismatch.
3. For each of the 18 missing remote records, restore a versioned source file only after checking the archive SQL and dependencies. Keep recovered historical files in a non-active archive folder until reviewed.
4. For the five repository-only stems, map each file to the actual remote record (if any) by SQL content and dependency—not by approximate name.
5. Only after a reviewer signs off on the mapping, prepare a separate migration-history plan. Do not blindly replay, rename timestamps, run `db push`, or run `migration repair`.

## No deployment performed

No Staging or Production schema/data changes, migration pushes/repairs, Edge Function deployments, Vault changes, cron jobs, or PR merge were performed during this audit.

## Follow-up content-drift triage (corrected file-to-record matching)

The file-to-record comparison was rerun with explicit migration-name lookup for each repository filename (rather than relying on array order). The totals remain consistent: 17 byte-normalized exact matches, 5 additional same-name files that become equal after comment/whitespace/case normalization, 15 same-name files that still differ after that heuristic, and 18 remote records with no same-name file. The five heuristic-equal records are:
- `restore_original_24_hour_topup_validity`
- `admin_billing_report_private_schema_rpc`
- `harden_notification_read_state`
- `launch_pricing_and_signup_welcome_bonus`
- `grant_customer_notification_read_state_update`

These five are classified as likely formatting/comment-only differences, not proven semantically identical. The remaining 15 same-name cases are true content differences under the heuristic and need SQL-level review. The first eight legacy migrations are exact matches. Critical early billing files (`staging_billing_fulfillment_v1`, `staging_billing_legacy_order_guard`, `staging_billing_summary_rpc`, `staging_billing_fulfillment_balance_fix`, `staging_paid_app_edit_entitlement`) are among the 15 content-different cases; their current repository versions are not interchangeable with the historical applied SQL.


## SQL-level review findings — first billing/credit tranche (2026-12-22)

The following findings come from comparing the recovered historical SQL with the feature-branch migration files and inspecting live Staging function definitions. This is source reconciliation only; no SQL was executed against the schema other than read-only catalog queries.

### Confirmed source drift and later-live behavior

1. **Initial billing fulfillment history is materially stale in the repository.** The recovered remote versions of `staging_billing_fulfillment_v1`, `staging_billing_legacy_order_guard`, and `staging_billing_fulfillment_balance_fix` initially contain the old launch-era credit values (monthly Basic 300, Pro 800, Business 2,000; yearly Basic 3,600, Pro 9,600, Business 24,000) and the 7-day top-up fallback. The repository copies have the same old plan values but differ in SQL layout/implementation details. These are historical migrations, not the current pricing contract. Later applied remote migrations changed the fulfillment function; live Staging currently reports the approved launch credit mapping (monthly 800/1,700/3,500; yearly 3,000/6,500/16,000), top-up fallback of 24 hours without an active subscription, and top-up expiry at the active subscription end when one exists. Do not replay any of these old fulfillment migrations.

2. **Billing summary source files are not a safe representation of the whole applied history.** The remote `staging_billing_summary_rpc` establishes the initial `get_billing_summary`; later remote migrations add edit usage, credit history, and subscription-grace visibility. The repository files have content differences. Live Staging currently exposes `latest_subscription`, `grace_deadline`, `grace_active`, recent payments, and recent credit history in the current billing summary definition. This confirms later evolution in the live function, not that the repository migration sequence is replayable.

3. **The 7-day grace migration is significantly misrepresented by the repository filename mapping.** The recovered remote `subscription_credit_7_day_grace_and_100_bonus` contains several function replacements: expiry, credit consumption, AI reservation restoration, billing summary, and payment fulfillment. The repository file with that name contains only the expiry function. Conversely, the repository file `backfill_signup_bonus_expiry_and_grace_boundary` contains additional credit-consumption, restoration, billing-summary, and fulfillment function definitions that are not present in the remote migration with that name. The remote record for that migration contains signup-bonus expiry backfill plus a fulfillment-function replacement. Treat these as migration-history/source-layout drift; do not infer one-to-one replay order from current filenames.

4. **Razorpay webhook SQL has formatting and implementation differences that require exact review.** The remote and repository versions both define the webhook event table and `process_razorpay_webhook_event`, but their function bodies differ in formatting/statement grouping. Live Staging's current definition must be treated as the runtime authority; do not replace it from either historical file. No webhook event or payment row was modified.

5. **Paid app-edit entitlement migration has non-identical SQL source.** Both versions add `used_at` and define `complete_app_edit`; the repository version has compressed SQL and some validation/locking expressions differ at the textual level. The live function currently requires service-role execution, validates app ownership and HTML length, selects an unused matching entitlement with row locking, updates the app, then marks the entitlement used. This is a catalog definition check, not a transaction test.

6. **The AI edit-failure-limit and durable-generation-job migrations remain content-different.** Their live function definitions exist in Staging, including per-app edit limit/provider cooldown behavior and durable generation job completion. These definitions need a separate detailed body/ACL comparison before any migration-history repair proposal.

### Current live Staging behavior markers rechecked

- `fulfill_payment_order`: approved plan credit amounts; 24-hour top-up fallback if no active subscription; top-ups otherwise expire at the active subscription end; grace renewal carries eligible remaining subscription/bonus grants and adds the subscription bonus.
- `expire_credit_grants`: subscription/yearly/bonus grants use the 7-day grace boundary; top-ups expire at their own expiry.
- `get_billing_summary`: includes latest subscription grace fields and recent credit history.
- `complete_app_edit`: service-role guard, ownership check, unused entitlement row lock, app update, entitlement consumption.
- `check_ai_edit_limit`: per-app failure block and provider cooldown fields are present in the live definition.

These are live catalog/function-definition observations only. They do not verify real payment/webhook processing or customer-facing transaction outcomes.

### Decision

The first tranche confirms that the 15 SQL-content mismatches are not safe to resolve by copying current repository files over the recovered history or by replaying archived statements. Continue with object-by-object live schema and function ACL review, then prepare a migration-history repair plan separately. No Staging writes, migration repair, deployment, merge, or Production action was performed.


## SQL-level security ACL review (read-only, 2026-12-22)

A live catalog query checked function ownership, SECURITY DEFINER status, search_path configuration, and effective EXECUTE privileges for billing, webhook, paid-edit, credit, AI edit-limit, and durable generation-job routines.

- The inspected public entry points (`fulfill_payment_order`, `get_billing_summary`, `complete_app_edit`, `process_razorpay_webhook_event`, and the three `appora_*_ai_generation_job` wrappers) are owned by `postgres`, SECURITY DEFINER, have an empty search_path, and grant EXECUTE to `service_role` only; `anon` and `authenticated` have no EXECUTE.
- The inspected private helper functions are also owned by `postgres`, SECURITY DEFINER, and have an empty search_path except the AI edit-limit helpers, whose configured search_path is `pg_catalog, appora_private, public`. No inspected private function grants EXECUTE to anon/authenticated.
- Three private durable-generation implementation functions (`create_ai_generation_job`, `complete_ai_generation_job`, `fail_ai_generation_job`) are not directly executable by service_role; their public service-role-only wrappers are executable by service_role. This is consistent with a wrapper-mediated privilege boundary, subject to confirming wrapper bodies call only the intended private routines.

This was a catalog privilege review, not a runtime impersonation test or full SECURITY DEFINER dependency audit. The AI edit-limit helpers' non-empty search_path remains a review item: confirm no untrusted role can create objects in those schemas and inspect all unqualified references before treating the hardening review as complete. No ACL or function was changed.


### Search-path schema CREATE privilege check — follow-up

The non-empty search_path on the three AI edit-limit helpers was checked against live schema privileges. Staging reports CREATE=false for anon, authenticated, and service_role on both public and appora_private; only postgres has CREATE. appora_private USAGE is also false for anon/authenticated and true for service_role. The inspected helpers qualify their table references with appora_private/public, and the path begins with pg_catalog. Therefore, the suspected object-shadowing route through those application roles is not present in the current Staging grants. This resolves that specific schema-CREATE concern, but is not a complete dependency audit of every SECURITY DEFINER routine.


## AI job, edit-limit, and notification access review (read-only, 2026-12-22)

- `public.ai_generation_jobs` has RLS enabled and a service_role-only all-operations policy. `public.ai_edit_jobs` and `public.apk_build_jobs` have RLS enabled and no client policies; service_role has table privileges. This keeps job records out of ordinary authenticated customer access.
- `appora_private.ai_edit_failure_limits`, `credit_grants`, and `credit_ledger` have RLS enabled, no anon/authenticated table access, and service_role table access. `ai_credit_reservations` has RLS enabled and no direct anon/authenticated or service_role table grants in the inspected privilege view; its privileged access is through database-owned routines.
- `public.app_notifications` has RLS enabled. Authenticated users have a SELECT policy restricted to `auth.uid() = user_id`, plus an UPDATE policy with the same ownership condition. Column privileges restrict authenticated UPDATE to `read_at` only; all other notification fields are SELECT-only for customers. This matches the intended mark-as-read model.
- These checks are catalog/RLS/column-privilege observations, not cross-account runtime tests. No policy or privilege was changed.


### Notification trigger and read-state verification

- Live triggers exist for status changes/inserts on `ai_edit_jobs`, `ai_generation_jobs`, and `apk_build_jobs`, all using the private `emit_job_status_notification` trigger function.
- A live AFTER INSERT trigger on `appora_private.credit_ledger` invokes `emit_credit_ledger_notification`.
- Both notification trigger functions are SECURITY DEFINER, postgres-owned, use an empty search_path, and have no direct anon/authenticated/service_role EXECUTE grant (trigger-only use).
- The current catalog does not expose a standalone `mark_app_notification_read` RPC by that exact name. Instead, the table grants authenticated users SELECT on notification fields and UPDATE on `read_at` only, with RLS restricting rows to the authenticated user's own user_id. This aligns with the direct mark-as-read path previously verified in the Staging UI.


## SQL-level review findings — AI jobs and customer notifications tranche (2026-12-22)

### Per-app AI edit failure protection

- The remote applied migration `per_app_ai_edit_failure_limit` and repository migration `20261217160000_per_app_ai_edit_failure_limit.sql` implement the same core per-app 3-failure / 30-minute block logic. Differences observed in this pair are formatting/statement layout, not a discovered behavior change in the core failure counter.
- The live Staging table has an additional `provider_cooldown_until` column and the live functions include a separate 1-minute provider cooldown. This is introduced by a separate applied remote migration `add_ai_edit_provider_cooldown` (version `20261217033910`), for which no same-purpose repository migration file was found in the migration directory. The live helper and public service-role wrapper exist. This is a missing historical source-file item, not a reason to replay the column/function SQL.

### Durable AI generation jobs

- The remote base migration `durable_ai_generation_jobs` is followed by distinct remote migrations `harden_ai_generation_job_claims`, `ai_generation_jobs_service_role_policy`, `protect_active_ai_edit_job_reservations`, and `serialize_customer_ai_generate_and_edit`.
- The repository's differently named `20261217170000_serialize_customer_ai_operations.sql` corresponds to the remote `serialize_customer_ai_generate_and_edit` migration by function content and behavior: both serialize per-user Generate/Edit job creation with the same advisory transaction lock, check for an active job of the opposite type, and validate app ownership before Edit reservation.
- Live Staging `create_ai_generation_job` and `create_ai_edit_job` contain this later serialization behavior. Their private implementations are postgres-only; service-role public wrappers provide the intended entry points.
- The live generation completion function also includes the later hardened usage-accounting logic: it records token usage in `ai_usage_events` with a unique request_id conflict guard. The original repository base migration alone does not represent this later live behavior. The recovered remote `harden_ai_generation_job_claims` record contains the matching usage-event column/index and completion-function update.
- The job tables and live catalog have the expected request/job identity, user ownership, status, runner ID, usage metadata, and active-job indexes. RLS is enabled; the generation table has a service-role-only policy. The job creation/completion/failure routines inspected are SECURITY DEFINER and postgres-owned; private implementations are not directly executable by service_role, while public wrappers are service_role executable.

### Customer notification migration evolution

- The remote `customer_in_app_notifications` migration and repository file both create the same notification table, owner-filtered SELECT policy, job-status/credit-ledger triggers, and initial mark-as-read RPC.
- The remote follow-up `harden_notification_read_state` explicitly drops `public.mark_app_notification_read(uuid)`, removes the broad read-state update policy if present, and grants only column-level UPDATE on `read_at` with an owner-filtered UPDATE policy. A further remote grant migration repeats the column grant.
- Live Staging matches that later hardened design: no mark-as-read RPC remains; authenticated users can update only `read_at` on their own rows. Job and credit-ledger notification triggers are present. Therefore, the absence of the RPC in the live catalog is intentional later migration behavior, not a missing deployment.
- The repository's customer notification migration is an earlier historical snapshot and must not be treated as the final live state by itself.

### Status of this tranche

This review identifies one missing same-purpose repository source file (`add_ai_edit_provider_cooldown`), one differently named repository file that maps to the remote serialization migration, and multiple later applied changes that explain why the live definitions differ from base migration files. These findings improve the historical mapping but do not constitute a migration-repair approval. No SQL writes, migrations, deployment, merge, or Production action were performed.


### Correction to the AI edit-limit source-file note

The prior subsection incorrectly described `add_ai_edit_provider_cooldown` as missing from the repository. A direct path check confirms that the matching repository file exists: `20261217163000_add_ai_edit_provider_cooldown.sql`. Its SQL matches the recovered remote migration `20261217033910 add_ai_edit_provider_cooldown` in behavior and implementation (the repository filename uses a later local timestamp). The live provider-cooldown column/functions are therefore represented by an existing repository migration; this is not a missing source-file item. The earlier "missing same-purpose repository source file" conclusion in the AI-job tranche should be disregarded.


## SQL-level review findings — durable AI Edit and APK recovery tranche (2026-12-22)

### Durable AI Edit job source recovery

Five applied Staging migrations in this area have no same-name repository SQL file: `durable_ai_edit_jobs`, `ai_edit_job_failure_and_success_limits`, `exclude_usage_metadata_failure_from_customer_counter`, `protect_active_ai_edit_job_reservations`, and `apk_build_single_active_job_and_recovery`. Their original SQL remains preserved in the historical JSON archive.

Live Staging catalog inspection confirms:
- `public.ai_edit_jobs` exists with durable request/job IDs, user/app ownership, status, runner ID, saved app ID, error code, attempts, usage metadata, and timestamps.
- Private AI Edit create/claim/complete/fail implementations exist and are postgres-owned SECURITY DEFINER functions with empty search_path. Service-role public wrappers are present; the private implementations are not directly executable by service_role.
- `create_ai_edit_job` includes the later cross-operation serialization lock and checks both active Edit and Generate jobs before reserving credits.
- `complete_ai_edit_job` saves the edited app, resets the per-app failure counter on success, and marks the durable job succeeded.
- `fail_ai_edit_job` releases a still-reserved credit reservation, applies the provider cooldown for `provider_temporary_failure`, and does not increment the customer failure counter for workflow/worker/runner/usage-metadata technical error codes.
- Stale reservation recovery excludes both active Generate and active Edit jobs, preventing recovery from releasing credits for a still-running Edit.

### APK single-active-job and recovery

The recovered `apk_build_single_active_job_and_recovery` migration defines `create_customer_apk_build_job` with a per-user/app advisory transaction lock, an active queued/building job check, a fixed 100-credit charge, and a single transaction that inserts the job and debits credits (deleting the job if debit fails). The live Staging function definition matches this logic and is postgres-owned SECURITY DEFINER with empty search_path; EXECUTE is available to service_role, not anon/authenticated.

### Reconciliation conclusion

These five historical migrations are not absent from Staging; they are missing as standalone SQL files in the current repository migration directory. The archive preserves their exact applied SQL, and the live object definitions show the expected evolved behavior. A future source-recovery PR should place them in a non-executable audit/archive area or reconstruct a reviewed migration-history representation—not replay them as new migrations. No files were restored into `supabase/migrations`, and no schema, deployment, or Production action occurred.


## SQL-level review findings — AI credit reservation and atomic-save foundation (2026-12-22)

### Historical source gaps and mapping

The recovered remote history includes `ai_credit_reservations_foundation`, `ai_credit_service_rpc_wrappers`, and `lock_down_atomic_ai_generation_rpc` with no same-name repository migration files. The repository's `20261216120000_staging_atomic_ai_generation_save.sql` corresponds to the remote `atomic_ai_generation_save_and_settlement` migration by its atomic app-save/credit-settlement implementation, but the repository file also includes the public wrapper/grants that were separately recorded in the remote wrapper/lockdown history. Keep this as a many-to-one source mapping, not as proof that the original migration sequence is reproduced.

### Live Staging routine and privilege observations

- The live `appora_private.ai_credit_reservations` table has request_id as primary key, user_id, operation type, reserved/charged amounts, reservation status, grant allocations, usage metadata, and timestamps. It has RLS enabled and no direct service_role table grants in the inspected privilege view; access is through privileged database routines.
- Live reserve, settle, release, restore, and generated-app save routines exist. They are postgres-owned SECURITY DEFINER functions with empty search_path. Service-role wrappers are present for reserve, settle, release, and save; private implementations are not directly exposed to anon/authenticated.
- `release_ai_credits` includes the later safe-not-found behavior: if a reservation was never created, it returns status `not_found` and zero restored credits rather than raising an error.
- `restore_ai_reservation_credits` writes the allowed `refund` ledger entry type and honors the later 7-day grace for monthly/yearly/bonus grants while restoring eligible allocations. It skips expired/ineligible grants and only restores the amount actually returned.
- `save_ai_generated_app` validates the HTML/request fields, locks the matching reservation, inserts the customer app, settles actual usage, and records the saved app ID in the same transaction. Duplicate settled requests return the existing app ID rather than inserting a second app.

### Decision

The current live reservation and atomic-save behavior reflects multiple later migrations beyond the base repository snapshot. The archive retains the exact remote SQL, but source-file reconstruction and migration ordering must be reviewed as a separate source-recovery task. Do not replay the archived foundation/wrapper/save SQL or overwrite the live routines. No schema writes, migration repair, deployment, merge, or Production action occurred.


## Razorpay webhook source and live Staging review (2026-12-22)

- The live Staging `razorpay-webhook` Edge Function is ACTIVE, version 4, with platform JWT verification disabled as expected for a provider webhook. Its deployed source was retrieved and matches the repository handler: it requires the configured webhook secret, verifies the HMAC-SHA256 signature against the raw request body before parsing JSON, validates event/signature headers and body size, and only then calls the database RPC using the server key.
- The live `process_razorpay_webhook_event` routine is postgres-owned SECURITY DEFINER with empty search_path; EXECUTE is service_role-only. It enforces event-ID idempotency, rejects payload mismatches for a reused event ID, processes only `payment.captured`, validates INR/captured/amount/order/payment identity, checks that the order is eligible and in a fulfillable state, and invokes the locked payment fulfillment routine in the same transaction.
- The private `razorpay_webhook_events` table has RLS enabled, a primary key on event_id, and service_role-only table privileges in the inspected privilege view; anon/authenticated have no table access.
- The historical remote SQL and current repository migration still show a content-drift classification; the live definition was reviewed as the current runtime authority. No webhook or payment records were modified and no live payment was initiated. This is code/catalog review, not an end-to-end signed webhook test.


## SQL-level review findings — subscription grace, expiry, and top-up validity tranche (2026-12-22)

### Live Staging policy behavior verified from current function definitions

- Subscription/yearly/bonus grants expire only when `expires_at + 7 days <= now()`. The consumption routine still permits those grants while `expires_at > now() - 7 days`; AI reservation restoration uses the same strict grace boundary. At the exact 7-day deadline, grants are no longer spendable/restorable and the expiry routine can expire them.
- On subscription purchase, the live fulfillment routine checks the most recent subscription end. If no subscription is currently active and the previous end is within the 7-day window, it carries forward remaining eligible `monthly_plan`, `yearly_plan`, and `bonus` grants by moving their expiry to the new subscription end. It then grants the new plan's full credits and a new 100-credit subscription bonus. The returned metadata records whether grace carry-forward applied.
- If the previous subscription is outside the 7-day window, the old plan/bonus grants are expired before the new grant is issued; the signup welcome bonus is attached to the old subscription end if it had remained without an expiry.
- Top-up grants do not receive the subscription grace. Live fulfillment sets top-up expiry to the active monthly/yearly subscription end, or to 24 hours after purchase when there is no active subscription. The expiry function treats top-ups and other non-plan grants as expiring at `expires_at` itself.
- The current `get_billing_summary` definition returns the latest subscription and its `grace_deadline` / `grace_active` values alongside recent payments and credit history.

### Historical migration mapping and superseded top-up policy

- The recovered remote migration `approved_topup_credit_validity_later_of_seven_days_or_plan_expiry` (20261217015236) temporarily changed top-up validity to the later of 7 days or subscription expiry. The subsequent applied remote migration `restore_original_24_hour_topup_validity` (20261217015615) reverted that policy to the current 24-hour fallback / active-subscription-expiry behavior. The repository has a corresponding 7-day historical migration file and a separate 24-hour policy file. The 7-day migration is superseded and must not be replayed.
- The repository `20261219090024_fix_credit_expiry_accounting.sql` is compactly formatted but preserves the same expiry accounting logic as the recovered remote record and current live function: zero the grant, subtract its remaining amount, write one idempotent expiry ledger entry, and report totals.
- The repository `20261219090110_customer_subscription_expiry_and_grace_visibility.sql` is a near-equivalent compact representation of the remote `customer_subscription_expiry_and_grace_visibility` migration. Live Staging includes the latest-subscription grace fields and credit/payment history.
- Migration source layout remains non-one-to-one: the remote `subscription_credit_7_day_grace_and_100_bonus` contains several function definitions, while the repository same-name file contains only the expiry function; later consume/restore/summary/fulfillment definitions are bundled into the repository backfill file. The remote backfill record itself contains signup-bonus backfill and a later fulfillment replacement. The archive preserves both exact remote records; do not replay either historical file as a standalone current-state migration.

### Verification boundary

All observations above are read-only source and live catalog/function-definition checks. No customer credit balances or grants were read or changed, no test payment was created, and no SQL migration, deployment, merge, Vault/cron change, or Production action was performed. This does not substitute for an isolated end-to-end renewal/expiry test, which should be run against disposable fixtures before approving deployment.


### Expiry execution cadence — important operational note

A read-only catalog check found no installed `pg_cron` or `pg_net` extension and no `cron.job` relation in this Staging project. The live `expire_credit_grants` function is currently invoked by three routines only: `consume_credits`, `fulfill_payment_order`, and `get_billing_summary`. Therefore expiry is **lazy/on-demand**, not driven by a verified scheduled background job: expired grants are processed when the customer next views billing summary, spends credits, or a payment is fulfilled. The 7-day eligibility boundary remains enforced in those paths, but an idle account's stored balance/ledger may not be updated exactly at the expiry instant. This is an operational behavior to decide whether to retain or schedule before launch; no extension or cron job was installed.


## SQL-level review findings — initial billing fulfillment, entitlements, and billing-summary history (2026-12-22)

### Historical fulfillment migrations are superseded; do not replay

- The first applied billing fulfillment migrations contain legacy plan credits (monthly 300/800/2,000; yearly 3,600/9,600/24,000) and legacy bonus amounts (monthly 20/50/100; yearly 100). These values are not the current launch policy. Later applied migrations replaced the fulfillment routine, and the live Staging definition currently maps monthly plans to 800/1,700/3,500, yearly plans to 3,000/6,500/16,000, and subscription purchase bonus to 100.
- The early billing migration's top-up expiry logic also differs from current policy. Current live fulfillment uses active subscription expiry (monthly or yearly) or 24 hours after purchase without an active subscription. Historical versions using 7 days or a monthly-only lookup are superseded.
- Later fulfillment hardening adds the `fulfillment_enabled` gate, creates/locks the credit account before grant operations, expires eligible grants before issuing new credits, handles grace carry-forward, and uses idempotent grant keys. The current live routine contains these later behaviors. The historical first/second/third fulfillment SQL must not be replayed over live Staging.
- Remote `staging_billing_summary_rpc`, `staging_billing_summary_edit_usage`, and `customer_credit_history` are successive snapshots of the same service-role-only `get_billing_summary` routine. The current live definition includes expiry processing, current/latest subscription data with grace fields, entitlement usage timestamps, recent payments, and recent credit history. Earlier summary definitions are superseded snapshots, not independent functions to restore.
- The repository's summary and fulfillment files differ in layout/content from individual remote migration records. Some behavior is bundled into later repository files and the remote history records it as separate migrations; source files must not be copied or replayed based on filename similarity.

### Paid app-edit entitlement path

- Live `app_entitlements` retains one entitlement per payment order (unique `payment_order_id`), allowed types `app_download/app_edit`, formats `html/apk`, Auth-user cascade, app cascade, and payment-order RESTRICT. The later `used_at` column exists.
- Live `complete_app_edit` matches the reviewed historical logic: service-role only, validates user/app/format/content size, locks and confirms app ownership, selects the oldest unused matching entitlement with `FOR UPDATE SKIP LOCKED`, saves the updated HTML, and marks the entitlement used in the same transaction.
- The payment-order RESTRICT relationship is deliberate historical billing evidence protection. It also means account deletion cannot simply delete payment orders; the account-deletion worker currently blocks such accounts pending a separately approved retention/anonymization policy.

### Security / verification boundary

- The live fulfillment, billing-summary, and paid-edit routines are postgres-owned SECURITY DEFINER functions with empty search_path; earlier ACL review found their public RPC execution restricted to service_role, not anon/authenticated.
- These findings are historical SQL and live catalog/definition/constraint checks. No payment orders, subscriptions, entitlements, or customer credit balances were read or modified as transaction data. No test payment, SQL write, deployment, merge, or Production action occurred.


## SQL-level review findings — customer in-app notifications (read-only, 2026-12-22)

### Historical source drift and live behavior

- The recovered Staging migration `customer_in_app_notifications` (version `20261218132258`) is 6,194 characters; the repository migration `20261218150000_customer_in_app_notifications.sql` is 6,659 characters. The repository version contains an extra `v_app_name` declaration in the job-notification trigger body, while the recovered remote SQL and current live function do not. The extra declaration is unused; the two sources are not byte-identical and should not be treated as interchangeable without full SQL review.
- The original migration introduced `public.mark_app_notification_read(uuid)`. The subsequent applied `harden_notification_read_state` migration removed that RPC. The live catalog confirms no such public RPC remains; customers instead update only their own `read_at` field through column-level UPDATE privilege and an owner-filtered UPDATE policy.
- Live `app_notifications` has RLS enabled. Authenticated users have SELECT on notification columns and UPDATE on `read_at` only; the policy restricts both read and update to `auth.uid() = user_id`. The table has a unique `dedupe_key`, category constraint (`apk`, `ai`, `credits`), and an Auth-user FK with ON DELETE CASCADE.
- Live job-status triggers create notifications for terminal APK, AI Generate, and AI Edit states. A private SECURITY DEFINER trigger function uses an empty search_path and generic status text; it does not copy app HTML or payment data into notification messages. A separate private credit-ledger trigger creates generic Credits added/refunded/used notices. Both use stable dedupe keys and `ON CONFLICT DO NOTHING`.
- The current live trigger functions are postgres-owned SECURITY DEFINER with empty search_path, consistent with the previously reviewed trigger-only execution boundary. This is a catalog/ACL review, not a client impersonation test or end-to-end notification delivery test.

### Decision and boundary

The source difference is documented; live Staging's later hardened read-state behavior is the runtime authority. Do not restore the historical `mark_app_notification_read` RPC or replay the notification migration over the live schema. No notification rows were read or changed, no customer data was modified, and no Staging/Production schema writes, deployment, merge, or payment action occurred.


## SQL-level review findings — durable AI job and edit-failure controls (read-only, 2026-12-22)

### Live Staging function behavior rechecked

- AI Generate and AI Edit job creation routines acquire the same per-user advisory transaction lock, return an existing job for an idempotent request, reject a second active operation of either type, and reserve Credits before inserting the durable job. AI Edit additionally locks and verifies that the target app belongs to the supplied user before reserving/inserting.
- Job completion routines lock the job row, require the matching runner ID, return the saved app for duplicate success callbacks, save the app and settle the matching reservation transactionally, and mark the durable job succeeded. Generate completion writes one usage event per request ID using an idempotent conflict guard.
- Failure routines lock the job and reservation, release only still-reserved Credits, reject failure of an already-settled reservation, and return duplicate-safe results for already-failed/succeeded jobs. AI Edit technical workflow/worker/runner/usage-metadata failures are excluded from the customer failure counter; provider temporary failure applies a separate short provider cooldown.
- Live per-app AI Edit control checks app ownership, serializes the failure-limit row, blocks after three counted failures for 30 minutes, and reports provider cooldown separately. Successful Edit resets the per-app failure counter and cooldown.
- The inspected private implementations are postgres-owned SECURITY DEFINER with empty search_path, except the three edit-limit helpers using `pg_catalog, appora_private, public`. Earlier live schema privilege checks confirmed anon/authenticated/service_role cannot CREATE in either application schema; helpers qualify their table references. Public generation wrappers use empty search_path and delegate to private implementations that independently require the service_role JWT claim.

### Review boundary

These observations are current function-definition/catalog checks, not runtime worker impersonation tests or a fresh end-to-end Generate/Edit transaction test. Previously passed customer Generate/Edit tests are not being repeated. The current review did not read customer job rows, usage rows, or credit balances and did not modify any records. No migration write/repair, deployment, merge, or Production action occurred.


## SQL-level review findings — legacy order guard and payment-retention boundary (read-only, 2026-12-22)

### Legacy order guard is a historical fulfillment snapshot, not a live guard trigger

- Recovered remote migration `staging_billing_legacy_order_guard` and repository file `20261216090623_staging_billing_legacy_order_guard.sql` contain the same earlier `fulfill_payment_order` implementation, including old plan credits (monthly 300/800/2,000; yearly 3,600/9,600/24,000), old bonus amounts and top-up validity of at least seven days. It is not a separate payment-order trigger: live Staging has no user-defined trigger on `public.payment_orders`.
- The current live `public.fulfill_payment_order` has superseded those mappings and now contains approved monthly/yearly credit amounts, 100 subscription bonus, top-up active-subscription/24-hour fallback, 7-day subscription grace carry-forward, account locking and expiry processing, while preserving the service-role-only execution boundary and `fulfillment_enabled` gate. The historical file must not be replayed.
- Live payment-order fields include direct `user_id` (NOT NULL), provider order/payment IDs, non-null `receipt`, amount/currency, signature/capture state, fulfillment status and timestamps. There is no safe direct delete path: the user FK is RESTRICT and subscription/entitlement rows reference payment orders with RESTRICT. The existing account-deletion worker correctly blocks any account with payment orders before deleting storage or customer records.
- No payment-order rows or provider identifiers were read; the audit inspected only column metadata, constraints already established in the schema review, trigger catalog (no user-defined payment-order triggers), and function definitions. No payment, order, entitlement, or credit record was changed.

### Account deletion decision still required

Payment retention/anonymization is a policy and accounting decision, not a code-only cleanup. Before permitting deletion for payment-bearing accounts, APPORA needs an India-qualified accountant/legal review to determine required retention period and minimum retained fields, whether direct user linkage and receipt may be anonymized, how Razorpay reconciliation evidence must remain verifiable, and how subscriptions/entitlements referencing the retained order are handled. Until that is approved and implemented with tests, keep the conservative blocker; do not relax it or change `payment_orders.user_id` / `receipt` constraints as part of this audit.


## SQL-level review findings — AI reservation release and stale recovery (read-only, 2026-12-22)

- The applied `safe_release_when_ai_reservation_missing` migration makes a release attempt safe when a reserve request never reached the database: it returns `not_found` with zero restored credits. For an existing reservation it locks the row, returns idempotently if already released, and refuses to release a settled reservation.
- The later refund-ledger correction uses the allowed `refund` entry type and a request-scoped idempotency key. Live restoration walks the original grant allocations in reverse order, restores only eligible unexpired grants (including subscription/yearly/bonus grants within the seven-day grace), caps restoration at the original granted amount, and updates balance plus ledger in the same routine.
- The live stale-reservation recovery routine only considers reservations older than ten minutes that remain reserved and have no saved app; importantly, it also excludes request IDs attached to queued/running Generate or Edit jobs. The recovered early migration did not contain these later active-job exclusions; current live definition does. Do not replay the early snapshot.
- Live release/restore/recovery functions are postgres-owned SECURITY DEFINER with empty search_path and independently require service_role JWT role. This review inspected definitions only; no reservation, grant, ledger or customer rows were read or changed, and no recovery was invoked.


## SQL and worker review findings — customer APK build charge/refund lifecycle (read-only, 2026-12-22)

### Live database routines

- `public.create_customer_apk_build_job` is postgres-owned SECURITY DEFINER with empty search_path and a service_role JWT check. It rejects any charge other than exactly 100 Credits, serializes by user+app advisory transaction lock, returns the existing queued/building job without charging again, inserts the job and calls the credit debit routine in one transaction; insufficient debit removes the just-created job and returns a failure result.
- `public.fail_customer_apk_build_job` is also service-role-only SECURITY DEFINER with empty search_path. It locks the job row, does not refund completed jobs, returns duplicate-safe success for an already-failed/refunded job, and uses the idempotency key `apk-build-refund:{job_id}` for the 100-Credit refund. The underlying `grant_credits` locks the credit account and treats an existing ledger idempotency key as a duplicate instead of granting again.
- APK job constraints allow only queued/building/completed/failed states and enforce nonnegative `credits_charged`. The live create routine has the later per-user/app single-active-job lock/check absent from the early archived APK migration snapshot.

### Worker and storage flow

- The Staging workflow dispatches only `customer-apk-build-staging.yml`, checks out `staging/appora-staging`, and calls the claim, complete and fail Edge Functions with GitHub run identity. Each Edge Function verifies repository, workflow event, Staging branch and exact workflow path against the GitHub Actions run API.
- Claim changes queued to building and records the trusted GitHub run ID before returning signed private HTML/icon URLs. Completion validates the same run ID, APK ZIP magic and size, app ownership, deletion state, uploads to the user's private `customer-apps/{user_id}/{app_id}/{job_id}/app.apk` path, rechecks deletion state, then conditionally finalizes only the matching building job. On failed finalization it removes the just-uploaded object.
- Failure only targets queued/building jobs and checks the recorded runner ID for building jobs before invoking the database refund routine. The workflow invokes this failure path on a failed build step. Status/download Edge Function authenticates the customer and scopes job queries to that Auth user; completed APK links are short-lived signed URLs, and repeat download does not charge again.
- These controls align with the already user-verified custom launcher icon fix; this audit did not repeat APK build/download tests.

### Limits and deployment boundary

- This is source/function/catalog review, not a new live APK worker run or race-condition test. It does not prove GitHub secrets, deployed Edge Function versions, or the APK workflow runtime are currently synchronized; deployment/runtime state must be checked separately before enabling customer-facing changes.
- No APK jobs, customer app rows, storage objects or credit balances were read or changed. No build was dispatched, no refund/recovery routine was invoked, and no migration write, deployment, merge or Production action occurred.


## Follow-up SQL reconciliation — billing summary and paid-edit entitlement (2026-12-22)

- Recovered applied `staging_billing_summary_rpc` SQL and the same-name repository migration were compared after removing comments and all whitespace. The remaining text is equal (case-insensitive), including function body and grants. The earlier whitespace-normalization mismatch was formatting/layout only; this does not make the old initial summary function the current live version because later applied migrations extend it. Live Staging now includes latest-subscription grace fields and recent credit history.
- Recovered `staging_paid_app_edit_entitlement` SQL and repository copy also become equal after comment/whitespace removal. Live `complete_app_edit` is postgres-owned SECURITY DEFINER with empty search_path; EXECUTE is service_role-only. It validates arguments and app ownership, locks the app row, selects an unused matching entitlement with `FOR UPDATE SKIP LOCKED`, updates the app HTML and marks that entitlement used in the same transaction. This is a definition/ACL review, not a concurrent transaction test.
- Live private `app_entitlements`, `billing_subscriptions`, `credit_accounts`, `credit_grants`, and `credit_ledger` all have RLS enabled; anon/authenticated have no direct SELECT or UPDATE table privilege, while service_role has the expected server-side table privileges. The inspected private credit helpers `expire_credit_grants` and `grant_credits` are postgres-owned SECURITY DEFINER, empty search_path, service_role EXECUTE only.
- The recovered `staging_billing_fulfillment_balance_fix` and repository copy still differ textually at the SQL setting clause (`SET search_path = ''` versus `SET search_path TO ''`) and retain other formatting/implementation drift under the simple comparison. Do not treat the historical copy as an authoritative replay candidate. The live fulfillment routine was inspected separately in the prior billing audit and remains the current Staging runtime definition.
- No entitlement, billing, subscription, credit, payment, or customer rows were read or modified for this review. No transaction test, payment, migration, deployment, merge, or Production action occurred.


## Follow-up legacy fulfillment and deployed webhook check (2026-12-22)

- Recovered applied `staging_billing_fulfillment_v1` (9,255 chars) and compared it with the same-name repository migration (7,084 chars). They diverge in the product-code branch: the recovered early Staging record handles only the earlier `app_html` entitlement case, while the repository copy includes later `app_html`, `app_apk`, `edit_html`, and `edit_apk` cases. This is historical source drift; neither snapshot should be replayed as a current-state migration. The live Staging `fulfill_payment_order` definition has the later four entitlement product cases, approved plan credit mappings, current top-up expiry, and 7-day subscription grace logic.
- The recovered `staging_billing_summary_edit_usage` differs from its repository copy primarily at the equivalent SQL setting syntax (`SET search_path = ''` versus `SET search_path TO ''`); later live summary function has additional latest-subscription/grace and credit-history fields. Treat the live function as current runtime state, not the early migration snapshot.
- Re-fetched the deployed Staging `razorpay-webhook` Edge Function: ACTIVE version 4, `verify_jwt=false`. Its complete deployed `index.ts` is byte-for-byte identical to repository `supabase/functions/razorpay-webhook/index.ts` on the feature branch (3,492 chars). The handler verifies HMAC-SHA256 over the raw body before JSON parsing, validates event/signature headers and body size, and returns retryable 503 on RPC processing errors. This is source/version verification, not a signed webhook E2E test and does not verify the configured secret value.
- The account-deletion processor Edge Function was not found in Staging, consistent with the earlier read-only check that account-deletion migration/functions are not deployed. No deployment was attempted.
- No customer/payment/credit rows were read or changed, no payment/webhook was sent, and no migration, deployment, merge, secret, cron, or Production setting was changed.


## Account-deletion write-serialization source review (2026-12-22)

- Inspected the undeployed account-deletion migration source around request creation and write guards. `request_account_deletion` obtains a per-user transaction advisory lock using `hashtextextended(user_id::text, 0)` before reading/inserting/updating the request row.
- The customer write-guard trigger uses the same advisory-lock key before checking pending/tombstone state. It is attached to user_apps, AI generation/edit/APK job tables, app data, AI usage, notifications, profiles, support messages, credit reservations, edit-failure limits, credit accounts, grants and ledger. Payment-order INSERT and customer-app Storage INSERT/UPDATE use the same lock as well. This source-level lock-key alignment is intended to serialize an in-flight write against a deletion request.
- Payment-order UPDATE is deliberately not blocked so an already-created payment can reconcile; new payment-order INSERT is blocked after the deletion request wins the lock. Storage write trigger checks the first customer folder UUID and rejects pending/tombstoned owners.
- Worker-only failure/refund callbacks set a transaction-local `appora.account_deletion_worker_refund` flag after checking service_role and permit only narrow terminal-failure/refund transitions. Customer writes and successful app saves remain blocked. This exception is security-sensitive and still needs disposable local integration tests covering real concurrent transactions and each allowed transition.
- This is source review only: the migration is not deployed to Staging, no concurrent runtime test was performed, and no Staging/Production rows or settings were changed. Persistent completed-request history remains unresolved because request rows cascade with Auth deletion; payment-bearing accounts remain blocked pending retention review.


## Account-ownership reassignment guard follow-up (2026-12-22)

- A focused source review found that the generic customer write guard inspected only the NEW row's `user_id`. On UPDATE, a service-side path could therefore attempt to move a row out of an account with a pending deletion request, or move a row into an account with deletion pending, without the old owner being checked.
- Updated the final generic trigger function to inspect both OLD and NEW ownership values on UPDATE, acquire both per-user advisory locks in deterministic UUID order, and reject the update if either owner is pending/tombstoned. The same generic function is used by the attached customer-owned table triggers.
- Added disposable SQL assertions for both transfer directions using `public.user_apps`: out of a pending-deletion account and into a pending-deletion account. These assertions are included in the existing local Postgres CI job.
- Commits: migration fix `1779f70ae16c52ea49d53f360d1ba93a6a9c35da`; regression assertions `38fb490225e4573e1193340cf9719e61b368ca8c`.
- CI was triggered for the latest head and was still running at the time of this note. No pass is claimed until all jobs complete.
- This remains feature-branch-only. No Staging or Production migration, function, data, secret, cron, merge, or deployment was performed.


## Account-deletion lease heartbeat follow-up (2026-12-22)

- Review of the queue worker found that the five-minute processing lease could expire while a large Storage prefix was still being traversed or removed. A second queue tick could then reclaim the same still-running request.
- Added service-role-only `appora_touch_account_deletion_request`, which refreshes `updated_at` only for a request currently in `processing`. The processor now refreshes the lease before Storage cleanup, after each Storage listing page and each removal batch, and after cleanup. It stops safely if the lease can no longer be refreshed.
- Added a disposable SQL assertion that a claimed processing request can refresh its lease.
- Commits: migration `e91466634fa03446d2456ea571e8ac7c5429860a`; worker `e44199eab45729705187e0a15c516a829b260078`; SQL assertion `29bdb6dde0e81640a8b20faa9412caa48b5b0118`.
- CI for the latest head has not yet been confirmed complete. No pass is claimed.
- Feature branch only; no Staging/Production migration, deployment, merge, data, secret, or cron change.


## Ownership-transfer regression test correction (2026-12-22)

- The first local Postgres run of the new ownership-transfer assertions failed on the inbound-transfer case because the test attempted to UPDATE a user_apps row for the second user before seeding one; zero rows were affected, so the assertion correctly reported that it had not exercised the trigger.
- Added a dedicated non-pending user's seed row before both transfer-direction tests and remove it afterward. This makes the inbound UPDATE target a real row and ensures the trigger's OLD/NEW owner checks are exercised. No production/staging data is involved; the test runs in the disposable local CI database.
- Test correction commit: `a75287a9ece57ffe72fddb651ca3d0efedb1d476`.
- CI for this correction is pending; no pass is claimed.


## Deletion worker lease ownership hardening (2026-12-22)

- A deeper review found that a heartbeat keyed only by request ID could let an old worker refresh a request after its five-minute lease had been reclaimed by a newer worker.
- Added a unique `worker_token` per atomic claim. Claim returns the token; heartbeat and worker status updates require the exact token and a currently processing request. A stale worker therefore cannot refresh the new worker's lease or mark the request failed/processing after losing ownership.
- The processor now passes the claim token to heartbeat and every request-status update. SQL assertions verify the current token refreshes the lease and a random/stale token is rejected.
- Commits: token schema/RPC `6bb10bd45c1661d38667844d34c4ef26a17e6eb9`; worker integration `176e616834d776843f2466e50aef3ee6b9a53b41`; token test `02bb205e145797f000e0e59bd9a5b40e992fb4c5`; wrapper quoting correction `2b2470588c3d474e514e2273c8d832d29bb707c9`.
- CI for the latest migration commit has been queued; no pass is claimed yet.
- Feature branch only. No Staging or Production migration, deployment, merge, customer data, secrets, cron or payment action.
