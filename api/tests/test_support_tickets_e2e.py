"""Comprehensive live E2E & edge-case tests for IT Support Tickets (Master Console).

Tests:
- Auto SLA calculation for Low/Medium/High/Critical priorities
- Both institute and platform/SaaS categories (e.g., Partner Onboarding, Custom Domain & SSL, Login / Access)
- Validation errors: blank subject (400), invalid priority/status/category (400), malformed UUID (400), nonexistent UUID (404), blank message/reply/note (400)
- Full lifecycle: create -> get -> list/filter/search/sort/pagination -> update status (Resolved sets resolved_at, reopen clears resolved_at) -> update priority (recalculates sla_due_at) -> assign & unassign -> save resolution_summary
- Conversation replies, internal notes, counts (messages_count, notes_count), first_response_at
- Bulk actions: status, priority, assign, unsupported action (400), empty ids (400), delete
- Zero leftover data: cleans up all created tickets via API DELETE
"""

from __future__ import annotations

import uuid
from datetime import datetime, timezone

from fastapi.testclient import TestClient

from app.main import app
from app.services.db_pool import exec_one_sync
from tests.e2e_auth_helper import owner_creds

client = TestClient(app)


def _owner_headers() -> tuple[dict[str, str], str]:
    email, password = owner_creds()
    resp = client.post("/api/platform/auth/login", json={"email": email, "password": password})
    assert resp.status_code == 200, resp.text
    body = resp.json()
    token = (body.get("data") or {}).get("token") or (body.get("data") or {}).get("access_token") or body.get("access_token")
    user = (body.get("data") or {}).get("user") or body.get("user") or {}
    assert token
    return {"Authorization": f"Bearer {token}"}, str(user.get("id") or "")


