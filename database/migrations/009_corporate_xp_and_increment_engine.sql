-- ============================================================================
-- Migration 009: Corporate Workforce Performance, XP Normalization & Merit
-- Salary Increment Automation Engine (Company Staff & Partner Teams)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. CORPORATE MERIT APPRAISAL & AUTOMATED SALARY INCREMENT TABLES
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.workforce_kpi_weights (
    id uuid DEFAULT gen_random_uuid() NOT NULL PRIMARY KEY,
    institute_id uuid NOT NULL REFERENCES public.institutes(id) ON DELETE CASCADE,
    scope_type character varying(40) DEFAULT 'GLOBAL' NOT NULL,
    xp_weight_pct numeric(5,2) DEFAULT 35.00 NOT NULL,
    work_delivery_weight_pct numeric(5,2) DEFAULT 25.00 NOT NULL,
    attendance_weight_pct numeric(5,2) DEFAULT 20.00 NOT NULL,
    lms_training_weight_pct numeric(5,2) DEFAULT 15.00 NOT NULL,
    sla_weight_pct numeric(5,2) DEFAULT 5.00 NOT NULL,
    tier_s_min_score numeric(5,2) DEFAULT 90.00 NOT NULL,
    tier_s_increment_pct numeric(5,2) DEFAULT 18.00 NOT NULL,
    tier_a_min_score numeric(5,2) DEFAULT 75.00 NOT NULL,
    tier_a_increment_pct numeric(5,2) DEFAULT 12.00 NOT NULL,
    tier_b_min_score numeric(5,2) DEFAULT 55.00 NOT NULL,
    tier_b_increment_pct numeric(5,2) DEFAULT 7.00 NOT NULL,
    tier_c_increment_pct numeric(5,2) DEFAULT 2.50 NOT NULL,
    auto_apply_on_approval boolean DEFAULT true NOT NULL,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT uq_workforce_kpi_weights_inst_scope UNIQUE (institute_id, scope_type)
);

