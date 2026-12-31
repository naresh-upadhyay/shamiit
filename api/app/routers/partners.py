"""
SHAMIIT Master Control Plane — Partners Registry, Billing, Domains, Entitlements, Telemetry & Support Sessions.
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
import re
import secrets
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

logger = logging.getLogger(__name__)

import httpx
from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from app.config import settings
from app.core.security import get_current_user, record_audit_log, require_permission
from app.services.db_pool import call_sp, exec_one, exec_sql

router = APIRouter(prefix="/api/master", tags=["Master Partner Control Plane"])

_DOMAIN_RE = re.compile(
    r"^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$"
)


class PartnerCreateRequest(BaseModel):
    company_name: str
    legal_name: Optional[str] = None
    owner_name: str
    owner_email: str
    owner_phone: Optional[str] = ""
    website: Optional[str] = ""
    primary_domain: Optional[str] = ""
    api_endpoint_url: Optional[str] = ""
    plan_code: str = "growth_partner"
    billing_cycle: str = "yearly"
    max_institutes_quota: Optional[int] = None
    max_students_quota: Optional[int] = None
    revenue_share_pct: Optional[float] = None
    region: str = "IN-NORTH"
    country: str = "India"
    gst_number: Optional[str] = ""
    send_invite: bool = True


class PartnerUpdateRequest(BaseModel):
    company_name: Optional[str] = None
    legal_name: Optional[str] = None
    owner_name: Optional[str] = None
    owner_email: Optional[str] = None
    owner_phone: Optional[str] = None
    website: Optional[str] = None
    primary_domain: Optional[str] = None
    api_endpoint_url: Optional[str] = None
    plan_code: Optional[str] = None
    max_institutes_quota: Optional[int] = None
    max_students_quota: Optional[int] = None
    revenue_share_pct: Optional[float] = None
    monthly_base_fee: Optional[float] = None
    region: Optional[str] = None
    gst_number: Optional[str] = None


class PartnerStatusRequest(BaseModel):
    action: str  # activate | suspend | reactivate
    reason: Optional[str] = None


class PartnerDomainCreateRequest(BaseModel):
    partner_id: str
    domain: str
    is_primary: bool = True
    enforce_https: bool = True


class PartnerTelemetryIngestRequest(BaseModel):
    institutes_count: int = 0
    students_count: int = 0
    active_users: int = 0
    cpu_pct: float = 0.0
    memory_pct: float = 0.0
    api_p95_ms: float = 0.0
    uptime_pct: float = 99.9
    reported_version: str = "1.0.0"


class EntitlementUpdateRequest(BaseModel):
    entitlements: List[Dict[str, Any]]


class SupportSessionCreateRequest(BaseModel):
    partner_id: str
    reason: str
    duration_minutes: int = 30
    permissions: List[str] = ["partner.read", "institutes.telemetry"]


class InvoiceCreateRequest(BaseModel):
    partner_id: str
    amount: float
    tax_rate_pct: float = 18.0
    notes: Optional[str] = None


def _normalize_domain(raw: str) -> str:
    d = (raw or "").strip().lower()
    d = re.sub(r"^https?://", "", d)
    d = d.split("/")[0].split(":")[0].strip(".")
    return d


@router.get("/dashboard")
async def get_master_dashboard(user: dict = Depends(require_permission("master.dashboard.read"))):
    stats = await exec_one(
        """
        SELECT
            COUNT(*) FILTER (WHERE deleted_at IS NULL) AS total_partners,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status = 'active') AS active_partners,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status = 'trial') AS trial_partners,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status = 'suspended') AS suspended_partners,
            COALESCE(SUM(institutes_count_reported) FILTER (WHERE deleted_at IS NULL), 0) AS total_institutes_managed,
            COALESCE(SUM(students_count_reported) FILTER (WHERE deleted_at IS NULL), 0) AS total_students_managed,
            COALESCE(SUM(monthly_base_fee) FILTER (WHERE deleted_at IS NULL AND status IN ('active','trial')), 0) AS mrr_inr,
            COALESCE(ROUND(AVG(health_score) FILTER (WHERE deleted_at IS NULL), 1), 100.0) AS avg_health_score
        FROM public.master_partners;
        """
    )
    billing_stats = await exec_one(
        """
        SELECT
            COUNT(*) FILTER (WHERE status = 'paid') AS paid_invoices,
            COUNT(*) FILTER (WHERE status IN ('issued','overdue')) AS pending_invoices,
            COALESCE(SUM(total_amount) FILTER (WHERE status = 'paid'), 0) AS collected_revenue,
            COALESCE(SUM(total_amount) FILTER (WHERE status IN ('issued','overdue')), 0) AS outstanding_revenue
        FROM public.partner_invoices;
        """
    )
    recent_partners = await exec_sql(
        """
        SELECT id::text, partner_code, company_name, owner_name, owner_email, primary_domain,
               status, plan_code, institutes_count_reported, max_institutes_quota, monthly_base_fee, health_score, created_at
        FROM public.master_partners
        WHERE deleted_at IS NULL
        ORDER BY created_at DESC
        LIMIT 8;
        """
    )
    recent_audit = await exec_sql(
        """
        SELECT id::text, actor_email, action, resource_type, resource_id, severity, created_at
        FROM public.master_audit_logs
        ORDER BY created_at DESC
        LIMIT 8;
        """
    )
    plan_breakdown = await exec_sql(
        """
        SELECT plan_code, COUNT(*) AS partners_count,
               COALESCE(SUM(monthly_base_fee), 0) AS mrr_inr,
               COALESCE(SUM(institutes_count_reported), 0) AS institutes_count
        FROM public.master_partners
        WHERE deleted_at IS NULL
        GROUP BY plan_code
        ORDER BY mrr_inr DESC;
        """
    )
    monthly_series = await exec_sql(
        """
        WITH months AS (
            SELECT generate_series(
                date_trunc('month', NOW()) - INTERVAL '5 months',
                date_trunc('month', NOW()),
                INTERVAL '1 month'
            ) AS m
        )
        SELECT to_char(months.m, 'Mon YY') AS month,
               (SELECT COUNT(*) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= months.m + INTERVAL '1 month') AS partners,
               (SELECT COALESCE(SUM(p.institutes_count_reported), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= months.m + INTERVAL '1 month') AS institutes,
               (SELECT COALESCE(SUM(i.total_amount), 0) FROM public.partner_invoices i WHERE date_trunc('month', i.created_at) = months.m) AS invoiced,
               (SELECT COALESCE(SUM(i.total_amount), 0) FROM public.partner_invoices i WHERE i.status = 'paid' AND date_trunc('month', COALESCE(i.paid_at, i.created_at)) = months.m) AS collected
        FROM months
        ORDER BY months.m ASC;
        """
    )
    return {
        "success": True,
        "data": {
            "kpis": {**(stats or {}), **(billing_stats or {})},
            "recent_partners": recent_partners,
            "recent_audit": recent_audit,
            "plan_breakdown": plan_breakdown,
            "growth_chart": monthly_series,
            "revenue_chart": monthly_series,
        },
    }


@router.get("/partners")
async def list_partners(
    search: Optional[str] = None,
    status: Optional[str] = None,
    plan_code: Optional[str] = None,
    include_archived: bool = Query(False),
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    page: int = Query(1, ge=1),
    page_size: int = Query(25, ge=1, le=200),
    user: dict = Depends(require_permission("master.partners.read")),
):
    allowed_sort = {"created_at", "company_name", "partner_code", "monthly_base_fee", "institutes_count_reported", "health_score", "status"}
    col = sort_by if sort_by in allowed_sort else "created_at"
    direction = "ASC" if sort_dir.upper() == "ASC" else "DESC"

    req_st = (status or "").strip().lower()
    only_archived = req_st == "archived"
    incl_archived = bool(include_archived) or req_st in ("all_incl_archived", "all_with_archived")

    clauses: List[str] = []
    params: List[Any] = []
    if only_archived:
        clauses.append("(mp.deleted_at IS NOT NULL OR LOWER(COALESCE(mp.status, '')) = 'archived')")
    elif not incl_archived:
        clauses.append("mp.deleted_at IS NULL AND LOWER(COALESCE(mp.status, '')) <> 'archived'")
        if req_st and req_st != "all":
            clauses.append("LOWER(mp.status) = %s")
            params.append(req_st)

    if plan_code and plan_code.lower() != "all":
        clauses.append("mp.plan_code = %s")
        params.append(plan_code)
    if search:
        like = f"%{search.strip()}%"
        clauses.append("(mp.company_name ILIKE %s OR mp.partner_code ILIKE %s OR mp.owner_email ILIKE %s OR mp.primary_domain ILIKE %s)")
        params.extend([like, like, like, like])

    where = " AND ".join(clauses) if clauses else "TRUE"
    offset = (page - 1) * page_size
    total_row = await exec_one(f"SELECT COUNT(*) AS cnt FROM public.master_partners mp WHERE {where};", tuple(params))
    archived_row = await exec_one("SELECT COUNT(*) AS cnt FROM public.master_partners mp WHERE mp.deleted_at IS NOT NULL OR LOWER(COALESCE(mp.status, '')) = 'archived';")
    rows = await exec_sql(
        f"""
        SELECT mp.id::text, mp.partner_code, mp.company_name, mp.legal_name, mp.owner_name, mp.owner_email, mp.owner_phone,
               mp.website, mp.primary_domain, mp.api_endpoint_url,
               CASE WHEN mp.deleted_at IS NOT NULL THEN 'archived' ELSE mp.status END AS status,
               (mp.deleted_at IS NOT NULL OR LOWER(COALESCE(mp.status, '')) = 'archived') AS is_archived,
               mp.deleted_at, mp.plan_code, mp.billing_cycle,
               mp.max_institutes_quota, mp.max_students_quota, mp.revenue_share_pct, mp.monthly_base_fee,
               mp.region, mp.country,
               GREATEST(
                   COALESCE(mp.institutes_count_reported, 0),
                   (SELECT COUNT(*) FROM public.institutes ci LEFT JOIN public.central_organizations co ON co.id = ci.id
                    WHERE ci.deleted_at IS NULL AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
                      AND COALESCE(ci.partner_id, co.root_partner_id, CASE WHEN co.parent_org_id <> '00000000-0000-0000-0000-000000000001'::uuid THEN co.parent_org_id END) = mp.id)
               ) AS institutes_count_reported,
               (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = mp.id AND (mp.deleted_at IS NOT NULL OR LOWER(COALESCE(m.status, 'active')) = 'active')) AS tagged_people_count,
               mp.students_count_reported, mp.health_score, mp.last_heartbeat_at, mp.created_at
        FROM public.master_partners mp
        WHERE {where}
        ORDER BY mp.{col} {direction}
        LIMIT %s OFFSET %s;
        """,
        (*params, page_size, offset),
    )
    return {
        "success": True,
        "data": {
            "items": rows,
            "total": int((total_row or {}).get("cnt") or 0),
            "archived_count": int((archived_row or {}).get("cnt") or 0),
            "page": page,
            "page_size": page_size,
        },
    }


@router.post("/partners/{partner_id}/restore")
async def restore_partner_via_master(
    partner_id: str,
    request: Request,
    user: dict = Depends(require_permission("master.partners.write")),
):
    res = await call_sp("fn_platform_restore_institute", "%s::UUID, %s::UUID", (partner_id, user["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to restore partner")
    await record_audit_log(user, "PARTNER_RESTORED", "master_partners", partner_id, request=request, metadata=res)
    return {"success": True, "data": res}


@router.get("/partners/export")
async def export_partners_csv(user: dict = Depends(require_permission("master.partners.read"))):
    rows = await exec_sql(
        """
        SELECT partner_code, company_name, owner_name, owner_email, primary_domain, status,
               plan_code, max_institutes_quota, institutes_count_reported, revenue_share_pct, monthly_base_fee, region
        FROM public.master_partners
        WHERE deleted_at IS NULL
        ORDER BY partner_code ASC;
        """
    )
    buf = io.StringIO()
    writer = SafeCsvWriter(buf)
    writer.writerow(["Code", "Company", "Owner", "Email", "Domain", "Status", "Plan", "InstituteQuota", "InstitutesReported", "RevSharePct", "MonthlyFee", "Region"])
    for r in rows:
        writer.writerow([
            r["partner_code"], r["company_name"], r["owner_name"], r["owner_email"],
            r["primary_domain"], r["status"], r["plan_code"], r["max_institutes_quota"],
            r["institutes_count_reported"], r["revenue_share_pct"], r["monthly_base_fee"], r["region"],
        ])
    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=shamiit_partners.csv"},
    )


@router.post("/partners")
async def create_partner(
    body: PartnerCreateRequest,
    request: Request,
    user: dict = Depends(require_permission("master.partners.write")),
):
    owner_email = body.owner_email.strip().lower()
    if not owner_email or "@" not in owner_email or "." not in owner_email.split("@", 1)[-1]:
        raise HTTPException(status_code=400, detail="A valid owner_email is required")

    domain_clean = _normalize_domain(body.primary_domain or "")
    if domain_clean:
        from app.services.domain_service import validate_domain_available_globally
        await validate_domain_available_globally(domain_clean, raise_http=True)
        dom_dup = await exec_one(
            """
            SELECT pd.id
            FROM public.partner_domains pd
            JOIN public.master_partners mp ON mp.id = pd.partner_id
            WHERE LOWER(pd.domain) = %s
              AND mp.deleted_at IS NULL
              AND LOWER(COALESCE(mp.status, 'active')) <> 'archived';
            """,
            (domain_clean,),
        )
        if dom_dup:
            raise HTTPException(status_code=409, detail=f"Domain '{domain_clean}' is already bound to another active partner")
        await exec_sql(
            """
            DELETE FROM public.partner_domains pd
            WHERE LOWER(pd.domain) = %s
              AND (
                pd.is_active = FALSE
                OR NOT EXISTS (
                  SELECT 1 FROM public.master_partners mp
                  WHERE mp.id = pd.partner_id
                    AND mp.deleted_at IS NULL
                    AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
                )
              );
            """,
            (domain_clean,),
            fetch=False,
        )

    plan = await call_sp("fn_partner_get_plan_defaults", "%s", (body.plan_code,))
    if not isinstance(plan, dict):
        plan = {}
    max_institutes = body.max_institutes_quota if body.max_institutes_quota is not None else int(plan.get("max_institutes") or 25)
    max_students = body.max_students_quota if body.max_students_quota is not None else int(plan.get("max_students") or 5000)
    rev_share = body.revenue_share_pct if body.revenue_share_pct is not None else float(plan.get("default_revenue_share_pct") or 15.0)
    monthly_fee = float(plan.get("current_price_inr") or 49990.0)

    raw_api_key = f"shmp_{secrets.token_hex(20)}"
    key_hash = hashlib.sha256(raw_api_key.encode()).hexdigest()
    key_prefix = raw_api_key[:14]
    code = f"PRT-{secrets.token_hex(2).upper()}"
    init_status = "pending_activation" if body.send_invite else ("trial" if body.billing_cycle == "trial" else "active")

    partner = await exec_one(
        """
        INSERT INTO public.master_partners (
            partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
            website, primary_domain, api_endpoint_url, status, plan_code, billing_cycle,
            max_institutes_quota, max_students_quota, revenue_share_pct, monthly_base_fee,
            region, country, gst_number, api_key_prefix, api_key_hash, created_by
        ) VALUES (
            %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
            %s, %s, %s, %s, %s, %s, %s, %s, %s, %s::uuid
        )
        RETURNING id::text, partner_code, company_name, owner_name, owner_email, primary_domain, status, plan_code, created_at;
        """,
        (
            code,
            body.company_name.strip(),
            (body.legal_name or body.company_name).strip(),
            body.owner_name.strip(),
            owner_email,
            (body.owner_phone or "").strip(),
            (body.website or "").strip(),
            domain_clean,
            (body.api_endpoint_url or "").strip(),
            init_status,
            body.plan_code,
            body.billing_cycle,
            max_institutes,
            max_students,
            rev_share,
            monthly_fee,
            body.region,
            body.country,
            (body.gst_number or "").strip(),
            key_prefix,
            key_hash,
            user["id"],
        ),
    )

    if domain_clean:
        await exec_sql(
            """
            INSERT INTO public.partner_domains (partner_id, domain, is_primary, verification_token)
            VALUES (%s::uuid, %s, TRUE, %s)
            ON CONFLICT (domain) DO NOTHING;
            """,
            (partner["id"], domain_clean, f"shamiit-master-verify={secrets.token_hex(8)}"),
            fetch=False,
        )

    from app.services.domain_service import ensure_partner_portal_domain
    domain_clean = await ensure_partner_portal_domain(
        partner_id=str(partner["id"]),
        company_name=body.company_name.strip(),
        partner_code=code,
        explicit_domain=domain_clean,
    )

    invite_token = None
    email_sent = False
    if body.send_invite:
        invite_token = secrets.token_urlsafe(24)
        await exec_sql(
            """
            INSERT INTO public.partner_invitations (partner_id, email, full_name, phone, token_hash, expires_at)
            VALUES (%s::uuid, %s, %s, %s, %s, NOW() + INTERVAL '7 days');
            """,
            (
                partner["id"],
                owner_email,
                body.owner_name.strip(),
                (body.owner_phone or "").strip(),
                hashlib.sha256(invite_token.encode()).hexdigest(),
            ),
            fetch=False,
        )
        try:
            from app.middleware.auth import get_central_login_url
            from app.services.email_service import get_email_service
            activate_url = get_central_login_url(f"/activate-partner?token={invite_token}")
            portal_url = f"https://{domain_clean}/login"
            email_sent = bool(
                await asyncio.to_thread(
                    get_email_service().send_email,
                    to_email=owner_email,
                    subject=f"Welcome to SHAMIIT Partner Portal — {body.company_name}",
                    html_content=(
                        f"<p>Hello {body.owner_name.strip()},</p>"
                        f"<p>Your partner organization <strong>{body.company_name}</strong> has been created on SHAMIIT Cloud.</p>"
                        f"<p style='margin:16px 0;'><a href='{activate_url}' style='display:inline-block;padding:10px 18px;background:#059669;color:#FFFFFF;text-decoration:none;border-radius:6px;font-weight:600;'>Activate Partner Portal &amp; Set Password</a></p>"
                        f"<p><strong>Activation Link (Set Password &amp; Confirm Domain):</strong> <a href='{activate_url}'>{activate_url}</a></p>"
                        f"<p><strong>Dedicated Partner Portal URL:</strong> <a href='{portal_url}'>{portal_url}</a></p>"
                        f"<p><strong>Activation Token:</strong> <code>{invite_token}</code> (expires in 7 days)</p>"
                        f"<p><strong>Next Steps &amp; Custom Domain Setup:</strong> Open <strong>Custom Domains</strong> after signing in to verify your DNS <code>CNAME</code>/<code>A</code> record and activate TLS automatically.</p>"
                    ),
                )
            )
            if not email_sent:
                logger.error("[create_partner] EmailService returned False for %s (partner=%s)", owner_email, partner["id"])
        except Exception as mail_exc:
            logger.error("[create_partner] Failed to dispatch partner activation email to %s: %s", owner_email, mail_exc, exc_info=True)
            email_sent = False

    try:
        from app.services.central_identity_service import (
            ensure_central_domain,
            ensure_central_identity_membership,
            ensure_central_org,
        )
        await ensure_central_org(
            org_id=str(partner["id"]),
            name=body.company_name.strip(),
            code=code,
            org_type="PARTNER",
            app_code="edushamiit_partners",
            parent_org_id=settings.SHAMIIT_HQ_INSTITUTE_ID,
            root_partner_id=str(partner["id"]),
            status=init_status,
            primary_domain=domain_clean or "",
            owner_email=owner_email,
            owner_name=body.owner_name.strip(),
        )
        if domain_clean:
            await ensure_central_domain(
                org_id=str(partner["id"]),
                domain=domain_clean,
                portal_type="partner",
                app_code="edushamiit_partners",
                is_primary=True,
                is_active=True,
            )
        if owner_email and "@" in owner_email:
            await ensure_central_identity_membership(
                email=owner_email,
                org_id=str(partner["id"]),
                role_code="platform_owner",
                portal_scope="partner",
                app_code="edushamiit_partners",
                full_name=body.owner_name.strip(),
                phone=(body.owner_phone or "").strip(),
                source_stack="master",
                is_primary=True,
            )
    except Exception as exc:
        logger.debug("[create_partner] central org sync warning: %s", exc)

    try:
        from app.services.central_identity_service import reconcile_identity_for_email, sync_central_org_from_source
        await sync_central_org_from_source(str(partner["id"]))
        if partner.get("owner_email"):
            await reconcile_identity_for_email(str(partner["owner_email"]))
    except Exception:
        pass
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="partner_created",
        resource_type="partner",
        resource_id=partner["id"],
        metadata={"company_name": body.company_name, "plan": body.plan_code, "email_dispatched": email_sent},
    )
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.read", "platform.institutes.create"),
            title=f"Partner Created: {body.company_name}",
            message=f"{body.company_name} ({partner.get('partner_code')}) created on {body.plan_code} plan by {user.get('full_name') or user.get('email')}.",
            notif_type="partner_onboarded",
            category="Partners",
            priority="normal",
            reference_id=str(partner["id"]),
            reference_type="partner",
            action_url=f"/platform/institutes/{partner['id']}",
            institute_id=str(partner["id"]),
            exclude_user_id=str(user["id"]),
            metadata={"plan_code": body.plan_code, "email_dispatched": email_sent},
        )
    except Exception:
        pass
    return {
        "success": True,
        "data": {
            **partner,
            "api_key_once": raw_api_key,
            "invite_token_once": invite_token,
            "email_dispatched": email_sent,
        },
    }


@router.get("/partners/{partner_id}")
async def get_partner_detail(
    partner_id: str,
    user: dict = Depends(require_permission("master.partners.read")),
):
    partner = await exec_one(
        """
        SELECT id::text, partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
               website, primary_domain, api_endpoint_url, status, suspension_reason, plan_code,
               billing_cycle, max_institutes_quota, max_students_quota, revenue_share_pct, monthly_base_fee,
               region, country, gst_number, branding_json, api_key_prefix,
               institutes_count_reported, students_count_reported, active_users_reported,
               health_score, last_heartbeat_at, created_at, updated_at
        FROM public.master_partners
        WHERE id = %s::uuid AND deleted_at IS NULL;
        """,
        (partner_id,),
    )
    if not partner:
        raise HTTPException(status_code=404, detail="Partner not found")

    domains = await exec_sql(
        "SELECT id::text, domain, is_primary, is_active, enforce_https, dns_status, tls_status, verification_token, verified_at, created_at FROM public.partner_domains WHERE partner_id = %s::uuid ORDER BY is_primary DESC, created_at DESC;",
        (partner_id,),
    )
    invoices = await exec_sql(
        "SELECT id::text, invoice_number, amount, tax_amount, total_amount, status, due_date, paid_at, created_at FROM public.partner_invoices WHERE partner_id = %s::uuid ORDER BY created_at DESC LIMIT 20;",
        (partner_id,),
    )
    entitlements = await exec_sql(
        "SELECT module_key, enabled, max_seats, updated_at FROM public.partner_module_entitlements WHERE partner_id = %s::uuid ORDER BY module_key;",
        (partner_id,),
    )
    tickets = await exec_sql(
        "SELECT id::text, ticket_number, subject, priority, status, created_at FROM public.support_tickets WHERE partner_id = %s::uuid ORDER BY created_at DESC LIMIT 15;",
        (partner_id,),
    )
    agreements = await exec_sql(
        "SELECT id::text, document_type, version, status, signed_by_name, signed_at FROM public.partner_agreements WHERE partner_id = %s::uuid ORDER BY signed_at DESC;",
        (partner_id,),
    )
    telemetry = await exec_sql(
        "SELECT institutes_count, students_count, active_users, cpu_pct, memory_pct, api_p95_ms, uptime_pct, reported_version, created_at FROM public.partner_telemetry_logs WHERE partner_id = %s::uuid ORDER BY created_at DESC LIMIT 15;",
        (partner_id,),
    )
    return {
        "success": True,
        "data": {
            "partner": partner,
            "domains": domains,
            "invoices": invoices,
            "entitlements": entitlements,
            "tickets": tickets,
            "agreements": agreements,
            "telemetry": telemetry,
        },
    }


@router.put("/partners/{partner_id}")
async def update_partner(
    partner_id: str,
    body: PartnerUpdateRequest,
    user: dict = Depends(require_permission("master.partners.write")),
):
    if body.primary_domain is not None and _normalize_domain(body.primary_domain):
        from app.services.domain_service import validate_domain_available_globally
        await validate_domain_available_globally(body.primary_domain, exclude_org_id=partner_id, raise_http=True)
    updated = await exec_one(
        """
        UPDATE public.master_partners
        SET company_name = COALESCE(%s, company_name),
            legal_name = COALESCE(%s, legal_name),
            owner_name = COALESCE(%s, owner_name),
            owner_email = COALESCE(NULLIF(LOWER(TRIM(%s)), ''), owner_email),
            owner_phone = COALESCE(%s, owner_phone),
            website = COALESCE(%s, website),
            primary_domain = COALESCE(%s, primary_domain),
            api_endpoint_url = COALESCE(%s, api_endpoint_url),
            plan_code = COALESCE(%s, plan_code),
            max_institutes_quota = COALESCE(%s, max_institutes_quota),
            max_students_quota = COALESCE(%s, max_students_quota),
            revenue_share_pct = COALESCE(%s, revenue_share_pct),
            monthly_base_fee = COALESCE(%s, monthly_base_fee),
            region = COALESCE(%s, region),
            gst_number = COALESCE(%s, gst_number),
            updated_at = NOW()
        WHERE id = %s::uuid AND deleted_at IS NULL
        RETURNING id::text, partner_code, company_name, owner_email, status, max_institutes_quota, monthly_base_fee;
        """,
        (
            body.company_name,
            body.legal_name,
            body.owner_name,
            body.owner_email,
            body.owner_phone,
            body.website,
            _normalize_domain(body.primary_domain) if body.primary_domain is not None else None,
            body.api_endpoint_url,
            body.plan_code,
            body.max_institutes_quota,
            body.max_students_quota,
            body.revenue_share_pct,
            body.monthly_base_fee,
            body.region,
            body.gst_number,
            partner_id,
        ),
    )
    if not updated:
        raise HTTPException(status_code=404, detail="Partner not found")
    if body.primary_domain is not None:
        dom = _normalize_domain(body.primary_domain)
        if not dom:
            await exec_sql(
                "UPDATE public.partner_domains SET is_active = FALSE, is_primary = FALSE WHERE partner_id = %s::uuid; "
                "UPDATE public.institute_domains SET is_active = FALSE, is_primary = FALSE, updated_at = NOW() WHERE institute_id = %s::uuid;",
                (partner_id, partner_id),
                fetch=False,
            )
        else:
            await exec_sql(
                "UPDATE public.partner_domains SET is_active = FALSE, is_primary = FALSE WHERE partner_id = %s::uuid AND LOWER(TRIM(domain)) <> LOWER(%s); "
                "INSERT INTO public.partner_domains (partner_id, domain, is_primary, is_active, enforce_https, verification_token) VALUES (%s::uuid, %s, TRUE, TRUE, TRUE, %s) "
                "ON CONFLICT (domain) DO UPDATE SET partner_id = EXCLUDED.partner_id, is_primary = TRUE, is_active = TRUE; "
                "UPDATE public.institute_domains SET is_active = FALSE, is_primary = FALSE, updated_at = NOW() WHERE institute_id = %s::uuid AND LOWER(TRIM(domain)) <> LOWER(%s); "
                "INSERT INTO public.institute_domains (institute_id, domain, portal_type, is_primary, is_active, enforce_https) SELECT id, %s, 'partner', TRUE, TRUE, TRUE FROM public.institutes WHERE id = %s::uuid "
                "ON CONFLICT (LOWER(TRIM(domain))) DO UPDATE SET institute_id = EXCLUDED.institute_id, is_primary = TRUE, is_active = TRUE;",
                (partner_id, dom, partner_id, dom, f"shamiit-master-verify={secrets.token_hex(8)}", partner_id, dom, dom, partner_id),
                fetch=False,
            )
        try:
            from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
            invalidate_domain_cache()
            await sync_nginx_portal_map()
        except Exception:
            pass
    try:
        from app.services.central_identity_service import reconcile_identity_for_email, sync_central_org_from_source
        await sync_central_org_from_source(partner_id)
        if updated.get("owner_email"):
            await reconcile_identity_for_email(str(updated["owner_email"]))
    except Exception:
        pass
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="partner_updated",
        resource_type="partner",
        resource_id=partner_id,
    )
    return {"success": True, "data": updated}


@router.delete("/partners/{partner_id}")
async def delete_partner(
    partner_id: str,
    user: dict = Depends(require_permission("master.partners.write")),
):
    from app.services.db_pool import call_sp
    res = await call_sp("fn_platform_soft_delete_institute", "%s::UUID, %s::UUID", (partner_id, user["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Partner not found")

    try:
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
        from app.platform.institutes import _push_partner_lifecycle_to_edge
        await _push_partner_lifecycle_to_edge(partner_id, deleted=True, status="archived")
    except Exception:
        pass

    try:
        from app.services.central_identity_service import reconcile_identity_for_email, sync_central_org_from_source
        await sync_central_org_from_source(partner_id)
        if isinstance(res, dict) and res.get("owner_email"):
            await reconcile_identity_for_email(str(res["owner_email"]))
    except Exception:
        pass
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="partner_archived",
        resource_type="partner",
        resource_id=partner_id,
    )
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.suspend", "platform.institutes.delete"),
            title="Partner Archived",
            message=f"Partner {partner_id[:8]} was archived by {user.get('full_name') or user.get('email')}.",
            notif_type="partner_status_updated",
            category="Partners",
            priority="high",
            reference_id=partner_id,
            reference_type="partner",
            action_url=f"/platform/institutes/{partner_id}",
            institute_id=partner_id,
            exclude_user_id=str(user["id"]),
        )
    except Exception:
        pass
    return {"success": True, "message": "Partner archived", "data": res}


@router.post("/partners/{partner_id}/restore")
async def restore_partner(
    partner_id: str,
    user: dict = Depends(require_permission("master.partners.write")),
):
    from app.services.db_pool import call_sp
    res = await call_sp("fn_platform_restore_institute", "%s::UUID, %s::UUID", (partner_id, user["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Partner not found or cannot be restored")
    try:
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
        from app.platform.institutes import _push_partner_lifecycle_to_edge
        await _push_partner_lifecycle_to_edge(
            partner_id,
            deleted=False,
            status=res.get("status") or "active",
            custom_domain=res.get("restored_domain") or "",
        )
    except Exception:
        pass
    try:
        from app.services.central_identity_service import reconcile_identity_for_email, sync_central_org_from_source
        await sync_central_org_from_source(partner_id)
        if isinstance(res, dict) and res.get("owner_email"):
            await reconcile_identity_for_email(str(res["owner_email"]))
    except Exception:
        pass
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="partner_restored",
        resource_type="partner",
        resource_id=partner_id,
    )
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.suspend", "platform.institutes.update"),
            title="Partner Restored",
            message=f"Archived partner {partner_id[:8]} was restored to '{res.get('status') or 'active'}'.",
            notif_type="partner_status_updated",
            category="Partners",
            priority="normal",
            reference_id=partner_id,
            reference_type="partner",
            action_url=f"/platform/institutes/{partner_id}",
            institute_id=partner_id,
            exclude_user_id=str(user["id"]),
        )
    except Exception:
        pass
    return {"success": True, "message": "Partner restored", "data": res}


@router.post("/partners/{partner_id}/status")
async def transition_partner_status(
    partner_id: str,
    body: PartnerStatusRequest,
    user: dict = Depends(require_permission("master.partners.write")),
):
    from app.services.db_pool import call_sp
    act = body.action.strip().lower()
    res = await call_sp(
        "fn_platform_update_institute_status",
        "%s::UUID, %s, %s, %s::UUID",
        (partner_id, act, body.reason, user["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        err = (res or {}).get("error") or "Status update failed"
        raise HTTPException(status_code=404 if "not found" in err.lower() else 400, detail=err)

    new_status = str(res.get("new_status") or act).strip().lower()
    is_archived = bool(res.get("archived")) or new_status in ("archived", "terminated")
    try:
        if not is_archived:
            is_dis = new_status in ("suspended", "inactive", "expired")
            await exec_sql(
                "UPDATE public.partner_domains SET is_active = %s WHERE partner_id = %s::uuid AND (%s OR is_primary = TRUE); "
                "UPDATE public.institute_domains SET is_active = %s, updated_at = NOW() WHERE institute_id = %s::uuid AND (%s OR is_primary = TRUE);",
                (not is_dis, partner_id, is_dis, not is_dis, partner_id, is_dis),
                fetch=False,
            )
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
        from app.platform.institutes import _push_partner_lifecycle_to_edge
        await _push_partner_lifecycle_to_edge(
            partner_id,
            deleted=is_archived,
            status="archived" if is_archived else new_status,
            custom_domain=str(res.get("restored_domain") or ""),
        )
    except Exception:
        pass
    try:
        from app.services.central_identity_service import reconcile_identity_for_email, sync_central_org_from_source
        await sync_central_org_from_source(partner_id)
        if isinstance(res, dict) and res.get("owner_email"):
            await reconcile_identity_for_email(str(res["owner_email"]))
    except Exception:
        pass
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action=f"partner_{new_status}",
        resource_type="partner",
        resource_id=partner_id,
        severity="warning" if new_status in ("suspended", "inactive", "archived") else "info",
        metadata={"reason": body.reason, **res},
    )
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.suspend", "platform.institutes.update"),
            title=f"Partner Status Updated: {new_status.upper()}",
            message=f"Partner {partner_id[:8]} transitioned via '{act}'" + (f" ({body.reason})" if body.reason else "."),
            notif_type="partner_status_updated",
            category="Partners",
            priority="high" if new_status in ("suspended", "archived", "expired") else "normal",
            reference_id=partner_id,
            reference_type="partner",
            action_url=f"/platform/institutes/{partner_id}",
            institute_id=partner_id,
            exclude_user_id=str(user["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": {**res, "status": new_status}}


@router.post("/partners/{partner_id}/rotate-key")
async def rotate_partner_api_key(
    partner_id: str,
    user: dict = Depends(require_permission("master.partners.write")),
):
    raw_key = f"shmp_{secrets.token_hex(20)}"
    key_hash = hashlib.sha256(raw_key.encode()).hexdigest()
    res = await exec_one(
        """
        UPDATE public.master_partners
        SET api_key_prefix = %s, api_key_hash = %s, updated_at = NOW()
        WHERE id = %s::uuid AND deleted_at IS NULL
        RETURNING id::text, partner_code, api_key_prefix;
        """,
        (raw_key[:14], key_hash, partner_id),
    )
    if not res:
        raise HTTPException(status_code=404, detail="Partner not found")
    try:
        from app.services.central_identity_service import reconcile_identity_for_email, sync_central_org_from_source
        await sync_central_org_from_source(partner_id)
        if isinstance(res, dict) and res.get("owner_email"):
            await reconcile_identity_for_email(str(res["owner_email"]))
    except Exception:
        pass
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="partner_api_key_rotated",
        resource_type="partner",
        resource_id=partner_id,
        severity="warning",
    )
    return {"success": True, "data": {**res, "api_key_once": raw_key}}


@router.post("/partners/{partner_id}/entitlements")
async def update_partner_entitlements(
    partner_id: str,
    body: EntitlementUpdateRequest,
    user: dict = Depends(require_permission("master.partners.write")),
):
    for item in body.entitlements:
        mkey = str(item.get("module_key") or "").strip()
        if not mkey:
            continue
        await exec_sql(
            """
            INSERT INTO public.partner_module_entitlements (partner_id, module_key, enabled, max_seats, updated_at)
            VALUES (%s::uuid, %s, %s, %s, NOW())
            ON CONFLICT (partner_id, module_key) DO UPDATE SET
                enabled = EXCLUDED.enabled,
                max_seats = EXCLUDED.max_seats,
                updated_at = NOW();
            """,
            (partner_id, mkey, bool(item.get("enabled", True)), item.get("max_seats")),
            fetch=False,
        )
    return {"success": True, "message": "Partner entitlements saved"}


@router.post("/partners/telemetry")
async def ingest_partner_telemetry(
    body: PartnerTelemetryIngestRequest,
    x_partner_key: Optional[str] = Header(None, alias="X-Partner-Key"),
):
    if not x_partner_key:
        raise HTTPException(status_code=401, detail="X-Partner-Key header required")
    key_hash = hashlib.sha256(x_partner_key.strip().encode()).hexdigest()
    partner = await exec_one(
        "SELECT id::text, status, max_institutes_quota, max_students_quota FROM public.master_partners WHERE api_key_hash = %s AND deleted_at IS NULL;",
        (key_hash,),
    )
    if not partner:
        raise HTTPException(status_code=401, detail="Invalid partner API key")
    if partner["status"] == "suspended":
        raise HTTPException(status_code=403, detail="Partner is suspended; telemetry intake rejected")

    await exec_sql(
        """
        INSERT INTO public.partner_telemetry_logs
            (partner_id, institutes_count, students_count, active_users, cpu_pct, memory_pct, api_p95_ms, uptime_pct, reported_version)
        VALUES (%s::uuid, %s, %s, %s, %s, %s, %s, %s, %s);
        """,
        (
            partner["id"],
            body.institutes_count,
            body.students_count,
            body.active_users,
            body.cpu_pct,
            body.memory_pct,
            body.api_p95_ms,
            body.uptime_pct,
            body.reported_version,
        ),
        fetch=False,
    )
    health = max(40, min(100, int(100 - max(0, body.cpu_pct - 75) - max(0, body.memory_pct - 80))))
    await exec_sql(
        """
        UPDATE public.master_partners
        SET institutes_count_reported = %s,
            students_count_reported = %s,
            active_users_reported = %s,
            health_score = %s,
            last_heartbeat_at = NOW(),
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (body.institutes_count, body.students_count, body.active_users, health, partner["id"]),
        fetch=False,
    )
    return {
        "success": True,
        "data": {
            "partner_id": partner["id"],
            "quota_institutes_remaining": max(0, partner["max_institutes_quota"] - body.institutes_count),
            "quota_students_remaining": max(0, partner["max_students_quota"] - body.students_count),
            "health_score": health,
        },
    }


