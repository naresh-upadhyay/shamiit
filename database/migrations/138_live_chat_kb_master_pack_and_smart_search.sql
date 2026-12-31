-- ============================================================================
-- Migration 138: Master Cloud Live Chat Knowledge Base Studio, Starter Pack
-- & Smart Multi-Token Public Search
-- ============================================================================

ALTER TABLE public.knowledge_base
    ADD COLUMN IF NOT EXISTS portal_scope VARCHAR(32) NOT NULL DEFAULT 'master';

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'knowledge_base' AND column_name = 'metadata'
    ) THEN
        ALTER TABLE public.knowledge_base ADD COLUMN metadata JSONB DEFAULT '{}'::jsonb;
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_kb_master_public_status
    ON public.knowledge_base (is_public, status, portal_scope, updated_at DESC);

CREATE OR REPLACE FUNCTION public.fn_lc_admin_list_knowledge_base(p_institute_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_data JSONB := '[]'::jsonb;
BEGIN
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', kb.id,
            'institute_id', kb.institute_id,
            'title', kb.title,
            'subject', kb.subject,
            'category', kb.category,
            'content_type', kb.content_type,
            'status', kb.status,
            'is_public', kb.is_public,
            'portal_scope', COALESCE(kb.portal_scope, 'master'),
            'summary', kb.summary,
            'content', kb.content,
            'tags', kb.tags,
            'metadata', COALESCE(kb.metadata, '{}'::jsonb),
            'version', kb.version,
            'indexing_status', kb.indexing_status,
            'updated_at', kb.updated_at
        ) ORDER BY kb.updated_at DESC
    ), '[]'::jsonb)
    INTO v_data
    FROM public.knowledge_base kb
    WHERE (p_institute_id IS NULL OR kb.institute_id = p_institute_id OR kb.institute_id IS NULL);

    RETURN v_data;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_lc_admin_save_knowledge_article(p_institute_id uuid, p_actor_id uuid, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_kid UUID := NULLIF(TRIM(COALESCE(p_payload->>'id', '')), '')::UUID;
    v_title TEXT := TRIM(COALESCE(p_payload->>'title', ''));
    v_subject TEXT := NULLIF(TRIM(COALESCE(p_payload->>'subject', '')), '');
    v_category TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_payload->>'category', '')), ''), 'General');
    v_ctype TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_payload->>'content_type', '')), ''), 'FAQ');
    v_status TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_payload->>'status', '')), ''), 'PUBLISHED');
    v_is_public BOOLEAN := COALESCE((p_payload->>'is_public')::BOOLEAN, TRUE);
    v_portal_scope TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_payload->>'portal_scope', '')), ''), 'master');
    v_summary TEXT := p_payload->>'summary';
    v_content TEXT := COALESCE(p_payload->>'content', '');
    v_tags JSONB := COALESCE(p_payload->'tags', '[]'::jsonb);
    v_meta JSONB := COALESCE(p_payload->'metadata', '{}'::jsonb);
    v_source TEXT := COALESCE(NULLIF(TRIM(COALESCE(p_payload->>'source', '')), ''), 'kb-' || SUBSTR(md5(random()::text || clock_timestamp()::text), 1, 8));
    v_row RECORD;
