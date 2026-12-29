-- ============================================================================
-- Migration 103: Partner Email-Verified Draft Gate & Continuous Step Auto-Save
-- Prevents empty/unverified DRAFT rows from overflowing partner_applications.
-- Requires pre-draft email OTP verification before creating a draft record,
-- and adds draft_save support to Steps 2 & 3 so verified progress saves safely.
-- ============================================================================

BEGIN;

-- 1. Purge historical empty, unverified DRAFT rows without any meaningful data
DELETE FROM public.partner_applications
WHERE status = 'DRAFT'
  AND email_verified = FALSE
  AND BTRIM(COALESCE(email, '')) = ''
  AND BTRIM(COALESCE(full_name, '')) = ''
  AND BTRIM(COALESCE(legal_business_name, '')) = ''
  AND BTRIM(COALESCE(pan_masked, '')) = ''
  AND partner_id IS NULL
  AND submitted_at IS NULL;

-- 2. Ephemeral pre-draft email OTP challenge table (zero partner_applications rows until verified)
CREATE TABLE IF NOT EXISTS public.partner_email_verification_challenges (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email TEXT NOT NULL,
    otp_hash TEXT NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    max_attempts INTEGER NOT NULL DEFAULT 5,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'verified', 'expired', 'locked', 'consumed')),
    verification_token_hash TEXT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    verified_at TIMESTAMPTZ NULL,
    consumed_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_partner_email_challenges_lookup
    ON public.partner_email_verification_challenges (LOWER(email), status, created_at DESC);

ALTER TABLE public.partner_email_verification_challenges ENABLE ROW LEVEL SECURITY;

-- 3. Pre-draft Email OTP Send SP
CREATE OR REPLACE FUNCTION public.fn_partner_pre_email_otp_send(
    p_email TEXT,
    p_otp_hash TEXT,
    p_cooldown_sec INTEGER DEFAULT 25
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_last TIMESTAMPTZ;
    v_elapsed NUMERIC;
    v_id UUID;
BEGIN
    IF v_email = '' OR POSITION('@' IN v_email) = 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid email address is required.');
    END IF;

    -- Keep table lean by pruning expired unverified challenges older than 24 hours
    DELETE FROM public.partner_email_verification_challenges
    WHERE expires_at < NOW() - INTERVAL '1 day'
      AND status IN ('pending', 'expired', 'locked');

    SELECT created_at INTO v_last
    FROM public.partner_email_verification_challenges
    WHERE LOWER(email) = v_email
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_last IS NOT NULL THEN
        v_elapsed := EXTRACT(EPOCH FROM (NOW() - v_last));
        IF v_elapsed < COALESCE(p_cooldown_sec, 25) THEN
            RETURN jsonb_build_object(
                'success', FALSE,
                'status_code', 429,
                'error', format('Please wait %ss before requesting a new OTP', GREATEST(1, FLOOR(COALESCE(p_cooldown_sec, 25) - v_elapsed)::int))
            );
        END IF;
    END IF;

    UPDATE public.partner_email_verification_challenges
    SET status = 'expired'
    WHERE LOWER(email) = v_email
      AND status = 'pending';

    INSERT INTO public.partner_email_verification_challenges (
        email, otp_hash, expires_at, attempts, max_attempts, status
    ) VALUES (
        v_email, p_otp_hash, NOW() + INTERVAL '10 minutes', 0, 5, 'pending'
    )
    RETURNING id INTO v_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'challenge_id', v_id::text,
        'email', v_email
    );
END;
$$;

