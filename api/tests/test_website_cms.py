"""Unit tests for SHAMIIT Dynamic Website CMS, Project Enquiries & Meeting Booking router."""

import sys
from pathlib import Path
import pytest
from pydantic import ValidationError

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

from app.routers import website_cms


def test_parse_slot_time_variants():
    t1 = website_cms._parse_slot_time("10:00 AM")
    t2 = website_cms._parse_slot_time("02:30 PM")
    t3 = website_cms._parse_slot_time("16:45")
    assert t1 is not None and (t1.hour, t1.minute) == (10, 0)
    assert t2 is not None and (t2.hour, t2.minute) == (14, 30)
    assert t3 is not None and (t3.hour, t3.minute) == (16, 45)
    assert website_cms._parse_slot_time("invalid") is None


def test_project_enquiry_validation():
    ok = website_cms.ProjectEnquiryCreate(
        full_name="Aarav Verma",
        email="aarav@example.com",
        project_type="Custom Software Development",
        project_details="Need a scalable multi-branch ERP platform with mobile apps.",
    )
    assert ok.full_name == "Aarav Verma"

    with pytest.raises(ValidationError):
        website_cms.ProjectEnquiryCreate(
            full_name="A",
            email="not-an-email",
            project_type="AI",
            project_details="short",
        )


def test_meeting_booking_validation():
    b = website_cms.MeetingBookingCreate(
        full_name="Priya Sharma",
        email="priya@example.com",
        meeting_purpose="AI Agents & Automation",
        discussion_notes="Discuss workflow automation scope.",
        booking_date="2026-12-22",
        time_slot="11:00 AM",
    )
    assert b.timezone == "Asia/Kolkata"

    with pytest.raises(ValidationError):
        website_cms.MeetingBookingCreate(
            full_name="P",
            email="bad",
            meeting_purpose="x",
            discussion_notes="no",
            booking_date="2026-12-22",
            time_slot="11:00 AM",
        )


def test_all_expected_cms_routes_registered():
    paths = {getattr(r, "path", "") for r in website_cms.router.routes}
    required = {
        "/api/public/website/bootstrap",
        "/api/public/website/page/{page_key}",
        "/api/public/website/products",
        "/api/public/website/services",
        "/api/public/website/industries",
        "/api/public/website/portfolio",
        "/api/public/website/faqs",
        "/api/public/website/project-enquiry",
        "/api/public/website/project-enquiry/upload",
        "/api/public/website/meeting-availability",
        "/api/public/website/book-meeting",
        "/api/public/website/book-meeting/{reference_number}/cancel",
        "/api/platform/website/overview",
        "/api/platform/website/pages/{page_key}",
        "/api/platform/website/settings/{setting_key}",
        "/api/platform/website/products",
        "/api/platform/website/products/{product_key}",
        "/api/platform/website/services",
        "/api/platform/website/services/{service_key}",
        "/api/platform/website/industries",
        "/api/platform/website/portfolio",
        "/api/platform/website/faqs",
        "/api/platform/website/enquiries/{enquiry_id}",
        "/api/platform/website/bookings/{booking_id}",
        "/api/platform/website/redirects",
        "/api/platform/website/redirects/{redirect_id}",
        "/api/public/website/blogs",
        "/api/public/website/blogs/{slug}",
        "/api/public/website/legal/{doc_key}",
        "/api/public/website/testimonials",
        "/api/public/website/shop",
        "/api/public/website/shop-order",
        "/api/platform/website/blogs",
        "/api/platform/website/legal/{doc_key}",
        "/api/platform/website/shop",
        "/api/platform/website/shop/{sku}",
        "/api/platform/website/shop-orders/{order_id}",
        "/api/platform/website/faqs/{faq_key}",
        "/api/platform/website/industries/{industry_key}",
        "/api/platform/website/portfolio/{project_key}",
        "/api/platform/website/testimonials",
        "/api/platform/website/testimonials/{testimonial_key}",
    }
    missing = required - paths
    assert not missing, f"Missing routes: {sorted(missing)}"