BEGIN
    IF v_kid IS NOT NULL THEN
        UPDATE public.knowledge_base
        SET title = v_title,
            subject = COALESCE(v_subject, v_title),
            category = v_category,
            content_type = v_ctype,
            status = v_status,
            is_public = v_is_public,
            portal_scope = v_portal_scope,
            summary = v_summary,
            content = v_content,
            tags = v_tags,
            metadata = COALESCE(metadata, '{}'::jsonb) || v_meta,
            version = version + 1,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = v_kid
        RETURNING * INTO v_row;
    ELSE
        INSERT INTO public.knowledge_base (
            institute_id, title, subject, category, content_type, status,
            is_public, portal_scope, source, summary, content, tags, metadata, created_by, updated_by
        ) VALUES (
            p_institute_id, v_title, COALESCE(v_subject, v_title), v_category, v_ctype, v_status,
            v_is_public, v_portal_scope, v_source, v_summary, v_content, v_tags, v_meta, p_actor_id, p_actor_id
        )
        RETURNING * INTO v_row;
    END IF;

    RETURN to_jsonb(v_row);
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_lc_admin_seed_recommended_kb(p_institute_id uuid DEFAULT NULL::uuid, p_actor_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_added INT := 0;
    v_total INT := 0;
    rec RECORD;
    v_items JSONB := '[
      {
        "title": "B2B Partner Licensing & 10x Margin Wealth Model",
        "category": "Partner Program",
        "content_type": "PARTNER_PROGRAM",
        "is_public": true,
        "summary": "Wholesale discounted multi-tenant SaaS partner tiers designed for up to 10x resale profitability and compounding recurring income.",
        "tags": ["partner", "pricing", "10x margin", "reseller", "b2b", "plans", "wealth", "licensing"],
        "content": "SHAMIIT empowers B2B Partners to build a high-margin SaaS business without spending years or crores on R&D. Partners acquire enterprise multi-tenant capacity at deeply discounted wholesale annual rates and resell white-labeled portals to schools, colleges, and institutions at up to 10x their wholesale cost. Every partner gets isolated custom domain routing, Cloudflare SSL & DDoS shield, dedicated tenant isolation, AI-powered workflows, and automatic platform upgrades."
      },
      {
        "title": "Superfast Custom Software Development & AI Automation",
        "category": "Software Engineering",
        "content_type": "PRODUCT_GUIDE",
        "is_public": true,
        "summary": "End-to-end web, mobile, and enterprise cloud engineering with embedded AI workflows keeping your brand ranked #1.",
        "tags": ["custom software", "development", "ai automation", "flutter", "fastapi", "seo", "performance"],
        "content": "Shami Innovation and Technologies LLP (SHAMIIT, LLPIN ABZ-3395) architects ultra-fast full-stack applications across Web, Android, iOS, and Cloud APIs. Beyond delivering bespoke software rapidly, we embed AI copilots, smart workflow automation, stored-procedure performance optimization, and high-speed SEO/SSR architecture so your digital product ranks #1 and converts consistently."
      },
      {
        "title": "War-Level Regression Testing, Cyber Security & DDoS Shield",
        "category": "Security & Reliability",
        "content_type": "SECURITY",
        "is_public": true,
        "summary": "Automated E2E regression suites, DDoS protection, RBAC permission barriers, and strict tenant isolation before every release.",
        "tags": ["security", "ddos", "testing", "regression", "rbac", "isolation", "sla", "reliability"],
        "content": "Every software system shipped by SHAMIIT undergoes automated CI/CD end-to-end regression testing, fail-closed security audits, Cloudflare DDoS protection, Redis rate-limiting, strict parameterized SQL stored procedures, and multi-tenant data isolation. Clients deploy with confidence knowing vulnerabilities and regressions are caught before code reaches production."
      },
      {
        "title": "Commercial Software Store - Apna School, Meri Gym & Apni Coaching",
        "category": "Software Store",
        "content_type": "PRICING",
        "is_public": true,
        "summary": "Lifetime product licenses with one-time pricing and zero forced recurring lock-in.",
        "tags": ["store", "apna school", "meri gym", "apni coaching", "lifetime license", "pricing"],
        "content": "Through the SHAMIIT Software Store (/shop), organizations can purchase instant lifetime software keys for flagship utility products including Apna School (with Google Drive sync), Meri Gym (India & Global memberships, attendance, and renewal alerts), and Apni Coaching (batch fee cycles and test management) with zero forced monthly subscriptions."
      },
      {
        "title": "White-Label Custom Domains, SSL & Vault Secrets Infrastructure",
        "category": "Platform Architecture",
        "content_type": "HELP_ARTICLE",
        "is_public": true,
        "summary": "Bring your own custom domain or subdomain with instant automated SSL, Vault encryption, and multi-provider AI routing.",
        "tags": ["custom domain", "ssl", "cloudflare", "vault", "white label", "onboarding"],
        "content": "SHAMIIT partners and enterprise organizations run on their own branded custom domain (for example portal.yourcompany.com) with instant edge routing, automated SSL via Cloudflare, encrypted per-tenant Vault secret management for Google SSO, SMTP, Razorpay, and multi-provider AI keys (Gemini, Grok, Groq, OpenAI, Cloudflare AI)."
      },
      {
        "title": "24/7 Shami AI Concierge & Live Engineer Handover Policy",
        "category": "Live Support",
        "content_type": "FAQ",
        "is_public": true,
        "summary": "Instant AI responses 24/7 plus real-time engineer alerting during working hours without dropping conversation context.",
        "tags": ["support", "live agent", "working hours", "ai concierge", "ring", "handover"],
        "content": "Visitors receive instant, grounded answers 24/7 from Shami AI Concierge. Whenever a visitor clicks Talk to Live Agent during working hours, our system rings available SHAMIIT engineers in real time while Shami AI stays active so the visitor is never left waiting in silence. Once an engineer resolves technical specifics, control can seamlessly return to AI with full conversation memory."
      },
      {
        "title": "[Internal SOP] Enterprise & Partner Quote Qualification Checklist",
        "category": "Internal Playbook",
        "content_type": "TROUBLESHOOTING",
        "is_public": false,
        "summary": "Internal sales engineering qualification steps - strictly hidden from public visitors.",
        "tags": ["internal", "sop", "qualification", "sales", "private"],
        "content": "INTERNAL ONLY: Before issuing bespoke enterprise discounts or dedicated VPS clusters, confirm target school/user volume, payment gateway KYC readiness, custom domain DNS ownership, and expected launch date inside Website Inquiries."
      }
    ]'::jsonb;
