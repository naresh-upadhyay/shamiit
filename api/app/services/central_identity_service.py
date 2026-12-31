"""
Central Identity Provider (OIDC + RS256 JWKS + Dual HS256), Hierarchical
Organization Graph, Multi-Domain Resolution, and Federated Sync Engine.

Company: Shami Innovation & Technologies LLP (SHAMIIT)
"""
from __future__ import annotations

import base64
import hashlib
import json
import logging
import os
import secrets
import time
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Tuple

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi import HTTPException, Request
from jose import JWTError, jwt

from app.config import settings
from app.services.db_pool import exec_one, exec_sql, exec_sql_sync

logger = logging.getLogger(__name__)

_KEY_CACHE: Dict[str, Any] = {"ts": 0.0, "active": None, "all": []}
_KEY_CACHE_TTL = 60.0


def _b64u_int(val: int) -> str:
    raw = val.to_bytes((val.bit_length() + 7) // 8, "big")
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _issuer_url(request: Optional[Request] = None) -> str:
    from app.middleware.auth import get_central_login_base_url
    return get_central_login_base_url()


def _ensure_signing_key_sync() -> Dict[str, Any]:
    """Load active RSA-2048 signing key from PostgreSQL (or create once across workers)."""
    now = time.monotonic()
    if _KEY_CACHE["active"] and (now - _KEY_CACHE["ts"]) < _KEY_CACHE_TTL:
        return _KEY_CACHE["active"]

    rows = exec_sql_sync(
        """
        SELECT kid, alg, use, private_pem, public_pem, jwk_json, is_active
        FROM public.central_signing_keys
        ORDER BY is_active DESC, created_at DESC
        LIMIT 5;
        """,
        (),
        fetch=True,
    )
    if not rows:
        priv = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        priv_pem = priv.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.PKCS8,
            encryption_algorithm=serialization.NoEncryption(),
        ).decode("utf-8")
        pub = priv.public_key()
        pub_pem = pub.public_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PublicFormat.SubjectPublicKeyInfo,
        ).decode("utf-8")
        nums = pub.public_numbers()
        kid = f"shamiit-rs256-{secrets.token_hex(4)}"
        jwk = {
            "kty": "RSA",
            "use": "sig",
            "alg": "RS256",
            "kid": kid,
            "n": _b64u_int(nums.n),
            "e": _b64u_int(nums.e),
        }
        exec_sql_sync(
            """
            INSERT INTO public.central_signing_keys (kid, alg, use, private_pem, public_pem, jwk_json, is_active)
            VALUES (%s, 'RS256', 'sig', %s, %s, %s::jsonb, TRUE)
            ON CONFLICT (kid) DO NOTHING;
            """,
            (kid, priv_pem, pub_pem, json.dumps(jwk)),
            fetch=False,
        )
        rows = exec_sql_sync(
            """
            SELECT kid, alg, use, private_pem, public_pem, jwk_json, is_active
            FROM public.central_signing_keys
            ORDER BY is_active DESC, created_at DESC
            LIMIT 5;
            """,
            (),
            fetch=True,
        )

    active = next((r for r in rows if r.get("is_active")), rows[0])
    _KEY_CACHE["active"] = active
    _KEY_CACHE["all"] = rows
    _KEY_CACHE["ts"] = now
    return active


def get_jwks_payload_sync() -> Dict[str, Any]:
    _ensure_signing_key_sync()
    keys = []
    for row in _KEY_CACHE["all"]:
        jwk = row.get("jwk_json")
        if isinstance(jwk, str):
            jwk = json.loads(jwk)
        if isinstance(jwk, dict) and jwk.get("kty"):
            keys.append(jwk)
    return {"keys": keys}


def create_central_access_token(
    claims: Dict[str, Any],
    *,
    expires_minutes: Optional[int] = None,
    algorithm: str = "RS256",
    request: Optional[Request] = None,
) -> str:
    mins = expires_minutes or settings.JWT_EXPIRY_MINUTES
    now = datetime.now(timezone.utc)
    payload = {
        "iss": _issuer_url(request),
        "aud": "shamiit-ecosystem",
        **claims,
        "iat": int(now.timestamp()),
        "exp": int((now + timedelta(minutes=mins)).timestamp()),
    }
    if algorithm.upper() == "HS256":
        secret = settings.SUPABASE_JWT_SECRET or settings.JWT_SECRET
        return jwt.encode(payload, secret, algorithm="HS256")
    active = _ensure_signing_key_sync()
    return jwt.encode(
        payload,
        active["private_pem"],
        algorithm="RS256",
        headers={"kid": active["kid"]},
    )


