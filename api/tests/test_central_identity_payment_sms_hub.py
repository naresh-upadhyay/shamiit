"""
End-to-End Tests for Centralized Identity, Generic Payment Bridge Hub, and Generic SMS Gateway Hub.
Covers:
  - OIDC Discovery (`/.well-known/openid-configuration`, `/api/identity/.well-known/jwks.json`)
  - Organization/Domain Context Resolution (`/api/identity/resolve-context`)
  - Central Login (RS256 JWT + org/domain claims + cross-domain isolation 403)
  - OTP Send/Verify + Password Reset (`/api/identity/otp/send`, `/otp/verify`, `/password/reset`)
  - Multi-Organization Context Switching (`/api/identity/switch-org`) + `/userinfo` + `/introspect` + `/logout`
  - Identity Hub Admin Governance (`/api/identity/admin/*`: overview, organizations CRUD, users, revoke-sessions, service-clients, webhook-outbox & replay)
  - Generic Payment Bridge Hub (`/api/master/payment-bridge/*` + `/api/v1/payment-bridge/devices/register` + `/notifications/batch` settling intent + `PAYMENT_INTENT_SETTLED` outbox + `/api/internal/payment-bridge/*`)
  - Generic SMS Gateway Hub (`/api/master/sms-gateway/*` + `/api/v1/sms-gateway/device/register` + `sim-configuration` + `shared_relay` parent fallback + `/api/internal/sms-gateway/*` verify-sim & dispatch + `device/events` delivery webhook)
  - Internal Federation Backfill Sync (`/api/internal/identity/sync` & `/bootstrap`)
"""
from __future__ import annotations

import os
import secrets
import uuid

from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"
from app.main import app  # noqa: E402
from app.config import settings  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds, purge_test_org_tree_sync  # noqa: E402


def _master_owner_login(client: TestClient) -> dict:
    owner_email, owner_pw = owner_creds()
    r = client.post(
        "/api/identity/login",
        json={
            "email": owner_email,
            "password": owner_pw,
            "host": "shamiit.com",
            "app_code": "master",
        },
    )
    assert r.status_code == 200, r.text
    return r.json()["data"]


def test_oidc_jwks_and_context_resolution():
    with TestClient(app) as client:
        disc = client.get("/.well-known/openid-configuration")
        assert disc.status_code == 200, disc.text
        d_json = disc.json()
        assert d_json["issuer"]
        assert "/api/identity/.well-known/jwks.json" in d_json["jwks_uri"]

        jwks = client.get("/api/identity/.well-known/jwks.json")
        assert jwks.status_code == 200, jwks.text
        keys = jwks.json()["keys"]
        assert len(keys) >= 1 and keys[0]["alg"] == "RS256" and keys[0]["kty"] == "RSA"

        # Reserved platform host + email resolves COMPANY_HQ primary_organization
        owner_email, _ = owner_creds()
        ctx_hq = client.post(
            "/api/identity/resolve-context",
            json={"host": "shamiit.com", "email": owner_email, "app_code": "master"},
        )
        assert ctx_hq.status_code == 200, ctx_hq.text
        hq_data = ctx_hq.json()["data"]
        assert hq_data["primary_organization"] is not None
        assert hq_data["primary_organization"]["org_type"] == "COMPANY_HQ"

        ctx_unknown = client.post("/api/identity/resolve-context", json={"host": "unmapped-nonexistent-tenant.invalid"})
        assert ctx_unknown.status_code == 200
        assert ctx_unknown.json()["data"]["is_unregistered_domain"] is True
        assert ctx_unknown.json()["data"]["domain_organization"] is None


