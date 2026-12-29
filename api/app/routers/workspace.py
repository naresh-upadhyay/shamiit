"""
Company Workspace APIs: Universal Calendar, Direct Messaging (+ WebSocket),
AI Assistant (with SSE streaming), and Azure-style Work Management (Sprints, Items, Comments, Links).
"""
from __future__ import annotations

import json
import secrets
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, WebSocket, WebSocketDisconnect
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

from app.config import settings
from app.core.security import decode_token, get_current_user, require_permission
from app.services.db_pool import exec_one, exec_sql

router = APIRouter(prefix="/api", tags=["Company Workspace"])


# ---------------- WebSocket Messaging Connection Hub ----------------
class _MessageWsHub:
    def __init__(self) -> None:
        self.active: Dict[str, List[WebSocket]] = {}

    async def connect(self, user_id: str, ws: WebSocket) -> None:
        await ws.accept()
        self.active.setdefault(user_id, []).append(ws)

    def disconnect(self, user_id: str, ws: WebSocket) -> None:
        conns = self.active.get(user_id, [])
        if ws in conns:
            conns.remove(ws)

    async def broadcast_to_users(self, user_ids: List[str], payload: dict) -> None:
        for uid in set(user_ids):
            for ws in list(self.active.get(uid, [])):
                try:
                    await ws.send_json(payload)
                except Exception:
                    pass


ws_hub = _MessageWsHub()


# ---------------- Schemas ----------------
class CalendarEventRequest(BaseModel):
    title: str
    description: str = ""
    event_type: str = "company_meeting"
    status: str = "scheduled"
    start_at: str
    end_at: str
    all_day: bool = False
    location: str = ""
    meeting_url: str = ""
    color_hex: str = "#10B981"
    partner_id: Optional[str] = None


class ThreadCreateRequest(BaseModel):
    participant_ids: List[str]
    title: str = ""
    thread_type: str = "direct"
    partner_id: Optional[str] = None
    initial_message: Optional[str] = None


class MessageSendRequest(BaseModel):
    content: str


class AiPromptRequest(BaseModel):
    session_id: Optional[str] = None
    prompt: str


class WorkSprintRequest(BaseModel):
    name: str
    goal: str = ""
    status: str = "active"
    start_date: Optional[str] = None
    end_date: Optional[str] = None


class WorkItemRequest(BaseModel):
    title: str
    description: str = ""
    item_type: str = "task"
    status: str = "todo"
    priority: str = "medium"
    story_points: int = 3
    sprint_id: Optional[str] = None
    partner_id: Optional[str] = None
    assignee_id: Optional[str] = None
    due_date: Optional[str] = None


class WorkLinkRequest(BaseModel):
    target_item_id: str
    relationship: str = "relates_to"


# ---------------- 1. Universal Calendar ----------------
@router.get("/calendar/events")
async def list_calendar_events(
    event_type: Optional[str] = None,
    user: dict = Depends(require_permission("platform.calendar.read", "platform.calendar.crud.read")),
):
    where = "WHERE e.deleted_at IS NULL"
    params: list = []
    if event_type and event_type.lower() != "all":
        where += " AND e.event_type = %s"
        params.append(event_type)
    rows = await exec_sql(
        f"""
        SELECT e.id::text, e.title, e.description, e.event_type, e.status, e.start_at, e.end_at,
               e.all_day, e.location, e.meeting_url, e.color_hex, e.partner_id::text,
               p.company_name AS partner_name, e.organizer_id::text, u.full_name AS organizer_name
        FROM public.calendar_events e
        LEFT JOIN public.master_partners p ON p.id = e.partner_id
        LEFT JOIN public.master_users u ON u.id = e.organizer_id
        {where}
        ORDER BY e.start_at ASC;
        """,
        tuple(params),
    )
    return {"success": True, "data": rows}


