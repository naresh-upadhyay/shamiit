"""Unit & E2E tests for International Partner Onboarding, Portal-Only Gateway
Enforcement, Dynamic Exact-Amount QR, Net Banking Bank Selection, and Polling."""

import hashlib
import hmac
import os
import secrets
import sys
from pathlib import Path
from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services import payment_gateway_orchestrator as orchestrator  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402


def _cleanup_app(app_id: str, partner_id: str | None = None):
    if partner_id:
        exec_sql_sync("DELETE FROM public.partner_invitations WHERE partner_id = %s::uuid;", (partner_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.partner_invoices WHERE partner_id = %s::uuid;", (partner_id,), fetch=False)
    exec_sql_sync("DELETE FROM public.partner_payment_events WHERE payment_id IN (SELECT id FROM public.partner_payments WHERE application_id = %s::uuid);", (app_id,), fetch=False)
    exec_sql_sync("DELETE FROM public.partner_payments WHERE application_id = %s::uuid;", (app_id,), fetch=False)
    exec_sql_sync("DELETE FROM public.partner_kyc_records WHERE application_id = %s::uuid;", (app_id,), fetch=False)
    exec_sql_sync("DELETE FROM public.partner_status_history WHERE application_id = %s::uuid;", (app_id,), fetch=False)
    exec_sql_sync("DELETE FROM public.partner_applications WHERE id = %s::uuid;", (app_id,), fetch=False)
    if partner_id:
        exec_sql_sync("DELETE FROM public.master_partners WHERE id = %s::uuid;", (partner_id,), fetch=False)


def test_public_lookups_include_countries_banks_and_portal_lock():
    with TestClient(app) as client:
        res = client.get("/api/v1/partners/public/program")
        assert res.status_code == 200, res.text
        data = res.json()["data"]
        lookups = data["lookups"]
        countries = [c["label"] for c in lookups["PARTNER_COUNTRY"]]
        assert "India" in countries
        assert "United States" in countries
        assert "United Arab Emirates" in countries

        banks = [b["code"] for b in lookups["NETBANKING_BANK"]]
        assert "HDFC" in banks and "ICIC" in banks and "SBIN" in banks

        id_types = [i["code"] for i in lookups["INTERNATIONAL_ID_TYPE"]]
        assert "Passport" in id_types

        # Partner checkout never permits customer gateway override
        assert data["support"]["payment_gateways"]["allow_customer_gateway_choice"] is False


def test_international_onboarding_and_portal_locked_payment_methods_e2e():
    orig_gw_row = exec_one_sync(
        "SELECT value_json FROM public.platform_settings WHERE setting_key = 'payment_gateway' LIMIT 1;"
    )
    app_id = None
    partner_id = None
    suffix = secrets.token_hex(4)

    try:
        with TestClient(app) as client:
            # 1. Insert verified email challenge via DB hash and create verified draft
            email_intl = f"intl_{suffix}@example.com"
            ver_tok = f"ver_{suffix}"
            from app.routers.partner_onboarding import _hash_secret
            exec_sql_sync(
                """
                INSERT INTO public.partner_email_verification_challenges
                    (email, otp_hash, status, verification_token_hash, expires_at, verified_at)
                VALUES (%s, %s, 'verified', %s, NOW() + INTERVAL '1 hour', NOW());
                """,
                (email_intl, _hash_secret("482913"), _hash_secret(ver_tok)),
                fetch=False,
            )
            cr = client.post(
                "/api/v1/partners/applications",
                json={
                    "registration_type": "individual",
                    "email": email_intl,
                    "email_verification_token": ver_tok,
                },
            )
            assert cr.status_code == 200, cr.text
            app_id = cr.json()["data"]["id"]
            tok = cr.json()["data"]["resume_token"]
            hdr = {"X-Onboarding-Token": tok}

            # 3. Save International Step 1 (United States, Passport, EIN Tax ID, US Phone, Postal ZIP)
            s1 = client.put(
                f"/api/v1/partners/applications/{app_id}/personal-details",
                headers=hdr,
                json={
                    "registration_type": "individual",
                    "full_name": f"Alex Mercer {suffix}",
                    "date_of_birth": "1990-05-12",
                    "gender": "Male",
                    "email": f"intl_{suffix}@example.com",
                    "phone": "+14155550199",
                    "address": "742 Evergreen Market St, Suite 400",
                    "country": "United States",
                    "country_code": "US",
                    "id_proof_type": "Passport",
                    "state": "California",
                    "city": "San Francisco",
                    "pincode": "94105",
                    "national_id_number": f"P9988{suffix[:4].upper()}",
                    "tax_id_number": "98-7654321",
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            )
            assert s1.status_code == 200, s1.text
            s1_data = s1.json()["data"]
            assert s1_data["progress"]["step1_done"] is True
            assert s1_data["current_step"] >= 2

            # Verify DB persistence of international metadata
            bundle = client.get(f"/api/v1/partners/applications/{app_id}", headers=hdr).json()["data"]
            assert bundle["application"]["country"] == "United States"
            assert bundle["application"]["country_code"] == "US"
            assert bundle["kyc"]["id_proof_type"] == "Passport"
            assert bundle["kyc"]["tax_id_masked"].startswith("98")

            # 4. Step 2 Financial (Self Funded) & Step 3 Zone + Plan
            s2 = client.put(
                f"/api/v1/partners/financial/{app_id}",
                headers=hdr,
                json={
                    "business_category": "EdTech / IT Reseller",
                    "business_experience": "3 - 5 Years",
                    "funding_type": "self_funded",
                },
            )
            assert s2.status_code == 200, s2.text

            s3z = client.put(
                "/api/v1/partners/zones/select",
                headers=hdr,
                json={
                    "application_id": app_id,
                    "wants_dedicated_zone": False,
                    "zone_type": "international",
                    "country": "United States",
                },
            )
            assert s3z.status_code == 200, s3z.text

            plans = client.get("/api/v1/partners/public/program").json()["data"]["plans"]
            plan_code = plans[0]["code"]
            s3p = client.put(
                "/api/v1/partners/plans/select",
                headers=hdr,
                json={"application_id": app_id, "plan_code": plan_code},
            )
            assert s3p.status_code == 200, s3p.text

            # 5. Force Portal Priority #1 = RAZORPAY & allow_customer_gateway_choice = FALSE
            import json
            lock_cfg = dict((orig_gw_row or {}).get("value_json") or {})
            lock_cfg["provider"] = "RAZORPAY"
            lock_cfg["priority_order"] = ["RAZORPAY", "ZOHO_PAYMENTS"]
            lock_cfg["allow_customer_gateway_choice"] = False
            exec_sql_sync(
                "UPDATE public.platform_settings SET value_json = %s::jsonb WHERE setting_key = 'payment_gateway';",
                (json.dumps(lock_cfg),),
                fetch=False,
            )

            # Client maliciously requests ZOHO_PAYMENTS override -> backend MUST ignore it & obey Portal (RAZORPAY)
            with (
                patch.object(
                    orchestrator,
                    "create_prioritized_checkout_session",
                    AsyncMock(
                        return_value={
                            "provider": "RAZORPAY",
                            "key_id": "rzp_test_mock123",
                            "order_id": f"order_test_{suffix}",
                            "amount": 50000.0,
                            "currency": "INR",
                            "failover_used": False,
                        }
                    ),
                ) as mock_checkout,
                patch.object(
                    orchestrator,
                    "create_razorpay_dynamic_qr",
                    AsyncMock(
                        return_value={
                            "qr_id": f"qr_test_{suffix}",
                            "image_url": "https://rzp.io/i/mockqr.png",
                            "status": "active",
                        }
                    ),
                ),
            ):
                init_upi = client.post(
                    "/api/v1/partners/payments/initiate",
                    headers=hdr,
                    json={
                        "application_id": app_id,
                        "payment_method": "upi",
                        "gateway_provider": "ZOHO_PAYMENTS",
                    },
                )
            assert init_upi.status_code == 200, init_upi.text
            assert mock_checkout.await_args.kwargs["preferred_provider"] is None
            upi_d = init_upi.json()["data"]
            assert upi_d["gateway_provider"] == "RAZORPAY"
            assert upi_d["dynamic_qr"]["qr_id"] == f"qr_test_{suffix}"
            assert upi_d["dynamic_qr"]["fixed_amount"] is True
            assert f"am={upi_d['pricing']['total_payable']:.2f}" in upi_d["dynamic_qr"]["upi_qr_data"]

            # 6. Net Banking with explicit bank_code="HDFC"
            with patch.object(
                orchestrator,
                "create_prioritized_checkout_session",
                AsyncMock(
                    return_value={
                        "provider": "RAZORPAY",
                        "key_id": "rzp_test_mock123",
                        "order_id": f"order_nb_{suffix}",
                        "amount": upi_d["pricing"]["total_payable"],
                        "currency": "INR",
                        "failover_used": False,
                    }
                ),
            ):
                init_nb = client.post(
                    "/api/v1/partners/payments/initiate",
                    headers=hdr,
                    json={
                        "application_id": app_id,
                        "payment_method": "netbanking",
                        "bank_code": "HDFC",
                        "bank_name": "HDFC Bank",
                    },
                )
            assert init_nb.status_code == 200, init_nb.text
            nb_d = init_nb.json()["data"]
            assert nb_d["checkout_options"]["method"] == "netbanking"
            assert nb_d["checkout_options"]["bank_code"] == "HDFC"
            assert nb_d["payment"]["bank_code"] == "HDFC"
            pay_id = nb_d["payment"]["id"]

            # 7. Real-time polling endpoint reconciles captured payment and activates partner
            with patch.object(
                orchestrator,
                "fetch_razorpay_captured_payment",
                AsyncMock(
                    return_value={
                        "gateway_payment_id": f"pay_cap_{suffix}",
                        "status": "captured",
                        "method": "netbanking",
                        "amount": int(round(upi_d["pricing"]["total_payable"] * 100)),
                    }
                ),
            ):
                poll = client.get(
                    f"/api/v1/partners/payments/{pay_id}/status?application_id={app_id}",
                    headers=hdr,
                )
            assert poll.status_code == 200, poll.text
            poll_d = poll.json()["data"]
            assert poll_d["payment_status"] == "successful"
            partner_id = poll_d["activation"]["partner_id"]
            assert partner_id
    finally:
        if orig_gw_row and orig_gw_row.get("value_json") is not None:
            import json
            exec_sql_sync(
                "UPDATE public.platform_settings SET value_json = %s::jsonb WHERE setting_key = 'payment_gateway';",
                (json.dumps(orig_gw_row["value_json"]),),
                fetch=False,
            )
        if app_id:
            _cleanup_app(app_id, partner_id)


def test_partner_activation_welcome_email_sent_at_most_once():
    """Activation welcome email must send at most once even under slow SMTP or repeated retries."""
    import asyncio
    import time
    from app.routers import partner_onboarding as po_mod
    from app.services import partner_provisioning_worker as worker

    suffix = secrets.token_hex(4)
    app_id = None
    partner_id = None
    try:
        with TestClient(app) as client:
            email = f"once_{suffix}@example.com"
            ver_tok2 = f"ver2_{suffix}"
            from app.routers.partner_onboarding import _hash_secret
            exec_sql_sync(
                """
                INSERT INTO public.partner_email_verification_challenges
                    (email, otp_hash, status, verification_token_hash, expires_at, verified_at)
                VALUES (%s, %s, 'verified', %s, NOW() + INTERVAL '1 hour', NOW());
                """,
                (email, _hash_secret("112233"), _hash_secret(ver_tok2)),
                fetch=False,
            )
            cr = client.post(
                "/api/v1/partners/applications",
                json={
                    "registration_type": "individual",
                    "email": email,
                    "email_verification_token": ver_tok2,
                },
            )
            assert cr.status_code == 200, cr.text
            app_id = cr.json()["data"]["id"]
            tok = cr.json()["data"]["resume_token"]
            hdr = {"X-Onboarding-Token": tok}
            assert client.put(
                f"/api/v1/partners/applications/{app_id}/personal-details",
                headers=hdr,
                json={
                    "registration_type": "individual",
                    "full_name": f"Once Tester {suffix}",
                    "email": email,
                    "phone": "9876543210",
                    "address": "10 Tech Park",
                    "country": "India",
                    "state": "Delhi",
                    "city": "New Delhi",
                    "pincode": "110001",
                    "pan_number": "ABCDE1234F",
                    "aadhaar_number": "123456789012",
                    "declarations_accepted": True,
                    "terms_accepted": True,
                },
            ).status_code == 200
            assert client.put(
                f"/api/v1/partners/financial/{app_id}",
                headers=hdr,
                json={"funding_type": "self_funded"},
            ).status_code == 200
            assert client.put(
                "/api/v1/partners/zones/select",
                headers=hdr,
                json={"application_id": app_id, "wants_dedicated_zone": False, "zone_type": "domestic", "country": "India"},
            ).status_code == 200
            plans = client.get("/api/v1/partners/public/program").json()["data"]["plans"]
            assert client.put(
                "/api/v1/partners/plans/select",
                headers=hdr,
                json={"application_id": app_id, "plan_code": plans[0]["code"]},
            ).status_code == 200

            init = client.post(
                "/api/v1/partners/payments/initiate",
                headers=hdr,
                json={"application_id": app_id, "payment_method": "upi"},
            )
            pay = init.json()["data"]["payment"]

            # Simulate real activation where SMTP takes >5s (was previously timing out & spamming retries)
            send_calls = []

            class _SlowEmailService:
                def send_email(self, *, to_email, subject, html_content, **_kw):
                    time.sleep(0.05)
                    send_calls.append((to_email, subject))
                    return True

            with (
                patch.object(po_mod, "get_email_service", return_value=_SlowEmailService()),
                patch("app.services.whatsapp_service.send_whatsapp_message", AsyncMock(return_value={"success": False})),
            ):
                async def _exercise():
                    app_row = {
                        "id": app_id,
                        "id_str": app_id,
                        "application_code": cr.json()["data"]["application_code"],
                        "email": email,
                        "phone": "",
                        "full_name": f"Once Tester {suffix}",
                        "partner_code": f"ESH-ONCE-{suffix.upper()}",
                    }
                    # Force-pay record and activate via SP
                    exec_sql_sync(
                        "UPDATE public.partner_payments SET status = 'successful' WHERE id = %s::uuid;",
                        (pay["id"],),
                        fetch=False,
                    )
                    res = await po_mod.call_sp("fn_activate_partner_from_application", "%s::UUID, %s::UUID", (app_id, None))
                    pid = str(res["partner_id"])
                    await po_mod._sync_activated_partner_downstream(pid, app_row)
                    # Replay enqueue & outbox worker multiple times — must NEVER send a second email
                    await po_mod._sync_activated_partner_downstream(pid, app_row)
                    await worker.execute_provisioning_task(
                        "welcome_invite",
                        pid,
                        {"email": email, "company_name": "Once Co", "activate_url": "https://shamiit.com/partner/activate?token=x"},
                    )
                    await worker.process_partner_provisioning_outbox_batch(limit=10)
                    return pid

                partner_id = asyncio.run(_exercise())

            assert len(send_calls) == 1, f"Expected exactly 1 activation email, got {len(send_calls)}: {send_calls}"
            mp = exec_one_sync(
                "SELECT welcome_email_sent_at FROM public.master_partners WHERE id = %s::uuid;",
                (partner_id,),
            )
            assert mp and mp["welcome_email_sent_at"] is not None
    finally:
        if partner_id:
            exec_sql_sync("DELETE FROM public.partner_provisioning_outbox WHERE partner_id = %s::uuid;", (partner_id,), fetch=False)
        if app_id:
            _cleanup_app(app_id, partner_id)
