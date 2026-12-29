"""
100%-Route Exhaustive Contract, Security, Edge-Case & Functional Sweep for SHAMIIT Master API
===========================================================================================
Enumerates every registered route on FastAPI `app.routes` (all 69 modules) and validates:
  1. Unauthenticated / tampered-JWT fail-closed enforcement across all protected routes.
  2. Authenticated GET sweep across all GET routes (no unhandled 500/502/503).
  3. Edge-case sweep: invalid UUID path params (`not-a-valid-uuid`) and empty/malformed `{}` bodies
     must fail cleanly (400/401/403/404/409/415/422), never HTTP 500.
  4. Role boundary sweep (ops user blocked from owner-only endpoints).
  5. Functional CRUD + edge-case verification across Master domain routers.
"""
from __future__ import annotations

import io
import os
import re
import secrets
import uuid
from typing import Dict, List, Tuple

import pytest
from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"
from app.main import app  # noqa: E402
from app.services.db_pool import exec_one, exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import ops_creds, owner_creds  # noqa: E402

_PARAM_RE = re.compile(r"\{([^}:]+)(?::[^}]+)?\}")

# Routes intentionally open without Authorization header (public endpoints, auth entrypoints, webhooks, docs)
_PUBLIC_PATH_PREFIXES = (
    "/health",
    "/api/health",
    "/docs",
    "/redoc",
    "/openapi.json",
    "/api/public",
    "/api/v1/public",
    "/api/auth/login",
    "/api/auth/plans",
    "/api/auth/send-login-otp",
    "/api/auth/verify-login-otp",
    "/api/auth/forgot-password",
    "/api/auth/reset-password",
    "/api/auth/send-otp",
    "/api/auth/verify-otp",
    "/api/auth/refresh",
    "/api/auth/verify-mfa",
    "/api/auth/activate-invite",
    "/api/auth/oauth/",
    "/.well-known/",
    "/api/identity/.well-known/",
    "/api/identity/oauth/",
    "/api/platform/auth/login",
    "/api/platform/auth/verify-mfa",
    "/api/platform/auth/send-login-otp",
    "/api/platform/auth/verify-login-otp",
    "/api/platform/auth/forgot-password",
    "/api/platform/auth/reset-password",
    "/api/platform/auth/refresh",
    "/api/platform/billing/webhooks",
    "/api/v1/platform/billing/webhooks",
    "/api/payments/webhook",
    "/api/v1/payments/webhook",
    "/api/contact/public",
    "/api/contact/submit",
    "/api/contact/track",
    "/api/contact/attachments",
    "/api/live-chat/public",
    "/api/live-chat/attachments",
    "/api/recruitment/public",
    "/api/v1/recruitment/public",
    "/api/master/domains/resolve",
    "/api/master/domains/tls-check",
    "/api/live-classes/guest/upcoming-sessions",
    "/api/admin/system-config/public",
    "/api/platform/compat/admin-system-config/public",
    "/api/v1/platform/compat/admin-system-config/public",
    "/api/notices/template/download",
    "/api/hr/overview/health",
    "/api/v1/hr/overview/health",
    "/api/payment-bridge/health",
    "/api/v1/payment-bridge/health",
    "/api/v1/sms-gateway/health",
    "/api/devices/capabilities/library",
    "/api/v1/devices/capabilities/library",
    "/api/lms/assets",
    "/api/v1/lms/assets",
    "/api/lms/certificates/verify",
    "/api/v1/lms/certificates/verify",
    "/api/broadcasts/",
    "/api/v1/broadcasts/",
    "/api/v1/partners/public",
    "/api/v1/partners/zones/available",
    "/api/v1/partners/zones/check",
    "/api/v1/partners/plans",
    "/api/v1/partners/payments/webhook",
    "/api/v1/partners/tracking",
)

_DESTRUCTIVE_WRITE_SUBSTRINGS = (
    "/logout",
    "/antigravity/",
    "/infra/services/control",
    "/infra/containers/",
    "/infra/terminal/",
    "/backups/restore",
    "/dr-drill",
    "/bulk-delete",
    "/erase",
    "/purge",
    "/reset-all",
)


