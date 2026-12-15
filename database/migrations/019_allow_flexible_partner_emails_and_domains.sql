-- 019_allow_flexible_partner_emails_and_domains.sql
-- Allow any owner_email / official email across multiple partner organizations,
-- allow reusing names of deleted organizations, and scope profile email uniqueness per institute.

DROP INDEX IF EXISTS public.idx_master_partners_owner_email_unique;
CREATE INDEX IF NOT EXISTS idx_master_partners_owner_email
    ON public.master_partners USING btree (LOWER(owner_email))
    WHERE (deleted_at IS NULL);

DROP INDEX IF EXISTS public.uq_institutes_lower_name;
CREATE UNIQUE INDEX IF NOT EXISTS uq_institutes_lower_name
    ON public.institutes USING btree (LOWER(TRIM(BOTH FROM name)))
    WHERE (deleted_at IS NULL);

DROP INDEX IF EXISTS public.uq_profiles_lower_email;
CREATE UNIQUE INDEX IF NOT EXISTS uq_profiles_institute_lower_email
    ON public.profiles USING btree (institute_id, LOWER(TRIM(BOTH FROM email)));

-- Update fn_platform_register_institute_and_invite so shared owner emails across partners succeed cleanly
CREATE OR REPLACE FUNCTION public.fn_platform_register_institute_and_invite(
    p_name text,
    p_institute_code text,
    p_address text,
    p_phone text,
    p_institute_email text,
    p_board text,
    p_admin_name text,
    p_admin_email text,
    p_admin_phone text,
    p_plan_code text,
    p_billing_cycle text,
    p_custom_domain text,
    p_branding jsonb,
    p_academic_config jsonb,
    p_feature_overrides jsonb,
    p_invitation_token_hash text,
    p_actor_id uuid
) RETURNS jsonb
    LANGUAGE plpgsql
