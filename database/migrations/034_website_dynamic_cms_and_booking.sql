-- ============================================================================
-- Migration 034: SHAMIIT Dynamic Website CMS, Project Enquiries & Meeting Booking
-- Additive, non-destructive, idempotent, RLS-enabled PostgreSQL migration.
-- Powers all 10 SHAMIIT public pages dynamically from Supabase PostgreSQL:
--   Home, Solutions, Products, Industries, Portfolio, About, Contact,
--   Book a Meeting, Careers (reuses public.recruitment_jobs), Start a Project.
-- ============================================================================

-- 1. Global Website Settings (brand, legal, contact, socials, booking & careers config)
CREATE TABLE IF NOT EXISTS public.website_settings (
    setting_key     TEXT PRIMARY KEY,
    value_json      JSONB NOT NULL DEFAULT '{}'::jsonb,
    description     TEXT,
    updated_by      UUID,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. Dynamic Pages Table (All 10 core screens + extensible CMS pages)
CREATE TABLE IF NOT EXISTS public.website_pages (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    page_key            TEXT NOT NULL UNIQUE,
    slug                TEXT NOT NULL UNIQUE,
    nav_label           TEXT NOT NULL,
    eyebrow             TEXT,
    hero_title          TEXT NOT NULL,
    hero_highlight      TEXT,
    hero_subtitle       TEXT,
    primary_cta_label   TEXT,
    primary_cta_href    TEXT,
    secondary_cta_label TEXT,
    secondary_cta_href  TEXT,
    hero_image_url      TEXT,
    trust_strip         JSONB NOT NULL DEFAULT '[]'::jsonb,
    sections_json       JSONB NOT NULL DEFAULT '{}'::jsonb,
    seo_title           TEXT NOT NULL,
    seo_description     TEXT NOT NULL,
    og_image_url        TEXT,
    canonical_path      TEXT NOT NULL,
    is_published        BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order          INTEGER NOT NULL DEFAULT 0,
    updated_by          UUID,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. Dynamic Products Table (Flagship + Innovation Pipeline)
CREATE TABLE IF NOT EXISTS public.website_products (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    product_key     TEXT NOT NULL UNIQUE,
    name            TEXT NOT NULL,
    category        TEXT NOT NULL,
    status          TEXT NOT NULL DEFAULT 'Live' CHECK (status IN ('Live', 'In Development', 'R&D', 'Research', 'Archived')),
    tier            TEXT NOT NULL DEFAULT 'flagship' CHECK (tier IN ('flagship', 'pipeline')),
    href            TEXT NOT NULL,
    short_desc      TEXT NOT NULL,
    full_desc       TEXT,
    features        JSONB NOT NULL DEFAULT '[]'::jsonb,
    related_links   JSONB NOT NULL DEFAULT '[]'::jsonb,
    icon_name       TEXT DEFAULT 'box',
    icon_color      TEXT DEFAULT '#853BFF',
    theme_class     TEXT DEFAULT 'card-blue',
    badge_class     TEXT DEFAULT 'badge-blue',
    image_url       TEXT,
    is_featured     BOOLEAN NOT NULL DEFAULT TRUE,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order      INTEGER NOT NULL DEFAULT 0,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 4. Dynamic Services Table (Solution Categories + 32+ Services)
CREATE TABLE IF NOT EXISTS public.website_services (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    service_key     TEXT NOT NULL UNIQUE,
    category_slug   TEXT NOT NULL,
    category_title  TEXT NOT NULL,
    category_eyebrow TEXT,
    name            TEXT NOT NULL,
    short_desc      TEXT NOT NULL,
    target_href     TEXT DEFAULT '/service/',
    icon_name       TEXT DEFAULT 'code',
    icon_color      TEXT DEFAULT '#853BFF',
    is_featured     BOOLEAN NOT NULL DEFAULT FALSE,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order      INTEGER NOT NULL DEFAULT 0,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_website_services_cat ON public.website_services (category_slug, sort_order) WHERE is_active = TRUE;

-- 5. Dynamic Industries Table (9 Sectors)
CREATE TABLE IF NOT EXISTS public.website_industries (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    industry_key    TEXT NOT NULL UNIQUE,
    title           TEXT NOT NULL,
    short_desc      TEXT NOT NULL,
    challenges      TEXT,
    solutions_text  TEXT,
    icon_name       TEXT DEFAULT 'building',
    theme_class     TEXT DEFAULT 'card-blue',
    image_url       TEXT,
    related_links   JSONB NOT NULL DEFAULT '[]'::jsonb,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order      INTEGER NOT NULL DEFAULT 0,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 6. Dynamic Portfolio & Case Studies Table
CREATE TABLE IF NOT EXISTS public.website_portfolio (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    project_key     TEXT NOT NULL UNIQUE,
    title           TEXT NOT NULL,
    category        TEXT NOT NULL,
    tags            JSONB NOT NULL DEFAULT '[]'::jsonb,
    status          TEXT NOT NULL DEFAULT 'Live',
    short_desc      TEXT NOT NULL,
    outcome_text    TEXT,
    tech_stack      JSONB NOT NULL DEFAULT '[]'::jsonb,
    case_study_url  TEXT,
    image_url       TEXT,
    is_featured     BOOLEAN NOT NULL DEFAULT TRUE,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order      INTEGER NOT NULL DEFAULT 0,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_website_portfolio_cat ON public.website_portfolio (category, sort_order) WHERE is_active = TRUE;

-- 7. Dynamic FAQs Table
CREATE TABLE IF NOT EXISTS public.website_faqs (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    faq_key         TEXT NOT NULL UNIQUE,
    category        TEXT NOT NULL DEFAULT 'general',
    question        TEXT NOT NULL,
    answer          TEXT NOT NULL,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order      INTEGER NOT NULL DEFAULT 0,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 8. Structured "Start a Project" Enquiries (distinct from general contact_queries)
CREATE TABLE IF NOT EXISTS public.website_project_enquiries (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reference_number    TEXT NOT NULL UNIQUE,
    full_name           TEXT NOT NULL,
    email               TEXT NOT NULL,
    phone               TEXT,
    company_name        TEXT,
    project_type        TEXT NOT NULL,
    estimated_timeline  TEXT,
    budget_range        TEXT,
    project_details     TEXT NOT NULL,
    attachments         JSONB NOT NULL DEFAULT '[]'::jsonb,
    status              TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'reviewing', 'proposal_sent', 'won', 'archived')),
    admin_notes         TEXT,
    source_ip           TEXT,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_project_enquiries_status ON public.website_project_enquiries (status, created_at DESC);

-- 9. Real "Book a Meeting" Reservations (with double-booking prevention!)
CREATE TABLE IF NOT EXISTS public.website_meeting_bookings (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reference_number    TEXT NOT NULL UNIQUE,
    full_name           TEXT NOT NULL,
    email               TEXT NOT NULL,
    phone               TEXT,
    company_name        TEXT,
    meeting_purpose     TEXT NOT NULL,
    discussion_notes    TEXT NOT NULL,
    booking_date        DATE NOT NULL,
    time_slot           TEXT NOT NULL,
    timezone            TEXT NOT NULL DEFAULT 'Asia/Kolkata',
    meeting_platform    TEXT NOT NULL DEFAULT 'Google Meet',
    meeting_link        TEXT,
    status              TEXT NOT NULL DEFAULT 'confirmed' CHECK (status IN ('pending', 'confirmed', 'rescheduled', 'completed', 'cancelled')),
    admin_notes         TEXT,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Prevent double-booking the exact same date & time slot when active
CREATE UNIQUE INDEX IF NOT EXISTS uq_active_meeting_slot
    ON public.website_meeting_bookings (booking_date, time_slot)
    WHERE status IN ('pending', 'confirmed', 'rescheduled');

CREATE INDEX IF NOT EXISTS idx_meeting_bookings_date
    ON public.website_meeting_bookings (booking_date, status);

-- ============================================================================
-- ROW LEVEL SECURITY (Public read active CMS content only; writes via API/Admin)
-- ============================================================================
ALTER TABLE public.website_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_pages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_industries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_portfolio ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_faqs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_project_enquiries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.website_meeting_bookings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS ws_settings_pub_read ON public.website_settings;
CREATE POLICY ws_settings_pub_read ON public.website_settings FOR SELECT TO anon, authenticated USING (TRUE);

DROP POLICY IF EXISTS ws_pages_pub_read ON public.website_pages;
CREATE POLICY ws_pages_pub_read ON public.website_pages FOR SELECT TO anon, authenticated USING (is_published = TRUE);

DROP POLICY IF EXISTS ws_products_pub_read ON public.website_products;
CREATE POLICY ws_products_pub_read ON public.website_products FOR SELECT TO anon, authenticated USING (is_active = TRUE);

DROP POLICY IF EXISTS ws_services_pub_read ON public.website_services;
CREATE POLICY ws_services_pub_read ON public.website_services FOR SELECT TO anon, authenticated USING (is_active = TRUE);

DROP POLICY IF EXISTS ws_industries_pub_read ON public.website_industries;
CREATE POLICY ws_industries_pub_read ON public.website_industries FOR SELECT TO anon, authenticated USING (is_active = TRUE);

DROP POLICY IF EXISTS ws_portfolio_pub_read ON public.website_portfolio;
CREATE POLICY ws_portfolio_pub_read ON public.website_portfolio FOR SELECT TO anon, authenticated USING (is_active = TRUE);

DROP POLICY IF EXISTS ws_faqs_pub_read ON public.website_faqs;
CREATE POLICY ws_faqs_pub_read ON public.website_faqs FOR SELECT TO anon, authenticated USING (is_active = TRUE);

-- Sensitive lead & booking tables: NO direct anon SELECT! Only FastAPI / service_role / authenticated admin
DROP POLICY IF EXISTS ws_project_enquiries_admin ON public.website_project_enquiries;
CREATE POLICY ws_project_enquiries_admin ON public.website_project_enquiries FOR ALL TO service_role USING (TRUE) WITH CHECK (TRUE);

DROP POLICY IF EXISTS ws_meeting_bookings_admin ON public.website_meeting_bookings;
CREATE POLICY ws_meeting_bookings_admin ON public.website_meeting_bookings FOR ALL TO service_role USING (TRUE) WITH CHECK (TRUE);

-- ============================================================================
-- SEED VERIFIED SHAMIIT DATA (Idempotent ON CONFLICT DO NOTHING / safe updates)
-- Zero fabricated metrics, awards, employee counts, or fake job vacancies.
-- ============================================================================

INSERT INTO public.website_settings (setting_key, description, value_json)
VALUES
(
    'global',
    'Global SHAMIIT corporate identity, contact channels, and social links',
    '{
        "brand": "SHAMIIT",
        "legal_name": "Shami Innovation and Technologies LLP",
        "tagline": "Imagine Beyond Imagination. Engineer Beyond Expectations.",
        "domain": "https://shamiit.com",
        "llpin": "ABZ-3395",
        "registration": "MCA Registered LLP",
        "city": "Greater Noida",
        "state": "Uttar Pradesh",
        "country": "India",
        "location_full": "Greater Noida, Uttar Pradesh, India",
        "registered_office": "Plot No. 37 Dayanatpur Jewar, Greater Noida, Uttar Pradesh 203135, India",
        "email": "info@shamiit.com",
        "support_email": "support@shamiit.com",
        "phone_display": "+91 95484 50539",
        "phone_href": "tel:+919548450539",
        "whatsapp_href": "https://wa.me/919548450539?text=Hello%20SHAMIIT%20Team%2C%20I%20would%20like%20to%20discuss%20a%20software%20or%20technology%20project.",
        "socials": [
            {"name": "LinkedIn", "href": "https://www.linkedin.com/company/shamiit", "icon": "linkedin"},
            {"name": "YouTube", "href": "https://www.youtube.com/@shamiitltd", "icon": "youtube"},
            {"name": "Facebook", "href": "https://www.facebook.com/shamiit", "icon": "facebook"},
            {"name": "X", "href": "https://twitter.com/shamiit", "icon": "x"}
        ]
    }'::jsonb
),
(
    'booking',
    'Dynamic consultation meeting availability rules (IST)',
    '{
        "timezone": "Asia/Kolkata",
        "timezone_label": "IST",
        "working_days": [1, 2, 3, 4, 5, 6],
        "slot_duration_minutes": 30,
        "advance_days": 30,
        "min_notice_hours": 2,
        "platform": "Google Meet / Zoom",
        "slots": ["10:00 AM", "10:30 AM", "11:00 AM", "11:30 AM", "12:00 PM", "12:30 PM", "02:00 PM", "02:30 PM", "03:00 PM", "03:30 PM", "04:00 PM", "04:30 PM"],
        "purposes": ["Custom Software Discussion", "AI Agents & Automation", "EduSHAMIIT B2B Partnership", "Product Demo (Apna School / Meri Gym / Apni Coaching)", "Cloud & Modernization", "General Consultation"]
    }'::jsonb
),
(
    'careers',
    'Careers page culture, benefits, and recruitment hub configuration',
    '{
        "hq_institute_id": "00000000-0000-0000-0000-000000000001",
        "culture_title": "Life at SHAMIIT",
        "culture_body": "We believe great ideas come from empowered builders. At SHAMIIT, you work on real multi-industry software products, explore applied AI, and grow in a culture that values engineering ownership, curiosity, and practical impact.",
        "benefits": [
            {"icon": "laptop", "title": "Work on Real Products"},
            {"icon": "layers", "title": "Learn & UpSkill"},
            {"icon": "rocket", "title": "Growth Opportunities"},
            {"icon": "clock", "title": "Flexible Work Culture"},
            {"icon": "users", "title": "Collaborative Environment"},
            {"icon": "sparkles", "title": "Innovation Freedom"},
            {"icon": "heart", "title": "Work-Life Balance"},
            {"icon": "award", "title": "Performance Recognition"}
        ],
        "categories": ["All Roles", "Development", "Design", "Product", "Marketing", "Operations"]
    }'::jsonb
)
ON CONFLICT (setting_key) DO NOTHING;

-- Seed all 10 SHAMIIT Website Pages matching D:\SHAMIIT\NEW ui
INSERT INTO public.website_pages
    (page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle, primary_cta_label, primary_cta_href, secondary_cta_label, secondary_cta_href, trust_strip, seo_title, seo_description, canonical_path, sort_order)
VALUES
('home', '/', 'Home', 'SOFTWARE • AI • DIGITAL INNOVATION', 'We engineer', 'what’s next.', 'We build intelligent software, AI-powered workflows and digital products that solve real problems, create impact and drive long-term growth.', 'Discuss your project', '/start-a-project/', 'Explore our products', '/products/',
 '[{"icon":"code","title":"Software Engineering","desc":"Build robust, scalable solutions"},{"icon":"cpu","title":"AI & Automation","desc":"Turn ideas into intelligent workflows"},{"icon":"layers","title":"Enterprise Platforms","desc":"Digitize, integrate and scale operations"},{"icon":"box","title":"Digital Products","desc":"Our own products across education, fitness, agriculture, careers and more"}]'::jsonb,
 'SHAMIIT | Software Engineering, AI & Digital Products — Greater Noida, India',
 'Shami Innovation and Technologies LLP (SHAMIIT, LLPIN: ABZ-3395) engineers custom software, AI automation, enterprise ERP platforms, and proprietary digital products including Apna School, Meri Gym, Apni Coaching, EduSHAMIIT ERP, Kisan Mitra, and Offcampuscareer.', '/', 1),

('solutions', '/solutions/', 'Solutions', 'End-to-End Engineering', 'Our', 'Solutions', 'Comprehensive technology solutions to build, transform and scale your business in the digital era.', 'Discuss Your Requirement', '/start-a-project/', 'Explore All Services', '/service/',
 '[{"icon":"layers","title":"End-to-End Capabilities","desc":"From idea to scale, we have you covered."},{"icon":"cpu","title":"Technology-Led Approach","desc":"Modern, reliable and future-ready solutions."},{"icon":"target","title":"Industry-Focused","desc":"Solutions for real business challenges."},{"icon":"box","title":"Scalable & Flexible","desc":"Built to grow with your business."}]'::jsonb,
 'Solutions | Software Engineering, AI, ERP & Cloud — SHAMIIT',
 'Comprehensive technology solutions from SHAMIIT covering custom software, AI agents & automation, enterprise platforms, web & mobile apps, cloud/DevOps, UI/UX, games, and consulting.', '/solutions/', 2),

('products', '/products/', 'Products', 'Product Ecosystem', 'Our', 'Products', 'Purpose-built digital products that solve real-world problems across education, fitness, agriculture, careers and more.', 'Explore All Products', '#product-suite', 'Innovation Pipeline', '#pipeline',
 '[{"icon":"rocket","title":"Domain-Focused Products","desc":"Built for real, everyday needs."},{"icon":"layers","title":"Scalable & Reliable","desc":"Engineered for institutions and businesses."},{"icon":"shield","title":"Secure & Compliant","desc":"Data privacy and structured architecture."},{"icon":"sparkles","title":"Continuously Evolving","desc":"Regular updates and new capabilities."}]'::jsonb,
 'Products Ecosystem | Apna School, Meri Gym, EduSHAMIIT ERP & More — SHAMIIT',
 'Explore SHAMIIT’s proprietary digital product suite: Apna School, Meri Gym, Apni Coaching, EduSHAMIIT ERP, Kisan Mitra, Offcampuscareer, Apna Clinic, Parth AI, and SHAMIIT Games.', '/products/', 3),

('industries', '/industries/', 'Industries', 'Sector Expertise', 'Industries', 'We Serve', 'Industry-focused technology solutions and digital products that solve real business challenges and create long-term impact.', 'Explore Industries', '#focused-industries', 'Discuss Your Needs', '/start-a-project/',
 '[{"icon":"target","title":"Domain Expertise","desc":"Deep understanding of industry needs."},{"icon":"layers","title":"Tailored Solutions","desc":"Built for real-world operations."},{"icon":"sparkles","title":"Scalable & Future-Ready","desc":"Grow with flexible, modern technology."},{"icon":"shield","title":"Reliable & Secure","desc":"Performance, privacy and security."}]'::jsonb,
 'Industries We Serve | Education, Healthcare, AgriTech, Fitness & Enterprise — SHAMIIT',
 'SHAMIIT builds tailored software, AI automation, and products across Education, Healthcare, Agriculture, Retail & E-Commerce, Fitness, Startups & SMEs, HR, Enterprises, and Gaming.', '/industries/', 4),

('portfolio', '/portfolio/', 'Portfolio', 'Our Work', 'Our', 'Portfolio', 'A showcase of our work, products and real-world solutions across multiple industries.', 'View All Projects', '#explore-work', 'Discuss Your Project', '/start-a-project/',
 '[{"icon":"layers","title":"Real-World Solutions","desc":"Built for actual business needs."},{"icon":"code","title":"Diverse Technologies","desc":"Web, Mobile, AI, Cloud and more."},{"icon":"box","title":"Multiple Industries","desc":"Education, Healthcare, Agriculture and more."},{"icon":"shield","title":"Product + Custom Projects","desc":"Our own products and engineering platforms."}]'::jsonb,
 'Portfolio | SHAMIIT Products, ERP Platforms, AI & Interactive Engineering',
 'Explore verified SHAMIIT platforms, enterprise SaaS products, AI R&D initiatives, and interactive software engineered by Shami Innovation and Technologies LLP.', '/portfolio/', 5),

('about', '/about/', 'About', 'About SHAMIIT', 'About', 'SHAMIIT', 'A technology company engineering intelligent solutions, scalable platforms and impactful digital products.', 'Get to Know Us', '#our-story', 'Our Journey', '#different',
 '[{"icon":"code","title":"Engineering-Driven","desc":"Built by a focused technology team."},{"icon":"layers","title":"Product-Focused","desc":"Real products solving real problems."},{"icon":"cpu","title":"Innovation-Led","desc":"Exploring AI, automation and next-gen tech."},{"icon":"shield","title":"Trusted & Compliant","desc":"MCA Registered LLP | LLPIN: ABZ-3395"}]'::jsonb,
 'About SHAMIIT | Shami Innovation and Technologies LLP (LLPIN: ABZ-3395)',
 'Learn about Shami Innovation and Technologies LLP (SHAMIIT), an MCA-registered software engineering, AI, and digital product innovation company in Greater Noida, India.', '/about/', 6),

('contact', '/contact/', 'Contact', 'Contact', 'Contact', 'Us', 'Let’s discuss your idea, project or technology requirement. Our team is here to help you build the right solution.', 'Start a Project', '/start-a-project/', 'Book a Meeting', '/book-a-meeting/',
 '[{"icon":"rocket","title":"Quick Response","desc":"Direct response from our engineering desk."},{"icon":"users","title":"Expert Consultation","desc":"Practical guidance from our technical team."},{"icon":"code","title":"Solution-Oriented","desc":"From idea to working implementation."},{"icon":"shield","title":"Secure & Confidential","desc":"Your information stays strictly private."}]'::jsonb,
 'Contact SHAMIIT | Email, Phone, Office & General Enquiries',
 'Contact Shami Innovation and Technologies LLP (SHAMIIT, Greater Noida, India). Email info@shamiit.com, call or WhatsApp +91 95484 50539, or book a consultation meeting.', '/contact/', 7),

('book-meeting', '/book-a-meeting/', 'Book a Meeting', 'Schedule Consultation', 'Book a', 'Meeting', 'Schedule a convenient time to discuss your idea, project requirement or technology needs with our team.', 'Select Date & Time', '#booking-interface', 'Start a Project', '/start-a-project/',
 '[{"icon":"calendar","title":"Choose a Time","desc":"Pick a live available date and slot."},{"icon":"users","title":"Meet Our Experts","desc":"Discuss requirements and get technical guidance."},{"icon":"sparkles","title":"Plan the Next Steps","desc":"Explore solutions, timelines and roadmap."}]'::jsonb,
 'Book a Meeting | Schedule a Consultation With SHAMIIT',
 'Schedule a live consultation meeting with SHAMIIT’s engineering team via Google Meet or Zoom. Real-time IST slot availability with instant confirmation.', '/book-a-meeting/', 8),

('careers', '/careers/', 'Careers', 'Careers', 'Build Your Career', 'with SHAMIIT', 'Be a part of a team that engineers innovative products, solves real-world problems and creates lasting impact.', 'View Open Positions', '#open-positions', 'Life at SHAMIIT', '#life-at-shamiit',
 '[{"icon":"sparkles","title":"Meaningful Work","desc":"Build products that create real impact."},{"icon":"users","title":"Collaborative Team","desc":"Learn, share and grow together."},{"icon":"rocket","title":"Career Growth","desc":"Clear and merit-based opportunities."},{"icon":"heart","title":"People-First Culture","desc":"A supportive, inclusive work environment."}]'::jsonb,
 'Careers at SHAMIIT | Build, Innovate & Grow With Our Engineering Team',
 'Explore verified open roles, engineering culture, and growth opportunities at Shami Innovation and Technologies LLP (SHAMIIT) in Greater Noida, India.', '/careers/', 9),

('start-project', '/start-a-project/', 'Start a Project', 'Project Scoping', 'Start a', 'Project', 'Have an idea, requirement or business challenge? Let’s turn it into a powerful, scalable and impactful solution.', 'Submit Requirements', '#project-form', 'How We Work', '#what-next',
 '[{"icon":"rocket","title":"From Idea to Launch","desc":"End-to-end project execution."},{"icon":"layers","title":"Right Technology","desc":"Modern, scalable and secure."},{"icon":"users","title":"Dedicated Team","desc":"Work directly with our experts."},{"icon":"shield","title":"Transparent & Reliable","desc":"Clear process, updates and delivery."}]'::jsonb,
 'Start a Project | Structured Software, AI & Product Enquiry — SHAMIIT',
 'Share your project requirements, timeline, and optional attachments with SHAMIIT to receive a tailored technical roadmap and engineering proposal.', '/start-a-project/', 10)
ON CONFLICT (page_key) DO NOTHING;

-- Seed Products (6 flagship + 3 pipeline)
INSERT INTO public.website_products
    (product_key, name, category, status, tier, href, short_desc, full_desc, icon_name, icon_color, theme_class, badge_class, image_url, sort_order)
VALUES
('apna-school', 'Apna School', 'School Management', 'Live', 'flagship', '/apna-school/', 'Complete digital solution for modern schools.', 'Apna School unifies admissions, attendance, fee tracking, report cards, parent communication, and classroom updates into a clean, mobile-friendly platform built for modern schools.', 'graduation', '#2563EB', 'card-blue', 'badge-blue', '/_site/images/product-apna-school.webp', 1),
('meri-gym', 'Meri Gym', 'Gym & Fitness', 'Live', 'flagship', '/meri-gym/', 'Manage members, plans, attendance and operations.', 'Meri Gym streamlines everyday fitness club management — member onboarding, flexible renewals, attendance logs, trainer schedules, and billing receipts.', 'dumbbell', '#EA580C', 'card-slate', 'badge-orange', '/_site/images/product-meri-gym.webp', 2),
('apni-coaching', 'Apni Coaching', 'Coaching Management', 'Live', 'flagship', '/apni-coaching/', 'Run your coaching institute smarter and more efficiently.', 'Apni Coaching gives coaching centers and test-prep academies complete control over batches, enrollments, fees, attendance, mock tests, and study notes.', 'book', '#7C3AED', 'card-violet', 'badge-violet', '/_site/images/product-apni-coaching.webp', 3),
('edushamiit-erp', 'EduSHAMIIT ERP', 'Education ERP', 'Live', 'flagship', '/school-erp/', 'A comprehensive ERP for educational institutions.', 'EduSHAMIIT ERP is a multi-tenant cloud operating system for schools, colleges, and multi-branch educational groups — powering academics, finance, HR, live classes, AI insights, and white-label partner portals.', 'layers', '#0284C7', 'card-sky', 'badge-sky', NULL, 4),
('kisan-mitra', 'Kisan Mitra', 'AgriTech Platform', 'In Development', 'flagship', '/kisan-mitra/', 'Digital support for farmers with intelligent agricultural tools.', 'Kisan Mitra is SHAMIIT’s AgriTech initiative bringing multilingual, practical AI-assisted crop guidance, seasonal insights, and accessible market updates to Indian farmers.', 'leaf', '#16A34A', 'card-green', 'badge-green', NULL, 5),
('offcampuscareer', 'Offcampuscareer', 'Career & Placement', 'Live', 'flagship', '/offcampuscareer/', 'Jobs, internships and career opportunities for students and freshers.', 'Offcampuscareer connects students, fresh graduates, and emerging professionals with curated off-campus jobs, internships, and employer hiring pipelines.', 'briefcase', '#D97706', 'card-amber', 'badge-amber', NULL, 6),
('apna-clinic', 'Apna Clinic', 'Healthcare OPD', 'In Development', 'pipeline', '/products/#pipeline', 'A digital healthcare platform for clinics and healthcare providers.', 'Digital OPD workflow, patient scheduling, prescription records, and clinic operations platform.', 'heart', '#EC4899', 'card-violet', 'badge-violet', NULL, 7),
('parth-ai', 'Parth AI', 'AI Research Lab', 'R&D', 'pipeline', '/parth-ai/', 'Our AI research and product lab for intelligent, real-world solutions.', 'Research and development initiative exploring indigenous domain-specific AI systems and language workflows.', 'brain', '#853BFF', 'card-violet', 'badge-violet', NULL, 8),
('shamiit-games', 'SHAMIIT Games', 'Interactive & Games', 'Research', 'pipeline', '/desktop-games/', 'Games and interactive experiences for education, training and entertainment.', 'Interactive mobile and desktop games studio including casual arcade experiences and AI-assisted game testing.', 'gamepad', '#16A34A', 'card-green', 'badge-green', NULL, 9)
ON CONFLICT (product_key) DO NOTHING;

-- Seed 9 Industries
INSERT INTO public.website_industries
    (industry_key, title, short_desc, icon_name, theme_class, related_links, sort_order)
VALUES
('education', 'Education & Training', 'Digital platforms for schools, colleges, coaching and learning institutions.', 'graduation', 'card-blue', '[{"label":"Apna School","href":"/apna-school/"},{"label":"Apni Coaching","href":"/apni-coaching/"},{"label":"EduSHAMIIT ERP","href":"/school-erp/"}]'::jsonb, 1),
('healthcare', 'Healthcare', 'Technology solutions for clinics, healthcare providers and patient management.', 'heart', 'card-violet', '[{"label":"Apna Clinic (In Dev)","href":"/products/#pipeline"},{"label":"Custom Software","href":"/software-development/"}]'::jsonb, 2),
('agriculture', 'Agriculture', 'Digital tools for farmers, agri-businesses and the agriculture ecosystem.', 'leaf', 'card-green', '[{"label":"Kisan Mitra","href":"/kisan-mitra/"},{"label":"Kisan Mitra MOAT","href":"/kisan-mitra-moat/"}]'::jsonb, 3),
('retail', 'Retail & E-Commerce', 'Scalable digital solutions for retail businesses and online commerce.', 'shopping', 'card-sky', '[{"label":"E-Commerce Dev","href":"/service/#design-growth"},{"label":"Inventory Systems","href":"/service/#enterprise-systems"}]'::jsonb, 4),
('fitness', 'Fitness & Wellness', 'Management and engagement platforms for gyms, fitness centers and wellness businesses.', 'dumbbell', 'card-slate', '[{"label":"Meri Gym","href":"/meri-gym/"}]'::jsonb, 5),
('startups', 'Startups & SMEs', 'End-to-end technology support to build, launch and scale innovative businesses.', 'rocket', 'card-amber', '[{"label":"Start a Project","href":"/start-a-project/"},{"label":"Custom Software","href":"/software-development/"}]'::jsonb, 6),
('hr', 'HR & Recruitment', 'Digital solutions for hiring, workforce management and talent engagement.', 'briefcase', 'card-blue', '[{"label":"Offcampuscareer","href":"/offcampuscareer/"},{"label":"Careers","href":"/careers/"}]'::jsonb, 7),
('enterprises', 'Enterprises', 'Custom, secure and integrated platforms for large and complex organizations.', 'building', 'card-slate', '[{"label":"Cloud & DevOps","href":"/service/#cloud-devops"},{"label":"ERP & CRM","href":"/service/#enterprise-systems"}]'::jsonb, 8),
('gaming', 'Gaming & Interactive Experiences', 'Games, gamification and interactive experiences for education, training and entertainment.', 'gamepad', 'card-violet', '[{"label":"Game Development","href":"/game-development/"},{"label":"Desktop Games","href":"/desktop-games/"}]'::jsonb, 9)
ON CONFLICT (industry_key) DO NOTHING;

-- Seed Portfolio Showcase
INSERT INTO public.website_portfolio
    (project_key, title, category, tags, status, short_desc, tech_stack, case_study_url, image_url, sort_order)
VALUES
('edushamiit-erp', 'EduSHAMIIT Cloud ERP', 'ERP / Enterprise', '["Product","Education ERP"]'::jsonb, 'Live', 'Multi-tenant institutional OS with custom domain routing, live classrooms, LMS, HR, finance, and partner control plane.', '["Flutter","FastAPI","Supabase PostgreSQL","LiveKit","Docker"]'::jsonb, '/school-erp/', NULL, 1),
('apna-school', 'Apna School Platform', 'Products', '["Product","Education"]'::jsonb, 'Live', 'Complete digital solution for modern schools covering admissions, attendance, fees, grading, and parent updates.', '["Flutter","FastAPI","PostgreSQL"]'::jsonb, '/apna-school/', '/_site/images/product-apna-school.webp', 2),
('meri-gym', 'Meri Gym Suite', 'Mobile Apps', '["Product","Fitness"]'::jsonb, 'Live', 'Manage members, plans, attendance, trainer schedules, and billing for India and international gyms.', '["Flutter","FastAPI","PostgreSQL"]'::jsonb, '/meri-gym/', '/_site/images/product-meri-gym.webp', 3),
('apni-coaching', 'Apni Coaching System', 'Web Apps', '["Product","Education"]'::jsonb, 'Live', 'Run coaching institutes smarter with batches, enrollments, fees, mock tests, and study notes.', '["Flutter","FastAPI","PostgreSQL"]'::jsonb, '/apni-coaching/', '/_site/images/product-apni-coaching.webp', 4),
('kisan-mitra', 'Kisan Mitra AI', 'AI & Automation', '["Product","AgriTech"]'::jsonb, 'In Development', 'Multilingual AI advisory platform focused on practical crop support and accessible farming insights.', '["Python","LLM / RAG","Mobile"]'::jsonb, '/kisan-mitra/', NULL, 5),
('parth-ai', 'Parth AI Research', 'AI & Automation', '["R&D","AI"]'::jsonb, 'R&D', 'Foundational research desk exploring indigenous AI architectures, domain datasets, and efficient inference.', '["Python","PyTorch","Evaluation"]'::jsonb, '/parth-ai/', NULL, 6),
('offcampuscareer', 'Offcampuscareer Portal', 'Web Apps', '["Product","Career & Placement"]'::jsonb, 'Live', 'Jobs, internships, Training & Internship Program (TIP), and campus hiring ecosystem.', '["Web","API","PostgreSQL"]'::jsonb, '/offcampuscareer/', NULL, 7),
('shamiit-games', 'SHAMIIT Games Studio', 'Games & Interactive', '["Games","Interactive"]'::jsonb, 'Live', 'Mobile and desktop casual games development including AI-assisted testing and player retention engineering.', '["Game Engine","Desktop","Mobile"]'::jsonb, '/desktop-games/', NULL, 8),
('master-control-plane', 'Master Partner Control Plane', 'ERP / Enterprise', '["Cloud Platform","B2B"]'::jsonb, 'Live', 'Centralized B2B onboarding, automated TLS domains, Razorpay/SMS gateway hubs, and RBAC administration.', '["Flutter Web","FastAPI","Supabase","Nginx"]'::jsonb, '/login', NULL, 9)
ON CONFLICT (project_key) DO NOTHING;

-- Seed Core Solution Highlights + key services
INSERT INTO public.website_services
    (service_key, category_slug, category_title, category_eyebrow, name, short_desc, target_href, icon_name, icon_color, is_featured, sort_order)
VALUES
('custom-software', 'core-software', 'Core Software & Application Development', 'Engineering Foundations', 'Custom Software Development', 'Custom, scalable and high-performance software solutions tailored for real business needs.', '/software-development/', 'code', '#7C3AED', TRUE, 1),
('web-dev', 'core-software', 'Core Software & Application Development', 'Engineering Foundations', 'Website Development', 'Fast, responsive, SEO-ready corporate websites, portals, and conversion-focused landing systems.', '/service/#core-software', 'globe', '#0284C7', FALSE, 2),
('web-mobile-apps', 'core-software', 'Core Software & Application Development', 'Engineering Foundations', 'Web & Mobile Applications', 'High-performance web and mobile applications that deliver real user value.', '/service/#core-software', 'smartphone', '#0284C7', TRUE, 3),
('desktop-apps', 'core-software', 'Core Software & Application Development', 'Engineering Foundations', 'Desktop Application Development', 'Cross-platform software for Windows, Linux, and macOS tailored for operations and enterprise teams.', '/service/#core-software', 'code', '#6366F1', FALSE, 4),
('api-dev', 'core-software', 'Core Software & Application Development', 'Engineering Foundations', 'API Development & Integration', 'REST/WebSocket APIs, third-party payment/SMS/ERP gateways, and secure service integrations.', '/service/#core-software', 'layers', '#0EA5E9', FALSE, 5),
('db-engineering', 'core-software', 'Core Software & Application Development', 'Engineering Foundations', 'Database Engineering', 'PostgreSQL/Supabase schema design, indexing, migrations, RLS, and query optimization.', '/service/#core-software', 'shield', '#10B981', FALSE, 6),
('ai-automation', 'ai-automation', 'AI, Automation & Intelligent Systems', 'Applied Intelligence', 'AI & Automation', 'AI-powered workflows, intelligent agents and process automation.', '/service/#ai-automation', 'sparkles', '#9333EA', TRUE, 7),
('ai-calling', 'ai-automation', 'AI, Automation & Intelligent Systems', 'Applied Intelligence', 'AI Calling Agents', 'Automated voice workflows for reminders, enquiry qualification, and structured follow-ups.', '/service/#ai-automation', 'phone', '#853BFF', FALSE, 8),
('enterprise-platforms', 'enterprise-systems', 'Connected Enterprise & Institutional Systems', 'Operations Backbone', 'Enterprise Platforms', 'ERP, CRM and integrated platforms to digitize and scale operations.', '/school-erp/', 'layers', '#2563EB', TRUE, 9),
('hrms', 'enterprise-systems', 'Connected Enterprise & Institutional Systems', 'Operations Backbone', 'HRMS & Workforce Systems', 'Recruitment, onboarding, attendance, leave management, training, and payroll workflows.', '/service/#enterprise-systems', 'users', '#6D28D9', FALSE, 10),
('cloud-devops', 'cloud-devops', 'Cloud, Infrastructure & Maintenance', 'Reliability & Scale', 'Cloud & DevOps', 'Reliable, secure and cost-efficient cloud infrastructure and deployment.', '/service/#cloud-devops', 'cloud', '#0891B2', TRUE, 11),
('modernization', 'cloud-devops', 'Cloud, Infrastructure & Maintenance', 'Reliability & Scale', 'Application Modernization', 'Migrating legacy monoliths and outdated websites into fast, secure, SEO-friendly architectures.', '/service/#cloud-devops', 'rocket', '#0EA5E9', FALSE, 12),
('ui-ux-growth', 'design-growth', 'Design, E-Commerce & Digital Growth', 'Experience & Acquisition', 'UI/UX & Digital Growth', 'User-centric design, better user experiences and measurable growth.', '/service/#design-growth', 'pen', '#7C3AED', TRUE, 13),
('technical-seo', 'design-growth', 'Design, E-Commerce & Digital Growth', 'Experience & Acquisition', 'Technical SEO & Audits', 'Crawlability audits, URL migration maps, structured data, sitemaps, and Core Web Vitals optimization.', '/service/#design-growth', 'search', '#16A34A', FALSE, 14),
('gaming-interactive', 'gaming', 'Gaming & Interactive Experiences', 'Interactive Studio', 'Gaming & Interactive', 'Engaging games and interactive experiences for education, training and entertainment.', '/game-development/', 'gamepad', '#853BFF', TRUE, 15),
('tech-consulting', 'consulting-talent', 'Consulting, Talent & Ecosystem Services', 'Strategic Partnership', 'Technology Consulting', 'Strategic tech guidance to turn ideas into scalable, business-ready solutions.', '/service/#consulting-talent', 'target', '#0284C7', TRUE, 16)
ON CONFLICT (service_key) DO NOTHING;

-- Seed FAQs
INSERT INTO public.website_faqs (faq_key, category, question, answer, sort_order)
VALUES
('specialize', 'general', 'What does SHAMIIT specialize in?', 'SHAMIIT (Shami Innovation and Technologies LLP) specializes in custom software engineering, web and mobile app development, AI agents and automation, multi-tenant ERP and CRM systems, cloud/DevOps infrastructure, and proprietary digital products across education, fitness, agriculture, careers, and interactive games.', 1),
('erp-vs-school', 'products', 'How do EduSHAMIIT ERP and Apna School differ?', 'Apna School is a streamlined digital school management solution for individual schools. EduSHAMIIT ERP is our comprehensive multi-tenant cloud ERP engineered for larger schools, colleges, multi-branch groups, and white-label B2B partners.', 2),
('ai-services', 'ai', 'What AI development and automation services do you offer?', 'We build practical AI solutions including generative AI workflows, RAG knowledge assistants, conversational chatbots with live-agent handover, AI calling workflows, and business process automation designed around measurable operational payback.', 3),
('registered-company', 'company', 'Is SHAMIIT a registered Indian technology company?', 'Yes. SHAMIIT is the brand of Shami Innovation and Technologies LLP, an MCA-registered Limited Liability Partnership (LLPIN: ABZ-3395) based in Greater Noida, Uttar Pradesh, India.', 4),
('start-project', 'process', 'How can I start a project or book a consultation?', 'Submit your structured requirements on /start-a-project/, schedule a live consultation slot on /book-a-meeting/, email info@shamiit.com, or call/WhatsApp +91 95484 50539.', 5)
ON CONFLICT (faq_key) DO NOTHING;