CREATE TABLE IF NOT EXISTS public.workforce_appraisal_cycles (
    id uuid DEFAULT gen_random_uuid() NOT NULL PRIMARY KEY,
    institute_id uuid NOT NULL REFERENCES public.institutes(id) ON DELETE CASCADE,
    cycle_name character varying(160) NOT NULL,
    financial_year character varying(32) DEFAULT '2026-27' NOT NULL,
    scope_filter character varying(40) DEFAULT 'ALL' NOT NULL,
    period_start date NOT NULL,
    period_end date NOT NULL,
    status character varying(30) DEFAULT 'SIMULATED' NOT NULL,
    budget_cap_pct numeric(5,2) DEFAULT 15.00 NOT NULL,
    total_employees_evaluated integer DEFAULT 0 NOT NULL,
    total_monthly_payroll_before numeric(14,2) DEFAULT 0.00 NOT NULL,
    total_monthly_increment_amount numeric(14,2) DEFAULT 0.00 NOT NULL,
    avg_increment_pct numeric(6,2) DEFAULT 0.00 NOT NULL,
    weights_snapshot jsonb DEFAULT '{}'::jsonb NOT NULL,
    notes text,
    approved_by uuid,
    approved_at timestamp with time zone,
    applied_at timestamp with time zone,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.workforce_increment_proposals (
    id uuid DEFAULT gen_random_uuid() NOT NULL PRIMARY KEY,
    institute_id uuid NOT NULL REFERENCES public.institutes(id) ON DELETE CASCADE,
    cycle_id uuid NOT NULL REFERENCES public.workforce_appraisal_cycles(id) ON DELETE CASCADE,
    staff_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    recipient_scope character varying(40) DEFAULT 'COMPANY_STAFF' NOT NULL,
    employee_name character varying(180) NOT NULL,
    employee_code character varying(60),
    department character varying(120),
    designation character varying(120),
    xp_points bigint DEFAULT 0 NOT NULL,
    xp_score numeric(5,2) DEFAULT 0.00 NOT NULL,
    work_tasks_completed integer DEFAULT 0 NOT NULL,
    work_score numeric(5,2) DEFAULT 0.00 NOT NULL,
    attendance_rate_pct numeric(5,2) DEFAULT 0.00 NOT NULL,
    attendance_score numeric(5,2) DEFAULT 0.00 NOT NULL,
    lms_courses_completed integer DEFAULT 0 NOT NULL,
    lms_score numeric(5,2) DEFAULT 0.00 NOT NULL,
    sla_score numeric(5,2) DEFAULT 80.00 NOT NULL,
    composite_score numeric(5,2) DEFAULT 0.00 NOT NULL,
    performance_tier character varying(10) DEFAULT 'B' NOT NULL,
    current_monthly_gross numeric(12,2) DEFAULT 0.00 NOT NULL,
    recommended_increment_pct numeric(5,2) DEFAULT 0.00 NOT NULL,
    approved_increment_pct numeric(5,2) DEFAULT 0.00 NOT NULL,
    increment_amount numeric(12,2) DEFAULT 0.00 NOT NULL,
    proposed_monthly_gross numeric(12,2) DEFAULT 0.00 NOT NULL,
    proposal_status character varying(30) DEFAULT 'PENDING' NOT NULL,
    manager_notes text,
    reviewed_by uuid,
    reviewed_at timestamp with time zone,
    applied_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT uq_workforce_prop_cycle_staff UNIQUE (cycle_id, staff_id)
);

CREATE INDEX IF NOT EXISTS idx_workforce_cycles_inst ON public.workforce_appraisal_cycles(institute_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_workforce_proposals_cycle ON public.workforce_increment_proposals(cycle_id, composite_score DESC);
CREATE INDEX IF NOT EXISTS idx_workforce_proposals_staff ON public.workforce_increment_proposals(staff_id);

ALTER TABLE public.workforce_kpi_weights ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workforce_appraisal_cycles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workforce_increment_proposals ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "workforce_kpi_weights_all" ON public.workforce_kpi_weights;
CREATE POLICY "workforce_kpi_weights_all" ON public.workforce_kpi_weights FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "workforce_appraisal_cycles_all" ON public.workforce_appraisal_cycles;
CREATE POLICY "workforce_appraisal_cycles_all" ON public.workforce_appraisal_cycles FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "workforce_increment_proposals_all" ON public.workforce_increment_proposals;
CREATE POLICY "workforce_increment_proposals_all" ON public.workforce_increment_proposals FOR ALL USING (true) WITH CHECK (true);

-- ----------------------------------------------------------------------------
-- 2. CORPORATE LOOKUP, XP RULES & LEVELS NORMALIZATION
-- ----------------------------------------------------------------------------

DO $$
DECLARE
    v_def_inst UUID := '00000000-0000-0000-0000-000000000001';
    v_rk_id UUID;
    v_ck_id UUID;
    v_ak_id UUID;
    v_fk_id UUID;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.institutes WHERE id = v_def_inst) THEN
        RETURN;
    END IF;

    -- Rename Academic Year key description to Financial Year while preserving code compatibility
    UPDATE public.lookup_keys
    SET key_name = 'Financial Year',
        description = 'Canonical financial & appraisal fiscal year across modules',
        updated_at = NOW()
    WHERE institute_id = v_def_inst AND key_code = 'ACADEMIC_YEAR';

    SELECT id INTO v_ak_id FROM public.lookup_keys WHERE institute_id = v_def_inst AND key_code = 'ACADEMIC_YEAR' LIMIT 1;
    SELECT id INTO v_fk_id FROM public.lookup_keys WHERE institute_id = v_def_inst AND key_code = 'FINANCIAL_YEAR' LIMIT 1;
    IF v_fk_id IS NULL THEN
        INSERT INTO public.lookup_keys (institute_id, key_name, key_code, description, key_type, icon, status)
        VALUES (v_def_inst, 'Financial Year', 'FINANCIAL_YEAR', 'Corporate fiscal and performance appraisal cycle year', 'SYSTEM', 'calendar_today', 'ACTIVE')
        RETURNING id INTO v_fk_id;
    END IF;

    INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_name, value_code, description, status, sort_order)
    VALUES
        (v_fk_id, v_def_inst, '2026-27', '2026-27', 'FY 2026-27 Current Appraisal Year', 'ACTIVE', 1),
        (v_fk_id, v_def_inst, '2025-26', '2025-26', 'FY 2025-26 Previous Fiscal Year', 'ACTIVE', 2),
        (v_fk_id, v_def_inst, '2027-28', '2027-28', 'FY 2027-28 Upcoming Plan Year', 'ACTIVE', 3)
    ON CONFLICT DO NOTHING;

    -- Update RECIPIENT_TYPE to Corporate Scopes (Company Staff, Partner Teams, Leadership)
    SELECT id INTO v_rk_id FROM public.lookup_keys WHERE institute_id = v_def_inst AND key_code = 'RECIPIENT_TYPE' LIMIT 1;
    IF v_rk_id IS NOT NULL THEN
        UPDATE public.lookup_keys
        SET key_name = 'Workforce Scope',
            description = 'Corporate team & partner scopes for Performance & Merit XP',
            updated_at = NOW()
        WHERE id = v_rk_id;

        UPDATE public.lookup_values
        SET status = 'INACTIVE', updated_at = NOW()
        WHERE lookup_key_id = v_rk_id
          AND UPPER(value_code) IN ('STUDENT', 'TEACHER', 'NON_TEACHING_STAFF', 'INSTITUTION', 'STAFF_ALL');

        INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_name, value_code, description, status, sort_order)
        VALUES
            (v_rk_id, v_def_inst, 'All Company & Partners', 'ALL', 'Unified SHAMIIT HQ staff and partner organization leaders', 'ACTIVE', 1),
            (v_rk_id, v_def_inst, 'Company Staff (SHAMIIT HQ)', 'COMPANY_STAFF', 'Internal corporate engineering, operations, HR & leadership staff', 'ACTIVE', 2),
            (v_rk_id, v_def_inst, 'Partner Organizations', 'PARTNER_TEAM', 'B2B partner admins, account leads and partner success teams', 'ACTIVE', 3),
            (v_rk_id, v_def_inst, 'Leadership & Heads', 'LEADERSHIP', 'Department heads, directors and executive owners', 'ACTIVE', 4)
        ON CONFLICT DO NOTHING;
    END IF;

    -- Update XP_ACTIVITY_CATEGORY to Corporate KPI Pillars
    SELECT id INTO v_ck_id FROM public.lookup_keys WHERE institute_id = v_def_inst AND key_code = 'XP_ACTIVITY_CATEGORY' LIMIT 1;
    IF v_ck_id IS NOT NULL THEN
        UPDATE public.lookup_keys
        SET description = 'Corporate KPI & XP activity categories across Company & Partner teams',
            updated_at = NOW()
        WHERE id = v_ck_id;

        UPDATE public.lookup_values
        SET status = 'INACTIVE', updated_at = NOW()
        WHERE lookup_key_id = v_ck_id
          AND UPPER(value_code) IN ('EXAMS_TESTS', 'ASSIGNMENTS', 'READING_LIBRARY', 'TEACHING_EXCELLENCE', 'ACADEMIC', 'SUSTAINABILITY');

        INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_name, value_code, description, status, sort_order)
        VALUES
            (v_ck_id, v_def_inst, 'Sprint & Work Delivery', 'DELIVERY_SPRINTS', 'Completed engineering sprints, stories, tasks & feature ships', 'ACTIVE', 1),
            (v_ck_id, v_def_inst, 'Attendance & Punctuality', 'ATTENDANCE_DISCIPLINE', 'On-time shift check-ins & continuous monthly presence streaks', 'ACTIVE', 2),
            (v_ck_id, v_def_inst, 'Corporate LMS & Upskilling', 'LMS_CERTIFICATION', 'Staff training courses, policy modules & internal certifications', 'ACTIVE', 3),
            (v_ck_id, v_def_inst, 'Partner Growth & Revenue', 'PARTNER_GROWTH', 'Partner onboarding milestones, SLA retention & domain deployments', 'ACTIVE', 4),
            (v_ck_id, v_def_inst, 'SLA & Client Support', 'SLA_SUPPORT', 'Timely helpdesk ticket resolution & client satisfaction', 'ACTIVE', 5),
            (v_ck_id, v_def_inst, 'Quarterly OKRs & Goals', 'GOALS_OKRS', 'Achieved OKRs, quarterly key results & executive initiatives', 'ACTIVE', 6),
            (v_ck_id, v_def_inst, 'Innovation & Mentorship', 'DIGITAL_INNOVATION', 'Architecture upgrades, code reviews & cross-team enablement', 'ACTIVE', 7)
        ON CONFLICT DO NOTHING;
    END IF;

    -- Deactivate legacy academic/student xp_rules
    UPDATE public.xp_rules
    SET is_active = FALSE, updated_at = NOW()
    WHERE institute_id = v_def_inst
      AND rule_code IN (
          'STU_EXAM_GRADED', 'STU_LIBRARY_RETURN', 'STU_EVENT_PARTICIPATION',
          'STU_HOMEWORK_GRADED', 'STU_ATTENDANCE', 'WM_HOMEWORK_XP',
          'WM_ASSIGNMENT_XP', 'INST_COMPETITION_VERIFIED', 'TCH_LESSON_PLAN', 'TCH_EXAM_EVALUATION'
      );

    -- Convert shared LMS / Staff XP rules to corporate scopes
    UPDATE public.xp_rules
    SET recipient_type_code = 'ALL',
        activity_category_code = 'LMS_CERTIFICATION',
        description = REPLACE(REPLACE(description, 'student', 'team member'), 'teacher', 'trainer'),
        updated_at = NOW()
    WHERE institute_id = v_def_inst
      AND rule_code LIKE 'LMS_%';

    UPDATE public.xp_rules
    SET activity_name = CASE WHEN rule_code = 'LMS_ASSIGNMENT_COMPLETE' THEN 'Complete Trainer-Assigned Module' ELSE activity_name END,
        updated_at = NOW()
    WHERE institute_id = v_def_inst AND rule_code = 'LMS_ASSIGNMENT_COMPLETE';

    UPDATE public.xp_rules
    SET recipient_type_code = 'COMPANY_STAFF',
        activity_category_code = CASE WHEN rule_code = 'STF_SAFETY_COMPLIANCE' THEN 'SLA_SUPPORT' ELSE 'DELIVERY_SPRINTS' END,
        description = CASE
            WHEN rule_code = 'STF_SAFETY_COMPLIANCE' THEN 'Completed office safety inspection, ISO audit or compliance drill'
            WHEN rule_code = 'STF_TASK_RESOLVED' THEN 'Timely resolution of internal operations & support escalations'
            ELSE 'Completed corporate leadership or upskilling certification track'
        END,
        activity_name = CASE
            WHEN rule_code = 'TCH_PD_COMPLETED' THEN 'Executive & Corporate Upskilling Track'
            ELSE activity_name
        END,
        updated_at = NOW()
    WHERE institute_id = v_def_inst
      AND rule_code IN ('STF_SAFETY_COMPLIANCE', 'STF_TASK_RESOLVED', 'TCH_PD_COMPLETED');

    -- Seed crisp corporate XP rules (idempotent by rule_code)
    INSERT INTO public.xp_rules (institute_id, rule_code, activity_name, description, activity_category_code, recipient_type_code, xp_amount, calculation_mode, frequency_code, requires_approval, is_active, sort_order)
    SELECT v_def_inst, v.rule_code, v.activity_name, v.description, v.cat, v.rtype, v.amt, 'FIXED', 'PER_EVENT', FALSE, TRUE, v.ord
    FROM (VALUES
        ('EMP_ATTENDANCE_STREAK', 'Monthly Punctuality & Attendance Streak', 'Awarded automatically for 95%+ monthly on-time check-ins', 'ATTENDANCE_DISCIPLINE', 'ALL', 100, 1),
        ('EMP_PARTNER_ONBOARD', 'Partner Organization Onboarded & Verified', 'Awarded for successfully launching & SSL-verifying a B2B partner portal', 'PARTNER_GROWTH', 'COMPANY_STAFF', 200, 2),
        ('EMP_SLA_TICKET_RESOLVED', 'SLA Support Escalation Resolved', 'Fast SLA-compliant resolution of partner or client support tickets', 'SLA_SUPPORT', 'ALL', 45, 3),
        ('EMP_MEETING_HOST', 'Townhall / Sprint Review Hosted', 'Conducting scheduled team syncs, client reviews or LMS live workshops', 'DELIVERY_SPRINTS', 'ALL', 30, 4),
        ('EMP_LMS_CERT_EARNED', 'Corporate Certification Passed', 'Passing corporate compliance, security or product certification (>=80%)', 'LMS_CERTIFICATION', 'ALL', 250, 5)
    ) AS v(rule_code, activity_name, description, cat, rtype, amt, ord)
    WHERE NOT EXISTS (
        SELECT 1 FROM public.xp_rules r WHERE r.institute_id = v_def_inst AND r.rule_code = v.rule_code
    );

    -- Deactivate Student / Institution / Teacher / Non-Teaching xp_levels & seed Corporate Tiers
    UPDATE public.xp_levels
    SET is_active = FALSE, updated_at = NOW()
    WHERE institute_id = v_def_inst
      AND UPPER(recipient_type_code) IN ('STUDENT', 'INSTITUTION', 'TEACHER', 'NON_TEACHING_STAFF');

    INSERT INTO public.xp_levels (institute_id, recipient_type_code, level_number, level_name, min_xp, max_xp, badge_icon, badge_color, description, benefits, progression_conditions, is_active)
    SELECT v_def_inst, v.rtype, v.lvl, v.lname, v.min_xp, v.max_xp, v.icon, v.col, v.descr, v.ben::jsonb, '{}'::jsonb, TRUE
    FROM (VALUES
        ('COMPANY_STAFF', 1, 'Associate', 0, 999, '🌱', '#94A3B8', 'Foundation Contributor', '["Corporate XP wallet", "LMS certification access"]'),
        ('COMPANY_STAFF', 2, 'Specialist', 1000, 2499, '🚀', '#3B82F6', 'Consistent Performer', '["Eligible for Tier-B merit cycle", "Learning stipend"]'),
        ('COMPANY_STAFF', 3, 'Senior Lead', 2500, 4499, '🥇', '#F59E0B', 'High-Impact Leader', '["Eligible for Tier-A merit increment", "Priority leadership track"]'),
        ('COMPANY_STAFF', 4, 'Executive Titan', 4500, NULL, '👑', '#8B5CF6', 'Top 5% Corporate Catalyst', '["Tier-S fast-track increment", "Annual ESOP / bonus consideration"]'),
        ('PARTNER_TEAM', 1, 'Partner Associate', 0, 999, '🌱', '#10B981', 'Partner Operations Member', '["Partner performance tracker"]'),
        ('PARTNER_TEAM', 2, 'Growth Catalyst', 1000, 2499, '🚀', '#3B82F6', 'Regional Expansion Lead', '["Co-marketing & revenue share bonus"]'),
        ('PARTNER_TEAM', 3, 'Alliance Architect', 2500, 4499, '🛡️', '#8B5CF6', 'Multi-Institute Partner Lead', '["Priority enterprise support SLA"]'),
        ('PARTNER_TEAM', 4, 'Master Sovereign', 4500, NULL, '👑', '#F59E0B', 'Flagship Strategic Partner', '["Executive revenue tier & summit keynote"]')
    ) AS v(rtype, lvl, lname, min_xp, max_xp, icon, col, descr, ben)
    WHERE NOT EXISTS (
        SELECT 1 FROM public.xp_levels l
        WHERE l.institute_id = v_def_inst AND l.recipient_type_code = v.rtype AND l.level_number = v.lvl AND l.is_active = TRUE
    );

    -- Normalize xp_module_settings
    UPDATE public.xp_module_settings
    SET academic_year = COALESCE(NULLIF(academic_year, ''), '2026-27'),
        default_ranking_period = 'CURRENT_TERM',
        leaderboard_enabled = TRUE,
        public_student_ranking = TRUE,
        show_full_names_public = TRUE,
        updated_at = NOW()
    WHERE institute_id = v_def_inst;

    -- Sync master_users into profiles so every SHAMIIT Company employee appears in Attendance, Payroll, Leaderboard & Appraisals
    INSERT INTO public.profiles (
        id, institute_id, full_name, role, department, designation, employee_id,
        email, phone, avatar_url, status, xp_points, created_at, updated_at
    )
    SELECT
        mu.id,
        v_def_inst,
        mu.full_name,
        CASE WHEN mu.is_company_owner THEN 'company_owner' ELSE 'staff' END,
        COALESCE(NULLIF(TRIM(mu.department), ''), 'Executive Operations'),
        COALESCE(NULLIF(TRIM(mu.designation), ''), 'Platform Specialist'),
        COALESCE(NULLIF(TRIM(mu.employee_code), ''), 'EMP-' || LEFT(mu.id::TEXT, 6)),
        mu.email,
        mu.phone,
        mu.avatar_url,
        COALESCE(NULLIF(UPPER(mu.status), ''), 'ACTIVE'),
        0,
        mu.created_at,
        NOW()
    FROM public.master_users mu
    WHERE NOT EXISTS (
        SELECT 1 FROM public.profiles p
        WHERE p.id = mu.id OR (p.institute_id = v_def_inst AND LOWER(p.email) = LOWER(mu.email))
    );

    -- Ensure every staff profile has a recipient_xp_wallets row & a default salary structure if none exists
    INSERT INTO public.recipient_xp_wallets (institute_id, recipient_id, recipient_type_code, available_xp, lifetime_xp, current_level_number, current_level_name)
    SELECT p.institute_id, p.id,
           CASE WHEN LOWER(COALESCE(p.role, '')) LIKE 'partner%' THEN 'PARTNER_TEAM' ELSE 'COMPANY_STAFF' END,
           COALESCE(p.xp_points, 0),
           COALESCE(p.xp_points, 0),
           1, 'Associate'
    FROM public.profiles p
    WHERE p.institute_id = v_def_inst
      AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent')
      AND NOT EXISTS (
          SELECT 1 FROM public.recipient_xp_wallets w WHERE w.recipient_id = p.id AND w.institute_id = v_def_inst
      );

    INSERT INTO public.workforce_kpi_weights (institute_id, scope_type)
    VALUES (v_def_inst, 'GLOBAL')
    ON CONFLICT (institute_id, scope_type) DO NOTHING;
