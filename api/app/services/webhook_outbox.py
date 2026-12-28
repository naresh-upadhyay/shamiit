"""
Central Hub Transactional Webhook Outbox & Signed Delivery Worker
=================================================================
Dispatches HMAC-SHA256 signed events from SHAMIIT Master (Payment Bridge settlements,
SMS Gateway delivery updates, and Global SSO session revocations) to federated
downstream microservices (EduSHAMIIT Backend, Future Vertical Apps) with exponential backoff.
"""
from __future__ import annotations

import asyncio
import hashlib
import hmac
import json
import logging
import os
import urllib.parse
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

import httpx

from app.config import settings
from app.services.db_pool import exec_one, exec_sql

logger = logging.getLogger(__name__)

_WORKER_TASK: Optional[asyncio.Task] = None
_RETRY_DELAYS_SEC = [30, 120, 600, 1800, 7200]


def _signing_secret() -> str:
    return (
        (os.environ.get("MASTER_SYNC_SECRET") or "").strip()
        or (getattr(settings, "MASTER_SYNC_SECRET", "") or "").strip()
        or (getattr(settings, "WEBHOOK_SECRET", "") or "").strip()
        or (getattr(settings, "JWT_SECRET", "") or "").strip()
    )


def sign_webhook_payload(raw_body: bytes, secret: Optional[str] = None) -> str:
    key = (secret or _signing_secret()).encode("utf-8")
    digest = hmac.new(key, raw_body, hashlib.sha256).hexdigest()
    return f"sha256={digest}"


async def resolve_service_webhook_url(
    *,
    explicit_url: Optional[str] = None,
    org_id: Optional[str] = None,
    target_service: str = "edushamiit_backend",
    endpoint_path: str = "",
) -> Optional[str]:
    if explicit_url and explicit_url.strip():
        return explicit_url.strip()

    if org_id:
        row = await exec_one(
            """
            SELECT o.webhook_url, o.product_api_base_url, o.source_app, o.org_type
            FROM (
                SELECT webhook_url, product_api_base_url, app_code AS source_app, org_type
                FROM public.central_organizations
                WHERE id = %s::uuid AND deleted_at IS NULL
                LIMIT 1
            ) o;
            """,
            (org_id,),
        )
        if row:
            if (row.get("webhook_url") or "").strip():
                base = row["webhook_url"].strip().rstrip("/")
                return f"{base}{endpoint_path}" if endpoint_path and not base.endswith(endpoint_path) else base
            if (row.get("product_api_base_url") or "").strip() and endpoint_path:
                return f"{row['product_api_base_url'].strip().rstrip('/')}{endpoint_path}"

    cli = await exec_one(
        """
        SELECT webhook_url, base_url
        FROM public.central_service_clients
        WHERE client_code = %s AND is_active = TRUE
        LIMIT 1;
        """,
        (target_service,),
    )
    if cli:
        if (cli.get("webhook_url") or "").strip() and not endpoint_path:
            return cli["webhook_url"].strip()
        if (cli.get("base_url") or "").strip():
            base = cli["base_url"].strip().rstrip("/")
            return f"{base}{endpoint_path}" if endpoint_path else base

    env_base = (os.environ.get("EDUSHAMIIT_BACKEND_URL") or "").strip()
    if not env_base:
        sync_url = (os.environ.get("EDUSHAMIIT_EDGE_SYNC_URL") or "").strip()
        if sync_url:
            parsed = urllib.parse.urlparse(sync_url)
            if parsed.scheme and parsed.netloc:
                env_base = f"{parsed.scheme}://{parsed.netloc}"
    if env_base and endpoint_path:
        return f"{env_base.rstrip('/')}{endpoint_path}"
    return None


def _is_trusted_internal_target(url: str) -> bool:
    p2 = urllib.parse.urlparse(url)
    target_host = (p2.hostname or "").lower()
    for env_key in ("EDUSHAMIIT_BACKEND_URL", "EDUSHAMIIT_EDGE_SYNC_URL"):
        val = (os.environ.get(env_key) or "").strip()
        if val:
            p1 = urllib.parse.urlparse(val)
            if p1.netloc and p1.netloc == p2.netloc:
                return True
    if target_host in ("edushamiit-api", "edushamiit_api"):
        return True
    # Dynamically allow eduapi.<configured-platform-domain>
    for env_key in ("CENTRAL_LOGIN_URL", "MASTER_CONTROL_PLANE_URL", "PLATFORM_PUBLIC_DOMAIN", "SITE_URL", "PUBLIC_EDGE_HOST"):
        raw = (os.environ.get(env_key) or "").strip().lower()
        if not raw:
            continue
        ch = (urllib.parse.urlparse(raw if "://" in raw else f"https://{raw}").hostname or "").strip().lower()
        for pfx in ("www.", "master.", "api.", "eduapi."):
            if ch.startswith(pfx):
                ch = ch[len(pfx):]
                break
        if ch and "." in ch and target_host == f"eduapi.{ch}":
            return True
    return False


