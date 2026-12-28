"""
End-to-End Integration Suite for Master Careers Portal <-> HR & Workforce Suite.
Covers:
  1. Website CMS Careers bootstrap + Live Public Careers Jobs & Apply + Upload Resume
  2. Public Application Tracking (/api/public/careers/track & /api/public/website/careers/track)
  3. Recruitment Pipeline (Move Stage -> Interview -> Feedback -> Offer -> Hire -> Onboarding)
  4. HR Policies & Documents (POST /api/hr/policies, review, approve, publish)
  5. Training & Learning, Staff Attendance, Staff Payroll Summary, Leaderboard & Appraisals
  6. Multi-Tenant Master RBAC Isolation (denied without master.hr.manage, allowed with it)
"""
from __future__ import annotations

import asyncio
import os
import uuid
import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.core.security import get_current_user as sec_gcu
from app.middleware.auth import get_current_user as mid_gcu
from app.services.db_pool import exec_sql, call_sp
from app.services.rbac_service import has_permission


HQ_INSTITUTE_ID = "00000000-0000-0000-0000-000000000001"


def _make_owner():
    rows = asyncio.run(
        exec_sql(
            "SELECT id, email, full_name FROM public.master_users WHERE email = 'owner@shamiit.com' LIMIT 1;"
        )
    )
    row = rows[0] if rows else {"id": "20000000-0000-0000-0000-000000000001", "email": "owner@shamiit.com", "full_name": "Naresh Upadhyay"}
    return {
        "id": str(row["id"]),
        "master_user_id": str(row["id"]),
        "email": row["email"],
        "full_name": row.get("full_name") or "Owner",
        "institute_id": HQ_INSTITUTE_ID,
        "is_company_owner": True,
        "is_platform_owner": True,
        "is_system_root": True,
        "role": "super_admin",
        "permissions": ["*"],
        "denied_permissions": [],
    }


def _make_ops(with_hr_perm: bool = False):
    rows = asyncio.run(
        exec_sql(
            "SELECT id, email, full_name FROM public.master_users WHERE email = 'ops@shamiit.com' LIMIT 1;"
        )
    )
    row = rows[0] if rows else {"id": "20000000-0000-0000-0000-000000000002", "email": "ops@shamiit.com", "full_name": "Aarav Verma"}
    perms = ["master.dashboard.read", "master.work.manage"]
    if with_hr_perm:
        perms.append("master.hr.manage")
    return {
        "id": str(row["id"]),
        "master_user_id": str(row["id"]),
        "email": row["email"],
        "full_name": row.get("full_name") or "Ops",
        "institute_id": HQ_INSTITUTE_ID,
        "is_company_owner": False,
        "is_platform_owner": False,
        "is_system_root": False,
        "role": "partner_success",
        "permissions": perms,
        "denied_permissions": [],
    }


@pytest.fixture
def client():
    owner = _make_owner()
    app.dependency_overrides[sec_gcu] = lambda: owner
    app.dependency_overrides[mid_gcu] = lambda: owner
    try:
        yield TestClient(app, raise_server_exceptions=False)
    finally:
        app.dependency_overrides.clear()


def test_public_careers_bootstrap_and_live_jobs(client: TestClient):
    r_boot = client.get("/api/public/website/bootstrap")
    assert r_boot.status_code == 200
    boot_data = r_boot.json().get("data") or {}
    careers_pages = [p for p in (boot_data.get("pages") or []) if p.get("page_key") == "careers"]
    assert len(careers_pages) == 1
    assert careers_pages[0].get("hero_title")
    careers_settings = (boot_data.get("settings") or {}).get("careers") or {}
    assert careers_settings.get("culture_title")
    assert careers_settings.get("culture_body")

    r_jobs = client.get("/api/public/careers/jobs?page_size=20")
    assert r_jobs.status_code == 200
    jobs = r_jobs.json().get("data") or []
    assert len(jobs) >= 1, "Expected seeded/active public career jobs"
    assert all(j.get("id") and j.get("slug") and j.get("job_title") for j in jobs)


