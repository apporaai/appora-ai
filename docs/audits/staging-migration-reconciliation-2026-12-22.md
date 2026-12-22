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
