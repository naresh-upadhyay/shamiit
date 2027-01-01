"""Comprehensive End-to-End & Security Tests for EduSHAMIIT Partner Onboarding & Admin Lifecycle."""

from __future__ import annotations

import hashlib
import hmac
import json
import os
import re
import secrets
import sys
from pathlib import Path
from typing import Dict, List

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _cleanup_onboarding_test_artifacts(app_ids: list[str], partner_ids: list[str], zone_ids: list[str], emails: list[str], plan_codes: list[str]):
    """Idempotently remove all synthetic rows created during tests."""
    for pid in partner_ids:
        if not pid:
            continue
        for q in (
            "DELETE FROM public.partner_zone_assignments WHERE partner_id = %s::uuid;",
            "DELETE FROM public.partner_licenses WHERE partner_id = %s::uuid;",
            "DELETE FROM public.partner_invoices WHERE partner_id = %s::uuid;",
            "DELETE FROM public.institute_subscriptions WHERE institute_id = %s::uuid;",
            "DELETE FROM public.partner_domains WHERE partner_id = %s::uuid;",
            "DELETE FROM public.partner_invitations WHERE partner_id = %s::uuid;",
            "DELETE FROM public.partner_agreements WHERE partner_id = %s::uuid;",
            "DELETE FROM public.master_audit_logs WHERE target_id = %s::uuid;",
        ):
            try:
                exec_sql_sync(q, (pid,), fetch=False)
            except Exception:
                pass
    for aid in app_ids:
        if not aid:
            continue
        for q in (
            "DELETE FROM public.partner_payment_events WHERE payment_id IN (SELECT id FROM public.partner_payments WHERE application_id = %s::uuid);",
            "DELETE FROM public.partner_payments WHERE application_id = %s::uuid;",
            "DELETE FROM public.partner_loan_reviews WHERE loan_application_id IN (SELECT id FROM public.partner_loan_applications WHERE application_id = %s::uuid);",
            "DELETE FROM public.partner_loan_applications WHERE application_id = %s::uuid;",
            "DELETE FROM public.partner_documents WHERE application_id = %s::uuid;",
            "DELETE FROM public.partner_kyc_records WHERE application_id = %s::uuid;",
            "DELETE FROM public.partner_onboarding_otps WHERE application_id = %s::uuid;",
            "DELETE FROM public.partner_status_history WHERE application_id = %s::uuid;",
            "DELETE FROM public.partner_zone_assignments WHERE application_id = %s::uuid;",
            "DELETE FROM public.partner_licenses WHERE application_id = %s::uuid;",
            "DELETE FROM public.partner_applications WHERE id = %s::uuid;",
        ):
            try:
                exec_sql_sync(q, (aid,), fetch=False)
            except Exception:
                pass
    for zid in zone_ids:
        if zid:
            try:
                exec_sql_sync("DELETE FROM public.partner_zones WHERE id = %s::uuid;", (zid,), fetch=False)
            except Exception:
                pass
    for pid in partner_ids:
        if pid:
            try:
                exec_sql_sync("DELETE FROM public.master_partners WHERE id = %s::uuid;", (pid,), fetch=False)
            except Exception:
                pass
    for pc in plan_codes:
        if pc:
            try:
                exec_sql_sync("DELETE FROM public.partner_plan_versions WHERE plan_id IN (SELECT id FROM public.subscription_plans WHERE code = %s);", (pc,), fetch=False)
                exec_sql_sync("DELETE FROM public.subscription_plan_student_tiers WHERE plan_id IN (SELECT id FROM public.subscription_plans WHERE code = %s);", (pc,), fetch=False)
                exec_sql_sync("DELETE FROM public.subscription_plans WHERE code = %s;", (pc,), fetch=False)
            except Exception:
                pass
    for em in emails:
        if em:
            try:
                exec_sql_sync("DELETE FROM public.platform_notifications WHERE title ILIKE %s OR message ILIKE %s;", (f"%{em}%", f"%{em}%"), fetch=False)
            except Exception:
                pass