@router.post("/calendar/events")
async def create_calendar_event(body: CalendarEventRequest, user: dict = Depends(require_permission("platform.calendar.crud.create"))):
    row = await exec_one(
        """
        INSERT INTO public.calendar_events (
            title, description, event_type, status, start_at, end_at, all_day,
            location, meeting_url, color_hex, partner_id, organizer_id
        ) VALUES (
            %s, %s, %s, %s, %s::timestamptz, %s::timestamptz, %s,
            %s, %s, %s, %s::uuid, %s::uuid
        )
        RETURNING id::text, title, event_type, status, start_at, end_at, color_hex;
        """,
        (
            body.title.strip(),
            body.description,
            body.event_type,
            body.status,
            body.start_at,
            body.end_at,
            body.all_day,
            body.location,
            body.meeting_url,
            body.color_hex,
            body.partner_id or None,
            user["id"],
        ),
    )
    return {"success": True, "data": row}


@router.delete("/calendar/events/{event_id}")
async def delete_calendar_event(event_id: str, user: dict = Depends(require_permission("platform.calendar.crud.delete"))):
    ev = await exec_one("SELECT organizer_id::text FROM public.calendar_events WHERE id = %s::uuid AND deleted_at IS NULL;", (event_id,))
    if not ev:
        raise HTTPException(status_code=404, detail="Event not found")
    if not user.get("is_company_owner") and ev.get("organizer_id") != user["id"]:
        raise HTTPException(status_code=403, detail="Only event organizer or company owner can delete this event")
    await exec_sql(
        "UPDATE public.calendar_events SET deleted_at = NOW() WHERE id = %s::uuid;",
        (event_id,),
        fetch=False,
    )
    return {"success": True}


# ---------------- 2. Direct & Partner Channel Messaging ----------------
@router.get("/messages/threads")
async def list_threads(user: dict = Depends(require_permission("platform.messages.read", "platform.messages.crud.read"))):
    rows = await exec_sql(
        """
        SELECT t.id::text, t.title, t.thread_type, t.partner_id::text, t.last_message_at,
               COALESCE((SELECT content FROM public.direct_messages m WHERE m.thread_id = t.id AND m.deleted_at IS NULL ORDER BY m.created_at DESC LIMIT 1), '') AS last_message
        FROM public.message_threads t
        LEFT JOIN public.thread_participants tp ON tp.thread_id = t.id AND tp.user_id = %s::uuid
        WHERE tp.user_id = %s::uuid OR t.created_by = %s::uuid
        ORDER BY t.last_message_at DESC;
        """,
        (user["id"], user["id"], user["id"]),
    )
    return {"success": True, "data": rows}


@router.post("/messages/threads")
async def create_thread(body: ThreadCreateRequest, user: dict = Depends(require_permission("platform.messages.crud.create"))):
    t = await exec_one(
        """
        INSERT INTO public.message_threads (title, thread_type, partner_id, created_by)
        VALUES (%s, %s, %s::uuid, %s::uuid)
        RETURNING id::text, title, thread_type, last_message_at;
        """,
        (body.title or "Company Conversation", body.thread_type, body.partner_id or None, user["id"]),
    )
    for uid in set([user["id"], *body.participant_ids]):
        await exec_sql(
            "INSERT INTO public.thread_participants (thread_id, user_id) VALUES (%s::uuid, %s::uuid) ON CONFLICT DO NOTHING;",
            (t["id"], uid),
            fetch=False,
        )
    if body.initial_message:
        await exec_sql(
            """
            INSERT INTO public.direct_messages (thread_id, sender_id, sender_name, content)
            VALUES (%s::uuid, %s::uuid, %s, %s);
            """,
            (t["id"], user["id"], user["full_name"], body.initial_message.strip()),
            fetch=False,
        )
    return {"success": True, "data": t}


@router.get("/messages/threads/{thread_id}")
async def get_thread_messages(thread_id: str, user: dict = Depends(require_permission("platform.messages.read", "platform.messages.crud.read"))):
    part = await exec_one(
        """
        SELECT 1 FROM public.message_threads t
        LEFT JOIN public.thread_participants tp ON tp.thread_id = t.id AND tp.user_id = %s::uuid
        WHERE t.id = %s::uuid AND (tp.user_id = %s::uuid OR t.created_by = %s::uuid);
        """,
        (user["id"], thread_id, user["id"], user["id"]),
    )
    if not part and not user.get("is_company_owner"):
        raise HTTPException(status_code=403, detail="Not a participant of this conversation thread")
    msgs = await exec_sql(
        """
        SELECT id::text, thread_id::text, sender_id::text, sender_name, content, is_edited, created_at
        FROM public.direct_messages
        WHERE thread_id = %s::uuid AND deleted_at IS NULL
        ORDER BY created_at ASC;
        """,
        (thread_id,),
    )
    return {"success": True, "data": msgs}