END $$;

-- ----------------------------------------------------------------------------
-- 3. CORPORATE XP STORED PROCEDURES (NO STUDENT/TEACHER/CLASS TERMINOLOGY)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.fn_xp_resolve_recipient_type(p_role text)
RETURNS text
LANGUAGE plpgsql IMMUTABLE
AS $$
DECLARE
    v_r TEXT := LOWER(COALESCE(TRIM(p_role), ''));
BEGIN
    IF v_r LIKE 'partner%' THEN
        RETURN 'PARTNER_TEAM';
    ELSIF v_r IN ('company_owner', 'super_admin', 'superadmin', 'director', 'department_head', 'vp', 'cxo') THEN
        RETURN 'COMPANY_STAFF';
    ELSE
        RETURN 'COMPANY_STAFF';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_xp_get_filter_options(p_institute_id uuid, p_role text DEFAULT 'company_owner')
RETURNS jsonb
LANGUAGE plpgsql STABLE
AS $$
DECLARE
    v_keys TEXT[] := ARRAY[
        'XP_ACTIVITY_CATEGORY', 'RECIPIENT_TYPE', 'COMPETITION_CATEGORY',
        'COMPETITION_STATUS', 'COMPETITION_TYPE', 'GOAL_CATEGORY', 'GOAL_STATUS',
        'ACHIEVEMENT_CATEGORY', 'ACHIEVEMENT_RARITY', 'REWARD_CATEGORY',
        'REWARD_TYPE', 'REWARD_STATUS', 'RANKING_PERIOD',
        'DEPARTMENT', 'DESIGNATION', 'FINANCIAL_YEAR', 'ACADEMIC_YEAR', 'PRIORITY_LEVEL'
    ];
    v_lookups JSONB := '{}'::JSONB;
    v_k TEXT;
    v_arr JSONB;
    v_levels JSONB;
    v_competitions JSONB;
    v_roles JSONB;
    v_departments JSONB;
    v_designations JSONB;
    v_partners JSONB;
    v_settings JSONB;
