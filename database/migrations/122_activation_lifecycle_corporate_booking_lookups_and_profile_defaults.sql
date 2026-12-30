-- ============================================================================
-- Migration 122:
--   1. Remove synthetic placeholder profile defaults ('01/01/1990',
--      'Prefer not to say', 'O+', 'Indian', 'General') and update
--      fn_platform_compat_my_profile so blank optional fields stay blank.
--   2. Seed CORPORATE_BOOKING_PURPOSE & CORPORATE_ORGANIZER_ROLE lookups and
--      make Master HQ BOOKING_PURPOSE & ORGANIZER_ROLE corporate-centric.
--   3. Partner Pending-Activation Lifecycle:
--      fn_platform_register_institute_and_invite starts partners as
--      'pending_activation' when p_require_activation = TRUE.
-- ============================================================================

BEGIN;

-- 1. Drop synthetic optional profile column defaults (best-effort if owned by supabase_admin)
DO $$
BEGIN
    ALTER TABLE public.platform_users ALTER COLUMN date_of_birth DROP DEFAULT;
    ALTER TABLE public.platform_users ALTER COLUMN gender DROP DEFAULT;
    ALTER TABLE public.platform_users ALTER COLUMN blood_group DROP DEFAULT;
    ALTER TABLE public.platform_users ALTER COLUMN nationality DROP DEFAULT;
    ALTER TABLE public.platform_users ALTER COLUMN category DROP DEFAULT;
    ALTER TABLE public.master_users ALTER COLUMN date_of_birth DROP NOT NULL;
    ALTER TABLE public.master_users ALTER COLUMN date_of_birth SET DEFAULT ''::text;
    ALTER TABLE public.master_users ALTER COLUMN gender DROP NOT NULL;
    ALTER TABLE public.master_users ALTER COLUMN gender SET DEFAULT ''::text;
    ALTER TABLE public.profiles ALTER COLUMN nationality DROP DEFAULT;
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE '[122] Skipping ALTER TABLE DROP DEFAULT due to table ownership: %', SQLERRM;
END $$;

UPDATE public.platform_users
SET date_of_birth = CASE WHEN date_of_birth = '01/01/1990' THEN NULL ELSE date_of_birth END,
    gender = CASE WHEN gender = 'Prefer not to say' AND blood_group IS NULL AND category IS NULL THEN NULL ELSE gender END
WHERE date_of_birth = '01/01/1990'
   OR (gender = 'Prefer not to say' AND blood_group IS NULL AND category IS NULL);

DO $$
DECLARE
    v_fn_def TEXT;
    v_patched TEXT;
BEGIN
    SELECT pg_get_functiondef(p.oid)
    INTO v_fn_def
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'fn_platform_compat_my_profile'
    LIMIT 1;

    IF v_fn_def IS NOT NULL THEN
        v_patched := REPLACE(v_fn_def, $q$COALESCE(v_user.date_of_birth, '01/01/1990')$q$, $q$COALESCE(NULLIF(v_user.date_of_birth, '01/01/1990'), '')$q$);
        v_patched := REPLACE(v_patched, $q$COALESCE(v_user.gender, 'Prefer not to say')$q$, $q$COALESCE(NULLIF(v_user.gender, 'Prefer not to say'), '')$q$);
        v_patched := REPLACE(v_patched, $q$COALESCE(v_user.blood_group, 'O+')$q$, $q$COALESCE(v_user.blood_group, '')$q$);
        v_patched := REPLACE(v_patched, $q$COALESCE(v_user.nationality, 'Indian')$q$, $q$COALESCE(v_user.nationality, '')$q$);
        v_patched := REPLACE(v_patched, $q$COALESCE(v_user.category, 'General')$q$, $q$COALESCE(v_user.category, '')$q$);
        IF v_patched <> v_fn_def THEN
            EXECUTE v_patched;
        END IF;
    END IF;
END $$;


