_SUPABASE_SESSION_DISABLED_UNTIL = 0.0
from fastapi import HTTPException, Depends, Request
from starlette.requests import HTTPConnection
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from jose import jwt, JWTError
import os
from app.config import settings
import time
from typing import Optional, Dict, Any, Callable, Tuple
from functools import wraps

security = HTTPBearer()

import contextvars

from app.middleware.jwt_cache import get_cached_payload, set_cached_payload

# ContextVar for current user context (thread/async-safe context for tools)
_current_user_context = contextvars.ContextVar("current_user_context", default={})
_request_host_context = contextvars.ContextVar("request_host_context", default="")


def set_current_user_context(user: dict):
    """Set the current user context for tool access."""
    _current_user_context.set(user)


def get_current_user_context() -> dict:
    """Get the current user context dictionary (used by AI tools RBAC)."""
    return _current_user_context.get()


def get_current_user_id() -> str:
    """Get the current user ID from context (used by AI tools)."""
    return _current_user_context.get().get("id", "")


def set_request_host(host: str):
    """Set the current request host context."""
    return _request_host_context.set(host)


def get_request_host() -> str:
    """Get the current request host from context."""
    return _request_host_context.get()


def reset_request_host(token):
    """Reset the request host context using token."""
    _request_host_context.reset(token)


def get_public_base_url(request=None, custom_domain: str = "") -> str:
    """Resolve the active public portal origin dynamically without hardcoding a domain."""
    import os
    dom = (custom_domain or "").strip()
    if dom:
        if "://" in dom:
            dom = dom.rstrip("/")
            if dom.startswith(("http://", "https://")):
                return dom
            dom = dom.split("://", 1)[1]
        dom = dom.split("/", 1)[0].strip()
        if dom:
            scheme = "http" if dom.startswith(("localhost", "127.0.0.1", "10.0.2.2")) else "https"
            return f"{scheme}://{dom}"

    if request is not None and hasattr(request, "headers"):
        origin = (request.headers.get("origin") or "").strip().rstrip("/")
        if origin.startswith(("http://", "https://")):
            return origin
        fwd_host = (request.headers.get("x-forwarded-host") or "").split(",")[0].strip()
        req_url = getattr(request, "url", None)
        host = fwd_host or (request.headers.get("host") or getattr(req_url, "netloc", "") or "").strip()
        if host:
            proto = (request.headers.get("x-forwarded-proto") or getattr(req_url, "scheme", "https") or "https").split(",")[0].strip()
            return f"{proto}://{host}".rstrip("/")

    req_host = (get_request_host() or "").strip().rstrip("/")
    if req_host.startswith(("http://", "https://")):
        return req_host

    for env_key in ("SITE_URL", "PUBLIC_URL", "APP_BASE_URL"):
        val = (os.environ.get(env_key) or "").strip().rstrip("/")
        if val.startswith(("http://", "https://")):
            return val
    return ""


def get_central_login_base_url() -> str:
    """Return the single canonical central login/auth origin (defaults to https://shamiit.com)."""
    import os
    for env_key in ("CENTRAL_LOGIN_URL", "MASTER_CONTROL_PLANE_URL", "SITE_URL"):
        val = (os.environ.get(env_key) or "").strip().rstrip("/")
        if val.startswith(("http://", "https://")):
            return val
    return "https://shamiit.com"


def get_central_login_url(path: str = "/login") -> str:
    """Build a URL under the single common central login/auth domain."""
    normalized = path if path.startswith("/") else f"/{path}"
    return f"{get_central_login_base_url()}{normalized}"


def get_public_supabase_url(supabase_url: str) -> str:
    """Dynamically resolve the public Supabase storage base URL or rewrite a full URL."""
    if not supabase_url:
        return supabase_url
        
    # 1. Try request host context (live browser request host)
    host = get_request_host()
    if not host:
        # Try ENVIRONMENT PUBLIC_URL
        import os
        host = os.environ.get("PUBLIC_URL")
        
    if host:
        host = host.rstrip("/")
        internal_prefixes = [
            "http://master-kong:8000", "https://master-kong:8000", "http://master-kong:8443",
            "http://kong:8000", "https://kong:8000", "http://kong:8443",
            "http://supabase-kong:8000", "https://supabase-kong:8000",
            "http://127.0.0.1:8000", "http://localhost:8000",
        ]
        for prefix in internal_prefixes:
            if supabase_url.lower().startswith(prefix):
                return host + supabase_url[len(prefix):]
        if supabase_url.lower().rstrip("/") in internal_prefixes:
            return host
        return supabase_url

    url = supabase_url.rstrip("/")
    for prefix in [
        "http://master-kong:8000", "https://master-kong:8000", "http://master-kong:8443",
        "http://kong:8000", "https://kong:8000", "http://kong:8443",
        "http://supabase-kong:8000", "https://supabase-kong:8000",
        "http://127.0.0.1:8000", "http://localhost:8000",
    ]:
        if url.lower().startswith(prefix):
            return url[len(prefix):] or ""
    return url

