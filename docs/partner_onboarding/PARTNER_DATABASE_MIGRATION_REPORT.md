# EduSHAMIIT Partner Database Migration Report

## 1. Migration Applied
- **File**: `database/migrations/086_partner_onboarding_ecosystem.sql`
- **Target Database**: Local Master Postgres (`shamiit-master-db`) applied idempotently via `psql -v ON_ERROR_STOP=1` (`COMMIT`, 0 errors).

## 2. Extensions to Existing Tables
- `public.partner_plans`: Added `program_code`, `plan_tier`, `one_time_fee`, `tax_rate_pct`, `billing_model`, `supports_dedicated_zone`, `exclusive_zone_eligible`, `support_level`, `training_entitlement`, `product_access`, `benefits`, `limits_json`, `version_number`, `is_recommended`, `sort_order`, `updated_at`.
- Seeded EduSHAMIIT Partner Plans (no hardcoded pricing in UI):
  - `edushamiit_starter`: ₹99,000 one-time (+18% GST), 25 institutes quota
  - `edushamiit_premium`: ₹1,99,000 one-time (+18% GST), `is_recommended = TRUE`, 75 institutes quota
  - `edushamiit_advance`: ₹2,99,000 one-time (+18% GST), unlimited/enterprise tier

## 3. New Tables Created (14 Tables)
1. `partner_plan_versions` — Immutable snapshot history of plan edits.
2. `partner_onboarding_configs` — Editable JSONB configuration (`financial_ranges`, `activation_prerequisites`).
3. `partner_zones` — Domestic & International territories with exclusivity, surcharge & assignment linkage (8 default regional zones seeded).
4. `partner_applications` — Full state-machine onboarding draft & submission record (links cleanly to `master_partners.id`, zero incorrect `institute_id`/`school_id` coupling).
5. `partner_onboarding_otps` — Hashed Email/Mobile OTP challenges with attempt counter & expiration.
6. `partner_kyc_records` — Masked PAN (`ABCDE****F`), `aadhaar_last4`, salted `aadhaar_hash`, tokenized `aadhaar_token_ref`, GSTIN, and KYC verification status (plaintext Aadhaar NEVER stored).
7. `partner_documents` — Metadata & private Storage paths (`master-assets`) for uploaded documents.
8. `partner_loan_applications` — Credit financing applications (`LOAN-ESH-...`).
9. `partner_loan_reviews` — Finance Desk review log separating public & internal comments.
10. `partner_payments` — Self-funded order & settlement ledger.
11. `partner_payment_events` — Webhook delivery deduplication & HMAC audit trail.
12. `partner_licenses` — Provisioned license keys (`LIC-ESH-...`) linked to `master_partners`.
13. `partner_zone_assignments` — Territory assignment log linked to partners & applications.
14. `partner_status_history` — Immutable audit log of application transitions (`is_public` flag prevents leaking internal notes).

## 4. Stored Functions & RBAC Seeds
- `fn_validate_partner_app_transition(p_from, p_to)`: Enforces legal onboarding state transitions across OTP, KYC, Financial, Zone, Plan, Payment/Loan, and Activation.
- `fn_check_partner_zone_availability(...)`: Evaluates `partner_zones` exclusivity and active `partner_applications` territory locks.
- `fn_activate_partner_from_application(p_app_id, p_actor_id)`: Idempotently verifies Email/Mobile OTP, Terms/Consent, and Paid Self-Funded OR Approved Loan prerequisites; provisions `master_partners`, `partner_subscriptions`, `partner_module_entitlements`, `partner_agreements`, `partner_licenses`, and `partner_zone_assignments` safely (safely resolving `master_partners.created_by` against `master_users` while preserving full `p_actor_id` audit in `partner_status_history`).
- Seeded 14 granular `partner.*` permissions into `master_permissions` and `platform_permissions` and enabled PostgreSQL Row-Level Security (`service_role` policies).