@router.post("/messages/threads/{thread_id}/send")
async def send_message(thread_id: str, body: MessageSendRequest, user: dict = Depends(require_permission("platform.messages.crud.create"))):
    part = await exec_one(
        """
        SELECT 1 FROM public.message_threads t
        LEFT JOIN public.thread_participants tp ON tp.thread_id = t.id AND tp.user_id = %s::uuid
        WHERE t.id = %s::uuid AND (tp.user_id = %s::uuid OR t.created_by = %s::uuid);
        """,
        (user["id"], thread_id, user["id"], user["id"]),
    )
    if not part and not user.get("is_company_owner"):
        raise HTTPException(status_code=403, detail="Not a participant of this conversation thread")
    msg = await exec_one(
        """
        INSERT INTO public.direct_messages (thread_id, sender_id, sender_name, content)
        VALUES (%s::uuid, %s::uuid, %s, %s)
        RETURNING id::text, thread_id::text, sender_id::text, sender_name, content, created_at;
        """,
        (thread_id, user["id"], user["full_name"], body.content.strip()),
    )
    await exec_sql(
        "UPDATE public.message_threads SET last_message_at = NOW() WHERE id = %s::uuid;",
        (thread_id,),
        fetch=False,
    )
    parts = await exec_sql(
        "SELECT user_id::text FROM public.thread_participants WHERE thread_id = %s::uuid;",
        (thread_id,),
    )
    await ws_hub.broadcast_to_users(
        [p["user_id"] for p in parts],
        {"type": "new_message", "message": {k: str(v) if hasattr(v, "isoformat") else v for k, v in msg.items()}},
    )
    return {"success": True, "data": msg}


@router.websocket("/ws/messages")
async def ws_messages(ws: WebSocket, token: str = Query(...)):
    claims = decode_token(token)
    if claims.get("mfa_pending") or not claims.get("sub") or not claims.get("sid"):
        await ws.close(code=4401)
        return
    uid = claims["sub"]
    sess = await exec_one(
        """
        SELECT s.id::text, u.status
        FROM public.master_sessions s
        JOIN public.master_users u ON u.id = s.user_id
        WHERE s.id = %s::uuid AND s.user_id = %s::uuid
          AND s.is_revoked = FALSE AND s.expires_at > NOW()
          AND u.deleted_at IS NULL;
        """,
        (claims["sid"], uid),
    )
    if not sess or sess.get("status") != "active":
        await ws.close(code=4401)
        return
    await ws_hub.connect(uid, ws)
    try:
        while True:
            await ws.receive_text()
    except WebSocketDisconnect:
        ws_hub.disconnect(uid, ws)


# ---------------- 3. Company AI Assistant (+ SSE Streaming) ----------------
@router.get("/ai-chat/sessions")
async def list_ai_sessions(user: dict = Depends(require_permission("platform.ai.use", "platform.ai.crud.read"))):
    rows = await exec_sql(
        "SELECT id::text, title, model_name, created_at, updated_at FROM public.ai_chat_sessions WHERE user_id = %s::uuid AND deleted_at IS NULL ORDER BY updated_at DESC;",
        (user["id"],),
    )
    return {"success": True, "data": rows}


@router.get("/ai-chat/sessions/{session_id}/messages")
async def list_ai_messages(session_id: str, user: dict = Depends(require_permission("platform.ai.use", "platform.ai.crud.read"))):
    sess = await exec_one(
        "SELECT id::text FROM public.ai_chat_sessions WHERE id = %s::uuid AND user_id = %s::uuid AND deleted_at IS NULL;",
        (session_id, user["id"]),
    )
    if not sess:
        raise HTTPException(status_code=403, detail="AI chat session not found or access denied")
    rows = await exec_sql(
        "SELECT id::text, role, content, created_at FROM public.ai_chat_messages WHERE session_id = %s::uuid ORDER BY created_at ASC;",
        (session_id,),
    )
    return {"success": True, "data": rows}


