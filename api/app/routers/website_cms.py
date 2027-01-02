"""
SHAMIIT Dynamic Website CMS, Project Enquiries & Meeting Booking Router
=======================================================================
Powers all 10 multi-page public SHAMIIT screens dynamically from Supabase PostgreSQL:
  - Public Read APIs: `/api/public/website/*`
  - Public Form/Booking APIs: Start a Project, Attachments, Real Availability, Book/Cancel Meeting
  - Admin CMS APIs: `/api/platform/website/*` (RBAC-protected via require_platform_permission)
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import secrets
import time
import uuid
from datetime import date, datetime, time as dt_time, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any, Dict, List, Optional
from urllib.parse import unquote
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, File, HTTPException, Query, Request, UploadFile
from fastapi.responses import HTMLResponse, PlainTextResponse, RedirectResponse, Response
from pydantic import BaseModel, Field, field_validator

from app.cache.public_response_cache import (
    get_cached_public_json_response,
    invalidate_public_cache_prefix,
)
from app.cache.redis_client import get_redis
from app.services.seo_disk_cache import (
    PUBLIC_CACHE_CONTROL,
    PUBLIC_CACHE_TTL_SECONDS,
    get_snapshot_stats,
    mark_warmed_now,
    purge_snapshots,
    sanitize_host,
    write_snapshot,
)
from app.core.platform_security import record_platform_audit, require_platform_permission
from app.middleware.auth import get_public_base_url
from app.middleware.rate_limit import check_rate_limit_key

logger = logging.getLogger(__name__)
from app.services.db_pool import call_sp, exec_one, exec_sql

router = APIRouter()

PROJECT_UPLOAD_DIR = Path(os.environ.get("PROJECT_UPLOAD_DIR", "/app/storage/project_enquiries"))
PROJECT_UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
ALLOWED_EXTS = {".pdf", ".doc", ".docx", ".png", ".jpg", ".jpeg", ".webp", ".txt", ".zip"}
MAX_UPLOAD_BYTES = 10 * 1024 * 1024  # 10 MB

IST = ZoneInfo("Asia/Kolkata")


def _serialize_row(row: Optional[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
    if not row:
        return None
    out = {}
    for k, v in row.items():
        if isinstance(v, (datetime, date)):
            out[k] = v.isoformat()
        elif isinstance(v, Decimal):
            out[k] = float(v)
        else:
            out[k] = v
    return out


def _serialize_rows(rows: Optional[List[Dict[str, Any]]]) -> List[Dict[str, Any]]:
    return [_serialize_row(r) for r in (rows or []) if r]


async def _get_setting(key: str, default: Dict[str, Any]) -> Dict[str, Any]:
    row = await exec_one("SELECT value_json FROM public.website_settings WHERE setting_key = %s LIMIT 1;", (key,))
    if row and isinstance(row.get("value_json"), dict):
        merged = dict(default)
        merged.update(row["value_json"])
        return merged
    return dict(default)


# ============================================================================
# Pydantic Schemas
# ============================================================================
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def _validate_email(v: str) -> str:
    clean = (v or "").strip().lower()
    if not EMAIL_RE.match(clean):
        raise ValueError("Please provide a valid email address.")
    return clean


class ProjectEnquiryCreate(BaseModel):
    full_name: str = Field(..., min_length=2, max_length=120)
    email: str = Field(..., min_length=5, max_length=180)
    phone: Optional[str] = Field(None, max_length=40)
    company_name: Optional[str] = Field(None, max_length=160)
    project_type: str = Field(..., min_length=2, max_length=120)
    estimated_timeline: Optional[str] = Field(None, max_length=80)
    budget_range: Optional[str] = Field(None, max_length=80)
    project_details: str = Field(..., min_length=10, max_length=2000)
    attachments: List[Dict[str, Any]] = Field(default_factory=list)
    website_url: Optional[str] = None  # Honeypot

    @field_validator("email")
    @classmethod
    def check_email(cls, v: str) -> str:
        return _validate_email(v)


class MeetingBookingCreate(BaseModel):
    full_name: str = Field(..., min_length=2, max_length=120)
    email: str = Field(..., min_length=5, max_length=180)
    phone: Optional[str] = Field(None, max_length=40)
    company_name: Optional[str] = Field(None, max_length=160)
    meeting_purpose: str = Field(..., min_length=2, max_length=160)
    discussion_notes: str = Field(..., min_length=5, max_length=1000)
    booking_date: str = Field(..., description="YYYY-MM-DD")
    time_slot: str = Field(..., min_length=3, max_length=30)
    timezone: str = Field("Asia/Kolkata", max_length=60)
    website_url: Optional[str] = None  # Honeypot

    @field_validator("email")
    @classmethod
    def check_email(cls, v: str) -> str:
        return _validate_email(v)


class MeetingCancelRequest(BaseModel):
    email: str = Field(..., min_length=5, max_length=180)

    @field_validator("email")
    @classmethod
    def check_email(cls, v: str) -> str:
        return _validate_email(v)


class PageUpdateRequest(BaseModel):
    eyebrow: Optional[str] = None
    hero_title: Optional[str] = None
    hero_highlight: Optional[str] = None
    hero_subtitle: Optional[str] = None
    primary_cta_label: Optional[str] = None
    primary_cta_href: Optional[str] = None
    secondary_cta_label: Optional[str] = None
    secondary_cta_href: Optional[str] = None
    hero_image_url: Optional[str] = None
    trust_strip: Optional[List[Dict[str, Any]]] = None
    sections_json: Optional[Dict[str, Any]] = None
    seo_title: Optional[str] = None
    seo_description: Optional[str] = None
    canonical_path: Optional[str] = None
    is_published: Optional[bool] = None


class SettingUpdateRequest(BaseModel):
    value_json: Dict[str, Any]
    description: Optional[str] = None


class ProductUpsertRequest(BaseModel):
    product_key: str = Field(..., min_length=2, max_length=80)
    name: str = Field(..., min_length=2, max_length=120)
    category: str = Field(..., min_length=2, max_length=80)
    status: str = Field("Live")
    tier: str = Field("flagship")
    catalog_group: str = Field("dedicated_platform")
    is_purchasable: bool = False
    href: str = Field(..., min_length=1, max_length=255)
    external_url: Optional[str] = Field(None, max_length=500)
    external_label: Optional[str] = Field(None, max_length=120)
    short_desc: str = Field(..., min_length=5, max_length=400)
    full_desc: Optional[str] = None
    icon_name: str = Field("box")
    icon_color: str = Field("#853BFF")
    theme_class: str = Field("card-blue")
    badge_class: str = Field("badge-blue")
    image_url: Optional[str] = None
    is_featured: bool = True
    is_active: bool = True
    sort_order: int = 0

    @field_validator("catalog_group")
    @classmethod
    def check_catalog_group(cls, v: str) -> str:
        clean = (v or "dedicated_platform").strip().lower()
        if clean not in ("store", "dedicated_platform", "pipeline"):
            raise ValueError("catalog_group must be store, dedicated_platform, or pipeline")
        return clean


class StatusUpdateRequest(BaseModel):
    status: str = Field(..., min_length=2, max_length=40)
    admin_notes: Optional[str] = None
    meeting_link: Optional[str] = None
    license_key: Optional[str] = None
    refund_status: Optional[str] = None
    refund_amount: Optional[float] = None
    refund_reason: Optional[str] = None


class NewsletterSubscribeRequest(BaseModel):
    email: str = Field(..., min_length=5, max_length=180)
    full_name: Optional[str] = Field(None, max_length=120)
    source_page: Optional[str] = Field("announcements", max_length=80)
    subscription_scope: Optional[str] = Field("announcements", max_length=40)
    preferred_categories: Optional[List[str]] = None
    consent_given: bool = True
    require_verification: Optional[bool] = None
    website_url: Optional[str] = None  # Honeypot

    @field_validator("email")
    @classmethod
    def check_email(cls, v: str) -> str:
        return _validate_email(v)


class AnnouncementUnsubscribeRequest(BaseModel):
    token: str = Field(..., min_length=8, max_length=256)


class RedirectUpsertRequest(BaseModel):
    source_path: str = Field(..., min_length=1, max_length=500)
    target_path: str = Field(..., min_length=1, max_length=500)
    http_status: int = Field(301)
    rationale: Optional[str] = None
    is_active: bool = True


class ServiceUpsertRequest(BaseModel):
    service_key: str = Field(..., min_length=2, max_length=80)
    category_slug: str = Field(..., min_length=2, max_length=80)
    category_title: str = Field(..., min_length=2, max_length=160)
    category_eyebrow: Optional[str] = None
    name: str = Field(..., min_length=2, max_length=160)
    short_desc: str = Field(..., min_length=5, max_length=400)
    target_href: str = Field("/service/")
    icon_name: str = Field("code")
    icon_color: str = Field("#853BFF")
    is_featured: bool = False
    is_active: bool = True
    sort_order: int = 0


class IndustryUpsertRequest(BaseModel):
    industry_key: str = Field(..., min_length=2, max_length=80)
    title: str = Field(..., min_length=2, max_length=120)
    short_desc: str = Field(..., min_length=5, max_length=400)
    challenges: Optional[str] = None
    solutions_text: Optional[str] = None
    icon_name: str = Field("building")
    theme_class: str = Field("card-blue")
    image_url: Optional[str] = None
    related_links: List[Dict[str, Any]] = Field(default_factory=list)
    is_active: bool = True
    sort_order: int = 0


class PortfolioUpsertRequest(BaseModel):
    project_key: str = Field(..., min_length=2, max_length=80)
    title: str = Field(..., min_length=2, max_length=160)
    category: str = Field(..., min_length=2, max_length=80)
    tags: List[str] = Field(default_factory=list)
    status: str = Field("Live")
    short_desc: str = Field(..., min_length=5, max_length=500)
    outcome_text: Optional[str] = None
    tech_stack: List[str] = Field(default_factory=list)
    case_study_url: Optional[str] = None
    image_url: Optional[str] = None
    is_featured: bool = True
    is_active: bool = True
    sort_order: int = 0


class FaqUpsertRequest(BaseModel):
    faq_key: str = Field(..., min_length=2, max_length=80)
    category: str = Field("general", max_length=60)
    question: str = Field(..., min_length=5, max_length=300)
    answer: str = Field(..., min_length=5, max_length=2000)
    is_active: bool = True
    sort_order: int = 0


class TestimonialUpsertRequest(BaseModel):
    testimonial_key: str = Field(..., min_length=2, max_length=80)
    author_name: str = Field(..., min_length=2, max_length=120)
    author_role: str = Field(..., min_length=2, max_length=160)
    quote: str = Field(..., min_length=5, max_length=1500)
    category: str = Field("Verified Client", max_length=80)
    is_active: bool = True
    sort_order: int = 0


class BlogUpsertRequest(BaseModel):
    post_key: Optional[str] = Field(None, max_length=100)
    slug: Optional[str] = Field(None, max_length=160)
    title: str = Field(..., min_length=4, max_length=260)
    subtitle: Optional[str] = Field(None, max_length=320)
    category: str = Field("Engineering & AI", max_length=80)
    author_name: str = Field("SHAMIIT Engineering", max_length=120)
    author_role: str = Field("SHAMIIT Engineering Desk", max_length=120)
    author_bio: Optional[str] = Field(None, max_length=500)
    published_label: Optional[str] = Field(None, max_length=60)
    read_time: Optional[str] = Field(None, max_length=40)
    excerpt: str = Field(..., min_length=10, max_length=600)
    content_md: str = Field(..., min_length=20)
    tags: List[str] = Field(default_factory=list)
    cover_image_url: Optional[str] = None
    seo_title: Optional[str] = None
    seo_description: Optional[str] = None
    canonical_url: Optional[str] = None
    focus_keyword: Optional[str] = Field(None, max_length=120)
    allow_comments: bool = True
    moderation_mode: str = Field("auto_publish", max_length=24)
    ping_search_engines: bool = True
    is_featured: bool = False
    is_published: bool = True
    sort_order: int = 0

    @field_validator("moderation_mode")
    @classmethod
    def check_mod_mode(cls, v: str) -> str:
        val = (v or "auto_publish").strip().lower()
        return val if val in ("auto_publish", "pre_moderate") else "auto_publish"


class BlogCommentCreateRequest(BaseModel):
    author_name: str = Field(..., min_length=2, max_length=120)
    author_email: str = Field(..., min_length=5, max_length=180)
    author_website: Optional[str] = Field(None, max_length=300)
    comment_body: str = Field(..., min_length=2, max_length=4000)
    parent_id: Optional[str] = None
    website_hp: Optional[str] = None  # Honeypot

    @field_validator("author_email")
    @classmethod
    def check_comment_email(cls, v: str) -> str:
        return _validate_email(v)

    @field_validator("author_website")
    @classmethod
    def check_comment_website(cls, v: Optional[str]) -> Optional[str]:
        val = (v or "").strip()
        if not val:
            return None
        if not val.startswith(("http://", "https://")):
            val = f"https://{val}"
        if len(val) > 300 or " " in val:
            raise ValueError("Please enter a valid website URL.")
        return val


class BlogCommentModerationRequest(BaseModel):
    status: Optional[str] = Field(None, pattern="^(approved|pending|rejected|spam|hidden)$")
    is_pinned: Optional[bool] = None
    comment_body: Optional[str] = Field(None, min_length=2, max_length=4000)


class BlogCommentStaffReplyRequest(BaseModel):
    comment_body: str = Field(..., min_length=2, max_length=4000)
    author_role: Optional[str] = Field("SHAMIIT Editorial", max_length=80)


class BlogCommentBulkRequest(BaseModel):
    comment_ids: List[str] = Field(..., min_length=1, max_length=100)
    action: str = Field(..., pattern="^(approve|hide|spam|reject|delete)$")


_LEGACY_REPLY_RE = re.compile(
    r"(?:\r?\n)*\s*(?:Partner With SHAMIIT|Leave a Reply\s*Cancel reply)[\s\S]*$",
    re.IGNORECASE,
)


def _strip_legacy_reply_tail(md: str) -> str:
    return _LEGACY_REPLY_RE.sub("", md or "").strip()


def _slugify_blog(raw: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", (raw or "").strip().lower()).strip("-")
    return s[:140] or f"post-{secrets.token_hex(4)}"


def _estimate_read_time(md: str) -> str:
    words = len(re.findall(r"\b\w+\b", md or ""))
    mins = max(1, (words + 199) // 200)
    return f"{mins} min read"


def _build_comment_tree(rows: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    by_id: Dict[str, Dict[str, Any]] = {}
    roots: List[Dict[str, Any]] = []
    for raw in rows:
        item = _serialize_row(raw)
        item["id"] = str(item.get("id") or "")
        item["parent_id"] = str(item["parent_id"]) if item.get("parent_id") else None
        item["replies"] = []
        by_id[item["id"]] = item
    for item in by_id.values():
        pid = item.get("parent_id")
        if pid and pid in by_id:
            by_id[pid]["replies"].append(item)
        else:
            roots.append(item)
    return roots


def _site_origin(request: Optional[Request] = None, configured_url: Optional[str] = None) -> str:
    """Resolve the active public website origin dynamically (request -> env -> DB setting)."""
    origin = get_public_base_url(request)
    if origin:
        return origin.rstrip("/")
    cfg = (configured_url or "").strip().rstrip("/")
    if cfg.startswith(("http://", "https://")):
        return cfg
    return ""


async def _ping_indexnow_urls(urls: List[str], request: Optional[Request] = None) -> Dict[str, Any]:
    """Notify Bing & IndexNow ecosystem immediately on publish/update (non-blocking)."""
    clean_urls = [u for u in urls if isinstance(u, str) and u.startswith("https://")]
    if not clean_urls:
        return {"attempted": False, "status": "skipped_no_urls"}
    if os.environ.get("TESTING") == "1":
        return {"attempted": False, "status": "skipped_test_env", "urls": clean_urls}

    cfg = await _get_setting(
        "seo_indexing",
        {"indexnow_key": "shamiit2026indexnow8f4c9a1e3b7d", "auto_ping_indexnow": True},
    )
    if not cfg.get("auto_ping_indexnow", True):
        return {"attempted": False, "status": "disabled"}

    from urllib.parse import urlparse
    origin = _site_origin(request)
    parsed_host = urlparse(origin or clean_urls[0]).netloc
    if not parsed_host:
        return {"attempted": False, "status": "skipped_no_host"}
    key = str(cfg.get("indexnow_key") or "shamiit2026indexnow8f4c9a1e3b7d").strip()
    payload = json.dumps({
        "host": parsed_host,
        "key": key,
        "keyLocation": f"{origin or ('https://' + parsed_host)}/{key}.txt",
        "urlList": clean_urls,
    }).encode("utf-8")

    def _send() -> str:
        import urllib.request
        import urllib.error
        req = urllib.request.Request(
            "https://api.indexnow.org/indexnow",
            data=payload,
            headers={"Content-Type": "application/json; charset=utf-8"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                return f"HTTP {resp.status}"
        except urllib.error.HTTPError as he:
            return f"HTTP {he.code}"
        except Exception as exc:
            return f"Network ({type(exc).__name__})"

    status = await asyncio.to_thread(_send)
    return {"attempted": True, "status": status, "urls": clean_urls}


class LegalDocUpdateRequest(BaseModel):
    badge: Optional[str] = None
    title: str = Field(..., min_length=3, max_length=200)
    subtitle: str = Field(..., min_length=5, max_length=400)
    effective_date: str = Field("2026", max_length=40)
    content_md: str = Field(..., min_length=20)
    seo_title: Optional[str] = None
    seo_description: Optional[str] = None
    is_published: bool = True


class ShopItemUpsertRequest(BaseModel):
    sku: str = Field(..., min_length=2, max_length=80)
    slug: str = Field(..., min_length=2, max_length=160)
    product_key: str = Field(..., min_length=2, max_length=80)
    title: str = Field(..., min_length=3, max_length=200)
    edition: str = Field("India Edition", max_length=120)
    category: str = Field("License or Activation Key", max_length=120)
    regular_price_inr: float = Field(..., ge=0)
    sale_price_inr: float = Field(..., ge=0)
    badge_text: Optional[str] = None
    short_desc: str = Field(..., min_length=5, max_length=500)
    full_desc: str = Field(..., min_length=5)
    features: List[str] = Field(default_factory=list)
    license_terms: List[str] = Field(default_factory=list)
    activation_steps: List[str] = Field(default_factory=list)
    image_url: Optional[str] = None
    is_active: bool = True
    sort_order: int = 0


class CartOrderLine(BaseModel):
    sku: str = Field(..., min_length=2, max_length=80)
    quantity: int = Field(1, ge=1, le=50)


class ShopOrderCreateRequest(BaseModel):
    customer_name: str = Field(..., min_length=2, max_length=120)
    customer_email: str = Field(..., min_length=5, max_length=180)
    customer_phone: str = Field(..., min_length=6, max_length=40)
    organization_name: Optional[str] = Field(None, max_length=160)
    billing_city: Optional[str] = Field(None, max_length=100)
    billing_country: str = Field("India", max_length=80)
    payment_method_pref: str = Field("UPI / Razorpay / Bank Transfer", max_length=100)
    items: List[CartOrderLine] = Field(..., min_length=1)
    notes: Optional[str] = Field(None, max_length=1000)
    website_url: Optional[str] = None  # Honeypot

    @field_validator("customer_email")
    @classmethod
    def check_email(cls, v: str) -> str:
        return _validate_email(v)


# ============================================================================
# 1. PUBLIC READ ENDPOINTS (/api/public/website/*)
# ============================================================================
def _strip_heavy_markdown_fields(payload: Dict[str, Any]) -> Dict[str, Any]:
    """Return a shallow-copied bootstrap payload omitting bulky full-article markdown."""
    if not payload:
        return {}
    lite = dict(payload)
    blogs = payload.get("blogs")
    if isinstance(blogs, list):
        lite["blogs"] = [
            {k: v for k, v in b.items() if k != "content_md"} if isinstance(b, dict) else b
            for b in blogs
        ]
    legal_docs = payload.get("legal_docs")
    if isinstance(legal_docs, list):
        lite["legal_docs"] = [
            {k: v for k, v in d.items() if k != "content_md"} if isinstance(d, dict) else d
            for d in legal_docs
        ]
    return lite


@router.get("/api/public/website/bootstrap", tags=["Public Website CMS"])
async def get_public_website_bootstrap(
    request: Request,
    lite: bool = Query(False, description="Omit bulky blog/legal markdown bodies for instant initial home load"),
):
    """Returns dynamic website snapshot powering public screens (RAM + Redis + Disk + ETag cached 24h)."""
    req_host = sanitize_host((_site_origin(request).split("://", 1)[-1] or "").split("/", 1)[0])
    snap_name = "bootstrap_lite.json" if lite else "bootstrap_full.json"

    async def _fetch():
        payload = await call_sp("fn_cms_public_bootstrap") or {}
        data = _strip_heavy_markdown_fields(payload) if lite else payload
        out = {"success": True, "data": data}
        write_snapshot(
            req_host,
            "api",
            json.dumps(out, default=str, separators=(",", ":")),
            route_path=snap_name,
        )
        return out

    cache_key = "pub_cms:bootstrap:lite" if lite else "pub_cms:bootstrap:full"
    return await get_cached_public_json_response(
        cache_key,
        request,
        _fetch,
        mem_ttl=300,
        redis_ttl=PUBLIC_CACHE_TTL_SECONDS,
        cache_control=PUBLIC_CACHE_CONTROL,
    )


@router.get("/api/public/website/page/{page_key}", tags=["Public Website CMS"])
async def get_public_website_page(page_key: str, request: Request):
    clean_pk = page_key.strip().lower()

    async def _fetch():
        row = await exec_one(
            "SELECT page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle, "
            "primary_cta_label, primary_cta_href, secondary_cta_label, secondary_cta_href, hero_image_url, "
            "trust_strip, sections_json, seo_title, seo_description, og_image_url, canonical_path "
            "FROM public.website_pages WHERE page_key = %s AND is_published = TRUE LIMIT 1;",
            (clean_pk,),
        )
        if not row:
            raise HTTPException(status_code=404, detail="Website page not found")
        return {"success": True, "data": _serialize_row(row)}

    return await get_cached_public_json_response(f"pub_cms:page:{clean_pk}", request, _fetch)


@router.get("/api/public/website/products", tags=["Public Website CMS"])
async def get_public_products(request: Request):
    async def _fetch():
        rows = await exec_sql("SELECT * FROM public.website_products WHERE is_active = TRUE ORDER BY sort_order ASC;")
        return {"success": True, "data": _serialize_rows(rows)}

    return await get_cached_public_json_response("pub_cms:products", request, _fetch)


@router.get("/api/public/website/services", tags=["Public Website CMS"])
async def get_public_services(request: Request):
    async def _fetch():
        rows = await exec_sql("SELECT * FROM public.website_services WHERE is_active = TRUE ORDER BY sort_order ASC;")
        return {"success": True, "data": _serialize_rows(rows)}

    return await get_cached_public_json_response("pub_cms:services", request, _fetch)


@router.get("/api/public/website/industries", tags=["Public Website CMS"])
async def get_public_industries(request: Request):
    async def _fetch():
        rows = await exec_sql("SELECT * FROM public.website_industries WHERE is_active = TRUE ORDER BY sort_order ASC;")
        return {"success": True, "data": _serialize_rows(rows)}

    return await get_cached_public_json_response("pub_cms:industries", request, _fetch)


@router.get("/api/public/website/portfolio", tags=["Public Website CMS"])
async def get_public_portfolio(request: Request, category: Optional[str] = Query(None)):
    clean_cat = (category or "").strip()
    if clean_cat and clean_cat.lower() not in ("all", "all projects"):
        async def _fetch_cat():
            rows = await exec_sql(
                "SELECT * FROM public.website_portfolio WHERE is_active = TRUE AND LOWER(category) = LOWER(%s) ORDER BY sort_order ASC;",
                (clean_cat,),
            )
            return {"success": True, "data": _serialize_rows(rows)}

        return await get_cached_public_json_response(f"pub_cms:portfolio:{clean_cat.lower()}", request, _fetch_cat)

    async def _fetch_all():
        rows = await exec_sql("SELECT * FROM public.website_portfolio WHERE is_active = TRUE ORDER BY sort_order ASC;")
        return {"success": True, "data": _serialize_rows(rows)}

    return await get_cached_public_json_response("pub_cms:portfolio:all", request, _fetch_all)


@router.get("/api/public/website/faqs", tags=["Public Website CMS"])
async def get_public_faqs(request: Request):
    async def _fetch():
        rows = await exec_sql("SELECT * FROM public.website_faqs WHERE is_active = TRUE ORDER BY sort_order ASC;")
        return {"success": True, "data": _serialize_rows(rows)}

    return await get_cached_public_json_response("pub_cms:faqs", request, _fetch)


@router.get("/api/public/website/blogs", tags=["Public Website CMS"])
async def get_public_blogs(request: Request, category: Optional[str] = Query(None)):
    clean_cat = (category or "all").strip().lower() or "all"

    async def _fetch():
        sql = """
            SELECT b.*,
                   COALESCE((
                       SELECT COUNT(*) FROM public.website_blog_comments c
                       WHERE c.post_id = b.id AND c.status = 'approved' AND c.deleted_at IS NULL
                   ), 0)::int AS comment_count
            FROM public.website_blog_posts b
            WHERE b.is_published = TRUE
        """
        params: List[Any] = []
        if clean_cat != "all":
            sql += " AND LOWER(b.category) = LOWER(%s)"
            params.append(clean_cat)
        sql += " ORDER BY b.sort_order ASC, b.published_at DESC;"
        rows = await exec_sql(sql, tuple(params) if params else None)
        return {"success": True, "data": _serialize_rows(rows)}

    return await get_cached_public_json_response(f"pub_cms:blogs:{clean_cat}", request, _fetch)


@router.get("/api/public/website/blogs/{slug}", tags=["Public Website CMS"])
async def get_public_blog_detail(slug: str, request: Request):
    clean = slug.strip().strip("/").lower()

    async def _fetch():
        row = await exec_one(
            """
            SELECT b.*,
                   COALESCE((
                       SELECT COUNT(*) FROM public.website_blog_comments c
                       WHERE c.post_id = b.id AND c.status = 'approved' AND c.deleted_at IS NULL
                   ), 0)::int AS comment_count
            FROM public.website_blog_posts b
            WHERE b.is_published = TRUE AND (LOWER(b.slug) = LOWER(%s) OR LOWER(b.post_key) = LOWER(%s))
            LIMIT 1;
            """,
            (clean, clean),
        )
        if not row:
            raise HTTPException(status_code=404, detail="Blog post not found.")
        data = _serialize_row(row)
        data["content_md"] = _strip_legacy_reply_tail(data.get("content_md") or "")
        return {"success": True, "data": data}

    return await get_cached_public_json_response(f"pub_cms:blog:{clean}", request, _fetch)


@router.get("/api/public/website/blogs/{slug}/comments", tags=["Public Website CMS"])
async def get_public_blog_comments(
    slug: str,
    sort: str = Query("newest", pattern="^(newest|oldest|top)$"),
):
    payload = await call_sp("fn_website_get_blog_comments", "%s, %s", (slug, sort)) or {}
    if not payload.get("found"):
        raise HTTPException(status_code=404, detail="Blog post not found.")
    flat = list(payload.get("comments") or [])
    tree = _build_comment_tree(flat)
    return {
        "success": True,
        "data": {
            "post_id": payload.get("post_id"),
            "slug": payload.get("slug"),
            "allow_comments": bool(payload.get("allow_comments", True)),
            "moderation_mode": payload.get("moderation_mode") or "auto_publish",
            "total": int(payload.get("total") or 0),
            "comments": tree,
            "flat_comments": flat,
        },
    }


@router.post("/api/public/website/blogs/{slug}/comments", tags=["Public Website CMS"])
async def post_public_blog_comment(slug: str, body: BlogCommentCreateRequest, request: Request):
    if body.website_hp and body.website_hp.strip():
        return {"success": True, "data": {"status": "approved", "message": "Comment received."}}

    client_ip = (request.headers.get("x-forwarded-for") or "").split(",")[0].strip() or (
        request.client.host if request.client else "127.0.0.1"
    )
    if os.environ.get("TESTING") != "1":
        await check_rate_limit_key(
            f"blog_comment:{client_ip}",
            limit=15,
            window=600,
            detail="Too many comments submitted in a short period. Please wait a few minutes.",
        )

    clean = slug.strip().strip("/")
    post = await exec_one(
        "SELECT id::text, slug, title, allow_comments, moderation_mode FROM public.website_blog_posts WHERE is_published = TRUE AND (LOWER(slug) = LOWER(%s) OR LOWER(post_key) = LOWER(%s)) LIMIT 1;",
        (clean, clean),
    )
    if not post:
        raise HTTPException(status_code=404, detail="Blog post not found.")
    if not post.get("allow_comments", True):
        raise HTTPException(status_code=403, detail="Comments are disabled for this article.")

    parent_id = None
    root_id = None
    if body.parent_id and body.parent_id.strip():
        parent_row = await exec_one(
            "SELECT id::text, root_id::text FROM public.website_blog_comments WHERE id::text = %s AND post_id = %s::uuid AND status = 'approved' AND deleted_at IS NULL LIMIT 1;",
            (body.parent_id.strip(), post["id"]),
        )
        if not parent_row:
            raise HTTPException(status_code=404, detail="Parent comment not found.")
        parent_id = parent_row["id"]
        root_id = parent_row.get("root_id") or parent_row["id"]

    # Basic URL-flood spam detection
    url_hits = len(re.findall(r"https?://", body.comment_body, re.IGNORECASE))
    if url_hits >= 4:
        comment_status = "spam"
    elif post.get("moderation_mode") == "pre_moderate":
        comment_status = "pending"
    else:
        comment_status = "approved"

    ua = (request.headers.get("user-agent") or "")[:300]
    row = await exec_one(
        """
        INSERT INTO public.website_blog_comments (
            post_id, parent_id, root_id, author_name, author_email, author_website,
            author_role, is_staff_reply, comment_body, status, source_ip, user_agent
        )
        VALUES (%s::uuid, %s::uuid, %s::uuid, %s, %s, %s, 'Reader', FALSE, %s, %s, %s, %s)
        RETURNING id::text, post_id::text, parent_id::text, root_id::text,
                  author_name, author_website, author_role, is_staff_reply,
                  comment_body, status, likes_count, is_pinned, created_at;
        """,
        (
            post["id"],
            parent_id,
            root_id,
            body.author_name.strip(),
            body.author_email,
            body.author_website,
            body.comment_body.strip(),
            comment_status,
            client_ip,
            ua,
        ),
    )
    if comment_status == "approved":
        await _invalidate_seo_ssr_cache()

    out = _serialize_row(row) or {}
    out["message"] = (
        "Your comment has been published."
        if comment_status == "approved"
        else "Thank you! Your comment has been submitted for editorial moderation."
    )
    return {"success": True, "data": out}


@router.post("/api/public/website/blogs/comments/{comment_id}/helpful", tags=["Public Website CMS"])
async def upvote_public_blog_comment(comment_id: str, request: Request):
    client_ip = (request.headers.get("x-forwarded-for") or "").split(",")[0].strip() or (
        request.client.host if request.client else "127.0.0.1"
    )
    if os.environ.get("TESTING") != "1":
        await check_rate_limit_key(f"blog_helpful:{client_ip}:{comment_id}", limit=3, window=3600, detail="Already marked helpful.")

    row = await exec_one(
        """
        UPDATE public.website_blog_comments
        SET likes_count = likes_count + 1, updated_at = NOW()
        WHERE id::text = %s AND status = 'approved' AND deleted_at IS NULL
        RETURNING id::text, likes_count;
        """,
        (comment_id.strip(),),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Comment not found.")
    return {"success": True, "data": _serialize_row(row)}


@router.get("/api/public/website/legal/{doc_key}", tags=["Public Website CMS"])
async def get_public_legal_doc(doc_key: str, request: Request):
    clean = doc_key.strip().strip("/").lower()

    async def _fetch():
        row = await exec_one(
            "SELECT * FROM public.website_legal_docs WHERE is_published = TRUE AND (doc_key = %s OR slug = %s) LIMIT 1;",
            (clean, clean),
        )
        if not row:
            raise HTTPException(status_code=404, detail="Legal document not found.")
        return {"success": True, "data": _serialize_row(row)}

    return await get_cached_public_json_response(f"pub_cms:legal:{clean}", request, _fetch)


@router.get("/api/public/website/testimonials", tags=["Public Website CMS"])
async def get_public_testimonials(request: Request):
    async def _fetch():
        rows = await exec_sql(
            "SELECT * FROM public.website_testimonials WHERE is_active = TRUE ORDER BY sort_order ASC;"
        )
        return {"success": True, "data": _serialize_rows(rows)}

    return await get_cached_public_json_response("pub_cms:testimonials", request, _fetch)


@router.get("/api/public/website/shop", tags=["Public Website CMS"])
async def get_public_shop_items(request: Request):
    async def _fetch():
        rows = await exec_sql(
            "SELECT * FROM public.website_shop_items WHERE is_active = TRUE ORDER BY sort_order ASC;"
        )
        return {"success": True, "data": _serialize_rows(rows)}

    return await get_cached_public_json_response("pub_cms:shop", request, _fetch)


@router.post("/api/public/website/shop-order", tags=["Public Website CMS"])
async def submit_shop_cart_order(body: ShopOrderCreateRequest, request: Request):
    """Creates a verified software license checkout order using authoritative DB pricing."""
    if body.website_url and body.website_url.strip():
        return {"success": True, "data": {"order_ref": "SHM-ORD-RECEIVED"}}

    skus = [line.sku.strip() for line in body.items]
    sku_rows = await exec_sql(
        "SELECT sku, slug, product_key, title, edition, sale_price_inr FROM public.website_shop_items "
        "WHERE is_active = TRUE AND sku = ANY(%s);",
        (skus,),
    )
    by_sku = {r["sku"]: r for r in (sku_rows or [])}
    if not by_sku:
        raise HTTPException(status_code=400, detail="No valid store items selected.")

    verified_items = []
    subtotal = 0.0
    for line in body.items:
        item = by_sku.get(line.sku.strip())
        if not item:
            raise HTTPException(status_code=400, detail=f"Unknown or inactive product SKU: {line.sku}")
        unit_price = float(item["sale_price_inr"])
        line_total = round(unit_price * line.quantity, 2)
        subtotal += line_total
        verified_items.append({
            "sku": item["sku"],
            "slug": item["slug"],
            "product_key": item["product_key"],
            "title": item["title"],
            "edition": item["edition"],
            "quantity": line.quantity,
            "unit_price_inr": unit_price,
            "line_total_inr": line_total,
        })

    order_ref = f"SHM-ORD-{secrets.randbelow(900000) + 100000}"
    row = await exec_one(
        """
        INSERT INTO public.website_cart_orders (
            order_ref, customer_name, customer_email, customer_phone,
            organization_name, billing_city, billing_country,
            payment_method_pref, items_json, subtotal_inr, notes, status
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s::jsonb,%s,%s,'pending_verification')
        RETURNING id::text, order_ref, customer_name, customer_email, subtotal_inr, status, created_at;
        """,
        (
            order_ref,
            body.customer_name.strip(),
            str(body.customer_email).strip().lower(),
            body.customer_phone.strip(),
            (body.organization_name or "").strip() or None,
            (body.billing_city or "").strip() or None,
            body.billing_country.strip(),
            body.payment_method_pref.strip(),
            json.dumps(verified_items),
            round(subtotal, 2),
            (body.notes or "").strip() or None,
        ),
    )
    try:
        from app.services.notification_hub import emit_notification
        await emit_notification(
            title=f"New Store Order [{order_ref}]",
            message=f"{body.customer_name.strip()} placed a store order for INR {round(subtotal, 2):,.0f} ({body.payment_method_pref.strip()}).",
            notif_type="shop_order",
            category="Store",
            priority="high",
            reference_id=str((row or {}).get("id") or "") or None,
            reference_type="shop_order",
            action_url="/platform/website?tab=3",
            portal_scope="platform",
            metadata={"order_ref": order_ref, "subtotal_inr": round(subtotal, 2)},
            dedupe_key=f"shop_order:{order_ref}",
        )
    except Exception:
        pass
    from app.services.db_pool import call_sp
    cms_support = await call_sp("fn_public_get_support_contact") or {}
    sup_phone = str(cms_support.get("phone") or "+91 95484 50539").strip()
    sup_email = str(cms_support.get("email") or "info@shamiit.com").strip()
    return {
        "success": True,
        "data": {
            **_serialize_row(row),
            "items": verified_items,
            "message": f"Order {order_ref} recorded! Our licensing desk ({sup_phone} / {sup_email}) will verify & dispatch your unique product activation key PDF shortly.",
        },
    }


@router.get("/api/public/website/shop-order/track", tags=["Public Website CMS"])
async def track_shop_order(
    order_ref: str = Query(..., min_length=4, max_length=64),
    email: str = Query(..., min_length=5, max_length=180),
):
    """Public self-service order tracker by order reference + billing email."""
    row = await exec_one(
        """
        SELECT order_ref, customer_name, customer_email, organization_name,
               subtotal_inr, status, payment_method_pref, items_json,
               license_key, refund_status, refund_amount, refund_reason, refunded_at,
               admin_notes, created_at, updated_at
        FROM public.website_cart_orders
        WHERE UPPER(order_ref) = UPPER(%s) AND LOWER(customer_email) = LOWER(%s)
        LIMIT 1;
        """,
        (order_ref.strip(), email.strip()),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Order not found for that order reference and email.")
    return {"success": True, "data": _serialize_row(row)}


@router.get("/api/public/website/careers/track", tags=["Public Website CMS"])
async def track_careers_application(
    application_reference: str = Query(..., min_length=3, max_length=80),
    email: str = Query(..., min_length=5, max_length=180),
):
    """Public self-service career application tracker."""
    import json
    from app.services.db_pool import call_sp
    res = await call_sp(
        "fn_recruitment_track_public_application",
        "%s, %s",
        (application_reference.strip(), email.strip()),
    ) or {}
    if isinstance(res, str):
        res = json.loads(res)
    if not res.get("found") or not res.get("data"):
        raise HTTPException(status_code=404, detail="Application not found for that reference ID and email.")
    return {"success": True, "data": _serialize_row(res["data"])}


@router.post("/api/public/website/newsletter", tags=["Public Website CMS"])
@router.post("/api/public/website/announcements/subscribe", tags=["Public Website CMS"])
async def subscribe_public_newsletter(body: NewsletterSubscribeRequest, request: Request):
    """Persist corporate announcement / product / talent email subscription with consent & verification."""
    if body.website_url and body.website_url.strip():
        return {"success": True, "message": "Subscribed.", "data": {"status": "subscribed"}}
    if not body.consent_given:
        raise HTTPException(status_code=400, detail="Consent is required to subscribe to SHAMIIT announcement updates.")
    clean_email = body.email.strip().lower()
    cats = body.preferred_categories or ["all"]
    cats_clean = [str(c).strip().lower() for c in cats if str(c).strip()] or ["all"]
    src_page = (body.source_page or "announcements").strip()
    require_ver = body.require_verification
    if require_ver is None:
        if src_page.lower() in ("announcements", "announcement_detail"):
            cfg_row = await exec_one(
                "SELECT sections_json FROM public.website_pages WHERE page_key = 'announcements' LIMIT 1;"
            )
            sec_cfg = (cfg_row or {}).get("sections_json") or {}
            if isinstance(sec_cfg, str):
                try:
                    sec_cfg = json.loads(sec_cfg)
                except Exception:
                    sec_cfg = {}
            require_ver = bool(sec_cfg.get("require_double_opt_in", True))
        else:
            require_ver = False

    src_domain = (
        request.headers.get("x-forwarded-host")
        or request.headers.get("host")
        or ""
    ).split(",")[0].strip().lower()
    row = await call_sp(
        "fn_public_subscribe_announcements",
        "%s, %s, %s, %s, %s::JSONB, %s, %s::BOOLEAN, %s::BOOLEAN",
        (
            clean_email,
            (body.full_name or "").strip() or None,
            src_page,
            (body.subscription_scope or "announcements").strip().lower(),
            json.dumps(cats_clean),
            src_domain or None,
            bool(body.consent_given),
            bool(require_ver),
        ),
    )
    if not isinstance(row, dict) or not row.get("success"):
        raise HTTPException(status_code=400, detail=(row or {}).get("error") or "Unable to process subscription")
    if os.environ.get("TESTING") != "1" and not row.get("already_subscribed"):
        try:
            if row.get("status") == "pending_verification":
                from app.services.announcement_broadcast_service import send_subscriber_verification_email
                asyncio.create_task(
                    send_subscriber_verification_email(row, site_origin=_site_origin(request))
                )
            else:
                from app.services.announcement_broadcast_service import send_subscriber_welcome_email
                asyncio.create_task(
                    send_subscriber_welcome_email(row, site_origin=_site_origin(request))
                )
        except Exception:
            pass
    if row.get("already_subscribed"):
        msg = "You are already verified and subscribed to SHAMIIT public announcements."
    elif row.get("status") == "pending_verification":
        msg = "Verification email sent! Please click the confirmation link in your inbox to activate alerts."
    else:
        msg = "Subscribed to SHAMIIT corporate announcement updates."
    return {"success": True, "message": msg, "data": row}


@router.get("/api/public/website/announcements/verify-subscription", tags=["Public Website CMS"])
async def verify_public_announcement_subscription_get(token: str = Query(..., min_length=8), request: Request = None):
    """Double opt-in email verification confirmation handler."""
    import html as htmllib
    res = await call_sp("fn_public_verify_announcement_subscription", "%s", (token.strip(),))
    ok = isinstance(res, dict) and bool(res.get("success"))
    accept = (request.headers.get("accept") or "").lower() if request else ""
    if "application/json" in accept and "text/html" not in accept:
        if not ok:
            raise HTTPException(status_code=404, detail="Invalid or expired verification token")
        return {"success": True, "data": res}
    if not ok:
        return HTMLResponse(
            "<!DOCTYPE html><html><body style='font-family:sans-serif;padding:48px;text-align:center;background:#f8fafc;'>"
            "<h2>Invalid or Expired Verification Link</h2><p>This verification link is no longer valid.</p>"
            "<p><a href='/announcements'>Return to Public Announcements</a></p></body></html>",
            status_code=404,
        )
    if os.environ.get("TESTING") != "1":
        try:
            from app.services.announcement_broadcast_service import send_subscriber_welcome_email
            asyncio.create_task(
                send_subscriber_welcome_email(res, site_origin=_site_origin(request))
            )
        except Exception:
            pass
    email_esc = htmllib.escape(str(res.get("email") or ""))
    return HTMLResponse(
        f"<!DOCTYPE html><html><body style='font-family:sans-serif;padding:48px;text-align:center;background:#f4f3ff;'>"
        f"<div style='max-width:520px;margin:0 auto;background:#fff;padding:32px;border-radius:16px;border:1px solid #e2e8f0;'>"
        f"<h2>Subscription Verified!</h2>"
        f"<p><strong>{email_esc}</strong> is now confirmed for official SHAMIIT corporate, product, partnership &amp; event announcements.</p>"
        f"<p style='margin-top:20px;'><a href='/announcements' style='color:#4f46e5;font-weight:700;'>Browse SHAMIIT Announcements &rarr;</a></p>"
        f"</div></body></html>",
        status_code=200,
    )


@router.post("/api/public/website/announcements/verify-subscription", tags=["Public Website CMS"])
async def verify_public_announcement_subscription_post(body: AnnouncementUnsubscribeRequest, request: Request):
    res = await call_sp("fn_public_verify_announcement_subscription", "%s", (body.token.strip(),))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail="Invalid or expired verification token")
    if os.environ.get("TESTING") != "1":
        try:
            from app.services.announcement_broadcast_service import send_subscriber_welcome_email
            asyncio.create_task(
                send_subscriber_welcome_email(res, site_origin=_site_origin(request))
            )
        except Exception:
            pass
    return {"success": True, "data": res}


@router.get("/api/public/website/announcements/unsubscribe", tags=["Public Website CMS"])
async def unsubscribe_public_announcements_get(token: str = Query(..., min_length=8), request: Request = None):
    """One-click email unsubscribe link handler."""
    import html as htmllib
    res = await call_sp("fn_public_unsubscribe_announcements", "%s", (token.strip(),))
    ok = isinstance(res, dict) and bool(res.get("success"))
    accept = (request.headers.get("accept") or "").lower() if request else ""
    if "application/json" in accept and "text/html" not in accept:
        if not ok:
            raise HTTPException(status_code=404, detail="Invalid or expired unsubscribe token")
        return {"success": True, "data": res}
    if not ok:
        return HTMLResponse(
            "<!DOCTYPE html><html><body style='font-family:sans-serif;padding:48px;text-align:center;background:#f8fafc;'>"
            "<h2>Invalid or Expired Unsubscribe Link</h2><p>This unsubscribe link is no longer valid.</p>"
            "<p><a href='/announcements'>Return to Public Announcements</a></p></body></html>",
            status_code=404,
        )
    email_esc = htmllib.escape(str(res.get("email") or ""))
    return HTMLResponse(
        f"<!DOCTYPE html><html><body style='font-family:sans-serif;padding:48px;text-align:center;background:#f4f3ff;'>"
        f"<div style='max-width:520px;margin:0 auto;background:#fff;padding:32px;border-radius:16px;border:1px solid #e2e8f0;'>"
        f"<h2>You've Been Unsubscribed</h2>"
        f"<p><strong>{email_esc}</strong> has been removed from SHAMIIT public announcement email alerts.</p>"
        f"<p style='margin-top:20px;'><a href='/announcements' style='color:#4f46e5;font-weight:700;'>Browse Public Announcements &rarr;</a></p>"
        f"</div></body></html>",
        status_code=200,
    )


@router.post("/api/public/website/announcements/unsubscribe", tags=["Public Website CMS"])
async def unsubscribe_public_announcements_post(body: AnnouncementUnsubscribeRequest):
    res = await call_sp("fn_public_unsubscribe_announcements", "%s", (body.token.strip(),))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=404, detail="Invalid or expired unsubscribe token")
    return {"success": True, "data": res}


@router.get("/api/public/website/announcements", tags=["Public Website CMS"])
async def list_public_announcements(
    request: Request,
    category: Optional[str] = Query(None),
    division: Optional[str] = Query(None),
    featured_only: Optional[bool] = Query(None),
    search: Optional[str] = Query(None),
    month: Optional[str] = Query(None, description="YYYY-MM archive month filter"),
    sort: str = Query("most_recent"),
    page: int = Query(1, ge=1),
    page_size: int = Query(10, ge=1, le=50),
):
    """Centralized SHAMIIT corporate announcements feed with divisions, featured items, categories & CMS config."""
    import hashlib as _hl
    try:
        sync_res = await call_sp("fn_platform_sync_announcement_lifecycle", "", ()) or {}
        if isinstance(sync_res, dict) and sync_res.get("changed_public"):
            await _invalidate_seo_ssr_cache()
    except Exception:
        pass
    raw_k = f"{category or ''}|{division or ''}|{featured_only}|{search or ''}|{month or ''}|{sort}|{page}|{page_size}"
    q_hash = _hl.sha1(raw_k.encode("utf-8")).hexdigest()[:16]

    async def _fetch():
        data, page_row = await asyncio.gather(
            call_sp(
                "fn_public_list_announcements",
                "%s, %s, %s, %s, %s::INT, %s::INT, %s, %s::BOOLEAN",
                (category, search, month, sort, page, page_size, division, featured_only),
            ),
            exec_one(
                "SELECT page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle, "
                "primary_cta_label, primary_cta_href, secondary_cta_label, secondary_cta_href, hero_image_url, "
                "trust_strip, sections_json, seo_title, seo_description, og_image_url, canonical_path "
                "FROM public.website_pages WHERE page_key = 'announcements' AND is_published = TRUE LIMIT 1;"
            ),
        )
        payload = data if isinstance(data, dict) else {"items": [], "featured_items": [], "total": 0, "archives": [], "category_counts": {}, "division_counts": {}}
        payload["page_config"] = _serialize_row(page_row) if page_row else None
        return {"success": True, "data": payload}

    return await get_cached_public_json_response(
        f"pub_cms:ann_list:{q_hash}",
        request,
        _fetch,
        mem_ttl=30,
        redis_ttl=300,
        cache_control="public, max-age=0, must-revalidate",
    )


@router.get("/api/public/website/announcements/{slug_or_id}", tags=["Public Website CMS"])
async def get_public_announcement_detail(slug_or_id: str, request: Request):
    """Single published public announcement detail by URL slug or UUID."""
    clean_slug = slug_or_id.strip().lower()

    async def _fetch():
        res, page_row = await asyncio.gather(
            call_sp("fn_public_get_announcement_by_slug", "%s", (slug_or_id.strip(),)),
            exec_one(
                "SELECT page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle, "
                "sections_json, seo_title, seo_description, canonical_path "
                "FROM public.website_pages WHERE page_key = 'announcements' AND is_published = TRUE LIMIT 1;"
            ),
        )
        if not isinstance(res, dict) or not res.get("found"):
            raise HTTPException(status_code=404, detail="Public announcement not found")
        return {
            "success": True,
            "data": {
                "item": res.get("item"),
                "related": res.get("related") or [],
                "page_config": _serialize_row(page_row) if page_row else None,
            },
        }

    return await get_cached_public_json_response(
        f"pub_cms:ann_detail:{clean_slug}",
        request,
        _fetch,
        mem_ttl=30,
        redis_ttl=300,
        cache_control="public, max-age=0, must-revalidate",
    )


class ShopRazorpayOrderRequest(BaseModel):
    order_ref: str = Field(..., min_length=4, max_length=64)
    customer_email: str = Field(..., min_length=5, max_length=180)


class ShopRazorpayVerifyRequest(BaseModel):
    order_ref: str = Field(..., min_length=4, max_length=64)
    razorpay_order_id: str = Field(..., min_length=4, max_length=120)
    razorpay_payment_id: str = Field(..., min_length=4, max_length=120)
    razorpay_signature: str = Field(..., min_length=16, max_length=256)


class ShopUnifiedCheckoutRequest(BaseModel):
    order_ref: str = Field(..., min_length=4, max_length=64)
    customer_email: str = Field(..., min_length=5, max_length=180)
    gateway_provider: Optional[str] = None


class ShopUnifiedVerifyRequest(BaseModel):
    order_ref: str = Field(..., min_length=4, max_length=64)
    gateway_provider: str = Field("RAZORPAY", max_length=32)
    gateway_order_id: Optional[str] = Field(None, max_length=120)
    payments_session_id: Optional[str] = Field(None, max_length=120)
    gateway_payment_id: str = Field(..., min_length=4, max_length=120)
    gateway_signature: Optional[str] = Field("", max_length=256)


@router.get("/api/public/website/payment-gateways", tags=["Public Website CMS"])
async def get_public_website_payment_gateways(request: Request):
    """Return enabled public store payment gateways and priority order without secrets."""
    async def _fetch():
        from app.services.payment_gateway_orchestrator import get_gateway_runtime_overview
        ov = await get_gateway_runtime_overview(refresh_vault=True)
        return {
            "success": True,
            "data": {
                "active_primary": ov["active_primary"],
                "priority_order": ov["priority_order"],
                "failover_enabled": ov["failover_enabled"],
                "allow_customer_gateway_choice": ov["allow_customer_gateway_choice"],
                "razorpay_configured": ov["razorpay_configured"],
                "zoho_configured": ov["zoho_configured"],
                "ordered_gateways": [
                    {
                        "provider": g["provider"],
                        "label": g["label"],
                        "enabled": g["enabled"],
                        "priority": g["priority"],
                        "configured": g["configured"],
                    }
                    for g in ov["ordered_gateways"]
                ],
            },
        }

    return await get_cached_public_json_response("pub_cms:pay_gateways", request, _fetch, redis_ttl=300)


@router.post("/api/public/website/shop-order/create-checkout", tags=["Public Website CMS"])
async def create_shop_prioritized_checkout(body: ShopUnifiedCheckoutRequest):
    """Initialize prioritized checkout session/order (Razorpay or Zoho Payments) for a Store order."""
    from app.services.payment_gateway_orchestrator import create_prioritized_checkout_session

    order_row = await exec_one(
        """
        SELECT id::text, order_ref, customer_name, customer_email, customer_phone, subtotal_inr, status
        FROM public.website_cart_orders
        WHERE order_ref = %s AND LOWER(customer_email) = LOWER(%s)
        LIMIT 1;
        """,
        (body.order_ref.strip(), body.customer_email.strip()),
    )
    if not order_row:
        raise HTTPException(status_code=404, detail="Store order not found for that order reference & email.")
    if str(order_row.get("status") or "").lower() in ("paid", "fulfilled", "completed"):
        raise HTTPException(status_code=400, detail="Order is already paid.")

    amount_inr = float(order_row.get("subtotal_inr") or 0)
    if amount_inr <= 0:
        raise HTTPException(status_code=400, detail="Order amount must be positive for online checkout.")

    session = await create_prioritized_checkout_session(
        amount_inr=amount_inr,
        currency="INR",
        reference_id=str(order_row["order_ref"]),
        description=f"SHAMIIT Store Order {order_row['order_ref']}",
        notes={
            "order_ref": str(order_row["order_ref"]),
            "customer_email": str(order_row["customer_email"]),
        },
        preferred_provider=body.gateway_provider,
    )
    return {
        "success": True,
        "data": {
            **session,
            "order_ref": order_row["order_ref"],
            "prefill": {
                "name": order_row.get("customer_name") or "",
                "email": order_row.get("customer_email") or "",
                "contact": order_row.get("customer_phone") or "",
            },
        },
    }


@router.post("/api/public/website/shop-order/verify-checkout", tags=["Public Website CMS"])
async def verify_shop_prioritized_checkout(body: ShopUnifiedVerifyRequest):
    """Verify Razorpay HMAC or Zoho Payments signature/status and mark Store order as paid."""
    import hashlib
    import hmac
    from app.services.payment_gateway_orchestrator import (
        normalize_provider_code,
        resolve_razorpay_credentials,
        verify_zoho_checkout_completion,
    )

    prov = normalize_provider_code(body.gateway_provider)
    gw_order = (body.gateway_order_id or "").strip()
    gw_sess = (body.payments_session_id or "").strip()
    gw_pay = body.gateway_payment_id.strip()

    if prov == "ZOHO_PAYMENTS":
        if not gw_sess:
            raise HTTPException(status_code=400, detail="payments_session_id is required for Zoho verification.")
        await verify_zoho_checkout_completion(
            payment_id=gw_pay,
            payments_session_id=gw_sess,
            signature=body.gateway_signature or "",
        )
        pref_label = f"Zoho Payments Paid ({gw_pay})"
    else:
        creds = resolve_razorpay_credentials(refresh_vault=True)
        if not creds["key_secret"]:
            raise HTTPException(status_code=503, detail="Razorpay secret is not configured.")
        expected = hmac.new(
            creds["key_secret"].encode("utf-8"),
            f"{gw_order}|{gw_pay}".encode("utf-8"),
            hashlib.sha256,
        ).hexdigest()
        if not hmac.compare_digest(expected, (body.gateway_signature or "").strip()):
            raise HTTPException(status_code=400, detail="Invalid payment signature.")
        pref_label = f"Razorpay Paid ({gw_pay})"

    updated = await exec_one(
        """
        UPDATE public.website_cart_orders
        SET status = 'paid',
            payment_gateway = %s,
            gateway_order_id = COALESCE(NULLIF(%s, ''), gateway_order_id),
            gateway_session_id = COALESCE(NULLIF(%s, ''), gateway_session_id),
            gateway_payment_id = COALESCE(NULLIF(%s, ''), gateway_payment_id),
            payment_method_pref = %s,
            updated_at = NOW()
        WHERE order_ref = %s
        RETURNING id::text, order_ref, customer_email, subtotal_inr, status, payment_gateway;
        """,
        (prov, gw_order, gw_sess, gw_pay, pref_label, body.order_ref.strip()),
    )
    if not updated:
        raise HTTPException(status_code=404, detail="Store order not found.")
    return {"success": True, "data": _serialize_row(updated)}


@router.post("/api/public/website/shop-order/create-razorpay-order", tags=["Public Website CMS"])
async def create_shop_razorpay_order(body: ShopRazorpayOrderRequest):
    """Initialize a Razorpay checkout order for an existing verified website_cart_orders record."""
    import httpx
    from app.platform.subscriptions import _resolve_razorpay_credentials

    order_row = await exec_one(
        """
        SELECT id::text, order_ref, customer_name, customer_email, customer_phone, subtotal_inr, status
        FROM public.website_cart_orders
        WHERE order_ref = %s AND LOWER(customer_email) = LOWER(%s)
        LIMIT 1;
        """,
        (body.order_ref.strip(), body.customer_email.strip()),
    )
    if not order_row:
        raise HTTPException(status_code=404, detail="Store order not found for that order reference & email.")
    if str(order_row.get("status") or "").lower() in ("paid", "fulfilled", "completed"):
        raise HTTPException(status_code=400, detail="Order is already paid.")

    creds = _resolve_razorpay_credentials()
    if not creds["key_id"] or not creds["key_secret"]:
        raise HTTPException(
            status_code=503,
            detail="Razorpay API keys are not configured in Platform Vault yet.",
        )

    amount_inr = float(order_row.get("subtotal_inr") or 0)
    if amount_inr <= 0:
        raise HTTPException(status_code=400, detail="Order amount must be positive for online checkout.")
    amount_paise = max(100, int(round(amount_inr * 100)))

    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            resp = await client.post(
                "https://api.razorpay.com/v1/orders",
                auth=(creds["key_id"], creds["key_secret"]),
                json={
                    "amount": amount_paise,
                    "currency": "INR",
                    "receipt": order_row["order_ref"],
                    "payment_capture": 1,
                    "notes": {
                        "order_ref": order_row["order_ref"],
                        "customer_email": order_row["customer_email"],
                    },
                },
            )
        if resp.status_code not in (200, 201):
            raise HTTPException(status_code=502, detail="Unable to initialize payment gateway order.")
        gw = resp.json()
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=502, detail="Payment gateway temporarily unreachable.")

    return {
        "success": True,
        "data": {
            "key_id": creds["key_id"],
            "order_id": gw.get("id"),
            "amount_paise": gw.get("amount") or amount_paise,
            "currency": gw.get("currency") or "INR",
            "order_ref": order_row["order_ref"],
            "prefill": {
                "name": order_row.get("customer_name") or "",
                "email": order_row.get("customer_email") or "",
                "contact": order_row.get("customer_phone") or "",
            },
        },
    }


@router.post("/api/public/website/shop-order/create-smart-collect", tags=["Public Website CMS"])
async def create_shop_smart_collect_va(body: ShopRazorpayOrderRequest):
    """Create a dedicated Razorpay Smart Collect Virtual Account (NEFT/RTGS/IMPS) for a Store order."""
    from app.platform.subscriptions import create_razorpay_smart_collect_virtual_account

    order_row = await exec_one(
        """
        SELECT id::text, order_ref, customer_name, customer_email, customer_phone, subtotal_inr, status
        FROM public.website_cart_orders
        WHERE order_ref = %s AND LOWER(customer_email) = LOWER(%s)
        LIMIT 1;
        """,
        (body.order_ref.strip(), body.customer_email.strip()),
    )
    if not order_row:
        raise HTTPException(status_code=404, detail="Store order not found for that order reference & email.")
    if str(order_row.get("status") or "").lower() in ("paid", "fulfilled", "completed"):
        raise HTTPException(status_code=400, detail="Order is already paid.")

    amount_inr = float(order_row.get("subtotal_inr") or 0)
    if amount_inr <= 0:
        raise HTTPException(status_code=400, detail="Order amount must be positive for Smart Collect.")

    va = await create_razorpay_smart_collect_virtual_account(
        scope="shop_order",
        reference_id=str(order_row["order_ref"]),
        amount_inr=amount_inr,
        description=f"SHAMIIT Store Order {order_row['order_ref']} (NEFT/RTGS/IMPS)",
        customer_name=str(order_row.get("customer_name") or "SHAMIIT Customer"),
        notes={"order_ref": str(order_row["order_ref"]), "customer_email": str(order_row["customer_email"])},
    )
    return {"success": True, "data": {**va, "order_ref": order_row["order_ref"], "amount_inr": amount_inr}}


@router.post("/api/public/website/shop-order/verify-razorpay", tags=["Public Website CMS"])
async def verify_shop_razorpay_payment(body: ShopRazorpayVerifyRequest):
    """Verify HMAC-SHA256 Razorpay signature and mark website_cart_orders record as paid."""
    import hashlib
    import hmac
    from app.platform.subscriptions import _resolve_razorpay_credentials

    creds = _resolve_razorpay_credentials()
    if not creds["key_secret"]:
        raise HTTPException(status_code=503, detail="Razorpay secret is not configured.")

    expected = hmac.new(
        creds["key_secret"].encode("utf-8"),
        f"{body.razorpay_order_id}|{body.razorpay_payment_id}".encode("utf-8"),
        hashlib.sha256,
    ).hexdigest()
    if not hmac.compare_digest(expected, body.razorpay_signature.strip()):
        raise HTTPException(status_code=400, detail="Invalid payment signature.")

    updated = await exec_one(
        """
        UPDATE public.website_cart_orders
        SET status = 'paid',
            payment_method_pref = CONCAT('Razorpay Paid (', %s, ')'),
            updated_at = NOW()
        WHERE order_ref = %s
        RETURNING id::text, order_ref, customer_email, subtotal_inr, status;
        """,
        (body.razorpay_payment_id.strip(), body.order_ref.strip()),
    )
    if not updated:
        raise HTTPException(status_code=404, detail="Store order not found.")
    return {"success": True, "data": _serialize_row(updated)}


# ============================================================================
# 2. PUBLIC "START A PROJECT" ENQUIRY + SECURE ATTACHMENT UPLOAD
# ============================================================================
def _verify_upload_magic(ext: str, data: bytes) -> bool:
    """Validate file signatures against declared extension to block disguised uploads."""
    if not data:
        return False
    if ext == ".pdf":
        return data.startswith(b"%PDF-")
    if ext == ".png":
        return data.startswith(b"\x89PNG\r\n\x1a\n")
    if ext in (".jpg", ".jpeg"):
        return data.startswith(b"\xff\xd8\xff")
    if ext == ".webp":
        return len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP"
    if ext in (".zip", ".docx"):
        return data.startswith((b"PK\x03\x04", b"PK\x05\x06"))
    if ext == ".doc":
        return data.startswith(b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1") or data.startswith(b"{\\rtf")
    if ext == ".txt":
        if b"\x00" in data:
            return False
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            return False
        lowered = text.lower()
        return "<script" not in lowered and "<?php" not in lowered
    return False


async def cleanup_orphaned_project_uploads(max_age_hours: int = 24) -> int:
    """Delete temp uploaded files older than max_age_hours that are not referenced by any enquiry."""
    if not PROJECT_UPLOAD_DIR.exists():
        return 0
    rows = await exec_sql(
        """
        SELECT DISTINCT elem->>'file_id' AS file_id
        FROM public.website_project_enquiries,
             jsonb_array_elements(COALESCE(attachments, '[]'::jsonb)) AS elem
        WHERE elem ? 'file_id';
        """
    ) or []
    referenced = {str(r["file_id"]) for r in rows if r.get("file_id")}
    cutoff = time.time() - (max_age_hours * 3600)
    removed = 0
    for p in PROJECT_UPLOAD_DIR.iterdir():
        if not p.is_file():
            continue
        if p.name in referenced:
            continue
        try:
            if p.stat().st_mtime < cutoff:
                p.unlink(missing_ok=True)
                removed += 1
        except Exception:
            pass
    return removed


async def _invalidate_seo_ssr_cache(
    host: Optional[str] = None,
    *,
    purge_cloudflare: bool = True,
) -> Dict[str, Any]:
    await invalidate_public_cache_prefix("pub_cms:")
    cleared_redis = 0
    try:
        from app.cache.redis_client import get_redis, invalidate_prefix
        for pref in ("seo_ssr:", "seo_redir:", "seo_feed:", "pub_cms:"):
            if os.environ.get("TESTING") != "1":
                rc = get_redis()
                if rc is not None:
                    async for rk in rc.scan_iter(match=f"{pref}*"):
                        await rc.delete(rk)
                        cleared_redis += 1
            await invalidate_prefix(pref)
    except Exception:
        pass
    cleared_disk = purge_snapshots(host)
    if purge_cloudflare and os.environ.get("TESTING") != "1":
        try:
            from app.services.cloudflare_saas_service import purge_cloudflare_cache
            if host:
                clean_h = sanitize_host(host)
                asyncio.create_task(
                    purge_cloudflare_cache(
                        urls=[
                            f"https://{clean_h}/robots.txt",
                            f"https://{clean_h}/sitemap.xml",
                            f"https://{clean_h}/rss.xml",
                            f"https://{clean_h}/api/public/website/bootstrap",
                            f"https://{clean_h}/api/public/website/bootstrap?lite=true",
                        ],
                        purge_everything=False,
                    )
                )
            else:
                asyncio.create_task(purge_cloudflare_cache(purge_everything=True))
        except Exception:
            pass
    return {"cleared_redis_keys": cleared_redis, "cleared_disk_files": cleared_disk}


class WebsiteCachePurgeRequest(BaseModel):
    host: Optional[str] = None
    purge_cloudflare: bool = True
    warm_cache: bool = True


async def _warm_public_cache_snapshots(request: Request) -> List[str]:
    """Pre-render core public pages, feeds, and bootstrap JSON straight into Redis + disk snapshots."""
    warmed: List[str] = []
    try:
        for lite_flag in (True, False):
            await get_public_website_bootstrap(request, lite=lite_flag)
            warmed.append(f"/api/public/website/bootstrap?lite={str(lite_flag).lower()}")
        await public_robots_txt(request)
        warmed.append("/robots.txt")
        await public_sitemap_xml(request)
        warmed.append("/sitemap.xml")
        await public_rss_xml(request)
        warmed.append("/rss.xml")
        pages = await exec_sql(
            "SELECT canonical_path FROM public.website_pages WHERE is_published = TRUE ORDER BY sort_order ASC LIMIT 25;"
        ) or []
        core_paths = ["/", "/solutions/", "/products/", "/shop/", "/announcements/", "/about/", "/careers/", "/contact/"]
        seen_p = set()
        for candidate in core_paths + [str(p.get("canonical_path") or "") for p in pages]:
            cp = _norm_seo_path(candidate)
            if cp in seen_p:
                continue
            seen_p.add(cp)
            await seo_crawler_render(request, path=cp)
            warmed.append(cp)
        mark_warmed_now()
    except Exception:
        pass
    return warmed


@router.get("/api/platform/website/cache/status", tags=["Website CMS Admin"])
async def admin_get_website_cache_status(
    request: Request,
    _: dict = Depends(require_platform_permission("platform.website.crud.read")),
):
    stats = get_snapshot_stats()
    redis_ssr_keys = 0
    redis_pub_keys = 0
    if os.environ.get("TESTING") != "1":
        try:
            rc = get_redis()
            if rc is not None:
                async for _ in rc.scan_iter(match="seo_*"):
                    redis_ssr_keys += 1
                async for _ in rc.scan_iter(match="pub_cms:*"):
                    redis_pub_keys += 1
        except Exception:
            pass
    cf_configured = False
    try:
        from app.services.cloudflare_saas_service import get_cloudflare_saas_config
        cf_configured = bool(get_cloudflare_saas_config().get("configured"))
    except Exception:
        pass
    return {
        "success": True,
        "data": {
            **stats,
            "redis_ssr_keys": redis_ssr_keys,
            "redis_pub_keys": redis_pub_keys,
            "cloudflare_configured": cf_configured,
            "cache_control": PUBLIC_CACHE_CONTROL,
        },
    }


@router.post("/api/platform/website/cache/purge", tags=["Website CMS Admin"])
async def admin_purge_website_cache(
    request: Request,
    body: Optional[WebsiteCachePurgeRequest] = None,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    req_body = body or WebsiteCachePurgeRequest()
    invalidation = await _invalidate_seo_ssr_cache(
        host=req_body.host,
        purge_cloudflare=False,
    )
    cf_res: Dict[str, Any] = {"configured": False, "skipped": True}
    if req_body.purge_cloudflare:
        try:
            from app.services.cloudflare_saas_service import purge_cloudflare_cache
            if req_body.host:
                clean_h = sanitize_host(req_body.host)
                cf_res = await purge_cloudflare_cache(
                    urls=[
                        f"https://{clean_h}/robots.txt",
                        f"https://{clean_h}/sitemap.xml",
                        f"https://{clean_h}/rss.xml",
                        f"https://{clean_h}/api/public/website/bootstrap",
                        f"https://{clean_h}/api/public/website/bootstrap?lite=true",
                    ],
                    purge_everything=False,
                )
            else:
                cf_res = await purge_cloudflare_cache(purge_everything=True)
        except Exception as exc:
            cf_res = {"configured": True, "success": False, "error": str(exc)}

    warmed_paths: List[str] = []
    if req_body.warm_cache:
        warmed_paths = await _warm_public_cache_snapshots(request)

    await record_platform_audit(
        actor,
        "WEBSITE_CACHE_PURGED",
        "website_cache",
        req_body.host or "all",
        request=request,
        metadata={
            **invalidation,
            "warmed_count": len(warmed_paths),
            "cloudflare_success": cf_res.get("success", False),
        },
    )
    snap_stats = get_snapshot_stats()
    return {
        "success": True,
        "data": {
            **invalidation,
            "redis_keys_cleared": invalidation.get("cleared_redis_keys", 0),
            "disk_snapshots_cleared": invalidation.get("cleared_disk_files", 0),
            "warmed_count": len(warmed_paths),
            "warmed_paths": warmed_paths[:20],
            "cloudflare": cf_res,
            "status": snap_stats,
            "stats": snap_stats,
        },
    }


@router.post("/api/public/website/project-enquiry/upload", tags=["Public Website CMS"])
async def upload_project_attachment(request: Request, file: UploadFile = File(...)):
    client_ip = (request.headers.get("x-forwarded-for") or "").split(",")[0].strip() or (
        request.client.host if request.client else "127.0.0.1"
    )
    if os.environ.get("TESTING") != "1":
        await check_rate_limit_key(
            f"cms_upload:{client_ip}",
            limit=10,
            window=600,
            detail="Too many file uploads from this IP. Please try again later.",
        )

    orig_name = Path(file.filename or "attachment").name
    ext = Path(orig_name).suffix.lower()
    if ext not in ALLOWED_EXTS:
        raise HTTPException(status_code=400, detail=f"File type {ext or 'unknown'} is not allowed.")

    # Capped chunked read prevents buffering oversized payloads into memory.
    chunks: List[bytes] = []
    total = 0
    while True:
        chunk = await file.read(65536)
        if not chunk:
            break
        total += len(chunk)
        if total > MAX_UPLOAD_BYTES:
            raise HTTPException(status_code=413, detail="Attachment exceeds 10 MB limit.")
        chunks.append(chunk)
    data = b"".join(chunks)

    if not _verify_upload_magic(ext, data):
        raise HTTPException(status_code=400, detail="File content does not match the declared extension.")

    safe_id = f"{secrets.token_hex(12)}{ext}"
    dest = PROJECT_UPLOAD_DIR / safe_id
    dest.write_bytes(data)
    return {
        "success": True,
        "data": {
            "file_id": safe_id,
            "original_name": orig_name,
            "size_bytes": len(data),
            "content_type": file.content_type or "application/octet-stream",
        },
    }


async def _create_urgent_lead_work_item(
    *,
    source: str,
    ref_no: str,
    title: str,
    description: str,
    category: str,
    labels: List[str],
    due_date: Optional[datetime] = None,
) -> Optional[Dict[str, Any]]:
    """Auto-create an URGENT + NEW work item in Platform Work Management for inbound leads."""
    try:
        res = await call_sp(
            "fn_platform_create_lead_work_item",
            "%s, %s, %s, %s, %s, %s::text[], %s::timestamptz",
            (
                source,
                ref_no,
                title[:240],
                description,
                category,
                labels,
                due_date,
            ),
        )
        return res if isinstance(res, dict) else None
    except Exception:
        return None


@router.post("/api/public/website/project-enquiry", tags=["Public Website CMS"])
async def submit_project_enquiry(body: ProjectEnquiryCreate, request: Request):
    if body.website_url and body.website_url.strip():
        return {"success": True, "data": {"reference_number": "SHM-PRJ-RECEIVED"}}

    ref_no = f"SHM-PRJ-{secrets.randbelow(900000) + 100000}"
    client_ip = request.client.host if request.client else None
    row = await exec_one(
        """
        INSERT INTO public.website_project_enquiries (
            reference_number, full_name, email, phone, company_name,
            project_type, estimated_timeline, budget_range, project_details,
            attachments, status, source_ip
        )
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s::jsonb, 'new', %s)
        RETURNING id::text, reference_number, full_name, email, project_type, status, created_at;
        """,
        (
            ref_no,
            body.full_name.strip(),
            str(body.email).strip().lower(),
            (body.phone or "").strip() or None,
            (body.company_name or "").strip() or None,
            body.project_type.strip(),
            (body.estimated_timeline or "").strip() or None,
            (body.budget_range or "").strip() or None,
            body.project_details.strip(),
            json.dumps(body.attachments or []),
            client_ip,
        ),
    )
    att_names = [
        str(a.get("original_name") or a.get("file_id") or "")
        for a in (body.attachments or [])
        if isinstance(a, dict)
    ]
    comp = (body.company_name or "").strip()
    lead_title = f"[URGENT Project] {body.full_name.strip()}" + (f" ({comp})" if comp else "") + f" — {body.project_type.strip()}"
    desc_lines = [
        f"Reference: {ref_no}",
        f"Source: Start a Project (/start-a-project)",
        f"Client Name: {body.full_name.strip()}",
        f"Email: {str(body.email).strip().lower()}",
        f"Phone: {(body.phone or '').strip() or 'Not provided'}",
        f"Company / Organization: {comp or 'Not provided'}",
        f"Project Type: {body.project_type.strip()}",
        f"Estimated Timeline: {(body.estimated_timeline or '').strip() or 'Not specified'}",
        f"Budget Range: {(body.budget_range or '').strip() or 'Not specified'}",
        f"Attachments ({len(att_names)}): {', '.join([n for n in att_names if n]) or 'None'}",
        "",
        "Project Requirements & Details:",
        body.project_details.strip(),
    ]
    work_item = await _create_urgent_lead_work_item(
        source="start-a-project",
        ref_no=ref_no,
        title=lead_title,
        description="\n".join(desc_lines),
        category="Project Enquiry",
        labels=["start-project", body.project_type.strip().lower().replace(" ", "-")],
        due_date=datetime.now(ZoneInfo("Asia/Kolkata")) + timedelta(hours=24),
    )
    out = _serialize_row(row) or {}
    if work_item:
        out["work_item_id"] = work_item.get("id")
        out["work_item_code"] = work_item.get("item_code")
        # Persist uploaded project files as real platform_work_attachments so they open directly inside Work Management
        wid = str(work_item.get("id") or "").strip()
        if wid and body.attachments:
            try:
                import mimetypes
                import shutil
                from app.platform.compat_extensions import _work_attachment_write_dir, _safe_work_filename
                dest_dir = _work_attachment_write_dir("platform", wid)
                attached_records = []
                for att in body.attachments:
                    if not isinstance(att, dict):
                        continue
                    fid = Path(str(att.get("file_id") or "")).name
                    if not fid:
                        continue
                    src_file = PROJECT_UPLOAD_DIR / fid
                    if not src_file.exists() or not src_file.is_file():
                        continue
                    orig_name = _safe_work_filename(str(att.get("original_name") or fid))
                    ext = Path(orig_name).suffix.lower().lstrip(".") or Path(fid).suffix.lower().lstrip(".") or "bin"
                    att_id = str(uuid.uuid4())
                    dst_file = Path(dest_dir) / f"{att_id}.{ext}"
                    shutil.copy2(src_file, dst_file)
                    fsize = dst_file.stat().st_size
                    mime = str(att.get("content_type") or mimetypes.guess_type(orig_name)[0] or "application/octet-stream")
                    furl = f"/api/platform/compat/v1-work/attachments/{att_id}/download"
                    sp_att = await call_sp(
                        "fn_platform_compat_work_add_attachment",
                        "%s::UUID, %s::UUID, %s::TEXT, %s::TEXT, %s::BIGINT, %s::TEXT, %s::UUID",
                        (att_id, wid, orig_name, furl, fsize, mime, None),
                    )
                    if isinstance(sp_att, dict) and sp_att.get("success"):
                        attached_records.append(sp_att.get("data"))
                if attached_records:
                    out["work_attachments"] = attached_records
            except Exception as att_err:
                logger.warning(f"Failed linking project attachment to work item {wid}: {att_err}")
    try:
        from app.services.notification_hub import emit_notification
        wid = str((work_item or {}).get("id") or "") or None
        await emit_notification(
            title=f"New Project Enquiry [{ref_no}]",
            message=f"{body.full_name.strip()} ({comp or 'Client'}) submitted {body.project_type.strip()} project requirement.",
            notif_type="project_enquiry",
            category="CRM",
            priority="high",
            reference_id=wid or out.get("id"),
            reference_type="platform_work_item" if wid else "project_enquiry",
            action_url=f"/platform/work/board?item_id={wid}" if wid else "/platform/contact-queries",
            portal_scope="platform",
            metadata={"ref_no": ref_no, "email": str(body.email).strip().lower(), "work_item_code": (work_item or {}).get("item_code")},
            dedupe_key=f"cms_proj:{ref_no}",
        )
    except Exception:
        pass
    return {"success": True, "data": out}


# ============================================================================
# 3. REAL DYNAMIC "BOOK A MEETING" AVAILABILITY & BOOKING ENGINE
# ============================================================================
def _parse_slot_time(slot_str: str) -> Optional[dt_time]:
    for fmt in ("%I:%M %p", "%H:%M"):
        try:
            return datetime.strptime(slot_str.strip(), fmt).time()
        except ValueError:
            continue
    return None


@router.get("/api/public/website/meeting-availability", tags=["Public Website CMS"])
async def get_meeting_availability(
    month: Optional[str] = Query(None, description="YYYY-MM"),
    selected_date: Optional[str] = Query(None, alias="date", description="YYYY-MM-DD"),
):
    """Computes genuine live date & slot availability from DB rules + active bookings."""
    booking_cfg = await _get_setting(
        "booking",
        {
            "timezone": "Asia/Kolkata",
            "timezone_label": "IST",
            "working_days": [1, 2, 3, 4, 5, 6],
            "slot_duration_minutes": 30,
            "advance_days": 30,
            "min_notice_hours": 2,
            "platform": "Google Meet / Zoom",
            "slots": ["10:00 AM", "10:30 AM", "11:00 AM", "11:30 AM", "12:00 PM", "12:30 PM", "02:00 PM", "02:30 PM", "03:00 PM", "03:30 PM", "04:00 PM", "04:30 PM"],
            "purposes": ["Custom Software Discussion", "AI Agents & Automation", "EduSHAMIIT B2B Partnership", "Product Demo", "General Consultation"],
        },
    )
    tz = ZoneInfo(booking_cfg.get("timezone", "Asia/Kolkata"))
    now_local = datetime.now(tz)
    today_local = now_local.date()
    advance_days = int(booking_cfg.get("advance_days", 30))
    min_notice = timedelta(hours=int(booking_cfg.get("min_notice_hours", 2)))
    working_days = set(int(d) for d in booking_cfg.get("working_days", [1, 2, 3, 4, 5, 6]))
    all_slots: List[str] = list(booking_cfg.get("slots", []))

    max_date = today_local + timedelta(days=advance_days)

    # Fetch booked slots in window
    booked_rows = await exec_sql(
        """
        SELECT booking_date::text AS d, time_slot
        FROM public.website_meeting_bookings
        WHERE booking_date BETWEEN %s AND %s
          AND status IN ('pending', 'confirmed', 'rescheduled');
        """,
        (today_local, max_date),
    )
    booked_by_date: Dict[str, set] = {}
    for r in (booked_rows or []):
        booked_by_date.setdefault(r["d"], set()).add(r["time_slot"].strip())

    # Available dates list
    available_dates: List[str] = []
    cur = today_local
    while cur <= max_date:
        # Python weekday(): Mon=0..Sun=6; config uses ISO 1=Mon..7=Sun
        iso_day = cur.isoweekday()
        if iso_day in working_days:
            ds = cur.isoformat()
            taken = booked_by_date.get(ds, set())
            free_count = 0
            for s in all_slots:
                if s in taken:
                    continue
                t = _parse_slot_time(s)
                if not t:
                    continue
                slot_dt = datetime.combine(cur, t, tzinfo=tz)
                if slot_dt >= now_local + min_notice:
                    free_count += 1
            if free_count > 0:
                available_dates.append(ds)
        cur += timedelta(days=1)

    target_date_str = selected_date or (available_dates[0] if available_dates else None)
    slots_out: List[Dict[str, Any]] = []
    if target_date_str:
        try:
            td = date.fromisoformat(target_date_str)
        except ValueError:
            raise HTTPException(status_code=400, detail="Invalid date format. Use YYYY-MM-DD.")
        taken = booked_by_date.get(td.isoformat(), set())
        is_workday = td.isoweekday() in working_days and today_local <= td <= max_date
        for s in all_slots:
            t = _parse_slot_time(s)
            slot_dt = datetime.combine(td, t, tzinfo=tz) if t else None
            avail = bool(is_workday and s not in taken and slot_dt and slot_dt >= now_local + min_notice)
            slots_out.append({"slot": s, "available": avail})

    return {
        "success": True,
        "data": {
            "timezone": booking_cfg.get("timezone", "Asia/Kolkata"),
            "timezone_label": booking_cfg.get("timezone_label", "IST"),
            "platform": booking_cfg.get("platform", "Google Meet / Zoom"),
            "slot_duration_minutes": int(booking_cfg.get("slot_duration_minutes", 30)),
            "purposes": booking_cfg.get("purposes", []),
            "today": today_local.isoformat(),
            "max_date": max_date.isoformat(),
            "available_dates": available_dates,
            "selected_date": target_date_str,
            "slots": slots_out,
        },
    }


@router.post("/api/public/website/book-meeting", tags=["Public Website CMS"])
async def book_meeting(body: MeetingBookingCreate):
    if body.website_url and body.website_url.strip():
        return {"success": True, "data": {"reference_number": "SHM-MTG-RECEIVED"}}

    try:
        bd = date.fromisoformat(body.booking_date.strip())
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid booking_date format. Use YYYY-MM-DD.")

    booking_cfg = await _get_setting("booking", {"timezone": "Asia/Kolkata", "platform": "Google Meet / Zoom", "slots": []})
    tz = ZoneInfo(booking_cfg.get("timezone", "Asia/Kolkata"))
    now_local = datetime.now(tz)
    t = _parse_slot_time(body.time_slot)
    if not t:
        raise HTTPException(status_code=400, detail="Invalid time slot format.")
    slot_dt = datetime.combine(bd, t, tzinfo=tz)
    if slot_dt < now_local + timedelta(minutes=30):
        raise HTTPException(status_code=400, detail="Please choose a future available time slot.")

    # Double-booking guard
    existing = await exec_one(
        """
        SELECT id FROM public.website_meeting_bookings
        WHERE booking_date = %s AND time_slot = %s
          AND status IN ('pending', 'confirmed', 'rescheduled')
        LIMIT 1;
        """,
        (bd, body.time_slot.strip()),
    )
    if existing:
        raise HTTPException(status_code=409, detail="This time slot was just booked. Please select another available slot.")

    ref_no = f"SHM-MTG-{secrets.randbelow(900000) + 100000}"
    meeting_link = (booking_cfg.get("meeting_link_template") or "").strip() or None
    row = await exec_one(
        """
        INSERT INTO public.website_meeting_bookings (
            reference_number, full_name, email, phone, company_name,
            meeting_purpose, discussion_notes, booking_date, time_slot,
            timezone, meeting_platform, meeting_link, status
        )
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, 'confirmed')
        RETURNING id::text, reference_number, full_name, email, booking_date, time_slot, timezone, meeting_platform, meeting_link, status, created_at;
        """,
        (
            ref_no,
            body.full_name.strip(),
            str(body.email).strip().lower(),
            (body.phone or "").strip() or None,
            (body.company_name or "").strip() or None,
            body.meeting_purpose.strip(),
            body.discussion_notes.strip(),
            bd,
            body.time_slot.strip(),
            body.timezone or booking_cfg.get("timezone", "Asia/Kolkata"),
            booking_cfg.get("platform", "Google Meet / Zoom"),
            meeting_link,
        ),
    )
    comp = (body.company_name or "").strip()
    tz_str = body.timezone or booking_cfg.get("timezone", "Asia/Kolkata")
    platform_str = booking_cfg.get("platform", "Google Meet / Zoom")
    lead_title = f"[URGENT Meeting] {body.full_name.strip()}" + (f" ({comp})" if comp else "") + f" — {body.meeting_purpose.strip()}"
    desc_lines = [
        f"Reference: {ref_no}",
        f"Source: Book a Meeting (/book-a-meeting)",
        f"Attendee Name: {body.full_name.strip()}",
        f"Email: {str(body.email).strip().lower()}",
        f"Phone: {(body.phone or '').strip() or 'Not provided'}",
        f"Company / Organization: {comp or 'Not provided'}",
        f"Meeting Purpose: {body.meeting_purpose.strip()}",
        f"Scheduled Date & Slot: {bd.isoformat()} at {body.time_slot.strip()} ({tz_str})",
        f"Platform: {platform_str}",
        f"Meeting Link: {meeting_link or 'To be shared'}",
        "",
        "Discussion Topic / Notes:",
        body.discussion_notes.strip(),
    ]
    work_item = await _create_urgent_lead_work_item(
        source="book-a-meeting",
        ref_no=ref_no,
        title=lead_title,
        description="\n".join(desc_lines),
        category="Meeting Booking",
        labels=["meeting-booking", body.meeting_purpose.strip().lower().replace(" ", "-")],
        due_date=slot_dt,
    )
    out = _serialize_row(row) or {}
    if work_item:
        out["work_item_id"] = work_item.get("id")
        out["work_item_code"] = work_item.get("item_code")
    # Dispatch branded booking confirmation email (+ .ics invite) to the visitor
    email_sent = False
    visitor_email = str(body.email).strip().lower()
    if visitor_email and "@" in visitor_email:
        try:
            import html as _html
            from app.services.email_service import get_email_service, generate_ics_invite
            email_svc = get_email_service()
            safe_name = _html.escape(body.full_name.strip())
            safe_ref = _html.escape(ref_no)
            safe_purpose = _html.escape(body.meeting_purpose.strip())
            safe_date = _html.escape(bd.strftime("%A, %d %B %Y"))
            safe_slot = _html.escape(body.time_slot.strip())
            safe_tz = _html.escape(tz_str)
            safe_plat = _html.escape(platform_str)
            safe_link = _html.escape(meeting_link or "Our team will share the joining link shortly.")
            ics_body = generate_ics_invite(
                summary=f"SHAMIIT Consultation: {body.meeting_purpose.strip()} [{ref_no}]",
                description=f"Booking Reference: {ref_no}\nPurpose: {body.meeting_purpose.strip()}\nNotes: {body.discussion_notes.strip()}",
                location=meeting_link or platform_str,
                start_dt=slot_dt.replace(tzinfo=None),
                end_dt=(slot_dt + timedelta(minutes=30)).replace(tzinfo=None),
                organizer_email=email_svc.email_from,
                organizer_name="SHAMIIT Advisory Team",
                attendee_email=visitor_email,
                attendee_name=body.full_name.strip(),
            )
            html_body = (
                "<div style='font-family:Segoe UI,Arial,sans-serif;max-width:600px;margin:0 auto;background:#ffffff;border:1px solid #e2e8f0;border-radius:14px;overflow:hidden'>"
                "<div style='background:linear-gradient(135deg,#0f172a,#4f46e5);padding:26px 28px;color:#ffffff'>"
                f"<h2 style='margin:0;font-size:20px'>Meeting Confirmed! ({safe_ref})</h2>"
                "<p style='margin:6px 0 0;font-size:13px;color:#cbd5e1'>Our team will connect with you soon.</p>"
                "</div>"
                "<div style='padding:24px 28px;color:#1e293b;font-size:14px;line-height:1.6'>"
                f"<p>Hello <b>{safe_name}</b>,</p>"
                "<p>Thank you for scheduling a consultation with <b>Shami Innovation &amp; Technologies LLP (SHAMIIT)</b>. Your slot is reserved:</p>"
                "<div style='background:#f8fafc;border:1px solid #e2e8f0;border-radius:10px;padding:14px 18px;margin:16px 0'>"
                f"<p style='margin:4px 0'><b>Reference:</b> {safe_ref}</p>"
                f"<p style='margin:4px 0'><b>Date:</b> {safe_date}</p>"
                f"<p style='margin:4px 0'><b>Time Slot:</b> {safe_slot} ({safe_tz})</p>"
                f"<p style='margin:4px 0'><b>Topic:</b> {safe_purpose}</p>"
                f"<p style='margin:4px 0'><b>Platform / Link:</b> {safe_plat} — {safe_link}</p>"
                "</div>"
                "<p>Our team will connect with you soon ahead of your session. Simply reply to this email if you need to reschedule.</p>"
                "<p style='margin-top:20px;color:#64748b;font-size:12px'>Warm regards,<br/><b>SHAMIIT Advisory &amp; Engineering Team</b></p>"
                "</div></div>"
            )
            email_sent = bool(email_svc.send_email(
                to_email=visitor_email,
                subject=f"[{ref_no}] Meeting Confirmed: {bd.strftime('%d %b %Y')} at {body.time_slot.strip()} — SHAMIIT",
                html_content=html_body,
                ics_content=ics_body,
                ics_filename=f"shamiit_meeting_{ref_no}.ics",
            ))
        except Exception as mail_err:
            logger.warning(f"Failed sending booking confirmation email to {visitor_email}: {mail_err}")
    out["email_sent"] = email_sent
    try:
        from app.services.notification_hub import emit_notification
        wid = str((work_item or {}).get("id") or "") or None
        await emit_notification(
            title=f"New Meeting Booked [{ref_no}]",
            message=f"{body.full_name.strip()} booked {body.meeting_purpose.strip()} on {bd.isoformat()} at {body.time_slot.strip()}.",
            notif_type="meeting_booking",
            category="Calendar",
            priority="high",
            reference_id=wid or out.get("id"),
            reference_type="platform_work_item" if wid else "meeting_booking",
            action_url=f"/platform/work/board?item_id={wid}" if wid else "/platform/meetings",
            portal_scope="platform",
            metadata={"ref_no": ref_no, "booking_date": bd.isoformat(), "time_slot": body.time_slot.strip()},
            dedupe_key=f"cms_mtg:{ref_no}",
        )
    except Exception:
        pass
    return {"success": True, "data": out}


@router.post("/api/public/website/book-meeting/{reference_number}/cancel", tags=["Public Website CMS"])
async def cancel_meeting_booking(reference_number: str, body: MeetingCancelRequest):
    row = await exec_one(
        """
        UPDATE public.website_meeting_bookings
        SET status = 'cancelled', updated_at = NOW()
        WHERE reference_number = %s AND LOWER(email) = LOWER(%s) AND status IN ('pending', 'confirmed', 'rescheduled')
        RETURNING reference_number, status, booking_date, time_slot;
        """,
        (reference_number.strip().upper(), str(body.email).strip()),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Active booking not found for that reference and email.")
    return {"success": True, "data": _serialize_row(row)}


# ============================================================================
# 4. ADMIN CMS ENDPOINTS (/api/platform/website/*) — Protected by Existing RBAC
# ============================================================================
@router.get("/api/platform/website/overview", tags=["Website CMS Admin"])
async def admin_website_overview(_: dict = Depends(require_platform_permission("platform.website.read", "platform.website.crud.read"))):
    from app.services.db_pool import call_sp
    data = await call_sp("fn_website_admin_overview")
    if isinstance(data, dict):
        return {"success": True, "data": data}
    return {"success": True, "data": {}}


@router.put("/api/platform/website/pages/{page_key}", tags=["Website CMS Admin"])
async def admin_update_page(
    page_key: str,
    body: PageUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    payload = body.model_dump(exclude_none=True)
    if not payload:
        raise HTTPException(status_code=400, detail="No fields provided to update.")
    sets = []
    params: List[Any] = []
    for k, v in payload.items():
        if k in ("trust_strip", "sections_json"):
            sets.append(f"{k} = %s::jsonb")
            params.append(json.dumps(v))
        else:
            sets.append(f"{k} = %s")
            params.append(v)
    sets.append("updated_by = %s::uuid")
    params.append(actor["id"])
    sets.append("updated_at = NOW()")
    params.append(page_key)
    row = await exec_one(
        f"UPDATE public.website_pages SET {', '.join(sets)} WHERE page_key = %s RETURNING *;",
        tuple(params),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Page not found.")
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_PAGE_UPDATED", "website_pages", page_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.put("/api/platform/website/settings/{setting_key}", tags=["Website CMS Admin"])
async def admin_update_setting(
    setting_key: str,
    body: SettingUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_settings (setting_key, value_json, description, updated_by, updated_at)
        VALUES (%s, %s::jsonb, %s, %s::uuid, NOW())
        ON CONFLICT (setting_key) DO UPDATE
        SET value_json = EXCLUDED.value_json,
            description = COALESCE(EXCLUDED.description, public.website_settings.description),
            updated_by = EXCLUDED.updated_by,
            updated_at = NOW()
        RETURNING *;
        """,
        (setting_key, json.dumps(body.value_json), body.description, actor["id"]),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_SETTING_UPDATED", "website_settings", setting_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/products", tags=["Website CMS Admin"])