def test_product_categorization_and_external_url_validation():
    store_prod = website_cms.ProductUpsertRequest(
        product_key="apna-school",
        name="Apna School",
        category="School Management",
        catalog_group="store",
        is_purchasable=True,
        href="/apna-school/",
        short_desc="Complete digital solution for modern schools.",
    )
    assert store_prod.is_purchasable is True
    assert store_prod.catalog_group == "store"

    ext_prod = website_cms.ProductUpsertRequest(
        product_key="offcampuscareer",
        name="Offcampuscareer",
        category="Career & Placement",
        catalog_group="dedicated_platform",
        is_purchasable=False,
        href="/offcampuscareer/",
        external_url="https://offcampuscareer.com",
        external_label="Visit offcampuscareer.com",
        short_desc="Dedicated job and internship portal operated at offcampuscareer.com.",
    )
    assert ext_prod.is_purchasable is False
    assert ext_prod.external_url == "https://offcampuscareer.com"

    with pytest.raises(ValidationError):
        website_cms.ProductUpsertRequest(
            product_key="bad-prod",
            name="Bad",
            category="Cat",
            catalog_group="invalid_group",
            href="/x",
            short_desc="Valid description length",
        )


def test_testimonial_upsert_validation():
    t = website_cms.TestimonialUpsertRequest(
        testimonial_key="verify-partner",
        author_name="Rohan Mehta",
        author_role="Director, Alpine Public School",
        quote="EduSHAMIIT streamlined our multi-branch fee and academic workflows cleanly.",
    )
    assert t.is_active is True


def test_markdown_to_semantic_html_renderer():
    md = "## 1. Scope\n\nPolicy for **SHAMIIT** `ABZ-3395`.\n\n- **Privacy:** Protected\n- Second item\n\n> **Note:** Retention policy.\n"
    out = website_cms._md_to_semantic_html(md)
    assert "<h2>1. Scope</h2>" in out
    assert "<strong>SHAMIIT</strong>" in out
    assert "<code>ABZ-3395</code>" in out
    assert "<ul><li><strong>Privacy:</strong> Protected</li><li>Second item</li></ul>" in out
    assert "<blockquote><p><strong>Note:</strong> Retention policy.</p></blockquote>" in out


def test_shop_order_validation():
    o = website_cms.ShopOrderCreateRequest(
        customer_name="Rajesh Kumar",
        customer_email="rajesh@school.in",
        customer_phone="+919876543210",
        items=[website_cms.CartOrderLine(sku="APS-LIFE-IND", quantity=2)],
    )
    assert o.items[0].sku == "APS-LIFE-IND"
    with pytest.raises(ValidationError):
        website_cms.ShopOrderCreateRequest(
            customer_name="R",
            customer_email="bad",
            customer_phone="123",
            items=[],
        )


