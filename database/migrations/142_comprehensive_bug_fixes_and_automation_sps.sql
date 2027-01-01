-- ============================================================================
-- Migration 142: Comprehensive Bug Fixes & Live Chat Automation Engine SPs
-- Fixes:
--   1. Business Partner Onboarding COI/GSTIN/MSME/Company PAN + Owner KYC fields
--   2. Contact Inbox visibility for Platform Owner/Admin roles
--   3. HR Recruitment Platform-User FK compatibility + Interviewers lookup SP
--   4. Live Chat Staff & Agents deduplication (app_roles 1-to-N join fix)
--   5. Live Chat Availability context & Visitor OTP verification SPs
--   6. Live Chat & AI Automation Engine stats, logs & recommended rules SPs
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 1. Partner Onboarding Business KYC & Tax Fields
-- ----------------------------------------------------------------------------
ALTER TABLE public.partner_applications
    ADD COLUMN IF NOT EXISTS msme_number TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_pan_masked TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_aadhaar_last4 TEXT DEFAULT '' NOT NULL;

ALTER TABLE public.partner_kyc_records
    ADD COLUMN IF NOT EXISTS msme_number TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_pan_masked TEXT DEFAULT '' NOT NULL,
    ADD COLUMN IF NOT EXISTS owner_aadhaar_last4 TEXT DEFAULT '' NOT NULL;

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
    v_country TEXT := COALESCE(NULLIF(BTRIM(p_payload ->> 'country'), ''), 'India');
    v_country_code TEXT := COALESCE(NULLIF(BTRIM(p_payload ->> 'country_code'), ''), 'IN');
    v_id_proof_type TEXT := COALESCE(NULLIF(BTRIM(p_payload ->> 'id_proof_type'), ''), CASE WHEN LOWER(v_country) = 'india' THEN 'Aadhaar' ELSE 'Passport' END);
    v_email TEXT := COALESCE(p_payload ->> 'email', '');
    v_phone TEXT := COALESCE(p_payload ->> 'phone', '');
    v_email_ver BOOLEAN := COALESCE((p_payload ->> 'email_verified')::boolean, FALSE);
    v_phone_ver BOOLEAN := COALESCE((p_payload ->> 'phone_verified')::boolean, FALSE);
    v_pan_masked TEXT := COALESCE(p_payload ->> 'pan_masked', '');
    v_tax_id_masked TEXT := COALESCE(p_payload ->> 'tax_id_masked', '');
    v_pan_hash TEXT := COALESCE(p_payload ->> 'pan_hash', '');
    v_adh_last4 TEXT := COALESCE(p_payload ->> 'aadhaar_last4', '');
    v_adh_hash TEXT := COALESCE(p_payload ->> 'aadhaar_hash', '');
    v_adh_tok TEXT := COALESCE(p_payload ->> 'aadhaar_token_ref', '');
    v_gstin TEXT := COALESCE(p_payload ->> 'gstin', '');
    v_bus_reg TEXT := COALESCE(p_payload ->> 'business_registration_number', '');
    v_msme TEXT := COALESCE(p_payload ->> 'msme_number', '');
    v_owner_pan_masked TEXT := COALESCE(NULLIF(p_payload ->> 'owner_pan_masked', ''), v_pan_masked);
    v_owner_adh_last4 TEXT := COALESCE(NULLIF(p_payload ->> 'owner_aadhaar_last4', ''), v_adh_last4);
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
        msme_number = COALESCE(NULLIF(v_msme, ''), msme_number),
        email = COALESCE(NULLIF(v_email, ''), email),
        phone = COALESCE(NULLIF(v_phone, ''), phone),
        email_verified = v_email_ver,
        phone_verified = v_phone_ver,
        address = COALESCE(p_payload ->> 'address', ''),
        country = v_country,
        country_code = v_country_code,
        id_proof_type = v_id_proof_type,
        state = COALESCE(p_payload ->> 'state', ''),
        district = COALESCE(p_payload ->> 'district', ''),
        city = COALESCE(p_payload ->> 'city', ''),
        pincode = COALESCE(p_payload ->> 'pincode', ''),
        pan_masked = COALESCE(NULLIF(v_pan_masked, ''), NULLIF(v_tax_id_masked, ''), pan_masked),
        tax_id_masked = COALESCE(NULLIF(v_tax_id_masked, ''), NULLIF(v_pan_masked, ''), tax_id_masked),
        aadhaar_last4 = COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4),
        owner_pan_masked = COALESCE(NULLIF(v_owner_pan_masked, ''), owner_pan_masked),
        owner_aadhaar_last4 = COALESCE(NULLIF(v_owner_adh_last4, ''), owner_aadhaar_last4),
        declarations_accepted = COALESCE((p_payload ->> 'declarations_accepted')::boolean, FALSE),
        terms_accepted = COALESCE((p_payload ->> 'terms_accepted')::boolean, FALSE),
        consent_timestamp = CASE WHEN v_consent_ok THEN COALESCE(consent_timestamp, NOW()) ELSE consent_timestamp END,
        current_step = GREATEST(COALESCE(current_step, 1), v_target_step),
        updated_at = NOW()
    WHERE id = p_app_id
    RETURNING * INTO v_updated;

    IF v_pan_masked <> '' OR v_tax_id_masked <> '' OR v_adh_last4 <> '' OR v_gstin <> '' OR v_bus_reg <> '' OR v_msme <> '' OR v_owner_pan_masked <> '' OR v_owner_adh_last4 <> '' THEN
        INSERT INTO public.partner_kyc_records (
            application_id, registration_type, country, id_proof_type,
            pan_masked, tax_id_masked, pan_hash, pan_verified,
            aadhaar_last4, aadhaar_hash, aadhaar_token_ref, aadhaar_verified,
            gstin, gst_verified, business_reg_number, msme_number,
            owner_pan_masked, owner_aadhaar_last4, verification_status
        ) VALUES (
            p_app_id, v_reg_type, v_country, v_id_proof_type,
            COALESCE(NULLIF(v_pan_masked, ''), v_tax_id_masked),
            COALESCE(NULLIF(v_tax_id_masked, ''), v_pan_masked),
            v_pan_hash, (v_pan_masked <> '' OR v_tax_id_masked <> ''),
            v_adh_last4, COALESCE(NULLIF(v_adh_hash, ''), ''), v_adh_tok, (v_adh_last4 <> ''),
            v_gstin, (v_gstin <> ''), v_bus_reg, v_msme,
            v_owner_pan_masked, v_owner_adh_last4,
            CASE WHEN v_kyc_ok THEN 'under_review' ELSE 'pending' END
        )
        ON CONFLICT (application_id) DO UPDATE SET
            registration_type = EXCLUDED.registration_type,
            country = EXCLUDED.country,
            id_proof_type = EXCLUDED.id_proof_type,
            pan_masked = COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked),
            tax_id_masked = COALESCE(NULLIF(EXCLUDED.tax_id_masked, ''), public.partner_kyc_records.tax_id_masked),
            pan_hash = COALESCE(NULLIF(EXCLUDED.pan_hash, ''), public.partner_kyc_records.pan_hash),
            pan_verified = (COALESCE(NULLIF(EXCLUDED.pan_masked, ''), NULLIF(EXCLUDED.tax_id_masked, ''), public.partner_kyc_records.pan_masked) <> ''),
            aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.aadhaar_last4, ''), public.partner_kyc_records.aadhaar_last4),
            aadhaar_hash = COALESCE(NULLIF(EXCLUDED.aadhaar_hash, ''), public.partner_kyc_records.aadhaar_hash),
            gstin = EXCLUDED.gstin,
            gst_verified = EXCLUDED.gst_verified,
            business_reg_number = EXCLUDED.business_reg_number,
            msme_number = COALESCE(NULLIF(EXCLUDED.msme_number, ''), public.partner_kyc_records.msme_number),
            owner_pan_masked = COALESCE(NULLIF(EXCLUDED.owner_pan_masked, ''), public.partner_kyc_records.owner_pan_masked),
            owner_aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.owner_aadhaar_last4, ''), public.partner_kyc_records.owner_aadhaar_last4),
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