def decode_central_token(token: str) -> Dict[str, Any]:
    """Verify either RS256 Central Identity tokens (JWKS) or HS256 Master/Supabase tokens."""
    if not token:
        raise HTTPException(status_code=401, detail="Authentication required")
    try:
        hdr = jwt.get_unverified_header(token)
    except JWTError as exc:
        raise HTTPException(status_code=401, detail=f"Invalid token header: {exc}")

    alg = str(hdr.get("alg") or "HS256").upper()
    if alg == "RS256":
        _ensure_signing_key_sync()
        kid = hdr.get("kid")
        candidates = [r for r in _KEY_CACHE["all"] if not kid or r.get("kid") == kid] or _KEY_CACHE["all"]
        last_err: Optional[Exception] = None
        for row in candidates:
            try:
                return jwt.decode(
                    token,
                    row["public_pem"],
                    algorithms=["RS256"],
                    options={"verify_aud": False},
                )
            except JWTError as exc:
                last_err = exc
        raise HTTPException(status_code=401, detail=f"Invalid or expired central token: {last_err}")

    secret = settings.SUPABASE_JWT_SECRET or settings.JWT_SECRET
    try:
        return jwt.decode(
            token,
            secret,
            algorithms=["HS256"],
            options={"verify_aud": False},
        )
    except JWTError as exc:
        raise HTTPException(status_code=401, detail=f"Invalid or expired token: {exc}")


