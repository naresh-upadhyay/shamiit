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
