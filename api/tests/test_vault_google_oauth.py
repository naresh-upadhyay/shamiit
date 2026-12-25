"""Unit & integration tests for Vault-backed Google OAuth 2.0 flow."""

import sys
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

from app.main import app  # noqa: E402
from app.services import mfa_sync_service, supabase_client  # noqa: E402


def test_normalize_vault_secret_map_google_aliases():
    resolved = supabase_client._normalize_vault_secret_map([
        ("2026-12-24T00:00:00Z", "GOOGLE_CLIENT_ID", "12345.apps.googleusercontent.com"),
        ("2026-12-24T00:00:00Z", "GOOGLE_CLIENT_SECRET", "GOCSPX-test-secret"),
    ])
    assert resolved["GOOGLE_CLIENT_ID"] == "12345.apps.googleusercontent.com"
    assert resolved["GOTRUE_EXTERNAL_GOOGLE_CLIENT_ID"] == "12345.apps.googleusercontent.com"
    assert resolved["GOOGLE_CLIENT_SECRET"] == "GOCSPX-test-secret"
    assert resolved["GOTRUE_EXTERNAL_GOOGLE_CLIENT_SECRET"] == "GOCSPX-test-secret"


def test_vault_oauth_providers_start_callback_and_open_redirect_guard(monkeypatch):
    monkeypatch.setattr(
        supabase_client,
        "load_active_vault_secrets_sync",
        lambda: {
            "GOOGLE_CLIENT_ID": "test-cid.apps.googleusercontent.com",
            "GOOGLE_CLIENT_SECRET": "GOCSPX-dummy-secret",
        },
    )

    with TestClient(app) as client:
        # 1. Provider status reports vault_oauth2 enabled dynamically & never leaks client_secret
        r = client.get("/api/auth/oauth/providers")
        assert r.status_code == 200
        g = r.json()["data"]["google"]
        assert g["enabled"] is True
        assert g["mode"] == "vault_oauth2"
        assert g["client_id"] == "test-cid.apps.googleusercontent.com"
        assert "client_secret" not in g
        assert g["authorize_url"] == "/api/auth/oauth/google/start"

        # 2. /start rejects open-redirect target and redirects to Google OAuth
        start = client.get(
            "/api/auth/oauth/google/start?redirect_to=https://evil.example/steal",
            headers={"X-Forwarded-Proto": "https", "Host": "shamiit.com"},
            follow_redirects=False,
        )
        assert start.status_code == 302
        loc = urlparse(start.headers["location"])
        assert loc.netloc == "accounts.google.com"
        qs = parse_qs(loc.query)
        assert qs["client_id"] == ["test-cid.apps.googleusercontent.com"]
        assert qs["redirect_uri"] == ["https://shamiit.com/api/auth/oauth/google/callback"]
        state_token = qs["state"][0]
        state_payload = mfa_sync_service.verify_google_oauth_state(state_token)
        assert state_payload["redirect_to"] == "https://shamiit.com/login"

        # 3. /callback exchanges code via mocked Google call & hands off fragment ticket
        async def fake_exchange(**kwargs):
            assert kwargs["code"] == "fake-auth-code"
            assert kwargs["client_id"] == "test-cid.apps.googleusercontent.com"
            assert kwargs["client_secret"] == "GOCSPX-dummy-secret"
            return {
                "email": "owner@shamiit.com",
                "full_name": "Test Owner",
                "google_sub": "sub-123",
                "avatar_url": None,
                "provider": "google",
            }

        monkeypatch.setattr(mfa_sync_service, "exchange_google_auth_code", fake_exchange)
        cb = client.get(
            f"/api/auth/oauth/google/callback?code=fake-auth-code&state={state_token}",
            headers={"X-Forwarded-Proto": "https", "Host": "shamiit.com"},
            follow_redirects=False,
        )
        assert cb.status_code == 302
        cb_loc = urlparse(cb.headers["location"])
        assert cb_loc.scheme == "https"
        assert cb_loc.netloc == "shamiit.com"
        assert cb_loc.path == "/login"
        frag = parse_qs(cb_loc.fragment)
        ticket = frag["oauth_ticket"][0]
        assert frag["provider"] == ["google"]

        # 4. Ticket verifies cleanly server-side (direct + via /api/identity/oauth/google/verify-ticket single-use endpoint)
        v_resp = client.post("/api/identity/oauth/google/verify-ticket", json={"oauth_ticket": ticket})
        assert v_resp.status_code == 200
        assert v_resp.json()["data"]["email"] == "owner@shamiit.com"

        # Replay of the same ticket fails closed (401)
        replay_resp = client.post("/api/identity/oauth/google/verify-ticket", json={"oauth_ticket": ticket})
        assert replay_resp.status_code == 401

        # Dynamically onboarded partner/institute custom domains redirect back cleanly while GCP redirect_uri stays https://shamiit.com
        from app.services import central_identity_service
        async def fake_central_domain(host):
            if host == "dynamic-partner.offcampuscareer.com":
                return {
                    "org_id": "11111111-1111-1111-1111-111111111111",
                    "domain": host,
                    "is_active": True,
                    "org_status": "active",
                }
            return None
        monkeypatch.setattr(central_identity_service, "resolve_domain_org", fake_central_domain)
        dyn_start = client.get(
            "/api/auth/oauth/google/start?redirect_to=https://dynamic-partner.offcampuscareer.com/login&app=partners",
            headers={"X-Forwarded-Proto": "https", "Host": "master.shamiit.com"},
            follow_redirects=False,
        )
        assert dyn_start.status_code == 302
        dyn_qs = parse_qs(urlparse(dyn_start.headers["location"]).query)
        assert dyn_qs["redirect_uri"] == ["https://shamiit.com/api/auth/oauth/google/callback"]
        assert mfa_sync_service.verify_google_oauth_state(dyn_qs["state"][0])["redirect_to"] == "https://dynamic-partner.offcampuscareer.com/login"

        # 5. Tampered ticket fails closed (401)
        bad = client.post(
            "/api/auth/oauth/google/exchange",
            json={"oauth_ticket": ticket + "tampered"},
        )
        assert bad.status_code == 401

        # 6. Native deep links (Android/iOS/Desktop) accepted & receive query-param ticket
        for native_uri in (
            "shamiit-master://oauth-callback",
            "shamiit-partners://oauth-callback",
            "shamiit-admin://oauth-callback",
            "shamiit-payment-bridge://oauth-callback",
            "shamiit-sms-gateway://oauth-callback",
        ):
            ns = client.get(
                f"/api/auth/oauth/google/start?redirect_to={native_uri}",
                headers={"X-Forwarded-Proto": "https", "Host": "shamiit.com"},
                follow_redirects=False,
            )
            assert ns.status_code == 302
            n_state = parse_qs(urlparse(ns.headers["location"]).query)["state"][0]
            assert mfa_sync_service.verify_google_oauth_state(n_state)["redirect_to"] == native_uri
            ncb = client.get(
                f"/api/auth/oauth/google/callback?code=fake-auth-code&state={n_state}",
                headers={"X-Forwarded-Proto": "https", "Host": "shamiit.com"},
                follow_redirects=False,
            )
            assert ncb.status_code == 302
            assert ncb.headers["location"].startswith(f"{native_uri}?oauth_ticket=")
            assert "&provider=google" in ncb.headers["location"]

        # 7. Unregistered custom schemes rejected cleanly (either 403 WAF block or safe fallback)
        for bad_scheme in ("evilapp://steal", "javascript:alert(1)"):
            bs = client.get(
                f"/api/auth/oauth/google/start?redirect_to={bad_scheme}",
                headers={"X-Forwarded-Proto": "https", "Host": "shamiit.com"},
                follow_redirects=False,
            )
            if bs.status_code == 403:
                continue
            assert bs.status_code == 302
            b_state = parse_qs(urlparse(bs.headers["location"]).query)["state"][0]
            assert mfa_sync_service.verify_google_oauth_state(b_state)["redirect_to"] == "https://shamiit.com/login"
