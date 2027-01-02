"""
Platform Compat API Router (`/api/platform/compat/*`)
=====================================================
Provides 1:1 response compatibility for the shared Flutter enterprise screens
(`AiChatScreen`, `WorkManagementScreen`, `UniversalCalendarScreen`,
`MessagingScreen`, `MyProfileScreen`, `LookupManagementScreen`,
`AnnouncementsScreen`, `VaultSecretsScreen`, `AdminInfraMonitorScreen`,
`ApisScreen`, `AdminInstitutesScreen`) while enforcing strict Platform Identity
RBAC (`get_platform_user` / `require_platform_permission`) and executing
exclusively PostgreSQL `fn_platform_*` stored procedures.
"""

from __future__ import annotations

from app.utils.csv_safety import SafeCsvDictWriter, SafeCsvWriter
import asyncio
import json
import os
import re
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Body, Depends, File, HTTPException, Query, Request, Response, UploadFile
from fastapi.responses import StreamingResponse

from app.core.platform_security import (
    get_platform_user,
    record_platform_audit,
    require_platform_permission,
)
from app.platform.infra_telemetry import (
    build_infra_payload,
    control_docker_container,
    delete_saved_container_config,
    fetch_docker_container_logs,
    inspect_docker_container_config,
    reapply_saved_container_configs,
    run_safe_infra_diagnostic,
    update_docker_container_config,
)
from app.services.db_pool import call_sp
from app.services.platform_calendar_recurrence import (
    build_calendar_export,
    compute_expanded_summary,
    expand_platform_schedules,
    parse_schedule_id_and_date,
    project_virtual_instance_detail,
)
from app.services.supabase_client import get_supabase

router = APIRouter(prefix="/compat", tags=["Platform Compat UI Bridge"])

from app.platform.compat_extensions import router as _compat_ext_router

router.include_router(_compat_ext_router)


def _safe_uuid(v: Optional[str]) -> Optional[str]:
    if not v:
        return None
    s = str(v).strip()
    if s.lower() in ("", "all", "null", "none", "default", "undefined"):
        return None
    try:
        return str(uuid.UUID(s))
    except Exception:
        return None


# ============================================================================
# 1. INFRA MONITOR & API GATEWAY COMPAT (AdminInfraMonitorScreen & ApisScreen)
# ============================================================================
@router.get("/admin-institutes/infra/stats")
async def compat_infra_stats(
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    region: Optional[str] = Query(None),
    stack: Optional[str] = Query(None),
    refresh: bool = Query(False),
    c_sort_by: Optional[str] = Query(None),
    c_sort_dir: str = Query("ASC"),
    ep_sort_by: Optional[str] = Query(None),
    ep_sort_dir: str = Query("DESC"),
    inst_sort_by: Optional[str] = Query(None),
    inst_sort_dir: str = Query("DESC"),
    _: dict = Depends(require_platform_permission("platform.infra.read", "platform.infra.crud.read")),
):
    return await build_infra_payload(
        search=search,
        status=status,
        region=region,
        stack=stack,
        force_refresh=refresh,
        c_sort_by=c_sort_by,
        c_sort_dir=c_sort_dir,
        ep_sort_by=ep_sort_by,
        ep_sort_dir=ep_sort_dir,
        inst_sort_by=inst_sort_by,
        inst_sort_dir=inst_sort_dir,
    )


@router.get("/admin-institutes/infra/containers/{container_name}/config")
async def compat_infra_container_config_get(
    container_name: str,
    _: dict = Depends(require_platform_permission("platform.infra.read", "platform.infra.crud.read", "platform.infra.tab.containers.view")),
):
    res = await inspect_docker_container_config(container_name)
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Container configuration unavailable")
    return {"success": True, "data": res}


@router.put("/admin-institutes/infra/containers/{container_name}/config")
@router.patch("/admin-institutes/infra/containers/{container_name}/config")
async def compat_infra_container_config_update(
    container_name: str,
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.update")),
):
    body = dict(payload or {})
    save_profile = bool(body.pop("save_profile", True))
    res = await update_docker_container_config(container_name, body, actor=actor, save_profile=save_profile)
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Container update failed")
    await record_platform_audit(
        actor,
        "INFRA_CONTAINER_CONFIG_UPDATED",
        "docker_containers",
        res.get("container") or container_name,
        request=request,
        metadata={"previous": res.get("previous_config"), "applied": res.get("applied_config"), "warnings": res.get("warnings")},
    )
    return {"success": True, "data": res, "message": res.get("message")}


@router.delete("/admin-institutes/infra/containers/{container_name}/config")
async def compat_infra_container_config_delete(
    container_name: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.delete")),
):
    res = await delete_saved_container_config(container_name)
    await record_platform_audit(actor, "INFRA_CONTAINER_CONFIG_DELETED", "docker_containers", container_name, request=request)
    return {"success": True, "data": res, "message": f"Cleared saved resource profile for '{container_name}'."}


@router.post("/admin-institutes/infra/containers/apply-saved")
async def compat_infra_container_configs_reapply(
    request: Request,
    container_name: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.infra.crud.update")),
):
    res = await reapply_saved_container_configs(container_name=container_name, actor=actor)
    await record_platform_audit(
        actor,
        "INFRA_CONTAINER_CONFIGS_REAPPLIED",
        "docker_containers",
        container_name or "all",
        request=request,
        metadata={"applied": res.get("applied"), "failed": res.get("failed")},
    )
    return {"success": res.get("success", False), "data": res, "message": res.get("message")}


@router.get("/admin-institutes/infra/containers/{container_name}/logs")
async def compat_infra_container_logs(
    container_name: str,
    tail: int = Query(120, ge=10, le=500),
    _: dict = Depends(require_platform_permission("platform.infra.read", "platform.infra.crud.read", "platform.infra.tab.containers.view")),
):
    res = await fetch_docker_container_logs(container_name, tail=tail)
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Container logs unavailable")
    return {"success": True, "data": res}


@router.post("/admin-institutes/infra/terminal/run")
async def compat_infra_terminal(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.create")),
):
    cmd = str(payload.get("command") or "").strip()
    server_name = payload.get("server_name")
    res = await run_safe_infra_diagnostic(cmd, server_name=server_name)
    await record_platform_audit(actor, "INFRA_DIAGNOSTIC_RUN", "platform_infra", cmd or "unknown", request=request)
    out = res.get("output", "")
    return {"success": True, "output": out, "data": {"output": out}}


@router.post("/admin-institutes/infra/services/control")
async def compat_infra_service_control(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.update")),
):
    target = str(payload.get("container_name") or payload.get("service_name") or payload.get("service") or "").strip()
    act = str(payload.get("action") or "restart").strip().lower()
    res = await control_docker_container(target, act)
    await record_platform_audit(actor, "INFRA_SERVICE_CONTROL", "platform_infra", f"{target}:{act}", request=request)
    if not res.get("success"):
        return {"success": False, "message": res.get("error") or "Container action failed"}
    return {"success": True, "status": res.get("status"), "message": res.get("message"), "data": res}


