"""E2E tests for SHAMIIT Enterprise Blog Studio, Threaded Comments, Staff Replies & Search Bot SEO."""

from __future__ import annotations

import asyncio
import json
import os
import sys
import urllib.request
import uuid
from pathlib import Path

from fastapi.testclient import TestClient

API_DIR = Path(__file__).resolve().parent.parent
if str(API_DIR) not in sys.path:
    sys.path.insert(0, str(API_DIR))

os.environ.setdefault("ENV", "development")

from app.core.platform_security import get_platform_user
from app.main import app
from app.services.db_pool import close_pool, exec_sql


MOCK_OWNER = {
    "id": "4fb04008-db17-4a1b-b0e2-a68040cccfc8",
    "email": "owner@shamiit.com",
    "full_name": "Naresh Upadhyay",
    "is_platform_owner": True,
    "status": "active",
    "permissions": ["*"],
}


def _assert_no_private_comment_fields(node):
    if isinstance(node, list):
        for item in node:
            _assert_no_private_comment_fields(item)
    elif isinstance(node, dict):
        assert "author_email" not in node, "PII leak: author_email exposed in public API"
        assert "source_ip" not in node, "PII leak: source_ip exposed in public API"
        for val in node.values():
            _assert_no_private_comment_fields(val)


def test_blog_comments_staff_replies_and_bot_seo_end_to_end():
    app.dependency_overrides[get_platform_user] = lambda: MOCK_OWNER
    suffix = uuid.uuid4().hex[:8]
    post_key = f"qa-seo-blog-{suffix}"
    slug = f"qa-enterprise-ai-seo-indexing-{suffix}"
    premod_slug = f"qa-premod-blog-{suffix}"

    try:
        with TestClient(app) as client:
            # 1. Existing public blogs must be clean of scraped WordPress comment text
            pub_list = client.get("/api/public/website/blogs")
            assert pub_list.status_code == 200, pub_list.text
            blogs_data = pub_list.json()["data"]
            assert isinstance(blogs_data, list) and len(blogs_data) >= 1
            for b in blogs_data:
                md = str(b.get("content_md") or "")
                assert "Leave a Reply Cancel reply" not in md
                assert "Save my name, email, and website in this browser" not in md

            # 2. Portal Admin creates a new dynamic SEO blog post
            create_res = client.post(
                "/api/platform/website/blogs",
                json={
                    "post_key": post_key,
                    "slug": slug,
                    "title": f"Enterprise AI Agents & Technical SEO Architecture ({suffix})",
                    "subtitle": "How scalable multi-tenant SaaS systems index dynamically on Google & Bing.",
                    "category": "AI & Engineering",
                    "author_name": "Naresh Upadhyay",
                    "author_role": "Platform Architect",
                    "author_bio": "Leading cloud & AI platform engineering at SHAMIIT.",
                    "published_label": "Dec 2026",
                    "excerpt": "A practical engineering blueprint for structured JSON-LD, live sitemaps, RSS 2.0, and IndexNow automation.",
                    "content_md": (
                        "## Why Dynamic Crawlable Architecture Matters\n\n"
                        "Modern web applications must serve real semantic HTML, complete Schema.org JSON-LD graphs, "
                        "and live IndexNow notifications so Googlebot and Bingbot discover every technical article rapidly.\n\n"
                        "### Core Takeaways\n"
                        "- Semantic HTML5 article markup\n"
                        "- Nested enterprise reader discussion threads\n"
                        "- Zero PII leakage in public responses"
                    ),
                    "seo_title": f"Enterprise AI Agents & Technical SEO ({suffix}) | SHAMIIT",
                    "seo_description": "Technical SEO architecture with BlogPosting JSON-LD, live sitemaps, RSS 2.0 feeds, and IndexNow.",
                    "focus_keyword": "enterprise ai technical seo",
                    "tags": ["AI Engineering", "Technical SEO", "IndexNow"],
                    "allow_comments": True,
                    "moderation_mode": "auto_publish",
                    "is_featured": False,
                    "is_published": True,
                    "ping_search_engines": False,
                },
            )
            assert create_res.status_code == 200, create_res.text

            # Overview includes blog_comments_summary + created post
            ov = client.get("/api/platform/website/overview")
            assert ov.status_code == 200, ov.text
            ov_data = ov.json()["data"]
            assert "blog_comments_summary" in ov_data
            assert any(p.get("slug") == slug for p in ov_data.get("blogs", []))

            # Admin manual IndexNow trigger endpoint responds cleanly
            ping_res = client.post(f"/api/platform/website/blogs/{post_key}/ping-index")
            assert ping_res.status_code == 200, ping_res.text
            assert "indexnow" in ping_res.json().get("data", {})

            # 3. Public reader posts a top-level comment
            c1_res = client.post(
                f"/api/public/website/blogs/{slug}/comments",
                json={
                    "author_name": "Rohan Kulkarni",
                    "author_email": f"rohan.{suffix}@reader-qa.test",
                    "author_website": "https://example.org",
                    "comment_body": "Clear breakdown of dynamic sitemaps and JSON-LD Schema integration!",
                },
            )
            assert c1_res.status_code == 200, c1_res.text
            c1 = c1_res.json()["data"]
            c1_id = c1["id"]
            assert c1["status"] == "approved"
            _assert_no_private_comment_fields(c1)

            # Nested reader reply to c1
            r1_res = client.post(
                f"/api/public/website/blogs/{slug}/comments",
                json={
                    "parent_id": c1_id,
                    "author_name": "Ananya Iyer",
                    "author_email": f"ananya.{suffix}@reader-qa.test",
                    "comment_body": "Agreed! Notice how clean the structured metadata is for Bingbot too.",
                },
            )
            assert r1_res.status_code == 200, r1_res.text
            r1_id = r1_res.json()["data"]["id"]

            # Honeypot submission silently drops insertion without creating a row
            hp_res = client.post(
                f"/api/public/website/blogs/{slug}/comments",
                json={
                    "author_name": "Spam Bot",
                    "author_email": "spam@bot-qa.test",
                    "comment_body": "Buy cheap backlinks immediately!",
                    "website_hp": "https://spammy.invalid",
                },
            )
            assert hp_res.status_code == 200, hp_res.text
            assert "id" not in hp_res.json()["data"]

            # URL-flood submission is flagged as spam and excluded from public feed
            flood_res = client.post(
                f"/api/public/website/blogs/{slug}/comments",
                json={
                    "author_name": "Flood Bot",
                    "author_email": "flood@bot-qa.test",
                    "comment_body": "Visit https://a.test https://b.test https://c.test https://d.test now",
                },
            )
            assert flood_res.status_code == 200, flood_res.text
            assert flood_res.json()["data"]["status"] == "spam"

            # Helpful upvote increments likes_count
            help_res = client.post(f"/api/public/website/blogs/comments/{c1_id}/helpful")
            assert help_res.status_code == 200, help_res.text
            assert help_res.json()["data"]["likes_count"] >= 1

            # Public GET comments: nested tree + zero PII + excludes spam/honeypot
            pub_comments = client.get(f"/api/public/website/blogs/{slug}/comments?sort=newest")
            assert pub_comments.status_code == 200, pub_comments.text
            pc_data = pub_comments.json()["data"]
            assert pc_data["total"] == 2
            tree = pc_data["comments"]
            assert len(tree) == 1
            assert tree[0]["id"] == c1_id
            assert tree[0]["likes_count"] >= 1
            assert len(tree[0]["replies"]) == 1
            assert tree[0]["replies"][0]["id"] == r1_id
            _assert_no_private_comment_fields(pc_data)

            # 4. Admin Moderation: filter, sort, pin, official staff reply, bulk action
            admin_comments = client.get(
                f"/api/platform/website/blog-comments?post_key={post_key}&search=structured"
            )
            assert admin_comments.status_code == 200, admin_comments.text
            ac_data = admin_comments.json()["data"]
            assert ac_data["total"] >= 1
            assert "kpis" in ac_data

            pin_res = client.patch(
                f"/api/platform/website/blog-comments/{c1_id}",
                json={"is_pinned": True, "status": "approved"},
            )
            assert pin_res.status_code == 200, pin_res.text

            staff_res = client.post(
                f"/api/platform/website/blog-comments/{c1_id}/reply",
                json={
                    "comment_body": "Thank you Rohan! You can also verify live RSS & IndexNow endpoints directly.",
                    "author_name": "SHAMIIT Engineering Team",
                },
            )
            assert staff_res.status_code == 200, staff_res.text
            staff_id = staff_res.json()["data"]["id"]
            assert staff_res.json()["data"]["is_staff_reply"] is True

            # Verify public feed now shows 3 approved items including official staff reply
            pub_after_staff = client.get(f"/api/public/website/blogs/{slug}/comments?sort=top")
            assert pub_after_staff.status_code == 200
            pas_data = pub_after_staff.json()["data"]
            assert pas_data["total"] == 3
            assert any(rep.get("is_staff_reply") is True for rep in pas_data["comments"][0]["replies"])

            # Pre-moderate workflow: comment held as pending until approved via bulk action
            premod_post = client.post(
                "/api/platform/website/blogs",
                json={
                    "post_key": premod_slug,
                    "slug": premod_slug,
                    "title": f"Pre-Moderated Technical Note ({suffix})",
                    "category": "Engineering",
                    "excerpt": "Testing pre-moderate editorial approval queue for reader comments.",
                    "content_md": "## Pre-Moderation Test\n\nContent length satisfies minimum validator cleanly.",
                    "moderation_mode": "pre_moderate",
                    "is_published": True,
                    "ping_search_engines": False,
                },
            )
            assert premod_post.status_code == 200, premod_post.text
            pend_res = client.post(
                f"/api/public/website/blogs/{premod_slug}/comments",
                json={
                    "author_name": "Karan Mehta",
                    "author_email": f"karan.{suffix}@reader-qa.test",
                    "comment_body": "Should stay pending until an admin approves it in Website Studio.",
                },
            )
            assert pend_res.status_code == 200
            pend_id = pend_res.json()["data"]["id"]
            assert pend_res.json()["data"]["status"] == "pending"

            pub_pend = client.get(f"/api/public/website/blogs/{premod_slug}/comments")
            assert pub_pend.json()["data"]["total"] == 0

            bulk_ok = client.post(
                "/api/platform/website/blog-comments/bulk-action",
                json={"comment_ids": [pend_id], "action": "approve"},
            )
            assert bulk_ok.status_code == 200, bulk_ok.text
            pub_pend_after = client.get(f"/api/public/website/blogs/{premod_slug}/comments")
            assert pub_pend_after.json()["data"]["total"] == 1

            # 5. SEO Crawler SSR, Sitemap, RSS 2.0, Robots, IndexNow Key checks (TestClient + Live Nginx)
            ssr_res = client.get(
                f"/api/public/website/seo-render?path=/blog/{slug}",
                headers={"User-Agent": "Googlebot/2.1 (+http://www.google.com/bot.html)"},
            )
            assert ssr_res.status_code == 200, ssr_res.text
            ssr_html = ssr_res.text
            assert f"Enterprise AI Agents &amp; Technical SEO Architecture ({suffix})" in ssr_html or suffix in ssr_html
            assert '"@type": "BlogPosting"' in ssr_html
            assert '<section id="comments"' in ssr_html
            assert "Rohan Kulkarni" in ssr_html
            assert f"rohan.{suffix}@reader-qa.test" not in ssr_html
            assert '"wordCount":' in ssr_html
            assert '"commentCount": 3' in ssr_html

            sm_res = client.get("/api/public/website/sitemap.xml")
            assert sm_res.status_code == 200, sm_res.text
            assert f"/blog/{slug}" in sm_res.text
            assert "<lastmod>" in sm_res.text

            rss_res = client.get("/api/public/website/rss.xml")
            assert rss_res.status_code == 200
            assert "<rss version=\"2.0\"" in rss_res.text
            assert f"/blog/{slug}" in rss_res.text

            idx_res = client.get("/api/public/website/indexnow-key.txt")
            assert idx_res.status_code == 200
            assert len(idx_res.text.strip()) >= 16

            # Verify live Nginx proxy routes across Docker network (or host NGINX_BASE_URL)
            nginx_base = os.environ.get("NGINX_BASE_URL", "http://master-nginx").rstrip("/")
            req_bot = urllib.request.Request(
                f"{nginx_base}/blog/{slug}",
                headers={"User-Agent": "Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)"},
            )
            with urllib.request.urlopen(req_bot, timeout=10) as resp:
                assert resp.status == 200
                bot_body = resp.read().decode("utf-8", errors="ignore")
                assert "BlogPosting" in bot_body
                assert f"/blog/{slug}" in bot_body
                assert "Rohan Kulkarni" in bot_body
                assert "(SHAMIIT Official)" in bot_body
                assert "Thank you Rohan!" in bot_body

            with urllib.request.urlopen(f"{nginx_base}/rss.xml", timeout=10) as resp:
                assert resp.status == 200
                assert f"/blog/{slug}" in resp.read().decode("utf-8", errors="ignore")

            with urllib.request.urlopen(f"{nginx_base}/robots.txt", timeout=10) as resp:
                assert resp.status == 200
                assert "sitemap.xml" in resp.read().decode("utf-8", errors="ignore").lower()

            # Admin Delete individual comment
            del_c = client.delete(f"/api/platform/website/blog-comments/{staff_id}")
            assert del_c.status_code == 200

            # Clean up test blog posts via admin delete endpoint inside live client
            for pk in (post_key, premod_slug):
                d_res = client.delete(f"/api/platform/website/blogs/{pk}")
                assert d_res.status_code == 200
    finally:
        # Fallback cleanup in a separate live TestClient if assertion failed mid-test
        try:
            with TestClient(app) as cleanup_client:
                for pk in (post_key, premod_slug):
                    cleanup_client.delete(f"/api/platform/website/blogs/{pk}")
        except Exception:
            pass
        app.dependency_overrides.pop(get_platform_user, None)
