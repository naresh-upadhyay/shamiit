"""
Company Team Leaderboard & XP System + Internal Company HR Operations.
"""
from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from app.core.security import get_current_user, require_permission
from app.services.db_pool import exec_one, exec_sql

router = APIRouter(prefix="/api", tags=["Leaderboard & Company HR"])


class AwardXpRequest(BaseModel):
    user_id: str
    category: str = "milestone"
    title: str
    xp_delta: int


class HrEmployeeRequest(BaseModel):
    full_name: str
    email: str
    department: str = "Partner Success"
    designation: str = "Partner Success Manager"
    employment_type: str = "full_time"
    monthly_salary: float = 0


class HrJobRequest(BaseModel):
    title: str
    department: str
    location: str = "Remote / Hybrid"
    employment_type: str = "Full Time"
    openings: int = 1
    description: str = ""


class HrPolicyRequest(BaseModel):
    title: str
    category: str = "Security & Compliance"
    version: str = "1.0"
    summary: str = ""


# ---------------- Leaderboard & XP ----------------
@router.get("/leaderboard/overview")
async def get_leaderboard_overview(user: dict = Depends(require_permission("platform.leaderboard.read", "platform.leaderboard.crud.read", "platform.leaderboard.tab.overview.view", "platform.leaderboard.tab.rankings.view"))):
    rankings = await exec_sql(
        """
        SELECT u.id::text AS user_id, u.full_name, u.department, u.designation,
               COALESCE(x.total_xp, 0) AS total_xp,
               COALESCE(x.monthly_xp, 0) AS monthly_xp,
               COALESCE(x.current_level, 1) AS current_level,
               COALESCE(x.streak_days, 0) AS streak_days,
               l.name AS level_name, l.badge_emoji, l.color_hex
        FROM public.master_users u
        LEFT JOIN public.team_xp_profiles x ON x.user_id = u.id
        LEFT JOIN public.leaderboard_levels l ON l.level_number = COALESCE(x.current_level, 1)
        WHERE u.deleted_at IS NULL AND u.status = 'active'
        ORDER BY total_xp DESC, u.full_name ASC;
        """
    )
    levels = await exec_sql("SELECT id::text, level_number, name, min_xp, badge_emoji, color_hex FROM public.leaderboard_levels ORDER BY level_number;")
    badges = await exec_sql("SELECT id::text, code, title, description, icon_emoji, category, xp_reward FROM public.leaderboard_badges WHERE is_active = TRUE ORDER BY xp_reward DESC;")
    events = await exec_sql(
        """
        SELECT e.id::text, e.user_id::text, u.full_name AS recipient_name, e.category, e.title, e.xp_delta, e.created_at
        FROM public.leaderboard_xp_events e
        JOIN public.master_users u ON u.id = e.user_id
        ORDER BY e.created_at DESC
        LIMIT 30;
        """
    )
    return {
        "success": True,
        "data": {
            "rankings": rankings,
            "levels": levels,
            "badges": badges,
            "recent_events": events,
        },
    }


@router.post("/leaderboard/award-xp")
async def award_team_xp(
    body: AwardXpRequest,
    user: dict = Depends(require_permission("platform.leaderboard.crud.create")),
):
    if body.xp_delta == 0:
        raise HTTPException(status_code=400, detail="xp_delta cannot be zero")
    res = await exec_one(
        "SELECT * FROM public.sp_award_team_xp(%s::uuid, %s::uuid, %s, %s, %s, 'manual', NULL);",
        (body.user_id, user["id"], body.category, body.title.strip(), body.xp_delta),
    )
    try:
        from app.services.notification_hub import emit_notification
        await emit_notification(
            title=f"XP Awarded (+{body.xp_delta} XP): {body.title.strip()}",
            message=f"{user.get('full_name') or user.get('email')} awarded you {body.xp_delta} XP ({body.category}).",
            notif_type="leaderboard_xp",
            category="Recognition",
            priority="normal",
            user_id=body.user_id,
            action_url="/platform/leaderboard",
            portal_scope="platform",
            actor_id=str(user["id"]),
            actor_name=user.get("full_name"),
        )
    except Exception:
        pass
    return {"success": True, "data": res}


