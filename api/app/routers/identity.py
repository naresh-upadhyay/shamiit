"""
Centralized Identity Provider (OIDC + RS256 JWKS), Organization Hierarchy & SSO Router
======================================================================================
Endpoints:
  - GET  /api/identity/.well-known/openid-configuration
  - GET  /api/identity/.well-known/jwks.json
  - POST /api/identity/resolve-context
  - POST /api/identity/login
  - POST /api/identity/mfa/verify
  - POST /api/identity/otp/send
  - POST /api/identity/otp/verify
  - POST /api/identity/password/reset
  - POST /api/identity/switch-org
  - GET  /api/identity/userinfo
  - POST /api/identity/introspect
  - POST /api/identity/logout
  - GET/POST/PUT /api/identity/admin/*  (Master Control Plane governance)
  - GET/POST /api/internal/identity/*  (Service-to-service sync via X-Master-Sync-Secret)
"""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from pydantic import BaseModel

from app.config import settings
from app.core.security import decode_token, get_current_user, require_permission, verify_totp
from app.services.central_identity_service import (
    _issuer_url,
    create_central_access_token,
    decode_central_token,
    ensure_central_domain,
    ensure_central_identity_membership,
    ensure_central_org,
    get_jwks_payload_sync,
    list_identity_memberships,
    resolve_domain_org,
)
from app.services.db_pool import exec_one, exec_sql
from app.services.domain_service import (
    extract_request_hostname,
    is_local_or_ip_host,
    is_reserved_platform_host,
    normalize_hostname,
)
from app.services.otp_auth_service import (
    apply_otp_password_reset,
    issue_otp_challenge,
    verify_otp_challenge,
)
from app.services.supabase_service import ensure_gotrue_user, gotrue_sign_in
from app.services.webhook_outbox import enqueue_webhook_event, replay_webhook_event

router = APIRouter(tags=["Central Identity & SSO"])


def _client_ip(request: Request) -> str:
    fwd = request.headers.get("x-forwarded-for") or ""
    if fwd:
        return fwd.split(",")[0].strip()
    return request.client.host if request.client else "127.0.0.1"


def _verify_internal_secret(header_secret: Optional[str]) -> None:
    expected = (
        (os.environ.get("MASTER_SYNC_SECRET") or "").strip()
        or (getattr(settings, "MASTER_SYNC_SECRET", "") or "").strip()
        or (getattr(settings, "JWT_SECRET", "") or "").strip()
    )
    if not expected or not header_secret or not hmac.compare_digest(header_secret.strip(), expected):
        raise HTTPException(status_code=401, detail="Invalid X-Master-Sync-Secret")


class ResolveContextRequest(BaseModel):
    host: Optional[str] = None
    email: Optional[str] = None
    app_code: Optional[str] = None
    org_id: Optional[str] = None


class CentralLoginRequest(BaseModel):
    email: str
    password: str
    app_code: str = "master"
    org_id: Optional[str] = None
    host: Optional[str] = None
    totp_code: Optional[str] = None
    role: Optional[str] = None


class CentralMfaVerifyRequest(BaseModel):
    mfa_token: str
    code: str


class CentralSendOtpRequest(BaseModel):
    identifier: str
    purpose: str = "login"  # login | password_reset
    app_code: str = "master"
    host: Optional[str] = None
    user_name: Optional[str] = None


class CentralVerifyOtpRequest(BaseModel):
    identifier: str
    otp: str
    purpose: str = "login"  # login | password_reset
    app_code: str = "master"
    org_id: Optional[str] = None
    host: Optional[str] = None
    role: Optional[str] = None


class CentralResetPasswordRequest(BaseModel):
    identifier: str
    otp: str
    new_password: str


class CentralSwitchOrgRequest(BaseModel):
    org_id: str
    app_code: Optional[str] = None


class CentralOrgUpsertRequest(BaseModel):
    id: Optional[str] = None
    name: str
    code: Optional[str] = ""
    org_type: str = "EXTERNAL_CLIENT"
    app_code: str = "master"
    parent_org_id: Optional[str] = None
    primary_domain: Optional[str] = ""
    owner_email: Optional[str] = ""
    owner_name: Optional[str] = ""
    webhook_url: Optional[str] = ""
    product_api_base_url: Optional[str] = ""
    allow_shared_sms_relay: bool = False
    status: str = "active"


class InternalIdentitySyncRequest(BaseModel):
    organizations: List[Dict[str, Any]] = []
    domains: List[Dict[str, Any]] = []
    identities: List[Dict[str, Any]] = []
    deleted_org_ids: List[str] = []
    deleted_domains: List[str] = []


# ============================================================================
# 1. OIDC DISCOVERY & JWKS
# ============================================================================
@router.get("/api/identity/.well-known/openid-configuration")
@router.get("/.well-known/openid-configuration")
async def openid_configuration(request: Request):
    iss = _issuer_url(request)
    return {
        "issuer": iss,
        "jwks_uri": f"{iss}/api/identity/.well-known/jwks.json",
        "token_endpoint": f"{iss}/api/identity/login",
        "userinfo_endpoint": f"{iss}/api/identity/userinfo",
        "introspection_endpoint": f"{iss}/api/identity/introspect",
        "end_session_endpoint": f"{iss}/api/identity/logout",
        "id_token_signing_alg_values_supported": ["RS256", "HS256"],
        "subject_types_supported": ["public"],
        "claims_supported": [
            "sub", "email", "org_id", "parent_org_id", "org_type", "org_name",
            "org_domain", "institute_id", "partner_id", "app_code", "portal_scope",
            "role", "sid", "jti",
        ],
    }


@router.get("/api/identity/.well-known/jwks.json")
@router.get("/.well-known/jwks.json")
async def get_jwks():
    return get_jwks_payload_sync()


