-- ============================================================================
-- Migration 097: Corporate SHAMIIT Announcements, Configurable Categories,
-- Product/Division Associations, Rich Media/SEO, and Subscriber Verification
-- ============================================================================
BEGIN;

-- 1. Extend platform_announcements with featured flag, product/division tags,
--    rich media (video + attachments), and per-announcement SEO metadata
ALTER TABLE public.platform_announcements
    ADD COLUMN IF NOT EXISTS is_featured BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS division_tags JSONB NOT NULL DEFAULT '["corporate"]'::jsonb,
    ADD COLUMN IF NOT EXISTS video_url TEXT,
    ADD COLUMN IF NOT EXISTS attachments JSONB NOT NULL DEFAULT '[]'::jsonb,
    ADD COLUMN IF NOT EXISTS seo_title TEXT,
    ADD COLUMN IF NOT EXISTS seo_description TEXT,
    ADD COLUMN IF NOT EXISTS seo_keywords TEXT;

CREATE INDEX IF NOT EXISTS idx_platform_announcements_featured_feed
    ON public.platform_announcements (is_public, status, is_featured DESC, is_pinned DESC, COALESCE(published_at, created_at) DESC);

CREATE INDEX IF NOT EXISTS idx_platform_announcements_division_tags_gin
    ON public.platform_announcements USING GIN (division_tags);

-- 2. Extend website_newsletter_subscribers with consent & verification lifecycle
ALTER TABLE public.website_newsletter_subscribers
    ADD COLUMN IF NOT EXISTS consent_given BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS consent_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS verification_token TEXT NOT NULL DEFAULT REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
    ADD COLUMN IF NOT EXISTS is_verified BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS verified_at TIMESTAMPTZ;

ALTER TABLE public.website_newsletter_subscribers
    ALTER COLUMN verification_token SET DEFAULT REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');

UPDATE public.website_newsletter_subscribers
SET verification_token = REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')
WHERE COALESCE(BTRIM(verification_token), '') = '';

UPDATE public.website_newsletter_subscribers
SET is_verified = TRUE,
    verified_at = COALESCE(verified_at, created_at, NOW()),
    consent_at = COALESCE(consent_at, created_at, NOW())
WHERE LOWER(COALESCE(status, '')) = 'subscribed' AND is_verified = FALSE;

CREATE UNIQUE INDEX IF NOT EXISTS uq_website_newsletter_verify_token
    ON public.website_newsletter_subscribers (verification_token);

-- 3. Seed 10 Admin-Configurable Categories, Business Divisions & Pending Verification status
DO $$
DECLARE
    r RECORD;
    v_key_id UUID;
BEGIN
    -- Normalize earlier category value names/codes smoothly while keeping backward compatibility
    FOR r IN SELECT * FROM (VALUES
        -- 10 Recommended Corporate Categories
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'company_news', 'Company News', 10, 'Corporate milestones, organizational announcements & strategic direction'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'product_launches', 'Product Launches', 20, 'New platforms, modules, services & major releases'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'product_updates', 'Product Updates', 30, 'Feature enhancements, SaaS upgrades & changelogs'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'partnerships', 'Partnerships & Collaborations', 40, 'Strategic partner networks, institutions & ecosystem alliances'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'events', 'Events & Webinars', 50, 'Conferences, summits, workshops, expos & live webinars'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'awards', 'Awards & Achievements', 60, 'Industry recognitions, certifications & milestone achievements'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'careers', 'Careers & Recruitment', 70, 'Hiring drives, fellowship announcements & team growth'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'press_releases', 'Press Releases', 80, 'Official media releases & executive statements'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'important_notices', 'Important Notices', 90, 'Critical advisories, SLA updates, security & policy notices'),
        ('ANNOUNCEMENT_CATEGORY', 'Announcement Categories', 'Categories for SHAMIIT corporate & product announcements.', 'campaign_outlined', 'technology', 'Technology & Innovation', 100, 'Applied AI R&D, architecture engineering & deep-tech breakthroughs'),

        -- Multi-product & Business Divisions under SHAMIIT
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'corporate', 'SHAMIIT Corporate (Organization-Wide)', 10, 'All-company corporate announcements across SHAMIIT'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'edushamiit', 'EduSHAMIIT Cloud ERP', 20, 'Multi-tenant cloud education & partner ecosystem'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'apna_school', 'Apna School', 30, 'Streamlined lifetime school management suite'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'meri_gym', 'Meri Gym', 40, 'Fitness club & membership platform'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'apni_coaching', 'Apni Coaching', 50, 'Coaching center & batch management solution'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'kisan_mitra', 'Kisan Mitra AI', 60, 'AgriTech AI advisory & farmer intelligence platform'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'offcampuscareer', 'Offcampuscareer', 70, 'Career discovery & placement technology portal'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'parth_ai', 'Parth AI (R&D)', 80, 'Agentic workflows & applied AI research desk'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'shamiit_games', 'SHAMIIT Games', 90, 'Interactive desktop & mobile gaming division'),
        ('SHAMIIT_BUSINESS_DIVISION', 'SHAMIIT Business Divisions & Products', 'Associate corporate announcements with specific SHAMIIT products or organization-wide initiatives.', 'view_in_ar_outlined', 'custom_ai', 'Custom Software & AI Services', 100, 'Enterprise software engineering & cloud consulting'),

        -- Subscriber Verification State
        ('SUBSCRIBER_STATUS', 'Public Subscriber Status', 'Subscription lifecycle status for announcement email alerts.', 'mark_email_read_outlined', 'pending_verification', 'Pending Verification', 15, 'Awaiting subscriber email opt-in confirmation')
    ) AS t(key_code, key_name, key_desc, icon, value_code, value_name, sort_order, val_desc)
    LOOP
        SELECT k.id INTO v_key_id
        FROM public.platform_lookup_keys k
        WHERE UPPER(k.key_code) = UPPER(r.key_code) AND k.deleted_at IS NULL
        LIMIT 1;

        IF v_key_id IS NULL THEN
            INSERT INTO public.platform_lookup_keys (key_code, key_name, description, icon, is_system, key_type, status)
            VALUES (r.key_code, r.key_name, r.key_desc, r.icon, TRUE, 'SYSTEM', 'ACTIVE')
            RETURNING id INTO v_key_id;
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM public.platform_lookup_values v
            WHERE v.lookup_key_id = v_key_id
              AND v.deleted_at IS NULL
              AND LOWER(BTRIM(v.value_code)) = LOWER(BTRIM(r.value_code))
        ) THEN
            INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, sort_order, description, status)
            VALUES (v_key_id, r.value_code, r.value_name, r.sort_order, r.val_desc, 'ACTIVE');
        END IF;
    END LOOP;

    -- De-duplicate older singular aliases in ANNOUNCEMENT_CATEGORY so Portal dropdowns & filter tabs stay clean
    SELECT k.id INTO v_key_id
    FROM public.platform_lookup_keys k
    WHERE UPPER(k.key_code) = 'ANNOUNCEMENT_CATEGORY' AND k.deleted_at IS NULL
    LIMIT 1;
    IF v_key_id IS NOT NULL THEN
        UPDATE public.platform_lookup_values
        SET status = 'INACTIVE', deleted_at = NOW(), updated_at = NOW()
        WHERE lookup_key_id = v_key_id
          AND deleted_at IS NULL
          AND LOWER(BTRIM(value_code)) IN ('product_launch', 'company_update', 'partnership', 'event', 'important_notice');
    END IF;
END $$;

