"""
Platform Institute Management Endpoints
====================================
Paginated directory, invitation-based institute registration (never creates passwords
manually), 11-tab institute detail, profile/config updates, suspend-with-reason /
activate / reactivate, bulk status transitions, CSV export, and institute user overview.
"""

from __future__ import annotations

from app.utils.csv_safety import SafeCsvDictWriter, SafeCsvWriter
import asyncio
import csv
import hashlib
import io
import json
import logging
import os
import secrets
import urllib.parse
from typing import Any, Dict, List, Optional

logger = logging.getLogger(__name__)

import httpx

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
    owner_password: Optional[str] = None
    admin_password: Optional[str] = None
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
    owner_password: Optional[str] = None
    pan_number: Optional[str] = None
    aadhaar_number: Optional[str] = None
    gst_number: Optional[str] = None
    clear_pan: Optional[bool] = False
    clear_aadhaar: Optional[bool] = False
    clear_gst: Optional[bool] = False
    branding: Optional[Dict[str, Any]] = None
    academic_config: Optional[Dict[str, Any]] = None
    module_toggles: Optional[Dict[str, Any]] = None


logger = logging.getLogger(__name__)


async def _sync_partner_owner_and_federated_edge(
    *,
    institute_id: str,
    old_owner_email: str,
    new_owner_email: str,
    owner_name: str,
    owner_password: Optional[str],
    company_name: str,
    custom_domain: Optional[str],
    branding: Optional[Dict[str, Any]],
) -> Dict[str, Any]:
    """
    Propagate Partner owner email, credentials, and domain changes across:
    1) Master DB invitations, `profiles` (Partner 360 Users tab), and `partner_domains`
    2) Non-HQ `master_users` / `auth.users` / `platform_users` matching old_owner_email
    3) Federated EduSHAMIIT Edge API (`/api/public/sync-partner-tenant`) so the Partner
       Owner can immediately sign in on their dedicated custom domain with updated credentials.
    """
    from app.config import settings
    from app.services.db_pool import exec_one, exec_sql
    from app.services.domain_service import normalize_hostname

    clean_new = (new_owner_email or "").strip().lower()
    clean_old = (old_owner_email or "").strip().lower()
    clean_name = (owner_name or company_name or "Partner Owner").strip()
    clean_dom = normalize_hostname(custom_domain)
    pw_val = (owner_password or "").strip()
    hq_id = str(getattr(settings, "SHAMIIT_HQ_INSTITUTE_ID", "00000000-0000-0000-0000-000000000001")).lower()
    local_action = "none"

    if clean_dom and "." in clean_dom and institute_id.lower() != hq_id:
        try:
            await exec_sql(
                """
                UPDATE public.partner_domains
                SET is_primary = FALSE
                WHERE partner_id = %s::uuid AND LOWER(domain) <> LOWER(%s) AND is_primary = TRUE;
                INSERT INTO public.partner_domains (partner_id, domain, is_primary, is_active, enforce_https, verification_token)
                VALUES (%s::uuid, %s, TRUE, TRUE, TRUE, %s)
                ON CONFLICT (domain) DO UPDATE SET
                    partner_id = EXCLUDED.partner_id,
                    is_primary = TRUE,
                    is_active = TRUE;
                """,
                (institute_id, clean_dom, institute_id, clean_dom, f"shamiit-master-verify={secrets.token_hex(8)}"),
                fetch=False,
            )
        except Exception as exc:
            logger.warning("[partner_sync] partner_domains sync warning: %s", exc)

    if clean_new and "@" in clean_new:
        # 1. Keep pending invitations aligned with updated owner email & name
        try:
            await exec_sql(
                """
                UPDATE public.partner_invitations
                SET email = %s, full_name = COALESCE(NULLIF(%s, ''), full_name)
                WHERE partner_id = %s::uuid AND accepted_at IS NULL;
                """,
                (clean_new, clean_name, institute_id),
                fetch=False,
            )
        except Exception as exc:
            logger.warning("[partner_sync] partner_invitations update warning: %s", exc)
        try:
            await exec_sql(
                """
                UPDATE public.institute_admin_invitations
                SET email = %s, full_name = COALESCE(NULLIF(%s, ''), full_name)
                WHERE institute_id = %s::uuid AND status = 'pending';
                """,
                (clean_new, clean_name, institute_id),
                fetch=False,
            )
        except Exception as exc:
            logger.warning("[partner_sync] institute_admin_invitations update warning: %s", exc)

        # 2. Keep Partner 360 Users tab (`public.profiles` for this partner) up to date
        try:
            prof = await exec_one(
                """
                SELECT id::text AS id, email
                FROM public.profiles
                WHERE institute_id = %s::uuid
                  AND (LOWER(email) = LOWER(%s) OR LOWER(email) = LOWER(%s) OR LOWER(COALESCE(role, '')) IN ('super_admin', 'admin', 'partner_owner'))
                ORDER BY (LOWER(email) = LOWER(%s)) DESC, created_at ASC
                LIMIT 1;
                """,
                (institute_id, clean_old or clean_new, clean_new, clean_old or clean_new),
            )
            if prof:
                await exec_sql(
                    "UPDATE public.profiles SET email = %s, full_name = COALESCE(NULLIF(%s, ''), full_name), updated_at = NOW() WHERE id = %s::uuid;",
                    (clean_new, clean_name, prof["id"]),
                    fetch=False,
                )
        except Exception as exc:
            logger.warning("[partner_sync] profile sync warning: %s", exc)

        # 3. Update non-HQ Master Partner account if an existing Partner user matched old_owner_email
        if institute_id.lower() != hq_id and (clean_old or pw_val):
            try:
                mu = await exec_one(
                    """
                    SELECT id::text AS id, auth_user_id::text AS auth_user_id, email
                    FROM public.master_users
                    WHERE deleted_at IS NULL AND COALESCE(is_company_owner, FALSE) = FALSE
                      AND (LOWER(email) = LOWER(%s) OR LOWER(email) = LOWER(%s))
                    ORDER BY (LOWER(email) = LOWER(%s)) DESC
                    LIMIT 1;
                    """,
                    (clean_old or clean_new, clean_new, clean_old or clean_new),
                )
                if mu:
                    conflict = await exec_one(
                        "SELECT id::text FROM public.master_users WHERE LOWER(email) = LOWER(%s) AND id <> %s::uuid AND deleted_at IS NULL LIMIT 1;",
                        (clean_new, mu["id"]),
                    )
                    target_mu_email = clean_new if not conflict else str(mu["email"])
                    if pw_val:
                        await exec_sql(
                            "UPDATE public.master_users SET email = %s, full_name = %s, password_hash = crypt(%s, gen_salt('bf')), updated_at = NOW() WHERE id = %s::uuid;",
                            (target_mu_email, clean_name, pw_val, mu["id"]),
                            fetch=False,
                        )
                        if mu.get("auth_user_id"):
                            from app.services.supabase_client import get_supabase
                            try:
                                await get_supabase().auth().admin_update_user(
                                    str(mu["auth_user_id"]),
                                    {"email": target_mu_email, "password": pw_val, "email_confirm": True},
                                )
                            except Exception:
                                pass
                        local_action = "updated_master_and_password"
                    elif target_mu_email != str(mu["email"] or "").lower():
                        await exec_sql(
                            "UPDATE public.master_users SET email = %s, full_name = %s, updated_at = NOW() WHERE id = %s::uuid;",
                            (target_mu_email, clean_name, mu["id"]),
                            fetch=False,
                        )
                        if mu.get("auth_user_id"):
                            from app.services.supabase_client import get_supabase
                            try:
                                await get_supabase().auth().admin_update_user(
                                    str(mu["auth_user_id"]),
                                    {"email": target_mu_email, "email_confirm": True},
                                )
                            except Exception:
                                pass
                        local_action = "updated_master_email"
            except Exception as exc:
                logger.warning("[partner_sync] master_users sync warning: %s", exc)

    # Keep Central Identity & Org Hub in sync automatically
    try:
        from app.services.central_identity_service import (
            ensure_central_domain,
            ensure_central_identity_membership,
            ensure_central_org,
        )
        await ensure_central_org(
            org_id=institute_id,
            name=company_name,
            org_type="PARTNER",
            app_code="edushamiit_partners",
            parent_org_id=settings.SHAMIIT_HQ_INSTITUTE_ID,
            root_partner_id=institute_id,
            primary_domain=clean_dom or "",
            owner_email=clean_new or clean_old or "",
            owner_name=clean_name,
        )
        if clean_dom and "." in clean_dom:
            await ensure_central_domain(
                org_id=institute_id,
                domain=clean_dom,
                portal_type="partner",
                app_code="edushamiit_partners",
                is_primary=True,
                is_active=True,
            )
        if clean_new and "@" in clean_new:
            await ensure_central_identity_membership(
                email=clean_new,
                org_id=institute_id,
                role_code="platform_owner",
                portal_scope="partner",
                app_code="edushamiit_partners",
                full_name=clean_name,
                password=pw_val or None,
                source_stack="master",
                is_primary=True,
            )
    except Exception as exc:
        logger.warning("[partner_sync] central identity sync warning: %s", exc)

    # 4. Federated push to EduSHAMIIT Edge API (/api/public/sync-partner-tenant)
    federated_res: Dict[str, Any] = {"synced": False}
    edge_sync_url = (os.environ.get("EDUSHAMIIT_EDGE_SYNC_URL") or "").strip()
    if edge_sync_url and os.environ.get("TESTING") != "1":
        parsed = urllib.parse.urlparse(edge_sync_url)
        edge_base = f"{parsed.scheme}://{parsed.netloc}"
        sync_secret = (os.environ.get("MASTER_SYNC_SECRET") or os.environ.get("JWT_SECRET") or "").strip()
        bundle = await call_sp("fn_master_get_partner_sync_bundle", "%s::UUID", (institute_id,)) or {}
        active_manifest = bundle.get("domains") or []
        merged_branding = dict(bundle.get("branding_json") or {}) if isinstance(bundle.get("branding_json"), dict) else {}
        if isinstance(branding, dict):
            merged_branding.update({k: v for k, v in branding.items() if v is not None})
        try:
            async with httpx.AsyncClient(timeout=8.0) as client:
                r = await client.post(
                    f"{edge_base}/api/public/sync-partner-tenant",
                    json={
                        "partner_id": institute_id,
                        "company_name": bundle.get("company_name") or company_name,
                        "partner_code": bundle.get("partner_code") or "",
                        "status": bundle.get("status") or "active",
                        "custom_domain": clean_dom or (bundle.get("custom_domain") or ""),
                        "old_owner_email": clean_old,
                        "owner_email": clean_new or (bundle.get("owner_email") or ""),
                        "owner_name": clean_name or (bundle.get("owner_name") or ""),
                        "owner_phone": bundle.get("owner_phone") or merged_branding.get("contact_phone") or "",
                        "contact_email": bundle.get("contact_email") or clean_new or merged_branding.get("contact_email") or "",
                        "contact_phone": bundle.get("owner_phone") or merged_branding.get("contact_phone") or "",
                        "address": bundle.get("address") or merged_branding.get("address") or "",
                        "city": bundle.get("city") or merged_branding.get("city") or "",
                        "state": bundle.get("state") or merged_branding.get("state") or "",
                        "country": bundle.get("country") or merged_branding.get("country") or "India",
                        "pincode": bundle.get("pincode") or merged_branding.get("pincode") or "",
                        "plan_code": bundle.get("plan_code") or "edushamiit_premium",
                        "max_institutes_quota": int(bundle.get("max_institutes_quota") or 25),
                        "max_students_quota": int(bundle.get("max_students_quota") or 5000),
                        "owner_password": pw_val or None,
                        "branding": merged_branding,
                        "domains": active_manifest,
                    },
                    headers={"X-Master-Sync-Secret": sync_secret},
                )
            if r.status_code == 200 and r.headers.get("content-type", "").startswith("application/json"):
                federated_res = {"synced": True, **r.json()}
            else:
                federated_res = {"synced": False, "status_code": r.status_code, "detail": r.text[:200]}
        except Exception as exc:
            federated_res = {"synced": False, "error": str(exc)}
        if not federated_res.get("synced"):
            try:
                await call_sp(
                    "fn_partner_provisioning_enqueue",
                    "%s::UUID, %s::UUID, %s, %s::JSONB",
                    (
                        institute_id,
                        None,
                        "federated_edge_sync",
                        json.dumps({
                            "email": clean_new or (bundle.get("owner_email") or ""),
                            "owner_name": clean_name or (bundle.get("owner_name") or ""),
                            "company_name": bundle.get("company_name") or company_name,
                            "primary_domain": clean_dom or (bundle.get("custom_domain") or ""),
                            "contact_email": bundle.get("contact_email") or "",
                            "contact_phone": bundle.get("owner_phone") or "",
                        }),
                    ),
                )
                federated_res["retry_queued"] = True
            except Exception:
                pass

    return {"local_action": local_action, "federated": federated_res}


