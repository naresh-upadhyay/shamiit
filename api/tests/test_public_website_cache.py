"""Tests for Master 24h Public Cache, Disk Snapshots, ETag/304, Purge/Warm & RBAC."""

from __future__ import annotations

import os
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

os.environ["TESTING"] = "1"

from app.main import app  # noqa: E402
from app.services import seo_disk_cache  # noqa: E402
from tests.e2e_auth_helper import owner_creds  # noqa: E402


def _owner_headers(client: TestClient) -> dict[str, str]:
    em, pw = owner_creds()
    r = client.post("/api/auth/login", json={"email": em, "password": pw})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['data']['access_token']}"}


def test_seo_disk_cache_snapshot_write_purge_and_sanitize(tmp_path: Path, monkeypatch):
    monkeypatch.setenv("ALLOW_SEO_DISK_CACHE_IN_TEST", "1")
    monkeypatch.setenv("SEO_DISK_CACHE_DIR", str(tmp_path))

    assert seo_disk_cache.sanitize_host("https://SHAMIIT.COM:443/path") == "shamiit.com"
    assert seo_disk_cache.sanitize_host("../etc/passwd") == "default"

    ok = seo_disk_cache.write_snapshot("shamiit.com", "ssr", "<html><body>Hello</body></html>", route_path="/about")
    assert ok is True
    target = seo_disk_cache.snapshot_path_for("shamiit.com", "ssr", route_path="/about")
    assert target.is_file()
    assert "Hello" in target.read_text(encoding="utf-8")

    stats = seo_disk_cache.get_snapshot_stats("shamiit.com")
    assert stats["ttl_seconds"] == 86400
    assert stats["disk_snapshots_count"] >= 1

    cleared = seo_disk_cache.purge_snapshots("shamiit.com")
    assert cleared >= 1
    assert not target.exists()


def test_public_cache_headers_etag_304_and_snapshots(tmp_path: Path, monkeypatch):
    monkeypatch.setenv("ALLOW_PUBLIC_CACHE_IN_TEST", "1")
    monkeypatch.setenv("ALLOW_SEO_DISK_CACHE_IN_TEST", "1")
    monkeypatch.setenv("SEO_DISK_CACHE_DIR", str(tmp_path))

    with TestClient(app) as client:
        r1 = client.get("/api/public/website/bootstrap?host=shamiit.com")
        assert r1.status_code == 200, r1.text
        cc = r1.headers.get("cache-control", "")
        assert "s-maxage=86400" in cc
        etag = r1.headers.get("etag")
        assert etag

        r2 = client.get(
            "/api/public/website/bootstrap?host=shamiit.com",
            headers={"If-None-Match": etag},
        )
        assert r2.status_code == 304

        robots = client.get("/api/public/website/robots.txt")
        assert robots.status_code == 200
        assert "s-maxage=86400" in robots.headers.get("cache-control", "")
        assert "Crawl-delay: 10" in robots.text

        sitemap = client.get("/api/public/website/sitemap.xml")
        assert sitemap.status_code == 200
        assert "s-maxage=86400" in sitemap.headers.get("cache-control", "")
        if sitemap.headers.get("etag"):
            sm304 = client.get(
                "/api/public/website/sitemap.xml",
                headers={"If-None-Match": sitemap.headers["etag"]},
            )
            assert sm304.status_code == 304

        rss = client.get("/api/public/website/rss.xml")
        assert rss.status_code == 200
        assert "s-maxage=86400" in rss.headers.get("cache-control", "")

        ssr = client.get("/api/public/website/seo-render?path=/")
        assert ssr.status_code == 200
        assert "s-maxage=86400" in ssr.headers.get("cache-control", "")


def test_platform_website_cache_status_and_purge_rbac_e2e(tmp_path: Path, monkeypatch):
    monkeypatch.setenv("ALLOW_PUBLIC_CACHE_IN_TEST", "1")
    monkeypatch.setenv("ALLOW_SEO_DISK_CACHE_IN_TEST", "1")
    monkeypatch.setenv("SEO_DISK_CACHE_DIR", str(tmp_path))

    with TestClient(app) as client:
        # Unauthenticated requests must fail closed
        assert client.get("/api/platform/website/cache/status").status_code in (401, 403)
        assert client.post("/api/platform/website/cache/purge", json={}).status_code in (401, 403)

        hdrs = _owner_headers(client)

        # Warm bootstrap + SSR first
        client.get("/api/public/website/bootstrap?host=shamiit.com")
        client.get("/api/public/website/seo-render?path=/")

        st = client.get("/api/platform/website/cache/status", headers=hdrs)
        assert st.status_code == 200, st.text
        st_data = st.json()["data"]
        assert st_data["ttl_seconds"] == 86400
        assert st_data["disk_snapshots_count"] >= 1

        purge = client.post(
            "/api/platform/website/cache/purge",
            json={"purge_cloudflare": False, "warm_cache": True},
            headers=hdrs,
        )
        assert purge.status_code == 200, purge.text
        pd = purge.json()["data"]
        assert pd["disk_snapshots_cleared"] >= 1
        assert len(pd.get("warmed_paths") or []) >= 1


def test_newly_cached_master_public_endpoints_and_recruitment_invalidation(tmp_path: Path, monkeypatch):
    import asyncio
    from unittest.mock import AsyncMock

    monkeypatch.setenv("ALLOW_PUBLIC_CACHE_IN_TEST", "1")
    monkeypatch.setenv("ALLOW_SEO_DISK_CACHE_IN_TEST", "1")
    monkeypatch.setenv("SEO_DISK_CACHE_DIR", str(tmp_path))

    with TestClient(app) as client:
        for url in (
            "/api/public/website/blogs",
            "/api/public/website/announcements",
            "/api/public/website/payment-gateways",
            "/api/public/website/indexnow-key.txt",
        ):
            r = client.get(url)
            assert r.status_code == 200, f"{url}: {r.status_code} {r.text}"
            assert "s-maxage=86400" in r.headers.get("cache-control", "") or "max-age=300" in r.headers.get("cache-control", ""), (
                f"Unexpected cache-control on {url}: {r.headers.get('cache-control')}"
            )

    from app.api import recruitment
    from app.routers import website_cms

    called = {"n": 0}

    async def fake_inv(*args, **kwargs):
        called["n"] += 1
        return {"cleared_redis_keys": 0, "cleared_disk_files": 0}

    monkeypatch.setattr(website_cms, "_invalidate_seo_ssr_cache", AsyncMock(side_effect=fake_inv))
    asyncio.run(recruitment._invalidate_recruitment("11111111-1111-1111-1111-111111111111", "JOB_CREATED"))
    assert called["n"] == 1

