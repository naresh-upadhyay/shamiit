-- ============================================================================
-- Migration 144: Comprehensive Critic Fixes, Partner 360 Docs & Sync SPs
-- ============================================================================
-- 1. fn_partner_admin_get_document_by_partner: Partner 360 document download SP
-- 2. fn_platform_update_institute_profile: KYC clear flags + KYC audit log
-- 3. fn_platform_get_institute_detail: returns documents + kyc_audit + safe owner partner resolution
-- 4. fn_master_get_partner_sync_bundle: SP-based bundle for federated edge sync (incl. max_institutes_quota)
-- 5. Announcements SPs: eliminates direct PostgREST queries in announcements.py
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 1. Partner 360 Document Lookup by Partner ID or Linked Application
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_partner_admin_get_document_by_partner(
    p_partner_id UUID,
    p_doc_id UUID
)
RETURNS JSONB
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT to_jsonb(d) || jsonb_build_object(
        'id', d.id::text,
        'application_id', d.application_id::text,
        'partner_id', COALESCE(d.partner_id, pa.partner_id)::text
    )
    FROM public.partner_documents d
    LEFT JOIN public.partner_applications pa ON pa.id = d.application_id
    WHERE d.id = p_doc_id
      AND (d.partner_id = p_partner_id OR pa.partner_id = p_partner_id)
    LIMIT 1;
$$;

GRANT EXECUTE ON FUNCTION public.fn_partner_admin_get_document_by_partner(UUID, UUID) TO postgres, service_role;

-- ----------------------------------------------------------------------------
-- 2. Master -> EduSHAMIIT Federated Sync Bundle SP (includes max_institutes_quota)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_master_get_partner_sync_bundle(
    p_partner_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_res JSONB;
    v_manifest JSONB;
BEGIN
    SELECT jsonb_build_object(
        'partner_id', COALESCE(mp.id, s.id)::text,
        'company_name', COALESCE(mp.company_name, s.name, 'Partner Portal'),
        'partner_code', COALESCE(mp.partner_code, s.institute_code, ''),
        'status', LOWER(COALESCE(mp.status, s.subscription_status, 'active')),
        'custom_domain', COALESCE(NULLIF(mp.primary_domain, ''), NULLIF(s.custom_domain, ''), ''),
        'owner_email', LOWER(COALESCE(NULLIF(mp.owner_email, ''), NULLIF(s.owner_email, ''), NULLIF(mp.contact_email, ''), s.institute_email, '')),
        'owner_name', COALESCE(mp.owner_name, s.owner_name, ''),
        'owner_phone', COALESCE(NULLIF(mp.contact_phone, ''), NULLIF(mp.owner_phone, ''), s.phone, ''),
        'contact_email', COALESCE(NULLIF(mp.contact_email, ''), NULLIF(mp.owner_email, ''), s.institute_email, ''),
        'address', COALESCE(NULLIF(mp.address, ''), s.address, ''),
        'city', COALESCE(mp.city, ''),
        'state', COALESCE(mp.state, ''),
        'country', COALESCE(NULLIF(mp.country, ''), 'India'),
        'pincode', COALESCE(mp.pincode, ''),
        'plan_code', COALESCE(NULLIF(mp.plan_code, ''), s.subscription_tier, 'edushamiit_premium'),
        'max_institutes_quota', COALESCE(mp.max_institutes_quota, 25),
        'max_students_quota', COALESCE(mp.max_students_quota, s.max_students, 5000),
        'branding_json', COALESCE(mp.branding_json, s.branding, '{}'::jsonb)
    )
    INTO v_res
    FROM public.institutes s
    FULL OUTER JOIN public.master_partners mp ON mp.id = s.id
    WHERE COALESCE(mp.id, s.id) = p_partner_id
    LIMIT 1;

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'domain', pd.domain,
            'portal_type', COALESCE(NULLIF(pd.portal_role, ''), 'partner'),
            'partner_id', pd.partner_id::text,
            'partner_name', COALESCE(mp.company_name, 'Partner Portal'),
            'enforce_https', COALESCE(pd.enforce_https, TRUE)
        )
    ), '[]'::jsonb)
    INTO v_manifest
    FROM public.partner_domains pd
    JOIN public.master_partners mp ON mp.id = pd.partner_id AND mp.deleted_at IS NULL
    WHERE pd.is_active = TRUE
      AND pd.domain IS NOT NULL
      AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived', 'suspended');

    RETURN COALESCE(v_res, '{}'::jsonb) || jsonb_build_object('domains', COALESCE(v_manifest, '[]'::jsonb));
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_master_get_partner_sync_bundle(UUID) TO postgres, service_role;

