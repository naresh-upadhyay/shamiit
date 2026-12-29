"""
Platform Staff Users & Platform RBAC Management Endpoints
=========================================================
Manages internal platform staff (`platform_users`), role assignments,
institute-scope restrictions, platform roles (`platform_roles`), permission matrix,
anti-escalation checks, and role change history.
"""

from __future__ import annotations

import secrets
from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Request
from pydantic import BaseModel

from app.core.platform_security import record_platform_audit, require_platform_permission
from app.services.db_pool import call_sp, exec_one, exec_sql
from app.services.supabase_client import get_supabase

router = APIRouter(tags=["Platform Users & RBAC"])


class PlatformUserCreateRequest(BaseModel):
    email: str
    full_name: str
    phone: Optional[str] = None
    department: Optional[str] = "Platform Operations"
    designation: Optional[str] = "Platform Staff"
    password: Optional[str] = None
    status: Optional[str] = "active"
    mfa_enforced: bool = True
    all_institutes_scope: bool = True
    role_codes: List[str]
    institute_ids: Optional[List[str]] = None


class PlatformUserUpdateRequest(BaseModel):
    email: Optional[str] = None
    full_name: str
    phone: Optional[str] = None
    department: Optional[str] = "Platform Operations"
    designation: Optional[str] = "Platform Staff"
    status: str = "active"
    mfa_enforced: bool = True
    all_institutes_scope: bool = True
    role_codes: List[str]
    institute_ids: Optional[List[str]] = None


class PlatformRoleUpsertRequest(BaseModel):
    role_id: Optional[str] = None
    code: str
    display_name: str
    description: Optional[str] = None
    hierarchy_level: Optional[int] = 3
    is_active: Optional[bool] = True


class PlatformRoleMatrixSaveRequest(BaseModel):
    permission_keys: List[str]
    reason: Optional[str] = None


_HQ_ORG_ID = "00000000-0000-0000-0000-000000000001"


def _map_master_role_code(role_codes: List[str], is_owner: bool) -> str:
    if is_owner:
        return "company_owner"
    upper = " ".join((c or "").upper() for c in (role_codes or []))
    if "PLATFORM_OWNER" in upper:
        return "company_owner"
    if any(k in upper for k in ("TECH", "SRE", "INFRA", "ADMIN", "DEVOPS")):
        return "platform_sre"
    if any(k in upper for k in ("FIN", "BILL", "ACCOUNT")):
        return "finance_ops"
    if "HR" in upper:
        return "hr_ops"
    return "partner_success"


