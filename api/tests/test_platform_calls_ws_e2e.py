import asyncio
from fastapi.testclient import TestClient

from app.core.platform_security import get_platform_user
from app.main import app
from app.services.db_pool import exec_sql


def _recv_until(ws, expected_type: str):
    for _ in range(6):
        pkt = ws.receive_json()
        if pkt.get("type") == expected_type:
            return pkt
        assert pkt.get("type") == "signal_ack", f"Expected {expected_type} or signal_ack, got {pkt}"
    raise AssertionError(f"Did not receive {expected_type}")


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
                assert _recv_until(ws_caller, "call_answer")["type"] == "call_answer"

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


def test_master_real_jwt_hq_staff_alias_ringing_renegotiate_and_incoming_replay_e2e():
    """Verify real-JWT Master HQ calls work across master_users <-> platform_users aliases,
    even when all_institutes_scope=FALSE, including call_ringing, call_renegotiate,
    call_media_state, GET /api/calls/incoming replay, and full DB cleanup."""
    import uuid
    from app.core.security import create_access_token

    app.dependency_overrides.clear()
    uid_owner = str(uuid.uuid4())
    uid_staff = str(uuid.uuid4())
    mu_staff_id = str(uuid.uuid4())
    email_owner = f"call_owner_{uid_owner[:8]}@example.invalid"
    email_staff = f"call_staff_{uid_staff[:8]}@example.invalid"
    session_id = None

    async def _seed():
        for uid, email, name in (
            (uid_owner, email_owner, "Master Call Owner"),
            (uid_staff, email_staff, "Master Call Staff"),
        ):
            await exec_sql(
                """
                INSERT INTO auth.users (
                    id, instance_id, email, encrypted_password, email_confirmed_at,
                    raw_app_meta_data, raw_user_meta_data, aud, role, created_at, updated_at
                )
                VALUES (
                    %s::uuid, '00000000-0000-0000-0000-000000000000'::uuid, %s, 'test-hash', NOW(),
                    '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('full_name', %s::text),
                    'authenticated', 'authenticated', NOW(), NOW()
                ) ON CONFLICT (id) DO NOTHING;
                """,
                (uid, email, name),
                fetch=False,
            )
        await exec_sql(
            """
            INSERT INTO public.platform_users (id, email, full_name, status, is_platform_owner, all_institutes_scope)
            VALUES
              (%s::uuid, %s, 'Master Call Owner', 'active', FALSE, TRUE),
              (%s::uuid, %s, 'Master Call Staff', 'active', FALSE, FALSE);
            """,
            (uid_owner, email_owner, uid_staff, email_staff),
            fetch=False,
        )
        await exec_sql(
            """
            INSERT INTO public.master_users (id, email, password_hash, full_name, status, is_company_owner, auth_user_id)
            VALUES (%s::uuid, %s, 'test-hash-not-used', 'Master Call Staff', 'active', FALSE, %s::uuid);
            """,
            (mu_staff_id, email_staff, uid_staff),
            fetch=False,
        )

    asyncio.run(_seed())
    tok_owner = create_access_token(
        {
            "sub": uid_owner,
            "user_id": uid_owner,
            "email": email_owner,
            "full_name": "Master Call Owner",
            "is_platform_user": True,
            "is_platform_owner": False,
            "is_company_owner": True,
            "all_institutes_scope": True,
        }
    )
    tok_staff = create_access_token(
        {
            "sub": uid_staff,
            "user_id": uid_staff,
            "email": email_staff,
            "full_name": "Master Call Staff",
            "is_platform_user": True,
            "is_platform_owner": False,
            "is_company_owner": False,
            "all_institutes_scope": False,
        }
    )

    client = TestClient(app)
    try:
        # Both connect with REAL JWTs (no dependency_overrides!)
        with client.websocket_connect(f"/api/ws/calls?token={tok_staff}&mode=platform") as ws_staff:
            hello_s = ws_staff.receive_json()
            assert hello_s["type"] == "connected"
            assert hello_s["mode"] == "platform"
            assert hello_s["user_id"] == uid_staff

            with client.websocket_connect(f"/api/ws/calls?token={tok_owner}&mode=platform") as ws_owner:
                hello_o = ws_owner.receive_json()
                assert hello_o["type"] == "connected" and hello_o["user_id"] == uid_owner

                # Owner initiates call using master_users.id alias (NOT platform_users.id!)
                init_resp = client.post(
                    "/api/calls/initiate",
                    headers={"Authorization": f"Bearer {tok_owner}", "X-Portal-Mode": "platform"},
                    json={"callee_id": mu_staff_id, "call_type": "audio"},
                )
                assert init_resp.status_code == 200 and init_resp.json()["success"], init_resp.text
                session_id = init_resp.json()["session_id"]

                # Caller sends call_offer targeting mu_staff_id alias -> Staff WS receives it!
                ws_owner.send_json({
                    "type": "call_offer",
                    "session_id": session_id,
                    "callee_id": mu_staff_id,
                    "caller_name": "Master Call Owner",
                    "call_type": "audio",
                    "sdp": {"type": "offer", "sdp": "v=0\r\nreal-jwt-offer"},
                })
                offer = _recv_until(ws_staff, "call_offer")
                assert offer["type"] == "call_offer"
                assert offer["session_id"] == session_id
                assert offer["caller_id"] == uid_owner

                # Callee emits call_ringing -> Owner receives ringing confirmation
                ws_staff.send_json({
                    "type": "call_ringing",
                    "session_id": session_id,
                    "to": [uid_owner],
                })
                ringing = _recv_until(ws_owner, "call_ringing")
                assert ringing["type"] == "call_ringing" and ringing["session_id"] == session_id

                # Incoming replay endpoint returns pending offer for Staff before answer
                inc_resp = client.get(
                    "/api/calls/incoming",
                    headers={"Authorization": f"Bearer {tok_staff}", "X-Portal-Mode": "platform"},
                )
                assert inc_resp.status_code == 200, inc_resp.text
                incoming_items = inc_resp.json().get("calls") or []
                assert any(item.get("session_id") == session_id for item in incoming_items)

                # Staff answers, then renegotiates audio->video & broadcasts media state
                ws_staff.send_json({
                    "type": "call_answer",
                    "session_id": session_id,
                    "caller_id": uid_owner,
                    "to": [uid_owner],
                    "sdp": {"type": "answer", "sdp": "v=0\r\nreal-jwt-answer"},
                })
                assert _recv_until(ws_owner, "call_answer")["type"] == "call_answer"

                assert client.put(
                    f"/api/calls/{session_id}/status",
                    headers={"Authorization": f"Bearer {tok_staff}", "X-Portal-Mode": "platform"},
                    json={"status": "answered"},
                ).status_code == 200

                # Voice -> Video upgrade renegotiation + screen share media state
                ws_owner.send_json({
                    "type": "call_renegotiate",
                    "session_id": session_id,
                    "to": [mu_staff_id],
                    "call_type": "video",
                    "sdp": {"type": "offer", "sdp": "v=0\r\nvideo-upgrade"},
                })
                reneg = _recv_until(ws_staff, "call_renegotiate")
                assert reneg["type"] == "call_renegotiate" and reneg["call_type"] == "video"

                ws_staff.send_json({
                    "type": "call_renegotiate_answer",
                    "session_id": session_id,
                    "to": [uid_owner],
                    "sdp": {"type": "answer", "sdp": "v=0\r\nvideo-upgrade-ack"},
                })
                assert _recv_until(ws_owner, "call_renegotiate_answer")["type"] == "call_renegotiate_answer"

                ws_owner.send_json({
                    "type": "call_media_state",
                    "session_id": session_id,
                    "to": [mu_staff_id],
                    "is_muted": False,
                    "is_camera_off": False,
                    "is_screen_sharing": True,
                    "call_type": "video",
                })
                mstate = _recv_until(ws_staff, "call_media_state")
                assert mstate["type"] == "call_media_state" and mstate["is_screen_sharing"] is True

                ws_owner.send_json({"type": "call_hangup", "session_id": session_id, "to": [mu_staff_id]})
                assert _recv_until(ws_staff, "call_hangup")["type"] == "call_hangup"

                assert client.put(
                    f"/api/calls/{session_id}/status",
                    headers={"Authorization": f"Bearer {tok_owner}", "X-Portal-Mode": "platform"},
                    json={"status": "ended"},
                ).status_code == 200

                inc_after = client.get(
                    "/api/calls/incoming",
                    headers={"Authorization": f"Bearer {tok_staff}", "X-Portal-Mode": "platform"},
                ).json().get("calls") or []
                assert not any(item.get("session_id") == session_id for item in inc_after)
    finally:
        async def _cleanup():
            if session_id:
                await exec_sql("DELETE FROM public.platform_call_sessions WHERE id = %s::uuid;", (session_id,), fetch=False)
            await exec_sql("DELETE FROM public.master_users WHERE id = %s::uuid;", (mu_staff_id,), fetch=False)
            await exec_sql("DELETE FROM public.platform_users WHERE id = ANY(%s::uuid[]);", ([uid_owner, uid_staff],), fetch=False)
            await exec_sql("DELETE FROM auth.users WHERE id = ANY(%s::uuid[]);", ([uid_owner, uid_staff],), fetch=False)

        asyncio.run(_cleanup())
        app.dependency_overrides.clear()
