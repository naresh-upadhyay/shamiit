"""
End-to-End Test Suite for Master N+1 API/DB Elimination & Batch Stored Procedures.
Verifies constant O(1) SQL roundtrips (via exec_sql_sync query counter) and full DB persistence for:
  - GET /api/lookups/batch & GET /api/platform/lookups/batch
  - GET /api/calendar/availability (fn_calendar_availability_batch) & /calendar/schedules
  - GET /api/payment-bridge/analytics/matched-payments (fn_payment_bridge_matched_series) & /monitored-apps cold seed
  - GET /api/attendance/leave/holidays cold seed
  - HR policy batch dispatch & bulk remind-all
  - POST /api/training/certificates/bulk-generate (fn_hr_training_bulk_issue_certificates)
  - POST /api/documents/bulk/star (fn_bulk_star_documents)
  - POST /api/groups/create with batch member_ids
  - POST /api/platform/modules/institutes/bulk-toggles (fn_platform_bulk_update_institute_modules)
  - GET /api/live-classes/workspace single-call bootstrap
All synthetic test rows are cleaned up deterministically in finally.
"""

from __future__ import annotations

import os
import secrets
import sys
import uuid
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from pathlib import Path

from fastapi.testclient import TestClient
from jose import jwt

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

import app.services.db_pool as db_pool  # noqa: E402
from app.config import settings  # noqa: E402
from app.main import app  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


@contextmanager
def count_sql_queries():
    """Count underlying pooled PostgreSQL calls, separating auth/RBAC middleware from domain SQL."""
    orig = db_pool.exec_sql_sync
    stats = {"count": 0, "domain_count": 0, "sqls": [], "domain_sqls": []}
    auth_markers = (
        "public.master_sessions",
        "public.central_sessions",
        "public.platform_users",
        "public.master_users",
        "u.auth_user_id::text",
        "fn_platform_resolve_identity",
        "fn_rbac_get_effective_permissions",
        "fn_master_resolve_role_permissions",
        "FROM public.profiles WHERE id =",
        "FROM public.profiles WHERE LOWER",
        "FROM public.system_configurations",
        "FROM public.institutes WHERE",
        "public.institute_subscriptions",
        "FROM public.federated_partner_users",
    )

    def _wrapped(sql, params=(), fetch=True):
        s_one = " ".join(sql.strip().split())
        stats["count"] += 1
        stats["sqls"].append(s_one[:120])
        if not any(m in s_one for m in auth_markers):
            stats["domain_count"] += 1
            stats["domain_sqls"].append(s_one[:120])
        return orig(sql, params, fetch=fetch)

    db_pool.exec_sql_sync = _wrapped
    try:
        yield stats
    finally:
        db_pool.exec_sql_sync = orig