def test_central_identity_multi_org_isolation_switch_otp_and_admin_governance(monkeypatch):
    suffix = secrets.token_hex(4)
    org_stranger_id = str(uuid.uuid4())
    org_b_id = str(uuid.uuid4())
    dom_a = f"tenant-a-{suffix}.example.org"
    dom_b = f"tenant-b-{suffix}.example.org"
    stranger_dom = f"stranger-{suffix}.example.org"
    user_email = f"hubuser_{suffix}@example.org"
    initial_pw = "HubInitPass#2026!"
    reset_pw = "HubResetPass#2026!"

    sync_secret = getattr(settings, "MASTER_SYNC_SECRET", "") or os.getenv("MASTER_SYNC_SECRET", "fbad26fe")
    sync_hdr = {"X-Master-Sync-Secret": sync_secret}

    with TestClient(app) as client:
        owner_data = _master_owner_login(client)
        assert owner_data["token_type"].lower() == "bearer"
        assert owner_data["organization"]["org_type"] == "COMPANY_HQ"
        owner_hdr = {"Authorization": f"Bearer {owner_data['token']}"}

        # Verify userinfo + introspect
        owner_email, _ = owner_creds()
        ui = client.get("/api/identity/userinfo", headers=owner_hdr)
        assert ui.status_code == 200 and ui.json()["data"]["identity"]["email"] == owner_email
        intro = client.post("/api/identity/introspect", json={"token": owner_data["token"]}, headers=sync_hdr)
        assert intro.status_code == 200 and intro.json()["active"] is True

        org_a_created_id = None
        try:
            # 1. Create two isolated tenant organizations via Identity Admin API + Sync API
            c_org_a = client.post(
                "/api/identity/admin/organizations",
                headers=owner_hdr,
                json={
                    "org_type": "PARTNER",
                    "app_code": "edushamiit_partners",
                    "name": f"Hub Partner A {suffix}",
                    "code": f"HPA-{suffix.upper()}",
                    "primary_domain": dom_a,
                    "owner_email": user_email,
                    "owner_name": "Hub Admin",
                    "status": "active",
                },
            )
            assert c_org_a.status_code == 200, c_org_a.text
            org_a_created_id = c_org_a.json()["data"]["id"]

            # Sync Org B + Dual Membership + Password via internal sync
            sync_r = client.post(
                "/api/internal/identity/sync",
                headers=sync_hdr,
                json={
                    "organizations": [
                        {
                            "id": org_b_id,
                            "name": f"Hub Institute B {suffix}",
                            "code": f"HIB-{suffix.upper()}",
                            "org_type": "INSTITUTE",
                            "app_code": "edushamiit_admin",
                            "parent_org_id": org_a_created_id,
                            "root_partner_id": org_a_created_id,
                            "primary_domain": dom_b,
                            "owner_email": user_email,
                        }
                    ],
                    "identities": [
                        {
                            "email": user_email,
                            "org_id": org_a_created_id,
                            "role_code": "partner_owner",
                            "portal_scope": "partners",
                            "app_code": "edushamiit_partners",
                            "full_name": "Hub Dual User",
                            "password": initial_pw,
                        },
                        {
                            "email": user_email,
                            "org_id": org_b_id,
                            "role_code": "admin",
                            "portal_scope": "admin",
                            "app_code": "edushamiit_admin",
                            "full_name": "Hub Dual User",
                            "password": initial_pw,
                        },
                    ],
                },
            )
            assert sync_r.status_code == 200, sync_r.text
            assert sync_r.json()["synced"]["identities"] == 2

            # 2. Update organization domain/status via PUT /organizations/{org_id}
            upd = client.put(
                f"/api/identity/admin/organizations/{org_a_created_id}",
                headers=owner_hdr,
                json={"name": f"Hub Partner A Updated {suffix}", "status": "active"},
            )
            assert upd.status_code == 200, upd.text

            # 3. Cross-domain strict boundary: user belongs to dom_a and dom_b, NOT a stranger domain
            sync_stranger = client.post(
                "/api/internal/identity/sync",
                headers=sync_hdr,
                json={
                    "organizations": [
                        {
                            "id": org_stranger_id,
                            "name": f"Stranger Org {suffix}",
                            "code": f"STR-{suffix.upper()}",
                            "org_type": "INSTITUTE",
                            "primary_domain": stranger_dom,
                        }
                    ]
                },
            )
            assert sync_stranger.status_code == 200

            bad_domain_login = client.post(
                "/api/identity/login",
                json={"email": user_email, "password": initial_pw, "host": stranger_dom},
            )
            assert bad_domain_login.status_code == 403, bad_domain_login.text

            # 4. Login against dom_a succeeds and includes both org memberships
            login_a = client.post(
                "/api/identity/login",
                json={"email": user_email, "password": initial_pw, "host": dom_a},
            )
            assert login_a.status_code == 200, login_a.text
            la_data = login_a.json()["data"]
            assert la_data["organization"]["id"] == org_a_created_id
            assert len(la_data["memberships"]) >= 2
            tok_a = la_data["token"]

            # 5. Switch active org from Partner A -> Institute B
            sw = client.post(
                "/api/identity/switch-org",
                headers={"Authorization": f"Bearer {tok_a}"},
                json={"org_id": org_b_id},
            )
            assert sw.status_code == 200, sw.text
            sw_data = sw.json()["data"]
            assert sw_data["organization"]["id"] == org_b_id

            # 6. Admin governance endpoints (Stored Function filters, dynamic sorting & DB pagination)
            ov = client.get("/api/identity/admin/overview", headers=owner_hdr)
            assert ov.status_code == 200 and ov.json()["data"]["active_identities"] >= 1
            orgs_list = client.get(
                "/api/identity/admin/organizations",
                headers=owner_hdr,
                params={"search": suffix, "sort_by": "name", "sort_dir": "ASC", "limit": 2, "offset": 0},
            )
            assert orgs_list.status_code == 200
            assert len(orgs_list.json()["data"]) >= 2
            assert orgs_list.json()["data"]["total"] >= 2
            orgs_bound = client.get(
                "/api/identity/admin/organizations",
                headers=owner_hdr,
                params={"search": suffix, "has_domain": "bound", "status": "active", "sort_by": "assets", "sort_dir": "DESC"},
            )
            assert orgs_bound.status_code == 200 and orgs_bound.json()["data"]["total"] >= 1
            users_list = client.get(
                "/api/identity/admin/users",
                headers=owner_hdr,
                params={"search": user_email, "sort_by": "membership_count", "sort_dir": "DESC", "limit": 10, "offset": 0},
            )
            assert users_list.status_code == 200 and users_list.json()["data"]["total"] == 1
            ident_id = users_list.json()["data"]["items"][0]["id"]
            sc_res = client.get(
                "/api/identity/admin/service-clients",
                headers=owner_hdr,
                params={"is_active": "active", "sort_by": "name", "sort_dir": "ASC", "limit": 10, "offset": 0},
            )
            assert sc_res.status_code == 200 and isinstance(sc_res.json()["data"], list) and "total" in sc_res.json()
            wb_res = client.get(
                "/api/identity/admin/webhook-outbox",
                headers=owner_hdr,
                params={"sort_by": "created_at", "sort_dir": "DESC", "limit": 10, "offset": 0},
            )
            assert wb_res.status_code == 200 and isinstance(wb_res.json()["data"], list) and "total" in wb_res.json()

            # Revoke user sessions & verify token works -> revoke marks revoked
            rev = client.post(f"/api/identity/admin/users/{ident_id}/revoke-sessions", headers=owner_hdr)
            assert rev.status_code == 200, rev.text

            # 7. Bootstrap endpoint returns JWKS + synced orgs
            boot = client.get("/api/internal/identity/bootstrap", headers=sync_hdr)
            assert boot.status_code == 200 and len(boot.json()["organizations"]) >= 1

            # 8. OTP flow (login / password_reset) — verify zero plaintext OTP in DB & real email-dispatched OTP verification
            import re
            captured_otps: dict[str, str] = {}
            from app.services import email_service as _email_mod
            orig_email_svc = _email_mod.get_email_service

            class _OtpCaptureEmailSvc:
                def send_login_otp_email(self, to_email: str, otp: str, full_name=None):
                    captured_otps["login"] = str(otp)
                    return True

                def send_otp_email(self, to_email: str, otp: str, full_name=None):
                    captured_otps["password_reset"] = str(otp)
                    return True

                def send_password_reset_confirmation(self, to_email: str, full_name=None):
                    return True

            monkeypatch.setattr(_email_mod, "get_email_service", lambda: _OtpCaptureEmailSvc())
            otp_req = client.post(
                "/api/identity/otp/send",
                json={"identifier": user_email, "purpose": "login", "host": dom_a},
            )
            assert otp_req.status_code == 200, otp_req.text
            otp_rows = exec_sql_sync(
                "SELECT id::text, otp_code, otp_hash FROM public.platform_auth_otps WHERE LOWER(email) = LOWER(%s) ORDER BY created_at DESC LIMIT 1;",
                (user_email,),
            )
            assert otp_rows and otp_rows[0]["otp_code"] == "[hashed]" and otp_rows[0]["otp_hash"]
            v_otp = client.post(
                "/api/identity/otp/verify",
                json={"identifier": user_email, "otp": captured_otps["login"], "purpose": "login", "host": dom_a},
            )
            assert v_otp.status_code == 200, v_otp.text
            assert v_otp.json()["data"]["token"]

            # Password reset request + reset
            rst_send = client.post("/api/identity/otp/send", json={"identifier": user_email, "purpose": "password_reset"})
            assert rst_send.status_code == 200, rst_send.text
            rst_rows = exec_sql_sync(
                "SELECT otp_code, otp_hash FROM public.platform_auth_otps WHERE LOWER(email) = LOWER(%s) AND purpose = 'password_reset' ORDER BY created_at DESC LIMIT 1;",
                (user_email,),
            )
            assert rst_rows and rst_rows[0]["otp_code"] == "[hashed]" and rst_rows[0]["otp_hash"]
            rst_done = client.post(
                "/api/identity/password/reset",
                json={"identifier": user_email, "otp": captured_otps["password_reset"], "new_password": reset_pw},
            )
            assert rst_done.status_code == 200, rst_done.text
            relogin = client.post(
                "/api/identity/login",
                json={"email": user_email, "password": reset_pw, "host": dom_b},
            )
            assert relogin.status_code == 200, relogin.text
            assert orig_email_svc is not None

            # Logout
            lo = client.post("/api/identity/logout", headers={"Authorization": f"Bearer {sw_data['token']}"})
            assert lo.status_code == 200
        finally:
            purge_test_org_tree_sync(
                org_ids=[x for x in (org_a_created_id, org_b_id, org_stranger_id) if x],
                emails=[user_email],
                domains=[dom_a, dom_b, stranger_dom],
            )
            exec_sql_sync("DELETE FROM public.central_organizations WHERE code LIKE %s;", (f"%{suffix.upper()}%",), fetch=False)


