"""
Supabase File Storage Router — Upload, List, Download URL & Delete via Supabase Storage API.
"""
from __future__ import annotations

import re
import secrets
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile

from app.core.security import get_current_user, record_audit_log
from app.services.db_pool import exec_one, exec_sql
from app.services.supabase_service import storage_delete_object, storage_upload_object

router = APIRouter(prefix="/api/storage", tags=["Supabase Storage"])

_ALLOWED_BUCKETS = {"master-assets", "partner-agreements", "avatars"}


def _safe_filename(name: str) -> str:
    clean = re.sub(r"[^a-zA-Z0-9._-]+", "_", (name or "file.bin").strip())
    return clean[:120] or "file.bin"


@router.get("/buckets")
async def list_storage_buckets(user: dict = Depends(get_current_user)):
    rows = await exec_sql(
        "SELECT id, name, public, file_size_limit, created_at FROM storage.buckets ORDER BY name;"
    )
    return {"success": True, "data": rows}


@router.get("/files")
async def list_storage_files(
    bucket: Optional[str] = None,
    partner_id: Optional[str] = None,
    category: Optional[str] = None,
    user: dict = Depends(get_current_user),
):
    clauses = ["1=1"]
    params: list = []
    if bucket:
        clauses.append("f.bucket = %s")
        params.append(bucket)
    if partner_id:
        clauses.append("f.partner_id = %s::uuid")
        params.append(partner_id)
    if category:
        clauses.append("f.category = %s")
        params.append(category)

    rows = await exec_sql(
        f"""
        SELECT f.id::text, f.bucket, f.object_path, f.original_filename,
               f.content_type, f.size_bytes, f.public_url, f.category,
               f.partner_id::text, p.company_name AS partner_name,
               u.full_name AS uploaded_by_name, f.created_at
        FROM public.master_storage_files f
        LEFT JOIN public.master_partners p ON p.id = f.partner_id
        LEFT JOIN public.master_users u ON u.id = f.uploaded_by
        WHERE {' AND '.join(clauses)}
        ORDER BY f.created_at DESC
        LIMIT 100;
        """,
        tuple(params),
    )
    return {"success": True, "data": rows}


@router.post("/upload")
async def upload_file_to_supabase(
    file: UploadFile = File(...),
    bucket: str = Form("master-assets"),
    category: str = Form("general"),
    partner_id: Optional[str] = Form(None),
    user: dict = Depends(get_current_user),
):
    target_bucket = bucket.strip() if bucket.strip() in _ALLOWED_BUCKETS else "master-assets"
    data = await file.read()
    if not data:
        raise HTTPException(status_code=400, detail="Uploaded file is empty")
    if len(data) > 50 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="File exceeds 50 MB limit")

    safe_name = _safe_filename(file.filename or "upload.bin")
    prefix = f"partners/{partner_id}" if partner_id else f"users/{user['id']}"
    object_path = f"{prefix}/{category}/{secrets.token_hex(6)}_{safe_name}"
    content_type = file.content_type or "application/octet-stream"

    try:
        await storage_upload_object(target_bucket, object_path, data, content_type)
    except Exception as exc:
        raise HTTPException(status_code=502, detail=str(exc))

    public_url = f"/storage/v1/object/public/{target_bucket}/{object_path}"
    row = await exec_one(
        """
        INSERT INTO public.master_storage_files
            (bucket, object_path, original_filename, content_type, size_bytes, public_url, category, partner_id, uploaded_by)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s::uuid, %s::uuid)
        RETURNING id::text, bucket, object_path, original_filename, content_type, size_bytes, public_url, category, partner_id::text, created_at;
        """,
        (
            target_bucket,
            object_path,
            file.filename or safe_name,
            content_type,
            len(data),
            public_url,
            category.strip(),
            partner_id or None,
            user["id"],
        ),
    )

    if category == "avatar":
        await exec_sql(
            "UPDATE public.master_users SET avatar_url = %s, updated_at = NOW() WHERE id = %s::uuid;",
            (public_url, user["id"]),
            fetch=False,
        )

    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="supabase_storage_upload",
        resource_type="storage_file",
        resource_id=row["id"],
        metadata={"bucket": target_bucket, "object_path": object_path, "size": len(data)},
    )
    return {"success": True, "data": row}


@router.delete("/files/{file_id}")
async def delete_storage_file(file_id: str, user: dict = Depends(get_current_user)):
    row = await exec_one(
        "SELECT id::text, bucket, object_path FROM public.master_storage_files WHERE id = %s::uuid;",
        (file_id,),
    )
    if not row:
        raise HTTPException(status_code=404, detail="File not found")

    await storage_delete_object(row["bucket"], row["object_path"])
    await exec_sql("DELETE FROM public.master_storage_files WHERE id = %s::uuid;", (file_id,), fetch=False)
    await record_audit_log(
        actor_id=user["id"],
        actor_email=user["email"],
        action="supabase_storage_delete",
        resource_type="storage_file",
        resource_id=file_id,
    )
    return {"success": True}
