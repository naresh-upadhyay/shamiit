"""
Unified Multi-Gateway Payment Orchestrator (Razorpay + Zoho Payments)
=====================================================================
Centralizes:
- Dynamic gateway priority & failover routing from `platform_settings` (`payment_gateway`)
- Encrypted Vault + env credential resolution (`platform_vault_secrets` + `vault.secrets` + `env`)
- Zoho Payments India / Multi-DC OAuth + `/paymentsessions` + HMAC verification + Webhooks
- Razorpay `/orders` + HMAC verification
- Unified checkout session creation, signature verification & live diagnostics
"""

from __future__ import annotations

import asyncio
import hashlib
import hmac
import json
import logging
import os
import time
from typing import Any, Dict, List, Optional, Tuple

import httpx
from fastapi import HTTPException

from app.config import settings
from app.services.db_pool import call_sp, exec_one, exec_sql

logger = logging.getLogger(__name__)

SUPPORTED_GATEWAYS = ("RAZORPAY", "ZOHO_PAYMENTS")

# In-memory short cache for Zoho OAuth access tokens keyed by (domain, client_id, refresh_hash)
_ZOHO_TOKEN_CACHE: Dict[str, Tuple[str, float]] = {}

_ZOHO_ACCOUNTS_HOSTS = {
    "IN": "https://accounts.zoho.in",
    "US": "https://accounts.zoho.com",
    "EU": "https://accounts.zoho.eu",
    "AU": "https://accounts.zoho.com.au",
    "UK": "https://accounts.zoho.uk",
}

_ZOHO_PAY_HOSTS = {
    "IN": "https://payments.zoho.in",
    "US": "https://payments.zoho.com",
    "EU": "https://payments.zoho.eu",
    "AU": "https://payments.zoho.com.au",
    "UK": "https://payments.zoho.uk",
}

_ZOHO_SANDBOX_PAY_HOSTS = {
    "IN": "https://paymentssandbox.zoho.in",
    "US": "https://paymentssandbox.zoho.com",
    "EU": "https://paymentssandbox.zoho.eu",
    "AU": "https://paymentssandbox.zoho.com.au",
    "UK": "https://paymentssandbox.zoho.uk",
}


def _zoho_pay_base(dc: str, is_sandbox: bool = False) -> str:
    dc_upper = (dc or "IN").upper()
    if is_sandbox:
        return _ZOHO_SANDBOX_PAY_HOSTS.get(dc_upper, "https://paymentssandbox.zoho.in")
    return _ZOHO_PAY_HOSTS.get(dc_upper, "https://payments.zoho.in")


def _vault_enc_key() -> str:
    from app.services.vault_crypto import get_vault_encryption_key
    return get_vault_encryption_key()


def refresh_env_from_vault() -> Dict[str, str]:
    """Synchronously hydrate os.environ & Settings from active Vault secrets."""
    try:
        from app.services.supabase_client import (
            apply_vault_secrets_to_env,
            load_active_vault_secrets_sync,
        )
        vmap = load_active_vault_secrets_sync()
        if vmap:
            apply_vault_secrets_to_env(vmap)
            return vmap
    except Exception as exc:
        logger.debug("[payment_orchestrator] Vault refresh skipped: %s", exc)
    return {}


def normalize_provider_code(raw: Optional[str]) -> str:
    val = (raw or "").strip().upper()
    if val in ("ZOHO", "ZOHO_PAY", "ZOHO_PAYMENTS", "ZOHOPAY"):
        return "ZOHO_PAYMENTS"
    if val in ("RAZORPAY", "RZP", "RAZORPAY_SMART_COLLECT"):
        return "RAZORPAY"
    return val or "RAZORPAY"


def resolve_razorpay_credentials(refresh_vault: bool = True) -> Dict[str, str]:
    if refresh_vault:
        refresh_env_from_vault()
    key_id = (
        os.environ.get("RAZORPAY_KEY_ID")
        or getattr(settings, "RAZORPAY_KEY_ID", "")
        or ""
    ).strip()
    key_secret = (
        os.environ.get("RAZORPAY_SECRET")
        or os.environ.get("RAZORPAY_KEY_SECRET")
        or getattr(settings, "RAZORPAY_SECRET", "")
        or ""
    ).strip()
    webhook_secret = (
        os.environ.get("RAZORPAY_WEBHOOK_SECRET")
        or getattr(settings, "RAZORPAY_WEBHOOK_SECRET", "")
        or os.environ.get("PARTNER_PAYMENT_WEBHOOK_SECRET")
        or key_secret
    ).strip()
    mode = (
        "test"
        if key_id.startswith("rzp_test_")
        else ("live" if key_id.startswith("rzp_live_") else ("configured" if (key_id and key_secret) else "unconfigured"))
    )
    return {
        "provider": "RAZORPAY",
        "key_id": key_id,
        "key_secret": key_secret,
        "webhook_secret": webhook_secret,
        "configured": "true" if (key_id and key_secret) else "false",
        "mode": mode,
    }


