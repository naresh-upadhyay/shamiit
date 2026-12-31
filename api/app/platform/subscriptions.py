"""
Platform Subscription Plans, Entitlements, Invoices & Verified Webhook Billing
==============================================================================
"""

from __future__ import annotations

from app.utils.csv_safety import SafeCsvDictWriter, SafeCsvWriter
import asyncio
import csv
import hashlib
import hmac
import io
import json
import os
import secrets
import uuid
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from app.config import settings
from app.core.platform_security import (
    enforce_platform_institute_scope,
    record_platform_audit,
    require_platform_permission,
)
from app.services.db_pool import call_sp, exec_sql
from app.services.notification_hub import emit_role_notifications

router = APIRouter(tags=["Platform Subscriptions & Billing"])


class PlanUpsertRequest(BaseModel):
    plan_id: Optional[str] = None
    name: str
    code: str
    plan_type: str = "partner"
    program_code: str = "edushamiit"
    plan_tier: str = "standard"
    market_region: str = "all"  # all | india | international
    country_code: Optional[str] = None
    country_name: Optional[str] = None
    currency: str = "INR"
    actual_price: float = 0.0
    current_price: float = 0.0
    description: Optional[str] = None
    actual_price_inr: float = 0.0
    current_price_inr: float = 0.0
    actual_price_usd: float = 0.0
    current_price_usd: float = 0.0
    price_per_year: Optional[float] = None
    discount_percent: float = 0.0
    offer_text: Optional[str] = None
    tax_rate_pct: Optional[float] = None
    default_revenue_share_pct: Optional[float] = None
    trial_days: Optional[int] = None
    grace_period_days: Optional[int] = None
    max_institutes: Optional[int] = None
    max_students: Optional[int] = None
    max_users: Optional[int] = None
    is_unlimited_students: bool = False
    max_teachers: Optional[int] = None
    max_storage_mb: Optional[int] = None
    supports_dedicated_zone: bool = True
    exclusive_zone_eligible: bool = False
    support_level: Optional[str] = None
    training_entitlement: Optional[str] = None
    product_access: List[str] = ["edushamiit_erp"]
    benefits: List[str] = []
    limits_json: Dict[str, Any] = {}
    is_recommended: bool = False
    is_active: bool = True
    sort_order: int = 10
    expires_at: Optional[str] = None
    discount_expires_at: Optional[str] = None
    features: List[str] = []
    custom_features: Optional[List[Dict[str, Any]]] = None
    plan_features: Optional[List[Dict[str, Any]]] = None
    student_tiers: Optional[List[Dict[str, Any]]] = None
    replace_tiers: bool = False
    change_summary: str = "Updated via Partner Plans & Billing"


class PlanCustomFeatureRequest(BaseModel):
    feature_id: Optional[str] = None
    feature_name: str
    feature_value: Optional[str] = None
    is_included: bool = True
    sort_order: int = 10


class FxRatesUpdateRequest(BaseModel):
    rates: List[Dict[str, Any]]
    source: str = "manual"


class StudentTierUpsertRequest(BaseModel):
    tier_id: Optional[str] = None
    plan_id: Optional[str] = None
    plan_code: Optional[str] = None
    tier_code: Optional[str] = None
    tier_label: Optional[str] = None
    max_students: Optional[int] = 2000
    is_unlimited: bool = False
    actual_price_inr: float = 0.0
    current_price_inr: float = 0.0
    actual_price_usd: float = 0.0
    current_price_usd: float = 0.0
    offer_text: Optional[str] = ""
    sort_order: int = 10
    is_active: bool = True


class CouponUpsertRequest(BaseModel):
    coupon_id: Optional[str] = None
    code: str
    title: str
    description: str = ""
    discount_type: str = "percent"  # percent | fixed
    discount_value: float = 10.0
    discount_value_usd: Optional[float] = None
    max_discount_inr: Optional[float] = None
    max_discount_usd: Optional[float] = None
    min_order_amount_inr: float = 0.0
    min_order_amount_usd: float = 0.0
    applicable_region: str = "all"  # all | india | international
    applicable_plan_codes: List[str] = []
    applicable_student_tiers: List[str] = []
    max_redemptions: Optional[int] = None
    per_applicant_limit: int = 1
    valid_from: Optional[str] = None
    valid_until: Optional[str] = None
    is_active: bool = True


class SubscriptionTransitionRequest(BaseModel):
    action: str  # activate | renew | upgrade | downgrade | grace_period | cancel | expire
    plan_code: Optional[str] = None
    billing_cycle: Optional[str] = None
    reason: Optional[str] = None


class FeatureOverrideRequest(BaseModel):
    feature_key: str
    is_enabled: Optional[bool] = None
    limit_override: Optional[int] = None
    reason: Optional[str] = None
    expires_at: Optional[str] = None


class InvoiceCreateRequest(BaseModel):
    institute_id: str
    plan_id: Optional[str] = None
    billing_cycle: str = "yearly"
    subtotal: float
    tax_amount: float = 0.0
    discount_amount: float = 0.0
    notes: Optional[str] = None


class ManualPaymentRequest(BaseModel):
    institute_id: str
    invoice_id: Optional[str] = None
    gateway: str = "bank_transfer"
    reference_id: str
    amount: float
    status: str = "captured"
    failure_reason: Optional[str] = None


class PlanCloneRequest(BaseModel):
    code: Optional[str] = None
    name: Optional[str] = None


class PlanStatusToggleRequest(BaseModel):
    is_active: bool


class RazorpayOrderCreateRequest(BaseModel):
    institute_id: Optional[str] = None
    invoice_id: Optional[str] = None
    plan_code: Optional[str] = None
    billing_cycle: str = "yearly"
    amount: Optional[float] = None
    currency: str = "INR"


class RazorpayVerifyPaymentRequest(BaseModel):
    institute_id: str
    invoice_id: Optional[str] = None
    razorpay_order_id: str
    razorpay_payment_id: str
    razorpay_signature: str
    plan_code: Optional[str] = None
    billing_cycle: str = "yearly"
    amount: Optional[float] = None


class RazorpayVirtualAccountRequest(BaseModel):
    institute_id: Optional[str] = None
    invoice_id: Optional[str] = None
    plan_code: Optional[str] = None
    billing_cycle: str = "yearly"
    amount: Optional[float] = None


class UnifiedCheckoutSessionRequest(BaseModel):
    institute_id: Optional[str] = None
    invoice_id: Optional[str] = None
    plan_code: Optional[str] = None
    billing_cycle: str = "yearly"
    amount: Optional[float] = None
    currency: str = "INR"
    preferred_provider: Optional[str] = None


class UnifiedCheckoutVerifyRequest(BaseModel):
    institute_id: str
    invoice_id: Optional[str] = None
    gateway_provider: str = "RAZORPAY"
    gateway_order_id: Optional[str] = None
    payments_session_id: Optional[str] = None
    gateway_payment_id: str
    gateway_signature: Optional[str] = ""
    plan_code: Optional[str] = None
    billing_cycle: str = "yearly"
    amount: Optional[float] = None


def _extract_bank_and_vpa_from_va(va_data: Dict[str, Any]) -> Dict[str, Any]:
    bank_info: Dict[str, Any] = {}
    vpa_info: Dict[str, Any] = {}
    for rcv in (va_data.get("receivers") or []):
        if not isinstance(rcv, dict):
            continue
        ent = rcv.get("entity")
        if ent == "bank_account" or rcv.get("account_number"):
            bank_info = rcv
        elif ent == "vpa" or rcv.get("address"):
            vpa_info = rcv
    return {
        "gateway_va_id": str(va_data.get("id") or ""),
        "status": str(va_data.get("status") or "active"),
        "account_number": str(bank_info.get("account_number") or ""),
        "ifsc": str(bank_info.get("ifsc") or ""),
        "bank_name": str(bank_info.get("bank_name") or "Razorpay Smart Collect Virtual Bank"),
        "beneficiary_name": str(bank_info.get("name") or va_data.get("name") or "Shami Innovation and Technologies LLP"),
        "vpa": str(vpa_info.get("address") or ""),
        "amount_expected": float(va_data.get("amount_expected") or 0) / 100.0 if va_data.get("amount_expected") else 0.0,
        "close_by": va_data.get("close_by"),
    }


