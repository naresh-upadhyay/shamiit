"""
Platform Console Multi-Tenant Custom Domains Router (`/api/platform/domains/*`)
===============================================================================
Single centralized control plane to bind, configure, verify DNS/HTTPS, and remove
custom domains across all institutes with dynamically detected hosting DNS values.
"""

from __future__ import annotations

from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from pydantic import BaseModel

from app.core.platform_security import (
    record_platform_audit,
    require_platform_permission,
)
from app.services.cloudflare_saas_service import (
    delete_custom_hostname,
    ensure_custom_hostname,
)
from app.services.db_pool import call_sp, exec_sql
from app.services.domain_service import (
    build_dns_instructions,
    get_dynamic_hosting_info,
    invalidate_domain_cache,
    is_reserved_platform_host,
    normalize_hostname,
    sync_nginx_portal_map,
    verify_domain_dns_and_tls,
)

router = APIRouter(prefix="/domains", tags=["Platform Custom Domains"])


class DomainUpsertRequest(BaseModel):
    institute_id: Optional[str] = None
    partner_id: Optional[str] = None
    domain: str
    portal_type: str = "partner"
    is_primary: bool = True
    enforce_https: bool = True
    is_active: bool = True


class DomainUpdateRequest(BaseModel):
    domain: Optional[str] = None
    portal_type: Optional[str] = None
    is_primary: Optional[bool] = None
    enforce_https: Optional[bool] = None
    is_active: Optional[bool] = None


class ProvisionSslRequest(BaseModel):
    force: bool = False
    email: Optional[str] = None


def _enrich_domain_item(item: dict, hosting_info: dict) -> dict:
    dns_info = build_dns_instructions(
        item.get("domain") or "",
        hosting_info,
        item.get("verification_token") or "",
    )
    return {**item, "dns_instructions": dns_info}


@router.get("/hosting-info")
async def get_hosting_info(
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.domains.read")),
):
    """Return dynamically detected host domain, public server IPv4, and CNAME target."""
    return {"success": True, "data": get_dynamic_hosting_info(request)}


