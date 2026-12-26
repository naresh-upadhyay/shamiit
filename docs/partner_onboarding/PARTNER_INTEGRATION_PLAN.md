# PARTNER_INTEGRATION_PLAN.md

## 1. End-to-End Execution Strategy
Zero parallel silos: integrate directly into the existing Master FastAPI backend (`api/app`), Master PostgreSQL schema (`database/migrations/086_...sql`), Master public storefront (`ui/master_app/lib/screens/public`), Auth (`partner/login`, `partner/activate`), and existing Master Admin console (`PlatformShellScreen`).

## 2. Database & Migrations (Migration 086)
- Extend `partner_plans` with full commercialization & exclusivity metadata; seed Starter (`₹99,000`), Premium (`₹1,99,000`), Advance (`₹2,99,000`) plus `partner_plan_versions` snapshot log.
- Create `partner_zones`, `partner_applications`, `partner_kyc_records`, `partner_onboarding_otps`, `partner_documents`, `partner_loan_applications`, `partner_loan_reviews`, `partner_payments`, `partner_status_history`, `partner_onboarding_configs`.
- Seed RBAC permissions (`partner.*` + grant onto existing Master Admin/Owner roles).
- Implement PostgreSQL state-machine transition helper & overlap-checking / idempotent partner activation helper.

## 3. FastAPI Backend (`api/app/routers/partner_onboarding.py`)
- Implement explicit server-side state machine transitions (`fn_validate_partner_app_transition`).
- Enforce server-side price + GST computation (never accept price from client payloads).
- Mask all Aadhaar (last 4 digits + irreversible token/hash), PAN (`ABCDE****F`), and OTP codes in responses and audit logs.
- Dispatch notifications across Email (`email_service`), SMS (`sms_gateway`), WhatsApp (`whatsapp_service`), and In-App (`notification_hub`) for both Applicants and Company Admin Reviewers.
- Integrate idempotent activation directly with `master_partners`, `partner_subscriptions`, `partner_domains`, `partner_invitations`, Central Identity (`ensure_central_org`, `ensure_central_identity_membership`), and `_sync_partner_owner_and_federated_edge`.

## 4. Flutter Public & Auth UI (`ui/master_app`)
- Build shared `ShamiitPartnerOnboardingShell` (Midnight Navy `#080D22`, Deep Navy `#101735`, Electric Violet `#853BFF`, Cyan `#19D5F2`, glowing 3D hero, top nav bar + 4-step progress indicator + glass sidebar) matching `D:\SHAMIIT\onboarding ui\*.png`.
- Hook EduSHAMIIT product page (`/edushamiit`, `/school-erp`, `/product/edushamiit-erp`, product cards) to `/partner-program` and `/partner/onboarding/personal-details`.
- Implement all 10 routes cleanly in `app_router.dart` (`NoTransitionPage` / `DeferredScreen` with proper `publicAuthPaths` allowance and query param deep links).
- Support "Save & Continue Later" (`SharedPreferences` resume token + backend draft persistence so users can resume seamlessly across page reloads).

## 5. Existing Admin Console Integration (`PlatformShellScreen`)
- Add `Partner Onboarding & Hub` (`/platform/partners/hub`) under `PARTNERS & ECOSYSTEM` in `PlatformShellScreen` and index all 10+ sub-tabs in `GlobalSearchPalette` (`Ctrl+K`).
- Connect Admin tabs cleanly to `/platform/institutes/:id`, `/platform/domains`, `/platform/subscriptions`, `/platform/audit-logs`, and `/platform/notifications` so public submissions, KYC updates, loan reviews, payments, zones, plans, and activations sync bidirectionally in real time.

## 6. Verification Plan
- **Backend & Security Pytest**: `test_partner_onboarding_lifecycle_e2e.py` covering Scenario A (Self-Funded Individual & Business end-to-end activation), Scenario B (Loan application -> Admin review -> Doc request -> Applicant re-upload -> Finance approve -> Activation), Scenario C (Admin KYC/Zones overlap/Plan versioning/Payment webhook signature/Refund/RBAC), OTP brute-force lockout, tampered webhook replay prevention, invalid state transition rejection, cross-partner/school isolation.
- **Flutter Analyze & Widget Tests**: Verify `flutter analyze` and responsive widget tests (Mobile 390x844 & Desktop 1440x900) for all new public onboarding screens and Admin Partner Hub tabs.
