"""End-to-End DB + FastAPI regression tests for Bugs (2).docx (Pages 1-7)."""

from __future__ import annotations

import os
import secrets
import sys
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.core.platform_security import get_platform_user  # noqa: E402
from app.main import app  # noqa: E402
from app.services.db_pool import exec_one_sync  # noqa: E402


def _active_platform_user():
    row = exec_one_sync(
        """
        SELECT id::text AS id, email, full_name,
               COALESCE(is_platform_owner, TRUE) AS is_platform_owner
        FROM public.platform_users
        WHERE deleted_at IS NULL AND LOWER(status) = 'active'
        ORDER BY is_platform_owner DESC, created_at ASC
        LIMIT 1;
        """
    )
    assert row, "Need an active platform user in local DB"
    return {
        "id": row["id"],
        "email": row["email"],
        "full_name": row.get("full_name") or "Master Admin",
        "is_platform_owner": True,
        "is_company_owner": True,
        "all_institutes_scope": True,
        "permissions": ["*"],
        "roles": [{"name": "platform_super_admin"}],
    }


def _client():
    actor = _active_platform_user()
    app.dependency_overrides[get_platform_user] = lambda: actor
    return TestClient(app), actor


def test_backlog_epic_child_counts_links_and_clear_filter():
    client, _actor = _client()
    tag = secrets.token_hex(4)
    created_ids = []
    try:
        r_epic = client.post(
            "/api/platform/compat/v1-work/items",
            json={"title": f"E2E Epic {tag}", "work_type": "EPIC", "priority": "HIGH"},
        )
        assert r_epic.status_code == 200, r_epic.text
        epic_id = str(r_epic.json()["id"])
        created_ids.append(epic_id)

        # Create direct Task child under Epic via parent_id
        r_task = client.post(
            "/api/platform/compat/v1-work/items",
            json={"title": f"E2E Task {tag}", "work_type": "TASK", "parent_id": epic_id, "priority": "MEDIUM"},
        )
        assert r_task.status_code == 200, r_task.text
        task_id = str(r_task.json()["id"])
        created_ids.append(task_id)

        # Create standalone Story and link via CHILD link endpoint
        r_story = client.post(
            "/api/platform/compat/v1-work/items",
            json={"title": f"E2E Linked Story {tag}", "work_type": "STORY", "priority": "LOW"},
        )
        assert r_story.status_code == 200, r_story.text
        story_id = str(r_story.json()["id"])
        created_ids.append(story_id)

        r_link = client.post(
            f"/api/platform/compat/v1-work/items/{epic_id}/links",
            json={"target_item_id": story_id, "link_type": "child"},
        )
        assert r_link.status_code == 200, r_link.text

        # Verify Backlog filtered by Epic shows count == 2 and both items
        r_bl_epic = client.get(f"/api/platform/compat/v1-work/backlog?epic_id={epic_id}")
        assert r_bl_epic.status_code == 200, r_bl_epic.text
        bl_data = r_bl_epic.json()
        epic_row = next((e for e in (bl_data.get("epics") or []) if str(e.get("id")) == epic_id), None)
        assert epic_row is not None
        assert int(epic_row.get("items_count") or 0) == 2

        epic_children_ids = {str(it.get("id")) for it in (bl_data.get("items") or bl_data.get("stories") or [])}
        assert task_id in epic_children_ids
        assert story_id in epic_children_ids

        # Verify Epic detail drawer children includes both items
        r_det = client.get(f"/api/platform/compat/v1-work/items/{epic_id}")
        assert r_det.status_code == 200, r_det.text
        det_item = r_det.json().get("item") or r_det.json()
        det_child_ids = {str(c.get("id")) for c in (det_item.get("children") or [])}
        assert task_id in det_child_ids
        assert story_id in det_child_ids

        # Verify clearing epic filter returns full backlog (no sticky filter)
        r_bl_all = client.get("/api/platform/compat/v1-work/backlog")
        assert r_bl_all.status_code == 200
        assert len(r_bl_all.json().get("items") or []) >= 2
    finally:
        for wid in reversed(created_ids):
            client.delete(f"/api/platform/compat/v1-work/items/{wid}")
        app.dependency_overrides.clear()


def test_calendar_email_dispatch_for_assigned_individuals_and_roles():
    client, actor = _client()
    import asyncio
    from app.services.calendar_email_service import (
        dispatch_schedule_invitation_emails,
        resolve_schedule_recipient_emails,
    )

    other_user = exec_one_sync(
        "SELECT id::text AS id, LOWER(email) AS email, full_name FROM public.platform_users WHERE deleted_at IS NULL AND LOWER(status) = 'active' AND id <> %s::uuid LIMIT 1;",
        (actor["id"],),
    )
    target_uid = other_user["id"] if other_user else actor["id"]
    target_email = (other_user["email"] if other_user else actor["email"]).strip().lower()

    sched_id = None
    try:
        start_dt = (datetime.now(timezone.utc) + timedelta(hours=3)).replace(microsecond=0)
        end_dt = start_dt + timedelta(hours=1)
        payload = {
            "title": "E2E Assigned Invite Schedule",
            "category": "Operations",
            "schedule_type": "Operations",
            "priority": "high",
            "start_time": start_dt.isoformat(),
            "end_time": end_dt.isoformat(),
            "target_user_ids": [target_uid],
            "participants": [{"user_id": target_uid, "participation_role": "required"}],
        }
        r_cal = client.post("/api/platform/compat/schedules", json=payload)
        assert r_cal.status_code == 200, r_cal.text
        res_json = r_cal.json()
        assert res_json.get("success") is True
        sched_id = str(res_json.get("id") or (res_json.get("data") or {}).get("id") or "")
        assert sched_id

        recipients = asyncio.run(
            resolve_schedule_recipient_emails(
                res_json.get("data") or {"id": sched_id, "title": payload["title"]},
                payload,
                actor_email=actor["email"],
            )
        )
        rec_emails = {r["email"] for r in recipients}
        assert target_email in rec_emails

        dispatch_res = asyncio.run(
            dispatch_schedule_invitation_emails(
                res_json.get("data") or {"id": sched_id, "title": payload["title"]},
                payload,
                actor_email=actor["email"],
            )
        )
        assert dispatch_res.get("sent", 0) >= 1
    finally:
        if sched_id:
            client.delete(f"/api/platform/compat/schedules/{sched_id}")
        app.dependency_overrides.clear()