-- 4. Update website_pages['announcements'] with full corporate multi-product CMS defaults
UPDATE public.website_pages
SET hero_subtitle = 'Stay updated with official SHAMIIT corporate news, product launches, EduSHAMIIT & SaaS updates, strategic partnerships, webinars, and important notices across all divisions.',
    seo_title = 'Public Announcements & Corporate Newsroom | SHAMIIT',
    seo_description = 'Centralized SHAMIIT corporate newsroom covering company news, product launches across EduSHAMIIT, Apna School, Kisan Mitra, Offcampuscareer & AI services, strategic partnerships, events, and important notices.',
    sections_json = COALESCE(sections_json, '{}'::jsonb) || jsonb_build_object(
        'featured_section_title', 'Featured Announcements',
        'show_featured_section', TRUE,
        'show_division_filter', TRUE,
        'require_subscription_consent', TRUE,
        'require_double_opt_in', TRUE,
        'consent_label', 'I agree to receive official SHAMIIT announcement emails and accept the Privacy Policy.',
        'subscribe_subtitle', 'Subscribe for SHAMIIT corporate news, product launches, partnerships, and event alerts across our platforms.',
        'category_tabs', '[
            {"code": "all", "slug": "", "label": "All Announcements", "icon": "apps"},
            {"code": "product_launches", "slug": "product-launches", "label": "Product & Launches", "icon": "rocket_launch"},
            {"code": "company_updates", "slug": "company-updates", "label": "Company Updates", "icon": "campaign"},
            {"code": "partnerships", "slug": "partnerships", "label": "Partnerships", "icon": "handshake"},
            {"code": "events", "slug": "events", "label": "Events", "icon": "event"},
            {"code": "important_notices", "slug": "important-notices", "label": "Important Notices", "icon": "info"}
        ]'::jsonb
    ),
    updated_at = NOW()
WHERE page_key = 'announcements';

-- 5. Helper to normalize URL category slugs & singular/plural aliases when querying
CREATE OR REPLACE FUNCTION public.fn_normalize_announcement_categories(p_raw TEXT)
RETURNS TEXT[]
LANGUAGE plpgsql
IMMUTABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_norm TEXT := LOWER(REGEXP_REPLACE(BTRIM(COALESCE(p_raw, '')), '[- ]+', '_', 'g'));
BEGIN
    IF v_norm = '' OR v_norm IN ('all', 'all_announcements') THEN
        RETURN NULL;
    END IF;
    IF v_norm IN ('product_launch', 'product_launches') THEN
        RETURN ARRAY['product_launches', 'product_launch'];
    ELSIF v_norm IN ('company_update', 'company_updates', 'company_news') THEN
        RETURN ARRAY['company_news', 'company_update', 'company_updates'];
    ELSIF v_norm IN ('product_update', 'product_updates') THEN
        RETURN ARRAY['product_updates', 'product_update'];
    ELSIF v_norm IN ('partnership', 'partnerships', 'partnerships_collaborations') THEN
        RETURN ARRAY['partnerships', 'partnership'];
    ELSIF v_norm IN ('event', 'events', 'events_webinars') THEN
        RETURN ARRAY['events', 'event'];
    ELSIF v_norm IN ('important_notice', 'important_notices') THEN
        RETURN ARRAY['important_notices', 'important_notice'];
    ELSIF v_norm IN ('award', 'awards', 'awards_achievements') THEN
        RETURN ARRAY['awards', 'awards_achievements'];
    ELSIF v_norm IN ('career', 'careers', 'careers_recruitment') THEN
        RETURN ARRAY['careers', 'careers_recruitment'];
    ELSIF v_norm IN ('press_release', 'press_releases') THEN
        RETURN ARRAY['press_releases', 'press_release'];
    ELSIF v_norm IN ('technology', 'technology_innovation') THEN
        RETURN ARRAY['technology', 'technology_innovation'];
    END IF;
    RETURN ARRAY[v_norm];
END;
$$;

-- 6. Upgrade fn_platform_list_announcements to support category alias matching & division filtering
DROP FUNCTION IF EXISTS public.fn_platform_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER, TEXT, TEXT, BOOLEAN);
CREATE OR REPLACE FUNCTION public.fn_platform_list_announcements(
    p_search TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_priority TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 20,
    p_sort_by TEXT DEFAULT 'created_at',
    p_sort_dir TEXT DEFAULT 'DESC',
    p_is_public BOOLEAN DEFAULT NULL,
    p_division TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_sb TEXT := COALESCE(NULLIF(LOWER(TRIM(COALESCE(p_sort_by, ''))), ''), 'created_at');
    v_sd TEXT := CASE WHEN UPPER(TRIM(COALESCE(p_sort_dir, 'DESC'))) = 'ASC' THEN 'ASC' ELSE 'DESC' END;
    v_cats TEXT[] := public.fn_normalize_announcement_categories(p_category);
    v_div TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_division, '')), ''));
    v_total INT := 0;
    v_items JSONB;
