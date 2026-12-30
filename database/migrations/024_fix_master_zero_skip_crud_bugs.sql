-- ============================================================================
-- Migration 024: Storage Buckets, Cross-Module Document Guards & Upsert SP Fixes
-- ============================================================================
SET search_path TO public, auth, extensions, storage;

-- 1. Ensure all referenced Supabase Storage buckets exist
DO $$
BEGIN
    IF to_regclass('storage.buckets') IS NOT NULL THEN
        IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='storage' AND table_name='buckets' AND column_name='public') THEN
            INSERT INTO storage.buckets (id, name, public)
            VALUES
                ('documents', 'documents', FALSE),
                ('campus-attachments', 'campus-attachments', TRUE),
                ('ai-chat-attachments', 'ai-chat-attachments', TRUE),
                ('live-classes', 'live-classes', TRUE),
                ('live-class-recordings', 'live-class-recordings', FALSE)
            ON CONFLICT (id) DO NOTHING;
        ELSE
            INSERT INTO storage.buckets (id, name)
            VALUES
                ('documents', 'documents'),
                ('campus-attachments', 'campus-attachments'),
                ('ai-chat-attachments', 'ai-chat-attachments'),
                ('live-classes', 'live-classes'),
                ('live-class-recordings', 'live-class-recordings')
            ON CONFLICT (id) DO NOTHING;
        END IF;
    END IF;
END $$;