-- ----------------------------------------------------------------------------
-- 3. Upgrade fn_platform_update_institute_profile: clear KYC flags + audit log
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_update_institute_profile(
    p_institute_id uuid,
    p_name text DEFAULT NULL::text,
    p_institute_email text DEFAULT NULL::text,
    p_phone text DEFAULT NULL::text,
    p_address text DEFAULT NULL::text,
    p_board text DEFAULT NULL::text,
    p_custom_domain text DEFAULT NULL::text,
    p_owner_name text DEFAULT NULL::text,
    p_owner_email text DEFAULT NULL::text,
    p_branding jsonb DEFAULT NULL::jsonb,
    p_academic_config jsonb DEFAULT NULL::jsonb,
    p_module_toggles jsonb DEFAULT NULL::jsonb,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_profile_id UUID;
    v_actor_email TEXT;
    v_clean_domain TEXT;
    v_domain_res JSONB;
    v_clear_pan BOOLEAN := COALESCE((p_academic_config ->> 'clear_pan')::BOOLEAN, FALSE);
    v_clear_adh BOOLEAN := COALESCE((p_academic_config ->> 'clear_aadhaar')::BOOLEAN, FALSE);
    v_clear_gst BOOLEAN := COALESCE((p_academic_config ->> 'clear_gst')::BOOLEAN, FALSE);
    v_gst TEXT := UPPER(BTRIM(COALESCE(p_academic_config ->> 'gst_number', p_academic_config ->> 'udise_affiliation', '')));
    v_pan_masked TEXT := COALESCE(NULLIF(BTRIM(p_academic_config ->> 'pan_masked'), ''), '');
    v_pan_hash TEXT := COALESCE(NULLIF(BTRIM(p_academic_config ->> 'pan_hash'), ''), '');
    v_adh_last4 TEXT := COALESCE(NULLIF(BTRIM(p_academic_config ->> 'aadhaar_last4'), ''), '');
    v_adh_hash TEXT := COALESCE(NULLIF(BTRIM(p_academic_config ->> 'aadhaar_hash'), ''), '');
    v_uniq JSONB;
    v_cur_email TEXT;
    v_old_pan TEXT := '';
    v_old_adh TEXT := '';
    v_old_gst TEXT := '';
    v_linked_app_id UUID;
    v_clean_acad JSONB;
BEGIN
    SELECT id, email INTO v_profile_id, v_actor_email FROM public.profiles WHERE id = p_actor_id OR user_id = p_actor_id::text LIMIT 1;
    IF v_actor_email IS NULL AND p_actor_id IS NOT NULL THEN
        SELECT email INTO v_actor_email FROM public.master_users WHERE id = p_actor_id LIMIT 1;
    END IF;
    SELECT LOWER(COALESCE(owner_email, institute_email)) INTO v_cur_email FROM public.institutes WHERE id = p_institute_id AND deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Partner not found');
    END IF;

    SELECT COALESCE(pan_masked, ''), COALESCE(aadhaar_last4, ''), COALESCE(gst_number, '')
    INTO v_old_pan, v_old_adh, v_old_gst
    FROM public.master_partners WHERE id = p_institute_id;

    IF (v_pan_hash <> '' AND NOT v_clear_pan) OR (v_adh_hash <> '' AND NOT v_clear_adh) OR (v_gst <> '' AND NOT v_clear_gst) THEN
        v_uniq := public.fn_partner_assert_unique_kyc(
            NULL,
            p_institute_id,
            COALESCE(NULLIF(LOWER(BTRIM(p_owner_email)), ''), v_cur_email),
            CASE WHEN v_clear_pan THEN '' ELSE v_pan_hash END,
            CASE WHEN v_clear_adh THEN '' ELSE v_adh_hash END,
            CASE WHEN v_clear_pan THEN '' ELSE v_pan_hash END,
            CASE WHEN v_clear_adh THEN '' ELSE v_adh_hash END,
            CASE WHEN v_clear_gst THEN '' ELSE v_gst END
        );
        IF COALESCE((v_uniq ->> 'success')::boolean, TRUE) IS FALSE THEN
            RETURN v_uniq;
        END IF;
    END IF;

    IF p_custom_domain IS NOT NULL AND NULLIF(TRIM(p_custom_domain), '') IS NOT NULL THEN
        v_clean_domain := LOWER(REGEXP_REPLACE(REGEXP_REPLACE(SPLIT_PART(SPLIT_PART(REGEXP_REPLACE(TRIM(p_custom_domain), '^https?://', '', 'i'), '/', 1), '?', 1), ':\d+$', ''), '\.+$', ''));
        v_domain_res := public.fn_platform_domain_upsert(p_institute_id, v_clean_domain, 'partner', TRUE, TRUE, TRUE, COALESCE(v_profile_id, p_actor_id), NULL);
        IF COALESCE((v_domain_res->>'success')::BOOLEAN, FALSE) IS FALSE THEN
            RETURN v_domain_res;
        END IF;
    END IF;

    v_clean_acad := COALESCE(p_academic_config - 'pan_hash' - 'aadhaar_hash' - 'clear_pan' - 'clear_aadhaar' - 'clear_gst', '{}'::jsonb);
    IF v_clear_gst THEN
        v_clean_acad := v_clean_acad || jsonb_build_object('gst_number', '', 'udise_affiliation', '');
    END IF;

    UPDATE public.institutes
    SET name = COALESCE(NULLIF(TRIM(p_name), ''), name),
        institute_email = COALESCE(NULLIF(TRIM(p_institute_email), ''), institute_email),
        phone = COALESCE(p_phone, phone),
        address = COALESCE(p_address, address),
        board = COALESCE(NULLIF(TRIM(p_board), ''), board),
        custom_domain = COALESCE(NULLIF(TRIM(v_clean_domain), ''), custom_domain),
        owner_name = COALESCE(NULLIF(TRIM(p_owner_name), ''), owner_name),
        owner_email = COALESCE(NULLIF(TRIM(p_owner_email), ''), owner_email),
        branding = COALESCE(p_branding, branding),
        academic_config = COALESCE(public.institutes.academic_config, '{}'::jsonb) || v_clean_acad,
        module_toggles = COALESCE(p_module_toggles, module_toggles),
        updated_by = v_profile_id,
        updated_at = NOW()
    WHERE id = p_institute_id;

    UPDATE public.master_partners
    SET company_name = COALESCE(NULLIF(TRIM(p_name), ''), company_name),
        owner_email = COALESCE(NULLIF(TRIM(COALESCE(p_owner_email, p_institute_email)), ''), owner_email),
        owner_phone = COALESCE(p_phone, owner_phone),
        owner_name = COALESCE(NULLIF(TRIM(p_owner_name), ''), owner_name),
        region = COALESCE(NULLIF(TRIM(p_board), ''), region),
        primary_domain = COALESCE(NULLIF(TRIM(v_clean_domain), ''), primary_domain),
        branding_json = COALESCE(p_branding, branding_json),
        max_institutes_quota = COALESCE(NULLIF((p_academic_config->>'max_institutes_quota'), '')::int, max_institutes_quota),
        max_students_quota = COALESCE(NULLIF((p_academic_config->>'max_students_quota'), '')::int, max_students_quota),
        revenue_share_pct = COALESCE(NULLIF((p_academic_config->>'revenue_share_pct'), '')::numeric, revenue_share_pct),
        legal_name = COALESCE(NULLIF(TRIM(p_academic_config->>'legal_name'), ''), legal_name),
        gst_number = CASE WHEN v_clear_gst THEN '' ELSE COALESCE(NULLIF(v_gst, ''), gst_number) END,
        pan_masked = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_masked, ''), pan_masked) END,
        pan_hash = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_hash, ''), pan_hash) END,
        aadhaar_last4 = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4) END,
        aadhaar_hash = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_hash, ''), aadhaar_hash) END,
        owner_pan_masked = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_masked, ''), owner_pan_masked) END,
        owner_pan_hash = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_hash, ''), owner_pan_hash) END,
        owner_aadhaar_last4 = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_last4, ''), owner_aadhaar_last4) END,
        owner_aadhaar_hash = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_hash, ''), owner_aadhaar_hash) END,
        address = COALESCE(NULLIF(TRIM(p_address), ''), address),
        contact_email = COALESCE(NULLIF(TRIM(p_institute_email), ''), contact_email),
        contact_phone = COALESCE(NULLIF(TRIM(p_phone), ''), contact_phone),
        updated_at = NOW()
    WHERE id = p_institute_id;

    IF v_pan_hash <> '' OR v_adh_hash <> '' OR v_gst <> '' OR v_clear_pan OR v_clear_adh OR v_clear_gst THEN
        UPDATE public.partner_kyc_records
        SET pan_masked = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_masked, ''), pan_masked) END,
            tax_id_masked = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_masked, ''), tax_id_masked) END,
            pan_hash = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_hash, ''), pan_hash) END,
            pan_verified = CASE WHEN v_clear_pan THEN FALSE WHEN v_pan_hash <> '' THEN TRUE ELSE pan_verified END,
            aadhaar_last4 = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4) END,
            aadhaar_hash = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_hash, ''), aadhaar_hash) END,
            aadhaar_verified = CASE WHEN v_clear_adh THEN FALSE WHEN v_adh_hash <> '' THEN TRUE ELSE aadhaar_verified END,
            owner_pan_masked = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_masked, ''), owner_pan_masked) END,
            owner_pan_hash = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_hash, ''), owner_pan_hash) END,
            owner_aadhaar_last4 = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_last4, ''), owner_aadhaar_last4) END,
            owner_aadhaar_hash = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_hash, ''), owner_aadhaar_hash) END,
            gstin = CASE WHEN v_clear_gst THEN '' ELSE COALESCE(NULLIF(v_gst, ''), gstin) END,
            gst_verified = CASE WHEN v_clear_gst THEN FALSE WHEN v_gst <> '' THEN TRUE ELSE gst_verified END,
            updated_at = NOW()
        WHERE partner_id = p_institute_id;

        IF NOT FOUND AND NOT (v_clear_pan AND v_clear_adh AND v_clear_gst) AND (v_pan_hash <> '' OR v_adh_hash <> '' OR v_gst <> '') THEN
            SELECT id INTO v_linked_app_id
            FROM public.partner_applications
            WHERE partner_id = p_institute_id AND deleted_at IS NULL
            ORDER BY created_at DESC LIMIT 1;

            IF v_linked_app_id IS NOT NULL THEN
                INSERT INTO public.partner_kyc_records (
                    application_id, partner_id, registration_type, pan_masked, tax_id_masked, pan_hash, pan_verified,
                    aadhaar_last4, aadhaar_hash, aadhaar_verified, gstin, gst_verified,
                    owner_pan_masked, owner_pan_hash, owner_aadhaar_last4, owner_aadhaar_hash, verification_status
                ) VALUES (
                    v_linked_app_id, p_institute_id, 'individual', v_pan_masked, v_pan_masked, v_pan_hash, (v_pan_hash <> ''),
                    v_adh_last4, v_adh_hash, (v_adh_hash <> ''), v_gst, (v_gst <> ''),
                    v_pan_masked, v_pan_hash, v_adh_last4, v_adh_hash, 'verified'
                )
                ON CONFLICT (application_id) DO UPDATE SET
                    partner_id = EXCLUDED.partner_id,
                    pan_masked = COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked),
                    pan_hash = COALESCE(NULLIF(EXCLUDED.pan_hash, ''), public.partner_kyc_records.pan_hash),
                    aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.aadhaar_last4, ''), public.partner_kyc_records.aadhaar_last4),
                    aadhaar_hash = COALESCE(NULLIF(EXCLUDED.aadhaar_hash, ''), public.partner_kyc_records.aadhaar_hash),
                    owner_pan_masked = COALESCE(NULLIF(EXCLUDED.owner_pan_masked, ''), public.partner_kyc_records.owner_pan_masked),
                    owner_pan_hash = COALESCE(NULLIF(EXCLUDED.owner_pan_hash, ''), public.partner_kyc_records.owner_pan_hash),
                    owner_aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.owner_aadhaar_last4, ''), public.partner_kyc_records.owner_aadhaar_last4),
                    owner_aadhaar_hash = COALESCE(NULLIF(EXCLUDED.owner_aadhaar_hash, ''), public.partner_kyc_records.owner_aadhaar_hash),
                    gstin = COALESCE(NULLIF(EXCLUDED.gstin, ''), public.partner_kyc_records.gstin),
                    updated_at = NOW();
            END IF;
        END IF;

        UPDATE public.partner_applications
        SET pan_masked = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_masked, ''), pan_masked) END,
            aadhaar_last4 = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_last4, ''), aadhaar_last4) END,
            owner_pan_masked = CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_masked, ''), owner_pan_masked) END,
            owner_aadhaar_last4 = CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_last4, ''), owner_aadhaar_last4) END,
            gstin = CASE WHEN v_clear_gst THEN '' ELSE COALESCE(NULLIF(v_gst, ''), gstin) END,
            updated_at = NOW()
        WHERE partner_id = p_institute_id AND deleted_at IS NULL;

        -- Explicit audit trail of KYC field mutation (masked only — never plaintext Aadhaar/PAN)
        INSERT INTO public.platform_audit_logs (
            actor_id, actor_type, actor_email, target_institute_id, action, resource, resource_id, status, metadata
        ) VALUES (
            p_actor_id, 'platform_user', v_actor_email, p_institute_id,
            CASE WHEN v_clear_pan OR v_clear_adh OR v_clear_gst THEN 'PARTNER_KYC_CLEARED' ELSE 'PARTNER_KYC_UPDATED' END,
            'partner_kyc_records', p_institute_id::text, 'success',
            jsonb_build_object(
                'old_pan_masked', v_old_pan,
                'new_pan_masked', CASE WHEN v_clear_pan THEN '' ELSE COALESCE(NULLIF(v_pan_masked, ''), v_old_pan) END,
                'old_aadhaar_last4', v_old_adh,
                'new_aadhaar_last4', CASE WHEN v_clear_adh THEN '' ELSE COALESCE(NULLIF(v_adh_last4, ''), v_old_adh) END,
                'old_gstin', v_old_gst,
                'new_gstin', CASE WHEN v_clear_gst THEN '' ELSE COALESCE(NULLIF(v_gst, ''), v_old_gst) END
            )
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'institute_id', p_institute_id, 'partner_id', p_institute_id, 'custom_domain', v_clean_domain);
END;
$function$;

