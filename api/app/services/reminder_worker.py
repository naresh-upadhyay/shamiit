"""
Proactive Deduplicated Notification Reminder Scheduler (Master Control Plane)
=============================================================================
Periodically checks for upcoming/overdue actionable items and emits idempotent
deep-linked notifications via `notification_hub` using `dedupe_key` so users
never receive duplicate alerts across worker ticks or replicas.

Covers:
1. Upcoming institute calendar schedules (starting within next 35 minutes)
2. Upcoming platform calendar events (starting within next 35 minutes)
3. Overdue work items (`work_items`)
4. Overdue platform work items (`platform_work_items`)
5. Overdue subscription invoices (`subscription_invoices`)
6. Overdue/due partner invoices (`partner_invoices`)
7. HR policies nearing acknowledgement deadline (`hr_policy_acknowledgements`)
8. Proactive server health / high resource usage / Docker / Redis / 5xx alerts
"""
from __future__ import annotations

import asyncio
import logging
import os
import time
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

from app.services.db_pool import exec_sql
from app.services.notification_hub import (
    emit_company_usecase_notifications,
    emit_notification,
)

logger = logging.getLogger(__name__)

_RESOURCE_BREACH_STREAKS: Dict[str, int] = {}


def _has_active_pytest_process() -> bool:
    if os.path.exists("/tmp/.shamiit_e2e_running") or os.path.exists("/root/shamiit-master/.backend_deploy_active"):
        return True
    try:
        for pid_name in os.listdir("/proc"):
            if not pid_name.isdigit():
                continue
            try:
                with open(f"/proc/{pid_name}/cmdline", "rb") as fh:
                    raw = fh.read()
                if b"pytest" in raw:
                    return True
            except OSError:
                continue
    except OSError:
        pass
    return False


async def _auto_resolve_recovered_sre_keys(keys: List[str]) -> None:
    if not keys:
        return
    try:
        patterns = [f"rem:sre:{k}:%" for k in keys if k]
        if not patterns:
            return
        await exec_sql(
            """
            UPDATE public.notifications
            SET status = 'Resolved',
                is_read = TRUE,
                read_at = COALESCE(read_at, NOW()),
                updated_at = NOW()
            WHERE dedupe_key LIKE ANY(%s::TEXT[])
              AND (COALESCE(is_read, FALSE) = FALSE OR LOWER(COALESCE(status, 'new')) <> 'resolved')
              AND created_at > NOW() - INTERVAL '7 days';
            """,
            (patterns,),
            fetch=False,
        )
    except Exception as exc:
        logger.debug("[ReminderWorker] auto-resolve recovered SRE alerts skipped: %s", exc)


async def _collect_upcoming_schedules() -> int:
    count = 0
    try:
        events = await exec_sql(
            """
            SELECT s.id::TEXT AS id,
                   s.institute_id::TEXT AS institute_id,
                   s.title,
                   s.start_time,
                   s.organizer_id::TEXT AS organizer_id,
                   s.created_by::TEXT AS created_by,
                   COALESCE(
                       ARRAY(
                           SELECT sp.user_id::TEXT
                           FROM public.schedule_participants sp
                           WHERE sp.schedule_id = s.id
                             AND sp.user_id IS NOT NULL
                             AND COALESCE(LOWER(sp.rsvp_status), '') <> 'declined'
                       ),
                       ARRAY[]::TEXT[]
                   ) AS participant_ids
            FROM public.schedules s
            WHERE s.deleted_at IS NULL
              AND COALESCE(LOWER(s.status), '') NOT IN ('cancelled', 'completed', 'done')
              AND s.start_time >= NOW()
              AND s.start_time <= NOW() + make_interval(
                  mins => LEAST(GREATEST(COALESCE(s.reminder_minutes, (s.metadata->>'reminder_minutes')::int, 30), 5), 1440)
              )
            LIMIT 100;
            """
        ) or []
        for ev in events:
            sid = ev.get("id")
            title = (ev.get("title") or "Upcoming Schedule").strip()
            start_dt = ev.get("start_time")
            start_tag = start_dt.strftime("%Y%m%d%H%M") if hasattr(start_dt, "strftime") else str(start_dt)[:16]
            start_label = start_dt.strftime("%H:%M UTC") if hasattr(start_dt, "strftime") else "soon"
            recipients = set(ev.get("participant_ids") or [])
            if ev.get("organizer_id"):
                recipients.add(str(ev["organizer_id"]))
            elif ev.get("created_by"):
                recipients.add(str(ev["created_by"]))
            for uid in recipients:
                if not uid:
                    continue
                nid = await emit_notification(
                    title=f"Starting Soon: {title}",
                    message=f"Your scheduled event '{title}' starts around {start_label}.",
                    notif_type="calendar_schedule",
                    category="Calendar",
                    priority="high",
                    institute_id=ev.get("institute_id"),
                    user_id=uid,
                    reference_id=sid,
                    reference_type="schedule",
                    action_url=f"/admin/calendar?event_id={sid}",
                    portal_scope="admin",
                    dedupe_key=f"rem:sched:{sid}:{uid}:{start_tag}",
                )
                if nid:
                    count += 1
    except Exception as exc:
        logger.debug("[ReminderWorker] schedules sweep skipped: %s", exc)
    return count