async def _push_partner_lifecycle_to_edge(
    partner_id: str,
    *,
    deleted: bool = False,
    status: Optional[str] = None,
    custom_domain: Optional[str] = None,
) -> Dict[str, Any]:
    """Push Partner archive/restore/suspend/reactivate lifecycle + manifest update to EduSHAMIIT Edge API."""
    edge_sync_url = (os.environ.get("EDUSHAMIIT_EDGE_SYNC_URL") or "").strip()
    if not edge_sync_url or os.environ.get("TESTING") == "1":
        return {"synced": False, "reason": "edge_sync_disabled"}

    parsed = urllib.parse.urlparse(edge_sync_url)
    edge_base = f"{parsed.scheme}://{parsed.netloc}"
    sync_secret = (os.environ.get("MASTER_SYNC_SECRET") or os.environ.get("JWT_SECRET") or "").strip()
    bundle = await call_sp("fn_master_get_partner_sync_bundle", "%s::UUID", (partner_id,)) or {}
    active_manifest = bundle.get("domains") or []
    eff_status = (status or ("archived" if deleted else bundle.get("status") or "active")).strip().lower()
    eff_domain = custom_domain if custom_domain is not None else (bundle.get("custom_domain") or "")
    try:
        async with httpx.AsyncClient(timeout=8.0) as client:
            r = await client.post(
                f"{edge_base}/api/public/sync-partner-tenant",
                json={
                    "partner_id": str(partner_id),
                    "company_name": bundle.get("company_name") or "Partner Portal",
                    "partner_code": bundle.get("partner_code") or "",
                    "status": eff_status,
                    "deleted": bool(deleted),
                    "custom_domain": "" if deleted else eff_domain,
                    "owner_email": bundle.get("owner_email") or "",
                    "owner_name": bundle.get("owner_name") or "",
                    "owner_phone": bundle.get("owner_phone") or "",
                    "contact_email": bundle.get("contact_email") or "",
                    "contact_phone": bundle.get("owner_phone") or "",
                    "address": bundle.get("address") or "",
                    "city": bundle.get("city") or "",
                    "state": bundle.get("state") or "",
                    "country": bundle.get("country") or "India",
                    "pincode": bundle.get("pincode") or "",
                    "plan_code": bundle.get("plan_code") or "edushamiit_premium",
                    "max_institutes_quota": int(bundle.get("max_institutes_quota") or 25),
                    "max_students_quota": int(bundle.get("max_students_quota") or 5000),
                    "branding": bundle.get("branding_json") or {},
                    "domains": active_manifest,
                },
                headers={"X-Master-Sync-Secret": sync_secret},
            )
        if r.status_code == 200 and r.headers.get("content-type", "").startswith("application/json"):
            return {"synced": True, **r.json()}
        return {"synced": False, "status_code": r.status_code}
    except Exception as exc:
        return {"synced": False, "error": str(exc)}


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
    owner_email: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.institutes.read")),
):
    data = await call_sp(
        "fn_platform_check_institute_availability",
        "%s, %s, %s",
        (name, institute_code, custom_domain),
    )
    out = dict(data or {})
    from app.services.domain_service import (
        get_partner_default_base_domain,
        slugify_partner_subdomain,
        validate_domain_available_globally,
    )
    if custom_domain and custom_domain.strip():
        g_chk = await validate_domain_available_globally(custom_domain, raise_http=False)
        if not g_chk.get("available", True) or not out.get("domain_available", True):
            out["domain_available"] = False
            out["domain_conflict_name"] = out.get("domain_conflict_name") or g_chk.get("conflict_name")
            out["domain_conflict_message"] = (
                out.get("domain_conflict_message")
                or g_chk.get("error")
                or f"Domain '{custom_domain.strip()}' is already assigned."
            )
    else:
        base_dom = get_partner_default_base_domain()
        label = slugify_partner_subdomain(name or "new-domain", out.get("suggested_code"))
        chosen_sug = out.get("suggested_domain") or f"{label}.{base_dom}"
        for idx in range(10):
            cand = f"{label}.{base_dom}" if idx == 0 else f"{label}-{idx}.{base_dom}"
            g_chk = await validate_domain_available_globally(cand, raise_http=False)
            if g_chk.get("available", True):
                chosen_sug = cand
                break
        out["suggested_domain"] = chosen_sug
    clean_email = (owner_email or "").strip().lower()
    out["owner_email_available"] = True
    if clean_email:
        from app.services.db_pool import exec_sql as _exec_sql
        existing_rows = await _exec_sql(
            "SELECT company_name FROM public.master_partners WHERE LOWER(TRIM(owner_email)) = %s AND deleted_at IS NULL;",
            (clean_email,),
        )
        if existing_rows:
            out["shared_owner_partners"] = [r.get("company_name") for r in existing_rows if r.get("company_name")]
    return {"success": True, "data": out}


