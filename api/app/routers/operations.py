"""
Operations, Governance, Infra Telemetry, Support Tickets, Lookups, Vault, Roles & Public Website APIs.
"""
from __future__ import annotations

import json
import os
import secrets
from typing import Any, Dict, List, Optional

import psutil
import redis
from fastapi import APIRouter, Depends, HTTPException, Query, Request
from pydantic import BaseModel

from app.cache.public_response_cache import (
    get_cached_public_json_response,
    invalidate_public_cache_prefix,
)
from app.config import settings
from app.core.security import get_current_user, record_audit_log, require_permission
from app.services.db_pool import call_sp, exec_one, exec_sql
from app.services.supabase_service import ensure_gotrue_user, probe_supabase_health

router = APIRouter(prefix="/api", tags=["Operations & Governance"])


class TicketCreateRequest(BaseModel):
    subject: str
    description: str = ""
    category: str = "Partner Operations"
    priority: str = "Medium"
    partner_id: Optional[str] = None


class TicketReplyRequest(BaseModel):
    content: str
    message_type: str = "reply"


class LookupValueRequest(BaseModel):
    lookup_key_id: str
    code: str
    label: str
    color_hex: str = "#10B981"
    sort_order: int = 10


class AnnouncementCreateRequest(BaseModel):
    title: str
    body: str
    category: str = "company_update"
    priority: str = "normal"


class VaultSecretRequest(BaseModel):
    secret_name: str
    secret_value: str
    secret_path: str = "master/prod"
    secret_type: str = "api_key"
    environment: str = "production"
    description: str = ""


class CompanyUserCreateRequest(BaseModel):
    email: str
    password: str
    full_name: str
    department: str = "Partner Success"
    designation: str = "Partner Manager"
    role_id: Optional[str] = None


class RoleUpdatePermsRequest(BaseModel):
    permission_keys: List[str]


class PublicContactRequest(BaseModel):
    full_name: str
    email: str
    phone: str = ""
    company_name: str = ""
    inquiry_type: str = "partnership"
    message: str


class PublicLiveChatRequest(BaseModel):
    conversation_id: Optional[str] = None
    session_token: Optional[str] = None
    visitor_name: str = "Website Visitor"
    visitor_email: str = ""
    visitor_phone: str = ""
    message: str = ""
    request_handover: bool = False


class ConfigUpdateRequest(BaseModel):
    system_title: Optional[str] = None
    company_name: Optional[str] = None
    support_email: Optional[str] = None
    primary_color: Optional[str] = None
    theme_mode: Optional[str] = None
    enforce_mfa: Optional[bool] = None
    maintenance_mode: Optional[bool] = None


# ---------------- Support Tickets ----------------
@router.get("/tickets")
async def list_tickets(status: Optional[str] = None, user: dict = Depends(require_permission("master.tickets.manage"))):
    where = ""
    params: list = []
    if status and status.lower() != "all":
        where = "WHERE t.status = %s"
        params.append(status)
    rows = await exec_sql(
        f"""
        SELECT t.id::text, t.ticket_number, t.subject, t.description, t.category, t.priority,
               t.status, t.partner_id::text, p.company_name AS partner_name,
               t.requested_by_name, t.requested_by_email, t.assigned_to_id::text,
               u.full_name AS assignee_name, t.created_at, t.updated_at
        FROM public.support_tickets t
        LEFT JOIN public.master_partners p ON p.id = t.partner_id
        LEFT JOIN public.master_users u ON u.id = t.assigned_to_id
        {where}
        ORDER BY t.updated_at DESC;
        """,
        tuple(params),
    )
    return {"success": True, "data": rows}


@router.post("/tickets")
async def create_ticket(body: TicketCreateRequest, user: dict = Depends(require_permission("master.tickets.manage"))):
    tno = f"TKT-M-{secrets.token_hex(3).upper()}"
    row = await exec_one(
        """
        INSERT INTO public.support_tickets (ticket_number, subject, description, category, priority, partner_id, requested_by_name, requested_by_email, assigned_to_id)
        VALUES (%s, %s, %s, %s, %s, %s::uuid, %s, %s, %s::uuid)
        RETURNING id::text, ticket_number, subject, status, priority, created_at;
        """,
        (tno, body.subject.strip(), body.description, body.category, body.priority, body.partner_id or None, user["full_name"], user["email"], user["id"]),
    )
    return {"success": True, "data": row}


@router.get("/tickets/{ticket_id}/messages")
async def get_ticket_messages(ticket_id: str, user: dict = Depends(require_permission("master.tickets.manage"))):
    rows = await exec_sql(
        "SELECT id::text, sender_name, message_type, content, created_at FROM public.ticket_messages WHERE ticket_id = %s::uuid ORDER BY created_at ASC;",
        (ticket_id,),
    )
    return {"success": True, "data": rows}


