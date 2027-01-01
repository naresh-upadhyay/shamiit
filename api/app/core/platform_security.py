"""
Platform Identity, RBAC, Support Session & Tenant Isolation Dependencies
========================================================================
Provides strict server-side authorization separation between:
  1. Platform Owner / Internal SaaS Staff (`get_platform_user`, `require_platform_permission`)
  2. Institute ERP Members (`get_current_institute`, `require_institute_membership`, `require_institute_permission`)
  3. Controlled Support Sessions (`get_authorized_support_session`, `get_validated_tenant_context`)

All database queries execute via PostgreSQL stored procedures (`call_sp` / `call_sp_tx`).
"""

from __future__ import annotations

import json
import logging
import os
import time as _time
import uuid
from typing import Any, Callable, Dict, Iterable, List, Optional

from fastapi import Depends, HTTPException, Request
from jose import JWTError, jwt

from app.config import settings
from app.services.db_pool import call_sp, call_sp_tx

logger = logging.getLogger(__name__)
_PLAT_ID_CACHE: Dict[str, tuple] = {}


async def invalidate_platform_identity_cache(user_id: Optional[str] = None) -> None:
    if user_id:
        for k in [k for k in list(_PLAT_ID_CACHE) if k.startswith(f"{user_id}|")]:
            _PLAT_ID_CACHE.pop(k, None)
        try:
            from app.cache.redis_client import invalidate_prefix
            await invalidate_prefix(f"plat_auth:{user_id}:")
        except Exception:
            pass
    else:
        _PLAT_ID_CACHE.clear()
        try:
            from app.cache.redis_client import invalidate_prefix
            await invalidate_prefix("plat_auth:")
        except Exception:
            pass


def _is_valid_uuid(val: Optional[str]) -> bool:
    if not val:
        return False
    try:
        uuid.UUID(str(val).strip())
        return True
    except Exception:
        return False


def _extract_bearer_token(request: Request) -> str:
    auth_header = request.headers.get("Authorization") or ""
    if auth_header.startswith("Bearer "):
        token = auth_header[7:].strip()
        if token:
            return token
    path = (getattr(request.url, "path", "") or "").lower()
    is_media_or_ws = (
        request.scope.get("type") == "websocket"
        or "/ws/" in path
        or path.endswith(("/ws", "/download", "/stream", "/preview", "/editor"))
        or any(seg in path for seg in ("/assets/", "/ai-media/", "/attachments/", "/recording"))
    )
    if is_media_or_ws:
        token_q = (request.query_params.get("token") or "").strip()
        if token_q:
            return token_q
    raise HTTPException(status_code=401, detail="Not authenticated")


def decode_jwt_payload(token: str) -> Dict[str, Any]:
    from app.services.central_identity_service import decode_central_token
    payload = decode_central_token(token)
    if not payload.get("sub"):
        raise HTTPException(status_code=401, detail="Invalid token: missing subject")
    return payload


