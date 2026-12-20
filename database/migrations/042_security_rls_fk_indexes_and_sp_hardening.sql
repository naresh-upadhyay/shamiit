-- ============================================================================
-- Migration 042: Security RLS Lockdown, Missing FK Indexes, Log Retention,
--                Users SP v2 (Server Sort & Total), and Website CMS Bootstrap SP
-- ============================================================================

-- 1. Enable Row Level Security + explicit service_role policy on all unprotected public tables
DO $$
DECLARE
    v_tbl TEXT;
    v_tables TEXT[] := ARRAY[
        'central_identities',
        'central_identity_memberships',
        'central_organization_domains',
        'central_organizations',
        'central_service_clients',
        'central_sessions',
        'central_signing_keys',
        'central_webhook_outbox',
        'platform_user_managers',
        'platform_calendar_comments',
        'platform_calendar_event_comments',
        'platform_calendar_rsvps',
        'platform_work_attachments',
        'platform_work_item_links',
        'platform_work_retro_action_items',
        'platform_work_retro_comments',
        'platform_work_retro_entries',
        'platform_work_retro_feedback',
        'platform_work_sprint_availability',
        'platform_work_sprint_blockers',
        'platform_work_sprint_members',
        'platform_work_sprint_retrospectives',
        'platform_work_team_members'
    ];
    v_pol TEXT;
BEGIN
    FOREACH v_tbl IN ARRAY v_tables LOOP
        IF EXISTS (
            SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = v_tbl
        ) THEN
            EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY;', v_tbl);
            v_pol := 'sr_only_' || v_tbl;
            IF NOT EXISTS (
                SELECT 1 FROM pg_policies
                WHERE schemaname = 'public' AND tablename = v_tbl AND policyname = v_pol
            ) THEN
                EXECUTE format(
                    'CREATE POLICY %I ON public.%I FOR ALL TO service_role USING (true) WITH CHECK (true);',
                    v_pol, v_tbl
                );
            END IF;
        END IF;
    END LOOP;
END $$;

-- 2. Create covering leading indexes for all foreign keys in public schema lacking one
DO $$
DECLARE
    rec RECORD;
    v_idx_name TEXT;
    v_col_list TEXT;
BEGIN
    FOR rec IN
        SELECT
            con.conname,
            c.relname AS tbl_name,
            array_agg(a.attname::TEXT ORDER BY u.ord) AS col_names
        FROM pg_constraint con
        JOIN pg_class c ON c.oid = con.conrelid
        JOIN LATERAL unnest(con.conkey) WITH ORDINALITY AS u(attnum, ord) ON TRUE
        JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = u.attnum
        WHERE con.contype = 'f'
          AND con.connamespace = 'public'::regnamespace
          AND NOT EXISTS (
              SELECT 1
              FROM pg_index i
              WHERE i.indrelid = con.conrelid
                AND i.indisvalid
                AND (
                    SELECT array_agg(i.indkey[k] ORDER BY k)
                    FROM generate_series(0, array_length(con.conkey, 1) - 1) AS k
                ) = con.conkey
          )
        GROUP BY con.conname, c.relname
        ORDER BY c.relname, con.conname
    LOOP
        SELECT string_agg(format('%I', cn), ', ') INTO v_col_list FROM unnest(rec.col_names) AS cn;
        v_idx_name := left('idx_fk_' || rec.tbl_name || '_' || array_to_string(rec.col_names, '_'), 55)
                      || '_' || substr(md5(rec.conname), 1, 7);
        EXECUTE format(
            'CREATE INDEX IF NOT EXISTS %I ON public.%I (%s);',
            v_idx_name, rec.tbl_name, v_col_list
        );
    END LOOP;
END $$;

-- 3. Add helpful index on api_request_logs(created_at) and retention prune SP
CREATE INDEX IF NOT EXISTS idx_api_request_logs_created_at
    ON public.api_request_logs (created_at DESC);

CREATE OR REPLACE FUNCTION public.fn_prune_api_request_logs(p_keep_days INTEGER DEFAULT 30)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_deleted INTEGER := 0;
    v_days INTEGER := GREATEST(1, COALESCE(p_keep_days, 30));
BEGIN
    DELETE FROM public.api_request_logs
    WHERE created_at < NOW() - (v_days || ' days')::INTERVAL;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    RETURN v_deleted;
END;
$$;