@router.get("")
async def list_all_domains(
    request: Request,
    institute_id: Optional[str] = Query(None),
    partner_id: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    portal_type: Optional[str] = Query(None),
    tls_status: Optional[str] = Query(None),
    sort_by: str = Query("default"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(50, ge=1, le=500),
    offset: int = Query(0, ge=0),
    actor: dict = Depends(require_platform_permission("platform.domains.read")),
):
    """List Partner custom domains with DB filtering, multi-column sorting, and pagination."""
    hosting_info = get_dynamic_hosting_info(request)
    target_id = partner_id or institute_id
    res = await call_sp(
        "fn_platform_domains_list_v2",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s::INT, %s::INT",
        (target_id or None, search or None, status or None, portal_type or None, tls_status or None, sort_by, sort_dir, limit, offset),
    )
    data = res or {"domains": [], "total": 0, "institutes": [], "partners": [], "stats": {}}
    domains = [_enrich_domain_item(d, hosting_info) for d in (data.get("domains") or [])]
    return {
        "success": True,
        "data": {
            "hosting_info": hosting_info,
            "stats": data.get("stats") or {},
            "institutes": data.get("institutes") or [],
            "partners": data.get("partners") or data.get("institutes") or [],
            "domains": domains,
            "total": data.get("total", len(domains)),
        },
    }


@router.post("")
async def bind_institute_domain(
    body: DomainUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.domains.crud.create")),
):
    """Bind or update a custom domain for an institute and immediately return live DNS instructions."""
    clean_dom = normalize_hostname(body.domain)
    if is_reserved_platform_host(clean_dom):
        raise HTTPException(
            status_code=400,
            detail=f"Host '{clean_dom or body.domain}' is reserved for the platform gateway and cannot be bound to a single institute.",
        )

    target_id = body.partner_id or body.institute_id
    if not target_id:
        raise HTTPException(status_code=400, detail="partner_id (or institute_id) is required")
    from app.services.domain_service import validate_domain_available_globally
    await validate_domain_available_globally(clean_dom, exclude_org_id=target_id, raise_http=True)
    res = await call_sp(
        "fn_platform_domain_upsert",
        "%s::UUID, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::BOOLEAN, %s::UUID, NULL",
        (
            target_id,
            clean_dom,
            body.portal_type or "partner",
            body.is_primary,
            body.enforce_https,
            body.is_active,
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(
            status_code=int((res or {}).get("status_code") or 400),
            detail=(res or {}).get("error", "Failed to save custom domain"),
        )

    invalidate_domain_cache()
    await sync_nginx_portal_map()
    hosting_info = get_dynamic_hosting_info(request)
    domain_row = dict(res.get("data") or {})

    try:
        from app.services.central_identity_service import ensure_central_domain
        await ensure_central_domain(
            org_id=target_id,
            domain=clean_dom,
            portal_type=body.portal_type or "partner",
            app_code="edushamiit_partners" if (body.portal_type or "partner") == "partner" else "edushamiit_admin",
            is_primary=body.is_primary,
            is_active=body.is_active,
            enforce_https=body.enforce_https,
        )
    except Exception:
        pass

    # Immediately probe DNS/TLS, register on Cloudflare for SaaS, and auto-issue SSL
    try:
        probe = await verify_domain_dns_and_tls(
            domain_row,
            hosting_info,
            auto_ssl=bool(domain_row.get("enforce_https", True)),
        )
        domain_row.update(probe)
    except Exception:
        pass
    try:
        cf_saas_info = await ensure_custom_hostname(clean_dom)
        if cf_saas_info.get("configured"):
            domain_row["cloudflare_saas"] = cf_saas_info
    except Exception:
        pass

    await record_platform_audit(
        actor,
        "PARTNER_DOMAIN_BOUND",
        "partner_domains",
        str(domain_row.get("id") or ""),
        target_institute_id=target_id,
        request=request,
        metadata={"domain": clean_dom, "portal_type": body.portal_type or "partner"},
    )
    return {
        "success": True,
        "data": _enrich_domain_item(domain_row, hosting_info),
        "hosting_info": hosting_info,
    }


@router.put("/{domain_id}")
async def update_institute_domain(
    domain_id: str,
    body: DomainUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.domains.crud.update")),
):
    existing = await call_sp("fn_platform_domains_list", "NULL, NULL, NULL", ())
    match = next((d for d in (existing or {}).get("domains", []) if str(d.get("id")) == domain_id), None)
    if not match:
        raise HTTPException(status_code=404, detail="Custom domain not found")

    old_domain = normalize_hostname(match.get("domain"))
    target_domain = normalize_hostname(body.domain) if body.domain else old_domain
    if is_reserved_platform_host(target_domain):
        raise HTTPException(status_code=400, detail=f"Host '{target_domain}' is reserved.")
    from app.services.domain_service import validate_domain_available_globally
    await validate_domain_available_globally(target_domain, exclude_org_id=str(match["institute_id"]), raise_http=True)

    res = await call_sp(
        "fn_platform_domain_upsert",
        "%s::UUID, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::BOOLEAN, %s::UUID, %s::UUID",
        (
            match["institute_id"],
            target_domain,
            body.portal_type or match.get("portal_type") or "admin",
            body.is_primary if body.is_primary is not None else bool(match.get("is_primary", True)),
            body.enforce_https if body.enforce_https is not None else bool(match.get("enforce_https", True)),
            body.is_active if body.is_active is not None else bool(match.get("is_active", True)),
            actor["id"],
            domain_id,
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(
            status_code=int((res or {}).get("status_code") or 400),
            detail=(res or {}).get("error", "Failed to update custom domain"),
        )

    invalidate_domain_cache()
    await sync_nginx_portal_map()
    hosting_info = get_dynamic_hosting_info(request)
    domain_row = dict(res.get("data") or {})

    try:
        if old_domain and target_domain and old_domain != target_domain:
            await exec_sql(
                "DELETE FROM public.central_organization_domains WHERE LOWER(domain) = LOWER(%s);",
                (old_domain,),
                fetch=False,
            )
        from app.services.central_identity_service import ensure_central_domain
        eff_pt = body.portal_type or match.get("portal_type") or "admin"
        await ensure_central_domain(
            org_id=str(match["institute_id"]),
            domain=target_domain,
            portal_type=eff_pt,
            app_code="edushamiit_partners" if eff_pt in ("partner", "partners_console") else "edushamiit_admin",
            is_primary=body.is_primary if body.is_primary is not None else bool(match.get("is_primary", True)),
            is_active=body.is_active if body.is_active is not None else bool(match.get("is_active", True)),
            enforce_https=body.enforce_https if body.enforce_https is not None else bool(match.get("enforce_https", True)),
        )
    except Exception:
        pass

    if old_domain and target_domain and old_domain != target_domain:
        try:
            await delete_custom_hostname(old_domain)
        except Exception:
            pass

    try:
        probe = await verify_domain_dns_and_tls(
            domain_row,
            hosting_info,
            auto_ssl=bool(domain_row.get("enforce_https", True)),
        )
        domain_row.update(probe)
    except Exception:
        pass
    try:
        cf_saas_info = await ensure_custom_hostname(target_domain)
        if cf_saas_info.get("configured"):
            domain_row["cloudflare_saas"] = cf_saas_info
    except Exception:
        pass

    await record_platform_audit(
        actor,
        "INSTITUTE_DOMAIN_UPDATED",
        "institute_domains",
        domain_id,
        target_institute_id=str(match["institute_id"]),
        request=request,
        metadata={"domain": target_domain},
    )
    return {"success": True, "data": _enrich_domain_item(domain_row, hosting_info)}


@router.post("/{domain_id}/provision-ssl")
async def provision_domain_ssl_endpoint(
    domain_id: str,
    request: Request,
    body: Optional[ProvisionSslRequest] = None,
    actor: dict = Depends(require_platform_permission("platform.domains.crud.update")),
):
    """Verify DNS and automatically issue/apply a Let's Encrypt SSL certificate for this custom domain."""
    existing = await call_sp("fn_platform_domains_list", "NULL, NULL, NULL", ())
    match = next((d for d in (existing or {}).get("domains", []) if str(d.get("id")) == domain_id), None)
    if not match:
        raise HTTPException(status_code=404, detail="Custom domain not found")

    if not match.get("enforce_https", True):
        await exec_sql(
            "UPDATE public.institute_domains SET enforce_https = TRUE, updated_at = NOW() WHERE id = %s::UUID; "
            "UPDATE public.partner_domains SET enforce_https = TRUE WHERE id = %s::UUID;",
            (domain_id, domain_id),
            fetch=False,
        )
        match = {**match, "enforce_https": True}

    invalidate_domain_cache()
    await sync_nginx_portal_map()
    hosting_info = get_dynamic_hosting_info(request)
    probe = await verify_domain_dns_and_tls(
        match,
        hosting_info,
        auto_ssl=True,
        force_ssl=bool(body and body.force),
        acme_email=(body.email if body else None),
    )
    updated = {**match, **probe}
    await record_platform_audit(
        actor,
        "PARTNER_DOMAIN_SSL_PROVISIONED",
        "partner_domains",
        domain_id,
        target_institute_id=str(match.get("institute_id") or "") or None,
        request=request,
        metadata={"domain": match.get("domain"), "tls_status": probe.get("tls_status"), "dns_status": probe.get("dns_status")},
    )
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        tls_st = str(probe.get("tls_status") or "pending").lower()
        is_ok = tls_st == "active"
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("TECHNICAL_ADMIN", "PLATFORM_SUPPORT", "PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN"),
            permission_keys=("platform.domains.manage", "platform.domains.read"),
            title=f"SSL {'Provisioned' if is_ok else 'Action Needed'}: {match.get('domain')}",
            message=f"Domain {match.get('domain')} TLS status is '{tls_st}' (DNS: {probe.get('dns_status')}).",
            notif_type="domain_ssl",
            category="Domains & SSL",
            priority="normal" if is_ok else "high",
            reference_id=domain_id,
            reference_type="partner_domain",
            action_url="/platform/domains",
            institute_id=str(match.get("institute_id") or "") or None,
            exclude_user_id=str(actor["id"]),
        )
    except Exception:
        pass
    return {
        "success": True,
        "data": _enrich_domain_item(updated, hosting_info),
        "hosting_info": hosting_info,
    }


@router.post("/{domain_id}/verify")
async def verify_institute_domain(
    domain_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.domains.read")),
):
    """Run live DNS A/CNAME/TXT check and TLS handshake verification for a domain."""
    existing = await call_sp("fn_platform_domains_list", "NULL, NULL, NULL", ())
    match = next((d for d in (existing or {}).get("domains", []) if str(d.get("id")) == domain_id), None)
    if not match:
        raise HTTPException(status_code=404, detail="Custom domain not found")

    hosting_info = get_dynamic_hosting_info(request)
    probe = await verify_domain_dns_and_tls(match, hosting_info)
    await sync_nginx_portal_map()
    updated = {**match, **probe}
    return {
        "success": True,
        "data": _enrich_domain_item(updated, hosting_info),
        "hosting_info": hosting_info,
    }


@router.delete("/{domain_id}")
async def remove_institute_domain(
    domain_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.domains.crud.delete")),
):
    res = await call_sp(
        "fn_platform_domain_delete",
        "%s::UUID, %s::UUID",
        (domain_id, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Custom domain not found"))

    dom_name = str(res.get("domain") or "").strip().lower()
    inst_id = str(res.get("institute_id") or "").strip()
    if dom_name or domain_id:
        await exec_sql(
            "DELETE FROM public.partner_domains WHERE id = %s::uuid OR (partner_id = %s::uuid AND LOWER(TRIM(domain)) = LOWER(%s));",
            (domain_id, inst_id or domain_id, dom_name),
            fetch=False,
        )
    if inst_id:
        rem = await exec_sql(
            "SELECT domain FROM public.institute_domains WHERE institute_id = %s::uuid AND is_active = TRUE ORDER BY is_primary DESC, created_at ASC LIMIT 1;",
            (inst_id,),
        )
        next_dom = rem[0]["domain"] if rem else None
        await exec_sql(
            "UPDATE public.institutes SET custom_domain = %s, updated_at = NOW() WHERE id = %s::uuid; "
            "UPDATE public.master_partners SET primary_domain = COALESCE(%s, ''), updated_at = NOW() WHERE id = %s::uuid;",
            (next_dom, inst_id, next_dom, inst_id),
            fetch=False,
        )

    invalidate_domain_cache()
    await sync_nginx_portal_map()
    if dom_name:
        try:
            await exec_sql("DELETE FROM public.central_organization_domains WHERE LOWER(domain) = LOWER(%s);", (dom_name,), fetch=False)
        except Exception:
            pass
        try:
            await delete_custom_hostname(dom_name)
        except Exception:
            pass
    await record_platform_audit(
        actor,
        "INSTITUTE_DOMAIN_DELETED",
        "institute_domains",
        domain_id,
        target_institute_id=str(res.get("institute_id") or "") or None,
        request=request,
        metadata={"domain": res.get("domain")},
    )
    return {"success": True, "data": res}


class DomainBulkActionRequest(BaseModel):
    domain_ids: List[str]
    action: str  # verify | apply_ssl | enable_https | disable_https | delete


@router.post("/bulk-action")
async def bulk_action_domains(
    body: DomainBulkActionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.domains.crud.update", "platform.domains.crud.delete")),
):
    if not body.domain_ids:
        raise HTTPException(status_code=400, detail="Select at least one domain")
    act = (body.action or "").strip().lower()
    if act not in ("verify", "apply_ssl", "enable_https", "disable_https", "delete"):
        raise HTTPException(status_code=400, detail="Unsupported bulk domain action")

    hosting_info = get_dynamic_hosting_info(request)
    await sync_nginx_portal_map()
    all_doms = ((await call_sp("fn_platform_domains_list", "NULL, NULL, NULL", ())) or {}).get("domains", [])
    by_id = {str(d.get("id")): d for d in all_doms}
    results = []
    if act in ("enable_https", "disable_https"):
        val = act == "enable_https"
        await call_sp("fn_platform_bulk_set_domains_https", "%s::UUID[], %s::BOOLEAN", (body.domain_ids, val))
        results = [{"domain_id": did, "success": True, "enforce_https": val} for did in body.domain_ids]
    else:
        for did in body.domain_ids:
            if act in ("verify", "apply_ssl") and did in by_id:
                target = dict(by_id[did])
                if act == "apply_ssl" and not target.get("enforce_https", True):
                    await call_sp("fn_platform_bulk_set_domains_https", "%s::UUID[], %s::BOOLEAN", ([did], True))
                    target["enforce_https"] = True
                probe = await verify_domain_dns_and_tls(target, hosting_info, auto_ssl=True)
                results.append({"domain_id": did, "success": True, "dns_status": probe.get("dns_status"), "tls_status": probe.get("tls_status")})
            elif act == "delete":
                res = await call_sp("fn_platform_domain_delete", "%s::UUID, %s::UUID", (did, actor["id"])) or {}
                if res.get("success"):
                    d_name = str(res.get("domain") or "").strip().lower()
                    i_id = str(res.get("institute_id") or "").strip()
                    await exec_sql(
                        "DELETE FROM public.partner_domains WHERE id = %s::uuid OR (%s <> '' AND LOWER(TRIM(domain)) = LOWER(%s)); "
                        "DELETE FROM public.central_organization_domains WHERE (%s <> '' AND LOWER(domain) = LOWER(%s));",
                        (did, d_name, d_name, d_name, d_name),
                        fetch=False,
                    )
                    if d_name:
                        try:
                            await delete_custom_hostname(d_name)
                        except Exception:
                            pass
                    if i_id:
                        rem = await exec_sql(
                            "SELECT domain FROM public.institute_domains WHERE institute_id = %s::uuid AND is_active = TRUE ORDER BY is_primary DESC, created_at ASC LIMIT 1;",
                            (i_id,),
                        )
                        nxt = rem[0]["domain"] if rem else None
                        await exec_sql(
                            "UPDATE public.institutes SET custom_domain = %s, updated_at = NOW() WHERE id = %s::uuid; "
                            "UPDATE public.master_partners SET primary_domain = COALESCE(%s, ''), updated_at = NOW() WHERE id = %s::uuid;",
                            (nxt, i_id, nxt, i_id),
                            fetch=False,
                        )
                results.append({"domain_id": did, "success": bool(res.get("success"))})

    invalidate_domain_cache()
    await sync_nginx_portal_map()
    await record_platform_audit(
        actor,
        f"PARTNER_DOMAIN_BULK_{act.upper()}",
        "partner_domains",
        None,
        request=request,
        metadata={"domain_ids": body.domain_ids, "count": len(results)},
    )
    return {"success": True, "data": {"results": results, "processed": len(results)}}
