-- ============================================================================
-- Migration 038: Editorial Formatting for Legal Docs & Research Blogs,
-- Remaining Dynamic Public Pages (FAQ, Blog, Testimonials, Service Catalogue),
-- and Rich Schema.org Company SEO Configuration
-- ============================================================================

-- 1. Ensure ALL remaining public landing pages are CMS-editable in website_pages
INSERT INTO public.website_pages
    (page_key, slug, nav_label, eyebrow, hero_title, hero_highlight, hero_subtitle, primary_cta_label, primary_cta_href, secondary_cta_label, secondary_cta_href, trust_strip, sections_json, seo_title, seo_description, canonical_path, sort_order)
VALUES
(
    'service',
    '/service/',
    'All Services Catalogue',
    'ENGINEERING CAPABILITIES',
    'All 32+ Technology',
    'Services',
    'Complete catalog of SHAMIIT engineering capabilities spanning custom web & mobile apps, applied AI agents, enterprise ERP/CRM platforms, cloud DevOps, UI/UX, SEO, and interactive games.',
    'Start a Project',
    '/start-a-project/',
    'Solutions Overview',
    '/solutions/',
    '[{"icon":"code","title":"Custom Software & APIs","desc":"Flutter, FastAPI, PostgreSQL & Cloud"},{"icon":"cpu","title":"AI Agents & RAG","desc":"Practical workflows with human-in-loop control"},{"icon":"layers","title":"Enterprise ERP & CRM","desc":"Multi-tenant B2B & institutional platforms"},{"icon":"shield","title":"Performance & Technical SEO","desc":"Crawlable SSR/SSG architecture & schema"}]'::jsonb,
    '{"catalogue_title":"Complete 32+ Services Catalogue","catalogue_subtitle":"Browse and filter every service category delivered by Shami Innovation and Technologies LLP.","cta_banner":{"show":true,"title":"Ready to Scope Your ","highlight":"Engineering Build?","subtitle":"Speak with SHAMIIT engineers for pragmatic architecture and milestone timelines.","button_label":"Discuss Your Project","button_route":"/start-a-project"}}'::jsonb,
    'All Technology Services Catalogue | Custom Software, AI, ERP & Cloud — SHAMIIT',
    'Explore SHAMIIT’s complete catalog of 32+ software engineering, AI automation, multi-tenant SaaS, cloud DevOps, SEO, and interactive game development services.',
    '/service/',
    12
),
(
    'blog',
    '/blog/',
    'Insights & Blogs',
    'RESEARCH & INSIGHTS',
    'Engineering Notes &',
    'AI Research',
    'Original engineering articles, technical deep dives, MSME digital architecture guides, Education ERP research, and SHAMIIT leadership stories.',
    'Read Kisan Mitra MOAT',
    '/kisan-mitra-moat/',
    'Explore Solutions',
    '/solutions/',
    '[{"icon":"cpu","title":"Applied AI & Agents","desc":"Real-world payback & agentic architectures"},{"icon":"layers","title":"Open-Source MSME Stacks","desc":"Pragmatic cloud engineering for India"},{"icon":"book","title":"Education & AgriTech R&D","desc":"ERP modernization & vernacular AI systems"}]'::jsonb,
    '{"articles_title":"Latest Research & Technical Articles","articles_subtitle":"Published by the SHAMIIT Engineering & Research Desk.","cta_banner":{"show":true,"title":"Exploring AI, ERP or ","highlight":"Custom Architecture?","subtitle":"Partner with SHAMIIT to translate research and practical software engineering into working products.","button_label":"Book a Consultation","button_route":"/book-a-meeting"}}'::jsonb,
    'Insights & Engineering Blog | AI, Software Architecture & SaaS — SHAMIIT',
    'Read technical articles, generative AI SME payback analyses, KisanMitra AgriTech AI architecture, and school ERP guides by Shami Innovation and Technologies LLP.',
    '/blog/',
    13
),
(
    'faq',
    '/faq/',
    'FAQ',
    'FREQUENTLY ASKED QUESTIONS',
    'Frequently Asked',
    'Questions',
    'Clear answers on custom software source-code ownership, EduSHAMIIT Cloud ERP vs Apna School, 30-day trials, lifetime software licenses, AI solutions, and billing.',
    'Start a Project',
    '/start-a-project/',
    'Open Software Store',
    '/shop/',
    '[{"icon":"shield","title":"MCA LLPIN: ABZ-3395","desc":"Shami Innovation and Technologies LLP"},{"icon":"code","title":"Full IP Ownership","desc":"Clean deliverables & SOW milestones"},{"icon":"key","title":"Lifetime Licenses","desc":"One-time activation keys in Store"},{"icon":"phone","title":"Direct Engineering Desk","desc":"+91 95484 50539 • info@shamiit.com"}]'::jsonb,
    '{"faq_list_title":"Answers Across Products, Engineering & Licensing","faq_list_subtitle":"Filter by category or search across every documented question.","cta_banner":{"show":true,"title":"Still Have a Question? ","highlight":"Ask Our Team.","subtitle":"Reach SHAMIIT directly for technical clarifications, custom quotes, or institutional demos.","button_label":"Contact Us","button_route":"/contact"}}'::jsonb,
    'FAQ | Software Ownership, Licensing, AI & ERP Questions — SHAMIIT',
    'Answers to common questions about SHAMIIT custom software engineering, AI automation, EduSHAMIIT ERP, lifetime licenses for Apna School, Meri Gym, Apni Coaching, and billing.',
    '/faq/',
    14
),
(
    'testimonial',
    '/testimonial/',
    'Testimonials',
    'CLIENT & PARTNER FEEDBACK',
    'Trusted by Clients &',
    'Institutional Partners',
    'Real feedback from schools, coaching directors, fitness studio owners, founders, and enterprise leaders partnering with Shami Innovation and Technologies LLP.',
    'Explore Portfolio',
    '/portfolio/',
    'Start a Project',
    '/start-a-project/',
    '[{"icon":"shield","title":"Verified Deployments","desc":"Real feedback from live partner operations"},{"icon":"layers","title":"Multi-Industry Impact","desc":"Education, Fitness, Software & Digital Growth"},{"icon":"users","title":"Direct Accountability","desc":"Dedicated leadership & engineering desk"}]'::jsonb,
    '{"testimonials_title":"What Clients & Partners Say","testimonials_subtitle":"Verified voices from institutions and organizations running on SHAMIIT technology.","cta_banner":{"show":true,"title":"Ready to Build With ","highlight":"SHAMIIT?","subtitle":"Join educational groups, gyms, and enterprises running on clean, accountable engineering.","button_label":"Schedule a Call","button_route":"/book-a-meeting"}}'::jsonb,
    'Testimonials & Partner Stories | Shami Innovation and Technologies LLP (SHAMIIT)',
    'Read verified feedback and deployment experiences from SHAMIIT clients and institutional partners across EduSHAMIIT ERP, Apna School, Meri Gym, and custom builds.',
    '/testimonial/',
    15
)
ON CONFLICT (page_key) DO NOTHING;

