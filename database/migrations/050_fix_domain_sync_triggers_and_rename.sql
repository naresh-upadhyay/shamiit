-- Migration 050: Fix domain rename UniqueViolation (partner_domains_pkey / institute_domains_pkey)
-- and reset stale probe fields when renaming an existing custom domain.
--
-- Root Cause:
--   When fn_platform_domain_upsert updated an existing institute_domains row (keeping its UUID id)
--   from old.example.com to new.example.com, trg_sync_institute_domain_to_partner_domain executed:
--     INSERT INTO public.partner_domains (id, domain, ...) VALUES (NEW.id, NEW.domain, ...)
--     ON CONFLICT (domain) DO UPDATE ...
--   Because new.example.com did not yet exist, Postgres attempted INSERT with the existing id
--   and threw UniqueViolation on partner_domains_pkey (mapped to HTTP 409:
--   "Record already exists with the same unique identifier").
--   The reverse trigger fn_sync_partner_domain_to_institute_domain had the exact same bug.

CREATE OR REPLACE FUNCTION public.fn_sync_institute_domain_to_partner_domain()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
    v_is_partner BOOLEAN;
    v_role TEXT;
    v_new_dom TEXT;
    v_old_dom TEXT;
    v_tok TEXT;
BEGIN
    IF pg_trigger_depth() > 1 THEN
        RETURN COALESCE(NEW, OLD);
    END IF;

    IF TG_OP = 'DELETE' THEN
        v_old_dom := LOWER(TRIM(COALESCE(OLD.domain, '')));
        DELETE FROM public.partner_domains
        WHERE id = OLD.id
           OR (v_old_dom <> '' AND LOWER(TRIM(domain)) = v_old_dom);
        RETURN OLD;
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM public.master_partners WHERE id = NEW.institute_id AND deleted_at IS NULL
    ) INTO v_is_partner;
    IF NOT v_is_partner THEN
        RETURN NEW;
    END IF;

    v_new_dom := LOWER(TRIM(COALESCE(NEW.domain, '')));
    IF v_new_dom = '' THEN
        RETURN NEW;
    END IF;

    v_role := CASE
        WHEN LOWER(COALESCE(NEW.portal_type, 'partner')) IN ('partner', 'partners_console') THEN 'partners_console'
        ELSE LOWER(NEW.portal_type)
    END;
    v_tok := COALESCE(NULLIF(NEW.verification_token, ''), encode(gen_random_bytes(12), 'hex'));

    -- Remove any duplicate row holding the target domain for another id owned by this partner
    -- (or an orphaned row owned by a deleted partner) so UPDATE on id never collides.
    DELETE FROM public.partner_domains pd
    WHERE LOWER(TRIM(pd.domain)) = v_new_dom
      AND pd.id <> NEW.id
      AND (
          pd.partner_id = NEW.institute_id
          OR NOT EXISTS (
              SELECT 1 FROM public.master_partners mp
              WHERE mp.id = pd.partner_id AND mp.deleted_at IS NULL
          )
      );

    IF TG_OP = 'UPDATE' THEN
        UPDATE public.partner_domains
        SET partner_id = NEW.institute_id,
            domain = v_new_dom,
            portal_role = v_role,
            is_primary = COALESCE(NEW.is_primary, TRUE),
            is_active = COALESCE(NEW.is_active, TRUE),
            enforce_https = COALESCE(NEW.enforce_https, TRUE),
            dns_status = CASE WHEN NEW.dns_status = 'error' THEN 'error' ELSE COALESCE(NEW.dns_status, 'pending') END,
            tls_status = CASE WHEN NEW.tls_status = 'error' THEN 'error' ELSE COALESCE(NEW.tls_status, 'pending') END,
            verification_token = COALESCE(NULLIF(NEW.verification_token, ''), public.partner_domains.verification_token),
            last_checked_at = NEW.last_checked_at,
            verified_at = NEW.verified_at
        WHERE id = NEW.id;

        IF NOT FOUND THEN
            INSERT INTO public.partner_domains (
                id, partner_id, domain, portal_role, is_primary, is_active, enforce_https,
                dns_status, tls_status, verification_token, last_checked_at, verified_at, created_at
            ) VALUES (
                NEW.id, NEW.institute_id, v_new_dom, v_role,
                COALESCE(NEW.is_primary, TRUE), COALESCE(NEW.is_active, TRUE), COALESCE(NEW.enforce_https, TRUE),
                CASE WHEN NEW.dns_status = 'error' THEN 'error' ELSE COALESCE(NEW.dns_status, 'pending') END,
                CASE WHEN NEW.tls_status = 'error' THEN 'error' ELSE COALESCE(NEW.tls_status, 'pending') END,
                v_tok, NEW.last_checked_at, NEW.verified_at, COALESCE(NEW.created_at, NOW())
            )
            ON CONFLICT (domain) DO UPDATE SET
                partner_id = EXCLUDED.partner_id,
                portal_role = EXCLUDED.portal_role,
                is_primary = EXCLUDED.is_primary,
                is_active = EXCLUDED.is_active,
                enforce_https = EXCLUDED.enforce_https,
                dns_status = EXCLUDED.dns_status,
                tls_status = EXCLUDED.tls_status,
                verification_token = COALESCE(NULLIF(EXCLUDED.verification_token, ''), public.partner_domains.verification_token),
                last_checked_at = EXCLUDED.last_checked_at,
                verified_at = EXCLUDED.verified_at;
        END IF;
    ELSE
        INSERT INTO public.partner_domains (
            id, partner_id, domain, portal_role, is_primary, is_active, enforce_https,
            dns_status, tls_status, verification_token, last_checked_at, verified_at, created_at
        ) VALUES (
            NEW.id, NEW.institute_id, v_new_dom, v_role,
            COALESCE(NEW.is_primary, TRUE), COALESCE(NEW.is_active, TRUE), COALESCE(NEW.enforce_https, TRUE),
            CASE WHEN NEW.dns_status = 'error' THEN 'error' ELSE COALESCE(NEW.dns_status, 'pending') END,
            CASE WHEN NEW.tls_status = 'error' THEN 'error' ELSE COALESCE(NEW.tls_status, 'pending') END,
            v_tok, NEW.last_checked_at, NEW.verified_at, COALESCE(NEW.created_at, NOW())
        )
        ON CONFLICT (domain) DO UPDATE SET
            partner_id = EXCLUDED.partner_id,
            portal_role = EXCLUDED.portal_role,
            is_primary = EXCLUDED.is_primary,
            is_active = EXCLUDED.is_active,
            enforce_https = EXCLUDED.enforce_https,
            dns_status = EXCLUDED.dns_status,
            tls_status = EXCLUDED.tls_status,
            verification_token = COALESCE(NULLIF(EXCLUDED.verification_token, ''), public.partner_domains.verification_token),
            last_checked_at = EXCLUDED.last_checked_at,
            verified_at = EXCLUDED.verified_at;
    END IF;

    IF COALESCE(NEW.is_primary, FALSE) THEN
        UPDATE public.master_partners
        SET primary_domain = v_new_dom, updated_at = NOW()
        WHERE id = NEW.institute_id;
    END IF;
    RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_sync_partner_domain_to_institute_domain()