# ---------------- Internal Company HR Suite ----------------
@router.get("/hr/overview")
async def get_hr_overview(user: dict = Depends(require_permission("platform.hr.read", "platform.hr.crud.read"))):
    employees = await exec_sql("SELECT id::text, employee_code, full_name, email, department, designation, employment_type, status, monthly_salary, joined_on FROM public.hr_employees ORDER BY employee_code;")
    jobs = await exec_sql("SELECT id::text, title, department, location, employment_type, openings, status, description, created_at FROM public.hr_recruitment_jobs ORDER BY created_at DESC;")
    policies = await exec_sql("SELECT id::text, policy_code, title, COALESCE(category_name, 'General') AS category, COALESCE(current_version, '1.0') AS version, COALESCE(description, '') AS summary, acknowledgement_mandatory AS is_mandatory, effective_date FROM public.hr_policies WHERE deleted_at IS NULL ORDER BY created_at DESC;")
    return {"success": True, "data": {"employees": employees, "jobs": jobs, "policies": policies}}


@router.post("/hr/employees")
async def add_hr_employee(body: HrEmployeeRequest, user: dict = Depends(require_permission("platform.hr.crud.create"))):
    emp_count = await exec_one("SELECT COUNT(*) AS cnt FROM public.hr_employees;")
    code = f"SHM-{100 + int((emp_count or {}).get('cnt') or 0) + 1}"
    row = await exec_one(
        """
        INSERT INTO public.hr_employees (employee_code, full_name, email, department, designation, employment_type, monthly_salary)
        VALUES (%s, %s, %s, %s, %s, %s, %s)
        RETURNING id::text, employee_code, full_name, email, department, designation, status;
        """,
        (code, body.full_name.strip(), body.email.strip().lower(), body.department, body.designation, body.employment_type, body.monthly_salary),
    )
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="hr_and_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN"),
            title=f"New Team Member Added: {body.full_name.strip()}",
            message=f"{body.full_name.strip()} joined {body.department} as {body.designation} ({code}).",
            notif_type="hr_onboarding",
            category="HR",
            priority="normal",
            reference_id=(row or {}).get("id"),
            reference_type="hr_document",
            action_url="/platform/hr/overview",
            exclude_user_id=str(user["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": row}


@router.post("/hr/company-jobs")
async def create_hr_job(body: HrJobRequest, user: dict = Depends(require_permission("platform.hr.crud.create"))):
    row = await exec_one(
        """
        INSERT INTO public.hr_recruitment_jobs (title, department, location, employment_type, openings, description)
        VALUES (%s, %s, %s, %s, %s, %s)
        RETURNING id::text, title, department, location, status, openings;
        """,
        (body.title.strip(), body.department, body.location, body.employment_type, body.openings, body.description),
    )
    return {"success": True, "data": row}


@router.post("/hr/company-policies")
async def create_hr_policy(body: HrPolicyRequest, user: dict = Depends(require_permission("platform.hr.crud.create"))):
    import secrets as _sec
    inst_id = str(user.get("institute_id") or "").strip()
    if not inst_id:
        raise HTTPException(status_code=403, detail="Organization context required")
    pcode = f"POL-{1000 + _sec.randbelow(8999)}"
    row = await exec_one(
        """
        INSERT INTO public.hr_policies (institute_id, policy_code, title, category_name, current_version, description, status, effective_date)
        VALUES (%s::uuid, %s, %s, %s, %s, %s, 'PUBLISHED', CURRENT_DATE)
        RETURNING id::text, policy_code, title, category_name AS category, current_version AS version, effective_date;
        """,
        (inst_id, pcode, body.title.strip(), body.category, body.version, body.summary),
    )
    try:
        from app.services.notification_hub import emit_company_usecase_notifications
        await emit_company_usecase_notifications(
            topic="hr_and_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "AUDITOR", "TECHNICAL_ADMIN", "BILLING_MANAGER", "PLATFORM_SUPPORT"),
            title=f"Company Policy Published: {body.title.strip()}",
            message=f"{pcode} v{body.version} ({body.category}) is now active for review.",
            notif_type="hr_policy",
            category="HR",
            priority="normal",
            reference_id=(row or {}).get("id"),
            reference_type="hr_policy",
            action_url="/platform/hr/policies",
            exclude_user_id=str(user["id"]),
        )
    except Exception:
        pass
    return {"success": True, "data": row}
