-- =============================================================================
-- Migration 106: Full CRUD Stored Procedures across Partner Management Hub
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Enhance fn_partner_admin_list_applications with complete edit/check fields
-- ---------------------------------------------------------------------------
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
                   a.full_name, a.legal_business_name, a.authorized_representative,
                   a.email, a.phone, a.email_verified, a.phone_verified,
                   a.address, a.country, a.state, a.district, a.city, a.pincode,
                   a.funding_type, a.wants_dedicated_zone, a.zone_type, a.zone_id::text AS zone_id, a.zone_summary,
                   a.plan_id::text AS plan_id, a.plan_code,
                   a.status, a.kyc_status,
                   a.base_amount::float8 AS base_amount,
                   a.zone_surcharge::float8 AS zone_surcharge,
                   a.tax_amount::float8 AS tax_amount,
                   a.total_payable::float8 AS total_payable,
                   a.public_review_comment, a.internal_notes,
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

-- ---------------------------------------------------------------------------
-- 2. Application CRUD: Create / Update + Clean Delete
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_application(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL,
    p_actor_email TEXT DEFAULT 'admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'application_id', p_payload ->> 'id', '')), '')::uuid;
    v_reg_type TEXT := CASE WHEN LOWER(COALESCE(p_payload ->> 'registration_type', 'individual')) = 'business' THEN 'business' ELSE 'individual' END;
    v_funding TEXT := CASE WHEN LOWER(COALESCE(p_payload ->> 'funding_type', 'self_funded')) = 'loan' THEN 'loan' ELSE 'self_funded' END;
    v_status TEXT := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'status'), ''), 'DRAFT'));
    v_kyc_stat TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'kyc_status'), ''), 'pending'));
    v_plan_code TEXT := BTRIM(COALESCE(p_payload ->> 'plan_code', ''));
    v_plan RECORD;
    v_zone_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'zone_id', '')), '')::uuid;
    v_base NUMERIC(12,2) := COALESCE((p_payload ->> 'base_amount')::numeric, 0);
    v_sur NUMERIC(12,2) := COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0);
    v_tax NUMERIC(12,2) := COALESCE((p_payload ->> 'tax_amount')::numeric, 0);
    v_total NUMERIC(12,2) := COALESCE((p_payload ->> 'total_payable')::numeric, 0);
    v_prev public.partner_applications%ROWTYPE;
    v_code TEXT;
    v_saved public.partner_applications%ROWTYPE;
