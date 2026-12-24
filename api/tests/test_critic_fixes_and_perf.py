"""Regression & performance tests covering Master Wave 1-4 security fixes and DB indexes."""

from __future__ import annotations

import inspect
import uuid

from fastapi.testclient import TestClient

from app.api import payment_bridge as pb_mod
from app.api import sms_gateway as sms_mod
from app.main import app
from app.services.db_pool import exec_sql_sync
from tests.e2e_auth_helper import owner_creds

client = TestClient(app)


def _owner_token() -> str:
    email, password = owner_creds()
    r = client.post("/api/platform/auth/login", json={"email": email, "password": password})
    assert r.status_code == 200, r.text
    return r.json()["data"]["token"]


def test_mfa_disable_requires_verification_code():
    """POST /api/platform/security/mfa/disable must reject empty or missing code."""
    tok = _owner_token()
    r_empty = client.post("/api/platform/security/mfa/disable", headers={"Authorization": f"Bearer {tok}"}, json={})
    assert r_empty.status_code == 400, f"Expected 400 without TOTP code, got {r_empty.status_code}: {r_empty.text}"

    r_bad = client.post(
        "/api/platform/security/mfa/disable",
        headers={"Authorization": f"Bearer {tok}"},
        json={"totp_code": "000000"},
    )
    assert r_bad.status_code == 400, r_bad.text


def test_ticket_attachment_delete_route_validates_uuids():
    """DELETE /api/platform/tickets/{id}/attachments/{att_id} returns 400 on malformed UUID and 404 when missing."""
    tok = _owner_token()
    hdr = {"Authorization": f"Bearer {tok}"}
    assert client.delete("/api/platform/tickets/not-uuid/attachments/not-uuid", headers=hdr).status_code == 400
    assert client.delete(f"/api/platform/tickets/{uuid.uuid4()}/attachments/{uuid.uuid4()}", headers=hdr).status_code == 404


def test_tenant_isolation_guards_present_in_payment_and_sms_hubs():
    """Verify tenant scoping in payment reconciliation & SMS ON CONFLICT clauses."""
    pb_src = inspect.getsource(pb_mod.verify_transaction_with_bank_evidence)
    assert pb_src.count("institute_id = %s") >= 3

    sms_send_src = inspect.getsource(sms_mod.send_sms)
    assert "sms_gateway_messages.institute_id = EXCLUDED.institute_id" in sms_send_src

    wh_src = inspect.getsource(sms_mod.forward_webhook_async)
    assert "enqueue_webhook_event" in wh_src


def test_migration_055_perf_indexes_present_in_master_db():
    """Verify all 5 performance indexes exist in shamiit-master-db."""
    rows = exec_sql_sync(
        """
        SELECT indexname FROM pg_indexes
        WHERE schemaname = 'public'
          AND indexname IN (
              'idx_it_tickets_status_priority_updated',
              'idx_it_tickets_institute_status_updated',
              'idx_it_tickets_active_sla_due',
              'idx_it_msg_ticket_type_created',
              'idx_central_sessions_active_id'
          );
        """
    )
    found = {r["indexname"] for r in (rows or [])}
    assert len(found) == 5, f"Expected all 5 perf indexes, found {found}"