def test_seo_crawler_render_handles_dict_address_and_legal_route(monkeypatch):
    import asyncio

    async def fake_exec_one(sql, params=None):
        return None

    async def fake_exec_sql(sql, params=None):
        if "website_settings" in sql:
            return [{
                "setting_key": "seo_company",
                "value_json": {
                    "organization_name": "SHAMIIT",
                    "legal_name": "Shami Innovation and Technologies LLP",
                    "llpin": "ABZ-3395",
                    "address": {
                        "streetAddress": "Plot No. 37 Dayanatpur Jewar",
                        "addressLocality": "Greater Noida",
                        "addressRegion": "Uttar Pradesh",
                        "postalCode": "203135",
                        "addressCountry": "IN",
                    },
                },
            }]
        if "website_legal_docs" in sql:
            return [{
                "doc_key": "app-privacy-policy",
                "slug": "app-privacy-policy",
                "badge": "MOBILE APP POLICY",
                "title": "Mobile Application Privacy Policy",
                "subtitle": "Google Play & mobile utility privacy framework.",
                "effective_date": "2026",
                "content_md": "## 1. Scope\n\nApplies to SHAMIIT mobile applications.",
                "seo_title": "Mobile Application Privacy Policy — SHAMIIT",
                "seo_description": "Official privacy policy for SHAMIIT mobile applications.",
                "updated_at": None,
            }]
        if "website_blog_posts" in sql:
            return [{
                "id": "11111111-1111-1111-1111-111111111111",
                "post_key": "open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-100",
                "slug": "open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-rs-10000-per-month",
                "legacy_path": "/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-%e2%82%b910000-per-month/",
                "title": "Open-Source Stack for Indian MSMEs Under ₹10,000/Month",
                "subtitle": "MSME infrastructure guide",
                "category": "Engineering & MSME",
                "author_name": "SHAMIIT Engineering",
                "author_role": "Engineering Team",
                "published_label": "October 2026",
                "published_at": None,
                "read_time": "7 min read",
                "excerpt": "How MSMEs build a digital backbone under INR 10,000/month.",
                "content_md": "## Architecture\n\nOpen-source stack details.",
                "tags": ["MSME", "Open Source"],
                "cover_image_url": "",
                "seo_title": "Open-Source Stack for Indian MSMEs Under ₹10,000/Month | SHAMIIT Insights",
                "seo_description": "Full digital backbone under INR 10,000/month.",
                "canonical_url": None,
                "focus_keyword": "open source msme",
                "updated_at": None,
            }]
        if "website_shop_items" in sql:
            return [{
                "sku": "MGYM-IND-LIFE",
                "slug": "meri-gym-india-lifetime-license-key",
                "product_key": "meri-gym",
                "title": "Meri Gym – India Lifetime License Key",
                "category": "Gym & Fitness",
                "edition": "India",
                "sale_price_inr": 5999,
                "mrp_inr": 9999,
                "short_desc": "Official lifetime gym license for India.",
                "full_desc": "Complete fitness management license.",
                "features": ["Member Billing"],
            }]
        return []

    monkeypatch.setattr(website_cms, "exec_one", fake_exec_one)
    monkeypatch.setattr(website_cms, "exec_sql", fake_exec_sql)

    from types import SimpleNamespace

    fake_req = SimpleNamespace(
        headers={"host": "shamiit.com", "x-forwarded-proto": "https"},
        url=SimpleNamespace(scheme="https", netloc="shamiit.com"),
    )
    resp = asyncio.run(website_cms.seo_crawler_render(fake_req, "/app-privacy-policy/"))
    body = resp.body.decode("utf-8")
    assert resp.status_code == 200
    assert "<h1>Mobile Application Privacy Policy</h1>" in body
    assert "<h2>1. Scope</h2>" in body
    assert "Greater Noida" in body
    assert "ABZ-3395" in body
    assert 'property="og:image"' in body
    assert 'name="twitter:image"' in body

    resp_rupee = asyncio.run(
        website_cms.seo_crawler_render(
            fake_req,
            "/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-\u20b910000-per-month/",
        )
    )
    assert resp_rupee.status_code == 200
    assert "Open-Source Stack for Indian MSMEs" in resp_rupee.body.decode("utf-8")

    resp_key = asyncio.run(website_cms.seo_crawler_render(fake_req, "/meri-gym-national-product-key/"))
    assert resp_key.status_code == 200
    assert "Meri Gym – India Lifetime License Key" in resp_key.body.decode("utf-8")

    resp_404 = asyncio.run(website_cms.seo_crawler_render(fake_req, "/nonexistent-soft404-slug"))
    body_404 = resp_404.body.decode("utf-8")
    assert resp_404.status_code == 404
    assert "noindex, nofollow" in body_404
    assert "Page Not Found" in body_404

    for alias_path, expected_loc in (
        ("/book-meeting", "/book-a-meeting/"),
        ("/start-project", "/start-a-project/"),
        ("/terms", "/terms-of-service/"),
        ("/privacy", "/privacy-policy/"),
        ("/category/products/", "/products/"),
        ("/category/software-development-it-rd/", "/solutions/"),
        ("/category/business/", "/blog/"),
        ("/my-account/", "/login"),
    ):
        resp_alias = asyncio.run(website_cms.seo_crawler_render(fake_req, alias_path))
        assert resp_alias.status_code == 301
        assert resp_alias.headers.get("location") == expected_loc