BEGIN
    IF v_div IN ('all', 'all divisions', 'all_divisions') THEN v_div := NULL; END IF;

    SELECT COUNT(*) INTO v_total
    FROM public.platform_announcements a
    WHERE (p_search IS NULL OR BTRIM(p_search) = '' OR a.title ILIKE '%' || BTRIM(p_search) || '%' OR a.body ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(a.summary, '') ILIKE '%' || BTRIM(p_search) || '%')
      AND (v_cats IS NULL OR LOWER(a.category) = ANY(v_cats))
      AND (p_priority IS NULL OR LOWER(BTRIM(p_priority)) IN ('all', 'all priority', '') OR LOWER(a.priority) = LOWER(BTRIM(p_priority)))
      AND (p_status IS NULL OR LOWER(BTRIM(p_status)) IN ('all', 'all status', '') OR LOWER(a.status) = LOWER(BTRIM(p_status)))
      AND (p_is_public IS NULL OR a.is_public = p_is_public)
      AND (v_div IS NULL OR COALESCE(a.division_tags, '["corporate"]'::jsonb) @> jsonb_build_array(v_div));

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT a.*,
               pu.full_name AS author_name,
               COALESCE(a.metadata -> 'audience', CASE WHEN a.is_public THEN '["public"]'::jsonb ELSE jsonb_build_array(a.target_scope) END) AS audience_list
        FROM public.platform_announcements a
        LEFT JOIN public.platform_users pu ON pu.id = a.created_by
        WHERE (p_search IS NULL OR BTRIM(p_search) = '' OR a.title ILIKE '%' || BTRIM(p_search) || '%' OR a.body ILIKE '%' || BTRIM(p_search) || '%' OR COALESCE(a.summary, '') ILIKE '%' || BTRIM(p_search) || '%')
          AND (v_cats IS NULL OR LOWER(a.category) = ANY(v_cats))
          AND (p_priority IS NULL OR LOWER(BTRIM(p_priority)) IN ('all', 'all priority', '') OR LOWER(a.priority) = LOWER(BTRIM(p_priority)))
          AND (p_status IS NULL OR LOWER(BTRIM(p_status)) IN ('all', 'all status', '') OR LOWER(a.status) = LOWER(BTRIM(p_status)))
          AND (p_is_public IS NULL OR a.is_public = p_is_public)
          AND (v_div IS NULL OR COALESCE(a.division_tags, '["corporate"]'::jsonb) @> jsonb_build_array(v_div))
        ORDER BY
            a.is_featured DESC,
            a.is_pinned DESC,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'title' THEN LOWER(COALESCE(a.title, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'title' THEN LOWER(COALESCE(a.title, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'category' THEN LOWER(COALESCE(a.category, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'category' THEN LOWER(COALESCE(a.category, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'priority' THEN LOWER(COALESCE(a.priority, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'priority' THEN LOWER(COALESCE(a.priority, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'status' THEN LOWER(COALESCE(a.status, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'status' THEN LOWER(COALESCE(a.status, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'target_scope' THEN LOWER(COALESCE(a.target_scope, '')) END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'target_scope' THEN LOWER(COALESCE(a.target_scope, '')) END DESC NULLS LAST,
            CASE WHEN v_sd = 'ASC' AND v_sb = 'created_at' THEN a.created_at END ASC NULLS LAST,
            CASE WHEN v_sd = 'DESC' AND v_sb = 'created_at' THEN a.created_at END DESC NULLS LAST,
            a.created_at DESC
        LIMIT GREATEST(COALESCE(p_page_size, 20), 1)
        OFFSET GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 20), 1)
    ) t;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', p_page,
        'page_size', p_page_size
    );
END;
$$;

-- 7. Upgrade fn_platform_upsert_announcement_ext with featured, divisions, video, attachments & SEO
DROP FUNCTION IF EXISTS public.fn_platform_upsert_announcement_ext(UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID[], TIMESTAMPTZ, TIMESTAMPTZ, UUID, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN, JSONB);
CREATE OR REPLACE FUNCTION public.fn_platform_upsert_announcement_ext(
    p_id UUID DEFAULT NULL,
    p_title TEXT DEFAULT NULL,
    p_body TEXT DEFAULT NULL,
    p_category TEXT DEFAULT 'company_news',
    p_priority TEXT DEFAULT 'normal',
    p_status TEXT DEFAULT 'published',
    p_target_scope TEXT DEFAULT 'all_institutes',
    p_target_institute_ids UUID[] DEFAULT ARRAY[]::uuid[],
    p_scheduled_at TIMESTAMPTZ DEFAULT NULL,
    p_expires_at TIMESTAMPTZ DEFAULT NULL,
    p_actor_id UUID DEFAULT NULL,
    p_is_public BOOLEAN DEFAULT FALSE,
    p_slug TEXT DEFAULT NULL,
    p_summary TEXT DEFAULT NULL,
    p_cover_image_url TEXT DEFAULT NULL,
    p_cta_label TEXT DEFAULT 'Read More',
    p_cta_url TEXT DEFAULT NULL,
    p_is_pinned BOOLEAN DEFAULT FALSE,
    p_notify_subscribers BOOLEAN DEFAULT TRUE,
    p_metadata JSONB DEFAULT '{}'::jsonb,
    p_is_featured BOOLEAN DEFAULT FALSE,
    p_division_tags JSONB DEFAULT '["corporate"]'::jsonb,
    p_video_url TEXT DEFAULT NULL,
    p_attachments JSONB DEFAULT '[]'::jsonb,
    p_seo_title TEXT DEFAULT NULL,
    p_seo_description TEXT DEFAULT NULL,
    p_seo_keywords TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID := COALESCE(p_id, gen_random_uuid());
    v_eff_public BOOLEAN := COALESCE(p_is_public, FALSE)
        OR LOWER(COALESCE(p_target_scope, '')) IN ('public', 'public_website');
    v_slug TEXT;
    v_summary TEXT;
    v_cat TEXT := LOWER(REGEXP_REPLACE(COALESCE(NULLIF(BTRIM(p_category), ''), 'company_news'), '[- ]+', '_', 'g'));
    v_divs JSONB := CASE
        WHEN p_division_tags IS NULL OR jsonb_typeof(p_division_tags) <> 'array' OR jsonb_array_length(p_division_tags) = 0
        THEN '["corporate"]'::jsonb
        ELSE p_division_tags
    END;
    v_atts JSONB := CASE
        WHEN p_attachments IS NULL OR jsonb_typeof(p_attachments) <> 'array'
        THEN '[]'::jsonb
        ELSE p_attachments
    END;
    v_row public.platform_announcements%ROWTYPE;
BEGIN
    IF p_id IS NOT NULL THEN
        SELECT * INTO v_row FROM public.platform_announcements WHERE id = p_id FOR UPDATE;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Announcement not found');
        END IF;
        v_slug := NULLIF(BTRIM(COALESCE(p_slug, v_row.slug, '')), '');
        IF (v_slug IS NULL OR v_slug = '') AND v_eff_public THEN
            v_slug := public.fn_platform_slugify_announcement(COALESCE(NULLIF(BTRIM(p_title), ''), v_row.title), p_id);
        ELSIF v_slug IS NOT NULL THEN
            v_slug := LOWER(REGEXP_REPLACE(BTRIM(v_slug), '[^a-zA-Z0-9-]+', '-', 'g'));
            v_slug := BTRIM(v_slug, '-');
            IF EXISTS (SELECT 1 FROM public.platform_announcements WHERE LOWER(slug) = LOWER(v_slug) AND id <> p_id) THEN
                v_slug := public.fn_platform_slugify_announcement(v_slug, p_id);
            END IF;
        END IF;
        v_summary := CASE
            WHEN p_summary IS NOT NULL AND BTRIM(p_summary) <> '' THEN BTRIM(p_summary)
            WHEN v_row.summary IS NOT NULL AND BTRIM(v_row.summary) <> '' THEN v_row.summary
            ELSE LEFT(REGEXP_REPLACE(COALESCE(NULLIF(BTRIM(p_body), ''), v_row.body, ''), '\s+', ' ', 'g'), 240)
        END;

        UPDATE public.platform_announcements
        SET title = COALESCE(NULLIF(BTRIM(p_title), ''), title),
            body = COALESCE(NULLIF(BTRIM(p_body), ''), body),
            category = COALESCE(NULLIF(v_cat, ''), category),
            priority = COALESCE(NULLIF(LOWER(BTRIM(p_priority)), ''), priority),
            status = COALESCE(NULLIF(LOWER(BTRIM(p_status)), ''), status),
            target_scope = COALESCE(NULLIF(LOWER(BTRIM(p_target_scope)), ''), target_scope),
            target_institute_ids = COALESCE(p_target_institute_ids, target_institute_ids),
            scheduled_at = COALESCE(p_scheduled_at, scheduled_at),
            expires_at = p_expires_at,
            published_at = CASE
                WHEN LOWER(COALESCE(p_status, status)) = 'published' AND published_at IS NULL THEN NOW()
                ELSE published_at
            END,
            is_public = COALESCE(p_is_public, is_public) OR LOWER(COALESCE(p_target_scope, target_scope)) IN ('public', 'public_website'),
            slug = COALESCE(v_slug, slug),
            summary = v_summary,
            cover_image_url = CASE WHEN p_cover_image_url IS NULL THEN cover_image_url ELSE NULLIF(BTRIM(p_cover_image_url), '') END,
            cta_label = COALESCE(NULLIF(BTRIM(p_cta_label), ''), cta_label, 'Read More'),
            cta_url = CASE WHEN p_cta_url IS NULL THEN cta_url ELSE NULLIF(BTRIM(p_cta_url), '') END,
            is_pinned = COALESCE(p_is_pinned, is_pinned),
            is_featured = COALESCE(p_is_featured, is_featured),
            division_tags = CASE WHEN p_division_tags IS NULL THEN division_tags ELSE v_divs END,
            video_url = CASE WHEN p_video_url IS NULL THEN video_url ELSE NULLIF(BTRIM(p_video_url), '') END,
            attachments = CASE WHEN p_attachments IS NULL THEN attachments ELSE v_atts END,
            seo_title = CASE WHEN p_seo_title IS NULL THEN seo_title ELSE NULLIF(BTRIM(p_seo_title), '') END,
            seo_description = CASE WHEN p_seo_description IS NULL THEN seo_description ELSE NULLIF(BTRIM(p_seo_description), '') END,
            seo_keywords = CASE WHEN p_seo_keywords IS NULL THEN seo_keywords ELSE NULLIF(BTRIM(p_seo_keywords), '') END,
            notify_subscribers = COALESCE(p_notify_subscribers, notify_subscribers),
            metadata = COALESCE(metadata, '{}'::jsonb) || COALESCE(p_metadata, '{}'::jsonb),
            updated_at = NOW()
        WHERE id = p_id
        RETURNING * INTO v_row;
    ELSE
        IF NULLIF(BTRIM(p_title), '') IS NULL OR NULLIF(BTRIM(p_body), '') IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Title and body are required');
        END IF;

        v_slug := NULLIF(BTRIM(COALESCE(p_slug, '')), '');
        IF v_slug IS NOT NULL THEN
            v_slug := LOWER(REGEXP_REPLACE(v_slug, '[^a-zA-Z0-9-]+', '-', 'g'));
            v_slug := BTRIM(v_slug, '-');
            IF EXISTS (SELECT 1 FROM public.platform_announcements WHERE LOWER(slug) = LOWER(v_slug)) THEN
                v_slug := public.fn_platform_slugify_announcement(v_slug, NULL);
            END IF;
        ELSIF v_eff_public THEN
            v_slug := public.fn_platform_slugify_announcement(p_title, NULL);
        END IF;

        v_summary := CASE
            WHEN p_summary IS NOT NULL AND BTRIM(p_summary) <> '' THEN BTRIM(p_summary)
            ELSE LEFT(REGEXP_REPLACE(COALESCE(BTRIM(p_body), ''), '\s+', ' ', 'g'), 240)
        END;

        INSERT INTO public.platform_announcements (
            id, title, body, category, priority, status, target_scope, target_institute_ids,
            scheduled_at, published_at, expires_at, created_by,
            is_public, slug, summary, cover_image_url, cta_label, cta_url,
            is_pinned, is_featured, division_tags, video_url, attachments,
            seo_title, seo_description, seo_keywords, notify_subscribers, metadata
        )
        VALUES (
            v_id, BTRIM(p_title), BTRIM(p_body),
            COALESCE(NULLIF(v_cat, ''), 'company_news'),
            COALESCE(NULLIF(LOWER(BTRIM(p_priority)), ''), 'normal'),
            COALESCE(NULLIF(LOWER(BTRIM(p_status)), ''), 'published'),
            COALESCE(NULLIF(LOWER(BTRIM(p_target_scope)), ''), CASE WHEN v_eff_public THEN 'public' ELSE 'all_institutes' END),
            COALESCE(p_target_institute_ids, ARRAY[]::uuid[]),
            p_scheduled_at,
            CASE WHEN LOWER(COALESCE(p_status, 'published')) = 'published' THEN COALESCE(p_scheduled_at, NOW()) ELSE NULL END,
            p_expires_at,
            p_actor_id,
            v_eff_public,
            v_slug,
            v_summary,
            NULLIF(BTRIM(COALESCE(p_cover_image_url, '')), ''),
            COALESCE(NULLIF(BTRIM(p_cta_label), ''), 'Read More'),
            NULLIF(BTRIM(COALESCE(p_cta_url, '')), ''),
            COALESCE(p_is_pinned, FALSE),
            COALESCE(p_is_featured, FALSE),
            v_divs,
            NULLIF(BTRIM(COALESCE(p_video_url, '')), ''),
            v_atts,
            NULLIF(BTRIM(COALESCE(p_seo_title, '')), ''),
            NULLIF(BTRIM(COALESCE(p_seo_description, '')), ''),
            NULLIF(BTRIM(COALESCE(p_seo_keywords, '')), ''),
            COALESCE(p_notify_subscribers, TRUE),
            COALESCE(p_metadata, '{}'::jsonb)
        )
        RETURNING * INTO v_row;
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_row.id::text,
        'slug', v_row.slug,
        'is_public', v_row.is_public,
        'is_featured', COALESCE(v_row.is_featured, FALSE),
        'division_tags', COALESCE(v_row.division_tags, '["corporate"]'::jsonb),
        'status', v_row.status,
        'notify_subscribers', v_row.notify_subscribers,
        'data', to_jsonb(v_row)
    );
END;
$$;

-- 8. Upgrade fn_public_list_announcements with division filter, featured items & DB taxonomies
DROP FUNCTION IF EXISTS public.fn_public_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER);
CREATE OR REPLACE FUNCTION public.fn_public_list_announcements(
    p_category TEXT DEFAULT NULL,
    p_search TEXT DEFAULT NULL,
    p_month TEXT DEFAULT NULL,
    p_sort TEXT DEFAULT 'most_recent',
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 10,
    p_division TEXT DEFAULT NULL,
    p_featured_only BOOLEAN DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_cats TEXT[] := public.fn_normalize_announcement_categories(p_category);
    v_div TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_division, '')), ''));
    v_search TEXT := NULLIF(BTRIM(COALESCE(p_search, '')), '');
    v_month TEXT := NULLIF(BTRIM(COALESCE(p_month, '')), '');
    v_sort TEXT := LOWER(COALESCE(NULLIF(BTRIM(COALESCE(p_sort, '')), ''), 'most_recent'));
    v_total INT := 0;
    v_items JSONB := '[]'::jsonb;
    v_featured JSONB := '[]'::jsonb;
    v_archives JSONB := '[]'::jsonb;
    v_cat_counts JSONB := '{}'::jsonb;
    v_div_counts JSONB := '{}'::jsonb;
    v_avail_cats JSONB := '[]'::jsonb;
    v_avail_divs JSONB := '[]'::jsonb;
BEGIN
    IF v_div IN ('all', 'all_divisions') THEN v_div := NULL; END IF;

    SELECT COUNT(*) INTO v_total
    FROM public.platform_announcements a
    WHERE a.is_public = TRUE
      AND (
          LOWER(a.status) = 'published'
          OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW())
      )
      AND (a.expires_at IS NULL OR a.expires_at > NOW())
      AND (v_cats IS NULL OR LOWER(a.category) = ANY(v_cats))
      AND (v_div IS NULL OR COALESCE(a.division_tags, '["corporate"]'::jsonb) @> jsonb_build_array(v_div))
      AND (p_featured_only IS NULL OR a.is_featured = p_featured_only)
      AND (v_search IS NULL OR a.title ILIKE '%' || v_search || '%' OR COALESCE(a.summary, '') ILIKE '%' || v_search || '%' OR a.body ILIKE '%' || v_search || '%')
      AND (v_month IS NULL OR TO_CHAR(COALESCE(a.published_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') = v_month);

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            a.id::text AS id,
            COALESCE(NULLIF(a.slug, ''), a.id::text) AS slug,
            a.title,
            COALESCE(NULLIF(BTRIM(a.summary), ''), LEFT(REGEXP_REPLACE(a.body, '\s+', ' ', 'g'), 220)) AS summary,
            a.body,
            a.category,
            a.priority,
            a.cover_image_url,
            a.video_url,
            COALESCE(a.attachments, '[]'::jsonb) AS attachments,
            COALESCE(a.division_tags, '["corporate"]'::jsonb) AS division_tags,
            COALESCE(NULLIF(BTRIM(a.cta_label), ''), 'Read More') AS cta_label,
            a.cta_url,
            a.is_pinned,
            a.is_featured,
            a.seo_title,
            a.seo_description,
            a.seo_keywords,
            COALESCE(a.published_at, a.created_at) AS published_at,
            a.created_at,
            a.updated_at,
            COALESCE(pu.full_name, 'SHAMIIT Editorial Desk') AS author_name
        FROM public.platform_announcements a
        LEFT JOIN public.platform_users pu ON pu.id = a.created_by
        WHERE a.is_public = TRUE
          AND (
              LOWER(a.status) = 'published'
              OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at IS NOT NULL AND a.scheduled_at <= NOW())
          )
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
          AND (v_cats IS NULL OR LOWER(a.category) = ANY(v_cats))
          AND (v_div IS NULL OR COALESCE(a.division_tags, '["corporate"]'::jsonb) @> jsonb_build_array(v_div))
          AND (p_featured_only IS NULL OR a.is_featured = p_featured_only)
          AND (v_search IS NULL OR a.title ILIKE '%' || v_search || '%' OR COALESCE(a.summary, '') ILIKE '%' || v_search || '%' OR a.body ILIKE '%' || v_search || '%')
          AND (v_month IS NULL OR TO_CHAR(COALESCE(a.published_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') = v_month)
        ORDER BY
            a.is_pinned DESC,
            a.is_featured DESC,
            CASE WHEN v_sort = 'priority' THEN
                CASE LOWER(a.priority) WHEN 'urgent' THEN 1 WHEN 'high' THEN 2 WHEN 'normal' THEN 3 ELSE 4 END
            END ASC NULLS LAST,
            CASE WHEN v_sort = 'oldest' THEN COALESCE(a.published_at, a.created_at) END ASC NULLS LAST,
            COALESCE(a.published_at, a.created_at) DESC
        LIMIT GREATEST(COALESCE(p_page_size, 10), 1)
        OFFSET GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 10), 1)
    ) t;

    -- Featured spotlight items (top 4 featured & live public notices)
    SELECT COALESCE(jsonb_agg(row_to_json(ft)), '[]'::jsonb)
    INTO v_featured
    FROM (
        SELECT
            a.id::text AS id,
            COALESCE(NULLIF(a.slug, ''), a.id::text) AS slug,
            a.title,
            COALESCE(NULLIF(BTRIM(a.summary), ''), LEFT(REGEXP_REPLACE(a.body, '\s+', ' ', 'g'), 180)) AS summary,
            a.category,
            a.cover_image_url,
            a.video_url,
            COALESCE(a.division_tags, '["corporate"]'::jsonb) AS division_tags,
            a.is_pinned,
            a.is_featured,
            COALESCE(a.published_at, a.created_at) AS published_at
        FROM public.platform_announcements a
        WHERE a.is_public = TRUE
          AND a.is_featured = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        ORDER BY a.is_pinned DESC, COALESCE(a.published_at, a.created_at) DESC
        LIMIT 4
    ) ft;

    -- Monthly archives
    SELECT COALESCE(jsonb_agg(row_to_json(arch)), '[]'::jsonb)
    INTO v_archives
    FROM (
        SELECT
            TO_CHAR(COALESCE(a.published_at, a.created_at) AT TIME ZONE 'UTC', 'YYYY-MM') AS month_key,
            TO_CHAR(COALESCE(a.published_at, a.created_at) AT TIME ZONE 'UTC', 'FMMonth YYYY') AS month_label,
            COUNT(*)::int AS count
        FROM public.platform_announcements a
        WHERE a.is_public = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        GROUP BY 1, 2
        ORDER BY 1 DESC
        LIMIT 24
    ) arch;

    -- Category counts
    SELECT COALESCE(jsonb_object_agg(cat_key, cnt), '{}'::jsonb)
    INTO v_cat_counts
    FROM (
        SELECT LOWER(COALESCE(a.category, 'company_news')) AS cat_key, COUNT(*)::int AS cnt
        FROM public.platform_announcements a
        WHERE a.is_public = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        GROUP BY 1
    ) cs;

    -- Division counts
    SELECT COALESCE(jsonb_object_agg(div_key, cnt), '{}'::jsonb)
    INTO v_div_counts
    FROM (
        SELECT LOWER(d.val) AS div_key, COUNT(*)::int AS cnt
        FROM public.platform_announcements a,
             LATERAL jsonb_array_elements_text(COALESCE(a.division_tags, '["corporate"]'::jsonb)) AS d(val)
        WHERE a.is_public = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
        GROUP BY 1
    ) dv;

    -- Available Categories & Divisions directly from platform_lookup_values (admin-configurable!)
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'code', LOWER(BTRIM(v.value_code)),
        'slug', REPLACE(LOWER(BTRIM(v.value_code)), '_', '-'),
        'label', v.value_name,
        'description', v.description,
        'sort_order', v.sort_order
    ) ORDER BY v.sort_order ASC, v.value_name ASC), '[]'::jsonb)
    INTO v_avail_cats
    FROM public.platform_lookup_values v
    JOIN public.platform_lookup_keys k ON k.id = v.lookup_key_id
    WHERE UPPER(k.key_code) = 'ANNOUNCEMENT_CATEGORY'
      AND k.deleted_at IS NULL
      AND v.deleted_at IS NULL
      AND UPPER(COALESCE(v.status, 'ACTIVE')) = 'ACTIVE';

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'code', LOWER(BTRIM(v.value_code)),
        'label', v.value_name,
        'description', v.description,
        'sort_order', v.sort_order
    ) ORDER BY v.sort_order ASC, v.value_name ASC), '[]'::jsonb)
    INTO v_avail_divs
    FROM public.platform_lookup_values v
    JOIN public.platform_lookup_keys k ON k.id = v.lookup_key_id
    WHERE UPPER(k.key_code) = 'SHAMIIT_BUSINESS_DIVISION'
      AND k.deleted_at IS NULL
      AND v.deleted_at IS NULL
      AND UPPER(COALESCE(v.status, 'ACTIVE')) = 'ACTIVE';

    RETURN jsonb_build_object(
        'items', v_items,
        'featured_items', v_featured,
        'total', v_total,
        'page', p_page,
        'page_size', p_page_size,
        'archives', v_archives,
        'category_counts', v_cat_counts,
        'division_counts', v_div_counts,
        'available_categories', v_avail_cats,
        'available_divisions', v_avail_divs
    );
END;
$$;

-- 9. Upgrade fn_public_get_announcement_by_slug
CREATE OR REPLACE FUNCTION public.fn_public_get_announcement_by_slug(p_slug TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_clean TEXT := LOWER(BTRIM(COALESCE(p_slug, '')));
    v_item JSONB;
    v_ann_id UUID;
    v_related JSONB := '[]'::jsonb;
BEGIN
    SELECT row_to_json(t)::jsonb, t.uid INTO v_item, v_ann_id
    FROM (
        SELECT
            a.id AS uid,
            a.id::text AS id,
            COALESCE(NULLIF(a.slug, ''), a.id::text) AS slug,
            a.title,
            COALESCE(NULLIF(BTRIM(a.summary), ''), LEFT(REGEXP_REPLACE(a.body, '\s+', ' ', 'g'), 220)) AS summary,
            a.body,
            a.category,
            a.priority,
            a.cover_image_url,
            a.video_url,
            COALESCE(a.attachments, '[]'::jsonb) AS attachments,
            COALESCE(a.division_tags, '["corporate"]'::jsonb) AS division_tags,
            COALESCE(NULLIF(BTRIM(a.cta_label), ''), 'Read More') AS cta_label,
            a.cta_url,
            a.is_pinned,
            a.is_featured,
            a.seo_title,
            a.seo_description,
            a.seo_keywords,
            COALESCE(a.published_at, a.created_at) AS published_at,
            a.created_at,
            a.updated_at,
            COALESCE(pu.full_name, 'SHAMIIT Editorial Desk') AS author_name
        FROM public.platform_announcements a
        LEFT JOIN public.platform_users pu ON pu.id = a.created_by
        WHERE a.is_public = TRUE
          AND (LOWER(a.status) = 'published' OR (LOWER(a.status) = 'scheduled' AND a.scheduled_at <= NOW()))
          AND (a.expires_at IS NULL OR a.expires_at > NOW())
          AND (LOWER(COALESCE(a.slug, '')) = v_clean OR a.id::text = v_clean)
        LIMIT 1
    ) t;

    IF v_item IS NULL THEN
        RETURN jsonb_build_object('found', FALSE);
    END IF;

    SELECT COALESCE(jsonb_agg(row_to_json(r)), '[]'::jsonb)
    INTO v_related
    FROM (
        SELECT
            id::text AS id,
            COALESCE(NULLIF(slug, ''), id::text) AS slug,
            title,
            COALESCE(NULLIF(BTRIM(summary), ''), LEFT(REGEXP_REPLACE(body, '\s+', ' ', 'g'), 160)) AS summary,
            category,
            COALESCE(division_tags, '["corporate"]'::jsonb) AS division_tags,
            cover_image_url,
            COALESCE(published_at, created_at) AS published_at
        FROM public.platform_announcements
        WHERE is_public = TRUE
          AND (LOWER(status) = 'published' OR (LOWER(status) = 'scheduled' AND scheduled_at <= NOW()))
          AND (expires_at IS NULL OR expires_at > NOW())
          AND id <> v_ann_id
        ORDER BY is_featured DESC, is_pinned DESC, COALESCE(published_at, created_at) DESC
        LIMIT 4
    ) r;

    RETURN jsonb_build_object(
        'found', TRUE,
        'item', v_item - 'uid',
        'related', v_related
    );
END;
$$;

-- 10. Upgrade Subscribe + Email Verification Stored Procedures
DROP FUNCTION IF EXISTS public.fn_public_subscribe_announcements(TEXT, TEXT, TEXT, TEXT, JSONB, TEXT);
CREATE OR REPLACE FUNCTION public.fn_public_subscribe_announcements(
    p_email TEXT,
    p_full_name TEXT DEFAULT NULL,
    p_source_page TEXT DEFAULT 'announcements',
    p_scope TEXT DEFAULT 'announcements',
    p_categories JSONB DEFAULT '["all"]'::jsonb,
    p_source_domain TEXT DEFAULT NULL,
    p_consent_given BOOLEAN DEFAULT TRUE,
    p_require_verification BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_existing RECORD;
    v_row public.website_newsletter_subscribers%ROWTYPE;
    v_was_already_active BOOLEAN := FALSE;
    v_target_status TEXT;
    v_target_verified BOOLEAN;
BEGIN
    IF NOT COALESCE(p_consent_given, TRUE) THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Consent is required to subscribe to email announcements.');
    END IF;

    SELECT status, is_verified INTO v_existing
    FROM public.website_newsletter_subscribers
    WHERE LOWER(email) = v_email
    LIMIT 1;

    v_was_already_active := (LOWER(COALESCE(v_existing.status, '')) = 'subscribed' AND COALESCE(v_existing.is_verified, TRUE) = TRUE);
    v_target_verified := CASE
        WHEN v_was_already_active THEN TRUE
        WHEN COALESCE(p_require_verification, FALSE) THEN FALSE
        ELSE TRUE
    END;
    v_target_status := CASE WHEN v_target_verified THEN 'subscribed' ELSE 'pending_verification' END;

    INSERT INTO public.website_newsletter_subscribers (
        email, full_name, source_page, status, subscription_scope,
        preferred_categories, source_domain, unsubscribed_at,
        consent_given, consent_at, is_verified, verified_at, updated_at
    )
    VALUES (
        v_email,
        NULLIF(BTRIM(COALESCE(p_full_name, '')), ''),
        COALESCE(NULLIF(BTRIM(p_source_page), ''), 'announcements'),
        v_target_status,
        COALESCE(NULLIF(LOWER(BTRIM(p_scope)), ''), 'announcements'),
        COALESCE(p_categories, '["all"]'::jsonb),
        NULLIF(BTRIM(COALESCE(p_source_domain, '')), ''),
        NULL,
        TRUE,
        NOW(),
        v_target_verified,
        CASE WHEN v_target_verified THEN NOW() ELSE NULL END,
        NOW()
    )
    ON CONFLICT (email) DO UPDATE SET
        full_name = COALESCE(NULLIF(BTRIM(EXCLUDED.full_name), ''), public.website_newsletter_subscribers.full_name),
        source_page = EXCLUDED.source_page,
        subscription_scope = COALESCE(NULLIF(EXCLUDED.subscription_scope, ''), public.website_newsletter_subscribers.subscription_scope),
        preferred_categories = COALESCE(EXCLUDED.preferred_categories, public.website_newsletter_subscribers.preferred_categories),
        source_domain = COALESCE(EXCLUDED.source_domain, public.website_newsletter_subscribers.source_domain),
        consent_given = TRUE,
        consent_at = COALESCE(public.website_newsletter_subscribers.consent_at, NOW()),
        status = CASE
            WHEN LOWER(public.website_newsletter_subscribers.status) = 'subscribed' AND public.website_newsletter_subscribers.is_verified = TRUE THEN 'subscribed'
            WHEN COALESCE(p_require_verification, FALSE) THEN 'pending_verification'
            ELSE 'subscribed'
        END,
        is_verified = CASE
            WHEN LOWER(public.website_newsletter_subscribers.status) = 'subscribed' AND public.website_newsletter_subscribers.is_verified = TRUE THEN TRUE
            WHEN COALESCE(p_require_verification, FALSE) THEN FALSE
            ELSE TRUE
        END,
        verified_at = CASE
            WHEN LOWER(public.website_newsletter_subscribers.status) = 'subscribed' AND public.website_newsletter_subscribers.is_verified = TRUE THEN public.website_newsletter_subscribers.verified_at
            WHEN COALESCE(p_require_verification, FALSE) THEN NULL
            ELSE NOW()
        END,
        unsubscribed_at = NULL,
        verification_token = COALESCE(NULLIF(public.website_newsletter_subscribers.verification_token, ''), REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')),
        unsubscribe_token = COALESCE(NULLIF(public.website_newsletter_subscribers.unsubscribe_token, ''), REPLACE(gen_random_uuid()::text || gen_random_uuid()::text, '-', '')),
        updated_at = NOW()
    RETURNING * INTO v_row;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_row.id::text,
        'email', v_row.email,
        'full_name', v_row.full_name,
        'status', v_row.status,
        'is_verified', v_row.is_verified,
        'consent_given', v_row.consent_given,
        'subscription_scope', v_row.subscription_scope,
        'verification_token', v_row.verification_token,
        'unsubscribe_token', v_row.unsubscribe_token,
        'already_subscribed', v_was_already_active,
        'created_at', v_row.created_at
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_public_verify_announcement_subscription(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_row public.website_newsletter_subscribers%ROWTYPE;
BEGIN
    UPDATE public.website_newsletter_subscribers
    SET status = 'subscribed',
        is_verified = TRUE,
        verified_at = COALESCE(verified_at, NOW()),
        consent_given = TRUE,
        consent_at = COALESCE(consent_at, NOW()),
        unsubscribed_at = NULL,
        updated_at = NOW()
    WHERE verification_token = BTRIM(COALESCE(p_token, ''))
    RETURNING * INTO v_row;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Invalid or expired verification token.');
    END IF;

    RETURN jsonb_build_object(
        'success', TRUE,
        'id', v_row.id::text,
        'email', v_row.email,
        'full_name', v_row.full_name,
        'status', v_row.status,
        'is_verified', v_row.is_verified,
        'verified_at', v_row.verified_at,
        'unsubscribe_token', v_row.unsubscribe_token
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_verify_subscriber(p_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_row public.website_newsletter_subscribers%ROWTYPE;
BEGIN
    UPDATE public.website_newsletter_subscribers
    SET status = 'subscribed',
        is_verified = TRUE,
        verified_at = COALESCE(verified_at, NOW()),
        consent_given = TRUE,
        consent_at = COALESCE(consent_at, NOW()),
        unsubscribed_at = NULL,
        updated_at = NOW()
    WHERE id = p_id
    RETURNING * INTO v_row;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Subscriber not found');
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_row));
END;
$$;

-- 11. Upgrade fn_platform_list_subscribers & upsert to return verification/consent metadata
CREATE OR REPLACE FUNCTION public.fn_platform_list_subscribers(
    p_search TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_scope TEXT DEFAULT NULL,
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 20
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_search TEXT := NULLIF(BTRIM(COALESCE(p_search, '')), '');
    v_status TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_status, '')), ''));
    v_scope TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_scope, '')), ''));
    v_total INT := 0;
    v_items JSONB := '[]'::jsonb;
    v_stats JSONB;
