"""
Public Domain Context, Partner Federation & Caddy On-Demand TLS Endpoints
=========================================================================
- GET /api/public/tenant-by-host : Returns branding/context when a request arrives
  from a registered Partner or Institute custom domain.
- GET /api/public/partner-by-host : Partner-specific alias for edu_shamiit_partners.
- GET /api/public/partner-domains-manifest : Federated manifest for Edge Nginx/Caddy nodes.
- GET /api/public/tls-check : Caddy `on_demand_tls` ask validation endpoint.
"""

from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, HTTPException, Query, Request
from fastapi.responses import PlainTextResponse

from app.services.db_pool import call_sp
from app.services.domain_service import (
    extract_request_hostname,
    is_local_or_ip_host,
    is_reserved_platform_host,
    normalize_hostname,
    resolve_tenant_by_host,
)

router = APIRouter(prefix="/public", tags=["Public Tenant Domains"])


@router.get("/tenant-by-host")
@router.get("/partner-by-host")
async def get_tenant_by_host(
    request: Request,
    host: Optional[str] = Query(None, description="Optional explicit hostname override when calling cross-origin"),
):
    resolved_host, source = extract_request_hostname(request, explicit_host=host)
    if not resolved_host or is_local_or_ip_host(resolved_host) or is_reserved_platform_host(resolved_host):
        return {
            "success": True,
            "data": {
                "is_tenant_domain": False,
                "is_partner_domain": False,
                "is_platform_host": True,
                "host": resolved_host,
                "source": source,
            },
        }

    tenant = await resolve_tenant_by_host(resolved_host)
    if not tenant:
        is_plat = is_reserved_platform_host(resolved_host)
        return {
            "success": True,
            "data": {
                "is_tenant_domain": False,
                "is_partner_domain": False,
                "is_platform_host": is_plat,
                "is_active": is_plat,
                "is_unregistered": not is_plat,
                "host": resolved_host,
                "source": source,
            },
        }

    ptype = tenant.get("portal_type") or "partner"
    is_partner = bool(tenant.get("is_partner_domain") or ptype in ("partner", "partners_console"))
    return {
        "success": True,
        "data": {
            "is_tenant_domain": True,
            "is_partner_domain": is_partner,
            "is_platform_host": False,
            "host": tenant.get("domain") or resolved_host,
            "source": source,
            "domain_id": tenant.get("domain_id"),
            "portal_type": "partner" if is_partner else ptype,
            "enforce_https": bool(tenant.get("enforce_https", True)),
            "is_active": bool(tenant.get("is_active", True)),
            "dns_status": tenant.get("dns_status") or "pending",
            "tls_status": tenant.get("tls_status") or "pending",
            "partner_id": tenant.get("partner_id") or tenant.get("institute_id"),
            "partner_code": tenant.get("partner_code") or tenant.get("institute_code"),
            "company_name": tenant.get("company_name") or tenant.get("institute_name"),
            "max_institutes_quota": tenant.get("max_institutes_quota"),
            "max_students_quota": tenant.get("max_students_quota"),
            "revenue_share_pct": tenant.get("revenue_share_pct"),
            "region": tenant.get("region"),
            "institute_id": tenant.get("institute_id"),
            "institute_name": tenant.get("institute_name"),
            "institute_code": tenant.get("institute_code"),
            "logo_url": tenant.get("logo_url"),
            "address": tenant.get("address"),
            "city": tenant.get("city"),
            "state": tenant.get("state"),
            "country": tenant.get("country"),
            "pincode": tenant.get("pincode"),
            "phone": tenant.get("phone"),
            "institute_email": tenant.get("institute_email"),
            "subscription_status": tenant.get("subscription_status"),
            "branding": tenant.get("branding") or {},
            "system_config": tenant.get("system_config"),
        },
    }


