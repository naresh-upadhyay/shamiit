"""
End-to-End Tests: User Management Stats Consistency & Multi-User Document Uploads/Sharing
=========================================================================================
Verifies:
  1. User Management stats (`/api/platform/compat/auth/users/stats`) exclude soft-deleted users
     (`deleted_at IS NOT NULL`) and match the active directory + `?status=Inactive` filter counts
     and `role_breakdown`.
  2. Document users search (`GET /api/documents/users/search`) returns ALL active users across
     `profiles`, `platform_users`, `master_users`, and `central_identity_memberships` for the
     active organization (zero cross-org leak).
  3. Any non-owner platform user or partner member (even with NO pre-existing `public.profiles`
     row) can upload documents, create folders, upload into shared folders, share by User,
     By Role (label/code), and By Department, and view/download shared documents.
  4. `GET /api/documents/meta-options` returns corporate flags (`is_corporate=True`,
     `allow_class_share=False`) with zero school/class jargon for both HQ and Partner portals.
"""
from __future__ import annotations

import os
import secrets
import sys
import uuid
from pathlib import Path

from fastapi.testclient import TestClient

API_ROOT = Path(__file__).resolve().parents[1]
if str(API_ROOT) not in sys.path:
    sys.path.insert(0, str(API_ROOT))

os.environ.setdefault("TESTING", "1")

from app.main import app  # noqa: E402
from app.services.db_pool import exec_sql_sync  # noqa: E402
from tests.e2e_auth_helper import (  # noqa: E402
    owner_creds,
    purge_test_org_tree_sync,
)

_SCHOOL_TERMS = {
    "class/section",
    "student",
    "parent",
    "hostel",
    "transport manager",
    "librarian",
    "principal",
    "examination",
    "student_records",
    "teacher_shared",
}


def _assert_corporate_meta_clean(meta: dict) -> None:
    assert meta.get("is_corporate") is True, f"Expected corporate meta: {meta}"
    assert meta.get("allow_class_share") is False, f"Expected allow_class_share=False: {meta}"
    blob = repr(meta).lower()
    for term in _SCHOOL_TERMS:
        assert term not in blob, f"Unexpected school term '{term}' in corporate meta-options: {meta}"


def test_user_management_stats_exclude_soft_deleted_and_match_inactive_filter():
    suffix = secrets.token_hex(4)
    active_to_inactive_email = f"doc_stat_inact_{suffix}@shamiit.test"
    soft_deleted_email = f"doc_stat_del_{suffix}@shamiit.test"
    created_emails = [active_to_inactive_email, soft_deleted_email]

    try:
        with TestClient(app) as client:
            owner_email, owner_pw = owner_creds()
            login_res = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_pw},
            )
            assert login_res.status_code == 200, login_res.text
            owner_headers = {"Authorization": f"Bearer {login_res.json()['data']['token']}"}

            base_stats = client.get("/api/platform/compat/auth/users/stats", headers=owner_headers)
            assert base_stats.status_code == 200, base_stats.text
            base_data = base_stats.json()["data"]

            base_list = client.get(
                "/api/platform/compat/auth/users?page=1&limit=200",
                headers=owner_headers,
            )
            assert base_list.status_code == 200, base_list.text
            base_users = base_list.json()["data"]
            assert base_data["total_users"] == len(base_users)

            # Create two users via compat user management API
            for email_addr, name in [
                (active_to_inactive_email, f"Inactive Sync Check {suffix}"),
                (soft_deleted_email, f"Deleted Sync Check {suffix}"),
            ]:
                cr = client.post(
                    "/api/platform/compat/auth/register",
                    headers=owner_headers,
                    json={
                        "full_name": name,
                        "email": email_addr,
                        "role": "PLATFORM_SUPPORT",
                        "department": "Platform Operations",
                    },
                )
                assert cr.status_code == 200, cr.text

            inact_uid_row = exec_sql_sync(
                "SELECT id::text AS id FROM public.platform_users WHERE LOWER(email) = %s LIMIT 1;",
                (active_to_inactive_email,),
            )
            assert inact_uid_row
            inact_uid = inact_uid_row[0]["id"]

            # Make one inactive (kept), soft-delete the other
            upd = client.put(
                f"/api/platform/compat/auth/users/{inact_uid}",
                headers=owner_headers,
                json={"full_name": f"Inactive Sync Check {suffix}", "role": "PLATFORM_SUPPORT", "status": "inactive"},
            )
            assert upd.status_code == 200, upd.text

            dele = client.delete(
                f"/api/platform/compat/auth/user/{soft_deleted_email}",
                headers=owner_headers,
            )
            assert dele.status_code == 200, dele.text

            after_stats_res = client.get(
                "/api/platform/compat/auth/users/stats",
                headers=owner_headers,
            )
            assert after_stats_res.status_code == 200, after_stats_res.text
            after_stats = after_stats_res.json()["data"]

            # Soft-deleted user must NOT count in total_users or inactive_users
            assert after_stats["total_users"] == base_data["total_users"] + 1
            assert after_stats["inactive_users"] == base_data["inactive_users"] + 1

            all_after_res = client.get(
                "/api/platform/compat/auth/users?page=1&limit=200",
                headers=owner_headers,
            )
            assert all_after_res.status_code == 200, all_after_res.text
            all_after_emails = {u["email"].lower() for u in all_after_res.json()["data"]}
            assert active_to_inactive_email in all_after_emails
            assert soft_deleted_email not in all_after_emails
            assert len(all_after_emails) == after_stats["total_users"]

            # Clicking "Inactive" filter MUST show the non-deleted inactive user and match stats count
            inact_res = client.get(
                "/api/platform/compat/auth/users?page=1&limit=200&status=Inactive",
                headers=owner_headers,
            )
            assert inact_res.status_code == 200, inact_res.text
            inact_users = inact_res.json()["data"]
            inact_emails = {u["email"].lower() for u in inact_users}
            assert active_to_inactive_email in inact_emails
            assert soft_deleted_email not in inact_emails
            assert len(inact_users) == after_stats["inactive_users"]
    finally:
        purge_test_org_tree_sync(emails=created_emails)


