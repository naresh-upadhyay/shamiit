"""
Public Announcement Email Broadcast & Subscriber Confirmation Service
=====================================================================
Dispatches branded HTML announcement notifications to active public subscribers
with idempotent per-recipient tracking in `announcement_email_deliveries` and
one-click unsubscribe tokens.
"""

from __future__ import annotations

import asyncio
import html as htmllib
import logging
import os
import re
from typing import Any, Dict, List, Optional

from app.services.db_pool import call_sp
from app.services.email_service import EmailService, smtp_scope_ctx

logger = logging.getLogger(__name__)

_CATEGORY_LABELS: Dict[str, str] = {
    "company_news": "Company News",
    "product_launches": "Product Launches",
    "product_launch": "Product Launches",
    "product_updates": "Product Updates",
    "company_update": "Company Updates",
    "company_updates": "Company Updates",
    "partnerships": "Partnerships & Collaborations",
    "partnership": "Partnerships & Collaborations",
    "events": "Events & Webinars",
    "event": "Events & Webinars",
    "awards": "Awards & Achievements",
    "careers": "Careers & Recruitment",
    "press_releases": "Press Releases",
    "important_notices": "Important Notices",
    "important_notice": "Important Notices",
    "technology": "Technology & Innovation",
    "platform_update": "Platform Update",
    "maintenance": "Scheduled Maintenance",
    "security_advisory": "Security Advisory",
    "billing_notice": "Billing & Invoicing",
}

_DIVISION_LABELS: Dict[str, str] = {
    "corporate": "SHAMIIT Corporate",
    "edushamiit": "EduSHAMIIT Cloud ERP",
    "apna_school": "Apna School",
    "meri_gym": "Meri Gym",
    "apni_coaching": "Apni Coaching",
    "kisan_mitra": "Kisan Mitra AI",
    "offcampuscareer": "Offcampuscareer",
    "parth_ai": "Parth AI (R&D)",
    "shamiit_games": "SHAMIIT Games",
    "custom_ai": "Custom Software & AI",
}


def resolve_public_website_base_url(site_origin: Optional[str] = None) -> str:
    """Resolve the active public site base URL dynamically without hardcoded tenant locks."""
    if site_origin and str(site_origin).strip().startswith(("http://", "https://")):
        return str(site_origin).strip().rstrip("/")
    try:
        from app.middleware.auth import get_central_login_base_url
        base = get_central_login_base_url()
        if base and base.startswith(("http://", "https://")):
            return base.rstrip("/")
    except Exception:
        pass
    for env_key in ("CENTRAL_LOGIN_URL", "MASTER_CONTROL_PLANE_URL", "SITE_URL", "PUBLIC_URL"):
        v = (os.environ.get(env_key) or "").strip().rstrip("/")
        if v.startswith(("http://", "https://")):
            return v
    return "https://shamiit.com"


def _format_body_html(raw_body: str) -> str:
    escaped = htmllib.escape(raw_body or "")
    paragraphs = [p.strip() for p in re.split(r"\n\s*\n", escaped) if p.strip()]
    if not paragraphs:
        return ""
    return "".join(f"<p style='margin:0 0 14px;line-height:1.65;color:#334155;font-size:15px;'>{p.replace(chr(10), '<br/>')}</p>" for p in paragraphs)


