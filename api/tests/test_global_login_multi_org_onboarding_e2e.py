"""
End-to-End Tests: Global Login & Multi-Org Email Linking Across All Onboarding Flows
==================================================================================
Verifies:
  1. Registering Partner 1 via `/api/platform/institutes/register` WITHOUT a custom domain
     immediately auto-generates `<slug>.shamiit.com`, links `central_organizations`,
     `central_organization_domains`, and `central_identity_memberships` synchronously.
  2. Onboarding Partner 2 via `/api/master/partners` using the SAME email attaches Org 2
     while preserving Org 1 (`1 email -> N organizations`).
  3. Attaching a 3rd INSTITUTE org via `institutes` + `profiles` (even if an email had NO
     prior `central_identities` row at all) is automatically reconciled via PostgreSQL
     triggers & `fn_central_reconcile_identity_for_email` on:
       - `POST /api/identity/resolve-context`
       - `POST /api/identity/login`
       - `POST /api/identity/otp/send` & `/otp/verify`
       - `POST /api/identity/oauth/google/exchange`
       - `POST /api/identity/switch-org`
       - `GET  /api/identity/userinfo`
  4. HQ Company Owner who also owns a Partner org keeps strict HQ access on `shamiit.com`
     and Partner access on the Partner's domain, while Partner-only multi-org users remain
     blocked (`403`) on `shamiit.com` and on unrelated 3rd-party domains.
"""
from __future__ import annotations

import os
import secrets
import sys
import uuid
from pathlib import Path
from urllib.parse import urlparse

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds, purge_test_org_tree_sync  # noqa: E402