# ============================================================================
# 2. ORGANIZATION / DOMAIN CONTEXT RESOLVER
# ============================================================================
@router.post("/api/identity/resolve-context")
async def resolve_auth_context(body: ResolveContextRequest, request: Request):
    resolved_host, source = extract_request_hostname(request, explicit_host=body.host)
    is_local_or_reserved = not resolved_host or is_local_or_ip_host(resolved_host) or is_reserved_platform_host(resolved_host)

    domain_org = None
    unregistered_domain = False
    if not is_local_or_reserved:
        domain_org = await resolve_domain_org(resolved_host)
        if not domain_org:
            unregistered_domain = True

    memberships: List[Dict[str, Any]] = []
    primary_org: Optional[Dict[str, Any]] = domain_org
    email_clean = (body.email or "").strip().lower()
    if email_clean and "@" in email_clean:
        ident = await exec_one(
            "SELECT id::text, email, full_name, status FROM public.central_identities WHERE LOWER(email) = %s AND deleted_at IS NULL LIMIT 1;",
            (email_clean,),
        )
        if ident:
            memberships = await list_identity_memberships(ident["id"])
            if domain_org:
                memberships = [m for m in memberships if m["org_id"].lower() == domain_org["org_id"].lower()]
            elif body.org_id:
                primary_org = next((m for m in memberships if m["org_id"].lower() == body.org_id.strip().lower()), None) or (memberships[0] if memberships else None)
            elif body.app_code:
                primary_org = next((m for m in memberships if m["app_code"] == body.app_code), None) or (memberships[0] if memberships else None)
            elif memberships:
                primary_org = memberships[0]

    return {
        "success": True,
        "data": {
            "host": resolved_host,
            "host_source": source,
            "is_custom_domain": not is_local_or_reserved,
            "is_unregistered_domain": unregistered_domain,
            "domain_organization": domain_org,
            "primary_organization": primary_org,
            "memberships": memberships,
            "requires_org_selection": len({m["org_id"] for m in memberships}) > 1 and domain_org is None,
        },
    }


# ============================================================================
# 3. CENTRALIZED AUTHENTICATION (PASSWORD, MFA, OTP, ORG SWITCH)
# ============================================================================
async def _verify_user_secret(email: str, password: str) -> tuple[bool, Optional[dict], Optional[dict]]:
    """Verify password against GoTrue -> master_users crypt -> central_identities crypt."""
    clean_email = email.strip().lower()
    supabase_session = await gotrue_sign_in(clean_email, password)
    if supabase_session:
        return True, supabase_session, None

    mu = await exec_one(
        """
        SELECT id::text, email, full_name, status, (password_hash = crypt(%s, password_hash)) AS ok
        FROM public.master_users
        WHERE LOWER(email) = %s AND deleted_at IS NULL
        LIMIT 1;
        """,
        (password, clean_email),
    )
    if mu and mu.get("ok"):
        await ensure_gotrue_user(email=clean_email, password=password, full_name=mu.get("full_name") or "")
        supabase_session = await gotrue_sign_in(clean_email, password)
        return True, supabase_session, mu

    ci = await exec_one(
        """
        SELECT id::text, email, full_name, status,
               (password_hash IS NOT NULL AND password_hash = crypt(%s, password_hash)) AS ok
        FROM public.central_identities
        WHERE LOWER(email) = %s AND deleted_at IS NULL
        LIMIT 1;
        """,
        (password, clean_email),
    )
    if ci and ci.get("ok"):
        await ensure_gotrue_user(email=clean_email, password=password, full_name=ci.get("full_name") or "")
        supabase_session = await gotrue_sign_in(clean_email, password)
        return True, supabase_session, ci

    return False, None, None


async def _pick_membership_and_validate_domain(
    *,
    ident: Dict[str, Any],
    memberships: List[Dict[str, Any]],
    request: Request,
    explicit_host: Optional[str],
    requested_org_id: Optional[str],
    app_code: str,
    requested_role: Optional[str],
) -> tuple[Dict[str, Any], Optional[Dict[str, Any]]]:
    resolved_host, _ = extract_request_hostname(request, explicit_host=explicit_host)
    domain_org = None
    if resolved_host and not is_local_or_ip_host(resolved_host) and not is_reserved_platform_host(resolved_host):
        domain_org = await resolve_domain_org(resolved_host)
        if not domain_org:
            raise HTTPException(status_code=403, detail=f"Domain '{resolved_host}' is not linked to any active organization.")
        if not domain_org.get("is_active", True) or str(domain_org.get("org_status") or "active").lower() in ("terminated", "cancelled", "archived", "suspended"):
            raise HTTPException(status_code=403, detail=f"Organization portal '{resolved_host}' is currently disabled or suspended.")

    if not memberships:
        raise HTTPException(status_code=403, detail="No active organization membership found for this user.")

    filtered = memberships
    if domain_org:
        target_org_id = str(domain_org["org_id"]).lower()
        filtered = [m for m in memberships if str(m["org_id"]).lower() == target_org_id]
        if not filtered:
            raise HTTPException(
                status_code=403,
                detail=f"Access denied: Your account does not belong to {domain_org.get('org_name') or 'this organization'} ({resolved_host}).",
            )
    elif requested_org_id:
        target_org_id = requested_org_id.strip().lower()
        filtered = [m for m in memberships if str(m["org_id"]).lower() == target_org_id]
        if not filtered:
            raise HTTPException(status_code=403, detail="You do not belong to the requested organization.")

    if requested_role:
        rr = requested_role.strip().lower()
        role_matched = [m for m in filtered if str(m.get("role_code") or "").lower() == rr]
        if role_matched:
            filtered = role_matched

    chosen = (
        next((m for m in filtered if m.get("app_code") == app_code), None)
        or next((m for m in filtered if m.get("is_primary")), None)
        or filtered[0]
    )
    return chosen, domain_org