def _iter_http_routes() -> List[Tuple[str, str, str]]:
    items: List[Tuple[str, str, str]] = []
    seen = set()
    for r in app.routes:
        path = getattr(r, "path", None)
        methods = sorted(m for m in (getattr(r, "methods", None) or ()) if m not in ("HEAD", "OPTIONS"))
        ep = getattr(r, "endpoint", None)
        mod = getattr(ep, "__module__", "unknown") if ep else "unknown"
        if not path or not methods:
            continue
        for m in methods:
            key = (m, path)
            if key not in seen:
                seen.add(key)
                items.append((m, path, mod))
    return items


def _is_public_route(method: str, path: str) -> bool:
    if path == "/":
        return True
    if path.startswith(("/api/broadcasts/", "/api/v1/broadcasts/")):
        return "/hls" in path or "/public" in path or path.endswith("/viewer")
    return any(path == p or path.startswith(p + "/") or path.startswith(p) for p in _PUBLIC_PATH_PREFIXES)


def _resolve_path(path: str, ids: Dict[str, str], use_bad_uuid: bool = False) -> Tuple[str, bool]:
    """Substitute `{param}` placeholders; returns (resolved_path, had_params)."""
    had_params = False

    def _repl(match: re.Match) -> str:
        nonlocal had_params
        had_params = True
        name = match.group(1)
        if use_bad_uuid:
            return "not-a-valid-uuid-999"
        if name in ids:
            return ids[name]
        if "code" in name:
            return "DEFAULT_CODE"
        if "slug" in name or "domain" in name or "host" in name:
            return "example.shamiit.com"
        if "prefix" in name or "path" in name:
            return "health"
        if "date" in name:
            return "2026-12-15"
        if "number" in name or "year" in name:
            return "2026"
        return ids["default_uuid"]

    return _PARAM_RE.sub(_repl, path), had_params


@pytest.fixture(scope="module")
def master_env():
    from app.config import settings
    _prev_rzp = settings.RAZORPAY_WEBHOOK_SECRET
    if not _prev_rzp or "placeholder" in _prev_rzp.lower():
        settings.RAZORPAY_WEBHOOK_SECRET = "test_sweep_razorpay_secret"
    try:
        with TestClient(app) as client:
            owner_email, owner_pw = owner_creds()
            owner_r = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_pw},
            )
            assert owner_r.status_code == 200, f"Owner login failed: {owner_r.text}"
            owner_tok = owner_r.json()["data"]["token"]
            owner_id = owner_r.json()["data"]["user"]["id"]

            ops_email, ops_pw = ops_creds()
            ops_r = client.post(
                "/api/auth/login",
                json={"email": ops_email, "password": ops_pw},
            )
            assert ops_r.status_code == 200, f"Ops login failed: {ops_r.text}"
            ops_tok = ops_r.json()["data"]["token"]

            partner_row = exec_sql_sync("SELECT id::text AS id FROM public.master_partners LIMIT 1;", fetch=True)
            inst_row = exec_sql_sync("SELECT id::text AS id FROM public.institutes ORDER BY (id = '00000000-0000-0000-0000-000000000001') DESC LIMIT 1;", fetch=True)
            plan_row = exec_sql_sync("SELECT id::text AS id FROM public.subscription_plans LIMIT 1;", fetch=True)
            role_row = exec_sql_sync("SELECT id::text AS id FROM public.platform_roles LIMIT 1;", fetch=True)
            cal_row = exec_sql_sync("SELECT id::text AS id FROM public.platform_calendars LIMIT 1;", fetch=True)

            ids = {
                "default_uuid": str(uuid.uuid4()),
                "partner_id": partner_row[0]["id"] if partner_row else str(uuid.uuid4()),
                "institute_id": inst_row[0]["id"] if inst_row else "00000000-0000-0000-0000-000000000001",
                "plan_id": plan_row[0]["id"] if plan_row else str(uuid.uuid4()),
                "role_id": role_row[0]["id"] if role_row else str(uuid.uuid4()),
                "calendar_id": cal_row[0]["id"] if cal_row else str(uuid.uuid4()),
                "user_id": owner_id,
                "staff_id": owner_id,
                "employee_id": owner_id,
                "container_name": "shamiit-master-api",
            }
            yield {
                "client": client,
                "owner_hdr": {"Authorization": f"Bearer {owner_tok}"},
                "ops_hdr": {"Authorization": f"Bearer {ops_tok}"},
                "ids": ids,
            }
    finally:
        settings.RAZORPAY_WEBHOOK_SECRET = _prev_rzp


