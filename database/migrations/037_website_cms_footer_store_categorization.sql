-- ============================================================================
-- Migration 037: Website Store vs Ecosystem Product Categorization,
-- Dynamic Header & Footer Settings, and Per-Page Sections CMS Defaults
-- ============================================================================

-- 1. Categorize website_products cleanly into Purchasable Store Software,
--    Dedicated / External Platforms (e.g. offcampuscareer.com), and R&D Pipeline.
ALTER TABLE public.website_products
    ADD COLUMN IF NOT EXISTS is_purchasable BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS catalog_group TEXT NOT NULL DEFAULT 'dedicated_platform',
    ADD COLUMN IF NOT EXISTS external_url TEXT,
    ADD COLUMN IF NOT EXISTS external_label TEXT;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'chk_website_products_catalog_group'
          AND conrelid = 'public.website_products'::regclass
    ) THEN
        ALTER TABLE public.website_products
            ADD CONSTRAINT chk_website_products_catalog_group
            CHECK (catalog_group IN ('store', 'dedicated_platform', 'pipeline'));
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_website_products_catalog_group
    ON public.website_products(catalog_group, is_purchasable, sort_order);

-- Update existing seeded products accurately (idempotent defaults)
UPDATE public.website_products
SET is_purchasable = TRUE,
    catalog_group = 'store',
    updated_at = NOW()
WHERE product_key IN ('apna-school', 'meri-gym', 'apni-coaching')
  AND (is_purchasable = FALSE OR catalog_group <> 'store');

UPDATE public.website_products
SET is_purchasable = FALSE,
    catalog_group = 'dedicated_platform',
    external_url = COALESCE(NULLIF(external_url, ''), 'https://offcampuscareer.com'),
    external_label = COALESCE(NULLIF(external_label, ''), 'Visit offcampuscareer.com'),
    updated_at = NOW()
WHERE product_key = 'offcampuscareer';

UPDATE public.website_products
SET is_purchasable = FALSE,
    catalog_group = 'dedicated_platform'
WHERE product_key IN ('edushamiit-erp', 'kisan-mitra')
  AND catalog_group <> 'dedicated_platform';

UPDATE public.website_products
SET is_purchasable = FALSE,
    catalog_group = 'pipeline'
WHERE product_key IN ('apna-clinic', 'parth-ai', 'shamiit-games')
  AND catalog_group <> 'pipeline';

