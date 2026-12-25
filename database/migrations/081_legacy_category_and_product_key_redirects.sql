-- Preserve legacy WordPress taxonomy category archives via clean permanent 301 redirects
-- Additive & idempotent: preserves any existing CMS redirect rules customized in Website Studio.

INSERT INTO public.website_redirects (source_path, target_path, http_status, rationale)
VALUES
    ('/category/products/', '/products/', 301, 'Legacy WordPress Products taxonomy redirected to /products/'),
    ('/category/software-development-it-rd/', '/solutions/', 301, 'Legacy WordPress Software Development & IT R&D taxonomy redirected to /solutions/'),
    ('/category/business/', '/blog/', 301, 'Legacy WordPress Business taxonomy redirected to /blog/'),
    ('/category/research-desk/', '/blog/', 301, 'Legacy WordPress Research Desk taxonomy redirected to /blog/')
ON CONFLICT (source_path) DO NOTHING;