async def _generate_company_ai_reply(prompt: str) -> str:
    # Check live partner summary from DB so Shami Executive AI gives grounded real metrics!
    summary = await exec_one(
        """
        SELECT COUNT(*) FILTER (WHERE deleted_at IS NULL) AS partners,
               COUNT(*) FILTER (WHERE deleted_at IS NULL AND status='active') AS active_partners,
               COALESCE(SUM(institutes_count_reported) FILTER (WHERE deleted_at IS NULL), 0) AS institutes,
               COALESCE(SUM(monthly_base_fee) FILTER (WHERE deleted_at IS NULL AND status IN ('active','trial')), 0) AS mrr
        FROM public.master_partners;
        """
    )
    p_cnt = int((summary or {}).get("partners") or 0)
    a_cnt = int((summary or {}).get("active_partners") or 0)
    s_cnt = int((summary or {}).get("institutes") or 0)
    mrr = float((summary or {}).get("mrr") or 0.0)

    if settings.OPENAI_API_KEY and settings.OPENAI_API_KEY.startswith("sk-"):
        try:
            from openai import AsyncOpenAI
            client = AsyncOpenAI(api_key=settings.OPENAI_API_KEY)
            resp = await client.chat.completions.create(
                model="gpt-4o-mini",
                messages=[
                    {"role": "system", "content": f"You are Shami Executive AI for SHAMIIT Master Portal. Live metrics: {p_cnt} partners ({a_cnt} active), {s_cnt} institutes under management, MRR INR {mrr:.2f}."},
                    {"role": "user", "content": prompt},
                ],
                max_tokens=450,
            )
            return resp.choices[0].message.content or ""
        except Exception:
            pass

    return (
        f"SHAMIIT Executive Summary (Live DB): You currently manage **{p_cnt} Partners** "
        f"({a_cnt} active) operating **{s_cnt} EduSHAMIIT institutes**, generating "
        f"**INR {mrr:,.2f}/month** in base licensing MRR.\n\n"
        f"Regarding \"{prompt.strip()}\": you can inspect partner quotas, issue invoices, "
        "bind custom Partner Console domains, or start a work item directly from the Console."
    )


@router.post("/ai-chat/stream")
async def stream_ai_chat(body: AiPromptRequest, user: dict = Depends(require_permission("platform.ai.crud.create", "platform.ai.use"))):
    sid = body.session_id
    if sid:
        owned = await exec_one(
            "SELECT id::text FROM public.ai_chat_sessions WHERE id = %s::uuid AND user_id = %s::uuid AND deleted_at IS NULL;",
            (sid, user["id"]),
        )
        if not owned:
            raise HTTPException(status_code=403, detail="AI chat session not found or access denied")
    if not sid:
        s = await exec_one(
            "INSERT INTO public.ai_chat_sessions (user_id, title) VALUES (%s::uuid, %s) RETURNING id::text;",
            (user["id"], body.prompt.strip()[:48] or "SHAMIIT Executive Chat"),
        )
        sid = s["id"]

    await exec_sql(
        "INSERT INTO public.ai_chat_messages (session_id, role, content) VALUES (%s::uuid, 'user', %s);",
        (sid, body.prompt.strip()),
        fetch=False,
    )
    reply = await _generate_company_ai_reply(body.prompt)
    await exec_sql(
        "INSERT INTO public.ai_chat_messages (session_id, role, content) VALUES (%s::uuid, 'assistant', %s);",
        (sid, reply),
        fetch=False,
    )
    await exec_sql("UPDATE public.ai_chat_sessions SET updated_at = NOW() WHERE id = %s::uuid;", (sid,), fetch=False)

    async def _sse():
        yield f"data: {json.dumps({'session_id': sid, 'delta': reply})}\n\n"
        yield "data: [DONE]\n\n"

    return StreamingResponse(_sse(), media_type="text/event-stream")


