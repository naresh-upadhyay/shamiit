-- ============================================================================
-- Migration 033: Public Website SEO Redirects & Page Metadata Registry
-- Additive, non-destructive, RLS-enabled table for managing SEO redirects and
-- page metadata alongside the statically pre-rendered SHAMIIT marketing site.
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.website_redirects (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    source_path     TEXT NOT NULL UNIQUE,
    target_path     TEXT NOT NULL,
    http_status     INTEGER NOT NULL DEFAULT 301 CHECK (http_status IN (301, 302, 307, 308)),
    rationale       TEXT,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_website_redirects_active_source
    ON public.website_redirects (source_path)
    WHERE is_active = TRUE;

CREATE TABLE IF NOT EXISTS public.website_seo_metadata (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    page_path       TEXT NOT NULL UNIQUE,
    meta_title      TEXT NOT NULL,
    meta_description TEXT NOT NULL,
    h1_heading      TEXT,
    canonical_url   TEXT,
    indexable       BOOLEAN NOT NULL DEFAULT TRUE,
    schema_type     TEXT,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Enable Row Level Security (strict public read for active redirects only; writes require service role / admin)
ALTER TABLE public.website_redirects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_seo_metadata ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS website_redirects_public_read ON public.website_redirects;
CREATE POLICY website_redirects_public_read
    ON public.website_redirects
    FOR SELECT
    TO anon, authenticated
    USING (is_active = TRUE);

DROP POLICY IF EXISTS website_seo_metadata_public_read ON public.website_seo_metadata;
CREATE POLICY website_seo_metadata_public_read
    ON public.website_seo_metadata
    FOR SELECT
    TO anon, authenticated
    USING (indexable = TRUE);

-- Seed verified legacy WordPress / WooCommerce 301 redirects
INSERT INTO public.website_redirects (source_path, target_path, http_status, rationale)
VALUES
    ('/cart/', '/products/', 301, 'Legacy WooCommerce cart utility page consolidated into /products/'),
    ('/checkout/', '/products/', 301, 'Legacy WooCommerce checkout page consolidated into /products/'),
    ('/my-account/', '/products/', 301, 'Legacy WooCommerce account page consolidated into /products/'),
    ('/shop/', '/products/', 301, 'Legacy soft-404 /shop/ page redirected to /products/'),
    ('/apni-coaching-product-key-2/', '/apni-coaching-product-key/', 301, 'Duplicate WordPress slug (-2) consolidated to canonical URL'),
    ('/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-%e2%82%b910000-per-month-2/', '/open-source-stack-for-indian-msmes-building-a-full-digital-backbone-under-%e2%82%b910000-per-month/', 301, 'Duplicate WordPress post slug (-2) consolidated to canonical post'),
    ('/category/uncategorized/', '/blog/', 301, 'Default empty WordPress Uncategorized taxonomy redirected to /blog/')
ON CONFLICT (source_path) DO UPDATE
SET target_path = EXCLUDED.target_path,
    http_status = EXCLUDED.http_status,
    rationale = EXCLUDED.rationale,
    updated_at = NOW();
