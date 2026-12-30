import os
from unittest.mock import AsyncMock, patch
import pytest
from fastapi.testclient import TestClient

os.environ.setdefault("TESTING", "1")

from app.main import app
from app.middleware.auth import get_current_user
from app.core.security import get_current_user as core_get_current_user


def _mock_user(*, role: str, perms: list[str], denied: list[str] | None = None, is_root: bool = False):
    return {
        "id": "00000000-0000-0000-0000-000000000201",
        "institute_id": "11111111-1111-1111-1111-111111111111",
        "effective_institute_id": "11111111-1111-1111-1111-111111111111",
        "role": role,
        "email": f"{role}@shamiit.com",
        "is_system_root": is_root,
        "permissions": perms,
        "denied_permissions": denied or [],
        "scopes": {},
        "default_scope": "INSTITUTE",
    }


def test_master_admin_and_office_apis_enforce_rbac_and_fail_closed():
    client = TestClient(app)

    # 1. Anonymous fail-closed across device, finance, work, offices, documents
    for method, url in [
        ("GET", "/api/devices"),
        ("POST", "/api/devices/groups"),
        ("GET", "/api/work/items"),
        ("GET", "/api/payment-management/staff-salary/summary"),
        ("POST", "/api/payment-management/staff-salary/payouts"),
        ("GET", "/api/campus/kpis"),
        ("GET", "/api/documents"),
        ("POST", "/api/platform/compat/admin-system-config/upload"),
    ]:
        resp = client.request(method, url)
        assert resp.status_code in (401, 403), f"{method} {url} returned {resp.status_code}"

    # 2. User without module grant receives 403
    ungranted = _mock_user(role="staff", perms=["platform.dashboard.crud.read"])
    with patch("app.middleware.auth.get_current_user", AsyncMock(return_value=ungranted)):
        app.dependency_overrides[get_current_user] = lambda: ungranted
        try:
            for method, url in [
                ("GET", "/api/devices"),
                ("POST", "/api/devices/groups"),
                ("GET", "/api/work/items"),
                ("GET", "/api/payment-management/staff-salary/summary"),
                ("POST", "/api/payment-management/staff-salary/payouts"),
                ("GET", "/api/campus/kpis"),
            ]:
                resp = client.request(method, url)
                assert resp.status_code == 403, f"Ungranted staff bypassed {method} {url}: {resp.status_code}"
        finally:
            app.dependency_overrides.pop(get_current_user, None)

    # 3. Read-only permission allows check-pass on GET (stops after RBAC if DB unavailable) vs blocks POST with 403
    reader = _mock_user(
        role="auditor",
        perms=[
            "platform.work.crud.read",
            "platform.offices.crud.read",
            "platform.finance.crud.read",
        ],
    )
    with patch("app.middleware.auth.get_current_user", AsyncMock(return_value=reader)):
        app.dependency_overrides[get_current_user] = lambda: reader
        app.dependency_overrides[core_get_current_user] = lambda: reader
        try:
            for method, url in [
                ("POST", "/api/devices/groups"),
                ("POST", "/api/work/items"),
                ("POST", "/api/work/backlog/reorder"),
                ("POST", "/api/payment-management/staff-salary/payouts"),
                ("DELETE", "/api/campus/buildings/00000000-0000-0000-0000-000000000001"),
            ]:
                resp = client.request(method, url)
                assert resp.status_code == 403, f"Read-only user bypassed write guard on {method} {url}: {resp.status_code}"

            # Reader IS permitted through RBAC on read endpoints
            allow_client = TestClient(app, raise_server_exceptions=False)
            ok_read = allow_client.get("/api/work/items")
            assert ok_read.status_code not in (401, 403), f"Permitted reader blocked on GET /api/work/items: {ok_read.status_code}"
        finally:
            app.dependency_overrides.pop(get_current_user, None)
            app.dependency_overrides.pop(core_get_current_user, None)


def test_master_health_probe_reports_503_when_db_down_outside_testing(monkeypatch):
    monkeypatch.setenv("TESTING", "0")
    with patch("app.services.db_pool.exec_sql", AsyncMock(side_effect=RuntimeError("db down"))):
        client = TestClient(app)
        resp = client.get("/api/health")
        assert resp.status_code == 503
        body = resp.json()
        assert body["status"] == "unhealthy"
        assert body["checks"]["db"].startswith("error:")
