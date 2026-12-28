"""
Partner Activation Transactional Outbox & Retry Worker
=====================================================
Ensures post-payment / post-loan partner activation tasks (`welcome_invite`,
`central_identity_sync`, `federated_edge_sync`) never silently fail: every task
is persisted via stored procedures, executed immediately, and retried with
exponential backoff on transient errors. Persistent dead-letter failures raise
an operator notification in Platform Ops.
"""
from __future__ import annotations

import asyncio
import json
import logging
from typing import Any, Dict, Optional

from app.config import settings
from app.services.db_pool import call_sp

logger = logging.getLogger(__name__)

_PROV_WORKER_TASK: Optional[asyncio.Task] = None


async def execute_provisioning_task(task_type: str, partner_id: str, payload: Dict[str, Any]) -> None:
    """Execute one idempotent post-activation provisioning step."""
    email = str(payload.get("email") or "").strip().lower()
    phone = str(payload.get("phone") or "").strip()
    owner_name = str(payload.get("owner_name") or "Partner").strip()
    company_name = str(payload.get("company_name") or "EduSHAMIIT Partner").strip()
    partner_code = str(payload.get("partner_code") or partner_id[:8]).strip()
    app_code = str(payload.get("application_code") or "").strip()
    activate_url = str(payload.get("activate_url") or "").strip()

    if task_type == "welcome_invite":
        if not email or "@" not in email or not activate_url:
            return
        # Strictly atomic at-most-once guard: prevents any retry / concurrent activation from sending duplicate welcome emails
        claimed = bool(
            await call_sp("fn_partner_claim_welcome_email_send", "%s::UUID", (partner_id,))
        )
        if not claimed:
            logger.info("[partner_provisioning] welcome_invite already claimed/sent for partner %s; skipping.", partner_id)
            return
        from app.routers.partner_onboarding import _notify_applicant
        try:
            channels = await _notify_applicant(
                email=email,
                phone=phone or None,
                subject=f"Partner Account Activated — {company_name}",
                message=f"Congratulations! Your EduSHAMIIT Partner Account is now ACTIVE. Activate your Partner Portal login here: {activate_url}",
                app_code=app_code,
            )
        except Exception:
            await call_sp("fn_partner_release_welcome_email_claim", "%s::UUID", (partner_id,))
            raise
        if channels.get("email") or channels.get("email_timed_out") or channels.get("whatsapp"):
            return
        # Only release claim for clean retry if SMTP was definitely NOT dispatched (e.g. local misconfig / refused immediately)
        await call_sp("fn_partner_release_welcome_email_claim", "%s::UUID", (partner_id,))
        raise RuntimeError("Neither email nor WhatsApp dispatch succeeded for partner activation invite")

    if task_type == "central_identity_sync":
        from app.services.central_identity_service import (
            ensure_central_identity_membership,
            ensure_central_org,
        )
        await ensure_central_org(
            org_id=partner_id,
            name=company_name,
            code=partner_code,
            org_type="PARTNER",
            app_code="edushamiit_partners",
            parent_org_id=settings.SHAMIIT_HQ_INSTITUTE_ID,
            root_partner_id=partner_id,
            status="active",
            primary_domain="",
            owner_email=email,
            owner_name=owner_name,
        )
        if email and "@" in email:
            await ensure_central_identity_membership(
                email=email,
                org_id=partner_id,
                role_code="platform_owner",
                portal_scope="partner",
                app_code="edushamiit_partners",
                full_name=owner_name,
                phone=phone,
                source_stack="master",
                is_primary=True,
            )
        return

    if task_type == "federated_edge_sync":
        from app.platform.institutes import _sync_partner_owner_and_federated_edge
        await _sync_partner_owner_and_federated_edge(
            institute_id=partner_id,
            old_owner_email=email,
            new_owner_email=email,
            owner_name=owner_name,
            owner_password=None,
            company_name=company_name,
            custom_domain="",
            branding={"application_code": app_code},
        )
        return

    raise ValueError(f"Unknown partner provisioning task_type: {task_type}")