async def _collect_upcoming_platform_events() -> int:
    count = 0
    try:
        events = await exec_sql(
            """
            SELECT e.id::TEXT AS id,
                   e.target_institute_id::TEXT AS institute_id,
                   e.title,
                   e.start_at,
                   e.organizer_id::TEXT AS organizer_id,
                   COALESCE(
                       ARRAY(
                           SELECT r.user_id::TEXT
                           FROM public.platform_calendar_rsvps r
                           WHERE r.schedule_id = e.id
                             AND r.user_id IS NOT NULL
                             AND COALESCE(LOWER(r.status), '') <> 'declined'
                       ),
                       ARRAY[]::TEXT[]
                   ) AS participant_ids
            FROM public.platform_calendar_events e
            WHERE e.deleted_at IS NULL
              AND COALESCE(LOWER(e.status), '') NOT IN ('cancelled', 'completed', 'done')
              AND e.start_at >= NOW()
              AND e.start_at <= NOW() + make_interval(
                  mins => LEAST(GREATEST(COALESCE(e.reminder_minutes, 30), 5), 1440)
              )
            LIMIT 100;
            """
        ) or []
        for ev in events:
            eid = ev.get("id")
            title = (ev.get("title") or "Platform Event").strip()
            start_dt = ev.get("start_at")
            start_tag = start_dt.strftime("%Y%m%d%H%M") if hasattr(start_dt, "strftime") else str(start_dt)[:16]
            start_label = start_dt.strftime("%H:%M UTC") if hasattr(start_dt, "strftime") else "soon"
            recipients = set(ev.get("participant_ids") or [])
            if ev.get("organizer_id"):
                recipients.add(str(ev["organizer_id"]))
            for uid in recipients:
                if not uid:
                    continue
                nid = await emit_notification(
                    title=f"Upcoming Platform Event: {title}",
                    message=f"'{title}' begins at {start_label}.",
                    notif_type="calendar_schedule",
                    category="Calendar",
                    priority="high",
                    institute_id=ev.get("institute_id"),
                    user_id=uid,
                    reference_id=eid,
                    reference_type="platform_calendar_event",
                    action_url=f"/platform/calendar?event_id={eid}",
                    portal_scope="platform",
                    dedupe_key=f"rem:pcal:{eid}:{uid}:{start_tag}",
                )
                if nid:
                    count += 1
    except Exception as exc:
        logger.debug("[ReminderWorker] platform calendar sweep skipped: %s", exc)
    return count


