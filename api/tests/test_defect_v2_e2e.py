"""End-to-End Regression Suite for Defect Version 2 Fixes on Master Platform (Defects 1, 2, 8)."""

from __future__ import annotations

import os
import re
import secrets
import sys
import uuid
from pathlib import Path

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _admin_headers(client: TestClient) -> dict[str, str]:
    email, pw = owner_creds()
    login = client.post("/api/auth/login", json={"email": email, "password": pw})
    assert login.status_code == 200, login.text
    return {"Authorization": f"Bearer {login.json()['data']['token']}"}


def test_defect1_and_8_kyc_pan_aadhaar_uniqueness_and_payment_history(monkeypatch):
    suffix = secrets.token_hex(4).upper()
    digits = "".join(str(ord(c) % 10) for c in suffix[:4])
    p1_id = str(uuid.uuid4())
    p2_id = str(uuid.uuid4())
    inv_id = str(uuid.uuid4())
    pay_id = str(uuid.uuid4())

    unique_pan = f"TST{suffix[:2]}9876K"
    if not re.match(r"^[A-Z]{5}[0-9]{4}[A-Z]$", unique_pan):
        unique_pan = f"T{suffix[:4]}4321K"
        # Ensure first 5 are A-Z
        letters = "".join(chr(65 + (ord(ch) % 26)) for ch in suffix[:4])
        unique_pan = f"T{letters}4321K"
    unique_aadhaar = f"99{digits}123456"[:12]
    unique_gstin = f"09{unique_pan}1Z5"
    other_letters = "".join(chr(65 + ((ord(ch) + 1) % 26)) for ch in suffix[:4])
    other_pan = f"Z{other_letters}8765M"
    other_aadhaar = f"88{digits}654321"[:12]

    app_id = None
    otps: dict[str, str] = {}
    app_email = f"dup_kyc_{suffix.lower()}@example.com"

    class _FakeEmail:
        def send_email(self, to_email: str, subject: str, html_content: str, **_kw):
            m = re.search(r"OTP is\s+(\d{6})\b", html_content)
            if m:
                otps[to_email.lower()] = m.group(1)
            return True

    monkeypatch.setattr("app.routers.partner_onboarding.get_email_service", lambda: _FakeEmail())

    try:
        exec_sql_sync(
            """
            INSERT INTO public.master_partners (id, company_name, partner_code, owner_name, owner_email, owner_phone, primary_domain, status, plan_code, billing_cycle)
            VALUES
              (%s::uuid, %s, %s, %s, %s, '+919900010001', %s, 'active', 'edushamiit_starter', 'yearly'),
              (%s::uuid, %s, %s, %s, %s, '+919900010002', %s, 'active', 'edushamiit_starter', 'yearly');
            """,
            (
                p1_id,
                f"Test Partner One {suffix}",
                f"TP1-{suffix}",
                "Owner One",
                f"tp1_{suffix.lower()}@example.com",
                f"tp1-{suffix.lower()}.shamiit.com",
                p2_id,
                f"Test Partner Two {suffix}",
                f"TP2-{suffix}",
                "Owner Two",
                f"tp2_{suffix.lower()}@example.com",
                f"tp2-{suffix.lower()}.shamiit.com",
            ),
            fetch=False,
        )
        exec_sql_sync(
            """
            INSERT INTO public.subscription_invoices (id, institute_id, invoice_number, billing_cycle, subtotal, tax_amount, total_amount, currency, status, due_date, paid_at)
            VALUES (%s::uuid, %s::uuid, %s, 'yearly', 10000, 1800, 11800, 'INR', 'paid', NOW(), NOW());
            INSERT INTO public.subscription_payments (id, institute_id, invoice_id, amount, currency, gateway, gateway_order_id, gateway_payment_id, idempotency_key, webhook_verified, status)
            VALUES (%s::uuid, %s::uuid, %s::uuid, 11800, 'INR', 'razorpay', %s, %s, %s, TRUE, 'captured');
            """,
            (inv_id, p1_id, f"INV-DEF8-{suffix}", pay_id, p1_id, inv_id, f"ORD-{suffix}", f"PAY-{suffix}", f"idem-{suffix}"),
            fetch=False,
        )

        with TestClient(app) as client:
            hdrs = _admin_headers(client)

            # Defect 1: Save PAN, Aadhaar, GSTIN on Partner 1 profile
            upd1 = client.put(
                f"/api/platform/institutes/{p1_id}/profile",
                headers=hdrs,
                json={
                    "name": f"Test Partner One {suffix}",
                    "gst_number": unique_gstin,
                    "pan_number": unique_pan,
                    "aadhaar_number": unique_aadhaar,
                },
            )
            assert upd1.status_code == 200, upd1.text

            # Verify masked PAN, Aadhaar last4, GSTIN and Payment History (Defect 8) in GET detail
            det = client.get(f"/api/platform/institutes/{p1_id}", headers=hdrs)
            assert det.status_code == 200, det.text
            ddata = det.json()["data"]
            inst = ddata["institute"]
            assert unique_aadhaar not in str(ddata), "Raw Aadhaar must NEVER be returned in institute detail!"
            assert inst.get("aadhaar_last4") == unique_aadhaar[-4:], inst
            assert str(inst.get("pan_masked") or "").endswith(unique_pan[-1:]), inst
            assert inst.get("gst_number") == unique_gstin, inst

            payments = ddata.get("payments") or []
            assert any(
                (p.get("transaction_ref") == f"ORD-{suffix}" or p.get("provider_payment_id") == f"PAY-{suffix}")
                and float(p.get("amount") or 0) == 11800
                for p in payments
            ), f"Payment history missing expected payment row: {payments}"

            # Defect 1 Uniqueness: Partner 2 cannot reuse Partner 1's PAN
            dup_pan = client.put(
                f"/api/platform/institutes/{p2_id}/profile",
                headers=hdrs,
                json={"pan_number": unique_pan},
            )
            assert dup_pan.status_code == 409, dup_pan.text

            # Partner 2 cannot reuse Partner 1's Aadhaar
            dup_aadhaar = client.put(
                f"/api/platform/institutes/{p2_id}/profile",
                headers=hdrs,
                json={"pan_number": other_pan, "aadhaar_number": unique_aadhaar},
            )
            assert dup_aadhaar.status_code == 409, dup_aadhaar.text

            # Partner 2 cannot reuse Partner 1's GSTIN
            dup_gst = client.put(
                f"/api/platform/institutes/{p2_id}/profile",
                headers=hdrs,
                json={"gst_number": unique_gstin, "pan_number": other_pan, "aadhaar_number": other_aadhaar},
            )
            assert dup_gst.status_code == 409, dup_gst.text

            # Defect 1 Onboarding Uniqueness: New applicant cannot reuse registered Partner 1 Aadhaar
            assert client.post("/api/v1/partners/verification/send-otp", json={"channel": "email", "target_value": app_email}).status_code == 200
            v = client.post("/api/v1/partners/verification/verify-otp", json={"channel": "email", "target_value": app_email, "otp_code": otps[app_email]})
            assert v.status_code == 200
            c = client.post(
                "/api/v1/partners/applications",
                json={"registration_type": "individual", "email": app_email, "email_verification_token": v.json()["data"]["email_verification_token"]},
            )
            assert c.status_code == 200, c.text
            app_id = c.json()["data"]["id"]
            ohdrs = {"X-Onboarding-Token": c.json()["data"]["resume_token"]}
            dup_app = client.put(
                f"/api/v1/partners/applications/{app_id}/personal-details",
                headers=ohdrs,
                json={
                    "registration_type": "individual",
                    "full_name": "Duplicate Checker",
                    "date_of_birth": "1990-01-01",
                    "email": app_email,
                    "phone": f"+91990011{digits}",
                    "address": "Test Street",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "district": "Gautam Buddha Nagar",
                    "pincode": "201301",
                    "pan_number": unique_pan,
                    "aadhaar_number": unique_aadhaar,
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            )
            assert dup_app.status_code == 409, dup_app.text
    finally:
        if app_id:
            exec_sql_sync("DELETE FROM public.partner_status_history WHERE application_id = %s::uuid;", (app_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_kyc_records WHERE application_id = %s::uuid;", (app_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_applications WHERE id = %s::uuid;", (app_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.partner_email_verification_challenges WHERE LOWER(email) = LOWER(%s);", (app_email,), fetch=False)
        exec_sql_sync("DELETE FROM public.subscription_payments WHERE id = %s::uuid OR institute_id IN (%s::uuid, %s::uuid);", (pay_id, p1_id, p2_id), fetch=False)
        exec_sql_sync("DELETE FROM public.subscription_invoices WHERE id = %s::uuid OR institute_id IN (%s::uuid, %s::uuid);", (inv_id, p1_id, p2_id), fetch=False)
        exec_sql_sync("DELETE FROM public.institute_subscriptions WHERE institute_id IN (%s::uuid, %s::uuid);", (p1_id, p2_id), fetch=False)
        exec_sql_sync("DELETE FROM public.system_configurations WHERE institute_id IN (%s::uuid, %s::uuid);", (p1_id, p2_id), fetch=False)
        exec_sql_sync("DELETE FROM public.master_partners WHERE id IN (%s::uuid, %s::uuid);", (p1_id, p2_id), fetch=False)


def test_defect2_admin_document_view_and_download(monkeypatch):
    suffix = secrets.token_hex(4).lower()
    email = f"doc_view_{suffix}@example.com"
    app_id = None
    otps: dict[str, str] = {}
    stored_objects: dict[str, tuple[bytes, str]] = {}
    pdf_bytes = b"%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF"

    class _FakeEmail:
        def send_email(self, to_email: str, subject: str, html_content: str, **_kw):
            m = re.search(r"OTP is\s+(\d{6})\b", html_content)
            if m:
                otps[to_email.lower()] = m.group(1)
            return True

    async def _fake_upload(bucket: str, path: str, data: bytes, mime: str):
        stored_objects[f"{bucket}/{path}"] = (data, mime)
        return {"url": f"https://storage.example/{bucket}/{path}"}

    async def _fake_download(bucket: str, path: str):
        key = f"{bucket}/{path}"
        if key not in stored_objects:
            raise RuntimeError("not found")
        data, _mime = stored_objects[key]
        return data

    monkeypatch.setattr("app.routers.partner_onboarding.get_email_service", lambda: _FakeEmail())
    monkeypatch.setattr("app.routers.partner_onboarding.storage_upload_object", _fake_upload)
    monkeypatch.setattr("app.routers.partner_onboarding.storage_download_object", _fake_download)

    try:
        with TestClient(app) as client:
            assert client.post("/api/v1/partners/verification/send-otp", json={"channel": "email", "target_value": email}).status_code == 200
            v = client.post("/api/v1/partners/verification/verify-otp", json={"channel": "email", "target_value": email, "otp_code": otps[email]})
            assert v.status_code == 200
            c = client.post(
                "/api/v1/partners/applications",
                json={"registration_type": "individual", "email": email, "email_verification_token": v.json()["data"]["email_verification_token"]},
            )
            assert c.status_code == 200
            app_id = c.json()["data"]["id"]
            ohdrs = {"X-Onboarding-Token": c.json()["data"]["resume_token"]}

            up = client.post(
                f"/api/v1/partners/applications/{app_id}/documents",
                headers=ohdrs,
                data={"document_type": "loan_supporting_doc"},
                files={"file": ("SHAMIIT_Zoho_Payment_Declaration.pdf", pdf_bytes, "application/pdf")},
            )
            assert up.status_code == 200, up.text
            doc_id = up.json()["data"]["id"]

            # Unauthenticated download MUST fail closed
            unauth = client.get(f"/api/v1/admin/partners/applications/{app_id}/documents/{doc_id}/download")
            assert unauth.status_code in (401, 403), unauth.text

            # Authenticated admin inline view (?download=0) & attachment download (?download=1)
            hdrs = _admin_headers(client)
            view_res = client.get(
                f"/api/v1/admin/partners/applications/{app_id}/documents/{doc_id}/download?download=0",
                headers=hdrs,
            )
            assert view_res.status_code == 200, view_res.text
            assert view_res.content == pdf_bytes
            assert "inline" in view_res.headers.get("content-disposition", "")
            assert "SHAMIIT_Zoho_Payment_Declaration.pdf" in view_res.headers.get("content-disposition", "")

            dl_res = client.get(
                f"/api/v1/admin/partners/applications/{app_id}/documents/{doc_id}/download?download=1",
                headers=hdrs,
            )
            assert dl_res.status_code == 200, dl_res.text
            assert dl_res.content == pdf_bytes
            assert "attachment" in dl_res.headers.get("content-disposition", "")
    finally:
        if app_id:
            exec_sql_sync("DELETE FROM public.partner_documents WHERE application_id = %s::uuid;", (app_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_status_history WHERE application_id = %s::uuid;", (app_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_applications WHERE id = %s::uuid;", (app_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.partner_email_verification_challenges WHERE LOWER(email) = LOWER(%s);", (email,), fetch=False)


def test_critic_gaps_partner360_docs_kyc_clear_sync_bundle_announcements_alerts(monkeypatch):
    suffix = secrets.token_hex(4).lower()
    letters = "".join(chr(65 + (ord(ch) % 26)) for ch in suffix[:4].upper())
    unique_pan = f"Q{letters}5544M"
    digits = "".join(str(ord(c) % 10) for c in suffix[:4])
    unique_adh = f"66778899{digits}"
    partner_id = str(uuid.uuid4())
    app_id = str(uuid.uuid4())
    doc_id = str(uuid.uuid4())
    ann_id = None
    alert_id = None
    pdf_bytes = b"%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF"

    async def _fake_download(bucket: str, path: str):
        return pdf_bytes

    monkeypatch.setattr("app.services.supabase_service.storage_download_object", _fake_download)

    try:
        exec_sql_sync(
            """
            INSERT INTO public.master_partners (
                id, partner_code, company_name, owner_name, owner_email, primary_domain,
                status, plan_code, billing_cycle, max_institutes_quota, max_students_quota
            ) VALUES (
                %s::uuid, %s, %s, 'Critic Partner Owner', %s, %s,
                'active', 'edushamiit_advance', 'yearly', 77, 12000
            );
            INSERT INTO public.institutes (
                id, name, institute_code, institute_email, owner_name, owner_email,
                custom_domain, subscription_status, subscription_tier, academic_config, max_students
            ) VALUES (
                %s::uuid, %s, %s, %s, 'Critic Partner Owner', %s,
                %s, 'active', 'edushamiit_advance', %s::jsonb, 12000
            )
            ON CONFLICT (id) DO UPDATE SET academic_config = EXCLUDED.academic_config;
            INSERT INTO public.partner_applications (
                id, application_code, partner_id, registration_type, full_name, email, status
            ) VALUES (
                %s::uuid, %s, %s::uuid, 'individual', 'Critic Partner Owner', %s, 'ACTIVE'
            );
            INSERT INTO public.partner_documents (
                id, application_id, document_type, file_name, mime_type, file_size_bytes,
                storage_bucket, storage_path, review_status
            ) VALUES (
                %s::uuid, %s::uuid, 'coi', 'critic_coi.pdf', 'application/pdf', %s,
                'master-assets', %s, 'approved'
            );
            """,
            (
                partner_id,
                f"CRIT_{suffix.upper()}",
                f"Critic Org {suffix}",
                f"crit_{suffix}@example.com",
                f"crit-{suffix}.example.com",
                partner_id,
                f"Critic Org {suffix}",
                f"CRIT_{suffix.upper()}",
                f"crit_{suffix}@example.com",
                f"crit_{suffix}@example.com",
                f"crit-{suffix}.example.com",
                '{"gst_number":"29ABCDE1234F1Z5","udise_affiliation":"29ABCDE1234F1Z5"}',
                app_id,
                f"APP-CRIT-{suffix.upper()}",
                partner_id,
                f"crit_{suffix}@example.com",
                doc_id,
                app_id,
                len(pdf_bytes),
                f"test/{doc_id}.pdf",
            ),
            fetch=False,
        )

        # Gap 3: Sync bundle includes quotas & plan code
        bundle = exec_one_sync(
            "SELECT public.fn_master_get_partner_sync_bundle(%s::uuid) AS res;",
            (partner_id,),
        )["res"]
        assert int(bundle["max_institutes_quota"]) == 77, bundle
        assert int(bundle["max_students_quota"]) == 12000, bundle
        assert bundle["plan_code"] == "edushamiit_advance", bundle

        with TestClient(app) as client:
            hdrs = _admin_headers(client)

            # Gap 5 & Gap 9: Set KYC, check Partner 360 docs + audit, then Clear KYC + verify audit log
            up_kyc = client.put(
                f"/api/platform/institutes/{partner_id}/profile",
                headers=hdrs,
                json={"pan_number": unique_pan, "aadhaar_number": unique_adh, "gst_number": "27AAACR5055K1Z7"},
            )
            assert up_kyc.status_code == 200, up_kyc.text

            det1 = client.get(f"/api/platform/partners/{partner_id}", headers=hdrs)
            assert det1.status_code == 200, det1.text
            d1 = det1.json()["data"]
            assert any(d["id"] == doc_id for d in (d1.get("documents") or [])), d1
            assert len(d1.get("kyc_audit") or []) >= 1, d1

            dl360 = client.get(
                f"/api/platform/partners/{partner_id}/documents/{doc_id}/download?download=0",
                headers=hdrs,
            )
            assert dl360.status_code == 200 and dl360.content == pdf_bytes, dl360.text

            clr = client.put(
                f"/api/platform/institutes/{partner_id}/profile",
                headers=hdrs,
                json={"clear_pan": True, "clear_aadhaar": True, "clear_gst": True},
            )
            assert clr.status_code == 200, clr.text

            det2 = client.get(f"/api/platform/partners/{partner_id}", headers=hdrs)
            assert det2.status_code == 200
            inst2 = det2.json()["data"]["institute"]
            assert not (inst2.get("pan_masked") or ""), inst2
            assert not (inst2.get("aadhaar_last4") or ""), inst2
            assert not (inst2.get("gst_number") or ""), inst2
            aud_actions = [a.get("action") for a in (det2.json()["data"].get("kyc_audit") or [])]
            assert "PARTNER_KYC_CLEARED" in aud_actions, aud_actions

            # Gap 10: Announcements & Alerts SP CRUD
            c_ann = client.post(
                "/api/admin/announcements",
                headers=hdrs,
                json={"title": f"Critic Ann {suffix}", "description": "SP test", "audience": ["All"], "priority": "High", "status": "Published"},
            )
            assert c_ann.status_code == 200, c_ann.text
            ann_id = c_ann.json()["data"]["id"]
            assert client.get("/api/admin/announcements/stats", headers=hdrs).status_code == 200
            l_ann = client.get(f"/api/admin/announcements?search={suffix}", headers=hdrs)
            assert l_ann.status_code == 200 and int(l_ann.json()["data"].get("total_records") or 0) >= 1, l_ann.text
            assert client.put(f"/api/admin/announcements/{ann_id}", headers=hdrs, json={"title": f"Updated Ann {suffix}"}).status_code == 200
            assert client.delete(f"/api/admin/announcements/{ann_id}", headers=hdrs).status_code == 200
            ann_id = None

            c_alt = client.post(
                "/api/admin/system-alerts",
                headers=hdrs,
                json={"title": f"Critic Alert {suffix}", "description": "SP test", "category": "System", "priority": "High"},
            )
            assert c_alt.status_code == 200, c_alt.text
            alert_id = c_alt.json()["data"]["id"]
            l_alt = client.get(f"/api/admin/system-alerts?search={suffix}", headers=hdrs)
            assert l_alt.status_code == 200 and len(l_alt.json()["data"].get("alerts") or []) >= 1, l_alt.text
            assert client.delete(f"/api/admin/system-alerts/{alert_id}", headers=hdrs).status_code == 200
            alert_id = None
    finally:
        if ann_id:
            exec_sql_sync("DELETE FROM public.notifications WHERE id = %s::uuid;", (ann_id,), fetch=False)
        if alert_id:
            exec_sql_sync("DELETE FROM public.notifications WHERE id = %s::uuid;", (alert_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.partner_documents WHERE application_id = %s::uuid;", (app_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.partner_applications WHERE id = %s::uuid;", (app_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.institute_domains WHERE institute_id = %s::uuid;", (partner_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.institutes WHERE id = %s::uuid;", (partner_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.master_partners WHERE id = %s::uuid;", (partner_id,), fetch=False)
