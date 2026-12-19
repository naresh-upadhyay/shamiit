"""
SHAMIIT Dynamic Website CMS, Project Enquiries & Meeting Booking Router
=======================================================================
Powers all 10 multi-page public SHAMIIT screens dynamically from Supabase PostgreSQL:
  - Public Read APIs: `/api/public/website/*`
  - Public Form/Booking APIs: Start a Project, Attachments, Real Availability, Book/Cancel Meeting
  - Admin CMS APIs: `/api/platform/website/*` (RBAC-protected via require_platform_permission)
"""

from __future__ import annotations

import json
import os
import re
import secrets
from datetime import date, datetime, time, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Any, Dict, List, Optional
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, File, HTTPException, Query, Request, UploadFile
from fastapi.responses import HTMLResponse, PlainTextResponse, Response
from pydantic import BaseModel, Field, field_validator

from app.core.platform_security import record_platform_audit, require_platform_permission
from app.services.db_pool import exec_one, exec_sql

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
    href: str = Field(..., min_length=1, max_length=255)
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


class StatusUpdateRequest(BaseModel):
    status: str = Field(..., min_length=2, max_length=40)
    admin_notes: Optional[str] = None
    meeting_link: Optional[str] = None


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


class BlogUpsertRequest(BaseModel):
    post_key: str = Field(..., min_length=2, max_length=100)
    slug: str = Field(..., min_length=2, max_length=160)
    title: str = Field(..., min_length=4, max_length=260)
    category: str = Field("Engineering & AI", max_length=80)
    author_name: str = Field("SHAMIIT Engineering", max_length=120)
    published_label: str = Field("2026", max_length=60)
    read_time: str = Field("6 min read", max_length=40)
    excerpt: str = Field(..., min_length=10, max_length=600)
    content_md: str = Field(..., min_length=20)
    tags: List[str] = Field(default_factory=list)
    cover_image_url: Optional[str] = None
    seo_title: Optional[str] = None
    seo_description: Optional[str] = None
    is_featured: bool = False
    is_published: bool = True
    sort_order: int = 0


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
@router.get("/api/public/website/bootstrap", tags=["Public Website CMS"])
async def get_public_website_bootstrap():
    """Returns full dynamic website snapshot powering all 10 screens + SSG sync."""
    settings_rows = await exec_sql("SELECT setting_key, value_json FROM public.website_settings;")
    settings_map = {r["setting_key"]: r["value_json"] for r in (settings_rows or [])}
    pages = await exec_sql(
        "SELECT page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle, "
        "primary_cta_label, primary_cta_href, secondary_cta_label, secondary_cta_href, hero_image_url, "
        "trust_strip, sections_json, seo_title, seo_description, og_image_url, canonical_path, sort_order "
        "FROM public.website_pages WHERE is_published = TRUE ORDER BY sort_order ASC;"
    )
    products = await exec_sql(
        "SELECT product_key, name, category, status, tier, href, short_desc, full_desc, features, "
        "related_links, icon_name, icon_color, theme_class, badge_class, image_url, is_featured, sort_order "
        "FROM public.website_products WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    services = await exec_sql(
        "SELECT service_key, category_slug, category_title, category_eyebrow, name, short_desc, "
        "target_href, icon_name, icon_color, is_featured, sort_order "
        "FROM public.website_services WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    industries = await exec_sql(
        "SELECT industry_key, title, short_desc, challenges, solutions_text, icon_name, theme_class, "
        "image_url, related_links, sort_order "
        "FROM public.website_industries WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    portfolio = await exec_sql(
        "SELECT project_key, title, category, tags, status, short_desc, outcome_text, tech_stack, "
        "case_study_url, image_url, is_featured, sort_order "
        "FROM public.website_portfolio WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    faqs = await exec_sql(
        "SELECT faq_key, category, question, answer, sort_order "
        "FROM public.website_faqs WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    redirects = await exec_sql(
        "SELECT source_path, target_path, http_status FROM public.website_redirects WHERE is_active = TRUE;"
    )
    blogs = await exec_sql(
        "SELECT post_key, slug, legacy_path, title, category, author_name, published_label, "
        "read_time, excerpt, content_md, tags, cover_image_url, seo_title, seo_description, "
        "is_featured, sort_order "
        "FROM public.website_blog_posts WHERE is_published = TRUE ORDER BY sort_order ASC;"
    )
    legal_docs = await exec_sql(
        "SELECT doc_key, slug, badge, title, subtitle, effective_date, content_md, seo_title, seo_description, sort_order "
        "FROM public.website_legal_docs WHERE is_published = TRUE ORDER BY sort_order ASC;"
    )
    testimonials = await exec_sql(
        "SELECT testimonial_key, author_name, author_role, quote, category, sort_order "
        "FROM public.website_testimonials WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    shop_items = await exec_sql(
        "SELECT sku, slug, product_key, title, edition, category, regular_price_inr, sale_price_inr, "
        "badge_text, short_desc, full_desc, features, license_terms, activation_steps, image_url, sort_order "
        "FROM public.website_shop_items WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    return {
        "success": True,
        "data": {
            "settings": settings_map,
            "pages": _serialize_rows(pages),
            "products": _serialize_rows(products),
            "services": _serialize_rows(services),
            "industries": _serialize_rows(industries),
            "portfolio": _serialize_rows(portfolio),
            "faqs": _serialize_rows(faqs),
            "redirects": _serialize_rows(redirects),
            "blogs": _serialize_rows(blogs),
            "legal_docs": _serialize_rows(legal_docs),
            "testimonials": _serialize_rows(testimonials),
            "shop_items": _serialize_rows(shop_items),
        },
    }


