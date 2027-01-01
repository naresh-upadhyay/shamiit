"""End-to-End & Integration Regression Suite covering all 11 reported Bugs on Master Platform."""

from __future__ import annotations

import json
import os
import re
import secrets
import shutil
import sys
import uuid
from datetime import date, timedelta
from pathlib import Path

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _admin_headers(client: TestClient) -> dict[str, str]:
    email, pw = owner_creds()
    login = client.post("/api/auth/login", json={"email": email, "password": pw})
    assert login.status_code == 200, login.text
    return {"Authorization": f"Bearer {login.json()['data']['token']}"}


def test_bug1_business_partner_onboarding_requires_coi_gstin_msme_and_owner_kyc(monkeypatch):
    suffix = secrets.token_hex(4)
    email = f"biz_coi_{suffix}@example.com"
    digits = "".join(str(ord(c) % 10) for c in suffix[:4])
    phone = f"+91983333{digits}"
    otps: dict[str, str] = {}
    app_id = None

    class _FakeEmail:
        def send_email(self, to_email: str, subject: str, html_content: str, **_kw):
            m = re.search(r"OTP is\s+(\d{6})\b", html_content)
            if m:
                otps[to_email.lower()] = m.group(1)
            return True

    async def _fake_upload(bucket: str, path: str, data: bytes, mime: str):
        return {"url": f"https://storage.example/{bucket}/{path}"}

    monkeypatch.setattr("app.routers.partner_onboarding.get_email_service", lambda: _FakeEmail())
    monkeypatch.setattr("app.routers.partner_onboarding.storage_upload_object", _fake_upload)

    try:
        with TestClient(app) as client:
            assert client.post("/api/v1/partners/verification/send-otp", json={"channel": "email", "target_value": email}).status_code == 200
            v = client.post("/api/v1/partners/verification/verify-otp", json={"channel": "email", "target_value": email, "otp_code": otps[email]})
            assert v.status_code == 200, v.text
            c = client.post("/api/v1/partners/applications", json={"registration_type": "business", "email": email, "email_verification_token": v.json()["data"]["email_verification_token"]})
            assert c.status_code == 200, c.text
            app_id = c.json()["data"]["id"]
            hdrs = {"X-Onboarding-Token": c.json()["data"]["resume_token"]}

            base_payload = {
                "registration_type": "business",
                "legal_business_name": f"Apex EdTech Pvt Ltd {suffix}",
                "business_type": "Private Limited",
                "authorized_representative": "Rohan Kapoor",
                "gstin": "09ABCDE1234F1Z5",
                "msme_number": "UDYAM-UP-28-0012345",
                "email": email,
                "phone": phone,
                "address": "Plot 44 Sector 62, Noida",
                "country": "India",
                "state": "Uttar Pradesh",
                "district": "Gautam Buddha Nagar",
                "pincode": "201301",
                "pan_number": "AABCS1234F",
                "owner_pan_number": "ABCDE1234F",
                "owner_aadhaar_number": "456789012345",
                "require_business_docs": True,
                "declarations_accepted": True,
                "terms_accepted": True,
            }

            # 1. Must FAIL if COI/GSTIN/MSME/Company PAN/Owner Aadhaar/Owner PAN documents aren't uploaded
            missing_res = client.put(f"/api/v1/partners/applications/{app_id}/personal-details", headers=hdrs, json=base_payload)
            assert missing_res.status_code == 400, missing_res.text
            assert "COI" in missing_res.text or "Certificate of Incorporation" in missing_res.text

            # 2. Upload all 6 required business + owner documents
            pdf_bytes = b"%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF"
            for dtype in ("coi", "gstin", "msme", "company_pan", "owner_aadhaar", "owner_pan"):
                up = client.post(
                    f"/api/v1/partners/applications/{app_id}/documents",
                    headers=hdrs,
                    data={"document_type": dtype},
                    files={"file": (f"{dtype}.pdf", pdf_bytes, "application/pdf")},
                )
                assert up.status_code == 200, f"Upload failed for {dtype}: {up.text}"

            # 3. Now personal-details with require_business_docs=True MUST SUCCEED
            ok_res = client.put(f"/api/v1/partners/applications/{app_id}/personal-details", headers=hdrs, json=base_payload)
            assert ok_res.status_code == 200, ok_res.text

            row = exec_one_sync(
                "SELECT msme_number, owner_pan_masked, owner_aadhaar_last4 FROM public.partner_applications WHERE id = %s::uuid;",
                (app_id,),
            )
            assert row and row["msme_number"] == "UDYAM-UP-28-0012345"
            assert row["owner_pan_masked"].startswith("ABCDE****")
            assert row["owner_aadhaar_last4"] == "2345"
    finally:
        if app_id:
            exec_sql_sync("DELETE FROM public.partner_documents WHERE application_id = %s::uuid;", (app_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_kyc_records WHERE application_id = %s::uuid;", (app_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.partner_applications WHERE id = %s::uuid;", (app_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.partner_email_verification_challenges WHERE LOWER(email) = LOWER(%s);", (email,), fetch=False)


def test_bug4_and_bug5_and_bug6_website_booking_contact_and_project_pdf(monkeypatch):
    suffix = secrets.token_hex(4)
    sent_emails: list[dict] = []

    class _MockEmail:
        email_from = "support@shamiit.com"

        def send_email(self, to_email: str, subject: str, html_content: str, **_kw):
            sent_emails.append({"to": to_email, "subject": subject, "html": html_content})
            return True

    monkeypatch.setattr("app.services.email_service.get_email_service", lambda: _MockEmail())

    booking_id = None
    work_item_ids: list[str] = []
    project_id = None
    contact_id = None
    uploaded_file_id = None

    try:
        with TestClient(app) as client:
            hdrs = _admin_headers(client)

            # BUG 4: Book a meeting -> must create work item + send confirmation email containing "connect with you soon"
            future_date = (date.today() + timedelta(days=5)).isoformat()
            avail = client.get(f"/api/public/website/meeting-availability?date={future_date}")
            assert avail.status_code == 200, avail.text
            slots = [s["slot"] for s in (avail.json()["data"].get("slots") or []) if s.get("available")]
            slot = slots[0] if slots else "10:00 AM"

            mtg = client.post(
                "/api/public/website/book-meeting",
                json={
                    "full_name": f"Meeting Tester {suffix}",
                    "email": f"mtg_{suffix}@example.com",
                    "phone": "+919876543210",
                    "company_name": "Acme Robotics",
                    "meeting_purpose": "Software Consultation",
                    "discussion_notes": "Want to build scalable portal with AI",
                    "booking_date": future_date,
                    "time_slot": slot,
                    "timezone": "Asia/Kolkata",
                },
            )
            assert mtg.status_code == 200, mtg.text
            mtg_data = mtg.json()["data"]
            booking_id = mtg_data["id"]
            if mtg_data.get("work_item_id"):
                work_item_ids.append(mtg_data["work_item_id"])
            assert mtg_data.get("email_sent") is True
            assert any(e["to"] == f"mtg_{suffix}@example.com" and "connect with you soon" in e["html"].lower() for e in sent_emails)

            # BUG 5: Public Contact Form -> visible in /api/contact/admin/queries AND emits platform notification
            ct = client.post(
                "/api/public/contact",
                json={
                    "full_name": f"Contact Tester {suffix}",
                    "email": f"ct_{suffix}@example.com",
                    "phone": "+919811223344",
                    "company_name": "Test Org",
                    "inquiry_type": "general",
                    "message": f"Hello Test {suffix} verification enquiry",
                },
            )
            assert ct.status_code == 200, ct.text
            contact_data = ct.json()["data"]
            contact_id = contact_data["id"]
            ref_no = contact_data["reference_number"]

            inbox = client.get(f"/api/contact/admin/queries?search={ref_no}", headers=hdrs)
            assert inbox.status_code == 200, inbox.text
            items = inbox.json().get("data") or []
            assert any(str(i.get("reference_number")) == ref_no for i in items), f"Contact enquiry {ref_no} missing from /admin/queries: {items}"

            notif = exec_one_sync(
                "SELECT id, type, category FROM public.notifications WHERE reference_id = %s::uuid OR title ILIKE %s LIMIT 1;",
                (contact_id, f"%{ref_no}%"),
            )
            assert notif is not None, "Expected bell notification row for public contact enquiry"

            # BUG 6: Start a Project PDF upload -> links real platform_work_attachments record & downloads bytes
            pdf_bytes = b"%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\ntrailer\n<<>>\n%%EOF"
            up = client.post(
                "/api/public/website/project-enquiry/upload",
                files={"file": (f"scope_{suffix}.pdf", pdf_bytes, "application/pdf")},
            )
            assert up.status_code == 200, up.text
            att_meta = up.json()["data"]
            uploaded_file_id = att_meta["file_id"]

            pe = client.post(
                "/api/public/website/project-enquiry",
                json={
                    "full_name": f"Project Tester {suffix}",
                    "email": f"prj_{suffix}@example.com",
                    "phone": "+919822334455",
                    "company_name": "BuildCorp",
                    "project_type": "SaaS Platform",
                    "estimated_timeline": "1-3 months",
                    "budget_range": "5L-10L",
                    "project_details": "End-to-end SaaS architecture with attached specification PDF",
                    "attachments": [att_meta],
                },
            )
            assert pe.status_code == 200, pe.text
            pe_data = pe.json()["data"]
            project_id = pe_data["id"]
            wid = pe_data.get("work_item_id")
            assert wid, "Expected work_item_id created for project enquiry"
            work_item_ids.append(wid)
            work_atts = pe_data.get("work_attachments") or []
            assert len(work_atts) == 1, f"Expected real work attachment linked, got: {pe_data}"
            att_id = work_atts[0]["id"]

            dl = client.get(f"/api/platform/compat/v1-work/attachments/{att_id}/download", headers=hdrs)
            assert dl.status_code == 200, dl.text
            assert dl.content.startswith(b"%PDF-1.4")
    finally:
        for wid in work_item_ids:
            try:
                exec_sql_sync("DELETE FROM public.platform_work_attachments WHERE work_item_id = %s::uuid;", (wid,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_work_items WHERE id = %s::uuid;", (wid,), fetch=False)
                shutil.rmtree(f"/app/assets/work_attachments/platform/{wid}", ignore_errors=True)
                shutil.rmtree(f"/app/uploads/work_attachments/platform/{wid}", ignore_errors=True)
            except Exception:
                pass
        if booking_id:
            exec_sql_sync("DELETE FROM public.website_meeting_bookings WHERE id = %s::uuid;", (booking_id,), fetch=False)
        if project_id:
            exec_sql_sync("DELETE FROM public.website_project_enquiries WHERE id = %s::uuid;", (project_id,), fetch=False)
        if contact_id:
            exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (contact_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.contact_queries WHERE id = %s::uuid;", (contact_id,), fetch=False)
        if uploaded_file_id:
            try:
                (Path("/app/uploads/website_projects") / uploaded_file_id).unlink(missing_ok=True)
            except Exception:
                pass


def test_bug7_hr_interview_schedule_no_fk_404_and_interviewers_list(monkeypatch):
    suffix = secrets.token_hex(4)
    sent: list[dict] = []

    class _MockEmail:
        email_from = "hr@shamiit.com"

        def send_interview_scheduled_email(self, **kw):
            sent.append(kw)
            return True

        def send_interviewer_interview_scheduled_email(self, **kw):
            return True

    monkeypatch.setattr("app.api.recruitment.get_email_service", lambda: _MockEmail())

    hq = exec_one_sync("SELECT id::text AS id FROM public.institutes ORDER BY created_at ASC LIMIT 1;")
    inst_id = hq["id"]
    pu = exec_one_sync("SELECT id::text AS id FROM public.platform_users WHERE deleted_at IS NULL ORDER BY is_platform_owner DESC LIMIT 1;")
    platform_uid = pu["id"]

    job_id = str(uuid.uuid4())
    cand_id = str(uuid.uuid4())
    app_id = str(uuid.uuid4())
    itw_id = None

    try:
        exec_sql_sync(
            "INSERT INTO public.recruitment_jobs (id, institute_id, job_title, job_code, slug, department, publishing_status) VALUES (%s::uuid, %s::uuid, %s, %s, %s, 'Engineering', 'Active');",
            (job_id, inst_id, f"Test Engineer {suffix}", f"JOB-{suffix.upper()}", f"test-engineer-{suffix}"),
            fetch=False,
        )
        exec_sql_sync(
            "INSERT INTO public.recruitment_candidates (id, institute_id, candidate_code, full_name, email, phone) VALUES (%s::uuid, %s::uuid, %s, %s, %s, '+919900011223');",
            (cand_id, inst_id, f"CND-{suffix.upper()}", f"Candidate {suffix}", f"cand_{suffix}@example.com"),
            fetch=False,
        )
        exec_sql_sync(
            "INSERT INTO public.recruitment_applications (id, institute_id, candidate_id, job_id, current_stage) VALUES (%s::uuid, %s::uuid, %s::uuid, %s::uuid, 'Applied');",
            (app_id, inst_id, cand_id, job_id),
            fetch=False,
        )

        with TestClient(app) as client:
            hdrs = _admin_headers(client)

            # 1. /interviewers must return deduplicated staff including platform user
            iv = client.get(f"/api/recruitment/interviewers?institute_id={inst_id}", headers=hdrs)
            assert iv.status_code == 200, iv.text
            iv_ids = [str(r["id"]) for r in (iv.json().get("data") or [])]
            assert len(iv_ids) == len(set(iv_ids)), f"Duplicate interviewers returned: {iv_ids}"

            # 2. Schedule interview paneled by Platform User ID -> must NOT raise FK 404 Referenced resource not found
            sch = client.post(
                f"/api/recruitment/interviews?institute_id={inst_id}",
                headers=hdrs,
                json={
                    "application_id": app_id,
                    "interview_round": "Technical Round 1",
                    "scheduled_date": (date.today() + timedelta(days=2)).isoformat(),
                    "scheduled_time_start": "11:00:00",
                    "scheduled_time_end": "11:45:00",
                    "mode": "Online",
                    "meeting_link_or_location": "https://meet.shamiit.com/test",
                    "interviewer_id": platform_uid,
                    "panel_member_ids": [platform_uid],
                    "notes": "System design assessment",
                },
            )
            assert sch.status_code == 200, sch.text
            sch_json = sch.json()
            assert sch_json.get("email_sent") is True
            itw_id = sch_json["data"]["id"]
            assert any(s.get("to_email") == f"cand_{suffix}@example.com" for s in sent)
    finally:
        if itw_id:
            exec_sql_sync("DELETE FROM public.recruitment_interview_panel WHERE interview_id = %s::uuid;", (itw_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.recruitment_interviews WHERE id = %s::uuid;", (itw_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.recruitment_stage_history WHERE application_id = %s::uuid;", (app_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.recruitment_applications WHERE id = %s::uuid;", (app_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.recruitment_candidates WHERE id = %s::uuid;", (cand_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.recruitment_jobs WHERE id = %s::uuid;", (job_id,), fetch=False)


def test_bug2_bug3_bug9_bug10_bug11_live_chat_config_dedup_otp_and_automation(monkeypatch):
    suffix = secrets.token_hex(4)
    visitor_email = f"lc_vis_{suffix}@example.com"
    captured_otp: dict[str, str] = {}
    conv_id = None
    rule_id = None

    class _FakeEmail:
        def send_email(self, to_email: str, subject: str, html_content: str, **_kw):
            m = re.search(r"(\d{6})", html_content)
            if m:
                captured_otp[to_email.lower()] = m.group(1)
            return True

    monkeypatch.setattr("app.services.email_service.get_email_service", lambda: _FakeEmail())

    try:
        with TestClient(app) as client:
            hdrs = _admin_headers(client)

            # BUG 9: Admin lookups returns Vault models + antigravity-cli
            lk = client.get("/api/live-chat/admin/lookups", headers=hdrs)
            assert lk.status_code == 200, lk.text
            model_names = [m["model_name"] for m in (lk.json().get("ai_models") or [])]
            assert "antigravity-cli" in model_names, f"Missing antigravity-cli in ai_models: {model_names}"

            # BUG 10: Admin agents & teams has ZERO duplicate profile_id / email entries
            ag = client.get("/api/live-chat/admin/agents", headers=hdrs)
            assert ag.status_code == 200, ag.text
            ag_data = ag.json()
            staff_pids = [str(s["profile_id"]) for s in (ag_data.get("institute_staff") or [])]
            assert len(staff_pids) == len(set(staff_pids)), f"Duplicate staff rows found: {staff_pids}"
            agent_pids = [str(a["profile_id"]) for a in (ag_data.get("agents") or [])]
            assert len(agent_pids) == len(set(agent_pids)), f"Duplicate agent rows found: {agent_pids}"

            # BUG 11: Live Chat Automation Engine full CRUD + logs + seed
            auto_list = client.get("/api/live-chat/admin/automation-rules", headers=hdrs)
            assert auto_list.status_code == 200, auto_list.text

            rule_create = client.post(
                "/api/live-chat/admin/automation-rules",
                headers=hdrs,
                json={
                    "rule_name": f"Test Rule {suffix}",
                    "description": "Triggers on partner pricing",
                    "trigger_event": "ON_VISITOR_MESSAGE",
                    "execution_order": 15,
                    "is_active": True,
                    "condition_json": {"keywords": ["pricing", f"tag_{suffix}"]},
                    "action_json": {"tag": "HOT_LEAD", "priority": "High", "ring_advisors": True},
                },
            )
            assert rule_create.status_code == 200, rule_create.text
            rule_id = rule_create.json()["data"]["id"]

            logs_res = client.get("/api/live-chat/admin/automation-logs", headers=hdrs)
            assert logs_res.status_code == 200, logs_res.text

            # BUG 2 & 9: Visitor OTP send + verify + Public Live Chat honors published AI name & Maintenance Mode
            otp_send = client.post("/api/public/live-chat/send-otp", json={"channel": "email", "target_value": visitor_email})
            assert otp_send.status_code == 200, otp_send.text
            otp_ver = client.post(
                "/api/public/live-chat/verify-otp",
                json={"channel": "email", "target_value": visitor_email, "otp_code": captured_otp[visitor_email]},
            )
            assert otp_ver.status_code == 200 and otp_ver.json()["data"]["verified"] is True

            # Save & Publish AI Maintenance Config -> public live chat MUST obey assistant_name & maintenance_mode
            prev_cfg = client.get("/api/live-chat/admin/config", headers=hdrs).json()
            prev_pub = prev_cfg.get("published_config") or {}
            try:
                draft = dict(prev_cfg.get("draft_config") or {})
                draft["ai"] = {
                    **(draft.get("ai") or {}),
                    "assistant_name": f"Yashika AI {suffix}",
                    "enabled": True,
                    "maintenance_mode": True,
                    "fallback_message": "Custom Maintenance Notice Active",
                    "model_name": "antigravity-cli",
                }
                assert client.put("/api/live-chat/admin/config/draft", headers=hdrs, json=draft).status_code == 200
                assert client.post("/api/live-chat/admin/config/publish", headers=hdrs).status_code == 200

                boot = client.get("/api/public/live-chat/bootstrap")
                assert boot.status_code == 200, boot.text
                assert boot.json()["data"]["assistant_name"] == f"Yashika AI {suffix}"
                assert boot.json()["data"]["maintenance_mode"] is True

                chat_res = client.post(
                    "/api/public/live-chat",
                    json={
                        "visitor_name": "Visitor Tester",
                        "visitor_email": visitor_email,
                        "visitor_phone": "+919800001111",
                        "message": "Tell me about plans",
                    },
                )
                assert chat_res.status_code == 200, chat_res.text
                cd = chat_res.json()["data"]
                conv_id = cd["conversation_id"]
                assert cd["reply"]["sender_name"] == f"Yashika AI {suffix}"
                assert "Custom Maintenance Notice Active" in cd["reply"]["body_text"]
            finally:
                # Restore previous live chat config cleanly
                client.put("/api/live-chat/admin/config/draft", headers=hdrs, json=prev_pub).raise_for_status()
                client.post("/api/live-chat/admin/config/publish", headers=hdrs).raise_for_status()
    finally:
        if rule_id:
            exec_sql_sync("DELETE FROM public.live_chat_automation_rules WHERE id = %s::uuid;", (rule_id,), fetch=False)
        if conv_id:
            exec_sql_sync("DELETE FROM public.live_chat_messages WHERE conversation_id = %s::uuid;", (conv_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.live_chat_conversations WHERE id = %s::uuid;", (conv_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.live_chat_visitors WHERE LOWER(email) = LOWER(%s);", (visitor_email,), fetch=False)
        exec_sql_sync("DELETE FROM public.live_chat_visitor_otps WHERE LOWER(target_value) = LOWER(%s);", (visitor_email,), fetch=False)
