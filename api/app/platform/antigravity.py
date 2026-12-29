"""
Platform Antigravity CLI Auth & Test Endpoints (Multi-User Private + Global)
===========================================================================
Exposes `/api/platform/antigravity/*` for managing:
  - `private`: Each user's own personal Antigravity OAuth login (`users/<user_id>`)
  - `global`:  Shared server-wide Antigravity OAuth login (requires `platform.configuration.manage`)
"""

from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel

from app.core.platform_security import (
    get_platform_user,
    record_platform_audit,
    require_platform_permission,
)
from app.services import antigravity_cli_service as agy_svc
from app.services.platform_ai_tools import actor_has_any_permission

router = APIRouter(prefix="/antigravity", tags=["Platform Antigravity CLI"])


class AntigravityScopeRequest(BaseModel):
    scope: str = "private"


class AntigravityLoginCompleteRequest(BaseModel):
    session_id: str
    code: str


class AntigravityTestPromptRequest(BaseModel):
    prompt: str = ""
    effort: Optional[str] = None
    model: Optional[str] = None
    scope: str = "private"


class AntigravityConfigUpdateRequest(BaseModel):
    model: str
    effort: str = "low"
    scope: str = "private"


def _can_manage_global(actor: dict) -> bool:
    return actor_has_any_permission(actor, ("platform.configuration.manage",))


def _ensure_scope_write_allowed(actor: dict, scope: str) -> str:
    sc = agy_svc._normalize_scope(scope)
    if sc == "global" and not _can_manage_global(actor):
        raise HTTPException(
            status_code=403,
            detail="Only administrators with 'platform.configuration.manage' can modify Global Antigravity credentials. Use your Private scope instead.",
        )
    return sc


@router.get("/status")
async def get_antigravity_status(
    refresh: bool = False,
    include_usage: bool = True,
    scope: str = "private",
    actor: dict = Depends(require_platform_permission("platform.configuration.read", "platform.ai.use", "platform.ai.crud.read")),
):
    uid = str(actor.get("id") or "")
    sc = agy_svc._normalize_scope(scope)
    priv = await agy_svc.get_status(
        force_refresh=refresh and sc == "private",
        include_usage=include_usage and sc == "private",
        user_id=uid,
        scope="private",
    )
    glob = await agy_svc.get_status(
        force_refresh=refresh and sc == "global",
        include_usage=include_usage and sc == "global",
        user_id=None,
        scope="global",
    )
    eff = "private" if priv.get("logged_in") else ("global" if glob.get("logged_in") else "none")
    selected = priv if sc == "private" else glob
    return {
        "success": True,
        "data": {
            **selected,
            "scope": sc,
            "effective_scope": eff,
            "can_manage_global": _can_manage_global(actor),
            "private": priv,
            "global": glob,
        },
    }


@router.get("/models")
async def get_antigravity_models(
    scope: str = "private",
    actor: dict = Depends(require_platform_permission("platform.configuration.read", "platform.ai.use", "platform.ai.crud.read")),
):
    sc = agy_svc._normalize_scope(scope)
    uid = str(actor.get("id") or "") if sc == "private" else None
    data = await agy_svc.get_available_models(user_id=uid, scope=sc)
    return {"success": True, "data": {**data, "scope": sc}}


@router.put("/config")
@router.post("/config")
async def update_antigravity_config(
    body: AntigravityConfigUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update", "platform.configuration.manage")),
):
    sc = _ensure_scope_write_allowed(actor, body.scope)
    uid = str(actor.get("id") or "") if sc == "private" else None
    try:
        cfg = agy_svc.set_model_config(body.model, body.effort, user_id=uid, scope=sc)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    await record_platform_audit(
        actor,
        "ANTIGRAVITY_CONFIG_UPDATED",
        "antigravity_cli",
        None,
        request=request,
        metadata={"scope": sc, **cfg},
    )
    return {"success": True, "data": {**cfg, "scope": sc}}


