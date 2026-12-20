"""Atomic Redis Lua fixed-window rate limiter with bounded in-memory fallback."""

from __future__ import annotations

import logging
import threading
import time
from collections import deque
from typing import Deque, Dict

from fastapi import HTTPException

from app.cache.redis_client import get_redis

logger = logging.getLogger(__name__)

_FIXED_WINDOW_LUA = """
local current = redis.call('INCR', KEYS[1])
if current == 1 then
  redis.call('EXPIRE', KEYS[1], tonumber(ARGV[1]))
end
local ttl = redis.call('TTL', KEYS[1])
if ttl < 0 then
  redis.call('EXPIRE', KEYS[1], tonumber(ARGV[1]))
  ttl = tonumber(ARGV[1])
end
return {current, ttl}
"""

_mem_lock = threading.Lock()
_mem_buckets: Dict[str, Deque[float]] = {}
_MEM_MAX_KEYS = 10000
_last_redis_warn = 0.0


def _check_memory_fallback(key: str, limit: int, window: int, detail: str) -> None:
    now = time.monotonic()
    cutoff = now - float(window)
    with _mem_lock:
        if len(_mem_buckets) >= _MEM_MAX_KEYS and key not in _mem_buckets:
            # Evict expired or oldest bucket to bound memory strictly.
            stale = [k for k, dq in _mem_buckets.items() if not dq or dq[-1] < cutoff]
            for k in stale[:512]:
                _mem_buckets.pop(k, None)
            if len(_mem_buckets) >= _MEM_MAX_KEYS:
                first_key = next(iter(_mem_buckets), None)
                if first_key is not None:
                    _mem_buckets.pop(first_key, None)

        dq = _mem_buckets.setdefault(key, deque())
        while dq and dq[0] <= cutoff:
            dq.popleft()
        if len(dq) >= limit:
            raise HTTPException(status_code=429, detail=detail)
        dq.append(now)


async def check_rate_limit_key(
    key: str,
    limit: int,
    window: int,
    detail: str = "Too many requests. Please slow down.",
) -> None:
    """Enforce atomic Redis fixed-window limit; fall back to bounded memory window if Redis fails."""
    global _last_redis_warn
    try:
        rc = get_redis()
        if rc is not None:
            res = await rc.eval(_FIXED_WINDOW_LUA, 1, key, int(window))
            current = int(res[0]) if res else 1
            if current > limit:
                raise HTTPException(status_code=429, detail=detail)
            return
    except HTTPException:
        raise
    except Exception as exc:
        now = time.monotonic()
        if now - _last_redis_warn > 60:
            _last_redis_warn = now
            logger.warning("Redis rate limiter unavailable, using local fallback: %s", exc)

    _check_memory_fallback(key, limit, window, detail)


async def rate_limit(user_id: str, limit: int = 20, window: int = 86400):
    """Rate limit AI queries per user per day."""
    await check_rate_limit_key(
        f"rate_limit:{user_id}",
        limit=limit,
        window=window,
        detail=f"Daily AI query limit reached ({limit}/day). Try again tomorrow.",
    )


async def rate_limit_api(ip: str, limit: int = 60, window: int = 60):
    """Rate limit API requests per IP per minute."""
    await check_rate_limit_key(
        f"api_rate:{ip}",
        limit=limit,
        window=window,
        detail="Too many requests. Please slow down.",
    )
