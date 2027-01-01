"""
Operations, Governance, Infra Telemetry, Support Tickets, Lookups, Vault, Roles & Public Website APIs.
"""
from __future__ import annotations

import asyncio
import json
import os
import re
import secrets
from typing import Any, Dict, List, Optional

import psutil
import redis
from fastapi import APIRouter, Body, Depends, HTTPException, Query, Request
from pydantic import BaseModel

from app.cache.public_response_cache import (
    get_cached_public_json_response,
    invalidate_public_cache_prefix,
)
from app.config import settings
from app.core.security import get_current_user, record_audit_log, require_permission
from app.services.db_pool import call_sp, exec_one, exec_sql, get_dynamic_hq_institute_id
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
        from app.services.supabase_client import invalidate_vault_secret_cache, sync_vault_secrets_to_environ
        invalidate_vault_secret_cache()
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
        try:
            hq_id = await get_dynamic_hq_institute_id()
            lc_row = await exec_one(
                "SELECT COALESCE(published_config, draft_config, '{}'::jsonb) AS cfg FROM public.live_chat_configs WHERE institute_id = %s::uuid LIMIT 1;",
                (hq_id,),
            )
            lc_cfg = (lc_row or {}).get("cfg") or {}
            ai_cfg = lc_cfg.get("ai") if isinstance(lc_cfg, dict) else {}
            online_row = await exec_one(
                "SELECT COUNT(DISTINCT profile_id)::int AS c FROM public.live_chat_agent_profiles WHERE is_enabled = TRUE AND availability = 'Available' AND (institute_id = %s::uuid OR institute_id IS NULL);",
                (hq_id,),
            )
            merged_cfg["live_chat"] = {
                "assistant_name": (ai_cfg or {}).get("assistant_name") or "Shami AI Concierge",
                "ai_enabled": (ai_cfg or {}).get("enabled", True) is not False,
                "maintenance_mode": bool((ai_cfg or {}).get("maintenance_mode", False)),
                "fallback_message": (ai_cfg or {}).get("fallback_message") or "AI Assistant is temporarily in maintenance mode. Click Talk to Live Agent for immediate help.",
                "model_name": (ai_cfg or {}).get("model_name") or "",
                "online_agents_count": int((online_row or {}).get("c") or 0),
            }
        except Exception:
            pass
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
    try:
        from app.services.notification_hub import emit_notification
        eid = str(row["id"]) if row and row.get("id") else None
        await emit_notification(
            institute_id=target_inst,
            title=f"New Contact Enquiry [{ref_no}]",
            message=f"{body.full_name.strip()} ({body.email.strip().lower()}) sent an inquiry: {subj[:120]}",
            notif_type="contact_enquiry",
            category="CRM",
            priority="high",
            reference_id=eid,
            reference_type="contact_query",
            action_url=f"/platform/contact-queries?id={eid}" if eid else "/platform/contact-queries",
            portal_scope="platform",
            metadata={"ref_no": ref_no, "email": body.email.strip().lower(), "inquiry_type": body.inquiry_type},
            dedupe_key=f"pub_contact:{ref_no}",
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
        SELECT c.id::text AS id, c.institute_id::text AS institute_id, c.reference_number, c.mode, c.status, c.handover_status,
               c.ring_status, c.assigned_agent_id::text AS assigned_agent_id,
               v.session_token, v.full_name AS visitor_name, v.email AS visitor_email, v.mobile_number AS visitor_phone,
               COALESCE((v.metadata->>'email_verified')::boolean, FALSE) AS email_verified,
               COALESCE((v.metadata->>'phone_verified')::boolean, FALSE) AS phone_verified,
               COALESCE(p.full_name, pu.full_name, c.metadata->>'assigned_agent_name') AS assigned_agent_name
        FROM public.live_chat_conversations c
        JOIN public.live_chat_visitors v ON v.id = c.visitor_id
        LEFT JOIN public.profiles p ON p.id = c.assigned_agent_id
        LEFT JOIN public.platform_users pu ON pu.id = c.assigned_agent_id
        WHERE c.id = %s::uuid
        LIMIT 1;
        """,
        (conversation_id,),
    )
    if not conv:
        raise HTTPException(status_code=404, detail="Conversation not found")
    msgs = await exec_sql(
        """
        SELECT id::text AS id, sender_type, sender_name, body_text AS content, body_text, ai_model, quick_actions, created_at
        FROM public.live_chat_messages
        WHERE conversation_id = %s::uuid
          AND COALESCE(is_internal, FALSE) = FALSE
        ORDER BY created_at ASC, id ASC
        LIMIT 200;
        """,
        (conversation_id,),
    ) or []
    ai_cfg: Dict[str, Any] = {}
    avail: Dict[str, Any] = {}
    try:
        from app.api.live_chat import _evaluate_support_availability
        from app.services.db_pool import get_dynamic_hq_institute_id
        hq_id = conv.get("institute_id") or await get_dynamic_hq_institute_id()
        lc_row = await exec_one(
            "SELECT COALESCE(published_config, draft_config, '{}'::jsonb) AS cfg FROM public.live_chat_configs WHERE institute_id = %s::uuid LIMIT 1;",
            (hq_id,),
        )
        cfg_json = (lc_row or {}).get("cfg") or {}
        if isinstance(cfg_json, dict):
            ai_cfg = dict(cfg_json.get("ai") or {})
        avail = await _evaluate_support_availability(hq_id, cfg_json if isinstance(cfg_json, dict) else None)
    except Exception:
        pass
    return {
        "conversation_id": conv["id"],
        "reference_number": conv["reference_number"],
        "session_token": conv["session_token"],
        "status": conv["status"],
        "mode": conv["mode"],
        "handover_status": conv["handover_status"],
        "ring_status": conv.get("ring_status") or "NONE",
        "assigned_agent_name": conv.get("assigned_agent_name"),
        "ai_paused": str(conv.get("handover_status") or "").upper() in ("AGENT_JOINED", "BOT_PAUSED") or str(conv.get("mode") or "").lower() in ("human_only", "agent_joined"),
        "assistant_name": ai_cfg.get("assistant_name") or "Shami AI Concierge",
        "ai_enabled": ai_cfg.get("enabled", True) is not False,
        "maintenance_mode": bool(ai_cfg.get("maintenance_mode", False)),
        "fallback_message": ai_cfg.get("fallback_message") or "AI Assistant is temporarily in maintenance mode. Click Talk to Live Agent for immediate help.",
        "online_agents_count": int(avail.get("available_agents_count") or 0),
        "support_available": bool(avail.get("support_available")),
        "availability_reason": avail.get("availability_reason") or "",
        "visitor": {
            "name": conv.get("visitor_name") or "Website Visitor",
            "email": conv.get("visitor_email") or "",
            "phone": conv.get("visitor_phone") or "",
            "email_verified": bool(conv.get("email_verified")),
            "phone_verified": bool(conv.get("phone_verified")),
        },
        "messages": msgs,
    }


async def _build_master_public_catalog_facts() -> str:
    """Build strictly public SHAMIIT catalog summary (plans + features, zero private tenant data)."""
    parts = [
        "Company: SHAMIIT (Shami Innovation and Technologies LLP), LLPIN ABZ-3395, Greater Noida, India.",
        "Custom Software Development: Full-stack web/mobile/cloud systems, AI-enabled automation workflows to keep clients ranked #1, and war-level testing (exhaustive automated regression suites, RBAC/tenant isolation, DDoS shield & auto-ban hardening).",
        "B2B Partner Wealth Model: Mathematically driven wholesale-to-retail leverage where Partners acquire discounted multi-tenant SaaS capacity and resell to institutions/businesses at up to 10x value with recurring margins while SHAMIIT handles infrastructure, security, and updates.",
    ]
    try:
        plans = await call_sp("fn_partner_list_public_plans", "%s", ("india",)) or []
        plan_lines = []
        for p in plans[:6]:
            if not isinstance(p, dict):
                continue
            name = p.get("name") or "Plan"
            disc = p.get("discount_percent", 0)
            max_orgs = p.get("max_institutes", 25)
            price = p.get("discounted_yearly_price") or p.get("yearly_price") or p.get("monthly_price")
            price_txt = f", Starting ₹{price}" if price else ""
            plan_lines.append(f"{name} (up to {max_orgs} orgs, {disc}% yearly savings{price_txt})")
        if plan_lines:
            parts.append("Active B2B Partner Plans: " + "; ".join(plan_lines))
    except Exception:
        pass
    return "\n".join(parts)


async def _execute_master_handover_ring(
    conversation_id: str,
    hq_id: str,
    session_token: str,
    clean_name: str,
    clean_email: Optional[str],
    clean_phone: Optional[str],
    source_page: str = "/",
) -> dict:
    """Evaluate working hours, check available agents, trigger ring, and keep AI active while waiting."""
    from app.api.live_chat import (
        _evaluate_support_availability,
        _notify_agents_in_app,
        _schedule_ring_timeout,
        live_chat_ws_manager,
    )
    from app.services.langchain_agent import generate_public_support_summary

    chat_ctx = await call_sp("fn_lc_get_ai_chat_context", "%s::UUID, %s::UUID, 24", (conversation_id, hq_id)) or {}
    hist = chat_ctx.get("history") or []
    ai_summary = await generate_public_support_summary(hist)

    avail = await _evaluate_support_availability(hq_id)
    if not avail.get("support_available"):
        notice_msg = avail.get("availability_reason") or "Our live advisors are outside working hours right now. Shami AI Concierge is active 24/7 to assist you!"
        try:
            sys_msg = await call_sp(
                "fn_lc_set_handover_unavailable",
                "%s::UUID, %s::UUID, %s, %s, %s::JSONB, %s",
                (conversation_id, hq_id, "GENERAL", "GENERAL", json.dumps(ai_summary), notice_msg),
            )
            if sys_msg:
                await live_chat_ws_manager.broadcast_conversation(conversation_id, {"type": "new_message", "message": sys_msg})
        except Exception:
            await exec_sql(
                "INSERT INTO public.live_chat_messages (conversation_id, institute_id, sender_type, sender_name, body_text) VALUES (%s::uuid, %s::uuid, 'SYSTEM', 'SHAMIIT Concierge', %s);",
                (conversation_id, hq_id, notice_msg),
                fetch=False,
            )
        await live_chat_ws_manager.broadcast_inbox(hq_id, {"type": "inbox_refresh", "conversation_id": conversation_id})
        return {"support_available": False, "availability": avail, "handover_status": "SUPPORT_UNAVAILABLE", "system_message": notice_msg}

    sp_payload = {
        "full_name": clean_name,
        "email": clean_email,
        "mobile_number": clean_phone,
        "category_code": "GENERAL",
        "department_code": "GENERAL",
        "ai_summary": ai_summary,
    }
    res = await call_sp(
        "fn_lc_request_human_handover",
        "%s::UUID, %s, %s::JSONB",
        (conversation_id, session_token, json.dumps(sp_payload)),
    ) or {}
    if not res.get("success"):
        await exec_sql(
            "UPDATE public.live_chat_conversations SET mode = 'HYBRID', handover_status = 'WAITING_FOR_AGENT', updated_at = NOW(), last_activity_at = NOW() WHERE id = %s::uuid;",
            (conversation_id,),
            fetch=False,
        )

    friendly_wait_msg = "Alerting available SHAMIIT advisors now — someone will join shortly. In the meantime, ask me anything!"
    ring_timeout_sec = int(avail.get("ring_timeout_seconds") or 300)
    target_ids: List[str] = list(avail.get("selected_agent_ids") or [])
    assigned_id = str(res["assigned_agent_id"]) if res.get("assigned_agent_id") else None
    if not avail.get("ring_all_selected_agents", True) and assigned_id:
        target_ids = [assigned_id]
    elif assigned_id and assigned_id not in target_ids:
        target_ids.append(assigned_id)

    ring_info = await call_sp(
        "fn_lc_start_conversation_ring",
        "%s::UUID, %s::INT, %s::UUID[], %s",
        (conversation_id, ring_timeout_sec, target_ids, friendly_wait_msg),
    ) or {}

    notify_targets = target_ids if target_ids else ([assigned_id] if assigned_id else [None])
    ref_no = str(res.get("reference_number") or conversation_id[:8])
    for tid in notify_targets:
        await _notify_agents_in_app(
            hq_id,
            f"Incoming Live Chat Ring [{ref_no}]",
            f"{clean_name} requested a live SHAMIIT advisor. AI Concierge is keeping them engaged while ringing.",
            conversation_id,
            target_agent_id=tid,
        )

    ring_payload = {
        "type": "handover_ring_start",
        "conversation_id": str(conversation_id),
        "reference_number": ref_no,
        "visitor_name": clean_name,
        "visitor_contact": clean_phone or clean_email or "",
        "source_page": source_page or "/",
        "ai_summary": ai_summary,
        "ring_status": "RINGING",
        "ring_started_at": ring_info.get("ring_started_at"),
        "ring_expires_at": ring_info.get("ring_expires_at"),
        "ring_timeout_seconds": ring_timeout_sec,
        "target_agent_ids": target_ids,
    }
    await live_chat_ws_manager.broadcast_inbox(hq_id, ring_payload)
    await live_chat_ws_manager.broadcast_inbox(hq_id, {"type": "inbox_refresh", "conversation_id": conversation_id})
    await live_chat_ws_manager.broadcast_conversation(
        conversation_id,
        {"type": "handover_status", "data": {"handover_status": "WAITING_FOR_AGENT", "ring_status": "RINGING", "availability": avail}},
    )
    asyncio.create_task(_schedule_ring_timeout(conversation_id, hq_id, ring_timeout_sec))
    return {"support_available": True, "availability": avail, "handover_status": "WAITING_FOR_AGENT", "ring_status": "RINGING", "system_message": friendly_wait_msg}


@router.get("/public/live-chat/{conversation_id}/messages")
async def get_public_live_chat_messages(conversation_id: str, session_token: Optional[str] = Query(None)):
    bundle = await _fetch_public_chat_bundle(conversation_id)
    if not session_token or not bundle["session_token"] or not secrets.compare_digest(session_token.strip(), str(bundle["session_token"])):
        raise HTTPException(status_code=403, detail="Valid chat session token is required")
    return {"success": True, "data": bundle}


@router.post("/public/live-chat/{conversation_id}/handover")
async def request_public_live_chat_handover(
    conversation_id: str,
    session_token: Optional[str] = Query(None),
    payload: Optional[Dict[str, Any]] = Body(default=None),
):
    eff_token = (session_token or (payload or {}).get("session_token") or "").strip()
    bundle_chk = await _fetch_public_chat_bundle(conversation_id)
    if not eff_token or not bundle_chk["session_token"] or not secrets.compare_digest(eff_token, str(bundle_chk["session_token"])):
        raise HTTPException(status_code=403, detail="Valid chat session token is required")
    conv = await exec_one(
        "SELECT id::text, institute_id::text, handover_status, source_page FROM public.live_chat_conversations WHERE id = %s::uuid LIMIT 1;",
        (conversation_id,),
    )
    if not conv:
        raise HTTPException(status_code=404, detail="Conversation not found")
    from app.services.db_pool import get_dynamic_hq_institute_id
    hq_id = conv["institute_id"] or await get_dynamic_hq_institute_id()
    vis = bundle_chk.get("visitor") or {}
    handover_meta = {}
    if str(conv.get("handover_status") or "").upper() != "AGENT_JOINED":
        handover_meta = await _execute_master_handover_ring(
            conversation_id,
            hq_id,
            eff_token,
            str(vis.get("name") or "Website Visitor"),
            vis.get("email") or None,
            vis.get("phone") or None,
            str(conv.get("source_page") or "/"),
        )
    bundle = await _fetch_public_chat_bundle(conversation_id)
    bundle.update(handover_meta)
    return {"success": True, "data": bundle}


@router.post("/public/live-chat")
async def public_live_chat(body: PublicLiveChatRequest, request: Request):
    from app.services.domain_service import resolve_tenant_by_host
    from app.services.db_pool import get_dynamic_hq_institute_id
    from app.api.live_chat import _evaluate_support_availability, live_chat_ws_manager
    from app.services.langchain_agent import process_public_support_message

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
    sess_tok = (body.session_token or "").strip()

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
        conv = await exec_one(
            """
            INSERT INTO public.live_chat_conversations (institute_id, visitor_id, reference_number, mode, status, handover_status, source_channel, metadata, last_activity_at)
            VALUES (%s::uuid, %s::uuid, %s, 'HYBRID', 'open', 'AI_ACTIVE', 'website_widget', %s::jsonb, NOW())
            RETURNING id::text, mode, handover_status;
            """,
            (hq_id, vis["id"], ref_no, meta),
        )
        cid = conv["id"]
    else:
        existing = await exec_one(
            "SELECT c.id::text, c.visitor_id::text, c.mode, c.handover_status, v.session_token FROM public.live_chat_conversations c JOIN public.live_chat_visitors v ON v.id = c.visitor_id WHERE c.id = %s::uuid LIMIT 1;",
            (cid,),
        )
        if not existing:
            raise HTTPException(status_code=404, detail="Conversation not found")
        if not sess_tok or not existing.get("session_token") or not secrets.compare_digest(sess_tok, str(existing["session_token"])):
            raise HTTPException(status_code=403, detail="Valid chat session token is required")
        sess_tok = str(existing["session_token"])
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

    if clean_msg:
        vis_msg = await exec_one(
            """
            INSERT INTO public.live_chat_messages (conversation_id, institute_id, sender_type, sender_name, body_text)
            VALUES (%s::uuid, %s::uuid, 'VISITOR', %s, %s)
            RETURNING id::text, sender_type, sender_name, body_text AS content, body_text, created_at;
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
            await live_chat_ws_manager.broadcast_conversation(cid, {"type": "new_message", "message": vis_msg})
            await live_chat_ws_manager.broadcast_inbox(hq_id, {"type": "inbox_refresh", "conversation_id": cid})
        except Exception:
            pass

    conv_state = await exec_one(
        "SELECT mode, handover_status FROM public.live_chat_conversations WHERE id = %s::uuid LIMIT 1;",
        (cid,),
    ) or {"mode": "HYBRID", "handover_status": "AI_ACTIVE"}

    handover_meta = {}
    if body.request_handover and str(conv_state.get("handover_status") or "").upper() != "AGENT_JOINED":
        handover_meta = await _execute_master_handover_ring(
            cid, hq_id, sess_tok, clean_name, clean_email, clean_phone, "/"
        )
        conv_state["handover_status"] = handover_meta.get("handover_status") or "WAITING_FOR_AGENT"

    handover_up = str(conv_state.get("handover_status") or "AI_ACTIVE").upper()
    ai_paused = handover_up in ("AGENT_JOINED", "BOT_PAUSED")

    # Fetch published Live Chat AI config so admin updates (name, model, maintenance mode, enable toggle) take effect immediately
    cfg_row = await exec_one(
        "SELECT COALESCE(published_config, draft_config, '{}'::jsonb) AS cfg FROM public.live_chat_configs WHERE institute_id = %s::uuid LIMIT 1;",
        (hq_id,),
    )
    lc_cfg = (cfg_row or {}).get("cfg") or {}
    ai_cfg = dict((lc_cfg.get("ai") if isinstance(lc_cfg, dict) else None) or {})
    assistant_name = str(ai_cfg.get("assistant_name") or "Shami AI Concierge").strip() or "Shami AI Concierge"
    ai_enabled = ai_cfg.get("enabled", True) is not False
    maintenance_mode = bool(ai_cfg.get("maintenance_mode", False))
    fallback_msg = str(
        ai_cfg.get("fallback_message")
        or f"{assistant_name} is temporarily paused for maintenance. Click Talk to Live Agent to connect with our team right away."
    ).strip()

    # Alert/ring available advisors even on first Ask SHAMIIT engagement so business/sales staff never miss a hot lead
    if clean_msg and not body.request_handover:
        try:
            avail_chk = handover_meta.get("availability") or await _evaluate_support_availability(hq_id, lc_cfg if isinstance(lc_cfg, dict) else None)
            if avail_chk.get("support_available"):
                target_ids = list(avail_chk.get("selected_agent_ids") or [])
                await live_chat_ws_manager.broadcast_inbox(
                    hq_id,
                    {
                        "type": "handover_ring_start",
                        "visitor_engaged": True,
                        "conversation_id": str(cid),
                        "visitor_name": clean_name,
                        "visitor_contact": clean_phone or clean_email or "",
                        "source_page": "/",
                        "ai_summary": {"summary": clean_msg[:180], "intent": "ASK_SHAMIIT_VISITOR"},
                        "ring_status": "RINGING",
                        "ring_timeout_seconds": 60,
                        "target_agent_ids": target_ids,
                    },
                )
        except Exception:
            pass

    msg = None
    if clean_msg and not ai_paused:
        if (not ai_enabled or maintenance_mode):
            msg = await exec_one(
                """
                INSERT INTO public.live_chat_messages (conversation_id, institute_id, sender_type, sender_name, body_text, ai_model, quick_actions)
                VALUES (%s::uuid, %s::uuid, 'AI', %s, %s, 'maintenance-notice', %s::jsonb)
                RETURNING id::text, sender_type, sender_name, body_text AS content, body_text, ai_model, quick_actions, created_at;
                """,
                (cid, hq_id, assistant_name, fallback_msg, json.dumps([{"label": "Talk to Live Agent", "route": "__handover__", "kind": "handover"}])),
            )
            await exec_sql(
                "UPDATE public.live_chat_conversations SET last_message_preview = %s, last_activity_at = NOW(), updated_at = NOW() WHERE id = %s::uuid;",
                (fallback_msg[:180], cid),
                fetch=False,
            )
        else:
            from app.api.live_chat import _run_automation_for_message
            chat_ctx = await call_sp("fn_lc_get_ai_chat_context", "%s::UUID, %s::UUID, 24", (cid, hq_id)) or {}
            hist = chat_ctx.get("history") or []
            inst_info = chat_ctx.get("institution") or {
                "name": "SHAMIIT",
                "support_email": "support@shamiit.com",
                "support_phone": "+91 98765 43210",
            }
            kb_chunks = await call_sp("fn_lc_public_search_knowledge", "%s::UUID, %s, 4", (hq_id, clean_msg)) or []
            auto_actions = await _run_automation_for_message(hq_id, cid, clean_msg)
            public_facts = await _build_master_public_catalog_facts()
            waiting_for_agent = handover_up in ("WAITING_FOR_AGENT", "AGENT_ASSIGNED", "CONNECTING", "QUEUED")
            avail = handover_meta.get("availability") or await _evaluate_support_availability(hq_id, lc_cfg if isinstance(lc_cfg, dict) else None)
            avail_note = (
                f"{int(avail.get('available_agents_count') or 1)} live SHAMIIT advisors are ONLINE right now. NEVER tell the visitor that agents are offline or unavailable; invite them to click Talk to Live Agent!"
                if avail.get("support_available")
                else str(avail.get("availability_reason") or "")
            )

            chunks: List[str] = []
            meta_done: Dict[str, Any] = {}
            async for ev in process_public_support_message(
                question=clean_msg,
                institute_id=hq_id,
                history=hist[:-1] if hist else [],
                knowledge_chunks=kb_chunks,
                ai_config={**ai_cfg, "assistant_name": assistant_name},
                institution_info=inst_info,
                language=str(ai_cfg.get("language") or "English"),
                stream=False,
                waiting_for_agent=waiting_for_agent,
                availability_note=avail_note,
                visitor_name=clean_name,
                portal_scope="master",
                public_facts=public_facts,
            ):
                if ev.get("type") == "text":
                    chunks.append(ev.get("content") or "")
                elif ev.get("type") == "done":
                    meta_done = ev

            ai_reply = "".join(chunks).strip()
            if not ai_reply or "I could not find an approved public article covering that exact detail" in ai_reply:
                ai_reply = (
                    f"Hello{'' if clean_name == 'Website Visitor' else ' ' + clean_name}! I'm **{assistant_name}** from SHAMIIT.\n"
                    "- **Custom Software & AI Systems**: Web, mobile & cloud engineering with AI automation\n"
                    "- **B2B Partner Ecosystem**: Discounted annual multi-tenant EduSHAMIIT licensing\n\n"
                    "Click **Talk to Live Agent** anytime to speak directly with our team."
                )

            msg = await exec_one(
                """
                INSERT INTO public.live_chat_messages (conversation_id, institute_id, sender_type, sender_name, body_text, ai_model, quick_actions)
                VALUES (%s::uuid, %s::uuid, 'AI', %s, %s, %s, %s::jsonb)
                RETURNING id::text, sender_type, sender_name, body_text AS content, body_text, ai_model, quick_actions, created_at;
                """,
                (cid, hq_id, assistant_name, ai_reply, meta_done.get("model_used"), json.dumps(auto_actions or [])),
            )
            await exec_sql(
                "UPDATE public.live_chat_conversations SET last_message_preview = %s, last_activity_at = NOW(), ai_handled = TRUE, updated_at = NOW() WHERE id = %s::uuid;",
                (ai_reply[:180], cid),
                fetch=False,
            )
        try:
            await live_chat_ws_manager.broadcast_conversation(cid, {"type": "new_message", "message": msg})
            await live_chat_ws_manager.broadcast_inbox(hq_id, {"type": "inbox_refresh", "conversation_id": cid})
        except Exception:
            pass

    bundle = await _fetch_public_chat_bundle(cid)
    if handover_meta:
        bundle.update(handover_meta)
    bundle["reply"] = msg
    return {"success": True, "data": bundle}


@router.get("/public/live-chat/bootstrap")
async def get_master_public_live_chat_bootstrap(request: Request):
    from app.services.domain_service import resolve_tenant_by_host
    from app.services.db_pool import get_dynamic_hq_institute_id
    from app.api.live_chat import _evaluate_support_availability

    host = (request.headers.get("x-forwarded-host") or request.headers.get("host") or "").split(":")[0].strip().lower()
    domain_tenant = await resolve_tenant_by_host(host) if host else None
    hq_id = str((domain_tenant or {}).get("org_id") or "") if isinstance(domain_tenant, dict) else ""
    if not hq_id:
        hq_id = await get_dynamic_hq_institute_id()

    lc_row = await exec_one(
        "SELECT COALESCE(published_config, draft_config, '{}'::jsonb) AS cfg FROM public.live_chat_configs WHERE institute_id = %s::uuid LIMIT 1;",
        (hq_id,),
    )
    lc_cfg = (lc_row or {}).get("cfg") or {}
    ai_cfg = dict((lc_cfg.get("ai") if isinstance(lc_cfg, dict) else None) or {})
    avail = await _evaluate_support_availability(hq_id, lc_cfg if isinstance(lc_cfg, dict) else None)
    return {
        "success": True,
        "data": {
            "assistant_name": ai_cfg.get("assistant_name") or "Shami AI Concierge",
            "ai_enabled": ai_cfg.get("enabled", True) is not False,
            "maintenance_mode": bool(ai_cfg.get("maintenance_mode", False)),
            "fallback_message": ai_cfg.get("fallback_message") or "AI Assistant is temporarily in maintenance mode.",
            "online_agents_count": int(avail.get("available_agents_count") or 0),
            "support_available": bool(avail.get("support_available")),
            "availability": avail,
        },
    }


@router.post("/public/live-chat/send-otp")
async def send_public_chat_verification_otp(payload: Dict[str, Any], request: Request):
    from app.services.domain_service import resolve_tenant_by_host
    from app.services.db_pool import get_dynamic_hq_institute_id
    import hashlib

    host = (request.headers.get("x-forwarded-host") or request.headers.get("host") or "").split(":")[0].strip().lower()
    domain_tenant = await resolve_tenant_by_host(host) if host else None
    hq_id = str((domain_tenant or {}).get("org_id") or "") if isinstance(domain_tenant, dict) else ""
    if not hq_id:
        hq_id = await get_dynamic_hq_institute_id()

    channel = str(payload.get("channel") or "email").strip().lower()
    target = str(payload.get("target_value") or "").strip()
    conv_id = str(payload.get("conversation_id") or "").strip() or None
    if channel not in ("email", "mobile", "phone"):
        raise HTTPException(status_code=400, detail="Invalid OTP channel")
    if channel == "email" and ("@" not in target or "." not in target):
        raise HTTPException(status_code=400, detail="Enter a valid email address")
    if channel in ("mobile", "phone") and len(re.sub(r"\D+", "", target)) < 7:
        raise HTTPException(status_code=400, detail="Enter a valid phone number")

    otp_code = f"{secrets.randbelow(900000) + 100000}"
    otp_hash = hashlib.sha256(f"{settings.JWT_SECRET}:{otp_code}".encode()).hexdigest()
    sp = await call_sp(
        "fn_lc_visitor_create_otp",
        "%s::UUID, %s::UUID, %s, %s, %s, 600",
        (hq_id, conv_id, channel, target, otp_hash),
    ) or {}
    if not sp.get("success"):
        raise HTTPException(status_code=int(sp.get("status_code") or 429), detail=sp.get("error") or "OTP throttled")

    delivered = False
    if channel == "email":
        try:
            from app.services.email_service import get_email_service
            delivered = bool(get_email_service().send_email(
                to_email=target.lower(),
                subject="Your SHAMIIT Concierge Verification Code",
                html_content=f"<p>Hello,</p><p>Your SHAMIIT Live Concierge verification OTP is <b>{otp_code}</b>. Valid for 10 minutes.</p>",
            ))
        except Exception:
            delivered = False
    else:
        try:
            from app.services.whatsapp_service import send_whatsapp_message
            wa_res = await send_whatsapp_message(target, f"Your SHAMIIT verification OTP is {otp_code}. Valid for 10 minutes.")
            delivered = bool((wa_res or {}).get("success"))
        except Exception:
            delivered = False

    return {
        "success": True,
        "message": "Verification OTP sent.",
        "data": {"channel": channel, "delivered": delivered, "expires_in_seconds": 600},
    }


@router.post("/public/live-chat/verify-otp")
async def verify_public_chat_verification_otp(payload: Dict[str, Any]):
    import hashlib
    channel = str(payload.get("channel") or "email").strip().lower()
    target = str(payload.get("target_value") or "").strip()
    otp_code = str(payload.get("otp_code") or "").strip()
    conv_id = str(payload.get("conversation_id") or "").strip() or None
    if len(otp_code) < 4:
        raise HTTPException(status_code=400, detail="Enter valid OTP code")
    otp_hash = hashlib.sha256(f"{settings.JWT_SECRET}:{otp_code}".encode()).hexdigest()
    sp = await call_sp(
        "fn_lc_visitor_verify_otp",
        "%s, %s, %s, %s::UUID",
        (channel, target, otp_hash, conv_id),
    ) or {}
    if not sp.get("success"):
        raise HTTPException(status_code=int(sp.get("status_code") or 400), detail=sp.get("error") or "Invalid OTP")
    return {"success": True, "data": sp}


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