@router.post("/tickets/{ticket_id}/reply")
async def reply_ticket(ticket_id: str, body: TicketReplyRequest, user: dict = Depends(require_permission("master.tickets.manage"))):
    row = await exec_one(
        """
        INSERT INTO public.ticket_messages (ticket_id, sender_id, sender_name, message_type, content)
        VALUES (%s::uuid, %s::uuid, %s, %s, %s)
        RETURNING id::text, sender_name, message_type, content, created_at;
        """,
        (ticket_id, user["id"], user["full_name"], body.message_type, body.content.strip()),
    )
    await exec_sql("UPDATE public.support_tickets SET updated_at = NOW() WHERE id = %s::uuid;", (ticket_id,), fetch=False)
    return {"success": True, "data": row}


# Lookups managed cleanly by app.api.lookups (/api/lookups & /api/v1/lookups)


# ---------------- Announcements & Notifications ----------------
@router.get("/announcements")
async def list_announcements(user: dict = Depends(require_permission("platform.announcements.read", "platform.announcements.crud.read", "platform.notifications.read"))):
    rows = await exec_sql("SELECT id::text, title, body, category, priority, status, target_scope, published_at, created_at FROM public.platform_announcements ORDER BY created_at DESC;")
    return {"success": True, "data": rows}


@router.post("/announcements")
async def create_announcement(body: AnnouncementCreateRequest, user: dict = Depends(require_permission("platform.announcements.crud.create", "platform.notifications.manage"))):
    row = await exec_one(
        """
        INSERT INTO public.platform_announcements (title, body, category, priority, status, published_at, created_by)
        VALUES (%s, %s, %s, %s, 'published', NOW(), %s::uuid)
        RETURNING id::text, title, body, category, priority, status, created_at;
        """,
        (body.title.strip(), body.body.strip(), body.category, body.priority, user.get("auth_user_id") or user["id"]),
    )
    return {"success": True, "data": row}


@router.get("/notifications")
async def list_notifications(user: dict = Depends(get_current_user)):
    rows = await exec_sql(
        "SELECT id::text, title, body, type AS notification_type, priority AS severity, is_read, created_at FROM public.notifications WHERE user_id = %s::uuid OR user_id IS NULL ORDER BY created_at DESC LIMIT 40;",
        (user["id"],),
    )
    return {"success": True, "data": rows}


@router.post("/notifications/{notif_id}/read")
async def mark_notification_read(notif_id: str, user: dict = Depends(get_current_user)):
    res = await exec_one(
        "UPDATE public.notifications SET is_read = TRUE, updated_at = NOW() WHERE id = %s::uuid AND (user_id = %s::uuid OR user_id IS NULL) RETURNING id::text;",
        (notif_id, user["id"]),
    )
    if not res:
        raise HTTPException(status_code=404, detail="Notification not found")
    return {"success": True}


# ---------------- Roles, Users, Audit Logs ----------------
@router.get("/roles")
async def list_roles(user: dict = Depends(require_permission("platform.roles.read", "platform.roles.crud.read", "platform.roles.tab.roles.view"))):
    roles = await exec_sql("SELECT id::text, name, code, description, hierarchy_level, is_system, is_active FROM public.master_roles ORDER BY hierarchy_level DESC;")
    perms = await exec_sql("SELECT key, module, label, description FROM public.master_permissions ORDER BY module, key;")
    grants = await exec_sql("SELECT role_id::text, permission_key FROM public.master_role_permissions;")
    return {"success": True, "data": {"roles": roles, "permissions": perms, "grants": grants}}


@router.put("/roles/{role_id}/permissions")
async def set_role_permissions(role_id: str, body: RoleUpdatePermsRequest, user: dict = Depends(require_permission("platform.roles.crud.update"))):
    keys = [str(k).strip() for k in (body.permission_keys or []) if str(k).strip()]
    await exec_sql("DELETE FROM public.master_role_permissions WHERE role_id = %s::uuid;", (role_id,), fetch=False)
    if keys:
        await exec_sql(
            """
            INSERT INTO public.master_role_permissions (role_id, permission_key)
            SELECT %s::uuid, UNNEST(%s::text[])
            ON CONFLICT DO NOTHING;
            """,
            (role_id, keys),
            fetch=False,
        )
    return {"success": True}


@router.get("/users")
async def list_company_users(user: dict = Depends(require_permission("platform.users.read", "platform.users.crud.read"))):
    rows = await exec_sql(
        """
        SELECT u.id::text, u.employee_code, u.email, u.full_name, u.department, u.designation,
               u.status, u.is_company_owner, u.mfa_enabled, r.name AS role_name, u.last_login_at
        FROM public.master_users u
        LEFT JOIN public.master_roles r ON r.id = u.role_id
        WHERE u.deleted_at IS NULL
        ORDER BY u.is_company_owner DESC, u.full_name ASC;
        """
    )
    return {"success": True, "data": rows}


