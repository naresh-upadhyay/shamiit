"""
Master Payment Bridge Hub & SMS Gateway Hub Control Plane + Internal Microservice APIs
=======================================================================================
Powers:
  1. Company Master Governance UI (`/platform/payment-bridge`, `/platform/sms-gateway`)
  2. Internal Cross-App Hub Federation (`/api/internal/payment-bridge/*`, `/api/internal/sms-gateway/*`)
"""
from __future__ import annotations

import hashlib
import json
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request
from pydantic import BaseModel

from app.api.sms_gateway import analyze_sms_encoding, normalize_phone_number, record_gateway_event
from app.core.security import require_permission
from app.routers.identity import _verify_internal_secret
from app.services.central_identity_service import ensure_central_org
from app.services.db_pool import call_sp, exec_one, exec_sql
from app.services.upi_service import generate_upi_link
from app.services.webhook_outbox import replay_webhook_event

router = APIRouter(tags=["Central Payment & SMS Hubs"])


class InternalIntentUpsertRequest(BaseModel):
    intent_id: str
    org_id: str
    org_name: Optional[str] = None
    student_id: Optional[str] = None
    invoice_id: Optional[str] = None
    intent_reference: str
    base_amount_paise: int
    total_amount_paise: int
    unique_paise: int = 0
    currency: str = "INR"
    upi_vpa: str = "shamiit@ybl"
    status: str = "PENDING"
    expires_at: Optional[str] = None
    grace_expires_at: Optional[str] = None
    source_app: str = "edushamiit"
    entity_type: str = "student_fee"
    entity_id: Optional[str] = None
    payer_name: Optional[str] = None
    callback_url: Optional[str] = None
    metadata: Optional[Dict[str, Any]] = None


class MasterGenericIntentCreateRequest(BaseModel):
    org_id: str
    amount_inr: float
    entity_type: str = "partner_invoice"
    entity_id: Optional[str] = None
    payer_name: Optional[str] = None
    upi_vpa: str = "shamiit@ybl"
    grace_minutes: int = 30
    callback_url: Optional[str] = None


class InternalSmsDispatchRequest(BaseModel):
    org_id: str
    org_name: Optional[str] = None
    recipient_number: str
    message_body: str
    sender_number: Optional[str] = None
    external_queue_id: Optional[str] = None
    reference_id: Optional[str] = None
    priority: str = "NORMAL"
    source_app: str = "edushamiit"
    callback_url: Optional[str] = None
    allow_shared_relay_fallback: bool = True


class InternalVerifySimRequest(BaseModel):
    org_id: str
    phone_number: str
    allow_shared_relay_fallback: bool = True


class MasterSendTestSmsRequest(BaseModel):
    org_id: str
    recipient_number: str
    message_body: str
    sender_number: Optional[str] = None
    device_id: Optional[str] = None
    priority: str = "HIGH"


