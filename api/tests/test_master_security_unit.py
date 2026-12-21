import os
import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient

os.environ.setdefault("TESTING", "1")

from app.core.ssrf import validate_external_url, validate_external_tcp_host
from app.main import app
from app.services import minio_client


def test_master_ssrf_and_minio_egress_unit():
    for blocked in (
        "http://169.254.169.254/latest/meta-data/",
        "http://10.0.0.5:8080/internal",
        "http://192.168.1.50/hook",
        "file:///etc/passwd",
    ):
        with pytest.raises(HTTPException):
            validate_external_url(blocked)

    for bad_host in ("169.254.169.254", "10.0.0.5", "192.168.0.10"):
        with pytest.raises(HTTPException):
            validate_external_tcp_host(bad_host, 6379)

    assert callable(minio_client.minio_client.ensure_bucket_and_public_policy)
    assert callable(minio_client.minio_client.check_file_exists_and_get_size)
    assert callable(minio_client.minio_client.delete_file)


def test_master_fail_closed_security_endpoints():
    client = TestClient(app)
    assert client.get("/health").status_code == 200
    assert client.post("/api/vault", json={"key_name": "SMTP_HOST", "value": "x"}).status_code == 401
    assert client.get("/api/master/partners").status_code == 401
    assert client.post("/api/payments/webhook", json={"event": "payment.captured"}).status_code in (
        400,
        401,
        403,
        422,
        503,
    )
    # Idempotent platform logout even with expired/invalid bearer token
    logout_resp = client.post("/api/platform/auth/logout", headers={"Authorization": "Bearer expired.invalid.jwt"})
    assert logout_resp.status_code == 200
    assert logout_resp.json().get("success") is True


def test_infra_terminal_blocks_arbitrary_shell_commands():
    from app.api.superadmin import require_super_admin_or_director

    app.dependency_overrides[require_super_admin_or_director] = lambda: {
        "id": "00000000-0000-0000-0000-000000000001",
        "role": "super_admin",
        "is_platform_owner": True,
    }
    try:
        client = TestClient(app)
        blocked = client.post(
            "/api/admin/institutes/infra/terminal/run",
            json={"server_name": "master", "command": "echo pwned; cat /etc/passwd"},
        )
        assert blocked.status_code == 200
        assert blocked.json().get("success") is False
        assert "blocked" in (blocked.json().get("output") or "").lower()

        bad_docker = client.post(
            "/api/admin/institutes/infra/terminal/run",
            json={"server_name": "master", "command": "docker restart foo;id"},
        )
        assert bad_docker.status_code == 200
        assert bad_docker.json().get("success") is False

        ok_uptime = client.post(
            "/api/admin/institutes/infra/terminal/run",
            json={"server_name": "master", "command": "uptime"},
        )
        assert ok_uptime.status_code == 200
        assert ok_uptime.json().get("success") is True
        assert "up" in (ok_uptime.json().get("output") or "").lower()

        ok_free = client.post(
            "/api/admin/institutes/infra/terminal/run",
            json={"server_name": "master", "command": "free -m"},
        )
        assert ok_free.status_code == 200
        assert ok_free.json().get("success") is True
        assert "mem" in (ok_free.json().get("output") or "").lower()
    finally:
        app.dependency_overrides.pop(require_super_admin_or_director, None)
