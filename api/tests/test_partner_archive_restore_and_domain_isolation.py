"""
End-to-end verification on Master Control Plane for:
  1. Soft-delete -> Archive & Restore/Recovery (zero hard deletion of partners/institutes).
  2. Strict 1:1 Domain Isolation across active, suspended, paused, and archived orgs.
  3. Removal of hardcoded edu.shamiit.com / academic.shamiit.com bypasses.
"""
from __future__ import annotations

import os
import sys
import uuid
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from app.main import app  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402
from app.services.domain_service import (  # noqa: E402
    _PORTAL_MAP_PATH,
    invalidate_domain_cache,
    is_reserved_platform_host,
    sync_nginx_portal_map_sync,
)


def _get_owner_token() -> tuple[str, str]:
    rows = exec_sql_sync(
        "SELECT id::text, email, full_name FROM public.platform_users WHERE deleted_at IS NULL AND COALESCE(is_platform_owner, FALSE) = TRUE LIMIT 1;",
        (),
        fetch=True,
    )
    assert rows, "Need at least one platform owner in Master DB"
    owner = rows[0]
    from datetime import datetime, timedelta, timezone
    from jose import jwt
    from app.config import settings

    jti = f"test-jti-{uuid.uuid4().hex[:12]}"
    exec_sql_sync(
        """
        INSERT INTO public.platform_admin_sessions (platform_user_id, token_jti, mfa_verified, is_active, expires_at)
        VALUES (%s::uuid, %s, TRUE, TRUE, NOW() + INTERVAL '2 hours');
        """,
        (owner["id"], jti),
        fetch=False,
    )
    secret = settings.SUPABASE_JWT_SECRET or settings.JWT_SECRET
    tok = jwt.encode(
        {
            "sub": owner["id"],
            "email": owner["email"],
            "role": "authenticated",
            "aud": "authenticated",
            "token_domain": "platform",
            "jti": jti,
            "exp": datetime.now(timezone.utc) + timedelta(hours=2),
        },
        secret,
        algorithm="HS256",
    )
    return tok, jti