async def _issue_central_session(
    *,
    ident: Dict[str, Any],
    chosen: Dict[str, Any],
    memberships: List[Dict[str, Any]],
    domain_org: Optional[Dict[str, Any]],
    app_code: str,
    request: Request,
    supabase_session: Optional[dict] = None,
) -> Dict[str, Any]:
    exp_dt = datetime.now(timezone.utc) + timedelta(minutes=settings.JWT_EXPIRY_MINUTES)
    host_resolved, _ = extract_request_hostname(request)
    sess = await exec_one(
        """
        INSERT INTO public.central_sessions (
            identity_id, active_org_id, app_code, portal_scope, issued_domain, ip_address, user_agent, expires_at
        ) VALUES (%s::uuid, %s::uuid, %s, %s, %s, %s, %s, %s)
        RETURNING id::text;
        """,
        (
            ident["id"],
            chosen["org_id"],
            app_code or chosen.get("app_code") or "master",
            chosen.get("portal_scope") or "admin",
            host_resolved or chosen.get("org_domain") or "",
            _client_ip(request),
            (request.headers.get("user-agent") or "")[:250],
            exp_dt,
        ),
    )

    await exec_sql(
        "UPDATE public.central_identities SET last_login_at = NOW(), last_login_ip = %s, updated_at = NOW() WHERE id = %s::uuid;",
        (_client_ip(request), ident["id"]),
        fetch=False,
    )

    # Mirror master_sessions if logging into Company HQ master scope so Master API dependencies accept sid immediately
    master_sid = sess["id"]
    if chosen.get("portal_scope") == "master":
        mu = await exec_one(
            "SELECT id::text, is_company_owner FROM public.master_users WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL LIMIT 1;",
            (ident["email"],),
        )
        if mu:
            await exec_sql(
                """
                INSERT INTO public.master_sessions (id, user_id, user_agent, ip_address, expires_at)
                VALUES (%s::uuid, %s::uuid, %s, %s, %s)
                ON CONFLICT (id) DO NOTHING;
                """,
                (sess["id"], mu["id"], (request.headers.get("user-agent") or "")[:250], _client_ip(request), exp_dt),
                fetch=False,
            )

    role_code = str(chosen.get("role_code") or "user").lower()
    is_hq = str(chosen["org_id"]).lower() == settings.SHAMIIT_HQ_INSTITUTE_ID.lower()
    is_owner = is_hq and role_code in ("super_admin", "company_owner", "platform_owner")
    is_partner_owner = chosen.get("org_type") == "PARTNER" and role_code in ("platform_owner", "super_admin", "partner_owner", "admin")
    sub_id = chosen.get("external_user_id") or ident.get("auth_user_id") or ident["id"]

    claims = {
        "sub": str(sub_id),
        "identity_id": ident["id"],
        "auth_user_id": ident.get("auth_user_id") or str(sub_id),
        "email": ident["email"],
        "full_name": ident.get("full_name") or "",
        "org_id": chosen["org_id"],
        "parent_org_id": chosen.get("parent_org_id"),
        "org_type": chosen.get("org_type"),
        "org_name": chosen.get("org_name"),
        "org_code": chosen.get("org_code"),
        "org_domain": (domain_org or {}).get("domain") or chosen.get("org_domain") or "",
        "institute_id": chosen["org_id"],
        "partner_id": chosen.get("parent_org_id") if chosen.get("org_type") == "INSTITUTE" else (chosen["org_id"] if chosen.get("org_type") == "PARTNER" else None),
        "app_code": app_code or chosen.get("app_code") or "master",
        "portal_scope": chosen.get("portal_scope") or "admin",
        "role": role_code,
        "is_company_owner": is_owner,
        "is_platform_owner": is_owner or (is_hq and chosen.get("portal_scope") == "platform"),
        "is_partner_owner": is_partner_owner,
        "sid": master_sid,
        "jti": sess["id"],
    }

    token = create_central_access_token(claims, algorithm="RS256", request=request)
    compat_hs256_token = create_central_access_token(claims, algorithm="HS256", request=request)

    org_payload = {
        "id": chosen["org_id"],
        "org_id": chosen["org_id"],
        "name": chosen.get("org_name"),
        "code": chosen.get("org_code"),
        "org_type": chosen.get("org_type"),
        "primary_domain": chosen.get("org_domain"),
        "logo_url": chosen.get("org_logo_url"),
        "portal_scope": chosen.get("portal_scope"),
        "app_code": chosen.get("app_code"),
    }
    parent_payload = (
        {
            "id": chosen.get("parent_org_id"),
            "name": chosen.get("parent_org_name"),
            "org_type": chosen.get("parent_org_type"),
            "primary_domain": chosen.get("parent_org_domain"),
        }
        if chosen.get("parent_org_id")
        else None
    )

    user_payload = {
        "id": str(sub_id),
        "identity_id": ident["id"],
        "auth_user_id": ident.get("auth_user_id") or str(sub_id),
        "email": ident["email"],
        "full_name": ident.get("full_name") or "",
        "phone": ident.get("phone") or "",
        "avatar_url": ident.get("avatar_url"),
        "role": role_code,
        "org_id": chosen["org_id"],
        "org_name": chosen.get("org_name"),
        "org_type": chosen.get("org_type"),
        "institute_id": chosen["org_id"],
        "institute_name": chosen.get("org_name"),
        "parent_org_id": chosen.get("parent_org_id"),
        "parent_org_name": chosen.get("parent_org_name"),
        "portal_scope": chosen.get("portal_scope"),
        "app_code": claims["app_code"],
        "is_company_owner": is_owner,
        "is_platform_owner": claims["is_platform_owner"],
        "session_id": sess["id"],
    }

    return {
        "success": True,
        "institute_id": chosen["org_id"],
        "institute_name": chosen.get("org_name"),
        "mfa_required": False,
        "data": {
            "token": token,
            "access_token": token,
            "compat_token": compat_hs256_token,
            "token_type": "bearer",
            "session_id": sess["id"],
            "user": user_payload,
            "organization": org_payload,
            "parent_organization": parent_payload,
            "resolved_domain": (domain_org or {}).get("domain") or host_resolved or "",
            "memberships": memberships,
            "auth_provider": "shamiit_central_identity",
            "supabase_access_token": (supabase_session or {}).get("access_token"),
            "refresh_token": (supabase_session or {}).get("refresh_token"),
        },
    }


@router.post("/api/identity/login")
async def central_login(body: CentralLoginRequest, request: Request):
    email = body.email.strip().lower()
    ident = await exec_one(
        """
        SELECT id::text, auth_user_id::text, email, phone, full_name, avatar_url,
               mfa_enabled, mfa_secret, mfa_backup_codes, status
        FROM public.central_identities
        WHERE LOWER(email) = %s AND deleted_at IS NULL
        LIMIT 1;
        """,
        (email,),
    )
    if not ident:
        raise HTTPException(status_code=401, detail="Invalid email or password")
    if str(ident.get("status") or "").lower() != "active":
        raise HTTPException(status_code=403, detail="Account is suspended or inactive")

    ok, supabase_session, _ = await _verify_user_secret(email, body.password)
    if not ok:
        raise HTTPException(status_code=401, detail="Invalid email or password")

    memberships = await list_identity_memberships(ident["id"])
    chosen, domain_org = await _pick_membership_and_validate_domain(
        ident=ident,
        memberships=memberships,
        request=request,
        explicit_host=body.host,
        requested_org_id=body.org_id,
        app_code=body.app_code,
        requested_role=body.role,
    )

    if ident.get("mfa_enabled") and ident.get("mfa_secret"):
        if not body.totp_code:
            mfa_token = create_central_access_token(
                {
                    "sub": ident["id"],
                    "mfa_pending": True,
                    "org_id": chosen["org_id"],
                    "app_code": body.app_code,
                },
                expires_minutes=10,
                algorithm="HS256",
                request=request,
            )
            return {
                "success": True,
                "mfa_required": True,
                "mfa_token": mfa_token,
                "data": {"mfa_required": True, "mfa_token": mfa_token},
            }
        backups = list(ident.get("mfa_backup_codes") or [])
        code = body.totp_code.strip()
        if not verify_totp(ident["mfa_secret"], code):
            if code in backups:
                backups.remove(code)
                await exec_sql(
                    "UPDATE public.central_identities SET mfa_backup_codes = %s::jsonb WHERE id = %s::uuid;",
                    (json.dumps(backups), ident["id"]),
                    fetch=False,
                )
            else:
                raise HTTPException(status_code=401, detail="Invalid MFA verification code")

    return await _issue_central_session(
        ident=ident,
        chosen=chosen,
        memberships=memberships,
        domain_org=domain_org,
        app_code=body.app_code,
        request=request,
        supabase_session=supabase_session,
    )


