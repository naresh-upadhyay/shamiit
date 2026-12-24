-- 055_partner_full_status_transitions.sql
-- Purpose:
--   1. Expand status check constraints to allow 'grace_period', 'inactive', 'expired', and 'archived'.
--   2. Upgrade fn_platform_update_institute_status so admins/owners can transition Partners
--      between all lifecycle states ('active', 'trial', 'grace_period', 'suspended', 'inactive',
--      'expired', 'archived'/'archive', 'restore') safely via UI, bulk actions, and Partner 360.

BEGIN;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'master_partners_status_check') THEN
        ALTER TABLE public.master_partners DROP CONSTRAINT master_partners_status_check;
    END IF;
    ALTER TABLE public.master_partners
        ADD CONSTRAINT master_partners_status_check
        CHECK (status = ANY (ARRAY[
            'pending_activation'::text,
            'trial'::text,
            'active'::text,
            'grace_period'::text,
            'suspended'::text,
            'inactive'::text,
            'expired'::text,
            'terminated'::text,
            'archived'::text
        ]));

    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'partner_subscriptions_status_check') THEN
        ALTER TABLE public.partner_subscriptions DROP CONSTRAINT partner_subscriptions_status_check;
    END IF;
    ALTER TABLE public.partner_subscriptions
        ADD CONSTRAINT partner_subscriptions_status_check
        CHECK (status = ANY (ARRAY[
            'trial'::text,
            'active'::text,
            'grace_period'::text,
            'past_due'::text,
            'expired'::text,
            'suspended'::text,
            'inactive'::text,
            'cancelled'::text,
            'archived'::text
        ]));

    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'institute_subscriptions_status_check') THEN
        ALTER TABLE public.institute_subscriptions DROP CONSTRAINT institute_subscriptions_status_check;
    END IF;
    ALTER TABLE public.institute_subscriptions
        ADD CONSTRAINT institute_subscriptions_status_check
        CHECK (status = ANY (ARRAY[
            'trial'::text,
            'active'::text,
            'grace_period'::text,
            'expired'::text,
            'suspended'::text,
            'inactive'::text,
            'cancelled'::text,
            'archived'::text
        ]));
END $$;