-- 4. Upgrade compat users list SP: soft-delete filtering, is_platform_owner, dynamic server sort, real total count
CREATE OR REPLACE FUNCTION public.fn_platform_compat_users_list_v2(
    p_q TEXT DEFAULT NULL,
    p_role TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_department TEXT DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_limit INTEGER DEFAULT 200,
    p_offset INTEGER DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_sort_col TEXT := LOWER(COALESCE(NULLIF(TRIM(p_sort_by), ''), 'created_at'));
    v_dir TEXT := CASE WHEN UPPER(COALESCE(p_sort_dir, 'DESC')) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_items JSONB := '[]'::jsonb;
    v_total BIGINT := 0;
BEGIN
    IF v_sort_col NOT IN ('full_name', 'email', 'role', 'department', 'status', 'last_login_at', 'created_at') THEN
        v_sort_col := 'created_at';
    END IF;

    WITH filtered AS (
        SELECT
            pu.id,
            pu.full_name,
            pu.email,
            COALESCE(pu.phone, '') AS phone,
            pu.avatar_url,
            COALESCE(r_top.name, 'platform_support') AS role,
            COALESCE(r_top.display_name, 'Platform Support') AS role_display,
            COALESCE(pu.department, 'Platform Administration') AS department,
            COALESCE(pu.designation, 'Platform Staff') AS designation,
            CASE
                WHEN LOWER(pu.status) = 'active' THEN 'Active'
                WHEN LOWER(pu.status) = 'locked' THEN 'Locked'
                ELSE 'Inactive'
            END AS status,
            (LOWER(pu.status) = 'active') AS is_active,
            COALESCE(pu.is_platform_owner, FALSE) AS is_platform_owner,
            ''::TEXT AS institute_id,
            'SHAMIIT Cloud'::TEXT AS institute_name,
            COALESCE(pu.mfa_enabled, FALSE) AS mfa_enabled,
            pu.last_login_at,
            pu.created_at
        FROM public.platform_users pu
        LEFT JOIN LATERAL (
            SELECT r.id, r.name, r.display_name
            FROM public.platform_user_roles pur
            JOIN public.platform_roles r ON r.id = pur.role_id
            WHERE pur.platform_user_id = pu.id
            ORDER BY r.hierarchy_level ASC
            LIMIT 1
        ) r_top ON TRUE
        WHERE pu.deleted_at IS NULL
          AND (NULLIF(TRIM(p_q), '') IS NULL OR pu.full_name ILIKE '%' || p_q || '%' OR pu.email ILIKE '%' || p_q || '%' OR COALESCE(pu.department,'') ILIKE '%' || p_q || '%')
          AND (NULLIF(TRIM(p_role), '') IS NULL OR LOWER(p_role) = 'all' OR LOWER(COALESCE(r_top.name, '')) = LOWER(p_role))
          AND (NULLIF(TRIM(p_status), '') IS NULL OR LOWER(p_status) = 'all' OR LOWER(pu.status) = LOWER(p_status))
          AND (NULLIF(TRIM(p_department), '') IS NULL OR LOWER(p_department) = 'all' OR LOWER(COALESCE(pu.department, '')) = LOWER(p_department))
    ),
    counted AS (
        SELECT *, COUNT(*) OVER() AS total_cnt
        FROM filtered
    ),
    paged AS (
        SELECT *
        FROM counted
        ORDER BY
            CASE WHEN v_sort_col = 'full_name' AND v_dir = 'ASC' THEN LOWER(full_name) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'full_name' AND v_dir = 'DESC' THEN LOWER(full_name) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'email' AND v_dir = 'ASC' THEN LOWER(email) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'email' AND v_dir = 'DESC' THEN LOWER(email) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'role' AND v_dir = 'ASC' THEN LOWER(role) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'role' AND v_dir = 'DESC' THEN LOWER(role) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'department' AND v_dir = 'ASC' THEN LOWER(department) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'department' AND v_dir = 'DESC' THEN LOWER(department) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'status' AND v_dir = 'ASC' THEN LOWER(status) END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'status' AND v_dir = 'DESC' THEN LOWER(status) END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'last_login_at' AND v_dir = 'ASC' THEN last_login_at END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'last_login_at' AND v_dir = 'DESC' THEN last_login_at END DESC NULLS LAST,
            CASE WHEN v_sort_col = 'created_at' AND v_dir = 'ASC' THEN created_at END ASC NULLS LAST,
            CASE WHEN v_sort_col = 'created_at' AND v_dir = 'DESC' THEN created_at END DESC NULLS LAST,
            created_at DESC
        LIMIT GREATEST(1, LEAST(COALESCE(p_limit, 200), 2000))
        OFFSET GREATEST(0, COALESCE(p_offset, 0))
    )
    SELECT
        COALESCE(MAX(total_cnt), 0),
        COALESCE(jsonb_agg(to_jsonb(paged) - 'total_cnt'), '[]'::jsonb)
    INTO v_total, v_items
    FROM paged;

    RETURN jsonb_build_object('items', v_items, 'total', v_total);
END;
$$;

-- 5. Single-round-trip Stored Procedure for Public Website CMS Bootstrap
CREATE OR REPLACE FUNCTION public.fn_cms_public_bootstrap()
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_settings JSONB := '{}'::jsonb;
    v_pages JSONB := '[]'::jsonb;
    v_products JSONB := '[]'::jsonb;
    v_services JSONB := '[]'::jsonb;
    v_industries JSONB := '[]'::jsonb;
    v_portfolio JSONB := '[]'::jsonb;
    v_faqs JSONB := '[]'::jsonb;
    v_redirects JSONB := '[]'::jsonb;
    v_blogs JSONB := '[]'::jsonb;
    v_legal_docs JSONB := '[]'::jsonb;
    v_testimonials JSONB := '[]'::jsonb;
    v_shop_items JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(jsonb_object_agg(setting_key, value_json), '{}'::jsonb)
    INTO v_settings
    FROM public.website_settings;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'page_key', page_key, 'slug', slug, 'nav_label', nav_label, 'eyebrow', eyebrow,
        'hero_title', hero_title, 'hero_highlight', hero_highlight, 'hero_subtitle', hero_subtitle,
        'primary_cta_label', primary_cta_label, 'primary_cta_href', primary_cta_href,
        'secondary_cta_label', secondary_cta_label, 'secondary_cta_href', secondary_cta_href,
        'hero_image_url', hero_image_url, 'trust_strip', trust_strip, 'sections_json', sections_json,
        'seo_title', seo_title, 'seo_description', seo_description, 'og_image_url', og_image_url,
        'canonical_path', canonical_path, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_pages
    FROM public.website_pages
    WHERE is_published = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'product_key', product_key, 'name', name, 'category', category, 'status', status,
        'tier', tier, 'catalog_group', catalog_group, 'is_purchasable', is_purchasable,
        'href', href, 'external_url', external_url, 'external_label', external_label,
        'short_desc', short_desc, 'full_desc', full_desc, 'features', features,
        'related_links', related_links, 'icon_name', icon_name, 'icon_color', icon_color,
        'theme_class', theme_class, 'badge_class', badge_class, 'image_url', image_url,
        'is_featured', is_featured, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_products
    FROM public.website_products
    WHERE is_active = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'service_key', service_key, 'category_slug', category_slug, 'category_title', category_title,
        'category_eyebrow', category_eyebrow, 'name', name, 'short_desc', short_desc,
        'target_href', target_href, 'icon_name', icon_name, 'icon_color', icon_color,
        'is_featured', is_featured, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_services
    FROM public.website_services
    WHERE is_active = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'industry_key', industry_key, 'title', title, 'short_desc', short_desc,
        'challenges', challenges, 'solutions_text', solutions_text, 'icon_name', icon_name,
        'theme_class', theme_class, 'image_url', image_url, 'related_links', related_links,
        'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_industries
    FROM public.website_industries
    WHERE is_active = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'project_key', project_key, 'title', title, 'category', category, 'tags', tags,
        'status', status, 'short_desc', short_desc, 'outcome_text', outcome_text,
        'tech_stack', tech_stack, 'case_study_url', case_study_url, 'image_url', image_url,
        'is_featured', is_featured, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_portfolio
    FROM public.website_portfolio
    WHERE is_active = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'faq_key', faq_key, 'category', category, 'question', question,
        'answer', answer, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_faqs
    FROM public.website_faqs
    WHERE is_active = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'source_path', source_path, 'target_path', target_path, 'http_status', http_status
    )), '[]'::jsonb)
    INTO v_redirects
    FROM public.website_redirects
    WHERE is_active = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'post_key', post_key, 'slug', slug, 'legacy_path', legacy_path, 'title', title,
        'category', category, 'author_name', author_name, 'published_label', published_label,
        'read_time', read_time, 'excerpt', excerpt, 'content_md', content_md, 'tags', tags,
        'cover_image_url', cover_image_url, 'seo_title', seo_title,
        'seo_description', seo_description, 'is_featured', is_featured, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_blogs
    FROM public.website_blog_posts
    WHERE is_published = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'doc_key', doc_key, 'slug', slug, 'badge', badge, 'title', title, 'subtitle', subtitle,
        'effective_date', effective_date, 'content_md', content_md,
        'seo_title', seo_title, 'seo_description', seo_description, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_legal_docs
    FROM public.website_legal_docs
    WHERE is_published = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'testimonial_key', testimonial_key, 'author_name', author_name, 'author_role', author_role,
        'quote', quote, 'category', category, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_testimonials
    FROM public.website_testimonials
    WHERE is_active = TRUE;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'sku', sku, 'slug', slug, 'product_key', product_key, 'title', title, 'edition', edition,
        'category', category, 'regular_price_inr', regular_price_inr, 'sale_price_inr', sale_price_inr,
        'badge_text', badge_text, 'short_desc', short_desc, 'full_desc', full_desc,
        'features', features, 'license_terms', license_terms, 'activation_steps', activation_steps,
        'image_url', image_url, 'sort_order', sort_order
    ) ORDER BY sort_order ASC), '[]'::jsonb)
    INTO v_shop_items
    FROM public.website_shop_items
    WHERE is_active = TRUE;

    RETURN jsonb_build_object(
        'settings', v_settings,
        'pages', v_pages,
        'products', v_products,
        'services', v_services,
        'industries', v_industries,
        'portfolio', v_portfolio,
        'faqs', v_faqs,
        'redirects', v_redirects,
        'blogs', v_blogs,
        'legal_docs', v_legal_docs,
        'testimonials', v_testimonials,
        'shop_items', v_shop_items
    );
END;
$$;
