-- ============================================================================
-- 089_zoho_payments_and_gateway_priority.sql
-- Adds Zoho Payments (India & Multi-DC) support alongside Razorpay,
-- dynamic multi-gateway priority & failover routing configuration in
-- platform_settings, lookup key-values, and relaxed gateway/status constraints.
-- ============================================================================
BEGIN;

-- 1. Ensure Lookup Key-Values include ZOHO_PAYMENTS & sandbox environment mode
DO $$
DECLARE
    r RECORD;
    v_key_id UUID;
    v_inst RECORD;
    v_inst_key_id UUID;
BEGIN
    FOR r IN
        SELECT * FROM (VALUES
            ('PAYMENT_GATEWAY', 'Payment Gateway Provider', 'Supported online payment gateway integrations.', 'credit_card_outlined', 'ZOHO_PAYMENTS', 'Zoho Payments', 15, 'Zoho Payments (UPI, Cards, NetBanking, Wallets)'),
            ('PAYMENT_GATEWAY', 'Payment Gateway Provider', 'Supported online payment gateway integrations.', 'credit_card_outlined', 'RAZORPAY', 'Razorpay', 10, 'Razorpay Payment Gateway & Smart Collect'),
            ('GATEWAY_ENV_MODE', 'Gateway Environment Mode', 'Environment targets for payment gateway credentials.', 'tune_outlined', 'test', 'Test Mode', 10, 'Test / QA environment'),
            ('GATEWAY_ENV_MODE', 'Gateway Environment Mode', 'Environment targets for payment gateway credentials.', 'tune_outlined', 'sandbox', 'Sandbox Mode', 15, 'Gateway Sandbox environment'),
            ('GATEWAY_ENV_MODE', 'Gateway Environment Mode', 'Environment targets for payment gateway credentials.', 'tune_outlined', 'live', 'Live Production', 20, 'Production live gateway')
        ) AS t(key_code, key_name, key_desc, icon, value_code, value_name, sort_order, val_desc)
    LOOP
        SELECT k.id INTO v_key_id
        FROM public.platform_lookup_keys k
        WHERE UPPER(k.key_code) = UPPER(r.key_code) AND k.deleted_at IS NULL
        LIMIT 1;

        IF v_key_id IS NULL THEN
            INSERT INTO public.platform_lookup_keys (key_code, key_name, description, icon, is_system, key_type, status)
            VALUES (r.key_code, r.key_name, r.key_desc, r.icon, TRUE, 'SYSTEM', 'ACTIVE')
            RETURNING id INTO v_key_id;
        END IF;

        INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, description, sort_order, status)
        SELECT v_key_id, r.value_code, r.value_name, r.val_desc, r.sort_order, 'ACTIVE'
        WHERE NOT EXISTS (
            SELECT 1 FROM public.platform_lookup_values lv
            WHERE lv.lookup_key_id = v_key_id
              AND lv.status = 'ACTIVE'
              AND lv.deleted_at IS NULL
              AND (UPPER(lv.value_code) = UPPER(r.value_code)
                   OR UPPER(TRIM(lv.value_name)) = UPPER(TRIM(r.value_name)))
        )
        ON CONFLICT DO NOTHING;

        FOR v_inst IN SELECT id FROM public.institutes WHERE deleted_at IS NULL LOOP
            SELECT k.id INTO v_inst_key_id
            FROM public.lookup_keys k
            WHERE k.institute_id = v_inst.id
              AND UPPER(k.key_code) = UPPER(r.key_code)
              AND k.deleted_at IS NULL
            LIMIT 1;

            IF v_inst_key_id IS NULL THEN
                INSERT INTO public.lookup_keys (institute_id, key_code, key_name, description, key_type, icon, status)
                VALUES (v_inst.id, r.key_code, r.key_name, r.key_desc, 'SYSTEM', r.icon, 'ACTIVE')
                RETURNING id INTO v_inst_key_id;
            END IF;

            INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_code, value_name, description, sort_order, status)
            SELECT v_inst_key_id, v_inst.id, r.value_code, r.value_name, r.val_desc, r.sort_order, 'ACTIVE'
            WHERE NOT EXISTS (
                SELECT 1 FROM public.lookup_values lv
                WHERE lv.lookup_key_id = v_inst_key_id
                  AND lv.status = 'ACTIVE'
                  AND lv.deleted_at IS NULL
                  AND (UPPER(lv.value_code) = UPPER(r.value_code)
                       OR UPPER(TRIM(lv.value_name)) = UPPER(TRIM(r.value_name)))
            )
            ON CONFLICT DO NOTHING;
        END LOOP;
    END LOOP;
