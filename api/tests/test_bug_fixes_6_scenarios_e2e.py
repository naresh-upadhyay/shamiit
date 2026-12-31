"""
End-to-End Verification Suite for All 6 Bug Fixes (SHAMIIT Master App):
  1. Work Item Comments (non-empty comment_text persistence) + @Mention Notifications & Emails
  2. Work Management XP Create-Only, Real Due Dates & Accurate IST Overdue, Checklists in Upsert, Tags Search
  3. Whiteboard All Boards, Private by Default + Shared Boards Visibility & Filter, Revoke Reverts Private
  4. Whiteboard Share Fix for Platform Owner (Naresh Upadhyay / distinct master_users vs platform_users IDs),
     Corporate Role/Department Batch Sharing, & RBAC Defaults (Level 1/2 allowed, Support denied)
  5. Antigravity CLI Session Persistence (ANTIGRAVITY_HOME volume, XDG env pinning, marker survival across
     transient timeouts, explicit logout cleanup, keepalive refresh) + Compose/Entrypoint Volume & Chown
"""

from __future__ import annotations

import asyncio
import datetime as dt
import os
import secrets
import sys
import uuid
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
TESTS_DIR = Path(__file__).resolve().parent
REPO_ROOT = API_ROOT.parent
for _p in (str(API_ROOT), str(TESTS_DIR)):
    if _p not in sys.path:
        sys.path.insert(0, _p)

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services import antigravity_cli_service as agy_svc  # noqa: E402
from app.services.db_pool import exec_one_sync, exec_sql_sync  # noqa: E402
from e2e_auth_helper import owner_creds  # noqa: E402


def _login_owner(client: TestClient) -> tuple[str, dict]:
    owner_email, owner_password = owner_creds()
    resp = client.post(
        "/api/auth/login",
        json={"email": owner_email, "password": owner_password},
    )
    assert resp.status_code == 200, resp.text
    payload = resp.json()["data"]
    return payload["token"], payload["user"]


def _get_or_create_hq_inst() -> str:
    row = exec_one_sync(
        "SELECT COALESCE(public.fn_get_company_hq_org_id(), (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1))::text AS id;"
    )
    return row["id"]


