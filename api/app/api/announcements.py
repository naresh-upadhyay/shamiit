from fastapi import APIRouter, Depends, HTTPException, Query
from typing import Optional, List
from datetime import datetime, timezone
from pydantic import BaseModel

from app.middleware.auth import get_current_user, require_permission, is_cross_institution_caller, resolve_institute_id
from app.services.supabase_client import get_supabase

router = APIRouter()

require_super_admin_or_director = require_permission("notices.screen.main.view", "notices.screen.main.read")
require_announcement_writer = require_permission(
    "notices.screen.main.create",
    "notices.screen.main.update",
    "notices.screen.main.delete",
    "notices.feature.publish_approve",
)

# ===========================================================
# Schemas
# ===========================================================
class AnnouncementCreate(BaseModel):
    title: str
    description: Optional[str] = None
    audience: List[str]
    institute_id: Optional[str] = None # NULL means 'All Institutions'
    priority: Optional[str] = "Medium"
    status: Optional[str] = "Draft"
    scheduled_at: Optional[datetime] = None
    published_at: Optional[datetime] = None
    expires_at: Optional[datetime] = None

class AnnouncementUpdate(BaseModel):
    title: Optional[str] = None
    description: Optional[str] = None
    audience: Optional[List[str]] = None
    institute_id: Optional[str] = None
    priority: Optional[str] = None
    status: Optional[str] = None
    scheduled_at: Optional[datetime] = None
    published_at: Optional[datetime] = None
    expires_at: Optional[datetime] = None

# ===========================================================
# Endpoints (Using Unified notifications table)
# ===========================================================

@router.get("/stats")
async def get_announcement_stats(
    institute_id: Optional[str] = Query(None),
    user=Depends(require_super_admin_or_director),
):
    from app.services.db_pool import call_sp

    is_cross_inst = is_cross_institution_caller(user)
    target_inst: Optional[str] = None
    if not is_cross_inst:
        target_inst = resolve_institute_id(user)
    elif institute_id and institute_id not in ("All Institutions", "Global"):
        target_inst = institute_id

    data = await call_sp("fn_announcements_stats", "%s::UUID", (target_inst,)) or {
        "total": 0, "published": 0, "scheduled": 0, "draft": 0, "expired": 0, "audience_breakdown": {"All": 0}
    }
    return {"success": True, "data": data}


from app.utils.sanitizer import sanitize_search_input


@router.get("")
async def list_announcements(
    status: Optional[str] = Query(None),
    priority: Optional[str] = Query(None),
    audience: Optional[str] = Query(None),
    institute_id: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(10, ge=1, le=100),
    sort_by: Optional[str] = Query("created_at"),
    sort_order: Optional[str] = Query("desc"),
    user=Depends(require_super_admin_or_director),
):
    from app.services.db_pool import call_sp

    is_cross_inst = is_cross_institution_caller(user)
    target_inst: Optional[str] = None
    if not is_cross_inst:
        target_inst = resolve_institute_id(user, None if institute_id in (None, "", "All Institutions", "Global") else institute_id)
    elif institute_id and institute_id not in ("All Institutions", "Global"):
        target_inst = institute_id

    clean_aud = sanitize_search_input(audience) if audience else None
    clean_search = sanitize_search_input(search) if search else None
    data = await call_sp(
        "fn_announcements_list",
        "%s::UUID, %s, %s, %s, %s, %s::INT, %s::INT, %s, %s",
        (target_inst, status, priority, clean_aud, clean_search, page, page_size, sort_by or "created_at", sort_order or "desc"),
    ) or {"announcements": [], "total_records": 0}
    return {"success": True, "data": data}


@router.post("")
async def create_announcement(announcement: AnnouncementCreate, user=Depends(require_announcement_writer)):
    import json
    from app.services.db_pool import call_sp

    is_cross_inst = is_cross_institution_caller(user)
    target_institute = (
        announcement.institute_id
        if is_cross_inst
        else resolve_institute_id(user, announcement.institute_id)
    )
    payload = {
        "title": announcement.title,
        "description": announcement.description or announcement.title,
        "priority": (announcement.priority or "Medium").lower(),
        "status": announcement.status or "Published",
        "institute_id": target_institute,
        "actor_id": str(user.get("id")) if user.get("id") else None,
        "actor_name": user.get("full_name"),
        "audience": announcement.audience or [],
    }
    created_ann = await call_sp("fn_announcements_create", "%s::JSONB", (json.dumps(payload),))
    if not isinstance(created_ann, dict) or not created_ann.get("id"):
        raise HTTPException(status_code=500, detail="Failed to create announcement")

    if target_institute and announcement.audience and str(announcement.status or "Published").lower() in ("published", "active"):
        try:
            from app.services.notification_hub import emit_role_notifications
            await emit_role_notifications(
                institute_id=target_institute,
                roles=[str(a).strip().lower() for a in announcement.audience if a],
                title=announcement.title,
                message=announcement.description or announcement.title,
                notif_type="announcement",
                category="announcement",
                priority=(announcement.priority or "normal").lower(),
                reference_id=str(created_ann.get("id") or "") or None,
                reference_type="announcement",
                action_url="/admin/notices",
                portal_scope="all",
                exclude_user_id=str(user.get("id") or "") or None,
            )
        except Exception:
            pass
    return {"success": True, "data": created_ann}


@router.put("/{id}")
async def update_announcement(id: str, announcement: AnnouncementUpdate, user=Depends(require_announcement_writer)):
    import json
    from app.services.db_pool import call_sp

    is_cross_inst = is_cross_institution_caller(user)
    caller_institute = None if is_cross_inst else resolve_institute_id(user)
    payload: dict = {}
    if announcement.title is not None:
        payload["title"] = announcement.title
    if announcement.description is not None:
        payload["description"] = announcement.description
    if announcement.priority is not None:
        payload["priority"] = announcement.priority.lower()
    if announcement.status is not None:
        payload["status"] = announcement.status
    if announcement.audience is not None:
        payload["audience"] = announcement.audience
    if announcement.scheduled_at is not None:
        payload["scheduled_at"] = announcement.scheduled_at.isoformat()
    if announcement.published_at is not None:
        payload["published_at"] = announcement.published_at.isoformat()
    if announcement.expires_at is not None:
        payload["expires_at"] = announcement.expires_at.isoformat()
    if announcement.institute_id is not None and is_cross_inst:
        payload["institute_id"] = announcement.institute_id

    res = await call_sp(
        "fn_announcements_update",
        "%s::UUID, %s::JSONB, %s::UUID, %s::BOOLEAN",
        (id, json.dumps(payload), caller_institute, is_cross_inst),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 404), detail=res.get("error") or "Announcement not found")
    return {"success": True, "data": res.get("data")}


@router.delete("/{id}")
async def delete_announcement(id: str, user=Depends(require_super_admin_or_director)):
    from app.services.db_pool import call_sp

    is_cross_inst = is_cross_institution_caller(user)
    caller_institute = None if is_cross_inst else resolve_institute_id(user)
    res = await call_sp(
        "fn_announcements_delete",
        "%s::UUID, %s::UUID, %s::BOOLEAN",
        (id, caller_institute, is_cross_inst),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 404), detail=res.get("error") or "Announcement not found")
    return {"success": True, "message": "Announcement deleted successfully"}
