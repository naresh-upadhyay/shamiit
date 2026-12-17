-- Idempotent migration: switch Master Control Plane DEPARTMENT lookup values & defaults to corporate company departments.
DO $$
DECLARE
    v_dept_key_id UUID;
BEGIN
    SELECT id INTO v_dept_key_id
    FROM public.lookup_keys
    WHERE UPPER(key_code) = 'DEPARTMENT'
      AND deleted_at IS NULL
    LIMIT 1;

    IF v_dept_key_id IS NOT NULL THEN
        -- Soft-delete legacy academic department rows on Master Control Plane
        UPDATE public.lookup_values
        SET deleted_at = NOW(), status = 'INACTIVE', updated_at = NOW()
        WHERE lookup_key_id = v_dept_key_id
          AND deleted_at IS NULL
          AND UPPER(value_code) IN (
              'ACADEMIC', 'ADMINISTRATION', 'MATHEMATICS', 'SCIENCE', 'LANGUAGES',
              'SOCIAL_STUDIES', 'COMPUTER_SCIENCE', 'LIBRARY', 'SPORTS', 'ARTS',
              'TRANSPORT', 'HOSTEL', 'HEALTH_CLINIC', 'MAINTENANCE', 'EXAMINATION',
              'STUDENT_AFFAIRS'
          );

        -- Upsert corporate SHAMIIT departments
        INSERT INTO public.lookup_values (id, lookup_key_id, institute_id, value_code, value_name, sort_order, status, description)
        VALUES
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'ENGINEERING', 'Engineering', 1, 'ACTIVE', 'Platform & product engineering teams'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'OPERATIONS', 'Operations', 2, 'ACTIVE', 'Core company & cloud operations'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'SALES', 'Sales & Partnerships', 3, 'ACTIVE', 'Partner acquisition and enterprise sales'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'CUSTOMER_SUCCESS', 'Customer Success', 4, 'ACTIVE', 'Partner onboarding and customer success'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'FINANCE', 'Finance & Accounts', 5, 'ACTIVE', 'Billing, payroll, and corporate finance'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'HR', 'People & HR', 6, 'ACTIVE', 'Human resources and talent management'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'PRODUCT', 'Product & Design', 7, 'ACTIVE', 'Product management and UI/UX design'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'LEGAL', 'Legal & Compliance', 8, 'ACTIVE', 'DPDP, legal, and compliance governance'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'MARKETING', 'Marketing & Growth', 9, 'ACTIVE', 'Brand marketing and demand generation'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'SECURITY', 'Security & Infrastructure', 10, 'ACTIVE', 'Cloud security and site reliability'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'EXECUTIVE', 'Executive Leadership', 11, 'ACTIVE', 'Company leadership & strategy'),
            (gen_random_uuid(), v_dept_key_id, '00000000-0000-0000-0000-000000000001'::uuid, 'GENERAL', 'General / Unassigned', 12, 'ACTIVE', 'General cross-functional team')
        ON CONFLICT DO NOTHING;
    END IF;

    UPDATE public.profiles
    SET department = 'Operations'
    WHERE LOWER(TRIM(COALESCE(department, ''))) = 'academics';
END $$;