def _render_announcement_email_html(
    ann: Dict[str, Any],
    *,
    subscriber_name: str,
    unsubscribe_url: str,
    article_url: str,
    site_base: str,
) -> str:
    cat_key = str(ann.get("category") or "company_update").strip().lower()
    cat_label = htmllib.escape(_CATEGORY_LABELS.get(cat_key, cat_key.replace("_", " ").title()))
    title = htmllib.escape(str(ann.get("title") or "SHAMIIT Public Announcement"))
    summary = htmllib.escape(str(ann.get("summary") or ""))
    body_html = _format_body_html(str(ann.get("body") or ""))
    cta_label = htmllib.escape(str(ann.get("cta_label") or "Read Full Announcement"))
    cover_url = str(ann.get("cover_image_url") or "").strip()
    if cover_url and not cover_url.startswith(("http://", "https://")):
        cover_url = f"{site_base}/{cover_url.lstrip('/')}"
    raw_divs = ann.get("division_tags") or ["corporate"]
    if isinstance(raw_divs, str):
        raw_divs = [raw_divs]
    div_badges = " ".join(
        f"<span style='display:inline-block;margin:2px 4px 2px 0;padding:3px 9px;border-radius:99px;"
        f"background:#e0f2fe;color:#0369a1;font-size:11px;font-weight:700;'>"
        f"{htmllib.escape(_DIVISION_LABELS.get(str(d).lower(), str(d).replace('_', ' ').title()))}</span>"
        for d in raw_divs
        if str(d).strip()
    )
    video_block = ""
    raw_vid = str(ann.get("video_url") or "").strip()
    if raw_vid:
        full_vid = raw_vid if raw_vid.startswith(("http://", "https://")) else f"{site_base}/{raw_vid.lstrip('/')}"
        video_block = (
            f"<div style='margin:14px 0;padding:12px 14px;border-radius:10px;background:#f1f5f9;border:1px solid #cbd5e1;'>"
            f"<strong>Video Presentation:</strong> <a href='{htmllib.escape(full_vid, quote=True)}' style='color:#4f46e5;'>Watch Announcement Video &rarr;</a>"
            f"</div>"
        )
    greeting = f"Hello {htmllib.escape(subscriber_name)}," if subscriber_name.strip() else "Hello,"
    img_block = (
        f"<div style='margin:18px 0;border-radius:12px;overflow:hidden;'>"
        f"<img src='{htmllib.escape(cover_url, quote=True)}' alt='{title}' style='width:100%;max-height:240px;object-fit:cover;display:block;'/></div>"
        if cover_url
        else ""
    )
    ext_cta = ""
    raw_cta_url = str(ann.get("cta_url") or "").strip()
    if raw_cta_url:
        full_ext = raw_cta_url if raw_cta_url.startswith(("http://", "https://")) else f"{site_base}/{raw_cta_url.lstrip('/')}"
        ext_cta = (
            f"<a href='{htmllib.escape(full_ext, quote=True)}' "
            f"style='display:inline-block;margin-left:10px;padding:12px 22px;border-radius:10px;"
            f"border:1px solid #cbd5e1;color:#1e293b;text-decoration:none;font-weight:700;font-size:14px;'>"
            f"{cta_label}</a>"
        )

    return f"""
<!DOCTYPE html>
<html>
<body style="margin:0;padding:0;background:#f4f3ff;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="padding:28px 14px;">
    <tr>
      <td align="center">
        <table role="presentation" width="620" cellspacing="0" cellpadding="0" style="max-width:620px;width:100%;background:#ffffff;border-radius:18px;overflow:hidden;border:1px solid #e2e8f0;">
          <tr>
            <td style="background:linear-gradient(135deg,#07091b 0%,#211157 55%,#4f46e5 100%);padding:26px 30px;color:#ffffff;">
              <div style="font-size:12px;font-weight:700;letter-spacing:1.2px;text-transform:uppercase;color:#38bdf8;margin-bottom:8px;">SHAMIIT PUBLIC ANNOUNCEMENT · {cat_label}</div>
              <h1 style="margin:0;font-size:22px;line-height:1.3;color:#ffffff;">{title}</h1>
            </td>
          </tr>
          <tr>
            <td style="padding:28px 30px;">
              <p style="margin:0 0 12px;font-size:15px;color:#0f172a;font-weight:600;">{greeting}</p>
              {f"<div style='margin:0 0 12px;'>{div_badges}</div>" if div_badges else ""}
              {f"<p style='margin:0 0 16px;font-size:15px;color:#475569;font-weight:500;'>{summary}</p>" if summary else ""}
              {img_block}
              {video_block}
              {body_html}
              <div style="margin:26px 0 10px;">
                <a href="{htmllib.escape(article_url, quote=True)}" style="display:inline-block;padding:12px 24px;border-radius:10px;background:linear-gradient(90deg,#6d28d9,#0284c7);color:#ffffff;text-decoration:none;font-weight:700;font-size:14px;">View on SHAMIIT Newsroom &rarr;</a>
                {ext_cta}
              </div>
            </td>
          </tr>
          <tr>
            <td style="padding:18px 30px;background:#f8fafc;border-top:1px solid #e2e8f0;font-size:12px;color:#64748b;line-height:1.6;">
              <div>Sent by <strong>Shami Innovation and Technologies LLP (SHAMIIT)</strong>.</div>
              <div>You are receiving this email because you subscribed to SHAMIIT public announcements.</div>
              <div style="margin-top:6px;">
                <a href="{htmllib.escape(article_url, quote=True)}" style="color:#4f46e5;">All Announcements</a> &nbsp;·&nbsp;
                <a href="{htmllib.escape(unsubscribe_url, quote=True)}" style="color:#64748b;">Unsubscribe instantly</a>
              </div>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>
""".strip()