REVOKE ALL ON FUNCTION public.fn_partner_app_save_personal_kyc(UUID, JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_partner_app_save_personal_kyc(UUID, JSONB) TO postgres, service_role;


-- ----------------------------------------------------------------------------
-- 2. Contact Inbox SP: Include platform_owner / platform_admin / owner roles
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_contact_admin_get_inbox(
    p_institute_id uuid,
    p_actor_id uuid,
    p_actor_role text,
    p_filters jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql STABLE
AS $$
DECLARE
    v_role TEXT := LOWER(COALESCE(p_actor_role, ''));
    v_is_platform BOOLEAN := EXISTS (SELECT 1 FROM public.platform_users pu WHERE pu.id = p_actor_id AND pu.deleted_at IS NULL);
    v_view_all BOOLEAN := v_is_platform OR v_role IN (
        'super_admin', 'admin', 'director', 'principal',
        'platform_owner', 'owner', 'platform_admin', 'platform_super_admin', 'operations', 'support'
    );
    v_eff_inst UUID := COALESCE(p_institute_id, (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1));
    v_tab TEXT := UPPER(COALESCE(NULLIF(p_filters->>'tab', ''), 'ALL'));
    v_status TEXT := NULLIF(TRIM(COALESCE(p_filters->>'status', '')), '');
    v_priority TEXT := NULLIF(TRIM(COALESCE(p_filters->>'priority', '')), '');
    v_category TEXT := NULLIF(UPPER(TRIM(COALESCE(p_filters->>'category_code', ''))), '');
    v_dept TEXT := NULLIF(UPPER(TRIM(COALESCE(p_filters->>'department_code', ''))), '');
    v_campus_id UUID := NULLIF(p_filters->>'campus_id', '')::UUID;
    v_channel TEXT := NULLIF(TRIM(COALESCE(p_filters->>'source_channel', '')), '');
    v_sla_status TEXT := NULLIF(TRIM(COALESCE(p_filters->>'sla_status', '')), '');
    v_assigned_to TEXT := NULLIF(TRIM(COALESCE(p_filters->>'assigned_to', '')), '');
    v_search TEXT := NULLIF(TRIM(COALESCE(p_filters->>'search', '')), '');
    v_date_from TIMESTAMPTZ := NULLIF(p_filters->>'date_from', '')::TIMESTAMPTZ;
    v_date_to TIMESTAMPTZ := NULLIF(p_filters->>'date_to', '')::TIMESTAMPTZ;
    v_include_archived BOOLEAN := COALESCE((p_filters->>'include_archived')::BOOLEAN, FALSE);
    v_sort_by TEXT := LOWER(COALESCE(NULLIF(p_filters->>'sort_by', ''), 'created_at'));
    v_sort_order TEXT := LOWER(COALESCE(NULLIF(p_filters->>'sort_order', ''), 'desc'));
    v_page INTEGER := GREATEST(COALESCE((p_filters->>'page')::INTEGER, 1), 1);
    v_page_size INTEGER := LEAST(GREATEST(COALESCE((p_filters->>'page_size')::INTEGER, 10), 1), 100);
    v_offset INTEGER := (v_page - 1) * v_page_size;
    v_kpis JSONB;
    v_rows JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    SELECT jsonb_build_object(
        'total', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam),
        'new_count', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.status IN ('New', 'new', 'Pending')),
        'assigned_to_me', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.assigned_to = p_actor_id),
        'in_progress', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.status IN ('Assigned', 'In Progress', 'Reopened')),
        'waiting_for_response', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.status = 'Waiting for Response'),
        'resolved', COUNT(*) FILTER (WHERE NOT cq.is_archived AND cq.status IN ('Resolved', 'Closed')),
        'spam', COUNT(*) FILTER (WHERE cq.is_spam OR cq.status = 'Spam'),
        'unassigned', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.assigned_to IS NULL AND cq.status NOT IN ('Resolved', 'Closed')),
        'overdue', COUNT(*) FILTER (WHERE NOT cq.is_archived AND NOT cq.is_spam AND cq.status NOT IN ('Resolved', 'Closed') AND cq.resolution_due_at < NOW())
    )
    INTO v_kpis
    FROM public.contact_queries cq
    WHERE (p_institute_id IS NULL OR cq.institute_id = p_institute_id OR (v_is_platform AND cq.institute_id = v_eff_inst))
      AND (v_view_all OR cq.assigned_to = p_actor_id);

    WITH filtered AS (
        SELECT
            cq.*,
            COALESCE(ap.full_name, pu.full_name, NULLIF(cq.assigned_team, '')) AS assignee_display,
            COALESCE(ap.avatar_url, pu.avatar_url) AS assignee_avatar,
            c.name AS campus_name,
            COALESCE(cat_lv.value_name, cq.category_code) AS category_label,
            COALESCE(dept_lv.value_name, cq.department_code) AS department_label,
            (SELECT COUNT(*) FROM public.contact_enquiry_attachments a WHERE a.query_id = cq.id) AS attachment_count,
            CASE
                WHEN cq.status IN ('Resolved', 'Closed') THEN 'Met'
                WHEN cq.resolution_due_at IS NOT NULL AND cq.resolution_due_at < NOW() THEN 'Overdue'
                WHEN cq.resolution_due_at IS NOT NULL AND cq.resolution_due_at <= (NOW() + INTERVAL '4 hours') THEN 'Due Soon'
                ELSE COALESCE(cq.sla_status, 'On Track')
            END AS computed_sla_status
        FROM public.contact_queries cq
        LEFT JOIN public.profiles ap ON ap.id = cq.assigned_to
        LEFT JOIN public.platform_users pu ON pu.id = cq.assigned_to
        LEFT JOIN public.campuses c ON c.id = cq.campus_id
        LEFT JOIN LATERAL (
            SELECT lv.value_name
            FROM public.lookup_keys lk
            JOIN public.lookup_values lv ON lv.lookup_key_id = lk.id
            WHERE lk.institute_id = cq.institute_id
              AND lk.key_code = 'CONTACT_ENQUIRY_CATEGORY'
              AND lk.deleted_at IS NULL
              AND lv.deleted_at IS NULL
              AND UPPER(lv.value_code) = UPPER(COALESCE(cq.category_code, ''))
            LIMIT 1
        ) cat_lv ON TRUE
        LEFT JOIN LATERAL (
            SELECT lv.value_name
            FROM public.lookup_keys lk
            JOIN public.lookup_values lv ON lv.lookup_key_id = lk.id
            WHERE lk.institute_id = cq.institute_id
              AND lk.key_code = 'DEPARTMENT'
              AND lk.deleted_at IS NULL
              AND lv.deleted_at IS NULL
              AND UPPER(lv.value_code) = UPPER(COALESCE(cq.department_code, ''))
            LIMIT 1
        ) dept_lv ON TRUE
        WHERE (p_institute_id IS NULL OR cq.institute_id = p_institute_id OR (v_is_platform AND cq.institute_id = v_eff_inst))
          AND (v_view_all OR cq.assigned_to = p_actor_id)
          AND (v_include_archived OR cq.is_archived = FALSE)
          AND (
              v_tab = 'ALL' AND NOT cq.is_spam AND cq.status <> 'Spam'
              OR v_tab = 'NEW' AND NOT cq.is_spam AND cq.status IN ('New', 'new', 'Pending')
              OR v_tab = 'ASSIGNED_TO_ME' AND NOT cq.is_spam AND cq.assigned_to = p_actor_id
              OR v_tab = 'IN_PROGRESS' AND NOT cq.is_spam AND cq.status IN ('Assigned', 'In Progress', 'Reopened')
              OR v_tab = 'WAITING' AND NOT cq.is_spam AND cq.status = 'Waiting for Response'
              OR v_tab = 'RESOLVED' AND cq.status IN ('Resolved', 'Closed')
              OR v_tab = 'SPAM' AND (cq.is_spam OR cq.status = 'Spam')
              OR v_tab = 'OVERDUE' AND NOT cq.is_spam AND cq.status NOT IN ('Resolved', 'Closed') AND cq.resolution_due_at < NOW()
              OR v_tab = 'UNASSIGNED' AND NOT cq.is_spam AND cq.assigned_to IS NULL AND cq.status NOT IN ('Resolved', 'Closed')
          )
          AND (v_status IS NULL OR LOWER(cq.status) = LOWER(v_status))
          AND (v_priority IS NULL OR LOWER(cq.priority) = LOWER(v_priority))
          AND (v_category IS NULL OR UPPER(COALESCE(cq.category_code, '')) = v_category)
          AND (v_dept IS NULL OR UPPER(COALESCE(cq.department_code, '')) = v_dept)
          AND (v_campus_id IS NULL OR cq.campus_id = v_campus_id)
          AND (v_channel IS NULL OR LOWER(COALESCE(cq.source_channel, '')) = LOWER(v_channel))
          AND (v_assigned_to IS NULL OR (
                (v_assigned_to = 'UNASSIGNED' AND cq.assigned_to IS NULL)
                OR (v_assigned_to = 'ME' AND cq.assigned_to = p_actor_id)
                OR (cq.assigned_to::TEXT = v_assigned_to)
          ))
          AND (v_date_from IS NULL OR cq.created_at >= v_date_from)
          AND (v_date_to IS NULL OR cq.created_at <= v_date_to)
          AND (v_search IS NULL OR (
                cq.full_name ILIKE ('%' || v_search || '%')
                OR cq.email ILIKE ('%' || v_search || '%')
                OR COALESCE(cq.mobile_number, '') ILIKE ('%' || v_search || '%')
                OR COALESCE(cq.reference_number, '') ILIKE ('%' || v_search || '%')
                OR cq.subject ILIKE ('%' || v_search || '%')
                OR cq.message ILIKE ('%' || v_search || '%')
          ))
    ),
    sla_filtered AS (
        SELECT * FROM filtered
        WHERE (v_sla_status IS NULL OR LOWER(computed_sla_status) = LOWER(v_sla_status))
    ),
    numbered AS (
        SELECT *, COUNT(*) OVER() AS total_cnt
        FROM sla_filtered
        ORDER BY
            CASE WHEN v_sort_by = 'full_name' AND v_sort_order = 'asc' THEN LOWER(COALESCE(full_name, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by = 'full_name' AND v_sort_order = 'desc' THEN LOWER(COALESCE(full_name, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by = 'subject' AND v_sort_order = 'asc' THEN LOWER(COALESCE(subject, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by = 'subject' AND v_sort_order = 'desc' THEN LOWER(COALESCE(subject, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('department', 'department_code', 'department_label') AND v_sort_order = 'asc' THEN LOWER(COALESCE(department_label, department_code, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('department', 'department_code', 'department_label') AND v_sort_order = 'desc' THEN LOWER(COALESCE(department_label, department_code, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('assigned_to', 'assignee', 'assignee_display') AND v_sort_order = 'asc' THEN LOWER(COALESCE(assignee_display, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('assigned_to', 'assignee', 'assignee_display') AND v_sort_order = 'desc' THEN LOWER(COALESCE(assignee_display, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by = 'priority' AND v_sort_order = 'asc' THEN (CASE priority WHEN 'Urgent' THEN 4 WHEN 'High' THEN 3 WHEN 'Medium' THEN 2 ELSE 1 END) END ASC NULLS LAST,
            CASE WHEN v_sort_by = 'priority' AND v_sort_order = 'desc' THEN (CASE priority WHEN 'Urgent' THEN 4 WHEN 'High' THEN 3 WHEN 'Medium' THEN 2 ELSE 1 END) END DESC NULLS LAST,
            CASE WHEN v_sort_by = 'status' AND v_sort_order = 'asc' THEN LOWER(COALESCE(status, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by = 'status' AND v_sort_order = 'desc' THEN LOWER(COALESCE(status, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('sla', 'sla_status') AND v_sort_order = 'asc' THEN LOWER(COALESCE(computed_sla_status, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('sla', 'sla_status') AND v_sort_order = 'desc' THEN LOWER(COALESCE(computed_sla_status, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('channel', 'source_channel') AND v_sort_order = 'asc' THEN LOWER(COALESCE(source_channel, '')) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('channel', 'source_channel') AND v_sort_order = 'desc' THEN LOWER(COALESCE(source_channel, '')) END DESC NULLS LAST,
            CASE WHEN v_sort_by IN ('updated_at', 'last_updated') AND v_sort_order = 'asc' THEN COALESCE(updated_at, created_at) END ASC NULLS LAST,
            CASE WHEN v_sort_by IN ('updated_at', 'last_updated') AND v_sort_order = 'desc' THEN COALESCE(updated_at, created_at) END DESC NULLS LAST,
            CASE WHEN v_sort_by = 'created_at' AND v_sort_order = 'asc' THEN created_at END ASC,
            created_at DESC
        LIMIT v_page_size OFFSET v_offset
    )
    SELECT
        COALESCE(MAX(total_cnt), 0),
        COALESCE(jsonb_agg(
            jsonb_build_object(
                'id', n.id,
                'institute_id', n.institute_id,
                'campus_id', n.campus_id,
                'campus_name', n.campus_name,
                'reference_number', n.reference_number,
                'full_name', n.full_name,
                'email', n.email,
                'country_code', n.country_code,
                'mobile_number', n.mobile_number,
                'category_code', n.category_code,
                'category_label', n.category_label,
                'department_code', n.department_code,
                'department_label', n.department_label,
                'subject', n.subject,
                'message', n.message,
                'status', CASE WHEN LOWER(COALESCE(n.status, '')) = 'new' THEN 'New' ELSE n.status END,
                'priority', COALESCE(NULLIF(n.priority, ''), 'Medium'),
                'source_channel', n.source_channel,
                'assigned_to', n.assigned_to,
                'assigned_team', n.assigned_team,
                'assignee_display', n.assignee_display,
                'sla_status', n.computed_sla_status,
                'first_response_due_at', n.first_response_due_at,
                'resolution_due_at', n.resolution_due_at,
                'first_responded_at', n.first_responded_at,
                'resolved_at', n.resolved_at,
                'attachment_count', n.attachment_count,
                'is_spam', n.is_spam,
                'is_archived', n.is_archived,
                'metadata', n.metadata,
                'created_at', n.created_at,
                'updated_at', n.updated_at
            )
        ), '[]'::jsonb)
    INTO v_total, v_rows
    FROM numbered n;

    RETURN jsonb_build_object(
        'success', TRUE,
        'kpis', v_kpis,
        'data', v_rows,
        'total', v_total,
        'page', v_page,
        'page_size', v_page_size
    );
END;
$$;


-- ----------------------------------------------------------------------------
-- 3. HR Recruitment & Scheduling Platform-User FK Compatibility
-- ----------------------------------------------------------------------------
ALTER TABLE IF EXISTS public.recruitment_interviews DROP CONSTRAINT IF EXISTS recruitment_interviews_created_by_fkey;
ALTER TABLE IF EXISTS public.recruitment_interview_panel DROP CONSTRAINT IF EXISTS recruitment_interview_panel_interviewer_id_fkey;
ALTER TABLE IF EXISTS public.recruitment_stage_history DROP CONSTRAINT IF EXISTS recruitment_stage_history_changed_by_fkey;
ALTER TABLE IF EXISTS public.recruitment_activity_logs DROP CONSTRAINT IF EXISTS recruitment_activity_logs_performed_by_fkey;
ALTER TABLE IF EXISTS public.notifications DROP CONSTRAINT IF EXISTS notifications_user_id_fkey;
ALTER TABLE IF EXISTS public.schedules DROP CONSTRAINT IF EXISTS schedules_created_by_fkey;
ALTER TABLE IF EXISTS public.schedules DROP CONSTRAINT IF EXISTS schedules_organizer_id_fkey;
ALTER TABLE IF EXISTS public.schedule_participants DROP CONSTRAINT IF EXISTS schedule_participants_user_id_fkey;
ALTER TABLE IF EXISTS public.live_chat_automation_rules DROP CONSTRAINT IF EXISTS live_chat_automation_rules_created_by_fkey;
ALTER TABLE IF EXISTS public.live_chat_automation_rules DROP CONSTRAINT IF EXISTS live_chat_automation_rules_updated_by_fkey;

CREATE OR REPLACE FUNCTION public.fn_hr_get_interviewers(
    p_institute_id UUID,
    p_query TEXT DEFAULT NULL,
    p_department TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql STABLE
AS $$
DECLARE
    v_term TEXT := NULLIF(TRIM(COALESCE(p_query, '')), '');
    v_dept TEXT := NULLIF(TRIM(COALESCE(p_department, '')), '');
    v_hq_id UUID := (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1);
    v_rows JSONB := '[]'::jsonb;
BEGIN
    WITH combined AS (
        SELECT p.id, p.full_name, p.email, p.role, p.department, p.designation, p.avatar_url
        FROM public.profiles p
        WHERE p.institute_id = p_institute_id
          AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent', 'student_parent')
          AND LOWER(COALESCE(p.status, 'active')) = 'active'
        UNION ALL
        SELECT pu.id, pu.full_name, pu.email,
               CASE WHEN pu.is_platform_owner THEN 'platform_owner' ELSE 'platform_admin' END AS role,
               pu.department, pu.designation, pu.avatar_url
        FROM public.platform_users pu
        WHERE p_institute_id = v_hq_id
          AND pu.deleted_at IS NULL
          AND LOWER(COALESCE(pu.status, 'active')) = 'active'
          AND LOWER(COALESCE(pu.email, '')) NOT LIKE '%@shamiit.test'
          AND NOT EXISTS (
              SELECT 1 FROM public.profiles p2
              WHERE p2.institute_id = p_institute_id
                AND (p2.id = pu.id OR LOWER(COALESCE(p2.email, '')) = LOWER(COALESCE(pu.email, '')))
          )
    ),
    dedup AS (
        SELECT DISTINCT ON (COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text))
            id, full_name, email, role, department, designation, avatar_url
        FROM combined
        ORDER BY COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text), id ASC
    )
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', d.id,
            'full_name', d.full_name,
            'email', d.email,
            'role', d.role,
            'department', d.department,
            'designation', d.designation,
            'avatar_url', d.avatar_url
        ) ORDER BY d.full_name ASC
    ), '[]'::jsonb)
    INTO v_rows
    FROM dedup d
    WHERE (v_term IS NULL OR (
        COALESCE(d.full_name, '') ILIKE '%' || v_term || '%'
        OR COALESCE(d.email, '') ILIKE '%' || v_term || '%'
        OR COALESCE(d.department, '') ILIKE '%' || v_term || '%'
        OR COALESCE(d.designation, '') ILIKE '%' || v_term || '%'
        OR COALESCE(d.role, '') ILIKE '%' || v_term || '%'
    ))
      AND (v_dept IS NULL OR LOWER(v_dept) = 'all' OR d.department = v_dept);

    RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION public.fn_hr_get_interviewers(UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_hr_get_interviewers(UUID, TEXT, TEXT) TO postgres, service_role;


-- ----------------------------------------------------------------------------
-- 4. Live Chat Agents, Staff, Teams & Lookups Deduplication
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_lc_admin_get_agents_and_teams(
    p_institute_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_eff_inst UUID := COALESCE(p_institute_id, (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1));
    v_hq_id UUID := (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1);
    v_agents JSONB := '[]'::jsonb;
    v_staff JSONB := '[]'::jsonb;
    v_teams JSONB := '[]'::jsonb;
    v_roles JSONB := '[]'::jsonb;
    v_depts JSONB := '[]'::jsonb;
    v_avail JSONB := '[]'::jsonb;
BEGIN
    WITH directory_users AS (
        SELECT p.id, p.full_name, p.email, p.role, p.institute_id, 1 AS src_prio
        FROM public.profiles p
        WHERE (v_eff_inst IS NULL OR p.institute_id = v_eff_inst)
          AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent', 'student_parent')
          AND LOWER(COALESCE(p.status, 'active')) = 'active'
        UNION ALL
        SELECT pu.id, pu.full_name, pu.email,
               CASE WHEN pu.is_platform_owner THEN 'platform_owner' ELSE 'platform_admin' END AS role,
               v_hq_id AS institute_id, 2 AS src_prio
        FROM public.platform_users pu
        WHERE v_eff_inst = v_hq_id
          AND pu.deleted_at IS NULL
          AND LOWER(COALESCE(pu.status, 'active')) = 'active'
          AND LOWER(COALESCE(pu.email, '')) NOT LIKE '%@shamiit.test'
          AND NOT EXISTS (
              SELECT 1 FROM public.profiles px
              WHERE (v_eff_inst IS NULL OR px.institute_id = v_eff_inst)
                AND (px.id = pu.id OR LOWER(COALESCE(px.email, '')) = LOWER(COALESCE(pu.email, '')))
          )
    ),
    dedup_users AS (
        SELECT DISTINCT ON (COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text))
            id, full_name, email, role, institute_id
        FROM directory_users
        ORDER BY COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text), src_prio ASC, id ASC
    ),
    dedup_profiles AS (
        SELECT DISTINCT ON (ap.profile_id)
            ap.*
        FROM public.live_chat_agent_profiles ap
        WHERE (v_eff_inst IS NULL OR COALESCE(ap.institute_id, v_eff_inst) = v_eff_inst)
        ORDER BY ap.profile_id, ap.is_enabled DESC, ap.updated_at DESC
    )
    SELECT COALESCE(jsonb_agg(sub.row_obj), '[]'::jsonb)
    INTO v_agents
    FROM (
        SELECT jsonb_build_object(
            'profile_id', u.id,
            'full_name', u.full_name,
            'email', u.email,
            'role', u.role,
            'role_label', COALESCE(NULLIF(TRIM(ar.display_name), ''), INITCAP(REPLACE(COALESCE(u.role, 'staff'), '_', ' '))),
            'availability', COALESCE(ap.availability, 'Offline'),
            'is_enabled', COALESCE(ap.is_enabled, FALSE),
            'max_concurrent_chats', COALESCE(ap.max_concurrent_chats, 5),
            'departments', COALESCE(ap.departments, '["GENERAL"]'::jsonb),
            'active_chats', COUNT(c.id) FILTER (WHERE c.status NOT IN ('Resolved', 'Closed')),
            'resolved_chats', COUNT(c.id) FILTER (WHERE c.status IN ('Resolved', 'Closed')),
            'avg_response_seconds', ROUND(COALESCE(AVG(EXTRACT(EPOCH FROM (c.first_response_at - c.created_at))) FILTER (WHERE c.first_response_at IS NOT NULL), 0)::NUMERIC, 1),
            'avg_rating', ROUND(COALESCE(AVG(c.csat_rating) FILTER (WHERE c.csat_rating IS NOT NULL), 0)::NUMERIC, 2)
        ) AS row_obj
        FROM dedup_profiles ap
        JOIN dedup_users u ON u.id = ap.profile_id
        LEFT JOIN LATERAL (
            SELECT ar2.display_name
            FROM public.app_roles ar2
            WHERE LOWER(ar2.name) = LOWER(u.role) OR UPPER(ar2.code) = UPPER(u.role)
            ORDER BY (ar2.institute_id = u.institute_id) DESC NULLS LAST,
                     (NULLIF(TRIM(ar2.display_name), '') IS NOT NULL) DESC
            LIMIT 1
        ) ar ON TRUE
        LEFT JOIN public.live_chat_conversations c
          ON c.assigned_agent_id = u.id
         AND (v_eff_inst IS NULL OR c.institute_id = v_eff_inst)
        GROUP BY u.id, u.full_name, u.email, u.role, ar.display_name, ap.availability, ap.is_enabled, ap.max_concurrent_chats, ap.departments
        ORDER BY ap.is_enabled DESC, u.full_name ASC
    ) sub;

    WITH directory_users AS (
        SELECT p.id, p.full_name, p.email, p.role, p.institute_id, 1 AS src_prio
        FROM public.profiles p
        WHERE (v_eff_inst IS NULL OR p.institute_id = v_eff_inst)
          AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent', 'student_parent')
          AND LOWER(COALESCE(p.status, 'active')) = 'active'
        UNION ALL
        SELECT pu.id, pu.full_name, pu.email,
               CASE WHEN pu.is_platform_owner THEN 'platform_owner' ELSE 'platform_admin' END AS role,
               v_hq_id AS institute_id, 2 AS src_prio
        FROM public.platform_users pu
        WHERE v_eff_inst = v_hq_id
          AND pu.deleted_at IS NULL
          AND LOWER(COALESCE(pu.status, 'active')) = 'active'
          AND LOWER(COALESCE(pu.email, '')) NOT LIKE '%@shamiit.test'
          AND NOT EXISTS (
              SELECT 1 FROM public.profiles px
              WHERE (v_eff_inst IS NULL OR px.institute_id = v_eff_inst)
                AND (px.id = pu.id OR LOWER(COALESCE(px.email, '')) = LOWER(COALESCE(pu.email, '')))
          )
    ),
    dedup_users AS (
        SELECT DISTINCT ON (COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text))
            id, full_name, email, role, institute_id
        FROM directory_users
        ORDER BY COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text), src_prio ASC, id ASC
    )
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'profile_id', u.id,
            'full_name', u.full_name,
            'email', u.email,
            'role', u.role,
            'role_label', COALESCE(NULLIF(TRIM(ar.display_name), ''), INITCAP(REPLACE(COALESCE(u.role, 'staff'), '_', ' '))),
            'is_assigned', (ap.profile_id IS NOT NULL),
            'is_enabled', COALESCE(ap.is_enabled, FALSE),
            'availability', COALESCE(ap.availability, 'Offline'),
            'max_concurrent_chats', COALESCE(ap.max_concurrent_chats, 5),
            'departments', COALESCE(ap.departments, '["GENERAL"]'::jsonb)
        ) ORDER BY (ap.profile_id IS NOT NULL) DESC, u.full_name ASC
    ), '[]'::jsonb)
    INTO v_staff
    FROM dedup_users u
    LEFT JOIN LATERAL (
        SELECT ar2.display_name
        FROM public.app_roles ar2
        WHERE LOWER(ar2.name) = LOWER(u.role) OR UPPER(ar2.code) = UPPER(u.role)
        ORDER BY (ar2.institute_id = u.institute_id) DESC NULLS LAST,
                 (NULLIF(TRIM(ar2.display_name), '') IS NOT NULL) DESC
        LIMIT 1
    ) ar ON TRUE
    LEFT JOIN LATERAL (
        SELECT ap2.profile_id, ap2.is_enabled, ap2.availability, ap2.max_concurrent_chats, ap2.departments
        FROM public.live_chat_agent_profiles ap2
        WHERE ap2.profile_id = u.id
          AND (v_eff_inst IS NULL OR COALESCE(ap2.institute_id, v_eff_inst) = v_eff_inst)
        ORDER BY ap2.is_enabled DESC, ap2.updated_at DESC
        LIMIT 1
    ) ap ON TRUE;

    SELECT COALESCE(jsonb_agg(sub.row_obj), '[]'::jsonb)
    INTO v_teams
    FROM (
        SELECT to_jsonb(t) || jsonb_build_object(
            'members', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'profile_id', mbr.id,
                            'full_name', mbr.full_name,
                            'role', mbr.role,
                            'role_label', COALESCE(NULLIF(TRIM(ar.display_name), ''), INITCAP(REPLACE(COALESCE(mbr.role, 'staff'), '_', ' '))),
                            'availability', COALESCE(ap.availability, 'Offline'),
                            'is_enabled', COALESCE(ap.is_enabled, FALSE)
                        ) ORDER BY mbr.full_name ASC
                    )
                    FROM (
                        SELECT DISTINCT ON (COALESCE(p.id, pu.id))
                            COALESCE(p.id, pu.id) AS id,
                            COALESCE(p.full_name, pu.full_name) AS full_name,
                            COALESCE(p.role, CASE WHEN pu.is_platform_owner THEN 'platform_owner' ELSE 'platform_admin' END) AS role,
                            COALESCE(p.institute_id, t.institute_id) AS institute_id
                        FROM public.live_chat_team_members tm
                        LEFT JOIN public.profiles p ON p.id = tm.profile_id
                        LEFT JOIN public.platform_users pu ON pu.id = tm.profile_id
                        WHERE tm.team_id = t.id
                          AND COALESCE(p.id, pu.id) IS NOT NULL
                    ) mbr
                    LEFT JOIN LATERAL (
                        SELECT ar2.display_name
                        FROM public.app_roles ar2
                        WHERE LOWER(ar2.name) = LOWER(mbr.role) OR UPPER(ar2.code) = UPPER(mbr.role)
                        ORDER BY (ar2.institute_id = mbr.institute_id) DESC NULLS LAST,
                                 (NULLIF(TRIM(ar2.display_name), '') IS NOT NULL) DESC
                        LIMIT 1
                    ) ar ON TRUE
                    LEFT JOIN public.live_chat_agent_profiles ap ON ap.profile_id = mbr.id
                ),
                '[]'::jsonb
            )
        ) AS row_obj
        FROM public.live_chat_teams t
        WHERE (v_eff_inst IS NULL OR t.institute_id = v_eff_inst)
        ORDER BY t.created_at ASC
    ) sub;

    SELECT COALESCE(jsonb_agg(sub.row_obj), '[]'::jsonb)
    INTO v_roles
    FROM (
        SELECT DISTINCT ON (UPPER(code))
            jsonb_build_object(
                'code', code,
                'name', name,
                'label', COALESCE(NULLIF(TRIM(display_name), ''), INITCAP(REPLACE(name, '_', ' ')))
            ) AS row_obj
        FROM public.app_roles
        WHERE LOWER(COALESCE(status, 'active')) = 'active'
          AND LOWER(name) NOT IN ('student', 'parent')
        ORDER BY UPPER(code), (NULLIF(TRIM(display_name), '') IS NOT NULL) DESC
    ) sub;

    v_depts := COALESCE(public.fn_get_standard_departments(v_eff_inst)->'data', '[]'::jsonb);
    v_avail := COALESCE(public.fn_get_lookup_by_code(v_eff_inst, 'CHAT_AGENT_AVAILABILITY', FALSE)->'values', '[]'::jsonb);

    RETURN jsonb_build_object(
        'success', TRUE,
        'agents', v_agents,
        'institute_staff', v_staff,
        'teams', v_teams,
        'roles', v_roles,
        'departments', v_depts,
        'availabilities', v_avail
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_lc_admin_get_lookups(
    p_institute_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_eff_inst UUID := COALESCE(p_institute_id, (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1));
    v_hq_id UUID := (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1);
    v_statuses JSONB;
    v_avail JSONB;
    v_strategies JSONB;
    v_kb_types JSONB;
    v_priorities JSONB;
    v_categories JSONB;
    v_languages JSONB;
    v_depts JSONB;
    v_roles JSONB := '[]'::jsonb;
    v_models JSONB := '[]'::jsonb;
    v_staff JSONB := '[]'::jsonb;
    v_lang_vals JSONB := '[]'::jsonb;
BEGIN
    v_statuses := COALESCE(public.fn_get_lookup_by_code(v_eff_inst, 'CHAT_CONVERSATION_STATUS', FALSE)->'values', '[]'::jsonb);
    v_avail := COALESCE(public.fn_get_lookup_by_code(v_eff_inst, 'CHAT_AGENT_AVAILABILITY', FALSE)->'values', '[]'::jsonb);
    v_strategies := COALESCE(public.fn_get_lookup_by_code(v_eff_inst, 'CHAT_ASSIGN_STRATEGY', FALSE)->'values', '[]'::jsonb);
    v_kb_types := COALESCE(public.fn_get_lookup_by_code(v_eff_inst, 'KB_CONTENT_TYPE', FALSE)->'values', '[]'::jsonb);
    v_priorities := COALESCE(public.fn_get_lookup_by_code(v_eff_inst, 'CONTACT_PRIORITY', FALSE)->'values', '[]'::jsonb);
    v_categories := COALESCE(public.fn_get_lookup_by_code(v_eff_inst, 'CONTACT_ENQUIRY_CATEGORY', FALSE)->'values', '[]'::jsonb);
    v_languages := COALESCE(public.fn_get_lookup_by_code(v_eff_inst, 'CONTACT_LANGUAGE', FALSE)->'values', '[]'::jsonb);
    v_depts := COALESCE(public.fn_get_standard_departments(v_eff_inst)->'data', '[]'::jsonb);

    v_lang_vals := v_languages;
    IF jsonb_array_length(v_lang_vals) = 0 THEN
        v_lang_vals := '[
            {"code": "English", "label": "English"},
            {"code": "Hindi", "label": "Hindi"},
            {"code": "Spanish", "label": "Spanish"},
            {"code": "French", "label": "French"}
        ]'::jsonb;
    END IF;

    SELECT COALESCE(jsonb_agg(sub.row_obj), '[]'::jsonb)
    INTO v_roles
    FROM (
        SELECT DISTINCT ON (UPPER(code))
            jsonb_build_object(
                'code', code,
                'name', name,
                'label', COALESCE(NULLIF(TRIM(display_name), ''), INITCAP(REPLACE(name, '_', ' ')))
            ) AS row_obj
        FROM public.app_roles
        WHERE LOWER(COALESCE(status, 'active')) = 'active'
          AND LOWER(name) NOT IN ('student', 'parent')
        ORDER BY UPPER(code), (NULLIF(TRIM(display_name), '') IS NOT NULL) DESC
    ) sub;

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', id,
            'provider_name', provider_name,
            'model_name', model_name,
            'display_name', display_name,
            'is_default', is_default
        ) ORDER BY is_default DESC, display_name ASC
    ), '[]'::jsonb)
    INTO v_models
    FROM public.ai_provider_configs
    WHERE is_enabled = TRUE;

    WITH staff_union AS (
        SELECT p.id, p.full_name, p.email, p.role, p.institute_id, 1 AS src_prio
        FROM public.profiles p
        WHERE (v_eff_inst IS NULL OR p.institute_id = v_eff_inst)
          AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent', 'student_parent')
          AND LOWER(COALESCE(p.status, 'active')) = 'active'
        UNION ALL
        SELECT pu.id, pu.full_name, pu.email,
               CASE WHEN pu.is_platform_owner THEN 'platform_owner' ELSE 'platform_admin' END AS role,
               v_hq_id AS institute_id, 2 AS src_prio
        FROM public.platform_users pu
        WHERE v_eff_inst = v_hq_id
          AND pu.deleted_at IS NULL
          AND LOWER(COALESCE(pu.status, 'active')) = 'active'
          AND LOWER(COALESCE(pu.email, '')) NOT LIKE '%@shamiit.test'
          AND NOT EXISTS (
              SELECT 1 FROM public.profiles px
              WHERE (v_eff_inst IS NULL OR px.institute_id = v_eff_inst)
                AND (px.id = pu.id OR LOWER(COALESCE(px.email, '')) = LOWER(COALESCE(pu.email, '')))
          )
    ),
    dedup_staff AS (
        SELECT DISTINCT ON (COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text))
            id, full_name, email, role, institute_id
        FROM staff_union
        ORDER BY COALESCE(NULLIF(LOWER(TRIM(email)), ''), id::text), src_prio ASC, id ASC
    )
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', s.id,
            'full_name', s.full_name,
            'email', s.email,
            'role', s.role,
            'role_label', COALESCE(NULLIF(TRIM(ar.display_name), ''), INITCAP(REPLACE(COALESCE(s.role, 'staff'), '_', ' ')))
        ) ORDER BY s.full_name ASC
    ), '[]'::jsonb)
    INTO v_staff
    FROM dedup_staff s
    LEFT JOIN LATERAL (
        SELECT ar2.display_name
        FROM public.app_roles ar2
        WHERE LOWER(ar2.name) = LOWER(s.role) OR UPPER(ar2.code) = UPPER(s.role)
        ORDER BY (ar2.institute_id = s.institute_id) DESC NULLS LAST,
                 (NULLIF(TRIM(ar2.display_name), '') IS NOT NULL) DESC
        LIMIT 1
    ) ar ON TRUE;

    RETURN jsonb_build_object(
        'success', TRUE,
        'statuses', v_statuses,
        'availabilities', v_avail,
        'strategies', v_strategies,
        'kb_types', v_kb_types,
        'priorities', v_priorities,
        'categories', v_categories,
        'departments', v_depts,
        'roles', v_roles,
        'languages', v_lang_vals,
        'kb_statuses', '[
            {"code": "PUBLISHED", "label": "Published"},
            {"code": "DRAFT", "label": "Draft"}
        ]'::jsonb,
        'identity_collection_modes', '[
            {"code": "BEFORE_HANDOVER", "label": "Collect Identity Before Handover"},
            {"code": "BEFORE_CHAT", "label": "Collect Identity Before Chat"},
            {"code": "OPTIONAL", "label": "Optional Identity"}
        ]'::jsonb,
        'ai_models', v_models,
        'staff', v_staff
    );
END;
$$;


-- ----------------------------------------------------------------------------
-- 5. Live Chat Availability & Visitor OTP Verification
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_lc_get_availability_context(
    p_institute_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_hq_id UUID := (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1);
    v_eff_inst UUID := COALESCE(p_institute_id, v_hq_id);
    v_cfg JSONB := '{}'::jsonb;
    v_agents JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(published_config, draft_config, '{}'::jsonb)
    INTO v_cfg
    FROM public.live_chat_configs
    WHERE institute_id = v_eff_inst
    LIMIT 1;

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'profile_id', sub.profile_id,
            'availability', sub.availability
        ) ORDER BY sub.profile_id ASC
    ), '[]'::jsonb)
    INTO v_agents
    FROM (
        SELECT DISTINCT ON (ap.profile_id)
            ap.profile_id,
            ap.availability
        FROM public.live_chat_agent_profiles ap
        WHERE ap.is_enabled = TRUE
          AND (
              ap.institute_id = v_eff_inst
              OR (v_eff_inst = v_hq_id AND ap.institute_id IS NULL)
          )
        ORDER BY ap.profile_id, ap.updated_at DESC
    ) sub;

    RETURN jsonb_build_object(
        'cfg', COALESCE(v_cfg, '{}'::jsonb),
        'agents', v_agents
    );
END;
$$;

CREATE TABLE IF NOT EXISTS public.live_chat_visitor_otps (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    institute_id UUID,
    conversation_id UUID REFERENCES public.live_chat_conversations(id) ON DELETE CASCADE,
    target_value TEXT NOT NULL,
    channel TEXT NOT NULL DEFAULT 'email',
    otp_hash TEXT NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '10 minutes'),
    verified_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_lc_visitor_otps_lookup
    ON public.live_chat_visitor_otps (LOWER(target_value), channel, created_at DESC);

ALTER TABLE public.live_chat_visitor_otps ENABLE ROW LEVEL SECURITY;
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE tablename = 'live_chat_visitor_otps' AND policyname = 'sr_full_live_chat_visitor_otps'
    ) THEN
        CREATE POLICY sr_full_live_chat_visitor_otps ON public.live_chat_visitor_otps TO service_role USING (true) WITH CHECK (true);
    END IF;