async def _collect_overdue_work_items(today_tag: str) -> int:
    count = 0
    try:
        items = await exec_sql(
            """
            SELECT w.id::TEXT AS id,
                   w.institute_id::TEXT AS institute_id,
                   w.title,
                   w.item_number,
                   w.due_date::TEXT AS due_date,
                   ARRAY(
                       SELECT wa.user_id::TEXT
                       FROM public.work_item_assignees wa
                       WHERE wa.work_item_id = w.id
                         AND wa.user_id IS NOT NULL
                   ) AS assignees
            FROM public.work_items w
            WHERE w.deleted_at IS NULL
              AND COALESCE(w.is_archived, FALSE) = FALSE
              AND w.due_date IS NOT NULL
              AND w.due_date < CURRENT_DATE
              AND LOWER(COALESCE(w.status, '')) NOT IN ('done', 'completed', 'closed', 'cancelled', 'resolved', 'archived')
            LIMIT 100;
            """
        ) or []
        for item in items:
            wid = item.get("id")
            code = item.get("item_number") or "Work Item"
            title = (item.get("title") or code).strip()
            due = item.get("due_date") or ""
            for uid in set(item.get("assignees") or []):
                if not uid:
                    continue
                nid = await emit_notification(
                    title=f"Overdue Work: {title}",
                    message=f"{code} passed its due date ({due}) and is still open.",
                    notif_type="work_updated",
                    category="Work",
                    priority="high",
                    institute_id=item.get("institute_id"),
                    user_id=uid,
                    reference_id=wid,
                    reference_type="work_item",
                    action_url=f"/admin/work?item_id={wid}",
                    portal_scope="admin",
                    dedupe_key=f"rem:work:{wid}:{uid}:{today_tag}",
                )
                if nid:
                    count += 1
    except Exception as exc:
        logger.debug("[ReminderWorker] work_items sweep skipped: %s", exc)
    return count


async def _collect_overdue_platform_work(today_tag: str) -> int:
    count = 0
    try:
        items = await exec_sql(
            """
            SELECT p.id::TEXT AS id,
                   p.target_institute_id::TEXT AS institute_id,
                   p.title,
                   p.item_code,
                   p.due_date::DATE::TEXT AS due_date,
                   p.assignee_id::TEXT AS assignee_id,
                   COALESCE(p.assignee_ids::TEXT[], ARRAY[]::TEXT[]) AS assignee_ids
            FROM public.platform_work_items p
            WHERE p.deleted_at IS NULL
              AND p.due_date IS NOT NULL
              AND p.due_date::DATE < CURRENT_DATE
              AND LOWER(COALESCE(p.status, '')) NOT IN ('done', 'completed', 'closed', 'cancelled', 'resolved', 'archived')
            LIMIT 100;
            """
        ) or []
        for item in items:
            wid = item.get("id")
            code = item.get("item_code") or "Task"
            title = (item.get("title") or code).strip()
            due = item.get("due_date") or ""
            recipients = set(item.get("assignee_ids") or [])
            if item.get("assignee_id"):
                recipients.add(str(item["assignee_id"]))
            for uid in recipients:
                if not uid:
                    continue
                nid = await emit_notification(
                    title=f"Overdue Platform Task: {title}",
                    message=f"{code} passed its due date ({due}) and requires attention.",
                    notif_type="work_updated",
                    category="Work",
                    priority="high",
                    institute_id=item.get("institute_id"),
                    user_id=uid,
                    reference_id=wid,
                    reference_type="platform_work_item",
                    action_url=f"/platform/work/board?item_id={wid}",
                    portal_scope="platform",
                    dedupe_key=f"rem:pwork:{wid}:{uid}:{today_tag}",
                )
                if nid:
                    count += 1
    except Exception as exc:
        logger.debug("[ReminderWorker] platform_work_items sweep skipped: %s", exc)
    return count