@router.post("/api/identity/mfa/verify")
async def central_mfa_verify(body: CentralMfaVerifyRequest, request: Request):
    claims = decode_central_token(body.mfa_token)
    if not claims.get("mfa_pending") or not claims.get("sub"):
        raise HTTPException(status_code=401, detail="Invalid MFA challenge token")
    ident = await exec_one(
        """
        SELECT id::text, auth_user_id::text, email, phone, full_name, avatar_url,
               mfa_enabled, mfa_secret, mfa_backup_codes, status
        FROM public.central_identities
        WHERE id = %s::uuid AND deleted_at IS NULL
        LIMIT 1;
        """,
        (claims["sub"],),
    )
    if not ident or not ident.get("mfa_secret"):
        raise HTTPException(status_code=401, detail="MFA not configured")

    code = body.code.strip()
    backups = list(ident.get("mfa_backup_codes") or [])
    if not verify_totp(ident["mfa_secret"], code):
        if code in backups:
            backups.remove(code)
            await exec_sql(
                "UPDATE public.central_identities SET mfa_backup_codes = %s::jsonb WHERE id = %s::uuid;",
                (json.dumps(backups), ident["id"]),
                fetch=False,
            )
        else:
            raise HTTPException(status_code=401, detail="Invalid authenticator or backup code")

    memberships = await list_identity_memberships(ident["id"])
    chosen, domain_org = await _pick_membership_and_validate_domain(
        ident=ident,
        memberships=memberships,
        request=request,
        explicit_host=None,
        requested_org_id=claims.get("org_id"),
        app_code=claims.get("app_code") or "master",
        requested_role=None,
    )
    return await _issue_central_session(
        ident=ident,
        chosen=chosen,
        memberships=memberships,
        domain_org=domain_org,
        app_code=claims.get("app_code") or "master",
        request=request,
    )


@router.post("/api/identity/otp/send")
async def central_send_otp(body: CentralSendOtpRequest, request: Request):
    purpose = body.purpose if body.purpose in ("login", "password_reset") else "login"
    # Support master_users, platform_users, and central_identities seamlessly
    ident = await exec_one(
        "SELECT id::text, email, full_name, status FROM public.central_identities WHERE (LOWER(email) = LOWER(%s) OR id::text = %s) AND deleted_at IS NULL LIMIT 1;",
        (body.identifier.strip(), body.identifier.strip()),
    )
    if ident and str(ident.get("status") or "").lower() != "active":
        raise HTTPException(status_code=403, detail="Account is disabled or suspended")
    try:
        user, _, ttl = await issue_otp_challenge("master", purpose, body.identifier)
    except HTTPException as exc:
        if exc.status_code != 404 or not ident:
            raise
        # Issue direct central OTP row when user exists only in central_identities
        from app.services.otp_auth_service import ensure_otp_table
        from app.services.email_service import get_email_service
        import asyncio
        await ensure_otp_table()
        otp = f"{secrets.randbelow(1000000):06d}"
        expires_at = datetime.now(timezone.utc) + timedelta(minutes=10)
        await exec_sql(
            "INSERT INTO public.platform_auth_otps (scope, purpose, user_id, email, otp_code, expires_at) VALUES ('identity', %s, %s::uuid, %s, %s, %s);",
            (purpose, ident["id"], ident["email"], otp, expires_at),
            fetch=False,
        )
        svc = get_email_service()
        fn = svc.send_login_otp_email if purpose == "login" else svc.send_otp_email
        await asyncio.to_thread(fn, ident["email"], otp, ident.get("full_name"))
        user, ttl = ident, 600
    return {"success": True, "message": "Verification OTP dispatched to your registered email.", "expires_in": ttl}


@router.post("/api/identity/otp/verify")
async def central_verify_otp(body: CentralVerifyOtpRequest, request: Request):
    purpose = body.purpose if body.purpose in ("login", "password_reset") else "login"
    matched_scope = "master"
    try:
        await verify_otp_challenge(matched_scope, purpose, body.identifier, body.otp, consume=(purpose == "login"))
    except HTTPException as exc:
        if exc.status_code != 404:
            raise
        matched_scope = "identity"
        # Check identity-scoped OTP
        ident_row = await exec_one(
            """
            SELECT o.id::text, o.email, o.user_id::text
            FROM public.platform_auth_otps o
            WHERE o.scope = 'identity' AND o.purpose = %s AND LOWER(o.email) = LOWER(%s)
              AND o.otp_code = %s AND o.status = 'pending' AND o.expires_at >= NOW()
            ORDER BY o.created_at DESC LIMIT 1;
            """,
            (purpose, body.identifier.strip(), body.otp.strip()),
        )
        if not ident_row:
            raise HTTPException(status_code=400, detail="Invalid or expired OTP code.")
        await exec_sql(
            "UPDATE public.platform_auth_otps SET status = %s, updated_at = NOW() WHERE id = %s::uuid;",
            ("used" if purpose == "login" else "verified", ident_row["id"]),
            fetch=False,
        )

    if purpose == "password_reset":
        return {"success": True, "verified": True, "message": "OTP verified."}

    ident = await exec_one(
        "SELECT id::text, auth_user_id::text, email, phone, full_name, avatar_url, mfa_enabled, mfa_secret, mfa_backup_codes, status FROM public.central_identities WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL LIMIT 1;",
        (body.identifier.strip(),),
    )
    if not ident:
        raise HTTPException(status_code=404, detail="Central identity not found")
    memberships = await list_identity_memberships(ident["id"])
    chosen, domain_org = await _pick_membership_and_validate_domain(
        ident=ident,
        memberships=memberships,
        request=request,
        explicit_host=body.host,
        requested_org_id=body.org_id,
        app_code=body.app_code,
        requested_role=body.role,
    )
    return await _issue_central_session(
        ident=ident,
        chosen=chosen,
        memberships=memberships,
        domain_org=domain_org,
        app_code=body.app_code,
        request=request,
    )


