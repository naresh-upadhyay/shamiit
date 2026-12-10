"""Lightweight QR generation helper shared by TOTP 2FA and portal modules."""
from __future__ import annotations
import base64
import io
from typing import Optional


def generate_qr_bytes(text: Optional[str]) -> bytes:
    if not text:
        return b""
    try:
        import qrcode
        qr = qrcode.QRCode(
            version=1,
            error_correction=qrcode.constants.ERROR_CORRECT_M,
            box_size=8,
            border=2,
        )
        qr.add_data(text)
        qr.make(fit=True)
        img = qr.make_image(fill_color="black", back_color="white")
        buf = io.BytesIO()
        img.save(buf, format="PNG")
        return buf.getvalue()
    except Exception:
        return b""


def generate_qr_base64(text: Optional[str]) -> str:
    raw = generate_qr_bytes(text)
    if not raw:
        return ""
    return f"data:image/png;base64,{base64.b64encode(raw).decode('utf-8')}"