async def dispatch_public_announcement_emails(
    announcement_id: str,
    *,
    force_resend: bool = False,
    site_origin: Optional[str] = None,
) -> Dict[str, Any]:
    """
    Send a published public announcement to all eligible subscribed users,
    deduplicating via `announcement_email_deliveries`.
    """
    bundle = await call_sp(
        "fn_platform_get_announcement_delivery_recipients",
        "%s::UUID, %s::BOOLEAN",
        (announcement_id, bool(force_resend)),
    )
    if not isinstance(bundle, dict) or not bundle.get("found"):
        return {"found": False, "sent": 0, "failed": 0, "total_targets": 0}

    ann = bundle.get("announcement") or {}
    if not ann.get("is_public"):
        return {"found": True, "skipped": "not_public", "sent": 0, "failed": 0, "total_targets": 0}
    status_l = str(ann.get("status") or "").lower()
    if status_l not in ("published", "scheduled"):
        return {"found": True, "skipped": f"status_{status_l}", "sent": 0, "failed": 0, "total_targets": 0}

    recipients: List[Dict[str, Any]] = list(bundle.get("recipients") or [])
    if not recipients:
        return {"found": True, "announcement_id": announcement_id, "total_targets": 0, "sent": 0, "failed": 0}

    site_base = resolve_public_website_base_url(site_origin)
    slug = str(ann.get("slug") or ann.get("id") or announcement_id).strip()
    article_url = f"{site_base}/announcements/{slug}"
    subject = f"[SHAMIIT Announcement] {ann.get('title') or 'New Official Update'}"

    svc = EmailService()
    sent = 0
    failed = 0

    tok = smtp_scope_ctx.set(None)
    try:
        for r in recipients:
            to_email = str(r.get("email") or "").strip()
            sub_id = str(r.get("subscriber_id") or "").strip()
            unsub_tok = str(r.get("unsubscribe_token") or "").strip()
            if not to_email or not sub_id:
                continue
            unsub_url = f"{site_base}/api/public/website/announcements/unsubscribe?token={unsub_tok}"
            html_body = _render_announcement_email_html(
                ann,
                subscriber_name=str(r.get("full_name") or ""),
                unsubscribe_url=unsub_url,
                article_url=article_url,
                site_base=site_base,
            )
            ok = False
            err_msg: Optional[str] = None
            try:
                ok = await asyncio.to_thread(svc.send_email, to_email, subject, html_body)
                if not ok:
                    err_msg = "SMTP delivery failed or SMTP credentials not configured"
            except Exception as exc:
                ok = False
                err_msg = str(exc)[:300]

            await call_sp(
                "fn_platform_record_announcement_delivery",
                "%s::UUID, %s::UUID, %s, %s, %s",
                (announcement_id, sub_id, to_email, "sent" if ok else "failed", err_msg),
            )
            if ok:
                sent += 1
            else:
                failed += 1
    finally:
        smtp_scope_ctx.reset(tok)

    logger.info(
        "[AnnouncementBroadcast] ann=%s targets=%s sent=%s failed=%s",
        announcement_id,
        len(recipients),
        sent,
        failed,
    )
    return {
        "found": True,
        "announcement_id": announcement_id,
        "total_targets": len(recipients),
        "sent": sent,
        "failed": failed,
    }


async def send_subscriber_welcome_email(
    sub_data: Dict[str, Any],
    *,
    site_origin: Optional[str] = None,
) -> bool:
    """Send confirmation email when a visitor subscribes to public announcements."""
    to_email = str(sub_data.get("email") or "").strip()
    if not to_email:
        return False
    site_base = resolve_public_website_base_url(site_origin)
    unsub_tok = str(sub_data.get("unsubscribe_token") or "").strip()
    unsub_url = f"{site_base}/api/public/website/announcements/unsubscribe?token={unsub_tok}"
    newsroom_url = f"{site_base}/announcements"
    name = htmllib.escape(str(sub_data.get("full_name") or "").strip())
    greeting = f"Hello {name}," if name else "Hello,"
    html_body = f"""
<!DOCTYPE html>
<html>
<body style="margin:0;padding:0;background:#f4f3ff;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="padding:28px 14px;">
    <tr><td align="center">
      <table role="presentation" width="580" cellspacing="0" cellpadding="0" style="max-width:580px;width:100%;background:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #e2e8f0;">
        <tr><td style="background:linear-gradient(135deg,#07091b,#4f46e5);padding:24px 28px;color:#ffffff;">
          <div style="font-size:11px;font-weight:700;letter-spacing:1.1px;color:#38bdf8;text-transform:uppercase;">SHAMIIT NEWSROOM SUBSCRIPTION</div>
          <h2 style="margin:6px 0 0;font-size:20px;color:#ffffff;">You're Subscribed to Public Announcements</h2>
        </td></tr>
        <tr><td style="padding:24px 28px;color:#334155;font-size:15px;line-height:1.6;">
          <p style="margin:0 0 12px;color:#0f172a;font-weight:600;">{greeting}</p>
          <p style="margin:0 0 18px;">Thank you for subscribing to official updates from <strong>SHAMIIT</strong>. You will receive email alerts whenever new product launches, partnerships, events, and important notices are published.</p>
          <a href="{htmllib.escape(newsroom_url, quote=True)}" style="display:inline-block;padding:11px 22px;border-radius:10px;background:linear-gradient(90deg,#6d28d9,#0284c7);color:#ffffff;text-decoration:none;font-weight:700;font-size:14px;">Browse Public Announcements &rarr;</a>
        </td></tr>
        <tr><td style="padding:16px 28px;background:#f8fafc;border-top:1px solid #e2e8f0;font-size:12px;color:#64748b;">
          Unsubscribe anytime: <a href="{htmllib.escape(unsub_url, quote=True)}" style="color:#4f46e5;">Click here to opt out</a>.
        </td></tr>
      </table>
    </td></tr>
  </table>
</body>
</html>
""".strip()
    svc = EmailService()
    tok = smtp_scope_ctx.set(None)
    try:
        return await asyncio.to_thread(
            svc.send_email,
            to_email,
            "Subscribed to SHAMIIT Public Announcements",
            html_body,
        )
    except Exception:
        return False
    finally:
        smtp_scope_ctx.reset(tok)