-- 2. Dynamic Global Header, Navigation & Footer Configuration in website_settings
INSERT INTO public.website_settings (setting_key, description, value_json)
VALUES
(
    'header',
    'Dynamic public header navigation labels, Store tab visibility, Portal button, and primary CTA',
    '{
        "brand_name": "SHAMIIT",
        "legal_subtitle": "Shami Innovation and Technologies LLP",
        "show_store_tab": true,
        "show_cart_icon": true,
        "portal_label": "Portal",
        "portal_route": "/login",
        "cta_label": "Start a Project",
        "cta_route": "/start-a-project",
        "nav_labels": {
            "solutions": "Solutions",
            "store": "Store",
            "products": "Products",
            "industries": "Industries",
            "portfolio": "Portfolio",
            "about": "About",
            "contact": "Contact"
        },
        "custom_links": []
    }'::jsonb
),
(
    'footer',
    'Dynamic public website 5-column footer, quick links, platform links, legal bar, socials, copyright & global CTA banner',
    '{
        "brand_name": "SHAMIIT",
        "legal_name": "Shami Innovation and Technologies LLP",
        "tagline": "Imagine Beyond Imagination.\nEngineer Beyond Expectations.",
        "description": "Engineering intelligent software, AI automation, enterprise platforms and proprietary digital products from Greater Noida, India.",
        "quick_links_title": "Quick Links",
        "quick_links": [
            {"label": "Solutions", "route": "/solutions"},
            {"label": "Software Store", "route": "/shop"},
            {"label": "All Products", "route": "/products"},
            {"label": "Industries", "route": "/industries"},
            {"label": "Portfolio", "route": "/portfolio"},
            {"label": "About Us", "route": "/about"},
            {"label": "Blogs & Insights", "route": "/blog"},
            {"label": "Careers", "route": "/careers"},
            {"label": "FAQ", "route": "/faq"},
            {"label": "Contact", "route": "/contact"}
        ],
        "product_links_title": "Platforms & Store",
        "product_links": [
            {"label": "Apna School (Store)", "route": "/apna-school", "external": false},
            {"label": "Meri Gym (Store)", "route": "/meri-gym", "external": false},
            {"label": "Apni Coaching (Store)", "route": "/apni-coaching", "external": false},
            {"label": "EduSHAMIIT Cloud ERP", "route": "/school-erp", "external": false},
            {"label": "Kisan Mitra", "route": "/kisan-mitra", "external": false},
            {"label": "Offcampuscareer ↗", "route": "https://offcampuscareer.com", "external": true},
            {"label": "Parth AI (R&D)", "route": "/parth-ai", "external": false},
            {"label": "Desktop Games", "route": "/desktop-games", "external": false}
        ],
        "connect_title": "Connect",
        "location": "Greater Noida, Uttar Pradesh, India",
        "llpin_label": "MCA Registered LLP | LLPIN: ABZ-3395",
        "email": "info@shamiit.com",
        "phone": "+91 95484 50539",
        "social_title": "Follow Us",
        "socials": [
            {"name": "LinkedIn", "href": "https://www.linkedin.com/company/shamiit", "icon": "linkedin"},
            {"name": "YouTube", "href": "https://www.youtube.com/@shamiitltd", "icon": "youtube"},
            {"name": "Facebook", "href": "https://www.facebook.com/shamiit", "icon": "facebook"},
            {"name": "WhatsApp", "href": "https://wa.me/919548450539?text=Hello%20SHAMIIT%20Team%2C%20I%20would%20like%20to%20discuss%20a%20software%20or%20technology%20project.", "icon": "whatsapp"}
        ],
        "legal_links": [
            {"label": "Privacy Policy", "route": "/privacy-policy"},
            {"label": "App Privacy Policy", "route": "/app-privacy-policy"},
            {"label": "Terms & Conditions", "route": "/terms-of-service"},
            {"label": "Refund Policy", "route": "/refund-policy"},
            {"label": "Disclaimer", "route": "/disclaimer"},
            {"label": "Testimonials", "route": "/testimonial"},
            {"label": "Cart", "route": "/cart"},
            {"label": "Partner Login", "route": "/login"}
        ],
        "copyright_text": "© 2026 Shami Innovation and Technologies LLP (SHAMIIT). All rights reserved.",
        "default_cta_banner": {
            "show": true,
            "title": "Have a bold idea? ",
            "highlight": "Let’s engineer it.",
            "subtitle": "From concept to scalable product, we turn your vision into real, high-impact digital solutions.",
            "button_label": "Start a Project",
            "button_route": "/start-a-project"
        }
    }'::jsonb
)
ON CONFLICT (setting_key) DO NOTHING;

-- 3. Add Software Store (/shop/) as an editable page in website_pages so its Hero, CTA & SEO are 100% CMS-managed
INSERT INTO public.website_pages
    (page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle, primary_cta_label, primary_cta_href, secondary_cta_label, secondary_cta_href, trust_strip, sections_json, seo_title, seo_description, canonical_path, sort_order)
