"""
Company Owner & Staff Authentication, TOTP MFA Verification, Session Management & Partner Invitation Activation.
"""
from __future__ import annotations

import hashlib
import json
import os
import secrets
from datetime import datetime, timedelta, timezone
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Request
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
from app.services.db_pool import exec_one, exec_sql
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


def _client_ip(request: Request) -> str:
    fwd = request.headers.get("x-forwarded-for")
    if fwd:
        return fwd.split(",")[0].strip()
    return request.client.host if request.client else "127.0.0.1"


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
    perms = await load_user_permissions(
        user_row["id"], user_row.get("role_id"), bool(user_row.get("is_company_owner"))
    )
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
    is_owner = bool(user_row.get("is_company_owner"))
    role_code = "super_admin" if is_owner else (user_row.get("role_code") or "admin").lower()
    hq_institute_id = "00000000-0000-0000-0000-000000000001"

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
    # Mirror active session in platform_user_sessions for parity with EduSHAMIIT /api/platform/* audit/sessions
    try:
        await exec_sql(
            """
            INSERT INTO public.platform_user_sessions (platform_user_id, session_token_jti, ip_address, user_agent, expires_at)
            SELECT pu.id, %s, %s, %s, %s
            FROM public.platform_users pu
            WHERE pu.id = %s::uuid OR LOWER(pu.email) = LOWER(%s)
            ON CONFLICT DO NOTHING;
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
    except Exception:
        pass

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
    clean_user["is_platform_owner"] = is_owner
    clean_user["session_id"] = sess["id"]
    clean_user["permissions"] = sorted(perms)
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
            "is_company_owner": is_owner,
            "is_platform_owner": is_owner,
            "institute_id": hq_institute_id,
            "auth_provider": "supabase_gotrue",
            "supabase_access_token": (supabase_session or {}).get("access_token"),
        },
    }


@router.post("/login")
async def login(body: LoginRequest, request: Request):
    email = body.email.strip().lower()
    row = await exec_one(
        """
        SELECT u.id::text, u.employee_code, u.email, u.password_hash, u.full_name, u.phone,
               u.avatar_url, u.department, u.designation, u.role_id::text, u.is_company_owner,
               u.status, u.mfa_enabled, u.mfa_secret, u.mfa_backup_codes,
               u.bio, u.timezone, u.language, u.preferred_theme, u.preferred_primary_color,
               r.name AS role_name, r.code AS role_code
        FROM public.master_users u
        LEFT JOIN public.master_roles r ON r.id = u.role_id
        WHERE LOWER(u.email) = %s AND u.deleted_at IS NULL;
        """,
        (email,),
    )
    if not row:
        await exec_sql(
            "INSERT INTO public.master_login_history (email, success, ip_address, user_agent, failure_reason) VALUES (%s, FALSE, %s, %s, %s);",
            (email, _client_ip(request), (request.headers.get("user-agent") or "")[:200], "user_not_found"),
            fetch=False,
        )
        raise HTTPException(status_code=401, detail="Invalid email or password")

    if row["status"] != "active":
        raise HTTPException(status_code=403, detail="Account is suspended or inactive")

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

    if row.get("mfa_enabled") and row.get("mfa_secret"):
        if not body.totp_code:
            mfa_token = create_access_token(
                {"sub": row["id"], "mfa_pending": True}, expires_minutes=10
            )
            return {
                "success": True,
                "data": {"mfa_required": True, "mfa_token": mfa_token},
            }
        if not verify_totp(row["mfa_secret"], body.totp_code):
            raise HTTPException(status_code=401, detail="Invalid TOTP verification code")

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
               r.name AS role_name, r.code AS role_code
        FROM public.master_users u
        LEFT JOIN public.master_roles r ON r.id = u.role_id
        WHERE u.id = %s::uuid AND u.deleted_at IS NULL;
        """,
        (claims["sub"],),
    )
    if not row or not row.get("mfa_secret"):
        raise HTTPException(status_code=401, detail="MFA not configured")

    code = body.code.strip()
    backups = list(row.get("mfa_backup_codes") or [])
    if verify_totp(row["mfa_secret"], code):
        return await _issue_session_response(row, request)
    if code in backups:
        backups.remove(code)
        await exec_sql(
            "UPDATE public.master_users SET mfa_backup_codes = %s::jsonb WHERE id = %s::uuid;",
            (json.dumps(backups), row["id"]),
            fetch=False,
        )
        return await _issue_session_response(row, request)
    raise HTTPException(status_code=401, detail="Invalid authenticator or backup code")


@router.get("/me")
async def get_me(user: dict = Depends(get_current_user)):
    return {"success": True, "data": user}


@router.post("/logout")
async def logout(request: Request, user: dict = Depends(get_current_user)):
    await exec_sql(
        "UPDATE public.master_sessions SET is_revoked = TRUE WHERE id = %s::uuid;",
        (user["session_id"],),
        fetch=False,
    )
    try:
        await exec_sql(
            "UPDATE public.platform_user_sessions SET revoked_at = NOW(), revoked_reason = 'logout' WHERE session_token_jti = %s;",
            (user["session_id"],),
            fetch=False,
        )
    except Exception:
        pass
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
        allow_verified=False,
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
async def send_master_login_otp(body: MasterSendOtpRequest):
    _, _, expires_in = await issue_otp_challenge("master", "login", body.identifier)
    return {"success": True, "message": "Login OTP sent successfully", "expires_in": expires_in}


