"""
SHAMIIT Master Control Plane & Enterprise Suite — FastAPI Entrypoint.
Unifies SHAMIIT Company Portal + Master Partner Control Plane + Full EduSHAMIIT Enterprise Modules.
"""
from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import time
import traceback
import uuid as _uuid_mod
from contextlib import asynccontextmanager
from typing import Any, Dict

from fastapi import FastAPI, HTTPException, Request, WebSocket
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import JSONResponse

from app.config import settings
from app.routers import (
    auth as master_auth,
    communication_payment_hub,
    identity as central_identity,
    leaderboard_hr,
    operations,
    partner_onboarding,
    partners,
    profile as master_profile,
    storage as master_storage,
    website_cms,
    workspace as master_workspace,
)
from app.api import (
    alerts,
    announcements,
    attendance,
    audit_logs,
    auth_users,
    broadcasts,
    calendar,
    calls,
    campus,
    chat,
    contact,
    departments,
    device_management,
    documents,
    finance,
    gis,
    hr_documents,
    hr_overview,
    hr_training,
    image,
    insights,
    leaderboard_xp,
    leaderboard_xp_modules,
    live_chat,
    live_meetings,
    lms,
    lookups,
    maintenance,
    message_queue,
    notices,
    onboarding,
    payment_bridge,
    payments,
    payments_management,
    public_domains,
    rag,
    recruitment,
    safety_compliance,
    shared,
    sms_gateway,
    space_booking,
    storage_profiles,
    superadmin,
    system_config,
    system_config_enterprise,
    tickets,
    voice,
    whiteboards,
    work_management,
)
from app.platform.router import router as platform_router


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Application lifespan manager with single-leader background workers."""
    print("SHAMIIT Master Control Plane API starting up...", flush=True)

    try:
        from app.services.supabase_client import start_vault_sync_scheduler
        asyncio.create_task(start_vault_sync_scheduler(120))
    except Exception as e:
        print(f"[Lifespan] Vault sync scheduler skipped: {e}", flush=True)

    from app.services.db_pool import reset_pool, try_acquire_worker_leader, exec_sql_sync
    try:
        exec_sql_sync(
            """
            UPDATE auth.users
            SET confirmation_token = COALESCE(confirmation_token, ''),
                email_change = COALESCE(email_change, ''),
                email_change_token_new = COALESCE(email_change_token_new, ''),
                recovery_token = COALESCE(recovery_token, '')
            WHERE confirmation_token IS NULL
               OR email_change IS NULL
               OR email_change_token_new IS NULL
               OR recovery_token IS NULL;
            """,
            fetch=False,
        )
    except Exception as _auth_fix_err:
        print(f"[Lifespan] auth.users NULL-string check skipped: {_auth_fix_err}", flush=True)
    is_bg_leader = os.environ.get("TESTING") != "1" and try_acquire_worker_leader("shamiit_master_bg_worker")

    if is_bg_leader:
        try:
            from app.services.minio_client import minio_client
            asyncio.create_task(asyncio.to_thread(minio_client.ensure_bucket_and_public_policy))
        except Exception as e:
            print(f"[Storage] Bucket init skipped: {e}", flush=True)

        try:
            from app.services.message_queue_worker import start_message_queue_workers
            await start_message_queue_workers()
        except Exception as e:
            print(f"[MessageQueue] Startup skipped: {e}", flush=True)

        try:
            from app.services.backup_restore_service import start_backup_scheduler
            asyncio.create_task(start_backup_scheduler(60))
        except Exception as e:
            print(f"[BackupScheduler] Startup skipped: {e}", flush=True)

        try:
            from app.services.contact_sla_worker import start_contact_sla_worker
            await start_contact_sla_worker()
        except Exception as e:
            print(f"[ContactSLA] Startup skipped: {e}", flush=True)

        if os.environ.get("TESTING") != "1":
            try:
                from app.services.antigravity_cli_service import start_keepalive_scheduler
                asyncio.create_task(start_keepalive_scheduler(14400))
            except Exception as _agy_err:
                print(f"[AntigravityKeepalive] Startup skipped: {_agy_err}", flush=True)

        try:
            from app.services.webhook_outbox import start_webhook_outbox_worker
            await start_webhook_outbox_worker()
        except Exception as e:
            print(f"[WebhookOutbox] Startup skipped: {e}", flush=True)

        try:
            from app.services.partner_provisioning_worker import start_partner_provisioning_worker
            await start_partner_provisioning_worker()
        except Exception as e:
            print(f"[PartnerProvisioningWorker] Startup skipped: {e}", flush=True)

        try:
            from app.services.reminder_worker import start_reminder_worker
            await start_reminder_worker(120)
        except Exception as e:
            print(f"[ReminderWorker] Startup skipped: {e}", flush=True)

        try:
            from app.services.notification_hub import start_notification_pg_notify_listener
            start_notification_pg_notify_listener()
        except Exception as e:
            print(f"[NotificationPGNotify] Startup skipped: {e}", flush=True)

        asyncio.create_task(_maintenance_housekeeping_loop())

        async def _documents_expiry_nightly_scheduler():
            from datetime import datetime, timedelta, timezone
            await asyncio.sleep(25)
            while True:
                try:
                    from app.api.documents import sweep_expired_documents_internal
                    res = await sweep_expired_documents_internal(None)
                    if res.get("trashed_count", 0) > 0:
                        print(f"[DocumentsExpiryScheduler] Auto-trashed {res['trashed_count']} expired document(s).", flush=True)
                except Exception as e:
                    print(f"[DocumentsExpiryScheduler] Sweep error: {e}", flush=True)
                ist = timezone(timedelta(hours=5, minutes=30))
                now_ist = datetime.now(ist)
                next_run = (now_ist + timedelta(days=1)).replace(hour=0, minute=5, second=0, microsecond=0)
                await asyncio.sleep(max(60.0, (next_run - now_ist).total_seconds()))

        async def _announcements_lifecycle_scheduler():
            await asyncio.sleep(10)
            while True:
                try:
                    from app.services.db_pool import call_sp
                    res = await call_sp("fn_platform_sync_announcement_lifecycle", "", ()) or {}
                    if isinstance(res, dict) and (res.get("published_count", 0) > 0 or res.get("expired_count", 0) > 0):
                        print(f"[AnnouncementsLifecycle] Synced: {res}", flush=True)
                    if isinstance(res, dict) and res.get("changed_public"):
                        try:
                            from app.routers.website_cms import _invalidate_seo_ssr_cache
                            await _invalidate_seo_ssr_cache()
                        except Exception:
                            pass
                        pub_ids = res.get("published_public_ids") or []
                        if pub_ids:
                            from app.platform.workspace import _schedule_announcement_broadcast
                            for aid in pub_ids:
                                try:
                                    await _schedule_announcement_broadcast(str(aid), is_public=True, status="published", notify_subscribers=True)
                                except Exception:
                                    pass
                except Exception as e:
                    print(f"[AnnouncementsLifecycle] Scheduler error: {e}", flush=True)
                await asyncio.sleep(30)

        if os.environ.get("TESTING") != "1":
            asyncio.create_task(_documents_expiry_nightly_scheduler())
            asyncio.create_task(_announcements_lifecycle_scheduler())

    _log_flusher_task = None
    _infra_push_task = None
    if os.environ.get("TESTING") != "1":
        _log_flusher_task = asyncio.create_task(_api_log_flusher_loop())
        try:
            from app.services.realtime_bus import realtime_bus
            realtime_bus.ensure_listener()
        except Exception as e:
            print(f"[RealtimeBus] Startup skipped: {e}", flush=True)
        try:
            from app.platform.infra_telemetry import start_infra_realtime_publisher
            _infra_push_task = start_infra_realtime_publisher()
        except Exception as e:
            print(f"[InfraRealtime] Publisher skipped: {e}", flush=True)

    yield
    if _infra_push_task is not None:
        _infra_push_task.cancel()
    if _log_flusher_task is not None:
        _log_flusher_task.cancel()
    try:
        from app.services.realtime_bus import realtime_bus
        await realtime_bus.stop_listener()
    except Exception:
        pass
    await _flush_api_log_batch(drain=True)
    reset_pool()
    print("SHAMIIT Master Control Plane API shutting down.", flush=True)


_is_prod = str(os.getenv("ENVIRONMENT") or settings.ENVIRONMENT or "").strip().lower() == "production"
app = FastAPI(
    title=settings.APP_NAME,
    version="2.0.0",
    description="SHAMIIT Company Owner Portal, Partner Control Plane, and Enterprise Suite API",
    lifespan=lifespan,
    docs_url=None if _is_prod else "/docs",
    redoc_url=None if _is_prod else "/redoc",
    openapi_url=None if _is_prod else "/openapi.json",
)

_SUPABASE_LOGGING_DISABLED_UNTIL = 0.0
_MAINT_CACHE = {"ts": 0.0, "global": False, "institutes": set()}
_API_LOG_QUEUE: asyncio.Queue = asyncio.Queue(maxsize=2000)


def invalidate_maintenance_cache():
    _MAINT_CACHE["ts"] = 0.0


_API_LOG_REDIS_KEY = "api:log:buffer"
_API_LOG_POP_LUA = """
local items = redis.call('LRANGE', KEYS[1], 0, tonumber(ARGV[1]) - 1)
if #items > 0 then
    redis.call('LTRIM', KEYS[1], tonumber(ARGV[1]), -1)
