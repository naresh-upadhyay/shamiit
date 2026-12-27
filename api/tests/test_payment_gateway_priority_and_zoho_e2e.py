"""End-to-End & Unit Tests for Multi-Gateway Payment Priority, Auto-Failover & Zoho Payments."""

from __future__ import annotations

import hashlib
import hmac
import json
import os
import secrets
import sys
from pathlib import Path
from unittest.mock import AsyncMock, patch

from fastapi import HTTPException
from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services import payment_gateway_orchestrator as orchestrator  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _owner_headers(client: TestClient) -> dict[str, str]:
    email, password = owner_creds()
    r = client.post("/api/auth/login", json={"email": email, "password": password})
    assert r.status_code == 200, f"Owner login failed: {r.text}"
    tok = r.json().get("access_token") or (r.json().get("data") or {}).get("access_token")
    assert tok
    return {"Authorization": f"Bearer {tok}"}


def test_zoho_hmac_payment_and_webhook_signatures():
    signing_key = "test_zoho_signing_key_e2e_123456"
    pid = "pay_zoho_998877"
    sess_id = "20000000998877"
    valid_sig = hmac.new(
        signing_key.encode("utf-8"),
        f"{pid}|{sess_id}".encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()

    assert orchestrator.verify_zoho_payment_signature(
        payment_id=pid,
        payments_session_id=sess_id,
        signature=valid_sig,
        signing_key=signing_key,
    )
    assert not orchestrator.verify_zoho_payment_signature(
        payment_id=pid,
        payments_session_id=sess_id,
        signature="0" * 64,
        signing_key=signing_key,
    )

    body = json.dumps({"event_type": "payment.succeeded", "data": {"payment_id": pid}}).encode("utf-8")
    ts = "1798300123456"
    wh_sig = hmac.new(
        signing_key.encode("utf-8"),
        ts.encode("utf-8") + b"." + body,
        hashlib.sha256,
    ).hexdigest()
    assert orchestrator.verify_zoho_webhook_signature(
        raw_body=body,
        header_value=f"t={ts},v={wh_sig}",
        signing_key=signing_key,
    )
    assert not orchestrator.verify_zoho_webhook_signature(
        raw_body=body + b"tamper",
        header_value=f"t={ts},v={wh_sig}",
        signing_key=signing_key,
    )


def test_priority_failover_orchestrator_unit():
    import asyncio

    mock_overview = {
        "primary_provider": "RAZORPAY",
        "priority_order": ["RAZORPAY", "ZOHO_PAYMENTS"],
        "failover_enabled": True,
        "allow_customer_gateway_choice": True,
        "gateways": {
            "RAZORPAY": {"enabled": True, "mode": "test", "priority": 1},
            "ZOHO_PAYMENTS": {"enabled": True, "mode": "sandbox", "domain": "IN", "priority": 2},
        },
        "ordered_gateways": [],
    }

    async def _run_failover():
        with (
            patch.object(orchestrator, "get_gateway_runtime_overview", AsyncMock(return_value=mock_overview)),
            patch.object(
                orchestrator,
                "create_razorpay_order_session",
                AsyncMock(side_effect=HTTPException(status_code=503, detail="Razorpay down")),
            ),
            patch.object(
                orchestrator,
                "create_zoho_payment_session",
                AsyncMock(
                    return_value={
                        "provider": "ZOHO_PAYMENTS",
                        "payments_session_id": "2000000123456",
                        "account_id": "60102575114",
                        "api_key": "1003.mock",
                        "domain": "IN",
                        "is_sandbox": True,
                        "amount": "1499.00",
                        "amount_inr": 1499.0,
                        "currency": "INR",
                    }
                ),
            ),
        ):
            return await orchestrator.create_prioritized_checkout_session(
                amount_inr=1499.0,
                reference_id="INV-E2E-1",
                description="Priority Failover Check",
            )

    res = asyncio.run(_run_failover())
    assert res["provider"] == "ZOHO_PAYMENTS"
    assert res["failover_used"] is True
    assert res["payments_session_id"] == "2000000123456"

    async def _run_no_failover():
        no_fo = {**mock_overview, "failover_enabled": False}
        with (
            patch.object(orchestrator, "get_gateway_runtime_overview", AsyncMock(return_value=no_fo)),
            patch.object(
                orchestrator,
                "create_razorpay_order_session",
                AsyncMock(side_effect=HTTPException(status_code=503, detail="Razorpay down")),
            ),
        ):
            return await orchestrator.create_prioritized_checkout_session(
                amount_inr=1499.0,
                reference_id="INV-E2E-2",
                description="Fail Closed Check",
            )

    try:
        asyncio.run(_run_no_failover())
        raise AssertionError("Expected HTTPException when failover_enabled is False")
    except HTTPException as exc:
        assert exc.status_code == 503


def test_platform_config_priority_diagnostics_and_store_checkout_e2e():
    original_row = exec_one_sync(
        "SELECT value_json FROM public.platform_settings WHERE setting_key = 'payment_gateway' LIMIT 1;"
    )
    order_ref = None
    try:
        with TestClient(app) as client:
            hdr = _owner_headers(client)

            # 1. Overview & Diagnostics
            ov = client.get("/api/platform/config/payment_gateway/overview", headers=hdr)
            assert ov.status_code == 200, ov.text
            ov_data = ov.json()["data"]
            assert set(ov_data["priority_order"]) == {"RAZORPAY", "ZOHO_PAYMENTS"}

            diag = client.post("/api/platform/config/payment_gateway/test-connection", json={}, headers=hdr)
            assert diag.status_code == 200, diag.text
            diag_data = diag.json()["data"]
            step_titles = [s["step"] for s in diag_data["steps"]]
            assert any("Gateway Priority" in t for t in step_titles)
            assert any("Zoho" in t for t in step_titles)

            # 2. Switch Priority Order to ZOHO_PAYMENTS first and verify public endpoint reflects it
            updated_cfg = dict((original_row or {}).get("value_json") or {})
            updated_cfg["provider"] = "ZOHO_PAYMENTS"
            updated_cfg["priority_order"] = ["ZOHO_PAYMENTS", "RAZORPAY"]
            updated_cfg["allow_customer_gateway_choice"] = True
            put_res = client.put(
                "/api/platform/config/payment_gateway",
                json={"value_json": updated_cfg, "change_note": "E2E priority switch test"},
                headers=hdr,
            )
            assert put_res.status_code == 200, put_res.text

            pub_gw = client.get("/api/public/website/payment-gateways")
            assert pub_gw.status_code == 200, pub_gw.text
            pub_data = pub_gw.json()["data"]
            assert pub_data["priority_order"][0] == "ZOHO_PAYMENTS"

            # 3. Storefront checkout session + Zoho HMAC verification end-to-end
            prod_row = exec_one_sync(
                "SELECT sku FROM public.website_shop_items WHERE is_active = TRUE LIMIT 1;"
            )
            sku = (prod_row or {}).get("sku") or "edushamiit-enterprise"
            buyer_email = f"buyer-{secrets.token_hex(4)}@example.com"
            order_resp = client.post(
                "/api/public/website/shop-order",
                json={
                    "customer_name": "E2E Checkout Buyer",
                    "customer_email": buyer_email,
                    "customer_phone": "+919999988888",
                    "organization_name": "E2E School",
                    "billing_city": "Delhi",
                    "billing_country": "India",
                    "payment_method_pref": "Zoho Payments (UPI / Card / Net Banking)",
                    "items": [{"sku": sku, "quantity": 1}],
                },
            )
            assert order_resp.status_code in (200, 201), order_resp.text
            order_ref = order_resp.json()["data"]["order_ref"]

            with patch.object(
                orchestrator,
                "create_prioritized_checkout_session",
                AsyncMock(
                    return_value={
                        "provider": "ZOHO_PAYMENTS",
                        "payments_session_id": "2000000887766",
                        "account_id": "60102575114",
                        "api_key": "1003.sandbox",
                        "domain": "IN",
                        "is_sandbox": True,
                        "amount": "2499.00",
                        "amount_inr": 2499.0,
                        "currency": "INR",
                        "failover_used": False,
                        "priority_order": ["ZOHO_PAYMENTS", "RAZORPAY"],
                        "failover_enabled": True,
                    }
                ),
            ):
                co_res = client.post(
                    "/api/public/website/shop-order/create-checkout",
                    json={
                        "order_ref": order_ref,
                        "customer_email": buyer_email,
                        "gateway_provider": "ZOHO_PAYMENTS",
                    },
                )
            assert co_res.status_code == 200, co_res.text
            assert co_res.json()["data"]["provider"] == "ZOHO_PAYMENTS"

            # Verify fail-closed on forged Zoho signature
            bad_v = client.post(
                "/api/public/website/shop-order/verify-checkout",
                json={
                    "order_ref": order_ref,
                    "gateway_provider": "ZOHO_PAYMENTS",
                    "payments_session_id": "2000000887766",
                    "gateway_payment_id": "pay_zoho_e2e_bad",
                    "gateway_signature": "forged_signature",
                },
            )
            assert bad_v.status_code in (400, 502, 503)

            # Verify valid HMAC completion using mocked Zoho verification
            with patch.object(orchestrator, "verify_zoho_checkout_completion", AsyncMock(return_value=True)):
                good_v = client.post(
                    "/api/public/website/shop-order/verify-checkout",
                    json={
                        "order_ref": order_ref,
                        "gateway_provider": "ZOHO_PAYMENTS",
                        "payments_session_id": "2000000887766",
                        "gateway_payment_id": "pay_zoho_e2e_ok",
                        "gateway_signature": "mock_valid_sig",
                    },
                )
            assert good_v.status_code == 200, good_v.text
            assert good_v.json()["data"]["status"] == "paid"
            assert good_v.json()["data"]["payment_gateway"] == "ZOHO_PAYMENTS"
    finally:
        if order_ref:
            try:
                exec_sql_sync("DELETE FROM public.website_cart_orders WHERE order_ref = %s;", (order_ref,), fetch=False)
            except Exception:
                pass
        if original_row and original_row.get("value_json") is not None:
            try:
                exec_sql_sync(
                    "UPDATE public.platform_settings SET value_json = %s::jsonb WHERE setting_key = 'payment_gateway';",
                    (json.dumps(original_row["value_json"]),),
                    fetch=False,
                )
            except Exception:
                pass


def test_zoho_webhooks_fail_closed_on_invalid_signature():
    with TestClient(app) as client:
        for path in ("/api/platform/billing/webhooks/zoho", "/api/v1/partners/payments/webhook/zoho"):
            r = client.post(
                path,
                headers={"X-Zoho-Webhook-Signature": "t=1700000000,v=bad"},
                json={"event_type": "payment.succeeded", "data": {"payment_id": "p_bad"}},
            )
            assert r.status_code in (401, 503), f"{path} unexpected {r.status_code}: {r.text}"