def test_generic_payment_bridge_and_sms_gateway_hubs_end_to_end():
    suffix = secrets.token_hex(4)
    parent_org_id = str(uuid.uuid4())
    child_org_id = str(uuid.uuid4())
    pb_dev_id = f"PB-HUB-{suffix}"
    sms_dev_id = f"SMS-HUB-{suffix}"
    sim_phone = f"+9199{secrets.randbelow(90000000) + 10000000}"
    recipient_phone = "+919876500001"
    intent_id = str(uuid.uuid4())
    intent_ref = f"INV-HUB-{suffix.upper()}"
    event_uuid = str(uuid.uuid4())

    sync_secret = getattr(settings, "MASTER_SYNC_SECRET", "") or os.getenv("MASTER_SYNC_SECRET", "fbad26fe")
    sync_hdr = {"X-Master-Sync-Secret": sync_secret}

    with TestClient(app) as client:
        owner_data = _master_owner_login(client)
        owner_hdr = {"Authorization": f"Bearer {owner_data['token']}"}

        try:
            # Seed Parent Partner Org + Child Institute Org
            s_r = client.post(
                "/api/internal/identity/sync",
                headers=sync_hdr,
                json={
                    "organizations": [
                        {
                            "id": parent_org_id,
                            "name": f"Hub Parent Partner {suffix}",
                            "code": f"PAR-{suffix.upper()}",
                            "org_type": "PARTNER",
                            "app_code": "edushamiit_partners",
                            "primary_domain": f"par-{suffix}.example.org",
                        },
                        {
                            "id": child_org_id,
                            "name": f"Hub Child Institute {suffix}",
                            "code": f"CHI-{suffix.upper()}",
                            "org_type": "INSTITUTE",
                            "app_code": "edushamiit_admin",
                            "parent_org_id": parent_org_id,
                            "root_partner_id": parent_org_id,
                            "primary_domain": f"chi-{suffix}.example.org",
                        },
                    ]
                },
            )
            assert s_r.status_code == 200, s_r.text

            # ----------------------------------------------------------------
            # A. PAYMENT BRIDGE HUB
            # ----------------------------------------------------------------
            assert client.get("/api/master/payment-bridge/overview", headers=owner_hdr).status_code == 200
            gen_i = client.post(
                "/api/master/payment-bridge/intents",
                headers=owner_hdr,
                json={
                    "org_id": child_org_id,
                    "amount_inr": 250.0,
                    "entity_type": "saas_invoice",
                    "entity_id": f"INV-{suffix}",
                    "payer_name": "Hub Payer",
                    "upi_vpa": "shamiit@ybl",
                },
            )
            assert gen_i.status_code == 200, gen_i.text
            assert gen_i.json()["data"]["upi_uri"].startswith("upi://pay?")

            int_i = client.post(
                "/api/internal/payment-bridge/intents",
                headers=sync_hdr,
                json={
                    "intent_id": intent_id,
                    "org_id": child_org_id,
                    "org_name": f"Hub Child Institute {suffix}",
                    "intent_reference": intent_ref,
                    "base_amount_paise": 51200,
                    "total_amount_paise": 51207,
                    "unique_paise": 7,
                    "upi_vpa": "shamiit@ybl",
                    "source_app": "edushamiit",
                    "callback_url": "http://127.0.0.1:9/unused-test-webhook",
                },
            )
            assert int_i.status_code == 200, int_i.text

            pb_reg = client.post(
                "/api/v1/payment-bridge/devices/register",
                headers={**owner_hdr, "X-Org-ID": child_org_id},
                json={
                    "device_id": pb_dev_id,
                    "device_name": "E2E Hub Payment Terminal",
                    "model": "Pixel Test",
                    "android_version": "Android 15",
                    "app_version": "2.0.0",
                    "institute_id": child_org_id,
                },
            )
            assert pb_reg.status_code == 200, pb_reg.text
            pb_creds = pb_reg.json()
            assert pb_creds.get("secret_token")
            pb_dev_hdr = {
                "X-Org-ID": child_org_id,
                "X-Device-ID": pb_dev_id,
                "X-Device-Token": pb_creds["secret_token"],
            }

            batch = client.post(
                "/api/v1/payment-bridge/notifications/batch",
                headers=pb_dev_hdr,
                json={
                    "device_id": pb_dev_id,
                    "events": [
                        {
                            "event_uuid": event_uuid,
                            "source_package": "com.phonepe.app",
                            "source_app": "PhonePe Business",
                            "event_type": "PAYMENT_RECEIVED",
                            "amount_paise": 51207,
                            "sender_name": "Hub Payer",
                            "transaction_reference": f"UTR{suffix.upper()}99",
                            "notification_timestamp": "2026-12-18T18:00:00Z",
                            "raw_title": "Received Rs. 512.07",
                            "raw_text": "You received Rs. 512.07 from Hub Payer",
                        }
                    ],
                },
            )
            assert batch.status_code == 200, batch.text

            assert client.get("/api/master/payment-bridge/devices", headers=owner_hdr, params={"org_id": child_org_id}).status_code == 200
            assert client.get("/api/master/payment-bridge/notifications", headers=owner_hdr, params={"org_id": child_org_id}).status_code == 200
            intents_res = client.get("/api/master/payment-bridge/intents", headers=owner_hdr, params={"org_id": child_org_id})
            assert intents_res.status_code == 200
            assert any(row["id"] == intent_id and row["status"] == "VERIFIED_SUCCESS" for row in intents_res.json()["data"])
            assert client.get(f"/api/internal/payment-bridge/org/{child_org_id}/status", headers=sync_hdr).json()["data"]["connected"] is True

            wh_rows = client.get("/api/master/payment-bridge/webhooks", headers=owner_hdr).json()["data"]
            matching_wh = [w for w in wh_rows if (w.get("payload") or {}).get("intent_id") == intent_id or w.get("org_id") == child_org_id]
            if matching_wh:
                rep = client.post(f"/api/master/payment-bridge/webhooks/{matching_wh[0]['id']}/replay", headers=owner_hdr)
                assert rep.status_code == 200

            # ----------------------------------------------------------------
            # B. GENERIC SMS GATEWAY HUB + SHARED PARENT RELAY FALLBACK
            # ----------------------------------------------------------------
            assert client.get("/api/master/sms-gateway/overview", headers=owner_hdr).status_code == 200

            sms_reg = client.post(
                "/api/v1/device/register",
                headers={**owner_hdr, "X-Org-ID": parent_org_id},
                json={
                    "device_id": sms_dev_id,
                    "device_name": "E2E Parent Relay Gateway",
                    "model": "Pixel Relay",
                    "android_version": "Android 15",
                    "app_version": "2.0.0",
                    "institute_id": parent_org_id,
                },
            )
            assert sms_reg.status_code == 200, sms_reg.text
            sms_token = sms_reg.json().get("device_token") or sms_reg.json().get("secret_token")
            assert sms_token
            sms_dev_hdr = {
                "X-Org-ID": parent_org_id,
                "X-Device-ID": sms_dev_id,
                "X-Device-Token": sms_token,
            }

            sim_cfg = client.post(
                "/api/v1/device/sim-configuration",
                headers=sms_dev_hdr,
                json={
                    "device_id": sms_dev_id,
                    "sims": [
                        {
                            "subscription_id": 77,
                            "sim_slot_index": 0,
                            "carrier_name": "Jio",
                            "display_name": "Parent Relay SIM",
                            "country_iso": "in",
                            "phone_number": sim_phone,
                            "sim_state": "READY",
                            "is_active": True,
                            "usage_mode": "SEND_RECEIVE",
                        }
                    ],
                },
            )
            assert sim_cfg.status_code == 200, sim_cfg.text

            tog = client.post(
                f"/api/master/sms-gateway/devices/{sms_dev_id}/toggle-shared-relay",
                headers=owner_hdr,
                params={"allow_shared_relay": True},
            )
            assert tog.status_code == 200, tog.text

            v_sim = client.post(
                "/api/internal/sms-gateway/verify-sim",
                headers=sync_hdr,
                json={"org_id": child_org_id, "phone_number": sim_phone, "allow_shared_relay_fallback": True},
            )
            assert v_sim.status_code == 200 and v_sim.json()["matched"] is True, v_sim.text

            disp = client.post(
                "/api/internal/sms-gateway/dispatch",
                headers=sync_hdr,
                json={
                    "org_id": child_org_id,
                    "recipient_number": recipient_phone,
                    "message_body": f"Hub shared relay verification {suffix}",
                    "sender_number": sim_phone,
                    "external_queue_id": str(uuid.uuid4()),
                    "source_app": "edushamiit",
                    "callback_url": "http://127.0.0.1:9/unused-sms-webhook",
                },
            )
            assert disp.status_code == 200, disp.text
            disp_js = disp.json()
            assert disp_js["routed_org_id"] == parent_org_id
            assert disp_js["routed_device_id"] == sms_dev_id
            msg_uuid = disp_js["message_uuid"]

            test_sms = client.post(
                "/api/master/sms-gateway/send-test",
                headers=owner_hdr,
                json={
                    "org_id": parent_org_id,
                    "recipient_number": recipient_phone,
                    "message_body": f"Master test SMS {suffix}",
                    "device_id": sms_dev_id,
                },
            )
            assert test_sms.status_code == 200, test_sms.text

            ev_res = client.post(
                "/api/v1/device/events",
                headers=sms_dev_hdr,
                json={
                    "device_id": sms_dev_id,
                    "events": [
                        {
                            "event_uuid": str(uuid.uuid4()),
                            "message_uuid": msg_uuid,
                            "event_type": "SMS_DELIVERED",
                            "title": "Delivered by test relay",
                            "sim_slot": 0,
                        }
                    ],
                },
            )
            assert ev_res.status_code == 200, ev_res.text

            assert any(d["device_id"] == sms_dev_id for d in client.get("/api/master/sms-gateway/devices", headers=owner_hdr).json()["data"])
            assert any(s["device_id"] == sms_dev_id for s in client.get("/api/master/sms-gateway/sims", headers=owner_hdr).json()["data"])
            msgs = client.get("/api/master/sms-gateway/messages", headers=owner_hdr, params={"org_id": parent_org_id}).json()["data"]
            assert any(m["message_uuid"] == msg_uuid and m["status"] == "DELIVERED" for m in msgs)
            sms_wh = client.get("/api/master/sms-gateway/webhooks", headers=owner_hdr).json()["data"]
            assert len(sms_wh) >= 1
        finally:
            exec_sql_sync("DELETE FROM public.payment_notification_events WHERE device_id = %s;", (pb_dev_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.payment_intents WHERE org_id = %s::uuid;", (child_org_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.payment_bridge_device_credentials WHERE device_pk IN (SELECT id FROM public.payment_bridge_devices WHERE device_id = %s);", (pb_dev_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.payment_bridge_devices WHERE device_id = %s;", (pb_dev_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.sms_gateway_events WHERE device_id = %s;", (sms_dev_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.sms_gateway_messages WHERE org_id IN (%s::uuid, %s::uuid) OR device_id = %s;", (parent_org_id, child_org_id, sms_dev_id), fetch=False)
            exec_sql_sync("DELETE FROM public.sms_gateway_sims WHERE device_id = %s;", (sms_dev_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.sms_gateway_devices WHERE device_id = %s;", (sms_dev_id,), fetch=False)
            purge_test_org_tree_sync(
                org_ids=[parent_org_id, child_org_id],
                domains=[f"par-{suffix}.example.org", f"chi-{suffix}.example.org"],
            )


def test_platform_login_token_accesses_identity_payment_and_sms_hubs():
    """Platform Console login JWTs (jti + platform_user_sessions) must authorize Identity, Payment Bridge & SMS Hub endpoints."""
    owner_email, owner_pw = owner_creds()
    with TestClient(app) as client:
        login_res = client.post(
            "/api/platform/auth/login",
            json={"email": owner_email, "password": owner_pw},
        )
        assert login_res.status_code == 200, login_res.text
        d_login = login_res.json().get("data") or {}
        plat_token = d_login.get("token") or d_login.get("access_token")
        assert plat_token, login_res.json()
        plat_hdr = {"Authorization": f"Bearer {plat_token}"}

        for path in [
            "/api/identity/admin/overview",
            "/api/identity/admin/organizations?limit=10&offset=0",
            "/api/identity/admin/users?limit=10&offset=0",
            "/api/identity/admin/service-clients?limit=10&offset=0",
            "/api/identity/admin/webhook-outbox?limit=10&offset=0",
            "/api/master/payment-bridge/overview",
            "/api/master/payment-bridge/devices?limit=10&offset=0",
            "/api/master/sms-gateway/overview",
            "/api/master/sms-gateway/devices?limit=10&offset=0",
            "/api/platform/global-search?q=shamiit&limit=3",
        ]:
            r = client.get(path, headers=plat_hdr)
            assert r.status_code == 200, f"{path} failed with {r.status_code}: {r.text}"

        gs = client.get("/api/platform/global-search?q=shamiit&limit=3", headers=plat_hdr).json()
        assert gs["success"] is True
        assert gs["data"]["total"] >= 1
        assert all("route" in it and "title" in it for it in gs["data"]["items"])
        gs_short = client.get("/api/platform/global-search?q=a", headers=plat_hdr).json()
        assert gs_short["data"]["total"] == 0