@router.post("/api/identity/password/reset")
async def central_reset_password(body: CentralResetPasswordRequest):
    try:
        await apply_otp_password_reset("master", body.identifier, body.otp, body.new_password)
    except HTTPException as exc:
        if exc.status_code != 404:
            raise
        # Verify identity-scoped OTP
        row = await exec_one(
            """
            SELECT o.id::text, o.email, ci.id::text AS identity_id, ci.auth_user_id::text, ci.full_name
            FROM public.platform_auth_otps o
            JOIN public.central_identities ci ON LOWER(ci.email) = LOWER(o.email) AND ci.deleted_at IS NULL
            WHERE o.scope = 'identity' AND o.purpose = 'password_reset' AND LOWER(o.email) = LOWER(%s)
              AND o.otp_code = %s AND o.status IN ('pending', 'verified') AND o.expires_at >= NOW()
            ORDER BY o.created_at DESC LIMIT 1;
            """,
            (body.identifier.strip(), body.otp.strip()),
        )
        if not row:
            raise HTTPException(status_code=400, detail="Invalid or expired password reset OTP.")
        await exec_sql(
            "UPDATE public.platform_auth_otps SET status = 'used', updated_at = NOW() WHERE id = %s::uuid;",
            (row["id"],),
            fetch=False,
        )
    await exec_sql(
        "UPDATE public.central_identities SET password_hash = crypt(%s, gen_salt('bf')), updated_at = NOW() WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL;",
        (body.new_password, body.identifier.strip()),
        fetch=False,
    )
    return {"success": True, "message": "Password updated across SHAMIIT Central Identity."}


@router.post("/api/identity/switch-org")
async def central_switch_org(body: CentralSwitchOrgRequest, request: Request):
    auth_hdr = request.headers.get("Authorization") or ""
    if not auth_hdr.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Authentication required")
    claims = decode_central_token(auth_hdr[7:].strip())
    email = str(claims.get("email") or "").strip().lower()
    ident = await exec_one(
        "SELECT id::text, auth_user_id::text, email, phone, full_name, avatar_url, status FROM public.central_identities WHERE LOWER(email) = %s AND deleted_at IS NULL LIMIT 1;",
        (email,),
    )
    if not ident:
        raise HTTPException(status_code=404, detail="Identity not found")

    target_org_id = body.org_id.strip()
    memberships = await list_identity_memberships(ident["id"])
    chosen = next((m for m in memberships if m["org_id"].lower() == target_org_id.lower()), None)
    if not chosen:
        if claims.get("is_company_owner"):
            org = await exec_one(
                "SELECT id::text AS org_id, name AS org_name, code AS org_code, org_type, status AS org_status, primary_domain AS org_domain, logo_url AS org_logo_url, parent_org_id::text, app_code FROM public.central_organizations WHERE id = %s::uuid AND deleted_at IS NULL LIMIT 1;",
                (target_org_id,),
            )
            if not org:
                raise HTTPException(status_code=404, detail="Organization not found")
            chosen = {**org, "role_code": "super_admin", "portal_scope": "master" if org["org_type"] == "COMPANY_HQ" else ("partner" if org["org_type"] == "PARTNER" else "admin"), "external_user_id": ident["id"], "is_primary": False}
        else:
            raise HTTPException(status_code=403, detail="Access denied: You do not hold membership in the target organization")

    return await _issue_central_session(
        ident=ident,
        chosen=chosen,
        memberships=memberships,
        domain_org=None,
        app_code=body.app_code or chosen.get("app_code") or "master",
        request=request,
    )


@router.get("/api/identity/userinfo")
@router.get("/api/identity/me")
async def central_userinfo(request: Request):
    auth_hdr = request.headers.get("Authorization") or ""
    if not auth_hdr.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Authentication required")
    claims = decode_central_token(auth_hdr[7:].strip())
    sid = claims.get("jti") or claims.get("sid")
    if sid:
        sess = await exec_one(
            "SELECT is_revoked, expires_at FROM public.central_sessions WHERE id = %s::uuid LIMIT 1;",
            (str(sid),),
        )
        if sess and (sess["is_revoked"] or sess["expires_at"] < datetime.now(timezone.utc)):
            raise HTTPException(status_code=401, detail="Central session expired or revoked")
    email = str(claims.get("email") or "").strip().lower()
    ident = await exec_one(
        "SELECT id::text, auth_user_id::text, email, phone, full_name, avatar_url, status FROM public.central_identities WHERE LOWER(email) = %s AND deleted_at IS NULL LIMIT 1;",
        (email,),
    )
    memberships = await list_identity_memberships(ident["id"]) if ident else []
    return {
        "success": True,
        "data": {
            "claims": claims,
            "identity": ident,
            "memberships": memberships,
        },
    }


@router.post("/api/identity/introspect")
async def central_introspect(request: Request, payload: Optional[Dict[str, Any]] = None):
    token = ""
    if payload and payload.get("token"):
        token = str(payload["token"]).strip()
    else:
        auth_hdr = request.headers.get("Authorization") or ""
        if auth_hdr.startswith("Bearer "):
            token = auth_hdr[7:].strip()
    if not token:
        return {"active": False}
    try:
        claims = decode_central_token(token)
    except HTTPException:
        return {"active": False}
    sid = claims.get("jti") or claims.get("sid")
    if sid:
        sess = await exec_one(
            "SELECT is_revoked, expires_at FROM public.central_sessions WHERE id = %s::uuid LIMIT 1;",
            (str(sid),),
        )
        if sess and (sess["is_revoked"] or sess["expires_at"] < datetime.now(timezone.utc)):
            return {"active": False, "revoked": True}
    return {"active": True, **claims}


