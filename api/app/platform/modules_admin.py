"""
Platform Modules Management Endpoints
=====================================
Migrated cleanly from Institute Admin to Platform Users.
Backed exclusively by PostgreSQL stored procedures & Platform RBAC.
"""

from __future__ import annotations

import json
import logging
from typing import Any, Dict, Optional

logger = logging.getLogger(__name__)

from fastapi import APIRouter, Depends, HTTPException, Query, Request

from app.core.platform_security import (
    enforce_platform_institute_scope,
    record_platform_audit,
    require_platform_permission,
)
from app.services.db_pool import call_sp

router = APIRouter(prefix="/modules", tags=["Platform Modules Management"])


@router.get("/institutes")
async def list_module_institutes(
    sort_by: str = Query("name"),
    sort_dir: str = Query("ASC"),
    actor: dict = Depends(require_platform_permission("platform.modules.tab.assign_modules.view", "platform.modules.read")),
):
    sd = "DESC" if (sort_dir or "ASC").upper() == "DESC" else "ASC"
    institutes = await call_sp("fn_platform_modules_institutes_list", "%s::UUID, %s, %s", (actor["id"], sort_by or "name", sd)) or []
    return {"success": True, "data": {"institutes": institutes}}


@router.post("/institutes/bulk-toggles")
async def bulk_update_institute_module_toggles(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.update")),
):
    """Bulk-update module_toggles across multiple institutes in a single SP transaction."""
    updates = payload.get("updates") or []
    if not isinstance(updates, list) or not updates:
        raise HTTPException(status_code=400, detail="updates list is required")
    sanitized = []
    for item in updates:
        if not isinstance(item, dict):
            continue
        inst_id = str(item.get("institute_id") or "").strip()
        if not inst_id:
            continue
        enforce_platform_institute_scope(actor, inst_id)
        sanitized.append({
            "institute_id": inst_id,
            "module_toggles": item.get("module_toggles") or {},
        })
    if not sanitized:
        raise HTTPException(status_code=400, detail="No valid institute updates provided")

    res = await call_sp(
        "fn_platform_bulk_update_institute_modules",
        "%s::JSONB, %s::UUID",
        (json.dumps(sanitized), actor["id"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to bulk update institute modules")

    await record_platform_audit(
        actor,
        "PLATFORM_INSTITUTES_MODULES_BULK_UPDATED",
        "institutes",
        ",".join(str(x) for x in (res.get("institute_ids") or [])),
        request=request,
        metadata={"updated_count": res.get("updated_count", 0)},
    )
    return {"success": True, **res}


@router.put("/institutes/{institute_id}/toggles")
async def update_institute_module_toggles(
    institute_id: str,
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.update")),
):
    enforce_platform_institute_scope(actor, institute_id)
    toggles = payload.get("module_toggles")
    if not isinstance(toggles, dict):
        raise HTTPException(status_code=400, detail="module_toggles object is required")
    res = await call_sp(
        "fn_platform_institute_update_modules",
        "%s::UUID, %s::JSONB, %s::UUID",
        (institute_id, json.dumps(toggles), actor["id"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Institute not found")
    await record_platform_audit(
        actor,
        "INSTITUTE_MODULES_UPDATED",
        "institutes",
        institute_id,
        target_institute_id=institute_id,
        request=request,
        metadata={"enabled_count": sum(1 for v in toggles.values() if v is True)},
    )
    return {"success": True, "data": res}


@router.get("/catalog")
async def list_modules_catalog(
    sort_by: str = Query("name"),
    sort_dir: str = Query("ASC"),
    _: dict = Depends(require_platform_permission("platform.modules.tab.all_modules.view", "platform.modules.read")),
):
    sd = "DESC" if (sort_dir or "ASC").upper() == "DESC" else "ASC"
    items = await call_sp("fn_platform_modules_catalog_list", "%s, %s", (sort_by or "name", sd)) or []
    return {"success": True, "data": items}


@router.post("/catalog")
async def create_catalog_module(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.create")),
):
    res = await call_sp(
        "fn_platform_modules_upsert",
        "%s::BOOLEAN, %s, %s::JSONB, %s::UUID",
        (True, payload.get("id"), json.dumps(payload), actor["id"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to create module")
    await record_platform_audit(
        actor,
        "PLATFORM_MODULE_CREATED",
        "modules",
        str(payload.get("id") or ""),
        request=request,
    )
    return {"success": True, "data": res.get("data")}


@router.put("/catalog/{module_id}")
async def update_catalog_module(
    module_id: str,
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.update")),
):
    res = await call_sp(
        "fn_platform_modules_upsert",
        "%s::BOOLEAN, %s, %s::JSONB, %s::UUID",
        (False, module_id, json.dumps(payload), actor["id"]),
    ) or {}
    if not res.get("success"):
        code = int(res.get("status_code") or (404 if "not found" in str(res.get("error", "")).lower() else 400))
        raise HTTPException(status_code=code, detail=res.get("error") or "Failed to update module")
    await record_platform_audit(
        actor,
        "PLATFORM_MODULE_UPDATED",
        "modules",
        module_id,
        request=request,
    )
    return {"success": True, "data": res.get("data")}


@router.delete("/catalog/{module_id}")
async def delete_catalog_module(
    module_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.delete")),
):
    res = await call_sp(
        "fn_platform_modules_delete",
        "%s, %s::UUID",
        (module_id, actor["id"]),
    ) or {}
    if not res.get("success"):
        code = int(res.get("status_code") or 400)
        raise HTTPException(status_code=code, detail=res.get("error") or "Failed to delete module")
    await record_platform_audit(
        actor,
        "PLATFORM_MODULE_DELETED",
        "modules",
        module_id,
        request=request,
    )
    return {"success": True, "message": res.get("message") or "Module deleted successfully"}


@router.get("/categories")
async def list_module_categories(
    sort_by: Optional[str] = Query(None),
    sort_dir: str = Query("ASC"),
    sort_order: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.modules.tab.categories.view", "platform.modules.read")),
):
    eff_dir = "DESC" if (sort_order or sort_dir or "ASC").strip().upper() == "DESC" else "ASC"
    eff_sort = (sort_by or "name").strip()
    items = await call_sp(
        "fn_platform_module_categories_list",
        "%s, %s",
        (eff_sort, eff_dir),
    ) or []
    return {"success": True, "data": items}


@router.post("/categories")
async def create_module_category(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.create")),
):
    res = await call_sp(
        "fn_platform_module_categories_upsert",
        "%s, %s::JSONB, %s::UUID",
        (None, json.dumps(payload), actor["id"]),
    ) or {}
    if not res.get("success"):
        code = int(res.get("status_code") or 400)
        raise HTTPException(status_code=code, detail=res.get("error") or "Failed to create category")
    await record_platform_audit(
        actor,
        "PLATFORM_MODULE_CATEGORY_CREATED",
        "module_categories",
        str(payload.get("name") or ""),
        request=request,
    )
    return {"success": True, "data": res.get("data")}


@router.put("/categories/{name}")
async def update_module_category(
    name: str,
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.update")),
):
    res = await call_sp(
        "fn_platform_module_categories_upsert",
        "%s, %s::JSONB, %s::UUID",
        (name, json.dumps(payload), actor["id"]),
    ) or {}
    if not res.get("success"):
        code = int(res.get("status_code") or 400)
        raise HTTPException(status_code=code, detail=res.get("error") or "Failed to update category")
    await record_platform_audit(
        actor,
        "PLATFORM_MODULE_CATEGORY_UPDATED",
        "module_categories",
        name,
        request=request,
    )
    return {"success": True, "data": res.get("data")}


@router.delete("/categories/{name}")
async def delete_module_category(
    name: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.delete")),
):
    res = await call_sp(
        "fn_platform_module_categories_delete",
        "%s, %s::UUID",
        (name, actor["id"]),
    ) or {}
    if not res.get("success"):
        code = int(res.get("status_code") or 404)
        raise HTTPException(status_code=code, detail=res.get("error") or "Category not found")
    await record_platform_audit(
        actor,
        "PLATFORM_MODULE_CATEGORY_DELETED",
        "module_categories",
        name,
        request=request,
    )
    return {"success": True, "message": res.get("message") or "Category deleted successfully"}


@router.get("/requests")
async def list_module_requests(
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    actor: dict = Depends(require_platform_permission("platform.modules.tab.module_requests.view", "platform.modules.read")),
):
    sd = "ASC" if (sort_dir or "DESC").upper() == "ASC" else "DESC"
    items = await call_sp("fn_platform_module_requests_list", "%s, %s, %s::UUID", (sort_by or "created_at", sd, actor["id"])) or []
    return {"success": True, "data": items}


@router.post("/requests")
async def create_module_request(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.create")),
):
    module_id = str(payload.get("module_id") or "").strip()
    institute_id = str(payload.get("institute_id") or "").strip()
    if not module_id or not institute_id:
        raise HTTPException(status_code=400, detail="module_id and institute_id are required")
    enforce_platform_institute_scope(actor, institute_id)
    res = await call_sp(
        "fn_platform_module_requests_create",
        "%s::UUID, %s, %s::UUID, %s, %s, %s, %s, %s",
        (
            institute_id,
            module_id,
            actor["id"],
            payload.get("reason"),
            payload.get("additional_notes"),
            payload.get("required_for"),
            payload.get("expected_users"),
            payload.get("priority") or "Medium",
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to submit module request")
    await record_platform_audit(
        actor,
        "PLATFORM_MODULE_REQUEST_CREATED",
        "module_requests",
        str((res.get("data") or {}).get("id") or ""),
        target_institute_id=institute_id,
        request=request,
        metadata={"module_id": module_id},
    )
    return {"success": True, "data": res.get("data")}


@router.put("/requests/{request_id}")
async def decide_module_request(
    request_id: str,
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.update")),
):
    status = str(payload.get("status") or "").strip()
    reason = str(payload.get("rejection_reason") or payload.get("reason") or payload.get("note") or "").strip() or None
    from app.services.db_pool import exec_sql
    mrows = await exec_sql(
        "SELECT institute_id::TEXT AS institute_id, created_by::TEXT AS created_by, module_id FROM public.module_requests WHERE id = %s LIMIT 1;",
        (request_id,),
    ) or []
    if not mrows:
        raise HTTPException(status_code=404, detail="Module request not found")
    mr = mrows[0]
    if mr.get("institute_id"):
        enforce_platform_institute_scope(actor, str(mr["institute_id"]))

    res = await call_sp(
        "fn_platform_module_requests_decide",
        "%s, %s, %s::UUID, %s",
        (request_id, status, actor["id"], reason),
    ) or {}
    if not res.get("success"):
        code = int(res.get("status_code") or 400)
        raise HTTPException(status_code=code, detail=res.get("error") or "Failed to update request")
    try:
        from app.services.notification_hub import emit_notification, emit_role_notifications
        if mr.get("created_by") and str(mr["created_by"]) != str(actor["id"]):
            await emit_notification(
                title=f"Module Request {status.title()}",
                message=(f"Reason: {reason}" if reason and status.lower() == "rejected" else f"Your module request for '{mr.get('module_id') or 'module'}' was {status.lower()}."),
                notif_type="module_request",
                category="System",
                priority="high" if status.lower() == "rejected" else "normal",
                institute_id=mr.get("institute_id"),
                user_id=str(mr["created_by"]),
                reference_type="module_request",
                action_url="/platform/modules",
                portal_scope="all",
                actor_id=str(actor["id"]),
                actor_name=actor.get("full_name"),
                metadata={"request_id": request_id, "status": status, "reason": reason},
            )
        elif mr.get("institute_id"):
            await emit_role_notifications(
                institute_id=str(mr["institute_id"]),
                roles=("super_admin", "admin", "institute_admin", "owner"),
                title=f"Module Request {status.title()}",
                message=f"Module access request ({mr.get('module_id') or 'module'}) is now {status}" + (f": {reason}" if reason else "."),
                notif_type="module_request",
                category="System",
                priority="high" if status.lower() == "rejected" else "normal",
                reference_type="module_request",
                action_url="/platform/modules",
                portal_scope="all",
                exclude_user_id=str(actor["id"]),
                metadata={"request_id": request_id, "status": status},
            )
    except Exception as exc:
        logger.warning("[ModuleRequests] notification dispatch error: %s", exc)
    await record_platform_audit(
        actor,
        "PLATFORM_MODULE_REQUEST_DECIDED",
        "module_requests",
        request_id,
        target_institute_id=str(mr.get("institute_id") or "") or None,
        reason=reason,
        request=request,
        metadata={"status": status},
    )
    return {"success": True, "data": res.get("data")}


@router.post("/bulk-action")
async def bulk_action_modules(
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.modules.crud.update", "platform.modules.crud.delete")),
):
    from app.services.db_pool import exec_sql
    ids = [str(m) for m in (payload.get("module_ids") or payload.get("ids") or []) if m]
    action = str(payload.get("action") or "").strip().lower()
    if not ids or action not in ("enable", "disable", "delete", "assign_institutes"):
        raise HTTPException(status_code=400, detail="module_ids and valid action required")
    if action in ("enable", "disable"):
        enabled = action == "enable"
        await exec_sql("UPDATE public.modules SET is_active = %s, updated_at = NOW() WHERE id = ANY(%s::UUID[])", (enabled, ids), fetch=False)
    elif action == "delete":
        for mid in ids:
            await call_sp("fn_platform_modules_delete", "%s, %s::UUID", (mid, actor["id"]))
    elif action == "assign_institutes":
        institute_ids = [str(s) for s in (payload.get("institute_ids") or []) if s]
        mod_rows = await exec_sql("SELECT module_key FROM public.modules WHERE id = ANY(%s::UUID[])", (ids,)) or []
        keys = [r["module_key"] for r in mod_rows if r.get("module_key")]
        if institute_ids and keys:
            for sid in institute_ids:
                enforce_platform_institute_scope(actor, sid)
            cur_rows = await exec_sql(
                "SELECT id::text AS id, COALESCE(module_toggles, '{}'::jsonb) AS mt FROM public.institutes WHERE id = ANY(%s::UUID[]) AND deleted_at IS NULL",
                (institute_ids,),
            ) or []
            updates = []
            for cr in cur_rows:
                merged = dict(cr.get("mt") or {})
                for k in keys:
                    merged[k] = True
                updates.append({"institute_id": cr["id"], "module_toggles": merged})
            if updates:
                await call_sp("fn_platform_bulk_update_institute_modules", "%s::JSONB, %s::UUID", (json.dumps(updates), actor["id"]))
    await record_platform_audit(actor, f"MODULES_BULK_{action.upper()}", "modules", None, request=request, metadata={"module_ids": ids})
    return {"success": True, "processed": len(ids)}