import uuid as _uuid


def _is_valid_uuid(val: Optional[str]) -> bool:
    if not val:
        return False
    try:
        _uuid.UUID(str(val).strip())
        return True
    except Exception:
        return False


def is_cross_institution_caller(user: Any) -> bool:
    """
    In SHAMIIT Master Control Plane, Company Owners / Platform Owners / users with no tenant lock
    can inspect across partner institutes via X-Institute-Id while defaulting to SHAMIIT Corporate HQ.
    """
    if not isinstance(user, dict):
        return False
    if user.get("support_session_id"):
        return False
    if user.get("is_company_owner") or user.get("is_platform_owner") or user.get("is_system_root"):
        return True
    from app.services.db_pool import get_dynamic_hq_institute_id_sync
    home_institute = user.get("home_institute_id") or user.get("institute_id")
    hq_id = get_dynamic_hq_institute_id_sync()
    if home_institute is not None and str(home_institute).strip() not in ("", hq_id):
        return False
    from app.services.rbac_service import has_permission

    return has_permission(user, "platform.feature.switch_institution")


def _apply_institute_header_to_user(request: Request, user: dict) -> dict:
    """Attach home/selected/effective institute_id onto user dict while blocking cross-tenant IDOR."""
    home_institute = user.get("institute_id")
    user["home_institute_id"] = home_institute
    header_institute = (
        request.headers.get("x-org-id")
        or request.headers.get("X-Org-ID")
        or request.headers.get("x-institute-id")
        or request.headers.get("X-Institute-Id")
        or ""
    ).strip()
    can_switch_tenant = is_cross_institution_caller(user)
    if header_institute:
        if not _is_valid_uuid(header_institute):
            raise HTTPException(status_code=400, detail="Invalid X-Institute-Id / X-Org-ID header format")
        if can_switch_tenant:
            user["selected_institute_id"] = header_institute
            user["effective_institute_id"] = header_institute
        elif not home_institute or header_institute.lower() != str(home_institute).lower():
            raise HTTPException(
                status_code=403,
                detail="Access denied: You cannot tag or access another organization's data",
            )
        else:
            user["effective_institute_id"] = str(home_institute)
    else:
        user["effective_institute_id"] = str(home_institute) if home_institute else None
    return user


def resolve_institute_id(
    current_user: Any,
    explicit_institute_id: Optional[str] = None,
    fallback_default: Optional[str] = None,
) -> str:
    """
    Resolve the effective institute UUID for the logged-in user.
    - All institute-bound users (including institute super_admin) are strictly locked to their own logged-in institute.
    - Only platform-level callers with no home institute may target an explicit institute_id.
    """
    if not isinstance(current_user, dict):
        if fallback_default:
            return fallback_default
        raise HTTPException(status_code=403, detail="Institute context required")

    can_switch_tenant = is_cross_institution_caller(current_user)
    home_institute = current_user.get("home_institute_id") or current_user.get("institute_id")
    effective_institute = current_user.get("effective_institute_id") or current_user.get("selected_institute_id") or home_institute

    if explicit_institute_id is not None and str(explicit_institute_id).strip() != "":
        exp = str(explicit_institute_id).strip()
        if not _is_valid_uuid(exp):
            raise HTTPException(status_code=400, detail="Invalid institute_id UUID format")
        if not can_switch_tenant:
            bound_institute = effective_institute if current_user.get("support_session_id") else home_institute
            if not bound_institute:
                raise HTTPException(status_code=403, detail="No institute associated with your account")
            if exp.lower() != str(bound_institute).lower():
                raise HTTPException(
                    status_code=403,
                    detail="Access denied: All uploaded/managed data must belong to your own institute",
                )
        return exp

    if not can_switch_tenant:
        if not effective_institute:
            raise HTTPException(status_code=403, detail="No institute associated with your account")
        return str(effective_institute)

    if effective_institute:
        return str(effective_institute)
    if fallback_default:
        return fallback_default
    raise HTTPException(status_code=400, detail="Institute (institute_id) is required")


