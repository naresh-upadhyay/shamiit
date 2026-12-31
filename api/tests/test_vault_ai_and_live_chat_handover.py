"""
End-to-end & unit tests for SHAMIIT Master Vault AI key resolution,
multi-portal public sales prompts, working-hours ring handover (keeping AI active),
and seamless agent-to-AI handback continuity.
"""
import asyncio
from datetime import datetime, timezone

from fastapi.testclient import TestClient
from langchain_core.messages import AIMessage
from langchain_core.runnables import RunnableLambda

from app.agents.prompts import get_public_support_system_prompt
from app.agents.router import get_candidate_chain
from app.main import app
from app.services import supabase_client as sc
from app.services.langchain_agent import (
    generate_handover_to_ai_greeting,
    process_public_support_message,
)


def test_vault_friendly_aliases_and_runtime_merge(monkeypatch):
    sc.invalidate_vault_secret_cache()
    resolved = sc._normalize_vault_secret_map([
        ("2026-01-01", "GOOGLE_GEMINI_API_KEY", "AIzaSyFriendlyAliasTest123456"),
        ("2026-01-01", "OPENAI_KEY", "sk-proj-friendly-alias-1234567890"),
        ("2026-01-01", "AI_PRIORITY", "gemini,openai,groq"),
    ])
    assert resolved["GEMINI_API_KEY"] == "AIzaSyFriendlyAliasTest123456"
    assert resolved["OPENAI_API_KEY"] == "sk-proj-friendly-alias-1234567890"
    assert resolved["AI_PROVIDER_PRIORITY"] == "gemini,openai,groq"

    monkeypatch.setattr(
        sc,
        "resolve_runtime_ai_vault_secrets_sync",
        lambda user_id=None, partner_id=None, force=False: {
            "GEMINI_API_KEY": "AIzaSyRuntimeVaultMerged123456789",
            "AI_PROVIDER_PRIORITY": "gemini,groq",
        },
    )
    monkeypatch.setenv("TESTING", "0")
    chain = get_candidate_chain()
    assert chain and chain[0]["provider"] == "Gemini"
    gemini_llm = chain[0]["llm"]
    api_key_obj = getattr(gemini_llm, "google_api_key", None)
    key_str = api_key_obj.get_secret_value() if hasattr(api_key_obj, "get_secret_value") else str(api_key_obj or "")
    assert key_str == "AIzaSyRuntimeVaultMerged123456789"
    monkeypatch.setenv("TESTING", "1")
    sc.invalidate_vault_secret_cache()


def test_master_public_prompt_tailored_and_public_only():
    prompt = get_public_support_system_prompt(
        institution_name="SHAMIIT",
        portal_scope="master",
        public_facts="Starter Plan: INR 29,999/yr | Growth Plan: INR 59,999/yr (up to 10x partner resale margin)",
        has_prior_agent_turns=True,
    )
    assert "SHAMIIT" in prompt
    assert "B2B PARTNER" in prompt.upper()
    assert "10x" in prompt or "margin" in prompt.lower()
    assert "NEVER" in prompt
    assert "AGENT-TO-AI HANDOVER CONTINUITY" in prompt


