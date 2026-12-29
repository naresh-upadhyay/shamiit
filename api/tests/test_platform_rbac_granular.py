"""
End-to-end unit & authorization tests for Platform RBAC granular permissions:
1. CRUD / tab / feature / screen permission matching + explicit deny precedence.
2. FastAPI endpoint authorization (403 when lacking exact read/create/update/delete/tab/feature permission).
3. Live PostgreSQL stored-procedure verification (role inheritance stops at system owner, user overrides allow/deny).
"""
import os
import uuid
import pytest
from fastapi.testclient import TestClient

os.environ.setdefault("TESTING", "1")

from app.core.platform_security import get_platform_user, has_platform_permission
from app.core.security import get_current_user
from app.middleware.auth import get_current_user as middleware_get_current_user
from app.main import app


def test_has_platform_permission_crud_and_deny_precedence():
    read_only = {
        "id": "u-1",
        "is_platform_owner": False,
        "permissions": [
            "platform.roles.read",
            "platform.roles.crud.read",
            "platform.roles.tab.roles.view",
        ],
        "denied_permissions": [],
    }
    assert has_platform_permission(read_only, "platform.roles.read") is True
    assert has_platform_permission(read_only, "platform.roles.crud.read") is True
    assert has_platform_permission(read_only, "platform.roles.tab.roles.view") is True
    assert has_platform_permission(read_only, "platform.roles.crud.create") is False
    assert has_platform_permission(read_only, "platform.roles.crud.update") is False
    assert has_platform_permission(read_only, "platform.roles.crud.delete") is False
    assert has_platform_permission(read_only, "platform.roles.tab.assign_permissions.view") is False

    denied_actor = {
        "id": "u-2",
        "is_platform_owner": False,
        "permissions": ["platform.roles.manage", "platform.vault.read"],
        "denied_permissions": [
            "platform.roles.crud.delete",
            "platform.roles.tab.user_overrides.view",
            "platform.vault.feature.reveal",
        ],
    }
    # Legacy .manage grants create/update/read/other tabs, but explicit deny wins
    assert has_platform_permission(denied_actor, "platform.roles.crud.create") is True
    assert has_platform_permission(denied_actor, "platform.roles.crud.update") is True
    assert has_platform_permission(denied_actor, "platform.roles.tab.assign_permissions.view") is True
    assert has_platform_permission(denied_actor, "platform.roles.crud.delete") is False
    assert has_platform_permission(denied_actor, "platform.roles.tab.user_overrides.view") is False
    assert has_platform_permission(denied_actor, "platform.vault.feature.reveal") is False

    owner = {"id": "u-root", "is_platform_owner": True, "permissions": [], "denied_permissions": []}
    assert has_platform_permission(owner, "platform.roles.crud.delete") is True
    assert has_platform_permission(owner, "platform.vault.feature.reveal") is True


