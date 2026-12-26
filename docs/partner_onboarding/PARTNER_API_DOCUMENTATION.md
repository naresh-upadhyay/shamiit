# EduSHAMIIT Partner Onboarding & Admin API Documentation

Router file: `api/app/routers/partner_onboarding.py` (36 HTTP endpoints mounted in `api/app/main.py`).

## 1. Public & Self-Serve Onboarding Endpoints (`/api/v1/partners/*`)
Draft endpoints require the `X-Onboarding-Token` header issued when creating the draft via `POST /api/v1/partners/applications`.

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/v1/partners/public/program` | Returns active EduSHAMIIT partner plans, DB-configured financial ranges, prerequisites & FAQs. |
| `POST` | `/api/v1/partners/applications` | Creates persistent onboarding draft (`ESH-PART-YYYY-XXXX`) and one-time `resume_token`. |
| `GET` | `/api/v1/partners/applications/{app_id}` | Loads sanitized application, masked KYC record, documents, and loan summary (`X-Onboarding-Token`). |
| `PUT` | `/api/v1/partners/applications/{app_id}/personal-details` | Saves Step 1 Individual/Business profile & tokenized PAN/Aadhaar/GSTIN KYC (`X-Onboarding-Token`). |
| `POST` | `/api/v1/partners/verification/send-otp` | Dispatches Email or Mobile OTP with 25-30s resend cooldown; OTP hash stored in `partner_onboarding_otps`. |
| `POST` | `/api/v1/partners/verification/verify-otp` | Verifies OTP with max-5 attempt brute-force lockout (`429`). |
| `POST` | `/api/v1/partners/applications/{app_id}/documents` | Uploads KYC / requested loan documents (`.pdf`, `.png`, `.jpg`, `.jpeg`, `.webp`, <=10 MB) to `master-assets`. |
| `PUT` | `/api/v1/partners/financial/{app_id}` | Saves Step 2 earning/turnover/budget details and `funding_type` (`self_funded` / `loan`). |
| `GET` | `/api/v1/partners/zones/available` | Lists active catalog territories in `partner_zones`. |
| `POST` | `/api/v1/partners/zones/check` | Calls `fn_check_partner_zone_availability` to detect exclusive zone conflicts before selection. |
| `PUT` | `/api/v1/partners/zones/select` | Saves dedicated/non-dedicated territory preference and computed surcharge. |
| `GET` | `/api/v1/partners/plans` | Lists active EduSHAMIIT DB plans ordered by `sort_order`. |
| `PUT` | `/api/v1/partners/plans/select` | Selects plan & computes server-authoritative pricing + GST breakdown. |
| `POST` | `/api/v1/partners/payments/initiate` | Creates payment order (Razorpay if Vault/env configured + UPI QR payload) on Self-Funded track. |
| `POST` | `/api/v1/partners/payments/verify` | Verifies Razorpay signature OR records UPI/Bank UTR reference awaiting Finance verification. |
| `POST` | `/api/v1/partners/payments/webhook` | HMAC-SHA256 verified webhook handler (`X-Razorpay-Signature` / `X-SHAMIIT-Webhook-Signature`) with replay protection & idempotent partner activation. |
| `POST` | `/api/v1/partners/loans/submit` | Submits loan financing request (`LOAN-ESH-...`) when `funding_type='loan'`. |
| `GET` | `/api/v1/partners/tracking/{lookup_ref}` | Public sanitized status & timeline lookup by Application Code or Loan Reference (excludes `internal_notes` and `resume_token_hash`). |
| `GET` | `/api/v1/partners/tracking/{lookup_ref}/summary` | Printable HTML summary download for the application/loan. |

## 2. Admin Governance Endpoints (`/api/v1/admin/partners/*`)
All endpoints enforce HQ SHAMIIT Company staff (`_require_hq_admin`) and fine-grained RBAC `partner.*` permissions:
- `GET /api/v1/admin/partners/dashboard`
- `GET /api/v1/admin/partners/applications`, `GET /api/v1/admin/partners/applications/{app_id}`, `POST /api/v1/admin/partners/applications/{app_id}/review`
- `GET /api/v1/admin/partners/kyc`, `POST /api/v1/admin/partners/kyc/{kyc_id}/decision`
- `GET /api/v1/admin/partners/loans`, `POST /api/v1/admin/partners/loans/{loan_id}/decision`
- `GET /api/v1/admin/partners/zones`, `POST /api/v1/admin/partners/zones`
- `GET /api/v1/admin/partners/plans`, `POST /api/v1/admin/partners/plans`
- `GET /api/v1/admin/partners/payments`, `POST /api/v1/admin/partners/payments/{payment_id}/reconcile`
- `POST /api/v1/admin/partners/activation/{app_id}`
- `GET /api/v1/admin/partners/settings`, `PUT /api/v1/admin/partners/settings/{config_key}`
- `GET /api/v1/admin/partners/audit-logs`, `GET /api/v1/admin/partners/reports/export`