async def create_razorpay_smart_collect_virtual_account(
    *,
    scope: str,
    reference_id: str,
    amount_inr: float,
    description: str,
    customer_name: str,
    notes: Dict[str, Any],
    institute_id: Optional[str] = None,
) -> Dict[str, Any]:
    """Create a dedicated Razorpay Smart Collect Virtual Account (NEFT/RTGS/IMPS/VPA)."""
    import httpx
    from datetime import datetime, timedelta, timezone

    creds = _resolve_razorpay_credentials()
    if not creds["key_id"] or not creds["key_secret"]:
        raise HTTPException(
            status_code=503,
            detail="Razorpay API credentials are not configured in Platform Vault.",
        )

    amount_paise = max(100, int(round(float(amount_inr) * 100)))
    close_by = int((datetime.now(timezone.utc) + timedelta(days=7)).timestamp())
    payload = {
        "receivers": {"types": ["bank_account", "vpa"]},
        "description": f"{description[:220]}",
        "amount_expected": amount_paise,
        "close_by": close_by,
        "notes": {
            "scope": scope,
            "reference_id": reference_id,
            **{str(k): str(v or "") for k, v in notes.items()},
        },
    }

    async with httpx.AsyncClient(timeout=15.0) as client:
        resp = await client.post(
            "https://api.razorpay.com/v1/virtual_accounts",
            auth=(creds["key_id"], creds["key_secret"]),
            json=payload,
        )
        if resp.status_code == 400 and "vpa" in resp.text.lower():
            payload["receivers"] = {"types": ["bank_account"]}
            resp = await client.post(
                "https://api.razorpay.com/v1/virtual_accounts",
                auth=(creds["key_id"], creds["key_secret"]),
                json=payload,
            )

    if resp.status_code not in (200, 201):
        err_msg = ""
        try:
            err_msg = str((resp.json().get("error") or {}).get("description") or resp.text[:200])
        except Exception:
            err_msg = resp.text[:200]
        raise HTTPException(
            status_code=502 if resp.status_code >= 500 else 400,
            detail=f"Smart Collect Virtual Account unavailable: {err_msg}",
        )

    va_raw = resp.json()
    parsed = _extract_bank_and_vpa_from_va(va_raw)
    if parsed["gateway_va_id"]:
        inst_uuid = None
        if institute_id:
            try:
                inst_uuid = str(uuid.UUID(str(institute_id)))
            except Exception:
                inst_uuid = None
        await exec_sql(
            """
            INSERT INTO public.razorpay_virtual_accounts (
                gateway_va_id, scope, reference_id, institute_id,
                account_number, ifsc, bank_name, beneficiary_name, vpa,
                amount_expected, raw_payload
            ) VALUES (%s, %s, %s, %s::uuid, %s, %s, %s, %s, %s, %s, %s::jsonb)
            ON CONFLICT (gateway_va_id) DO NOTHING;
            """,
            (
                parsed["gateway_va_id"],
                scope,
                reference_id,
                inst_uuid,
                parsed["account_number"],
                parsed["ifsc"],
                parsed["bank_name"],
                parsed["beneficiary_name"] or customer_name,
                parsed["vpa"],
                round(float(amount_inr), 2),
                json.dumps(va_raw),
            ),
            fetch=False,
        )
    return parsed


def _resolve_razorpay_credentials() -> Dict[str, str]:
    from app.services.payment_gateway_orchestrator import resolve_razorpay_credentials
    return resolve_razorpay_credentials(refresh_vault=True)


class InvoiceStatusUpdateRequest(BaseModel):
    status: str
    notes: Optional[str] = None