-- 2. True-upsert behavior for Compliance / DPDP SPs when an explicit UUID is passed
CREATE OR REPLACE FUNCTION public.fn_platform_upsert_agreement(
    p_agreement_id uuid, p_code text, p_agreement_type text, p_title text,
    p_summary text, p_is_mandatory boolean, p_status text, p_actor_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_id UUID := COALESCE(p_agreement_id, gen_random_uuid());
BEGIN
    IF p_agreement_id IS NOT NULL THEN
        UPDATE public.institute_agreements
        SET title = COALESCE(NULLIF(TRIM(p_title), ''), title),
            summary = COALESCE(p_summary, summary),
            agreement_type = COALESCE(NULLIF(TRIM(p_agreement_type), ''), agreement_type),
            is_mandatory = COALESCE(p_is_mandatory, is_mandatory),
            status = COALESCE(NULLIF(TRIM(p_status), ''), status),
            updated_at = NOW()
        WHERE id = p_agreement_id;
    END IF;

    IF p_agreement_id IS NULL OR NOT FOUND THEN
        INSERT INTO public.institute_agreements (id, code, agreement_type, title, summary, is_mandatory, status, created_by)
        VALUES (
            v_id,
            COALESCE(NULLIF(UPPER(TRIM(p_code)), ''), 'AGR-' || UPPER(SUBSTRING(REPLACE(v_id::text, '-', '') FROM 1 FOR 6))),
            COALESCE(NULLIF(TRIM(p_agreement_type), ''), 'msa_saas'),
            COALESCE(NULLIF(TRIM(p_title), ''), 'Platform Agreement'),
            p_summary,
            COALESCE(p_is_mandatory, TRUE),
            COALESCE(NULLIF(TRIM(p_status), ''), 'active'),
            p_actor_id
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_breach_incident(
    p_incident_id uuid, p_title text, p_severity text, p_status text,
    p_affected_institute_ids uuid[], p_affected_records_estimate integer,
    p_includes_children_data boolean, p_summary text, p_containment_actions text,
    p_dpdp_board_notified boolean, p_principals_notified boolean, p_actor_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_id UUID := COALESCE(p_incident_id, gen_random_uuid());
    v_code TEXT := 'INC-' || UPPER(SUBSTRING(REPLACE(v_id::text, '-', '') FROM 1 FOR 6));
BEGIN
    IF p_incident_id IS NOT NULL THEN
        UPDATE public.data_breach_incidents
        SET title = COALESCE(NULLIF(TRIM(p_title), ''), title),
            severity = COALESCE(p_severity, severity),
            status = COALESCE(p_status, status),
            affected_institute_ids = COALESCE(p_affected_institute_ids, affected_institute_ids),
            affected_records_estimate = COALESCE(p_affected_records_estimate, affected_records_estimate),
            includes_children_data = COALESCE(p_includes_children_data, includes_children_data),
            summary = COALESCE(p_summary, summary),
            containment_actions = COALESCE(p_containment_actions, containment_actions),
            dpdp_board_notified_at = CASE WHEN p_dpdp_board_notified THEN COALESCE(dpdp_board_notified_at, NOW()) ELSE dpdp_board_notified_at END,
            principals_notified_at = CASE WHEN p_principals_notified THEN COALESCE(principals_notified_at, NOW()) ELSE principals_notified_at END,
            resolved_at = CASE WHEN LOWER(COALESCE(p_status, '')) IN ('resolved', 'closed') THEN COALESCE(resolved_at, NOW()) ELSE resolved_at END,
            updated_at = NOW()
        WHERE id = p_incident_id;
    END IF;

    IF p_incident_id IS NULL OR NOT FOUND THEN
        INSERT INTO public.data_breach_incidents (
            id, incident_code, title, severity, status, affected_institute_ids, affected_records_estimate,
            includes_children_data, summary, containment_actions, reported_by
        )
        VALUES (
            v_id, v_code, COALESCE(NULLIF(TRIM(p_title), ''), 'Compliance Incident'),
            COALESCE(p_severity, 'medium'), COALESCE(p_status, 'investigating'),
            COALESCE(p_affected_institute_ids, ARRAY[]::uuid[]), COALESCE(p_affected_records_estimate, 0),
            COALESCE(p_includes_children_data, FALSE), p_summary, p_containment_actions, p_actor_id
        );
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_dpdp_request(
    p_request_id uuid, p_institute_id uuid, p_subject_email text, p_subject_type text,
    p_request_type text, p_status text, p_description text, p_guardian_verification_status text,
    p_resolution_notes text, p_actor_id uuid, p_verified_by_method text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_id UUID := COALESCE(p_request_id, gen_random_uuid());
    v_code TEXT := 'DPDP-' || UPPER(SUBSTRING(REPLACE(v_id::text, '-', '') FROM 1 FOR 6));
BEGIN
    IF p_request_id IS NOT NULL THEN
        UPDATE public.data_access_requests
        SET institute_id = COALESCE(p_institute_id, institute_id),
            subject_email = COALESCE(NULLIF(LOWER(TRIM(p_subject_email)), ''), subject_email),
            subject_type = COALESCE(NULLIF(TRIM(p_subject_type), ''), subject_type),
            request_type = COALESCE(NULLIF(TRIM(p_request_type), ''), request_type),
            status = COALESCE(NULLIF(TRIM(p_status), ''), status),
            description = COALESCE(NULLIF(TRIM(p_description), ''), description),
            guardian_verification_status = COALESCE(NULLIF(TRIM(p_guardian_verification_status), ''), guardian_verification_status),
            verified_by_method = COALESCE(NULLIF(TRIM(COALESCE(p_verified_by_method, '')), ''), verified_by_method),
            resolution_notes = COALESCE(p_resolution_notes, resolution_notes),
            handled_by = COALESCE(p_actor_id, handled_by),
            assigned_to = COALESCE(p_actor_id, assigned_to),
            completed_at = CASE WHEN LOWER(COALESCE(p_status, '')) = 'completed' THEN COALESCE(completed_at, NOW()) ELSE completed_at END,
            updated_at = NOW()
        WHERE id = p_request_id;
    END IF;

    IF p_request_id IS NULL OR NOT FOUND THEN
        INSERT INTO public.data_access_requests (
            id, request_code, institute_id, subject_email, subject_type, request_type, status,
            description, guardian_verification_status, verified_by_method, resolution_notes, handled_by, assigned_to
        )
        VALUES (
            v_id,
            v_code,
            p_institute_id,
            LOWER(TRIM(p_subject_email)),
            COALESCE(NULLIF(TRIM(p_subject_type), ''), 'parent_guardian'),
            COALESCE(NULLIF(TRIM(p_request_type), ''), 'access'),
            COALESCE(NULLIF(TRIM(p_status), ''), 'submitted'),
            p_description,
            COALESCE(NULLIF(TRIM(p_guardian_verification_status), ''), CASE WHEN p_subject_type = 'student' THEN 'pending' ELSE 'not_required' END),
            NULLIF(TRIM(COALESCE(p_verified_by_method, '')), ''),
            p_resolution_notes,
            p_actor_id,
            p_actor_id
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_retention_policy(
    p_policy_id uuid, p_policy_code text, p_data_category text, p_retention_days integer,
    p_post_expiry_action text, p_legal_basis text, p_applies_to_minors boolean,
    p_is_active boolean, p_actor_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_id UUID := COALESCE(p_policy_id, gen_random_uuid());
BEGIN
    IF p_policy_id IS NOT NULL THEN
        UPDATE public.data_retention_policies
        SET data_category = COALESCE(NULLIF(TRIM(p_data_category), ''), data_category),
            retention_days = COALESCE(p_retention_days, retention_days),
            post_expiry_action = COALESCE(p_post_expiry_action, post_expiry_action),
            legal_basis = COALESCE(p_legal_basis, legal_basis),
            applies_to_minors = COALESCE(p_applies_to_minors, applies_to_minors),
            is_active = COALESCE(p_is_active, is_active),
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = p_policy_id;
    END IF;

    IF p_policy_id IS NULL OR NOT FOUND THEN
        INSERT INTO public.data_retention_policies (
            id, policy_code, data_category, retention_days, post_expiry_action, legal_basis, applies_to_minors, is_active, updated_by
        )
        VALUES (
            v_id,
            COALESCE(NULLIF(UPPER(TRIM(p_policy_code)), ''), 'RET-' || UPPER(SUBSTRING(REPLACE(v_id::text, '-', '') FROM 1 FOR 6))),
            COALESCE(NULLIF(TRIM(p_data_category), ''), 'General'),
            GREATEST(COALESCE(p_retention_days, 365), 1),
            COALESCE(p_post_expiry_action, 'anonymize'),
            p_legal_basis,
            COALESCE(p_applies_to_minors, FALSE),
            COALESCE(p_is_active, TRUE),
            p_actor_id
        );
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_ropa(
    p_ropa_id uuid, p_activity_code text, p_activity_name text, p_platform_role text,
    p_purpose_of_processing text, p_lawful_basis text, p_data_subjects text,
    p_personal_data_categories text, p_processes_children_data boolean,
    p_parental_consent_required boolean, p_retention_period text, p_security_controls text,
    p_cross_border_transfer text, p_status text, p_actor_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_id UUID := COALESCE(p_ropa_id, gen_random_uuid());
BEGIN
    IF p_ropa_id IS NOT NULL THEN
        UPDATE public.platform_compliance_ropa
        SET activity_name = COALESCE(NULLIF(TRIM(p_activity_name), ''), activity_name),
            platform_role = COALESCE(NULLIF(TRIM(p_platform_role), ''), platform_role),
            purpose_of_processing = COALESCE(NULLIF(TRIM(p_purpose_of_processing), ''), purpose_of_processing),
            lawful_basis = COALESCE(NULLIF(TRIM(p_lawful_basis), ''), lawful_basis),
            data_subjects = COALESCE(NULLIF(TRIM(p_data_subjects), ''), data_subjects),
            personal_data_categories = COALESCE(NULLIF(TRIM(p_personal_data_categories), ''), personal_data_categories),
            processes_children_data = COALESCE(p_processes_children_data, processes_children_data),
            parental_consent_required = COALESCE(p_parental_consent_required, parental_consent_required),
            retention_period = COALESCE(NULLIF(TRIM(p_retention_period), ''), retention_period),
            security_controls = COALESCE(NULLIF(TRIM(p_security_controls), ''), security_controls),
            cross_border_transfer = COALESCE(NULLIF(TRIM(p_cross_border_transfer), ''), cross_border_transfer),
            status = COALESCE(NULLIF(TRIM(p_status), ''), status),
            last_reviewed_at = NOW(),
            updated_at = NOW()
        WHERE id = p_ropa_id;
    END IF;

    IF p_ropa_id IS NULL OR NOT FOUND THEN
        INSERT INTO public.platform_compliance_ropa (
            id, activity_code, activity_name, platform_role, purpose_of_processing, lawful_basis,
            data_subjects, personal_data_categories, processes_children_data, parental_consent_required,
            retention_period, security_controls, cross_border_transfer, status, created_by
        )
        VALUES (
            v_id,
            COALESCE(NULLIF(UPPER(TRIM(p_activity_code)), ''), 'ROPA-' || UPPER(SUBSTRING(REPLACE(v_id::text, '-', '') FROM 1 FOR 5))),
            COALESCE(NULLIF(TRIM(p_activity_name), ''), 'Processing Activity'),
            COALESCE(NULLIF(TRIM(p_platform_role), ''), 'data_processor'),
            COALESCE(NULLIF(TRIM(p_purpose_of_processing), ''), 'Service Delivery'),
            COALESCE(NULLIF(TRIM(p_lawful_basis), ''), 'Contract & Explicit Consent (DPDP Sec. 4 & 6)'),
            COALESCE(NULLIF(TRIM(p_data_subjects), ''), 'Users & Contacts'),
            COALESCE(NULLIF(TRIM(p_personal_data_categories), ''), 'Identity & Contact'),
            COALESCE(p_processes_children_data, FALSE),
            COALESCE(p_parental_consent_required, FALSE),
            COALESCE(NULLIF(TRIM(p_retention_period), ''), 'As per Retention Schedule'),
            COALESCE(NULLIF(TRIM(p_security_controls), ''), 'AES-256, TLS 1.3, Tenant RLS'),
            COALESCE(NULLIF(TRIM(p_cross_border_transfer), ''), 'None (India Region)'),
            COALESCE(NULLIF(TRIM(p_status), ''), 'active'),
            p_actor_id
        );
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', v_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_subprocessor(
    p_subprocessor_id uuid, p_vendor_name text, p_service_purpose text, p_data_categories text,
    p_data_region text, p_transfer_mechanism text, p_certifications text, p_risk_level text,
    p_status text, p_notice_period_days integer, p_contact_email text, p_actor_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_id UUID := COALESCE(p_subprocessor_id, gen_random_uuid());
BEGIN
    IF p_subprocessor_id IS NOT NULL THEN
        UPDATE public.platform_compliance_subprocessors
        SET vendor_name = COALESCE(NULLIF(TRIM(p_vendor_name), ''), vendor_name),
            service_purpose = COALESCE(NULLIF(TRIM(p_service_purpose), ''), service_purpose),
            data_categories = COALESCE(NULLIF(TRIM(p_data_categories), ''), data_categories),
            data_region = COALESCE(NULLIF(TRIM(p_data_region), ''), data_region),
            transfer_mechanism = COALESCE(NULLIF(TRIM(p_transfer_mechanism), ''), transfer_mechanism),
            certifications = COALESCE(NULLIF(TRIM(p_certifications), ''), certifications),
            risk_level = COALESCE(NULLIF(TRIM(p_risk_level), ''), risk_level),
            status = COALESCE(NULLIF(TRIM(p_status), ''), status),
            notice_period_days = COALESCE(p_notice_period_days, notice_period_days),
            contact_email = COALESCE(p_contact_email, contact_email),
            is_active = COALESCE(NULLIF(TRIM(p_status), ''), status) <> 'deprecated',
            updated_at = NOW()
        WHERE id = p_subprocessor_id;
    END IF;

    IF p_subprocessor_id IS NULL OR NOT FOUND THEN
        INSERT INTO public.platform_compliance_subprocessors (
            id, vendor_name, service_purpose, data_categories, data_region, transfer_mechanism,
            certifications, risk_level, status, notice_period_days, dpa_signed_at, contact_email, created_by
        )
        VALUES (
            v_id, TRIM(p_vendor_name), TRIM(p_service_purpose),
            COALESCE(NULLIF(TRIM(p_data_categories), ''), 'Tenant Metadata'),
            COALESCE(NULLIF(TRIM(p_data_region), ''), 'Mumbai, India (ap-south-1)'),
            COALESCE(NULLIF(TRIM(p_transfer_mechanism), ''), 'India Data Residency'),
            COALESCE(NULLIF(TRIM(p_certifications), ''), 'ISO 27001, SOC 2 Type II'),
            COALESCE(NULLIF(TRIM(p_risk_level), ''), 'low'),
            COALESCE(NULLIF(TRIM(p_status), ''), 'active'),
            GREATEST(COALESCE(p_notice_period_days, 30), 1),
            NOW(),
            p_contact_email,
            p_actor_id
        );
    END IF;
    RETURN jsonb_build_object('success', TRUE, 'id', v_id);
END;
$function$;

-- 3. Guard optional non-Master tables inside sync_all_cross_module_documents
CREATE OR REPLACE FUNCTION public.sync_all_cross_module_documents(target_institute_id text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_synced_count INT := 0;
    v_curr_count INT := 0;
BEGIN
    IF to_regclass('public.hostel_student_documents') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, mime_type, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), h.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = h.institute_id::text AND name = 'Hostel Student Documents' LIMIT 1),
            COALESCE(h.document_name, 'Hostel Student Document'),
            COALESCE(h.notes, 'Uploaded via Hostel Management module'),
            COALESCE(h.document_name || '.pdf', 'hostel_document.pdf'),
            COALESCE(h.file_size_bytes, 1024 * 1024),
            CASE WHEN h.mime_type ILIKE '%pdf%' THEN 'PDF' WHEN h.mime_type ILIKE '%image%' THEN 'JPG' WHEN h.mime_type ILIKE '%sheet%' OR h.mime_type ILIKE '%excel%' THEN 'XLSX' WHEN h.mime_type ILIKE '%word%' THEN 'DOCX' ELSE 'PDF' END,
            COALESCE(h.mime_type, 'application/pdf'),
            h.file_url, 'student_records', 'Hostel', 'hostel', 'hostel_student_document', h.id::text,
            COALESCE(h.student_id, h.uploaded_by),
            CASE WHEN h.verification_status = 'VERIFIED' THEN 'Approved' ELSE 'Pending' END,
            COALESCE(h.created_at, NOW()), COALESCE(h.updated_at, NOW())
        FROM hostel_student_documents h
        WHERE (target_institute_id IS NULL OR h.institute_id::text = target_institute_id)
          AND h.deleted_at IS NULL AND h.file_url IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = h.institute_id::text AND u.entity_type = 'hostel_student_document' AND u.entity_id = h.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    IF to_regclass('public.onboarding_documents') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, mime_type, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), o.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = o.institute_id::text AND name = 'Employee Onboarding' LIMIT 1),
            COALESCE(o.document_name, 'Onboarding Document'),
            COALESCE(o.remarks, 'Employee onboarding submission'),
            COALESCE(o.file_name, o.document_name || '.pdf'),
            COALESCE(o.file_size_bytes, 512 * 1024), 'PDF', 'application/pdf',
            o.file_url, 'administration', 'HR Management', 'onboarding', 'onboarding_document', o.id::text,
            (SELECT id FROM profiles WHERE institute_id = o.institute_id::uuid LIMIT 1),
            CASE WHEN o.status = 'Verified' THEN 'Approved' ELSE 'Pending' END,
            COALESCE(o.created_at, NOW()), COALESCE(o.updated_at, NOW())
        FROM onboarding_documents o
        WHERE (target_institute_id IS NULL OR o.institute_id::text = target_institute_id)
          AND o.file_url IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = o.institute_id::text AND u.entity_type = 'onboarding_document' AND u.entity_id = o.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    IF to_regclass('public.hr_documents') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, storage_path, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), hr.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = hr.institute_id::text AND name = 'HR Policies & Contracts' LIMIT 1),
            COALESCE(hr.document_name, 'HR Policy Document'),
            COALESCE(hr.description, 'Official policy and HR record'),
            COALESCE(hr.file_name, hr.document_name || '.pdf'),
            COALESCE(hr.file_size_bytes, 1024 * 1024),
            COALESCE(hr.file_type, 'PDF'), hr.storage_path, COALESCE(hr.download_url, hr.storage_path),
            'policies', COALESCE(hr.department, 'HR Management'), 'hr', 'hr_document', hr.id::text,
            COALESCE(hr.owner_id, (SELECT id FROM profiles WHERE institute_id = hr.institute_id::uuid LIMIT 1)),
            'Approved', COALESCE(hr.created_at, NOW()), COALESCE(hr.updated_at, NOW())
        FROM hr_documents hr
        WHERE (target_institute_id IS NULL OR hr.institute_id::text = target_institute_id)
          AND hr.is_deleted = FALSE
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = hr.institute_id::text AND u.entity_type = 'hr_document' AND u.entity_id = hr.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    IF to_regclass('public.visitor_documents') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), v.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = v.institute_id::text AND name = 'Visitors' LIMIT 1),
            COALESCE(v.document_name, 'Visitor Verification Proof'),
            'Visitor identity proof submitted at security desk',
            COALESCE(v.document_name, 'visitor_proof.pdf'),
            COALESCE(v.file_size_bytes, 256 * 1024), 'PDF', v.file_url,
            'administration', 'Administration', 'visitor', 'visitor_document', v.id::text,
            (SELECT id FROM profiles WHERE institute_id = v.institute_id::uuid LIMIT 1),
            CASE WHEN v.verification_status = 'VERIFIED' THEN 'Approved' ELSE 'Pending' END,
            COALESCE(v.created_at, NOW()), COALESCE(v.created_at, NOW())
        FROM visitor_documents v
        WHERE (target_institute_id IS NULL OR v.institute_id::text = target_institute_id)
          AND v.file_url IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = v.institute_id::text AND u.entity_type = 'visitor_document' AND u.entity_id = v.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    IF to_regclass('public.hostel_staff_documents') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), hs.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = hs.institute_id::text AND name = 'Hostel Staff Documents' LIMIT 1),
            COALESCE(hs.document_name, 'Hostel Staff Compliance'),
            COALESCE(hs.notes, 'Hostel staff certificate and verification'),
            COALESCE(hs.document_name || '.pdf', 'hostel_staff_cert.pdf'),
            COALESCE(hs.file_size_bytes, 128 * 1024), 'PDF', hs.file_url,
            'administration', 'Hostel', 'hostel_staff', 'hostel_staff_document', hs.id::text,
            COALESCE(hs.profile_id, hs.uploaded_by),
            CASE WHEN hs.verification_status = 'VERIFIED' THEN 'Approved' ELSE 'Pending' END,
            COALESCE(hs.created_at, NOW()), COALESCE(hs.updated_at, NOW())
        FROM hostel_staff_documents hs
        WHERE (target_institute_id IS NULL OR hs.institute_id::text = target_institute_id)
          AND hs.deleted_at IS NULL AND hs.file_url IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = hs.institute_id::text AND u.entity_type = 'hostel_staff_document' AND u.entity_id = hs.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    IF to_regclass('public.recruitment_candidate_documents') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), rc.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = rc.institute_id::text AND name = 'Recruitment' LIMIT 1),
            COALESCE(rc.title, 'Candidate Document'),
            'Resume / credential submitted for job opening',
            COALESCE(rc.title || '.pdf', 'candidate_doc.pdf'),
            COALESCE(rc.file_size_bytes, 512 * 1024), 'PDF', rc.file_url,
            'administration', 'HR Management', 'recruitment', 'recruitment_candidate_document', rc.id::text,
            (SELECT id FROM profiles WHERE institute_id = rc.institute_id::uuid LIMIT 1),
            'Approved', COALESCE(rc.uploaded_at, NOW()), COALESCE(rc.uploaded_at, NOW())
        FROM recruitment_candidate_documents rc
        WHERE (target_institute_id IS NULL OR rc.institute_id::text = target_institute_id)
          AND rc.file_url IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = rc.institute_id::text AND u.entity_type = 'recruitment_candidate_document' AND u.entity_id = rc.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    IF to_regclass('public.vehicle_documents') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), vd.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = vd.institute_id::text AND name = 'Vehicle Documents' LIMIT 1),
            COALESCE(vd.document_name, 'Vehicle Certificate'),
            COALESCE(vd.remarks, 'Vehicle compliance & insurance document'),
            COALESCE(vd.document_name || '.pdf', 'vehicle_doc.pdf'),
            1024 * 1024, 'PDF', vd.document_url,
            'transport', 'Transport', 'transport', 'vehicle_document', vd.id::text,
            (SELECT id FROM profiles WHERE institute_id = vd.institute_id::uuid LIMIT 1),
            'Approved', COALESCE(vd.created_at, NOW()), COALESCE(vd.updated_at, NOW())
        FROM vehicle_documents vd
        WHERE (target_institute_id IS NULL OR vd.institute_id::text = target_institute_id)
          AND vd.document_url IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = vd.institute_id::text AND u.entity_type = 'vehicle_document' AND u.entity_id = vd.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    IF to_regclass('public.driver_documents') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), dd.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = dd.institute_id::text AND name = 'Driver Records' LIMIT 1),
            COALESCE(dd.document_type || ' - ' || dd.document_no, 'Driver License/Clearance'),
            'Driver statutory compliance record',
            COALESCE(dd.file_name, 'driver_document.pdf'),
            COALESCE(dd.file_size, 512 * 1024), 'PDF', dd.file_url,
            'transport', 'Transport', 'transport', 'driver_document', dd.id::text,
            COALESCE(dd.driver_id, (SELECT id FROM profiles WHERE institute_id = dd.institute_id::uuid LIMIT 1)),
            'Approved', COALESCE(dd.created_at, NOW()), COALESCE(dd.updated_at, NOW())
        FROM driver_documents dd
        WHERE (target_institute_id IS NULL OR dd.institute_id::text = target_institute_id)
          AND dd.file_url IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = dd.institute_id::text AND u.entity_type = 'driver_document' AND u.entity_id = dd.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    IF to_regclass('public.notices') IS NOT NULL THEN
        INSERT INTO user_documents (
            id, institute_id, folder_id, title, description, file_name, file_size,
            file_type, file_url, category, department, module_key,
            entity_type, entity_id, owner_id, approval_status, created_at, updated_at
        )
        SELECT
            gen_random_uuid(), n.institute_id::text,
            (SELECT id FROM document_folders WHERE institute_id = n.institute_id::text AND name = 'Circulars' LIMIT 1),
            COALESCE(n.title, 'Official Notice'),
            COALESCE(n.content, 'Notice circular and administrative announcement'),
            'notice_attachment.pdf', 512 * 1024, 'PDF', n.attachment_url,
            'administration', 'Administration', 'notices', 'notice_attachment', n.id::text,
            (SELECT id FROM profiles WHERE institute_id = n.institute_id::uuid LIMIT 1),
            'Approved', COALESCE(n.created_at, NOW()), COALESCE(n.created_at, NOW())
        FROM notices n
        WHERE (target_institute_id IS NULL OR n.institute_id::text = target_institute_id)
          AND n.attachment_url IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_documents u WHERE u.institute_id = n.institute_id::text AND u.entity_type = 'notice_attachment' AND u.entity_id = n.id::text);
        GET DIAGNOSTICS v_curr_count = ROW_COUNT;
        v_synced_count := v_synced_count + v_curr_count;
    END IF;

    RETURN v_synced_count;
END;
$function$;
