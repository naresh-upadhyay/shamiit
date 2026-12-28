"""
Shared OTP & Password Reset Service for Company Master (`master_users`)
and Platform Operations (`platform_users`).
Uses `public.platform_auth_otps` to isolate OTP challenges from tenant `profiles`.
"""
from __future__ import annotations

import asyncio
import hashlib
import hmac
import logging
import os
import re
import secrets
import time
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional, Tuple

from fastapi import HTTPException

from app.config import settings
from app.services.db_pool import call_sp, exec_one, exec_sql
from app.services.email_service import get_email_service
from app.services.supabase_service import ensure_gotrue_user, gotrue_update_password

logger = logging.getLogger(__name__)


def hash_otp_secret(otp: str) -> str:
    """Compute HMAC-SHA256 digest of a 6-digit OTP so plaintext codes are never persisted in DB."""
    secret_key = (getattr(settings, "APP_SECRET_KEY", "") or getattr(settings, "JWT_SECRET", "") or "shamiit-otp").encode("utf-8")
    return hmac.new(secret_key, str(otp or "").strip().encode("utf-8"), hashlib.sha256).hexdigest()


async def ensure_otp_table() -> None:
    """OTP schema & stored procedures are managed via database migrations (013/032/090)."""
    return None


def _is_uuid(val: str) -> bool:
    try:
        uuid.UUID(str(val).strip())
        return True
    except Exception:
        return False


def validate_password_complexity(password: str) -> None:
    """Enforce strong password rules matching institute admin defaults."""
    if not password or len(password) < 8:
        raise HTTPException(
            status_code=400,
            detail="Password must be at least 8 characters long",
        )
    if not re.search(r"[A-Z]", password):
        raise HTTPException(
            status_code=400,
            detail="Password must contain at least one uppercase letter",
        )
    if not re.search(r"[a-z]", password):
        raise HTTPException(
            status_code=400,
            detail="Password must contain at least one lowercase letter",
        )
    if not re.search(r"\d", password):
        raise HTTPException(
            status_code=400,
            detail="Password must contain at least one number",
        )
    if not re.search(r"[^a-zA-Z0-9]", password):
        raise HTTPException(
            status_code=400,
            detail="Password must contain at least one special character",
        )


async def resolve_otp_user(scope: str, identifier: str) -> Optional[Dict[str, Any]]:
    """Locate an active user in `master_users` or `platform_users` by email or UUID."""
    ident = (identifier or "").strip()
    if not ident:
        return None
    ident_lower = ident.lower()
    is_id = _is_uuid(ident)

    if scope == "master":
        where_master = "u.id = %s::uuid" if is_id else "LOWER(u.email) = %s"
        master_param = ident if is_id else ident_lower
        master_row = await exec_one(
            f"""
            SELECT u.id::text, u.employee_code, u.email, u.full_name, u.phone, u.avatar_url,
                   u.department, u.designation, u.role_id::text, u.is_company_owner,
                   u.status, u.mfa_enabled, u.mfa_secret, u.mfa_backup_codes,
                   u.bio, u.timezone, u.language, u.preferred_theme, u.preferred_primary_color,
                   COALESCE(u.preferred_zoom_scale, 1.00)::float8 AS preferred_zoom_scale,
                   COALESCE(u.preferred_hide_horizontal_scrollbar, FALSE) AS preferred_hide_horizontal_scrollbar,
                   u.auth_user_id::text, r.name AS role_name, r.code AS role_code
            FROM public.master_users u
            LEFT JOIN public.master_roles r ON r.id = u.role_id
            WHERE {where_master} AND u.deleted_at IS NULL
            LIMIT 1;
            """,
            (master_param,),
        )
        if master_row:
            return master_row

    # Lookup in platform_users (directly for scope=='platform' OR unified HQ fallback for scope=='master')
    where_plat = "id = %s::uuid" if is_id else "LOWER(email) = %s"
    plat_param = ident if is_id else ident_lower
    plat_row = await exec_one(
        f"""
        SELECT id::text, email, full_name, phone, status, is_platform_owner,
               all_institutes_scope, department, designation,
               mfa_enabled, mfa_secret_enc, mfa_backup_codes
        FROM public.platform_users
        WHERE {where_plat} AND deleted_at IS NULL
        LIMIT 1;
        """,
        (plat_param,),
    )
    if not plat_row:
        return None
    if scope == "master":
        from app.services.domain_service import _is_partner_scoped_marker
        is_hq = bool(plat_row.get("is_platform_owner") or plat_row.get("all_institutes_scope"))
        if not is_hq or _is_partner_scoped_marker(plat_row.get("department"), plat_row.get("designation")):
            return None
        plat_row["_source_table"] = "platform_users"
    return plat_row