VALUES
(
    'shop',
    '/shop/',
    'Software Store',
    'OFFICIAL SOFTWARE LICENSES',
    'Official Software',
    'License Store',
    'One-time lifetime product license keys for Apna School, Apni Coaching, and Meri Gym (India & Global Editions). Zero recurring monthly fees.',
    'Explore Commercial Licenses',
    '#store-catalog',
    'All SHAMIIT Products',
    '/products/',
    '[{"icon":"key","title":"Lifetime Activation Keys","desc":"Pay once, activate permanently."},{"icon":"shield","title":"Official SHAMIIT LLP","desc":"Delivered with PDF license certificate."},{"icon":"cloud","title":"Google Drive Sync Ready","desc":"100% customer data ownership."},{"icon":"support","title":"Direct Support","desc":"+91 95484 50539 • info@shamiit.com"}]'::jsonb,
    '{"catalog_title":"Commercial Software Licenses","catalog_subtitle":"Authentic product activation keys synchronized from our official SHAMIIT store catalog.","non_store_note_title":"Looking for EduSHAMIIT Cloud ERP, Offcampuscareer, or Kisan Mitra?","non_store_note_subtitle":"Institutional platforms and dedicated portals live outside the self-serve Store.","cta_banner":{"show":true,"title":"Need Multi-Branch ERP or ","highlight":"Custom Software?","subtitle":"Looking for institutional EduSHAMIIT deployments or custom web & AI applications tailored to your team? Let’s scope it.","button_label":"Start a Project","button_route":"/start-a-project"}}'::jsonb,
    'Software Store | Buy Official SHAMIIT Product Licenses',
    'Buy lifetime activation keys and official India & Global commercial licenses for Apna School, Meri Gym, and Apni Coaching directly from SHAMIIT.',
    '/shop/',
    11
)
ON CONFLICT (page_key) DO NOTHING;