@router.get("/partners")
@router.get("/institutes")
async def list_platform_institutes(
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    subscription_status: Optional[str] = Query(None),
    plan_code: Optional[str] = Query(None),
    region: Optional[str] = Query(None),
    reg_from: Optional[str] = Query(None),
    reg_to: Optional[str] = Query(None),
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("desc"),
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=200),
    entity_type: str = Query("all"),
    partner_id: Optional[str] = Query(None),
    include_archived: bool = Query(False),
    actor: dict = Depends(require_platform_permission("platform.institutes.read")),
):
    clean_pid = None
    if partner_id and partner_id.strip().lower() not in ("", "all", "null", "none"):
        clean_pid = partner_id.strip()
    data = await call_sp(
        "fn_platform_list_institutes",
        "%s, %s, %s, %s, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s, %s, %s::INT, %s::INT, %s::UUID, %s, %s, %s::UUID, %s::BOOLEAN",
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
            region,
            entity_type or "all",
            clean_pid,
            bool(include_archived),
        ),
    )
    return {"success": True, "data": data or {"items": [], "total": 0, "page": page, "page_size": page_size, "summary": {}}}


@router.get("/partners/export")
@router.get("/institutes/export")
async def export_platform_institutes(
    request: Request,
    status: Optional[str] = Query(None),
    plan_code: Optional[str] = Query(None),
    entity_type: str = Query("all"),
    partner_id: Optional[str] = Query(None),
    include_archived: bool = Query(False),
    actor: dict = Depends(require_platform_permission("platform.institutes.read")),
):
    clean_pid = None
    if partner_id and partner_id.strip().lower() not in ("", "all", "null", "none"):
        clean_pid = partner_id.strip()
    data = await call_sp(
        "fn_platform_list_institutes",
        "%s, %s, %s, %s, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s, %s, %s::INT, %s::INT, %s::UUID, %s, %s, %s::UUID, %s::BOOLEAN",
        (None, status, None, plan_code, None, None, "created_at", "desc", 1, 200, actor["id"], None, entity_type or "all", clean_pid, bool(include_archived)),
    )
    items = (data or {}).get("items") or []
    buf = io.StringIO()
    w = SafeCsvWriter(buf)
    w.writerow(["Organization ID", "Type", "Code", "Organization", "Owning Partner", "Region", "Status", "Plan", "Institutes Managed", "Max Institutes Quota", "Tagged People (Direct)", "Tagged People (Network)", "Students Managed", "Monthly Base Fee", "Owner Email", "Primary Domain", "Created At"])
    for s in items:
        w.writerow([
            s.get("id"), s.get("entity_type") or ("PARTNER" if s.get("is_partner") else "INSTITUTE"),
            s.get("partner_code") or s.get("institute_code"), s.get("company_name") or s.get("name"),
            s.get("owner_partner_name") or ("Self (B2B Partner)" if s.get("is_partner") else "Direct / HQ"),
            s.get("region") or s.get("board"),
            s.get("status"), s.get("plan_code"), s.get("institutes_count_reported") or 0, s.get("max_institutes_quota") or 25,
            s.get("tagged_people_count") or 0, s.get("network_tagged_people_count") or 0,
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

    initial_pw = (body.owner_password or body.admin_password or "").strip()
    if initial_pw and len(initial_pw) < 8:
        raise HTTPException(status_code=400, detail="Initial owner password must be at least 8 characters long")

    if body.custom_domain and body.custom_domain.strip():
        from app.services.domain_service import validate_domain_available_globally
        await validate_domain_available_globally(body.custom_domain, raise_http=True)

    raw_token = secrets.token_urlsafe(32)
    token_hash = hashlib.sha256(raw_token.encode("utf-8")).hexdigest()

    res = await call_sp(
        "fn_platform_register_institute_and_invite",
        "%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s::JSONB, %s::JSONB, %s::JSONB, %s, %s::UUID, %s::BOOLEAN",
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
            not bool(initial_pw),
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        err_code = int((res or {}).get("status_code") or 400)
        raise HTTPException(status_code=err_code, detail=(res or {}).get("error", "Partner registration failed"))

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

    from app.middleware.auth import get_central_login_url
    from app.services.domain_service import ensure_partner_portal_domain
    resolved_partner_domain = await ensure_partner_portal_domain(
        partner_id=institute_id,
        company_name=body.name,
        partner_code=str(res.get("institute_code") or ""),
        explicit_domain=body.custom_domain,
    )
    portal_login_url = f"https://{resolved_partner_domain}/login"
    portal_reset_url = f"https://{resolved_partner_domain}/forgot-password"
    activate_url = get_central_login_url(f"/activate-partner?token={raw_token}")

    # Dispatch activation / onboarding email cleanly (never block if SMTP disabled locally)
    email_sent = False
    try:
        email_svc = get_email_service()
        if initial_pw:
            email_html = (
                f"<p>Hello {body.admin_name},</p>"
                f"<p>Your partner organization <strong>{body.name}</strong> has been provisioned on SHAMIIT Cloud.</p>"
                f"<p>You can sign in immediately using the initial password configured during onboarding:</p>"
                f"<ul>"
                f"<li><strong>Dedicated Partner Portal:</strong> <a href='{portal_login_url}'>{portal_login_url}</a></li>"
                f"<li><strong>Centralized Activation / Login:</strong> <a href='{activate_url}'>{activate_url}</a></li>"
                f"<li><strong>Login Email:</strong> {body.admin_email.strip().lower()}</li>"
                f"</ul>"
                f"<p><strong>Next Steps — Connect Custom Domain &amp; Launch:</strong></p>"
                f"<ol>"
                f"<li>Sign in to your Partner Portal above and open <strong>Custom Domains</strong> (<code>/platform/domains</code>).</li>"
                f"<li>Add your custom domain or manage your assigned subdomain (<code>{resolved_partner_domain}</code>) and point its DNS <code>CNAME</code> or <code>A</code> record to SHAMIIT Edge.</li>"
                f"<li>Register your first Institute under <strong>Register Institute</strong> once your branding is set.</li>"
                f"</ol>"
                f"<p>You can set a new password at any time via <a href='{portal_reset_url}'>Forgot Password</a> on your portal login screen (OTP verification), "
                f"or use activation token <code>{raw_token}</code> (expires in 72 hours).</p>"
            )
        else:
            email_html = (
                f"<p>Hello {body.admin_name},</p>"
                f"<p>Your partner organization <strong>{body.name}</strong> has been registered on SHAMIIT Cloud and is <strong>pending activation</strong>.</p>"
                f"<p style='margin:16px 0;'><a href='{activate_url}' style='display:inline-block;padding:10px 18px;background:#059669;color:#FFFFFF;text-decoration:none;border-radius:6px;font-weight:600;'>Activate Partner Portal &amp; Set Password</a></p>"
                f"<p><strong>Dedicated Partner Portal URL:</strong> <a href='{portal_login_url}'>{portal_login_url}</a></p>"
                f"<p><strong>Activation Link:</strong> <a href='{activate_url}'>{activate_url}</a></p>"
                f"<p>Activation Token: <code>{raw_token}</code> (expires in 72 hours).</p>"
                f"<p><strong>Next Steps After Activation:</strong></p>"
                f"<ol>"
                f"<li>Set your Partner Owner password via the activation link above.</li>"
                f"<li>Sign in at <a href='{portal_login_url}'>{portal_login_url}</a> and configure your <strong>Custom Domains</strong> (CNAME / A record DNS setup) &amp; white-label branding.</li>"
                f"<li>Onboard your first Institute from <strong>Register Institute</strong>. You will also receive a confirmation email with domain DNS steps once activated.</li>"
                f"</ol>"
            )
        email_sent = bool(
            await asyncio.to_thread(
                email_svc.send_email,
                to_email=body.admin_email.strip().lower(),
                subject=f"Welcome to SHAMIIT Partner Portal — {body.name}",
                html_content=email_html,
            )
        )
        if not email_sent:
            logger.error("[register_institute_and_invite] EmailService returned False for %s (partner=%s)", body.admin_email, institute_id)
    except Exception as mail_exc:
        logger.error("[register_institute_and_invite] Failed to dispatch invite email to %s: %s", body.admin_email, mail_exc, exc_info=True)
        email_sent = False

    await record_platform_audit(
        actor,
        "INSTITUTE_REGISTERED",
        "institutes",
        institute_id,
        target_institute_id=institute_id,
        request=request,
        metadata={"institute_code": res.get("institute_code"), "plan": body.plan_code, "admin_email": body.admin_email},
    )

    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.read", "platform.institutes.create"),
            title=f"New Partner Onboarded: {body.name}",
            message=f"{body.name} ({res.get('institute_code')}) registered on plan '{body.plan_code}'. Activation invite queued for {body.admin_email}.",
            notif_type="partner_onboarded",
            category="Partners",
            priority="normal",
            reference_id=institute_id,
            reference_type="institute",
            action_url=f"/platform/institutes/{institute_id}",
            institute_id=institute_id,
            exclude_user_id=str(actor["id"]),
            metadata={"institute_code": res.get("institute_code"), "plan_code": body.plan_code, "email_dispatched": email_sent},
        )
    except Exception:
        pass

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

    owner_credentials_sync = await _sync_partner_owner_and_federated_edge(
        institute_id=institute_id,
        old_owner_email="",
        new_owner_email=body.admin_email,
        owner_name=body.admin_name,
        owner_password=initial_pw or None,
        company_name=body.name,
        custom_domain=resolved_partner_domain or body.custom_domain,
        branding={
            **(body.branding or {}),
            **{
                k: v
                for k, v in {
                    "contact_email": (body.institute_email or body.admin_email or "").strip(),
                    "contact_phone": (body.phone or body.admin_phone or "").strip(),
                    "address": (body.address or "").strip(),
                }.items()
                if v
            },
        },
    )

    private_workspace = None
    try:
        private_workspace = await call_sp(
            "fn_provision_institute_private_workspace",
            "%s::UUID",
            (institute_id,),
        )
    except Exception as ws_exc:
        logger.warning("[partner_register] private workspace provisioning warning for %s: %s", institute_id, ws_exc)

    try:
        from app.services.notification_hub import emit_notification
        await emit_notification(
            title=f"Partner Onboarded: {body.name}",
            message=f"Organization '{body.name}' ({res.get('institute_code') or 'Partner'}) provisioned for {body.admin_email}.",
            notif_type="partner_onboarded",
            category="Partners",
            priority="normal",
            institute_id=institute_id,
            reference_id=institute_id,
            reference_type="partner",
            action_url=f"/platform/institutes/{institute_id}",
            portal_scope="platform",
            actor_id=str(actor.get("id") or "") or None,
            actor_name=actor.get("full_name") or actor.get("email"),
            dedupe_key=f"partner_onboard:{institute_id}",
        )
    except Exception:
        pass

    return {
        "success": True,
        "message": (
            f"Partner '{body.name}' onboarded with initial credentials for {body.admin_email}."
            if initial_pw
            else f"Partner '{body.name}' onboarded and activation invite issued to {body.admin_email}."
        ),
        "data": {
            **res,
            "primary_domain": resolved_partner_domain,
            "activation_token": raw_token,
            "email_dispatched": email_sent,
            "initial_password_configured": bool(initial_pw),
            "portal_login_url": portal_login_url,
            "domain_probe": domain_probe,
            "owner_credentials_sync": owner_credentials_sync,
            "private_workspace": private_workspace,
        },
    }


@router.get("/partners/{institute_id}/documents/{doc_id}/download")
@router.get("/institutes/{institute_id}/documents/{doc_id}/download")
async def download_partner_360_document(
    institute_id: str,
    doc_id: str,
    download: int = Query(0, ge=0, le=1),
    actor: dict = Depends(require_platform_permission("platform.institutes.read", "partner.application.view")),
):
    enforce_platform_institute_scope(actor, institute_id)
    from fastapi.responses import Response
    from app.services.supabase_service import storage_download_object

    doc = await call_sp("fn_partner_admin_get_document_by_partner", "%s::UUID, %s::UUID", (institute_id, doc_id))
    if not isinstance(doc, dict) or not doc.get("storage_path"):
        raise HTTPException(status_code=404, detail="Partner document not found")

    bucket = str(doc.get("storage_bucket") or "master-assets")
    obj_path = str(doc.get("storage_path") or "")
    file_name = str(doc.get("file_name") or "document.pdf").replace('"', "")
    mime_type = str(doc.get("mime_type") or "application/pdf")
    try:
        raw_bytes = await storage_download_object(bucket, obj_path)
    except Exception as exc:
        logger.error("[partner360_doc_download] Storage fetch failed partner=%s doc=%s: %s", institute_id, doc_id, exc)
        raise HTTPException(status_code=502, detail="Could not retrieve document from storage")

    disp = "attachment" if download == 1 else "inline"
    return Response(
        content=raw_bytes,
        media_type=mime_type,
        headers={
            "Content-Disposition": f'{disp}; filename="{file_name}"',
            "X-Content-Type-Options": "nosniff",
        },
    )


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
    if body.owner_password is not None and body.owner_password.strip() and len(body.owner_password.strip()) < 8:
        raise HTTPException(status_code=400, detail="Owner password must be at least 8 characters")
    if body.custom_domain and body.custom_domain.strip():
        from app.services.domain_service import is_reserved_platform_host, normalize_hostname
        clean_dom = normalize_hostname(body.custom_domain)
        if is_reserved_platform_host(clean_dom):
            raise HTTPException(
                status_code=400,
                detail=f"Host '{clean_dom or body.custom_domain}' is reserved for the platform gateway and cannot be bound to a single partner.",
            )

    from app.services.db_pool import exec_one
    prev_row = await exec_one(
        "SELECT name, owner_email, owner_name, custom_domain FROM public.institutes WHERE id = %s::uuid LIMIT 1;",
        (institute_id,),
    ) or {}
    old_owner_email = str(prev_row.get("owner_email") or "").strip().lower()

    if body.custom_domain is not None and body.custom_domain.strip():
        from app.services.domain_service import validate_domain_available_globally
        await validate_domain_available_globally(body.custom_domain, exclude_org_id=institute_id, raise_http=True)

    import re as _re
    from app.config import settings as _cfg
    acad_cfg: Optional[Dict[str, Any]] = dict(body.academic_config) if body.academic_config is not None else None
    raw_gst = _re.sub(r"\s+", "", (body.gst_number or ((acad_cfg or {}).get("gst_number")) or ((acad_cfg or {}).get("udise_affiliation")) or "").upper())
    raw_pan = _re.sub(r"\s+", "", (body.pan_number or "").upper())
    raw_adh = _re.sub(r"\s+", "", (body.aadhaar_number or "").upper())
    clear_pan = bool(getattr(body, "clear_pan", False) or (acad_cfg or {}).get("clear_pan"))
    clear_adh = bool(getattr(body, "clear_aadhaar", False) or (acad_cfg or {}).get("clear_aadhaar"))
    clear_gst = bool(getattr(body, "clear_gst", False) or (acad_cfg or {}).get("clear_gst"))

    if raw_gst or raw_pan or raw_adh or clear_pan or clear_adh or clear_gst:
        acad_cfg = acad_cfg or {}
        salt = _cfg.JWT_SECRET or "shamiit_partner_salt"
        if clear_gst:
            acad_cfg["clear_gst"] = True
        elif raw_gst:
            acad_cfg["gst_number"] = raw_gst
            acad_cfg["udise_affiliation"] = raw_gst
        if clear_pan:
            acad_cfg["clear_pan"] = True
        elif raw_pan and "*" not in raw_pan:
            if not _re.match(r"^[A-Z]{5}\d{4}[A-Z]$", raw_pan):
                raise HTTPException(status_code=400, detail="Invalid PAN format (expected e.g. ABCDE1234F)")
            acad_cfg["pan_masked"] = f"{raw_pan[:5]}****{raw_pan[-1]}"
            acad_cfg["pan_hash"] = hashlib.sha256(f"{salt}:{raw_pan}".encode()).hexdigest()
        if clear_adh:
            acad_cfg["clear_aadhaar"] = True
        elif raw_adh and "X" not in raw_adh and "*" not in raw_adh:
            adh_digits = _re.sub(r"\D+", "", raw_adh)
            if not _re.match(r"^\d{12}$", adh_digits):
                raise HTTPException(status_code=400, detail="Valid 12-digit Aadhaar number is required")
            acad_cfg["aadhaar_last4"] = adh_digits[-4:]
            acad_cfg["aadhaar_hash"] = hashlib.sha256(f"{salt}:{adh_digits}".encode()).hexdigest()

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
            json.dumps(acad_cfg) if acad_cfg is not None else None,
            json.dumps(body.module_toggles) if body.module_toggles is not None else None,
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=int((res or {}).get("status_code") or 400), detail=(res or {}).get("error", "Institute update failed"))

    await record_platform_audit(actor, "INSTITUTE_UPDATED", "institutes", institute_id, target_institute_id=institute_id, request=request)
    from app.services.db_pool import exec_sql as _exec_sql
    from app.services.domain_service import (
        auto_sync_and_verify_saved_domain,
        invalidate_domain_cache,
        normalize_hostname,
        sync_nginx_portal_map,
    )
    if body.custom_domain is not None:
        clean_dom = normalize_hostname(body.custom_domain)
        if not clean_dom:
            await _exec_sql(
                "UPDATE public.institutes SET custom_domain = NULL, updated_at = NOW() WHERE id = %s::uuid; "
                "UPDATE public.master_partners SET primary_domain = '', updated_at = NOW() WHERE id = %s::uuid; "
                "UPDATE public.institute_domains SET is_active = FALSE, is_primary = FALSE, updated_at = NOW() WHERE institute_id = %s::uuid; "
                "UPDATE public.partner_domains SET is_active = FALSE, is_primary = FALSE WHERE partner_id = %s::uuid;",
                (institute_id, institute_id, institute_id, institute_id),
                fetch=False,
            )
        else:
            await _exec_sql(
                "UPDATE public.institute_domains SET is_active = FALSE, is_primary = FALSE, updated_at = NOW() WHERE institute_id = %s::uuid AND LOWER(TRIM(domain)) <> LOWER(%s); "
                "UPDATE public.partner_domains SET is_active = FALSE, is_primary = FALSE WHERE partner_id = %s::uuid AND LOWER(TRIM(domain)) <> LOWER(%s);",
                (institute_id, clean_dom, institute_id, clean_dom),
                fetch=False,
            )

    owner_credentials_sync = await _sync_partner_owner_and_federated_edge(
        institute_id=institute_id,
        old_owner_email=old_owner_email,
        new_owner_email=body.owner_email or old_owner_email,
        owner_name=body.owner_name or str(prev_row.get("owner_name") or ""),
        owner_password=body.owner_password,
        company_name=body.name or str(prev_row.get("name") or ""),
        custom_domain=body.custom_domain if body.custom_domain is not None else prev_row.get("custom_domain"),
        branding={
            **(body.branding or {}),
            **{
                k: v
                for k, v in {
                    "contact_email": (body.institute_email or prev_row.get("institute_email") or "").strip(),
                    "contact_phone": (body.phone or prev_row.get("phone") or "").strip(),
                    "address": (body.address or prev_row.get("address") or "").strip(),
                }.items()
                if v
            },
        },
    )
    domain_probe = None
    try:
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
    return {"success": True, "data": {**res, "domain_probe": domain_probe, "owner_credentials_sync": owner_credentials_sync}}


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

    # Keep partner_invitations synchronized with institute_admin_invitations so /activate-partner accepts re-issued tokens
    try:
        from app.services.db_pool import exec_sql as _exec_sql
        await _exec_sql(
            """
            INSERT INTO public.partner_invitations (partner_id, email, full_name, phone, token_hash, expires_at)
            SELECT %s::uuid, %s, %s, %s, %s, NOW() + INTERVAL '72 hours'
            WHERE EXISTS (SELECT 1 FROM public.master_partners WHERE id = %s::uuid AND deleted_at IS NULL);
            """,
            (institute_id, body.email.strip().lower(), body.full_name.strip(), (body.phone or "").strip(), token_hash, institute_id),
            fetch=False,
        )
    except Exception:
        pass

    from app.middleware.auth import get_central_login_url
    from app.services.domain_service import ensure_partner_portal_domain
    resolved_partner_domain = await ensure_partner_portal_domain(
        partner_id=institute_id,
        company_name=str(res.get("institute_name") or ""),
    )
    portal_login_url = f"https://{resolved_partner_domain}/login"
    activate_url = get_central_login_url(f"/activate-partner?token={raw_token}")
    email_sent = False
    try:
        email_svc = get_email_service()
        email_sent = bool(
            await asyncio.to_thread(
                email_svc.send_email,
                to_email=body.email.strip().lower(),
                subject=f"Activate your SHAMIIT Admin Account — {res.get('institute_name')}",
                html_content=(
                    f"<p>Hello {body.full_name},</p>"
                    f"<p>You have been invited as an administrator for <strong>{res.get('institute_name')}</strong>.</p>"
                    f"<p>Activate online: <a href='{activate_url}'>{activate_url}</a></p>"
                    f"<p>Dedicated Portal URL: <a href='{portal_login_url}'>{portal_login_url}</a></p>"
                    f"<p>Use activation token <code>{raw_token}</code> within 72 hours.</p>"
                ),
            )
        )
        if not email_sent:
            logger.error("[issue_or_resend_institute_admin_invite] EmailService returned False for %s (partner=%s)", body.email, institute_id)
    except Exception as mail_exc:
        logger.error("[issue_or_resend_institute_admin_invite] Failed to dispatch invite email to %s: %s", body.email, mail_exc, exc_info=True)
        email_sent = False

    await record_platform_audit(actor, "INSTITUTE_ADMIN_INVITED", "institute_admin_invitations", str(res.get("invitation_id")), target_institute_id=institute_id, request=request, metadata={"email_dispatched": email_sent})
    return {"success": True, "data": {**res, "activation_token": raw_token, "email_dispatched": email_sent}}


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
        from app.services.db_pool import exec_sql as _exec_sql
        from app.services.domain_service import (
            auto_sync_and_verify_saved_domain,
            invalidate_domain_cache,
            normalize_hostname,
            sync_nginx_portal_map,
        )
        invalidate_domain_cache()
        if body.custom_domain is not None:
            clean_dom = normalize_hostname(body.custom_domain)
            if not clean_dom:
                await _exec_sql(
                    "UPDATE public.institutes SET custom_domain = NULL, updated_at = NOW() WHERE id = %s::uuid; "
                    "UPDATE public.master_partners SET primary_domain = '', updated_at = NOW() WHERE id = %s::uuid; "
                    "UPDATE public.institute_domains SET is_active = FALSE, is_primary = FALSE, updated_at = NOW() WHERE institute_id = %s::uuid; "
                    "UPDATE public.partner_domains SET is_active = FALSE, is_primary = FALSE WHERE partner_id = %s::uuid;",
                    (institute_id, institute_id, institute_id, institute_id),
                    fetch=False,
                )
            else:
                await _exec_sql(
                    "UPDATE public.institute_domains SET is_active = FALSE, is_primary = FALSE, updated_at = NOW() WHERE institute_id = %s::uuid AND LOWER(TRIM(domain)) <> LOWER(%s); "
                    "UPDATE public.partner_domains SET is_active = FALSE, is_primary = FALSE WHERE partner_id = %s::uuid AND LOWER(TRIM(domain)) <> LOWER(%s);",
                    (institute_id, clean_dom, institute_id, clean_dom),
                    fetch=False,
                )
                domain_probe = await auto_sync_and_verify_saved_domain(
                    institute_id,
                    clean_dom,
                    request=request,
                    portal_type="partner",
                    actor_id=actor["id"],
                )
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
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update", "platform.institutes.update")),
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
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "BILLING_MANAGER"),
            permission_keys=("platform.subscriptions.manage", "platform.institutes.read"),
            title=f"Partner Trial Extended (+{body.extra_days}d)",
            message=f"Trial period extended by {body.extra_days} days" + (f": {body.reason}" if body.reason else "."),
            notif_type="partner_trial_extended",
            category="Partners",
            priority="normal",
            reference_id=institute_id,
            reference_type="institute",
            action_url=f"/platform/institutes/{institute_id}",
            institute_id=institute_id,
            exclude_user_id=str(actor["id"]),
            metadata={"extra_days": body.extra_days, "reason": body.reason},
        )
    except Exception:
        pass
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

    try:
        from app.services.db_pool import exec_sql as _exec_sql
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        new_status = str(res.get("new_status") or body.action).strip().lower()
        is_archived = bool(res.get("archived")) or new_status in ("archived", "terminated")
        if is_archived:
            invalidate_domain_cache()
            await sync_nginx_portal_map()
            await _push_partner_lifecycle_to_edge(institute_id, deleted=True, status="archived")
        elif new_status in ("suspended", "inactive", "expired"):
            await _exec_sql(
                "UPDATE public.institute_domains SET is_active = FALSE, updated_at = NOW() WHERE institute_id = %s::uuid; "
                "UPDATE public.partner_domains SET is_active = FALSE WHERE partner_id = %s::uuid;",
                (institute_id, institute_id),
                fetch=False,
            )
            invalidate_domain_cache()
            await sync_nginx_portal_map()
            await _push_partner_lifecycle_to_edge(institute_id, deleted=False, status=new_status)
        else:
            await _exec_sql(
                "UPDATE public.institute_domains SET is_active = TRUE, updated_at = NOW() WHERE institute_id = %s::uuid AND is_primary = TRUE; "
                "UPDATE public.partner_domains SET is_active = TRUE WHERE partner_id = %s::uuid AND is_primary = TRUE;",
                (institute_id, institute_id),
                fetch=False,
            )
            invalidate_domain_cache()
            await sync_nginx_portal_map()
            await _push_partner_lifecycle_to_edge(
                institute_id,
                deleted=False,
                status=new_status,
                custom_domain=str(res.get("restored_domain") or ""),
            )
    except Exception:
        pass

    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        new_st = str(res.get("new_status") or body.action).strip().upper()
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.suspend", "platform.institutes.update", "platform.institutes.read"),
            title=f"Partner Status Updated: {new_st}",
            message=f"Partner organization status changed via '{body.action}'" + (f" ({body.reason})" if body.reason else "."),
            notif_type="partner_status_updated",
            category="Partners",
            priority="high" if new_st in ("SUSPENDED", "ARCHIVED", "TERMINATED") else "normal",
            reference_id=institute_id,
            reference_type="partner",
            action_url=f"/platform/institutes/{institute_id}",
            institute_id=institute_id,
            exclude_user_id=str(actor.get("id") or "") or None,
            metadata={"action": body.action, "new_status": new_st},
        )
    except Exception:
        pass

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
    try:
        from app.services.db_pool import exec_sql as _exec_sql
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        for r in results:
            if not r.get("success"):
                continue
            sid = str(r["institute_id"])
            st = str(r.get("new_status") or body.action).strip().lower()
            is_arch = bool(r.get("archived")) or st in ("archived", "terminated")
            if is_arch:
                continue
            is_dis = st in ("suspended", "inactive", "expired")
            await _exec_sql(
                "UPDATE public.institute_domains SET is_active = %s, updated_at = NOW() WHERE institute_id = %s::uuid AND (%s OR is_primary = TRUE); "
                "UPDATE public.partner_domains SET is_active = %s WHERE partner_id = %s::uuid AND (%s OR is_primary = TRUE);",
                (not is_dis, sid, is_dis, not is_dis, sid, is_dis),
                fetch=False,
            )
        invalidate_domain_cache()
        await sync_nginx_portal_map()
        for r in results:
            if not r.get("success"):
                continue
            sid = str(r["institute_id"])
            st = str(r.get("new_status") or body.action).strip().lower()
            is_arch = bool(r.get("archived")) or st in ("archived", "terminated")
            await _push_partner_lifecycle_to_edge(
                sid,
                deleted=is_arch,
                status="archived" if is_arch else st,
                custom_domain=str(r.get("restored_domain") or ""),
            )
    except Exception:
        pass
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
    actor: dict = Depends(require_platform_permission("platform.institutes.delete")),
):
    institute_ids = [str(s) for s in (payload.get("institute_ids") or payload.get("partner_ids") or []) if s]
    if not institute_ids:
        raise HTTPException(status_code=400, detail="Select at least one partner")
    results = []
    for sid in institute_ids:
        enforce_platform_institute_scope(actor, sid)
        res = await call_sp("fn_platform_soft_delete_institute", "%s::UUID, %s::UUID", (sid, actor["id"])) or {}
        results.append({"institute_id": sid, **res})
    try:
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
        for r in results:
            if r.get("success") and r.get("institute_id"):
                await _push_partner_lifecycle_to_edge(str(r["institute_id"]), deleted=True, status="archived")
    except Exception:
        pass
    await record_platform_audit(
        actor,
        "PARTNER_BULK_DELETED",
        "institutes",
        None,
        reason=str(payload.get("reason") or "Bulk partner archiving"),
        request=request,
        metadata={"institute_ids": institute_ids},
    )
    return {"success": True, "data": {"results": results, "deleted_count": sum(1 for r in results if r.get("success"))}}


