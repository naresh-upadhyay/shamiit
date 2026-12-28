"""
End-to-End Tests: Public Announcements, Portal Publishing, Email Broadcast & Subscribers CMS
"""
from __future__ import annotations

import os
import sys
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

from fastapi.testclient import TestClient

_API_DIR = Path(__file__).resolve().parents[1]
if str(_API_DIR) not in sys.path:
    sys.path.insert(0, str(_API_DIR))

from app.main import app  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402


def _get_owner_token():
    import jwt

    secret = os.getenv("JWT_SECRET", "") or "test-jwt-secret"
    owner = exec_sql_sync(
        "SELECT id::text, email FROM public.platform_users WHERE is_platform_owner = TRUE AND deleted_at IS NULL LIMIT 1;"
    )[0]
    jti = f"jti-ann-{uuid.uuid4().hex[:10]}"
    exec_sql_sync(
        """
        INSERT INTO public.platform_admin_sessions (platform_user_id, token_jti, is_active, expires_at)
        VALUES (%s::uuid, %s, TRUE, %s);
        """,
        (owner["id"], jti, datetime.now(timezone.utc) + timedelta(hours=2)),
        fetch=False,
    )
    tok = jwt.encode(
        {
            "sub": owner["id"],
            "email": owner["email"],
            "role": "authenticated",
            "aud": "authenticated",
            "token_domain": "platform",
            "jti": jti,
            "exp": datetime.now(timezone.utc) + timedelta(hours=2),
        },
        secret,
        algorithm="HS256",
    )
    return tok, jti