async def admin_upsert_product(
    body: ProductUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    ext_url = (body.external_url or "").strip() or None
    ext_lbl = (body.external_label or "").strip() or None
    row = await exec_one(
        """
        INSERT INTO public.website_products (
            product_key, name, category, status, tier, catalog_group, is_purchasable,
            href, external_url, external_label, short_desc, full_desc,
            icon_name, icon_color, theme_class, badge_class, image_url, is_featured, is_active, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,NOW())
        ON CONFLICT (product_key) DO UPDATE SET
            name=EXCLUDED.name, category=EXCLUDED.category, status=EXCLUDED.status, tier=EXCLUDED.tier,
            catalog_group=EXCLUDED.catalog_group, is_purchasable=EXCLUDED.is_purchasable,
            href=EXCLUDED.href, external_url=EXCLUDED.external_url, external_label=EXCLUDED.external_label,
            short_desc=EXCLUDED.short_desc, full_desc=EXCLUDED.full_desc,
            icon_name=EXCLUDED.icon_name, icon_color=EXCLUDED.icon_color, theme_class=EXCLUDED.theme_class,
            badge_class=EXCLUDED.badge_class, image_url=EXCLUDED.image_url, is_featured=EXCLUDED.is_featured,
            is_active=EXCLUDED.is_active, sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (
            body.product_key.strip(), body.name.strip(), body.category.strip(), body.status, body.tier,
            body.catalog_group, body.is_purchasable, body.href.strip(), ext_url, ext_lbl,
            body.short_desc.strip(), body.full_desc, body.icon_name, body.icon_color,
            body.theme_class, body.badge_class, body.image_url, body.is_featured, body.is_active, body.sort_order,
        ),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_PRODUCT_SAVED", "website_products", body.product_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.put("/api/platform/website/enquiries/{enquiry_id}", tags=["Website CMS Admin"])
async def admin_update_enquiry(
    enquiry_id: str,
    body: StatusUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    allowed = {"new", "contacted", "qualified", "in_progress", "proposal_sent", "won", "closed", "rejected", "archived"}
    st = (body.status or "").strip().lower()
    if st not in allowed:
        raise HTTPException(status_code=400, detail=f"Invalid enquiry status '{body.status}'")
    row = await exec_one(
        """
        UPDATE public.website_project_enquiries
        SET status = %s, admin_notes = COALESCE(%s, admin_notes), updated_at = NOW()
        WHERE id = %s::uuid
        RETURNING *;
        """,
        (st, body.admin_notes, enquiry_id),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Project enquiry not found.")
    await record_platform_audit(actor, "WEBSITE_ENQUIRY_UPDATED", "website_project_enquiries", enquiry_id, reason=body.admin_notes, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.put("/api/platform/website/bookings/{booking_id}", tags=["Website CMS Admin"])
async def admin_update_booking(
    booking_id: str,
    body: StatusUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    allowed = {"pending", "confirmed", "rescheduled", "completed", "cancelled", "no_show"}
    st = (body.status or "").strip().lower()
    if st not in allowed:
        raise HTTPException(status_code=400, detail=f"Invalid booking status '{body.status}'")
    row = await exec_one(
        """
        UPDATE public.website_meeting_bookings
        SET status = %s,
            admin_notes = COALESCE(%s, admin_notes),
            meeting_link = COALESCE(%s, meeting_link),
            updated_at = NOW()
        WHERE id = %s::uuid
        RETURNING *;
        """,
        (st, body.admin_notes, body.meeting_link, booking_id),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Booking not found.")
    await record_platform_audit(actor, "WEBSITE_BOOKING_UPDATED", "website_meeting_bookings", booking_id, reason=body.admin_notes, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/redirects", tags=["Website CMS Admin"])
async def admin_upsert_redirect(
    body: RedirectUpsertRequest,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_redirects (source_path, target_path, http_status, rationale, is_active, updated_at)
        VALUES (%s, %s, %s, %s, %s, NOW())
        ON CONFLICT (source_path) DO UPDATE SET
            target_path = EXCLUDED.target_path,
            http_status = EXCLUDED.http_status,
            rationale = EXCLUDED.rationale,
            is_active = EXCLUDED.is_active,
            updated_at = NOW()
        RETURNING *;
        """,
        (body.source_path.strip(), body.target_path.strip(), body.http_status, body.rationale, body.is_active),
    )
    await _invalidate_seo_ssr_cache()
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/products/{product_key}", tags=["Website CMS Admin"])
async def admin_delete_product(
    product_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_products WHERE product_key = %s;", (product_key,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_PRODUCT_DELETED", "website_products", product_key, request=request)
    return {"success": True, "deleted": product_key}


@router.post("/api/platform/website/services", tags=["Website CMS Admin"])
async def admin_upsert_service(
    body: ServiceUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_services (
            service_key, category_slug, category_title, category_eyebrow, name,
            short_desc, target_href, icon_name, icon_color, is_featured, is_active, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,NOW())
        ON CONFLICT (service_key) DO UPDATE SET
            category_slug=EXCLUDED.category_slug, category_title=EXCLUDED.category_title,
            category_eyebrow=EXCLUDED.category_eyebrow, name=EXCLUDED.name, short_desc=EXCLUDED.short_desc,
            target_href=EXCLUDED.target_href, icon_name=EXCLUDED.icon_name, icon_color=EXCLUDED.icon_color,
            is_featured=EXCLUDED.is_featured, is_active=EXCLUDED.is_active, sort_order=EXCLUDED.sort_order,
            updated_at=NOW()
        RETURNING *;
        """,
        (
            body.service_key.strip(), body.category_slug.strip(), body.category_title.strip(),
            body.category_eyebrow, body.name.strip(), body.short_desc.strip(), body.target_href.strip(),
            body.icon_name, body.icon_color, body.is_featured, body.is_active, body.sort_order,
        ),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_SERVICE_SAVED", "website_services", body.service_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/services/{service_key}", tags=["Website CMS Admin"])
async def admin_delete_service(
    service_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_services WHERE service_key = %s;", (service_key,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_SERVICE_DELETED", "website_services", service_key, request=request)
    return {"success": True, "deleted": service_key}


@router.post("/api/platform/website/industries", tags=["Website CMS Admin"])
async def admin_upsert_industry(
    body: IndustryUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_industries (
            industry_key, title, short_desc, challenges, solutions_text, icon_name,
            theme_class, image_url, related_links, is_active, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s::jsonb,%s,%s,NOW())
        ON CONFLICT (industry_key) DO UPDATE SET
            title=EXCLUDED.title, short_desc=EXCLUDED.short_desc, challenges=EXCLUDED.challenges,
            solutions_text=EXCLUDED.solutions_text, icon_name=EXCLUDED.icon_name, theme_class=EXCLUDED.theme_class,
            image_url=EXCLUDED.image_url, related_links=EXCLUDED.related_links, is_active=EXCLUDED.is_active,
            sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (
            body.industry_key.strip(), body.title.strip(), body.short_desc.strip(), body.challenges,
            body.solutions_text, body.icon_name, body.theme_class, body.image_url,
            json.dumps(body.related_links or []), body.is_active, body.sort_order,
        ),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_INDUSTRY_SAVED", "website_industries", body.industry_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/portfolio", tags=["Website CMS Admin"])
async def admin_upsert_portfolio(
    body: PortfolioUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_portfolio (
            project_key, title, category, tags, status, short_desc, outcome_text,
            tech_stack, case_study_url, image_url, is_featured, is_active, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s::jsonb,%s,%s,%s,%s::jsonb,%s,%s,%s,%s,%s,NOW())
        ON CONFLICT (project_key) DO UPDATE SET
            title=EXCLUDED.title, category=EXCLUDED.category, tags=EXCLUDED.tags, status=EXCLUDED.status,
            short_desc=EXCLUDED.short_desc, outcome_text=EXCLUDED.outcome_text, tech_stack=EXCLUDED.tech_stack,
            case_study_url=EXCLUDED.case_study_url, image_url=EXCLUDED.image_url, is_featured=EXCLUDED.is_featured,
            is_active=EXCLUDED.is_active, sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (
            body.project_key.strip(), body.title.strip(), body.category.strip(), json.dumps(body.tags or []),
            body.status, body.short_desc.strip(), body.outcome_text, json.dumps(body.tech_stack or []),
            body.case_study_url, body.image_url, body.is_featured, body.is_active, body.sort_order,
        ),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_PORTFOLIO_SAVED", "website_portfolio", body.project_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/faqs", tags=["Website CMS Admin"])
async def admin_upsert_faq(
    body: FaqUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_faqs (faq_key, category, question, answer, is_active, sort_order, updated_at)
        VALUES (%s,%s,%s,%s,%s,%s,NOW())
        ON CONFLICT (faq_key) DO UPDATE SET
            category=EXCLUDED.category, question=EXCLUDED.question, answer=EXCLUDED.answer,
            is_active=EXCLUDED.is_active, sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (body.faq_key.strip(), body.category.strip(), body.question.strip(), body.answer.strip(), body.is_active, body.sort_order),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_FAQ_SAVED", "website_faqs", body.faq_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/faqs/{faq_key}", tags=["Website CMS Admin"])
async def admin_delete_faq(
    faq_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_faqs WHERE faq_key = %s;", (faq_key,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_FAQ_DELETED", "website_faqs", faq_key, request=request)
    return {"success": True, "deleted": faq_key}


@router.delete("/api/platform/website/industries/{industry_key}", tags=["Website CMS Admin"])
async def admin_delete_industry(
    industry_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_industries WHERE industry_key = %s;", (industry_key,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_INDUSTRY_DELETED", "website_industries", industry_key, request=request)
    return {"success": True, "deleted": industry_key}


@router.delete("/api/platform/website/portfolio/{project_key}", tags=["Website CMS Admin"])
async def admin_delete_portfolio(
    project_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_portfolio WHERE project_key = %s;", (project_key,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_PORTFOLIO_DELETED", "website_portfolio", project_key, request=request)
    return {"success": True, "deleted": project_key}


@router.post("/api/platform/website/testimonials", tags=["Website CMS Admin"])
async def admin_upsert_testimonial(
    body: TestimonialUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_testimonials (
            testimonial_key, author_name, author_role, quote, category, is_active, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,NOW())
        ON CONFLICT (testimonial_key) DO UPDATE SET
            author_name=EXCLUDED.author_name, author_role=EXCLUDED.author_role,
            quote=EXCLUDED.quote, category=EXCLUDED.category,
            is_active=EXCLUDED.is_active, sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (
            body.testimonial_key.strip(), body.author_name.strip(), body.author_role.strip(),
            body.quote.strip(), body.category.strip(), body.is_active, body.sort_order,
        ),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_TESTIMONIAL_SAVED", "website_testimonials", body.testimonial_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/testimonials/{testimonial_key}", tags=["Website CMS Admin"])
async def admin_delete_testimonial(
    testimonial_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_testimonials WHERE testimonial_key = %s;", (testimonial_key,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_TESTIMONIAL_DELETED", "website_testimonials", testimonial_key, request=request)
    return {"success": True, "deleted": testimonial_key}


@router.delete("/api/platform/website/redirects/{redirect_id}", tags=["Website CMS Admin"])
async def admin_delete_redirect(
    redirect_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_redirects WHERE id = %s::uuid;", (redirect_id,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_REDIRECT_DELETED", "website_redirects", redirect_id, request=request)
    return {"success": True, "deleted": redirect_id}


@router.post("/api/platform/website/blogs", tags=["Website CMS Admin"])
async def admin_upsert_blog(
    body: BlogUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    clean_title = body.title.strip()
    clean_slug = _slugify_blog(body.slug or body.post_key or clean_title)
    clean_key = _slugify_blog(body.post_key or clean_slug)[:100]
    clean_md = _strip_legacy_reply_tail(body.content_md)
    eff_read_time = (body.read_time or "").strip() or _estimate_read_time(clean_md)
    eff_pub_label = (body.published_label or "").strip() or datetime.now(ZoneInfo("Asia/Kolkata")).strftime("%b %d, %Y")
    clean_seo_title = (body.seo_title or "").strip() or f"{clean_title} | SHAMIIT Insights"
    clean_seo_desc = (body.seo_description or "").strip() or body.excerpt.strip()

    row = await exec_one(
        """
        INSERT INTO public.website_blog_posts (
            post_key, slug, title, subtitle, category, author_name, author_role, author_bio,
            published_label, published_at, read_time, excerpt, content_md, tags, cover_image_url,
            seo_title, seo_description, canonical_url, focus_keyword,
            allow_comments, moderation_mode, is_featured, is_published, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,NOW(),%s,%s,%s,%s::jsonb,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,NOW())
        ON CONFLICT (post_key) DO UPDATE SET
            slug=EXCLUDED.slug, title=EXCLUDED.title, subtitle=EXCLUDED.subtitle,
            category=EXCLUDED.category, author_name=EXCLUDED.author_name,
            author_role=EXCLUDED.author_role, author_bio=EXCLUDED.author_bio,
            published_label=EXCLUDED.published_label, read_time=EXCLUDED.read_time,
            excerpt=EXCLUDED.excerpt, content_md=EXCLUDED.content_md, tags=EXCLUDED.tags,
            cover_image_url=EXCLUDED.cover_image_url, seo_title=EXCLUDED.seo_title,
            seo_description=EXCLUDED.seo_description, canonical_url=EXCLUDED.canonical_url,
            focus_keyword=EXCLUDED.focus_keyword, allow_comments=EXCLUDED.allow_comments,
            moderation_mode=EXCLUDED.moderation_mode, is_featured=EXCLUDED.is_featured,
            is_published=EXCLUDED.is_published, sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (
            clean_key, clean_slug, clean_title, (body.subtitle or "").strip() or None,
            body.category.strip(), body.author_name.strip(), body.author_role.strip(),
            (body.author_bio or "").strip() or None, eff_pub_label, eff_read_time,
            body.excerpt.strip(), clean_md, json.dumps(body.tags or []),
            (body.cover_image_url or "").strip() or None,
            clean_seo_title, clean_seo_desc,
            (body.canonical_url or "").strip() or None,
            (body.focus_keyword or "").strip() or None,
            body.allow_comments, body.moderation_mode,
            body.is_featured, body.is_published, body.sort_order,
        ),
    )
    await _invalidate_seo_ssr_cache()

    indexnow_res = None
    if body.is_published and body.ping_search_engines:
        _base = _site_origin(request)
        if _base.startswith("https://"):
            indexnow_res = await _ping_indexnow_urls([
                f"{_base}/blog/{clean_slug}/",
                f"{_base}/blog/",
                f"{_base}/sitemap.xml",
                f"{_base}/rss.xml",
            ], request=request)
        await exec_sql(
            "UPDATE public.website_blog_posts SET last_indexed_ping_at = NOW(), last_indexed_status = %s WHERE post_key = %s;",
            (str((indexnow_res or {}).get("status") or "queued"), clean_key),
            fetch=False,
        )

    await record_platform_audit(actor, "WEBSITE_BLOG_SAVED", "website_blog_posts", clean_key, request=request)
    out = _serialize_row(row) or {}
    if indexnow_res is not None:
        out["indexnow"] = indexnow_res
    return {"success": True, "data": out}


@router.post("/api/platform/website/blogs/{post_key}/ping-index", tags=["Website CMS Admin"])
async def admin_ping_blog_index(
    post_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    post = await exec_one("SELECT post_key, slug, is_published FROM public.website_blog_posts WHERE post_key = %s OR slug = %s LIMIT 1;", (post_key, post_key))
    if not post:
        raise HTTPException(status_code=404, detail="Blog post not found.")
    if not post.get("is_published"):
        raise HTTPException(status_code=400, detail="Publish the blog post before submitting it to search engines.")

    _base = _site_origin(request)
    target_url = f"{_base}/blog/{post['slug']}/" if _base else f"/blog/{post['slug']}/"
    res = await _ping_indexnow_urls([
        target_url,
        f"{_base}/blog/" if _base else "/blog/",
        f"{_base}/sitemap.xml" if _base else "/sitemap.xml",
        f"{_base}/rss.xml" if _base else "/rss.xml",
    ], request=request)
    await exec_sql(
        "UPDATE public.website_blog_posts SET last_indexed_ping_at = NOW(), last_indexed_status = %s WHERE post_key = %s;",
        (str(res.get("status") or "pinged"), post["post_key"]),
        fetch=False,
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_BLOG_INDEXNOW_PING", "website_blog_posts", post["post_key"], request=request)
    return {
        "success": True,
        "data": {
            "url": target_url,
            "sitemap": f"{_base}/sitemap.xml" if _base else "/sitemap.xml",
            "rss": f"{_base}/rss.xml" if _base else "/rss.xml",
            "indexnow": res,
        },
    }


@router.post("/api/platform/website/media/upload", tags=["Website CMS Admin"])
async def admin_upload_website_media(
    request: Request,
    file: UploadFile = File(...),
    purpose: str = Query("image", description="image or attachment"),
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.announcements.crud.create")),
):
    orig_name = Path(file.filename or "cover.jpg").name
    ext = Path(orig_name).suffix.lower()
    allowed_exts = (
        {".png", ".jpg", ".jpeg", ".webp", ".pdf", ".docx", ".doc", ".txt"}
        if purpose == "attachment"
        else {".png", ".jpg", ".jpeg", ".webp"}
    )
    if ext not in allowed_exts:
        raise HTTPException(
            status_code=400,
            detail=f"Unsupported file type {ext}. Allowed: {', '.join(sorted(allowed_exts))}",
        )

    max_bytes = (15 if purpose == "attachment" else 5) * 1024 * 1024
    chunks: List[bytes] = []
    total = 0
    while True:
        chunk = await file.read(65536)
        if not chunk:
            break
        total += len(chunk)
        if total > max_bytes:
            raise HTTPException(status_code=413, detail=f"File exceeds {max_bytes // (1024 * 1024)} MB limit.")
        chunks.append(chunk)
    data = b"".join(chunks)
    if not _verify_upload_magic(ext, data):
        raise HTTPException(status_code=400, detail="Invalid file signature or content.")

    media_dir = Path(os.environ.get("WEBSITE_MEDIA_DIR", "/app/volumes/uploads/website"))
    media_dir.mkdir(parents=True, exist_ok=True)
    prefix = "att" if purpose == "attachment" else "blog"
    safe_name = f"{prefix}_{secrets.token_hex(10)}{ext}"
    (media_dir / safe_name).write_bytes(data)
    await record_platform_audit(actor, "WEBSITE_MEDIA_UPLOADED", "website_media", safe_name, request=request)
    return {
        "success": True,
        "data": {
            "url": f"/uploads/website/{safe_name}",
            "filename": safe_name,
            "original_name": orig_name,
            "size_bytes": total,
        },
    }


@router.get("/api/platform/website/blog-comments", tags=["Website CMS Admin"])
async def admin_list_blog_comments(
    post_key: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    page: int = Query(1, ge=1),
    page_size: int = Query(25, ge=1, le=200),
    _: dict = Depends(require_platform_permission("platform.website.tab.blogs_legal_faqs.view", "platform.website.read", "platform.website.crud.read")),
):
    where = ["c.deleted_at IS NULL"]
    params: List[Any] = []
    if post_key and post_key.lower() != "all":
        where.append("(p.post_key = %s OR p.slug = %s)")
        params.extend([post_key.strip(), post_key.strip()])
    if status and status.lower() != "all":
        where.append("c.status = %s")
        params.append(status.strip().lower())
    if search and search.strip():
        sq = f"%{search.strip()}%"
        where.append("(c.author_name ILIKE %s OR c.author_email ILIKE %s OR c.comment_body ILIKE %s OR p.title ILIKE %s)")
        params.extend([sq, sq, sq, sq])

    where_sql = " AND ".join(where)
    allowed_cols = {
        "created_at": "c.created_at",
        "author_name": "c.author_name",
        "status": "c.status",
        "likes_count": "c.likes_count",
        "post_title": "p.title",
    }
    order_col = allowed_cols.get(sort_by, "c.created_at")
    order_dir = "ASC" if str(sort_dir).upper() == "ASC" else "DESC"

    tot_row = await exec_one(
        f"""
        SELECT COUNT(*)::int AS total,
               COUNT(*) FILTER (WHERE c.status = 'approved')::int AS approved,
               COUNT(*) FILTER (WHERE c.status = 'pending')::int AS pending,
               COUNT(*) FILTER (WHERE c.status IN ('spam', 'hidden', 'rejected'))::int AS flagged,
               COUNT(*) FILTER (WHERE c.is_staff_reply = TRUE)::int AS staff_replies
        FROM public.website_blog_comments c
        JOIN public.website_blog_posts p ON p.id = c.post_id
        WHERE {where_sql};
        """,
        tuple(params) if params else None,
    ) or {}

    offset = (page - 1) * page_size
    rows = await exec_sql(
        f"""
        SELECT c.id::text, c.post_id::text, c.parent_id::text, c.root_id::text,
               p.post_key, p.slug AS post_slug, p.title AS post_title,
               pc.author_name AS parent_author_name,
               LEFT(pc.comment_body, 120) AS parent_excerpt,
               c.author_name, c.author_email, c.author_website, c.author_role,
               c.is_staff_reply, c.comment_body, c.status, c.likes_count,
               c.is_pinned, c.source_ip, c.created_at, c.updated_at
        FROM public.website_blog_comments c
        JOIN public.website_blog_posts p ON p.id = c.post_id
        LEFT JOIN public.website_blog_comments pc ON pc.id = c.parent_id
        WHERE {where_sql}
        ORDER BY c.is_pinned DESC, {order_col} {order_dir}
        LIMIT %s OFFSET %s;
        """,
        tuple([*params, page_size, offset]),
    )
    return {
        "success": True,
        "data": {
            "items": _serialize_rows(rows),
            "total": int(tot_row.get("total") or 0),
            "page": page,
            "page_size": page_size,
            "kpis": {
                "total": int(tot_row.get("total") or 0),
                "approved": int(tot_row.get("approved") or 0),
                "pending": int(tot_row.get("pending") or 0),
                "flagged": int(tot_row.get("flagged") or 0),
                "staff_replies": int(tot_row.get("staff_replies") or 0),
            },
        },
    }


@router.patch("/api/platform/website/blog-comments/{comment_id}", tags=["Website CMS Admin"])
async def admin_moderate_blog_comment(
    comment_id: str,
    body: BlogCommentModerationRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    sets: List[str] = []
    vals: List[Any] = []
    if body.status is not None:
        sets.append("status = %s")
        vals.append(body.status)
    if body.is_pinned is not None:
        sets.append("is_pinned = %s")
        vals.append(body.is_pinned)
    if body.comment_body is not None:
        sets.append("comment_body = %s")
        vals.append(body.comment_body.strip())
    if not sets:
        raise HTTPException(status_code=400, detail="No moderation fields supplied.")
    sets.append("updated_at = NOW()")
    vals.append(comment_id.strip())
    row = await exec_one(
        f"UPDATE public.website_blog_comments SET {', '.join(sets)} WHERE id::text = %s AND deleted_at IS NULL RETURNING id::text, status, is_pinned, comment_body, updated_at;",
        tuple(vals),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Comment not found.")
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_BLOG_COMMENT_MODERATED", "website_blog_comments", comment_id, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/blog-comments/{comment_id}/reply", tags=["Website CMS Admin"])
async def admin_staff_reply_blog_comment(
    comment_id: str,
    body: BlogCommentStaffReplyRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update", "platform.website.crud.create")),
):
    parent = await exec_one(
        "SELECT id::text, post_id::text, root_id::text FROM public.website_blog_comments WHERE id::text = %s AND deleted_at IS NULL LIMIT 1;",
        (comment_id.strip(),),
    )
    if not parent:
        raise HTTPException(status_code=404, detail="Parent comment not found.")

    # Auto-approve parent comment when staff replies to it cleanly
    await exec_sql(
        "UPDATE public.website_blog_comments SET status = 'approved', updated_at = NOW() WHERE id::text = %s AND status = 'pending';",
        (comment_id.strip(),),
        fetch=False,
    )

    staff_name = str(actor.get("full_name") or "SHAMIIT Editorial").strip()
    staff_email = str(actor.get("email") or "info@shamiit.com").strip()
    staff_id = str(actor.get("id") or "").strip() or None
    root_id = parent.get("root_id") or parent["id"]

    row = await exec_one(
        """
        INSERT INTO public.website_blog_comments (
            post_id, parent_id, root_id, author_name, author_email, author_role,
            is_staff_reply, staff_user_id, comment_body, status
        )
        VALUES (%s::uuid, %s::uuid, %s::uuid, %s, %s, %s, TRUE, %s::uuid, %s, 'approved')
        RETURNING id::text, post_id::text, parent_id::text, root_id::text,
                  author_name, author_role, is_staff_reply, comment_body, status, created_at;
        """,
        (
            parent["post_id"],
            parent["id"],
            root_id,
            staff_name,
            staff_email,
            (body.author_role or "SHAMIIT Editorial").strip(),
            staff_id,
            body.comment_body.strip(),
        ),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_BLOG_STAFF_REPLY", "website_blog_comments", comment_id, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/blog-comments/bulk-action", tags=["Website CMS Admin"])
async def admin_bulk_blog_comments(
    body: BlogCommentBulkRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update", "platform.website.crud.delete")),
):
    ids = [cid.strip() for cid in body.comment_ids if cid.strip()]
    if not ids:
        return {"success": True, "affected": 0}
    if body.action == "delete":
        await exec_sql(
            "DELETE FROM public.website_blog_comments WHERE id::text = ANY(%s);",
            (ids,),
            fetch=False,
        )
    else:
        status_map = {"approve": "approved", "hide": "hidden", "spam": "spam", "reject": "rejected"}
        await exec_sql(
            "UPDATE public.website_blog_comments SET status = %s, updated_at = NOW() WHERE id::text = ANY(%s);",
            (status_map[body.action], ids),
            fetch=False,
        )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, f"WEBSITE_BLOG_COMMENTS_BULK_{body.action.upper()}", "website_blog_comments", ",".join(ids[:5]), request=request)
    return {"success": True, "affected": len(ids)}


@router.delete("/api/platform/website/blog-comments/{comment_id}", tags=["Website CMS Admin"])
async def admin_delete_blog_comment(
    comment_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_blog_comments WHERE id::text = %s;", (comment_id.strip(),), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_BLOG_COMMENT_DELETED", "website_blog_comments", comment_id, request=request)
    return {"success": True, "deleted": comment_id}


@router.delete("/api/platform/website/blogs/{post_key}", tags=["Website CMS Admin"])
async def admin_delete_blog(
    post_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_blog_posts WHERE post_key = %s;", (post_key,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_BLOG_DELETED", "website_blog_posts", post_key, request=request)
    return {"success": True, "deleted": post_key}


@router.put("/api/platform/website/legal/{doc_key}", tags=["Website CMS Admin"])
async def admin_update_legal_doc(
    doc_key: str,
    body: LegalDocUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    row = await exec_one(
        """
        UPDATE public.website_legal_docs
        SET badge = COALESCE(%s, badge), title = %s, subtitle = %s,
            effective_date = %s, content_md = %s,
            seo_title = COALESCE(%s, seo_title),
            seo_description = COALESCE(%s, seo_description),
            is_published = %s, updated_at = NOW()
        WHERE doc_key = %s
        RETURNING *;
        """,
        (
            body.badge, body.title.strip(), body.subtitle.strip(),
            body.effective_date.strip(), body.content_md.strip(),
            body.seo_title, body.seo_description, body.is_published, doc_key.strip(),
        ),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Legal document not found.")
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_LEGAL_UPDATED", "website_legal_docs", doc_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/shop", tags=["Website CMS Admin"])
async def admin_upsert_shop_item(
    body: ShopItemUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.create", "platform.website.crud.update")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_shop_items (
            sku, slug, product_key, title, edition, category, regular_price_inr, sale_price_inr,
            badge_text, short_desc, full_desc, features, license_terms, activation_steps,
            image_url, is_active, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s::jsonb,%s::jsonb,%s::jsonb,%s,%s,%s,NOW())
        ON CONFLICT (sku) DO UPDATE SET
            slug=EXCLUDED.slug, product_key=EXCLUDED.product_key, title=EXCLUDED.title,
            edition=EXCLUDED.edition, category=EXCLUDED.category,
            regular_price_inr=EXCLUDED.regular_price_inr, sale_price_inr=EXCLUDED.sale_price_inr,
            badge_text=EXCLUDED.badge_text, short_desc=EXCLUDED.short_desc, full_desc=EXCLUDED.full_desc,
            features=EXCLUDED.features, license_terms=EXCLUDED.license_terms,
            activation_steps=EXCLUDED.activation_steps, image_url=EXCLUDED.image_url,
            is_active=EXCLUDED.is_active, sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (
            body.sku.strip(), body.slug.strip(), body.product_key.strip(), body.title.strip(),
            body.edition.strip(), body.category.strip(), body.regular_price_inr, body.sale_price_inr,
            body.badge_text, body.short_desc.strip(), body.full_desc.strip(),
            json.dumps(body.features or []), json.dumps(body.license_terms or []),
            json.dumps(body.activation_steps or []), body.image_url, body.is_active, body.sort_order,
        ),
    )
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_SHOP_SAVED", "website_shop_items", body.sku, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/shop/{sku}", tags=["Website CMS Admin"])
async def admin_delete_shop_item(
    sku: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.delete")),
):
    await exec_sql("DELETE FROM public.website_shop_items WHERE sku = %s;", (sku,), fetch=False)
    await _invalidate_seo_ssr_cache()
    await record_platform_audit(actor, "WEBSITE_SHOP_DELETED", "website_shop_items", sku, request=request)
    return {"success": True, "deleted": sku}


@router.put("/api/platform/website/shop-orders/{order_id}", tags=["Website CMS Admin"])
async def admin_update_shop_order(
    order_id: str,
    body: StatusUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.website.crud.update")),
):
    st = (body.status or "").strip().lower()
    if st not in ("pending_verification", "paid", "license_issued", "refund_requested", "refunded", "cancelled"):
        raise HTTPException(status_code=400, detail=f"Invalid order status '{body.status}'")
    gen_key = (body.license_key or "").strip() or None
    if st == "license_issued" and not gen_key:
        gen_key = f"SHM-LIC-{secrets.token_hex(3).upper()}-{secrets.token_hex(3).upper()}"
    ref_status = (body.refund_status or "").strip() or ("refunded" if st == "refunded" else None)
    if st == "refunded" and not (body.refund_reason or body.admin_notes or "").strip():
        raise HTTPException(status_code=400, detail="Refund reason is mandatory when issuing a refund")
    row = await exec_one(
        """
        UPDATE public.website_cart_orders
        SET status = %s,
            admin_notes = COALESCE(%s, admin_notes),
            license_key = COALESCE(%s, license_key),
            refund_status = COALESCE(%s, refund_status),
            refund_amount = COALESCE(%s, refund_amount),
            refund_reason = COALESCE(%s, refund_reason),
            refunded_at = CASE WHEN %s = 'refunded' THEN COALESCE(refunded_at, NOW()) ELSE refunded_at END,
            updated_at = NOW()
        WHERE id = %s::uuid
        RETURNING *;
        """,
        (
            st,
            body.admin_notes,
            gen_key,
            ref_status,
            body.refund_amount,
            body.refund_reason or (body.admin_notes if st == "refunded" else None),
            st,
            order_id,
        ),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Shop order not found.")
    await record_platform_audit(
        actor,
        "WEBSITE_ORDER_UPDATED",
        "website_cart_orders",
        order_id,
        reason=body.refund_reason or body.admin_notes,
        request=request,
        metadata={"status": st, "license_key": bool(row.get("license_key")), "refund_amount": body.refund_amount},
    )
    try:
        cust_email = str(row.get("customer_email") or "").strip()
        if st in ("license_issued", "refunded", "cancelled") and "@" in cust_email:
            import asyncio as _asyncio
            from app.services.email_service import get_email_service
            lic_html = f"<p><strong>Activation License Key:</strong> <code>{row.get('license_key')}</code></p>" if row.get("license_key") and st == "license_issued" else ""
            ref_html = f"<p><strong>Refund Amount:</strong> INR {row.get('refund_amount') or row.get('subtotal_inr')}<br/><strong>Reason:</strong> {row.get('refund_reason') or body.admin_notes or ''}</p>" if st == "refunded" else ""
            await _asyncio.to_thread(
                get_email_service().send_email,
                to_email=cust_email,
                subject=f"SHAMIIT Store Order {row.get('order_ref')} — {st.replace('_', ' ').title()}",
                html_content=f"<p>Hello {row.get('customer_name')},</p><p>Your order <strong>{row.get('order_ref')}</strong> has been updated to <strong>{st.replace('_', ' ').title()}</strong>.</p>{lic_html}{ref_html}",
            )
    except Exception:
        pass
    return {"success": True, "data": _serialize_row(row)}


# ============================================================================
# 5. SEARCH ENGINE CRAWLER & SEO INFRASTRUCTURE (robots.txt, sitemap.xml, SSR)
# ============================================================================
@router.get("/api/public/website/robots.txt", response_class=PlainTextResponse, tags=["SEO"])
async def public_robots_txt(request: Request):
    import hashlib as _hl
    _base = _site_origin(request)
    _host = sanitize_host((_base.split("://", 1)[-1] or "").split("/", 1)[0])
    feed_key = f"seo_feed:v1:{_host}:robots"
    txt: Optional[str] = None
    if os.environ.get("TESTING") != "1":
        try:
            rc = get_redis()
            if rc is not None:
                txt = await rc.get(feed_key)
        except Exception:
            pass
    if not txt:
        sitemap_line = f"Sitemap: {_base}/sitemap.xml\n" if _base else ""
        txt = (
            "User-agent: *\n"
            "Allow: /\n"
            "Disallow: /api/\n"
            "Disallow: /auth/\n"
            "Disallow: /rest/\n"
            "Disallow: /platform/\n"
            "Disallow: /console/\n"
            "Disallow: /login\n"
            "Disallow: /activate-partner\n"
            "Disallow: /forgot-password\n"
            "Disallow: /otp-verification\n"
            "Disallow: /reset-password\n"
            "Disallow: /password-reset-success\n"
            "Disallow: /meet/\n\n"
            "User-agent: AhrefsBot\n"
            "Crawl-delay: 10\n\n"
            "User-agent: SemrushBot\n"
            "Crawl-delay: 10\n\n"
            "User-agent: PetalBot\n"
            "Crawl-delay: 10\n\n"
            "User-agent: MJ12bot\n"
            "Crawl-delay: 10\n\n"
            "User-agent: DotBot\n"
            "Crawl-delay: 10\n\n"
            + sitemap_line
        )
        if os.environ.get("TESTING") != "1":
            try:
                rc = get_redis()
                if rc is not None:
                    await rc.setex(feed_key, PUBLIC_CACHE_TTL_SECONDS, txt)
            except Exception:
                pass
        write_snapshot(_host, "robots", txt)

    etag = f'W/"{_hl.sha1(txt.encode("utf-8")).hexdigest()[:16]}"'
    hdrs = {"ETag": etag, "Cache-Control": PUBLIC_CACHE_CONTROL}
    if (request.headers.get("if-none-match") or "").strip() == etag:
        return Response(status_code=304, headers=hdrs)
    return PlainTextResponse(txt, headers=hdrs)


@router.get("/api/public/website/rss.xml", tags=["SEO"])
async def public_rss_xml(request: Request):
    """Live RSS 2.0 feed of published SHAMIIT insights (cached 24h in Redis + Disk)."""
    import hashlib as _hl
    import html as htmllib
    from email.utils import format_datetime

    _base = _site_origin(request)
    _host = sanitize_host((_base.split("://", 1)[-1] or "").split("/", 1)[0])
    feed_key = f"seo_feed:v1:{_host}:rss"
    rss: Optional[str] = None
    if os.environ.get("TESTING") != "1":
        try:
            rc = get_redis()
            if rc is not None:
                rss = await rc.get(feed_key)
        except Exception:
            pass
    if not rss:
        blogs = await exec_sql(
            """
            SELECT slug, title, category, author_name, excerpt, published_at, updated_at
            FROM public.website_blog_posts
            WHERE is_published = TRUE
            ORDER BY published_at DESC NULLS LAST, sort_order ASC
            LIMIT 50;
            """
        ) or []
        items_xml = []
        for b in blogs:
            link = f"{_base}/blog/{b['slug']}/" if _base else f"/blog/{b['slug']}/"
            pub_dt = b.get("published_at") or b.get("updated_at")
            pub_rfc = format_datetime(pub_dt) if pub_dt else ""
            items_xml.append(
                f"  <item>\n"
                f"    <title>{htmllib.escape(b.get('title') or '')}</title>\n"
                f"    <link>{htmllib.escape(link)}</link>\n"
                f"    <guid isPermaLink=\"true\">{htmllib.escape(link)}</guid>\n"
                f"    <category>{htmllib.escape(b.get('category') or 'Engineering & AI')}</category>\n"
                f"    <author>info@shamiit.com ({htmllib.escape(b.get('author_name') or 'SHAMIIT Engineering')})</author>\n"
                f"    <description>{htmllib.escape(b.get('excerpt') or '')}</description>\n"
                + (f"    <pubDate>{pub_rfc}</pubDate>\n" if pub_rfc else "")
                + "  </item>"
            )
        rss = (
            '<?xml version="1.0" encoding="UTF-8"?>\n'
            '<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">\n'
            '<channel>\n'
            '  <title>SHAMIIT — Engineering, AI &amp; Digital Innovation Insights</title>\n'
            f'  <link>{htmllib.escape(_base + "/blog/" if _base else "/blog/")}</link>\n'
            f'  <atom:link href="{htmllib.escape(_base + "/rss.xml" if _base else "/rss.xml")}" rel="self" type="application/rss+xml"/>\n'
            '  <description>Technical insights, software architecture, AI automation, and EduSHAMIIT research from Shami Innovation and Technologies LLP.</description>\n'
            '  <language>en-in</language>\n'
            + "\n".join(items_xml)
            + "\n</channel>\n</rss>\n"
        )
        if os.environ.get("TESTING") != "1":
            try:
                rc = get_redis()
                if rc is not None:
                    await rc.setex(feed_key, PUBLIC_CACHE_TTL_SECONDS, rss)
            except Exception:
                pass
        write_snapshot(_host, "rss", rss)

    etag = f'W/"{_hl.sha1(rss.encode("utf-8")).hexdigest()[:16]}"'
    hdrs = {"ETag": etag, "Cache-Control": PUBLIC_CACHE_CONTROL}
    if (request.headers.get("if-none-match") or "").strip() == etag:
        return Response(status_code=304, headers=hdrs)
    return Response(content=rss, media_type="application/rss+xml", headers=hdrs)


@router.get("/api/public/website/indexnow-key.txt", response_class=PlainTextResponse, tags=["SEO"])
async def public_indexnow_key(request: Request):
    cfg = await _get_setting("seo_indexing", {"indexnow_key": "shamiit2026indexnow8f4c9a1e3b7d"})
    key_val = str(cfg.get("indexnow_key") or "shamiit2026indexnow8f4c9a1e3b7d").strip()
    _base = _site_origin(request)
    _host = sanitize_host((_base.split("://", 1)[-1] or "").split("/", 1)[0])
    write_snapshot(_host, "indexnow", key_val)
    return PlainTextResponse(key_val, headers={"Cache-Control": PUBLIC_CACHE_CONTROL})


def _md_to_semantic_html(md_text: str) -> str:
    """Convert structured CMS Markdown into clean, XSS-safe semantic HTML5 for search crawlers."""
    import html as htmllib

    if not md_text:
        return ""

    def fmt_inline(text: str) -> str:
        parts = re.split(r"(`[^`]+`)", text)
        out_parts: List[str] = []
        for idx, part in enumerate(parts):
            if idx % 2 == 1 and part.startswith("`") and part.endswith("`"):
                out_parts.append(f"<code>{htmllib.escape(part[1:-1], quote=True)}</code>")
                continue
            seg = htmllib.escape(part, quote=True)
            seg = re.sub(
                r"\[([^\]]+)\]\(((?:https?://|/|mailto:)[^)\s]+)\)",
                r'<a href="\2">\1</a>',
                seg,
            )
            seg = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", seg)
            seg = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"<em>\1</em>", seg)
            out_parts.append(seg)
        return "".join(out_parts)

    blocks: List[str] = []
    para_lines: List[str] = []
    quote_lines: List[str] = []
    list_items: List[str] = []
    list_tag: Optional[str] = None

    def flush_para() -> None:
        nonlocal para_lines
        if para_lines:
            blocks.append(f"<p>{fmt_inline(' '.join(para_lines))}</p>")
            para_lines = []

    def flush_quote() -> None:
        nonlocal quote_lines
        if quote_lines:
            blocks.append(f"<blockquote><p>{'<br/>'.join(fmt_inline(q) for q in quote_lines)}</p></blockquote>")
            quote_lines = []

    def flush_list() -> None:
        nonlocal list_items, list_tag
        if list_items and list_tag:
            items_html = "".join(f"<li>{fmt_inline(it)}</li>" for it in list_items)
            blocks.append(f"<{list_tag}>{items_html}</{list_tag}>")
            list_items = []
            list_tag = None

    for raw_line in md_text.replace("\r\n", "\n").split("\n"):
        line = raw_line.strip()
        if not line:
            flush_para()
            flush_quote()
            flush_list()
            continue
        if line in ("---", "***", "___"):
            flush_para()
            flush_quote()
            flush_list()
            blocks.append("<hr/>")
            continue
        h_match = re.match(r"^(#{1,4})\s+(.+)$", line)
        if h_match:
            flush_para()
            flush_quote()
            flush_list()
            lvl = len(h_match.group(1))
            blocks.append(f"<h{lvl}>{fmt_inline(h_match.group(2).strip())}</h{lvl}>")
            continue
        if line.startswith(">"):
            flush_para()
            flush_list()
            quote_lines.append(line[1:].strip())
            continue
        ul_match = re.match(r"^[-*]\s+(.+)$", line)
        if ul_match:
            flush_para()
            flush_quote()
            if list_tag and list_tag != "ul":
                flush_list()
            list_tag = "ul"
            list_items.append(ul_match.group(1).strip())
            continue
        ol_match = re.match(r"^\d+\.\s+(.+)$", line)
        if ol_match:
            flush_para()
            flush_quote()
            if list_tag and list_tag != "ol":
                flush_list()
            list_tag = "ol"
            list_items.append(ol_match.group(1).strip())
            continue
        flush_quote()
        flush_list()
        para_lines.append(line)

    flush_para()
    flush_quote()
    flush_list()
    return "\n".join(blocks)


def _norm_seo_path(raw: str) -> str:
    clean_raw = (raw or "/").split("?", 1)[0].split("#", 1)[0].strip()
    if not clean_raw or clean_raw == "/":
        return "/"
    return "/" + clean_raw.strip("/") + "/"


@router.get("/api/public/website/sitemap.xml", tags=["SEO"])
async def public_sitemap_xml(request: Request):
    import hashlib as _hl
    _base = _site_origin(request)
    _host = sanitize_host((_base.split("://", 1)[-1] or "").split("/", 1)[0])
    feed_key = f"seo_feed:v1:{_host}:sitemap"
    xml: Optional[str] = None
    if os.environ.get("TESTING") != "1":
        try:
            rc = get_redis()
            if rc is not None:
                xml = await rc.get(feed_key)
        except Exception:
            pass
    if not xml:
        redirects = await exec_sql(
            "SELECT source_path FROM public.website_redirects WHERE is_active = TRUE;"
        )
        redirect_sources = set()
        for r in (redirects or []):
            sp = _norm_seo_path(r.get("source_path") or "")
            if sp != "/":
                redirect_sources.add(sp)

        pages = await exec_sql(
            "SELECT canonical_path, updated_at FROM public.website_pages WHERE is_published = TRUE ORDER BY sort_order ASC;"
        )
        products = await exec_sql(
            "SELECT href, updated_at FROM public.website_products WHERE is_active = TRUE AND LEFT(href, 1) = '/' ORDER BY sort_order ASC;"
        )
        legal_docs = await exec_sql(
            "SELECT doc_key, updated_at FROM public.website_legal_docs WHERE is_published = TRUE ORDER BY sort_order ASC;"
        )
        blogs = await exec_sql(
            "SELECT slug, updated_at FROM public.website_blog_posts WHERE is_published = TRUE ORDER BY sort_order ASC;"
        )
        shop = await exec_sql(
            "SELECT slug, updated_at FROM public.website_shop_items WHERE is_active = TRUE ORDER BY sort_order ASC;"
        )

        pub_anns = await exec_sql(
            """
            SELECT COALESCE(NULLIF(slug, ''), id::text) AS slug, updated_at
            FROM public.platform_announcements
            WHERE is_public = TRUE AND LOWER(status) = 'published'
              AND (expires_at IS NULL OR expires_at > NOW())
            ORDER BY COALESCE(published_at, created_at) DESC
            LIMIT 100;
            """
        )

        urls: List[tuple[str, str, str]] = []
        seen = set()

        def _add_url(rel_path: str, lm: str, prio: str) -> None:
            cp = _norm_seo_path(rel_path)
            if cp in redirect_sources or cp in seen:
                return
            seen.add(cp)
            urls.append((f"{_base}{cp}" if _base else cp, lm, prio))

        for p in (pages or []):
            lm = p["updated_at"].date().isoformat() if p.get("updated_at") else "2026-12-20"
            cp = _norm_seo_path(p["canonical_path"])
            _add_url(cp, lm, "1.0" if cp == "/" else "0.9")

        _add_url("/shop/", "2026-12-20", "0.9")
        _add_url("/announcements/", "2026-12-28", "0.9")
        for cat_slug in (
            "product-launches",
            "company-updates",
            "partnerships",
            "events",
            "important-notices",
        ):
            _add_url(f"/announcements/category/{cat_slug}/", "2026-12-28", "0.8")

        for pa in (pub_anns or []):
            lm = pa["updated_at"].date().isoformat() if pa.get("updated_at") else "2026-12-28"
            _add_url(f"/announcements/{pa['slug']}/", lm, "0.75")

        for pr in (products or []):
            href = pr["href"].split("#")[0]
            if href.startswith("/"):
                lm = pr["updated_at"].date().isoformat() if pr.get("updated_at") else "2026-12-20"
                _add_url(href, lm, "0.85")

        for ld in (legal_docs or []):
            lm = ld["updated_at"].date().isoformat() if ld.get("updated_at") else "2026-12-20"
            _add_url(f"/{ld['doc_key']}/", lm, "0.6")

        for b in (blogs or []):
            lm = b["updated_at"].date().isoformat() if b.get("updated_at") else "2026-12-20"
            _add_url(f"/blog/{b['slug']}/", lm, "0.75")

        for s in (shop or []):
            lm = s["updated_at"].date().isoformat() if s.get("updated_at") else "2026-12-20"
            _add_url(f"/product/{s['slug']}/", lm, "0.85")

        for extra in ("/software-development/", "/game-development/", "/desktop-games/", "/parth-ai/"):
            _add_url(extra, "2026-12-20", "0.8")

        body = "\n".join(
            f"  <url>\n    <loc>{u}</loc>\n    <lastmod>{lm}</lastmod>\n    <changefreq>weekly</changefreq>\n    <priority>{pr}</priority>\n  </url>"
            for u, lm, pr in urls
        )
        xml = f'<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n{body}\n</urlset>\n'
        if os.environ.get("TESTING") != "1":
            try:
                rc = get_redis()
                if rc is not None:
                    await rc.setex(feed_key, PUBLIC_CACHE_TTL_SECONDS, xml)
            except Exception:
                pass
        write_snapshot(_host, "sitemap", xml)

    etag = f'W/"{_hl.sha1(xml.encode("utf-8")).hexdigest()[:16]}"'
    hdrs = {"ETag": etag, "Cache-Control": PUBLIC_CACHE_CONTROL}
    if (request.headers.get("if-none-match") or "").strip() == etag:
        return Response(status_code=304, headers=hdrs)
    return Response(content=xml, media_type="application/xml", headers=hdrs)


@router.get("/api/public/website/seo-render", response_class=HTMLResponse, tags=["SEO"])
async def seo_crawler_render(request: Request, path: str = Query("/")):
    """Route-specific semantic HTML5 + Schema.org JSON-LD SSR snapshot for search & AI crawlers."""
    import html as htmllib

    def e(v: Any) -> str:
        return htmllib.escape(str(v) if v is not None else "", quote=True)
    _req_origin = _site_origin(request)
    _cache_host = (_req_origin.split("://", 1)[-1] if "://" in _req_origin else _req_origin) or "default"
    clean = _norm_seo_path(path)
    bare = clean.strip("/")
    bare_decoded = unquote(bare).lower().strip("/")
    ssr_cache_key = f"seo_ssr:v2:{_cache_host}:{clean}"

    import hashlib
    _public_aliases = {
        "book-meeting": "/book-a-meeting/",
        "book": "/book-a-meeting/",
        "start-project": "/start-a-project/",
        "terms": "/terms-of-service/",
        "terms-and-conditions": "/terms-of-service/",
        "privacy": "/privacy-policy/",
        "refund": "/refund-policy/",
        "refunds": "/refund-policy/",
        "about-us": "/about/",
        "contact-us": "/contact/",
        "blogs": "/blog/",
        "faqs": "/faq/",
        "my-account": "/login",
        "apni-coaching-product-key-2": "/apni-coaching-product-key/",
        "category/products": "/products/",
        "category/software-development-it-rd": "/solutions/",
        "category/business": "/blog/",
        "category/research-desk": "/blog/",
        "category/uncategorized": "/blog/",
    }
    if bare in _public_aliases:
        return RedirectResponse(url=_public_aliases[bare], status_code=301)
    if bare_decoded == "open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-\u20b910000-per-month-2":
        return RedirectResponse(
            url="/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-%e2%82%b910000-per-month/",
            status_code=301,
        )
    if bare.startswith("category/"):
        return RedirectResponse(url="/blog/", status_code=301)

    redir_cache_key = f"seo_redir:v1:{bare}"
    if os.environ.get("TESTING") != "1":
        try:
            rc = get_redis()
            if rc is not None:
                cached_redir = await rc.get(redir_cache_key)
                if cached_redir and cached_redir != "__NONE__":
                    try:
                        r_obj = json.loads(cached_redir)
                        if r_obj.get("target_path"):
                            return RedirectResponse(
                                url=r_obj["target_path"],
                                status_code=int(r_obj.get("http_status") or 301),
                            )
                    except Exception:
                        pass
                cached_html = await rc.get(ssr_cache_key)
                if cached_html:
                    etag = f'W/"{hashlib.sha1(cached_html.encode("utf-8")).hexdigest()[:16]}"'
                    inm = (request.headers.get("if-none-match") or "").strip()
                    hdrs = {
                        "ETag": etag,
                        "X-SEO-Cache": "HIT",
                        "Cache-Control": PUBLIC_CACHE_CONTROL,
                    }
                    if inm and inm == etag:
                        return Response(status_code=304, headers=hdrs)
                    write_snapshot(_cache_host, "ssr", cached_html, route_path=clean)
                    return HTMLResponse(cached_html, headers=hdrs)
        except Exception:
            pass

    redir = await exec_one(
        """
        SELECT target_path, http_status
        FROM public.website_redirects
        WHERE is_active = TRUE
          AND (source_path = %s OR source_path = %s OR TRIM(BOTH '/' FROM source_path) = %s)
        LIMIT 1;
        """,
        (clean, "/" + bare if bare else "/", bare),
    )
    if redir and redir.get("target_path"):
        tgt = redir["target_path"].strip()
        if _norm_seo_path(tgt) != clean:
            st_code = int(redir.get("http_status") or 301)
            if os.environ.get("TESTING") != "1":
                try:
                    rc = get_redis()
                    if rc is not None:
                        await rc.setex(redir_cache_key, PUBLIC_CACHE_TTL_SECONDS, json.dumps({"target_path": tgt, "http_status": st_code}))
                except Exception:
                    pass
            return RedirectResponse(url=tgt, status_code=st_code)
    elif os.environ.get("TESTING") != "1":
        try:
            rc = get_redis()
            if rc is not None:
                await rc.setex(redir_cache_key, PUBLIC_CACHE_TTL_SECONDS, "__NONE__")
        except Exception:
            pass

    (
        settings_rows,
        pages,
        products,
        services,
        industries,
        portfolio,
        faqs,
        blogs,
        legal_docs,
        testimonials,
        shop_items,
        open_jobs,
    ) = await asyncio.gather(
        exec_sql("SELECT setting_key, value_json FROM public.website_settings;"),
        exec_sql("SELECT * FROM public.website_pages WHERE is_published = TRUE ORDER BY sort_order ASC;"),
        exec_sql(
            "SELECT product_key, name, category, status, tier, catalog_group, is_purchasable, href, external_url, short_desc, full_desc, features "
            "FROM public.website_products WHERE is_active = TRUE ORDER BY sort_order;"
        ),
        exec_sql(
            "SELECT service_key, category_slug, category_title, name, short_desc, target_href "
            "FROM public.website_services WHERE is_active = TRUE ORDER BY sort_order;"
        ),
        exec_sql(
            "SELECT industry_key, title, short_desc, challenges, solutions_text "
            "FROM public.website_industries WHERE is_active = TRUE ORDER BY sort_order;"
        ),
        exec_sql(
            "SELECT project_key, title, category, status, short_desc, outcome_text, case_study_url "
            "FROM public.website_portfolio WHERE is_active = TRUE ORDER BY sort_order;"
        ),
        exec_sql("SELECT category, question, answer FROM public.website_faqs WHERE is_active = TRUE ORDER BY sort_order;"),
        exec_sql(
            "SELECT id::text, post_key, slug, legacy_path, title, subtitle, category, author_name, author_role, published_label, published_at, read_time, excerpt, content_md, tags, cover_image_url, seo_title, seo_description, canonical_url, focus_keyword, updated_at "
            "FROM public.website_blog_posts WHERE is_published = TRUE ORDER BY sort_order ASC, published_at DESC;"
        ),
        exec_sql(
            "SELECT doc_key, slug, badge, title, subtitle, effective_date, content_md, seo_title, seo_description, updated_at "
            "FROM public.website_legal_docs WHERE is_published = TRUE ORDER BY sort_order;"
        ),
        exec_sql("SELECT author_name, author_role, category, quote FROM public.website_testimonials WHERE is_active = TRUE ORDER BY sort_order;"),
        exec_sql(
            "SELECT sku, slug, product_key, title, edition, category, regular_price_inr, sale_price_inr, short_desc, full_desc, features, license_terms, activation_steps "
            "FROM public.website_shop_items WHERE is_active = TRUE ORDER BY sort_order;"
        ),
        exec_sql(
            """
            SELECT id::text, job_title, slug, department, location, employment_type, work_mode, experience_required, description, job_posting_date, application_deadline
            FROM public.recruitment_jobs
            WHERE is_deleted = false AND is_public = true AND publishing_status = 'Active'
            ORDER BY is_featured DESC, created_at DESC LIMIT 30;
            """
        ),
    )
    settings_rows = settings_rows or []
    pages = pages or []
    products = products or []
    services = services or []
    industries = industries or []
    portfolio = portfolio or []
    faqs = faqs or []
    blogs = blogs or []
    legal_docs = legal_docs or []
    testimonials = testimonials or []
    shop_items = shop_items or []
    open_jobs = open_jobs or []
    settings_map: Dict[str, Any] = {r["setting_key"]: r["value_json"] for r in settings_rows}
    seo_company = settings_map.get("seo_company") or {}
    global_cfg = settings_map.get("global") or {}
    footer_cfg = settings_map.get("footer") or {}
    store_cfg = settings_map.get("store_config") or {}
    currency_code = str(store_cfg.get("currency_code") or "INR").strip().upper()

    pages_by_key = {p["page_key"]: p for p in pages}
    org_name = seo_company.get("organization_name") or "SHAMIIT"
    legal_name = seo_company.get("legal_name") or "Shami Innovation and Technologies LLP"
    llpin = seo_company.get("llpin") or "ABZ-3395"
    company_desc = (
        seo_company.get("description")
        or "Shami Innovation and Technologies LLP (SHAMIIT) builds scalable enterprise software, AI automation, multi-tenant cloud platforms, and proprietary digital products."
    )
    company_email = seo_company.get("email") or footer_cfg.get("email") or "info@shamiit.com"
    company_phone = seo_company.get("telephone") or footer_cfg.get("phone") or "+91 95484 50539"
    raw_addr = seo_company.get("address")
    if isinstance(raw_addr, dict):
        addr_ld: Dict[str, Any] = {"@type": "PostalAddress", **{k: v for k, v in raw_addr.items() if v}}
        company_addr = ", ".join(
            str(x).strip()
            for x in (
                raw_addr.get("streetAddress"),
                raw_addr.get("addressLocality"),
                raw_addr.get("addressRegion"),
                raw_addr.get("postalCode"),
                raw_addr.get("addressCountry"),
            )
            if x
        ) or "Greater Noida, Uttar Pradesh, India"
    else:
        company_addr = str(raw_addr or "Greater Noida, Uttar Pradesh, India").strip()
        addr_ld = {
            "@type": "PostalAddress",
            "streetAddress": company_addr,
            "addressLocality": "Greater Noida",
            "addressRegion": "Uttar Pradesh",
            "addressCountry": "IN",
        }
    same_as = seo_company.get("same_as") or [
        "https://offcampuscareer.com",
        footer_cfg.get("linkedin_url") or "https://www.linkedin.com/company/shamiit",
    ]
    same_as = [str(u).strip() for u in same_as if str(u).strip().startswith("http")]
    knows_about = seo_company.get("knows_about") or [
        "Custom Software Development",
        "Artificial Intelligence & Automation",
        "Education ERP Systems",
        "Multi-Tenant SaaS Architecture",
        "Web, Mobile & Enterprise API Engineering",
    ]

    _base = _site_origin(request, seo_company.get("url"))

    org_node: Dict[str, Any] = {
        "@type": "Organization",
        "@id": f"{_base}/#organization",
        "name": org_name,
        "legalName": legal_name,
        "url": seo_company.get("url") or f"{_base}/",
        "logo": seo_company.get("logo_url") or f"{_base}/icons/Icon-512.png",
        "description": company_desc,
        "taxID": llpin,
        "identifier": {"@type": "PropertyValue", "propertyID": "MCA LLPIN", "value": llpin},
        "email": company_email,
        "telephone": company_phone,
        "address": addr_ld,
        "knowsAbout": knows_about,
    }
    if same_as:
        org_node["sameAs"] = same_as

    website_node: Dict[str, Any] = {
        "@type": "WebSite",
        "@id": f"{_base}/#website",
        "name": f"{org_name} — {legal_name}",
        "url": f"{_base}/",
        "publisher": {"@id": f"{_base}/#organization"},
    }

    # Route matching: Legal Doc -> Blog Post -> Shop SKU / Product -> Store -> CMS Page
    matched_legal = next(
        (d for d in legal_docs if bare in (d.get("doc_key", "").strip("/"), d.get("slug", "").strip("/"))),
        None,
    )
    matched_blog = None
    if bare.startswith("blog/"):
        b_slug = unquote(bare[len("blog/"):]).lower().strip("/")
        matched_blog = next(
            (b for b in blogs if b_slug in ((b.get("slug") or "").lower(), (b.get("post_key") or "").lower())),
            None,
        )
    elif bare and bare not in {"", "products", "solutions", "industries", "portfolio", "about", "careers", "contact", "book-a-meeting", "start-a-project", "service", "blog", "faq", "testimonial", "shop", "store"}:
        matched_blog = next(
            (
                b for b in blogs
                if bare_decoded in (
                    (b.get("slug") or "").lower().strip("/"),
                    (b.get("post_key") or "").lower().strip("/"),
                    (b.get("legacy_path") or "").lower().strip("/"),
                    unquote(b.get("legacy_path") or "").lower().strip("/"),
                )
            ),
            None,
        )

    _legacy_sku_aliases = {
        "apna-school-lifetime-license-activation-key-official-product": "apna-school-lifetime-license",
        "apni-coaching-product-key": "apni-coaching-smart-coaching-institute-management-software",
        "meri-gym-national-product-key": "meri-gym-india-lifetime-license-key",
        "meri-gym-global-activation-key": "meri-gym-global-lifetime-product-license-international-edition",
    }
    sku_lookup = _legacy_sku_aliases.get(bare, bare)
    matched_sku = None
    if bare.startswith("product/"):
        p_slug = bare[len("product/"):].strip("/")
        matched_sku = next(
            (s for s in shop_items if p_slug in (s.get("slug", ""), s.get("sku", "").lower())),
            None,
        )
    if not matched_sku:
        matched_sku = next((s for s in shop_items if s.get("slug", "") == sku_lookup), None)

    _top_level_reserved = {
        "", "products", "solutions", "industries", "portfolio", "about",
        "careers", "contact", "book-a-meeting", "start-a-project",
        "service", "blog", "announcements", "faq", "testimonial", "shop", "store",
    }
    matched_announcement = None
    matched_ann_category = None
    if bare.startswith("announcements/category/"):
        c_slug = unquote(bare[len("announcements/category/"):]).lower().strip("/")
        if c_slug:
            matched_ann_category = c_slug
    elif bare.startswith("announcements/"):
        a_slug = unquote(bare[len("announcements/"):]).lower().strip("/")
        if a_slug:
            matched_announcement = await exec_one(
                """
                SELECT id::text, COALESCE(NULLIF(slug, ''), id::text) AS slug, title, summary, body,
                       category, priority, cover_image_url, video_url, attachments, division_tags,
                       seo_title, seo_description, seo_keywords, published_at, updated_at
                FROM public.platform_announcements
                WHERE is_public = TRUE AND LOWER(status) = 'published'
                  AND (expires_at IS NULL OR expires_at > NOW())
                  AND (LOWER(COALESCE(slug, '')) = %s OR id::text = %s)
                LIMIT 1;
                """,
                (a_slug, a_slug),
            )
    matched_product = (
        None
        if bare in _top_level_reserved
        else next(
            (
                p
                for p in products
                if bare in (
                    p.get("product_key", "").strip("/"),
                    "" if "#" in (p.get("href") or "") else (p.get("href") or "").strip("/"),
                )
            ),
            None,
        )
    )
    if not matched_product and bare == "game-development":
        matched_product = next(
            (p for p in products if p.get("product_key") == "shamiit-games"),
            None,
        )
    if matched_sku and not matched_product:
        matched_product = next(
            (p for p in products if p.get("product_key") == matched_sku.get("product_key")),
            None,
        )

    def _breadcrumb(crumbs: List[tuple[str, str]]) -> Dict[str, Any]:
        return {
            "@type": "BreadcrumbList",
            "itemListElement": [
                {"@type": "ListItem", "position": idx + 1, "name": name, "item": url}
                for idx, (name, url) in enumerate(crumbs)
            ],
        }

    graph: List[Dict[str, Any]] = [org_node, website_node]
    canon = f"{_base}{clean}" if _base else clean
    title = f"{org_name} | Software Engineering, AI & Digital Products"
    desc = company_desc
    h1 = "We engineer what's next."
    sub = company_desc
    main_sections_html = ""
    og_type = "website"

    status_code = 200
    robots_directive = "index, follow, max-snippet:-1, max-image-preview:large, max-video-preview:-1"
    og_image_url = seo_company.get("logo_url") or f"{_base}/icons/Icon-512.png"

    if matched_ann_category:
        cat_label = matched_ann_category.replace("-", " ").title()
        canon = f"{_base}/announcements/category/{matched_ann_category}/" if _base else f"/announcements/category/{matched_ann_category}/"
        title = f"{cat_label} — SHAMIIT Public Announcements"
        desc = f"Official SHAMIIT corporate and product updates filtered under {cat_label}."
        h1 = f"{cat_label} Announcements"
        sub = desc
        cat_feed = await call_sp(
            "fn_public_list_announcements",
            "%s, %s, %s, %s, %s::INT, %s::INT, %s, %s::BOOLEAN",
            (matched_ann_category, None, None, "most_recent", 1, 25, None, None),
        ) or {}
        cat_items = cat_feed.get("items") or []
        ann_html = "".join(
            f'<li><a href="/announcements/{e(a["slug"])}/"><strong>{e(a["title"])}</strong></a>: {e(a.get("summary") or "")}</li>'
            for a in cat_items
        )
        main_sections_html = (
            f'<section><h2>{e(cat_label)}</h2><ul>{ann_html or "<li>No notices in this category yet.</li>"}</ul></section>'
            f'<p><a href="/announcements/">View all Public Announcements</a></p>'
        )
        graph.append({"@type": "CollectionPage", "name": h1, "description": desc, "url": canon, "publisher": {"@id": f"{_base}/#organization"}})
        graph.append(_breadcrumb([("Home", f"{_base}/"), ("Announcements", f"{_base}/announcements/"), (cat_label, canon)]))

    elif matched_announcement:
        og_type = "article"
        a_slug = matched_announcement["slug"]
        canon = f"{_base}/announcements/{a_slug}/" if _base else f"/announcements/{a_slug}/"
        title = matched_announcement.get("seo_title") or f"{matched_announcement['title']} — {org_name} Announcements"
        desc = matched_announcement.get("seo_description") or matched_announcement.get("summary") or (matched_announcement.get("body") or "")[:180] or company_desc
        h1 = matched_announcement["title"]
        sub = matched_announcement.get("summary") or ""
        if matched_announcement.get("cover_image_url"):
            cov = str(matched_announcement["cover_image_url"])
            og_image_url = cov if cov.startswith("http") else (f"{_base}{cov if cov.startswith('/') else '/' + cov}" if _base else (cov if cov.startswith('/') else '/' + cov))
        divs = matched_announcement.get("division_tags") or []
        div_line = f"<p>Divisions: {', '.join(e(str(d)) for d in divs)}</p>" if divs else ""
        vid_line = f'<p>Video: <a href="{e(str(matched_announcement.get("video_url")))}">Watch Video</a></p>' if matched_announcement.get("video_url") else ""
        main_sections_html = (
            f'<article><header><p>Category: {e(matched_announcement.get("category") or "Company Update")}</p>{div_line}</header>'
            f'{vid_line}<section>{_md_to_semantic_html(matched_announcement.get("body") or "")}</section></article>'
            f'<p><a href="/announcements/">View all Public Announcements</a></p>'
        )
        graph.append({
            "@type": "NewsArticle",
            "headline": h1[:110],
            "description": desc,
            "image": og_image_url,
            "publisher": {"@id": f"{_base}/#organization"},
            "mainEntityOfPage": {"@type": "WebPage", "@id": canon},
        })
        graph.append(_breadcrumb([("Home", f"{_base}/"), ("Announcements", f"{_base}/announcements/"), (h1, canon)]))

    elif matched_legal:
        canon = (f"{_base}/{matched_legal['doc_key']}/" if _base else f"/{matched_legal['doc_key']}/")
        title = matched_legal.get("seo_title") or f"{matched_legal['title']} — {org_name}"
        desc = matched_legal.get("seo_description") or matched_legal.get("subtitle") or company_desc
        h1 = matched_legal["title"]
        sub = matched_legal.get("subtitle") or ""
        body_html = _md_to_semantic_html(matched_legal.get("content_md") or "")
        other_docs = "".join(
            f'<li><a href="/{e(d["doc_key"])}/">{e(d["title"])}</a> — {e(d.get("subtitle") or "")}</li>'
            for d in legal_docs
        )
        main_sections_html = (
            f'<article><header><p><strong>{e(matched_legal.get("badge") or "Policy")}</strong> · '
            f'Effective: {e(matched_legal.get("effective_date") or "2026")}</p></header>'
            f'<section>{body_html}</section></article>'
            f'<section><h2>All Governance &amp; Legal Policies</h2><ul>{other_docs}</ul></section>'
        )
        graph.append({
            "@type": "WebPage",
            "url": canon,
            "name": h1,
            "description": desc,
            "about": {"@id": f"{_base}/#organization"},
            "publisher": {"@id": f"{_base}/#organization"},
        })
        graph.append(_breadcrumb([("Home", f"{_base}/"), (h1, canon)]))

    elif matched_blog:
        og_type = "article"
        canon = matched_blog.get("canonical_url") or (f"{_base}/blog/{matched_blog['slug']}/" if _base else f"/blog/{matched_blog['slug']}/")
        title = matched_blog.get("seo_title") or f"{matched_blog['title']} — {org_name} Insights"
        desc = matched_blog.get("seo_description") or matched_blog.get("excerpt") or company_desc
        h1 = matched_blog["title"]
        sub = matched_blog.get("excerpt") or ""
        clean_blog_md = _strip_legacy_reply_tail(matched_blog.get("content_md") or "")
        body_html = _md_to_semantic_html(clean_blog_md)
        if matched_blog.get("cover_image_url"):
            cov = str(matched_blog["cover_image_url"])
            og_image_url = cov if cov.startswith("http") else (f"{_base}{cov if cov.startswith('/') else '/' + cov}" if _base else (cov if cov.startswith('/') else '/' + cov))

        approved_comments = await exec_sql(
            """
            SELECT author_name, author_role, is_staff_reply, comment_body, created_at
            FROM public.website_blog_comments
            WHERE post_id = %s::uuid AND status = 'approved' AND deleted_at IS NULL
            ORDER BY is_pinned DESC, created_at ASC
            LIMIT 50;
            """,
            (str(matched_blog["id"]),),
        ) if matched_blog.get("id") else []

        comments_html = ""
        if approved_comments:
            c_items = "".join(
                f'<li><article><p><strong>{e(c["author_name"])}</strong>'
                + (' <em>(SHAMIIT Official)</em>' if c.get("is_staff_reply") else '')
                + f'</p><p>{e(c["comment_body"])}</p></article></li>'
                for c in approved_comments
            )
            comments_html = f'<section id="comments"><h2>Reader Discussion ({len(approved_comments)})</h2><ul>{c_items}</ul></section>'

        rel_html = "".join(
            f'<li><a href="/blog/{e(b["slug"])}/">{e(b["title"])}</a> ({e(b.get("category") or "Insights")})</li>'
            for b in blogs if b["slug"] != matched_blog["slug"]
        )
        main_sections_html = (
            f'<article><header><p>Category: {e(matched_blog.get("category") or "Insights")} · '
            f'By {e(matched_blog.get("author_name") or "SHAMIIT Editorial")} · '
            f'{e(matched_blog.get("published_label") or "")} · {e(matched_blog.get("read_time") or "")}</p></header>'
            f'<section>{body_html}</section></article>'
            f'{comments_html}'
            f'<section><h2>More SHAMIIT Insights</h2><ul>{rel_html}</ul></section>'
        )
        pub_iso = matched_blog["published_at"].isoformat() if matched_blog.get("published_at") else "2026-12-20T00:00:00+05:30"
        mod_iso = matched_blog["updated_at"].isoformat() if matched_blog.get("updated_at") else pub_iso
        word_cnt = len(re.findall(r"\b\w+\b", clean_blog_md))
        kw_list = [str(t) for t in (matched_blog.get("tags") or []) if t]
        if matched_blog.get("focus_keyword"):
            kw_list.insert(0, str(matched_blog["focus_keyword"]))
        graph.append({
            "@type": "BlogPosting",
            "headline": h1[:110],
            "description": desc,
            "image": [og_image_url],
            "datePublished": pub_iso,
            "dateModified": mod_iso,
            "wordCount": word_cnt,
            "articleSection": matched_blog.get("category") or "Technology",
            "keywords": ", ".join(kw_list),
            "commentCount": len(approved_comments),
            "author": {
                "@type": "Person" if matched_blog.get("author_name") and "SHAMIIT" not in str(matched_blog.get("author_name")) else "Organization",
                "name": matched_blog.get("author_name") or legal_name,
                "url": f"{_base}/about/",
            },
            "publisher": {"@id": f"{_base}/#organization"},
            "mainEntityOfPage": {"@type": "WebPage", "@id": canon},
        })
        graph.append(_breadcrumb([("Home", f"{_base}/"), ("Blog", f"{_base}/blog/"), (h1, canon)]))

    elif matched_sku or matched_product:
        p_name = (matched_sku.get("title") if matched_sku else None) or (matched_product.get("name") if matched_product else org_name)
        p_cat = (matched_sku.get("category") if matched_sku else None) or (matched_product.get("category") if matched_product else "Software")
        p_desc = (matched_sku.get("full_desc") if matched_sku else None) or (matched_product.get("full_desc") if matched_product else "") or (matched_product.get("short_desc") if matched_product else "")
        p_feats = (matched_sku.get("features") if matched_sku else None) or (matched_product.get("features") if matched_product else []) or []
        p_ext = (matched_product.get("external_url") if matched_product else None) or ""
        if matched_sku:
            canon = (f"{_base}/product/{matched_sku['slug']}/" if _base else f"/product/{matched_sku['slug']}/")
        elif matched_product and (matched_product.get("href") or "").startswith("/"):
            canon = (f"{_base}{_norm_seo_path(matched_product['href'])}" if _base else _norm_seo_path(matched_product['href']))
        title = f"{p_name} ({p_cat}) — {org_name}"
        desc = (matched_sku.get("short_desc") if matched_sku else None) or (matched_product.get("short_desc") if matched_product else company_desc)
        h1 = p_name
        sub = desc
        feat_html = "".join(f"<li>{e(str(f))}</li>" for f in p_feats)
        ext_html = f'<p>Official Platform Portal: <a href="{e(p_ext)}" rel="noopener">{e(p_ext)}</a></p>' if p_ext else ""
        matching_skus = [
            s for s in shop_items
            if (matched_sku and s["sku"] == matched_sku["sku"])
            or (matched_product and s.get("product_key") == matched_product.get("product_key"))
        ]
        sku_html = "".join(
            f'<li><a href="/product/{e(s["slug"])}/"><strong>{e(s["title"])}</strong> ({e(s.get("edition") or "")})</a> — {e(currency_code)} {int(float(s["sale_price_inr"]))}: {e(s["short_desc"])}</li>'
            for s in matching_skus
        )
        main_sections_html = (
            f'<article><p><strong>Category:</strong> {e(p_cat)}</p>'
            f'<div>{_md_to_semantic_html(p_desc)}</div>'
            f'{ext_html}'
            f'{"<section><h2>Key Capabilities</h2><ul>" + feat_html + "</ul></section>" if feat_html else ""}'
            f'{"<section><h2>Available Editions &amp; Licensing</h2><ul>" + sku_html + "</ul></section>" if sku_html else ""}'
            f'</article>'
        )
        app_ld: Dict[str, Any] = {
            "@type": "SoftwareApplication",
            "name": p_name,
            "applicationCategory": p_cat,
            "operatingSystem": "Web, Android, Windows",
            "description": desc,
            "publisher": {"@id": f"{_base}/#organization"},
            "url": canon,
        }
        if p_ext:
            app_ld["sameAs"] = p_ext
        if matching_skus:
            first_sku = matching_skus[0]
            app_ld["offers"] = {
                "@type": "Offer",
                "price": str(int(float(first_sku["sale_price_inr"]))),
                "priceCurrency": currency_code,
                "availability": "https://schema.org/InStock",
                "url": (f"{_base}/product/{first_sku['slug']}/" if _base else f"/product/{first_sku['slug']}/"),
            }
        graph.append(app_ld)
        graph.append(_breadcrumb([("Home", f"{_base}/"), ("Products", f"{_base}/products/"), (p_name, canon)]))

    elif clean in ("/shop/", "/store/"):
        canon = f"{_base}/shop/"
        title = store_cfg.get("seo_title") or f"Software License Store — {org_name}"
        desc = store_cfg.get("seo_description") or "Purchase official software licenses for EduSHAMIIT ERP, Apna School, Apni Coaching, and Meri Gym directly from SHAMIIT."
        h1 = store_cfg.get("headline") or "SHAMIIT Software License Store"
        sub = store_cfg.get("subtitle") or desc
        shop_cards = "".join(
            f'<article><h2><a href="/product/{e(s["slug"])}/">{e(s["title"])}</a></h2>'
            f'<p>{e(s.get("category") or "")} · Edition: {e(s.get("edition") or "")} · {e(currency_code)} {int(float(s["sale_price_inr"]))}</p>'
            f'<p>{e(s["short_desc"])}</p></article>'
            for s in shop_items
        )
        main_sections_html = f'<section>{shop_cards}</section>'
        graph.append({"@type": "CollectionPage", "name": h1, "description": desc, "url": canon, "publisher": {"@id": f"{_base}/#organization"}})
        graph.append(_breadcrumb([("Home", f"{_base}/"), ("Software Store", canon)]))

    else:
        matched_page = next(
            (
                p
                for p in pages
                if _norm_seo_path(p.get("canonical_path") or "") == clean
                or _norm_seo_path(p.get("slug") or "") == clean
                or p.get("page_key") == bare
            ),
            None,
        )
        if not matched_page and clean in ("/software-development/", "/game-development/"):
            matched_page = pages_by_key.get("service") or pages_by_key.get("solutions")
        if not matched_page:
            status_code = 404
            robots_directive = "noindex, nofollow"
            canon = f"{_base}/"
            title = f"Page Not Found (404) — {org_name}"
            desc = f"The requested page could not be found on {org_name} ({legal_name})."
            h1 = "404 — Page Not Found"
            sub = "The URL you requested does not match any active SHAMIIT page, product, or article."
            main_sections_html = (
                '<section><h2>Explore SHAMIIT</h2><ul>'
                '<li><a href="/">Home</a></li>'
                '<li><a href="/solutions/">Solutions</a></li>'
                '<li><a href="/products/">Products</a></li>'
                '<li><a href="/shop/">Software Store</a></li>'
                '<li><a href="/blog/">Insights &amp; Blogs</a></li>'
                '<li><a href="/contact/">Contact Us</a></li>'
                '</ul></section>'
            )
        else:
            pk = matched_page.get("page_key") or "home"
            canon = (f"{_base}{_norm_seo_path(matched_page.get('canonical_path') or clean)}" if _base else _norm_seo_path(matched_page.get('canonical_path') or clean))
            title = matched_page.get("seo_title") or title
            desc = matched_page.get("seo_description") or desc
            h1 = f"{matched_page.get('hero_title', '')} {matched_page.get('hero_highlight', '')}".strip() or h1
            sub = matched_page.get("hero_subtitle") or desc

            prod_html = "".join(f'<li><a href="{e(p["href"])}"><strong>{e(p["name"])}</strong> ({e(p["category"])} · {e(p["status"])})</a>: {e(p["short_desc"])}</li>' for p in products)
            svc_html = "".join(f'<li><a href="{e(s["target_href"])}"><strong>{e(s["name"])}</strong> ({e(s["category_title"])})</a>: {e(s["short_desc"])}</li>' for s in services)
            ind_html = "".join(f'<li><strong>{e(i["title"])}</strong>: {e(i["short_desc"])} — {e(i.get("solutions_text") or "")}</li>' for i in industries)
            port_html = "".join(f'<li><strong>{e(pt["title"])}</strong> ({e(pt["category"])}): {e(pt["short_desc"])}</li>' for pt in portfolio)
            faq_html = "".join(f'<details><summary>{e(f["question"])}</summary><p>{e(f["answer"])}</p></details>' for f in faqs)
            blog_html = "".join(f'<li><a href="/blog/{e(b["slug"])}/"><strong>{e(b["title"])}</strong></a> ({e(b.get("category") or "")}): {e(b["excerpt"])}</li>' for b in blogs)
            shop_html = "".join(f'<li><a href="/product/{e(s["slug"])}/"><strong>{e(s["title"])}</strong></a> — {e(currency_code)} {int(float(s["sale_price_inr"]))}: {e(s["short_desc"])}</li>' for s in shop_items)
            test_html = "".join(f'<blockquote><p>{e(t["quote"])}</p><cite>{e(t["author_name"])} ({e(t["author_role"])})</cite></blockquote>' for t in testimonials)
            legal_html = "".join(f'<li><a href="/{e(l["doc_key"])}/">{e(l["title"])}</a> — {e(l.get("subtitle") or "")}</li>' for l in legal_docs)
            jobs_html = "".join(
                f'<li><strong>{e(j["job_title"])}</strong> · {e(j.get("department") or "")} · {e(j.get("location") or "")} ({e(j.get("employment_type") or "")} / {e(j.get("work_mode") or "")}): {e((j.get("description") or "")[:240])}</li>'
                for j in open_jobs
            )

            if pk in ("solutions", "service"):
                main_sections_html = f'<section><h2>Engineering Services Catalogue ({len(services)} Capabilities)</h2><ul>{svc_html}</ul></section><section><h2>Industries We Engineer For</h2><ul>{ind_html}</ul></section>'
                for sv in services[:12]:
                    graph.append({"@type": "Service", "name": sv["name"], "serviceType": sv["category_title"], "description": sv["short_desc"], "provider": {"@id": f"{_base}/#organization"}})
            elif pk == "products":
                main_sections_html = f'<section><h2>SHAMIIT Products Ecosystem</h2><ul>{prod_html}</ul></section><section><h2>Software License Store</h2><ul>{shop_html}</ul></section>'
            elif pk == "industries":
                main_sections_html = f'<section><h2>Industry Verticals</h2><ul>{ind_html}</ul></section><section><h2>Related Products</h2><ul>{prod_html}</ul></section>'
            elif pk == "portfolio":
                main_sections_html = f'<section><h2>Verified Engineering Portfolio</h2><ul>{port_html}</ul></section>'
            elif pk in ("about", "testimonial"):
                main_sections_html = f'<section><h2>About {e(legal_name)}</h2><p>{e(company_desc)} Registered MCA LLPIN: {e(llpin)} · {e(company_addr)}.</p></section><section><h2>Client &amp; Partner Testimonials</h2>{test_html}</section><section><h2>Governance Policies</h2><ul>{legal_html}</ul></section>'
                graph.append({"@type": "AboutPage", "name": h1, "description": desc, "url": canon, "mainEntity": {"@id": f"{_base}/#organization"}})
            elif pk == "careers":
                main_sections_html = f'<section><h2>Open Engineering &amp; Product Roles</h2>{"<ul>" + jobs_html + "</ul>" if jobs_html else "<p>No active public openings right now. Submit general engineering profiles via /careers/.</p>"}</section>'
                for j in open_jobs:
                    graph.append({
                        "@type": "JobPosting",
                        "title": j["job_title"],
                        "description": j.get("description") or j["job_title"],
                        "employmentType": j.get("employment_type") or "FULL_TIME",
                        "datePosted": j["job_posting_date"].isoformat() if j.get("job_posting_date") else "2026-12-20",
                        "hiringOrganization": {"@id": f"{_base}/#organization"},
                        "jobLocation": {"@type": "Place", "address": {"@type": "PostalAddress", "addressLocality": j.get("location") or "Greater Noida", "addressCountry": "IN"}},
                    })
            elif pk in ("contact", "book-a-meeting", "start-a-project"):
                main_sections_html = (
                    f'<section><h2>Direct Company Contact</h2><ul>'
                    f'<li>Legal Entity: {e(legal_name)} (LLPIN: {e(llpin)})</li>'
                    f'<li>Email: <a href="mailto:{e(company_email)}">{e(company_email)}</a></li>'
                    f'<li>Phone: {e(company_phone)}</li>'
                    f'<li>Location: {e(company_addr)}</li>'
                    f'</ul></section>'
                    f'<section><h2>Services &amp; Products We Discuss</h2><ul>{svc_html}</ul></section>'
                )
                graph.append({"@type": "ContactPage", "name": h1, "description": desc, "url": canon, "mainEntity": {"@id": f"{_base}/#organization"}})
            elif pk == "blog":
                main_sections_html = f'<section><h2>Research &amp; Engineering Articles</h2><ul>{blog_html}</ul></section>'
                graph.append({"@type": "Blog", "name": h1, "description": desc, "url": canon, "publisher": {"@id": f"{_base}/#organization"}})
            elif pk == "announcements":
                pub_anns = await exec_sql(
                    """
                    SELECT COALESCE(NULLIF(slug, ''), id::text) AS slug, title, summary, category
                    FROM public.platform_announcements
                    WHERE is_public = TRUE AND LOWER(status) = 'published'
                      AND (expires_at IS NULL OR expires_at > NOW())
                    ORDER BY is_pinned DESC, COALESCE(published_at, created_at) DESC
                    LIMIT 30;
                    """
                ) or []
                ann_html = "".join(
                    f'<li><a href="/announcements/{e(a["slug"])}/"><strong>{e(a["title"])}</strong></a> ({e(a.get("category") or "")}): {e(a.get("summary") or "")}</li>'
                    for a in pub_anns
                )
                main_sections_html = f'<section><h2>Latest Public Announcements</h2><ul>{ann_html}</ul></section>'
                graph.append({"@type": "CollectionPage", "name": h1, "description": desc, "url": canon, "publisher": {"@id": f"{_base}/#organization"}})
            elif pk == "faq":
                main_sections_html = f'<section><h2>Frequently Asked Questions</h2>{faq_html}</section>'
                graph.append({
                    "@type": "FAQPage",
                    "mainEntity": [
                        {"@type": "Question", "name": f["question"], "acceptedAnswer": {"@type": "Answer", "text": f["answer"]}}
                        for f in faqs
                    ],
                })
            else:
                main_sections_html = (
                    f'<section><h2>Products Ecosystem</h2><ul>{prod_html}</ul></section>'
                    f'<section><h2>Software License Store</h2><ul>{shop_html}</ul></section>'
                    f'<section><h2>Engineering Services</h2><ul>{svc_html}</ul></section>'
                    f'<section><h2>Industries We Serve</h2><ul>{ind_html}</ul></section>'
                    f'<section><h2>Verified Portfolio</h2><ul>{port_html}</ul></section>'
                    f'<section><h2>Research &amp; Insights</h2><ul>{blog_html}</ul></section>'
                    f'<section><h2>Frequently Asked Questions</h2>{faq_html}</section>'
                    f'<section><h2>Governance &amp; Legal Policies</h2><ul>{legal_html}</ul></section>'
                )

            if clean != "/":
                graph.append(_breadcrumb([("Home", f"{_base}/"), (matched_page.get("nav_label") or h1, canon)]))

    ld_json = json.dumps({"@context": "https://schema.org", "@graph": graph}, ensure_ascii=False)
    verif_tags = ""
    if seo_company.get("google_site_verification"):
        verif_tags += f'<meta name="google-site-verification" content="{e(str(seo_company["google_site_verification"]))}"/>\n'
    if seo_company.get("bing_site_verification"):
        verif_tags += f'<meta name="msvalidate.01" content="{e(str(seo_company["bing_site_verification"]))}"/>\n'

    html_doc = f"""<!DOCTYPE html><html lang="en"><head>
<meta charset="UTF-8"/><meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>{e(title)}</title><meta name="description" content="{e(desc)}"/>
<meta name="robots" content="{robots_directive}"/>
{verif_tags}<link rel="canonical" href="{e(canon)}"/>
<link rel="alternate" type="application/rss+xml" title="SHAMIIT Engineering &amp; Insights RSS" href="{e((_base + '/rss.xml') if _base else '/rss.xml')}"/>
<link rel="sitemap" type="application/xml" title="SHAMIIT Sitemap" href="{e((_base + '/sitemap.xml') if _base else '/sitemap.xml')}"/>
<meta property="og:type" content="{og_type}"/><meta property="og:site_name" content="{e(org_name)}"/>
<meta property="og:title" content="{e(title)}"/><meta property="og:description" content="{e(desc)}"/><meta property="og:url" content="{e(canon)}"/><meta property="og:image" content="{e(og_image_url)}"/>
<meta name="twitter:card" content="summary_large_image"/><meta name="twitter:title" content="{e(title)}"/><meta name="twitter:description" content="{e(desc)}"/><meta name="twitter:image" content="{e(og_image_url)}"/>
<script type="application/ld+json">{ld_json}</script></head>
<body>
<header><nav aria-label="Primary">
  <a href="/">{e(org_name)}</a> | <a href="/solutions/">Solutions</a> | <a href="/products/">Products</a> |
  <a href="/shop/">Store</a> | <a href="/industries/">Industries</a> | <a href="/portfolio/">Portfolio</a> |
  <a href="/about/">About</a> | <a href="/careers/">Careers</a> | <a href="/contact/">Contact</a> |
  <a href="/book-a-meeting/">Book a Meeting</a> | <a href="/start-a-project/">Start a Project</a> |
  <a href="/service/">All Services</a> | <a href="/blog/">Insights &amp; Blogs</a> | <a href="/faq/">FAQ</a>
</nav></header>
<main>
  <h1>{e(h1)}</h1><p>{e(sub)}</p>
  {main_sections_html}
</main>
<footer><p>{e(legal_name)} ({e(org_name)}) · MCA Registered LLP · LLPIN: {e(llpin)} · {e(company_addr)} · {e(company_email)} · {e(company_phone)}</p></footer>
</body></html>"""
    etag = f'W/"{hashlib.sha1(html_doc.encode("utf-8")).hexdigest()[:16]}"' if status_code == 200 else None
    if status_code == 200:
        write_snapshot(_cache_host, "ssr", html_doc, route_path=clean)
        if os.environ.get("TESTING") != "1":
            try:
                rc = get_redis()
                if rc is not None:
                    await rc.setex(ssr_cache_key, PUBLIC_CACHE_TTL_SECONDS, html_doc)
            except Exception:
                pass
    hdrs = {
        "X-SEO-Cache": "MISS",
        "X-Robots-Tag": "noindex, nofollow" if status_code == 404 else "index, follow",
        "Cache-Control": PUBLIC_CACHE_CONTROL if status_code == 200 else "no-cache",
    }
    if etag:
        hdrs["ETag"] = etag
        inm = (request.headers.get("if-none-match") or "").strip()
        if inm and inm == etag:
            return Response(status_code=304, headers=hdrs)
    return HTMLResponse(
        html_doc,
        status_code=status_code,
        headers=hdrs,
    )
