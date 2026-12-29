import asyncio
from fastapi.testclient import TestClient

from app.core.platform_security import get_platform_user
from app.main import app
from app.services.db_pool import exec_sql


def test_master_webrtc_calls_ws_signal_and_history_e2e():
    async def _load():
        return await exec_sql(
            """
            SELECT id, email, full_name
            FROM public.platform_users
            WHERE deleted_at IS NULL
              AND lower(status) = 'active'
              AND lower(email) NOT LIKE %s
            ORDER BY created_at ASC
            LIMIT 2;
            """,
            ("%@shamiit.test",),
        )

    users = asyncio.run(_load())
    assert len(users) >= 2, "Need 2 active platform_users in Master DB"
    u1, u2 = users[0], users[1]

    actor1 = {
        "id": str(u1["id"]),
        "email": u1["email"],
        "full_name": u1["full_name"] or "Master Caller",
        "is_platform_user": True,
        "is_platform_owner": True,
        "all_institutes_scope": True,
        "permissions": ["*"],
        "roles": [{"name": "platform_owner"}],
    }
    actor2 = {
        "id": str(u2["id"]),
        "email": u2["email"],
        "full_name": u2["full_name"] or "Master Callee",
        "is_platform_user": True,
        "is_platform_owner": False,
        "all_institutes_scope": True,
        "permissions": ["*"],
        "roles": [{"name": "platform_support"}],
    }

    session_id = None
    client = TestClient(app)
    try:
        app.dependency_overrides[get_platform_user] = lambda: actor2
        with client.websocket_connect("/api/ws/calls") as ws_callee:
            hello2 = ws_callee.receive_json()
            assert hello2["type"] == "connected" and hello2["user_id"] == actor2["id"]

            ws_callee.send_json({"type": "ping"})
            assert ws_callee.receive_json()["type"] == "pong"

            app.dependency_overrides[get_platform_user] = lambda: actor1
            with client.websocket_connect("/api/ws/calls") as ws_caller:
                hello1 = ws_caller.receive_json()
                assert hello1["type"] == "connected" and hello1["user_id"] == actor1["id"]

                init_resp = client.post("/api/calls/initiate", json={"callee_id": actor2["id"], "call_type": "audio"})
                assert init_resp.status_code == 200 and init_resp.json()["success"], init_resp.text
                session_id = init_resp.json()["session_id"]
                assert "iceServers" in init_resp.json()["ice_config"]

                ws_caller.send_json({
                    "type": "call_offer",
                    "session_id": session_id,
                    "callee_id": actor2["id"],
                    "call_type": "audio",
                    "sdp": {"type": "offer", "sdp": "v=0\r\nmaster-offer"},
                })
                offer = ws_callee.receive_json()
                assert offer["type"] == "call_offer" and offer["caller_id"] == actor1["id"]

                assert client.post(
                    "/api/calls/signal",
                    json={
                        "type": "ice_candidate",
                        "session_id": session_id,
                        "to": [actor2["id"]],
                        "candidate": {"candidate": "candidate:1 1 UDP 2130706431 1.2.3.4 1234 typ host", "sdpMid": "0", "sdpMLineIndex": 0},
                    },
                ).json()["delivered"] >= 1
                assert ws_callee.receive_json()["type"] == "ice_candidate"

                app.dependency_overrides[get_platform_user] = lambda: actor2
                ws_callee.send_json({
                    "type": "call_answer",
                    "session_id": session_id,
                    "caller_id": actor1["id"],
                    "to": [actor1["id"]],
                    "sdp": {"type": "answer", "sdp": "v=0\r\nmaster-answer"},
                })
                assert ws_caller.receive_json()["type"] == "call_answer"

                assert client.put(f"/api/calls/{session_id}/status", json={"status": "answered"}).status_code == 200
                assert client.put(f"/api/calls/{session_id}/status", json={"status": "ended"}).status_code == 200
                hist = client.get("/api/calls/history").json()["data"]["calls"]
                assert any(c["id"] == session_id and c["status"] == "ended" for c in hist)
    finally:
        async def _clean():
            if session_id:
                await exec_sql("DELETE FROM public.platform_call_sessions WHERE id = %s::uuid;", (session_id,), fetch=False)

        asyncio.run(_clean())
        app.dependency_overrides.clear()
