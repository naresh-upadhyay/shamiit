"""
Universal Uploaded File Reader for SHAMIIT AI Chat
==================================================
Extracts structured text and tabular rows from any uploaded file (`doc_b64` + `doc_name`)
or image (`image_b64`):
  - Excel (.xlsx, .xls)
  - CSV / TSV (.csv, .tsv)
  - PDF (.pdf)
  - Word (.docx)
  - PowerPoint (.pptx)
  - JSON, XML, YAML, Markdown, HTML, TXT, and source code files
  - Images (.png, .jpg, .jpeg, .webp) via vision_service
"""

from __future__ import annotations

import base64
import csv
import io
import json
import os
from typing import Any, Dict, List, Optional


async def extract_uploaded_file(
    doc_b64: Optional[str] = None,
    doc_name: Optional[str] = None,
    image_b64: Optional[str] = None,
) -> Dict[str, Any]:
    """Decode and extract text/rows from any uploaded document or image."""
    results: List[str] = []
    file_name = os.path.basename(str(doc_name or "uploaded_file").strip()) or "uploaded_file"
    ext = os.path.splitext(file_name)[1].lower().lstrip(".")

    if doc_b64:
        raw_b64 = str(doc_b64).strip()
        if "," in raw_b64 and raw_b64.lower().startswith("data:"):
            raw_b64 = raw_b64.split(",", 1)[1]
        try:
            raw_bytes = base64.b64decode(raw_b64)
        except Exception as e:
            return {"success": False, "filename": file_name, "error": f"Invalid base64 file payload: {e}"}

        if len(raw_bytes) > 20 * 1024 * 1024:
            return {"success": False, "filename": file_name, "error": "Uploaded file exceeds 20MB limit."}

        try:
            if ext in ("xlsx", "xlsm", "xls"):
                import openpyxl

                wb = openpyxl.load_workbook(io.BytesIO(raw_bytes), read_only=True, data_only=True)
                sheet_blocks = []
                for sname in wb.sheetnames[:5]:
                    ws = wb[sname]
                    rows = []
                    for idx, row in enumerate(ws.iter_rows(values_only=True)):
                        if idx >= 200:
                            rows.append(["... (truncated at 200 rows) ..."])
                            break
                        if any(c is not None and str(c).strip() != "" for c in row):
                            rows.append(["" if c is None else str(c) for c in row])
                    if rows:
                        headers = rows[0]
                        if len(rows) > 1:
                            structured = [
                                {headers[i] if i < len(headers) and headers[i] else f"col_{i+1}": r[i] for i in range(len(r))}
                                for r in rows[1:]
                            ]
                            sheet_blocks.append(f"Sheet '{sname}' ({len(structured)} rows):\n{json.dumps(structured, ensure_ascii=False)}")
                        else:
                            sheet_blocks.append(f"Sheet '{sname}': {json.dumps(rows, ensure_ascii=False)}")
                results.append("\n\n".join(sheet_blocks) or "(Empty Excel workbook)")

            elif ext in ("csv", "tsv"):
                text = raw_bytes.decode("utf-8-sig", errors="replace")
                delim = "\t" if ext == "tsv" else ","
                reader = list(csv.reader(io.StringIO(text), delimiter=delim))
                if reader:
                    headers = reader[0]
                    data_rows = reader[1:201]
                    if data_rows:
                        structured = [
                            {headers[i] if i < len(headers) and headers[i] else f"col_{i+1}": r[i] for i in range(len(r))}
                            for r in data_rows
                        ]
                        results.append(f"CSV '{file_name}' ({len(data_rows)} rows):\n{json.dumps(structured, ensure_ascii=False)}")
                    else:
                        results.append(f"CSV '{file_name}' headers: {headers}")
                else:
                    results.append("(Empty CSV file)")

            elif ext == "pdf":
                from pypdf import PdfReader

                reader = PdfReader(io.BytesIO(raw_bytes))
                pages_txt = []
                for idx, page in enumerate(reader.pages[:30], start=1):
                    ptxt = (page.extract_text() or "").strip()
                    if ptxt:
                        pages_txt.append(f"--- Page {idx} ---\n{ptxt}")
                results.append("\n\n".join(pages_txt) or "(No extractable text found in PDF)")

            elif ext == "docx":
                from docx import Document

                doc = Document(io.BytesIO(raw_bytes))
                parts = [p.text.strip() for p in doc.paragraphs if p.text and p.text.strip()]
                for t_idx, tbl in enumerate(doc.tables[:10], start=1):
                    t_rows = [[c.text.strip() for c in row.cells] for row in tbl.rows[:100]]
                    if t_rows:
                        parts.append(f"[Table {t_idx}]\n{json.dumps(t_rows, ensure_ascii=False)}")
                results.append("\n\n".join(parts) or "(Empty Word document)")

            elif ext == "pptx":
                from pptx import Presentation

                prs = Presentation(io.BytesIO(raw_bytes))
                slides_txt = []
                for idx, slide in enumerate(prs.slides[:40], start=1):
                    texts = [sh.text.strip() for sh in slide.shapes if hasattr(sh, "text") and sh.text.strip()]
                    if texts:
                        slides_txt.append(f"--- Slide {idx} ---\n" + "\n".join(texts))
                results.append("\n\n".join(slides_txt) or "(Empty PowerPoint presentation)")

            elif ext in ("png", "jpg", "jpeg", "webp"):
                if not image_b64:
                    image_b64 = raw_b64
            else:
                decoded = raw_bytes.decode("utf-8-sig", errors="replace").strip()
                results.append(decoded[:24000] if decoded else "(Empty text file)")
        except Exception as exc:
            results.append(f"(Failed to parse '{file_name}' as .{ext}: {exc})")

    if image_b64:
        try:
            from app.services.vision_service import analyze_image

            vis = await analyze_image(image_b64, "Extract all text, tables, names, emails, and details visible in this image.")
            if vis and not str(vis).startswith("Image analysis error:"):
                results.append(f"[Image Analysis]\n{vis}")
            else:
                results.append(f"[Image Attached] ({vis})")
        except Exception as exc:
            results.append(f"[Image Attached] (Vision analysis unavailable: {exc})")

    combined = "\n\n".join(r for r in results if r).strip()
    return {
        "success": True,
        "filename": file_name,
        "file_type": ext or ("image" if image_b64 else "text"),
        "content": combined,
    }