def test_non_owner_platform_user_upload_user_search_and_sharing_e2e():
    suffix = secrets.token_hex(4)
    hq_inst_id = "00000000-0000-0000-0000-000000000001"
    u1_email = f"doc_upl_{suffix}@shamiit.test"
    u2_email = f"doc_peer_{suffix}@shamiit.test"
    u1_pw = f"DocUpl#{suffix}9!"
    u2_pw = f"DocPeer#{suffix}9!"
    created_emails = [u1_email, u2_email]
    created_doc_ids: list[str] = []
    created_folder_ids: list[str] = []

    try:
        with TestClient(app) as client:
            owner_email, owner_pw = owner_creds()
            owner_login = client.post(
                "/api/auth/login",
                json={"email": owner_email, "password": owner_pw},
            )
            assert owner_login.status_code == 200, owner_login.text
            owner_headers = {"Authorization": f"Bearer {owner_login.json()['data']['token']}"}

            for email_addr, pwd, full_name, role_code, dept in [
                (u1_email, u1_pw, f"Platform Uploader {suffix}", "PLATFORM_SUPPORT", "Partner Success"),
                (u2_email, u2_pw, f"Platform Engineer {suffix}", "TECHNICAL_ADMIN", "Engineering"),
            ]:
                cr = client.post(
                    "/api/platform/compat/auth/register",
                    headers=owner_headers,
                    json={
                        "full_name": full_name,
                        "email": email_addr,
                        "password": pwd,
                        "role": role_code,
                        "department": dept,
                    },
                )
                assert cr.status_code == 200, cr.text

            u1_rows = exec_sql_sync(
                "SELECT id::text AS id FROM public.platform_users WHERE LOWER(email) = %s LIMIT 1;",
                (u1_email,),
            )
            u2_rows = exec_sql_sync(
                "SELECT id::text AS id FROM public.platform_users WHERE LOWER(email) = %s LIMIT 1;",
                (u2_email,),
            )
            assert u1_rows and u2_rows
            u1 = {"id": u1_rows[0]["id"], "full_name": f"Platform Uploader {suffix}"}
            u2 = {"id": u2_rows[0]["id"], "full_name": f"Platform Engineer {suffix}"}

            # Ensure neither non-owner user has a pre-existing row in public.profiles
            exec_sql_sync(
                "DELETE FROM public.profiles WHERE id IN (%s::uuid, %s::uuid) OR LOWER(email) = ANY(%s);",
                (u1["id"], u2["id"], created_emails),
                fetch=False,
            )

            # 1. Login as non-owner Uploader (u1) and Peer (u2)
            l1 = client.post("/api/auth/login", json={"email": u1_email, "password": u1_pw})
            assert l1.status_code == 200, l1.text
            u1_headers = {"Authorization": f"Bearer {l1.json()['data']['token']}"}

            l2 = client.post("/api/auth/login", json={"email": u2_email, "password": u2_pw})
            assert l2.status_code == 200, l2.text
            u2_headers = {"Authorization": f"Bearer {l2.json()['data']['token']}"}

            # 2. Corporate meta-options endpoint
            meta_res = client.get("/api/documents/meta-options", headers=u1_headers)
            assert meta_res.status_code == 200, meta_res.text
            _assert_corporate_meta_clean(meta_res.json()["data"])

            # 3. User search shows ALL active platform/profile users (even before u2 visits Documents)
            search_res = client.get("/api/documents/users/search?q=", headers=u1_headers)
            assert search_res.status_code == 200, search_res.text
            found_users = search_res.json()["data"]["users"]
            found_by_email = {u["email"].lower(): u for u in found_users}
            assert u1_email in found_by_email
            assert u2_email in found_by_email, f"Missing active platform user in search: {found_by_email.keys()}"

            # 4. Non-owner u1 uploads a document & creates a folder (must NOT throw FK error)
            up_res = client.post(
                "/api/documents/upload",
                headers=u1_headers,
                data={
                    "title": f"Partner SLA Draft {suffix}",
                    "description": "Uploaded by non-owner platform staff",
                    "category": "administrative",
                    "department": "Partner Success",
                    "tags": "sla,e2e",
                },
                files={"file": (f"sla_{suffix}.txt", b"SHAMIIT SLA Policy Content", "text/plain")},
            )
            assert up_res.status_code == 200, up_res.text
            doc1_id = up_res.json()["data"]["document"]["id"]
            created_doc_ids.append(doc1_id)

            fld_res = client.post(
                "/api/documents/folders",
                headers=u1_headers,
                json={"name": f"Engineering Collab {suffix}", "category": "administrative"},
            )
            assert fld_res.status_code == 200, fld_res.text
            fld_id = fld_res.json()["data"]["folder"]["id"]
            created_folder_ids.append(fld_id)

            # 5. u1 shares doc1 directly with u2 (using searched user id)
            u2_search_id = found_by_email[u2_email]["id"]
            sh_user = client.post(
                f"/api/documents/{doc1_id}/share",
                headers=u1_headers,
                json={
                    "share_type": "user",
                    "target_id": u2_search_id,
                    "target_name": u2["full_name"],
                    "permission_level": "Editor",
                    "allow_download": True,
                },
            )
            assert sh_user.status_code == 200, sh_user.text

            # 6. u1 uploads doc2 & shares By Role ("Technical Admin"), and doc3 & shares By Department ("Engineering")
            up2 = client.post(
                "/api/documents/upload",
                headers=u1_headers,
                data={"title": f"Tech Runbook {suffix}", "category": "compliance", "department": "Engineering"},
                files={"file": (f"runbook_{suffix}.txt", b"Runbook bytes", "text/plain")},
            )
            assert up2.status_code == 200, up2.text
            doc2_id = up2.json()["data"]["document"]["id"]
            created_doc_ids.append(doc2_id)

            sh_role = client.post(
                f"/api/documents/{doc2_id}/share",
                headers=u1_headers,
                json={
                    "share_type": "role",
                    "target_id": "Technical Admin",
                    "target_name": "Technical Admin",
                    "permission_level": "Viewer",
                    "allow_download": True,
                },
            )
            assert sh_role.status_code == 200, sh_role.text

            up3 = client.post(
                "/api/documents/upload",
                headers=u1_headers,
                data={"title": f"Eng Architecture {suffix}", "category": "templates", "department": "Engineering"},
                files={"file": (f"arch_{suffix}.txt", b"Arch bytes", "text/plain")},
            )
            assert up3.status_code == 200, up3.text
            doc3_id = up3.json()["data"]["document"]["id"]
            created_doc_ids.append(doc3_id)

            sh_dept = client.post(
                f"/api/documents/{doc3_id}/share",
                headers=u1_headers,
                json={
                    "share_type": "department",
                    "target_id": "Engineering",
                    "target_name": "Engineering",
                    "permission_level": "Viewer",
                    "allow_download": True,
                },
            )
            assert sh_dept.status_code == 200, sh_dept.text

            # 7. u1 shares folder as Editor with u2
            sh_fld = client.post(
                f"/api/documents/folders/{fld_id}/share",
                headers=u1_headers,
                json={
                    "share_type": "user",
                    "target_id": u2_search_id,
                    "target_name": u2["full_name"],
                    "permission_level": "Editor",
                    "allow_download": True,
                },
            )
            assert sh_fld.status_code == 200, sh_fld.text

            # 8. Peer u2 sees all 3 shared docs in `shared_with_me` + can download + upload into shared folder
            u2_shared = client.get("/api/documents?tab=shared_with_me&page_size=50", headers=u2_headers)
            assert u2_shared.status_code == 200, u2_shared.text
            shared_ids = {d["id"] for d in u2_shared.json()["data"]["documents"]}
            assert doc1_id in shared_ids, "Direct user share missing for recipient"
            assert doc2_id in shared_ids, "By Role share ('Technical Admin') missing for recipient"
            assert doc3_id in shared_ids, "By Department share ('Engineering') missing for recipient"

            dl_res = client.get(f"/api/documents/{doc1_id}/download", headers=u2_headers)
            assert dl_res.status_code == 200, dl_res.text

            # Check owner_id author filter works using both search ID and profiles ID
            filt_res = client.get(f"/api/documents?owner_id={u1['id']}&page_size=50", headers=u2_headers)
            assert filt_res.status_code == 200, filt_res.text
            assert doc1_id in {d["id"] for d in filt_res.json()["data"]["documents"]}

            # Upload inside shared folder as u2
            up_fld = client.post(
                "/api/documents/upload",
                headers=u2_headers,
                data={
                    "title": f"Peer Upload Inside Shared Folder {suffix}",
                    "category": "administrative",
                    "department": "Engineering",
                    "folder_id": fld_id,
                },
                files={"file": (f"peer_{suffix}.txt", b"Peer content", "text/plain")},
            )
            assert up_fld.status_code == 200, up_fld.text
            created_doc_ids.append(up_fld.json()["data"]["document"]["id"])

            # Check uploaded doc is visible to folder owner u1
            u1_all = client.get(f"/api/documents?folder_id={fld_id}&page_size=50", headers=u1_headers)
            assert u1_all.status_code == 200, u1_all.text
            assert up_fld.json()["data"]["document"]["id"] in {d["id"] for d in u1_all.json()["data"]["documents"]}
    finally:
        for did in created_doc_ids:
            exec_sql_sync("DELETE FROM public.user_documents WHERE id = %s::uuid;", (did,), fetch=False)
        for fid in created_folder_ids:
            exec_sql_sync("DELETE FROM public.document_folders WHERE id = %s::uuid;", (fid,), fetch=False)
        purge_test_org_tree_sync(emails=created_emails)