-- 2. Structured Company Schema / Search Engine Understanding Setting
INSERT INTO public.website_settings (setting_key, description, value_json)
VALUES
(
    'seo_company',
    'Organization Schema.org JSON-LD fields, search engine verification codes, and AI/crawler knowledge graph hints',
    '{
        "organization_name": "SHAMIIT",
        "legal_name": "Shami Innovation and Technologies LLP",
        "llpin": "ABZ-3395",
        "founding_year": "2024",
        "description": "Shami Innovation and Technologies LLP (SHAMIIT, MCA LLPIN: ABZ-3395) is a Greater Noida, India software engineering, applied AI automation, enterprise SaaS, and proprietary digital products company building EduSHAMIIT Cloud ERP, Apna School, Meri Gym, Apni Coaching, Kisan Mitra AI, and operating Offcampuscareer (offcampuscareer.com).",
        "url": "https://shamiit.com/",
        "logo_url": "https://shamiit.com/icons/Icon-512.png",
        "email": "info@shamiit.com",
        "telephone": "+91-95484-50539",
        "address": {
            "streetAddress": "Plot No. 37 Dayanatpur Jewar",
            "addressLocality": "Greater Noida",
            "addressRegion": "Uttar Pradesh",
            "postalCode": "203135",
            "addressCountry": "IN"
        },
        "knows_about": [
            "Custom Software Engineering",
            "Artificial Intelligence and Agentic Workflows",
            "Multi-Tenant School and Education ERP (EduSHAMIIT)",
            "Mobile and Cross-Platform App Development (Flutter)",
            "AgriTech AI Solutions (Kisan Mitra)",
            "Career and Placement Technology (Offcampuscareer)",
            "Cloud Architecture, DevOps and PostgreSQL Engineering",
            "Game and Interactive Software Development"
        ],
        "same_as": [
            "https://www.linkedin.com/company/shamiit",
            "https://www.youtube.com/@shamiitltd",
            "https://www.facebook.com/shamiit",
            "https://offcampuscareer.com/"
        ],
        "google_site_verification": "",
        "bing_site_verification": ""
    }'::jsonb
)
ON CONFLICT (setting_key) DO NOTHING;