def resolve_zoho_credentials(refresh_vault: bool = True, dc_override: Optional[str] = None) -> Dict[str, str]:
    if refresh_vault:
        refresh_env_from_vault()
    account_id = (
        os.environ.get("ZOHO_PAYMENTS_ACCOUNT_ID")
        or os.environ.get("ZOHO_ACCOUNT_ID")
        or ""
    ).strip()
    api_key = (
        os.environ.get("ZOHO_PAYMENTS_API_KEY")
        or os.environ.get("ZOHO_API_KEY")
        or ""
    ).strip()
    signing_key = (
        os.environ.get("ZOHO_PAYMENTS_SIGNING_KEY")
        or os.environ.get("ZOHO_PAYMENTS_WEBHOOK_SECRET")
        or os.environ.get("ZOHO_SIGNING_KEY")
        or ""
    ).strip()
    client_id = (
        os.environ.get("ZOHO_PAYMENTS_CLIENT_ID")
        or os.environ.get("ZOHO_CLIENT_ID")
        or ""
    ).strip()
    client_secret = (
        os.environ.get("ZOHO_PAYMENTS_CLIENT_SECRET")
        or os.environ.get("ZOHO_CLIENT_SECRET")
        or ""
    ).strip()
    refresh_token = (
        os.environ.get("ZOHO_PAYMENTS_REFRESH_TOKEN")
        or os.environ.get("ZOHO_REFRESH_TOKEN")
        or ""
    ).strip()
    oauth_token = (
        os.environ.get("ZOHO_PAYMENTS_OAUTH_TOKEN")
        or os.environ.get("ZOHO_ACCESS_TOKEN")
        or ""
    ).strip()
    domain = (
        dc_override
        or os.environ.get("ZOHO_PAYMENTS_DOMAIN")
        or "IN"
    ).strip().upper()
    if domain not in _ZOHO_PAY_HOSTS:
        domain = "IN"

    has_server_auth = bool(oauth_token or (client_id and client_secret and refresh_token))
    has_widget_keys = bool(account_id and api_key)
    configured = bool(has_widget_keys and has_server_auth)
    return {
        "provider": "ZOHO_PAYMENTS",
        "account_id": account_id,
        "api_key": api_key,
        "signing_key": signing_key,
        "client_id": client_id,
        "client_secret": client_secret,
        "refresh_token": refresh_token,
        "oauth_token": oauth_token,
        "domain": domain,
        "has_widget_keys": "true" if has_widget_keys else "false",
        "has_server_auth": "true" if has_server_auth else "false",
        "has_signing_key": "true" if signing_key else "false",
        "configured": "true" if configured else "false",
    }


async def load_payment_gateway_settings() -> Dict[str, Any]:
    row = await exec_one(
        "SELECT value_json FROM public.platform_settings WHERE setting_key = 'payment_gateway' LIMIT 1;"
    )
    raw = dict((row or {}).get("value_json") or {})
    primary = normalize_provider_code(str(raw.get("provider") or "RAZORPAY"))

    raw_order = raw.get("priority_order")
    order: List[str] = []
    if isinstance(raw_order, list):
        for item in raw_order:
            code = normalize_provider_code(str(item))
            if code in SUPPORTED_GATEWAYS and code not in order:
                order.append(code)
    if primary in SUPPORTED_GATEWAYS and primary not in order:
        order.insert(0, primary)
    for g in SUPPORTED_GATEWAYS:
        if g not in order:
            order.append(g)

    gateways_cfg = dict(raw.get("gateways") or {})
    rzp_cfg = dict(gateways_cfg.get("RAZORPAY") or {})
    zoho_cfg = dict(gateways_cfg.get("ZOHO_PAYMENTS") or {})
    gateways_cfg["RAZORPAY"] = {
        "enabled": rzp_cfg.get("enabled", True) is not False,
        "mode": str(rzp_cfg.get("mode") or raw.get("mode") or "test").lower(),
        "priority": order.index("RAZORPAY") + 1,
        "smart_collect_enabled": rzp_cfg.get("smart_collect_enabled", True) is not False,
    }
    gateways_cfg["ZOHO_PAYMENTS"] = {
        "enabled": zoho_cfg.get("enabled", True) is not False,
        "mode": str(zoho_cfg.get("mode") or raw.get("mode") or "test").lower(),
        "priority": order.index("ZOHO_PAYMENTS") + 1,
        "domain": str(zoho_cfg.get("domain") or "IN").upper(),
    }

    return {
        "primary_provider": order[0],
        "priority_order": order,
        "failover_enabled": raw.get("failover_enabled", True) is not False,
        "allow_customer_gateway_choice": raw.get("allow_customer_gateway_choice", False) is True,
        "mode": str(raw.get("mode") or "test").lower(),
        "currency": str(raw.get("currency") or "INR").upper(),
        "tax_percent": float(raw.get("tax_percent") or 18.0),
        "upi_enabled": raw.get("upi_enabled", True) is not False,
        "gateways": gateways_cfg,
    }