END $$;

-- 2. Extend payment table check constraints & metadata columns for Zoho Payments
ALTER TABLE public.subscription_payments
    DROP CONSTRAINT IF EXISTS subscription_payments_gateway_check;

ALTER TABLE public.subscription_payments
    ADD CONSTRAINT subscription_payments_gateway_check
    CHECK (gateway = ANY (ARRAY[
        'razorpay'::text,
        'zoho_payments'::text,
        'razorpay_smart_collect'::text,
        'stripe'::text,
        'cashfree'::text,
        'upi'::text,
        'bank_transfer'::text,
        'manual'::text
    ]));

ALTER TABLE public.partner_payments
    DROP CONSTRAINT IF EXISTS partner_payments_payment_method_check;

ALTER TABLE public.partner_payments
    ADD CONSTRAINT partner_payments_payment_method_check
    CHECK (payment_method IN (
        'upi',
        'card',
        'netbanking',
        'bank_transfer',
        'razorpay',
        'smart_collect',
        'zoho_payments'
    ));

ALTER TABLE public.partner_payments
    ADD COLUMN IF NOT EXISTS gateway_session_id TEXT NULL,
    ADD COLUMN IF NOT EXISTS gateway_provider TEXT NULL;

ALTER TABLE public.website_cart_orders
    ADD COLUMN IF NOT EXISTS payment_gateway TEXT NULL,
    ADD COLUMN IF NOT EXISTS gateway_order_id TEXT NULL,
    ADD COLUMN IF NOT EXISTS gateway_payment_id TEXT NULL,
    ADD COLUMN IF NOT EXISTS gateway_session_id TEXT NULL;

ALTER TABLE public.website_cart_orders
    DROP CONSTRAINT IF EXISTS website_cart_orders_status_check;

ALTER TABLE public.website_cart_orders
    ADD CONSTRAINT website_cart_orders_status_check
    CHECK (status = ANY (ARRAY[
        'pending_verification'::text,
        'paid'::text,
        'payment_confirmed'::text,
        'license_issued'::text,
        'refund_requested'::text,
        'refunded'::text,
        'cancelled'::text
    ]));

-- 3. Merge multi-gateway priority defaults into platform_settings (payment_gateway)
UPDATE public.platform_settings
SET value_json = jsonb_build_object(
        'provider', COALESCE(NULLIF(value_json->>'provider', ''), 'RAZORPAY'),
        'mode', COALESCE(NULLIF(value_json->>'mode', ''), 'test'),
        'currency', COALESCE(NULLIF(value_json->>'currency', ''), 'INR'),
        'tax_percent', COALESCE((value_json->>'tax_percent')::numeric, 18.0),
        'upi_enabled', COALESCE((value_json->>'upi_enabled')::boolean, TRUE),
        'priority_order', COALESCE(value_json->'priority_order', '["RAZORPAY", "ZOHO_PAYMENTS"]'::jsonb),
        'failover_enabled', COALESCE((value_json->>'failover_enabled')::boolean, TRUE),
        'allow_customer_gateway_choice', COALESCE((value_json->>'allow_customer_gateway_choice')::boolean, TRUE),
        'gateways', COALESCE(
            value_json->'gateways',
            '{
                "RAZORPAY": {"enabled": true, "mode": "test", "priority": 1, "smart_collect_enabled": true},
                "ZOHO_PAYMENTS": {"enabled": true, "mode": "test", "priority": 2, "domain": "IN"}
            }'::jsonb
        )
    ) || COALESCE(value_json, '{}'::jsonb),
    updated_at = NOW()
WHERE setting_key = 'payment_gateway';

COMMIT;