-- 3. Clean Editorial Markdown Formatting for All 5 Legal Documents
UPDATE public.website_legal_docs
SET content_md = $doc_pp$
## 1. Introduction & Legal Framework

This Privacy Policy outlines the practices of **Shami Innovation and Technologies LLP** (“SHAMIIT,” “we,” “us,” or “our”), an MCA-registered Limited Liability Partnership under **LLPIN: ABZ-3395**, having its registered office in Greater Noida, Uttar Pradesh, India.

Framed in strict accordance with India’s **Digital Personal Data Protection Act, 2023 (DPDP Act)** and applicable rules under the **Information Technology Act, 2000**, this policy governs data collection across all SHAMIIT platforms:

- **Primary Corporate Hub:** `shamiit.com`
- **EduSHAMIIT Cloud ERP:** `edu.shamiit.com`
- **SHAMIIT Digital & Growth:** `ads.shamiit.com`
- **Kisan Mitra AI:** `km.shamiit.com`
- **Developers Studio:** `studio.shamiit.com`
- **Offcampuscareer Portals:** `jobs.offcampuscareer.com`, `exams.offcampuscareer.com`, `tip.offcampuscareer.com`

## 2. Categories of Data We Collect

We collect personal data strictly necessary to provide our engineering services, operate SaaS products, and fulfill user requests:

- **Contact & Communication Data:** Full name, email address, mobile/WhatsApp number, and company/institution name submitted via contact forms, project enquiries, booking slots, or telephone calls.
- **Student & Academic Data (EduSHAMIIT ERP):** Student names, attendance records, fee payment receipts, guardian contact details, and academic marks entered by partner schools. SHAMIIT acts strictly as a **Data Processor**, while the partner institution remains the **Data Controller**.
- **Candidate & Career Data (Offcampuscareer):** Resumes/CVs, educational credentials, assessment scores, internship applications, and interview records voluntarily submitted by candidates.
- **Technical & Usage Data:** IP addresses, browser types, operating system versions, referring URLs, and functional session tokens collected automatically for diagnostics and security.
- **Client Project & Campaign Assets:** Branding materials, domain configurations, and authorized access tokens shared under client contracts.

## 3. Purpose of Data Processing

Personal data is processed exclusively for explicit, lawful operational purposes:

- Responding to project enquiries and delivering custom software, mobile application, and SaaS engineering engagements.
- Operating EduSHAMIIT Cloud ERP institutional workflows (admissions, attendance, fee receipts, academic reports).
- Processing internship applications, exams, and placement workflows through Offcampuscareer.
- Executing and optimizing contracted digital marketing campaigns on Meta Ads, Google Ads, and Search.
- Delivering Kisan Mitra AI crop advisory, mandi rate insights, and weather updates.
- Maintaining system security, preventing abuse, and fulfilling Indian statutory tax and compliance obligations.

## 4. Data Sharing & Zero Monetization Promise

> **Zero Data Monetization Promise:** SHAMIIT does **NOT** sell, rent, or trade your personal data to third-party data brokers or marketing lists under any circumstances.

Limited disclosures occur strictly in the following cases:

- **Authorized Advertising Platforms:** Technical campaign identifiers where explicitly contracted by a client for digital marketing campaigns.
- **Partner Educational Institutions:** EduSHAMIIT school records are strictly isolated per tenant and accessible only to authorized institution administrators.
- **Hiring Partners & Employers:** Offcampuscareer candidate profiles shared with recruiting partners with explicit candidate consent.
- **Statutory & Legal Authorities:** Disclosures mandated by valid Indian court orders or applicable regulatory law.

## 5. Protection of Children & Minors’ Data

Where EduSHAMIIT processes records of students under 18 years of age, SHAMIIT acts strictly as a Data Processor on instructions from the partner institution:

- **Parental Consent:** The partner educational institution is responsible for obtaining required parental or guardian consent under the DPDP Act, 2023.
- **Zero Advertising Use:** Student records are isolated and never used for behavioral profiling, targeted advertising, or commercial monetization.

## 6. Cookies & Analytics Policy

We use browser storage and cookies strictly for:

- **Essential Functional Sessions:** Secure portal authentication, CSRF/rate-limit protection, cart state, and form submissions.
- **Aggregated Analytics:** Understanding overall site performance to optimize page load speed and usability.
- **Disabling Cookies:** You may manage cookies in browser settings; disabling essential tokens may limit portal or cart persistence.

## 7. Your Rights Under DPDP Act 2023

As a Data Principal under India’s Digital Personal Data Protection Act, 2023, you retain full rights to:

- **Right to Access:** Request a summary of personal data processed by SHAMIIT.
- **Right to Correction & Erasure:** Request correction of inaccurate records or permanent deletion where no longer legally required.
- **Right to Withdraw Consent:** Withdraw consent for optional communications at any time.
- **Right to Grievance Redressal:** Escalate privacy complaints directly to our compliance team at **info@shamiit.com**.

## 8. Data Security & Retention

We enforce TLS encryption in transit, role-based access controls (RBAC), Row Level Security (RLS), and isolated tenant storage. Personal data is retained only as long as required for active service delivery or statutory retention. EduSHAMIIT institutional data is governed by contract duration and removed upon authorized termination.

## 9. Privacy & Grievance Contact

- **Privacy Email:** `info@shamiit.com`
- **Direct Telephone:** `+91 95484 50539`
- **Legal Entity:** Shami Innovation and Technologies LLP (MCA LLPIN: `ABZ-3395`)
- **Registered Office:** Greater Noida, Uttar Pradesh, India
$doc_pp$, updated_at = NOW()
WHERE doc_key = 'privacy-policy';

UPDATE public.website_legal_docs
SET content_md = $doc_app$
## 1. Scope & Ownership

This Mobile Application Privacy Policy (“Policy”) governs the collection, use, maintenance, and disclosure of information from users (“User,” “you,” or “your”) across all Android applications, iOS/cross-platform utilities, educational software tools, and mobile/desktop games (“Applications”) published by **Shami Innovation and Technologies LLP** (“SHAMIIT,” “we,” “us,” or “our”), an MCA-registered Limited Liability Partnership under **LLPIN: ABZ-3395**, Greater Noida, Uttar Pradesh, India.

By installing or using any of our Applications distributed via official stores (including the Google Play Store), you agree to this Policy.

## 2. Information We Collect & Data Safety

Depending on the specific Application you install, we process only the categories of data required to deliver core functionality, stability, and safety:

- **Device Identifiers & Technical Telemetry:** Device brand and model, operating system version, screen metrics, network state, and (where ad-supported in free titles) Android Advertising ID (AAID) or IP address used to ensure hardware compatibility, prevent fraud, and maintain frame stability.
- **Account & User-Submitted Information:** In applications requiring accounts or cloud sync (such as **Apna School**, **Apni Coaching**, **Meri Gym**, or **EduSHAMIIT ERP**), we process voluntarily provided fields such as your name, email address, and phone number. Standalone offline/casual games do not require mandatory user registration.
- **Diagnostics & Crash Telemetry:** Aggregated crash logs, latency metrics, and Application Not Responding (ANR) diagnostics to identify defects and improve reliability.
- **Transactional & License Records:** Purchase tokens or subscription statuses returned by encrypted gateways (such as **Google Play Billing** or authorized web checkout). SHAMIIT never stores raw credit card numbers or banking PINs.

## 3. Device Permissions & Transparent Rationale

Our Applications request runtime permissions strictly when invoked by user features:

- **`INTERNET` & `ACCESS_NETWORK_STATE`:** Cloud backup, Google Drive synchronization, scoreboards, and API updates.
- **`POST_NOTIFICATIONS`:** Optional delivery of renewal reminders, product updates, or institutional notices (toggleable anytime in Android Settings).
- **`BILLING`:** Secure in-app license upgrades and digital purchases via official store billing frameworks.
- **`CAMERA` & `STORAGE`:** Requested strictly in productivity or diagnostic utilities where you choose to attach receipts, profile photos, or crop images (for example in Kisan Mitra AI or EduSHAMIIT). Casual gaming apps do not request camera permissions.

## 4. Third-Party SDKs & Service Providers

Certain Applications integrate vetted infrastructure SDKs that process telemetry under their own strict privacy commitments:

- **Google Play Services:** Core system authentication and device APIs.
- **Google Firebase Analytics & Crashlytics:** Aggregated crash diagnostics and performance telemetry.
- **Google AdMob / Unity Ads (Free Ad-Supported Titles):** Contextual or standard banner/rewarded ads in free-to-play titles.
- **Google Play Billing & Google Drive API:** Authorized subscription processing and user-owned cloud backup synchronization.

## 5. Children’s Privacy & COPPA Compliance

SHAMIIT is committed to safeguarding children online under **COPPA** and Google Play Families policies:

- **No Intentional Child Profiling:** We do not knowingly collect or sell personal identification data from children under 13.
- **Non-Behavioral Ads in Family Apps:** Any family or youth-accessible title uses strictly non-personalized, contextually appropriate ad configurations.
- **Immediate Parental Deletion:** Parents or guardians may email **info@shamiit.com** to request immediate review and erasure of any inadvertently submitted record.

## 6. User Rights, Account & Data Deletion Procedure