async def get_gateway_runtime_overview(refresh_vault: bool = True) -> Dict[str, Any]:
    cfg = await load_payment_gateway_settings()
    if refresh_vault:
        refresh_env_from_vault()
    rzp = resolve_razorpay_credentials(refresh_vault=False)
    zoho = resolve_zoho_credentials(
        refresh_vault=False,
        dc_override=cfg["gateways"]["ZOHO_PAYMENTS"].get("domain"),
    )

    cred_map = {
        "RAZORPAY": {
            "provider": "RAZORPAY",
            "label": "Razorpay & Smart Collect",
            "enabled": cfg["gateways"]["RAZORPAY"]["enabled"],
            "priority": cfg["priority_order"].index("RAZORPAY") + 1,
            "configured": rzp["configured"] == "true",
            "mode": rzp["mode"] if rzp["configured"] == "true" else cfg["gateways"]["RAZORPAY"]["mode"],
            "key_id_masked": f"{rzp['key_id'][:9]}••••" if rzp["key_id"] else "",
            "smart_collect_enabled": cfg["gateways"]["RAZORPAY"]["smart_collect_enabled"],
            "vault_keys": {
                "RAZORPAY_KEY_ID": bool(rzp["key_id"]),
                "RAZORPAY_SECRET": bool(rzp["key_secret"]),
                "RAZORPAY_WEBHOOK_SECRET": bool(os.environ.get("RAZORPAY_WEBHOOK_SECRET") or getattr(settings, "RAZORPAY_WEBHOOK_SECRET", "")),
            },
        },
        "ZOHO_PAYMENTS": {
            "provider": "ZOHO_PAYMENTS",
            "label": "Zoho Payments",
            "enabled": cfg["gateways"]["ZOHO_PAYMENTS"]["enabled"],
            "priority": cfg["priority_order"].index("ZOHO_PAYMENTS") + 1,
            "configured": zoho["configured"] == "true",
            "widget_ready": zoho["has_widget_keys"] == "true",
            "server_oauth_ready": zoho["has_server_auth"] == "true",
            "mode": cfg["gateways"]["ZOHO_PAYMENTS"]["mode"],
            "is_sandbox": cfg["gateways"]["ZOHO_PAYMENTS"]["mode"] in ("sandbox", "test"),
            "domain": zoho["domain"],
            "account_id": zoho["account_id"],
            "vault_keys": {
                "ZOHO_PAYMENTS_ACCOUNT_ID": bool(zoho["account_id"]),
                "ZOHO_PAYMENTS_API_KEY": bool(zoho["api_key"]),
                "ZOHO_PAYMENTS_SIGNING_KEY": bool(zoho["signing_key"]),
                "ZOHO_PAYMENTS_CLIENT_ID": bool(zoho["client_id"]),
                "ZOHO_PAYMENTS_CLIENT_SECRET": bool(zoho["client_secret"]),
                "ZOHO_PAYMENTS_REFRESH_TOKEN": bool(zoho["refresh_token"]),
            },
        },
    }

    ordered = [cred_map[g] for g in cfg["priority_order"] if g in cred_map]
    active_primary = next((g["provider"] for g in ordered if g["enabled"] and g["configured"]), ordered[0]["provider"])

    return {
        **cfg,
        "active_primary": active_primary,
        "ordered_gateways": ordered,
        "razorpay_configured": cred_map["RAZORPAY"]["configured"],
        "razorpay_key_id": rzp["key_id"] if cred_map["RAZORPAY"]["configured"] else "",
        "zoho_configured": cred_map["ZOHO_PAYMENTS"]["configured"],
        "zoho_widget_ready": cred_map["ZOHO_PAYMENTS"]["widget_ready"],
        "zoho_is_sandbox": cred_map["ZOHO_PAYMENTS"]["is_sandbox"],
        "zoho_account_id": zoho["account_id"],
        "zoho_api_key": zoho["api_key"] if cred_map["ZOHO_PAYMENTS"]["widget_ready"] else "",
        "zoho_domain": zoho["domain"],
    }


async def save_gateway_vault_credentials(
    *,
    provider: str,
    secrets_payload: Dict[str, str],
    actor_id: Optional[str],
    environment: str = "production",
) -> Dict[str, Any]:
    """Persist encrypted Razorpay or Zoho Payments credentials directly into Platform Vault."""
    prov = normalize_provider_code(provider)
    if prov not in SUPPORTED_GATEWAYS:
        raise HTTPException(status_code=400, detail=f"Unsupported gateway provider: {provider}")

    allowed_keys = {
        "RAZORPAY": {
            "RAZORPAY_KEY_ID": ("api_key", "Razorpay Merchant Key ID"),
            "RAZORPAY_SECRET": ("api_key", "Razorpay Merchant Key Secret"),
            "RAZORPAY_WEBHOOK_SECRET": ("webhook", "Razorpay Webhook Signing Secret"),
        },
        "ZOHO_PAYMENTS": {
            "ZOHO_PAYMENTS_ACCOUNT_ID": ("other", "Zoho Payments Merchant Account ID"),
            "ZOHO_PAYMENTS_API_KEY": ("api_key", "Zoho Payments Frontend API Key"),
            "ZOHO_PAYMENTS_SIGNING_KEY": ("webhook", "Zoho Payments Signing & Webhook Key"),
            "ZOHO_PAYMENTS_CLIENT_ID": ("oauth", "Zoho OAuth Client ID"),
            "ZOHO_PAYMENTS_CLIENT_SECRET": ("oauth", "Zoho OAuth Client Secret"),
            "ZOHO_PAYMENTS_REFRESH_TOKEN": ("oauth", "Zoho OAuth Refresh Token (ZohoPay scope)"),
            "ZOHO_PAYMENTS_OAUTH_TOKEN": ("oauth", "Zoho Payments Direct Access Token (optional)"),
            "ZOHO_PAYMENTS_DOMAIN": ("other", "Zoho Payments Data Center (IN / US / EU / AU / UK)"),
        },
    }[prov]

    secret_path = "billing/razorpay" if prov == "RAZORPAY" else "billing/zoho-payments"
    env_clean = environment.strip().lower()
    if env_clean not in ("production", "staging", "development", "sandbox"):
        env_clean = "production"

    enc_key = _vault_enc_key()
    saved: List[str] = []
    for k, raw_val in (secrets_payload or {}).items():
        key_name = k.strip().upper()
        if key_name not in allowed_keys:
            continue
        val = (raw_val or "").strip()
        if not val or val == "********" or val.endswith("••••"):
            continue
        stype, desc = allowed_keys[key_name]
        existing = await exec_one(
            "SELECT id::text FROM public.platform_vault_secrets WHERE UPPER(secret_name) = %s LIMIT 1;",
            (key_name,),
        )
        res = await call_sp(
            "fn_platform_upsert_vault_secret",
            "%s::UUID, %s, %s, %s, %s, %s, %s, %s, %s::UUID",
            (
                existing["id"] if existing else None,
                key_name,
                val,
                secret_path,
                stype,
                env_clean,
                desc,
                enc_key,
                actor_id,
            ),
        )
        if not isinstance(res, dict) or not res.get("success"):
            raise HTTPException(
                status_code=400,
                detail=(res or {}).get("error") or f"Failed to store {key_name} in Vault",
            )
        saved.append(key_name)

    from app.services.supabase_client import sync_vault_secrets_to_environ
    await sync_vault_secrets_to_environ()

    # Keep platform_settings.has_* flags synchronized accurately
    overview = await get_gateway_runtime_overview(refresh_vault=True)
    has_any_secret = bool(overview["razorpay_configured"] or overview["zoho_configured"])
    await exec_sql(
        """
        UPDATE public.platform_settings
        SET value_json = COALESCE(value_json, '{}'::jsonb) || jsonb_build_object(
            'has_api_secret', %s::boolean,
            'has_webhook_secret', %s::boolean
        ),
        updated_at = NOW()
        WHERE setting_key = 'payment_gateway';
        """,
        (
            has_any_secret,
            bool(
                resolve_razorpay_credentials(refresh_vault=False)["webhook_secret"]
                or resolve_zoho_credentials(refresh_vault=False)["signing_key"]
            ),
        ),
        fetch=False,
    )
    return {"saved_keys": saved, "overview": overview}