BEGIN
    IF v_status IN ('all', 'all status') THEN v_status := NULL; END IF;
    IF v_scope IN ('all', 'all scopes') THEN v_scope := NULL; END IF;

    SELECT jsonb_build_object(
        'total', COUNT(*)::int,
        'subscribed', COUNT(*) FILTER (WHERE LOWER(status) = 'subscribed')::int,
        'pending_verification', COUNT(*) FILTER (WHERE LOWER(status) = 'pending_verification')::int,
        'unsubscribed', COUNT(*) FILTER (WHERE LOWER(status) = 'unsubscribed')::int,
        'emails_sent_total', COALESCE(SUM(emails_sent_count), 0)::int
    )
    INTO v_stats
    FROM public.website_newsletter_subscribers;

    SELECT COUNT(*)::int INTO v_total
    FROM public.website_newsletter_subscribers s
    WHERE (v_search IS NULL OR s.email ILIKE '%' || v_search || '%' OR COALESCE(s.full_name, '') ILIKE '%' || v_search || '%')
      AND (v_status IS NULL OR LOWER(s.status) = v_status)
      AND (v_scope IS NULL OR LOWER(s.subscription_scope) = v_scope);

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_items
    FROM (
        SELECT
            id::text AS id,
            email,
            full_name,
            source_page,
            status,
            subscription_scope,
            preferred_categories,
            source_domain,
            consent_given,
            consent_at,
            is_verified,
            verified_at,
            emails_sent_count,
            last_notified_at,
            unsubscribed_at,
            created_at,
            updated_at
        FROM public.website_newsletter_subscribers s
        WHERE (v_search IS NULL OR s.email ILIKE '%' || v_search || '%' OR COALESCE(s.full_name, '') ILIKE '%' || v_search || '%')
          AND (v_status IS NULL OR LOWER(s.status) = v_status)
          AND (v_scope IS NULL OR LOWER(s.subscription_scope) = v_scope)
        ORDER BY s.created_at DESC
        LIMIT GREATEST(COALESCE(p_page_size, 20), 1)
        OFFSET GREATEST(COALESCE(p_page, 1) - 1, 0) * GREATEST(COALESCE(p_page_size, 20), 1)
    ) t;

    RETURN jsonb_build_object(
        'items', v_items,
        'total', v_total,
        'page', p_page,
        'page_size', p_page_size,
        'stats', v_stats
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_subscriber(
    p_id UUID DEFAULT NULL,
    p_email TEXT DEFAULT NULL,
    p_full_name TEXT DEFAULT NULL,
    p_status TEXT DEFAULT 'subscribed',
    p_scope TEXT DEFAULT 'announcements',
    p_categories JSONB DEFAULT '["all"]'::jsonb,
    p_source_page TEXT DEFAULT 'portal_admin'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_email TEXT := LOWER(BTRIM(COALESCE(p_email, '')));
    v_status TEXT := CASE
        WHEN LOWER(COALESCE(p_status, 'subscribed')) = 'unsubscribed' THEN 'unsubscribed'
        WHEN LOWER(COALESCE(p_status, 'subscribed')) = 'pending_verification' THEN 'pending_verification'
        ELSE 'subscribed'
    END;
    v_verified BOOLEAN := (v_status = 'subscribed');
    v_row public.website_newsletter_subscribers%ROWTYPE;
BEGIN
    IF p_id IS NOT NULL THEN
        UPDATE public.website_newsletter_subscribers
        SET email = COALESCE(NULLIF(v_email, ''), email),
            full_name = CASE WHEN p_full_name IS NULL THEN full_name ELSE NULLIF(BTRIM(p_full_name), '') END,
            status = v_status,
            is_verified = CASE WHEN v_status = 'subscribed' THEN TRUE ELSE is_verified END,
            verified_at = CASE WHEN v_status = 'subscribed' THEN COALESCE(verified_at, NOW()) ELSE verified_at END,
            subscription_scope = COALESCE(NULLIF(LOWER(BTRIM(p_scope)), ''), subscription_scope),
            preferred_categories = COALESCE(p_categories, preferred_categories),
            unsubscribed_at = CASE WHEN v_status = 'unsubscribed' THEN COALESCE(unsubscribed_at, NOW()) ELSE NULL END,
            updated_at = NOW()
        WHERE id = p_id
        RETURNING * INTO v_row;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Subscriber not found');
        END IF;
    ELSE
        IF v_email = '' OR v_email NOT LIKE '%@%.%' THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Valid email address is required');
        END IF;
        INSERT INTO public.website_newsletter_subscribers (
            email, full_name, source_page, status, subscription_scope,
            preferred_categories, consent_given, consent_at, is_verified, verified_at,
            unsubscribed_at, updated_at
        )
        VALUES (
            v_email,
            NULLIF(BTRIM(COALESCE(p_full_name, '')), ''),
            COALESCE(NULLIF(BTRIM(p_source_page), ''), 'portal_admin'),
            v_status,
            COALESCE(NULLIF(LOWER(BTRIM(p_scope)), ''), 'announcements'),
            COALESCE(p_categories, '["all"]'::jsonb),
            TRUE,
            NOW(),
            v_verified,
            CASE WHEN v_verified THEN NOW() ELSE NULL END,
            CASE WHEN v_status = 'unsubscribed' THEN NOW() ELSE NULL END,
            NOW()
        )
        ON CONFLICT (email) DO UPDATE SET
            full_name = COALESCE(NULLIF(BTRIM(EXCLUDED.full_name), ''), public.website_newsletter_subscribers.full_name),
            status = EXCLUDED.status,
            is_verified = CASE WHEN EXCLUDED.status = 'subscribed' THEN TRUE ELSE public.website_newsletter_subscribers.is_verified END,
            verified_at = CASE WHEN EXCLUDED.status = 'subscribed' THEN COALESCE(public.website_newsletter_subscribers.verified_at, NOW()) ELSE public.website_newsletter_subscribers.verified_at END,
            subscription_scope = EXCLUDED.subscription_scope,
            preferred_categories = EXCLUDED.preferred_categories,
            unsubscribed_at = EXCLUDED.unsubscribed_at,
            updated_at = NOW()
        RETURNING * INTO v_row;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_row));