def test_public_ai_reads_agent_history_and_generates_handback(monkeypatch):
    seen_messages = []

    def fake_llm_invoke(prompt_val):
        msgs = prompt_val.to_messages() if hasattr(prompt_val, "to_messages") else list(prompt_val)
        seen_messages.extend(msgs)
        return AIMessage(
            content="Thanks Aarav! Picking up right from Rahul's Growth quote for 25 schools — I can guide your 10x resale onboarding step by step."
        )

    fake_llm = RunnableLambda(fake_llm_invoke)
    monkeypatch.setattr(
        "app.agents.router.get_candidate_chain",
        lambda **_k: [{"provider": "Gemini", "model": "gemini-2.5-flash", "llm": fake_llm}],
    )

    history = [
        {"sender_type": "VISITOR", "sender_name": "Aarav", "body_text": "We want partner pricing for 25 schools."},
        {"sender_type": "AGENT", "sender_name": "Rahul (Engineer)", "body_text": "I have approved a custom 10x-margin Growth onboarding quote for 25 schools."},
    ]

    async def _run():
        chunks = []
        async for ev in process_public_support_message(
            question="How do I activate it today?",
            institute_id="00000000-0000-0000-0000-000000000001",
            history=history,
            knowledge_chunks=[],
            ai_config={"assistant_name": "Shami AI Concierge"},
            institution_info={"name": "SHAMIIT"},
            visitor_name="Aarav",
            portal_scope="master",
            public_facts="Partner Growth Plan active",
            stream=False,
        ):
            chunks.append(ev)
        greeting, used_model = await generate_handover_to_ai_greeting(
            history=history,
            ai_config={"assistant_name": "Shami AI Concierge"},
            institution_info={"name": "SHAMIIT"},
            visitor_name="Aarav",
            agent_name="Rahul (Engineer)",
            portal_scope="master",
        )
        return chunks, greeting, used_model

    chunks, greeting, used_model = asyncio.run(_run())
    full_reply = "".join(c["content"] for c in chunks if c.get("type") == "text")
    assert "Rahul" in full_reply
    assert any("[Live Agent - Rahul (Engineer)]" in str(getattr(m, "content", "")) for m in seen_messages)
    assert any("AGENT-TO-AI HANDOVER CONTINUITY" in str(getattr(m, "content", "")) for m in seen_messages)
    assert greeting and "Rahul" in greeting
    assert used_model == "gemini-2.5-flash"


