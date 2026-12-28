-- ============================================================================
-- Migration 090: Comprehensive Security, Data Integrity & Stored Procedure Hardening
-- ============================================================================
-- Covers:
--   1. Enable explicit RLS + service_role policy on docker_container_resource_configs
--   2. Add KYC_DOCUMENTS_REQUIRED state & transition rules for request_info loop
--   3. Add hashed OTP + DB-atomic attempt lockout columns & SPs on platform_auth_otps
--   4. Create partner_provisioning_outbox table + RLS + retry SPs
--   5. Create stored procedures for Partner Onboarding & Admin Management Hub
--      so FastAPI invokes SPs instead of inline SQL queries
-- ============================================================================
BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Explicit RLS Policy on docker_container_resource_configs
-- ---------------------------------------------------------------------------
DO $$
BEGIN
    IF to_regclass('public.docker_container_resource_configs') IS NOT NULL THEN
        ALTER TABLE public.docker_container_resource_configs ENABLE ROW LEVEL SECURITY;
        IF NOT EXISTS (
            SELECT 1 FROM pg_policies
            WHERE schemaname = 'public'
              AND tablename = 'docker_container_resource_configs'
              AND policyname = 'docker_container_configs_service_role_all'
        ) THEN
            CREATE POLICY docker_container_configs_service_role_all
                ON public.docker_container_resource_configs
                FOR ALL TO service_role USING (true) WITH CHECK (true);
        END IF;
    END IF;
END $$;

-- ---------------------------------------------------------------------------
-- 2. Add KYC_DOCUMENTS_REQUIRED Status & Update Transition Function
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_con TEXT;
BEGIN
    FOR v_con IN
        SELECT conname
        FROM pg_constraint
        WHERE conrelid = 'public.partner_applications'::regclass
          AND contype = 'c'
          AND pg_get_constraintdef(oid) ILIKE '%EMAIL_VERIFICATION_PENDING%'
    LOOP
        EXECUTE format('ALTER TABLE public.partner_applications DROP CONSTRAINT IF EXISTS %I;', v_con);
    END LOOP;
END $$;

ALTER TABLE public.partner_applications
    ADD CONSTRAINT partner_applications_status_check CHECK (status IN (
        'DRAFT',
        'EMAIL_VERIFICATION_PENDING',
        'PHONE_VERIFICATION_PENDING',
        'KYC_PENDING',
        'KYC_UNDER_REVIEW',
        'KYC_DOCUMENTS_REQUIRED',
        'KYC_REJECTED',
        'FINANCIAL_DETAILS_PENDING',
        'ZONE_SELECTION_PENDING',
        'PLAN_SELECTION_PENDING',
        'PAYMENT_PENDING',
        'PAYMENT_VERIFICATION_PENDING',
        'LOAN_SUBMITTED',
        'LOAN_UNDER_REVIEW',
        'LOAN_DOCUMENTS_REQUIRED',
        'LOAN_APPROVED',
        'LOAN_REJECTED',
        'PARTNER_ACTIVATION_PENDING',
        'ACTIVE',
        'SUSPENDED',
        'CANCELLED'
    ));

CREATE OR REPLACE FUNCTION public.fn_validate_partner_app_transition(
    p_from TEXT,
    p_to TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    IF p_from = p_to THEN
        RETURN TRUE;
    END IF;
    IF p_to IN ('CANCELLED', 'SUSPENDED') THEN
        RETURN TRUE;
    END IF;
    IF p_to = 'KYC_DOCUMENTS_REQUIRED' AND p_from NOT IN ('ACTIVE', 'CANCELLED') THEN
        RETURN TRUE;
    END IF;
    RETURN CASE p_from
        WHEN 'DRAFT' THEN p_to IN ('EMAIL_VERIFICATION_PENDING', 'PHONE_VERIFICATION_PENDING', 'KYC_PENDING', 'FINANCIAL_DETAILS_PENDING')
        WHEN 'EMAIL_VERIFICATION_PENDING' THEN p_to IN ('PHONE_VERIFICATION_PENDING', 'KYC_PENDING', 'FINANCIAL_DETAILS_PENDING')
        WHEN 'PHONE_VERIFICATION_PENDING' THEN p_to IN ('KYC_PENDING', 'FINANCIAL_DETAILS_PENDING')
        WHEN 'KYC_PENDING' THEN p_to IN ('KYC_UNDER_REVIEW', 'KYC_DOCUMENTS_REQUIRED', 'FINANCIAL_DETAILS_PENDING', 'ZONE_SELECTION_PENDING', 'KYC_REJECTED')
        WHEN 'KYC_UNDER_REVIEW' THEN p_to IN ('KYC_DOCUMENTS_REQUIRED', 'KYC_REJECTED', 'FINANCIAL_DETAILS_PENDING', 'ZONE_SELECTION_PENDING', 'PLAN_SELECTION_PENDING', 'PAYMENT_PENDING', 'LOAN_SUBMITTED', 'PARTNER_ACTIVATION_PENDING')
        WHEN 'KYC_DOCUMENTS_REQUIRED' THEN p_to IN ('KYC_UNDER_REVIEW', 'KYC_PENDING', 'KYC_REJECTED', 'FINANCIAL_DETAILS_PENDING', 'ZONE_SELECTION_PENDING', 'PLAN_SELECTION_PENDING', 'PAYMENT_PENDING', 'PARTNER_ACTIVATION_PENDING')
        WHEN 'KYC_REJECTED' THEN p_to IN ('KYC_UNDER_REVIEW', 'KYC_DOCUMENTS_REQUIRED', 'KYC_PENDING', 'FINANCIAL_DETAILS_PENDING')
        WHEN 'FINANCIAL_DETAILS_PENDING' THEN p_to IN ('ZONE_SELECTION_PENDING', 'PLAN_SELECTION_PENDING', 'KYC_DOCUMENTS_REQUIRED', 'KYC_REJECTED')
        WHEN 'ZONE_SELECTION_PENDING' THEN p_to IN ('PLAN_SELECTION_PENDING', 'PAYMENT_PENDING', 'LOAN_SUBMITTED')
        WHEN 'PLAN_SELECTION_PENDING' THEN p_to IN ('PAYMENT_PENDING', 'PAYMENT_VERIFICATION_PENDING', 'LOAN_SUBMITTED')
        WHEN 'PAYMENT_PENDING' THEN p_to IN ('PAYMENT_VERIFICATION_PENDING', 'PARTNER_ACTIVATION_PENDING', 'ACTIVE', 'PLAN_SELECTION_PENDING', 'LOAN_SUBMITTED')
        WHEN 'PAYMENT_VERIFICATION_PENDING' THEN p_to IN ('PARTNER_ACTIVATION_PENDING', 'ACTIVE', 'PAYMENT_PENDING')
        WHEN 'LOAN_SUBMITTED' THEN p_to IN ('LOAN_UNDER_REVIEW', 'LOAN_DOCUMENTS_REQUIRED', 'LOAN_APPROVED', 'LOAN_REJECTED')
        WHEN 'LOAN_UNDER_REVIEW' THEN p_to IN ('LOAN_DOCUMENTS_REQUIRED', 'LOAN_APPROVED', 'LOAN_REJECTED')
        WHEN 'LOAN_DOCUMENTS_REQUIRED' THEN p_to IN ('LOAN_UNDER_REVIEW', 'LOAN_APPROVED', 'LOAN_REJECTED')
        WHEN 'LOAN_APPROVED' THEN p_to IN ('PARTNER_ACTIVATION_PENDING', 'PAYMENT_PENDING', 'ACTIVE')
        WHEN 'PARTNER_ACTIVATION_PENDING' THEN p_to IN ('ACTIVE')
        WHEN 'SUSPENDED' THEN p_to IN ('ACTIVE')
        ELSE FALSE
    END;
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Hashed OTP & DB-Atomic Lockout for platform_auth_otps
-- ---------------------------------------------------------------------------
ALTER TABLE public.platform_auth_otps
    ADD COLUMN IF NOT EXISTS otp_hash TEXT NULL,
    ADD COLUMN IF NOT EXISTS attempts INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS max_attempts INTEGER NOT NULL DEFAULT 5;

DO $$
DECLARE
    v_con TEXT;
BEGIN
    FOR v_con IN
        SELECT conname
        FROM pg_constraint
        WHERE conrelid = 'public.platform_auth_otps'::regclass
          AND contype = 'c'
          AND pg_get_constraintdef(oid) ILIKE '%pending%'
    LOOP
        EXECUTE format('ALTER TABLE public.platform_auth_otps DROP CONSTRAINT IF EXISTS %I;', v_con);
    END LOOP;
END $$;

ALTER TABLE public.platform_auth_otps
    ADD CONSTRAINT platform_auth_otps_status_check
    CHECK (status = ANY (ARRAY['pending'::text, 'verified'::text, 'used'::text, 'expired'::text, 'locked'::text]));

CREATE OR REPLACE FUNCTION public.fn_auth_otp_issue(
    p_scope TEXT,
    p_purpose TEXT,
    p_user_id UUID,
    p_email TEXT,
    p_otp_hash TEXT,
    p_expires_minutes INTEGER DEFAULT 10,
    p_max_per_hour INTEGER DEFAULT 5
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_cnt INTEGER := 0;
    v_id UUID;
    v_exp TIMESTAMPTZ;
BEGIN
    SELECT COUNT(*)::int INTO v_cnt
    FROM public.platform_auth_otps
    WHERE scope = p_scope
      AND LOWER(email) = v_email
      AND created_at >= NOW() - INTERVAL '1 hour';

    IF v_cnt >= GREATEST(COALESCE(p_max_per_hour, 5), 1) THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 429,
            'error', format('Rate limit exceeded. Maximum %s OTP requests per hour.', GREATEST(COALESCE(p_max_per_hour, 5), 1))
        );
    END IF;

    UPDATE public.platform_auth_otps
    SET status = 'expired', updated_at = NOW()
    WHERE scope = p_scope
      AND purpose = p_purpose
      AND LOWER(email) = v_email
      AND status = 'pending';

    v_exp := NOW() + make_interval(mins => GREATEST(COALESCE(p_expires_minutes, 10), 1));
    INSERT INTO public.platform_auth_otps (
        scope, purpose, user_id, email, otp_code, otp_hash, attempts, max_attempts, status, expires_at
    ) VALUES (
        p_scope, p_purpose, p_user_id, v_email, '[hashed]', p_otp_hash, 0, 5, 'pending', v_exp
    )
    RETURNING id INTO v_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_id::text,
        'expires_at', v_exp
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_auth_otp_verify(
    p_scope TEXT,
    p_purpose TEXT,
    p_email TEXT,
    p_otp_hash TEXT,
    p_plain_otp TEXT DEFAULT NULL,
    p_allow_verified BOOLEAN DEFAULT FALSE,
    p_consume BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_row public.platform_auth_otps%ROWTYPE;
    v_matched BOOLEAN := FALSE;
    v_next_att INTEGER;
    v_next_stat TEXT;
BEGIN
    SELECT * INTO v_row
    FROM public.platform_auth_otps
    WHERE scope = p_scope
      AND purpose = p_purpose
      AND LOWER(email) = v_email
      AND (
          status = 'pending'
          OR (COALESCE(p_allow_verified, FALSE) AND status = 'verified')
      )
    ORDER BY created_at DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 404,
            'reason', 'not_found',
            'error', 'Invalid or expired OTP code.'
        );
    END IF;

    IF v_row.expires_at < NOW() THEN
        UPDATE public.platform_auth_otps
        SET status = 'expired', updated_at = NOW()
        WHERE id = v_row.id;

        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 400,
            'reason', 'expired',
            'error', 'This verification code has expired. Please click ''Resend OTP'' to receive a fresh code.'
        );
    END IF;

    IF NULLIF(BTRIM(COALESCE(v_row.otp_hash, '')), '') IS NOT NULL THEN
        v_matched := (v_row.otp_hash = p_otp_hash);
    ELSIF p_plain_otp IS NOT NULL THEN
        v_matched := (BTRIM(COALESCE(v_row.otp_code, '')) = BTRIM(p_plain_otp));
    END IF;

    IF NOT v_matched THEN
        v_next_att := COALESCE(v_row.attempts, 0) + 1;
        IF v_next_att >= GREATEST(COALESCE(v_row.max_attempts, 5), 1) THEN
            UPDATE public.platform_auth_otps
            SET attempts = v_next_att, status = 'locked', updated_at = NOW()
            WHERE id = v_row.id;
            RETURN jsonb_build_object(
                'success', FALSE,
                'status_code', 429,
                'reason', 'locked',
                'error', 'Too many failed OTP attempts. Please request a fresh verification code.'
            );
        END IF;

        UPDATE public.platform_auth_otps
        SET attempts = v_next_att, updated_at = NOW()
        WHERE id = v_row.id;

        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 400,
            'reason', 'invalid',
            'remaining', GREATEST(COALESCE(v_row.max_attempts, 5) - v_next_att, 0),
            'error', 'The 6-digit OTP code entered is incorrect. Please check your email and try again.'
        );
    END IF;

    v_next_stat := CASE WHEN COALESCE(p_consume, FALSE) THEN 'used' ELSE 'verified' END;
    UPDATE public.platform_auth_otps
    SET status = v_next_stat, updated_at = NOW()
    WHERE id = v_row.id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_row.id::text,
        'user_id', v_row.user_id::text,
        'email', v_row.email,
        'status', v_next_stat
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_auth_otp_invalidate(p_otp_id UUID)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    UPDATE public.platform_auth_otps
    SET status = 'used', updated_at = NOW()
    WHERE id = p_otp_id;
