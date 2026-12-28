"""
Tests for Master Vault AI provider sync, Grok/Gemini/Groq routing,
strict RBAC AI tool gating, and zero destructive permissions.
"""
import asyncio
import json

from app.agents.router import (
    get_candidate_chain,
    get_grok_key,
    is_grok_key_valid,
)
from app.services.platform_ai_tools import (
    PLATFORM_TOOL_SPECS,
    actor_has_any_permission,
    build_platform_ai_tools,
    build_platform_system_prompt,
    run_platform_ai_chat,
)
from app.services.supabase_client import _normalize_vault_secret_map


FORBIDDEN_DESTRUCTIVE_KEYWORDS = (
    "delete",
    "remove",
    "drop",
    "purge",
    "revoke",
    "suspend",
    "terminate",
    "reveal",
    "create",
    "update",
    "upsert",
    "rotate",
    "assign_role",
    "refund",
)


def test_vault_normalization_supports_grok_and_ai_providers():
    resolved = _normalize_vault_secret_map([
        ("2026-01-01", "GROK_API_KEY", "xai-live-test-key-123456"),
        ("2026-01-01", "GEMINI_API_KEY", "AIzaSyLiveTestKey12345678"),
        ("2026-01-01", "GROQ_API_KEY", "gsk_live_test_key_123456"),
        ("2026-01-01", "AI_PROVIDER_PRIORITY", "grok,gemini,groq"),
    ])
    assert resolved["GROK_API_KEY"] == "xai-live-test-key-123456"
    assert resolved["XAI_API_KEY"] == "xai-live-test-key-123456"
    assert resolved["GEMINI_API_KEY"] == "AIzaSyLiveTestKey12345678"
    assert resolved["GROQ_API_KEY"] == "gsk_live_test_key_123456"
    assert resolved["AI_PROVIDER_PRIORITY"] == "grok,gemini,groq"


def test_router_activates_only_configured_providers_including_grok():
    secrets = {
        "XAI_API_KEY": "xai-valid-key-987654321",
        "AI_PROVIDER_PRIORITY": "grok,gemini,groq",
    }
    assert is_grok_key_valid(get_grok_key(resolved_secrets=secrets))
    chain = get_candidate_chain(resolved_secrets=secrets)
    providers = [c["provider"] for c in chain]
    assert "Grok" in providers
    assert providers[0] == "Grok"


def test_zero_destructive_tools_anywhere_in_catalog():
    owner_actor = {"id": "00000000-0000-0000-0000-000000000001", "is_platform_owner": True, "permissions": []}
    tools, granted, denied = build_platform_ai_tools(owner_actor)
    assert not denied
    assert len(granted) == len(PLATFORM_TOOL_SPECS)
    for t in tools:
        assert not any(bad in t.name.lower() for bad in FORBIDDEN_DESTRUCTIVE_KEYWORDS), f"Destructive tool found: {t.name}"


def test_rbac_filters_tools_by_exact_permissions():
    ticket_only_actor = {
        "id": "00000000-0000-0000-0000-000000000002",
        "is_platform_owner": False,
        "roles": ["SUPPORT_AGENT"],
        "permissions": ["platform.tickets.read"],
    }
    tools, granted, denied = build_platform_ai_tools(ticket_only_actor)
    assert set(granted) == {"list_support_tickets", "get_ui_navigation_guide"}
    assert "search_institutes" in denied
    assert "get_vault_ai_health" in denied
    assert "list_audit_logs_summary" in denied
    assert "list_platform_users_and_roles" in denied
    assert "list_subscriptions_summary" in denied

    no_perm_actor = {
        "id": "00000000-0000-0000-0000-000000000003",
        "is_platform_owner": False,
        "roles": ["VIEWER"],
        "permissions": [],
    }
    _, no_perm_granted, no_perm_denied = build_platform_ai_tools(no_perm_actor)
    assert no_perm_granted == ["get_ui_navigation_guide"]
    assert len(no_perm_denied) == len(PLATFORM_TOOL_SPECS) - 1


def test_navigation_guide_reflects_permissions_and_non_destructive_policy():
    restricted_actor = {
        "id": "00000000-0000-0000-0000-000000000002",
        "is_platform_owner": False,
        "permissions": ["platform.tickets.read"],
    }
    tools, _, _ = build_platform_ai_tools(restricted_actor)
    nav_tool = next(t for t in tools if t.name == "get_ui_navigation_guide")
    raw = asyncio.run(nav_tool.ainvoke({"topic": "vault"}))
    payload = json.loads(raw)
    assert payload["matches"][0]["route"] == "/platform/vault"
    assert payload["matches"][0]["user_has_access"] is False

    prompt = build_platform_system_prompt(restricted_actor, ["list_support_tickets", "get_ui_navigation_guide"], ["search_institutes"])
    assert "ZERO DESTRUCTIVE" in prompt
    assert "platform.<module>.read" in prompt


def test_ai_chat_graceful_when_no_provider_keys_configured(monkeypatch):
    async def fake_resolve(_actor):
        return {}

    async def fake_sp(name, *_args, **_kwargs):
        return {"kpis": {"total_institutes": 3, "active_institutes": 2, "trial_institutes": 1, "mrr": 15000, "open_tickets": 1}}

    monkeypatch.setattr("app.services.platform_ai_tools.resolve_platform_ai_secrets", fake_resolve)
    monkeypatch.setattr("app.services.platform_ai_tools.call_sp", fake_sp)
    monkeypatch.setattr("app.agents.router.os.getenv", lambda k, d="": "")

    actor = {"id": "00000000-0000-0000-0000-000000000001", "is_platform_owner": True, "permissions": []}
    res = asyncio.run(run_platform_ai_chat(actor=actor, prompt="Show platform KPIs"))
    assert "[Platform Vault](/platform/vault)" in res["reply"]
    assert "Grok" in res["reply"]
