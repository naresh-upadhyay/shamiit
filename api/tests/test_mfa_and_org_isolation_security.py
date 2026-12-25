"""Security E2E tests for strict TOTP expiry/replay & multi-org login isolation (Master)."""

from __future__ import annotations

import asyncio
import base64
import hashlib
import hmac
import struct
import time
from types import SimpleNamespace

import pytest
from fastapi import HTTPException

from app.core import security
from app.routers import identity as identity_router
from app.services import mfa_sync_service as mfa


def _gen_totp_for_counter(secret: str, counter: int) -> str:
    padded = secret.strip().upper()
    padded += "=" * ((8 - len(padded) % 8) % 8)
    key = base64.b32decode(padded)
    msg = struct.pack(">Q", counter)
    digest = hmac.new(key, msg, hashlib.sha1).digest()
    pos = digest[-1] & 0x0F
    truncated = struct.unpack(">I", digest[pos : pos + 4])[0] & 0x7FFFFFFF
    return f"{truncated % 1000000:06d}"


def test_totp_rejects_expired_future_and_replayed_codes(monkeypatch):
    monkeypatch.delenv("MFA_TOTP_WINDOW", raising=False)
    secret = security.generate_totp_secret()
    now_step = int(time.time() // 30)

    current_code = _gen_totp_for_counter(secret, now_step)
    expired_prev_code = _gen_totp_for_counter(secret, now_step - 1)
    expired_old_code = _gen_totp_for_counter(secret, now_step - 3)
    future_code = _gen_totp_for_counter(secret, now_step + 1)

    assert security.verify_totp(secret, current_code) is True
    assert security.verify_totp(secret, expired_prev_code) is False
    assert security.verify_totp(secret, expired_old_code) is False
    assert security.verify_totp(secret, future_code) is False
    assert security.verify_totp(secret, "abc123") is False
    assert security.verify_totp(secret, "12345") is False

    # Replay prevention via verify_effective_mfa_code
    async def fake_resolve(email):
        return {"enabled": True, "secret": secret, "secrets": [secret], "backup_codes": ["ABCD1234"], "sources": ["test"]}

    async def fake_exec_sql(sql, params=(), fetch=False):
        return []

    monkeypatch.setattr(mfa, "resolve_effective_mfa_state", fake_resolve)
    monkeypatch.setattr(mfa, "exec_sql", fake_exec_sql)
    # Disable Redis in unit test to exercise atomic in-memory fallback deterministically
    import sys
    monkeypatch.setitem(sys.modules, "app.cache.redis_client", SimpleNamespace(get_redis=lambda: None))
    mfa._USED_TOTP_STEPS.clear()

    email = "strict-mfa-test@example.org"
    # Expired previous-slot code MUST fail
    assert asyncio.run(mfa.verify_effective_mfa_code(email, expired_prev_code)) is None
    # Future next-slot code MUST fail
    assert asyncio.run(mfa.verify_effective_mfa_code(email, future_code)) is None
    # Current valid code succeeds ONCE
    assert asyncio.run(mfa.verify_effective_mfa_code(email, current_code)) == "totp"
    # Replaying the exact same valid code MUST fail
    assert asyncio.run(mfa.verify_effective_mfa_code(email, current_code)) is None
    # Single-use backup code works
    assert asyncio.run(mfa.verify_effective_mfa_code(email, "abcd1234")) == "backup"


def test_multi_org_isolation_blocks_3rd_org_and_cross_domain_switch(monkeypatch):
    org_a = "11111111-1111-1111-1111-111111111111"
    org_b = "22222222-2222-2222-2222-222222222222"
    org_c = "33333333-3333-3333-3333-333333333333"

    domains = {
        "org-a.example.org": {"org_id": org_a, "org_name": "Org A", "is_active": True, "org_status": "active"},
        "org-b.example.org": {"org_id": org_b, "org_name": "Org B", "is_active": True, "org_status": "active"},
        "org-c.example.org": {"org_id": org_c, "org_name": "Org C", "is_active": True, "org_status": "active"},
    }

    async def fake_resolve_domain(host):
        return domains.get(host.lower())

    monkeypatch.setattr(identity_router, "resolve_domain_org", fake_resolve_domain)
    monkeypatch.setattr(identity_router, "is_reserved_platform_host", lambda h: h == "shamiit.com")
    monkeypatch.setattr(identity_router, "is_local_or_ip_host", lambda h: h in ("localhost", "127.0.0.1"))

    memberships = [
        {"org_id": org_a, "org_name": "Org A", "app_code": "edushamiit_partners", "is_primary": True, "role_code": "partner_owner"},
        {"org_id": org_b, "org_name": "Org B", "app_code": "edushamiit_partners", "is_primary": False, "role_code": "partner_owner"},
    ]
    fake_ident = {"id": "user-a", "email": "user-a@example.org"}
    fake_req = SimpleNamespace(headers={})

    # Allowed on Org A & Org B
    chosen_a, dom_a = asyncio.run(
        identity_router._pick_membership_and_validate_domain(
            ident=fake_ident, memberships=memberships, request=fake_req,
            explicit_host="org-a.example.org", requested_org_id=None, app_code="edushamiit_partners", requested_role=None,
        )
    )
    assert chosen_a["org_id"] == org_a and dom_a["org_id"] == org_a

    chosen_b, dom_b = asyncio.run(
        identity_router._pick_membership_and_validate_domain(
            ident=fake_ident, memberships=memberships, request=fake_req,
            explicit_host="org-b.example.org", requested_org_id=None, app_code="edushamiit_partners", requested_role=None,
        )
    )
    assert chosen_b["org_id"] == org_b and dom_b["org_id"] == org_b

    # BLOCKED on Org C (not a member!)
    with pytest.raises(HTTPException) as exc_c:
        asyncio.run(
            identity_router._pick_membership_and_validate_domain(
                ident=fake_ident, memberships=memberships, request=fake_req,
                explicit_host="org-c.example.org", requested_org_id=None, app_code="edushamiit_partners", requested_role=None,
            )
        )
    assert exc_c.value.status_code == 403

    # BLOCKED on unregistered domain
    with pytest.raises(HTTPException) as exc_unreg:
        asyncio.run(
            identity_router._pick_membership_and_validate_domain(
                ident=fake_ident, memberships=memberships, request=fake_req,
                explicit_host="unknown.example.org", requested_org_id=None, app_code="edushamiit_partners", requested_role=None,
            )
        )
    assert exc_unreg.value.status_code == 403

    # BLOCKED when user has zero memberships
    with pytest.raises(HTTPException) as exc_empty:
        asyncio.run(
            identity_router._pick_membership_and_validate_domain(
                ident=fake_ident, memberships=[], request=fake_req,
                explicit_host="org-a.example.org", requested_org_id=None, app_code="edushamiit_partners", requested_role=None,
            )
        )
    assert exc_empty.value.status_code == 403

    # BLOCKED when requesting Org C explicitly even from central hub
    with pytest.raises(HTTPException) as exc_req_c:
        asyncio.run(
            identity_router._pick_membership_and_validate_domain(
                ident=fake_ident, memberships=memberships, request=fake_req,
                explicit_host="shamiit.com", requested_org_id=org_c, app_code="edushamiit_partners", requested_role=None,
            )
        )
    assert exc_req_c.value.status_code == 403

    # BLOCKED on switch-org from Org A domain to Org B/C
    async def fake_exec_one(sql, params=()):
        return fake_ident

    monkeypatch.setattr(identity_router, "exec_one", fake_exec_one)
    monkeypatch.setattr(
        identity_router,
        "list_identity_memberships",
        lambda _id: asyncio.sleep(0, result=memberships),
    )
    monkeypatch.setattr(
        identity_router,
        "decode_central_token",
        lambda _t: {"email": fake_ident["email"], "jti": None, "is_company_owner": False},
    )
    with pytest.raises(HTTPException) as exc_sw:
        asyncio.run(
            identity_router.central_switch_org(
                identity_router.CentralSwitchOrgRequest(org_id=org_b, host="org-a.example.org"),
                SimpleNamespace(headers={"Authorization": "Bearer fake"}),
            )
        )
    assert exc_sw.value.status_code == 403

    # BLOCKED: Partner-only user cannot log in to shamiit.com Company Portal (no COMPANY_HQ membership)
    with pytest.raises(HTTPException) as exc_hq:
        asyncio.run(
            identity_router._pick_membership_and_validate_domain(
                ident=fake_ident,
                memberships=memberships,
                request=fake_req,
                explicit_host="shamiit.com",
                requested_org_id=None,
                app_code="master",
                requested_role=None,
            )
        )
    assert exc_hq.value.status_code == 403

    # BLOCKED: Partner-only user cannot spoof app_code=edushamiit_partners on shamiit.com either
    with pytest.raises(HTTPException) as exc_hq_spoof:
        asyncio.run(
            identity_router._pick_membership_and_validate_domain(
                ident=fake_ident,
                memberships=memberships,
                request=fake_req,
                explicit_host="shamiit.com",
                requested_org_id=None,
                app_code="edushamiit_partners",
                requested_role=None,
            )
        )
    assert exc_hq_spoof.value.status_code == 403

    # ALLOWED: Company HQ member can log in to shamiit.com
    hq_memberships = [
        {
            "org_id": "00000000-0000-0000-0000-000000000001",
            "org_name": "SHAMIIT HQ",
            "org_type": "COMPANY_HQ",
            "app_code": "master",
            "is_primary": True,
            "role_code": "super_admin",
        }
    ]
    chosen_hq, dom_hq = asyncio.run(
        identity_router._pick_membership_and_validate_domain(
            ident=fake_ident,
            memberships=hq_memberships,
            request=fake_req,
            explicit_host="shamiit.com",
            requested_org_id=None,
            app_code="master",
            requested_role=None,
        )
    )
    assert chosen_hq["org_type"] == "COMPANY_HQ" and dom_hq is None

    # BLOCKED: Legacy partner-scoped master_users/platform_users rows rejected on Master Company Portal
    from app.services import domain_service

    with pytest.raises(HTTPException) as exc_pu_legacy:
        asyncio.run(
            domain_service.assert_master_hq_portal_access(
                SimpleNamespace(headers={"origin": "https://shamiit.com"}),
                email="legacy-partner@example.org",
                platform_identity={
                    "email": "legacy-partner@example.org",
                    "is_platform_owner": False,
                    "all_institutes_scope": False,
                    "department": "B2B Partner",
                    "designation": "Partner Owner",
                },
            )
        )
    assert exc_pu_legacy.value.status_code == 403

    with pytest.raises(HTTPException) as exc_mu_legacy:
        asyncio.run(
            domain_service.assert_master_hq_portal_access(
                SimpleNamespace(headers={"origin": "https://shamiit.com"}),
                email="legacy-partner@example.org",
                master_row={
                    "email": "legacy-partner@example.org",
                    "is_company_owner": False,
                    "department": "B2B Partner",
                    "designation": "Partner Owner",
                },
            )
        )
    assert exc_mu_legacy.value.status_code == 403