async def get_zoho_access_token(creds: Dict[str, str]) -> str:
    """Resolve Zoho OAuth access token via direct token override or refresh_token exchange."""
    if creds.get("oauth_token"):
        return creds["oauth_token"]

    dc = (creds.get("domain") or "IN").upper()
    client_id = creds.get("client_id") or ""
    client_secret = creds.get("client_secret") or ""
    refresh_token = creds.get("refresh_token") or ""
    if not (client_id and client_secret and refresh_token):
        raise HTTPException(
            status_code=503,
            detail="Zoho Payments OAuth credentials (ZOHO_PAYMENTS_CLIENT_ID, ZOHO_PAYMENTS_CLIENT_SECRET, ZOHO_PAYMENTS_REFRESH_TOKEN) are not configured in Platform Vault.",
        )

    cache_key = f"{dc}:{client_id}:{hashlib.sha256(refresh_token.encode()).hexdigest()[:12]}"
    cached = _ZOHO_TOKEN_CACHE.get(cache_key)
    now = time.time()
    if cached and cached[1] > now + 60:
        return cached[0]

    accounts_url = f"{_ZOHO_ACCOUNTS_HOSTS.get(dc, 'https://accounts.zoho.in')}/oauth/v2/token"
    async with httpx.AsyncClient(timeout=15.0) as client:
        resp = await client.post(
            accounts_url,
            data={
                "grant_type": "refresh_token",
                "client_id": client_id,
                "client_secret": client_secret,
                "refresh_token": refresh_token,
            },
        )
    data = {}
    try:
        data = resp.json()
    except Exception:
        pass
    token = str(data.get("access_token") or "").strip()
    if resp.status_code != 200 or not token:
        err_msg = data.get("error") or resp.text[:160]
        raise HTTPException(status_code=502, detail=f"Zoho OAuth token refresh failed: {err_msg}")

    expires_in = float(data.get("expires_in") or 3600)
    _ZOHO_TOKEN_CACHE[cache_key] = (token, now + max(120.0, expires_in - 60.0))
    return token


