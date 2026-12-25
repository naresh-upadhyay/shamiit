-- ============================================================================
-- Migration 076: Fix notices.deleted_at filter in fn_get_pending_approvals_inbox
-- ============================================================================
BEGIN;

CREATE OR REPLACE FUNCTION public.fn_get_pending_approvals_inbox(
    p_actor_id UUID,
    p_scope TEXT DEFAULT 'platform'
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_items JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(jsonb_agg(item ORDER BY created_at DESC), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT jsonb_build_object(
            'id', s.id::TEXT,
            'domain', 'support_session',
            'domain_label', 'Support Access',
            'title', 'Support Access: ' || COALESCE(i.name, 'Partner Org'),
            'subtitle', COALESCE(s.reason, 'Sensitive support access request'),
            'requester_name', COALESCE(pu.full_name, pu.email, 'Staff'),
            'priority', 'high',
            'status', s.status,
            'institute_id', s.institute_id::TEXT,
            'created_at', s.created_at,
            'action_url', '/platform/support-sessions/' || s.id::TEXT
        ) AS item, s.created_at
        FROM public.support_sessions s
        LEFT JOIN public.institutes i ON i.id = s.institute_id
        LEFT JOIN public.platform_users pu ON pu.id = s.platform_user_id
        WHERE s.status = 'pending_approval' AND p_scope = 'platform'

        UNION ALL
        SELECT jsonb_build_object(
            'id', mr.id,
            'domain', 'module_request',
            'domain_label', 'Module Request',
            'title', 'Enable Module: ' || COALESCE(m.name, mr.module_id),
            'subtitle', COALESCE(i.name, '') || COALESCE(' — ' || NULLIF(mr.reason, ''), ''),
            'requester_name', mr.requested_by_name,
            'priority', LOWER(COALESCE(mr.priority, 'medium')),
            'status', mr.status,
            'institute_id', mr.institute_id::TEXT,
            'created_at', mr.created_at,
            'action_url', '/platform/modules'
        ) AS item, mr.created_at
        FROM public.module_requests mr
        LEFT JOIN public.modules m ON m.id = mr.module_id
        LEFT JOIN public.institutes i ON i.id = mr.institute_id
        WHERE LOWER(COALESCE(mr.status, '')) = 'pending' AND p_scope = 'platform'

        UNION ALL
        SELECT jsonb_build_object(
            'id', dr.id::TEXT,
            'domain', 'dpdp_deletion',
            'domain_label', 'DPDP Erasure',
            'title', 'Data Deletion (' || dr.request_code || '): ' || dr.target_scope,
            'subtitle', COALESCE(dr.target_email, '') || ' — ' || dr.reason,
            'requester_name', dr.requester_name,
            'priority', 'high',
            'status', dr.status,
            'institute_id', dr.institute_id::TEXT,
            'created_at', dr.created_at,
            'action_url', '/platform/data-management/deletions'
        ) AS item, dr.created_at
        FROM public.data_deletion_requests dr
        WHERE dr.status IN ('pending_review', 'dependency_checked') AND p_scope = 'platform'

        UNION ALL
        SELECT jsonb_build_object(
            'id', la.id::TEXT,
            'domain', 'leave_application',
            'domain_label', 'Leave Approval',
            'title', 'Leave (' || COALESCE(la.request_code, 'LV') || '): ' || la.leave_type,
            'subtitle', la.start_date::TEXT || ' to ' || la.end_date::TEXT || ' (' || la.billable_days || 'd)',
            'requester_name', COALESCE(pr.full_name, 'Applicant'),
            'priority', 'normal',
            'status', la.status,
            'institute_id', la.institute_id::TEXT,
            'created_at', la.created_at,
            'action_url', CASE WHEN p_scope = 'platform' THEN '/platform/hr/attendance?tab=2&leave_id=' || la.id::TEXT ELSE '/admin/attendance?tab=2&leave_id=' || la.id::TEXT END
        ) AS item, la.created_at
        FROM public.leave_applications la
        LEFT JOIN public.profiles pr ON pr.id = la.applicant_id
        WHERE LOWER(COALESCE(la.status, '')) = 'pending'

        UNION ALL
        SELECT jsonb_build_object(
            'id', f.id::TEXT,
            'domain', 'finance_voucher',
            'domain_label', 'Voucher Approval',
            'title', f.entry_type || ' Voucher: ' || f.title,
            'subtitle', COALESCE(f.reference_no || ' • ', '') || 'INR ' || f.amount::TEXT,
            'requester_name', COALESCE(pr.full_name, 'Finance Staff'),
            'priority', CASE WHEN f.amount >= 50000 THEN 'high' ELSE 'normal' END,
            'status', f.status,
            'institute_id', f.institute_id::TEXT,
            'created_at', f.created_at,
            'action_url', CASE WHEN p_scope = 'platform' THEN '/platform/finance?id=' || f.id::TEXT ELSE '/admin/fees?id=' || f.id::TEXT END
        ) AS item, f.created_at
        FROM public.finance_manual_entries f
        LEFT JOIN public.profiles pr ON pr.id = f.created_by
        WHERE LOWER(COALESCE(f.status, '')) = 'pending'

        UNION ALL
        SELECT jsonb_build_object(
            'id', w.id::TEXT,
            'domain', 'work_review',
            'domain_label', 'Work Review',
            'title', COALESCE(w.item_code || ' ', '') || w.title,
            'subtitle', 'Awaiting reviewer sign-off',
            'requester_name', COALESCE(pu.full_name, 'Assignee'),
            'priority', LOWER(COALESCE(w.priority, 'medium')),
            'status', w.status,
            'institute_id', w.target_institute_id::TEXT,
            'created_at', w.updated_at,
            'action_url', '/platform/work/board?item_id=' || w.id::TEXT
        ) AS item, w.updated_at AS created_at
        FROM public.platform_work_items w
        LEFT JOIN public.platform_users pu ON pu.id = w.assignee_id
        WHERE w.deleted_at IS NULL AND LOWER(COALESCE(w.status, '')) = 'in_review' AND p_scope = 'platform'

        UNION ALL
        SELECT jsonb_build_object(
            'id', n.id::TEXT,
            'domain', 'notice_approval',
            'domain_label', 'Notice Approval',
            'title', n.title,
            'subtitle', 'Category: ' || COALESCE(n.category, 'General'),
            'requester_name', COALESCE(n.author_name, 'Author'),
            'priority', LOWER(COALESCE(n.priority, 'normal')),
            'status', n.status,
            'institute_id', n.institute_id::TEXT,
            'created_at', n.created_at,
            'action_url', CASE WHEN p_scope = 'platform' THEN '/platform/announcements' ELSE '/admin/notices?notice_id=' || n.id::TEXT END
        ) AS item, n.created_at
        FROM public.notices n
        WHERE n.deleted_at IS NULL
          AND LOWER(COALESCE(n.status, '')) IN ('pending_approval', 'pending approval', 'pending')
    ) q;

    RETURN jsonb_build_object('items', v_items, 'total', jsonb_array_length(v_items));
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_emit_role_notifications(
    p_institute_id uuid,
    p_roles text[],
    p_permission_keys text[],
    p_title text,
    p_message text,
    p_type text,
    p_category text DEFAULT 'System'::text,
    p_priority text DEFAULT 'normal'::text,
    p_reference_id uuid DEFAULT NULL::uuid,
    p_reference_type text DEFAULT NULL::text,
    p_action_url text DEFAULT NULL::text,
    p_portal_scope text DEFAULT 'admin'::text,
    p_exclude_user_id uuid DEFAULT NULL::uuid,
    p_metadata jsonb DEFAULT '{}'::jsonb
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_cnt INT := 0;
    v_uid UUID;
    v_norm_roles TEXT[];
BEGIN
    SELECT ARRAY(SELECT LOWER(TRIM(x)) FROM unnest(COALESCE(p_roles, ARRAY[]::text[])) x) INTO v_norm_roles;

    IF LOWER(COALESCE(p_portal_scope, 'admin')) = 'platform' THEN
        FOR v_uid IN
            SELECT DISTINCT pu.id
            FROM public.platform_users pu
            LEFT JOIN public.platform_user_roles pur ON pur.platform_user_id = pu.id
            LEFT JOIN public.platform_role_permissions prp ON prp.role_id = pur.role_id
            WHERE pu.deleted_at IS NULL
              AND LOWER(COALESCE(pu.status, 'active')) = 'active'
              AND (p_exclude_user_id IS NULL OR pu.id <> p_exclude_user_id)
              AND (
                  pu.is_platform_owner = TRUE
                  OR (array_length(p_permission_keys, 1) > 0 AND prp.permission_key = ANY(p_permission_keys))
              )
        LOOP
            PERFORM public.fn_emit_notification(
                p_institute_id, v_uid, p_title, p_message, p_type, p_category, p_priority,
                p_reference_id, p_reference_type, p_action_url, 'platform', p_exclude_user_id, NULL, NULL, p_metadata, NULL
            );
            v_cnt := v_cnt + 1;
        END LOOP;
        RETURN v_cnt;
    END IF;

    IF p_institute_id IS NULL THEN
        RETURN 0;
    END IF;

    FOR v_uid IN
        SELECT DISTINCT p.id
        FROM public.profiles p
        LEFT JOIN public.app_roles ar ON ar.id = p.role_id
        LEFT JOIN public.rbac_role_permissions rrp ON rrp.role_id = p.role_id
        WHERE p.institute_id = p_institute_id
          AND LOWER(COALESCE(p.status, 'active')) = 'active'
          AND (p_exclude_user_id IS NULL OR p.id <> p_exclude_user_id)
          AND (
              (array_length(v_norm_roles, 1) > 0 AND (
                  LOWER(COALESCE(p.role, '')) = ANY(v_norm_roles)
                  OR LOWER(COALESCE(ar.name, '')) = ANY(v_norm_roles)
                  OR LOWER(COALESCE(ar.code, '')) = ANY(v_norm_roles)
              ))
              OR (array_length(p_permission_keys, 1) > 0 AND rrp.permission_key = ANY(p_permission_keys))
          )
    LOOP
        PERFORM public.fn_emit_notification(
            p_institute_id, v_uid, p_title, p_message, p_type, p_category, p_priority,
            p_reference_id, p_reference_type, p_action_url, COALESCE(p_portal_scope, 'admin'),
            p_exclude_user_id, NULL, NULL, p_metadata, NULL
        );
        v_cnt := v_cnt + 1;
    END LOOP;
    RETURN v_cnt;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_process_deletion_request(
    p_request_id uuid,
    p_action text,
    p_legal_hold boolean DEFAULT false,
    p_legal_hold_reason text DEFAULT NULL::text,
    p_actor_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_req RECORD;
    v_dep JSONB := '{}'::jsonb;
    v_inv_count INT := 0;
    v_users_count INT := 0;
    v_tickets_count INT := 0;
    v_agreements_count INT := 0;
    v_storage_mb NUMERIC(12,2) := 0;
    v_receipt TEXT;
    v_redacted INT := 0;
    v_tmp INT := 0;
    v_reason TEXT := NULLIF(TRIM(COALESCE(p_legal_hold_reason, '')), '');
BEGIN
    SELECT * INTO v_req FROM public.data_deletion_requests WHERE id = p_request_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Deletion request not found');
    END IF;

    IF v_req.institute_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_inv_count FROM public.subscription_invoices WHERE institute_id = v_req.institute_id AND LOWER(status) = 'paid';
        SELECT COUNT(*) INTO v_users_count FROM public.profiles WHERE institute_id = v_req.institute_id;
        SELECT COUNT(*) INTO v_tickets_count FROM public.it_support_tickets WHERE institute_id = v_req.institute_id AND LOWER(status) NOT IN ('resolved', 'closed');
        SELECT COUNT(*) INTO v_agreements_count FROM public.agreement_acceptances WHERE institute_id = v_req.institute_id;
        SELECT COALESCE(file_storage_mb + db_size_mb, 0) INTO v_storage_mb FROM public.institute_storage_usage WHERE institute_id = v_req.institute_id;
    END IF;

    v_dep := COALESCE(v_req.dependency_report, '{}'::jsonb) || jsonb_build_object(
        'paid_invoices_count', v_inv_count,
        'institute_users_count', v_users_count,
        'open_tickets_count', v_tickets_count,
        'agreement_acceptances_count', v_agreements_count,
        'storage_used_mb', COALESCE(v_storage_mb, 0),
        'checked_at', NOW()
    );

    IF p_legal_hold OR LOWER(COALESCE(p_action, '')) = 'legal_hold' THEN
        UPDATE public.data_deletion_requests
        SET status = 'legal_hold',
            legal_retention_exception = TRUE,
            legal_hold_reason = COALESCE(v_reason, 'Retained under statutory tax & DPDP educational record rule'),
            dependency_report = v_dep,
            updated_at = NOW()
        WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'legal_hold', 'dependency_report', v_dep);
    END IF;

    IF LOWER(p_action) = 'release_hold' THEN
        UPDATE public.data_deletion_requests
        SET status = 'dependency_checked',
            legal_retention_exception = FALSE,
            legal_hold_reason = NULL,
            dependency_report = v_dep,
            updated_at = NOW()
        WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'dependency_checked', 'dependency_report', v_dep);
    ELSIF LOWER(p_action) = 'check_dependencies' THEN
        UPDATE public.data_deletion_requests SET status = 'dependency_checked', dependency_report = v_dep, updated_at = NOW() WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'dependency_checked', 'dependency_report', v_dep);
    ELSIF LOWER(p_action) = 'approve' THEN
        IF v_req.legal_retention_exception THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Release active legal hold before approving erasure');
        END IF;
        UPDATE public.data_deletion_requests SET status = 'approved', dependency_report = v_dep, approved_by = p_actor_id, updated_at = NOW() WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'approved', 'dependency_report', v_dep);
    ELSIF LOWER(p_action) = 'reject' THEN
        IF v_reason IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Rejection reason is required');
        END IF;
        UPDATE public.data_deletion_requests
        SET status = 'rejected',
            rejection_reason = v_reason,
            dependency_report = v_dep,
            approved_by = p_actor_id,
            updated_at = NOW()
        WHERE id = p_request_id;
        RETURN jsonb_build_object('success', TRUE, 'status', 'rejected', 'rejection_reason', v_reason);
    ELSIF LOWER(p_action) = 'execute' THEN
        IF v_req.legal_retention_exception THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Cannot execute deletion while legal retention exception is active');
        END IF;
        IF LOWER(COALESCE(v_req.status, '')) <> 'approved' THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Deletion request must be approved before execution');
        END IF;

        IF v_req.target_scope = 'institute_tenant' AND v_req.institute_id IS NOT NULL THEN
            UPDATE public.institutes SET deleted_at = NOW(), subscription_status = 'cancelled', updated_at = NOW() WHERE id = v_req.institute_id;
            GET DIAGNOSTICS v_tmp = ROW_COUNT;
            v_redacted := v_redacted + v_tmp;
        ELSIF v_req.target_scope = 'user' THEN
            UPDATE public.profiles
            SET full_name = 'Redacted User',
                email = 'redacted+' || LEFT(id::TEXT, 8) || '@erased.local',
                phone = NULL,
                status = 'Inactive',
                updated_at = NOW()
            WHERE (v_req.target_user_id IS NOT NULL AND id = v_req.target_user_id)
               OR (NULLIF(TRIM(COALESCE(v_req.target_email, '')), '') IS NOT NULL AND LOWER(email) = LOWER(TRIM(v_req.target_email)));
            GET DIAGNOSTICS v_tmp = ROW_COUNT;
            v_redacted := v_redacted + v_tmp;

            UPDATE public.platform_users
            SET full_name = 'Redacted User',
                phone = NULL,
                status = 'disabled',
                deleted_at = COALESCE(deleted_at, NOW()),
                updated_at = NOW()
            WHERE (v_req.target_user_id IS NOT NULL AND id = v_req.target_user_id)
               OR (NULLIF(TRIM(COALESCE(v_req.target_email, '')), '') IS NOT NULL AND LOWER(email) = LOWER(TRIM(v_req.target_email)));
            GET DIAGNOSTICS v_tmp = ROW_COUNT;
            v_redacted := v_redacted + v_tmp;

            UPDATE public.master_users
            SET full_name = 'Redacted User',
                phone = '',
                status = 'inactive',
                deleted_at = COALESCE(deleted_at, NOW()),
                updated_at = NOW()
            WHERE (v_req.target_user_id IS NOT NULL AND (id = v_req.target_user_id OR auth_user_id = v_req.target_user_id))
               OR (NULLIF(TRIM(COALESCE(v_req.target_email, '')), '') IS NOT NULL AND LOWER(email) = LOWER(TRIM(v_req.target_email)));
            GET DIAGNOSTICS v_tmp = ROW_COUNT;
            v_redacted := v_redacted + v_tmp;
        END IF;

        v_receipt := ENCODE(SHA256(CONVERT_TO(v_req.request_code || COALESCE(v_req.target_email, '') || NOW()::text, 'UTF8')), 'hex');
        v_dep := v_dep || jsonb_build_object('erasure_receipt_sha256', v_receipt, 'redacted_records', v_redacted, 'executed_at', NOW());
        UPDATE public.data_deletion_requests
        SET status = 'completed',
            dependency_report = v_dep,
            executed_at = NOW(),
            approved_by = COALESCE(approved_by, p_actor_id),
            updated_at = NOW()
        WHERE id = p_request_id;

        RETURN jsonb_build_object('success', TRUE, 'status', 'completed', 'erasure_receipt_sha256', v_receipt, 'redacted_records', v_redacted, 'dependency_report', v_dep);
    END IF;

    RETURN jsonb_build_object('success', FALSE, 'error', 'Invalid action');
END;
$function$;

INSERT INTO public.schema_migrations (version)
VALUES ('076_fix_approvals_inbox_notices_deleted_at.sql')
ON CONFLICT (version) DO NOTHING;

COMMIT;
