-- Migration 051: Backfill active HQ platform_users (e.g. users created via /platform/users)
-- into public.master_users, public.central_identities, and public.central_identity_memberships
-- so Login, Forgot Password OTP, Google OAuth, and Central Identity all recognize them immediately.

DO $$
DECLARE
    r RECORD;
    v_role_id UUID;
    v_role_code TEXT;
    v_pw_hash TEXT;
    v_emp_code TEXT;
    v_ident_id UUID;
    v_mu_id UUID;
    v_hq_id CONSTANT UUID := '00000000-0000-0000-0000-000000000001'::uuid;
BEGIN
    FOR r IN
        SELECT pu.id,
               LOWER(TRIM(pu.email)) AS email,
               COALESCE(NULLIF(TRIM(pu.full_name), ''), split_part(pu.email, '@', 1)) AS full_name,
               COALESCE(pu.phone, '') AS phone,
               COALESCE(pu.avatar_url, '') AS avatar_url,
               COALESCE(NULLIF(TRIM(pu.department), ''), 'Platform Operations') AS department,
               COALESCE(NULLIF(TRIM(pu.designation), ''), 'Platform Staff') AS designation,
               CASE WHEN LOWER(COALESCE(pu.status, 'active')) IN ('active', 'inactive', 'suspended')
                    THEN LOWER(pu.status) ELSE 'active' END AS status,
               COALESCE(pu.is_platform_owner, FALSE) AS is_owner,
               COALESCE(pu.all_institutes_scope, FALSE) AS all_scope,
               COALESCE(pu.mfa_enabled, FALSE) AS mfa_enabled,
               pu.mfa_secret_enc,
               COALESCE(pu.mfa_backup_codes, '[]'::jsonb) AS mfa_backup_codes
        FROM public.platform_users pu
        WHERE pu.deleted_at IS NULL
          AND NULLIF(TRIM(COALESCE(pu.email, '')), '') IS NOT NULL
    LOOP
        -- Look up existing GoTrue password hash if present (so existing passwords keep working!)
        SELECT encrypted_password INTO v_pw_hash
        FROM auth.users
        WHERE LOWER(email) = r.email AND deleted_at IS NULL
        LIMIT 1;
        IF v_pw_hash IS NULL OR v_pw_hash = '' THEN
            v_pw_hash := crypt(encode(gen_random_bytes(24), 'hex'), gen_salt('bf'));
        END IF;

        -- Only grant master_users / HQ central membership to HQ-scoped staff (never partner-scoped users!)
        IF r.all_scope OR r.is_owner THEN
            SELECT UPPER(pr.code) INTO v_role_code
            FROM public.platform_user_roles pur
            JOIN public.platform_roles pr ON pr.id = pur.role_id
            WHERE pur.platform_user_id = r.id
              AND COALESCE(pur.is_active, TRUE) = TRUE
            ORDER BY pr.hierarchy_level ASC NULLS LAST
            LIMIT 1;

            IF r.is_owner OR COALESCE(v_role_code, '') = 'PLATFORM_OWNER' THEN
                SELECT id INTO v_role_id FROM public.master_roles WHERE code = 'company_owner' LIMIT 1;
            ELSIF COALESCE(v_role_code, '') LIKE '%TECH%' OR COALESCE(v_role_code, '') LIKE '%SRE%' OR COALESCE(v_role_code, '') LIKE '%ADMIN%' THEN
                SELECT id INTO v_role_id FROM public.master_roles WHERE code = 'platform_sre' LIMIT 1;
            ELSIF COALESCE(v_role_code, '') LIKE '%FIN%' OR COALESCE(v_role_code, '') LIKE '%BILL%' THEN
                SELECT id INTO v_role_id FROM public.master_roles WHERE code = 'finance_ops' LIMIT 1;
            ELSIF COALESCE(v_role_code, '') LIKE '%HR%' THEN
                SELECT id INTO v_role_id FROM public.master_roles WHERE code = 'hr_ops' LIMIT 1;
            ELSE
                SELECT id INTO v_role_id FROM public.master_roles WHERE code = 'partner_success' LIMIT 1;
            END IF;

            SELECT id INTO v_mu_id FROM public.master_users WHERE LOWER(email) = r.email LIMIT 1;
            IF v_mu_id IS NULL THEN
                v_emp_code := 'EMP-' || UPPER(SUBSTRING(REPLACE(r.id::text, '-', '') FROM 1 FOR 8));
                INSERT INTO public.master_users (
                    employee_code, email, password_hash, full_name, phone, avatar_url,
                    department, designation, role_id, is_company_owner, status,
                    mfa_enabled, mfa_secret, mfa_backup_codes, auth_user_id
                ) VALUES (
                    v_emp_code, r.email, v_pw_hash, r.full_name, r.phone, NULLIF(r.avatar_url, ''),
                    r.department, r.designation, v_role_id, r.is_owner, r.status,
                    r.mfa_enabled, r.mfa_secret_enc, r.mfa_backup_codes, r.id
                )
                ON CONFLICT (email) DO UPDATE SET
                    auth_user_id = COALESCE(public.master_users.auth_user_id, EXCLUDED.auth_user_id),
                    full_name = COALESCE(NULLIF(public.master_users.full_name, ''), EXCLUDED.full_name),
                    status = EXCLUDED.status,
                    deleted_at = NULL,
                    updated_at = NOW()
                RETURNING id INTO v_mu_id;
            ELSE
                UPDATE public.master_users
                SET auth_user_id = COALESCE(auth_user_id, r.id),
                    deleted_at = NULL,
                    updated_at = NOW()
                WHERE id = v_mu_id;
            END IF;

            -- Ensure central_identities row exists
            INSERT INTO public.central_identities (
                auth_user_id, email, phone, full_name, avatar_url, password_hash,
                mfa_enabled, mfa_secret, mfa_backup_codes, source_stack, status
            ) VALUES (
                r.id, r.email, r.phone, r.full_name, NULLIF(r.avatar_url, ''), v_pw_hash,
                r.mfa_enabled, r.mfa_secret_enc, r.mfa_backup_codes, 'master', r.status
            )
            ON CONFLICT ((LOWER(email))) WHERE deleted_at IS NULL DO UPDATE SET
                auth_user_id = COALESCE(public.central_identities.auth_user_id, EXCLUDED.auth_user_id),
                full_name = COALESCE(NULLIF(public.central_identities.full_name, ''), EXCLUDED.full_name),
                password_hash = COALESCE(NULLIF(public.central_identities.password_hash, ''), EXCLUDED.password_hash),
                status = EXCLUDED.status,
                updated_at = NOW()
            RETURNING id INTO v_ident_id;

            -- Link to SHAMIIT HQ organization if present
            IF EXISTS (SELECT 1 FROM public.central_organizations WHERE id = v_hq_id AND deleted_at IS NULL) THEN
                INSERT INTO public.central_identity_memberships (
                    identity_id, org_id, external_user_id, role_code, portal_scope,
                    app_code, department, designation, is_primary, status
                ) VALUES (
                    v_ident_id, v_hq_id, v_mu_id,
                    CASE WHEN r.is_owner THEN 'company_owner' ELSE LOWER(COALESCE(v_role_code, 'platform_staff')) END,
                    'master', 'master', r.department, r.designation, TRUE, r.status
                )
                ON CONFLICT (identity_id, org_id, portal_scope) DO UPDATE SET
                    external_user_id = COALESCE(EXCLUDED.external_user_id, public.central_identity_memberships.external_user_id),
                    status = EXCLUDED.status,
                    updated_at = NOW();
            END IF;
        END IF;
    END LOOP;
END $$;