@router.post("/users")
async def create_company_user(
    body: CompanyUserCreateRequest,
    request: Request,
    user: dict = Depends(require_permission("master.roles.manage")),
):
    email = body.email.strip().lower()
    dup = await exec_one("SELECT id FROM public.master_users WHERE LOWER(email) = %s AND deleted_at IS NULL;", (email,))
    if dup:
        raise HTTPException(status_code=409, detail="Email already exists")
    row = await exec_one(
        """
        INSERT INTO public.master_users (employee_code, email, password_hash, full_name, department, designation, role_id)
        VALUES (%s, %s, crypt(%s, gen_salt('bf')), %s, %s, %s, %s::uuid)
        RETURNING id::text, employee_code, email, full_name, department, designation, status;
        """,
        (f"SHM-{secrets.randbelow(900) + 100}", email, body.password, body.full_name.strip(), body.department, body.designation, body.role_id or "10000000-0000-0000-0000-000000000002"),
    )
    await ensure_gotrue_user(email=email, password=body.password, full_name=body.full_name.strip())
    try:
        from app.services.db_pool import call_sp
        await call_sp("fn_master_sync_company_user_to_platform", "%s::UUID", (row["id"],))
    except Exception:
        pass
    welcome_sent = False
    try:
        from app.services.email_service import dispatch_master_welcome_email
        welcome_sent = await dispatch_master_welcome_email(
            scope="master",
            user_id=str(row["id"]),
            email=email,
            full_name=body.full_name.strip(),
            role_label=body.designation or body.department or "Company Staff",
            user_code=str(row.get("employee_code") or ""),
            request_host=request.headers.get("host"),
        )
    except Exception:
        welcome_sent = False
    await record_audit_log(actor_id=user["id"], actor_email=user["email"], action="company_user_created", resource_type="user", resource_id=row["id"])
    return {"success": True, "data": {**row, "welcome_email_sent": welcome_sent}}


@router.get("/audit-logs")
async def list_audit_logs(limit: int = Query(50, ge=1, le=200), user: dict = Depends(require_permission("platform.audit.read", "platform.audit.crud.read"))):
    rows = await exec_sql(
        "SELECT id::text, actor_email, action, resource_type, resource_id, severity, ip_address, metadata, created_at FROM public.master_audit_logs ORDER BY created_at DESC LIMIT %s;",
        (limit,),
    )
    return {"success": True, "data": rows}


# ---------------- Canonical Vault Secrets & Global Config ----------------
@router.get("/vault")
async def list_vault_secrets(user: dict = Depends(require_permission("platform.vault.read", "platform.vault.crud.read"))):
    rows = await exec_sql(
        """
        SELECT DISTINCT ON (secret_name)
               id::text, secret_name, secret_path, secret_type, environment, masked_preview, description, is_active, updated_at
        FROM (
            SELECT id, secret_name, COALESCE(secret_path, 'platform/prod') AS secret_path,
                   secret_type, environment,
                   COALESCE(masked_preview, '••••••••') AS masked_preview,
                   COALESCE(description, '') AS description,
                   (LOWER(COALESCE(status, 'active')) = 'active') AS is_active, updated_at, 1 AS prio
            FROM public.platform_vault_secrets
            UNION ALL
            SELECT id, secret_name, COALESCE(secret_path, 'master/prod') AS secret_path,
                   secret_type, environment, masked_preview, description, is_active, updated_at, 2 AS prio
            FROM public.encrypted_vault_secrets
        ) combined
        ORDER BY secret_name, prio ASC, updated_at DESC;
        """
    )
    return {"success": True, "data": rows}


@router.post("/vault")
async def upsert_vault_secret(body: VaultSecretRequest, user: dict = Depends(require_permission("platform.vault.crud.create", "platform.vault.crud.update"))):
    val = body.secret_value.strip()
    masked = f"{val[:4]}••••{val[-3:]}" if len(val) >= 8 else "••••••••"
    sname = body.secret_name.strip()
    stype = body.secret_type.lower().replace(" ", "_")
    if stype not in ("api_key", "database", "webhook", "oauth", "smtp", "encryption", "certificate", "other"):
        stype = "other"
    env = body.environment.lower()
    if env not in ("production", "staging", "development", "sandbox"):
        env = "production"
    enc_key = (settings.SUPABASE_JWT_SECRET or settings.JWT_SECRET or settings.APP_SECRET_KEY)[:64]

    row = await exec_one(
        """
        INSERT INTO public.encrypted_vault_secrets (
            secret_name, secret_path, secret_type, environment, encrypted_value, masked_preview, description, is_active, created_by
        )
        VALUES (%s, %s, %s, %s, pgp_sym_encrypt(%s, %s), %s, %s, TRUE,
                (SELECT id FROM public.master_users WHERE id = %s::uuid LIMIT 1))
        ON CONFLICT (secret_name) DO UPDATE SET
            encrypted_value = pgp_sym_encrypt(%s, %s),
            masked_preview = EXCLUDED.masked_preview,
            description = EXCLUDED.description,
            is_active = TRUE,
            updated_at = NOW()
        RETURNING id::text, secret_name, secret_path, secret_type, environment, masked_preview;
        """,
        (sname, body.secret_path, stype, env, val, enc_key, masked, body.description, user["id"], val, enc_key),
    )
    # Mirror into canonical platform_vault_secrets for unified runtime sync
    try:
        await exec_sql(
            """
            INSERT INTO public.platform_vault_secrets (
                secret_name, secret_path, secret_type, environment, status, description, encrypted_value, masked_preview, version, updated_by, updated_at
            )
            VALUES (%s, %s, %s, %s, 'active', %s, pgp_sym_encrypt(%s, %s), %s, 1,
                    (SELECT id FROM public.platform_users WHERE id = %s::uuid LIMIT 1), NOW())
            ON CONFLICT (secret_name) DO UPDATE SET
                encrypted_value = pgp_sym_encrypt(%s, %s),
                masked_preview = EXCLUDED.masked_preview,
                description = EXCLUDED.description,
                status = 'active',
                version = public.platform_vault_secrets.version + 1,
                updated_at = NOW();
            """,
            (sname, body.secret_path, stype, env, body.description, val, enc_key, masked, user["id"], val, enc_key),
            fetch=False,
        )
    except Exception:
        pass
    try:
        from app.services.supabase_client import sync_vault_secrets_to_environ
        await sync_vault_secrets_to_environ()
    except Exception:
        pass
    return {"success": True, "data": row}