RETURNS trigger
LANGUAGE plpgsql
AS $function$
DECLARE
    v_portal TEXT;
    v_token TEXT;
    v_new_dom TEXT;
    v_old_dom TEXT;
BEGIN
    IF pg_trigger_depth() > 1 THEN
        RETURN COALESCE(NEW, OLD);
    END IF;

    IF TG_OP = 'DELETE' THEN
        v_old_dom := LOWER(TRIM(COALESCE(OLD.domain, '')));
        DELETE FROM public.institute_domains
        WHERE id = OLD.id
           OR (v_old_dom <> '' AND LOWER(TRIM(domain)) = v_old_dom);
        RETURN OLD;
    END IF;

    v_new_dom := LOWER(TRIM(COALESCE(NEW.domain, '')));
    IF v_new_dom = '' THEN
        RETURN NEW;
    END IF;

    v_portal := CASE
        WHEN LOWER(COALESCE(NEW.portal_role, 'partners_console')) IN ('admin', 'academic') THEN LOWER(NEW.portal_role)
        ELSE 'partner'
    END;
    v_token := REPLACE(COALESCE(NEW.verification_token, ''), 'shamiit-master-verify=', '');
    IF v_token = '' THEN
        v_token := encode(gen_random_bytes(12), 'hex');
    END IF;

    DELETE FROM public.institute_domains d
    WHERE LOWER(TRIM(d.domain)) = v_new_dom
      AND d.id <> NEW.id
      AND (
          d.institute_id = NEW.partner_id
          OR NOT EXISTS (
              SELECT 1 FROM public.institutes s
              WHERE s.id = d.institute_id AND s.deleted_at IS NULL
          )
      );

    IF TG_OP = 'UPDATE' THEN
        UPDATE public.institute_domains
        SET institute_id = NEW.partner_id,
            domain = v_new_dom,
            portal_type = v_portal,
            is_primary = COALESCE(NEW.is_primary, TRUE),
            enforce_https = COALESCE(NEW.enforce_https, TRUE),
            is_active = COALESCE(NEW.is_active, TRUE),
            verification_token = COALESCE(NULLIF(v_token, ''), public.institute_domains.verification_token),
            dns_status = CASE WHEN NEW.dns_status = 'failed' THEN 'error' ELSE COALESCE(NEW.dns_status, 'pending') END,
            tls_status = CASE WHEN NEW.tls_status = 'failed' THEN 'error' ELSE COALESCE(NEW.tls_status, 'pending') END,
            last_checked_at = NEW.last_checked_at,
            verified_at = NEW.verified_at,
            updated_at = NOW()
        WHERE id = NEW.id;

        IF NOT FOUND THEN
            INSERT INTO public.institute_domains (
                id, institute_id, domain, portal_type, is_primary, enforce_https, is_active,
                verification_token, dns_status, tls_status, last_checked_at, verified_at, created_at, updated_at
            ) VALUES (
                NEW.id, NEW.partner_id, v_new_dom, v_portal,
                COALESCE(NEW.is_primary, TRUE), COALESCE(NEW.enforce_https, TRUE), COALESCE(NEW.is_active, TRUE),
                v_token,
                CASE WHEN NEW.dns_status = 'failed' THEN 'error' ELSE COALESCE(NEW.dns_status, 'pending') END,
                CASE WHEN NEW.tls_status = 'failed' THEN 'error' ELSE COALESCE(NEW.tls_status, 'pending') END,
                NEW.last_checked_at, NEW.verified_at, COALESCE(NEW.created_at, NOW()), NOW()
            )
            ON CONFLICT ((LOWER(BTRIM(domain)))) DO UPDATE SET
                institute_id = EXCLUDED.institute_id,
                portal_type = EXCLUDED.portal_type,
                is_primary = EXCLUDED.is_primary,
                enforce_https = EXCLUDED.enforce_https,
                is_active = EXCLUDED.is_active,
                verification_token = COALESCE(NULLIF(EXCLUDED.verification_token, ''), public.institute_domains.verification_token),
                dns_status = EXCLUDED.dns_status,
                tls_status = EXCLUDED.tls_status,
                last_checked_at = EXCLUDED.last_checked_at,
                verified_at = EXCLUDED.verified_at,
                updated_at = NOW();
        END IF;
    ELSE
        INSERT INTO public.institute_domains (
            id, institute_id, domain, portal_type, is_primary, enforce_https, is_active,
            verification_token, dns_status, tls_status, last_checked_at, verified_at, created_at, updated_at
        ) VALUES (
            NEW.id, NEW.partner_id, v_new_dom, v_portal,
            COALESCE(NEW.is_primary, TRUE), COALESCE(NEW.enforce_https, TRUE), COALESCE(NEW.is_active, TRUE),
            v_token,
            CASE WHEN NEW.dns_status = 'failed' THEN 'error' ELSE COALESCE(NEW.dns_status, 'pending') END,
            CASE WHEN NEW.tls_status = 'failed' THEN 'error' ELSE COALESCE(NEW.tls_status, 'pending') END,
            NEW.last_checked_at, NEW.verified_at, COALESCE(NEW.created_at, NOW()), NOW()
        )
        ON CONFLICT ((LOWER(BTRIM(domain)))) DO UPDATE SET
            institute_id = EXCLUDED.institute_id,
            portal_type = EXCLUDED.portal_type,
            is_primary = EXCLUDED.is_primary,
            enforce_https = EXCLUDED.enforce_https,
            is_active = EXCLUDED.is_active,
            verification_token = COALESCE(NULLIF(EXCLUDED.verification_token, ''), public.institute_domains.verification_token),
            dns_status = EXCLUDED.dns_status,
            tls_status = EXCLUDED.tls_status,
            last_checked_at = EXCLUDED.last_checked_at,
            verified_at = EXCLUDED.verified_at,
            updated_at = NOW();
    END IF;

    IF COALESCE(NEW.is_primary, FALSE) THEN
        UPDATE public.master_partners
        SET primary_domain = v_new_dom, updated_at = NOW()
        WHERE id = NEW.partner_id;
    END IF;
    RETURN NEW;