BEGIN
    IF v_plan_code <> '' THEN
        SELECT id, code, version_number, COALESCE(NULLIF(one_time_fee, 0), annual_fee)::numeric(12,2) AS price, tax_rate_pct
        INTO v_plan
        FROM public.partner_plans
        WHERE code = v_plan_code
        LIMIT 1;
        IF v_plan.id IS NOT NULL AND v_total = 0 AND v_base = 0 THEN
            v_base := v_plan.price;
            v_tax := ROUND((v_base + v_sur) * COALESCE(v_plan.tax_rate_pct, 18.0) / 100.0, 2);
            v_total := ROUND(v_base + v_sur + v_tax, 2);
        END IF;
    END IF;

    IF v_id IS NOT NULL THEN
        SELECT * INTO v_prev FROM public.partner_applications WHERE id = v_id AND deleted_at IS NULL FOR UPDATE;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
        END IF;

        UPDATE public.partner_applications
        SET registration_type = v_reg_type,
            full_name = COALESCE(p_payload ->> 'full_name', full_name),
            legal_business_name = COALESCE(p_payload ->> 'legal_business_name', legal_business_name),
            authorized_representative = COALESCE(p_payload ->> 'authorized_representative', authorized_representative),
            email = LOWER(BTRIM(COALESCE(NULLIF(p_payload ->> 'email', ''), email))),
            phone = COALESCE(p_payload ->> 'phone', phone),
            email_verified = COALESCE((p_payload ->> 'email_verified')::boolean, email_verified),
            phone_verified = COALESCE((p_payload ->> 'phone_verified')::boolean, phone_verified),
            address = COALESCE(p_payload ->> 'address', address),
            country = COALESCE(NULLIF(p_payload ->> 'country', ''), country),
            state = COALESCE(p_payload ->> 'state', state),
            district = COALESCE(p_payload ->> 'district', district),
            city = COALESCE(p_payload ->> 'city', city),
            pincode = COALESCE(p_payload ->> 'pincode', pincode),
            funding_type = v_funding,
            wants_dedicated_zone = COALESCE((p_payload ->> 'wants_dedicated_zone')::boolean, wants_dedicated_zone),
            zone_id = COALESCE(v_zone_id, zone_id),
            zone_summary = COALESCE(p_payload ->> 'zone_summary', zone_summary),
            plan_id = COALESCE(v_plan.id, plan_id),
            plan_code = COALESCE(NULLIF(v_plan_code, ''), plan_code),
            base_amount = CASE WHEN p_payload ? 'base_amount' OR v_base > 0 THEN v_base ELSE base_amount END,
            zone_surcharge = CASE WHEN p_payload ? 'zone_surcharge' OR v_sur > 0 THEN v_sur ELSE zone_surcharge END,
            tax_amount = CASE WHEN p_payload ? 'tax_amount' OR v_tax > 0 THEN v_tax ELSE tax_amount END,
            total_payable = CASE WHEN p_payload ? 'total_payable' OR v_total > 0 THEN v_total ELSE total_payable END,
            status = v_status,
            kyc_status = v_kyc_stat,
            public_review_comment = COALESCE(p_payload ->> 'public_review_comment', public_review_comment),
            internal_notes = COALESCE(p_payload ->> 'internal_notes', internal_notes),
            updated_at = NOW()
        WHERE id = v_id
        RETURNING * INTO v_saved;

        IF v_prev.status IS DISTINCT FROM v_saved.status THEN
            INSERT INTO public.partner_status_history (
                application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public
            ) VALUES (
                v_saved.id, v_prev.status, v_saved.status, p_actor_id, COALESCE(NULLIF(p_actor_email, ''), 'admin'),
                'platform_admin', 'Application updated via Partner Management Hub', TRUE
            );
        END IF;
    ELSE
        IF NULLIF(BTRIM(COALESCE(p_payload ->> 'email', '')), '') IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Applicant email is required');
        END IF;
        v_code := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'application_code'), ''), 'ESH-' || to_char(NOW(), 'YYYY') || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)));
        INSERT INTO public.partner_applications (
            application_code, program_code, registration_type, status, current_step,
            full_name, legal_business_name, authorized_representative,
            email, phone, email_verified, phone_verified,
            address, country, state, district, city, pincode,
            kyc_status, funding_type, wants_dedicated_zone, zone_type, zone_id, zone_summary,
            plan_id, plan_code, plan_version,
            base_amount, zone_surcharge, tax_amount, total_payable,
            public_review_comment, internal_notes, declarations_accepted, terms_accepted, submitted_at
        ) VALUES (
            v_code,
            'edushamiit',
            v_reg_type,
            v_status,
            CASE WHEN v_status = 'ACTIVE' THEN 5 WHEN v_status IN ('PAYMENT_PENDING', 'PAYMENT_VERIFICATION_PENDING', 'LOAN_SUBMITTED') THEN 4 ELSE 1 END,
            COALESCE(p_payload ->> 'full_name', ''),
            COALESCE(p_payload ->> 'legal_business_name', ''),
            COALESCE(p_payload ->> 'authorized_representative', ''),
            LOWER(BTRIM(p_payload ->> 'email')),
            COALESCE(p_payload ->> 'phone', ''),
            COALESCE((p_payload ->> 'email_verified')::boolean, TRUE),
            COALESCE((p_payload ->> 'phone_verified')::boolean, FALSE),
            COALESCE(p_payload ->> 'address', ''),
            COALESCE(NULLIF(p_payload ->> 'country', ''), 'India'),
            COALESCE(p_payload ->> 'state', ''),
            COALESCE(p_payload ->> 'district', ''),
            COALESCE(p_payload ->> 'city', ''),
            COALESCE(p_payload ->> 'pincode', ''),
            v_kyc_stat,
            v_funding,
            COALESCE((p_payload ->> 'wants_dedicated_zone')::boolean, TRUE),
            COALESCE(NULLIF(p_payload ->> 'zone_type', ''), 'domestic'),
            v_zone_id,
            COALESCE(p_payload ->> 'zone_summary', ''),
            v_plan.id,
            v_plan_code,
            COALESCE(v_plan.version_number, 1),
            v_base, v_sur, v_tax, v_total,
            COALESCE(p_payload ->> 'public_review_comment', ''),
            COALESCE(p_payload ->> 'internal_notes', ''),
            TRUE, TRUE, NOW()
        )
        RETURNING * INTO v_saved;

        INSERT INTO public.partner_status_history (
            application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public
        ) VALUES (
            v_saved.id, '', v_saved.status, p_actor_id, COALESCE(NULLIF(p_actor_email, ''), 'admin'),
            'platform_admin', 'Application created via Partner Management Hub', TRUE
        );
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'id', v_saved.id::text,
            'application_code', v_saved.application_code,
            'status', v_saved.status
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_application(
    p_app_id UUID,
    p_purge_linked_partner BOOLEAN DEFAULT FALSE,
    p_actor_id UUID DEFAULT NULL,
    p_actor_email TEXT DEFAULT 'admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app public.partner_applications%ROWTYPE;
    v_hq UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_other_apps INTEGER := 0;
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner application not found');
    END IF;

    -- Release any locked territory zones linked to this application
    UPDATE public.partner_zones
    SET assigned_application_id = NULL,
        assigned_partner_id = CASE WHEN p_purge_linked_partner AND assigned_partner_id = v_app.partner_id THEN NULL ELSE assigned_partner_id END,
        availability_status = CASE WHEN availability_status IN ('reserved', 'assigned') THEN 'available' ELSE availability_status END,
        updated_at = NOW()
    WHERE assigned_application_id = p_app_id
       OR (p_purge_linked_partner AND v_app.partner_id IS NOT NULL AND assigned_partner_id = v_app.partner_id);

    -- Remove outbox / event / verification rows referencing this application
    DELETE FROM public.partner_provisioning_outbox WHERE application_id = p_app_id;
    DELETE FROM public.partner_zone_assignments WHERE application_id = p_app_id;
    DELETE FROM public.partner_licenses WHERE application_id = p_app_id;
    DELETE FROM public.partner_payment_events WHERE payment_id IN (
        SELECT id FROM public.partner_payments WHERE application_id = p_app_id
    );
    DELETE FROM public.notifications WHERE reference_id = p_app_id;

    IF p_purge_linked_partner AND v_app.partner_id IS NOT NULL AND v_app.partner_id <> v_hq THEN
        SELECT COUNT(*)::int INTO v_other_apps
        FROM public.partner_applications
        WHERE partner_id = v_app.partner_id AND id <> p_app_id AND deleted_at IS NULL;

        IF v_other_apps = 0 THEN
            DELETE FROM public.partner_applications WHERE id = p_app_id;
            DELETE FROM public.partner_provisioning_outbox WHERE partner_id = v_app.partner_id;
            DELETE FROM public.partner_invitations WHERE partner_id = v_app.partner_id;
            DELETE FROM public.partner_domains WHERE partner_id = v_app.partner_id;
            DELETE FROM public.partner_subscriptions WHERE partner_id = v_app.partner_id;
            DELETE FROM public.subscription_payments WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_subscriptions WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_admin_invitations WHERE institute_id = v_app.partner_id;
            DELETE FROM public.institute_storage_usage WHERE institute_id = v_app.partner_id;
            DELETE FROM public.system_configurations WHERE institute_id = v_app.partner_id;
            DELETE FROM public.agreement_acceptances WHERE institute_id = v_app.partner_id;
            DELETE FROM public.notifications WHERE institute_id = v_app.partner_id;
            DELETE FROM public.master_partners WHERE id = v_app.partner_id;
            DELETE FROM public.institutes WHERE id = v_app.partner_id;
            DELETE FROM public.central_organizations WHERE id = v_app.partner_id;
            RETURN jsonb_build_object(
                'success', TRUE,
                'deleted_application_id', p_app_id::text,
                'application_code', v_app.application_code,
                'purged_partner_id', v_app.partner_id::text
            );
        END IF;
    END IF;

    DELETE FROM public.partner_applications WHERE id = p_app_id;
    RETURN jsonb_build_object(
        'success', TRUE,
        'deleted_application_id', p_app_id::text,
        'application_code', v_app.application_code,
        'purged_partner_id', NULL
    );
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. KYC CRUD: Create / Update / Delete
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_kyc(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'kyc_id', p_payload ->> 'id', '')), '')::uuid;
    v_app_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'application_id', '')), '')::uuid;
    v_status TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'verification_status'), ''), 'pending'));
    v_pan TEXT := UPPER(BTRIM(COALESCE(p_payload ->> 'pan_masked', '')));
    v_aadhaar TEXT := RIGHT(regexp_replace(COALESCE(p_payload ->> 'aadhaar_last4', ''), '\D', '', 'g'), 4);
    v_gstin TEXT := UPPER(BTRIM(COALESCE(p_payload ->> 'gstin', '')));
    v_reg_num TEXT := BTRIM(COALESCE(p_payload ->> 'business_reg_number', ''));
    v_app public.partner_applications%ROWTYPE;
    v_saved public.partner_kyc_records%ROWTYPE;