@router.get("/config")
async def get_system_config(user: dict = Depends(require_permission("master.config.manage"))):
    cfg = await exec_one("SELECT * FROM public.system_config WHERE id = 'global';")
    return {"success": True, "data": cfg or {}}


@router.put("/config")
async def update_system_config(body: ConfigUpdateRequest, user: dict = Depends(require_permission("master.config.manage"))):
    cfg = await exec_one(
        """
        UPDATE public.system_config
        SET system_title = COALESCE(%s, system_title),
            company_name = COALESCE(%s, company_name),
            support_email = COALESCE(%s, support_email),
            primary_color = COALESCE(%s, primary_color),
            theme_mode = COALESCE(%s, theme_mode),
            enforce_mfa = COALESCE(%s, enforce_mfa),
            maintenance_mode = COALESCE(%s, maintenance_mode),
            updated_by = %s::uuid,
            updated_at = NOW()
        WHERE id = 'global'
        RETURNING *;
        """,
        (body.system_title, body.company_name, body.support_email, body.primary_color, body.theme_mode, body.enforce_mfa, body.maintenance_mode, user["id"]),
    )
    await invalidate_public_cache_prefix("pub_ops:")
    return {"success": True, "data": cfg}


# ---------------- Live Infra Monitor & API Gateway ----------------
@router.get("/infra/overview")
async def get_infra_overview(user: dict = Depends(require_permission("master.infra.read"))):
    import asyncio as _asyncio
    vm = psutil.virtual_memory()
    disk = psutil.disk_usage("/")
    cpu_pct = await _asyncio.to_thread(psutil.cpu_percent, 0.1)
    pg_stat = await exec_one(
        """
        SELECT COUNT(*) AS total_conns,
               COUNT(*) FILTER (WHERE state = 'active') AS active_conns,
               pg_size_pretty(pg_database_size(current_database())) AS db_size
        FROM pg_stat_activity WHERE datname = current_database();
        """
    )
    api_stat = await exec_one(
        """
        SELECT COUNT(*) AS reqs_24h,
               COALESCE(ROUND(AVG(response_time_ms)::numeric, 1), 0) AS avg_ms,
               COUNT(*) FILTER (WHERE status_code >= 500) AS err_5xx
        FROM public.api_request_logs WHERE created_at > NOW() - INTERVAL '24 hours';
        """
    )
    def _ping_redis() -> bool:
        cli = None
        try:
            cli = redis.Redis(host=settings.REDIS_HOST, port=settings.REDIS_PORT, password=settings.REDIS_PASSWORD, socket_timeout=1.5)
            return bool(cli.ping())
        except Exception:
            return False
        finally:
            if cli is not None:
                try:
                    cli.close()
                except Exception:
                    pass
    redis_ok = await _asyncio.to_thread(_ping_redis)
    supabase_health = await probe_supabase_health()
    storage_cnt = await exec_one("SELECT COUNT(*) AS cnt, COALESCE(SUM(size_bytes), 0) AS total_bytes FROM public.master_storage_files;")
    latency_series = await exec_sql(
        """
        SELECT to_char(date_trunc('hour', created_at), 'HH24:MI') AS bucket,
               COUNT(*) AS requests,
               COALESCE(ROUND(AVG(response_time_ms)::numeric, 1), 0) AS avg_ms,
               COUNT(*) FILTER (WHERE status_code >= 500) AS err_5xx
        FROM public.api_request_logs
        WHERE created_at > NOW() - INTERVAL '24 hours'
        GROUP BY date_trunc('hour', created_at)
        ORDER BY date_trunc('hour', created_at) ASC
        LIMIT 24;
        """
    )
    return {
        "success": True,
        "data": {
            "host": {"cpu_pct": cpu_pct, "memory_pct": vm.percent, "disk_pct": disk.percent},
            "postgres": pg_stat or {},
            "redis": {"healthy": redis_ok, "host": settings.REDIS_HOST},
            "api_metrics": api_stat or {},
            "latency_series": latency_series,
            "supabase": {
                **supabase_health,
                "stored_files": int((storage_cnt or {}).get("cnt") or 0),
                "stored_bytes": int((storage_cnt or {}).get("total_bytes") or 0),
            },
        },
    }


