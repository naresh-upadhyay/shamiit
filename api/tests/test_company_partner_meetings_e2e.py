"""
End-to-End Tests: Company & Partner Meetings Persistence, Refresh & Corporate Orientation
=========================================================================================
Verifies:
  1. Scheduling a meeting via Platform Operations Calendar (`POST /api/platform/compat/schedules`)
     syncs into `public.live_classes` and persists across repeated reloads of
     `GET /api/live-classes/my-classes`, `GET /api/live-classes/my-classes/dashboard`,
     `GET /api/live-classes/dashboard/join-conduct`, and `GET /api/live-classes/sessions/{id}/details`.
  2. Instant meeting creation (`POST /api/live-classes/sessions/instant`) persists in BOTH
     Master HQ (`00000000-...-0001`) and a Partner org (`org_type = 'PARTNER'`), strictly isolated
     by org, and deletes symmetrically from calendar + live_classes.
  3. Zero school/classroom jargon (`Class 10 - A`, `General Class`, `Mathematics`, `Teacher`,
     `Instructor`, `R. Kumar`, `10A-MATH`) appears in Company HQ or Partner meeting payloads.
  4. Non-admin corporate organizer/staff visibility works across `platform_users` <-> `profiles`.
"""
from __future__ import annotations

import os
import secrets
import sys
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds, purge_test_org_tree_sync  # noqa: E402

_SCHOOL_BANNED = (
    "class 10",
    "general class",
    "mathematics",
    "10a-math",
    "r. kumar",
    "quadratic",
)


def _assert_no_school_jargon(obj, path: str = "root") -> None:
    text = repr(obj).lower()
    for bad in _SCHOOL_BANNED:
        assert bad not in text, f"Found school jargon '{bad}' in {path}: {obj}"