async def _enrich_user_profile_context(user: dict, *, raise_on_inactive: bool = True) -> dict:
    """Backfill home institute_id, role & company owner status from master_users / profiles."""
    if not user or not user.get("id"):
        return user
    uid = str(user.get("id"))
    try:
        from app.services.db_pool import exec_sql

        mu_rows = await exec_sql(
            """
            SELECT u.id::text AS id, u.auth_user_id::text AS auth_user_id, u.email, u.full_name,
                   u.is_company_owner, u.status, COALESCE(LOWER(r.code), 'admin') AS role_code
            FROM public.master_users u
            LEFT JOIN public.master_roles r ON r.id = u.role_id
            WHERE (u.id = %s::UUID OR u.auth_user_id = %s::UUID) AND u.deleted_at IS NULL
            LIMIT 1;
            """,
            (uid, uid),
        )
        if mu_rows:
            mu = mu_rows[0]
            if raise_on_inactive and str(mu.get("status") or "").lower() != "active":
                raise HTTPException(status_code=403, detail="User account is inactive or locked")
            user["id"] = mu["id"]
            user["master_user_id"] = mu["id"]
            if mu.get("auth_user_id"):
                user["auth_user_id"] = mu["auth_user_id"]
            user["is_company_owner"] = bool(mu.get("is_company_owner"))
            user["is_platform_owner"] = bool(mu.get("is_company_owner"))
            user["email"] = user.get("email") or mu.get("email")
            user["full_name"] = user.get("full_name") or mu.get("full_name")
            if not user.get("institute_id"):
                from app.services.db_pool import get_dynamic_hq_institute_id
                user["institute_id"] = await get_dynamic_hq_institute_id()
            if str(user.get("role") or "").lower() in ("", "authenticated"):
                user["role"] = "super_admin" if mu.get("is_company_owner") else mu.get("role_code", "admin")

        prof_rows = await exec_sql(
            "SELECT id::text AS profile_id, institute_id::text AS institute_id, role, status, full_name FROM public.profiles WHERE id = %s::UUID OR user_id = %s::text OR (%s <> '' AND LOWER(email) = LOWER(%s)) ORDER BY CASE WHEN id = %s::UUID THEN 0 WHEN user_id = %s::text THEN 1 ELSE 2 END LIMIT 1",
            (user.get("id"), uid, str(user.get("email") or ""), str(user.get("email") or ""), user.get("id"), uid),
        )
        if prof_rows:
            pr = prof_rows[0]
            user["profile_id"] = pr["profile_id"]
            if not user.get("institute_id") and pr.get("institute_id"):
                user["institute_id"] = pr["institute_id"]
            if pr.get("role") and str(user.get("role") or "").lower() in ("", "authenticated"):
                user["role"] = pr["role"]
            user["full_name"] = user.get("full_name") or pr.get("full_name")
            if raise_on_inactive and str(pr.get("status") or "Active").lower() != "active":
                raise HTTPException(status_code=403, detail="User account is inactive or locked")
    except HTTPException:
        raise
    except Exception:
        pass
    if not user.get("institute_id"):
        if user.get("is_company_owner") or user.get("is_platform_owner") or user.get("master_user_id"):
            from app.services.db_pool import get_dynamic_hq_institute_id
            user["institute_id"] = await get_dynamic_hq_institute_id()
    return user