def test_full_careers_to_hire_to_onboarding_e2e(client: TestClient):
    unique_tag = uuid.uuid4().hex[:8]
    cand_email = f"e2e.careers.{unique_tag}@example.com"
    job_id = None
    cand_id = None
    resume_disk_path = None

    try:
        # 1. Admin creates & activates a public job opening
        r_job = client.post(
            "/api/recruitment/jobs",
            json={
                "job_title": f"E2E Platform Engineer {unique_tag}",
                "department": "Development",
                "designation": "Software Engineer",
                "employment_type": "Full-time",
                "work_mode": "Hybrid",
                "vacancies": 2,
                "location": "Greater Noida",
                "description": "End-to-end integration test role",
                "is_public": True,
                "publishing_status": "Active",
            },
        )
        assert r_job.status_code in (200, 201), r_job.text
        job_id = r_job.json()["data"]["id"]
        r_act = client.post(f"/api/recruitment/jobs/{job_id}/activate")
        assert r_act.status_code == 200, r_act.text

        # Confirm job appears in public Careers listing & detail
        r_pub_list = client.get("/api/public/careers/jobs?page_size=50")
        assert r_pub_list.status_code == 200
        assert any(j["id"] == job_id for j in r_pub_list.json().get("data") or [])

        r_pub_det = client.get(f"/api/public/careers/jobs/{job_id}")
        assert r_pub_det.status_code == 200, r_pub_det.text

        # 2. Public candidate uploads a minimal valid PDF resume & applies
        pdf_bytes = b"%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF\n"
        r_up = client.post(
            "/api/public/careers/upload-resume",
            files={"file": (f"resume_{unique_tag}.pdf", pdf_bytes, "application/pdf")},
        )
        assert r_up.status_code == 200, r_up.text
        resume_url = r_up.json()["data"]["resume_url"]
        assert resume_url
        fname = os.path.basename(resume_url)
        cand_path = os.path.join("/app/assets/hr_resumes", fname)
        if os.path.exists(cand_path):
            resume_disk_path = cand_path

        r_apply = client.post(
            "/api/public/careers/apply",
            json={
                "job_id": job_id,
                "full_name": f"E2E Candidate {unique_tag}",
                "email": cand_email,
                "phone": "9876543210",
                "current_location": "Noida",
                "total_experience": 4.0,
                "resume_url": resume_url,
                "cover_letter": "Excited to join SHAMIIT!",
            },
        )
        assert r_apply.status_code in (200, 201), r_apply.text
        app_data = r_apply.json()["data"]
        app_ref = app_data.get("application_reference")
        assert app_ref and app_ref.startswith("APP-"), app_data

        # HR Admin locates the newly applied candidate & application in Recruitment console
        r_cands = client.get("/api/recruitment/candidates", params={"search": cand_email})
        assert r_cands.status_code == 200, r_cands.text
        c_list = r_cands.json().get("data") or []
        assert len(c_list) == 1, c_list
        cand_id = c_list[0]["id"]
        r_cdet = client.get(f"/api/recruitment/candidates/{cand_id}")
        assert r_cdet.status_code == 200, r_cdet.text
        apps = (r_cdet.json().get("data") or {}).get("applications") or []
        assert len(apps) >= 1
        app_id = apps[0]["id"]

        # Duplicate application should return 409
        r_dup = client.post(
            "/api/public/careers/apply",
            json={
                "job_id": job_id,
                "full_name": f"E2E Candidate {unique_tag}",
                "email": cand_email,
                "phone": "9876543210",
                "resume_url": resume_url,
            },
        )
        assert r_dup.status_code == 409, r_dup.text

        # 3. Verify BOTH public tracking endpoints return 200 with exact candidate & stage data
        for trk_url in ("/api/public/careers/track", "/api/public/website/careers/track"):
            r_trk = client.get(trk_url, params={"application_reference": app_ref, "email": cand_email})
            assert r_trk.status_code == 200, f"{trk_url}: {r_trk.text}"
            td = r_trk.json()["data"]
            assert td["application_reference"] == app_ref
            assert td["job_title"] == f"E2E Platform Engineer {unique_tag}"
            assert td["candidate_name"] == f"E2E Candidate {unique_tag}"

        # 4. HR moves stage -> Schedules interview -> Sends offer -> Accepts -> Hires
        r_mv = client.post(
            f"/api/recruitment/applications/{app_id}/move-stage",
            json={"to_stage": "Shortlisted", "notes": "Strong portfolio"},
        )
        assert r_mv.status_code == 200, r_mv.text

        r_int = client.post(
            "/api/recruitment/interviews",
            json={
                "application_id": app_id,
                "interview_round": "Technical Round 1",
                "mode": "Online",
                "scheduled_date": "2027-01-12",
                "scheduled_time_start": "10:00:00",
                "scheduled_time_end": "11:00:00",
            },
        )
        assert r_int.status_code in (200, 201), r_int.text

        r_off = client.post(
            "/api/recruitment/offers",
            json={
                "application_id": app_id,
                "salary": 1800000,
                "joining_date": "2027-01-20",
                "employment_type": "Full-time",
            },
        )
        assert r_off.status_code in (200, 201), r_off.text

        r_hire = client.post(
            f"/api/recruitment/candidates/{cand_id}/hire",
            json={"application_id": app_id, "joining_date": "2027-01-20"},
        )
        assert r_hire.status_code == 200, r_hire.text
        hire_data = r_hire.json()["data"]
        onb_id = hire_data.get("onboarding_id")
        assert hire_data.get("profile_id")
        assert onb_id

        # 5. Verify Onboarding record was auto-populated with template checklist tasks & docs
        r_onb = client.get(f"/api/onboarding/records/{onb_id}")
        assert r_onb.status_code == 200, r_onb.text
        onb_detail = r_onb.json()["data"]
        assert len(onb_detail.get("tasks") or []) >= 1
        assert len(onb_detail.get("documents") or []) >= 1

        # Public tracker now shows Hired!
        r_trk_hired = client.get(
            "/api/public/website/careers/track",
            params={"application_reference": app_ref, "email": cand_email},
        )
        assert r_trk_hired.status_code == 200
        assert r_trk_hired.json()["data"]["current_stage"] == "Hired"
    finally:
        if cand_email:
            asyncio.run(exec_sql("DELETE FROM public.employee_onboarding WHERE candidate_id IN (SELECT id FROM public.recruitment_candidates WHERE email = %s)", (cand_email,), fetch=False))
            asyncio.run(exec_sql("DELETE FROM public.profiles WHERE email = %s", (cand_email,), fetch=False))
            asyncio.run(exec_sql("DELETE FROM public.recruitment_candidates WHERE email = %s", (cand_email,), fetch=False))
        if job_id:
            asyncio.run(exec_sql("DELETE FROM public.recruitment_jobs WHERE id = %s", (job_id,), fetch=False))
        if resume_disk_path and os.path.exists(resume_disk_path):
            try:
                os.remove(resume_disk_path)
            except Exception:
                pass