@router.get("/domains")
async def list_partner_domains(
    partner_id: Optional[str] = None,
    user: dict = Depends(require_permission("platform.domains.read", "platform.domains.crud.read")),
):
    where = "WHERE d.partner_id = %s::uuid" if partner_id else ""
    params = (partner_id,) if partner_id else ()
    domains = await exec_sql(
        f"""
        SELECT d.id::text, d.partner_id::text, p.company_name AS partner_name, p.partner_code,
               d.domain, d.portal_role, d.is_primary, d.is_active, d.enforce_https,
               d.dns_status, d.tls_status, d.verification_token, d.verified_at, d.created_at
        FROM public.partner_domains d
        JOIN public.master_partners p ON p.id = d.partner_id
        {where}
        ORDER BY d.created_at DESC;
        """,
        params,
    )
    partners = await exec_sql(
        "SELECT id::text, company_name, partner_code, status FROM public.master_partners WHERE deleted_at IS NULL ORDER BY company_name;"
    )
    return {"success": True, "data": {"domains": domains, "partners": partners}}


@router.post("/domains")
async def bind_partner_domain(
    body: PartnerDomainCreateRequest,
    request: Request,
    user: dict = Depends(require_permission("platform.domains.crud.create")),
):
    import socket as _sock
    dom = _normalize_domain(body.domain)
    if not dom or not _DOMAIN_RE.match(dom):
        raise HTTPException(status_code=400, detail="Valid hostname required (e.g. partners.acme.com)")
    if dom in ("shamiit.com", "www.shamiit.com", "master.shamiit.com", "localhost"):
        raise HTTPException(status_code=400, detail="Reserved SHAMIIT Master domain cannot be bound to a partner")
    dup = await exec_one("SELECT id FROM public.partner_domains WHERE LOWER(domain) = %s;", (dom,))
    if dup:
        raise HTTPException(status_code=409, detail="Domain is already bound")

    edge_host = (os.getenv("PUBLIC_EDGE_HOST") or "shamiit.com").split(":")[0].strip()
    edge_ip = (os.getenv("PUBLIC_EDGE_IP") or "").strip()
    if not edge_ip:
        try:
            edge_ip = _sock.gethostbyname(edge_host)
        except Exception:
            edge_ip = "0.0.0.0"

    vtoken = f"shamiit-master-verify={secrets.token_hex(8)}"
    is_apex = dom.count(".") == 1
    instructions = {
        "is_apex": is_apex,
        "records": [
            {"type": "A" if is_apex else "CNAME", "name": "@" if is_apex else dom.split(".")[0], "value": edge_ip if is_apex else edge_host, "ttl": "300"},
            {"type": "TXT", "name": f"_shamiit-verify.{dom}", "value": vtoken, "ttl": "300"},
        ],
    }
    row = await exec_one(
        """
        INSERT INTO public.partner_domains (partner_id, domain, is_primary, enforce_https, verification_token, dns_instructions)
        VALUES (%s::uuid, %s, %s, %s, %s, %s::jsonb)
        RETURNING id::text, partner_id::text, domain, dns_status, tls_status, verification_token, dns_instructions;
        """,
        (body.partner_id, dom, body.is_primary, body.enforce_https, vtoken, json.dumps(instructions)),
    )
    try:
        await exec_sql(
            """
            INSERT INTO public.institute_domains (institute_id, domain, portal_type, is_primary, is_active, enforce_https, verification_token)
            SELECT id, %s, 'partner', %s, TRUE, %s, %s FROM public.institutes WHERE id = %s::uuid
            ON CONFLICT DO NOTHING;
            """,
            (dom, body.is_primary, body.enforce_https, vtoken, body.partner_id),
            fetch=False,
        )
        from app.services.domain_service import sync_nginx_portal_map
        await sync_nginx_portal_map()
    except Exception:
        pass
    return {"success": True, "data": row}


