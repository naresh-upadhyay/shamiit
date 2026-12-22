-- ============================================================================
-- Migration 047: Enterprise Blog Publishing, Threaded Comments/Replies,
-- Moderation, Search Engine Indexing (Google/Bing/IndexNow/RSS/Schema)
-- & Legacy WordPress Comment-Tail Cleanup
-- ============================================================================

-- 1. Strip scraped WordPress "Leave a Reply / Partner With SHAMIIT" plain-text tails
UPDATE public.website_blog_posts
SET content_md = REGEXP_REPLACE(
    content_md,
    E'(\\r?\\n)*(\\s*(?:Partner With SHAMIIT|Leave a Reply\\s*Cancel reply)[\\s\\S]*)$',
    '',
    'i'
),
updated_at = NOW()
WHERE content_md ~* '(Leave a Reply\\s*Cancel reply|Save my name, email, and website in this browser)';

-- 2. Enhance website_blog_posts with enterprise publishing, SEO & discussion controls
ALTER TABLE public.website_blog_posts
    ADD COLUMN IF NOT EXISTS subtitle TEXT,
    ADD COLUMN IF NOT EXISTS canonical_url TEXT,
    ADD COLUMN IF NOT EXISTS focus_keyword TEXT,
    ADD COLUMN IF NOT EXISTS author_role TEXT NOT NULL DEFAULT 'SHAMIIT Engineering',
    ADD COLUMN IF NOT EXISTS author_bio TEXT,
    ADD COLUMN IF NOT EXISTS allow_comments BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS moderation_mode TEXT NOT NULL DEFAULT 'auto_publish',
    ADD COLUMN IF NOT EXISTS view_count BIGINT NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS published_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ADD COLUMN IF NOT EXISTS last_indexed_ping_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS last_indexed_status TEXT;

ALTER TABLE public.website_blog_posts
    DROP CONSTRAINT IF EXISTS website_blog_posts_moderation_mode_check;

ALTER TABLE public.website_blog_posts
    ADD CONSTRAINT website_blog_posts_moderation_mode_check
    CHECK (moderation_mode IN ('auto_publish', 'pre_moderate'));

