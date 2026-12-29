import asyncio
from fastapi.testclient import TestClient

from app.core.platform_security import get_platform_user
from app.main import app
from app.services.db_pool import exec_sql


def test_master_messaging_full_crud_attachments_groups_blocks_and_is_me():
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
    assert len(users) >= 2, "Need at least 2 active non-test platform_users in Master DB"
    u1, u2 = users[0], users[1]

    actor1 = {
        "id": str(u1["id"]),
        "email": u1["email"],
        "full_name": u1["full_name"] or "Master User 1",
        "is_platform_user": True,
        "is_platform_owner": True,
        "all_institutes_scope": True,
        "permissions": ["*"],
        "roles": [{"name": "platform_owner"}],
    }
    actor2 = {
        "id": str(u2["id"]),
        "email": u2["email"],
        "full_name": u2["full_name"] or "Master User 2",
        "is_platform_user": True,
        "is_platform_owner": False,
        "all_institutes_scope": True,
        "permissions": ["*"],
        "roles": [{"name": "platform_support"}],
    }

    app.dependency_overrides[get_platform_user] = lambda: actor1
    client = TestClient(app)

    dm_thread_id = None
    grp_id = None
    try:
        # 1. Users search excludes synthetic test users & excludes caller
        srch = client.get("/api/platform/compat/users/search?q=")
        assert srch.status_code == 200 and srch.json()["success"]
        found_users = srch.json()["data"]["users"]
        assert all(not u["email"].endswith("@shamiit.test") for u in found_users)
        assert any(u["id"] == actor2["id"] for u in found_users)

        # 2. Upload PNG image & PDF document
        up_png = client.post(
            "/api/platform/compat/messages/upload",
            files={"file": ("photo.png", b"\x89PNG\r\n\x1a\nfakeimg", "image/png")},
        )
        assert up_png.status_code == 200 and up_png.json()["success"], up_png.text
        png_meta = up_png.json()["data"]
        assert png_meta["filename"] == "photo.png" and png_meta["file_size"] > 0

        # 3. Send DM + image attachment from actor1 -> actor2
        s1 = client.post(
            "/api/platform/compat/messages/send",
            json={
                "receiver_id": actor2["id"],
                "content": "Check this PNG",
                "message_type": "image",
                "attachment_url": png_meta["url"],
                "file_name": png_meta["filename"],
                "file_size": png_meta["file_size"],
            },
        )
        assert s1.status_code == 200 and s1.json()["success"], s1.text
        dm_thread_id = s1.json()["thread_id"]
        m1 = s1.json()["data"]["message"]
        assert m1["attachment_url"] == png_meta["url"]
        assert m1["file_name"] == "photo.png"
        assert m1["message_type"] == "image"

        # 4. Sender view: is_me == True (right side)
        chat1 = client.get(f"/api/platform/compat/messages/chat?chat_id={actor2['id']}").json()["data"]["messages"]
        assert any(m["id"] == m1["id"] and m["is_me"] is True and m["sender_id"] == actor1["id"] for m in chat1)

        # 5. Recipient view: unread count == 1 before reading, is_me == False (left side), clears unread after reading
        app.dependency_overrides[get_platform_user] = lambda: actor2
        convs2 = client.get("/api/platform/compat/messages").json()["data"]["conversations"]
        matched_c2 = [c for c in convs2 if c["id"] == dm_thread_id]
        assert matched_c2 and matched_c2[0]["unread_count"] >= 1
        chat2 = client.get(f"/api/platform/compat/messages/chat?chat_id={dm_thread_id}").json()["data"]["messages"]
        assert any(m["id"] == m1["id"] and m["is_me"] is False and m["sender_id"] == actor1["id"] for m in chat2)
        convs2_after = client.get("/api/platform/compat/messages").json()["data"]["conversations"]
        assert [c for c in convs2_after if c["id"] == dm_thread_id][0]["unread_count"] == 0

        # 6. React, Pin, Contact Details (accepts both peer_id & thread_id)
        assert client.post("/api/platform/compat/messages/react", json={"message_id": m1["id"], "emoji": "🚀"}).status_code == 200
        assert client.post("/api/platform/compat/messages/pin", json={"message_id": m1["id"], "is_pinned": True}).status_code == 200
        cd = client.get(f"/api/platform/compat/messages/contact-details/{dm_thread_id}").json()["data"]
        assert cd.get("email") == actor1["email"]

        # 7. Group CRUD: create -> members -> send -> update -> leave/delete
        app.dependency_overrides[get_platform_user] = lambda: actor1
        gc = client.post("/api/platform/compat/groups/create", json={"name": "__e2e_master_grp__", "description": "QA", "member_ids": [actor2["id"]]})
        assert gc.status_code == 200 and gc.json()["success"], gc.text
        grp_id = gc.json()["data"]["group"]["id"]
        mems = client.get(f"/api/platform/compat/groups/{grp_id}/members").json()["data"]["members"]
        assert len(mems) == 2
        gs = client.post("/api/platform/compat/messages/send", json={"group_id": grp_id, "content": "Group ping"})
        assert gs.status_code == 200 and gs.json()["success"]
        gu = client.put(f"/api/platform/compat/groups/{grp_id}", json={"name": "__e2e_master_grp_v2__"})
        assert gu.status_code == 200 and gu.json()["data"]["group"]["name"] == "__e2e_master_grp_v2__"

        # 8. Block -> blocked list -> send rejected 403 -> Unblock
        blk = client.post(f"/api/platform/compat/users/{actor2['id']}/block")
        assert blk.status_code == 200
        blkd = client.get("/api/platform/compat/users/blocked").json()["data"]["blocked_ids"]
        assert actor2["id"] in blkd
        s_blk = client.post("/api/platform/compat/messages/send", json={"receiver_id": actor2["id"], "content": "Should block"})
        assert s_blk.status_code == 403
        ublk = client.post(f"/api/platform/compat/users/{actor2['id']}/unblock")
        assert ublk.status_code == 200

        # 9. Clear chat per-user + Delete message
        clr = client.post("/api/platform/compat/messages/clear", json={"chat_id": dm_thread_id})
        assert clr.status_code == 200
        assert client.delete(f"/api/platform/compat/messages/{m1['id']}").status_code == 200
        assert client.delete(f"/api/platform/compat/groups/{grp_id}").status_code == 200
    finally:
        async def _clean():
            await exec_sql("DELETE FROM public.platform_blocked_users WHERE blocker_id = %s::uuid AND blocked_id = %s::uuid;", (actor1["id"], actor2["id"]), fetch=False)
            for tid in (x for x in (dm_thread_id, grp_id) if x):
                await exec_sql("DELETE FROM public.platform_message_threads WHERE id = %s::uuid;", (tid,), fetch=False)

        asyncio.run(_clean())
        app.dependency_overrides.clear()
