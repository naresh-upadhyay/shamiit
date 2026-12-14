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
            validate_external_tcp_host(bad_host)

    assert callable(minio_client.upload_bytes)
    assert callable(minio_client.open_stream)


def test_master_fail_closed_security_endpoints():
    client = TestClient(app)
    assert client.get("/health").status_code == 200
    assert client.post("/api/master/vault", json={"secrets": {"SMTP_HOST": "x"}}).status_code == 401
    assert client.get("/api/master/partners").status_code == 401
    assert client.post("/api/payments/gateway/webhook", json={"event": "payment.captured"}).status_code in (
        400,
        401,
        403,
        503,
    )
