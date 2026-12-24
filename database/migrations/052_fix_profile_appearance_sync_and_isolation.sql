-- ============================================================================
-- Migration 052: Harden Platform Compat Profile Appearance Parsing & Sync
-- ============================================================================
-- Ensures `fn_platform_compat_update_my_profile` safely parses numeric zoom and
-- boolean scrollbar fields (never crashing on blank/null strings and never
-- resetting omitted fields), and keeps `platform_users`, `master_users`, and
-- `profiles` strictly in sync only for explicitly updated appearance fields.

BEGIN;

CREATE OR REPLACE FUNCTION public.fn_platform_compat_update_my_profile(p_user_id uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_full_name TEXT := NULLIF(COALESCE(p_payload->>'full_name', p_payload->>'fullName', ''), '');
    v_phone TEXT := COALESCE(p_payload->>'phone', NULL);
    v_avatar TEXT := NULLIF(COALESCE(p_payload->>'avatar_url', p_payload->>'avatarUrl', ''), '');
    v_bio TEXT := p_payload->>'bio';
    v_dob TEXT := COALESCE(p_payload->>'date_of_birth', p_payload->>'dateOfBirth');
    v_gender TEXT := p_payload->>'gender';
    v_blood TEXT := COALESCE(p_payload->>'blood_group', p_payload->>'bloodGroup');
    v_nat TEXT := p_payload->>'nationality';
    v_rel TEXT := p_payload->>'religion';
    v_cat TEXT := p_payload->>'category';
    v_lang TEXT := COALESCE(p_payload->>'preferred_language', p_payload->>'preferredLanguage', p_payload->>'language');
    v_tz TEXT := p_payload->>'timezone';
    v_theme TEXT := NULLIF(TRIM(COALESCE(p_payload->>'preferred_theme', p_payload->>'preferredTheme', '')), '');
    v_color TEXT := NULLIF(TRIM(COALESCE(p_payload->>'preferred_primary_color', p_payload->>'preferredPrimaryColor', '')), '');
    v_raw_zoom TEXT := NULLIF(TRIM(COALESCE(p_payload->>'preferred_zoom_scale', p_payload->>'preferredZoomScale', '')), '');
    v_zoom NUMERIC(4,2) := CASE
        WHEN v_raw_zoom IS NOT NULL AND v_raw_zoom ~ '^[0-9]+(\.[0-9]+)?$'
        THEN LEAST(1.50, GREATEST(0.50, ROUND(v_raw_zoom::NUMERIC, 2)))
        ELSE NULL
    END;
    v_raw_hide_hbar TEXT := LOWER(NULLIF(TRIM(COALESCE(p_payload->>'preferred_hide_horizontal_scrollbar', p_payload->>'preferredHideHorizontalScrollbar', '')), ''));
    v_hide_hbar BOOLEAN := CASE
        WHEN v_raw_hide_hbar IN ('true', '1', 'yes') THEN TRUE
        WHEN v_raw_hide_hbar IN ('false', '0', 'no') THEN FALSE
        ELSE NULL
    END;
    v_addr TEXT := p_payload->>'address';
    v_addr1 TEXT := COALESCE(p_payload->>'address_line1', p_payload->>'addressLine1');
    v_addr2 TEXT := COALESCE(p_payload->>'address_line2', p_payload->>'addressLine2');
    v_city TEXT := p_payload->>'city';
    v_state TEXT := p_payload->>'state';
    v_pin TEXT := p_payload->>'pincode';
    v_country TEXT := p_payload->>'country';
    v_alt_email TEXT := COALESCE(p_payload->>'alternative_email', p_payload->>'alternativeEmail');
    v_alt_phone TEXT := COALESCE(p_payload->>'alternative_phone', p_payload->>'alternativePhone');
    v_em_name TEXT := COALESCE(p_payload->>'emergency_contact_name', p_payload->>'emergencyContactName');
    v_em_rel TEXT := COALESCE(p_payload->>'emergency_contact_relation', p_payload->>'emergencyContactRelation');
    v_em_phone TEXT := COALESCE(p_payload->>'emergency_contact_phone', p_payload->>'emergencyContactPhone');
    v_em_notif BOOLEAN := COALESCE((p_payload->>'email_notifications')::BOOLEAN, (p_payload->>'emailNotifications')::BOOLEAN);
    v_sms BOOLEAN := COALESCE((p_payload->>'sms_alerts')::BOOLEAN, (p_payload->>'smsAlerts')::BOOLEAN);
    v_push BOOLEAN := COALESCE((p_payload->>'push_notifications')::BOOLEAN, (p_payload->>'pushNotifications')::BOOLEAN);
    v_weekly BOOLEAN := COALESCE((p_payload->>'weekly_reports')::BOOLEAN, (p_payload->>'weeklyReports')::BOOLEAN);
    v_email TEXT;
BEGIN
    UPDATE public.platform_users SET
        full_name = COALESCE(v_full_name, full_name),
        phone = COALESCE(v_phone, phone),
        avatar_url = COALESCE(v_avatar, avatar_url),
        bio = COALESCE(v_bio, bio),
        date_of_birth = COALESCE(v_dob, date_of_birth),
        gender = COALESCE(v_gender, gender),
        blood_group = COALESCE(v_blood, blood_group),
        nationality = COALESCE(v_nat, nationality),
        religion = COALESCE(v_rel, religion),
        category = COALESCE(v_cat, category),
        language = COALESCE(v_lang, language),
        timezone = COALESCE(v_tz, timezone),
        preferred_theme = COALESCE(v_theme, preferred_theme),
        preferred_primary_color = COALESCE(v_color, preferred_primary_color),
        preferred_zoom_scale = COALESCE(v_zoom, preferred_zoom_scale),
        preferred_hide_horizontal_scrollbar = COALESCE(v_hide_hbar, preferred_hide_horizontal_scrollbar),
        address = COALESCE(v_addr, address),
        address_line1 = COALESCE(v_addr1, address_line1),
        address_line2 = COALESCE(v_addr2, address_line2),
        city = COALESCE(v_city, city),
        state = COALESCE(v_state, state),
        pincode = COALESCE(v_pin, pincode),
        country = COALESCE(v_country, country),
        alternative_email = COALESCE(v_alt_email, alternative_email),
        alternative_phone = COALESCE(v_alt_phone, alternative_phone),
        emergency_contact_name = COALESCE(v_em_name, emergency_contact_name),
        emergency_contact_relation = COALESCE(v_em_rel, emergency_contact_relation),
        emergency_contact_phone = COALESCE(v_em_phone, emergency_contact_phone),
        email_notifications = COALESCE(v_em_notif, email_notifications),
        sms_alerts = COALESCE(v_sms, sms_alerts),
        push_notifications = COALESCE(v_push, push_notifications),
        weekly_reports = COALESCE(v_weekly, weekly_reports),
        updated_at = NOW()
    WHERE id = p_user_id
    RETURNING email INTO v_email;

    -- Keep matching master_users / profiles row in sync only for explicitly updated appearance prefs
    IF v_theme IS NOT NULL OR v_color IS NOT NULL OR v_zoom IS NOT NULL OR v_hide_hbar IS NOT NULL THEN
        UPDATE public.master_users
        SET preferred_theme = COALESCE(v_theme, preferred_theme),
            preferred_primary_color = COALESCE(v_color, preferred_primary_color),
            preferred_zoom_scale = COALESCE(v_zoom, preferred_zoom_scale),
            preferred_hide_horizontal_scrollbar = COALESCE(v_hide_hbar, preferred_hide_horizontal_scrollbar),
            updated_at = NOW()
        WHERE auth_user_id = p_user_id
           OR id = p_user_id
           OR (v_email IS NOT NULL AND LOWER(email) = LOWER(v_email));

        UPDATE public.profiles
        SET preferred_theme = COALESCE(v_theme, preferred_theme),
            preferred_primary_color = COALESCE(v_color, preferred_primary_color),
            preferred_zoom_scale = COALESCE(v_zoom, preferred_zoom_scale),
            preferred_hide_horizontal_scrollbar = COALESCE(v_hide_hbar, preferred_hide_horizontal_scrollbar),
            updated_at = NOW()
        WHERE id = p_user_id
           OR (v_email IS NOT NULL AND LOWER(email) = LOWER(v_email));
    END IF;

    RETURN public.fn_platform_compat_my_profile(p_user_id);
END;
$function$;

COMMIT;
