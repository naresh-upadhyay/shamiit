-- ============================================================================
-- Migration 100: Guarantee At-Most-Once Partner Activation Welcome Email
-- Adds master_partners.welcome_email_sent_at atomic claim guard + marks
-- already-dispatched / retrying outbox rows completed so duplicate activation
-- emails are never re-sent.
-- ============================================================================
BEGIN;

ALTER TABLE public.master_partners
    ADD COLUMN IF NOT EXISTS welcome_email_sent_at TIMESTAMPTZ NULL;

-- 1. Backfill & stop any retrying welcome_invite rows that already attempted email dispatch
UPDATE public.partner_provisioning_outbox
SET status = 'completed',
    completed_at = COALESCE(completed_at, NOW()),
    last_error = CASE
        WHEN status = 'completed' THEN ''
        ELSE 'Halted duplicate retry after initial welcome_invite dispatch'
    END,
    updated_at = NOW()
WHERE task_type = 'welcome_invite'
  AND (
      status = 'completed'
      OR attempts >= 1
      OR last_error ILIKE '%Neither email nor WhatsApp%'
  );

UPDATE public.master_partners mp
SET welcome_email_sent_at = COALESCE(mp.welcome_email_sent_at, o.completed_at, NOW()),
    updated_at = NOW()
FROM public.partner_provisioning_outbox o
WHERE o.partner_id = mp.id
  AND o.task_type = 'welcome_invite'
  AND o.status = 'completed'
  AND mp.welcome_email_sent_at IS NULL;

-- 2. Atomic single-send claim SP for partner activation welcome email
CREATE OR REPLACE FUNCTION public.fn_partner_claim_welcome_email_send(p_partner_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_claimed BOOLEAN := FALSE;
BEGIN
    UPDATE public.master_partners
    SET welcome_email_sent_at = NOW(),
        updated_at = NOW()
    WHERE id = p_partner_id
      AND deleted_at IS NULL
      AND welcome_email_sent_at IS NULL
    RETURNING TRUE INTO v_claimed;

    RETURN COALESCE(v_claimed, FALSE);
END;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_release_welcome_email_claim(p_partner_id UUID)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    UPDATE public.master_partners
    SET welcome_email_sent_at = NULL,
        updated_at = NOW()
    WHERE id = p_partner_id
      AND deleted_at IS NULL;
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_provisioning_get_status(
    p_partner_id UUID,
    p_task_type TEXT
)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
    SELECT COALESCE(
        (
            SELECT status
            FROM public.partner_provisioning_outbox
            WHERE partner_id = p_partner_id
              AND task_type = BTRIM(p_task_type)
            LIMIT 1
        ),
        ''
    );
$$;

CREATE OR REPLACE FUNCTION public.fn_partner_provisioning_enqueue(
    p_partner_id UUID,
    p_application_id UUID,
    p_task_type TEXT,
    p_payload JSONB DEFAULT '{}'::jsonb
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
DECLARE
    v_id UUID;
    v_already_sent BOOLEAN := FALSE;
BEGIN
    IF p_task_type = 'welcome_invite' THEN
        SELECT (welcome_email_sent_at IS NOT NULL)
        INTO v_already_sent
        FROM public.master_partners
        WHERE id = p_partner_id;
    END IF;

    INSERT INTO public.partner_provisioning_outbox (
        partner_id, application_id, task_type, payload, status, attempts, next_retry_at, last_error, completed_at
    ) VALUES (
        p_partner_id,
        p_application_id,
        p_task_type,
        COALESCE(p_payload, '{}'::jsonb),
        CASE WHEN v_already_sent THEN 'completed' ELSE 'pending' END,
        0,
        NOW(),
        '',
        CASE WHEN v_already_sent THEN NOW() ELSE NULL END
    )
    ON CONFLICT (partner_id, task_type) DO UPDATE SET
        application_id = COALESCE(EXCLUDED.application_id, public.partner_provisioning_outbox.application_id),
        payload = EXCLUDED.payload,
        status = CASE
            WHEN public.partner_provisioning_outbox.status = 'completed' OR v_already_sent THEN 'completed'
            ELSE 'pending'
        END,
        completed_at = CASE
            WHEN public.partner_provisioning_outbox.status = 'completed' OR v_already_sent THEN COALESCE(public.partner_provisioning_outbox.completed_at, NOW())
            ELSE NULL
        END,
        next_retry_at = NOW(),
        updated_at = NOW()
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;

GRANT EXECUTE ON FUNCTION public.fn_partner_claim_welcome_email_send(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_release_welcome_email_claim(UUID) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_provisioning_get_status(UUID, TEXT) TO postgres, service_role;
GRANT EXECUTE ON FUNCTION public.fn_partner_provisioning_enqueue(UUID, UUID, TEXT, JSONB) TO postgres, service_role;

COMMIT;