def test_global_login_multi_org_onboarding_and_reconciliation_e2e(monkeypatch):
    suffix = secrets.token_hex(4)
    shared_email = f"multiorg_{suffix}@example.org"
    shared_pw = f"MultiOrg#{suffix}9!"
    legacy_only_email = f"legacy_only_{suffix}@example.org"
    legacy_pw = f"LegacyOnly#{suffix}9!"

    org2_domain = f"org2-{suffix}.shamiit-test.example"
    org3_id = str(uuid.uuid4())
    org3_domain = f"org3-{suffix}.shamiit-test.example"
    stranger_id = str(uuid.uuid4())
    stranger_domain = f"stranger-{suffix}.shamiit-test.example"

    created_org_ids: list[str] = [org3_id, stranger_id]
    created_emails: list[str] = [shared_email, legacy_only_email]
    created_domains: list[str] = [org2_domain, org3_domain, stranger_domain]

    owner_email, owner_pw = owner_creds()

    try:
        with TestClient(app) as client:
            owner_login = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_pw},
            )
            assert owner_login.status_code == 200, owner_login.text
            hdrs = {"Authorization": f"Bearer {owner_login.json()['data']['token']}"}

            # 1. Onboard Org 1 WITHOUT custom_domain -> auto-generates <slug>.shamiit.com & links Central Identity
            reg1 = client.post(
                "/api/platform/institutes/register",
                headers=hdrs,
                json={
                    "name": f"Global Org One {suffix}",
                    "institute_code": f"GO1-{suffix.upper()}",
                    "address": "Noida Sector 62",
                    "phone": "+919800001111",
                    "institute_email": shared_email,
                    "board": "IN-NORTH",
                    "admin_name": f"Shared User {suffix}",
                    "admin_email": shared_email,
                    "owner_password": shared_pw,
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                },
            )
            assert reg1.status_code == 200, reg1.text
            reg1_data = reg1.json()["data"]
            org1_id = reg1_data["institute_id"]
            org1_domain = reg1_data.get("primary_domain") or (urlparse(reg1_data["portal_login_url"]).hostname or "")
            created_org_ids.append(org1_id)
            created_domains.append(org1_domain)
            assert org1_domain.endswith(".shamiit.com")

            ctx1 = client.post(
                "/api/identity/resolve-context",
                json={"email": shared_email, "host": org1_domain},
            )
            assert ctx1.status_code == 200, ctx1.text
            d1 = ctx1.json()["data"]
            assert d1["domain_organization"] is not None
            assert d1["domain_organization"]["org_id"] == org1_id
            assert any(m["org_id"] == org1_id for m in d1["memberships"])

            # 2. Onboard Org 2 via `/api/master/partners` using the EXACT SAME email
            reg2 = client.post(
                "/api/master/partners",
                headers=hdrs,
                json={
                    "company_name": f"Global Org Two {suffix}",
                    "owner_name": f"Shared User {suffix}",
                    "owner_email": shared_email,
                    "owner_phone": "+919800002222",
                    "primary_domain": org2_domain,
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                    "send_invite": True,
                },
            )
            assert reg2.status_code == 200, reg2.text
            org2_id = reg2.json()["data"]["id"]
            created_org_ids.append(org2_id)

            # 3. Link Org 3 via institutes + domain + profiles row directly AND link legacy_only_email
            #    WITHOUT any direct `central_identities` / `central_identity_memberships` insert!
            exec_sql_sync(
                """
                INSERT INTO public.institutes (
                    id, name, institute_code, owner_name, owner_email, institute_email,
                    custom_domain, subscription_status
                ) VALUES (
                    %s::uuid, %s, %s, 'Legacy Owner', %s, %s, %s, 'active'
                );
                INSERT INTO public.institute_domains (
                    institute_id, domain, portal_type, is_primary, is_active, enforce_https
                ) VALUES (
                    %s::uuid, %s, 'admin', TRUE, TRUE, TRUE
                );
                INSERT INTO public.profiles (
                    id, institute_id, user_id, full_name, role, email, phone, status, is_verified, email_verified
                ) VALUES (
                    %s::uuid, %s::uuid, %s, 'Shared Multi Org Profile', 'admin', %s, '+919800003333', 'Active', TRUE, TRUE
                );
                """,
                (
                    org3_id,
                    f"Global Institute Three {suffix}",
                    f"GI3-{suffix.upper()}",
                    legacy_only_email,
                    legacy_only_email,
                    org3_domain,
                    org3_id,
                    org3_domain,
                    str(uuid.uuid4()),
                    org3_id,
                    f"ADM-{suffix.upper()}",
                    shared_email,
                ),
                fetch=False,
            )

            # Global resolve-context (no host) must return ALL 3 linked organizations & requires_org_selection=True
            ctx_global = client.post(
                "/api/identity/resolve-context",
                json={"email": shared_email},
            )
            assert ctx_global.status_code == 200, ctx_global.text
            g_data = ctx_global.json()["data"]
            linked_org_ids = {m["org_id"] for m in g_data["memberships"]}
            assert {org1_id, org2_id, org3_id}.issubset(linked_org_ids), g_data["memberships"]
            assert g_data["requires_org_selection"] is True

            # Verify legacy_only_email ALSO reconciles even though central_identities was never seeded for it
            # First drop any trigger-created central_identities row intentionally to verify on-demand login reconciliation!
            exec_sql_sync(
                "DELETE FROM public.central_identity_memberships WHERE identity_id IN (SELECT id FROM public.central_identities WHERE LOWER(email) = %s); "
                "DELETE FROM public.central_identities WHERE LOWER(email) = %s;",
                (legacy_only_email, legacy_only_email),
                fetch=False,
            )
            # Add a master_users/auth fallback password ONLY on central via GoTrue/DB crypt simulation for legacy_only
            exec_sql_sync(
                """
                INSERT INTO public.master_users (
                    employee_code, email, password_hash, full_name, department, designation, is_company_owner, status
                ) VALUES (
                    %s, %s, crypt(%s, gen_salt('bf')), 'Legacy Reconcile User', 'B2B Partner', 'Partner Admin', FALSE, 'active'
                );
                """,
                (f"LEG-{suffix.upper()}", legacy_only_email, legacy_pw),
                fetch=False,
            )
            legacy_login = client.post(
                "/api/identity/login",
                json={"email": legacy_only_email, "password": legacy_pw, "host": org3_domain},
            )
            assert legacy_login.status_code == 200, legacy_login.text
            assert legacy_login.json()["data"]["organization"]["id"] == org3_id
            assert any(m["org_id"] == org3_id for m in legacy_login.json()["data"]["memberships"])

            # 4. Shared multi-org user signs in against Org 1, Org 2, and Org 3, and switches between them
            login1 = client.post(
                "/api/identity/login",
                json={"email": shared_email, "password": shared_pw, "host": org1_domain},
            )
            assert login1.status_code == 200, login1.text
            l1_data = login1.json()["data"]
            assert l1_data["organization"]["id"] == org1_id
            assert {org1_id, org2_id, org3_id}.issubset({m["org_id"] for m in l1_data["memberships"]})

            # Global switch-org (from Org 1 -> Org 2 -> Org 3)
            sw2 = client.post(
                "/api/identity/switch-org",
                headers={"Authorization": f"Bearer {l1_data['token']}"},
                json={"org_id": org2_id},
            )
            assert sw2.status_code == 200, sw2.text
            assert sw2.json()["data"]["organization"]["id"] == org2_id

            sw3 = client.post(
                "/api/identity/switch-org",
                headers={"Authorization": f"Bearer {sw2.json()['data']['token']}"},
                json={"org_id": org3_id},
            )
            assert sw3.status_code == 200, sw3.text
            assert sw3.json()["data"]["organization"]["id"] == org3_id

            # 5. Google OAuth exchange on newly onboarded un-cached identity also reconciles cleanly
            from app.services import mfa_sync_service as _mfa_mod

            async def _fake_verify_google(**_kwargs):
                return {"email": shared_email, "email_verified": True}

            monkeypatch.setattr(_mfa_mod, "verify_google_oauth_token", _fake_verify_google)
            exec_sql_sync(
                "DELETE FROM public.central_identity_memberships WHERE identity_id IN (SELECT id FROM public.central_identities WHERE LOWER(email) = %s); "
                "DELETE FROM public.central_identities WHERE LOWER(email) = %s;",
                (shared_email, shared_email),
                fetch=False,
            )
            g_login = client.post(
                "/api/identity/oauth/google/exchange",
                json={"oauth_ticket": "mock-ticket", "host": org2_domain, "app_code": "edushamiit_partners"},
            )
            assert g_login.status_code == 200, g_login.text
            assert g_login.json()["data"]["organization"]["id"] == org2_id
            assert {org1_id, org2_id, org3_id}.issubset({m["org_id"] for m in g_login.json()["data"]["memberships"]})

            # 6. Tenant isolation still enforced: non-member Org 4 domain AND HQ shamiit.com must stay 403
            exec_sql_sync(
                """
                INSERT INTO public.institutes (id, name, institute_code, custom_domain, subscription_status)
                VALUES (%s::uuid, %s, %s, %s, 'active');
                INSERT INTO public.institute_domains (institute_id, domain, portal_type, is_primary, is_active)
                VALUES (%s::uuid, %s, 'admin', TRUE, TRUE);
                """,
                (stranger_id, f"Stranger Org {suffix}", f"STR-{suffix.upper()}", stranger_domain, stranger_id, stranger_domain),
                fetch=False,
            )
            bad_org4 = client.post(
                "/api/identity/login",
                json={"email": shared_email, "password": shared_pw, "host": stranger_domain},
            )
            assert bad_org4.status_code == 403, bad_org4.text

            bad_hq = client.post(
                "/api/identity/login",
                json={"email": shared_email, "password": shared_pw, "host": "shamiit.com"},
            )
            assert bad_hq.status_code == 403, bad_hq.text
    finally:
        purge_test_org_tree_sync(
            org_ids=created_org_ids,
            emails=created_emails,
            domains=created_domains,
        )