async def get_platform_user(request: Request) -> Dict[str, Any]:
    """
    Resolve and verify an active Platform / Company Owner User from JWT + PostgreSQL identity store.
    Supports both native platform_user_sessions tokens AND master_sessions JWTs seamlessly.
    """
    cached = getattr(request.state, "_platform_user", None)
    if cached is not None:
        return cached

    token = _extract_bearer_token(request)
    payload = decode_jwt_payload(token)
    raw_sub = str(payload["sub"])
    token_jti = payload.get("jti") or payload.get("sid")
    sid = payload.get("sid")

    if not _is_valid_uuid(raw_sub):
        raise HTTPException(status_code=401, detail="Invalid user identifier")

    if payload.get("mfa_pending") is True:
        raise HTTPException(status_code=403, detail="MFA verification required before accessing platform APIs")

    raw_hdr_org = (request.headers.get("X-Institute-Id") or request.headers.get("X-Org-ID") or "").strip()
    req_host = (request.headers.get("host") or "").split(":")[0].lower().strip()
    resolved_platform_uid_hint = str(payload.get("auth_user_id") or raw_sub)
    id_cache_key = f"{resolved_platform_uid_hint}|{sid or token_jti or 'none'}|{raw_hdr_org}|{req_host}"
    has_overrides = bool(getattr(getattr(request, "app", None), "dependency_overrides", None))
    if os.environ.get("TESTING") != "1" and not has_overrides:
        local_hit = _PLAT_ID_CACHE.get(id_cache_key)
        if local_hit and (_time.monotonic() - local_hit[0]) < 8.0:
            ident_copy = dict(local_hit[1])
            ident_copy["correlation_id"] = request.headers.get("X-Correlation-Id") or str(uuid.uuid4())
            request.state._platform_user = ident_copy
            return ident_copy
        try:
            from app.cache.redis_client import get_json_key
            rc_key = f"plat_auth:{resolved_platform_uid_hint}:{sid or token_jti or 'none'}:{raw_hdr_org or 'def'}:{req_host or 'loc'}"
            rc_hit = await get_json_key(rc_key)
            if isinstance(rc_hit, dict) and rc_hit.get("is_platform_user"):
                if len(_PLAT_ID_CACHE) >= 512:
                    _PLAT_ID_CACHE.clear()
                _PLAT_ID_CACHE[id_cache_key] = (_time.monotonic(), rc_hit)
                ident_copy = dict(rc_hit)
                ident_copy["correlation_id"] = request.headers.get("X-Correlation-Id") or str(uuid.uuid4())
                request.state._platform_user = ident_copy
                return ident_copy
        except Exception:
            pass

    from datetime import datetime, timezone

    resolved_platform_uid = payload.get("auth_user_id") or raw_sub
    master_session_valid = False

    # If signed in via SHAMIIT Master Company Portal (/api/auth/login), verify master_sessions & resolve platform_users UUID via SP
    if sid and _is_valid_uuid(str(sid)):
        ms = await call_sp(
            "fn_platform_verify_master_session",
            "%s::UUID, %s::UUID",
            (str(sid), raw_sub),
        )
        if not isinstance(ms, dict) or not ms.get("found") or ms.get("is_revoked") or ms.get("expired"):
            raise HTTPException(status_code=401, detail="Session expired or revoked")
        if ms.get("platform_uid"):
            resolved_platform_uid = str(ms["platform_uid"])
        master_session_valid = True

    if not master_session_valid:
        sess_check = await call_sp(
            "fn_platform_verify_session_active",
            "%s::UUID, %s",
            (resolved_platform_uid, str(token_jti) if token_jti else None),
        )
        if not isinstance(sess_check, dict) or not sess_check.get("active"):
            reason = (sess_check or {}).get("reason", "Platform session is inactive or revoked")
            raise HTTPException(status_code=401, detail=reason)

    identity = await call_sp("fn_platform_resolve_identity", "%s::UUID", (resolved_platform_uid,))
    if not isinstance(identity, dict) or not identity.get("is_platform_user"):
        raise HTTPException(status_code=403, detail="Platform administration privileges required")

    if str(identity.get("status") or "").lower() != "active":
        raise HTTPException(status_code=403, detail="Platform user account is disabled or suspended")

    # Resolve and strictly validate active tenant/organization context (dynamic HQ only for HQ owners)
    from app.services.db_pool import get_dynamic_hq_institute_id
    raw_hdr_org = (request.headers.get("X-Institute-Id") or request.headers.get("X-Org-ID") or "").strip()
    req_org: Optional[str] = None
    if raw_hdr_org:
        try:
            req_org = str(uuid.UUID(raw_hdr_org))
        except Exception:
            raise HTTPException(status_code=400, detail="Invalid organization identifier header")

    token_org = None
    raw_token_org = str(payload.get("institute_id") or payload.get("org_id") or "").strip()
    if raw_token_org:
        try:
            token_org = str(uuid.UUID(raw_token_org))
        except Exception:
            token_org = None

    scoped_ids = [str(x).strip() for x in (identity.get("scoped_institute_ids") or []) if x]
    can_switch_org = bool(
        identity.get("is_platform_owner")
        or identity.get("is_company_owner")
        or identity.get("all_institutes_scope")
        or ("platform.feature.switch_institution" in (identity.get("permissions") or []))
    )

    if req_org:
        if not can_switch_org and req_org != token_org and req_org not in scoped_ids:
            raise HTTPException(status_code=403, detail="Access denied to requested organization context")
        active_org = req_org
    elif token_org:
        active_org = token_org
    elif can_switch_org:
        active_org = await get_dynamic_hq_institute_id()
    elif scoped_ids:
        active_org = scoped_ids[0]
    else:
        raise HTTPException(status_code=403, detail="No organization context bound to this account")

    identity["institute_id"] = active_org
    identity["org_id"] = active_org

    # Enforce strict HQ-only access on Master Company Portal (immediately blocks any
    # already-issued Partner/Institute session trying to access shamiit.com/platform/*).
    from app.services.domain_service import assert_master_hq_portal_access
    await assert_master_hq_portal_access(
        request,
        email=str(identity.get("email") or payload.get("email") or "").strip().lower(),
        platform_identity=identity,
    )

    identity["master_user_id"] = raw_sub if payload.get("sid") else None
    identity["token_jti"] = token_jti
    identity["correlation_id"] = request.headers.get("X-Correlation-Id") or str(uuid.uuid4())
    if os.environ.get("TESTING") != "1" and not has_overrides:
        if len(_PLAT_ID_CACHE) >= 512:
            _PLAT_ID_CACHE.clear()
        _PLAT_ID_CACHE[id_cache_key] = (_time.monotonic(), dict(identity))
        try:
            from app.cache.redis_client import set_json_key
            rc_key = f"plat_auth:{resolved_platform_uid_hint}:{sid or token_jti or 'none'}:{raw_hdr_org or 'def'}:{req_host or 'loc'}"
            await set_json_key(rc_key, identity, ttl=20)
        except Exception:
            pass
    request.state._platform_user = identity
    return identity


