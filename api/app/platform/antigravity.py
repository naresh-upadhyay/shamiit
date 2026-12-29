"""
Platform Antigravity CLI Auth & Test Endpoints
==============================================
Exposes `/api/platform/antigravity/*` for managing VPS/server `agy` CLI
OAuth login, logout, account switching, status/quota verification, and prompt testing.
"""

from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel

from app.core.platform_security import (
    record_platform_audit,
    require_platform_permission,
)
from app.services import antigravity_cli_service as agy_svc

router = APIRouter(prefix="/antigravity", tags=["Platform Antigravity CLI"])


class AntigravityLoginCompleteRequest(BaseModel):
    session_id: str
    code: str


class AntigravityTestPromptRequest(BaseModel):
    prompt: str = "Reply with exactly: ANTIGRAVITY_OK"
    effort: Optional[str] = None
    model: Optional[str] = None


class AntigravityConfigUpdateRequest(BaseModel):
    model: str
    effort: str = "low"


@router.get("/status")
async def get_antigravity_status(
    refresh: bool = False,
    include_usage: bool = True,
    _: dict = Depends(require_platform_permission("platform.security.read")),
):
    data = await agy_svc.get_status(force_refresh=refresh, include_usage=include_usage)
    return {"success": True, "data": data}


@router.get("/models")
async def get_antigravity_models(
    _: dict = Depends(require_platform_permission("platform.security.read")),
):
    data = await agy_svc.get_available_models()
    return {"success": True, "data": data}


@router.put("/config")
@router.post("/config")
async def update_antigravity_config(
    body: AntigravityConfigUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    try:
        cfg = agy_svc.set_model_config(body.model, body.effort)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))
    await record_platform_audit(
        actor,
        "ANTIGRAVITY_CONFIG_UPDATED",
        "antigravity_cli",
        None,
        request=request,
        metadata=cfg,
    )
    return {"success": True, "data": cfg}


@router.post("/install/start")
async def start_antigravity_install(
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    _: dict = Depends(require_platform_permission("platform.security.read")),
):
    data = await agy_svc.get_install_status()
    return {"success": True, "data": data}


@router.post("/login/start")
async def start_antigravity_login(
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    try:
        data = await agy_svc.start_login()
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
    )
    return {"success": True, "data": data}


@router.post("/login/complete")
async def complete_antigravity_login(
    body: AntigravityLoginCompleteRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    try:
        data = await agy_svc.submit_login_code(body.session_id, body.code)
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
        metadata={"logged_in": data.get("success"), "email": (data.get("status") or {}).get("email")},
    )
    return {"success": True, "data": data}


@router.post("/logout")
async def logout_antigravity(
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    data = await agy_svc.logout()
    await record_platform_audit(
        actor,
        "ANTIGRAVITY_LOGOUT",
        "antigravity_cli",
        None,
        request=request,
    )
    return {"success": True, "data": data}


@router.post("/test")
async def test_antigravity_prompt(
    body: AntigravityTestPromptRequest,
    _: dict = Depends(require_platform_permission("platform.security.read")),
):
    prompt = (body.prompt or "").strip()
    if not prompt:
        raise HTTPException(status_code=400, detail="Prompt cannot be empty")
    try:
        res = await agy_svc.run_prompt(prompt=prompt, model=body.model, effort=body.effort)
        st = await agy_svc.get_status(force_refresh=False, include_usage=False)
        return {
            "success": True,
            "data": {
                **res,
                "email": st.get("email"),
            },
        }
    except agy_svc.AntigravityAuthError as e:
        raise HTTPException(status_code=401, detail=str(e))
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Antigravity test failed: {e}")