END;
$$;

-- 12. Portal Taxonomies Management SPs (Configurable Categories & Business Divisions)
CREATE OR REPLACE FUNCTION public.fn_platform_list_announcement_taxonomies()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_cats JSONB := '[]'::jsonb;
    v_divs JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', v.id::text,
        'value_code', LOWER(BTRIM(v.value_code)),
        'value_name', v.value_name,
        'url_slug', REPLACE(LOWER(BTRIM(v.value_code)), '_', '-'),
        'description', v.description,
        'sort_order', v.sort_order,
        'status', COALESCE(v.status, 'ACTIVE')
    ) ORDER BY v.sort_order ASC, v.value_name ASC), '[]'::jsonb)
    INTO v_cats
    FROM public.platform_lookup_values v
    JOIN public.platform_lookup_keys k ON k.id = v.lookup_key_id
    WHERE UPPER(k.key_code) = 'ANNOUNCEMENT_CATEGORY'
      AND k.deleted_at IS NULL
      AND v.deleted_at IS NULL;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', v.id::text,
        'value_code', LOWER(BTRIM(v.value_code)),
        'value_name', v.value_name,
        'description', v.description,
        'sort_order', v.sort_order,
        'status', COALESCE(v.status, 'ACTIVE')
    ) ORDER BY v.sort_order ASC, v.value_name ASC), '[]'::jsonb)
    INTO v_divs
    FROM public.platform_lookup_values v
    JOIN public.platform_lookup_keys k ON k.id = v.lookup_key_id
    WHERE UPPER(k.key_code) = 'SHAMIIT_BUSINESS_DIVISION'
      AND k.deleted_at IS NULL
      AND v.deleted_at IS NULL;

    RETURN jsonb_build_object('categories', v_cats, 'divisions', v_divs);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_upsert_announcement_taxonomy(
    p_key_code TEXT,
    p_id UUID DEFAULT NULL,
    p_value_code TEXT DEFAULT NULL,
    p_value_name TEXT DEFAULT NULL,
    p_description TEXT DEFAULT NULL,
    p_sort_order INTEGER DEFAULT 50,
    p_status TEXT DEFAULT 'ACTIVE'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_key_id UUID;
    v_code TEXT := LOWER(REGEXP_REPLACE(BTRIM(COALESCE(p_value_code, '')), '[^a-zA-Z0-9_]+', '_', 'g'));
    v_name TEXT := NULLIF(BTRIM(COALESCE(p_value_name, '')), '');
    v_status TEXT := CASE WHEN UPPER(COALESCE(p_status, 'ACTIVE')) = 'INACTIVE' THEN 'INACTIVE' ELSE 'ACTIVE' END;
    v_row public.platform_lookup_values%ROWTYPE;
BEGIN
    IF UPPER(BTRIM(COALESCE(p_key_code, ''))) NOT IN ('ANNOUNCEMENT_CATEGORY', 'SHAMIIT_BUSINESS_DIVISION') THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Unsupported taxonomy key');
    END IF;

    SELECT id INTO v_key_id
    FROM public.platform_lookup_keys
    WHERE UPPER(key_code) = UPPER(BTRIM(p_key_code)) AND deleted_at IS NULL
    LIMIT 1;

    IF v_key_id IS NULL THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Lookup key not initialized');
    END IF;

    IF p_id IS NOT NULL THEN
        UPDATE public.platform_lookup_values
        SET value_code = COALESCE(NULLIF(BTRIM(v_code), ''), value_code),
            value_name = COALESCE(v_name, value_name),
            description = COALESCE(p_description, description),
            sort_order = COALESCE(p_sort_order, sort_order),
            status = v_status,
            updated_at = NOW()
        WHERE id = p_id AND lookup_key_id = v_key_id AND deleted_at IS NULL
        RETURNING * INTO v_row;
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Taxonomy item not found');
        END IF;
    ELSE
        IF v_name IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'error', 'Display name is required');
        END IF;
        IF v_code = '' THEN
            v_code := LOWER(REGEXP_REPLACE(v_name, '[^a-zA-Z0-9]+', '_', 'g'));
            v_code := BTRIM(v_code, '_');
        END IF;
        IF EXISTS (
            SELECT 1 FROM public.platform_lookup_values
            WHERE lookup_key_id = v_key_id AND LOWER(value_code) = v_code AND deleted_at IS NULL
        ) THEN
            UPDATE public.platform_lookup_values
            SET value_name = v_name,
                description = COALESCE(p_description, description),
                sort_order = COALESCE(p_sort_order, sort_order),
                status = v_status,
                updated_at = NOW()
            WHERE lookup_key_id = v_key_id AND LOWER(value_code) = v_code AND deleted_at IS NULL
            RETURNING * INTO v_row;
        ELSE
            INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, sort_order, description, status)
            VALUES (v_key_id, v_code, v_name, COALESCE(p_sort_order, 50), p_description, v_status)
            RETURNING * INTO v_row;
        END IF;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', to_jsonb(v_row));
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_platform_delete_announcement_taxonomy(
    p_key_code TEXT DEFAULT NULL,
    p_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
BEGIN
    UPDATE public.platform_lookup_values v
    SET deleted_at = NOW(), updated_at = NOW()
    FROM public.platform_lookup_keys k
    WHERE v.lookup_key_id = k.id
      AND (
          (NULLIF(BTRIM(COALESCE(p_key_code, '')), '') IS NULL
           AND UPPER(k.key_code) IN ('ANNOUNCEMENT_CATEGORY', 'SHAMIIT_BUSINESS_DIVISION'))
          OR UPPER(k.key_code) = UPPER(BTRIM(p_key_code))
      )
      AND v.id = p_id
      AND v.deleted_at IS NULL;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'error', 'Item not found');
    END IF;
    RETURN jsonb_build_object('success', TRUE);
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_normalize_announcement_categories(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER, TEXT, TEXT, BOOLEAN, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_announcement_ext(UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, UUID[], TIMESTAMPTZ, TIMESTAMPTZ, UUID, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN, JSONB, BOOLEAN, JSONB, TEXT, JSONB, TEXT, TEXT, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_list_announcements(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER, TEXT, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_get_announcement_by_slug(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_subscribe_announcements(TEXT, TEXT, TEXT, TEXT, JSONB, TEXT, BOOLEAN, BOOLEAN) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_public_verify_announcement_subscription(TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_verify_subscriber(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_subscribers(TEXT, TEXT, TEXT, INTEGER, INTEGER) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_subscriber(UUID, TEXT, TEXT, TEXT, TEXT, JSONB, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_list_announcement_taxonomies() TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_upsert_announcement_taxonomy(TEXT, UUID, TEXT, TEXT, TEXT, INTEGER, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_platform_delete_announcement_taxonomy(TEXT, UUID) TO postgres, service_role;

COMMIT;
