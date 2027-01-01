"""
E2E Verification: Event-Driven Notification Push (pg_notify + Redis NX dedupe),
Slow-Route Optimization, Live-Chat Non-Profile Actor FK Fix & Work Compat SPs
==============================================================================
"""
from __future__ import annotations

import json
import os
import select
import uuid
import psycopg2
from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"
from app.config import settings  # noqa: E402
from app.main import app  # noqa: E402
from app.core.platform_security import invalidate_platform_identity_cache  # noqa: E402
from app.services.db_pool import call_sp, exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _owner_login(client: TestClient) -> tuple[dict, str, str]:
    em, pw = owner_creds()
    r = client.post("/api/auth/login", json={"email": em, "password": pw})
    assert r.status_code == 200, r.text
    data = r.json()["data"]
    return {"Authorization": f"Bearer {data['access_token']}"}, str(data["user"]["id"]), data["access_token"]


def test_pg_notify_trigger_and_tracked_notification_dedupe():
    tag = uuid.uuid4().hex[:8]
    dedupe_key = f"e2e_evt_{tag}"
    created_notif_ids: list[str] = []

    # Open dedicated LISTEN connection to verify Postgres AFTER INSERT trigger emits pg_notify
    listen_conn = psycopg2.connect(settings.DATABASE_URL)
    listen_conn.autocommit = True
    listen_cur = listen_conn.cursor()
    listen_cur.execute("LISTEN notification_created;")

    try:
        # Pick any active user to avoid FK violations if recipient_user_id has constraints
        urows = exec_sql_sync("SELECT id::text AS id FROM public.platform_users WHERE status = 'active' LIMIT 1;")
        assert urows, "Expected active platform_user"
        uid = urows[0]["id"]

        # 1. First tracked emission must insert row and return was_created=True
        rows1 = exec_sql_sync(
            """
            SELECT notification_id::text AS notification_id, was_created
            FROM public.fn_emit_notification_tracked(
                NULL::uuid, %s::uuid, 'Event Queue Alert', %s,
                'e2e_test', 'General', 'medium', NULL::uuid, 'e2e_ref', '/platform/work/board',
                'platform', NULL::uuid, NULL::text, NULL::uuid, %s::jsonb, %s
            );
            """,
            (uid, f"Body {tag}", json.dumps({"tag": tag}), dedupe_key),
        )
        assert rows1 and rows1[0]["was_created"] is True
        nid = rows1[0]["notification_id"]
        created_notif_ids.append(nid)

        # Drain pg_notify channel and confirm matching notification_created payload arrived
        received_payload = None
        for _ in range(10):
            if select.select([listen_conn], [], [], 0.5) != ([], [], []):
                listen_conn.poll()
                while listen_conn.notifies:
                    note = listen_conn.notifies.pop(0)
                    parsed = json.loads(note.payload)
                    if parsed.get("id") == nid:
                        received_payload = parsed
                        break
            if received_payload:
                break
        assert received_payload is not None, "Expected Postgres pg_notify('notification_created') on insert"
        assert received_payload["user_id"] == uid
        assert received_payload["title"] == "Event Queue Alert"
        assert received_payload["action_url"] == "/platform/work/board"

        # 2. Second emission with identical dedupe_key must return was_created=False & same id
        rows2 = exec_sql_sync(
            """
            SELECT notification_id::text AS notification_id, was_created
            FROM public.fn_emit_notification_tracked(
                NULL::uuid, %s::uuid, 'Event Queue Alert Updated', %s,
                'e2e_test', 'General', 'medium', NULL::uuid, 'e2e_ref', '/platform/work/board',
                'platform', NULL::uuid, NULL::text, NULL::uuid, %s::jsonb, %s
            );
            """,
            (uid, f"Body 2 {tag}", json.dumps({"tag": tag}), dedupe_key),
        )
        assert rows2 and rows2[0]["notification_id"] == nid
        assert rows2[0]["was_created"] is False

        # Ensure NO second notification_created notify arrived for the dedupe update
        extra_hit = False
        if select.select([listen_conn], [], [], 0.3) != ([], [], []):
            listen_conn.poll()
            for note in listen_conn.notifies:
                if json.loads(note.payload).get("id") == nid:
                    extra_hit = True
        assert extra_hit is False, "Deduped update must NOT fire INSERT pg_notify trigger"

        # 3. Role tracked emitter returns created_count > 0 once and 0 when deduped
        role_dedupe = f"e2e_role_evt_{tag}"
        r1 = exec_sql_sync(
            """
            SELECT public.fn_emit_platform_role_notifications_tracked(
                NULL::text, ARRAY['PLATFORM_OWNER']::TEXT[], ARRAY[]::TEXT[],
                'Role Alert', %s, 'e2e_role_alert', 'Platform', 'normal',
                NULL::uuid, 'e2e_ref', '/platform/overview', NULL::uuid, NULL::uuid, '{}'::JSONB, %s
            ) AS cnt;
            """,
            (f"Role msg {tag}", role_dedupe),
        )
        assert r1 and int(r1[0]["cnt"]) >= 1
        r2 = exec_sql_sync(
            """
            SELECT public.fn_emit_platform_role_notifications_tracked(
                NULL::text, ARRAY['PLATFORM_OWNER']::TEXT[], ARRAY[]::TEXT[],
                'Role Alert', %s, 'e2e_role_alert', 'Platform', 'normal',
                NULL::uuid, 'e2e_ref', '/platform/overview', NULL::uuid, NULL::uuid, '{}'::JSONB, %s
            ) AS cnt;
            """,
            (f"Role msg {tag}", role_dedupe),
        )
        assert r2 and int(r2[0]["cnt"]) == 0
    finally:
        try:
            listen_cur.close()
            listen_conn.close()
        except Exception:
            pass
        if created_notif_ids:
            exec_sql_sync("DELETE FROM public.notifications WHERE id = ANY(%s::uuid[]);", (created_notif_ids,), fetch=False)
        exec_sql_sync("DELETE FROM public.notifications WHERE dedupe_key LIKE %s;", (f"e2e_role_evt_{tag}:%",), fetch=False)


