import os
import secrets
from datetime import datetime, timedelta, timezone

from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"
from app.main import app  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _owner_headers(client: TestClient) -> dict:
    em, pw = owner_creds()
    r = client.post("/api/auth/login", json={"email": em, "password": pw})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['data']['token']}"}


def test_dynamic_plans_fx_features_deadlines_and_seed_hierarchy():
    suffix = secrets.token_hex(4)
    intl_code = f"intl_uae_{suffix}"
    exp_code = f"exp_plan_{suffix}"
    disc_code = f"disc_plan_{suffix}"
    created_codes = [intl_code, exp_code, disc_code]

    try:
        with TestClient(app) as client:
            hdrs = _owner_headers(client)

            # 1. Default seed hierarchy: Starter (2,000, ~15%) < Premium (50,000, 25%) < Advance (Unlimited, ~35%)
            pub_res = client.get("/api/v1/partners/plans?region=india")
            assert pub_res.status_code == 200, pub_res.text
            pub_plans = {p["code"]: p for p in pub_res.json()["data"]}
            assert pub_plans["edushamiit_starter"]["max_students"] == 2000
            assert pub_plans["edushamiit_starter"]["is_unlimited_students"] is False
            assert pub_plans["edushamiit_premium"]["max_students"] == 50000
            assert pub_plans["edushamiit_premium"]["is_unlimited_students"] is False
            assert pub_plans["edushamiit_advance"]["is_unlimited_students"] is True
            assert pub_plans["edushamiit_starter"]["discount_percent"] < pub_plans["edushamiit_premium"]["discount_percent"] < pub_plans["edushamiit_advance"]["discount_percent"]

            # 2. FX rate conversion lookup endpoint (DB-backed fallback guarantees determinism offline too)
            fx_res = client.get(
                "/api/platform/subscriptions/fx-rate?from_currency=INR&to_currency=AED",
                headers=hdrs,
            )
            assert fx_res.status_code == 200, fx_res.text
            fx_data = fx_res.json()["data"]
            assert fx_data["from"] == "INR" and fx_data["to"] == "AED"
            assert fx_data["rate"] > 0 and len(fx_data["rates"]) >= 5

            # 3. Create International UAE (AED) plan with custom capacity, NO revenue share (NULL), and custom features
            create_intl = client.post(
                "/api/platform/subscriptions/plans",
                headers=hdrs,
                json={
                    "name": f"UAE Partner {suffix}",
                    "code": intl_code,
                    "plan_type": "partner",
                    "market_region": "international",
                    "country_code": "AE",
                    "country_name": "United Arab Emirates",
                    "currency": "AED",
                    "actual_price": 12000,
                    "current_price": 9000,
                    "default_revenue_share_pct": None,
                    "max_students": 15000,
                    "is_unlimited_students": False,
                    "custom_features": [
                        {"feature_name": "MENA KHDA Compliance Pack", "feature_value": "Included", "is_included": True, "sort_order": 10},
                        {"feature_name": "Arabic RTL Parent App", "feature_value": "Included", "is_included": True, "sort_order": 20},
                    ],
                },
            )
            assert create_intl.status_code == 200, create_intl.text
            intl_plan_id = create_intl.json()["data"]["plan_id"]

            # Verify public catalog: appears under international (NOT india), revenue_share_pct is None (optional hidden), 25% discount
            pub_intl = {p["code"]: p for p in client.get("/api/v1/partners/plans?region=international").json()["data"]}
            pub_in = {p["code"]: p for p in client.get("/api/v1/partners/plans?region=india").json()["data"]}
            assert intl_code in pub_intl
            assert intl_code not in pub_in
            assert pub_intl[intl_code]["revenue_share_pct"] is None
            assert pub_intl[intl_code]["currency"] == "AED"
            assert pub_intl[intl_code]["country_name"] == "United Arab Emirates"
            assert round(pub_intl[intl_code]["international_discount_pct"], 0) == 25
            assert any(cf["feature_name"] == "Arabic RTL Parent App" for cf in pub_intl[intl_code]["custom_features"])

            # 4. Full CRUD on custom features for that plan (Add -> Update -> Delete)
            cf_add = client.post(
                f"/api/platform/subscriptions/plans/{intl_plan_id}/features",
                headers=hdrs,
                json={"feature_name": "Custom WhatsApp Gateway", "feature_value": "Priority", "is_included": True, "sort_order": 30},
            )
            assert cf_add.status_code == 200, cf_add.text
            cf_id = cf_add.json()["data"]["data"]["id"]

            cf_upd = client.put(
                f"/api/platform/subscriptions/plans/{intl_plan_id}/features/{cf_id}",
                headers=hdrs,
                json={"feature_name": "Custom WhatsApp Gateway Pro", "feature_value": "24/7", "is_included": True, "sort_order": 30},
            )
            assert cf_upd.status_code == 200, cf_upd.text
            assert cf_upd.json()["data"]["data"]["feature_name"] == "Custom WhatsApp Gateway Pro"

            cf_del = client.delete(
                f"/api/platform/subscriptions/plans/{intl_plan_id}/features/{cf_id}",
                headers=hdrs,
            )
            assert cf_del.status_code == 200, cf_del.text

            # 5. Plan expiry deadline: past expires_at automatically deactivates plan & removes it from public catalog
            past_ts = (datetime.now(timezone.utc) - timedelta(days=2)).isoformat()
            future_ts = (datetime.now(timezone.utc) + timedelta(days=30)).isoformat()
            res_exp = client.post(
                "/api/platform/subscriptions/plans",
                headers=hdrs,
                json={
                    "name": f"Limited Offer {suffix}",
                    "code": exp_code,
                    "plan_type": "partner",
                    "market_region": "all",
                    "currency": "INR",
                    "actual_price_inr": 100000,
                    "current_price_inr": 80000,
                    "actual_price": 100000,
                    "current_price": 80000,
                    "expires_at": future_ts,
                },
            )
            assert res_exp.status_code == 200, res_exp.text
            exp_id = res_exp.json()["data"]["plan_id"]
            assert any(p["code"] == exp_code for p in client.get("/api/v1/partners/plans?region=india").json()["data"])

            # Move deadline to the past directly in DB -> listing admin/public automatically marks inactive
            exec_sql_sync("UPDATE public.subscription_plans SET expires_at = %s::timestamptz WHERE id = %s::uuid;", (past_ts, exp_id), fetch=False)
            assert all(p["code"] != exp_code for p in client.get("/api/v1/partners/plans?region=india").json()["data"])
            admin_plans = {p["code"]: p for p in client.get("/api/platform/subscriptions/plans", headers=hdrs).json()["data"]["plans"]}
            assert admin_plans[exp_code]["is_active"] is False
            assert admin_plans[exp_code]["is_expired"] is True

            # 6. Discount deadline: once discount_expires_at passes, effective price reverts to real/actual price & discount=0%
            res_disc = client.post(
                "/api/platform/subscriptions/plans",
                headers=hdrs,
                json={
                    "name": f"Flash Discount {suffix}",
                    "code": disc_code,
                    "plan_type": "partner",
                    "market_region": "all",
                    "currency": "INR",
                    "actual_price_inr": 100000,
                    "current_price_inr": 60000,
                    "actual_price": 100000,
                    "current_price": 60000,
                    "discount_expires_at": past_ts,
                },
            )
            assert res_disc.status_code == 200, res_disc.text
            pub_after_disc_exp = {p["code"]: p for p in client.get("/api/v1/partners/plans?region=india").json()["data"]}
            assert pub_after_disc_exp[disc_code]["discount_percent"] == 0
            pricing_row = exec_one_sync(
                "SELECT public.fn_validate_and_calculate_partner_pricing(%s, NULL, 'india', NULL, FALSE, 'domestic', NULL, NULL) AS res;",
                (disc_code,),
            )
            assert pricing_row["res"]["base_amount"] == 100000
            assert pricing_row["res"]["plan_discount_pct"] == 0

            # 7. Rename plan & delete safely
            ren = client.post(
                "/api/platform/subscriptions/plans",
                headers=hdrs,
                json={
                    "plan_id": intl_plan_id,
                    "name": f"UAE Renamed Enterprise {suffix}",
                    "code": intl_code,
                    "plan_type": "partner",
                    "market_region": "international",
                    "country_code": "AE",
                    "country_name": "United Arab Emirates",
                    "currency": "AED",
                    "actual_price": 12000,
                    "current_price": 9000,
                },
            )
            assert ren.status_code == 200, ren.text
            for pid in (intl_plan_id, exp_id, res_disc.json()["data"]["plan_id"]):
                d = client.delete(f"/api/platform/subscriptions/plans/{pid}?force=true", headers=hdrs)
                assert d.status_code == 200, d.text
    finally:
        for code in created_codes:
            exec_sql_sync("DELETE FROM public.subscription_plans WHERE code = %s;", (code,), fetch=False)
