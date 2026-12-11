"""
Platform Institute Management Endpoints
====================================
Paginated directory, invitation-based institute registration (never creates passwords
manually), 11-tab institute detail, profile/config updates, suspend-with-reason /
activate / reactivate, bulk status transitions, CSV export, and institute user overview.
"""

from __future__ import annotations

import csv
import hashlib
import io
import json
import secrets
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from app.core.platform_security import (
    enforce_platform_institute_scope,
    record_platform_audit,
    require_platform_permission,
)
from app.services.db_pool import call_sp
from app.services.email_service import get_email_service

router = APIRouter(tags=["Platform Institutes"])


class InstituteRegisterRequest(BaseModel):
    name: str
    institute_code: Optional[str] = None
    address: Optional[str] = None
    phone: Optional[str] = None
    institute_email: Optional[str] = None
    board: Optional[str] = "CBSE"
    admin_name: str
    admin_email: str
    admin_phone: Optional[str] = None
    plan_code: Optional[str] = "premium"
    billing_cycle: Optional[str] = "trial"
    custom_domain: Optional[str] = None
    branding: Optional[Dict[str, Any]] = None
    academic_config: Optional[Dict[str, Any]] = None
    feature_overrides: Optional[List[Dict[str, Any]]] = None
    agreement_ids_accepted: Optional[List[str]] = None


class InstituteProfileUpdateRequest(BaseModel):
    name: Optional[str] = None
    institute_email: Optional[str] = None
    phone: Optional[str] = None
    address: Optional[str] = None
    board: Optional[str] = None
    custom_domain: Optional[str] = None
    owner_name: Optional[str] = None
    owner_email: Optional[str] = None
    branding: Optional[Dict[str, Any]] = None
    academic_config: Optional[Dict[str, Any]] = None
    module_toggles: Optional[Dict[str, Any]] = None


class InstituteStatusRequest(BaseModel):
    action: str  # activate | suspend | reactivate
    reason: Optional[str] = None


class BulkInstituteStatusRequest(BaseModel):
    institute_ids: List[str]
    action: str
    reason: Optional[str] = None


class InstituteAdminInviteRequest(BaseModel):
    email: str
    full_name: str
    phone: Optional[str] = None
    role_name: str = "admin"


class InstituteConfigurationUpdateRequest(BaseModel):
    system_name: Optional[str] = None
    timezone: Optional[str] = None
    date_format: Optional[str] = None
    enable_two_factor: Optional[bool] = None
    send_renewal_reminders: Optional[bool] = None
    custom_domain: Optional[str] = None
    auto_logout_minutes: Optional[int] = None


class TrialExtendRequest(BaseModel):
    extra_days: int = 14
    reason: Optional[str] = None


@router.get("/partners/availability")
@router.get("/institutes/availability")
async def check_institute_availability(
    name: Optional[str] = Query(None),
    institute_code: Optional[str] = Query(None),
    custom_domain: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.institutes.read")),
):
    data = await call_sp(
        "fn_platform_check_institute_availability",
        "%s, %s, %s",
        (name, institute_code, custom_domain),
    )
    return {"success": True, "data": data or {}}


@router.get("/partners")
@router.get("/institutes")
async def list_platform_institutes(
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    subscription_status: Optional[str] = Query(None),
    plan_code: Optional[str] = Query(None),
    reg_from: Optional[str] = Query(None),
    reg_to: Optional[str] = Query(None),
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("desc"),
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=200),
    actor: dict = Depends(require_platform_permission("platform.institutes.read")),
):
    data = await call_sp(
        "fn_platform_list_institutes",
        "%s, %s, %s, %s, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s, %s, %s::INT, %s::INT, %s::UUID",
        (
            search,
            status,
            subscription_status,
            plan_code,
            reg_from,
            reg_to,
            sort_by,
            sort_dir,
            page,
            page_size,
            actor["id"],
        ),
    )
    return {"success": True, "data": data or {"items": [], "total": 0, "page": page, "page_size": page_size}}


