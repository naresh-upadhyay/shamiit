"""Session-isolated ephemeral owner & ops credentials for Master API E2E tests.

Never assumes or mutates the real production password or MFA state of `owner@shamiit.com`
or `ops@shamiit.com`. Provisions temporary test users in PostgreSQL for the duration of the
pytest process and removes all created rows cleanly on interpreter exit.
"""

from __future__ import annotations

import atexit
import os
import secrets
import uuid
from dataclasses import dataclass
from typing import Optional

from app.services.db_pool import exec_one_sync, exec_sql_sync

_STATE: Optional["EphemeralTestAccounts"] = None


@dataclass
class EphemeralTestAccounts:
    owner_id: str
    owner_auth_id: str
    owner_email: str
    owner_password: str
    ops_id: str
    ops_auth_id: str
    ops_email: str
    ops_password: str


def _ensure_accounts() -> EphemeralTestAccounts:
    global _STATE
    if _STATE is not None:
        return _STATE

    tag = secrets.token_hex(4)
    owner_id = str(uuid.uuid4())
    owner_auth_id = str(uuid.uuid4())
    owner_email = f"ci-e2e-owner-{tag}@shamiit.test"
    owner_pw = f"CiE2eOwner#{tag}!"

    ops_id = str(uuid.uuid4())
    ops_auth_id = str(uuid.uuid4())
    ops_email = f"ci-e2e-ops-{tag}@shamiit.test"
    ops_pw = f"CiE2eOps#{tag}!"

    # Resolve role IDs dynamically (owner = super_admin / partner_success for ops)
    ops_role = exec_one_sync(
        "SELECT id::text FROM public.master_roles WHERE LOWER(code) = 'partner_success' LIMIT 1;"
    )
    ops_role_id = ops_role["id"] if ops_role else None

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
            'authenticated', 'authenticated', %s, crypt(%s, gen_salt('bf')),
            NOW(), '{"provider": "email", "providers": ["email"]}'::jsonb,
            '{"full_name": "CI E2E Owner", "email_verified": true}'::jsonb,
            NOW(), NOW(), FALSE, '', '', '', ''
        );
        """,
        (owner_auth_id, owner_email, owner_pw),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO auth.identities (
            id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at
        )
        VALUES (
            %s::uuid, %s::uuid, %s,
            jsonb_build_object('sub', %s, 'email', %s),
            'email', NOW(), NOW(), NOW()
        );
        """,
        (owner_auth_id, owner_auth_id, owner_auth_id, owner_auth_id, owner_email),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO public.master_users (
            id, employee_code, email, password_hash, full_name, phone,
            department, designation, is_company_owner, status, auth_user_id
        )
        VALUES (
            %s::uuid, %s, %s, crypt(%s, gen_salt('bf')), 'CI E2E Owner', '+919900000001',
            'Executive Leadership', 'CI E2E Owner', TRUE, 'active', %s::uuid
        );
        """,
        (owner_id, f"CI-OWN-{tag.upper()}", owner_email, owner_pw, owner_auth_id),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO public.platform_users (
            id, email, full_name, phone, department, designation, status,
            is_platform_owner, mfa_enforced
        )
        VALUES (
            %s::uuid, %s, 'CI E2E Owner', '+919900000001', 'Executive Leadership',
            'CI E2E Owner', 'active', TRUE, FALSE
        );
        """,
        (owner_auth_id, owner_email),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO public.profiles (
            id, institute_id, user_id, full_name, role, department, designation,
            email, phone, status, failed_login_attempts
        )
        VALUES (
            %s::uuid, '00000000-0000-0000-0000-000000000001'::uuid, %s, 'CI E2E Owner',
            'super_admin', 'Executive Leadership', 'CI E2E Owner',
            %s, '+919900000001', 'Active', 0
        )
        ON CONFLICT (id) DO NOTHING;
        """,
        (owner_id, f"CI-OWN-{tag.upper()}", owner_email),
        fetch=False,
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
            'authenticated', 'authenticated', %s, crypt(%s, gen_salt('bf')),
            NOW(), '{"provider": "email", "providers": ["email"]}'::jsonb,
            '{"full_name": "CI E2E Ops", "email_verified": true}'::jsonb,
            NOW(), NOW(), FALSE, '', '', '', ''
        );
        """,
        (ops_auth_id, ops_email, ops_pw),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO auth.identities (
            id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at
        )
        VALUES (
            %s::uuid, %s::uuid, %s,
            jsonb_build_object('sub', %s, 'email', %s),
            'email', NOW(), NOW(), NOW()
        );
        """,
        (ops_auth_id, ops_auth_id, ops_auth_id, ops_auth_id, ops_email),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO public.master_users (
            id, employee_code, email, password_hash, full_name, phone,
            department, designation, role_id, is_company_owner, status, auth_user_id
        )
        VALUES (
            %s::uuid, %s, %s, crypt(%s, gen_salt('bf')), 'CI E2E Ops', '+919900000002',
            'Partner Operations', 'CI Partner Success', %s::uuid, FALSE, 'active', %s::uuid
        );
        """,
        (ops_id, f"CI-OPS-{tag.upper()}", ops_email, ops_pw, ops_role_id, ops_auth_id),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO public.profiles (
            id, institute_id, user_id, full_name, role, department, designation,
            email, phone, status, failed_login_attempts
        )
        VALUES (
            %s::uuid, '00000000-0000-0000-0000-000000000001'::uuid, %s, 'CI E2E Ops',
            'staff', 'Partner Operations', 'CI Partner Success',
            %s, '+919900000002', 'Active', 0
        )
        ON CONFLICT (id) DO NOTHING;
        """,
        (ops_id, f"CI-OPS-{tag.upper()}", ops_email),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO public.central_identities (
            id, auth_user_id, email, phone, full_name, password_hash, source_stack, status
        )
        VALUES (
            %s::uuid, %s::uuid, %s, '+919900000001', 'CI E2E Owner', crypt(%s, gen_salt('bf')), 'master', 'active'
        )
        ON CONFLICT (id) DO NOTHING;
        """,
        (owner_id, owner_auth_id, owner_email, owner_pw),
        fetch=False,
    )

    exec_sql_sync(
        """
        INSERT INTO public.central_identity_memberships (
            identity_id, org_id, external_user_id, role_code, portal_scope, app_code,
            department, designation, is_primary, status
        )
        VALUES (
            %s::uuid, '00000000-0000-0000-0000-000000000001'::uuid, %s::uuid,
            'super_admin', 'master', 'master',
            'Executive Leadership', 'CI E2E Owner', TRUE, 'active'
        )
        ON CONFLICT (identity_id, org_id, portal_scope) DO NOTHING;
        """,
        (owner_id, owner_id),
        fetch=False,
    )

    _STATE = EphemeralTestAccounts(
        owner_id=owner_id,
        owner_auth_id=owner_auth_id,
        owner_email=owner_email,
        owner_password=owner_pw,
        ops_id=ops_id,
        ops_auth_id=ops_auth_id,
        ops_email=ops_email,
        ops_password=ops_pw,
    )
    atexit.register(_cleanup_accounts)
    return _STATE


