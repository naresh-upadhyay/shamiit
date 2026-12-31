import inspect
from app.main import app


def test_approval_routes_and_sp_contracts_registered():
    paths = {getattr(r, "path", "") for r in app.routes}
    assert "/api/platform/approvals/pending" in paths
    assert "/api/platform/compat/v1-work/items/{item_id}/transition" in paths
    assert "/api/platform/compat/schedules/{schedule_id}/decision" in paths
    assert "/api/finance/vouchers/{voucher_id}/decide" in paths
    assert "/api/hr/policies/{policy_id}/approve" in paths
    assert "/api/hr/policies/{policy_id}/reject" in paths
    assert "/api/schedules/{schedule_id}/decision" in paths
    assert "/api/documents/{doc_id}/approve" in paths
    assert "/api/documents/{doc_id}/reject" in paths
    assert "/api/space-bookings/decision/{booking_id}" in paths
    assert "/api/v1/xp/goals/{goal_id}/milestones/{milestone_id}/approve" in paths
    assert "/api/v1/xp/goals/{goal_id}/milestones/{milestone_id}/reject" in paths


def test_finance_decide_voucher_accepts_decision_key_and_header():
    from app.api.finance import decide_voucher

    src = inspect.getsource(decide_voucher)
    assert 'payload.get("decision")' in src
    assert "x-institute-id" in src.lower()


def test_compat_work_and_schedule_delegate_to_sps():
    from app.platform.compat import compat_work_transition, compat_cal_decide_schedule
    from app.api.leaderboard_xp_modules import reject_goal_milestone

    src = inspect.getsource(compat_work_transition)
    assert "fn_platform_compat_work_transition" in src
    assert 'payload.get("notes")' in src
    assert "fn_calendar_decide_schedule" in inspect.getsource(compat_cal_decide_schedule)
    assert "fn_xp_reject_milestone" in inspect.getsource(reject_goal_milestone)


def test_hr_calendar_documents_use_stored_procedures():
    from app.api.hr_documents import approve_policy, reject_policy
    from app.api.calendar import decide_schedule_approval
    from app.api.documents import approve_document, reject_document

    assert "fn_hr_decide_policy" in inspect.getsource(approve_policy)
    assert "fn_hr_decide_policy" in inspect.getsource(reject_policy)
    assert "fn_calendar_decide_schedule" in inspect.getsource(decide_schedule_approval)
    assert "?event_id=" in inspect.getsource(decide_schedule_approval)
    assert "fn_decide_document_approval" in inspect.getsource(approve_document)
    assert "fn_decide_document_approval" in inspect.getsource(reject_document)
    assert "?doc_id=" in inspect.getsource(approve_document)
    assert "da.created_at" not in inspect.getsource(approve_document)