@router.get("/api/public/website/page/{page_key}", tags=["Public Website CMS"])
async def get_public_website_page(page_key: str):
    row = await exec_one(
        "SELECT page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle, "
        "primary_cta_label, primary_cta_href, secondary_cta_label, secondary_cta_href, hero_image_url, "
        "trust_strip, sections_json, seo_title, seo_description, og_image_url, canonical_path "
        "FROM public.website_pages WHERE page_key = %s AND is_published = TRUE LIMIT 1;",
        (page_key,),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Website page not found")
    return {"success": True, "data": _serialize_row(row)}


@router.get("/api/public/website/products", tags=["Public Website CMS"])
async def get_public_products():
    rows = await exec_sql("SELECT * FROM public.website_products WHERE is_active = TRUE ORDER BY sort_order ASC;")
    return {"success": True, "data": _serialize_rows(rows)}


@router.get("/api/public/website/services", tags=["Public Website CMS"])
async def get_public_services():
    rows = await exec_sql("SELECT * FROM public.website_services WHERE is_active = TRUE ORDER BY sort_order ASC;")
    return {"success": True, "data": _serialize_rows(rows)}


@router.get("/api/public/website/industries", tags=["Public Website CMS"])
async def get_public_industries():
    rows = await exec_sql("SELECT * FROM public.website_industries WHERE is_active = TRUE ORDER BY sort_order ASC;")
    return {"success": True, "data": _serialize_rows(rows)}


@router.get("/api/public/website/portfolio", tags=["Public Website CMS"])
async def get_public_portfolio(category: Optional[str] = Query(None)):
    if category and category.lower() not in ("all", "all projects"):
        rows = await exec_sql(
            "SELECT * FROM public.website_portfolio WHERE is_active = TRUE AND LOWER(category) = LOWER(%s) ORDER BY sort_order ASC;",
            (category.strip(),),
        )
    else:
        rows = await exec_sql("SELECT * FROM public.website_portfolio WHERE is_active = TRUE ORDER BY sort_order ASC;")
    return {"success": True, "data": _serialize_rows(rows)}


@router.get("/api/public/website/faqs", tags=["Public Website CMS"])
async def get_public_faqs():
    rows = await exec_sql("SELECT * FROM public.website_faqs WHERE is_active = TRUE ORDER BY sort_order ASC;")
    return {"success": True, "data": _serialize_rows(rows)}


@router.get("/api/public/website/blogs", tags=["Public Website CMS"])
async def get_public_blogs(category: Optional[str] = Query(None)):
    if category and category.lower() != "all":
        rows = await exec_sql(
            "SELECT * FROM public.website_blog_posts WHERE is_published = TRUE AND LOWER(category) = LOWER(%s) ORDER BY sort_order ASC;",
            (category.strip(),),
        )
    else:
        rows = await exec_sql(
            "SELECT * FROM public.website_blog_posts WHERE is_published = TRUE ORDER BY sort_order ASC;"
        )
    return {"success": True, "data": _serialize_rows(rows)}


@router.get("/api/public/website/blogs/{slug}", tags=["Public Website CMS"])
async def get_public_blog_detail(slug: str):
    clean = slug.strip().strip("/")
    row = await exec_one(
        "SELECT * FROM public.website_blog_posts WHERE is_published = TRUE AND (slug = %s OR post_key = %s) LIMIT 1;",
        (clean, clean),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Blog post not found.")
    return {"success": True, "data": _serialize_row(row)}


@router.get("/api/public/website/legal/{doc_key}", tags=["Public Website CMS"])
async def get_public_legal_doc(doc_key: str):
    clean = doc_key.strip().strip("/")
    row = await exec_one(
        "SELECT * FROM public.website_legal_docs WHERE is_published = TRUE AND (doc_key = %s OR slug = %s) LIMIT 1;",
        (clean, clean),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Legal document not found.")
    return {"success": True, "data": _serialize_row(row)}


@router.get("/api/public/website/testimonials", tags=["Public Website CMS"])
async def get_public_testimonials():
    rows = await exec_sql(
        "SELECT * FROM public.website_testimonials WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    return {"success": True, "data": _serialize_rows(rows)}


@router.get("/api/public/website/shop", tags=["Public Website CMS"])
async def get_public_shop_items():
    rows = await exec_sql(
        "SELECT * FROM public.website_shop_items WHERE is_active = TRUE ORDER BY sort_order ASC;"
    )
    return {"success": True, "data": _serialize_rows(rows)}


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
    return {
        "success": True,
        "data": {
            **_serialize_row(row),
            "items": verified_items,
            "message": f"Order {order_ref} recorded! Our licensing desk (+91 95484 50539 / info@shamiit.com) will verify & dispatch your unique product activation key PDF shortly.",
        },
    }


# ============================================================================
# 2. PUBLIC "START A PROJECT" ENQUIRY + SECURE ATTACHMENT UPLOAD
# ============================================================================
@router.post("/api/public/website/project-enquiry/upload", tags=["Public Website CMS"])
async def upload_project_attachment(file: UploadFile = File(...)):
    orig_name = Path(file.filename or "attachment").name
    ext = Path(orig_name).suffix.lower()
    if ext not in ALLOWED_EXTS:
        raise HTTPException(status_code=400, detail=f"File type {ext or 'unknown'} is not allowed.")
    data = await file.read()
    if len(data) > MAX_UPLOAD_BYTES:
        raise HTTPException(status_code=413, detail="Attachment exceeds 10 MB limit.")
    safe_id = f"{secrets.token_hex(10)}{ext}"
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
    return {"success": True, "data": _serialize_row(row)}


# ============================================================================
# 3. REAL DYNAMIC "BOOK A MEETING" AVAILABILITY & BOOKING ENGINE
# ============================================================================
def _parse_slot_time(slot_str: str) -> Optional[time]:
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
    return {"success": True, "data": _serialize_row(row)}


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
async def admin_website_overview(_: dict = Depends(require_platform_permission("platform.configuration.read"))):
    pages = await exec_sql("SELECT * FROM public.website_pages ORDER BY sort_order ASC;")
    settings_rows = await exec_sql("SELECT * FROM public.website_settings ORDER BY setting_key ASC;")
    products = await exec_sql("SELECT * FROM public.website_products ORDER BY sort_order ASC;")
    services = await exec_sql("SELECT * FROM public.website_services ORDER BY sort_order ASC;")
    industries = await exec_sql("SELECT * FROM public.website_industries ORDER BY sort_order ASC;")
    portfolio = await exec_sql("SELECT * FROM public.website_portfolio ORDER BY sort_order ASC;")
    faqs = await exec_sql("SELECT * FROM public.website_faqs ORDER BY sort_order ASC;")
    redirects = await exec_sql("SELECT * FROM public.website_redirects ORDER BY created_at DESC;")
    enquiries = await exec_sql("SELECT * FROM public.website_project_enquiries ORDER BY created_at DESC LIMIT 100;")
    bookings = await exec_sql("SELECT * FROM public.website_meeting_bookings ORDER BY booking_date DESC, created_at DESC LIMIT 100;")
    jobs_summary = await exec_one(
        "SELECT COUNT(*) FILTER (WHERE is_deleted = false AND is_public = true AND publishing_status = 'Active') AS active_public_jobs, "
        "COUNT(*) FILTER (WHERE is_deleted = false) AS total_jobs FROM public.recruitment_jobs;"
    )
    blogs = await exec_sql("SELECT post_key, slug, title, category, author_name, published_label, read_time, excerpt, is_featured, is_published, sort_order FROM public.website_blog_posts ORDER BY sort_order ASC;")
    legal_docs = await exec_sql("SELECT doc_key, slug, badge, title, subtitle, effective_date, is_published, sort_order FROM public.website_legal_docs ORDER BY sort_order ASC;")
    testimonials = await exec_sql("SELECT * FROM public.website_testimonials ORDER BY sort_order ASC;")
    shop_items = await exec_sql("SELECT * FROM public.website_shop_items ORDER BY sort_order ASC;")
    shop_orders = await exec_sql("SELECT * FROM public.website_cart_orders ORDER BY created_at DESC LIMIT 100;")
    return {
        "success": True,
        "data": {
            "pages": _serialize_rows(pages),
            "settings": _serialize_rows(settings_rows),
            "products": _serialize_rows(products),
            "services": _serialize_rows(services),
            "industries": _serialize_rows(industries),
            "portfolio": _serialize_rows(portfolio),
            "faqs": _serialize_rows(faqs),
            "redirects": _serialize_rows(redirects),
            "project_enquiries": _serialize_rows(enquiries),
            "meeting_bookings": _serialize_rows(bookings),
            "blogs": _serialize_rows(blogs),
            "legal_docs": _serialize_rows(legal_docs),
            "testimonials": _serialize_rows(testimonials),
            "shop_items": _serialize_rows(shop_items),
            "shop_orders": _serialize_rows(shop_orders),
            "careers_summary": jobs_summary or {"active_public_jobs": 0, "total_jobs": 0},
        },
    }


@router.put("/api/platform/website/pages/{page_key}", tags=["Website CMS Admin"])
async def admin_update_page(
    page_key: str,
    body: PageUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    await record_platform_audit(actor, "WEBSITE_PAGE_UPDATED", "website_pages", page_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.put("/api/platform/website/settings/{setting_key}", tags=["Website CMS Admin"])
async def admin_update_setting(
    setting_key: str,
    body: SettingUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    await record_platform_audit(actor, "WEBSITE_SETTING_UPDATED", "website_settings", setting_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/products", tags=["Website CMS Admin"])
async def admin_upsert_product(
    body: ProductUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_products (
            product_key, name, category, status, tier, href, short_desc, full_desc,
            icon_name, icon_color, theme_class, badge_class, image_url, is_featured, is_active, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,NOW())
        ON CONFLICT (product_key) DO UPDATE SET
            name=EXCLUDED.name, category=EXCLUDED.category, status=EXCLUDED.status, tier=EXCLUDED.tier,
            href=EXCLUDED.href, short_desc=EXCLUDED.short_desc, full_desc=EXCLUDED.full_desc,
            icon_name=EXCLUDED.icon_name, icon_color=EXCLUDED.icon_color, theme_class=EXCLUDED.theme_class,
            badge_class=EXCLUDED.badge_class, image_url=EXCLUDED.image_url, is_featured=EXCLUDED.is_featured,
            is_active=EXCLUDED.is_active, sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (
            body.product_key.strip(), body.name.strip(), body.category.strip(), body.status, body.tier,
            body.href.strip(), body.short_desc.strip(), body.full_desc, body.icon_name, body.icon_color,
            body.theme_class, body.badge_class, body.image_url, body.is_featured, body.is_active, body.sort_order,
        ),
    )
    await record_platform_audit(actor, "WEBSITE_PRODUCT_SAVED", "website_products", body.product_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.put("/api/platform/website/enquiries/{enquiry_id}", tags=["Website CMS Admin"])
async def admin_update_enquiry(
    enquiry_id: str,
    body: StatusUpdateRequest,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    row = await exec_one(
        """
        UPDATE public.website_project_enquiries
        SET status = %s, admin_notes = COALESCE(%s, admin_notes), updated_at = NOW()
        WHERE id = %s::uuid
        RETURNING *;
        """,
        (body.status, body.admin_notes, enquiry_id),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Project enquiry not found.")
    return {"success": True, "data": _serialize_row(row)}


@router.put("/api/platform/website/bookings/{booking_id}", tags=["Website CMS Admin"])
async def admin_update_booking(
    booking_id: str,
    body: StatusUpdateRequest,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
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
        (body.status, body.admin_notes, body.meeting_link, booking_id),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Booking not found.")
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/redirects", tags=["Website CMS Admin"])
async def admin_upsert_redirect(
    body: RedirectUpsertRequest,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/products/{product_key}", tags=["Website CMS Admin"])
async def admin_delete_product(
    product_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    await exec_sql("DELETE FROM public.website_products WHERE product_key = %s;", (product_key,), fetch=False)
    await record_platform_audit(actor, "WEBSITE_PRODUCT_DELETED", "website_products", product_key, request=request)
    return {"success": True, "deleted": product_key}


@router.post("/api/platform/website/services", tags=["Website CMS Admin"])
async def admin_upsert_service(
    body: ServiceUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    await record_platform_audit(actor, "WEBSITE_SERVICE_SAVED", "website_services", body.service_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/services/{service_key}", tags=["Website CMS Admin"])
async def admin_delete_service(
    service_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    await exec_sql("DELETE FROM public.website_services WHERE service_key = %s;", (service_key,), fetch=False)
    await record_platform_audit(actor, "WEBSITE_SERVICE_DELETED", "website_services", service_key, request=request)
    return {"success": True, "deleted": service_key}


@router.post("/api/platform/website/industries", tags=["Website CMS Admin"])
async def admin_upsert_industry(
    body: IndustryUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    await record_platform_audit(actor, "WEBSITE_INDUSTRY_SAVED", "website_industries", body.industry_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/portfolio", tags=["Website CMS Admin"])
async def admin_upsert_portfolio(
    body: PortfolioUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    await record_platform_audit(actor, "WEBSITE_PORTFOLIO_SAVED", "website_portfolio", body.project_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/faqs", tags=["Website CMS Admin"])
async def admin_upsert_faq(
    body: FaqUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    await record_platform_audit(actor, "WEBSITE_FAQ_SAVED", "website_faqs", body.faq_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/redirects/{redirect_id}", tags=["Website CMS Admin"])
async def admin_delete_redirect(
    redirect_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    await exec_sql("DELETE FROM public.website_redirects WHERE id = %s::uuid;", (redirect_id,), fetch=False)
    await record_platform_audit(actor, "WEBSITE_REDIRECT_DELETED", "website_redirects", redirect_id, request=request)
    return {"success": True, "deleted": redirect_id}


@router.post("/api/platform/website/blogs", tags=["Website CMS Admin"])
async def admin_upsert_blog(
    body: BlogUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    row = await exec_one(
        """
        INSERT INTO public.website_blog_posts (
            post_key, slug, title, category, author_name, published_label, read_time,
            excerpt, content_md, tags, cover_image_url, seo_title, seo_description,
            is_featured, is_published, sort_order, updated_at
        )
        VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s::jsonb,%s,%s,%s,%s,%s,%s,NOW())
        ON CONFLICT (post_key) DO UPDATE SET
            slug=EXCLUDED.slug, title=EXCLUDED.title, category=EXCLUDED.category,
            author_name=EXCLUDED.author_name, published_label=EXCLUDED.published_label,
            read_time=EXCLUDED.read_time, excerpt=EXCLUDED.excerpt, content_md=EXCLUDED.content_md,
            tags=EXCLUDED.tags, cover_image_url=EXCLUDED.cover_image_url, seo_title=EXCLUDED.seo_title,
            seo_description=EXCLUDED.seo_description, is_featured=EXCLUDED.is_featured,
            is_published=EXCLUDED.is_published, sort_order=EXCLUDED.sort_order, updated_at=NOW()
        RETURNING *;
        """,
        (
            body.post_key.strip(), body.slug.strip().strip("/"), body.title.strip(),
            body.category.strip(), body.author_name.strip(), body.published_label.strip(),
            body.read_time.strip(), body.excerpt.strip(), body.content_md.strip(),
            json.dumps(body.tags or []), body.cover_image_url,
            body.seo_title or f"{body.title.strip()} | SHAMIIT Insights",
            body.seo_description or body.excerpt.strip(),
            body.is_featured, body.is_published, body.sort_order,
        ),
    )
    await record_platform_audit(actor, "WEBSITE_BLOG_SAVED", "website_blog_posts", body.post_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.delete("/api/platform/website/blogs/{post_key}", tags=["Website CMS Admin"])
async def admin_delete_blog(
    post_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    await exec_sql("DELETE FROM public.website_blog_posts WHERE post_key = %s;", (post_key,), fetch=False)
    await record_platform_audit(actor, "WEBSITE_BLOG_DELETED", "website_blog_posts", post_key, request=request)
    return {"success": True, "deleted": post_key}


@router.put("/api/platform/website/legal/{doc_key}", tags=["Website CMS Admin"])
async def admin_update_legal_doc(
    doc_key: str,
    body: LegalDocUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    await record_platform_audit(actor, "WEBSITE_LEGAL_UPDATED", "website_legal_docs", doc_key, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.post("/api/platform/website/shop", tags=["Website CMS Admin"])
async def admin_upsert_shop_item(
    body: ShopItemUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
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
    await record_platform_audit(actor, "WEBSITE_SHOP_SAVED", "website_shop_items", body.sku, request=request)
    return {"success": True, "data": _serialize_row(row)}


@router.put("/api/platform/website/shop-orders/{order_id}", tags=["Website CMS Admin"])
async def admin_update_shop_order(
    order_id: str,
    body: StatusUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.configuration.manage")),
):
    row = await exec_one(
        """
        UPDATE public.website_cart_orders
        SET status = %s, admin_notes = COALESCE(%s, admin_notes), updated_at = NOW()
        WHERE id = %s::uuid
        RETURNING *;
        """,
        (body.status, body.admin_notes, order_id),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Shop order not found.")
    await record_platform_audit(actor, "WEBSITE_ORDER_UPDATED", "website_cart_orders", order_id, request=request)
    return {"success": True, "data": _serialize_row(row)}


# ============================================================================
# 5. SEARCH ENGINE CRAWLER & SEO INFRASTRUCTURE (robots.txt, sitemap.xml, SSR)
# ============================================================================
@router.get("/api/public/website/robots.txt", response_class=PlainTextResponse, tags=["SEO"])
async def public_robots_txt():
    return (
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
        "Sitemap: https://shamiit.com/sitemap.xml\n"
    )


@router.get("/api/public/website/sitemap.xml", tags=["SEO"])
async def public_sitemap_xml():
    pages = await exec_sql(
        "SELECT canonical_path, updated_at FROM public.website_pages WHERE is_published = TRUE ORDER BY sort_order ASC;"
    )
    products = await exec_sql(
        "SELECT href, updated_at FROM public.website_products WHERE is_active = TRUE AND LEFT(href, 1) = '/' ORDER BY sort_order ASC;"
    )
    urls: List[tuple[str, str, str]] = []
    seen = set()
    for p in (pages or []):
        cp = p["canonical_path"]
        if cp not in seen:
            seen.add(cp)
            lm = p["updated_at"].date().isoformat() if p.get("updated_at") else "2026-12-19"
            urls.append((f"https://shamiit.com{cp}", lm, "1.0" if cp == "/" else "0.9"))
    for pr in (products or []):
        href = pr["href"].split("#")[0]
        if href.startswith("/") and href not in seen:
            seen.add(href)
            lm = pr["updated_at"].date().isoformat() if pr.get("updated_at") else "2026-12-19"
            urls.append((f"https://shamiit.com{href}", lm, "0.8"))
    for extra in ("/service/", "/software-development/", "/game-development/", "/desktop-games/", "/parth-ai/", "/blog/", "/shop/", "/testimonial/", "/faq/", "/privacy-policy/", "/app-privacy-policy/", "/terms-of-service/", "/refund-policy/", "/disclaimer/"):
        if extra not in seen:
            seen.add(extra)
            urls.append((f"https://shamiit.com{extra}", "2026-12-19", "0.8"))
    blogs = await exec_sql("SELECT slug, updated_at FROM public.website_blog_posts WHERE is_published = TRUE ORDER BY sort_order ASC;")
    for b in (blogs or []):
        bp = f"/blog/{b['slug']}/"
        if bp not in seen:
            seen.add(bp)
            lm = b["updated_at"].date().isoformat() if b.get("updated_at") else "2026-12-19"
            urls.append((f"https://shamiit.com{bp}", lm, "0.7"))
    shop = await exec_sql("SELECT slug, updated_at FROM public.website_shop_items WHERE is_active = TRUE ORDER BY sort_order ASC;")
    for s in (shop or []):
        sp = f"/product/{s['slug']}/"
        if sp not in seen:
            seen.add(sp)
            lm = s["updated_at"].date().isoformat() if s.get("updated_at") else "2026-12-19"
            urls.append((f"https://shamiit.com{sp}", lm, "0.8"))

    body = "\n".join(
        f"  <url>\n    <loc>{u}</loc>\n    <lastmod>{lm}</lastmod>\n    <changefreq>weekly</changefreq>\n    <priority>{pr}</priority>\n  </url>"
        for u, lm, pr in urls
    )
    xml = f'<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n{body}\n</urlset>\n'
    return Response(content=xml, media_type="application/xml")


@router.get("/api/public/website/seo-render", response_class=HTMLResponse, tags=["SEO"])
async def seo_crawler_render(path: str = Query("/")):
    """Server-side semantic HTML5 snapshot served to search engine crawlers from live PostgreSQL."""
    import html as htmllib

    clean = "/" + path.strip().strip("/") + ("/" if path.strip() != "/" else "")
    if clean == "//":
        clean = "/"
    page = await exec_one(
        "SELECT * FROM public.website_pages WHERE is_published = TRUE AND (slug = %s OR canonical_path = %s) LIMIT 1;",
        (clean, clean),
    )
    if not page:
        page = await exec_one("SELECT * FROM public.website_pages WHERE page_key = 'home' LIMIT 1;") or {}

    products = await exec_sql("SELECT name, category, status, href, short_desc FROM public.website_products WHERE is_active = TRUE ORDER BY sort_order;") or []
    services = await exec_sql("SELECT name, category_title, short_desc, target_href FROM public.website_services WHERE is_active = TRUE ORDER BY sort_order;") or []
    industries = await exec_sql("SELECT title, short_desc FROM public.website_industries WHERE is_active = TRUE ORDER BY sort_order;") or []
    faqs = await exec_sql("SELECT question, answer FROM public.website_faqs WHERE is_active = TRUE ORDER BY sort_order;") or []
    blogs = await exec_sql("SELECT slug, title, excerpt FROM public.website_blog_posts WHERE is_published = TRUE ORDER BY sort_order LIMIT 20;") or []
    legal_docs = await exec_sql("SELECT doc_key, title, subtitle FROM public.website_legal_docs WHERE is_published = TRUE ORDER BY sort_order;") or []
    testimonials = await exec_sql("SELECT author_name, author_role, quote FROM public.website_testimonials WHERE is_active = TRUE ORDER BY sort_order;") or []
    shop_items = await exec_sql("SELECT slug, title, sale_price_inr, short_desc FROM public.website_shop_items WHERE is_active = TRUE ORDER BY sort_order;") or []

    e = htmllib.escape
    title = e(page.get("seo_title") or "SHAMIIT | Software Engineering, AI & Digital Products")
    desc = e(page.get("seo_description") or "Shami Innovation and Technologies LLP (SHAMIIT, LLPIN: ABZ-3395).")
    canon = f"https://shamiit.com{page.get('canonical_path') or clean}"
    h1 = e(f"{page.get('hero_title', 'We engineer')} {page.get('hero_highlight', '')}".strip())
    sub = e(page.get("hero_subtitle") or "")

    org_ld = json.dumps({
        "@context": "https://schema.org",
        "@type": "Organization",
        "name": "SHAMIIT",
        "legalName": "Shami Innovation and Technologies LLP",
        "url": "https://shamiit.com/",
        "email": "info@shamiit.com",
        "telephone": "+91-95484-50539",
        "address": {"@type": "PostalAddress", "addressLocality": "Greater Noida", "addressRegion": "Uttar Pradesh", "addressCountry": "IN"},
    })

    prod_html = "".join(f'<li><a href="{e(p["href"])}"><strong>{e(p["name"])}</strong> ({e(p["category"])} - {e(p["status"])})</a>: {e(p["short_desc"])}</li>' for p in products)
    svc_html = "".join(f'<li><a href="{e(s["target_href"])}"><strong>{e(s["name"])}</strong></a>: {e(s["short_desc"])}</li>' for s in services)
    ind_html = "".join(f'<li><strong>{e(i["title"])}</strong>: {e(i["short_desc"])}</li>' for i in industries)
    faq_html = "".join(f'<details><summary>{e(f["question"])}</summary><p>{e(f["answer"])}</p></details>' for f in faqs)
    blog_html = "".join(f'<li><a href="/blog/{e(b["slug"])}/"><strong>{e(b["title"])}</strong></a>: {e(b["excerpt"])}</li>' for b in blogs)
    shop_html = "".join(f'<li><a href="/product/{e(s["slug"])}/"><strong>{e(s["title"])}</strong></a> — INR {int(float(s["sale_price_inr"]))}: {e(s["short_desc"])}</li>' for s in shop_items)
    test_html = "".join(f'<blockquote><p>{e(t["quote"])}</p><cite>{e(t["author_name"])} ({e(t["author_role"])})</cite></blockquote>' for t in testimonials)
    legal_html = "".join(f'<li><a href="/{e(l["doc_key"])}/">{e(l["title"])}</a> — {e(l["subtitle"])}</li>' for l in legal_docs)

    return HTMLResponse(
        f"""<!DOCTYPE html><html lang="en"><head>
<meta charset="UTF-8"/><meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>{title}</title><meta name="description" content="{desc}"/>
<meta name="robots" content="index, follow"/><link rel="canonical" href="{e(canon)}"/>
<meta property="og:title" content="{title}"/><meta property="og:description" content="{desc}"/><meta property="og:url" content="{e(canon)}"/>
<script type="application/ld+json">{org_ld}</script></head>
<body>
<header><nav>
  <a href="/">SHAMIIT</a> | <a href="/solutions/">Solutions</a> | <a href="/products/">Products</a> |
  <a href="/industries/">Industries</a> | <a href="/portfolio/">Portfolio</a> | <a href="/about/">About</a> |
  <a href="/careers/">Careers</a> | <a href="/contact/">Contact</a> | <a href="/book-a-meeting/">Book a Meeting</a> |
  <a href="/start-a-project/">Start a Project</a> | <a href="/service/">All Services</a> | <a href="/blog/">Insights &amp; Blogs</a> | <a href="/shop/">Software Store</a>
</nav></header>
<main>
  <h1>{h1}</h1><p>{sub}</p>
  <section><h2>Products Ecosystem</h2><ul>{prod_html}</ul></section>
  <section><h2>Software License Store</h2><ul>{shop_html}</ul></section>
  <section><h2>Engineering Services</h2><ul>{svc_html}</ul></section>
  <section><h2>Industries We Serve</h2><ul>{ind_html}</ul></section>
  <section><h2>Research &amp; Insights</h2><ul>{blog_html}</ul></section>
  <section><h2>Client &amp; Partner Testimonials</h2>{test_html}</section>
  <section><h2>Frequently Asked Questions</h2>{faq_html}</section>
  <section><h2>Governance &amp; Legal Policies</h2><ul>{legal_html}</ul></section>
</main>
<footer><p>Shami Innovation and Technologies LLP (SHAMIIT) · MCA Registered LLP · LLPIN: ABZ-3395 · Greater Noida, Uttar Pradesh, India · info@shamiit.com · +91 95484 50539</p></footer>
</body></html>"""
    )