async def _hydrate_user_rbac(user: dict, request: Request) -> dict:
    """Load effective permissions & scopes from RBAC service and apply tenant + support-session rules."""
    from app.services.rbac_service import get_effective_permissions
    from app.services.db_pool import call_sp

    support_session_id = (request.headers.get("x-support-session-id") or request.headers.get("X-Support-Session-Id") or "").strip() or None
    header_institute = (request.headers.get("x-institute-id") or request.headers.get("X-Institute-Id") or "").strip() or None

    # Controlled Support Session Enforcement (zero credential sharing, permission-scoped, audited)
    if support_session_id:
        if not _is_valid_uuid(support_session_id):
            raise HTTPException(status_code=400, detail="Invalid X-Support-Session-Id header format")
        sess = await call_sp(
            "fn_platform_validate_support_session",
            "%s::UUID, %s::UUID",
            (support_session_id, user.get("id")),
        )
        if not isinstance(sess, dict) or not sess.get("valid"):
            raise HTTPException(
                status_code=403,
                detail=(sess or {}).get("error", "Support session is invalid, expired, or revoked"),
            )
        target_institute = str(sess["institute_id"])
        if header_institute and header_institute.lower() != target_institute.lower():
            raise HTTPException(
                status_code=403,
                detail="Access denied: X-Institute-Id does not match the active support session institute",
            )
        user["home_institute_id"] = user.get("institute_id")
        user["selected_institute_id"] = target_institute
        user["effective_institute_id"] = target_institute
        user["support_session_id"] = target_institute and str(sess["session_id"])
        user["support_actor_id"] = user.get("id")
        user["support_permissions"] = sess.get("support_permissions") or []
        user["is_system_root"] = False  # Strictly scope to session permissions inside Institute ERP
        user["portal_access"] = ["ADMIN"]
        user["default_scope"] = "INSTITUTE"
        user["perm_version"] = 1
        user["permissions"] = list(sess.get("mapped_institute_keys") or [])
        user["denied_permissions"] = []
        user["scopes"] = {}
        try:
            await call_sp(
                "fn_platform_log_support_event",
                "%s::UUID, %s::UUID, %s::UUID, %s, %s, %s, %s, %s, %s::INT, %s, %s::JSONB",
                (
                    str(sess["session_id"]),
                    user.get("id"),
                    target_institute,
                    request.method,
                    request.url.path,
                    f"SUPPORT_{request.method}",
                    request.url.path,
                    None,
                    200,
                    request.headers.get("X-Correlation-Id"),
                    "{}",
                ),
            )
        except Exception:
            pass
        return user

    await _enrich_user_profile_context(user, raise_on_inactive=True)

    host_hdr = (request.headers.get("x-forwarded-host") or request.headers.get("host") or "").split(":")[0].lower()
    master_hosts = {h.strip().lower() for h in (settings.PARTNER_PORTAL_HOSTS or "").split(",") if h.strip()}
    if host_hdr not in master_hosts:
        try:
            from app.services.domain_service import assert_domain_tenant_match
            assert_domain_tenant_match(request, user.get("institute_id"))
        except HTTPException:
            raise
        except Exception:
            pass

    eff = await get_effective_permissions(
        user_id=user.get("id"),
        institute_id=user.get("institute_id"),
        role_name=user.get("role"),
    )
    user["role_id"] = eff.get("role_id")
    user["is_system_root"] = bool(eff.get("is_system_root", False)) or bool(user.get("is_company_owner"))
    user["portal_access"] = eff.get("portal_access", ["ADMIN"])
    user["default_scope"] = eff.get("default_scope", "INSTITUTE")
    user["perm_version"] = eff.get("perm_version", 1)
    user["permissions"] = list(eff.get("allowed_keys") or [])
    user["denied_permissions"] = list(eff.get("denied_keys") or [])
    user["scopes"] = eff.get("scopes_by_key") or {}
    if user.get("master_user_id"):
        try:
            m_res = await call_sp(
                "fn_master_resolve_role_permissions",
                "%s::UUID",
                (str(user["master_user_id"]),),
            )
            if isinstance(m_res, str):
                import json as _json
                m_res = _json.loads(m_res)
            if isinstance(m_res, dict) and m_res.get("found"):
                m_allowed = list(m_res.get("allowed") or [])
                m_denied = list(m_res.get("denied") or [])
                user["permissions"] = list(dict.fromkeys([*user["permissions"], *m_allowed]))
                user["denied_permissions"] = list(dict.fromkeys([*user["denied_permissions"], *m_denied]))
        except Exception:
            pass
    elif user.get("id"):
        try:
            p_res = await call_sp("fn_platform_resolve_identity", "%s::UUID", (str(user["id"]),))
            if isinstance(p_res, dict) and p_res.get("is_platform_user") and str(p_res.get("status") or "").lower() == "active":
                p_allowed = list(p_res.get("permissions") or [])
                p_denied = list(p_res.get("denied_permissions") or [])
                if p_res.get("is_platform_owner") is True:
                    user["is_system_root"] = True
                user["permissions"] = list(dict.fromkeys([*user["permissions"], *p_allowed]))
                user["denied_permissions"] = list(dict.fromkeys([*user["denied_permissions"], *p_denied]))
        except Exception:
            pass
    # Ensure explicit deny always supersedes allowed entries across merged RBAC layers
    if user.get("denied_permissions"):
        d_set = set(user["denied_permissions"])
        user["permissions"] = [p for p in (user.get("permissions") or []) if p not in d_set]
    user = _apply_institute_header_to_user(request, user)
    # If platform admin switched X-Institute-Id, re-evaluate institute module toggles for that institute
    if header_institute and user.get("effective_institute_id") and str(user.get("effective_institute_id")) != str(user.get("home_institute_id") or ""):
        eff_switched = await get_effective_permissions(
            user_id=user.get("id"),
            institute_id=user.get("effective_institute_id"),
            role_name=user.get("role"),
            role_id=user.get("role_id"),
        )
        user["permissions"] = eff_switched.get("allowed_keys") or user["permissions"]
        user["denied_permissions"] = eff_switched.get("denied_keys") or user["denied_permissions"]
        user["scopes"] = eff_switched.get("scopes_by_key") or user["scopes"]
    return user