BEGIN
    IF v_id IS NOT NULL THEN
        SELECT application_id INTO v_app_id FROM public.partner_kyc_records WHERE id = v_id;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'KYC record not found');
        END IF;
    END IF;

    IF v_app_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid application_id is required');
    END IF;

    SELECT * INTO v_app FROM public.partner_applications WHERE id = v_app_id AND deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Linked partner application not found');
    END IF;

    INSERT INTO public.partner_kyc_records (
        application_id, partner_id, registration_type,
        pan_masked, pan_verified, aadhaar_last4, aadhaar_verified,
        gstin, gst_verified, business_reg_number,
        verification_status, reviewer_id, public_notes, reviewer_notes,
        verified_at, updated_at
    ) VALUES (
        v_app_id, v_app.partner_id, v_app.registration_type,
        v_pan, (v_status = 'verified' AND v_pan <> ''), v_aadhaar, (v_status = 'verified' AND v_aadhaar <> ''),
        v_gstin, (v_status = 'verified' AND v_gstin <> ''), v_reg_num,
        v_status, p_actor_id,
        COALESCE(p_payload ->> 'public_notes', ''),
        COALESCE(p_payload ->> 'reviewer_notes', ''),
        CASE WHEN v_status = 'verified' THEN NOW() ELSE NULL END,
        NOW()
    )
    ON CONFLICT (application_id) DO UPDATE SET
        pan_masked = CASE WHEN p_payload ? 'pan_masked' THEN v_pan ELSE public.partner_kyc_records.pan_masked END,
        aadhaar_last4 = CASE WHEN p_payload ? 'aadhaar_last4' THEN v_aadhaar ELSE public.partner_kyc_records.aadhaar_last4 END,
        gstin = CASE WHEN p_payload ? 'gstin' THEN v_gstin ELSE public.partner_kyc_records.gstin END,
        business_reg_number = CASE WHEN p_payload ? 'business_reg_number' THEN v_reg_num ELSE public.partner_kyc_records.business_reg_number END,
        verification_status = v_status,
        pan_verified = (v_status = 'verified'),
        aadhaar_verified = (v_status = 'verified'),
        gst_verified = (v_status = 'verified' AND COALESCE(NULLIF(v_gstin, ''), public.partner_kyc_records.gstin) <> ''),
        reviewer_id = p_actor_id,
        public_notes = COALESCE(p_payload ->> 'public_notes', public.partner_kyc_records.public_notes),
        reviewer_notes = COALESCE(p_payload ->> 'reviewer_notes', public.partner_kyc_records.reviewer_notes),
        verified_at = CASE WHEN v_status = 'verified' THEN COALESCE(public.partner_kyc_records.verified_at, NOW()) ELSE NULL END,
        updated_at = NOW()
    RETURNING * INTO v_saved;

    UPDATE public.partner_applications
    SET kyc_status = v_status,
        pan_masked = CASE WHEN v_saved.pan_masked <> '' THEN v_saved.pan_masked ELSE pan_masked END,
        aadhaar_last4 = CASE WHEN v_saved.aadhaar_last4 <> '' THEN v_saved.aadhaar_last4 ELSE aadhaar_last4 END,
        gstin = CASE WHEN v_saved.gstin <> '' THEN v_saved.gstin ELSE gstin END,
        business_registration_number = CASE WHEN v_saved.business_reg_number <> '' THEN v_saved.business_reg_number ELSE business_registration_number END,
        updated_at = NOW()
    WHERE id = v_app_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'id', v_saved.id::text,
            'application_id', v_saved.application_id::text,
            'verification_status', v_saved.verification_status
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_kyc(
    p_kyc_id UUID,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app_id UUID;
BEGIN
    DELETE FROM public.partner_kyc_records WHERE id = p_kyc_id RETURNING application_id INTO v_app_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'KYC record not found');
    END IF;
    UPDATE public.partner_applications SET kyc_status = 'pending', updated_at = NOW() WHERE id = v_app_id;
    RETURN jsonb_build_object('success', TRUE, 'deleted_kyc_id', p_kyc_id::text, 'application_id', v_app_id::text);
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Loan CRUD: Create / Update / Delete
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_loan(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL,
    p_actor_email TEXT DEFAULT 'admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'loan_id', p_payload ->> 'id', '')), '')::uuid;
    v_app_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'application_id', '')), '')::uuid;
    v_status TEXT := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'status'), ''), 'SUBMITTED'));
    v_amt NUMERIC(12,2) := COALESCE((p_payload ->> 'requested_financing_amount')::numeric, 0);
    v_app public.partner_applications%ROWTYPE;
    v_saved public.partner_loan_applications%ROWTYPE;
    v_ref TEXT;
    v_name TEXT;
