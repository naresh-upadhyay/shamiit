-- ============================================================================
-- Migration 039: Redact Confidential Internal Technology Stacks from All
-- Public-Facing Website Tables & SEO Knowledge Graph
-- Keeps public descriptions focused strictly on capabilities, outcomes, and security.
-- ============================================================================

-- 1. Redact internal stack details from public Products
UPDATE public.website_products
SET
    full_desc = 'EduSHAMIIT ERP is SHAMIIT''s flagship multi-tenant cloud operating system built for K-12 schools, colleges, universities, and multi-branch educational trusts. Built on a dedicated multi-tenant cloud architecture with integrated live classrooms and custom-domain B2B partner routing, it unifies admissions, automated ledger & online UPI fees, smart attendance, exam report cards, timetable orchestration, HR/payroll, library, transport, and role-based parent/faculty portals.',
    features = '[
        {"title": "Multi-Branch & Partner White-Label", "desc": "Provision dedicated school domains, custom branding, and centralized B2B partner administration from one control plane."},
        {"title": "Admissions, Fees & Online UPI", "desc": "Customizable fee structures, sibling concessions, online checkout, instant GST/fee receipts, and defaulter tracking."},
        {"title": "Exams, Grading & Report Cards", "desc": "Configurable GPA/percentage grading scales, admit cards, marks entry, and printable verified progress reports."},
        {"title": "Live Classes, LMS & AI Workflows", "desc": "Integrated virtual classrooms, digital homework, attendance telemetry, and automated parent WhatsApp notifications."},
        {"title": "Staff HR, Payroll & Biometrics", "desc": "Track teacher attendance, leave approvals, monthly salary slips, and duty timetables cleanly."},
        {"title": "Enterprise Cloud Security", "desc": "Strict tenant-level data isolation, role-based access control, DPDP Act 2023 compliance, and encrypted backups."}
    ]'::jsonb,
    updated_at = NOW()
WHERE product_key = 'edushamiit-erp';

UPDATE public.website_products
SET
    full_desc = 'SHAMIIT Games Studio develops high-craft mobile and desktop interactive games with AI-assisted quality workflows — including Typing Guru, Keyboard Jump, Keyboard Ninja, and live Google Play titles.',
    updated_at = NOW()
WHERE product_key = 'shamiit-games';

-- 2. Replace Portfolio internal tech_stack tags with capability & domain tags
UPDATE public.website_portfolio SET tech_stack = '["Multi-Tenant Cloud", "Live Classrooms", "Web & Mobile", "B2B Partner Routing"]'::jsonb, updated_at = NOW() WHERE project_key = 'edushamiit-erp';
UPDATE public.website_portfolio SET tech_stack = '["Desktop & Mobile", "Offline Sync", "Google Drive Backup"]'::jsonb, updated_at = NOW() WHERE project_key = 'apna-school';
UPDATE public.website_portfolio SET tech_stack = '["Web & Mobile", "Member Billing", "Attendance Tracking"]'::jsonb, updated_at = NOW() WHERE project_key = 'meri-gym';
UPDATE public.website_portfolio SET tech_stack = '["Batch Management", "Web & Mobile", "Installment Billing"]'::jsonb, updated_at = NOW() WHERE project_key = 'apni-coaching';
UPDATE public.website_portfolio SET tech_stack = '["Applied AI", "Multilingual Voice", "AgriTech Advisory"]'::jsonb, updated_at = NOW() WHERE project_key = 'kisan-mitra';
UPDATE public.website_portfolio SET tech_stack = '["Indigenous AI R&D", "Domain Datasets", "Efficient Inference"]'::jsonb, updated_at = NOW() WHERE project_key = 'parth-ai';
UPDATE public.website_portfolio SET tech_stack = '["Web Portal", "Assessments", "Career Placement"]'::jsonb, updated_at = NOW() WHERE project_key = 'offcampuscareer';
UPDATE public.website_portfolio SET tech_stack = '["Interactive Studio", "Desktop & Mobile", "60 FPS Gameplay"]'::jsonb, updated_at = NOW() WHERE project_key = 'shamiit-games';
UPDATE public.website_portfolio SET tech_stack = '["B2B Control Plane", "Custom Domains & TLS", "Payments & Comms Hub"]'::jsonb, updated_at = NOW() WHERE project_key = 'master-control-plane';

-- 3. Redact internal stack specifics in Services catalogue
UPDATE public.website_services
SET
    short_desc = 'Scalable relational schema design, indexing, multi-tenant data isolation, migrations, and query optimization.',
    updated_at = NOW()
WHERE service_key = 'db-engineering';

UPDATE public.website_services
SET
    name = 'Windows PC & Desktop Games',
    short_desc = 'Low-latency interactive desktop software, arcade experiences, educational tutors, and custom interactive builds.',
    updated_at = NOW()
WHERE service_key = 'pc-desktop-games';