@router.get("/partners/export")
@router.get("/institutes/export")
async def export_platform_institutes(
    request: Request,
    status: Optional[str] = Query(None),
    plan_code: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.institutes.read")),
):
    data = await call_sp(
        "fn_platform_list_institutes",
        "%s, %s, %s, %s, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s, %s, %s::INT, %s::INT, %s::UUID",
        (None, status, None, plan_code, None, None, "created_at", "desc", 1, 200, actor["id"]),
    )
    items = (data or {}).get("items") or []
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow(["Partner ID", "Partner Code", "Organization", "Region", "Status", "Plan", "Institutes Managed", "Max Institutes Quota", "Students Managed", "Monthly Base Fee", "Owner Email", "Primary Domain", "Created At"])
    for s in items:
        w.writerow([
            s.get("id"), s.get("partner_code") or s.get("institute_code"), s.get("company_name") or s.get("name"), s.get("region") or s.get("board"),
            s.get("status"), s.get("plan_code"), s.get("institutes_count_reported") or 0, s.get("max_institutes_quota") or 25,
            s.get("students_count_reported") or s.get("students_count") or 0, s.get("monthly_base_fee") or 0,
            s.get("owner_email"), s.get("primary_domain") or s.get("custom_domain") or "", s.get("created_at"),
        ])
    await record_platform_audit(actor, "PARTNERS_EXPORT_CSV", "master_partners", None, request=request)
    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=shamiit_partners_directory.csv"},
    )


