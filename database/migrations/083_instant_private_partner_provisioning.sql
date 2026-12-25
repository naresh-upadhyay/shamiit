-- ============================================================================
-- 083_instant_private_partner_provisioning.sql
-- Ensures every newly onboarded institute / partner shadow record in Master
-- immediately receives its own private, isolated baseline setup (zero dummy
-- operational data, zero cross-tenant leakage).
-- Fully idempotent, BOM-free UTF-8 LF.
-- ============================================================================
BEGIN;

CREATE OR REPLACE FUNCTION public.fn_provision_institute_private_workspace(
    p_institute_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_inst RECORD;
    v_ref_prefix TEXT;
    v_seeded TEXT[] := ARRAY[]::TEXT[];
BEGIN
    IF p_institute_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'institute_id is required');
    END IF;

    SELECT id, name, institute_code, institute_email, owner_email, phone, address, branding
    INTO v_inst
    FROM public.institutes
    WHERE id = p_institute_id
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'institute not found');
    END IF;

    v_ref_prefix := UPPER(REGEXP_REPLACE(COALESCE(NULLIF(TRIM(v_inst.institute_code), ''), 'ORG'), '[^A-Z0-9]', '', 'g'));
    IF LENGTH(v_ref_prefix) > 6 THEN
        v_ref_prefix := SUBSTRING(v_ref_prefix FROM 1 FOR 6);
    END IF;
    IF v_ref_prefix = '' THEN
        v_ref_prefix := 'ORG';
    END IF;

    -- 1. Lookup Keys & Values (base + additional)
    BEGIN
        PERFORM public.fn_seed_system_lookup_keys_for_institute(p_institute_id);
        PERFORM public.fn_seed_additional_system_lookups_for_institute(p_institute_id);
        v_seeded := array_append(v_seeded, 'lookup_keys');
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING '[master_provision_inst] lookup_keys inst=% err=%', p_institute_id, SQLERRM;
    END;

    -- 2. Private system_configurations (real organization metadata)
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM public.system_configurations WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.system_configurations (
                institute_id, system_name, system_title,
                contact_email, contact_phone, contact_address,
                login_page_message, appearance_settings
            ) VALUES (
                p_institute_id,
                COALESCE(NULLIF(TRIM(v_inst.name), ''), 'SHAMIIT Workspace'),
                COALESCE(NULLIF(TRIM(v_inst.name), ''), 'SHAMIIT') || ' Portal',
                COALESCE(NULLIF(TRIM(v_inst.institute_email), ''), NULLIF(TRIM(v_inst.owner_email), ''), ''),
                COALESCE(NULLIF(TRIM(v_inst.phone), ''), ''),
                COALESCE(NULLIF(TRIM(v_inst.address), ''), ''),
                'Welcome to ' || COALESCE(NULLIF(TRIM(v_inst.name), ''), 'SHAMIIT') || '. Please sign in with your credentials.',
                COALESCE(v_inst.branding, '{}'::jsonb)
            );
            v_seeded := array_append(v_seeded, 'system_configurations');
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING '[master_provision_inst] system_configurations inst=% err=%', p_institute_id, SQLERRM;
    END;

    -- 3. Default Calendars & Work Boards
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM public.calendars WHERE institute_id = p_institute_id AND deleted_at IS NULL) THEN
            INSERT INTO public.calendars (
                institute_id, name, description, color, type, is_system, is_default, visibility
            ) VALUES
            (p_institute_id, 'Organization Calendar', 'Schedules, milestones, and operational events.', '#10B981', 'institute_events', TRUE, TRUE, 'institution_wide'),
            (p_institute_id, 'Partner & Rollout Calendar', 'Go-lives, renewals, and compliance reviews.', '#6366F1', 'operations', TRUE, FALSE, 'institution_wide');
            v_seeded := array_append(v_seeded, 'calendars');
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING '[master_provision_inst] calendars inst=% err=%', p_institute_id, SQLERRM;
    END;

    BEGIN
        IF NOT EXISTS (SELECT 1 FROM public.work_boards WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.work_boards (
                institute_id, name, code, description, board_type, is_active
            ) VALUES
            (p_institute_id, 'Operations Work Board', 'OPS', 'Daily operations and delivery tracker.', 'KANBAN', TRUE)
            ON CONFLICT (institute_id, code) DO NOTHING;
            v_seeded := array_append(v_seeded, 'work_boards');
        END IF;
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING '[master_provision_inst] work_boards inst=% err=%', p_institute_id, SQLERRM;
    END;

    -- 4. Baseline Settings (attendance, payment, LMS, XP, live class, space booking, broadcast)
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM public.attendance_settings WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.attendance_settings (institute_id) VALUES (p_institute_id);
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.institution_payment_settings WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.institution_payment_settings (
                institute_id, online_collection_enabled, base_currency,
                institution_display_name, reference_prefix, receipt_prefix
            ) VALUES (
                p_institute_id, FALSE, 'INR',
                COALESCE(NULLIF(TRIM(v_inst.name), ''), 'SHAMIIT'),
                v_ref_prefix || '-PAY-',
                v_ref_prefix || '-RCP-'
            );
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.lms_studio_settings WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.lms_studio_settings (institute_id) VALUES (p_institute_id);
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.xp_module_settings WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.xp_module_settings (institute_id) VALUES (p_institute_id);
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.live_class_settings WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.live_class_settings (institute_id) VALUES (p_institute_id);
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.live_class_recording_settings WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.live_class_recording_settings (institute_id) VALUES (p_institute_id);
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.space_booking_settings WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.space_booking_settings (institute_id) VALUES (p_institute_id);
        END IF;
        IF NOT EXISTS (SELECT 1 FROM public.broadcast_settings WHERE institute_id = p_institute_id) THEN
            INSERT INTO public.broadcast_settings (
                institute_id, legacy_inst_num, custom_stream_key
            ) VALUES (
                p_institute_id,
                GREATEST((('x' || substr(md5(p_institute_id::text), 1, 7))::bit(28)::int), 10000),
                'sk_' || replace(gen_random_uuid()::text, '-', '')
            )
            ON CONFLICT DO NOTHING;
        END IF;
        v_seeded := array_append(v_seeded, 'module_settings');
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING '[master_provision_inst] module_settings inst=% err=%', p_institute_id, SQLERRM;
    END;

    -- 5. Starter HR Training Categories & XP Levels
    BEGIN
        INSERT INTO public.hr_training_categories (
            institute_id, code, name, description, icon, color_hex, is_system
        ) VALUES
        (p_institute_id, 'SAFETY', 'Safety & Compliance', 'Workplace safety and regulatory compliance.', 'health_and_safety', '#EF4444', TRUE),
        (p_institute_id, 'TECHNICAL', 'Technical & IT Skills', 'Digital tools, security, and platform workflows.', 'computer', '#6366F1', TRUE),
        (p_institute_id, 'LEADERSHIP', 'Leadership & Management', 'Team leadership and operations.', 'groups', '#8B5CF6', TRUE),
        (p_institute_id, 'ONBOARDING', 'Employee Onboarding', 'New-hire orientation and policies.', 'badge', '#10B981', TRUE)
        ON CONFLICT (institute_id, code) DO NOTHING;

        INSERT INTO public.xp_levels (
            institute_id, recipient_type_code, level_number, level_name, min_xp, max_xp, badge_icon, badge_color, is_active
        ) VALUES
        (p_institute_id, 'TEACHER', 1, 'Bronze', 0, 1499, 'military_tech', '#94A3B8', TRUE),
        (p_institute_id, 'TEACHER', 2, 'Silver', 1500, 2999, 'military_tech', '#3B82F6', TRUE),
        (p_institute_id, 'TEACHER', 3, 'Gold', 3000, 4499, 'workspace_premium', '#F59E0B', TRUE),
        (p_institute_id, 'TEACHER', 4, 'Platinum', 4500, NULL, 'emoji_events', '#8B5CF6', TRUE),
        (p_institute_id, 'NON_TEACHING_STAFF', 1, 'Bronze', 0, 1499, 'military_tech', '#94A3B8', TRUE),
        (p_institute_id, 'NON_TEACHING_STAFF', 2, 'Silver', 1500, 2999, 'military_tech', '#3B82F6', TRUE),
        (p_institute_id, 'NON_TEACHING_STAFF', 3, 'Gold', 3000, 4499, 'workspace_premium', '#F59E0B', TRUE),
        (p_institute_id, 'NON_TEACHING_STAFF', 4, 'Platinum', 4500, NULL, 'emoji_events', '#8B5CF6', TRUE),
        (p_institute_id, 'INSTITUTION', 1, 'Emerging Organization', 0, 49999, 'school', '#94A3B8', TRUE),
        (p_institute_id, 'INSTITUTION', 2, 'Progressive Organization', 50000, 119999, 'account_balance', '#3B82F6', TRUE),
        (p_institute_id, 'INSTITUTION', 3, 'Premier Organization', 120000, NULL, 'emoji_events', '#8B5CF6', TRUE)
        ON CONFLICT (institute_id, recipient_type_code, level_number) DO NOTHING;
        v_seeded := array_append(v_seeded, 'starter_catalogs');
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING '[master_provision_inst] starter_catalogs inst=% err=%', p_institute_id, SQLERRM;
    END;

    RETURN jsonb_build_object(
        'success', TRUE,
        'institute_id', p_institute_id,
        'seeded', to_jsonb(v_seeded)
    );
END;
$$;

-- Upgrade AFTER INSERT trigger on Master's public.institutes
CREATE OR REPLACE FUNCTION public.fn_trg_auto_seed_institute_system_lookups()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    PERFORM public.fn_provision_institute_private_workspace(NEW.id);
    RETURN NEW;
EXCEPTION WHEN OTHERS THEN
    RAISE WARNING '[master_auto_provision_inst] inst=% error=%', NEW.id, SQLERRM;
    RETURN NEW;
END;
$$;

-- Backfill all existing active institutes in Master
DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN SELECT id FROM public.institutes WHERE deleted_at IS NULL LOOP
        PERFORM public.fn_provision_institute_private_workspace(r.id);
    END LOOP;
END $$;

COMMIT;