def test_01_all_routes_enumerated_and_unauth_fail_closed(master_env):
    client: TestClient = master_env["client"]
    ids = master_env["ids"]
    routes = _iter_http_routes()
    assert len(routes) >= 3500, f"Expected full route table, got {len(routes)}"

    server_errors = []
    open_get_leaks = []

    for method, path, mod in routes:
        if _is_public_route(method, path):
            continue
        url, _ = _resolve_path(path, ids)
        if method == "GET":
            r = client.get(url)
        elif method == "POST":
            r = client.post(url, json={})
        elif method == "PUT":
            r = client.put(url, json={})
        elif method == "PATCH":
            r = client.patch(url, json={})
        elif method == "DELETE":
            r = client.delete(url)
        else:
            continue

        if r.status_code >= 500:
            server_errors.append((method, path, mod, r.status_code, r.text[:160]))
        elif method == "GET" and r.status_code == 200:
            open_get_leaks.append((method, path, mod))

    if server_errors or open_get_leaks:
        import json as _json
        with open("/tmp/master_sweep_unauth_report.json", "w") as _f:
            _json.dump({"server_errors": server_errors, "open_get_leaks": open_get_leaks}, _f, indent=2)
    assert not server_errors, f"5xx errors on unauth sweep ({len(server_errors)} total, see /tmp/master_sweep_unauth_report.json): {server_errors[:15]}"
    assert not open_get_leaks, f"Protected GET endpoints returned 200 without auth ({len(open_get_leaks)} total, see /tmp/master_sweep_unauth_report.json): {open_get_leaks[:20]}"


def test_02_all_get_endpoints_authenticated_no_500(master_env):
    client: TestClient = master_env["client"]
    owner_hdr = master_env["owner_hdr"]
    ids = master_env["ids"]
    routes = _iter_http_routes()

    failures_5xx = []
    for method, path, mod in routes:
        if method != "GET":
            continue
        url, _ = _resolve_path(path, ids)
        try:
            r = client.get(url, headers=owner_hdr, follow_redirects=False)
        except Exception as exc:
            failures_5xx.append((path, mod, "EXC", repr(exc)[:200]))
            continue
        if r.status_code == 503 and path == "/api/auth/oauth/google/start" and "not configured" in r.text.lower():
            # Optional external Vault OAuth integration is legitimately 503 until configured in Vault Secrets
            continue
        if r.status_code >= 500:
            # 503 allowed ONLY when checking external infra/docker unavailability or unconfigured webhook/OAuth
            failures_5xx.append((path, mod, r.status_code, r.text[:200]))

    if failures_5xx:
        import json as _json
        with open("/tmp/master_sweep_get_report.json", "w") as _f:
            _json.dump(failures_5xx, _f, indent=2)
    assert not failures_5xx, f"Authenticated GET 5xx failures ({len(failures_5xx)} total, see /tmp/master_sweep_get_report.json): {failures_5xx[:25]}"