def test_partner_documents_corporate_options_and_tenant_isolation():
    suffix = secrets.token_hex(4)
    partner_id = None
    p_admin_email = f"part_adm_doc_{suffix}@example.org"
    p_member_email = f"part_mem_doc_{suffix}@example.org"
    pw = f"PartDoc#{suffix}9!"
    created_emails = [p_admin_email, p_member_email]
    created_doc_ids: list[str] = []
    domain = f"docs-{suffix}.shamiit-test.example"

    try:
        with TestClient(app) as client:
            owner_email, owner_pw = owner_creds()
            owner_login = client.post("/api/auth/login", json={"email": owner_email, "password": owner_pw})
            assert owner_login.status_code == 200, owner_login.text
            owner_headers = {"Authorization": f"Bearer {owner_login.json()['data']['token']}"}

            reg_partner = client.post(
                "/api/platform/institutes/register",
                headers=owner_headers,
                json={
                    "name": f"Partner Docs Org {suffix}",
                    "institute_code": f"PDOC{suffix[:4].upper()}",
                    "address": "Noida Sector 62",
                    "phone": "+919800003333",
                    "institute_email": p_admin_email,
                    "board": "IN-NORTH",
                    "admin_name": f"Partner Admin {suffix}",
                    "admin_email": p_admin_email,
                    "owner_password": pw,
                    "custom_domain": domain,
                    "plan_code": "starter_partner",
                    "billing_cycle": "trial",
                },
            )
            assert reg_partner.status_code in (200, 201), reg_partner.text
            p_reg = reg_partner.json().get("data", {})
            partner_id = p_reg.get("partner_id") or p_reg.get("institute_id") or p_reg.get("id")
            assert partner_id, reg_partner.text

            from app.core.security import create_access_token

            p_member_id = str(uuid.uuid4())
            exec_sql_sync(
                """
                INSERT INTO public.profiles (id, user_id, institute_id, email, full_name, role, department, status)
                VALUES (%s::uuid, %s, %s, %s, %s, 'PARTNER_SUPPORT', 'Partner Success', 'Active');
                """,
                (p_member_id, f"PRT-{suffix}", partner_id, p_member_email, f"Partner Member {suffix}"),
                fetch=False,
            )

            # Resolve Partner Admin canonical id from central_identities / profiles
            adm_ci = exec_sql_sync(
                """
                SELECT ci.id::text AS id
                FROM public.central_identities ci
                WHERE LOWER(ci.email) = %s
                LIMIT 1;
                """,
                (p_admin_email,),
            )
            p_adm_uid = adm_ci[0]["id"] if adm_ci else str(uuid.uuid4())

            mem_tok = create_access_token(
                {
                    "sub": p_member_id,
                    "email": p_member_email,
                    "full_name": f"Partner Member {suffix}",
                    "institute_id": partner_id,
                    "org_id": partner_id,
                    "role": "PARTNER_SUPPORT",
                    "department": "Partner Success",
                    "is_company_owner": False,
                    "is_platform_owner": False,
                }
            )
            adm_tok = create_access_token(
                {
                    "sub": p_adm_uid,
                    "email": p_admin_email,
                    "full_name": f"Partner Admin {suffix}",
                    "institute_id": partner_id,
                    "org_id": partner_id,
                    "role": "PARTNER_ADMIN",
                    "department": "Executive Leadership",
                    "is_company_owner": False,
                    "is_platform_owner": False,
                }
            )
            mem_headers = {"Authorization": f"Bearer {mem_tok}", "X-Institute-Id": partner_id}
            adm_headers = {"Authorization": f"Bearer {adm_tok}", "X-Institute-Id": partner_id}

            meta = client.get("/api/documents/meta-options", headers=mem_headers)
            assert meta.status_code == 200, meta.text
            _assert_corporate_meta_clean(meta.json()["data"])

            # Partner search must include both partner members (even if Partner Admin has no profiles row yet) and ZERO HQ users
            p_search = client.get("/api/documents/users/search?q=", headers=mem_headers)
            assert p_search.status_code == 200, p_search.text
            p_users = {u["email"].lower(): u for u in p_search.json()["data"]["users"]}
            assert p_admin_email in p_users, f"Partner admin missing from search: {p_users.keys()}"
            assert p_member_email in p_users
            assert "owner@shamiit.com" not in p_users, "HQ user leaked into Partner document search"
            p_admin_id = p_users[p_admin_email]["id"]

            # Partner member uploads and shares doc with Partner Admin
            up = client.post(
                "/api/documents/upload",
                headers=mem_headers,
                data={"title": f"Partner Contract {suffix}", "category": "compliance", "department": "Partner Success"},
                files={"file": (f"contract_{suffix}.txt", b"Partner contract body", "text/plain")},
            )
            assert up.status_code == 200, up.text
            pdoc_id = up.json()["data"]["document"]["id"]
            created_doc_ids.append(pdoc_id)

            sh = client.post(
                f"/api/documents/{pdoc_id}/share",
                headers=mem_headers,
                json={
                    "share_type": "user",
                    "target_id": p_admin_id,
                    "target_name": f"Partner Admin {suffix}",
                    "permission_level": "Viewer",
                },
            )
            assert sh.status_code == 200, sh.text

            adm_shared = client.get("/api/documents?tab=shared_with_me&page_size=20", headers=adm_headers)
            assert adm_shared.status_code == 200, adm_shared.text
            assert pdoc_id in {d["id"] for d in adm_shared.json()["data"]["documents"]}
    finally:
        for did in created_doc_ids:
            exec_sql_sync("DELETE FROM public.user_documents WHERE id = %s::uuid;", (did,), fetch=False)
        purge_test_org_tree_sync(
            org_ids=[partner_id] if partner_id else None,
            emails=created_emails,
            domains=[domain],
        )


