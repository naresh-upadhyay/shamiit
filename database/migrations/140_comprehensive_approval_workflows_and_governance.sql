-- ============================================================================
-- Migration 140: Comprehensive Approval Workflows, Governance, Self-Approval
--                Standardization & Disconnected Queues Unification (MASTER)
-- ============================================================================
BEGIN;

-- ----------------------------------------------------------------------------
-- 1. Schema Extensions for Maker-Checker & Audit Governance (Idempotent)
-- ----------------------------------------------------------------------------
ALTER TABLE public.communication_message_queue
    ADD COLUMN IF NOT EXISTS approved_by UUID,
    ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS rejected_by UUID,
    ADD COLUMN IF NOT EXISTS rejected_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS rejection_reason TEXT;

ALTER TABLE public.maintenance_requests
    ADD COLUMN IF NOT EXISTS approval_status TEXT NOT NULL DEFAULT 'NOT_REQUIRED',
    ADD COLUMN IF NOT EXISTS cost_approved_by UUID,
    ADD COLUMN IF NOT EXISTS cost_approved_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS cost_approval_notes TEXT;

ALTER TABLE public.safety_incidents
    ADD COLUMN IF NOT EXISTS override_signed_by UUID,
    ADD COLUMN IF NOT EXISTS override_signed_by_name TEXT,
    ADD COLUMN IF NOT EXISTS override_signed_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS sign_off_notes TEXT;

ALTER TABLE public.recruitment_offers
    DROP CONSTRAINT IF EXISTS recruitment_offers_status_check;
ALTER TABLE public.recruitment_offers
    ADD CONSTRAINT recruitment_offers_status_check CHECK (
        status = ANY (ARRAY[
            'Draft'::text,
            'Pending Approval'::text,
            'Approved'::text,
            'Approval Rejected'::text,
            'Sent'::text,
            'Accepted'::text,
            'Rejected'::text,
            'Expired'::text,
            'Withdrawn'::text
        ])
    );

ALTER TABLE public.recruitment_offers
    ADD COLUMN IF NOT EXISTS approval_requested_by UUID,
    ADD COLUMN IF NOT EXISTS approval_requested_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS approved_by UUID,
    ADD COLUMN IF NOT EXISTS approved_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS approval_notes TEXT;

