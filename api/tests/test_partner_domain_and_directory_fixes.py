"""
E2E regression tests for:
1. /api/platform/institutes/availability returning organization conflict owner + <slug>.shamiit.com (no *.saas.* / partner.*)
2. ensure_partner_portal_domain + get_partner_default_base_domain assigning <slug>.shamiit.com (no *.saas.*)
3. Public partner activation populating Partner Directory + Partner 360 (address, subscription_bundle, domain, payments, invitations)
   and welcome email containing <slug>.shamiit.com/login cleanly.
"""
import os
import re
import secrets
import sys

os.environ.setdefault("TESTING", "1")
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from fastapi.testclient import TestClient

from app.main import app
from app.services.db_pool import exec_one_sync, exec_sql_sync
from app.services.domain_service import get_partner_default_base_domain
from tests.e2e_auth_helper import owner_creds


def test_partner_domain_slug_availability_and_directory_visibility_e2e(monkeypatch):
    suffix = secrets.token_hex(4)
    email = f"dirtest_{suffix}@example.com"
    captured_bodies = []

    class _FakeEmailSvc:
        def send_email(self, *, to_email: str, subject: str, html_content: str, **kwargs):
            captured_bodies.append({"to": to_email, "subject": subject, "html": html_content})
            return True

    monkeypatch.setattr("app.routers.partner_onboarding.get_email_service", lambda: _FakeEmailSvc())
    monkeypatch.setattr("app.services.email_service.get_email_service", lambda: _FakeEmailSvc())

    # Never emit *.saas.shamiit.com default base domain
    assert ".saas." not in get_partner_default_base_domain()
    assert get_partner_default_base_domain().endswith("shamiit.com")

    app_id = None
    partner_id = None
    try:
        with TestClient(app) as client:
            # 1. Pre-draft Email OTP verification + verified application creation
            assert client.post(
                "/api/v1/partners/verification/send-otp",
                json={"channel": "email", "target_value": email},
            ).status_code == 200
            otp_match = re.search(r"\bis\s+(\d{6})\b", captured_bodies[-1]["html"])
            assert otp_match, "Expected 6-digit OTP email"
            ver = client.post(
                "/api/v1/partners/verification/verify-otp",
                json={"channel": "email", "target_value": email, "otp_code": otp_match.group(1)},
            )
            assert ver.status_code == 200, ver.text
            ver_tok = ver.json()["data"]["email_verification_token"]

            cr = client.post(
                "/api/v1/partners/applications",
                json={"registration_type": "individual", "email": email, "email_verification_token": ver_tok},
            )
            assert cr.status_code == 200, cr.text
            app_id = cr.json()["data"]["id"]
            hdr = {"X-Onboarding-Token": cr.json()["data"]["resume_token"]}

            org_name = f"Directory Partner {suffix}"
            assert client.put(
                f"/api/v1/partners/applications/{app_id}/personal-details",
                headers=hdr,
                json={
                    "registration_type": "individual",
                    "full_name": org_name,
                    "date_of_birth": "1994-03-10",
                    "gender": "Male",
                    "email": email,
                    "phone": "+919876500112",
                    "address": "742 Cloud Avenue, Sector 62",
                    "country": "India",
                    "state": "Uttar Pradesh",
                    "city": "Noida",
                    "pincode": "201301",
                    "pan_number": "ABCDE1234F",
                    "aadhaar_number": "456789012345",
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            ).status_code == 200

            assert client.put(
                f"/api/v1/partners/financial/{app_id}",
                headers=hdr,
                json={"business_category": "EdTech / IT Reseller", "funding_type": "self_funded"},
            ).status_code == 200

            assert client.put(
                "/api/v1/partners/zones/select",
                headers=hdr,
                json={"application_id": app_id, "wants_dedicated_zone": False},
            ).status_code == 200
            assert client.put(
                "/api/v1/partners/plans/select",
                headers=hdr,
                json={"application_id": app_id, "plan_code": "edushamiit_starter"},
            ).status_code == 200

            # Initiate & simulate verified payment + activation
            init = client.post(
                "/api/v1/partners/payments/initiate",
                headers=hdr,
                json={"application_id": app_id, "payment_method": "upi"},
            )
            assert init.status_code == 200, init.text
            pay_obj = init.json()["data"]["payment"]

            from app.routers.partner_onboarding import _finalize_verified_payment
            import asyncio
            fin = asyncio.run(_finalize_verified_payment(
                pay_row=pay_obj,
                gateway_payment_id=f"pay_dir_{suffix}",
                sig_verified=True,
            ))
            partner_id = str(fin["activation"]["partner_id"])
            assigned_domain = str(fin["portal_login_url"])

            # 2. Assigned portal domain MUST be <slug>.shamiit.com (NEVER *.saas.* or partner.*)
            assert ".saas." not in assigned_domain, assigned_domain
            assert not assigned_domain.startswith("https://partner."), assigned_domain
            assert "shamiit.com/login" in assigned_domain, assigned_domain

            welcome_mails = [m for m in captured_bodies if m["to"] == email and "Activated" in m["subject"]]
            assert len(welcome_mails) == 1, welcome_mails
            assert ".saas." not in welcome_mails[0]["html"], welcome_mails[0]["html"]
            assert assigned_domain in welcome_mails[0]["html"], welcome_mails[0]["html"]

            # 3. Admin Portal Partner Directory & Partner 360 Detail MUST have complete details
            owner_email, owner_password = owner_creds()
            adm_login = client.post("/api/auth/login", json={"email": owner_email, "password": owner_password})
            assert adm_login.status_code == 200, adm_login.text
            adm_hdr = {"Authorization": f"Bearer {adm_login.json()['data']['token']}"}

            dir_res = client.get("/api/platform/institutes", headers=adm_hdr, params={"search": org_name})
            assert dir_res.status_code == 200, dir_res.text
            items = dir_res.json()["data"]["items"]
            assert any(str(i["id"]) == partner_id for i in items), f"Partner {partner_id} missing from Directory: {items}"

            det_res = client.get(f"/api/platform/institutes/{partner_id}", headers=adm_hdr)
            assert det_res.status_code == 200, det_res.text
            det = det_res.json()["data"]
            assert det["found"] is True
            assert "Sector 62" in (det["institute"].get("address") or ""), det["institute"]
            assert det["subscription_bundle"].get("plan"), f"Missing plan in Partner 360: {det['subscription_bundle']}"
            assert det["onboarding_summary"]["domain_configured"] is True
            assert det["onboarding_summary"]["mandatory_agreements_signed"] is True
            assert len(det["invitations"]) >= 1
            assert len(det["payments"]) >= 1

            # 4. Availability Check reports exact conflict owner for assigned domain & <slug>.shamiit.com auto-slug
            host_only = assigned_domain.replace("https://", "").split("/")[0]
            chk_dup = client.get(
                "/api/platform/institutes/availability",
                headers=adm_hdr,
                params={"name": "Fresh Test Org", "custom_domain": host_only},
            )
            assert chk_dup.status_code == 200, chk_dup.text
            dup_d = chk_dup.json()["data"]
            assert dup_d["domain_available"] is False
            assert org_name in (dup_d.get("domain_conflict_message") or "")
            assert dup_d.get("domain_conflict_name") == org_name

            chk_empty = client.get(
                "/api/platform/institutes/availability",
                headers=adm_hdr,
                params={"name": f"Alpha Campus {suffix}"},
            )
            assert chk_empty.status_code == 200, chk_empty.text
            sug = chk_empty.json()["data"]["suggested_domain"]
            assert ".saas." not in sug and not sug.startswith("partner.") and sug.endswith(".shamiit.com"), sug

            chk_res = client.get(
                "/api/platform/institutes/availability",
                headers=adm_hdr,
                params={"name": f"Fresh {suffix}", "custom_domain": "shamiit.com"},
            )
            assert chk_res.status_code == 200, chk_res.text
            assert chk_res.json()["data"]["domain_available"] is False
            conflict_owner = chk_res.json()["data"].get("domain_conflict_name")
            assert conflict_owner in ("Shami Innovation & Technologies LLP", "SHAMIIT Cloud Platform Gateway"), chk_res.json()
            assert conflict_owner in (chk_res.json()["data"].get("domain_conflict_message") or "")

            chk_reserved = client.get(
                "/api/platform/institutes/availability",
                headers=adm_hdr,
                params={"name": f"Fresh {suffix}", "custom_domain": "master.shamiit.com"},
            )
            assert chk_reserved.status_code == 200, chk_reserved.text
            assert chk_reserved.json()["data"]["domain_available"] is False
            assert chk_reserved.json()["data"].get("domain_conflict_name") == "SHAMIIT Cloud Platform Gateway"

            monkeypatch.setattr(
                "app.services.domain_service._check_domain_in_edushamiit_sync",
                lambda dom, ex=None: {"in_use": True, "owner_name": "EduSHAMIIT Demo Academy", "owner_kind": "institute"}
                if dom == "edu.shamiit.com" else None,
            )
            chk_edu = client.get(
                "/api/platform/institutes/availability",
                headers=adm_hdr,
                params={"name": f"FreshEdu {suffix}", "custom_domain": "edu.shamiit.com"},
            )
            assert chk_edu.status_code == 200, chk_edu.text
            edu_d = chk_edu.json()["data"]
            assert edu_d["domain_available"] is False
            assert edu_d.get("domain_conflict_name") == "EduSHAMIIT Demo Academy"
            assert "EduSHAMIIT Demo Academy" in (edu_d.get("domain_conflict_message") or "")
    finally:
        if partner_id:
            exec_sql_sync("DELETE FROM public.notifications WHERE institute_id = %s::uuid;", (partner_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_provisioning_outbox WHERE partner_id = %s::uuid;", (partner_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_invitations WHERE partner_id = %s::uuid;", (partner_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.master_partners WHERE id = %s::uuid;", (partner_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.institutes WHERE id = %s::uuid;", (partner_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.central_organizations WHERE id = %s::uuid;", (partner_id,), fetch=False)
        if app_id:
            exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (app_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_applications WHERE id = %s::uuid;", (app_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.partner_email_verification_challenges WHERE LOWER(email) = LOWER(%s);", (email,), fetch=False)