def test_endpoints_enforce_granular_crud_and_tab_permissions():
    read_only_user = {
        "id": "00000000-0000-0000-0000-000000000099",
        "email": "readonly-qa@shamiit.com",
        "role": "qa_viewer",
        "is_platform_owner": False,
        "permissions": [
            "platform.roles.read",
            "platform.roles.crud.read",
            "platform.roles.tab.roles.view",
            "platform.modules.read",
            "platform.modules.crud.read",
            "platform.modules.tab.all_modules.view",
            "platform.vault.read",
            "platform.vault.crud.read",
            "platform.infra.read",
            "platform.infra.crud.read",
            "platform.infra.tab.overview.view",
            "platform.audit.read",
            "platform.audit.crud.read",
            "platform.users.read",
            "platform.users.crud.read",
        ],
        "denied_permissions": [
            "platform.roles.tab.assign_permissions.view",
            "platform.roles.crud.create",
            "platform.roles.crud.update",
            "platform.roles.crud.delete",
            "platform.vault.feature.reveal",
            "platform.audit.export",
        ],
    }

    app.dependency_overrides[get_platform_user] = lambda: read_only_user
    app.dependency_overrides[get_current_user] = lambda: read_only_user
    app.dependency_overrides[middleware_get_current_user] = lambda: read_only_user
    try:
        client = TestClient(app)

        # Roles: read-only cannot create/update/delete or mutate role matrix
        assert client.post("/api/platform/roles", json={"code": "X", "display_name": "X"}).status_code == 403
        assert client.put("/api/platform/roles/role-1", json={"code": "X", "display_name": "X"}).status_code == 403
        assert client.delete("/api/platform/roles/role-1").status_code == 403
        assert client.put("/api/platform/roles/role-1/matrix", json={"permission_keys": []}).status_code == 403
        assert client.post("/api/admin/institutes/roles", json={"name": "X"}).status_code == 403

        # Vault: read-only user cannot reveal secret value or create/delete secrets
        assert client.post("/api/platform/compat/admin-vault/secrets", json={"key_name": "K", "value": "V"}).status_code == 403
        assert client.get("/api/platform/compat/admin-vault/secrets/sec-1/value").status_code == 403
        assert client.delete("/api/platform/compat/admin-vault/secrets/sec-1").status_code == 403

        # Users: read-only user cannot create or assign managers
        assert client.post("/api/platform/users", json={"email": "x@y.com", "full_name": "X", "role_codes": []}).status_code == 403
        assert client.post("/api/platform/compat/auth/users/assign-manager", json={"user_ids": ["u1"], "manager_id": "m1"}).status_code == 403

        # Modules: read-only cannot create/update/delete modules or categories
        assert client.post("/api/platform/modules/catalog", json={"name": "Mod"}).status_code == 403
        assert client.put("/api/platform/modules/catalog/mod-1", json={"is_enabled": False}).status_code == 403
        assert client.delete("/api/platform/modules/catalog/mod-1").status_code == 403

        # Infra: read-only cannot run terminal or control services
        assert client.post(
            "/api/platform/compat/admin-institutes/infra/terminal/run",
            json={"server_name": "master", "command": "uptime"},
        ).status_code == 403
        assert client.post(
            "/api/platform/compat/admin-institutes/infra/services/control",
            json={"service_name": "shamiit-master-api", "action": "restart"},
        ).status_code == 403

        # Audit logs: cannot export when platform.audit.export is denied (compat & direct)
        assert client.get("/api/admin/audit-logs/export").status_code == 403
        assert client.get("/api/platform/compat/admin-audit-logs/export").status_code == 403

        # Roles Hierarchy PDF: requires platform.roles.feature.export (tab.hierarchy.view alone is insufficient)
        assert client.get("/api/platform/compat/admin-institutes/roles/hierarchy/pdf").status_code == 403

        # Lookups catalog management requires platform.lookups.read
        assert client.get("/api/platform/lookups").status_code == 403
    finally:
        app.dependency_overrides.pop(get_platform_user, None)
        app.dependency_overrides.pop(get_current_user, None)
        app.dependency_overrides.pop(middleware_get_current_user, None)


def test_shared_rbac_bridge_enforces_crud_separately_for_platform_users():
    from app.services.rbac_service import has_permission

    finance_read_only = {
        "id": "u-fin-ro",
        "is_system_root": False,
        "permissions": ["platform.finance.read", "platform.finance.crud.read", "platform.hr.recruitment.read"],
        "denied_permissions": ["platform.finance.crud.update"],
    }
    assert has_permission(finance_read_only, "accounting_finance.screen.main.view") is True
    assert has_permission(finance_read_only, "accounting_finance.screen.main.create") is False
    assert has_permission(finance_read_only, "accounting_finance.screen.main.update") is False
    assert has_permission(finance_read_only, "accounting_finance.screen.main.delete") is False
    assert has_permission(finance_read_only, "hr_suite.screen.recruitment.view") is True
    assert has_permission(finance_read_only, "hr_suite.screen.recruitment.create") is False
    assert has_permission(finance_read_only, "hr_suite.screen.payroll.view") is False

    xp_operator = {
        "id": "u-xp-ops",
        "is_system_root": False,
        "permissions": ["platform.leaderboard.read", "platform.leaderboard.crud.update"],
        "denied_permissions": ["xp.reverse"],
    }
    assert has_permission(xp_operator, "xp.view") is True
    assert has_permission(xp_operator, "xp.award") is True
    assert has_permission(xp_operator, "xp.reverse") is False