AS $_$
DECLARE
    v_institute_id UUID := gen_random_uuid();
    v_plan RECORD;
    v_sub_id UUID;
    v_status TEXT;
    v_partner_status TEXT;
    v_period_end TIMESTAMPTZ;
    v_trial_end TIMESTAMPTZ := NULL;
    v_inv_id UUID;
    v_clean_code TEXT;
    v_clean_domain TEXT;
    v_clean_owner_email TEXT;
    v_domain_res JSONB;
    v_conflict_id UUID;
    v_conflict_inst UUID;
    v_conflict_active BOOLEAN;
    v_conflict_deleted TIMESTAMPTZ;
    v_conflict_status TEXT;
    v_ov JSONB;
    v_institutes_quota INT;
    v_students_quota INT;
    v_rev_share NUMERIC(5,2);
    v_monthly_fee NUMERIC(12,2);
    v_region TEXT;
    v_profile_id UUID;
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

    v_clean_domain := NULLIF(LOWER(REGEXP_REPLACE(REGEXP_REPLACE(SPLIT_PART(SPLIT_PART(REGEXP_REPLACE(TRIM(COALESCE(p_custom_domain, '')), '^https?://', '', 'i'), '/', 1), '?', 1), ':\d+$', ''), '\.+$', '')), '');
    IF v_clean_domain IS NOT NULL THEN
        IF v_clean_domain !~ '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$' THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Enter a valid custom domain (e.g. partners.acme.com)');
        END IF;
        SELECT d.id, d.institute_id, d.is_active, s.deleted_at, LOWER(COALESCE(s.subscription_status, 'active'))
        INTO v_conflict_id, v_conflict_inst, v_conflict_active, v_conflict_deleted, v_conflict_status
        FROM public.institute_domains d
        LEFT JOIN public.institutes s ON s.id = d.institute_id
        WHERE LOWER(TRIM(d.domain)) = v_clean_domain
        LIMIT 1;
        IF v_conflict_id IS NOT NULL
           AND COALESCE(v_conflict_active, FALSE) IS TRUE
           AND v_conflict_deleted IS NULL
           AND COALESCE(v_conflict_status, 'active') NOT IN ('terminated', 'cancelled', 'archived') THEN
            RETURN jsonb_build_object(
                'success', FALSE,
                'status_code', 409,
                'error', format('Domain "%s" is already bound to another active Partner', v_clean_domain)
            );
        END IF;
    END IF;

    SELECT * INTO v_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(COALESCE(p_plan_code, 'growth_partner')) LIMIT 1;
    IF NOT FOUND THEN
        SELECT * INTO v_plan FROM public.subscription_plans WHERE COALESCE(plan_type, 'erp') = 'erp' AND is_active = TRUE ORDER BY sort_order LIMIT 1;
    END IF;

    IF LOWER(COALESCE(p_billing_cycle, 'trial')) = 'trial' THEN
        v_status := 'trial';
        v_partner_status := 'trial';
        v_trial_end := NOW() + make_interval(days => GREATEST(COALESCE(v_plan.trial_days, 14), 1));
        v_period_end := v_trial_end;
    ELSIF LOWER(p_billing_cycle) = 'monthly' THEN
        v_status := 'active';
        v_partner_status := 'active';
        v_period_end := NOW() + INTERVAL '30 days';
    ELSE
        v_status := 'active';
        v_partner_status := 'active';
        v_period_end := NOW() + INTERVAL '365 days';
    END IF;

    v_institutes_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_institutes_quota'), '')::int, v_plan.max_institutes, 25), 1);
    v_students_quota := GREATEST(COALESCE(NULLIF((p_academic_config->>'max_students_quota'), '')::int, v_plan.max_students, 15000), 100);
    v_rev_share := COALESCE(NULLIF((p_academic_config->>'revenue_share_pct'), '')::numeric, v_plan.default_revenue_share_pct, 15.0);
    v_monthly_fee := COALESCE(v_plan.price_per_month, 14999.0);
    v_region := COALESCE(NULLIF(TRIM(p_board), ''), 'IN-NORTH');

    INSERT INTO public.master_partners (
        id, partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
        primary_domain, status, plan_code, billing_cycle,
        max_institutes_quota, max_students_quota, revenue_share_pct, monthly_base_fee,
        region, country, gst_number, branding_json, api_key_prefix
    ) VALUES (
        v_institute_id,
        v_clean_code,
        TRIM(p_name),
        COALESCE(NULLIF(TRIM(p_academic_config->>'legal_name'), ''), TRIM(p_name)),
        TRIM(p_admin_name),
        v_clean_owner_email,
        COALESCE(p_admin_phone, p_phone, ''),
        COALESCE(v_clean_domain, ''),
        v_partner_status,
        COALESCE(v_plan.code, 'growth_partner'),
        CASE WHEN LOWER(COALESCE(p_billing_cycle, 'trial')) = 'yearly' THEN 'annual' WHEN LOWER(COALESCE(p_billing_cycle, 'trial')) = 'trial' THEN 'trial' ELSE 'monthly' END,
        v_institutes_quota,
        v_students_quota,
        v_rev_share,
        v_monthly_fee,
        v_region,
        COALESCE(NULLIF(TRIM(p_academic_config->>'country'), ''), 'India'),
        COALESCE(TRIM(p_academic_config->>'gst_number'), ''),
        COALESCE(p_branding, '{}'::jsonb),
        'shmp_' || LOWER(SUBSTRING(REPLACE(v_institute_id::text, '-', '') FROM 1 FOR 8))
    )
    ON CONFLICT (id) DO NOTHING;

    UPDATE public.institutes
    SET address = p_address,
        phone = p_phone,
        board = v_region,
        institute_email = COALESCE(NULLIF(TRIM(p_institute_email), ''), v_clean_owner_email),
        custom_domain = v_clean_domain,
        branding = COALESCE(p_branding, '{}'::jsonb),
        academic_config = COALESCE(p_academic_config, '{}'::jsonb),
        created_by = v_profile_id,
        activated_at = NOW()
    WHERE id = v_institute_id;

    INSERT INTO public.partner_subscriptions (
        partner_id, plan_code, status, monthly_fee, revenue_share_pct, current_period_start, current_period_end
    ) VALUES (
        v_institute_id, COALESCE(v_plan.code, 'growth_partner'), v_partner_status, v_monthly_fee, v_rev_share, NOW(), v_period_end
    );

    INSERT INTO public.institute_subscriptions (
        institute_id, plan_id, plan_code, billing_cycle, status,
        trial_starts_at, trial_ends_at, current_period_start, current_period_end,
        grace_period_days, unit_price, created_by
    )
    VALUES (
        v_institute_id, v_plan.id, COALESCE(v_plan.code, 'growth_partner'),
        COALESCE(LOWER(p_billing_cycle), 'trial'), v_status,
        CASE WHEN v_status = 'trial' THEN NOW() ELSE NULL END, v_trial_end,
        NOW(), v_period_end, COALESCE(v_plan.grace_period_days, 7),
        CASE WHEN LOWER(p_billing_cycle) = 'monthly' THEN COALESCE(v_plan.price_per_month, 0) ELSE COALESCE(v_plan.price_per_year, 0) END,
        p_actor_id
    )
    ON CONFLICT (institute_id) DO UPDATE SET plan_code = EXCLUDED.plan_code, status = EXCLUDED.status
    RETURNING id INTO v_sub_id;

    IF v_clean_domain IS NOT NULL THEN
        v_domain_res := public.fn_platform_domain_upsert(
            v_institute_id,
            v_clean_domain,
            'partner',
            TRUE,
            TRUE,
            TRUE,
            COALESCE(v_profile_id, p_actor_id),
            NULL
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
                v_institute_id,
                v_ov->>'feature_key',
                (v_ov->>'is_enabled')::boolean,
                NULLIF(v_ov->>'limit_override', '')::int,
                COALESCE(v_ov->>'reason', 'Initial partner onboarding configuration'),
                p_actor_id
            )
            ON CONFLICT (institute_id, feature_key) DO UPDATE SET
                is_enabled = EXCLUDED.is_enabled,
                limit_override = EXCLUDED.limit_override;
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
    VALUES (v_institute_id, v_sub_id, 'created', COALESCE(v_plan.code, 'growth_partner'), v_status, p_actor_id, 'Partner onboarded via SHAMIIT Master Control Plane');

    RETURN jsonb_build_object(
        'success', TRUE,
        'institute_id', v_institute_id,
        'partner_id', v_institute_id,
        'institute_code', v_clean_code,
        'partner_code', v_clean_code,
        'subscription_id', v_sub_id,
        'invitation_id', v_inv_id,
        'status', v_status
    );
END;
$_$;

GRANT EXECUTE ON FUNCTION public.fn_platform_register_institute_and_invite(
    text, text, text, text, text, text, text, text, text, text, text, text, jsonb, jsonb, jsonb, text, uuid
) TO postgres, service_role, authenticated, anon;
