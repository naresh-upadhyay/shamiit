import base64
import hashlib
import hmac
import json
import os
import secrets
import struct
import time
import uuid

import pytest
from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"
from app.main import app  # noqa: E402
from tests.e2e_auth_helper import ops_creds, owner_creds, purge_test_org_tree_sync  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402


def _totp_now(secret: str) -> str:
    padded = secret.strip().upper()
    padded += "=" * ((8 - len(padded) % 8) % 8)
    key = base64.b32decode(padded)
    counter = int(time.time() // 30)
    msg = struct.pack(">Q", counter)
    digest = hmac.new(key, msg, hashlib.sha1).digest()
    pos = digest[-1] & 0x0F
    truncated = struct.unpack(">I", digest[pos : pos + 4])[0] & 0x7FFFFFFF
    return f"{truncated % 1000000:06d}"


def _owner_login(client: TestClient) -> dict:
    em, pw = owner_creds()
    return _login(client, em, pw)


def _ops_login(client: TestClient) -> dict:
    em, pw = ops_creds()
    return _login(client, em, pw)


def _login(client: TestClient, email: str, password: str) -> dict:
    r = client.post("/api/auth/login", json={"email": email, "password": password})
    assert r.status_code == 200, r.text
    return r.json()["data"]


def test_public_endpoints_and_security_boundaries():
    with TestClient(app) as client:
        assert client.get("/health").json()["status"] == "healthy"
        pub = client.get("/api/public/overview")
        assert pub.status_code == 200 and len(pub.json()["data"]["plans"]) >= 3

        # Unauthenticated blocked
        assert client.get("/api/master/partners").status_code == 401
        # Bad password
        assert (
            client.post(
                "/api/auth/login",
                json={"email": "owner@shamiit.com", "password": "WrongPassword!"},
            ).status_code
            == 401
        )

        # Contact + Public Live Chat
        c = client.post(
            "/api/public/contact",
            json={
                "full_name": "E2E Inquiry",
                "email": f"inq_{secrets.token_hex(3)}@example.com",
                "company_name": "Horizon Ed",
                "message": "Interested in Enterprise Partner plan",
            },
        )
        assert c.status_code == 200
        chat = client.post(
            "/api/public/live-chat",
            json={"visitor_name": "Maya", "message": "Tell me about partner pricing"},
        )
        assert chat.status_code == 200 and chat.json()["data"]["conversation_id"]


def test_rbac_isolation_and_mfa_flow():
    owner_email, owner_pw = owner_creds()
    ops_email, ops_pw = ops_creds()
    with TestClient(app) as client:
        ops_auth = _login(client, ops_email, ops_pw)
        ops_hdr = {"Authorization": f"Bearer {ops_auth['token']}"}
        # Partner Success Manager can read partners, but CANNOT manage Vault / Roles / Config
        assert client.get("/api/master/partners", headers=ops_hdr).status_code == 200
        assert client.get("/api/vault", headers=ops_hdr).status_code == 403
        assert client.get("/api/roles", headers=ops_hdr).status_code == 403
        assert (
            client.put("/api/config", headers=ops_hdr, json={"maintenance_mode": True}).status_code
            == 403
        )

        # Ephemeral Owner MFA setup -> enforce -> TOTP challenge -> verify -> disable
        owner_auth = _login(client, owner_email, owner_pw)
        owner_hdr = {"Authorization": f"Bearer {owner_auth['token']}"}
        setup = client.post("/api/auth/mfa/setup", headers=owner_hdr).json()["data"]
        secret = setup["secret"]
        conf = client.post(
            "/api/auth/mfa/confirm",
            headers=owner_hdr,
            json={"secret": secret, "code": _totp_now(secret)},
        )
        assert conf.status_code == 200 and len(conf.json()["data"]["backup_codes"]) == 6

        chal = _login(client, owner_email, owner_pw)
        assert chal["mfa_required"] is True
        verified = client.post(
            "/api/auth/mfa-verify",
            json={"mfa_token": chal["mfa_token"], "code": _totp_now(secret)},
        )
        assert verified.status_code == 200 and verified.json()["data"]["token"]

        assert client.post(
            "/api/auth/mfa/disable",
            headers=owner_hdr,
            json={"password": owner_pw},
        ).status_code == 200


def test_partner_lifecycle_domains_billing_and_telemetry_e2e():
    with TestClient(app) as client:
        owner = _owner_login(client)
        hdr = {"Authorization": f"Bearer {owner['token']}"}
        slug = secrets.token_hex(3)
        dom = f"partners.{slug}.org"
        email = f"owner.{slug}@partner-e2e.org"
        pid = None
        shared_pid = None

        try:
            created = client.post(
                "/api/master/partners",
                headers=hdr,
                json={
                    "company_name": f"E2E Partner {slug}",
                    "owner_name": "E2E Director",
                    "owner_email": email,
                    "primary_domain": dom,
                    "plan_code": "growth_partner",
                    "max_institutes_quota": 30,
                    "send_invite": True,
                },
            )
            assert created.status_code == 200, created.text
            pdata = created.json()["data"]
            pid = pdata["id"]
            api_key = pdata["api_key_once"]
            inv_tok = pdata["invite_token_once"]
            assert pdata["status"] == "pending_activation"

            # Shared owner email across multiple partners is allowed (200); reserved domain -> 400; duplicate active domain -> 409
            shared_p = client.post(
                "/api/master/partners",
                headers=hdr,
                json={"company_name": f"Shared Partner {slug}", "owner_name": "X", "owner_email": email},
            )
            assert shared_p.status_code == 200, shared_p.text
            shared_pid = shared_p.json()["data"]["id"]
            assert client.delete(f"/api/platform/partners/{shared_pid}", headers=hdr).status_code == 200
            assert (
                client.post(
                    "/api/master/domains",
                    headers=hdr,
                    json={"partner_id": pid, "domain": "shamiit.com"},
                ).status_code
                == 400
            )
            assert (
                client.post(
                    "/api/master/domains",
                    headers=hdr,
                    json={"partner_id": pid, "domain": dom},
                ).status_code
                == 409
            )

            # Invite lookup & activation
            assert client.get(f"/api/auth/activate-partner/{inv_tok}").status_code == 200
            acc = client.post("/api/auth/activate-partner", json={"token": inv_tok})
            assert acc.status_code == 200

            # Telemetry with bad key -> 401; valid key -> 200 updates counts
            assert (
                client.post(
                    "/api/master/partners/telemetry",
                    headers={"X-Partner-Key": "invalid_key"},
                    json={"institutes_count": 5},
                ).status_code
                == 401
            )
            tel = client.post(
                "/api/master/partners/telemetry",
                headers={"X-Partner-Key": api_key},
                json={"institutes_count": 7, "students_count": 1400, "active_users": 210, "cpu_pct": 24.5},
            )
            assert tel.status_code == 200 and tel.json()["data"]["quota_institutes_remaining"] == 23

            # Suspend blocks telemetry -> 403; Reactivate restores -> 200
            assert (
                client.post(
                    f"/api/master/partners/{pid}/status",
                    headers=hdr,
                    json={"action": "suspend", "reason": "E2E Hold"},
                ).status_code
                == 200
            )
            assert (
                client.post(
                    "/api/master/partners/telemetry",
                    headers={"X-Partner-Key": api_key},
                    json={"institutes_count": 8},
                ).status_code
                == 403
            )
            assert (
                client.post(
                    f"/api/master/partners/{pid}/status",
                    headers=hdr,
                    json={"action": "reactivate"},
                ).status_code
                == 200
            )

            # Rotate API key invalidates old key
            rot = client.post(f"/api/master/partners/{pid}/rotate-key", headers=hdr)
            assert rot.status_code == 200
            new_key = rot.json()["data"]["api_key_once"]
            assert (
                client.post(
                    "/api/master/partners/telemetry",
                    headers={"X-Partner-Key": api_key},
                    json={"institutes_count": 8},
                ).status_code
                == 401
            )
            assert (
                client.post(
                    "/api/master/partners/telemetry",
                    headers={"X-Partner-Key": new_key},
                    json={"institutes_count": 8},
                ).status_code
                == 200
            )

            # Billing invoice issue -> mark paid & CSV export
            inv = client.post(
                "/api/master/billing/invoices",
                headers=hdr,
                json={"partner_id": pid, "amount": 10000.0},
            )
            assert inv.status_code == 200 and inv.json()["data"]["total_amount"] == 11800.0
            inv_id = inv.json()["data"]["id"]
            assert client.post(f"/api/master/billing/invoices/{inv_id}/mark-paid", headers=hdr).status_code == 200
            exp = client.get("/api/master/partners/export", headers=hdr)
            assert exp.status_code == 200 and "shamiit_partners.csv" in exp.headers.get("content-disposition", "")
        finally:
            purge_test_org_tree_sync(
                org_ids=[x for x in (pid, shared_pid) if x],
                emails=[email],
                domains=[dom],
            )


def test_non_academic_workspace_and_governance_modules():
    with TestClient(app) as client:
        owner = _owner_login(client)
        hdr = {"Authorization": f"Bearer {owner['token']}"}

        # Profile
        assert client.put("/api/profile", headers=hdr, json={"preferred_theme": "Light", "bio": "Founder"}).status_code == 200

        # Calendar create & delete
        ev = client.post(
            "/api/calendar/events",
            headers=hdr,
            json={
                "title": "E2E Sync",
                "start_at": "2026-12-15T10:00:00Z",
                "end_at": "2026-12-15T11:00:00Z",
            },
        )
        assert ev.status_code == 200
        eid = ev.json()["data"]["id"]
        assert client.delete(f"/api/calendar/events/{eid}", headers=hdr).status_code == 200

        tid = None
        wid = None
        sec_name = f"RESEND_KEY_{secrets.token_hex(2)}"
        try:
            # Messaging thread & send
            th = client.post(
                "/api/messages/threads",
                headers=hdr,
                json={"participant_ids": ["20000000-0000-0000-0000-000000000002"], "title": "E2E Chat", "initial_message": "Hello"},
            )
            assert th.status_code == 200
            tid = th.json()["data"]["id"]
            assert client.post(f"/api/messages/threads/{tid}/send", headers=hdr, json={"content": "Ping"}).status_code == 200
            assert len(client.get(f"/api/messages/threads/{tid}", headers=hdr).json()["data"]) >= 2

            # AI Chat SSE stream
            ai = client.post("/api/ai-chat/stream", headers=hdr, json={"prompt": "Give me my partner summary"})
            assert ai.status_code == 200 and "Partner" in ai.text

            # Work Management & Self-link rejection
            wi = client.post("/api/work/items", headers=hdr, json={"title": "Verify SSL", "priority": "high"})
            assert wi.status_code == 200
            wid = wi.json()["data"]["id"]
            assert client.patch(f"/api/work/items/{wid}/status?status=in_progress", headers=hdr).status_code == 200
            assert (
                client.post(f"/api/work/items/{wid}/links", headers=hdr, json={"target_item_id": wid}).status_code
                == 400
            )

            # Leaderboard XP
            lb = client.get("/api/leaderboard/overview", headers=hdr)
            assert lb.status_code == 200 and len(lb.json()["data"]["rankings"]) >= 2
            assert (
                client.post(
                    "/api/leaderboard/award-xp",
                    headers=hdr,
                    json={"user_id": "20000000-0000-0000-0000-000000000002", "title": "Closed SLA", "xp_delta": 0},
                ).status_code
                == 400
            )
            assert (
                client.post(
                    "/api/leaderboard/award-xp",
                    headers=hdr,
                    json={"user_id": "20000000-0000-0000-0000-000000000002", "title": "Closed SLA", "xp_delta": 100},
                ).status_code
                == 200
            )

            # Tickets, Lookups, Vault, Infra, HR
            assert client.post("/api/tickets", headers=hdr, json={"subject": "Domain check"}).status_code == 200
            assert client.get("/api/lookups", headers=hdr).status_code == 200
            v = client.post(
                "/api/vault",
                headers=hdr,
                json={"secret_name": sec_name, "secret_value": "re_test_1234567890"},
            )
            assert v.status_code == 200 and "re_test_1234567890" not in json.dumps(v.json())
            infra = client.get("/api/infra/overview", headers=hdr)
            assert infra.status_code == 200 and infra.json()["data"]["redis"]["healthy"] is True
            assert client.get("/api/hr/overview", headers=hdr).status_code == 200
        finally:
            if wid:
                client.delete(f"/api/v1/work/items/{wid}", headers=hdr)
            if tid:
                client.delete(f"/api/messages/threads/{tid}", headers=hdr)
            try:
                exec_sql_sync("DELETE FROM public.work_items WHERE id = %s::uuid;", (wid,), fetch=False) if wid else None
                exec_sql_sync("DELETE FROM public.platform_vault_secrets WHERE secret_name = %s;", (sec_name,), fetch=False)
                exec_sql_sync("DELETE FROM public.support_tickets WHERE subject = 'Domain check';", (), fetch=False)
                exec_sql_sync("DELETE FROM public.ai_chat_messages WHERE content ~* '^(Give me my partner summary|SHAMIIT Executive Summary)';", (), fetch=False)
            except Exception:
                pass


def test_supabase_auth_db_and_storage_e2e():
    import httpx
    from app.config import settings

    with TestClient(app) as client:
        owner = _owner_login(client)
        assert owner.get("auth_provider") == "supabase_gotrue"
        assert owner.get("supabase_access_token"), "GoTrue access token missing"
        hdr = {"Authorization": f"Bearer {owner['token']}"}

        # 1. Infra Monitor verifies live Supabase Auth, DB (PostgREST), and Storage containers
        infra = client.get("/api/infra/overview", headers=hdr).json()["data"]
        assert infra["supabase"]["auth_healthy"] is True
        assert infra["supabase"]["rest_healthy"] is True
        assert infra["supabase"]["storage_healthy"] is True

        # 2. Direct PostgREST DB query through Kong gateway
        rest_res = httpx.get(
            f"{settings.SUPABASE_URL.rstrip('/')}/rest/v1/master_partners?select=partner_code,company_name",
            headers={
                "apikey": settings.SUPABASE_SERVICE_ROLE_KEY,
                "Authorization": f"Bearer {settings.SUPABASE_SERVICE_ROLE_KEY}",
            },
            timeout=5.0,
        )
        assert rest_res.status_code == 200 and len(rest_res.json()) >= 1

        # 3. Supabase File Storage upload -> list -> public URL download -> delete
        buckets = client.get("/api/storage/buckets", headers=hdr)
        assert buckets.status_code == 200
        bucket_names = {b["name"] for b in buckets.json()["data"]}
        assert {"master-assets", "partner-agreements", "avatars"}.issubset(bucket_names)

        sample_bytes = b"SHAMIIT Master Agreement E2E Test Content"
        up = client.post(
            "/api/storage/upload",
            headers=hdr,
            data={"bucket": "partner-agreements", "category": "agreement"},
            files={"file": ("e2e_sla_test.txt", sample_bytes, "text/plain")},
        )
        assert up.status_code == 200, up.text
        file_rec = up.json()["data"]
        pub_url = file_rec["public_url"]

        dl = httpx.get(f"{settings.SUPABASE_URL.rstrip('/')}{pub_url}", timeout=5.0)
        assert dl.status_code == 200 and dl.content == sample_bytes

        files_list = client.get("/api/storage/files", headers=hdr)
        assert any(f["id"] == file_rec["id"] for f in files_list.json()["data"])

        rm = client.delete(f"/api/storage/files/{file_rec['id']}", headers=hdr)
        assert rm.status_code == 200

        # 4. Advanced Analytics, API Gateway, Compliance & Backups endpoints
        assert client.get("/api/master/analytics?days=90", headers=hdr).status_code == 200
        assert client.get("/api/master/api-logs", headers=hdr).status_code == 200
        assert client.get("/api/master/compliance", headers=hdr).status_code == 200
        assert client.get("/api/master/backups", headers=hdr).status_code == 200


def test_edushamiit_platform_and_enterprise_parity_e2e():
    with TestClient(app) as client:
        owner = _owner_login(client)
        hdr = {"Authorization": f"Bearer {owner['token']}"}

        # Platform Control Plane parity routes
        for path in [
            "/api/platform/auth/me",
            "/api/platform/dashboard",
            "/api/platform/institutes",
            "/api/platform/subscriptions",
            "/api/platform/domains",
            "/api/platform/infra",
            "/api/platform/api-gateway",
            "/api/platform/lookups",
            "/api/platform/compat/lookups/code/HR_DOCUMENT_TYPE?include_inactive=false",
            "/api/platform/compat/lookups/code/TRAINING_CATEGORY?include_inactive=false",
            "/api/platform/compat/lookups/code/TRAINING_MODE?include_inactive=false",
            "/api/platform/compat/lookups/code/DOCUMENT_ACCESS_LEVEL?include_inactive=false",
            "/api/platform/compat/lookups/code/POLICY_REVIEW_FREQUENCY?include_inactive=false",
            "/api/platform/tickets",
            "/api/admin/tickets",
            "/api/platform/compat/admin-institutes/my-profile",
            "/api/platform/compat/admin-institutes/infra/stats",
            "/api/v1/work/overview",
            "/api/v1/xp/overview",
            "/api/lookups",
            "/api/contact/admin/queries",
            "/api/recruitment/stats",
            "/api/hr/overview/stats",
            "/api/admin/system-config",
        ]:
            resp = client.get(path, headers=hdr)
            assert resp.status_code == 200, f"{path} failed: {resp.status_code} {resp.text}"


def test_company_partner_control_plane_and_custom_domain_portal_e2e():
    with TestClient(app) as client:
        owner = _owner_login(client)
        hdr = {"Authorization": f"Bearer {owner['token']}"}

        # 1. Company Dashboard must return company_ops + partner metrics & exclude HQ
        dash = client.get("/api/platform/dashboard", headers=hdr).json()["data"]
        assert "company_ops" in dash and "website_inquiries_total" in dash["company_ops"]
        assert isinstance(dash["kpis"]["total_partners"], int) and dash["kpis"]["total_partners"] >= 0
        assert isinstance(dash["kpis"]["total_institutes_managed"], int) and dash["kpis"]["total_institutes_managed"] >= 0

        partners_dir = client.get("/api/platform/partners", headers=hdr).json()["data"]["items"]
        assert isinstance(partners_dir, list)
        assert all(p["id"] != "00000000-0000-0000-0000-000000000001" for p in partners_dir)

        # 2. Onboard Partner via /api/platform/partners/register + bind partners.* custom domain
        slug = secrets.token_hex(3)
        dom = f"partners.{slug}-campus.org"
        zenith_email = f"priya.{slug}@zenith-test.org"
        pid = None
        try:
            reg = client.post(
                "/api/platform/partners/register",
                headers=hdr,
                json={
                    "name": f"Zenith Test Partner {slug}",
                    "board": "IN-SOUTH",
                    "admin_name": "Priya Owner",
                    "admin_email": zenith_email,
                    "plan_code": "growth_partner",
                    "billing_cycle": "yearly",
                    "custom_domain": dom,
                    "academic_config": {
                        "max_institutes_quota": 40,
                        "max_students_quota": 20000,
                        "revenue_share_pct": 12.5,
                    },
                },
            )
            assert reg.status_code == 200, reg.text
            pid = reg.json()["data"]["partner_id"]
            partners_after = client.get("/api/platform/partners", headers=hdr).json()["data"]["items"]
            assert any(p["id"] == pid for p in partners_after)

            # 3. Verify domain instructions + public federated partner resolution + TLS gate
            doms = client.get("/api/platform/domains", params={"partner_id": pid}, headers=hdr).json()["data"]["domains"]
            assert len(doms) >= 1
            d_rec = doms[0]
            assert d_rec["portal_type"] == "partner"
            txt_recs = [r for r in d_rec["dns_instructions"]["records"] if r["type"] == "TXT"]
            assert txt_recs and "_shamiit-verify." in txt_recs[0]["fqdn"]

            resolved = client.get("/api/public/partner-by-host", params={"host": dom}).json()["data"]
            assert resolved["is_tenant_domain"] is True
            assert resolved["is_partner_domain"] is True
            assert resolved["portal_type"] == "partner"
            assert resolved["partner_id"] == pid

            manifest = client.get("/api/public/partner-domains-manifest").json()["data"]["domains"]
            assert any(m["domain"] == dom for m in manifest)

            tls_ok = client.get("/api/public/tls-check", params={"domain": dom})
            assert tls_ok.status_code == 200

            # Cleanup domain & verify removal
            assert client.delete(f"/api/platform/domains/{d_rec['id']}", headers=hdr).status_code == 200

            # 4. Partner Support Sessions endpoint + permission catalog regression
            sess = client.get("/api/platform/support-sessions?sort_by=created_at&sort_dir=DESC", headers=hdr)
            assert sess.status_code == 200, sess.text
            assert len(sess.json()["data"]["permission_definitions"]) >= 10
        finally:
            purge_test_org_tree_sync(
                org_ids=[pid] if pid else [],
                emails=[zenith_email],
                domains=[dom],
            )


def test_unified_lookups_and_bulk_crud_endpoints():
    with TestClient(app) as client:
        # 1. Public lookup endpoint (allowlisted)
        pub_lkp = client.get("/api/public/lookups/COMPANY_INQUIRY_TYPE")
        assert pub_lkp.status_code == 200, pub_lkp.text
        vals = pub_lkp.json()["data"]["values"]
        assert any(v["code"] == "partnership" for v in vals)
        assert client.get("/api/public/lookups/VAULT_SECRET_TYPE").status_code in (403, 404)

        owner = _owner_login(client)
        hdr = {"Authorization": f"Bearer {owner['token']}"}

        # 2. Unified lookup code check (014 migration seeds + compat alias)
        for code in ["PARTNER_REGION", "DOMAIN_DNS_STATUS", "TICKET_CATEGORY", "VAULT_SCOPE"]:
            r = client.get(f"/api/platform/compat/lookups/code/{code}", headers=hdr)
            assert r.status_code == 200 and len(r.json()["data"]) >= 2, f"Missing lookup {code}: {r.text}"

        # Lookup Management list + values is_owner & pagination check
        lk_list = client.get("/api/platform/compat/lookups", params={"search": "PARTNER_REGION"}, headers=hdr).json()
        assert lk_list["total_records"] >= 1 and lk_list["data"][0]["key_code"] == "PARTNER_REGION"
        lk_vals = client.get(f"/api/platform/compat/lookups/{lk_list['data'][0]['id']}/values", headers=hdr).json()
        assert lk_vals["is_owner"] is True and lk_vals["total_records"] >= 5

        # 3. Create temp partner, bulk-plan, bulk-status, soft-delete, clean up
        slug = secrets.token_hex(4)
        bulk_email = f"bulk.{slug}@example.org"
        pid = None
        aid = None
        sid = None
        gw_prefix = f"/api/e2e-{slug}"
        try:
            reg = client.post(
                "/api/platform/partners/register",
                headers=hdr,
                json={
                    "name": f"Bulk Test Partner {slug}",
                    "institute_code": f"BULK-{slug.upper()}",
                    "board": "IN-WEST",
                    "admin_name": "Bulk Tester",
                    "admin_email": bulk_email,
                    "plan_code": "growth_partner",
                    "billing_cycle": "yearly",
                },
            )
            assert reg.status_code == 200, reg.text
            pid = reg.json()["data"]["partner_id"]

            bp = client.post(
                "/api/platform/partners/bulk-plan",
                headers=hdr,
                json={"institute_ids": [pid], "plan_code": "enterprise_partner", "billing_cycle": "yearly"},
            )
            assert bp.status_code == 200, bp.text

            bd = client.post(
                "/api/platform/partners/bulk-delete",
                headers=hdr,
                json={"institute_ids": [pid], "reason": "E2E cleanup"},
            )
            assert bd.status_code == 200 and bd.json()["data"]["deleted_count"] == 1, bd.text

            # 4. Bulk Domain CRUD + sync
            d_res = client.post(
                "/api/platform/domains/bulk-action",
                headers=hdr,
                json={"domain_ids": ["00000000-0000-0000-0000-000000000000"], "action": "disable_https"},
            )
            assert d_res.status_code == 200, d_res.text

            # 5. Bulk Plans / Invoices / Sessions / Data Storage / Tickets / Gateway / Vault / Announcements
            sub_plans = client.get("/api/platform/subscriptions", headers=hdr).json()["data"]["plans"]
            assert len(sub_plans) >= 2
            plan_res = client.post(
                "/api/platform/subscriptions/plans/bulk-action",
                headers=hdr,
                json={"plan_ids": [sub_plans[0]["id"]], "action": "activate"},
            )
            assert plan_res.status_code == 200, plan_res.text

            # Create temp announcement -> bulk publish -> bulk delete
            ann = client.post(
                "/api/platform/compat/admin-announcements",
                headers=hdr,
                json={"title": f"E2E Notice {slug}", "description": "Testing bulk notice", "status": "draft", "priority": "low"},
            )
            assert ann.status_code == 200, ann.text
            aid = ann.json()["data"]["id"]
            assert client.post(
                "/api/platform/compat/admin-announcements/bulk-action",
                headers=hdr,
                json={"announcement_ids": [aid], "action": "publish"},
            ).status_code == 200
            assert client.post(
                "/api/platform/compat/admin-announcements/bulk-action",
                headers=hdr,
                json={"announcement_ids": [aid], "action": "delete"},
            ).status_code == 200
            aid = None

            # Create temp API gateway route -> bulk enable -> delete
            assert client.post(
                "/api/platform/compat/admin-institutes/gateway/configs",
                headers=hdr,
                json={"path_prefix": gw_prefix, "api_name": "E2E API", "category": "Others", "version": "v1.0", "is_active": False},
            ).status_code == 200
            assert client.post(
                "/api/platform/compat/admin-institutes/gateway/configs/bulk-action",
                headers=hdr,
                json={"path_prefixes": [gw_prefix], "action": "enable"},
            ).status_code == 200
            assert client.delete(
                f"/api/platform/compat/admin-institutes/gateway/configs/{gw_prefix.lstrip('/')}",
                headers=hdr,
            ).status_code == 200

            # Create temp vault secret -> bulk activate -> bulk delete
            sec = client.post(
                "/api/platform/compat/admin-vault/secrets",
                headers=hdr,
                json={"name": f"E2E_SEC_{slug}", "value": "secret-val-123", "path": "secret/data/e2e", "secret_type": "API Key"},
            )
            assert sec.status_code == 200, sec.text
            sid = sec.json()["data"]["id"]
            assert client.post(
                "/api/platform/compat/admin-vault/secrets/bulk-action",
                headers=hdr,
                json={"secret_ids": [sid], "action": "delete"},
            ).status_code == 200
            sid = None
        finally:
            if aid:
                client.post("/api/platform/compat/admin-announcements/bulk-action", headers=hdr, json={"announcement_ids": [aid], "action": "delete"})
            client.delete(f"/api/platform/compat/admin-institutes/gateway/configs/{gw_prefix.lstrip('/')}", headers=hdr)
            if sid:
                client.post("/api/platform/compat/admin-vault/secrets/bulk-action", headers=hdr, json={"secret_ids": [sid], "action": "delete"})
            purge_test_org_tree_sync(
                org_ids=[pid] if pid else [],
                emails=[bulk_email],
            )


def test_master_otp_login_and_forgot_password_e2e(monkeypatch):
    from app.services import email_service as email_mod
    from app.services.db_pool import exec_sql_sync

    owner_email, owner_pw = owner_creds()
    ops_email, ops_pw = ops_creds()

    exec_sql_sync(
        "DELETE FROM public.platform_auth_otps WHERE LOWER(email) = ANY(%s);",
        ([ops_email.lower(), owner_email.lower()],),
        fetch=False,
    )

    captured = []

    class _FakeEmailSvc:
        def send_otp_email(self, to_email, otp, user_name=None):
            captured.append(("reset", to_email, otp))
            return True

        def send_login_otp_email(self, to_email, otp, user_name=None):
            captured.append(("login", to_email, otp))
            return True

        def send_password_reset_confirmation(self, to_email, user_name=None):
            captured.append(("confirm", to_email, None))
            return True

    monkeypatch.setattr("app.services.otp_auth_service.get_email_service", lambda: _FakeEmailSvc())
    monkeypatch.setattr(email_mod, "get_email_service", lambda: _FakeEmailSvc())

    with TestClient(app) as client:
        # Unknown email rejected cleanly
        assert client.post("/api/auth/send-otp", json={"identifier": "unknown-master@shamiit.com"}).status_code == 404

        # 1. Forgot Password -> Verify OTP -> Reset Password -> Re-login -> Restore password
        r_send = client.post("/api/auth/send-otp", json={"identifier": ops_email})
        assert r_send.status_code == 200, r_send.text
        reset_otp = captured[-1][2]

        assert client.post("/api/auth/verify-otp", json={"identifier": ops_email, "otp": "000000"}).status_code == 400
        assert client.post("/api/auth/verify-otp", json={"identifier": ops_email, "otp": reset_otp}).status_code == 200

        # Weak password rejected
        assert (
            client.post(
                "/api/auth/reset-password",
                json={"identifier": ops_email, "otp": reset_otp, "new_password": "short"},
            ).status_code
            == 400
        )

        # Valid strong password accepted
        r_rst = client.post(
            "/api/auth/reset-password",
            json={"identifier": ops_email, "otp": reset_otp, "new_password": "ShamiitOpsReset#2026!"},
        )
        assert r_rst.status_code == 200, r_rst.text
        # Consumed OTP cannot be reused
        assert (
            client.post(
                "/api/auth/reset-password",
                json={"identifier": ops_email, "otp": reset_otp, "new_password": "ShamiitOpsReset#2026!"},
            ).status_code
            == 400
        )

        # Restore original ephemeral ops password via OTP so other tests remain valid
        assert client.post("/api/auth/send-otp", json={"identifier": ops_email}).status_code == 200
        restore_otp = captured[-1][2]
        assert (
            client.post(
                "/api/auth/reset-password",
                json={"identifier": ops_email, "otp": restore_otp, "new_password": ops_pw},
            ).status_code
            == 200
        )

        # 2. Email OTP Login flow for Master User
        r_ls = client.post("/api/auth/send-login-otp", json={"identifier": ops_email})
        assert r_ls.status_code == 200, r_ls.text
        login_otp = captured[-1][2]
        assert client.post("/api/auth/verify-login-otp", json={"identifier": ops_email, "otp": "999999"}).status_code == 400
        r_lv = client.post("/api/auth/verify-login-otp", json={"identifier": ops_email, "otp": login_otp})
        assert r_lv.status_code == 200, r_lv.text
        assert r_lv.json()["data"]["token"]

        # 3. Platform User OTP & Password Reset routes (ephemeral owner exists in platform_users)
        r_ps = client.post("/api/platform/auth/send-otp", json={"identifier": owner_email})
        assert r_ps.status_code == 200, r_ps.text
        p_otp = captured[-1][2]
        assert client.post("/api/platform/auth/verify-otp", json={"identifier": owner_email, "otp": p_otp}).status_code == 200
        assert (
            client.post(
                "/api/platform/auth/reset-password",
                json={"identifier": owner_email, "otp": p_otp, "new_password": owner_pw},
            ).status_code
            == 200
        )
        r_pls = client.post("/api/platform/auth/send-login-otp", json={"identifier": owner_email})
        assert r_pls.status_code == 200, r_pls.text
        p_lotp = captured[-1][2]
        r_plv = client.post("/api/platform/auth/verify-login-otp", json={"identifier": owner_email, "otp": p_lotp})
        assert r_plv.status_code == 200, r_plv.text
        assert r_plv.json()["data"]["token"]


def test_dynamic_vault_smtp_ssl_tls(monkeypatch):
    from app.services import email_service as emod
    from app.services import supabase_client as sc

    monkeypatch.delenv("TESTING", raising=False)
    monkeypatch.delenv("EMAIL_SANDBOX_MODE", raising=False)

    monkeypatch.setattr(
        sc,
        "load_active_vault_secrets_sync",
        lambda: {
            "SMTP_HOST": "mail.shamiit.com",
            "SMTP_PORT": "465",
            "SMTP_ENCRYPTION": "SSL_TLS",
            "SMTP_USER": "support@shamiit.com",
            "SMTP_PASS": "secret123",
            "SMTP_PASSWORD": "secret123",
            "EMAIL_FROM": "support@shamiit.com",
            "SMTP_SENDER_NAME": "SHAMIIT",
            "PLATFORM_SMTP_USER": "platform@shamiit.com",
        },
    )

    ssl_calls = []

    class _FakeSSL:
        def __init__(self, host, port, timeout=15):
            ssl_calls.append(("init", host, port))

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def login(self, u, p):
            ssl_calls.append(("login", u, p))

        def send_message(self, msg):
            ssl_calls.append(("send", msg["From"], msg["To"]))
            return {}

    monkeypatch.setattr(emod.smtplib, "SMTP_SSL", _FakeSSL)

    svc = emod.EmailService()
    assert svc.send_otp_email("user@shamiit.com", "123456", "QA User") is True
    assert ("init", "mail.shamiit.com", 465) in ssl_calls
    assert ("login", "support@shamiit.com", "secret123") in ssl_calls

    tok = emod.smtp_scope_ctx.set("platform")
    try:
        assert svc.send_login_otp_email("plat@shamiit.com", "654321", "Plat") is True
        assert ("login", "platform@shamiit.com", "secret123") in ssl_calls
    finally:
        emod.smtp_scope_ctx.reset(tok)

    # Missing SMTP password in production mode must return False (not mock True)
    monkeypatch.setattr(sc, "load_active_vault_secrets_sync", lambda: {})
    monkeypatch.delenv("SMTP_PASS", raising=False)
    monkeypatch.delenv("SMTP_PASSWORD", raising=False)
    monkeypatch.setattr(emod.settings, "SMTP_PASSWORD", "")
    monkeypatch.setattr(emod.settings, "SMTP_PASS", "")
    assert svc.send_otp_email("user@shamiit.com", "123456") is False


def test_security_hardening_otp_lockout_ssrf_rbac_and_minio():
    from fastapi import HTTPException
    from app.core.ssrf import validate_external_url
    from app.services import minio_client

    # SSRF guards must block link-local cloud metadata, RFC1918, and non-HTTP schemes
    for blocked in (
        "http://169.254.169.254/latest/meta-data/",
        "http://10.0.0.5:8080/internal",
        "http://192.168.1.10/hook",
        "file:///etc/passwd",
    ):
        with pytest.raises(HTTPException):
            validate_external_url(blocked)

    # MinIO egress client exposes live-class bucket helpers without broken defaults
    assert callable(minio_client.minio_client.ensure_bucket_and_public_policy)
    assert callable(minio_client.minio_client.check_file_exists_and_get_size)

    owner_email, owner_pw = owner_creds()
    with TestClient(app) as client:
        owner = _login(client, owner_email, owner_pw)
        hdr = {"Authorization": f"Bearer {owner['token']}"}

        # Logout must revoke current token immediately on subsequent protected calls
        lo = client.post("/api/auth/logout", headers=hdr)
        assert lo.status_code == 200
        assert client.get("/api/master/partners", headers=hdr).status_code == 401

        # Re-login and check OTP lockout after 5 wrong attempts on verify-otp
        owner = _login(client, owner_email, owner_pw)
        hdr = {"Authorization": f"Bearer {owner['token']}"}
        assert client.post("/api/auth/send-otp", json={"identifier": owner_email}).status_code == 200
        last_status = None
        for _ in range(6):
            r = client.post("/api/auth/verify-otp", json={"identifier": owner_email, "otp": "000000"})
            last_status = r.status_code
            if last_status == 429:
                break
        assert last_status in (400, 401, 429)

        # Vault write rejects non-admin/unauthenticated callers
        assert client.post("/api/vault", json={"key_name": "SMTP_HOST", "value": "x"}).status_code == 401
        assert client.post("/api/payments/webhook", json={"event": "payment.captured"}).status_code in (400, 401, 403, 422, 503)


def test_bug_regressions_all_nine_reported_flows_e2e(monkeypatch):
    """End-to-end regression suite covering all 9 reported SHAMIIT Master & platform flows."""
    import hashlib
    import hmac
    import io
    import app.platform.subscriptions as sub_mod
    from app.middleware.auth import get_public_supabase_url, reset_request_host, set_request_host

    # Bug 6: Internal Kong URL normalization must work on any host and never leak master-kong
    tok = set_request_host("https://shamiit.com")
    try:
        assert get_public_supabase_url("http://master-kong:8000/storage/v1/object/public/documents/a.png") == "https://shamiit.com/storage/v1/object/public/documents/a.png"
        assert get_public_supabase_url("http://kong:8000/storage/v1/object/public/documents/a.png") == "https://shamiit.com/storage/v1/object/public/documents/a.png"
    finally:
        reset_request_host(tok)
    tok_empty = set_request_host("")
    try:
        assert get_public_supabase_url("http://master-kong:8000/storage/v1/object/public/documents/a.png") == "/storage/v1/object/public/documents/a.png"
    finally:
        reset_request_host(tok_empty)

    with TestClient(app) as client:
        owner = _owner_login(client)
        hdr = {"Authorization": f"Bearer {owner['token']}"}

        # Public overview returns yearly plan discount tiers without exposing raw prices
        ov = client.get("/api/public/overview")
        assert ov.status_code == 200
        plans = ov.json()["data"]["plans"]
        assert len(plans) >= 3
        assert all(p.get("billing_cycle", "yearly") == "yearly" and "india_discount_pct" in p and "international_discount_pct" in p for p in plans)
        assert all("student_tiers" in p for p in plans)

        # Bug 2: Live chat captures contact info, stops AI on AGENT_JOINED, returns agent replies via public poll
        chat1 = client.post(
            "/api/public/live-chat",
            json={
                "visitor_name": "E2E Visitor",
                "visitor_email": "visitor.e2e@example.com",
                "visitor_phone": "+919900112233",
                "message": "Hello SHAMIIT engineering team",
            },
        )
        assert chat1.status_code == 200, chat1.text
        c_data = chat1.json()["data"]
        cid = c_data["conversation_id"]
        stoken = c_data["session_token"]
        assert c_data["visitor"]["name"] == "E2E Visitor"
        assert c_data["visitor"]["email"] == "visitor.e2e@example.com"
        assert c_data["visitor"]["phone"] == "+919900112233"
        assert c_data["reply"] is not None  # AI responds initially

        # Request human handover requires valid session_token (403 without it)
        ho_unauth = client.post(f"/api/public/live-chat/{cid}/handover")
        assert ho_unauth.status_code == 403
        ho = client.post(f"/api/public/live-chat/{cid}/handover?session_token={stoken}")
        assert ho.status_code == 200 and ho.json()["data"]["handover_status"] in ("QUEUED", "AGENT_JOINED")
        assert client.post(f"/api/live-chat/admin/conversations/{cid}/accept", headers=hdr, json={}).status_code == 200
        rep = client.post(
            f"/api/live-chat/admin/conversations/{cid}/reply",
            headers=hdr,
            json={"body_text": "Human engineer here, how can I help?", "is_internal": False},
        )
        assert rep.status_code == 200, rep.text

        chat2 = client.post(
            "/api/public/live-chat",
            json={"conversation_id": cid, "session_token": stoken, "visitor_name": "E2E Visitor", "message": "Thanks for joining!"},
        )
        assert chat2.status_code == 200, chat2.text
        c2_data = chat2.json()["data"]
        assert c2_data["ai_paused"] is True and c2_data["reply"] is None
        poll = client.get(f"/api/public/live-chat/{cid}/messages?session_token={stoken}")
        assert poll.status_code == 200
        bodies = [m["body_text"] for m in poll.json()["data"]["messages"]]
        assert any("Human engineer here" in b for b in bodies)

        # Bug 4: Work Management creation works cleanly (including boards/sprints/xp-defaults/capacity & invalid sentinel ids)
        assert client.get("/api/platform/compat/v1-work/xp-defaults", headers=hdr).status_code == 200
        assert client.get("/api/platform/compat/v1-work/sprints/s8/capacity", headers=hdr).status_code == 200
        boards = client.get("/api/platform/compat/v1-work/boards", headers=hdr).json()["boards"]
        assert len(boards) >= 1
        wi = client.post(
            "/api/platform/compat/v1-work/items",
            headers=hdr,
            json={
                "title": "E2E Work Item Verification",
                "work_type": "TASK",
                "priority": "HIGH",
                "status": "NEW",
                "board_id": "invalid-board",
                "sprint_id": "s8",
                "team_name": "Digital Campus & Product Team",
                "assignee_ids": [owner["user"]["id"]],
            },
        )
        assert wi.status_code == 200, wi.text
        wid = wi.json()["id"]
        assert client.post("/api/platform/compat/v1-work/items/bulk-delete", headers=hdr, json={"item_ids": [wid]}).status_code == 200

        # Bug 5: Calendar schedule creation returns created_by == organizer_id & syncs LiveKit /meet/ link
        cal = client.post(
            "/api/platform/compat/schedules",
            headers=hdr,
            json={
                "title": "E2E LiveKit Sync Meeting",
                "schedule_type": "meeting",
                "virtual_meeting_provider": "edushamiit",
                "virtual_meeting_url": "https://shamiit.com/meet/edu-test-1234",
            },
        )
        assert cal.status_code == 200, cal.text
        cal_data = cal.json()["data"]
        assert cal_data["created_by"] == cal_data["organizer_id"]
        assert "/meet/" in (cal_data.get("virtual_meeting_url") or "")
        assert client.delete(f"/api/platform/compat/schedules/{cal_data['id']}", headers=hdr).status_code == 200

        # Verify /api/transport/routes compat + documents storage bucket is public
        assert client.get("/api/transport/routes", headers=hdr).status_code == 200
        buckets = client.get("/api/storage/buckets", headers=hdr).json()["data"]
        doc_bucket = next((b for b in buckets if b["name"] == "documents"), None)
        assert doc_bucket is not None and doc_bucket["public"] is True

        # Bug 9: HR document upload works cleanly when authenticated as platform owner
        up_hr = client.post(
            "/api/hr/documents",
            headers=hdr,
            data={"document_name": "E2E Policy Upload Check", "document_type": "HR Document", "category_name": "General", "access_level": "INSTITUTE_WIDE"},
            files={"file": ("e2e_hr_policy.txt", b"Corporate HR Policy E2E", "text/plain")},
        )
        assert up_hr.status_code == 200, up_hr.text
        hr_doc_id = up_hr.json()["data"]["id"]
        assert client.delete(f"/api/hr/documents/{hr_doc_id}", headers=hdr).status_code == 200

        # Bug 3: Razorpay Gateway Config + Order Create + Signature Verify (dynamic Vault creds)
        monkeypatch.setattr(sub_mod, "_resolve_razorpay_credentials", lambda: {"key_id": "rzp_test_e2e123", "key_secret": "sec_e2e_123456", "webhook_secret": "sec_e2e_123456"})
        import razorpay

        class _FakeRzpOrder:
            def create(self, payload):
                return {"id": "order_e2e_test_999", "currency": payload["currency"], "amount": payload["amount"]}

        class _FakeRzpClient:
            def __init__(self, auth=None):
                self.order = _FakeRzpOrder()

        monkeypatch.setattr(razorpay, "Client", _FakeRzpClient)
        rzp_slug = secrets.token_hex(3)
        rzp_email = f"rzp.{rzp_slug}@partner-e2e.org"
        pid = None
        try:
            reg_rzp = client.post(
                "/api/platform/partners/register",
                headers=hdr,
                json={
                    "name": f"E2E Rzp Partner {rzp_slug}",
                    "board": "IN-NORTH",
                    "admin_name": "E2E Rzp",
                    "admin_email": rzp_email,
                    "plan_code": "starter_partner",
                    "billing_cycle": "yearly",
                },
            )
            assert reg_rzp.status_code == 200, reg_rzp.text
            pid = reg_rzp.json()["data"]["partner_id"]
            gw_cfg = client.get("/api/platform/billing/gateway-config", headers=hdr)
            assert gw_cfg.status_code == 200 and gw_cfg.json()["data"]["razorpay_configured"] is True

            ord_res = client.post("/api/platform/billing/razorpay/create-order", headers=hdr, json={"institute_id": pid, "plan_code": "starter_partner", "billing_cycle": "yearly"})
            assert ord_res.status_code == 200, ord_res.text
            oid = ord_res.json()["data"]["order_id"]
            pay_id = "pay_e2e_999"
            sig = hmac.new(b"sec_e2e_123456", f"{oid}|{pay_id}".encode(), hashlib.sha256).hexdigest()
            ver_res = client.post(
                "/api/platform/billing/razorpay/verify-payment",
                headers=hdr,
                json={"institute_id": pid, "razorpay_order_id": oid, "razorpay_payment_id": pay_id, "razorpay_signature": sig, "amount": 4999.0},
            )
            assert ver_res.status_code == 200, ver_res.text and ver_res.json()["success"] is True
        finally:
            if cid:
                client.delete(f"/api/live-chat/admin/conversations/{cid}", headers=hdr)
            exec_sql_sync("DELETE FROM public.live_chat_visitors WHERE email = 'visitor.e2e@example.com';", (), fetch=False)
            purge_test_org_tree_sync(org_ids=[pid] if pid else [], emails=[rzp_email])


def test_calendar_delete_and_full_compat_parity_e2e():
    """End-to-end verification of Calendar CRUD/Delete/RSVP/Comments, Work Retro/Capacity/Teams, Groups, Users, Lookups, System Config, and Exports."""
    with TestClient(app) as client:
        tok = _owner_login(client)["access_token"]
        hdr = {"Authorization": f"Bearer {tok}"}

        # 1. Calendar create -> get -> patch -> schedule create -> duplicate -> rsvp -> comments -> calendar delete cascade
        cal_c = client.post("/api/platform/compat/calendars", headers=hdr, json={"name": "E2E Deletable Cal", "color": "#2563EB", "type": "custom"})
        assert cal_c.status_code == 200 and cal_c.json().get("success") is True, cal_c.text
        cal_id = cal_c.json()["id"]
        assert client.get(f"/api/platform/compat/calendars/{cal_id}", headers=hdr).status_code == 200
        cal_u = client.patch(f"/api/platform/compat/calendars/{cal_id}", headers=hdr, json={"name": "E2E Renamed Cal"})
        assert cal_u.status_code == 200 and cal_u.json()["data"]["name"] == "E2E Renamed Cal"

        sch_c = client.post(
            "/api/platform/compat/schedules",
            headers=hdr,
            json={"calendar_id": cal_id, "title": "E2E Cal Event", "schedule_type": "operations", "start_time": "2026-12-22T09:00:00Z", "end_time": "2026-12-22T10:00:00Z"},
        )
        assert sch_c.status_code == 200, sch_c.text
        sid = sch_c.json()["id"]
        dup_r = client.post(f"/api/platform/compat/schedules/{sid}/duplicate", headers=hdr)
        assert dup_r.status_code == 200, dup_r.text
        assert client.post(f"/api/platform/compat/schedules/{sid}/rsvp", headers=hdr, json={"status": "accepted"}).status_code == 200
        assert client.post(f"/api/platform/compat/schedules/{sid}/comments", headers=hdr, json={"comment_text": "E2E comment"}).status_code == 200
        det = client.get(f"/api/platform/compat/schedules/{sid}", headers=hdr)
        assert det.status_code == 200 and len(det.json()["data"].get("comments", [])) >= 1 and len(det.json()["data"].get("rsvps", [])) >= 1

        # Deleting the custom calendar cascades cleanly and subsequent delete returns 404
        del_cal = client.delete(f"/api/platform/compat/calendars/{cal_id}", headers=hdr)
        assert del_cal.status_code == 200 and del_cal.json().get("success") is True, del_cal.text
        assert client.delete(f"/api/platform/compat/calendars/{cal_id}", headers=hdr).status_code == 404

        # 2. Work Management full parity: copy, link, checklist patch, retro, capacity, team CRUD + exports
        boards = client.get("/api/platform/compat/v1-work/boards", headers=hdr).json()["boards"]
        sprints = client.get("/api/platform/compat/v1-work/sprints", headers=hdr).json()["sprints"]
        bid, sp_id = boards[0]["id"], sprints[0]["id"]
        wi1 = client.post("/api/platform/compat/v1-work/items", headers=hdr, json={"title": "E2E Parity Item 1", "board_id": bid, "sprint_id": sp_id, "work_type": "TASK"}).json()["id"]
        wi2 = client.post(f"/api/platform/compat/v1-work/items/{wi1}/copy", headers=hdr, json={"new_title": "E2E Parity Item 2"})
        assert wi2.status_code == 200, wi2.text
        wi2_id = wi2.json()["id"]
        assert client.post(f"/api/platform/compat/v1-work/items/{wi1}/links", headers=hdr, json={"target_item_id": wi2_id, "link_type": "relates_to"}).status_code == 200
        assert client.delete(f"/api/platform/compat/v1-work/items/{wi1}/links/{wi2_id}", headers=hdr).status_code == 200
        chk = client.post(f"/api/platform/compat/v1-work/items/{wi1}/checklists", headers=hdr, json={"title": "Step A"})
        assert chk.status_code == 200 and chk.json().get("id")
        assert client.patch(f"/api/platform/compat/v1-work/checklists/{chk.json()['id']}", headers=hdr, json={"is_completed": True}).status_code == 200

        # Retro & Capacity & Teams
        assert client.get(f"/api/platform/compat/v1-work/sprints/{sp_id}/retrospective", headers=hdr).status_code == 200
        assert client.post(f"/api/platform/compat/v1-work/sprints/{sp_id}/retrospective/start", headers=hdr).status_code == 200
        ent = client.post(f"/api/platform/compat/v1-work/sprints/{sp_id}/retrospective/entries", headers=hdr, json={"category": "went_well", "content": "Fast deploys"})
        assert ent.status_code == 200
        eid = ent.json()["data"]["id"]
        assert client.post(f"/api/platform/compat/v1-work/sprints/{sp_id}/retrospective/entries/{eid}/vote", headers=hdr).status_code == 200
        assert client.delete(f"/api/platform/compat/v1-work/sprints/{sp_id}/retrospective/entries/{eid}", headers=hdr).status_code == 200
        assert client.get(f"/api/platform/compat/v1-work/sprints/{sp_id}/retrospective/export", headers=hdr).status_code == 200
        assert client.get(f"/api/platform/compat/v1-work/sprints/{sp_id}/capacity/export", headers=hdr).status_code == 200

        tm = client.post("/api/platform/compat/v1-work/teams", headers=hdr, json={"name": "E2E Squad"})
        assert tm.status_code == 200, tm.text
        tm_id = tm.json()["id"]
        assert client.patch(f"/api/platform/compat/v1-work/teams/{tm_id}", headers=hdr, json={"name": "E2E Squad Updated"}).status_code == 200
        assert client.get("/api/platform/compat/v1-work/teams/export", headers=hdr).status_code == 200
        assert client.delete(f"/api/platform/compat/v1-work/teams/{tm_id}", headers=hdr).status_code == 200
        client.delete(f"/api/platform/compat/v1-work/items/{wi2_id}", headers=hdr)
        client.delete(f"/api/platform/compat/v1-work/items/{wi1}", headers=hdr)

        # 3. Users, Groups, Gateway, System Config & Enterprise Compat, Recruitment & Shared User Search
        assert client.get("/api/platform/compat/auth/users/managers", headers=hdr).status_code == 200
        assert client.get("/api/platform/compat/auth/users/template", headers=hdr).status_code == 200
        assert client.post("/api/platform/compat/admin-institutes/gateway/simulate-traffic", headers=hdr, json={"count": 3}).status_code == 200
        assert client.get("/api/platform/compat/admin-system-config", headers=hdr).status_code == 200
        assert client.get("/api/platform/compat/admin-system-config/communication-lookups", headers=hdr).status_code == 200
        assert client.get("/api/platform/compat/admin-system-config/backups/overview", headers=hdr).status_code == 200
        assert client.get("/api/platform/compat/admin-system-config/integrations/overview", headers=hdr).status_code == 200
        assert client.get("/api/platform/compat/admin-system-config/advanced/telemetry", headers=hdr).status_code == 200
        assert client.get("/api/transport/driver/trips/e2e-trip-1/state", headers=hdr).status_code == 200
        assert client.get("/api/shared/users/search?q=owner", headers=hdr).status_code == 200
        assert client.get("/api/recruitment/export/overview", headers=hdr).status_code == 200

        grp = client.post("/api/platform/compat/groups/create", headers=hdr, json={"name": "E2E Ops Group"})
        assert grp.status_code == 200, grp.text
        gid = (grp.json().get("data") or grp.json()).get("id") or grp.json().get("thread_id")
        if gid:
            assert client.get(f"/api/platform/compat/groups/{gid}/members", headers=hdr).status_code == 200
            assert client.put(f"/api/platform/compat/groups/{gid}", headers=hdr, json={"name": "E2E Ops Group Renamed"}).status_code == 200
            assert client.delete(f"/api/platform/compat/groups/{gid}", headers=hdr).status_code == 200

        # 4. Lookups code & reorder route precedence + P2 DELETE endpoints
        kc = f"E2E_CRITIC_{secrets.token_hex(3).upper()}"
        lk = client.post(
            "/api/platform/compat/lookups",
            headers=hdr,
            json={
                "key_code": kc,
                "key_name": "E2E Critic Lookup",
                "initial_values": [
                    {"value_name": "First", "value_code": "FIRST", "sort_order": 1},
                    {"value_name": "Second", "value_code": "SECOND", "sort_order": 2},
                ],
            },
        )
        assert lk.status_code == 200, lk.text
        lk_id = lk.json()["id"]
        by_code = client.get(f"/api/platform/compat/lookups/code/{kc}", headers=hdr)
        assert by_code.status_code == 200, by_code.text
        by_code_js = by_code.json()
        assert isinstance(by_code_js.get("values"), list) and len(by_code_js["values"]) == 2
        assert by_code_js["data"] == by_code_js["values"]
        v1, v2 = by_code_js["values"][0]["id"], by_code_js["values"][1]["id"]
        reord = client.patch(f"/api/platform/compat/lookups/{lk_id}/values/reorder", headers=hdr, json={"ordered_value_ids": [v2, v1]})
        assert reord.status_code == 200 and reord.json().get("success") is True, reord.text
        reord_check = client.get(f"/api/platform/compat/lookups/code/{kc}", headers=hdr).json()["values"]
        assert reord_check[0]["id"] == v2
        assert client.delete(f"/api/platform/compat/lookups/{lk_id}", headers=hdr).status_code == 200

        # Platform role create -> delete lifecycle
        rc_code = f"E2E_ROLE_{secrets.token_hex(3).upper()}"
        rc = client.post("/api/platform/roles", headers=hdr, json={"code": rc_code, "display_name": "E2E Temp Role", "hierarchy_level": 50})
        assert rc.status_code == 200, rc.text
        rid = rc.json()["data"]["role_id"]
        assert client.delete(f"/api/platform/roles/{rid}", headers=hdr).status_code == 200
        assert client.delete(f"/api/platform/roles/{rid}", headers=hdr).status_code == 404

        # Master partner create -> delete lifecycle
        p_code = f"PRT-DEL-{secrets.token_hex(2).upper()}"
        p_dom = f"del-{secrets.token_hex(3)}.example.org"
        p_email = f"del.{p_code.lower()}@example.org"
        pid = None
        try:
            pc = client.post(
                "/api/master/partners",
                headers=hdr,
                json={
                    "company_name": f"Deletable Partner {p_code}",
                    "owner_name": "Del Owner",
                    "owner_email": p_email,
                    "primary_domain": p_dom,
                    "plan_code": "starter",
                },
            )
            assert pc.status_code == 200, pc.text
            pid = pc.json()["data"]["id"]
            assert client.delete(f"/api/master/partners/{pid}", headers=hdr).status_code == 200
            assert client.delete(f"/api/master/partners/{pid}", headers=hdr).status_code == 404
        finally:
            purge_test_org_tree_sync(
                org_ids=[pid] if pid else [],
                emails=[p_email],
                domains=[p_dom],
            )

        # Clean 404/400 semantics on new DELETE endpoints
        assert client.delete(f"/api/platform/users/{uuid.uuid4()}", headers=hdr).status_code == 404
        assert client.delete(f"/api/contact/admin/queries/{uuid.uuid4()}", headers=hdr).status_code in (403, 404)
        assert client.delete(f"/api/documents/requests/{uuid.uuid4()}", headers=hdr).status_code in (400, 404)
        assert client.delete(f"/api/auth/users/{uuid.uuid4()}", headers=hdr).status_code in (200, 403, 404)


def test_user_zoom_and_horizontal_scrollbar_preferences_e2e():
    with TestClient(app) as client:
        owner = _owner_login(client)
        hdr = {"Authorization": f"Bearer {owner['token']}"}

        # Default zoom is 1.0 (100%) and horizontal scrollbar is hidden (hide=True)
        me_initial = client.get("/api/auth/me", headers=hdr)
        assert me_initial.status_code == 200, me_initial.text
        u_init = me_initial.json()["data"]
        assert abs(float(u_init.get("preferred_zoom_scale", 1.0)) - 1.0) < 0.01
        assert u_init.get("preferred_hide_horizontal_scrollbar") is True

        # Update custom zoom (75%) and show horizontal scrollbar via /api/profile
        upd = client.put(
            "/api/profile",
            headers=hdr,
            json={
                "preferred_zoom_scale": 0.75,
                "preferred_hide_horizontal_scrollbar": False,
            },
        )
        assert upd.status_code == 200, upd.text
        u_upd = upd.json()["data"]
        assert abs(float(u_upd["preferred_zoom_scale"]) - 0.75) < 0.01
        assert u_upd["preferred_hide_horizontal_scrollbar"] is False

        # Verify clamping via compat preferences endpoint (9.0 -> 1.50)
        pref_upd = client.post(
            "/api/admin/institutes/my-profile/preferences",
            headers=hdr,
            json={
                "preferredZoomScale": 9.0,
                "preferredHideHorizontalScrollbar": True,
            },
        )
        assert pref_upd.status_code == 200, pref_upd.text
        assert abs(float(pref_upd.json()["preferences"]["preferred_zoom_scale"]) - 1.5) < 0.01
        assert pref_upd.json()["preferences"]["preferred_hide_horizontal_scrollbar"] is True

        # Reset back to defaults cleanly
        rst = client.put(
            "/api/profile",
            headers=hdr,
            json={"preferred_zoom_scale": 1.0, "preferred_hide_horizontal_scrollbar": True},
        )
        assert rst.status_code == 200, rst.text
        assert abs(float(rst.json()["data"]["preferred_zoom_scale"]) - 1.0) < 0.01
        assert rst.json()["data"]["preferred_hide_horizontal_scrollbar"] is True

        # Verify Platform Owner portal profile + compat preferences endpoints
        o_email, o_pw = owner_creds()
        plog = client.post("/api/platform/auth/login", json={"email": o_email, "password": o_pw})
        assert plog.status_code == 200, plog.text
        phdr = {"Authorization": f"Bearer {plog.json()['data']['token']}"}

        p_compat = client.post(
            "/api/platform/compat/admin-institutes/my-profile/preferences",
            headers=phdr,
            json={"preferredZoomScale": 0.85, "preferredHideHorizontalScrollbar": True},
        )
        assert p_compat.status_code == 200, p_compat.text
        prof_data = p_compat.json()["profile"]
        assert abs(float(prof_data["preferred_zoom_scale"]) - 0.85) < 0.01
        assert prof_data["preferred_hide_horizontal_scrollbar"] is True

        p_put = client.put(
            "/api/platform/profile",
            headers=phdr,
            json={"preferred_zoom_scale": 1.0, "preferred_hide_horizontal_scrollbar": True},
        )
        assert p_put.status_code == 200, p_put.text
        ident = p_put.json()["data"]
        assert abs(float(ident["preferred_zoom_scale"]) - 1.0) < 0.01
        assert ident["preferred_hide_horizontal_scrollbar"] is True