You retain full ownership over your cloud-synced records and personal account details.

> **14-Business-Day Account & Data Deletion Guarantee**
> 1. Send a written request from your registered email to **info@shamiit.com**.
> 2. Use the subject line: `Mobile App Data Deletion Request - [Application Name]`.
> 3. Include your Full Name and Registered Email Address or In-App Account ID.
> 4. Upon identity verification, SHAMIIT permanently deletes your profile and associated cloud records within **14 business days** and confirms completion by email.

## 7. Security & Retention Standards

All client-to-server traffic uses encrypted **HTTPS / TLS 1.3** transport. For apps with Google Drive workspace sync (such as Apna School, Meri Gym, and Apni Coaching), your backup database remains inside your own Google Drive account.

## 8. Policy Updates & Developer Contact

We update this Policy whenever store rules or product capabilities evolve, updating the Effective Date on `https://shamiit.com/app-privacy-policy/`.

- **Privacy & Data Safety Email:** `info@shamiit.com`
- **Direct Phone / WhatsApp:** `+91 95484 50539`
- **Publisher:** Shami Innovation and Technologies LLP (MCA LLPIN: `ABZ-3395`)
- **Registered Office:** Greater Noida, Uttar Pradesh, India
$doc_app$, updated_at = NOW()
WHERE doc_key = 'app-privacy-policy';

UPDATE public.website_legal_docs
SET content_md = $doc_tos$
## 1. Acceptance of Terms & Binding Agreement

By accessing or using any website, SaaS platform, software license, mobile application, desktop game, or online portal operated by **Shami Innovation and Technologies LLP** (“SHAMIIT,” “we,” “us,” or “our”), an MCA-registered Limited Liability Partnership (**LLPIN: ABZ-3395**, Greater Noida, Uttar Pradesh, India), or by executing a Statement of Work (SOW) or service agreement with us, you (“Client,” “User,” or “You”) agree to be bound by these Master Terms & Conditions (“Terms”).

If you accept these Terms on behalf of a company, educational institution, or organization, you warrant that you have legal authority to bind that entity.

## 2. Covered Platforms & Services

These Terms apply across all SHAMIIT engineering divisions and digital ecosystems:

- **Custom Software & Web Engineering:** Full-stack web applications, APIs, cloud backends, and AI automation systems (`/software-development/`).
- **Mobile & Interactive Game Studio:** Cross-platform Android/iOS utilities and desktop games including *Typing Guru*, *Keyboard Jump*, and *Keyboard Ninja* (`/desktop-games/`).
- **EduSHAMIIT Cloud ERP & School Tools:** Institutional SaaS (`edu.shamiit.com`), **Apna School**, **Meri Gym**, and **Apni Coaching** commercial software licenses (`/shop/`).
- **SHAMIIT Digital Growth:** Performance campaigns (Meta Ads, Google Ads) and technical SEO (`ads.shamiit.com`).
- **Kisan Mitra AI Initiative:** Multilingual crop advisory and agricultural technology (`/kisan-mitra/`).
- **Offcampuscareer Ecosystem:** Career & placement portals operated at `offcampuscareer.com`.

## 3. Intellectual Property & Source Code Ownership

- **SHAMIIT Proprietary Assets:** All SHAMIIT trademarks, frameworks, pre-existing libraries, ERP engines, product licenses, UI templates, and website content remain the exclusive IP of Shami Innovation and Technologies LLP (`LLPIN: ABZ-3395`).
- **Custom Client Source Code Transfer:** Custom code, bespoke designs, and project deliverables created specifically for a Client under a signed SOW transfer to the Client upon receipt of **100% full and final payment** of all agreed milestones. Until full settlement, all deliverables remain SHAMIIT property.
- **Commercial Product Licenses (Store):** Purchasing a single or multi-device license key grants a non-transferable usage license for your organization as specified on the product edition; resale or public redistribution of activation keys is prohibited.
- **Third-Party Libraries:** Integrated open-source packages or external APIs remain governed by their respective licenses.
- **Portfolio Rights:** Unless restricted by a written NDA, SHAMIIT may reference non-confidential public project launches in its portfolio.

## 4. Acceptable Use Policy

Users and Clients agree not to:

- Attempt unauthorized access, credential stuffing, or probing against server infrastructure, databases, or admin endpoints.
- Reverse-engineer, decompile, bypass license activation checks, or redistribute SHAMIIT software binaries.
- Conduct automated scraping or unapproved load testing against SHAMIIT endpoints.
- Upload malware, deceptive phishing content, or unlawful data.

## 5. Client Responsibilities & Delivery Timelines

On custom engineering engagements, timely execution requires mutual responsiveness:

- Clients must provide branding assets, requirements sign-off, domain/DNS records, and gateway credentials within agreed schedules.
- Clients agree to review submitted milestone builds within **five (5) business days**. Delays in feedback or prerequisite credentials extend final delivery dates proportionally.

## 6. Billing, Invoicing & Taxes

- **Mobilization Advance:** Custom software SOWs typically require a **30%–50%** upfront deposit prior to kickoff.
- **Milestone Invoices:** Subsequent milestone invoices are due within **seven (7) days** of issue.
- **Statutory Taxes:** Quoted project/SaaS fees are exclusive of applicable GST unless explicitly stated as tax-inclusive on your invoice.
- **Overdue Accounts:** Past-due balances may pause active development sprints or hosted cloud services until cleared.

## 7. Limitation of Liability

To the maximum extent permitted under Indian law:

- Software and cloud services are delivered on a commercial best-effort basis; SHAMIIT is not liable for indirect, incidental, or consequential damages including third-party hosting outages or data entry errors.
- Total aggregate financial liability under any claim is capped at the net service fees actually paid by the Client to SHAMIIT during the **preceding three (3) months** for the specific service.

## 8. Third-Party Platforms

External services (Google Cloud, AWS, Meta Ads, Razorpay, Google Play Store, WhatsApp APIs) operate under their own SLAs and policies. SHAMIIT is not liable for external platform policy shifts or API deprecations.

## 9. Governing Law & Jurisdiction

These Terms are governed by the laws of the **Republic of India**. Competent courts at **Gautam Buddha Nagar (Greater Noida), Uttar Pradesh, India** hold exclusive jurisdiction over all disputes.

## 10. Term, Termination & Amendments

Either party may terminate an SOW with **fourteen (14) days’** written notice for uncured material breach, with payment due for all work completed to the termination date. Updated Terms take effect when published at `https://shamiit.com/terms-of-service/`.

## 11. Legal Contact

- **Official Email:** `info@shamiit.com`
- **Telephone:** `+91 95484 50539`
- **Registered Office:** Greater Noida, Uttar Pradesh, India
$doc_tos$, updated_at = NOW()
WHERE doc_key = 'terms-of-service';

UPDATE public.website_legal_docs
SET content_md = $doc_ref$
## 1. Scope & Governance

This Refund & Cancellation Policy applies to all custom software Statements of Work (SOW), commercial software license purchases (`/shop/`), **EduSHAMIIT Cloud ERP** institutional plans, digital marketing retainers, and training enrollments executed with **Shami Innovation and Technologies LLP** (“SHAMIIT,” MCA **LLPIN: ABZ-3395**, Greater Noida, Uttar Pradesh, India).

## 2. Custom Software, Mobile App & Game Development

Custom engineering requires reserving dedicated engineering architects, UI designers, and cloud infrastructure from day one:

- **Advance Mobilization Deposits:** Initial kickoff deposits (typically **30%–50%**) are non-refundable once technical discovery, wireframing, or repository engineering has begun.
- **Unstarted Future Milestones:** If a project is cancelled in writing prior to starting a subsequent milestone, any unearned pre-deposited funds for unstarted phases may be refunded or adjusted after deducting completed effort.
- **Completed Milestones:** Payments for milestones delivered, reviewed, or approved by the Client are non-refundable.

## 3. Commercial Software Store Licenses (Apna School, Meri Gym, Apni Coaching)

- **Free Trial Before Purchase:** Where products offer a free trial period (such as Apna School’s 30-day evaluation), customers are encouraged to verify device & workflow fit before ordering a Lifetime Activation Key.
- **Unused Activation Keys:** Refunds may be considered within **7 calendar days** of purchase **only if** the issued product activation key has not yet been activated on any device or account. Once an activation key is redeemed, the lifetime license becomes non-refundable.

## 4. EduSHAMIIT Cloud ERP Institutional Subscriptions

- **7-Day Onboarding Guarantee:** If a newly onboarded partner institution cancels within **seven (7) calendar days** of initial tenant activation due to an unresolved technical failure to deliver core SOW capabilities, a full subscription refund will be issued.
- **Active Academic Terms:** After the 7-day onboarding window, active term/annual fees are non-refundable, and portal access continues through the end of the paid period.

## 5. Digital Marketing & Offcampuscareer Programs

- **Agency Retainers vs Ad Spend:** Marketing agency management fees are non-refundable once campaign setup/execution begins; any unspent third-party ad budget (Meta/Google Ads) held by SHAMIIT is **100% refundable** upon written pause/cancellation.
- **Offcampuscareer Training & Internship Programs (TIP):** A **100% refund** is available within **3 calendar days** of enrollment **and prior to** live session attendance or LMS coursework access.