END $$;

CREATE OR REPLACE FUNCTION public.fn_lc_visitor_create_otp(
    p_institute_id UUID,
    p_conversation_id UUID,
    p_channel TEXT,
    p_target_value TEXT,
    p_otp_hash TEXT,
    p_ttl_seconds INTEGER DEFAULT 600
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_norm_target TEXT := LOWER(TRIM(COALESCE(p_target_value, '')));
    v_channel TEXT := LOWER(TRIM(COALESCE(p_channel, 'email')));
    v_recent_count INT := 0;
    v_row public.live_chat_visitor_otps%ROWTYPE;
BEGIN
    IF v_norm_target = '' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Target email or phone is required');
    END IF;

    SELECT COUNT(*) INTO v_recent_count
    FROM public.live_chat_visitor_otps
    WHERE LOWER(target_value) = v_norm_target
      AND channel = v_channel
      AND created_at > (NOW() - INTERVAL '45 seconds');

    IF v_recent_count > 0 THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 429, 'error', 'Please wait 45 seconds before requesting another OTP.');
    END IF;

    INSERT INTO public.live_chat_visitor_otps (
        institute_id, conversation_id, target_value, channel, otp_hash, expires_at
    ) VALUES (
        p_institute_id, p_conversation_id, v_norm_target, v_channel, p_otp_hash, NOW() + make_interval(secs => GREATEST(120, COALESCE(p_ttl_seconds, 600)))
    )
    RETURNING * INTO v_row;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_row.id::text,
        'expires_at', v_row.expires_at
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_lc_visitor_verify_otp(
    p_channel TEXT,
    p_target_value TEXT,
    p_otp_hash TEXT,
    p_conversation_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_norm_target TEXT := LOWER(TRIM(COALESCE(p_target_value, '')));
    v_channel TEXT := LOWER(TRIM(COALESCE(p_channel, 'email')));
    v_row public.live_chat_visitor_otps%ROWTYPE;
BEGIN
    SELECT * INTO v_row
    FROM public.live_chat_visitor_otps
    WHERE LOWER(target_value) = v_norm_target
      AND channel = v_channel
      AND (p_conversation_id IS NULL OR conversation_id IS NULL OR conversation_id = p_conversation_id)
      AND verified_at IS NULL
      AND expires_at > NOW()
    ORDER BY created_at DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'OTP expired or not found. Request a new code.');
    END IF;

    IF v_row.attempts >= 5 THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 429, 'error', 'Too many failed OTP attempts. Request a new verification code.');
    END IF;

    IF v_row.otp_hash <> p_otp_hash THEN
        UPDATE public.live_chat_visitor_otps
        SET attempts = attempts + 1
        WHERE id = v_row.id;
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid verification OTP code.');
    END IF;

    UPDATE public.live_chat_visitor_otps
    SET verified_at = NOW()
    WHERE id = v_row.id;

    IF COALESCE(p_conversation_id, v_row.conversation_id) IS NOT NULL THEN
        UPDATE public.live_chat_visitors v
        SET email = CASE WHEN v_channel = 'email' THEN v_norm_target ELSE v.email END,
            mobile_number = CASE WHEN v_channel IN ('mobile', 'phone', 'whatsapp') THEN TRIM(p_target_value) ELSE v.mobile_number END,
            metadata = COALESCE(v.metadata, '{}'::jsonb) || jsonb_build_object(
                'email_verified', CASE WHEN v_channel = 'email' THEN TRUE ELSE COALESCE((v.metadata->>'email_verified')::boolean, FALSE) END,
                'phone_verified', CASE WHEN v_channel IN ('mobile', 'phone', 'whatsapp') THEN TRUE ELSE COALESCE((v.metadata->>'phone_verified')::boolean, FALSE) END
            ),
            updated_at = NOW()
        FROM public.live_chat_conversations c
        WHERE c.id = COALESCE(p_conversation_id, v_row.conversation_id)
          AND c.visitor_id = v.id;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'verified', TRUE,
        'channel', v_channel,
        'target_value', v_norm_target
    );