@router.post("/domains/{domain_id}/provision-ssl")
async def provision_partner_domain_ssl(
    domain_id: str,
    user: dict = Depends(require_permission("platform.domains.crud.update")),
):
    row = await exec_one("SELECT id::text, domain FROM public.partner_domains WHERE id = %s::uuid;", (domain_id,))
    if not row:
        raise HTTPException(status_code=404, detail="Domain record not found")
    from app.services.domain_service import provision_ssl_via_edge_agent_sync, sync_nginx_portal_map
    await sync_nginx_portal_map()
    ssl_res = await asyncio.to_thread(provision_ssl_via_edge_agent_sync, row["domain"])
    next_tls = "active" if ssl_res.get("success") else "pending"
    await exec_sql(
        "UPDATE public.partner_domains SET tls_status = %s, dns_status = CASE WHEN %s = 'active' THEN 'verified' ELSE dns_status END WHERE id = %s::uuid;",
        (next_tls, next_tls, domain_id),
        fetch=False,
    )
    return {"success": bool(ssl_res.get("success")), "domain": row["domain"], "data": ssl_res}


@router.delete("/domains/{domain_id}")
async def delete_partner_domain(
    domain_id: str,
    user: dict = Depends(require_permission("master.domains.manage")),
):
    old = await exec_one("SELECT partner_id::text AS partner_id, domain FROM public.partner_domains WHERE id = %s::uuid;", (domain_id,))
    if not old:
        old = await exec_one("SELECT institute_id::text AS partner_id, domain FROM public.institute_domains WHERE id = %s::uuid;", (domain_id,))
    await exec_sql("DELETE FROM public.partner_domains WHERE id = %s::uuid;", (domain_id,), fetch=False)
    await exec_sql("DELETE FROM public.institute_domains WHERE id = %s::uuid;", (domain_id,), fetch=False)
    if old and old.get("domain"):
        await exec_sql("DELETE FROM public.institute_domains WHERE LOWER(TRIM(domain)) = LOWER(%s);", (old["domain"],), fetch=False)
        await exec_sql("DELETE FROM public.partner_domains WHERE LOWER(TRIM(domain)) = LOWER(%s);", (old["domain"],), fetch=False)
    if old and old.get("partner_id"):
        pid = old["partner_id"]
        rem = await exec_one("SELECT domain FROM public.partner_domains WHERE partner_id = %s::uuid AND is_active = TRUE ORDER BY is_primary DESC LIMIT 1;", (pid,))
        nxt = rem["domain"] if rem else None
        await exec_sql(
            "UPDATE public.master_partners SET primary_domain = COALESCE(%s, ''), updated_at = NOW() WHERE id = %s::uuid; "
            "UPDATE public.institutes SET custom_domain = %s, updated_at = NOW() WHERE id = %s::uuid;",
            (nxt, pid, nxt, pid),
            fetch=False,
        )
    try:
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
    except Exception:
        pass
    return {"success": True}


