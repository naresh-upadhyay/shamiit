# EduSHAMIIT Partner Onboarding Security Audit Report

## 1. Authentication, Draft Protection & Admin RBAC
- **Onboarding Draft Isolation**: Each draft receives a cryptographically random `resume_token` whose salted SHA-256 hash (`resume_token_hash`) is persisted in DB and validated on all protected draft read/write endpoints via `X-Onboarding-Token` constant-time `hmac.compare_digest`. Missing/invalid tokens fail closed with `401` / `403`.
- **Admin Governance Fail-Closed**: Every `/api/v1/admin/partners/*` endpoint requires BOTH valid SHAMIIT Company staff (`_require_hq_admin`, rejecting non-owner `partner_id` callers with `403`) AND fine-grained `require_platform_permission("partner.*")` verification.
- **Unauthenticated Admin Requests**: Verified via automated tests (`401`/`403` fail-closed).

## 2. Sensitive Identity & PII Protection (Aadhaar / PAN / OTP)
- **Zero Plaintext Aadhaar Persistence**: Step 1 (`PUT /api/v1/partners/applications/{id}/personal-details`) validates 12-digit format transiently in memory, stores ONLY `aadhaar_last4`, salted SHA-256 `aadhaar_hash`, and `KYC-ADH-...` token ref (`partner_kyc_records`). Raw 12-digit Aadhaar is asserted absent from API responses and DB storage.
- **PAN Masking**: PAN is stored/returned masked (`ABCDE****F`) plus salted SHA-256 hash (`pan_hash`).
- **OTP Security**:
  - Salted SHA-256 hashes only in `partner_onboarding_otps`; OTP codes are NEVER echoed in JSON responses.
  - 25-30s resend cooldown enforced (`429`).
  - Brute-force lockout after 5 wrong OTP attempts (`429` + `status = 'locked'`).

## 3. Payment, Webhook & Activation Integrity
- **Server-Side Pricing Calculation**: All amounts, GST %, and zone surcharges are recalculated server-side from `partner_plans` and `partner_zones` inside `_compute_server_pricing`; frontend totals cannot tamper with payment amounts.
- **Signed Webhook Validation**: `/api/v1/partners/payments/webhook` enforces HMAC-SHA256 signature verification (`X-Razorpay-Signature` / `X-SHAMIIT-Webhook-Signature`) and rejects forged/missing signatures (`401`), plus deduplicates webhook replays via `partner_payment_events`.
- **Idempotent Prerequisite Enforcement**: Partner activation (`fn_activate_partner_from_application`) refuses activation (`400`) unless Email/Mobile OTPs, Terms/Consent, and either verified `self_funded` payment OR `APPROVED` loan status are verified in PostgreSQL.

## 4. Document Uploads & Internal Notes Leakage Prevention
- File uploads strictly allow only `{.pdf, .png, .jpg, .jpeg, .webp}` under 10 MB and sanitize filenames before uploading to private `master-assets` storage. Executables (`.exe`) are rejected (`400`).
- Public tracking endpoints (`/api/v1/partners/tracking/{ref}`) exclude `internal_notes`, `internal_comments`, and `resume_token_hash`, returning only `is_public = TRUE` history entries and masked/safe display metadata.
- CSV exports use `SafeCsvWriter` to prevent CSV formula injection.