-- ----------------------------------------------------------------------------
-- 2. Support Session Helper SPs (replaces raw SQL with invalid columns)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_platform_get_support_approvers()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_ids JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(jsonb_agg(id::TEXT), '[]'::jsonb)
    INTO v_ids
    FROM (
        SELECT DISTINCT pu.id
        FROM public.platform_users pu
        LEFT JOIN public.platform_user_roles pur
               ON pur.platform_user_id = pu.id AND COALESCE(pur.is_active, TRUE) = TRUE
        LEFT JOIN public.platform_roles pr
               ON pr.id = pur.role_id AND COALESCE(pr.is_active, TRUE) = TRUE
        WHERE pu.deleted_at IS NULL
          AND LOWER(COALESCE(pu.status, 'active')) = 'active'
          AND (
              COALESCE(pu.is_platform_owner, FALSE) = TRUE
              OR COALESCE(pr.is_system_owner, FALSE) = TRUE
              OR UPPER(COALESCE(pr.code, '')) IN ('COMPANY_OWNER', 'PLATFORM_OWNER', 'PLATFORM_SUPER_ADMIN', 'SUPER_ADMIN', 'OWNER')
          )
        LIMIT 25
    ) q;
    RETURN v_ids;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_platform_get_support_session_meta(p_session_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_row RECORD;
BEGIN
    SELECT id, platform_user_id, institute_id, status, requires_approval, reason
    INTO v_row
    FROM public.support_sessions
    WHERE id = p_session_id
    LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;
    RETURN jsonb_build_object(
        'found', TRUE,
        'id', v_row.id::TEXT,
        'requested_by', v_row.platform_user_id::TEXT,
        'institute_id', v_row.institute_id::TEXT,
        'status', v_row.status,
        'requires_approval', COALESCE(v_row.requires_approval, FALSE),
        'reason', v_row.reason
    );
END;
$function$;

-- ----------------------------------------------------------------------------
-- 3. Fix fn_resolve_notification_action_url for Master App (/platform/* paths,
--    Zero /admin/* 404s)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_resolve_notification_action_url(
    p_reference_type TEXT,
    p_reference_id UUID DEFAULT NULL::uuid,
    p_type TEXT DEFAULT NULL::text,
    p_category TEXT DEFAULT NULL::text,
    p_portal_scope TEXT DEFAULT 'all'::text,
    p_metadata JSONB DEFAULT '{}'::jsonb
) RETURNS TEXT
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_ref_type TEXT := LOWER(TRIM(COALESCE(p_reference_type, '')));
    v_type TEXT := LOWER(TRIM(COALESCE(p_type, '')));
    v_cat TEXT := LOWER(TRIM(COALESCE(p_category, '')));
    v_ref TEXT := COALESCE(p_reference_id::text, NULLIF(TRIM(COALESCE(p_metadata->>'entity_id', '')), ''));
    v_tab TEXT := NULLIF(TRIM(COALESCE(p_metadata->>'tab', '')), '');
    v_explicit TEXT := NULLIF(TRIM(COALESCE(p_metadata->>'action_url', '')), '');
BEGIN
    IF v_explicit IS NOT NULL THEN
        IF v_explicit LIKE '/admin/hr/%' THEN
            RETURN REPLACE(v_explicit, '/admin/hr/', '/platform/hr/');
        ELSIF v_explicit LIKE '/admin/%' THEN
            RETURN REPLACE(v_explicit, '/admin/', '/platform/');
        END IF;
        RETURN v_explicit;
    END IF;

    IF v_ref_type IN ('partner_application') OR v_type IN ('partner_application_submitted') THEN
        RETURN '/platform/partners/hub?tab=1' || CASE WHEN v_ref IS NOT NULL THEN '&app_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('partner_kyc') OR v_type IN ('partner_kyc_submitted') THEN
        RETURN '/platform/partners/hub?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&kyc_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('partner_loan') OR v_type IN ('partner_loan_submitted') THEN
        RETURN '/platform/partners/hub?tab=3' || CASE WHEN v_ref IS NOT NULL THEN '&loan_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('support_session', 'support_access_approval') THEN
        RETURN '/platform/support-sessions' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('module_request') OR v_type = 'module_request' THEN
        RETURN '/platform/modules?tab=3' || CASE WHEN v_ref IS NOT NULL THEN '&request_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('data_deletion_request', 'dpdp_deletion') OR v_type IN ('data_deletion', 'dpdp_deletion') THEN
        RETURN '/platform/data-management/deletions' || CASE WHEN v_ref IS NOT NULL THEN '?request_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('backup_record') OR v_type = 'backup_failed' THEN
        RETURN '/platform/backups';
    ELSIF v_ref_type IN ('it_support_ticket', 'ticket', 'support_ticket') OR v_type IN ('ticket', 'support_ticket') THEN
        RETURN '/platform/tickets' || CASE WHEN v_ref IS NOT NULL THEN '?ticket_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('institute', 'partner') THEN
        RETURN '/platform/institutes' || CASE WHEN v_ref IS NOT NULL THEN '/' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('platform_work_item', 'platform_work_comment', 'work_item', 'work_item_comment', 'work_approval', 'work_review') OR v_type IN ('work_assigned', 'work_updated', 'work_comment', 'work_approval', 'work_review') THEN
        RETURN '/platform/work/board' || CASE WHEN v_ref IS NOT NULL THEN '?item_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('platform_calendar_event', 'platform_calendar_rsvp', 'schedule', 'calendar_event', 'schedule_participant', 'schedule_approval') OR v_type IN ('calendar_schedule', 'calendar_invite', 'calendar_rsvp', 'schedule_approval') THEN
        RETURN '/platform/calendar' || CASE WHEN v_ref IS NOT NULL THEN '?event_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('platform_message_thread', 'platform_message', 'group_message', 'direct_message', 'message') OR v_type IN ('platform_message', 'message', 'direct_message', 'group_message') THEN
        RETURN '/platform/messages' || CASE WHEN v_ref IS NOT NULL THEN '?chat_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('live_chat', 'live_chat_conversation') OR v_type = 'live_chat' THEN
        RETURN '/platform/live-chat' || CASE WHEN v_ref IS NOT NULL THEN '?conv_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('leave_application', 'leave', 'permission_request') OR v_type IN ('leave_request', 'leave_decision', 'leave_application') THEN
        RETURN '/platform/hr/attendance?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&leave_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('attendance_correction') THEN
        RETURN '/platform/hr/attendance?tab=3' || CASE WHEN v_ref IS NOT NULL THEN '&request_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('document_approval', 'user_document', 'document') OR v_type = 'document_approval' THEN
        RETURN '/platform/documents' || CASE WHEN v_ref IS NOT NULL THEN '?doc_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('recruitment', 'candidate', 'interview', 'onboarding', 'onboarding_document', 'recruitment_offer') THEN
        RETURN CASE WHEN v_ref_type IN ('onboarding', 'onboarding_document') THEN '/platform/hr/onboarding' ELSE '/platform/hr/recruitment' END || CASE WHEN v_ref IS NOT NULL THEN '?id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('salary_advance', 'staff_salary_advance') THEN
        RETURN '/platform/hr/payroll' || CASE WHEN v_ref IS NOT NULL THEN '?tab=advances&id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('hr_document', 'hr_policy', 'hr_acknowledgement') OR v_type = 'hr_policy' OR (v_cat = 'hr' AND v_ref_type NOT IN ('recruitment', 'candidate', 'interview', 'onboarding', 'onboarding_document', 'recruitment_offer', 'salary_advance', 'staff_salary_advance', 'leave_application', 'leave', 'permission_request', 'attendance_correction')) THEN
        RETURN '/platform/hr/policies' || CASE WHEN v_ref IS NOT NULL THEN '?policy_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('space_booking', 'booking', 'maintenance_request', 'safety_incident') OR v_type = 'space_booking' THEN
        RETURN '/platform/offices' || CASE
            WHEN v_ref_type = 'maintenance_request' THEN '?tab=2' || CASE WHEN v_ref IS NOT NULL THEN '&request_id=' || v_ref ELSE '' END
            WHEN v_ref_type = 'safety_incident' THEN '?tab=3' || CASE WHEN v_ref IS NOT NULL THEN '&incident_id=' || v_ref ELSE '' END
            ELSE '?tab=1' || CASE WHEN v_ref IS NOT NULL THEN '&booking_id=' || v_ref ELSE '' END
        END;
    ELSIF v_ref_type IN ('platform_announcement', 'announcement', 'notice', 'notice_approval', 'message_queue', 'message_queue_approval') OR v_cat = 'announcement' OR v_type = 'notice_approval' THEN
        RETURN '/platform/announcements' || CASE WHEN v_ref IS NOT NULL THEN '?notice_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('blog_comment') THEN
        RETURN '/platform/website?tab=blogs' || CASE WHEN v_ref IS NOT NULL THEN '&comment_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('lms_course') THEN
        RETURN '/platform/lms' || CASE WHEN v_ref IS NOT NULL THEN '?course_id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('salary_advance', 'staff_salary_advance') THEN
        RETURN '/platform/hr/payroll' || CASE WHEN v_ref IS NOT NULL THEN '?tab=advances&id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('voucher', 'budget', 'finance_voucher') OR v_type IN ('voucher_approval', 'finance_voucher') THEN
        RETURN '/platform/finance?tab=' || COALESCE(v_tab, '4') || CASE WHEN v_ref IS NOT NULL THEN '&id=' || v_ref ELSE '' END;
    ELSIF v_ref_type IN ('xp_transaction', 'xp_goal', 'xp_goal_milestone', 'xp_reward_redemption', 'xp_appeal', 'appraisal_cycle') OR v_type IN ('xp_awarded', 'xp_transaction', 'xp_goal_milestone') THEN
        RETURN '/platform/leaderboard' || CASE
            WHEN v_tab IS NOT NULL THEN '?tab=' || v_tab
            WHEN v_ref_type = 'xp_goal_milestone' THEN '?tab=3'
            WHEN v_ref_type = 'xp_reward_redemption' THEN '?tab=rewards'
            WHEN v_ref_type = 'appraisal_cycle' THEN '?tab=4'
            ELSE '?tab=approvals'
        END;
    ELSIF v_ref_type IN ('contact_query', 'website_enquiry') OR v_type IN ('contact_query', 'inquiry') THEN
        RETURN '/platform/contact-queries' || CASE WHEN v_ref IS NOT NULL THEN '?query_id=' || v_ref ELSE '' END;
    END IF;

    RETURN '/platform/notifications';
END;
$function$;

-- ----------------------------------------------------------------------------
-- 4. Upgrade Unified Approvals Inbox (25+ domains, zero /admin/* 404s)
-- ----------------------------------------------------------------------------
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
    SELECT COALESCE(jsonb_agg(item ORDER BY created_at DESC NULLS LAST), '[]'::jsonb)
    INTO v_items
    FROM (
        -- 1. Support Sessions
        SELECT jsonb_build_object(
            'id', s.id::TEXT,
            'domain', 'support_session',
            'domain_label', 'Support Access',
            'title', 'Support Access: ' || COALESCE(i.name, 'Institute'),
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
        WHERE s.status = 'pending_approval'

        UNION ALL
        -- 2. Module Requests
        SELECT jsonb_build_object(
            'id', mr.id::TEXT,
            'domain', 'module_request',
            'domain_label', 'Module Request',
            'title', 'Enable Module: ' || COALESCE(m.name, mr.module_id),
            'subtitle', COALESCE(i.name, '') || COALESCE(' — ' || NULLIF(mr.reason, ''), ''),
            'requester_name', COALESCE(mr.requested_by_name, 'Requester'),
            'priority', LOWER(COALESCE(mr.priority, 'medium')),
            'status', mr.status,
            'institute_id', mr.institute_id::TEXT,
            'created_at', mr.created_at,
            'action_url', '/platform/modules?tab=3&request_id=' || mr.id::TEXT
        ) AS item, mr.created_at
        FROM public.module_requests mr
        LEFT JOIN public.modules m ON m.id = mr.module_id
        LEFT JOIN public.institutes i ON i.id = mr.institute_id
        WHERE LOWER(COALESCE(mr.status, '')) = 'pending'

        UNION ALL
        -- 3. DPDP Deletion Requests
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
            'action_url', '/platform/data-management/deletions?request_id=' || dr.id::TEXT
        ) AS item, dr.created_at
        FROM public.data_deletion_requests dr
        WHERE dr.status IN ('pending_review', 'dependency_checked')

        UNION ALL
        -- 4. Partner Onboarding Applications
        SELECT jsonb_build_object(
            'id', pa.id::TEXT,
            'domain', 'partner_application',
            'domain_label', 'Partner Application',
            'title', COALESCE(pa.application_code || ': ', '') || COALESCE(NULLIF(pa.legal_business_name, ''), NULLIF(pa.full_name, ''), 'Partner Applicant'),
            'subtitle', COALESCE(pa.plan_code, 'Starter') || ' • ' || COALESCE(pa.zone_summary, pa.city, 'Region'),
            'requester_name', COALESCE(NULLIF(pa.full_name, ''), pa.email, 'Applicant'),
            'priority', 'high',
            'status', pa.status,
            'created_at', COALESCE(pa.submitted_at, pa.created_at),
            'action_url', '/platform/partners/hub?tab=1&app_id=' || pa.id::TEXT
        ) AS item, COALESCE(pa.submitted_at, pa.created_at) AS created_at
        FROM public.partner_applications pa
        WHERE pa.deleted_at IS NULL
          AND UPPER(COALESCE(pa.status, '')) IN (
            'KYC_UNDER_REVIEW',
            'PAYMENT_VERIFICATION_PENDING',
            'LOAN_SUBMITTED',
            'LOAN_UNDER_REVIEW',
            'LOAN_DOCUMENTS_REQUIRED',
            'PARTNER_ACTIVATION_PENDING'
        )

        UNION ALL
        -- 5. Partner KYC Records
        SELECT jsonb_build_object(
            'id', pk.id::TEXT,
            'domain', 'partner_kyc',
            'domain_label', 'Partner KYC',
            'title', 'KYC Review: ' || COALESCE(pa.application_code, 'Partner') || ' (' || COALESCE(NULLIF(pk.pan_masked, ''), NULLIF(pk.business_reg_number, ''), pk.registration_type) || ')',
            'subtitle', COALESCE(NULLIF(pa.legal_business_name, ''), NULLIF(pa.full_name, ''), 'Applicant') || ' • ' || UPPER(REPLACE(COALESCE(pk.verification_status, 'pending'), '_', ' ')),
            'requester_name', COALESCE(NULLIF(pa.full_name, ''), pa.email, 'Applicant'),
            'priority', 'high',
            'status', pk.verification_status,
            'created_at', pk.created_at,
            'action_url', '/platform/partners/hub?tab=2&kyc_id=' || pk.id::TEXT,
            'metadata', jsonb_build_object('application_id', pk.application_id::TEXT)
        ) AS item, pk.created_at
        FROM public.partner_kyc_records pk
        LEFT JOIN public.partner_applications pa ON pa.id = pk.application_id
        WHERE LOWER(COALESCE(pk.verification_status, '')) IN ('pending', 'under_review', 'resubmit_required')

        UNION ALL
        -- 6. Partner Loan Applications
        SELECT jsonb_build_object(
            'id', pl.id::TEXT,
            'domain', 'partner_loan',
            'domain_label', 'Partner Loan',
            'title', COALESCE(pl.loan_reference || ': ', '') || pl.applicant_name,
            'subtitle', 'Financing: INR ' || COALESCE(pl.requested_financing_amount, 0)::TEXT || ' • ' || COALESCE(pl.plan_code, ''),
            'requester_name', pl.applicant_name,
            'priority', 'high',
            'status', pl.status,
            'created_at', pl.submitted_at,
            'action_url', '/platform/partners/hub?tab=3&loan_id=' || pl.id::TEXT,
            'metadata', jsonb_build_object('application_id', pl.application_id::TEXT)
        ) AS item, pl.submitted_at AS created_at
        FROM public.partner_loan_applications pl
        WHERE UPPER(COALESCE(pl.status, '')) IN ('SUBMITTED', 'UNDER_REVIEW', 'DOCUMENTS_REQUIRED', 'VERIFICATION_PENDING')

        UNION ALL
        -- 7. Platform Work Items (In Review)
        SELECT jsonb_build_object(
            'id', w.id::TEXT,
            'domain', 'work_review',
            'domain_label', 'Work Review',
            'title', COALESCE(w.item_code || ' ', '') || w.title,
            'subtitle', 'Awaiting reviewer sign-off',
            'requester_name', COALESCE(pu.full_name, pu2.full_name, 'Assignee'),
            'priority', LOWER(COALESCE(w.priority, 'medium')),
            'status', w.status,
            'institute_id', w.target_institute_id::TEXT,
            'created_at', w.updated_at,
            'action_url', '/platform/work/board?item_id=' || w.id::TEXT,
            'metadata', jsonb_build_object('work_scope', 'platform')
        ) AS item, w.updated_at AS created_at
        FROM public.platform_work_items w
        LEFT JOIN public.platform_users pu ON pu.id = w.assignee_id
        LEFT JOIN public.platform_users pu2 ON pu2.id = w.reporter_id
        WHERE w.deleted_at IS NULL
          AND LOWER(COALESCE(w.status, '')) = 'in_review'

        UNION ALL
        -- 8. Company Work Items (In Review)
        SELECT jsonb_build_object(
            'id', wi.id::TEXT,
            'domain', 'work_review',
            'domain_label', 'Work Review',
            'title', COALESCE(wi.item_number || ' ', '') || wi.title,
            'subtitle', 'Internal work awaiting reviewer sign-off',
            'requester_name', COALESCE(pr.full_name, 'Team Member'),
            'priority', LOWER(COALESCE(wi.priority, 'medium')),
            'status', wi.status,
            'institute_id', wi.institute_id::TEXT,
            'created_at', wi.updated_at,
            'action_url', '/platform/work/board?item_id=' || wi.id::TEXT,
            'metadata', jsonb_build_object('work_scope', 'institute')
        ) AS item, wi.updated_at AS created_at
        FROM public.work_items wi
        LEFT JOIN public.profiles pr ON pr.id = wi.created_by
        WHERE wi.deleted_at IS NULL
          AND COALESCE(wi.is_archived, FALSE) = FALSE
          AND UPPER(COALESCE(wi.status, '')) = 'IN_REVIEW'

        UNION ALL
        -- 9. Leave Applications
        SELECT jsonb_build_object(
            'id', la.id::TEXT,
            'domain', 'leave_application',
            'domain_label', 'Leave Approval',
            'title', 'Leave (' || COALESCE(la.request_code, 'LV') || '): ' || la.leave_type,
            'subtitle', la.start_date::TEXT || ' to ' || la.end_date::TEXT || ' (' || COALESCE(la.billable_days, la.duration_days, 1) || 'd)',
            'requester_name', COALESCE(pr.full_name, 'Applicant'),
            'priority', 'normal',
            'status', la.status,
            'institute_id', la.institute_id::TEXT,
            'created_at', la.created_at,
            'action_url', '/platform/hr/attendance?tab=2&leave_id=' || la.id::TEXT
        ) AS item, la.created_at
        FROM public.leave_applications la
        LEFT JOIN public.profiles pr ON pr.id = la.applicant_id
        WHERE LOWER(COALESCE(la.status, '')) = 'pending'

        UNION ALL
        -- 10. Short Permission Requests
        SELECT jsonb_build_object(
            'id', pm.id::TEXT,
            'domain', 'permission_request',
            'domain_label', 'Short Permission',
            'title', 'Permission (' || COALESCE(pm.request_code, 'PRM') || '): ' || pm.permission_type,
            'subtitle', pm.permission_date::TEXT || ' • ' || pm.start_time::TEXT || ' - ' || pm.end_time::TEXT,
            'requester_name', COALESCE(pr.full_name, 'Staff'),
            'priority', 'normal',
            'status', pm.status,
            'institute_id', pm.institute_id::TEXT,
            'created_at', pm.created_at,
            'action_url', '/platform/hr/attendance?tab=2&request_id=' || pm.id::TEXT
        ) AS item, pm.created_at
        FROM public.permission_requests pm
        LEFT JOIN public.profiles pr ON pr.id = pm.applicant_id
        WHERE UPPER(COALESCE(pm.status, '')) = 'PENDING'

        UNION ALL
        -- 11. Attendance Corrections
        SELECT jsonb_build_object(
            'id', ac.id::TEXT,
            'domain', 'attendance_correction',
            'domain_label', 'Attendance Correction',
            'title', 'Correction (' || COALESCE(ac.request_code, 'COR') || '): ' || COALESCE(ac.requested_status, 'PRESENT'),
            'subtitle', ac.attendance_date::TEXT || ' • ' || COALESCE(NULLIF(ac.reason, ''), 'Regularization'),
            'requester_name', COALESCE(pr.full_name, 'User'),
            'priority', 'normal',
            'status', ac.status,
            'institute_id', ac.institute_id::TEXT,
            'created_at', ac.created_at,
            'action_url', '/platform/hr/attendance?tab=3&request_id=' || ac.id::TEXT
        ) AS item, ac.created_at
        FROM public.attendance_correction_requests ac
        LEFT JOIN public.profiles pr ON pr.id = ac.student_id
        WHERE UPPER(COALESCE(ac.status, '')) = 'PENDING'

        UNION ALL
        -- 12. Staff Salary Advances
        SELECT jsonb_build_object(
            'id', sa.id::TEXT,
            'domain', 'salary_advance',
            'domain_label', 'Salary Advance',
            'title', 'Salary Advance: INR ' || sa.amount::TEXT || ' (' || sa.purpose_type || ')',
            'subtitle', COALESCE(NULLIF(sa.reason, ''), sa.repayment_months::TEXT || ' monthly installments'),
            'requester_name', COALESCE(pr.full_name, 'Staff'),
            'priority', CASE WHEN sa.amount >= 50000 THEN 'high' ELSE 'normal' END,
            'status', sa.status,
            'institute_id', sa.institute_id::TEXT,
            'created_at', sa.created_at,
            'action_url', '/platform/hr/payroll?tab=advances&id=' || sa.id::TEXT
        ) AS item, sa.created_at
        FROM public.staff_salary_advances sa
        LEFT JOIN public.profiles pr ON pr.id = sa.staff_id
        WHERE LOWER(COALESCE(sa.status, '')) = 'pending'

        UNION ALL
        -- 13. Notice & Announcement Approvals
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
            'action_url', '/platform/announcements?notice_id=' || n.id::TEXT
        ) AS item, n.created_at
        FROM public.notices n
        WHERE n.deleted_at IS NULL
          AND LOWER(COALESCE(n.status, '')) IN ('pending_approval', 'pending approval', 'pending')

        UNION ALL
        -- 14. Communication Message Queue Awaiting Approval
        SELECT jsonb_build_object(
            'id', mq.id::TEXT,
            'domain', 'message_queue_approval',
            'domain_label', 'Broadcast Approval',
            'title', COALESCE(mq.queue_code || ': ', '') || mq.message_title,
            'subtitle', UPPER(mq.channel) || ' • To: ' || mq.recipient_name,
            'requester_name', COALESCE(mq.sender_identity, 'Messaging Desk'),
            'priority', LOWER(COALESCE(mq.priority, 'normal')),
            'status', mq.status,
            'institute_id', mq.institute_id::TEXT,
            'created_at', mq.created_at,
            'action_url', '/platform/announcements?tab=queue&queue_id=' || mq.id::TEXT
        ) AS item, mq.created_at
        FROM public.communication_message_queue mq
        WHERE UPPER(COALESCE(mq.status, '')) = 'AWAITING_APPROVAL'

        UNION ALL
        -- 15. Finance Vouchers
        SELECT jsonb_build_object(
            'id', f.id::TEXT,
            'domain', 'finance_voucher',
            'domain_label', 'Voucher Approval',
            'title', f.entry_type || ' Voucher: ' || f.title,
            'subtitle', COALESCE(NULLIF(f.reference_no, '') || ' • ', '') || 'INR ' || f.amount::TEXT,
            'requester_name', COALESCE(pr.full_name, 'Finance Staff'),
            'priority', CASE WHEN f.amount >= 50000 THEN 'high' ELSE 'normal' END,
            'status', f.status,
            'institute_id', f.institute_id::TEXT,
            'created_at', f.created_at,
            'action_url', '/platform/finance?tab=4&id=' || f.id::TEXT
        ) AS item, f.created_at
        FROM public.finance_manual_entries f
        LEFT JOIN public.profiles pr ON pr.id = f.created_by
        WHERE LOWER(COALESCE(f.status, '')) = 'pending'

        UNION ALL
        -- 16. HR Policies Pending Review
        SELECT jsonb_build_object(
            'id', hp.id::TEXT,
            'domain', 'hr_policy',
            'domain_label', 'HR Policy',
            'title', 'Policy (' || COALESCE(hp.policy_code, 'POL') || '): ' || hp.title,
            'subtitle', COALESCE(hp.category_name, 'General') || ' • v' || COALESCE(hp.current_version, '1.0'),
            'requester_name', COALESCE(hp.policy_owner_name, pr.full_name, 'HR Team'),
            'priority', 'normal',
            'status', hp.status,
            'institute_id', hp.institute_id::TEXT,
            'created_at', COALESCE(hp.updated_at, hp.created_at),
            'action_url', '/platform/hr/policies?policy_id=' || hp.id::TEXT
        ) AS item, COALESCE(hp.updated_at, hp.created_at) AS created_at
        FROM public.hr_policies hp
        LEFT JOIN public.profiles pr ON pr.id = hp.created_by
        WHERE COALESCE(hp.is_deleted, FALSE) = FALSE
          AND hp.deleted_at IS NULL
          AND UPPER(COALESCE(hp.status, '')) = 'PENDING_REVIEW'

        UNION ALL
        -- 17. Onboarding Verification Documents
        SELECT jsonb_build_object(
            'id', od.id::TEXT,
            'domain', 'onboarding_document',
            'domain_label', 'Onboarding Doc',
            'title', 'Verify: ' || od.document_name,
            'subtitle', COALESCE(eo.onboarding_code, 'Onboarding') || ' • ' || COALESCE(eo.designation, 'Staff'),
            'requester_name', COALESCE(pr.full_name, 'Candidate'),
            'priority', CASE WHEN COALESCE(od.is_mandatory, TRUE) THEN 'high' ELSE 'normal' END,
            'status', od.status,
            'institute_id', od.institute_id::TEXT,
            'created_at', COALESCE(od.uploaded_at, od.created_at),
            'action_url', '/platform/hr/onboarding?doc_id=' || od.id::TEXT
        ) AS item, COALESCE(od.uploaded_at, od.created_at) AS created_at
        FROM public.onboarding_documents od
        JOIN public.employee_onboarding eo ON eo.id = od.onboarding_id
        LEFT JOIN public.profiles pr ON pr.id = eo.employee_profile_id
        WHERE COALESCE(eo.is_deleted, FALSE) = FALSE
          AND od.status IN ('Uploaded', 'Under Review')

        UNION ALL
        -- 18. Recruitment Offers Awaiting Approval
        SELECT jsonb_build_object(
            'id', ro.id::TEXT,
            'domain', 'recruitment_offer',
            'domain_label', 'Offer Approval',
            'title', 'Job Offer: INR ' || ro.salary::TEXT || ' / ' || COALESCE(ro.employment_type, 'Full-time'),
            'subtitle', 'Joining: ' || ro.joining_date::TEXT,
            'requester_name', COALESCE(pr.full_name, 'HR Recruiter'),
            'priority', 'high',
            'status', ro.status,
            'institute_id', ro.institute_id::TEXT,
            'created_at', COALESCE(ro.approval_requested_at, ro.created_at),
            'action_url', '/platform/hr/recruitment?id=' || ro.application_id::TEXT
        ) AS item, COALESCE(ro.approval_requested_at, ro.created_at) AS created_at
        FROM public.recruitment_offers ro
        LEFT JOIN public.profiles pr ON pr.id = COALESCE(ro.approval_requested_by, ro.created_by)
        WHERE ro.status = 'Pending Approval'

        UNION ALL
        -- 19. Document Approvals
        SELECT jsonb_build_object(
            'id', d.id::TEXT,
            'domain', 'document_approval',
            'domain_label', 'Document Approval',
            'title', 'Document: ' || d.title,
            'subtitle', COALESCE(NULLIF(da.comments, ''), COALESCE(d.category, 'Document') || ' • Awaiting approval'),
            'requester_name', COALESCE(pr.full_name, 'Document Owner'),
            'priority', 'normal',
            'status', da.status,
            'institute_id', d.institute_id::TEXT,
            'created_at', da.submitted_at,
            'action_url', '/platform/documents?doc_id=' || d.id::TEXT,
            'metadata', jsonb_build_object('approval_id', da.id::TEXT, 'document_id', d.id::TEXT)
        ) AS item, da.submitted_at AS created_at
        FROM public.document_approvals da
        JOIN public.user_documents d ON d.id = da.document_id
        LEFT JOIN public.profiles pr ON pr.id = da.requester_id
        WHERE COALESCE(d.is_deleted, FALSE) = FALSE
          AND d.deleted_at IS NULL
          AND LOWER(COALESCE(da.status, '')) IN ('pending', 'in review')

        UNION ALL
        -- 20. Office Space Bookings
        SELECT jsonb_build_object(
            'id', sb.id::TEXT,
            'domain', 'space_booking',
            'domain_label', 'Space Booking',
            'title', COALESCE(sb.booking_ref || ': ', '') || sb.title,
            'subtitle', COALESCE(sb.booking_date::TEXT, '') || COALESCE(' • ' || NULLIF(sb.purpose, ''), ''),
            'requester_name', COALESCE(sb.organizer_name, 'Requester'),
            'priority', LOWER(COALESCE(sb.priority, 'normal')),
            'status', sb.status,
            'institute_id', sb.institute_id::TEXT,
            'created_at', sb.created_at,
            'action_url', '/platform/offices?tab=1&booking_id=' || sb.id::TEXT
        ) AS item, sb.created_at
        FROM public.space_bookings sb
        WHERE sb.deleted_at IS NULL
          AND LOWER(COALESCE(sb.status, '')) IN ('pending', 'pending_approval')

        UNION ALL
        -- 21. Maintenance High-Cost / Closure Approvals
        SELECT jsonb_build_object(
            'id', mrq.id::TEXT,
            'domain', 'maintenance_cost',
            'domain_label', 'Maintenance Cost',
            'title', COALESCE(mrq.request_code || ': ', '') || mrq.title,
            'subtitle', 'Cost: INR ' || COALESCE(mrq.actual_cost, mrq.estimated_cost, 0)::TEXT || ' • ' || mrq.location_display,
            'requester_name', mrq.reported_by_name,
            'priority', LOWER(COALESCE(mrq.priority, 'medium')),
            'status', mrq.approval_status,
            'institute_id', mrq.institute_id::TEXT,
            'created_at', mrq.updated_at,
            'action_url', '/platform/offices?tab=2&request_id=' || mrq.id::TEXT
        ) AS item, mrq.updated_at AS created_at
        FROM public.maintenance_requests mrq
        WHERE UPPER(COALESCE(mrq.approval_status, '')) = 'PENDING_APPROVAL'

        UNION ALL
        -- 22. Calendar Schedule Approvals
        SELECT jsonb_build_object(
            'id', sc.id::TEXT,
            'domain', 'schedule_approval',
            'domain_label', 'Schedule Approval',
            'title', sc.title,
            'subtitle', COALESCE(sc.category, sc.schedule_type, 'Event') || COALESCE(' • ' || to_char(sc.start_time, 'YYYY-MM-DD HH24:MI'), ''),
            'requester_name', COALESCE(pr.full_name, 'Organizer'),
            'priority', LOWER(COALESCE(sc.priority, 'normal')),
            'status', sc.status,
            'institute_id', sc.institute_id::TEXT,
            'created_at', sc.created_at,
            'action_url', '/platform/calendar?event_id=' || sc.id::TEXT
        ) AS item, sc.created_at
        FROM public.schedules sc
        LEFT JOIN public.profiles pr ON pr.id = sc.created_by
        WHERE sc.deleted_at IS NULL
          AND LOWER(COALESCE(sc.status, '')) IN ('pending_approval', 'pending')

        UNION ALL
        -- 23. XP Transactions, Goal Milestones, Reward Redemptions & Appeals
        SELECT jsonb_build_object(
            'id', xt.id::TEXT,
            'domain', 'xp_transaction',
            'domain_label', 'XP Approval',
            'title', 'XP Award Request (+' || xt.amount::TEXT || ' XP)',
            'subtitle', COALESCE(NULLIF(xt.description, ''), xt.category_code, 'XP Recognition'),
            'requester_name', COALESCE(pr_aw.full_name, 'Awarder'),
            'priority', 'normal',
            'status', xt.approval_status,
            'institute_id', xt.institute_id::TEXT,
            'created_at', xt.created_at,
            'action_url', '/platform/leaderboard?tab=approvals'
        ) AS item, xt.created_at
        FROM public.xp_transactions xt
        LEFT JOIN public.profiles pr_aw ON pr_aw.id = xt.awarded_by
        WHERE COALESCE(xt.is_reversed, FALSE) = FALSE
          AND UPPER(COALESCE(xt.approval_status, '')) = 'PENDING'

        UNION ALL
        SELECT jsonb_build_object(
            'id', gm.id::TEXT,
            'domain', 'xp_goal_milestone',
            'domain_label', 'Goal Milestone',
            'title', COALESCE(g.title || ': ', '') || gm.title,
            'subtitle', 'Reward: +' || COALESCE(gm.xp_reward, 0)::TEXT || ' XP • Awaiting approval',
            'requester_name', COALESCE(pr.full_name, 'Goal Owner'),
            'priority', 'normal',
            'status', gm.status,
            'institute_id', gm.institute_id::TEXT,
            'created_at', gm.created_at,
            'action_url', '/platform/leaderboard?tab=3',
            'metadata', jsonb_build_object('goal_id', gm.goal_id::TEXT, 'milestone_id', gm.id::TEXT)
        ) AS item, gm.created_at
        FROM public.xp_goal_milestones gm
        JOIN public.xp_goals g ON g.id = gm.goal_id
        LEFT JOIN public.profiles pr ON pr.id = g.owner_id
        WHERE g.deleted_at IS NULL
          AND UPPER(COALESCE(gm.status, '')) IN ('SUBMITTED', 'PENDING_APPROVAL')

        UNION ALL
        SELECT jsonb_build_object(
            'id', rr.id::TEXT,
            'domain', 'xp_reward_redemption',
            'domain_label', 'XP Redemption',
            'title', 'Redeem: ' || COALESCE(rw.title, 'Reward') || ' (' || rr.xp_cost_total::TEXT || ' XP)',
            'subtitle', 'Qty: ' || rr.quantity::TEXT,
            'requester_name', COALESCE(pr.full_name, 'Recipient'),
            'priority', 'normal',
            'status', rr.status_code,
            'institute_id', rr.institute_id::TEXT,
            'created_at', rr.created_at,
            'action_url', '/platform/leaderboard?tab=rewards'
        ) AS item, rr.created_at
        FROM public.xp_reward_redemptions rr
        LEFT JOIN public.xp_rewards rw ON rw.id = rr.reward_id
        LEFT JOIN public.profiles pr ON pr.id = rr.recipient_id
        WHERE UPPER(COALESCE(rr.status_code, '')) IN ('PENDING_APPROVAL', 'PENDING')

        UNION ALL
        SELECT jsonb_build_object(
            'id', xa.id::TEXT,
            'domain', 'xp_appeal',
            'domain_label', 'XP Appeal',
            'title', 'XP Appeal (' || xa.entity_type || ')',
            'subtitle', xa.reason,
            'requester_name', COALESCE(pr.full_name, 'Appellant'),
            'priority', 'normal',
            'status', xa.status,
            'institute_id', xa.institute_id::TEXT,
            'created_at', xa.created_at,
            'action_url', '/platform/leaderboard?tab=approvals'
        ) AS item, xa.created_at
        FROM public.xp_appeals xa
        LEFT JOIN public.profiles pr ON pr.id = xa.appellant_id
        WHERE UPPER(COALESCE(xa.status, '')) IN ('OPEN', 'PENDING')

        UNION ALL
        -- 24. Blog Comments Pending Pre-Moderation
        SELECT jsonb_build_object(
            'id', bc.id::TEXT,
            'domain', 'blog_comment',
            'domain_label', 'Blog Comment',
            'title', 'Comment on: ' || COALESCE(bp.title, 'Blog Post'),
            'subtitle', LEFT(bc.comment_body, 140),
            'requester_name', bc.author_name || ' (' || bc.author_email || ')',
            'priority', 'normal',
            'status', bc.status,
            'created_at', bc.created_at,
            'action_url', '/platform/website?tab=blogs&comment_id=' || bc.id::TEXT
        ) AS item, bc.created_at
        FROM public.website_blog_comments bc
        LEFT JOIN public.website_blog_posts bp ON bp.id = bc.post_id
        WHERE bc.deleted_at IS NULL
          AND LOWER(COALESCE(bc.status, '')) = 'pending'

        UNION ALL
        -- 25. LMS Courses Pending Editorial Approval
        SELECT jsonb_build_object(
            'id', c.id::TEXT,
            'domain', 'lms_course',
            'domain_label', 'Course Approval',
            'title', COALESCE(c.course_code || ': ', '') || c.title,
            'subtitle', COALESCE(c.approval_notes, 'Submitted for publication review'),
            'requester_name', COALESCE(pr.full_name, 'Instructor'),
            'priority', 'normal',
            'status', c.publication_status,
            'institute_id', c.institute_id::TEXT,
            'created_at', COALESCE(c.updated_at, c.created_at),
            'action_url', '/platform/lms?course_id=' || c.id::TEXT
        ) AS item, COALESCE(c.updated_at, c.created_at) AS created_at
        FROM public.courses c
        LEFT JOIN public.profiles pr ON pr.id = COALESCE(c.teacher_id, c.created_by)
        WHERE c.deleted_at IS NULL
          AND LOWER(COALESCE(c.publication_status, '')) = 'pending_approval'
    ) q;

    RETURN jsonb_build_object('items', v_items, 'total', jsonb_array_length(v_items));
END;
$function$;

-- ----------------------------------------------------------------------------
-- 5. Standardize allow_self_approve across Finance Vouchers, Leaves, Notices
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS public.fn_finance_decide_voucher(UUID, UUID, TEXT, UUID, TEXT);
CREATE OR REPLACE FUNCTION public.fn_finance_decide_voucher(
    p_institute_id UUID,
    p_voucher_id UUID,
    p_action TEXT,
    p_actor_id UUID,
    p_reason TEXT DEFAULT NULL::text,
    p_allow_self_approve BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_entry public.finance_manual_entries%ROWTYPE;
    v_act TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_target_status TEXT;
    v_clean_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
    v_profile_actor UUID := public.fn_resolve_approval_profile_id(p_actor_id, p_institute_id);
BEGIN
    SELECT * INTO v_entry
    FROM public.finance_manual_entries
    WHERE id = p_voucher_id AND institute_id = p_institute_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Voucher not found');
    END IF;

    IF v_act IN ('approve', 'approved') THEN
        IF NOT p_allow_self_approve AND v_entry.created_by IS NOT NULL AND (v_entry.created_by = p_actor_id OR v_entry.created_by = v_profile_actor) THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Voucher creator cannot self-approve their own voucher');
        END IF;
        v_target_status := 'Approved';
    ELSIF v_act IN ('reject', 'rejected') THEN
        IF v_clean_reason IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is mandatory');
        END IF;
        v_target_status := 'Rejected';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Action must be approve or reject');
    END IF;

    IF LOWER(COALESCE(v_entry.status, '')) <> 'pending' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Voucher has already been ' || v_entry.status);
    END IF;

    UPDATE public.finance_manual_entries
    SET status = v_target_status,
        rejection_reason = CASE WHEN v_target_status = 'Rejected' THEN v_clean_reason ELSE rejection_reason END,
        approved_by = CASE WHEN v_target_status = 'Approved' THEN v_profile_actor ELSE approved_by END,
        approved_at = CASE WHEN v_target_status = 'Approved' THEN NOW() ELSE approved_at END,
        updated_by = v_profile_actor,
        updated_at = NOW()
    WHERE id = p_voucher_id AND institute_id = p_institute_id
    RETURNING * INTO v_entry;

    IF v_entry.created_by IS NOT NULL AND v_entry.created_by <> p_actor_id AND (v_profile_actor IS NULL OR v_entry.created_by <> v_profile_actor) THEN
        PERFORM public.fn_emit_notification(
            p_institute_id, v_entry.created_by,
            v_entry.entry_type || ' Voucher ' || v_target_status || ': ' || v_entry.title,
            CASE WHEN v_target_status = 'Rejected' THEN 'Rejected: ' || v_clean_reason ELSE 'Your voucher for INR ' || v_entry.amount::TEXT || ' was approved.' END,
            'voucher_approval', 'Finance',
            CASE WHEN v_target_status = 'Rejected' THEN 'high' ELSE 'normal' END,
            p_voucher_id, 'voucher', '/platform/finance?tab=4&id=' || p_voucher_id::TEXT, 'platform', p_actor_id, NULL
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_entry));
END;
$function$;

DROP FUNCTION IF EXISTS public.fn_process_leave_action(uuid, uuid, character varying, uuid, text);
CREATE OR REPLACE FUNCTION public.fn_process_leave_action(
    p_institute_id uuid,
    p_leave_id uuid,
    p_action character varying,
    p_actor_id uuid,
    p_remarks text DEFAULT NULL::text,
    p_allow_self_approve boolean DEFAULT FALSE
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_leave RECORD;
    v_new_status VARCHAR;
    v_cur_date DATE;
    v_class_id UUID;
    v_section_id UUID;
    v_actual_used NUMERIC(5, 1);
    v_actual_pending NUMERIC(5, 1);
    v_acad_year VARCHAR;
    v_lt RECORD;
    v_eff_institute UUID;
    v_clean_remarks TEXT := NULLIF(TRIM(COALESCE(p_remarks, '')), '');
    v_profile_actor UUID := public.fn_resolve_approval_profile_id(p_actor_id, p_institute_id);
BEGIN
    SELECT la.*, COALESCE(la.applicant_role, p.role) AS resolved_role, p.full_name AS applicant_name
    INTO v_leave
    FROM public.leave_applications la
    JOIN public.profiles p ON p.id = la.applicant_id
    WHERE la.id = p_leave_id
      AND (p_institute_id IS NULL OR la.institute_id = p_institute_id);

    IF v_leave.id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'message', 'Leave application not found');
    END IF;

    IF UPPER(p_action) IN ('APPROVE', 'APPROVED') THEN
        IF NOT p_allow_self_approve AND (v_leave.applicant_id = p_actor_id OR v_leave.applicant_id = v_profile_actor) THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Applicants cannot self-approve their own leave application');
        END IF;
        v_new_status := 'approved';
    ELSIF UPPER(p_action) IN ('REJECT', 'REJECTED') THEN
        IF v_clean_remarks IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'message', 'Rejection reason/remarks are required when rejecting leave');
        END IF;
        v_new_status := 'rejected';
    ELSIF UPPER(p_action) IN ('CANCEL', 'CANCELLED') THEN
        v_new_status := 'cancelled';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'message', 'Invalid action: ' || p_action);
    END IF;

    IF LOWER(v_leave.status) = 'pending' THEN
        NULL;
    ELSIF LOWER(v_leave.status) = 'approved' AND v_new_status = 'cancelled' THEN
        NULL;
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'message', 'Leave application has already been ' || v_leave.status);
    END IF;

    v_eff_institute := COALESCE(p_institute_id, v_leave.institute_id, '11111111-1111-1111-1111-111111111111'::UUID);
    v_profile_actor := COALESCE(v_profile_actor, p_actor_id);

    UPDATE public.leave_applications
    SET status = v_new_status,
        approved_by = CASE WHEN v_new_status = 'approved' THEN v_profile_actor ELSE approved_by END,
        approved_at = CASE WHEN v_new_status = 'approved' THEN NOW() ELSE approved_at END,
        reviewed_by = v_profile_actor,
        reviewed_at = NOW(),
        rejection_reason = CASE WHEN v_new_status = 'rejected' THEN v_clean_remarks ELSE rejection_reason END,
        remarks = COALESCE(v_clean_remarks, remarks),
        updated_at = NOW()
    WHERE id = p_leave_id AND institute_id = v_leave.institute_id;

    IF LOWER(v_leave.status) = 'approved' AND v_new_status = 'cancelled' THEN
        IF LOWER(COALESCE(v_leave.resolved_role, '')) = 'student' THEN
            DELETE FROM public.attendance_daily_records
            WHERE student_id = v_leave.applicant_id
              AND (institute_id = v_eff_institute OR institute_id IS NULL)
              AND attendance_date BETWEEN v_leave.start_date AND v_leave.end_date
              AND UPPER(status) = 'ON_LEAVE' AND COALESCE(is_overridden, FALSE) = FALSE;
        ELSE
            DELETE FROM public.attendance_staff_records
            WHERE employee_id = v_leave.applicant_id
              AND (institute_id = v_eff_institute OR institute_id IS NULL)
              AND attendance_date BETWEEN v_leave.start_date AND v_leave.end_date
              AND UPPER(status) = 'ON_LEAVE';
        END IF;
    END IF;

    PERFORM public.fn_recalculate_applicant_leave_applications(v_leave.applicant_id, v_eff_institute);
    v_acad_year := public.fn_resolve_academic_year(v_leave.start_date, v_leave.institute_id);

    FOR v_lt IN (
        SELECT id, name, annual_entitlement FROM public.leave_types WHERE (institute_id = v_eff_institute OR institute_id IS NULL) AND is_active = TRUE
    ) LOOP
        SELECT COALESCE(SUM(la.billable_days), 0.0) INTO v_actual_used FROM public.leave_applications la
        WHERE la.applicant_id = v_leave.applicant_id AND (la.leave_type_id = v_lt.id OR UPPER(la.leave_type) = UPPER(v_lt.name))
          AND public.fn_resolve_academic_year(la.start_date, la.institute_id) = v_acad_year AND LOWER(la.status) = 'approved';
        SELECT COALESCE(SUM(la.billable_days), 0.0) INTO v_actual_pending FROM public.leave_applications la
        WHERE la.applicant_id = v_leave.applicant_id AND (la.leave_type_id = v_lt.id OR UPPER(la.leave_type) = UPPER(v_lt.name))
          AND public.fn_resolve_academic_year(la.start_date, la.institute_id) = v_acad_year AND LOWER(la.status) = 'pending';

        INSERT INTO public.leave_balances (institute_id, user_id, leave_type_id, academic_year, allocated_days, used_days, pending_days, carried_forward_days, updated_at)
        VALUES (v_eff_institute, v_leave.applicant_id, v_lt.id, v_acad_year, COALESCE(v_lt.annual_entitlement, 12.0), v_actual_used, v_actual_pending, 0.0, NOW())
        ON CONFLICT (institute_id, user_id, leave_type_id, academic_year)
        DO UPDATE SET used_days = EXCLUDED.used_days, pending_days = EXCLUDED.pending_days, updated_at = NOW();
    END LOOP;

    IF v_new_status = 'approved' THEN
        IF LOWER(COALESCE(v_leave.resolved_role, '')) = 'student' THEN
            SELECT class_id, section_id INTO v_class_id, v_section_id FROM public.student_class_assignments
            WHERE student_id = v_leave.applicant_id AND (institute_id = v_eff_institute OR institute_id IS NULL)
            ORDER BY (LOWER(COALESCE(status, 'active')) = 'active') DESC, assigned_at DESC NULLS LAST LIMIT 1;
            v_cur_date := v_leave.start_date;
            WHILE v_cur_date <= v_leave.end_date LOOP
                INSERT INTO public.attendance_daily_records (institute_id, student_id, class_id, section_id, attendance_date, status, remarks, is_locked, is_all_day, created_by, updated_by)
                VALUES (v_eff_institute, v_leave.applicant_id, v_class_id, v_section_id, v_cur_date, 'ON_LEAVE', 'Approved Leave: ' || v_leave.leave_type, TRUE, TRUE, v_profile_actor, v_profile_actor)
                ON CONFLICT (institute_id, student_id, attendance_date)
                DO UPDATE SET status = 'ON_LEAVE', remarks = EXCLUDED.remarks, is_locked = TRUE, updated_by = v_profile_actor, updated_at = NOW();
                v_cur_date := v_cur_date + 1;
            END LOOP;
        ELSE
            v_cur_date := v_leave.start_date;
            WHILE v_cur_date <= v_leave.end_date LOOP
                INSERT INTO public.attendance_staff_records (institute_id, employee_id, attendance_date, status, remarks, created_by, updated_by)
                VALUES (v_eff_institute, v_leave.applicant_id, v_cur_date, 'ON_LEAVE', 'Approved Leave: ' || v_leave.leave_type, v_profile_actor, v_profile_actor)
                ON CONFLICT (institute_id, employee_id, attendance_date)
                DO UPDATE SET status = 'ON_LEAVE', remarks = EXCLUDED.remarks, updated_by = v_profile_actor, updated_at = NOW();
                v_cur_date := v_cur_date + 1;
            END LOOP;
        END IF;
    END IF;

    INSERT INTO public.attendance_audit_logs (institute_id, user_id, action, record_type, record_id, new_value, reason)
    VALUES (v_eff_institute, v_leave.applicant_id, 'LEAVE_' || UPPER(v_new_status), 'LEAVE_APPLICATION', p_leave_id, jsonb_build_object('request_code', v_leave.request_code, 'action', p_action, 'actor_id', p_actor_id), p_remarks);

    IF v_leave.applicant_id <> p_actor_id AND v_leave.applicant_id <> v_profile_actor THEN
        PERFORM public.fn_emit_notification(
            v_eff_institute, v_leave.applicant_id,
            'Leave Request ' || INITCAP(v_new_status) || ' (' || COALESCE(v_leave.request_code, 'LV') || ')',
            'Your ' || v_leave.leave_type || ' request was ' || v_new_status || CASE WHEN v_clean_remarks IS NOT NULL THEN ': ' || v_clean_remarks ELSE '.' END,
            'leave_decision', 'Leave & Attendance',
            CASE WHEN v_new_status = 'rejected' THEN 'high' ELSE 'normal' END,
            p_leave_id, 'leave_application', '/platform/hr/attendance?tab=2&leave_id=' || p_leave_id::TEXT, 'platform', p_actor_id, NULL
        );
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'message', 'Leave request ' || v_new_status || ' successfully', 'data', jsonb_build_object('id', p_leave_id, 'status', v_new_status, 'request_code', v_leave.request_code));
END;
$function$;

DROP FUNCTION IF EXISTS public.fn_approve_reject_notice(UUID, UUID, UUID, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.fn_approve_reject_notice(
    p_institute_id UUID,
    p_notice_id UUID,
    p_approver_id UUID,
    p_action TEXT,
    p_reason TEXT DEFAULT NULL::text,
    p_allow_self_approve BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_notice RECORD;
    v_approver_name TEXT;
    v_approver_role TEXT;
    v_new_status TEXT;
    v_new_approval_status TEXT;
    v_profile_actor UUID := public.fn_resolve_approval_profile_id(p_approver_id, p_institute_id);
BEGIN
    SELECT * INTO v_notice FROM public.notices WHERE id = p_notice_id AND (institute_id = p_institute_id OR institute_id IS NULL) LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Notice not found');
    END IF;

    SELECT full_name, COALESCE(role, 'admin') INTO v_approver_name, v_approver_role
    FROM public.profiles WHERE id = COALESCE(v_profile_actor, p_approver_id) LIMIT 1;
    IF v_approver_name IS NULL THEN
        SELECT full_name, COALESCE(role, 'platform_owner') INTO v_approver_name, v_approver_role
        FROM public.platform_users WHERE id = p_approver_id AND deleted_at IS NULL LIMIT 1;
    END IF;
    v_approver_name := COALESCE(v_approver_name, 'Platform Approver');
    v_approver_role := COALESCE(v_approver_role, 'admin');

    IF LOWER(COALESCE(p_action, '')) = 'approve' THEN
        IF NOT p_allow_self_approve AND v_notice.author_id IS NOT NULL AND (v_notice.author_id = p_approver_id OR v_notice.author_id = v_profile_actor) THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Notice author cannot self-approve their own notice');
        END IF;
        v_new_status := 'published';
        v_new_approval_status := 'approved';
    ELSIF LOWER(COALESCE(p_action, '')) = 'reject' THEN
        IF p_reason IS NULL OR TRIM(p_reason) = '' THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is mandatory');
        END IF;
        v_new_status := 'rejected';
        v_new_approval_status := 'rejected';
    ELSIF LOWER(COALESCE(p_action, '')) = 'request_changes' THEN
        IF p_reason IS NULL OR TRIM(p_reason) = '' THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Comment/reason for changes is mandatory');
        END IF;
        v_new_status := 'draft';
        v_new_approval_status := 'changes_requested';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid approval action');
    END IF;

    UPDATE public.notices
    SET status = v_new_status,
        approval_status = v_new_approval_status,
        approved_by = v_profile_actor,
        approved_at = NOW(),
        rejection_reason = p_reason,
        published_at = CASE WHEN v_new_status = 'published' AND published_at IS NULL THEN NOW() ELSE published_at END,
        updated_at = NOW()
    WHERE id = p_notice_id AND (institute_id = p_institute_id OR institute_id IS NULL);

    INSERT INTO public.notice_audit_logs (
        institute_id, notice_id, user_id, user_name, user_role, action, details
    ) VALUES (
        p_institute_id, p_notice_id, v_profile_actor, v_approver_name, v_approver_role, LOWER(p_action),
        jsonb_build_object('status', v_new_status, 'approval_status', v_new_approval_status, 'reason', p_reason)
    );

    RETURN jsonb_build_object('success', TRUE, 'notice_id', p_notice_id, 'status', v_new_status, 'approval_status', v_new_approval_status);
END;
$function$;

-- ----------------------------------------------------------------------------
-- 6. Message Queue Approve / Reject + Maintenance Cost + Safety Sign-Off SPs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_mq_decide_message(
    p_institute_id UUID,
    p_queue_id UUID,
    p_actor_id UUID,
    p_action TEXT,
    p_reason TEXT DEFAULT NULL,
    p_allow_self_approve BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_msg RECORD;
    v_act TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_clean_reason TEXT := NULLIF(TRIM(COALESCE(p_reason, '')), '');
    v_new_status TEXT;
BEGIN
    SELECT * INTO v_msg FROM public.communication_message_queue
    WHERE id = p_queue_id AND institute_id = p_institute_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Queued message not found');
    END IF;
    IF v_msg.status <> 'AWAITING_APPROVAL' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Message is not awaiting approval (status: ' || v_msg.status || ')');
    END IF;

    IF v_act IN ('approve', 'approved') THEN
        IF NOT p_allow_self_approve AND v_msg.created_by IS NOT NULL AND v_msg.created_by = p_actor_id THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Requester cannot self-approve their own broadcast');
        END IF;
        v_new_status := CASE WHEN v_msg.scheduled_at > NOW() + INTERVAL '5 seconds' THEN 'SCHEDULED' ELSE 'QUEUED' END;
        UPDATE public.communication_message_queue
        SET status = v_new_status, approved_by = p_actor_id, approved_at = NOW(), updated_at = NOW()
        WHERE id = p_queue_id;
        INSERT INTO public.communication_delivery_events (queue_id, institute_id, event_type, title, description, actor_id)
        VALUES (p_queue_id, p_institute_id, 'QUEUED', 'Approved for Dispatch', COALESCE(v_clean_reason, 'Approved by administrator'), p_actor_id);
    ELSIF v_act IN ('reject', 'rejected') THEN
        IF v_clean_reason IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is mandatory');
        END IF;
        v_new_status := 'REJECTED';
        UPDATE public.communication_message_queue
        SET status = 'REJECTED', rejected_by = p_actor_id, rejected_at = NOW(), rejection_reason = v_clean_reason, updated_at = NOW()
        WHERE id = p_queue_id;
        INSERT INTO public.communication_delivery_events (queue_id, institute_id, event_type, title, description, actor_id)
        VALUES (p_queue_id, p_institute_id, 'CANCELLED', 'Broadcast Rejected', v_clean_reason, p_actor_id);
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Action must be approve or reject');
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'queue_id', p_queue_id::TEXT, 'status', v_new_status, 'queue_code', v_msg.queue_code);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_maintenance_decide_cost_approval(
    p_institute_id UUID,
    p_request_id UUID,
    p_actor_id UUID,
    p_action TEXT,
    p_notes TEXT DEFAULT NULL,
    p_allow_self_approve BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_req RECORD;
    v_act TEXT := LOWER(TRIM(COALESCE(p_action, '')));
    v_clean TEXT := NULLIF(TRIM(COALESCE(p_notes, '')), '');
    v_target TEXT;
BEGIN
    SELECT * INTO v_req FROM public.maintenance_requests WHERE id = p_request_id AND institute_id = p_institute_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Maintenance request not found');
    END IF;
    IF v_act IN ('approve', 'approved') THEN
        IF NOT p_allow_self_approve AND COALESCE(v_req.updated_by, v_req.created_by) = p_actor_id THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 403, 'error', 'Submitter cannot self-approve maintenance cost');
        END IF;
        v_target := 'APPROVED';
    ELSIF v_act IN ('reject', 'rejected') THEN
        IF v_clean IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Rejection reason is mandatory');
        END IF;
        v_target := 'REJECTED';
    ELSE
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Invalid action');
    END IF;

    UPDATE public.maintenance_requests
    SET approval_status = v_target,
        cost_approved_by = p_actor_id,
        cost_approved_at = NOW(),
        cost_approval_notes = COALESCE(v_clean, cost_approval_notes),
        status = CASE WHEN v_target = 'APPROVED' AND status = 'Pending Cost Approval' THEN 'Resolved' WHEN v_target = 'REJECTED' THEN 'In Progress' ELSE status END,
        updated_at = NOW()
    WHERE id = p_request_id;

    INSERT INTO public.maintenance_status_history (
        institute_id, request_id, from_status, to_status, changed_by_name, changed_by_user_id, remarks
    ) VALUES (
        p_institute_id, p_request_id, v_req.status, v_target, 'Approver', p_actor_id, COALESCE(v_clean, 'Cost approval: ' || v_target)
    );

    RETURN jsonb_build_object('success', TRUE, 'request_id', p_request_id::TEXT, 'approval_status', v_target);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_safety_sign_off_override(
    p_institute_id UUID,
    p_incident_id UUID,
    p_actor_id UUID,
    p_actor_name TEXT,
    p_notes TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_inc RECORD;
    v_clean TEXT := NULLIF(TRIM(COALESCE(p_notes, '')), '');
BEGIN
    SELECT * INTO v_inc FROM public.safety_incidents WHERE id = p_incident_id AND institute_id = p_institute_id AND deleted_at IS NULL FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Safety incident not found');
    END IF;
    UPDATE public.safety_incidents
    SET override_signed_by = p_actor_id,
        override_signed_by_name = COALESCE(NULLIF(TRIM(p_actor_name), ''), 'Safety Supervisor'),
        override_signed_at = NOW(),
        sign_off_notes = COALESCE(v_clean, 'Supervisor signed off'),
        updated_at = NOW()
    WHERE id = p_incident_id;
    RETURN jsonb_build_object('success', TRUE, 'incident_id', p_incident_id::TEXT, 'signed_by', p_actor_name);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.fn_platform_get_support_approvers() TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_get_support_session_meta(UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_get_pending_approvals_inbox(UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_resolve_notification_action_url(TEXT, UUID, TEXT, TEXT, TEXT, JSONB) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_finance_decide_voucher(UUID, UUID, TEXT, UUID, TEXT, BOOLEAN) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_process_leave_action(UUID, UUID, VARCHAR, UUID, TEXT, BOOLEAN) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_approve_reject_notice(UUID, UUID, UUID, TEXT, TEXT, BOOLEAN) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_mq_decide_message(UUID, UUID, UUID, TEXT, TEXT, BOOLEAN) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_maintenance_decide_cost_approval(UUID, UUID, UUID, TEXT, TEXT, BOOLEAN) TO service_role;
GRANT EXECUTE ON FUNCTION public.fn_safety_sign_off_override(UUID, UUID, UUID, TEXT, TEXT) TO service_role;

COMMIT;
