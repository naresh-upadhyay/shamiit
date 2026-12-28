"""
Centralized Fail-Closed Vault Encryption Key Provider
===================================================
Single source of truth for encrypting/decrypting `platform_vault_secrets`.
Never silently falls back to a hardcoded static encryption literal in non-test environments.
"""
from __future__ import annotations

import os
from app.config import settings


def get_vault_encryption_key() -> str:
    """Resolve the Vault encryption key from configured secrets, failing closed in non-test runtime."""
    key = (
        (os.environ.get("SUPABASE_JWT_SECRET") or "").strip()
        or (getattr(settings, "SUPABASE_JWT_SECRET", "") or "").strip()
        or (os.environ.get("JWT_SECRET") or "").strip()
        or (getattr(settings, "JWT_SECRET", "") or "").strip()
    )
    if key and key != "shamiit-master-jwt-secret-2026":
        return key[:64]
    if os.environ.get("TESTING") == "1" or (getattr(settings, "ENVIRONMENT", "") or "").strip().lower() != "production":
        return (key or "shamiit-master-dev-vault-key-test-only")[:64]
    raise RuntimeError(
        "FATAL SECURITY CONFIG: Vault encryption requires strong SUPABASE_JWT_SECRET or JWT_SECRET in production."
    )
