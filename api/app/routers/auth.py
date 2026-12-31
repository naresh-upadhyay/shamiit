"""
Company Owner & Staff Authentication, TOTP MFA Verification, Session Management & Partner Invitation Activation.
"""
from __future__ import annotations

import asyncio
import hashlib
import html as _html_mod
import json
import logging
import os
import secrets
from datetime import datetime, timedelta, timezone
from typing import Optional

logger = logging.getLogger(__name__)

from urllib.parse import quote, urlencode, urlparse
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import RedirectResponse
from pydantic import BaseModel

from app.config import settings
from app.core.security import (
    create_access_token,
    decode_token,
    generate_totp_secret,
    get_current_user,
    load_user_permissions,
    record_audit_log,
    verify_totp,
)
from app.services.db_pool import call_sp, exec_one, exec_sql
from app.services.otp_auth_service import (
    apply_otp_password_reset,
    issue_otp_challenge,
    verify_otp_challenge,
)
from app.services.supabase_service import ensure_gotrue_user, gotrue_sign_in

router = APIRouter(prefix="/api/auth", tags=["Authentication"])


class LoginRequest(BaseModel):
    email: str
    password: str
    totp_code: Optional[str] = None


class MfaVerifyRequest(BaseModel):
    mfa_token: str
    code: str


class MfaConfirmRequest(BaseModel):
    secret: Optional[str] = None
    code: str


class MfaDisableRequest(BaseModel):
    password: Optional[str] = None
    code: Optional[str] = None


class PartnerAcceptInviteRequest(BaseModel):
    token: str
    owner_name: Optional[str] = None
    owner_phone: Optional[str] = None
    primary_domain: Optional[str] = None
    password: Optional[str] = None


class PartnerResendInviteRequest(BaseModel):
    email: Optional[str] = None
    token: Optional[str] = None


class MasterSendOtpRequest(BaseModel):
    identifier: str
    user_name: Optional[str] = None


class MasterVerifyOtpRequest(BaseModel):
    identifier: str
    otp: str


class MasterResetPasswordRequest(BaseModel):
    identifier: str
    otp: str
    new_password: str


class MasterVerifyLoginOtpRequest(BaseModel):
    identifier: str
    otp: str
    role: Optional[str] = None


class GoogleOAuthExchangeRequest(BaseModel):
    access_token: Optional[str] = None
    id_token: Optional[str] = None
    oauth_ticket: Optional[str] = None
    code_verifier: Optional[str] = None


def _client_ip(request: Request) -> str:
    from app.middleware.ddos_shield import get_true_client_ip
    return get_true_client_ip(request)


async def _issue_session_response(user_row: dict, request: Request, supabase_session: Optional[dict] = None) -> dict:
    expires_at = datetime.now(timezone.utc) + timedelta(
        minutes=settings.JWT_EXPIRY_MINUTES
    )
    sess = await exec_one(
        """
        INSERT INTO public.master_sessions (user_id, user_agent, ip_address, expires_at)
        VALUES (%s::uuid, %s, %s, %s)
        RETURNING id::text;
        """,
        (
            user_row["id"],
            (request.headers.get("user-agent") or "")[:250],
            _client_ip(request),
            expires_at,
        ),
    )
    await exec_sql(
        """
        UPDATE public.master_users
        SET last_login_at = NOW(), last_login_ip = %s
        WHERE id = %s::uuid;
        """,
        (_client_ip(request), user_row["id"]),
        fetch=False,
    )
    resolved_rbac = await call_sp(
        "fn_platform_resolve_user_permissions",
        "%s::UUID, %s, %s::UUID, %s::BOOLEAN",
        (user_row["id"], user_row.get("email"), user_row.get("role_id"), bool(user_row.get("is_company_owner"))),
    )
    if isinstance(resolved_rbac, dict) and isinstance(resolved_rbac.get("permissions"), list):
        perms = {str(p) for p in resolved_rbac["permissions"] if p}
    else:
        perms = await load_user_permissions(
            user_row["id"],
            user_row.get("role_id"),
            bool(user_row.get("is_company_owner")),
            email=user_row.get("email"),
        )
    eff_rbac = (resolved_rbac or {}).get("effective_rbac") if isinstance(resolved_rbac, dict) else None
    denied_perms = (eff_rbac or {}).get("denied_keys") or [] if isinstance(eff_rbac, dict) else []
    screens_list = (eff_rbac or {}).get("screens") or [] if isinstance(eff_rbac, dict) else []
    tabs_list = (eff_rbac or {}).get("tabs") or [] if isinstance(eff_rbac, dict) else []
    features_list = (eff_rbac or {}).get("features") or [] if isinstance(eff_rbac, dict) else []
    routes_list = (eff_rbac or {}).get("routes") or [] if isinstance(eff_rbac, dict) else []
    crud_map = (eff_rbac or {}).get("crud") or {} if isinstance(eff_rbac, dict) else {}
    platform_uid = (resolved_rbac or {}).get("platform_user_id") if isinstance(resolved_rbac, dict) else None
    platform_role_code = (resolved_rbac or {}).get("platform_role_code") if isinstance(resolved_rbac, dict) else None
    auth_uid_row = await exec_one(
        """
        SELECT COALESCE(u.auth_user_id, au.id, pu.id)::text AS auth_uid
        FROM public.master_users u
        LEFT JOIN auth.users au ON LOWER(au.email) = LOWER(u.email) AND au.deleted_at IS NULL
        LEFT JOIN public.platform_users pu ON LOWER(pu.email) = LOWER(u.email)
        WHERE u.id = %s::uuid
        LIMIT 1;
        """,
        (user_row["id"],),
    )
    auth_uid = (auth_uid_row or {}).get("auth_uid") or user_row["id"]
    is_owner = bool(user_row.get("is_company_owner")) or bool(
        isinstance(eff_rbac, dict) and eff_rbac.get("is_system_root")
    )
    from app.services.db_pool import get_dynamic_hq_institute_id
    role_code = "super_admin" if is_owner else (user_row.get("role_code") or platform_role_code or "admin").lower()
    hq_institute_id = await get_dynamic_hq_institute_id()

    token = create_access_token(
        {
            "sub": user_row["id"],
            "auth_user_id": auth_uid,
            "sid": sess["id"],
            "jti": sess["id"],
            "email": user_row["email"],
            "institute_id": hq_institute_id,
            "role": role_code,
            "is_company_owner": is_owner,
            "is_platform_owner": is_owner,
        }
    )
    # Mirror active session in platform_admin_sessions for parity with /api/platform/* audit/sessions
    try:
        await exec_sql(
            """
            INSERT INTO public.platform_admin_sessions (platform_user_id, token_jti, ip_address, user_agent, mfa_verified, is_active, expires_at)
            SELECT pu.id, %s, %s, %s, TRUE, TRUE, %s
            FROM public.platform_users pu
            WHERE pu.id = %s::uuid OR LOWER(pu.email) = LOWER(%s)
            ON CONFLICT (token_jti) DO NOTHING;
            """,
            (
                sess["id"],
                _client_ip(request),
                (request.headers.get("user-agent") or "")[:250],
                expires_at,
                auth_uid,
                user_row["email"],
            ),
            fetch=False,
        )
    except Exception as mirror_exc:
        import logging
        logging.getLogger(__name__).warning("platform_admin_sessions mirror insert failed: %s", mirror_exc)

    await record_audit_log(
        actor_id=user_row["id"],
        actor_email=user_row["email"],
        action="login_success",
        resource_type="session",
        resource_id=sess["id"],
        ip_address=_client_ip(request),
    )
    clean_user = {
        k: v
        for k, v in user_row.items()
        if k not in ("password_hash", "mfa_secret", "mfa_backup_codes")
    }
    clean_user["auth_user_id"] = auth_uid
    clean_user["institute_id"] = hq_institute_id
    clean_user["role"] = role_code
    clean_user["is_company_owner"] = is_owner
    clean_user["is_platform_owner"] = is_owner
    clean_user["is_platform_user"] = True
    if platform_uid:
        clean_user["platform_user_id"] = platform_uid
    if platform_role_code:
        clean_user["platform_role_code"] = platform_role_code
    clean_user["session_id"] = sess["id"]
    clean_user["permissions"] = sorted(perms)
    clean_user["denied_permissions"] = denied_perms
    clean_user["screens"] = screens_list
    clean_user["tabs"] = tabs_list
    clean_user["features"] = features_list
    clean_user["routes"] = routes_list
    clean_user["crud"] = crud_map
    if isinstance(eff_rbac, dict):
        clean_user["effective_rbac"] = eff_rbac
    return {
        "success": True,
        "access_token": token,
        "token": token,
        "token_type": "bearer",
        "user": clean_user,
        "data": {
            "token": token,
            "access_token": token,
            "session_id": sess["id"],
            "user": clean_user,
            "permissions": sorted(perms),
            "denied_permissions": denied_perms,
            "screens": screens_list,
            "tabs": tabs_list,
            "features": features_list,
            "routes": routes_list,
            "crud": crud_map,
            "effective_rbac": eff_rbac,
            "is_company_owner": is_owner,
            "is_platform_owner": is_owner,
            "is_platform_user": True,
            "institute_id": hq_institute_id,
            "auth_provider": "supabase_gotrue",
            "supabase_access_token": (supabase_session or {}).get("access_token"),
        },
    }