-- ----------------------------------------------------------------------------
-- 4. Upgrade fn_platform_get_institute_detail: include documents + kyc_audit
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_get_institute_detail(p_institute_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_hq_id UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_institute JSONB;
    v_partner JSONB;
    v_sub JSONB;
    v_usage JSONB;
    v_features JSONB;
    v_config JSONB;
    v_tickets JSONB;
    v_access_history JSONB;
    v_agreements JSONB;
    v_data_mgmt JSONB;
    v_invitations JSONB;
    v_invoices JSONB;
    v_payments JSONB;
    v_sub_events JSONB;
    v_audit_logs JSONB;
    v_documents JSONB := '[]'::jsonb;
    v_kyc_audit JSONB := '[]'::jsonb;
    v_dpdp_summary JSONB;
    v_onboarding JSONB;
    v_domains JSONB;
    v_telemetry JSONB;
    v_owned_institutes JSONB := '[]'::jsonb;
    v_owner_partner JSONB := '{}'::jsonb;
    v_tagged_people JSONB := '[]'::jsonb;
    v_tagged_people_count INT := 0;
    v_network_tagged_people_count INT := 0;
    v_owned_cnt INT := 0;
    v_students_cnt INT := 0;
    v_teachers_cnt INT := 0;
    v_parents_cnt INT := 0;
    v_staff_cnt INT := 0;
    v_has_admin_active BOOLEAN := FALSE;
    v_has_domain BOOLEAN := FALSE;
    v_has_agreements BOOLEAN := FALSE;
    v_has_active_plan BOOLEAN := FALSE;
    v_has_users BOOLEAN := FALSE;
    v_health_score INT := 0;
    v_is_archived BOOLEAN := FALSE;
    v_is_partner BOOLEAN := FALSE;
    v_owner_partner_id UUID := NULL;
    v_institute_rec RECORD;
    v_partner_rec RECORD;
    v_co_rec RECORD;
BEGIN
    SELECT * INTO v_partner_rec FROM public.master_partners WHERE id = p_institute_id;
    SELECT * INTO v_institute_rec FROM public.institutes WHERE id = p_institute_id;
    SELECT * INTO v_co_rec FROM public.central_organizations WHERE id = p_institute_id;
    IF v_institute_rec.id IS NULL AND v_partner_rec.id IS NULL THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    v_is_partner := (v_partner_rec.id IS NOT NULL);
    v_is_archived := (
        (v_institute_rec.id IS NOT NULL AND v_institute_rec.deleted_at IS NOT NULL)
        OR (v_partner_rec.id IS NOT NULL AND v_partner_rec.deleted_at IS NOT NULL)
    );

    IF NOT v_is_partner THEN
        v_owner_partner_id := COALESCE(
            v_co_rec.root_partner_id,
            CASE WHEN v_co_rec.parent_org_id IS NOT NULL AND v_co_rec.parent_org_id <> v_hq_id THEN v_co_rec.parent_org_id ELSE NULL END
        );
        IF v_owner_partner_id IS NOT NULL THEN
            SELECT COALESCE((
                SELECT jsonb_build_object(
                    'id', mp.id, 'company_name', mp.company_name, 'partner_code', mp.partner_code,
                    'owner_name', mp.owner_name, 'owner_email', mp.owner_email,
                    'primary_domain', mp.primary_domain, 'status', mp.status
                )
                FROM public.master_partners mp WHERE mp.id = v_owner_partner_id LIMIT 1
            ), (
                SELECT jsonb_build_object(
                    'id', co.id, 'company_name', co.name, 'partner_code', co.code,
                    'owner_name', co.owner_name, 'owner_email', co.owner_email,
                    'primary_domain', co.primary_domain, 'status', co.status
                )
                FROM public.central_organizations co WHERE co.id = v_owner_partner_id LIMIT 1
            ), '{}'::jsonb) INTO v_owner_partner;
        END IF;
    ELSE
        SELECT COUNT(*) INTO v_owned_cnt
        FROM public.institutes ci
        LEFT JOIN public.central_organizations co2 ON co2.id = ci.id
        WHERE ci.deleted_at IS NULL
          AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
          AND COALESCE(co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id;

        SELECT COALESCE(jsonb_agg(row_to_json(oi) ORDER BY oi.is_archived ASC, oi.created_at DESC), '[]'::jsonb)
        INTO v_owned_institutes
        FROM (
            SELECT
                ci.id, ci.name, ci.institute_code, ci.custom_domain AS primary_domain,
                ci.owner_name, ci.owner_email,
                CASE WHEN ci.deleted_at IS NOT NULL THEN 'archived' ELSE LOWER(COALESCE(ci.subscription_status, co2.status, 'active')) END AS status,
                (ci.deleted_at IS NOT NULL) AS is_archived, ci.deleted_at, ci.created_at,
                (SELECT COUNT(DISTINCT m.identity_id) FROM public.central_identity_memberships m WHERE m.org_id = ci.id AND (ci.deleted_at IS NOT NULL OR LOWER(COALESCE(m.status, 'active')) = 'active')) AS tagged_people_count
            FROM public.institutes ci
            LEFT JOIN public.central_organizations co2 ON co2.id = ci.id
            WHERE ci.id <> p_institute_id
              AND NOT EXISTS (SELECT 1 FROM public.master_partners mp2 WHERE mp2.id = ci.id)
              AND COALESCE(co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id
        ) oi;
    END IF;

    SELECT COUNT(DISTINCT m.identity_id) INTO v_tagged_people_count
    FROM public.central_identity_memberships m
    WHERE m.org_id = p_institute_id AND (v_is_archived OR LOWER(COALESCE(m.status, 'active')) = 'active');

    IF v_is_partner THEN
        SELECT COUNT(DISTINCT m.identity_id) INTO v_network_tagged_people_count
        FROM public.central_identity_memberships m
        LEFT JOIN public.central_organizations co2 ON co2.id = m.org_id
        WHERE (m.org_id = p_institute_id OR COALESCE(co2.root_partner_id, CASE WHEN co2.parent_org_id <> v_hq_id THEN co2.parent_org_id END) = p_institute_id)
          AND (v_is_archived OR LOWER(COALESCE(m.status, 'active')) = 'active');
    ELSE
        v_network_tagged_people_count := v_tagged_people_count;
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(tp)), '[]'::jsonb)
    INTO v_tagged_people
    FROM (
        SELECT ci.id::text AS identity_id, ci.full_name, ci.email, ci.phone, ci.status AS identity_status,
               m.org_id::text AS org_id, co3.name AS org_name, co3.org_type AS org_type,
               m.role_code, m.portal_scope, m.app_code, m.department, m.designation, m.status AS membership_status, ci.last_login_at
        FROM public.central_identity_memberships m
        JOIN public.central_identities ci ON ci.id = m.identity_id AND ci.deleted_at IS NULL
        LEFT JOIN public.central_organizations co3 ON co3.id = m.org_id
        WHERE (m.org_id = p_institute_id OR (v_is_partner AND (co3.root_partner_id = p_institute_id OR co3.parent_org_id = p_institute_id)))
        ORDER BY (m.org_id = p_institute_id) DESC, m.is_primary DESC, LOWER(COALESCE(ci.full_name, ci.email)) ASC
        LIMIT 150
    ) tp;

    v_partner := CASE WHEN v_partner_rec.id IS NOT NULL THEN to_jsonb(v_partner_rec) - 'pan_hash' - 'aadhaar_hash' - 'owner_pan_hash' - 'owner_aadhaar_hash' ELSE NULL END;

    v_institute := CASE
        WHEN v_institute_rec.id IS NOT NULL THEN to_jsonb(v_institute_rec)
        ELSE jsonb_build_object(
            'id', v_partner_rec.id, 'name', v_partner_rec.company_name, 'institute_code', v_partner_rec.partner_code,
            'institute_email', v_partner_rec.owner_email, 'phone', v_partner_rec.owner_phone,
            'board', v_partner_rec.region, 'owner_name', v_partner_rec.owner_name, 'owner_email', v_partner_rec.owner_email,
            'custom_domain', v_partner_rec.primary_domain, 'subscription_status', UPPER(COALESCE(v_partner_rec.status, 'ACTIVE')),
            'subscription_tier', v_partner_rec.plan_code, 'max_students', v_partner_rec.max_students_quota,
            'branding', COALESCE(v_partner_rec.branding_json, '{}'::jsonb), 'created_at', v_partner_rec.created_at
        )
    END || jsonb_build_object(
        'entity_type', CASE WHEN v_is_partner THEN 'PARTNER' ELSE 'INSTITUTE' END,
        'is_partner', v_is_partner,
        'owner_partner_id', v_owner_partner_id,
        'owner_partner_name', v_owner_partner->>'company_name',
        'owner_partner_code', v_owner_partner->>'partner_code',
        'is_archived', v_is_archived,
        'archived_domain', COALESCE(NULLIF(v_partner_rec.archived_primary_domain, ''), v_institute_rec.archived_custom_domain),
        'tagged_people_count', v_tagged_people_count,
        'network_tagged_people_count', v_network_tagged_people_count
    ) || CASE WHEN v_partner_rec.id IS NOT NULL THEN jsonb_build_object(
        'partner_code', v_partner_rec.partner_code,
        'company_name', v_partner_rec.company_name,
        'legal_name', v_partner_rec.legal_name,
        'gst_number', v_partner_rec.gst_number,
        'pan_masked', v_partner_rec.pan_masked,
        'aadhaar_last4', v_partner_rec.aadhaar_last4,
        'owner_pan_masked', v_partner_rec.owner_pan_masked,
        'owner_aadhaar_last4', v_partner_rec.owner_aadhaar_last4,
        'msme_number', v_partner_rec.msme_number,
        'region', v_partner_rec.region,
        'country', v_partner_rec.country,
        'website', v_partner_rec.website,
        'primary_domain', COALESCE(NULLIF(BTRIM(v_partner_rec.primary_domain), ''), v_institute_rec.custom_domain),
        'api_endpoint_url', v_partner_rec.api_endpoint_url,
        'api_key_prefix', v_partner_rec.api_key_prefix,
        'max_institutes_quota', v_partner_rec.max_institutes_quota,
        'max_students_quota', v_partner_rec.max_students_quota,
        'revenue_share_pct', v_partner_rec.revenue_share_pct,
        'monthly_base_fee', v_partner_rec.monthly_base_fee,
        'institutes_count_reported', GREATEST(COALESCE(v_partner_rec.institutes_count_reported, 0), v_owned_cnt),
        'students_count_reported', v_partner_rec.students_count_reported,
        'active_users_reported', GREATEST(COALESCE(v_partner_rec.active_users_reported, 0), v_network_tagged_people_count),
        'health_score', v_partner_rec.health_score,
        'last_heartbeat_at', v_partner_rec.last_heartbeat_at
    ) ELSE '{}'::jsonb END;

    SELECT jsonb_build_object('subscription', row_to_json(ss), 'plan', row_to_json(sp)::jsonb)
    INTO v_sub
    FROM public.institute_subscriptions ss
    LEFT JOIN public.subscription_plans sp ON sp.id = ss.plan_id OR LOWER(sp.code) = LOWER(ss.plan_code)
    WHERE ss.institute_id = p_institute_id
    ORDER BY ss.created_at DESC
    LIMIT 1;

    v_students_cnt := COALESCE(v_partner_rec.students_count_reported, 0);
    v_teachers_cnt := GREATEST(COALESCE(v_partner_rec.institutes_count_reported, 0), v_owned_cnt);
    v_parents_cnt := COALESCE(v_partner_rec.max_institutes_quota, 25);
    v_staff_cnt := GREATEST(COALESCE(v_partner_rec.active_users_reported, 0), v_network_tagged_people_count);

    SELECT jsonb_build_object(
        'students', v_students_cnt, 'teachers', v_teachers_cnt, 'institutes_managed', v_teachers_cnt,
        'max_institutes_quota', v_parents_cnt, 'parents', v_parents_cnt, 'staff', v_staff_cnt,
        'tagged_people_count', v_tagged_people_count, 'network_tagged_people_count', v_network_tagged_people_count,
        'total_users', GREATEST(v_students_cnt + v_staff_cnt, v_network_tagged_people_count),
        'storage_mb', COALESCE((SELECT file_storage_mb + db_size_mb FROM public.institute_storage_usage WHERE institute_id = p_institute_id LIMIT 1), 0),
        'storage', COALESCE((SELECT row_to_json(su)::jsonb FROM public.institute_storage_usage su WHERE su.institute_id = p_institute_id LIMIT 1), '{}'::jsonb),
        'daily_metrics', COALESCE((SELECT jsonb_agg(row_to_json(dm) ORDER BY dm.metric_date DESC) FROM (SELECT * FROM public.institute_usage_metrics WHERE institute_id = p_institute_id ORDER BY metric_date DESC LIMIT 30) dm), '[]'::jsonb),
        'api_calls_30d', 0, 'active_courses', 0
    ) INTO v_usage;

    SELECT COALESCE((SELECT jsonb_agg(row_to_json(dm) ORDER BY dm.is_primary DESC, dm.created_at DESC) FROM (SELECT * FROM public.partner_domains WHERE partner_id = p_institute_id LIMIT 20) dm), '[]'::jsonb) INTO v_domains;
    SELECT COALESCE((SELECT jsonb_agg(row_to_json(tm) ORDER BY tm.created_at DESC) FROM (SELECT * FROM public.partner_telemetry_logs WHERE partner_id = p_institute_id ORDER BY created_at DESC LIMIT 20) tm), '[]'::jsonb) INTO v_telemetry;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'feature_key', sf.feature_key, 'feature_name', sf.feature_name, 'category', sf.category, 'value_type', sf.value_type,
        'plan_enabled', COALESCE(spf.is_enabled, FALSE), 'plan_limit', spf.limit_value,
        'override_enabled', sfo.is_enabled, 'override_limit', sfo.limit_override,
        'is_overridden', (sfo.id IS NOT NULL),
        'effective_enabled', COALESCE(sfo.is_enabled, spf.is_enabled, FALSE),
        'effective_limit', COALESCE(sfo.limit_override, spf.limit_value, sf.default_limit),
        'override_reason', sfo.reason, 'override_expires_at', sfo.expires_at
    ) ORDER BY sf.display_order), '[]'::jsonb)
    INTO v_features
    FROM public.subscription_features sf
    LEFT JOIN public.institute_subscriptions ss ON ss.institute_id = p_institute_id
    LEFT JOIN public.subscription_plan_features spf ON spf.plan_id = ss.plan_id AND spf.feature_key = sf.feature_key
    LEFT JOIN public.institute_feature_overrides sfo ON sfo.institute_id = p_institute_id AND sfo.feature_key = sf.feature_key AND (sfo.expires_at IS NULL OR sfo.expires_at > NOW());

    SELECT COALESCE((SELECT row_to_json(sc)::jsonb FROM public.system_configurations sc WHERE sc.institute_id = p_institute_id LIMIT 1), '{}'::jsonb) INTO v_config;
    SELECT COALESCE((SELECT jsonb_agg(row_to_json(t) ORDER BY t.created_at DESC) FROM (SELECT id, ticket_code, subject, category, priority, status, escalation_level, created_at, updated_at FROM public.it_support_tickets WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 50) t), '[]'::jsonb) INTO v_tickets;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'id', ssess.id, 'session_code', ssess.session_code, 'actor_name', pu.full_name, 'actor_email', pu.email,
            'reason', ssess.reason, 'status', ssess.status, 'started_at', ssess.started_at, 'expires_at', ssess.expires_at, 'ended_at', ssess.ended_at
        ) ORDER BY ssess.created_at DESC)
        FROM public.support_sessions ssess
        JOIN public.platform_users pu ON pu.id = ssess.platform_user_id
        WHERE ssess.institute_id = p_institute_id LIMIT 30
    ), '[]'::jsonb) INTO v_access_history;

    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'agreement_id', sa.id, 'agreement_code', sa.code, 'title', sa.title, 'agreement_type', sa.agreement_type,
            'is_mandatory', sa.is_mandatory, 'version_id', av.id, 'current_version', av.version_number,
            'accepted', (aa.id IS NOT NULL), 'accepted_at', aa.accepted_at, 'accepted_by_name', aa.accepted_by_name,
            'accepted_by_email', aa.accepted_by_email, 'accepted_by_role', aa.accepted_by_role, 'ip_address', aa.ip_address
        ) ORDER BY sa.is_mandatory DESC, sa.title)
        FROM public.institute_agreements sa
        LEFT JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        LEFT JOIN public.agreement_acceptances aa ON aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id
        WHERE sa.status = 'active'
    ), '[]'::jsonb) INTO v_agreements;

    SELECT jsonb_build_object(
        'storage', COALESCE((SELECT row_to_json(su)::jsonb FROM public.institute_storage_usage su WHERE su.institute_id = p_institute_id), '{}'::jsonb),
        'backups', COALESCE((SELECT jsonb_agg(row_to_json(b)) FROM (SELECT * FROM public.backup_records WHERE institute_id = p_institute_id OR scope = 'full_platform' ORDER BY created_at DESC LIMIT 15) b), '[]'::jsonb),
        'deletion_requests', COALESCE((SELECT jsonb_agg(row_to_json(dr)) FROM (SELECT * FROM public.data_deletion_requests WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 15) dr), '[]'::jsonb),
        'access_requests', COALESCE((SELECT jsonb_agg(row_to_json(ar)) FROM (SELECT * FROM public.data_access_requests WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 15) ar), '[]'::jsonb)
    ) INTO v_data_mgmt;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(inv) ORDER BY inv.created_at DESC)
        FROM (
            SELECT id, email, full_name, phone, role_name, status, expires_at, accepted_at, created_at
            FROM public.institute_admin_invitations WHERE institute_id = p_institute_id
            UNION ALL
            SELECT pi.id, pi.email, pi.full_name, pi.phone, 'admin' AS role_name,
                   CASE WHEN pi.accepted_at IS NOT NULL THEN 'accepted' ELSE 'pending' END AS status,
                   pi.expires_at, pi.accepted_at, pi.created_at
            FROM public.partner_invitations pi
            WHERE pi.partner_id = p_institute_id
              AND NOT EXISTS (SELECT 1 FROM public.institute_admin_invitations iai WHERE iai.institute_id = p_institute_id AND LOWER(iai.email) = LOWER(pi.email))
            LIMIT 20
        ) inv
    ), '[]'::jsonb) INTO v_invitations;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(si) ORDER BY si.created_at DESC)
        FROM (
            SELECT id, invoice_number, institute_id, billing_cycle, subtotal, tax_amount, discount_amount,
                   total_amount, currency, status, due_date, paid_at, notes, coupon_code, created_at
            FROM public.subscription_invoices
            WHERE institute_id = p_institute_id
            UNION ALL
            SELECT pp.id,
                   'INV-' || COALESCE(NULLIF(BTRIM(pp.transaction_ref), ''), UPPER(SUBSTRING(REPLACE(pp.id::text, '-', '') FROM 1 FOR 10))) AS invoice_number,
                   COALESCE(pp.partner_id, pa.partner_id) AS institute_id,
                   'yearly' AS billing_cycle,
                   COALESCE(pp.base_amount, pp.total_amount, 0) AS subtotal,
                   COALESCE(pp.tax_amount, 0) AS tax_amount,
                   COALESCE(pp.discount_amount, 0) AS discount_amount,
                   COALESCE(pp.total_amount, 0) AS total_amount,
                   COALESCE(NULLIF(BTRIM(pp.currency), ''), 'INR') AS currency,
                   CASE WHEN LOWER(COALESCE(pp.status, '')) = 'successful' THEN 'paid' ELSE LOWER(COALESCE(pp.status, 'pending')) END AS status,
                   COALESCE(pp.paid_at, pp.created_at) AS due_date,
                   pp.paid_at,
                   'Partner Onboarding (' || COALESCE(pp.payment_method, 'gateway') || ')' AS notes,
                   pa.coupon_code,
                   COALESCE(pp.paid_at, pp.created_at) AS created_at
            FROM public.partner_payments pp
            LEFT JOIN public.partner_applications pa ON pa.id = pp.application_id
            WHERE (pp.partner_id = p_institute_id OR pa.partner_id = p_institute_id)
              AND LOWER(COALESCE(pp.status, '')) = 'successful'
              AND NOT EXISTS (
                  SELECT 1 FROM public.subscription_invoices si2
                  WHERE si2.institute_id = p_institute_id
                    AND (si2.id = pp.id OR si2.invoice_number = 'INV-' || COALESCE(NULLIF(BTRIM(pp.transaction_ref), ''), UPPER(SUBSTRING(REPLACE(pp.id::text, '-', '') FROM 1 FOR 10))))
              )
            LIMIT 50
        ) si
    ), '[]'::jsonb) INTO v_invoices;

    SELECT COALESCE((
        SELECT jsonb_agg(row_to_json(spay) ORDER BY spay.created_at DESC)
        FROM (
            SELECT sp.id, sp.amount, sp.currency, sp.gateway AS payment_method, sp.gateway AS provider,
                   COALESCE(NULLIF(sp.gateway_payment_id, ''), sp.idempotency_key) AS provider_payment_id,
                   si.invoice_number AS transaction_ref,
                   sp.gateway_order_id, sp.gateway_payment_id, sp.status, sp.webhook_verified, sp.created_at
            FROM public.subscription_payments sp
            LEFT JOIN public.subscription_invoices si ON si.id = sp.invoice_id
            WHERE sp.institute_id = p_institute_id
            UNION ALL
            SELECT pp.id, pp.total_amount AS amount, pp.currency, pp.payment_method,
                   COALESCE(NULLIF(pp.gateway_provider, ''), pp.gateway_name, pp.payment_method) AS provider,
                   COALESCE(NULLIF(pp.gateway_payment_id, ''), pp.transaction_ref) AS provider_payment_id,
                   pp.transaction_ref,
                   pp.gateway_order_id, pp.gateway_payment_id, pp.status,
                   (LOWER(COALESCE(pp.status, '')) = 'successful') AS webhook_verified,
                   COALESCE(pp.paid_at, pp.created_at) AS created_at
            FROM public.partner_payments pp
            LEFT JOIN public.partner_applications pa ON pa.id = pp.application_id
            WHERE (pp.partner_id = p_institute_id OR pa.partner_id = p_institute_id)
              AND NOT EXISTS (
                  SELECT 1 FROM public.subscription_payments sp2
                  WHERE sp2.institute_id = p_institute_id
                    AND sp2.idempotency_key = 'partner-pay:' || pp.id::text
              )
            LIMIT 50
        ) spay
    ), '[]'::jsonb) INTO v_payments;

    -- Uploaded KYC & Loan Documents for Partner 360
    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'id', pd.id::text,
            'application_id', pd.application_id::text,
            'document_type', pd.document_type,
            'file_name', pd.file_name,
            'mime_type', pd.mime_type,
            'file_size_bytes', pd.file_size_bytes,
            'review_status', pd.review_status,
            'created_at', pd.created_at
        ) ORDER BY pd.created_at DESC)
        FROM public.partner_documents pd
        LEFT JOIN public.partner_applications pa ON pa.id = pd.application_id
        WHERE (pd.partner_id = p_institute_id OR pa.partner_id = p_institute_id)
    ), '[]'::jsonb) INTO v_documents;

    -- KYC mutation audit log entries
    SELECT COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
            'id', pal.id::text,
            'action', pal.action,
            'actor_email', pal.actor_email,
            'metadata', pal.metadata,
            'created_at', pal.created_at
        ) ORDER BY pal.created_at DESC)
        FROM (
            SELECT id, action, actor_email, metadata, created_at
            FROM public.platform_audit_logs
            WHERE target_institute_id = p_institute_id
              AND action IN ('PARTNER_KYC_UPDATED', 'PARTNER_KYC_CLEARED')
            ORDER BY created_at DESC LIMIT 20
        ) pal
    ), '[]'::jsonb) INTO v_kyc_audit;

    SELECT COALESCE((SELECT jsonb_agg(row_to_json(se) ORDER BY se.created_at DESC) FROM (SELECT * FROM public.subscription_events WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 25) se), '[]'::jsonb) INTO v_sub_events;
    SELECT COALESCE((SELECT jsonb_agg(row_to_json(al) ORDER BY al.created_at DESC) FROM (SELECT id, user_email AS actor_email, event_type, module, action, resource, status, created_at FROM public.audit_logs WHERE institute_id = p_institute_id ORDER BY created_at DESC LIMIT 30) al), '[]'::jsonb) INTO v_audit_logs;

    SELECT jsonb_build_object(
        'open_dsar', (SELECT COUNT(*) FROM public.data_access_requests WHERE institute_id = p_institute_id AND status NOT IN ('completed', 'rejected')),
        'overdue_dsar', (SELECT COUNT(*) FROM public.data_access_requests WHERE institute_id = p_institute_id AND status NOT IN ('completed', 'rejected') AND due_at < NOW()),
        'mandatory_signed', (
            SELECT COUNT(DISTINCT sa.id) FROM public.institute_agreements sa
            JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
            JOIN public.agreement_acceptances aa ON aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id
            WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
        ),
        'mandatory_total', (SELECT COUNT(*) FROM public.institute_agreements WHERE is_mandatory = TRUE AND status = 'active')
    ) INTO v_dpdp_summary;

    v_has_domain := jsonb_array_length(v_domains) > 0
        OR NULLIF(TRIM(COALESCE(v_partner_rec.primary_domain, '')), '') IS NOT NULL
        OR NULLIF(TRIM(COALESCE(v_institute_rec.custom_domain, '')), '') IS NOT NULL;
    v_has_admin_active := COALESCE(v_partner_rec.status, '') IN ('active', 'trial')
        OR EXISTS (SELECT 1 FROM public.institute_admin_invitations inv WHERE inv.institute_id = p_institute_id AND inv.status = 'accepted')
        OR EXISTS (SELECT 1 FROM public.central_identity_memberships m WHERE m.org_id = p_institute_id);
    v_has_agreements := NOT EXISTS (
        SELECT 1 FROM public.institute_agreements sa
        JOIN public.agreement_versions av ON av.agreement_id = sa.id AND av.is_current = TRUE
        WHERE sa.is_mandatory = TRUE AND sa.status = 'active'
          AND NOT EXISTS (SELECT 1 FROM public.agreement_acceptances aa WHERE aa.institute_id = p_institute_id AND aa.agreement_id = sa.id AND aa.version_id = av.id)
    ) OR EXISTS (SELECT 1 FROM public.partner_agreements pa WHERE pa.partner_id = p_institute_id AND pa.status = 'signed');
    v_has_active_plan := LOWER(COALESCE(v_partner_rec.status, v_institute_rec.subscription_status, '')) IN ('active', 'trial');
    v_has_users := (v_teachers_cnt + v_students_cnt + v_network_tagged_people_count) > 0
        OR EXISTS (SELECT 1 FROM public.profiles p WHERE p.institute_id = p_institute_id);

    v_health_score := COALESCE(v_partner_rec.health_score, LEAST(100, (
        (CASE WHEN v_has_active_plan THEN 30 ELSE 0 END)
        + (CASE WHEN v_has_admin_active THEN 25 ELSE 10 END)
        + (CASE WHEN v_has_agreements THEN 20 ELSE 10 END)
        + (CASE WHEN v_has_users THEN 15 ELSE 5 END)
        + (CASE WHEN v_has_domain THEN 10 ELSE 0 END)
    )));

    v_onboarding := jsonb_build_object(
        'health_score', LEAST(100, v_health_score),
        'domain_configured', v_has_domain,
        'admin_activated', v_has_admin_active,
        'mandatory_agreements_signed', v_has_agreements,
        'plan_active', v_has_active_plan,
        'users_seeded', v_has_users
    );

    RETURN jsonb_build_object(
        'found', TRUE,
        'entity_type', CASE WHEN v_is_partner THEN 'PARTNER' ELSE 'INSTITUTE' END,
        'is_partner', v_is_partner,
        'is_archived', v_is_archived,
        'institute', v_institute,
        'partner', v_partner,
        'owner_partner', v_owner_partner,
        'owned_institutes', v_owned_institutes,
        'tagged_people', v_tagged_people,
        'tagged_people_count', v_tagged_people_count,
        'network_tagged_people_count', v_network_tagged_people_count,
        'domains', v_domains,
        'telemetry_logs', v_telemetry,
        'subscription_bundle', COALESCE(v_sub, '{}'::jsonb),
        'usage', v_usage,
        'features', v_features,
        'configuration', v_config,
        'tickets', v_tickets,
        'access_history', v_access_history,
        'agreements', v_agreements,
        'data_management', v_data_mgmt,
        'invitations', v_invitations,
        'invoices', v_invoices,
        'payments', v_payments,
        'documents', v_documents,
        'kyc_audit', v_kyc_audit,
        'subscription_events', v_sub_events,
        'audit_logs', v_audit_logs,
        'dpdp_summary', v_dpdp_summary,
        'onboarding_summary', v_onboarding
    );