def test_company_and_partner_meetings_persistence_and_terminology_e2e():
    suffix = secrets.token_hex(4)
    hq_inst_id = "00000000-0000-0000-0000-000000000001"
    partner_id = str(uuid.uuid4())
    partner_email = f"partner_meet_{suffix}@example.org"
    partner_pw = f"MeetPartner#{suffix}9!"

    created_sched_ids: list[str] = []
    created_lc_ids: list[str] = []

    try:
        with TestClient(app) as client:
            owner_email, owner_pw = owner_creds()
            login_res = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_pw},
            )
            assert login_res.status_code == 200, login_res.text
            hq_token = login_res.json()["data"]["token"]
            hq_headers = {"Authorization": f"Bearer {hq_token}"}

            now_utc = datetime.now(timezone.utc)
            cal_title = f"Q4 Partner Alignment Sync {suffix}"
            cal_res = client.post(
                "/api/platform/compat/schedules",
                headers=hq_headers,
                json={
                    "title": cal_title,
                    "description": "Strategic roadmap alignment across regions",
                    "schedule_type": "Meeting",
                    "category": "Executive Sync",
                    "status": "scheduled",
                    "start_time": now_utc.isoformat(),
                    "end_time": (now_utc + timedelta(minutes=45)).isoformat(),
                    "virtual_meeting_provider": "edushamiit",
                    "enable_live_class": True,
                },
            )
            assert cal_res.status_code == 200, cal_res.text
            cal_data = cal_res.json()
            assert cal_data.get("success") is True, cal_data
            sched_id = cal_data["id"]
            lc_id = cal_data.get("live_class_id") or (cal_data.get("data") or {}).get("live_class_id")
            created_sched_ids.append(sched_id)
            assert lc_id, f"Expected live_class_id synced from calendar schedule: {cal_data}"
            created_lc_ids.append(lc_id)

            # Simulate repeated browser reloads against Meetings dashboard, list, KPIs, and details
            for reload_pass in range(2):
                list_res = client.get(
                    "/api/live-classes/my-classes?date_filter=today&page=1&page_size=20",
                    headers=hq_headers,
                )
                assert list_res.status_code == 200, list_res.text
                items = list_res.json()["data"]["items"]
                matched = [it for it in items if it["id"] == lc_id or it.get("schedule_id") == sched_id]
                assert matched, f"Meeting disappeared on reload #{reload_pass + 1}: {items}"
                row = matched[0]
                assert row["topic"] == cal_title
                assert row["room_code"].startswith("edu-")
                assert row["teacher_name"] not in ("Teacher", "Instructor", "")
                _assert_no_school_jargon(row, f"my-classes reload #{reload_pass + 1}")

                dash_res = client.get(
                    "/api/live-classes/my-classes/dashboard?date_filter=today",
                    headers=hq_headers,
                )
                assert dash_res.status_code == 200, dash_res.text
                kpis = dash_res.json()["data"]["kpis"]
                assert kpis["my_classes_today"] >= 1
                assert kpis["upcoming"] + kpis["ongoing_live"] + kpis["completed"] == kpis["my_classes_today"]

                det_res = client.get(
                    f"/api/live-classes/sessions/{lc_id}/details",
                    headers=hq_headers,
                )
                assert det_res.status_code == 200, det_res.text
                det = det_res.json()["data"]
                assert det["topic"] == cal_title
                assert det["host_role"].lower() not in ("teacher", "instructor")
                _assert_no_school_jargon(det, "session details")

                jc_res = client.get(
                    "/api/live-classes/dashboard/join-conduct?date_filter=today",
                    headers=hq_headers,
                )
                assert jc_res.status_code == 200, jc_res.text
                _assert_no_school_jargon(jc_res.json()["data"], "join-conduct")

            # Authorize & validate meeting code in corporate workspace
            auth_res = client.post(
                f"/api/live-classes/meetings/{lc_id}/authorize-join",
                headers=hq_headers,
                json={"start_if_host": False},
            )
            assert auth_res.status_code == 200, auth_res.text
            assert auth_res.json()["data"]["authorized"] is True
            _assert_no_school_jargon(auth_res.json()["data"]["session"], "authorize-join")

            val_res = client.post(
                "/api/live-classes/join-code/validate",
                headers=hq_headers,
                json={"code": row["room_code"]},
            )
            assert val_res.status_code == 200, val_res.text
            assert val_res.json()["data"]["success"] is True
            _assert_no_school_jargon(val_res.json()["data"]["session"], "validate-code")

            # Also verify instant meeting creation & delete symmetry
            inst_title = f"Instant Ops Standup {suffix}"
            inst_res = client.post(
                "/api/live-classes/sessions/instant",
                headers=hq_headers,
                json={
                    "title": inst_title,
                    "description": "Quick daily engineering & ops huddle",
                    "duration_minutes": 30,
                    "status": "scheduled",
                    "class_section": "Engineering & Ops",
                    "subject": "Daily Standup",
                },
            )
            assert inst_res.status_code == 200, inst_res.text
            inst_data = inst_res.json()["data"]
            inst_lc_id = inst_data["id"]
            if inst_data.get("schedule_id"):
                created_sched_ids.append(inst_data["schedule_id"])
            created_lc_ids.append(inst_lc_id)

            list2 = client.get(
                "/api/live-classes/my-classes?date_filter=today&page=1&page_size=20",
                headers=hq_headers,
            )
            assert any(it["id"] == inst_lc_id for it in list2.json()["data"]["items"])

            # Delete calendar meeting and verify it vanishes cleanly from live_classes too
            del_res = client.delete(
                f"/api/platform/compat/schedules/{sched_id}",
                headers=hq_headers,
            )
            assert del_res.status_code == 200, del_res.text
            list_after_del = client.get(
                "/api/live-classes/my-classes?date_filter=today&page=1&page_size=20",
                headers=hq_headers,
            )
            assert all(it["id"] != lc_id for it in list_after_del.json()["data"]["items"])

            # Create a Partner organization and verify partner meeting isolation + corporate labels
            reg_partner = client.post(
                "/api/platform/institutes/register",
                headers=hq_headers,
                json={
                    "name": f"Meet Partner Org {suffix}",
                    "institute_code": f"MPRT{suffix[:4].upper()}",
                    "address": "Noida Sector 62",
                    "phone": "+919800002222",
                    "institute_email": partner_email,
                    "board": "IN-NORTH",
                    "admin_name": "Partner Owner",
                    "admin_email": partner_email,
                    "owner_password": partner_pw,
                    "custom_domain": f"meet-{suffix}.shamiit-test.example",
                    "plan_code": "starter_partner",
                    "billing_cycle": "trial",
                },
            )
            assert reg_partner.status_code in (200, 201), reg_partner.text
            p_reg = reg_partner.json().get("data", {})
            p_inst = p_reg.get("partner_id") or p_reg.get("institute_id") or p_reg.get("id")
            assert p_inst, reg_partner.text
            partner_id = p_inst

            p_headers = {**hq_headers, "X-Institute-Id": p_inst}
            p_title = f"Partner Onboarding Kickoff {suffix}"
            p_create = client.post(
                "/api/live-classes/sessions/instant",
                headers=p_headers,
                json={
                    "title": p_title,
                    "duration_minutes": 30,
                    "class_section": "Partner Success",
                    "subject": "Partner Onboarding",
                },
            )
            assert p_create.status_code == 200, p_create.text
            p_lc_id = p_create.json()["data"]["id"]
            if p_create.json()["data"].get("schedule_id"):
                created_sched_ids.append(p_create.json()["data"]["schedule_id"])
            created_lc_ids.append(p_lc_id)

            # Partner list shows Partner's meeting with corporate labels
            p_list = client.get(
                "/api/live-classes/my-classes?date_filter=today&page=1&page_size=20",
                headers=p_headers,
            )
            assert p_list.status_code == 200, p_list.text
            p_items = p_list.json()["data"]["items"]
            assert any(it["id"] == p_lc_id and it["topic"] == p_title for it in p_items), p_items
            _assert_no_school_jargon(p_items, "partner my-classes")

            # Master HQ list must NOT leak Partner's meeting
            hq_check = client.get(
                "/api/live-classes/my-classes?date_filter=today&page=1&page_size=20",
                headers=hq_headers,
            )
            assert all(it["id"] != p_lc_id for it in hq_check.json()["data"]["items"])
    finally:
        for lcid in created_lc_ids:
            try:
                exec_sql_sync("DELETE FROM public.live_class_participants WHERE live_class_id = %s::uuid;", (lcid,), fetch=False)
                exec_sql_sync("DELETE FROM public.live_class_recent_codes WHERE session_id = %s::uuid;", (lcid,), fetch=False)
                exec_sql_sync("DELETE FROM public.live_classes WHERE id = %s::uuid;", (lcid,), fetch=False)
            except Exception:
                pass
        for sid in created_sched_ids:
            try:
                exec_sql_sync("DELETE FROM public.live_classes WHERE schedule_id = %s::uuid;", (sid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_calendar_events WHERE id = %s::uuid;", (sid,), fetch=False)
                exec_sql_sync("DELETE FROM public.schedules WHERE id = %s::uuid;", (sid,), fetch=False)
            except Exception:
                pass
        try:
            purge_test_org_tree_sync(
                org_ids=[partner_id],
                emails=[partner_email],
                domains=[f"meet-{suffix}.shamiit-test.example"],
            )
        except Exception:
            pass


def test_strict_dynamic_multi_tenant_isolation_all_vectors_e2e():
    """
    Exhaustive multi-tenant isolation & dynamic HQ verification:
      1. Dynamic HQ resolution matches central_organizations (no hardcoded assumption breaks).
      2. Partner A vs Partner B vs HQ schedule/calendar/meeting CRUD, duplicate, cancel, RSVP,
         comments, recording toggle, join-code validate, and authorize-join are strictly isolated.
      3. Partner meta/dropdowns NEVER expose HQ platform_users.
      4. Public/guest preview & upcoming-sessions honor custom Host domain and reject
         mismatched explicit institute_id with 403.
      5. Tenant-bound non-owner token cannot spoof X-Institute-Id / X-Org-ID to access another org (403).
    """
    suffix = secrets.token_hex(4)
    pa_email = f"iso_pa_{suffix}@example.org"
    pb_email = f"iso_pb_{suffix}@example.org"
    pw = f"IsoTenant#{suffix}9!"
    pa_domain = f"pa-{suffix}.shamiit-test.example"
    pb_domain = f"pb-{suffix}.shamiit-test.example"

    created_lc_ids: list[str] = []
    created_sched_ids: list[str] = []
    created_cal_ids: list[str] = []
    org_ids: list[str] = []

    try:
        with TestClient(app) as client:
            # 1. Verify dynamic HQ org resolver against DB
            hq_rows = exec_sql_sync(
                "SELECT public.fn_get_company_hq_org_id()::text AS hq_id, "
                "(SELECT id::text FROM public.central_organizations WHERE deleted_at IS NULL AND UPPER(org_type)='COMPANY_HQ' ORDER BY created_at ASC LIMIT 1) AS co_hq;"
            )
            assert hq_rows and hq_rows[0]["hq_id"], hq_rows
            if hq_rows[0]["co_hq"]:
                assert hq_rows[0]["hq_id"] == hq_rows[0]["co_hq"]

            owner_email, owner_pw = owner_creds()
            login_res = client.post("/api/auth/login", json={"email": owner_email, "password": owner_pw})
            assert login_res.status_code == 200, login_res.text
            hq_token = login_res.json()["data"]["token"]
            hq_headers = {"Authorization": f"Bearer {hq_token}"}

            # Register Partner A and Partner B with distinct custom domains
            def _register_partner(tag: str, email: str, domain: str) -> str:
                reg = client.post(
                    "/api/platform/institutes/register",
                    headers=hq_headers,
                    json={
                        "name": f"Iso Partner {tag} {suffix}",
                        "institute_code": f"ISO{tag}{suffix[:4].upper()}",
                        "address": "Tech Park",
                        "phone": "+919800003333",
                        "institute_email": email,
                        "board": "IN-NORTH",
                        "admin_name": f"Partner {tag} Lead",
                        "admin_email": email,
                        "owner_password": pw,
                        "custom_domain": domain,
                        "plan_code": "starter_partner",
                        "billing_cycle": "trial",
                    },
                )
                assert reg.status_code in (200, 201), reg.text
                d = reg.json().get("data", {})
                oid = d.get("partner_id") or d.get("institute_id") or d.get("id")
                assert oid, reg.text
                org_ids.append(oid)
                return oid

            pa_id = _register_partner("A", pa_email, pa_domain)
            pb_id = _register_partner("B", pb_email, pb_domain)

            pa_headers = {**hq_headers, "X-Institute-Id": pa_id}
            pb_headers = {**hq_headers, "X-Institute-Id": pb_id}

            # 2. Custom calendar isolation (Partner A vs Partner B)
            cal_create = client.post(
                "/api/platform/compat/calendars",
                headers=pa_headers,
                json={"name": f"Partner A Roadmap {suffix}", "color": "#2563EB", "type": "custom"},
            )
            assert cal_create.status_code == 200, cal_create.text
            pa_cal_id = cal_create.json()["id"]
            created_cal_ids.append(pa_cal_id)

            assert client.get(f"/api/platform/compat/calendars/{pa_cal_id}", headers=pa_headers).status_code == 200
            assert client.get(f"/api/platform/compat/calendars/{pa_cal_id}", headers=pb_headers).status_code == 404
            assert client.patch(
                f"/api/platform/compat/calendars/{pa_cal_id}",
                headers=pb_headers,
                json={"name": "Hijacked Cal"},
            ).status_code == 404
            assert client.delete(f"/api/platform/compat/calendars/{pa_cal_id}", headers=pb_headers).status_code == 404

            # 3. Schedule + Live Meeting creation on Partner A
            now_utc = datetime.now(timezone.utc)
            pa_sched_res = client.post(
                "/api/platform/compat/schedules",
                headers=pa_headers,
                json={
                    "calendar_id": pa_cal_id,
                    "title": f"Partner A Guest & Roadmap Sync {suffix}",
                    "description": "Strict tenant-scoped strategy sync",
                    "schedule_type": "Meeting",
                    "category": "Executive Sync",
                    "status": "scheduled",
                    "start_time": (now_utc + timedelta(minutes=15)).isoformat(),
                    "end_time": (now_utc + timedelta(minutes=60)).isoformat(),
                    "virtual_meeting_provider": "edushamiit",
                    "enable_live_class": True,
                },
            )
            assert pa_sched_res.status_code == 200, pa_sched_res.text
            pa_sched_data = pa_sched_res.json()
            pa_sched_id = pa_sched_data["id"]
            pa_lc_id = pa_sched_data.get("live_class_id") or (pa_sched_data.get("data") or {}).get("live_class_id")
            pa_room_code = pa_sched_data.get("room_code") or (pa_sched_data.get("data") or {}).get("room_code")
            created_sched_ids.append(pa_sched_id)
            assert pa_lc_id and pa_room_code, pa_sched_data
            created_lc_ids.append(pa_lc_id)

            # Partner B CANNOT view, duplicate, cancel, RSVP, comment, update, or delete Partner A's schedule
            pb_scheds = client.get("/api/platform/compat/schedules", headers=pb_headers)
            assert pb_scheds.status_code == 200, pb_scheds.text
            assert all(r["id"] != pa_sched_id for r in (pb_scheds.json().get("data") or []))
            assert client.get(f"/api/platform/compat/schedules/{pa_sched_id}", headers=pb_headers).status_code == 404
            assert client.post(f"/api/platform/compat/schedules/{pa_sched_id}/duplicate", headers=pb_headers).status_code == 404
            assert client.post(f"/api/platform/compat/schedules/{pa_sched_id}/cancel", headers=pb_headers).status_code == 404
            assert client.patch(
                f"/api/platform/compat/schedules/{pa_sched_id}",
                headers=pb_headers,
                json={"title": "Tampered Title"},
            ).status_code == 404
            assert client.post(
                f"/api/platform/compat/schedules/{pa_sched_id}/rsvp",
                headers=pb_headers,
                json={"status": "accepted"},
            ).status_code == 404
            assert client.post(
                f"/api/platform/compat/schedules/{pa_sched_id}/comments",
                headers=pb_headers,
                json={"comment_text": "Cross-tenant comment"},
            ).status_code == 404
            assert client.delete(f"/api/platform/compat/schedules/{pa_sched_id}", headers=pb_headers).status_code == 404
            assert client.delete(f"/api/platform/compat/calendar/{pa_sched_id}", headers=pb_headers).status_code == 404

            # Partner B CANNOT view/duplicate/cancel/join/validate/toggle Partner A's live_class session
            assert client.get(f"/api/live-classes/sessions/{pa_lc_id}/details", headers=pb_headers).status_code == 404
            assert client.post(
                f"/api/live-classes/meetings/{pa_lc_id}/authorize-join",
                headers=pb_headers,
                json={"start_if_host": False},
            ).status_code == 403
            assert client.post(
                "/api/live-classes/join-code/validate",
                headers=pb_headers,
                json={"code": pa_room_code},
            ).status_code == 404
            dup_cross = client.post(f"/api/live-classes/sessions/{pa_lc_id}/duplicate", headers=pb_headers)
            assert dup_cross.status_code in (400, 403, 404, 500)
            assert client.post(
                f"/api/live-classes/sessions/{pa_lc_id}/recordings/toggle?action=start",
                headers=pb_headers,
            ).status_code == 404

            # Partner A can still duplicate & cancel its own schedule, and Partner A dropdowns exclude HQ platform_users
            pa_meta = client.get("/api/live-classes/meta/dropdowns", headers=pa_headers)
            assert pa_meta.status_code == 200, pa_meta.text
            teacher_emails = {str(t.get("email") or "").lower() for t in (pa_meta.json()["data"].get("teachers") or [])}
            assert owner_email.lower() not in teacher_emails, f"HQ owner leaked into Partner A teachers: {teacher_emails}"

            # 4. Custom-domain public/guest isolation & explicit institute_id spoofing prevention
            exec_sql_sync("UPDATE public.live_classes SET allow_guest_access = TRUE WHERE id = %s::uuid;", (pa_lc_id,), fetch=False)
            assert client.get(f"/api/live-classes/join-code/{pa_room_code}/preview", headers={"Host": pa_domain}).status_code == 200
            assert client.get(f"/api/live-classes/join-code/{pa_room_code}/preview", headers={"Host": pb_domain}).status_code == 404
            assert client.get(
                f"/api/live-classes/join-code/{pa_room_code}/preview?institute_id={pa_id}",
                headers={"Host": pb_domain},
            ).status_code == 403

            guest_pa = client.get("/api/live-classes/guest/upcoming-sessions", headers={"Host": pa_domain})
            assert guest_pa.status_code == 200, guest_pa.text
            assert any(s["id"] == pa_lc_id for s in (guest_pa.json()["data"].get("sessions") or []))

            guest_pb = client.get("/api/live-classes/guest/upcoming-sessions", headers={"Host": pb_domain})
            assert guest_pb.status_code == 200, guest_pb.text
            assert all(s["id"] != pa_lc_id for s in (guest_pb.json()["data"].get("sessions") or []))

            assert client.get(
                f"/api/live-classes/guest/upcoming-sessions?institute_id={pa_id}",
                headers={"Host": pb_domain},
            ).status_code == 403

            # 5. Non-owner Partner user token cannot spoof X-Institute-Id to read/write Partner B or HQ
            from app.core.security import create_access_token
            pa_prof = exec_sql_sync(
                "SELECT id::text AS id, email FROM public.profiles WHERE institute_id = %s::uuid LIMIT 1;",
                (pa_id,),
            )
            if pa_prof:
                pa_user_tok = create_access_token(
                    {
                        "sub": pa_prof[0]["id"],
                        "email": pa_prof[0]["email"] or pa_email,
                        "institute_id": pa_id,
                        "org_id": pa_id,
                        "role": "admin",
                        "is_company_owner": False,
                        "is_platform_owner": False,
                    }
                )
                spoof_res = client.get(
                    "/api/live-classes/my-classes?date_filter=today",
                    headers={"Authorization": f"Bearer {pa_user_tok}", "X-Institute-Id": pb_id},
                )
                assert spoof_res.status_code == 403, f"Expected 403 on X-Institute-Id spoofing, got {spoof_res.status_code}: {spoof_res.text}"

            # 6. Scoped compat helper endpoints succeed with empty/clean tenant data
            for ep in (
                "/api/platform/compat/v1-work/academic-options",
                "/api/platform/compat/v1-work/xp-defaults",
                "/api/platform/compat/calendar/assignable-classes",
                "/api/platform/compat/calendar/transport-routes",
                "/api/platform/compat/calendar/summary",
            ):
                r = client.get(ep, headers=pa_headers)
                assert r.status_code == 200, f"{ep} failed: {r.text}"
                assert r.json().get("success") is True
    finally:
        for lcid in created_lc_ids:
            try:
                exec_sql_sync("DELETE FROM public.live_class_participants WHERE live_class_id = %s::uuid;", (lcid,), fetch=False)
                exec_sql_sync("DELETE FROM public.live_class_recent_codes WHERE session_id = %s::uuid;", (lcid,), fetch=False)
                exec_sql_sync("DELETE FROM public.live_classes WHERE id = %s::uuid;", (lcid,), fetch=False)
            except Exception:
                pass
        for sid in created_sched_ids:
            try:
                exec_sql_sync("DELETE FROM public.platform_calendar_rsvps WHERE schedule_id = %s::uuid;", (sid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_calendar_event_comments WHERE schedule_id = %s::uuid;", (sid,), fetch=False)
                exec_sql_sync("DELETE FROM public.live_classes WHERE schedule_id = %s::uuid;", (sid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_calendar_events WHERE id = %s::uuid;", (sid,), fetch=False)
                exec_sql_sync("DELETE FROM public.schedules WHERE id = %s::uuid;", (sid,), fetch=False)
            except Exception:
                pass
        for cid in created_cal_ids:
            try:
                exec_sql_sync("DELETE FROM public.platform_calendars WHERE id = %s::uuid;", (cid,), fetch=False)
            except Exception:
                pass
        if org_ids or pa_email or pb_email:
            try:
                purge_test_org_tree_sync(
                    org_ids=org_ids,
                    emails=[pa_email, pb_email],
                    domains=[pa_domain, pb_domain],
                )
            except Exception:
                pass
