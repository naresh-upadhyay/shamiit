"""
Platform Owner Workspace Endpoints
==================================
Dedicated SP-driven endpoints for Platform Profile & Appearance Preferences,
Work Management, Encrypted Vault Secrets, Calendar, Announcements,
Direct Messaging, and Platform AI Assistant.
"""

from __future__ import annotations

import asyncio
import json
import os
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from app.core.platform_security import (
    get_platform_user,
    record_platform_audit,
    require_platform_permission,
)
from app.services.db_pool import call_sp, exec_one
from app.utils.csv_safety import SafeCsvWriter

from app.services.vault_crypto import get_vault_encryption_key

router = APIRouter(tags=["Platform Workspace"])


def _vault_enc_key() -> str:
    return get_vault_encryption_key()


def _safe_uuid(val: Optional[str]) -> Optional[str]:
    import uuid as _uuid
    s = (val or "").strip()
    if not s:
        return None
    try:
        return str(_uuid.UUID(s))
    except Exception:
        return None


def _normalize_vault_type(raw: Optional[str]) -> str:
    val = str(raw or "api_key").strip().lower()
    type_map = {
        "api key": "api_key",
        "api_key": "api_key",
        "database": "database",
        "db_credential": "database",
        "connection string": "database",
        "webhook": "webhook",
        "webhook_secret": "webhook",
        "url": "webhook",
        "oauth": "oauth",
        "oauth_token": "oauth",
        "token": "oauth",
        "smtp": "smtp",
        "smtp_password": "smtp",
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
    norm = type_map.get(val, val.replace(" ", "_"))
    return norm if norm in {"api_key", "database", "webhook", "oauth", "smtp", "encryption", "certificate", "other"} else "other"


def _normalize_vault_env(raw: Optional[str]) -> str:
    val = str(raw or "production").strip().lower()
    return val if val in {"production", "staging", "development", "sandbox"} else "production"


# ---- Schemas ----
class PlatformProfileUpdateRequest(BaseModel):
    full_name: Optional[str] = None
    phone: Optional[str] = None
    department: Optional[str] = None
    designation: Optional[str] = None
    bio: Optional[str] = None
    timezone: Optional[str] = None
    language: Optional[str] = None
    preferred_theme: Optional[str] = None
    preferred_primary_color: Optional[str] = None
    preferred_zoom_scale: Optional[float] = None
    preferred_hide_horizontal_scrollbar: Optional[bool] = None
    notification_topics: Optional[Dict[str, Any]] = None


class WorkItemUpsertRequest(BaseModel):
    item_id: Optional[str] = None
    title: str
    description: Optional[str] = None
    item_type: str = "task"
    status: str = "todo"
    priority: str = "medium"
    assignee_id: Optional[str] = None
    target_institute_id: Optional[str] = None
    due_date: Optional[str] = None
    story_points: int = 2


class VaultSecretUpsertRequest(BaseModel):
    secret_name: str
    secret_value: Optional[str] = None
    secret_path: str = "platform/prod"
    secret_type: str = "api_key"
    environment: str = "production"
    description: Optional[str] = None


class CalendarEventUpsertRequest(BaseModel):
    title: str
    description: Optional[str] = None
    event_type: str = "operations"
    status: str = "scheduled"
    start_at: str
    end_at: str
    all_day: bool = False
    target_institute_id: Optional[str] = None
    location: Optional[str] = None
    meeting_url: Optional[str] = None
    color_hex: str = "#10B981"


class AnnouncementUpsertRequest(BaseModel):
    title: str
    body: str
    category: str = "company_update"
    priority: str = "normal"
    status: str = "published"
    target_scope: str = "all_institutes"
    target_institute_ids: List[str] = []
    scheduled_at: Optional[str] = None
    expires_at: Optional[str] = None
    is_public: bool = False
    slug: Optional[str] = None
    summary: Optional[str] = None
    cover_image_url: Optional[str] = None
    cta_label: Optional[str] = "Read More"
    cta_url: Optional[str] = None
    is_pinned: bool = False
    is_featured: bool = False
    division_tags: Optional[List[str]] = None
    video_url: Optional[str] = None
    attachments: Optional[List[Dict[str, Any]]] = None
    seo_title: Optional[str] = None
    seo_description: Optional[str] = None
    seo_keywords: Optional[str] = None
    notify_subscribers: bool = True
    audience: Optional[List[str]] = None
    metadata: Optional[Dict[str, Any]] = None


class AnnouncementTaxonomyUpsertRequest(BaseModel):
    id: Optional[str] = None
    key_code: str = "ANNOUNCEMENT_CATEGORY"
    value_code: Optional[str] = None
    value_name: str
    description: Optional[str] = None
    sort_order: int = 50
    status: str = "ACTIVE"


class SubscriberUpsertRequest(BaseModel):
    email: str
    full_name: Optional[str] = None
    status: str = "subscribed"
    subscription_scope: str = "announcements"
    preferred_categories: List[str] = ["all"]
    source_page: Optional[str] = "portal_admin"


class SubscriberBulkImportRequest(BaseModel):
    emails: List[str]
    subscription_scope: str = "announcements"
    preferred_categories: List[str] = ["all"]


class SubscriberBulkActionRequest(BaseModel):
    subscriber_ids: List[str]
    action: str


class AnnouncementBroadcastRequest(BaseModel):
    force_resend: bool = False


class PublicAnnouncementPageConfigRequest(BaseModel):
    eyebrow: Optional[str] = None
    hero_title: Optional[str] = None
    hero_highlight: Optional[str] = None
    hero_subtitle: Optional[str] = None
    hero_image_url: Optional[str] = None
    primary_cta_label: Optional[str] = None
    primary_cta_href: Optional[str] = None
    secondary_cta_label: Optional[str] = None
    secondary_cta_href: Optional[str] = None
    seo_title: Optional[str] = None
    seo_description: Optional[str] = None
    sections_json: Optional[Dict[str, Any]] = None
    is_published: Optional[bool] = None


class MessageThreadCreateRequest(BaseModel):
    participant_ids: List[str]
    title: Optional[str] = None
    initial_message: Optional[str] = None


class MessageSendRequest(BaseModel):
    content: str


class AiChatSendRequest(BaseModel):
    conversation_id: Optional[str] = None
    message: str
    title: Optional[str] = None


# ============================================================================
# PROFILE & APPEARANCE PREFERENCES
# ============================================================================
@router.put("/profile")
async def update_my_platform_profile(
    body: PlatformProfileUpdateRequest,
    request: Request,
    actor: dict = Depends(get_platform_user),
):
    zoom_val = None
    if body.preferred_zoom_scale is not None:
        zoom_val = round(max(0.50, min(1.50, float(body.preferred_zoom_scale))), 2)
    res = await call_sp(
        "fn_platform_update_profile",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s::NUMERIC, %s::BOOLEAN",
        (
            actor["id"],
            body.full_name,
            body.phone,
            body.department,
            body.designation,
            body.bio,
            body.timezone,
            body.language,
            body.preferred_theme,
            body.preferred_primary_color,
            zoom_val,
            body.preferred_hide_horizontal_scrollbar,
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Profile update failed"))
    if body.notification_topics is not None:
        t_res = await call_sp(
            "fn_update_platform_notification_topics",
            "%s::UUID, %s::JSONB",
            (actor["id"], json.dumps(body.notification_topics)),
        )
        if isinstance(t_res, dict) and t_res.get("success") and isinstance(res.get("identity"), dict):
            res["identity"]["notification_topics"] = t_res.get("notification_topics")
    await record_platform_audit(actor, "PLATFORM_PROFILE_UPDATED", "platform_users", actor["id"], request=request)
    return {"success": True, "data": res.get("identity")}


@router.put("/notifications/preferences")
async def update_my_platform_notification_topics(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(get_platform_user),
):
    topics = payload.get("notification_topics") if isinstance(payload.get("notification_topics"), dict) else payload
    res = await call_sp(
        "fn_update_platform_notification_topics",
        "%s::UUID, %s::JSONB",
        (actor["id"], json.dumps(topics or {})),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to update notification topics")
    await record_platform_audit(actor, "NOTIFICATION_TOPICS_UPDATED", "platform_users", actor["id"], request=request)
    return {"success": True, "data": {"notification_topics": res.get("notification_topics") or {}}}


# ============================================================================
# WORK MANAGEMENT
# ============================================================================
@router.get("/work")
async def list_platform_work(
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    priority: Optional[str] = Query(None),
    item_type: Optional[str] = Query(None),
    assignee_id: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(25, ge=1, le=200),
    sort_by: str = Query("updated_at"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("DESC"),
    _: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read")),
):
    sd = "ASC" if (sort_dir or sort_order or "DESC").upper() == "ASC" else "DESC"
    data = await call_sp(
        "fn_platform_list_work_items",
        "%s, %s, %s, %s, %s::UUID, %s::INT, %s::INT, %s, %s",
        (search, status, priority, item_type, assignee_id, page, page_size, sort_by or "updated_at", sd),
    )
    return {"success": True, "data": data or {"items": [], "total": 0, "page": page, "page_size": page_size}}


@router.post("/work")
async def create_platform_work_item(
    body: WorkItemUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.work.crud.create")),
):
    res = await call_sp(
        "fn_platform_upsert_work_item",
        "%s::UUID, %s, %s, %s, %s, %s, %s::UUID, %s::UUID, %s::TIMESTAMPTZ, %s::INT, %s::UUID",
        (
            body.item_id,
            body.title,
            body.description,
            body.item_type,
            body.status,
            body.priority,
            body.assignee_id,
            body.target_institute_id or actor.get("institute_id") or actor.get("org_id"),
            body.due_date,
            body.story_points,
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save work item"))
    await record_platform_audit(actor, "WORK_ITEM_CREATED", "platform_work_items", str(res.get("id")), request=request)
    return {"success": True, "data": res}


@router.put("/work/{item_id}")
async def update_platform_work_item(
    item_id: str,
    body: WorkItemUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.work.crud.update")),
):
    res = await call_sp(
        "fn_platform_upsert_work_item",
        "%s::UUID, %s, %s, %s, %s, %s, %s::UUID, %s::UUID, %s::TIMESTAMPTZ, %s::INT, %s::UUID",
        (
            item_id,
            body.title,
            body.description,
            body.item_type,
            body.status,
            body.priority,
            body.assignee_id,
            body.target_institute_id or actor.get("institute_id") or actor.get("org_id"),
            body.due_date,
            body.story_points,
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to update work item"))
    await record_platform_audit(actor, "WORK_ITEM_UPDATED", "platform_work_items", item_id, request=request)
    return {"success": True, "data": res}


@router.delete("/work/{item_id}")
async def delete_platform_work_item(
    item_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.work.crud.delete")),
):
    res = await call_sp("fn_platform_delete_work_item", "%s::UUID", (item_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Work item not found"))
    await record_platform_audit(actor, "WORK_ITEM_DELETED", "platform_work_items", item_id, request=request)
    return {"success": True, "data": res}


# ============================================================================
# ENCRYPTED VAULT SECRETS
# ============================================================================
@router.get("/vault/ai-providers")
async def get_platform_vault_ai_providers(
    actor: dict = Depends(require_platform_permission("platform.vault.read", "platform.vault.crud.read")),
):
    """Return masked status of canonical AI provider credentials (Grok, Gemini, Groq, OpenAI, OpenRouter, Cloudflare)."""
    items = await call_sp("fn_platform_get_ai_provider_catalog", "%s::UUID", (actor["id"],))
    return {"success": True, "data": items if isinstance(items, list) else []}


@router.get("/vault/secrets")
async def list_platform_vault_secrets(
    search: Optional[str] = Query(None),
    secret_type: Optional[str] = Query(None),
    environment: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=200),
    sort_by: str = Query("updated_at"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("DESC"),
    _: dict = Depends(require_platform_permission("platform.security.read")),
):
    sd = "ASC" if (sort_dir or sort_order or "DESC").upper() == "ASC" else "DESC"
    data = await call_sp(
        "fn_platform_list_vault_secrets",
        "%s, %s, %s, %s, %s::INT, %s::INT, %s, %s",
        (search, secret_type, environment, status, page, page_size, sort_by or "updated_at", sd),
    )
    return {"success": True, "data": data or {"items": [], "total": 0, "page": page, "page_size": page_size}}


@router.post("/vault/secrets")
async def create_platform_vault_secret(
    body: VaultSecretUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    res = await call_sp(
        "fn_platform_upsert_vault_secret",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s, %s::UUID",
        (
            None,
            body.secret_name,
            body.secret_value,
            body.secret_path,
            _normalize_vault_type(body.secret_type),
            _normalize_vault_env(body.environment),
            body.description,
            _vault_enc_key(),
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to store vault secret"))
    await record_platform_audit(actor, "VAULT_SECRET_CREATED", "platform_vault_secrets", str(res.get("id")), request=request)
    from app.services.supabase_client import sync_vault_secrets_to_environ
    await sync_vault_secrets_to_environ()
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="security_and_compliance",
            role_codes=("TECHNICAL_ADMIN", "PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN"),
            permission_keys=("platform.security.read", "platform.configuration.manage"),
            title=f"Vault Secret Created: {body.secret_name}",
            message=f"{actor.get('full_name') or actor.get('email')} added secret '{body.secret_name}' ({body.environment}/{body.secret_path}).",
            notif_type="vault_secret",
            category="Security",
            priority="normal",
            reference_id=str(res.get("id") or "") or None,
            reference_type="platform_vault_secret",
            action_url="/platform/vault",
            exclude_user_id=str(actor["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": res}


@router.put("/vault/secrets/{secret_id}")
async def rotate_platform_vault_secret(
    secret_id: str,
    body: VaultSecretUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.vault.crud.update")),
):
    res = await call_sp(
        "fn_platform_upsert_vault_secret",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s, %s::UUID",
        (
            secret_id,
            body.secret_name,
            body.secret_value,
            body.secret_path,
            _normalize_vault_type(body.secret_type),
            _normalize_vault_env(body.environment),
            body.description,
            _vault_enc_key(),
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to rotate secret"))
    await record_platform_audit(actor, "VAULT_SECRET_UPDATED", "platform_vault_secrets", secret_id, request=request)
    from app.services.supabase_client import sync_vault_secrets_to_environ
    await sync_vault_secrets_to_environ()
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="security_and_compliance",
            role_codes=("TECHNICAL_ADMIN", "PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN"),
            permission_keys=("platform.security.read", "platform.configuration.manage"),
            title=f"Vault Secret Rotated: {body.secret_name}",
            message=f"{actor.get('full_name') or actor.get('email')} rotated secret '{body.secret_name}' in {body.environment}.",
            notif_type="vault_secret",
            category="Security",
            priority="normal",
            reference_id=secret_id,
            reference_type="platform_vault_secret",
            action_url="/platform/vault",
            exclude_user_id=str(actor["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": res}


@router.get("/vault/secrets/{secret_id}/reveal")
async def reveal_platform_vault_secret(
    secret_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.vault.feature.reveal")),
):
    res = await call_sp(
        "fn_platform_reveal_vault_secret",
        "%s::UUID, %s, %s::UUID",
        (secret_id, _vault_enc_key(), actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Secret not found"))
    await record_platform_audit(actor, "VAULT_SECRET_REVEALED", "platform_vault_secrets", secret_id, request=request)
    return {"success": True, "data": res}


@router.delete("/vault/secrets/{secret_id}")
async def delete_platform_vault_secret(
    secret_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.vault.crud.delete")),
):
    res = await call_sp("fn_platform_delete_vault_secret", "%s::UUID", (secret_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Secret not found"))
    await record_platform_audit(actor, "VAULT_SECRET_DELETED", "platform_vault_secrets", secret_id, request=request)
    from app.services.supabase_client import sync_vault_secrets_to_environ
    await sync_vault_secrets_to_environ()
    return {"success": True, "data": res}


# ============================================================================
# PLATFORM CALENDAR
# ============================================================================
@router.get("/calendar")
async def list_platform_calendar_events(
    start_at: Optional[str] = Query(None),
    end_at: Optional[str] = Query(None),
    event_type: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    sort_by: str = Query("start_at"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("ASC"),
    _: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read")),
):
    sd = "DESC" if (sort_dir or sort_order or "ASC").upper() == "DESC" else "ASC"
    items = await call_sp(
        "fn_platform_list_calendar_events",
        "%s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s, %s, %s, %s",
        (start_at, end_at, event_type, search, sort_by or "start_at", sd),
    )
    return {"success": True, "data": items if isinstance(items, list) else []}


@router.post("/calendar")
async def create_platform_calendar_event(
    body: CalendarEventUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.calendar.crud.create")),
):
    res = await call_sp(
        "fn_platform_upsert_calendar_event",
        "%s::UUID, %s, %s, %s, %s, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::BOOLEAN, %s::UUID, %s, %s, %s, %s::UUID",
        (
            None,
            body.title,
            body.description,
            body.event_type,
            body.status,
            body.start_at,
            body.end_at,
            body.all_day,
            body.target_institute_id or actor.get("institute_id") or actor.get("org_id"),
            body.location,
            body.meeting_url,
            body.color_hex,
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save event"))
    await record_platform_audit(actor, "CALENDAR_EVENT_CREATED", "platform_calendar_events", str(res.get("id")), request=request)
    return {"success": True, "data": res}


@router.get("/calendar/{event_id}")
async def get_platform_calendar_event(
    event_id: str,
    actor: dict = Depends(require_platform_permission("platform.calendar.read", "platform.calendar.crud.read")),
):
    from app.platform.compat import compat_cal_get_schedule
    return await compat_cal_get_schedule(event_id, actor=actor)


@router.put("/calendar/{event_id}")
async def update_platform_calendar_event(
    event_id: str,
    body: CalendarEventUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.calendar.crud.update")),
):
    res = await call_sp(
        "fn_platform_upsert_calendar_event",
        "%s::UUID, %s, %s, %s, %s, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::BOOLEAN, %s::UUID, %s, %s, %s, %s::UUID",
        (
            event_id,
            body.title,
            body.description,
            body.event_type,
            body.status,
            body.start_at,
            body.end_at,
            body.all_day,
            body.target_institute_id or actor.get("institute_id") or actor.get("org_id"),
            body.location,
            body.meeting_url,
            body.color_hex,
            actor["id"],
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to update event"))
    await record_platform_audit(actor, "CALENDAR_EVENT_UPDATED", "platform_calendar_events", event_id, request=request)
    return {"success": True, "data": res}


@router.delete("/calendar/{event_id}")
async def delete_platform_calendar_event(
    event_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.calendar.crud.delete")),
):
    from app.services.db_pool import get_dynamic_hq_institute_id
    inst_id = str(actor.get("institute_id") or actor.get("org_id") or "").strip()
    if not inst_id:
        if actor.get("is_platform_owner") or actor.get("is_company_owner") or actor.get("all_institutes_scope"):
            inst_id = await get_dynamic_hq_institute_id()
        else:
            raise HTTPException(status_code=403, detail="Organization context required")
    res = await call_sp("fn_platform_delete_calendar_event", "%s::UUID, %s::UUID", (event_id, inst_id))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Event not found"))
    await record_platform_audit(actor, "CALENDAR_EVENT_DELETED", "platform_calendar_events", event_id, request=request)
    return {"success": True, "data": res}


# ============================================================================
# PLATFORM ANNOUNCEMENTS, PUBLIC WEBSITE PUBLISHING & SUBSCRIBERS
# ============================================================================
def _is_announcement_public(
    is_public: Optional[bool],
    target_scope: Optional[str],
    audience: Optional[List[str]],
) -> bool:
    if is_public:
        return True
    if str(target_scope or "").strip().lower() in ("public", "public_website"):
        return True
    for a in audience or []:
        if str(a or "").strip().lower() in ("public", "public_website", "website"):
            return True
    return False


async def _schedule_announcement_broadcast(
    ann_id: Optional[str],
    *,
    is_public: bool,
    status: str,
    notify_subscribers: bool,
    request: Request,
    await_in_tests: bool = False,
) -> Optional[Dict[str, Any]]:
    if not ann_id or not is_public or not notify_subscribers:
        return None
    if str(status or "").strip().lower() != "published":
        return None
    from app.services.announcement_broadcast_service import dispatch_public_announcement_emails

    fwd_host = (request.headers.get("x-forwarded-host") or request.headers.get("host") or "").split(",")[0].strip()
    proto = (request.headers.get("x-forwarded-proto") or request.url.scheme or "https").split(",")[0].strip()
    site_origin = f"{proto}://{fwd_host}".rstrip("/") if fwd_host else None
    if await_in_tests or os.environ.get("TESTING") == "1":
        return await dispatch_public_announcement_emails(ann_id, force_resend=False, site_origin=site_origin)
    asyncio.create_task(
        dispatch_public_announcement_emails(ann_id, force_resend=False, site_origin=site_origin)
    )
    return None


@router.get("/announcements")
async def list_platform_announcements(
    search: Optional[str] = Query(None),
    category: Optional[str] = Query(None),
    priority: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    is_public: Optional[bool] = Query(None),
    division: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=200),
    sort_by: str = Query("created_at"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("DESC"),
    _: dict = Depends(require_platform_permission("platform.notifications.read")),
):
    sd = "ASC" if (sort_dir or sort_order or "DESC").upper() == "ASC" else "DESC"
    data = await call_sp(
        "fn_platform_list_announcements",
        "%s, %s, %s, %s, %s::INT, %s::INT, %s, %s, %s::BOOLEAN, %s",
        (search, category, priority, status, page, page_size, sort_by or "created_at", sd, is_public, division),
    )
    return {"success": True, "data": data or {"items": [], "total": 0, "page": page, "page_size": page_size}}


@router.get("/announcements/taxonomies")
async def list_announcement_taxonomies(
    _: dict = Depends(require_platform_permission("platform.notifications.read")),
):
    data = await call_sp("fn_platform_list_announcement_taxonomies")
    return {"success": True, "data": data or {"categories": [], "divisions": []}}


@router.post("/announcements/taxonomies")
async def upsert_announcement_taxonomy(
    body: AnnouncementTaxonomyUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    if body.id and not _safe_uuid(body.id):
        raise HTTPException(status_code=422, detail="Invalid taxonomy id format")
    res = await call_sp(
        "fn_platform_upsert_announcement_taxonomy",
        "%s, %s::UUID, %s, %s, %s, %s::INT, %s",
        (body.key_code, _safe_uuid(body.id), body.value_code, body.value_name, body.description, body.sort_order, body.status),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save taxonomy"))
    await record_platform_audit(actor, "ANNOUNCEMENT_TAXONOMY_SAVED", "platform_lookup_values", str((res.get("data") or {}).get("id") or ""), request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/announcements/taxonomies/{item_id}")
async def delete_announcement_taxonomy(
    item_id: str,
    key_code: Optional[str] = Query(None),
    request: Request = None,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    uid = _safe_uuid(item_id)
    if not uid:
        raise HTTPException(status_code=404, detail="Taxonomy item not found")
    res = await call_sp("fn_platform_delete_announcement_taxonomy", "%s, %s::UUID", (key_code, uid))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail="Taxonomy item not found")
    await record_platform_audit(actor, "ANNOUNCEMENT_TAXONOMY_DELETED", "platform_lookup_values", uid, request=request)
    return {"success": True}


@router.post("/announcements/subscribers/{sub_id}/verify")
async def verify_announcement_subscriber(
    sub_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    uid = _safe_uuid(sub_id)
    if not uid:
        raise HTTPException(status_code=404, detail="Subscriber not found")
    res = await call_sp("fn_platform_verify_subscriber", "%s::UUID", (uid,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail="Subscriber not found")
    await record_platform_audit(actor, "SUBSCRIBER_VERIFIED", "website_newsletter_subscribers", uid, request=request)
    return {"success": True, "data": res.get("data")}


@router.get("/announcements/subscribers")
async def list_announcement_subscribers(
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    scope: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=200),
    _: dict = Depends(require_platform_permission("platform.notifications.read")),
):
    data = await call_sp(
        "fn_platform_list_subscribers",
        "%s, %s, %s, %s::INT, %s::INT",
        (search, status, scope, page, page_size),
    )
    return {"success": True, "data": data or {"items": [], "total": 0, "stats": {}}}


@router.post("/announcements/subscribers")
async def create_announcement_subscriber(
    body: SubscriberUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    res = await call_sp(
        "fn_platform_upsert_subscriber",
        "%s::UUID, %s, %s, %s, %s, %s::JSONB, %s",
        (
            None,
            body.email,
            body.full_name,
            body.status,
            body.subscription_scope,
            json.dumps(body.preferred_categories or ["all"]),
            body.source_page or "portal_admin",
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save subscriber"))
    await record_platform_audit(actor, "SUBSCRIBER_CREATED", "website_newsletter_subscribers", str((res.get("data") or {}).get("id") or ""), request=request)
    return {"success": True, "data": res.get("data")}


@router.post("/announcements/subscribers/bulk-import")
async def bulk_import_announcement_subscribers(
    body: SubscriberBulkImportRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    imported = 0
    invalid = 0
    for raw in body.emails:
        em = str(raw or "").strip().lower()
        if "@" not in em or "." not in em.split("@")[-1]:
            invalid += 1
            continue
        r = await call_sp(
            "fn_platform_upsert_subscriber",
            "%s::UUID, %s, %s, %s, %s, %s::JSONB, %s",
            (None, em, None, "subscribed", body.subscription_scope, json.dumps(body.preferred_categories or ["all"]), "portal_bulk_import"),
        )
        if isinstance(r, dict) and r.get("success"):
            imported += 1
    await record_platform_audit(actor, "SUBSCRIBERS_BULK_IMPORT", "website_newsletter_subscribers", None, request=request, metadata={"imported": imported, "invalid": invalid})
    return {"success": True, "data": {"imported": imported, "invalid": invalid}}


@router.put("/announcements/subscribers/{sub_id}")
async def update_announcement_subscriber(
    sub_id: str,
    body: SubscriberUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    res = await call_sp(
        "fn_platform_upsert_subscriber",
        "%s::UUID, %s, %s, %s, %s, %s::JSONB, %s",
        (
            sub_id,
            body.email,
            body.full_name,
            body.status,
            body.subscription_scope,
            json.dumps(body.preferred_categories or ["all"]),
            body.source_page or "portal_admin",
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Subscriber not found"))
    await record_platform_audit(actor, "SUBSCRIBER_UPDATED", "website_newsletter_subscribers", sub_id, request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/announcements/subscribers/{sub_id}")
async def delete_announcement_subscriber(
    sub_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    res = await call_sp("fn_platform_delete_subscriber", "%s::UUID", (sub_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Subscriber not found"))
    await record_platform_audit(actor, "SUBSCRIBER_DELETED", "website_newsletter_subscribers", sub_id, request=request)
    return {"success": True, "data": res}


@router.post("/announcements/subscribers/bulk-action")
async def bulk_action_announcement_subscribers(
    body: SubscriberBulkActionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    res = await call_sp(
        "fn_platform_bulk_subscribers",
        "%s::UUID[], %s",
        (body.subscriber_ids, body.action),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Bulk action failed"))
    await record_platform_audit(actor, f"SUBSCRIBERS_BULK_{body.action.upper()}", "website_newsletter_subscribers", None, request=request, metadata={"count": len(body.subscriber_ids)})
    return {"success": True, "data": res}


@router.get("/announcements/subscribers/export")
async def export_announcement_subscribers_csv(
    status: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.notifications.read")),
):
    import io
    data = await call_sp("fn_platform_list_subscribers", "%s, %s, %s, %s::INT, %s::INT", (None, status, None, 1, 5000)) or {}
    items = data.get("items") or []
    buf = io.StringIO()
    w = SafeCsvWriter(buf)
    w.writerow(["Email", "Full Name", "Status", "Scope", "Source Page", "Emails Sent", "Last Notified At", "Subscribed At"])
    for r in items:
        w.writerow([
            r.get("email") or "",
            r.get("full_name") or "",
            r.get("status") or "",
            r.get("subscription_scope") or "",
            r.get("source_page") or "",
            r.get("emails_sent_count") or 0,
            r.get("last_notified_at") or "",
            r.get("created_at") or "",
        ])
    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": 'attachment; filename="shamiit_announcement_subscribers.csv"'},
    )


@router.get("/announcements/page-config")
async def get_public_announcements_page_config(
    _: dict = Depends(require_platform_permission("platform.notifications.read")),
):
    row = await exec_one("SELECT * FROM public.website_pages WHERE page_key = 'announcements' LIMIT 1;")
    return {"success": True, "data": row or {}}


@router.put("/announcements/page-config")
async def update_public_announcements_page_config(
    body: PublicAnnouncementPageConfigRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    payload = body.model_dump(exclude_none=True)
    if not payload:
        raise HTTPException(status_code=400, detail="No page configuration fields provided")
    sets: List[str] = []
    params: List[Any] = []
    for k, v in payload.items():
        if k == "sections_json":
            sets.append("sections_json = %s::jsonb")
            params.append(json.dumps(v))
        else:
            sets.append(f"{k} = %s")
            params.append(v)
    sets.append("updated_by = %s::uuid")
    params.append(actor["id"])
    sets.append("updated_at = NOW()")
    params.append("announcements")
    row = await exec_one(
        f"UPDATE public.website_pages SET {', '.join(sets)} WHERE page_key = %s RETURNING *;",
        tuple(params),
    )
    try:
        from app.routers.website_cms import _invalidate_seo_ssr_cache
        await _invalidate_seo_ssr_cache()
    except Exception:
        pass
    await record_platform_audit(actor, "ANNOUNCEMENTS_PAGE_CMS_UPDATED", "website_pages", "announcements", request=request)
    return {"success": True, "data": row}


@router.post("/announcements/{ann_id}/notify-subscribers")
async def notify_public_announcement_subscribers(
    ann_id: str,
    body: Optional[AnnouncementBroadcastRequest] = None,
    request: Request = None,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    from app.services.announcement_broadcast_service import dispatch_public_announcement_emails
    fwd_host = (request.headers.get("x-forwarded-host") or request.headers.get("host") or "").split(",")[0].strip() if request else ""
    proto = (request.headers.get("x-forwarded-proto") or request.url.scheme or "https").split(",")[0].strip() if request else "https"
    site_origin = f"{proto}://{fwd_host}".rstrip("/") if fwd_host else None
    result = await dispatch_public_announcement_emails(
        ann_id,
        force_resend=bool(body.force_resend) if body else False,
        site_origin=site_origin,
    )
    if not result.get("found"):
        raise HTTPException(status_code=404, detail="Announcement not found")
    await record_platform_audit(actor, "ANNOUNCEMENT_SUBSCRIBER_BLAST", "platform_announcements", ann_id, request=request, metadata=result)
    return {"success": True, "data": result}


@router.get("/announcements/{ann_id}/deliveries")
async def list_announcement_email_deliveries(
    ann_id: str,
    _: dict = Depends(require_platform_permission("platform.notifications.read")),
):
    rows = await call_sp("fn_platform_list_announcement_deliveries", "%s::UUID", (ann_id,))
    safe_rows = rows if isinstance(rows, list) else []
    return {
        "success": True,
        "items": safe_rows,
        "data": {"items": safe_rows, "deliveries": safe_rows, "total": len(safe_rows)},
    }


@router.post("/announcements")
async def create_platform_announcement(
    body: AnnouncementUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    eff_public = _is_announcement_public(body.is_public, body.target_scope, body.audience)
    eff_scope = "public" if (eff_public and str(body.target_scope or "").lower() not in ("all_institutes", "selected_institutes", "internal_staff")) else body.target_scope
    meta = dict(body.metadata or {})
    if body.audience is not None:
        meta["audience"] = body.audience
    divs = [str(d).strip().lower() for d in (body.division_tags or ["corporate"]) if str(d).strip()] or ["corporate"]
    atts = body.attachments or []
    res = await call_sp(
        "fn_platform_upsert_announcement_ext",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s::UUID[], %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::UUID, %s::BOOLEAN, %s, %s, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::JSONB, %s::BOOLEAN, %s::JSONB, %s, %s::JSONB, %s, %s, %s",
        (
            None,
            body.title,
            body.body,
            body.category,
            body.priority,
            body.status,
            eff_scope,
            body.target_institute_ids,
            body.scheduled_at,
            body.expires_at,
            actor["id"],
            eff_public,
            body.slug,
            body.summary,
            body.cover_image_url,
            body.cta_label,
            body.cta_url,
            body.is_pinned,
            body.notify_subscribers,
            json.dumps(meta),
            body.is_featured,
            json.dumps(divs),
            body.video_url,
            json.dumps(atts),
            body.seo_title,
            body.seo_description,
            body.seo_keywords,
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to publish announcement"))
    ann_id = str(res.get("id") or "")
    await record_platform_audit(actor, "ANNOUNCEMENT_CREATED", "platform_announcements", ann_id, request=request)
    if eff_public:
        try:
            from app.routers.website_cms import _invalidate_seo_ssr_cache
            await _invalidate_seo_ssr_cache()
        except Exception:
            pass
    try:
        if str(body.status or "").lower() in ("published", "active", "live"):
            from app.services.notification_hub import emit_notification
            await emit_notification(
                title=f"Announcement: {body.title}",
                message=(body.body or body.title)[:280],
                notif_type="announcement",
                category="Announcement",
                priority=(body.priority or "normal").lower(),
                reference_id=ann_id or None,
                reference_type="platform_announcement",
                action_url="/platform/announcements",
                portal_scope="platform",
                actor_id=str(actor.get("id") or "") or None,
                actor_name=actor.get("full_name") or actor.get("email"),
                dedupe_key=f"plat_ann:{ann_id}" if ann_id else None,
            )
    except Exception:
        pass
    await _schedule_announcement_broadcast(
        ann_id,
        is_public=eff_public,
        status=body.status,
        notify_subscribers=body.notify_subscribers,
        request=request,
    )
    return {"success": True, "data": res}


@router.put("/announcements/{ann_id}")
async def update_platform_announcement(
    ann_id: str,
    body: AnnouncementUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.notifications.manage")),
):
    eff_public = _is_announcement_public(body.is_public, body.target_scope, body.audience)
    eff_scope = "public" if (eff_public and str(body.target_scope or "").lower() not in ("all_institutes", "selected_institutes", "internal_staff")) else body.target_scope
    meta = dict(body.metadata or {})
    if body.audience is not None:
        meta["audience"] = body.audience
    divs = [str(d).strip().lower() for d in (body.division_tags or ["corporate"]) if str(d).strip()] or ["corporate"]
    atts = body.attachments or []
    res = await call_sp(
        "fn_platform_upsert_announcement_ext",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s::UUID[], %s::TIMESTAMPTZ, %s::TIMESTAMPTZ, %s::UUID, %s::BOOLEAN, %s, %s, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::JSONB, %s::BOOLEAN, %s::JSONB, %s, %s::JSONB, %s, %s, %s",
        (
            ann_id,
            body.title,
            body.body,
            body.category,
            body.priority,
            body.status,
            eff_scope,
            body.target_institute_ids,
            body.scheduled_at,
            body.expires_at,
            actor["id"],
            eff_public,
            body.slug,
            body.summary,
            body.cover_image_url,
            body.cta_label,
            body.cta_url,
            body.is_pinned,
            body.notify_subscribers,
            json.dumps(meta),
            body.is_featured,
            json.dumps(divs),
            body.video_url,
            json.dumps(atts),
            body.seo_title,
            body.seo_description,
            body.seo_keywords,
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to update announcement"))
    await record_platform_audit(actor, "ANNOUNCEMENT_UPDATED", "platform_announcements", ann_id, request=request)
    try:
        from app.routers.website_cms import _invalidate_seo_ssr_cache
        await _invalidate_seo_ssr_cache()
    except Exception:
        pass
    await _schedule_announcement_broadcast(
        ann_id,
        is_public=eff_public,
        status=body.status,
        notify_subscribers=body.notify_subscribers,
        request=request,
    )
    return {"success": True, "data": res}


@router.delete("/announcements/{ann_id}")
async def delete_platform_announcement(
    ann_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.announcements.crud.delete")),
):
    res = await call_sp("fn_platform_delete_announcement", "%s::UUID", (ann_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Announcement not found"))
    await record_platform_audit(actor, "ANNOUNCEMENT_DELETED", "platform_announcements", ann_id, request=request)
    try:
        from app.routers.website_cms import _invalidate_seo_ssr_cache
        await _invalidate_seo_ssr_cache()
    except Exception:
        pass
    return {"success": True, "data": res}


# ============================================================================
# PLATFORM DIRECT MESSAGING
# ============================================================================
@router.get("/messages/threads")
async def list_platform_message_threads(actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.messages.crud.read"))):
    threads = await call_sp("fn_platform_list_message_threads", "%s::UUID", (actor["id"],))
    return {"success": True, "data": threads if isinstance(threads, list) else []}


@router.post("/messages/threads")
async def create_platform_message_thread(
    body: MessageThreadCreateRequest,
    actor: dict = Depends(require_platform_permission("platform.messages.crud.create")),
):
    res = await call_sp(
        "fn_platform_create_message_thread",
        "%s::UUID, %s::UUID[], %s, %s",
        (actor["id"], body.participant_ids, body.title, body.initial_message),
    )
    return {"success": True, "data": res}


@router.get("/messages/threads/{thread_id}")
async def get_platform_thread_messages(thread_id: str, actor: dict = Depends(require_platform_permission("platform.messages.read", "platform.messages.crud.read"))):
    res = await call_sp("fn_platform_get_thread_messages", "%s::UUID, %s::UUID", (thread_id, actor["id"]))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=403, detail=(res or {}).get("error", "Access denied"))
    return {"success": True, "data": res.get("messages") or []}


@router.post("/messages/threads/{thread_id}/send")
async def send_platform_thread_message(
    thread_id: str,
    body: MessageSendRequest,
    actor: dict = Depends(require_platform_permission("platform.messages.crud.create")),
):
    if not body.content.strip():
        raise HTTPException(status_code=400, detail="Message content cannot be empty")
    res = await call_sp("fn_platform_send_message", "%s::UUID, %s::UUID, %s", (thread_id, actor["id"], body.content))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=403, detail=(res or {}).get("error", "Failed to send message"))
    return {"success": True, "data": res}


# ============================================================================
# PLATFORM AI INTELLIGENCE CHAT
# ============================================================================
@router.get("/ai-chat/conversations")
async def list_platform_ai_conversations(actor: dict = Depends(require_platform_permission("platform.ai.use", "platform.ai.crud.read"))):
    items = await call_sp("fn_platform_list_ai_conversations", "%s::UUID", (actor["id"],))
    return {"success": True, "data": items if isinstance(items, list) else []}


@router.get("/ai-chat/conversations/{conversation_id}")
async def get_platform_ai_messages(conversation_id: str, actor: dict = Depends(require_platform_permission("platform.ai.use", "platform.ai.crud.read"))):
    res = await call_sp("fn_platform_get_ai_messages", "%s::UUID, %s::UUID", (conversation_id, actor["id"]))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Conversation not found"))
    return {"success": True, "data": res.get("messages") or []}


@router.delete("/ai-chat/conversations/{conversation_id}")
async def delete_platform_ai_conversation(conversation_id: str, actor: dict = Depends(require_platform_permission("platform.ai.crud.delete"))):
    res = await call_sp("fn_platform_delete_ai_conversation", "%s::UUID, %s::UUID", (conversation_id, actor["id"]))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Conversation not found"))
    return {"success": True, "data": res}


@router.post("/ai-chat/send")
async def send_platform_ai_message(body: AiChatSendRequest, actor: dict = Depends(require_platform_permission("platform.ai.crud.create", "platform.ai.use"))):
    prompt = body.message.strip()
    if not prompt:
        raise HTTPException(status_code=400, detail="Message cannot be empty")

    from app.services.platform_ai_tools import (
        actor_has_any_permission,
        run_platform_ai_chat,
    )

    history: List[Dict[str, str]] = []
    if body.conversation_id:
        prev = await call_sp("fn_platform_get_ai_messages", "%s::UUID, %s::UUID", (body.conversation_id, actor["id"]))
        if isinstance(prev, dict) and prev.get("success"):
            for m in (prev.get("messages") or [])[-12:]:
                history.append({"role": str(m.get("role") or "user"), "content": str(m.get("content") or "")})

    ai_result = await run_platform_ai_chat(actor=actor, prompt=prompt, history=history)
    reply_text = ai_result.get("reply") or "Unable to generate a response."

    kpis: Dict[str, Any] = ai_result.get("telemetry") or {}
    if not kpis and actor_has_any_permission(actor, ("platform.dashboard.read", "platform.analytics.read")):
        summary = await call_sp("fn_platform_get_dashboard_summary", "%s::INT, %s::TIMESTAMPTZ, %s::TIMESTAMPTZ", (30, None, None)) or {}
        kpis = summary.get("kpis") or {}

    saved = await call_sp(
        "fn_platform_save_ai_turn",
        "%s::UUID, %s::UUID, %s, %s, %s, %s::JSONB",
        (
            body.conversation_id,
            actor["id"],
            body.title,
            prompt,
            reply_text,
            json.dumps({
                "kpis": kpis,
                "provider": ai_result.get("provider"),
                "model": ai_result.get("model"),
                "tools_used": ai_result.get("tools_used") or [],
            }),
        ),
    )
    if not isinstance(saved, dict) or not saved.get("success"):
        raise HTTPException(status_code=400, detail=(saved or {}).get("error", "Failed to save conversation"))

    return {
        "success": True,
        "data": {
            "conversation_id": saved.get("conversation_id"),
            "reply": reply_text,
            "provider": ai_result.get("provider"),
            "model": ai_result.get("model"),
            "tools_used": ai_result.get("tools_used") or [],
            "granted_tools": ai_result.get("granted_tools") or [],
            "telemetry": kpis,
        },
    }