async def ensure_central_org(
    *,
    org_id: str,
    name: str,
    org_type: str = "INSTITUTE",
    app_code: str = "edushamiit_admin",
    parent_org_id: Optional[str] = None,
    root_partner_id: Optional[str] = None,
    code: str = "",
    status: str = "active",
    primary_domain: str = "",
    logo_url: Optional[str] = None,
    owner_email: str = "",
    owner_name: str = "",
    product_api_base_url: str = "",
    webhook_url: str = "",
    metadata: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    """Upsert an organization in central_organizations AND mirror a minimal row in public.institutes."""
    clean_id = str(uuid.UUID(str(org_id).strip()))
    clean_parent = str(uuid.UUID(str(parent_org_id).strip())) if parent_org_id else settings.SHAMIIT_HQ_INSTITUTE_ID
    clean_partner = str(uuid.UUID(str(root_partner_id).strip())) if root_partner_id else None
    clean_dom = (primary_domain or "").strip().lower()
    if clean_dom.startswith("http"):
        clean_dom = clean_dom.split("://", 1)[1].split("/", 1)[0].split(":")[0]
    clean_email = (owner_email or "").strip().lower()
    safe_code = (code or f"ORG-{clean_id[:6].upper()}").strip()

    row = await exec_one(
        """
        INSERT INTO public.central_organizations (
            id, parent_org_id, root_partner_id, external_org_id, org_type, app_code,
            name, code, status, primary_domain, logo_url, owner_email, owner_name,
            product_api_base_url, webhook_url, metadata_json, deleted_at, updated_at
        ) VALUES (
            %s::uuid,
            CASE WHEN %s::uuid = %s::uuid THEN NULL ELSE %s::uuid END,
            %s::uuid, %s::uuid, %s, %s,
            %s, %s, %s, %s, %s, %s, %s,
            %s, %s, %s::jsonb, NULL, NOW()
        )
        ON CONFLICT (id) DO UPDATE SET
            parent_org_id = CASE
                WHEN EXCLUDED.parent_org_id IS NOT NULL AND EXCLUDED.parent_org_id <> %s::uuid THEN EXCLUDED.parent_org_id
                ELSE COALESCE(central_organizations.parent_org_id, EXCLUDED.parent_org_id)
            END,
            root_partner_id = COALESCE(EXCLUDED.root_partner_id, central_organizations.root_partner_id),
            org_type = EXCLUDED.org_type,
            app_code = COALESCE(NULLIF(EXCLUDED.app_code, ''), central_organizations.app_code),
            name = COALESCE(NULLIF(EXCLUDED.name, ''), central_organizations.name),
            code = COALESCE(NULLIF(EXCLUDED.code, ''), central_organizations.code),
            status = COALESCE(NULLIF(EXCLUDED.status, ''), central_organizations.status),
            primary_domain = CASE WHEN EXCLUDED.primary_domain <> '' THEN EXCLUDED.primary_domain ELSE central_organizations.primary_domain END,
            logo_url = COALESCE(EXCLUDED.logo_url, central_organizations.logo_url),
            owner_email = CASE WHEN EXCLUDED.owner_email <> '' THEN EXCLUDED.owner_email ELSE central_organizations.owner_email END,
            owner_name = CASE WHEN EXCLUDED.owner_name <> '' THEN EXCLUDED.owner_name ELSE central_organizations.owner_name END,
            product_api_base_url = CASE WHEN EXCLUDED.product_api_base_url <> '' THEN EXCLUDED.product_api_base_url ELSE central_organizations.product_api_base_url END,
            webhook_url = CASE WHEN EXCLUDED.webhook_url <> '' THEN EXCLUDED.webhook_url ELSE central_organizations.webhook_url END,
            metadata_json = central_organizations.metadata_json || EXCLUDED.metadata_json,
            deleted_at = NULL,
            updated_at = NOW()
        RETURNING id::text, parent_org_id::text, root_partner_id::text, org_type, app_code,
                  name, code, status, primary_domain, logo_url, owner_email, owner_name;
        """,
        (
            clean_id,
            clean_id,
            settings.SHAMIIT_HQ_INSTITUTE_ID,
            clean_parent,
            clean_partner,
            clean_id,
            org_type,
            app_code,
            name.strip() or safe_code,
            safe_code,
            status or "active",
            clean_dom,
            logo_url,
            clean_email,
            owner_name.strip(),
            product_api_base_url.strip(),
            webhook_url.strip(),
            json.dumps(metadata or {}),
            settings.SHAMIIT_HQ_INSTITUTE_ID,
        ),
    )

    # Keep lightweight shadow row in public.institutes so legacy FK/JOIN queries continue working cleanly
    try:
        inst_code = f"ORG-{clean_id[:8].upper()}"
        shadow_partner_id = clean_partner if (org_type or "").upper() == "INSTITUTE" else None
        await exec_sql(
            """
            INSERT INTO public.institutes (id, name, institute_code, institute_email, custom_domain, logo_url, subscription_status, partner_id, updated_at)
            VALUES (
                %s::uuid, %s, %s, %s, %s, %s, %s,
                (SELECT mp.id FROM public.master_partners mp WHERE mp.id = %s::uuid LIMIT 1),
                NOW()
            )
            ON CONFLICT (id) DO UPDATE SET
                name = COALESCE(NULLIF(EXCLUDED.name, ''), institutes.name),
                institute_email = CASE WHEN EXCLUDED.institute_email <> '' THEN EXCLUDED.institute_email ELSE institutes.institute_email END,
                custom_domain = CASE WHEN COALESCE(EXCLUDED.custom_domain, '') <> '' THEN EXCLUDED.custom_domain ELSE institutes.custom_domain END,
                logo_url = COALESCE(EXCLUDED.logo_url, institutes.logo_url),
                subscription_status = COALESCE(NULLIF(EXCLUDED.subscription_status, ''), institutes.subscription_status),
                partner_id = COALESCE(EXCLUDED.partner_id, institutes.partner_id),
                deleted_at = NULL,
                updated_at = NOW();
            """,
            (
                clean_id,
                name.strip() or safe_code,
                (code or inst_code)[:48],
                clean_email or f"org+{clean_id[:8]}@shamiit.com",
                clean_dom or None,
                logo_url,
                "active" if status in ("active", "trial") else status,
                shadow_partner_id,
            ),
            fetch=False,
        )
        if shadow_partner_id:
            await exec_sql(
                """
                UPDATE public.master_partners mp
                SET institutes_count_reported = GREATEST(
                    COALESCE(mp.institutes_count_reported, 0),
                    (SELECT COUNT(*) FROM public.institutes ci WHERE ci.partner_id = mp.id AND ci.deleted_at IS NULL)
                )
                WHERE mp.id = %s::uuid;
                """,
                (shadow_partner_id,),
                fetch=False,
            )
    except Exception as exc:
        logger.debug("Shadow institutes upsert skipped (%s): %s", clean_id, exc)

    return row or {}


async def ensure_central_domain(
    *,
    org_id: str,
    domain: str,
    portal_type: str = "admin",
    app_code: str = "edushamiit_admin",
    is_primary: bool = True,
    is_active: bool = True,
    enforce_https: bool = True,
    dns_status: str = "pending",
    tls_status: str = "pending",
) -> None:
    clean_dom = (domain or "").strip().lower()
    if clean_dom.startswith("http"):
        clean_dom = clean_dom.split("://", 1)[1]
    clean_dom = clean_dom.split("/", 1)[0].split(":", 1)[0].rstrip(".")
    if not clean_dom or "." not in clean_dom:
        return
    if is_primary:
        await exec_sql(
            "UPDATE public.central_organization_domains SET is_primary = FALSE, updated_at = NOW() WHERE org_id = %s::uuid AND LOWER(domain) <> %s;",
            (org_id, clean_dom),
            fetch=False,
        )
    await exec_sql(
        """
        INSERT INTO public.central_organization_domains (
            org_id, domain, portal_type, app_code, is_primary, is_active, enforce_https, dns_status, tls_status, verification_token
        ) VALUES (%s::uuid, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        ON CONFLICT (domain) DO UPDATE SET
            org_id = EXCLUDED.org_id,
            portal_type = EXCLUDED.portal_type,
            app_code = EXCLUDED.app_code,
            is_primary = EXCLUDED.is_primary,
            is_active = EXCLUDED.is_active,
            enforce_https = EXCLUDED.enforce_https,
            dns_status = CASE WHEN EXCLUDED.dns_status <> 'pending' THEN EXCLUDED.dns_status ELSE central_organization_domains.dns_status END,
            tls_status = CASE WHEN EXCLUDED.tls_status <> 'pending' THEN EXCLUDED.tls_status ELSE central_organization_domains.tls_status END,
            updated_at = NOW();
        """,
        (
            org_id,
            clean_dom,
            portal_type or "admin",
            app_code or "edushamiit_admin",
            bool(is_primary),
            bool(is_active),
            bool(enforce_https),
            dns_status or "pending",
            tls_status or "pending",
            f"shamiit-central={secrets.token_hex(6)}",
        ),
        fetch=False,
    )


async def ensure_central_identity_membership(
    *,
    email: str,
    org_id: str,
    role_code: str = "admin",
    portal_scope: str = "admin",
    app_code: str = "edushamiit_admin",
    full_name: str = "",
    phone: str = "",
    auth_user_id: Optional[str] = None,
    external_user_id: Optional[str] = None,
    password: Optional[str] = None,
    department: str = "",
    designation: str = "",
    source_stack: str = "edushamiit",
    is_primary: bool = True,
    status: str = "active",
) -> Dict[str, Any]:
    clean_email = (email or "").strip().lower()
    if not clean_email or "@" not in clean_email:
        raise HTTPException(status_code=400, detail="Valid email is required for central identity")

    ext_uid = str(uuid.UUID(str(external_user_id).strip())) if external_user_id else None
    au_uid = str(uuid.UUID(str(auth_user_id).strip())) if auth_user_id else ext_uid

    if password and password.strip():
        ident = await exec_one(
            """
            INSERT INTO public.central_identities (
                auth_user_id, email, phone, full_name, password_hash, source_stack, status, updated_at
            ) VALUES (
                %s::uuid, %s, %s, %s, crypt(%s, gen_salt('bf')), %s, %s, NOW()
            )
            ON CONFLICT (LOWER(email)) WHERE deleted_at IS NULL DO UPDATE SET
                auth_user_id = COALESCE(EXCLUDED.auth_user_id, central_identities.auth_user_id),
                phone = COALESCE(NULLIF(EXCLUDED.phone, ''), central_identities.phone),
                full_name = COALESCE(NULLIF(EXCLUDED.full_name, ''), central_identities.full_name),
                password_hash = crypt(%s, gen_salt('bf')),
                status = COALESCE(NULLIF(EXCLUDED.status, ''), central_identities.status),
                updated_at = NOW()
            RETURNING id::text, auth_user_id::text, email, full_name, phone, mfa_enabled, status;
            """,
            (au_uid, clean_email, phone or "", full_name or clean_email.split("@")[0], password, source_stack, status or "active", password),
        )
    else:
        ident = await exec_one(
            """
            INSERT INTO public.central_identities (
                auth_user_id, email, phone, full_name, source_stack, status, updated_at
            ) VALUES (
                %s::uuid, %s, %s, %s, %s, %s, NOW()
            )
            ON CONFLICT (LOWER(email)) WHERE deleted_at IS NULL DO UPDATE SET
                auth_user_id = COALESCE(EXCLUDED.auth_user_id, central_identities.auth_user_id),
                phone = COALESCE(NULLIF(EXCLUDED.phone, ''), central_identities.phone),
                full_name = COALESCE(NULLIF(EXCLUDED.full_name, ''), central_identities.full_name),
                status = COALESCE(NULLIF(EXCLUDED.status, ''), central_identities.status),
                updated_at = NOW()
            RETURNING id::text, auth_user_id::text, email, full_name, phone, mfa_enabled, status;
            """,
            (au_uid, clean_email, phone or "", full_name or clean_email.split("@")[0], source_stack, status or "active"),
        )

    mem = await exec_one(
        """
        INSERT INTO public.central_identity_memberships (
            identity_id, org_id, external_user_id, role_code, portal_scope, app_code,
            department, designation, is_primary, status, updated_at
        ) VALUES (
            %s::uuid, %s::uuid, %s::uuid, %s, %s, %s,
            %s, %s,
            (%s::boolean AND NOT EXISTS (
                SELECT 1
                FROM public.central_identity_memberships ex
                WHERE ex.identity_id = %s::uuid
                  AND LOWER(ex.status) = 'active'
                  AND ex.is_primary = TRUE
                  AND NOT (ex.org_id = %s::uuid AND LOWER(ex.portal_scope) = LOWER(%s))
            )),
            %s, NOW()
        )
        ON CONFLICT (identity_id, org_id, portal_scope) DO UPDATE SET
            external_user_id = COALESCE(EXCLUDED.external_user_id, central_identity_memberships.external_user_id),
            role_code = COALESCE(NULLIF(EXCLUDED.role_code, ''), central_identity_memberships.role_code),
            app_code = COALESCE(NULLIF(EXCLUDED.app_code, ''), central_identity_memberships.app_code),
            department = COALESCE(NULLIF(EXCLUDED.department, ''), central_identity_memberships.department),
            designation = COALESCE(NULLIF(EXCLUDED.designation, ''), central_identity_memberships.designation),
            is_primary = CASE
                WHEN EXISTS (
                    SELECT 1
                    FROM public.central_identity_memberships ex
                    WHERE ex.identity_id = EXCLUDED.identity_id
                      AND LOWER(ex.status) = 'active'
                      AND ex.is_primary = TRUE
                      AND NOT (ex.org_id = EXCLUDED.org_id AND LOWER(ex.portal_scope) = LOWER(EXCLUDED.portal_scope))
                ) THEN central_identity_memberships.is_primary
                ELSE (central_identity_memberships.is_primary OR EXCLUDED.is_primary)
            END,
            status = COALESCE(NULLIF(EXCLUDED.status, ''), central_identity_memberships.status),
            updated_at = NOW()
        RETURNING id::text, org_id::text, external_user_id::text, role_code, portal_scope, app_code, status;
        """,
        (
            ident["id"],
            org_id,
            ext_uid,
            (role_code or "user").lower(),
            (portal_scope or "admin").lower(),
            app_code or "edushamiit_admin",
            department or "",
            designation or "",
            bool(is_primary),
            ident["id"],
            org_id,
            (portal_scope or "admin").lower(),
            status or "active",
        ),
    )
    return {"identity": ident, "membership": mem}


async def reconcile_identity_for_email(email: str) -> Optional[Dict[str, Any]]:
    """
    On-demand PostgreSQL SP reconciliation for a normalized email across ALL
    organizations (master_partners, institutes, profiles, platform_users,
    master_users, invitations, and partner_applications), preserving 1:N
    multi-org memberships cleanly without clobbering existing primaries.
    """
    clean_email = (email or "").strip().lower()
    if not clean_email or "@" not in clean_email:
        return None
    try:
        from app.services.db_pool import call_sp
        res = await call_sp("fn_central_reconcile_identity_for_email", "%s", (clean_email,))
        return res if isinstance(res, dict) else None
    except Exception as exc:
        logger.warning("[central_identity] reconcile_identity_for_email warning (%s): %s", clean_email, exc)
        return None


async def sync_central_org_from_source(org_id: str) -> bool:
    """Synchronize an organization, its active domains, and owner membership via PostgreSQL SP."""
    clean_id = (org_id or "").strip()
    if not clean_id:
        return False
    try:
        from app.services.db_pool import call_sp
        return bool(await call_sp("fn_central_sync_org_from_source", "%s::UUID", (clean_id,)))
    except Exception as exc:
        logger.debug("[central_identity] sync_central_org_from_source warning (%s): %s", clean_id, exc)
        return False


async def list_identity_memberships(identity_id: str) -> List[Dict[str, Any]]:
    rows = await exec_sql(
        """
        SELECT
            m.id::text AS membership_id,
            m.org_id::text AS org_id,
            m.external_user_id::text AS external_user_id,
            m.role_code,
            m.portal_scope,
            m.app_code,
            m.department,
            m.designation,
            m.is_primary,
            m.status AS membership_status,
            o.name AS org_name,
            o.code AS org_code,
            o.org_type,
            o.status AS org_status,
            o.primary_domain AS org_domain,
            o.logo_url AS org_logo_url,
            o.parent_org_id::text AS parent_org_id,
            p.name AS parent_org_name,
            p.org_type AS parent_org_type,
            p.primary_domain AS parent_org_domain
        FROM public.central_identity_memberships m
        JOIN public.central_organizations o ON o.id = m.org_id AND o.deleted_at IS NULL
        LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id AND p.deleted_at IS NULL
        WHERE m.identity_id = %s::uuid
          AND LOWER(m.status) = 'active'
          AND LOWER(o.status) IN ('active', 'trial', 'pending_activation', 'pending', 'invited')
        ORDER BY m.is_primary DESC,
                 CASE o.org_type WHEN 'COMPANY_HQ' THEN 0 WHEN 'PARTNER' THEN 1 WHEN 'INSTITUTE' THEN 2 ELSE 3 END,
                 o.name ASC;
        """,
        (identity_id,),
    )
    return rows or []


async def resolve_domain_org(host: Optional[str]) -> Optional[Dict[str, Any]]:
    from app.services.domain_service import is_local_or_ip_host, is_reserved_platform_host, normalize_hostname

    clean = normalize_hostname(host)
    if not clean or is_local_or_ip_host(clean) or is_reserved_platform_host(clean):
        return None
    row = await exec_one(
        """
        SELECT
            d.id::text AS domain_id,
            d.domain,
            d.portal_type,
            d.app_code,
            d.is_active,
            d.enforce_https,
            d.dns_status,
            d.tls_status,
            o.id::text AS org_id,
            o.name AS org_name,
            o.code AS org_code,
            o.org_type,
            o.status AS org_status,
            o.logo_url AS org_logo_url,
            o.parent_org_id::text AS parent_org_id,
            o.root_partner_id::text AS root_partner_id,
            p.name AS parent_org_name,
            o.metadata_json
        FROM public.central_organization_domains d
        JOIN public.central_organizations o ON o.id = d.org_id AND o.deleted_at IS NULL
        LEFT JOIN public.central_organizations p ON p.id = o.parent_org_id AND p.deleted_at IS NULL
        WHERE LOWER(d.domain) = LOWER(%s)
          AND d.is_active = TRUE
        LIMIT 1;
        """,
        (clean,),
    )
    if row:
        return row
    # Fallback to legacy institute_domains / partner_domains lookup via domain_service
    from app.services.domain_service import resolve_tenant_by_host
    legacy = await resolve_tenant_by_host(clean)
    if legacy and legacy.get("institute_id"):
        return {
            "domain_id": legacy.get("domain_id"),
            "domain": legacy.get("domain") or clean,
            "portal_type": legacy.get("portal_type") or ("partner" if legacy.get("is_partner_domain") else "admin"),
            "app_code": "edushamiit_partners" if legacy.get("is_partner_domain") else "edushamiit_admin",
            "is_active": bool(legacy.get("is_active", True)),
            "enforce_https": bool(legacy.get("enforce_https", True)),
            "dns_status": legacy.get("dns_status") or "pending",
            "tls_status": legacy.get("tls_status") or "pending",
            "org_id": str(legacy.get("institute_id")),
            "org_name": legacy.get("company_name") or legacy.get("institute_name") or "",
            "org_code": legacy.get("partner_code") or legacy.get("institute_code") or "",
            "org_type": "PARTNER" if legacy.get("is_partner_domain") else "INSTITUTE",
            "org_status": legacy.get("subscription_status") or "active",
            "org_logo_url": legacy.get("logo_url"),
            "parent_org_id": settings.SHAMIIT_HQ_INSTITUTE_ID,
            "root_partner_id": legacy.get("partner_id"),
            "parent_org_name": "Shami Innovation & Technologies LLP",
            "metadata_json": legacy.get("branding") or {},
        }
    return None