-- 4. Seed structured sections_json defaults for all existing pages without overwriting any admin customizations
UPDATE public.website_pages
SET sections_json = jsonb_strip_nulls(
    CASE page_key
        WHEN 'home' THEN '{
            "products_title": "One innovation ecosystem. ",
            "products_highlight": "Multiple products.",
            "products_subtitle": "Commercial software licenses in our Store alongside dedicated industry platforms and R&D initiatives.",
            "services_title": "Our Services",
            "services_subtitle": "End-to-end technology services to design, build and scale your digital vision.",
            "industries_eyebrow": "INDUSTRIES WE SERVE",
            "industries_title": "Technology built for ",
            "industries_highlight": "every ambition.",
            "process_title": "From your idea to a working solution.",
            "pillars_title": "Engineering-led thinking. Business-focused solutions.",
            "plans_title": "EduSHAMIIT Partner Plans",
            "faqs_title": "Frequently Asked Questions",
            "cta_banner": {
                "show": true,
                "title": "Have a bold idea? ",
                "highlight": "Let’s engineer it.",
                "subtitle": "From concept to scalable product, we turn your vision into real, high-impact digital solutions.",
                "button_label": "Start a Project",
                "button_route": "/start-a-project"
            }
        }'::jsonb
        WHEN 'products' THEN '{
            "store_title": "Commercial Software in Our Store",
            "store_subtitle": "Self-serve software products with lifetime license keys available to purchase in the SHAMIIT Store.",
            "platforms_title": "Dedicated Platforms & External Portals",
            "platforms_subtitle": "Independent platforms, partner ecosystems, and dedicated portals such as offcampuscareer.com — operated separately from store license checkout.",
            "pipeline_title": "Innovation Pipeline & R&D",
            "pipeline_subtitle": "Active research, clinical systems, indigenous AI, and interactive products in development at SHAMIIT.",
            "cta_banner": {
                "show": true,
                "title": "Looking for Custom Software or ",
                "highlight": "Enterprise ERP?",
                "subtitle": "Schedule a technical walkthrough or share your requirements for a tailored institutional deployment.",
                "button_label": "Book a Demo",
                "button_route": "/book-a-meeting"
            }
        }'::jsonb
        WHEN 'solutions' THEN '{
            "catalogue_title": "Core Engineering & Technology Solutions",
            "catalogue_subtitle": "32+ production capabilities across software engineering, AI automation, enterprise systems, cloud, and interactive development.",
            "cta_banner": {
                "show": true,
                "title": "Need the Right Engineering Stack? ",
                "highlight": "Let’s Architect It.",
                "subtitle": "Speak directly with SHAMIIT engineers to design a pragmatic, scalable architecture.",
                "button_label": "Start a Project",
                "button_route": "/start-a-project"
            }
        }'::jsonb
        WHEN 'industries' THEN '{
            "sectors_title": "Industries & Domain Solutions",
            "sectors_subtitle": "Deep operational software and AI engineering across education, healthcare, agriculture, fitness, retail, and enterprise.",
            "cta_banner": {
                "show": true,
                "title": "Building for Your Industry? ",
                "highlight": "Partner With SHAMIIT.",
                "subtitle": "Combine our domain accelerators with bespoke architecture engineered around your workflows.",
                "button_label": "Discuss Your Sector",
                "button_route": "/start-a-project"
            }
        }'::jsonb
        WHEN 'portfolio' THEN '{
            "showcase_title": "Verified Products & Engineering Platforms",
            "showcase_subtitle": "Explore proprietary SHAMIIT products, multi-tenant SaaS architectures, AI initiatives, and interactive software.",
            "cta_banner": {
                "show": true,
                "title": "Want to Build Something ",
                "highlight": "With Us?",
                "subtitle": "Explore how SHAMIIT can turn your technical requirements into a production platform.",
                "button_label": "Start a Project",
                "button_route": "/start-a-project"
            }
        }'::jsonb
        WHEN 'about' THEN '{
            "story_title": "Shami Innovation and Technologies LLP",
            "story_subtitle": "Founded in Greater Noida, India (LLPIN: ABZ-3395), SHAMIIT builds durable software platforms, proprietary SaaS products, and practical AI systems.",
            "cta_banner": {
                "show": true,
                "title": "Have a bold idea? ",
                "highlight": "Let’s engineer it.",
                "subtitle": "Connect with our engineering leadership to discuss custom builds or B2B partnerships.",
                "button_label": "Contact SHAMIIT",
                "button_route": "/contact"
            }
        }'::jsonb
        WHEN 'contact' THEN '{
            "form_title": "Send Us a Message",
            "form_subtitle": "For general enquiries, B2B partnerships, product licensing queries, or support requests.",
            "cta_banner": {
                "show": true,
                "title": "Looking for structured project ",
                "highlight": "scoping?",
                "subtitle": "Share your requirements, timeline and optional specification documents on our dedicated Start a Project intake.",
                "button_label": "Start a Project",
                "button_route": "/start-a-project"
            }
        }'::jsonb
        WHEN 'book-meeting' THEN '{
            "booking_title": "Select Date & Time (IST)",
            "booking_subtitle": "Live slots are synchronized from the SHAMIIT Consultation Desk with double-booking prevention.",
            "cta_banner": {"show": false}
        }'::jsonb
        WHEN 'careers' THEN '{
            "jobs_title": "Current Open Positions",
            "jobs_subtitle": "Every listed role comes directly from our live HR recruitment database.",
            "cta_banner": {"show": false}
        }'::jsonb
        WHEN 'start-project' THEN '{
            "form_title": "Tell Us About Your Project",
            "form_subtitle": "Share objectives, target timeline, and optional specification files directly with our engineering leads.",
            "cta_banner": {"show": false}
        }'::jsonb
        ELSE '{}'::jsonb
    END
) || COALESCE(sections_json, '{}'::jsonb)
WHERE page_key IN ('home','solutions','products','industries','portfolio','about','contact','book-meeting','careers','start-project');

-- Ensure 301 redirect support for /store -> /shop/ (or served natively in SPA)
INSERT INTO public.website_redirects (source_path, target_path, http_status, rationale)
VALUES ('/software-store', '/shop/', 301, 'Normalize software store alias to canonical store')
ON CONFLICT (source_path) DO NOTHING;
