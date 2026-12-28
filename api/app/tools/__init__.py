"""SHAMIIT Master Enterprise & RAG Tools for AI Assistant with RBAC & non-destructive enforcement."""
from typing import Any, Dict, List, Optional, Sequence, Tuple
from app.tools.rag_tools import get_rag_tools
from app.tools.erp_enterprise_tools import get_erp_enterprise_tools
from app.middleware.auth import get_current_user_context

MUTATING_BLOCKED_TOOLS = {
    "create_razorpay_link",
    "send_whatsapp_message",
    "send_bulk_whatsapp",
    "control_classroom_device",
    "schedule_device_action",
    "create_notice",
    "auto_grade_homework",
    "submit_homework",
    "apply_leave",
    "upload_material",
}

TOOL_REQUIRED_PERMISSIONS: Dict[str, Tuple[str, ...]] = {
    "get_fee_collection_report": ("fee_management.screen.student_fees.view", "fees.view"),
    "get_pending_fee_students": ("fee_management.screen.student_fees.view", "fees.view"),
    "get_institute_attendance_summary": ("attendance.screen.main.view", "attendance.view"),
    "get_student_enrollment_overview": ("users.screen.main.view", "students.view"),
    "get_hostel_status_summary": ("hostel_mgmt.screen.main.view",),
    "get_library_status_summary": ("library_catalog.screen.main.view",),
    "get_transport_fleet_summary": ("bus_tracking.screen.vehicles.view",),
    "get_hr_staff_summary": ("hr_suite.screen.overview.view", "staff_payroll.screen.staff_registry.view"),
    "draft_institute_notice": ("notices.screen.main.view",),
    "correlate_attendance_and_fees": ("fee_management.screen.student_fees.view", "attendance.screen.main.view"),
    "search_curriculum": (),
    "get_institute_info": (),
}

ROLE_TOOLS: Dict[str, List[str]] = {
    "super_admin": ["*"],
    "platform_owner": ["*"],
    "company_owner": ["*"],
    "admin": ["*"],
    "hr": ["get_hr_staff_summary", "get_institute_attendance_summary", "draft_institute_notice", "get_institute_info"],
    "operations": ["get_institute_attendance_summary", "get_transport_fleet_summary", "get_hostel_status_summary", "get_institute_info"],
    "staff": ["get_institute_info", "search_curriculum"],
    "guest": ["search_curriculum", "get_institute_info"],
}


def get_all_tools(institute_id: str) -> list:
    raw = [
        *get_rag_tools(institute_id),
        *get_erp_enterprise_tools(institute_id),
    ]
    deduped = []
    seen = set()
    for t in raw:
        if t.name not in seen:
            seen.add(t.name)
            deduped.append(t)
    return deduped


def _has_user_perm(user: Optional[Dict[str, Any]], req_perms: Sequence[str], role_is_wildcard: bool) -> bool:
    if not req_perms or not user or not isinstance(user, dict):
        return True
    denied = set(user.get("denied_permissions") or [])
    if any(p in denied for p in req_perms):
        return False
    if user.get("is_platform_owner") or user.get("is_company_owner") or user.get("is_system_root"):
        return True
    perms = set(user.get("permissions") or [])
    if "*" in perms:
        return True
    if perms:
        return any(p in perms for p in req_perms)
    return role_is_wildcard


def filter_tools_by_role(
    tools: list,
    role: str,
    institute_id: str,
    query: str = "",
    user: Optional[Dict[str, Any]] = None,
) -> list:
    ctx_user = user if isinstance(user, dict) else get_current_user_context()
    eff_role = (ctx_user.get("role") if ctx_user and ctx_user.get("role") else role) or "guest"
    raw_role = eff_role.lower().strip().replace("-", "_").replace(" ", "_")
    allowed = ROLE_TOOLS.get(raw_role) or ROLE_TOOLS.get("guest") or []
    role_is_wildcard = "*" in allowed
    filtered = []
    for t in tools:
        tname = getattr(t, "name", "")
        if not tname or tname in MUTATING_BLOCKED_TOOLS:
            continue
        req_perms = TOOL_REQUIRED_PERMISSIONS.get(tname, ())
        if not role_is_wildcard and tname not in allowed:
            if not (ctx_user and req_perms and any(p in (ctx_user.get("permissions") or []) for p in req_perms)):
                continue
        if not _has_user_perm(ctx_user, req_perms, role_is_wildcard):
            continue
        filtered.append(t)
    seen = {}
    for t in filtered:
        seen.setdefault(t.name, t)
    return list(seen.values())[:18]