# ============================================================================
# 1. MASTER CONTROL PLANE: PAYMENT BRIDGE HUB (/api/master/payment-bridge/*)
# ============================================================================
@router.get("/api/master/payment-bridge/overview")
async def master_payment_bridge_overview(
    org_id: Optional[str] = None,
    user: dict = Depends(require_permission("platform.payment_bridge.read", "platform.payment_bridge.crud.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp("fn_master_pb_overview", "%s::uuid", (clean_org,))
    return {"success": True, "data": data or {}}


@router.get("/api/master/payment-bridge/devices")
async def master_list_payment_devices(
    org_id: Optional[str] = None,
    search: Optional[str] = None,
    status: Optional[str] = None,
    access_granted: Optional[str] = None,
    sort_by: str = Query("is_online"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("platform.payment_bridge.tab.terminals.view", "platform.payment_bridge.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_master_pb_list_devices",
        "%s::uuid, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, status, access_granted, search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {"success": True, "data": data.get("items") or [], "total": data.get("total", 0)}


@router.get("/api/master/payment-bridge/notifications")
async def master_list_payment_notifications(
    org_id: Optional[str] = None,
    match_status: Optional[str] = None,
    source_app: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("platform.payment_bridge.tab.notifications.view", "platform.payment_bridge.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_master_pb_list_notifications",
        "%s::uuid, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, match_status, source_app, search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {"success": True, "data": data.get("items") or [], "total": data.get("total", 0)}


@router.get("/api/master/payment-bridge/intents")
async def master_list_payment_intents(
    org_id: Optional[str] = None,
    status: Optional[str] = None,
    entity_type: Optional[str] = None,
    source_app: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("platform.payment_bridge.tab.intents.view", "platform.payment_bridge.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_master_pb_list_intents",
        "%s::uuid, %s, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, status, entity_type, source_app, search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {"success": True, "data": data.get("items") or [], "total": data.get("total", 0)}


@router.post("/api/master/payment-bridge/intents")
async def master_create_generic_intent(
    body: MasterGenericIntentCreateRequest,
    user: dict = Depends(require_permission("platform.payment_bridge.crud.create")),
):
    if body.amount_inr <= 0:
        raise HTTPException(status_code=400, detail="amount_inr must be positive")
    if body.callback_url and body.callback_url.strip():
        from app.core.ssrf import validate_external_url
        try:
            validate_external_url(body.callback_url.strip())
        except Exception:
            raise HTTPException(status_code=400, detail="Invalid or disallowed callback_url")
    base_paise = int(round(body.amount_inr * 100))
    unique_paise = secrets.randbelow(98) + 1
    total_paise = base_paise + unique_paise
    ref = f"PAY-{datetime.now().strftime('%y%m%d')}-{secrets.token_hex(3).upper()}"
    grace_at = datetime.now(timezone.utc) + timedelta(minutes=max(body.grace_minutes, 5))

    org = await exec_one(
        "SELECT name, org_type FROM public.central_organizations WHERE id = %s::uuid LIMIT 1;",
        (body.org_id,),
    )
    row = await exec_one(
        """
        INSERT INTO public.payment_intents (
            institute_id, org_id, org_type, student_id, invoice_id, intent_reference,
            base_amount_paise, total_amount_paise, unique_paise, currency, upi_vpa,
            status, expires_at, grace_expires_at, source_app, entity_type, entity_id,
            payer_name, callback_url
        ) VALUES (
            %s::uuid, %s::uuid, %s, NULL, NULL, %s,
            %s, %s, %s, 'INR', %s,
            'PENDING', %s, %s, 'master', %s, %s,
            %s, %s
        )
        RETURNING id::text, org_id::text, intent_reference, base_amount_paise, total_amount_paise,
                  unique_paise, upi_vpa, status, grace_expires_at, created_at;
        """,
        (
            body.org_id,
            body.org_id,
            (org or {}).get("org_type") or "COMPANY_HQ",
            ref,
            base_paise,
            total_paise,
            unique_paise,
            body.upi_vpa.strip() or "shamiit@ybl",
            grace_at,
            grace_at,
            body.entity_type,
            body.entity_id or ref,
            body.payer_name or "Corporate Client",
            body.callback_url,
        ),
    )
    upi_uri = generate_upi_link(
        merchant_id=body.upi_vpa.strip() or "shamiit@ybl",
        merchant_name=(org or {}).get("name") or "Shami Innovation & Technologies LLP",
        amount=round(total_paise / 100.0, 2),
        transaction_id=ref,
        description=f"{body.entity_type}:{body.entity_id or ref}",
    )
    return {"success": True, "data": {**row, "upi_uri": upi_uri}}


@router.get("/api/master/payment-bridge/webhooks")
async def master_list_payment_webhooks(
    org_id: Optional[str] = None,
    status: Optional[str] = None,
    event_type: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("platform.payment_bridge.tab.webhooks.view", "platform.payment_bridge.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_identity_admin_list_webhook_outbox",
        "%s::uuid, %s, %s, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, status, event_type, None, "PAYMENT_", search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {"success": True, "data": data.get("items") or [], "total": data.get("total", 0)}


@router.post("/api/master/payment-bridge/webhooks/{delivery_id}/replay")
async def master_replay_payment_webhook(
    delivery_id: str,
    user: dict = Depends(require_permission("platform.payment_bridge.crud.update")),
):
    res = await replay_webhook_event(delivery_id)
    if not res.get("found"):
        raise HTTPException(status_code=404, detail="Webhook delivery record not found")
    return {"success": True, "data": res}


# ============================================================================
# 2. MASTER CONTROL PLANE: SMS GATEWAY HUB (/api/master/sms-gateway/*)
# ============================================================================
@router.get("/api/master/sms-gateway/overview")
async def master_sms_gateway_overview(
    org_id: Optional[str] = None,
    user: dict = Depends(require_permission("platform.sms_gateway.read", "platform.sms_gateway.crud.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp("fn_master_sms_overview", "%s::uuid", (clean_org,))
    return {"success": True, "data": data or {}}


@router.get("/api/master/sms-gateway/devices")
async def master_list_sms_devices(
    org_id: Optional[str] = None,
    online: Optional[str] = None,
    shared_relay: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("is_online"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("platform.sms_gateway.tab.devices.view", "platform.sms_gateway.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_master_sms_list_devices",
        "%s::uuid, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, online, shared_relay, search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {"success": True, "data": data.get("items") or [], "total": data.get("total", 0)}


@router.post("/api/master/sms-gateway/devices/{device_id}/toggle-shared-relay")
async def master_toggle_sms_shared_relay(
    device_id: str,
    allow_shared_relay: bool = Query(...),
    user: dict = Depends(require_permission("platform.sms_gateway.crud.update")),
):
    row = await exec_one(
        """
        UPDATE public.sms_gateway_devices
        SET allow_shared_relay = %s, updated_at = NOW()
        WHERE device_id = %s
        RETURNING device_id, allow_shared_relay, COALESCE(org_id, institute_id)::text AS org_id;
        """,
        (allow_shared_relay, device_id),
    )
    if not row:
        raise HTTPException(status_code=404, detail="SMS gateway device not found")
    return {"success": True, "data": row}


@router.get("/api/master/sms-gateway/sims")
async def master_list_sms_sims(
    org_id: Optional[str] = None,
    usage_mode: Optional[str] = None,
    is_active: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("is_active"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("platform.sms_gateway.tab.sims.view", "platform.sms_gateway.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_master_sms_list_sims",
        "%s::uuid, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, usage_mode, is_active, search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {"success": True, "data": data.get("items") or [], "total": data.get("total", 0)}


@router.get("/api/master/sms-gateway/messages")
async def master_list_sms_messages(
    org_id: Optional[str] = None,
    status: Optional[str] = None,
    direction: Optional[str] = None,
    priority: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("platform.sms_gateway.tab.queue.view", "platform.sms_gateway.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_master_sms_list_messages",
        "%s::uuid, %s, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, status, direction, priority, search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {"success": True, "data": data.get("items") or [], "total": data.get("total", 0)}


@router.post("/api/master/sms-gateway/send-test")
async def master_send_test_sms(
    body: MasterSendTestSmsRequest,
    user: dict = Depends(require_permission("platform.sms_gateway.crud.create")),
):
    recipient = normalize_phone_number(body.recipient_number)
    enc = analyze_sms_encoding(body.message_body)
    msg_uuid = f"sms-{uuid.uuid4().hex}"
    await exec_sql(
        """
        INSERT INTO public.sms_gateway_messages (
            institute_id, org_id, requested_by_org_id, message_uuid, device_id, direction,
            sender_number, recipient_number, message_body, encoding, segment_count,
            application_source, source_app, priority, status, expires_at
        ) VALUES (
            %s::uuid, %s::uuid, %s::uuid, %s, %s, 'OUTBOUND',
            %s, %s, %s, %s, %s,
            'SHAMIIT Master Console', 'master', %s, 'QUEUED', NOW() + INTERVAL '24 hours'
        );
        """,
        (
            body.org_id,
            body.org_id,
            body.org_id,
            msg_uuid,
            body.device_id,
            body.sender_number,
            recipient,
            body.message_body,
            enc["encoding"],
            enc["segment_count"],
            body.priority.upper(),
        ),
        fetch=False,
    )
    await record_gateway_event(
        institute_id=body.org_id,
        event_type="SMS_SUBMITTED",
        title=f"Master SMS queued to {recipient}",
        description="Queued from SHAMIIT Master Control Plane",
        device_id=body.device_id,
        message_uuid=msg_uuid,
        application_source="master",
    )
    return {"success": True, "message_uuid": msg_uuid, "recipient_number": recipient}


@router.get("/api/master/sms-gateway/webhooks")
async def master_list_sms_webhooks(
    org_id: Optional[str] = None,
    status: Optional[str] = None,
    event_type: Optional[str] = None,
    search: Optional[str] = None,
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    limit: int = Query(25, ge=1, le=500),
    offset: int = Query(0, ge=0),
    user: dict = Depends(require_permission("platform.sms_gateway.tab.webhooks.view", "platform.sms_gateway.read")),
):
    clean_org = None if (not org_id or org_id.lower() == "all") else org_id
    data = await call_sp(
        "fn_identity_admin_list_webhook_outbox",
        "%s::uuid, %s, %s, %s, %s, %s, %s, %s, %s::int, %s::int",
        (clean_org, status, event_type, None, "SMS_", search, sort_by, sort_dir, limit, offset),
    ) or {"items": [], "total": 0}
    return {"success": True, "data": data.get("items") or [], "total": data.get("total", 0)}


@router.post("/api/master/sms-gateway/webhooks/{delivery_id}/replay")
async def master_replay_sms_webhook(
    delivery_id: str,
    user: dict = Depends(require_permission("platform.sms_gateway.crud.update")),
):
    res = await replay_webhook_event(delivery_id)
    if not res.get("found"):
        raise HTTPException(status_code=404, detail="Webhook delivery record not found")
    return {"success": True, "data": res}


# ============================================================================
# 3. INTERNAL FEDERATION HUB APIS (/api/internal/payment-bridge & sms-gateway)
# ============================================================================
@router.post("/api/internal/payment-bridge/intents")
async def internal_upsert_payment_intent(
    body: InternalIntentUpsertRequest,
    x_master_sync_secret: Optional[str] = Header(None, alias="X-Master-Sync-Secret"),
):
    _verify_internal_secret(x_master_sync_secret)
    await ensure_central_org(
        org_id=body.org_id,
        name=body.org_name or f"Org {body.org_id[:8]}",
        org_type="INSTITUTE",
        app_code=body.source_app or "edushamiit_admin",
    )
    row = await exec_one(
        """
        INSERT INTO public.payment_intents (
            id, institute_id, org_id, org_type, student_id, invoice_id, intent_reference,
            base_amount_paise, total_amount_paise, unique_paise, currency, upi_vpa,
            status, expires_at, grace_expires_at, source_app, entity_type, entity_id,
            payer_name, callback_url, metadata
        ) VALUES (
            %s::uuid, %s::uuid, %s::uuid, 'INSTITUTE', %s::uuid, %s::uuid, %s,
            %s, %s, %s, %s, %s,
            %s, COALESCE(%s::timestamptz, NOW() + INTERVAL '30 minutes'),
            COALESCE(%s::timestamptz, NOW() + INTERVAL '60 minutes'),
            %s, %s, %s, %s, %s, %s::jsonb
        )
        ON CONFLICT (id) DO UPDATE SET
            upi_vpa = EXCLUDED.upi_vpa,
            total_amount_paise = EXCLUDED.total_amount_paise,
            callback_url = COALESCE(EXCLUDED.callback_url, payment_intents.callback_url),
            updated_at = NOW()
        RETURNING id::text, intent_reference, status, total_amount_paise;
        """,
        (
            body.intent_id,
            body.org_id,
            body.org_id,
            body.student_id,
            body.invoice_id,
            body.intent_reference,
            body.base_amount_paise,
            body.total_amount_paise,
            body.unique_paise,
            body.currency,
            body.upi_vpa,
            body.status,
            body.expires_at,
            body.grace_expires_at,
            body.source_app,
            body.entity_type,
            body.entity_id,
            body.payer_name,
            body.callback_url,
            json.dumps(body.metadata or {}),
        ),
    )
    return {"success": True, "data": row}


@router.get("/api/internal/payment-bridge/org/{org_id}/status")
async def internal_org_payment_bridge_status(
    org_id: str,
    x_master_sync_secret: Optional[str] = Header(None, alias="X-Master-Sync-Secret"),
):
    _verify_internal_secret(x_master_sync_secret)
    devices = await exec_sql(
        """
        SELECT device_id, device_name, model, is_online, battery_level,
               listener_service_running, notification_access_granted,
               last_heartbeat_at, last_sync_at, status
        FROM public.payment_bridge_devices
        WHERE COALESCE(org_id, institute_id) = %s::uuid
        ORDER BY last_heartbeat_at DESC NULLS LAST;
        """,
        (org_id,),
    )
    apps = await exec_sql(
        """
        SELECT id::text, app_name, package_name, is_enabled, icon_name
        FROM public.payment_bridge_monitored_apps
        WHERE COALESCE(org_id, institute_id) = %s::uuid
        ORDER BY created_at ASC;
        """,
        (org_id,),
    )
    return {
        "success": True,
        "data": {
            "org_id": org_id,
            "connected": any(d.get("is_online") for d in (devices or [])),
            "devices": devices or [],
            "monitored_apps": apps or [],
        },
    }


@router.get("/api/internal/sms-gateway/sims")
async def internal_list_org_sims(
    org_id: str = Query(...),
    include_shared_relay: bool = Query(True),
    x_master_sync_secret: Optional[str] = Header(None, alias="X-Master-Sync-Secret"),
):
    _verify_internal_secret(x_master_sync_secret)
    rows = await exec_sql(
        """
        SELECT sm.id::text, sm.device_id, d.device_name, d.is_online AS device_online,
               d.last_heartbeat_at, d.allow_shared_relay,
               sm.subscription_id, sm.sim_slot_index, sm.carrier_name, sm.display_name,
               sm.phone_number, sm.sim_state, sm.is_active, sm.usage_mode,
               COALESCE(sm.org_id, sm.institute_id)::text AS org_id
        FROM public.sms_gateway_sims sm
        JOIN public.sms_gateway_devices d ON d.device_id = sm.device_id
        LEFT JOIN public.central_organizations org ON org.id = %s::uuid
        WHERE COALESCE(sm.org_id, sm.institute_id) = %s::uuid
           OR (
               %s = TRUE
               AND d.allow_shared_relay = TRUE
               AND d.is_online = TRUE
               AND (COALESCE(d.org_id, d.institute_id) = org.parent_org_id OR COALESCE(d.org_id, d.institute_id) = org.root_partner_id)
           )
        ORDER BY (COALESCE(sm.org_id, sm.institute_id) = %s::uuid) DESC, sm.is_active DESC, sm.sim_slot_index ASC;
        """,
        (org_id, org_id, include_shared_relay, org_id),
    )
    return {"success": True, "data": rows or []}


@router.post("/api/internal/sms-gateway/verify-sim")
async def internal_verify_sim(
    body: InternalVerifySimRequest,
    x_master_sync_secret: Optional[str] = Header(None, alias="X-Master-Sync-Secret"),
):
    _verify_internal_secret(x_master_sync_secret)
    norm_rows = await exec_sql("SELECT public.fn_comm_normalize_phone(%s) AS p;", (body.phone_number,))
    norm_phone = norm_rows[0]["p"] if norm_rows and norm_rows[0].get("p") else body.phone_number.strip()
    digits = "".join(ch for ch in norm_phone if ch.isdigit())[-10:]
    sim = await exec_one(
        """
        SELECT sm.device_id, d.device_name, d.is_online, d.last_heartbeat_at,
               sm.subscription_id, sm.sim_slot_index, sm.carrier_name, sm.phone_number, sm.usage_mode,
               COALESCE(sm.org_id, sm.institute_id)::text AS owner_org_id
        FROM public.sms_gateway_sims sm
        JOIN public.sms_gateway_devices d ON d.device_id = sm.device_id
        LEFT JOIN public.central_organizations org ON org.id = %s::uuid
        WHERE sm.is_active = TRUE
          AND sm.usage_mode <> 'RECEIVE_ONLY'
          AND RIGHT(regexp_replace(COALESCE(sm.phone_number, ''), '\\D', '', 'g'), 10) = %s
          AND (
              COALESCE(sm.org_id, sm.institute_id) = %s::uuid
              OR (
                  %s = TRUE
                  AND d.allow_shared_relay = TRUE
                  AND (COALESCE(d.org_id, d.institute_id) = org.parent_org_id OR COALESCE(d.org_id, d.institute_id) = org.root_partner_id)
              )
          )
        ORDER BY d.is_online DESC, d.last_heartbeat_at DESC NULLS LAST
        LIMIT 1;
        """,
        (body.org_id, digits, body.org_id, body.allow_shared_relay_fallback),
    )
    if not sim:
        return {"success": True, "matched": False, "connected": False}
    hb = sim.get("last_heartbeat_at")
    fresh = bool(sim.get("is_online")) and hb is not None and (datetime.now(timezone.utc) - hb).total_seconds() <= 300
    return {
        "success": True,
        "matched": True,
        "connected": fresh,
        "sim": sim,
    }


@router.post("/api/internal/sms-gateway/dispatch")
async def internal_dispatch_sms(
    body: InternalSmsDispatchRequest,
    x_master_sync_secret: Optional[str] = Header(None, alias="X-Master-Sync-Secret"),
):
    _verify_internal_secret(x_master_sync_secret)
    await ensure_central_org(
        org_id=body.org_id,
        name=body.org_name or f"Org {body.org_id[:8]}",
        org_type="INSTITUTE",
        app_code=body.source_app or "edushamiit_admin",
    )
    recipient = normalize_phone_number(body.recipient_number)
    enc = analyze_sms_encoding(body.message_body)
    msg_uuid = f"sms-{uuid.uuid4().hex}"

    # Determine whether org owns a matching active SIM, or route via parent's shared relay SIM if allowed
    target_owner_org = body.org_id
    target_device_id = None
    if body.sender_number:
        digits = "".join(ch for ch in body.sender_number if ch.isdigit())[-10:]
        if digits:
            sim_row = await exec_one(
                """
                SELECT sm.device_id, COALESCE(sm.org_id, sm.institute_id)::text AS owner_org_id
                FROM public.sms_gateway_sims sm
                JOIN public.sms_gateway_devices d ON d.device_id = sm.device_id
                LEFT JOIN public.central_organizations org ON org.id = %s::uuid
                WHERE sm.is_active = TRUE
                  AND sm.usage_mode <> 'RECEIVE_ONLY'
                  AND RIGHT(regexp_replace(COALESCE(sm.phone_number, ''), '\\D', '', 'g'), 10) = %s
                  AND (
                      COALESCE(sm.org_id, sm.institute_id) = %s::uuid
                      OR (
                          %s = TRUE
                          AND d.allow_shared_relay = TRUE
                          AND (COALESCE(d.org_id, d.institute_id) = org.parent_org_id OR COALESCE(d.org_id, d.institute_id) = org.root_partner_id)
                      )
                  )
                ORDER BY (COALESCE(sm.org_id, sm.institute_id) = %s::uuid) DESC, d.is_online DESC
                LIMIT 1;
                """,
                (body.org_id, digits, body.org_id, body.allow_shared_relay_fallback, body.org_id),
            )
            if sim_row:
                target_owner_org = sim_row["owner_org_id"]
                target_device_id = sim_row["device_id"]

    await exec_sql(
        """
        INSERT INTO public.sms_gateway_messages (
            institute_id, org_id, requested_by_org_id, message_uuid, device_id, direction,
            sender_number, recipient_number, message_body, encoding, segment_count,
            application_source, source_app, reference_id, external_queue_id, callback_url,
            priority, status, expires_at
        ) VALUES (
            %s::uuid, %s::uuid, %s::uuid, %s, %s, 'OUTBOUND',
            %s, %s, %s, %s, %s,
            %s, %s, %s, %s::uuid, %s,
            %s, 'QUEUED', NOW() + INTERVAL '24 hours'
        );
        """,
        (
            target_owner_org,
            target_owner_org,
            body.org_id,
            msg_uuid,
            target_device_id,
            body.sender_number,
            recipient,
            body.message_body,
            enc["encoding"],
            enc["segment_count"],
            body.source_app or "EduSHAMIIT",
            body.source_app or "edushamiit",
            body.reference_id,
            body.external_queue_id,
            body.callback_url,
            body.priority.upper(),
        ),
        fetch=False,
    )
    await record_gateway_event(
        institute_id=target_owner_org,
        event_type="SMS_SUBMITTED",
        title=f"Hub SMS queued to {recipient}",
        description=f"Requested by org {body.org_id}",
        device_id=target_device_id,
        message_uuid=msg_uuid,
        application_source=body.source_app,
    )
    return {
        "success": True,
        "message_uuid": msg_uuid,
        "routed_org_id": target_owner_org,
        "routed_device_id": target_device_id,
    }