END;
$function$;

-- Also reset stale probe state on rename inside fn_platform_domain_upsert and reclaim orphaned partner_domains rows
CREATE OR REPLACE FUNCTION public.fn_platform_domain_upsert(
    p_institute_id uuid,
    p_domain text,
    p_portal_type text DEFAULT 'partner'::text,
    p_is_primary boolean DEFAULT true,
    p_enforce_https boolean DEFAULT true,
    p_is_active boolean DEFAULT true,
    p_actor_id uuid DEFAULT NULL::uuid,
    p_domain_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_domain TEXT;
    v_portal TEXT;
    v_existing_id UUID;
    v_existing_institute UUID;
    v_existing_active BOOLEAN;
    v_owner_deleted TIMESTAMPTZ;
    v_owner_status TEXT;
    v_row JSONB;
    v_institute RECORD;
BEGIN
    IF p_institute_id = '00000000-0000-0000-0000-000000000001'::uuid THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Cannot bind a partner custom domain to Corporate HQ');
    END IF;

    SELECT id, name, institute_code, subscription_status
    INTO v_institute
    FROM public.institutes
    WHERE id = p_institute_id AND deleted_at IS NULL;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Partner tenant not found');
    END IF;

    v_domain := LOWER(TRIM(COALESCE(p_domain, '')));
    v_domain := REGEXP_REPLACE(v_domain, '^https?://', '', 'i');
    v_domain := SPLIT_PART(v_domain, '/', 1);
    v_domain := SPLIT_PART(v_domain, '?', 1);
    v_domain := REGEXP_REPLACE(v_domain, ':\d+$', '');
    v_domain := REGEXP_REPLACE(v_domain, '\.+$', '');

    IF v_domain = '' OR v_domain !~ '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$' THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'Enter a valid domain (e.g. partners.acme.com)');
    END IF;

    v_portal := LOWER(TRIM(COALESCE(p_portal_type, 'partner')));
    IF v_portal IN ('partners_console', '') THEN
        v_portal := 'partner';
    END IF;
    IF v_portal NOT IN ('partner', 'admin', 'academic') THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 400, 'error', 'portal_type must be partner, admin, or academic');
    END IF;

    SELECT d.id, d.institute_id, d.is_active, s.deleted_at, LOWER(COALESCE(s.subscription_status, 'active'))
    INTO v_existing_id, v_existing_institute, v_existing_active, v_owner_deleted, v_owner_status
    FROM public.institute_domains d
    LEFT JOIN public.institutes s ON s.id = d.institute_id
    WHERE LOWER(TRIM(d.domain)) = v_domain
    LIMIT 1;

    IF v_existing_id IS NOT NULL AND v_existing_institute <> p_institute_id THEN
        IF COALESCE(v_existing_active, FALSE) IS TRUE
           AND v_owner_deleted IS NULL
           AND COALESCE(v_owner_status, 'active') NOT IN ('terminated', 'cancelled', 'archived') THEN
            RETURN jsonb_build_object(
                'success', FALSE,
                'status_code', 409,
                'error', format('Domain "%s" is already bound to another active Partner', v_domain)
            );
        END IF;

        DELETE FROM public.institute_domains WHERE id = v_existing_id;
        DELETE FROM public.partner_domains
        WHERE LOWER(TRIM(domain)) = v_domain AND partner_id <> p_institute_id;
        UPDATE public.institutes
        SET custom_domain = NULL, updated_at = NOW()
        WHERE id = v_existing_institute AND LOWER(TRIM(COALESCE(custom_domain, ''))) = v_domain;
        UPDATE public.master_partners
        SET primary_domain = '', updated_at = NOW()
        WHERE id = v_existing_institute AND LOWER(TRIM(COALESCE(primary_domain, ''))) = v_domain;
        v_existing_id := NULL;
        v_existing_institute := NULL;
    END IF;

    -- Also clear stale/orphaned partner_domains entries holding this domain for deleted/terminated partners
    DELETE FROM public.partner_domains pd
    WHERE LOWER(TRIM(pd.domain)) = v_domain
      AND pd.partner_id <> p_institute_id
      AND NOT EXISTS (
          SELECT 1 FROM public.master_partners mp
          WHERE mp.id = pd.partner_id
            AND mp.deleted_at IS NULL
            AND LOWER(COALESCE(mp.status, 'active')) NOT IN ('terminated', 'cancelled', 'archived')
      );

    IF p_domain_id IS NOT NULL AND v_existing_id IS NOT NULL AND v_existing_id <> p_domain_id THEN
        RETURN jsonb_build_object('success', FALSE, 'status_code', 409, 'error', format('Domain "%s" already exists', v_domain));
    END IF;

    IF COALESCE(p_is_primary, TRUE) THEN
        UPDATE public.institute_domains
        SET is_primary = FALSE,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE institute_id = p_institute_id
          AND portal_type = v_portal
          AND is_primary = TRUE
          AND (p_domain_id IS NULL OR id <> p_domain_id)
          AND LOWER(TRIM(domain)) <> v_domain;
    END IF;

    IF p_domain_id IS NOT NULL THEN
        UPDATE public.institute_domains
        SET institute_id = p_institute_id,
            domain = v_domain,
            portal_type = v_portal,
            is_primary = COALESCE(p_is_primary, is_primary),
            enforce_https = COALESCE(p_enforce_https, enforce_https),
            is_active = COALESCE(p_is_active, is_active),
            dns_status = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN 'pending' ELSE dns_status END,
            tls_status = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN 'pending' ELSE tls_status END,
            last_error = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN NULL ELSE last_error END,
            verified_at = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN NULL ELSE verified_at END,
            last_checked_at = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN NULL ELSE last_checked_at END,
            last_resolved_ips = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN '[]'::jsonb ELSE last_resolved_ips END,
            last_resolved_cname = CASE WHEN LOWER(TRIM(domain)) <> v_domain THEN NULL ELSE last_resolved_cname END,
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = p_domain_id
        RETURNING to_jsonb(institute_domains.*) INTO v_row;

        IF v_row IS NULL THEN
            RETURN jsonb_build_object('success', FALSE, 'status_code', 404, 'error', 'Domain record not found');
        END IF;
    ELSIF v_existing_id IS NOT NULL THEN
        UPDATE public.institute_domains
        SET portal_type = v_portal,
            is_primary = COALESCE(p_is_primary, is_primary),
            enforce_https = COALESCE(p_enforce_https, enforce_https),
            is_active = COALESCE(p_is_active, is_active),
            updated_by = p_actor_id,
            updated_at = NOW()
        WHERE id = v_existing_id
        RETURNING to_jsonb(institute_domains.*) INTO v_row;
    ELSE
        INSERT INTO public.institute_domains (
            institute_id, domain, portal_type, is_primary, enforce_https, is_active, created_by, updated_by
        )
        VALUES (
            p_institute_id, v_domain, v_portal, COALESCE(p_is_primary, TRUE), COALESCE(p_enforce_https, TRUE), COALESCE(p_is_active, TRUE), p_actor_id, p_actor_id
        )
        RETURNING to_jsonb(institute_domains.*) INTO v_row;
    END IF;

    IF COALESCE(p_is_primary, TRUE) THEN
        UPDATE public.institutes SET custom_domain = v_domain, updated_at = NOW() WHERE id = p_institute_id;
        UPDATE public.master_partners SET primary_domain = v_domain, updated_at = NOW() WHERE id = p_institute_id;
    END IF;

    RETURN jsonb_build_object('success', TRUE, 'data', v_row);
END;
$function$;
