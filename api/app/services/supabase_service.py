"""
Supabase Integration Service: GoTrue Auth + PostgREST + Supabase Storage API.
"""
from __future__ import annotations

import logging
from typing import Any, Dict, Optional

import httpx

from app.config import settings
from app.services.db_pool import exec_one, exec_sql

logger = logging.getLogger(__name__)


def _service_headers() -> Dict[str, str]:
    key = settings.SUPABASE_SERVICE_ROLE_KEY or settings.SUPABASE_ANON_KEY
    return {
        "apikey": key,
        "Authorization": f"Bearer {key}",
        "Content-Type": "application/json",
    }


def _anon_headers() -> Dict[str, str]:
    key = settings.SUPABASE_ANON_KEY or settings.SUPABASE_SERVICE_ROLE_KEY
    return {
        "apikey": key,
        "Content-Type": "application/json",
    }


async def ensure_gotrue_user(
    email: str,
    password: str,
    full_name: str = "",
    metadata: Optional[Dict[str, Any]] = None,
) -> Optional[str]:
    """Ensure a confirmed user exists in Supabase GoTrue (`auth.users`) and return UUID."""
    clean_email = email.strip().lower()
    existing_auth = await exec_one(
        "SELECT id::text FROM auth.users WHERE LOWER(email) = %s LIMIT 1;",
        (clean_email,),
    )
    if existing_auth and existing_auth.get("id"):
        uid = existing_auth["id"]
        await exec_sql(
            "UPDATE public.master_users SET auth_user_id = %s::uuid WHERE LOWER(email) = %s;",
            (uid, clean_email),
            fetch=False,
        )
        return uid

    url = f"{settings.SUPABASE_URL.rstrip('/')}/auth/v1/admin/users"
    payload = {
        "email": clean_email,
        "password": password,
        "email_confirm": True,
        "user_metadata": {
            "full_name": full_name,
            **(metadata or {}),
        },
    }
    try:
        async with httpx.AsyncClient(timeout=8.0) as client:
            resp = await client.post(url, headers=_service_headers(), json=payload)
            if resp.status_code in (200, 201):
                data = resp.json()
                uid = data.get("id")
                if uid:
                    await exec_sql(
                        "UPDATE public.master_users SET auth_user_id = %s::uuid WHERE LOWER(email) = %s;",
                        (uid, clean_email),
                        fetch=False,
                    )
                    return uid
            logger.warning("GoTrue admin create user status=%s body=%s", resp.status_code, resp.text[:250])
    except Exception as exc:
        logger.warning("GoTrue admin user provision failed: %s", exc)
    return None


async def gotrue_sign_in(email: str, password: str) -> Optional[Dict[str, Any]]:
    """Authenticate email/password via Supabase GoTrue `/auth/v1/token?grant_type=password`."""
    url = f"{settings.SUPABASE_URL.rstrip('/')}/auth/v1/token?grant_type=password"
    try:
        async with httpx.AsyncClient(timeout=8.0) as client:
            resp = await client.post(
                url,
                headers=_anon_headers(),
                json={"email": email.strip().lower(), "password": password},
            )
            if resp.status_code == 200:
                return resp.json()
            logger.info("GoTrue token rejected (%s): %s", resp.status_code, resp.text[:200])
            return None
    except Exception as exc:
        logger.warning("GoTrue unreachable: %s", exc)
        return None


async def gotrue_update_password(auth_user_id: str, new_password: str) -> bool:
    if not auth_user_id:
        return False
    url = f"{settings.SUPABASE_URL.rstrip('/')}/auth/v1/admin/users/{auth_user_id}"
    try:
        async with httpx.AsyncClient(timeout=8.0) as client:
            resp = await client.put(
                url,
                headers=_service_headers(),
                json={"password": new_password},
            )
            return resp.status_code in (200, 201)
    except Exception as exc:
        logger.warning("GoTrue password sync failed: %s", exc)
        return False


async def ensure_storage_buckets() -> None:
    """Create master Supabase Storage buckets cleanly via Storage API if missing."""
    base = settings.SUPABASE_URL.rstrip("/")
    buckets = [
        {"id": "master-assets", "name": "master-assets", "public": True, "file_size_limit": 52428800},
        {"id": "partner-agreements", "name": "partner-agreements", "public": True, "file_size_limit": 52428800},
        {"id": "avatars", "name": "avatars", "public": True, "file_size_limit": 10485760},
    ]
    try:
        async with httpx.AsyncClient(timeout=6.0) as client:
            for b in buckets:
                res = await client.post(f"{base}/storage/v1/bucket", headers=_service_headers(), json=b)
                if res.status_code in (400, 409):
                    await client.put(f"{base}/storage/v1/bucket/{b['id']}", headers=_service_headers(), json=b)
    except Exception as exc:
        logger.warning("Bucket creation skipped: %s", exc)