$$;

-- ---------------------------------------------------------------------------
-- 4. Partner Provisioning Outbox & Transactional Retry Stored Procedures
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_provisioning_outbox (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    partner_id UUID NOT NULL REFERENCES public.master_partners(id) ON DELETE CASCADE,
    application_id UUID NULL REFERENCES public.partner_applications(id) ON DELETE SET NULL,
    task_type TEXT NOT NULL CHECK (task_type IN ('welcome_invite', 'central_identity_sync', 'federated_edge_sync')),
    payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'processing', 'completed', 'failed', 'dead_letter')),
    attempts INTEGER NOT NULL DEFAULT 0,
    max_attempts INTEGER NOT NULL DEFAULT 6,
    next_retry_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_error TEXT NOT NULL DEFAULT '',
    completed_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (partner_id, task_type)
);

CREATE INDEX IF NOT EXISTS idx_partner_prov_outbox_due
    ON public.partner_provisioning_outbox (status, next_retry_at)
    WHERE status IN ('pending', 'failed');

ALTER TABLE public.partner_provisioning_outbox ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'partner_provisioning_outbox'
          AND policyname = 'partner_provisioning_outbox_service_role_all'
    ) THEN
        CREATE POLICY partner_provisioning_outbox_service_role_all
            ON public.partner_provisioning_outbox
            FOR ALL TO service_role USING (true) WITH CHECK (true);
    END IF;
END $$;

REVOKE ALL ON TABLE public.partner_provisioning_outbox FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.partner_provisioning_outbox TO postgres, service_role;