_LEGACY_MANAGE_GROUPS: Dict[str, str] = {
    "users": "platform.users.manage",
    "roles": "platform.roles.manage",
    "institutes": "platform.institutes.update",
    "domains": "platform.domains.manage",
    "modules": "platform.modules.manage",
    "subscriptions": "platform.subscriptions.manage",
    "billing": "platform.billing.manage",
    "support": "platform.support.approve",
    "tickets": "platform.tickets.manage",
    "compliance": "platform.compliance.manage",
    "data": "platform.data.manage",
    "vault": "platform.vault.manage",
    "lookups": "platform.lookups.manage",
    "configuration": "platform.configuration.manage",
    "notifications": "platform.notifications.manage",
    "security": "platform.security.manage",
    "work": "platform.work.manage",
    "calendar": "platform.calendar.manage",
    "infra": "platform.configuration.manage",
    "apis": "platform.configuration.manage",
    "website": "platform.configuration.manage",
    "analytics": "platform.analytics.read",
}

_MODULE_TAB_READ_PREFIXES: Dict[str, tuple] = {
    "roles": ("platform.roles.tab.",),
    "work": ("platform.work.tab.",),
    "modules": ("platform.modules.tab.",),
    "subscriptions": ("platform.subscriptions.tab.",),
    "compliance": ("platform.compliance.tab.",),
    "data": ("platform.data.tab.",),
    "data_storage": ("platform.data.tab.",),
    "identity": ("platform.identity.tab.",),
    "payment_bridge": ("platform.payment_bridge.tab.",),
    "sms_gateway": ("platform.sms_gateway.tab.",),
    "infra": ("platform.infra.tab.",),
    "configuration": ("platform.configuration.tab.",),
    "website": ("platform.website.tab.",),
    "analytics": ("platform.analytics.tab.",),
    "leaderboard": ("platform.leaderboard.tab.",),
    "offices": ("platform.offices.tab.",),
    "partners_onboarding": ("platform.partners_hub.tab.",),
    "partners_hub": ("platform.partners_hub.tab.",),
}


def _match_platform_key(key: str, perms: set, denied: set) -> bool:
    if not key or key in denied:
        return False
    if "*" in perms or key in perms:
        return True

    # If a granular CRUD or feature key is checked, check if its module's legacy .manage key is granted
    # (while respecting explicit deny on the granular key already checked above).
    parts = key.split(".")
    if len(parts) >= 3 and parts[0] == "platform":
        mod = parts[1]
        if len(parts) == 3 and parts[2] == "read":
            # Read-level access is also satisfied by explicit crud.read or any visible tab of that module
            if f"platform.{mod}.crud.read" in perms and f"platform.{mod}.crud.read" not in denied:
                return True
            if mod == "data" and "platform.data.crud.read" in perms and "platform.data.crud.read" not in denied:
                return True
            prefixes = _MODULE_TAB_READ_PREFIXES.get(mod, (f"platform.{mod}.tab.",))
            if any(any(p.startswith(pref) for pref in prefixes) and p not in denied for p in perms):
                return True
            return False
        if len(parts) == 4 and parts[2] == "crud":
            action = parts[3]
            if action == "read":
                if f"platform.{mod}.read" in perms and f"platform.{mod}.read" not in denied:
                    return True
                prefixes = _MODULE_TAB_READ_PREFIXES.get(mod, (f"platform.{mod}.tab.",))
                if any(any(p.startswith(pref) for pref in prefixes) and p not in denied for p in perms):
                    return True
            else:
                legacy_mgr = _LEGACY_MANAGE_GROUPS.get(mod)
                if legacy_mgr and legacy_mgr in perms and legacy_mgr not in denied:
                    return True
                if action in ("create", "update", "delete") and f"platform.{mod}.{action}" in perms and f"platform.{mod}.{action}" not in denied:
                    return True
                if f"platform.{mod}.manage" in perms and f"platform.{mod}.manage" not in denied:
                    return True
        elif parts[2] == "feature":
            legacy_mgr = _LEGACY_MANAGE_GROUPS.get(mod)
            if legacy_mgr and legacy_mgr in perms and legacy_mgr not in denied:
                return True
            if f"platform.{mod}.manage" in perms and f"platform.{mod}.manage" not in denied:
                return True
        elif parts[2] == "tab" and len(parts) >= 4:
            # Explicit tab view check: do NOT widen to .read, only allow explicit legacy .manage when tab isn't denied.
            legacy_mgr = _LEGACY_MANAGE_GROUPS.get(mod)
            if legacy_mgr and legacy_mgr in perms and legacy_mgr not in denied:
                return True
            if f"platform.{mod}.manage" in perms and f"platform.{mod}.manage" not in denied:
                return True
        elif parts[2] == "manage":
            # Coarse .manage endpoints only match legacy .manage unless caller passed explicit crud keys too.
            return False
    return False