_MASTER_USER_SELECT_SQL = """
    SELECT u.id::text, u.employee_code, u.email, u.password_hash, u.full_name, u.phone,
           u.avatar_url, u.department, u.designation, u.role_id::text, u.is_company_owner,
           u.status, u.mfa_enabled, u.mfa_secret, u.mfa_backup_codes, u.auth_user_id::text,
           u.bio, u.timezone, u.language, u.preferred_theme, u.preferred_primary_color,
           COALESCE(u.preferred_zoom_scale, 1.00)::float8 AS preferred_zoom_scale,
           COALESCE(u.preferred_hide_horizontal_scrollbar, FALSE) AS preferred_hide_horizontal_scrollbar,
           r.name AS role_name, r.code AS role_code
    FROM public.master_users u
    LEFT JOIN public.master_roles r ON r.id = u.role_id
    WHERE LOWER(TRIM(u.email)) = %s AND u.deleted_at IS NULL;
"""


async def _fetch_hq_platform_user(email: str) -> Optional[dict]:
    from app.services.domain_service import _is_partner_scoped_marker
    clean_email = (email or "").strip().lower()
    if not clean_email:
        return None
    pu = await exec_one(
        """
        SELECT id::text, email, full_name, phone, department, designation, status,
               is_platform_owner, all_institutes_scope
        FROM public.platform_users
        WHERE LOWER(TRIM(email)) = %s AND deleted_at IS NULL
        LIMIT 1;
        """,
        (clean_email,),
    )
    if not pu or str(pu.get("status") or "").lower() != "active":
        return None
    if not (pu.get("is_platform_owner") or pu.get("all_institutes_scope")):
        return None
    if _is_partner_scoped_marker(pu.get("department"), pu.get("designation")):
        return None
    return pu


async def _fetch_hq_central_user(email: str) -> Optional[dict]:
    clean_email = (email or "").strip().lower()
    if not clean_email:
        return None
    return await exec_one(
        """
        SELECT i.auth_user_id::text AS id, i.email, i.full_name, i.phone,
               'Executive'::text AS department,
               COALESCE(NULLIF(m.role_code, ''), 'Company Staff') AS designation,
               i.status,
               (UPPER(COALESCE(m.role_code, '')) IN ('COMPANY_OWNER', 'PLATFORM_OWNER', 'SUPER_ADMIN')) AS is_platform_owner,
               TRUE AS all_institutes_scope,
               m.role_code AS central_role_code
        FROM public.central_identity_memberships m
        JOIN public.central_identities i ON i.id = m.identity_id AND i.deleted_at IS NULL
        JOIN public.central_organizations o ON o.id = m.org_id AND o.deleted_at IS NULL
        WHERE LOWER(TRIM(i.email)) = %s
          AND LOWER(COALESCE(i.status, 'active')) = 'active'
          AND LOWER(COALESCE(m.status, 'active')) = 'active'
          AND o.org_type = 'COMPANY_HQ'
        ORDER BY m.is_primary DESC, m.created_at ASC
        LIMIT 1;
        """,
        (clean_email,),
    )


async def _sync_hq_platform_user_to_master(pu: dict, raw_password: Optional[str] = None) -> Optional[dict]:
    from app.platform.users_roles import _sync_platform_user_to_master_and_central
    role_rows = await exec_sql(
        """
        SELECT r.code
        FROM public.platform_user_roles ur
        JOIN public.platform_roles r ON r.id = ur.role_id
        WHERE ur.platform_user_id = %s::uuid AND COALESCE(ur.is_active, TRUE) = TRUE;
        """,
        (pu["id"],),
    ) or []
    r_codes = [str(r["code"]) for r in role_rows if r.get("code")]
    if pu.get("central_role_code"):
        r_codes.append(str(pu["central_role_code"]))
    if pu.get("is_platform_owner") and "PLATFORM_OWNER" not in r_codes:
        r_codes.append("PLATFORM_OWNER")
    email = str(pu["email"]).strip().lower()
    await _sync_platform_user_to_master_and_central(
        user_id=str(pu["id"]),
        email=email,
        full_name=str(pu.get("full_name") or ""),
        phone=pu.get("phone"),
        department=pu.get("department"),
        designation=pu.get("designation"),
        status=pu.get("status"),
        role_codes=r_codes,
        all_institutes_scope=True,
        raw_password=raw_password,
    )
    return await exec_one(_MASTER_USER_SELECT_SQL, (email,))


@router.post("/login")
async def login(body: LoginRequest, request: Request):
    email = body.email.strip().lower()
    row = await exec_one(_MASTER_USER_SELECT_SQL, (email,))
    if not row:
        # Unified HQ fallback: allow active HQ platform_users created in Platform Console to sign in at /login
        pu = await _fetch_hq_platform_user(email)
        if pu:
            from app.services.domain_service import assert_master_hq_portal_access
            await assert_master_hq_portal_access(request, email=email, platform_identity=pu)
            supabase_session_chk = await gotrue_sign_in(email, body.password)
            if supabase_session_chk:
                try:
                    row = await _sync_hq_platform_user_to_master(pu, raw_password=body.password)
                except Exception:
                    row = None
    if not row:
        await exec_sql(
            "INSERT INTO public.master_login_history (email, success, ip_address, user_agent, failure_reason) VALUES (%s, FALSE, %s, %s, %s);",
            (email, _client_ip(request), (request.headers.get("user-agent") or "")[:200], "user_not_found"),
            fetch=False,
        )
        raise HTTPException(status_code=401, detail="Invalid email or password")

    if row["status"] != "active":
        raise HTTPException(status_code=403, detail="Account is suspended or inactive")

    from app.services.domain_service import assert_master_hq_portal_access
    await assert_master_hq_portal_access(request, email=email, master_row=row)

    # 1. Authenticate against Supabase GoTrue Auth (auto-provisioning GoTrue identity on first login if matched in pgcrypto)
    supabase_session = await gotrue_sign_in(email, body.password)
    if not supabase_session:
        pwd_ok = await exec_one(
            "SELECT (password_hash = crypt(%s, password_hash)) AS ok FROM public.master_users WHERE id = %s::uuid;",
            (body.password, row["id"]),
        )
        if not pwd_ok or not pwd_ok["ok"]:
            await exec_sql(
                "INSERT INTO public.master_login_history (user_id, email, success, ip_address, user_agent, failure_reason) VALUES (%s::uuid, %s, FALSE, %s, %s, %s);",
                (row["id"], email, _client_ip(request), (request.headers.get("user-agent") or "")[:200], "bad_password"),
                fetch=False,
            )
            raise HTTPException(status_code=401, detail="Invalid email or password")
        await ensure_gotrue_user(email=email, password=body.password, full_name=row.get("full_name") or "")
        supabase_session = await gotrue_sign_in(email, body.password)
        if not supabase_session and os.environ.get("TESTING") != "1":
            raise HTTPException(status_code=502, detail="Supabase Auth (GoTrue) verification failed")

    from app.services.mfa_sync_service import (
        resolve_effective_mfa_state,
        verify_effective_mfa_code,
    )
    mfa_state = await resolve_effective_mfa_state(email)
    if mfa_state.get("enabled"):
        if not body.totp_code:
            mfa_token = create_access_token(
                {"sub": row["id"], "email": email, "mfa_pending": True},
                expires_minutes=10,
            )
            return {
                "success": True,
                "mfa_required": True,
                "mfa_token": mfa_token,
                "data": {"mfa_required": True, "mfa_token": mfa_token, "email": email},
            }
        mfa_kind = await verify_effective_mfa_code(email, body.totp_code)
        if not mfa_kind:
            raise HTTPException(status_code=401, detail="Invalid 6-digit authenticator or backup code")

    await exec_sql(
        "INSERT INTO public.master_login_history (user_id, email, success, ip_address, user_agent) VALUES (%s::uuid, %s, TRUE, %s, %s);",
        (row["id"], email, _client_ip(request), (request.headers.get("user-agent") or "")[:200]),
        fetch=False,
    )
    return await _issue_session_response(row, request, supabase_session=supabase_session)


