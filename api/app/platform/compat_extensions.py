"""
Platform Compat Extensions Router (`/api/platform/compat/*` additional parity routes)
====================================================================================
Provides missing CRUD, workflow, export, capacity, retrospective, messaging group,
lookup bulk/import, user manager, vault version, and system-config parity handlers
called by shared UI screens when `ApiService.isPlatformMode == true`.
"""

from __future__ import annotations

from app.utils.csv_safety import SafeCsvDictWriter, SafeCsvWriter
import csv
import io
import json
import mimetypes
import os
import uuid
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, UploadFile, File
from fastapi.responses import FileResponse, RedirectResponse
from pydantic import ValidationError

from app.core.platform_security import (
    get_platform_user,
    record_platform_audit,
    require_platform_permission,
)
from app.services.db_pool import call_sp, exec_one, exec_sql

router = APIRouter()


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


def _require_uuid(v: Optional[str], label: str = "id") -> str:
    uid = _safe_uuid(v)
    if not uid:
        raise HTTPException(status_code=400, detail=f"Invalid {label}")
    return uid


async def _as_admin_user(actor: Dict[str, Any]) -> Dict[str, Any]:
    """Build an enterprise/cross-institution caller context scoped dynamically to the actor's org."""
    from app.services.db_pool import get_dynamic_hq_institute_id
    email = str(actor.get("email") or "").strip()
    prof = None
    actor_inst = str(actor.get("institute_id") or actor.get("org_id") or "").strip()
    if email and actor_inst:
        prof = await exec_one(
            "SELECT id::text AS pid, institute_id::text AS iid FROM public.profiles WHERE LOWER(email) = LOWER(%s) AND institute_id = %s::uuid LIMIT 1;",
            (email, actor_inst),
        )
    if not prof and email:
        prof = await exec_one(
            "SELECT id::text AS pid, institute_id::text AS iid FROM public.profiles WHERE LOWER(email) = LOWER(%s) LIMIT 1;",
            (email,),
        )
    inst_id = actor_inst or (prof or {}).get("iid") or await get_dynamic_hq_institute_id()
    pid = (prof or {}).get("pid") or actor.get("profile_id") or actor["id"]
    return {
        **actor,
        "id": pid,
        "profile_id": pid,
        "platform_user_id": actor["id"],
        "institute_id": inst_id,
        "role": "super_admin",
        "is_company_owner": True,
        "is_platform_owner": True,
    }


def _csv_response(filename: str, headers: List[str], rows: List[List[Any]]) -> Response:
    buf = io.StringIO()
    writer = SafeCsvWriter(buf)
    writer.writerow(headers)
    for r in rows:
        writer.writerow(r)
    return Response(
        content=buf.getvalue().encode("utf-8"),
        media_type="text/csv",
        headers={"Content-Disposition": f"attachment; filename={filename}"},
    )


# ============================================================================
# 1. GATEWAY TRAFFIC SIMULATION & VAULT VERSION REVEAL
# ============================================================================
@router.post("/admin-institutes/gateway/simulate-traffic")
async def compat_gateway_simulate_traffic(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.apis.crud.create", "platform.apis.crud.update")),
):
    count = max(1, min(int(payload.get("count") or 10), 100))
    status_code = int(payload.get("status_code") or 200)
    path = str(payload.get("path") or "/api/platform/health").strip() or "/api/platform/health"
    method = str(payload.get("method") or "GET").upper()
    response_time = float(payload.get("response_time_ms") or 85.0)
    await record_platform_audit(
        actor,
        "API_GATEWAY_SIMULATE_TRAFFIC",
        "api_gateway_configs",
        path,
        request=request,
        metadata={"count": count, "status_code": status_code, "method": method, "response_time_ms": response_time},
    )
    return {
        "success": True,
        "message": f"Simulated {count} {method} requests to {path}",
        "data": {"count": count, "status_code": status_code, "path": path, "method": method, "avg_response_ms": response_time},
    }