async def _collect_overdue_subscription_invoices(today_tag: str) -> int:
    count = 0
    try:
        invoices = await exec_sql(
            """
            SELECT inv.id::TEXT AS id,
                   inv.institute_id::TEXT AS institute_id,
                   inv.invoice_number,
                   inv.total_amount,
                   COALESCE(inv.currency, 'INR') AS currency,
                   inv.due_date::DATE::TEXT AS due_date,
                   inst.name AS institute_name
            FROM public.subscription_invoices inv
            LEFT JOIN public.institutes inst ON inst.id = inv.institute_id
            WHERE inv.due_date IS NOT NULL
              AND inv.due_date < NOW()
              AND LOWER(COALESCE(inv.status, '')) IN ('issued', 'pending', 'overdue', 'unpaid')
            LIMIT 80;
            """
        ) or []
        for inv in invoices:
            inv_id = inv.get("id")
            inst_id = inv.get("institute_id")
            inv_no = inv.get("invoice_number") or "Invoice"
            amt = inv.get("total_amount") or 0
            cur = inv.get("currency") or "INR"
            admins = await exec_sql(
                """
                SELECT id::TEXT AS id FROM public.profiles
                WHERE institute_id = %s::UUID
                  AND LOWER(COALESCE(role, '')) IN ('super_admin', 'admin', 'institute_admin', 'director', 'owner', 'accountant')
                LIMIT 10;
                """,
                (inst_id,),
            ) if inst_id else []
            for adm in (admins or []):
                uid = adm.get("id")
                if not uid:
                    continue
                nid = await emit_notification(
                    title=f"Subscription Invoice Overdue: {inv_no}",
                    message=f"Invoice {inv_no} ({cur} {amt}) was due on {inv.get('due_date')}. Please settle payment.",
                    notif_type="fee_overdue",
                    category="Billing",
                    priority="high",
                    institute_id=inst_id,
                    user_id=uid,
                    reference_id=inv_id,
                    reference_type="subscription_invoice",
                    action_url=f"/platform/billing?invoice_id={inv_id}",
                    portal_scope="platform",
                    dedupe_key=f"rem:subinv:{inv_id}:{uid}:{today_tag}",
                )
                if nid:
                    count += 1
    except Exception as exc:
        logger.debug("[ReminderWorker] subscription_invoices sweep skipped: %s", exc)
    return count


async def _collect_hr_policy_deadlines(today_tag: str) -> int:
    count = 0
    try:
        rows = await exec_sql(
            """
            SELECT a.id::TEXT AS ack_id,
                   a.institute_id::TEXT AS institute_id,
                   a.policy_id::TEXT AS policy_id,
                   a.user_id::TEXT AS user_id,
                   a.deadline::TEXT AS deadline,
                   p.title AS policy_title
            FROM public.hr_policy_acknowledgements a
            JOIN public.hr_policies p ON p.id = a.policy_id
            WHERE COALESCE(p.is_deleted, FALSE) = FALSE
              AND LOWER(COALESCE(p.status, '')) = 'published'
              AND LOWER(COALESCE(a.status, 'pending')) = 'pending'
              AND a.user_id IS NOT NULL
              AND a.deadline IS NOT NULL
              AND a.deadline BETWEEN CURRENT_DATE AND (CURRENT_DATE + 1)
            LIMIT 120;
            """
        ) or []
        for row in rows:
            pid = row.get("policy_id")
            uid = row.get("user_id")
            title = (row.get("policy_title") or "HR Policy").strip()
            deadline = row.get("deadline") or ""
            nid = await emit_notification(
                title=f"Policy Acknowledgement Due: {title}",
                message=f"Please review and acknowledge '{title}' before {deadline}.",
                notif_type="hr_acknowledgement",
                category="hr",
                priority="high",
                institute_id=row.get("institute_id"),
                user_id=uid,
                reference_id=pid,
                reference_type="hr_policy",
                action_url=f"/admin/hr/policies?policy_id={pid}",
                portal_scope="admin",
                dedupe_key=f"rem:hrack:{pid}:{uid}:{today_tag}",
            )
            if nid:
                count += 1
    except Exception as exc:
        logger.debug("[ReminderWorker] hr_policy_acknowledgements sweep skipped: %s", exc)
    return count