def test_master_public_live_chat_handover_rings_and_keeps_ai_active(monkeypatch):
    from app.routers import operations as ops
    from app.api import live_chat as lc

    state = {"msgs": [], "handover_status": "AI_ACTIVE", "mode": "AI_ONLY", "ring_status": "NONE"}
    inbox_events = []

    async def fake_resolve_host(_host):
        return {"institute_id": "00000000-0000-0000-0000-000000000001"}

    async def fake_exec_sql(sql, params=None, fetch=True):
        if "live_chat_messages" in sql and sql.strip().upper().startswith("SELECT"):
            return list(state["msgs"])
        if "INSERT INTO public.live_chat_messages" in sql:
            sender_type = "SYSTEM"
            sender_name = params[2] if len(params) >= 4 else "SHAMIIT Concierge"
            body_txt = params[3] if len(params) >= 4 else (params[2] if len(params) >= 3 else "")
            if "'VISITOR'" in sql:
                sender_type, sender_name, body_txt = "VISITOR", params[2], params[3]
            elif "'AI'" in sql:
                sender_type, sender_name, body_txt = "AI", params[2], params[3]
            elif "'SYSTEM'" in sql:
                sender_type, sender_name, body_txt = "SYSTEM", "SHAMIIT Concierge", params[2]
            state["msgs"].append({
                "id": f"m-{len(state['msgs'])+1}",
                "sender_type": sender_type,
                "sender_name": sender_name,
                "body_text": body_txt,
                "created_at": datetime.now(timezone.utc),
            })
            return []
        if "UPDATE public.live_chat_conversations" in sql:
            state["handover_status"] = "WAITING_FOR_AGENT"
            state["mode"] = "HYBRID"
            state["ring_status"] = "RINGING"
            return []
        return []

    async def fake_exec_one(sql, params=None):
        s = sql.lower()
        if "insert into public.live_chat_visitors" in s:
            return {"id": "vis-1", "session_token": "tok-secret-123"}
        if "insert into public.live_chat_conversations" in s:
            return {
                "id": "conv-1",
                "institute_id": "00000000-0000-0000-0000-000000000001",
                "visitor_id": "vis-1",
                "reference_number": "SHM-LC-100001",
                "status": "Open",
                "mode": "AI_ONLY",
                "handover_status": "AI_ACTIVE",
                "assigned_agent_id": None,
                "assigned_agent_name": None,
                "source_page": "/",
                "created_at": datetime.now(timezone.utc),
            }
        if "from public.live_chat_conversations" in s:
            return {
                "id": "conv-1",
                "institute_id": "00000000-0000-0000-0000-000000000001",
                "visitor_id": "vis-1",
                "reference_number": "SHM-LC-100001",
                "status": "Open",
                "mode": state["mode"],
                "handover_status": state["handover_status"],
                "assigned_agent_id": None,
                "assigned_agent_name": None,
                "source_page": "/",
                "session_token": "tok-secret-123",
                "visitor_name": "Riya",
                "visitor_email": "riya@example.com",
                "visitor_phone": "9999999999",
                "ring_status": state["ring_status"],
                "ring_expires_at": None,
                "ring_target_agent_ids": ["u-agent-1"],
            }
        if "insert into public.live_chat_messages" in s:
            if "'VISITOR'" in sql:
                sender_type, sender_name, body_txt = "VISITOR", params[2], params[3]
            elif "'AI'" in sql:
                sender_type, sender_name, body_txt = "AI", "Shami AI Concierge", params[2]
            else:
                sender_type, sender_name, body_txt = "SYSTEM", "SHAMIIT Concierge", params[2]
            state["msgs"].append({
                "id": f"m-{len(state['msgs'])+1}",
                "sender_type": sender_type,
                "sender_name": sender_name,
                "body_text": body_txt,
                "created_at": datetime.now(timezone.utc),
            })
            return {"id": state["msgs"][-1]["id"]}
        return None

    async def fake_eval_avail(*_a, **_k):
        return {
            "support_available": True,
            "availability_status": "ONLINE",
            "reason": "Support desk open",
            "working_hours_text": "09:00 AM - 09:00 PM IST",
            "timezone": "Asia/Kolkata",
            "selected_agent_ids": ["u-agent-1"],
            "ring_all_selected_agents": True,
            "ring_timeout_seconds": 120,
        }

    async def fake_call_sp(name, *_a, **_k):
        if name == "fn_lc_get_ai_chat_context":
            return {"history": list(state["msgs"])}
        if name == "fn_lc_request_human_handover":
            state["handover_status"] = "WAITING_FOR_AGENT"
            state["mode"] = "HYBRID"
            return {"success": True, "reference_number": "SHM-LC-100001"}
        if name == "fn_lc_start_conversation_ring":
            state["ring_status"] = "RINGING"
            return {"ring_started_at": datetime.now(timezone.utc).isoformat(), "ring_expires_at": datetime.now(timezone.utc).isoformat()}
        return {}

    async def fake_broadcast_inbox(iid, ev):
        inbox_events.append((iid, ev))

    async def fake_ai_reply(**_k):
        yield {"type": "text", "content": "SHAMIIT delivers 10x partner margins and war-level regression security."}
        yield {"type": "done", "model_used": "Gemini/gemini-2.5-flash"}

    monkeypatch.setattr("app.services.domain_service.resolve_tenant_by_host", fake_resolve_host)
    monkeypatch.setattr(ops, "exec_sql", fake_exec_sql)
    monkeypatch.setattr(ops, "exec_one", fake_exec_one)
    monkeypatch.setattr(ops, "call_sp", fake_call_sp)
    monkeypatch.setattr(ops, "_build_master_public_catalog_facts", lambda: asyncio.sleep(0, result="Starter & Growth Partner Plans"))
    monkeypatch.setattr(lc, "_evaluate_support_availability", fake_eval_avail)
    monkeypatch.setattr(lc, "_notify_agents_in_app", lambda *a, **k: asyncio.sleep(0))
    monkeypatch.setattr(lc, "_schedule_ring_timeout", lambda *a, **k: asyncio.sleep(0))
    monkeypatch.setattr(lc.live_chat_ws_manager, "broadcast_conversation", lambda *a, **k: asyncio.sleep(0))
    monkeypatch.setattr(lc.live_chat_ws_manager, "broadcast_inbox", fake_broadcast_inbox)
    monkeypatch.setattr("app.services.langchain_agent.process_public_support_message", fake_ai_reply)

    client = TestClient(app)
    r1 = client.post("/api/public/live-chat", json={"message": "Tell me about SHAMIIT partner pricing", "visitor_name": "Riya"})
    assert r1.status_code == 200
    d1 = r1.json()["data"]
    assert all(m["sender_type"] in ("VISITOR", "AI", "AGENT", "SYSTEM") for m in d1["messages"])
    assert any(m["sender_type"] == "AI" and "10x" in m["body_text"] for m in d1["messages"])

    r2 = client.post(
        "/api/public/live-chat/conv-1/handover",
        json={"session_token": "tok-secret-123"},
    )
    assert r2.status_code == 200
    d2 = r2.json()["data"]
    assert d2["handover_status"] == "WAITING_FOR_AGENT"
    assert d2["ring_status"] == "RINGING"
    assert any(ev[1].get("type") == "handover_ring_start" for ev in inbox_events)

    # AI MUST continue replying while conversation is waiting/ringing for an engineer
    r3 = client.post(
        "/api/public/live-chat",
        json={"conversation_id": "conv-1", "session_token": "tok-secret-123", "message": "How fast can we launch?"},
    )
    assert r3.status_code == 200
    d3 = r3.json()["data"]
    assert len([m for m in d3["messages"] if m["sender_type"] == "AI"]) >= 2