END;
$$;

REVOKE ALL ON FUNCTION public.fn_lc_visitor_create_otp(UUID, UUID, TEXT, TEXT, TEXT, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_lc_visitor_create_otp(UUID, UUID, TEXT, TEXT, TEXT, INTEGER) TO postgres, service_role;
REVOKE ALL ON FUNCTION public.fn_lc_visitor_verify_otp(TEXT, TEXT, TEXT, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_lc_visitor_verify_otp(TEXT, TEXT, TEXT, UUID) TO postgres, service_role;


-- ----------------------------------------------------------------------------
-- 6. Live Chat & AI Automation Engine SPs + Logs + Recommended Rules
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_lc_admin_list_automation_rules(
    p_institute_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE sql STABLE
AS $$
    SELECT COALESCE(
        jsonb_agg(
            to_jsonb(r) || jsonb_build_object(
                'execution_count', COALESCE((
                    SELECT COUNT(*) FROM public.live_chat_automation_logs l WHERE l.rule_id = r.id
                ), 0),
                'last_triggered_at', (
                    SELECT MAX(l.created_at) FROM public.live_chat_automation_logs l WHERE l.rule_id = r.id
                )
            )
            ORDER BY r.execution_order ASC, r.created_at DESC
        ),
        '[]'::jsonb
    )
    FROM public.live_chat_automation_rules r
    WHERE (p_institute_id IS NULL OR r.institute_id = p_institute_id);
$$;

CREATE OR REPLACE FUNCTION public.fn_lc_admin_save_automation_rule(
    p_institute_id uuid,
    p_actor_id uuid,
    p_payload jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_eff_inst UUID := COALESCE(p_institute_id, (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1));
    v_rid UUID := NULLIF(TRIM(COALESCE(p_payload->>'id', '')), '')::UUID;
    v_name TEXT := TRIM(COALESCE(p_payload->>'rule_name', ''));
    v_desc TEXT := p_payload->>'description';
    v_event TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_payload->>'trigger_event', '')), ''), 'ON_VISITOR_MESSAGE');
    v_cond JSONB := COALESCE(p_payload->'condition_json', '{}'::jsonb);
    v_act JSONB := COALESCE(p_payload->'action_json', '{}'::jsonb);
    v_order INT := COALESCE((p_payload->>'execution_order')::INT, 10);
    v_active BOOLEAN := COALESCE((p_payload->>'is_active')::BOOLEAN, TRUE);
    v_row public.live_chat_automation_rules%ROWTYPE;