def test_real_uploaded_documents_open_own_content_across_formats_and_invalidate_rooms():
    """
    E2E verification for opening uploaded documents in a new tab:
      - Two .docx uploads sharing the same generic filename ('Untitled document.docx') render their OWN
        real title, paragraphs, and embedded PNG image (never stale/dummy text or PK zip binary).
      - Uploading a new version invalidates the collab room so `/editor` renders the new version content.
      - Editing metadata title invalidates the collab room so `/editor` reflects the new title immediately.
      - PDF & PNG uploads serve exact real bytes via `/preview?token=...` and `/download?token=...`
        and embed `?token=` cleanly inside `/editor?token=...`.
    """
    import io
    import zipfile

    def _make_docx_bytes(heading: str, paragraph: str, with_png: bool = False) -> bytes:
        tiny_png = (
            b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
            b"\x08\x02\x00\x00\x00\x90wS\xde\x00\x00\x00\x0cIDATx\x9cc\xf8\xcf\xc0\x00\x00"
            b"\x03\x01\x01\x00\x18\xdd\x8d\xb0\x00\x00\x00\x00IEND\xaeB`\x82"
        )
        img_rels = (
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
            'Target="media/image1.png"/>'
        ) if with_png else ""
        drawing = (
            '<w:p><w:r><w:drawing><a:blip xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" r:embed="rId1"/></w:drawing></w:r></w:p>'
        ) if with_png else ""
        doc_xml = (
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
            f'<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>{heading}</w:t></w:r></w:p>'
            f"<w:p><w:r><w:t>{paragraph}</w:t></w:r></w:p>{drawing}"
            "</w:body></w:document>"
        )
        rels_xml = (
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            f'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">{img_rels}</Relationships>'
        )
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.writestr("[Content_Types].xml", '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/xml"/><Default Extension="png" ContentType="image/png"/></Types>')
            zf.writestr("_rels/.rels", '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"/>')
            zf.writestr("word/document.xml", doc_xml)
            zf.writestr("word/_rels/document.xml.rels", rels_xml)
            if with_png:
                zf.writestr("word/media/image1.png", tiny_png)
        return buf.getvalue()

    suffix = secrets.token_hex(4)
    domain = f"doc-open-{suffix}.example.test"
    admin_email = f"docadmin.{suffix}@example.test"
    pw = f"DocOpen#{suffix}9!"
    created_emails = [admin_email]
    created_doc_ids: list[str] = []
    partner_id = None

    try:
        with TestClient(app) as client:
            owner_email, owner_pw = owner_creds()
            owner_login = client.post("/api/auth/login", json={"email": owner_email, "password": owner_pw})
            assert owner_login.status_code == 200, owner_login.text
            owner_headers = {"Authorization": f"Bearer {owner_login.json()['data']['token']}"}

            reg_partner = client.post(
                "/api/platform/institutes/register",
                headers=owner_headers,
                json={
                    "name": f"Doc Open Org {suffix}",
                    "institute_code": f"DOPEN{suffix[:4].upper()}",
                    "address": "Noida Sector 62",
                    "phone": "+919800004444",
                    "institute_email": admin_email,
                    "board": "IN-NORTH",
                    "admin_name": f"Doc Admin {suffix}",
                    "admin_email": admin_email,
                    "owner_password": pw,
                    "custom_domain": domain,
                    "plan_code": "starter_partner",
                    "billing_cycle": "trial",
                },
            )
            assert reg_partner.status_code in (200, 201), reg_partner.text
            p_reg = reg_partner.json().get("data", {})
            partner_id = p_reg.get("partner_id") or p_reg.get("institute_id") or p_reg.get("id")
            assert partner_id, reg_partner.text

            adm_ci = exec_sql_sync(
                "SELECT id::text AS id FROM public.central_identities WHERE LOWER(email) = %s LIMIT 1;",
                (admin_email,),
            )
            adm_uid = adm_ci[0]["id"] if adm_ci else str(uuid.uuid4())
            from app.core.security import create_access_token
            admin_token = create_access_token(
                {
                    "sub": adm_uid,
                    "email": admin_email,
                    "full_name": f"Doc Admin {suffix}",
                    "institute_id": partner_id,
                    "org_id": partner_id,
                    "role": "PARTNER_ADMIN",
                    "department": "Engineering",
                    "is_company_owner": False,
                    "is_platform_owner": False,
                }
            )
            admin_headers = {"Authorization": f"Bearer {admin_token}", "X-Institute-Id": partner_id}

            docx_a = _make_docx_bytes("Alpha Spec Header", f"Unique Alpha Paragraph {suffix}", with_png=True)
            docx_b = _make_docx_bytes("Beta Policy Header", f"Unique Beta Paragraph {suffix}", with_png=False)
            pdf_bytes = b"%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n"
            png_bytes = (
                b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
                b"\x08\x02\x00\x00\x00\x90wS\xde\x00\x00\x00\x0cIDATx\x9cc\xf8\xcf\xc0\x00\x00"
                b"\x03\x01\x01\x00\x18\xdd\x8d\xb0\x00\x00\x00\x00IEND\xaeB`\x82"
            )

            up_a = client.post(
                "/api/documents/upload",
                headers=admin_headers,
                data={"title": "Testing document", "category": "my_uploads", "department": "Engineering"},
                files={"file": ("Untitled document.docx", docx_a, "application/vnd.openxmlformats-officedocument.wordprocessingml.document")},
            )
            assert up_a.status_code == 200, up_a.text
            doc_a_id = up_a.json()["data"]["document"]["id"]
            created_doc_ids.append(doc_a_id)

            up_b = client.post(
                "/api/documents/upload",
                headers=admin_headers,
                data={"title": "Shared testing document", "category": "my_uploads", "department": "Engineering"},
                files={"file": ("Untitled document.docx", docx_b, "application/vnd.openxmlformats-officedocument.wordprocessingml.document")},
            )
            assert up_b.status_code == 200, up_b.text
            doc_b_id = up_b.json()["data"]["document"]["id"]
            created_doc_ids.append(doc_b_id)

            up_pdf = client.post(
                "/api/documents/upload",
                headers=admin_headers,
                data={"title": f"Handbook {suffix}", "category": "policies", "department": "Engineering"},
                files={"file": ("handbook.pdf", pdf_bytes, "application/pdf")},
            )
            assert up_pdf.status_code == 200, up_pdf.text
            pdf_id = up_pdf.json()["data"]["document"]["id"]
            created_doc_ids.append(pdf_id)

            up_png = client.post(
                "/api/documents/upload",
                headers=admin_headers,
                data={"title": f"Poster {suffix}", "category": "general", "department": "Engineering"},
                files={"file": ("poster.png", png_bytes, "image/png")},
            )
            assert up_png.status_code == 200, up_png.text
            png_id = up_png.json()["data"]["document"]["id"]
            created_doc_ids.append(png_id)

            # Verify Doc A and Doc B open their own distinct content & title via ?token=
            ed_a = client.get(f"/api/documents/{doc_a_id}/editor?token={admin_token}")
            assert ed_a.status_code == 200
            assert f"Unique Alpha Paragraph {suffix}" in ed_a.text
            assert f"Unique Beta Paragraph {suffix}" not in ed_a.text
            assert "data:image/png;base64," in ed_a.text
            assert "PK\x03\x04" not in ed_a.text
            assert '<span class="doc-title" id="doc-title" title="Untitled document.docx">Testing document</span>' in ed_a.text

            ed_b = client.get(f"/api/documents/{doc_b_id}/editor?token={admin_token}")
            assert ed_b.status_code == 200
            assert f"Unique Beta Paragraph {suffix}" in ed_b.text
            assert f"Unique Alpha Paragraph {suffix}" not in ed_b.text
            assert '<span class="doc-title" id="doc-title" title="Untitled document.docx">Shared testing document</span>' in ed_b.text

            # New version upload must invalidate room and render v2 content
            docx_a_v2 = _make_docx_bytes("Alpha V2 Header", f"Updated Alpha V2 Body {suffix}")
            up_v2 = client.post(
                f"/api/documents/{doc_a_id}/versions",
                headers=admin_headers,
                data={"change_summary": "Upload v2"},
                files={"file": ("alpha_v2.docx", docx_a_v2, "application/vnd.openxmlformats-officedocument.wordprocessingml.document")},
            )
            assert up_v2.status_code == 200, up_v2.text
            ed_a_v2 = client.get(f"/api/documents/{doc_a_id}/editor?token={admin_token}")
            assert ed_a_v2.status_code == 200
            assert f"Updated Alpha V2 Body {suffix}" in ed_a_v2.text

            # Metadata rename must reflect in editor
            patch_res = client.patch(
                f"/api/documents/{doc_a_id}",
                headers=admin_headers,
                json={"title": f"Renamed Testing Doc {suffix}"},
            )
            assert patch_res.status_code == 200, patch_res.text
            ed_a_renamed = client.get(f"/api/documents/{doc_a_id}/editor?token={admin_token}")
            assert f"Renamed Testing Doc {suffix}" in ed_a_renamed.text

            # PDF and PNG preview/download via query token must return exact uploaded bytes
            prev_pdf = client.get(f"/api/documents/{pdf_id}/preview?token={admin_token}")
            assert prev_pdf.status_code == 200
            assert prev_pdf.content == pdf_bytes
            ed_pdf = client.get(f"/api/documents/{pdf_id}/editor?token={admin_token}")
            assert ed_pdf.status_code == 200
            assert f"/api/documents/{pdf_id}/preview?token=" in ed_pdf.text

            prev_png = client.get(f"/api/documents/{png_id}/preview?token={admin_token}")
            assert prev_png.status_code == 200
            assert prev_png.content == png_bytes

            # Collaborative Studio endpoints (/collab/info, /collab/comments, resolve, /collab/versions, /collab/share + /collab/shares)
            info_res = client.get(f"/api/documents/{doc_a_id}/collab/info?token={admin_token}")
            assert info_res.status_code == 200, info_res.text
            assert info_res.json()["access_level"] == "owner"

            c_add = client.post(
                f"/api/documents/{doc_a_id}/collab/comments?token={admin_token}",
                json={"comment_text": f"Need approval signature {suffix}", "quote_text": "Alpha V2"},
            )
            assert c_add.status_code == 200, c_add.text
            cid = c_add.json()["comment"]["id"]

            c_list = client.get(f"/api/documents/{doc_a_id}/collab/comments?token={admin_token}")
            assert c_list.status_code == 200
            assert any(c["id"] == cid and "Alpha V2" in c["quote_text"] for c in c_list.json()["comments"])

            c_res = client.patch(
                f"/api/documents/{doc_a_id}/collab/comments/{cid}/resolve?token={admin_token}",
                json={"resolved": True},
            )
            assert c_res.status_code == 200, c_res.text
            assert c_res.json()["comment"]["is_resolved"] is True

            ver_list = client.get(f"/api/documents/{doc_a_id}/collab/versions?token={admin_token}")
            assert ver_list.status_code == 200, ver_list.text
            assert len(ver_list.json()["versions"]) >= 1

            sh_create = client.post(
                f"/api/documents/{doc_a_id}/collab/share?token={admin_token}",
                json={"permission_level": "Commenter", "is_public": True},
            )
            assert sh_create.status_code == 200, sh_create.text
            share_url = sh_create.json()["share_url"]
            assert f"/api/documents/{doc_a_id}/editor?token=" in share_url
            share_tok = share_url.split("token=")[-1]

            # Guest public Commenter token can view info & post comments, cannot overwrite file
            guest_cm = client.post(
                f"/api/documents/{doc_a_id}/collab/comments?token={share_tok}",
                json={"comment_text": f"External commenter note {suffix}"},
            )
            assert guest_cm.status_code == 200, guest_cm.text
            guest_edit_denied = client.post(
                f"/api/documents/{doc_a_id}/collab/edit?token={share_tok}",
                json={"content": "<p>Unauthorized overwrite</p>"},
            )
            assert guest_edit_denied.status_code == 403

            sh_list = client.get(f"/api/documents/{doc_a_id}/collab/shares?token={admin_token}")
            assert sh_list.status_code == 200, sh_list.text
            assert len(sh_list.json()["shares"]) >= 1
    finally:
        for did in created_doc_ids:
            exec_sql_sync("DELETE FROM public.user_documents WHERE id = %s::uuid;", (did,), fetch=False)
        purge_test_org_tree_sync(
            org_ids=[partner_id] if partner_id else None,
            emails=created_emails,
            domains=[domain],
        )
