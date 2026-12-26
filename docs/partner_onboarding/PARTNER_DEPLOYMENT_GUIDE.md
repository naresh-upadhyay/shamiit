# EduSHAMIIT Partner Onboarding Ecosystem — Deployment Guide

## 1. Database Migration Deployment
Apply `database/migrations/086_partner_onboarding_ecosystem.sql` idempotently during CI/CD or manual DB upgrade:
- `086` uses `IF NOT EXISTS`, `CREATE OR REPLACE FUNCTION`, and `ON CONFLICT DO NOTHING` / `DO UPDATE` so repeated execution is safe.
- Ensure Vault / Environment contains:
  - `RAZORPAY_KEY_ID`, `RAZORPAY_SECRET`, `RAZORPAY_WEBHOOK_SECRET` (optional until live gateway activation; manual UPI QR VPA fallback stays operational without them).
  - SMTP/SES credentials for Email OTP & notifications and WhatsApp/SMS gateway settings if live carrier dispatch is desired.

## 2. Backend Deployment (`api/`)
- Updated files:
  - `api/app/routers/partner_onboarding.py`
  - `api/app/services/notification_hub.py`
  - `api/app/main.py`
- Verify after restart:
  - `GET /health` -> `200 OK`
  - `GET /api/v1/partners/public/program` -> returns `edushamiit_starter`, `edushamiit_premium`, `edushamiit_advance`, plus DB `financial_ranges` and `activation_prerequisites`.

## 3. Frontend Web / Desktop Deployment (`ui/master_app` + `ui/shamiit_core`)
- Updated files:
  - `ui/shamiit_core/lib/services/master_api_service.dart`
  - `ui/master_app/lib/screens/public/partner_onboarding/*` (6 files)
  - `ui/master_app/lib/platform/screens/platform_partner_management_screen.dart`
  - `ui/master_app/lib/app_router.dart`
  - `ui/master_app/lib/screens/public/products_about_screens.dart`
  - `ui/master_app/lib/platform/platform_shell_screen.dart`
  - `ui/master_app/lib/platform/global_search_palette.dart`
- Build Flutter Web:
  `cd ui/master_app && flutter build web --release`

## 4. Rollback & Operations Notes
- All onboarding & review actions emit structured audit rows (`partner_status_history`, `master_audit_logs`) and preserve soft-delete recovery on `partner_applications` and `master_partners`.
- Zone allocation conflicts can be overridden only with explicit `override_reason`, logged in `master_audit_logs`.