@router.get("/admin-vault/secrets/versions/{version_id}/value")
async def compat_vault_reveal_version(
    version_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.vault.feature.reveal")),
):
    vid = _require_uuid(version_id, "version_id")
    from app.platform.workspace import _vault_enc_key

    row = await exec_one(
        """
        SELECT v.secret_id::text AS secret_id,
               pgp_sym_decrypt(v.encrypted_value, %s) AS plaintext
        FROM public.platform_vault_versions v
        WHERE v.id = %s::uuid
        LIMIT 1;
        """,
        (_vault_enc_key(), vid),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Vault version not found")
    await record_platform_audit(actor, "VAULT_SECRET_VERSION_REVEALED", "platform_vault_versions", vid, request=request)
    return {"success": True, "value": row.get("plaintext") or ""}


# ============================================================================
# 2. PLATFORM USERS COMPAT (Managers, Import Template, Assign Manager)
# ============================================================================
@router.get("/auth/users/managers")
async def compat_users_managers(
    search: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.users.read", "platform.users.crud.read")),
):
    q = f"%{search.strip()}%" if search and search.strip() else None
    rows = await exec_sql(
        """
        SELECT pu.id::text AS id, pu.full_name, pu.email, COALESCE(pu.department, 'Operations') AS department,
               COALESCE(pu.designation, 'Manager') AS designation, pu.status,
               COALESCE(string_agg(DISTINCT pr.code, ','), 'PLATFORM_STAFF') AS role
        FROM public.platform_users pu
        LEFT JOIN public.platform_user_roles pur ON pur.platform_user_id = pu.id
        LEFT JOIN public.platform_roles pr ON pr.id = pur.role_id
        WHERE COALESCE(pu.deleted_at IS NULL, TRUE)
          AND LOWER(COALESCE(pu.status, 'active')) IN ('active', 'invited')
          AND (%s IS NULL OR pu.full_name ILIKE %s OR pu.email ILIKE %s)
        GROUP BY pu.id, pu.full_name, pu.email, pu.department, pu.designation, pu.status
        ORDER BY pu.full_name ASC
        LIMIT 200;
        """,
        (q, q, q),
    ) or []
    return {"success": True, "data": rows, "managers": rows}


@router.get("/auth/users/template")
async def compat_users_template(_: dict = Depends(require_platform_permission("platform.users.read", "platform.users.crud.read"))):
    return _csv_response(
        "platform_users_template.csv",
        ["full_name", "email", "phone", "role", "department", "designation", "status"],
        [["Asha Verma", "asha.verma@shamiit.com", "+919876543210", "PLATFORM_SUPPORT", "Operations", "Support Lead", "active"]],
    )


@router.post("/auth/users/assign-manager")
async def compat_users_assign_manager(
    payload: dict,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.crud.update")),
):
    manager_id = _require_uuid(payload.get("manager_id") or payload.get("managerId"), "manager_id")
    raw_ids = payload.get("user_ids") or ([payload.get("user_id")] if payload.get("user_id") else [])
    user_ids = [u for u in (_safe_uuid(x) for x in raw_ids) if u and u != manager_id]
    if not user_ids:
        raise HTTPException(status_code=400, detail="At least one subordinate user_id (distinct from manager_id) is required")
    for uid in user_ids:
        await exec_sql(
            """
            INSERT INTO public.platform_user_managers (user_id, manager_id, updated_by, updated_at)
            VALUES (%s::uuid, %s::uuid, %s::uuid, NOW())
            ON CONFLICT (user_id) DO UPDATE SET
                manager_id = EXCLUDED.manager_id,
                updated_by = EXCLUDED.updated_by,
                updated_at = NOW();
            """,
            (uid, manager_id, actor["id"]),
            fetch=False,
        )
    await record_platform_audit(actor, "PLATFORM_MANAGER_ASSIGNED", "platform_user_managers", manager_id, request=request, metadata={"user_ids": user_ids})
    return {"success": True, "assigned": len(user_ids), "manager_id": manager_id}


# ============================================================================
# 3. LOOKUPS BULK / IMPORT COMPAT
# ============================================================================
@router.post("/lookups/{lookup_id}/values/bulk")
async def compat_lookup_bulk_upsert(
    lookup_id: str,
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.lookups.crud.create", "platform.lookups.crud.update")),
):
    lid = _require_uuid(lookup_id, "lookup_id")
    items = payload.get("values") or payload.get("items") or []
    if not isinstance(items, list) or not items:
        raise HTTPException(status_code=400, detail="values list is required")
    processed = 0
    for idx, iv in enumerate(items):
        if not isinstance(iv, dict):
            continue
        await call_sp(
            "fn_platform_compat_lookup_upsert_value",
            "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::UUID",
            (
                lid,
                _safe_uuid(iv.get("id")),
                iv.get("value_name") or iv.get("label") or iv.get("name"),
                iv.get("value_code") or iv.get("code"),
                iv.get("description") or "",
                iv.get("status") or "ACTIVE",
                iv.get("sort_order") if iv.get("sort_order") is not None else idx + 1,
                actor["id"],
            ),
        )
        processed += 1
    return {"success": True, "processed": processed}


@router.post("/lookups/{lookup_id}/import")
async def compat_lookup_import(
    lookup_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.lookups.crud.create")),
):
    lid = _require_uuid(lookup_id, "lookup_id")
    rows_to_add: List[Dict[str, Any]] = []
    ct = (request.headers.get("content-type") or "").lower()
    if "multipart/form-data" in ct:
        form = await request.form()
        fobj = form.get("file")
        if fobj is not None and hasattr(fobj, "read"):
            raw = (await fobj.read()).decode("utf-8", errors="replace")
            reader = csv.DictReader(io.StringIO(raw))
            for r in reader:
                rows_to_add.append(dict(r))
    else:
        body = await request.json()
        if isinstance(body, dict):
            if isinstance(body.get("values"), list):
                rows_to_add = [x for x in body["values"] if isinstance(x, dict)]
            elif isinstance(body.get("csv"), str):
                rows_to_add = [dict(r) for r in csv.DictReader(io.StringIO(body["csv"]))]
    processed = 0
    for idx, r in enumerate(rows_to_add):
        name = str(r.get("value_name") or r.get("name") or r.get("label") or "").strip()
        code = str(r.get("value_code") or r.get("code") or name.upper().replace(" ", "_")).strip()
        if not name:
            continue
        await call_sp(
            "fn_platform_compat_lookup_upsert_value",
            "%s::UUID, %s::UUID, %s, %s, %s, %s, %s::INT, %s::UUID",
            (lid, None, name, code, r.get("description") or "", r.get("status") or "ACTIVE", idx + 1, actor["id"]),
        )
        processed += 1
    return {"success": True, "imported": processed, "processed": processed}


# ============================================================================
# 4. MESSAGING GROUPS JOIN (Other group CRUD & members live in compat.py SPs)
# ============================================================================
@router.post("/groups/{group_id}/join")
async def compat_group_join(group_id: str, actor: dict = Depends(require_platform_permission("platform.messages.crud.create", "platform.messages.read"))):
    gid = _require_uuid(group_id, "group_id")
    t_rows = await exec_sql(
        """
        SELECT id, COALESCE(is_private, FALSE) AS is_private, created_by::text AS created_by
        FROM public.platform_message_threads
        WHERE id = %s::uuid AND thread_type = 'group'
        LIMIT 1;
        """,
        (gid,),
    )
    if not t_rows:
        raise HTTPException(status_code=404, detail="Group thread not found")
    thr = t_rows[0]
    is_owner = bool(actor.get("is_platform_owner") or actor.get("is_company_owner") or actor.get("is_system_root"))
    already_member = await exec_sql(
        "SELECT 1 FROM public.platform_message_participants WHERE thread_id = %s::uuid AND platform_user_id = %s::uuid LIMIT 1;",
        (gid, actor["id"]),
    )
    if thr.get("is_private") and not (is_owner or str(thr.get("created_by") or "") == str(actor["id"]) or already_member):
        raise HTTPException(status_code=403, detail="Cannot join a private group without an invitation")
    await exec_sql(
        """
        INSERT INTO public.platform_message_participants (thread_id, platform_user_id, last_read_at)
        SELECT %s::uuid, %s::uuid, '1970-01-01'::timestamptz
        WHERE NOT EXISTS (
            SELECT 1 FROM public.platform_message_participants
            WHERE thread_id = %s::uuid AND platform_user_id = %s::uuid
        );
        """,
        (gid, actor["id"], gid, actor["id"]),
        fetch=False,
    )
    return {"success": True}


# ============================================================================
# 5. WORK MANAGEMENT FULL PARITY (Items Copy/Links/Attachments, Retro, Capacity, Teams)
# ============================================================================
@router.post("/v1-work/preview-assignees")
async def compat_work_preview_assignees(payload: dict, _: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read"))):
    raw_ids = [u for u in (_safe_uuid(x) for x in (payload.get("assignee_ids") or [])) if u]
    if raw_ids:
        rows = await exec_sql(
            """
            SELECT id::text AS id, id::text AS user_id, full_name, email, avatar_url,
                   COALESCE(NULLIF(TRIM(department), ''), 'Platform Operations') AS department,
                   COALESCE(NULLIF(TRIM(designation), ''), 'Platform Staff') AS role
            FROM public.platform_users
            WHERE id = ANY(%s::uuid[])
              AND deleted_at IS NULL
              AND status = 'active'
              AND LOWER(email) NOT LIKE '%%@shamiit.test'
              AND LOWER(email) NOT LIKE '%%@example.%%'
            ORDER BY full_name ASC;
            """,
            (raw_ids,),
        ) or []
        return {"success": True, "users": rows, "assignees": rows, "data": rows}

    q = str(payload.get("q") or "").strip()
    target_role = str(payload.get("target_role") or "").strip()
    department = str(payload.get("department") or "").strip()
    limit = min(max(int(payload.get("limit") or 150), 1), 500)

    users = await call_sp("fn_platform_compat_msg_users_search", "%s, %s::UUID", (q, None)) or []
    if target_role and target_role.lower() != "all":
        users = [
            u for u in users
            if target_role.lower() in str(u.get("role") or "").lower()
            or target_role.lower() in str(u.get("designation") or "").lower()
        ]
    if department and department.lower() != "all":
        users = [u for u in users if department.lower() == str(u.get("department") or "").lower()]
    users = users[:limit]
    return {"success": True, "users": users, "assignees": users, "data": users}


@router.post("/v1-work/items/{item_id}/copy")
async def compat_work_copy_item(item_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.create"))):
    iid = _require_uuid(item_id, "item_id")
    src = await exec_one("SELECT * FROM public.platform_work_items WHERE id = %s::uuid AND deleted_at IS NULL;", (iid,))
    if not src:
        raise HTTPException(status_code=404, detail="Work item not found")
    new_title = str(payload.get("new_title") or payload.get("title") or f"{src['title']} (Copy)").strip()
    new_id = str(uuid.uuid4())
    await exec_sql(
        """
        INSERT INTO public.platform_work_items (
            id, item_code, title, description, item_type, status, priority,
            assignee_id, reporter_id, board_id, sprint_id, team_id,
            story_points, estimated_hours, remaining_hours, category, assignee_ids, created_at, updated_at
        )
        SELECT %s::uuid, 'WRK-' || UPPER(SUBSTRING(REPLACE(%s, '-', ''), 1, 6)), %s, description,
               item_type, 'todo', priority, assignee_id, %s::uuid, board_id, sprint_id, team_id,
               story_points, estimated_hours, remaining_hours, category, assignee_ids, NOW(), NOW()
        FROM public.platform_work_items WHERE id = %s::uuid;
        """,
        (new_id, new_id, new_title, actor["id"], iid),
        fetch=False,
    )
    return {"success": True, "id": new_id, "data": {"id": new_id, "title": new_title}}


async def _resolve_work_item_ref_id(ref_or_id: Any, field_name: str = "target_item_id") -> str:
    raw = str(ref_or_id or "").strip()
    uid = _safe_uuid(raw)
    if uid:
        return uid
    if not raw:
        raise HTTPException(status_code=400, detail=f"Invalid or missing {field_name}")
    row = await exec_one(
        """
        SELECT id::text AS id
        FROM public.platform_work_items
        WHERE deleted_at IS NULL
          AND (UPPER(COALESCE(item_code, '')) = UPPER(%s) OR LOWER(COALESCE(title, '')) = LOWER(%s))
        LIMIT 1;
        """,
        (raw, raw),
    )
    if row and row.get("id"):
        return str(row["id"])
    raise HTTPException(status_code=404, detail=f"Referenced work item '{raw}' not found")


async def _sync_work_link_parent(sid: str, tid: str, ltype: str) -> None:
    norm = (ltype or "").strip().lower()
    if norm in ("child", "subtask", "sub_task"):
        await exec_sql(
            "UPDATE public.platform_work_items SET parent_id = %s::uuid, updated_at = NOW() WHERE id = %s::uuid;",
            (sid, tid),
            fetch=False,
        )
    elif norm == "parent":
        await exec_sql(
            "UPDATE public.platform_work_items SET parent_id = %s::uuid, updated_at = NOW() WHERE id = %s::uuid;",
            (tid, sid),
            fetch=False,
        )


@router.post("/v1-work/items/{source_id}/links")
async def compat_work_add_link(source_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.update", "platform.work.crud.create"))):
    sid = _require_uuid(source_id, "source_id")
    tid = await _resolve_work_item_ref_id(payload.get("target_item_id") or payload.get("target_id"), "target_item_id")
    if sid == tid:
        raise HTTPException(status_code=400, detail="Cannot link a work item to itself")
    ltype = str(payload.get("link_type") or "relates_to").strip().lower()
    row = await exec_one(
        """
        INSERT INTO public.platform_work_item_links (source_item_id, target_item_id, link_type, notes, created_by)
        VALUES (%s::uuid, %s::uuid, %s, %s, %s::uuid)
        ON CONFLICT (source_item_id, target_item_id, link_type) DO UPDATE SET notes = EXCLUDED.notes, updated_at = NOW()
        RETURNING id::text AS id, source_item_id::text, target_item_id::text, link_type, notes;
        """,
        (sid, tid, ltype, payload.get("notes"), actor["id"]),
    )
    await _sync_work_link_parent(sid, tid, ltype)
    return {"success": True, "data": row}


@router.put("/v1-work/items/{source_id}/links/{target_id}")
async def compat_work_update_link(source_id: str, target_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    sid = _require_uuid(source_id, "source_id")
    tid = await _resolve_work_item_ref_id(target_id, "target_id")
    norm_type = str(payload.get("link_type") or "").strip().lower() or None
    row = await exec_one(
        """
        UPDATE public.platform_work_item_links
        SET link_type = COALESCE(NULLIF(TRIM(%s), ''), link_type),
            notes = COALESCE(%s, notes),
            updated_at = NOW()
        WHERE source_item_id = %s::uuid AND target_item_id = %s::uuid
        RETURNING id::text AS id, link_type, notes;
        """,
        (norm_type, payload.get("notes"), sid, tid),
    )
    if norm_type:
        await _sync_work_link_parent(sid, tid, norm_type)
    return {"success": True, "data": row or {}}


@router.delete("/v1-work/items/{source_id}/links/{target_id}")
async def compat_work_delete_link(source_id: str, target_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    sid = _require_uuid(source_id, "source_id")
    tid = await _resolve_work_item_ref_id(target_id, "target_id")
    await exec_sql(
        "DELETE FROM public.platform_work_item_links WHERE source_item_id = %s::uuid AND target_item_id = %s::uuid;",
        (sid, tid),
        fetch=False,
    )
    await exec_sql(
        "UPDATE public.platform_work_items SET parent_id = NULL, updated_at = NOW() WHERE id = %s::uuid AND parent_id = %s::uuid;",
        (tid, sid),
        fetch=False,
    )
    return {"success": True}


def _work_attachment_roots() -> List[str]:
    roots: List[str] = []
    env_dir = (os.environ.get("WORK_UPLOAD_DIR") or "").strip()
    if env_dir:
        roots.append(env_dir)
    vol_dir = os.path.join("/app", "volumes", "uploads", "work_attachments")
    if vol_dir not in roots:
        roots.append(vol_dir)
    legacy_dir = os.path.join(os.getcwd(), "assets", "work_attachments")
    if legacy_dir not in roots:
        roots.append(legacy_dir)
    return roots


def _work_attachment_write_dir(scope_seg: str, item_id: str) -> str:
    for root in _work_attachment_roots():
        parent = os.path.dirname(root)
        if os.path.isdir(root) or os.path.isdir(parent):
            target = os.path.join(root, scope_seg, item_id)
            os.makedirs(target, exist_ok=True)
            return target
    target = os.path.join(os.getcwd(), "assets", "work_attachments", scope_seg, item_id)
    os.makedirs(target, exist_ok=True)
    return target


def _safe_work_filename(name: Optional[str]) -> str:
    raw = os.path.basename(str(name or "attachment").strip())
    clean = "".join(c if c.isalnum() or c in "._- ()" else "_" for c in raw).strip()
    return clean or "attachment.bin"


def _find_work_attachment_file(scope_seg: str, item_id: str, att_id: str, file_name: str) -> Optional[str]:
    ext = file_name.rsplit(".", 1)[-1].lower() if "." in file_name else "bin"
    candidates = [
        (scope_seg, item_id, f"{att_id}.{ext}"),
        (scope_seg, f"{att_id}.{ext}"),
        (item_id, f"{att_id}.{ext}"),
        ("", f"{att_id}.{ext}"),
    ]
    for root in _work_attachment_roots():
        real_root = os.path.realpath(root)
        for parts in candidates:
            rel_parts = [p for p in parts if p]
            path = os.path.realpath(os.path.join(real_root, *rel_parts))
            if path.startswith(real_root + os.sep) and os.path.isfile(path):
                return path
    return None


@router.post("/v1-work/items/{item_id}/attachments")
async def compat_work_add_attachment(item_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    iid = _require_uuid(item_id, "item_id")
    file_name = _safe_work_filename(payload.get("file_name"))
    file_size = int(payload.get("file_size") or payload.get("file_size_bytes") or 0)
    mime_type = str(payload.get("mime_type") or payload.get("file_type") or mimetypes.guess_type(file_name)[0] or "application/octet-stream")
    res = await call_sp(
        "fn_platform_compat_work_add_attachment",
        "%s::UUID, %s::UUID, %s, %s, %s::BIGINT, %s, %s::UUID",
        (None, iid, file_name, str(payload.get("file_url") or ""), file_size, mime_type, actor["id"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Work item not found")
    return res


@router.post("/v1-work/items/{item_id}/attachments/upload")
async def compat_work_upload_attachment(
    item_id: str,
    file: UploadFile = File(...),
    actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update")),
):
    iid = _require_uuid(item_id, "item_id")
    file_bytes = await file.read()
    file_size = len(file_bytes)
    if file_size == 0:
        raise HTTPException(status_code=400, detail="Uploaded file is empty")
    if file_size > 50 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="File too large (max 50 MB)")

    safe_name = _safe_work_filename(file.filename)
    ext = safe_name.rsplit(".", 1)[-1].lower() if "." in safe_name else "bin"
    att_id = str(uuid.uuid4())
    write_dir = _work_attachment_write_dir("platform", iid)
    dest_path = os.path.join(write_dir, f"{att_id}.{ext}")
    with open(dest_path, "wb") as fh:
        fh.write(file_bytes)

    detected_mime = file.content_type or mimetypes.guess_type(safe_name)[0] or "application/octet-stream"
    file_url = f"/api/platform/compat/v1-work/attachments/{att_id}/download"
    res = await call_sp(
        "fn_platform_compat_work_add_attachment",
        "%s::UUID, %s::UUID, %s, %s, %s::BIGINT, %s, %s::UUID",
        (att_id, iid, safe_name, file_url, file_size, detected_mime, actor["id"]),
    ) or {}
    if not res.get("success"):
        try:
            os.remove(dest_path)
        except Exception:
            pass
        raise HTTPException(status_code=404, detail=res.get("error") or "Work item not found")
    return {
        "success": True,
        "attachment_id": att_id,
        "file_name": safe_name,
        "file_url": file_url,
        "file_size": file_size,
        "file_size_bytes": file_size,
        "mime_type": detected_mime,
        "data": res.get("data"),
    }


@router.get("/v1-work/attachments/{attachment_id}/download")
async def compat_work_download_attachment(
    attachment_id: str,
    download: Optional[int] = Query(1),
    _: dict = Depends(require_platform_permission("platform.work.read", "platform.work.crud.read")),
):
    aid = _require_uuid(attachment_id, "attachment_id")
    res = await call_sp("fn_platform_compat_work_get_attachment", "%s::UUID", (aid,)) or {}
    att = res.get("data") if res.get("success") else None
    if not att:
        raise HTTPException(status_code=404, detail="Attachment not found")

    file_name = att.get("file_name") or "attachment"
    file_url = str(att.get("file_url") or "")
    local_path = _find_work_attachment_file("platform", str(att["work_item_id"]), aid, file_name)
    if local_path:
        media_type = att.get("mime_type") or mimetypes.guess_type(file_name)[0] or "application/octet-stream"
        disp = "attachment" if download else "inline"
        return FileResponse(
            path=local_path,
            filename=file_name,
            media_type=media_type,
            content_disposition_type=disp,
        )
    if file_url.startswith("http://") or file_url.startswith("https://"):
        return RedirectResponse(url=file_url)
    raise HTTPException(status_code=404, detail="Attachment file not found on server")


@router.delete("/v1-work/attachments/{attachment_id}")
async def compat_work_delete_attachment(attachment_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    aid = _require_uuid(attachment_id, "attachment_id")
    res = await call_sp("fn_platform_compat_work_delete_attachment", "%s::UUID", (aid,)) or {}
    if res.get("success"):
        local_path = _find_work_attachment_file("platform", str(res.get("work_item_id") or ""), aid, str(res.get("file_name") or ""))
        if local_path:
            try:
                os.remove(local_path)
            except Exception:
                pass
    return {"success": True}


@router.patch("/v1-work/checklists/{entry_id}")
async def compat_work_patch_checklist(entry_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    cid = _require_uuid(entry_id, "entry_id")
    is_done = payload.get("is_completed") if "is_completed" in payload else payload.get("is_done")
    row = await exec_one(
        """
        UPDATE public.platform_work_checklists
        SET title = COALESCE(NULLIF(TRIM(%s), ''), title),
            is_completed = COALESCE(%s::BOOLEAN, is_completed)
        WHERE id = %s::uuid
        RETURNING id::text AS id, work_item_id::text, title, is_completed, sort_order;
        """,
        (payload.get("title"), is_done, cid),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Checklist item not found")
    return {"success": True, "data": row}


@router.delete("/v1-work/sprints/{sprint_id}/work-items/{item_id}")
async def compat_work_remove_item_from_sprint(sprint_id: str, item_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    iid = _require_uuid(item_id, "item_id")
    await exec_sql("UPDATE public.platform_work_items SET sprint_id = NULL, updated_at = NOW() WHERE id = %s::uuid AND sprint_id = %s::uuid;", (iid, sid), fetch=False)
    return {"success": True}


@router.post("/v1-work/sprints/{sprint_id}/work-items/move")
async def compat_work_move_items_to_sprint(sprint_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    target_sid = _safe_uuid(payload.get("target_sprint_id"))
    ids = [u for u in (_safe_uuid(x) for x in (payload.get("item_ids") or ([payload.get("item_id")] if payload.get("item_id") else []))) if u]
    if ids:
        await exec_sql("UPDATE public.platform_work_items SET sprint_id = %s::uuid, updated_at = NOW() WHERE id = ANY(%s::uuid[]);", (target_sid or sid, ids), fetch=False)
    return {"success": True, "moved": len(ids)}


@router.delete("/v1-work/sprints/{sprint_id}/members/{user_id}")
async def compat_work_remove_sprint_member(sprint_id: str, user_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.update", "platform.work.crud.delete"))):
    await exec_sql(
        "DELETE FROM public.platform_work_sprint_members WHERE sprint_id = %s::uuid AND user_id = %s::uuid;",
        (_require_uuid(sprint_id, "sprint_id"), _require_uuid(user_id, "user_id")),
        fetch=False,
    )
    return {"success": True}


@router.delete("/v1-work/sprints/{sprint_id}/blockers/{blocker_id}")
async def compat_work_delete_sprint_blocker(sprint_id: str, blocker_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    await exec_sql(
        "DELETE FROM public.platform_work_sprint_blockers WHERE sprint_id = %s::uuid AND id = %s::uuid;",
        (_require_uuid(sprint_id, "sprint_id"), _require_uuid(blocker_id, "blocker_id")),
        fetch=False,
    )
    return {"success": True}


@router.post("/v1-work/sprints/{sprint_id}/capacity/members")
async def compat_work_add_capacity_member(sprint_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update", "platform.work.crud.create"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    uid = _require_uuid(payload.get("user_id"), "user_id")
    row = await exec_one(
        """
        INSERT INTO public.platform_work_sprint_members (sprint_id, user_id, role, capacity_hours)
        VALUES (%s::uuid, %s::uuid, %s, %s::NUMERIC)
        ON CONFLICT (sprint_id, user_id) DO UPDATE SET role = EXCLUDED.role, capacity_hours = EXCLUDED.capacity_hours
        RETURNING id::text AS id, sprint_id::text, user_id::text, role, capacity_hours::float;
        """,
        (sid, uid, payload.get("role") or "contributor", float(payload.get("capacity_hours") or 40.0)),
    )
    return {"success": True, "data": row}


@router.delete("/v1-work/sprints/{sprint_id}/capacity/members/{user_id}")
async def compat_work_del_capacity_member(sprint_id: str, user_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    await exec_sql(
        "DELETE FROM public.platform_work_sprint_members WHERE sprint_id = %s::uuid AND user_id = %s::uuid;",
        (_require_uuid(sprint_id, "sprint_id"), _require_uuid(user_id, "user_id")),
        fetch=False,
    )
    return {"success": True}


@router.post("/v1-work/sprints/{sprint_id}/capacity/availability")
async def compat_work_add_availability(sprint_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update", "platform.work.crud.create"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    uid = _safe_uuid(payload.get("user_id"))
    row = await exec_one(
        """
        INSERT INTO public.platform_work_sprint_availability (sprint_id, user_id, date, available_hours, reason)
        VALUES (%s::uuid, %s::uuid, %s::DATE, %s::NUMERIC, %s)
        RETURNING id::text AS id, sprint_id::text, user_id::text, date::text, available_hours::float, reason;
        """,
        (sid, uid, payload.get("date"), float(payload.get("available_hours") or 8.0), payload.get("reason")),
    )
    return {"success": True, "data": row}


@router.delete("/v1-work/sprints/{sprint_id}/capacity/availability/{availability_id}")
async def compat_work_del_availability(sprint_id: str, availability_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    await exec_sql(
        "DELETE FROM public.platform_work_sprint_availability WHERE sprint_id = %s::uuid AND id = %s::uuid;",
        (_require_uuid(sprint_id, "sprint_id"), _require_uuid(availability_id, "availability_id")),
        fetch=False,
    )
    return {"success": True}


@router.post("/v1-work/sprints/{sprint_id}/capacity/rebalance")
async def compat_work_capacity_rebalance(sprint_id: str, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    members = await exec_sql(
        """
        SELECT sm.user_id::text AS user_id,
               COALESCE(sm.capacity_hours, 40)::float AS capacity_hours,
               COALESCE(SUM(wi.estimated_hours), 0)::float AS allocated_hours
        FROM public.platform_work_sprint_members sm
        LEFT JOIN public.platform_work_items wi
          ON wi.sprint_id = sm.sprint_id AND wi.assignee_id = sm.user_id AND wi.deleted_at IS NULL AND COALESCE(wi.status, '') NOT IN ('Done', 'Cancelled')
        WHERE sm.sprint_id = %s::uuid
        GROUP BY sm.user_id, sm.capacity_hours;
        """,
        (sid,),
    ) or []
    reassigned = 0
    if len(members) >= 2:
        over = [m for m in members if (m["allocated_hours"] - m["capacity_hours"]) > 0]
        under = sorted(members, key=lambda m: m["allocated_hours"] - m["capacity_hours"])
        target_uid = under[0]["user_id"] if under else None
        for m in over:
            if not target_uid or target_uid == m["user_id"]:
                continue
            cand = await exec_sql(
                "SELECT id::text AS id FROM public.platform_work_items WHERE sprint_id = %s::uuid AND assignee_id = %s::uuid AND deleted_at IS NULL AND COALESCE(status,'To Do') NOT IN ('Done','Cancelled') ORDER BY COALESCE(estimated_hours,4) DESC LIMIT 1;",
                (sid, m["user_id"]),
            ) or []
            if cand:
                await exec_sql(
                    "UPDATE public.platform_work_items SET assignee_id = %s::uuid, updated_at = NOW() WHERE id = %s::uuid;",
                    (target_uid, cand[0]["id"]),
                    fetch=False,
                )
                reassigned += 1
    return {
        "success": True,
        "sprint_id": sid,
        "reassigned_count": reassigned,
        "member_count": len(members),
        "message": f"Rebalanced {reassigned} work item(s) across {len(members)} active sprint members." if reassigned else "Sprint workload evaluated across active members; no overloaded items needed reassignment.",
    }


@router.get("/v1-work/sprints/{sprint_id}/capacity/export")
async def compat_work_capacity_export(sprint_id: str, _: dict = Depends(require_platform_permission("platform.work.tab.sprints.view", "platform.work.read", "platform.work.crud.read"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    rows = await exec_sql(
        """
        SELECT COALESCE(pu.full_name, 'Unassigned') AS member_name,
               COALESCE(sm.capacity_hours, 40)::float AS capacity_hours,
               COALESCE(SUM(wi.estimated_hours), 0)::float AS allocated_hours
        FROM public.platform_work_sprint_members sm
        LEFT JOIN public.platform_users pu ON pu.id = sm.user_id
        LEFT JOIN public.platform_work_items wi ON wi.sprint_id = sm.sprint_id AND wi.assignee_id = sm.user_id AND wi.deleted_at IS NULL
        WHERE sm.sprint_id = %s::uuid
        GROUP BY pu.full_name, sm.capacity_hours;
        """,
        (sid,),
    ) or []
    return _csv_response(
        f"sprint_{sid[:8]}_capacity.csv",
        ["Member", "Capacity Hours", "Allocated Hours"],
        [[r["member_name"], r["capacity_hours"], r["allocated_hours"]] for r in rows],
    )


async def _retro_payload(sid: str) -> Dict[str, Any]:
    session = await exec_one("SELECT * FROM public.platform_work_sprint_retrospectives WHERE sprint_id = %s::uuid LIMIT 1;", (sid,))
    entries = await exec_sql("SELECT id::text AS id, sprint_id::text, category, content, votes, author_id::text, created_at FROM public.platform_work_retro_entries WHERE sprint_id = %s::uuid ORDER BY votes DESC, created_at ASC;", (sid,)) or []
    actions = await exec_sql("SELECT id::text AS id, sprint_id::text, title, description, status, owner_id::text, linked_work_item_id::text, due_date::text, created_at FROM public.platform_work_retro_action_items WHERE sprint_id = %s::uuid ORDER BY created_at DESC;", (sid,)) or []
    feedback = await exec_sql("SELECT id::text AS id, sprint_id::text, rating, comment, author_id::text, created_at FROM public.platform_work_retro_feedback WHERE sprint_id = %s::uuid ORDER BY created_at DESC;", (sid,)) or []
    return {
        "session": session or {"sprint_id": sid, "status": "draft", "template": "mad_sad_glad", "notes": ""},
        "entries": entries,
        "action_items": actions,
        "feedback": feedback,
    }


@router.get("/v1-work/sprints/{sprint_id}/retrospective")
async def compat_work_retro_get(sprint_id: str, _: dict = Depends(require_platform_permission("platform.work.tab.sprints.view", "platform.work.read", "platform.work.crud.read"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    data = await _retro_payload(sid)
    return {"success": True, **data, "data": data}


@router.patch("/v1-work/sprints/{sprint_id}/retrospective")
async def compat_work_retro_patch(sprint_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    await exec_sql(
        """
        INSERT INTO public.platform_work_sprint_retrospectives (sprint_id, status, template, notes, updated_by)
        VALUES (%s::uuid, COALESCE(%s, 'active'), COALESCE(%s, 'mad_sad_glad'), %s, %s::uuid)
        ON CONFLICT (sprint_id) DO UPDATE SET
            status = COALESCE(%s, public.platform_work_sprint_retrospectives.status),
            template = COALESCE(%s, public.platform_work_sprint_retrospectives.template),
            notes = COALESCE(%s, public.platform_work_sprint_retrospectives.notes),
            updated_by = EXCLUDED.updated_by,
            updated_at = NOW();
        """,
        (sid, payload.get("status"), payload.get("template"), payload.get("notes"), actor["id"], payload.get("status"), payload.get("template"), payload.get("notes")),
        fetch=False,
    )
    data = await _retro_payload(sid)
    return {"success": True, **data}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/start")
@router.post("/v1-work/sprints/{sprint_id}/retrospective/close")
@router.post("/v1-work/sprints/{sprint_id}/retrospective/reopen")
@router.post("/v1-work/sprints/{sprint_id}/retrospective/start-new")
@router.post("/v1-work/sprints/{sprint_id}/retrospective/reset")
async def compat_work_retro_lifecycle(sprint_id: str, request: Request, actor: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    action = request.url.path.rstrip("/").rsplit("/", 1)[-1]
    sid = _require_uuid(sprint_id, "sprint_id")
    if action == "reset":
        await exec_sql("DELETE FROM public.platform_work_retro_entries WHERE sprint_id = %s::uuid;", (sid,), fetch=False)
        await exec_sql("DELETE FROM public.platform_work_retro_action_items WHERE sprint_id = %s::uuid;", (sid,), fetch=False)
        await exec_sql("DELETE FROM public.platform_work_retro_feedback WHERE sprint_id = %s::uuid;", (sid,), fetch=False)
    new_status = "closed" if action == "close" else ("draft" if action == "reset" else "active")
    await exec_sql(
        """
        INSERT INTO public.platform_work_sprint_retrospectives (sprint_id, status, started_at, closed_at, updated_by)
        VALUES (%s::uuid, %s, CASE WHEN %s = 'active' THEN NOW() ELSE NULL END, CASE WHEN %s = 'closed' THEN NOW() ELSE NULL END, %s::uuid)
        ON CONFLICT (sprint_id) DO UPDATE SET
            status = EXCLUDED.status,
            started_at = COALESCE(public.platform_work_sprint_retrospectives.started_at, EXCLUDED.started_at),
            closed_at = CASE WHEN EXCLUDED.status = 'closed' THEN NOW() ELSE NULL END,
            updated_by = EXCLUDED.updated_by,
            updated_at = NOW();
        """,
        (sid, new_status, new_status, new_status, actor["id"]),
        fetch=False,
    )
    data = await _retro_payload(sid)
    return {"success": True, **data}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/entries")
async def compat_work_retro_add_entry(sprint_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    row = await exec_one(
        """
        INSERT INTO public.platform_work_retro_entries (sprint_id, category, content, author_id)
        VALUES (%s::uuid, %s, %s, %s::uuid)
        RETURNING id::text AS id, sprint_id::text, category, content, votes, author_id::text, created_at;
        """,
        (sid, str(payload.get("category") or "went_well"), str(payload.get("content") or "").strip(), actor["id"]),
    )
    return {"success": True, "data": row}


@router.patch("/v1-work/sprints/{sprint_id}/retrospective/entries/{entry_id}")
async def compat_work_retro_update_entry(sprint_id: str, entry_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    row = await exec_one(
        """
        UPDATE public.platform_work_retro_entries
        SET category = COALESCE(NULLIF(TRIM(%s), ''), category),
            content = COALESCE(NULLIF(TRIM(%s), ''), content),
            updated_at = NOW()
        WHERE sprint_id = %s::uuid AND id = %s::uuid
        RETURNING id::text AS id, category, content, votes;
        """,
        (payload.get("category"), payload.get("content"), _require_uuid(sprint_id, "sprint_id"), _require_uuid(entry_id, "entry_id")),
    )
    return {"success": True, "data": row or {}}


@router.delete("/v1-work/sprints/{sprint_id}/retrospective/entries/{entry_id}")
async def compat_work_retro_delete_entry(sprint_id: str, entry_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    await exec_sql(
        "DELETE FROM public.platform_work_retro_entries WHERE sprint_id = %s::uuid AND id = %s::uuid;",
        (_require_uuid(sprint_id, "sprint_id"), _require_uuid(entry_id, "entry_id")),
        fetch=False,
    )
    return {"success": True}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/entries/{entry_id}/vote")
async def compat_work_retro_vote_entry(sprint_id: str, entry_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.update", "platform.work.read"))):
    row = await exec_one(
        "UPDATE public.platform_work_retro_entries SET votes = votes + 1, updated_at = NOW() WHERE sprint_id = %s::uuid AND id = %s::uuid RETURNING id::text AS id, votes;",
        (_require_uuid(sprint_id, "sprint_id"), _require_uuid(entry_id, "entry_id")),
    )
    return {"success": True, "data": row or {}}


@router.get("/v1-work/sprints/{sprint_id}/retrospective/entries/{entry_id}/comments")
async def compat_work_retro_entry_comments(sprint_id: str, entry_id: str, _: dict = Depends(require_platform_permission("platform.work.tab.sprints.view", "platform.work.read", "platform.work.crud.read"))):
    _require_uuid(sprint_id, "sprint_id")
    eid = _require_uuid(entry_id, "entry_id")
    rows = await exec_sql(
        """
        SELECT c.id::text AS id, c.entry_id::text, c.content, c.author_id::text,
               COALESCE(pu.full_name, 'Platform User') AS author_name, c.created_at
        FROM public.platform_work_retro_comments c
        LEFT JOIN public.platform_users pu ON pu.id = c.author_id
        WHERE c.entry_id = %s::uuid ORDER BY c.created_at ASC;
        """,
        (eid,),
    ) or []
    return {"success": True, "comments": rows, "data": rows}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/entries/{entry_id}/comments")
async def compat_work_retro_add_comment(sprint_id: str, entry_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    _require_uuid(sprint_id, "sprint_id")
    eid = _require_uuid(entry_id, "entry_id")
    row = await exec_one(
        "INSERT INTO public.platform_work_retro_comments (entry_id, author_id, content) VALUES (%s::uuid, %s::uuid, %s) RETURNING id::text AS id, entry_id::text, content, created_at;",
        (eid, actor["id"], str(payload.get("content") or payload.get("comment") or "").strip()),
    )
    return {"success": True, "data": row}


@router.delete("/v1-work/sprints/{sprint_id}/retrospective/entries/{entry_id}/comments/{comment_id}")
async def compat_work_retro_del_comment(sprint_id: str, entry_id: str, comment_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    _require_uuid(sprint_id, "sprint_id")
    _require_uuid(entry_id, "entry_id")
    await exec_sql("DELETE FROM public.platform_work_retro_comments WHERE id = %s::uuid;", (_require_uuid(comment_id, "comment_id"),), fetch=False)
    return {"success": True}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/action-items")
async def compat_work_retro_add_action(sprint_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    row = await exec_one(
        """
        INSERT INTO public.platform_work_retro_action_items (sprint_id, title, description, status, owner_id, due_date)
        VALUES (%s::uuid, %s, %s, %s, %s::uuid, %s::DATE)
        RETURNING id::text AS id, sprint_id::text, title, description, status, owner_id::text, due_date::text, created_at;
        """,
        (sid, str(payload.get("title") or "Action Item"), payload.get("description"), str(payload.get("status") or "open"), _safe_uuid(payload.get("owner_id")), payload.get("due_date")),
    )
    return {"success": True, "data": row}


@router.patch("/v1-work/sprints/{sprint_id}/retrospective/action-items/{action_id}")
async def compat_work_retro_update_action(sprint_id: str, action_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    row = await exec_one(
        """
        UPDATE public.platform_work_retro_action_items
        SET title = COALESCE(NULLIF(TRIM(%s), ''), title),
            description = COALESCE(%s, description),
            status = COALESCE(NULLIF(TRIM(%s), ''), status),
            updated_at = NOW()
        WHERE sprint_id = %s::uuid AND id = %s::uuid
        RETURNING id::text AS id, title, description, status;
        """,
        (payload.get("title"), payload.get("description"), payload.get("status"), _require_uuid(sprint_id, "sprint_id"), _require_uuid(action_id, "action_id")),
    )
    return {"success": True, "data": row or {}}


@router.delete("/v1-work/sprints/{sprint_id}/retrospective/action-items/{action_id}")
async def compat_work_retro_del_action(sprint_id: str, action_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    await exec_sql(
        "DELETE FROM public.platform_work_retro_action_items WHERE sprint_id = %s::uuid AND id = %s::uuid;",
        (_require_uuid(sprint_id, "sprint_id"), _require_uuid(action_id, "action_id")),
        fetch=False,
    )
    return {"success": True}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/action-items/{action_id}/convert-to-work-item")
async def compat_work_retro_convert_action(sprint_id: str, action_id: str, actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    aid = _require_uuid(action_id, "action_id")
    act = await exec_one("SELECT * FROM public.platform_work_retro_action_items WHERE id = %s::uuid AND sprint_id = %s::uuid;", (aid, sid))
    if not act:
        raise HTTPException(status_code=404, detail="Action item not found")
    res = await call_sp("fn_platform_compat_work_upsert_item", "%s::UUID, %s::JSONB, %s::UUID", (None, json.dumps({"title": act["title"], "description": act.get("description") or "", "sprint_id": sid, "work_type": "TASK"}), actor["id"])) or {}
    wid = _safe_uuid(res.get("id"))
    if wid:
        await exec_sql("UPDATE public.platform_work_retro_action_items SET linked_work_item_id = %s::uuid, updated_at = NOW() WHERE id = %s::uuid;", (wid, aid), fetch=False)
    return {"success": True, "work_item_id": wid}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/action-items/{action_id}/link-work-item")
async def compat_work_retro_link_action(sprint_id: str, action_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    aid = _require_uuid(action_id, "action_id")
    wid = _require_uuid(payload.get("work_item_id"), "work_item_id")
    await exec_sql("UPDATE public.platform_work_retro_action_items SET linked_work_item_id = %s::uuid, updated_at = NOW() WHERE sprint_id = %s::uuid AND id = %s::uuid;", (wid, sid, aid), fetch=False)
    return {"success": True, "linked_work_item_id": wid}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/action-items/bulk-update")
async def compat_work_retro_bulk_actions(sprint_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    ids = [u for u in (_safe_uuid(x) for x in (payload.get("ids") or payload.get("action_item_ids") or [])) if u]
    status = str(payload.get("status") or "completed")
    if ids:
        await exec_sql("UPDATE public.platform_work_retro_action_items SET status = %s, updated_at = NOW() WHERE sprint_id = %s::uuid AND id = ANY(%s::uuid[]);", (status, sid, ids), fetch=False)
    return {"success": True, "updated": len(ids)}


@router.post("/v1-work/sprints/{sprint_id}/retrospective/feedback")
async def compat_work_retro_add_feedback(sprint_id: str, payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.create", "platform.work.crud.update"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    row = await exec_one(
        "INSERT INTO public.platform_work_retro_feedback (sprint_id, rating, comment, author_id) VALUES (%s::uuid, %s::INT, %s, %s::uuid) RETURNING id::text AS id, sprint_id::text, rating, comment, created_at;",
        (sid, int(payload.get("rating") or 5), payload.get("comment") or payload.get("feedback") or "", actor["id"]),
    )
    return {"success": True, "data": row}


@router.patch("/v1-work/sprints/{sprint_id}/retrospective/feedback/{feedback_id}")
async def compat_work_retro_patch_feedback(sprint_id: str, feedback_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    row = await exec_one(
        "UPDATE public.platform_work_retro_feedback SET rating = COALESCE(%s::INT, rating), comment = COALESCE(%s, comment), updated_at = NOW() WHERE sprint_id = %s::uuid AND id = %s::uuid RETURNING id::text AS id, rating, comment;",
        (payload.get("rating"), payload.get("comment"), _require_uuid(sprint_id, "sprint_id"), _require_uuid(feedback_id, "feedback_id")),
    )
    return {"success": True, "data": row or {}}


@router.delete("/v1-work/sprints/{sprint_id}/retrospective/feedback/{feedback_id}")
async def compat_work_retro_del_feedback(sprint_id: str, feedback_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete", "platform.work.crud.update"))):
    await exec_sql("DELETE FROM public.platform_work_retro_feedback WHERE sprint_id = %s::uuid AND id = %s::uuid;", (_require_uuid(sprint_id, "sprint_id"), _require_uuid(feedback_id, "feedback_id")), fetch=False)
    return {"success": True}


@router.get("/v1-work/sprints/{sprint_id}/retrospective/export")
async def compat_work_retro_export(sprint_id: str, _: dict = Depends(require_platform_permission("platform.work.tab.sprints.view", "platform.work.read", "platform.work.crud.read"))):
    sid = _require_uuid(sprint_id, "sprint_id")
    data = await _retro_payload(sid)
    rows = [[e["category"], e["content"], e["votes"], e["created_at"]] for e in data["entries"]]
    return _csv_response(f"sprint_{sid[:8]}_retrospective.csv", ["Category", "Content", "Votes", "Created At"], rows)


@router.get("/v1-work/teams/export")
async def compat_work_teams_export(_: dict = Depends(require_platform_permission("platform.work.tab.team.view", "platform.work.read", "platform.work.crud.read"))):
    rows = await exec_sql(
        "SELECT name, description, COALESCE(team_type, 'squad') AS team_type FROM public.platform_work_teams WHERE COALESCE(is_active, TRUE) = TRUE ORDER BY name ASC;"
    ) or []
    return _csv_response("platform_work_teams.csv", ["Team Name", "Description", "Team Type"], [[r["name"], r.get("description") or "", r["team_type"]] for r in rows])


@router.post("/v1-work/teams")
async def compat_work_create_team(payload: dict, actor: dict = Depends(require_platform_permission("platform.work.crud.create"))):
    tid = str(uuid.uuid4())
    row = await exec_one(
        """
        INSERT INTO public.platform_work_teams (id, name, description, team_type, lead_id, is_active, created_at)
        VALUES (%s::uuid, %s, %s, %s, %s::uuid, TRUE, NOW())
        RETURNING id::text AS id, name, description, team_type;
        """,
        (tid, str(payload.get("name") or "New Team").strip(), payload.get("description") or "", str(payload.get("team_type") or "squad"), _safe_uuid(payload.get("lead_id")) or actor["id"]),
    )
    return {"success": True, "id": tid, "team": row, "data": row}


@router.patch("/v1-work/teams/{team_id}")
async def compat_work_update_team(team_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    tid = _require_uuid(team_id, "team_id")
    row = await exec_one(
        """
        UPDATE public.platform_work_teams
        SET name = COALESCE(NULLIF(TRIM(%s), ''), name),
            description = COALESCE(%s, description)
        WHERE id = %s::uuid
        RETURNING id::text AS id, name, description, team_type;
        """,
        (payload.get("name"), payload.get("description"), tid),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Team not found")
    return {"success": True, "team": row, "data": row}


@router.post("/v1-work/teams/{team_id}/duplicate")
async def compat_work_duplicate_team(team_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.create"))):
    tid = _require_uuid(team_id, "team_id")
    src = await exec_one("SELECT * FROM public.platform_work_teams WHERE id = %s::uuid;", (tid,))
    if not src:
        raise HTTPException(status_code=404, detail="Team not found")
    new_tid = str(uuid.uuid4())
    row = await exec_one(
        "INSERT INTO public.platform_work_teams (id, name, description, team_type, lead_id, is_active, created_at) VALUES (%s::uuid, %s, %s, %s, %s::uuid, TRUE, NOW()) RETURNING id::text AS id, name, description, team_type;",
        (new_tid, f"{src['name']} (Copy)", src.get("description") or "", src.get("team_type") or "squad", src.get("lead_id")),
    )
    return {"success": True, "id": new_tid, "team": row, "data": row}


@router.delete("/v1-work/teams/{team_id}")
async def compat_work_delete_team(team_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.delete"))):
    tid = _require_uuid(team_id, "team_id")
    await exec_sql("DELETE FROM public.platform_work_team_members WHERE team_id = %s::uuid;", (tid,), fetch=False)
    await exec_sql("DELETE FROM public.platform_work_teams WHERE id = %s::uuid;", (tid,), fetch=False)
    return {"success": True}


@router.post("/v1-work/teams/{team_id}/members")
async def compat_work_add_team_members(team_id: str, payload: dict, _: dict = Depends(require_platform_permission("platform.work.crud.update"))):
    tid = _require_uuid(team_id, "team_id")
    raw = payload.get("user_ids") or ([payload.get("user_id")] if payload.get("user_id") else [])
    added = 0
    for uid in (_safe_uuid(x) for x in raw):
        if not uid:
            continue
        await exec_sql(
            """
            INSERT INTO public.platform_work_team_members (team_id, user_id, role, capacity_hours_per_day)
            VALUES (%s::uuid, %s::uuid, %s, %s::NUMERIC)
            ON CONFLICT (team_id, user_id) DO UPDATE SET role = EXCLUDED.role, capacity_hours_per_day = EXCLUDED.capacity_hours_per_day;
            """,
            (tid, uid, payload.get("role") or "member", float(payload.get("capacity_hours_per_day") or 8)),
            fetch=False,
        )
        added += 1
    return {"success": True, "added": added}


@router.delete("/v1-work/teams/{team_id}/members/{user_id}")
async def compat_work_del_team_member(team_id: str, user_id: str, _: dict = Depends(require_platform_permission("platform.work.crud.update", "platform.work.crud.delete"))):
    await exec_sql(
        "DELETE FROM public.platform_work_team_members WHERE team_id = %s::uuid AND user_id = %s::uuid;",
        (_require_uuid(team_id, "team_id"), _require_uuid(user_id, "user_id")),
        fetch=False,
    )
    return {"success": True}


# ============================================================================
# 6. SYSTEM CONFIG / BACKUPS / INTEGRATIONS / WEBHOOKS COMPAT DELEGATION
# ============================================================================
def _parse_model(model_cls, payload: dict):
    try:
        return model_cls(**(payload or {}))
    except ValidationError as exc:
        raise HTTPException(status_code=422, detail=exc.errors())


@router.get("/admin-system-config")
async def compat_syscfg_get(
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.read")),
):
    from app.api.system_config import get_system_config
    return await get_system_config(institute_id=institute_id, user=await _as_admin_user(actor))


@router.put("/admin-system-config")
async def compat_syscfg_put(
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config import SystemConfigSave, save_system_config
    return await save_system_config(payload=_parse_model(SystemConfigSave, payload), user=await _as_admin_user(actor))


@router.get("/admin-system-config/stats")
async def compat_syscfg_stats(
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.read")),
):
    from app.api.system_config import get_system_config_stats
    return await get_system_config_stats(institute_id=institute_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/upload")
async def compat_syscfg_upload(
    request: Request,
    file: UploadFile = File(...),
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update", "platform.configuration.crud.create")),
):
    from app.api.system_config import upload_system_file
    return await upload_system_file(request=request, file=file, user=await _as_admin_user(actor))


@router.get("/admin-system-config/communication-lookups")
async def compat_syscfg_comm_lookups(
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.read")),
):
    from app.api.system_config import get_system_config_communication_lookups
    return await get_system_config_communication_lookups(institute_id=institute_id, user=await _as_admin_user(actor))


@router.get("/admin-system-config/sms-gateway/sims")
async def compat_syscfg_sims(
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.read")),
):
    from app.api.system_config import list_registered_gateway_sims
    return await list_registered_gateway_sims(institute_id=institute_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/sms-gateway/verify-sim")
async def compat_syscfg_verify_sim(payload: dict, actor: dict = Depends(require_platform_permission("platform.configuration.crud.update"))):
    from app.api.system_config import VerifySimSenderPayload, verify_sms_gateway_sim
    return await verify_sms_gateway_sim(payload=_parse_model(VerifySimSenderPayload, payload), user=await _as_admin_user(actor))


@router.post("/admin-system-config/email/test")
async def compat_syscfg_email_test(payload: dict, actor: dict = Depends(require_platform_permission("platform.configuration.crud.update"))):
    from app.api.system_config import EmailTestPayload, test_system_email_smtp
    return await test_system_email_smtp(payload=_parse_model(EmailTestPayload, payload), user=await _as_admin_user(actor))


@router.post("/admin-system-config/sms/test")
async def compat_syscfg_sms_test(payload: dict, actor: dict = Depends(require_platform_permission("platform.configuration.crud.update"))):
    from app.api.system_config import SmsTestPayload, send_test_sms_via_queue
    return await send_test_sms_via_queue(payload=_parse_model(SmsTestPayload, payload), user=await _as_admin_user(actor))


@router.post("/admin-system-config/maintenance/clear-cache")
async def compat_syscfg_clear_cache(actor: dict = Depends(require_platform_permission("platform.configuration.crud.update"))):
    from app.api.system_config import clear_system_cache
    return await clear_system_cache(user=await _as_admin_user(actor))


@router.post("/admin-system-config/maintenance/health-check")
async def compat_syscfg_health_check(actor: dict = Depends(require_platform_permission("platform.configuration.read"))):
    from app.api.system_config import system_health_check
    return await system_health_check(user=await _as_admin_user(actor))


@router.get("/admin-system-config/advanced/telemetry")
async def compat_syscfg_adv_telemetry(
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.read")),
):
    from app.api.system_config_enterprise import get_advanced_telemetry
    return await get_advanced_telemetry(institute_id=institute_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/advanced/integrity-scan")
async def compat_syscfg_adv_scan(
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import run_advanced_integrity_scan
    return await run_advanced_integrity_scan(institute_id=institute_id, user=await _as_admin_user(actor))


@router.get("/admin-system-config/backups/overview")
async def compat_syscfg_backups_overview(
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.read")),
):
    from app.api.system_config_enterprise import get_backups_overview
    return await get_backups_overview(institute_id=institute_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/backups/create")
async def compat_syscfg_backups_create(
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.create")),
):
    from app.api.system_config_enterprise import BackupCreateRequest, create_institute_backup
    return await create_institute_backup(body=_parse_model(BackupCreateRequest, payload), user=await _as_admin_user(actor))


@router.get("/admin-system-config/backups/{backup_id}/download")
async def compat_syscfg_backups_download(
    backup_id: str,
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.read")),
):
    from app.api.system_config_enterprise import download_institute_backup
    return await download_institute_backup(backup_id=backup_id, institute_id=institute_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/backups/{backup_id}/verify")
async def compat_syscfg_backups_verify(
    backup_id: str,
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import BackupVerifyRequest, verify_institute_backup
    return await verify_institute_backup(backup_id=backup_id, body=_parse_model(BackupVerifyRequest, payload), user=await _as_admin_user(actor))


@router.delete("/admin-system-config/backups/{backup_id}")
async def compat_syscfg_backups_delete(
    backup_id: str,
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.delete")),
):
    from app.api.system_config_enterprise import delete_institute_backup
    return await delete_institute_backup(backup_id=backup_id, institute_id=institute_id, user=await _as_admin_user(actor))


@router.put("/admin-system-config/backups/schedule")
async def compat_syscfg_backups_schedule(
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import BackupScheduleUpdate, save_backup_schedule
    return await save_backup_schedule(body=_parse_model(BackupScheduleUpdate, payload), user=await _as_admin_user(actor))


@router.post("/admin-system-config/backups/restore")
async def compat_syscfg_backups_restore(
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import BackupRestoreByIdRequest, restore_from_server_archive
    return await restore_from_server_archive(body=_parse_model(BackupRestoreByIdRequest, payload), user=await _as_admin_user(actor))


@router.get("/admin-system-config/integrations/overview")
async def compat_syscfg_integrations_overview(
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.read")),
):
    from app.api.system_config_enterprise import get_integrations_overview
    return await get_integrations_overview(institute_id=institute_id, user=await _as_admin_user(actor))


@router.put("/admin-system-config/integrations/connectors/{connector_code}")
async def compat_syscfg_connector_save(
    connector_code: str,
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import ConnectorSaveRequest, save_connector_config
    return await save_connector_config(connector_code=connector_code, body=_parse_model(ConnectorSaveRequest, payload), user=await _as_admin_user(actor))


@router.post("/admin-system-config/integrations/connectors/{connector_code}/test")
async def compat_syscfg_connector_test(
    connector_code: str,
    institute_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import test_connector_health
    return await test_connector_health(connector_code=connector_code, institute_id=institute_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/webhooks")
async def compat_syscfg_webhook_create(
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.create")),
):
    from app.api.system_config_enterprise import WebhookCreateRequest, create_webhook_endpoint
    return await create_webhook_endpoint(body=_parse_model(WebhookCreateRequest, payload), user=await _as_admin_user(actor))


@router.put("/admin-system-config/webhooks/{webhook_id}")
async def compat_syscfg_webhook_update(
    webhook_id: str,
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import WebhookUpdateRequest, update_webhook_endpoint
    return await update_webhook_endpoint(webhook_id=webhook_id, body=_parse_model(WebhookUpdateRequest, payload), user=await _as_admin_user(actor))


@router.delete("/admin-system-config/webhooks/{webhook_id}")
async def compat_syscfg_webhook_delete(
    webhook_id: str,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.delete")),
):
    from app.api.system_config_enterprise import delete_webhook_endpoint
    return await delete_webhook_endpoint(webhook_id=webhook_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/webhooks/{webhook_id}/rotate-secret")
async def compat_syscfg_webhook_rotate(
    webhook_id: str,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import rotate_webhook_secret
    return await rotate_webhook_secret(webhook_id=webhook_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/webhooks/{webhook_id}/reveal-secret")
async def compat_syscfg_webhook_reveal(
    webhook_id: str,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update", "platform.configuration.tab.security.view")),
):
    from app.api.system_config_enterprise import reveal_webhook_secret
    return await reveal_webhook_secret(webhook_id=webhook_id, user=await _as_admin_user(actor))


@router.post("/admin-system-config/webhooks/{webhook_id}/test")
async def compat_syscfg_webhook_test(
    webhook_id: str,
    payload: dict,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import WebhookTestRequest, test_webhook_delivery
    return await test_webhook_delivery(webhook_id=webhook_id, body=_parse_model(WebhookTestRequest, payload), user=await _as_admin_user(actor))


@router.post("/admin-system-config/webhooks/deliveries/{delivery_id}/replay")
async def compat_syscfg_webhook_replay(
    delivery_id: str,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update")),
):
    from app.api.system_config_enterprise import replay_webhook_delivery
    return await replay_webhook_delivery(delivery_id=delivery_id, user=await _as_admin_user(actor))