@router.post("/partners/bulk-restore")
@router.post("/institutes/bulk-restore")
async def bulk_restore_partners(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.suspend")),
):
    institute_ids = [str(s) for s in (payload.get("institute_ids") or payload.get("partner_ids") or []) if s]
    if not institute_ids:
        raise HTTPException(status_code=400, detail="Select at least one archived partner")
    results = []
    for sid in institute_ids:
        enforce_platform_institute_scope(actor, sid)
        res = await call_sp("fn_platform_restore_institute", "%s::UUID, %s::UUID", (sid, actor["id"])) or {}
        results.append({"institute_id": sid, **res})
    try:
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
        for r in results:
            if r.get("success"):
                await _push_partner_lifecycle_to_edge(
                    str(r["institute_id"]),
                    deleted=False,
                    status=r.get("status") or "active",
                    custom_domain=r.get("restored_domain") or "",
                )
    except Exception:
        pass
    await record_platform_audit(
        actor,
        "PARTNER_BULK_RESTORED",
        "institutes",
        None,
        reason=str(payload.get("reason") or "Bulk partner recovery from archive"),
        request=request,
        metadata={"institute_ids": institute_ids},
    )
    return {"success": True, "data": {"results": results, "restored_count": sum(1 for r in results if r.get("success"))}}