## 6. How to Submit a Cancellation or Refund Request

1. Email **`info@shamiit.com`** from your registered corporate or customer email address.
2. Use subject line: `Cancellation & Refund Request - [Invoice / Order Ref]`.
3. Provide your Full Name, Organization, Order/Invoice Reference, and reason for cancellation.
4. Our billing team reviews deliverables/activation status and responds within **3 to 5 business days**.

## 7. Refund Processing & Non-Refundable Exceptions

- **Payout Timeline:** Approved refunds are credited back to the original payment method (Bank Transfer / NEFT / UPI / Card) within **7 to 10 business days** along with an official credit note.
- **Non-Refundable Exceptions:** Delays caused by missing client assets/approvals, unilateral abandonment after delivery, third-party ad-account/store policy blocks, or Terms violations resulting in account suspension are non-refundable.

## 8. Billing Contact

- **Finance Email:** `info@shamiit.com`
- **Billing Line:** `+91 95484 50539`
- **Legal Entity:** Shami Innovation and Technologies LLP (`LLPIN: ABZ-3395`)
$doc_ref$, updated_at = NOW()
WHERE doc_key = 'refund-policy';

UPDATE public.website_legal_docs
SET content_md = $doc_dis$
## 1. Identity & Covered Platforms

This Legal & Operational Disclaimer applies universally to all digital properties, portals, software products, and services owned or operated by **Shami Innovation and Technologies LLP** (“SHAMIIT,” MCA **LLPIN: ABZ-3395**, Greater Noida, Uttar Pradesh, India):

- **Primary Corporate Hub:** `shamiit.com`
- **EduSHAMIIT Cloud ERP:** `edu.shamiit.com` & `shamiit.com/school-erp/`
- **Commercial Store Products:** `Apna School`, `Meri Gym`, and `Apni Coaching`
- **SHAMIIT Digital & Growth Studio:** `ads.shamiit.com` & `studio.shamiit.com`
- **Kisan Mitra AI Project:** `km.shamiit.com` & `shamiit.com/kisan-mitra/`
- **Interactive & Desktop Games:** `shamiit.com/desktop-games/` & `shamiit.com/game-development/`
- **Offcampuscareer Dedicated Portals:** `offcampuscareer.com`, `jobs.offcampuscareer.com`, `exams.offcampuscareer.com`, `tip.offcampuscareer.com`

## 2. General Information Notice

All documentation, architectural overviews, and technical descriptions on SHAMIIT websites are published in good faith for informational preview. While we continuously maintain accuracy, specifications, roadmaps, and R&D product timelines may evolve without prior notice. Features labeled **In Development**, **R&D**, or **Research** (such as *Apna Clinic*, *Parth AI*, and *SHAMIIT Games* initiatives) are active innovation programs and are not represented as commercially released SaaS packages unless explicitly listed live in `/shop/`.

## 3. Digital Marketing & SEO Outcomes Disclaimer

Campaign performance in SEO, Meta Ads, and Google Ads depends on external auction dynamics, platform algorithm updates, market demand, and client ad budgets outside SHAMIIT’s control. Historical case results do not guarantee specific keyword positions or revenue outcomes.

## 4. Offcampuscareer Placement & Assessment Disclaimer

**Offcampuscareer** (`offcampuscareer.com`) provides curated job/internship discovery, skill assessments, and Training & Internship Programs (TIP). Enrollment or assessment completion does not constitute a guarantee of job placement; final hiring decisions rest solely with external employers and recruiting partners.

## 5. Software, Mobile & Game Engineering Disclaimer

Custom software and games are verified against agreed SOW specifications prior to handover. Ongoing OS/browser compatibility updates, API migrations, or app-store policy changes post-delivery require an active maintenance/SLA agreement.

## 6. EduSHAMIIT Cloud ERP Responsibility Split

Partner institutions operate as **Data Controllers** accountable for accuracy of marks, fee ledgers, and guardian consents entered into **EduSHAMIIT**. SHAMIIT operates strictly as the **Data Processor** providing resilient cloud infrastructure.

## 7. Kisan Mitra AI Advisory Disclaimer

AI crop disease classifications, mandi price forecasts, and weather alerts generated by **Kisan Mitra** are advisory decision-support signals. Farmers and agri-businesses should validate critical chemical applications or major crop sales with local Krishi Vigyan Kendras (**KVK**) or certified agriculture officers.

## 8. Intellectual Property & External Links

All SHAMIIT trademarks, source code, 3D visuals, UI systems, and content are protected under the Indian Copyright Act, 1957 and IT Act, 2000. External third-party links are provided for convenience and remain governed by their own independent terms and privacy policies.