async def issue_otp_challenge(
    scope: str, purpose: str, identifier: str
) -> Tuple[Dict[str, Any], str, int]:
    """Validate user, enforce hourly rate limit, store 6-digit OTP, and send email."""
    await ensure_otp_table()
    user = await resolve_otp_user(scope, identifier)
    if not user:
        raise HTTPException(status_code=404, detail="User not found")
    if str(user.get("status") or "").lower() != "active":
        raise HTTPException(
            status_code=403, detail="Account is disabled or suspended"
        )

    email = str(user["email"]).strip().lower()
    max_per_hr = max(int(getattr(settings, "OTP_RATE_LIMIT_PER_HOUR", 5) or 5), 1)
    otp_len = max(int(getattr(settings, "OTP_LENGTH", 6) or 6), 6)
    exp_mins = max(int(getattr(settings, "OTP_EXPIRATION_MINUTES", 10) or 10), 1)
    otp = f"{secrets.randbelow(10 ** otp_len):0{otp_len}d}"

    res = await call_sp(
        "fn_auth_otp_issue",
        "%s, %s, %s::UUID, %s, %s, %s::INT, %s::INT",
        (scope, purpose, user["id"], email, hash_otp_secret(otp), exp_mins, max_per_hr),
    ) or {}
    if not res.get("success"):
        raise HTTPException(
            status_code=int(res.get("status_code") or 429),
            detail=res.get("error") or f"Rate limit exceeded. Maximum {max_per_hr} OTP requests per hour.",
        )

    email_svc = get_email_service()
    sender_fn = (
        email_svc.send_login_otp_email
        if purpose == "login"
        else email_svc.send_otp_email
    )
    from app.services.email_service import smtp_scope_ctx
    token = smtp_scope_ctx.set(scope)
    try:
        sent = await asyncio.to_thread(sender_fn, email, otp, user.get("full_name"))
    finally:
        smtp_scope_ctx.reset(token)
    if not sent:
        if res.get("id"):
            await call_sp("fn_auth_otp_invalidate", "%s::UUID", (res["id"],))
        raise HTTPException(
            status_code=502,
            detail="Failed to deliver OTP email via SMTP provider. Check SMTP settings or try again.",
        )

    return user, otp, exp_mins * 60


async def verify_otp_challenge(
    scope: str,
    purpose: str,
    identifier: str,
    otp: str,
    *,
    allow_verified: bool = False,
    consume: bool = False,
) -> Dict[str, Any]:
    """Verify OTP via PostgreSQL stored procedure with DB-atomic lockout & zero plaintext persistence."""
    user = await resolve_otp_user(scope, identifier)
    if not user:
        raise HTTPException(status_code=404, detail="User not found")
    if str(user.get("status") or "").lower() != "active":
        raise HTTPException(
            status_code=403, detail="Account is disabled or suspended"
        )

    clean_otp = (otp or "").strip()
    if not clean_otp.isdigit() or len(clean_otp) != 6:
        raise HTTPException(status_code=400, detail="OTP must be a 6-digit numeric code")

    email = str(user["email"]).strip().lower()
    scopes_to_try = [scope, "platform"] if scope == "master" else [scope]
    res: Dict[str, Any] = {}
    for cand_scope in scopes_to_try:
        res = await call_sp(
            "fn_auth_otp_verify",
            "%s, %s, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN",
            (cand_scope, purpose, email, hash_otp_secret(clean_otp), clean_otp, bool(allow_verified), bool(consume)),
        ) or {}
        if res.get("success") or res.get("reason") != "not_found":
            break
    if not res.get("success"):
        status_code = int(res.get("status_code") or 400)
        if status_code == 404:
            status_code = 400
        raise HTTPException(
            status_code=status_code,
            detail=res.get("error") or "The 6-digit OTP code entered is incorrect. Please check your email and try again.",
        )
    return user