@router.post("/partners/register")
@router.post("/institutes/register")
async def register_institute_and_invite(
    body: InstituteRegisterRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.create")),
):
    if not body.admin_email or "@" not in body.admin_email:
        raise HTTPException(status_code=400, detail="Valid primary administrator email is required")

    raw_token = secrets.token_urlsafe(32)
    token_hash = hashlib.sha256(raw_token.encode("utf-8")).hexdigest()

    res = await call_sp(
        "fn_platform_register_institute_and_invite",
        "%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s::JSONB, %s::JSONB, %s::JSONB, %s, %s::UUID",
        (
            body.name,
            body.institute_code,
            body.address,
            body.phone,
            body.institute_email,
            body.board,
            body.admin_name,
            body.admin_email,
            body.admin_phone,
            body.plan_code,
            body.billing_cycle,
            body.custom_domain,
            json.dumps(body.branding or {}),
            json.dumps(body.academic_config or {}),
            json.dumps(body.feature_overrides or []),
            token_hash,
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Institute registration failed"))

    institute_id = str(res["institute_id"])

    # Record initial agreement acceptance if provided (SP resolves current version_id cleanly)
    for ag_id in body.agreement_ids_accepted or []:
        try:
            await call_sp(
                "fn_platform_record_agreement_acceptance",
                "%s::UUID, %s::UUID, %s::UUID, %s::UUID, %s, %s, %s, %s",
                (institute_id, ag_id, None, actor["id"], body.admin_name, body.admin_email, "invited_admin", request.client.host if request.client else None),
            )
        except Exception:
            pass

    # Dispatch activation invitation email cleanly (never block if SMTP disabled locally)
    try:
        email_svc = get_email_service()
        email_svc.send_email(
            to_email=body.admin_email.strip().lower(),
            subject=f"Activate your EduSHAMIIT Admin Account — {body.name}",
            html_content=(
                f"<p>Hello {body.admin_name},</p>"
                f"<p>Your institute <strong>{body.name}</strong> has been registered on EduSHAMIIT.</p>"
                f"<p>Use activation token <code>{raw_token}</code> on the Account Activation screen (expires in 72 hours).</p>"
            ),
        )
    except Exception:
        pass

    await record_platform_audit(
        actor,
        "INSTITUTE_REGISTERED",
        "institutes",
        institute_id,
        target_institute_id=institute_id,
        request=request,
        metadata={"institute_code": res.get("institute_code"), "plan": body.plan_code, "admin_email": body.admin_email},
    )

    domain_probe = None
    try:
        from app.services.domain_service import (
            auto_sync_and_verify_saved_domain,
            invalidate_domain_cache,
            sync_nginx_portal_map,
        )
        invalidate_domain_cache()
        if body.custom_domain and body.custom_domain.strip():
            domain_probe = await auto_sync_and_verify_saved_domain(
                institute_id,
                body.custom_domain,
                request=request,
                portal_type="partner",
                actor_id=actor["id"],
            )
        else:
            await sync_nginx_portal_map()
    except Exception:
        pass

    return {
        "success": True,
        "message": f"Partner '{body.name}' onboarded and activation invite issued to {body.admin_email}.",
        "data": {**res, "activation_token": raw_token, "domain_probe": domain_probe},
    }


@router.get("/partners/{institute_id}")
@router.get("/institutes/{institute_id}")
async def get_institute_detail(
    institute_id: str,
    actor: dict = Depends(require_platform_permission("platform.institutes.read")),
):
    enforce_platform_institute_scope(actor, institute_id)
    data = await call_sp("fn_platform_get_institute_detail", "%s::UUID", (institute_id,))
    if not isinstance(data, dict) or not data.get("found"):
        raise HTTPException(status_code=404, detail="Institute not found")
    return {"success": True, "data": data}


@router.put("/partners/{institute_id}/profile")
@router.put("/institutes/{institute_id}/profile")
async def update_institute_profile(
    institute_id: str,
    body: InstituteProfileUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.update")),
):
    enforce_platform_institute_scope(actor, institute_id)
    if body.custom_domain and body.custom_domain.strip():
        from app.services.domain_service import is_reserved_platform_host, normalize_hostname
        clean_dom = normalize_hostname(body.custom_domain)
        if is_reserved_platform_host(clean_dom):
            raise HTTPException(
                status_code=400,
                detail=f"Host '{clean_dom or body.custom_domain}' is reserved for the platform gateway and cannot be bound to a single partner.",
            )

    res = await call_sp(
        "fn_platform_update_institute_profile",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s, %s, %s::JSONB, %s::JSONB, %s::JSONB, %s::UUID",
        (
            institute_id,
            body.name,
            body.institute_email,
            body.phone,
            body.address,
            body.board,
            body.custom_domain,
            body.owner_name,
            body.owner_email,
            json.dumps(body.branding) if body.branding is not None else None,
            json.dumps(body.academic_config) if body.academic_config is not None else None,
            json.dumps(body.module_toggles) if body.module_toggles is not None else None,
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=int((res or {}).get("status_code") or 400), detail=(res or {}).get("error", "Institute update failed"))

    await record_platform_audit(actor, "INSTITUTE_UPDATED", "institutes", institute_id, target_institute_id=institute_id, request=request)
    domain_probe = None
    try:
        from app.services.domain_service import (
            auto_sync_and_verify_saved_domain,
            invalidate_domain_cache,
            sync_nginx_portal_map,
        )
        invalidate_domain_cache()
        if body.custom_domain and body.custom_domain.strip():
            domain_probe = await auto_sync_and_verify_saved_domain(
                institute_id,
                body.custom_domain,
                request=request,
                portal_type="partner",
                actor_id=actor["id"],
            )
        else:
            await sync_nginx_portal_map()
    except Exception:
        pass
    return {"success": True, "data": {**res, "domain_probe": domain_probe}}


@router.post("/institutes/{institute_id}/invite-admin")
async def issue_or_resend_institute_admin_invite(
    institute_id: str,
    body: InstituteAdminInviteRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.update")),
):
    enforce_platform_institute_scope(actor, institute_id)
    if not body.email or "@" not in body.email:
        raise HTTPException(status_code=400, detail="Valid administrator email is required")

    raw_token = secrets.token_urlsafe(32)
    token_hash = hashlib.sha256(raw_token.encode("utf-8")).hexdigest()
    res = await call_sp(
        "fn_platform_resend_or_issue_institute_invite",
        "%s::UUID, %s, %s, %s, %s, %s, %s::UUID",
        (institute_id, body.email, body.full_name, body.phone, body.role_name, token_hash, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Failed to issue invite"))

    try:
        email_svc = get_email_service()
        email_svc.send_email(
            to_email=body.email.strip().lower(),
            subject=f"Activate your EduSHAMIIT Admin Account — {res.get('institute_name')}",
            html_content=(
                f"<p>Hello {body.full_name},</p>"
                f"<p>You have been invited as an administrator for <strong>{res.get('institute_name')}</strong>.</p>"
                f"<p>Use activation token <code>{raw_token}</code> within 72 hours.</p>"
            ),
        )
    except Exception:
        pass

    await record_platform_audit(actor, "INSTITUTE_ADMIN_INVITED", "institute_admin_invitations", str(res.get("invitation_id")), target_institute_id=institute_id, request=request)
    return {"success": True, "data": {**res, "activation_token": raw_token}}


@router.post("/institutes/{institute_id}/invitations/{invitation_id}/revoke")
async def revoke_institute_admin_invite(
    institute_id: str,
    invitation_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.update")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp("fn_platform_revoke_institute_invite", "%s::UUID, %s::UUID", (institute_id, invitation_id))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Invitation not found"))
    await record_platform_audit(actor, "INSTITUTE_INVITATION_REVOKED", "institute_admin_invitations", invitation_id, target_institute_id=institute_id, request=request)
    return {"success": True, "data": res}


@router.put("/institutes/{institute_id}/configuration")
async def update_institute_configuration(
    institute_id: str,
    body: InstituteConfigurationUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.update")),
):
    enforce_platform_institute_scope(actor, institute_id)
    if body.custom_domain and body.custom_domain.strip():
        from app.services.domain_service import is_reserved_platform_host, normalize_hostname
        clean_dom = normalize_hostname(body.custom_domain)
        if is_reserved_platform_host(clean_dom):
            raise HTTPException(
                status_code=400,
                detail=f"Host '{clean_dom or body.custom_domain}' is reserved for the platform gateway and cannot be bound to a single partner.",
            )

    res = await call_sp(
        "fn_platform_update_institute_configuration",
        "%s::UUID, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s, %s::INT",
        (
            institute_id,
            body.system_name,
            body.timezone,
            body.date_format,
            body.enable_two_factor,
            body.send_renewal_reminders,
            body.custom_domain,
            body.auto_logout_minutes,
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=int((res or {}).get("status_code") or 404), detail=(res or {}).get("error", "Institute configuration update failed"))
    domain_probe = None
    try:
        from app.services.domain_service import (
            auto_sync_and_verify_saved_domain,
            invalidate_domain_cache,
            sync_nginx_portal_map,
        )
        invalidate_domain_cache()
        if body.custom_domain and body.custom_domain.strip():
            domain_probe = await auto_sync_and_verify_saved_domain(
                institute_id,
                body.custom_domain,
                request=request,
                portal_type="partner",
                actor_id=actor["id"],
            )
        else:
            await sync_nginx_portal_map()
    except Exception:
        pass
    await record_platform_audit(actor, "INSTITUTE_CONFIGURATION_UPDATED", "system_configurations", institute_id, target_institute_id=institute_id, request=request)
    return {"success": True, "data": {**res, "domain_probe": domain_probe}}


@router.post("/partners/{institute_id}/trial-extend")
@router.post("/institutes/{institute_id}/trial-extend")
async def extend_institute_trial_period(
    institute_id: str,
    body: TrialExtendRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.manage")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp(
        "fn_platform_extend_institute_trial",
        "%s::UUID, %s::INT, %s, %s::UUID",
        (institute_id, body.extra_days, body.reason, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to extend trial"))
    await record_platform_audit(actor, "INSTITUTE_TRIAL_EXTENDED", "institute_subscriptions", institute_id, target_institute_id=institute_id, reason=body.reason, request=request, metadata=res)
    return {"success": True, "data": res}


@router.post("/partners/{institute_id}/status")
@router.post("/institutes/{institute_id}/status")
async def transition_institute_status(
    institute_id: str,
    body: InstituteStatusRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.suspend")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp(
        "fn_platform_update_institute_status",
        "%s::UUID, %s, %s, %s::UUID",
        (institute_id, body.action, body.reason, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Status update failed"))

    await record_platform_audit(
        actor,
        f"INSTITUTE_{body.action.upper()}",
        "institutes",
        institute_id,
        target_institute_id=institute_id,
        reason=body.reason,
        request=request,
        metadata=res,
    )
    return {"success": True, "data": res}


@router.post("/partners/bulk-status")
@router.post("/institutes/bulk-status")
async def bulk_transition_institute_status(
    body: BulkInstituteStatusRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.suspend")),
):
    if not body.institute_ids:
        raise HTTPException(status_code=400, detail="Select at least one institute")
    results = []
    for sid in body.institute_ids:
        enforce_platform_institute_scope(actor, sid)
        res = await call_sp(
            "fn_platform_update_institute_status",
            "%s::UUID, %s, %s, %s::UUID",
            (sid, body.action, body.reason, actor["id"]),
        )
        results.append({"institute_id": sid, **(res or {})})
    await record_platform_audit(
        actor,
        f"INSTITUTE_BULK_{body.action.upper()}",
        "institutes",
        None,
        reason=body.reason,
        request=request,
        metadata={"institute_ids": body.institute_ids},
    )
    return {"success": True, "data": {"results": results}}


@router.post("/partners/bulk-delete")
@router.post("/institutes/bulk-delete")
async def bulk_delete_partners(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.suspend")),
):
    institute_ids = [str(s) for s in (payload.get("institute_ids") or payload.get("partner_ids") or []) if s]
    if not institute_ids:
        raise HTTPException(status_code=400, detail="Select at least one partner")
    results = []
    for sid in institute_ids:
        enforce_platform_institute_scope(actor, sid)
        res = await call_sp("fn_platform_soft_delete_institute", "%s::UUID, %s::UUID", (sid, actor["id"])) or {}
        results.append({"institute_id": sid, **res})
    await sync_nginx_portal_map() if "sync_nginx_portal_map" in globals() else None
    await record_platform_audit(
        actor,
        "PARTNER_BULK_DELETED",
        "institutes",
        None,
        reason=str(payload.get("reason") or "Bulk partner offboarding"),
        request=request,
        metadata={"institute_ids": institute_ids},
    )
    return {"success": True, "data": {"results": results, "deleted_count": sum(1 for r in results if r.get("success"))}}


@router.post("/partners/bulk-plan")
@router.post("/institutes/bulk-plan")
async def bulk_assign_partner_plan(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.manage")),
):
    institute_ids = [str(s) for s in (payload.get("institute_ids") or payload.get("partner_ids") or []) if s]
    plan_code = str(payload.get("plan_code") or "").strip()
    billing_cycle = str(payload.get("billing_cycle") or "monthly").strip()
    reason = str(payload.get("reason") or f"Bulk plan update to {plan_code}")
    if not institute_ids or not plan_code:
        raise HTTPException(status_code=400, detail="institute_ids and plan_code are required")
    results = []
    for sid in institute_ids:
        enforce_platform_institute_scope(actor, sid)
        res = await call_sp(
            "fn_platform_change_institute_subscription",
            "%s::UUID, %s, %s, %s, %s, %s::UUID",
            (sid, "change_plan", plan_code, billing_cycle, reason, actor["id"]),
        ) or {}
        results.append({"institute_id": sid, **res})
    await record_platform_audit(actor, "PARTNER_BULK_PLAN", "institute_subscriptions", None, reason=reason, request=request, metadata={"institute_ids": institute_ids, "plan_code": plan_code})
    return {"success": True, "data": {"results": results}}


@router.delete("/partners/{institute_id}")
@router.delete("/institutes/{institute_id}")
async def soft_delete_partner(
    institute_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.suspend")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp("fn_platform_soft_delete_institute", "%s::UUID, %s::UUID", (institute_id, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to delete partner")
    await record_platform_audit(actor, "PARTNER_DELETED", "institutes", institute_id, target_institute_id=institute_id, request=request)
    return {"success": True, "data": res}


@router.get("/partner-users")
@router.get("/institute-users")
async def list_institute_users_overview(
    institute_id: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    role: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(25, ge=1, le=200),
    sort_by: str = Query("created_at"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("DESC"),
    actor: dict = Depends(require_platform_permission("platform.institutes.read")),
):
    if institute_id:
        enforce_platform_institute_scope(actor, institute_id)
    sd = "ASC" if (sort_dir or sort_order or "DESC").upper() == "ASC" else "DESC"
    data = await call_sp(
        "fn_platform_list_institute_users",
        "%s::UUID, %s, %s, %s, %s::INT, %s::INT, %s, %s",
        (institute_id, search, role, status, page, page_size, sort_by or "created_at", sd),
    )
    return {"success": True, "data": data or {"items": [], "total": 0, "page": page, "page_size": page_size}}