def _is_query_token_allowed_path(request: Request) -> bool:
    if request.scope.get("type") == "websocket":
        return True
    path = (request.url.path or "").lower()
    if "/ws/" in path or path.endswith("/ws"):
        return True
    if path.endswith(("/download", "/stream", "/preview", "/editor")):
        return True
    if any(seg in path for seg in ("/assets/", "/ai-media/", "/attachments/", "/recording")):
        return True
    return False


async def get_current_user(request: Request) -> dict:
    """Extract user context from JWT token with Redis caching and dynamic RBAC permissions."""
    cached_req_user = getattr(request.state, "_hydrated_auth_user", None)
    if cached_req_user is not None:
        return cached_req_user

    token = None
    auth_header = request.headers.get("Authorization")
    if auth_header and auth_header.startswith("Bearer "):
        token = auth_header.split(" ")[1]
    
    if not token and _is_query_token_allowed_path(request):
        token = request.query_params.get("token")
        
    if not token:
        raise HTTPException(status_code=401, detail="Not authenticated")

    # 1. Try Redis cache first (still verify revocation/MFA flags)
    cached = await get_cached_payload(token)
    if cached:
        if cached.get("mfa_pending"):
            raise HTTPException(status_code=401, detail="MFA verification required")
        if cached.get("sid"):
            from app.services.db_pool import exec_one
            from datetime import datetime, timezone
            msess = await exec_one(
                "SELECT is_revoked, expires_at FROM public.master_sessions WHERE id = %s::uuid AND user_id = %s::uuid;",
                (str(cached["sid"]), str(cached.get("sub"))),
            )
            if msess:
                if msess["is_revoked"] or msess["expires_at"] < datetime.now(timezone.utc):
                    raise HTTPException(status_code=401, detail="Session expired or revoked")
            elif cached.get("jti"):
                csess = await exec_one(
                    "SELECT is_revoked, expires_at FROM public.central_sessions WHERE id = %s::uuid LIMIT 1;",
                    (str(cached["jti"]),),
                )
                if not csess or csess["is_revoked"] or csess["expires_at"] < datetime.now(timezone.utc):
                    raise HTTPException(status_code=401, detail="Session expired or revoked")
            else:
                raise HTTPException(status_code=401, detail="Session expired or revoked")
        elif cached.get("jti"):
            from app.services.db_pool import call_sp, exec_one
            from datetime import datetime, timezone
            csess = await exec_one(
                "SELECT is_revoked, expires_at FROM public.central_sessions WHERE id = %s::uuid LIMIT 1;",
                (str(cached["jti"]),),
            )
            if csess:
                if csess["is_revoked"] or csess["expires_at"] < datetime.now(timezone.utc):
                    raise HTTPException(status_code=401, detail="Central session expired or revoked")
            else:
                uid_chk = str(cached.get("auth_user_id") or cached.get("sub") or "")
                sc = await call_sp("fn_platform_verify_session_active", "%s::UUID, %s", (uid_chk, str(cached["jti"]))) if uid_chk else None
                if not isinstance(sc, dict) or not sc.get("active"):
                    raise HTTPException(status_code=401, detail="Session expired or revoked")
        user = {
            "id": cached.get("sub"),
            "auth_user_id": cached.get("auth_user_id"),
            "institute_id": cached.get("institute_id"),
            "role": cached.get("role"),
            "class": cached.get("class"),
            "email": cached.get("email"),
            "full_name": cached.get("full_name") or cached.get("name") or cached.get("user_metadata", {}).get("full_name") if isinstance(cached.get("user_metadata"), dict) else (cached.get("full_name") or cached.get("name")),
        }
        user = await _hydrate_user_rbac(user, request)
        request.state._hydrated_auth_user = user
        set_current_user_context(user)
        return user

    # 2. Cache miss — decode JWT (RS256 Central JWKS or HS256)
    try:
        from app.services.central_identity_service import decode_central_token

        payload = decode_central_token(token)

        if payload.get("mfa_pending"):
            raise HTTPException(status_code=401, detail="MFA verification required")
        if payload.get("sid"):
            from app.services.db_pool import exec_one
            from datetime import datetime, timezone
            msess = await exec_one(
                "SELECT is_revoked, expires_at FROM public.master_sessions WHERE id = %s::uuid AND user_id = %s::uuid;",
                (str(payload["sid"]), str(payload.get("sub"))),
            )
            if msess:
                if msess["is_revoked"] or msess["expires_at"] < datetime.now(timezone.utc):
                    raise HTTPException(status_code=401, detail="Session expired or revoked")
            elif payload.get("jti"):
                csess = await exec_one(
                    "SELECT is_revoked, expires_at FROM public.central_sessions WHERE id = %s::uuid LIMIT 1;",
                    (str(payload["jti"]),),
                )
                if not csess or csess["is_revoked"] or csess["expires_at"] < datetime.now(timezone.utc):
                    raise HTTPException(status_code=401, detail="Session expired or revoked")
            else:
                raise HTTPException(status_code=401, detail="Session expired or revoked")
        elif payload.get("jti"):
            from app.services.db_pool import call_sp, exec_one
            from datetime import datetime, timezone
            csess = await exec_one(
                "SELECT is_revoked, expires_at FROM public.central_sessions WHERE id = %s::uuid LIMIT 1;",
                (str(payload["jti"]),),
            )
            if csess:
                if csess["is_revoked"] or csess["expires_at"] < datetime.now(timezone.utc):
                    raise HTTPException(status_code=401, detail="Central session expired or revoked")
            else:
                uid_chk = str(payload.get("auth_user_id") or payload.get("sub") or "")
                sc = await call_sp("fn_platform_verify_session_active", "%s::UUID, %s", (uid_chk, str(payload["jti"]))) if uid_chk else None
                if not isinstance(sc, dict) or not sc.get("active"):
                    raise HTTPException(status_code=401, detail="Session expired or revoked")

        user = {
            "id": payload.get("sub"),
            "identity_id": payload.get("identity_id"),
            "auth_user_id": payload.get("auth_user_id"),
            "institute_id": payload.get("institute_id") or payload.get("org_id"),
            "org_id": payload.get("org_id") or payload.get("institute_id"),
            "parent_org_id": payload.get("parent_org_id"),
            "org_type": payload.get("org_type"),
            "org_name": payload.get("org_name"),
            "role": payload.get("role"),
            "class": payload.get("class"),
            "email": payload.get("email"),
            "session_id": payload.get("sid") or payload.get("jti"),
            "is_company_owner": bool(payload.get("is_company_owner")),
            "is_platform_owner": bool(payload.get("is_platform_owner")),
            "is_partner_owner": bool(payload.get("is_partner_owner")),
            "full_name": payload.get("full_name") or payload.get("name") or (payload.get("user_metadata", {}).get("full_name") if isinstance(payload.get("user_metadata"), dict) else None),
        }

        if not user["id"]:
            raise HTTPException(status_code=401, detail="Invalid token: missing user ID")

        # 3. Cache the decoded payload for next time
        exp = payload.get("exp", 0)
        if exp:
            await set_cached_payload(token, payload, exp)

        user = await _hydrate_user_rbac(user, request)
        request.state._hydrated_auth_user = user

        # Set context for tools
        set_current_user_context(user)

        return user

    except HTTPException:
        raise
    except JWTError as e:
        raise HTTPException(status_code=401, detail=f"Invalid token: {str(e)}")
    except Exception as e:
        raise HTTPException(status_code=401, detail=f"Authentication failed: {str(e)}")