@router.get("/partner-domains-manifest")
async def get_partner_domains_manifest():
    """
    Lightweight microservice feed consumed by Edge Proxy / EduSHAMIIT Partner Portal
    so custom domains registered on shamiit.com activate immediately across nodes.
    """
    data = await call_sp("fn_platform_domains_list", "NULL, NULL, NULL", ())
    domains = []
    for item in (data or {}).get("domains") or []:
        st = str(item.get("subscription_status") or "active").strip().lower()
        if not item.get("is_active", True) or st in ("terminated", "cancelled", "archived", "suspended"):
            continue
        domains.append({
            "domain": item.get("domain"),
            "portal_type": item.get("portal_type") or "partner",
            "partner_id": item.get("partner_id") or item.get("institute_id"),
            "partner_code": item.get("partner_code") or item.get("institute_code"),
            "company_name": item.get("company_name") or item.get("institute_name"),
            "status": item.get("subscription_status") or "active",
            "dns_status": item.get("dns_status") or "pending",
            "tls_status": item.get("tls_status") or "pending",
            "enforce_https": bool(item.get("enforce_https", True)),
            "max_institutes_quota": item.get("max_institutes_quota"),
        })
    return {"success": True, "data": {"domains": domains}}


@router.get("/tls-check", response_class=PlainTextResponse)
async def caddy_tls_ask(domain: str = Query(...)):
    """
    Caddy `on_demand_tls` validation endpoint.
    Returns 200 OK if `domain` is a SHAMIIT host or active registered Partner/Institute domain.
    """
    clean = normalize_hostname(domain)
    if not clean or is_local_or_ip_host(clean):
        raise HTTPException(status_code=403, detail="TLS disallowed for local/IP host")

    if is_reserved_platform_host(clean) or clean in (
        "shamiit.com",
        "www.shamiit.com",
        "master.shamiit.com",
    ):
        return PlainTextResponse("OK", status_code=200)

    tenant = await resolve_tenant_by_host(clean)
    if tenant and tenant.get("is_active", True) and tenant.get("enforce_https", True):
        return PlainTextResponse("OK", status_code=200)

    raise HTTPException(status_code=403, detail="Unregistered TLS domain")


@router.get("/lookups/{key_code}")
async def get_public_lookup_options(key_code: str):
    """Read-only lookup values for public Company, Website & Partner onboarding dropdowns."""
    allowed = {
        "COMPANY_INQUIRY_TYPE",
        "PARTNER_REGION",
        "PARTNER_TIER_MODEL",
        "INSTITUTE_BOARD",
        "INSTITUTE_TYPE",
        "BILLING_CYCLE",
        "ENQUIRY_PROJECT_TYPE",
        "ENQUIRY_TIMELINE",
        "ENQUIRY_BUDGET_RANGE",
        "BOOKING_PURPOSE_PUBLIC",
        "CHECKOUT_REGION",
        "CHECKOUT_PAYMENT_MODE",
        "BANK_NAME",
        "GENDER",
        "PARTNER_BUSINESS_TYPE",
        "INDIA_STATE",
        "PARTNER_COUNTRY",
        "PARTNER_SALARY_RANGE",
        "PARTNER_TURNOVER_RANGE",
        "PARTNER_INVESTMENT_BUDGET",
        "PARTNER_BUSINESS_CATEGORY",
        "PARTNER_EXPERIENCE",
        "PARTNER_COVERAGE_RADIUS",
        "PARTNER_REG_TYPE",
        "PARTNER_FUNDING_TYPE",
        "PARTNER_ZONE_TYPE",
        "FAQ_CATEGORY",
        "SUPPORTED_LANGUAGE",
        "SMS_PRIORITY",
        "SMS_DIRECTION",
        "LOGICAL_OPERATOR",
        "PARSER_MATCH_FIELD",
        "PARSER_MATCH_OPERATOR",
    }
    clean_key = (key_code or "").strip().upper()
    if clean_key not in allowed:
        raise HTTPException(status_code=403, detail="Lookup key not public")
    data = await call_sp("fn_platform_get_lookups", "%s, %s::BOOLEAN, %s, %s", (clean_key, False, "sort_order", "ASC"))
    return {"success": True, "data": data or {"key_code": clean_key, "values": []}}