def _cleanup_accounts() -> None:
    global _STATE
    st = _STATE
    if not st:
        return
    _STATE = None
    emails = (st.owner_email, st.ops_email)
    uids = (st.owner_id, st.ops_id, st.owner_auth_id, st.ops_auth_id)
    for sql, params in [
        ("DELETE FROM public.platform_auth_otps WHERE LOWER(email) = ANY(%s);", (list(emails),)),
        ("DELETE FROM public.master_auth_otps WHERE LOWER(email) = ANY(%s);", (list(emails),)),
        ("DELETE FROM public.master_login_history WHERE LOWER(email) = ANY(%s);", (list(emails),)),
        ("DELETE FROM public.master_audit_logs WHERE LOWER(actor_email) = ANY(%s);", (list(emails),)),
        ("DELETE FROM public.platform_user_sessions WHERE platform_user_id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.central_sessions WHERE identity_id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.central_identity_memberships WHERE identity_id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.central_identities WHERE id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.master_sessions WHERE user_id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.work_item_assignees WHERE user_id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.live_classes WHERE teacher_id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.notices WHERE author_id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.messages WHERE receiver_id = ANY(%s::uuid[]) OR sender_id = ANY(%s::uuid[]);", (list(uids), list(uids))),
        ("DELETE FROM public.lookup_values WHERE created_by = ANY(%s::uuid[]) OR updated_by = ANY(%s::uuid[]) OR deleted_by = ANY(%s::uuid[]);", (list(uids), list(uids), list(uids))),
        ("DELETE FROM public.lookup_keys WHERE created_by = ANY(%s::uuid[]) OR updated_by = ANY(%s::uuid[]) OR deleted_by = ANY(%s::uuid[]);", (list(uids), list(uids), list(uids))),
        ("DELETE FROM public.profiles WHERE id = ANY(%s::uuid[]);", (list(uids),)),
        ("DELETE FROM public.master_users WHERE id = ANY(%s::uuid[]);", ([st.owner_id, st.ops_id],)),
        ("DELETE FROM public.platform_users WHERE id = %s::uuid;", (st.owner_auth_id,)),
        ("DELETE FROM auth.users WHERE LOWER(email) = ANY(%s);", (list(emails),)),
    ]:
        try:
            exec_sql_sync(sql, params, fetch=False)
        except Exception:
            pass


def owner_creds() -> tuple[str, str]:
    st = _ensure_accounts()
    return st.owner_email, st.owner_password


def ops_creds() -> tuple[str, str]:
    st = _ensure_accounts()
    return st.ops_email, st.ops_password
