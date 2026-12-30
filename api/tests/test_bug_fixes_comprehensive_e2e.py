"""
Comprehensive E2E Verification for SHAMIIT Master Bug Fixes:
  1. Partner Registration Pending-Activation Lifecycle + Activation Confirmation Domain Setup Follow-up Email
  2. Corporate Office Space Booking Lookups (CORPORATE_BOOKING_PURPOSE, CORPORATE_ORGANIZER_ROLE, BOOKING_PURPOSE)
  3. My Profile Empty Optional Demographics (no hardcoded 01/01/1990 / Prefer not to say / O+ / Indian / General)
  4. Live Meetings Heartbeat session_ended + WebSocket End-for-All Signal
"""

from __future__ import annotations

import hashlib
import os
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
from tests.e2e_auth_helper import owner_creds, purge_test_org_tree_sync  # noqa: E402


def test_partner_pending_activation_and_followup_domain_email():
    suffix = secrets.token_hex(4)
    partner_name = f"E2E Matrix Partner {suffix}"
    partner_code = f"MPR-{suffix.upper()}"
    partner_email = f"__e2e_partner_{suffix}@example.com"
    partner_domain = f"matrix-{suffix}.shamiit-test.example"
    chosen_password = f"PartnerPass#{suffix}9"
    sent_emails: list[dict] = []

    class _CaptureEmailSvc:
        def send_email(self, *, to_email: str, subject: str, html_content: str, **kwargs):
            sent_emails.append({"to": to_email, "subject": subject, "html": html_content})
            return True

    import app.platform.institutes as inst_mod
    import app.routers.auth as auth_mod

    orig_inst_email = inst_mod.get_email_service
    orig_get_email_svc = None
    try:
        from app.services import email_service as es_mod
        orig_get_email_svc = es_mod.get_email_service
        es_mod.get_email_service = lambda: _CaptureEmailSvc()
    except Exception:
        pass
    inst_mod.get_email_service = lambda: _CaptureEmailSvc()

    created_partner_id = None
    try:
        owner_email, owner_password = owner_creds()
        with TestClient(app) as client:
            login_resp = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_password},
            )
            assert login_resp.status_code == 200, login_resp.text
            owner_token = login_resp.json()["data"]["token"]
            hdrs = {"Authorization": f"Bearer {owner_token}"}

            reg = client.post(
                "/api/platform/institutes/register",
                headers=hdrs,
                json={
                    "name": partner_name,
                    "institute_code": partner_code,
                    "address": "Noida",
                    "phone": "+919800001234",
                    "institute_email": partner_email,
                    "board": "IN-NORTH",
                    "admin_name": f"Owner {suffix}",
                    "admin_email": partner_email,
                    "admin_phone": "+919800001234",
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                    "custom_domain": partner_domain,
                },
            )
            assert reg.status_code == 200, reg.text
            data = reg.json()["data"]
            created_partner_id = data["institute_id"]
            raw_token = data["activation_token"]

            assert data["status"] == "pending_activation"
            mp = exec_one_sync(
                "SELECT status FROM public.master_partners WHERE id = %s::uuid;",
                (created_partner_id,),
            )
            assert mp and mp["status"] == "pending_activation"
            assert any("Custom Domain" in e["html"] for e in sent_emails), sent_emails

            sent_emails.clear()
            act = client.post(
                "/api/auth/activate-partner",
                json={
                    "token": raw_token,
                    "owner_name": f"Activated {suffix}",
                    "owner_phone": "+919800001234",
                    "primary_domain": partner_domain,
                    "password": chosen_password,
                },
            )
            assert act.status_code == 200, act.text
            act_data = act.json()["data"]
            assert act_data["status"] == "active"
            assert act_data["domains_setup_url"].endswith("/platform/domains")
            assert any(
                "Custom Domain Setup" in e["subject"] and "/platform/domains" in e["html"]
                for e in sent_emails
            ), sent_emails
    finally:
        inst_mod.get_email_service = orig_inst_email
        if orig_get_email_svc is not None:
            from app.services import email_service as es_mod
            es_mod.get_email_service = orig_get_email_svc
        if created_partner_id:
            purge_test_org_tree_sync(
                org_ids=[created_partner_id],
                emails=[partner_email],
                domains=[partner_domain],
            )