BEGIN
    IF v_name = '' THEN
        RAISE EXCEPTION 'rule_name is required';
    END IF;

    IF v_rid IS NOT NULL THEN
        UPDATE public.live_chat_automation_rules
        SET rule_name = v_name,
            description = v_desc,
            trigger_event = v_event,
            condition_json = v_cond,
            action_json = v_act,
            execution_order = v_order,
            is_active = v_active,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = v_rid
          AND (v_eff_inst IS NULL OR institute_id = v_eff_inst)
        RETURNING * INTO v_row;
    END IF;

    IF v_row.id IS NULL THEN
        INSERT INTO public.live_chat_automation_rules (
            institute_id, rule_name, description, trigger_event, condition_json,
            action_json, execution_order, is_active, created_by, updated_by
        ) VALUES (
            v_eff_inst, v_name, v_desc, v_event, v_cond,
            v_act, v_order, v_active, p_actor_id, p_actor_id
        )
        RETURNING * INTO v_row;
    END IF;

    RETURN to_jsonb(v_row) || jsonb_build_object(
        'execution_count', COALESCE((SELECT COUNT(*) FROM public.live_chat_automation_logs l WHERE l.rule_id = v_row.id), 0),
        'last_triggered_at', (SELECT MAX(l.created_at) FROM public.live_chat_automation_logs l WHERE l.rule_id = v_row.id)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_lc_admin_list_automation_logs(
    p_institute_id uuid DEFAULT NULL::uuid,
    p_limit integer DEFAULT 50
)
RETURNS jsonb
LANGUAGE sql STABLE
AS $$
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'id', l.id::text,
                'rule_id', l.rule_id::text,
                'rule_name', COALESCE(r.rule_name, 'Automation Rule'),
                'trigger_event', COALESCE(l.trigger_event, r.trigger_event, 'ON_VISITOR_MESSAGE'),
                'conversation_id', l.conversation_id::text,
                'reference_number', c.reference_number,
                'execution_key', l.execution_key,
                'action_result', l.action_result,
                'executed_at', l.created_at
            )
            ORDER BY l.created_at DESC
        ),
        '[]'::jsonb
    )
    FROM (
        SELECT l2.*
        FROM public.live_chat_automation_logs l2
        WHERE (p_institute_id IS NULL OR l2.institute_id = p_institute_id)
        ORDER BY l2.created_at DESC
        LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 50), 200))
    ) l
    LEFT JOIN public.live_chat_automation_rules r ON r.id = l.rule_id
    LEFT JOIN public.live_chat_conversations c ON c.id = l.conversation_id;