CREATE OR REPLACE FUNCTION public.fn_partner_provisioning_enqueue(
    p_partner_id UUID,
    p_application_id UUID,
    p_task_type TEXT,
    p_payload JSONB DEFAULT '{}'::jsonb
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID;
BEGIN
    INSERT INTO public.partner_provisioning_outbox (
        partner_id, application_id, task_type, payload, status, attempts, next_retry_at, last_error, completed_at
    ) VALUES (
        p_partner_id, p_application_id, p_task_type, COALESCE(p_payload, '{}'::jsonb), 'pending', 0, NOW(), '', NULL
    )
    ON CONFLICT (partner_id, task_type) DO UPDATE SET
        application_id = COALESCE(EXCLUDED.application_id, public.partner_provisioning_outbox.application_id),
        payload = EXCLUDED.payload,
        status = CASE WHEN public.partner_provisioning_outbox.status = 'completed' THEN 'completed' ELSE 'pending' END,
        next_retry_at = NOW(),
        updated_at = NOW()
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_provisioning_claim_due(p_limit INTEGER DEFAULT 20)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_rows JSONB;
BEGIN
    WITH picked AS (
        SELECT id
        FROM public.partner_provisioning_outbox
        WHERE status IN ('pending', 'failed')
          AND next_retry_at <= NOW()
        ORDER BY next_retry_at ASC, created_at ASC
        LIMIT GREATEST(COALESCE(p_limit, 20), 1)
        FOR UPDATE SKIP LOCKED
    ),
    updated AS (
        UPDATE public.partner_provisioning_outbox o
        SET status = 'processing', updated_at = NOW()
        FROM picked p
        WHERE o.id = p.id
        RETURNING o.id::text AS id, o.partner_id::text AS partner_id, o.application_id::text AS application_id,
                  o.task_type, o.payload, o.attempts, o.max_attempts
    )
    SELECT COALESCE(jsonb_agg(row_to_json(updated)), '[]'::jsonb) INTO v_rows FROM updated;
    RETURN v_rows;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_provisioning_complete(
    p_task_id UUID,
    p_success BOOLEAN,
    p_error TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_row public.partner_provisioning_outbox%ROWTYPE;
    v_att INTEGER;
    v_delays INT[] := ARRAY[30, 120, 600, 1800, 7200, 14400];
    v_delay INT;
    v_stat TEXT;
BEGIN
    SELECT * INTO v_row FROM public.partner_provisioning_outbox WHERE id = p_task_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Task not found');
    END IF;

    IF COALESCE(p_success, FALSE) THEN
        UPDATE public.partner_provisioning_outbox
        SET status = 'completed', last_error = '', completed_at = NOW(), updated_at = NOW()
        WHERE id = p_task_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'completed');
    END IF;

    v_att := COALESCE(v_row.attempts, 0) + 1;
    v_delay := v_delays[LEAST(v_att, array_length(v_delays, 1))];
    v_stat := CASE WHEN v_att >= COALESCE(v_row.max_attempts, 6) THEN 'dead_letter' ELSE 'failed' END;

    UPDATE public.partner_provisioning_outbox
    SET status = v_stat,
        attempts = v_att,
        last_error = LEFT(COALESCE(p_error, ''), 1000),
        next_retry_at = NOW() + make_interval(secs => v_delay),
        updated_at = NOW()
    WHERE id = p_task_id;

    RETURN jsonb_build_object('success', TRUE, 'status', v_stat, 'attempts', v_att);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_provisioning_list(
    p_partner_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT o.id::text AS id, o.partner_id::text AS partner_id, o.application_id::text AS application_id,
               mp.partner_code, mp.company_name, o.task_type, o.status, o.attempts, o.max_attempts,
               o.next_retry_at, o.last_error, o.completed_at, o.created_at, o.updated_at
        FROM public.partner_provisioning_outbox o
        LEFT JOIN public.master_partners mp ON mp.id = o.partner_id
        WHERE (p_partner_id IS NULL OR o.partner_id = p_partner_id)
          AND (NULLIF(LOWER(BTRIM(COALESCE(p_status, ''))), '') IS NULL OR LOWER(o.status) = LOWER(BTRIM(p_status)))
        ORDER BY o.updated_at DESC
        LIMIT 200
    ) q;
$$;

-- ---------------------------------------------------------------------------
-- 5. Stored Procedures for Partner Onboarding Public & Draft Flows
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_transition_app_status(
    p_app_id UUID,
    p_new_status TEXT,
    p_actor_id UUID DEFAULT NULL,
    p_actor_email TEXT DEFAULT 'applicant',
    p_actor_role TEXT DEFAULT 'applicant',
    p_reason TEXT DEFAULT '',
    p_is_public BOOLEAN DEFAULT TRUE,
    p_extra JSONB DEFAULT '{}'::jsonb,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
    v_valid BOOLEAN;
    v_actor_uuid UUID;
    v_step INTEGER;
BEGIN
    SELECT * INTO v_curr
    FROM public.partner_applications
    WHERE id = p_app_id AND deleted_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    SELECT public.fn_validate_partner_app_transition(v_curr.status, p_new_status) INTO v_valid;
    IF NOT COALESCE(v_valid, FALSE) THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 409,
            'error', format('Invalid partner application state transition: %s -> %s', v_curr.status, p_new_status)
        );
    END IF;

    v_step := NULLIF((p_extra ->> 'current_step'), '')::int;

    UPDATE public.partner_applications
    SET status = p_new_status,
        current_step = COALESCE(v_step, current_step),
        public_review_comment = COALESCE(p_extra ->> 'public_review_comment', public_review_comment),
        internal_notes = COALESCE(p_extra ->> 'internal_notes', internal_notes),
        assigned_reviewer_id = COALESCE(NULLIF(p_extra ->> 'assigned_reviewer_id', '')::uuid, assigned_reviewer_id),
        submitted_at = COALESCE(NULLIF(p_extra ->> 'submitted_at', '')::timestamptz, submitted_at),
        kyc_status = COALESCE(NULLIF(p_extra ->> 'kyc_status', ''), kyc_status),
        funding_type = COALESCE(NULLIF(p_extra ->> 'funding_type', ''), funding_type),
        missing_info_requests = CASE
            WHEN p_extra ? 'missing_info_requests' THEN COALESCE(p_extra -> 'missing_info_requests', '[]'::jsonb)
            ELSE missing_info_requests
        END,
        updated_at = NOW()
    WHERE id = p_app_id;

    SELECT CASE WHEN p_actor_id IS NOT NULL THEN p_actor_id ELSE NULL END INTO v_actor_uuid;

    INSERT INTO public.partner_status_history (
        application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public, metadata
    ) VALUES (
        p_app_id, v_curr.status, p_new_status, v_actor_uuid,
        COALESCE(NULLIF(p_actor_email, ''), 'applicant'),
        COALESCE(NULLIF(p_actor_role, ''), 'applicant'),
        COALESCE(p_reason, ''),
        COALESCE(p_is_public, TRUE),
        COALESCE(p_metadata, '{}'::jsonb)
    );

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_curr.id::text,
        'previous_status', v_curr.status,
        'status', p_new_status,
        'application_code', v_curr.application_code,
        'email', v_curr.email,
        'phone', v_curr.phone,
        'full_name', v_curr.full_name,
        'legal_business_name', v_curr.legal_business_name
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_app_create_or_resume(
    p_reg_type TEXT,
    p_app_code TEXT,
    p_resume_token_hash TEXT,
    p_provided_token_hash TEXT,
    p_email TEXT DEFAULT '',
    p_phone TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_existing RECORD;
    v_created RECORD;
    v_clean_code TEXT := NULLIF(UPPER(BTRIM(COALESCE(p_app_code, ''))), '');
    v_clean_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_clean_phone TEXT := BTRIM(COALESCE(p_phone, ''));
BEGIN
    IF v_clean_code IS NOT NULL THEN
        SELECT id::text AS id, application_code, registration_type, status, current_step, resume_token_hash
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
                    'current_step', v_existing.current_step
                )
            );
        END IF;
    END IF;

    INSERT INTO public.partner_applications (
        application_code, registration_type, status, current_step, resume_token_hash, email, phone
    ) VALUES (
        p_app_code, p_reg_type, 'DRAFT', 1, p_resume_token_hash, v_clean_email, v_clean_phone
    )
    RETURNING id::text AS id, application_code, registration_type, status, current_step, created_at
    INTO v_created;

    INSERT INTO public.partner_status_history (
        application_id, previous_status, new_status, actor_email, actor_role, reason, is_public
    ) VALUES (
        v_created.id::uuid, '', 'DRAFT', COALESCE(NULLIF(v_clean_email, ''), 'applicant'), 'applicant',
        'Partner onboarding draft initialized.', TRUE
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
            'created_at', v_created.created_at
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_app_get_bundle(
    p_app_id UUID,
    p_include_internal BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app JSONB;
    v_kyc JSONB;
    v_docs JSONB;
    v_loan JSONB;
    v_payments JSONB;
    v_latest_pay JSONB;
    v_history JSONB;
BEGIN
    SELECT to_jsonb(a) || jsonb_build_object(
        'id', a.id::text,
        'id_str', a.id::text,
        'zone_id', a.zone_id::text,
        'zone_id_str', a.zone_id::text,
        'plan_id', a.plan_id::text,
        'plan_id_str', a.plan_id::text,
        'partner_id', a.partner_id::text,
        'partner_id_str', a.partner_id::text,
        'assigned_reviewer_id', a.assigned_reviewer_id::text,
        'base_amount', a.base_amount::float8,
        'zone_surcharge', a.zone_surcharge::float8,
        'discount_amount', a.discount_amount::float8,
        'tax_amount', a.tax_amount::float8,
        'total_payable', a.total_payable::float8
    ) INTO v_app
    FROM public.partner_applications a
    WHERE a.id = p_app_id AND a.deleted_at IS NULL;

    IF v_app IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    IF NOT COALESCE(p_include_internal, FALSE) THEN
        v_app := v_app - 'internal_notes' - 'resume_token_hash';
    END IF;

    SELECT jsonb_build_object(
        'id', k.id::text,
        'pan_masked', k.pan_masked,
        'pan_verified', k.pan_verified,
        'aadhaar_last4', k.aadhaar_last4,
        'aadhaar_token_ref', CASE WHEN COALESCE(p_include_internal, FALSE) THEN k.aadhaar_token_ref ELSE NULL END,
        'aadhaar_verified', k.aadhaar_verified,
        'gstin', k.gstin,
        'gst_verified', k.gst_verified,
        'business_reg_number', k.business_reg_number,
        'verification_status', k.verification_status,
        'reviewer_notes', CASE WHEN COALESCE(p_include_internal, FALSE) THEN k.reviewer_notes ELSE NULL END,
        'public_notes', k.public_notes,
        'verified_at', k.verified_at
    ) INTO v_kyc
    FROM public.partner_kyc_records k
    WHERE k.application_id = p_app_id;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', d.id::text,
        'document_type', d.document_type,
        'file_name', d.file_name,
        'mime_type', d.mime_type,
        'file_size_bytes', d.file_size_bytes,
        'review_status', d.review_status,
        'reviewer_notes', d.reviewer_notes,
        'created_at', d.created_at
    ) ORDER BY d.created_at DESC), '[]'::jsonb)
    INTO v_docs
    FROM public.partner_documents d
    WHERE d.application_id = p_app_id;

    SELECT to_jsonb(l) || jsonb_build_object(
        'id', l.id::text,
        'application_id', l.application_id::text,
        'assigned_finance_reviewer_id', l.assigned_finance_reviewer_id::text,
        'requested_financing_amount', l.requested_financing_amount::float8
    ) INTO v_loan
    FROM public.partner_loan_applications l
    WHERE l.application_id = p_app_id;

    IF v_loan IS NOT NULL AND NOT COALESCE(p_include_internal, FALSE) THEN
        v_loan := v_loan - 'internal_comments' - 'assigned_finance_reviewer_id';
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', p.id::text,
        'transaction_ref', p.transaction_ref,
        'total_amount', p.total_amount::float8,
        'payment_method', p.payment_method,
        'gateway_name', p.gateway_name,
        'gateway_provider', p.gateway_provider,
        'gateway_payment_id', p.gateway_payment_id,
        'status', p.status,
        'paid_at', p.paid_at,
        'created_at', p.created_at
    ) ORDER BY p.created_at DESC), '[]'::jsonb)
    INTO v_payments
    FROM public.partner_payments p
    WHERE p.application_id = p_app_id;

    v_latest_pay := CASE WHEN jsonb_array_length(v_payments) > 0 THEN v_payments -> 0 ELSE NULL END;

    SELECT COALESCE(jsonb_agg(q ORDER BY q.created_at DESC), '[]'::jsonb)
    INTO v_history
    FROM (
        SELECT h.previous_status, h.new_status,
               CASE WHEN COALESCE(p_include_internal, FALSE) THEN h.actor_email ELSE NULL END AS actor_email,
               CASE WHEN COALESCE(p_include_internal, FALSE) THEN h.actor_role ELSE NULL END AS actor_role,
               h.reason, h.is_public, h.created_at
        FROM public.partner_status_history h
        WHERE h.application_id = p_app_id
          AND (COALESCE(p_include_internal, FALSE) OR h.is_public = TRUE)
        ORDER BY h.created_at DESC
        LIMIT 30
    ) q;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'application', v_app,
            'kyc', v_kyc,
            'documents', v_docs,
            'loan', v_loan,
            'latest_payment', v_latest_pay,
            'payments', v_payments,
            'history', v_history
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_app_save_personal_kyc(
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
    v_reg_type TEXT := COALESCE(p_payload ->> 'registration_type', 'individual');
    v_email TEXT := COALESCE(p_payload ->> 'email', '');
    v_phone TEXT := COALESCE(p_payload ->> 'phone', '');
    v_email_ver BOOLEAN := COALESCE((p_payload ->> 'email_verified')::boolean, FALSE);
    v_phone_ver BOOLEAN := COALESCE((p_payload ->> 'phone_verified')::boolean, FALSE);
    v_pan_masked TEXT := COALESCE(p_payload ->> 'pan_masked', '');
    v_pan_hash TEXT := COALESCE(p_payload ->> 'pan_hash', '');
    v_adh_last4 TEXT := COALESCE(p_payload ->> 'aadhaar_last4', '');
    v_adh_hash TEXT := COALESCE(p_payload ->> 'aadhaar_hash', '');
    v_adh_tok TEXT := COALESCE(p_payload ->> 'aadhaar_token_ref', '');
    v_gstin TEXT := COALESCE(p_payload ->> 'gstin', '');
    v_bus_reg TEXT := COALESCE(p_payload ->> 'business_registration_number', '');
    v_kyc_ok BOOLEAN := COALESCE((p_payload ->> 'kyc_ok')::boolean, FALSE);
    v_consent_ok BOOLEAN := COALESCE((p_payload ->> 'consent_ok')::boolean, FALSE);
    v_target_step INTEGER := GREATEST(COALESCE((p_payload ->> 'target_step')::int, 1), 1);
    v_next_status TEXT := COALESCE(p_payload ->> 'next_status', 'DRAFT');
    v_draft_save BOOLEAN := COALESCE((p_payload ->> 'draft_save')::boolean, FALSE);
    v_updated public.partner_applications%ROWTYPE;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    UPDATE public.partner_applications
    SET registration_type = v_reg_type,
        full_name = COALESCE(p_payload ->> 'full_name', ''),
        date_of_birth = COALESCE(p_payload ->> 'date_of_birth', ''),
        gender = COALESCE(p_payload ->> 'gender', ''),
        father_or_spouse_name = COALESCE(p_payload ->> 'father_or_spouse_name', ''),
        legal_business_name = COALESCE(p_payload ->> 'legal_business_name', ''),
        business_type = COALESCE(p_payload ->> 'business_type', ''),
        authorized_representative = COALESCE(p_payload ->> 'authorized_representative', ''),
        business_registration_number = v_bus_reg,
        gstin = v_gstin,
        email = COALESCE(NULLIF(v_email, ''), email),
        phone = COALESCE(NULLIF(v_phone, ''), phone),
        email_verified = v_email_ver,
        phone_verified = v_phone_ver,
        address = COALESCE(p_payload ->> 'address', ''),
        country = COALESCE(NULLIF(p_payload ->> 'country', ''), 'India'),
        state = COALESCE(p_payload ->> 'state', ''),
        district = COALESCE(p_payload ->> 'district', ''),
        city = COALESCE(p_payload ->> 'city', ''),
        pincode = COALESCE(p_payload ->> 'pincode', ''),
        pan_masked = COALESCE(NULLIF(v_pan_masked, ''), pan_masked),
        aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4),
        declarations_accepted = COALESCE((p_payload ->> 'declarations_accepted')::boolean, FALSE),
        terms_accepted = COALESCE((p_payload ->> 'terms_accepted')::boolean, FALSE),
        consent_timestamp = CASE WHEN v_consent_ok THEN COALESCE(consent_timestamp, NOW()) ELSE consent_timestamp END,
        current_step = GREATEST(COALESCE(current_step, 1), v_target_step),
        updated_at = NOW()
    WHERE id = p_app_id
    RETURNING * INTO v_updated;

    IF v_pan_masked <> '' OR v_adh_last4 <> '' OR v_gstin <> '' THEN
        INSERT INTO public.partner_kyc_records (
            application_id, registration_type, pan_masked, pan_hash, pan_verified,
            aadhaar_last4, aadhaar_hash, aadhaar_token_ref, aadhaar_verified,
            gstin, gst_verified, business_reg_number, verification_status
        ) VALUES (
            p_app_id, v_reg_type, v_pan_masked, v_pan_hash, (v_pan_masked <> ''),
            v_adh_last4, COALESCE(NULLIF(v_adh_hash, ''), ''), v_adh_tok, (v_adh_last4 <> ''),
            v_gstin, (v_gstin <> ''), v_bus_reg, CASE WHEN v_kyc_ok THEN 'under_review' ELSE 'pending' END
        )
        ON CONFLICT (application_id) DO UPDATE SET
            registration_type = EXCLUDED.registration_type,
            pan_masked = COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked),
            pan_hash = COALESCE(NULLIF(EXCLUDED.pan_hash, ''), public.partner_kyc_records.pan_hash),
            pan_verified = (COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked) <> ''),
            aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.aadhaar_last4, ''), public.partner_kyc_records.aadhaar_last4),
            aadhaar_hash = COALESCE(NULLIF(EXCLUDED.aadhaar_hash, ''), public.partner_kyc_records.aadhaar_hash),
            gstin = EXCLUDED.gstin,
            gst_verified = EXCLUDED.gst_verified,
            business_reg_number = EXCLUDED.business_reg_number,
            verification_status = CASE WHEN v_kyc_ok THEN 'under_review' ELSE public.partner_kyc_records.verification_status END,
            updated_at = NOW();
    END IF;

    IF v_curr.status IN ('DRAFT', 'EMAIL_VERIFICATION_PENDING', 'PHONE_VERIFICATION_PENDING', 'KYC_PENDING', 'KYC_DOCUMENTS_REQUIRED', 'KYC_REJECTED')
       AND v_next_status <> v_curr.status THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id,
            v_next_status,
            NULL,
            COALESCE(NULLIF(v_email, ''), NULLIF(v_curr.email, ''), 'applicant'),
            'applicant',
            CASE WHEN v_draft_save THEN 'Partial onboarding draft saved.' ELSE 'Personal/Business and tokenized KYC details saved.' END,
            TRUE,
            '{}'::jsonb,
            '{}'::jsonb
        );
        SELECT * INTO v_updated FROM public.partner_applications WHERE id = p_app_id;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'application', to_jsonb(v_updated) || jsonb_build_object(
            'id', v_updated.id::text,
            'id_str', v_updated.id::text,
            'zone_id', v_updated.zone_id::text,
            'plan_id', v_updated.plan_id::text,
            'partner_id', v_updated.partner_id::text
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_otp_send(
    p_app_id UUID,
    p_channel TEXT,
    p_target_value TEXT,
    p_otp_hash TEXT,
    p_is_resume BOOLEAN DEFAULT FALSE,
    p_cooldown_sec INTEGER DEFAULT 25
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_last TIMESTAMPTZ;
    v_elapsed NUMERIC;
    v_clean_target TEXT := BTRIM(COALESCE(p_target_value, ''));
BEGIN
    SELECT created_at INTO v_last
    FROM public.partner_onboarding_otps
    WHERE application_id = p_app_id
      AND channel = p_channel
      AND (
          (COALESCE(p_is_resume, FALSE) AND target_value LIKE 'resume:%')
          OR (NOT COALESCE(p_is_resume, FALSE) AND COALESCE(target_value, '') NOT LIKE 'resume:%')
      )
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

    UPDATE public.partner_onboarding_otps
    SET status = CASE WHEN COALESCE(p_is_resume, FALSE) THEN 'locked' ELSE 'expired' END
    WHERE application_id = p_app_id
      AND channel = p_channel
      AND status = 'pending'
      AND (
          (COALESCE(p_is_resume, FALSE) AND target_value LIKE 'resume:%')
          OR (NOT COALESCE(p_is_resume, FALSE) AND COALESCE(target_value, '') NOT LIKE 'resume:%')
      );

    INSERT INTO public.partner_onboarding_otps (
        application_id, channel, target_value, otp_hash, expires_at, attempts, max_attempts, status
    ) VALUES (
        p_app_id, p_channel,
        CASE WHEN COALESCE(p_is_resume, FALSE) THEN 'resume:' || LOWER(v_clean_target) ELSE v_clean_target END,
        p_otp_hash, NOW() + INTERVAL '10 minutes', 0, 5, 'pending'
    );

    IF NOT COALESCE(p_is_resume, FALSE) THEN
        IF p_channel = 'email' THEN
            UPDATE public.partner_applications SET email = LOWER(v_clean_target), updated_at = NOW() WHERE id = p_app_id;
        ELSE
            UPDATE public.partner_applications SET phone = v_clean_target, updated_at = NOW() WHERE id = p_app_id;
        END IF;
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_otp_verify(
    p_app_id UUID,
    p_channel TEXT,
    p_otp_hash TEXT,
    p_is_resume BOOLEAN DEFAULT FALSE,
    p_new_resume_token_hash TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_otp public.partner_onboarding_otps%ROWTYPE;
    v_app public.partner_applications%ROWTYPE;
    v_next_att INTEGER;
    v_new_stat TEXT;
    v_kyc_ready BOOLEAN := FALSE;
    v_next_app_stat TEXT;
BEGIN
    SELECT * INTO v_otp
    FROM public.partner_onboarding_otps
    WHERE application_id = p_app_id
      AND channel = p_channel
      AND status = 'pending'
      AND (
          (COALESCE(p_is_resume, FALSE) AND target_value LIKE 'resume:%')
          OR (NOT COALESCE(p_is_resume, FALSE) AND COALESCE(target_value, '') NOT LIKE 'resume:%')
      )
    ORDER BY created_at DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 400,
            'error', CASE WHEN COALESCE(p_is_resume, FALSE)
                          THEN 'No active Resume OTP challenge found. Request a new OTP.'
                          ELSE 'No active OTP challenge found. Please request a new OTP.' END
        );
    END IF;

    IF v_otp.expires_at < NOW() THEN
        UPDATE public.partner_onboarding_otps SET status = 'expired' WHERE id = v_otp.id;
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'OTP has expired. Request a new one.');
    END IF;

    IF v_otp.otp_hash <> p_otp_hash THEN
        v_next_att := COALESCE(v_otp.attempts, 0) + 1;
        v_new_stat := CASE WHEN v_next_att >= GREATEST(COALESCE(v_otp.max_attempts, 5), 1) THEN 'locked' ELSE 'pending' END;
        UPDATE public.partner_onboarding_otps SET attempts = v_next_att, status = v_new_stat WHERE id = v_otp.id;
        IF v_new_stat = 'locked' THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 429, 'error', 'Maximum OTP attempts exceeded. Please request a fresh OTP.');
        END IF;
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 400,
            'error', format('Invalid OTP code. %s attempts remaining.', GREATEST(COALESCE(v_otp.max_attempts, 5) - v_next_att, 0))
        );
    END IF;

    UPDATE public.partner_onboarding_otps SET status = 'verified', verified_at = NOW() WHERE id = v_otp.id;

    IF COALESCE(p_is_resume, FALSE) THEN
        UPDATE public.partner_applications
        SET resume_token_hash = COALESCE(NULLIF(p_new_resume_token_hash, ''), resume_token_hash),
            email_verified = TRUE,
            updated_at = NOW()
        WHERE id = p_app_id
        RETURNING * INTO v_app;
        RETURN jsonb_build_object('success', TRUE, 'email_verified', v_app.email_verified, 'phone_verified', v_app.phone_verified);
    END IF;

    UPDATE public.partner_applications
    SET email_verified = CASE WHEN p_channel = 'email' THEN TRUE ELSE email_verified END,
        phone_verified = CASE WHEN p_channel = 'mobile' THEN TRUE ELSE phone_verified END,
        updated_at = NOW()
    WHERE id = p_app_id
    RETURNING * INTO v_app;

    v_kyc_ready := EXISTS(SELECT 1 FROM public.partner_kyc_records WHERE application_id = p_app_id)
                   OR (BTRIM(COALESCE(v_app.pan_masked, '')) <> '');

    IF v_app.email_verified AND v_kyc_ready THEN
        UPDATE public.partner_applications
        SET current_step = GREATEST(COALESCE(current_step, 1), 2), updated_at = NOW()
        WHERE id = p_app_id
        RETURNING * INTO v_app;
    END IF;

    IF v_app.status IN ('DRAFT', 'EMAIL_VERIFICATION_PENDING', 'PHONE_VERIFICATION_PENDING') THEN
        v_next_app_stat := CASE
            WHEN v_app.email_verified THEN CASE WHEN v_kyc_ready THEN 'FINANCIAL_DETAILS_PENDING' ELSE 'KYC_PENDING' END
            ELSE 'EMAIL_VERIFICATION_PENDING'
        END;
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, v_next_app_stat, NULL,
            COALESCE(NULLIF(v_app.email, ''), 'applicant'), 'applicant',
            initcap(p_channel) || ' OTP verified.', TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'channel', p_channel,
        'verified', TRUE,
        'email_verified', v_app.email_verified,
        'phone_verified', v_app.phone_verified
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_document_record(
    p_app_id UUID,
    p_doc_type TEXT,
    p_file_name TEXT,
    p_mime_type TEXT,
    p_file_size_bytes BIGINT,
    p_storage_bucket TEXT,
    p_storage_path TEXT,
    p_actor_email TEXT DEFAULT 'applicant'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app public.partner_applications%ROWTYPE;
    v_doc RECORD;
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    INSERT INTO public.partner_documents (
        application_id, document_type, file_name, mime_type, file_size_bytes, storage_bucket, storage_path, review_status
    ) VALUES (
        p_app_id, p_doc_type, p_file_name, p_mime_type, p_file_size_bytes, p_storage_bucket, p_storage_path, 'pending'
    )
    RETURNING id::text AS id, document_type, file_name, mime_type, file_size_bytes, review_status, created_at
    INTO v_doc;

    IF v_app.status = 'LOAN_DOCUMENTS_REQUIRED' THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, 'LOAN_UNDER_REVIEW', NULL, COALESCE(NULLIF(p_actor_email, ''), 'applicant'),
            'applicant', 'Applicant uploaded requested document: ' || p_file_name, TRUE, '{}'::jsonb, '{}'::jsonb
        );
        UPDATE public.partner_loan_applications SET status = 'UNDER_REVIEW', updated_at = NOW() WHERE application_id = p_app_id;
    ELSIF v_app.status IN ('KYC_REJECTED', 'KYC_DOCUMENTS_REQUIRED') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, 'KYC_UNDER_REVIEW', NULL, COALESCE(NULLIF(p_actor_email, ''), 'applicant'),
            'applicant', 'Applicant uploaded updated KYC document: ' || p_file_name, TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'id', v_doc.id,
            'document_type', v_doc.document_type,
            'file_name', v_doc.file_name,
            'mime_type', v_doc.mime_type,
            'file_size_bytes', v_doc.file_size_bytes,
            'review_status', v_doc.review_status,
            'created_at', v_doc.created_at
        )
    );
