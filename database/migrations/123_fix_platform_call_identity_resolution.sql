-- ============================================================================
-- Migration 123: Unified Master HQ Staff & Platform Call Identity Resolution
-- Fixes 1-to-1 and group calling across Master HQ Owners, Master Staff
-- (master_users), and Platform Users (platform_users) regardless of which
-- UUID (master_users.id, auth_user_id, or platform_users.id) is active.
-- ============================================================================

-- 1. Ensure active HQ company staff synced into platform_users retain HQ scope
CREATE OR REPLACE FUNCTION public.fn_platform_msg_ensure_user(p_user_id UUID)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_uid UUID;
    v_mu RECORD;
BEGIN
    IF p_user_id IS NULL THEN
        RETURN NULL;
    END IF;

    v_uid := public.fn_resolve_platform_user_id(p_user_id);
    IF v_uid IS NOT NULL THEN
        -- If this platform_users row corresponds to an active master_users HQ member,
        -- ensure it is never blocked by assert_master_hq_portal_access (all_institutes_scope = TRUE).
        UPDATE public.platform_users pu
        SET all_institutes_scope = TRUE,
            updated_at = NOW()
        FROM public.master_users mu
        WHERE pu.id = v_uid
          AND pu.deleted_at IS NULL
          AND mu.deleted_at IS NULL
          AND LOWER(COALESCE(mu.status, 'active')) NOT IN ('disabled', 'suspended', 'inactive', 'deleted')
          AND (
              LOWER(BTRIM(mu.email)) = LOWER(BTRIM(pu.email))
              OR mu.auth_user_id = pu.id
              OR mu.id = pu.id
          )
          AND COALESCE(pu.all_institutes_scope, FALSE) = FALSE;
        RETURN v_uid;
    END IF;

    SELECT * INTO v_mu
    FROM public.master_users
    WHERE deleted_at IS NULL
      AND LOWER(COALESCE(status, 'active')) NOT IN ('disabled', 'suspended', 'inactive', 'deleted')
      AND (id = p_user_id OR auth_user_id = p_user_id)
    LIMIT 1;

    IF FOUND THEN
        v_uid := COALESCE(v_mu.auth_user_id, v_mu.id);
        INSERT INTO public.platform_users (
            id, email, full_name, phone, avatar_url, department, designation,
            is_platform_owner, all_institutes_scope, status
        ) VALUES (
            v_uid,
            LOWER(BTRIM(v_mu.email)),
            COALESCE(NULLIF(BTRIM(v_mu.full_name), ''), SPLIT_PART(v_mu.email, '@', 1)),
            v_mu.phone,
            v_mu.avatar_url,
            COALESCE(NULLIF(BTRIM(v_mu.department), ''), 'SHAMIIT HQ'),
            COALESCE(NULLIF(BTRIM(v_mu.designation), ''), 'Company Staff'),
            COALESCE(v_mu.is_company_owner, FALSE),
            TRUE,
            'active'
        )
        ON CONFLICT (id) DO UPDATE SET
            all_institutes_scope = TRUE,
            status = 'active',
            updated_at = NOW();

        SELECT id INTO v_uid
        FROM public.platform_users
        WHERE LOWER(BTRIM(email)) = LOWER(BTRIM(v_mu.email)) AND deleted_at IS NULL
        LIMIT 1;
        RETURN v_uid;
    END IF;

    RETURN NULL;
END;
$$;

-- Also heal any existing HQ master_users rows already synced into platform_users with all_institutes_scope = FALSE
UPDATE public.platform_users pu
SET all_institutes_scope = TRUE,
    updated_at = NOW()
FROM public.master_users mu
WHERE pu.deleted_at IS NULL
  AND mu.deleted_at IS NULL
  AND LOWER(COALESCE(mu.status, 'active')) NOT IN ('disabled', 'suspended', 'inactive', 'deleted')
  AND (
      LOWER(BTRIM(mu.email)) = LOWER(BTRIM(pu.email))
      OR mu.auth_user_id = pu.id
      OR mu.id = pu.id
  )
  AND COALESCE(pu.all_institutes_scope, FALSE) = FALSE;

-- 2. Return ALL known UUID aliases (platform_users.id, master_users.id, master_users.auth_user_id, central_identities.id)
CREATE OR REPLACE FUNCTION public.fn_resolve_call_user_aliases(p_user_id UUID)
RETURNS UUID[]
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $$
DECLARE
    v_email TEXT;
    v_aliases UUID[];
BEGIN
    IF p_user_id IS NULL THEN
        RETURN ARRAY[]::UUID[];
    END IF;

    SELECT COALESCE(
        (SELECT LOWER(BTRIM(email)) FROM public.platform_users WHERE id = p_user_id AND deleted_at IS NULL LIMIT 1),
        (SELECT LOWER(BTRIM(email)) FROM public.master_users WHERE (id = p_user_id OR auth_user_id = p_user_id) AND deleted_at IS NULL LIMIT 1),
        (SELECT LOWER(BTRIM(email)) FROM public.central_identities WHERE (id = p_user_id OR auth_user_id = p_user_id) AND deleted_at IS NULL LIMIT 1)
    ) INTO v_email;

    SELECT ARRAY(
        SELECT DISTINCT u FROM (
            SELECT p_user_id AS u
            UNION ALL
            SELECT pu.id FROM public.platform_users pu
            WHERE pu.deleted_at IS NULL
              AND (pu.id = p_user_id OR (v_email IS NOT NULL AND LOWER(BTRIM(pu.email)) = v_email))
            UNION ALL
            SELECT mu.id FROM public.master_users mu
            WHERE mu.deleted_at IS NULL
              AND (mu.id = p_user_id OR mu.auth_user_id = p_user_id OR (v_email IS NOT NULL AND LOWER(BTRIM(mu.email)) = v_email))
            UNION ALL
            SELECT mu.auth_user_id FROM public.master_users mu
            WHERE mu.deleted_at IS NULL AND mu.auth_user_id IS NOT NULL
              AND (mu.id = p_user_id OR mu.auth_user_id = p_user_id OR (v_email IS NOT NULL AND LOWER(BTRIM(mu.email)) = v_email))
            UNION ALL
            SELECT ci.id FROM public.central_identities ci
            WHERE ci.deleted_at IS NULL
              AND (ci.id = p_user_id OR ci.auth_user_id = p_user_id OR (v_email IS NOT NULL AND LOWER(BTRIM(ci.email)) = v_email))
        ) s WHERE u IS NOT NULL
    ) INTO v_aliases;

    RETURN COALESCE(v_aliases, ARRAY[p_user_id]);
END;
$$;