-- 4. Pre-draft Email OTP Verify SP (enforces 5-attempt lockout & mints single-use verification token hash)
CREATE OR REPLACE FUNCTION public.fn_partner_pre_email_otp_verify(
    p_email TEXT,
    p_otp_hash TEXT,
    p_verification_token_hash TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_row public.partner_email_verification_challenges%ROWTYPE;
    v_next_att INTEGER;
    v_new_stat TEXT;
BEGIN
    IF v_email = '' OR POSITION('@' IN v_email) = 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid email address is required.');
    END IF;

    SELECT * INTO v_row
    FROM public.partner_email_verification_challenges
    WHERE LOWER(email) = v_email
      AND status = 'pending'
    ORDER BY created_at DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 400,
            'error', 'No active OTP challenge found. Please request a new OTP.'
        );
    END IF;

    IF v_row.expires_at < NOW() THEN
        UPDATE public.partner_email_verification_challenges
        SET status = 'expired'
        WHERE id = v_row.id;
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'OTP has expired. Request a new one.');
    END IF;

    IF v_row.otp_hash <> p_otp_hash THEN
        v_next_att := COALESCE(v_row.attempts, 0) + 1;
        v_new_stat := CASE WHEN v_next_att >= GREATEST(COALESCE(v_row.max_attempts, 5), 1) THEN 'locked' ELSE 'pending' END;
        UPDATE public.partner_email_verification_challenges
        SET attempts = v_next_att, status = v_new_stat
        WHERE id = v_row.id;

        IF v_new_stat = 'locked' THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 429, 'error', 'Maximum OTP attempts exceeded. Please request a fresh OTP.');
        END IF;
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 400,
            'error', format('Invalid OTP code. %s attempts remaining.', GREATEST(COALESCE(v_row.max_attempts, 5) - v_next_att, 0))
        );
    END IF;

    UPDATE public.partner_email_verification_challenges
    SET status = 'verified',
        verified_at = NOW(),
        verification_token_hash = p_verification_token_hash,
        expires_at = GREATEST(expires_at, NOW() + INTERVAL '2 hours')
    WHERE id = v_row.id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'channel', 'email',
        'verified', TRUE,
        'email', v_email,
        'email_verified', TRUE
    );
END;
$$;

-- 5. Draft Creation / Resume SP: strictly blocks new draft creation without verified email token
DROP FUNCTION IF EXISTS public.fn_partner_app_create_or_resume(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.fn_partner_app_create_or_resume(
    p_reg_type TEXT,
    p_app_code TEXT,
    p_resume_token_hash TEXT,
    p_provided_token_hash TEXT,
    p_email TEXT DEFAULT '',
    p_phone TEXT DEFAULT '',
    p_email_ver_token_hash TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_existing RECORD;
    v_created RECORD;
    v_challenge RECORD;
    v_clean_code TEXT := NULLIF(UPPER(BTRIM(COALESCE(p_app_code, ''))), '');
    v_clean_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_clean_phone TEXT := BTRIM(COALESCE(p_phone, ''));
    v_ver_tok_hash TEXT := BTRIM(COALESCE(p_email_ver_token_hash, ''));
BEGIN
    IF v_clean_code IS NOT NULL THEN
        SELECT id::text AS id, application_code, registration_type, status, current_step, resume_token_hash, email, email_verified
        INTO v_existing
        FROM public.partner_applications
        WHERE UPPER(application_code) = v_clean_code
          AND deleted_at IS NULL
        LIMIT 1;

        IF FOUND THEN
            IF COALESCE(v_existing.resume_token_hash, '') <> ''
               AND COALESCE(p_provided_token_hash, '') <> v_existing.resume_token_hash THEN
                RETURN jsonb_build_object(
                    'success', FALSE,
                    'status_code', 403,
                    'error', 'Verification required to resume this application. Use Track Application Status and verify Resume OTP.'
                );
            END IF;
            RETURN jsonb_build_object(
                'success', TRUE,
                'resumed', TRUE,
                'data', jsonb_build_object(
                    'id', v_existing.id,
                    'application_code', v_existing.application_code,
                    'registration_type', v_existing.registration_type,
                    'status', v_existing.status,
                    'current_step', v_existing.current_step,
                    'email', v_existing.email,
                    'email_verified', v_existing.email_verified
                )
            );
        END IF;
    END IF;

    -- Gate: Do NOT create an empty unverified draft row in partner_applications!
    IF v_clean_email = '' OR v_ver_tok_hash = '' THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 403,
            'error', 'Email OTP verification is required before saving or creating a partner onboarding draft.'
        );
    END IF;

    SELECT id INTO v_challenge
    FROM public.partner_email_verification_challenges
    WHERE LOWER(email) = v_clean_email
      AND status = 'verified'
      AND verification_token_hash = v_ver_tok_hash
      AND expires_at >= NOW()
    ORDER BY verified_at DESC NULLS LAST, created_at DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 403,
            'error', 'Email OTP verification token is invalid or expired. Please verify your email OTP again.'
        );
    END IF;

    UPDATE public.partner_email_verification_challenges
    SET status = 'consumed',
        consumed_at = NOW()
    WHERE id = v_challenge.id;

    INSERT INTO public.partner_applications (
        application_code, registration_type, status, current_step, resume_token_hash, email, phone, email_verified
    ) VALUES (
        p_app_code, p_reg_type, 'KYC_PENDING', 1, p_resume_token_hash, v_clean_email, v_clean_phone, TRUE
    )
    RETURNING id::text AS id, application_code, registration_type, status, current_step, email, email_verified, created_at
    INTO v_created;

    INSERT INTO public.partner_status_history (
        application_id, previous_status, new_status, actor_email, actor_role, reason, is_public
    ) VALUES (
        v_created.id::uuid, '', 'KYC_PENDING', v_clean_email, 'applicant',
        'Verified email via OTP and initialized partner onboarding draft.', TRUE
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'resumed', FALSE,
        'data', jsonb_build_object(
            'id', v_created.id,
            'application_code', v_created.application_code,
            'registration_type', v_created.registration_type,
            'status', v_created.status,
            'current_step', v_created.current_step,
            'email', v_created.email,
            'email_verified', v_created.email_verified,
            'created_at', v_created.created_at
        )
    );