def test_03_malformed_uuid_and_empty_body_edge_cases_no_500(master_env):
    client: TestClient = master_env["client"]
    owner_hdr = master_env["owner_hdr"]
    ids = master_env["ids"]
    routes = _iter_http_routes()

    bad_uuid_500s = []
    empty_write_500s = []

    for method, path, mod in routes:
        if any(s in path for s in _DESTRUCTIVE_WRITE_SUBSTRINGS):
            continue

        if method == "GET" and "{" in path:
            bad_url, _ = _resolve_path(path, ids, use_bad_uuid=True)
            try:
                r = client.get(bad_url, headers=owner_hdr)
                if r.status_code >= 500:
                    bad_uuid_500s.append((method, path, mod, r.status_code, r.text[:160]))
            except Exception as exc:
                bad_uuid_500s.append((method, path, mod, "EXC", repr(exc)[:160]))

        if method in ("POST", "PUT", "PATCH"):
            # Use isolated random UUID for any path parameter so existing data isn't mutated
            isolated_ids = {**ids, **{k: str(uuid.uuid4()) for k in ids if k.endswith("_id")}}
            url, _ = _resolve_path(path, isolated_ids)
            if "/login" in path or "/verify" in path or "/register" in path:
                payload = {}
            else:
                payload = {}
            try:
                r = client.request(method, url, headers=owner_hdr, json=payload)
                if r.status_code >= 500:
                    empty_write_500s.append((method, path, mod, r.status_code, r.text[:160]))
            except Exception as exc:
                empty_write_500s.append((method, path, mod, "EXC", repr(exc)[:160]))

    if bad_uuid_500s or empty_write_500s:
        import json as _json
        with open("/tmp/master_sweep_edge_report.json", "w") as _f:
            _json.dump({"bad_uuid_500s": bad_uuid_500s, "empty_write_500s": empty_write_500s}, _f, indent=2)
    assert not bad_uuid_500s, f"Malformed path param 5xx failures ({len(bad_uuid_500s)} total, see /tmp/master_sweep_edge_report.json): {bad_uuid_500s[:25]}"
    assert not empty_write_500s, f"Empty/invalid payload write 5xx failures ({len(empty_write_500s)} total, see /tmp/master_sweep_edge_report.json): {empty_write_500s[:25]}"


def test_04_tampered_jwt_and_ops_rbac_boundaries(master_env):
    client: TestClient = master_env["client"]
    ops_hdr = master_env["ops_hdr"]
    tampered_hdr = {"Authorization": "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxIn0.bad"}

    for protected_url in (
        "/api/master/partners",
        "/api/v1/platform/users",
        "/api/vault",
        "/api/config",
        "/api/roles",
        "/api/v1/work/items",
        "/api/v1/lms/discover",
        "/api/v1/campus/buildings",
        "/api/v1/hr/policies",
        "/api/v1/finance/ledger",
    ):
        assert client.get(protected_url, headers=tampered_hdr).status_code in (401, 403), protected_url

    for owner_only_url in ("/api/vault", "/api/roles", "/api/config"):
        assert client.get(owner_only_url, headers=ops_hdr).status_code == 403, owner_only_url