# ---------------- 4. Work Management (Compat aliases backed by full EduSHAMIIT work_* schema) ----------------
@router.get("/work/overview")
async def get_work_overview(
    status: Optional[str] = None,
    priority: Optional[str] = None,
    user: dict = Depends(require_permission("platform.work.read", "platform.work.crud.read")),
):
    sprints = await exec_sql(
        "SELECT id::text, name, goal, status, start_date, end_date FROM public.work_sprints WHERE deleted_at IS NULL ORDER BY created_at DESC;"
    )
    clauses = ["w.deleted_at IS NULL"]
    params: list = []
    if status and status.lower() != "all":
        clauses.append("w.status = %s")
        params.append(status)
    if priority and priority.lower() != "all":
        clauses.append("w.priority = %s")
        params.append(priority)
    items = await exec_sql(
        f"""
        SELECT w.id::text, w.item_number AS item_key, w.title, w.description,
               COALESCE(w.work_type, 'Task') AS item_type, w.status, w.priority,
               w.story_points, w.sprint_id::text, NULL::text AS partner_id,
               w.reporter_id::text AS assignee_id, u.full_name AS assignee_name,
               w.due_date, w.created_at
        FROM public.work_items w
        LEFT JOIN public.master_users u ON u.id = w.reporter_id
        WHERE {' AND '.join(clauses)}
        ORDER BY w.updated_at DESC;
        """,
        tuple(params),
    )
    return {"success": True, "data": {"sprints": sprints, "items": items}}


@router.post("/work/sprints")
async def create_sprint(body: WorkSprintRequest, user: dict = Depends(require_permission("platform.work.crud.create"))):
    inst_id = str(user.get("institute_id") or "").strip()
    if not inst_id:
        raise HTTPException(status_code=403, detail="Organization context required")
    row = await exec_one(
        """
        INSERT INTO public.work_sprints (institute_id, name, goal, status, owner_id)
        VALUES (%s::uuid, %s, %s, %s, %s::uuid)
        RETURNING id::text, name, goal, status, start_date, end_date;
        """,
        (inst_id, body.name.strip(), body.goal, body.status, user["id"]),
    )
    return {"success": True, "data": row}


@router.post("/work/items")
async def create_work_item(body: WorkItemRequest, user: dict = Depends(require_permission("platform.work.crud.create"))):
    inst_id = str(user.get("institute_id") or "").strip()
    if not inst_id:
        raise HTTPException(status_code=403, detail="Organization context required")
    key = f"SHM-{secrets.token_hex(4).upper()}"
    wt = (body.item_type or "Task").title()
    if wt not in ("Task", "Epic", "Story", "Bug", "Issue", "ChangeRequest"):
        wt = "Task"
    st = {"backlog": "Backlog", "todo": "To Do", "in_progress": "In Progress", "in_review": "Review", "done": "Done"}.get((body.status or "").lower(), body.status or "To Do")
    pr = (body.priority or "Medium").title()
    if pr not in ("Low", "Medium", "High", "Critical"):
        pr = "Medium"
    board_row = await exec_one(
        "SELECT id::text FROM public.work_boards WHERE institute_id = %s::uuid ORDER BY created_at ASC LIMIT 1;",
        (inst_id,),
    )
    if not board_row:
        board_row = await exec_one(
            """
            INSERT INTO public.work_boards (institute_id, name, board_type)
            VALUES (%s::uuid, 'Operations Kanban', 'kanban')
            RETURNING id::text;
            """,
            (inst_id,),
        )
    board_id = (board_row or {}).get("id")
    row = await exec_one(
        """
        INSERT INTO public.work_items (
            institute_id, board_id, item_number, title, description, work_type, status, priority, story_points,
            sprint_id, reporter_id, due_date, created_by
        ) VALUES (
            %s::uuid,
            %s::uuid,
            %s, %s, %s, %s, %s, %s, %s,
            %s::uuid, %s::uuid, %s::timestamptz, %s::uuid
        )
        RETURNING id::text, item_number AS item_key, title, work_type AS item_type, status, priority, story_points;
        """,
        (
            inst_id,
            board_id,
            key,
            body.title.strip(),
            body.description,
            wt,
            st,
            pr,
            body.story_points,
            body.sprint_id or None,
            user["id"],
            body.due_date or None,
            user["id"],
        ),
    )
    if row and (body.assignee_id or user.get("id")):
        try:
            await exec_sql(
                "INSERT INTO public.work_item_assignees (work_item_id, user_id, role_type) VALUES (%s::uuid, %s::uuid, 'assignee') ON CONFLICT DO NOTHING;",
                (row["id"], body.assignee_id or user["id"]),
                fetch=False,
            )
        except Exception:
            pass
    return {"success": True, "data": row}


