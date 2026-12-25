# APPORA Customer Storage Quota Policy (Planning)

Status: planning specification only. This document does not apply or deploy any Production changes.

## 1. Keep Native Storage separate from APPORA Cloud Storage

- Native Storage is for generated apps whose primary purpose is storing/managing customer files, media, or records locally (for example, Clock One).
- Native Storage files remain on the customer's device, private to that installed Android app. Browser preview uses its own local IndexedDB store.
- The 1 GB limit is a per-file technical limit, not a promise of 1 GB total device storage or a customer quota.
- Native Storage does not consume APPORA Cloud Storage quota and does not upload file bytes to Supabase.
- Available Native Storage capacity is constrained by the customer's device/browser storage; do not describe it as unlimited or guaranteed.

## 2. APPORA Cloud Storage quota amounts

| Entitlement | Cloud Storage |
| --- | ---: |
| Any Monthly AI subscription (Basic, Pro, Business) | 500 MB |
| Any Yearly AI subscription (Basic, Pro, Business) | 1 GB |
| Storage Add-on, ₹499 for 1 year | Additional 10 GB |
| Storage Add-on, ₹999 for 1 year | Additional 25 GB |

- Storage add-ons are additive to the included subscription quota, not replacements.
- Storage add-ons are independent cloud-storage-only purchases, not APPORA AI subscriptions, and do not renew or activate AI Generate/Edit entitlements.
- The previously discussed quota model is one shared customer-level pool across that customer's apps, not a separate full allowance per app.

## 3. Expiry and retention

- The agreed Cloud Storage retention window after cloud-storage entitlement expires is 90 days.
- During that period, warn the customer and provide a final download/export opportunity.
- After 90 days without restored entitlement, delete only eligible Cloud Storage files.
- Never delete generated apps, app code/design, HTML/APK downloads, payment history, or business records under this storage cleanup policy.
- Exact precedence when an AI subscription expires while a separately purchased Storage Add-on is still active must be defined before implementing entitlement enforcement. Do not infer that one purchase cancels the other.

## 4. Enforcement requirements for a future implementation

- Calculate quota from active subscription allowance plus active add-on allowances.
- Track actual stored object bytes per customer across all eligible apps and storage buckets.
- Enforce quota server-side before accepting an upload; client-side checks are only a usability aid.
- Use atomic/reservation-safe accounting to prevent concurrent uploads from exceeding quota.
- Release accounted bytes only after successful object deletion; reconcile usage against actual object inventory.
- Show used, available, and total storage; explain which entitlement contributes to the allowance.
- Warn before capacity is exhausted and block new cloud uploads when the effective quota is reached; never silently delete existing files to make room.
- Keep Native Storage outside this accounting path.

## 5. Not authorized by this document

- No Production database/schema changes, migrations, deployments, billing changes, or storage deletion.
- No change to existing APPORA subscription prices, credits, AI entitlements, or payment rules.
- No assumption that the storage quota system is already implemented. Audit the current schema and upload paths before proposing code changes.