async def _attempt_delivery(outbox_row: Dict[str, Any]) -> bool:
    delivery_id = str(outbox_row["id"])
    target_url = str(outbox_row["target_url"] or "").strip()
    if not target_url:
        return False

    if not _is_trusted_internal_target(target_url):
        try:
            from app.core.ssrf import validate_external_url
            validate_external_url(target_url)
        except Exception as ssrf_exc:
            await exec_sql(
                """
                UPDATE public.central_webhook_outbox
                SET status = 'DEAD_LETTER',
                    attempts = attempts + 1,
                    last_error = %s,
                    updated_at = NOW()
                WHERE id = %s::uuid;
                """,
                (f"Blocked webhook URL: {ssrf_exc}", delivery_id),
                fetch=False,
            )
            return False

    payload_obj = outbox_row.get("payload")
    if isinstance(payload_obj, str):
        raw_bytes = payload_obj.encode("utf-8")
    else:
        raw_bytes = json.dumps(payload_obj or {}, separators=(",", ":"), default=str).encode("utf-8")

    secret = _signing_secret()
    sig = sign_webhook_payload(raw_bytes, secret)
    headers = {
        "Content-Type": "application/json",
        "X-Shamiit-Signature": sig,
        "X-Shamiit-Event": str(outbox_row.get("event_type") or ""),
        "X-Shamiit-Delivery-Id": delivery_id,
    }
    if secret and _is_trusted_internal_target(target_url):
        headers["X-Master-Sync-Secret"] = secret

    attempts = int(outbox_row.get("attempts") or 0) + 1
    max_attempts = int(outbox_row.get("max_attempts") or 6)
    http_code: Optional[int] = None
    err_msg: Optional[str] = None

    try:
        async with httpx.AsyncClient(timeout=5.0, follow_redirects=False) as client:
            resp = await client.post(target_url, content=raw_bytes, headers=headers)
        http_code = resp.status_code
        if 200 <= resp.status_code < 300:
            await exec_sql(
                """
                UPDATE public.central_webhook_outbox
                SET status = 'DELIVERED',
                    attempts = %s,
                    last_http_status = %s,
                    last_error = NULL,
                    delivered_at = NOW(),
                    updated_at = NOW()
                WHERE id = %s::uuid;
                """,
                (attempts, http_code, delivery_id),
                fetch=False,
            )
            return True
        err_msg = f"HTTP {resp.status_code}: {resp.text[:250]}"
    except Exception as exc:
        err_msg = str(exc)[:300]

    is_dead = attempts >= max_attempts
    delay_sec = _RETRY_DELAYS_SEC[min(attempts - 1, len(_RETRY_DELAYS_SEC) - 1)]
    next_retry = datetime.now(timezone.utc) + timedelta(seconds=delay_sec)
    await exec_sql(
        """
        UPDATE public.central_webhook_outbox
        SET status = %s,
            attempts = %s,
            last_http_status = %s,
            last_error = %s,
            next_retry_at = %s,
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        ("DEAD_LETTER" if is_dead else "RETRYING", attempts, http_code, err_msg, next_retry, delivery_id),
        fetch=False,
    )
    return False


async def enqueue_webhook_event(
    *,
    org_id: Optional[str],
    target_service: str,
    event_type: str,
    target_url: Optional[str],
    payload: Dict[str, Any],
    endpoint_path: str = "",
    deliver_immediately: bool = True,
) -> Optional[Dict[str, Any]]:
    resolved_url = await resolve_service_webhook_url(
        explicit_url=target_url,
        org_id=org_id,
        target_service=target_service,
        endpoint_path=endpoint_path,
    )
    if not resolved_url:
        return None

    row = await exec_one(
        """
        INSERT INTO public.central_webhook_outbox (
            org_id, target_service, event_type, target_url, payload, status
        ) VALUES (%s::uuid, %s, %s, %s, %s::jsonb, 'PENDING')
        RETURNING id::text, org_id::text, target_service, event_type, target_url, payload, status, attempts, max_attempts;
        """,
        (org_id, target_service, event_type, resolved_url, json.dumps(payload, default=str)),
    )
    if row and deliver_immediately and os.environ.get("TESTING") != "1":
        try:
            await _attempt_delivery(row)
        except Exception as exc:
            logger.warning("[WebhookOutbox] Immediate dispatch failed (%s): %s", event_type, exc)
    return row


async def process_webhook_outbox_batch(limit: int = 25) -> int:
    rows = await exec_sql(
        """
        SELECT id::text, org_id::text, target_service, event_type, target_url, payload, status, attempts, max_attempts
        FROM public.central_webhook_outbox
        WHERE status IN ('PENDING', 'RETRYING')
          AND next_retry_at <= NOW()
        ORDER BY next_retry_at ASC
        LIMIT %s;
        """,
        (limit,),
    )
    delivered = 0
    for r in (rows or []):
        if await _attempt_delivery(r):
            delivered += 1
    return delivered


async def replay_webhook_event(delivery_id: str) -> Dict[str, Any]:
    row = await exec_one(
        """
        UPDATE public.central_webhook_outbox
        SET status = 'PENDING', next_retry_at = NOW(), updated_at = NOW()
        WHERE id = %s::uuid
        RETURNING id::text, org_id::text, target_service, event_type, target_url, payload, status, attempts, max_attempts;
        """,
        (delivery_id,),
    )
    if not row:
        return {"found": False, "delivered": False}
    ok = await _attempt_delivery(row)
    fresh = await exec_one(
        "SELECT id::text, event_type, target_url, status, attempts, last_http_status, last_error, delivered_at FROM public.central_webhook_outbox WHERE id = %s::uuid;",
        (delivery_id,),
    )
    return {"found": True, "delivered": ok, "delivery": fresh}


async def _outbox_loop() -> None:
    while True:
        try:
            await process_webhook_outbox_batch(limit=25)
        except Exception as exc:
            logger.debug("[WebhookOutbox] Worker loop note: %s", exc)
        await asyncio.sleep(15)


async def start_webhook_outbox_worker() -> None:
    global _WORKER_TASK
    if _WORKER_TASK and not _WORKER_TASK.done():
        return
    _WORKER_TASK = asyncio.create_task(_outbox_loop())