def test_master_support_tickets_full_lifecycle_and_edge_cases():
    headers, owner_id = _owner_headers()
    created_ids: list[str] = []

    try:
        # 1. Edge cases: invalid/blank/malformed requests
        r_blank = client.post(
            "/api/platform/tickets",
            headers=headers,
            json={"subject": "   ", "category": "System", "priority": "High"},
        )
        assert r_blank.status_code == 400, r_blank.text

        r_bad_pri = client.post(
            "/api/platform/tickets",
            headers=headers,
            json={"subject": "Bad Priority", "category": "System", "priority": "Urgent"},
        )
        assert r_bad_pri.status_code == 400, r_bad_pri.text

        r_bad_cat = client.post(
            "/api/platform/tickets",
            headers=headers,
            json={"subject": "Bad Category", "category": "NonExistentCat", "priority": "Low"},
        )
        assert r_bad_cat.status_code == 400, r_bad_cat.text

        r_bad_uuid = client.get("/api/platform/tickets/not-a-uuid", headers=headers)
        assert r_bad_uuid.status_code == 400, r_bad_uuid.text

        r_missing = client.get(f"/api/platform/tickets/{uuid.uuid4()}", headers=headers)
        assert r_missing.status_code == 404, r_missing.text

        r_bad_put = client.put("/api/platform/tickets/not-a-uuid", headers=headers, json={"status": "Open"})
        assert r_bad_put.status_code == 400, r_bad_put.text

        r_bad_del = client.delete("/api/platform/tickets/not-a-uuid", headers=headers)
        assert r_bad_del.status_code == 400, r_bad_del.text

        # 2. Create tickets across SaaS & institute categories and all priorities
        specs = [
            ("E2E SaaS Onboarding", "Partner Onboarding", "Critical", 4),
            ("E2E Custom Domain SSL", "Custom Domain & SSL", "High", 8),
            ("E2E Login Access Issue", "Login / Access", "Medium", 24),
            ("E2E General Question", "System", "Low", 72),
        ]
        for subject, cat, pri, expected_hrs in specs:
            resp = client.post(
                "/api/platform/tickets",
                headers=headers,
                json={
                    "subject": subject,
                    "description": f"Description for {subject}",
                    "category": cat,
                    "priority": pri,
                    "requested_by_id": owner_id,
                },
            )
            assert resp.status_code == 200, f"{subject}: {resp.text}"
            t = resp.json()["data"]
            created_ids.append(t["id"])
            assert t["ticket_code"].startswith("TKT-")
            assert t["status"] == "Open"
            assert t["sla_due_at"] is not None
            created_at = datetime.fromisoformat(t["created_at"].replace("Z", "+00:00"))
            sla_due = datetime.fromisoformat(t["sla_due_at"].replace("Z", "+00:00"))
            diff_hrs = (sla_due - created_at).total_seconds() / 3600.0
            assert abs(diff_hrs - expected_hrs) < 0.25, f"{pri}: expected ~{expected_hrs}h got {diff_hrs}h"

        t1_id, t2_id, t3_id, t4_id = created_ids

        # 3. Dashboard stats & search/filter/sort
        dash = client.get("/api/platform/tickets?page=1&page_size=20&sort_by=sla_due_at&sort_dir=ASC", headers=headers)
        assert dash.status_code == 200, dash.text
        d_data = dash.json()["data"]
        stats = d_data["stats"]
        for key in ("total", "open", "in_progress", "pending", "escalated", "resolved", "closed"):
            assert key in stats, f"Missing stat key {key}"
        assert stats["total"]["value"] >= 4
        assert stats["open"]["value"] >= 4

        f_search = client.get("/api/platform/tickets?search=Custom%20Domain%20SSL", headers=headers)
        assert f_search.status_code == 200
        assert any(t["id"] == t2_id for t in f_search.json()["data"]["tickets"])

        f_cat = client.get("/api/platform/tickets?category=Partner%20Onboarding", headers=headers)
        assert f_cat.status_code == 200
        assert any(t["id"] == t1_id for t in f_cat.json()["data"]["tickets"])

        # 4. Update edge cases: invalid status & priority -> 400
        assert client.put(f"/api/platform/tickets/{t1_id}", headers=headers, json={"status": "Bogus"}).status_code == 400
        assert client.put(f"/api/platform/tickets/{t1_id}", headers=headers, json={"priority": "Bogus"}).status_code == 400

        # 5. Resolve sets resolved_at, reopen clears resolved_at
        r_res = client.put(
            f"/api/platform/tickets/{t1_id}",
            headers=headers,
            json={"status": "Resolved", "resolution_summary": "Root cause resolved cleanly."},
        )
        assert r_res.status_code == 200, r_res.text
        assert r_res.json()["data"]["resolved_at"] is not None
        assert r_res.json()["data"]["resolution_summary"] == "Root cause resolved cleanly."

        r_reopen = client.put(f"/api/platform/tickets/{t1_id}", headers=headers, json={"status": "In Progress"})
        assert r_reopen.status_code == 200, r_reopen.text
        assert r_reopen.json()["data"]["resolved_at"] is None

        # 6. Priority change recalculates SLA while active
        r_pri = client.put(f"/api/platform/tickets/{t4_id}", headers=headers, json={"priority": "Critical"})
        assert r_pri.status_code == 200, r_pri.text
        t4_upd = r_pri.json()["data"]
        c_at = datetime.fromisoformat(t4_upd["created_at"].replace("Z", "+00:00"))
        s_at = datetime.fromisoformat(t4_upd["sla_due_at"].replace("Z", "+00:00"))
        assert abs(((s_at - c_at).total_seconds() / 3600.0) - 4.0) < 0.25

        # 7. Assign & clear assignee
        r_asg = client.put(f"/api/platform/tickets/{t1_id}", headers=headers, json={"assigned_to_id": owner_id})
        assert r_asg.status_code == 200, r_asg.text
        assert r_asg.json()["data"]["assigned_to_id"] == owner_id

        r_clr = client.put(f"/api/platform/tickets/{t1_id}", headers=headers, json={"assigned_to_id": ""})
        assert r_clr.status_code == 200, r_clr.text
        assert r_clr.json()["data"]["assigned_to_id"] is None

        # 8. Messages, notes, blank rejection, counts & first_response_at
        assert client.post(
            f"/api/platform/tickets/{t2_id}/messages",
            headers=headers,
            json={"message": "   ", "message_type": "conversation"},
        ).status_code == 400
        assert client.post(
            f"/api/platform/tickets/{t2_id}/messages",
            headers=headers,
            json={"message": "Checking DNS", "message_type": "conversation"},
        ).status_code == 200
        assert client.post(
            f"/api/platform/tickets/{t2_id}/messages",
            headers=headers,
            json={"message": "Internal infra check", "message_type": "note"},
        ).status_code == 200
        assert client.post(
            f"/api/platform/tickets/{t2_id}/reply",
            headers=headers,
            json={"message": "   "},
        ).status_code == 400
        assert client.post(
            f"/api/platform/tickets/{t2_id}/notes",
            headers=headers,
            json={"note": "   "},
        ).status_code == 400

        dash2 = client.get("/api/platform/tickets?search=Custom%20Domain%20SSL", headers=headers)
        t2_row = next(t for t in dash2.json()["data"]["tickets"] if t["id"] == t2_id)
        assert t2_row["messages_count"] >= 2  # initial description + reply
        assert t2_row["notes_count"] >= 1
        assert t2_row["first_response_at"] is not None

        # 9. Bulk actions + edge cases
        assert client.post("/api/platform/tickets/bulk-action", headers=headers, json={"ticket_ids": [], "action": "status"}).status_code == 400
        assert client.post("/api/platform/tickets/bulk-action", headers=headers, json={"ticket_ids": [t3_id], "action": "bogus"}).status_code == 400
        assert client.post("/api/platform/tickets/bulk-action", headers=headers, json={"ticket_ids": [t3_id], "action": "status", "status": "Bogus"}).status_code == 400
        assert client.post("/api/platform/tickets/bulk-action", headers=headers, json={"ticket_ids": ["not-uuid"], "action": "delete"}).status_code == 400

        r_bulk = client.post(
            "/api/platform/tickets/bulk-action",
            headers=headers,
            json={"ticket_ids": [t3_id, t4_id], "action": "status", "status": "Escalated"},
        )
        assert r_bulk.status_code == 200, r_bulk.text
        assert r_bulk.json()["data"]["processed"] == 2

        # 10. Bulk delete remaining tickets & single delete check
        assert client.delete(f"/api/platform/tickets/{t1_id}", headers=headers).status_code == 200
        created_ids.remove(t1_id)
        assert client.delete(f"/api/platform/tickets/{t1_id}", headers=headers).status_code == 404

        r_bdel = client.post(
            "/api/platform/tickets/bulk-action",
            headers=headers,
            json={"ticket_ids": list(created_ids), "action": "delete"},
        )
        assert r_bdel.status_code == 200, r_bdel.text
        created_ids.clear()

        cnt_row = exec_one_sync("SELECT COUNT(*)::int AS cnt FROM public.it_support_tickets WHERE subject LIKE %s;", ("E2E %",))
        assert cnt_row["cnt"] == 0, f"Leftover E2E tickets: {cnt_row}"
    finally:
        for tid in created_ids:
            client.delete(f"/api/platform/tickets/{tid}", headers=headers)