-- 2. Corporate Booking Purposes & Organizer Roles (Master Control Plane + HQ)
SELECT public._upsert_unified_lookup(
    'CORPORATE_BOOKING_PURPOSE',
    'Corporate Booking Purpose',
    'Workspace, conference room & office desk booking purposes for corporate teams.',
    '[
      {"code": "CONFERENCE", "label": "Conference", "description": "All-hands, conference, or stakeholder briefing", "sort_order": 10},
      {"code": "GROUP_MEETING", "label": "Group Meeting", "description": "Department sync or multi-team working session", "sort_order": 20},
      {"code": "CLIENT_MEETING", "label": "Client Meeting", "description": "External partner, client, or vendor presentation", "sort_order": 30},
      {"code": "TEAM_SYNC", "label": "Team Standup / Sync", "description": "Sprint standup, review, or recurring project sync", "sort_order": 40},
      {"code": "BOARD_REVIEW", "label": "Board / Leadership Review", "description": "Executive leadership or quarterly business review", "sort_order": 50},
      {"code": "INTERVIEW_HR", "label": "Interview / HR Session", "description": "Candidate interview, onboarding, or HR review", "sort_order": 60},
      {"code": "TRAINING_WORKSHOP", "label": "Training & Enablement Workshop", "description": "Product enablement, engineering workshop, or onboarding", "sort_order": 70},
      {"code": "WORKSTATION_FOCUS", "label": "Desk / Workstation Focus", "description": "Quiet hot-desk or private pod reservation", "sort_order": 80},
      {"code": "MAINTENANCE_OPS", "label": "Maintenance & Facility Ops", "description": "Scheduled IT, AV, or workplace maintenance window", "sort_order": 90}
    ]'::jsonb
);

SELECT public._upsert_unified_lookup(
    'CORPORATE_ORGANIZER_ROLE',
    'Corporate Organizer Role',
    'Organizer roles for corporate workspace and meeting room bookings.',
    '[
      {"code": "DEPT_HEAD", "label": "Department Head", "description": "Department head or director", "sort_order": 10},
      {"code": "TEAM_LEAD", "label": "Team Lead / Manager", "description": "Project or engineering manager", "sort_order": 20},
      {"code": "OPERATIONS", "label": "Operations & Facilities", "description": "Workplace and facilities operations", "sort_order": 30},
      {"code": "HR_PEOPLE", "label": "HR & People Ops", "description": "Human resources and talent acquisition", "sort_order": 40},
      {"code": "IT_INFRA", "label": "IT & Network Team", "description": "IT infrastructure & AV support", "sort_order": 50},
      {"code": "EXECUTIVE", "label": "Executive / Leadership", "description": "Executive leadership office", "sort_order": 60},
      {"code": "EXTERNAL_CLIENT", "label": "Partner / Client Host", "description": "Partner or external client host", "sort_order": 70}
    ]'::jsonb
);

-- Replace school-specific defaults in Master HQ BOOKING_PURPOSE so SHAMIIT HQ uses corporate purposes
DELETE FROM public.platform_lookup_values
WHERE lookup_key_id IN (SELECT id FROM public.platform_lookup_keys WHERE UPPER(key_code) = 'BOOKING_PURPOSE')
  AND UPPER(value_code) NOT IN (
      'CONFERENCE', 'GROUP_MEETING', 'CLIENT_MEETING', 'TEAM_SYNC',
      'BOARD_REVIEW', 'INTERVIEW_HR', 'TRAINING_WORKSHOP', 'WORKSTATION_FOCUS', 'MAINTENANCE_OPS'
  );

DELETE FROM public.lookup_values
WHERE institute_id = '00000000-0000-0000-0000-000000000001'::uuid
  AND lookup_key_id IN (SELECT id FROM public.lookup_keys WHERE institute_id = '00000000-0000-0000-0000-000000000001'::uuid AND UPPER(key_code) = 'BOOKING_PURPOSE')
  AND UPPER(value_code) NOT IN (
      'CONFERENCE', 'GROUP_MEETING', 'CLIENT_MEETING', 'TEAM_SYNC',
      'BOARD_REVIEW', 'INTERVIEW_HR', 'TRAINING_WORKSHOP', 'WORKSTATION_FOCUS', 'MAINTENANCE_OPS'
  );