async def enqueue_and_run_partner_provisioning(
    *,
    partner_id: str,
    application_id: Optional[str],
    tasks: Dict[str, Dict[str, Any]],
) -> Dict[str, str]:
    """Persist all provisioning steps in the DB outbox via SP and execute immediately."""
    results: Dict[str, str] = {}
    for task_type, payload in tasks.items():
        task_id = await call_sp(
            "fn_partner_provisioning_enqueue",
            "%s::UUID, %s::UUID, %s, %s::JSONB",
            (partner_id, application_id, task_type, json.dumps(payload)),
        )
        curr_status = str(
            await call_sp(
                "fn_partner_provisioning_get_status",
                "%s::UUID, %s",
                (partner_id, task_type),
            )
            or ""
        ).lower()
        if curr_status == "completed":
            results[task_type] = "completed"
            continue
        try:
            await execute_provisioning_task(task_type, partner_id, payload)
            if task_id:
                await call_sp(
                    "fn_partner_provisioning_complete",
                    "%s::UUID, %s::BOOLEAN, %s",
                    (str(task_id), True, ""),
                )
            results[task_type] = "completed"
        except Exception as exc:
            err_msg = str(exc)[:500]
            logger.warning("[partner_provisioning] Deferred retry queued for %s (%s): %s", task_type, partner_id, err_msg)
            if task_id:
                res = await call_sp(
                    "fn_partner_provisioning_complete",
                    "%s::UUID, %s::BOOLEAN, %s",
                    (str(task_id), False, err_msg),
                ) or {}
                results[task_type] = str(res.get("status") or "failed")
            else:
                results[task_type] = "failed"
    return results


async def process_partner_provisioning_outbox_batch(limit: int = 20) -> int:
    """Claim due provisioning tasks via SP and retry them cleanly."""
    rows = await call_sp("fn_partner_provisioning_claim_due", "%s::INTEGER", (limit,)) or []
    if not isinstance(rows, list):
        return 0
    processed = 0
    for row in rows:
        processed += 1
        task_id = str(row.get("id") or "")
        task_type = str(row.get("task_type") or "")
        partner_id = str(row.get("partner_id") or "")
        payload = row.get("payload") if isinstance(row.get("payload"), dict) else {}
        try:
            await execute_provisioning_task(task_type, partner_id, payload)
            await call_sp("fn_partner_provisioning_complete", "%s::UUID, %s::BOOLEAN, %s", (task_id, True, ""))
        except Exception as exc:
            err_msg = str(exc)[:500]
            comp = await call_sp(
                "fn_partner_provisioning_complete",
                "%s::UUID, %s::BOOLEAN, %s",
                (task_id, False, err_msg),
            ) or {}
            if comp.get("status") == "dead_letter":
                try:
                    from app.services.notification_hub import emit_company_usecase_notifications
                    await emit_company_usecase_notifications(
                        topic="partner_lifecycle_approvals",
                        role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN"),
                        permission_keys=("partner.activate",),
                        title=f"Partner Provisioning Requires Attention ({task_type})",
                        message=f"Provisioning step '{task_type}' for partner {partner_id[:8]} entered dead-letter after retries: {err_msg}",
                        notif_type="partner_provisioning_alert",
                        category="Partners",
                        priority="high",
                        reference_id=partner_id,
                        reference_type="partner",
                        action_url=f"/platform/institutes/{partner_id}",
                        institute_id=partner_id,
                    )
                except Exception:
                    pass
    return processed


async def _partner_provisioning_loop() -> None:
    while True:
        try:
            await process_partner_provisioning_outbox_batch(limit=20)
        except asyncio.CancelledError:
            break
        except Exception as exc:
            logger.debug("[partner_provisioning_worker] batch loop error: %s", exc)
        await asyncio.sleep(45)


async def start_partner_provisioning_worker() -> None:
    global _PROV_WORKER_TASK
    if _PROV_WORKER_TASK is None or _PROV_WORKER_TASK.done():
        _PROV_WORKER_TASK = asyncio.create_task(_partner_provisioning_loop())