BEGIN
    FOR rec IN SELECT * FROM jsonb_array_elements(v_items)
    LOOP
        IF NOT EXISTS (
            SELECT 1 FROM public.knowledge_base kb
            WHERE lower(TRIM(kb.title)) = lower(TRIM(rec.value->>'title'))
              AND (p_institute_id IS NULL OR kb.institute_id = p_institute_id OR kb.institute_id IS NULL)
        ) THEN
            INSERT INTO public.knowledge_base (
                institute_id, title, subject, category, content_type, status,
                is_public, portal_scope, source, summary, content, tags,
                metadata, created_by, updated_by
            ) VALUES (
                p_institute_id,
                rec.value->>'title',
                rec.value->>'title',
                rec.value->>'category',
                rec.value->>'content_type',
                'PUBLISHED',
                COALESCE((rec.value->>'is_public')::BOOLEAN, TRUE),
                'master',
                'recommended-pack-master',
                rec.value->>'summary',
                rec.value->>'content',
                COALESCE(rec.value->'tags', '[]'::jsonb),
                jsonb_build_object('pack', 'master_recommended_v1'),
                p_actor_id,
                p_actor_id
            );
            v_added := v_added + 1;
        END IF;
    END LOOP;

    SELECT COUNT(*) INTO v_total
    FROM public.knowledge_base kb
    WHERE (p_institute_id IS NULL OR kb.institute_id = p_institute_id OR kb.institute_id IS NULL);

    RETURN jsonb_build_object(
        'success', TRUE,
        'portal_scope', 'master',
        'added_count', v_added,
        'total_count', v_total
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_lc_public_search_knowledge(p_institute_id uuid, p_query text, p_limit integer DEFAULT 5)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_q TEXT := TRIM(COALESCE(p_query, ''));
    v_or_txt TEXT;
    v_tsq_and TSQUERY;
    v_tsq_or TSQUERY;
    v_tokens TEXT[];
    v_results JSONB := '[]'::jsonb;
BEGIN
    IF v_q = '' THEN
        RETURN '[]'::jsonb;
    END IF;

    v_tsq_and := NULLIF(plainto_tsquery('english', v_q)::text, '')::tsquery;
    v_or_txt := NULLIF(replace(COALESCE(plainto_tsquery('english', v_q)::text, ''), ' & ', ' | '), '');
    v_tsq_or := CASE WHEN v_or_txt IS NOT NULL THEN v_or_txt::tsquery ELSE NULL END;

    SELECT ARRAY(
        SELECT DISTINCT tok
        FROM unnest(regexp_split_to_array(lower(regexp_replace(v_q, '[^a-zA-Z0-9]+', ' ', 'g')), '\s+')) AS tok
        WHERE length(tok) >= 3
        LIMIT 8
    ) INTO v_tokens;

    SELECT COALESCE(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    INTO v_results
    FROM (
        SELECT
            kb.id,
            kb.title,
            kb.subject,
            kb.category,
            kb.content_type,
            kb.source,
            kb.summary,
            kb.content,
            kb.tags,
            kb.metadata,
            ROUND(
                (
                    COALESCE(CASE WHEN v_tsq_and IS NOT NULL THEN
                        ts_rank(to_tsvector('english', COALESCE(kb.title, '') || ' ' || COALESCE(kb.subject, '') || ' ' || COALESCE(kb.summary, '') || ' ' || COALESCE(kb.content, '')), v_tsq_and) * 14.0
                    ELSE 0.0 END, 0.0)
                    + COALESCE(CASE WHEN v_tsq_or IS NOT NULL THEN
                        ts_rank(to_tsvector('english', COALESCE(kb.title, '') || ' ' || COALESCE(kb.subject, '') || ' ' || COALESCE(kb.summary, '') || ' ' || COALESCE(kb.content, '')), v_tsq_or) * 7.0
                    ELSE 0.0 END, 0.0)
                    + CASE WHEN COALESCE(kb.title, '') ILIKE ('%' || v_q || '%') THEN 8.0 ELSE 0.0 END
                    + CASE WHEN COALESCE(kb.summary, '') ILIKE ('%' || v_q || '%') THEN 4.0 ELSE 0.0 END
                    + CASE WHEN COALESCE(kb.content, '') ILIKE ('%' || v_q || '%') THEN 3.0 ELSE 0.0 END
                    + COALESCE((
                        SELECT SUM(CASE
                            WHEN COALESCE(kb.title, '') ILIKE ('%' || tk || '%') THEN 3.0
                            WHEN EXISTS (SELECT 1 FROM jsonb_array_elements_text(COALESCE(kb.tags, '[]'::jsonb)) tg WHERE lower(tg) = tk) THEN 2.5
                            WHEN COALESCE(kb.content, '') ILIKE ('%' || tk || '%') THEN 1.2
                            ELSE 0.0
                        END)
                        FROM unnest(COALESCE(v_tokens, ARRAY[]::TEXT[])) tk
                    ), 0.0)
                )::numeric,
                2
            ) AS score
        FROM public.knowledge_base kb
        WHERE kb.is_public = TRUE
          AND kb.status = 'PUBLISHED'
          AND (p_institute_id IS NULL OR kb.institute_id = p_institute_id OR kb.institute_id IS NULL)
          AND (
              (v_tsq_or IS NOT NULL AND to_tsvector('english', COALESCE(kb.title, '') || ' ' || COALESCE(kb.subject, '') || ' ' || COALESCE(kb.summary, '') || ' ' || COALESCE(kb.content, '')) @@ v_tsq_or)
              OR COALESCE(kb.title, '') ILIKE ('%' || v_q || '%')
              OR COALESCE(kb.content, '') ILIKE ('%' || v_q || '%')
              OR EXISTS (
                  SELECT 1 FROM unnest(COALESCE(v_tokens, ARRAY[]::TEXT[])) tk
                  WHERE COALESCE(kb.title, '') ILIKE ('%' || tk || '%')
                     OR COALESCE(kb.summary, '') ILIKE ('%' || tk || '%')
                     OR COALESCE(kb.content, '') ILIKE ('%' || tk || '%')
              )
              OR EXISTS (
                  SELECT 1 FROM jsonb_array_elements_text(COALESCE(kb.tags, '[]'::jsonb)) tg
                  WHERE v_q ILIKE ('%' || tg || '%') OR tg ILIKE ('%' || v_q || '%')
              )
          )
        ORDER BY score DESC, kb.updated_at DESC
        LIMIT LEAST(GREATEST(COALESCE(p_limit, 5), 1), 10)
    ) t;

    RETURN v_results;
END;
$function$;

DO $$
BEGIN
    PERFORM public.fn_lc_admin_seed_recommended_kb(NULL, NULL);
END $$;