def test_partner_onboarding_self_funded_loan_zone_plan_and_security(monkeypatch):
    suffix = secrets.token_hex(4)
    email_sf = f"sf_partner_{suffix}@example.com"
    phone_sf = f"+91981111{suffix[:4].upper()}"
    # Ensure phone_sf is numeric 10+ digits
    digits = "".join(str(ord(c) % 10) for c in suffix[:4])
    phone_sf = f"+91981111{digits}"
    email_loan = f"loan_partner_{suffix}@example.com"
    phone_loan = f"+91982222{digits}"
    custom_plan_code = f"edushamiit_test_{suffix}"
    test_pin = f"2013{digits[:2]}"
    test_zone_code = f"IN-TST-{suffix.upper()}"

    app_ids: list[str] = []
    partner_ids: list[str] = []
    zone_ids: list[str] = []
    plan_codes: list[str] = [custom_plan_code]
    captured_otps: dict[str, str] = {}

    class _FakeEmailSvc:
        def send_email(self, to_email: str, subject: str, html_content: str, **_kw):
            m = re.search(r"OTP is\s+(\d{6})\b", html_content)
            if m:
                captured_otps[f"email:{to_email.lower()}"] = m.group(1)
            return True

    async def _fake_wa(phone: str, msg: str):
        m = re.search(r"OTP is\s+(\d{6})\b", msg)
        if m:
            captured_otps[f"mobile:{phone}"] = m.group(1)
        return {"success": True}

    monkeypatch.setattr("app.routers.partner_onboarding.get_email_service", lambda: _FakeEmailSvc())
    monkeypatch.setattr("app.services.whatsapp_service.send_whatsapp_message", _fake_wa)
    monkeypatch.setenv("RAZORPAY_WEBHOOK_SECRET", f"whsec_test_{suffix}")

    try:
        owner_email, owner_password = owner_creds()
        with TestClient(app) as client:
            # 0. Security: Unauthenticated admin endpoint must fail closed
            unauth_admin = client.get("/api/v1/admin/partners/dashboard")
            assert unauth_admin.status_code in (401, 403), unauth_admin.text

            # Authenticate Admin Owner
            login = client.post("/api/auth/login", json={"email": owner_email, "password": owner_password})
            assert login.status_code == 200, login.text
            admin_hdrs = {"Authorization": f"Bearer {login.json()['data']['token']}"}

            # 1. Public Partner Program loads dynamic DB plans, lookup catalogs & CMS-synced support contact
            boot_cms = client.get("/api/public/website/bootstrap?lite=1")
            cms_footer = (boot_cms.json().get("data") or {}).get("settings", {}).get("footer") or {}
            prog = client.get("/api/v1/partners/public/program")
            assert prog.status_code == 200, prog.text
            prog_data = prog.json()["data"]
            sup = prog_data.get("support") or {}
            assert sup.get("phone") != "+91 98765 43210"
            assert sup.get("email") != "partners@edushamiit.com"
            if cms_footer.get("phone"):
                assert sup.get("phone") == cms_footer["phone"]
            if cms_footer.get("email"):
                assert sup.get("email") == cms_footer["email"]
            plan_list = prog_data["plans"]
            assert len(plan_list) >= 3
            assert any(p["code"] == "edushamiit_starter" for p in plan_list)
            assert any(p["code"] == "edushamiit_premium" for p in plan_list)
            assert any(p["code"] in ("edushamiit_advance", "edushamiit_growth") for p in plan_list)
            lookups = prog_data.get("lookups") or {}
            for req_key in (
                "GENDER",
                "INDIA_STATE",
                "PARTNER_BUSINESS_TYPE",
                "PARTNER_SALARY_RANGE",
                "PARTNER_TURNOVER_RANGE",
                "PARTNER_INVESTMENT_BUDGET",
                "PARTNER_BUSINESS_CATEGORY",
                "PARTNER_EXPERIENCE",
                "PARTNER_COUNTRY",
                "PARTNER_COVERAGE_RADIUS",
            ):
                assert isinstance(lookups.get(req_key), list) and len(lookups[req_key]) > 0, (
                    f"Missing DB lookup key {req_key} in /api/v1/partners/public/program"
                )
            for pub_key in ("INDIA_STATE", "PARTNER_BUSINESS_TYPE"):
                lk_res = client.get(f"/api/public/lookups/{pub_key}")
                assert lk_res.status_code == 200, lk_res.text
                lk_items = lk_res.json().get("data") or []
                assert len(lk_items) > 0, f"Public lookup {pub_key} returned empty"

            # Seed an isolated test exclusive zone via Admin API so production zones aren't touched
            z_create = client.post(
                "/api/v1/admin/partners/zones",
                headers=admin_hdrs,
                json={
                    "zone_code": test_zone_code,
                    "zone_name": f"Test Zone {suffix}",
                    "zone_type": "domestic",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "district": "Gautam Buddha Nagar",
                    "city": "Noida",
                    "pincode": test_pin,
                    "coverage_radius_km": 25,
                    "is_exclusive": True,
                    "availability_status": "available",
                    "zone_surcharge": 5000.0,
                },
            )
            assert z_create.status_code == 200, z_create.text
            test_zone_id = z_create.json()["data"]["id"]
            zone_ids.append(test_zone_id)

            # =====================================================================
            # SCENARIO A: Self-Funded Individual Partner + Pre-Draft Email OTP Gate + Lockout + Signed Webhook
            # =====================================================================
            # 0. Creating an empty draft WITHOUT verified email MUST fail closed (403)
            unver_c = client.post("/api/v1/partners/applications", json={"registration_type": "individual"})
            assert unver_c.status_code == 403, unver_c.text

            # Send Pre-Draft Email OTP -> must succeed with draft_created=False and zero DB draft rows
            s_pre = client.post(
                "/api/v1/partners/verification/send-otp",
                json={"channel": "email", "target_value": email_sf},
            )
            assert s_pre.status_code == 200, s_pre.text
            assert s_pre.json()["data"].get("draft_created") is False
            assert "otp" not in json.dumps(s_pre.json()["data"]).lower()
            no_draft_row = exec_one_sync(
                "SELECT id FROM public.partner_applications WHERE LOWER(email) = LOWER(%s);",
                (email_sf,),
            )
            assert no_draft_row is None, "Pre-draft email OTP must NOT create partner_applications row"

            # Verify Pre-Draft OTP Brute-Force Lockout (5 wrong tries -> 429)
            for _attempt in range(4):
                w = client.post(
                    "/api/v1/partners/verification/verify-otp",
                    json={"channel": "email", "target_value": email_sf, "otp_code": "000000"},
                )
                assert w.status_code == 400
            lock = client.post(
                "/api/v1/partners/verification/verify-otp",
                json={"channel": "email", "target_value": email_sf, "otp_code": "000000"},
            )
            assert lock.status_code == 429, lock.text

            # Clear cooldown on pre-draft challenge to issue fresh OTP and verify real OTP code
            exec_sql_sync(
                "UPDATE public.partner_email_verification_challenges SET created_at = NOW() - INTERVAL '1 minute' WHERE LOWER(email) = LOWER(%s);",
                (email_sf,),
                fetch=False,
            )
            s_pre2 = client.post(
                "/api/v1/partners/verification/send-otp",
                json={"channel": "email", "target_value": email_sf},
            )
            assert s_pre2.status_code == 200, s_pre2.text
            real_email_otp = captured_otps[f"email:{email_sf.lower()}"]
            v_pre = client.post(
                "/api/v1/partners/verification/verify-otp",
                json={"channel": "email", "target_value": email_sf, "otp_code": real_email_otp},
            )
            assert v_pre.status_code == 200 and v_pre.json()["data"]["email_verified"] is True
            em_ver_tok = v_pre.json()["data"]["email_verification_token"]

            # Create verified draft now using email_verification_token
            c1 = client.post(
                "/api/v1/partners/applications",
                json={
                    "registration_type": "individual",
                    "email": email_sf,
                    "email_verification_token": em_ver_tok,
                },
            )
            assert c1.status_code == 200, c1.text
            app1 = c1.json()["data"]
            assert app1.get("email_verified") is True
            app1_id = app1["id"]
            app1_tok = app1["resume_token"]
            app1_hdrs = {"X-Onboarding-Token": app1_tok}
            app_ids.append(app1_id)

            # Verify missing token is blocked on private application endpoints
            bad_get = client.get(f"/api/v1/partners/applications/{app1_id}")
            assert bad_get.status_code in (401, 403), bad_get.text

            # Save Personal & KYC Details
            raw_aadhaar = "456789012345"
            p1 = client.put(
                f"/api/v1/partners/applications/{app1_id}/personal-details",
                headers=app1_hdrs,
                json={
                    "registration_type": "individual",
                    "full_name": f"Aarav Sharma {suffix}",
                    "date_of_birth": "1992-05-15",
                    "email": email_sf,
                    "phone": phone_sf,
                    "address": "Sector 62, Noida",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "district": "Gautam Buddha Nagar",
                    "pincode": test_pin,
                    "pan_number": "ABCDE1234F",
                    "aadhaar_number": raw_aadhaar,
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            )
            assert p1.status_code == 200, p1.text
            p1_data = p1.json()["data"]
            assert raw_aadhaar not in json.dumps(p1_data), "Raw Aadhaar must NEVER be returned"
            g1 = client.get(f"/api/v1/partners/applications/{app1_id}", headers=app1_hdrs)
            assert g1.status_code == 200, g1.text
            g1_data = g1.json()["data"]
            assert raw_aadhaar not in json.dumps(g1_data), "Raw Aadhaar must NEVER be returned in GET"
            assert g1_data["kyc"]["aadhaar_last4"] == "2345"

            # Verify DB has NO plaintext Aadhaar column storing raw Aadhaar
            kyc_db = exec_one_sync("SELECT pan_masked, aadhaar_last4 FROM public.partner_kyc_records WHERE application_id = %s::uuid;", (app1_id,))
            assert kyc_db and kyc_db["aadhaar_last4"] == "2345" and kyc_db["pan_masked"].startswith("ABCDE****")

            # Mobile OTP (optional verification on verified draft)
            s_mob = client.post(
                "/api/v1/partners/verification/send-otp",
                headers=app1_hdrs,
                json={"application_id": app1_id, "channel": "mobile", "target_value": phone_sf},
            )
            assert s_mob.status_code == 200, s_mob.text
            real_mob_otp = captured_otps[f"mobile:{phone_sf}"]
            v_mob = client.post(
                "/api/v1/partners/verification/verify-otp",
                headers=app1_hdrs,
                json={"application_id": app1_id, "channel": "mobile", "otp_code": real_mob_otp},
            )
            assert v_mob.status_code == 200 and v_mob.json()["data"]["phone_verified"] is True

            # Financial Step (Self-Funded)
            fin1 = client.put(
                f"/api/v1/partners/financial/{app1_id}",
                headers=app1_hdrs,
                json={
                    "earning_type": "Business Owner",
                    "annual_income_range": "25-50L",
                    "investment_budget": "2-5L",
                    "funding_type": "self_funded",
                },
            )
            assert fin1.status_code == 200, fin1.text

            # Zone check & select
            zchk = client.post(
                "/api/v1/partners/zones/check",
                json={
                    "application_id": app1_id,
                    "wants_dedicated_zone": True,
                    "zone_type": "domestic",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "district": "Gautam Buddha Nagar",
                    "pincode": test_pin,
                },
            )
            assert zchk.status_code == 200 and zchk.json()["data"]["available"] is True
            zsel = client.put(
                "/api/v1/partners/zones/select",
                headers=app1_hdrs,
                json={
                    "application_id": app1_id,
                    "wants_dedicated_zone": True,
                    "zone_type": "domestic",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "district": "Gautam Buddha Nagar",
                    "pincode": test_pin,
                    "zone_id": test_zone_id,
                    "coverage_radius_km": 25,
                },
            )
            assert zsel.status_code == 200, zsel.text

            # Select DB Plan
            psel = client.put(
                "/api/v1/partners/plans/select",
                headers=app1_hdrs,
                json={"application_id": app1_id, "plan_code": "edushamiit_premium"},
            )
            assert psel.status_code == 200, psel.text

            # Initiate Payment
            pinit = client.post(
                "/api/v1/partners/payments/initiate",
                headers=app1_hdrs,
                json={"application_id": app1_id, "payment_method": "upi"},
            )
            assert pinit.status_code == 200, pinit.text
            pay_data = pinit.json()["data"]["payment"]
            tx_ref = pay_data["transaction_ref"]

            # Forged webhook must fail 401
            webhook_payload = json.dumps({
                "event_id": f"evt_{suffix}_1",
                "event": "payment.captured",
                "transaction_ref": tx_ref,
                "payment_id": f"pay_rzp_{suffix}",
            }).encode()
            forged = client.post(
                "/api/v1/partners/payments/webhook",
                content=webhook_payload,
                headers={"X-Razorpay-Signature": "forged_bad_sig", "Content-Type": "application/json"},
            )
            assert forged.status_code == 401, forged.text

            # Valid HMAC webhook activates partner idempotently
            valid_sig = hmac.new(f"whsec_test_{suffix}".encode(), webhook_payload, hashlib.sha256).hexdigest()
            wh_ok = client.post(
                "/api/v1/partners/payments/webhook",
                content=webhook_payload,
                headers={"X-Razorpay-Signature": valid_sig, "Content-Type": "application/json"},
            )
            assert wh_ok.status_code == 200, wh_ok.text
            wh_body = wh_ok.json()["data"]
            assert wh_body["payment_status"] == "successful"
            partner_id_1 = wh_body["activation"]["partner_id"]
            assert partner_id_1
            partner_ids.append(partner_id_1)

            # Duplicate webhook replay must safely ignore
            wh_dup = client.post(
                "/api/v1/partners/payments/webhook",
                content=webhook_payload,
                headers={"X-Razorpay-Signature": valid_sig, "Content-Type": "application/json"},
            )
            assert wh_dup.status_code == 200 and wh_dup.json().get("duplicate_ignored") is True

            # Zone conflict detection: another applicant checking the same exclusive pincode must be told unavailable!
            conflict_chk = client.post(
                "/api/v1/partners/zones/check",
                json={
                    "wants_dedicated_zone": True,
                    "zone_type": "domestic",
                    "country": "India",
                    "pincode": test_pin,
                },
            )
            assert conflict_chk.status_code == 200
            assert conflict_chk.json()["data"]["available"] is False, conflict_chk.text

            # =====================================================================
            # SCENARIO B: Business Loan Applicant -> Admin Doc Request -> Upload -> Approve -> Activate
            # =====================================================================
            assert client.post("/api/v1/partners/verification/send-otp", json={"channel": "email", "target_value": email_loan}).status_code == 200
            v_em2 = client.post(
                "/api/v1/partners/verification/verify-otp",
                json={"channel": "email", "target_value": email_loan, "otp_code": captured_otps[f"email:{email_loan.lower()}"]},
            )
            assert v_em2.status_code == 200, v_em2.text
            c2 = client.post(
                "/api/v1/partners/applications",
                json={
                    "registration_type": "business",
                    "email": email_loan,
                    "email_verification_token": v_em2.json()["data"]["email_verification_token"],
                },
            )
            assert c2.status_code == 200, c2.text
            app2_id = c2.json()["data"]["id"]
            app2_hdrs = {"X-Onboarding-Token": c2.json()["data"]["resume_token"]}
            app_ids.append(app2_id)

            p2 = client.put(
                f"/api/v1/partners/applications/{app2_id}/personal-details",
                headers=app2_hdrs,
                json={
                    "registration_type": "business",
                    "legal_business_name": f"EduScale Systems Pvt Ltd {suffix}",
                    "business_type": "Private Limited",
                    "authorized_representative": f"Meera Nair {suffix}",
                    "gstin": "29AABCE5678G1Z5",
                    "email": email_loan,
                    "phone": phone_loan,
                    "address": "MG Road, Bengaluru",
                    "country": "India",
                    "state": "Karnataka",
                    "district": "Bengaluru Urban",
                    "pincode": "560001",
                    "pan_number": "AABCE5678G",
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            )
            assert p2.status_code == 200, p2.text

            # Verify Mobile OTP
            assert client.post("/api/v1/partners/verification/send-otp", headers=app2_hdrs, json={"application_id": app2_id, "channel": "mobile", "target_value": phone_loan}).status_code == 200
            assert client.post("/api/v1/partners/verification/verify-otp", headers=app2_hdrs, json={"application_id": app2_id, "channel": "mobile", "otp_code": captured_otps[f"mobile:{phone_loan}"]}).status_code == 200

            assert client.put(
                f"/api/v1/partners/financial/{app2_id}",
                headers=app2_hdrs,
                json={
                    "earning_type": "Private Limited",
                    "business_category": "EdTech Distribution",
                    "annual_turnover_range": "50L-1Cr",
                    "business_experience": "4+ years",
                    "investment_budget": "1-3L",
                    "funding_type": "loan",
                },
            ).status_code == 200

            # Non-dedicated zone + Starter plan
            assert client.put(
                "/api/v1/partners/zones/select",
                headers=app2_hdrs,
                json={"application_id": app2_id, "wants_dedicated_zone": False},
            ).status_code == 200
            assert client.put(
                "/api/v1/partners/plans/select",
                headers=app2_hdrs,
                json={"application_id": app2_id, "plan_code": "edushamiit_starter"},
            ).status_code == 200

            # Submit Loan Application
            loan_sub = client.post(
                "/api/v1/partners/loans/submit",
                headers=app2_hdrs,
                json={"application_id": app2_id, "notes": "Need 12 month partner financing"},
            )
            assert loan_sub.status_code == 200, loan_sub.text
            loan_ref = loan_sub.json()["data"]["loan_reference"]
            loan_id = loan_sub.json()["data"]["id"]
            assert loan_ref.startswith("LOAN-ESH-")

            # Admin CANNOT activate before loan approval
            premature = client.post(f"/api/v1/admin/partners/activation/{app2_id}", headers=admin_hdrs)
            assert premature.status_code == 400, premature.text

            # Admin approves KYC and then requests missing loan doc
            kyc_rows = client.get("/api/v1/admin/partners/kyc", headers=admin_hdrs).json()["data"]
            app2_kyc = next(r for r in kyc_rows if r["application_id"] == app2_id)
            assert client.post(
                f"/api/v1/admin/partners/kyc/{app2_kyc['id']}/decision",
                headers=admin_hdrs,
                json={"action": "approve", "public_notes": "PAN and GSTIN verified."},
            ).status_code == 200

            req_doc = client.post(
                f"/api/v1/admin/partners/loans/{loan_id}/decision",
                headers=admin_hdrs,
                json={"action": "request_documents", "public_comment": "Please upload 6 months bank statement", "internal_comment": "INTERNAL_SECRET_SCORE_99"},
            )
            assert req_doc.status_code == 200

            # Public tracking shows missing doc request cleanly and hides internal_comment!
            trk = client.get(f"/api/v1/partners/tracking/{loan_ref}")
            assert trk.status_code == 200, trk.text
            trk_json = trk.json()["data"]
            assert "INTERNAL_SECRET_SCORE_99" not in json.dumps(trk_json)
            assert "6 months bank statement" in json.dumps(trk_json)

            # Summary HTML endpoint works safely
            summ = client.get(f"/api/v1/partners/tracking/{loan_ref}/summary")
            assert summ.status_code == 200 and loan_ref in summ.text

            # Applicant uploads requested document (monkeypatch storage_upload_object)
            async def _fake_upload(*_a, **_kw):
                return {"Key": "mock/doc.pdf"}
            monkeypatch.setattr("app.routers.partner_onboarding.storage_upload_object", _fake_upload)
            up = client.post(
                f"/api/v1/partners/applications/{app2_id}/documents",
                headers=app2_hdrs,
                data={"doc_type": "bank_statement", "doc_label": "Bank Statement PDF"},
                files={"file": ("statement.pdf", b"%PDF-1.4\n1 0 obj\n<<>>\nendobj\n", "application/pdf")},
            )
            assert up.status_code == 200, up.text

            # Reject bad extension (.exe)
            bad_up = client.post(
                f"/api/v1/partners/applications/{app2_id}/documents",
                headers=app2_hdrs,
                data={"doc_type": "bank_statement"},
                files={"file": ("malware.exe", b"MZ", "application/octet-stream")},
            )
            assert bad_up.status_code == 400

            # Admin approves loan -> auto-transitions to PARTNER_ACTIVATION_PENDING -> Activate
            app_loan = client.post(
                f"/api/v1/admin/partners/loans/{loan_id}/decision",
                headers=admin_hdrs,
                json={"action": "approve", "public_comment": "Financing approved by credit desk."},
            )
            assert app_loan.status_code == 200, app_loan.text

            act2 = client.post(f"/api/v1/admin/partners/activation/{app2_id}", headers=admin_hdrs)
            assert act2.status_code == 200, act2.text
            partner_id_2 = act2.json()["data"]["partner_id"]
            assert partner_id_2 and act2.json()["data"].get("idempotent") is True
            partner_ids.append(partner_id_2)

            # =====================================================================
            # SCENARIO C: Plan Versioning, Admin Dashboard, Settings & CSV Export
            # =====================================================================
            pl_create = client.post(
                "/api/v1/admin/partners/plans",
                headers=admin_hdrs,
                json={
                    "code": custom_plan_code,
                    "name": f"Custom Plan {suffix}",
                    "actual_yearly_fee_inr": 149000.0,
                    "current_yearly_fee_inr": 125000.0,
                    "actual_yearly_fee_usd": 1799.0,
                    "current_yearly_fee_usd": 1499.0,
                    "tax_rate_pct": 18.0,
                    "max_institutes": 30,
                    "max_students": 10000,
                    "benefits": ["Benefit A", "Benefit B"],
                    "change_summary": "Initial test version",
                },
            )
            assert pl_create.status_code == 200
            pl_update = client.post(
                "/api/v1/admin/partners/plans",
                headers=admin_hdrs,
                json={
                    "code": custom_plan_code,
                    "name": f"Custom Plan {suffix} V2",
                    "actual_yearly_fee_inr": 169000.0,
                    "current_yearly_fee_inr": 145000.0,
                    "actual_yearly_fee_usd": 1999.0,
                    "current_yearly_fee_usd": 1699.0,
                    "tax_rate_pct": 18.0,
                    "max_institutes": 40,
                    "max_students": 10000,
                    "benefits": ["Benefit A", "Benefit B", "Benefit C"],
                    "change_summary": "Price bump v2",
                },
            )
            assert pl_update.status_code == 200
            plans_admin = client.get("/api/v1/admin/partners/plans", headers=admin_hdrs).json()["data"]
            assert any(
                v["plan_code"] == custom_plan_code for v in plans_admin["versions"]
            )

            dash = client.get("/api/v1/admin/partners/dashboard", headers=admin_hdrs)
            assert dash.status_code == 200
            kpis = dash.json()["data"]["kpis"]
            assert kpis["active_partners"] >= 2 and kpis["total_partner_revenue"] > 0

            exp = client.get("/api/v1/admin/partners/reports/export", headers=admin_hdrs)
            assert exp.status_code == 200 and "text/csv" in exp.headers.get("content-type", "")
    finally:
        _cleanup_onboarding_test_artifacts(
            app_ids=app_ids,
            partner_ids=partner_ids,
            zone_ids=zone_ids,
            emails=[email_sf, email_loan],
            plan_codes=plan_codes,
        )


def test_smart_collect_virtual_account_and_webhook_e2e(monkeypatch):
    suffix = secrets.token_hex(4)
    digits = "".join(str(ord(c) % 10) for c in suffix[:4])
    email_va = f"va_partner_{suffix}@example.com"
    phone_va = f"+91983333{digits}"
    app_ids: list[str] = []
    partner_ids: list[str] = []
    va_id = f"va_test_{suffix}"
    captured_otps: dict[str, str] = {}

    class _FakeEmailSvc:
        def send_email(self, to_email: str, subject: str, html_content: str, **_kw):
            m = re.search(r"OTP is\s+(\d{6})\b", html_content)
            if m:
                captured_otps[f"email:{to_email.lower()}"] = m.group(1)
            return True

    async def _fake_wa(phone: str, msg: str):
        m = re.search(r"OTP is\s+(\d{6})\b", msg)
        if m:
            captured_otps[f"mobile:{phone}"] = m.group(1)
        return {"success": True}

    async def _fake_va_create(*, scope, reference_id, amount_inr, description, customer_name, notes, institute_id=None):
        exec_sql_sync(
            """
            INSERT INTO public.razorpay_virtual_accounts (
                gateway_va_id, scope, reference_id, account_number, ifsc, bank_name, beneficiary_name, amount_expected
            ) VALUES (%s, %s, %s, %s, 'RAZR0000001', 'Yes Bank Virtual', %s, %s)
            ON CONFLICT (gateway_va_id) DO NOTHING;
            """,
            (va_id, scope, reference_id, f"222333{digits}", customer_name, amount_inr),
            fetch=False,
        )
        return {
            "gateway_va_id": va_id,
            "status": "active",
            "account_number": f"222333{digits}",
            "ifsc": "RAZR0000001",
            "bank_name": "Yes Bank Virtual",
            "beneficiary_name": customer_name,
            "vpa": "",
            "amount_expected": amount_inr,
        }

    monkeypatch.setattr("app.routers.partner_onboarding.get_email_service", lambda: _FakeEmailSvc())
    monkeypatch.setattr("app.services.whatsapp_service.send_whatsapp_message", _fake_wa)
    monkeypatch.setattr("app.platform.subscriptions.create_razorpay_smart_collect_virtual_account", _fake_va_create)
    monkeypatch.setattr(
        "app.routers.partner_onboarding._resolve_gateway_secrets",
        lambda: {"razorpay_key_id": f"rzp_test_{suffix}", "razorpay_secret": f"sec_{suffix}", "webhook_secret": f"whsec_{suffix}"},
    )
    monkeypatch.setattr(
        "app.platform.subscriptions._resolve_razorpay_credentials",
        lambda: {"key_id": f"rzp_test_{suffix}", "key_secret": f"sec_{suffix}", "webhook_secret": f"whsec_{suffix}"},
    )

    try:
        with TestClient(app) as client:
            assert client.post("/api/v1/partners/verification/send-otp", json={"channel": "email", "target_value": email_va}).status_code == 200
            v_em3 = client.post(
                "/api/v1/partners/verification/verify-otp",
                json={"channel": "email", "target_value": email_va, "otp_code": captured_otps[f"email:{email_va.lower()}"]},
            )
            assert v_em3.status_code == 200, v_em3.text
            c = client.post(
                "/api/v1/partners/applications",
                json={
                    "registration_type": "individual",
                    "email": email_va,
                    "email_verification_token": v_em3.json()["data"]["email_verification_token"],
                },
            )
            assert c.status_code == 200, c.text
            aid = c.json()["data"]["id"]
            hdr = {"X-Onboarding-Token": c.json()["data"]["resume_token"]}
            app_ids.append(aid)

            assert client.put(
                f"/api/v1/partners/applications/{aid}/personal-details",
                headers=hdr,
                json={
                    "registration_type": "individual",
                    "full_name": f"SmartCollect Partner {suffix}",
                    "email": email_va,
                    "phone": phone_va,
                    "address": "Sector 62, Noida",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "pincode": "201301",
                    "pan_number": "ABCDE1234F",
                    "aadhaar_number": "456789012345",
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            ).status_code == 200
            assert client.post("/api/v1/partners/verification/send-otp", headers=hdr, json={"application_id": aid, "channel": "mobile", "target_value": phone_va}).status_code == 200
            assert client.post("/api/v1/partners/verification/verify-otp", headers=hdr, json={"application_id": aid, "channel": "mobile", "otp_code": captured_otps[f"mobile:{phone_va}"]}).status_code == 200

            assert client.put(
                f"/api/v1/partners/financial/{aid}",
                headers=hdr,
                json={"earning_type": "Business Owner", "annual_income_range": "25-50L", "investment_budget": "2-5L", "funding_type": "self_funded"},
            ).status_code == 200
            assert client.put("/api/v1/partners/zones/select", headers=hdr, json={"application_id": aid, "wants_dedicated_zone": False}).status_code == 200
            assert client.put("/api/v1/partners/plans/select", headers=hdr, json={"application_id": aid, "plan_code": "edushamiit_starter"}).status_code == 200

            pinit = client.post(
                "/api/v1/partners/payments/initiate",
                headers=hdr,
                json={"application_id": aid, "payment_method": "smart_collect"},
            )
            assert pinit.status_code == 200, pinit.text
            pdata = pinit.json()["data"]
            assert pdata["smart_collect_active"] is True
            assert pdata["virtual_account"]["gateway_va_id"] == va_id

            # Simulate Razorpay Smart Collect `virtual_account.credited` webhook on unified webhook endpoint
            wh_payload = json.dumps({
                "event": "virtual_account.credited",
                "payload": {
                    "virtual_account": {
                        "entity": {"id": va_id, "amount_paid": 11682000, "notes": {"application_id": aid}}
                    },
                    "payment": {
                        "entity": {"id": f"pay_rtgs_{suffix}", "amount": 11682000, "method": "bank_transfer", "acquirer_data": {"utr": f"RTGS{suffix.upper()}"}}
                    },
                },
            }).encode()
            sig = hmac.new(f"whsec_{suffix}".encode(), wh_payload, hashlib.sha256).hexdigest()
            wh = client.post(
                "/api/platform/billing/webhooks/razorpay",
                content=wh_payload,
                headers={"X-Razorpay-Signature": sig, "Content-Type": "application/json"},
            )
            assert wh.status_code == 200, wh.text
            wh_data = wh.json()
            assert wh_data["routed_to"] == "partner_onboarding_smart_collect"
            pid = wh_data["data"]["activation"]["partner_id"]
            assert pid
            partner_ids.append(pid)
    finally:
        try:
            exec_sql_sync("DELETE FROM public.razorpay_virtual_accounts WHERE gateway_va_id = %s;", (va_id,), fetch=False)
        except Exception:
            pass
        _cleanup_onboarding_test_artifacts(app_ids=app_ids, partner_ids=partner_ids, zone_ids=[], emails=[email_va], plan_codes=[])


def test_incomplete_draft_tracking_mobile_fallback_and_resume_otp_e2e(monkeypatch):
    import re
    import uuid
    suffix = uuid.uuid4().hex[:6].lower()
    email_inc = f"incomplete-{suffix}@edushamiit-test.example"
    phone_inc = f"91{secrets.randbelow(90000000) + 10000000}"
    app_ids: List[str] = []
    captured_otps: Dict[str, str] = {}

    class _FakeEmailSvc:
        def send_email(self, *, to_email: str, subject: str, html_content: str, **kwargs):
            m = re.search(r"\bis\s+(\d{6})\b", html_content or "")
            if m:
                key = "resume" if "resume" in (subject or "").lower() else ("mobile_fb" if "mobile" in (subject or "").lower() else "email")
                captured_otps[f"{key}:{to_email.lower()}"] = m.group(1)
            return True

    async def _fake_wa_offline(phone: str, msg: str):
        return {"success": False, "error": "WhatsApp not configured"}

    monkeypatch.setattr("app.routers.partner_onboarding.get_email_service", lambda: _FakeEmailSvc())
    monkeypatch.setattr("app.services.whatsapp_service.send_whatsapp_message", _fake_wa_offline)

    try:
        with TestClient(app) as client:
            # 0. Without email OTP verification, draft cannot be created
            assert client.post("/api/v1/partners/applications", json={"registration_type": "individual"}).status_code == 403

            # Verify Email OTP BEFORE creating draft
            assert client.post(
                "/api/v1/partners/verification/send-otp",
                json={"channel": "email", "target_value": email_inc},
            ).status_code == 200
            v_em_pre = client.post(
                "/api/v1/partners/verification/verify-otp",
                json={"channel": "email", "target_value": email_inc, "otp_code": captured_otps[f"email:{email_inc}"]},
            )
            assert v_em_pre.status_code == 200 and v_em_pre.json()["data"]["email_verified"] is True

            c = client.post(
                "/api/v1/partners/applications",
                json={
                    "registration_type": "individual",
                    "email": email_inc,
                    "phone": phone_inc,
                    "email_verification_token": v_em_pre.json()["data"]["email_verification_token"],
                },
            )
            assert c.status_code == 200, c.text
            aid = c.json()["data"]["id"]
            app_code = c.json()["data"]["application_code"]
            hdr = {"X-Onboarding-Token": c.json()["data"]["resume_token"]}
            app_ids.append(aid)

            # 1. Partial draft save works cleanly while email is verified without requiring full address/PAN/consents
            p_partial = client.put(
                f"/api/v1/partners/applications/{aid}/personal-details",
                headers=hdr,
                json={
                    "registration_type": "individual",
                    "draft_save": True,
                    "full_name": f"Partial Partner {suffix}",
                    "email": email_inc,
                    "phone": phone_inc,
                },
            )
            assert p_partial.status_code == 200, p_partial.text
            assert p_partial.json()["data"]["current_step"] == 1
            assert p_partial.json()["data"]["progress"]["is_incomplete"] is True

            # 2. Public Tracker reports true incomplete KYC state + zero raw PII leak
            trk = client.get(f"/api/v1/partners/tracking/{app_code}")
            assert trk.status_code == 200, trk.text
            trk_data = trk.json()["data"]
            assert f"Partial Partner {suffix}" not in json.dumps(trk_data)
            assert email_inc not in json.dumps(trk_data)
            assert trk_data["application"]["status"] == "KYC_PENDING"
            prog = trk_data["progress"]
            assert prog["is_incomplete"] is True
            assert prog["email_verified"] is True
            assert prog["phone_verified"] is False
            assert prog["step1_details_done"] is False
            assert prog["step1_done"] is False
            assert prog["first_incomplete_step"] == 1
            assert prog["resume_route"] == "/partner/onboarding/personal-details"

            # Save full Step 1 details (completes Step 1 cleanly without requiring phone OTP)
            p_full = client.put(
                f"/api/v1/partners/applications/{aid}/personal-details",
                headers=hdr,
                json={
                    "registration_type": "individual",
                    "full_name": f"Partial Partner {suffix}",
                    "email": email_inc,
                    "phone": phone_inc,
                    "address": "Private Sector 99 Road",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "city": "Noida",
                    "pincode": "201301",
                    "pan_number": "ABCDE1234F",
                    "aadhaar_number": "456789012345",
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            )
            assert p_full.status_code == 200, p_full.text
            assert p_full.json()["data"]["current_step"] == 2

            trk_after_em = client.get(f"/api/v1/partners/tracking/{app_code}").json()["data"]["progress"]
            assert trk_after_em["step1_done"] is True
            assert trk_after_em["phone_verified"] is False
            assert trk_after_em["first_incomplete_step"] == 2

            # 4. Resume draft from a separate browser via Email OTP
            r_send = client.post(f"/api/v1/partners/tracking/{app_code}/send-resume-otp")
            assert r_send.status_code == 200, r_send.text
            assert "otp" not in json.dumps(r_send.json()["data"]).lower()
            r_ver = client.post(
                f"/api/v1/partners/tracking/{app_code}/verify-resume-otp",
                json={"otp_code": captured_otps[f"resume:{email_inc}"]},
            )
            assert r_ver.status_code == 200, r_ver.text
            new_tok = r_ver.json()["data"]["resume_token"]
            assert new_tok and new_tok != hdr["X-Onboarding-Token"]
            hdr2 = {"X-Onboarding-Token": new_tok}

            # 5. Re-saving Step 1 without re-typing raw PAN reuses masked PAN cleanly
            re_save = client.put(
                f"/api/v1/partners/applications/{aid}/personal-details",
                headers=hdr2,
                json={
                    "registration_type": "individual",
                    "full_name": f"Partial Partner {suffix}",
                    "email": email_inc,
                    "phone": phone_inc,
                    "address": "Private Sector 99 Road",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "city": "Noida",
                    "pincode": "201301",
                    "pan_number": "",
                    "aadhaar_number": "",
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            )
            assert re_save.status_code == 200, re_save.text

            # 6. Financial Step 2 silent draft_save stays on Step 2, then final submit advances to Step 3 WITHOUT phone OTP!
            f_auto = client.put(
                f"/api/v1/partners/financial/{aid}",
                headers=hdr2,
                json={"earning_type": "Salaried", "annual_income_range": "10-25L", "funding_type": "self_funded", "draft_save": True},
            )
            assert f_auto.status_code == 200 and f_auto.json()["data"]["current_step"] == 2
            assert client.put(
                f"/api/v1/partners/financial/{aid}",
                headers=hdr2,
                json={"earning_type": "Salaried", "annual_income_range": "10-25L", "investment_budget": "1-2L", "funding_type": "self_funded"},
            ).status_code == 200
            trk2 = client.get(f"/api/v1/partners/tracking/{app_code}").json()["data"]["progress"]
            assert trk2["step1_done"] is True
            assert trk2["step2_done"] is True
            assert trk2["step3_done"] is False
            assert trk2["first_incomplete_step"] == 3
            assert trk2["resume_route"] == "/partner/onboarding/zone-selection"

            # 7. Optional Mobile OTP still dispatches email fallback & verifies cleanly when requested
            s_mob = client.post(
                "/api/v1/partners/verification/send-otp",
                headers=hdr2,
                json={"application_id": aid, "channel": "mobile", "target_value": phone_inc},
            )
            assert s_mob.status_code == 200, s_mob.text
            assert s_mob.json()["data"]["email_fallback_sent"] is True
            assert "otp" not in json.dumps(s_mob.json()["data"]).lower()
            v_mob = client.post(
                "/api/v1/partners/verification/verify-otp",
                headers=hdr2,
                json={"application_id": aid, "channel": "mobile", "otp_code": captured_otps[f"mobile_fb:{email_inc}"]},
            )
            assert v_mob.status_code == 200, v_mob.text

            # 8. Unauthenticated draft code resumption returns 403; unauthenticated tracking redacts applicant name
            unauth_resume = client.post(
                "/api/v1/partners/applications",
                json={"registration_type": "individual", "application_code": app_code},
            )
            assert unauth_resume.status_code == 403, unauth_resume.text

            trk_masked = client.get(f"/api/v1/partners/tracking/{app_code}").json()["data"]["application"]
            assert trk_masked.get("identity_redacted") is True
            assert f"Partial Partner {suffix}" not in (trk_masked.get("full_name") or "")

            trk_authed = client.get(f"/api/v1/partners/tracking/{app_code}", headers=hdr2).json()["data"]["application"]
            assert trk_authed.get("identity_redacted") is False
            assert trk_authed.get("full_name") == f"Partial Partner {suffix}"

            # 9. Failed storage upload fails closed with 503 and creates zero ghost partner_documents rows
            async def _failing_storage(*_a, **_kw):
                raise RuntimeError("Storage offline simulated")
            monkeypatch.setattr("app.routers.partner_onboarding.storage_upload_object", _failing_storage)
            fail_up = client.post(
                f"/api/v1/partners/applications/{aid}/documents",
                headers=hdr2,
                data={"document_type": "pan_card"},
                files={"file": ("pan.pdf", b"%PDF-1.4\n%%EOF\n", "application/pdf")},
            )
            assert fail_up.status_code == 503, fail_up.text
            doc_cnt = exec_one_sync("SELECT COUNT(*)::int AS c FROM public.partner_documents WHERE application_id = %s::uuid;", (aid,))
            assert (doc_cnt or {}).get("c") == 0

            # 10. Admin request_info transitions non-loan apps to KYC_DOCUMENTS_REQUIRED (not KYC_REJECTED)
            owner_email, owner_password = owner_creds()
            adm_login = client.post("/api/auth/login", json={"email": owner_email, "password": owner_password})
            assert adm_login.status_code == 200
            adm_hdrs = {"Authorization": f"Bearer {adm_login.json()['data']['token']}"}
            req_info = client.post(
                f"/api/v1/admin/partners/applications/{aid}/review",
                headers=adm_hdrs,
                json={"action": "request_info", "public_comment": "Please upload clear PAN scan"},
            )
            assert req_info.status_code == 200, req_info.text
            assert req_info.json()["data"]["status"] == "KYC_DOCUMENTS_REQUIRED"
    finally:
        _cleanup_onboarding_test_artifacts(app_ids=app_ids, partner_ids=[], zone_ids=[], emails=[email_inc], plan_codes=[])