def test_corporate_space_lookups_and_empty_profile_defaults():
    tag = secrets.token_hex(4)
    temp_uid = str(uuid.uuid4())
    temp_email = f"__e2e_prof_{tag}@shamiit.test"
    owner_email, owner_password = owner_creds()

    try:
        exec_sql_sync(
            """
            INSERT INTO auth.users (
                id, instance_id, aud, role, email, encrypted_password,
                email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                created_at, updated_at, is_sso_user, confirmation_token, email_change,
                email_change_token_new, recovery_token
            )
            VALUES (
                %s::uuid, '00000000-0000-0000-0000-000000000000',
                'authenticated', 'authenticated', %s, crypt('Pass#1234', gen_salt('bf')),
                NOW(), '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
                NOW(), NOW(), FALSE, '', '', '', ''
            );
            """,
            (temp_uid, temp_email),
            fetch=False,
        )
        exec_sql_sync(
            "INSERT INTO public.platform_users (id, email, full_name, status) VALUES (%s::uuid, %s, 'Profile Clean Check', 'active');",
            (temp_uid, temp_email),
            fetch=False,
        )
        res = exec_one_sync(
            "SELECT public.fn_platform_compat_my_profile(%s::uuid) AS res;",
            (temp_uid,),
        )
        p = ((res or {}).get("res") or {}).get("profile") or {}
        assert p.get("date_of_birth") == ""
        assert p.get("gender") == ""
        assert p.get("blood_group") == ""
        assert p.get("nationality") == ""
        assert p.get("category") == ""

        with TestClient(app) as client:
            login_resp = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_password},
            )
            assert login_resp.status_code == 200, login_resp.text
            hdrs = {"Authorization": f"Bearer {login_resp.json()['data']['token']}"}

            for code in ("CORPORATE_BOOKING_PURPOSE", "BOOKING_PURPOSE"):
                r = client.get(f"/api/lookups/code/{code}", headers=hdrs)
                assert r.status_code == 200, r.text
                labels = [v["label"] for v in (r.json().get("values") or [])]
                assert "Conference" in labels
                assert "Client Meeting" in labels
                assert "Class / Lecture Instruction" not in labels
                assert "Sports & Athletic Training" not in labels

            roles = client.get("/api/lookups/code/CORPORATE_ORGANIZER_ROLE", headers=hdrs)
            assert roles.status_code == 200, roles.text
            role_labels = [v["label"] for v in (roles.json().get("values") or [])]
            assert "Department Head" in role_labels
    finally:
        exec_sql_sync("DELETE FROM public.platform_users WHERE id = %s::uuid;", (temp_uid,), fetch=False)
        exec_sql_sync("DELETE FROM auth.users WHERE id = %s::uuid;", (temp_uid,), fetch=False)


def test_master_live_meeting_end_for_all_ws_and_heartbeat():
    owner_email, owner_password = owner_creds()
    sid = str(uuid.uuid4())
    tag = secrets.token_hex(3)
    try:
        with TestClient(app) as client:
            login_resp = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_password},
            )
            assert login_resp.status_code == 200, login_resp.text
            user_data = login_resp.json()["data"]["user"]
            hdrs = {"Authorization": f"Bearer {login_resp.json()['data']['token']}"}
            hq_id = user_data["institute_id"]
            uid = user_data["id"]

            exec_sql_sync(
                """
                INSERT INTO public.live_classes (id, institute_id, teacher_id, title, scheduled_at, status, is_live, room_code, created_by)
                VALUES (%s::uuid, %s::uuid, %s::uuid, %s, NOW(), 'live', TRUE, %s, %s::uuid);
                """,
                (sid, hq_id, uid, f"E2E Meeting {tag}", f"edu-m-{tag}", uid),
                fetch=False,
            )

            with client.websocket_connect(f"/api/live-classes/{sid}/ws") as ws:
                hb1 = client.post(f"/api/live-classes/{sid}/heartbeat", headers=hdrs, json={})
                assert hb1.status_code == 200, hb1.text
                assert hb1.json().get("session_ended") is False

                end_r = client.post(f"/api/live-classes/{sid}/end", headers=hdrs, json={})
                assert end_r.status_code == 200, end_r.text
                msg = ws.receive_json()
                assert msg.get("type") == "session_ended"

            hb2 = client.post(f"/api/live-classes/{sid}/heartbeat", headers=hdrs, json={})
            assert hb2.status_code == 200, hb2.text
            assert hb2.json().get("session_ended") is True
    finally:
        exec_sql_sync("DELETE FROM public.live_classes WHERE id = %s::uuid;", (sid,), fetch=False)