@router.get("/master/api-logs")
async def list_master_api_logs(
    limit: int = Query(80, ge=1, le=250),
    user: dict = Depends(require_permission("master.infra.read")),
):
    logs = await exec_sql(
        "SELECT id::text, method, path, status_code, response_time_ms, ip_address, created_at FROM public.api_request_logs ORDER BY created_at DESC LIMIT %s;",
        (limit,),
    )
    keys = await exec_sql(
        """
        SELECT id::text, partner_code, company_name, api_key_prefix, status, last_heartbeat_at
        FROM public.master_partners WHERE deleted_at IS NULL ORDER BY company_name;
        """
    )
    return {"success": True, "data": {"logs": logs, "partner_keys": keys}}


# ---------------- Public Website, Partnership Inquiry & AI Live Chat ----------------
@router.get("/public/overview")
async def get_public_overview(request: Request):
    async def _fetch():
        cfg = await exec_one("SELECT system_title, company_name, support_email, primary_color FROM public.system_config WHERE id = 'global';")
        sc = await exec_one("SELECT system_logo, favicon, contact_phone, contact_address FROM public.system_configurations WHERE institute_id IS NULL LIMIT 1;")
        ps = await exec_one("SELECT value_json FROM public.platform_settings WHERE setting_key = 'branding' LIMIT 1;")
        bv = (ps or {}).get("value_json") or {}
        merged_cfg = dict(cfg or {})
        if not merged_cfg.get("company_name") or "shamiit innovation" in str(merged_cfg.get("company_name")).lower():
            merged_cfg["company_name"] = bv.get("company_name") or "Shami Innovation & Technologies LLP"
        merged_cfg["logo_url"] = (bv.get("logo_url") or (sc or {}).get("system_logo") or "").strip() or None
        merged_cfg["favicon_url"] = (bv.get("favicon_url") or (sc or {}).get("favicon") or "").strip() or None
        merged_cfg["tagline"] = bv.get("tagline") or "Shami Innovation & Technologies LLP • Control Plane"
        merged_cfg["accent_color"] = bv.get("accent_color") or "#06B6D4"
        merged_cfg["contact_phone"] = bv.get("contact_phone") or (sc or {}).get("contact_phone")
        merged_cfg["contact_address"] = bv.get("contact_address") or (sc or {}).get("contact_address")
        overview_bundle = await call_sp("fn_partner_get_public_overview_bundle", "%s", ("india",)) or {}
        counts = overview_bundle.get("stats") or {}
        plans = overview_bundle.get("plans") or []
        return {"success": True, "data": {"config": merged_cfg, "stats": counts, "plans": plans}}

    return await get_cached_public_json_response("pub_ops:overview", request, _fetch)


@router.post("/public/contact")
async def submit_public_contact(body: PublicContactRequest, request: Request):
    from app.services.domain_service import resolve_tenant_by_host
    from app.services.db_pool import get_dynamic_hq_institute_id
    host = (request.headers.get("x-forwarded-host") or request.headers.get("host") or "").split(":")[0].strip().lower()
    domain_tenant = await resolve_tenant_by_host(host) if host else None
    target_inst = str((domain_tenant or {}).get("org_id") or "") if isinstance(domain_tenant, dict) else ""
    if not target_inst:
        target_inst = await get_dynamic_hq_institute_id()
    ref_no = f"SHM-ENQ-{secrets.randbelow(900000) + 100000}"
    subj = f"{body.inquiry_type.title()}: {body.company_name or body.full_name}".strip()
    meta = json.dumps({"company_name": body.company_name, "inquiry_type": body.inquiry_type})
    row = await exec_one(
        """
        INSERT INTO public.contact_queries (
            institute_id, reference_number, full_name, email, mobile_number,
            subject, message, form_type, category_code, source_channel, status, metadata
        )
        VALUES (%s::uuid, %s, %s, %s, %s, %s, %s, %s, %s, 'website', 'new', %s::jsonb)
        RETURNING id::text, reference_number, full_name, email, status, created_at;
        """,
        (target_inst, ref_no, body.full_name.strip(), body.email.strip().lower(), body.phone, subj, body.message.strip(), body.inquiry_type, body.inquiry_type, meta),
    )
    try:
        import html as _html
        from app.api.contact import _enqueue_contact_email
        safe_name = _html.escape(body.full_name.strip())
        safe_ref = _html.escape(str(ref_no))
        safe_subj = _html.escape(str(subj))
        ack_html = (
            f"<div style='font-family:sans-serif;line-height:1.6'>"
            f"<h3>Thank you for contacting SHAMIIT, {safe_name}!</h3>"
            f"<p>We have received your inquiry (Reference: <b>{safe_ref}</b>) regarding <b>{safe_subj}</b>.</p>"
            f"<p>A SHAMIIT advisor will respond shortly.</p>"
            f"<p style='color:#64748b;font-size:12px'>Shami Innovation &amp; Technologies LLP</p></div>"
        )
        await _enqueue_contact_email(
            institute_id=target_inst,
            actor_id=None,
            recipient_name=body.full_name.strip(),
            recipient_email=body.email.strip().lower(),
            subject=f"[{ref_no}] We received your SHAMIIT inquiry",
            body_text=f"Thank you for contacting SHAMIIT (Ref: {ref_no}). We received your message regarding {subj}.",
            body_html=ack_html,
            message_type="CONTACT_ACK",
            reference_id=row["id"] if row else None,
        )
    except Exception:
        pass
    return {"success": True, "data": row}


