"""
Shared OTP & Password Reset Service for Company Master (`master_users`)
and Platform Operations (`platform_users`).
Uses `public.platform_auth_otps` to isolate OTP challenges from tenant `profiles`.
"""
from __future__ import annotations

import asyncio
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
from app.services.db_pool import exec_one, exec_sql
from app.services.email_service import get_email_service
from app.services.supabase_service import ensure_gotrue_user, gotrue_update_password

logger = logging.getLogger(__name__)

_TABLE_READY = False


async def ensure_otp_table() -> None:
    global _TABLE_READY
    if _TABLE_READY:
        return
    exists = await exec_one(
        "SELECT to_regclass('public.platform_auth_otps') IS NOT NULL AS ok;"
    )
    if exists and exists.get("ok"):
        _TABLE_READY = True
        return
    await exec_sql(
        """
        CREATE TABLE IF NOT EXISTS public.platform_auth_otps (
            id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
            scope text NOT NULL CHECK (scope = ANY (ARRAY['master'::text, 'platform'::text])),
            purpose text NOT NULL CHECK (purpose = ANY (ARRAY['password_reset'::text, 'login'::text])),
            user_id uuid NOT NULL,
            email text NOT NULL,
            otp_code text NOT NULL,
            status text DEFAULT 'pending'::text NOT NULL CHECK (status = ANY (ARRAY['pending'::text, 'verified'::text, 'used'::text])),
            expires_at timestamp with time zone NOT NULL,
            created_at timestamp with time zone DEFAULT now() NOT NULL,
            updated_at timestamp with time zone DEFAULT now() NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_platform_auth_otps_lookup
            ON public.platform_auth_otps (scope, purpose, lower(email), status, created_at DESC);
        """,
        fetch=False,
    )
    _TABLE_READY = True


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
        if is_id:
            return await exec_one(
                """
                SELECT u.id::text, u.employee_code, u.email, u.full_name, u.phone, u.avatar_url,
                       u.department, u.designation, u.role_id::text, u.is_company_owner,
                       u.status, u.mfa_enabled, u.mfa_secret, u.mfa_backup_codes,
                       u.bio, u.timezone, u.language, u.preferred_theme, u.preferred_primary_color,
                       COALESCE(u.preferred_zoom_scale, 1.00)::float8 AS preferred_zoom_scale,
                       COALESCE(u.preferred_hide_horizontal_scrollbar, FALSE) AS preferred_hide_horizontal_scrollbar,
                       u.auth_user_id::text, r.name AS role_name, r.code AS role_code
                FROM public.master_users u
                LEFT JOIN public.master_roles r ON r.id = u.role_id
                WHERE u.id = %s::uuid AND u.deleted_at IS NULL
                LIMIT 1;
                """,
                (ident,),
            )
        return await exec_one(
            """
            SELECT u.id::text, u.employee_code, u.email, u.full_name, u.phone, u.avatar_url,
                   u.department, u.designation, u.role_id::text, u.is_company_owner,
                   u.status, u.mfa_enabled, u.mfa_secret, u.mfa_backup_codes,
                   u.bio, u.timezone, u.language, u.preferred_theme, u.preferred_primary_color,
                   COALESCE(u.preferred_zoom_scale, 1.00)::float8 AS preferred_zoom_scale,
                   COALESCE(u.preferred_hide_horizontal_scrollbar, FALSE) AS preferred_hide_horizontal_scrollbar,
                   u.auth_user_id::text, r.name AS role_name, r.code AS role_code
            FROM public.master_users u
            LEFT JOIN public.master_roles r ON r.id = u.role_id
            WHERE LOWER(u.email) = %s AND u.deleted_at IS NULL
            LIMIT 1;
            """,
            (ident_lower,),
        )

    # scope == "platform"
    if is_id:
        return await exec_one(
            """
            SELECT id::text, email, full_name, phone, status, is_platform_owner,
                   mfa_enabled, mfa_secret_enc, mfa_backup_codes
            FROM public.platform_users
            WHERE id = %s::uuid AND deleted_at IS NULL
            LIMIT 1;
            """,
            (ident,),
        )
    return await exec_one(
        """
        SELECT id::text, email, full_name, phone, status, is_platform_owner,
               mfa_enabled, mfa_secret_enc, mfa_backup_codes
        FROM public.platform_users
        WHERE LOWER(email) = %s AND deleted_at IS NULL
        LIMIT 1;
        """,
        (ident_lower,),
    )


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
    rate_row = await exec_one(
        """
        SELECT COUNT(*)::int AS cnt
        FROM public.platform_auth_otps
        WHERE scope = %s
          AND LOWER(email) = %s
          AND created_at >= NOW() - INTERVAL '1 hour';
        """,
        (scope, email),
    )
    if (rate_row or {}).get("cnt", 0) >= max_per_hr:
        raise HTTPException(
            status_code=429,
            detail=f"Rate limit exceeded. Maximum {max_per_hr} OTP requests per hour.",
        )

    await exec_sql(
        """
        UPDATE public.platform_auth_otps
        SET status = 'used', updated_at = NOW()
        WHERE scope = %s AND purpose = %s AND LOWER(email) = %s AND status = 'pending';
        """,
        (scope, purpose, email),
        fetch=False,
    )

    otp_len = max(int(getattr(settings, "OTP_LENGTH", 6) or 6), 6)
    exp_mins = max(int(getattr(settings, "OTP_EXPIRATION_MINUTES", 10) or 10), 1)
    otp = f"{secrets.randbelow(10 ** otp_len):0{otp_len}d}"
    expires_at = datetime.now(timezone.utc) + timedelta(minutes=exp_mins)

    row = await exec_one(
        """
        INSERT INTO public.platform_auth_otps (scope, purpose, user_id, email, otp_code, expires_at)
        VALUES (%s, %s, %s::uuid, %s, %s, %s)
        RETURNING id::text;
        """,
        (scope, purpose, user["id"], email, otp, expires_at),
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
        if row and row.get("id"):
            await exec_sql(
                "UPDATE public.platform_auth_otps SET status = 'used', updated_at = NOW() WHERE id = %s::uuid;",
                (row["id"],),
                fetch=False,
            )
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
    """Verify OTP against stored challenges with explicit expired vs invalid diagnostics."""
    await ensure_otp_table()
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
    allowed_statuses = ("pending", "verified") if allow_verified else ("pending",)

    matched = await exec_one(
        """
        SELECT id::text, expires_at
        FROM public.platform_auth_otps
        WHERE scope = %s
          AND purpose = %s
          AND LOWER(email) = %s
          AND otp_code = %s
          AND status = ANY(%s)
          AND expires_at >= NOW()
        ORDER BY created_at DESC
        LIMIT 1;
        """,
        (scope, purpose, email, clean_otp, list(allowed_statuses)),
    )
    if not matched:
        latest = await exec_one(
            """
            SELECT id::text, expires_at
            FROM public.platform_auth_otps
            WHERE scope = %s
              AND purpose = %s
              AND LOWER(email) = %s
              AND status = ANY(%s)
            ORDER BY created_at DESC
            LIMIT 1;
            """,
            (scope, purpose, email, list(allowed_statuses)),
        )
        if latest:
            fail_cnt = None
            try:
                from app.cache.redis_client import get_redis
                rc = get_redis()
                if rc:
                    akey = f"otp_fail:{latest['id']}"
                    fail_cnt = int(await rc.incr(akey))
                    await rc.expire(akey, 900)
            except Exception:
                fail_cnt = None
            if fail_cnt is None:
                # Fail-closed in-process fallback when Redis is unavailable
                now_ts = time.time()
                mem_fails = globals().setdefault("_OTP_FAIL_FALLBACK", {})
                rec = mem_fails.get(str(latest["id"]))
                if not rec or now_ts > rec[1]:
                    rec = (1, now_ts + 900)
                else:
                    rec = (rec[0] + 1, rec[1])
                mem_fails[str(latest["id"])] = rec
                fail_cnt = rec[0]
                if len(mem_fails) > 5000:
                    stale = [k for k, v in mem_fails.items() if now_ts > v[1]]
                    for k in stale:
                        mem_fails.pop(k, None)
            if int(fail_cnt) >= 5:
                await exec_sql(
                    "UPDATE public.platform_auth_otps SET status = 'used', updated_at = NOW() WHERE id = %s::uuid;",
                    (latest["id"],),
                    fetch=False,
                )
                raise HTTPException(
                    status_code=429,
                    detail="Too many failed OTP attempts. Please request a fresh verification code.",
                )
            if latest.get("expires_at") is not None:
                exp_dt = latest["expires_at"]
                if exp_dt.tzinfo is None:
                    exp_dt = exp_dt.replace(tzinfo=timezone.utc)
                if datetime.now(timezone.utc) > exp_dt:
                    raise HTTPException(
                        status_code=400,
                        detail="This verification code has expired. Please click 'Resend OTP' to receive a fresh code.",
                    )
        raise HTTPException(
            status_code=400,
            detail="The 6-digit OTP code entered is incorrect. Please check your email and try again.",
        )

    next_status = "used" if consume else "verified"
    await exec_sql(
        "UPDATE public.platform_auth_otps SET status = %s, updated_at = NOW() WHERE id = %s::uuid;",
        (next_status, matched["id"]),
        fetch=False,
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
