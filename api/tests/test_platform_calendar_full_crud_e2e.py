import asyncio
from datetime import datetime, timedelta, timezone

from fastapi.testclient import TestClient

from app.core.platform_security import get_platform_user
from app.main import app
from app.services.db_pool import exec_sql


def test_master_compat_calendar_full_crud_assignments_rsvp_persistence():
    async def _load():
        users = await exec_sql(
            "SELECT id, email, full_name FROM public.platform_users WHERE deleted_at IS NULL AND lower(status)='active' ORDER BY created_at ASC LIMIT 2;"
        )
        insts = await exec_sql("SELECT id FROM public.institutes WHERE deleted_at IS NULL LIMIT 1;")
        return users, insts

    users, insts = asyncio.run(_load())
    assert users and insts
    hq_id = str(insts[0]["id"])
    u1 = users[0]
    u2 = users[1] if len(users) > 1 else users[0]

    actor1 = {
        "id": str(u1["id"]),
        "email": u1["email"],
        "full_name": u1["full_name"] or "Owner",
        "is_platform_user": True,
        "is_platform_owner": True,
        "all_institutes_scope": True,
        "permissions": ["*"],
        "roles": [{"name": "platform_owner"}],
        "institute_id": hq_id,
        "org_id": hq_id,
    }
    actor2 = {
        "id": str(u2["id"]),
        "email": u2["email"],
        "full_name": u2["full_name"] or "User 2",
        "is_platform_user": True,
        "is_platform_owner": True,
        "all_institutes_scope": True,
        "permissions": ["*"],
        "roles": [{"name": "platform_super_admin"}],
        "institute_id": hq_id,
        "org_id": hq_id,
    }

    app.dependency_overrides[get_platform_user] = lambda: actor1
    client = TestClient(app)

    cal_id = None
    sched_id = None
    dup_id = None
    try:
        ar = client.get("/api/platform/compat/calendar/assignable-roles")
        assert ar.status_code == 200 and ar.json()["success"] and ar.json()["data"]
        assert "display_name" in ar.json()["data"][0] and "name" in ar.json()["data"][0]

        c_cr = client.post(
            "/api/platform/compat/calendars",
            json={"name": "__e2e_master_cal__", "color": "#6366F1", "type": "custom"},
        )
        assert c_cr.status_code == 200 and c_cr.json().get("success")
        cal_id = c_cr.json()["id"]

        c_upd = client.patch(
            f"/api/platform/compat/calendars/{cal_id}",
            json={"name": "__e2e_master_cal_upd__", "color": "#EC4899"},
        )
        assert c_upd.status_code == 200 and c_upd.json()["data"]["name"] == "__e2e_master_cal_upd__"

        now = datetime.now(timezone.utc) + timedelta(hours=2)
        s_cr = client.post(
            "/api/platform/compat/schedules",
            json={
                "calendar_id": cal_id,
                "title": "__e2e_master_sched__",
                "description": "Master calendar regression",
                "schedule_type": "Meeting",
                "category": "Meetings",
                "color": "#4F46E5",
                "priority": "high",
                "start_time": now.isoformat(),
                "end_time": (now + timedelta(hours=1)).isoformat(),
                "building": "HQ",
                "room": "Conf 1",
                "target_roles": ["platform_super_admin"],
                "target_user_ids": [actor1["id"]],
                "participants": [
                    {
                        "user_id": actor1["id"],
                        "participant_type": "individual",
                        "participation_role": "optional",
                        "permission": "can_edit",
                    }
                ],
                "reminders": [{"minutes_before": 15, "channel": "in_app"}],
                "recurrence": {"frequency": "weekly", "interval": 1, "days_of_week": ["MO"], "end_type": "never"},
            },
        )
        assert s_cr.status_code == 200 and s_cr.json().get("success")
        sched_id = str(s_cr.json()["id"])

        # RSVP + verify persistence on reopen (GET detail) and list
        rsvp = client.post(f"/api/platform/compat/schedules/{sched_id}/rsvp", json={"status": "accepted"})
        assert rsvp.status_code == 200 and rsvp.json()["success"]

        d1 = client.get(f"/api/platform/compat/schedules/{sched_id}").json()["data"]
        assert d1["my_rsvp_status"] == "accepted"
        assert d1["building"] == "HQ" and d1["room"] == "Conf 1"
        assert "platform_super_admin" in (d1.get("target_roles") or [])
        assert any(
            p.get("user_id") == actor1["id"]
            and p.get("rsvp_status") == "accepted"
            and p.get("participation_role") == "optional"
            and p.get("permission") == "can_edit"
            for p in (d1.get("participants") or [])
        )

        # Update preserving RSVP while adding second user
        upd = client.patch(
            f"/api/platform/compat/schedules/{sched_id}",
            json={
                "target_roles": [],
                "target_user_ids": [actor1["id"], actor2["id"]],
                "participants": [
                    {"user_id": actor1["id"], "participation_role": "required", "permission": "can_edit"},
                    {"user_id": actor2["id"], "participation_role": "fyi", "permission": "can_view"},
                ],
            },
        )
        assert upd.status_code == 200 and upd.json()["success"]
        d2 = client.get(f"/api/platform/compat/schedules/{sched_id}").json()["data"]
        assert any(p.get("user_id") == actor1["id"] and p.get("rsvp_status") == "accepted" for p in d2["participants"])
        assert any(p.get("user_id") == actor2["id"] and p.get("participation_role") == "fyi" for p in d2["participants"])

        sm = client.get("/api/platform/compat/calendar/summary").json()["data"]
        assert any(x["id"] == sched_id for x in (sm.get("assigned_to_me") or []))

        dup = client.post(f"/api/platform/compat/schedules/{sched_id}/duplicate")
        assert dup.status_code == 200 and dup.json()["success"]
        dup_id = str(dup.json()["id"])

        can = client.post(
            f"/api/platform/compat/schedules/{sched_id}/cancel",
            json={"cancellation_reason": "Master QA cancel"},
        )
        assert can.status_code == 200 and can.json()["success"]
        d_can = client.get(f"/api/platform/compat/schedules/{sched_id}").json()["data"]
        assert d_can["status"] == "cancelled" and d_can["cancellation_reason"] == "Master QA cancel"

        rst = client.post(f"/api/platform/compat/schedules/{sched_id}/restore")
        assert rst.status_code == 200 and rst.json()["success"]
    finally:
        if dup_id:
            client.delete(f"/api/platform/compat/schedules/{dup_id}")
        if sched_id:
            client.delete(f"/api/platform/compat/schedules/{sched_id}")
        if cal_id:
            client.delete(f"/api/platform/compat/calendars/{cal_id}")

        async def _clean():
            for sid in (x for x in (sched_id, dup_id) if x):
                await exec_sql("DELETE FROM public.platform_calendar_events WHERE id = %s::uuid;", (sid,), fetch=False)
            if cal_id:
                await exec_sql("DELETE FROM public.platform_calendars WHERE id = %s::uuid;", (cal_id,), fetch=False)

        asyncio.run(_clean())
        app.dependency_overrides.clear()