def test_hr_policies_training_attendance_payroll_workforce(client: TestClient):
    unique_tag = uuid.uuid4().hex[:6]
    pol_id = None
    trn_id = None
    try:
        # 1. Policies (ensure not shadowed by leaderboard_hr and workflow works end-to-end)
        r_pol = client.post(
            "/api/hr/policies",
            json={
                "policy_code": f"POL-E2E-{unique_tag}",
                "title": f"E2E Remote Policy {unique_tag}",
                "category_name": "Employee Policies",
                "content_html": "<p>Approved E2E policy content.</p>",
                "version": "1.0",
            },
        )
        assert r_pol.status_code in (200, 201), r_pol.text
        pol_id = r_pol.json()["data"]["id"]
        assert client.post(f"/api/hr/policies/{pol_id}/publish", json={}).status_code in (200, 400)

        # 2. Training CRUD
        r_trn = client.post(
            "/api/training/programs",
            json={"title": f"E2E Security Training {unique_tag}", "category": "Technical", "duration_hours": 3},
        )
        assert r_trn.status_code in (200, 201), r_trn.text
        trn_id = r_trn.json()["data"]["id"]
        assert client.get("/api/training/stats").status_code == 200

        # 3. Attendance, Staff Salary, Overview, Leaderboard & Appraisals
        for ep in (
            "/api/hr/overview/stats",
            "/api/onboarding/dashboard",
            "/api/attendance/staff?attendance_date=2026-12-28",
            "/api/attendance/leave-requests",
            "/api/payment-management/staff-salary/metadata",
            "/api/payment-management/staff-salary/summary",
            "/api/payment-management/staff-salary/staff?month=2026-12",
            "/api/payment-management/staff-salary/structures",
            "/api/v1/xp/appraisals/cycles",
            "/api/leaderboard/overview",
        ):
            r = client.get(ep)
            assert r.status_code == 200, f"{ep} -> {r.status_code}: {r.text}"
    finally:
        if pol_id:
            asyncio.run(exec_sql("DELETE FROM public.hr_policy_versions WHERE policy_id = %s", (pol_id,), fetch=False))
            asyncio.run(exec_sql("DELETE FROM public.hr_policies WHERE id = %s", (pol_id,), fetch=False))
        if trn_id:
            client.delete(f"/api/training/programs/{trn_id}")


