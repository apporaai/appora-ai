# APPORA New Production Backup and Restore Notes

## Scope
- Target: Supabase project `lotlymyfygupqbfjfwby` only.
- The workflow is scheduled daily at 02:30 India time and can also be started manually.
- It creates logical database dumps, a limited Auth account inventory, and downloads all Storage bucket objects.
- The archive is encrypted with GPG AES-256 before it is uploaded as a GitHub Actions artifact.
- Artifacts are retained for 7 days. This is a short rolling safety net, not long-term archival storage.

## Required GitHub Actions repository secrets
Add these in GitHub repository Settings → Secrets and variables → Actions:
1. `SUPABASE_URL`: must be `https://lotlymyfygupqbfjfwby.supabase.co` (already configured in this repo according to the deployment setup).
2. `SUPABASE_DB_URL`: Supabase Dashboard → Connect → Session pooler connection string for New Production, including the database password. Use Session pooler because GitHub-hosted runners may not reach the direct IPv6 endpoint.
3. `SUPABASE_SERVICE_ROLE_KEY`: New Production secret/service-role key. Never use a publishable/anon key here.
4. `BACKUP_ENCRYPTION_PASSPHRASE`: a long unique passphrase. Store a copy outside GitHub (password manager/offline safe); without it the encrypted archive cannot be opened.

Never paste any of these values into chat, source code, issues, or commits.

## What is included / limitations
- Database: roles, non-managed schema, and data dumps.
- Auth: CSV inventory of account IDs and selected profile/confirmation metadata. Supabase-managed Auth schema, password hashes, MFA secrets, and active sessions are not exported by this logical workflow. A restore may require users to reset passwords or re-authenticate.
- Storage: actual objects from all buckets plus the bucket/object metadata included in the database dump.
- Supabase platform configuration, Edge Function secrets, API keys, project settings, and billing configuration are not included. Keep configuration and secrets managed separately.
- The repository is public, so raw backup files must never be committed. Only the encrypted archive is uploaded as an Actions artifact.
- GitHub Free artifact storage is quota-limited. If archives grow, move encrypted backups to a dedicated private off-site storage provider rather than increasing retention blindly.

## Restore outline
1. Download the encrypted artifact from the successful workflow run.
2. Decrypt locally with the same passphrase: `gpg --output backup.tar.gz --decrypt <archive>.gpg`.
3. Extract to a secure local folder and inspect the manifest.
4. Restore into a separate recovery Supabase project first, never directly over live Production.
5. Restore roles, schema, and data in the documented order using a compatible Supabase CLI/Postgres client; review privileges and extension dependencies before running.
6. Re-upload Storage objects to their original bucket paths and recreate bucket settings/policies from the saved configuration and migrations.
7. Reconcile Auth users using the CSV inventory; plan password resets/re-authentication because password hashes and sessions are not included.
8. Validate row counts, app ownership, credits, subscriptions, payment references, Storage object counts, and app login before considering recovery complete.

A restore test is required before calling this backup arrangement production-ready.