@router.get("/contact-queries")
async def list_contact_queries(user: dict = Depends(require_permission("master.tickets.manage"))):
    rows = await exec_sql(
        """
        SELECT id::text, reference_number, full_name, email, mobile_number AS phone,
               COALESCE(metadata->>'company_name', '') AS company_name,
               COALESCE(category_code, form_type, 'general') AS inquiry_type,
               subject, message, status, created_at
        FROM public.contact_queries ORDER BY created_at DESC LIMIT 100;
        """
    )
    return {"success": True, "data": rows}


@router.get("/transport/routes")
async def compat_master_transport_routes(_: dict = Depends(get_current_user)):
    return {"success": True, "routes": [], "data": []}


@router.get("/transport/driver/trips/{trip_id}/state")
async def compat_master_driver_trip_state(trip_id: str, _: dict = Depends(get_current_user)):
    return {"success": True, "trip_id": trip_id, "status": "scheduled", "state": "idle"}


async def _fetch_public_chat_bundle(conversation_id: str) -> Dict[str, Any]:
    conv = await exec_one(
        """
        SELECT c.id::text AS id, c.reference_number, c.mode, c.status, c.handover_status,
               c.assigned_agent_id::text AS assigned_agent_id,
               v.session_token, v.full_name AS visitor_name, v.email AS visitor_email, v.mobile_number AS visitor_phone,
               COALESCE(p.full_name, c.metadata->>'assigned_agent_name') AS assigned_agent_name
        FROM public.live_chat_conversations c
        JOIN public.live_chat_visitors v ON v.id = c.visitor_id
        LEFT JOIN public.profiles p ON p.id = c.assigned_agent_id
        WHERE c.id = %s::uuid
        LIMIT 1;
        """,
        (conversation_id,),
    )
    if not conv:
        raise HTTPException(status_code=404, detail="Conversation not found")
    msgs = await exec_sql(
        """
        SELECT id::text AS id, sender_type, sender_name, body_text AS content, body_text, created_at
        FROM public.live_chat_messages
        WHERE conversation_id = %s::uuid
        ORDER BY created_at ASC, id ASC
        LIMIT 200;
        """,
        (conversation_id,),
    ) or []
    return {
        "conversation_id": conv["id"],
        "reference_number": conv["reference_number"],
        "session_token": conv["session_token"],
        "status": conv["status"],
        "mode": conv["mode"],
        "handover_status": conv["handover_status"],
        "assigned_agent_name": conv.get("assigned_agent_name"),
        "ai_paused": str(conv.get("handover_status") or "").upper() in ("AGENT_JOINED", "BOT_PAUSED", "QUEUED") or str(conv.get("mode") or "").lower() == "human",
        "visitor": {
            "name": conv.get("visitor_name") or "Website Visitor",
            "email": conv.get("visitor_email") or "",
            "phone": conv.get("visitor_phone") or "",
        },
        "messages": msgs,
    }


@router.get("/public/live-chat/{conversation_id}/messages")
async def get_public_live_chat_messages(conversation_id: str, session_token: Optional[str] = Query(None)):
    bundle = await _fetch_public_chat_bundle(conversation_id)
    if not session_token or not bundle["session_token"] or not secrets.compare_digest(session_token.strip(), str(bundle["session_token"])):
        raise HTTPException(status_code=403, detail="Valid chat session token is required")
    return {"success": True, "data": bundle}


@router.post("/public/live-chat/{conversation_id}/handover")
async def request_public_live_chat_handover(conversation_id: str, session_token: Optional[str] = Query(None)):
    bundle_chk = await _fetch_public_chat_bundle(conversation_id)
    if not session_token or not bundle_chk["session_token"] or not secrets.compare_digest(session_token.strip(), str(bundle_chk["session_token"])):
        raise HTTPException(status_code=403, detail="Valid chat session token is required")
    conv = await exec_one(
        "SELECT id::text, institute_id::text, handover_status FROM public.live_chat_conversations WHERE id = %s::uuid LIMIT 1;",
        (conversation_id,),
    )
    if not conv:
        raise HTTPException(status_code=404, detail="Conversation not found")
    from app.services.db_pool import get_dynamic_hq_institute_id
    hq_id = conv["institute_id"] or await get_dynamic_hq_institute_id()
    if str(conv.get("handover_status") or "").upper() != "AGENT_JOINED":
        await exec_sql(
            """
            UPDATE public.live_chat_conversations
            SET mode = 'human', handover_status = 'QUEUED', updated_at = NOW(), last_activity_at = NOW()
            WHERE id = %s::uuid;
            """,
            (conversation_id,),
            fetch=False,
        )
        await exec_sql(
            """
            INSERT INTO public.live_chat_messages (conversation_id, institute_id, sender_type, sender_name, body_text)
            VALUES (%s::uuid, %s::uuid, 'system', 'SHAMIIT Concierge', 'Live engineer handover requested. An advisor will reply here shortly.');
            """,
            (conversation_id, hq_id),
            fetch=False,
        )
    bundle = await _fetch_public_chat_bundle(conversation_id)
    return {"success": True, "data": bundle}


