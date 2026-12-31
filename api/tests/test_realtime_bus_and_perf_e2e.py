import base64
import hashlib
import json
import os
import uuid

import jwt
import pytest
from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"
from app.main import app  # noqa: E402
from app.services.realtime_bus import publish_topic_event, publish_user_event  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _owner_login(client: TestClient) -> dict:
    em, pw = owner_creds()
    r = client.post("/api/auth/login", json={"email": em, "password": pw})
    assert r.status_code == 200, r.text
    return r.json()["data"]


def test_ws_events_auth_topic_isolation_and_push_e2e():
    with TestClient(app) as client:
        # Unauthenticated WS must close with 4401
        with pytest.raises(Exception):
            with client.websocket_connect("/api/ws/events") as ws:
                ws.receive_json()

        data = _owner_login(client)
        token = data["access_token"]
        user_id = str(data["user"]["id"])

        with client.websocket_connect(f"/api/ws/events?token={token}") as ws:
            conn = ws.receive_json()
            assert conn["type"] == "connected"
            assert f"user:{user_id}" in conn["topics"]

            ws.send_json({"type": "ping"})
            pong = ws.receive_json()
            assert pong["type"] == "pong"

            # Authorized platform topic + cross-user topic (must NOT be added)
            forbidden_user = f"user:{uuid.uuid4()}"
            ws.send_json({"type": "subscribe", "topics": ["infra:stats", forbidden_user]})
            sub = ws.receive_json()
            assert sub["type"] == "subscribed"
            assert "infra:stats" in sub["topics"]
            assert forbidden_user not in sub["topics"]

            # Deliver real-time push event via bus on TestClient's AnyIO portal loop
            client.portal.call(publish_user_event, [user_id], "notification.created", {"title": "E2E Alert"})
            ev = ws.receive_json()
            assert ev["type"] == "notification.created"
            assert ev["payload"]["title"] == "E2E Alert"

            client.portal.call(publish_topic_event, "infra:stats", "infra.updated", {"data": {"ok": True}})
            ev2 = ws.receive_json()
            assert ev2["type"] == "infra.updated"
            assert ev2["payload"]["data"]["ok"] is True


def test_live_class_heartbeat_missing_or_invalid_never_500s():
    with TestClient(app) as client:
        data = _owner_login(client)
        headers = {"Authorization": f"Bearer {data['access_token']}"}

        for bad_id in (str(uuid.uuid4()), "not-a-valid-uuid"):
            r = client.post(f"/api/live-classes/{bad_id}/heartbeat", json={}, headers=headers)
            assert r.status_code == 200, f"Unexpected status {r.status_code} for {bad_id}: {r.text}"
            body = r.json()
            assert body.get("session_ended") is True


def test_livekit_webhook_signature_and_event_handling(monkeypatch):
    secret = "e2e-livekit-test-secret-0123456789abcdef"
    payload = {"event": "participant_left", "room": {"name": str(uuid.uuid4())}, "participant": {"identity": str(uuid.uuid4())}}
    raw = json.dumps(payload).encode("utf-8")
    digest = base64.b64encode(hashlib.sha256(raw).digest()).decode("ascii")
    signed_tok = jwt.encode({"iss": "e2e", "sha256": digest}, secret, algorithm="HS256")

    with TestClient(app) as client:
        monkeypatch.delenv("TESTING", raising=False)
        monkeypatch.setenv("LIVEKIT_API_SECRET", secret)

        # Missing auth fails closed (401)
        unauth = client.post("/api/webhooks/livekit", content=raw, headers={"Content-Type": "application/json"})
        assert unauth.status_code == 401

        # Tampered checksum fails closed (401)
        bad_tok = jwt.encode({"iss": "e2e", "sha256": "invalid"}, secret, algorithm="HS256")
        bad = client.post(
            "/api/webhooks/livekit",
            content=raw,
            headers={"Content-Type": "application/json", "Authorization": f"Bearer {bad_tok}"},
        )
        assert bad.status_code == 401

        # Valid signed webhook succeeds
        ok = client.post(
            "/api/webhooks/livekit",
            content=raw,
            headers={"Content-Type": "application/json", "Authorization": f"Bearer {signed_tok}"},
        )
        assert ok.status_code == 200, ok.text
        assert ok.json().get("success") is True


def test_recruitment_bootstrap_seo_304_and_infra_stats_e2e():
    with TestClient(app) as client:
        data = _owner_login(client)
        headers = {"Authorization": f"Bearer {data['access_token']}"}

        boot = client.get("/api/recruitment/bootstrap", headers=headers)
        assert boot.status_code == 200, boot.text
        bdata = boot.json()["data"]
        for key in ("stats", "pipeline", "analytics", "jobs", "candidates", "interviews"):
            assert key in bdata, f"Missing bootstrap key {key}"

        seo1 = client.get("/api/public/website/seo-render?path=/")
        assert seo1.status_code == 200, seo1.text
        etag = seo1.headers.get("etag")
        assert etag, "Expected ETag header on seo-render"
        assert "s-maxage=86400" in seo1.headers.get("cache-control", "")

        seo2 = client.get("/api/public/website/seo-render?path=/", headers={"If-None-Match": etag})
        assert seo2.status_code == 304

        infra = client.get("/api/platform/compat/admin-institutes/infra/stats", headers=headers)
        assert infra.status_code == 200, infra.text
        assert infra.json().get("success") is True