CREATE OR REPLACE FUNCTION public.fn_platform_update_institute_status(
    p_institute_id uuid,
    p_action text,
    p_reason text,
    p_actor_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_action TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
    v_prev_status TEXT;
    v_new_status TEXT;
    v_deleted_at TIMESTAMPTZ;
    v_has_inst BOOLEAN := FALSE;
    v_profile_id UUID;
    v_platform_actor_id UUID;
    v_sub_res JSONB;
BEGIN
    SELECT id INTO v_profile_id
    FROM public.profiles
    WHERE id = p_actor_id OR user_id = p_actor_id::text
    LIMIT 1;

    SELECT id INTO v_platform_actor_id
    FROM public.platform_users
    WHERE id = p_actor_id
       OR (to_regclass('public.master_users') IS NOT NULL
           AND LOWER(email) = (SELECT LOWER(email) FROM public.master_users WHERE id = p_actor_id LIMIT 1))
    LIMIT 1;

    -- Handle archive / soft-delete actions uniformly via fn_platform_soft_delete_institute
    IF v_action IN ('archive', 'archived', 'terminate', 'soft_delete') THEN
        v_sub_res := public.fn_platform_soft_delete_institute(p_institute_id, v_platform_actor_id);
        IF COALESCE((v_sub_res->>'success')::boolean, FALSE) IS FALSE THEN
            RETURN v_sub_res;
        END IF;
        IF v_reason IS NOT NULL THEN
            UPDATE public.master_partners
            SET suspension_reason = v_reason,
                updated_at = NOW()
            WHERE id = p_institute_id;
        END IF;
        RETURN jsonb_build_object(
            'success', TRUE,
            'id', p_institute_id,
            'new_status', 'archived',
            'archived', TRUE,
            'archived_domain', v_sub_res->>'archived_domain',
            'released_domains', COALESCE(v_sub_res->'released_domains', '[]'::jsonb)
        );
    END IF;

    -- Handle explicit restore action via fn_platform_restore_institute
    IF v_action = 'restore' THEN
        v_sub_res := public.fn_platform_restore_institute(p_institute_id, v_platform_actor_id);
        IF COALESCE((v_sub_res->>'success')::boolean, FALSE) IS FALSE THEN
            RETURN v_sub_res;
        END IF;
        RETURN jsonb_build_object(
            'success', TRUE,
            'id', p_institute_id,
            'new_status', COALESCE(v_sub_res->>'status', 'active'),
            'restored_domain', v_sub_res->>'restored_domain',
            'domain_conflict_skipped', COALESCE((v_sub_res->>'domain_conflict_skipped')::boolean, FALSE)
        );
    END IF;

    SELECT
        COALESCE(mp.status, s.subscription_status, 'active'),
        COALESCE(s.deleted_at, mp.deleted_at),
        (s.id IS NOT NULL)
    INTO v_prev_status, v_deleted_at, v_has_inst
    FROM public.institutes s
    FULL OUTER JOIN public.master_partners mp ON mp.id = s.id
    WHERE COALESCE(s.id, mp.id) = p_institute_id;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found');
    END IF;

    -- Map normalized action/status values
    IF v_action IN ('activate', 'reactivate', 'active') THEN
        v_new_status := 'active';
    ELSIF v_action = 'trial' THEN
        v_new_status := 'trial';
    ELSIF v_action IN ('grace_period', 'grace') THEN
        v_new_status := 'grace_period';
    ELSIF v_action IN ('suspend', 'suspended') THEN
        IF v_reason IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Suspension reason is mandatory');
        END IF;
        v_new_status := 'suspended';
    ELSIF v_action IN ('inactive', 'deactivate') THEN
        v_new_status := 'inactive';
    ELSIF v_action = 'expired' THEN
        v_new_status := 'expired';
    ELSE
        RETURN jsonb_build_object(
            'success', FALSE,
            'error', 'Invalid status/action. Allowed: active, trial, grace_period, suspended, inactive, expired, archived, restore.'
        );
    END IF;

    -- If currently archived, recover from archive before transitioning into live status
    IF v_deleted_at IS NOT NULL OR LOWER(COALESCE(v_prev_status, '')) = 'archived' THEN
        v_sub_res := public.fn_platform_restore_institute(p_institute_id, v_platform_actor_id);
        IF COALESCE((v_sub_res->>'success')::boolean, FALSE) IS FALSE THEN
            RETURN v_sub_res;
        END IF;
    END IF;

    IF v_new_status IN ('suspended', 'inactive', 'expired') THEN
        IF v_has_inst THEN
            UPDATE public.institutes
            SET subscription_status = v_new_status,
                suspended_at = CASE WHEN v_new_status = 'suspended' THEN NOW() ELSE suspended_at END,
                suspended_reason = COALESCE(v_reason, CASE WHEN v_new_status = 'inactive' THEN 'Marked inactive by platform admin' WHEN v_new_status = 'expired' THEN 'Subscription expired' ELSE suspended_reason END),
                suspended_by = CASE WHEN v_new_status = 'suspended' THEN v_platform_actor_id ELSE suspended_by END,
                updated_at = NOW(),
                updated_by = v_profile_id
            WHERE id = p_institute_id;
        END IF;

        UPDATE public.master_partners
        SET status = v_new_status,
            suspension_reason = COALESCE(v_reason, suspension_reason),
            updated_at = NOW()
        WHERE id = p_institute_id;

        UPDATE public.central_organizations
        SET status = v_new_status,
            updated_at = NOW()
        WHERE id = p_institute_id OR external_org_id = p_institute_id;
    ELSE
        IF v_has_inst THEN
            UPDATE public.institutes
            SET subscription_status = v_new_status,
                suspended_at = NULL,
                suspended_reason = NULL,
                suspended_by = NULL,
                activated_at = COALESCE(activated_at, NOW()),
                updated_at = NOW(),
                updated_by = v_profile_id
            WHERE id = p_institute_id;
        END IF;

        UPDATE public.master_partners
        SET status = v_new_status,
            suspension_reason = NULL,
            updated_at = NOW()
        WHERE id = p_institute_id;

        UPDATE public.central_organizations
        SET status = v_new_status,
            updated_at = NOW()
        WHERE id = p_institute_id OR external_org_id = p_institute_id;

        UPDATE public.central_identity_memberships
        SET status = 'active',
            updated_at = NOW()
        WHERE org_id IN (
            SELECT id FROM public.central_organizations
            WHERE id = p_institute_id OR external_org_id = p_institute_id
        )
          AND status = 'suspended';
    END IF;

    UPDATE public.institute_subscriptions
    SET status = v_new_status,
        updated_at = NOW(),
        updated_by = COALESCE(v_platform_actor_id, updated_by)
    WHERE institute_id = p_institute_id;

    UPDATE public.partner_subscriptions
    SET status = v_new_status,
        updated_at = NOW()
    WHERE partner_id = p_institute_id;

    IF v_has_inst THEN
        INSERT INTO public.subscription_events (institute_id, event_type, previous_status, new_status, actor_id, reason)
        VALUES (p_institute_id, v_new_status, v_prev_status, v_new_status, v_platform_actor_id, COALESCE(v_reason, 'Status updated via platform control panel'));
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', p_institute_id,
        'previous_status', v_prev_status,
        'new_status', v_new_status,
        'restored_domain', COALESCE(v_sub_res->>'restored_domain', NULL)
    );
END;
$$;

COMMIT;