END;
$$;

-- 6. Step 2 Financial Save SP: supports silent partial draft_save without advancing current_step
CREATE OR REPLACE FUNCTION public.fn_partner_app_save_financial(
    p_app_id UUID,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
    v_funding TEXT := LOWER(BTRIM(COALESCE(p_payload ->> 'funding_type', 'self_funded')));
    v_draft_save BOOLEAN := COALESCE((p_payload ->> 'draft_save')::boolean, FALSE);
    v_target_step INTEGER := CASE WHEN v_draft_save THEN 2 ELSE 3 END;
    v_updated_step INTEGER;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;
    IF NOT COALESCE(v_curr.email_verified, FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Email OTP verification must be completed first.');
    END IF;

    v_updated_step := GREATEST(COALESCE(v_curr.current_step, 1), v_target_step);

    UPDATE public.partner_applications
    SET earning_type = COALESCE(p_payload ->> 'earning_type', ''),
        annual_income_range = COALESCE(p_payload ->> 'annual_income_range', ''),
        annual_turnover_range = COALESCE(p_payload ->> 'annual_turnover_range', ''),
        business_category = COALESCE(p_payload ->> 'business_category', ''),
        business_experience = COALESCE(p_payload ->> 'business_experience', ''),
        investment_budget = COALESCE(p_payload ->> 'investment_budget', ''),
        funding_type = v_funding,
        current_step = v_updated_step,
        updated_at = NOW()
    WHERE id = p_app_id;

    IF NOT v_draft_save
       AND v_curr.status IN ('KYC_PENDING', 'FINANCIAL_DETAILS_PENDING', 'EMAIL_VERIFICATION_PENDING', 'PHONE_VERIFICATION_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, 'ZONE_SELECTION_PENDING', NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            format('Financial profile saved (%s).', v_funding), TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'application_id', p_app_id::text,
            'funding_type', v_funding,
            'current_step', v_updated_step
        )
    );
END;
$$;

-- 7. Step 3 Zone & Plan Select SPs: support draft_save during live form filling
CREATE OR REPLACE FUNCTION public.fn_partner_zone_select(
    p_app_id UUID,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
    v_zone_id UUID := NULLIF(p_payload ->> 'zone_id', '')::uuid;
    v_draft_save BOOLEAN := COALESCE((p_payload ->> 'draft_save')::boolean, FALSE);
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;
    IF NOT COALESCE(v_curr.email_verified, FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Email OTP verification must be completed first.');
    END IF;

    UPDATE public.partner_applications
    SET wants_dedicated_zone = COALESCE((p_payload ->> 'wants_dedicated_zone')::boolean, TRUE),
        zone_type = COALESCE(p_payload ->> 'zone_type', 'domestic'),
        zone_id = v_zone_id,
        zone_country = COALESCE(p_payload ->> 'country', 'India'),
        zone_state = COALESCE(p_payload ->> 'state', ''),
        zone_district = COALESCE(p_payload ->> 'district', ''),
        zone_city = COALESCE(p_payload ->> 'city', ''),
        zone_pincode = COALESCE(p_payload ->> 'pincode', ''),
        coverage_radius_km = COALESCE((p_payload ->> 'coverage_radius_km')::int, 50),
        zone_summary = COALESCE(p_payload ->> 'zone_summary', ''),
        zone_surcharge = COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0),
        updated_at = NOW()
    WHERE id = p_app_id;

    IF NOT v_draft_save AND v_curr.status IN ('ZONE_SELECTION_PENDING', 'FINANCIAL_DETAILS_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, 'PLAN_SELECTION_PENDING', NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            'Territory preference saved: ' || COALESCE(p_payload ->> 'zone_summary', ''), TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

DROP FUNCTION IF EXISTS public.fn_partner_plan_select(UUID, JSONB, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.fn_partner_plan_select(
    p_app_id UUID,
    p_pricing JSONB,
    p_target_status TEXT,
    p_reason TEXT,
    p_draft_save BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
    v_target_step INTEGER := CASE WHEN COALESCE(p_draft_save, FALSE) THEN 3 ELSE 4 END;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;
    IF NOT COALESCE(v_curr.email_verified, FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Email OTP verification must be completed first.');
    END IF;

    UPDATE public.partner_applications
    SET plan_id = NULLIF(p_pricing ->> 'plan_id', '')::uuid,
        plan_code = COALESCE(p_pricing ->> 'plan_code', ''),
        plan_version = COALESCE((p_pricing ->> 'plan_version')::int, 1),
        base_amount = COALESCE((p_pricing ->> 'base_amount')::numeric, 0),
        zone_surcharge = COALESCE((p_pricing ->> 'zone_surcharge')::numeric, 0),
        discount_amount = COALESCE((p_pricing ->> 'discount_amount')::numeric, 0),
        tax_amount = COALESCE((p_pricing ->> 'tax_amount')::numeric, 0),
        total_payable = COALESCE((p_pricing ->> 'total_payable')::numeric, 0),
        pricing_snapshot = p_pricing,
        current_step = GREATEST(COALESCE(current_step, 1), v_target_step),
        updated_at = NOW()
    WHERE id = p_app_id;

    IF NOT COALESCE(p_draft_save, FALSE)
       AND v_curr.status IN ('ZONE_SELECTION_PENDING', 'PLAN_SELECTION_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, p_target_status, NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            p_reason, TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

-- Least-privilege execution grants
REVOKE ALL ON TABLE public.partner_email_verification_challenges FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_pre_email_otp_send(TEXT, TEXT, INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_pre_email_otp_verify(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_app_create_or_resume(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_app_save_financial(UUID, JSONB) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_zone_select(UUID, JSONB) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_plan_select(UUID, JSONB, TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon, authenticated;

GRANT ALL ON TABLE public.partner_email_verification_challenges TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_pre_email_otp_send(TEXT, TEXT, INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_pre_email_otp_verify(TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_create_or_resume(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_save_financial(UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_zone_select(UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_plan_select(UUID, JSONB, TEXT, TEXT, BOOLEAN) TO postgres, service_role;

COMMIT;
