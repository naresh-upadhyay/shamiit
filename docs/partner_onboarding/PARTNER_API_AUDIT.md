# PARTNER_API_AUDIT.md

## 1. Existing Master APIs Inspected
- **`api/app/routers/partners.py` (`/api/master/*`)**:
  - `GET /api/master/dashboard`, `GET / POST / PUT / DELETE /api/master/partners`, `/restore`, `/status`, `/rotate-key`, `/entitlements`, `/telemetry`, `/domains`, `/invoices`, `/support-sessions`.
  - Uses `exec_one` / `exec_sql`, `require_permission("master.partners.*")`, `record_audit_log`, `emit_company_usecase_notifications`, and `_sync_partner_owner_and_federated_edge`.
- **`api/app/routers/auth.py`**:
  - `GET /api/auth/activate-partner/{token}`, `POST /api/auth/activate-partner/resend`, `POST /api/auth/activate-partner` (handles GoTrue user provisioning + Edge sync + welcome links).
- **`api/app/platform/subscriptions.py`**:
  - `GET /api/platform/subscriptions/billing/gateway-config`, Razorpay HMAC-SHA256 verification pattern (`_resolve_razorpay_credentials()` loading `RAZORPAY_KEY_ID` / `RAZORPAY_SECRET` / `RAZORPAY_WEBHOOK_SECRET` from Vault Secrets).
- **`api/app/services/upi_service.py` & `api/app/services/email_service.py` & `api/app/services/whatsapp_service.py`**:
  - UPI deep link / QR data string generation, SMTP email dispatch, Gupshup WhatsApp integration, and `sms_gateway` event queue already exist.

## 2. Target Partner Onboarding & Admin API Architecture
All new routes are implemented in `api/app/routers/partner_onboarding.py` (registered in `api/app/main.py`) using existing auth/RBAC, Pydantic v2 validation, DB stored procedures/transactions, Vault secrets, and audit logging:

### Public & Onboarding Flow (`/api/v1/partners/*`)
- `GET /api/v1/partners/public/program`: Live DB plans, territory rules, financial options, FAQs, SLA config.
- `POST /api/v1/partners/applications`: Create draft or resume by `application_id` + `resume_token` / email.
- `GET /api/v1/partners/applications/{app_id}`: Resume persisted state across steps (Aadhaar/OTP always masked/redacted).
- `PUT /api/v1/partners/applications/{app_id}/personal-details`: Save Individual or Business details + conditional validation.
- `POST /api/v1/partners/verification/send-otp` & `POST /api/v1/partners/verification/verify-otp`: Independent Email & Mobile OTP with 30s cooldown, 10m TTL, max 5 attempts; OTP is NEVER returned in responses.
- `POST /api/v1/partners/kyc/submit`: Tokenized/last-4 Aadhaar KYC + PAN/GSTIN validation + consent capture -> advances state machine.
- `POST /api/v1/partners/applications/{app_id}/documents` & `GET /api/v1/partners/documents/{doc_id}/signed-url`: MIME/size validated upload to `master-assets` storage; signed access.
- `PUT /api/v1/partners/financial/{app_id}`: Save income/turnover/budget + `funding_type` (`self_funded` vs `loan`).
- `GET /api/v1/partners/zones/available`, `POST /api/v1/partners/zones/check`, `PUT /api/v1/partners/zones/select`: Domestic/International lookup + exclusive territory conflict detection.
- `GET /api/v1/partners/plans`, `PUT /api/v1/partners/plans/select`: DB-calculated totals (base + zone surcharge + GST).
- `POST /api/v1/partners/payments/initiate`, `POST /api/v1/partners/payments/verify`, `POST /api/v1/partners/payments/webhook`: Server-calculated order creation (Razorpay order when configured + UPI QR string + bank ref fallback), cryptographic HMAC verification & idempotent reconciliation -> triggers atomic Partner Activation.
- `POST /api/v1/partners/loans/submit`: Creates `LOAN-ESH-...` application, sets `LOAN_SUBMITTED`, notifies Finance/Admin reviewers.
- `GET /api/v1/partners/tracking/{app_code}` & `GET /api/v1/partners/tracking/{app_code}/summary`: Public status tracker with timeline, recent updates, public reviewer notes, missing doc prompts, and printable summary download.

### Admin Integration (`/api/v1/admin/partners/*`)
- `GET /api/v1/admin/partners/dashboard`: Aggregated DB metrics & time-series charts.
- `GET /api/v1/admin/partners/applications`, `GET .../{id}`, `POST .../{id}/review`, `GET .../{id}/summary`: Filterable queue + reviewer assignment + approve/reject/request info/notes.
- `GET /api/v1/admin/partners/kyc`, `POST /api/v1/admin/partners/kyc/{id}/decision`: Masked Aadhaar/PAN KYC verification & document request actions.
- `GET /api/v1/admin/partners/loans`, `POST /api/v1/admin/partners/loans/{id}/decision`: Finance reviewer assignment, doc requests, approve/reject, public & internal comments.
- `GET / POST / PUT / PATCH /api/v1/admin/partners/zones`: Full territory CRUD + overlap check + forced override with mandatory reason.
- `GET / POST / PUT /api/v1/admin/partners/plans` & `/plans/{code}/versions`: Dynamic plan pricing, benefits, tax, exclusivity, and versioned snapshots.
- `GET /api/v1/admin/partners/payments`, `POST .../{id}/reconcile`, `POST .../{id}/refund`: Transaction ledger, verification, reconciliation, refunds, GST invoice receipts.
- `POST /api/v1/admin/partners/activation/{app_id}`: Configurable prerequisite evaluator & idempotent activation into `master_partners`, invitations, domains, entitlements, and Central/EduSHAMIIT sync.
- `GET / PUT /api/v1/admin/partners/settings` & `GET /api/v1/admin/partners/audit-logs` & `/reports`.