@router.post("/mfa-verify")
async def mfa_verify(body: MfaVerifyRequest, request: Request):
    claims = decode_token(body.mfa_token)
    if not claims.get("mfa_pending") or not claims.get("sub"):
        raise HTTPException(status_code=401, detail="Invalid MFA challenge token")

    row = await exec_one(
        """
        SELECT u.id::text, u.employee_code, u.email, u.full_name, u.phone, u.avatar_url,
               u.department, u.designation, u.role_id::text, u.is_company_owner, u.status,
               u.mfa_enabled, u.mfa_secret, u.mfa_backup_codes,
               u.preferred_theme, u.preferred_primary_color,
               COALESCE(u.preferred_zoom_scale, 1.00)::float8 AS preferred_zoom_scale,
               COALESCE(u.preferred_hide_horizontal_scrollbar, FALSE) AS preferred_hide_horizontal_scrollbar,
               r.name AS role_name, r.code AS role_code
        FROM public.master_users u
        LEFT JOIN public.master_roles r ON r.id = u.role_id
        WHERE u.id = %s::uuid AND u.deleted_at IS NULL;
        """,
        (claims["sub"],),
    )
    if not row:
        raise HTTPException(status_code=401, detail="User not found")
    if str(row.get("status") or "").lower() != "active":
        raise HTTPException(status_code=403, detail="Account is suspended or inactive")

    from app.services.domain_service import assert_master_hq_portal_access
    await assert_master_hq_portal_access(request, email=row["email"], master_row=row)

    from app.services.mfa_sync_service import consume_single_use_mfa_token, verify_effective_mfa_code
    code = body.code.strip()
    mfa_kind = await verify_effective_mfa_code(row["email"], code)
    if not mfa_kind:
        # Backward compat fallback if caller only has local row secret
        if row.get("mfa_secret") and verify_totp(str(row["mfa_secret"]), code):
            mfa_kind = "totp"
        else:
            backups = list(row.get("mfa_backup_codes") or [])
            if code.upper() in [str(b).strip().upper() for b in backups]:
                norm = [str(b).strip().upper() for b in backups]
                norm.remove(code.upper())
                await exec_sql(
                    "UPDATE public.master_users SET mfa_backup_codes = %s::jsonb WHERE id = %s::uuid;",
                    (json.dumps(norm), row["id"]),
                    fetch=False,
                )
                mfa_kind = "backup"
    if not mfa_kind:
        raise HTTPException(status_code=401, detail="Invalid authenticator or backup code")
    consume_single_use_mfa_token(body.mfa_token, claims.get("exp"))
    await exec_sql(
        "INSERT INTO public.master_login_history (user_id, email, success, ip_address, user_agent) VALUES (%s::uuid, %s, TRUE, %s, %s);",
        (row["id"], row["email"], _client_ip(request), (request.headers.get("user-agent") or "")[:200]),
        fetch=False,
    )
    return await _issue_session_response(row, request)


@router.get("/me")
async def get_me(user: dict = Depends(get_current_user)):
    return {"success": True, "data": user}


@router.post("/refresh")
async def refresh_session(request: Request, user: dict = Depends(get_current_user)):
    """Rotate/extend an active verified master session without requiring password re-entry."""
    expires_at = datetime.now(timezone.utc) + timedelta(minutes=settings.JWT_EXPIRY_MINUTES)
    sid = user.get("session_id")
    if sid:
        await exec_sql(
            "UPDATE public.master_sessions SET expires_at = %s, last_seen_at = NOW() WHERE id = %s::uuid AND is_revoked = FALSE;",
            (expires_at, sid),
            fetch=False,
        )
        try:
            await exec_sql(
                "UPDATE public.platform_admin_sessions SET expires_at = %s WHERE token_jti = %s AND is_active = TRUE;",
                (expires_at, str(sid)),
                fetch=False,
            )
        except Exception:
            pass
    from app.services.db_pool import get_dynamic_hq_institute_id
    inst_claim = user.get("institute_id") or (await get_dynamic_hq_institute_id() if (user.get("is_company_owner") or user.get("is_platform_owner")) else None)
    token = create_access_token(
        {
            "sub": user["id"],
            "auth_user_id": user.get("auth_user_id") or user["id"],
            "sid": sid,
            "jti": sid,
            "email": user["email"],
            "institute_id": inst_claim,
            "role": user.get("role") or "admin",
            "is_company_owner": bool(user.get("is_company_owner")),
            "is_platform_owner": bool(user.get("is_platform_owner")),
        }
    )
    return {
        "success": True,
        "access_token": token,
        "token": token,
        "token_type": "bearer",
        "expires_at": expires_at.isoformat(),
        "data": {"token": token, "access_token": token, "expires_at": expires_at.isoformat(), "user": user},
    }


@router.post("/logout")
async def logout(request: Request, user: dict = Depends(get_current_user)):
    await exec_sql(
        "UPDATE public.master_sessions SET is_revoked = TRUE WHERE id = %s::uuid;",
        (user["session_id"],),
        fetch=False,
    )
    try:
        await exec_sql(
            "UPDATE public.platform_admin_sessions SET is_active = FALSE, revoked_at = NOW(), revoke_reason = 'logout' WHERE token_jti = %s;",
            (user["session_id"],),
            fetch=False,
        )
    except Exception as revoke_exc:
        import logging
        logging.getLogger(__name__).warning("platform_admin_sessions revoke failed: %s", revoke_exc)
    try:
        from app.middleware.jwt_cache import invalidate_cached_token
        auth_hdr = request.headers.get("Authorization") or ""
        if auth_hdr.startswith("Bearer "):
            await invalidate_cached_token(auth_hdr[7:].strip())
    except Exception:
        pass
    return {"success": True, "message": "Signed out cleanly"}


@router.get("/sessions")
async def list_sessions(user: dict = Depends(get_current_user)):
    rows = await exec_sql(
        """
        SELECT id::text, user_agent, ip_address, is_revoked, expires_at, last_seen_at, created_at
        FROM public.master_sessions
        WHERE user_id = %s::uuid AND is_revoked = FALSE AND expires_at > NOW()
        ORDER BY last_seen_at DESC;
        """,
        (user["id"],),
    )
    return {"success": True, "data": rows}


@router.delete("/sessions/{session_id}")
async def revoke_session(session_id: str, user: dict = Depends(get_current_user)):
    await exec_sql(
        "UPDATE public.master_sessions SET is_revoked = TRUE WHERE id = %s::uuid AND user_id = %s::uuid;",
        (session_id, user["id"]),
        fetch=False,
    )
    return {"success": True, "message": "Session revoked"}


@router.post("/mfa/setup")
async def setup_mfa(user: dict = Depends(get_current_user)):
    secret = generate_totp_secret()
    await exec_sql(
        "UPDATE public.master_users SET mfa_secret = %s, mfa_enabled = FALSE, updated_at = NOW() WHERE id = %s::uuid;",
        (secret, user["id"]),
        fetch=False,
    )
    uri = f"otpauth://totp/SHAMIIT%20Master:{user['email']}?secret={secret}&issuer=SHAMIIT%20Master"
    return {"success": True, "data": {"secret": secret, "otpauth_uri": uri}}