async def create_zoho_payment_session(
    *,
    amount_inr: float,
    currency: str = "INR",
    reference_id: str,
    description: str,
    metadata: Optional[Dict[str, str]] = None,
    dc_override: Optional[str] = None,
    is_sandbox: Optional[bool] = None,
) -> Dict[str, Any]:
    """Create a Zoho Payments Session (`/paymentsessions`) ready for `ZPayments.requestPaymentMethod()`."""
    creds = resolve_zoho_credentials(refresh_vault=True, dc_override=dc_override)
    if not creds["account_id"] or not creds["api_key"]:
        raise HTTPException(
            status_code=503,
            detail="Zoho Payments Account ID & API Key are not configured in Platform Vault.",
        )

    if is_sandbox is None:
        cfg = await load_payment_gateway_settings()
        is_sandbox = cfg["gateways"]["ZOHO_PAYMENTS"].get("mode", "test") in ("sandbox", "test")

    token = await get_zoho_access_token(creds)
    dc = creds["domain"]
    pay_base = _zoho_pay_base(dc, is_sandbox=bool(is_sandbox))
    meta_list = [
        {"key": str(k)[:40], "value": str(v)[:200]}
        for k, v in (metadata or {}).items()
        if str(v or "").strip()
    ]
    if "reference_id" not in (metadata or {}):
        meta_list.append({"key": "reference_id", "value": reference_id[:120]})

    payload = {
        "amount": f"{round(float(amount_inr), 2):.2f}",
        "currency": (currency or "INR").upper(),
        "description": description[:240],
        "reference_number": reference_id[:64],
        "meta_data": meta_list,
    }
    async with httpx.AsyncClient(timeout=15.0) as client:
        resp = await client.post(
            f"{pay_base}/api/v1/paymentsessions",
            params={"account_id": creds["account_id"]},
            headers={
                "Authorization": f"Zoho-oauthtoken {token}",
                "Content-Type": "application/json",
            },
            json=payload,
        )
    body = {}
    try:
        body = resp.json()
    except Exception:
        pass
    sess_obj = body.get("payments_session") or body.get("payments") or body.get("data") or body
    session_id = str(sess_obj.get("payments_session_id") or body.get("payments_session_id") or "").strip()
    if resp.status_code not in (200, 201) or not session_id:
        msg = body.get("message") or resp.text[:180]
        raise HTTPException(status_code=502, detail=f"Zoho Payments session error: {msg}")

    return {
        "provider": "ZOHO_PAYMENTS",
        "payments_session_id": session_id,
        "account_id": creds["account_id"],
        "api_key": creds["api_key"],
        "domain": dc,
        "is_sandbox": bool(is_sandbox),
        "amount": f"{round(float(amount_inr), 2):.2f}",
        "amount_inr": round(float(amount_inr), 2),
        "currency": (currency or "INR").upper(),
        "expiry_time": sess_obj.get("expiry_time"),
        "description": description,
    }


def verify_zoho_payment_signature(
    *,
    payment_id: str,
    payments_session_id: str,
    signature: str,
    signing_key: Optional[str] = None,
) -> bool:
    """Verify HMAC-SHA256 signature `payment_id|payments_session_id` returned by Zoho Payments widget."""
    key = (signing_key or resolve_zoho_credentials()["signing_key"]).strip()
    if not key or not signature:
        return False
    msg = f"{payment_id.strip()}|{payments_session_id.strip()}".encode("utf-8")
    expected = hmac.new(key.encode("utf-8"), msg, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected.lower(), signature.strip().lower())


def verify_zoho_webhook_signature(
    *,
    raw_body: bytes,
    header_value: str,
    signing_key: Optional[str] = None,
) -> bool:
    """Verify Zoho `X-Zoho-Webhook-Signature: t=<ms>,v=<hex>` against `t + '.' + raw_body`."""
    key = (signing_key or resolve_zoho_credentials()["signing_key"]).strip()
    if not key or not header_value:
        return False
    parts = {}
    for seg in header_value.split(","):
        if "=" in seg:
            k, v = seg.split("=", 1)
            parts[k.strip()] = v.strip()
    ts = parts.get("t", "")
    sig = parts.get("v", "")
    if not ts or not sig:
        return False
    signed_payload = ts.encode("utf-8") + b"." + raw_body
    expected = hmac.new(key.encode("utf-8"), signed_payload, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected.lower(), sig.lower())


async def fetch_zoho_payment_status(payment_id: str, is_sandbox: Optional[bool] = None) -> Optional[Dict[str, Any]]:
    """Optionally verify Zoho payment record directly from Zoho Payments REST API."""
    creds = resolve_zoho_credentials(refresh_vault=True)
    if not (creds["account_id"] and (creds["oauth_token"] or (creds["client_id"] and creds["client_secret"] and creds["refresh_token"]))):
        return None
    if is_sandbox is None:
        cfg = await load_payment_gateway_settings()
        is_sandbox = cfg["gateways"]["ZOHO_PAYMENTS"].get("mode", "test") in ("sandbox", "test")
    token = await get_zoho_access_token(creds)
    pay_base = _zoho_pay_base(creds["domain"], is_sandbox=bool(is_sandbox))
    async with httpx.AsyncClient(timeout=12.0) as client:
        resp = await client.get(
            f"{pay_base}/api/v1/payments/{payment_id.strip()}",
            params={"account_id": creds["account_id"]},
            headers={"Authorization": f"Zoho-oauthtoken {token}"},
        )
    if resp.status_code != 200:
        raise HTTPException(status_code=502, detail=f"Zoho payment lookup failed (HTTP {resp.status_code})")
    data = resp.json() or {}
    return data.get("payments") or data.get("payment") or data