BEGIN
    IF p_institute_id IS NULL THEN
        RAISE EXCEPTION 'institute_id is required for XP filter options';
    END IF;

    FOREACH v_k IN ARRAY v_keys LOOP
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
            'id', lv.id::TEXT,
            'code', lv.value_code,
            'label', lv.value_name,
            'description', COALESCE(lv.description, '')
        ) ORDER BY lv.sort_order ASC, lv.value_name ASC), '[]'::JSONB)
        INTO v_arr
        FROM public.lookup_keys lk
        JOIN public.lookup_values lv ON lv.lookup_key_id = lk.id AND lv.deleted_at IS NULL AND UPPER(lv.status) = 'ACTIVE'
        WHERE lk.institute_id = p_institute_id
          AND lk.deleted_at IS NULL
          AND UPPER(lk.status) = 'ACTIVE'
          AND lk.key_code = v_k
          AND NOT (v_k = 'RECIPIENT_TYPE' AND UPPER(lv.value_code) IN ('STUDENT', 'INSTITUTION', 'TEACHER', 'NON_TEACHING_STAFF'));

        v_lookups := v_lookups || jsonb_build_object(v_k, v_arr);
    END LOOP;

    IF jsonb_array_length(COALESCE(v_lookups->'FINANCIAL_YEAR', '[]'::JSONB)) = 0 THEN
        v_lookups := v_lookups || jsonb_build_object('FINANCIAL_YEAR', COALESCE(v_lookups->'ACADEMIC_YEAR', '[]'::JSONB));
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id::TEXT, 'recipient_type_code', recipient_type_code, 'level_number', level_number,
        'level_name', level_name, 'min_xp', min_xp, 'max_xp', max_xp, 'badge_icon', badge_icon, 'badge_color', badge_color
    ) ORDER BY recipient_type_code, level_number ASC), '[]'::JSONB)
    INTO v_levels
    FROM public.xp_levels
    WHERE institute_id = p_institute_id AND is_active = TRUE
      AND UPPER(recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT');

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id::TEXT, 'title', title, 'recipient_type_code', recipient_type_code, 'status', status
    ) ORDER BY created_at DESC), '[]'::JSONB)
    INTO v_competitions
    FROM (
        SELECT id, title, recipient_type_code, status, created_at
        FROM public.xp_competitions
        WHERE institute_id = p_institute_id AND deleted_at IS NULL AND UPPER(recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT')
        ORDER BY created_at DESC LIMIT 50
    ) sub;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'name', r.role_name,
        'display_name', INITCAP(REPLACE(r.role_name, '_', ' '))
    ) ORDER BY r.role_name ASC), '[]'::JSONB)
    INTO v_roles
    FROM (
        SELECT DISTINCT LOWER(p.role) AS role_name
        FROM public.profiles p
        WHERE p.institute_id = p_institute_id AND p.role IS NOT NULL AND TRIM(p.role) <> ''
          AND LOWER(p.role) NOT IN ('student', 'parent')
    ) r;

    SELECT COALESCE(jsonb_agg(DISTINCT p.department) FILTER (WHERE p.department IS NOT NULL AND TRIM(p.department) <> ''), '[]'::JSONB),
           COALESCE(jsonb_agg(DISTINCT p.designation) FILTER (WHERE p.designation IS NOT NULL AND TRIM(p.designation) <> ''), '[]'::JSONB)
    INTO v_departments, v_designations
    FROM public.profiles p
    WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent');

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', id::TEXT, 'name', company_name, 'code', partner_code, 'status', status
    ) ORDER BY company_name ASC), '[]'::JSONB)
    INTO v_partners
    FROM public.master_partners
    WHERE deleted_at IS NULL;

    SELECT COALESCE(to_jsonb(s.*), '{}'::JSONB)
    INTO v_settings
    FROM public.xp_module_settings s
    WHERE s.institute_id = p_institute_id
    LIMIT 1;

    RETURN jsonb_build_object(
        'lookups', v_lookups,
        'classes', '[]'::JSONB,
        'sections', '[]'::JSONB,
        'departments', v_departments,
        'designations', v_designations,
        'partners', v_partners,
        'levels', v_levels,
        'competitions', v_competitions,
        'roles', v_roles,
        'settings', v_settings
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_xp_get_overview(
    p_institute_id uuid,
    p_campus_id uuid DEFAULT NULL::uuid,
    p_academic_year text DEFAULT NULL::text,
    p_term text DEFAULT NULL::text,
    p_recipient_type text DEFAULT 'ALL'::text,
    p_department text DEFAULT NULL::text,
    p_class_name text DEFAULT NULL::text,
    p_category_code text DEFAULT NULL::text,
    p_start_date text DEFAULT NULL::text,
    p_end_date text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql STABLE
AS $$
DECLARE
    v_total_xp_issued BIGINT := 0;
    v_total_profiles INT := 0;
    v_active_participants INT := 0;
    v_xp_redeemed BIGINT := 0;
    v_prev_xp BIGINT := 0;
    v_curr_xp BIGINT := 0;
    v_xp_growth_pct NUMERIC := 0.0;
    v_part_rate NUMERIC := 0.0;
    v_counts JSONB;
    v_rec_company JSONB;
    v_rec_partners JSONB;
    v_rec_leadership JSONB;
    v_by_category JSONB;
    v_by_department JSONB;
    v_by_role_tier JSONB;
    v_monthly_growth JSONB;
    v_top_company JSONB;
    v_top_partners JSONB;
    v_top_leadership JSONB;
    v_active_competitions JSONB;
    v_recent_goals JSONB;
    v_recent_activity JSONB;
    v_partner_orgs_count INT := 0;
    v_rtype TEXT := UPPER(COALESCE(NULLIF(TRIM(p_recipient_type), ''), 'ALL'));
    v_fy TEXT := public.fn_xp_normalize_fy(COALESCE(NULLIF(TRIM(p_academic_year), ''), p_term));
    v_active_fy TEXT;
    v_is_active_or_all_fy BOOLEAN;
    v_tx_active INT := 0;
BEGIN
    IF p_institute_id IS NULL THEN
        RAISE EXCEPTION 'institute_id is required for XP overview';
    END IF;

    IF v_rtype IN ('INSTITUTION', 'STUDENT', 'STAFF_ALL', 'TEACHER', 'NON_TEACHING_STAFF', '') THEN
        IF v_rtype = 'TEACHER' OR v_rtype = 'NON_TEACHING_STAFF' OR v_rtype = 'STAFF_ALL' THEN
            v_rtype := 'COMPANY_STAFF';
        ELSE
            v_rtype := 'ALL';
        END IF;
    END IF;

    SELECT COALESCE(public.fn_xp_normalize_fy(academic_year), '2026-27')
    INTO v_active_fy
    FROM public.xp_module_settings WHERE institute_id = p_institute_id LIMIT 1;
    v_active_fy := COALESCE(v_active_fy, '2026-27');
    v_is_active_or_all_fy := (v_fy IS NULL OR v_fy = v_active_fy);

    SELECT COUNT(*)::INT INTO v_partner_orgs_count FROM public.master_partners WHERE deleted_at IS NULL AND UPPER(status) = 'ACTIVE';

    SELECT COALESCE(SUM(CASE WHEN t.amount > 0 THEN t.amount ELSE 0 END), 0)::BIGINT,
           COUNT(DISTINCT t.student_id) FILTER (WHERE t.amount > 0)::INT
    INTO v_total_xp_issued, v_tx_active
    FROM public.xp_transactions t
    JOIN public.profiles p ON p.id = t.student_id AND p.institute_id = p_institute_id
    WHERE t.institute_id = p_institute_id
      AND t.approval_status = 'APPROVED' AND t.is_reversed = FALSE
      AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent')
      AND (v_fy IS NULL OR public.fn_xp_normalize_fy(t.academic_year) = v_fy)
      AND (
          v_rtype = 'ALL'
          OR (v_rtype = 'PARTNER_TEAM' AND LOWER(COALESCE(p.role, '')) LIKE 'partner%')
          OR (v_rtype = 'LEADERSHIP' AND LOWER(COALESCE(p.role, '')) IN ('company_owner', 'super_admin', 'superadmin', 'director', 'department_head', 'vp', 'cxo'))
          OR (v_rtype = 'COMPANY_STAFF' AND LOWER(COALESCE(p.role, '')) NOT LIKE 'partner%')
      )
      AND (p_category_code IS NULL OR p_category_code IN ('', 'all', 'ALL') OR t.category_code = UPPER(p_category_code))
      AND (p_department IS NULL OR p_department IN ('', 'all', 'ALL') OR p.department ILIKE '%' || p_department || '%')
      AND (p_start_date IS NULL OR p_start_date = '' OR t.created_at >= (p_start_date || 'T00:00:00Z')::TIMESTAMPTZ)
      AND (p_end_date IS NULL OR p_end_date = '' OR t.created_at <= (p_end_date || 'T23:59:59Z')::TIMESTAMPTZ);

    SELECT COUNT(*)::INT,
           CASE WHEN v_is_active_or_all_fy THEN GREATEST(v_tx_active, COUNT(*) FILTER (WHERE COALESCE(w.lifetime_xp, p.xp_points, 0) > 0)::INT) ELSE v_tx_active END,
           CASE WHEN v_is_active_or_all_fy THEN GREATEST(v_total_xp_issued, COALESCE(SUM(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0)::BIGINT) ELSE v_total_xp_issued END,
           CASE WHEN v_is_active_or_all_fy THEN COALESCE(SUM(COALESCE(w.spent_xp, 0)), 0)::BIGINT ELSE 0 END
    INTO v_total_profiles, v_active_participants, v_total_xp_issued, v_xp_redeemed
    FROM public.profiles p
    LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
    WHERE p.institute_id = p_institute_id
      AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent')
      AND (p_department IS NULL OR p_department IN ('', 'all', 'ALL') OR p.department ILIKE '%' || p_department || '%')
      AND (
          v_rtype = 'ALL'
          OR (v_rtype = 'PARTNER_TEAM' AND LOWER(COALESCE(p.role, '')) LIKE 'partner%')
          OR (v_rtype = 'LEADERSHIP' AND LOWER(COALESCE(p.role, '')) IN ('company_owner', 'super_admin', 'superadmin', 'director', 'department_head', 'vp', 'cxo'))
          OR (v_rtype = 'COMPANY_STAFF' AND LOWER(COALESCE(p.role, '')) NOT LIKE 'partner%')
      );

    IF v_total_profiles > 0 THEN
        v_part_rate := ROUND((v_active_participants::NUMERIC / v_total_profiles::NUMERIC) * 100.0, 1);
    END IF;

    SELECT COALESCE(SUM(CASE WHEN amount > 0 THEN amount ELSE 0 END), 0)::BIGINT INTO v_prev_xp
    FROM public.xp_transactions
    WHERE institute_id = p_institute_id AND approval_status = 'APPROVED' AND is_reversed = FALSE
      AND created_at >= NOW() - INTERVAL '60 days' AND created_at < NOW() - INTERVAL '30 days';

    SELECT COALESCE(SUM(CASE WHEN amount > 0 THEN amount ELSE 0 END), 0)::BIGINT INTO v_curr_xp
    FROM public.xp_transactions
    WHERE institute_id = p_institute_id AND approval_status = 'APPROVED' AND is_reversed = FALSE
      AND created_at >= NOW() - INTERVAL '30 days';

    IF v_prev_xp > 0 THEN
        v_xp_growth_pct := ROUND(((v_curr_xp - v_prev_xp)::NUMERIC / v_prev_xp::NUMERIC) * 100.0, 1);
    ELSIF v_curr_xp > 0 THEN
        v_xp_growth_pct := 100.0;
    END IF;

    SELECT jsonb_build_object(
        'total_competitions', (SELECT COUNT(*)::INT FROM public.xp_competitions WHERE institute_id = p_institute_id AND deleted_at IS NULL AND UPPER(recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT')),
        'active_competitions', (SELECT COUNT(*)::INT FROM public.xp_competitions WHERE institute_id = p_institute_id AND deleted_at IS NULL AND UPPER(recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT') AND status IN ('ACTIVE', 'REGISTRATION_OPEN')),
        'active_goals', (SELECT COUNT(*)::INT FROM public.xp_goals WHERE institute_id = p_institute_id AND deleted_at IS NULL AND UPPER(recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT') AND status_code NOT IN ('COMPLETED', 'CANCELLED')),
        'achieved_goals', (SELECT COUNT(*)::INT FROM public.xp_goals WHERE institute_id = p_institute_id AND deleted_at IS NULL AND UPPER(recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT') AND status_code = 'COMPLETED'),
        'at_risk_goals', (SELECT COUNT(*)::INT FROM public.xp_goals WHERE institute_id = p_institute_id AND deleted_at IS NULL AND UPPER(recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT') AND status_code = 'AT_RISK'),
        'avg_goal_progress', COALESCE((SELECT ROUND(AVG(progress_pct), 1) FROM public.xp_goals WHERE institute_id = p_institute_id AND deleted_at IS NULL AND UPPER(recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT')), 0),
        'achievements_unlocked', (SELECT COUNT(*)::INT FROM public.student_achievements WHERE institute_id = p_institute_id AND status = 'UNLOCKED' AND progress >= 100),
        'rewards_issued', (SELECT COUNT(*)::INT FROM public.xp_reward_redemptions WHERE institute_id = p_institute_id AND status_code IN ('APPROVED', 'DELIVERED')),
        'xp_converted_rewards', COALESCE((SELECT SUM(xp_cost_total) FROM public.xp_reward_redemptions WHERE institute_id = p_institute_id AND status_code IN ('APPROVED', 'DELIVERED')), 0)::BIGINT,
        'active_partner_orgs', v_partner_orgs_count
    ) INTO v_counts;

    -- Breakdown 1: Company Staff (SHAMIIT HQ)
    SELECT jsonb_build_object(
        'total_count', COUNT(*)::INT,
        'active_count', COUNT(*) FILTER (WHERE COALESCE(w.lifetime_xp, p.xp_points, 0) > 0)::INT,
        'total_xp', COALESCE(SUM(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0)::BIGINT,
        'avg_xp', COALESCE(ROUND(AVG(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0), 0)::INT
    ) INTO v_rec_company
    FROM public.profiles p LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
    WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent') AND LOWER(COALESCE(p.role, '')) NOT LIKE 'partner%';

    -- Breakdown 2: Partner Teams
    SELECT jsonb_build_object(
        'total_count', GREATEST(COUNT(*)::INT, v_partner_orgs_count),
        'active_count', COUNT(*) FILTER (WHERE COALESCE(w.lifetime_xp, p.xp_points, 0) > 0)::INT,
        'total_xp', COALESCE(SUM(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0)::BIGINT,
        'avg_xp', COALESCE(ROUND(AVG(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0), 0)::INT
    ) INTO v_rec_partners
    FROM public.profiles p LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
    WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) LIKE 'partner%';

    -- Breakdown 3: Leadership & Department Heads
    SELECT jsonb_build_object(
        'total_count', COUNT(*)::INT,
        'active_count', COUNT(*) FILTER (WHERE COALESCE(w.lifetime_xp, p.xp_points, 0) > 0)::INT,
        'total_xp', COALESCE(SUM(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0)::BIGINT,
        'avg_xp', COALESCE(ROUND(AVG(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0), 0)::INT
    ) INTO v_rec_leadership
    FROM public.profiles p LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
    WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) IN ('company_owner', 'super_admin', 'superadmin', 'director', 'department_head', 'vp', 'cxo');

    SELECT COALESCE(jsonb_agg(t_cat ORDER BY total_xp DESC), '[]'::JSONB) INTO v_by_category FROM (
        SELECT COALESCE(t.category_code, 'DELIVERY_SPRINTS') AS category, COALESCE(SUM(t.amount), 0)::BIGINT AS total_xp, COUNT(*)::INT AS tx_count
        FROM public.xp_transactions t
        WHERE t.institute_id = p_institute_id AND t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.amount > 0
        GROUP BY 1 ORDER BY 2 DESC LIMIT 8
    ) t_cat;

    SELECT COALESCE(jsonb_agg(t_dep ORDER BY total_xp DESC), '[]'::JSONB) INTO v_by_department FROM (
        SELECT COALESCE(NULLIF(TRIM(p.department), ''), 'Operations') AS department,
               COALESCE(SUM(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0)::BIGINT AS total_xp,
               COALESCE(ROUND(AVG(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0), 0)::INT AS avg_xp,
               COUNT(*)::INT AS participants
        FROM public.profiles p LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
        WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent')
        GROUP BY 1 ORDER BY 2 DESC LIMIT 8
    ) t_dep;

    SELECT COALESCE(jsonb_agg(t_role ORDER BY total_xp DESC), '[]'::JSONB) INTO v_by_role_tier FROM (
        SELECT COALESCE(NULLIF(TRIM(p.designation), ''), INITCAP(REPLACE(COALESCE(p.role, 'Staff'), '_', ' '))) AS role_name,
               COALESCE(ROUND(AVG(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0), 0)::INT AS avg_xp,
               COALESCE(SUM(COALESCE(w.lifetime_xp, p.xp_points, 0)), 0)::BIGINT AS total_xp,
               COUNT(*)::INT AS members
        FROM public.profiles p LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
        WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent')
        GROUP BY 1 ORDER BY 3 DESC LIMIT 8
    ) t_role;

    SELECT COALESCE(jsonb_agg(t_mo ORDER BY dt ASC), '[]'::JSONB) INTO v_monthly_growth FROM (
        SELECT TO_CHAR(DATE_TRUNC('month', t.created_at), 'Mon YY') AS month_label,
               DATE_TRUNC('month', t.created_at) AS dt,
               COALESCE(SUM(t.amount), 0)::BIGINT AS total_xp
        FROM public.xp_transactions t
        WHERE t.institute_id = p_institute_id AND t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.amount > 0
          AND t.created_at >= NOW() - INTERVAL '6 months'
        GROUP BY 1, 2 ORDER BY 2 ASC
    ) t_mo;

    SELECT COALESCE(jsonb_agg(r), '[]'::JSONB) INTO v_top_company FROM (
        SELECT p.id::TEXT AS id, p.full_name, COALESCE(p.designation, INITCAP(REPLACE(p.role, '_', ' '))) AS designation,
               COALESCE(p.department, 'Operations') AS department, p.avatar_url,
               COALESCE(w.lifetime_xp, p.xp_points, 0) AS total_xp,
               COALESCE(w.current_level_name, 'Associate') AS level_name
        FROM public.profiles p LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
        WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent') AND LOWER(COALESCE(p.role, '')) NOT LIKE 'partner%'
        ORDER BY COALESCE(w.lifetime_xp, p.xp_points, 0) DESC, p.full_name ASC LIMIT 5
    ) r;

    SELECT COALESCE(jsonb_agg(r), '[]'::JSONB) INTO v_top_partners FROM (
        SELECT p.id::TEXT AS id, p.full_name, COALESCE(p.designation, 'Partner Lead') AS designation,
               COALESCE(p.department, 'Partner Network') AS department, p.avatar_url,
               COALESCE(w.lifetime_xp, p.xp_points, 0) AS total_xp,
               COALESCE(w.current_level_name, 'Partner Associate') AS level_name
        FROM public.profiles p LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
        WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) LIKE 'partner%'
        ORDER BY COALESCE(w.lifetime_xp, p.xp_points, 0) DESC, p.full_name ASC LIMIT 5
    ) r;

    SELECT COALESCE(jsonb_agg(r), '[]'::JSONB) INTO v_top_leadership FROM (
        SELECT p.id::TEXT AS id, p.full_name, COALESCE(p.designation, INITCAP(REPLACE(p.role, '_', ' '))) AS designation,
               COALESCE(p.department, 'Executive') AS department, p.avatar_url,
               COALESCE(w.lifetime_xp, p.xp_points, 0) AS total_xp,
               COALESCE(w.current_level_name, 'Executive Titan') AS level_name
        FROM public.profiles p LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
        WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) IN ('company_owner', 'super_admin', 'superadmin', 'director', 'department_head', 'vp', 'cxo')
        ORDER BY COALESCE(w.lifetime_xp, p.xp_points, 0) DESC, p.full_name ASC LIMIT 5
    ) r;

    SELECT COALESCE(jsonb_agg(r), '[]'::JSONB) INTO v_active_competitions FROM (
        SELECT c.id::TEXT AS id, c.title, c.category_code, c.recipient_type_code, c.start_at, c.end_at, c.max_xp, c.status, c.icon,
               COUNT(cp.id)::INT AS participants_count, COALESCE(ROUND(AVG(cp.progress_pct), 0), 0)::INT AS completion_pct
        FROM public.xp_competitions c
        LEFT JOIN public.xp_competition_participants cp ON cp.competition_id = c.id AND cp.status <> 'LEFT'
        WHERE c.institute_id = p_institute_id AND c.deleted_at IS NULL AND UPPER(c.recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT') AND c.status IN ('ACTIVE', 'REGISTRATION_OPEN')
        GROUP BY c.id ORDER BY c.is_featured DESC, c.created_at DESC LIMIT 6
    ) r;

    SELECT COALESCE(jsonb_agg(r), '[]'::JSONB) INTO v_recent_goals FROM (
        SELECT g.id::TEXT AS id, g.title, g.icon, g.category_code, g.recipient_type_code, g.progress_pct, g.status_code, g.xp_reward
        FROM public.xp_goals g
        WHERE g.institute_id = p_institute_id AND g.deleted_at IS NULL AND UPPER(g.recipient_type_code) NOT IN ('INSTITUTION', 'STUDENT')
        ORDER BY g.is_featured DESC, g.created_at DESC LIMIT 5
    ) r;

    SELECT COALESCE(jsonb_agg(r), '[]'::JSONB) INTO v_recent_activity FROM (
        SELECT t.id::TEXT AS id, t.student_id::TEXT AS recipient_id, p.full_name AS recipient_name,
               COALESCE(t.recipient_type, 'COMPANY_STAFF') AS recipient_type,
               t.amount, t.category_code, t.description, t.created_at
        FROM public.xp_transactions t
        LEFT JOIN public.profiles p ON p.id = t.student_id
        WHERE t.institute_id = p_institute_id AND t.approval_status = 'APPROVED' AND t.is_reversed = FALSE
        ORDER BY t.created_at DESC LIMIT 10
    ) r;

    RETURN jsonb_build_object(
        'recipient_type', v_rtype,
        'financial_year', COALESCE(v_fy, v_active_fy),
        'kpis', v_counts || jsonb_build_object(
            'total_xp_issued', v_total_xp_issued,
            'total_participants', v_total_profiles,
            'active_participants', v_active_participants,
            'participation_rate', v_part_rate,
            'xp_redeemed', v_xp_redeemed,
            'xp_growth_pct', v_xp_growth_pct,
            'avg_engagement_score', v_part_rate
        ),
        'recipient_overview', jsonb_build_object(
            'company_staff', COALESCE(v_rec_company, '{}'::JSONB),
            'partner_teams', COALESCE(v_rec_partners, '{}'::JSONB),
            'leadership', COALESCE(v_rec_leadership, '{}'::JSONB)
        ),
        'recipient_breakdown', jsonb_build_object(
            'company_staff', COALESCE(v_rec_company, '{}'::JSONB),
            'partner_teams', COALESCE(v_rec_partners, '{}'::JSONB),
            'leadership', COALESCE(v_rec_leadership, '{}'::JSONB)
        ),
        'distributions', jsonb_build_object(
            'by_category', v_by_category,
            'by_department', v_by_department,
            'by_role_tier', v_by_role_tier,
            'monthly_growth', v_monthly_growth
        ),
        'top_performers', jsonb_build_object(
            'company_staff', v_top_company,
            'partner_teams', v_top_partners,
            'leadership', v_top_leadership
        ),
        'active_competitions', v_active_competitions,
        'recent_goals', v_recent_goals,
        'recent_activity', v_recent_activity
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_xp_get_leaderboard(
    p_institute_id uuid,
    p_user_id uuid,
    p_role text,
    p_recipient_type text DEFAULT 'ALL'::text,
    p_campus_id uuid DEFAULT NULL::uuid,
    p_class_name text DEFAULT NULL::text,
    p_section_name text DEFAULT NULL::text,
    p_department text DEFAULT NULL::text,
    p_designation text DEFAULT NULL::text,
    p_category_code text DEFAULT NULL::text,
    p_level_name text DEFAULT NULL::text,
    p_period text DEFAULT 'CURRENT_TERM'::text,
    p_sort_mode text DEFAULT 'total_xp'::text,
    p_search text DEFAULT NULL::text,
    p_page integer DEFAULT 1,
    p_page_size integer DEFAULT 10,
    p_sort_by text DEFAULT 'rank'::text,
    p_sort_order text DEFAULT 'ASC'::text,
    p_financial_year text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql STABLE
AS $$
DECLARE
    v_rtype TEXT := UPPER(COALESCE(NULLIF(TRIM(p_recipient_type), ''), 'ALL'));
    v_settings RECORD;
    v_user_role TEXT := LOWER(COALESCE(TRIM(p_role), ''));
    v_search TEXT := NULLIF(TRIM(COALESCE(p_search, '')), '');
    v_page INT := GREATEST(1, COALESCE(p_page, 1));
    v_page_size INT := GREATEST(1, LEAST(200, COALESCE(p_page_size, 10)));
    v_offset INT := (v_page - 1) * v_page_size;
    v_use_period BOOLEAN := FALSE;
    v_cat_code TEXT := NULLIF(UPPER(TRIM(COALESCE(p_category_code, ''))), '');
    v_sort_by TEXT := LOWER(COALESCE(NULLIF(TRIM(p_sort_by), ''), 'rank'));
    v_sort_dir TEXT := CASE WHEN UPPER(COALESCE(p_sort_order, 'ASC')) = 'DESC' THEN 'DESC' ELSE 'ASC' END;
    v_fy TEXT := public.fn_xp_normalize_fy(p_financial_year);
    v_active_fy TEXT;
    v_is_active_or_all_fy BOOLEAN;
    v_eff_period TEXT;
    v_tie_mode TEXT;
    v_lvl_filter TEXT := NULLIF(LOWER(TRIM(COALESCE(p_level_name, ''))), '');
    v_items JSONB := '[]'::JSONB;
    v_total INT := 0;
BEGIN
    IF p_institute_id IS NULL THEN
        RAISE EXCEPTION 'institute_id is required for leaderboard';
    END IF;

    IF v_rtype IN ('INSTITUTION', 'STUDENT') THEN
        v_rtype := 'ALL';
    ELSIF v_rtype IN ('TEACHER', 'NON_TEACHING_STAFF', 'STAFF_ALL') THEN
        v_rtype := 'COMPANY_STAFF';
    END IF;

    SELECT leaderboard_enabled, academic_year, tie_handling, default_ranking_period
    INTO v_settings FROM public.xp_module_settings WHERE institute_id = p_institute_id;

    v_active_fy := COALESCE(public.fn_xp_normalize_fy(v_settings.academic_year), '2026-27');
    v_is_active_or_all_fy := (v_fy IS NULL OR v_fy = v_active_fy);
    v_eff_period := UPPER(COALESCE(NULLIF(TRIM(p_period), ''), v_settings.default_ranking_period, 'CURRENT_TERM'));
    v_tie_mode := UPPER(COALESCE(NULLIF(TRIM(v_settings.tie_handling), ''), 'COMPETITION_RANK'));
    IF v_lvl_filter IN ('all', '') THEN v_lvl_filter := NULL; END IF;
    IF v_cat_code IN ('ALL', 'OVERALL', 'OVERALL_XP') THEN v_cat_code := NULL; END IF;
    v_use_period := (v_cat_code IS NOT NULL OR v_eff_period IN ('LAST_7_DAYS', 'THIS_MONTH', 'PREVIOUS_TERM') OR NOT v_is_active_or_all_fy);

    WITH tx_agg AS (
        SELECT t.student_id AS recipient_id,
               COALESCE(SUM(t.amount) FILTER (
                   WHERE t.approval_status = 'APPROVED' AND t.is_reversed = FALSE
                     AND (v_fy IS NULL OR public.fn_xp_normalize_fy(t.academic_year) = v_fy)
                     AND (v_cat_code IS NULL OR t.category_code = v_cat_code)
                     AND (
                         v_eff_period NOT IN ('LAST_7_DAYS', 'THIS_MONTH', 'PREVIOUS_TERM')
                         OR (v_eff_period = 'LAST_7_DAYS' AND t.created_at >= NOW() - INTERVAL '7 days')
                         OR (v_eff_period = 'THIS_MONTH' AND t.created_at >= DATE_TRUNC('month', NOW()))
                         OR (v_eff_period = 'PREVIOUS_TERM' AND t.created_at >= NOW() - INTERVAL '180 days' AND t.created_at < NOW() - INTERVAL '90 days')
                     )
               ), 0)::INT AS period_xp,
               COALESCE(SUM(t.amount) FILTER (WHERE t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.created_at >= NOW() - INTERVAL '7 days'), 0)::INT AS xp_7d,
               COALESCE(SUM(t.amount) FILTER (WHERE t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.category_code IN ('DELIVERY_SPRINTS', 'GOALS_OKRS', 'COLLABORATION')), 0)::INT AS cat1_xp,
               COALESCE(SUM(t.amount) FILTER (WHERE t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.category_code IN ('ATTENDANCE_DISCIPLINE', 'ATTENDANCE')), 0)::INT AS cat2_xp,
               COALESCE(SUM(t.amount) FILTER (WHERE t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.category_code IN ('LMS_CERTIFICATION', 'PROF_DEVELOPMENT')), 0)::INT AS cat3_xp,
               COALESCE(SUM(t.amount) FILTER (WHERE t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.category_code IN ('PARTNER_GROWTH', 'SLA_SUPPORT', 'SERVICE_QUALITY', 'DIGITAL_INNOVATION')), 0)::INT AS cat4_xp,
               COALESCE(SUM(t.amount) FILTER (WHERE t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.source_type = 'work_item'), 0)::INT AS work_xp,
               COUNT(DISTINCT t.source_id) FILTER (WHERE t.approval_status = 'APPROVED' AND t.is_reversed = FALSE AND t.source_type = 'work_item' AND t.amount > 0)::INT AS work_completed_count
        FROM public.xp_transactions t
        WHERE t.institute_id = p_institute_id
        GROUP BY t.student_id
    ),
    ach_agg AS (
        SELECT student_id, COUNT(*)::INT AS achievements_count
        FROM public.student_achievements
        WHERE institute_id = p_institute_id AND status = 'UNLOCKED' AND progress >= 100
        GROUP BY student_id
    ),
    rew_agg AS (
        SELECT recipient_id, COUNT(*)::INT AS rewards_count
        FROM public.xp_reward_redemptions
        WHERE institute_id = p_institute_id AND status_code IN ('APPROVED', 'DELIVERED')
        GROUP BY recipient_id
    ),
    comp_agg AS (
        SELECT cp.participant_id, COUNT(*)::INT AS competitions_count
        FROM public.xp_competition_participants cp
        WHERE cp.institute_id = p_institute_id AND cp.status <> 'LEFT'
        GROUP BY cp.participant_id
    ),
    filtered_profiles AS (
        SELECT p.id::TEXT AS id, p.institute_id::TEXT AS institute_id,
               p.full_name, p.role,
               public.fn_xp_resolve_recipient_type(p.role) AS recipient_type,
               p.department, COALESCE(p.designation, INITCAP(REPLACE(COALESCE(p.role, 'Staff'), '_', ' '))) AS designation,
               COALESCE(p.employee_id, 'EMP-' || LEFT(p.id::TEXT, 6)) AS employee_id, p.avatar_url,
               COALESCE(p.learning_streak, 0) AS learning_streak,
               CASE WHEN v_use_period THEN GREATEST(0, COALESCE(ta.period_xp, 0)) ELSE GREATEST(0, COALESCE(w.lifetime_xp, p.xp_points, 0)) END AS total_xp,
               COALESCE(w.available_xp, p.xp_points, 0) AS available_xp,
               COALESCE(w.current_level_number, 1) AS wallet_level_number,
               COALESCE(w.current_level_name, 'Associate') AS wallet_level_name,
               COALESCE(ta.xp_7d, 0) AS xp_7d,
               COALESCE(ta.cat1_xp, 0) AS cat1_xp, COALESCE(ta.cat2_xp, 0) AS cat2_xp, COALESCE(ta.cat3_xp, 0) AS cat3_xp, COALESCE(ta.cat4_xp, 0) AS cat4_xp,
               COALESCE(ta.work_xp, 0) AS work_xp,
               COALESCE(ta.work_completed_count, 0) AS work_completed_count,
               COALESCE(aa.achievements_count, 0) AS achievements_count,
               COALESCE(ra.rewards_count, 0) AS rewards_count,
               COALESCE(ca.competitions_count, 0) AS competitions_count
        FROM public.profiles p
        LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
        LEFT JOIN tx_agg ta ON ta.recipient_id = p.id
        LEFT JOIN ach_agg aa ON aa.student_id = p.id
        LEFT JOIN rew_agg ra ON ra.recipient_id = p.id
        LEFT JOIN comp_agg ca ON ca.participant_id = p.id
        WHERE p.institute_id = p_institute_id
          AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent')
          AND (
              v_rtype = 'ALL'
              OR (v_rtype = 'PARTNER_TEAM' AND LOWER(COALESCE(p.role, '')) LIKE 'partner%')
              OR (v_rtype = 'LEADERSHIP' AND LOWER(COALESCE(p.role, '')) IN ('company_owner', 'super_admin', 'superadmin', 'director', 'department_head', 'vp', 'cxo'))
              OR (v_rtype = 'COMPANY_STAFF' AND LOWER(COALESCE(p.role, '')) NOT LIKE 'partner%')
          )
          AND (p_department IS NULL OR LOWER(p_department) IN ('', 'all', 'all departments') OR p.department ILIKE '%' || TRIM(p_department) || '%')
          AND (p_designation IS NULL OR LOWER(p_designation) IN ('', 'all', 'all roles') OR p.designation ILIKE '%' || TRIM(p_designation) || '%')
          AND (v_search IS NULL OR (p.full_name ILIKE '%' || v_search || '%' OR p.employee_id ILIKE '%' || v_search || '%' OR p.department ILIKE '%' || v_search || '%' OR p.designation ILIKE '%' || v_search || '%' OR p.id::TEXT = v_search))
    ),
    base AS (
        SELECT fp.*,
               COALESCE(lvl.level_number, fp.wallet_level_number, 1) AS level_number,
               COALESCE(lvl.level_name, fp.wallet_level_name, 'Associate') AS level_name,
               COALESCE(lvl.badge_icon, '🌱') AS level_icon,
               COALESCE(lvl.badge_color, '#6366F1') AS level_color
        FROM filtered_profiles fp
        LEFT JOIN LATERAL (
            SELECT l.level_number, l.level_name, l.badge_icon, l.badge_color
            FROM public.xp_levels l
            WHERE l.institute_id = p_institute_id
              AND l.recipient_type_code = fp.recipient_type
              AND l.is_active = TRUE AND l.min_xp <= fp.total_xp
            ORDER BY l.min_xp DESC, l.level_number DESC LIMIT 1
        ) lvl ON TRUE
    ),
    level_filtered AS (
        SELECT * FROM base WHERE (v_lvl_filter IS NULL OR LOWER(level_name) = v_lvl_filter)
    ),
    ranked AS (
        SELECT *,
               RANK() OVER (
                   ORDER BY CASE WHEN p_sort_mode = 'improvers' THEN xp_7d WHEN p_sort_mode = 'consistent' THEN learning_streak WHEN p_sort_mode = 'work_xp' THEN work_xp ELSE total_xp END DESC,
                   total_xp DESC, learning_streak DESC, full_name ASC
               )::INT AS rank
        FROM level_filtered
    ),
    ordered AS (
        SELECT *,
               ROW_NUMBER() OVER (
                   ORDER BY
                       CASE WHEN v_sort_by IN ('name', 'full_name') AND v_sort_dir = 'ASC' THEN LOWER(full_name) END ASC NULLS LAST,
                       CASE WHEN v_sort_by IN ('name', 'full_name') AND v_sort_dir = 'DESC' THEN LOWER(full_name) END DESC NULLS LAST,
                       CASE WHEN v_sort_by IN ('department', 'designation') AND v_sort_dir = 'ASC' THEN LOWER(COALESCE(department, designation, '')) END ASC NULLS LAST,
                       CASE WHEN v_sort_by IN ('department', 'designation') AND v_sort_dir = 'DESC' THEN LOWER(COALESCE(department, designation, '')) END DESC NULLS LAST,
                       CASE WHEN v_sort_by = 'level' AND v_sort_dir = 'ASC' THEN level_number END ASC NULLS LAST,
                       CASE WHEN v_sort_by = 'level' AND v_sort_dir = 'DESC' THEN level_number END DESC NULLS LAST,
                       CASE WHEN v_sort_by = 'total_xp' AND v_sort_dir = 'ASC' THEN total_xp END ASC NULLS LAST,
                       CASE WHEN v_sort_by = 'total_xp' AND v_sort_dir = 'DESC' THEN total_xp END DESC NULLS LAST,
                       CASE WHEN v_sort_by = 'rank' AND v_sort_dir = 'DESC' THEN rank END DESC NULLS LAST,
                       rank ASC, LOWER(full_name) ASC
               )::INT AS rn,
               COUNT(*) OVER ()::INT AS total_cnt
        FROM ranked
    )
    SELECT COALESCE(jsonb_agg(to_jsonb(o.*) - 'rn' - 'total_cnt' ORDER BY o.rn ASC), '[]'::JSONB),
           COALESCE(MAX(o.total_cnt), 0)
    INTO v_items, v_total
    FROM (SELECT * FROM ordered ORDER BY rn ASC LIMIT v_page_size OFFSET v_offset) o;

    RETURN jsonb_build_object(
        'recipient_type', v_rtype,
        'tie_handling', v_tie_mode,
        'effective_period', v_eff_period,
        'items', v_items,
        'total_records', v_total,
        'page', v_page,
        'page_size', v_page_size
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. WORKFORCE MERIT APPRAISAL & SALARY INCREMENT STORED PROCEDURES
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.fn_workforce_get_kpi_config(p_institute_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_row public.workforce_kpi_weights;
BEGIN
    INSERT INTO public.workforce_kpi_weights (institute_id, scope_type)
    VALUES (p_institute_id, 'GLOBAL')
    ON CONFLICT (institute_id, scope_type) DO NOTHING;

    SELECT * INTO v_row FROM public.workforce_kpi_weights WHERE institute_id = p_institute_id AND scope_type = 'GLOBAL' LIMIT 1;
    RETURN to_jsonb(v_row);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_workforce_upsert_kpi_config(
    p_institute_id uuid,
    p_payload jsonb,
    p_actor_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_row public.workforce_kpi_weights;
BEGIN
    INSERT INTO public.workforce_kpi_weights (
        institute_id, scope_type, xp_weight_pct, work_delivery_weight_pct, attendance_weight_pct,
        lms_training_weight_pct, sla_weight_pct, tier_s_min_score, tier_s_increment_pct,
        tier_a_min_score, tier_a_increment_pct, tier_b_min_score, tier_b_increment_pct,
        tier_c_increment_pct, auto_apply_on_approval, updated_by, updated_at
    ) VALUES (
        p_institute_id, 'GLOBAL',
        COALESCE((p_payload->>'xp_weight_pct')::numeric, 35),
        COALESCE((p_payload->>'work_delivery_weight_pct')::numeric, 25),
        COALESCE((p_payload->>'attendance_weight_pct')::numeric, 20),
        COALESCE((p_payload->>'lms_training_weight_pct')::numeric, 15),
        COALESCE((p_payload->>'sla_weight_pct')::numeric, 5),
        COALESCE((p_payload->>'tier_s_min_score')::numeric, 90),
        COALESCE((p_payload->>'tier_s_increment_pct')::numeric, 18),
        COALESCE((p_payload->>'tier_a_min_score')::numeric, 75),
        COALESCE((p_payload->>'tier_a_increment_pct')::numeric, 12),
        COALESCE((p_payload->>'tier_b_min_score')::numeric, 55),
        COALESCE((p_payload->>'tier_b_increment_pct')::numeric, 7),
        COALESCE((p_payload->>'tier_c_increment_pct')::numeric, 2.5),
        COALESCE((p_payload->>'auto_apply_on_approval')::boolean, TRUE),
        p_actor_id, NOW()
    )
    ON CONFLICT (institute_id, scope_type) DO UPDATE SET
        xp_weight_pct = EXCLUDED.xp_weight_pct,
        work_delivery_weight_pct = EXCLUDED.work_delivery_weight_pct,
        attendance_weight_pct = EXCLUDED.attendance_weight_pct,
        lms_training_weight_pct = EXCLUDED.lms_training_weight_pct,
        sla_weight_pct = EXCLUDED.sla_weight_pct,
        tier_s_min_score = EXCLUDED.tier_s_min_score,
        tier_s_increment_pct = EXCLUDED.tier_s_increment_pct,
        tier_a_min_score = EXCLUDED.tier_a_min_score,
        tier_a_increment_pct = EXCLUDED.tier_a_increment_pct,
        tier_b_min_score = EXCLUDED.tier_b_min_score,
        tier_b_increment_pct = EXCLUDED.tier_b_increment_pct,
        tier_c_increment_pct = EXCLUDED.tier_c_increment_pct,
        auto_apply_on_approval = EXCLUDED.auto_apply_on_approval,
        updated_by = EXCLUDED.updated_by,
        updated_at = NOW()
    RETURNING * INTO v_row;

    RETURN to_jsonb(v_row);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_workforce_list_cycles(p_institute_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE
AS $$
BEGIN
    RETURN COALESCE((
        SELECT jsonb_agg(to_jsonb(c.*) ORDER BY c.created_at DESC)
        FROM public.workforce_appraisal_cycles c
        WHERE c.institute_id = p_institute_id
    ), '[]'::JSONB);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_workforce_get_cycle_detail(p_institute_id uuid, p_cycle_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE
AS $$
DECLARE
    v_cycle JSONB;
    v_props JSONB;
BEGIN
    SELECT to_jsonb(c.*) INTO v_cycle
    FROM public.workforce_appraisal_cycles c
    WHERE c.institute_id = p_institute_id AND c.id = p_cycle_id;

    IF v_cycle IS NULL THEN
        RAISE EXCEPTION 'Appraisal cycle not found';
    END IF;

    SELECT COALESCE(jsonb_agg(to_jsonb(p.*) ORDER BY p.composite_score DESC, p.employee_name ASC), '[]'::JSONB)
    INTO v_props
    FROM public.workforce_increment_proposals p
    WHERE p.institute_id = p_institute_id AND p.cycle_id = p_cycle_id;

    RETURN jsonb_build_object('cycle', v_cycle, 'proposals', v_props);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_workforce_simulate_increment_cycle(
    p_institute_id uuid,
    p_cycle_name text DEFAULT 'Annual Merit Review',
    p_financial_year text DEFAULT '2026-27',
    p_actor_id uuid DEFAULT NULL,
    p_period_start date DEFAULT NULL,
    p_period_end date DEFAULT NULL,
    p_scope_filter text DEFAULT 'ALL'
) RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_w public.workforce_kpi_weights;
    v_start DATE := COALESCE(p_period_start, (CURRENT_DATE - INTERVAL '180 days')::DATE);
    v_end DATE := COALESCE(p_period_end, CURRENT_DATE);
    v_scope TEXT := UPPER(COALESCE(NULLIF(TRIM(p_scope_filter), ''), 'ALL'));
    v_cycle_id UUID;
    v_max_xp NUMERIC := 1000;
    v_cnt INT := 0;
    v_tot_before NUMERIC := 0;
    v_tot_inc NUMERIC := 0;
    v_avg_pct NUMERIC := 0;
BEGIN
    INSERT INTO public.workforce_kpi_weights (institute_id, scope_type)
    VALUES (p_institute_id, 'GLOBAL') ON CONFLICT (institute_id, scope_type) DO NOTHING;

    SELECT * INTO v_w FROM public.workforce_kpi_weights WHERE institute_id = p_institute_id AND scope_type = 'GLOBAL' LIMIT 1;

    SELECT GREATEST(500, COALESCE(MAX(COALESCE(w.lifetime_xp, p.xp_points, 0)), 1000))
    INTO v_max_xp
    FROM public.profiles p
    LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
    WHERE p.institute_id = p_institute_id AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent');

    INSERT INTO public.workforce_appraisal_cycles (
        institute_id, cycle_name, financial_year, scope_filter, period_start, period_end,
        status, weights_snapshot, created_by
    ) VALUES (
        p_institute_id,
        COALESCE(NULLIF(TRIM(p_cycle_name), ''), 'FY ' || p_financial_year || ' Merit Cycle'),
        COALESCE(NULLIF(TRIM(p_financial_year), ''), '2026-27'),
        v_scope, v_start, v_end, 'SIMULATED', to_jsonb(v_w), p_actor_id
    ) RETURNING id INTO v_cycle_id;

    WITH staff_pool AS (
        SELECT p.id AS staff_id,
               p.full_name AS employee_name,
               COALESCE(p.employee_id, 'EMP-' || LEFT(p.id::TEXT, 6)) AS employee_code,
               COALESCE(NULLIF(TRIM(p.department), ''), 'Operations') AS department,
               COALESCE(NULLIF(TRIM(p.designation), ''), INITCAP(REPLACE(COALESCE(p.role, 'Staff'), '_', ' '))) AS designation,
               public.fn_xp_resolve_recipient_type(p.role) AS recipient_scope,
               COALESCE(w.lifetime_xp, p.xp_points, 0)::BIGINT AS xp_points,
               COALESCE(ss.gross_salary, 50000.00)::NUMERIC(12,2) AS current_gross
        FROM public.profiles p
        LEFT JOIN public.recipient_xp_wallets w ON w.recipient_id = p.id AND w.institute_id = p_institute_id
        LEFT JOIN LATERAL (
            SELECT s.gross_salary FROM public.staff_salary_structures s
            WHERE s.institute_id = p_institute_id AND s.staff_id = p.id AND UPPER(COALESCE(s.status, 'ACTIVE')) = 'ACTIVE'
            ORDER BY s.effective_date DESC NULLS LAST, s.created_at DESC LIMIT 1
        ) ss ON TRUE
        WHERE p.institute_id = p_institute_id
          AND LOWER(COALESCE(p.role, '')) NOT IN ('student', 'parent')
          AND (
              v_scope = 'ALL'
              OR (v_scope = 'PARTNER_TEAM' AND LOWER(COALESCE(p.role, '')) LIKE 'partner%')
              OR (v_scope = 'COMPANY_STAFF' AND LOWER(COALESCE(p.role, '')) NOT LIKE 'partner%')
          )
    ),
    work_agg AS (
        SELECT wa.user_id AS staff_id,
               COUNT(*) FILTER (WHERE UPPER(COALESCE(wi.status, '')) IN ('DONE', 'COMPLETED', 'CLOSED', 'RESOLVED'))::INT AS done_cnt,
               COUNT(*)::INT AS total_cnt
        FROM public.work_item_assignees wa
        JOIN public.work_items wi ON wi.id = wa.work_item_id AND wi.institute_id = p_institute_id
        GROUP BY wa.user_id
    ),
    att_agg AS (
        SELECT a.employee_id AS staff_id,
               CASE WHEN COUNT(*) > 0 THEN
                   ROUND((COUNT(*) FILTER (WHERE UPPER(COALESCE(a.status, '')) IN ('PRESENT', 'WFH', 'ON_TIME', 'LATE'))::NUMERIC / COUNT(*)::NUMERIC) * 100.0, 1)
               ELSE 92.0 END AS att_pct
        FROM public.attendance_staff_records a
        WHERE a.institute_id = p_institute_id AND a.attendance_date BETWEEN v_start AND v_end
        GROUP BY a.employee_id
    ),
    lms_agg AS (
        SELECT e.student_id AS staff_id,
               COUNT(*) FILTER (WHERE COALESCE(e.completion_pct, 0) >= 95 OR UPPER(COALESCE(e.status, '')) = 'COMPLETED')::INT AS completed_cnt,
               COALESCE(AVG(COALESCE(e.completion_pct, 0)), 0)::NUMERIC AS avg_pct
        FROM public.lms_course_enrollments e
        WHERE e.institute_id = p_institute_id AND e.deleted_at IS NULL
        GROUP BY e.student_id
    ),
    scored AS (
        SELECT sp.*,
               LEAST(100.0, ROUND((sp.xp_points::NUMERIC / v_max_xp) * 100.0, 2)) AS xp_score,
               COALESCE(wk.done_cnt, 0) AS work_done,
               CASE WHEN COALESCE(wk.total_cnt, 0) > 0 THEN LEAST(100.0, ROUND((wk.done_cnt::NUMERIC / wk.total_cnt::NUMERIC) * 100.0, 2)) ELSE 72.0 END AS work_score,
               COALESCE(at.att_pct, 90.0) AS att_pct,
               COALESCE(at.att_pct, 90.0) AS att_score,
               COALESCE(lm.completed_cnt, 0) AS lms_cnt,
               CASE WHEN COALESCE(lm.completed_cnt, 0) > 0 THEN LEAST(100.0, GREATEST(lm.avg_pct, lm.completed_cnt * 25.0)) ELSE 65.0 END AS lms_score,
               85.00::NUMERIC(5,2) AS sla_score
        FROM staff_pool sp
        LEFT JOIN work_agg wk ON wk.staff_id = sp.staff_id
        LEFT JOIN att_agg at ON at.staff_id = sp.staff_id
        LEFT JOIN lms_agg lm ON lm.staff_id = sp.staff_id
    ),
    tiered AS (
        SELECT *,
               ROUND((
                   (xp_score * v_w.xp_weight_pct) +
                   (work_score * v_w.work_delivery_weight_pct) +
                   (att_score * v_w.attendance_weight_pct) +
                   (lms_score * v_w.lms_training_weight_pct) +
                   (sla_score * v_w.sla_weight_pct)
               ) / GREATEST(1.0, (v_w.xp_weight_pct + v_w.work_delivery_weight_pct + v_w.attendance_weight_pct + v_w.lms_training_weight_pct + v_w.sla_weight_pct)), 2) AS comp_score
        FROM scored
    ),
    final_rows AS (
        SELECT *,
               CASE
                   WHEN comp_score >= v_w.tier_s_min_score THEN 'S'
                   WHEN comp_score >= v_w.tier_a_min_score THEN 'A'
                   WHEN comp_score >= v_w.tier_b_min_score THEN 'B'
                   ELSE 'C'
               END AS tier,
               CASE
                   WHEN comp_score >= v_w.tier_s_min_score THEN v_w.tier_s_increment_pct
                   WHEN comp_score >= v_w.tier_a_min_score THEN v_w.tier_a_increment_pct
                   WHEN comp_score >= v_w.tier_b_min_score THEN v_w.tier_b_increment_pct
                   ELSE v_w.tier_c_increment_pct
               END AS rec_pct
        FROM tiered
    )
    INSERT INTO public.workforce_increment_proposals (
        institute_id, cycle_id, staff_id, recipient_scope, employee_name, employee_code, department, designation,
        xp_points, xp_score, work_tasks_completed, work_score, attendance_rate_pct, attendance_score,
        lms_courses_completed, lms_score, sla_score, composite_score, performance_tier,
        current_monthly_gross, recommended_increment_pct, approved_increment_pct,
        increment_amount, proposed_monthly_gross, proposal_status
    )
    SELECT
        p_institute_id, v_cycle_id, staff_id, recipient_scope, employee_name, employee_code, department, designation,
        xp_points, xp_score, work_done, work_score, att_pct, att_score,
        lms_cnt, lms_score, sla_score, comp_score, tier,
        current_gross, rec_pct, rec_pct,
        ROUND(current_gross * (rec_pct / 100.0), 2),
        ROUND(current_gross * (1.0 + rec_pct / 100.0), 2),
        'PENDING'
    FROM final_rows;

    SELECT COUNT(*)::INT,
           COALESCE(SUM(current_monthly_gross), 0),
           COALESCE(SUM(increment_amount), 0),
           COALESCE(ROUND(AVG(approved_increment_pct), 2), 0)
    INTO v_cnt, v_tot_before, v_tot_inc, v_avg_pct
    FROM public.workforce_increment_proposals
    WHERE cycle_id = v_cycle_id;

    UPDATE public.workforce_appraisal_cycles
    SET total_employees_evaluated = v_cnt,
        total_monthly_payroll_before = v_tot_before,
        total_monthly_increment_amount = v_tot_inc,
        avg_increment_pct = v_avg_pct,
        updated_at = NOW()
    WHERE id = v_cycle_id;

    RETURN public.fn_workforce_get_cycle_detail(p_institute_id, v_cycle_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_workforce_update_proposal(
    p_institute_id uuid,
    p_proposal_id uuid,
    p_approved_increment_pct numeric DEFAULT NULL,
    p_status text DEFAULT NULL,
    p_notes text DEFAULT NULL,
    p_actor_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_prop public.workforce_increment_proposals;
    v_pct NUMERIC;
    v_tot_inc NUMERIC;
    v_avg NUMERIC;
BEGIN
    SELECT * INTO v_prop FROM public.workforce_increment_proposals
    WHERE id = p_proposal_id AND institute_id = p_institute_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Proposal not found';
    END IF;

    v_pct := COALESCE(p_approved_increment_pct, v_prop.approved_increment_pct);
    UPDATE public.workforce_increment_proposals
    SET approved_increment_pct = v_pct,
        increment_amount = ROUND(current_monthly_gross * (v_pct / 100.0), 2),
        proposed_monthly_gross = ROUND(current_monthly_gross * (1.0 + v_pct / 100.0), 2),
        proposal_status = UPPER(COALESCE(NULLIF(TRIM(p_status), ''), proposal_status)),
        manager_notes = COALESCE(p_notes, manager_notes),
        reviewed_by = COALESCE(p_actor_id, reviewed_by),
        reviewed_at = NOW(),
        updated_at = NOW()
    WHERE id = p_proposal_id
    RETURNING * INTO v_prop;

    SELECT COALESCE(SUM(increment_amount), 0), COALESCE(ROUND(AVG(approved_increment_pct), 2), 0)
    INTO v_tot_inc, v_avg
    FROM public.workforce_increment_proposals
    WHERE cycle_id = v_prop.cycle_id AND proposal_status <> 'HOLD';

    UPDATE public.workforce_appraisal_cycles
    SET total_monthly_increment_amount = v_tot_inc,
        avg_increment_pct = v_avg,
        updated_at = NOW()
    WHERE id = v_prop.cycle_id;

    RETURN to_jsonb(v_prop);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_workforce_approve_and_apply_cycle(
    p_institute_id uuid,
    p_cycle_id uuid,
    p_actor_id uuid DEFAULT NULL,
    p_apply_payroll boolean DEFAULT TRUE
) RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
    v_prop RECORD;
    v_applied INT := 0;
BEGIN
    UPDATE public.workforce_increment_proposals
    SET proposal_status = CASE WHEN proposal_status = 'HOLD' THEN 'HOLD' ELSE 'APPROVED' END,
        reviewed_by = COALESCE(p_actor_id, reviewed_by),
        reviewed_at = NOW(),
        updated_at = NOW()
    WHERE institute_id = p_institute_id AND cycle_id = p_cycle_id;

    IF p_apply_payroll THEN
        FOR v_prop IN
            SELECT * FROM public.workforce_increment_proposals
            WHERE institute_id = p_institute_id AND cycle_id = p_cycle_id AND proposal_status IN ('APPROVED', 'PENDING')
        LOOP
            IF EXISTS (SELECT 1 FROM public.staff_salary_structures WHERE institute_id = p_institute_id AND staff_id = v_prop.staff_id) THEN
                UPDATE public.staff_salary_structures
                SET basic_pay = ROUND(v_prop.proposed_monthly_gross * 0.50, 2),
                    hra = ROUND(v_prop.proposed_monthly_gross * 0.25, 2),
                    special_allowance = ROUND(v_prop.proposed_monthly_gross * 0.25, 2),
                    gross_salary = v_prop.proposed_monthly_gross,
                    net_salary = ROUND(v_prop.proposed_monthly_gross * 0.88, 2),
                    effective_date = CURRENT_DATE,
                    status = 'ACTIVE',
                    updated_at = NOW()
                WHERE institute_id = p_institute_id AND staff_id = v_prop.staff_id;
            ELSE
                INSERT INTO public.staff_salary_structures (
                    institute_id, staff_id, basic_pay, hra, da, ta, special_allowance, medical_allowance,
                    gross_salary, pf_deduction, tds, professional_tax, insurance_deduction, total_deductions,
                    net_salary, payment_mode, status, effective_date
                ) VALUES (
                    p_institute_id, v_prop.staff_id,
                    ROUND(v_prop.proposed_monthly_gross * 0.50, 2),
                    ROUND(v_prop.proposed_monthly_gross * 0.25, 2),
                    0, 0,
                    ROUND(v_prop.proposed_monthly_gross * 0.25, 2),
                    0,
                    v_prop.proposed_monthly_gross,
                    ROUND(v_prop.proposed_monthly_gross * 0.06, 2),
                    ROUND(v_prop.proposed_monthly_gross * 0.05, 2),
                    ROUND(v_prop.proposed_monthly_gross * 0.01, 2),
                    0,
                    ROUND(v_prop.proposed_monthly_gross * 0.12, 2),
                    ROUND(v_prop.proposed_monthly_gross * 0.88, 2),
                    'BANK_TRANSFER', 'ACTIVE', CURRENT_DATE
                );
            END IF;

            UPDATE public.workforce_increment_proposals
            SET proposal_status = 'APPLIED', applied_at = NOW(), updated_at = NOW()
            WHERE id = v_prop.id;

            v_applied := v_applied + 1;
        END LOOP;
    END IF;

    UPDATE public.workforce_appraisal_cycles
    SET status = CASE WHEN p_apply_payroll THEN 'APPLIED' ELSE 'APPROVED' END,
        approved_by = p_actor_id,
        approved_at = NOW(),
        applied_at = CASE WHEN p_apply_payroll THEN NOW() ELSE applied_at END,
        updated_at = NOW()
    WHERE institute_id = p_institute_id AND id = p_cycle_id;

    RETURN public.fn_workforce_get_cycle_detail(p_institute_id, p_cycle_id) || jsonb_build_object('applied_count', v_applied);
END;
$$;

GRANT ALL ON ALL TABLES IN SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated, service_role;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated, service_role;