@router.post("/public/live-chat")
async def public_live_chat(body: PublicLiveChatRequest, request: Request):
    from app.services.domain_service import resolve_tenant_by_host
    from app.services.db_pool import get_dynamic_hq_institute_id
    cid = body.conversation_id
    host = (request.headers.get("x-forwarded-host") or request.headers.get("host") or "").split(":")[0].strip().lower()
    domain_tenant = await resolve_tenant_by_host(host) if host else None
    hq_id = str((domain_tenant or {}).get("org_id") or "") if isinstance(domain_tenant, dict) else ""
    if not hq_id:
        hq_id = await get_dynamic_hq_institute_id()
    clean_name = (body.visitor_name or "Website Visitor").strip() or "Website Visitor"
    clean_email = (body.visitor_email or "").strip().lower() or None
    clean_phone = (body.visitor_phone or "").strip() or None
    clean_msg = (body.message or "").strip()

    if not cid:
        ref_no = f"SHM-LC-{secrets.randbelow(900000) + 100000}"
        sess_tok = f"vis_{secrets.token_hex(12)}"
        meta = json.dumps({"visitor_name": clean_name, "visitor_email": clean_email, "visitor_phone": clean_phone})
        vis = await exec_one(
            """
            INSERT INTO public.live_chat_visitors (institute_id, session_token, anonymous_code, full_name, email, mobile_number)
            VALUES (%s::uuid, %s, %s, %s, %s, %s)
            RETURNING id::text;
            """,
            (hq_id, sess_tok, f"VIS-{secrets.token_hex(4).upper()}", clean_name, clean_email, clean_phone),
        )
        init_mode = "human" if body.request_handover else "ai"
        init_handover = "QUEUED" if body.request_handover else "AI_ACTIVE"
        conv = await exec_one(
            """
            INSERT INTO public.live_chat_conversations (institute_id, visitor_id, reference_number, mode, status, handover_status, source_channel, metadata, last_activity_at)
            VALUES (%s::uuid, %s::uuid, %s, %s, 'open', %s, 'website_widget', %s::jsonb, NOW())
            RETURNING id::text, mode, handover_status;
            """,
            (hq_id, vis["id"], ref_no, init_mode, init_handover, meta),
        )
        cid = conv["id"]
    else:
        existing = await exec_one(
            "SELECT c.id::text, c.visitor_id::text, c.mode, c.handover_status, v.session_token FROM public.live_chat_conversations c JOIN public.live_chat_visitors v ON v.id = c.visitor_id WHERE c.id = %s::uuid LIMIT 1;",
            (cid,),
        )
        if not existing:
            raise HTTPException(status_code=404, detail="Conversation not found")
        if not body.session_token or not existing.get("session_token") or not secrets.compare_digest(body.session_token.strip(), str(existing["session_token"])):
            raise HTTPException(status_code=403, detail="Valid chat session token is required")
        if clean_name != "Website Visitor" or clean_email or clean_phone:
            await exec_sql(
                """
                UPDATE public.live_chat_visitors
                SET full_name = COALESCE(NULLIF(%s, 'Website Visitor'), full_name),
                    email = COALESCE(%s, email),
                    mobile_number = COALESCE(%s, mobile_number),
                    updated_at = NOW(), last_seen_at = NOW()
                WHERE id = %s::uuid;
                """,
                (clean_name, clean_email, clean_phone, existing["visitor_id"]),
                fetch=False,
            )
            await exec_sql(
                """
                UPDATE public.live_chat_conversations
                SET metadata = COALESCE(metadata, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
                    'visitor_name', NULLIF(%s, 'Website Visitor'),
                    'visitor_email', %s,
                    'visitor_phone', %s
                ))
                WHERE id = %s::uuid;
                """,
                (clean_name, clean_email, clean_phone, cid),
                fetch=False,
            )

    conv_state = await exec_one(
        "SELECT mode, handover_status FROM public.live_chat_conversations WHERE id = %s::uuid LIMIT 1;",
        (cid,),
    ) or {"mode": "ai", "handover_status": "AI_ACTIVE"}

    if clean_msg:
        vis_msg = await exec_one(
            """
            INSERT INTO public.live_chat_messages (conversation_id, institute_id, sender_type, sender_name, body_text)
            VALUES (%s::uuid, %s::uuid, 'visitor', %s, %s)
            RETURNING id::text, sender_type, sender_name, body_text AS content, created_at;
            """,
            (cid, hq_id, clean_name, clean_msg),
        )
        await exec_sql(
            """
            UPDATE public.live_chat_conversations
            SET last_message_preview = %s,
                last_activity_at = NOW(),
                unread_agent_count = COALESCE(unread_agent_count, 0) + 1,
                updated_at = NOW()
            WHERE id = %s::uuid;
            """,
            (clean_msg[:180], cid),
            fetch=False,
        )
        try:
            from app.api.live_chat import live_chat_ws_manager
            await live_chat_ws_manager.broadcast_conversation(cid, {"type": "message.created", "conversation_id": cid, "message": vis_msg})
        except Exception:
            pass

    if body.request_handover and str(conv_state.get("handover_status") or "").upper() != "AGENT_JOINED":
        await exec_sql(
            "UPDATE public.live_chat_conversations SET mode = 'human', handover_status = 'QUEUED', updated_at = NOW() WHERE id = %s::uuid;",
            (cid,),
            fetch=False,
        )
        conv_state["mode"] = "human"
        conv_state["handover_status"] = "QUEUED"

    handover_up = str(conv_state.get("handover_status") or "AI_ACTIVE").upper()
    mode_low = str(conv_state.get("mode") or "ai").lower()
    ai_paused = handover_up in ("AGENT_JOINED", "BOT_PAUSED", "QUEUED") or mode_low == "human"

    msg = None
    if clean_msg and not ai_paused:
        plans = await call_sp("fn_partner_list_public_plans", "%s", ("india",)) or []
        plan_summary = ", ".join(
            f"{p.get('name')} (Yearly Plan, up to {p.get('discount_percent', 0)}% Off, up to {p.get('max_institutes', 25)} orgs)"
            for p in plans[:5]
            if isinstance(p, dict)
        )
        ai_reply = None
        if settings.OPENAI_API_KEY and settings.OPENAI_API_KEY.startswith("sk-"):
            try:
                from openai import AsyncOpenAI
                oai = AsyncOpenAI(api_key=settings.OPENAI_API_KEY)
                resp = await oai.chat.completions.create(
                    model="gpt-4o-mini",
                    messages=[
                        {"role": "system", "content": f"You are Shami Assistant on SHAMIIT Master Cloud (shamiit.com). Active Partner Plans: {plan_summary or 'Starter, Growth, Enterprise'}."},
                        {"role": "user", "content": f"{clean_name}: {clean_msg}"},
                    ],
                    max_tokens=240,
                )
                ai_reply = (resp.choices[0].message.content or "").strip() or None
            except Exception:
                ai_reply = None
        if not ai_reply:
            ai_reply = (
                f"Thanks for reaching out to SHAMIIT, {clean_name}! "
                f"Our active B2B Partner licensing tiers are: {plan_summary or 'Starter, Growth & Enterprise Alliance'}. "
                "Share your work email/phone or click 'Talk to Live Agent' to connect directly with our engineering team."
            )
        msg = await exec_one(
            "INSERT INTO public.live_chat_messages (conversation_id, institute_id, sender_type, sender_name, body_text) VALUES (%s::uuid, %s::uuid, 'ai', 'Shami AI Concierge', %s) RETURNING id::text, sender_type, sender_name, body_text AS content, created_at;",
            (cid, hq_id, ai_reply),
        )
        await exec_sql(
            "UPDATE public.live_chat_conversations SET last_message_preview = %s, last_activity_at = NOW(), ai_handled = TRUE, updated_at = NOW() WHERE id = %s::uuid;",
            (ai_reply[:180], cid),
            fetch=False,
        )

    bundle = await _fetch_public_chat_bundle(cid)
    bundle["reply"] = msg
    return {"success": True, "data": bundle}


