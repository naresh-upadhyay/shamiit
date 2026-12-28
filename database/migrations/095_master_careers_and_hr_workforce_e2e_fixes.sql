-- Migration 095: Master Careers Portal & HR Workforce Suite End-to-End Fixes
-- 1. Stored Procedure for public Careers application tracking (fixes a.stage / a.status UndefinedColumn bug)
-- 2. Updated fn_recruitment_hire_candidate returning application_reference (fixes NameError in hire endpoint)
-- 3. Stored Procedure fn_master_resolve_role_permissions for Master Control Plane HR/Workforce RBAC bridging
-- 4. Idempotent seed of HQ active Careers openings & HQ Onboarding checklist templates

-- ============================================================================
-- 1. Public Careers Application Tracking SP
-- ============================================================================
CREATE OR REPLACE FUNCTION public.fn_recruitment_track_public_application(
    p_application_reference TEXT,
    p_email TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $fn$
DECLARE
    v_ref TEXT := UPPER(BTRIM(COALESCE(p_application_reference, '')));
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_row RECORD;
    v_interview_count INT := 0;
    v_offer_status TEXT := NULL;
BEGIN
    IF v_ref = '' OR v_email = '' THEN
        RETURN jsonb_build_object('found', FALSE, 'detail', 'Application reference and email are required.');
    END IF;

    SELECT
        a.id AS application_id,
        a.application_reference,
        COALESCE(a.current_stage, 'Applied') AS current_stage,
        COALESCE(a.stage_status, a.current_stage, 'Submitted') AS status,
        a.applied_date,
        a.updated_at,
        j.job_title,
        j.slug AS job_slug,
        j.department,
        j.location,
        j.employment_type,
        j.work_mode,
        c.full_name AS candidate_name
    INTO v_row
    FROM public.recruitment_applications a
    JOIN public.recruitment_candidates c ON c.id = a.candidate_id
    JOIN public.recruitment_jobs j ON j.id = a.job_id
    WHERE UPPER(COALESCE(a.application_reference, '')) = v_ref
      AND LOWER(COALESCE(c.email, '')) = v_email
      AND COALESCE(a.is_deleted, FALSE) = FALSE
      AND COALESCE(c.is_deleted, FALSE) = FALSE
    ORDER BY a.updated_at DESC
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    SELECT COUNT(*)::int INTO v_interview_count
    FROM public.recruitment_interviews ri
    WHERE ri.application_id = v_row.application_id
      AND COALESCE(ri.status, '') <> 'Cancelled';

    SELECT ro.status INTO v_offer_status
    FROM public.recruitment_offers ro
    WHERE ro.application_id = v_row.application_id
    ORDER BY ro.created_at DESC
    LIMIT 1;

    RETURN jsonb_build_object(
        'found', TRUE,
        'data', jsonb_build_object(
            'application_reference', v_row.application_reference,
            'current_stage', v_row.current_stage,
            'status', v_row.status,
            'applied_date', v_row.applied_date,
            'updated_at', v_row.updated_at,
            'job_title', v_row.job_title,
            'job_slug', v_row.job_slug,
            'department', v_row.department,
            'location', v_row.location,
            'employment_type', v_row.employment_type,
            'work_mode', v_row.work_mode,
            'candidate_name', v_row.candidate_name,
            'interview_count', v_interview_count,
            'offer_status', v_offer_status
        )
    );
END;
$fn$;


-- ============================================================================
-- 2. Hire Candidate SP — include application_reference in JSONB result
-- ============================================================================
CREATE OR REPLACE FUNCTION public.fn_recruitment_hire_candidate(
    p_institute_id UUID,
    p_candidate_id UUID,
    p_application_id UUID,
    p_actor_id UUID,
    p_employee_id TEXT DEFAULT NULL::TEXT,
    p_department TEXT DEFAULT NULL::TEXT,
    p_designation TEXT DEFAULT NULL::TEXT,
    p_joining_date DATE DEFAULT NULL::DATE,
    p_override_vacancy_limit BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
AS $function$
DECLARE
    v_cand RECORD;
    v_app RECORD;
    v_job RECORD;
    v_emp_id TEXT;
    v_seq INT;
    v_new_filled INT;
    v_new_status TEXT;
    v_dept TEXT;
    v_desig TEXT;
    v_desig_l TEXT;
    v_dept_l TEXT;
    v_role TEXT;
    v_profile_id UUID;
    v_joining DATE;
    v_onb_seq INT;
    v_onb_code TEXT;
    v_tmpl_name TEXT;
    v_onb_id UUID;
    v_tmpl RECORD;
BEGIN
    SELECT * INTO v_cand
    FROM public.recruitment_candidates
    WHERE id = p_candidate_id AND institute_id = p_institute_id AND is_deleted = FALSE
    LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', TRUE, 'status_code', 404, 'detail', 'Candidate not found.');
    END IF;

    SELECT * INTO v_app
    FROM public.recruitment_applications
    WHERE id = p_application_id AND candidate_id = p_candidate_id
      AND institute_id = p_institute_id AND is_deleted = FALSE
    LIMIT 1;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', TRUE, 'status_code', 404, 'detail', 'Application not found for candidate.');
    END IF;

    IF v_app.current_stage = 'Rejected' THEN
        RETURN jsonb_build_object('error', TRUE, 'status_code', 400, 'detail', 'Cannot hire a rejected candidate.');
    END IF;
    IF v_app.current_stage = 'Hired' THEN
        RETURN jsonb_build_object('error', TRUE, 'status_code', 400, 'detail', 'Candidate is already hired.');
    END IF;

    -- Real transactional row lock on job opening
    SELECT * INTO v_job
    FROM public.recruitment_jobs
    WHERE id = v_app.job_id AND institute_id = p_institute_id AND is_deleted = FALSE
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('error', TRUE, 'status_code', 404, 'detail', 'Associated job opening not found.');
    END IF;

    IF v_job.filled_vacancies >= v_job.vacancies AND NOT COALESCE(p_override_vacancy_limit, FALSE) THEN
        RETURN jsonb_build_object(
            'error', TRUE, 'status_code', 400,
            'detail', 'Cannot hire: Job ''' || v_job.job_title || ''' has no remaining vacancies (' ||
                      v_job.filled_vacancies || '/' || v_job.vacancies || ' filled). Provide override authorization to proceed.'
        );
    END IF;

    v_emp_id := NULLIF(BTRIM(COALESCE(p_employee_id, '')), '');
    IF v_emp_id IS NULL THEN
        SELECT COUNT(*)::int + 1 INTO v_seq FROM public.profiles WHERE institute_id = p_institute_id;
        v_emp_id := 'EMP' || LPAD(v_seq::text, 4, '0');
    END IF;

    -- 1. Mark application Hired
    UPDATE public.recruitment_applications
    SET current_stage = 'Hired', stage_status = 'Completed', hired_date = NOW(), updated_at = NOW()
    WHERE id = p_application_id;

    -- 2. Increment filled vacancies
    v_new_filled := v_job.filled_vacancies + 1;
    v_new_status := CASE WHEN v_new_filled >= v_job.vacancies THEN 'Filled' ELSE v_job.publishing_status END;
    UPDATE public.recruitment_jobs
    SET filled_vacancies = v_new_filled, publishing_status = v_new_status, updated_at = NOW()
    WHERE id = v_app.job_id;

    -- 3. Create or link profile safely
    v_dept := COALESCE(NULLIF(p_department, ''), v_job.department);
    v_desig := COALESCE(NULLIF(p_designation, ''), v_job.designation, v_job.job_title);
    v_desig_l := LOWER(COALESCE(v_desig, ''));
    v_dept_l := LOWER(COALESCE(v_dept, ''));

    v_role := CASE
        WHEN v_desig_l LIKE '%director%' THEN 'director'
        WHEN v_desig_l LIKE '%principal%' OR v_desig_l LIKE '%headmaster%' THEN 'principal'
        WHEN v_desig_l LIKE '%administrator%' OR v_desig_l LIKE '%institute admin%' OR v_desig_l LIKE '%super admin%' THEN 'admin'
        WHEN v_dept_l IN ('teaching', 'academics', 'faculty')
             OR v_desig_l ~ '(teacher|lecturer|instructor|faculty|professor)' THEN 'teacher'
        WHEN v_desig_l LIKE '%driver%' THEN 'driver'
        WHEN v_dept_l LIKE '%transport%' OR v_desig_l LIKE '%transport%' THEN 'transport'
        WHEN v_dept_l LIKE '%finance%' OR v_dept_l LIKE '%account%' OR v_desig_l LIKE '%cashier%' THEN 'finance'
        WHEN v_dept_l LIKE '%library%' OR v_desig_l LIKE '%librar%' THEN 'library'
        WHEN v_dept_l LIKE '%security%' OR v_desig_l LIKE '%guard%' THEN 'security'
        WHEN v_dept_l LIKE '%sports%' OR v_desig_l LIKE '%coach%' OR v_desig_l LIKE '%physical education%' THEN 'sports'
        WHEN v_dept_l LIKE '%hr%' OR v_dept_l LIKE '%human resources%' THEN 'hr'
        WHEN v_dept_l LIKE '%hostel%' OR v_desig_l LIKE '%warden%' THEN 'hostel'
        ELSE 'support'
    END;

    SELECT id INTO v_profile_id
    FROM public.profiles
    WHERE institute_id = p_institute_id AND email = v_cand.email
    LIMIT 1;

    IF v_profile_id IS NOT NULL THEN
        UPDATE public.profiles
        SET employee_id = v_emp_id, department = v_dept, designation = v_desig, updated_at = NOW()
        WHERE id = v_profile_id;
    ELSE
        INSERT INTO public.profiles (
            institute_id, user_id, full_name, email, phone, role,
            employee_id, department, designation, qualification, experience_years
        ) VALUES (
            p_institute_id, gen_random_uuid(), v_cand.full_name, v_cand.email, v_cand.phone,
            v_role, v_emp_id, v_dept, v_desig, v_cand.qualification, COALESCE(v_cand.experience_years, 0)::int
        )
        RETURNING id INTO v_profile_id;
    END IF;

    -- 4. Create onboarding record & set-based template docs/tasks
    v_joining := COALESCE(p_joining_date, CURRENT_DATE + 14);
    SELECT COUNT(*)::int + 1 INTO v_onb_seq FROM public.employee_onboarding WHERE institute_id = p_institute_id;
    v_onb_code := 'EMP' || (1300 + v_onb_seq)::text;

    v_tmpl_name := CASE
        WHEN v_dept IN ('Teaching', 'Academics') THEN 'Teaching Staff Onboarding'
        WHEN v_dept IN ('Administration', 'Admin') THEN 'Administrative Staff Onboarding'
        WHEN v_dept LIKE '%Technical%' OR v_dept LIKE '%IT%' OR v_dept LIKE '%Development%' OR v_dept LIKE '%Engineering%' THEN 'IT & Technical Staff Onboarding'
        WHEN v_dept LIKE '%Transport%' THEN 'Transport & Support Staff Onboarding'
        ELSE 'General Staff'
    END;

    INSERT INTO public.employee_onboarding (
        institute_id, candidate_id, employee_profile_id, onboarding_code,
        department, designation, employment_type, stage, status,
        joining_date, expected_joining_date, joining_status, template_name
    ) VALUES (
        p_institute_id, p_candidate_id, v_profile_id, v_onb_code,
        v_dept, v_desig, COALESCE(v_job.employment_type, 'Full-time'),
        'Offer Accepted', 'Pending', v_joining, v_joining, 'Expected', v_tmpl_name
    )
    RETURNING id INTO v_onb_id;

    SELECT default_documents, default_tasks INTO v_tmpl
    FROM public.onboarding_templates
    WHERE institute_id = p_institute_id AND name = v_tmpl_name
    LIMIT 1;

    IF FOUND THEN
        IF jsonb_typeof(v_tmpl.default_documents) = 'array' AND jsonb_array_length(v_tmpl.default_documents) > 0 THEN
            INSERT INTO public.onboarding_documents (
                institute_id, onboarding_id, document_name, required_for, is_mandatory, status
            )
            SELECT
                p_institute_id, v_onb_id,
                COALESCE(NULLIF(d->>'name', ''), NULLIF(d->>'document_name', ''), 'Required Document'),
                COALESCE(NULLIF(d->>'required_for', ''), 'All Employees'),
                COALESCE((d->>'is_mandatory')::boolean, TRUE),
                'Pending'
            FROM jsonb_array_elements(v_tmpl.default_documents) AS d;
        END IF;

        IF jsonb_typeof(v_tmpl.default_tasks) = 'array' AND jsonb_array_length(v_tmpl.default_tasks) > 0 THEN
            INSERT INTO public.onboarding_tasks (
                institute_id, onboarding_id, title, category, assigned_team,
                due_date, priority, is_mandatory, status
            )
            SELECT
                p_institute_id, v_onb_id,
                COALESCE(NULLIF(t->>'title', ''), 'Task'),
                CASE WHEN (t->>'category') IN ('HR', 'IT', 'Administration', 'Department', 'Security') THEN t->>'category' ELSE 'HR' END,
                COALESCE(NULLIF(t->>'assigned_team', ''), 'HR'),
                v_joining + COALESCE(NULLIF(t->>'due_day_offset', '')::int, 3),
                COALESCE(NULLIF(t->>'priority', ''), 'Medium'),
                COALESCE((t->>'is_mandatory')::boolean, TRUE),
                'Pending'
            FROM jsonb_array_elements(v_tmpl.default_tasks) AS t;
        END IF;
    END IF;

    -- 5. Stage history
    INSERT INTO public.recruitment_stage_history (
        institute_id, application_id, candidate_id, from_stage, to_stage, changed_by, notes
    ) VALUES (
        p_institute_id, p_application_id, p_candidate_id, v_app.current_stage, 'Hired',
        p_actor_id, 'Candidate hired successfully'
    );

    RETURN jsonb_build_object(
        'ok', TRUE,
        'profile_id', v_profile_id::text,
        'onboarding_id', v_onb_id::text,
        'employee_id', v_emp_id,
        'application_reference', v_app.application_reference,
        'cand', to_jsonb(v_cand),
        'job', to_jsonb(v_job),
        'job_id', v_app.job_id::text
    );
END;
$function$;


-- ============================================================================
-- 3. Master Control Plane Permission Resolution SP
-- ============================================================================
CREATE OR REPLACE FUNCTION public.fn_master_resolve_role_permissions(
    p_master_user_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $fn$
DECLARE
    v_user RECORD;
    v_allowed TEXT[] := ARRAY[]::TEXT[];
    v_denied  TEXT[] := ARRAY[]::TEXT[];
BEGIN
    SELECT u.id, u.is_company_owner, u.role_id, COALESCE(LOWER(r.code), '') AS role_code
    INTO v_user
    FROM public.master_users u
    LEFT JOIN public.master_roles r ON r.id = u.role_id
    WHERE (u.id = p_master_user_id OR u.auth_user_id = p_master_user_id)
      AND u.deleted_at IS NULL
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', FALSE, 'allowed', '[]'::jsonb, 'denied', '[]'::jsonb);
    END IF;

    IF v_user.is_company_owner THEN
        RETURN jsonb_build_object(
            'found', TRUE,
            'is_company_owner', TRUE,
            'role_code', v_user.role_code,
            'allowed', '["*"]'::jsonb,
            'denied', '[]'::jsonb
        );
    END IF;

    SELECT COALESCE(array_agg(DISTINCT mrp.permission_key), ARRAY[]::TEXT[])
    INTO v_allowed
    FROM public.master_role_permissions mrp
    WHERE mrp.role_id = v_user.role_id;

    SELECT COALESCE(array_agg(DISTINCT o.permission_key), ARRAY[]::TEXT[])
    INTO v_denied
    FROM public.master_user_permission_overrides o
    WHERE o.user_id = v_user.id AND o.effect = 'deny';

    v_allowed := v_allowed || COALESCE((
        SELECT array_agg(DISTINCT o.permission_key)
        FROM public.master_user_permission_overrides o
        WHERE o.user_id = v_user.id AND o.effect = 'allow'
    ), ARRAY[]::TEXT[]);

    RETURN jsonb_build_object(
        'found', TRUE,
        'is_company_owner', FALSE,
        'role_code', v_user.role_code,
        'allowed', to_jsonb(COALESCE(v_allowed, ARRAY[]::TEXT[])),
        'denied', to_jsonb(COALESCE(v_denied, ARRAY[]::TEXT[]))
    );
END;
$fn$;


-- ============================================================================
-- 4. Idempotent Seed of HQ Public Careers Openings (when HQ has 0 active jobs)
-- ============================================================================
DO $$
DECLARE
    v_hq UUID := '00000000-0000-0000-0000-000000000001'::uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.recruitment_jobs
        WHERE institute_id = v_hq AND COALESCE(is_deleted, FALSE) = FALSE
    ) THEN
        INSERT INTO public.recruitment_jobs (
            institute_id, job_title, job_code, department, designation,
            employment_type, vacancies, filled_vacancies, location, campus,
            description, responsibilities, required_skills, preferred_skills,
            qualifications, experience_required, salary_min, salary_max, pay_frequency,
            benefits, job_posting_date, is_resume_required, is_cover_letter_required,
            publishing_status, is_deleted, is_public, slug, work_mode,
            is_salary_public, is_openings_public, is_featured
        ) VALUES
        (
            v_hq,
            'Senior Flutter & Dart Engineer',
            'SHM-DEV-001',
            'Development',
            'Senior Flutter Engineer',
            'Full-time',
            2, 0,
            'Greater Noida / Hybrid (India)',
            'SHAMIIT HQ',
            'Build high-scale multi-tenant SaaS ERP modules, responsive web workspaces, and mobile apps across EduSHAMIIT and proprietary SHAMIIT digital products.',
            'Design reusable Riverpod state architecture, responsive Flutter Web UIs, real-time offline sync, and automated widget/integration test suites.',
            ARRAY['Flutter', 'Dart', 'Riverpod', 'GoRouter', 'REST APIs'],
            ARRAY['WebAssembly', 'CanvasKit Optimization', 'WebSockets'],
            'B.Tech / M.Tech / MCA in Computer Science or equivalent practical experience',
            '3-6 Years',
            1200000, 2200000, 'Annual',
            'Performance Bonus, Health Insurance, Flexible Hybrid Schedule, Upskilling Allowance',
            CURRENT_DATE, TRUE, FALSE,
            'Active', FALSE, TRUE, 'senior-flutter-dart-engineer', 'Hybrid',
            FALSE, TRUE, TRUE
        ),
        (
            v_hq,
            'Python FastAPI & PostgreSQL Architect',
            'SHM-DEV-002',
            'Development',
            'Backend Platform Architect',
            'Full-time',
            2, 0,
            'Greater Noida, India',
            'SHAMIIT HQ',
            'Architect stored-procedure-driven FastAPI microservices, strict multi-tenant RLS/RBAC pipelines, high-throughput background queues, and payment/webhook orchestrators.',
            'Own PL/pgSQL database design, migration safety, zero-trust API authentication, and sub-50ms p95 API latency.',
            ARRAY['Python', 'FastAPI', 'PostgreSQL', 'PL/pgSQL', 'Docker'],
            ARRAY['Redis', 'Supabase', 'Asyncio', 'Prometheus'],
            'B.Tech / M.Tech / BE in Computer Science or IT',
            '4-7 Years',
            1500000, 2600000, 'Annual',
            'Performance Bonus, Health Cover, Learning Stipend, Flexible Hours',
            CURRENT_DATE, TRUE, FALSE,
            'Active', FALSE, TRUE, 'python-fastapi-postgresql-architect', 'Hybrid',
            FALSE, TRUE, TRUE
        ),
        (
            v_hq,
            'AI & LLM Platform Engineer',
            'SHM-AI-003',
            'Development',
            'AI Platform Engineer',
            'Full-time',
            1, 0,
            'Remote / Hybrid (India)',
            'SHAMIIT HQ',
            'Engineer agentic copilots, RAG retrieval pipelines, safe RBAC-gated tool calling, and multi-provider orchestration across Gemini, Grok, and Groq.',
            'Design deterministic tool-calling guardrails, vector indexing, prompt evaluation harnesses, and low-latency streaming assistants.',
            ARRAY['Python', 'LLM Tool Calling', 'RAG', 'PostgreSQL pgvector', 'FastAPI'],
            ARRAY['LangGraph', 'Eval Harnesses', 'Voice & Multimodal AI'],
            'B.Tech / M.Tech or demonstrated portfolio in production AI systems',
            '2-5 Years',
            1400000, 2400000, 'Annual',
            'Remote Flexibility, GPU & API Credits, Performance Incentives',
            CURRENT_DATE, TRUE, FALSE,
            'Active', FALSE, TRUE, 'ai-llm-platform-engineer', 'Remote',
            FALSE, TRUE, TRUE
        ),
        (
            v_hq,
            'UI/UX Product Designer',
            'SHM-DES-004',
            'Design',
            'Product Designer',
            'Full-time',
            1, 0,
            'Greater Noida, India',
            'SHAMIIT HQ',
            'Craft clean, accessible enterprise design systems, interactive prototypes, and high-converting SaaS web journeys across SHAMIIT web & mobile suites.',
            'Own Figma component tokens, user research workflows, responsive tablet/mobile/desktop grids, and engineering design QA.',
            ARRAY['Figma', 'Design Systems', 'UX Research', 'Responsive Web', 'Prototyping'],
            ARRAY['Motion Micro-interactions', 'Flutter Layout Awareness', 'WCAG Accessibility'],
            'B.Des / M.Des / Equivalent design portfolio',
            '2-5 Years',
            900000, 1600000, 'Annual',
            'Flexible Hours, Health Benefits, Design Conference Budget',
            CURRENT_DATE, TRUE, FALSE,
            'Active', FALSE, TRUE, 'ui-ux-product-designer', 'Hybrid',
            FALSE, TRUE, FALSE
        );
    END IF;
END $$;


-- ============================================================================
-- 5. Idempotent Seed of HQ Onboarding Templates (so Hire auto-generates checklist)
-- ============================================================================
DO $$
DECLARE
    v_hq UUID := '00000000-0000-0000-0000-000000000001'::uuid;
    v_docs_common JSONB := '[
        {"name":"Government Photo ID (Aadhaar / Passport)","required_for":"All Employees","is_mandatory":true},
        {"name":"PAN Card & Bank Account Details","required_for":"Payroll","is_mandatory":true},
        {"name":"Signed Offer & Employment Agreement","required_for":"HR Compliance","is_mandatory":true},
        {"name":"Highest Education Certificate","required_for":"Verification","is_mandatory":true}
    ]'::jsonb;
    v_tasks_tech JSONB := '[
        {"title":"Provision Company Email & SSO Access","category":"IT","assigned_team":"IT","due_day_offset":0,"priority":"High","is_mandatory":true},
        {"title":"Assign Engineering GitHub, Vault & Staging Access","category":"Security","assigned_team":"Engineering","due_day_offset":1,"priority":"High","is_mandatory":true},
        {"title":"Complete Information Security & Data Privacy Policy Sign-off","category":"Security","assigned_team":"HR","due_day_offset":3,"priority":"Medium","is_mandatory":true},
        {"title":"Payroll Profile & Tax Declaration Verification","category":"Administration","assigned_team":"Finance","due_day_offset":5,"priority":"Medium","is_mandatory":true}
    ]'::jsonb;
    v_tasks_general JSONB := '[
        {"title":"Provision Company Email & Workspace Profile","category":"IT","assigned_team":"IT","due_day_offset":0,"priority":"High","is_mandatory":true},
        {"title":"Complete Handbook & Workplace Policy Sign-off","category":"HR","assigned_team":"HR","due_day_offset":3,"priority":"Medium","is_mandatory":true},
        {"title":"Department Induction & Role Walkthrough","category":"Department","assigned_team":"Operations","due_day_offset":2,"priority":"Medium","is_mandatory":true},
        {"title":"Payroll Bank & PAN Verification","category":"Administration","assigned_team":"Finance","due_day_offset":5,"priority":"Medium","is_mandatory":true}
    ]'::jsonb;
BEGIN
    DELETE FROM public.onboarding_templates
    WHERE institute_id = v_hq
      AND name IN ('IT & Technical Staff Onboarding', 'General Staff', 'Administrative Staff Onboarding');

    INSERT INTO public.onboarding_templates (institute_id, name, department, description, default_documents, default_tasks, is_active)
    VALUES
        (v_hq, 'IT & Technical Staff Onboarding', 'Development', 'Standard onboarding checklist for Engineering, AI, and IT hires.', v_docs_common, v_tasks_tech, TRUE),
        (v_hq, 'General Staff', 'General', 'Default onboarding checklist across Design, Product, Marketing, and Operations.', v_docs_common, v_tasks_general, TRUE),
        (v_hq, 'Administrative Staff Onboarding', 'Administration', 'Onboarding checklist for Operations and Administration teams.', v_docs_common, v_tasks_general, TRUE);
END $$;