def has_platform_permission(platform_user: Dict[str, Any], *keys: str) -> bool:
    if not isinstance(platform_user, dict):
        return False
    if platform_user.get("is_platform_owner") is True:
        return True
    perms = set(platform_user.get("permissions") or [])
    denied = set(platform_user.get("denied_permissions") or [])
    # Explicit deny on any granular platform.* key passed by the endpoint takes priority over legacy aliases
    if keys and all(k in denied for k in keys if k.startswith("platform.")):
        granular_only = [k for k in keys if k.startswith("platform.") and not k.endswith(".manage")]
        if granular_only and all(k in denied for k in granular_only):
            return False
    return any(_match_platform_key(k, perms, denied) for k in keys)


def require_platform_permission(*keys: str) -> Callable:
    async def _checker(
        request: Request,
        platform_user: Dict[str, Any] = Depends(get_platform_user),
    ) -> Dict[str, Any]:
        if keys and not has_platform_permission(platform_user, *keys):
            await record_platform_audit(
                actor=platform_user,
                action="PERMISSION_DENIED",
                resource="platform_api",
                resource_id=request.url.path,
                status="denied",
                request=request,
                metadata={"required_permissions": list(keys)},
            )
            raise HTTPException(
                status_code=403,
                detail=f"Missing required platform permission: {', '.join(keys)}",
            )
        return platform_user

    return _checker


def enforce_platform_institute_scope(platform_user: Dict[str, Any], institute_id: str) -> None:
    """Ensure a scoped platform staff member can only access authorized institutes."""
    if not _is_valid_uuid(institute_id):
        raise HTTPException(status_code=400, detail="Invalid institute_id UUID")
    if platform_user.get("is_platform_owner") is True or platform_user.get("all_institutes_scope") is True:
        return
    scoped = {str(s).lower() for s in (platform_user.get("scoped_institute_ids") or [])}
    if str(institute_id).lower() not in scoped:
        raise HTTPException(status_code=403, detail="Access denied: Institute outside your assigned platform scope")


async def get_authorized_support_session(
    request: Request,
    platform_user: Dict[str, Any] = Depends(get_platform_user),
) -> Dict[str, Any]:
    """
    Validate an active, unrevoked, unexpired support session from `X-Support-Session-Id`.
    Never impersonates institute user credentials; maintains platform actor identity.
    """
    sess_id = (request.headers.get("X-Support-Session-Id") or request.headers.get("x-support-session-id") or "").strip()
    if not _is_valid_uuid(sess_id):
        raise HTTPException(status_code=400, detail="Valid X-Support-Session-Id header is required")

    res = await call_sp(
        "fn_platform_validate_support_session",
        "%s::UUID, %s::UUID",
        (sess_id, platform_user["id"]),
    )
    if not isinstance(res, dict) or not res.get("valid"):
        raise HTTPException(status_code=403, detail=(res or {}).get("error", "Invalid or expired support session"))
    return res


async def get_current_institute(request: Request) -> str:
    """Resolve current validated institute_id from authenticated user or active support session."""
    from app.middleware.auth import get_current_user, resolve_institute_id

    user = await get_current_user(request)
    header_institute = (request.headers.get("X-Institute-Id") or request.headers.get("x-institute-id") or "").strip() or None
    return resolve_institute_id(user, explicit_institute_id=header_institute)


