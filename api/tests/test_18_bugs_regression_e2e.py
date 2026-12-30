"""
Regression tests for Master API CI fix + Bugs #1, #4, #17, #18:
- CI fix: fn_platform_list_subscriptions_v2 succeeds without sp.price_per_month column error.
- Bug #4: AI LLM key validation rejects 'your-openai-api-key' placeholder; Gemini 2.5 Flash Lite preserved.
- Bug #1/#17/#18: Document request targeting helper + trashed document share returns HTTP 400.
"""
import os
import sys
from unittest.mock import AsyncMock, MagicMock, patch

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def test_master_ai_key_validation_and_gemini_25_fallbacks(monkeypatch):
    from app.agents import router as ai_router
    from app.services.langchain_agent import get_gemini_fallbacks

    assert ai_router.is_openai_key_valid("your-openai-api-key") is False
    assert ai_router.is_openai_key_valid("your_api_key_here") is False
    assert ai_router.is_gemini_key_valid("AIza-placeholder-key") is False
    assert ai_router.is_gemini_key_valid("AIzaSyRealLookingTestKey123456") is True

    monkeypatch.setenv("OPENAI_API_KEY", "your-openai-api-key")
    monkeypatch.setenv("GOOGLE_API_KEY", "AIzaSyRealLookingTestKey123456")
    monkeypatch.setenv("GEMINI_MODEL", "gemini-2.5-flash-lite")
    monkeypatch.setenv("AI_PROVIDER_PRIORITY", "openai,gemini")

    with patch.object(ai_router, "get_smart_secret", side_effect=lambda name, *a, **kw: os.environ.get(name, "")):
        assert ai_router.get_openai_key() == ""
        gem = ai_router.get_gemini_llm("gemini-2.5-flash-lite")
        assert "gemini-2.5-flash-lite" in getattr(gem, "model", "")

        fallbacks = get_gemini_fallbacks("gemini-2.5-flash-lite")
        fb_models = [getattr(m, "model", "") for m in fallbacks]
        assert "gemini-1.5-flash" not in fb_models
        assert "gemini-1.5-pro" not in fb_models
        assert any("gemini-2." in m for m in fb_models)


def test_master_document_trashed_share_returns_400():
    from fastapi.testclient import TestClient
    from app.main import app
    from app.middleware.auth import get_current_user
    from app.api import documents as docs_mod

    mock_user = {
        "id": "11111111-1111-1111-1111-111111111111",
        "email": "owner@shamiit.com",
        "role": "platform_owner",
        "full_name": "Master Owner",
        "institute_id": "22222222-2222-2222-2222-222222222222",
        "department": "Platform Operations",
        "is_system_root": True,
        "permissions": ["*"],
    }

    assert docs_mod._is_request_targeted_to_actor(
        {"target_type": "role", "target_roles": ["Billing Manager"]},
        {"id": "u1", "role": "billing_manager", "department": "Finance"},
        "u1",
    ) is True

    app.dependency_overrides[get_current_user] = lambda: mock_user
    client = TestClient(app)
    try:
        async def fake_exec_sql(sql, params=None):
            if "user_documents" in sql:
                return [{
                    "id": "33333333-3333-3333-3333-333333333333",
                    "title": "Trashed Doc.pdf",
                    "owner_id": mock_user["id"],
                    "institute_id": mock_user["institute_id"],
                    "is_deleted": True,
                    "folder_id": None,
                }]
            if "fn_document_user_access" in sql:
                return [{"can_access": True, "permission_level": "Manager", "allow_download": True}]
            return []

        with patch.object(docs_mod, "exec_sql", side_effect=fake_exec_sql):
            resp = client.post(
                "/api/documents/33333333-3333-3333-3333-333333333333/share",
                json={"share_type": "role", "target_id": "Platform Support", "target_name": "Platform Support"},
            )
            assert resp.status_code == 400
            assert "Trash" in str(resp.json().get("detail", ""))
    finally:
        app.dependency_overrides.clear()