async def send_subscriber_verification_email(
    sub_data: Dict[str, Any],
    *,
    site_origin: Optional[str] = None,
) -> bool:
    """Send double opt-in email verification link to confirm corporate announcement alerts."""
    to_email = str(sub_data.get("email") or "").strip()
    ver_tok = str(sub_data.get("verification_token") or "").strip()
    if not to_email or not ver_tok:
        return False
    site_base = resolve_public_website_base_url(site_origin)
    verify_url = f"{site_base}/api/public/website/announcements/verify-subscription?token={ver_tok}"
    unsub_tok = str(sub_data.get("unsubscribe_token") or "").strip()
    unsub_url = f"{site_base}/api/public/website/announcements/unsubscribe?token={unsub_tok}"
    name = htmllib.escape(str(sub_data.get("full_name") or "").strip())
    greeting = f"Hello {name}," if name else "Hello,"
    html_body = f"""
<!DOCTYPE html>
<html>
<body style="margin:0;padding:0;background:#f4f3ff;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="padding:28px 14px;">
    <tr><td align="center">
      <table role="presentation" width="580" cellspacing="0" cellpadding="0" style="max-width:580px;width:100%;background:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #e2e8f0;">
        <tr><td style="background:linear-gradient(135deg,#07091b,#4f46e5);padding:24px 28px;color:#ffffff;">
          <div style="font-size:11px;font-weight:700;letter-spacing:1.1px;color:#38bdf8;text-transform:uppercase;">SHAMIIT ANNOUNCEMENTS · VERIFY EMAIL</div>
          <h2 style="margin:6px 0 0;font-size:20px;color:#ffffff;">Confirm Your SHAMIIT Announcement Subscription</h2>
        </td></tr>
        <tr><td style="padding:24px 28px;color:#334155;font-size:15px;line-height:1.6;">
          <p style="margin:0 0 12px;color:#0f172a;font-weight:600;">{greeting}</p>
          <p style="margin:0 0 18px;">Please verify your email address to start receiving official <strong>SHAMIIT</strong> corporate news, product launches (EduSHAMIIT, Apna School, Kisan Mitra AI &amp; more), partnerships, and event notifications.</p>
          <a href="{htmllib.escape(verify_url, quote=True)}" style="display:inline-block;padding:12px 24px;border-radius:10px;background:linear-gradient(90deg,#6d28d9,#0284c7);color:#ffffff;text-decoration:none;font-weight:700;font-size:14px;">Verify &amp; Activate Subscription &rarr;</a>
        </td></tr>
        <tr><td style="padding:16px 28px;background:#f8fafc;border-top:1px solid #e2e8f0;font-size:12px;color:#64748b;">
          If you did not request this, you can safely ignore or <a href="{htmllib.escape(unsub_url, quote=True)}" style="color:#4f46e5;">opt out here</a>.
        </td></tr>
      </table>
    </td></tr>
  </table>
</body>
</html>
""".strip()
    svc = EmailService()
    tok = smtp_scope_ctx.set(None)
    try:
        return await asyncio.to_thread(
            svc.send_email,
            to_email,
            "Confirm Your SHAMIIT Announcements Subscription",
            html_body,
        )
    except Exception:
        return False
    finally:
        smtp_scope_ctx.reset(tok)