def test_master_kb_seed_bulk_and_test_retrieval_with_simulate_ai(monkeypatch):
    from app.api import live_chat as lc
    from app.middleware.auth import get_current_user

    calls = []
    exec_calls = []

    async def fake_call_sp(name, casts="", params=()):
        calls.append((name, params))
        if name == "fn_lc_admin_seed_recommended_kb":
            return {"success": True, "portal_scope": "master", "added_count": 7, "total_count": 7}
        if name == "fn_lc_public_search_knowledge":
            return [
                {
                    "id": "kb-m1",
                    "title": "B2B Partner Program — 10x Resale Margin & Cost Economics",
                    "category": "Partner Program",
                    "content_type": "FAQ",
                    "is_public": True,
                    "portal_scope": "master",
                    "summary": "Low-cost B2B partner licensing with up to 10x resale margins.",
                    "content": "Partners procure SHAMIIT plans at wholesale and resell at up to 10x margin.",
                    "score": 0.92,
                }
            ]
        if name == "fn_lc_admin_get_config":
            return {"draft_config": {"ai": {"assistant_name": "Shami AI Concierge"}}}
        return {"success": True}

    async def fake_exec_sql(sql, params=(), fetch=True):
        exec_calls.append((sql, params))
        return []

    async def fake_ai_reply(**_k):
        yield {"type": "text", "content": "Partners unlock wholesale slabs and resell at up to 10x margin."}
        yield {"type": "done", "model_used": "Gemini/gemini-2.5-flash"}

    monkeypatch.setattr(lc, "call_sp", fake_call_sp)
    monkeypatch.setattr(lc, "exec_sql", fake_exec_sql)
    monkeypatch.setattr(lc, "_resolve_effective_institute_or_default", lambda _u: asyncio.sleep(0, result="00000000-0000-0000-0000-000000000001"))
    monkeypatch.setattr(lc, "_write_lc_audit_log", lambda *a, **k: asyncio.sleep(0))
    monkeypatch.setattr("app.routers.operations._build_master_public_catalog_facts", lambda: asyncio.sleep(0, result="Master Plans"))
    monkeypatch.setattr(lc, "process_public_support_message", fake_ai_reply)

    app.dependency_overrides[get_current_user] = lambda: {
        "id": "u-master-1",
        "is_system_root": True,
        "role": "platform_owner",
        "institute_id": "00000000-0000-0000-0000-000000000001",
    }
    try:
        client = TestClient(app)
        rs = client.post("/api/live-chat/admin/knowledge-base/seed-recommended")
        assert rs.status_code == 200
        assert rs.json()["added_count"] == 7
        assert any(c[0] == "fn_lc_admin_seed_recommended_kb" for c in calls)

        rb = client.post(
            "/api/live-chat/admin/knowledge-base/bulk-action",
            json={"ids": ["kb-1", "kb-2"], "action": "publish"},
        )
        assert rb.status_code == 200
        assert rb.json()["updated"] == 2
        assert any("STATUS = 'PUBLISHED'" in s.upper() for s, _ in exec_calls)

        rt = client.post(
            "/api/live-chat/admin/knowledge-base/test-retrieval",
            json={"query": "10x partner margin pricing", "simulate_ai": True},
        )
        assert rt.status_code == 200
        body = rt.json()
        assert body["portal_scope"] == "master"
        assert len(body["matches"]) == 1
        assert "10x margin" in (body["ai_preview"] or "")
    finally:
        app.dependency_overrides.pop(get_current_user, None)