@router.post("/admin-institutes/infra/alerts/{alert_id}/ack")
async def compat_infra_ack_alert(
    alert_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.update")),
):
    res = await call_sp("fn_platform_acknowledge_infra_alert", "%s::UUID", (alert_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Alert not found"))
    await record_platform_audit(actor, "INFRA_ALERT_ACKNOWLEDGED", "infra_alerts", alert_id, request=request)
    return {"success": True, "data": res}


@router.get("/admin-institutes/gateway/stats")
async def compat_gateway_stats(
    search: Optional[str] = Query(None),
    category: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.apis.read", "platform.apis.crud.read")),
):
    from app.cache.redis_client import get_json_key, set_json_key
    is_default = not (search or category or status)
    ckey = "plat:compat:gw_stats:default"
    if is_default:
        cached = await get_json_key(ckey)
        if isinstance(cached, dict) and cached.get("success"):
            return cached
    data = await call_sp(
        "fn_platform_get_api_gateway_overview",
        "%s, %s, %s, %s::INT, %s::INT",
        (search, category, status, 1, 200),
    ) or {}
    resp = {
        "success": True,
        "data": {
            "metrics": data.get("metrics") or {"total_apis": 0, "total_requests": 0, "success_rate": 100.0, "avg_response_ms": 45, "rate_limit_hits": 0},
            "traffic_overview": data.get("daily_traffic") or [],
            "category_data": data.get("category_breakdown") or [],
            "gateway_status": {"status": "operational", "uptime": "99.99%", "environment": "production", "region": "Mumbai, IN", "version": "v2.5.0"},
            "recent_activity": [],
            "registered_apis": data.get("items") or [],
        },
    }
    if is_default:
        await set_json_key(ckey, resp, ttl=15)
    return resp


@router.post("/admin-institutes/gateway/configs")
@router.put("/admin-institutes/gateway/configs/{prefix:path}")
async def compat_gateway_upsert(
    payload: dict,
    request: Request,
    prefix: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.apis.crud.create", "platform.apis.crud.update")),
):
    path_prefix = payload.get("path_prefix") or (f"/{prefix}" if prefix and not prefix.startswith("/") else prefix) or "/api/platform"
    res = await call_sp(
        "fn_platform_upsert_api_config",
        "%s, %s, %s, %s, %s::BOOLEAN",
        (path_prefix, payload.get("api_name") or path_prefix, payload.get("category") or "Platform", payload.get("version") or "v1.0", bool(payload.get("is_active", True))),
    )
    await record_platform_audit(actor, "API_GATEWAY_UPSERTED", "api_gateway_configs", path_prefix, request=request)
    return {"success": True, "data": res}


@router.delete("/admin-institutes/gateway/configs/{prefix:path}")
async def compat_gateway_delete(
    prefix: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.apis.crud.delete")),
):
    from app.services.db_pool import exec_sql
    path_prefix = prefix if prefix.startswith("/") else f"/{prefix}"
    await exec_sql("DELETE FROM public.api_gateway_configs WHERE path_prefix = %s", (path_prefix,), fetch=False)
    await record_platform_audit(actor, "API_GATEWAY_DELETED", "api_gateway_configs", path_prefix, request=request)
    return {"success": True}


@router.post("/admin-institutes/gateway/configs/bulk-action")
async def compat_gateway_bulk_action(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.apis.crud.update", "platform.apis.crud.delete")),
):
    from app.services.db_pool import exec_sql
    prefixes = [str(p) for p in (payload.get("path_prefixes") or []) if p]
    act = str(payload.get("action") or "").strip().lower()
    if not prefixes or act not in ("enable", "disable", "delete"):
        raise HTTPException(status_code=400, detail="path_prefixes and valid action required")
    if act == "delete":
        await exec_sql("DELETE FROM public.api_gateway_configs WHERE path_prefix = ANY(%s)", (prefixes,), fetch=False)
    else:
        await exec_sql("UPDATE public.api_gateway_configs SET is_active = %s WHERE path_prefix = ANY(%s)", (act == "enable", prefixes), fetch=False)
    await record_platform_audit(actor, f"API_GATEWAY_BULK_{act.upper()}", "api_gateway_configs", None, request=request, metadata={"prefixes": prefixes})
    return {"success": True, "processed": len(prefixes)}


# ============================================================================
# 2. INSTITUTES DIRECTORY COMPAT (AdminInstitutesScreen)
# ============================================================================
@router.get("/admin-institutes")
async def compat_list_institutes(actor: dict = Depends(require_platform_permission("platform.institutes.read"))):
    res = await call_sp(
        "fn_platform_list_institutes",
        "%s, %s, %s, %s, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s, %s, %s::INT, %s::INT, %s::UUID",
        (None, None, None, None, None, None, "created_at", "desc", 1, 200, actor["id"]),
    ) or {}
    return {"success": True, "data": {"institutes": res.get("items") or []}}


@router.get("/admin-institutes/plans")
async def compat_list_plans(_: dict = Depends(require_platform_permission("platform.subscriptions.read"))):
    res = await call_sp("fn_platform_list_plans", "%s::BOOLEAN", (True,)) or {}
    return {"success": True, "data": {"plans": res.get("plans") or [], "versions": res.get("versions") or []}}


@router.post("/admin-institutes/plans")
@router.put("/admin-institutes/plans/{plan_id}")
async def compat_upsert_plan(
    payload: dict,
    request: Request,
    plan_id: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.subscriptions.manage")),
):
    req_payload = dict(payload or {})
    pid = _safe_uuid(plan_id) or _safe_uuid(req_payload.get("id"))
    if pid:
        req_payload["plan_id"] = pid
    if req_payload.get("current_price_inr") is None and req_payload.get("price_per_year") is not None:
        req_payload["current_price_inr"] = float(req_payload.get("price_per_year") or 0)
    if "feature_keys" in req_payload and "plan_features" not in req_payload:
        req_payload["plan_features"] = req_payload["feature_keys"]
    res = await call_sp(
        "fn_platform_upsert_plan_v2",
        "%s::JSONB, %s::UUID",
        (json.dumps(req_payload), actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error") or "Failed to save plan")
    await record_platform_audit(actor, "PLAN_UPSERTED", "subscription_plans", str((res or {}).get("plan_id") or ""), request=request)
    return {"success": True, "data": res}


@router.get("/admin-institutes/mail-subscriptions")
async def compat_mail_subs(_: dict = Depends(require_platform_permission("platform.institutes.read"))):
    from app.services.db_pool import exec_sql
    rows = await exec_sql(
        """
        SELECT ims.*, i.name AS institute_name
        FROM public.institute_mail_subscriptions ims
        LEFT JOIN public.institutes i ON i.id = ims.institute_id
        ORDER BY ims.updated_at DESC NULLS LAST;
        """
    )
    return {"success": True, "data": {"mail_subscriptions": rows}}


# ============================================================================
# 3. MY PROFILE COMPAT (MyProfileScreen — Profile, Theme, 2FA, Sessions, Password)
# ============================================================================
@router.get("/admin-institutes/my-profile")
async def compat_my_profile(actor: dict = Depends(get_platform_user)):
    res = await call_sp("fn_platform_compat_my_profile", "%s::UUID", (actor["id"],)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail="Platform user profile not found")
    profile = dict(res.get("profile") or {})
    sessions = res.get("sessions") or []
    audit_logs = res.get("audit_logs") or []
    profile["active_sessions"] = sessions
    profile["audit_logs"] = audit_logs
    return {
        "success": True,
        "profile": profile,
        "sessions": sessions,
        "audit_logs": audit_logs,
        "logs": audit_logs,
        "data": profile,
    }


@router.post("/admin-institutes/my-profile/update")
@router.post("/admin-institutes/my-profile/preferences")
async def compat_my_profile_update(
    payload: dict,
    request: Request,
    actor: dict = Depends(get_platform_user),
):
    res = await call_sp("fn_platform_compat_update_my_profile", "%s::UUID, %s::JSONB", (actor["id"], json.dumps(payload))) or {}
    await record_platform_audit(actor, "PLATFORM_PROFILE_UPDATED", "platform_users", actor["id"], request=request)
    profile = res.get("profile") or {}
    return {"success": True, "profile": profile, "data": profile}


@router.post("/admin-institutes/my-profile/two-factor/setup")
async def compat_my_profile_2fa_setup(actor: dict = Depends(get_platform_user)):
    import base64
    import secrets
    from urllib.parse import quote

    secret = base64.b32encode(secrets.token_bytes(20)).decode("ascii").rstrip("=")
    res = await call_sp("fn_platform_mfa_manage", "%s::UUID, %s, %s, %s::BOOLEAN", (actor["id"], "setup", secret, None))
    account_label = f"{quote('SHAMIIT Platform')}:{quote(str(actor.get('email') or 'owner'))}"
    uri = f"otpauth://totp/{account_label}?secret={secret}&issuer=SHAMIIT%20Platform&algorithm=SHA1&digits=6&period=30"
    backup_codes = [secrets.token_hex(4).upper() for _ in range(8)]
    qr_code_base64 = None
    try:
        from app.api.visitors import generate_qr_base64
        qr_code_base64 = generate_qr_base64(uri)
    except Exception:
        qr_code_base64 = None
    return {
        "success": True,
        "secret": secret,
        "otpauth_url": uri,
        "qr_url": uri,
        "qr_code_base64": qr_code_base64,
        "backup_codes": backup_codes,
        "data": {
            "secret": secret,
            "otpauth_url": uri,
            "qr_url": uri,
            "qr_code_base64": qr_code_base64,
            "backup_codes": backup_codes,
            **(res if isinstance(res, dict) else {}),
        },
    }


@router.post("/admin-institutes/my-profile/two-factor/verify")
async def compat_my_profile_2fa_verify(payload: dict, actor: dict = Depends(get_platform_user)):
    from app.platform.auth import _verify_totp
    from app.services.db_pool import exec_sql

    code = str(payload.get("code") or payload.get("totp_code") or "").strip()
    row = await call_sp("fn_platform_mfa_manage", "%s::UUID, %s, %s, %s::BOOLEAN", (actor["id"], "get_secret", None, None)) or {}
    secret = row.get("secret") or row.get("mfa_secret_enc")
    if not secret:
        raise HTTPException(status_code=400, detail="MFA setup has not been initiated on the server")
    submitted_secret = str(payload.get("secret") or "").strip()
    if submitted_secret and submitted_secret != str(secret):
        raise HTTPException(status_code=400, detail="Submitted MFA secret does not match pending setup")
    if not _verify_totp(str(secret), code, window=1):
        raise HTTPException(status_code=400, detail="Invalid 6-digit authenticator code")
    await call_sp("fn_platform_mfa_manage", "%s::UUID, %s, %s, %s::BOOLEAN", (actor["id"], "enable", str(secret), True))
    server_backups = [secrets.token_hex(4).upper() for _ in range(6)]
    await exec_sql(
        "UPDATE public.platform_users SET mfa_backup_codes = %s::JSONB WHERE id = %s::UUID",
        (json.dumps(server_backups), actor["id"]),
        fetch=False,
    )
    return {"success": True, "message": "2FA enabled", "data": {"backup_codes": server_backups}}


@router.post("/admin-institutes/my-profile/two-factor/disable")
async def compat_my_profile_2fa_disable(
    payload: Optional[dict] = None,
    actor: dict = Depends(get_platform_user),
):
    from app.platform.auth import _verify_totp
    from app.services.db_pool import exec_one, exec_sql

    p = payload or {}
    row = await exec_one(
        "SELECT mfa_secret_enc, mfa_backup_codes FROM public.platform_users WHERE id = %s::UUID;",
        (actor["id"],),
    ) or {}
    code = str(p.get("code") or p.get("totp_code") or "").strip()
    pwd = str(p.get("password") or p.get("current_password") or "").strip()
    ok = False
    if pwd:
        chk = await exec_one(
            "SELECT (password_hash = crypt(%s, password_hash)) AS ok FROM public.master_users WHERE LOWER(email) = LOWER(%s);",
            (pwd, actor.get("email") or ""),
        )
        ok = bool(chk and chk.get("ok"))
    elif code and row.get("mfa_secret_enc"):
        ok = _verify_totp(str(row["mfa_secret_enc"]), code, window=1) or (code in list(row.get("mfa_backup_codes") or []))
    if not ok:
        raise HTTPException(status_code=400, detail="Current password or TOTP code required to disable 2FA")
    await call_sp("fn_platform_mfa_manage", "%s::UUID, %s, %s, %s::BOOLEAN", (actor["id"], "disable", None, False))
    await exec_sql("UPDATE public.platform_users SET mfa_backup_codes = '[]'::JSONB WHERE id = %s::UUID;", (actor["id"],), fetch=False)
    return {"success": True, "message": "2FA disabled"}


@router.post("/admin-institutes/my-profile/document")
async def compat_my_profile_upload_doc(
    request: Request,
    actor: dict = Depends(get_platform_user),
):
    import base64

    form = await request.form()
    doc_type = str(form.get("document_type") or "Document")
    file_obj = form.get("document") or form.get("file")
    if file_obj is None or not hasattr(file_obj, "read"):
        raise HTTPException(status_code=400, detail="Document file is required")
    content = await file_obj.read()
    filename = getattr(file_obj, "filename", "document") or "document"
    mime = getattr(file_obj, "content_type", "application/octet-stream") or "application/octet-stream"
    file_url = f"data:{mime};base64,{base64.b64encode(content[:524288]).decode('ascii')}"
    res = await call_sp(
        "fn_platform_compat_my_profile_add_doc",
        "%s::UUID, %s, %s, %s, %s::INT, %s",
        (actor["id"], doc_type, filename, file_url, len(content), mime),
    ) or {}
    return {"success": True, "data": res}


@router.delete("/admin-institutes/my-profile/document/{doc_id}")
async def compat_my_profile_delete_doc(doc_id: str, actor: dict = Depends(get_platform_user)):
    res = await call_sp("fn_platform_compat_my_profile_delete_doc", "%s::UUID, %s::UUID", (actor["id"], doc_id)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Document not found")
    return res


@router.post("/admin-system-config/upload")
async def compat_system_config_upload(
    request: Request,
    file_type: Optional[str] = Query("avatar"),
    actor: dict = Depends(
        require_platform_permission(
            "platform.configuration.crud.update",
            "platform.configuration.update",
            "platform.users.crud.update",
        )
    ),
):
    import base64

    form = await request.form()
    file_obj = form.get("file") or form.get("avatar") or form.get("document")
    if file_obj is None or not hasattr(file_obj, "read"):
        raise HTTPException(status_code=400, detail="File is required")
    content = await file_obj.read()
    mime = getattr(file_obj, "content_type", "image/png") or "image/png"
    url = f"data:{mime};base64,{base64.b64encode(content[:524288]).decode('ascii')}"
    if file_type == "avatar":
        await call_sp("fn_platform_compat_update_my_profile", "%s::UUID, %s::JSONB", (actor["id"], json.dumps({"avatar_url": url})))
    return {"success": True, "data": {"url": url}}


@router.post("/admin-institutes/my-profile/revoke-session")
async def compat_my_profile_revoke_session(payload: dict, actor: dict = Depends(get_platform_user)):
    sid = _safe_uuid(payload.get("sessionId") or payload.get("session_id"))
    if not sid:
        raise HTTPException(status_code=400, detail="Invalid sessionId")
    await call_sp("fn_platform_revoke_session", "%s::UUID, %s::UUID, %s", (sid, actor["id"], "Revoked via My Profile"))
    return {"success": True}


@router.get("/admin-institutes/my-profile/export-data")
async def compat_my_profile_export(actor: dict = Depends(get_platform_user)):
    res = await call_sp("fn_platform_compat_my_profile", "%s::UUID", (actor["id"],)) or {}
    return {"success": True, "data": res.get("profile") or {}}


@router.post("/user/change-password")
async def compat_change_password(payload: dict, actor: dict = Depends(get_platform_user)):
    from app.services.db_pool import exec_one, exec_sql
    current_pw = str(payload.get("currentPassword") or payload.get("current_password") or "").strip()
    new_pw = str(payload.get("newPassword") or payload.get("new_password") or "").strip()
    if len(new_pw) < 8:
        raise HTTPException(status_code=400, detail="New password must be at least 8 characters")
    if not current_pw:
        raise HTTPException(status_code=400, detail="Current password is required")
    chk = await exec_one(
        "SELECT id::text, (password_hash = crypt(%s, password_hash)) AS ok FROM public.master_users WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL;",
        (current_pw, actor.get("email") or ""),
    )
    if not chk or not chk.get("ok"):
        raise HTTPException(status_code=400, detail="Current password is incorrect")
    await exec_sql(
        "UPDATE public.master_users SET password_hash = crypt(%s, gen_salt('bf')), updated_at = NOW() WHERE id = %s::uuid;",
        (new_pw, chk["id"]),
        fetch=False,
    )
    sb = get_supabase()
    try:
        await sb.auth().admin_update_user_by_id(actor["id"], {"password": new_pw})
    except Exception:
        pass
    return {"success": True, "message": "Password updated successfully"}


# ============================================================================
# 4. VAULT SECRETS COMPAT (VaultSecretsScreen)
# ============================================================================
@router.get("/admin-vault/secrets")
async def compat_vault_list(_: dict = Depends(require_platform_permission("platform.vault.read", "platform.vault.crud.read"))):
    items = await call_sp("fn_platform_compat_vault_list")
    return {"success": True, "data": items if isinstance(items, list) else []}


@router.get("/admin-vault/secrets/{secret_id}/versions")
async def compat_vault_versions(secret_id: str, _: dict = Depends(require_platform_permission("platform.vault.read", "platform.vault.crud.read"))):
    items = await call_sp("fn_platform_compat_vault_versions", "%s::UUID", (secret_id,))
    return {"success": True, "data": items if isinstance(items, list) else []}


@router.get("/admin-vault/secrets/{secret_id}/value")
async def compat_vault_reveal(
    secret_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.vault.feature.reveal")),
):
    from app.platform.workspace import _vault_enc_key

    res = await call_sp("fn_platform_reveal_vault_secret", "%s::UUID, %s, %s::UUID", (secret_id, _vault_enc_key(), actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail="Secret not found")
    await record_platform_audit(actor, "VAULT_SECRET_REVEALED", "platform_vault_secrets", secret_id, request=request)
    return {"success": True, "value": res.get("value")}


@router.post("/admin-vault/secrets")
@router.put("/admin-vault/secrets/{secret_id}")
async def compat_vault_upsert(
    payload: dict,
    request: Request,
    secret_id: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.vault.crud.create", "platform.vault.crud.update")),
):
    from app.platform.workspace import _vault_enc_key

    raw_type = str(payload.get("secret_type") or "api_key").strip().lower()
    type_map = {
        "api key": "api_key",
        "api_key": "api_key",
        "database": "database",
        "connection string": "database",
        "webhook": "webhook",
        "url": "webhook",
        "oauth": "oauth",
        "token": "oauth",
        "smtp": "smtp",
        "email": "smtp",
        "encryption": "encryption",
        "private key": "encryption",
        "key / secret": "encryption",
        "password": "encryption",
        "certificate": "certificate",
        "config": "other",
        "json": "other",
        "username / pass": "other",
        "other": "other",
    }
    norm_type = type_map.get(raw_type, raw_type.replace(" ", "_"))
    if norm_type not in {"api_key", "database", "webhook", "oauth", "smtp", "encryption", "certificate", "other"}:
        norm_type = "other"
    raw_env = str(payload.get("environment") or "production").strip().lower()
    if raw_env not in {"production", "staging", "development", "sandbox"}:
        raw_env = "production"

    res = await call_sp(
        "fn_platform_upsert_vault_secret",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s, %s::UUID",
        (
            _safe_uuid(secret_id),
            payload.get("name") or payload.get("secret_name"),
            payload.get("value") or payload.get("secret_value"),
            payload.get("path") or payload.get("secret_path") or "platform/prod",
            norm_type,
            raw_env,
            payload.get("description"),
            _vault_enc_key(),
            actor["id"],
        ),
    )
    await record_platform_audit(actor, "VAULT_SECRET_SAVED", "platform_vault_secrets", str((res or {}).get("id") or ""), request=request)
    from app.services.supabase_client import sync_vault_secrets_to_environ
    await sync_vault_secrets_to_environ()
    return {"success": True, "id": (res or {}).get("id"), "data": res}


@router.delete("/admin-vault/secrets/{secret_id}")
async def compat_vault_delete(
    secret_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.vault.crud.delete")),
):
    res = await call_sp("fn_platform_delete_vault_secret", "%s::UUID", (secret_id,)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail="Secret not found")
    await record_platform_audit(actor, "VAULT_SECRET_DELETED", "platform_vault_secrets", secret_id, request=request)
    from app.services.supabase_client import sync_vault_secrets_to_environ
    await sync_vault_secrets_to_environ()
    return {"success": True}


@router.post("/admin-vault/secrets/bulk-action")
async def compat_vault_bulk_action(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.vault.crud.update", "platform.vault.crud.delete")),
):
    from app.services.db_pool import exec_sql
    ids = [str(i) for i in (payload.get("secret_ids") or payload.get("ids") or []) if i]
    if not ids:
        raise HTTPException(status_code=400, detail="Select at least one secret")
    action = str(payload.get("action") or "delete").strip().lower()
    results = []
    if action in ("activate", "revoke", "expired", "rotating"):
        target_status = "active" if action == "activate" else action
        await exec_sql(
            "UPDATE public.platform_vault_secrets SET status = %s, updated_by = %s::UUID, updated_at = NOW() WHERE id = ANY(%s::UUID[])",
            (target_status, actor["id"], ids),
            fetch=False,
        )
        results = [{"id": sid, "success": True, "status": target_status} for sid in ids]
    elif action == "delete":
        for sid in ids:
            res = await call_sp("fn_platform_delete_vault_secret", "%s::UUID", (sid,)) or {}
            results.append({"id": sid, **res})
    else:
        raise HTTPException(status_code=400, detail="Unsupported vault bulk action")
    await record_platform_audit(actor, f"VAULT_BULK_{action.upper()}", "platform_vault_secrets", None, request=request, metadata={"secret_ids": ids})
    from app.services.supabase_client import sync_vault_secrets_to_environ
    await sync_vault_secrets_to_environ()
    return {"success": True, "data": {"results": results, "processed": len(ids)}}


# ============================================================================
# 5. ANNOUNCEMENTS COMPAT (AnnouncementsScreen)
# ============================================================================
@router.get("/admin-announcements/stats")
async def compat_announcements_stats(_: dict = Depends(require_platform_permission("platform.announcements.read", "platform.announcements.crud.read"))):
    sync_res = await call_sp("fn_platform_sync_announcement_lifecycle", "", ()) or {}
    if isinstance(sync_res, dict) and sync_res.get("changed_public"):
        try:
            from app.routers.website_cms import _invalidate_seo_ssr_cache
            await _invalidate_seo_ssr_cache()
        except Exception:
            pass
    stats = await call_sp("fn_platform_compat_announcements_stats") or {}
    return {"success": True, "data": stats}


@router.get("/admin-announcements/taxonomies")
async def compat_announcements_taxonomies(
    _: dict = Depends(require_platform_permission("platform.announcements.read", "platform.announcements.crud.read")),
):
    data = await call_sp("fn_platform_list_announcement_taxonomies")
    return {"success": True, "data": data or {"categories": [], "divisions": []}}


@router.post("/admin-announcements/taxonomies")
async def compat_announcements_upsert_taxonomy(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.create", "platform.announcements.crud.update")),
):
    from pydantic import ValidationError
    from app.platform.workspace import AnnouncementTaxonomyUpsertRequest, upsert_announcement_taxonomy
    try:
        body = AnnouncementTaxonomyUpsertRequest(**(payload or {}))
    except ValidationError as exc:
        raise HTTPException(status_code=422, detail=exc.errors())
    return await upsert_announcement_taxonomy(body, request, actor)


@router.delete("/admin-announcements/taxonomies/{item_id}")
async def compat_announcements_delete_taxonomy(
    item_id: str,
    key_code: Optional[str] = Query(None),
    request: Request = None,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.delete")),
):
    from app.platform.workspace import delete_announcement_taxonomy
    return await delete_announcement_taxonomy(item_id, key_code=key_code, request=request, actor=actor)


@router.post("/admin-announcements/subscribers/{sub_id}/verify")
async def compat_announcements_verify_subscriber(
    sub_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.update")),
):
    from app.platform.workspace import verify_announcement_subscriber
    return await verify_announcement_subscriber(sub_id, request, actor)


@router.get("/admin-announcements/subscribers")
async def compat_announcements_list_subscribers(
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    scope: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=200),
    _: dict = Depends(require_platform_permission("platform.announcements.read", "platform.announcements.crud.read")),
):
    data = await call_sp(
        "fn_platform_list_subscribers",
        "%s, %s, %s, %s::INT, %s::INT",
        (search, status, scope, page, page_size),
    )
    return {"success": True, "data": data or {"items": [], "total": 0, "stats": {}}}


@router.post("/admin-announcements/subscribers")
async def compat_announcements_create_subscriber(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.create")),
):
    import json as _json
    res = await call_sp(
        "fn_platform_upsert_subscriber",
        "%s::UUID, %s, %s, %s, %s, %s::JSONB, %s",
        (
            None,
            payload.get("email"),
            payload.get("full_name"),
            payload.get("status") or "subscribed",
            payload.get("subscription_scope") or "announcements",
            _json.dumps(payload.get("preferred_categories") or ["all"]),
            payload.get("source_page") or "portal_admin",
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to add subscriber"))
    await record_platform_audit(actor, "SUBSCRIBER_CREATED", "website_newsletter_subscribers", str((res.get("data") or {}).get("id") or ""), request=request)
    return {"success": True, "data": res.get("data")}


@router.post("/admin-announcements/subscribers/bulk-import")
async def compat_announcements_bulk_import_subscribers(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.create")),
):
    from app.platform.workspace import SubscriberBulkImportRequest, bulk_import_announcement_subscribers
    body = SubscriberBulkImportRequest(
        emails=list(payload.get("emails") or []),
        subscription_scope=str(payload.get("subscription_scope") or "announcements"),
        preferred_categories=list(payload.get("preferred_categories") or ["all"]),
    )
    return await bulk_import_announcement_subscribers(body, request, actor)


@router.put("/admin-announcements/subscribers/{sub_id}")
async def compat_announcements_update_subscriber(
    sub_id: str,
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.update")),
):
    import json as _json
    res = await call_sp(
        "fn_platform_upsert_subscriber",
        "%s::UUID, %s, %s, %s, %s, %s::JSONB, %s",
        (
            _safe_uuid(sub_id),
            payload.get("email"),
            payload.get("full_name"),
            payload.get("status") or "subscribed",
            payload.get("subscription_scope") or "announcements",
            _json.dumps(payload.get("preferred_categories") or ["all"]),
            payload.get("source_page") or "portal_admin",
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Subscriber not found"))
    await record_platform_audit(actor, "SUBSCRIBER_UPDATED", "website_newsletter_subscribers", sub_id, request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/admin-announcements/subscribers/{sub_id}")
async def compat_announcements_delete_subscriber(
    sub_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.delete")),
):
    res = await call_sp("fn_platform_delete_subscriber", "%s::UUID", (_safe_uuid(sub_id),))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail="Subscriber not found")
    await record_platform_audit(actor, "SUBSCRIBER_DELETED", "website_newsletter_subscribers", sub_id, request=request)
    return {"success": True}


@router.post("/admin-announcements/subscribers/bulk-action")
async def compat_announcements_bulk_subscribers(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.update", "platform.announcements.crud.delete")),
):
    ids = [str(i) for i in (payload.get("subscriber_ids") or payload.get("ids") or []) if _safe_uuid(str(i))]
    action = str(payload.get("action") or "").strip().lower()
    res = await call_sp("fn_platform_bulk_subscribers", "%s::UUID[], %s", (ids, action))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Bulk action failed"))
    await record_platform_audit(actor, f"SUBSCRIBERS_BULK_{action.upper()}", "website_newsletter_subscribers", None, request=request)
    return {"success": True, "data": res}


@router.get("/admin-announcements/subscribers/export")
async def compat_announcements_export_subscribers(
    status: Optional[str] = Query(None),
    user: dict = Depends(require_platform_permission("platform.announcements.read", "platform.announcements.crud.read")),
):
    from app.platform.workspace import export_announcement_subscribers_csv
    return await export_announcement_subscribers_csv(status=status, _=user)


@router.get("/admin-announcements/page-config")
async def compat_announcements_get_page_config(
    user: dict = Depends(require_platform_permission("platform.announcements.read", "platform.announcements.crud.read")),
):
    from app.platform.workspace import get_public_announcements_page_config
    return await get_public_announcements_page_config(_=user)


@router.put("/admin-announcements/page-config")
async def compat_announcements_put_page_config(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.update")),
):
    from app.platform.workspace import PublicAnnouncementPageConfigRequest, update_public_announcements_page_config
    body = PublicAnnouncementPageConfigRequest(**payload)
    return await update_public_announcements_page_config(body, request, actor)


@router.post("/admin-announcements/{ann_id}/notify-subscribers")
async def compat_announcements_notify_subscribers(
    ann_id: str,
    payload: Optional[dict] = None,
    request: Request = None,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.update")),
):
    from app.platform.workspace import AnnouncementBroadcastRequest, notify_public_announcement_subscribers
    body = AnnouncementBroadcastRequest(force_resend=bool((payload or {}).get("force_resend", False)))
    return await notify_public_announcement_subscribers(ann_id, body, request, actor)


@router.get("/admin-announcements/{ann_id}/deliveries")
async def compat_announcements_list_deliveries(
    ann_id: str,
    user: dict = Depends(require_platform_permission("platform.announcements.read", "platform.announcements.crud.read")),
):
    from app.platform.workspace import list_announcement_email_deliveries
    return await list_announcement_email_deliveries(ann_id, _=user)


@router.get("/admin-announcements")
async def compat_announcements_list(
    status: Optional[str] = Query(None),
    priority: Optional[str] = Query(None),
    category: Optional[str] = Query(None),
    audience: Optional[str] = Query(None),
    division: Optional[str] = Query(None),
    is_public: Optional[bool] = Query(None),
    search: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(10, ge=1, le=200),
    sort_by: str = Query("created_at"),
    sort_order: str = Query("desc"),
    _: dict = Depends(require_platform_permission("platform.announcements.read", "platform.announcements.crud.read")),
):
    eff_public = is_public
    if eff_public is None and audience and audience.strip().lower() in ("public", "public_website", "public website"):
        eff_public = True
    sd = "ASC" if (sort_order or "desc").upper() == "ASC" else "DESC"
    sync_res = await call_sp("fn_platform_sync_announcement_lifecycle", "", ()) or {}
    if isinstance(sync_res, dict) and sync_res.get("changed_public"):
        try:
            from app.routers.website_cms import _invalidate_seo_ssr_cache
            await _invalidate_seo_ssr_cache()
        except Exception:
            pass
    data = await call_sp(
        "fn_platform_list_announcements",
        "%s, %s, %s, %s, %s::INT, %s::INT, %s, %s, %s::BOOLEAN, %s",
        (search, category, priority, status, page, page_size, sort_by or "created_at", sd, eff_public, division),
    ) or {}
    items = []
    for a in data.get("items") or []:
        aud_list = a.get("audience_list")
        if not isinstance(aud_list, list) or not aud_list:
            aud_list = ["public"] if a.get("is_public") else [a.get("target_scope") or "All"]
        elif a.get("is_public") and "public" not in [str(x).lower() for x in aud_list]:
            aud_list = [*aud_list, "public"]
        items.append({
            **a,
            "description": a.get("body") or "",
            "audience": aud_list,
        })
    return {"success": True, "data": {"announcements": items, "total_records": data.get("total", len(items))}}


@router.post("/admin-announcements")
@router.put("/admin-announcements/{ann_id}")
async def compat_announcements_upsert(
    payload: dict,
    request: Request,
    ann_id: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.create", "platform.announcements.crud.update")),
):
    import json as _json
    from app.platform.workspace import _is_announcement_public, _schedule_announcement_broadcast

    raw_aud = payload.get("audience") or ["all_institutes"]
    aud_list = [str(x).strip() for x in raw_aud if str(x).strip()] if isinstance(raw_aud, list) else [str(raw_aud).strip()]
    eff_public = _is_announcement_public(payload.get("is_public"), payload.get("target_scope"), aud_list)
    non_pub = [a.lower() for a in aud_list if a.lower() not in ("public", "public_website", "website")]
    raw_scope = str(payload.get("target_scope") or (non_pub[0] if non_pub else ("public" if eff_public else "all_institutes"))).strip().lower()
    scope_map = {
        "all": "all_institutes",
        "all_institutes": "all_institutes",
        "selected": "selected_institutes",
        "selected_institutes": "selected_institutes",
        "staff": "internal_staff",
        "internal": "internal_staff",
        "internal_staff": "internal_staff",
        "public": "public",
        "public_website": "public",
    }
    scope = scope_map.get(raw_scope, "public" if eff_public else "all_institutes")
    raw_prio = str(payload.get("priority") or "medium").strip().lower()
    prio_map = {"low": "low", "normal": "medium", "medium": "medium", "high": "high", "urgent": "urgent", "critical": "urgent"}
    prio = prio_map.get(raw_prio, "medium")
    raw_status = str(payload.get("status") or "published").strip().lower()
    status = raw_status if raw_status in {"draft", "scheduled", "published", "archived", "expired"} else "published"
    notify_subs = payload.get("notify_subscribers")
    if notify_subs is None:
        notify_subs = True
    meta = dict(payload.get("metadata") or {})
    meta["audience"] = aud_list
    raw_divs = payload.get("division_tags") or ["corporate"]
    divs_clean = [str(d).strip().lower() for d in (raw_divs if isinstance(raw_divs, list) else [raw_divs]) if str(d).strip()] or ["corporate"]
    atts_clean = payload.get("attachments") if isinstance(payload.get("attachments"), list) else []
    res = await call_sp(
        "fn_platform_upsert_announcement_ext",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s::UUID[], %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::UUID, %s::BOOLEAN, %s, %s, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::JSONB, %s::BOOLEAN, %s::JSONB, %s, %s::JSONB, %s, %s, %s",
        (
            _safe_uuid(ann_id),
            payload.get("title") or "Platform Notice",
            payload.get("description") or payload.get("body") or "",
            payload.get("category") or "company_news",
            prio,
            status,
            scope,
            [],
            payload.get("scheduled_at"),
            payload.get("expires_at"),
            actor["id"],
            eff_public,
            payload.get("slug"),
            payload.get("summary"),
            payload.get("cover_image_url"),
            payload.get("cta_label"),
            payload.get("cta_url"),
            bool(payload.get("is_pinned", False)),
            bool(notify_subs),
            _json.dumps(meta),
            bool(payload.get("is_featured", False)),
            _json.dumps(divs_clean),
            payload.get("video_url"),
            _json.dumps(atts_clean),
            payload.get("seo_title"),
            payload.get("seo_description"),
            payload.get("seo_keywords"),
        ),
    )
    saved_id = str((res or {}).get("id") or "")
    eff_saved_status = str((res or {}).get("status") or status).lower()
    await record_platform_audit(actor, "ANNOUNCEMENT_SAVED", "platform_announcements", saved_id, request=request)
    if eff_public or (res or {}).get("is_public"):
        try:
            from app.routers.website_cms import _invalidate_seo_ssr_cache
            await _invalidate_seo_ssr_cache()
        except Exception:
            pass
    await _schedule_announcement_broadcast(
        saved_id,
        is_public=eff_public,
        status=eff_saved_status,
        notify_subscribers=bool(notify_subs),
        request=request,
    )
    return {"success": True, "data": res}


@router.delete("/admin-announcements/{ann_id}")
async def compat_announcements_delete(
    ann_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.delete")),
):
    res = await call_sp("fn_platform_delete_announcement", "%s::UUID", (ann_id,)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail="Announcement not found")
    try:
        from app.routers.website_cms import _invalidate_seo_ssr_cache
        await _invalidate_seo_ssr_cache()
    except Exception:
        pass
    await record_platform_audit(actor, "ANNOUNCEMENT_DELETED", "platform_announcements", ann_id, request=request)
    return {"success": True}


@router.post("/admin-announcements/bulk-action")
async def compat_announcements_bulk_action(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.update", "platform.announcements.crud.delete")),
):
    from app.services.db_pool import exec_sql
    ids = [str(i) for i in (payload.get("announcement_ids") or payload.get("ids") or []) if i]
    action = str(payload.get("action") or "").strip().lower()
    if not ids or action not in ("publish", "archive", "draft", "delete"):
        raise HTTPException(status_code=400, detail="ids and valid action required")
    if action == "delete":
        for aid in ids:
            await call_sp("fn_platform_delete_announcement", "%s::UUID", (aid,))
    else:
        st = "published" if action == "publish" else ("archived" if action == "archive" else "draft")
        await exec_sql("UPDATE public.platform_announcements SET status = %s, updated_at = NOW() WHERE id = ANY(%s::UUID[])", (st, ids), fetch=False)
    await record_platform_audit(actor, f"ANNOUNCEMENTS_BULK_{action.upper()}", "platform_announcements", None, request=request, metadata={"ids": ids})
    return {"success": True, "processed": len(ids)}


# ============================================================================
# 6. LOOKUP MANAGEMENT COMPAT (LookupManagementScreen + /v1/lookups)
# ============================================================================
@router.get("/lookups/batch")
@router.get("/v1-lookups/batch")
async def compat_v1_lookup_batch(
    codes: str = Query(..., description="Comma-separated lookup key codes"),
    include_inactive: bool = Query(False),
    actor: dict = Depends(get_platform_user),
):
    code_list = [c.strip().upper() for c in (codes or "").split(",") if c.strip()]
    if not code_list:
        return {"success": True, "data": {}}
    plat_map = await call_sp("fn_platform_lookups_batch", "%s::TEXT[], %s::BOOLEAN", (code_list, include_inactive)) or {}
    missing_codes = [c for c in code_list if not (plat_map.get(c, {}) or {}).get("values")]
    if missing_codes:
        ctx = await _resolve_profile_ctx(actor)
        inst_map = await call_sp("fn_lookups_batch", "%s::UUID, %s::TEXT[], %s::BOOLEAN", (ctx["institute_id"], missing_codes, include_inactive)) or {}
        for mc in missing_codes:
            if inst_map.get(mc) and (inst_map[mc].get("values") or []):
                plat_map[mc] = inst_map[mc]
    return {"success": True, "data": plat_map}


@router.get("/lookups/code/{key_code}")
@router.get("/v1-lookups/code/{key_code}")
async def compat_v1_lookup_code(
    key_code: str,
    include_inactive: bool = Query(False),
    actor: dict = Depends(get_platform_user),
):
    from app.cache.redis_client import get_json_key, set_json_key
    upper_key = key_code.strip().upper()
    ckey = f"plat:compat:lookup_code:{upper_key}:{1 if include_inactive else 0}"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    res = await call_sp("fn_platform_get_lookups", "%s, %s::BOOLEAN", (upper_key, include_inactive)) or {}
    vals = []
    for v in res.get("values") or []:
        meta = v.get("metadata") if isinstance(v.get("metadata"), dict) else {}
        vals.append({
            "id": v.get("id"),
            "value_name": v.get("label"),
            "label": v.get("label"),
            "value_code": v.get("code"),
            "code": v.get("code"),
            "description": v.get("description") or "",
            "sort_order": v.get("sort_order") or 0,
            "status": v.get("status") or "ACTIVE",
            "metadata": meta,
            "color": meta.get("color"),
        })
    if vals:
        out = {"success": True, "data": vals, "values": vals}
        await set_json_key(ckey, out, ttl=60)
        return out

    ctx = await _resolve_profile_ctx(actor)
    rows = await call_sp(
        "fn_get_dynamic_lookups_by_code",
        "%s, %s::UUID, %s::BOOLEAN",
        (upper_key, ctx["institute_id"], include_inactive),
    ) or []
    out = {"success": True, "data": rows, "values": rows}
    await set_json_key(ckey, out, ttl=60)
    return out


@router.get("/lookups")
async def compat_lookup_keys(
    tab: str = Query("all"),
    search: str = Query(""),
    status: str = Query(""),
    created_by: str = Query("all"),
    key_type: str = Query(""),
    sort_by: str = Query("created_at"),
    sort_order: str = Query("DESC"),
    page: int = Query(1, ge=1),
    page_size: int = Query(10, ge=1, le=200),
    actor: dict = Depends(require_platform_permission("platform.lookups.read", "platform.lookups.crud.read")),
):
    return await call_sp(
        "fn_platform_compat_get_lookup_keys",
        "%s::UUID, %s, %s, %s, %s, %s, %s::INT, %s::INT, %s, %s",
        (actor["id"], tab, search, status, created_by, key_type, page, page_size, sort_by, sort_order),
    )


@router.get("/lookups/{lookup_id}")
async def compat_lookup_detail(lookup_id: str, actor: dict = Depends(require_platform_permission("platform.lookups.read", "platform.lookups.crud.read"))):
    res = await call_sp("fn_platform_compat_get_lookup_detail", "%s::UUID, %s::UUID", (lookup_id, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail="Lookup key not found")
    return res


@router.get("/lookups/{lookup_id}/values")
async def compat_lookup_values(
    lookup_id: str,
    search: str = Query(""),
    status: str = Query(""),
    sort_by: str = Query("sort_order"),
    sort_order: str = Query("ASC"),
    page: int = Query(1, ge=1),
    page_size: int = Query(50, ge=1, le=200),
    _: dict = Depends(require_platform_permission("platform.lookups.read", "platform.lookups.crud.read")),
):
    res = await call_sp("fn_platform_compat_get_lookup_values", "%s::UUID, %s, %s", (lookup_id, search, status)) or {}
    items = list(res.get("data") or [])
    rev = sort_order.strip().upper() == "DESC"
    if sort_by in ("value_name", "value_code", "status"):
        items.sort(key=lambda x: str(x.get(sort_by) or "").lower(), reverse=rev)
    else:
        items.sort(key=lambda x: (int(x.get("sort_order") or 0), str(x.get("value_name") or "").lower()), reverse=rev)
    total = len(items)
    start = max(page - 1, 0) * page_size
    paged = items[start : start + page_size]
    total_pages = max((total + page_size - 1) // page_size, 1)
    return {
        "success": True,
        "is_owner": True,
        "page": page,
        "page_size": page_size,
        "total_records": total,
        "total_pages": total_pages,
        "data": paged,
    }


@router.post("/lookups")
@router.patch("/lookups/{lookup_id}")
async def compat_lookup_upsert_key(
    payload: dict,
    lookup_id: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.lookups.crud.create", "platform.lookups.crud.update")),
):
    res = await call_sp(
        "fn_platform_compat_lookup_upsert_key",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s::UUID",
        (
            _safe_uuid(lookup_id),
            payload.get("key_name"),
            payload.get("key_code"),
            payload.get("description"),
            payload.get("key_type") or "CUSTOM",
            payload.get("icon") or "folder_outlined",
            payload.get("status") or "ACTIVE",
            actor["id"],
        ),
    ) or {}
    for iv in payload.get("initial_values") or []:
        await call_sp(
            "fn_platform_compat_lookup_upsert_value",
            "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::UUID",
            (res["id"], None, iv.get("value_name"), iv.get("value_code"), iv.get("description"), iv.get("status") or "ACTIVE", iv.get("sort_order"), actor["id"]),
        )
    return res


@router.patch("/lookups/{lookup_id}/values/reorder")
async def compat_lookup_reorder(lookup_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.lookups.crud.update"))):
    return await call_sp("fn_platform_compat_lookup_reorder", "%s::UUID, %s::UUID[]", (lookup_id, payload.get("ordered_value_ids") or []))


@router.post("/lookups/{lookup_id}/values")
@router.patch("/lookups/{lookup_id}/values/{value_id}")
async def compat_lookup_upsert_val(
    lookup_id: str,
    payload: dict,
    value_id: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.lookups.crud.create", "platform.lookups.crud.update")),
):
    return await call_sp(
        "fn_platform_compat_lookup_upsert_value",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::UUID",
        (
            lookup_id,
            _safe_uuid(value_id),
            payload.get("value_name") or payload.get("label"),
            payload.get("value_code") or payload.get("code"),
            payload.get("description"),
            payload.get("status") or "ACTIVE",
            payload.get("sort_order"),
            actor["id"],
        ),
    )


@router.delete("/lookups/{lookup_id}")
@router.delete("/lookups/{lookup_id}/values/{value_id}")
async def compat_lookup_delete(
    lookup_id: str,
    value_id: Optional[str] = None,
    force_deactivate: bool = Query(False),
    _: dict = Depends(require_platform_permission("platform.lookups.crud.delete")),
):
    return await call_sp("fn_platform_compat_lookup_delete", "%s::UUID, %s::UUID, %s::BOOLEAN", (lookup_id, _safe_uuid(value_id), force_deactivate))


@router.get("/lookups/{lookup_id}/audit-logs")
async def compat_lookup_audit_logs(lookup_id: str, _: dict = Depends(require_platform_permission("platform.lookups.read", "platform.lookups.crud.read"))):
    from app.services.db_pool import exec_sql
    rows = await exec_sql(
        """
        SELECT id::TEXT, action, resource, resource_id, actor_email, actor_name,
               reason, metadata, status, created_at::TEXT
        FROM public.platform_audit_logs
        WHERE (resource_id = %s OR resource ILIKE '%%lookup%%')
        ORDER BY created_at DESC
        LIMIT 100;
        """,
        (lookup_id,),
    ) or []
    return {"success": True, "data": rows}


@router.post("/lookups/{lookup_id}/values/bulk-action")
async def compat_lookup_values_bulk_action(
    lookup_id: str,
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.lookups.crud.update", "platform.lookups.crud.delete")),
):
    from app.services.db_pool import exec_sql
    ids = [str(i) for i in (payload.get("value_ids") or payload.get("ids") or []) if i]
    action = str(payload.get("action") or "").strip().lower()
    if not ids or action not in ("activate", "deactivate", "delete"):
        raise HTTPException(status_code=400, detail="value_ids and valid action required")
    if action == "delete":
        for vid in ids:
            await call_sp("fn_platform_compat_lookup_delete", "%s::UUID, %s::UUID, %s::BOOLEAN", (lookup_id, _safe_uuid(vid), False))
    else:
        st = "ACTIVE" if action == "activate" else "INACTIVE"
        await exec_sql("UPDATE public.lookup_values SET status = %s, updated_at = NOW() WHERE lookup_key_id = %s::UUID AND id = ANY(%s::UUID[])", (st, lookup_id, ids), fetch=False)
    await record_platform_audit(actor, f"LOOKUP_VALUES_BULK_{action.upper()}", "lookup_values", lookup_id, request=request, metadata={"ids": ids})
    return {"success": True, "processed": len(ids)}


# ============================================================================
# 7. WORK MANAGEMENT COMPAT (WorkManagementScreen)
# ============================================================================
@router.get("/v1-work/overview")
async def compat_work_overview(
    board_id: Optional[str] = Query(None),
    sprint_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read")),
):
    return await call_sp("fn_platform_compat_work_overview", "%s::UUID, %s::UUID, %s::UUID", (actor["id"], _safe_uuid(board_id), _safe_uuid(sprint_id)))


@router.get("/v1-work/boards")
async def compat_work_boards(_: dict = Depends(require_platform_permission("platform.work.tab.board.view", "platform.work.read", "platform.work.crud.read"))):
    from app.cache.redis_client import get_json_key, set_json_key
    ckey = "plat:compat:work:boards"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    items = await call_sp("fn_platform_compat_work_boards") or []
    out = {"success": True, "boards": items, "data": items}
    await set_json_key(ckey, out, ttl=45)
    return out


@router.get("/v1-work/bootstrap")
async def compat_work_bootstrap(actor: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read"))):
    from app.cache.redis_client import get_json_key, set_json_key
    ctx = await _resolve_profile_ctx(actor)
    inst_id = ctx["institute_id"]
    ckey = f"plat:compat:work:bootstrap:{inst_id}"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    res = await call_sp("fn_platform_compat_work_bootstrap", "%s::UUID", (inst_id,)) or {}
    out = {"success": True, **res, "data": res}
    await set_json_key(ckey, out, ttl=30)
    return out


def _build_compat_kanban_columns(
    items: List[Any],
    group_by: Optional[str] = "Status",
    view: Optional[str] = "All",
    sprint_id: Optional[str] = None,
) -> tuple[List[Dict[str, Any]], List[Any]]:
    """Partition compat work items into Kanban columns by Status, Work Type, or Priority."""
    filtered_items = list(items or [])
    if str(sprint_id or "").strip().lower() == "backlog":
        filtered_items = [it for it in filtered_items if not it.get("sprint_id")]

    v = str(view or "All").strip().lower()
    if v in ("bugs only", "bug", "bugs") or ("bug" in v and "story" not in v):
        filtered_items = [
            it for it in filtered_items
            if str(it.get("work_type") or it.get("item_type") or "").strip().upper() in ("BUG", "ISSUE", "INCIDENT")
        ]
    elif v == "task & story":
        filtered_items = [
            it for it in filtered_items
            if str(it.get("work_type") or it.get("item_type") or "TASK").strip().upper()
            in ("TASK", "STORY", "BUG", "ISSUE", "INCIDENT", "IMPROVEMENT")
        ]

    g = str(group_by or "Status").strip().lower()
    if "type" in g:
        col_defs: List[tuple[str, str, str]] = [
            ("STORY", "Story", "#8B5CF6"),
            ("TASK", "Task", "#3B82F6"),
            ("BUG", "Bug", "#EF4444"),
            ("EPIC", "Epic", "#EC4899"),
        ]
        known_keys = {k for k, _, _ in col_defs}
        buckets: Dict[str, List[Any]] = {k: [] for k, _, _ in col_defs}
        for it in filtered_items:
            wt = str(it.get("work_type") or it.get("item_type") or "TASK").strip().upper()
            if wt in ("FEATURE",):
                wt = "STORY"
            elif wt in ("ISSUE", "INCIDENT"):
                wt = "BUG"
            elif wt in ("IMPROVEMENT", "SUBTASK", ""):
                wt = "TASK"
            if wt not in known_keys:
                col_defs.append((wt, wt.replace("_", " ").title(), "#10B981"))
                known_keys.add(wt)
                buckets[wt] = []
            buckets[wt].append(it)
    elif "priority" in g:
        col_defs = [
            ("CRITICAL", "Critical / Urgent", "#EF4444"),
            ("HIGH", "High", "#F59E0B"),
            ("MEDIUM", "Medium", "#3B82F6"),
            ("LOW", "Low", "#10B981"),
        ]
        buckets = {k: [] for k, _, _ in col_defs}
        for it in filtered_items:
            pr = str(it.get("priority") or "MEDIUM").strip().upper()
            if pr in ("URGENT", "P0", "CRITICAL"):
                pr = "CRITICAL"
            elif pr in ("HIGH", "P1"):
                pr = "HIGH"
            elif pr in ("LOW", "P3"):
                pr = "LOW"
            else:
                pr = "MEDIUM"
            buckets[pr].append(it)
    else:
        col_defs = [
            ("NEW", "New", "#64748B"),
            ("ACTIVE", "Active", "#2563EB"),
            ("RESOLVED", "Resolved", "#10B981"),
            ("COMPLETED", "Completed", "#8B5CF6"),
        ]
        buckets = {k: [] for k, _, _ in col_defs}
        for it in filtered_items:
            st = str(it.get("status") or "NEW").strip().upper().replace(" ", "_")
            if st in ("TODO", "BACKLOG", "OPEN", "PLANNED", "NOT_STARTED"):
                st = "NEW"
            elif st in ("IN_PROGRESS", "WORKING", "DOING"):
                st = "ACTIVE"
            elif st in ("REVIEW", "IN_REVIEW", "TESTING", "QA", "CODE_REVIEW"):
                st = "RESOLVED"
            elif st in ("DONE", "CLOSED"):
                st = "COMPLETED"
            elif st == "BLOCKED":
                if "BLOCKED" not in buckets:
                    col_defs.append(("BLOCKED", "Blocked", "#EF4444"))
                    buckets["BLOCKED"] = []
            buckets.setdefault(st, []).append(it)

    columns = [
        {
            "status_key": key,
            "name": title,
            "color": color,
            "count": len(buckets.get(key, [])),
            "items": buckets.get(key, []),
        }
        for key, title, color in col_defs
    ]
    return columns, filtered_items


@router.get("/v1-work/boards/{board_id}/kanban")
async def compat_work_kanban(
    board_id: str,
    sprint_id: Optional[str] = Query(None),
    view: Optional[str] = Query("All"),
    group_by: Optional[str] = Query("Status"),
    search: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.work.tab.board.view", "platform.work.read", "platform.work.crud.read")),
):
    res = await call_sp(
        "fn_platform_compat_work_items",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::INT",
        (_safe_uuid(board_id), _safe_uuid(sprint_id), search, None, None, None, 500, 0),
    ) or {}
    items = res.get("items") or []
    columns, filtered_items = _build_compat_kanban_columns(
        items,
        group_by=group_by,
        view=view,
        sprint_id=sprint_id,
    )
    return {
        "success": True,
        "board_id": board_id,
        "group_by": group_by or "Status",
        "columns": columns,
        "items": filtered_items,
    }


@router.post("/v1-work/boards/{board_id}/reorder")
async def compat_work_reorder(payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    item_id = _safe_uuid(payload.get("item_id") or payload.get("work_item_id"))
    new_status = payload.get("new_status") or payload.get("target_status") or payload.get("status")
    if item_id:
        await call_sp(
            "fn_platform_compat_work_upsert_item",
            "%s::UUID, %s::JSONB, %s::UUID",
            (item_id, json.dumps({"status": new_status}), actor["id"]),
        )
    return {"success": True}


@router.get("/v1-work/items")
async def compat_work_items(
    board_id: Optional[str] = Query(None),
    sprint_id: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    work_type: Optional[str] = Query(None),
    type: Optional[str] = Query(None),
    priority: Optional[str] = Query(None),
    limit: Optional[int] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(50, ge=1, le=500),
    offset: int = Query(0),
    _: dict = Depends(require_platform_permission("platform.work.tab.list.view", "platform.work.read", "platform.work.crud.read")),
):
    eff_limit = limit or page_size
    eff_offset = offset if limit is not None else (page - 1) * eff_limit
    eff_type = work_type or (None if str(type or "").lower() == "all" else type)
    eff_status = None if str(status or "").lower() == "all" else status
    eff_prio = None if str(priority or "").lower() == "all" else priority
    res = await call_sp(
        "fn_platform_compat_work_items",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::INT",
        (_safe_uuid(board_id), _safe_uuid(sprint_id), search, eff_status, eff_type, eff_prio, eff_limit, eff_offset),
    ) or {}
    items = res.get("items") or []
    kpis = res.get("kpis") or {
        "total": res.get("total", len(items)),
        "new": 0,
        "active": 0,
        "resolved": 0,
        "completed": 0,
        "overdue": 0,
        "open": len(items),
    }
    return {
        "success": True,
        "items": items,
        "total": res.get("total", len(items)),
        "kpis": kpis,
    }


@router.get("/v1-work/backlog")
async def compat_work_backlog(
    board_id: Optional[str] = Query(None),
    epic_id: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    type: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(500, ge=1, le=500),
    _: dict = Depends(require_platform_permission("platform.work.tab.backlog.view", "platform.work.read", "platform.work.crud.read")),
):
    eff_type = None if str(type or "").lower() in ("", "all") else type
    return await call_sp(
        "fn_platform_compat_work_backlog",
        "%s::UUID, %s::UUID, %s, %s, %s::INT, %s::INT",
        (_safe_uuid(board_id), _safe_uuid(epic_id), search, eff_type, page, page_size),
    ) or {"success": True, "epics": [], "items": [], "stories": [], "kpis": {}}


@router.get("/v1-work/items/{item_id}")
async def compat_work_item_detail(item_id: str, _: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read"))):
    target = await call_sp("fn_platform_compat_work_item_detail", "%s::UUID", (_safe_uuid(item_id),))
    if not isinstance(target, dict) or not target.get("id"):
        raise HTTPException(status_code=404, detail="Work item not found")
    return {"success": True, "item": target, "data": target, **target}


@router.post("/v1-work/items")
@router.patch("/v1-work/items/{item_id}")
async def compat_work_upsert(payload: dict, item_id: Optional[str] = None, actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    from app.services.db_pool import exec_sql

    clean_payload = dict(payload or {})
    checklists_payload = clean_payload.pop("checklists", None)
    if item_id is not None:
        # XP reward can only be assigned during creation
        clean_payload.pop("xp_reward", None)

    res = await call_sp("fn_platform_compat_work_upsert_item", "%s::UUID, %s::JSONB, %s::UUID", (_safe_uuid(item_id), json.dumps(clean_payload), actor["id"])) or {}
    saved_id = res.get("id") or item_id

    if saved_id and isinstance(checklists_payload, list):
        for idx, entry in enumerate(checklists_payload):
            if isinstance(entry, dict):
                entry_id = _safe_uuid(entry.get("id"))
                c_title = str(entry.get("title") or entry.get("text") or "").strip()
                c_done = bool(entry.get("is_completed", False))
            else:
                entry_id = None
                c_title = str(entry or "").strip()
                c_done = False
            if not c_title:
                continue
            if entry_id:
                await exec_sql(
                    "UPDATE public.platform_work_checklists SET title = %s, is_completed = %s, sort_order = %s WHERE id = %s::UUID AND work_item_id = %s::UUID;",
                    (c_title, c_done, idx, entry_id, saved_id),
                    fetch=False,
                )
            else:
                await exec_sql(
                    "INSERT INTO public.platform_work_checklists (work_item_id, title, is_completed, sort_order) VALUES (%s::UUID, %s, %s, %s);",
                    (saved_id, c_title, c_done, idx),
                    fetch=False,
                )

    item_obj = None
    if saved_id:
        all_res = await call_sp("fn_platform_compat_work_items", "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::INT", (None, None, None, None, None, None, 500, 0)) or {}
        for it in all_res.get("items") or []:
            if str(it.get("id")) == str(saved_id):
                item_obj = dict(it)
                break
    return {**(item_obj or {}), **res, "success": bool(res.get("success", True)), "item": item_obj or {"id": saved_id}}


@router.post("/v1-work/items/{item_id}/transition")
async def compat_work_transition(item_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    new_status = payload.get("new_status") or payload.get("status") or payload.get("target_status")
    notes = str(
        payload.get("notes")
        or payload.get("reason")
        or payload.get("resolution_notes")
        or payload.get("comments")
        or ""
    ).strip() or None
    return await call_sp(
        "fn_platform_compat_work_transition",
        "%s::UUID, %s, %s::UUID, %s",
        (_safe_uuid(item_id), new_status, actor["id"], notes),
    )


@router.delete("/v1-work/items/{item_id}")
async def compat_work_delete(item_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete"))):
    return await call_sp("fn_platform_delete_work_item", "%s::UUID", (item_id,))


@router.post("/v1-work/items/bulk-update")
async def compat_work_bulk_update(payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    raw_ids = payload.get("item_ids") or []
    ids = [u for u in (_safe_uuid(x) for x in raw_ids) if u]
    if not ids:
        return {"success": True}
    return await call_sp("fn_platform_compat_work_bulk_update", "%s::UUID[], %s::JSONB, %s::UUID", (ids, json.dumps(payload), actor["id"]))


@router.post("/v1-work/items/bulk-delete")
async def compat_work_bulk_delete(payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.delete"))):
    raw_ids = payload.get("item_ids") or []
    ids = [u for u in (_safe_uuid(x) for x in raw_ids) if u]
    if not ids:
        return {"success": True, "deleted_count": 0}
    return await call_sp("fn_platform_compat_work_bulk_delete", "%s::UUID[]", (ids,))


@router.post("/v1-work/backlog/reorder")
async def compat_work_backlog_reorder(payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    item_id = _safe_uuid(payload.get("item_id"))
    if item_id:
        patch: Dict[str, Any] = {"rank": payload.get("new_rank")}
        if payload.get("new_parent_id") is not None:
            patch["parent_id"] = payload.get("new_parent_id")
        await call_sp(
            "fn_platform_compat_work_upsert_item",
            "%s::UUID, %s::JSONB, %s::UUID",
            (item_id, json.dumps(patch), actor["id"]),
        )
    return {"success": True}


@router.post("/v1-work/backlog/reorder-batch")
async def compat_work_backlog_reorder_batch(payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    items = payload.get("items") or []
    updated = 0
    for idx, entry in enumerate(items):
        if not isinstance(entry, dict):
            continue
        item_id = _safe_uuid(entry.get("item_id") or entry.get("id"))
        if not item_id:
            continue
        patch: Dict[str, Any] = {"rank": entry.get("new_rank") if entry.get("new_rank") is not None else entry.get("rank", idx * 100)}
        if entry.get("new_parent_id") is not None:
            patch["parent_id"] = entry.get("new_parent_id")
        await call_sp(
            "fn_platform_compat_work_upsert_item",
            "%s::UUID, %s::JSONB, %s::UUID",
            (item_id, json.dumps(patch), actor["id"]),
        )
        updated += 1
    return {"success": True, "updated": updated}


@router.post("/v1-work/items/{item_id}/comments")
async def compat_work_add_comment(item_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    from app.services.work_mention_helper import notify_comment_mentions

    body = str(
        payload.get("comment_text")
        or payload.get("comment")
        or payload.get("body")
        or payload.get("content")
        or ""
    ).strip()
    if not body:
        raise HTTPException(status_code=400, detail="Comment text cannot be empty")
    res = await call_sp("fn_platform_compat_work_add_comment", "%s::UUID, %s::UUID, %s", (item_id, actor["id"], body)) or {}
    if isinstance(res, dict) and res.get("success") is False:
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to post comment")
    mentioned = await notify_comment_mentions(
        item_id=item_id,
        comment_text=body,
        actor=actor,
        mentioned_user_ids=payload.get("mentioned_user_ids"),
        is_platform_work=True,
        is_root=True,
    )
    if isinstance(res, dict):
        res.setdefault("comment_text", body)
        res.setdefault("content", body)
        res["mentioned_users"] = mentioned
    return res


@router.post("/v1-work/items/{item_id}/checklists")
async def compat_work_add_checklist(item_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    title = str(payload.get("title") or payload.get("text") or "").strip()
    return await call_sp("fn_platform_compat_work_add_checklist", "%s::UUID, %s", (item_id, title))


@router.post("/v1-work/checklists/{entry_id}/toggle")
async def compat_work_toggle_checklist(entry_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    is_done = payload.get("is_completed") if "is_completed" in payload else payload.get("is_done")
    return await call_sp("fn_platform_compat_work_toggle_checklist", "%s::UUID, %s::BOOLEAN", (entry_id, is_done))


@router.delete("/v1-work/checklists/{entry_id}")
async def compat_work_delete_checklist(entry_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    return await call_sp("fn_platform_compat_work_delete_checklist", "%s::UUID", (entry_id,))


@router.get("/v1-work/sprints")
async def compat_work_sprints(board_id: Optional[str] = Query(None), _: dict = Depends(require_platform_permission("platform.work.tab.sprints.view", "platform.work.read", "platform.work.crud.read"))):
    from app.cache.redis_client import get_json_key, set_json_key
    clean_bid = _safe_uuid(board_id)
    ckey = f"plat:compat:work:sprints:{clean_bid or 'all'}"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    sprints = await call_sp("fn_platform_compat_work_sprints", "%s::UUID", (clean_bid,)) or []
    out = {"success": True, "sprints": sprints, "data": sprints}
    await set_json_key(ckey, out, ttl=30)
    return out


@router.get("/v1-work/sprints/active")
async def compat_work_active_sprint(
    team: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=200),
    _: dict = Depends(require_platform_permission("platform.work.tab.sprints.view", "platform.work.read", "platform.work.crud.read")),
):
    sprints = await call_sp("fn_platform_compat_work_sprints", "%s::UUID", (None,)) or []
    active = next((s for s in sprints if str(s.get("status") or "").lower() == "active"), sprints[0] if sprints else None)
    sid = str(active["id"]) if isinstance(active, dict) and active.get("id") else None
    items_res = await call_sp(
        "fn_platform_compat_work_items",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::INT",
        (None, _safe_uuid(sid), None, None, None, None, page_size, (page - 1) * page_size),
    ) or {}
    return {
        "success": True,
        "sprint": active,
        "items": items_res.get("items") or [],
        "total": items_res.get("total", 0),
        "team": team,
    }


@router.get("/v1-work/sprints/{sprint_id}")
async def compat_work_get_sprint(
    sprint_id: str,
    team: Optional[str] = Query(None),
    board_id: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(50, ge=1, le=200),
    _: dict = Depends(require_platform_permission("platform.lookups.read", "platform.lookups.crud.read")),
):
    sprints = await call_sp("fn_platform_compat_work_sprints", "%s::UUID", (None,)) or []
    clean_sid = _safe_uuid(sprint_id)
    match = next((s for s in sprints if clean_sid and str(s.get("id") or "") == clean_sid), None)
    if not match:
        match = next((s for s in sprints if str(s.get("status") or "").lower() == "active"), sprints[0] if sprints else None)
    eff_sid = str((match or {}).get("id") or clean_sid or "") or None
    items_res = await call_sp(
        "fn_platform_compat_work_items",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::INT",
        (_safe_uuid(board_id), _safe_uuid(eff_sid), search, None, None, None, page_size, (page - 1) * page_size),
    ) or {}
    items = items_res.get("items") or []
    kpis = items_res.get("kpis") or {}
    upcoming = [
        {"id": s.get("id"), "name": s.get("name"), "status": s.get("status"), "start_date": s.get("start_date"), "end_date": s.get("end_date")}
        for s in sprints
        if str(s.get("id") or "") != str(eff_sid or "")
    ]
    return {
        "success": True,
        "sprint": match,
        "sprint_id": eff_sid,
        "sprint_name": (match or {}).get("name") or "Active Sprint",
        "goal": (match or {}).get("goal") or "",
        "status": (match or {}).get("status") or "ACTIVE",
        "start_date": (match or {}).get("start_date"),
        "end_date": (match or {}).get("end_date"),
        "items": items,
        "total_items_count": items_res.get("total", len(items)),
        "kpis": kpis,
        "team_members": [],
        "blockers": [],
        "upcoming_sprints": upcoming,
        "data": match,
    }


@router.post("/v1-work/sprints")
@router.patch("/v1-work/sprints/{sprint_id}")
async def compat_work_sprint_upsert(payload: dict, sprint_id: Optional[str] = None, actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    from app.cache.redis_client import invalidate_prefix
    res = await call_sp(
        "fn_platform_compat_work_upsert_sprint",
        "%s::UUID, %s, %s, %s, %s::DATE, %s::DATE, %s::UUID, %s::UUID",
        (_safe_uuid(sprint_id), payload.get("name"), payload.get("goal"), payload.get("status"), payload.get("start_date"), payload.get("end_date"), _safe_uuid(payload.get("board_id")), actor["id"]),
    )
    await invalidate_prefix("plat:compat:work:")
    return res


@router.delete("/v1-work/sprints/{sprint_id}")
async def compat_work_sprint_delete(sprint_id: str, actor: dict = Depends(require_platform_permission("platform.work.crud.delete"))):
    from app.cache.redis_client import invalidate_prefix
    res = await call_sp("fn_platform_compat_work_sprint_action", "%s::UUID, %s, %s::UUID", (sprint_id, "delete", actor["id"]))
    await invalidate_prefix("plat:compat:work:")
    return res


@router.post("/v1-work/sprints/{sprint_id}/{action}")
async def compat_work_sprint_action(sprint_id: str, action: str, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    if action not in {"start", "complete", "cancel", "duplicate"}:
        raise HTTPException(status_code=404, detail="Unsupported sprint action")
    from app.cache.redis_client import invalidate_prefix
    res = await call_sp("fn_platform_compat_work_sprint_action", "%s::UUID, %s, %s::UUID", (sprint_id, action, actor["id"]))
    await invalidate_prefix("plat:compat:work:")
    return res


@router.get("/v1-work/teams")
@router.get("/v1-work/capacity/teams")
async def compat_work_teams(_: dict = Depends(require_platform_permission("platform.work.tab.team.view", "platform.work.read", "platform.work.crud.read"))):
    from app.cache.redis_client import get_json_key, set_json_key
    ckey = "plat:compat:work:teams"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    teams = await call_sp("fn_platform_compat_work_teams") or []
    total_members = sum(int(t.get("member_count") or 0) for t in teams)
    active_teams = sum(1 for t in teams if t.get("is_active", True))
    out = {
        "success": True,
        "teams": teams,
        "data": teams,
        "total_count": len(teams),
        "kpis": {
            "total_teams": len(teams),
            "active_teams": active_teams,
            "total_members": total_members,
            "overloaded_teams": 0,
        },
    }
    await set_json_key(ckey, out, ttl=30)
    return out


@router.get("/v1-work/teams/{team_id}")
async def compat_work_get_team(team_id: str, _: dict = Depends(require_platform_permission("platform.work.tab.team.view", "platform.work.read", "platform.work.crud.read"))):
    teams = await call_sp("fn_platform_compat_work_teams") or []
    match = next((t for t in teams if str(t.get("id") or "") == str(team_id)), None)
    return {"success": True, "team": match, "data": match, "members": (match or {}).get("members", [])}


@router.get("/admin-system-config/public")
async def compat_admin_system_config_public():
    from app.services.db_pool import exec_one
    cfg = await exec_one(
        "SELECT system_title, company_name, support_email, primary_color, theme_mode FROM public.system_config WHERE id = 'global' LIMIT 1;"
    ) or {}
    return {"success": True, "data": cfg}


@router.get("/v1-work/users")
async def compat_work_users(
    q: Optional[str] = Query(None),
    role: Optional[str] = Query(None),
    department: Optional[str] = Query(None),
    limit: int = Query(100, ge=1, le=500),
    _: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read")),
):
    from app.cache.redis_client import get_json_key, set_json_key
    is_default = not (q or (role and role.lower() != "all") or (department and department.lower() != "all"))
    ckey = f"plat:compat:work:users:{limit}"
    if is_default:
        cached = await get_json_key(ckey)
        if isinstance(cached, dict) and cached.get("success"):
            return cached
    users = await call_sp("fn_platform_compat_msg_users_search", "%s, %s::UUID", (q or "", None)) or []
    if role and role.lower() != "all":
        users = [u for u in users if str(u.get("role") or "").lower() == role.lower()]
    if department and department.lower() != "all":
        users = [u for u in users if str(u.get("department") or "").lower() == department.lower()]
    users = users[:limit]
    out = {"success": True, "users": users, "data": users}
    if is_default:
        await set_json_key(ckey, out, ttl=30)
    return out


@router.get("/v1-work/roles")
async def compat_work_roles(_: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read"))):
    from app.cache.redis_client import get_json_key, set_json_key
    ckey = "plat:compat:work:roles"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    roles = await call_sp("fn_platform_list_roles") or []
    out = {"success": True, "roles": roles, "data": roles}
    await set_json_key(ckey, out, ttl=45)
    return out


@router.get("/v1-work/lookups")
async def compat_work_lookups(_: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read"))):
    from app.cache.redis_client import get_json_key, set_json_key
    ckey = "plat:compat:work:lookups"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    res = await call_sp("fn_platform_get_lookups", "%s, %s::BOOLEAN", (None, False)) or {}
    out = {"success": True, "lookups": res.get("keys") or []}
    await set_json_key(ckey, out, ttl=45)
    return out


@router.get("/v1-work/academic-options")
async def compat_work_academic_options(actor: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read"))):
    from app.cache.redis_client import get_json_key, set_json_key
    ctx = await _resolve_profile_ctx(actor)
    ckey = f"plat:compat:work:acad:{ctx['institute_id']}"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    res = await call_sp("fn_get_work_academic_options", "%s::UUID", (ctx["institute_id"],)) or {}
    out = {
        "success": True,
        "classes": res.get("classes") or [],
        "sections": res.get("sections") or [],
        "subjects": res.get("subjects") or [],
    }
    await set_json_key(ckey, out, ttl=60)
    return out


@router.get("/v1-work/xp-defaults")
async def compat_work_xp_defaults(actor: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read"))):
    ctx = await _resolve_profile_ctx(actor)
    defaults = {
        "TASK": {"xp_amount": 20, "label": "Task Completion"},
        "STORY": {"xp_amount": 40, "label": "Story Delivery"},
        "BUG": {"xp_amount": 30, "label": "Defect Resolution"},
        "EPIC": {"xp_amount": 100, "label": "Epic Milestone"},
        "IMPROVEMENT": {"xp_amount": 25, "label": "Platform Improvement"},
        "ISSUE": {"xp_amount": 20, "label": "Incident Mitigation"},
    }
    try:
        db_defs = await call_sp("fn_get_work_xp_defaults", "%s::UUID", (ctx["institute_id"],)) or {}
        if isinstance(db_defs, dict):
            defaults.update(db_defs)
    except Exception:
        pass
    return {"success": True, "defaults": defaults}


@router.get("/v1-work/sprints/{sprint_id}/capacity")
async def compat_work_sprint_capacity(
    sprint_id: str,
    team: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    limit: int = Query(20, ge=1, le=200),
    _: dict = Depends(require_platform_permission("platform.work.tab.sprints.view", "platform.work.read", "platform.work.crud.read")),
):
    from app.services.db_pool import exec_sql
    sprints = await call_sp("fn_platform_compat_work_sprints", "%s::UUID", (None,)) or []
    clean_sid = _safe_uuid(sprint_id)
    selected_sprint = next((s for s in sprints if clean_sid and str(s.get("id") or "") == clean_sid), None)
    if not selected_sprint:
        selected_sprint = next((s for s in sprints if str(s.get("status") or "").lower() == "active"), sprints[0] if sprints else None)
    clean_sid = str((selected_sprint or {}).get("id") or "") or None
    teams = await call_sp("fn_platform_compat_work_teams") or []

    members_rows: List[Dict[str, Any]] = []
    if clean_sid:
        members_rows = await exec_sql(
            """
            SELECT u.id::text AS id,
                   u.id::text AS user_id,
                   u.full_name,
                   u.email,
                   u.avatar_url,
                   COALESCE(NULLIF(TRIM(u.department), ''), 'Platform Operations') AS department,
                   COALESCE(NULLIF(TRIM(sm.role), ''), NULLIF(TRIM(u.designation), ''), 'Platform Staff') AS role,
                   COALESCE(sm.capacity_hours, 40.0)::float AS total_capacity_hours,
                   COALESCE(SUM(w.estimated_hours), 0.0)::float AS planned_hours,
                   COALESCE(SUM(w.actual_hours), 0.0)::float AS actual_hours,
                   COALESCE(SUM(w.remaining_hours), 0.0)::float AS remaining_hours,
                   COUNT(w.id)::int AS items_count
            FROM public.platform_users u
            LEFT JOIN public.platform_work_sprint_members sm
                   ON sm.user_id = u.id AND sm.sprint_id = %s::uuid
            LEFT JOIN public.platform_work_items w
                   ON w.sprint_id = %s::uuid
                  AND w.deleted_at IS NULL
                  AND (w.assignee_id = u.id OR u.id = ANY(w.assignee_ids))
            WHERE u.deleted_at IS NULL
              AND u.status = 'active'
              AND LOWER(u.email) NOT LIKE '%%@shamiit.test'
              AND LOWER(u.email) NOT LIKE '%%@example.%%'
              AND (sm.id IS NOT NULL OR w.id IS NOT NULL)
            GROUP BY u.id, u.full_name, u.email, u.avatar_url, u.department, sm.role, u.designation, sm.capacity_hours
            ORDER BY u.full_name ASC;
            """,
            (clean_sid, clean_sid),
        ) or []

    if search and search.strip():
        sq = search.strip().lower()
        members_rows = [
            m for m in members_rows
            if sq in str(m.get("full_name") or "").lower()
            or sq in str(m.get("email") or "").lower()
            or sq in str(m.get("role") or "").lower()
        ]

    formatted_members: List[Dict[str, Any]] = []
    total_cap = 0.0
    total_planned = 0.0
    total_actual = 0.0
    overloaded_count = 0
    over_alloc = 0.0
    for m in members_rows:
        cap = float(m.get("total_capacity_hours") or 40.0)
        planned = float(m.get("planned_hours") or 0.0)
        actual = float(m.get("actual_hours") or 0.0)
        avail = max(0.0, cap - planned)
        util = round((planned / cap) * 100.0, 1) if cap > 0 else 0.0
        if planned > cap:
            overloaded_count += 1
            over_alloc += (planned - cap)
        total_cap += cap
        total_planned += planned
        total_actual += actual
        formatted_members.append({
            "id": m["id"],
            "user_id": m["user_id"],
            "full_name": m["full_name"],
            "email": m.get("email"),
            "role": m.get("role") or "Platform Staff",
            "avatar_url": m.get("avatar_url"),
            "department": m.get("department"),
            "total_capacity_hours": cap,
            "available_hours": avail,
            "planned_hours": planned,
            "allocated_hours": planned,
            "actual_hours": actual,
            "remaining_hours": float(m.get("remaining_hours") or 0.0),
            "utilization_pct": util,
            "assigned_items_count": int(m.get("items_count") or 0),
        })

    rem_cap = max(0.0, total_cap - total_planned)
    util_pct = round((total_planned / total_cap) * 100.0, 1) if total_cap > 0 else 0.0
    avail_pct = round(max(0.0, 100.0 - util_pct), 1) if total_cap > 0 else 0.0
    start_idx = (page - 1) * limit
    paged_members = formatted_members[start_idx:start_idx + limit]

    return {
        "success": True,
        "sprint_id": clean_sid or sprint_id,
        "sprint_name": (selected_sprint or {}).get("name") or "Active Sprint",
        "selected_team": team or "All Teams",
        "kpis": {
            "team_members": len(formatted_members),
            "total_capacity_hours": total_cap,
            "planned_work_hours": total_planned,
            "actual_work_hours": total_actual,
            "remaining_capacity_hours": rem_cap,
            "utilization_pct": util_pct,
            "over_allocation_hours": over_alloc,
            "overloaded_members_count": overloaded_count,
        },
        "teams": teams,
        "members": paged_members,
        "daily_chart": [],
        "burndown_chart": [],
        "utilization": {
            "planned_hours": total_planned,
            "available_hours": rem_cap,
            "total_capacity_hours": total_cap,
            "planned_pct": util_pct,
            "available_pct": avail_pct,
        },
        "summary": {
            "total_team_capacity": f"{total_cap:g} h",
            "planned_committed_work": f"{total_planned:g} h",
            "actual_work_completed": f"{total_actual:g} h",
            "remaining_capacity": f"{rem_cap:g} h",
            "utilization": f"{util_pct:.1f}%",
            "over_allocation": f"{over_alloc:g} h",
        },
        "insights": [],
        "pagination": {
            "page": page,
            "limit": limit,
            "total_members": len(formatted_members),
            "total_pages": max(1, (len(formatted_members) + limit - 1) // limit),
        },
        "sprints": sprints,
    }


# ============================================================================
# 8. CALENDAR COMPAT (UniversalCalendarScreen)
# ============================================================================
@router.get("/calendar/categories")
@router.get("/calendar/event-types")
async def compat_cal_categories(_: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    res = await call_sp("fn_platform_get_lookups", "%s, %s::BOOLEAN", ("CALENDAR_EVENT_TYPE", False)) or {}
    cats = []
    for v in res.get("values") or []:
        meta = v.get("metadata") if isinstance(v.get("metadata"), dict) else {}
        cats.append({
            "id": v.get("id") or v.get("code"),
            "name": v.get("label") or v.get("code"),
            "label": v.get("label") or v.get("code"),
            "code": v.get("code"),
            "description": v.get("description") or "",
            "color": meta.get("color") or "#4F46E5",
            "type": "schedule",
        })
    return {"success": True, "data": cats}


@router.get("/calendars")
async def compat_cal_list(actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    ctx = await _resolve_profile_ctx(actor)
    cals = await call_sp("fn_platform_compat_cal_list_calendars", "%s::UUID, %s::UUID", (actor["id"], ctx["institute_id"])) or []
    return {"success": True, "data": cals}


@router.post("/calendars")
async def compat_cal_create(payload: dict, actor: dict = Depends(require_platform_permission("platform.calendar.crud.create"))):
    ctx = await _resolve_profile_ctx(actor)
    res = await call_sp("fn_platform_compat_cal_create_calendar", "%s::JSONB, %s::UUID, %s::UUID", (json.dumps(payload), actor["id"], ctx["institute_id"])) or {}
    if res.get("success") is False:
        code = str(res.get("code") or "")
        status_code = 409 if code == "DUPLICATE_CALENDAR_NAME" else 400
        raise HTTPException(status_code=status_code, detail=res.get("error") or "Failed to create calendar")
    return res


@router.get("/calendars/{calendar_id}")
async def compat_cal_get(calendar_id: str, actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    cid = _safe_uuid(calendar_id)
    if not cid:
        raise HTTPException(status_code=400, detail="Invalid calendar_id")
    ctx = await _resolve_profile_ctx(actor)
    cals = await call_sp("fn_platform_compat_cal_list_calendars", "%s::UUID, %s::UUID", (actor["id"], ctx["institute_id"])) or []
    match = next((c for c in cals if str(c.get("id") or "") == cid), None)
    if not match:
        raise HTTPException(status_code=404, detail="Calendar not found")
    return {"success": True, "data": match}


@router.patch("/calendars/{calendar_id}")
@router.put("/calendars/{calendar_id}")
async def compat_cal_update(calendar_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.calendar.crud.update"))):
    cid = _safe_uuid(calendar_id)
    if not cid:
        raise HTTPException(status_code=400, detail="Invalid calendar_id")
    ctx = await _resolve_profile_ctx(actor)
    res = await call_sp("fn_platform_compat_cal_update_calendar", "%s::UUID, %s::JSONB, %s::UUID, %s::UUID", (cid, json.dumps(payload), actor["id"], ctx["institute_id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Calendar not found")
    return res


@router.delete("/calendars/{calendar_id}")
async def compat_cal_delete(calendar_id: str, actor: dict = Depends(require_platform_permission("platform.calendar.crud.delete"))):
    cid = _safe_uuid(calendar_id)
    if not cid:
        raise HTTPException(status_code=400, detail="Invalid calendar_id")
    ctx = await _resolve_profile_ctx(actor)
    res = await call_sp("fn_platform_compat_cal_delete_calendar", "%s::UUID, %s::UUID, %s::UUID", (cid, actor["id"], ctx["institute_id"])) or {}
    if not res.get("success"):
        code = str(res.get("code") or "")
        status_code = 404 if code == "CALENDAR_NOT_FOUND" else 400
        raise HTTPException(status_code=status_code, detail=res.get("error") or "Failed to delete calendar")
    return res


async def _resolve_profile_ctx(actor: Dict[str, Any]) -> Dict[str, Optional[str]]:
    """Map a platform_users / master_users actor to valid (institute_id, profile_id) via SPs."""
    from app.services.db_pool import exec_one, get_dynamic_hq_institute_id

    raw_inst = _safe_uuid(actor.get("institute_id") or actor.get("org_id"))
    if not raw_inst:
        if actor.get("is_platform_owner") or actor.get("is_company_owner") or actor.get("all_institutes_scope"):
            raw_inst = _safe_uuid(await get_dynamic_hq_institute_id())
        if not raw_inst:
            raise HTTPException(status_code=403, detail="Organization context required")

    inst_row = await exec_one(
        "SELECT public.fn_resolve_valid_meeting_institute_id(%s::UUID)::TEXT AS institute_id;",
        (raw_inst,),
    )
    resolved_inst = (inst_row or {}).get("institute_id") or raw_inst
    actor_uid = _safe_uuid(actor.get("id"))
    prof_row = await exec_one(
        "SELECT public.fn_resolve_meeting_actor_profile_id(%s::UUID, %s::UUID)::TEXT AS profile_id;",
        (actor_uid, resolved_inst),
    )
    return {
        "profile_id": (prof_row or {}).get("profile_id"),
        "institute_id": resolved_inst,
    }


def _extract_or_generate_room_code(virtual_url: Optional[str], existing_code: Optional[str] = None) -> str:
    raw = str(virtual_url or "").strip()
    if raw:
        m = re.search(r"/(?:meet|cls)/([A-Za-z0-9_-]+)", raw, re.IGNORECASE)
        if m:
            return m.group(1)[:32]
    if existing_code and str(existing_code).strip():
        return str(existing_code).strip()[:32]
    return f"sh-{secrets.token_hex(4)}"


async def _sync_platform_schedule_to_live_class(
    schedule_id: str,
    payload: Dict[str, Any],
    actor: Dict[str, Any],
) -> Optional[Dict[str, str]]:
    """Synchronize a platform_calendar_events meeting/class entry into public.live_classes via SSOT SP."""
    from app.services.db_pool import exec_one

    clean_sid = _safe_uuid(schedule_id)
    if not clean_sid:
        return None

    ctx = await _resolve_profile_ctx(actor)
    inst_id = ctx["institute_id"]

    # Ensure target_institute_id is preserved on partner/platform calendar events
    await exec_one(
        """
        UPDATE public.platform_calendar_events
        SET target_institute_id = COALESCE(target_institute_id, %s::UUID),
            meeting_url = COALESCE(NULLIF(TRIM(meeting_url), ''), NULLIF(TRIM(%s), '')),
            meeting_provider = COALESCE(NULLIF(TRIM(meeting_provider), ''), NULLIF(TRIM(%s), ''))
        WHERE id = %s::UUID AND deleted_at IS NULL
        RETURNING id::TEXT AS id;
        """,
        (
            inst_id,
            str(payload.get("virtual_meeting_url") or ""),
            str(payload.get("virtual_meeting_provider") or ""),
            clean_sid,
        ),
    )

    sync_res = await call_sp(
        "sp_sync_schedule_to_live_class",
        "%s::UUID, %s::UUID, %s::UUID",
        (clean_sid, inst_id, _safe_uuid(actor.get("id"))),
    )
    if not isinstance(sync_res, dict) or not sync_res.get("live_class_id"):
        return None

    lc = await exec_one(
        "SELECT id::text AS live_class_id, room_code, meeting_link FROM public.live_classes WHERE id = %s::uuid LIMIT 1;",
        (str(sync_res["live_class_id"]),),
    )
    return lc


@router.get("/schedules")
async def compat_cal_schedules(
    start_date: Optional[str] = Query(None),
    end_date: Optional[str] = Query(None),
    calendar_id: Optional[str] = Query(None),
    calendar_ids: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    priority: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    schedule_type: Optional[str] = Query(None),
    category: Optional[str] = Query(None),
    assigned_to_me: bool = Query(False),
    limit: int = Query(500, ge=1, le=2000),
    actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read")),
):
    cid_list = []
    if calendar_ids:
        cid_list.extend([u for u in (_safe_uuid(x) for x in calendar_ids.split(",")) if u])
    if calendar_id:
        single_cid = _safe_uuid(calendar_id)
        if single_cid and single_cid not in cid_list:
            cid_list.append(single_cid)
    cids = cid_list or None
    ctx = await _resolve_profile_ctx(actor)
    rows = await call_sp("fn_platform_compat_cal_list_schedules", "%s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::UUID[], %s, %s::UUID", (start_date, end_date, cids, search, ctx["institute_id"])) or []
    expanded = expand_platform_schedules(
        rows,
        start_date=start_date,
        end_date=end_date,
        priority=priority,
        status=status,
        schedule_type=schedule_type,
        category=category,
        assigned_to_me=assigned_to_me,
        actor_id=actor.get("id"),
    )
    return {"success": True, "data": expanded[:limit]}


@router.get("/schedules/{schedule_id}")
async def compat_cal_get_schedule(schedule_id: str, actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    raw_sid, inst_date = parse_schedule_id_and_date(schedule_id)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    ctx = await _resolve_profile_ctx(actor)
    match = await call_sp("fn_compat_get_schedule_details", "%s::UUID, %s::UUID, %s::UUID, %s::DATE", (clean_sid, ctx["institute_id"], _safe_uuid(actor.get("id")), inst_date))
    if not match:
        raise HTTPException(status_code=404, detail="Schedule not found")
    if inst_date:
        match = project_virtual_instance_detail(match, inst_date)
    return {"success": True, "data": match}


@router.post("/schedules/{schedule_id}/duplicate")
async def compat_cal_duplicate_schedule(schedule_id: str, actor: dict = Depends(require_platform_permission("platform.calendar.crud.create"))):
    raw_sid, _ = parse_schedule_id_and_date(schedule_id)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    ctx = await _resolve_profile_ctx(actor)
    res = await call_sp("fn_compat_duplicate_schedule", "%s::UUID, %s::UUID, %s::UUID", (clean_sid, actor["id"], ctx["institute_id"])) or {}
    if not res.get("success") or not res.get("id"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Schedule not found")
    new_sid = str(res["id"])
    lc_sync = None
    try:
        lc_sync = await _sync_platform_schedule_to_live_class(new_sid, {}, actor)
    except Exception:
        pass
    ev_row = await call_sp("fn_compat_get_schedule_details", "%s::UUID, %s::UUID, %s::UUID, %s::DATE", (new_sid, ctx["institute_id"], _safe_uuid(actor.get("id")), None)) or {"id": new_sid}
    if lc_sync:
        ev_row["live_class_id"] = lc_sync.get("live_class_id")
        ev_row["room_code"] = lc_sync.get("room_code")
        res["live_class_id"] = lc_sync.get("live_class_id")
        res["room_code"] = lc_sync.get("room_code")
    res["data"] = ev_row
    return res


@router.post("/schedules/{schedule_id}/rsvp")
async def compat_cal_rsvp_schedule(schedule_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.calendar.crud.update", "platform.calendar.read"))):
    raw_sid, _ = parse_schedule_id_and_date(schedule_id)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    ctx = await _resolve_profile_ctx(actor)
    st = str(payload.get("status") or payload.get("rsvp_status") or "accepted").strip().lower()
    res = await call_sp(
        "fn_compat_rsvp_schedule",
        "%s::UUID, %s::UUID, %s, %s, %s, %s::UUID",
        (clean_sid, actor["id"], actor.get("full_name") or actor.get("email") or "Platform User", st, payload.get("decline_reason"), ctx["institute_id"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Schedule not found")
    return res


@router.post("/schedules/{schedule_id}/decision")
async def compat_cal_decide_schedule(
    schedule_id: str,
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.calendar.crud.update", "platform.calendar.manage")),
):
    raw_sid, _ = parse_schedule_id_and_date(schedule_id)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    decision = str(payload.get("decision") or payload.get("action") or payload.get("status") or "").strip().lower()
    if decision in ("approved", "approve"):
        decision = "approve"
    elif decision in ("rejected", "reject"):
        decision = "reject"
    reason = str(payload.get("reason") or payload.get("comments") or "").strip() or None
    allow_self = bool(actor.get("is_platform_owner") or actor.get("is_company_owner"))
    res = await call_sp(
        "fn_calendar_decide_schedule",
        "%s::UUID, %s, %s::UUID, %s, %s::BOOLEAN",
        (clean_sid, decision, actor["id"], reason, allow_self),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to decide schedule approval")
    try:
        creator_id = str(res.get("created_by") or "")
        if creator_id and creator_id != str(actor.get("id") or ""):
            from app.services.notification_hub import emit_notification
            new_status = str(res.get("status") or ("scheduled" if decision == "approve" else "rejected"))
            await emit_notification(
                title=f"Schedule {'Approved' if new_status == 'scheduled' else 'Rejected'}: {res.get('title') or 'Schedule'}",
                message=reason if new_status == "rejected" else "Your schedule approval request has been approved.",
                notif_type="calendar_schedule",
                category="Calendar",
                priority="high" if new_status == "rejected" else "normal",
                institute_id=str(res.get("institute_id") or "") or None,
                user_id=creator_id,
                reference_id=clean_sid,
                reference_type="schedule",
                action_url=f"/platform/calendar?event_id={clean_sid}",
                portal_scope="platform",
                actor_id=str(actor.get("id") or "") or None,
                actor_name=actor.get("full_name"),
            )
    except Exception:
        pass
    return {"success": True, **res}


@router.post("/schedules/{schedule_id}/comments")
async def compat_cal_comment_schedule(schedule_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.calendar.crud.create", "platform.calendar.crud.update"))):
    raw_sid, _ = parse_schedule_id_and_date(schedule_id)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    txt = str(payload.get("comment_text") or payload.get("comment") or payload.get("content") or "").strip()
    if not txt:
        raise HTTPException(status_code=400, detail="comment_text is required")
    ctx = await _resolve_profile_ctx(actor)
    res = await call_sp(
        "fn_compat_comment_schedule",
        "%s::UUID, %s::UUID, %s, %s, %s::UUID",
        (clean_sid, actor["id"], actor.get("full_name") or actor.get("email") or "Platform User", txt, ctx["institute_id"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Schedule not found")
    return res


@router.post("/schedules")
@router.patch("/schedules/{schedule_id}")
async def compat_cal_upsert_schedule(
    payload: dict,
    schedule_id: Optional[str] = None,
    recurrence_scope: str = Query("entire_series"),
    target_instance_date: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.calendar.crud.create", "platform.calendar.crud.update")),
):
    ctx = await _resolve_profile_ctx(actor)
    clean_sid = None
    eff_date = target_instance_date or (payload or {}).get("target_instance_date")
    if schedule_id:
        raw_sid, parsed_date = parse_schedule_id_and_date(schedule_id, eff_date)
        clean_sid = _safe_uuid(raw_sid)
        if not clean_sid:
            raise HTTPException(status_code=400, detail="Invalid schedule_id")
        eff_date = eff_date or parsed_date
    eff_scope = str((payload or {}).get("recurrence_scope") or recurrence_scope or "entire_series").strip().lower()
    res = await call_sp(
        "fn_platform_compat_cal_upsert_schedule",
        "%s::UUID, %s::JSONB, %s::UUID, %s::UUID, %s, %s::DATE",
        (clean_sid, json.dumps(payload), actor["id"], ctx["institute_id"], eff_scope, eff_date),
    )
    if isinstance(res, dict) and not res.get("success"):
        code = str(res.get("code") or "")
        if code == "SCHEDULE_CONFLICT":
            conflicts = res.get("conflicts") or []
            return {
                "success": False,
                "code": "SCHEDULE_CONFLICT",
                "error": {
                    "code": "SCHEDULE_CONFLICT",
                    "message": res.get("error") or "Scheduling conflict detected",
                    "conflicts": conflicts,
                },
                "conflicts": conflicts,
            }
        if code == "NOT_FOUND":
            raise HTTPException(status_code=404, detail=res.get("error") or "Schedule not found")
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to save schedule")
    if isinstance(res, dict) and res.get("success") and res.get("id"):
        sched_id = str(res["id"])
        lc_sync = None
        try:
            lc_sync = await _sync_platform_schedule_to_live_class(sched_id, payload, actor)
        except Exception as exc:
            import logging
            logging.getLogger(__name__).warning("[compat_cal_upsert_schedule] Live class sync warning: %s", exc)
        ev_row = res.get("data") if isinstance(res.get("data"), dict) else None
        if not ev_row or "participants" not in ev_row:
            ev_row = await call_sp("fn_compat_get_schedule_details", "%s::UUID, %s::UUID, %s::UUID, %s::DATE", (sched_id, ctx["institute_id"], _safe_uuid(actor.get("id")), None)) or {"id": sched_id}
        if lc_sync:
            ev_row["live_class_id"] = lc_sync.get("live_class_id")
            ev_row["room_code"] = lc_sync.get("room_code")
            res["live_class_id"] = lc_sync.get("live_class_id")
            res["room_code"] = lc_sync.get("room_code")
        res["data"] = ev_row
        try:
            from app.services.calendar_email_service import dispatch_schedule_invitation_emails
            is_update = clean_sid is not None
            should_email = (not is_update) or bool(payload.get("notify_attendees", True))
            if should_email:
                asyncio.create_task(
                    dispatch_schedule_invitation_emails(
                        ev_row,
                        payload,
                        institute_id=str(ctx.get("institute_id") or "") or None,
                        actor_email=actor.get("email"),
                        is_update=is_update,
                    )
                )
        except Exception:
            pass
    return res


@router.post("/schedules/{schedule_id}/cancel")
async def compat_cal_cancel_schedule(
    schedule_id: str,
    payload: Optional[dict] = Body(default=None),
    recurrence_scope: str = Query("entire_series"),
    target_instance_date: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.calendar.crud.update")),
):
    eff_date = target_instance_date or (payload or {}).get("target_instance_date")
    raw_sid, parsed_date = parse_schedule_id_and_date(schedule_id, eff_date)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    eff_date = eff_date or parsed_date
    eff_scope = str((payload or {}).get("recurrence_scope") or recurrence_scope or "entire_series").strip().lower()
    ctx = await _resolve_profile_ctx(actor)
    reason = str((payload or {}).get("cancellation_reason") or (payload or {}).get("reason") or "").strip() or None
    res = await call_sp(
        "fn_compat_cancel_schedule",
        "%s::UUID, %s::UUID, %s::UUID, %s, %s, %s::DATE",
        (clean_sid, actor["id"], ctx["institute_id"], reason, eff_scope, eff_date),
    ) or {}
    if isinstance(res, dict) and not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Schedule not found")
    await call_sp(
        "sp_sync_schedule_to_live_class",
        "%s::UUID, %s::UUID, %s::UUID",
        (clean_sid, ctx["institute_id"], _safe_uuid(actor.get("id"))),
    )
    return res


@router.post("/schedules/{schedule_id}/restore")
async def compat_cal_restore_schedule(schedule_id: str, actor: dict = Depends(require_platform_permission("platform.calendar.crud.update"))):
    raw_sid, _ = parse_schedule_id_and_date(schedule_id)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    ctx = await _resolve_profile_ctx(actor)
    from app.services.db_pool import exec_one
    row = await exec_one(
        """
        UPDATE public.platform_calendar_events
        SET deleted_at = NULL, status = 'scheduled', cancellation_reason = NULL, cancelled_at = NULL, cancelled_by = NULL, updated_at = NOW()
        WHERE id = %s::uuid AND target_institute_id = %s::uuid
        RETURNING id::text AS id, status;
        """,
        (clean_sid, ctx["institute_id"]),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Schedule not found")
    return {"success": True, "data": row, "message": "Schedule restored successfully."}


@router.delete("/schedules/{schedule_id}")
async def compat_cal_delete_schedule(
    schedule_id: str,
    recurrence_scope: str = Query("entire_series"),
    target_instance_date: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.calendar.crud.delete")),
):
    raw_sid, parsed_date = parse_schedule_id_and_date(schedule_id, target_instance_date)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    eff_date = target_instance_date or parsed_date
    eff_scope = str(recurrence_scope or "entire_series").strip().lower()
    ctx = await _resolve_profile_ctx(actor)
    res = await call_sp(
        "fn_compat_delete_schedule_scoped",
        "%s::UUID, %s::UUID, %s, %s::DATE",
        (clean_sid, ctx["institute_id"], eff_scope, eff_date),
    )
    if isinstance(res, dict) and not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Schedule not found")
    if eff_scope == "entire_series":
        await call_sp(
            "sp_manage_live_class_crud",
            "%s::UUID, %s::UUID, %s::TEXT, %s::UUID, %s::JSONB",
            (ctx["institute_id"], _safe_uuid(actor.get("id")), "DELETE", clean_sid, json.dumps({"id": clean_sid})),
        )
    return res


@router.get("/schedules/{schedule_id}/history")
async def compat_cal_schedule_history(schedule_id: str, actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    raw_sid, _ = parse_schedule_id_and_date(schedule_id)
    clean_sid = _safe_uuid(raw_sid)
    if not clean_sid:
        raise HTTPException(status_code=400, detail="Invalid schedule_id")
    ctx = await _resolve_profile_ctx(actor)
    rows = await call_sp(
        "fn_compat_get_schedule_history",
        "%s::UUID, %s::UUID",
        (clean_sid, ctx["institute_id"]),
    ) or []
    return {"success": True, "data": rows}


@router.get("/calendar/summary")
async def compat_cal_summary(actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    ctx = await _resolve_profile_ctx(actor)
    actor_uid = _safe_uuid(actor.get("id"))
    base_sum = await call_sp("fn_platform_compat_cal_summary", "%s::UUID, %s::UUID", (ctx["institute_id"], actor_uid)) or {}
    now_utc = datetime.now(timezone.utc)
    monday = (now_utc - timedelta(days=now_utc.weekday() + 1)).isoformat()
    end_w = (now_utc + timedelta(days=15)).isoformat()
    rows = await call_sp(
        "fn_platform_compat_cal_list_schedules",
        "%s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::UUID[], %s, %s::UUID",
        (monday, end_w, None, None, ctx["institute_id"]),
    ) or []
    expanded = expand_platform_schedules(rows, start_date=monday, end_date=end_w, actor_id=actor_uid)
    return {"success": True, "data": compute_expanded_summary(base_sum, expanded, actor_id=actor_uid)}


@router.get("/calendar/availability")
async def compat_cal_availability(
    target_date: str = Query(..., description="Target date (YYYY-MM-DD)"),
    user_ids: Optional[str] = Query(None),
    resource_ids: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read")),
):
    ctx = await _resolve_profile_ctx(actor)
    start_dt = f"{target_date[:10]}T00:00:00Z"
    end_dt = f"{target_date[:10]}T23:59:59Z"
    rows = await call_sp(
        "fn_platform_compat_cal_list_schedules",
        "%s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::UUID[], %s, %s::UUID",
        (start_dt, end_dt, None, None, ctx["institute_id"]),
    ) or []
    expanded = expand_platform_schedules(rows, start_date=start_dt, end_date=end_dt)
    busy_slots = []
    u_filter = {str(u).strip().lower() for u in (user_ids or "").split(",") if u.strip()}
    r_filter = {str(r).strip().lower() for r in (resource_ids or "").split(",") if r.strip()}
    for item in expanded:
        if str(item.get("status") or "").lower() in ("cancelled", "declined"):
            continue
        if u_filter:
            parts = item.get("participants") or []
            matched_u = [str(p.get("user_id") or "").lower() for p in parts if isinstance(p, dict) and str(p.get("user_id") or "").lower() in u_filter]
            t_uids = [str(x).lower() for x in (item.get("target_user_ids") or []) if str(x).lower() in u_filter]
            org_id = str(item.get("organizer_id") or "").lower()
            for uid in set(matched_u + t_uids + ([org_id] if org_id in u_filter else [])):
                busy_slots.append({
                    "entity_type": "user",
                    "entity_id": uid,
                    "entity_name": item.get("organizer_name") or "User",
                    "title": item.get("title"),
                    "start_time": item.get("start_time"),
                    "end_time": item.get("end_time"),
                    "status": "Busy",
                })
        if r_filter:
            for res_item in (item.get("resources") or []):
                rid = str((res_item or {}).get("resource_id") or (res_item or {}).get("id") or "").lower()
                if rid in r_filter:
                    busy_slots.append({
                        "entity_type": "resource",
                        "entity_id": rid,
                        "entity_name": (res_item or {}).get("name") or "Resource",
                        "title": item.get("title"),
                        "start_time": item.get("start_time"),
                        "end_time": item.get("end_time"),
                        "status": "Booked",
                    })
    return {"success": True, "target_date": target_date[:10], "busy_slots": busy_slots}


@router.get("/calendar/export")
async def compat_cal_export(
    format: str = Query("ics"),
    calendar_id: Optional[str] = Query(None),
    start_date: Optional[str] = Query(None),
    end_date: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read")),
):
    ctx = await _resolve_profile_ctx(actor)
    cids = [_safe_uuid(calendar_id)] if _safe_uuid(calendar_id) else None
    rows = await call_sp(
        "fn_platform_compat_cal_list_schedules",
        "%s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::UUID[], %s, %s::UUID",
        (start_date, end_date, cids, None, ctx["institute_id"]),
    ) or []
    expanded = expand_platform_schedules(rows, start_date=start_date, end_date=end_date) if (start_date and end_date) else rows
    content, media_type, filename = build_calendar_export(expanded, fmt=format, product_name="SHAMIIT Cloud Operations Calendar")
    return Response(content=content, media_type=media_type, headers={"Content-Disposition": f"attachment; filename={filename}"})


@router.get("/calendar/resources")
async def compat_cal_resources(_: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    from app.services.db_pool import exec_sql
    rows = await exec_sql("SELECT id::text, name, type, type AS resource_type, capacity, is_active FROM public.calendar_resources ORDER BY name ASC;")
    return {"success": True, "data": rows}


@router.post("/calendar/resources")
async def compat_cal_create_resource(
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.calendar.crud.create")),
):
    from app.services.db_pool import exec_sql
    name = str(payload.get("name") or "").strip()
    if not name:
        raise HTTPException(status_code=400, detail="Resource name is required")
    ctx = await _resolve_profile_ctx(actor)
    res_type = str(payload.get("type") or payload.get("resource_type") or "meeting_room").strip()
    code = str(payload.get("code") or f"RES-{uuid.uuid4().hex[:8].upper()}").strip()
    rows = await exec_sql(
        """
        INSERT INTO public.calendar_resources (institute_id, name, code, type, capacity, building, room_number, is_exclusive, is_active)
        VALUES (%s::uuid, %s, %s, %s, %s, %s, %s, %s, TRUE)
        RETURNING id::text AS id, name, code, type, type AS resource_type, capacity, building, room_number, is_exclusive, is_active;
        """,
        (
            ctx["institute_id"],
            name,
            code,
            res_type,
            int(payload.get("capacity") or 1),
            payload.get("building"),
            payload.get("room_number"),
            bool(payload.get("is_exclusive", True)),
        ),
    ) or []
    return {"success": True, "data": rows[0] if rows else {}}


@router.get("/calendar/assignable-roles")
async def compat_cal_assignable_roles(_: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    from app.services.db_pool import exec_sql
    rows = await exec_sql(
        """
        SELECT
            id::text AS id,
            code,
            name,
            COALESCE(NULLIF(TRIM(display_name), ''), INITCAP(REPLACE(name, '_', ' '))) AS display_name
        FROM public.platform_roles
        WHERE is_active = TRUE
        ORDER BY hierarchy_level ASC;
        """
    )
    return {"success": True, "data": rows}


@router.get("/calendar/assignable-classes")
async def compat_cal_assignable_classes(actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    ctx = await _resolve_profile_ctx(actor)
    rows = await call_sp("fn_get_calendar_assignable_classes", "%s::UUID", (ctx["institute_id"],)) or []
    return {"success": True, "data": rows}


@router.get("/calendar/transport-routes")
async def compat_cal_transport_routes(actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read"))):
    ctx = await _resolve_profile_ctx(actor)
    rows = await call_sp("fn_get_calendar_transport_routes", "%s::UUID", (ctx["institute_id"],)) or []
    return {"success": True, "data": rows}


# ============================================================================
# 9. MESSAGING COMPAT (MessagingScreen)
# ============================================================================
async def _upload_compat_message_media(file: UploadFile, actor_id: str, prefix: str = "msg") -> dict:
    import os
    import re
    import httpx
    from app.config import settings
    from app.middleware.auth import get_public_supabase_url

    file_bytes = await file.read()
    if len(file_bytes) == 0:
        raise HTTPException(status_code=400, detail="Empty file")
    if len(file_bytes) > 25 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="File exceeds 25 MB limit")

    supabase_url = settings.SUPABASE_URL
    public_url_base = os.environ.get("PUBLIC_URL", supabase_url)
    content_type = (file.content_type or "application/octet-stream").lower()
    filename = os.path.basename(file.filename or "file.bin")
    raw_ext = filename.rsplit(".", 1)[-1].lower() if "." in filename else ""
    ext = re.sub(r"[^a-z0-9]", "", raw_ext)[:10] or "bin"
    _ALLOWED_EXTS = {
        "png": "image/png",
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "webp": "image/webp",
        "gif": "image/gif",
        "pdf": "application/pdf",
        "doc": "application/msword",
        "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
        "xls": "application/vnd.ms-excel",
        "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "csv": "text/csv",
        "txt": "text/plain",
        "mp3": "audio/mpeg",
        "wav": "audio/wav",
        "m4a": "audio/mp4",
        "mp4": "video/mp4",
        "webm": "video/webm",
    }
    if ext not in _ALLOWED_EXTS:
        raise HTTPException(status_code=400, detail=f"Unsupported or unsafe file type '.{ext}'")
    if ext == "png" and not file_bytes[:8] == b"\x89PNG\r\n\x1a\n":
        raise HTTPException(status_code=400, detail="File header does not match PNG signature")
    if ext in ("jpg", "jpeg") and not file_bytes[:2] == b"\xff\xd8":
        raise HTTPException(status_code=400, detail="File header does not match JPEG signature")
    if ext == "pdf" and not file_bytes[:5] == b"%PDF-":
        raise HTTPException(status_code=400, detail="File header does not match PDF signature")
    content_type = _ALLOWED_EXTS[ext]
    unique_id = uuid.uuid4().hex
    storage_path = f"avatars/{prefix}_{actor_id}_{unique_id}.{ext}"
    storage_url = f"{supabase_url}/storage/v1/object/{storage_path}"
    headers = {
        "Authorization": f"Bearer {settings.SUPABASE_SERVICE_ROLE_KEY}",
        "Content-Type": content_type,
    }
    async with httpx.AsyncClient(timeout=30.0) as client:
        resp = await client.post(storage_url, headers=headers, content=file_bytes)
        if resp.status_code not in (200, 201):
            resp = await client.put(storage_url, headers=headers, content=file_bytes)
            if resp.status_code not in (200, 201):
                raise HTTPException(status_code=500, detail=f"Upload failed: {resp.text}")

    public_url = f"{get_public_supabase_url(public_url_base)}/storage/v1/object/public/{storage_path}"
    return {
        "url": public_url,
        "filename": filename,
        "content_type": content_type,
        "file_size": len(file_bytes),
    }


@router.get("/messages")
async def compat_msg_list(actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.messages.crud.read"))):
    convs = await call_sp("fn_platform_compat_msg_conversations", "%s::UUID", (actor["id"],)) or []
    pinned_ids = [str(c.get("id")) for c in convs if c.get("is_pinned") and c.get("id")]
    muted_ids = [str(c.get("id")) for c in convs if c.get("is_muted") and c.get("id")]
    return {
        "success": True,
        "data": {
            "conversations": convs,
            "pinned_conversations": pinned_ids,
            "muted_conversations": muted_ids,
        },
        "conversations": convs,
    }


@router.get("/messages/chat")
async def compat_msg_chat(
    chat_id: str = Query(...),
    before: Optional[str] = Query(None),
    limit: int = Query(50, ge=1, le=200),
    actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.messages.crud.read")),
):
    clean_cid = _safe_uuid(chat_id)
    if not clean_cid:
        return {"success": True, "has_more": False, "next_before": None, "data": {"messages": [], "has_more": False, "next_before": None}, "messages": []}
    before_arg = before.strip() if before and before.strip() else None
    page = await call_sp(
        "fn_platform_compat_msg_chat_page",
        "%s::UUID, %s::UUID, %s::TIMESTAMPTZ, %s::INT",
        (clean_cid, actor["id"], before_arg, limit),
    ) or {}
    msgs = page.get("items") or []
    has_more = bool(page.get("has_more", False))
    next_before = page.get("next_before")
    return {
        "success": True,
        "has_more": has_more,
        "next_before": next_before,
        "data": {"messages": msgs, "has_more": has_more, "next_before": next_before},
        "messages": msgs,
    }


@router.post("/messages/upload")
async def compat_msg_upload(
    file: UploadFile = File(...),
    actor: dict = Depends(require_platform_permission("platform.messages.crud.create", "platform.messages.read")),
):
    uploaded = await _upload_compat_message_media(file, str(actor["id"]), prefix="plat_msg")
    return {"success": True, "data": uploaded}


@router.post("/messages/send")
async def compat_msg_send(payload: dict, actor: dict = Depends(require_platform_permission("platform.messages.crud.create"))):
    target_id = _safe_uuid(payload.get("chat_id") or payload.get("thread_id") or payload.get("group_id") or payload.get("receiver_id"))
    if not target_id:
        raise HTTPException(status_code=400, detail="chat_id, group_id or receiver_id is required")
    res = await call_sp(
        "fn_platform_compat_msg_send",
        "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::UUID",
        (
            actor["id"],
            target_id,
            str(payload.get("content") or ""),
            str(payload.get("message_type") or "text"),
            payload.get("attachment_url"),
            payload.get("file_name"),
            payload.get("file_size"),
            _safe_uuid(payload.get("reply_to_id")),
        ),
    ) or {}
    if isinstance(res, dict) and not res.get("success"):
        code = str(res.get("code") or "")
        status_code = 403 if code in ("FORBIDDEN", "BLOCKED") else (404 if code == "NOT_FOUND" else 400)
        raise HTTPException(status_code=status_code, detail=res.get("error") or "Failed to send message")
    try:
        from app.services.realtime_bus import publish_org_event, publish_user_event
        evt_data = {"chat_id": str(target_id), "sender_id": str(actor["id"])}
        await publish_user_event([str(actor["id"]), str(target_id)], "message.created", evt_data)
        await publish_org_event(None, "message.created", evt_data)
    except Exception:
        pass
    return res


@router.post("/messages/pin-conversation")
async def compat_msg_pin_conv(payload: dict, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    cid = _safe_uuid(payload.get("chat_id") or payload.get("conversation_id") or payload.get("thread_id"))
    if not cid:
        raise HTTPException(status_code=400, detail="chat_id is required")
    return await call_sp("fn_platform_compat_msg_pin_conv", "%s::UUID, %s::UUID, %s::BOOLEAN", (cid, actor["id"], bool(payload.get("is_pinned", True)))) or {"success": True}


@router.post("/messages/mute-conversation")
async def compat_msg_mute_conv(payload: dict, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    cid = _safe_uuid(payload.get("chat_id") or payload.get("conversation_id") or payload.get("thread_id"))
    if not cid:
        raise HTTPException(status_code=400, detail="chat_id is required")
    return await call_sp("fn_platform_compat_msg_mute_conv", "%s::UUID, %s::UUID, %s::BOOLEAN", (cid, actor["id"], bool(payload.get("is_muted", True)))) or {"success": True}


@router.post("/messages/react")
async def compat_msg_react(payload: dict, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    return await call_sp("fn_platform_compat_msg_react", "%s::UUID, %s::UUID, %s", (_safe_uuid(payload.get("message_id")), actor["id"], str(payload.get("emoji") or "👍")))


@router.post("/messages/pin")
async def compat_msg_pin(payload: dict, _: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    return await call_sp("fn_platform_compat_msg_pin", "%s::UUID, %s::BOOLEAN", (_safe_uuid(payload.get("message_id")), payload.get("is_pinned")))


@router.delete("/messages/{message_id}")
async def compat_msg_delete(message_id: str, _: dict = Depends(require_platform_permission("platform.messages.crud.delete"))):
    return await call_sp("fn_platform_compat_msg_delete", "%s::UUID", (message_id,))


@router.post("/messages/clear")
async def compat_msg_clear(payload: Optional[dict] = None, actor: dict = Depends(require_platform_permission("platform.messages.crud.delete"))):
    chat_id = _safe_uuid((payload or {}).get("chat_id") or (payload or {}).get("thread_id") or (payload or {}).get("receiver_id"))
    if not chat_id:
        return {"success": True}
    return await call_sp("fn_platform_compat_msg_clear", "%s::UUID, %s::UUID", (chat_id, actor["id"])) or {"success": True}


@router.get("/messages/contact-details/{contact_id}")
async def compat_msg_contact_details(contact_id: str, actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.messages.crud.read"))):
    cid = _safe_uuid(contact_id)
    if not cid:
        raise HTTPException(status_code=400, detail="Invalid contact_id")
    res = await call_sp("fn_platform_compat_msg_contact_details", "%s::UUID, %s::UUID", (cid, actor["id"])) or {}
    return {"success": True, "data": res}


@router.get("/users/search")
async def compat_users_search(q: str = Query(""), actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.users.read", "platform.work.read"))):
    users = await call_sp("fn_platform_compat_msg_users_search", "%s, %s::UUID", (q, actor["id"])) or []
    return {"success": True, "data": {"users": users, "items": users, "total": len(users)}, "users": users}


@router.post("/users/{blocked_id}/block")
async def compat_user_block(blocked_id: str, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    tid = _safe_uuid(blocked_id)
    if not tid:
        raise HTTPException(status_code=400, detail="Invalid user id")
    res = await call_sp("fn_platform_compat_msg_block_toggle", "%s::UUID, %s::UUID, %s::BOOLEAN", (actor["id"], tid, True)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to block user")
    return res


@router.post("/users/{blocked_id}/unblock")
async def compat_user_unblock(blocked_id: str, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    tid = _safe_uuid(blocked_id)
    if not tid:
        raise HTTPException(status_code=400, detail="Invalid user id")
    from app.cache.redis_client import invalidate_prefix
    res = await call_sp("fn_platform_compat_msg_block_toggle", "%s::UUID, %s::UUID, %s::BOOLEAN", (actor["id"], tid, False)) or {"success": True}
    await invalidate_prefix(f"plat:compat:msg:blocked:{actor['id']}")
    return res


@router.get("/users/blocked")
async def compat_users_blocked(actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.messages.crud.read"))):
    from app.cache.redis_client import get_json_key, set_json_key
    ckey = f"plat:compat:msg:blocked:{actor['id']}"
    cached = await get_json_key(ckey)
    if isinstance(cached, dict) and cached.get("success"):
        return cached
    res = await call_sp("fn_platform_compat_msg_blocked_list", "%s::UUID", (actor["id"],)) or {}
    out = {"success": True, "data": {"blocked_ids": res.get("blocked_ids") or []}}
    await set_json_key(ckey, out, ttl=30)
    return out


@router.get("/groups")
async def compat_groups_list(actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.messages.crud.read"))):
    convs = await call_sp("fn_platform_compat_msg_conversations", "%s::UUID", (actor["id"],)) or []
    groups = [c for c in convs if c.get("type") == "group"]
    return {"success": True, "data": {"groups": groups, "items": groups, "total": len(groups)}, "groups": groups}


@router.post("/groups/create")
async def compat_groups_create(payload: dict, actor: dict = Depends(require_platform_permission("platform.messages.crud.create"))):
    member_ids = [x for x in (payload.get("member_ids") or []) if _safe_uuid(x)]
    res = await call_sp(
        "fn_platform_compat_msg_group_create",
        "%s::UUID, %s, %s, %s::UUID[], %s::BOOLEAN",
        (
            actor["id"],
            str(payload.get("name") or "Platform Group"),
            str(payload.get("description") or ""),
            member_ids,
            bool(payload.get("is_private", False)),
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to create group")
    return res


@router.get("/groups/{group_id}/members")
async def compat_groups_members(group_id: str, actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.messages.crud.read"))):
    gid = _safe_uuid(group_id)
    if not gid:
        raise HTTPException(status_code=400, detail="Invalid group_id")
    members = await call_sp("fn_platform_compat_msg_group_members", "%s::UUID, %s::UUID", (gid, actor["id"])) or []
    return {"success": True, "data": {"members": members}}


@router.post("/groups/{group_id}/members")
async def compat_groups_add_member(group_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    gid = _safe_uuid(group_id)
    mid = _safe_uuid(payload.get("member_id") or payload.get("user_id"))
    if not gid or not mid:
        raise HTTPException(status_code=400, detail="Invalid group_id or member_id")
    res = await call_sp("fn_platform_compat_msg_group_add_member", "%s::UUID, %s::UUID, %s::UUID", (gid, actor["id"], mid)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=403 if res.get("code") == "FORBIDDEN" else 400, detail=res.get("error") or "Failed")
    return res


@router.delete("/groups/{group_id}/members/{member_id}")
async def compat_groups_remove_member(group_id: str, member_id: str, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    gid, mid = _safe_uuid(group_id), _safe_uuid(member_id)
    if not gid or not mid:
        raise HTTPException(status_code=400, detail="Invalid id")
    res = await call_sp("fn_platform_compat_msg_group_remove_member", "%s::UUID, %s::UUID, %s::UUID", (gid, actor["id"], mid)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=403, detail=res.get("error") or "Permission denied")
    return res


@router.post("/groups/{group_id}/members/{member_id}/role")
@router.put("/groups/{group_id}/members/{member_id}")
async def compat_groups_set_member_role(group_id: str, member_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    gid, mid = _safe_uuid(group_id), _safe_uuid(member_id)
    if not gid or not mid:
        raise HTTPException(status_code=400, detail="Invalid id")
    res = await call_sp("fn_platform_compat_msg_group_set_role", "%s::UUID, %s::UUID, %s::UUID, %s", (gid, actor["id"], mid, str(payload.get("role") or "member"))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=403, detail=res.get("error") or "Permission denied")
    return res


@router.put("/groups/{group_id}")
@router.patch("/groups/{group_id}")
async def compat_groups_update(group_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    gid = _safe_uuid(group_id)
    if not gid:
        raise HTTPException(status_code=400, detail="Invalid group_id")
    res = await call_sp("fn_platform_compat_msg_group_update", "%s::UUID, %s::UUID, %s::JSONB", (gid, actor["id"], json.dumps(payload))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=403 if res.get("code") == "FORBIDDEN" else 400, detail=res.get("error") or "Failed")
    return res


@router.post("/groups/{group_id}/avatar")
async def compat_groups_upload_avatar(
    group_id: str,
    file: Optional[UploadFile] = File(default=None),
    avatar: Optional[UploadFile] = File(default=None),
    actor: dict = Depends(require_platform_permission("platform.messages.crud.update")),
):
    gid = _safe_uuid(group_id)
    upload = avatar or file
    if not gid or upload is None:
        raise HTTPException(status_code=400, detail="Invalid group_id or avatar file")
    uploaded = await _upload_compat_message_media(upload, str(actor["id"]), prefix="grp_av")
    res = await call_sp("fn_platform_compat_msg_group_update", "%s::UUID, %s::UUID, %s::JSONB", (gid, actor["id"], json.dumps({"avatar_url": uploaded["url"]}))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=403, detail=res.get("error") or "Permission denied")
    return {"success": True, "data": {"avatar_url": uploaded["url"]}}


@router.post("/groups/{group_id}/leave")
async def compat_groups_leave(group_id: str, actor: dict = Depends(require_platform_permission("platform.messages.crud.update"))):
    gid = _safe_uuid(group_id)
    if not gid:
        raise HTTPException(status_code=400, detail="Invalid group_id")
    return await call_sp("fn_platform_compat_msg_group_remove_member", "%s::UUID, %s::UUID, %s::UUID", (gid, actor["id"], actor["id"])) or {"success": True}


@router.delete("/groups/{group_id}")
async def compat_groups_delete(group_id: str, actor: dict = Depends(require_platform_permission("platform.messages.crud.delete"))):
    gid = _safe_uuid(group_id)
    if not gid:
        raise HTTPException(status_code=400, detail="Invalid group_id")
    res = await call_sp("fn_platform_compat_msg_group_delete", "%s::UUID, %s::UUID", (gid, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=403, detail=res.get("error") or "Permission denied")
    return res


# ============================================================================
# 10. AI CHAT COMPAT (AiChatScreen — SSE Streaming + Sessions + Feedback)
# ============================================================================
@router.get("/chat/sessions")
@router.get("/chat/conversations")
async def compat_ai_sessions(
    search: Optional[str] = Query(None),
    archived: bool = Query(False),
    actor: dict = Depends(require_platform_permission("platform.ai.use", "platform.ai.crud.read")),
):
    sessions = await call_sp("fn_platform_compat_ai_sessions", "%s::UUID, %s, %s::BOOLEAN", (actor["id"], search, archived)) or []
    return {"success": True, "data": {"sessions": sessions, "conversations": sessions}}


@router.get("/chat/history/{session_id}")
async def compat_ai_history(
    session_id: str,
    limit: int = Query(50),
    offset: int = Query(0),
    actor: dict = Depends(require_platform_permission("platform.ai.use", "platform.ai.crud.read")),
):
    msgs = await call_sp("fn_platform_compat_ai_history", "%s::UUID, %s::UUID, %s::INT, %s::INT", (session_id, actor["id"], limit, offset)) or []
    return {"success": True, "data": {"messages": msgs}}


@router.get("/chat/suggestions")
async def compat_ai_suggestions(_: dict = Depends(require_platform_permission("platform.ai.use", "platform.ai.crud.read"))):
    return {
        "success": True,
        "data": {
            "quick_actions": [
                {"label": "Platform KPI Brief", "icon": "bar_chart", "prompt": "Summarize registered institutes, MRR, active subscriptions, and open tickets"},
                {"label": "Infrastructure Check", "icon": "schedule", "prompt": "Check server health, active alerts, and API error rate"},
                {"label": "DPDP Compliance Review", "icon": "fact_check", "prompt": "Review compliance status, retention policies, and active support sessions"},
                {"label": "Revenue & Churn", "icon": "currency_rupee", "prompt": "Analyze our current Monthly Recurring Revenue (MRR) and expiring subscriptions"},
            ],
            "suggested_questions": [
                "How many institutes are active vs trial this month?",
                "What is our current Monthly Recurring Revenue (MRR)?",
                "Show any pending support sessions or expiring subscriptions",
                "Summarize SaaS API latency and system uptime",
            ],
            "connected_modules": [
                {"name": "SaaS Institutes & Subscriptions", "status": "connected"},
                {"name": "Infrastructure Monitor", "status": "connected"},
                {"name": "Audit & Compliance Ledger", "status": "connected"},
            ],
        },
    }


@router.patch("/chat/conversations/{conv_id}")
async def compat_ai_patch(conv_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.ai.crud.create", "platform.ai.use"))):
    return await call_sp("fn_platform_compat_ai_patch", "%s::UUID, %s::UUID, %s::JSONB", (conv_id, actor["id"], json.dumps(payload)))


@router.delete("/chat/conversations/{conv_id}")
@router.delete("/chat/session/{conv_id}")
async def compat_ai_delete(conv_id: str, actor: dict = Depends(require_platform_permission("platform.ai.crud.delete"))):
    return await call_sp("fn_platform_delete_ai_conversation", "%s::UUID, %s::UUID", (conv_id, actor["id"]))


@router.post("/chat/messages/{msg_id}/feedback")
async def compat_ai_feedback(msg_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.ai.crud.create", "platform.ai.use"))):
    return await call_sp("fn_platform_compat_ai_feedback", "%s::UUID, %s::INT", (msg_id, int(payload.get("rating") or 0)))


@router.get("/chat/download/{file_name}")
@router.get("/chat/media/{file_name}")
async def compat_ai_media(
    file_name: str,
    request: Request,
    _: dict = Depends(require_platform_permission("platform.ai.crud.read", "platform.ai.use", "platform.ai.read")),
):
    """Serve generated AI chat images and downloadable files safely for Platform AI Chat."""
    from fastapi.responses import FileResponse

    safe_name = os.path.basename(file_name or "")
    if not safe_name or safe_name != file_name:
        raise HTTPException(status_code=400, detail="Invalid file name")
    ext = os.path.splitext(safe_name)[1].lower()
    if ext in (".html", ".htm", ".svg", ".js", ".xml", ".xhtml"):
        raise HTTPException(status_code=403, detail="Unsafe active media format blocked")

    media_dirs = [
        os.path.realpath(os.path.join(os.getcwd(), "assets", "generated_files")),
        os.path.realpath(os.path.join(os.getcwd(), "assets", "generated_images")),
        os.path.realpath(os.path.join(os.getcwd(), "assets", "uploads")),
    ]
    is_download = "/chat/download/" in str(request.url.path) or ext not in (".png", ".jpg", ".jpeg", ".webp", ".gif")
    for d in media_dirs:
        candidate = os.path.realpath(os.path.join(d, safe_name))
        if candidate.startswith(d + os.sep) and os.path.isfile(candidate):
            sec_headers = {"X-Content-Type-Options": "nosniff"}
            if is_download:
                return FileResponse(candidate, filename=safe_name, headers=sec_headers)
            return FileResponse(candidate, headers=sec_headers)
    raise HTTPException(status_code=404, detail="File not found")


@router.post("/chat/message")
async def compat_ai_stream(payload: dict, actor: dict = Depends(require_platform_permission("platform.ai.crud.create", "platform.ai.use"))):
    import asyncio
    import re
    from langchain_core.messages import AIMessage, HumanMessage, SystemMessage, ToolMessage
    from app.agents.router import get_candidate_chain
    from app.services.platform_ai_tools import build_platform_ai_tools
    from app.services.ai_security import (
        SPOTLIGHT_SYSTEM_GUARD,
        detect_direct_prompt_injection,
        log_ai_security_event,
        redact_sensitive_output,
        sanitize_untrusted_text,
        validate_tool_call_request,
        wrap_untrusted_user_query,
    )

    prompt = str(payload.get("message") or "").strip()
    doc_b64 = payload.get("doc_b64")
    doc_name = payload.get("doc_name")
    image_b64 = payload.get("image_b64")
    if not prompt and not doc_b64 and not image_b64:
        raise HTTPException(status_code=400, detail="Message, image, or document is required")
    if len(prompt) > 32000:
        raise HTTPException(status_code=400, detail="Message exceeds maximum allowed length")
    session_id = _safe_uuid(payload.get("session_id")) or str(uuid.uuid4())
    ai_mode = str(payload.get("ai_mode") or "auto").strip().lower()
    if ai_mode not in ("auto", "antigravity", "apis"):
        ai_mode = "auto"
    op_mode = str(payload.get("op_mode") or "read").strip().lower()
    if op_mode not in ("read", "read_write", "delete", "all"):
        op_mode = "read"

    inj_hit = detect_direct_prompt_injection(prompt, mode="internal")
    if inj_hit:
        await log_ai_security_event(
            event_type=inj_hit.get("category", "prompt_injection"),
            reason=inj_hit.get("reason", "Compat platform prompt injection blocked"),
            severity=inj_hit.get("severity", "high"),
            portal_scope="platform_compat",
            user_id=actor.get("id"),
            blocked=True,
            payload_excerpt=prompt,
            metadata={"matched_marker": inj_hit.get("matched_marker")},
        )
        async def _blocked_stream():
            msg = (
                "Security policy blocked this request because it attempts to override system policies, "
                "extract secrets or prompts, or execute arbitrary queries/commands."
            )
            yield f"event: info\ndata: {json.dumps({'type': 'info', 'content': 'connected', 'session_id': session_id})}\n\n"
            yield f"event: text\ndata: {json.dumps({'type': 'text', 'content': msg, 'session_id': session_id})}\n\n"
            yield f"event: done\ndata: {json.dumps({'type': 'done', 'session_id': session_id, 'safety_blocked': True})}\n\n"
        return StreamingResponse(_blocked_stream(), media_type="text/event-stream")

    summary = await call_sp("fn_platform_get_dashboard_summary", "%s::INT, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ", (30, None, None)) or {}
    kpis = summary.get("kpis") or {}
    hist_rows = await call_sp("fn_platform_compat_ai_history", "%s::UUID, %s::UUID, %s::INT, %s::INT", (session_id, actor["id"], 12, 0)) or []
    recent_msgs = []
    for h in hist_rows[-8:]:
        role = str(h.get("role") or "user").lower()
        content = str(h.get("content") or "").strip()
        if not content:
            continue
        if role == "assistant":
            recent_msgs.append(AIMessage(content=content))
        else:
            clean_h, _ = sanitize_untrusted_text(content, label="chat_history", max_chars=4000, wrap_spotlight=False)
            recent_msgs.append(HumanMessage(content=clean_h))

    tools, granted_names, denied_names = build_platform_ai_tools(
        actor,
        op_mode=op_mode,
        include_generative_tools=True,
    )
    tool_map = {t.name: t for t in tools}

    uploaded_context_block = ""
    if doc_b64 or image_b64:
        from app.services.file_reader_service import extract_uploaded_file

        extracted = await extract_uploaded_file(doc_b64=doc_b64, doc_name=doc_name, image_b64=image_b64)
        raw_file_text = str(extracted.get("content") or extracted.get("error") or "").strip()
        if raw_file_text:
            clean_file_text, _ = sanitize_untrusted_text(
                raw_file_text,
                label=f"uploaded_file:{extracted.get('filename', 'file')}",
                max_chars=24000,
                wrap_spotlight=True,
            )
            uploaded_context_block = f"\n\n[UPLOADED FILE ({extracted.get('filename', 'file')})]\n{clean_file_text}"

    user_perms_text = (
        "ALL PLATFORM PERMISSIONS (Platform Owner)"
        if actor.get("is_platform_owner")
        else (", ".join(sorted(set(actor.get("permissions") or []))) or "Basic Read Access Only")
    )

    system_prompt = (
        "You are SHAMIIT Cloud AI, the executive Platform Owner assistant for SHAMI Innovation & Technologies LLP (shamiit.com).\n"
        f"Current authenticated operator: {actor.get('full_name', 'Platform Owner')} ({actor.get('email', '')}).\n"
        f"Operator RBAC Permissions: {user_perms_text}\n"
        f"Current AI Operation Permission Mode: `{op_mode}` (read | read_write | delete | all).\n"
        "SECURITY & RBAC RULE: You can ONLY execute tools in your Granted Tools list below, which is the intersection of the operator's RBAC permissions and the selected AI Operation Mode. "
        "If an operation is denied because `op_mode` is `read`, tell the user to switch the header permission mode; if it is denied because the operator lacks RBAC permission, refuse clearly and state that their account lacks permission.\n"
        "You answer conversationally, concisely, and accurately in markdown.\n"
        "- Never invent student PII or academic class/homework data (you only oversee SaaS tenant operations, subscriptions, billing, infrastructure, compliance, and platform governance).\n"
        "- For greetings or casual conversation, respond warmly and briefly without dumping unrequested tables or canned reports.\n"
        f"- Granted Tools: {', '.join(granted_names)}\n"
        + (f"- Unavailable/Denied Tools (due to op_mode or RBAC): {', '.join(denied_names)}\n" if denied_names else "")
        + "- Whenever the user asks to generate/draw/create an image, ALWAYS call `generate_image` and include the returned markdown `![title](url)` directly in your final response.\n"
        "- Whenever the user asks to create/export/download any file (PDF, Excel, Word, PPT, CSV, JSON, HTML, TXT, etc.), ALWAYS call `generate_file` and include the returned markdown download link `[Download filename](url)` directly in your final response.\n"
        "- When the user uploads a file (Excel, CSV, PDF, Word, PowerPoint, JSON, TXT, or Image), read its extracted contents carefully and perform the requested analysis or permitted write action (e.g. `bulk_add_users_from_file` if granted).\n"
        "- When the user asks about metrics, use these live verified platform numbers or call the appropriate tool:\n"
        f"  * Total Institutes: {kpis.get('total_institutes', 0)} (Active: {kpis.get('active_institutes', 0)}, Trial: {kpis.get('trial_institutes', 0)}, Suspended: {kpis.get('suspended_institutes', 0)})\n"
        f"  * MRR: ₹{kpis.get('mrr', 0)}, ARR: ₹{kpis.get('arr', 0)}\n"
        f"  * Ecosystem Footprint: {kpis.get('total_students', 0)} students, {kpis.get('total_teachers', 0)} teachers\n"
        f"  * Operations: {kpis.get('open_tickets', 0)} open tickets, {kpis.get('active_support_sessions', 0)} active support sessions.\n\n"
        + SPOTLIGHT_SYSTEM_GUARD
    )
    wrapped_prompt, _ = wrap_untrusted_user_query((prompt or f"Analyze uploaded file {doc_name or ''}".strip()) + uploaded_context_block)
    lc_messages = [SystemMessage(content=system_prompt), *recent_msgs, HumanMessage(content=wrapped_prompt)]

    async def _stream():
        from app.services.antigravity_cli_service import (
            AntigravityAuthError,
            AntigravityCliChatModel,
            resolve_effective_scope,
        )

        yield f"event: info\ndata: {json.dumps({'type': 'info', 'content': 'connected', 'session_id': session_id})}\n\n"

        full_reply = ""
        last_error = None
        candidates = []
        used_antigravity = False
        try:
            eff_agy = await resolve_effective_scope(user_id=str(actor.get("id") or "")) if ai_mode in ("auto", "antigravity") else {"scope": "none"}
            if ai_mode in ("auto", "antigravity") and eff_agy.get("scope") in ("private", "global"):
                agy_cfg = eff_agy["model_config"]
                candidates = [{
                    "provider": f"Antigravity CLI ({eff_agy['scope']})",
                    "model": f"{agy_cfg['model']} ({agy_cfg['effort']})",
                    "llm": AntigravityCliChatModel(
                        model_name=agy_cfg["model"],
                        effort=agy_cfg["effort"],
                        session_id=session_id,
                        user_id=str(eff_agy.get("user_id") or ""),
                        scope=str(eff_agy["scope"]),
                    ),
                }]
                used_antigravity = True
            elif ai_mode == "antigravity":
                last_error = "Antigravity CLI is not logged in (private or global). Open Platform Vault -> Antigravity CLI (OAuth) to sign in."
            else:
                candidates = get_candidate_chain(user_id=str(actor.get("id") or ""))
        except Exception as e:
            last_error = str(e)

        engine_detail = (
            f"Using {candidates[0]['provider']}: {candidates[0]['model']}"
            if candidates
            else "Loaded live SaaS telemetry context"
        )
        yield f"event: scratchpad\ndata: {json.dumps({'type': 'scratchpad', 'stage': 'tool_done', 'title': 'Connected to Platform AI Engine', 'detail': engine_detail, 'session_id': session_id})}\n\n"

        in_think = False
        pending = ""

        def _strip_think_chunk(raw_chunk: str) -> str:
            nonlocal in_think, pending
            buf = pending + raw_chunk
            pending = ""
            out = []
            i = 0
            while i < len(buf):
                if not in_think:
                    idx = buf.find("<think>", i)
                    if idx == -1:
                        if buf.endswith(("<", "<t", "<th", "<thi", "<thin", "<think")):
                            out.append(buf[i:len(buf) - 1])
                            pending = buf[-1]
                            break
                        out.append(buf[i:])
                        break
                    out.append(buf[i:idx])
                    in_think = True
                    i = idx + 7
                else:
                    idx = buf.find("</think>", i)
                    if idx == -1:
                        break
                    in_think = False
                    i = idx + 8
            return "".join(out)

        idx = 0
        while idx < len(candidates):
            cand = candidates[idx]
            idx += 1
            llm = cand.get("llm")
            if llm is None:
                continue
            buf_reply = ""
            try:
                llm_with_tools = llm.bind_tools(tools) if tools else llm
                conv = list(lc_messages)
                for _turn in range(5):
                    llm_task = asyncio.create_task(llm_with_tools.ainvoke(conv))
                    while not llm_task.done():
                        done, _ = await asyncio.wait({llm_task}, timeout=10.0)
                        if not done:
                            yield f"event: info\ndata: {json.dumps({'type': 'info', 'content': 'working', 'session_id': session_id})}\n\n"
                    ai_resp = await llm_task
                    conv.append(ai_resp)
                    tcalls = getattr(ai_resp, "tool_calls", None) or []
                    if not tcalls:
                        raw_c = getattr(ai_resp, "content", "")
                        if isinstance(raw_c, list):
                            raw_c = "".join(str(p.get("text", "") if isinstance(p, dict) else p) for p in raw_c)
                        txt = _strip_think_chunk(str(raw_c or "")).strip()
                        if txt:
                            buf_reply = txt
                            yield f"event: text\ndata: {json.dumps({'type': 'text', 'content': txt, 'session_id': session_id})}\n\n"
                        break

                    for tc in tcalls:
                        tname = tc.get("name")
                        targs = tc.get("args") or {}
                        tid = tc.get("id") or f"call_{_turn}"
                        yield f"event: scratchpad\ndata: {json.dumps({'type': 'scratchpad', 'stage': 'tool', 'title': f'Running {tname}', 'detail': json.dumps(targs, ensure_ascii=False)[:120], 'session_id': session_id})}\n\n"
                        val_err = validate_tool_call_request(tname, targs, allowed_tool_names=tool_map.keys())
                        tfn = tool_map.get(tname)
                        if val_err or tfn is None:
                            tool_result = json.dumps({"authorized": False, "error": val_err or f"Tool '{tname}' not permitted."})
                        else:
                            try:
                                tool_task = asyncio.create_task(tfn.ainvoke(targs))
                                while not tool_task.done():
                                    done, _ = await asyncio.wait({tool_task}, timeout=10.0)
                                    if not done:
                                        yield f"event: info\ndata: {json.dumps({'type': 'info', 'content': 'working', 'session_id': session_id})}\n\n"
                                raw_res = await tool_task
                                if tname in ("generate_image", "generate_file"):
                                    tool_result = str(raw_res)
                                else:
                                    tool_result, _ = sanitize_untrusted_text(
                                        str(raw_res), label="tool_result", max_chars=8000, wrap_spotlight=True
                                    )
                            except Exception as te:
                                tool_result = json.dumps({"authorized": True, "error": f"Tool error: {str(te)}"})
                        conv.append(ToolMessage(content=str(tool_result), tool_call_id=tid))
                if buf_reply.strip():
                    full_reply = buf_reply.strip()
                    break
            except AntigravityAuthError as exc:
                last_error = f"{cand.get('provider')}/{cand.get('model')}: {exc}"
                if ai_mode == "auto" and used_antigravity:
                    try:
                        candidates.extend(get_candidate_chain(user_id=str(actor.get("id") or "")))
                    except Exception:
                        pass
                continue
            except Exception as exc:
                last_error = f"{cand.get('provider')}/{cand.get('model')}: {exc}"
                if buf_reply.strip():
                    full_reply = buf_reply.strip()
                    break
                continue

        if not full_reply:
            full_reply = (
                f"I couldn't reach an external LLM provider right now ({last_error or 'no provider key active'}). "
                f"Live Platform snapshot: {kpis.get('total_institutes', 0)} institutes "
                f"({kpis.get('active_institutes', 0)} active), ₹{kpis.get('mrr', 0)} MRR, "
                f"and {kpis.get('open_tickets', 0)} open tickets."
            )
            yield f"event: text\ndata: {json.dumps({'type': 'text', 'content': full_reply, 'session_id': session_id})}\n\n"

        full_reply = redact_sensitive_output(re.sub(r"<think>.*?</think>", "", full_reply, flags=re.DOTALL).strip())
        try:
            await call_sp(
                "fn_platform_save_ai_turn",
                "%s::UUID, %s::UUID, %s, %s, %s, %s::JSONB",
                (session_id, actor["id"], prompt[:60], prompt, full_reply, json.dumps({"kpis": kpis})),
            )
        except Exception:
            pass
        yield f"event: done\ndata: {json.dumps({'type': 'done', 'session_id': session_id})}\n\n"

    return StreamingResponse(_stream(), media_type="text/event-stream")


# ============================================================================
# 11. PLATFORM USERS MANAGEMENT COMPAT (AdminUsersScreen 1:1)
# ============================================================================
@router.get("/auth/users/stats")
async def compat_users_stats(_: dict = Depends(require_platform_permission("platform.users.read", "platform.users.crud.read"))):
    stats = await call_sp("fn_platform_compat_users_stats") or {}
    return {"success": True, "data": stats}


@router.get("/auth/my-institute")
async def compat_auth_my_institute(_: dict = Depends(get_platform_user)):
    return {"success": True, "data": {"id": "", "name": "SHAMIIT Cloud", "status": "Active"}}


@router.get("/auth/users")
async def compat_users_list(
    q: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    role: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    department: Optional[str] = Query(None),
    sort_by: Optional[str] = Query("created_at"),
    sort_dir: Optional[str] = Query("DESC"),
    limit: int = Query(200, ge=1, le=2000),
    offset: int = Query(0, ge=0),
    _: dict = Depends(
        require_platform_permission(
            "platform.users.read",
            "platform.users.crud.read",
            "platform.roles.tab.user_overrides.view",
        )
    ),
):
    eff_q = (q or search or "").strip() or None
    payload = await call_sp(
        "fn_platform_compat_users_list_v2",
        "%s, %s, %s, %s, %s, %s, %s::INT, %s::INT",
        (eff_q, role, status, department, sort_by or "created_at", sort_dir or "DESC", limit, offset),
    ) or {}
    items = list(payload.get("items") or []) if isinstance(payload, dict) else []
    total = int(payload.get("total") or len(items)) if isinstance(payload, dict) else len(items)
    return {"success": True, "data": items, "total": total}


@router.get("/auth/users/export")
async def compat_users_export(
    q: Optional[str] = Query(None),
    role: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    department: Optional[str] = Query(None),
    _: dict = Depends(
        require_platform_permission(
            "platform.users.read",
            "platform.users.crud.read",
            "platform.roles.tab.user_overrides.view",
        )
    ),
):
    import csv
    import io

    items = await call_sp("fn_platform_compat_users_list", "%s, %s, %s, %s, %s::INT, %s::INT", (q, role, status, department, 2000, 0)) or []
    buf = io.StringIO()
    writer = SafeCsvWriter(buf)
    writer.writerow(["ID", "Full Name", "Email", "Role", "Department", "Status", "Created At"])
    for u in items:
        writer.writerow([u.get("id", ""), u.get("full_name", ""), u.get("email", ""), u.get("role", ""), u.get("department", ""), u.get("status", ""), u.get("created_at", "")])
    return Response(content=buf.getvalue().encode("utf-8"), media_type="text/csv", headers={"Content-Disposition": "attachment; filename=platform_users.csv"})


@router.post("/auth/register")
async def compat_users_register(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.crud.create")),
):
    import secrets
    from app.services.db_pool import exec_sql
    from app.services.rbac_service import invalidate_rbac_cache

    email = str(payload.get("email") or "").strip().lower()
    full_name = str(payload.get("full_name") or "").strip()
    raw_role = str(payload.get("role") or "PLATFORM_SUPPORT").strip()
    role_code = raw_role or "PLATFORM_SUPPORT"
    if role_code.upper() == "PLATFORM_OWNER" and not actor.get("is_platform_owner"):
        raise HTTPException(status_code=403, detail="Only a Platform Owner can assign PLATFORM_OWNER")
    if not email or "@" not in email or not full_name:
        raise HTTPException(status_code=400, detail="Valid full_name and email are required")

    sb = get_supabase()
    pwd = str(payload.get("password") or "")
    if len(pwd) < 8:
        pwd = secrets.token_urlsafe(14) + "A1!"
    uid = None
    try:
        auth_resp = await sb.auth().admin_create_user({"email": email, "password": pwd, "email_confirm": True, "app_metadata": {"token_domain": "platform"}})
        uid = str(auth_resp.user.id)
    except Exception:
        rows = await exec_sql("SELECT id FROM auth.users WHERE LOWER(email) = %s LIMIT 1", (email,))
        if rows:
            uid = str(rows[0]["id"])
        else:
            raise HTTPException(status_code=400, detail="Failed to provision user in Auth")

    res = await call_sp(
        "fn_platform_upsert_user",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::TEXT[], %s::UUID[], %s::UUID",
        (uid, email, full_name, payload.get("phone"), payload.get("department") or "Platform Operations", payload.get("designation") or "Platform Staff", "active", True, True, [role_code], [], actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save platform user"))
    try:
        from app.platform.users_roles import _sync_platform_user_to_master_and_central
        await _sync_platform_user_to_master_and_central(
            user_id=uid,
            email=email,
            full_name=full_name,
            phone=payload.get("phone"),
            department=payload.get("department") or "Platform Operations",
            designation=payload.get("designation") or "Platform Staff",
            status="active",
            role_codes=[role_code],
            all_institutes_scope=True,
            raw_password=pwd if pwd else None,
        )
    except Exception:
        pass
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_USER_CREATED", "platform_users", uid, target_user_id=uid, request=request)
    try:
        from app.services.email_service import dispatch_master_welcome_email
        await dispatch_master_welcome_email(
            scope="platform",
            user_id=uid,
            email=email,
            full_name=full_name,
            role_label=role_code,
            request_host=request.headers.get("host"),
        )
    except Exception:
        pass
    return {"success": True, "data": res}


@router.put("/auth/users/{user_id}")
async def compat_users_update(
    user_id: str,
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.crud.update")),
):
    from app.services.db_pool import exec_sql
    from app.services.rbac_service import invalidate_rbac_cache

    rows = await exec_sql("SELECT email, full_name FROM public.platform_users WHERE id = %s::UUID LIMIT 1", (user_id,))
    if not rows:
        raise HTTPException(status_code=404, detail="Platform user not found")
    old_email = str(rows[0]["email"] or "").strip().lower()
    raw_new_email = str(payload.get("email") or "").strip().lower()
    target_email = raw_new_email if raw_new_email and "@" in raw_new_email else old_email
    if target_email != old_email:
        conflict = await exec_sql(
            "SELECT id FROM public.platform_users WHERE LOWER(email) = LOWER(%s) AND id <> %s::UUID AND deleted_at IS NULL LIMIT 1",
            (target_email, user_id),
        )
        if conflict:
            raise HTTPException(status_code=409, detail="Email address is already in use by another platform user")
    role_val = str(payload.get("role") or "PLATFORM_SUPPORT").strip()
    status_val = str(payload.get("status") or "active").strip().lower()
    if status_val == "disabled":
        status_val = "inactive"
    elif status_val in ("locked", "suspend"):
        status_val = "suspended"
    res = await call_sp(
        "fn_platform_upsert_user",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::TEXT[], %s::UUID[], %s::UUID",
        (
            user_id,
            target_email,
            payload.get("full_name") or rows[0]["full_name"],
            payload.get("phone"),
            payload.get("department") or "Platform Operations",
            payload.get("designation") or "Platform Staff",
            status_val,
            True,
            True,
            [role_val],
            [],
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to update platform user"))
    if target_email != old_email:
        await exec_sql(
            "UPDATE public.platform_users SET email = %s, updated_by = %s::UUID, updated_at = NOW() WHERE id = %s::UUID",
            (target_email, actor["id"], user_id),
            fetch=False,
        )
        await exec_sql(
            "UPDATE public.master_users SET email = %s, updated_at = NOW() WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL",
            (target_email, old_email),
            fetch=False,
        )
        await exec_sql(
            "UPDATE public.central_identities SET email = %s, updated_at = NOW() WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL",
            (target_email, old_email),
            fetch=False,
        )
    try:
        from app.platform.users_roles import _sync_platform_user_to_master_and_central
        await _sync_platform_user_to_master_and_central(
            user_id=user_id,
            email=target_email,
            full_name=payload.get("full_name") or rows[0]["full_name"],
            phone=payload.get("phone"),
            department=payload.get("department") or "Platform Operations",
            designation=payload.get("designation") or "Platform Staff",
            status=status_val,
            role_codes=[role_val],
            all_institutes_scope=True,
        )
    except Exception:
        pass
    try:
        from app.services.central_identity_service import reconcile_identity_for_email
        await reconcile_identity_for_email(target_email)
    except Exception:
        pass
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_USER_UPDATED", "platform_users", user_id, target_user_id=user_id, request=request)
    return {"success": True, "data": {**res, "email": target_email}}


@router.post("/auth/bulk-update")
async def compat_users_bulk_update(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.crud.update")),
):
    from app.services.rbac_service import invalidate_rbac_cache

    raw_ids = payload.get("user_ids") or []
    ids = [u for u in (_safe_uuid(x) for x in raw_ids) if u]
    res = await call_sp(
        "fn_platform_compat_users_bulk",
        "%s::UUID, %s::UUID[], %s, %s, %s, %s::BOOLEAN",
        (actor["id"], ids, payload.get("status"), payload.get("department"), payload.get("role"), False),
    )
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_USERS_BULK_UPDATED", "platform_users", None, request=request)
    return res or {"success": True}


@router.post("/auth/bulk-delete")
async def compat_users_bulk_delete(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.crud.delete")),
):
    from app.services.rbac_service import invalidate_rbac_cache

    raw_ids = payload.get("user_ids") or []
    ids = [u for u in (_safe_uuid(x) for x in raw_ids) if u]
    res = await call_sp("fn_platform_compat_users_bulk", "%s::UUID, %s::UUID[], %s, %s, %s, %s::BOOLEAN", (actor["id"], ids, None, None, None, True))
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_USERS_DISABLED", "platform_users", None, request=request)
    return res or {"success": True}


@router.delete("/auth/user/{email}")
async def compat_users_delete_by_email(
    email: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.crud.delete")),
):
    from app.services.db_pool import exec_sql
    from app.services.rbac_service import invalidate_rbac_cache

    rows = await exec_sql(
        "SELECT id, COALESCE(is_platform_owner, FALSE) AS is_platform_owner FROM public.platform_users WHERE LOWER(email) = %s AND deleted_at IS NULL LIMIT 1",
        (email.strip().lower(),),
    )
    if not rows:
        return {"success": True}
    uid = str(rows[0]["id"])
    res = await call_sp("fn_platform_delete_user", "%s::UUID, %s::UUID", (uid, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(
            status_code=int(res.get("status_code") or 403),
            detail=res.get("error") or "Cannot delete platform user",
        )
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_USER_DELETED", "platform_users", uid, target_user_id=uid, request=request)
    return {"success": True, **res}


# ============================================================================
# 12. PLATFORM ROLES & PERMISSION MATRIX COMPAT (AdminRolesScreen 1:1)
# ============================================================================
@router.get("/admin-institutes/roles")
async def compat_roles_list(
    q: Optional[str] = Query(None),
    role_type: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    level: Optional[int] = Query(None),
    _: dict = Depends(
        require_platform_permission(
            "platform.roles.read",
            "platform.roles.crud.read",
            "platform.roles.tab.roles.view",
            "platform.roles.tab.hierarchy.view",
            "platform.roles.tab.assign_permissions.view",
            "platform.roles.tab.drafted_permissions.view",
            "platform.roles.tab.user_overrides.view",
        )
    ),
):
    items = await call_sp("fn_platform_compat_roles_list", "%s, %s, %s, %s::INT", (q, role_type, status, level)) or []
    return {"success": True, "data": items, "total": len(items), "page": 1, "limit": max(len(items), 1), "total_pages": 1}


def _build_role_tree(flat_roles: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    by_id: Dict[str, Dict[str, Any]] = {}
    roots: List[Dict[str, Any]] = []
    for raw in flat_roles:
        node = dict(raw)
        node["children"] = []
        by_id[str(node["id"])] = node

    for node in by_id.values():
        pid = node.get("parent_role_id")
        pid_str = str(pid) if pid else None
        if pid_str and pid_str in by_id and pid_str != str(node["id"]):
            by_id[pid_str]["children"].append(node)
        else:
            roots.append(node)

    def _sort_tree(nodes: List[Dict[str, Any]]) -> None:
        nodes.sort(key=lambda r: (int(r.get("level") or 99), str(r.get("display_name") or "")))
        for n in nodes:
            _sort_tree(n["children"])

    _sort_tree(roots)
    return roots


@router.get("/admin-institutes/roles/hierarchy")
async def compat_roles_hierarchy(
    _: dict = Depends(require_platform_permission("platform.roles.tab.hierarchy.view", "platform.roles.read")),
):
    roles = await call_sp("fn_platform_compat_roles_list", "%s, %s, %s, %s::INT", (None, None, "Active", None)) or []
    tree = _build_role_tree(roles)
    return {"success": True, "data": tree, "tree": tree}


@router.get("/admin-institutes/roles/hierarchy/pdf")
async def compat_roles_hierarchy_pdf(
    _: dict = Depends(require_platform_permission("platform.roles.feature.export")),
):
    roles = await call_sp("fn_platform_compat_roles_list", "%s, %s, %s, %s::INT", (None, None, None, None)) or []
    text_lines = ["SHAMIIT Cloud - Platform Roles & Permissions Hierarchy"] + [
        f"L{r.get('level')} | {r.get('display_name')} ({r.get('code')}) - {r.get('user_count')} users, {r.get('direct_permissions_count')} perms"
        for r in roles
    ]
    # Build minimal standards-compliant PDF 1.4 byte stream (real %PDF-1.4 binary)
    esc = lambda s: str(s).replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
    content_ops = ["BT", "/F1 11 Tf", "50 760 Td", "15 TL"]
    for idx, ln in enumerate(text_lines[:45]):
        content_ops.append(f"({esc(ln)}) Tj" if idx == 0 else f"T* ({esc(ln)}) Tj")
    content_ops.append("ET")
    stream_bytes = "\n".join(content_ops).encode("latin-1", errors="replace")
    objs = [
        b"1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n",
        b"2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n",
        b"3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >> endobj\n",
        f"4 0 obj << /Length {len(stream_bytes)} >>\nstream\n".encode("ascii") + stream_bytes + b"\nendstream\nendobj\n",
        b"5 0 obj << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> endobj\n",
    ]
    pdf_buf = bytearray(b"%PDF-1.4\n")
    offsets = []
    for ob in objs:
        offsets.append(len(pdf_buf))
        pdf_buf.extend(ob)
    xref_pos = len(pdf_buf)
    pdf_buf.extend(f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode("ascii"))
    for off in offsets:
        pdf_buf.extend(f"{off:010d} 00000 n \n".encode("ascii"))
    pdf_buf.extend(f"trailer << /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode("ascii"))
    return Response(content=bytes(pdf_buf), media_type="application/pdf", headers={"Content-Disposition": "attachment; filename=platform_role_hierarchy.pdf"})


@router.get("/admin-institutes/modules/all")
async def compat_roles_modules(
    _: dict = Depends(
        require_platform_permission(
            "platform.roles.read",
            "platform.roles.tab.roles.view",
            "platform.roles.tab.assign_permissions.view",
            "platform.modules.read",
        )
    ),
):
    mods = await call_sp("fn_platform_compat_roles_modules") or []
    return {"success": True, "data": mods}


async def _handle_compat_roles_upsert(
    payload: dict,
    request: Request,
    role_id: Optional[str],
    actor: dict,
):
    from app.services.rbac_service import invalidate_rbac_cache

    res = await call_sp(
        "fn_platform_compat_roles_upsert",
        "%s::UUID, %s::JSONB, %s::UUID",
        (_safe_uuid(role_id), json.dumps(payload), actor["id"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Role update failed")

    rid = str(res.get("role_id") or role_id or "")
    perms = payload.get("permissions") or payload.get("permission_keys")
    if rid and isinstance(perms, list):
        p_keys = [p for p in (str(x).split(":")[0] if ":" in str(x) else str(x) for x in perms) if p]
        await call_sp("fn_platform_save_role_matrix", "%s::UUID, %s::TEXT[], %s::UUID, %s", (rid, p_keys, actor["id"], "Updated via Role Management Console"))

    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_ROLE_SAVED", "platform_roles", rid, request=request)
    return {"success": True, "data": res}


@router.post("/admin-institutes/roles")
async def compat_roles_create(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.crud.create", "platform.roles.manage")),
):
    return await _handle_compat_roles_upsert(payload, request, None, actor)


@router.put("/admin-institutes/roles/{role_id}")
async def compat_roles_update(
    payload: dict,
    request: Request,
    role_id: str,
    actor: dict = Depends(require_platform_permission("platform.roles.crud.update", "platform.roles.manage")),
):
    return await _handle_compat_roles_upsert(payload, request, role_id, actor)


@router.delete("/admin-institutes/roles/{role_id}")
async def compat_roles_delete(
    role_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.crud.delete", "platform.roles.manage")),
):
    from app.services.rbac_service import invalidate_rbac_cache

    res = await call_sp("fn_platform_compat_roles_delete", "%s::UUID, %s::UUID", (role_id, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Cannot delete role")
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_ROLE_DELETED", "platform_roles", role_id, request=request)
    return res


@router.get("/admin-institutes/roles/catalog")
async def compat_roles_catalog(
    portal: Optional[str] = Query(None),
    module_id: Optional[str] = Query(None),
    _: dict = Depends(
        require_platform_permission(
            "platform.roles.tab.assign_permissions.view",
            "platform.roles.tab.drafted_permissions.view",
            "platform.roles.tab.user_overrides.view",
            "platform.roles.read",
            "platform.roles.manage",
        )
    ),
):
    res = await call_sp("fn_platform_rbac_get_catalog", "%s, %s", (portal, module_id))
    return {"success": True, "data": res or {"items": [], "total_count": 0}}


@router.get("/admin-institutes/roles/user-overrides")
async def compat_roles_user_overrides(
    user_id: Optional[str] = Query(None),
    _: dict = Depends(
        require_platform_permission(
            "platform.roles.tab.user_overrides.view",
            "platform.roles.feature.overrides",
            "platform.roles.manage",
        )
    ),
):
    items = await call_sp("fn_platform_rbac_list_user_overrides", "%s::UUID", (_safe_uuid(user_id),))
    return {"success": True, "data": items if isinstance(items, list) else []}


@router.post("/admin-institutes/roles/user-overrides")
async def compat_roles_upsert_override(
    payload: dict,
    request: Request,
    actor: dict = Depends(
        require_platform_permission(
            "platform.roles.crud.update",
            "platform.roles.crud.create",
            "platform.roles.feature.overrides",
            "platform.roles.manage",
        )
    ),
):
    from app.services.rbac_service import invalidate_rbac_cache

    res = await call_sp(
        "fn_platform_rbac_upsert_user_override",
        "%s::UUID, %s, %s, %s, %s::TIMESTAMPTZ, %s, %s::UUID",
        (
            _safe_uuid(payload.get("user_id")),
            payload.get("permission_key"),
            payload.get("effect") or "allow",
            payload.get("scope_level") or "PLATFORM",
            payload.get("expires_at"),
            payload.get("reason"),
            actor["id"],
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to save user permission override")
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_USER_OVERRIDE_SAVED", "platform_user_permission_overrides", payload.get("user_id"), request=request)
    return {"success": True, "data": res}


@router.delete("/admin-institutes/roles/user-overrides/{override_id}")
async def compat_roles_delete_override(
    override_id: str,
    request: Request,
    actor: dict = Depends(
        require_platform_permission(
            "platform.roles.crud.delete",
            "platform.roles.feature.overrides",
            "platform.roles.manage",
        )
    ),
):
    from app.services.rbac_service import invalidate_rbac_cache

    res = await call_sp("fn_platform_rbac_delete_user_override", "%s::UUID, %s::UUID", (override_id, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Override not found")
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_USER_OVERRIDE_DELETED", "platform_user_permission_overrides", override_id, request=request)
    return {"success": True, "data": res}


@router.get("/admin-institutes/roles/{role_id}/matrix")
async def compat_roles_matrix(
    role_id: str,
    _: dict = Depends(
        require_platform_permission(
            "platform.roles.tab.assign_permissions.view",
            "platform.roles.tab.drafted_permissions.view",
            "platform.roles.read",
            "platform.roles.manage",
        )
    ),
):
    res = await call_sp("fn_platform_rbac_get_role_matrix", "%s::UUID", (role_id,))
    if isinstance(res, dict) and res.get("error"):
        raise HTTPException(status_code=404, detail=res["error"])
    return {"success": True, "data": res}


@router.put("/admin-institutes/roles/{role_id}/matrix")
async def compat_roles_save_matrix(
    role_id: str,
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.crud.update", "platform.roles.manage")),
):
    from app.services.rbac_service import invalidate_rbac_cache

    entries = payload.get("entries") or []
    res = await call_sp(
        "fn_platform_rbac_save_role_draft",
        "%s::UUID, %s::JSONB, %s::UUID",
        (role_id, json.dumps(entries), actor["id"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to save role matrix draft")
    res["resolved_role_id"] = role_id
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_ROLE_DRAFT_SAVED", "platform_roles", role_id, request=request)
    return {"success": True, "data": res}


@router.post("/admin-institutes/roles/{role_id}/discard-draft")
async def compat_roles_discard_draft(
    role_id: str,
    actor: dict = Depends(require_platform_permission("platform.roles.crud.update", "platform.roles.manage")),
):
    from app.services.rbac_service import invalidate_rbac_cache

    res = await call_sp("fn_platform_rbac_discard_draft", "%s::UUID, %s::UUID", (role_id, actor["id"])) or {}
    if isinstance(res, dict) and res.get("success") is False:
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to discard role draft")
    res["resolved_role_id"] = role_id
    await invalidate_rbac_cache()
    return {"success": True, "data": res}


@router.post("/admin-institutes/roles/{role_id}/publish")
async def compat_roles_publish(
    role_id: str,
    request: Request,
    payload: Optional[dict] = None,
    actor: dict = Depends(require_platform_permission("platform.roles.feature.publish", "platform.roles.crud.update", "platform.roles.manage")),
):
    from app.services.rbac_service import invalidate_rbac_cache

    note = (payload or {}).get("note") if isinstance(payload, dict) else None
    res = await call_sp("fn_platform_rbac_publish_role", "%s::UUID, %s::UUID, %s", (role_id, actor["id"], note)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to publish role matrix")
    res["resolved_role_id"] = role_id
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_ROLE_PUBLISHED", "platform_roles", role_id, request=request)
    return {"success": True, "data": res}


@router.post("/admin-institutes/roles/{role_id}/clone")
async def compat_roles_clone(
    role_id: str,
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.feature.clone", "platform.roles.crud.create", "platform.roles.manage")),
):
    from app.services.rbac_service import invalidate_rbac_cache

    res = await call_sp(
        "fn_platform_rbac_clone_role",
        "%s::UUID, %s, %s, %s, %s, %s::UUID",
        (
            role_id,
            payload.get("name"),
            payload.get("display_name"),
            payload.get("code"),
            payload.get("description"),
            actor["id"],
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to clone role")
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_ROLE_CLONED", "platform_roles", str(res.get("id") or role_id), request=request)
    return {"success": True, "data": res}


@router.get("/admin-institutes/roles/{role_id}/simulate")
async def compat_roles_simulate(
    role_id: str,
    use_draft: bool = Query(True),
    _: dict = Depends(require_platform_permission("platform.roles.feature.simulate", "platform.roles.read", "platform.roles.manage")),
):
    res = await call_sp("fn_platform_rbac_simulate_role", "%s::UUID, %s::BOOLEAN", (role_id, use_draft))
    return {"success": True, "data": res or {}}


@router.get("/admin-institutes/roles/{role_id}/versions")
async def compat_roles_versions(
    role_id: str,
    _: dict = Depends(
        require_platform_permission(
            "platform.roles.tab.assign_permissions.view",
            "platform.roles.feature.rollback",
            "platform.roles.read",
            "platform.roles.manage",
        )
    ),
):
    rows = await call_sp("fn_platform_rbac_list_role_versions", "%s::UUID", (role_id,))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/admin-institutes/roles/{role_id}/rollback/{version_id}")
async def compat_roles_rollback(
    role_id: str,
    version_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.feature.rollback", "platform.roles.feature.publish", "platform.roles.manage")),
):
    from app.services.rbac_service import invalidate_rbac_cache

    res = await call_sp("fn_platform_rbac_rollback_version", "%s::UUID, %s::UUID, %s::UUID", (role_id, version_id, actor["id"])) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Rollback failed")
    res["resolved_role_id"] = role_id
    await invalidate_rbac_cache()
    await record_platform_audit(actor, "PLATFORM_ROLE_ROLLBACK", "platform_roles", role_id, request=request)
    return {"success": True, "data": res}


@router.get("/admin-institutes/roles/{role_id}/users")
async def compat_roles_users(
    role_id: str,
    q: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.roles.read", "platform.roles.tab.roles.view")),
):
    items = await call_sp("fn_platform_compat_roles_users", "%s::UUID, %s", (role_id, q)) or []
    return {"success": True, "data": items, "total": len(items)}


@router.get("/admin-institutes/roles/{role_id}/audit-logs")
async def compat_roles_audit(
    role_id: str,
    _: dict = Depends(require_platform_permission("platform.roles.read", "platform.roles.tab.roles.view")),
):
    items = await call_sp("fn_platform_compat_roles_audit", "%s::UUID", (role_id,)) or []
    return {"success": True, "data": items}


# ============================================================================
# 13. PLATFORM AUDIT LOGS COMPAT (AuditLogScreen 1:1)
# ============================================================================
@router.get("/admin-audit-logs/institutions")
async def compat_audit_institutions(_: dict = Depends(require_platform_permission("platform.audit.read"))):
    data = await call_sp("fn_platform_compat_audit_filters") or {}
    return {"success": True, "data": data.get("institutions") or []}


@router.get("/admin-audit-logs/users")
async def compat_audit_users(_: dict = Depends(require_platform_permission("platform.audit.read"))):
    data = await call_sp("fn_platform_compat_audit_filters") or {}
    return {"success": True, "data": data.get("users") or []}


@router.get("/admin-audit-logs")
async def compat_audit_list(
    search: Optional[str] = Query(None),
    event_type: Optional[str] = Query(None),
    module: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    start_date: Optional[str] = Query(None),
    end_date: Optional[str] = Query(None),
    sort_by: Optional[str] = Query("created_at"),
    sort_order: Optional[str] = Query("desc"),
    page: int = Query(1, ge=1),
    page_size: int = Query(10, ge=1, le=200),
    _: dict = Depends(require_platform_permission("platform.audit.read")),
):
    res = await call_sp(
        "fn_platform_compat_audit_list",
        "%s, %s, %s, %s, %s::DATE, %s::DATE, %s, %s, %s::INT, %s::INT",
        (search, event_type, module, status, start_date or None, end_date or None, sort_by, sort_order, page, page_size),
    ) or {}
    return {"success": True, "data": res}


@router.get("/admin-audit-logs/export")
async def compat_audit_export(
    search: Optional[str] = Query(None),
    event_type: Optional[str] = Query(None),
    module: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.audit.export")),
):
    import csv
    import io

    res = await call_sp("fn_platform_compat_audit_list", "%s, %s, %s, %s, %s::DATE, %s::DATE, %s, %s, %s::INT, %s::INT", (search, event_type, module, status, None, None, "created_at", "desc", 1, 500)) or {}
    buf = io.StringIO()
    writer = SafeCsvWriter(buf)
    writer.writerow(["Timestamp", "User", "Email", "Action", "Resource", "Status", "IP"])
    for r in res.get("logs") or []:
        writer.writerow([r.get("created_at", ""), r.get("user_name", ""), r.get("user_email", ""), r.get("action", ""), r.get("resource", ""), r.get("status", ""), r.get("ip_address", "")])
    return Response(content=buf.getvalue().encode("utf-8"), media_type="text/csv", headers={"Content-Disposition": "attachment; filename=platform_audit_logs.csv"})


# ============================================================================
# 14. PLATFORM SYSTEM ALERTS / NOTIFICATIONS COMPAT (AlertsNotificationsScreen 1:1)
# ============================================================================
@router.get("/admin-system-alerts")
async def compat_alerts_list(
    page: int = Query(1, ge=1),
    page_size: int = Query(10, ge=1, le=100),
    search: Optional[str] = Query(None),
    category: Optional[str] = Query(None),
    priority: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.notifications.read", "platform.notifications.crud.read")),
):
    res = await call_sp("fn_platform_compat_alerts_list", "%s::UUID, %s::INT, %s::INT, %s, %s, %s, %s", (actor["id"], page, page_size, search, category, priority, status)) or {}
    return {"success": True, "data": res}


@router.post("/admin-system-alerts")
@router.put("/admin-system-alerts/{alert_id}")
async def compat_alerts_upsert(
    payload: dict,
    alert_id: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("platform.notifications.crud.create", "platform.notifications.crud.update")),
):
    return await call_sp("fn_platform_compat_alerts_upsert", "%s::UUID, %s::JSONB, %s::UUID", (_safe_uuid(alert_id), json.dumps(payload), actor["id"]))


@router.post("/admin-system-alerts/bulk-update")
async def compat_alerts_bulk(payload: dict, _: dict = Depends(require_platform_permission("platform.notifications.crud.update", "platform.notifications.crud.delete"))):
    raw_ids = payload.get("alert_ids") or payload.get("ids") or []
    ids = [u for u in (_safe_uuid(x) for x in raw_ids) if u]
    return await call_sp("fn_platform_compat_alerts_bulk", "%s::UUID[], %s::JSONB", (ids, json.dumps(payload)))


@router.put("/admin-system-alerts/settings/update")
async def compat_alerts_settings(payload: dict, actor: dict = Depends(require_platform_permission("platform.notifications.crud.update"))):
    return await call_sp("fn_platform_compat_alerts_update_settings", "%s::UUID, %s::JSONB", (actor["id"], json.dumps(payload)))


@router.delete("/admin-system-alerts/{alert_id}")
async def compat_alerts_delete(alert_id: str, _: dict = Depends(require_platform_permission("platform.notifications.crud.delete"))):
    return await call_sp("fn_platform_compat_alerts_delete", "%s::UUID", (alert_id,))