@router.get("/billing")
async def get_partner_billing(user: dict = Depends(require_permission("master.billing.read"))):
    data = await call_sp("fn_partner_list_billing_summary") or {}
    return {"success": True, "data": data}


@router.post("/billing/invoices")
async def issue_partner_invoice(
    body: InvoiceCreateRequest,
    user: dict = Depends(require_permission("master.billing.write")),
):
    if body.amount <= 0:
        raise HTTPException(status_code=400, detail="Invoice amount must be positive")
    tax = round(body.amount * (body.tax_rate_pct / 100.0), 2)
    total = round(body.amount + tax, 2)
    inv_no = f"SHM-INV-{datetime.now(timezone.utc).strftime('%Y%m%d')}-{secrets.token_hex(2).upper()}"
    row = await exec_one(
        """
        INSERT INTO public.partner_invoices (invoice_number, partner_id, amount, tax_amount, total_amount, status, line_items)
        VALUES (%s, %s::uuid, %s, %s, %s, 'issued', %s::jsonb)
        RETURNING id::text, invoice_number, amount, tax_amount, total_amount, status, due_date;
        """,
        (inv_no, body.partner_id, body.amount, tax, total, json.dumps([{"title": body.notes or "Partner Platform License", "amount": body.amount}])),
    )
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="billing_and_revenue",
            role_codes=("BILLING_MANAGER", "PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN"),
            permission_keys=("platform.billing.manage", "platform.subscriptions.manage"),
            title=f"Partner Invoice Issued: {inv_no}",
            message=f"Invoice {inv_no} for INR {total:.2f} issued to partner {body.partner_id[:8]}.",
            notif_type="partner_invoice",
            category="Billing & Finance",
            priority="normal",
            reference_id=(row or {}).get("id"),
            reference_type="partner_invoice",
            action_url=f"/platform/subscriptions?invoice_id={(row or {}).get('id') or ''}",
            institute_id=body.partner_id,
            exclude_user_id=str(user["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": row}


@router.post("/billing/invoices/{invoice_id}/mark-paid")
async def mark_invoice_paid(
    invoice_id: str,
    user: dict = Depends(require_permission("master.billing.write")),
):
    row = await exec_one(
        """
        UPDATE public.partner_invoices
        SET status = 'paid', paid_at = NOW(), payment_reference = COALESCE(payment_reference, %s)
        WHERE id = %s::uuid
        RETURNING id::text, invoice_number, status, paid_at, partner_id::text AS partner_id, total_amount;
        """,
        (f"TXN-{secrets.token_hex(4).upper()}", invoice_id),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Invoice not found")
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="billing_and_revenue",
            role_codes=("BILLING_MANAGER", "PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN"),
            permission_keys=("platform.billing.manage", "platform.subscriptions.manage"),
            title=f"Invoice Paid: {row.get('invoice_number')}",
            message=f"Payment recorded for {row.get('invoice_number')} (INR {row.get('total_amount') or 0}).",
            notif_type="invoice_paid",
            category="Billing & Finance",
            priority="normal",
            reference_id=invoice_id,
            reference_type="partner_invoice",
            action_url=f"/platform/subscriptions?invoice_id={invoice_id}",
            institute_id=row.get("partner_id"),
            exclude_user_id=str(user["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": row}


@router.get("/support-sessions")
async def list_support_sessions(user: dict = Depends(require_permission("master.partners.read"))):
    rows = await exec_sql(
        """
        SELECT s.id::text, s.session_code, s.partner_id::text, p.company_name AS partner_name,
               u.full_name AS actor_name, s.reason, s.status, s.expires_at, s.created_at
        FROM public.partner_support_sessions s
        JOIN public.master_partners p ON p.id = s.partner_id
        JOIN public.master_users u ON u.id = s.actor_id
        ORDER BY s.created_at DESC
        LIMIT 50;
        """
    )
    return {"success": True, "data": rows}


@router.post("/support-sessions")
async def create_support_session(
    body: SupportSessionCreateRequest,
    user: dict = Depends(require_permission("master.partners.write")),
):
    code = f"MSUP-{secrets.token_hex(3).upper()}"
    row = await exec_one(
        """
        INSERT INTO public.partner_support_sessions (session_code, partner_id, actor_id, reason, permissions, expires_at)
        VALUES (%s, %s::uuid, %s::uuid, %s, %s::jsonb, NOW() + (%s || ' minutes')::interval)
        RETURNING id::text, session_code, partner_id::text, status, expires_at;
        """,
        (code, body.partner_id, user["id"], body.reason.strip(), json.dumps(body.permissions), max(5, min(180, body.duration_minutes))),
    )
    try:
        from app.services.central_identity_service import sync_central_org_from_source
        await sync_central_org_from_source(str(body.partner_id))
    except Exception:
        pass
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="support_session_started",
        resource_type="partner_support_session",
        resource_id=row["id"],
        metadata={"partner_id": body.partner_id, "reason": body.reason},
    )
    return {"success": True, "data": row}


@router.post("/support-sessions/{session_id}/end")
async def end_support_session(
    session_id: str,
    user: dict = Depends(require_permission("master.partners.write")),
):
    await exec_sql(
        "UPDATE public.partner_support_sessions SET status = 'ended', ended_at = NOW() WHERE id = %s::uuid;",
        (session_id,),
        fetch=False,
    )
    return {"success": True}


@router.get("/analytics")
async def get_master_analytics(
    days: int = Query(90, ge=7, le=365),
    user: dict = Depends(require_permission("master.dashboard.read")),
):
    kpis = await exec_one(
        """
        SELECT
            COUNT(*) FILTER (WHERE deleted_at IS NULL) AS total_partners,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status = 'active') AS active_partners,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status = 'trial') AS trial_partners,
            COALESCE(SUM(monthly_base_fee) FILTER (WHERE deleted_at IS NULL AND status IN ('active','trial')), 0) AS mrr_inr,
            COALESCE(ROUND(AVG(monthly_base_fee) FILTER (WHERE deleted_at IS NULL AND status = 'active'), 2), 0) AS arpu_inr,
            COALESCE(SUM(institutes_count_reported) FILTER (WHERE deleted_at IS NULL), 0) AS total_institutes,
            COALESCE(SUM(students_count_reported) FILTER (WHERE deleted_at IS NULL), 0) AS total_students,
            COALESCE(ROUND(AVG(health_score) FILTER (WHERE deleted_at IS NULL), 1), 100.0) AS avg_health_score
        FROM public.master_partners;
        """
    )
    monthly = await exec_sql(
        """
        WITH months AS (
            SELECT generate_series(
                date_trunc('month', NOW()) - INTERVAL '5 months',
                date_trunc('month', NOW()),
                INTERVAL '1 month'
            ) AS m
        )
        SELECT to_char(months.m, 'Mon YY') AS month,
               (SELECT COALESCE(SUM(p.monthly_base_fee), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.status IN ('active','trial') AND p.created_at <= months.m + INTERVAL '1 month') AS mrr_run_rate,
               (SELECT COALESCE(SUM(i.total_amount), 0) FROM public.partner_invoices i WHERE i.status = 'paid' AND date_trunc('month', COALESCE(i.paid_at, i.created_at)) = months.m) AS collected_cash,
               (SELECT COUNT(*) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= months.m + INTERVAL '1 month') AS partners,
               (SELECT COALESCE(SUM(p.institutes_count_reported), 0) FROM public.master_partners p WHERE p.deleted_at IS NULL AND p.created_at <= months.m + INTERVAL '1 month') AS institutes
        FROM months
        ORDER BY months.m ASC;
        """
    )
    plan_mix = await exec_sql(
        """
        SELECT plan_code, COUNT(*) AS partners,
               COALESCE(SUM(monthly_base_fee), 0) AS mrr_inr,
               COALESCE(SUM(institutes_count_reported), 0) AS institutes
        FROM public.master_partners
        WHERE deleted_at IS NULL
        GROUP BY plan_code ORDER BY mrr_inr DESC;
        """
    )
    regional = await exec_sql(
        """
        SELECT region, COUNT(*) AS partners,
               COALESCE(SUM(institutes_count_reported), 0) AS institutes,
               COALESCE(SUM(students_count_reported), 0) AS students,
               COALESCE(SUM(monthly_base_fee), 0) AS mrr_inr
        FROM public.master_partners
        WHERE deleted_at IS NULL
        GROUP BY region ORDER BY institutes DESC;
        """
    )
    entitlements = await exec_sql(
        """
        SELECT module_key,
               COUNT(*) FILTER (WHERE enabled = TRUE) AS enabled_partners,
               COUNT(*) AS total_rows
        FROM public.partner_module_entitlements
        GROUP BY module_key ORDER BY enabled_partners DESC;
        """
    )
    top_partners = await exec_sql(
        """
        SELECT id::text, partner_code, company_name, plan_code, status, region,
               institutes_count_reported, max_institutes_quota, students_count_reported,
               monthly_base_fee, revenue_share_pct, health_score
        FROM public.master_partners
        WHERE deleted_at IS NULL
        ORDER BY institutes_count_reported DESC, monthly_base_fee DESC
        LIMIT 20;
        """
    )
    return {
        "success": True,
        "data": {
            "window_days": days,
            "kpis": kpis or {},
            "monthly_series": monthly,
            "plan_mix": plan_mix,
            "regional_distribution": regional,
            "entitlement_adoption": entitlements,
            "top_partners": top_partners,
        },
    }


@router.get("/compliance")
async def get_master_compliance(user: dict = Depends(require_permission("platform.compliance.read", "platform.compliance.crud.read", "master.partners.read"))):
    agreements = await exec_sql(
        """
        SELECT a.id::text, a.partner_id::text, p.company_name AS partner_name, p.partner_code,
               a.document_type, a.version, a.status, a.signed_by_name, a.signed_at
        FROM public.partner_agreements a
        JOIN public.master_partners p ON p.id = a.partner_id
        ORDER BY a.signed_at DESC;
        """
    )
    partners_status = await exec_sql(
        """
        SELECT p.id::text, p.partner_code, p.company_name, p.country, p.region, p.gst_number, p.status,
               COUNT(a.id) AS signed_agreements
        FROM public.master_partners p
        LEFT JOIN public.partner_agreements a ON a.partner_id = p.id
        WHERE p.deleted_at IS NULL
        GROUP BY p.id
        ORDER BY p.company_name;
        """
    )
    policies_db = await exec_sql(
        """
        SELECT policy_code AS code, data_category AS title,
               CASE WHEN is_active THEN 'enforced' ELSE 'inactive' END AS status,
               retention_days
        FROM public.data_retention_policies
        ORDER BY retention_days DESC;
        """
    )
    return {
        "success": True,
        "data": {
            "agreements": agreements,
            "partner_compliance": partners_status,
            "policies": policies_db,
        },
    }


@router.get("/backups")
async def get_master_backups(user: dict = Depends(require_permission("platform.data.read", "platform.data.crud.read", "platform.data.tab.backups.view", "master.infra.read"))):
    db_info = await exec_one(
        "SELECT pg_size_pretty(pg_database_size(current_database())) AS db_size, pg_database_size(current_database()) AS db_bytes;"
    )
    table_stats = await exec_sql(
        """
        SELECT relname AS table_name,
               n_live_tup AS row_count,
               pg_size_pretty(pg_total_relation_size(relid)) AS table_size
        FROM pg_stat_user_tables
        WHERE schemaname = 'public'
        ORDER BY n_live_tup DESC, relname ASC
        LIMIT 20;
        """
    )
    return {
        "success": True,
        "data": {
            "database": db_info or {},
            "tables": table_stats,
            "storage_backend": "Supabase PostgreSQL 15 + Supabase Storage API",
        },
    }
