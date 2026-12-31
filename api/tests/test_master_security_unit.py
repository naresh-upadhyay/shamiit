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
    from app.api.superadmin import require_infra_control, require_super_admin_or_director

    # Overriding broad read/director dependency must NOT unlock terminal execution
    app.dependency_overrides[require_super_admin_or_director] = lambda: {
        "id": "00000000-0000-0000-0000-000000000001",
        "role": "super_admin",
        "is_platform_owner": False,
    }
    client = TestClient(app)
    assert client.post(
        "/api/admin/institutes/infra/terminal/run",
        json={"server_name": "master", "command": "uptime"},
    ).status_code in (401, 403)
    app.dependency_overrides.clear()

    app.dependency_overrides[require_infra_control] = lambda: {
        "id": "00000000-0000-0000-0000-000000000001",
        "role": "super_admin",
        "is_platform_owner": True,
    }
    try:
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
        app.dependency_overrides.pop(require_infra_control, None)


def test_infra_monitor_uses_docker_proxy_without_unix_socket(monkeypatch):
    import asyncio
    from app.platform import infra_telemetry

    monkeypatch.setenv("DOCKER_PROXY_URL", "http://master-docker-proxy:2375")
    monkeypatch.setattr(infra_telemetry, "_DOCKER_CACHE", None)
    monkeypatch.setattr(infra_telemetry, "_DF_CACHE", None)
    monkeypatch.setattr(infra_telemetry, "_OVERVIEW_CACHE", {})
    monkeypatch.setattr(infra_telemetry.os.path, "exists", lambda _p: False)

    def _fake_docker_json(path: str, method: str = "GET", timeout: float = 3.0):
        if path.startswith("/containers/json"):
            return 200, [
                {
                    "Id": "abc123def4567890",
                    "Names": ["/shamiit-master-api"],
                    "Image": "shamiit-master-api:latest",
                    "State": "running",
                    "Status": "Up 2 hours (healthy)",
                    "Labels": {
                        "com.docker.compose.project": "shamiit_master",
                        "com.docker.compose.service": "master-api",
                    },
                    "Ports": [{"PrivatePort": 8000, "PublicPort": 9000, "Type": "tcp"}],
                    "Created": 1798000000,
                },
                {
                    "Id": "def456abc1237890",
                    "Names": ["/shamiit-master-nginx"],
                    "Image": "nginx:alpine",
                    "State": "running",
                    "Status": "Up 2 hours",
                    "Labels": {
                        "com.docker.compose.project": "shamiit_master",
                        "com.docker.compose.service": "master-nginx",
                    },
                    "Ports": [{"PrivatePort": 80, "PublicPort": 9080, "Type": "tcp"}],
                    "Created": 1798000000,
                },
            ]
        if path == "/info":
            return 200, {"ServerVersion": "27.5.1", "NCPU": 8, "MemTotal": 16 * 1024**3, "Images": 12}
        if path == "/system/df":
            return 200, {"Images": [{"Size": 2 * 1024**3}], "Volumes": [{"UsageData": {"Size": 1024**3}}], "Containers": []}
        if "/stats" in path:
            return 200, {
                "cpu_stats": {"cpu_usage": {"total_usage": 200}, "system_cpu_usage": 2000, "online_cpus": 8},
                "precpu_stats": {"cpu_usage": {"total_usage": 100}, "system_cpu_usage": 1000},
                "memory_stats": {"usage": 256 * 1024**2, "limit": 1024 * 1024**2, "stats": {}},
                "networks": {"eth0": {"rx_bytes": 1048576, "tx_bytes": 2097152}},
                "pids_stats": {"current": 14},
            }
        return 404, {}

    monkeypatch.setattr(infra_telemetry, "_docker_json", _fake_docker_json)

    snap = infra_telemetry._collect_docker_snapshot_sync(force=True)
    assert snap["available"] is True
    assert snap["docker_info"]["available"] is True
    assert snap["docker_info"]["transport"] == "tcp_proxy"
    assert snap["docker_info"]["containers_total"] == 2
    assert snap["docker_info"]["containers_healthy"] == 2
    assert len(snap["containers"]) == 2

    async def _fake_call_sp(*_args, **_kwargs):
        return {
            "institutes_summary": {"total": 2, "active": 2},
            "pg_health": {"db_name": "postgres", "numbackends": 10, "max_connections": 100, "cache_hit_ratio_pct": 99.9},
            "http_telemetry": {"requests_24h": 500, "requests_7d": 3500, "err_5xx_24h": 0, "error_rate_pct": 0.0},
        }

    async def _fake_redis():
        return {"connected": True, "version": "7.2", "ping_ms": 0.8, "used_memory_human": "2.4M", "hit_rate_pct": 98.5, "connected_clients": 4, "ops_per_sec": 12, "dbsize_keys": 42}

    async def _fake_supa():
        return {"auth_healthy": True, "rest_healthy": True, "storage_healthy": True}

    monkeypatch.setattr(infra_telemetry, "call_sp", _fake_call_sp)
    monkeypatch.setattr(infra_telemetry, "_get_redis_telemetry", _fake_redis)
    monkeypatch.setattr(infra_telemetry, "probe_supabase_health", _fake_supa)

    payload = asyncio.run(infra_telemetry.build_infra_payload(stack="shamiit_master", force_refresh=True))
    d = payload["data"]
    assert d["metrics"]["total_systems"] == 2
    assert d["metrics"]["healthy_systems"] == 2
    assert len(d["containers"]) == 2
    assert len(d["servers"]) == 2
    assert d["supabase_health"]["auth_healthy"] is True
    assert d["redis_health"]["connected"] is True