def test_public_announcements_subscribers_cms_and_broadcast_e2e(monkeypatch):
    monkeypatch.setenv("TESTING", "1")
    tag = uuid.uuid4().hex[:8]
    sub1_email = f"sub1-{tag}@example.org"
    sub2_email = f"sub2-{tag}@example.org"
    sub3_email = f"sub3-{tag}@example.org"
    created_ann_ids = []
    created_sub_ids = []
    jti = ""
    orig_page_row = exec_sql_sync(
        "SELECT eyebrow, hero_title, hero_highlight, hero_subtitle, sections_json FROM public.website_pages WHERE page_key = 'announcements' LIMIT 1;"
    )

    with TestClient(app) as client:
        tok, jti = _get_owner_token()
        hdrs = {"Authorization": f"Bearer {tok}"}

        try:
            # 1. Fail-closed authorization on portal subscriber & page-config endpoints
            assert client.get("/api/platform/announcements/subscribers").status_code in (401, 403)
            assert client.put("/api/platform/announcements/page-config", json={"hero_title": "X"}).status_code in (401, 403)

            # 2. Public feed initially accessible and includes portal-customizable page_config + 10 categories + divisions
            pub_init = client.get("/api/public/website/announcements")
            assert pub_init.status_code == 200, pub_init.text
            init_data = pub_init.json()["data"]
            assert init_data["page_config"]["page_key"] == "announcements"
            assert "subscribe_title" in init_data["page_config"]["sections_json"]
            cat_codes = {c["code"] for c in init_data.get("available_categories", [])}
            div_codes = {d["code"] for d in init_data.get("available_divisions", [])}
            assert "product_launches" in cat_codes and "important_notices" in cat_codes
            assert "corporate" in div_codes and "edushamiit" in div_codes

            # 3. Public visitor subscribes (normal + duplicate + consent rejection + double opt-in + honeypot + invalid)
            assert client.post("/api/public/website/announcements/subscribe", json={"email": "bad-email"}).status_code == 422
            assert client.post(
                "/api/public/website/announcements/subscribe",
                json={"email": f"noconsent-{tag}@example.org", "consent_given": False},
            ).status_code in (400, 422)
            hp = client.post(
                "/api/public/website/announcements/subscribe",
                json={"email": f"bot-{tag}@example.org", "website_url": "https://spam.bot"},
            )
            assert hp.status_code == 200
            assert not exec_sql_sync("SELECT id FROM public.website_newsletter_subscribers WHERE email = %s;", (f"bot-{tag}@example.org",))

            # Explicit double opt-in verification flow
            ver_email = f"ver-{tag}@example.org"
            s_ver = client.post(
                "/api/public/website/announcements/subscribe",
                json={
                    "email": ver_email,
                    "full_name": f"Verify Visitor {tag}",
                    "source_page": "announcements",
                    "consent_given": True,
                    "require_verification": True,
                },
            )
            assert s_ver.status_code == 200, s_ver.text
            ver_data = s_ver.json()["data"]
            assert ver_data["status"] == "pending_verification"
            assert ver_data["status"] == "pending_verification"
            assert ver_data["is_verified"] is False
            created_sub_ids.append(ver_data["id"])
            ver_row = exec_sql_sync(
                "SELECT verification_token FROM public.website_newsletter_subscribers WHERE id = %s::uuid;",
                (ver_data["id"],),
            )[0]
            assert ver_row["verification_token"]
            assert client.get("/api/public/website/announcements/verify-subscription?token=invalidver123", headers={"Accept": "application/json"}).status_code == 404
            ver_res = client.get(
                f"/api/public/website/announcements/verify-subscription?token={ver_row['verification_token']}",
                headers={"Accept": "application/json"},
            )
            assert ver_res.status_code == 200
            assert ver_res.json()["data"]["status"] == "subscribed"
            assert ver_res.json()["data"]["is_verified"] is True

            s1 = client.post(
                "/api/public/website/announcements/subscribe",
                json={"email": sub1_email, "full_name": f"Subscriber One {tag}", "source_page": "announcements", "require_verification": False},
            )
            assert s1.status_code == 200, s1.text
            s1_data = s1.json()["data"]
            assert s1_data["status"] == "subscribed"
            assert s1_data["already_subscribed"] is False
            assert s1_data["unsubscribe_token"]
            created_sub_ids.append(s1_data["id"])

            # Duplicate subscribe stays idempotent and keeps unsubscribe_token
            s1_dup = client.post(
                "/api/public/website/announcements/subscribe",
                json={"email": sub1_email.upper(), "source_page": "announcements", "require_verification": False},
            )
            assert s1_dup.status_code == 200
            assert s1_dup.json()["data"]["already_subscribed"] is True

            # Subscribe a second user who later unsubscribes before broadcast
            s2 = client.post(
                "/api/public/website/newsletter",
                json={"email": sub2_email, "full_name": f"Subscriber Two {tag}", "source_page": "announcements", "require_verification": False},
            )
            assert s2.status_code == 200
            s2_data = s2.json()["data"]
            created_sub_ids.append(s2_data["id"])

            # Invalid unsubscribe token -> 404
            assert client.get("/api/public/website/announcements/unsubscribe?token=invalidtoken123", headers={"Accept": "application/json"}).status_code == 404
            # Valid unsubscribe for sub2
            unsub_res = client.get(
                f"/api/public/website/announcements/unsubscribe?token={s2_data['unsubscribe_token']}",
                headers={"Accept": "application/json"},
            )
            assert unsub_res.status_code == 200
            assert unsub_res.json()["data"]["status"] == "unsubscribed"

            # 4. Create an INTERNAL (non-public) announcement -> MUST NOT appear on public feed
            priv = client.post(
                "/api/platform/announcements",
                headers=hdrs,
                json={
                    "title": f"Internal Only Ops Notice {tag}",
                    "body": "Internal staff notice body.",
                    "category": "important_notice",
                    "priority": "normal",
                    "status": "published",
                    "target_scope": "all_institutes",
                    "is_public": False,
                },
            )
            assert priv.status_code == 200, priv.text
            created_ann_ids.append(priv.json()["data"]["id"])

            # 5. Create a PUBLIC announcement via compat endpoint (using 'public' audience) -> appears on website & sends email!
            pub_c = client.post(
                "/api/platform/compat/admin-announcements",
                headers=hdrs,
                json={
                    "title": f"EduSHAMIIT Public Launch {tag}",
                    "description": f"## Launch Highlights\n\nMajor public launch notes for {tag}.",
                    "summary": f"Public summary {tag}",
                    "category": "product_launches",
                    "priority": "high",
                    "status": "published",
                    "audience": ["public", "All Partners"],
                    "is_public": True,
                    "is_pinned": True,
                    "is_featured": True,
                    "division_tags": ["edushamiit", "corporate"],
                    "video_url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
                    "attachments": [
                        {"name": "Release Notes.pdf", "url": "https://shamiit.com/api/public/website/media/release-notes.pdf", "size": 2048}
                    ],
                    "seo_title": f"SEO Title {tag}",
                    "seo_description": f"SEO Description {tag}",
                    "seo_keywords": "edushamiit,launch,erp",
                    "notify_subscribers": True,
                    "cta_label": "Explore Feature",
                    "cta_url": "/features",
                },
            )
            assert pub_c.status_code == 200, pub_c.text
            pub_data = pub_c.json()["data"]
            ann_id = pub_data["id"]
            ann_slug = pub_data["slug"]
            created_ann_ids.append(ann_id)
            assert pub_data["is_public"] is True
            assert pub_data["is_featured"] is True
            assert "edushamiit" in (pub_data.get("division_tags") or [])
            assert ann_slug

            # Public feed MUST list the public announcement and exclude internal one
            feed = client.get(f"/api/public/website/announcements?search={tag}")
            assert feed.status_code == 200
            feed_data = feed.json()["data"]
            titles = [x["title"] for x in feed_data["items"]]
            assert f"EduSHAMIIT Public Launch {tag}" in titles
            assert f"Internal Only Ops Notice {tag}" not in titles
            assert feed_data["category_counts"].get("product_launches", 0) >= 1
            assert feed_data["division_counts"].get("edushamiit", 0) >= 1
            assert len(feed_data["archives"]) >= 1

            # Category filter, division filter, featured filter & slug detail lookup
            cat_feed = client.get(f"/api/public/website/announcements?category=product-launches&division=edushamiit&search={tag}")
            assert cat_feed.status_code == 200
            assert len(cat_feed.json()["data"]["items"]) == 1
            feat_feed = client.get(f"/api/public/website/announcements?featured_only=true&search={tag}")
            assert feat_feed.status_code == 200
            assert len(feat_feed.json()["data"]["items"]) == 1

            detail = client.get(f"/api/public/website/announcements/{ann_slug}")
            assert detail.status_code == 200, detail.text
            det_item = detail.json()["data"]["item"]
            assert det_item["title"] == f"EduSHAMIIT Public Launch {tag}"
            assert det_item["cta_label"] == "Explore Feature"
            assert det_item["video_url"] == "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
            assert len(det_item["attachments"]) == 1
            assert det_item["seo_title"] == f"SEO Title {tag}"

            # Verify SEO sitemap & SSR render include /announcements/category/product-launches/ and slug
            sitemap = client.get("/api/public/website/sitemap.xml")
            assert sitemap.status_code == 200
            assert "/announcements/" in sitemap.text
            assert "/announcements/category/product-launches/" in sitemap.text
            assert f"/announcements/{ann_slug}/" in sitemap.text

            ssr = client.get(f"/api/public/website/seo-render?path=/announcements/{ann_slug}/")
            assert ssr.status_code == 200
            assert f"SEO Title {tag}" in ssr.text
            ssr_cat = client.get("/api/public/website/seo-render?path=/announcements/category/product-launches")
            assert ssr_cat.status_code == 200
            assert "Product Launches" in ssr_cat.text

            # 6. Verify Email Broadcast delivered to sub1 ONLY (not unsubscribed sub2) and logged cleanly
            deliv = client.get(f"/api/platform/announcements/{ann_id}/deliveries", headers=hdrs)
            assert deliv.status_code == 200
            d_rows = deliv.json()["data"]
            d_emails = {r["email"]: r["status"] for r in d_rows}
            assert d_emails.get(sub1_email) == "sent"
            assert sub2_email not in d_emails

            # Re-trigger notify-subscribers without force_resend -> deduped (0 new sends)
            reb = client.post(f"/api/platform/announcements/{ann_id}/notify-subscribers", headers=hdrs, json={"force_resend": False})
            assert reb.status_code == 200
            assert reb.json()["data"]["sent"] == 0

            # 7. Portal Subscriber Management (Add, Bulk Import, Edit, Export CSV, Bulk Action, Delete)
            add_s3 = client.post(
                "/api/platform/compat/admin-announcements/subscribers",
                headers=hdrs,
                json={"email": sub3_email, "full_name": f"Portal Added {tag}", "status": "subscribed"},
            )
            assert add_s3.status_code == 200, add_s3.text
            s3_id = add_s3.json()["data"]["id"]
            created_sub_ids.append(s3_id)

            imp = client.post(
                "/api/platform/announcements/subscribers/bulk-import",
                headers=hdrs,
                json={"emails": [f"bulk-{tag}@example.org", "not-valid"]},
            )
            assert imp.status_code == 200
            assert imp.json()["data"]["imported"] == 1
            assert imp.json()["data"]["invalid"] == 1
            bulk_rows = exec_sql_sync("SELECT id::text FROM public.website_newsletter_subscribers WHERE email = %s;", (f"bulk-{tag}@example.org",))
            if bulk_rows:
                created_sub_ids.append(bulk_rows[0]["id"])

            sub_list = client.get(f"/api/platform/announcements/subscribers?search={tag}", headers=hdrs)
            assert sub_list.status_code == 200
            assert sub_list.json()["data"]["total"] >= 3

            upd_s3 = client.put(
                f"/api/platform/announcements/subscribers/{s3_id}",
                headers=hdrs,
                json={"email": sub3_email, "full_name": f"Updated Name {tag}", "status": "subscribed", "subscription_scope": "all"},
            )
            assert upd_s3.status_code == 200
            assert upd_s3.json()["data"]["full_name"] == f"Updated Name {tag}"

            csv_res = client.get("/api/platform/announcements/subscribers/export", headers=hdrs)
            assert csv_res.status_code == 200
            assert sub1_email in csv_res.text

            # Trigger notify again -> only new subscribed users (s3 & bulk) receive email (ver_email & sub1 already sent)!
            reb2 = client.post(f"/api/platform/announcements/{ann_id}/notify-subscribers", headers=hdrs, json={"force_resend": False})
            assert reb2.status_code == 200
            assert reb2.json()["data"]["sent"] >= 2

            # 7b. Portal Taxonomy CRUD (Categories & Divisions) + Verify Subscriber endpoint
            tax_list = client.get("/api/platform/compat/admin-announcements/taxonomies", headers=hdrs)
            assert tax_list.status_code == 200
            assert len(tax_list.json()["data"]["categories"]) >= 10
            assert len(tax_list.json()["data"]["divisions"]) >= 10

            new_tax = client.post(
                "/api/platform/announcements/taxonomies",
                headers=hdrs,
                json={
                    "key_code": "SHAMIIT_BUSINESS_DIVISION",
                    "value_code": f"div_{tag}",
                    "value_name": f"Custom Division {tag}",
                    "description": "Custom test division",
                    "sort_order": 99,
                    "status": "ACTIVE",
                },
            )
            assert new_tax.status_code == 200, new_tax.text
            tax_id = new_tax.json()["data"]["id"]
            del_tax = client.delete(f"/api/platform/announcements/taxonomies/{tax_id}", headers=hdrs)
            assert del_tax.status_code == 200

            # Portal manual verify subscriber endpoint
            v_manual = client.post(f"/api/platform/compat/admin-announcements/subscribers/{s3_id}/verify", headers=hdrs)
            assert v_manual.status_code == 200
            assert v_manual.json()["data"]["is_verified"] is True

            # Portal attachment media upload (purpose=attachment)
            up_att = client.post(
                "/api/platform/website/media/upload?purpose=attachment",
                headers=hdrs,
                files={"file": (f"brief-{tag}.pdf", b"%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n", "application/pdf")},
            )
            assert up_att.status_code == 200, up_att.text
            assert up_att.json()["data"]["url"].startswith(("/uploads/website/", "/api/public/website/media/"))

            # 8. Portal Page CMS Customization -> immediately visible on /api/public/website/announcements
            custom_title = f"Newsroom Custom {tag}"
            upd_pg = client.put(
                "/api/platform/compat/admin-announcements/page-config",
                headers=hdrs,
                json={"hero_highlight": custom_title},
            )
            assert upd_pg.status_code == 200
            pub_after = client.get("/api/public/website/announcements")
            assert pub_after.json()["data"]["page_config"]["hero_highlight"] == custom_title

        finally:
            if orig_page_row:
                orig = orig_page_row[0]
                import json as _json
                exec_sql_sync(
                    """
                    UPDATE public.website_pages
                    SET eyebrow = %s, hero_title = %s, hero_highlight = %s, hero_subtitle = %s, sections_json = %s::jsonb
                    WHERE page_key = 'announcements';
                    """,
                    (
                        orig["eyebrow"],
                        orig["hero_title"],
                        orig["hero_highlight"],
                        orig["hero_subtitle"],
                        _json.dumps(orig["sections_json"]),
                    ),
                    fetch=False,
                )
            if created_ann_ids:
                exec_sql_sync("DELETE FROM public.notifications WHERE reference_id = ANY(%s::uuid[]);", (created_ann_ids,), fetch=False)
                exec_sql_sync("DELETE FROM public.platform_announcements WHERE id = ANY(%s::uuid[]);", (created_ann_ids,), fetch=False)
            if created_sub_ids:
                exec_sql_sync("DELETE FROM public.website_newsletter_subscribers WHERE id = ANY(%s::uuid[]);", (created_sub_ids,), fetch=False)
            if jti:
                exec_sql_sync("DELETE FROM public.platform_admin_sessions WHERE token_jti = %s;", (jti,), fetch=False)
