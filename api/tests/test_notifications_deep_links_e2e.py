"""
Master Notification System & Deep-Link E2E Suite
================================================
Verifies database triggers (072), SPs, shared notification_hub emitters,
broadcast per-user read receipts, Website CMS urgent lead notifications,
Platform Inbox endpoints, Admin System Alerts (personal + system), and
Shared /notifications endpoints with deep-link action_url resolution.
"""
from __future__ import annotations

import json
import os
import uuid
from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"
from app.main import app  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _owner_headers(client: TestClient) -> tuple[dict, str]:
    em, pw = owner_creds()
    r = client.post("/api/auth/login", json={"email": em, "password": pw})
    assert r.status_code == 200, r.text
    data = r.json()["data"]
    return {"Authorization": f"Bearer {data['access_token']}"}, str(data["user"]["id"])


def test_action_url_resolution_matrix_in_db():
    cases = [
        ("work_item", "admin", "/admin/work?item_id="),
        ("platform_work_item", "platform", "/platform/work/board?item_id="),
        ("schedule", "admin", "/admin/calendar?event_id="),
        ("platform_calendar_event", "platform", "/platform/calendar?event_id="),
        ("direct_message", "admin", "/admin/messaging?chat_id="),
        ("platform_message_thread", "platform", "/platform/messages?chat_id="),
        ("leave_application", "admin", "/admin/attendance?tab=2&leave_id="),
        ("document_approval", "admin", "/admin/documents?doc_id="),
        ("space_booking", "admin", "/admin/space-booking?booking_id="),
        ("it_support_ticket", "platform", "/platform/tickets?ticket_id="),
        ("contact_query", "platform", "/platform/contact-queries?query_id="),
    ]
    for ref_type, scope, expected_prefix in cases:
        uid = str(uuid.uuid4())
        rows = exec_sql_sync(
            "SELECT public.fn_resolve_notification_action_url(%s, %s::UUID, %s, 'General', %s, '{}'::JSONB) AS url;",
            (ref_type, uid, ref_type, scope),
        )
        assert rows and rows[0]["url"].startswith(expected_prefix), (ref_type, rows)
        assert uid in rows[0]["url"], (ref_type, rows)