end
return items
"""


def _row_to_log_dict(item: Any) -> Dict[str, Any]:
    if isinstance(item, dict):
        return item
    if isinstance(item, str):
        try:
            parsed = json.loads(item)
            if isinstance(parsed, dict):
                return parsed
        except Exception:
            pass
    if isinstance(item, (tuple, list)) and len(item) >= 5:
        return {
            "path": item[0],
            "method": item[1],
            "status_code": item[2],
            "response_time_ms": item[3],
            "ip_address": item[4],
            "user_id": item[5] if len(item) > 5 else None,
            "partner_id": item[6] if len(item) > 6 else None,
            "institute_id": item[7] if len(item) > 7 else None,
            "request_host": item[8] if len(item) > 8 else None,
        }
    return {}


async def _flush_api_log_batch(drain: bool = False) -> None:
    global _SUPABASE_LOGGING_DISABLED_UNTIL
    if os.environ.get("TESTING") == "1" or time.time() < _SUPABASE_LOGGING_DISABLED_UNTIL:
        while drain and not _API_LOG_QUEUE.empty():
            try:
                _API_LOG_QUEUE.get_nowait()
            except asyncio.QueueEmpty:
                break
        return

    batch: list[Dict[str, Any]] = []
    limit = 2000 if drain else 500
    while len(batch) < limit:
        try:
            d = _row_to_log_dict(_API_LOG_QUEUE.get_nowait())
            if d:
                batch.append(d)
        except asyncio.QueueEmpty:
            break

    try:
        from app.cache.redis_client import get_redis
        rc = get_redis()
        if rc is not None and len(batch) < limit:
            raw_items = await rc.eval(_API_LOG_POP_LUA, 1, _API_LOG_REDIS_KEY, limit - len(batch))
            for raw in (raw_items or []):
                d = _row_to_log_dict(raw)
                if d:
                    batch.append(d)
    except Exception:
        pass

    if not batch:
        return
    try:
        from app.services.db_pool import call_sp
        await call_sp("sp_batch_insert_api_request_logs", "%s::JSONB", (json.dumps(batch),))
    except Exception:
        try:
            from app.services.db_pool import exec_many
            tuple_batch = [
                (
                    d.get("path", "/")[:255],
                    d.get("method", "GET")[:12],
                    int(d.get("status_code") or 200),
                    float(d.get("response_time_ms") or 0.0),
                    d.get("ip_address", "unknown")[:64],
                    d.get("user_id"),
                    d.get("partner_id"),
                    d.get("institute_id"),
                    d.get("request_host"),
                )
                for d in batch
            ]
            await exec_many(
                """
                INSERT INTO public.api_request_logs (
                    path, method, status_code, response_time_ms, ip_address, user_id,
                    partner_id, institute_id, request_host
                )
                VALUES (%s, %s, %s, %s, %s, %s::uuid, %s::uuid, %s::uuid, %s);
                """,
                tuple_batch,
            )
        except Exception:
            _SUPABASE_LOGGING_DISABLED_UNTIL = time.time() + 120


async def _api_log_flusher_loop() -> None:
    while True:
        try:
            await asyncio.sleep(5.0)
            await _flush_api_log_batch(drain=False)
        except asyncio.CancelledError:
            break
        except Exception:
            await asyncio.sleep(5.0)


async def _maintenance_housekeeping_loop() -> None:
    """Prune expired request logs and orphaned public enquiry uploads once per hour."""
    while True:
        try:
            await asyncio.sleep(3600)
            from app.services.db_pool import call_sp
            await call_sp("fn_prune_api_request_logs", "%s::INT", (30,))
            await call_sp("fn_prune_audit_logs", "%s::INT", (90,))
        except asyncio.CancelledError:
            break
        except Exception:
            pass
        try:
            from app.routers.website_cms import cleanup_orphaned_project_uploads
            await cleanup_orphaned_project_uploads(max_age_hours=24)
            from app.services.seo_disk_cache import cleanup_expired_snapshots
            await asyncio.to_thread(cleanup_expired_snapshots, 86400)
        except asyncio.CancelledError:
            break
        except Exception:
            pass


def _extract_client_ip_for_log(request: Request) -> str:
    """Resolve real client IP from trusted proxy headers with safe fallback."""
    real_ip = (request.headers.get("x-real-ip") or "").strip()
    if real_ip:
        return real_ip[:64]
    xff = (request.headers.get("x-forwarded-for") or "").strip()
    if xff:
        first_hop = xff.split(",")[0].strip()
        if first_hop:
            return first_hop[:64]
    return (request.client.host if request.client else "unknown")[:64]


def _safe_uuid_for_log(val: object) -> str | None:
    if not val:
        return None
    s = str(val).strip()
    if len(s) != 36:
        return None
    try:
        import uuid as _uuid
        _uuid.UUID(s)
        return s
    except Exception:
        return None


async def log_api_request_to_db(
    path: str,
    method: str,
    status_code: int,
    response_time_ms: float,
    ip_address: str,
    user_id: str | None = None,
    partner_id: str | None = None,
    institute_id: str | None = None,
    request_host: str | None = None,
):
    if os.environ.get("TESTING") == "1" or time.time() < _SUPABASE_LOGGING_DISABLED_UNTIL:
        return
    item_dict = {
        "path": path[:255],
        "method": method[:12],
        "status_code": int(status_code or 200),
        "response_time_ms": round(float(response_time_ms or 0.0), 2),
        "ip_address": (ip_address or "unknown")[:64],
        "user_id": _safe_uuid_for_log(user_id),
        "partner_id": _safe_uuid_for_log(partner_id),
        "institute_id": _safe_uuid_for_log(institute_id),
        "request_host": (request_host or "")[:120] or None,
    }
    try:
        from app.cache.redis_client import get_redis
        rc = get_redis()
        if rc is not None:
            await rc.rpush(_API_LOG_REDIS_KEY, json.dumps(item_dict))
            return
    except Exception:
        pass
    try:
        _API_LOG_QUEUE.put_nowait(item_dict)
    except asyncio.QueueFull:
        pass


_APP_START_TS = time.time()
_METRICS = {
    "requests_total": 0,
    "requests_5xx": 0,
    "duration_ms_sum": 0.0,
    "in_flight": 0,
}


def _redact_query_tokens(query: str) -> str:
    if not query:
        return ""
    return re.sub(
        r"(?i)(token|secret|key|password|authorization|guest_secret)=([^&]+)",
        r"\1=REDACTED",
        query,
    )


@app.middleware("http")
async def observability_request_id_and_metrics_middleware(request: Request, call_next):
    request_id = (request.headers.get("X-Request-ID") or "").strip() or _uuid_mod.uuid4().hex[:16]
    start_ns = time.perf_counter_ns()
    _METRICS["in_flight"] += 1
    status_code = 500
    try:
        response = await call_next(request)
        status_code = getattr(response, "status_code", 200)
        response.headers["X-Request-ID"] = request_id
        return response
    finally:
        elapsed_ms = (time.perf_counter_ns() - start_ns) / 1_000_000.0
        _METRICS["in_flight"] = max(0, _METRICS["in_flight"] - 1)
        _METRICS["requests_total"] += 1
        _METRICS["duration_ms_sum"] += elapsed_ms
        if status_code >= 500:
            _METRICS["requests_5xx"] += 1
        if os.getenv("LOG_JSON_ACCESS", "0").strip() == "1":
            logging.getLogger("shamiit.access").info(
                json.dumps(
                    {
                        "request_id": request_id,
                        "method": request.method,
                        "path": request.url.path,
                        "query": _redact_query_tokens(request.url.query),
                        "status": status_code,
                        "duration_ms": round(elapsed_ms, 2),
                    }
                )
            )


@app.middleware("http")
async def api_gateway_logging_middleware(request: Request, call_next):
    path = request.url.path
    if (
        not path.startswith("/api/")
        or path.startswith("/api/platform/api-gateway")
        or path.startswith("/api/platform/apis/logs")
        or (
            request.method in ("GET", "HEAD")
            and path.startswith("/api/public/website/")
        )
    ):
        return await call_next(request)

    start_time = time.time()
    status_code = 200
    try:
        response = await call_next(request)
        status_code = getattr(response, "status_code", 200)
        return response
    except Exception:
        status_code = 500
        raise
    finally:
        if os.environ.get("TESTING") != "1":
            elapsed_ms = (time.time() - start_time) * 1000.0
            ip_address = _extract_client_ip_for_log(request)
            request_host = (request.headers.get("host") or request.url.netloc or "").split(":")[0].lower().strip()
            user_id = None
            partner_id = None
            institute_id = None
            try:
                auth_header = request.headers.get("Authorization") or ""
                if auth_header.startswith("Bearer "):
                    from jose import jwt as jose_jwt
                    claims = jose_jwt.get_unverified_claims(auth_header[7:].strip())
                    user_id = _safe_uuid_for_log(claims.get("sub"))
                    partner_id = _safe_uuid_for_log(claims.get("partner_id"))
                    institute_id = _safe_uuid_for_log(claims.get("institute_id"))
            except Exception:
                pass
            await log_api_request_to_db(
                path,
                request.method,
                status_code,
                elapsed_ms,
                ip_address,
                user_id,
                partner_id=partner_id,
                institute_id=institute_id,
                request_host=request_host,
            )


@app.middleware("http")
async def add_request_host_middleware(request: Request, call_next):
    proto = request.headers.get("X-Forwarded-Proto", request.url.scheme)
    host = request.headers.get("Host", request.url.netloc)
    from app.middleware.auth import reset_request_host, set_request_host
    tok = set_request_host(f"{proto}://{host}")
    try:
        return await call_next(request)
    finally:
        reset_request_host(tok)


_IS_PROD_ENV = (os.getenv("ENVIRONMENT") or settings.ENVIRONMENT or "").strip().lower() == "production"
_CORS_ORIGIN_REGEX = re.compile(
    r"^https://([a-zA-Z0-9-]+\.)?shamiit\.com$"
    if _IS_PROD_ENV
    else r"^https?://(localhost|127\.0\.0\.1|10\.0\.2\.2|192\.168\.\d+\.\d+)(:\d+)?$|^https://([a-zA-Z0-9-]+\.)?shamiit\.com$"
)
_cors_origins_env = os.getenv("CORS_ALLOW_ORIGINS", "")
_cors_origins = [o.strip() for o in _cors_origins_env.split(",") if o.strip()] if _cors_origins_env else []


def _is_dynamic_origin_allowed(origin: str | None) -> bool:
    if not origin:
        return False
    if _CORS_ORIGIN_REGEX.match(origin) or origin in _cors_origins:
        return True
    try:
        from app.services.domain_service import is_origin_allowed_by_domain_registry_sync
        return is_origin_allowed_by_domain_registry_sync(origin)
    except Exception:
        return False


def _with_cors_headers(request: Request, response: JSONResponse) -> JSONResponse:
    origin = request.headers.get("origin")
    if _is_dynamic_origin_allowed(origin):
        response.headers["Access-Control-Allow-Origin"] = origin
        response.headers["Access-Control-Allow-Credentials"] = "true"
        response.headers["Vary"] = "Origin"
    return response


_EXPLICIT_CORS_METHODS = ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"]
_EXPLICIT_CORS_HEADERS = [
    "Authorization",
    "Content-Type",
    "Accept",
    "Origin",
    "X-Requested-With",
    "X-Onboarding-Token",
    "X-Institute-Id",
    "X-Org-ID",
    "X-Partner-Key",
    "X-Master-Sync-Secret",
    "apikey",
]


class DynamicCustomDomainCorsMiddleware:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        headers_dict = {k.decode("latin1").lower(): v.decode("latin1") for k, v in (scope.get("headers") or [])}
        origin = headers_dict.get("origin")
        is_dynamic = bool(
            origin
            and not _CORS_ORIGIN_REGEX.match(origin)
            and origin not in _cors_origins
            and _is_dynamic_origin_allowed(origin)
        )
        if not is_dynamic:
            await self.app(scope, receive, send)
            return
        if scope.get("method") == "OPTIONS":
            allowed_hdrs = ", ".join(_EXPLICIT_CORS_HEADERS).encode("latin1")
            resp_headers = [
                (b"access-control-allow-origin", origin.encode("latin1")),
                (b"access-control-allow-credentials", b"true"),
                (b"access-control-allow-methods", b"GET, POST, PUT, PATCH, DELETE, OPTIONS"),
                (b"access-control-allow-headers", allowed_hdrs),
                (b"access-control-max-age", b"600"),
                (b"vary", b"Origin"),
                (b"content-length", b"0"),
            ]
            await send({"type": "http.response.start", "status": 204, "headers": resp_headers})
            await send({"type": "http.response.body", "body": b""})
            return

        async def wrapped_send(message):
            if message["type"] == "http.response.start":
                hdrs = list(message.get("headers") or [])
                existing = {k.lower() for k, _ in hdrs}
                if b"access-control-allow-origin" not in existing:
                    hdrs.append((b"access-control-allow-origin", origin.encode("latin1")))
                    hdrs.append((b"access-control-allow-credentials", b"true"))
                    hdrs.append((b"vary", b"Origin"))
                message = {**message, "headers": hdrs}
            await send(message)

        await self.app(scope, receive, wrapped_send)


@app.exception_handler(HTTPException)
async def http_exception_handler(request: Request, exc: HTTPException):
    status_code = exc.status_code
    detail = exc.detail
    if status_code == 500:
        from app.services.pg_error_mapper import translate_wrapped_http_detail
        mapped = translate_wrapped_http_detail(detail)
        if mapped:
            status_code, detail = mapped
    return _with_cors_headers(request, JSONResponse(status_code=status_code, content={"success": False, "detail": detail}))


@app.exception_handler(RequestValidationError)
async def validation_exception_handler(request: Request, exc: RequestValidationError):
    return _with_cors_headers(request, JSONResponse(status_code=422, content={"success": False, "detail": str(exc.errors())}))


@app.middleware("http")
async def rate_limit_middleware(request: Request, call_next):
    try:
        from app.middleware.ddos_shield import ddos_shield_dispatch
        return await ddos_shield_dispatch(request, call_next)
    except Exception as exc:
        from app.services.pg_error_mapper import translate_db_exception
        mapped = translate_db_exception(exc)
        if mapped:
            status_code, detail = mapped
            return _with_cors_headers(request, JSONResponse(status_code=status_code, content={"success": False, "detail": detail}))
        raise


@app.exception_handler(Exception)
async def global_exception_handler(request: Request, exc: Exception):
    from app.services.pg_error_mapper import translate_db_exception
    mapped = translate_db_exception(exc)
    if mapped:
        status_code, detail = mapped
        return _with_cors_headers(request, JSONResponse(status_code=status_code, content={"success": False, "detail": detail}))
    payload: dict = {"success": False, "detail": "Internal Server Error"}
    if settings.DEBUG and (settings.ENVIRONMENT or "production").lower() != "production":
        payload["traceback"] = traceback.format_exc()
    return _with_cors_headers(request, JSONResponse(status_code=500, content=payload))


app.add_middleware(GZipMiddleware, minimum_size=1000)
app.add_middleware(
    CORSMiddleware,
    allow_origins=_cors_origins,
    allow_origin_regex=_CORS_ORIGIN_REGEX.pattern,
    allow_credentials=True,
    allow_methods=_EXPLICIT_CORS_METHODS,
    allow_headers=_EXPLICIT_CORS_HEADERS,
    expose_headers=["Retry-After", "X-DDoS-Shield"],
)
app.add_middleware(DynamicCustomDomainCorsMiddleware)


# 1. Master Control Plane & Central Identity / Payment / SMS Hubs
app.include_router(central_identity.router)
app.include_router(communication_payment_hub.router)
app.include_router(master_auth.router)
app.include_router(partners.router)
app.include_router(master_profile.router)
app.include_router(master_storage.router)
app.include_router(master_workspace.router)
app.include_router(operations.router)
app.include_router(leaderboard_hr.router)
app.include_router(website_cms.router)

# 2. EduSHAMIIT Enterprise & Platform Parity Routers
app.include_router(public_domains.router, prefix="/api", tags=["Public Tenant Domains"])
app.include_router(auth_users.router, prefix="/api/auth", tags=["Authentication & User Admin"])
app.include_router(shared.router, prefix="/api", tags=["Shared Workspace"])
app.include_router(chat.router, prefix="/api/chat", tags=["AI Chat"])
app.include_router(chat.router, prefix="/api/v1/ai", tags=["AI Assistant v1"])
app.include_router(voice.router, prefix="/api/chat", tags=["Voice"])
app.include_router(image.router, prefix="/api/chat", tags=["Image"])
app.include_router(rag.router, prefix="/api/rag", tags=["RAG"])
app.include_router(documents.router, prefix="/api/documents", tags=["Documents"])
app.include_router(documents.router, prefix="/api/v1/documents", tags=["Documents v1"])
app.include_router(storage_profiles.router, prefix="/api/storage-profiles", tags=["Storage Profiles"])
app.include_router(storage_profiles.router, prefix="/api/v1/storage-profiles", tags=["Storage Profiles v1"])
app.include_router(storage_profiles.router, prefix="/api/platform/storage-profiles", tags=["Platform Storage Profiles"])
app.include_router(superadmin.router, prefix="/api/admin/institutes", tags=["Institutes Admin"])
app.include_router(superadmin.vault_router, prefix="/api/admin", tags=["Vault Admin"])
app.include_router(audit_logs.router, prefix="/api/admin", tags=["Audit Logs"])
app.include_router(tickets.router, prefix="/api/admin", tags=["Tickets"])
app.include_router(announcements.router, prefix="/api/admin/announcements", tags=["Announcements"])
app.include_router(message_queue.router, prefix="/api/announcements/message-queue", tags=["Message Queue"])
app.include_router(message_queue.router, prefix="/api/v1/announcements/message-queue", tags=["Message Queue v1"])
app.include_router(alerts.router, prefix="/api/admin/system-alerts", tags=["System Alerts"])
app.include_router(alerts.router, prefix="/api/alerts-notifications", tags=["Alerts & Notifications"])
app.include_router(system_config.router, prefix="/api/admin/system-config", tags=["System Configuration"])
app.include_router(system_config_enterprise.router, prefix="/api/admin/system-config", tags=["System Config Enterprise"])
app.include_router(insights.router, prefix="/api/admin/insights", tags=["AI Smart Insights"])
app.include_router(calls.router, prefix="/api", tags=["Calls"])
app.include_router(broadcasts.public_router, prefix="/api/broadcasts", tags=["Streaming & Broadcast OAuth"])
app.include_router(broadcasts.public_router, prefix="/api/v1/broadcasts", tags=["Streaming & Broadcast OAuth v1"])
app.include_router(broadcasts.router, prefix="/api/broadcasts", tags=["Streaming & Broadcast"])
app.include_router(broadcasts.router, prefix="/api/v1/broadcasts", tags=["Streaming & Broadcast v1"])
app.include_router(contact.router, prefix="/api/contact", tags=["Contact Us"])
app.include_router(live_chat.router, prefix="/api/live-chat", tags=["Live Chat & AI Support"])
app.include_router(live_chat.ws_router, tags=["Live Chat WebSocket"])
app.include_router(calendar.router, prefix="/api", tags=["Universal Calendar"])
app.include_router(calendar.router, prefix="/api/v1", tags=["Universal Calendar v1"])
app.include_router(notices.router, prefix="/api/notices", tags=["Notices & Circulars"])
app.include_router(lookups.router, prefix="/api/lookups", tags=["Lookup Management"])
app.include_router(lookups.router, prefix="/api/v1/lookups", tags=["Lookup Management v1"])
app.include_router(recruitment.public_router, prefix="/api/public/careers", tags=["Public Careers Portal"])
app.include_router(recruitment.public_router, prefix="/api/v1/public/careers", tags=["Public Careers Portal v1"])
app.include_router(recruitment.public_router, prefix="/api/recruitment/public", tags=["Public Careers Resumes Compatibility"])
app.include_router(recruitment.public_router, prefix="/api/v1/recruitment/public", tags=["Public Careers Resumes Compatibility v1"])
app.include_router(recruitment.router, prefix="/api/recruitment", tags=["HR Recruitment Management"])
app.include_router(recruitment.router, prefix="/api/v1/recruitment", tags=["HR Recruitment Management v1"])
app.include_router(onboarding.router, prefix="/api/onboarding", tags=["HR Onboarding Management"])
app.include_router(onboarding.router, prefix="/api/v1/onboarding", tags=["HR Onboarding Management v1"])
app.include_router(hr_documents.router, prefix="/api/hr", tags=["HR Policies & Documents"])
app.include_router(hr_documents.router, prefix="/api/v1/hr", tags=["HR Policies & Documents v1"])
app.include_router(hr_training.router, prefix="/api/training", tags=["HR Training & Learning"])
app.include_router(hr_training.router, prefix="/api/v1/training", tags=["HR Training & Learning v1"])
app.include_router(hr_overview.router, prefix="/api/hr/overview", tags=["HR Overview"])
app.include_router(hr_overview.router, prefix="/api/v1/hr/overview", tags=["HR Overview v1"])
app.include_router(work_management.router, prefix="/api/v1/work", tags=["Work Management v1"])
app.include_router(work_management.router, prefix="/api/work", tags=["Work Management"])
attendance.router.routes = [
    r for r in attendance.router.routes
    if "/attendance/insights/student" not in getattr(r, "path", "")
]
app.include_router(attendance.router, prefix="/api/attendance", tags=["Staff Attendance & Leave"])
app.include_router(attendance.router, prefix="/api/v1/attendance", tags=["Staff Attendance & Leave v1"])
app.include_router(attendance.router, prefix="/api", tags=["Staff Attendance & Leave Core"])
app.include_router(payments.router, prefix="/api/payments", tags=["Payments"])
app.include_router(payments.router, prefix="/api/v1/payments", tags=["Payments v1"])
payments_management.router.routes = [
    r for r in payments_management.router.routes
    if "/student-fees" not in getattr(r, "path", "")
]
app.include_router(payments_management.router, prefix="/api/payments-management", tags=["Corporate Payroll & Payments"])
app.include_router(payments_management.router, prefix="/api/v1/payments-management", tags=["Corporate Payroll & Payments v1"])
app.include_router(payments_management.router, prefix="/api/payment-management", tags=["Corporate Payroll & Payments Singular"])
app.include_router(payments_management.router, prefix="/api/v1/payment-management", tags=["Corporate Payroll & Payments Singular v1"])
app.include_router(payment_bridge.router, prefix="/api/payment-bridge", tags=["Payment Bridge"])
app.include_router(payment_bridge.router, prefix="/api/v1/payment-bridge", tags=["Payment Bridge v1"])
app.include_router(finance.router, prefix="/api/finance", tags=["Corporate Finance Suite"])
app.include_router(finance.router, prefix="/api/v1/finance", tags=["Corporate Finance Suite v1"])
app.include_router(campus.router, prefix="/api/campus", tags=["Offices & Facilities Management"])
app.include_router(campus.router, prefix="/api/v1/campus", tags=["Offices & Facilities Management v1"])
app.include_router(space_booking.router, prefix="/api/space-bookings", tags=["Meeting Room & Space Booking"])
app.include_router(space_booking.router, prefix="/api/v1/space-bookings", tags=["Meeting Room & Space Booking v1"])
app.include_router(maintenance.router, prefix="/api/maintenance", tags=["Facility Maintenance & Work Orders"])
app.include_router(maintenance.router, prefix="/api/v1/maintenance", tags=["Facility Maintenance & Work Orders v1"])
app.include_router(safety_compliance.router, prefix="/api/safety-compliance", tags=["Workplace Safety & Compliance"])
app.include_router(safety_compliance.router, prefix="/api/v1/safety-compliance", tags=["Workplace Safety & Compliance v1"])
app.include_router(device_management.router, prefix="/api/devices", tags=["Smart Office Devices & Control"])
app.include_router(device_management.router, prefix="/api/v1/devices", tags=["Smart Office Devices & Control v1"])
app.include_router(live_meetings.router, prefix="/api", tags=["Meetings & Video Syncs"])
app.include_router(whiteboards.router, prefix="/api", tags=["Collaborative Whiteboards"])
app.include_router(whiteboards.router, prefix="/api/v1", tags=["Collaborative Whiteboards v1"])
app.include_router(lms.router, prefix="/api/lms", tags=["Corporate LMS & Upskilling"])
app.include_router(lms.router, prefix="/api/v1/lms", tags=["Corporate LMS & Upskilling v1"])
app.include_router(departments.router, prefix="/api/departments", tags=["Departments SSOT"])
app.include_router(departments.router, prefix="/api/v1/departments", tags=["Departments SSOT v1"])
app.include_router(sms_gateway.router, prefix="/api/v1", tags=["SHAMIIT SMS Gateway v1"])
app.include_router(leaderboard_xp.router, prefix="/api/v1/xp", tags=["Leaderboard & XP v1"])
app.include_router(leaderboard_xp.router, prefix="/api/xp", tags=["Leaderboard & XP"])
app.include_router(leaderboard_xp_modules.router, prefix="/api/v1/xp", tags=["Leaderboard & XP Modules v1"])
app.include_router(leaderboard_xp_modules.router, prefix="/api/xp", tags=["Leaderboard & XP Modules"])
app.include_router(leaderboard_xp_modules.router, prefix="/api/v1", tags=["Leaderboard & XP Direct v1"])
app.include_router(gis.router, prefix="/api/gis", tags=["GIS Routing"])
app.include_router(gis.router, prefix="/api/v1/gis", tags=["GIS Routing v1"])
app.include_router(partner_onboarding.router, tags=["Partner Onboarding & Admin Lifecycle"])
app.include_router(platform_router, prefix="/api/platform", tags=["Platform Owner Administration"])
app.include_router(platform_router, prefix="/api/v1/platform", tags=["Platform Owner Administration v1"])


@app.websocket("/api/ws/events")
@app.websocket("/api/v1/ws/events")
async def ws_realtime_events(websocket: WebSocket):
    """Unified multi-worker Redis Pub/Sub event bus for notifications, messages, recruitment & infra."""
    from app.services.realtime_bus import realtime_bus
    await realtime_bus.handle_ws(websocket)


@app.websocket("/api/ws/documents/{doc_id}")
async def ws_documents_proxy(websocket: WebSocket, doc_id: str):
    from app.api.documents import handle_collab_websocket
    await handle_collab_websocket(websocket, doc_id)


@app.websocket("/api/ws/lms/{course_id}")
async def ws_lms_course_stream(websocket: WebSocket, course_id: str):
    await lms.handle_lms_ws(websocket, course_id)


@app.websocket("/ws/whiteboards/{whiteboard_id}")
@app.websocket("/api/ws/whiteboards/{whiteboard_id}")
async def ws_whiteboard_collab(websocket: WebSocket, whiteboard_id: str):
    """Authenticated real-time WebSocket for collaborative meeting whiteboard."""
    from app.services.whiteboard_ws import whiteboard_ws_manager
    await whiteboard_ws_manager.handle_connection(websocket, whiteboard_id)


@app.api_route("/livez", methods=["GET", "HEAD"])
@app.api_route("/api/livez", methods=["GET", "HEAD"])
async def livez():
    return {"status": "alive", "service": "shamiit-master-api", "uptime_seconds": round(time.time() - _APP_START_TS, 2)}


@app.api_route("/readyz", methods=["GET", "HEAD"])
@app.api_route("/api/readyz", methods=["GET", "HEAD"])
@app.api_route("/health", methods=["GET", "HEAD"])
@app.api_route("/api/health", methods=["GET", "HEAD"])
async def health():
    if os.getenv("TESTING", "").strip() == "1":
        return {"status": "healthy", "service": "shamiit-master-api", "version": "2.0.0", "mode": "testing"}
    from fastapi.responses import JSONResponse

    checks = {"db": "unknown", "redis": "unknown"}
    db_ok = False
    try:
        from app.services.db_pool import exec_sql

        rows = await asyncio.wait_for(exec_sql("SELECT 1 AS ok;"), timeout=2.5)
        db_ok = bool(rows)
        checks["db"] = "ok" if db_ok else "error"
    except Exception as exc:
        checks["db"] = f"error: {type(exc).__name__}"

    try:
        from app.cache.redis_client import get_redis

        rc = get_redis()
        if rc is not None:
            await asyncio.wait_for(rc.ping(), timeout=1.5)
            checks["redis"] = "ok"
        else:
            checks["redis"] = "disabled"
    except Exception as exc:
        checks["redis"] = f"degraded: {type(exc).__name__}"

    payload = {
        "status": "healthy" if db_ok else "unhealthy",
        "service": "shamiit-master-api",
        "version": "2.0.0",
        "checks": checks,
    }
    return JSONResponse(status_code=200 if db_ok else 503, content=payload)


@app.get("/metrics")
async def prometheus_metrics():
    from fastapi.responses import PlainTextResponse
    uptime = max(0.0, time.time() - _APP_START_TS)
    lines = [
        "# HELP shamiit_uptime_seconds Process uptime in seconds",
        "# TYPE shamiit_uptime_seconds gauge",
        f"shamiit_uptime_seconds {uptime:.2f}",
        "# HELP shamiit_http_requests_total Total HTTP requests handled",
        "# TYPE shamiit_http_requests_total counter",
        f"shamiit_http_requests_total {_METRICS['requests_total']}",
        "# HELP shamiit_http_5xx_total Total HTTP 5xx responses",
        "# TYPE shamiit_http_5xx_total counter",
        f"shamiit_http_5xx_total {_METRICS['requests_5xx']}",
        "# HELP shamiit_http_requests_in_flight Current in-flight HTTP requests",
        "# TYPE shamiit_http_requests_in_flight gauge",
        f"shamiit_http_requests_in_flight {_METRICS['in_flight']}",
        "# HELP shamiit_http_request_duration_ms_sum Sum of HTTP request latencies in ms",
        "# TYPE shamiit_http_request_duration_ms_sum counter",
        f"shamiit_http_request_duration_ms_sum {_METRICS['duration_ms_sum']:.2f}",
    ]
    return PlainTextResponse("\n".join(lines) + "\n", media_type="text/plain; version=0.0.4")