END;
$function$;

-- ----------------------------------------------------------------------------
-- 5. Announcements Stored Procedures (replaces direct table queries in API)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_announcements_stats(
    p_institute_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_total INT := 0;
    v_published INT := 0;
    v_scheduled INT := 0;
    v_draft INT := 0;
    v_expired INT := 0;
    v_aud JSONB := '{}'::jsonb;
BEGIN
    SELECT
        COUNT(*),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(status, '')) = 'published'),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(status, '')) = 'scheduled'),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(status, '')) = 'draft'),
        COUNT(*) FILTER (WHERE LOWER(COALESCE(status, '')) = 'expired')
    INTO v_total, v_published, v_scheduled, v_draft, v_expired
    FROM public.notifications
    WHERE category = 'announcement'
      AND (p_institute_id IS NULL OR institute_id = p_institute_id);

    SELECT COALESCE(jsonb_object_agg(k, cnt), '{}'::jsonb)
    INTO v_aud
    FROM (
        SELECT COALESCE(NULLIF(TRIM(a), ''), 'All') AS k, COUNT(*) AS cnt
        FROM public.notifications n,
             LATERAL jsonb_array_elements_text(
                 CASE WHEN jsonb_typeof(COALESCE(n.metadata->'audience', '[]'::jsonb)) = 'array' AND jsonb_array_length(COALESCE(n.metadata->'audience', '[]'::jsonb)) > 0
                      THEN n.metadata->'audience'
                      ELSE '["All"]'::jsonb
                 END
             ) AS a
        WHERE n.category = 'announcement'
          AND (p_institute_id IS NULL OR n.institute_id = p_institute_id)
        GROUP BY 1
    ) t;

    RETURN jsonb_build_object(
        'total', v_total,
        'published', v_published,
        'scheduled', v_scheduled,
        'draft', v_draft,
        'expired', v_expired,
        'audience_breakdown', CASE WHEN v_aud = '{}'::jsonb THEN jsonb_build_object('All', v_total) ELSE v_aud END
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_announcements_list(
    p_institute_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_audience TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_page INT DEFAULT 1,
    p_page_size INT DEFAULT 10,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'desc'
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_offset INT := GREATEST(0, (COALESCE(p_page, 1) - 1) * LEAST(100, GREATEST(1, COALESCE(p_page_size, 10))));
    v_limit INT := LEAST(100, GREATEST(1, COALESCE(p_page_size, 10)));
    v_total INT := 0;
    v_rows JSONB := '[]'::jsonb;
BEGIN
    SELECT COUNT(*)
    INTO v_total
    FROM public.notifications n
    WHERE n.category = 'announcement'
      AND (p_institute_id IS NULL OR n.institute_id = p_institute_id)
      AND (NULLIF(LOWER(COALESCE(p_status, '')), '') IS NULL OR LOWER(p_status) IN ('all', 'all status') OR LOWER(COALESCE(n.status, '')) = LOWER(p_status))
      AND (NULLIF(LOWER(COALESCE(p_priority, '')), '') IS NULL OR LOWER(p_priority) IN ('all', 'all priorities') OR LOWER(COALESCE(n.priority, '')) = LOWER(p_priority))
      AND (NULLIF(LOWER(COALESCE(p_audience, '')), '') IS NULL OR LOWER(p_audience) IN ('all', 'all audiences') OR COALESCE(n.metadata->'audience', '[]'::jsonb) ? p_audience)
      AND (NULLIF(TRIM(COALESCE(p_search, '')), '') IS NULL OR n.title ILIKE '%' || TRIM(p_search) || '%' OR n.message ILIKE '%' || TRIM(p_search) || '%');

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_rows
    FROM (
        SELECT *
        FROM public.notifications n
        WHERE n.category = 'announcement'
          AND (p_institute_id IS NULL OR n.institute_id = p_institute_id)
          AND (NULLIF(LOWER(COALESCE(p_status, '')), '') IS NULL OR LOWER(p_status) IN ('all', 'all status') OR LOWER(COALESCE(n.status, '')) = LOWER(p_status))
          AND (NULLIF(LOWER(COALESCE(p_priority, '')), '') IS NULL OR LOWER(p_priority) IN ('all', 'all priorities') OR LOWER(COALESCE(n.priority, '')) = LOWER(p_priority))
          AND (NULLIF(LOWER(COALESCE(p_audience, '')), '') IS NULL OR LOWER(p_audience) IN ('all', 'all audiences') OR COALESCE(n.metadata->'audience', '[]'::jsonb) ? p_audience)
          AND (NULLIF(TRIM(COALESCE(p_search, '')), '') IS NULL OR n.title ILIKE '%' || TRIM(p_search) || '%' OR n.message ILIKE '%' || TRIM(p_search) || '%')
        ORDER BY
            CASE WHEN p_sort_by = 'title' AND LOWER(p_sort_dir) = 'asc' THEN n.title END ASC,
            CASE WHEN p_sort_by = 'title' AND LOWER(p_sort_dir) <> 'asc' THEN n.title END DESC,
            CASE WHEN p_sort_by = 'priority' AND LOWER(p_sort_dir) = 'asc' THEN n.priority END ASC,
            CASE WHEN p_sort_by = 'priority' AND LOWER(p_sort_dir) <> 'asc' THEN n.priority END DESC,
            CASE WHEN p_sort_by = 'status' AND LOWER(p_sort_dir) = 'asc' THEN n.status END ASC,
            CASE WHEN p_sort_by = 'status' AND LOWER(p_sort_dir) <> 'asc' THEN n.status END DESC,
            CASE WHEN (p_sort_by IS NULL OR p_sort_by = 'created_at') AND LOWER(p_sort_dir) = 'asc' THEN n.created_at END ASC,
            CASE WHEN (p_sort_by IS NULL OR p_sort_by = 'created_at') AND LOWER(p_sort_dir) <> 'asc' THEN n.created_at END DESC
        LIMIT v_limit OFFSET v_offset
    ) t;

    RETURN jsonb_build_object('announcements', v_rows, 'total_records', v_total);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_announcements_create(
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_row public.notifications%ROWTYPE;
BEGIN
    INSERT INTO public.notifications (
        title, message, body, type, category, priority, status, institute_id,
        reference_type, action_url, portal_scope, actor_id, actor_name, metadata, is_read
    ) VALUES (
        p_payload ->> 'title',
        COALESCE(NULLIF(p_payload ->> 'description', ''), p_payload ->> 'title'),
        COALESCE(NULLIF(p_payload ->> 'description', ''), p_payload ->> 'title'),
        'announcement',
        'announcement',
        LOWER(COALESCE(NULLIF(p_payload ->> 'priority', ''), 'medium')),
        COALESCE(NULLIF(p_payload ->> 'status', ''), 'Published'),
        NULLIF(p_payload ->> 'institute_id', '')::UUID,
        'announcement',
        '/admin/notices',
        'all',
        NULLIF(p_payload ->> 'actor_id', '')::UUID,
        p_payload ->> 'actor_name',
        jsonb_build_object('audience', COALESCE(p_payload -> 'audience', '[]'::jsonb)),
        FALSE
    )
    RETURNING * INTO v_row;

    RETURN row_to_json(v_row)::jsonb;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_announcements_update(
    p_id UUID,
    p_payload JSONB,
    p_caller_institute_id UUID DEFAULT NULL,
    p_is_cross_inst BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_existing public.notifications%ROWTYPE;
    v_meta JSONB;
BEGIN
    SELECT * INTO v_existing FROM public.notifications WHERE id = p_id AND category = 'announcement' LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Announcement not found');
    END IF;
    IF NOT p_is_cross_inst AND COALESCE(v_existing.institute_id::text, '') <> COALESCE(p_caller_institute_id::text, '') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Access denied: Announcement belongs to another institute');
    END IF;

    v_meta := COALESCE(v_existing.metadata, '{}'::jsonb);
    IF p_payload ? 'audience' THEN v_meta := v_meta || jsonb_build_object('audience', COALESCE(p_payload -> 'audience', '[]'::jsonb)); END IF;
    IF p_payload ? 'scheduled_at' AND NULLIF(p_payload ->> 'scheduled_at', '') IS NOT NULL THEN v_meta := v_meta || jsonb_build_object('scheduled_at', p_payload ->> 'scheduled_at'); END IF;
    IF p_payload ? 'published_at' AND NULLIF(p_payload ->> 'published_at', '') IS NOT NULL THEN v_meta := v_meta || jsonb_build_object('published_at', p_payload ->> 'published_at'); END IF;
    IF p_payload ? 'expires_at' AND NULLIF(p_payload ->> 'expires_at', '') IS NOT NULL THEN v_meta := v_meta || jsonb_build_object('expires_at', p_payload ->> 'expires_at'); END IF;

    UPDATE public.notifications
    SET title = COALESCE(NULLIF(p_payload ->> 'title', ''), title),
        message = COALESCE(p_payload ->> 'description', message),
        body = COALESCE(p_payload ->> 'description', body),
        priority = CASE WHEN p_payload ? 'priority' AND NULLIF(p_payload ->> 'priority', '') IS NOT NULL THEN LOWER(p_payload ->> 'priority') ELSE priority END,
        status = COALESCE(NULLIF(p_payload ->> 'status', ''), status),
        institute_id = CASE WHEN p_is_cross_inst AND p_payload ? 'institute_id' THEN NULLIF(p_payload ->> 'institute_id', '')::UUID ELSE institute_id END,
        metadata = v_meta,
        updated_at = NOW()
    WHERE id = p_id
    RETURNING * INTO v_existing;

    RETURN jsonb_build_object('success', TRUE, 'data', row_to_json(v_existing)::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_announcements_delete(
    p_id UUID,
    p_caller_institute_id UUID DEFAULT NULL,
    p_is_cross_inst BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_existing public.notifications%ROWTYPE;
BEGIN
    SELECT * INTO v_existing FROM public.notifications WHERE id = p_id AND category = 'announcement' LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Announcement not found');
    END IF;
    IF NOT p_is_cross_inst AND COALESCE(v_existing.institute_id::text, '') <> COALESCE(p_caller_institute_id::text, '') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Access denied: Announcement belongs to another institute');
    END IF;
    DELETE FROM public.notifications WHERE id = p_id;
    RETURN jsonb_build_object('success', TRUE);
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_announcements_stats(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_announcements_list(UUID, TEXT, TEXT, TEXT, TEXT, INT, INT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_announcements_create(JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_announcements_update(UUID, JSONB, UUID, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_announcements_delete(UUID, UUID, BOOLEAN) TO postgres, service_role;

-- ── 5. Alerts & Notifications SPs (Gap 10) ────────────────────────────────────

CREATE OR REPLACE FUNCTION public.fn_alerts_list_and_stats(
    p_user_id UUID,
    p_is_admin_view BOOLEAN DEFAULT FALSE,
    p_is_cross_inst BOOLEAN DEFAULT FALSE,
    p_eff_institute UUID DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_order TEXT DEFAULT 'desc',
    p_page INT DEFAULT 1,
    p_page_size INT DEFAULT 10,
    p_include_e2e BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_offset INT := GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 10), 1);
    v_limit INT := GREATEST(COALESCE(p_page_size, 10), 1);
    v_sort_by TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_sort_by), ''), 'created_at'));
    v_sort_asc BOOLEAN := LOWER(COALESCE(p_sort_order, 'desc')) = 'asc';
    v_cat TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_category), ''), ''));
    v_pri TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_priority), ''), ''));
    v_stat TEXT := LOWER(COALESCE(NULLIF(BTRIM(p_status), ''), ''));
    v_kw TEXT := CASE WHEN COALESCE(BTRIM(p_search), '') <> '' THEN '%' || LOWER(BTRIM(p_search)) || '%' ELSE NULL END;
    v_stats JSONB;
    v_total BIGINT := 0;
    v_alerts JSONB := '[]'::JSONB;
    v_settings JSONB;
