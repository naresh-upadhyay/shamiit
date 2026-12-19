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
        "/api/platform/website/shop-orders/{order_id}",
    }
    missing = required - paths
    assert not missing, f"Missing routes: {sorted(missing)}"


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
