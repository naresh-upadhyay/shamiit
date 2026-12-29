"""
Platform Infrastructure Monitor & API Gateway Control Plane Endpoints
===================================================================
All database reads/writes execute PostgreSQL `fn_platform_*` stored procedures.
"""

from __future__ import annotations

from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from pydantic import BaseModel

from app.core.platform_security import record_platform_audit, require_platform_permission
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
from app.services.db_pool import call_sp, exec_sql

router = APIRouter(tags=["Platform Infra & API Gateway"])


class ApiConfigUpsertRequest(BaseModel):
    path_prefix: str
    api_name: str
    category: str = "Platform"
    version: str = "v1.0"
    is_active: bool = True


class DockerContainerConfigRequest(BaseModel):
    memory_mb: Optional[int] = None
    memory_reservation_mb: Optional[int] = None
    memory_swap_mb: Optional[int] = None
    cpus: Optional[float] = None
    cpu_shares: Optional[int] = None
    pids_limit: Optional[int] = None
    blkio_weight: Optional[int] = None
    restart_policy: Optional[str] = None
    restart_max_retry: Optional[int] = None
    oom_kill_disable: Optional[bool] = None
    notes: Optional[str] = None
    save_profile: bool = True


@router.get("/infra")
async def get_platform_infra_overview(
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


@router.get("/infra/containers/{container_name}/logs")
async def get_platform_container_logs(
    container_name: str,
    tail: int = Query(120, ge=10, le=500),
    _: dict = Depends(require_platform_permission("platform.infra.read", "platform.infra.crud.read", "platform.infra.tab.containers.view")),
):
    res = await fetch_docker_container_logs(container_name, tail=tail)
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Container logs unavailable")
    return {"success": True, "data": res}


@router.get("/infra/containers/{container_name}/config")
async def get_platform_container_config(
    container_name: str,
    _: dict = Depends(require_platform_permission("platform.infra.read", "platform.infra.crud.read", "platform.infra.tab.containers.view")),
):
    res = await inspect_docker_container_config(container_name)
    if not res.get("success"):
        raise HTTPException(status_code=404, detail=res.get("error") or "Container configuration unavailable")
    return {"success": True, "data": res}


@router.put("/infra/containers/{container_name}/config")
@router.patch("/infra/containers/{container_name}/config")
async def update_platform_container_config(
    container_name: str,
    body: DockerContainerConfigRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.update")),
):
    payload = body.model_dump(exclude_unset=True)
    save_profile = bool(payload.pop("save_profile", True))
    res = await update_docker_container_config(container_name, payload, actor=actor, save_profile=save_profile)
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


@router.delete("/infra/containers/{container_name}/config")
async def delete_platform_container_config(
    container_name: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.delete")),
):
    res = await delete_saved_container_config(container_name)
    await record_platform_audit(actor, "INFRA_CONTAINER_CONFIG_DELETED", "docker_containers", container_name, request=request)
    return {"success": True, "data": res, "message": f"Cleared saved resource profile for '{container_name}'."}


@router.post("/infra/containers/apply-saved")
async def reapply_platform_container_configs(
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


@router.post("/infra/containers/{container_name}/{action}")
async def control_platform_container(
    container_name: str,
    action: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.update")),
):
    res = await control_docker_container(container_name, action)
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Container control failed")
    await record_platform_audit(actor, f"INFRA_CONTAINER_{action.upper()}", "docker_containers", container_name, request=request)
    return {"success": True, "data": res, "message": res.get("message")}


@router.post("/infra/terminal/run")
async def run_platform_infra_terminal(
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


@router.post("/infra/alerts/{alert_id}/ack")
async def acknowledge_platform_infra_alert(
    alert_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.infra.crud.update")),
):
    res = await call_sp("fn_platform_acknowledge_infra_alert", "%s::UUID", (alert_id,))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail=(res or {}).get("error", "Alert not found"))
    await record_platform_audit(actor, "INFRA_ALERT_ACKNOWLEDGED", "infra_alerts", alert_id, request=request)
    return {"success": True, "data": res}


_PLATFORM_PREFIXES_SYNCED: bool = False


@router.get("/api-gateway")
async def get_platform_api_gateway_overview(
    request: Request,
    search: Optional[str] = Query(None),
    category: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(15, ge=1, le=200),
    sort_by: str = Query("requests"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("DESC"),
    _: dict = Depends(require_platform_permission("platform.apis.read", "platform.apis.crud.read")),
):
    global _PLATFORM_PREFIXES_SYNCED
    sd = "ASC" if (sort_dir or sort_order or "DESC").upper() == "ASC" else "DESC"

    if not _PLATFORM_PREFIXES_SYNCED:
        discovered = set()
        for route in request.app.routes:
            path = getattr(route, "path", None)
            if path and path.startswith("/api/platform"):
                parts = path.split("/")
                prefix = "/".join(parts[:4]) if len(parts) >= 4 else "/".join(parts[:3])
                if prefix:
                    discovered.add(prefix)
        from app.services.db_pool import exec_sql
        existing_rows = await exec_sql("SELECT path_prefix FROM public.api_gateway_configs;") or []
        existing = {str(r.get("path_prefix") or "") for r in existing_rows}
        missing = [p for p in sorted(discovered) if p not in existing]
        for pref in missing:
            label = pref.replace("/api/platform/", "Platform: ").replace("/api/platform", "Platform Core").replace("-", " ").title()
            await call_sp(
                "fn_platform_upsert_api_config",
                "%s, %s, %s, %s, %s::BOOLEAN",
                (pref, label, "Platform", "v1.0", True),
            )
        _PLATFORM_PREFIXES_SYNCED = True

    data = await call_sp(
        "fn_platform_get_api_gateway_overview",
        "%s, %s, %s, %s::INT, %s::INT, %s, %s",
        (search, category, status, page, page_size, sort_by or "requests", sd),
    ) or {}

    return {"success": True, "data": data}


@router.post("/api-gateway/configs")
async def upsert_platform_api_config(
    body: ApiConfigUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.apis.crud.update", "platform.apis.crud.create")),
):
    res = await call_sp(
        "fn_platform_upsert_api_config",
        "%s, %s, %s, %s, %s::BOOLEAN",
        (body.path_prefix, body.api_name, body.category, body.version, body.is_active),
    )
    await record_platform_audit(actor, "API_GATEWAY_UPSERTED", "api_gateway_configs", body.path_prefix, request=request)
    return {"success": True, "data": res}


@router.delete("/api-gateway/configs")
async def delete_platform_api_config(
    path_prefix: str = Query(...),
    request: Request = None,
    actor: dict = Depends(require_platform_permission("platform.apis.crud.delete")),
):
    await exec_sql("DELETE FROM public.api_gateway_configs WHERE path_prefix = %s", (path_prefix,), fetch=False)
    await record_platform_audit(actor, "API_GATEWAY_DELETED", "api_gateway_configs", path_prefix, request=request)
    return {"success": True}


class ApiGatewayBulkRequest(BaseModel):
    path_prefixes: List[str]
    action: str  # enable | disable | delete


@router.post("/api-gateway/configs/bulk-action")
async def bulk_action_api_gateway(
    body: ApiGatewayBulkRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.apis.crud.update", "platform.apis.crud.delete")),
):
    if not body.path_prefixes:
        raise HTTPException(status_code=400, detail="Select at least one API route")
    act = (body.action or "").strip().lower()
    if act not in ("enable", "disable", "delete"):
        raise HTTPException(status_code=400, detail="Unsupported action")
    if act == "delete":
        await exec_sql("DELETE FROM public.api_gateway_configs WHERE path_prefix = ANY(%s)", (body.path_prefixes,), fetch=False)
    else:
        await exec_sql("UPDATE public.api_gateway_configs SET is_active = %s WHERE path_prefix = ANY(%s)", (act == "enable", body.path_prefixes), fetch=False)
    await record_platform_audit(actor, f"API_GATEWAY_BULK_{act.upper()}", "api_gateway_configs", None, request=request, metadata={"prefixes": body.path_prefixes})
    return {"success": True, "processed": len(body.path_prefixes)}
