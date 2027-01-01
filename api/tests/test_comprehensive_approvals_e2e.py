"""
Comprehensive E2E & Contract Test Suite for Master Approval Workflows (Migration 140)
"""
from __future__ import annotations

import inspect
import os
import pathlib
import uuid
from unittest.mock import AsyncMock, patch

from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"
from app.main import app  # noqa: E402
from app.middleware.auth import get_current_user  # noqa: E402
from app.platform.auth import get_platform_user  # noqa: E402


MIGRATION_140 = (
    pathlib.Path(__file__).resolve().parents[2]
    / "database"
    / "migrations"
    / "140_comprehensive_approval_workflows_and_governance.sql"
)


def _fake_admin():
    return {
        "id": str(uuid.uuid4()),
        "email": "owner@shamiit.com",
        "full_name": "Platform Owner",
        "role": "owner",
        "institute_id": "00000000-0000-0000-0000-000000000001",
        "is_platform_owner": True,
        "is_root_platform_owner": True,
        "permissions": ["*"],
    }


def test_master_all_new_approval_routes_registered():
    paths = {getattr(r, "path", "") for r in app.routes}
    assert "/api/admin/institutes/approvals/pending" in paths
    assert "/api/announcements/message-queue/{queue_id}/approve" in paths
    assert "/api/announcements/message-queue/{queue_id}/reject" in paths
    assert "/api/recruitment/offers/{id}/submit-approval" in paths
    assert "/api/recruitment/offers/{id}/approval" in paths
    assert "/api/maintenance/requests/{request_id}/cost-approval" in paths
    assert "/api/safety-compliance/incidents/{incident_id}/sign-off" in paths


def test_master_support_sessions_no_legacy_tables():
    from app.platform import support_sessions

    src = inspect.getsource(support_sessions)
    assert "fn_platform_get_support_approvers" in src
    assert "fn_platform_get_support_session_meta" in src
    assert "platform_users" not in src
    assert "platform_support_sessions" not in src


def test_master_notices_action_url_uses_platform_scope():
    from app.api import notices

    src = inspect.getsource(notices.approve_notice)
    assert "allow_self" in src
    assert "/platform/announcements?notice_id=" in src
    assert "fn_approve_reject_notice" in src


def test_master_migration_140_contains_required_objects():
    sql = MIGRATION_140.read_text(encoding="utf-8")
    for required in (
        "fn_platform_get_support_approvers",
        "fn_platform_get_support_session_meta",
        "fn_resolve_notification_action_url",
        "fn_get_pending_approvals_inbox",
        "fn_mq_decide_message",
        "fn_maintenance_decide_cost_approval",
        "fn_safety_sign_off_override",
        "p_allow_self_approve BOOLEAN DEFAULT FALSE",
        "/platform/offices?tab=1",
        "/platform/partners/hub?tab=1",
        "/platform/partners/hub?tab=2",
        "/platform/partners/hub?tab=3",
    ):
        assert required in sql, f"Missing {required} in migration 140"
    assert "RETURN '/admin/" not in sql, "Master notification URL resolver must never return /admin/ routes"


def test_master_http_approval_endpoints_e2e_mocked():
    fake_user = _fake_admin()
    app.dependency_overrides[get_current_user] = lambda: fake_user
    app.dependency_overrides[get_platform_user] = lambda: fake_user
    try:
        client = TestClient(app)
        qid = str(uuid.uuid4())
        oid = str(uuid.uuid4())
        mid = str(uuid.uuid4())
        sid = str(uuid.uuid4())

        with patch(
            "app.api.message_queue.exec_sql",
            new=AsyncMock(return_value=[{"res": {"success": True, "status": "QUEUED"}}]),
        ), patch(
            "app.api.message_queue._record_mq_audit",
            new=AsyncMock(return_value=None),
        ), patch(
            "app.api.message_queue.mq_ws_manager.broadcast",
            new=AsyncMock(return_value=None),
        ), patch(
            "app.api.message_queue.notify_worker_wakeup",
            return_value=None,
        ):
            r = client.post(
                f"/api/announcements/message-queue/{qid}/approve",
                json={"comments": "Looks good"},
            )
            assert r.status_code == 200, r.text
            assert r.json()["success"] is True

            r_bad = client.post(
                f"/api/announcements/message-queue/{qid}/reject",
                json={"reason": "  "},
            )
            assert r_bad.status_code == 400

            r_rej = client.post(
                f"/api/announcements/message-queue/{qid}/reject",
                json={"reason": "Invalid recipient filter"},
            )
            assert r_rej.status_code == 200, r_rej.text

        with patch(
            "app.api.maintenance.exec_sql",
            new=AsyncMock(return_value=[{"res": {"success": True, "status": "Resolved", "approval_status": "APPROVED"}}]),
        ):
            r_mc = client.post(
                f"/api/maintenance/requests/{mid}/cost-approval",
                json={"decision": "approve", "comments": "Verified vendor invoice"},
            )
            assert r_mc.status_code == 200, r_mc.text

        with patch(
            "app.api.maintenance.exec_sql",
            new=AsyncMock(return_value=[{"res": {"success": False, "status_code": 400, "error": "Rejection reason is mandatory"}}]),
        ):
            r_mc_bad = client.post(
                f"/api/maintenance/requests/{mid}/cost-approval",
                json={"decision": "reject", "comments": ""},
            )
            assert r_mc_bad.status_code == 400

        with patch(
            "app.api.safety_compliance.exec_sql",
            new=AsyncMock(return_value=[{"res": {"success": True, "sign_off_status": "SIGNED_OFF"}}]),
        ):
            r_sc = client.post(
                f"/api/safety-compliance/incidents/{sid}/sign-off",
                json={"trigger_emergency_override": True, "sign_off_notes": "Drills verified"},
            )
            assert r_sc.status_code == 200, r_sc.text

        with patch(
            "app.api.recruitment.exec_sql",
            new=AsyncMock(return_value=[{
                "id": oid,
                "institute_id": fake_user["institute_id"],
                "candidate_id": str(uuid.uuid4()),
                "job_id": str(uuid.uuid4()),
                "status": "Pending Approval",
                "req_by": str(uuid.uuid4()),
                "created_by": str(uuid.uuid4()),
            }]),
        ):
            r_send_blocked = client.post(f"/api/recruitment/offers/{oid}/send")
            assert r_send_blocked.status_code == 400

            r_app = client.post(
                f"/api/recruitment/offers/{oid}/approval",
                json={"decision": "approve", "notes": "Approved offer letter"},
            )
            assert r_app.status_code == 200, r_app.text
            assert r_app.json()["data"]["status"] == "Pending Approval" or r_app.json()["success"] is True
    finally:
        app.dependency_overrides.clear()