@router.post("/mfa/confirm")
async def confirm_mfa(body: MfaConfirmRequest, user: dict = Depends(get_current_user)):
    row = await exec_one(
        "SELECT mfa_secret FROM public.master_users WHERE id = %s::uuid;",
        (user["id"],),
    )
    server_secret = (row or {}).get("mfa_secret")
    if not server_secret:
        raise HTTPException(status_code=400, detail="MFA setup has not been initiated on the server")
    if body.secret and body.secret.strip() != str(server_secret):
        raise HTTPException(status_code=400, detail="Submitted MFA secret does not match pending setup")
    if not verify_totp(str(server_secret), body.code):
        raise HTTPException(status_code=400, detail="Verification code did not match secret")
    backups = [secrets.token_hex(4).upper() for _ in range(6)]
    await exec_sql(
        """
        UPDATE public.master_users
        SET mfa_enabled = TRUE, mfa_secret = %s, mfa_backup_codes = %s::jsonb, updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (server_secret, json.dumps(backups), user["id"]),
        fetch=False,
    )
    from app.services.mfa_sync_service import sync_mfa_across_tables
    await sync_mfa_across_tables(
        user["email"],
        enabled=True,
        secret=str(server_secret),
        backup_codes=backups,
    )
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="mfa_enabled",
        resource_type="user",
        resource_id=user["id"],
    )
    return {"success": True, "data": {"backup_codes": backups}}


@router.post("/mfa/disable")
async def disable_mfa(
    user: dict = Depends(get_current_user),
    body: Optional[MfaDisableRequest] = None,
):
    row = await exec_one(
        "SELECT password_hash, mfa_enabled, mfa_secret, mfa_backup_codes FROM public.master_users WHERE id = %s::uuid;",
        (user["id"],),
    )
    if not row:
        raise HTTPException(status_code=404, detail="User not found")
    verified = False
    if body and body.password:
        chk = await exec_one(
            "SELECT (password_hash = crypt(%s, password_hash)) AS ok FROM public.master_users WHERE id = %s::uuid;",
            (body.password, user["id"]),
        )
        verified = bool(chk and chk.get("ok"))
    elif body and body.code and row.get("mfa_secret"):
        clean_code = body.code.strip()
        backups = list(row.get("mfa_backup_codes") or [])
        verified = verify_totp(str(row["mfa_secret"]), clean_code) or (clean_code in backups)
    if not verified:
        raise HTTPException(status_code=400, detail="Current password or valid TOTP/backup code is required to disable MFA")
    await exec_sql(
        "UPDATE public.master_users SET mfa_enabled = FALSE, mfa_secret = NULL, mfa_backup_codes = '[]'::jsonb, updated_at = NOW() WHERE id = %s::uuid;",
        (user["id"],),
        fetch=False,
    )
    from app.services.mfa_sync_service import sync_mfa_across_tables
    await sync_mfa_across_tables(user["email"], enabled=False)
    return {"success": True}


@router.post("/send-otp")
async def send_password_reset_otp(body: MasterSendOtpRequest):
    _, _, expires_in = await issue_otp_challenge("master", "password_reset", body.identifier)
    return {"success": True, "message": "OTP sent successfully", "expires_in": expires_in}


@router.post("/verify-otp")
async def verify_password_reset_otp(body: MasterVerifyOtpRequest):
    await verify_otp_challenge(
        "master",
        "password_reset",
        body.identifier,
        body.otp,
        allow_verified=True,
        consume=False,
    )
    return {"success": True, "message": "OTP verified successfully"}


@router.post("/reset-password")
async def reset_master_password(body: MasterResetPasswordRequest, request: Request):
    user = await apply_otp_password_reset(
        "master", body.identifier, body.otp, body.new_password
    )
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="password_reset_via_otp",
        resource_type="user",
        resource_id=user["id"],
        ip_address=_client_ip(request),
        severity="warning",
    )
    return {"success": True, "message": "Password reset successfully"}


@router.post("/send-login-otp")
async def send_master_login_otp(body: MasterSendOtpRequest, request: Request):
    from app.services.domain_service import assert_master_hq_portal_access
    await assert_master_hq_portal_access(request, email=body.identifier.strip().lower())
    _, _, expires_in = await issue_otp_challenge("master", "login", body.identifier)
    return {"success": True, "message": "Login OTP sent successfully", "expires_in": expires_in}


@router.post("/verify-login-otp")
async def verify_master_login_otp(body: MasterVerifyLoginOtpRequest, request: Request):
    from app.services.domain_service import assert_master_hq_portal_access
    await assert_master_hq_portal_access(request, email=body.identifier.strip().lower())
    row = await verify_otp_challenge(
        "master",
        "login",
        body.identifier,
        body.otp,
        allow_verified=False,
        consume=True,
    )
    if row.get("_source_table") == "platform_users":
        row = await _sync_hq_platform_user_to_master(row) or row
    await assert_master_hq_portal_access(request, email=row["email"], master_row=row)
    from app.services.mfa_sync_service import resolve_effective_mfa_state
    mfa_state = await resolve_effective_mfa_state(row["email"])
    if mfa_state.get("enabled"):
        mfa_token = create_access_token(
            {"sub": row["id"], "email": row["email"], "mfa_pending": True},
            expires_minutes=10,
        )
        return {
            "success": True,
            "mfa_required": True,
            "mfa_token": mfa_token,
            "data": {"mfa_required": True, "mfa_token": mfa_token, "email": row["email"]},
        }
    await exec_sql(
        "INSERT INTO public.master_login_history (user_id, email, success, ip_address, user_agent) VALUES (%s::uuid, %s, TRUE, %s, %s);",
        (row["id"], row["email"], _client_ip(request), (request.headers.get("user-agent") or "")[:200]),
        fetch=False,
    )
    return await _issue_session_response(row, request)


async def _lookup_unified_invite_by_token(raw_token: str) -> Optional[dict]:
    th = hashlib.sha256(raw_token.strip().encode("utf-8")).hexdigest()
    row = await exec_one(
        """
        SELECT i.id::text AS id, 'partner_invitations'::text AS source_table,
               i.email, i.full_name, i.phone, i.expires_at, i.accepted_at,
               'pending'::text AS invite_status,
               p.id::text AS partner_id, p.partner_code, p.company_name, p.plan_code,
               p.primary_domain, p.billing_cycle, p.status AS partner_status, p.deleted_at
        FROM public.partner_invitations i
        JOIN public.master_partners p ON p.id = i.partner_id
        WHERE i.token_hash = %s
        LIMIT 1;
        """,
        (th,),
    )
    if row:
        return row
    return await exec_one(
        """
        SELECT i.id::text AS id, 'institute_admin_invitations'::text AS source_table,
               i.email, i.full_name, COALESCE(i.phone, '') AS phone, i.expires_at, i.accepted_at,
               i.status AS invite_status,
               i.institute_id::text AS partner_id,
               COALESCE(p.partner_code, s.institute_code) AS partner_code,
               COALESCE(p.company_name, s.name) AS company_name,
               COALESCE(p.plan_code, 'premium') AS plan_code,
               COALESCE(p.primary_domain, s.custom_domain, '') AS primary_domain,
               COALESCE(p.billing_cycle, 'trial') AS billing_cycle,
               COALESCE(p.status, s.subscription_status, 'trial') AS partner_status,
               COALESCE(p.deleted_at, s.deleted_at) AS deleted_at
        FROM public.institute_admin_invitations i
        JOIN public.institutes s ON s.id = i.institute_id
        LEFT JOIN public.master_partners p ON p.id = i.institute_id
        WHERE i.invitation_token_hash = %s
        LIMIT 1;
        """,
        (th,),
    )


def _resolve_request_origin(request: Request) -> str:
    xf_proto = (request.headers.get("x-forwarded-proto") or "").split(",")[0].strip().lower()
    xf_host = (request.headers.get("x-forwarded-host") or "").split(",")[0].strip()
    host = xf_host or (request.headers.get("host") or "").strip()
    if not host:
        return "https://shamiit.com"
    is_local = host.startswith(("localhost", "127.0.0.1", "[::1]"))
    scheme = xf_proto if xf_proto in ("http", "https") else ("http" if is_local else "https")
    if not is_local and scheme == "http":
        # Public deployments behind Cloudflare/proxy should always use HTTPS callbacks
        scheme = "https"
    return f"{scheme}://{host}"


_ALLOWED_NATIVE_OAUTH_REDIRECTS = {
    "shamiit-master://oauth-callback",
    "shamiit-partners://oauth-callback",
    "shamiit-admin://oauth-callback",
    "edushamiit://oauth-callback",
    "shamiit-payment-bridge://oauth-callback",
    "shamiit-sms-gateway://oauth-callback",
}


def _resolve_central_oauth_callback_base(request: Request) -> str:
    """
    Canonical centralized OAuth callback origin.
    Always resolves to `https://shamiit.com` in production (or configured external
    `CENTRAL_LOGIN_URL`) so GCP Console ONLY needs a single centralized callback URI
    regardless of how many partner or institute custom domains are added dynamically.
    Localhost dev requests keep their local origin.
    """
    from app.middleware.auth import get_central_login_base_url
    req_origin = _resolve_request_origin(request)
    parsed = urlparse(req_origin)
    host_only = (parsed.hostname or "").lower()
    if host_only in ("localhost", "127.0.0.1", "::1", "testserver"):
        return req_origin
    central = get_central_login_base_url()
    c_host = (urlparse(central).hostname or "").lower()
    if not c_host or c_host in ("localhost", "127.0.0.1", "::1"):
        return "https://shamiit.com"
    return central


def _is_native_oauth_redirect(url: str) -> bool:
    cand = (url or "").strip().lower()
    return any(cand == base or cand.startswith(base + "?") for base in _ALLOWED_NATIVE_OAUTH_REDIRECTS)


def _derive_dynamic_eduapi_origin(request: Request) -> str:
    """Derive `https://eduapi.<base-domain>` dynamically from env or current request host."""
    for env_key in ("EDUSHAMIIT_BACKEND_URL", "EDUSHAMIIT_EDGE_SYNC_URL"):
        raw = (os.environ.get(env_key) or "").strip()
        if raw:
            ep = urlparse(raw if "://" in raw else f"https://{raw}")
            if ep.scheme in ("http", "https") and ep.netloc:
                return f"{ep.scheme}://{ep.netloc}".rstrip("/")

    from app.middleware.auth import get_central_login_base_url
    for candidate_url in (_resolve_request_origin(request), get_central_login_base_url()):
        ch = (urlparse(candidate_url).hostname or "").strip().lower()
        if not ch or ch in ("localhost", "127.0.0.1", "::1", "testserver") or "." not in ch:
            continue
        for pfx in ("www.", "master.", "api.", "eduapi.", "panel.", "partners.", "platform.", "edu.", "academic."):
            if ch.startswith(pfx):
                ch = ch[len(pfx):]
                break
        if "." in ch:
            return f"https://eduapi.{ch}"
    return ""


async def _validate_oauth_redirect_to(raw_url: str, request: Request) -> str:
    req_origin = _resolve_request_origin(request)
    default_target = f"{req_origin}/login"
    cand = (raw_url or "").strip()
    if not cand:
        return default_target
    if _is_native_oauth_redirect(cand):
        return cand
    parsed = urlparse(cand)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return default_target
    origin = f"{parsed.scheme}://{parsed.netloc}".lower()
    host_only = (parsed.hostname or "").lower()
    dynamic_eduapi = _derive_dynamic_eduapi_origin(request).lower()
    allowed_exact = {
        req_origin.lower(),
        "https://shamiit.com",
        "https://www.shamiit.com",
        "https://master.shamiit.com",
    }
    if dynamic_eduapi:
        allowed_exact.add(dynamic_eduapi)
    if origin in allowed_exact or host_only in ("localhost", "127.0.0.1"):
        return cand
    # 1. Check Master DB partner/institute domains (zero hardcoding for tenants)
    try:
        from app.services.domain_service import resolve_tenant_by_host
        info = await resolve_tenant_by_host(host_only)
        if info and (info.get("is_tenant_domain") or info.get("is_partner_domain")) and bool(info.get("is_active", True)):
            return cand
    except Exception:
        pass
    # 2. Check Central Identity Domain Graph (synced by EduSHAMIIT & Partner portals)
    try:
        from app.services.central_identity_service import resolve_domain_org
        c_org = await resolve_domain_org(host_only)
        if (
            c_org
            and bool(c_org.get("is_active", True))
            and str(c_org.get("org_status") or "active").lower() not in ("terminated", "cancelled", "archived", "suspended")
        ):
            return cand
    except Exception:
        pass
    # 3. Live cross-stack check to EduSHAMIIT API if newly added institute domain hasn't synced yet
    if os.environ.get("TESTING") != "1":
        try:
            import httpx as _httpx
            edu_base = _derive_dynamic_eduapi_origin(request)
            if edu_base:
                async with _httpx.AsyncClient(timeout=2.5) as _c:
                    rr = await _c.get(f"{edu_base}/api/public/tenant-by-host", params={"host": host_only})
                if rr.status_code == 200:
                    payload = (rr.json() or {}).get("data") or {}
                    if payload.get("is_tenant_domain") and bool(payload.get("is_active", True)):
                        return cand
        except Exception:
            pass
    return default_target


@router.get("/oauth/providers")
async def list_oauth_providers(request: Request):
    """Report real configured external OAuth providers (Vault-backed first, GoTrue fallback)."""
    from app.services.mfa_sync_service import resolve_google_oauth_config
    cfg = resolve_google_oauth_config()
    central_base = _resolve_central_oauth_callback_base(request)
    return {
        "success": True,
        "data": {
            "central_auth_base_url": central_base,
            "google": {
                "enabled": bool(cfg["enabled"]),
                "mode": cfg["mode"],
                "client_id": cfg["client_id"] if cfg["enabled"] else None,
                "authorize_url": cfg["authorize_url"],
                "central_auth_base_url": central_base,
                "start_url": f"{central_base}{cfg['authorize_url']}" if (cfg["enabled"] and cfg["authorize_url"]) else None,
            }
        },
    }


@router.get("/oauth/google/start")
async def google_oauth_start(
    request: Request,
    redirect_to: str = "",
    app: str = "master",
    code_challenge: str = "",
    code_challenge_method: str = "S256",
    client_state: str = "",
):
    """Initiate Google OAuth 2.0 Authorization Code flow using Vault-stored credentials."""
    from app.services.mfa_sync_service import (
        create_google_oauth_state,
        resolve_google_oauth_config,
    )
    cfg = resolve_google_oauth_config()
    if not cfg["enabled"] or cfg["mode"] != "vault_oauth2":
        if cfg["enabled"] and cfg["mode"] == "gotrue":
            target = f"/auth/v1/authorize?provider=google&redirect_to={quote(redirect_to or _resolve_request_origin(request) + '/login', safe='')}"
            return RedirectResponse(url=target, status_code=302)
        raise HTTPException(
            status_code=503,
            detail="Google Sign-In is not configured. Add GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET in Vault Secrets.",
        )

    safe_redirect = await _validate_oauth_redirect_to(redirect_to, request)
    central_cb_base = _resolve_central_oauth_callback_base(request)
    callback_url = cfg.get("redirect_uri") or f"{central_cb_base}/api/auth/oauth/google/callback"
    state_token = create_google_oauth_state(
        redirect_to=safe_redirect,
        callback_url=callback_url,
        app_code=(app or "master").strip().lower(),
        code_challenge=code_challenge,
        code_challenge_method=code_challenge_method,
        client_state=client_state,
    )
    params = urlencode({
        "client_id": cfg["client_id"],
        "redirect_uri": callback_url,
        "response_type": "code",
        "scope": "openid email profile",
        "state": state_token,
        "prompt": "select_account",
        "access_type": "online",
    })
    return RedirectResponse(
        url=f"https://accounts.google.com/o/oauth2/v2/auth?{params}",
        status_code=302,
    )


@router.get("/oauth/google/callback")
async def google_oauth_callback(
    request: Request,
    code: str = "",
    state: str = "",
    error: str = "",
):
    """Handle Google OAuth 2.0 callback, exchange code via Vault secret, and hand off signed ticket."""
    from app.services.mfa_sync_service import (
        create_google_oauth_ticket,
        exchange_google_auth_code,
        resolve_google_oauth_config,
        verify_google_oauth_state,
    )
    req_origin = _resolve_request_origin(request)
    fallback_login = f"{req_origin}/login"

    def _error_redirect(target: str, msg: str) -> RedirectResponse:
        sep = "&" if "?" in target else "?"
        return RedirectResponse(url=f"{target}{sep}oauth_error={quote(msg, safe='')}", status_code=302)

    if not state:
        return _error_redirect(fallback_login, "Missing OAuth state parameter.")
    try:
        state_data = verify_google_oauth_state(state)
    except HTTPException as exc:
        return _error_redirect(fallback_login, str(exc.detail))

    redirect_to = state_data.get("redirect_to") or fallback_login
    callback_url = state_data.get("callback_url") or f"{req_origin}/api/auth/oauth/google/callback"

    if error:
        return _error_redirect(redirect_to, f"Google sign-in cancelled or failed ({error}).")
    if not code:
        return _error_redirect(redirect_to, "Google did not return an authorization code.")

    cfg = resolve_google_oauth_config()
    if not cfg["enabled"] or not cfg.get("client_id") or not cfg.get("client_secret"):
        return _error_redirect(redirect_to, "Google OAuth credentials are missing in Vault Secrets.")

    try:
        verified = await exchange_google_auth_code(
            code=code,
            redirect_uri=callback_url,
            client_id=cfg["client_id"],
            client_secret=cfg["client_secret"],
        )
        ticket = create_google_oauth_ticket(
            verified,
            code_challenge=str(state_data.get("cc") or ""),
            code_challenge_method=str(state_data.get("ccm") or "S256"),
        )
    except HTTPException as exc:
        return _error_redirect(redirect_to, str(exc.detail))
    except Exception as exc:
        logger.exception("Unexpected Google OAuth callback failure: %s", exc)
        return _error_redirect(redirect_to, "Google sign-in verification failed. Please try again.")

    # Deliver ticket via query params for native deep links (Android/iOS/Desktop browsers
    # can drop URL fragments across intent handoff) and via fragment for web (keeps tokens
    # out of HTTP Referer headers and server logs).
    base_redirect = redirect_to.split("#", 1)[0]
    cs = str(state_data.get("cs") or "").strip()
    state_qs = f"&client_state={quote(cs, safe='')}" if cs else ""
    if _is_native_oauth_redirect(base_redirect):
        sep = "&" if "?" in base_redirect else "?"
        return RedirectResponse(
            url=f"{base_redirect}{sep}oauth_ticket={quote(ticket, safe='')}&provider=google{state_qs}",
            status_code=302,
        )
    return RedirectResponse(
        url=f"{base_redirect}#oauth_ticket={quote(ticket, safe='')}&provider=google{state_qs}",
        status_code=302,
    )


@router.post("/oauth/google/exchange")
async def google_oauth_exchange(body: GoogleOAuthExchangeRequest, request: Request):
    """
    Verify Google OAuth ticket / GoTrue token / Google id_token server-side, match & link
    existing email/password account in `master_users` by normalized email, and STRICTLY
    enforce 2FA if active.
    """
    from app.services.mfa_sync_service import (
        resolve_effective_mfa_state,
        verify_google_oauth_token,
    )
    verified = await verify_google_oauth_token(
        access_token=body.access_token,
        id_token=body.id_token,
        oauth_ticket=body.oauth_ticket,
        code_verifier=body.code_verifier,
    )
    email = str(verified["email"] or "").strip().lower()
    row = await exec_one(_MASTER_USER_SELECT_SQL, (email,))
    if not row:
        # Unified HQ fallback: allow active HQ platform_users or COMPANY_HQ central_identities
        # created in Platform Console to sign in via Google on /login.
        from app.services.domain_service import assert_master_hq_portal_access
        hq_candidate = await _fetch_hq_platform_user(email) or await _fetch_hq_central_user(email)
        if hq_candidate:
            await assert_master_hq_portal_access(
                request,
                email=email,
                platform_identity=hq_candidate if "department" in hq_candidate else None,
            )
            try:
                row = await _sync_hq_platform_user_to_master(hq_candidate)
            except Exception as sync_exc:
                logger.warning("[google_oauth_exchange] HQ sync fallback failed for %s: %s", email, sync_exc)
                row = None
    if not row:
        raise HTTPException(
            status_code=403,
            detail=f"No active company account is registered for '{email}'. Contact your administrator.",
        )
    if str(row.get("status") or "").lower() != "active":
        raise HTTPException(status_code=403, detail="Account is suspended or inactive")

    from app.services.domain_service import assert_master_hq_portal_access
    await assert_master_hq_portal_access(request, email=email, master_row=row)

    # Link auth_user_id seamlessly when signing in via Google with the same verified email
    if verified.get("auth_user_id") and not row.get("auth_user_id"):
        try:
            await exec_sql(
                "UPDATE public.master_users SET auth_user_id = %s::uuid, updated_at = NOW() WHERE id = %s::uuid;",
                (verified["auth_user_id"], row["id"]),
                fetch=False,
            )
            row["auth_user_id"] = verified["auth_user_id"]
        except Exception:
            pass

    # STRICT 2FA ENFORCEMENT: Never bypass authenticator app for Google Sign-In
    mfa_state = await resolve_effective_mfa_state(email)
    if mfa_state.get("enabled"):
        mfa_token = create_access_token(
            {"sub": row["id"], "email": email, "mfa_pending": True, "auth_provider": "google"},
            expires_minutes=10,
        )
        return {
            "success": True,
            "mfa_required": True,
            "mfa_token": mfa_token,
            "data": {"mfa_required": True, "mfa_token": mfa_token, "email": email},
        }

    await exec_sql(
        "INSERT INTO public.master_login_history (user_id, email, success, ip_address, user_agent) VALUES (%s::uuid, %s, TRUE, %s, %s);",
        (row["id"], email, _client_ip(request), (request.headers.get("user-agent") or "")[:200]),
        fetch=False,
    )
    resp = await _issue_session_response(
        row,
        request,
        supabase_session={"access_token": body.access_token} if body.access_token else None,
    )
    if isinstance(resp.get("data"), dict):
        resp["data"]["auth_provider"] = "google"
    return resp


@router.get("/activate-partner/{token}")
async def lookup_partner_invite(token: str):
    row = await _lookup_unified_invite_by_token(token)
    if not row or row.get("deleted_at") is not None:
        raise HTTPException(status_code=404, detail="Invitation token not found")
    if row["accepted_at"] is not None or str(row.get("invite_status") or "").lower() == "accepted":
        raise HTTPException(status_code=400, detail="This invitation has already been activated. Please sign in.")
    if str(row.get("invite_status") or "").lower() == "revoked":
        raise HTTPException(status_code=400, detail="This invitation token was revoked. Please request a fresh token.")
    if row["expires_at"] < datetime.now(timezone.utc):
        raise HTTPException(status_code=400, detail="Invitation token has expired. Use Resend Token to get a new one.")
    clean = {k: v for k, v in row.items() if k not in ("deleted_at", "source_table")}
    return {"success": True, "data": clean}


@router.post("/activate-partner/resend")
async def resend_partner_invite(body: PartnerResendInviteRequest):
    """Issues a fresh 72h activation token into both invitation tables and emails it to the invited partner."""
    clean_email = (body.email or "").strip().lower()
    clean_tok = (body.token or "").strip()
    if not clean_email and not clean_tok:
        raise HTTPException(status_code=400, detail="Enter your registered partner email or previous activation token.")

    target = None
    if clean_tok:
        target = await _lookup_unified_invite_by_token(clean_tok)
    if not target and clean_email and "@" in clean_email:
        target = await exec_one(
            """
            SELECT i.partner_id::text AS partner_id, i.email, i.full_name, COALESCE(i.phone, '') AS phone,
                   p.company_name
            FROM public.partner_invitations i
            JOIN public.master_partners p ON p.id = i.partner_id
            WHERE LOWER(i.email) = %s AND i.accepted_at IS NULL AND p.deleted_at IS NULL
            ORDER BY i.created_at DESC
            LIMIT 1;
            """,
            (clean_email,),
        )
        if not target:
            target = await exec_one(
                """
                SELECT i.institute_id::text AS partner_id, i.email, i.full_name, COALESCE(i.phone, '') AS phone,
                       s.name AS company_name
                FROM public.institute_admin_invitations i
                JOIN public.institutes s ON s.id = i.institute_id
                WHERE LOWER(i.email) = %s AND i.status IN ('pending', 'expired') AND s.deleted_at IS NULL
                ORDER BY i.created_at DESC
                LIMIT 1;
                """,
                (clean_email,),
            )

    if not target or target.get("deleted_at") is not None:
        return {
            "success": True,
            "message": "If a pending invitation exists for that email or token, a fresh activation token has been dispatched.",
            "data": {"email_dispatched": False},
        }

    raw_token = secrets.token_urlsafe(32)
    token_hash = hashlib.sha256(raw_token.encode("utf-8")).hexdigest()
    pid = str(target["partner_id"])
    inv_email = str(target["email"]).strip().lower()
    inv_name = str(target.get("full_name") or "Partner Admin").strip()
    inv_phone = str(target.get("phone") or "").strip()
    comp_name = str(target.get("company_name") or "SHAMIIT Partner").strip()

    await exec_sql(
        """
        UPDATE public.partner_invitations
        SET token_hash = %s, expires_at = NOW() + INTERVAL '72 hours'
        WHERE id = (
            SELECT id FROM public.partner_invitations
            WHERE partner_id = %s::uuid AND LOWER(email) = %s AND accepted_at IS NULL
            ORDER BY created_at DESC LIMIT 1
        );
        """,
        (token_hash, pid, inv_email),
        fetch=False,
    )
    updated_partner_inv = await exec_one(
        "SELECT id::text FROM public.partner_invitations WHERE token_hash = %s LIMIT 1;",
        (token_hash,),
    )
    if not updated_partner_inv:
        await exec_sql(
            """
            INSERT INTO public.partner_invitations (partner_id, email, full_name, phone, token_hash, expires_at)
            SELECT %s::uuid, %s, %s, %s, %s, NOW() + INTERVAL '72 hours'
            WHERE EXISTS (SELECT 1 FROM public.master_partners WHERE id = %s::uuid);
            """,
            (pid, inv_email, inv_name, inv_phone, token_hash, pid),
            fetch=False,
        )

    await exec_sql(
        """
        UPDATE public.institute_admin_invitations
        SET invitation_token_hash = %s, status = 'pending', expires_at = NOW() + INTERVAL '72 hours'
        WHERE institute_id = %s::uuid AND LOWER(email) = %s AND status IN ('pending', 'expired');
        """,
        (token_hash, pid, inv_email),
        fetch=False,
    )

    email_sent = False
    try:
        from app.middleware.auth import get_central_login_url
        from app.services.domain_service import ensure_partner_portal_domain
        from app.services.email_service import get_email_service
        partner_domain = await ensure_partner_portal_domain(
            partner_id=pid,
            company_name=comp_name,
        )
        portal_login = f"https://{partner_domain}/login"
        activate_url = get_central_login_url(f"/activate-partner?token={raw_token}")
        email_sent = bool(
            await asyncio.to_thread(
                get_email_service().send_email,
                to_email=inv_email,
                subject=f"Your Fresh SHAMIIT Partner Activation Token — {comp_name}",
                html_content=(
                    f"<p>Hello {_html_mod.escape(inv_name)},</p>"
                    f"<p>Here is your new 72-hour activation link for <strong>{_html_mod.escape(comp_name)}</strong>:</p>"
                    f"<p><strong>Activation Link:</strong> <a href='{activate_url}'>{activate_url}</a></p>"
                    f"<p><strong>Your Dedicated Partner Portal:</strong> <a href='{portal_login}'>{portal_login}</a></p>"
                    f"<p><strong>Activation Token:</strong> <code>{raw_token}</code></p>"
                ),
            )
        )
        if not email_sent:
            logger.error("[resend_partner_invite] EmailService returned False for %s (partner=%s)", inv_email, pid)
    except Exception as mail_exc:
        logger.error("[resend_partner_invite] Failed to send activation email to %s: %s", inv_email, mail_exc, exc_info=True)
        email_sent = False

    return {
        "success": True,
        "message": (
            "A fresh 72-hour activation token has been issued and sent to the registered email."
            if email_sent
            else "A fresh 72-hour activation token was generated, but SMTP delivery failed. Please check SMTP Vault settings and retry."
        ),
        "data": {"email_dispatched": email_sent},
    }


@router.post("/activate-partner")
async def accept_partner_invite(body: PartnerAcceptInviteRequest):
    row = await _lookup_unified_invite_by_token(body.token)
    if (
        not row
        or row.get("deleted_at") is not None
        or row["accepted_at"] is not None
        or str(row.get("invite_status") or "").lower() in ("accepted", "revoked")
        or row["expires_at"] < datetime.now(timezone.utc)
    ):
        raise HTTPException(status_code=400, detail="Invalid, accepted, or expired invitation token")

    pw = (body.password or "").strip()
    if pw:
        from app.services.otp_auth_service import validate_password_complexity
        validate_password_complexity(pw)

    clean_dom = (body.primary_domain or "").strip().lower()
    if clean_dom.startswith("https://"):
        clean_dom = clean_dom[8:]
    elif clean_dom.startswith("http://"):
        clean_dom = clean_dom[7:]
    clean_dom = clean_dom.split("/")[0].split(":")[0].strip(".")

    partner_id = str(row["partner_id"])
    inv_email = str(row.get("email") or "").strip().lower()

    await exec_sql(
        """
        UPDATE public.partner_invitations
        SET accepted_at = NOW()
        WHERE partner_id = %s::uuid AND LOWER(email) = %s AND accepted_at IS NULL;
        """,
        (partner_id, inv_email),
        fetch=False,
    )
    partner_row = await exec_one(
        """
        UPDATE public.master_partners
        SET status = 'active',
            owner_name = COALESCE(NULLIF(%s, ''), owner_name),
            owner_phone = COALESCE(NULLIF(%s, ''), owner_phone),
            primary_domain = COALESCE(NULLIF(%s, ''), primary_domain),
            updated_at = NOW()
        WHERE id = %s::uuid
        RETURNING partner_code, company_name, owner_email, owner_name, owner_phone, primary_domain, plan_code, status;
        """,
        (body.owner_name or "", body.owner_phone or "", clean_dom, partner_id),
    )
    activated_status = str((partner_row or {}).get("status") or "active")
    await exec_sql(
        """
        UPDATE public.institutes
        SET subscription_status = CASE
                WHEN LOWER(COALESCE(subscription_status, '')) IN ('pending', 'pending_activation', 'invited', 'inactive', '') THEN %s
                ELSE subscription_status
            END,
            activated_at = COALESCE(activated_at, NOW()),
            custom_domain = COALESCE(NULLIF(%s, ''), custom_domain),
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (activated_status, clean_dom, partner_id),
        fetch=False,
    )

    dom_to_bind = clean_dom or ((partner_row or {}).get("primary_domain") or "").strip().lower()
    if dom_to_bind and "." in dom_to_bind:
        vtok = f"shamiit-master-verify={secrets.token_hex(8)}"
        await exec_sql(
            """
            UPDATE public.partner_domains SET is_primary = FALSE WHERE partner_id = %s::uuid AND LOWER(domain) <> %s;
            INSERT INTO public.partner_domains (partner_id, domain, is_primary, is_active, enforce_https, verification_token)
            VALUES (%s::uuid, %s, TRUE, TRUE, TRUE, %s)
            ON CONFLICT (domain) DO UPDATE SET partner_id = EXCLUDED.partner_id, is_primary = TRUE, is_active = TRUE;
            """,
            (partner_id, dom_to_bind, partner_id, dom_to_bind, vtok),
            fetch=False,
        )
        try:
            await exec_sql(
                """
                UPDATE public.institute_domains SET is_active = TRUE, is_primary = TRUE, updated_at = NOW()
                WHERE institute_id = %s::uuid AND LOWER(domain) = %s;
                INSERT INTO public.institute_domains (institute_id, domain, portal_type, is_primary, is_active, enforce_https, verification_token)
                SELECT id, %s, 'partner', TRUE, TRUE, TRUE, %s FROM public.institutes WHERE id = %s::uuid
                ON CONFLICT DO NOTHING;
                """,
                (partner_id, dom_to_bind, dom_to_bind, vtok, partner_id),
                fetch=False,
            )
        except Exception:
            pass

    if not inv_email:
        inv_email = str((partner_row or {}).get("owner_email") or "").strip().lower()
    inv_name = (body.owner_name or row.get("full_name") or (partner_row or {}).get("owner_name") or "Partner Admin").strip()
    inv_phone = (body.owner_phone or row.get("phone") or (partner_row or {}).get("owner_phone") or "").strip()
    comp_name = str((partner_row or {}).get("company_name") or row.get("company_name") or inv_name).strip()

    from app.services.domain_service import ensure_partner_portal_domain
    dom_to_bind = await ensure_partner_portal_domain(
        partner_id=partner_id,
        company_name=comp_name,
        partner_code=str((partner_row or {}).get("partner_code") or row.get("partner_code") or ""),
        explicit_domain=dom_to_bind,
    )

    auth_uid = None
    if inv_email and len(pw) >= 8:
        auth_uid = await ensure_gotrue_user(email=inv_email, password=pw, full_name=inv_name)
        # Never provision Partner Owners into Master Company Portal tables (`master_users` or
        # `platform_users` with `PLATFORM_SUPPORT`). Partner accounts are strictly scoped to
        # their own organization via `profiles`, `central_identity_memberships` (`PARTNER`),
        # and federated Edge sync below so they can only sign in on their custom domain.
        if auth_uid:
            try:
                existing_prof = await exec_one(
                    "SELECT id::text FROM public.profiles WHERE institute_id = %s::uuid AND LOWER(TRIM(email)) = %s LIMIT 1;",
                    (partner_id, inv_email),
                )
                if existing_prof:
                    await exec_sql(
                        "UPDATE public.profiles SET full_name = %s, phone = COALESCE(NULLIF(%s, ''), phone), status = 'Active', is_verified = TRUE, email_verified = TRUE, updated_at = NOW() WHERE id = %s::uuid;",
                        (inv_name, inv_phone, existing_prof["id"]),
                        fetch=False,
                    )
                else:
                    uid_code = f"ADM-{auth_uid.replace('-', '')[:6].upper()}"
                    await exec_sql(
                        """
                        INSERT INTO public.profiles (id, institute_id, user_id, full_name, role, email, phone, status, is_verified, email_verified)
                        VALUES (%s::uuid, %s::uuid, %s, %s, 'admin', %s, %s, 'Active', TRUE, TRUE)
                        ON CONFLICT (id) DO UPDATE SET
                            full_name = EXCLUDED.full_name,
                            phone = COALESCE(NULLIF(EXCLUDED.phone, ''), public.profiles.phone),
                            status = 'Active',
                            is_verified = TRUE,
                            email_verified = TRUE;
                        """,
                        (auth_uid, partner_id, uid_code, inv_name, inv_email, inv_phone),
                        fetch=False,
                    )
            except Exception:
                pass

    # Mark institute_admin_invitations accepted as well
    await exec_sql(
        """
        UPDATE public.institute_admin_invitations
        SET status = 'accepted',
            accepted_at = NOW(),
            activated_user_id = COALESCE(%s::uuid, activated_user_id)
        WHERE institute_id = %s::uuid AND LOWER(email) = %s AND status IN ('pending', 'expired');
        """,
        (auth_uid, partner_id, inv_email),
        fetch=False,
    )

    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("platform.institutes.read", "platform.institutes.update"),
            title=f"Partner Activated: {comp_name}",
            message=f"{comp_name} ({dom_to_bind or inv_email}) completed portal activation by {inv_name}.",
            notif_type="partner_activated",
            category="Partners",
            priority="high",
            reference_id=partner_id,
            reference_type="partner",
            action_url=f"/platform/institutes/{partner_id}",
            institute_id=partner_id,
            metadata={"partner_code": (partner_row or {}).get("partner_code"), "domain": dom_to_bind},
        )
    except Exception:
        pass

    try:
        from app.services.central_identity_service import (
            ensure_central_domain,
            ensure_central_identity_membership,
            ensure_central_org,
        )
        await ensure_central_org(
            org_id=partner_id,
            name=comp_name,
            org_type="PARTNER",
            app_code="edushamiit_partners",
            parent_org_id=settings.SHAMIIT_HQ_INSTITUTE_ID,
            root_partner_id=partner_id,
            status=activated_status,
            primary_domain=dom_to_bind or "",
            owner_email=inv_email or "",
            owner_name=inv_name,
        )
        if dom_to_bind and "." in dom_to_bind:
            await ensure_central_domain(
                org_id=partner_id,
                domain=dom_to_bind,
                portal_type="partner",
                app_code="edushamiit_partners",
                is_primary=True,
                is_active=True,
            )
        if inv_email and "@" in inv_email:
            await ensure_central_identity_membership(
                email=inv_email,
                org_id=partner_id,
                role_code="platform_owner",
                portal_scope="partner",
                app_code="edushamiit_partners",
                full_name=inv_name,
                phone=inv_phone,
                auth_user_id=auth_uid,
                external_user_id=auth_uid,
                password=pw if len(pw) >= 8 else None,
                source_stack="master",
                is_primary=True,
            )
    except Exception as exc:
        logger.debug("[activate-partner] central sync skipped: %s", exc)

    if inv_email and len(pw) >= 8:
        try:
            from app.platform.institutes import _sync_partner_owner_and_federated_edge
            await _sync_partner_owner_and_federated_edge(
                institute_id=partner_id,
                old_owner_email=inv_email,
                new_owner_email=inv_email,
                owner_name=inv_name,
                owner_password=pw,
                company_name=comp_name,
                custom_domain=dom_to_bind,
                branding={},
            )
        except Exception:
            pass

    try:
        from app.services.domain_service import invalidate_domain_cache, sync_nginx_portal_map
        invalidate_domain_cache()
        await sync_nginx_portal_map()
    except Exception:
        pass

    from app.middleware.auth import get_central_login_url
    portal_url = f"https://{dom_to_bind}/login" if dom_to_bind else get_central_login_url("/login")
    domains_url = f"https://{dom_to_bind}/platform/domains" if dom_to_bind else get_central_login_url("/platform/domains")

    # Follow-up activation confirmation + custom domain setup guide
    followup_email_sent = False
    if inv_email and "@" in inv_email:
        try:
            from app.services.domain_service import get_dynamic_hosting_info
            from app.services.email_service import get_email_service
            hosting = get_dynamic_hosting_info()
            cname_target = hosting.get("cname_target") or dom_to_bind or "shamiit.com"
            server_ip = hosting.get("server_public_ip") or ""
            dns_line = (
                f"Point a <code>CNAME</code> record to <code>{cname_target}</code>"
                + (f" (or an <code>A</code> record to <code>{server_ip}</code>)" if server_ip else "")
            )
            followup_email_sent = bool(
                await asyncio.to_thread(
                    get_email_service().send_email,
                    to_email=inv_email,
                    subject=f"Partner Portal Activated & Custom Domain Setup — {comp_name}",
                    html_content=(
                        f"<p>Hello {inv_name},</p>"
                        f"<p>Your partner account for <strong>{comp_name}</strong> is now <strong>active</strong>.</p>"
                        f"<p><strong>Partner Portal Login:</strong> <a href='{portal_url}'>{portal_url}</a></p>"
                        f"<p><strong>Primary Assigned Domain:</strong> <code>{dom_to_bind or 'shamiit.com'}</code></p>"
                        f"<p><strong>Custom Domain &amp; Launch Guide:</strong></p>"
                        f"<ol>"
                        f"<li>Open <a href='{domains_url}'>Custom Domains</a> (<code>/platform/domains</code>) inside your Partner Portal to bind a custom domain or confirm SSL status.</li>"
                        f"<li>In your DNS provider, configure your custom domain: {dns_line}, then click <strong>Verify &amp; Issue SSL</strong>.</li>"
                        f"<li>Sign in at <a href='{portal_url}'>{portal_url}</a> with your email and new password to configure branding and register your first Institute.</li>"
                        f"</ol>"
                    ),
                )
            )
        except Exception as mail_exc:
            logger.debug("[activate-partner] follow-up email skipped: %s", mail_exc)

    return {
        "success": True,
        "message": "Partner account activated successfully",
        "partner_id": partner_id,
        "data": {
            "partner_id": partner_id,
            "partner_code": (partner_row or {}).get("partner_code") or row.get("partner_code"),
            "company_name": comp_name,
            "email": inv_email,
            "owner_name": inv_name,
            "primary_domain": dom_to_bind,
            "portal_login_url": portal_url,
            "domains_setup_url": domains_url,
            "followup_email_dispatched": followup_email_sent,
            "status": activated_status,
        },
    }