END;
$$;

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
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    UPDATE public.partner_applications
    SET earning_type = COALESCE(p_payload ->> 'earning_type', ''),
        annual_income_range = COALESCE(p_payload ->> 'annual_income_range', ''),
        annual_turnover_range = COALESCE(p_payload ->> 'annual_turnover_range', ''),
        business_category = COALESCE(p_payload ->> 'business_category', ''),
        business_experience = COALESCE(p_payload ->> 'business_experience', ''),
        investment_budget = COALESCE(p_payload ->> 'investment_budget', ''),
        funding_type = v_funding,
        current_step = GREATEST(COALESCE(current_step, 1), 3),
        updated_at = NOW()
    WHERE id = p_app_id;

    IF v_curr.status IN ('KYC_PENDING', 'FINANCIAL_DETAILS_PENDING', 'EMAIL_VERIFICATION_PENDING', 'PHONE_VERIFICATION_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, 'ZONE_SELECTION_PENDING', NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            format('Financial profile saved (%s).', v_funding), TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', jsonb_build_object('application_id', p_app_id::text, 'funding_type', v_funding, 'current_step', 3));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_list_public_zones(
    p_zone_type TEXT DEFAULT NULL,
    p_country TEXT DEFAULT NULL,
    p_state TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT id::text AS id, zone_code, zone_name, zone_type, country, state, district, city, pincode,
               coverage_radius_km, is_exclusive, availability_status, zone_surcharge::float8 AS zone_surcharge, restrictions
        FROM public.partner_zones
        WHERE is_active = TRUE
          AND (NULLIF(LOWER(BTRIM(COALESCE(p_zone_type, ''))), '') IS NULL OR LOWER(BTRIM(p_zone_type)) = 'all' OR zone_type = LOWER(BTRIM(p_zone_type)))
          AND (NULLIF(BTRIM(COALESCE(p_country, '')), '') IS NULL OR LOWER(country) = LOWER(BTRIM(p_country)))
          AND (NULLIF(BTRIM(COALESCE(p_state, '')), '') IS NULL OR LOWER(state) = LOWER(BTRIM(p_state)))
        ORDER BY zone_type, country, state, zone_name
    ) q;