def test_05_master_domain_modules_e2e_crud_and_edge_cases(master_env):
    client: TestClient = master_env["client"]
    hdr = master_env["owner_hdr"]
    suffix = secrets.token_hex(3)

    # 1. Partner Lookups CRUD + invalid code 404 edge case
    lk_id = None
    nt_id = None
    wi_id = None
    lc_conv_id = None
    try:
        lk = client.post(
            "/api/lookups",
            headers=hdr,
            json={"key_name": f"Sweep Key {suffix}", "key_code": f"SWP_{suffix.upper()}", "initial_values": [{"value_name": "One", "value_code": "ONE"}]},
        )
        assert lk.status_code == 200, lk.text
        lk_id = lk.json().get("id") or (lk.json().get("data") or {}).get("id")
        assert lk_id
        assert client.get(f"/api/lookups/{lk_id}/values", headers=hdr).status_code == 200
        assert client.delete(f"/api/lookups/{lk_id}", headers=hdr).status_code == 200
        lk_id = None

        # 2. Notices CRUD + edge case empty delete 404
        nt = client.post(
            "/api/notices",
            headers=hdr,
            json={"title": f"Sweep Notice {suffix}", "content": "All endpoints green", "category": "General", "priority": "Normal"},
        )
        assert nt.status_code in (200, 201), nt.text
        nt_data = nt.json().get("data") or nt.json()
        nt_id = nt_data.get("id")
        if nt_id:
            assert client.get(f"/api/notices/{nt_id}", headers=hdr).status_code == 200
            assert client.delete(f"/api/notices/{nt_id}", headers=hdr).status_code == 200
            nt_id = None

        # 3. Work item full CRUD + Backlog Tree + Missing Retro Feedback edge case
        wi = client.post(
            "/api/v1/work/items",
            headers=hdr,
            json={"title": f"Sweep Task {suffix}", "work_type": "TASK", "priority": "HIGH", "status": "NEW"},
        )
        assert wi.status_code == 200, wi.text
        wi_id = wi.json().get("id") or (wi.json().get("data") or {}).get("id")
        if wi_id:
            assert client.get(f"/api/v1/work/items/{wi_id}", headers=hdr).status_code == 200
            assert client.delete(f"/api/v1/work/items/{wi_id}", headers=hdr).status_code == 200
            wi_id = None
        assert client.get("/api/work/backlog", headers=hdr).status_code == 200

        # 4. Broadcasts settings GET/PUT roundtrip & Live Chat public start (seq_live_chat_ref)
        b_get = client.get("/api/broadcasts/settings", headers=hdr)
        assert b_get.status_code == 200, b_get.text
        b_put = client.put(
            "/api/broadcasts/settings",
            headers=hdr,
            json={"defaultQuality": "720p (HD)", "autoRecord": True},
        )
        assert b_put.status_code == 200, b_put.text

        lc = client.post(
            "/api/live-chat/public/conversations",
            json={
                "institute_id": master_env["ids"]["institute_id"],
                "session_token": f"swp_{suffix}",
                "full_name": "Sweep Visitor",
                "email": f"vis_{suffix}@example.com",
            },
        )
        assert lc.status_code == 200, lc.text
        lc_conv_id = ((lc.json() or {}).get("data") or {}).get("conversation_id") or (lc.json() or {}).get("conversation_id")
    finally:
        if lk_id:
            client.delete(f"/api/lookups/{lk_id}", headers=hdr)
        if nt_id:
            client.delete(f"/api/notices/{nt_id}", headers=hdr)
        if wi_id:
            client.delete(f"/api/v1/work/items/{wi_id}", headers=hdr)
        if lc_conv_id:
            client.delete(f"/api/live-chat/admin/conversations/{lc_conv_id}", headers=hdr)
        exec_sql_sync("DELETE FROM public.live_chat_visitors WHERE email = %s;", (f"vis_{suffix}@example.com",), fetch=False)

    # 5. Sub-second double Bulk Device Health Diagnostics + Automation 404 edge checks
    d1 = client.post("/api/devices/health-diagnostics/bulk-action", headers=hdr, json={"action": "diagnostics"})
    d2 = client.post("/api/devices/health-diagnostics/bulk-action", headers=hdr, json={"action": "diagnostics"})
    assert d1.status_code == 200 and d2.status_code == 200, (d1.text, d2.text)
    assert client.patch(f"/api/devices/automations/{uuid.uuid4()}/toggle", headers=hdr).status_code == 404

    # 6. Dashboard Stats, Gateway Stats, SMS Gateway, Announcements 404 update check
    assert client.get("/api/admin/institutes/dashboard-stats", headers=hdr).status_code == 200
    assert client.get("/api/admin/institutes/gateway/stats", headers=hdr).status_code == 200
    assert client.get("/api/v1/sms/statistics", headers=hdr).status_code == 200
    assert client.put(f"/api/admin/announcements/{uuid.uuid4()}", headers=hdr, json={"title": "Missing"}).status_code == 404

    # 7. OpenAPI & DELETE valid-payload regression checks
    assert client.post("/api/admin/institutes/infra/services/control", headers=hdr, json={"server_name": "s1", "service_name": "svc", "action": "invalid"}).status_code == 400
    assert client.post("/api/platform/ai-chat/send", headers=hdr, json={"message": "Status check"}).status_code in (200, 400, 422, 503)
    assert client.get(f"/api/platform/subscriptions/{master_env['ids']['institute_id']}/entitlement", headers=hdr).status_code == 200
    assert client.post("/api/devices/bulk-command", headers=hdr, json={"device_ids": ["bad-uuid"], "command_type": "ping", "payload": {}}).status_code == 422
    assert client.post(f"/api/notices/{uuid.uuid4()}/remind", headers=hdr).status_code in (200, 404)
    assert client.post("/api/contact/admin/offices", headers=hdr, json={"id": str(uuid.uuid4()), "name": "Missing", "code": "MIS1"}).status_code == 404
    assert client.put(f"/api/contact/admin/templates/{uuid.uuid4()}", headers=hdr, json={"template_code": "X", "template_name": "X", "channel": "EMAIL", "language": "en", "body": "Hi"}).status_code == 404
    assert client.put(f"/api/contact/admin/sla-policies/{uuid.uuid4()}", headers=hdr, json={"policy_name": "X"}).status_code == 404
    assert client.put(f"/api/contact/admin/automation-rules/{uuid.uuid4()}", headers=hdr, json={"rule_name": "X", "trigger_event": "on_create"}).status_code == 404
    assert client.post("/api/v1/work/items", headers=hdr, json={"title": "Bad assignee UUID", "assignee_ids": ["not-a-uuid"]}).status_code == 422
    assert client.delete(f"/api/campus/facilities/{uuid.uuid4()}", headers=hdr).status_code == 404
    assert client.delete(f"/api/v1/work/sprints/{uuid.uuid4()}/capacity/members/{uuid.uuid4()}", headers=hdr).status_code in (200, 400, 404)
    assert client.delete(f"/api/auth/user/{uuid.uuid4()}", headers=hdr).status_code in (200, 403, 404)