async def _sync_platform_user_to_master_and_central(
    *,
    user_id: str,
    email: str,
    full_name: str,
    phone: Optional[str],
    department: Optional[str],
    designation: Optional[str],
    status: Optional[str],
    role_codes: List[str],
    all_institutes_scope: bool,
    institute_ids: Optional[List[str]] = None,
    raw_password: Optional[str] = None,
) -> None:
    """Keep master_users, central_identities, and central_identity_memberships in sync with platform_users."""
    clean_email = (email or "").strip().lower()
    if not clean_email:
        return
    clean_name = (full_name or clean_email.split("@")[0]).strip()
    clean_phone = (phone or "").strip()
    clean_dept = (department or "Platform Operations").strip()
    clean_desig = (designation or "Platform Staff").strip()
    clean_status = (status or "active").strip().lower()
    if clean_status not in ("active", "inactive", "suspended"):
        clean_status = "active"
    is_owner = any((c or "").strip().upper() == "PLATFORM_OWNER" for c in (role_codes or []))
    is_hq_user = bool(all_institutes_scope or is_owner)
    m_role_code = _map_master_role_code(role_codes, is_owner)

    # Pull bcrypt hash from auth.users when no plaintext password was supplied
    pw_hash_sql = "crypt(%s, gen_salt('bf'))" if raw_password else None
    mu_id = None

    if is_hq_user:
        role_row = await exec_one(
            "SELECT id::text FROM public.master_roles WHERE code = %s LIMIT 1;",
            (m_role_code,),
        )
        role_id = role_row["id"] if role_row else None
        existing_mu = await exec_one(
            "SELECT id::text FROM public.master_users WHERE LOWER(TRIM(email)) = %s LIMIT 1;",
            (clean_email,),
        )
        if existing_mu:
            mu_id = existing_mu["id"]
            if raw_password:
                await exec_sql(
                    """
                    UPDATE public.master_users
                    SET full_name = %s, phone = %s, department = %s, designation = %s,
                        role_id = COALESCE(%s::uuid, role_id), is_company_owner = %s,
                        status = %s, auth_user_id = COALESCE(auth_user_id, %s::uuid),
                        password_hash = crypt(%s, gen_salt('bf')), deleted_at = NULL, updated_at = NOW()
                    WHERE id = %s::uuid;
                    """,
                    (clean_name, clean_phone, clean_dept, clean_desig, role_id, is_owner, clean_status, user_id, raw_password, mu_id),
                    fetch=False,
                )
            else:
                await exec_sql(
                    """
                    UPDATE public.master_users
                    SET full_name = %s, phone = %s, department = %s, designation = %s,
                        role_id = COALESCE(%s::uuid, role_id), is_company_owner = %s,
                        status = %s, auth_user_id = COALESCE(auth_user_id, %s::uuid),
                        deleted_at = NULL, updated_at = NOW()
                    WHERE id = %s::uuid;
                    """,
                    (clean_name, clean_phone, clean_dept, clean_desig, role_id, is_owner, clean_status, user_id, mu_id),
                    fetch=False,
                )
        else:
            emp_code = f"EMP-{user_id.replace('-', '')[:8].upper()}"
            if raw_password:
                ins = await exec_one(
                    """
                    INSERT INTO public.master_users (
                        employee_code, email, password_hash, full_name, phone, department, designation,
                        role_id, is_company_owner, status, auth_user_id
                    ) VALUES (%s, %s, crypt(%s, gen_salt('bf')), %s, %s, %s, %s, %s::uuid, %s, %s, %s::uuid)
                    ON CONFLICT (email) DO UPDATE SET
                        full_name = EXCLUDED.full_name, status = EXCLUDED.status,
                        auth_user_id = COALESCE(public.master_users.auth_user_id, EXCLUDED.auth_user_id),
                        deleted_at = NULL, updated_at = NOW()
                    RETURNING id::text;
                    """,
                    (emp_code, clean_email, raw_password, clean_name, clean_phone, clean_dept, clean_desig, role_id, is_owner, clean_status, user_id),
                )
            else:
                fallback_pw = secrets.token_urlsafe(18) + "A1!"
                ins = await exec_one(
                    """
                    INSERT INTO public.master_users (
                        employee_code, email, password_hash, full_name, phone, department, designation,
                        role_id, is_company_owner, status, auth_user_id
                    ) VALUES (
                        %s, %s,
                        COALESCE((SELECT NULLIF(encrypted_password, '') FROM auth.users WHERE LOWER(email) = %s AND deleted_at IS NULL LIMIT 1), crypt(%s, gen_salt('bf'))),
                        %s, %s, %s, %s, %s::uuid, %s, %s, %s::uuid
                    )
                    ON CONFLICT (email) DO UPDATE SET
                        full_name = EXCLUDED.full_name, status = EXCLUDED.status,
                        auth_user_id = COALESCE(public.master_users.auth_user_id, EXCLUDED.auth_user_id),
                        deleted_at = NULL, updated_at = NOW()
                    RETURNING id::text;
                    """,
                    (emp_code, clean_email, clean_email, fallback_pw, clean_name, clean_phone, clean_dept, clean_desig, role_id, is_owner, clean_status, user_id),
                )
            mu_id = ins["id"] if ins else None

    # Sync central_identities
    if raw_password:
        ci = await exec_one(
            """
            INSERT INTO public.central_identities (
                auth_user_id, email, phone, full_name, password_hash, source_stack, status
            ) VALUES (%s::uuid, %s, %s, %s, crypt(%s, gen_salt('bf')), 'master', %s)
            ON CONFLICT ((LOWER(email))) WHERE deleted_at IS NULL DO UPDATE SET
                auth_user_id = COALESCE(public.central_identities.auth_user_id, EXCLUDED.auth_user_id),
                phone = COALESCE(NULLIF(EXCLUDED.phone, ''), public.central_identities.phone),
                full_name = EXCLUDED.full_name,
                password_hash = EXCLUDED.password_hash,
                status = EXCLUDED.status,
                updated_at = NOW()
            RETURNING id::text;
            """,
            (user_id, clean_email, clean_phone, clean_name, raw_password, clean_status),
        )
    else:
        ci = await exec_one(
            """
            INSERT INTO public.central_identities (
                auth_user_id, email, phone, full_name, password_hash, source_stack, status
            ) VALUES (
                %s::uuid, %s, %s, %s,
                (SELECT NULLIF(encrypted_password, '') FROM auth.users WHERE LOWER(email) = %s AND deleted_at IS NULL LIMIT 1),
                'master', %s
            )
            ON CONFLICT ((LOWER(email))) WHERE deleted_at IS NULL DO UPDATE SET
                auth_user_id = COALESCE(public.central_identities.auth_user_id, EXCLUDED.auth_user_id),
                phone = COALESCE(NULLIF(EXCLUDED.phone, ''), public.central_identities.phone),
                full_name = EXCLUDED.full_name,
                password_hash = COALESCE(NULLIF(public.central_identities.password_hash, ''), EXCLUDED.password_hash),
                status = EXCLUDED.status,
                updated_at = NOW()
            RETURNING id::text;
            """,
            (user_id, clean_email, clean_phone, clean_name, clean_email, clean_status),
        )

    ident_id = ci["id"] if ci else None
    if ident_id:
        if is_hq_user:
            await exec_sql(
                """
                INSERT INTO public.central_identity_memberships (
                    identity_id, org_id, external_user_id, role_code, portal_scope,
                    app_code, department, designation, is_primary, status
                ) VALUES (%s::uuid, %s::uuid, %s::uuid, %s, 'master', 'master', %s, %s, TRUE, %s)
                ON CONFLICT (identity_id, org_id, portal_scope) DO UPDATE SET
                    external_user_id = COALESCE(EXCLUDED.external_user_id, public.central_identity_memberships.external_user_id),
                    role_code = EXCLUDED.role_code,
                    department = EXCLUDED.department,
                    designation = EXCLUDED.designation,
                    status = EXCLUDED.status,
                    updated_at = NOW();
                """,
                (ident_id, _HQ_ORG_ID, mu_id or user_id, m_role_code, clean_dept, clean_desig, clean_status),
                fetch=False,
            )
        else:
            from app.services.central_identity_service import reconcile_identity_for_email
            await reconcile_identity_for_email(clean_email)
            for org_id in (institute_ids or []):
                try:
                    await exec_sql(
                        """
                        INSERT INTO public.central_identity_memberships (
                            identity_id, org_id, external_user_id, role_code, portal_scope,
                            app_code, department, designation, is_primary, status
                        ) SELECT %s::uuid, o.id, %s::uuid, %s,
                                 CASE WHEN o.org_type = 'PARTNER' THEN 'partner' ELSE 'admin' END,
                                 CASE WHEN o.org_type = 'PARTNER' THEN 'edushamiit_partners' ELSE 'edushamiit_admin' END,
                                 %s, %s,
                                 NOT EXISTS (
                                     SELECT 1 FROM public.central_identity_memberships ex
                                     WHERE ex.identity_id = %s::uuid AND LOWER(ex.status) = 'active' AND ex.is_primary = TRUE
                                 ),
                                 %s
                        FROM public.central_organizations o
                        WHERE o.id = %s::uuid AND o.deleted_at IS NULL
                        ON CONFLICT (identity_id, org_id, portal_scope) DO UPDATE SET
                            status = EXCLUDED.status,
                            updated_at = NOW();
                        """,
                        (ident_id, user_id, m_role_code, clean_dept, clean_desig, ident_id, clean_status, str(org_id)),
                        fetch=False,
                    )
                except Exception:
                    continue

        if clean_status != "active":
            await exec_sql(
                "UPDATE public.central_sessions SET is_active = FALSE, revoked_at = NOW() WHERE identity_id = %s::uuid;",
                (ident_id,),
                fetch=False,
            )
            if mu_id:
                await exec_sql(
                    "UPDATE public.master_sessions SET is_active = FALSE WHERE user_id = %s::uuid;",
                    (mu_id,),
                    fetch=False,
                )