@router.post("/verify-login-otp")
async def verify_master_login_otp(body: MasterVerifyLoginOtpRequest, request: Request):
    row = await verify_otp_challenge(
        "master",
        "login",
        body.identifier,
        body.otp,
        allow_verified=False,
        consume=True,
    )
    if row.get("mfa_enabled") and row.get("mfa_secret"):
        mfa_token = create_access_token(
            {"sub": row["id"], "mfa_pending": True}, expires_minutes=10
        )
        return {
            "success": True,
            "mfa_required": True,
            "mfa_token": mfa_token,
            "data": {"mfa_required": True, "mfa_token": mfa_token},
        }
    await exec_sql(
        "INSERT INTO public.master_login_history (user_id, email, success, ip_address, user_agent) VALUES (%s::uuid, %s, TRUE, %s, %s);",
        (row["id"], row["email"], _client_ip(request), (request.headers.get("user-agent") or "")[:200]),
        fetch=False,
    )
    return await _issue_session_response(row, request)


@router.get("/activate-partner/{token}")
async def lookup_partner_invite(token: str):
    th = hashlib.sha256(token.strip().encode()).hexdigest()
    row = await exec_one(
        """
        SELECT i.id::text, i.email, i.full_name, i.expires_at, i.accepted_at,
               p.id::text AS partner_id, p.partner_code, p.company_name, p.plan_code, p.primary_domain
        FROM public.partner_invitations i
        JOIN public.master_partners p ON p.id = i.partner_id
        WHERE i.token_hash = %s;
        """,
        (th,),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Invitation token not found")
    if row["accepted_at"] is not None:
        raise HTTPException(status_code=400, detail="Invitation already accepted")
    if row["expires_at"] < datetime.now(timezone.utc):
        raise HTTPException(status_code=400, detail="Invitation token expired")
    return {"success": True, "data": row}


@router.post("/activate-partner")
async def accept_partner_invite(body: PartnerAcceptInviteRequest):
    th = hashlib.sha256(body.token.strip().encode()).hexdigest()
    row = await exec_one(
        """
        SELECT i.id::text, i.partner_id::text, i.email, i.full_name, i.expires_at, i.accepted_at
        FROM public.partner_invitations i
        WHERE i.token_hash = %s;
        """,
        (th,),
    )
    if not row or row["accepted_at"] is not None or row["expires_at"] < datetime.now(timezone.utc):
        raise HTTPException(status_code=400, detail="Invalid or expired invitation token")

    clean_dom = (body.primary_domain or "").strip().lower()
    if clean_dom.startswith("https://"):
        clean_dom = clean_dom[8:]
    elif clean_dom.startswith("http://"):
        clean_dom = clean_dom[7:]
    clean_dom = clean_dom.split("/")[0].split(":")[0].strip(".")

    await exec_sql(
        "UPDATE public.partner_invitations SET accepted_at = NOW() WHERE id = %s::uuid;",
        (row["id"],),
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
        RETURNING owner_email, owner_name, primary_domain;
        """,
        (body.owner_name or "", body.owner_phone or "", clean_dom, row["partner_id"]),
    )
    # Register primary_domain in partner_domains + institute_domains and provision user credentials if password provided
    dom_to_bind = clean_dom or ((partner_row or {}).get("primary_domain") or "").strip().lower()
    if dom_to_bind and "." in dom_to_bind:
        vtok = f"shamiit-master-verify={secrets.token_hex(8)}"
        await exec_sql(
            """
            INSERT INTO public.partner_domains (partner_id, domain, is_primary, is_active, enforce_https, verification_token)
            VALUES (%s::uuid, %s, TRUE, TRUE, TRUE, %s)
            ON CONFLICT (domain) DO UPDATE SET partner_id = EXCLUDED.partner_id, is_primary = TRUE, is_active = TRUE;
            """,
            (row["partner_id"], dom_to_bind, vtok),
            fetch=False,
        )
        try:
            await exec_sql(
                """
                INSERT INTO public.institute_domains (institute_id, domain, portal_type, is_primary, is_active, enforce_https, verification_token)
                SELECT id, %s, 'partner', TRUE, TRUE, TRUE, %s FROM public.institutes WHERE id = %s::uuid
                ON CONFLICT DO NOTHING;
                """,
                (dom_to_bind, vtok, row["partner_id"]),
                fetch=False,
            )
        except Exception:
            pass

    inv_email = (row.get("email") or (partner_row or {}).get("owner_email") or "").strip().lower()
    inv_name = (body.owner_name or row.get("full_name") or (partner_row or {}).get("owner_name") or "Partner Admin").strip()
    if inv_email and body.password and len(body.password.strip()) >= 8:
        pw = body.password.strip()
        auth_uid = await ensure_gotrue_user(email=inv_email, password=pw, full_name=inv_name)
        await exec_sql(
            """
            INSERT INTO public.master_users (employee_code, email, password_hash, full_name, role_id, auth_user_id, status)
            VALUES (%s, %s, crypt(%s, gen_salt('bf')), %s, '10000000-0000-0000-0000-000000000002', %s::uuid, 'active')
            ON CONFLICT DO NOTHING;
            """,
            (f"PRT-{secrets.randbelow(900) + 100}", inv_email, pw, inv_name, auth_uid),
            fetch=False,
        )
        try:
            from app.platform.institutes import _sync_partner_owner_and_federated_edge

            await _sync_partner_owner_and_federated_edge(
                institute_id=str(row["partner_id"]),
                old_owner_email=inv_email,
                new_owner_email=inv_email,
                owner_name=inv_name,
                owner_password=pw,
                company_name=inv_name,
                custom_domain=dom_to_bind,
                branding={},
            )
        except Exception:
            pass
    return {"success": True, "message": "Partner activated successfully", "partner_id": row["partner_id"]}