SELECT public._upsert_unified_lookup(
    'BOOKING_PURPOSE',
    'Booking Purpose',
    'Permitted corporate purposes for office space and facility bookings.',
    '[
      {"code": "CONFERENCE", "label": "Conference", "description": "All-hands, conference, or stakeholder briefing", "sort_order": 10},
      {"code": "GROUP_MEETING", "label": "Group Meeting", "description": "Department sync or multi-team working session", "sort_order": 20},
      {"code": "CLIENT_MEETING", "label": "Client Meeting", "description": "External partner, client, or vendor presentation", "sort_order": 30},
      {"code": "TEAM_SYNC", "label": "Team Standup / Sync", "description": "Sprint standup, review, or recurring project sync", "sort_order": 40},
      {"code": "BOARD_REVIEW", "label": "Board / Leadership Review", "description": "Executive leadership or quarterly business review", "sort_order": 50},
      {"code": "INTERVIEW_HR", "label": "Interview / HR Session", "description": "Candidate interview, onboarding, or HR review", "sort_order": 60},
      {"code": "TRAINING_WORKSHOP", "label": "Training & Enablement Workshop", "description": "Product enablement, engineering workshop, or onboarding", "sort_order": 70},
      {"code": "WORKSTATION_FOCUS", "label": "Desk / Workstation Focus", "description": "Quiet hot-desk or private pod reservation", "sort_order": 80},
      {"code": "MAINTENANCE_OPS", "label": "Maintenance & Facility Ops", "description": "Scheduled IT, AV, or workplace maintenance window", "sort_order": 90}
    ]'::jsonb
);


-- 3. Enforce pending_activation when registering partners without an initial password
ALTER TABLE public.institute_subscriptions
    DROP CONSTRAINT IF EXISTS institute_subscriptions_status_check;
ALTER TABLE public.institute_subscriptions
    ADD CONSTRAINT institute_subscriptions_status_check
    CHECK (status = ANY (ARRAY[
        'pending_activation'::text, 'trial'::text, 'active'::text, 'grace_period'::text,
        'expired'::text, 'suspended'::text, 'inactive'::text, 'cancelled'::text, 'archived'::text
    ]));

DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN
        SELECT oid::regprocedure AS sig
        FROM pg_proc
        WHERE pronamespace = 'public'::regnamespace
          AND proname = 'fn_platform_register_institute_and_invite'
    LOOP
        EXECUTE 'DROP FUNCTION IF EXISTS ' || r.sig || ' CASCADE';
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION public.fn_platform_register_institute_and_invite(
    p_name TEXT,
    p_institute_code TEXT,
    p_address TEXT,
    p_phone TEXT,
    p_institute_email TEXT,
    p_board TEXT,
    p_admin_name TEXT,
    p_admin_email TEXT,
    p_admin_phone TEXT,
    p_plan_code TEXT,
    p_billing_cycle TEXT,
    p_custom_domain TEXT,
    p_branding JSONB,
    p_academic_config JSONB,
    p_feature_overrides JSONB,
    p_invitation_token_hash TEXT,
    p_actor_id UUID,
    p_require_activation BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_institute_id UUID := gen_random_uuid();
    v_plan RECORD;
    v_sub_id UUID;
    v_status TEXT;
    v_partner_status TEXT;
    v_target_active_status TEXT;
    v_period_end TIMESTAMPTZ;
    v_trial_end TIMESTAMPTZ := NULL;
    v_trial_starts_at TIMESTAMPTZ := NULL;
    v_activated_at TIMESTAMPTZ := NULL;
    v_inv_id UUID;
    v_clean_code TEXT;
    v_clean_domain TEXT;
    v_clean_owner_email TEXT;
    v_dom_check JSONB;
    v_domain_res JSONB;
    v_ov JSONB;
    v_institutes_quota INT;
    v_students_quota INT;
    v_rev_share NUMERIC(5,2);
    v_yearly_fee NUMERIC(12,2);
    v_region TEXT;
    v_profile_id UUID;
    v_eff_cycle TEXT := CASE WHEN LOWER(COALESCE(p_billing_cycle, 'yearly')) = 'trial' THEN 'trial' ELSE 'yearly' END;
BEGIN
    SELECT id INTO v_profile_id FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;

    IF NULLIF(TRIM(p_name), '') IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Partner company name is required');
    END IF;
    IF EXISTS (SELECT 1 FROM public.master_partners WHERE LOWER(TRIM(company_name)) = LOWER(TRIM(p_name)) AND deleted_at IS NULL) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'A partner with this organization name already exists');
    END IF;

    v_clean_owner_email := LOWER(TRIM(COALESCE(p_admin_email, '')));
    IF v_clean_owner_email = '' OR v_clean_owner_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'A valid Partner Owner email address is required');
    END IF;

    v_clean_code := COALESCE(NULLIF(UPPER(TRIM(p_institute_code)), ''), 'PRT-' || UPPER(SUBSTRING(REPLACE(v_institute_id::text, '-', '') FROM 1 FOR 4)));
    IF EXISTS (SELECT 1 FROM public.master_partners WHERE UPPER(TRIM(partner_code)) = v_clean_code AND deleted_at IS NULL) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', 'Partner code already exists');
    END IF;

    v_clean_domain := NULLIF(TRIM(COALESCE(p_custom_domain, '')), '');
    IF v_clean_domain IS NOT NULL THEN
        v_dom_check := public.fn_assert_master_domain_available(v_clean_domain, NULL);
        IF COALESCE((v_dom_check->>'available')::boolean, FALSE) IS FALSE THEN
            RETURN jsonb_build_object(
                'success', FALSE,
                'status_code', CASE WHEN (v_dom_check->>'conflict_id') IS NOT NULL THEN 409 ELSE 400 END,
                'error', COALESCE(v_dom_check->>'error', 'Domain is unavailable')
            );
        END IF;
        v_clean_domain := v_dom_check->>'domain';
    END IF;

    SELECT * INTO v_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(COALESCE(p_plan_code, 'edushamiit_premium')) LIMIT 1;
    IF NOT FOUND THEN
        SELECT * INTO v_plan FROM public.subscription_plans WHERE COALESCE(plan_type, 'erp') IN ('partner', 'erp') AND is_active = TRUE ORDER BY sort_order LIMIT 1;
    END IF;

    IF v_eff_cycle = 'trial' THEN
        v_target_active_status := 'trial';
        v_trial_end := NOW() + make_interval(days => GREATEST(COALESCE(v_plan.trial_days, 14), 1));
        v_period_end := v_trial_end;
    ELSE
        v_target_active_status := 'active';
        v_period_end := NOW() + INTERVAL '365 days';
    END IF;

    IF COALESCE(p_require_activation, TRUE) THEN
        v_status := 'pending_activation';
        v_partner_status := 'pending_activation';
        v_activated_at := NULL;
        v_trial_starts_at := NULL;
    ELSE
        v_status := v_target_active_status;
        v_partner_status := v_target_active_status;
        v_activated_at := NOW();
        v_trial_starts_at := CASE WHEN v_status = 'trial' THEN NOW() ELSE NULL END;
    END IF;

    v_institutes_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_institutes_quota'), '')::int, v_plan.max_institutes, 25), 1);
    v_students_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_students_quota'), '')::int, v_plan.max_students, 5000), 100);
    v_rev_share := COALESCE(NULLIF((p_academic_config->>'revenue_share_pct'), '')::numeric, v_plan.default_revenue_share_pct, 15.0);
    v_yearly_fee := COALESCE(NULLIF(v_plan.current_price_inr, 0), v_plan.price_per_year, 49990.0);
    v_region := COALESCE(NULLIF(TRIM(p_board), ''), 'IN-NORTH');

    INSERT INTO public.master_partners (
        id, partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
        primary_domain, archived_primary_domain, status, plan_code, billing_cycle,
        max_institutes_quota, max_students_quota, revenue_share_pct, monthly_base_fee,
        region, country, gst_number, branding_json, api_key_prefix
    ) VALUES (
        v_institute_id, v_clean_code, TRIM(p_name),
        COALESCE(NULLIF(TRIM(p_academic_config->>'legal_name'), ''), TRIM(p_name)),
        TRIM(p_admin_name), v_clean_owner_email, COALESCE(p_admin_phone, p_phone, ''),
        COALESCE(v_clean_domain, ''), v_clean_domain, v_partner_status,
        COALESCE(v_plan.code, 'edushamiit_premium'),
        CASE WHEN v_eff_cycle = 'trial' THEN 'trial' ELSE 'annual' END,
        v_institutes_quota, v_students_quota, v_rev_share, v_yearly_fee, v_region,
        COALESCE(NULLIF(TRIM(p_academic_config->>'country'), ''), 'India'),
        COALESCE(TRIM(p_academic_config->>'gst_number'), ''),
        COALESCE(p_branding, '{}'::jsonb),
        'shmp_' || LOWER(SUBSTRING(REPLACE(v_institute_id::text, '-', '') FROM 1 FOR 8))
    )
    ON CONFLICT (id) DO NOTHING;

    UPDATE public.institutes
    SET address = p_address, phone = p_phone, board = v_region,
        institute_email = COALESCE(NULLIF(TRIM(p_institute_email), ''), v_clean_owner_email),
        custom_domain = v_clean_domain, archived_custom_domain = v_clean_domain,
        branding = COALESCE(p_branding, '{}'::jsonb),
        academic_config = COALESCE(p_academic_config, '{}'::jsonb),
        subscription_status = v_status,
        created_by = v_profile_id,
        activated_at = v_activated_at
    WHERE id = v_institute_id;

    INSERT INTO public.institute_subscriptions (
        institute_id, plan_id, plan_code, billing_cycle, status,
        trial_starts_at, trial_ends_at, current_period_start, current_period_end,
        grace_period_days, unit_price, max_students_quota, created_by
    )
    VALUES (
        v_institute_id, v_plan.id, COALESCE(v_plan.code, 'edushamiit_premium'),
        v_eff_cycle, v_status,
        v_trial_starts_at, v_trial_end,
        NOW(), v_period_end, COALESCE(v_plan.grace_period_days, 7),
        v_yearly_fee, v_students_quota, p_actor_id
    )
    ON CONFLICT (institute_id) DO UPDATE SET plan_code = EXCLUDED.plan_code, status = EXCLUDED.status
    RETURNING id INTO v_sub_id;

    IF v_clean_domain IS NOT NULL THEN
        v_domain_res := public.fn_platform_domain_upsert(
            v_institute_id, v_clean_domain, 'partner', TRUE, TRUE, TRUE, COALESCE(v_profile_id, p_actor_id), NULL
        );
        IF COALESCE((v_domain_res->>'success')::BOOLEAN, FALSE) IS FALSE THEN
            RETURN v_domain_res;
        END IF;
    END IF;

    INSERT INTO public.institute_storage_usage (institute_id, quota_mb)
    VALUES (v_institute_id, COALESCE(v_plan.max_storage_mb, 25600))
    ON CONFLICT (institute_id) DO NOTHING;

    IF p_feature_overrides IS NOT NULL AND jsonb_typeof(p_feature_overrides) = 'array' THEN
        FOR v_ov IN SELECT * FROM jsonb_array_elements(p_feature_overrides) LOOP
            INSERT INTO public.institute_feature_overrides (institute_id, feature_key, is_enabled, limit_override, reason, updated_by)
            VALUES (
                v_institute_id, v_ov->>'feature_key', (v_ov->>'is_enabled')::boolean,
                NULLIF(v_ov->>'limit_override', '')::int,
                COALESCE(v_ov->>'reason', 'Initial partner onboarding configuration'), p_actor_id
            )
            ON CONFLICT (institute_id, feature_key) DO UPDATE SET is_enabled = EXCLUDED.is_enabled, limit_override = EXCLUDED.limit_override;
        END LOOP;
    END IF;

    INSERT INTO public.partner_invitations (partner_id, email, full_name, phone, token_hash, expires_at)
    VALUES (v_institute_id, v_clean_owner_email, TRIM(p_admin_name), COALESCE(p_admin_phone, ''), p_invitation_token_hash, NOW() + INTERVAL '72 hours');

    INSERT INTO public.institute_admin_invitations (
        institute_id, email, full_name, phone, role_name, invitation_token_hash, expires_at, invited_by
    )
    VALUES (
        v_institute_id, v_clean_owner_email, TRIM(p_admin_name), p_admin_phone, 'partner_owner',
        p_invitation_token_hash, NOW() + INTERVAL '72 hours', p_actor_id
    )
    RETURNING id INTO v_inv_id;

    INSERT INTO public.subscription_events (institute_id, subscription_id, event_type, new_plan, new_status, actor_id, reason)
    VALUES (v_institute_id, v_sub_id, 'created', COALESCE(v_plan.code, 'edushamiit_premium'), v_status, p_actor_id, 'Partner onboarded via SHAMIIT Master Control Plane');

    RETURN jsonb_build_object(
        'success', TRUE, 'institute_id', v_institute_id, 'partner_id', v_institute_id,
        'institute_code', v_clean_code, 'invitation_id', v_inv_id, 'custom_domain', v_clean_domain,
        'status', v_status
    );
END;
$$;

COMMIT;