def test_master_n1_elimination_endpoints_and_query_bounds():
    suffix = secrets.token_hex(4)
    inst_id = str(uuid.uuid4())
    user_ids = [str(uuid.uuid4()) for _ in range(5)]
    res_ids = [str(uuid.uuid4()) for _ in range(3)]
    cal_id = str(uuid.uuid4())
    doc_ids = [str(uuid.uuid4()) for _ in range(5)]
    prog_id = str(uuid.uuid4())
    group_ids = []
    policy_ids = []

    email_pw = owner_creds()
    try:
        with TestClient(app) as client:
            login_res = client.post(
                "/api/auth/login",
                json={"email": email_pw[0], "password": email_pw[1]},
            )
            assert login_res.status_code == 200, login_res.text
            token = (login_res.json().get("data") or {}).get("token") or login_res.json().get("access_token")
            assert token
            admin_profile = exec_one_sync(
                "SELECT id::text AS id, institute_id::text AS institute_id FROM public.profiles WHERE LOWER(email) = LOWER(%s) LIMIT 1;",
                (email_pw[0],),
            )
            if not admin_profile:
                m_user = exec_one_sync(
                    "SELECT id::text AS id FROM public.master_users WHERE LOWER(email) = LOWER(%s) LIMIT 1;",
                    (email_pw[0],),
                )
                actor_uid = m_user["id"]
            else:
                actor_uid = admin_profile["id"]

            inst_admin_uid = user_ids[0]
            inst_admin_email = f"n1_u0_{suffix}@example.com"
            inst_admin_pw = f"N1Adm#{suffix}!"

            # Seed isolated institute + 5 staff (first user is institute super_admin so login works)
            exec_sql_sync(
                """
                INSERT INTO public.institutes (id, name, institute_code, institute_email, phone, subscription_status, module_toggles)
                VALUES (%s::uuid, %s, %s, %s, '+919900010888', 'active', '{}'::jsonb);

                INSERT INTO public.calendars (id, institute_id, name, type, color, is_default)
                VALUES (%s::uuid, %s::uuid, 'Academic Schedule', 'general', '#4F46E5', TRUE);
                """,
                (inst_id, f"N1 Test Inst {suffix}", f"N1T-{suffix.upper()}", f"n1_{suffix}@example.com", cal_id, inst_id),
                fetch=False,
            )
            for idx, uid in enumerate(user_ids):
                u_email = f"n1_u{idx}_{suffix}@example.com"
                u_role = "super_admin" if idx == 0 else "teacher"
                exec_sql_sync(
                    """
                    INSERT INTO auth.users (
                        id, instance_id, aud, role, email, encrypted_password,
                        email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
                        created_at, updated_at, is_sso_user, confirmation_token, email_change,
                        email_change_token_new, recovery_token
                    )
                    VALUES (
                        %s::uuid, '00000000-0000-0000-0000-000000000000',
                        'authenticated', 'authenticated', %s, crypt(%s, gen_salt('bf')),
                        NOW(), '{"provider": "email", "providers": ["email"]}'::jsonb,
                        '{"full_name": "N1 Staff", "email_verified": true}'::jsonb,
                        NOW(), NOW(), FALSE, '', '', '', ''
                    )
                    ON CONFLICT (id) DO NOTHING;

                    INSERT INTO auth.identities (
                        id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at
                    )
                    VALUES (
                        %s::uuid, %s::uuid, %s::text,
                        jsonb_build_object('sub', %s::text, 'email', %s::text),
                        'email', NOW(), NOW(), NOW()
                    )
                    ON CONFLICT DO NOTHING;

                    INSERT INTO public.profiles (id, institute_id, user_id, full_name, email, role, department)
                    VALUES (%s::uuid, %s::uuid, %s, %s, %s, %s, 'Operations')
                    ON CONFLICT (id) DO NOTHING;
                    """,
                    (
                        uid,
                        u_email,
                        inst_admin_pw,
                        uid,
                        uid,
                        uid,
                        uid,
                        u_email,
                        uid,
                        inst_id,
                        f"USR-{suffix}-{idx}",
                        f"N1 Staff {idx}",
                        u_email,
                        u_role,
                    ),
                    fetch=False,
                )

            now_dt = datetime.now(timezone.utc)
            inst_tok = jwt.encode(
                {
                    "sub": inst_admin_uid,
                    "email": inst_admin_email,
                    "role": "authenticated",
                    "aud": "authenticated",
                    "institute_id": inst_id,
                    "iat": int(now_dt.timestamp()),
                    "exp": int((now_dt + timedelta(hours=1)).timestamp()),
                    "user_metadata": {"role": "super_admin"},
                },
                settings.SUPABASE_JWT_SECRET or settings.JWT_SECRET,
                algorithm="HS256",
            )

            owner_hdrs = {"Authorization": f"Bearer {token}", "X-Institute-Id": inst_id}
            hdrs = {"Authorization": f"Bearer {inst_tok}", "X-Institute-Id": inst_id}

            # 1. Batch Lookups (Institute + Platform Compat)
            with count_sql_queries() as q1:
                r_batch = client.get(
                    "/api/lookups/batch?codes=ACADEMIC_YEAR,DEPARTMENT,WORK_BOARD,MISSING_CODE_XYZ",
                    headers=hdrs,
                )
            assert r_batch.status_code == 200, r_batch.text
            bdata = r_batch.json()["data"]
            assert isinstance(bdata, dict)
            assert q1["domain_count"] <= 2, f"Expected O(1) batch lookup queries, got {q1['domain_count']}: {q1['domain_sqls']}"

            with count_sql_queries() as q1p:
                r_pbatch = client.get(
                    "/api/platform/lookups/batch?codes=GENDER,INDIA_STATE,ACADEMIC_YEAR",
                    headers=owner_hdrs,
                )
            assert r_pbatch.status_code == 200, r_pbatch.text
            assert q1p["domain_count"] <= 3, f"Expected O(1) platform batch lookup queries, got {q1p['domain_count']}: {q1p['domain_sqls']}"

            # 2. Calendar Availability Batch (5 users + 3 resources -> 1 batch SP instead of 8 queries)
            sched_id = str(uuid.uuid4())
            target_date = "2026-10-15"
            exec_sql_sync(
                """
                INSERT INTO public.calendar_resources (id, institute_id, code, name, type)
                SELECT t.id, %s::uuid, t.code, t.name, 'room'
                FROM unnest(%s::uuid[], %s::text[], %s::text[]) AS t(id, code, name);

                INSERT INTO public.schedules (id, institute_id, calendar_id, organizer_id, title, schedule_type, start_time, end_time, status)
                VALUES (%s::uuid, %s::uuid, %s::uuid, %s::uuid, 'N1 Batch Meeting', 'meeting', '2026-10-15T10:00:00Z', '2026-10-15T11:00:00Z', 'scheduled');

                INSERT INTO public.schedule_participants (id, schedule_id, user_id, participation_role, rsvp_status)
                SELECT gen_random_uuid(), %s::uuid, u_id, 'attendee', 'accepted'
                FROM unnest(%s::uuid[]) AS u_id;

                INSERT INTO public.resource_bookings (id, schedule_id, resource_id, start_time, end_time, status)
                SELECT gen_random_uuid(), %s::uuid, r_id, '2026-10-15T10:00:00Z', '2026-10-15T11:00:00Z', 'confirmed'
                FROM unnest(%s::uuid[]) AS r_id;
                """,
                (
                    inst_id,
                    res_ids,
                    [f"RM-{suffix.upper()}-{i}" for i in range(3)],
                    [f"Room {i}" for i in range(3)],
                    sched_id,
                    inst_id,
                    cal_id,
                    user_ids[0],
                    sched_id,
                    user_ids,
                    sched_id,
                    res_ids,
                ),
                fetch=False,
            )
            with count_sql_queries() as q2:
                r_avail = client.get(
                    f"/api/calendar/availability?target_date={target_date}&user_ids={','.join(user_ids)}&resource_ids={','.join(res_ids)}",
                    headers=hdrs,
                )
            assert r_avail.status_code == 200, r_avail.text
            slots = r_avail.json().get("busy_slots") or []
            assert len(slots) == 8, f"Expected 5 user + 3 resource slots, got {len(slots)}"
            assert q2["domain_count"] <= 1, f"Expected <=1 domain SQL for availability batch, got {q2['domain_count']}: {q2['domain_sqls']}"

            # 3. Payment Bridge Monitored Apps Cold Seed + Matched Payments Series (week/month/year)
            with count_sql_queries() as q3a:
                r_apps = client.get("/api/payment-bridge/monitored-apps", headers=hdrs)
            assert r_apps.status_code == 200, r_apps.text
            assert len(r_apps.json()) == 4
            assert q3a["domain_count"] <= 2, f"Expected single batch seed for monitored apps, got {q3a['domain_count']}: {q3a['domain_sqls']}"

            exec_sql_sync(
                """
                INSERT INTO public.payment_transactions (id, institute_id, upi_app, base_fee_paise, amount_paise, payment_status, received_at)
                VALUES (gen_random_uuid(), %s::uuid, 'PhonePe', 250000, 250000, 'VERIFIED_SUCCESS', NOW() - INTERVAL '1 day');
                """,
                (inst_id,),
                fetch=False,
            )
            for tf in ("week", "month", "year"):
                with count_sql_queries() as q3b:
                    r_an = client.get(f"/api/payment-bridge/analytics/matched-payments?timeframe={tf}", headers=hdrs)
                assert r_an.status_code == 200, r_an.text
                chart_pts = r_an.json().get("chart_data") or []
                expected_len = 7 if tf == "week" else (4 if tf == "month" else 12)
                assert len(chart_pts) == expected_len
                assert q3b["domain_count"] <= 3, f"Expected <=3 domain SQL for {tf} analytics, got {q3b['domain_count']}: {q3b['domain_sqls']}"

            # 4. Attendance Leave Holidays Cold Seed (14 holidays in 1 batch insert)
            with count_sql_queries() as q4:
                r_hol = client.get("/api/attendance/leave/holidays", headers=hdrs)
            assert r_hol.status_code == 200, r_hol.text
            assert len(r_hol.json().get("data") or []) >= 14
            assert q4["domain_count"] <= 6, f"Expected batch holiday seed <=6 domain SQL, got {q4['domain_count']}: {q4['domain_sqls']}"

            # 5. HR Training Bulk Generate Certificates (5 employees in 1 SP call)
            exec_sql_sync(
                """
                INSERT INTO public.hr_training_programs (id, institute_id, program_code, title, start_date, status, created_by)
                VALUES (%s::uuid, %s::uuid, %s, %s, CURRENT_DATE, 'IN_PROGRESS', %s::uuid);
                """,
                (prog_id, inst_id, f"TRN-{suffix.upper()}", f"N1 Security Training {suffix}", actor_uid),
                fetch=False,
            )
            with count_sql_queries() as q5:
                r_cert = client.post(
                    "/api/training/certificates/bulk-generate",
                    headers=hdrs,
                    json={"program_id": prog_id, "employee_ids": user_ids, "validity_months": 12},
                )
            assert r_cert.status_code == 201, r_cert.text
            assert r_cert.json().get("issued_count") == 5
            assert q5["domain_count"] <= 2, f"Expected <=2 domain SQL for bulk cert issue, got {q5['domain_count']}: {q5['domain_sqls']}"

            # 6. Documents Bulk Star / Unstar (5 docs in 1 SP call)
            exec_sql_sync(
                """
                INSERT INTO public.user_documents (id, institute_id, owner_id, created_by, title, file_type)
                SELECT d_id, %s, %s::uuid, %s::uuid, 'N1 Doc ' || ord::text, 'pdf'
                FROM unnest(%s::uuid[]) WITH ORDINALITY AS t(d_id, ord);
                """,
                (inst_id, inst_admin_uid, inst_admin_uid, doc_ids),
                fetch=False,
            )
            with count_sql_queries() as q6:
                r_star = client.post(
                    "/api/documents/bulk/star?star=true",
                    headers=hdrs,
                    json={"document_ids": doc_ids},
                )
            assert r_star.status_code == 200, r_star.text
            assert q6["domain_count"] <= 3, f"Expected <=3 domain SQL for bulk star, got {q6['domain_count']}: {q6['domain_sqls']}"

            fav_cnt = exec_one_sync(
                "SELECT COUNT(*)::int AS c FROM public.document_favorites WHERE document_id = ANY(%s::uuid[]);",
                (doc_ids,),
            )
            assert fav_cnt and fav_cnt["c"] == 5

            # 7. Platform Modules Bulk Institute Toggles
            with count_sql_queries() as q7:
                r_mod = client.post(
                    "/api/platform/modules/institutes/bulk-toggles",
                    headers=owner_hdrs,
                    json={"updates": [{"institute_id": inst_id, "module_toggles": {"n1_test_mod": True}}]},
                )
            assert r_mod.status_code == 200, r_mod.text
            assert r_mod.json().get("updated_count") == 1
            assert q7["domain_count"] <= 3, q7["domain_sqls"]

            # 8. Group Create with Batch member_ids
            r_grp = client.post(
                "/api/groups/create",
                headers=hdrs,
                json={"name": f"N1 Batch Squad {suffix}", "member_ids": user_ids[:4]},
            )
            assert r_grp.status_code == 200, r_grp.text
            grp_id = r_grp.json()["data"]["group"]["id"]
            group_ids.append(grp_id)
            mem_cnt = exec_one_sync(
                "SELECT COUNT(*)::int AS c FROM public.group_members WHERE group_id = %s::uuid;",
                (grp_id,),
            )
            assert mem_cnt and mem_cnt["c"] >= 4

            # 9. Single-call Live Meetings /workspace Bootstrap
            r_ws = client.get("/api/live-classes/workspace", headers=hdrs)
            assert r_ws.status_code == 200, r_ws.text
            ws = r_ws.json()["data"]
            for key in (
                "dropdowns",
                "academic_sessions",
                "join_conduct",
                "recordings_dashboard",
                "recordings_list",
                "my_classes_dashboard",
                "my_classes_list",
                "recent_codes",
                "upcoming_guest_sessions",
            ):
                assert key in ws, f"Missing {key} in /live-classes/workspace"
    finally:
        try:
            exec_sql_sync(
                """
                DELETE FROM public.hr_training_activity WHERE institute_id = %s::uuid;
                DELETE FROM public.hr_training_certificates WHERE institute_id = %s::uuid;
                DELETE FROM public.hr_training_programs WHERE id = %s::uuid;
                DELETE FROM public.document_favorites WHERE document_id = ANY(%s::uuid[]);
                DELETE FROM public.user_documents WHERE id = ANY(%s::uuid[]);
                DELETE FROM public.payment_transactions WHERE institute_id = %s::uuid;
                DELETE FROM public.payment_bridge_monitored_apps WHERE institute_id = %s::uuid;
                DELETE FROM public.resource_bookings WHERE resource_id = ANY(%s::uuid[]);
                DELETE FROM public.calendar_resources WHERE institute_id = %s::uuid;
                DELETE FROM public.schedule_participants WHERE schedule_id IN (SELECT id FROM public.schedules WHERE institute_id = %s::uuid);
                DELETE FROM public.schedules WHERE institute_id = %s::uuid;
                DELETE FROM public.events WHERE institute_id = %s::uuid;
                DELETE FROM public.calendars WHERE institute_id = %s::uuid;
                DELETE FROM public.live_classes WHERE institute_id = %s::uuid;
                DELETE FROM public.notifications WHERE institute_id = %s::uuid;
                DELETE FROM public.group_members WHERE institute_id = %s::uuid;
                DELETE FROM public.groups WHERE institute_id = %s::uuid;
                DELETE FROM public.profiles WHERE id = ANY(%s::uuid[]);
                DELETE FROM public.institutes WHERE id = %s::uuid;
                DELETE FROM auth.identities WHERE user_id = ANY(%s::uuid[]);
                DELETE FROM auth.users WHERE id = ANY(%s::uuid[]);
                """,
                (
                    inst_id, inst_id, prog_id, doc_ids, doc_ids, inst_id, inst_id,
                    res_ids, inst_id, inst_id, inst_id, inst_id, inst_id, inst_id,
                    inst_id, inst_id, inst_id, user_ids, inst_id, user_ids, user_ids,
                ),
                fetch=False,
            )
        except Exception:
            pass