def test_gateway_overview_livechat_fk_work_compat_and_docs_perf_e2e():
    tag = uuid.uuid4().hex[:8]
    created_work_ids: list[str] = []
    created_doc_ids: list[str] = []

    with TestClient(app) as client:
        hdrs, uid, _ = _owner_login(client)
        orig_cfg_rows = exec_sql_sync("SELECT id, institute_id, draft_config, updated_by FROM public.live_chat_configs LIMIT 1;")
        orig_draft = orig_cfg_rows[0]["draft_config"] if orig_cfg_rows else None
        orig_updated_by = orig_cfg_rows[0]["updated_by"] if orig_cfg_rows else None
        orig_inst_id = orig_cfg_rows[0]["institute_id"] if orig_cfg_rows else None

        try:
            # 1. Bounded 7d API Gateway Overview SP works cleanly
            gw_rows = exec_sql_sync("SELECT public.fn_platform_get_api_gateway_overview() AS res;")
            assert gw_rows and isinstance(gw_rows[0]["res"], dict)

            # 2. Live-Chat config draft SP handles non-profile UUIDs safely (no 500 FK crash)
            fake_actor = str(uuid.uuid4())
            if orig_inst_id:
                cfg_res = client.portal.call(
                    call_sp,
                    "fn_lc_admin_save_config_draft",
                    "%s::uuid, %s::uuid, %s::jsonb",
                    (str(orig_inst_id), fake_actor, json.dumps(orig_draft or {"widget_title": "Test"})),
                )
                assert cfg_res is not None

            # Also verify HTTP PUT /api/live-chat/admin/config/draft returns 200
            put_cfg = client.put(
                "/api/live-chat/admin/config/draft",
                headers=hdrs,
                json={"config": orig_draft or {"widget_title": "SHAMIIT Concierge"}},
            )
            assert put_cfg.status_code == 200, put_cfg.text

            # 3. Cached compat endpoints & Work Item detail SP
            for path in (
                "/api/platform/compat/v1-work/boards",
                "/api/platform/compat/v1-work/sprints",
                "/api/platform/compat/v1-work/teams",
                "/api/platform/compat/v1-work/users",
                "/api/platform/compat/v1-work/academic-options",
                "/api/platform/compat/users/blocked",
                "/api/platform/compat/v1-lookups/code/WORK_BOARD",
            ):
                resp = client.get(path, headers=hdrs)
                assert resp.status_code == 200, (path, resp.text)

            # Create & fetch single work item via fn_platform_compat_work_item_detail
            w_create = client.post(
                "/api/platform/compat/v1-work/items",
                headers=hdrs,
                json={"title": f"Perf E2E Task {tag}", "work_type": "task", "priority": "medium"},
            )
            assert w_create.status_code in (200, 201), w_create.text
            w_body = w_create.json()
            w_id = str((w_body.get("data") or w_body.get("item") or w_body)["id"])
            created_work_ids.append(w_id)

            w_get = client.get(f"/api/platform/compat/v1-work/items/{w_id}", headers=hdrs)
            assert w_get.status_code == 200, w_get.text
            w_get_body = w_get.json()
            assert (w_get_body.get("data") or w_get_body.get("item") or w_get_body)["id"] == w_id

            # 4. Documents GET & /versions omit heavy content_snapshot blobs
            d_create = client.post(
                "/api/documents/save-ai",
                headers=hdrs,
                json={
                    "title": f"Perf Doc {tag}",
                    "content": "Initial snapshot payload",
                    "description": "Perf test",
                },
            )
            assert d_create.status_code in (200, 201), d_create.text
            d_body = d_create.json()
            d_id = str(d_body["data"]["document"]["id"])
            created_doc_ids.append(d_id)

            exec_sql_sync(
                """
                INSERT INTO public.document_versions (
                    id, document_id, version_number, file_url, file_name, file_size,
                    change_summary, content_snapshot, created_at
                )
                VALUES (
                    gen_random_uuid(), %s::uuid, 2, %s, %s, 1024,
                    'v2-e2e', %s::jsonb, NOW()
                );
                """,
                (d_id, f"/api/documents/{d_id}/download?v=2", f"perf_{tag}.docx", json.dumps({"html": "<p>Heavy blob</p>" * 200})),
                fetch=False,
            )
            d_get = client.get(f"/api/documents/{d_id}", headers=hdrs)
            assert d_get.status_code == 200, d_get.text
            dg_body = d_get.json()
            doc_obj = (dg_body.get("data") or {}).get("document") or dg_body.get("document") or dg_body.get("data") or dg_body
            versions = doc_obj.get("versions") or []
            assert len(versions) >= 1, "Expected saved version metadata in document GET response"
            for v in versions:
                assert "content_snapshot" not in v, "Heavy content_snapshot must not be serialized in document GET versions list"
                assert v.get("has_snapshot") is True

            # 5. Platform identity cache invalidation helper sanity
            client.portal.call(invalidate_platform_identity_cache, uid)
            me = client.get("/api/platform/auth/me", headers=hdrs)
            assert me.status_code == 200, me.text
        finally:
            if orig_cfg_rows:
                exec_sql_sync(
                    "UPDATE public.live_chat_configs SET draft_config = %s::jsonb, updated_by = %s WHERE id = %s;",
                    (json.dumps(orig_draft), orig_updated_by, orig_cfg_rows[0]["id"]),
                    fetch=False,
                )
            if created_work_ids:
                exec_sql_sync("DELETE FROM public.platform_work_items WHERE id = ANY(%s::uuid[]);", (created_work_ids,), fetch=False)
            if created_doc_ids:
                exec_sql_sync("DELETE FROM public.document_versions WHERE document_id = ANY(%s::uuid[]);", (created_doc_ids,), fetch=False)
                exec_sql_sync("DELETE FROM public.user_documents WHERE id = ANY(%s::uuid[]);", (created_doc_ids,), fetch=False)