def test_newly_added_endpoints_and_proxy_ip_extraction():
    from types import SimpleNamespace
    from app.main import _extract_client_ip_for_log

    req_real = SimpleNamespace(headers={"x-real-ip": "203.0.113.9"}, client=SimpleNamespace(host="127.0.0.1"))
    assert _extract_client_ip_for_log(req_real) == "203.0.113.9"
    req_xff = SimpleNamespace(headers={"x-forwarded-for": "198.51.100.7, 10.0.0.1"}, client=SimpleNamespace(host="127.0.0.1"))
    assert _extract_client_ip_for_log(req_xff) == "198.51.100.7"

    route_methods = {}
    for r in app.routes:
        path = getattr(r, "path", None)
        methods = getattr(r, "methods", set()) or set()
        if path:
            route_methods.setdefault(path, set()).update(methods)

    assert "GET" in route_methods.get("/api/gis/route-geometry", set())
    assert "POST" in route_methods.get("/api/admin/institutes/onboard-complete", set())
    assert "POST" in route_methods.get("/api/platform/notifications/mark-all-read", set())
    assert "POST" in route_methods.get("/api/public/website/shop-order/create-razorpay-order", set())

    client = TestClient(app)
    assert client.get("/api/gis/route-geometry?waypoints=77.2,28.6;77.3,28.7").status_code == 401
    assert client.post("/api/admin/institutes/onboard-complete", json={}).status_code == 401
    assert client.post("/api/platform/notifications/mark-all-read").status_code == 401
    # Unknown order UUID fails cleanly (never 500)
    rzp_resp = client.post(
        "/api/public/website/shop-order/create-razorpay-order",
        json={"order_id": "00000000-0000-0000-0000-000000000000"},
    )
    assert rzp_resp.status_code in (400, 404, 422)


def test_sre_sustained_memory_streak_recovery_and_pytest_suppression(monkeypatch):
    import asyncio
    from app.services import reminder_worker

    reminder_worker._RESOURCE_BREACH_STREAKS.clear()
    emitted = []
    resolved = []

    async def _fake_emit(**kwargs):
        emitted.append(kwargs)
        return 1

    async def _fake_resolve(keys):
        resolved.extend(keys)

    monkeypatch.setattr(reminder_worker, "emit_company_usecase_notifications", _fake_emit)
    monkeypatch.setattr(reminder_worker, "_auto_resolve_recovered_sre_keys", _fake_resolve)

    high_snap = {
        "gauges": {"cpu": 25.0, "memory": 45.0, "disk": 30.0},
        "metrics": {"requests_24h": 100, "error_rate_pct": 0.0},
        "redis_health": {"connected": True},
        "containers": [{"name": "shamiit-master-api", "health": "healthy", "memory_pct": 94.3, "memory_mb": 848.5}],
        "alerts": [],
    }
    low_snap = {
        "gauges": {"cpu": 25.0, "memory": 40.0, "disk": 30.0},
        "metrics": {"requests_24h": 100, "error_rate_pct": 0.0},
        "redis_health": {"connected": True},
        "containers": [{"name": "shamiit-master-api", "health": "healthy", "memory_pct": 45.0, "memory_mb": 407.0}],
        "alerts": [],
    }

    # Tick 1 transient spike -> suppressed (< sustained_checks=2)
    assert asyncio.run(reminder_worker.evaluate_infra_health_alerts_from_snapshot(high_snap, sustained_checks=2)) == 0
    assert len(emitted) == 0

    # Tick 2 sustained spike -> emits exactly once
    assert asyncio.run(reminder_worker.evaluate_infra_health_alerts_from_snapshot(high_snap, sustained_checks=2)) == 1
    assert len(emitted) == 1
    assert "High Container Memory (94.3%)" in emitted[0]["title"]
    assert emitted[0]["dedupe_prefix"].startswith("rem:sre:container-mem-shamiit-master-api:")

    # Recovery (< threshold - 5) -> clears streak & triggers auto-resolve
    assert asyncio.run(reminder_worker.evaluate_infra_health_alerts_from_snapshot(low_snap, sustained_checks=2)) == 0
    assert "container-mem-shamiit-master-api" in resolved
    assert "container-mem-shamiit-master-api" not in reminder_worker._RESOURCE_BREACH_STREAKS

    # While TESTING=1, live server-health collector returns 0 cleanly
    assert asyncio.run(reminder_worker._collect_server_health_alerts()) == 0


def test_ddos_shield_classification_and_vault_fail_closed(monkeypatch):
    from app.middleware.ddos_shield import _classify_path
    from app.services import vault_crypto

    # Partner OTP/tracking & auth routes hit strict 'auth' bucket; forms hit 'public_form'
    assert _classify_path("/api/v1/partners/verification/send-otp") == "auth"
    assert _classify_path("/api/v1/partners/verification/verify-otp") == "auth"
    assert _classify_path("/api/v1/partners/tracking/ESH-2026-123456/verify-resume-otp") == "auth"
    assert _classify_path("/api/v1/partners/applications") == "public_form"
    assert _classify_path("/api/public/website/blogs/demo/comments") == "public_form"

    # Vault crypto fails closed in production mode when secrets are missing/default
    monkeypatch.setenv("TESTING", "0")
    monkeypatch.delenv("SUPABASE_JWT_SECRET", raising=False)
    monkeypatch.delenv("JWT_SECRET", raising=False)
    monkeypatch.setattr(vault_crypto.settings, "ENVIRONMENT", "production")
    monkeypatch.setattr(vault_crypto.settings, "SUPABASE_JWT_SECRET", "")
    monkeypatch.setattr(vault_crypto.settings, "JWT_SECRET", "shamiit-master-jwt-secret-2026")
    with pytest.raises(RuntimeError):
        vault_crypto.get_vault_encryption_key()
