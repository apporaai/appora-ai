# APPORA AI — Customer Account Deletion (Staging Design)

Status: design only; no runtime behavior changed.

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
- Supabase Auth deletion must be server-side and Storage objects owned by a user must be removed before deleting that Auth user. Existing JWTs may remain valid until expiry after Auth deletion.

## Proposed deletion flow

1. Customer signs in and requests deletion from account settings; require recent authentication/reauthentication where supported.
2. Show a clear irreversible-action confirmation, explain what will be deleted and what limited records may be retained.
3. Create a deletion request with a random request ID and minimal status metadata; do not accept a target user ID from the browser.
4. A trusted server-side Edge Function derives the user ID from the verified bearer token. Never expose the service-role key to Streamlit or the browser.
5. Mark the request as processing and prevent new app-generation, editing, APK-build, or data-write jobs for that account while deletion runs.
6. Enumerate and delete only that user's objects in the private `customer-apps` bucket, including HTML, APKs, and launcher icons. Verify the prefix/object ownership; never delete shared assets or another user's objects.
7. Resolve all customer-owned database dependencies in a documented order. Delete customer app data, app records, support content and notifications; remove/anonymize eligible credit and subscription records.
8. Handle payment/order records through an explicit retention map. Retain only records genuinely required for legal/accounting/security purposes and minimize or pseudonymize direct identifiers where lawful. Do not blindly cascade-delete or retain all fields. Confirm foreign-key behavior before implementation.
9. Delete the Auth user only after owned Storage objects and dependent rows have been handled successfully.
10. Record completion with a non-identifying request ID/status, clear the session client-side, and tell the customer the request is complete.
11. Make retries idempotent. If a step fails, keep a recoverable status and retry safely; do not report success until Auth deletion is confirmed.

## Required validation before coding is considered complete

- Inspect every table, foreign key, trigger, RPC, Edge Function and Storage object path that can reference the customer.
- Confirm the exact Staging payment-order FK behavior and define the retention/minimization map before changing schema or deletion logic.
- Test with disposable synthetic Staging accounts only.
- Verify customer A cannot delete customer B, unauthenticated requests fail, and another customer's rows/files remain unchanged.
- Test partial failures and retries at each step.
- Confirm no Production branch/project, customer data, pricing, credit rules, payment mode, or settings are touched.

## Important limitation

This document is a design specification, not an active deletion mechanism. Do not publish a promise that automated deletion is available until implementation and Staging acceptance tests pass.
