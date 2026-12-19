# APPORA AI — Staging and New Production preparation audit

**Audit date:** 19 December 2026  
**Scope:** Staging schema/source, New Production migration preparation, Old Production dependency review.  
**No hosted Production database schema/data, Edge Functions, or secrets were modified.**

## Project status

| Project | Project ref | Last checked status |
|---|---|---|
| APPORA-Staging | `gamffvewzbxexsdqwlda` | `ACTIVE_HEALTHY` |
| APPORA-AI-Production (new) | `lotlymyfygupqbfjfwby` | `ACTIVE_HEALTHY` |
| APPORA-AI (old) | `emanhokulamwlkxfhkka` | `INACTIVE` / paused; data preserved |

Old Production was paused and New Production restored with the user's approval. Staging remains active. No database migration, customer-data copy, Edge Function deployment, or secret configuration has been performed on New Production.

### New Production readiness snapshot (19 Dec 2026)

- Project status is `ACTIVE_HEALTHY`; project API URL resolves successfully and a publishable API key is provisioned (key value intentionally not recorded here).
- Database is clean: zero public application tables, zero migration-history entries, and zero Storage buckets/objects created for APPORA so far. No Edge Functions are deployed.
- Supabase project security, performance, and health checks completed with no findings at this empty-project stage.
- The baseline's two required extensions (`pgcrypto` and `uuid-ossp`) are already installed. No additional extension setup is required before the baseline.
- Auth provider/redirect settings and production secret values still need a separate configuration review; these were not exposed by the available read-only project tools and have not been changed.

## Database schema and security

- 19 application tables; RLS enabled on all 19.
- 49 application functions; 48 are SECURITY DEFINER. All 48 have an explicit/fixed `search_path`; none is executable by `anon` or `authenticated`.
- `appora_private` schema usage is denied to `anon` and `authenticated`, and granted to `service_role`.
- 92 constraints, including 25 foreign keys; 59 indexes; 26 RLS policies; 5 custom application/Auth triggers.
- The private `customer-apps` Storage bucket and its four object policies are included in the baseline.
- No application views, custom enum/domain types, `pg_cron` jobs, or tables registered in `supabase_realtime`.
- The notification update is column-scoped: `authenticated` can update `read_at`, not the whole table or other columns. The app source updates only `read_at` for the signed-in user's own notification. Customer-side “Mark as read” button click is confirmed PASS.

The security advisor's 11 `rls_enabled_no_policy` INFO findings correspond to service-role/private tables with no direct customer access. The security warning is leaked-password protection disabled; Supabase documents this as Pro Plan and above, while the current organization is Free. The performance advisor reports 10 unused indexes as informational; none were dropped. No health advisor findings were returned.

## Edge Functions and application source

- 23 deployed Staging Edge Functions were compared byte-for-byte with the 23 matching GitHub `index.ts` sources; all 23 match.
- `app.py` uses `public.user_apps` and `stage-customer-app-for-apk`. It does not call `prepare-customer-apk-upload` or query a database table named `my_apps`; `my_apps` references in the app are session-state variables.
- The old Production-only empty `my_apps` table and `prepare-customer-apk-upload` function are not included in the New Production baseline.
- The default `main` branch is older: it has only five Edge Function source folders and lacks the current billing endpoint reference in `app.py`. The release candidate is based on Staging, not `main`.

## Migration history and clean release branch

- Staging has 55 applied migration records and 41 SQL files in its current migration folder.
- 18 applied migration names have no direct filename match; three have corresponding source SQL under different names, leaving 15 applied changes without a directly matching source migration file.
- A disposable local Supabase startup confirmed the legacy folder is not replayable as-is: it encountered a duplicate `002` migration version.
- The candidate branch `release/new-production` has exactly one active migration: `supabase/migrations/20261219140000_appora_clean_production_baseline.sql`. The 41 legacy Staging migration files are preserved under `supabase/staging-migrations-archive/`, outside the CLI scan path.
- The baseline contains schema only: no customer rows, Staging test rows, Auth users, payment orders, Credit balances, generated apps, or Storage objects.
- The optional eight-row public `product_roadmap` seed is separate. Old Production and Staging roadmap entries were compared and match exactly; review wording/statuses before choosing to seed.

**Local validation PASS:** GitHub Actions run [50495823511](https://github.com/apporaai/appora-ai/actions/runs/50495823511) applied the release branch's single migration to a disposable local Supabase stack, passed the expected object-count checks, applied the optional roadmap seed twice without duplicates, and stopped the local stack. No hosted Supabase project was involved.

## Credit policy preserved in the baseline

- New registration welcome grant: 100 Credits.
- Paid subscription: approved plan Credits plus 100 Bonus Credits.
- Seven-day renewal carry-forward applies only to eligible subscription/bonus grants.
- Top-up Credits remain separate: active subscription end when one exists, otherwise 24 hours after purchase. The seven-day subscription grace does not extend or carry Top-up Credits.
- Approved monthly/yearly plan and top-up pack credit quantities are present in the payment fulfillment logic.

## Remaining release gates

1. **Project activation:** New Production is now `ACTIVE_HEALTHY`, Old Production is paused with its data preserved, and Staging remains active. The Free plan's two-active-project limit is currently respected (New Production + Staging). Do not pause Staging or resume Old Production without approval.
2. **Auth security:** leaked-password protection remains disabled due the current Free-plan limitation. Do not mark resolved without a plan change and recheck.
3. **Customer UI:** notification “Mark as read” is PASS; the previously completed Staging customer-side tests remain recorded separately.
4. **Payments:** Razorpay Live credentials, webhook configuration, live-payment enablement, and settlement readiness are not confirmed. Staging Test Mode credentials must not be reused.
5. **Secrets and deployment:** configure new Production Supabase/Edge Function secrets, GitHub worker secrets, and Streamlit deployment secrets only at approved cutover. Existing GitHub workflows remain Staging-only; no Production deployment workflow has been run.
6. **Approval:** the baseline and release branch are prepared but have not been applied/deployed to New Production. Explicit user approval is still required before applying the schema baseline, deploying Edge Functions, or changing production secrets.