def test_platform_work_calendar_message_triggers_and_inbox_e2e():
    from app.platform.auth import _mint_platform_jwt

    with TestClient(app) as client:
        admin_hdrs, admin_uid = _owner_headers(client)
        tag = uuid.uuid4().hex[:8]
        created_work_ids = []
        created_cal_ids = []
        created_notif_ids = []
        created_sessions = []
        second_user_id = None

        try:
            # Resolve real platform_user for Platform Workspace triggers & /platform/notifications/inbox
            p_rows = exec_sql_sync(
                "SELECT id::text, email FROM public.platform_users WHERE status = 'active' ORDER BY is_platform_owner DESC LIMIT 1;",
            )
            assert p_rows, "Expected at least one active platform_user"
            plat_uid = p_rows[0]["id"]
            plat_email = p_rows[0]["email"]
            jti = str(uuid.uuid4())
            created_sessions.append(jti)
            exec_sql_sync(
                """
                INSERT INTO public.platform_admin_sessions (platform_user_id, token_jti, ip_address, device_name, browser_name, expires_at)
                VALUES (%s::uuid, %s, '127.0.0.1', 'Pytest', 'TestClient', NOW() + INTERVAL '1 hour');
                """,
                (plat_uid, jti),
                fetch=False,
            )
            plat_tok, _ = _mint_platform_jwt(
                plat_uid,
                plat_email,
                jti,
                [{"is_system_owner": True}],
                mfa_pending=False,
            )
            hdrs = {"Authorization": f"Bearer {plat_tok}"}

            # Find or create a second platform_user to verify personal assignment trigger & broadcast receipt isolation
            u_rows = exec_sql_sync(
                "SELECT id::text FROM public.platform_users WHERE id <> %s::uuid LIMIT 1;",
                (plat_uid,),
            )
            if u_rows:
                target_uid = u_rows[0]["id"]
            else:
                target_uid = str(uuid.uuid4())
                second_user_id = target_uid
                exec_sql_sync(
                    """
                    INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at)
                    VALUES (%s::uuid, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated', 'authenticated', %s, '', NOW(), NOW(), NOW())
                    ON CONFLICT (id) DO NOTHING;
                    """,
                    (target_uid, f"notif_test_{tag}@shamiit.com"),
                    fetch=False,
                )
                exec_sql_sync(
                    """
                    INSERT INTO public.platform_users (id, email, full_name, status, is_platform_owner)
                    VALUES (%s::uuid, %s, 'Notif Assignee', 'active', FALSE);
                    """,
                    (target_uid, f"notif_test_{tag}@shamiit.com"),
                    fetch=False,
                )

            # 1. Platform Work Item assignment trigger -> plat_uid receives inbox alert pointing to /platform/work/board?item_id=...
            w_rows = exec_sql_sync(
                """
                INSERT INTO public.platform_work_items (item_code, title, description, status, priority, assignee_id, reporter_id)
                VALUES (%s, %s, 'Test E2E work trigger', 'todo', 'urgent', %s::uuid, %s::uuid)
                RETURNING id::text;
                """,
                (f"E2E-{tag[:6].upper()}", f"E2E Work Trigger {tag}", plat_uid, target_uid),
            )
            wid = w_rows[0]["id"]
            created_work_ids.append(wid)

            # 2. Platform Calendar Event trigger -> plat_uid receives /platform/calendar?event_id=...
            now_dt = datetime.now(timezone.utc) + timedelta(days=1)
            c_rows = exec_sql_sync(
                """
                INSERT INTO public.platform_calendar_events (title, start_at, end_at, organizer_id)
                VALUES (%s, %s, %s, %s::uuid)
                RETURNING id::text;
                """,
                (
                    f"E2E Calendar Trigger {tag}",
                    now_dt,
                    now_dt + timedelta(hours=1),
                    target_uid,
                ),
            )
            cid = c_rows[0]["id"]
            created_cal_ids.append(cid)

            # 3. Direct Broadcast notification (user_id IS NULL, portal_scope='platform') to verify per-user read receipts
            b_rows = exec_sql_sync(
                """
                SELECT public.fn_emit_notification(
                    NULL, NULL, %s, 'Broadcast test body', 'announcement', 'Announcement', 'high',
                    NULL, 'platform_announcement', '/platform/announcements', 'platform',
                    NULL, 'System', NULL, '{}'::jsonb, %s
                ) AS id;
                """,
                (f"E2E Broadcast {tag}", f"e2e_bcast_{tag}"),
            )
            bid = str(b_rows[0]["id"])
            created_notif_ids.append(bid)

            # Check /api/platform/notifications/inbox returns work item + calendar event + broadcast with resolved action_url
            inbox = client.get(
                "/api/platform/notifications/inbox",
                headers=hdrs,
                params={"page": 1, "page_size": 50},
            )
            assert inbox.status_code == 200, inbox.text
            alerts = inbox.json()["data"]["alerts"]
            by_title = {a["title"]: a for a in alerts}

            work_hits = [a for a in alerts if str(a.get("reference_id")) == wid]
            assert work_hits, f"Expected work trigger notification for {wid} in {alerts}"
            assert work_hits[0]["action_url"] == f"/platform/work/board?item_id={wid}"
            created_notif_ids.append(work_hits[0]["id"])

            cal_hits = [a for a in alerts if str(a.get("reference_id")) == cid]
            assert cal_hits, f"Expected calendar trigger notification for {cid} in {alerts}"
            assert cal_hits[0]["action_url"] == f"/platform/calendar?event_id={cid}"
            created_notif_ids.append(cal_hits[0]["id"])

            bcast_title = f"E2E Broadcast {tag}"
            assert bcast_title in by_title
            assert by_title[bcast_title]["action_url"] == "/platform/announcements"
            assert by_title[bcast_title]["is_read"] is False

            # Mark broadcast read via API -> must create notification_read_receipts row for plat_uid WITHOUT mutating n.is_read
            mk = client.put(
                f"/api/platform/notifications/inbox/{bid}",
                headers=hdrs,
                json={"is_read": True},
            )
            assert mk.status_code == 200, mk.text
            rec_rows = exec_sql_sync(
                "SELECT is_read FROM public.notification_read_receipts WHERE notification_id = %s::uuid AND user_id = %s::uuid;",
                (bid, plat_uid),
            )
            assert rec_rows and rec_rows[0]["is_read"] is True

            # Verify other user still sees broadcast as unread!
            other_check = exec_sql_sync(
                "SELECT COALESCE((SELECT is_read FROM public.notification_read_receipts WHERE notification_id = %s::uuid AND user_id = %s::uuid), FALSE) AS r;",
                (bid, target_uid),
            )
            assert other_check[0]["r"] is False

            # Bulk mark-read + dismiss broadcast
            bk = client.post(
                "/api/platform/notifications/inbox/bulk-update",
                headers=hdrs,
                json={"ids": [work_hits[0]["id"], cal_hits[0]["id"]], "action": "resolve"},
            )
            assert bk.status_code == 200, bk.text

            dl = client.delete(f"/api/platform/notifications/inbox/{bid}", headers=hdrs)
            assert dl.status_code == 200, dl.text
            inbox2 = client.get(
                "/api/platform/notifications/inbox",
                headers=hdrs,
                params={"page": 1, "page_size": 50},
            )
            titles2 = {a["title"] for a in inbox2.json()["data"]["alerts"]}
            assert bcast_title not in titles2

            # 4. Also verify Admin /api/admin/system-alerts returns personal work notification for profiles user + /read-all works
            an_rows = exec_sql_sync(
                """
                SELECT public.fn_emit_notification(
                    NULL, %s::uuid, %s, 'Admin personal approval task', 'work_approval', 'Work', 'high',
                    %s::uuid, 'work_item', NULL, 'admin',
                    NULL, 'System', NULL, '{}'::jsonb, NULL
                ) AS id;
                """,
                (admin_uid, f"Admin Personal Approval {tag}", str(uuid.uuid4())),
            )
            an_id = str(an_rows[0]["id"])
            created_notif_ids.append(an_id)

            adm = client.get("/api/admin/system-alerts", headers=admin_hdrs, params={"page": 1, "page_size": 50})
            assert adm.status_code == 200, adm.text
            adm_alerts = adm.json()["data"]["alerts"]
            matched_adm = [a for a in adm_alerts if a["id"] == an_id]
            assert matched_adm, "Expected personal work approval notification in /api/admin/system-alerts"
            assert matched_adm[0]["action_url"].startswith("/admin/work?item_id=")

            ra = client.post("/api/admin/system-alerts/read-all", headers=admin_hdrs)
            assert ra.status_code == 200, ra.text
        finally:
            for jt in created_sessions:
                exec_sql_sync("DELETE FROM public.platform_admin_sessions WHERE token_jti = %s;", (jt,), fetch=False)
            for nid in created_notif_ids:
                exec_sql_sync("DELETE FROM public.notification_read_receipts WHERE notification_id = %s::uuid;", (nid,), fetch=False)
                exec_sql_sync("DELETE FROM public.notifications WHERE id = %s::uuid;", (nid,), fetch=False)
            for wid in created_work_ids:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (wid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_work_items WHERE id = %s::uuid;", (wid,), fetch=False)
            for cid in created_cal_ids:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (cid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_calendar_events WHERE id = %s::uuid;", (cid,), fetch=False)
            if second_user_id:
                exec_sql_sync("DELETE FROM public.platform_users WHERE id = %s::uuid;", (second_user_id,), fetch=False)
                exec_sql_sync("DELETE FROM auth.users WHERE id = %s::uuid;", (second_user_id,), fetch=False)


def test_website_cms_lead_notification_emission():
    with TestClient(app) as client:
        hdrs, _ = _owner_headers(client)
        tag = uuid.uuid4().hex[:8]
        email = f"cms_notif_{tag}@example.com"
        proj_id = None
        wid = None
        try:
            r = client.post(
                "/api/public/website/project-enquiry",
                json={
                    "full_name": f"CMS Lead {tag}",
                    "email": email,
                    "project_type": "Enterprise ERP",
                    "project_details": "Testing automatic platform work item and notification deep link.",
                },
            )
            assert r.status_code == 200, r.text
            pdata = r.json()["data"]
            proj_id = pdata.get("id")
            wid = pdata.get("work_item_id")

            inbox = client.get("/api/platform/notifications/inbox", headers=hdrs, params={"page": 1, "page_size": 30})
            assert inbox.status_code == 200, inbox.text
            alerts = inbox.json()["data"]["alerts"]
            matched = [a for a in alerts if pdata["reference_number"] in a["title"]]
            assert matched, f"Expected project enquiry notification for {pdata['reference_number']}"
            assert "/platform/" in (matched[0].get("action_url") or "")
        finally:
            if wid:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (wid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_work_items WHERE id = %s::uuid;", (wid,), fetch=False)
            if proj_id:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (proj_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.website_project_enquiries WHERE id = %s::uuid;", (proj_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.notifications WHERE dedupe_key LIKE %s;", (f"cms_proj:%",), fetch=False)


def test_reminder_worker_idempotent_dedupe_e2e():
    import asyncio
    from app.services.reminder_worker import run_reminder_cycle_once
    from app.services.notification_hub import resolve_action_url

    assert resolve_action_url("hr_policy", str(uuid.uuid4()), portal_scope="admin").startswith("/admin/hr/policies?policy_id=")
    assert resolve_action_url("it_support_ticket", str(uuid.uuid4()), portal_scope="platform").startswith("/platform/tickets?ticket_id=")

    p_rows = exec_sql_sync(
        "SELECT id::text FROM public.platform_users WHERE status = 'active' ORDER BY is_platform_owner DESC LIMIT 1;",
    )
    assert p_rows
    plat_uid = p_rows[0]["id"]
    tag = uuid.uuid4().hex[:8]
    created_work_id = None
    created_cal_id = None

    try:
        yesterday = datetime.now(timezone.utc) - timedelta(days=1)
        w_rows = exec_sql_sync(
            """
            INSERT INTO public.platform_work_items (item_code, title, description, status, priority, assignee_id, reporter_id, due_date)
            VALUES (%s, %s, 'Overdue reminder test', 'in_progress', 'high', %s::uuid, %s::uuid, %s)
            RETURNING id::text;
            """,
            (f"REM-{tag[:5].upper()}", f"Overdue Task {tag}", plat_uid, plat_uid, yesterday),
        )
        created_work_id = w_rows[0]["id"]

        soon_start = datetime.now(timezone.utc) + timedelta(minutes=15)
        c_rows = exec_sql_sync(
            """
            INSERT INTO public.platform_calendar_events (title, start_at, end_at, organizer_id)
            VALUES (%s, %s, %s, %s::uuid)
            RETURNING id::text;
            """,
            (f"Soon Event {tag}", soon_start, soon_start + timedelta(minutes=30), plat_uid),
        )
        created_cal_id = c_rows[0]["id"]

        # First cycle must emit both reminders
        res1 = asyncio.run(run_reminder_cycle_once())
        assert res1["platform_work_overdue"] >= 1
        assert res1["platform_calendar"] >= 1

        work_notifs = exec_sql_sync(
            "SELECT action_url, dedupe_key FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND dedupe_key LIKE 'rem:%%';",
            (created_work_id, plat_uid),
        )
        assert len(work_notifs) == 1
        assert work_notifs[0]["action_url"] == f"/platform/work/board?item_id={created_work_id}"

        cal_notifs = exec_sql_sync(
            "SELECT action_url, dedupe_key FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND dedupe_key LIKE 'rem:%%';",
            (created_cal_id, plat_uid),
        )
        assert len(cal_notifs) == 1
        assert cal_notifs[0]["action_url"] == f"/platform/calendar?event_id={created_cal_id}"

        # Second cycle within the same day/slot MUST NOT emit duplicate notifications for these entities
        asyncio.run(run_reminder_cycle_once())
        work_notifs_after = exec_sql_sync(
            "SELECT id FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND dedupe_key LIKE 'rem:%%';",
            (created_work_id, plat_uid),
        )
        cal_notifs_after = exec_sql_sync(
            "SELECT id FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND dedupe_key LIKE 'rem:%%';",
            (created_cal_id, plat_uid),
        )
        assert len(work_notifs_after) == 1, "Reminder worker created duplicate work reminder!"
        assert len(cal_notifs_after) == 1, "Reminder worker created duplicate calendar reminder!"
    finally:
        if created_work_id:
            exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (created_work_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.platform_work_items WHERE id = %s::uuid;", (created_work_id,), fetch=False)
        if created_cal_id:
            exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (created_cal_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.platform_calendar_events WHERE id = %s::uuid;", (created_cal_id,), fetch=False)


def test_announcement_emitter_sets_deep_link_e2e():
    with TestClient(app) as client:
        hdrs, _ = _owner_headers(client)
        tag = uuid.uuid4().hex[:8]
        ann_id = None
        try:
            r = client.post(
                "/api/admin/announcements",
                headers=hdrs,
                json={
                    "title": f"E2E Announce {tag}",
                    "description": "Deep-link announcement verify",
                    "audience": ["admin"],
                    "priority": "High",
                    "status": "Published",
                },
            )
            assert r.status_code == 200, r.text
            adata = r.json()["data"]
            ann_id = adata["id"]
            assert adata["action_url"] == "/admin/notices"
            assert adata["portal_scope"] == "all"
        finally:
            if ann_id:
                exec_sql_sync("DELETE FROM public.notifications WHERE id = %s::uuid OR reference_id = %s::uuid;", (ann_id, ann_id), fetch=False)


def _issue_platform_session_headers(uid: str, email: str, *, is_owner: bool = False) -> tuple[dict, str]:
    from app.platform.auth import _mint_platform_jwt

    jti = str(uuid.uuid4())
    exec_sql_sync(
        """
        INSERT INTO public.platform_admin_sessions (platform_user_id, token_jti, ip_address, device_name, browser_name, expires_at)
        VALUES (%s::uuid, %s, '127.0.0.1', 'Pytest', 'TestClient', NOW() + INTERVAL '1 hour');
        """,
        (uid, jti),
        fetch=False,
    )
    tok, _ = _mint_platform_jwt(
        uid,
        email,
        jti,
        [{"is_system_owner": is_owner}],
        mfa_pending=False,
    )
    return {"Authorization": f"Bearer {tok}"}, jti


def test_company_role_topic_routing_and_partner_isolation_e2e():
    import asyncio
    from app.services.notification_hub import emit_company_usecase_notifications

    tag = uuid.uuid4().hex[:8]
    sre_uid = str(uuid.uuid4())
    hr_uid = str(uuid.uuid4())
    partner_uid = str(uuid.uuid4())
    sre_email = f"sre_{tag}@shamiit.test"
    hr_email = f"hr_{tag}@shamiit.test"
    partner_email = f"extpartner_{tag}@example.test"
    sessions = []

    with TestClient(app) as client:
        try:
            for uid, em, name, all_scope, role_code in (
                (sre_uid, sre_email, f"SRE {tag}", True, "TECHNICAL_ADMIN"),
                (hr_uid, hr_email, f"Support {tag}", True, "PLATFORM_SUPPORT"),
                (partner_uid, partner_email, f"External Partner {tag}", False, "PLATFORM_SUPPORT"),
            ):
                exec_sql_sync(
                    """
                    INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, created_at, updated_at)
                    VALUES (%s::uuid, '00000000-0000-0000-0000-000000000000'::uuid, 'authenticated', 'authenticated', %s, '', NOW(), NOW(), NOW())
                    ON CONFLICT (id) DO NOTHING;
                    """,
                    (uid, em),
                    fetch=False,
                )
                exec_sql_sync(
                    """
                    INSERT INTO public.platform_users (id, email, full_name, status, is_platform_owner, all_institutes_scope, mfa_enforced)
                    VALUES (%s::uuid, %s, %s, 'active', FALSE, %s, FALSE);
                    """,
                    (uid, em, name, all_scope),
                    fetch=False,
                )
                exec_sql_sync(
                    """
                    INSERT INTO public.platform_user_roles (platform_user_id, role_id, is_active)
                    SELECT %s::uuid, id, TRUE FROM public.platform_roles WHERE code = %s
                    ON CONFLICT DO NOTHING;
                    """,
                    (uid, role_code),
                    fetch=False,
                )

            # 1. Emit server_health_alerts -> TECHNICAL_ADMIN receives, non-SRE internal does not yet, external partner NEVER receives
            sent1 = asyncio.run(
                emit_company_usecase_notifications(
                    topic="server_health_alerts",
                    role_codes=("TECHNICAL_ADMIN", "PLATFORM_SUPER_ADMIN", "PLATFORM_OWNER"),
                    permission_keys=("platform.infra.read",),
                    title=f"High CPU Usage Spike {tag}",
                    message="Host CPU at 92%",
                    notif_type="server_health",
                    category="Infrastructure",
                    priority="critical",
                    reference_type="infra_alert",
                    dedupe_prefix=f"test_sre1:{tag}",
                )
            )
            assert sent1 >= 1

            sre_notifs = exec_sql_sync("SELECT action_url FROM public.notifications WHERE user_id = %s::uuid;", (sre_uid,))
            hr_notifs = exec_sql_sync("SELECT id FROM public.notifications WHERE user_id = %s::uuid;", (hr_uid,))
            ext_notifs = exec_sql_sync("SELECT id FROM public.notifications WHERE user_id = %s::uuid;", (partner_uid,))
            assert len(sre_notifs) == 1
            assert sre_notifs[0]["action_url"] == "/platform/infra"
            assert len(hr_notifs) == 0
            assert len(ext_notifs) == 0

            # 2. Internal HR/Support user subscribes explicitly to server_health_alerts, SRE mutes it via API
            hr_hdrs, j_hr = _issue_platform_session_headers(hr_uid, hr_email)
            sre_hdrs, j_sre = _issue_platform_session_headers(sre_uid, sre_email)
            sessions.extend([j_hr, j_sre])

            r_opt_in = client.put(
                "/api/platform/notifications/preferences",
                headers=hr_hdrs,
                json={"notification_topics": {"server_health_alerts": True}},
            )
            assert r_opt_in.status_code == 200, r_opt_in.text
            assert r_opt_in.json()["data"]["notification_topics"]["server_health_alerts"] is True

            r_mute = client.put(
                "/api/platform/notifications/preferences",
                headers=sre_hdrs,
                json={"notification_topics": {"server_health_alerts": False}},
            )
            assert r_mute.status_code == 200, r_mute.text
            assert r_mute.json()["data"]["notification_topics"]["server_health_alerts"] is False

            # Emit second alert -> HR/Support receives it, muted SRE & external partner do NOT
            asyncio.run(
                emit_company_usecase_notifications(
                    topic="server_health_alerts",
                    role_codes=("TECHNICAL_ADMIN", "PLATFORM_SUPER_ADMIN", "PLATFORM_OWNER"),
                    permission_keys=("platform.infra.read",),
                    title=f"High Memory Usage Spike {tag}",
                    message="Host RAM at 91%",
                    notif_type="server_health",
                    category="Infrastructure",
                    priority="critical",
                    reference_type="infra_alert",
                    dedupe_prefix=f"test_sre2:{tag}",
                )
            )
            assert len(exec_sql_sync("SELECT id FROM public.notifications WHERE user_id = %s::uuid;", (hr_uid,))) == 1
            assert len(exec_sql_sync("SELECT id FROM public.notifications WHERE user_id = %s::uuid;", (sre_uid,))) == 1
            assert len(exec_sql_sync("SELECT id FROM public.notifications WHERE user_id = %s::uuid;", (partner_uid,))) == 0
        finally:
            exec_sql_sync("DELETE FROM public.notifications WHERE dedupe_key LIKE %s;", (f"test_sre%:{tag}:%",), fetch=False)
            for jt in sessions:
                exec_sql_sync("DELETE FROM public.platform_admin_sessions WHERE token_jti = %s;", (jt,), fetch=False)
            for uid in (sre_uid, hr_uid, partner_uid):
                exec_sql_sync("DELETE FROM public.notifications WHERE user_id = %s::uuid;", (uid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_user_roles WHERE platform_user_id = %s::uuid;", (uid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_users WHERE id = %s::uuid;", (uid,), fetch=False)
                exec_sql_sync("DELETE FROM auth.users WHERE id = %s::uuid;", (uid,), fetch=False)


def test_server_health_high_usage_alert_emission_e2e():
    import asyncio
    from app.services.reminder_worker import evaluate_infra_health_alerts_from_snapshot

    p_rows = exec_sql_sync(
        "SELECT id::text FROM public.platform_users WHERE deleted_at IS NULL AND status = 'active' AND COALESCE(all_institutes_scope, TRUE) = TRUE ORDER BY is_platform_owner DESC LIMIT 1;"
    )
    assert p_rows
    owner_uid = p_rows[0]["id"]
    tag = uuid.uuid4().hex[:8]
    snap = {
        "gauges": {"cpu": 93.4, "memory": 89.2, "disk": 61.0},
        "metrics": {"requests_24h": 240, "err_5xx_24h": 18, "error_rate_pct": 7.5},
        "redis_health": {"connected": False},
        "containers": [
            {"name": f"shamiit-test-worker-{tag}", "health": "warning", "state": "restarting", "status_text": "Restarting", "memory_pct": 91.0, "memory_mb": 1024}
        ],
        "alerts": [],
    }
    try:
        cnt1 = asyncio.run(evaluate_infra_health_alerts_from_snapshot(snap, window_seconds=3600, sustained_checks=1))
        assert cnt1 >= 4
        rows = exec_sql_sync(
            "SELECT title, action_url, type FROM public.notifications WHERE user_id = %s::uuid AND type = 'server_health' AND created_at > NOW() - INTERVAL '5 minutes';",
            (owner_uid,),
        )
        titles = {r["title"] for r in rows}
        assert any("High Server CPU Usage" in t for t in titles)
        assert any("High Server Memory Usage" in t for t in titles)
        assert any("Redis Cache & Broker Unreachable" in t for t in titles)
        assert any(tag in t for t in titles)
        assert all(r["action_url"] == "/platform/infra" for r in rows)

        # Second call inside same window must deduplicate against active alerts
        before_cnt = len(rows)
        asyncio.run(evaluate_infra_health_alerts_from_snapshot(snap, window_seconds=3600, sustained_checks=1))
        after_rows = exec_sql_sync(
            "SELECT id FROM public.notifications WHERE user_id = %s::uuid AND type = 'server_health' AND created_at > NOW() - INTERVAL '5 minutes';",
            (owner_uid,),
        )
        assert len(after_rows) == before_cnt
    finally:
        exec_sql_sync("DELETE FROM public.notifications WHERE type = 'server_health' AND dedupe_key LIKE 'rem:sre:%%';", fetch=False)


def test_platform_work_dependency_block_and_unblock_chain_e2e():
    tag = uuid.uuid4().hex[:8]
    u_rows = exec_sql_sync(
        "SELECT id::text, email FROM public.platform_users WHERE deleted_at IS NULL AND status = 'active' AND COALESCE(all_institutes_scope, TRUE) = TRUE ORDER BY is_platform_owner DESC LIMIT 2;"
    )
    assert len(u_rows) >= 2, "Need at least 2 active internal platform_users"
    lead_uid, lead_email = u_rows[0]["id"], u_rows[0]["email"]
    assignee_uid = u_rows[1]["id"]
    blocker_id = None
    dependent_id = None
    jti = None

    with TestClient(app) as client:
        try:
            hdrs, jti = _issue_platform_session_headers(lead_uid, lead_email, is_owner=True)

            b_rows = exec_sql_sync(
                """
                INSERT INTO public.platform_work_items (item_code, title, status, priority, assignee_id, reporter_id)
                VALUES (%s, %s, 'in_progress', 'high', %s::uuid, %s::uuid)
                RETURNING id::text;
                """,
                (f"BLK-{tag[:5].upper()}", f"Prereq Schema {tag}", lead_uid, lead_uid),
            )
            blocker_id = b_rows[0]["id"]

            d_rows = exec_sql_sync(
                """
                INSERT INTO public.platform_work_items (item_code, title, status, priority, assignee_id, reporter_id)
                VALUES (%s, %s, 'blocked', 'urgent', %s::uuid, %s::uuid)
                RETURNING id::text;
                """,
                (f"DEP-{tag[:5].upper()}", f"Deploy Service {tag}", assignee_uid, lead_uid),
            )
            dependent_id = d_rows[0]["id"]

            # Link prerequisite -> blocks -> dependent task via compat API
            rl = client.post(
                f"/api/platform/compat/v1-work/items/{blocker_id}/links",
                headers=hdrs,
                json={"target_item_id": dependent_id, "link_type": "blocks"},
            )
            assert rl.status_code == 200, rl.text

            dep_notifs = exec_sql_sync(
                "SELECT type, action_url, title FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND type = 'work_dependency';",
                (dependent_id, assignee_uid),
            )
            assert len(dep_notifs) == 1
            assert dep_notifs[0]["action_url"] == f"/platform/work/board?item_id={dependent_id}"

            # Completing prerequisite must notify downstream dependent assignee that work is unblocked
            ru = client.put(
                f"/api/platform/work/{blocker_id}",
                headers=hdrs,
                json={"title": f"Prereq Schema {tag}", "status": "done", "priority": "high", "assignee_id": lead_uid},
            )
            assert ru.status_code == 200, ru.text

            unblock_notifs = exec_sql_sync(
                "SELECT type, action_url, title FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND type = 'work_unblocked';",
                (dependent_id, assignee_uid),
            )
            assert len(unblock_notifs) == 1
            assert unblock_notifs[0]["action_url"] == f"/platform/work/board?item_id={dependent_id}"
            assert "Unblocked:" in unblock_notifs[0]["title"]
        finally:
            if jti:
                exec_sql_sync("DELETE FROM public.platform_admin_sessions WHERE token_jti = %s;", (jti,), fetch=False)
            if dependent_id:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (dependent_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_work_items WHERE id = %s::uuid;", (dependent_id,), fetch=False)
            if blocker_id:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (blocker_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_work_items WHERE id = %s::uuid;", (blocker_id,), fetch=False)


def test_partner_onboarding_status_and_activation_company_notifications_e2e():
    tag = uuid.uuid4().hex[:8]
    u_rows = exec_sql_sync(
        "SELECT id::text, email FROM public.platform_users WHERE deleted_at IS NULL AND status = 'active' AND COALESCE(all_institutes_scope, TRUE) = TRUE ORDER BY is_platform_owner DESC LIMIT 2;"
    )
    assert len(u_rows) >= 2
    actor_uid, actor_email = u_rows[0]["id"], u_rows[0]["email"]
    reviewer_uid = u_rows[1]["id"]
    partner_id = None
    jti = None
    admin_email = f"partner_notif_{tag}@example.test"

    with TestClient(app) as client:
        try:
            hdrs, jti = _issue_platform_session_headers(actor_uid, actor_email, is_owner=True)

            reg = client.post(
                "/api/platform/institutes/register",
                headers=hdrs,
                json={
                    "name": f"Notif Partner {tag}",
                    "institute_code": f"NP{tag[:6].upper()}",
                    "admin_name": f"Owner {tag}",
                    "admin_email": admin_email,
                    "admin_phone": "+919876543210",
                    "plan_code": "starter",
                    "billing_cycle": "trial",
                },
            )
            assert reg.status_code == 200, reg.text
            partner_id = str(reg.json()["data"]["institute_id"])

            onboard_notifs = exec_sql_sync(
                "SELECT title, action_url, type FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND type = 'partner_onboarded';",
                (partner_id, reviewer_uid),
            )
            assert len(onboard_notifs) == 1
            assert onboard_notifs[0]["action_url"] == f"/platform/institutes/{partner_id}"

            # Status transition -> notifies company partner team
            st = client.post(
                f"/api/platform/institutes/{partner_id}/status",
                headers=hdrs,
                json={"action": "suspend", "reason": "Verification hold test"},
            )
            assert st.status_code == 200, st.text
            status_notifs = exec_sql_sync(
                "SELECT title, priority FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND type = 'partner_status_updated';",
                (partner_id, reviewer_uid),
            )
            assert len(status_notifs) == 1
            assert status_notifs[0]["priority"] == "high"

            # Partner activation via /api/auth/activate-partner -> notifies company team
            import hashlib
            raw_tok = f"e2e-act-{tag}"
            tok_hash = hashlib.sha256(raw_tok.encode("utf-8")).hexdigest()
            exec_sql_sync(
                "UPDATE public.partner_invitations SET token_hash = %s WHERE partner_id = %s::uuid;",
                (tok_hash, partner_id),
                fetch=False,
            )
            exec_sql_sync(
                "UPDATE public.institute_admin_invitations SET invitation_token_hash = %s WHERE institute_id = %s::uuid;",
                (tok_hash, partner_id),
                fetch=False,
            )
            act = client.post(
                "/api/auth/activate-partner",
                json={"token": raw_tok, "owner_name": f"Activated Owner {tag}"},
            )
            assert act.status_code == 200, act.text
            act_notifs = exec_sql_sync(
                "SELECT title, action_url, priority FROM public.notifications WHERE reference_id = %s::uuid AND user_id = %s::uuid AND type = 'partner_activated';",
                (partner_id, reviewer_uid),
            )
            assert len(act_notifs) == 1
            assert act_notifs[0]["action_url"] == f"/platform/institutes/{partner_id}"
            assert act_notifs[0]["priority"] == "high"
        finally:
            if jti:
                exec_sql_sync("DELETE FROM public.platform_admin_sessions WHERE token_jti = %s;", (jti,), fetch=False)
            if partner_id:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid OR institute_id = %s::uuid;", (partner_id, partner_id), fetch=False)
                exec_sql_sync("DELETE FROM public.partner_invitations WHERE partner_id = %s::uuid;", (partner_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.institute_admin_invitations WHERE institute_id = %s::uuid;", (partner_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.institute_subscriptions WHERE institute_id = %s::uuid;", (partner_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.partner_subscriptions WHERE partner_id = %s::uuid;", (partner_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.master_partners WHERE id = %s::uuid;", (partner_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.institutes WHERE id = %s::uuid;", (partner_id,), fetch=False)


def test_action_url_column_sort_search_calendar_get_and_entity_sync_e2e():
    tag = uuid.uuid4().hex[:8]
    p_rows = exec_sql_sync(
        "SELECT id::text, email FROM public.platform_users WHERE deleted_at IS NULL AND status = 'active' ORDER BY is_platform_owner DESC LIMIT 1;",
    )
    assert p_rows
    plat_uid, plat_email = p_rows[0]["id"], p_rows[0]["email"]
    jti = None
    created_nid = None
    cal_id = None
    created_notifs_for_cal = False

    with TestClient(app) as client:
        try:
            hdrs, jti = _issue_platform_session_headers(plat_uid, plat_email, is_owner=True)

            # 1. Create custom platform inbox alert with explicit Slug / URL (action_url)
            cr = client.post(
                "/api/platform/notifications/inbox",
                headers=hdrs,
                json={
                    "title": f"Slug Alert {tag}",
                    "description": "Verify custom action_url persistence",
                    "category": "Platform",
                    "priority": "high",
                    "status": "New",
                    "action_url": "/platform/work/board?filter=urgent",
                },
            )
            assert cr.status_code == 200, cr.text
            created_nid = str(cr.json()["data"]["id"])
            assert cr.json()["data"]["action_url"] == "/platform/work/board?filter=urgent"

            # 2. Search & sort by action_url
            ls = client.get(
                "/api/platform/notifications/inbox",
                headers=hdrs,
                params={"search": "filter=urgent", "sort_by": "action_url", "sort_dir": "asc"},
            )
            assert ls.status_code == 200, ls.text
            hits = [a for a in ls.json()["data"]["alerts"] if a["id"] == created_nid]
            assert hits, "Search by action_url must return created alert"
            assert hits[0]["action_url"] == "/platform/work/board?filter=urgent"

            # 3. Edit action_url via PUT /platform/notifications/inbox/{id}
            up = client.put(
                f"/api/platform/notifications/inbox/{created_nid}",
                headers=hdrs,
                json={"title": f"Slug Alert {tag}", "action_url": "/platform/infra"},
            )
            assert up.status_code == 200, up.text
            assert up.json()["data"]["action_url"] == "/platform/infra"

            # 4. Verify leave routes resolve to tab=2 in DB resolver
            lv = exec_sql_sync(
                "SELECT public.fn_resolve_notification_action_url('leave_application', %s::uuid, 'leave_request', 'HR', 'platform', '{}'::jsonb) AS url;",
                (str(uuid.uuid4()),),
            )
            assert "/platform/hr/attendance?tab=2&leave_id=" in lv[0]["url"]

            # 5. Create Platform Calendar Event, fetch via BOTH GET /api/platform/calendar/{id}
            #    and GET /api/platform/compat/schedules/{id},
            #    then cancel/delete it -> verify matching notifications sync to Resolved + entity_deleted
            cal_res = client.post(
                "/api/platform/calendar",
                headers=hdrs,
                json={
                    "title": f"Sync Event {tag}",
                    "description": "Deep link verification",
                    "event_type": "operations",
                    "status": "scheduled",
                    "start_at": (datetime.now(timezone.utc) + timedelta(hours=3)).isoformat(),
                    "end_at": (datetime.now(timezone.utc) + timedelta(hours=4)).isoformat(),
                    "all_day": False,
                },
            )
            assert cal_res.status_code == 200, cal_res.text
            cal_id = str(cal_res.json()["data"]["id"])
            created_notifs_for_cal = True

            g1 = client.get(f"/api/platform/calendar/{cal_id}", headers=hdrs)
            assert g1.status_code == 200, g1.text
            assert g1.json()["data"]["id"] == cal_id

            g2 = client.get(f"/api/platform/compat/schedules/{cal_id}", headers=hdrs)
            assert g2.status_code == 200, g2.text
            assert g2.json()["data"]["id"] == cal_id

            dl = client.delete(f"/api/platform/calendar/{cal_id}", headers=hdrs)
            assert dl.status_code == 200, dl.text

            synced = exec_sql_sync(
                "SELECT status, is_read, metadata FROM public.notifications WHERE reference_id = %s::uuid AND reference_type = 'platform_calendar_event';",
                (cal_id,),
            )
            for row in synced:
                assert row["status"] == "Resolved"
                assert row["is_read"] is True
                assert row["metadata"].get("entity_deleted") is True
        finally:
            if jti:
                exec_sql_sync("DELETE FROM public.platform_admin_sessions WHERE token_jti = %s;", (jti,), fetch=False)
            if created_nid:
                exec_sql_sync("DELETE FROM public.notification_read_receipts WHERE notification_id = %s::uuid;", (created_nid,), fetch=False)
                exec_sql_sync("DELETE FROM public.notifications WHERE id = %s::uuid;", (created_nid,), fetch=False)
            if created_notifs_for_cal and cal_id:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (cal_id,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_calendar_events WHERE id = %s::uuid;", (cal_id,), fetch=False)


def test_e2e_testing_isolation_and_sre_dedup():
    """
    Verify TESTING=1 notifications auto-stamp `_e2e_test: true`, stay hidden from live
    non-testing `fn_platform_inbox_notifications`, and `rem:sre:%` deduplicates across read state.
    """
    from app.services.db_pool import _borrow_conn
    p_rows = exec_sql_sync(
        "SELECT id::text FROM public.platform_users WHERE deleted_at IS NULL AND status = 'active' ORDER BY is_platform_owner DESC LIMIT 1;"
    )
    assert p_rows
    plat_uid = p_rows[0]["id"]
    dedupe_key = f"rem:sre:test-mem:{uuid.uuid4().hex[:8]}"
    created_ids = []
    try:
        r1 = exec_sql_sync(
            """
            SELECT public.fn_emit_notification(
                NULL, %s::uuid, %s,
                'Sustained check 1', 'server_health', 'Infrastructure', 'high',
                NULL, 'infra_alert', '/platform/infra', 'platform',
                NULL, NULL, NULL, '{}'::jsonb, %s
            ) AS id;
            """,
            (plat_uid, "High Container Memory (94.3%): shamiit-master-api", dedupe_key),
        )
        nid = str(r1[0]["id"])
        created_ids.append(nid)

        meta_row = exec_sql_sync("SELECT metadata FROM public.notifications WHERE id = %s::uuid;", (nid,))
        assert meta_row and meta_row[0]["metadata"].get("_e2e_test") is True

        # Mark read, then emit again with the same rem:sre: dedupe_key -> must update in-place, not insert duplicate
        exec_sql_sync("UPDATE public.notifications SET is_read = TRUE, status = 'Resolved' WHERE id = %s::uuid;", (nid,), fetch=False)
        r2 = exec_sql_sync(
            """
            SELECT public.fn_emit_notification(
                NULL, %s::uuid, %s,
                'Sustained check 2', 'server_health', 'Infrastructure', 'high',
                NULL, 'infra_alert', '/platform/infra', 'platform',
                NULL, NULL, NULL, '{}'::jsonb, %s
            ) AS id;
            """,
            (plat_uid, "High Container Memory (94.5%): shamiit-master-api", dedupe_key),
        )
        assert str(r2[0]["id"]) == nid

        # Live non-testing caller (app.is_testing = '0') must NOT see _e2e_test notifications in inbox
        pool, conn = _borrow_conn()
        try:
            with conn.cursor() as cur:
                cur.execute("SELECT set_config('app.is_testing', '0', true);")
                cur.execute("SELECT public.fn_platform_inbox_notifications(%s::uuid, 1, 50, %s, NULL, NULL, NULL, 'created_at', 'DESC') AS inbox;", (plat_uid, "High Container Memory (94.5%)"))
                inbox = cur.fetchone()[0]
                conn.commit()
        finally:
            pool.putconn(conn)
        live_ids = {str(a.get("id")) for a in (inbox.get("alerts") or [])}
        assert nid not in live_ids
    finally:
        for cid in created_ids:
            exec_sql_sync("DELETE FROM public.notification_read_receipts WHERE notification_id = %s::uuid;", (cid,), fetch=False)
            exec_sql_sync("DELETE FROM public.notifications WHERE id = %s::uuid;", (cid,), fetch=False)