def test_announcements_medium_priority_lifecycle_deliveries_and_public_feed():
    client, _actor = _client()
    tag = secrets.token_hex(4)
    ann_sched_id = None
    ann_exp_id = None
    try:
        # 1. Create a public announcement with Priority=Medium & scheduled 10s in past + Markdown body
        past_sched = (datetime.now(timezone.utc) - timedelta(seconds=10)).isoformat()
        r_create = client.post(
            "/api/platform/compat/admin-announcements",
            json={
                "title": f"E2E Public Medium {tag}",
                "description": f"**Feature update 2.0** *Yo* details {tag}",
                "priority": "Medium",
                "status": "Scheduled",
                "scheduled_at": past_sched,
                "is_public": True,
                "audience": ["public"],
                "division_tags": ["corporate"],
                "category": "product_updates",
            },
        )
        assert r_create.status_code == 200, r_create.text
        ann_sched_id = str((r_create.json().get("data") or {}).get("id") or "")
        assert ann_sched_id

        # 2. Verify Delivery Log endpoint returns Map with items list (no UI TypeError)
        r_deliv = client.get(f"/api/platform/compat/admin-announcements/{ann_sched_id}/deliveries")
        assert r_deliv.status_code == 200, r_deliv.text
        deliv_json = r_deliv.json()
        assert isinstance(deliv_json.get("data"), dict)
        assert isinstance(deliv_json["data"].get("items"), list)

        # 3. Verify Admin List & Priority Filter = Medium returns item with priority == 'medium' and auto-published status
        r_list = client.get(f"/api/platform/compat/admin-announcements?priority=Medium&search={tag}")
        assert r_list.status_code == 200, r_list.text
        anns = (r_list.json().get("data") or {}).get("announcements") or []
        match = next((a for a in anns if str(a.get("id")) == ann_sched_id), None)
        assert match is not None
        assert str(match.get("priority")).lower() == "medium"
        assert str(match.get("status")).lower() == "published"

        # 4. Create an expired announcement and confirm list + stats both report 'expired'
        past_exp = (datetime.now(timezone.utc) - timedelta(minutes=5)).isoformat()
        r_exp = client.post(
            "/api/platform/compat/admin-announcements",
            json={
                "title": f"E2E Expired Notice {tag}",
                "description": f"Expired body {tag}",
                "priority": "Medium",
                "status": "Scheduled",
                "expires_at": past_exp,
                "is_public": True,
                "audience": ["public"],
                "division_tags": ["corporate"],
            },
        )
        assert r_exp.status_code == 200, r_exp.text
        ann_exp_id = str((r_exp.json().get("data") or {}).get("id") or "")

        r_stats = client.get("/api/platform/compat/admin-announcements/stats")
        assert r_stats.status_code == 200
        assert int((r_stats.json().get("data") or {}).get("expired") or 0) >= 1

        r_exp_list = client.get(f"/api/platform/compat/admin-announcements?status=Expired&search={tag}")
        assert r_exp_list.status_code == 200
        exp_items = (r_exp_list.json().get("data") or {}).get("announcements") or []
        exp_match = next((a for a in exp_items if str(a.get("id")) == ann_exp_id), None)
        assert exp_match is not None
        assert str(exp_match.get("status")).lower() == "expired"

        # 5. Public announcements feed: most_recent shows newly published item immediately,
        #    summary has NO markdown tokens, cache_control validates immediately, All >= Corporate
        r_pub_all = client.get("/api/public/website/announcements?sort=most_recent&page=1&page_size=20")
        assert r_pub_all.status_code == 200, r_pub_all.text
        assert "max-age=0" in (r_pub_all.headers.get("cache-control") or "")
        all_data = r_pub_all.json().get("data") or {}
        pub_items = all_data.get("items") or []
        pub_match = next((i for i in pub_items if str(i.get("id")) == ann_sched_id), None)
        assert pub_match is not None
        assert "**" not in str(pub_match.get("summary") or "")
        assert "Feature update 2.0 Yo" in str(pub_match.get("summary") or "")

        r_pub_corp = client.get("/api/public/website/announcements?sort=most_recent&division=corporate&page=1&page_size=20")
        assert r_pub_corp.status_code == 200
        assert int(all_data.get("total") or 0) >= int((r_pub_corp.json().get("data") or {}).get("total") or 0)
    finally:
        if ann_sched_id:
            client.delete(f"/api/platform/compat/admin-announcements/{ann_sched_id}")
        if ann_exp_id:
            client.delete(f"/api/platform/compat/admin-announcements/{ann_exp_id}")
        app.dependency_overrides.clear()
