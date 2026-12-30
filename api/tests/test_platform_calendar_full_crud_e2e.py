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


def test_master_calendar_recurrence_lookups_conflicts_export_history():
    async def _load():
        users = await exec_sql(
            "SELECT id, email, full_name FROM public.platform_users WHERE deleted_at IS NULL AND lower(status)='active' ORDER BY created_at ASC LIMIT 1;"
        )
        insts = await exec_sql("SELECT id FROM public.institutes WHERE deleted_at IS NULL LIMIT 1;")
        res_rows = await exec_sql("SELECT id::text FROM public.calendar_resources WHERE is_active = TRUE LIMIT 1;")
        return users, insts, res_rows

    users, insts, res_rows = asyncio.run(_load())
    assert users and insts
    hq_id = str(insts[0]["id"])
    u1 = users[0]

    actor1 = {
        "id": str(u1["id"]),
        "email": u1["email"],
        "full_name": u1["full_name"] or "Platform Owner",
        "is_platform_user": True,
        "is_platform_owner": True,
        "all_institutes_scope": True,
        "permissions": ["*"],
        "roles": [{"name": "platform_owner"}],
        "institute_id": hq_id,
        "org_id": hq_id,
    }

    app.dependency_overrides[get_platform_user] = lambda: actor1
    client = TestClient(app)

    created_sched_ids = []
    created_cal_id = None
    created_res_id = None
    try:
        # 1. Master-centric lookups (zero school terms)
        for path in (
            "/api/platform/compat/lookups/code/CALENDAR_CATEGORY",
            "/api/platform/compat/lookups/code/CALENDAR_EVENT_TYPE",
            "/api/platform/compat/calendar/categories",
        ):
            r = client.get(path)
            assert r.status_code == 200 and r.json().get("success"), f"Lookup failed: {path}"
            items = r.json().get("data") or r.json().get("values") or []
            assert len(items) >= 8
            labels_lower = [str(x.get("value_name") or x.get("label") or x.get("name") or "").lower() for x in items]
            codes_lower = [str(x.get("value_code") or x.get("code") or "").lower() for x in items]
            for forbidden in ("examination", "trip (transport)", "sports"):
                assert forbidden not in labels_lower, f"School lookup leaked into Master {path}: {forbidden}"
            for forbidden_code in ("examination", "class", "sports", "trip"):
                assert forbidden_code not in codes_lower, f"School code leaked into Master {path}: {forbidden_code}"
            assert any("operations" in l or "release" in l or "maintenance" in l for l in labels_lower)

        cal_types_r = client.get("/api/platform/compat/lookups/code/CALENDAR_TYPE")
        assert cal_types_r.status_code == 200 and cal_types_r.json().get("success")
        cal_codes = [str(x.get("value_code") or x.get("code") or "").lower() for x in (cal_types_r.json().get("values") or [])]
        assert "operations" in cal_codes and "release" not in ["academic"]
        assert "academic" not in cal_codes and "transport" not in cal_codes

        c_cr = client.post(
            "/api/platform/compat/calendars",
            json={"name": "__e2e_master_rec_cal__", "color": "#0D9488", "type": "operations"},
        )
        assert c_cr.status_code == 200 and c_cr.json().get("success")
        created_cal_id = c_cr.json()["id"]

        if res_rows:
            res_id = str(res_rows[0]["id"])
        else:
            rr = client.post(
                "/api/platform/compat/calendar/resources",
                json={"name": "__e2e_master_warroom__", "type": "meeting_room", "capacity": 10},
            )
            assert rr.status_code == 200 and rr.json().get("success")
            res_id = rr.json()["data"]["id"]
            created_res_id = res_id

        # 2. Daily after 3 occurrences + scoped edits/deletes + monthly Feb clamp + weekly MO/FR
        cr1 = client.post(
            "/api/platform/compat/schedules",
            json={
                "calendar_id": created_cal_id,
                "title": "__e2e_master_daily3__",
                "schedule_type": "Executive Meeting",
                "start_time": "2027-02-01T10:00:00+05:30",
                "end_time": "2027-02-01T11:00:00+05:30",
                "timezone": "Asia/Kolkata",
                "resources": [{"resource_id": res_id}],
                "is_recurring": True,
                "recurrence": {"frequency": "daily", "interval": 1, "end_type": "after_count", "end_count": 3},
            },
        )
        assert cr1.status_code == 200 and cr1.json().get("success")
        s1 = str(cr1.json()["id"])
        created_sched_ids.append(s1)

        lst = client.get(
            "/api/platform/compat/schedules",
            params={"calendar_id": created_cal_id, "start_date": "2027-01-31T00:00:00Z", "end_date": "2027-02-10T23:59:59Z"},
        ).json()["data"]
        assert len([x for x in lst if x.get("title") == "__e2e_master_daily3__"]) == 3

        v_id = f"{s1}_inst_2027-02-02"
        assert client.get(f"/api/platform/compat/schedules/{v_id}").json()["data"]["original_instance_date"] == "2027-02-02"
        assert client.post(f"/api/platform/compat/schedules/{v_id}/rsvp", json={"status": "accepted"}).status_code == 200

        ov = client.patch(
            f"/api/platform/compat/schedules/{v_id}?recurrence_scope=this_event&target_instance_date=2027-02-02",
            json={
                "calendar_id": created_cal_id,
                "title": "__e2e_master_daily3_OV__",
                "schedule_type": "Platform Operations",
                "start_time": "2027-02-02T14:00:00+05:30",
                "end_time": "2027-02-02T15:00:00+05:30",
                "timezone": "Asia/Kolkata",
            },
        )
        assert ov.status_code == 200 and ov.json().get("success")
        if ov.json().get("id") and str(ov.json()["id"]) != s1:
            created_sched_ids.append(str(ov.json()["id"]))

        assert client.delete(f"/api/platform/compat/schedules/{s1}_inst_2027-02-03?recurrence_scope=this_event&target_instance_date=2027-02-03").json()["success"]

        lst2 = client.get(
            "/api/platform/compat/schedules",
            params={"calendar_id": created_cal_id, "start_date": "2027-01-31T00:00:00Z", "end_date": "2027-02-10T23:59:59Z"},
        ).json()["data"]
        assert len(lst2) == 2

        # Conflict & force_override
        conf = client.post(
            "/api/platform/compat/schedules",
            json={
                "calendar_id": created_cal_id,
                "title": "__e2e_master_conflict__",
                "schedule_type": "Cloud Release / Rollout",
                "start_time": "2027-02-01T10:15:00+05:30",
                "end_time": "2027-02-01T10:45:00+05:30",
                "timezone": "Asia/Kolkata",
                "resources": [{"resource_id": res_id}],
            },
        )
        assert conf.status_code == 200 and conf.json().get("code") == "SCHEDULE_CONFLICT"

        conf_ok = client.post(
            "/api/platform/compat/schedules",
            json={
                "calendar_id": created_cal_id,
                "title": "__e2e_master_conflict_ok__",
                "schedule_type": "Cloud Release / Rollout",
                "start_time": "2027-02-01T10:15:00+05:30",
                "end_time": "2027-02-01T10:45:00+05:30",
                "timezone": "Asia/Kolkata",
                "resources": [{"resource_id": res_id}],
                "force_override": True,
            },
        )
        assert conf_ok.status_code == 200 and conf_ok.json().get("success")
        created_sched_ids.append(str(conf_ok.json()["id"]))

        avail = client.get("/api/platform/compat/calendar/availability", params={"target_date": "2027-02-01", "resource_ids": res_id})
        assert avail.status_code == 200 and len(avail.json().get("busy_slots") or []) >= 1

        hist = client.get(f"/api/platform/compat/schedules/{s1}/history")
        assert hist.status_code == 200 and len(hist.json().get("data") or []) >= 1

        ics_r = client.get("/api/platform/compat/calendar/export", params={"format": "ics", "calendar_id": created_cal_id})
        assert ics_r.status_code == 200 and "BEGIN:VCALENDAR" in ics_r.text and "RRULE:FREQ=DAILY" in ics_r.text

        csv_r = client.get("/api/platform/compat/calendar/export", params={"format": "csv", "calendar_id": created_cal_id})
        assert csv_r.status_code == 200 and "__e2e_master_daily3__" in csv_r.text
    finally:
        for sid in reversed(created_sched_ids):
            client.delete(f"/api/platform/compat/schedules/{sid}?recurrence_scope=entire_series")
        if created_cal_id:
            client.delete(f"/api/platform/compat/calendars/{created_cal_id}")

        async def _clean():
            for sid in created_sched_ids:
                await exec_sql(
                    "DELETE FROM public.platform_calendar_events WHERE id = %s::uuid OR recurring_parent_id = %s::uuid;",
                    (sid, sid),
                    fetch=False,
                )
            if created_cal_id:
                await exec_sql("DELETE FROM public.platform_calendars WHERE id = %s::uuid;", (created_cal_id,), fetch=False)
            if created_res_id:
                await exec_sql("DELETE FROM public.calendar_resources WHERE id = %s::uuid;", (created_res_id,), fetch=False)

        asyncio.run(_clean())
        app.dependency_overrides.clear()