async def require_institute_id(request: Request, user: dict = Depends(get_current_user)) -> str:
    """Dependency to extract and validate institute_id / org_id from headers or JWT."""
    from app.services.db_pool import get_dynamic_hq_institute_id
    header_institute = (
        request.headers.get("x-org-id")
        or request.headers.get("X-Org-ID")
        or request.headers.get("x-institute-id")
        or request.headers.get("X-Institute-Id")
        or ""
    ).strip() or None
    fallback = await get_dynamic_hq_institute_id() if is_cross_institution_caller(user) else None
    return resolve_institute_id(
        user,
        explicit_institute_id=header_institute,
        fallback_default=fallback,
    )


async def get_current_user_optional(request: Request) -> Optional[dict]:
    """Extract user from JWT token, returns None if not authenticated. Uses Redis cache."""
    token = None
    auth_header = request.headers.get("Authorization")
    if auth_header and auth_header.startswith("Bearer "):
        token = auth_header.split(" ")[1]
    
    if not token and _is_query_token_allowed_path(request):
        token = request.query_params.get("token")
        
    if not token:
        return None

    # 1. Try Redis cache first
    cached = await get_cached_payload(token)
    if cached:
        return await _enrich_user_profile_context(
            {
                "id": cached.get("sub"),
                "institute_id": cached.get("institute_id") or cached.get("org_id"),
                "org_id": cached.get("org_id") or cached.get("institute_id"),
                "org_type": cached.get("org_type"),
                "is_company_owner": bool(cached.get("is_company_owner")),
                "role": cached.get("role"),
                "class": cached.get("class"),
                "email": cached.get("email"),
            },
            raise_on_inactive=True,
        )
    # 2. Cache miss — decode JWT
    try:
        from app.services.central_identity_service import decode_central_token

        payload = decode_central_token(token)
        # Cache this payload
        exp = payload.get("exp", 0)
        if exp:
            await set_cached_payload(token, payload, exp)
        return await _enrich_user_profile_context(
            {
                "id": payload.get("sub"),
                "institute_id": payload.get("institute_id") or payload.get("org_id"),
                "org_id": payload.get("org_id") or payload.get("institute_id"),
                "org_type": payload.get("org_type"),
                "is_company_owner": bool(payload.get("is_company_owner")),
                "role": payload.get("role"),
                "class": payload.get("class"),
                "email": payload.get("email"),
            },
            raise_on_inactive=True,
        )
    except (JWTError, HTTPException):
        return None