@router.post("/partners/bulk-plan")
@router.post("/institutes/bulk-plan")
async def bulk_assign_partner_plan(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.crud.update")),
):
    institute_ids = [str(s) for s in (payload.get("institute_ids") or payload.get("partner_ids") or []) if s]
    plan_code = str(payload.get("plan_code") or "").strip()
    billing_cycle = str(payload.get("billing_cycle") or "yearly").strip()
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
    actor: dict = Depends(require_platform_permission("platform.institutes.delete")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp("fn_platform_soft_delete_institute", "%s::UUID, %s::UUID", (institute_id, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to archive partner")
    try:
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
        await _push_partner_lifecycle_to_edge(institute_id, deleted=True, status="archived")
    except Exception:
        pass
    await record_platform_audit(actor, "PARTNER_ARCHIVED", "institutes", institute_id, target_institute_id=institute_id, request=request)
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.suspend", "platform.institutes.delete"),
            title="Partner Organization Archived",
            message=f"Partner {institute_id[:8]} was archived (soft-deleted) and its active domains deactivated.",
            notif_type="partner_status_updated",
            category="Partners",
            priority="high",
            reference_id=institute_id,
            reference_type="partner",
            action_url=f"/platform/institutes/{institute_id}",
            institute_id=institute_id,
            exclude_user_id=str(actor["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": res}


@router.post("/partners/{institute_id}/restore")
@router.post("/institutes/{institute_id}/restore")
async def restore_archived_partner(
    institute_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.institutes.suspend")),
):
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp("fn_platform_restore_institute", "%s::UUID, %s::UUID", (institute_id, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to restore partner")

    if res.get("restored_domain"):
        try:
            from app.services.domain_service import validate_domain_available_globally
            g_chk = await validate_domain_available_globally(res["restored_domain"], exclude_org_id=institute_id, raise_http=False)
            if not g_chk.get("available", True):
                from app.services.db_pool import exec_sql as _exec_sql
                await _exec_sql(
                    "DELETE FROM public.institute_domains WHERE institute_id = %s::uuid; "
                    "DELETE FROM public.partner_domains WHERE partner_id = %s::uuid; "
                    "UPDATE public.institutes SET custom_domain = NULL WHERE id = %s::uuid; "
                    "UPDATE public.master_partners SET primary_domain = '' WHERE id = %s::uuid;",
                    (institute_id, institute_id, institute_id, institute_id),
                    fetch=False,
                )
                res["restored_domain"] = None
                res["domain_conflict_skipped"] = True
                res["domain_conflict_reason"] = g_chk.get("error")
        except Exception:
            pass

    try:
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
        await _push_partner_lifecycle_to_edge(
            institute_id,
            deleted=False,
            status=res.get("status") or "active",
            custom_domain=res.get("restored_domain") or "",
        )
    except Exception:
        pass
    await record_platform_audit(actor, "PARTNER_RESTORED", "institutes", institute_id, target_institute_id=institute_id, request=request, metadata=res)
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.suspend", "platform.institutes.update"),
            title="Archived Partner Restored",
            message=f"Partner {institute_id[:8]} was restored to '{res.get('status') or 'active'}'.",
            notif_type="partner_status_updated",
            category="Partners",
            priority="normal",
            reference_id=institute_id,
            reference_type="partner",
            action_url=f"/platform/institutes/{institute_id}",
            institute_id=institute_id,
            exclude_user_id=str(actor["id"]),
        )
    except Exception:
        pass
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