# ---------------- DDoS Shield & Auto-Ban Management (Root Owner) ----------------
class DdosBanRequest(BaseModel):
    ip: str
    duration_sec: int = 3600
    reason: str = "Manual admin block"


class DdosUnbanRequest(BaseModel):
    ip: str


@router.get("/platform/security/ddos-status")
async def master_ddos_status(user: dict = Depends(require_permission("master.config.manage"))):
    from app.middleware.ddos_shield import get_ddos_status
    return {"success": True, "data": await get_ddos_status()}


@router.post("/platform/security/ddos-ban")
async def master_ddos_ban(body: DdosBanRequest, user: dict = Depends(require_permission("master.config.manage"))):
    from app.middleware.ddos_shield import ban_ip
    import ipaddress
    clean_ip = body.ip.strip()
    try:
        ipaddress.ip_address(clean_ip)
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid IP address")
    dur = max(60, min(int(body.duration_sec or 3600), 86400 * 30))
    res = await ban_ip(clean_ip, dur, body.reason[:180], manual=True)
    if not res.get("banned"):
        raise HTTPException(status_code=400, detail=f"Cannot ban IP: {res.get('reason')}")
    await record_audit_log(actor_id=user["id"], actor_email=user["email"], action="ddos_ip_banned", resource_type="ddos_shield", resource_id=clean_ip, severity="warning")
    return {"success": True, "data": res}


@router.post("/platform/security/ddos-unban")
async def master_ddos_unban(body: DdosUnbanRequest, user: dict = Depends(require_permission("master.config.manage"))):
    from app.middleware.ddos_shield import unban_ip
    import ipaddress
    clean_ip = body.ip.strip()
    try:
        ipaddress.ip_network(clean_ip, strict=False)
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid IP address or CIDR")
    ok = await unban_ip(clean_ip)
    await record_audit_log(actor_id=user["id"], actor_email=user["email"], action="ddos_ip_unbanned", resource_type="ddos_shield", resource_id=clean_ip)
    return {"success": True, "data": {"ip": clean_ip, "unbanned": ok}}