async def _collect_overdue_partner_invoices(today_tag: str) -> int:
    count = 0
    try:
        rows = await exec_sql(
            """
            SELECT i.id::TEXT AS id,
                   i.invoice_number,
                   i.partner_id::TEXT AS partner_id,
                   i.total_amount,
                   i.currency,
                   i.due_date::TEXT AS due_date,
                   p.company_name AS partner_name
            FROM public.partner_invoices i
            JOIN public.master_partners p ON p.id = i.partner_id
            WHERE p.deleted_at IS NULL
              AND LOWER(COALESCE(i.status, '')) IN ('issued', 'overdue', 'past_due', 'pending')
              AND i.due_date IS NOT NULL
              AND i.due_date <= (CURRENT_DATE + 1)
            LIMIT 80;
            """
        ) or []
        for inv in rows:
            inv_id = inv.get("id")
            inv_no = inv.get("invoice_number") or "Partner Invoice"
            pname = inv.get("partner_name") or "Partner"
            amt = inv.get("total_amount") or 0
            cur = inv.get("currency") or "INR"
            cnt = await emit_company_usecase_notifications(
                topic="billing_and_revenue",
                role_codes=("BILLING_MANAGER", "PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN"),
                permission_keys=("platform.billing.manage", "platform.subscriptions.manage"),
                title=f"Partner Invoice Due: {inv_no}",
                message=f"{pname} invoice {inv_no} ({cur} {amt}) is due on {inv.get('due_date')}.",
                notif_type="billing_overdue",
                category="Billing & Finance",
                priority="high",
                reference_id=inv_id,
                reference_type="partner_invoice",
                action_url=f"/platform/subscriptions?invoice_id={inv_id}",
                institute_id=inv.get("partner_id"),
                dedupe_prefix=f"rem:prtninv:{inv_id}:{today_tag}",
            )
            count += cnt
    except Exception as exc:
        logger.debug("[ReminderWorker] partner_invoices sweep skipped: %s", exc)
    return count