@router.post("/install/start")
async def start_antigravity_install(
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update", "platform.configuration.manage")),
):
    data = await agy_svc.start_install()
    await record_platform_audit(
        actor,
        "ANTIGRAVITY_CLI_INSTALL_STARTED",
        "antigravity_cli",
        None,
        request=request,
        metadata={"state": data.get("state")},
    )
    return {"success": True, "data": data}


@router.get("/install/status")
async def get_antigravity_install_status(
    _: dict = Depends(require_platform_permission("platform.configuration.read", "platform.ai.use", "platform.ai.crud.read")),
):
    data = await agy_svc.get_install_status()
    return {"success": True, "data": data}


@router.post("/login/start")
async def start_antigravity_login(
    request: Request,
    body: Optional[AntigravityScopeRequest] = None,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update", "platform.ai.crud.create")),
):
    sc = _ensure_scope_write_allowed(actor, body.scope if body else "private")
    uid = str(actor.get("id") or "") if sc == "private" else None
    try:
        data = await agy_svc.start_login(user_id=uid, scope=sc)
    except agy_svc.AntigravityAuthError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Failed to start Antigravity login: {e}")

    await record_platform_audit(
        actor,
        "ANTIGRAVITY_LOGIN_STARTED",
        "antigravity_cli",
        data.get("session_id"),
        request=request,
        metadata={"scope": sc},
    )
    return {"success": True, "data": data}


@router.post("/login/complete")
async def complete_antigravity_login(
    body: AntigravityLoginCompleteRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update", "platform.ai.crud.create")),
):
    sess = agy_svc._LOGIN_SESSIONS.get(body.session_id)
    if sess and sess.get("scope") == "global" and not _can_manage_global(actor):
        raise HTTPException(status_code=403, detail="Only administrators can complete Global Antigravity login.")
    uid = str(actor.get("id") or "")
    try:
        data = await agy_svc.submit_login_code(body.session_id, body.code, caller_user_id=uid)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Failed to complete Antigravity login: {e}")

    await record_platform_audit(
        actor,
        "ANTIGRAVITY_LOGIN_COMPLETED",
        "antigravity_cli",
        body.session_id,
        request=request,
        metadata={
            "scope": data.get("scope"),
            "logged_in": data.get("success"),
            "email": (data.get("status") or {}).get("email"),
        },
    )
    return {"success": True, "data": data}


@router.post("/logout")
async def logout_antigravity(
    request: Request,
    body: Optional[AntigravityScopeRequest] = None,
    actor: dict = Depends(require_platform_permission("platform.configuration.crud.update", "platform.ai.crud.update")),
):
    sc = _ensure_scope_write_allowed(actor, body.scope if body else "private")
    uid = str(actor.get("id") or "") if sc == "private" else None
    data = await agy_svc.logout(user_id=uid, scope=sc)
    await record_platform_audit(
        actor,
        "ANTIGRAVITY_LOGOUT",
        "antigravity_cli",
        None,
        request=request,
        metadata={"scope": sc},
    )
    return {"success": True, "data": data}


@router.post("/test")
async def test_antigravity_prompt(
    body: AntigravityTestPromptRequest,
    actor: dict = Depends(require_platform_permission("platform.ai.crud.create", "platform.ai.use", "platform.configuration.read")),
):
    prompt = (body.prompt or "").strip()
    if not prompt:
        raise HTTPException(status_code=400, detail="Prompt cannot be empty")
    sc = agy_svc._normalize_scope(body.scope)
    uid = str(actor.get("id") or "") if sc == "private" else None
    try:
        res = await agy_svc.run_prompt(
            prompt=prompt,
            model=body.model,
            effort=body.effort,
            user_id=uid,
            scope=sc,
        )
        st = await agy_svc.get_status(force_refresh=False, include_usage=False, user_id=uid, scope=sc)
        return {
            "success": True,
            "data": {
                **res,
                "email": st.get("email"),
                "scope": sc,
            },
        }
    except agy_svc.AntigravityAuthError as e:
        raise HTTPException(status_code=401, detail=str(e))
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Antigravity test failed: {e}")