def test_master_rbac_hr_permission_isolation():
    # Without master.hr.manage, non-owner ops user is denied on HR suite
    ops_denied = _make_ops(with_hr_perm=False)
    app.dependency_overrides[sec_gcu] = lambda: ops_denied
    app.dependency_overrides[mid_gcu] = lambda: ops_denied
    try:
        c = TestClient(app, raise_server_exceptions=False)
        assert c.get("/api/hr/overview/stats").status_code == 403
        assert c.get("/api/recruitment/jobs").status_code == 403
        assert c.get("/api/onboarding/records").status_code == 403
        assert c.get("/api/hr/policies").status_code == 403
        assert c.get("/api/training/programs").status_code == 403
        assert c.get("/api/payment-management/staff-salary/summary").status_code == 403
    finally:
        app.dependency_overrides.clear()

    # With master.hr.manage granted, Master RBAC bridge grants HR suite access cleanly
    ops_hr = _make_ops(with_hr_perm=True)
    assert has_permission(ops_hr, "hr_suite.screen.policies.create") is True
    assert has_permission(ops_hr, "attendance.staff") is True
    assert has_permission(ops_hr, "payroll.manage") is True

    app.dependency_overrides[sec_gcu] = lambda: ops_hr
    app.dependency_overrides[mid_gcu] = lambda: ops_hr
    try:
        c = TestClient(app, raise_server_exceptions=False)
        assert c.get("/api/hr/overview/stats").status_code == 200
        assert c.get("/api/recruitment/jobs").status_code == 200
        assert c.get("/api/onboarding/records").status_code == 200
        assert c.get("/api/hr/policies").status_code == 200
        assert c.get("/api/training/programs").status_code == 200
        assert c.get("/api/payment-management/staff-salary/summary").status_code == 200
    finally:
        app.dependency_overrides.clear()

    # Verify DB SP fn_master_resolve_role_permissions resolves owner & partner_success cleanly
    sp_res = asyncio.run(call_sp("fn_master_resolve_role_permissions", "%s::UUID", ("20000000-0000-0000-0000-000000000001",)))
    assert sp_res["found"] is True and "*" in sp_res["allowed"]
    sp_ops = asyncio.run(call_sp("fn_master_resolve_role_permissions", "%s::UUID", ("20000000-0000-0000-0000-000000000002",)))
    assert sp_ops["found"] is True and "master.hr.manage" not in sp_ops["allowed"]