def require_permission(*permission_keys: str, require_all: bool = False):
    """Dynamic RBAC dependency checking catalog permissions (supports allow, deny, hierarchy & overrides)."""
    async def perm_checker(user: dict = Depends(get_current_user)) -> dict:
        from app.services.rbac_service import has_permission

        if has_permission(user, *permission_keys, require_all=require_all):
            return user
        raise HTTPException(
            status_code=403,
            detail=f"Access denied. Missing required permission: {', '.join(permission_keys)}",
        )
    return perm_checker


def require_role(required_role: str):
    """Dependency factory to require a specific role for endpoint access."""
    async def role_checker(user: dict = Depends(get_current_user)) -> dict:
        user_role = user.get("role")
        if user_role != required_role:
            raise HTTPException(
                status_code=403,
                detail=f"Access denied. This endpoint requires {required_role} role."
            )
        return user
    return role_checker


def require_any_role(*allowed_roles: str):
    """Dependency factory to allow access if user has ANY of the listed roles.

    Example:
        require_any_role('admin', 'student_admin')  — admin OR student_admin can access.
    """
    async def role_checker(user: dict = Depends(get_current_user)) -> dict:
        user_role = user.get("role")
        if user_role not in allowed_roles:
            raise HTTPException(
                status_code=403,
                detail=(
                    f"Access denied. Required one of: {', '.join(allowed_roles)}. "
                    f"Your role: {user_role}"
                ),
            )
        return user
    return role_checker
# Pre-configured role checkers backed dynamically by RBAC permissions + root
require_teacher = require_permission("academic_teacher_portal.screen.dashboard.view", "classes.screen.main.view")
require_student = require_permission("academic_student_portal.screen.dashboard.view")
require_admin = require_permission(
    "dashboard.screen.main.view",
    "users.screen.main.view",
    "roles_permissions.screen.main.view",
    "institutes_tenants.screen.main.view",
)

# Bulk upload/import permission driven dynamically by RBAC catalog
require_bulk_admin = require_permission("users.feature.bulk_import", "students_directory.screen.main.create")

# Admin sub-scopes driven dynamically by RBAC permissions
require_student_admin = require_permission(
    "users.screen.main.view",
    "admissions.screen.main.view",
    "classes.screen.main.view",
    "attendance.screen.main.view",
    "fee_management.screen.student_fees.view",
)
require_teacher_admin = require_permission(
    "staff_payroll.screen.staff_registry.view",
    "users.screen.main.view",
    "hr_suite.screen.overview.view",
    "classes.screen.main.view",
)