BEGIN
    IF v_id IS NOT NULL THEN
        SELECT application_id INTO v_app_id FROM public.partner_loan_applications WHERE id = v_id;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Loan application not found');
        END IF;
    END IF;

    IF v_app_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid application_id is required');
    END IF;

    SELECT * INTO v_app FROM public.partner_applications WHERE id = v_app_id AND deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Linked partner application not found');
    END IF;

    v_name := COALESCE(NULLIF(BTRIM(p_payload ->> 'applicant_name'), ''), NULLIF(v_app.legal_business_name, ''), NULLIF(v_app.full_name, ''), 'Applicant');
    v_ref := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'loan_reference'), ''), 'LN-' || to_char(NOW(), 'YYYY') || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)));

    INSERT INTO public.partner_loan_applications (
        loan_reference, application_id, partner_id, applicant_name, registration_type,
        earning_type, annual_income_or_turnover, investment_budget,
        requested_financing_amount, plan_code, zone_summary,
        status, public_comments, internal_comments,
        decided_by, decided_at, updated_at
    ) VALUES (
        v_ref, v_app_id, v_app.partner_id, v_name, v_app.registration_type,
        COALESCE(NULLIF(p_payload ->> 'earning_type', ''), v_app.earning_type),
        COALESCE(NULLIF(p_payload ->> 'annual_income_or_turnover', ''), NULLIF(v_app.annual_turnover_range, ''), v_app.annual_income_range),
        COALESCE(NULLIF(p_payload ->> 'investment_budget', ''), v_app.investment_budget),
        CASE WHEN v_amt > 0 THEN v_amt ELSE v_app.total_payable END,
        COALESCE(NULLIF(p_payload ->> 'plan_code', ''), v_app.plan_code),
        COALESCE(NULLIF(p_payload ->> 'zone_summary', ''), v_app.zone_summary),
        v_status,
        COALESCE(p_payload ->> 'public_comments', ''),
        COALESCE(p_payload ->> 'internal_comments', ''),
        CASE WHEN v_status IN ('APPROVED', 'REJECTED') THEN p_actor_id ELSE NULL END,
        CASE WHEN v_status IN ('APPROVED', 'REJECTED') THEN NOW() ELSE NULL END,
        NOW()
    )
    ON CONFLICT (application_id) DO UPDATE SET
        applicant_name = v_name,
        annual_income_or_turnover = COALESCE(NULLIF(p_payload ->> 'annual_income_or_turnover', ''), public.partner_loan_applications.annual_income_or_turnover),
        investment_budget = COALESCE(NULLIF(p_payload ->> 'investment_budget', ''), public.partner_loan_applications.investment_budget),
        requested_financing_amount = CASE WHEN p_payload ? 'requested_financing_amount' THEN v_amt ELSE public.partner_loan_applications.requested_financing_amount END,
        plan_code = COALESCE(NULLIF(p_payload ->> 'plan_code', ''), public.partner_loan_applications.plan_code),
        zone_summary = COALESCE(NULLIF(p_payload ->> 'zone_summary', ''), public.partner_loan_applications.zone_summary),
        status = v_status,
        public_comments = COALESCE(p_payload ->> 'public_comments', public.partner_loan_applications.public_comments),
        internal_comments = COALESCE(p_payload ->> 'internal_comments', public.partner_loan_applications.internal_comments),
        decided_by = CASE WHEN v_status IN ('APPROVED', 'REJECTED') THEN p_actor_id ELSE public.partner_loan_applications.decided_by END,
        decided_at = CASE WHEN v_status IN ('APPROVED', 'REJECTED') THEN COALESCE(public.partner_loan_applications.decided_at, NOW()) ELSE NULL END,
        updated_at = NOW()
    RETURNING * INTO v_saved;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object(
            'id', v_saved.id::text,
            'loan_reference', v_saved.loan_reference,
            'status', v_saved.status
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_loan(
    p_loan_id UUID,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_ref TEXT;
BEGIN
    DELETE FROM public.partner_loan_applications WHERE id = p_loan_id RETURNING loan_reference INTO v_ref;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Loan application not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'deleted_loan_id', p_loan_id::text, 'loan_reference', v_ref);
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Zone Delete + Plan & Plan Version Delete
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_zone(
    p_zone_id UUID,
    p_force BOOLEAN DEFAULT FALSE,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_z RECORD;
BEGIN
    SELECT id, zone_code, zone_name, assigned_partner_id
    INTO v_z
    FROM public.partner_zones
    WHERE id = p_zone_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Zone not found');
    END IF;

    IF v_z.assigned_partner_id IS NOT NULL AND NOT COALESCE(p_force, FALSE) THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 409,
            'error', format('Zone "%s" is currently assigned to a partner. Use Force Delete or unassign it first.', v_z.zone_code)
        );
    END IF;

    UPDATE public.partner_applications SET zone_id = NULL WHERE zone_id = p_zone_id;
    DELETE FROM public.partner_zones WHERE id = p_zone_id;
    RETURN jsonb_build_object('success', TRUE, 'deleted_zone_id', p_zone_id::text, 'zone_code', v_z.zone_code);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_plan(
    p_plan_id UUID,
    p_force BOOLEAN DEFAULT FALSE,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_plan RECORD;
    v_sub_cnt INTEGER := 0;
    v_app_cnt INTEGER := 0;
BEGIN
    SELECT id, code, name INTO v_plan FROM public.partner_plans WHERE id = p_plan_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner plan not found');
    END IF;

    SELECT COUNT(*)::int INTO v_sub_cnt
    FROM public.partner_subscriptions
    WHERE plan_code = v_plan.code AND status IN ('active', 'trial');

    SELECT COUNT(*)::int INTO v_app_cnt
    FROM public.partner_applications
    WHERE deleted_at IS NULL AND (plan_id = p_plan_id OR plan_code = v_plan.code);

    IF (v_sub_cnt > 0 OR v_app_cnt > 0) AND NOT COALESCE(p_force, FALSE) THEN
        RETURN jsonb_build_object(
            'success', FALSE,
            'status_code', 409,
            'error', format('Plan "%s" is referenced by %s application(s) and %s active subscription(s). Use Force Delete or mark inactive.', v_plan.code, v_app_cnt, v_sub_cnt)
        );
    END IF;

    UPDATE public.partner_applications SET plan_id = NULL WHERE plan_id = p_plan_id;
    DELETE FROM public.partner_plan_versions WHERE plan_id = p_plan_id;
    DELETE FROM public.partner_plans WHERE id = p_plan_id;
    RETURN jsonb_build_object('success', TRUE, 'deleted_plan_id', p_plan_id::text, 'plan_code', v_plan.code);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_plan_version(
    p_version_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_code TEXT;
BEGIN
    DELETE FROM public.partner_plan_versions WHERE id = p_version_id RETURNING plan_code INTO v_code;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Plan version entry not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'deleted_version_id', p_version_id::text, 'plan_code', v_code);
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Payment CRUD: Create / Update / Delete
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_payment(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'payment_id', p_payload ->> 'id', '')), '')::uuid;
    v_app_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'application_id', '')), '')::uuid;
    v_method TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'payment_method'), ''), 'upi'));
    v_status TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'status'), ''), 'pending'));
    v_base NUMERIC(12,2) := COALESCE((p_payload ->> 'base_amount')::numeric, 0);
    v_sur NUMERIC(12,2) := COALESCE((p_payload ->> 'zone_surcharge')::numeric, 0);
    v_tax NUMERIC(12,2) := COALESCE((p_payload ->> 'tax_amount')::numeric, 0);
    v_disc NUMERIC(12,2) := COALESCE((p_payload ->> 'discount_amount')::numeric, 0);
    v_total NUMERIC(12,2) := COALESCE((p_payload ->> 'total_amount')::numeric, 0);
    v_app public.partner_applications%ROWTYPE;
    v_saved public.partner_payments%ROWTYPE;
    v_tx TEXT;
BEGIN
    IF v_method NOT IN ('upi', 'card', 'netbanking', 'bank_transfer', 'razorpay') THEN
        v_method := 'upi';
    END IF;
    IF v_status NOT IN ('initiated', 'pending', 'successful', 'failed', 'refunded', 'partially_refunded') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid payment status');
    END IF;

    IF v_id IS NOT NULL THEN
        UPDATE public.partner_payments
        SET plan_code = COALESCE(NULLIF(p_payload ->> 'plan_code', ''), plan_code),
            payment_method = v_method,
            gateway_name = COALESCE(NULLIF(p_payload ->> 'gateway_name', ''), gateway_name),
            gateway_order_id = COALESCE(p_payload ->> 'gateway_order_id', gateway_order_id),
            gateway_payment_id = COALESCE(p_payload ->> 'gateway_payment_id', gateway_payment_id),
            base_amount = CASE WHEN p_payload ? 'base_amount' THEN v_base ELSE base_amount END,
            zone_surcharge = CASE WHEN p_payload ? 'zone_surcharge' THEN v_sur ELSE zone_surcharge END,
            tax_amount = CASE WHEN p_payload ? 'tax_amount' THEN v_tax ELSE tax_amount END,
            discount_amount = CASE WHEN p_payload ? 'discount_amount' THEN v_disc ELSE discount_amount END,
            total_amount = CASE WHEN p_payload ? 'total_amount' THEN v_total ELSE total_amount END,
            status = v_status,
            refund_amount = COALESCE((p_payload ->> 'refund_amount')::numeric, refund_amount),
            refund_reason = COALESCE(p_payload ->> 'refund_reason', refund_reason),
            failure_reason = COALESCE(p_payload ->> 'failure_reason', failure_reason),
            reconciled_by = p_actor_id,
            reconciled_at = NOW(),
            paid_at = CASE WHEN v_status = 'successful' THEN COALESCE(paid_at, NOW()) ELSE paid_at END,
            updated_at = NOW()
        WHERE id = v_id
        RETURNING * INTO v_saved;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Payment record not found');
        END IF;
    ELSE
        IF v_app_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid application_id is required');
        END IF;
        SELECT * INTO v_app FROM public.partner_applications WHERE id = v_app_id AND deleted_at IS NULL;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Linked partner application not found');
        END IF;

        IF v_total = 0 AND v_base = 0 THEN
            v_base := v_app.base_amount;
            v_sur := v_app.zone_surcharge;
            v_tax := v_app.tax_amount;
            v_total := v_app.total_payable;
        ELSIF v_total = 0 THEN
            v_total := GREATEST(0, v_base + v_sur + v_tax - v_disc);
        END IF;

        v_tx := UPPER(COALESCE(NULLIF(BTRIM(p_payload ->> 'transaction_ref'), ''), 'PAY-' || to_char(NOW(), 'YYYY') || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)));

        INSERT INTO public.partner_payments (
            transaction_ref, application_id, partner_id, plan_code,
            base_amount, zone_surcharge, tax_amount, discount_amount, total_amount,
            payment_method, gateway_name, gateway_order_id, gateway_payment_id,
            gateway_signature_verified, idempotency_key, status,
            failure_reason, paid_at, reconciled_at, reconciled_by
        ) VALUES (
            v_tx, v_app_id, v_app.partner_id, COALESCE(NULLIF(p_payload ->> 'plan_code', ''), v_app.plan_code),
            v_base, v_sur, v_tax, v_disc, v_total,
            v_method, COALESCE(NULLIF(p_payload ->> 'gateway_name', ''), 'manual'),
            NULLIF(p_payload ->> 'gateway_order_id', ''), NULLIF(p_payload ->> 'gateway_payment_id', ''),
            (v_status = 'successful'),
            'adm-' || replace(gen_random_uuid()::text, '-', ''),
            v_status,
            NULLIF(p_payload ->> 'failure_reason', ''),
            CASE WHEN v_status = 'successful' THEN NOW() ELSE NULL END,
            NOW(), p_actor_id
        )
        RETURNING * INTO v_saved;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object('id', v_saved.id::text, 'transaction_ref', v_saved.transaction_ref, 'status', v_saved.status)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_payment(
    p_payment_id UUID,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_ref TEXT;
BEGIN
    DELETE FROM public.partner_payment_events WHERE payment_id = p_payment_id;
    DELETE FROM public.partner_payments WHERE id = p_payment_id RETURNING transaction_ref INTO v_ref;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Payment record not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'deleted_payment_id', p_payment_id::text, 'transaction_ref', v_ref);