## 9. Compliance Contact

- **Legal & Compliance Email:** `info@shamiit.com`
- **Telephone:** `+91 95484 50539`
- **Registered Office:** Greater Noida, Uttar Pradesh, India (`LLPIN: ABZ-3395`)
$doc_dis$, updated_at = NOW()
WHERE doc_key = 'disclaimer';

-- 4. Clean WordPress scrape prefixes across existing blog posts (preserves full Markdown bodies)
UPDATE public.website_blog_posts
SET content_md = regexp_replace(
        content_md,
        '^\s*offcampuscareer@gmail\.com\s*\r?\n\s*·\s*\r?\n\s*[A-Za-z]+\s+\d{1,2},\s+\d{4}\s*·\s*\r?\n+\s*',
        '',
        'n'
    ),
    updated_at = NOW()
WHERE content_md LIKE 'offcampuscareer@gmail.com%';

-- Upgrade kisan-mitra-moat into clean structured editorial Markdown
UPDATE public.website_blog_posts
SET content_md = $km_moat$
## The Question Every Technology Investor Asks

When evaluating an AgriTech platform, serious investors ask one core question before market size or UI: **“What prevents someone from cloning this in six months?”**

For typical marketplace apps or third-party AI wrappers, any developer with an API key can replicate the surface in a weekend. **Kisan Mitra’s** answer lives underneath the app UI: proprietary agricultural AI infrastructure trained on Indian datasets, tuned for rural Hindi & regional voice interaction, and engineered to run without per-call foreign API tolls.

> *“The app is the face. The AI is the spine. The data is the soul — and Indian agriculture can only be built from real fieldwork.”* — **Vinay Prem Upadhyay**, Founder, SHAMIIT

---

## Five Reinforcing Layers of Technical Moat

1. **Proprietary Models Trained on Indian Agricultural Data:** *Kisan Vision* and *KisanGPT* focus specifically on Indian crop varieties, soil health card distributions, and ICAR/KVK bulletins rather than generic Western plant datasets.
2. **Compounding Data Flywheel:** Every anonymized crop photo, soil context, and disease verification expands domestic multi-class disease coverage over time.
3. **Hindi-First, Voice-Native UX:** Designed around spoken rural dialects and Hinglish terminology so farmers can navigate workflows seamlessly by voice.
4. **Zero Foreign Per-Call API Dependency:** *Kisan Vision* targets on-device quantized TFLite inference offline (`₹0/scan` marginal compute), keeping latency under ~1.2 seconds even on low-connectivity rural networks.
5. **Public Institutional Data Pipelines:** Grounded in Indian public agricultural data sources — National Soil Health Card records, Agmarknet mandi time series, ICAR advisory bulletins, and ISRO Bhuvan satellite farmland indices.

---

## Architecture Highlights

### Kisan Vision — On-Device Crop Disease Engine
- **Architecture:** Fine-tuned `EfficientNet-B4` exported to quantized `INT8` TFLite (~18 MB footprint)
- **Offline Execution:** Runs directly on Android hardware without requiring constant 4G connectivity
- **Target Disease Taxonomy:** 38 initial core Indian crop classes expanding toward 400+ varieties

### KisanGPT — Regional Agricultural LLM
- **Foundation:** Open-weight 7B instruction model adapted with `QLoRA` 4-bit Indian agri Q&A fine-tuning
- **Authoritative Corpus:** ICAR publications, 700+ Krishi Vigyan Kendra (KVK) seasonal advisories, and State Agriculture Department bulletins
- **Languages:** Hindi primary + English + regional Indian dialects

### Mandi Intelligence — APMC Price Trend Forecasting
- **Historical Data:** Multi-year Agmarknet daily APMC price records across 300+ crops and 7,500+ mandis
- **Decision Support:** Helps farmers evaluate sell-today vs. hold signals backed by seasonal trend baselines *(advisory tool — see Legal Disclaimer)*.

---

## Why Unit Economics Compound Over API Wrappers

- **Foreign API Wrapper Scaling Tax:** Per-scan vision APIs + commercial LLM chat APIs + managed cloud STT scale linearly with every active farmer.
- **Self-Hosted + On-Device Stack:** Combining on-device TFLite vision, on-device speech, and open-weight self-hosted LLM inference preserves data sovereignty inside India while compounding savings into model R&D.
$km_moat$,
    updated_at = NOW()
WHERE post_key = 'kisan-mitra-moat';

-- Deactivate stale legacy /shop/ -> /products/ redirect now that /shop/ is the dedicated Software Store
UPDATE public.website_redirects
SET is_active = FALSE
WHERE source_path IN ('/shop/', '/shop');