$$;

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
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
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

    IF v_curr.status IN ('ZONE_SELECTION_PENDING', 'FINANCIAL_DETAILS_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, 'PLAN_SELECTION_PENDING', NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            'Territory preference saved: ' || COALESCE(p_payload ->> 'zone_summary', ''), TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_list_public_plans()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT id::text AS id, code, name, description, program_code, plan_tier,
               COALESCE(NULLIF(one_time_fee, 0), annual_fee)::float8 AS one_time_fee,
               monthly_fee::float8 AS monthly_fee, annual_fee::float8 AS annual_fee, tax_rate_pct::float8 AS tax_rate_pct,
               default_revenue_share_pct::float8 AS revenue_share_pct,
               max_institutes, max_students, supports_dedicated_zone, exclusive_zone_eligible,
               support_level, training_entitlement, product_access, benefits, features,
               limits_json, version_number, is_recommended
        FROM public.partner_plans
        WHERE is_active = TRUE AND COALESCE(program_code, 'edushamiit') = 'edushamiit'
        ORDER BY sort_order ASC, one_time_fee ASC
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_plan_select(
    p_app_id UUID,
    p_pricing JSONB,
    p_target_status TEXT,
    p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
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
        current_step = GREATEST(COALESCE(current_step, 1), 4),
        updated_at = NOW()
    WHERE id = p_app_id;

    IF v_curr.status IN ('ZONE_SELECTION_PENDING', 'PLAN_SELECTION_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, p_target_status, NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            p_reason, TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_initiate(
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
    v_pay RECORD;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    INSERT INTO public.partner_payments (
        transaction_ref, application_id, plan_code, base_amount, zone_surcharge,
        tax_amount, discount_amount, total_amount, payment_method, gateway_name, gateway_provider,
        gateway_order_id, gateway_session_id, gateway_virtual_account_id, virtual_account_json,
        upi_qr_data, idempotency_key, status
    ) VALUES (
        p_payload ->> 'transaction_ref',
        p_app_id,
        COALESCE(p_payload ->> 'plan_code', ''),
        COALESCE((p_payload ->> 'base_amount')::numeric, 0),
        COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0),
        COALESCE((p_payload ->> 'tax_amount')::numeric, 0),
        COALESCE((p_payload ->> 'discount_amount')::numeric, 0),
        COALESCE((p_payload ->> 'total_amount')::numeric, 0),
        COALESCE(p_payload ->> 'payment_method', 'upi'),
        COALESCE(p_payload ->> 'gateway_name', 'upi_direct'),
        COALESCE(p_payload ->> 'gateway_provider', 'UPI_DIRECT'),
        p_payload ->> 'gateway_order_id',
        NULLIF(p_payload ->> 'gateway_session_id', ''),
        NULLIF(p_payload ->> 'gateway_virtual_account_id', ''),
        COALESCE(p_payload -> 'virtual_account_json', '{}'::jsonb),
        p_payload ->> 'upi_qr_data',
        p_payload ->> 'idempotency_key',
        'pending'
    )
    RETURNING id::text AS id, transaction_ref, total_amount::float8 AS total_amount,
              payment_method, gateway_name, gateway_provider, gateway_order_id,
              gateway_session_id, gateway_virtual_account_id, virtual_account_json,
              upi_qr_data, status, created_at
    INTO v_pay;

    IF v_curr.status IN ('PLAN_SELECTION_PENDING', 'PAYMENT_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            p_app_id, 'PAYMENT_VERIFICATION_PENDING', NULL,
            COALESCE(NULLIF(v_curr.email, ''), 'applicant'), 'applicant',
            format('Payment order %s initiated (%s / %s).', p_payload ->> 'transaction_ref', UPPER(COALESCE(p_payload ->> 'payment_method', 'upi')), COALESCE(p_payload ->> 'gateway_provider', 'UPI_DIRECT')),
            TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'payment', jsonb_build_object(
            'id', v_pay.id,
            'transaction_ref', v_pay.transaction_ref,
            'total_amount', v_pay.total_amount,
            'payment_method', v_pay.payment_method,
            'gateway_name', v_pay.gateway_name,
            'gateway_provider', v_pay.gateway_provider,
            'gateway_order_id', v_pay.gateway_order_id,
            'gateway_session_id', v_pay.gateway_session_id,
            'gateway_virtual_account_id', v_pay.gateway_virtual_account_id,
            'virtual_account_json', v_pay.virtual_account_json,
            'upi_qr_data', v_pay.upi_qr_data,
            'status', v_pay.status,
            'created_at', v_pay.created_at
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_finalize(
    p_payment_id UUID,
    p_gateway_payment_id TEXT,
    p_sig_verified BOOLEAN,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_pay public.partner_payments%ROWTYPE;
    v_app JSONB;
    v_act JSONB;
    v_inv_id UUID;
    v_partner_id UUID;
BEGIN
    SELECT * INTO v_pay FROM public.partner_payments WHERE id = p_payment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Payment record not found');
    END IF;

    IF v_pay.status = 'successful' AND v_pay.partner_id IS NOT NULL THEN
        SELECT public.fn_activate_partner_from_application(v_pay.application_id, p_actor_id) INTO v_act;
        RETURN jsonb_build_object('success', TRUE, 'payment_status', 'successful', 'activation', v_act, 'idempotent', TRUE);
    END IF;

    UPDATE public.partner_payments
    SET status = 'successful',
        gateway_payment_id = COALESCE(NULLIF(p_gateway_payment_id, ''), gateway_payment_id),
        gateway_signature_verified = COALESCE(p_sig_verified, FALSE),
        paid_at = COALESCE(paid_at, NOW()),
        reconciled_at = NOW(),
        reconciled_by = p_actor_id,
        updated_at = NOW()
    WHERE id = p_payment_id;

    UPDATE public.partner_applications
    SET status = CASE WHEN status = 'ACTIVE' THEN status ELSE 'PARTNER_ACTIVATION_PENDING' END,
        submitted_at = COALESCE(submitted_at, NOW()),
        updated_at = NOW()
    WHERE id = v_pay.application_id;

    SELECT public.fn_activate_partner_from_application(v_pay.application_id, p_actor_id) INTO v_act;
    IF NOT COALESCE((v_act ->> 'success')::boolean, FALSE) THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', COALESCE(v_act ->> 'error', 'Activation failed'));
    END IF;

    v_partner_id := (v_act ->> 'partner_id')::uuid;

    INSERT INTO public.partner_invoices (
        invoice_number, partner_id, amount, tax_amount, total_amount, status, paid_at, payment_reference, line_items
    ) VALUES (
        'INV-' || v_pay.transaction_ref,
        v_partner_id,
        v_pay.base_amount + COALESCE(v_pay.zone_surcharge, 0),
        v_pay.tax_amount,
        v_pay.total_amount,
        'paid',
        NOW(),
        COALESCE(NULLIF(p_gateway_payment_id, ''), v_pay.transaction_ref),
        jsonb_build_array(jsonb_build_object('plan_code', v_pay.plan_code, 'total_inr', v_pay.total_amount::float8))
    )
    ON CONFLICT (invoice_number) DO NOTHING
    RETURNING id INTO v_inv_id;

    IF v_inv_id IS NOT NULL THEN
        UPDATE public.partner_payments SET invoice_id = v_inv_id WHERE id = p_payment_id;
    END IF;

    SELECT to_jsonb(a) || jsonb_build_object('id', a.id::text, 'id_str', a.id::text)
    INTO v_app
    FROM public.partner_applications a
    WHERE a.id = v_pay.application_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'payment_status', 'successful',
        'activation', v_act,
        'application', v_app,
        'idempotent', FALSE
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_find_for_verify(
    p_payment_id UUID,
    p_app_id UUID
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', id::text,
        'application_id', application_id::text,
        'partner_id', partner_id::text,
        'transaction_ref', transaction_ref,
        'plan_code', plan_code,
        'base_amount', base_amount::float8,
        'zone_surcharge', zone_surcharge::float8,
        'tax_amount', tax_amount::float8,
        'total_amount', total_amount::float8,
        'gateway_name', gateway_name,
        'gateway_provider', gateway_provider,
        'gateway_order_id', gateway_order_id,
        'gateway_session_id', gateway_session_id,
        'status', status
    )
    FROM public.partner_payments
    WHERE id = p_payment_id AND application_id = p_app_id
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_find_for_webhook(
    p_gateway_va_id TEXT DEFAULT NULL,
    p_gateway_order_id TEXT DEFAULT NULL,
    p_gateway_session_id TEXT DEFAULT NULL,
    p_transaction_ref TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'id', id::text,
        'application_id', application_id::text,
        'partner_id', partner_id::text,
        'transaction_ref', transaction_ref,
        'plan_code', plan_code,
        'base_amount', base_amount::float8,
        'zone_surcharge', zone_surcharge::float8,
        'tax_amount', tax_amount::float8,
        'total_amount', total_amount::float8,
        'status', status
    )
    FROM public.partner_payments
    WHERE (NULLIF(p_gateway_va_id, '') IS NOT NULL AND gateway_virtual_account_id = p_gateway_va_id)
       OR (NULLIF(p_gateway_order_id, '') IS NOT NULL AND gateway_order_id = p_gateway_order_id)
       OR (NULLIF(p_gateway_session_id, '') IS NOT NULL AND gateway_session_id = p_gateway_session_id)
       OR (NULLIF(p_transaction_ref, '') IS NOT NULL AND transaction_ref = p_transaction_ref)
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_record_event(
    p_payment_id UUID,
    p_event_id TEXT,
    p_event_type TEXT,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_dup BOOLEAN := FALSE;
BEGIN
    IF NULLIF(BTRIM(COALESCE(p_event_id, '')), '') IS NOT NULL THEN
        SELECT EXISTS(SELECT 1 FROM public.partner_payment_events WHERE event_id = BTRIM(p_event_id)) INTO v_dup;
        IF v_dup THEN
            RETURN jsonb_build_object('duplicate', TRUE);
        END IF;
    END IF;

    INSERT INTO public.partner_payment_events (payment_id, event_id, event_type, signature_valid, payload)
    VALUES (p_payment_id, NULLIF(BTRIM(COALESCE(p_event_id, '')), ''), p_event_type, TRUE, COALESCE(p_payload, '{}'::jsonb))
    ON CONFLICT DO NOTHING;

    RETURN jsonb_build_object('duplicate', FALSE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_record_utr(
    p_payment_id UUID,
    p_utr TEXT
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    UPDATE public.partner_payments
    SET gateway_payment_id = p_utr,
        status = 'pending',
        raw_metadata = jsonb_set(COALESCE(raw_metadata, '{}'::jsonb), '{upi_reference}', to_jsonb(p_utr::text)),
        updated_at = NOW()
    WHERE id = p_payment_id;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_payment_mark_failed(
    p_payment_id UUID,
    p_reason TEXT
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    UPDATE public.partner_payments
    SET status = 'failed', failure_reason = p_reason, updated_at = NOW()
    WHERE id = p_payment_id;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_loan_submit(
    p_app_id UUID,
    p_loan_ref TEXT,
    p_applicant_name TEXT,
    p_reg_type TEXT,
    p_earning_type TEXT,
    p_income_or_turn TEXT,
    p_budget TEXT,
    p_financing_amt NUMERIC,
    p_plan_code TEXT,
    p_zone_summary TEXT,
    p_actor_email TEXT DEFAULT 'applicant'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_existing RECORD;
    v_loan RECORD;
BEGIN
    SELECT id::text AS id, loan_reference, status, submitted_at
    INTO v_existing
    FROM public.partner_loan_applications
    WHERE application_id = p_app_id;

    IF FOUND THEN
        RETURN jsonb_build_object('success', TRUE, 'idempotent', TRUE, 'data', row_to_json(v_existing));
    END IF;

    INSERT INTO public.partner_loan_applications (
        loan_reference, application_id, applicant_name, registration_type,
        earning_type, annual_income_or_turnover, investment_budget,
        requested_financing_amount, plan_code, zone_summary, status
    ) VALUES (
        p_loan_ref, p_app_id, p_applicant_name, p_reg_type,
        p_earning_type, p_income_or_turn, p_budget,
        p_financing_amt, p_plan_code, p_zone_summary, 'SUBMITTED'
    )
    RETURNING id::text AS id, loan_reference, status, submitted_at
    INTO v_loan;

    PERFORM public.fn_partner_transition_app_status(
        p_app_id, 'LOAN_SUBMITTED', NULL, COALESCE(NULLIF(p_actor_email, ''), 'applicant'),
        'applicant', format('Loan application %s submitted for Finance review.', p_loan_ref),
        TRUE, jsonb_build_object('current_step', 5, 'submitted_at', NOW()), '{}'::jsonb
    );

    RETURN jsonb_build_object('success', TRUE, 'idempotent', FALSE, 'data', row_to_json(v_loan));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_tracking_lookup(p_lookup_ref TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_clean TEXT := BTRIM(COALESCE(p_lookup_ref, ''));
    v_app_id UUID;
    v_bundle JSONB;
BEGIN
    SELECT a.id INTO v_app_id
    FROM public.partner_applications a
    LEFT JOIN public.partner_loan_applications l ON l.application_id = a.id
    WHERE a.deleted_at IS NULL
      AND (
          UPPER(a.application_code) = UPPER(v_clean)
          OR UPPER(COALESCE(l.loan_reference, '')) = UPPER(v_clean)
          OR a.id::text = v_clean
      )
    LIMIT 1;

    IF v_app_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', format('No partner application found matching ''%s''', v_clean));
    END IF;

    SELECT public.fn_partner_app_get_bundle(v_app_id, FALSE) INTO v_bundle;
    RETURN v_bundle;
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Admin Partner Hub Stored Procedures (/api/v1/admin/partners/*)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_dashboard()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'kpis', (
            SELECT jsonb_build_object(
                'total_partners', (SELECT COUNT(*) FROM public.master_partners WHERE deleted_at IS NULL),
                'active_partners', (SELECT COUNT(*) FROM public.master_partners WHERE deleted_at IS NULL AND status = 'active'),
                'suspended_partners', (SELECT COUNT(*) FROM public.master_partners WHERE deleted_at IS NULL AND status = 'suspended'),
                'pending_applications', COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('DRAFT','EMAIL_VERIFICATION_PENDING','PHONE_VERIFICATION_PENDING','KYC_PENDING','KYC_DOCUMENTS_REQUIRED','FINANCIAL_DETAILS_PENDING','ZONE_SELECTION_PENDING','PLAN_SELECTION_PENDING')),
                'under_kyc_verification', COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('KYC_PENDING','KYC_UNDER_REVIEW','KYC_DOCUMENTS_REQUIRED')),
                'pending_loan_applications', COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('LOAN_SUBMITTED','LOAN_UNDER_REVIEW','LOAN_DOCUMENTS_REQUIRED')),
                'approved_loans', COUNT(*) FILTER (WHERE deleted_at IS NULL AND status = 'LOAN_APPROVED'),
                'rejected_applications', COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('KYC_REJECTED','LOAN_REJECTED','CANCELLED')),
                'pending_payments', COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('PAYMENT_PENDING','PAYMENT_VERIFICATION_PENDING')),
                'total_partner_revenue', (SELECT COALESCE(SUM(total_amount), 0)::float8 FROM public.partner_payments WHERE status = 'successful'),
                'zones_assigned', (SELECT COUNT(*) FROM public.partner_zones WHERE is_active = TRUE AND availability_status = 'assigned'),
                'total_zones', (SELECT COUNT(*) FROM public.partner_zones WHERE is_active = TRUE),
                'provisioning_failures', (SELECT COUNT(*) FROM public.partner_provisioning_outbox WHERE status IN ('failed', 'dead_letter'))
            )
            FROM public.partner_applications
        ),
        'plan_distribution', (
            SELECT COALESCE(jsonb_agg(row_to_json(pd)), '[]'::jsonb)
            FROM (
                SELECT COALESCE(NULLIF(plan_code, ''), 'unselected') AS plan_code,
                       COUNT(*)::int AS count,
                       COALESCE(SUM(total_payable), 0)::float8 AS pipeline_value
                FROM public.partner_applications
                WHERE deleted_at IS NULL
                GROUP BY COALESCE(NULLIF(plan_code, ''), 'unselected')
                ORDER BY count DESC
            ) pd
        ),
        'geographic_distribution', (
            SELECT COALESCE(jsonb_agg(row_to_json(gd)), '[]'::jsonb)
            FROM (
                SELECT COALESCE(NULLIF(zone_state, ''), NULLIF(zone_country, ''), 'Unassigned') AS region,
                       COUNT(*)::int AS count
                FROM public.partner_applications
                WHERE deleted_at IS NULL
                GROUP BY COALESCE(NULLIF(zone_state, ''), NULLIF(zone_country, ''), 'Unassigned')
                ORDER BY count DESC
                LIMIT 10
            ) gd
        ),
        'trends', (
            SELECT COALESCE(jsonb_agg(row_to_json(tr)), '[]'::jsonb)
            FROM (
                SELECT to_char(d::date, 'DD Mon') AS day,
                       (SELECT COUNT(*) FROM public.partner_applications a WHERE a.deleted_at IS NULL AND a.created_at::date = d::date)::int AS applications,
                       (SELECT COUNT(*) FROM public.partner_applications a WHERE a.deleted_at IS NULL AND a.activated_at::date = d::date)::int AS activations,
                       (SELECT COALESCE(SUM(p.total_amount), 0)::float8 FROM public.partner_payments p WHERE p.status = 'successful' AND p.paid_at::date = d::date) AS revenue
                FROM generate_series(CURRENT_DATE - INTERVAL '13 days', CURRENT_DATE, INTERVAL '1 day') d
                ORDER BY d ASC
            ) tr
        )
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_list_applications(
    p_search TEXT DEFAULT NULL,
    p_reg_type TEXT DEFAULT NULL,
    p_funding_type TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 25
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_col TEXT := CASE WHEN p_sort_by IN ('created_at','application_code','status','total_payable','registration_type','funding_type') THEN p_sort_by ELSE 'created_at' END;
    v_dir TEXT := CASE WHEN UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_off INTEGER := GREATEST((COALESCE(p_page, 1) - 1) * LEAST(GREATEST(COALESCE(p_page_size, 25), 1), 200), 0);
    v_lim INTEGER := LEAST(GREATEST(COALESCE(p_page_size, 25), 1), 200);
    v_reg TEXT := NULLIF(LOWER(BTRIM(COALESCE(p_reg_type, ''))), '');
    v_fund TEXT := NULLIF(LOWER(BTRIM(COALESCE(p_funding_type, ''))), '');
    v_stat TEXT := NULLIF(UPPER(BTRIM(COALESCE(p_status, ''))), '');
    v_like TEXT := CASE WHEN NULLIF(BTRIM(COALESCE(p_search, '')), '') IS NOT NULL THEN '%' || BTRIM(p_search) || '%' ELSE NULL END;
    v_total INTEGER := 0;
    v_items JSONB := '[]'::jsonb;
BEGIN
    SELECT COUNT(*)::int INTO v_total
    FROM public.partner_applications a
    WHERE a.deleted_at IS NULL
      AND (v_reg IS NULL OR v_reg = 'all' OR a.registration_type = v_reg)
      AND (v_fund IS NULL OR v_fund = 'all' OR a.funding_type = v_fund)
      AND (v_stat IS NULL OR v_stat = 'ALL' OR (
          CASE v_stat
              WHEN 'PENDING' THEN a.status IN ('DRAFT','EMAIL_VERIFICATION_PENDING','PHONE_VERIFICATION_PENDING','KYC_PENDING','KYC_DOCUMENTS_REQUIRED','FINANCIAL_DETAILS_PENDING','ZONE_SELECTION_PENDING','PLAN_SELECTION_PENDING','PAYMENT_PENDING','PAYMENT_VERIFICATION_PENDING','LOAN_SUBMITTED','PARTNER_ACTIVATION_PENDING')
              WHEN 'UNDER_REVIEW' THEN a.status IN ('KYC_UNDER_REVIEW','LOAN_UNDER_REVIEW','LOAN_DOCUMENTS_REQUIRED','KYC_DOCUMENTS_REQUIRED')
              WHEN 'APPROVED' THEN a.status IN ('LOAN_APPROVED','ACTIVE')
              WHEN 'REJECTED' THEN a.status IN ('KYC_REJECTED','LOAN_REJECTED')
              WHEN 'INCOMPLETE' THEN a.status IN ('DRAFT','EMAIL_VERIFICATION_PENDING','PHONE_VERIFICATION_PENDING')
              ELSE a.status = v_stat
          END
      ))
      AND (v_like IS NULL OR a.application_code ILIKE v_like OR a.full_name ILIKE v_like OR a.legal_business_name ILIKE v_like OR a.email ILIKE v_like OR a.zone_summary ILIKE v_like);

    EXECUTE format(
        $q$
        SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
        FROM (
            SELECT a.id::text AS id, a.application_code, a.registration_type,
                   COALESCE(NULLIF(a.legal_business_name, ''), NULLIF(a.full_name, ''), 'Unnamed Applicant') AS applicant_name,
                   a.email, a.phone, a.funding_type, a.plan_code, a.zone_summary,
                   a.status, a.kyc_status, a.total_payable::float8 AS total_payable,
                   a.assigned_reviewer_id::text AS assigned_reviewer_id, a.partner_id::text AS partner_id, a.partner_code,
                   a.submitted_at, a.created_at, a.updated_at
            FROM public.partner_applications a
            WHERE a.deleted_at IS NULL
              AND ($1 IS NULL OR $1 = 'all' OR a.registration_type = $1)
              AND ($2 IS NULL OR $2 = 'all' OR a.funding_type = $2)
              AND ($3 IS NULL OR $3 = 'ALL' OR (
                  CASE $3
                      WHEN 'PENDING' THEN a.status IN ('DRAFT','EMAIL_VERIFICATION_PENDING','PHONE_VERIFICATION_PENDING','KYC_PENDING','KYC_DOCUMENTS_REQUIRED','FINANCIAL_DETAILS_PENDING','ZONE_SELECTION_PENDING','PLAN_SELECTION_PENDING','PAYMENT_PENDING','PAYMENT_VERIFICATION_PENDING','LOAN_SUBMITTED','PARTNER_ACTIVATION_PENDING')
                      WHEN 'UNDER_REVIEW' THEN a.status IN ('KYC_UNDER_REVIEW','LOAN_UNDER_REVIEW','LOAN_DOCUMENTS_REQUIRED','KYC_DOCUMENTS_REQUIRED')
                      WHEN 'APPROVED' THEN a.status IN ('LOAN_APPROVED','ACTIVE')
                      WHEN 'REJECTED' THEN a.status IN ('KYC_REJECTED','LOAN_REJECTED')
                      WHEN 'INCOMPLETE' THEN a.status IN ('DRAFT','EMAIL_VERIFICATION_PENDING','PHONE_VERIFICATION_PENDING')
                      ELSE a.status = $3
                  END
              ))
              AND ($4 IS NULL OR a.application_code ILIKE $4 OR a.full_name ILIKE $4 OR a.legal_business_name ILIKE $4 OR a.email ILIKE $4 OR a.zone_summary ILIKE $4)
            ORDER BY a.%I %s
            LIMIT $5 OFFSET $6
        ) t
        $q$,
        v_col, v_dir
    )
    INTO v_items
    USING v_reg, v_fund, v_stat, v_like, v_lim, v_off;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', COALESCE(p_page, 1),
        'page_size', v_lim
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_review_application(
    p_app_id UUID,
    p_action TEXT,
    p_actor_id UUID,
    p_actor_email TEXT,
    p_reviewer_id UUID DEFAULT NULL,
    p_public_comment TEXT DEFAULT '',
    p_internal_notes TEXT DEFAULT '',
    p_missing_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_curr public.partner_applications%ROWTYPE;
    v_act TEXT := LOWER(BTRIM(COALESCE(p_action, '')));
    v_target TEXT;
    v_reason TEXT;
    v_tr JSONB;
BEGIN
    SELECT * INTO v_curr FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    IF v_act = 'assign_reviewer' THEN
        IF p_reviewer_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid reviewer_id required');
        END IF;
        UPDATE public.partner_applications SET assigned_reviewer_id = p_reviewer_id, updated_at = NOW() WHERE id = p_app_id;
        RETURN jsonb_build_object('success', TRUE, 'application_id', p_app_id::text, 'status', v_curr.status, 'reason', format('Assigned reviewer %s', p_reviewer_id::text));
    ELSIF v_act = 'request_info' THEN
        v_target := CASE WHEN POSITION('LOAN' IN v_curr.status) > 0 THEN 'LOAN_DOCUMENTS_REQUIRED' ELSE 'KYC_DOCUMENTS_REQUIRED' END;
        v_reason := 'Requested additional information';
        SELECT public.fn_partner_transition_app_status(
            p_app_id, v_target, p_actor_id, p_actor_email, 'admin_reviewer',
            COALESCE(NULLIF(p_public_comment, ''), 'Additional information/documents requested by reviewer.'),
            TRUE,
            jsonb_build_object('public_review_comment', COALESCE(p_public_comment, ''), 'internal_notes', COALESCE(p_internal_notes, ''), 'missing_info_requests', COALESCE(p_missing_items, '[]'::jsonb)),
            '{}'::jsonb
        ) INTO v_tr;
    ELSIF v_act = 'approve' THEN
        v_target := 'PARTNER_ACTIVATION_PENDING';
        v_reason := 'Approved application';
        SELECT public.fn_partner_transition_app_status(
            p_app_id, v_target, p_actor_id, p_actor_email, 'admin_reviewer',
            COALESCE(NULLIF(p_public_comment, ''), 'Application approved and queued for Partner Activation.'),
            TRUE,
            jsonb_build_object('public_review_comment', COALESCE(p_public_comment, ''), 'internal_notes', COALESCE(p_internal_notes, '')),
            '{}'::jsonb
        ) INTO v_tr;
    ELSIF v_act = 'reject' THEN
        v_target := CASE WHEN POSITION('LOAN' IN v_curr.status) > 0 THEN 'LOAN_REJECTED' ELSE 'KYC_REJECTED' END;
        v_reason := 'Rejected application';
        SELECT public.fn_partner_transition_app_status(
            p_app_id, v_target, p_actor_id, p_actor_email, 'admin_reviewer',
            COALESCE(NULLIF(p_public_comment, ''), 'Application rejected after review.'),
            TRUE,
            jsonb_build_object('public_review_comment', COALESCE(p_public_comment, ''), 'internal_notes', COALESCE(p_internal_notes, '')),
            '{}'::jsonb
        ) INTO v_tr;
    ELSIF v_act = 'add_note' THEN
        UPDATE public.partner_applications
        SET internal_notes = COALESCE(NULLIF(p_internal_notes, ''), internal_notes),
            public_review_comment = COALESCE(NULLIF(p_public_comment, ''), public_review_comment),
            updated_at = NOW()
        WHERE id = p_app_id;
        INSERT INTO public.partner_status_history (
            application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public
        ) VALUES (
            p_app_id, v_curr.status, v_curr.status, p_actor_id, p_actor_email, 'admin_reviewer',
            COALESCE(NULLIF(p_public_comment, ''), NULLIF(p_internal_notes, ''), 'Reviewer note updated'),
            (NULLIF(BTRIM(COALESCE(p_public_comment, '')), '') IS NOT NULL)
        );
        RETURN jsonb_build_object('success', TRUE, 'application_id', p_app_id::text, 'status', v_curr.status, 'reason', 'Added note');
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid review action');
    END IF;

    IF NOT COALESCE((v_tr ->> 'success')::boolean, FALSE) THEN
        RETURN v_tr;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'application_id', p_app_id::text,
        'application_code', v_curr.application_code,
        'email', v_curr.email,
        'phone', v_curr.phone,
        'status', v_target,
        'reason', v_reason
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_list_kyc(
    p_status TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT k.id::text AS id, k.application_id::text AS application_id, a.application_code,
               COALESCE(NULLIF(a.legal_business_name, ''), NULLIF(a.full_name, ''), 'Applicant') AS applicant_name,
               k.registration_type, k.pan_masked, k.pan_verified,
               k.aadhaar_last4, k.aadhaar_token_ref, k.aadhaar_verified,
               k.gstin, k.gst_verified, k.business_reg_number,
               k.verification_status, k.public_notes, k.verified_at, k.created_at
        FROM public.partner_kyc_records k
        JOIN public.partner_applications a ON a.id = k.application_id
        WHERE a.deleted_at IS NULL
          AND (NULLIF(LOWER(BTRIM(COALESCE(p_status, ''))), '') IS NULL OR LOWER(BTRIM(p_status)) = 'all' OR k.verification_status = LOWER(BTRIM(p_status)))
          AND (NULLIF(BTRIM(COALESCE(p_search, '')), '') IS NULL OR (
              a.application_code ILIKE '%' || BTRIM(p_search) || '%'
              OR a.full_name ILIKE '%' || BTRIM(p_search) || '%'
              OR a.legal_business_name ILIKE '%' || BTRIM(p_search) || '%'
              OR k.pan_masked ILIKE '%' || BTRIM(p_search) || '%'
          ))
        ORDER BY k.created_at DESC
        LIMIT 200
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_decide_kyc(
    p_kyc_id UUID,
    p_action TEXT,
    p_actor_id UUID,
    p_actor_email TEXT,
    p_public_notes TEXT DEFAULT NULL,
    p_reviewer_notes TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_krow RECORD;
    v_act TEXT := LOWER(BTRIM(COALESCE(p_action, '')));
    v_new_stat TEXT;
BEGIN
    SELECT k.id::text AS id, k.application_id::text AS application_id, a.application_code, a.email, a.phone, a.status AS app_status
    INTO v_krow
    FROM public.partner_kyc_records k
    JOIN public.partner_applications a ON a.id = k.application_id
    WHERE k.id = p_kyc_id
    FOR UPDATE OF k;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'KYC record not found');
    END IF;

    v_new_stat := CASE v_act
        WHEN 'approve' THEN 'verified'
        WHEN 'reject' THEN 'rejected'
        WHEN 'request_document' THEN 'resubmit_required'
        WHEN 'mark_pending' THEN 'pending'
        ELSE NULL
    END;
    IF v_new_stat IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid KYC action');
    END IF;

    UPDATE public.partner_kyc_records
    SET verification_status = v_new_stat,
        reviewer_id = p_actor_id,
        public_notes = COALESCE(p_public_notes, public_notes),
        reviewer_notes = COALESCE(p_reviewer_notes, reviewer_notes),
        verified_at = CASE WHEN v_new_stat = 'verified' THEN NOW() ELSE verified_at END,
        updated_at = NOW()
    WHERE id = p_kyc_id;

    UPDATE public.partner_applications SET kyc_status = v_new_stat, updated_at = NOW() WHERE id = v_krow.application_id::uuid;

    IF v_act = 'request_document' AND v_krow.app_status IN ('KYC_PENDING', 'KYC_UNDER_REVIEW', 'FINANCIAL_DETAILS_PENDING', 'KYC_DOCUMENTS_REQUIRED') THEN
        PERFORM public.fn_partner_transition_app_status(
            v_krow.application_id::uuid, 'KYC_DOCUMENTS_REQUIRED', p_actor_id, p_actor_email, 'kyc_reviewer',
            COALESCE(p_public_notes, 'Additional KYC document requested'), TRUE, '{}'::jsonb, '{}'::jsonb
        );
    ELSIF v_act = 'reject' AND v_krow.app_status IN ('KYC_PENDING', 'KYC_UNDER_REVIEW', 'KYC_DOCUMENTS_REQUIRED', 'FINANCIAL_DETAILS_PENDING') THEN
        PERFORM public.fn_partner_transition_app_status(
            v_krow.application_id::uuid, 'KYC_REJECTED', p_actor_id, p_actor_email, 'kyc_reviewer',
            COALESCE(p_public_notes, 'KYC rejected'), TRUE, '{}'::jsonb, '{}'::jsonb
        );
    ELSIF v_act = 'approve' AND v_krow.app_status IN ('KYC_PENDING', 'KYC_UNDER_REVIEW', 'KYC_DOCUMENTS_REQUIRED', 'KYC_REJECTED') THEN
        PERFORM public.fn_partner_transition_app_status(
            v_krow.application_id::uuid, 'FINANCIAL_DETAILS_PENDING', p_actor_id, p_actor_email, 'kyc_reviewer',
            'KYC identity verification approved.', TRUE, '{}'::jsonb, '{}'::jsonb
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'kyc_id', p_kyc_id::text,
        'verification_status', v_new_stat,
        'application_code', v_krow.application_code,
        'email', v_krow.email,
        'phone', v_krow.phone
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_list_loans(
    p_status TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT l.id::text AS id, l.loan_reference, l.application_id::text AS application_id, a.application_code,
               l.applicant_name, l.registration_type, l.earning_type,
               l.annual_income_or_turnover, l.investment_budget,
               l.requested_financing_amount::float8 AS requested_financing_amount, l.plan_code, l.zone_summary,
               l.status, l.assigned_finance_reviewer_id::text AS assigned_finance_reviewer_id, l.public_comments,
               l.internal_comments, l.submitted_at, l.decided_at, a.email, a.phone
        FROM public.partner_loan_applications l
        JOIN public.partner_applications a ON a.id = l.application_id
        WHERE a.deleted_at IS NULL
          AND (NULLIF(LOWER(BTRIM(COALESCE(p_status, ''))), '') IS NULL OR LOWER(BTRIM(p_status)) = 'all' OR l.status = UPPER(BTRIM(p_status)))
          AND (NULLIF(BTRIM(COALESCE(p_search, '')), '') IS NULL OR (
              l.loan_reference ILIKE '%' || BTRIM(p_search) || '%'
              OR l.applicant_name ILIKE '%' || BTRIM(p_search) || '%'
              OR a.application_code ILIKE '%' || BTRIM(p_search) || '%'
          ))
        ORDER BY l.submitted_at DESC
        LIMIT 200
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_decide_loan(
    p_loan_id UUID,
    p_action TEXT,
    p_actor_id UUID,
    p_actor_name TEXT,
    p_actor_email TEXT,
    p_finance_reviewer_id UUID DEFAULT NULL,
    p_public_comment TEXT DEFAULT '',
    p_internal_comment TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_loan RECORD;
    v_act TEXT := LOWER(BTRIM(COALESCE(p_action, '')));
    v_new_loan_stat TEXT;
    v_new_app_stat TEXT;
    v_act_res JSONB := NULL;
    v_app_row JSONB := NULL;
BEGIN
    SELECT l.id::text AS id, l.application_id::text AS app_id, l.loan_reference, l.status, a.email, a.phone
    INTO v_loan
    FROM public.partner_loan_applications l
    JOIN public.partner_applications a ON a.id = l.application_id
    WHERE l.id = p_loan_id
    FOR UPDATE OF l;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Loan application not found');
    END IF;

    IF v_act = 'assign_reviewer' THEN
        IF p_finance_reviewer_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid finance_reviewer_id required');
        END IF;
        UPDATE public.partner_loan_applications
        SET assigned_finance_reviewer_id = p_finance_reviewer_id, updated_at = NOW()
        WHERE id = p_loan_id;
        RETURN jsonb_build_object('success', TRUE, 'loan_id', p_loan_id::text, 'assigned_finance_reviewer_id', p_finance_reviewer_id::text);
    END IF;

    CASE v_act
        WHEN 'under_review' THEN v_new_loan_stat := 'UNDER_REVIEW'; v_new_app_stat := 'LOAN_UNDER_REVIEW';
        WHEN 'request_documents' THEN v_new_loan_stat := 'DOCUMENTS_REQUIRED'; v_new_app_stat := 'LOAN_DOCUMENTS_REQUIRED';
        WHEN 'approve' THEN v_new_loan_stat := 'APPROVED'; v_new_app_stat := 'LOAN_APPROVED';
        WHEN 'reject' THEN v_new_loan_stat := 'REJECTED'; v_new_app_stat := 'LOAN_REJECTED';
        ELSE RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid loan decision action');
    END CASE;

    UPDATE public.partner_loan_applications
    SET status = v_new_loan_stat,
        public_comments = COALESCE(NULLIF(p_public_comment, ''), public_comments),
        internal_comments = COALESCE(NULLIF(p_internal_comment, ''), internal_comments),
        decision_reason = COALESCE(NULLIF(p_public_comment, ''), decision_reason),
        decided_by = CASE WHEN v_new_loan_stat IN ('APPROVED', 'REJECTED') THEN p_actor_id ELSE decided_by END,
        decided_at = CASE WHEN v_new_loan_stat IN ('APPROVED', 'REJECTED') THEN NOW() ELSE decided_at END,
        updated_at = NOW()
    WHERE id = p_loan_id;

    INSERT INTO public.partner_loan_reviews (
        loan_application_id, reviewer_id, reviewer_name, action, previous_status, new_status, is_public, comment
    ) VALUES (
        p_loan_id, p_actor_id, COALESCE(NULLIF(p_actor_name, ''), p_actor_email), v_act,
        v_loan.status, v_new_loan_stat, (NULLIF(BTRIM(COALESCE(p_public_comment, '')), '') IS NOT NULL),
        COALESCE(NULLIF(p_public_comment, ''), NULLIF(p_internal_comment, ''), 'Loan status -> ' || v_new_loan_stat)
    );

    PERFORM public.fn_partner_transition_app_status(
        v_loan.app_id::uuid, v_new_app_stat, p_actor_id, p_actor_email, 'finance_reviewer',
        COALESCE(NULLIF(p_public_comment, ''), 'Loan status updated to ' || v_new_loan_stat),
        TRUE, jsonb_build_object('public_review_comment', COALESCE(p_public_comment, '')), '{}'::jsonb
    );

    IF v_act = 'approve' THEN
        SELECT public.fn_activate_partner_from_application(v_loan.app_id::uuid, p_actor_id) INTO v_act_res;
        IF COALESCE((v_act_res ->> 'success')::boolean, FALSE) THEN
            SELECT to_jsonb(a) || jsonb_build_object('id', a.id::text, 'id_str', a.id::text)
            INTO v_app_row
            FROM public.partner_applications a
            WHERE a.id = v_loan.app_id::uuid;
        END IF;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'loan_id', p_loan_id::text,
        'loan_reference', v_loan.loan_reference,
        'status', v_new_loan_stat,
        'email', v_loan.email,
        'phone', v_loan.phone,
        'activation', v_act_res,
        'application', v_app_row
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_list_zones()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT z.id::text AS id, z.zone_code, z.zone_name, z.zone_type, z.country, z.state, z.district, z.city,
               z.pincode, z.coverage_radius_km, z.is_exclusive, z.is_active, z.availability_status,
               z.zone_surcharge::float8 AS zone_surcharge, z.restrictions, z.assigned_partner_id::text AS assigned_partner_id,
               mp.company_name AS assigned_partner_name, z.override_reason, z.updated_at
        FROM public.partner_zones z
        LEFT JOIN public.master_partners mp ON mp.id = z.assigned_partner_id
        ORDER BY z.zone_type, z.country, z.state, z.zone_name
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_zone(
    p_payload JSONB,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(p_payload ->> 'id', '')::uuid;
    v_assigned_pid UUID := NULLIF(p_payload ->> 'assigned_partner_id', '')::uuid;
    v_is_excl BOOLEAN := COALESCE((p_payload ->> 'is_exclusive')::boolean, TRUE);
    v_conflict RECORD;
    v_saved RECORD;
BEGIN
    IF v_assigned_pid IS NOT NULL AND v_is_excl THEN
        SELECT id::text AS id, zone_code, assigned_partner_id::text AS assigned_partner_id
        INTO v_conflict
        FROM public.partner_zones
        WHERE is_exclusive = TRUE
          AND assigned_partner_id IS NOT NULL
          AND assigned_partner_id <> v_assigned_pid
          AND id <> COALESCE(v_id, '00000000-0000-0000-0000-000000000000'::uuid)
          AND (
              (NULLIF(BTRIM(COALESCE(p_payload ->> 'pincode', '')), '') IS NOT NULL AND pincode = BTRIM(p_payload ->> 'pincode'))
              OR (LOWER(country) = LOWER(COALESCE(p_payload ->> 'country', 'India'))
                  AND LOWER(state) = LOWER(COALESCE(p_payload ->> 'state', ''))
                  AND LOWER(city) = LOWER(COALESCE(p_payload ->> 'city', '')))
          )
        LIMIT 1;
        IF FOUND THEN
            RETURN jsonb_build_object(
                'success', FALSE,
                'status_code', 409,
                'error', format('Exclusive zone conflict with %s (assigned partner %s)', v_conflict.zone_code, v_conflict.assigned_partner_id)
            );
        END IF;
    END IF;

    IF v_id IS NOT NULL THEN
        UPDATE public.partner_zones
        SET zone_name = p_payload ->> 'zone_name',
            zone_type = COALESCE(p_payload ->> 'zone_type', 'domestic'),
            country = COALESCE(p_payload ->> 'country', 'India'),
            state = COALESCE(p_payload ->> 'state', ''),
            district = COALESCE(p_payload ->> 'district', ''),
            city = COALESCE(p_payload ->> 'city', ''),
            pincode = COALESCE(p_payload ->> 'pincode', ''),
            coverage_radius_km = COALESCE((p_payload ->> 'coverage_radius_km')::int, 50),
            is_exclusive = v_is_excl,
            is_active = COALESCE((p_payload ->> 'is_active')::boolean, TRUE),
            availability_status = COALESCE(p_payload ->> 'availability_status', 'available'),
            zone_surcharge = COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0),
            restrictions = COALESCE(p_payload ->> 'restrictions', ''),
            assigned_partner_id = v_assigned_pid,
            override_reason = COALESCE(p_payload ->> 'override_reason', ''),
            updated_at = NOW()
        WHERE id = v_id
        RETURNING id::text AS id, zone_code, zone_name, availability_status
        INTO v_saved;
    ELSE
        INSERT INTO public.partner_zones (
            zone_code, zone_name, zone_type, country, state, district, city, pincode,
            coverage_radius_km, is_exclusive, is_active, availability_status, zone_surcharge,
            restrictions, assigned_partner_id, override_reason, created_by
        ) VALUES (
            UPPER(BTRIM(COALESCE(p_payload ->> 'zone_code', ''))),
            p_payload ->> 'zone_name',
            COALESCE(p_payload ->> 'zone_type', 'domestic'),
            COALESCE(p_payload ->> 'country', 'India'),
            COALESCE(p_payload ->> 'state', ''),
            COALESCE(p_payload ->> 'district', ''),
            COALESCE(p_payload ->> 'city', ''),
            COALESCE(p_payload ->> 'pincode', ''),
            COALESCE((p_payload ->> 'coverage_radius_km')::int, 50),
            v_is_excl,
            COALESCE((p_payload ->> 'is_active')::boolean, TRUE),
            COALESCE(p_payload ->> 'availability_status', 'available'),
            COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0),
            COALESCE(p_payload ->> 'restrictions', ''),
            v_assigned_pid,
            COALESCE(p_payload ->> 'override_reason', ''),
            p_actor_id
        )
        ON CONFLICT (zone_code) DO UPDATE SET
            zone_name = EXCLUDED.zone_name,
            is_active = EXCLUDED.is_active,
            zone_surcharge = EXCLUDED.zone_surcharge,
            updated_at = NOW()
        RETURNING id::text AS id, zone_code, zone_name, availability_status
        INTO v_saved;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', row_to_json(v_saved));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_list_plans()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT jsonb_build_object(
        'plans', (
            SELECT COALESCE(jsonb_agg(row_to_json(p)), '[]'::jsonb)
            FROM (
                SELECT id::text AS id, code, name, description, program_code, plan_tier,
                       COALESCE(NULLIF(one_time_fee, 0), annual_fee)::float8 AS one_time_fee,
                       monthly_fee::float8 AS monthly_fee, annual_fee::float8 AS annual_fee,
                       tax_rate_pct::float8 AS tax_rate_pct,
                       default_revenue_share_pct::float8 AS default_revenue_share_pct,
                       max_institutes, max_students, supports_dedicated_zone, exclusive_zone_eligible,
                       support_level, training_entitlement, product_access, benefits, limits_json,
                       version_number, is_recommended, is_active, updated_at
                FROM public.partner_plans
                ORDER BY sort_order ASC, created_at ASC
            ) p
        ),
        'versions', (
            SELECT COALESCE(jsonb_agg(row_to_json(v)), '[]'::jsonb)
            FROM (
                SELECT id::text AS id, plan_code, version_number, snapshot, change_summary, created_at
                FROM public.partner_plan_versions
                ORDER BY created_at DESC
                LIMIT 50
            ) v
        )
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_plan(
    p_payload JSONB,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_code TEXT := BTRIM(COALESCE(p_payload ->> 'code', ''));
    v_next_ver INTEGER := 1;
    v_saved RECORD;
BEGIN
    SELECT COALESCE(MAX(version_number), 0) + 1 INTO v_next_ver
    FROM public.partner_plans WHERE code = v_code;

    INSERT INTO public.partner_plans (
        code, name, description, program_code, plan_tier, one_time_fee, monthly_fee, annual_fee,
        tax_rate_pct, default_revenue_share_pct, max_institutes, max_students,
        supports_dedicated_zone, exclusive_zone_eligible, support_level, training_entitlement,
        product_access, benefits, features, limits_json, version_number, is_recommended, is_active, updated_at
    ) VALUES (
        v_code,
        BTRIM(COALESCE(p_payload ->> 'name', '')),
        COALESCE(p_payload ->> 'description', ''),
        'edushamiit',
        COALESCE(p_payload ->> 'plan_tier', 'starter'),
        COALESCE((p_payload ->> 'one_time_fee')::numeric, 0),
        COALESCE((p_payload ->> 'monthly_fee')::numeric, 0),
        COALESCE((p_payload ->> 'annual_fee')::numeric, 0),
        COALESCE((p_payload ->> 'tax_rate_pct')::numeric, 18.0),
        COALESCE((p_payload ->> 'default_revenue_share_pct')::numeric, 20.0),
        COALESCE((p_payload ->> 'max_institutes')::int, 10),
        COALESCE((p_payload ->> 'max_students')::int, 5000),
        COALESCE((p_payload ->> 'supports_dedicated_zone')::boolean, TRUE),
        COALESCE((p_payload ->> 'exclusive_zone_eligible')::boolean, FALSE),
        COALESCE(p_payload ->> 'support_level', 'Standard'),
        COALESCE(p_payload ->> 'training_entitlement', 'Self-Paced Portal'),
        COALESCE(p_payload -> 'product_access', '["edushamiit_erp"]'::jsonb),
        COALESCE(p_payload -> 'benefits', '[]'::jsonb),
        COALESCE(p_payload -> 'benefits', '[]'::jsonb),
        COALESCE(p_payload -> 'limits_json', '{}'::jsonb),
        v_next_ver,
        COALESCE((p_payload ->> 'is_recommended')::boolean, FALSE),
        COALESCE((p_payload ->> 'is_active')::boolean, TRUE),
        NOW()
    )
    ON CONFLICT (code) DO UPDATE SET
        name = EXCLUDED.name, description = EXCLUDED.description, plan_tier = EXCLUDED.plan_tier,
        one_time_fee = EXCLUDED.one_time_fee, monthly_fee = EXCLUDED.monthly_fee, annual_fee = EXCLUDED.annual_fee,
        tax_rate_pct = EXCLUDED.tax_rate_pct, default_revenue_share_pct = EXCLUDED.default_revenue_share_pct,
        max_institutes = EXCLUDED.max_institutes, max_students = EXCLUDED.max_students,
        supports_dedicated_zone = EXCLUDED.supports_dedicated_zone, exclusive_zone_eligible = EXCLUDED.exclusive_zone_eligible,
        support_level = EXCLUDED.support_level, training_entitlement = EXCLUDED.training_entitlement,
        product_access = EXCLUDED.product_access, benefits = EXCLUDED.benefits, features = EXCLUDED.features,
        limits_json = EXCLUDED.limits_json, version_number = v_next_ver, is_recommended = EXCLUDED.is_recommended,
        is_active = EXCLUDED.is_active, updated_at = NOW()
    RETURNING id::text AS id, code, name, version_number, one_time_fee::float8 AS one_time_fee
    INTO v_saved;

    INSERT INTO public.partner_plan_versions (plan_id, plan_code, version_number, snapshot, change_summary, created_by)
    VALUES (v_saved.id::uuid, v_code, v_next_ver, p_payload, COALESCE(p_payload ->> 'change_summary', 'Updated plan rules'), p_actor_id);

    RETURN jsonb_build_object('success', TRUE, 'data', row_to_json(v_saved));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_list_payments(p_status TEXT DEFAULT NULL)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT p.id::text AS id, p.transaction_ref, p.application_id::text AS application_id, a.application_code,
               COALESCE(NULLIF(a.legal_business_name, ''), NULLIF(a.full_name, ''), 'Applicant') AS applicant_name,
               p.partner_id::text AS partner_id, p.plan_code,
               p.base_amount::float8 AS base_amount, p.zone_surcharge::float8 AS zone_surcharge,
               p.tax_amount::float8 AS tax_amount, p.discount_amount::float8 AS discount_amount,
               p.total_amount::float8 AS total_amount,
               p.payment_method, p.gateway_name, p.gateway_order_id, p.gateway_payment_id,
               p.gateway_signature_verified, p.status, p.refund_amount::float8 AS refund_amount,
               p.paid_at, p.created_at
        FROM public.partner_payments p
        JOIN public.partner_applications a ON a.id = p.application_id
        WHERE (NULLIF(LOWER(BTRIM(COALESCE(p_status, ''))), '') IS NULL OR LOWER(BTRIM(p_status)) = 'all' OR p.status = LOWER(BTRIM(p_status)))
        ORDER BY p.created_at DESC
        LIMIT 200
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_reconcile_payment(
    p_payment_id UUID,
    p_action TEXT,
    p_reference TEXT DEFAULT '',
    p_refund_amount NUMERIC DEFAULT NULL,
    p_reason TEXT DEFAULT '',
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_pay public.partner_payments%ROWTYPE;
    v_act TEXT := LOWER(BTRIM(COALESCE(p_action, '')));
    v_ref_amt NUMERIC;
    v_new_st TEXT;
    v_fin JSONB;
BEGIN
    SELECT * INTO v_pay FROM public.partner_payments WHERE id = p_payment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Payment record not found');
    END IF;

    IF v_act = 'verify' THEN
        SELECT public.fn_partner_payment_finalize(p_payment_id, COALESCE(NULLIF(p_reference, ''), v_pay.transaction_ref), FALSE, p_actor_id) INTO v_fin;
        RETURN v_fin;
    ELSIF v_act = 'fail' THEN
        UPDATE public.partner_payments
        SET status = 'failed', failure_reason = COALESCE(NULLIF(p_reason, ''), 'Rejected by Finance'), updated_at = NOW()
        WHERE id = p_payment_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'failed');
    ELSIF v_act IN ('refund', 'partial_refund') THEN
        v_ref_amt := CASE WHEN v_act = 'refund' THEN v_pay.total_amount ELSE COALESCE(p_refund_amount, 0) END;
        IF v_ref_amt <= 0 OR v_ref_amt > v_pay.total_amount THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid refund_amount required');
        END IF;
        v_new_st := CASE WHEN v_ref_amt >= v_pay.total_amount THEN 'refunded' ELSE 'partially_refunded' END;
        UPDATE public.partner_payments
        SET status = v_new_st,
            refund_amount = v_ref_amt,
            refund_reason = COALESCE(NULLIF(p_reason, ''), 'Admin refund recorded'),
            reconciled_by = p_actor_id,
            updated_at = NOW()
        WHERE id = p_payment_id;
        RETURN jsonb_build_object('success', TRUE, 'status', v_new_st, 'refund_amount', v_ref_amt::float8);
    END IF;

    RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid payment action');
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_get_settings()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT config_key, config_value, description, updated_at
        FROM public.partner_onboarding_configs
        ORDER BY config_key
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_setting(
    p_config_key TEXT,
    p_payload JSONB,
    p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    INSERT INTO public.partner_onboarding_configs (config_key, config_value, updated_by, updated_at)
    VALUES (BTRIM(p_config_key), COALESCE(p_payload, '{}'::jsonb), p_actor_id, NOW())
    ON CONFLICT (config_key) DO UPDATE SET
        config_value = EXCLUDED.config_value,
        updated_by = EXCLUDED.updated_by,
        updated_at = NOW();
    RETURN jsonb_build_object('config_key', BTRIM(p_config_key));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_audit_logs()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT h.id::text AS id, a.application_code, h.previous_status, h.new_status,
               h.actor_email, h.actor_role, h.reason, h.is_public, h.created_at
        FROM public.partner_status_history h
        JOIN public.partner_applications a ON a.id = h.application_id
        ORDER BY h.created_at DESC
        LIMIT 150
    ) q;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_export_applications()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(jsonb_agg(row_to_json(q)), '[]'::jsonb)
    FROM (
        SELECT application_code, registration_type,
               COALESCE(NULLIF(legal_business_name, ''), full_name) AS applicant,
               email, funding_type, plan_code, zone_summary, status, kyc_status,
               total_payable::float8 AS total_payable, partner_code, created_at
        FROM public.partner_applications
        WHERE deleted_at IS NULL
        ORDER BY created_at DESC
    ) q;
$$;

REVOKE ALL ON FUNCTION public.fn_auth_otp_issue(TEXT, TEXT, UUID, TEXT, TEXT, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_auth_otp_verify(TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_auth_otp_invalidate(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_auth_otp_issue(TEXT, TEXT, UUID, TEXT, TEXT, INTEGER, INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_auth_otp_verify(TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_auth_otp_invalidate(UUID) TO postgres, service_role;

GRANT EXECUTE ON FUNCTION public.fn_partner_provisioning_enqueue(UUID, UUID, TEXT, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_provisioning_claim_due(INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_provisioning_complete(UUID, BOOLEAN, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_provisioning_list(UUID, TEXT) TO postgres, service_role;

GRANT EXECUTE ON FUNCTION public.fn_partner_transition_app_status(UUID, TEXT, UUID, TEXT, TEXT, TEXT, BOOLEAN, JSONB, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_create_or_resume(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_get_bundle(UUID, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_save_personal_kyc(UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_otp_send(UUID, TEXT, TEXT, TEXT, BOOLEAN, INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_otp_verify(UUID, TEXT, TEXT, BOOLEAN, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_document_record(UUID, TEXT, TEXT, TEXT, BIGINT, TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_save_financial(UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_list_public_zones(TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_zone_select(UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_list_public_plans() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_plan_select(UUID, JSONB, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_initiate(UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_finalize(UUID, TEXT, BOOLEAN, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_find_for_verify(UUID, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_find_for_webhook(TEXT, TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_record_event(UUID, TEXT, TEXT, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_record_utr(UUID, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_payment_mark_failed(UUID, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_loan_submit(UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, NUMERIC, TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_tracking_lookup(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_dashboard() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_list_applications(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_review_application(UUID, TEXT, UUID, TEXT, UUID, TEXT, TEXT, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_list_kyc(TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_decide_kyc(UUID, TEXT, UUID, TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_list_loans(TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_decide_loan(UUID, TEXT, UUID, TEXT, TEXT, UUID, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_list_zones() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_zone(JSONB, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_list_plans() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_plan(JSONB, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_list_payments(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_reconcile_payment(UUID, TEXT, TEXT, NUMERIC, TEXT, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_get_settings() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_setting(TEXT, JSONB, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_audit_logs() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_export_applications() TO postgres, service_role;

COMMIT;
