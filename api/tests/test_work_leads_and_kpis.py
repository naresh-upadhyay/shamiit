"""E2E tests for auto-urgent lead work items, Work KPI/delete consistency, and org-only assignees."""

from __future__ import annotations

import os
import sys
import uuid
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

from fastapi.testclient import TestClient

API_DIR = Path(__file__).resolve().parent.parent
if str(API_DIR) not in sys.path:
    sys.path.insert(0, str(API_DIR))

os.environ.setdefault("ENV", "development")

from app.core.platform_security import get_platform_user
from app.main import app
from app.services.db_pool import close_pool, exec_sql


MOCK_OWNER = {
    "id": "4fb04008-db17-4a1b-b0e2-a68040cccfc8",
    "email": "owner@shamiit.com",
    "full_name": "Naresh Upadhyay",
    "is_platform_owner": True,
    "status": "active",
    "permissions": ["*"],
}


def _next_weekday_str() -> str:
    tz = ZoneInfo("Asia/Kolkata")
    d = datetime.now(tz).date() + timedelta(days=1)
    while d.isoweekday() == 7:  # skip Sunday
        d += timedelta(days=1)
    return d.isoformat()


def test_lead_work_items_kpis_deletes_and_org_users():
    app.dependency_overrides[get_platform_user] = lambda: MOCK_OWNER
    created_item_ids = []
    created_meeting_refs = []
    created_project_refs = []

    try:
        with TestClient(app) as client:
            # 1. Book a Meeting -> auto-creates URGENT + NEW work item
            avail = client.get("/api/public/website/meeting-availability")
            assert avail.status_code == 200
            avail_data = avail.json()["data"]
            dates = avail_data.get("available_dates") or []
            assert dates, "No available meeting dates returned"
            chosen_date = dates[0]
            day_res = client.get(f"/api/public/website/meeting-availability?date={chosen_date}")
            free_slots = [s["slot"] for s in day_res.json()["data"]["slots"] if s.get("available")]
            assert free_slots, f"No free slots on {chosen_date}"
            chosen_slot = free_slots[-1]

            mtg_res = client.post(
                "/api/public/website/book-meeting",
                json={
                    "full_name": "Test Lead Booking QA",
                    "email": "lead.booking.qa@shamiit-qa.local",
                    "phone": "+91 9811112233",
                    "company_name": "QA Verification Corp",
                    "meeting_purpose": "Product Demo",
                    "discussion_notes": "Requesting a live product demo of EduSHAMIIT ERP.",
                    "booking_date": chosen_date,
                    "time_slot": chosen_slot,
                    "timezone": "Asia/Kolkata",
                },
            )
            assert mtg_res.status_code == 200, mtg_res.text
            mtg_data = mtg_res.json()["data"]
            created_meeting_refs.append(mtg_data["reference_number"])
            assert mtg_data.get("work_item_id"), "Meeting did not auto-create work item"
            created_item_ids.append(mtg_data["work_item_id"])

            # Verify created work item is NEW + URGENT with all details
            wi1 = client.get(f"/api/platform/compat/v1-work/items/{mtg_data['work_item_id']}")
            assert wi1.status_code == 200
            it1 = wi1.json()["item"]
            assert it1["priority"] == "URGENT"
            assert it1["status"] == "NEW"
            assert "Test Lead Booking QA" in it1["title"]
            assert "EduSHAMIIT ERP" in it1["description"]
            assert chosen_slot in it1["description"]

            # 2. Start a Project -> auto-creates URGENT + NEW work item
            prj_res = client.post(
                "/api/public/website/project-enquiry",
                json={
                    "full_name": "Test Project QA",
                    "email": "lead.project.qa@shamiit-qa.local",
                    "phone": "+91 9822223344",
                    "company_name": "QA Ventures",
                    "project_type": "Enterprise SaaS Platform",
                    "estimated_timeline": "1-3 months",
                    "budget_range": "INR 5L - 15L",
                    "project_details": "Need end-to-end multi-tenant ERP implementation for 15 branches.",
                },
            )
            assert prj_res.status_code == 200, prj_res.text
            prj_data = prj_res.json()["data"]
            created_project_refs.append(prj_data["reference_number"])
            assert prj_data.get("work_item_id"), "Start a Project did not auto-create work item"
            created_item_ids.append(prj_data["work_item_id"])

            wi2 = client.get(f"/api/platform/compat/v1-work/items/{prj_data['work_item_id']}")
            assert wi2.status_code == 200
            it2 = wi2.json()["item"]
            assert it2["priority"] == "URGENT"
            assert it2["status"] == "NEW"
            assert "Enterprise SaaS Platform" in it2["title"]
            assert "1-3 months" in it2["description"]

            # 3. Honeypot must NOT create work item
            spam = client.post(
                "/api/public/website/project-enquiry",
                json={
                    "full_name": "Spam Bot",
                    "email": "spam@bot.local",
                    "project_type": "Custom Software",
                    "project_details": "Buy cheap links now!!",
                    "website_url": "https://spam.bot",
                },
            )
            assert spam.status_code == 200
            assert spam.json()["data"].get("work_item_id") is None

            # 4. List & Overview KPI consistency before & after delete
            list_before = client.get("/api/platform/compat/v1-work/items").json()
            ov_before = client.get("/api/platform/compat/v1-work/overview").json()
            assert list_before["total"] == list_before["kpis"]["total"]
            assert list_before["total"] == ov_before["kpis"]["total"]
            assert ov_before["kpis"]["new"] == ov_before["kpis"]["new_count"]
            assert all("type" in t for t in ov_before["work_by_type"])
            assert all("category" in c for c in ov_before["work_by_category"])

            # Delete first auto-created item & confirm counts drop immediately
            del1 = client.post(
                "/api/platform/compat/v1-work/items/bulk-delete",
                json={"item_ids": [created_item_ids[0]]},
            )
            assert del1.status_code == 200
            assert del1.json()["deleted_count"] == 1

            list_after = client.get("/api/platform/compat/v1-work/items").json()
            ov_after = client.get("/api/platform/compat/v1-work/overview").json()
            assert list_after["total"] == list_before["total"] - 1
            assert list_after["kpis"]["total"] == list_after["total"]
            assert ov_after["kpis"]["total"] == list_after["total"]

            # Delete second item cleanly via single DELETE
            del2 = client.delete(f"/api/platform/compat/v1-work/items/{created_item_ids[1]}")
            assert del2.status_code == 200
            created_item_ids.clear()

            # 5. Org-only assignees, teams, capacity (zero synthetic / hardcoded users)
            forbidden = {"neha sharma", "amit kumar", "priya singh", "rahul mehta", "sneha verma", "vikas gupta", "karan jain", "prof. r. iyer", "sneha patel", "dr. rajesh verma"}
            users_res = client.get("/api/platform/compat/v1-work/users").json()
            for u in users_res.get("users") or []:
                assert str(u.get("full_name") or "").lower() not in forbidden
                assert "@shamiit.test" not in str(u.get("email") or "").lower()

            prev_res = client.post("/api/platform/compat/v1-work/preview-assignees", json={"assignment_mode": "INDIVIDUAL", "limit": 50}).json()
            assert prev_res["success"] is True
            for u in prev_res.get("users") or []:
                assert "@shamiit.test" not in str(u.get("email") or "").lower()

            cap_res = client.get("/api/platform/compat/v1-work/sprints/active/capacity").json()
            assert cap_res["success"] is True
            for m in cap_res.get("members") or []:
                assert str(m.get("full_name") or "").lower() not in forbidden

            # Cancel booking test row via public endpoint and purge test booking/project rows cleanly
            for ref in created_meeting_refs:
                client.post(
                    f"/api/public/website/book-meeting/{ref}/cancel",
                    json={"email": "lead.booking.qa@shamiit-qa.local"},
                )
    finally:
        app.dependency_overrides.clear()
        if created_meeting_refs or created_project_refs:
            import asyncio
            async def _cleanup():
                for ref in created_meeting_refs:
                    await exec_sql("DELETE FROM public.website_meeting_bookings WHERE reference_number = %s;", (ref,), fetch=False)
                for ref in created_project_refs:
                    await exec_sql("DELETE FROM public.website_project_enquiries WHERE reference_number = %s;", (ref,), fetch=False)
                close_pool()
            asyncio.run(_cleanup())