def test_master_soft_delete_archive_restore_and_domain_isolation():
    tag = uuid.uuid4().hex[:8]
    dom_shared = f"shared-{tag}.example.org"
    dom_reclaimed = f"reclaim-{tag}.example.org"
    created_ids = []
    jti = ""

    with TestClient(app) as client:
        token, jti = _get_owner_token()
        hdrs = {"Authorization": f"Bearer {token}"}

        try:
            # 1. edu.shamiit.com & academic.shamiit.com MUST NOT be reserved hosts even if set in legacy env vars
            prev_ph = os.environ.get("PLATFORM_HOSTNAMES")
            os.environ["PLATFORM_HOSTNAMES"] = "edu.shamiit.com,academic.shamiit.com,partners.shamiit.com"
            try:
                assert is_reserved_platform_host("edu.shamiit.com") is False
                assert is_reserved_platform_host("academic.shamiit.com") is False
                assert is_reserved_platform_host("partners.shamiit.com") is False
                assert is_reserved_platform_host("shamiit.com") is True
                assert is_reserved_platform_host("eduapi.shamiit.com") is True

                assert client.get("/api/public/tls-check?domain=edu.shamiit.com").status_code in (403, 404)
                assert client.get("/api/public/tls-check?domain=shamiit.com").status_code == 200
            finally:
                if prev_ph is None:
                    os.environ.pop("PLATFORM_HOSTNAMES", None)
                else:
                    os.environ["PLATFORM_HOSTNAMES"] = prev_ph

            # 2. Register Partner A with dom_shared
            r1 = client.post(
                "/api/platform/partners/register",
                headers=hdrs,
                json={
                    "name": f"Archive Alpha {tag}",
                    "admin_name": "Alpha Owner",
                    "admin_email": f"alpha-{tag}@example.org",
                    "custom_domain": dom_shared,
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                },
            )
            assert r1.status_code == 200, r1.text
            p1_id = r1.json()["data"]["institute_id"]
            created_ids.append(p1_id)

            # 3. Same domain CANNOT be assigned to Partner B while Partner A is active or even suspended
            r_dup = client.post(
                "/api/platform/partners/register",
                headers=hdrs,
                json={
                    "name": f"Conflict Beta {tag}",
                    "admin_name": "Beta Owner",
                    "admin_email": f"beta-{tag}@example.org",
                    "custom_domain": dom_shared,
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                },
            )
            assert r_dup.status_code == 409, r_dup.text

            # Suspend Partner A — domain MUST STAY RESERVED (still not assignable to Partner B)
            susp = client.post(
                f"/api/platform/partners/{p1_id}/status",
                headers=hdrs,
                json={"action": "suspend", "reason": "Test suspension preserves domain lock"},
            )
            assert susp.status_code == 200, susp.text

            r_dup_susp = client.post(
                "/api/platform/partners/register",
                headers=hdrs,
                json={
                    "name": f"Conflict Suspended {tag}",
                    "admin_name": "Beta Owner",
                    "admin_email": f"beta2-{tag}@example.org",
                    "custom_domain": dom_shared,
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                },
            )
            assert r_dup_susp.status_code == 409, r_dup_susp.text

            # 4. Internal domain-check verifies conflict cleanly
            sync_secret = (os.environ.get("MASTER_SYNC_SECRET") or os.environ.get("JWT_SECRET") or "").strip()
            if sync_secret:
                dc = client.get(
                    "/api/internal/identity/domain-check",
                    params={"domain": dom_shared},
                    headers={"X-Master-Sync-Secret": sync_secret},
                )
                assert dc.status_code == 200
                assert dc.json()["available"] is False

            # 5. Soft-delete / archive Partner A -> data preserved, archived filter lists it, domain freed!
            arch = client.delete(f"/api/platform/partners/{p1_id}", headers=hdrs)
            assert arch.status_code == 200, arch.text
            assert dom_shared in (arch.json()["data"].get("released_domains") or [])

            # Row STILL exists in DB with deleted_at IS NOT NULL and archived_primary_domain preserved!
            db_row = exec_sql_sync(
                "SELECT deleted_at, status, archived_primary_domain, primary_domain FROM public.master_partners WHERE id = %s::uuid;",
                (p1_id,),
                fetch=True,
            )[0]
            assert db_row["deleted_at"] is not None
            assert db_row["status"] == "archived"
            assert db_row["archived_primary_domain"] == dom_shared
            assert (db_row["primary_domain"] or "") == ""

            # Listed under status=archived, hidden from default active list
            lst_arch = client.get(f"/api/platform/partners?status=archived&search={tag}", headers=hdrs).json()["data"]
            assert any(str(x["id"]) == p1_id and x["is_archived"] is True for x in lst_arch["items"])
            lst_def = client.get(f"/api/platform/partners?search=Archive Alpha {tag}", headers=hdrs).json()["data"]
            assert not any(str(x["id"]) == p1_id for x in lst_def["items"])

            # Freed domain can now be assigned to Partner B!
            r2 = client.post(
                "/api/platform/partners/register",
                headers=hdrs,
                json={
                    "name": f"Reclaim Beta {tag}",
                    "admin_name": "Beta Owner",
                    "admin_email": f"beta3-{tag}@example.org",
                    "custom_domain": dom_shared,
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                },
            )
            assert r2.status_code == 200, r2.text
            p2_id = r2.json()["data"]["institute_id"]
            created_ids.append(p2_id)

            # 6. Restore Partner A while Partner B owns dom_shared -> restores Partner A WITHOUT stealing dom_shared!
            rest1 = client.post(f"/api/platform/partners/{p1_id}/restore", headers=hdrs)
            assert rest1.status_code == 200, rest1.text
            rest1_data = rest1.json()["data"]
            assert rest1_data["domain_conflict_skipped"] is True
            assert rest1_data["restored_domain"] is None

            # Verify Partner A is active again under default list, and Partner B still exclusively holds dom_shared
            lst_active = client.get(f"/api/platform/partners?search=Archive Alpha {tag}", headers=hdrs).json()["data"]
            assert any(str(x["id"]) == p1_id and not x["is_archived"] for x in lst_active["items"])

            # 7. Archive & Restore WITH unclaimed domain (dom_reclaimed) -> re-attaches domain cleanly!
            r3 = client.post(
                "/api/platform/partners/register",
                headers=hdrs,
                json={
                    "name": f"Self Recover {tag}",
                    "admin_name": "Gamma Owner",
                    "admin_email": f"gamma-{tag}@example.org",
                    "custom_domain": dom_reclaimed,
                    "plan_code": "growth_partner",
                    "billing_cycle": "trial",
                },
            )
            assert r3.status_code == 200, r3.text
            p3_id = r3.json()["data"]["institute_id"]
            created_ids.append(p3_id)

            assert client.delete(f"/api/platform/partners/{p3_id}", headers=hdrs).status_code == 200
            rest3 = client.post(f"/api/platform/partners/{p3_id}/restore", headers=hdrs)
            assert rest3.status_code == 200, rest3.text
            assert rest3.json()["data"]["domain_conflict_skipped"] is False
            assert rest3.json()["data"]["restored_domain"] == dom_reclaimed

            # 7b. Verify full lifecycle status transitions via /status (trial -> grace_period -> inactive -> suspended -> archived -> active)
            for st_action, exp_st in [
                ("trial", "trial"),
                ("grace_period", "grace_period"),
                ("inactive", "inactive"),
                ("suspended", "suspended"),
                ("archived", "archived"),
                ("active", "active"),
            ]:
                st_res = client.post(
                    f"/api/platform/institutes/{p3_id}/status",
                    headers=hdrs,
                    json={"action": st_action, "reason": f"E2E status test -> {st_action}"},
                )
                assert st_res.status_code == 200, f"Status transition {st_action} failed: {st_res.text}"
                assert st_res.json()["data"]["new_status"] == exp_st

            # 8. portal_map.conf does NOT hardcode edu.shamiit.com or ~^(partners|platform)\. wildcard
            invalidate_domain_cache()
            sync_nginx_portal_map_sync()
            map_txt = Path(_PORTAL_MAP_PATH).read_text(encoding="utf-8")
            assert "~^(partners|platform)\\." not in map_txt
            assert "edu.shamiit.com" not in map_txt

        finally:
            if jti:
                exec_sql_sync("DELETE FROM public.platform_admin_sessions WHERE token_jti = %s;", (jti,), fetch=False)
            # Clean up synthetic test records completely across all child tables (test teardown only)
            from tests.e2e_auth_helper import purge_test_org_tree_sync
            purge_test_org_tree_sync(org_ids=created_ids, domains=[dom_shared, dom_reclaimed])
            invalidate_domain_cache()
            sync_nginx_portal_map_sync()