async def evaluate_infra_health_alerts_from_snapshot(
    infra_payload: Dict[str, Any],
    *,
    window_seconds: Optional[int] = None,
    sustained_checks: Optional[int] = None,
) -> int:
    """
    Evaluate host CPU/RAM/Disk, Docker container health/memory, Redis connectivity,
    HTTP 5xx rate spikes, and DB infra_alerts, dispatching deduplicated alerts
    to company users subscribed to or responsible for `server_health_alerts`.
    """
    data = infra_payload.get("data") if isinstance(infra_payload.get("data"), dict) else infra_payload
    if not isinstance(data, dict):
        return 0

    eff_window = max(
        60,
        int(window_seconds if window_seconds is not None else os.getenv("INFRA_ALERT_COOLDOWN_SECONDS", "3600")),
    )
    eff_sustained = max(
        1,
        int(sustained_checks if sustained_checks is not None else os.getenv("INFRA_ALERT_SUSTAINED_CHECKS", "2")),
    )

    cpu_thr = float(os.getenv("INFRA_ALERT_CPU_PCT", "85"))
    mem_thr = float(os.getenv("INFRA_ALERT_MEM_PCT", "85"))
    disk_thr = float(os.getenv("INFRA_ALERT_DISK_PCT", "85"))
    c_mem_thr = float(os.getenv("INFRA_ALERT_CONTAINER_MEM_PCT", "85"))
    err_rate_thr = float(os.getenv("INFRA_ALERT_5XX_PCT", "5.0"))

    bucket = int(time.time() // eff_window)
    gauges = data.get("gauges") or {}
    metrics = data.get("metrics") or {}
    redis_health = data.get("redis_health") or {}
    containers = data.get("containers") or []
    alerts = data.get("alerts") or []

    findings: List[Dict[str, Any]] = []
    recovered_keys: List[str] = []
    cpu_pct = float(gauges.get("cpu") or 0.0)
    mem_pct = float(gauges.get("memory") or 0.0)
    disk_pct = float(gauges.get("disk") or 0.0)

    def _track_sustained(key: str, val: float, thr: float) -> bool:
        if val >= thr:
            _RESOURCE_BREACH_STREAKS[key] = _RESOURCE_BREACH_STREAKS.get(key, 0) + 1
            return _RESOURCE_BREACH_STREAKS[key] >= eff_sustained
        if val < max(0.0, thr - 5.0) and key in _RESOURCE_BREACH_STREAKS:
            _RESOURCE_BREACH_STREAKS.pop(key, None)
            recovered_keys.append(key)
        return False

    if _track_sustained("host-cpu", cpu_pct, cpu_thr):
        findings.append({
            "key": "host-cpu",
            "title": f"High Server CPU Usage: {cpu_pct:.1f}%",
            "message": f"Host CPU utilization sustained at {cpu_pct:.1f}% (threshold {cpu_thr:.0f}%). Inspect running workloads on Infra Monitor.",
            "priority": "critical" if cpu_pct >= 95.0 else "high",
            "meta": {"metric": "cpu", "value": cpu_pct, "threshold": cpu_thr},
        })
    if _track_sustained("host-memory", mem_pct, mem_thr):
        findings.append({
            "key": "host-memory",
            "title": f"High Server Memory Usage: {mem_pct:.1f}%",
            "message": f"Cluster RAM utilization sustained at {mem_pct:.1f}% (threshold {mem_thr:.0f}%). Review heavy containers on Infra Monitor.",
            "priority": "critical" if mem_pct >= 95.0 else "high",
            "meta": {"metric": "memory", "value": mem_pct, "threshold": mem_thr},
        })
    if _track_sustained("host-disk", disk_pct, disk_thr):
        findings.append({
            "key": "host-disk",
            "title": f"High Server Disk Usage: {disk_pct:.1f}%",
            "message": f"Root filesystem storage sustained at {disk_pct:.1f}% (threshold {disk_thr:.0f}%). Clean old logs/artifacts or expand disk.",
            "priority": "critical" if disk_pct >= 92.0 else "high",
            "meta": {"metric": "disk", "value": disk_pct, "threshold": disk_thr},
        })

    if redis_health and not redis_health.get("connected", True):
        findings.append({
            "key": "redis-down",
            "title": "Critical: Redis Cache & Broker Unreachable",
            "message": "Master Redis service did not respond to health probe. Session/rate-limit fallback is active.",
            "priority": "critical",
            "meta": {"service": "redis"},
        })

    req_24h = int(metrics.get("requests_24h") or 0)
    err_rate = float(metrics.get("error_rate_pct") or 0.0)
    if req_24h >= 50 and err_rate >= err_rate_thr:
        findings.append({
            "key": "http-5xx",
            "title": f"Elevated API 5xx Error Rate: {err_rate:.2f}%",
            "message": f"{metrics.get('err_5xx_24h', 0)} 5xx responses recorded over {req_24h} requests in the last 24h.",
            "priority": "critical" if err_rate >= 10.0 else "high",
            "meta": {"metric": "error_rate_pct", "value": err_rate, "requests_24h": req_24h},
        })

    for c in containers:
        if not isinstance(c, dict):
            continue
        cname = str(c.get("name") or "container")
        chealth = str(c.get("health") or "healthy").lower()
        cmem = float(c.get("memory_pct") or 0.0)
        if chealth in ("critical", "warning"):
            findings.append({
                "key": f"container-{cname}",
                "title": f"Container Alert ({chealth.upper()}): {cname}",
                "message": f"Container {cname} state={c.get('state')} ({c.get('status_text') or chealth}).",
                "priority": "critical" if chealth == "critical" else "high",
                "meta": {"container": cname, "health": chealth, "state": c.get("state")},
            })
        elif cmem >= c_mem_thr:
            c_key = f"container-mem-{cname}"
            if _track_sustained(c_key, cmem, c_mem_thr):
                findings.append({
                    "key": c_key,
                    "title": f"High Container Memory ({cmem:.1f}%): {cname}",
                    "message": f"Container {cname} has sustained {cmem:.1f}% of allocated memory ({c.get('memory_mb', 0)} MB).",
                    "priority": "critical" if cmem >= 95.0 else "high",
                    "meta": {"container": cname, "memory_pct": cmem},
                })
        else:
            c_key = f"container-mem-{cname}"
            if cmem < max(0.0, c_mem_thr - 5.0) and c_key in _RESOURCE_BREACH_STREAKS:
                _RESOURCE_BREACH_STREAKS.pop(c_key, None)
                recovered_keys.append(c_key)

    if recovered_keys:
        await _auto_resolve_recovered_sre_keys(recovered_keys)

    for db_alert in alerts:
        if not isinstance(db_alert, dict) or db_alert.get("source") != "database":
            continue
        sev = str(db_alert.get("severity") or "").lower()
        if sev in ("critical", "high", "warning"):
            aid = str(db_alert.get("id") or db_alert.get("title") or "alert")
            findings.append({
                "key": f"dbalert-{aid[:36]}",
                "title": str(db_alert.get("title") or "Infrastructure Alert"),
                "message": f"Active cluster alert ({sev.upper()}) for {db_alert.get('institute') or 'Platform Cluster'}.",
                "priority": "critical" if sev == "critical" else "high",
                "ref_id": str(db_alert.get("id")) if db_alert.get("acknowledgable") else None,
                "meta": {"db_alert_id": db_alert.get("id"), "severity": sev},
            })

    sent = 0
    for f in findings[:12]:
        cnt = await emit_company_usecase_notifications(
            topic="server_health_alerts",
            role_codes=("TECHNICAL_ADMIN", "PLATFORM_SUPER_ADMIN", "PLATFORM_OWNER"),
            permission_keys=("platform.infra.read", "platform.data.read"),
            title=f["title"],
            message=f["message"],
            notif_type="server_health",
            category="Infrastructure",
            priority=f["priority"],
            reference_id=f.get("ref_id"),
            reference_type="infra_alert",
            action_url="/platform/infra",
            metadata=f.get("meta") or {},
            dedupe_prefix=f"rem:sre:{f['key']}:{bucket}",
        )
        sent += cnt
    return sent


async def _collect_server_health_alerts() -> int:
    if os.environ.get("TESTING") == "1" or _has_active_pytest_process():
        return 0
    try:
        from app.platform.infra_telemetry import build_infra_payload
        payload = await build_infra_payload(force_refresh=False)
        return await evaluate_infra_health_alerts_from_snapshot(payload)
    except Exception as exc:
        logger.debug("[ReminderWorker] server_health sweep skipped: %s", exc)
        return 0


async def run_reminder_cycle_once() -> Dict[str, int]:
    """Run one deduplicated pass across all reminder sources and return emitted counts."""
    today_tag = datetime.now(timezone.utc).strftime("%Y%m%d")
    results: Dict[str, int] = {
        "calendar": await _collect_upcoming_schedules(),
        "platform_calendar": await _collect_upcoming_platform_events(),
        "work_overdue": await _collect_overdue_work_items(today_tag),
        "platform_work_overdue": await _collect_overdue_platform_work(today_tag),
        "subscription_invoices": await _collect_overdue_subscription_invoices(today_tag),
        "partner_invoices": await _collect_overdue_partner_invoices(today_tag),
        "hr_policies": await _collect_hr_policy_deadlines(today_tag),
        "server_health": await _collect_server_health_alerts(),
    }
    total = sum(results.values())
    if total > 0:
        logger.info("[ReminderWorker] Dispatched %s proactive reminders: %s", total, results)
    return results


async def start_reminder_worker(interval_seconds: int = 120) -> None:
    from app.services.db_pool import try_acquire_worker_leader
    if not try_acquire_worker_leader("shamiit_reminder_worker"):
        return

    async def _loop() -> None:
        await asyncio.sleep(90)
        while True:
            try:
                await run_reminder_cycle_once()
            except Exception as exc:
                logger.warning("[ReminderWorker] Tick failed: %s", exc)
            await asyncio.sleep(max(30, int(interval_seconds or 120)))

    asyncio.create_task(_loop())
