"""
SHAMIIT Master Company Portal & Partner Control Plane API (Supabase Auth + DB + Storage).
"""
from __future__ import annotations

import logging
import os
import time

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware

from app.config import settings
from app.routers import auth, leaderboard_hr, operations, partners, profile, storage, workspace
from app.services.db_pool import exec_one, exec_sql
from app.services.supabase_service import ensure_gotrue_user, ensure_storage_buckets

logger = logging.getLogger(__name__)

app = FastAPI(
    title="SHAMIIT Master Control Plane API",
    description="Company Main Website & EduSHAMIIT B2B Partner Management Platform (Supabase Powered)",
    version="1.1.0",
)

_CORS_REGEX = r"^https?://(localhost|127\.0\.0\.1|10\.0\.2\.2)(:\d+)?$|^https://([a-zA-Z0-9-]+\.)?shamiit\.com$"

app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=_CORS_REGEX,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.on_event("startup")
async def sync_seeded_supabase_auth_users():
    """Ensure seeded company accounts exist cleanly in Supabase GoTrue (`auth.users`) & Storage buckets exist."""
    if os.environ.get("TESTING") == "1":
        return
    await ensure_storage_buckets()
    seeds = [
        ("owner@shamiit.com", "ShamiitOwner#2026!", "Naresh Upadhyay"),
        ("ops@shamiit.com", "ShamiitOps#2026!", "Aarav Verma"),
    ]
    for email, pwd, name in seeds:
        try:
            row = await exec_one(
                "SELECT id::text, auth_user_id::text FROM public.master_users WHERE LOWER(email) = %s AND deleted_at IS NULL;",
                (email,),
            )
            if row and not row.get("auth_user_id"):
                await ensure_gotrue_user(email=email, password=pwd, full_name=name)
        except Exception as exc:
            logger.warning("Startup GoTrue seed sync skipped for %s: %s", email, exc)


@app.middleware("http")
async def record_api_latency(request: Request, call_next):
    t0 = time.perf_counter()
    response = await call_next(request)
    ms = round((time.perf_counter() - t0) * 1000.0, 2)
    if os.environ.get("TESTING") != "1" and request.url.path.startswith("/api/"):
        try:
            ip = request.client.host if request.client else "127.0.0.1"
            await exec_sql(
                "INSERT INTO public.api_request_logs (path, method, status_code, response_time_ms, ip_address) VALUES (%s, %s, %s, %s, %s);",
                (request.url.path[:200], request.method, response.status_code, ms, ip),
                fetch=False,
            )
        except Exception:
            pass
    return response


@app.get("/health")
async def health():
    db_row = await exec_one("SELECT 1 AS ok;")
    return {
        "status": "healthy" if db_row and db_row.get("ok") == 1 else "degraded",
        "service": "shamiit-master-api",
        "supabase_url": settings.SUPABASE_URL,
        "env": settings.APP_ENV,
    }


app.include_router(auth.router)
app.include_router(profile.router)
app.include_router(partners.router)
app.include_router(workspace.router)
app.include_router(leaderboard_hr.router)
app.include_router(operations.router)
app.include_router(storage.router)