async def verify_zoho_checkout_completion(
    *,
    payment_id: str,
    payments_session_id: str,
    signature: str = "",
    expected_amount_inr: Optional[float] = None,
    expected_currency: str = "INR",
    expected_session_id: Optional[str] = None,
) -> bool:
    """Fail-closed server verification via Signing Key HMAC and/or Zoho REST payment status lookup."""
    creds = resolve_zoho_credentials(refresh_vault=True)
    sig_verified = False
    if creds["signing_key"] and signature.strip():
        if not verify_zoho_payment_signature(
            payment_id=payment_id,
            payments_session_id=payments_session_id,
            signature=signature,
            signing_key=creds["signing_key"],
        ):
            raise HTTPException(status_code=400, detail="Invalid Zoho Payments cryptographic signature.")
        sig_verified = True

    if not sig_verified:
        # Must validate directly against Zoho Payments REST API when widget signature / signing key isn't present
        api_rec = await fetch_zoho_payment_status(payment_id)
        if not api_rec:
            raise HTTPException(
                status_code=503,
                detail="Cannot verify Zoho payment: configure ZOHO_PAYMENTS_SIGNING_KEY or OAuth credentials in Platform Vault.",
            )
        st = str(api_rec.get("status") or "").strip().lower()
        if st not in ("succeeded", "captured", "paid", "completed", "success"):
            raise HTTPException(status_code=400, detail=f"Zoho payment status is '{st}', not succeeded.")
        if expected_amount_inr is not None and api_rec.get("amount") is not None:
            try:
                paid_amt = float(api_rec.get("amount") or 0.0)
                # Zoho may return major INR or minor paise depending on endpoint version
                if abs(paid_amt - float(expected_amount_inr)) > 1.0 and abs(paid_amt - float(expected_amount_inr) * 100.0) > 100.0:
                    raise HTTPException(status_code=400, detail="Zoho payment amount mismatch.")
            except (TypeError, ValueError):
                raise HTTPException(status_code=400, detail="Invalid Zoho payment amount format.")
        rec_curr = str(api_rec.get("currency") or expected_currency or "INR").strip().upper()
        if expected_currency and rec_curr != expected_currency.strip().upper():
            raise HTTPException(status_code=400, detail="Zoho payment currency mismatch.")
        rec_sess = str(api_rec.get("payments_session_id") or "").strip()
        if expected_session_id and rec_sess and rec_sess != expected_session_id.strip():
            raise HTTPException(status_code=400, detail="Zoho payment session mismatch.")
        sig_verified = True

    return sig_verified


async def create_razorpay_order_session(
    *,
    amount_inr: float,
    currency: str = "INR",
    receipt: str,
    notes: Optional[Dict[str, str]] = None,
) -> Dict[str, Any]:
    """Create a Razorpay Order (`/v1/orders`) via Vault credentials."""
    creds = resolve_razorpay_credentials(refresh_vault=True)
    if not creds["key_id"] or not creds["key_secret"]:
        raise HTTPException(
            status_code=503,
            detail="Razorpay API credentials (RAZORPAY_KEY_ID / RAZORPAY_SECRET) are not configured in Platform Vault.",
        )
    amount_paise = max(100, int(round(float(amount_inr) * 100)))
    async with httpx.AsyncClient(timeout=15.0) as client:
        resp = await client.post(
            "https://api.razorpay.com/v1/orders",
            auth=(creds["key_id"], creds["key_secret"]),
            json={
                "amount": amount_paise,
                "currency": (currency or "INR").upper(),
                "receipt": receipt[:40],
                "payment_capture": 1,
                "notes": notes or {},
            },
        )
    if resp.status_code not in (200, 201):
        raise HTTPException(status_code=502, detail=f"Razorpay order creation returned HTTP {resp.status_code}")
    rzp = resp.json()
    return {
        "provider": "RAZORPAY",
        "key_id": creds["key_id"],
        "order_id": rzp.get("id"),
        "amount": round(float(amount_inr), 2),
        "amount_inr": round(float(amount_inr), 2),
        "amount_paise": rzp.get("amount") or amount_paise,
        "currency": rzp.get("currency") or (currency or "INR").upper(),
    }


async def create_razorpay_dynamic_qr(
    *,
    amount_inr: float,
    name: str,
    description: str,
    notes: Optional[Dict[str, str]] = None,
    ttl_seconds: int = 900,
) -> Dict[str, Any]:
    """Create a Razorpay single-use fixed-amount UPI QR (`/v1/payments/qr_codes`)."""
    creds = resolve_razorpay_credentials(refresh_vault=True)
    if not creds["key_id"] or not creds["key_secret"]:
        raise HTTPException(
            status_code=503,
            detail="Razorpay API credentials are not configured in Platform Vault.",
        )
    amount_paise = max(100, int(round(float(amount_inr) * 100)))
    close_by = int(time.time()) + max(300, min(int(ttl_seconds), 86400))
    payload = {
        "type": "upi_qr",
        "name": (name or "EduSHAMIIT Partner")[:80],
        "usage": "single_use",
        "fixed_amount": True,
        "payment_amount": amount_paise,
        "description": (description or "EduSHAMIIT Partner Activation")[:255],
        "close_by": close_by,
        "notes": notes or {},
    }
    async with httpx.AsyncClient(timeout=15.0) as client:
        resp = await client.post(
            "https://api.razorpay.com/v1/payments/qr_codes",
            auth=(creds["key_id"], creds["key_secret"]),
            json=payload,
        )
    if resp.status_code not in (200, 201):
        raise HTTPException(
            status_code=502,
            detail=f"Razorpay QR creation returned HTTP {resp.status_code}: {resp.text[:180]}",
        )
    qr = resp.json() or {}
    return {
        "qr_id": str(qr.get("id") or ""),
        "image_url": str(qr.get("image_url") or ""),
        "image_content": str(qr.get("image_content") or ""),
        "status": str(qr.get("status") or "active"),
        "close_by": qr.get("close_by"),
        "payment_amount": qr.get("payment_amount") or amount_paise,
    }