def test_01_work_comments_mentions_xp_dates_checklists_and_tags_compat_e2e():
    """Verify compat (Master App) work item comments, @mention bell + email, create-only XP, dates, checklists, tags."""
    suffix = secrets.token_hex(4)
    mention_pu_id = str(uuid.uuid4())
    mention_email = f"__e2e_mention_{suffix}@shamiit.test"
    mention_name = f"Saksham Mention {suffix}"
    sent_emails: list[dict] = []
    created_item_id: str | None = None

    # Capture non-blocking EmailService sends synchronously in test
    def _fake_send_email(self, *, to_email: str, subject: str, html_content: str, **kwargs):
        sent_emails.append({"to": to_email, "subject": subject, "html": html_content})
        return True

    async def _inline_to_thread(fn, *args, **kwargs):
        return fn(*args, **kwargs)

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
            'authenticated', 'authenticated', %s, 'x',
            NOW(), '{"provider": "email", "providers": ["email"]}'::jsonb,
            jsonb_build_object('full_name', %s, 'email_verified', true),
            NOW(), NOW(), FALSE, '', '', '', ''
        );
        INSERT INTO public.platform_users (id, email, full_name, status, department, designation)
        VALUES (%s::uuid, %s, %s, 'active', 'Engineering', 'QA Lead');
        """,
        (mention_pu_id, mention_email, mention_name, mention_pu_id, mention_email, mention_name),
        fetch=False,
    )

    try:
        with patch("app.services.email_service.EmailService.send_email", new=_fake_send_email), \
             patch("app.services.work_mention_helper.asyncio.to_thread", new=_inline_to_thread), \
             TestClient(app) as client:
            token, _ = _login_owner(client)
            hdrs = {"Authorization": f"Bearer {token}"}

            # 1) Create work item WITHOUT due_date, WITH xp_reward=45, labels, and inline checklists
            create_res = client.post(
                "/api/platform/compat/v1-work/items",
                headers=hdrs,
                json={
                    "title": f"E2E Work Bugs {suffix}",
                    "description": "Testing XP, dates, comments, mentions",
                    "work_type": "TASK",
                    "priority": "HIGH",
                    "status": "NEW",
                    "xp_reward": 45,
                    "labels": [f"tag-{suffix}", "Release"],
                    "checklists": [
                        {"title": f"Verify XP locked {suffix}", "is_completed": False},
                        {"title": f"Verify comments {suffix}", "is_completed": False},
                    ],
                },
            )
            assert create_res.status_code == 200, create_res.text
            created = create_res.json()
            assert created["success"] is True
            created_item_id = created["id"]
            assert created["item"]["xp_reward"] == 45
            assert created["item"]["due_date"] is None
            assert created["item"]["due_date_fmt"] is None
            assert created["item"]["is_overdue"] is False

            # 2) Attempt to modify xp_reward on PATCH + set today's date in IST
            today_ist = (dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=5, minutes=30)).date().isoformat()
            upd_today = client.patch(
                f"/api/platform/compat/v1-work/items/{created_item_id}",
                headers=hdrs,
                json={
                    "title": f"E2E Work Bugs Updated {suffix}",
                    "xp_reward": 999,  # MUST be ignored (create-only)
                    "due_date": today_ist,
                    "checklists": [
                        {"title": f"Added in Edit {suffix}", "is_completed": False},
                    ],
                },
            )
            assert upd_today.status_code == 200, upd_today.text
            upd_item = upd_today.json()["item"]
            assert upd_item["xp_reward"] == 45, f"XP must stay 45 after edit, got {upd_item['xp_reward']}"
            assert upd_item["due_date"] == today_ist
            assert upd_item["due_date_fmt"] is not None
            assert upd_item["is_overdue"] is False, "Today's due_date must NOT show overdue!"

            # 3) Update to yesterday -> must accurately become overdue; update to tomorrow -> not overdue
            yesterday_ist = (dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=5, minutes=30) - dt.timedelta(days=1)).date().isoformat()
            tomorrow_ist = (dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=5, minutes=30) + dt.timedelta(days=1)).date().isoformat()
            ovd_res = client.patch(
                f"/api/platform/compat/v1-work/items/{created_item_id}",
                headers=hdrs,
                json={"due_date": yesterday_ist},
            )
            assert ovd_res.status_code == 200
            assert ovd_res.json()["item"]["is_overdue"] is True

            fut_res = client.patch(
                f"/api/platform/compat/v1-work/items/{created_item_id}",
                headers=hdrs,
                json={"due_date": tomorrow_ist},
            )
            assert fut_res.status_code == 200
            assert fut_res.json()["item"]["due_date"] == tomorrow_ist
            assert fut_res.json()["item"]["is_overdue"] is False

            # 4) Search by tag
            search_res = client.get(
                f"/api/platform/compat/v1-work/items?search=tag-{suffix}",
                headers=hdrs,
            )
            assert search_res.status_code == 200
            found_ids = [it["id"] for it in search_res.json()["items"]]
            assert created_item_id in found_ids

            # 5) Post comment via UI's exact payload shape {"comment_text": ...} with @mention
            comment_body = f"Hello @{mention_name}, please review task #{suffix}"
            c_res = client.post(
                f"/api/platform/compat/v1-work/items/{created_item_id}/comments",
                headers=hdrs,
                json={
                    "comment_text": comment_body,
                    "mentioned_user_ids": [mention_pu_id],
                },
            )
            assert c_res.status_code == 200, c_res.text
            c_json = c_res.json()
            assert c_json["success"] is True
            assert c_json["comment_text"] == comment_body
            assert any(u["id"] == mention_pu_id for u in c_json.get("mentioned_users", []))

            # 6) Reopen item detail -> verify comments have non-empty text & author + checklists + XP persisted
            detail_res = client.get(
                f"/api/platform/compat/v1-work/items/{created_item_id}",
                headers=hdrs,
            )
            assert detail_res.status_code == 200, detail_res.text
            detail = detail_res.json()["item"]
            assert detail["xp_reward"] == 45
            assert len(detail["checklists"]) == 3
            assert len(detail["comments"]) == 1
            assert detail["comments"][0]["comment_text"] == comment_body
            assert detail["comments"][0]["content"] == comment_body

            # 7) Verify in-app notification row & email dispatch for tagged user
            notif_row = exec_one_sync(
                """
                SELECT title, message, type
                FROM public.notifications
                WHERE user_id = %s::uuid AND reference_id = %s::uuid
                ORDER BY created_at DESC LIMIT 1;
                """,
                (mention_pu_id, created_item_id),
            )
            assert notif_row is not None, "Expected in-app notification row for @mentioned user"
            assert notif_row["type"] == "mention"
            assert any(e["to"] == mention_email and suffix in e["html"] for e in sent_emails), (
                f"Expected mention email to {mention_email}, got {sent_emails}"
            )
    finally:
        if created_item_id:
            exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = %s::uuid;", (created_item_id,), fetch=False)
            exec_sql_sync("DELETE FROM public.platform_work_items WHERE id = %s::uuid;", (created_item_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.platform_users WHERE id = %s::uuid;", (mention_pu_id,), fetch=False)
        exec_sql_sync("DELETE FROM auth.users WHERE id = %s::uuid;", (mention_pu_id,), fetch=False)


def test_02_whiteboard_privacy_platform_owner_share_and_rbac_e2e():
    """Verify private-by-default whiteboards, Platform Owner share success, Role/Dept sharing, and RBAC."""
    suffix = secrets.token_hex(4)
    hq_inst = _get_or_create_hq_inst()
    priv_board_id: str | None = None
    extra_prof_id = str(uuid.uuid4())
    extra_pu_id = str(uuid.uuid4())
    extra_email = f"__e2e_wb_recip_{suffix}@shamiit.test"

    # Verify default DB RBAC grants for Level 1 & Level 2 roles + institute roles
    plat_perm_rows = exec_sql_sync(
        """
        SELECT r.code, prp.effect
        FROM public.platform_roles r
        JOIN public.platform_role_permissions prp ON prp.role_id = r.id
        WHERE prp.permission_key = 'platform.meetings.feature.whiteboard_share';
        """
    )
    allowed_codes = {r["code"] for r in plat_perm_rows if r["effect"] == "allow"}
    assert {"PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "TECHNICAL_ADMIN", "BILLING_MANAGER"}.issubset(allowed_codes), (
        f"Expected Level 1 & Level 2 roles to have whiteboard_share, got {allowed_codes}"
    )

    inst_perm_rows = exec_sql_sync(
        """
        SELECT ar.name
        FROM public.app_roles ar
        JOIN public.rbac_role_permissions rp ON rp.role_id = ar.id
        WHERE rp.permission_key = 'live_classes.feature.whiteboard_share'
          AND rp.effect = 'allow' AND rp.is_draft = FALSE;
        """
    )
    assert len(inst_perm_rows) >= 2

    # Provision a recipient platform_user (without pre-creating profile!) to prove shadow-profile resolution works
    exec_sql_sync(
        """
        INSERT INTO auth.users (
            id, instance_id, aud, role, email, encrypted_password,
            email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
            created_at, updated_at, is_sso_user, confirmation_token, email_change,
            email_change_token_new, recovery_token
        )
        VALUES
            (%s::uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', %s, 'x',
             NOW(), '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('full_name', %s),
             NOW(), NOW(), FALSE, '', '', '', ''),
            (%s::uuid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', %s, 'x',
             NOW(), '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('full_name', %s),
             NOW(), NOW(), FALSE, '', '', '', '');
        INSERT INTO public.platform_users (id, email, full_name, status, department, designation)
        VALUES (%s::uuid, %s, %s, 'active', 'Product', 'Product Analyst');
        """,
        (
            extra_pu_id, extra_email, f"Recipient {suffix}",
            extra_prof_id, f"__e2e_other_{suffix}@shamiit.test", f"Other User {suffix}",
            extra_pu_id, extra_email, f"Recipient {suffix}",
        ),
        fetch=False,
    )
    # Also create a second profile user who should NOT see creator's private board until shared
    exec_sql_sync(
        """
        INSERT INTO public.profiles (id, user_id, institute_id, full_name, email, role, status)
        VALUES (%s::uuid, %s::uuid, %s::uuid, %s, %s, 'teacher', 'Active');
        """,
        (extra_prof_id, extra_prof_id, hq_inst, f"Other User {suffix}", f"__e2e_other_{suffix}@shamiit.test"),
        fetch=False,
    )

    try:
        with TestClient(app) as client:
            token, _ = _login_owner(client)
            hdrs = {"Authorization": f"Bearer {token}"}

            # 1) Create standalone whiteboard as Owner -> must default to visibility='private'
            cb = client.post(
                "/api/whiteboards",
                headers=hdrs,
                json={"title": f"Private Board {suffix}", "template_type": "blank", "collaboration_enabled": True},
            )
            assert cb.status_code == 200, cb.text
            wb = cb.json()["data"]
            priv_board_id = wb["id"]
            assert wb["visibility"] == "private"
            assert wb["my_permission"]["can_share"] is True

            # 2) Non-owner cannot list or open unshared private board
            from app.middleware.auth import get_current_user, require_institute_id

            async def _other_user():
                return {
                    "id": extra_prof_id,
                    "profile_id": extra_prof_id,
                    "institute_id": hq_inst,
                    "role": "teacher",
                    "permissions": ["live_classes.screen.main.view", "live_classes.feature.whiteboard_share"],
                    "denied_permissions": [],
                    "is_system_root": False,
                }

            app.dependency_overrides[get_current_user] = _other_user
            app.dependency_overrides[require_institute_id] = lambda: hq_inst
            try:
                other_list = client.get("/api/whiteboards")
                assert other_list.status_code == 200
                assert all(b["id"] != priv_board_id for b in other_list.json()["data"]), (
                    "Private board must NOT appear in another user's All Boards list!"
                )
                other_get = client.get(f"/api/whiteboards/{priv_board_id}")
                assert other_get.status_code == 403
            finally:
                app.dependency_overrides.clear()

            # 3) Test corporate org-members directory endpoint + Role/Department batch share by Platform Owner
            org_dir = client.get("/api/whiteboards/directory/org-members", headers=hdrs)
            assert org_dir.status_code == 200, org_dir.text
            assert len(org_dir.json()["data"]["roles"]) >= 4

            # Share via corporate role_department + shadow platform_user ID (Naresh Upadhyay bug scenario)
            share_res = client.post(
                f"/api/whiteboards/{priv_board_id}/share/batch",
                headers=hdrs,
                json={
                    "mode": "role_department",
                    "department": "Product",
                    "role": "PLATFORM_SUPER_ADMIN",
                    "role_name": "Platform Super Admin",
                    "users": [{"id": extra_pu_id, "name": f"Recipient {suffix}", "role": "staff"}],
                    "access_level": "EDIT",
                    "capabilities": {"can_view": True, "can_draw": True, "can_add_notes": True, "can_export": True},
                },
            )
            assert share_res.status_code == 200, f"Platform Owner share failed: {share_res.text}"
            sdata = share_res.json()["data"]
            assert sdata["granted_users_count"] == 1
            assert len(sdata["shares"]) == 1
            share_id = sdata["shares"][0]["id"]

            # Board must now be 'shared' and marked is_shared=True in All Boards
            owner_list = client.get("/api/whiteboards", headers=hdrs).json()["data"]
            match_wb = next(b for b in owner_list if b["id"] == priv_board_id)
            assert match_wb["visibility"] == "shared"
            assert match_wb["is_shared"] is True
            assert match_wb["can_share"] is True

            # 4) Verify RBAC denial when user lacks platform.meetings.feature.whiteboard_share
            async def _support_no_share():
                return {
                    "id": extra_prof_id,
                    "profile_id": extra_prof_id,
                    "institute_id": hq_inst,
                    "role": "platform_support",
                    "permissions": ["platform.meetings.read", "platform.meetings.crud.read"],
                    "denied_permissions": [],
                    "is_system_root": False,
                }

            app.dependency_overrides[get_current_user] = _support_no_share
            app.dependency_overrides[require_institute_id] = lambda: hq_inst
            try:
                supp_list = client.get("/api/whiteboards")
                assert supp_list.status_code == 200
                # Share permission strictly False even if reading
                assert all(item["can_share"] is False for item in supp_list.json()["data"])
                denied_share = client.post(
                    f"/api/whiteboards/{priv_board_id}/share/batch",
                    json={"mode": "link", "access_level": "VIEW"},
                )
                assert denied_share.status_code == 403
            finally:
                app.dependency_overrides.clear()

            # 5) Revoking the only share reverts board back to visibility='private'
            rev = client.delete(f"/api/whiteboards/{priv_board_id}/shares/{share_id}", headers=hdrs)
            assert rev.status_code == 200, rev.text
            row_after = exec_one_sync("SELECT visibility FROM public.live_class_whiteboards WHERE id = %s::uuid;", (priv_board_id,))
            assert row_after["visibility"] == "private"
    finally:
        app.dependency_overrides.clear()
        if priv_board_id:
            exec_sql_sync("DELETE FROM public.live_class_whiteboards WHERE id = %s::uuid;", (priv_board_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.profiles WHERE id IN (%s::uuid, %s::uuid);", (extra_prof_id, extra_pu_id), fetch=False)
        exec_sql_sync("DELETE FROM public.platform_users WHERE id = %s::uuid;", (extra_pu_id,), fetch=False)
        exec_sql_sync("DELETE FROM auth.users WHERE id IN (%s::uuid, %s::uuid);", (extra_prof_id, extra_pu_id), fetch=False)


def test_03_antigravity_cli_persistence_and_volume_config(tmp_path):
    """Verify ANTIGRAVITY_HOME pinning, XDG isolation, session survival on timeout, explicit logout clear, & Docker mount."""
    # 1) Verify docker-compose & entrypoint wire persistent antigravity_home volume
    compose_txt = (REPO_ROOT / "docker-compose.yml").read_text(encoding="utf-8")
    assert "./volumes/antigravity_home:/app/volumes/antigravity_home" in compose_txt
    assert "ANTIGRAVITY_HOME: /app/volumes/antigravity_home" in compose_txt
    entrypoint_txt = (REPO_ROOT / "api" / "entrypoint.sh").read_text(encoding="utf-8")
    assert "/app/volumes/antigravity_home" in entrypoint_txt

    # 2) Verify service env pinning & session persistence behavior
    orig_env = os.environ.get("ANTIGRAVITY_HOME")
    os.environ["ANTIGRAVITY_HOME"] = str(tmp_path)
    agy_svc.invalidate_status_cache()
    try:
        assert agy_svc._get_global_home() == tmp_path
        env = agy_svc._cli_env(scope="global")
        assert env["HOME"] == str(tmp_path)
        assert env["XDG_CONFIG_HOME"] == str(tmp_path / ".config")
        assert env["XDG_DATA_HOME"] == str(tmp_path / ".local" / "share")
        assert env["XDG_STATE_HOME"] == str(tmp_path / ".local" / "state")
        assert env["XDG_CACHE_HOME"] == str(tmp_path / ".cache")
        for key in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME"):
            assert Path(env[key]).is_dir()

        # Logged-in check writes marker; transient timeout must NOT clear marker or poison cache
        with patch.object(agy_svc, "find_agy_binary", return_value="/usr/local/bin/agy"):
            class _OkProc:
                returncode = 0
                stdout = "Signed in as owner@shamiit.com (Google OAuth)"
                stderr = ""

            with patch.object(agy_svc, "_run_sync_cli", return_value=_OkProc()):
                st1 = asyncio.run(agy_svc.get_status(force_refresh=True, scope="global"))
            assert st1["logged_in"] is True
            assert st1["email"] == "owner@shamiit.com"
            assert agy_svc._read_session_marker(scope="global") is not None

            # Simulate transient subprocess timeout -> marker survives AND not cached as logged_out!
            import subprocess
            with patch.object(agy_svc, "_run_sync_cli", side_effect=subprocess.TimeoutExpired("agy", 12)):
                st_timeout = asyncio.run(agy_svc.get_status(force_refresh=True, scope="global"))
            assert st_timeout["logged_in"] is False
            assert agy_svc._read_session_marker(scope="global") is not None

            # Recovery works cleanly on next status call without force_refresh because transient error wasn't cached!
            with patch.object(agy_svc, "_run_sync_cli", return_value=_OkProc()):
                refreshed_count = asyncio.run(agy_svc.refresh_active_sessions())
                assert refreshed_count == 1
                st_rec = asyncio.run(agy_svc.get_status(force_refresh=False, scope="global"))
            assert st_rec["logged_in"] is True

            # Explicit logout clears marker cleanly
            class _LoggedOutProc:
                returncode = 1
                stdout = "Not logged in"
                stderr = ""

            with patch.object(agy_svc, "_run_sync_cli", return_value=_LoggedOutProc()):
                out = asyncio.run(agy_svc.logout(scope="global"))
            assert out["success"] is True
            assert agy_svc._read_session_marker(scope="global") is None
    finally:
        agy_svc.invalidate_status_cache()
        if orig_env is None:
            os.environ.pop("ANTIGRAVITY_HOME", None)
        else:
            os.environ["ANTIGRAVITY_HOME"] = orig_env