BEGIN
    WITH base_rows AS (
        SELECT
            n.*,
            CASE WHEN n.user_id IS NULL THEN COALESCE(nrr.is_read, FALSE) ELSE COALESCE(n.is_read, FALSE) END AS eff_is_read,
            CASE WHEN n.user_id IS NULL AND COALESCE(nrr.status, '') <> '' THEN nrr.status ELSE COALESCE(n.status, 'New') END AS eff_status
        FROM public.notifications n
        LEFT JOIN public.notification_read_receipts nrr
            ON nrr.notification_id = n.id AND nrr.user_id = p_user_id
        WHERE (n.user_id IS NOT NULL OR NOT COALESCE(nrr.is_dismissed, FALSE))
          AND (p_include_e2e OR COALESCE((n.metadata ->> '_e2e_test')::boolean, FALSE) = FALSE)
          AND (
              CASE
                  WHEN p_is_admin_view THEN
                      CASE
                          WHEN NOT p_is_cross_inst AND p_eff_institute IS NOT NULL THEN
                              (LOWER(COALESCE(n.category, '')) = 'system_alert' AND (n.institute_id IS NULL OR n.institute_id = p_eff_institute))
                              OR n.user_id = p_user_id
                              OR (n.user_id IS NULL AND (n.institute_id IS NULL OR n.institute_id = p_eff_institute) AND LOWER(COALESCE(n.category, '')) IN ('system_alert', 'announcement'))
                          ELSE
                              LOWER(COALESCE(n.category, '')) = 'system_alert'
                              OR n.user_id = p_user_id
                              OR (n.user_id IS NULL AND LOWER(COALESCE(n.category, '')) IN ('system_alert', 'announcement'))
                      END
                  ELSE
                      CASE
                          WHEN p_eff_institute IS NOT NULL THEN
                              n.user_id = p_user_id
                              OR (n.user_id IS NULL AND (n.institute_id IS NULL OR n.institute_id = p_eff_institute) AND LOWER(COALESCE(n.category, '')) IN ('system_alert', 'announcement'))
                          ELSE
                              n.user_id = p_user_id
                              OR (n.user_id IS NULL AND LOWER(COALESCE(n.category, '')) IN ('system_alert', 'announcement'))
                      END
              END
          )
    ),
    filtered_rows AS (
        SELECT *
        FROM base_rows b
        WHERE (
            v_cat = '' OR v_cat = 'all categories'
            OR (v_cat = 'system' AND LOWER(COALESCE(b.category, '')) IN ('system', 'system_alert'))
            OR (v_cat = 'academic' AND (COALESCE(BTRIM(b.category), '') = '' OR LOWER(b.category) = 'academic'))
            OR (v_cat NOT IN ('system', 'academic') AND LOWER(COALESCE(b.category, '')) LIKE '%' || v_cat || '%')
        )
        AND (
            v_pri = '' OR v_pri IN ('all priorities', 'all alerts')
            OR (v_pri = 'unread' AND b.eff_is_read = FALSE)
            OR (v_pri = 'resolved' AND LOWER(b.eff_status) LIKE '%resolved%')
            OR (v_pri = 'info' AND LOWER(COALESCE(b.priority, 'normal')) IN ('info', 'normal', 'low', ''))
            OR (v_pri IN ('critical', 'high', 'warning') AND LOWER(COALESCE(b.priority, '')) LIKE '%' || v_pri || '%')
        )
        AND (
            v_stat = '' OR v_stat = 'all status'
            OR LOWER(b.eff_status) LIKE '%' || v_stat || '%'
        )
        AND (
            v_kw IS NULL
            OR LOWER(COALESCE(b.title, '')) LIKE v_kw
            OR LOWER(COALESCE(b.message, '')) LIKE v_kw
            OR LOWER(COALESCE(b.body, '')) LIKE v_kw
            OR LOWER(COALESCE(b.action_url, '')) LIKE v_kw
        )
    )
    SELECT
        (SELECT jsonb_build_object(
            'total_alerts', COUNT(*),
            'unread_alerts', COUNT(*) FILTER (WHERE eff_is_read = FALSE),
            'critical_alerts', COUNT(*) FILTER (WHERE LOWER(COALESCE(priority, '')) = 'critical'),
            'high_alerts', COUNT(*) FILTER (WHERE LOWER(COALESCE(priority, '')) = 'high'),
            'warning_alerts', COUNT(*) FILTER (WHERE LOWER(COALESCE(priority, '')) = 'warning'),
            'info_alerts', COUNT(*) FILTER (WHERE LOWER(COALESCE(priority, 'normal')) IN ('info', 'normal', 'low', '')),
            'resolved_alerts', COUNT(*) FILTER (WHERE LOWER(eff_status) = 'resolved'),
            'in_progress_alerts', COUNT(*) FILTER (WHERE LOWER(eff_status) IN ('in progress', 'in_progress')),
            'resolved_today_alerts', COUNT(*) FILTER (WHERE LOWER(eff_status) = 'resolved' AND COALESCE(updated_at, created_at)::date = CURRENT_DATE)
        ) FROM base_rows),
        (SELECT COUNT(*) FROM filtered_rows),
        COALESCE((
            SELECT jsonb_agg(sub.item)
            FROM (
                SELECT (to_jsonb(f) - 'eff_is_read' - 'eff_status') || jsonb_build_object('is_read', f.eff_is_read, 'status', f.eff_status) AS item
                FROM filtered_rows f
                ORDER BY
                    CASE WHEN v_sort_asc AND v_sort_by = 'title' THEN f.title END ASC,
                    CASE WHEN NOT v_sort_asc AND v_sort_by = 'title' THEN f.title END DESC,
                    CASE WHEN v_sort_asc AND v_sort_by = 'category' THEN COALESCE(f.category, 'Academic') END ASC,
                    CASE WHEN NOT v_sort_asc AND v_sort_by = 'category' THEN COALESCE(f.category, 'Academic') END DESC,
                    CASE WHEN v_sort_asc AND v_sort_by = 'action_url' THEN COALESCE(NULLIF(BTRIM(f.action_url), ''), '/') END ASC,
                    CASE WHEN NOT v_sort_asc AND v_sort_by = 'action_url' THEN COALESCE(NULLIF(BTRIM(f.action_url), ''), '/') END DESC,
                    CASE WHEN v_sort_asc AND v_sort_by = 'priority' THEN COALESCE(f.priority, 'normal') END ASC,
                    CASE WHEN NOT v_sort_asc AND v_sort_by = 'priority' THEN COALESCE(f.priority, 'normal') END DESC,
                    CASE WHEN v_sort_asc AND v_sort_by = 'status' THEN f.eff_status END ASC,
                    CASE WHEN NOT v_sort_asc AND v_sort_by = 'status' THEN f.eff_status END DESC,
                    CASE WHEN v_sort_asc THEN f.created_at END ASC,
                    CASE WHEN NOT v_sort_asc THEN f.created_at END DESC,
                    CASE WHEN v_sort_asc THEN f.id END ASC,
                    CASE WHEN NOT v_sort_asc THEN f.id END DESC
                LIMIT v_limit OFFSET v_offset
            ) sub
        ), '[]'::JSONB)
    INTO v_stats, v_total, v_alerts;

    SELECT jsonb_build_object(
        'email_notifications', COALESCE(email_notifications, TRUE),
        'sms_alerts', COALESCE(sms_alerts, FALSE),
        'push_notifications', COALESCE(push_notifications, TRUE),
        'system_alert_sounds', COALESCE(system_alert_sounds, FALSE)
    )
    INTO v_settings
    FROM public.profiles WHERE id = p_user_id LIMIT 1;

    IF v_settings IS NULL THEN
        SELECT jsonb_build_object(
            'email_notifications', COALESCE((preferences->>'email_notifications')::boolean, TRUE),
            'sms_alerts', COALESCE((preferences->>'sms_alerts')::boolean, FALSE),
            'push_notifications', COALESCE((preferences->>'push_notifications')::boolean, TRUE),
            'system_alert_sounds', COALESCE((preferences->>'system_alert_sounds')::boolean, FALSE)
        )
        INTO v_settings
        FROM public.platform_users WHERE id = p_user_id LIMIT 1;
    END IF;

    IF v_settings IS NULL THEN
        v_settings := jsonb_build_object(
            'email_notifications', TRUE,
            'sms_alerts', FALSE,
            'push_notifications', TRUE,
            'system_alert_sounds', FALSE
        );
    END IF;

    RETURN jsonb_build_object(
        'alerts', COALESCE(v_alerts, '[]'::JSONB),
        'total', COALESCE(v_total, 0),
        'stats', COALESCE(v_stats, '{}'::JSONB),
        'breakdown', jsonb_build_object(
            'critical', COALESCE((v_stats->>'critical_alerts')::int, 0),
            'high', COALESCE((v_stats->>'high_alerts')::int, 0),
            'warning', COALESCE((v_stats->>'warning_alerts')::int, 0),
            'info', COALESCE((v_stats->>'info_alerts')::int, 0)
        ),
        'settings', v_settings
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_alerts_create(p_payload JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_priority TEXT := LOWER(COALESCE(p_payload->>'priority', 'normal'));
    v_status TEXT := COALESCE(NULLIF(BTRIM(p_payload->>'status'), ''), 'New');
    v_row public.notifications%ROWTYPE;
BEGIN
    IF v_priority NOT IN ('critical', 'high', 'warning') THEN
        v_priority := 'normal';
    END IF;
    INSERT INTO public.notifications (
        title, message, body, type, category, institute_id, priority,
        status, is_read, action_url, created_by, created_at
    ) VALUES (
        p_payload->>'title',
        COALESCE(NULLIF(p_payload->>'description', ''), p_payload->>'title'),
        COALESCE(NULLIF(p_payload->>'description', ''), p_payload->>'title'),
        COALESCE(NULLIF(BTRIM(p_payload->>'type'), ''), 'system_alert'),
        'system_alert',
        NULLIF(p_payload->>'institute_id', '')::UUID,
        v_priority,
        v_status,
        (LOWER(v_status) = 'resolved'),
        NULLIF(BTRIM(p_payload->>'action_url'), ''),
        NULLIF(p_payload->>'created_by', '')::UUID,
        NOW()
    )
    RETURNING * INTO v_row;
    RETURN to_jsonb(v_row);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_alerts_update(
    p_alert_id UUID,
    p_user_id UUID,
    p_is_admin BOOLEAN,
    p_is_cross_inst BOOLEAN,
    p_eff_institute UUID,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_target public.notifications%ROWTYPE;
    v_is_own BOOLEAN;
    v_is_broadcast BOOLEAN;
    v_has_content_edit BOOLEAN;
    v_eff_read BOOLEAN;
    v_status TEXT := NULLIF(p_payload->>'status', '');
    v_pri TEXT := CASE WHEN p_payload ? 'priority' AND p_payload->>'priority' IS NOT NULL THEN LOWER(p_payload->>'priority') ELSE NULL END;
BEGIN
    SELECT * INTO v_target FROM public.notifications WHERE id = p_alert_id LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Alert not found');
    END IF;

    v_is_own := (v_target.user_id = p_user_id);
    v_is_broadcast := (v_target.user_id IS NULL AND (v_target.institute_id IS NULL OR (p_eff_institute IS NOT NULL AND v_target.institute_id = p_eff_institute)));
    v_has_content_edit := ((p_payload ? 'title' AND p_payload->>'title' IS NOT NULL)
                        OR (p_payload ? 'description' AND p_payload->>'description' IS NOT NULL)
                        OR (p_payload ? 'priority' AND p_payload->>'priority' IS NOT NULL)
                        OR (p_payload ? 'action_url' AND p_payload->>'action_url' IS NOT NULL));

    IF v_target.user_id IS NULL AND (v_is_broadcast OR p_is_admin) AND NOT v_has_content_edit THEN
        v_eff_read := COALESCE((p_payload->>'is_read')::boolean, LOWER(COALESCE(v_status, '')) = 'resolved');
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, status, read_at, updated_at)
        VALUES (
            p_alert_id, p_user_id, v_eff_read,
            COALESCE(v_status, CASE WHEN v_eff_read THEN 'Resolved' ELSE 'New' END),
            CASE WHEN v_eff_read THEN NOW() ELSE NULL END, NOW()
        )
        ON CONFLICT (notification_id, user_id) DO UPDATE SET
            is_read = EXCLUDED.is_read,
            status = COALESCE(NULLIF(v_status, ''), public.notification_read_receipts.status),
            read_at = COALESCE(public.notification_read_receipts.read_at, EXCLUDED.read_at),
            updated_at = NOW();
        RETURN jsonb_build_object('success', TRUE, 'row', to_jsonb(v_target) || jsonb_build_object('is_read', v_eff_read) || CASE WHEN v_status IS NOT NULL THEN jsonb_build_object('status', v_status) ELSE '{}'::JSONB END);
    END IF;

    IF NOT p_is_admin THEN
        IF NOT v_is_own AND NOT v_is_broadcast THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'You can only update your own alerts and notifications');
        END IF;
        IF v_has_content_edit THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Only administrators can edit alert content or priority');
        END IF;
    ELSE
        IF NOT v_is_own AND NOT v_is_broadcast AND NOT p_is_cross_inst THEN
            IF p_eff_institute IS NOT NULL AND COALESCE(v_target.institute_id::text, '') <> p_eff_institute::text THEN
                RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Cross-institute alert modification is forbidden');
            END IF;
        END IF;
    END IF;

    UPDATE public.notifications SET
        updated_at = NOW(),
        updated_by = p_user_id,
        title = CASE WHEN p_is_admin AND p_payload ? 'title' AND p_payload->>'title' IS NOT NULL THEN p_payload->>'title' ELSE title END,
        message = CASE WHEN p_is_admin AND p_payload ? 'description' AND p_payload->>'description' IS NOT NULL THEN p_payload->>'description' ELSE message END,
        priority = CASE WHEN p_is_admin AND v_pri IS NOT NULL THEN CASE WHEN v_pri IN ('critical','high','warning') THEN v_pri ELSE 'normal' END ELSE priority END,
        action_url = CASE WHEN p_is_admin AND p_payload ? 'action_url' AND p_payload->>'action_url' IS NOT NULL THEN NULLIF(BTRIM(p_payload->>'action_url'), '') ELSE action_url END,
        status = COALESCE(v_status, status),
        is_read = CASE
            WHEN p_payload ? 'is_read' AND p_payload->>'is_read' IS NOT NULL THEN (p_payload->>'is_read')::boolean
            WHEN LOWER(COALESCE(v_status, '')) = 'resolved' THEN TRUE
            WHEN LOWER(COALESCE(v_status, '')) = 'new' THEN FALSE
            ELSE is_read
        END
    WHERE id = p_alert_id
    RETURNING * INTO v_target;

    RETURN jsonb_build_object('success', TRUE, 'row', to_jsonb(v_target));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_alerts_delete(
    p_alert_id UUID,
    p_user_id UUID,
    p_is_admin_del BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_user_id UUID;
BEGIN
    SELECT user_id INTO v_user_id FROM public.notifications WHERE id = p_alert_id LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Alert not found');
    END IF;
    IF COALESCE(v_user_id::text, '') <> p_user_id::text AND NOT p_is_admin_del THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'You can only dismiss/delete notifications addressed to you');
    END IF;
    DELETE FROM public.notifications WHERE id = p_alert_id;
    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_alerts_bulk_update(
    p_ids UUID[],
    p_action TEXT,
    p_user_id UUID,
    p_is_admin BOOLEAN,
    p_is_admin_del BOOLEAN,
    p_is_cross_inst BOOLEAN,
    p_eff_institute UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    IF p_ids IS NULL OR array_length(p_ids, 1) IS NULL THEN
        RETURN jsonb_build_object('success', TRUE);
    END IF;
    IF p_action = 'delete' THEN
        IF p_is_admin AND NOT p_is_admin_del THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Missing delete permission');
        END IF;
        DELETE FROM public.notifications n
        WHERE n.id = ANY(p_ids)
          AND (p_is_admin OR n.user_id = p_user_id)
          AND (NOT p_is_admin OR p_is_cross_inst OR p_eff_institute IS NULL OR n.institute_id = p_eff_institute);
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, is_dismissed, read_at)
        SELECT n.id, p_user_id, TRUE, TRUE, NOW()
        FROM public.notifications n
        WHERE n.id = ANY(p_ids) AND n.user_id IS NULL
        ON CONFLICT (notification_id, user_id) DO UPDATE SET is_dismissed = TRUE, is_read = TRUE, updated_at = NOW();
    ELSIF p_action = 'read' THEN
        UPDATE public.notifications n SET is_read = TRUE, read_at = COALESCE(n.read_at, NOW()), updated_at = NOW()
        WHERE n.id = ANY(p_ids)
          AND (p_is_admin OR n.user_id = p_user_id)
          AND (NOT p_is_admin OR p_is_cross_inst OR p_eff_institute IS NULL OR n.institute_id = p_eff_institute);
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, read_at)
        SELECT n.id, p_user_id, TRUE, NOW()
        FROM public.notifications n
        WHERE n.id = ANY(p_ids) AND n.user_id IS NULL
        ON CONFLICT (notification_id, user_id) DO UPDATE SET is_read = TRUE, read_at = COALESCE(public.notification_read_receipts.read_at, NOW()), updated_at = NOW();
    ELSIF p_action = 'unread' THEN
        UPDATE public.notifications n SET is_read = FALSE, updated_at = NOW()
        WHERE n.id = ANY(p_ids)
          AND (p_is_admin OR n.user_id = p_user_id)
          AND (NOT p_is_admin OR p_is_cross_inst OR p_eff_institute IS NULL OR n.institute_id = p_eff_institute);
        DELETE FROM public.notification_read_receipts WHERE notification_id = ANY(p_ids) AND user_id = p_user_id;
    ELSIF p_action = 'resolve' THEN
        UPDATE public.notifications n SET is_read = TRUE, read_at = COALESCE(n.read_at, NOW()), status = 'Resolved', updated_at = NOW()
        WHERE n.id = ANY(p_ids)
          AND (p_is_admin OR n.user_id = p_user_id)
          AND (NOT p_is_admin OR p_is_cross_inst OR p_eff_institute IS NULL OR n.institute_id = p_eff_institute);
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, status, read_at)
        SELECT n.id, p_user_id, TRUE, 'Resolved', NOW()
        FROM public.notifications n
        WHERE n.id = ANY(p_ids) AND n.user_id IS NULL
        ON CONFLICT (notification_id, user_id) DO UPDATE SET is_read = TRUE, status = 'Resolved', read_at = COALESCE(public.notification_read_receipts.read_at, NOW()), updated_at = NOW();
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Unsupported bulk action');
    END IF;
    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_alerts_read_all(
    p_user_id UUID,
    p_eff_institute UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    UPDATE public.notifications SET is_read = TRUE, read_at = COALESCE(read_at, NOW()), updated_at = NOW()
    WHERE user_id = p_user_id AND COALESCE(is_read, FALSE) = FALSE;
    IF p_eff_institute IS NOT NULL THEN
        INSERT INTO public.notification_read_receipts (notification_id, user_id, is_read, read_at)
        SELECT n.id, p_user_id, TRUE, NOW()
        FROM public.notifications n
        WHERE n.user_id IS NULL AND (n.institute_id IS NULL OR n.institute_id = p_eff_institute)
        ON CONFLICT (notification_id, user_id) DO UPDATE SET is_read = TRUE, read_at = COALESCE(public.notification_read_receipts.read_at, NOW()), updated_at = NOW();
    END IF;
    RETURN jsonb_build_object('success', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_alerts_update_settings(
    p_user_id UUID,
    p_email BOOLEAN,
    p_sms BOOLEAN,
    p_push BOOLEAN,
    p_sounds BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    UPDATE public.profiles SET
        email_notifications = p_email,
        sms_alerts = p_sms,
        push_notifications = p_push,
        system_alert_sounds = p_sounds,
        updated_at = NOW()
    WHERE id = p_user_id;

    UPDATE public.platform_users SET
        preferences = COALESCE(preferences, '{}'::jsonb) || jsonb_build_object(
            'email_notifications', p_email,
            'sms_alerts', p_sms,
            'push_notifications', p_push,
            'system_alert_sounds', p_sounds
        ),
        updated_at = NOW()
    WHERE id = p_user_id;

    RETURN jsonb_build_object('success', TRUE);
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_alerts_list_and_stats(UUID, BOOLEAN, BOOLEAN, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INT, INT, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_alerts_create(JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_alerts_update(UUID, UUID, BOOLEAN, BOOLEAN, UUID, JSONB) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_alerts_delete(UUID, UUID, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_alerts_bulk_update(UUID[], TEXT, UUID, BOOLEAN, BOOLEAN, BOOLEAN, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_alerts_read_all(UUID, UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_alerts_update_settings(UUID, BOOLEAN, BOOLEAN, BOOLEAN, BOOLEAN) TO postgres, service_role;

COMMIT;