async def fetch_razorpay_captured_payment(
    *,
    order_id: Optional[str] = None,
    qr_id: Optional[str] = None,
    expected_amount_paise: int = 0,
) -> Optional[Dict[str, Any]]:
    """Poll Razorpay Orders/QR payments to detect real-time UPI/Card/NetBanking completion."""
    creds = resolve_razorpay_credentials(refresh_vault=True)
    if not creds["key_id"] or not creds["key_secret"]:
        return None
    urls: List[str] = []
    if qr_id and qr_id.startswith("qr_"):
        urls.append(f"https://api.razorpay.com/v1/payments/qr_codes/{qr_id}/payments")
    if order_id and order_id.startswith("order_"):
        urls.append(f"https://api.razorpay.com/v1/orders/{order_id}/payments")
    if not urls:
        return None

    async with httpx.AsyncClient(timeout=12.0) as client:
        for url in urls:
            try:
                resp = await client.get(url, auth=(creds["key_id"], creds["key_secret"]))
                if resp.status_code != 200:
                    continue
                items = (resp.json() or {}).get("items") or []
                for p in items:
                    st = str(p.get("status") or "").lower()
                    amt = int(p.get("amount") or 0)
                    if st in ("captured", "authorized") and (
                        expected_amount_paise <= 0 or amt >= max(100, expected_amount_paise - 100)
                    ):
                        return {
                            "gateway_payment_id": str(p.get("id") or ""),
                            "status": st,
                            "method": str(p.get("method") or ""),
                            "amount": amt,
                        }
            except Exception as exc:
                logger.warning("[razorpay_poll] Failed querying %s: %s", url, exc)
    return None


async def fetch_zoho_session_captured_payment(
    *,
    payments_session_id: Optional[str] = None,
    expected_amount_inr: float = 0.0,
) -> Optional[Dict[str, Any]]:
    """Poll Zoho Payments `/paymentsessions/{id}` when checking QR / async completion."""
    if not payments_session_id:
        return None
    creds = resolve_zoho_credentials(refresh_vault=True)
    if creds["configured"] != "true":
        return None
    try:
        cfg = await load_payment_gateway_settings()
        is_sandbox = cfg["gateways"]["ZOHO_PAYMENTS"].get("mode", "test") in ("sandbox", "test")
        token = await get_zoho_access_token(creds)
        pay_base = _zoho_pay_base(creds["domain"], is_sandbox=bool(is_sandbox))
        async with httpx.AsyncClient(timeout=12.0) as client:
            resp = await client.get(
                f"{pay_base}/api/v1/paymentsessions/{payments_session_id.strip()}",
                params={"account_id": creds["account_id"]},
                headers={"Authorization": f"Zoho-oauthtoken {token}"},
            )
        if resp.status_code != 200:
            return None
        data = resp.json() or {}
        sess = data.get("payments_session") or data.get("data") or data
        payments = sess.get("payments") or []
        if isinstance(payments, dict):
            payments = [payments]
        for p in payments:
            st = str(p.get("status") or "").lower()
            amt = float(p.get("amount") or 0.0)
            if st in ("succeeded", "captured", "paid", "completed", "success") and (
                expected_amount_inr <= 0 or abs(amt - expected_amount_inr) <= 1.0
            ):
                return {
                    "gateway_payment_id": str(p.get("payment_id") or p.get("id") or ""),
                    "status": st,
                }
        sess_st = str(sess.get("status") or "").lower()
        if sess_st in ("succeeded", "paid", "completed") and sess.get("payment_id"):
            return {
                "gateway_payment_id": str(sess.get("payment_id")),
                "status": sess_st,
            }
    except Exception as exc:
        logger.warning("[zoho_poll] Failed polling session %s: %s", payments_session_id, exc)
    return None


async def create_prioritized_checkout_session(
    *,
    amount_inr: float,
    currency: str = "INR",
    reference_id: str,
    description: str,
    notes: Optional[Dict[str, str]] = None,
    preferred_provider: Optional[str] = None,
) -> Dict[str, Any]:
    """
    Create a checkout session/order using dynamic Admin Priority Order + automatic failover.
    If preferred_provider is explicitly requested (not 'AUTO'), tries it first; if failover_enabled
    is true and it isn't available, fails over along the configured `priority_order`.
    """
    overview = await get_gateway_runtime_overview(refresh_vault=True)
    order: List[str] = []
    if preferred_provider and preferred_provider.strip().upper() not in ("", "AUTO"):
        pref = normalize_provider_code(preferred_provider)
        if pref in SUPPORTED_GATEWAYS:
            order.append(pref)
        if overview["failover_enabled"]:
            for g in overview["priority_order"]:
                if g not in order:
                    order.append(g)
    else:
        for g in overview["priority_order"]:
            gw_meta = overview["gateways"].get(g, {})
            if gw_meta.get("enabled", True):
                order.append(g)
        if not order:
            order = list(overview["priority_order"])

    errors: List[str] = []
    for idx, gw_code in enumerate(order):
        try:
            if gw_code == "ZOHO_PAYMENTS":
                z_cfg = overview["gateways"].get("ZOHO_PAYMENTS", {})
                session = await create_zoho_payment_session(
                    amount_inr=amount_inr,
                    currency=currency,
                    reference_id=reference_id,
                    description=description,
                    metadata=notes,
                    dc_override=z_cfg.get("domain"),
                    is_sandbox=str(z_cfg.get("mode") or "test").lower() in ("sandbox", "test"),
                )
            else:
                session = await create_razorpay_order_session(
                    amount_inr=amount_inr,
                    currency=currency,
                    receipt=reference_id,
                    notes=notes,
                )
            return {
                **session,
                "failover_used": idx > 0,
                "priority_order": overview["priority_order"],
                "failover_enabled": overview["failover_enabled"],
            }
        except HTTPException as exc:
            errors.append(f"{gw_code}: {exc.detail}")
            if not overview["failover_enabled"] and idx == 0:
                raise
            continue
        except Exception as exc:
            errors.append(f"{gw_code}: {exc}")
            if not overview["failover_enabled"] and idx == 0:
                raise HTTPException(status_code=502, detail=f"{gw_code} checkout failed: {exc}")
            continue

    raise HTTPException(
        status_code=503,
        detail="No enabled payment gateway succeeded (" + " | ".join(errors) + "). Configure Razorpay or Zoho Payments keys in Platform Vault.",
    )