# Exam system access driven dynamically by RBAC permissions across portals
require_exam_access = require_permission(
    "exam_system.screen.list.view",
    "exam_system.screen.question_bank.view",
    "exam_system.screen.take.view",
    "academic_teacher_portal.screen.exams.view",
    "academic_student_portal.screen.exams.view",
)


_NON_STAFF_PORTAL_ROLES = {"student", "parent", "guardian", "guest", "applicant"}


def assert_non_student_staff(user: Any, detail: str = "Administrative or staff privileges required") -> dict:
    """Fail-closed check blocking student/parent/guest tokens on administrative & operational write endpoints."""
    if not isinstance(user, dict):
        raise HTTPException(status_code=403, detail=detail)
    if user.get("is_company_owner") or user.get("is_partner_owner") or user.get("is_platform_owner") or user.get("is_system_root"):
        return user
    role = str(user.get("role") or "").strip().lower()
    if not role or role in _NON_STAFF_PORTAL_ROLES:
        raise HTTPException(status_code=403, detail=detail)
    return user


async def require_non_student_admin(user: dict = Depends(get_current_user)) -> dict:
    """Dependency requiring an authenticated staff/faculty/administrator (blocks students/parents)."""
    return assert_non_student_staff(user)


def require_module_rbac(
    *,
    read_keys: Tuple[str, ...],
    create_keys: Tuple[str, ...] = (),
    update_keys: Tuple[str, ...] = (),
    delete_keys: Tuple[str, ...] = (),
    block_non_staff_writes: bool = False,
    public_path_prefixes: Tuple[str, ...] = (),
    public_path_suffixes: Tuple[str, ...] = (),
    student_allowed_post_suffixes: Tuple[str, ...] = (),
    allow_read_on_post_suffixes: Tuple[str, ...] = (
        "/export",
        "/preview",
        "/search",
        "/check-access",
        "/validate",
        "/analytics",
        "/report",
        "/filter",
        "/check-isbn",
    ),
    allow_device_token_headers: Tuple[str, ...] = (),
) -> Callable:
    """Method-aware RBAC router/route dependency enforcing Read vs Create vs Update vs Delete."""
    async def _enforcer(request: HTTPConnection) -> Optional[dict]:
        if not isinstance(request, Request):
            return None
        path = (request.url.path or "").lower()
        if any(path.startswith(pfx.lower()) or f"/{pfx.strip('/').lower()}" in path for pfx in public_path_prefixes):
            return None
        if any(path.endswith(sfx.lower()) for sfx in public_path_suffixes):
            return None
        if allow_device_token_headers:
            for hdr in allow_device_token_headers:
                if (request.headers.get(hdr) or "").strip():
                    return None

        overrides = getattr(getattr(request, "app", None), "dependency_overrides", None) or {}
        if get_current_user in overrides:
            import inspect
            _res = overrides[get_current_user]()
            user = await _res if inspect.isawaitable(_res) else _res
        else:
            user = await get_current_user(request)
        from app.services.rbac_service import has_permission

        method = (request.method or "GET").upper()
        is_student_post = bool(
            method == "POST"
            and student_allowed_post_suffixes
            and any(path.endswith(sfx.lower()) for sfx in student_allowed_post_suffixes)
        )
        if method in ("GET", "HEAD", "OPTIONS"):
            req_keys = read_keys
        elif is_student_post:
            portal_read = tuple(
                k for k in read_keys if "student_portal" in k or "driver_portal" in k
            )
            req_keys = tuple(dict.fromkeys((*portal_read, *(create_keys or ())))) or read_keys
        elif method == "POST":
            if any(path.endswith(sfx.lower()) for sfx in allow_read_on_post_suffixes):
                req_keys = tuple(dict.fromkeys((*read_keys, *create_keys, *update_keys)))
            else:
                req_keys = create_keys or update_keys or read_keys
        elif method in ("PUT", "PATCH"):
            req_keys = update_keys or create_keys or read_keys
        elif method == "DELETE":
            req_keys = delete_keys or update_keys or create_keys or read_keys
        else:
            req_keys = read_keys

        if block_non_staff_writes and method in ("POST", "PUT", "PATCH", "DELETE") and not is_student_post:
            assert_non_student_staff(user)

        if req_keys and not has_permission(user, *req_keys):
            raise HTTPException(
                status_code=403,
                detail=f"Access denied. Missing required permission: {', '.join(req_keys)}",
            )
        return user

    return _enforcer