-- 4. Redact internal database names in FAQ & Services page trust strip
UPDATE public.website_faqs
SET
    answer = 'Our platforms follow strict Role-Based Access Control (RBAC), tenant-level data isolation, encrypted TLS transport, and DPDP Act 2023 compliance. For Apna School, Apni Coaching, and Meri Gym, your institutional data can sync directly to your own Google Drive with zero vendor lock-in.',
    updated_at = NOW()
WHERE faq_key = 'cloud-deployment-security';

UPDATE public.website_pages
SET
    trust_strip = '[
        {"icon":"code","title":"Custom Software & APIs","desc":"Web, Mobile, Cloud & Enterprise Systems"},
        {"icon":"cpu","title":"AI Agents & RAG","desc":"Practical workflows with human-in-loop control"},
        {"icon":"layers","title":"Enterprise ERP & CRM","desc":"Multi-tenant B2B & institutional platforms"},
        {"icon":"shield","title":"Performance & Technical SEO","desc":"Crawlable SSR/SSG architecture & schema"}
    ]'::jsonb,
    updated_at = NOW()
WHERE page_key = 'service';

-- 5. Redact internal engineering frameworks from public seo_company knowledge graph
UPDATE public.website_settings
SET
    value_json = jsonb_set(
        value_json,
        '{knows_about}',
        '[
            "Custom Software Engineering",
            "Artificial Intelligence and Agentic Workflows",
            "Multi-Tenant School and Education ERP (EduSHAMIIT)",
            "Mobile and Cross-Platform App Development",
            "AgriTech AI Solutions (Kisan Mitra)",
            "Career and Placement Technology (Offcampuscareer)",
            "Cloud Architecture, DevOps and Database Engineering",
            "Game and Interactive Software Development"
        ]'::jsonb,
        true
    ),
    updated_at = NOW()
WHERE setting_key = 'seo_company';

-- 6. Redact proprietary model architectures in Kisan Mitra blog post while preserving business moat insights
UPDATE public.website_blog_posts
SET
    content_md = $km_clean$
Building another generic AI wrapper is easy to replicate. Building a vernacular agricultural platform grounded in Indian crop datasets, mandi pricing infrastructure, and low-connectivity edge performance creates a durable operational moat.

> **Core Thesis:** Generic global models lack regional Indian crop taxonomy, dialectal voice context, and local APMC mandi dynamics. Real value compounds where proprietary datasets meet offline-capable field delivery.

---

## Three Pillars of the KisanMitra Advantage

1. **Multilingual Voice-First Interaction:** Designed for farmers who communicate naturally in Hindi and regional Indian dialects rather than English text prompts.
2. **Offline-Capable Field Diagnosis:** Quantized on-device computer vision engineered to operate reliably in rural low-connectivity belts where continuous 4G cannot be assumed.
3. **Localized Agronomy & Market Intelligence:** Grounded in Indian state agricultural bulletins, KVK seasonal advisories, and multi-year daily APMC mandi price baselines.

---

## Capability Highlights

### Kisan Vision — On-Device Crop Disease Engine
- **Architecture:** Proprietary compact quantized mobile computer vision pipeline
- **Offline Execution:** Runs directly on standard Android hardware without requiring constant 4G connectivity
- **Target Disease Taxonomy:** 38 initial core Indian crop classes expanding toward 400+ varieties

### KisanGPT — Regional Agricultural Language Assistant
- **Foundation:** Domain-adapted Indian agricultural language assistant tuned for farmer queries
- **Authoritative Corpus:** ICAR publications, 700+ Krishi Vigyan Kendra (KVK) seasonal advisories, and State Agriculture Department bulletins
- **Languages:** Hindi primary + English + regional Indian dialects

### Mandi Intelligence — APMC Price Trend Forecasting
- **Historical Data:** Multi-year Agmarknet daily APMC price records across 300+ crops and 7,500+ mandis
- **Decision Support:** Helps farmers evaluate sell-today vs. hold signals backed by seasonal trend baselines *(advisory tool — see Legal Disclaimer)*.

---

## Why Unit Economics Compound Over Generic Wrappers

- **External API Wrapper Scaling Tax:** Per-scan third-party vision APIs, commercial chat APIs, and managed cloud speech APIs scale linearly with every active farmer.
- **Sovereign On-Device & Dedicated Stack:** Combining on-device vision and voice with SHAMIIT's dedicated private inference stack preserves data sovereignty inside India while compounding savings into agricultural R&D.
$km_clean$,
    updated_at = NOW()
WHERE post_key = 'kisan-mitra-moat';

UPDATE public.website_services
SET
    name = 'Android & Cross-Platform Mobile Apps',
    updated_at = NOW()
WHERE service_key = 'mobile-app-dev';

UPDATE public.website_faqs
SET
    question = 'Can SHAMIIT modernize legacy websites and single-page web apps (SPAs) for Google SEO?',
    updated_at = NOW()
WHERE faq_key = 'legacy-modernization';