-- 3. Create enterprise threaded blog comments table
CREATE TABLE IF NOT EXISTS public.website_blog_comments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES public.website_blog_posts(id) ON DELETE CASCADE,
    parent_id UUID REFERENCES public.website_blog_comments(id) ON DELETE CASCADE,
    root_id UUID REFERENCES public.website_blog_comments(id) ON DELETE CASCADE,
    author_name TEXT NOT NULL,
    author_email TEXT NOT NULL,
    author_website TEXT,
    author_role TEXT NOT NULL DEFAULT 'Reader',
    is_staff_reply BOOLEAN NOT NULL DEFAULT FALSE,
    staff_user_id UUID REFERENCES public.platform_users(id) ON DELETE SET NULL,
    comment_body TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'approved'
        CHECK (status IN ('approved', 'pending', 'rejected', 'spam', 'hidden')),
    likes_count INTEGER NOT NULL DEFAULT 0,
    is_pinned BOOLEAN NOT NULL DEFAULT FALSE,
    source_ip TEXT,
    user_agent TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_blog_comments_post_status
    ON public.website_blog_comments (post_id, status, deleted_at, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_blog_comments_parent
    ON public.website_blog_comments (parent_id)
    WHERE deleted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_blog_comments_moderation
    ON public.website_blog_comments (status, created_at DESC)
    WHERE deleted_at IS NULL;

ALTER TABLE public.website_blog_comments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "sr_all_website_blog_comments" ON public.website_blog_comments;
CREATE POLICY "sr_all_website_blog_comments"
    ON public.website_blog_comments
    TO service_role
    USING (true)
    WITH CHECK (true);

DROP POLICY IF EXISTS "ws_blog_comments_pub_read" ON public.website_blog_comments;
CREATE POLICY "ws_blog_comments_pub_read"
    ON public.website_blog_comments
    FOR SELECT
    TO anon, authenticated
    USING (status = 'approved' AND deleted_at IS NULL);

-- 4. Seed Search Engine Indexing & IndexNow settings cleanly
INSERT INTO public.website_settings (setting_key, value_json, description, updated_at)
VALUES (
    'seo_indexing',
    jsonb_build_object(
        'indexnow_key', 'shamiit2026indexnow8f4c9a1e3b7d',
        'auto_ping_indexnow', TRUE,
        'rss_enabled', TRUE,
        'default_moderation_mode', 'auto_publish',
        'default_allow_comments', TRUE
    ),
    'Search engine indexing (IndexNow / Bing / Google RSS / blog moderation defaults)',
    NOW()
)
ON CONFLICT (setting_key) DO NOTHING;

-- 5. Stored procedures for blog comments retrieval & admin moderation KPIs
CREATE OR REPLACE FUNCTION public.fn_website_get_blog_comments(
    p_slug TEXT,
    p_sort TEXT DEFAULT 'newest'
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $function$
DECLARE
    v_post RECORD;
    v_items JSONB;
    v_total INT := 0;
BEGIN
    SELECT id, post_key, slug, title, allow_comments, moderation_mode
    INTO v_post
    FROM public.website_blog_posts
    WHERE is_published = TRUE
      AND (LOWER(slug) = LOWER(TRIM(BOTH '/' FROM p_slug)) OR LOWER(post_key) = LOWER(TRIM(BOTH '/' FROM p_slug)))
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('found', FALSE, 'comments', '[]'::jsonb, 'total', 0);
    END IF;

    SELECT COUNT(*) INTO v_total
    FROM public.website_blog_comments c
    WHERE c.post_id = v_post.id
      AND c.status = 'approved'
      AND c.deleted_at IS NULL;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id,
        'post_id', c.post_id,
        'parent_id', c.parent_id,
        'root_id', c.root_id,
        'author_name', c.author_name,
        'author_website', c.author_website,
        'author_role', c.author_role,
        'is_staff_reply', c.is_staff_reply,
        'comment_body', c.comment_body,
        'likes_count', c.likes_count,
        'is_pinned', c.is_pinned,
        'created_at', c.created_at
    ) ORDER BY
        c.is_pinned DESC,
        CASE WHEN LOWER(COALESCE(p_sort, 'newest')) = 'top' THEN c.likes_count END DESC NULLS LAST,
        CASE WHEN LOWER(COALESCE(p_sort, 'newest')) = 'oldest' THEN c.created_at END ASC NULLS LAST,
        c.created_at DESC
    ), '[]'::jsonb)
    INTO v_items
    FROM public.website_blog_comments c
    WHERE c.post_id = v_post.id
      AND c.status = 'approved'
      AND c.deleted_at IS NULL;

    RETURN jsonb_build_object(
        'found', TRUE,
        'post_id', v_post.id,
        'slug', v_post.slug,
        'allow_comments', v_post.allow_comments,
        'moderation_mode', v_post.moderation_mode,
        'total', v_total,
        'comments', v_items
    );
END;
$function$;

-- 6. Refresh fn_cms_public_bootstrap so public blogs expose enterprise metadata & comment_count
CREATE OR REPLACE FUNCTION public.fn_cms_public_bootstrap()
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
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
        'id', b.id, 'post_key', b.post_key, 'slug', b.slug, 'legacy_path', b.legacy_path,
        'title', b.title, 'subtitle', b.subtitle, 'category', b.category,
        'author_name', b.author_name, 'author_role', b.author_role, 'author_bio', b.author_bio,
        'published_label', b.published_label, 'published_at', b.published_at, 'updated_at', b.updated_at,
        'read_time', b.read_time, 'excerpt', b.excerpt, 'content_md', b.content_md, 'tags', b.tags,
        'cover_image_url', b.cover_image_url, 'seo_title', b.seo_title, 'seo_description', b.seo_description,
        'canonical_url', b.canonical_url, 'focus_keyword', b.focus_keyword,
        'allow_comments', b.allow_comments, 'moderation_mode', b.moderation_mode,
        'view_count', b.view_count, 'is_featured', b.is_featured, 'sort_order', b.sort_order,
        'comment_count', (
            SELECT COUNT(*) FROM public.website_blog_comments c
            WHERE c.post_id = b.id AND c.status = 'approved' AND c.deleted_at IS NULL
        )
    ) ORDER BY b.sort_order ASC, b.published_at DESC), '[]'::jsonb)
    INTO v_blogs
    FROM public.website_blog_posts b
    WHERE b.is_published = TRUE;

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
$function$;