END;
$$;

-- ---------------------------------------------------------------------------
-- 7. Provisioning Outbox, Settings & Audit Log CRUD
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_outbox(
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'outbox_id', p_payload ->> 'id', '')), '')::uuid;
    v_partner_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'partner_id', '')), '')::uuid;
    v_app_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'application_id', '')), '')::uuid;
    v_task TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'task_type'), ''), 'welcome_invite'));
    v_status TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_payload ->> 'status'), ''), 'pending'));
    v_saved public.partner_provisioning_outbox%ROWTYPE;
BEGIN
    IF v_task NOT IN ('welcome_invite', 'central_identity_sync', 'federated_edge_sync') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid task_type');
    END IF;
    IF v_status NOT IN ('pending', 'processing', 'completed', 'failed', 'dead_letter') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid outbox status');
    END IF;

    IF v_id IS NOT NULL THEN
        UPDATE public.partner_provisioning_outbox
        SET task_type = v_task,
            status = v_status,
            attempts = COALESCE((p_payload ->> 'attempts')::int, CASE WHEN v_status = 'pending' THEN 0 ELSE attempts END),
            last_error = COALESCE(p_payload ->> 'last_error', CASE WHEN v_status = 'pending' THEN '' ELSE last_error END),
            payload = COALESCE(p_payload -> 'payload', payload),
            next_retry_at = CASE WHEN v_status = 'pending' THEN NOW() ELSE next_retry_at END,
            updated_at = NOW()
        WHERE id = v_id
        RETURNING * INTO v_saved;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Outbox item not found');
        END IF;
    ELSE
        IF v_partner_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid partner_id is required');
        END IF;
        INSERT INTO public.partner_provisioning_outbox (
            partner_id, application_id, task_type, payload, status, attempts, last_error, next_retry_at
        ) VALUES (
            v_partner_id, v_app_id, v_task, COALESCE(p_payload -> 'payload', '{}'::jsonb), v_status, 0,
            COALESCE(p_payload ->> 'last_error', ''), NOW()
        )
        ON CONFLICT (partner_id, task_type) DO UPDATE SET
            status = EXCLUDED.status,
            payload = CASE WHEN p_payload ? 'payload' THEN EXCLUDED.payload ELSE public.partner_provisioning_outbox.payload END,
            attempts = CASE WHEN EXCLUDED.status = 'pending' THEN 0 ELSE public.partner_provisioning_outbox.attempts END,
            last_error = EXCLUDED.last_error,
            next_retry_at = NOW(),
            updated_at = NOW()
        RETURNING * INTO v_saved;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', jsonb_build_object('id', v_saved.id::text, 'task_type', v_saved.task_type, 'status', v_saved.status)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_outbox(
    p_outbox_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_task TEXT;
BEGIN
    DELETE FROM public.partner_provisioning_outbox WHERE id = p_outbox_id RETURNING task_type INTO v_task;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Outbox item not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'deleted_outbox_id', p_outbox_id::text, 'task_type', v_task);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_setting(
    p_config_key TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_key TEXT := BTRIM(COALESCE(p_config_key, ''));
BEGIN
    DELETE FROM public.partner_onboarding_configs WHERE config_key = v_key;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Configuration key not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'deleted_key', v_key);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_upsert_audit_log(
    p_payload JSONB,
    p_actor_id UUID DEFAULT NULL,
    p_actor_email TEXT DEFAULT 'admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'log_id', p_payload ->> 'id', '')), '')::uuid;
    v_app_id UUID := NULLIF(BTRIM(COALESCE(p_payload ->> 'application_id', '')), '')::uuid;
    v_saved public.partner_status_history%ROWTYPE;
BEGIN
    IF v_id IS NOT NULL THEN
        UPDATE public.partner_status_history
        SET reason = COALESCE(p_payload ->> 'reason', reason),
            is_public = COALESCE((p_payload ->> 'is_public')::boolean, is_public),
            previous_status = COALESCE(NULLIF(p_payload ->> 'previous_status', ''), previous_status),
            new_status = COALESCE(NULLIF(p_payload ->> 'new_status', ''), new_status)
        WHERE id = v_id
        RETURNING * INTO v_saved;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Audit log entry not found');
        END IF;
    ELSE
        IF v_app_id IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Valid application_id is required');
        END IF;
        INSERT INTO public.partner_status_history (
            application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public
        ) VALUES (
            v_app_id,
            COALESCE(p_payload ->> 'previous_status', 'MANUAL_NOTE'),
            COALESCE(NULLIF(p_payload ->> 'new_status', ''), 'MANUAL_NOTE'),
            p_actor_id,
            COALESCE(NULLIF(p_actor_email, ''), 'admin'),
            'platform_admin',
            COALESCE(p_payload ->> 'reason', 'Manual admin audit note'),
            COALESCE((p_payload ->> 'is_public')::boolean, TRUE)
        )
        RETURNING * INTO v_saved;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', jsonb_build_object('id', v_saved.id::text));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_admin_delete_audit_log(
    p_log_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    DELETE FROM public.partner_status_history WHERE id = p_log_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Audit log entry not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'deleted_log_id', p_log_id::text);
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
        SELECT h.id::text AS id, h.application_id::text AS application_id, a.application_code,
               h.previous_status, h.new_status, h.actor_email, h.actor_role, h.reason, h.is_public, h.created_at
        FROM public.partner_status_history h
        JOIN public.partner_applications a ON a.id = h.application_id
        ORDER BY h.created_at DESC
        LIMIT 150
    ) q;
$$;

