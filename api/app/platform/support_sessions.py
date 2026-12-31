"""
Controlled Institute Support Access Endpoints (Zero Password Impersonation)
"""

from __future__ import annotations

import logging
from typing import List, Optional

logger = logging.getLogger(__name__)

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from pydantic import BaseModel

from app.core.platform_security import (
    enforce_platform_institute_scope,
    get_authorized_support_session,
    record_platform_audit,
    require_platform_permission,
)
from app.services.db_pool import call_sp

router = APIRouter(prefix="/support-sessions", tags=["Platform Support Sessions"])


class SupportSessionCreateRequest(BaseModel):
    institute_id: str
    reason: str
    permission_keys: List[str]
    duration_minutes: int = 30
    target_context_role: str = "institute_support_viewer"
    ticket_id: Optional[str] = None


class SupportSessionDecisionRequest(BaseModel):
    decision: str  # approve | reject
    note: Optional[str] = None


class SupportSessionEndRequest(BaseModel):
    reason: Optional[str] = None


@router.get("")
async def list_support_sessions(
    institute_id: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    mine_only: bool = Query(False),
    search: Optional[str] = Query(None),
    sort_by: str = Query("created_at"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("DESC"),
    actor: dict = Depends(require_platform_permission("platform.support.read", "platform.support.crud.read")),
):
    if institute_id:
        enforce_platform_institute_scope(actor, institute_id)
    sd = "ASC" if (sort_dir or sort_order or "DESC").upper() == "ASC" else "DESC"
    data = await call_sp(
        "fn_platform_list_support_sessions_v2",
        "%s::UUID, %s, %s::UUID, %s, %s, %s",
        (institute_id, status, actor["id"] if mine_only else None, search, sort_by or "created_at", sd),
    )
    return {"success": True, "data": data or {"sessions": [], "permission_definitions": []}}


@router.post("")
async def create_support_session(
    body: SupportSessionCreateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.support.create")),
):
    enforce_platform_institute_scope(actor, body.institute_id)
    ip = request.headers.get("x-forwarded-for") or (request.client.host if request.client else None)
    ua = request.headers.get("user-agent")
    res = await call_sp(
        "fn_platform_create_support_session",
        "%s::UUID, %s::UUID, %s, %s::TEXT[], %s::INT, %s, %s::UUID, %s, %s",
        (
            actor["id"],
            body.institute_id,
            body.reason,
            body.permission_keys,
            body.duration_minutes,
            body.target_context_role,
            body.ticket_id,
            ip,
            ua,
        ),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to create support session"))
    try:
        from app.services.notification_hub import emit_batch_notifications
        from app.services.db_pool import exec_sql
        sess = res.get("session") or {}
        sid = str(sess.get("id") or "")
        approvers = await exec_sql(
            """
            SELECT DISTINCT id::TEXT AS id FROM public.platform_users
            WHERE is_active = TRUE
              AND (LOWER(COALESCE(role, '')) IN ('company_owner', 'platform_owner', 'super_admin') OR is_system_root = TRUE)
            LIMIT 25;
            """
        ) or []
        await emit_batch_notifications(
            user_ids=[a["id"] for a in approvers if a.get("id")],
            title="Support Session Approval Requested",
            message=f"{actor.get('full_name') or 'Support Engineer'} requested access: {body.reason}",
            notif_type="support_access_approval",
            category="Support",
            priority="high",
            institute_id=body.institute_id,
            reference_id=sid or None,
            reference_type="support_session",
            portal_scope="platform",
            actor_id=str(actor["id"]),
            actor_name=actor.get("full_name"),
            exclude_user_id=str(actor["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": res["session"]}


@router.get("/{session_id}")
async def get_support_session_detail(
    session_id: str,
    actor: dict = Depends(require_platform_permission("platform.support.read", "platform.support.crud.read")),
):
    data = await call_sp("fn_platform_get_support_session_detail", "%s::UUID", (session_id,))
    if not isinstance(data, dict) or not data.get("found"):
        raise HTTPException(status_code=404, detail="Support session not found")
    inst_id = str((data.get("session") or {}).get("institute_id") or "")
    if inst_id:
        enforce_platform_institute_scope(actor, inst_id)
    return {"success": True, "data": data}


@router.post("/{session_id}/decide")
async def decide_support_session(
    session_id: str,
    body: SupportSessionDecisionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.support.approve", "platform.support.crud.update")),
):
    dec = (body.decision or "").strip().lower()
    if dec in ("reject", "rejected") and not (body.note or "").strip():
        raise HTTPException(status_code=400, detail="Rejection reason/note is required when rejecting support access")

    from app.services.db_pool import exec_sql
    srows = await exec_sql(
        "SELECT platform_user_id::TEXT AS requested_by, institute_id::TEXT AS institute_id FROM public.support_sessions WHERE id = %s::UUID LIMIT 1;",
        (session_id,),
    ) or []
    if not srows:
        raise HTTPException(status_code=404, detail="Support session not found")
    if srows[0].get("institute_id"):
        enforce_platform_institute_scope(actor, str(srows[0]["institute_id"]))

    res = await call_sp(
        "fn_platform_decide_support_session",
        "%s::UUID, %s::UUID, %s, %s",
        (session_id, actor["id"], body.decision, body.note),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Decision failed"))

    try:
        from app.services.notification_hub import emit_notification
        req_uid = str(srows[0].get("requested_by") or "")
        is_approved = dec in ("approve", "approved")
        if req_uid and req_uid != str(actor["id"]):
            await emit_notification(
                title=f"Support Session {'Approved' if is_approved else 'Rejected'}",
                message=body.note or f"Your support session request was {'approved' if is_approved else 'rejected'}.",
                notif_type="support_access_approval",
                category="Support",
                priority="high" if is_approved else "normal",
                institute_id=srows[0].get("institute_id"),
                user_id=req_uid,
                reference_id=session_id,
                reference_type="support_session",
                action_url=f"/platform/support-sessions/{session_id}",
                portal_scope="platform",
                actor_id=str(actor["id"]),
                actor_name=actor.get("full_name"),
            )
    except Exception as exc:
        logger.warning("[SupportSession] notification error: %s", exc)

    await record_platform_audit(
        actor,
        f"SUPPORT_SESSION_{dec.upper()}",
        "support_sessions",
        session_id,
        target_institute_id=srows[0].get("institute_id"),
        reason=body.note,
        request=request,
    )
    return {"success": True, "data": res}


@router.post("/{session_id}/end")
async def end_support_session(
    session_id: str,
    request: Request,
    body: Optional[SupportSessionEndRequest] = None,
    actor: dict = Depends(require_platform_permission("platform.support.create")),
):
    reason = body.reason if body else "Ended by platform actor"
    res = await call_sp(
        "fn_platform_end_support_session",
        "%s::UUID, %s::UUID, %s, %s",
        (session_id, actor["id"], "end", reason),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to end session"))
    await record_platform_audit(actor, "SUPPORT_SESSION_ENDED", "support_sessions", session_id, reason=reason, request=request)
    return {"success": True, "data": res}


@router.post("/{session_id}/revoke")
async def revoke_support_session(
    session_id: str,
    request: Request,
    body: Optional[SupportSessionEndRequest] = None,
    actor: dict = Depends(require_platform_permission("platform.support.approve", "platform.support.crud.delete", "platform.support.crud.update")),
):
    reason = body.reason if body else "Revoked by platform approver"
    res = await call_sp(
        "fn_platform_end_support_session",
        "%s::UUID, %s::UUID, %s, %s",
        (session_id, actor["id"], "revoke", reason),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to revoke session"))
    await record_platform_audit(actor, "SUPPORT_SESSION_REVOKED", "support_sessions", session_id, reason=reason, request=request)
    return {"success": True, "data": res}


@router.get("/{session_id}/validate")
async def validate_active_support_session(
    session_id: str,
    actor: dict = Depends(require_platform_permission("platform.support.read", "platform.support.crud.read")),
):
    res = await call_sp(
        "fn_platform_validate_support_session",
        "%s::UUID, %s::UUID",
        (session_id, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("valid"):
        raise HTTPException(status_code=403, detail=(res or {}).get("error", "Session is not active"))
    return {"success": True, "data": res}


class SupportSessionBulkRequest(BaseModel):
    session_ids: List[str]
    action: str  # approve | reject | end | revoke
    note: Optional[str] = None


@router.post("/bulk-action")
async def bulk_action_support_sessions(
    body: SupportSessionBulkRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.support.approve", "platform.support.crud.update")),
):
    if not body.session_ids:
        raise HTTPException(status_code=400, detail="Select at least one support session")
    act = (body.action or "").strip().lower()
    if act not in ("approve", "reject", "end", "revoke"):
        raise HTTPException(status_code=400, detail="Unsupported support session action")
    if act == "reject" and not (body.note or "").strip():
        raise HTTPException(status_code=400, detail="Rejection reason/note is required")
    sp_res = await call_sp("fn_platform_bulk_action_support_sessions", "%s::UUID[], %s, %s, %s::UUID", (body.session_ids, act, body.note, actor["id"])) or {}
    results = sp_res.get("results") or []
    try:
        from app.services.db_pool import exec_sql
        from app.services.notification_hub import emit_notification
        srows = await exec_sql(
            "SELECT id::TEXT AS id, platform_user_id::TEXT AS req_uid, institute_id::TEXT AS institute_id FROM public.support_sessions WHERE id = ANY(%s::UUID[]);",
            (body.session_ids,),
        ) or []
        for s in srows:
            if s.get("req_uid") and str(s["req_uid"]) != str(actor["id"]):
                await emit_notification(
                    title=f"Support Session {act.title()}d",
                    message=body.note or f"Support session request was {act}d.",
                    notif_type="support_access_approval",
                    category="Support",
                    priority="high" if act in ("approve", "revoke") else "normal",
                    institute_id=s.get("institute_id"),
                    user_id=str(s["req_uid"]),
                    reference_id=str(s["id"]),
                    reference_type="support_session",
                    action_url=f"/platform/support-sessions/{s['id']}",
                    portal_scope="platform",
                    actor_id=str(actor["id"]),
                    actor_name=actor.get("full_name"),
                )
    except Exception as exc:
        logger.warning("[SupportSession] bulk notification error: %s", exc)
    await record_platform_audit(
        actor,
        f"SUPPORT_SESSION_BULK_{act.upper()}",
        "support_sessions",
        None,
        reason=body.note,
        request=request,
        metadata={"session_ids": body.session_ids, "processed": int(sp_res.get("processed") or len(results))},
    )
    return {"success": True, "data": {"results": results, "processed": int(sp_res.get("processed") or len(results))}}