def test_live_postgres_sp_inheritance_boundary_and_overrides():
    from app.services.db_pool import exec_one_sync, exec_sql_sync

    # Skip cleanly only if PostgreSQL isn't reachable in an offline environment
    try:
        cnt_row = exec_one_sync(
            "SELECT COUNT(*)::int AS cnt FROM public.platform_permissions WHERE permission_key LIKE %s;",
            ("platform.%",),
        )
    except Exception as exc:
        pytest.skip(f"PostgreSQL unavailable: {exc}")

    assert (cnt_row or {}).get("cnt", 0) >= 200

    tag = uuid.uuid4().hex[:8]
    role_id = str(uuid.uuid4())
    user_id = str(uuid.uuid4())
    auth_uid = str(uuid.uuid4())
    email = f"rbac-sp-test-{tag}@shamiit.test"

    try:
        owner_role = exec_one_sync(
            "SELECT id::text AS id FROM public.platform_roles WHERE is_system_owner = TRUE LIMIT 1;"
        )
        parent_id = (owner_role or {}).get("id")

        exec_sql_sync(
            """
            INSERT INTO public.platform_roles
              (id, code, name, display_name, hierarchy_level, parent_role_id, inherit_permissions, is_system_owner, is_active)
            VALUES
              (%s::uuid, %s, %s, %s, 50, %s::uuid, TRUE, FALSE, TRUE);
            """,
            (role_id, f"QA_RBAC_{tag}", f"qa_rbac_{tag}", f"QA RBAC {tag}", parent_id),
        )
        for pkey in (
            "platform.roles.read",
            "platform.roles.crud.read",
            "platform.roles.tab.assign_permissions.view",
        ):
            exec_sql_sync(
                """
                INSERT INTO public.platform_role_permissions (role_id, permission_key, effect, scope_level)
                VALUES (%s::uuid, %s, 'allow', 'PLATFORM')
                ON CONFLICT (role_id, permission_key) DO UPDATE SET effect = 'allow';
                """,
                (role_id, pkey),
            )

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
                'authenticated', 'authenticated', %s, '',
                NOW(), '{"provider": "email", "providers": ["email"]}'::jsonb,
                '{"full_name": "QA RBAC User"}'::jsonb,
                NOW(), NOW(), FALSE, '', '', '', ''
            );
            """,
            (user_id, email),
            fetch=False,
        )
        exec_sql_sync(
            """
            INSERT INTO public.platform_users
              (id, email, full_name, status, is_platform_owner, mfa_enforced)
            VALUES
              (%s::uuid, %s, 'QA RBAC User', 'active', FALSE, FALSE);
            """,
            (user_id, email),
            fetch=False,
        )
        exec_sql_sync(
            """
            INSERT INTO public.platform_user_roles (platform_user_id, role_id, is_active)
            VALUES (%s::uuid, %s::uuid, TRUE);
            """,
            (user_id, role_id),
            fetch=False,
        )

        # User overrides: allow vault.read, explicitly deny roles.crud.delete
        exec_sql_sync(
            "SELECT public.fn_platform_rbac_upsert_user_override(%s::uuid, %s, 'allow', 'PLATFORM', NULL, 'qa-test', %s::uuid);",
            (user_id, "platform.vault.read", user_id),
        )
        exec_sql_sync(
            "SELECT public.fn_platform_rbac_upsert_user_override(%s::uuid, %s, 'deny', 'PLATFORM', NULL, 'qa-test', %s::uuid);",
            (user_id, "platform.roles.crud.delete", user_id),
        )

        row = exec_one_sync(
            "SELECT public.fn_platform_resolve_identity(%s::uuid) AS res;",
            (user_id,),
        )
        res = (row or {}).get("res") or {}
        assert res.get("is_platform_user") is True
        assert res.get("is_platform_owner") is False

        perms = set(res.get("permissions") or [])
        denied = set(res.get("denied_permissions") or [])
        assert "platform.roles.read" in perms
        assert "platform.roles.tab.assign_permissions.view" in perms
        assert "platform.vault.read" in perms
        assert "platform.roles.crud.delete" in denied
        # Inheritance MUST stop below is_system_owner=TRUE parent role
        assert "platform.vault.feature.reveal" not in perms
        assert "platform.users.crud.delete" not in perms
    finally:
        exec_sql_sync("DELETE FROM public.platform_user_permission_overrides WHERE user_id = %s::uuid;", (user_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.platform_user_roles WHERE platform_user_id = %s::uuid;", (user_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.platform_users WHERE id = %s::uuid;", (user_id,), fetch=False)
        exec_sql_sync("DELETE FROM auth.users WHERE id = %s::uuid;", (user_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.platform_role_permissions WHERE role_id = %s::uuid;", (role_id,), fetch=False)
        exec_sql_sync("DELETE FROM public.platform_roles WHERE id = %s::uuid;", (role_id,), fetch=False)

