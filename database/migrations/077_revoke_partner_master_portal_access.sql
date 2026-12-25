-- 077_revoke_partner_master_portal_access.sql
-- Idempotently revoke Master Company Portal (`master_users` / `platform_users` / `PLATFORM_SUPPORT`)
-- access from partner-scoped accounts previously provisioned by `/api/auth/activate-partner`.
-- Preserves `auth.users`, `public.profiles`, `public.central_identities`,
-- `public.central_identity_memberships`, and `public.master_partners` so partners keep
-- signing in exclusively on their own dedicated custom domains.

DO $$
BEGIN
    -- 1. Revoke all active Master sessions for non-owner Partner-tagged accounts
    IF to_regclass('public.master_sessions') IS NOT NULL AND to_regclass('public.master_users') IS NOT NULL THEN
        UPDATE public.master_sessions
        SET is_revoked = TRUE
        WHERE user_id IN (
            SELECT id
            FROM public.master_users
            WHERE COALESCE(is_company_owner, FALSE) = FALSE
              AND (
                  LOWER(COALESCE(department, '')) = 'b2b partner'
                  OR LOWER(COALESCE(designation, '')) IN ('partner owner', 'partner admin', 'partner staff')
              )
        )
        AND COALESCE(is_revoked, FALSE) = FALSE;

        UPDATE public.master_users
        SET status = 'inactive',
            deleted_at = COALESCE(deleted_at, NOW()),
            updated_at = NOW()
        WHERE COALESCE(is_company_owner, FALSE) = FALSE
          AND (
              LOWER(COALESCE(department, '')) = 'b2b partner'
              OR LOWER(COALESCE(designation, '')) IN ('partner owner', 'partner admin', 'partner staff')
          )
          AND (deleted_at IS NULL OR status <> 'inactive');
    END IF;

    -- 2. Revoke all active Platform Admin sessions, strip PLATFORM_SUPPORT/platform roles,
    --    and soft-delete non-owner, non-all-institutes Partner-tagged platform_users records.
    IF to_regclass('public.platform_users') IS NOT NULL THEN
        IF to_regclass('public.platform_admin_sessions') IS NOT NULL THEN
            UPDATE public.platform_admin_sessions
            SET is_active = FALSE,
                revoked_at = COALESCE(revoked_at, NOW())
            WHERE platform_user_id IN (
                SELECT id
                FROM public.platform_users
                WHERE COALESCE(is_platform_owner, FALSE) = FALSE
                  AND COALESCE(all_institutes_scope, FALSE) = FALSE
                  AND (
                      LOWER(COALESCE(department, '')) = 'b2b partner'
                      OR LOWER(COALESCE(designation, '')) IN ('partner owner', 'partner admin', 'partner staff')
                  )
            )
            AND COALESCE(is_active, TRUE) = TRUE;
        END IF;

        IF to_regclass('public.platform_user_roles') IS NOT NULL THEN
            DELETE FROM public.platform_user_roles
            WHERE platform_user_id IN (
                SELECT id
                FROM public.platform_users
                WHERE COALESCE(is_platform_owner, FALSE) = FALSE
                  AND COALESCE(all_institutes_scope, FALSE) = FALSE
                  AND (
                      LOWER(COALESCE(department, '')) = 'b2b partner'
                      OR LOWER(COALESCE(designation, '')) IN ('partner owner', 'partner admin', 'partner staff')
                  )
            );
        END IF;

        UPDATE public.platform_users
        SET status = 'inactive',
            deleted_at = COALESCE(deleted_at, NOW()),
            updated_at = NOW()
        WHERE COALESCE(is_platform_owner, FALSE) = FALSE
          AND COALESCE(all_institutes_scope, FALSE) = FALSE
          AND (
              LOWER(COALESCE(department, '')) = 'b2b partner'
              OR LOWER(COALESCE(designation, '')) IN ('partner owner', 'partner admin', 'partner staff')
          )
          AND (deleted_at IS NULL OR status <> 'inactive');
    END IF;
END $$;
