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
from datetime import datetime, timedelta, timezone
from typing import Any, Callable, Dict, List, Optional, Set

from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jose import JWTError, jwt

from app.config import settings
from app.services.db_pool import exec_one, exec_sql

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
    try:
        return jwt.decode(
            token, settings.JWT_SECRET, algorithms=[settings.JWT_ALGORITHM]
        )
    except JWTError as e:
        raise HTTPException(status_code=401, detail=f"Invalid or expired token: {e}")


def verify_totp(secret: str, code: str, window: int = 1, step: int = 30) -> bool:
    if not secret or not code:
        return False
    clean = code.strip().replace(" ", "")
    if not clean.isdigit() or len(clean) != 6:
        return False
    try:
        padded = secret.strip().upper()
        padded += "=" * ((8 - len(padded) % 8) % 8)
        key = base64.b32decode(padded)
    except Exception:
        return False
    counter = int(time.time() // step)
    for offset in range(-window, window + 1):
        msg = struct.pack(">Q", counter + offset)
        digest = hmac.new(key, msg, hashlib.sha1).digest()
        pos = digest[-1] & 0x0F
        truncated = struct.unpack(">I", digest[pos : pos + 4])[0] & 0x7FFFFFFF
        if f"{truncated % 1000000:06d}" == clean:
            return True
    return False


def generate_totp_secret() -> str:
    return base64.b32encode(secrets.token_bytes(20)).decode("ascii").rstrip("=")


async def load_user_permissions(user_id: str, role_id: Optional[str], is_owner: bool) -> Set[str]:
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


async def get_current_user(
    request: Request,
    creds: Optional[HTTPAuthorizationCredentials] = Depends(_bearer),
) -> Dict[str, Any]:
    token: Optional[str] = creds.credentials if creds else None
    if not token:
        token = request.query_params.get("token")
    if not token:
        raise HTTPException(status_code=401, detail="Authentication required")

    claims = decode_token(token)
    if claims.get("mfa_pending"):
        raise HTTPException(status_code=401, detail="MFA verification required")

    user_id = claims.get("sub")
    sess_id = claims.get("sid")
    if not user_id or not sess_id:
        raise HTTPException(status_code=401, detail="Invalid session claims")

    user = await exec_one(
        """
        SELECT u.id::text, u.employee_code, u.email, u.full_name, u.phone, u.avatar_url,
               u.department, u.designation, u.role_id::text, u.is_company_owner, u.status,
               u.mfa_enabled, u.bio, u.timezone, u.language, u.preferred_theme,
               u.preferred_primary_color, u.city, u.country, u.last_login_at,
               r.name AS role_name, r.code AS role_code
        FROM public.master_users u
        LEFT JOIN public.master_roles r ON r.id = u.role_id
        WHERE u.id = %s::uuid AND u.deleted_at IS NULL;
        """,
        (user_id,),
    )
    if not user or user.get("status") != "active":
        raise HTTPException(status_code=401, detail="Account inactive or not found")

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

    perms = await load_user_permissions(
        user_id, user.get("role_id"), bool(user.get("is_company_owner"))
    )
    user["session_id"] = sess_id
    user["permissions"] = sorted(perms)
    return user


def require_permission(permission_key: str) -> Callable:
    async def _dep(user: Dict[str, Any] = Depends(get_current_user)) -> Dict[str, Any]:
        if user.get("is_company_owner") or "*" in user.get("permissions", []):
            return user
        if permission_key not in user.get("permissions", []):
            raise HTTPException(
                status_code=403,
                detail=f"Missing required permission: {permission_key}",
            )
        return user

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