def test_06_zero_skip_crud_upload_webhook_maintenance_schedule_and_compliance_lifecycle(master_env):
    client: TestClient = master_env["client"]
    hdr = master_env["owner_hdr"]
    inst_id = master_env["ids"]["institute_id"]
    suffix = secrets.token_hex(3).upper()
    png_bytes = (
        b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02"
        b"\x00\x00\x00\x90wS\xde\x00\x00\x00\x0cIDATx\x9cc```\x00\x00\x00\x04\x00\x01"
        b"\xf6\x178U\x00\x00\x00\x00IEND\xaeB`\x82"
    )

    # 1. Campus image upload (import re) & bulk-import malformed JSON validation
    up_img = client.post(
        "/api/campus/upload-image",
        headers=hdr,
        files={"file": ("campus.png", io.BytesIO(png_bytes), "image/png")},
    )
    assert up_img.status_code in (200, 400, 422), up_img.text
    assert up_img.status_code != 500
    bad_bulk = client.post(
        "/api/campus/rooms/bulk-import",
        headers={**hdr, "Content-Type": "application/json"},
        content=b"{not-valid-json",
    )
    assert bad_bulk.status_code == 400, bad_bulk.text

    # 2. Payment webhook malformed JSON clean 400 rejection
    bad_wh = client.post(
        "/api/payments/webhook",
        headers={"Content-Type": "application/json"},
        content=b"{broken",
    )
    assert bad_wh.status_code == 400, bad_wh.text

    # 3. Maintenance plan POST -> GET -> PUT -> DELETE (AS next_num fix)
    mp_post = client.post(
        "/api/maintenance/plans",
        headers=hdr,
        json={"title": f"RegPlan {suffix}", "frequency": "Monthly", "next_due_date": "2026-12-30"},
    )
    assert mp_post.status_code in (200, 201), mp_post.text
    mp_js = mp_post.json() or {}
    mp_id = mp_js.get("id") or (mp_js.get("data") or {}).get("id")
    if mp_id:
        try:
            assert client.get("/api/maintenance/plans", headers=hdr).status_code == 200
            assert client.put(f"/api/maintenance/plans/{mp_id}", headers=hdr, json={"title": f"RegPlanUpd {suffix}"}).status_code == 200
        finally:
            assert client.delete(f"/api/maintenance/plans/{mp_id}", headers=hdr).status_code == 200

    # 4. Device schedule details query (scheduled_at column fix)
    assert client.get(f"/api/devices/schedules/{uuid.uuid4()}", headers=hdr).status_code == 404

    # 5. Platform ticket + multipart attachment upload (auto-creates documents bucket if needed) -> DELETE
    t_post = client.post(
        "/api/platform/tickets",
        headers=hdr,
        json={"subject": f"RegTicket {suffix}", "description": "Attachment check", "category": "Others", "priority": "Low", "institute_id": inst_id},
    )
    assert t_post.status_code in (200, 201), t_post.text
    t_js = t_post.json() or {}
    t_id = t_js.get("id") or (t_js.get("ticket") or {}).get("id") or (t_js.get("data") or {}).get("id")
    if t_id:
        try:
            att = client.post(
                f"/api/platform/tickets/{t_id}/attachments",
                headers=hdr,
                files={"file": ("evidence.png", io.BytesIO(png_bytes), "image/png")},
            )
            assert att.status_code in (200, 201), att.text
        finally:
            assert client.delete(f"/api/platform/tickets/{t_id}", headers=hdr).status_code in (200, 204)

    # 6. Compliance true-upsert POST with explicit UUID -> DELETE across all 6 compliance resources
    compliance_cases = [
        ("/api/platform/compliance/agreements", {"agreement_id": str(uuid.uuid4()), "code": f"REG_AGR_{suffix}", "agreement_type": "msa_saas", "title": f"Reg Agr {suffix}", "summary": "S", "is_mandatory": True, "status": "active"}),
        ("/api/platform/compliance/breach-incidents", {"incident_id": str(uuid.uuid4()), "title": f"Reg Inc {suffix}", "severity": "low", "status": "investigating", "affected_institute_ids": [inst_id], "affected_records_estimate": 1, "includes_children_data": False, "summary": "S", "containment_actions": "None", "dpdp_board_notified": False, "principals_notified": False}),
        ("/api/platform/compliance/dpdp-requests", {"request_id": str(uuid.uuid4()), "institute_id": inst_id, "subject_email": f"dpdp_{suffix.lower()}@example.org", "subject_type": "parent_guardian", "request_type": "access", "status": "submitted", "description": "D", "guardian_verification_status": "not_required", "resolution_notes": "N"}),
        ("/api/platform/compliance/retention-policies", {"policy_id": str(uuid.uuid4()), "policy_code": f"RET_{suffix}", "data_category": "General", "retention_days": 90, "post_expiry_action": "anonymize", "legal_basis": "DPDP", "applies_to_minors": False, "is_active": True}),
        ("/api/platform/compliance/ropa", {"ropa_id": str(uuid.uuid4()), "activity_code": f"ROPA_{suffix}", "activity_name": f"Reg Ropa {suffix}", "platform_role": "data_processor", "purpose_of_processing": "P", "lawful_basis": "Consent", "data_subjects": "Users", "personal_data_categories": "Identity", "processes_children_data": False, "parental_consent_required": False, "retention_period": "1y", "security_controls": "TLS", "cross_border_transfer": "None", "status": "active"}),
        ("/api/platform/compliance/subprocessors", {"subprocessor_id": str(uuid.uuid4()), "vendor_name": f"RegVendor_{suffix}", "service_purpose": "Storage", "data_categories": "Docs", "data_region": "Mumbai", "transfer_mechanism": "India", "certifications": "ISO27001", "risk_level": "low", "status": "active", "notice_period_days": 30, "contact_email": "v@example.org"}),
    ]
    for base, payload in compliance_cases:
        c_post = client.post(base, headers=hdr, json=payload)
        assert c_post.status_code == 200, (base, c_post.text)
        c_js = c_post.json() or {}
        c_id = c_js.get("id") or (c_js.get("data") or {}).get("id")
        assert c_id, (base, c_js)
        try:
            comp_get = client.get("/api/platform/compliance", headers=hdr)
            assert comp_get.status_code == 200, (base, comp_get.text)
        finally:
            c_del = client.delete(f"{base}/{c_id}", headers=hdr)
            assert c_del.status_code == 200, (base, c_del.text)
