"""
JWT Authentication, TOTP 2FA Verification, RBAC Guards & Audit Trail Helpers.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import secrets
import struct
import time
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Callable, Dict, List, Optional, Set

from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jose import JWTError, jwt

from app.config import settings
from app.services.db_pool import call_sp, exec_one, exec_sql

_bearer = HTTPBearer(auto_error=False)


def create_access_token(
    payload: Dict[str, Any], expires_minutes: Optional[int] = None
) -> str:
    mins = expires_minutes or settings.JWT_EXPIRY_MINUTES
    now = datetime.now(timezone.utc)
    to_encode = {
        **payload,
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(minutes=mins)).timestamp()),
    }
    return jwt.encode(to_encode, settings.JWT_SECRET, algorithm=settings.JWT_ALGORITHM)


def decode_token(token: str) -> Dict[str, Any]:
    from app.services.central_identity_service import decode_central_token
    return decode_central_token(token)


def _effective_totp_window(window: Optional[int]) -> int:
    if window is not None:
        return max(0, int(window))
    import os
    raw = os.getenv("MFA_TOTP_WINDOW", "0").strip()
    try:
        return max(0, int(raw))
    except Exception:
        return 0


def match_totp_step(secret: str, code: str, window: Optional[int] = None, step: int = 30) -> Optional[int]:
    """Return the matched RFC 6238 TOTP counter step, or None if invalid/expired.

    Defaults to strict window=0 (current 30-second slot only) so expired codes
    from the previous slot are immediately rejected.
    """
    if not secret or not code:
        return None
    clean = str(code).strip().replace(" ", "")
    if not clean.isdigit() or len(clean) != 6:
        return None
    try:
        padded = secret.strip().upper()
        padded += "=" * ((8 - len(padded) % 8) % 8)
        key = base64.b32decode(padded)
    except Exception:
        return None
    win = _effective_totp_window(window)
    counter = int(time.time() // step)
    for offset in range(-win, win + 1):
        slot = counter + offset
        msg = struct.pack(">Q", slot)
        digest = hmac.new(key, msg, hashlib.sha1).digest()
        pos = digest[-1] & 0x0F
        truncated = struct.unpack(">I", digest[pos : pos + 4])[0] & 0x7FFFFFFF
        if hmac.compare_digest(f"{truncated % 1000000:06d}", clean):
            return slot
    return None


def verify_totp(secret: str, code: str, window: Optional[int] = None, step: int = 30) -> bool:
    return match_totp_step(secret, code, window=window, step=step) is not None


def generate_totp_secret() -> str:
    return base64.b32encode(secrets.token_bytes(20)).decode("ascii").rstrip("=")


async def load_user_permissions(
    user_id: str,
    role_id: Optional[str],
    is_owner: bool,
    email: Optional[str] = None,
) -> Set[str]:
    try:
        res = await call_sp(
            "fn_platform_resolve_user_permissions",
            "%s::UUID, %s, %s::UUID, %s::BOOLEAN",
            (user_id, email, role_id, bool(is_owner)),
        )
        if isinstance(res, dict) and isinstance(res.get("permissions"), list):
            return {str(p) for p in res["permissions"] if p}
    except Exception:
        pass
    if is_owner:
        rows = await exec_sql("SELECT key FROM public.master_permissions;")
        return {"*", *[r["key"] for r in rows]}
    perms: Set[str] = set()
    if role_id:
        rows = await exec_sql(
            "SELECT permission_key FROM public.master_role_permissions WHERE role_id = %s::uuid;",
            (role_id,),
        )
        perms.update(r["permission_key"] for r in rows)
    ov_rows = await exec_sql(
        "SELECT permission_key, effect FROM public.master_user_permission_overrides WHERE user_id = %s::uuid;",
        (user_id,),
    )
    for o in ov_rows:
        if o["effect"] == "allow":
            perms.add(o["permission_key"])
        elif o["effect"] == "deny":
            perms.discard(o["permission_key"])
    return perms


def _is_query_token_allowed(request: Request) -> bool:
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


async def get_current_user(
    request: Request,
    creds: Optional[HTTPAuthorizationCredentials] = Depends(_bearer),
) -> Dict[str, Any]:
    token: Optional[str] = creds.credentials if creds else None
    if not token and _is_query_token_allowed(request):
        token = request.query_params.get("token")
    if not token:
        raise HTTPException(status_code=401, detail="Authentication required")

    claims = decode_token(token)
    if claims.get("mfa_pending"):
        raise HTTPException(status_code=401, detail="MFA verification required")

    user_id = claims.get("sub")
    sess_id = claims.get("sid")
    token_jti = claims.get("jti")
    if not user_id or (not sess_id and not token_jti):
        raise HTTPException(status_code=401, detail="Invalid session claims")

    if not sess_id and token_jti:
        resolved_uid = str(claims.get("auth_user_id") or user_id)
        try:
            uuid.UUID(resolved_uid)
        except Exception:
            raise HTTPException(status_code=401, detail="Invalid session claims")
        sess_check = await call_sp(
            "fn_platform_verify_session_active",
            "%s::UUID, %s",
            (resolved_uid, str(token_jti)),
        )
        if not isinstance(sess_check, dict) or not sess_check.get("active"):
            # Fallback: allow active Central Identity sessions (`central_sessions`)
            central_sess = None
            try:
                uuid.UUID(str(token_jti))
                central_sess = await exec_one(
                    """
                    SELECT id::text, is_revoked, expires_at
                    FROM public.central_sessions
                    WHERE id = %s::uuid AND is_revoked = FALSE AND expires_at > NOW()
                    LIMIT 1;
                    """,
                    (str(token_jti),),
                )
            except Exception:
                central_sess = None
            if not central_sess:
                reason = (sess_check or {}).get("reason", "Session expired or revoked")
                raise HTTPException(status_code=401, detail=reason)

        identity = await call_sp("fn_platform_resolve_identity", "%s::UUID", (resolved_uid,))
        if (
            not isinstance(identity, dict)
            or not identity.get("is_platform_user")
            or str(identity.get("status") or "").lower() != "active"
        ):
            raise HTTPException(status_code=401, detail="Account inactive or not found")

        plat_email = str(identity.get("email") or claims.get("email") or "").strip().lower()
        linked_master = await exec_one(
            """
            SELECT u.id::text, u.employee_code, u.email, u.full_name, u.phone, u.avatar_url,
                   u.department, u.designation, u.role_id::text, u.is_company_owner, u.status,
                   u.mfa_enabled, u.bio, u.timezone, u.language, u.preferred_theme,
                   u.preferred_primary_color,
                   COALESCE(u.preferred_zoom_scale, 1.00)::float8 AS preferred_zoom_scale,
                   COALESCE(u.preferred_hide_horizontal_scrollbar, FALSE) AS preferred_hide_horizontal_scrollbar,
                   u.city, u.country, u.last_login_at,
                   r.name AS role_name, r.code AS role_code
            FROM public.master_users u
            LEFT JOIN public.master_roles r ON r.id = u.role_id
            WHERE (u.id = %s::uuid OR u.auth_user_id = %s::uuid OR (%s <> '' AND LOWER(u.email) = %s))
              AND u.deleted_at IS NULL
            LIMIT 1;
            """,
            (resolved_uid, resolved_uid, plat_email, plat_email),
        )
        if linked_master and linked_master.get("status") != "active":
            raise HTTPException(status_code=401, detail="Account inactive or not found")

        is_owner = bool(identity.get("is_platform_owner")) or bool((linked_master or {}).get("is_company_owner"))
        perms = await load_user_permissions(
            (linked_master or {}).get("id") or resolved_uid,
            (linked_master or {}).get("role_id"),
            is_owner,
            email=plat_email or (linked_master or {}).get("email"),
        )
        denied_set = {str(d) for d in (identity.get("denied_permissions") or []) if d}
        for p in (identity.get("permissions") or []):
            if p and str(p) not in denied_set:
                perms.add(str(p))

        user_payload = dict(linked_master) if linked_master else {
            "id": resolved_uid,
            "employee_code": None,
            "email": plat_email,
            "full_name": identity.get("full_name") or plat_email,
            "phone": identity.get("phone"),
            "avatar_url": None,
            "department": identity.get("department"),
            "designation": identity.get("designation"),
            "role_id": None,
            "status": "active",
            "mfa_enabled": bool(identity.get("mfa_enabled")),
            "role_name": "Platform Owner" if is_owner else "Platform Staff",
            "role_code": "platform_owner" if is_owner else "platform_staff",
        }
        user_payload["is_company_owner"] = is_owner
        user_payload["is_platform_owner"] = bool(identity.get("is_platform_owner"))
        user_payload["is_platform_user"] = True
        user_payload["platform_user_id"] = resolved_uid
        if identity.get("role"):
            user_payload["platform_role_code"] = identity.get("role")
        user_payload["session_id"] = str(token_jti)
        user_payload["permissions"] = sorted(perms - denied_set)
        user_payload["denied_permissions"] = sorted(denied_set)
        eff_rbac = identity.get("effective_rbac")
        user_payload["effective_rbac"] = eff_rbac
        user_payload["screens"] = identity.get("screens") or ((eff_rbac or {}).get("screens") if isinstance(eff_rbac, dict) else []) or []
        user_payload["tabs"] = identity.get("tabs") or ((eff_rbac or {}).get("tabs") if isinstance(eff_rbac, dict) else []) or []
        user_payload["features"] = identity.get("features") or ((eff_rbac or {}).get("features") if isinstance(eff_rbac, dict) else []) or []
        user_payload["routes"] = identity.get("routes") or ((eff_rbac or {}).get("routes") if isinstance(eff_rbac, dict) else []) or []
        user_payload["crud"] = identity.get("crud") or ((eff_rbac or {}).get("crud") if isinstance(eff_rbac, dict) else {}) or {}
        resolved_org = await _resolve_security_org_id(
            request, claims, is_privileged=bool(is_owner or identity.get("all_institutes_scope")),
            scoped_ids=identity.get("scoped_institute_ids") or [],
        )
        user_payload["institute_id"] = resolved_org
        user_payload["org_id"] = resolved_org
        return user_payload

    user = await exec_one(
        """
        SELECT u.id::text, u.employee_code, u.email, u.full_name, u.phone, u.avatar_url,
               u.department, u.designation, u.role_id::text, u.is_company_owner, u.status,
               u.mfa_enabled, u.bio, u.timezone, u.language, u.preferred_theme,
               u.preferred_primary_color,
               COALESCE(u.preferred_zoom_scale, 1.00)::float8 AS preferred_zoom_scale,
               COALESCE(u.preferred_hide_horizontal_scrollbar, FALSE) AS preferred_hide_horizontal_scrollbar,
               u.city, u.country, u.last_login_at,
               r.name AS role_name, r.code AS role_code
        FROM public.master_users u
        LEFT JOIN public.master_roles r ON r.id = u.role_id
        WHERE u.id = %s::uuid AND u.deleted_at IS NULL;
        """,
        (user_id,),
    )
    if not user or user.get("status") != "active":
        raise HTTPException(status_code=401, detail="Account inactive or not found")

    # Enforce strict HQ-only access on Master Company Portal (blocks Partner-scoped accounts
    # from using /api/auth/* or /api/* endpoints with legacy/pre-existing tokens).
    if not bool(user.get("is_company_owner")):
        dept_l = str(user.get("department") or "").strip().lower()
        desig_l = str(user.get("designation") or "").strip().lower()
        if dept_l == "b2b partner" or desig_l in ("partner owner", "partner admin", "partner staff"):
            raise HTTPException(
                status_code=403,
                detail="Access denied: Partner accounts cannot access the SHAMIIT Company Portal. Please sign in at your organization's custom domain.",
            )

    sess = await exec_one(
        """
        SELECT id::text, is_revoked, expires_at
        FROM public.master_sessions
        WHERE id = %s::uuid AND user_id = %s::uuid;
        """,
        (sess_id, user_id),
    )
    if not sess or sess["is_revoked"] or sess["expires_at"] < datetime.now(timezone.utc):
        raise HTTPException(status_code=401, detail="Session expired or revoked")

    await exec_sql(
        "UPDATE public.master_sessions SET last_seen_at = NOW() WHERE id = %s::uuid;",
        (sess_id,),
        fetch=False,
    )

    resolved_res = await call_sp(
        "fn_platform_resolve_user_permissions",
        "%s::UUID, %s, %s::UUID, %s::BOOLEAN",
        (user_id, user.get("email"), user.get("role_id"), bool(user.get("is_company_owner"))),
    )
    if isinstance(resolved_res, dict) and isinstance(resolved_res.get("permissions"), list):
        perms = {str(p) for p in resolved_res["permissions"] if p}
        eff_rbac = resolved_res.get("effective_rbac")
        if resolved_res.get("platform_user_id"):
            user["platform_user_id"] = resolved_res["platform_user_id"]
            user["is_platform_user"] = True
        if resolved_res.get("platform_role_code"):
            user["platform_role_code"] = resolved_res["platform_role_code"]
        if isinstance(eff_rbac, dict):
            user["effective_rbac"] = eff_rbac
            user["denied_permissions"] = eff_rbac.get("denied_keys") or []
            user["screens"] = eff_rbac.get("screens") or []
            user["tabs"] = eff_rbac.get("tabs") or []
            user["features"] = eff_rbac.get("features") or []
            user["routes"] = eff_rbac.get("routes") or []
            user["crud"] = eff_rbac.get("crud") or {}
            if eff_rbac.get("is_system_root"):
                user["is_company_owner"] = True
                user["is_platform_owner"] = True
    else:
        perms = await load_user_permissions(
            user_id, user.get("role_id"), bool(user.get("is_company_owner")), email=user.get("email")
        )
    user["session_id"] = sess_id
    denied_set = {str(d) for d in (user.get("denied_permissions") or []) if d}
    user["permissions"] = sorted(perms - denied_set)
    resolved_org = await _resolve_security_org_id(
        request, claims, is_privileged=bool(user.get("is_company_owner") or user.get("is_platform_owner")),
        scoped_ids=[],
    )
    user["institute_id"] = resolved_org
    user["org_id"] = resolved_org
    return user


async def _resolve_security_org_id(
    request: Request,
    claims: Dict[str, Any],
    *,
    is_privileged: bool,
    scoped_ids: List[Any],
) -> str:
    """Resolve validated active organization UUID (dynamic HQ default for Master HQ actors)."""
    from app.services.db_pool import get_dynamic_hq_institute_id

    raw_hdr = (
        request.headers.get("X-Institute-Id")
        or request.headers.get("X-Org-ID")
        or ""
    ).strip()
    req_org: Optional[str] = None
    if raw_hdr:
        try:
            req_org = str(uuid.UUID(raw_hdr))
        except Exception:
            raise HTTPException(status_code=400, detail="Invalid organization identifier header")

    token_org: Optional[str] = None
    raw_tok = str(claims.get("institute_id") or claims.get("org_id") or "").strip()
    if raw_tok:
        try:
            token_org = str(uuid.UUID(raw_tok))
        except Exception:
            token_org = None

    scoped_set = {str(x).strip() for x in (scoped_ids or []) if x}
    if req_org:
        if not is_privileged and req_org != token_org and req_org not in scoped_set:
            raise HTTPException(status_code=403, detail="Access denied to requested organization context")
        return req_org
    if token_org:
        return token_org
    hq = await get_dynamic_hq_institute_id()
    if not hq:
        raise HTTPException(status_code=403, detail="Organization context required")
    return hq


_MASTER_TO_PLATFORM_EQUIV: Dict[str, List[str]] = {
    "master.dashboard.read": ["platform.dashboard.read", "platform.dashboard.crud.read"],
    "master.partners.read": ["platform.institutes.read", "platform.institutes.crud.read", "partner.application.view", "platform.partners_hub.read", "platform.partners_hub.crud.read"],
    "master.partners.write": ["platform.institutes.create", "platform.institutes.update", "platform.institutes.delete", "platform.partners_hub.crud.create", "platform.partners_hub.crud.update"],
    "master.billing.read": ["platform.subscriptions.read", "platform.subscriptions.crud.read"],
    "master.billing.write": ["platform.billing.manage", "platform.subscriptions.manage", "platform.subscriptions.crud.create", "platform.subscriptions.crud.update"],
    "master.domains.manage": ["platform.domains.manage", "platform.domains.crud.create", "platform.domains.crud.update", "platform.domains.crud.delete"],
    "master.tickets.manage": ["platform.tickets.manage", "platform.tickets.crud.create", "platform.tickets.crud.update"],
    "master.vault.manage": ["platform.vault.manage", "platform.vault.crud.create", "platform.vault.crud.update", "platform.vault.crud.delete"],
    "master.roles.manage": ["platform.roles.manage", "platform.roles.crud.create", "platform.roles.crud.update", "platform.roles.crud.delete"],
    "master.config.manage": ["platform.configuration.manage", "platform.configuration.crud.update"],
    "master.infra.read": ["platform.infra.read", "platform.infra.crud.read", "platform.dashboard.read"],
    "master.work.manage": ["platform.work.manage", "platform.work.crud.create", "platform.work.crud.update", "platform.work.crud.delete"],
    "master.calendar.manage": ["platform.calendar.manage", "platform.calendar.crud.create", "platform.calendar.crud.update", "platform.calendar.crud.delete"],
    "master.hr.manage": ["platform.hr.crud.create", "platform.hr.crud.update", "platform.hr.crud.delete"],
    "master.leaderboard.manage": ["platform.leaderboard.crud.create", "platform.leaderboard.crud.update", "platform.leaderboard.crud.delete"],
    "master.payment_bridge.manage": ["platform.payment_bridge.crud.create", "platform.payment_bridge.crud.update", "platform.payment_bridge.crud.delete"],
    "master.sms_gateway.manage": ["platform.sms_gateway.crud.create", "platform.sms_gateway.crud.update", "platform.sms_gateway.crud.delete"],
    "master.identity.manage": ["platform.identity.crud.create", "platform.identity.crud.update", "platform.identity.crud.delete"],
}


def require_permission(*permission_keys: str) -> Callable:
    from app.core.platform_security import has_platform_permission

    async def _dep(user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
        if user.get("is_company_owner") or user.get("is_platform_owner") or "*" in user.get("permissions", []):
            return user
        denied = set(user.get("denied_permissions") or [])
        granular = [k for k in permission_keys if k.startswith("platform.") and not k.endswith(".manage")]
        if granular and all(k in denied for k in granular):
            raise HTTPException(
                status_code=403,
                detail=f"Permission explicitly denied: {', '.join(granular)}",
            )
        expanded: List[str] = []
        for k in permission_keys:
            expanded.append(k)
            expanded.extend(_MASTER_TO_PLATFORM_EQUIV.get(k, ()))
        if has_platform_permission(user, *expanded):
            return user
        user_perms = set(user.get("permissions") or [])
        if any((k in user_perms and k not in denied) for k in expanded):
            return user
        raise HTTPException(
            status_code=403,
            detail=f"Missing required permission: {', '.join(permission_keys)}",
        )

    return _dep


async def record_audit_log(
    *,
    actor_id: Optional[str],
    actor_email: str,
    action: str,
    resource_type: str,
    resource_id: Optional[str] = None,
    severity: str = "info",
    ip_address: str = "127.0.0.1",
    metadata: Optional[Dict[str, Any]] = None,
) -> None:
    try:
        await exec_sql(
            """
            INSERT INTO public.master_audit_logs
                (actor_id, actor_email, action, resource_type, resource_id, severity, ip_address, metadata)
            VALUES (%s::uuid, %s, %s, %s, %s, %s, %s, %s::jsonb);
            """,
            (
                actor_id,
                actor_email,
                action,
                resource_type,
                resource_id,
                severity,
                ip_address,
                json.dumps(metadata or {}, default=str),
            ),
            fetch=False,
        )
    except Exception:
        pass
