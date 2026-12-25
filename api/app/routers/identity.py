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
from app.services.db_pool import call_sp, exec_one, exec_sql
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
    code: Optional[str] = None
    totp_code: Optional[str] = None
    host: Optional[str] = None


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
    host: Optional[str] = None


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
    is_reserved_hq_host = bool(
        resolved_host
        and not is_local_or_ip_host(resolved_host)
        and is_reserved_platform_host(resolved_host)
    )
    domain_org = None
    if resolved_host and not is_local_or_ip_host(resolved_host) and not is_reserved_hq_host:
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
    elif is_reserved_hq_host and str(app_code or "master").strip().lower() not in ("payment_bridge", "sms_gateway"):
        # Strict isolation: SHAMIIT Company Portal (shamiit.com / master.shamiit.com) only
        # allows COMPANY_HQ members. Partners and institutes MUST sign in on their own custom domain.
        hq_memberships = [
            m for m in memberships
            if str(m.get("org_type") or "").upper() == "COMPANY_HQ"
            or str(m.get("org_id") or "").lower() == settings.SHAMIIT_HQ_INSTITUTE_ID.lower()
        ]
        if not hq_memberships:
            hint_dom = next(
                (str(m.get("org_domain") or "").strip() for m in memberships if str(m.get("org_domain") or "").strip()),
                "",
            )
            hint_suffix = f" (https://{hint_dom})" if hint_dom else ""
            raise HTTPException(
                status_code=403,
                detail=(
                    "Access denied: Partner and institute accounts cannot sign in to the SHAMIIT Company Portal. "
                    f"Please sign in at your organization's custom domain{hint_suffix}."
                ),
            )
        filtered = hq_memberships
        if requested_org_id:
            target_org_id = requested_org_id.strip().lower()
            filtered = [m for m in filtered if str(m["org_id"]).lower() == target_org_id]
            if not filtered:
                raise HTTPException(status_code=403, detail="You do not belong to the requested organization on this portal.")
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

    # Mirror master_sessions ONLY when a corresponding master_users record exists in master scope;
    # otherwise rely on central_sessions (jti) so partner/institute/mobile org switches never fail with 401.
    master_sid = None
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
            master_sid = sess["id"]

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
        **({"sid": master_sid} if master_sid else {}),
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

    from app.services.mfa_sync_service import (
        resolve_effective_mfa_state,
        verify_effective_mfa_code,
    )
    mfa_state = await resolve_effective_mfa_state(email)
    if (ident.get("mfa_enabled") and ident.get("mfa_secret")) or mfa_state.get("enabled"):
        if not body.totp_code:
            mfa_token = create_central_access_token(
                {
                    "sub": ident["id"],
                    "email": email,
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
                "data": {"mfa_required": True, "mfa_token": mfa_token, "email": email},
            }
        if not await verify_effective_mfa_code(email, body.totp_code):
            raise HTTPException(status_code=401, detail="Invalid or expired MFA verification code")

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
    if not ident:
        raise HTTPException(status_code=401, detail="Identity not found")

    code = (body.code or body.totp_code or "").strip()
    if not code:
        raise HTTPException(status_code=400, detail="MFA verification code is required")
    from app.services.mfa_sync_service import verify_effective_mfa_code
    verified = bool(await verify_effective_mfa_code(ident["email"], code))
    if not verified:
        raise HTTPException(status_code=401, detail="Invalid or expired authenticator or backup code")

    memberships = await list_identity_memberships(ident["id"])
    chosen, domain_org = await _pick_membership_and_validate_domain(
        ident=ident,
        memberships=memberships,
        request=request,
        explicit_host=body.host,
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
        # Issue direct central OTP row when user exists only in central_identities (with hourly rate limit)
        from app.services.otp_auth_service import ensure_otp_table
        from app.services.email_service import get_email_service
        import asyncio
        await ensure_otp_table()
        recent_cnt_row = await exec_one(
            """
            SELECT COUNT(*)::int AS cnt FROM public.platform_auth_otps
            WHERE scope = 'identity' AND purpose = %s AND LOWER(email) = LOWER(%s)
              AND created_at >= NOW() - INTERVAL '1 hour';
            """,
            (purpose, ident["email"]),
        )
        if int((recent_cnt_row or {}).get("cnt") or 0) >= 6:
            raise HTTPException(status_code=429, detail="Too many OTP requests. Please wait before trying again.")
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
        # Check identity-scoped OTP with Redis-backed 5-attempt lockout (matches otp_auth_service.py)
        latest_row = await exec_one(
            """
            SELECT o.id::text, o.email, o.user_id::text, o.otp_code
            FROM public.platform_auth_otps o
            WHERE o.scope = 'identity' AND o.purpose = %s AND LOWER(o.email) = LOWER(%s)
              AND o.status = 'pending' AND o.expires_at >= NOW()
            ORDER BY o.created_at DESC LIMIT 1;
            """,
            (purpose, body.identifier.strip()),
        )
        if not latest_row:
            raise HTTPException(status_code=400, detail="Invalid or expired OTP code.")
        if not secrets.compare_digest(str(latest_row.get("otp_code") or "").strip(), str(body.otp or "").strip()):
            fail_cnt = None
            try:
                from app.cache.redis_client import get_redis
                rc = get_redis()
                if rc:
                    akey = f"otp_fail:{latest_row['id']}"
                    fail_cnt = int(await rc.incr(akey))
                    await rc.expire(akey, 900)
            except Exception:
                fail_cnt = None
            if fail_cnt is None:
                import time as _t
                _now = _t.time()
                _fb = globals().setdefault("_IDENT_OTP_FAIL_FALLBACK", {})
                _rec = _fb.get(latest_row["id"])
                _fb[latest_row["id"]] = ((_rec[0] + 1, _rec[1]) if _rec and _now < _rec[1] else (1, _now + 900.0))
                fail_cnt = _fb[latest_row["id"]][0]
                if len(_fb) > 5000:
                    for _k in [k for k, v in _fb.items() if _now > v[1]]:
                        _fb.pop(_k, None)
            if fail_cnt >= 5:
                await exec_sql(
                    "UPDATE public.platform_auth_otps SET status = 'used', updated_at = NOW() WHERE id = %s::uuid;",
                    (latest_row["id"],),
                    fetch=False,
                )
                raise HTTPException(status_code=429, detail="Too many failed OTP attempts. Please request a new code.")
            raise HTTPException(status_code=400, detail="Invalid or expired OTP code.")
        await exec_sql(
            "UPDATE public.platform_auth_otps SET status = %s, updated_at = NOW() WHERE id = %s::uuid;",
            ("used" if purpose == "login" else "verified", latest_row["id"]),
            fetch=False,
        )

    if purpose == "password_reset":
        return {"success": True, "verified": True, "message": "OTP verified."}

    ident = await exec_one(
        "SELECT id::text, auth_user_id::text, email, phone, full_name, avatar_url, mfa_enabled, mfa_secret, mfa_backup_codes, status FROM public.central_identities WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL AND LOWER(COALESCE(status, 'active')) = 'active' LIMIT 1;",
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
    from app.services.mfa_sync_service import resolve_effective_mfa_state
    mfa_state = await resolve_effective_mfa_state(ident["email"])
    if (ident.get("mfa_enabled") and ident.get("mfa_secret")) or mfa_state.get("enabled"):
        mfa_token = create_central_access_token(
            {
                "sub": ident["id"],
                "email": ident["email"],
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
            "data": {"mfa_required": True, "mfa_token": mfa_token, "email": ident["email"]},
        }
    return await _issue_central_session(
        ident=ident,
        chosen=chosen,
        memberships=memberships,
        domain_org=domain_org,
        app_code=body.app_code,
        request=request,
    )


@router.get("/api/identity/oauth/providers")
async def central_oauth_providers(request: Request):
    """Report centralized Google OAuth 2.0 availability from SHAMIIT Master Vault."""
    from app.services.mfa_sync_service import resolve_google_oauth_config
    cfg = resolve_google_oauth_config()
    central_base = _issuer_url(request)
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
            },
        },
    }


@router.post("/api/identity/oauth/google/verify-ticket")
async def central_verify_google_oauth_ticket(body: dict):
    """
    Verify & single-use-consume a short-lived Google OAuth handoff ticket minted by
    shamiit.com so federated portals (eduapi.shamiit.com & custom tenant domains) can
    complete Google Sign-In without duplicating GCP secrets or local signing keys.
    """
    from app.services.mfa_sync_service import verify_google_oauth_token
    oauth_ticket = str(body.get("oauth_ticket") or "").strip()
    if not oauth_ticket:
        raise HTTPException(status_code=400, detail="oauth_ticket is required")
    verified = await verify_google_oauth_token(
        oauth_ticket=oauth_ticket,
        code_verifier=body.get("code_verifier"),
    )
    return {"success": True, "data": verified}


@router.post("/api/identity/oauth/google/exchange")
async def central_google_oauth_exchange(request: Request, body: dict):
    """Central SSO Google token exchange with same-email linking and mandatory 2FA."""
    from app.services.mfa_sync_service import (
        resolve_effective_mfa_state,
        verify_google_oauth_token,
    )
    verified = await verify_google_oauth_token(
        access_token=body.get("access_token"),
        id_token=body.get("id_token"),
        oauth_ticket=body.get("oauth_ticket"),
        code_verifier=body.get("code_verifier"),
    )
    email = verified["email"]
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
        raise HTTPException(status_code=403, detail=f"No active identity registered for '{email}'.")
    if str(ident.get("status") or "").lower() != "active":
        raise HTTPException(status_code=403, detail="Account is suspended or inactive")

    app_code = str(body.get("app_code") or "master").strip()
    memberships = await list_identity_memberships(ident["id"])
    chosen, domain_org = await _pick_membership_and_validate_domain(
        ident=ident,
        memberships=memberships,
        request=request,
        explicit_host=body.get("host"),
        requested_org_id=body.get("org_id"),
        app_code=app_code,
        requested_role=body.get("role"),
    )
    mfa_state = await resolve_effective_mfa_state(email)
    if (ident.get("mfa_enabled") and ident.get("mfa_secret")) or mfa_state.get("enabled"):
        mfa_token = create_central_access_token(
            {
                "sub": ident["id"],
                "email": email,
                "mfa_pending": True,
                "org_id": chosen["org_id"],
                "app_code": app_code,
                "auth_provider": "google",
            },
            expires_minutes=10,
            algorithm="HS256",
            request=request,
        )
        return {
            "success": True,
            "mfa_required": True,
            "mfa_token": mfa_token,
            "data": {"mfa_required": True, "mfa_token": mfa_token, "email": email},
        }
    return await _issue_central_session(
        ident=ident,
        chosen=chosen,
        memberships=memberships,
        domain_org=domain_org,
        app_code=app_code,
        request=request,
    )


@router.post("/api/identity/password/reset")
async def central_reset_password(body: CentralResetPasswordRequest):
    try:
        await apply_otp_password_reset("master", body.identifier, body.otp, body.new_password)
    except HTTPException as exc:
        if exc.status_code != 404:
            raise
        from app.services.otp_auth_service import validate_password_complexity
        validate_password_complexity(body.new_password)
        clean_otp = (body.otp or "").strip()
        if not (clean_otp.isdigit() and len(clean_otp) == 6):
            raise HTTPException(status_code=400, detail="OTP must be a 6-digit numeric code.")
        # Verify identity-scoped OTP (check active status + atomically consume)
        row = await exec_one(
            """
            UPDATE public.platform_auth_otps o
            SET status = 'used', updated_at = NOW()
            FROM public.central_identities ci
            WHERE LOWER(ci.email) = LOWER(o.email)
              AND ci.deleted_at IS NULL
              AND LOWER(COALESCE(ci.status, 'active')) = 'active'
              AND o.scope = 'identity'
              AND o.purpose = 'password_reset'
              AND LOWER(o.email) = LOWER(%s)
              AND o.otp_code = %s
              AND o.status IN ('pending', 'verified')
              AND o.expires_at >= NOW()
            RETURNING o.id::text, o.email, ci.id::text AS identity_id, ci.auth_user_id::text, ci.full_name;
            """,
            (body.identifier.strip(), clean_otp),
        )
        if not row:
            raise HTTPException(status_code=400, detail="Invalid or expired password reset OTP.")
    await exec_sql(
        "UPDATE public.central_identities SET password_hash = crypt(%s, gen_salt('bf')), updated_at = NOW() WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL; "
        "UPDATE public.central_sessions SET is_revoked = TRUE WHERE identity_id IN (SELECT id FROM public.central_identities WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL);",
        (body.new_password, body.identifier.strip(), body.identifier.strip()),
        fetch=False,
    )
    return {"success": True, "message": "Password updated across SHAMIIT Central Identity."}


@router.post("/api/identity/switch-org")
async def central_switch_org(body: CentralSwitchOrgRequest, request: Request):
    auth_hdr = request.headers.get("Authorization") or ""
    if not auth_hdr.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Authentication required")
    claims = decode_central_token(auth_hdr[7:].strip())
    cur_sid = claims.get("jti") or claims.get("sid")
    if cur_sid:
        cur_sess = await exec_one(
            "SELECT is_revoked, expires_at FROM public.central_sessions WHERE id = %s::uuid LIMIT 1;",
            (str(cur_sid),),
        )
        if not cur_sess or cur_sess["is_revoked"] or cur_sess["expires_at"] < datetime.now(timezone.utc):
            raise HTTPException(status_code=401, detail="Central session expired or revoked")
    email = str(claims.get("email") or "").strip().lower()
    ident = await exec_one(
        "SELECT id::text, auth_user_id::text, email, phone, full_name, avatar_url, status FROM public.central_identities WHERE LOWER(email) = %s AND deleted_at IS NULL LIMIT 1;",
        (email,),
    )
    if not ident:
        raise HTTPException(status_code=404, detail="Identity not found")

    target_org_id = body.org_id.strip()
    # Enforce domain lock: when switching on a custom tenant domain, forbid switching to any other org
    resolved_host, _ = extract_request_hostname(request, explicit_host=body.host)
    is_reserved_hq_host = bool(
        resolved_host
        and not is_local_or_ip_host(resolved_host)
        and is_reserved_platform_host(resolved_host)
    )
    domain_org = None
    if resolved_host and not is_local_or_ip_host(resolved_host) and not is_reserved_hq_host:
        domain_org = await resolve_domain_org(resolved_host)
        if not domain_org:
            raise HTTPException(status_code=403, detail=f"Domain '{resolved_host}' is not linked to any active organization.")
        if str(domain_org["org_id"]).lower() != target_org_id.lower():
            raise HTTPException(status_code=403, detail=f"Access denied: Cannot switch to a different organization while on '{resolved_host}'.")
    elif is_reserved_hq_host and not claims.get("is_company_owner") and target_org_id.lower() != settings.SHAMIIT_HQ_INSTITUTE_ID.lower():
        raise HTTPException(
            status_code=403,
            detail="Access denied: Cannot switch to a partner or institute organization from the SHAMIIT Company Portal.",
        )

    memberships = await list_identity_memberships(ident["id"])
    chosen = next((m for m in memberships if m["org_id"].lower() == target_org_id.lower()), None)
    if not chosen:
        if claims.get("is_company_owner") and domain_org is None:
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
        domain_org=domain_org,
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
        try:
            await exec_sql(
                "UPDATE public.platform_admin_sessions SET is_active = FALSE, revoked_at = NOW(), revoke_reason = 'user_logout' WHERE token_jti = %s;",
                (str(sid),),
                fetch=False,
            )
        except Exception:
            pass
        try:
            from app.middleware.jwt_cache import invalidate_cached_token
            await invalidate_cached_token(auth_hdr[7:].strip())
        except Exception:
            pass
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
    stats = await call_sp("fn_identity_admin_overview")
    return {"success": True, "data": stats or {}}


@router.get("/api/identity/admin/organizations")
async def admin_list_central_orgs(
    org_type: Optional[str] = None,
    app_code: Optional[str] = None,
    status: Optional[str] = None,
    has_domain: Optional[str] = None,
    search: Optional[str] = None,
    parent_org_id: Optional[str] = None,
    sort_by: str = Query("default"),
    sort_dir: str = Query("ASC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("master.identity.manage")),
):
    data = await call_sp(
        "fn_identity_admin_list_orgs",
        "%s, %s, %s, %s, %s::uuid, %s, %s, %s, %s::int, %s::int",
        (
            org_type,
            app_code,
            status,
            has_domain,
            parent_org_id or None,
            search,
            sort_by,
            sort_dir,
            limit,
            offset,
        ),
    )
    return {"success": True, "data": data or {"items": [], "total": 0}}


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
    status: Optional[str] = None,
    mfa_filter: Optional[str] = None,
    session_filter: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("last_login_at"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("master.identity.manage")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_identity_admin_list_users",
        "%s::uuid, %s, %s, %s, %s, %s, %s, %s::int, %s::int",
        (
            clean_org,
            status,
            mfa_filter,
            session_filter,
            search,
            sort_by,
            sort_dir,
            limit,
            offset,
        ),
    )
    return {"success": True, "data": data or {"items": [], "total": 0}}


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
async def admin_service_clients(
    app_type: Optional[str] = None,
    is_active: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("name"),
    sort_dir: str = Query("ASC"),
    limit: int = Query(50, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("master.identity.manage")),
):
    data = await call_sp(
        "fn_identity_admin_list_service_clients",
        "%s, %s, %s, %s, %s, %s::int, %s::int",
        (app_type, is_active, search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {
        "success": True,
        "data": data.get("items") or [],
        "total": data.get("total", 0),
    }


@router.get("/api/identity/admin/webhook-outbox")
async def admin_list_webhook_outbox(
    org_id: Optional[str] = None,
    status: Optional[str] = None,
    event_type: Optional[str] = None,
    target_service: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(50, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("master.identity.manage")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_identity_admin_list_webhook_outbox",
        "%s::uuid, %s, %s, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, status, event_type, target_service, None, search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {
        "success": True,
        "data": data.get("items") or [],
        "total": data.get("total", 0),
    }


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
                "DELETE FROM public.central_organization_domains WHERE LOWER(domain) = LOWER(%s); "
                "DELETE FROM public.institute_domains WHERE LOWER(TRIM(domain)) = LOWER(%s) "
                "AND NOT EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = institute_domains.institute_id AND mp.deleted_at IS NULL); "
                "UPDATE public.institutes SET custom_domain = NULL, updated_at = NOW() "
                "WHERE LOWER(TRIM(COALESCE(custom_domain, ''))) = LOWER(%s) "
                "AND NOT EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = institutes.id AND mp.deleted_at IS NULL);",
                (clean_del, clean_del, clean_del),
                fetch=False,
            )

    for del_oid in body.deleted_org_ids:
        if del_oid:
            await exec_sql(
                "UPDATE public.central_organizations SET deleted_at = NOW(), status = 'archived', updated_at = NOW() "
                "WHERE id = %s::uuid OR external_org_id = %s::uuid; "
                "DELETE FROM public.central_organization_domains WHERE org_id IN (SELECT id FROM public.central_organizations WHERE id = %s::uuid OR external_org_id = %s::uuid); "
                "UPDATE public.institutes SET deleted_at = NOW(), subscription_status = 'archived', custom_domain = NULL, updated_at = NOW() "
                "WHERE id = %s::uuid AND NOT EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = %s::uuid AND mp.deleted_at IS NULL); "
                "DELETE FROM public.institute_domains WHERE institute_id = %s::uuid "
                "AND NOT EXISTS (SELECT 1 FROM public.master_partners mp WHERE mp.id = %s::uuid AND mp.deleted_at IS NULL);",
                (del_oid, del_oid, del_oid, del_oid, del_oid, del_oid, del_oid, del_oid),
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


@router.get("/api/internal/identity/domain-check")
async def internal_check_domain_availability(
    domain: str = Query(...),
    exclude_org_id: Optional[str] = Query(None),
    x_master_sync_secret: Optional[str] = Header(None, alias="X-Master-Sync-Secret"),
):
    """
    Strictly verifies whether a custom domain is free across ALL non-deleted Master Partners,
    Master Institutes, and Central Organization Domain bindings.
    """
    _verify_internal_secret(x_master_sync_secret)
    from app.services.db_pool import call_sp
    res = await call_sp(
        "fn_assert_master_domain_available",
        "%s, %s::UUID",
        (domain, exclude_org_id or None),
    ) or {"available": False, "error": "Domain availability check failed"}
    return {"success": True, **res}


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
