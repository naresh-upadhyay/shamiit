import asyncio
import base64
import os
import sys
import types
import uuid


def test_collab_version_snapshots_immutable_and_html_docx_preserves_div_and_img(tmp_path, monkeypatch):
    api_root = r"E:\SHAMIIT\shamiit\api"
    if api_root not in sys.path:
        sys.path.insert(0, api_root)
    monkeypatch.chdir(tmp_path)

    from app.api import collab_editor as ce
    from app.api import documents as docs_mod

    # 1. Verify _html_to_docx_file preserves <ul><li>, <div> lines, and standalone base64 <img>
    tiny_png_b64 = (
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )
    html_input = (
        "<ul><li>First preserved bug</li></ul>"
        "<div>Chrome div paragraph preserved</div>"
        f'<img src="data:image/png;base64,{tiny_png_b64}" />'
    )
    docx_out = tmp_path / "sample.docx"
    ce._html_to_docx_file(html_input, str(docx_out), "Bugs")
    assert docx_out.is_file() and docx_out.stat().st_size > 0
    parsed = ce.parse_file_to_sheets(str(docx_out), "DOCX", fallback_title="Bugs")
    rendered = parsed.get("content") or ""
    assert "First preserved bug" in rendered
    assert "Chrome div paragraph preserved" in rendered
    assert "data:image/" in rendered

    # 2. Verify _save_room_to_database creates separate immutable snapshot files per version
    doc_id = str(uuid.uuid4())
    inst_id = "00000000-0000-0000-0000-000000000001"
    user_id = "91000000-0000-0000-0000-000000000001"
    versions = []

    async def fake_call_sp(fn_name, arg_casts="", params=()):
        if fn_name == "fn_next_document_version_number":
            _, curr_ver = params
            mx = max([v["version_number"] for v in versions] + [int(curr_ver or 1)])
            return {"next_version": mx + 1}
        if fn_name == "sp_save_collaborative_document_version":
            versions.append({
                "id": str(params[1]),
                "version_number": int(params[2]),
                "storage_path": str(params[7]),
                "content": params[11],
            })
            return {"success": True, "version_number": int(params[2])}
        return None

    async def fake_resolve_actor(user, institute_id):
        return user_id

    async def fake_log(*args, **kwargs):
        return None

    monkeypatch.setattr(docs_mod, "call_sp", fake_call_sp)
    monkeypatch.setattr(docs_mod, "_resolve_doc_actor_id", fake_resolve_actor)
    monkeypatch.setattr(docs_mod, "log_document_activity", fake_log)
    monkeypatch.setattr(docs_mod, "_SUPABASE_STORAGE_DISABLED_UNTIL", 9e18)

    room = types.SimpleNamespace(
        doc_id=doc_id,
        institute_id=inst_id,
        doc_metadata={
            "id": doc_id,
            "title": "Bugs",
            "file_name": "Bugs.docx",
            "file_type": "DOCX",
            "mime_type": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "version_number": 1,
            "storage_path": f"assets/documents/{inst_id}/{doc_id}.docx",
        },
        data={"type": "document", "content": "<p>Important Version 2 Data (200 lines)</p>"},
        file_path=None,
        dirty=True,
    )
    res2 = asyncio.run(docs_mod._save_room_to_database(room, {"id": user_id, "full_name": "Naresh"}))
    assert res2["version"] == 2
    p2 = versions[0]["storage_path"]

    room.data["content"] = "<p>Version 3 Short Overwrite</p>"
    res3 = asyncio.run(docs_mod._save_room_to_database(room, {"id": user_id, "full_name": "Saksham"}))
    assert res3["version"] == 3
    p3 = versions[1]["storage_path"]

    assert p2 != p3
    parsed_v2 = ce.parse_file_to_sheets(os.path.join(tmp_path, p2), "DOCX")
    parsed_v3 = ce.parse_file_to_sheets(os.path.join(tmp_path, p3), "DOCX")
    assert "Important Version 2 Data" in parsed_v2.get("content", "")
    assert "Version 3 Short Overwrite" in parsed_v3.get("content", "")