@router.post("/api/identity/logout")
async def central_logout(request: Request):
    auth_hdr = request.headers.get("Authorization") or ""
    if not auth_hdr.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Authentication required")
    claims = decode_central_token(auth_hdr[7:].strip())
    sid = claims.get("jti") or claims.get("sid")
    if sid:
        await exec_sql(
            "UPDATE public.central_sessions SET is_revoked = TRUE, revoked_reason = 'user_logout' WHERE id = %s::uuid;",
            (str(sid),),
            fetch=False,
        )
        await exec_sql(
            "UPDATE public.master_sessions SET is_revoked = TRUE WHERE id = %s::uuid;",
            (str(sid),),
            fetch=False,
        )
        await enqueue_webhook_event(
            org_id=claims.get("org_id"),
            target_service="edushamiit_backend",
            event_type="IDENTITY_SESSION_REVOKED",
            target_url=None,
            endpoint_path="/api/internal/identity/session-revoked",
            payload={"session_id": str(sid), "email": claims.get("email"), "reason": "user_logout"},
        )
    return {"success": True, "message": "Signed out across SHAMIIT Central Identity."}


# ============================================================================
# 4. MASTER CONTROL PLANE GOVERNANCE (/api/identity/admin/*)
# ============================================================================
@router.get("/api/identity/admin/overview")
async def admin_identity_overview(user: dict = Depends(require_permission("master.identity.manage"))):
    stats = await exec_one(
        """
        SELECT
            (SELECT COUNT(*) FROM public.central_organizations WHERE deleted_at IS NULL) AS total_orgs,
            (SELECT COUNT(*) FROM public.central_organizations WHERE deleted_at IS NULL AND org_type = 'PARTNER') AS partner_orgs,
            (SELECT COUNT(*) FROM public.central_organizations WHERE deleted_at IS NULL AND org_type IN ('INSTITUTE', 'SUB_ORGANIZATION', 'EXTERNAL_CLIENT')) AS institute_and_client_orgs,
            (SELECT COUNT(*) FROM public.central_organization_domains WHERE is_active = TRUE) AS active_domains,
            (SELECT COUNT(*) FROM public.central_identities WHERE deleted_at IS NULL AND status = 'active') AS active_identities,
            (SELECT COUNT(*) FROM public.central_sessions WHERE is_revoked = FALSE AND expires_at > NOW()) AS active_sso_sessions,
            (SELECT COUNT(*) FROM public.central_service_clients WHERE is_active = TRUE) AS active_clients,
            (SELECT COUNT(*) FROM public.central_webhook_outbox WHERE status = 'DELIVERED') AS delivered_webhooks,
            (SELECT COUNT(*) FROM public.central_webhook_outbox WHERE status IN ('PENDING', 'RETRYING', 'DEAD_LETTER')) AS pending_or_failed_webhooks;
        """
    )
    return {"success": True, "data": stats or {}}


@router.get("/api/identity/admin/organizations")
async def admin_list_central_orgs(
    org_type: Optional[str] = None,
    app_code: Optional[str] = None,
    status: Optional[str] = None,
    search: Optional[str] = None,
    parent_org_id: Optional[str] = None,
    limit: int = Query(100, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("master.identity.manage")),
):
    where = ["o.deleted_at IS NULL"]
    params: list = []
    if org_type and org_type.upper() != "ALL":
        where.append("o.org_type = %s")
        params.append(org_type.upper())
    if app_code and app_code.lower() != "all":
        where.append("o.app_code = %s")
        params.append(app_code.lower())
    if status and status.lower() != "all":
        where.append("LOWER(o.status) = %s")
        params.append(status.lower())
    if parent_org_id:
        where.append("o.parent_org_id = %s::uuid")
        params.append(parent_org_id)
    if search and search.strip():
        q = f"%{search.strip()}%"
        where.append("(o.name ILIKE %s OR o.code ILIKE %s OR o.primary_domain ILIKE %s OR o.owner_email ILIKE %s)")
        params.extend([q, q, q, q])
    wsql = " AND ".join(where)
    rows = await exec_sql(
        f"""
        SELECT o.id::text, o.parent_org_id::text, p.name AS parent_org_name, o.root_partner_id::text,
               o.org_type, o.app_code, o.name, o.code, o.status, o.primary_domain,
               o.owner_email, o.owner_name, o.webhook_url, o.product_api_base_url,
               o.allow_shared_sms_relay, o.created_at, o.updated_at,
               (SELECT COUNT(*) FROM public.central_organization_domains d WHERE d.org_id = o.id AND d.is_active = TRUE) AS domain_count,
               (SELECT COUNT(*) FROM public.central_identity_memberships m WHERE m.org_id = o.id AND LOWER(m.status) = 'active') AS member_count,
               (SELECT COUNT(*) FROM public.payment_bridge_devices pb WHERE COALESCE(pb.org_id, pb.institute_id) = o.id) AS payment_terminal_count,
               (SELECT COUNT(*) FROM public.sms_gateway_devices sg WHERE COALESCE(sg.org_id, sg.institute_id) = o.id) AS sms_gateway_count
        FROM public.central_organizations o
        LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id
        WHERE {wsql}
        ORDER BY CASE o.org_type WHEN 'COMPANY_HQ' THEN 0 WHEN 'PARTNER' THEN 1 WHEN 'INSTITUTE' THEN 2 ELSE 3 END, o.name ASC
        LIMIT %s OFFSET %s;
        """,
        tuple(params + [limit, offset]),
    )
    cnt = await exec_one(f"SELECT COUNT(*) AS c FROM public.central_organizations o WHERE {wsql};", tuple(params))
    return {"success": True, "data": {"items": rows, "total": (cnt or {}).get("c", 0)}}


@router.post("/api/identity/admin/organizations")
async def admin_create_or_update_central_org(
    body: CentralOrgUpsertRequest,
    user: dict = Depends(require_permission("master.identity.manage")),
):
    oid = body.id or str(uuid.uuid4())
    org = await ensure_central_org(
        org_id=oid,
        name=body.name,
        code=body.code or "",
        org_type=body.org_type,
        app_code=body.app_code,
        parent_org_id=body.parent_org_id or settings.SHAMIIT_HQ_INSTITUTE_ID,
        root_partner_id=body.parent_org_id if body.org_type in ("INSTITUTE", "SUB_ORGANIZATION") else None,
        status=body.status,
        primary_domain=body.primary_domain or "",
        owner_email=body.owner_email or "",
        owner_name=body.owner_name or "",
        webhook_url=body.webhook_url or "",
        product_api_base_url=body.product_api_base_url or "",
    )
    if body.primary_domain and body.primary_domain.strip():
        ptype = "partner" if body.org_type == "PARTNER" else ("master" if body.org_type == "COMPANY_HQ" else "admin")
        await ensure_central_domain(org_id=oid, domain=body.primary_domain, portal_type=ptype, app_code=body.app_code)
    await exec_sql(
        "UPDATE public.central_organizations SET allow_shared_sms_relay = %s WHERE id = %s::uuid;",
        (bool(body.allow_shared_sms_relay), oid),
        fetch=False,
    )
    return {"success": True, "data": org}


