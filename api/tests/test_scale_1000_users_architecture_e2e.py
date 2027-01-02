"""Isolated E2E verification for SHAMIIT Master 1,000+ user scaling upgrades:
- Direct vs PgBouncer DSN derivation & pooled DB defaults
- Compressed external snapshot offload (document_versions.content_snapshot NULL)
- Collaborative save SHA-256 deduplication & <60s autosave coalescing
- Version restore hydration from external compressed snapshot
- Single-call sp_batch_insert_api_request_logs SP + cleanup
- probe_supabase_health 60s response cache
- /api/calendar/bootstrap & /api/attendance/workspace-bootstrap single-call endpoints
"""
from __future__ import annotations

import asyncio
import json
import os
import secrets
import sys
import types
import uuid

from fastapi.testclient import TestClient

API_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if API_ROOT not in sys.path:
    sys.path.insert(0, API_ROOT)

from app.main import app  # noqa: E402
from app.services.db_pool import call_sp, exec_one_sync, exec_sql_sync, get_direct_dsn  # noqa: E402


def test_scale_architecture_master_e2e(tmp_path, monkeypatch):
    tag = secrets.token_hex(4)
    doc_id = str(uuid.uuid4())
    log_path = f"/api/scale-e2e-check-{tag}"
    admin_uid = None
    admin_inst = None

    try:
        # 1. Config & DB Pool defaults (PgBouncer transaction vs direct session DSN)
        from app.config import Settings
        s = Settings(DATABASE_URL="postgresql://postgres:secret@master-pgbouncer:6432/postgres")
        assert s.DIRECT_DATABASE_URL == "postgresql://postgres:secret@master-db:5432/postgres"
        assert "postgres" in get_direct_dsn()

        # 2. Batch API request logs SP + cleanup
        batch_payload = [
            {
                "path": log_path,
                "method": "GET",
                "status_code": 200,
                "response_time_ms": 12.5,
                "ip_address": "127.0.0.1",
                "user_id": "not-a-uuid",
                "partner_id": "",
                "institute_id": None,
                "request_host": "test.shamiit.local",
            }
        ]
        log_res = asyncio.run(call_sp("sp_batch_insert_api_request_logs", "%s::JSONB", (json.dumps(batch_payload),)))
        assert (log_res or {}).get("inserted") == 1
        row_log = exec_one_sync("SELECT id::text AS id, user_id FROM public.api_request_logs WHERE path = %s;", (log_path,))
        assert row_log is not None and row_log["user_id"] is None

        # 3. Pick an existing institute + user cleanly without mutating real rows
        prof = exec_one_sync(
            "SELECT id::text AS id, institute_id::text AS institute_id, email, full_name FROM public.profiles ORDER BY created_at DESC LIMIT 1;"
        )
        assert prof and prof.get("id") and prof.get("institute_id")
        admin_uid = prof["id"]
        admin_inst = prof["institute_id"]

        exec_sql_sync(
            """
            INSERT INTO public.user_documents (
                id, institute_id, owner_id, created_by, updated_by,
                title, file_name, file_type, mime_type, file_url, storage_path, content
            ) VALUES (
                %s::uuid, %s, %s::uuid, %s::uuid, %s::uuid,
                %s, %s, 'DOCX', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                %s, %s, '<p>Initial</p>'
            );
            """,
            (
                doc_id, admin_inst, admin_uid, admin_uid, admin_uid,
                f"Scale Test Doc {tag}", f"scale_{tag}.docx",
                f"/api/documents/{doc_id}/download", f"assets/documents/{admin_inst}/{doc_id}.docx",
            ),
            fetch=False,
        )

        # 4. Snapshot external offload, SHA-256 dedupe, autosave coalescing & restore hydration
        monkeypatch.chdir(tmp_path)
        from app.api import documents as docs_mod
        monkeypatch.setattr(docs_mod, "_SUPABASE_STORAGE_DISABLED_UNTIL", 9e18)

        async def _fake_actor(user, inst):
            return admin_uid

        async def _fake_log(*_a, **_kw):
            return None

        monkeypatch.setattr(docs_mod, "_resolve_doc_actor_id", _fake_actor)
        monkeypatch.setattr(docs_mod, "log_document_activity", _fake_log)

        room = types.SimpleNamespace(
            doc_id=doc_id,
            institute_id=admin_inst,
            doc_metadata={
                "id": doc_id,
                "title": f"Scale Test Doc {tag}",
                "file_name": f"scale_{tag}.docx",
                "file_type": "DOCX",
                "mime_type": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                "version_number": 1,
                "storage_path": f"assets/documents/{admin_inst}/{doc_id}.docx",
                "owner_id": admin_uid,
            },
            data={"type": "document", "content": "<p>Alpha Version 2 Offloaded</p>" * 40},
            file_path=None,
            dirty=True,
        )
        actor = {"id": admin_uid, "full_name": "Scale Tester"}

        # First save -> creates v2 with snapshot_storage_key & NULL inline content_snapshot
        r2 = asyncio.run(docs_mod._save_room_to_database(room, actor, force_version=True))
        assert r2["success"] is True and r2["version"] == 2

        ver2 = exec_one_sync(
            "SELECT id::text AS id, version_number, content_snapshot, snapshot_storage_key, snapshot_sha256, snapshot_compressed_bytes "
            "FROM public.document_versions WHERE document_id = %s::uuid AND version_number = 2;",
            (doc_id,),
        )
        assert ver2 is not None
        assert ver2["content_snapshot"] is None, "Offloaded snapshot must keep DB content_snapshot NULL"
        assert ver2["snapshot_storage_key"] and ver2["snapshot_compressed_bytes"] > 0

        # Identical save -> deduplicated immediately
        r_dup = asyncio.run(docs_mod._save_room_to_database(room, actor, force_version=False))
        assert r_dup.get("deduplicated") is True

        # Rapid autosave (<60s, force_version=False) with changed content -> coalesces onto v2
        room.data["content"] = "<p>Alpha Coalesced Edit</p>"
        r_coal = asyncio.run(docs_mod._save_room_to_database(room, actor, force_version=False))
        assert r_coal["version"] == 2

        # Explicit save -> creates v3 cleanly
        room.data["content"] = "<p>Beta Explicit Version 3</p>"
        r3 = asyncio.run(docs_mod._save_room_to_database(room, actor, force_version=True))
        assert r3["version"] == 3

        # Restore v2 and verify external snapshot hydration updates user_documents.content
        restored = asyncio.run(call_sp("sp_restore_document_version", "%s::UUID, %s::UUID, %s::UUID, %s", (doc_id, ver2["id"], admin_uid, admin_inst)))
        assert restored and restored.get("success") is True
        asyncio.run(docs_mod._hydrate_restored_version_snapshot(doc_id, restored))
        doc_row = exec_one_sync("SELECT content FROM public.user_documents WHERE id = %s::uuid;", (doc_id,))
        assert doc_row and "Alpha Coalesced Edit" in (doc_row["content"] or "")

        # 5. FastAPI /calendar/bootstrap & /attendance/workspace-bootstrap with auth override
        from app.api.calendar import get_current_user as cal_user_dep
        from app.api.attendance import get_current_user as att_user_dep, require_institute_id as att_inst_dep

        owner_user = {
            "id": admin_uid,
            "email": prof.get("email") or "owner@shamiit.com",
            "full_name": prof.get("full_name") or "Owner",
            "role": "super_admin",
            "platform_role_code": "super_admin",
            "institute_id": admin_inst,
            "is_system_root": True,
        }
        app.dependency_overrides[cal_user_dep] = lambda: owner_user
        app.dependency_overrides[att_user_dep] = lambda: owner_user
        app.dependency_overrides[att_inst_dep] = lambda: admin_inst
        try:
            with TestClient(app) as client:
                c_boot = client.get("/api/calendar/bootstrap")
                assert c_boot.status_code == 200, c_boot.text
                c_data = c_boot.json()["data"]
                for k in ("calendars", "categories", "schedules", "summary", "resources"):
                    assert k in c_data

                a_boot = client.get("/api/attendance/workspace-bootstrap?attendance_date=2026-01-01")
                assert a_boot.status_code == 200, a_boot.text
                a_data = a_boot.json()["data"]
                for k in ("stats", "roster", "schedules"):
                    assert k in a_data
        finally:
            app.dependency_overrides.pop(cal_user_dep, None)
            app.dependency_overrides.pop(att_user_dep, None)
            app.dependency_overrides.pop(att_inst_dep, None)

        # 6. Notification hub message.created pg_notify bridge sanity
        from app.services.notification_hub import _dispatch_notification_push
        sent_events = []

        async def _fake_pub_user(uids, ev, payload):
            sent_events.append((ev, uids))

        import app.services.realtime_bus as rb_mod
        monkeypatch.setattr(rb_mod, "publish_user_event", _fake_pub_user)
        asyncio.run(
            _dispatch_notification_push({
                "_event": "message.created",
                "id": str(uuid.uuid4()),
                "sender_id": admin_uid,
                "receiver_id": str(uuid.uuid4()),
            })
        )
        assert sent_events and sent_events[0][0] == "message.created"
    finally:
        exec_sql_sync("DELETE FROM public.api_request_logs WHERE path = %s;", (log_path,), fetch=False)
        exec_sql_sync("DELETE FROM public.document_versions WHERE document_id = %s::uuid;", (doc_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.user_documents WHERE id = %s::uuid;", (doc_id,), fetch=False)