$$;

CREATE OR REPLACE FUNCTION public.fn_lc_seed_recommended_automation_rules(
    p_institute_id uuid,
    p_actor_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_eff_inst UUID := COALESCE(p_institute_id, (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1));
    v_inserted INT := 0;
BEGIN
    IF v_eff_inst IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'inserted', 0, 'error', 'No institute context');
    END IF;

    INSERT INTO public.live_chat_automation_rules (
        institute_id, rule_name, description, trigger_event, condition_json, action_json, execution_order, is_active, created_by, updated_by
    )
    SELECT v_eff_inst, seed.rule_name, seed.description, seed.trigger_event, seed.condition_json, seed.action_json, seed.execution_order, TRUE, p_actor_id, p_actor_id
    FROM (
        VALUES
        (
            'High-Intent B2B Partner Lead Escalation',
            'Automatically tags and surfaces Start Onboarding & Partner Pricing quick actions whenever a visitor asks about dealership, partner plans, or margins.',
            'ON_VISITOR_MESSAGE',
            '{"keywords":["partner","dealership","resell","pricing","franchise","plan","edushamiit"]}'::jsonb,
            '{"tag":"PARTNER_LEAD","priority":"High","auto_reply":"Explore our discounted yearly B2B partner tiers — would you like to start onboarding or speak with a partner advisor?","quick_action_label":"Start Onboarding","quick_action_route":"/partner/register","ring_advisors":true}'::jsonb,
            10
        ),
        (
            'Custom Software & AI Project Shortcut',
            'Routes software build, mobile app, and AI automation inquiries directly to Start a Project intake and alerts engineering leads.',
            'ON_VISITOR_MESSAGE',
            '{"keywords":["custom software","build","app","website","ai automation","project","quote","cost"]}'::jsonb,
            '{"tag":"PROJECT_INQUIRY","priority":"High","auto_reply":"Our engineering team specializes in fast, AI-powered web/mobile platforms with full security hardening.","quick_action_label":"Start a Project","quick_action_route":"/start-a-project","ring_advisors":true}'::jsonb,
            20
        ),
        (
            'Instant Human Advisor Handover Keyword',
            'Triggers live advisor ring and handover workflow immediately when visitor explicitly asks to talk to a human agent, call back, or manager.',
            'ON_VISITOR_MESSAGE',
            '{"keywords":["live agent","human","real person","talk to agent","support executive","callback","call me","speak to"]}'::jsonb,
            '{"tag":"HANDOVER_REQUESTED","priority":"Urgent","trigger_handover":true,"ring_advisors":true,"quick_action_label":"Talk to Live Agent","quick_action_route":"__handover__"}'::jsonb,
            5
        ),
        (
            'Book Consultation Meeting Fast-Track',
            'Offers one-click live calendar booking when visitor asks for demo, meeting, call slot, or schedule.',
            'ON_VISITOR_MESSAGE',
            '{"keywords":["demo","meeting","schedule","appointment","book","slot"]}'::jsonb,
            '{"tag":"MEETING_INTEREST","priority":"Medium","quick_action_label":"Book a Meeting","quick_action_route":"/book-a-meeting"}'::jsonb,
            30
        )
    ) AS seed(rule_name, description, trigger_event, condition_json, action_json, execution_order)
    WHERE NOT EXISTS (
        SELECT 1 FROM public.live_chat_automation_rules ex
        WHERE ex.institute_id = v_eff_inst
          AND LOWER(ex.rule_name) = LOWER(seed.rule_name)
    );

    GET DIAGNOSTICS v_inserted = ROW_COUNT;

    RETURN jsonb_build_object(
        'success', TRUE,
        'inserted', v_inserted,
        'data', public.fn_lc_admin_list_automation_rules(v_eff_inst)
    );
END;
$$;

REVOKE ALL ON FUNCTION public.fn_lc_admin_list_automation_logs(UUID, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_lc_admin_list_automation_logs(UUID, INTEGER) TO postgres, service_role;
REVOKE ALL ON FUNCTION public.fn_lc_seed_recommended_automation_rules(UUID, UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_lc_seed_recommended_automation_rules(UUID, UUID) TO postgres, service_role;

-- Seed default automation rules idempotently for HQ so Automation tab is immediately active
DO $$
DECLARE
    v_hq UUID := (SELECT id FROM public.institutes ORDER BY created_at ASC LIMIT 1);
BEGIN
    IF v_hq IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.live_chat_automation_rules WHERE institute_id = v_hq) THEN
        PERFORM public.fn_lc_seed_recommended_automation_rules(v_hq, NULL);
    END IF;
END $$;

COMMIT;