@router.get("/users")
async def list_platform_users(
    search: Optional[str] = Query(None),
    status: Optional[str] = Query(None),
    role_code: Optional[str] = Query(None),
    mfa_filter: Optional[str] = Query(None),
    scope_filter: Optional[str] = Query(None),
    sort_by: str = Query("created_at"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("DESC"),
    _: dict = Depends(require_platform_permission("platform.users.read")),
):
    sd = "ASC" if (sort_dir or sort_order or "DESC").upper() == "ASC" else "DESC"
    items = await call_sp("fn_platform_list_users_v2", "%s, %s, %s, %s, %s, %s, %s", (search, status, role_code, mfa_filter, scope_filter, sort_by or "created_at", sd))
    return {"success": True, "data": items if isinstance(items, list) else []}


@router.post("/users")
async def create_platform_user(
    body: PlatformUserCreateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.manage")),
):
    email = body.email.strip().lower()
    if not email or "@" not in email:
        raise HTTPException(status_code=400, detail="Valid email is required")
    if not body.role_codes:
        raise HTTPException(status_code=400, detail="At least one platform role is required")
    if "PLATFORM_OWNER" in [r.upper() for r in body.role_codes] and not actor.get("is_platform_owner"):
        raise HTTPException(status_code=403, detail="Only a Platform Owner can assign the PLATFORM_OWNER role")

    sb = get_supabase()
    # Create or locate GoTrue auth user cleanly
    pwd = body.password if (body.password and len(body.password) >= 8) else (secrets.token_urlsafe(16) + "A1!")
    user_id = None
    try:
        auth_resp = await sb.auth().admin_create_user(
            {
                "email": email,
                "password": pwd,
                "email_confirm": True,
                "app_metadata": {"token_domain": "platform"},
            }
        )
        user_id = str(auth_resp.user.id)
    except Exception:
        # Look up existing auth.users row via pooled helper if user already exists in Auth
        from app.services.db_pool import exec_sql

        rows = await exec_sql("SELECT id FROM auth.users WHERE LOWER(email) = %s LIMIT 1", (email,))
        if rows:
            user_id = str(rows[0]["id"])
        else:
            raise HTTPException(status_code=400, detail="Failed to provision platform user in Auth")

    try:
        res = await call_sp(
            "fn_platform_upsert_user",
            "%s::UUID, %s, %s, %s, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::TEXT[], %s::UUID[], %s::UUID",
            (
                user_id,
                email,
                body.full_name,
                body.phone,
                body.department,
                body.designation,
                body.status,
                body.mfa_enforced,
                body.all_institutes_scope,
                body.role_codes,
                body.institute_ids or [],
                actor["id"],
            ),
        )
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to save platform user"))

    try:
        await _sync_platform_user_to_master_and_central(
            user_id=user_id,
            email=email,
            full_name=body.full_name,
            phone=body.phone,
            department=body.department,
            designation=body.designation,
            status=body.status,
            role_codes=body.role_codes,
            all_institutes_scope=body.all_institutes_scope,
            institute_ids=body.institute_ids,
            raw_password=body.password if (body.password and len(body.password) >= 8) else None,
        )
    except Exception as sync_exc:
        import logging as _logging
        _logging.getLogger(__name__).warning("platform->master sync failed for %s: %s", email, sync_exc)

    await record_platform_audit(
        actor,
        "PLATFORM_USER_CREATED",
        "platform_users",
        user_id,
        target_user_id=user_id,
        request=request,
        metadata={"email": email, "roles": body.role_codes},
    )
    welcome_sent = False
    try:
        from app.services.email_service import dispatch_master_welcome_email
        welcome_sent = await dispatch_master_welcome_email(
            scope="platform",
            user_id=user_id,
            email=email,
            full_name=body.full_name,
            role_label=", ".join(body.role_codes),
            request_host=request.headers.get("host"),
        )
    except Exception:
        welcome_sent = False
    return {"success": True, "data": {**(res if isinstance(res, dict) else {}), "welcome_email_sent": welcome_sent}}


@router.put("/users/{user_id}")
async def update_platform_user(
    user_id: str,
    body: PlatformUserUpdateRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.manage")),
):
    from app.services.db_pool import exec_sql

    rows = await exec_sql("SELECT email FROM public.platform_users WHERE id = %s::UUID LIMIT 1", (user_id,))
    if not rows:
        raise HTTPException(status_code=404, detail="Platform user not found")

    old_email = str(rows[0]["email"] or "").strip().lower()
    raw_new = (body.email or "").strip().lower()
    target_email = raw_new if raw_new and "@" in raw_new else old_email
    if target_email != old_email:
        conflict = await exec_sql(
            "SELECT id FROM public.platform_users WHERE LOWER(email) = LOWER(%s) AND id <> %s::UUID AND deleted_at IS NULL LIMIT 1",
            (target_email, user_id),
        )
        if conflict:
            raise HTTPException(status_code=409, detail="Email address is already in use by another platform user")

    try:
        res = await call_sp(
            "fn_platform_upsert_user",
            "%s::UUID, %s, %s, %s, %s, %s, %s, %s::BOOLEAN, %s::BOOLEAN, %s::TEXT[], %s::UUID[], %s::UUID",
            (
                user_id,
                target_email,
                body.full_name,
                body.phone,
                body.department,
                body.designation,
                body.status,
                body.mfa_enforced,
                body.all_institutes_scope,
                body.role_codes,
                body.institute_ids or [],
                actor["id"],
            ),
        )
    except Exception as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Failed to update platform user"))

    if target_email != old_email:
        await exec_sql(
            "UPDATE public.platform_users SET email = %s, updated_by = %s::UUID, updated_at = NOW() WHERE id = %s::UUID",
            (target_email, actor["id"], user_id),
            fetch=False,
        )
        await exec_sql(
            "UPDATE public.master_users SET email = %s, updated_at = NOW() WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL",
            (target_email, old_email),
            fetch=False,
        )
        await exec_sql(
            "UPDATE public.central_identities SET email = %s, updated_at = NOW() WHERE LOWER(email) = LOWER(%s) AND deleted_at IS NULL",
            (target_email, old_email),
            fetch=False,
        )

    try:
        await _sync_platform_user_to_master_and_central(
            user_id=user_id,
            email=target_email,
            full_name=body.full_name,
            phone=body.phone,
            department=body.department,
            designation=body.designation,
            status=body.status,
            role_codes=body.role_codes,
            all_institutes_scope=body.all_institutes_scope,
            institute_ids=body.institute_ids,
        )
    except Exception:
        pass

    await record_platform_audit(
        actor,
        "PLATFORM_USER_UPDATED",
        "platform_users",
        user_id,
        target_user_id=user_id,
        request=request,
        metadata={"roles": body.role_codes, "status": body.status},
    )
    return {"success": True, "data": res}


@router.delete("/users/{user_id}")
async def delete_platform_user(
    user_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.users.manage")),
):
    if str(user_id) == str(actor.get("id")):
        raise HTTPException(status_code=400, detail="Cannot delete your own platform account")

    target = await exec_one(
        "SELECT id::text, email, is_platform_owner FROM public.platform_users WHERE id = %s::UUID AND deleted_at IS NULL LIMIT 1;",
        (user_id,),
    )
    if not target:
        raise HTTPException(status_code=404, detail="Platform user not found")
    if target.get("is_platform_owner"):
        raise HTTPException(status_code=403, detail="Cannot delete Platform Owner account")

    await exec_sql(
        "UPDATE public.platform_admin_sessions SET is_active = FALSE, revoked_at = NOW(), revoke_reason = 'USER_DELETED' WHERE platform_user_id = %s::UUID;",
        (user_id,),
        fetch=False,
    )
    await exec_sql(
        "DELETE FROM public.platform_user_roles WHERE platform_user_id = %s::UUID;",
        (user_id,),
        fetch=False,
    )
    await exec_sql(
        "UPDATE public.platform_users SET deleted_at = NOW(), status = 'inactive', updated_by = %s::UUID, updated_at = NOW() WHERE id = %s::UUID;",
        (actor["id"], user_id),
        fetch=False,
    )
    try:
        t_email = str(target.get("email") or "").strip().lower()
        if t_email:
            await exec_sql(
                """
                UPDATE public.master_sessions SET is_active = FALSE
                WHERE user_id IN (SELECT id FROM public.master_users WHERE LOWER(email) = %s);
                UPDATE public.master_users SET deleted_at = NOW(), status = 'inactive', updated_at = NOW()
                WHERE LOWER(email) = %s AND is_company_owner = FALSE;
                UPDATE public.central_sessions SET is_active = FALSE, revoked_at = NOW()
                WHERE identity_id IN (SELECT id FROM public.central_identities WHERE LOWER(email) = %s);
                UPDATE public.central_identity_memberships SET status = 'inactive', updated_at = NOW()
                WHERE portal_scope = 'master'
                  AND identity_id IN (SELECT id FROM public.central_identities WHERE LOWER(email) = %s);
                """,
                (t_email, t_email, t_email, t_email),
                fetch=False,
            )
    except Exception:
        pass
    await record_platform_audit(
        actor,
        "PLATFORM_USER_DELETED",
        "platform_users",
        user_id,
        target_user_id=user_id,
        request=request,
        metadata={"email": target.get("email")},
    )
    return {"success": True, "message": "Platform staff user removed", "data": {"id": user_id}}


@router.get("/roles")
async def list_platform_roles(
    sort_by: str = Query("hierarchy_level"),
    sort_dir: Optional[str] = Query(None),
    sort_order: str = Query("ASC"),
    _: dict = Depends(require_platform_permission("platform.roles.read")),
):
    sd = "DESC" if (sort_dir or sort_order or "ASC").upper() == "DESC" else "ASC"
    data = await call_sp("fn_platform_list_roles", "%s, %s", (sort_by or "hierarchy_level", sd))
    return {"success": True, "data": data or {"roles": [], "catalog": []}}


@router.post("/roles")
async def create_platform_role(
    body: PlatformRoleUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.manage")),
):
    res = await call_sp(
        "fn_platform_upsert_role",
        "%s::UUID, %s, %s, %s, %s::INT, %s::BOOLEAN, %s::UUID",
        (None, body.code, body.display_name, body.description, body.hierarchy_level, body.is_active, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Role creation failed"))
    await record_platform_audit(actor, "PLATFORM_ROLE_CREATED", "platform_roles", str(res.get("role_id")), request=request)
    return {"success": True, "data": res}


@router.put("/roles/{role_id}")
async def update_platform_role(
    role_id: str,
    body: PlatformRoleUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.manage")),
):
    res = await call_sp(
        "fn_platform_upsert_role",
        "%s::UUID, %s, %s, %s, %s::INT, %s::BOOLEAN, %s::UUID",
        (role_id, body.code, body.display_name, body.description, body.hierarchy_level, body.is_active, actor["id"]),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error", "Role update failed"))
    await record_platform_audit(actor, "PLATFORM_ROLE_UPDATED", "platform_roles", role_id, request=request)
    return {"success": True, "data": res}


@router.delete("/roles/{role_id}")
async def delete_platform_role(
    role_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.manage")),
):
    role = await exec_one(
        "SELECT id::text, code, display_name, is_system_owner, is_system_role FROM public.platform_roles WHERE id = %s::UUID LIMIT 1;",
        (role_id,),
    )
    if not role:
        raise HTTPException(status_code=404, detail="Platform role not found")
    if role.get("is_system_owner") or role.get("is_system_role"):
        raise HTTPException(status_code=403, detail="Cannot delete a protected system role")

    assigned = await exec_one(
        "SELECT COUNT(*) AS cnt FROM public.platform_user_roles WHERE role_id = %s::UUID AND is_active = TRUE;",
        (role_id,),
    )
    if int((assigned or {}).get("cnt") or 0) > 0:
        raise HTTPException(status_code=409, detail="Reassign active staff members before deleting this role")

    await record_platform_audit(
        actor,
        "PLATFORM_ROLE_DELETED",
        "platform_roles",
        role_id,
        request=request,
        metadata={"code": role.get("code"), "display_name": role.get("display_name")},
    )
    await exec_sql("DELETE FROM public.platform_user_roles WHERE role_id = %s::UUID;", (role_id,), fetch=False)
    await exec_sql("DELETE FROM public.platform_roles WHERE id = %s::UUID;", (role_id,), fetch=False)
    return {"success": True, "message": "Platform role deleted", "data": {"id": role_id}}


@router.put("/roles/{role_id}/matrix")
async def save_platform_role_matrix(
    role_id: str,
    body: PlatformRoleMatrixSaveRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("platform.roles.manage")),
):
    res = await call_sp(
        "fn_platform_save_role_matrix",
        "%s::UUID, %s::TEXT[], %s::UUID, %s",
        (role_id, body.permission_keys, actor["id"], body.reason),
    )
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=403, detail=(res or {}).get("error", "Failed to save role permissions"))

    await record_platform_audit(
        actor,
        "PLATFORM_ROLE_MATRIX_SAVED",
        "platform_role_permissions",
        role_id,
        reason=body.reason,
        request=request,
        metadata={"permissions_count": len(body.permission_keys)},
    )
    return {"success": True, "data": res}


@router.get("/roles/history")
async def get_platform_role_history(
    role_id: Optional[str] = Query(None),
    _: dict = Depends(require_platform_permission("platform.roles.read")),
):
    items = await call_sp("fn_platform_get_role_history", "%s::UUID", (role_id,))
    return {"success": True, "data": items if isinstance(items, list) else []}
