"""Pytest configuration for SHAMIIT Master API."""
import os
import sys

os.environ.setdefault("TESTING", "1")

API_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if API_DIR not in sys.path:
    sys.path.insert(0, API_DIR)

if not os.path.exists("/.dockerenv") and ("master-kong" in os.environ.get("SUPABASE_URL", "") or not os.environ.get("SUPABASE_URL")):
    os.environ["SUPABASE_URL"] = "http://localhost:56321"

import pytest  # noqa: E402


@pytest.fixture(autouse=True)
def _clean_fastapi_dependency_overrides():
    """Prevent dependency_overrides leakage between tests."""
    yield
    try:
        from app.main import app
        app.dependency_overrides.clear()
    except Exception:
        pass
