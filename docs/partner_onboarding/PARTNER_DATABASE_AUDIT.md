# PARTNER_DATABASE_AUDIT.md

## 1. Existing Master PostgreSQL Schema (`database/migrations/001..085`)
Inspected `002_company_control_plane_tables.sql`, `006_rls_policies_and_grants.sql`, `008_enterprise_workforce_and_ops.sql`, `016..019`, `053`, `055`.

### Already Present Partner & Platform Tables
- `public.master_partners`: Core registry (`id`, `partner_code`, `company_name`, `legal_name`, `owner_name`, `owner_email`, `owner_phone`, `primary_domain`, `status`, `plan_code`, `billing_cycle`, `max_institutes_quota`, `max_students_quota`, `revenue_share_pct`, `monthly_base_fee`, `region`, `country`, `gst_number`, `branding_json`, `api_key_prefix`, `api_key_hash`, `deleted_at`, timestamps).
- `public.partner_plans`: Existing plan catalog (`id`, `code`, `name`, `description`, `monthly_fee`, `annual_fee`, `default_revenue_share_pct`, `max_institutes`, `max_students`, `features`, `is_active`, `created_at`).
- `public.partner_subscriptions`: Existing subscription state (`partner_id`, `plan_code`, `status`, `monthly_fee`, `revenue_share_pct`, period dates, `auto_renew`).
- `public.partner_invoices`: Partner billing invoices (`invoice_number`, `partner_id`, `subscription_id`, `amount`, `tax_amount`, `total_amount`, `status`, `payment_reference`, `line_items`).
- `public.partner_domains`: Custom white-label partner hostnames (`domain` unique, `is_primary`, `is_active`, `enforce_https`, `dns_status`, `tls_status`, `verification_token`).
- `public.partner_invitations`: Invitation tokens (`partner_id`, `email`, `full_name`, `phone`, `token_hash`, `expires_at`, `accepted_at`).
- `public.partner_agreements`: Legal acceptance records (`partner_id`, `document_type`, `version`, `status`, `signed_by_name`, `signed_by_email`).
- `public.partner_module_entitlements`: Feature entitlements per partner.
- `public.partner_telemetry_logs` & `public.partner_support_sessions`: Live telemetry & audited support access.
- Multi-tenant school isolation: Campus ERP tables (`institutes`, `students`, `attendance`, etc.) carry `institute_id` / RLS policies and are kept completely separate from global partner onboarding records. `master_partners` represents global B2B resellers/partners synced cleanly to `institutes` / `federated_partners` only where HQ/partner linkage requires.

## 2. Schema Extensions Needed (Migration `086_partner_onboarding_ecosystem.sql`)
To add full self-serve onboarding, KYC, loans, zones, plan versioning, payment events, and immutable status history without breaking existing tables:
1. Extend `public.partner_plans` safely (`ADD COLUMN IF NOT EXISTS` for `plan_tier`, `one_time_fee`, `tax_rate_pct`, `supports_dedicated_zone`, `exclusive_zone_eligible`, `support_level`, `training_entitlement`, `product_access`, `benefits`, `limits_json`, `version_number`, `is_recommended`, `sort_order`, `updated_at`) + seed/upsert canonical `starter`, `premium` (recommended), and `advance` partner plans with DB pricing.
2. Add `public.partner_plan_versions` (snapshot every price/entitlement revision so existing partners keep historical terms).
3. Add `public.partner_zones` (Domestic `India` state/district/pincode/radius_km and `International` country/state/city, `is_exclusive`, `is_active`, `base_surcharge`, `assigned_partner_id`, `assigned_application_id`, overlap helpers).
4. Add `public.partner_applications` (application lifecycle, state machine, Individual/Business fields, masked PAN/GSTIN, funding mode `self_funded|loan`, selected `zone_id`/`plan_code`, pricing snapshot, resume token hash, linked `partner_id`, reviewer assignment, internal & public notes, timestamps).
5. Add `public.partner_kyc_records` (token_ref, aadhaar_last4, aadhaar_hash, pan_masked, pan_hash, gstin, business_reg_number, statuses `pending|verified|rejected|resubmit_required`, provider, verification_notes, verified_by/at). Never stores plaintext Aadhaar!
6. Add `public.partner_onboarding_otps` (Email & Mobile OTP challenges with SHA-256 code hash, `attempts`, `max_attempts`, expiry, cooldown, verified timestamp).
7. Add `public.partner_documents` (links uploaded KYC/financial/business docs in `master-assets` storage with status & reviewer feedback).
8. Add `public.partner_loan_applications` & `public.partner_loan_reviews` (financial profile, annual income/turnover tier, budget, loan reference `LOAN-ESH-...`, status, reviewer, public/internal comments).
9. Add `public.partner_payments` (order/payment refs, base/tax/discount/surcharge/total calculated server-side, method `upi|card|netbanking|bank_transfer`, idempotency key, webhook verified flag, status `initiated|pending|successful|failed|refunded|partially_refunded`, receipt number).
10. Add `public.partner_status_history` (immutable audit of all onboarding/KYC/loan/activation transitions) & `public.partner_onboarding_configs` (editable financial tiers, prerequisites JSONB, SLA text, tax %, UPI VPA).
11. Seed granular RBAC permissions in `public.master_permissions` and grant to appropriate roles (`PLATFORM_OWNER`, `PLATFORM_SUPER_ADMIN`, etc.) + enable RLS & `service_role` policies.