async def require_institute_membership(
    request: Request,
    institute_id: Optional[str] = None,
) -> Dict[str, Any]:
    """Verify the caller belongs to the target institute (or holds an active support session for it)."""
    from app.middleware.auth import get_current_user

    user = await get_current_user(request)
    target = institute_id or (request.headers.get("X-Institute-Id") or "").strip() or user.get("effective_institute_id") or user.get("institute_id")
    if not _is_valid_uuid(target):
        raise HTTPException(status_code=403, detail="Valid institute membership is required")

    # If support session header is present, validate it strictly
    support_sess_id = (request.headers.get("X-Support-Session-Id") or "").strip()
    if support_sess_id:
        p_user = await get_platform_user(request)
        sess = await get_authorized_support_session(request, p_user)
        if str(sess["institute_id"]).lower() != str(target).lower():
            raise HTTPException(status_code=403, detail="Support session is not authorized for this institute")
        return {
            "actor_type": "support_session",
            "actor_id": p_user["id"],
            "institute_id": str(sess["institute_id"]),
            "support_session_id": str(sess["session_id"]),
            "support_permissions": sess.get("support_permissions") or [],
            "mapped_institute_keys": sess.get("mapped_institute_keys") or [],
            "user": user,
        }

    home_institute = str(user.get("home_institute_id") or user.get("institute_id") or "")
    if home_institute.lower() != str(target).lower():
        raise HTTPException(status_code=403, detail="Access denied: You are not a member of this institute")

    return {
        "actor_type": "institute_user",
        "actor_id": user.get("id"),
        "institute_id": home_institute,
        "support_session_id": None,
        "user": user,
    }


def require_institute_permission(*keys: str) -> Callable:
    from app.services.rbac_service import has_permission

    async def _checker(ctx: Dict[str, Any] = Depends(require_institute_membership)) -> Dict[str, Any]:
        if ctx["actor_type"] == "support_session":
            mapped = set(ctx.get("mapped_institute_keys") or [])
            sup_perms = set(ctx.get("support_permissions") or [])
            if keys and not any(k in mapped or k in sup_perms for k in keys):
                raise HTTPException(
                    status_code=403,
                    detail="Support session does not include permission for this operation",
                )
            return ctx

        user = ctx["user"]
        if keys and not has_permission(user, *keys):
            raise HTTPException(status_code=403, detail="Insufficient institute permissions")
        return ctx

    return _checker


async def get_validated_tenant_context(request: Request) -> Dict[str, Any]:
    """Canonical validated tenant context dependency for routes."""
    return await require_institute_membership(request)


async def record_platform_audit(
    actor: Optional[Dict[str, Any]],
    action: str,
    resource: str,
    resource_id: Optional[str] = None,
    target_institute_id: Optional[str] = None,
    target_user_id: Optional[str] = None,
    support_session_id: Optional[str] = None,
    reason: Optional[str] = None,
    status: str = "success",
    request: Optional[Request] = None,
    metadata: Optional[Dict[str, Any]] = None,
) -> None:
    try:
        actor_id = actor.get("id") if isinstance(actor, dict) else None
        actor_email = actor.get("email") if isinstance(actor, dict) else None
        actor_name = actor.get("full_name") if isinstance(actor, dict) else None
        actor_type = "platform_user" if actor else "system"
        corr_id = (
            actor.get("correlation_id")
            if isinstance(actor, dict) and actor.get("correlation_id")
            else (request.headers.get("X-Correlation-Id") if request else str(uuid.uuid4()))
        )
        ip = None
        ua = None
        if request:
            ip = request.headers.get("x-forwarded-for") or (request.client.host if request.client else None)
            if ip and "," in ip:
                ip = ip.split(",")[0].strip()
            ua = request.headers.get("user-agent")

        await call_sp(
            "fn_platform_record_audit",
            "%s::UUID, %s, %s, %s, %s::UUID, %s::UUID, %s, %s, %s, %s::UUID, %s, %s, %s, %s, %s, %s::JSONB",
            (
                actor_id if _is_valid_uuid(actor_id) else None,
                actor_type,
                actor_email,
                actor_name,
                target_institute_id if _is_valid_uuid(target_institute_id) else None,
                target_user_id if _is_valid_uuid(target_user_id) else None,
                action,
                resource,
                str(resource_id) if resource_id is not None else None,
                support_session_id if _is_valid_uuid(support_session_id) else None,
                reason,
                corr_id,
                ip,
                ua,
                status,
                json.dumps(metadata or {}, default=str),
            ),
        )
    except Exception as exc:
        logger.warning(f"[PlatformAudit] Failed to record audit event {action}: {exc}")