async def diagnose_payment_gateways() -> Dict[str, Any]:
    """Run live multi-gateway diagnostics across Vault bindings, Priority Order, Razorpay & Zoho Payments."""
    overview = await get_gateway_runtime_overview(refresh_vault=True)
    steps: List[Dict[str, Any]] = []
    healthy = False

    steps.append({
        "step": "Gateway Priority & Failover Routing",
        "passed": True,
        "detail": (
            f"Priority: {' → '.join(overview['priority_order'])} | "
            f"Active Primary: {overview['active_primary']} | "
            f"Auto-Failover: {'ON' if overview['failover_enabled'] else 'OFF'}"
        ),
    })

    # 1. Razorpay diagnostics
    rzp = resolve_razorpay_credentials(refresh_vault=False)
    rzp_ok = False
    if rzp["configured"] == "true":
        try:
            async with httpx.AsyncClient(timeout=8.0) as client:
                r = await client.get(
                    "https://api.razorpay.com/v1/orders?count=1",
                    auth=(rzp["key_id"], rzp["key_secret"]),
                )
            rzp_ok = r.status_code == 200
            steps.append({
                "step": "Razorpay Live/Test API & Vault Check",
                "passed": rzp_ok,
                "detail": f"Mode: {rzp['mode']} | Key: {rzp['key_id'][:9]}•••• | API HTTP {r.status_code}",
            })
        except Exception as exc:
            steps.append({
                "step": "Razorpay Live/Test API & Vault Check",
                "passed": False,
                "detail": f"Vault keys present, API check failed: {exc}",
            })
    else:
        steps.append({
            "step": "Razorpay Vault Credentials",
            "passed": False,
            "detail": "RAZORPAY_KEY_ID / RAZORPAY_SECRET not configured in Platform Vault.",
        })

    # 2. Zoho Payments diagnostics
    zoho_mode = overview["gateways"]["ZOHO_PAYMENTS"].get("mode", "test")
    zoho_is_sandbox = zoho_mode in ("sandbox", "test")
    zoho = resolve_zoho_credentials(
        refresh_vault=False,
        dc_override=overview["gateways"]["ZOHO_PAYMENTS"].get("domain"),
    )
    zoho_ok = False
    if zoho["has_widget_keys"] == "true":
        steps.append({
            "step": f"Zoho Widget & Signing Key ({zoho['domain']} • {'Sandbox' if zoho_is_sandbox else 'Live'})",
            "passed": True,
            "detail": (
                f"Account ID: {zoho['account_id']} | API Key Ready | "
                f"Signing Key HMAC: {'READY' if zoho['has_signing_key'] == 'true' else 'MISSING'}"
            ),
        })
    if zoho["configured"] == "true":
        try:
            token = await get_zoho_access_token(zoho)
            pay_base = _zoho_pay_base(zoho["domain"], is_sandbox=zoho_is_sandbox)
            async with httpx.AsyncClient(timeout=8.0) as client:
                r = await client.get(
                    f"{pay_base}/api/v1/payments",
                    params={"account_id": zoho["account_id"], "per_page": 1},
                    headers={"Authorization": f"Zoho-oauthtoken {token}"},
                )
            zoho_ok = r.status_code in (200, 201)
            steps.append({
                "step": f"Zoho Payments Server API ({pay_base})",
                "passed": zoho_ok,
                "detail": f"Account ID: {zoho['account_id']} | OAuth + Widget keys verified | API HTTP {r.status_code}",
            })
        except Exception as exc:
            steps.append({
                "step": f"Zoho Payments Server API ({zoho['domain']})",
                "passed": False,
                "detail": f"OAuth token or API check failed: {exc}",
            })
    else:
        z_keys = [
            k for k, present in next(
                (g["vault_keys"] for g in overview["ordered_gateways"] if g["provider"] == "ZOHO_PAYMENTS"),
                {},
            ).items()
            if not present
        ]
        steps.append({
            "step": "Zoho Payments OAuth Session Keys",
            "passed": False,
            "detail": (
                f"Widget keys stored; add {', '.join(z_keys)} in Platform Vault (from Zoho API Console Self-Client) to mint server /paymentsessions."
                if zoho["has_widget_keys"] == "true"
                else (f"Missing Vault keys: {', '.join(z_keys[:4])}{'...' if len(z_keys) > 4 else ''}" if z_keys else "Zoho Payments not configured.")
            ),
        })

    healthy = rzp_ok or zoho_ok
    return {
        "success": True,
        "healthy": healthy,
        "setting_key": "payment_gateway",
        "provider": overview["active_primary"],
        "steps": steps,
        "overview": overview,
    }
