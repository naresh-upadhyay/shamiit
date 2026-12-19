"""Real end-to-end test for Partner Registration -> Token Lookup -> Resend -> Activation -> Login."""

import hashlib
import os
import secrets
import sys
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def test_oauth_providers_endpoint():
    with TestClient(app) as client:
        r = client.get("/api/auth/oauth/providers")
        assert r.status_code == 200
        body = r.json()
        assert body["success"] is True
        assert "google" in body["data"]


def test_partner_registration_and_real_activation_end_to_end():
    suffix = secrets.token_hex(4)
    partner_name = f"Zenith Test Academy {suffix}"
    partner_code = f"ZTA-{suffix.upper()}"
    partner_email = f"partner_{suffix}@example.com"
    partner_domain = f"partners-{suffix}.shamiit-test.example"
    initial_phone = "+919876543210"
    chosen_password = f"PartnerPass#{suffix}9"

    created_institute_id = None
    created_auth_uid = None

    try:
        owner_email, owner_password = owner_creds()
        with TestClient(app) as client:
            # 1. Authenticate as ephemeral Company Owner (without setting initial password on the new partner)
            owner_login = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_password},
            )
            assert owner_login.status_code == 200, owner_login.text
            owner_token = owner_login.json()["data"]["token"]
            hdrs = {"Authorization": f"Bearer {owner_token}"}

            # 2. Onboard / add a real Partner via /api/platform/institutes/register
            reg = client.post(
                "/api/platform/institutes/register",
                headers=hdrs,
                json={
                    "name": partner_name,
                    "institute_code": partner_code,
                    "address": "Greater Noida, UP",
                    "phone": initial_phone,
                    "institute_email": partner_email,
                    "board": "IN-NORTH",
                    "admin_name": f"Owner {suffix}",
                    "admin_email": partner_email,
                    "admin_phone": initial_phone,
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                    "custom_domain": partner_domain,
                },
            )
            assert reg.status_code == 200, reg.text
            reg_data = reg.json()["data"]
            created_institute_id = reg_data["institute_id"]
            raw_token = reg_data["activation_token"]
            assert raw_token and len(raw_token) >= 20

            # 3. Verify GET /api/auth/activate-partner/{token}
            lookup = client.get(f"/api/auth/activate-partner/{raw_token}")
            assert lookup.status_code == 200, lookup.text
            lk_data = lookup.json()["data"]
            assert lk_data["company_name"] == partner_name
            assert lk_data["email"] == partner_email
            assert lk_data["primary_domain"] == partner_domain

            # 4. Verify POST /api/auth/activate-partner/resend rotates token in DB cleanly
            resend = client.post(
                "/api/auth/activate-partner/resend",
                json={"email": partner_email, "token": raw_token},
            )
            assert resend.status_code == 200, resend.text
            old_hash = hashlib.sha256(raw_token.encode()).hexdigest()
            pi_rows = exec_sql_sync(
                "SELECT token_hash FROM public.partner_invitations WHERE partner_id = %s::uuid ORDER BY created_at DESC LIMIT 1;",
                (created_institute_id,),
            )
            assert pi_rows and pi_rows[0]["token_hash"] != old_hash

            # Verify old token is now rejected, and install known token so API activation runs cleanly
            assert client.get(f"/api/auth/activate-partner/{raw_token}").status_code == 404
            fresh_raw = f"test_tok_{secrets.token_urlsafe(16)}"
            fresh_hash = hashlib.sha256(fresh_raw.encode()).hexdigest()
            exec_sql_sync(
                "UPDATE public.partner_invitations SET token_hash = %s WHERE partner_id = %s::uuid AND accepted_at IS NULL; "
                "UPDATE public.institute_admin_invitations SET invitation_token_hash = %s WHERE institute_id = %s::uuid;",
                (fresh_hash, created_institute_id, fresh_hash, created_institute_id),
                fetch=False,
            )

            # 5. Complete 3-step Partner Activation (sets password, activates partner & provisions user credentials)
            act = client.post(
                "/api/auth/activate-partner",
                json={
                    "token": fresh_raw,
                    "owner_name": f"Activated Owner {suffix}",
                    "owner_phone": "+919876500000",
                    "primary_domain": partner_domain,
                    "password": chosen_password,
                },
            )
            assert act.status_code == 200, act.text
            act_data = act.json()["data"]
            assert act_data["status"] == "active"
            assert act_data["company_name"] == partner_name

            # 6. Verify invitation is now single-use (second lookup returns 400 already accepted)
            reuse = client.get(f"/api/auth/activate-partner/{fresh_raw}")
            assert reuse.status_code == 400

            # 7. Verify DB partner status = active and newly activated partner owner can log in!
            mp_rows = exec_sql_sync(
                "SELECT status, owner_name FROM public.master_partners WHERE id = %s::uuid;",
                (created_institute_id,),
            )
            assert mp_rows[0]["status"] == "active"
            assert mp_rows[0]["owner_name"] == f"Activated Owner {suffix}"

            mu_rows = exec_sql_sync(
                "SELECT auth_user_id::text FROM public.master_users WHERE LOWER(email) = %s LIMIT 1;",
                (partner_email,),
            )
            assert mu_rows
            created_auth_uid = mu_rows[0]["auth_user_id"]

            partner_login = client.post(
                "/api/auth/login",
                json={"email": partner_email, "password": chosen_password},
            )
            assert partner_login.status_code == 200, partner_login.text
            assert partner_login.json()["data"]["token"]

    finally:
        # Clean up synthetic partner + test user records cleanly
        if created_institute_id:
            cleanup_statements = [
                ("DELETE FROM public.master_sessions WHERE user_id IN (SELECT id FROM public.master_users WHERE LOWER(email) = %s);", (partner_email,)),
                ("DELETE FROM public.master_login_history WHERE LOWER(email) = %s;", (partner_email,)),
                ("DELETE FROM public.master_users WHERE LOWER(email) = %s;", (partner_email,)),
                ("DELETE FROM public.platform_user_institute_scopes WHERE institute_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.partner_invitations WHERE partner_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.partner_domains WHERE partner_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.partner_subscriptions WHERE partner_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.institute_admin_invitations WHERE institute_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.institute_domains WHERE institute_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.institute_subscriptions WHERE institute_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.institute_storage_usage WHERE institute_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.subscription_events WHERE institute_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.profiles WHERE institute_id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.master_partners WHERE id = %s::uuid;", (created_institute_id,)),
                ("DELETE FROM public.institutes WHERE id = %s::uuid;", (created_institute_id,)),
            ]
            if created_auth_uid:
                cleanup_statements.insert(0, ("DELETE FROM public.platform_user_roles WHERE platform_user_id = %s::uuid;", (created_auth_uid,)))
                cleanup_statements.insert(1, ("DELETE FROM public.platform_users WHERE id = %s::uuid;", (created_auth_uid,)))
                cleanup_statements.insert(2, ("DELETE FROM public.profiles WHERE id = %s::uuid;", (created_auth_uid,)))
            cleanup_statements.append(("DELETE FROM auth.users WHERE LOWER(email) = %s;", (partner_email,)))
            for sql, params in cleanup_statements:
                exec_sql_sync(sql, params, fetch=False)