@router.patch("/work/items/{item_id}/status")
async def move_work_item_status(item_id: str, status: str = Query(...), user: dict = Depends(require_permission("platform.work.crud.update"))):
    smap = {"backlog": "Backlog", "todo": "To Do", "in_progress": "In Progress", "in_review": "Review", "done": "Done"}
    norm = smap.get(status.lower(), status)
    if norm not in ("Backlog", "To Do", "In Progress", "Review", "Done", "Blocked", "Cancelled"):
        raise HTTPException(status_code=400, detail="Invalid work item status")
    inst_id = str(user.get("institute_id") or "").strip()
    if not inst_id:
        raise HTTPException(status_code=403, detail="Organization context required")
    is_privileged = bool(
        user.get("is_company_owner")
        or str(user.get("role") or "").lower() in ("platform_owner", "super_admin", "admin", "manager", "director")
    )
    existing = await exec_one(
        """
        SELECT w.id::text, w.institute_id::text AS institute_id, w.title, w.item_number,
               w.reporter_id::text AS reporter_id, w.approver_id::text AS approver_id,
               EXISTS(SELECT 1 FROM public.work_item_assignees a WHERE a.work_item_id = w.id AND a.user_id = %s::uuid) AS is_assigned
        FROM public.work_items w
        WHERE w.id = %s::uuid
          AND w.institute_id = %s::uuid;
        """,
        (user["id"], item_id, inst_id),
    )
    if not existing:
        raise HTTPException(status_code=404, detail="Work item not found")
    if not is_privileged and not existing.get("is_assigned") and str(existing.get("reporter_id") or "") != str(user.get("id")):
        raise HTTPException(status_code=403, detail="Only assignees, reporter, or managers can update work item status")
    if norm == "Done" and existing.get("approver_id") and str(existing["approver_id"]) != str(user.get("id")) and not bool(user.get("is_company_owner")):
        raise HTTPException(status_code=403, detail="Assigned approver must sign off before marking this work item Done")
    row = await exec_one(
        "UPDATE public.work_items SET status = %s, updated_by = %s::uuid, updated_at = NOW() WHERE id = %s::uuid RETURNING id::text, item_number AS item_key, status;",
        (norm, user["id"], item_id),
    )
    try:
        from app.services.notification_hub import emit_notification
        assignees = await exec_sql("SELECT user_id::text AS uid FROM public.work_item_assignees WHERE work_item_id = %s::uuid;", (item_id,)) or []
        recipients = {str(a["uid"]) for a in assignees if a.get("uid")}
        if existing.get("reporter_id"):
            recipients.add(str(existing["reporter_id"]))
        if norm == "Review" and existing.get("approver_id"):
            recipients.add(str(existing["approver_id"]))
        recipients.discard(str(user.get("id")))
        for r_uid in recipients:
            await emit_notification(
                title=f"Work Item {existing.get('item_number') or ''} -> {norm}",
                message=f"'{existing.get('title')}' moved to {norm} by {user.get('full_name') or user.get('email') or 'Team'}.",
                notif_type="work_item",
                category="Work Management",
                priority="high" if norm == "Review" else "normal",
                institute_id=existing.get("institute_id"),
                user_id=r_uid,
                reference_id=item_id,
                reference_type="work_item",
                action_url=f"/platform/work-management?item_id={item_id}",
                actor_id=user.get("id"),
                actor_name=user.get("full_name"),
            )
    except Exception:
        pass
    return {"success": True, "data": row}


@router.post("/work/items/{item_id}/links")
async def link_work_items(item_id: str, body: WorkLinkRequest, user: dict = Depends(require_permission("platform.work.crud.update", "platform.work.crud.create"))):
    if item_id == body.target_item_id:
        raise HTTPException(status_code=400, detail="Cannot link an item to itself")
    row = await exec_one(
        """
        INSERT INTO public.work_item_dependencies (work_item_id, depends_on_item_id, dependency_type)
        VALUES (%s::uuid, %s::uuid, %s)
        ON CONFLICT DO NOTHING
        RETURNING id::text, work_item_id::text AS source_item_id, depends_on_item_id::text AS target_item_id, dependency_type AS relationship;
        """,
        (item_id, body.target_item_id, body.relationship),
    )
    return {"success": True, "data": row or {"linked": True}}
