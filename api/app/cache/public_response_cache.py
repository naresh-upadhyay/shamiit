"""
High-speed two-tier (in-process RAM + Redis) cache with single-flight coalescing,
ETag support, and pre-serialized JSON bytes for hot public read endpoints.
"""
from __future__ import annotations

import asyncio
import hashlib
import json
import os
import time
from typing import Any, Awaitable, Callable, Dict, Optional, Tuple

from fastapi import Request
from fastapi.responses import Response

from app.cache.redis_client import get_redis

# { cache_key: (expires_at_monotonic, json_bytes, etag) }
_MEM_CACHE: Dict[str, Tuple[float, bytes, str]] = {}
_INFLIGHT: Dict[str, asyncio.Task] = {}

_CACHE_CONTROL_HEADER = "public, max-age=3600, s-maxage=86400, stale-while-revalidate=86400"


def _compute_etag(raw_bytes: bytes) -> str:
    digest = hashlib.sha1(raw_bytes).hexdigest()[:16]
    return f'W/"{digest}"'


async def _load_and_store(
    key: str,
    fetcher: Callable[[], Awaitable[Any]],
    mem_ttl: int,
    redis_ttl: int,
) -> Tuple[bytes, str]:
    # 1. Try Redis first (skip when TESTING=1 to keep unit tests isolated)
    use_redis = os.environ.get("TESTING") != "1"
    if use_redis:
        try:
            rc = get_redis()
            if rc is not None:
                cached_str = await rc.get(key)
                if cached_str:
                    raw_bytes = cached_str.encode("utf-8")
                    etag = _compute_etag(raw_bytes)
                    _MEM_CACHE[key] = (time.monotonic() + mem_ttl, raw_bytes, etag)
                    return raw_bytes, etag
        except Exception:
            pass

    # 2. Fetch from DB and serialize once
    payload = await fetcher()
    raw_str = json.dumps(payload, default=str, separators=(",", ":"))
    raw_bytes = raw_str.encode("utf-8")
    etag = _compute_etag(raw_bytes)

    _MEM_CACHE[key] = (time.monotonic() + mem_ttl, raw_bytes, etag)
    if use_redis:
        try:
            rc = get_redis()
            if rc is not None:
                await rc.setex(key, redis_ttl, raw_str)
        except Exception:
            pass
    return raw_bytes, etag


async def get_cached_public_json_response(
    key: str,
    request: Request,
    fetcher: Callable[[], Awaitable[Any]],
    *,
    mem_ttl: int = 300,
    redis_ttl: int = 86400,
    cache_control: str = _CACHE_CONTROL_HEADER,
) -> Response:
    """Return a pre-serialized gzip-ready JSON Response (or 304) from RAM/Redis."""
    now = time.monotonic()
    entry = _MEM_CACHE.get(key)
    if entry is not None and entry[0] > now:
        _, raw_bytes, etag = entry
    else:
        task = _INFLIGHT.get(key)
        if task is None:
            task = asyncio.create_task(_load_and_store(key, fetcher, mem_ttl, redis_ttl))
            _INFLIGHT[key] = task
        try:
            raw_bytes, etag = await task
        finally:
            if _INFLIGHT.get(key) is task:
                _INFLIGHT.pop(key, None)

    inm = (request.headers.get("if-none-match") or "").strip()
    if inm and inm == etag:
        return Response(
            status_code=304,
            headers={
                "ETag": etag,
                "Cache-Control": cache_control,
            },
        )

    return Response(
        content=raw_bytes,
        media_type="application/json",
        headers={
            "ETag": etag,
            "Cache-Control": cache_control,
        },
    )


async def invalidate_public_cache_prefix(prefix: str) -> None:
    """Clear matching keys from both local RAM and Redis."""
    for k in [k for k in list(_MEM_CACHE.keys()) if k.startswith(prefix)]:
        _MEM_CACHE.pop(k, None)
    if os.environ.get("TESTING") == "1":
        return
    try:
        rc = get_redis()
        if rc is None:
            return
        async for rkey in rc.scan_iter(match=f"{prefix}*"):
            await rc.delete(rkey)
    except Exception:
        pass