@router.put("/api/identity/admin/organizations/{org_id}")
async def admin_update_central_org(
    org_id: str,
    body: Dict[str, Any],
    user: dict = Depends(require_permission("master.identity.manage")),
):
    existing = await exec_one(
        "SELECT id::text FROM public.central_organizations WHERE id = %s::uuid AND deleted_at IS NULL LIMIT 1;",
        (org_id,),
    )
    if not existing:
        raise HTTPException(status_code=404, detail="Organization not found")
    await exec_sql(
        """
        UPDATE public.central_organizations
        SET name = COALESCE(NULLIF(%s, ''), name),
            status = COALESCE(NULLIF(%s, ''), status),
            webhook_url = COALESCE(%s, webhook_url),
            product_api_base_url = COALESCE(%s, product_api_base_url),
            allow_shared_sms_relay = COALESCE(%s, allow_shared_sms_relay),
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (
            body.get("name"),
            body.get("status"),
            body.get("webhook_url"),
            body.get("product_api_base_url"),
            body.get("allow_shared_sms_relay"),
            org_id,
        ),
        fetch=False,
    )
    if body.get("primary_domain"):
        await ensure_central_domain(
            org_id=org_id,
            domain=str(body["primary_domain"]),
            portal_type=str(body.get("portal_type") or "admin"),
            app_code=str(body.get("app_code") or "master"),
        )
    updated = await exec_one("SELECT * FROM public.central_organizations WHERE id = %s::uuid;", (org_id,))
    return {"success": True, "data": updated}


@router.get("/api/identity/admin/users")
async def admin_list_central_users(
    org_id: Optional[str] = None,
    search: Optional[str] = None,
    limit: int = Query(100, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("master.identity.manage")),
):
    where = ["ci.deleted_at IS NULL"]
    params: list = []
    if org_id and org_id.lower() != "all":
        where.append("EXISTS (SELECT 1 FROM public.central_identity_memberships m2 WHERE m2.identity_id = ci.id AND m2.org_id = %s::uuid)")
        params.append(org_id)
    if search and search.strip():
        q = f"%{search.strip()}%"
        where.append("(ci.email ILIKE %s OR ci.full_name ILIKE %s OR ci.phone ILIKE %s)")
        params.extend([q, q, q])
    wsql = " AND ".join(where)
    rows = await exec_sql(
        f"""
        SELECT ci.id::text, ci.email, ci.full_name, ci.phone, ci.mfa_enabled, ci.source_stack,
               ci.status, ci.last_login_at, ci.created_at,
               (
                   SELECT COALESCE(jsonb_agg(jsonb_build_object(
                       'org_id', o.id::text,
                       'org_name', o.name,
                       'org_type', o.org_type,
                       'org_domain', o.primary_domain,
                       'role_code', m.role_code,
                       'portal_scope', m.portal_scope,
                       'app_code', m.app_code
                   )), '[]'::jsonb)
                   FROM public.central_identity_memberships m
                   JOIN public.central_organizations o ON o.id = m.org_id
                   WHERE m.identity_id = ci.id AND o.deleted_at IS NULL
               ) AS memberships,
               (
                   SELECT COUNT(*) FROM public.central_sessions s
                   WHERE s.identity_id = ci.id AND s.is_revoked = FALSE AND s.expires_at > NOW()
               ) AS active_sessions
        FROM public.central_identities ci
        WHERE {wsql}
        ORDER BY ci.last_login_at DESC NULLS LAST, ci.created_at DESC
        LIMIT %s OFFSET %s;
        """,
        tuple(params + [limit, offset]),
    )
    cnt = await exec_one(f"SELECT COUNT(*) AS c FROM public.central_identities ci WHERE {wsql};", tuple(params))
    return {"success": True, "data": {"items": rows, "total": (cnt or {}).get("c", 0)}}


@router.post("/api/identity/admin/users/{identity_id}/revoke-sessions")
async def admin_revoke_user_sessions(
    identity_id: str,
    user: dict = Depends(require_permission("master.identity.manage")),
):
    await exec_sql(
        "UPDATE public.central_sessions SET is_revoked = TRUE, revoked_reason = 'admin_revoked' WHERE identity_id = %s::uuid AND is_revoked = FALSE;",
        (identity_id,),
        fetch=False,
    )
    ident = await exec_one("SELECT email FROM public.central_identities WHERE id = %s::uuid LIMIT 1;", (identity_id,))
    if ident:
        await enqueue_webhook_event(
            org_id=settings.SHAMIIT_HQ_INSTITUTE_ID,
            target_service="edushamiit_backend",
            event_type="IDENTITY_SESSION_REVOKED",
            target_url=None,
            endpoint_path="/api/internal/identity/session-revoked",
            payload={"identity_id": identity_id, "email": ident["email"], "reason": "admin_revoked"},
        )
    return {"success": True, "message": "Revoked all central SSO sessions for user."}


@router.get("/api/identity/admin/service-clients")
async def admin_service_clients(user: dict = Depends(require_permission("master.identity.manage"))):
    rows = await exec_sql(
        "SELECT id::text, client_code, name, app_type, base_url, webhook_url, is_active, allowed_scopes, created_at FROM public.central_service_clients ORDER BY app_type, name;"
    )
    return {"success": True, "data": rows}


@router.get("/api/identity/admin/webhook-outbox")
async def admin_list_webhook_outbox(
    status: Optional[str] = None,
    event_type: Optional[str] = None,
    limit: int = Query(100, ge=1, le=500),
    user: dict = Depends(require_permission("master.identity.manage")),
):
    where = ["1=1"]
    params: list = []
    if status and status.upper() != "ALL":
        where.append("w.status = %s")
        params.append(status.upper())
    if event_type and event_type.lower() != "all":
        where.append("w.event_type ILIKE %s")
        params.append(f"%{event_type.strip()}%")
    rows = await exec_sql(
        f"""
        SELECT w.id::text, w.org_id::text, o.name AS org_name, w.target_service, w.event_type,
               w.target_url, w.status, w.attempts, w.max_attempts, w.last_http_status,
               w.last_error, w.next_retry_at, w.delivered_at, w.created_at
        FROM public.central_webhook_outbox w
        LEFT JOIN public.central_organizations o ON o.id = w.org_id
        WHERE {' AND '.join(where)}
        ORDER BY w.created_at DESC
        LIMIT %s;
        """,
        tuple(params + [limit]),
    )
    return {"success": True, "data": rows}


@router.post("/api/identity/admin/webhook-outbox/{delivery_id}/replay")
async def admin_replay_webhook(
    delivery_id: str,
    user: dict = Depends(require_permission("master.identity.manage")),
):
    res = await replay_webhook_event(delivery_id)
    if not res.get("found"):
        raise HTTPException(status_code=404, detail="Webhook delivery record not found")
    return {"success": True, "data": res}


# ============================================================================
# 5. INTERNAL FEDERATION SYNC (EduSHAMIIT Backend <-> SHAMIIT Master)
# ============================================================================
@router.post("/api/internal/identity/sync")
async def internal_sync_identity_and_orgs(
    body: InternalIdentitySyncRequest,
    x_master_sync_secret: Optional[str] = Header(None, alias="X-Master-Sync-Secret"),
):
    _verify_internal_secret(x_master_sync_secret)
    synced_orgs = 0
    synced_domains = 0
    synced_identities = 0

    for org in body.organizations:
        oid = str(org.get("id") or org.get("org_id") or org.get("institute_id") or "").strip()
        if not oid:
            continue
        await ensure_central_org(
            org_id=oid,
            name=str(org.get("name") or org.get("company_name") or "Organization"),
            code=str(org.get("code") or org.get("institute_code") or org.get("partner_code") or ""),
            org_type=str(org.get("org_type") or "INSTITUTE"),
            app_code=str(org.get("app_code") or "edushamiit_admin"),
            parent_org_id=org.get("parent_org_id") or org.get("partner_id") or settings.SHAMIIT_HQ_INSTITUTE_ID,
            root_partner_id=org.get("root_partner_id") or org.get("partner_id"),
            status=str(org.get("status") or org.get("subscription_status") or "active"),
            primary_domain=str(org.get("primary_domain") or org.get("custom_domain") or ""),
            logo_url=org.get("logo_url"),
            owner_email=str(org.get("owner_email") or org.get("institute_email") or ""),
            owner_name=str(org.get("owner_name") or ""),
            webhook_url=str(org.get("webhook_url") or ""),
            product_api_base_url=str(org.get("product_api_base_url") or ""),
            metadata=org.get("metadata") if isinstance(org.get("metadata"), dict) else {},
        )
        synced_orgs += 1
        if org.get("primary_domain") or org.get("custom_domain"):
            await ensure_central_domain(
                org_id=oid,
                domain=str(org.get("primary_domain") or org.get("custom_domain")),
                portal_type=str(org.get("portal_type") or "admin"),
                app_code=str(org.get("app_code") or "edushamiit_admin"),
            )
            synced_domains += 1

    for dom in body.domains:
        oid = str(dom.get("org_id") or dom.get("institute_id") or dom.get("partner_id") or "").strip()
        dname = str(dom.get("domain") or "").strip()
        if oid and dname:
            await ensure_central_domain(
                org_id=oid,
                domain=dname,
                portal_type=str(dom.get("portal_type") or "admin"),
                app_code=str(dom.get("app_code") or "edushamiit_admin"),
                is_primary=bool(dom.get("is_primary", True)),
                is_active=bool(dom.get("is_active", True)),
                enforce_https=bool(dom.get("enforce_https", True)),
                dns_status=str(dom.get("dns_status") or "pending"),
                tls_status=str(dom.get("tls_status") or "pending"),
            )
            synced_domains += 1

    for idn in body.identities:
        em = str(idn.get("email") or "").strip().lower()
        oid = str(idn.get("org_id") or idn.get("institute_id") or settings.SHAMIIT_HQ_INSTITUTE_ID).strip()
        if em and oid:
            org_exists = await exec_one(
                "SELECT id::text FROM public.central_organizations WHERE id = %s::uuid AND deleted_at IS NULL;",
                (oid,),
            )
            if not org_exists:
                continue
            await ensure_central_identity_membership(
                email=em,
                org_id=oid,
                role_code=str(idn.get("role_code") or idn.get("role") or "user"),
                portal_scope=str(idn.get("portal_scope") or "admin"),
                app_code=str(idn.get("app_code") or "edushamiit_admin"),
                full_name=str(idn.get("full_name") or ""),
                phone=str(idn.get("phone") or ""),
                auth_user_id=idn.get("auth_user_id") or idn.get("user_id") or idn.get("id"),
                external_user_id=idn.get("external_user_id") or idn.get("id"),
                password=idn.get("password"),
                department=str(idn.get("department") or ""),
                designation=str(idn.get("designation") or ""),
                source_stack=str(idn.get("source_stack") or "edushamiit"),
                is_primary=bool(idn.get("is_primary", True)),
                status=str(idn.get("status") or "active").lower(),
            )
            synced_identities += 1

    for del_dom in body.deleted_domains:
        clean_del = normalize_hostname(del_dom)
        if clean_del:
            await exec_sql(
                "DELETE FROM public.central_organization_domains WHERE LOWER(domain) = LOWER(%s);",
                (clean_del,),
                fetch=False,
            )

    for del_oid in body.deleted_org_ids:
        if del_oid:
            await exec_sql(
                "UPDATE public.central_organizations SET deleted_at = NOW(), status = 'terminated' WHERE id = %s::uuid;",
                (del_oid,),
                fetch=False,
            )

    return {
        "success": True,
        "synced": {
            "organizations": synced_orgs,
            "domains": synced_domains,
            "identities": synced_identities,
        },
    }


@router.get("/api/internal/identity/bootstrap")
async def internal_identity_bootstrap(
    x_master_sync_secret: Optional[str] = Header(None, alias="X-Master-Sync-Secret"),
):
    _verify_internal_secret(x_master_sync_secret)
    orgs = await exec_sql(
        "SELECT id::text, parent_org_id::text, org_type, app_code, name, code, status, primary_domain, logo_url FROM public.central_organizations WHERE deleted_at IS NULL ORDER BY name;"
    )
    domains = await exec_sql(
        "SELECT org_id::text, domain, portal_type, app_code, is_primary, is_active, enforce_https, dns_status, tls_status FROM public.central_organization_domains WHERE is_active = TRUE;"
    )
    return {
        "success": True,
        "jwks": get_jwks_payload_sync(),
        "organizations": orgs,
        "domains": domains,
    }