@router.get("/subscriptions")
async def list_subscriptions_and_plans(
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    plan_code: Optional[str] = Query(None),
    cycle: Optional[str] = Query(None),
    sort_by: str = Query("current_period_end"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("ASC"),
    _: dict = Depends(require_platform_permission("platform.subscriptions.tab.subscriptions.view", "platform.subscriptions.read")),
):
    sd = "DESC" if (sort_dir or sort_order or "ASC").upper() == "DESC" else "ASC"
    data = await call_sp("fn_platform_list_subscriptions_v2", "%s, %s, %s, %s, %s, %s", (search, status, plan_code, cycle, sort_by or "current_period_end", sd))
    return {"success": True, "data": data or {"subscriptions": [], "plans": [], "features_catalog": []}}


@router.get("/subscriptions/plans")
async def list_consolidated_plans(
    include_inactive: bool = Query(True),
    _: dict = Depends(require_platform_permission("platform.subscriptions.tab.plans.view", "platform.subscriptions.read")),
):
    data = await call_sp("fn_platform_list_plans", "%s::BOOLEAN", (bool(include_inactive),))
    return {"success": True, "data": data or {"plans": [], "versions": [], "features_catalog": []}}


@router.post("/subscriptions/plans")
async def create_or_update_plan(
    body: PlanUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.subscriptions.crud.update")),
):
    payload = body.model_dump()
    if payload.get("current_price_inr", 0) == 0 and payload.get("price_per_year"):
        payload["current_price_inr"] = float(payload["price_per_year"])
    if not payload.get("benefits") and payload.get("features"):
        payload["benefits"] = payload["features"]
    res = await call_sp(
        "fn_platform_upsert_plan_v2",
        "%s::JSONB, %s::UUID",
        (json.dumps(payload), actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save subscription plan"))

    try:
        from app.cache.public_response_cache import invalidate_public_cache_prefix
        await invalidate_public_cache_prefix("pub_ops:")
    except Exception:
        pass

    await record_platform_audit(actor, "SUBSCRIPTION_PLAN_SAVED", "subscription_plans", str(res.get("plan_id")), request=request)
    return {"success": True, "data": res}


@router.post("/subscriptions/student-tiers")
async def upsert_plan_student_tier(
    body: StudentTierUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.subscriptions.crud.update")),
):
    res = await call_sp(
        "fn_platform_upsert_student_tier",
        "%s::JSONB, %s::UUID",
        (json.dumps(body.model_dump(exclude_none=True)), actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save student capacity pricing tier"))
    try:
        from app.cache.public_response_cache import invalidate_public_cache_prefix
        await invalidate_public_cache_prefix("pub_ops:")
    except Exception:
        pass
    await record_platform_audit(actor, "SUBSCRIPTION_STUDENT_TIER_SAVED", "subscription_plan_student_tiers", str((res.get("data") or {}).get("id") or ""), request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/subscriptions/student-tiers/{tier_id}")
async def delete_plan_student_tier(
    tier_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.delete")),
):
    res = await call_sp("fn_platform_delete_student_tier", "%s::UUID", (tier_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Cannot delete student tier"))
    try:
        from app.cache.public_response_cache import invalidate_public_cache_prefix
        await invalidate_public_cache_prefix("pub_ops:")
    except Exception:
        pass
    await record_platform_audit(actor, "SUBSCRIPTION_STUDENT_TIER_DELETED", "subscription_plan_student_tiers", tier_id, request=request)
    return {"success": True, "data": res}


@router.delete("/subscriptions/plan-versions/{version_id}")
async def delete_plan_version_entry(
    version_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.delete")),
):
    res = await call_sp("fn_partner_admin_delete_plan_version", "%s::UUID", (version_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to delete plan version"))
    await record_platform_audit(actor, "PARTNER_PLAN_VERSION_DELETED", "partner_plan_versions", version_id, request=request)
    return {"success": True, "data": res}


@router.get("/subscriptions/coupons")
async def list_coupons(
    search: Optional[str] = Query(None),
    region: Optional[str] = Query(None),
    active_only: bool = Query(False),
    _: dict = Depends(require_platform_permission("platform.subscriptions.tab.coupons.view", "platform.subscriptions.read")),
):
    rows = await call_sp("fn_platform_list_coupons", "%s, %s, %s::BOOLEAN", (search, region, bool(active_only)))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/subscriptions/coupons")
@router.put("/subscriptions/coupons/{coupon_id}")
async def upsert_coupon(
    body: CouponUpsertRequest,
    request: Request,
    coupon_id: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.subscriptions.crud.update")),
):
    payload = body.model_dump()
    if coupon_id:
        payload["coupon_id"] = coupon_id
    res = await call_sp("fn_platform_upsert_coupon", "%s::JSONB, %s::UUID", (json.dumps(payload), actor["id"]))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save coupon"))
    await record_platform_audit(actor, "COUPON_SAVED", "subscription_coupons", str((res.get("data") or {}).get("id") or ""), request=request)
    return {"success": True, "data": res.get("data")}


@router.patch("/subscriptions/coupons/{coupon_id}/status")
async def toggle_coupon_status(
    coupon_id: str,
    body: PlanStatusToggleRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update")),
):
    res = await call_sp("fn_platform_toggle_coupon_status", "%s::UUID, %s::BOOLEAN", (coupon_id, body.is_active))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Coupon not found"))
    await record_platform_audit(actor, "COUPON_STATUS_UPDATED", "subscription_coupons", coupon_id, request=request, metadata={"is_active": body.is_active})
    return {"success": True, "data": res}


@router.delete("/subscriptions/coupons/{coupon_id}")
async def delete_coupon(
    coupon_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.delete")),
):
    res = await call_sp("fn_platform_delete_coupon", "%s::UUID", (coupon_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to delete coupon"))
    await record_platform_audit(actor, "COUPON_DELETED", "subscription_coupons", coupon_id, request=request)
    return {"success": True, "data": res}


@router.get("/subscriptions/fx-rate")
async def get_fx_exchange_rate(
    from_currency: str = Query("INR"),
    to_currency: str = Query("USD"),
    refresh: bool = Query(False),
    _: dict = Depends(require_platform_permission("platform.subscriptions.read")),
):
    live_updated = False
    if refresh:
        try:
            import httpx
            async with httpx.AsyncClient(timeout=3.5) as client:
                resp = await client.get("https://open.er-api.com/v6/latest/INR")
                if resp.status_code == 200:
                    rates_map = (resp.json() or {}).get("rates") or {}
                    upsert_rows = []
                    for code_cur in ("USD", "EUR", "GBP", "AED", "SAR", "SGD", "AUD", "CAD", "JPY", "MYR", "NGN", "KES", "ZAR"):
                        per_inr = rates_map.get(code_cur)
                        if isinstance(per_inr, (int, float)) and per_inr > 0:
                            upsert_rows.append({"currency_code": code_cur, "inr_per_unit": round(1.0 / float(per_inr), 6)})
                    if upsert_rows:
                        await call_sp("fn_platform_upsert_fx_rates", "%s::JSONB, %s", (json.dumps(upsert_rows), "live_open_er_api"))
                        live_updated = True
        except Exception:
            pass
    pair = await call_sp("fn_platform_get_fx_rate", "%s, %s", (from_currency.upper(), to_currency.upper())) or {}
    all_rates = await call_sp("fn_platform_list_fx_rates") or []
    return {"success": True, "data": {**pair, "live_refreshed": live_updated, "rates": all_rates}}


@router.post("/subscriptions/fx-rates")
async def update_fx_rates(
    body: FxRatesUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update")),
):
    res = await call_sp("fn_platform_upsert_fx_rates", "%s::JSONB, %s", (json.dumps(body.rates), body.source or "manual")) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to update FX rates")
    await record_platform_audit(actor, "FX_RATES_UPDATED", "subscription_fx_rates", None, request=request)
    return {"success": True, "data": res}


@router.get("/subscriptions/plans/{plan_id}/features")
async def list_plan_custom_features(
    plan_id: str,
    _: dict = Depends(require_platform_permission("platform.subscriptions.read")),
):
    rows = await call_sp("fn_platform_list_plan_features", "%s::UUID", (plan_id,))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/subscriptions/plans/{plan_id}/features")
@router.put("/subscriptions/plans/{plan_id}/features/{feature_id}")
async def upsert_plan_custom_feature(
    plan_id: str,
    body: PlanCustomFeatureRequest,
    request: Request,
    feature_id: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.subscriptions.crud.update")),
):
    payload = body.model_dump()
    payload["plan_id"] = plan_id
    if feature_id:
        payload["id"] = feature_id
    res = await call_sp("fn_platform_upsert_plan_feature", "%s::JSONB", (json.dumps(payload),)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to save custom plan feature")
    try:
        from app.cache.public_response_cache import invalidate_public_cache_prefix
        await invalidate_public_cache_prefix("pub_ops:")
    except Exception:
        pass
    await record_platform_audit(actor, "PLAN_FEATURE_SAVED", "subscription_plan_custom_features", str((res.get("data") or {}).get("id") or ""), request=request)
    return {"success": True, "data": res}


@router.delete("/subscriptions/plans/{plan_id}/features/{feature_id}")
async def delete_plan_custom_feature(
    plan_id: str,
    feature_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.delete")),
):
    res = await call_sp("fn_platform_delete_plan_feature", "%s::UUID", (feature_id,)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Custom feature not found")
    try:
        from app.cache.public_response_cache import invalidate_public_cache_prefix
        await invalidate_public_cache_prefix("pub_ops:")
    except Exception:
        pass
    await record_platform_audit(actor, "PLAN_FEATURE_DELETED", "subscription_plan_custom_features", feature_id, request=request)
    return {"success": True, "data": res}


@router.post("/subscriptions/plans/{plan_id}/clone")
async def clone_subscription_plan(
    plan_id: str,
    body: PlanCloneRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create")),
):
    res = await call_sp(
        "fn_platform_clone_plan",
        "%s::UUID, %s, %s, %s::UUID",
        (plan_id, body.code, body.name, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to clone plan"))
    try:
        from app.cache.public_response_cache import invalidate_public_cache_prefix
        await invalidate_public_cache_prefix("pub_ops:")
    except Exception:
        pass
    await record_platform_audit(actor, "SUBSCRIPTION_PLAN_CLONED", "subscription_plans", str(res.get("plan_id")), request=request)
    return {"success": True, "data": res}


@router.patch("/subscriptions/plans/{plan_id}/status")
async def toggle_subscription_plan_status(
    plan_id: str,
    body: PlanStatusToggleRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update")),
):
    res = await call_sp("fn_platform_toggle_plan_status", "%s::UUID, %s::BOOLEAN", (plan_id, body.is_active))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Plan not found"))
    try:
        from app.cache.public_response_cache import invalidate_public_cache_prefix
        await invalidate_public_cache_prefix("pub_ops:")
    except Exception:
        pass
    await record_platform_audit(actor, "SUBSCRIPTION_PLAN_STATUS_UPDATED", "subscription_plans", plan_id, request=request, metadata={"is_active": body.is_active})
    return {"success": True, "data": res}


@router.delete("/subscriptions/plans/{plan_id}")
async def delete_subscription_plan(
    plan_id: str,
    request: Request,
    force: bool = Query(False),
    reassign_plan_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.delete")),
):
    res = await call_sp("fn_platform_delete_plan", "%s::UUID, %s::BOOLEAN, %s::UUID", (plan_id, bool(force), reassign_plan_id))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=int((res or {}).get("status_code") or 400), detail=(res or {}).get("error", "Cannot delete plan"))
    try:
        from app.cache.public_response_cache import invalidate_public_cache_prefix
        await invalidate_public_cache_prefix("pub_ops:")
    except Exception:
        pass
    await record_platform_audit(actor, "SUBSCRIPTION_PLAN_DELETED", "subscription_plans", plan_id, request=request, metadata={"force": force, "reassign_plan_id": reassign_plan_id})
    return {"success": True, "data": res}


@router.post("/subscriptions/plans/bulk-action")
async def bulk_action_plans(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update", "platform.subscriptions.crud.delete")),
):
    plan_ids = [str(p) for p in (payload.get("plan_ids") or []) if p]
    action = str(payload.get("action") or "").strip().lower()
    if not plan_ids or action not in ("activate", "deactivate", "delete"):
        raise HTTPException(status_code=400, detail="plan_ids and valid action required")
    sp_res = await call_sp("fn_platform_bulk_action_plans", "%s::UUID[], %s", (plan_ids, action)) or {}
    results = sp_res.get("results") or []
    await record_platform_audit(actor, f"PLANS_BULK_{action.upper()}", "subscription_plans", None, request=request, metadata={"plan_ids": plan_ids})
    return {"success": True, "data": {"results": results}}


@router.post("/subscriptions/bulk-action")
async def bulk_action_subscriptions(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update")),
):
    institute_ids = [str(s) for s in (payload.get("institute_ids") or []) if s]
    action = str(payload.get("action") or "").strip().lower()
    reason = str(payload.get("reason") or f"Bulk subscription {action}")
    if not institute_ids or action not in ("activate", "suspend", "extend_trial"):
        raise HTTPException(status_code=400, detail="institute_ids and valid action required")
    for sid in institute_ids:
        enforce_platform_institute_scope(actor, sid)
    sp_res = await call_sp("fn_platform_bulk_action_subscriptions", "%s::UUID[], %s, %s, %s::UUID", (institute_ids, action, reason, actor["id"])) or {}
    results = sp_res.get("results") or []
    await record_platform_audit(actor, f"SUBSCRIPTIONS_BULK_{action.upper()}", "institute_subscriptions", None, reason=reason, request=request, metadata={"institute_ids": institute_ids})
    return {"success": True, "data": {"results": results}}


@router.post("/subscriptions/{institute_id}/transition")
async def transition_institute_subscription(
    institute_id: str,
    body: SubscriptionTransitionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp(
        "fn_platform_change_institute_subscription",
        "%s::UUID, %s, %s, %s, %s, %s::UUID",
        (institute_id, body.action, body.plan_code, body.billing_cycle, body.reason, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Subscription transition failed"))

    await record_platform_audit(
        actor,
        f"SUBSCRIPTION_{body.action.upper()}",
        "institute_subscriptions",
        institute_id,
        target_institute_id=institute_id,
        reason=body.reason,
        request=request,
        metadata=res,
    )
    return {"success": True, "data": res}


@router.post("/subscriptions/{institute_id}/feature-override")
async def upsert_institute_feature_override(
    institute_id: str,
    body: FeatureOverrideRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp(
        "fn_platform_upsert_feature_override",
        "%s::UUID, %s, %s::BOOLEAN, %s::INT, %s, %s::TIMESTAMPTZ, %s::UUID",
        (institute_id, body.feature_key, body.is_enabled, body.limit_override, body.reason, body.expires_at, actor["id"]),
    )
    await record_platform_audit(
        actor,
        "FEATURE_OVERRIDE_SAVED",
        "institute_feature_overrides",
        body.feature_key,
        target_institute_id=institute_id,
        reason=body.reason,
        request=request,
    )
    return {"success": True, "data": res}


@router.delete("/subscriptions/{institute_id}/feature-override/{feature_key}")
async def revert_institute_feature_override(
    institute_id: str,
    feature_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.delete")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp("fn_platform_revert_feature_override", "%s::UUID, %s", (institute_id, feature_key))
    await record_platform_audit(
        actor,
        "FEATURE_OVERRIDE_REVERTED",
        "institute_feature_overrides",
        feature_key,
        target_institute_id=institute_id,
        request=request,
    )
    return {"success": True, "data": res}


@router.get("/subscriptions/{institute_id}/entitlement")
async def get_institute_entitlement_view(
    institute_id: str,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.read")),
):
    enforce_platform_institute_scope(actor, institute_id)
    data = await call_sp("fn_platform_check_institute_entitlement", "%s::UUID, %s", (institute_id, None))
    return {"success": True, "data": data or {}}


@router.get("/billing")
async def list_billing_invoices_and_payments(
    institute_id: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    inv_sort_by: str = Query("created_at"),
    inv_sort_dir: str = Query("DESC"),
    pay_sort_by: str = Query("created_at"),
    pay_sort_dir: str = Query("DESC"),
    actor: dict = Depends(require_platform_permission("platform.subscriptions.tab.billing.view", "platform.subscriptions.read")),
):
    if institute_id:
        enforce_platform_institute_scope(actor, institute_id)
    isd = "ASC" if (inv_sort_dir or "DESC").upper() == "ASC" else "DESC"
    psd = "ASC" if (pay_sort_dir or "DESC").upper() == "ASC" else "DESC"
    data = await call_sp("fn_platform_list_billing", "%s::UUID, %s, %s, %s, %s, %s", (institute_id, status, inv_sort_by or "created_at", isd, pay_sort_by or "created_at", psd))
    return {"success": True, "data": data or {"invoices": [], "payments": []}}


@router.post("/billing/invoices")
async def create_subscription_invoice(
    body: InvoiceCreateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.billing.manage")),
):
    enforce_platform_institute_scope(actor, body.institute_id)
    res = await call_sp(
        "fn_platform_create_invoice",
        "%s::UUID, %s::UUID, %s, %s::NUMERIC, %s::NUMERIC, %s::NUMERIC, %s, %s::UUID",
        (body.institute_id, body.plan_id, body.billing_cycle, body.subtotal, body.tax_amount, body.discount_amount, body.notes, actor["id"]),
    )
    inv_id = str((res or {}).get("invoice_id") or "")
    if inv_id:
        await emit_role_notifications(
            institute_id=body.institute_id,
            roles=("super_admin", "admin", "institute_admin", "director", "owner", "accountant"),
            title="New Subscription Invoice Issued",
            message=f"A new {body.billing_cycle} subscription invoice has been generated.",
            notif_type="fee_pending",
            category="Billing",
            priority="normal",
            reference_id=inv_id,
            reference_type="subscription_invoice",
            action_url=f"/platform/billing?invoice_id={inv_id}",
            portal_scope="platform",
            exclude_user_id=str(actor["id"]),
        )
    await record_platform_audit(
        actor,
        "SUBSCRIPTION_INVOICE_CREATED",
        "subscription_invoices",
        inv_id,
        target_institute_id=body.institute_id,
        request=request,
    )
    return {"success": True, "data": res}


@router.patch("/billing/invoices/{invoice_id}/status")
async def update_invoice_status(
    invoice_id: str,
    body: InvoiceStatusUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update", "platform.billing.manage")),
):
    res = await call_sp("fn_platform_update_invoice_status", "%s::UUID, %s, %s", (invoice_id, body.status, body.notes))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to update invoice"))
    inv_rows = await exec_sql("SELECT institute_id::TEXT AS institute_id, invoice_number FROM public.subscription_invoices WHERE id = %s::UUID LIMIT 1;", (invoice_id,)) or []
    if inv_rows and inv_rows[0].get("institute_id"):
        inv_no = inv_rows[0].get("invoice_number") or "Invoice"
        await emit_role_notifications(
            institute_id=str(inv_rows[0]["institute_id"]),
            roles=("super_admin", "admin", "institute_admin", "director", "owner", "accountant"),
            title=f"Invoice {inv_no} Status: {body.status}",
            message=body.notes or f"Subscription invoice {inv_no} marked as {body.status}.",
            notif_type="payment_received" if str(body.status).lower() == "paid" else "fee_pending",
            category="Billing",
            priority="normal",
            reference_id=invoice_id,
            reference_type="subscription_invoice",
            action_url=f"/platform/billing?invoice_id={invoice_id}",
            portal_scope="platform",
            exclude_user_id=str(actor["id"]),
        )
    await record_platform_audit(actor, "INVOICE_STATUS_UPDATED", "subscription_invoices", invoice_id, request=request, metadata={"status": body.status})
    return {"success": True, "data": res}


@router.post("/billing/invoices/{invoice_id}/remind")
async def send_invoice_dunning_reminder(
    invoice_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update", "platform.billing.manage")),
):
    res = await call_sp("fn_platform_send_invoice_dunning_reminder", "%s::UUID, %s::UUID", (invoice_id, actor["id"]))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Invoice not found"))
    inv_rows = await exec_sql("SELECT institute_id::TEXT AS institute_id, invoice_number, total_amount FROM public.subscription_invoices WHERE id = %s::UUID LIMIT 1;", (invoice_id,)) or []
    if inv_rows and inv_rows[0].get("institute_id"):
        inv_no = inv_rows[0].get("invoice_number") or "Invoice"
        await emit_role_notifications(
            institute_id=str(inv_rows[0]["institute_id"]),
            roles=("super_admin", "admin", "institute_admin", "director", "owner", "accountant"),
            title=f"Payment Reminder: {inv_no}",
            message=f"Payment reminder for subscription invoice {inv_no} (Amount: {inv_rows[0].get('total_amount')}).",
            notif_type="fee_overdue",
            category="Billing",
            priority="high",
            reference_id=invoice_id,
            reference_type="subscription_invoice",
            action_url=f"/platform/billing?invoice_id={invoice_id}",
            portal_scope="platform",
            exclude_user_id=str(actor["id"]),
        )
    await record_platform_audit(actor, "INVOICE_DUNNING_REMINDER_SENT", "subscription_invoices", invoice_id, request=request)
    return {"success": True, "data": res}


@router.delete("/billing/invoices/{invoice_id}")
async def delete_void_invoice(
    invoice_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.delete", "platform.billing.manage")),
):
    await exec_sql("DELETE FROM public.subscription_invoices WHERE id = %s::UUID; DELETE FROM public.partner_invoices WHERE id = %s::UUID;", (invoice_id, invoice_id), fetch=False)
    await record_platform_audit(actor, "INVOICE_DELETED", "subscription_invoices", invoice_id, request=request)
    return {"success": True}


@router.post("/billing/invoices/bulk-action")
async def bulk_action_invoices(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update", "platform.billing.manage")),
):
    invoice_ids = [str(i) for i in (payload.get("invoice_ids") or []) if i]
    action = str(payload.get("action") or "").strip().lower()
    if not invoice_ids or action not in ("mark_paid", "void", "remind", "delete"):
        raise HTTPException(status_code=400, detail="invoice_ids and valid action required")
    bulk_res = await call_sp(
        "fn_platform_bulk_action_invoices",
        "%s::UUID[], %s, %s::UUID",
        (invoice_ids, action, actor["id"]),
    ) or {"results": []}
    results = bulk_res.get("results") or []
    await record_platform_audit(actor, f"INVOICES_BULK_{action.upper()}", "subscription_invoices", None, request=request, metadata={"invoice_ids": invoice_ids})
    return {"success": True, "data": {"results": results}}


@router.get("/billing/export")
async def export_billing_csv(
    request: Request,
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.subscriptions.read")),
):
    if institute_id:
        enforce_platform_institute_scope(actor, institute_id)
    data = await call_sp("fn_platform_list_billing", "%s::UUID, %s", (institute_id, None)) or {}
    await record_platform_audit(actor, "BILLING_EXPORT_CSV", "subscription_invoices", institute_id, request=request)
    buf = io.StringIO()
    w = SafeCsvWriter(buf)
    w.writerow(["Invoice #", "Institute", "Cycle", "Subtotal INR", "Tax INR", "Discount INR", "Total INR", "Status", "Due Date", "Paid At"])
    for inv in data.get("invoices") or []:
        w.writerow([
            inv.get("invoice_number"), inv.get("institute_name"), inv.get("billing_cycle"),
            inv.get("subtotal"), inv.get("tax_amount"), inv.get("discount_amount"),
            inv.get("total_amount"), inv.get("status"), inv.get("due_date"), inv.get("paid_at") or "",
        ])
    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=shamiit_billing_ledger.csv"},
    )


@router.post("/billing/payments/manual")
async def record_manual_subscription_payment(
    body: ManualPaymentRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.billing.manage")),
):
    enforce_platform_institute_scope(actor, body.institute_id)
    idem_key = f"manual:{body.gateway}:{body.reference_id.strip()}"
    res = await call_sp(
        "fn_platform_record_payment_idempotent",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::NUMERIC, %s, %s::BOOLEAN, %s, %s::JSONB, %s::UUID",
        (
            body.institute_id,
            body.invoice_id,
            body.gateway,
            body.reference_id,
            body.reference_id,
            idem_key,
            body.amount,
            body.status,
            body.status.lower() == "captured",
            body.failure_reason,
            json.dumps({"recorded_manually": True}),
            actor["id"],
        ),
    )
    await record_platform_audit(
        actor,
        "SUBSCRIPTION_PAYMENT_RECORDED",
        "subscription_payments",
        str((res or {}).get("payment_id")),
        target_institute_id=body.institute_id,
        request=request,
        metadata={"duplicate": bool((res or {}).get("duplicate")), "status": body.status},
    )
    return {"success": True, "data": res}


@router.get("/billing/gateway-config")
async def get_billing_gateway_config(
    _: dict = Depends(require_platform_permission("platform.subscriptions.tab.billing.view", "platform.subscriptions.read")),
):
    from app.services.payment_gateway_orchestrator import get_gateway_runtime_overview
    overview = await get_gateway_runtime_overview(refresh_vault=True)
    rzp_creds = _resolve_razorpay_credentials()
    rzp_ok = bool(rzp_creds.get("key_id") and rzp_creds.get("key_secret"))
    key_id = overview.get("razorpay_key_id") or (rzp_creds.get("key_id") if rzp_ok else "")
    return {
        "success": True,
        "data": {
            **overview,
            "razorpay_configured": bool(overview.get("razorpay_configured") or rzp_ok),
            "razorpay_key_id": key_id,
            "key_id": key_id,
        },
    }


@router.post("/billing/checkout/create-session")
async def create_prioritized_subscription_checkout(
    body: UnifiedCheckoutSessionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.billing.manage")),
):
    from app.services.payment_gateway_orchestrator import create_prioritized_checkout_session

    eff_inst = (body.institute_id or "").strip() or None
    if eff_inst:
        enforce_platform_institute_scope(actor, eff_inst)

    inv_id = (body.invoice_id or "").strip() or None
    amount_inr = float(body.amount or 0)
    inv_num = inv_id or f"shm_{secrets.token_hex(5)}"

    if inv_id:
        inv_rows = await exec_sql(
            "SELECT id::text, invoice_number, institute_id::text, total_amount, currency, billing_cycle, status FROM public.subscription_invoices WHERE id = %s::UUID LIMIT 1;",
            (inv_id,),
        )
        if not inv_rows:
            raise HTTPException(status_code=404, detail="Invoice not found")
        inv = inv_rows[0]
        if str(inv.get("status") or "").lower() == "paid":
            raise HTTPException(status_code=400, detail="Invoice is already paid")
        eff_inst = eff_inst or inv["institute_id"]
        inv_num = str(inv.get("invoice_number") or inv_id)
        if amount_inr <= 0:
            amount_inr = float(inv.get("total_amount") or 0)

    if amount_inr <= 0 and body.plan_code:
        plan_row = await call_sp("fn_partner_get_plan_defaults", "%s", (body.plan_code.strip(),))
        if isinstance(plan_row, dict) and plan_row:
            amount_inr = float(plan_row.get("current_price_inr") or 0)

    if amount_inr <= 0:
        raise HTTPException(status_code=400, detail="Valid positive payable amount is required")

    session = await create_prioritized_checkout_session(
        amount_inr=amount_inr,
        currency=body.currency or "INR",
        reference_id=inv_num,
        description=f"SHAMIIT Subscription {inv_num}",
        notes={
            "institute_id": eff_inst or "",
            "invoice_id": inv_id or "",
            "plan_code": body.plan_code or "",
            "billing_cycle": body.billing_cycle or "yearly",
            "actor_id": str(actor["id"]),
        },
        preferred_provider=body.preferred_provider,
    )
    await record_platform_audit(
        actor,
        f"{session['provider']}_CHECKOUT_INITIATED",
        "subscription_payments",
        str(session.get("payments_session_id") or session.get("order_id") or inv_num),
        target_institute_id=eff_inst,
        request=request,
        metadata={"provider": session["provider"], "amount_inr": amount_inr, "invoice_id": inv_id, "failover_used": session.get("failover_used")},
    )
    return {
        "success": True,
        "data": {
            **session,
            "invoice_id": inv_id,
            "institute_id": eff_inst,
            "prefill": {
                "name": actor.get("full_name") or "Partner Admin",
                "email": actor.get("email") or "support@shamiit.com",
            },
        },
    }


@router.post("/billing/checkout/verify-payment")
async def verify_prioritized_subscription_payment(
    body: UnifiedCheckoutVerifyRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update", "platform.billing.manage")),
):
    from app.services.payment_gateway_orchestrator import (
        normalize_provider_code,
        resolve_razorpay_credentials,
        verify_zoho_checkout_completion,
    )

    enforce_platform_institute_scope(actor, body.institute_id)
    prov = normalize_provider_code(body.gateway_provider)
    gw_name_db = "zoho_payments" if prov == "ZOHO_PAYMENTS" else "razorpay"

    if prov == "ZOHO_PAYMENTS":
        if not (body.payments_session_id or "").strip():
            raise HTTPException(status_code=400, detail="payments_session_id is required for Zoho verification")
        await verify_zoho_checkout_completion(
            payment_id=body.gateway_payment_id.strip(),
            payments_session_id=body.payments_session_id.strip(),
            signature=body.gateway_signature or "",
        )
        gw_ref_id = body.payments_session_id.strip()
    else:
        creds = resolve_razorpay_credentials(refresh_vault=True)
        if not creds["key_secret"]:
            raise HTTPException(status_code=400, detail="Razorpay API secret is not configured in Platform Vault.")
        expected_sig = hmac.new(
            creds["key_secret"].encode("utf-8"),
            f"{(body.gateway_order_id or '').strip()}|{body.gateway_payment_id.strip()}".encode("utf-8"),
            hashlib.sha256,
        ).hexdigest()
        if not hmac.compare_digest(expected_sig, (body.gateway_signature or "").strip()):
            await record_platform_audit(actor, "RAZORPAY_SIGNATURE_INVALID", "subscription_payments", body.gateway_payment_id, target_institute_id=body.institute_id, status="denied", request=request)
            raise HTTPException(status_code=400, detail="Invalid Razorpay payment signature")
        gw_ref_id = (body.gateway_order_id or "").strip()

    amount_inr = float(body.amount or 0)
    if amount_inr <= 0 and body.invoice_id:
        inv_rows = await exec_sql(
            "SELECT total_amount FROM public.subscription_invoices WHERE id = %s::UUID LIMIT 1;",
            (body.invoice_id,),
        )
        if inv_rows:
            amount_inr = float(inv_rows[0].get("total_amount") or 0)

    idem_key = f"{gw_name_db}_checkout:{body.gateway_payment_id.strip()}"
    res = await call_sp(
        "fn_platform_record_payment_idempotent",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::NUMERIC, %s, %s::BOOLEAN, %s, %s::JSONB, %s::UUID",
        (
            body.institute_id,
            body.invoice_id,
            gw_name_db,
            gw_ref_id,
            body.gateway_payment_id.strip(),
            idem_key,
            amount_inr,
            "captured",
            True,
            None,
            json.dumps({
                "verified_checkout": True,
                "gateway_provider": prov,
                "gateway_ref_id": gw_ref_id,
                "payment_id": body.gateway_payment_id.strip(),
                "plan_code": body.plan_code,
                "billing_cycle": body.billing_cycle,
            }),
            actor["id"],
        ),
    )
    await record_platform_audit(
        actor,
        f"{prov}_PAYMENT_VERIFIED",
        "subscription_payments",
        body.gateway_payment_id.strip(),
        target_institute_id=body.institute_id,
        request=request,
        metadata={"gateway_ref_id": gw_ref_id, "invoice_id": body.invoice_id, "amount_inr": amount_inr},
    )
    return {"success": True, "data": res}


@router.post("/billing/razorpay/create-order")
async def create_razorpay_subscription_order(
    body: RazorpayOrderCreateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.billing.manage")),
):
    creds = _resolve_razorpay_credentials()
    if not creds["key_id"] or not creds["key_secret"]:
        raise HTTPException(
            status_code=400,
            detail="Razorpay API credentials (RAZORPAY_KEY_ID / RAZORPAY_SECRET) are not configured in Platform Vault.",
        )

    eff_inst = (body.institute_id or "").strip() or None
    if eff_inst:
        enforce_platform_institute_scope(actor, eff_inst)

    inv_id = (body.invoice_id or "").strip() or None
    amount_inr = float(body.amount or 0)

    if inv_id:
        inv_rows = await exec_sql(
            "SELECT id::text, institute_id::text, total_amount, currency, billing_cycle, status FROM public.subscription_invoices WHERE id = %s::UUID LIMIT 1;",
            (inv_id,),
        )
        if not inv_rows:
            raise HTTPException(status_code=404, detail="Invoice not found")
        inv = inv_rows[0]
        if str(inv.get("status") or "").lower() == "paid":
            raise HTTPException(status_code=400, detail="Invoice is already paid")
        eff_inst = eff_inst or inv["institute_id"]
        if amount_inr <= 0:
            amount_inr = float(inv.get("total_amount") or 0)

    if amount_inr <= 0 and body.plan_code:
        plan_row = await call_sp("fn_partner_get_plan_defaults", "%s", (body.plan_code.strip(),))
        if isinstance(plan_row, dict) and plan_row:
            amount_inr = float(plan_row.get("current_price_inr") or 0)

    if amount_inr <= 0:
        raise HTTPException(status_code=400, detail="Valid positive payable amount is required")

    amount_paise = max(100, int(round(amount_inr * 100)))
    receipt = f"shm_{secrets.token_hex(6)}"
    notes = {
        "institute_id": eff_inst or "",
        "invoice_id": inv_id or "",
        "plan_code": body.plan_code or "",
        "billing_cycle": body.billing_cycle or "yearly",
        "actor_id": str(actor["id"]),
    }

    import razorpay
    client = razorpay.Client(auth=(creds["key_id"], creds["key_secret"]))
    try:
        rzp_order = await asyncio.to_thread(
            client.order.create,
            {
                "amount": amount_paise,
                "currency": (body.currency or "INR").upper(),
                "receipt": receipt,
                "notes": notes,
            },
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Razorpay gateway error: {str(e)}")

    await record_platform_audit(
        actor,
        "RAZORPAY_ORDER_CREATED",
        "subscription_payments",
        str(rzp_order.get("id") or receipt),
        target_institute_id=eff_inst,
        request=request,
        metadata={"amount_inr": amount_inr, "invoice_id": inv_id, "plan_code": body.plan_code},
    )
    return {
        "success": True,
        "data": {
            "order_id": rzp_order.get("id"),
            "key_id": creds["key_id"],
            "amount": amount_inr,
            "amount_paise": amount_paise,
            "currency": rzp_order.get("currency") or "INR",
            "receipt": receipt,
            "invoice_id": inv_id,
            "institute_id": eff_inst,
            "prefill": {
                "name": actor.get("full_name") or "Partner Admin",
                "email": actor.get("email") or "support@shamiit.com",
            },
        },
    }


@router.post("/billing/razorpay/verify-payment")
async def verify_razorpay_subscription_payment(
    body: RazorpayVerifyPaymentRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update", "platform.billing.manage")),
):
    enforce_platform_institute_scope(actor, body.institute_id)
    creds = _resolve_razorpay_credentials()
    if not creds["key_secret"]:
        raise HTTPException(status_code=400, detail="Razorpay API secret is not configured in Platform Vault.")

    expected_sig = hmac.new(
        creds["key_secret"].encode("utf-8"),
        f"{body.razorpay_order_id.strip()}|{body.razorpay_payment_id.strip()}".encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    if not hmac.compare_digest(expected_sig, body.razorpay_signature.strip()):
        await record_platform_audit(actor, "RAZORPAY_SIGNATURE_INVALID", "subscription_payments", body.razorpay_payment_id, target_institute_id=body.institute_id, status="denied", request=request)
        raise HTTPException(status_code=400, detail="Invalid Razorpay payment signature")

    amount_inr = float(body.amount or 0)
    if amount_inr <= 0 and body.invoice_id:
        inv_rows = await exec_sql(
            "SELECT total_amount FROM public.subscription_invoices WHERE id = %s::UUID LIMIT 1;",
            (body.invoice_id,),
        )
        if inv_rows:
            amount_inr = float(inv_rows[0].get("total_amount") or 0)

    idem_key = f"razorpay_checkout:{body.razorpay_payment_id.strip()}"
    res = await call_sp(
        "fn_platform_record_payment_idempotent",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::NUMERIC, %s, %s::BOOLEAN, %s, %s::JSONB, %s::UUID",
        (
            body.institute_id,
            body.invoice_id,
            "razorpay",
            body.razorpay_order_id.strip(),
            body.razorpay_payment_id.strip(),
            idem_key,
            amount_inr,
            "captured",
            True,
            None,
            json.dumps({
                "verified_checkout": True,
                "order_id": body.razorpay_order_id.strip(),
                "payment_id": body.razorpay_payment_id.strip(),
                "plan_code": body.plan_code,
                "billing_cycle": body.billing_cycle,
            }),
            actor["id"],
        ),
    )
    await record_platform_audit(
        actor,
        "RAZORPAY_PAYMENT_VERIFIED",
        "subscription_payments",
        body.razorpay_payment_id.strip(),
        target_institute_id=body.institute_id,
        request=request,
        metadata={"order_id": body.razorpay_order_id.strip(), "invoice_id": body.invoice_id, "amount_inr": amount_inr},
    )
    return {"success": True, "data": res}


@router.post("/billing/razorpay/create-virtual-account")
async def create_razorpay_invoice_virtual_account(
    body: RazorpayVirtualAccountRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.create", "platform.billing.manage")),
):
    eff_inst = (body.institute_id or "").strip() or None
    if eff_inst:
        enforce_platform_institute_scope(actor, eff_inst)

    inv_id = (body.invoice_id or "").strip() or None
    amount_inr = float(body.amount or 0)
    inv_num = inv_id or f"INV-{secrets.token_hex(4).upper()}"
    if inv_id:
        inv_rows = await exec_sql(
            "SELECT id::text, invoice_number, institute_id::text, total_amount, status FROM public.subscription_invoices WHERE id = %s::UUID LIMIT 1;",
            (inv_id,),
        )
        if not inv_rows:
            raise HTTPException(status_code=404, detail="Invoice not found")
        inv = inv_rows[0]
        if str(inv.get("status") or "").lower() == "paid":
            raise HTTPException(status_code=400, detail="Invoice is already paid")
        eff_inst = eff_inst or inv["institute_id"]
        inv_num = str(inv.get("invoice_number") or inv_id)
        if amount_inr <= 0:
            amount_inr = float(inv.get("total_amount") or 0)

    if amount_inr <= 0:
        raise HTTPException(status_code=400, detail="Valid positive payable amount is required")

    va = await create_razorpay_smart_collect_virtual_account(
        scope="subscription_invoice",
        reference_id=inv_id or inv_num,
        institute_id=eff_inst,
        amount_inr=amount_inr,
        description=f"SHAMIIT Invoice {inv_num} (RTGS/NEFT/IMPS)",
        customer_name=str(actor.get("full_name") or "Partner Organization"),
        notes={"institute_id": eff_inst or "", "invoice_id": inv_id or "", "invoice_number": inv_num},
    )
    await record_platform_audit(
        actor,
        "RAZORPAY_SMART_COLLECT_VA_CREATED",
        "subscription_payments",
        va["gateway_va_id"] or inv_num,
        target_institute_id=eff_inst,
        request=request,
        metadata={"amount_inr": amount_inr, "invoice_id": inv_id, "account_number": va.get("account_number")},
    )
    return {"success": True, "data": {**va, "amount_inr": amount_inr, "invoice_number": inv_num}}


@router.post("/billing/webhooks/razorpay")
async def razorpay_subscription_webhook(
    request: Request,
    x_razorpay_signature: Optional[str] = Header(None),
):
    """
    Verified, idempotent payment gateway webhook.
    Rejects missing/invalid signatures and deduplicates retries via idempotency_key.
    """
    raw_body = await request.body()
    creds = _resolve_razorpay_credentials()
    webhook_secret = creds["webhook_secret"]
    if not webhook_secret:
        raise HTTPException(status_code=503, detail="Payment webhook secret is not configured")
    if not x_razorpay_signature:
        raise HTTPException(status_code=401, detail="Missing webhook signature header")

    expected = hmac.new(webhook_secret.encode("utf-8"), raw_body, hashlib.sha256).hexdigest()
    if not hmac.compare_digest(expected, x_razorpay_signature.strip()):
        await record_platform_audit(None, "PAYMENT_WEBHOOK_INVALID_SIGNATURE", "subscription_payments", None, status="denied", request=request)
        raise HTTPException(status_code=401, detail="Invalid webhook signature")

    try:
        payload = json.loads(raw_body.decode("utf-8"))
    except Exception:
        raise HTTPException(status_code=400, detail="Invalid JSON webhook payload")

    event_name = str(payload.get("event") or "")
    pay_entity = (((payload.get("payload") or {}).get("payment") or {}).get("entity") or {})
    va_entity = (((payload.get("payload") or {}).get("virtual_account") or {}).get("entity") or {})
    va_id = str(va_entity.get("id") or "")
    notes = {**(va_entity.get("notes") or {}), **(pay_entity.get("notes") or {})}
    institute_id = notes.get("institute_id")
    invoice_id = notes.get("invoice_id")
    payment_id = pay_entity.get("id") or str(payload.get("event_id") or "")
    order_id = pay_entity.get("order_id") or ""
    amount = float(pay_entity.get("amount") or va_entity.get("amount_paid") or 0) / 100.0
    utr = str(((pay_entity.get("acquirer_data") or {}).get("utr") or ""))

    if va_id:
        from app.services.db_pool import exec_one as _exec_one, exec_sql as _exec_sql
        va_rec = await _exec_one(
            "SELECT id::text, scope, reference_id, institute_id::text FROM public.razorpay_virtual_accounts WHERE gateway_va_id = %s LIMIT 1;",
            (va_id,),
        )
        await _exec_sql(
            """
            UPDATE public.razorpay_virtual_accounts
            SET amount_paid = COALESCE(amount_paid, 0) + %s,
                status = CASE WHEN %s >= COALESCE(NULLIF(amount_expected, 0), %s) THEN 'paid' ELSE 'partially_paid' END,
                last_payment_id = COALESCE(NULLIF(%s, ''), last_payment_id),
                last_utr = COALESCE(NULLIF(%s, ''), last_utr)
            WHERE gateway_va_id = %s;
            """,
            (amount, amount, amount, str(payment_id), utr, va_id),
            fetch=False,
        )
        if va_rec:
            if va_rec["scope"] == "subscription_invoice":
                institute_id = institute_id or va_rec.get("institute_id")
                invoice_id = invoice_id or va_rec.get("reference_id")
            elif va_rec["scope"] == "shop_order":
                await _exec_sql(
                    "UPDATE public.website_cart_orders SET status = 'paid', payment_method_pref = CONCAT('Smart Collect NEFT/RTGS (', %s, ')'), updated_at = NOW() WHERE order_ref = %s;",
                    (str(utr or payment_id or va_id), va_rec["reference_id"]),
                    fetch=False,
                )
                return {"success": True, "routed_to": "shop_order_smart_collect", "order_ref": va_rec["reference_id"]}

    if not institute_id and (notes.get("application_id") or order_id or va_id):
        from app.services.db_pool import exec_one as _exec_one, exec_sql as _exec_sql
        p_pay = await _exec_one(
            """
            SELECT id::text, application_id::text, partner_id::text, transaction_ref, plan_code,
                   base_amount::float8, zone_surcharge::float8, tax_amount::float8, total_amount::float8, status
            FROM public.partner_payments
            WHERE (NULLIF(%s, '') IS NOT NULL AND gateway_virtual_account_id = %s)
               OR (NULLIF(%s, '') IS NOT NULL AND gateway_order_id = %s)
               OR (NULLIF(%s, '') IS NOT NULL AND application_id::text = %s)
            ORDER BY created_at DESC LIMIT 1;
            """,
            (va_id, va_id, order_id, order_id, str(notes.get("application_id") or ""), str(notes.get("application_id") or "")),
        )
        if p_pay:
            if "failed" in event_name.lower():
                await _exec_sql(
                    "UPDATE public.partner_payments SET status = 'failed', failure_reason = %s, updated_at = NOW() WHERE id = %s::uuid;",
                    (str(pay_entity.get("error_description") or "Gateway payment failed"), p_pay["id"]),
                    fetch=False,
                )
                return {"success": True, "routed_to": "partner_onboarding", "payment_status": "failed"}
            from app.routers.partner_onboarding import _finalize_verified_payment
            res_onb = await _finalize_verified_payment(pay_row=p_pay, gateway_payment_id=str(payment_id or utr or va_id), sig_verified=True)
            return {"success": True, "routed_to": "partner_onboarding_smart_collect" if va_id else "partner_onboarding", "data": res_onb}

    if not institute_id and notes.get("order_ref") and "captured" in event_name.lower():
        from app.services.db_pool import exec_sql as _exec_sql
        await _exec_sql(
            "UPDATE public.website_cart_orders SET status = 'paid', payment_method_pref = CONCAT('Razorpay Paid (', %s, ')'), updated_at = NOW() WHERE order_ref = %s;",
            (str(payment_id), str(notes["order_ref"])),
            fetch=False,
        )
        return {"success": True, "routed_to": "shop_order", "order_ref": str(notes["order_ref"])}

    if not institute_id or not payment_id:
        raise HTTPException(status_code=400, detail="Webhook missing institute_id note or payment id")

    status = "captured" if event_name in ("payment.captured", "invoice.paid") else ("failed" if "failed" in event_name else "pending")
    idem_key = f"razorpay:{event_name}:{payment_id}"
    res = await call_sp(
        "fn_platform_record_payment_idempotent",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::NUMERIC, %s, %s::BOOLEAN, %s, %s::JSONB, %s::UUID",
        (
            institute_id,
            invoice_id,
            "razorpay",
            order_id,
            payment_id,
            idem_key,
            amount,
            status,
            True,
            pay_entity.get("error_description"),
            json.dumps(payload),
            None,
        ),
    )
    await record_platform_audit(
        None,
        "PAYMENT_WEBHOOK_PROCESSED",
        "subscription_payments",
        payment_id,
        target_institute_id=institute_id,
        request=request,
        metadata={"event": event_name, "duplicate": bool((res or {}).get("duplicate"))},
    )
    return {"success": True, "data": res}


@router.post("/billing/webhooks/zoho")
async def zoho_subscription_webhook(
    request: Request,
    x_zoho_webhook_signature: Optional[str] = Header(None, alias="X-Zoho-Webhook-Signature"),
):
    """
    Verified, idempotent Zoho Payments webhook (`X-Zoho-Webhook-Signature: t=<ms>,v=<hex>`).
    Routes settled events across SaaS Subscriptions, Partner Onboarding & Store Checkout.
    """
    from app.services.payment_gateway_orchestrator import (
        resolve_zoho_credentials,
        verify_zoho_webhook_signature,
    )

    raw_body = await request.body()
    if not x_zoho_webhook_signature:
        raise HTTPException(status_code=401, detail="Missing X-Zoho-Webhook-Signature header")
    zoho_creds = resolve_zoho_credentials(refresh_vault=True)
    if not zoho_creds["signing_key"]:
        raise HTTPException(status_code=503, detail="Zoho Payments webhook signing key is not configured in Vault")

    if not verify_zoho_webhook_signature(
        raw_body=raw_body,
        header_value=x_zoho_webhook_signature,
        signing_key=zoho_creds["signing_key"],
    ):
        await record_platform_audit(None, "ZOHO_WEBHOOK_INVALID_SIGNATURE", "subscription_payments", None, status="denied", request=request)
        raise HTTPException(status_code=401, detail="Invalid Zoho webhook signature")

    try:
        payload = json.loads(raw_body.decode("utf-8"))
    except Exception:
        raise HTTPException(status_code=400, detail="Invalid JSON webhook payload")

    event_type = str(payload.get("event_type") or payload.get("event") or "").lower()
    ev_obj = payload.get("event_object") or payload.get("data") or payload
    pay_obj = ev_obj.get("payment") or ev_obj.get("payments") or ev_obj
    payment_id = str(pay_obj.get("payment_id") or pay_obj.get("id") or payload.get("event_id") or "")
    session_id = str(pay_obj.get("payments_session_id") or "")
    amount = float(pay_obj.get("amount") or 0)
    raw_meta = pay_obj.get("meta_data") or []
    notes: Dict[str, str] = {}
    if isinstance(raw_meta, list):
        for item in raw_meta:
            if isinstance(item, dict) and item.get("key"):
                notes[str(item["key"])] = str(item.get("value") or "")
    elif isinstance(raw_meta, dict):
        notes = {str(k): str(v or "") for k, v in raw_meta.items()}

    if not notes.get("institute_id") and (notes.get("application_id") or session_id):
        from app.services.db_pool import exec_one as _exec_one, exec_sql as _exec_sql
        p_pay = await _exec_one(
            """
            SELECT id::text, application_id::text, partner_id::text, transaction_ref, plan_code,
                   base_amount::float8, zone_surcharge::float8, tax_amount::float8, total_amount::float8, status
            FROM public.partner_payments
            WHERE (NULLIF(%s, '') IS NOT NULL AND gateway_session_id = %s)
               OR (NULLIF(%s, '') IS NOT NULL AND application_id::text = %s)
            ORDER BY created_at DESC LIMIT 1;
            """,
            (session_id, session_id, notes.get("application_id") or "", notes.get("application_id") or ""),
        )
        if p_pay:
            if "fail" in event_type:
                await _exec_sql(
                    "UPDATE public.partner_payments SET status = 'failed', failure_reason = 'Zoho payment failed', updated_at = NOW() WHERE id = %s::uuid;",
                    (p_pay["id"],),
                    fetch=False,
                )
                return {"success": True, "routed_to": "partner_onboarding", "payment_status": "failed"}
            from app.routers.partner_onboarding import _finalize_verified_payment
            res_onb = await _finalize_verified_payment(pay_row=p_pay, gateway_payment_id=payment_id or session_id, sig_verified=True)
            return {"success": True, "routed_to": "partner_onboarding_zoho", "data": res_onb}

    if not notes.get("institute_id") and notes.get("order_ref") and ("succeed" in event_type or "paid" in event_type):
        from app.services.db_pool import exec_sql as _exec_sql
        await _exec_sql(
            """
            UPDATE public.website_cart_orders
            SET status = 'paid',
                payment_gateway = 'ZOHO_PAYMENTS',
                gateway_session_id = COALESCE(NULLIF(%s, ''), gateway_session_id),
                gateway_payment_id = COALESCE(NULLIF(%s, ''), gateway_payment_id),
                payment_method_pref = CONCAT('Zoho Payments Paid (', %s, ')'),
                updated_at = NOW()
            WHERE order_ref = %s;
            """,
            (session_id, payment_id, payment_id, notes["order_ref"]),
            fetch=False,
        )
        return {"success": True, "routed_to": "shop_order_zoho", "order_ref": notes["order_ref"]}

    institute_id = notes.get("institute_id")
    invoice_id = notes.get("invoice_id")
    if not institute_id or not payment_id:
        return {"success": True, "ignored": True, "reason": "No matching subscription/partner/shop metadata"}

    status = "captured" if ("succeed" in event_type or "paid" in event_type or "capture" in event_type) else ("failed" if "fail" in event_type else "pending")
    idem_key = f"zoho_payments:{event_type or 'event'}:{payment_id}"
    res = await call_sp(
        "fn_platform_record_payment_idempotent",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::NUMERIC, %s, %s::BOOLEAN, %s, %s::JSONB, %s::UUID",
        (
            institute_id,
            invoice_id,
            "zoho_payments",
            session_id,
            payment_id,
            idem_key,
            amount,
            status,
            True,
            pay_obj.get("failure_reason"),
            json.dumps(payload),
            None,
        ),
    )
    await record_platform_audit(
        None,
        "ZOHO_WEBHOOK_PROCESSED",
        "subscription_payments",
        payment_id,
        target_institute_id=institute_id,
        request=request,
        metadata={"event": event_type, "duplicate": bool((res or {}).get("duplicate"))},
    )
    return {"success": True, "data": res}