async def apply_otp_password_reset(
    scope: str, identifier: str, otp: str, new_password: str
) -> Dict[str, Any]:
    """Validate complexity + OTP, update master/GoTrue password, consume OTP, and notify user."""
    validate_password_complexity(new_password)
    user = await verify_otp_challenge(
        scope,
        "password_reset",
        identifier,
        otp,
        allow_verified=True,
        consume=True,
    )
    email = str(user["email"]).strip().lower()
    full_name = user.get("full_name") or ""

    # Sync local master_users & central_identities crypt hash if user belongs to them
    await exec_sql(
        """
        UPDATE public.master_users
        SET password_hash = crypt(%s, gen_salt('bf')), updated_at = NOW()
        WHERE LOWER(email) = %s AND deleted_at IS NULL;
        UPDATE public.central_identities
        SET password_hash = crypt(%s, gen_salt('bf')), updated_at = NOW()
        WHERE LOWER(email) = %s AND deleted_at IS NULL;
        """,
        (new_password, email, new_password, email),
        fetch=False,
    )

    # If HQ platform user did not yet have a master_users row, provision/sync it now so /login works immediately
    if user.get("_source_table") == "platform_users" or scope == "platform":
        try:
            from app.platform.users_roles import _sync_platform_user_to_master_and_central
            role_rows = await exec_sql(
                """
                SELECT r.code
                FROM public.platform_user_roles ur
                JOIN public.platform_roles r ON r.id = ur.role_id
                WHERE ur.platform_user_id = %s::uuid AND COALESCE(ur.is_active, TRUE) = TRUE;
                """,
                (user["id"],),
            ) or []
            r_codes = [str(r["code"]) for r in role_rows if r.get("code")]
            if user.get("is_platform_owner") and "PLATFORM_OWNER" not in r_codes:
                r_codes.append("PLATFORM_OWNER")
            await _sync_platform_user_to_master_and_central(
                user_id=str(user["id"]),
                email=email,
                full_name=full_name,
                phone=user.get("phone"),
                department=user.get("department"),
                designation=user.get("designation"),
                status=user.get("status"),
                role_codes=r_codes,
                all_institutes_scope=bool(user.get("all_institutes_scope", True) or user.get("is_platform_owner")),
                raw_password=new_password,
            )
        except Exception as sync_exc:
            logger.debug("master_users sync skipped during password reset for %s: %s", email, sync_exc)

    # Sync Supabase GoTrue password for both master & platform sign-in
    auth_row = await exec_one(
        "SELECT id::text FROM auth.users WHERE LOWER(email) = %s AND deleted_at IS NULL LIMIT 1;",
        (email,),
    )
    gotrue_uid = (auth_row or {}).get("id") or user.get("auth_user_id") or (user["id"] if scope == "platform" else None)

    if gotrue_uid:
        ok = await gotrue_update_password(str(gotrue_uid), new_password)
        if not ok and os.environ.get("TESTING") != "1":
            raise HTTPException(
                status_code=502,
                detail="Failed to synchronize new password with authentication service",
            )
    elif os.environ.get("TESTING") != "1":
        await ensure_gotrue_user(email=email, password=new_password, full_name=full_name)

    try:
        email_svc = get_email_service()
        await asyncio.to_thread(email_svc.send_password_reset_confirmation, email, full_name)
    except Exception as exc:
        logger.warning("Confirmation email failed for %s: %s", email, exc)

    return user