async def storage_upload_object(
    bucket: str,
    object_path: str,
    data: bytes,
    content_type: str = "application/octet-stream",
) -> Dict[str, Any]:
    """Upload raw bytes to Supabase Storage API via Kong gateway."""
    clean_path = object_path.lstrip("/")
    url = f"{settings.SUPABASE_URL.rstrip('/')}/storage/v1/object/{bucket}/{clean_path}"
    key = settings.SUPABASE_SERVICE_ROLE_KEY or settings.SUPABASE_ANON_KEY
    headers = {
        "apikey": key,
        "Authorization": f"Bearer {key}",
        "Content-Type": content_type or "application/octet-stream",
        "x-upsert": "true",
    }
    async with httpx.AsyncClient(timeout=30.0) as client:
        resp = await client.post(url, headers=headers, content=data)
        if resp.status_code not in (200, 201):
            raise RuntimeError(f"Supabase Storage upload failed ({resp.status_code}): {resp.text[:300]}")
        return resp.json()


async def storage_delete_object(bucket: str, object_path: str) -> bool:
    clean_path = object_path.lstrip("/")
    url = f"{settings.SUPABASE_URL.rstrip('/')}/storage/v1/object/{bucket}/{clean_path}"
    key = settings.SUPABASE_SERVICE_ROLE_KEY or settings.SUPABASE_ANON_KEY
    headers = {
        "apikey": key,
        "Authorization": f"Bearer {key}",
    }
    try:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.delete(url, headers=headers)
            return resp.status_code in (200, 204, 404)
    except Exception:
        return False


async def storage_download_object(bucket: str, object_path: str) -> bytes:
    """Download raw bytes from private Supabase Storage API via Kong gateway."""
    clean_path = object_path.lstrip("/")
    url = f"{settings.SUPABASE_URL.rstrip('/')}/storage/v1/object/{bucket}/{clean_path}"
    key = settings.SUPABASE_SERVICE_ROLE_KEY or settings.SUPABASE_ANON_KEY
    headers = {
        "apikey": key,
        "Authorization": f"Bearer {key}",
    }
    async with httpx.AsyncClient(timeout=30.0) as client:
        resp = await client.get(url, headers=headers)
        if resp.status_code != 200:
            raise RuntimeError(f"Supabase Storage download failed ({resp.status_code}): {resp.text[:300]}")
        return resp.content


import asyncio as _asyncio
import time as _time

_SUPABASE_HEALTH_CACHE: Optional[Dict[str, Any]] = None
_SUPABASE_HEALTH_TS: float = 0.0


async def probe_supabase_health(force: bool = False) -> Dict[str, Any]:
    """Check live health of Supabase GoTrue Auth, PostgREST DB API & Storage API (cached 60s)."""
    global _SUPABASE_HEALTH_CACHE, _SUPABASE_HEALTH_TS
    now = _time.monotonic()
    if not force and _SUPABASE_HEALTH_CACHE is not None and (now - _SUPABASE_HEALTH_TS) < 60.0:
        return dict(_SUPABASE_HEALTH_CACHE)

    base = settings.SUPABASE_URL.rstrip("/")
    result = {
        "auth_healthy": False,
        "rest_healthy": False,
        "storage_healthy": False,
        "kong_url": settings.SUPABASE_PUBLIC_URL,
    }
    try:
        async with httpx.AsyncClient(timeout=3.0) as client:
            async def _chk_auth() -> bool:
                r = await client.get(f"{base}/auth/v1/health", headers=_anon_headers())
                return r.status_code == 200

            async def _chk_rest() -> bool:
                r = await client.get(f"{base}/rest/v1/master_partners?select=id&limit=1", headers=_service_headers())
                if r.status_code >= 500:
                    r = await client.get(f"{base}/rest/v1/", headers=_anon_headers())
                return r.status_code in (200, 204)

            async def _chk_storage() -> bool:
                r = await client.get(f"{base}/storage/v1/status", headers=_anon_headers())
                return r.status_code == 200

            a_ok, r_ok, s_ok = await _asyncio.gather(
                _chk_auth(), _chk_rest(), _chk_storage(), return_exceptions=True
            )
            result["auth_healthy"] = bool(a_ok) if not isinstance(a_ok, Exception) else False
            result["rest_healthy"] = bool(r_ok) if not isinstance(r_ok, Exception) else False
            result["storage_healthy"] = bool(s_ok) if not isinstance(s_ok, Exception) else False
    except Exception as exc:
        logger.warning("Supabase probe failed: %s", exc)
    _SUPABASE_HEALTH_CACHE = dict(result)
    _SUPABASE_HEALTH_TS = now
    return result