REVOKE ALL ON FUNCTION public.fn_partner_admin_upsert_application(JSONB, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_application(UUID, BOOLEAN, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_upsert_kyc(JSONB, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_kyc(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_upsert_loan(JSONB, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_loan(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_zone(UUID, BOOLEAN, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_plan(UUID, BOOLEAN, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_plan_version(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_upsert_payment(JSONB, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_payment(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_upsert_outbox(JSONB) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_outbox(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_setting(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_upsert_audit_log(JSONB, UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_partner_admin_delete_audit_log(UUID) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.fn_partner_admin_list_applications(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_application(JSONB, UUID, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_application(UUID, BOOLEAN, UUID, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_kyc(JSONB, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_kyc(UUID, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_loan(JSONB, UUID, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_loan(UUID, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_zone(UUID, BOOLEAN, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_plan(UUID, BOOLEAN, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_plan_version(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_payment(JSONB, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_payment(UUID, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_outbox(JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_outbox(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_setting(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_upsert_audit_log(JSONB, UUID, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_delete_audit_log(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_admin_audit_logs() TO postgres, service_role;

CREATE OR REPLACE FUNCTION public.fn_activate_partner_from_application(
    p_app_id UUID,
    p_actor_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_app public.partner_applications%ROWTYPE;
    v_plan public.partner_plans%ROWTYPE;
    v_sub_plan public.subscription_plans%ROWTYPE;
    v_kyc public.partner_kyc_records%ROWTYPE;
    v_prereq JSONB := '{}'::jsonb;
    v_partner_id UUID;
    v_partner_code TEXT;
    v_license_key TEXT;
    v_company TEXT;
    v_owner TEXT;
    v_zone_id UUID;
    v_existing_paid BOOLEAN := FALSE;
    v_loan_approved BOOLEAN := FALSE;
    v_created_by_master UUID;
    v_full_address TEXT;
    v_sub_plan_code TEXT;
    v_sub_id UUID;
    v_unit_price NUMERIC(12,2);
    v_pay_rec public.partner_payments%ROWTYPE;
    v_region TEXT;
    v_city TEXT;
    v_state TEXT;
    v_country TEXT;
    v_pincode TEXT;
    v_phone TEXT;
    v_email TEXT;
BEGIN
    SELECT * INTO v_app FROM public.partner_applications WHERE id = p_app_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner application not found');
    END IF;

    SELECT config_value INTO v_prereq FROM public.partner_onboarding_configs WHERE config_key = 'activation_prerequisites' LIMIT 1;
    SELECT * INTO v_kyc FROM public.partner_kyc_records WHERE application_id = p_app_id LIMIT 1;

    IF v_app.status = 'ACTIVE' AND v_app.partner_id IS NOT NULL THEN
        SELECT license_key INTO v_license_key FROM public.partner_licenses WHERE partner_id = v_app.partner_id LIMIT 1;
        RETURN jsonb_build_object(
            'success', TRUE,
            'idempotent', TRUE,
            'partner_id', v_app.partner_id,
            'partner_code', v_app.partner_code,
            'license_key', COALESCE(v_license_key, ''),
            'status', 'ACTIVE',
            'activated_at', v_app.activated_at
        );
    END IF;

    IF COALESCE((v_prereq ->> 'require_email_verified')::boolean, TRUE) AND NOT v_app.email_verified THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Email verification prerequisite not completed');
    END IF;
    IF COALESCE((v_prereq ->> 'require_mobile_verified')::boolean, FALSE) AND NOT v_app.phone_verified THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Mobile OTP verification prerequisite not completed');
    END IF;
    IF COALESCE((v_prereq ->> 'require_agreement_accepted')::boolean, TRUE) AND (NOT v_app.terms_accepted OR NOT v_app.declarations_accepted) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner terms and declarations not accepted');
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM public.partner_payments
        WHERE application_id = p_app_id AND status = 'successful'
    ) INTO v_existing_paid;

    SELECT EXISTS (
        SELECT 1 FROM public.partner_loan_applications
        WHERE application_id = p_app_id AND status = 'APPROVED'
    ) INTO v_loan_approved;

    IF v_app.funding_type = 'self_funded' AND NOT v_existing_paid THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Verified self-funded payment is required before partner activation');
    END IF;
    IF v_app.funding_type = 'loan' AND NOT v_loan_approved AND NOT v_existing_paid THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Loan financing approval is required before partner activation');
    END IF;

    SELECT * INTO v_plan FROM public.partner_plans WHERE LOWER(code) = LOWER(v_app.plan_code) LIMIT 1;
    SELECT id INTO v_created_by_master FROM public.master_users WHERE id = p_actor_id LIMIT 1;
    v_company := COALESCE(NULLIF(BTRIM(v_app.legal_business_name), ''), NULLIF(BTRIM(v_app.full_name), ''), 'Partner Portal');
    v_owner := COALESCE(NULLIF(BTRIM(v_app.authorized_representative), ''), NULLIF(BTRIM(v_app.full_name), ''), v_company);
    v_city := COALESCE(NULLIF(BTRIM(v_app.city), ''), NULLIF(BTRIM(v_app.district), ''), NULLIF(BTRIM(v_app.zone_city), ''), '');
    v_state := COALESCE(NULLIF(BTRIM(v_app.state), ''), NULLIF(BTRIM(v_app.zone_state), ''), '');
    v_country := COALESCE(NULLIF(BTRIM(v_app.country), ''), NULLIF(BTRIM(v_app.zone_country), ''), 'India');
    v_pincode := COALESCE(NULLIF(BTRIM(v_app.pincode), ''), NULLIF(BTRIM(v_app.zone_pincode), ''), '');
    v_region := COALESCE(NULLIF(BTRIM(v_state), ''), 'IN-NORTH');
    v_phone := COALESCE(NULLIF(BTRIM(v_app.phone), ''), '');
    v_email := LOWER(BTRIM(COALESCE(v_app.email, '')));
    v_full_address := CONCAT_WS(', ',
        NULLIF(BTRIM(v_app.address), ''),
        NULLIF(v_city, ''),
        NULLIF(v_state, ''),
        NULLIF(v_country, ''),
        NULLIF(v_pincode, '')
    );

    SELECT id, partner_code INTO v_partner_id, v_partner_code
    FROM public.master_partners
    WHERE LOWER(owner_email) = v_email AND deleted_at IS NULL
    LIMIT 1;

    IF v_partner_id IS NULL THEN
        v_partner_code := COALESCE(
            NULLIF(v_app.partner_code, ''),
            'ESH-PART-' || to_char(NOW(), 'YYYY') || '-' || LPAD(((floor(random() * 9000) + 1000))::text, 4, '0')
        );
        INSERT INTO public.master_partners (
            partner_code, company_name, legal_name, owner_name, owner_email, owner_phone,
            contact_email, contact_phone, address, city, state, country, pincode,
            status, plan_code, billing_cycle, max_institutes_quota, max_students_quota,
            revenue_share_pct, monthly_base_fee, region, gst_number,
            branding_json, created_by
        ) VALUES (
            v_partner_code,
            v_company,
            v_company,
            v_owner,
            v_email,
            v_phone,
            v_email,
            v_phone,
            COALESCE(NULLIF(v_full_address, ''), v_country),
            v_city,
            v_state,
            v_country,
            v_pincode,
            'active',
            COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'),
            CASE WHEN v_plan.billing_model = 'monthly' THEN 'monthly' ELSE 'annual' END,
            COALESCE(v_plan.max_institutes, 25),
            COALESCE(v_plan.max_students, 15000),
            COALESCE(v_plan.default_revenue_share_pct, 20.00),
            COALESCE(v_plan.monthly_fee, 4999.00),
            v_region,
            BTRIM(v_app.gstin),
            jsonb_strip_nulls(jsonb_build_object(
                'partner_tier', COALESCE(v_plan.plan_tier, 'premium'),
                'primary_color', '#4F46E5',
                'zone_summary', v_app.zone_summary,
                'application_code', v_app.application_code,
                'contact_email', NULLIF(v_email, ''),
                'contact_phone', NULLIF(v_phone, ''),
                'address', NULLIF(v_full_address, ''),
                'city', NULLIF(v_city, ''),
                'state', NULLIF(v_state, ''),
                'country', NULLIF(v_country, ''),
                'pincode', NULLIF(v_pincode, '')
            )),
            v_created_by_master
        )
        RETURNING id INTO v_partner_id;
    ELSE
        UPDATE public.master_partners
        SET status = 'active',
            plan_code = COALESCE(v_plan.code, plan_code),
            max_institutes_quota = GREATEST(max_institutes_quota, COALESCE(v_plan.max_institutes, 25)),
            max_students_quota = GREATEST(max_students_quota, COALESCE(v_plan.max_students, 15000)),
            region = COALESCE(NULLIF(region, ''), v_region),
            owner_phone = COALESCE(NULLIF(owner_phone, ''), v_phone),
            contact_email = COALESCE(NULLIF(contact_email, ''), v_email),
            contact_phone = COALESCE(NULLIF(contact_phone, ''), v_phone),
            address = COALESCE(NULLIF(address, ''), v_full_address),
            city = COALESCE(NULLIF(city, ''), v_city),
            state = COALESCE(NULLIF(state, ''), v_state),
            country = COALESCE(NULLIF(country, ''), v_country),
            pincode = COALESCE(NULLIF(pincode, ''), v_pincode),
            branding_json = COALESCE(branding_json, '{}'::jsonb) || jsonb_strip_nulls(jsonb_build_object(
                'contact_email', NULLIF(v_email, ''),
                'contact_phone', NULLIF(v_phone, ''),
                'address', NULLIF(v_full_address, ''),
                'city', NULLIF(v_city, ''),
                'state', NULLIF(v_state, ''),
                'country', NULLIF(v_country, ''),
                'pincode', NULLIF(v_pincode, '')
            )),
            updated_at = NOW()
        WHERE id = v_partner_id;
    END IF;

    INSERT INTO public.institutes (
        id, name, institute_code, address, phone, institute_email,
        owner_name, owner_email, board, subscription_status, branding,
        academic_config, activated_at, created_by
    ) VALUES (
        v_partner_id, v_company, v_partner_code, v_full_address, v_phone, v_email,
        v_owner, v_email, v_region, 'active',
        jsonb_strip_nulls(jsonb_build_object(
            'primary_color', '#4F46E5',
            'partner_tier', COALESCE(v_plan.plan_tier, 'premium'),
            'application_code', v_app.application_code,
            'contact_email', NULLIF(v_email, ''),
            'contact_phone', NULLIF(v_phone, ''),
            'address', NULLIF(v_full_address, '')
        )),
        jsonb_build_object(
            'legal_name', v_company,
            'gst_number', BTRIM(v_app.gstin),
            'udise_affiliation', BTRIM(v_app.gstin),
            'billing_email', v_email,
            'country', v_country,
            'region', v_region,
            'zone_summary', v_app.zone_summary,
            'max_institutes_quota', COALESCE(v_plan.max_institutes, 25),
            'max_students_quota', COALESCE(v_plan.max_students, 15000),
            'revenue_share_pct', COALESCE(v_plan.default_revenue_share_pct, 20.00),
            'academic_year', to_char(NOW(), 'YYYY') || '-' || LPAD(((EXTRACT(YEAR FROM NOW())::int + 1) % 100)::text, 2, '0')
        ),
        NOW(), v_created_by_master
    )
    ON CONFLICT (id) DO UPDATE SET
        address = COALESCE(NULLIF(BTRIM(public.institutes.address), ''), v_full_address),
        phone = COALESCE(NULLIF(BTRIM(public.institutes.phone), ''), v_phone),
        institute_email = COALESCE(NULLIF(BTRIM(public.institutes.institute_email), ''), v_email),
        board = COALESCE(NULLIF(BTRIM(public.institutes.board), ''), v_region),
        branding = COALESCE(public.institutes.branding, '{}'::jsonb) || EXCLUDED.branding,
        academic_config = COALESCE(public.institutes.academic_config, '{}'::jsonb) || EXCLUDED.academic_config,
        activated_at = COALESCE(public.institutes.activated_at, NOW()),
        updated_at = NOW();

    IF NOT EXISTS (SELECT 1 FROM public.partner_subscriptions WHERE partner_id = v_partner_id) THEN
        INSERT INTO public.partner_subscriptions (partner_id, plan_code, status, monthly_fee, revenue_share_pct, current_period_end)
        VALUES (
            v_partner_id,
            COALESCE(v_plan.code, 'edushamiit_premium'),
            'active',
            COALESCE(v_plan.monthly_fee, 0),
            COALESCE(v_plan.default_revenue_share_pct, 20.00),
            NOW() + INTERVAL '365 days'
        );
    END IF;

    v_sub_plan_code := CASE LOWER(COALESCE(v_plan.code, v_app.plan_code, ''))
        WHEN 'edushamiit_starter' THEN 'starter_partner'
        WHEN 'edushamiit_premium' THEN 'growth_partner'
        WHEN 'edushamiit_advance' THEN 'enterprise_partner'
        ELSE COALESCE(v_plan.code, v_app.plan_code, 'growth_partner')
    END;
    SELECT * INTO v_sub_plan FROM public.subscription_plans WHERE LOWER(code) = LOWER(v_sub_plan_code) LIMIT 1;
    IF NOT FOUND THEN
        SELECT * INTO v_sub_plan FROM public.subscription_plans WHERE is_active = TRUE ORDER BY sort_order ASC LIMIT 1;
    END IF;
    v_unit_price := COALESCE(v_plan.one_time_fee, v_plan.annual_fee, v_plan.monthly_fee, v_sub_plan.price_per_year, 0);

    INSERT INTO public.institute_subscriptions (
        institute_id, plan_id, plan_code, billing_cycle, status,
        current_period_start, current_period_end, grace_period_days, unit_price
    ) VALUES (
        v_partner_id, v_sub_plan.id, COALESCE(v_sub_plan.code, v_sub_plan_code),
        CASE WHEN v_plan.billing_model = 'monthly' THEN 'monthly' ELSE 'yearly' END,
        'active', NOW(), NOW() + INTERVAL '365 days', 7, v_unit_price
    )
    ON CONFLICT (institute_id) DO UPDATE SET
        plan_id = COALESCE(EXCLUDED.plan_id, public.institute_subscriptions.plan_id),
        plan_code = EXCLUDED.plan_code,
        status = 'active',
        unit_price = EXCLUDED.unit_price,
        updated_at = NOW()
    RETURNING id INTO v_sub_id;

    INSERT INTO public.institute_storage_usage (institute_id, file_storage_mb, db_size_mb, quota_mb)
    VALUES (v_partner_id, 0, 0, 25600)
    ON CONFLICT (institute_id) DO NOTHING;

    INSERT INTO public.system_configurations (institute_id, system_name, system_title, contact_email, contact_phone, contact_address)
    VALUES (
        v_partner_id,
        v_company,
        'Smart Management. Better Education.',
        NULLIF(v_email, ''),
        NULLIF(v_phone, ''),
        COALESCE(NULLIF(v_full_address, ''), v_country)
    )
    ON CONFLICT (institute_id) WHERE (institute_id IS NOT NULL) DO UPDATE SET
        contact_email = COALESCE(NULLIF(public.system_configurations.contact_email, ''), EXCLUDED.contact_email),
        contact_phone = COALESCE(NULLIF(public.system_configurations.contact_phone, ''), EXCLUDED.contact_phone),
        contact_address = COALESCE(NULLIF(public.system_configurations.contact_address, ''), EXCLUDED.contact_address),
        updated_at = NOW();

    INSERT INTO public.partner_module_entitlements (partner_id, module_key, enabled, max_seats)
    SELECT v_partner_id, m.val::text, TRUE, COALESCE(v_plan.max_students, 15000)
    FROM jsonb_array_elements_text(COALESCE(v_plan.product_access, '["edushamiit_erp"]'::jsonb)) AS m(val)
    ON CONFLICT (partner_id, module_key) DO UPDATE SET enabled = TRUE, updated_at = NOW();

    INSERT INTO public.partner_agreements (partner_id, document_type, version, status, signed_by_name, signed_by_email, signed_at)
    VALUES (v_partner_id, 'EduSHAMIIT Authorized Partner Agreement', 'v2.0', 'signed', v_owner, v_email, COALESCE(v_app.consent_timestamp, NOW()));

    IF v_app.terms_accepted AND v_app.declarations_accepted THEN
        INSERT INTO public.agreement_acceptances (
            institute_id, agreement_id, version_id, accepted_by_name, accepted_by_email, accepted_by_role, accepted_at
        )
        SELECT v_partner_id, sa.id, av.id, v_owner, v_email, 'partner_owner', COALESCE(v_app.consent_timestamp, NOW())
        FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.status = 'active' AND sa.is_mandatory = TRUE
        ON CONFLICT DO NOTHING;
    END IF;

    SELECT * INTO v_pay_rec
    FROM public.partner_payments
    WHERE application_id = p_app_id AND status = 'successful'
    ORDER BY COALESCE(paid_at, created_at) DESC
    LIMIT 1;
    IF v_pay_rec.id IS NOT NULL THEN
        INSERT INTO public.subscription_payments (
            institute_id, gateway, gateway_order_id, gateway_payment_id,
            idempotency_key, amount, currency, status, webhook_verified, created_at
        ) VALUES (
            v_partner_id,
            CASE LOWER(COALESCE(v_pay_rec.gateway_provider, v_pay_rec.gateway_name, 'razorpay'))
                WHEN 'zoho_payments' THEN 'zoho_payments'
                WHEN 'zoho' THEN 'zoho_payments'
                WHEN 'razorpay_smart_collect' THEN 'razorpay_smart_collect'
                WHEN 'smart_collect' THEN 'razorpay_smart_collect'
                WHEN 'upi' THEN 'upi'
                WHEN 'bank_transfer' THEN 'bank_transfer'
                ELSE 'razorpay'
            END,
            COALESCE(NULLIF(v_pay_rec.gateway_order_id, ''), v_pay_rec.transaction_ref),
            COALESCE(NULLIF(v_pay_rec.gateway_payment_id, ''), v_pay_rec.transaction_ref),
            'partner-pay:' || v_pay_rec.id::text,
            v_pay_rec.total_amount,
            COALESCE(NULLIF(v_pay_rec.currency, ''), 'INR'),
            'captured',
            TRUE,
            COALESCE(v_pay_rec.paid_at, v_pay_rec.created_at, NOW())
        )
        ON CONFLICT (idempotency_key) DO NOTHING;
    END IF;

    SELECT license_key INTO v_license_key FROM public.partner_licenses WHERE partner_id = v_partner_id LIMIT 1;
    IF v_license_key IS NULL THEN
        v_license_key := 'LIC-ESH-' || upper(substr(md5(v_partner_id::text || NOW()::text), 1, 10));
        INSERT INTO public.partner_licenses (license_key, partner_id, application_id, plan_code, plan_version, entitlements, status, expires_at)
        VALUES (
            v_license_key,
            v_partner_id,
            p_app_id,
            COALESCE(v_plan.code, v_app.plan_code, 'edushamiit_premium'),
            COALESCE(v_app.plan_version, 1),
            COALESCE(v_plan.limits_json, '{}'::jsonb) || jsonb_build_object('product_access', COALESCE(v_plan.product_access, '[]'::jsonb)),
            'active',
            NOW() + INTERVAL '365 days'
        );
    END IF;

    IF v_app.wants_dedicated_zone THEN
        v_zone_id := v_app.zone_id;
        IF v_zone_id IS NULL THEN
            INSERT INTO public.partner_zones (
                zone_code, zone_name, zone_type, country, state, district, city, pincode,
                coverage_radius_km, is_exclusive, availability_status, zone_surcharge,
                assigned_partner_id, assigned_application_id, created_by
            ) VALUES (
                'ZONE-' || upper(substr(md5(p_app_id::text), 1, 8)),
                COALESCE(NULLIF(v_app.zone_summary, ''), v_app.zone_state || ' ' || v_app.zone_pincode),
                v_app.zone_type,
                COALESCE(NULLIF(v_app.zone_country, ''), 'India'),
                COALESCE(v_app.zone_state, ''),
                COALESCE(v_app.zone_district, ''),
                COALESCE(v_app.zone_city, ''),
                COALESCE(v_app.zone_pincode, ''),
                COALESCE(v_app.coverage_radius_km, 50),
                COALESCE(v_plan.exclusive_zone_eligible, TRUE),
                'assigned',
                COALESCE(v_app.zone_surcharge, 0),
                v_partner_id,
                p_app_id,
                p_actor_id
            )
            ON CONFLICT (zone_code) DO UPDATE SET
                assigned_partner_id = v_partner_id,
                assigned_application_id = p_app_id,
                availability_status = 'assigned',
                updated_at = NOW()
            RETURNING id INTO v_zone_id;
        ELSE
            UPDATE public.partner_zones
            SET assigned_partner_id = v_partner_id,
                assigned_application_id = p_app_id,
                availability_status = 'assigned',
                updated_at = NOW()
            WHERE id = v_zone_id;
        END IF;
    END IF;

    UPDATE public.partner_applications
    SET status = 'ACTIVE',
        partner_id = v_partner_id,
        partner_code = v_partner_code,
        zone_id = COALESCE(v_zone_id, zone_id),
        submitted_at = COALESCE(submitted_at, NOW()),
        activated_at = COALESCE(activated_at, NOW()),
        updated_at = NOW()
    WHERE id = p_app_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'idempotent', FALSE,
        'partner_id', v_partner_id,
        'partner_code', v_partner_code,
        'license_key', v_license_key,
        'company_name', v_company,
        'owner_email', v_email,
        'owner_phone', v_phone,
        'address', v_full_address,
        'city', v_city,
        'state', v_state,
        'country', v_country,
        'pincode', v_pincode,
        'status', 'ACTIVE'
    );
END;
$$;

COMMIT;
