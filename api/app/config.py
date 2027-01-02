"""
SHAMIIT Master Control Plane & Enterprise Suite — Unified Configuration.
Reads `.env` cleanly for PostgreSQL, Redis, Supabase Kong/GoTrue/Storage, Vault, AI & LiveKit.
"""
from __future__ import annotations

import os
from functools import lru_cache
from pydantic import model_validator
from pydantic_settings import BaseSettings

HQ_INSTITUTE_ID = "00000000-0000-0000-0000-000000000001"


class Settings(BaseSettings):
    APP_NAME: str = "SHAMIIT Master Control Plane"
    APP_ENV: str = os.getenv("APP_ENV", "production")
    ENVIRONMENT: str = os.getenv("ENVIRONMENT", os.getenv("APP_ENV", "production"))
    DEBUG: bool = False
    APP_SECRET_KEY: str = os.getenv("APP_SECRET_KEY", "shamiit-master-secret-key-2026-change-in-prod-32c")
    SHAMIIT_HQ_INSTITUTE_ID: str = HQ_INSTITUTE_ID

    POSTGRES_HOST: str = os.getenv("POSTGRES_HOST", "master-db")
    POSTGRES_PORT: int = int(os.getenv("POSTGRES_PORT", "5432"))
    POSTGRES_DB: str = os.getenv("POSTGRES_DB", "postgres")
    POSTGRES_USER: str = os.getenv("POSTGRES_USER", "postgres")
    POSTGRES_PASSWORD: str = os.getenv("POSTGRES_PASSWORD", "")
    DATABASE_URL: str = os.getenv("DATABASE_URL", "")
    DIRECT_DATABASE_URL: str = os.getenv("DIRECT_DATABASE_URL", "")

    REDIS_HOST: str = os.getenv("REDIS_HOST", "master-redis")
    REDIS_PORT: int = int(os.getenv("REDIS_PORT", "6379"))
    REDIS_PASSWORD: str = os.getenv("REDIS_PASSWORD", "")
    REDIS_URL: str = os.getenv("REDIS_URL", "")

    JWT_SECRET: str = os.getenv("JWT_SECRET", os.getenv("SUPABASE_JWT_SECRET", "shamiit-master-jwt-secret-2026"))
    SUPABASE_JWT_SECRET: str = os.getenv("SUPABASE_JWT_SECRET", "")
    JWT_ALGORITHM: str = "HS256"
    JWT_EXPIRY_MINUTES: int = int(os.getenv("JWT_EXPIRY_MINUTES", "10080"))

    # Supabase / Kong / GoTrue / Storage
    SUPABASE_URL: str = os.getenv("SUPABASE_URL", "http://master-kong:8000")
    SUPABASE_PUBLIC_URL: str = os.getenv("SUPABASE_PUBLIC_URL", "http://localhost:56321")
    ANON_KEY: str = os.getenv("ANON_KEY", "")
    SERVICE_ROLE_KEY: str = os.getenv("SERVICE_ROLE_KEY", "")
    SUPABASE_KEY: str = os.getenv("SUPABASE_KEY", "")
    SUPABASE_SERVICE_ROLE_KEY: str = os.getenv("SUPABASE_SERVICE_ROLE_KEY", "")
    SUPABASE_ANON_KEY: str = os.getenv("SUPABASE_ANON_KEY", "")

    # Optional AI & RTC Integrations
    OPENAI_API_KEY: str = os.getenv("OPENAI_API_KEY", "")
    GROQ_API_KEY: str = os.getenv("GROQ_API_KEY", "")
    GEMINI_API_KEY: str = os.getenv("GEMINI_API_KEY", "")
    GOOGLE_API_KEY: str = os.getenv("GOOGLE_API_KEY", "")
    DEEPSEEK_API_KEY: str = os.getenv("DEEPSEEK_API_KEY", "")
    OPENROUTER_API_KEY: str = os.getenv("OPENROUTER_API_KEY", "")
    LIVEKIT_API_KEY: str = os.getenv("LIVEKIT_API_KEY", "")
    LIVEKIT_API_SECRET: str = os.getenv("LIVEKIT_API_SECRET", "")
    LIVEKIT_URL: str = os.getenv("LIVEKIT_URL", "")
    LIVEKIT_PUBLIC_URL: str = os.getenv("LIVEKIT_PUBLIC_URL", "")
    SMTP_HOST: str = os.getenv("SMTP_HOST", "mail.shamiit.com")
    SMTP_PORT: int = int(os.getenv("SMTP_PORT", "465") or 465)
    SMTP_ENCRYPTION: str = os.getenv("SMTP_ENCRYPTION", "SSL_TLS")
    SMTP_USER: str = os.getenv("SMTP_USER", "")
    SMTP_PASS: str = os.getenv("SMTP_PASS", "")
    SMTP_PASSWORD: str = os.getenv("SMTP_PASSWORD", os.getenv("SMTP_PASS", ""))
    EMAIL_FROM: str = os.getenv("EMAIL_FROM", os.getenv("SMTP_USER", "support@shamiit.com"))
    SMTP_SENDER_NAME: str = os.getenv("SMTP_SENDER_NAME", "SHAMIIT")
    OTP_EXPIRATION_MINUTES: int = int(os.getenv("OTP_EXPIRATION_MINUTES", "10") or 10)
    OTP_LENGTH: int = int(os.getenv("OTP_LENGTH", "6") or 6)
    OTP_RATE_LIMIT_PER_HOUR: int = int(os.getenv("OTP_RATE_LIMIT_PER_HOUR", "5") or 5)
    PARTNER_PORTAL_HOSTS: str = os.getenv("PARTNER_PORTAL_HOSTS", "shamiit.com,www.shamiit.com,master.shamiit.com,localhost,127.0.0.1")
    CENTRAL_LOGIN_URL: str = os.getenv("CENTRAL_LOGIN_URL", "https://shamiit.com")
    RAZORPAY_KEY_ID: str = os.getenv("RAZORPAY_KEY_ID", "")
    RAZORPAY_SECRET: str = os.getenv("RAZORPAY_SECRET", "")
    RAZORPAY_WEBHOOK_SECRET: str = os.getenv("RAZORPAY_WEBHOOK_SECRET", "")
    WEBHOOK_SECRET: str = os.getenv("WEBHOOK_SECRET", "")
    MASTER_SYNC_SECRET: str = os.getenv("MASTER_SYNC_SECRET", "")
    STRIPE_SECRET_KEY: str = os.getenv("STRIPE_SECRET_KEY", "")
    STRIPE_WEBHOOK_SECRET: str = os.getenv("STRIPE_WEBHOOK_SECRET", "")
    MINIO_ENDPOINT: str = os.getenv("MINIO_ENDPOINT", "master-minio:9000")
    MINIO_ACCESS_KEY: str = os.getenv("MINIO_ACCESS_KEY", os.getenv("MINIO_ROOT_USER", ""))
    MINIO_SECRET_KEY: str = os.getenv("MINIO_SECRET_KEY", os.getenv("MINIO_ROOT_PASSWORD", ""))
    MINIO_BUCKET: str = os.getenv("MINIO_BUCKET", "live-classes")

    @model_validator(mode="after")
    def _normalize(self) -> "Settings":
        if not self.SUPABASE_JWT_SECRET:
            self.SUPABASE_JWT_SECRET = self.JWT_SECRET
        if not self.JWT_SECRET:
            self.JWT_SECRET = self.SUPABASE_JWT_SECRET
        if not self.SUPABASE_KEY:
            self.SUPABASE_KEY = self.ANON_KEY or self.SUPABASE_ANON_KEY
        if not self.SUPABASE_ANON_KEY:
            self.SUPABASE_ANON_KEY = self.SUPABASE_KEY
        if not self.SUPABASE_SERVICE_ROLE_KEY:
            self.SUPABASE_SERVICE_ROLE_KEY = self.SERVICE_ROLE_KEY
        if not self.DATABASE_URL:
            pw = f":{self.POSTGRES_PASSWORD}" if self.POSTGRES_PASSWORD else ""
            host_port = self.POSTGRES_PORT if self.POSTGRES_HOST in ("master-db", "master-pgbouncer", "db", "supabase-db", "edu-pgbouncer") and os.path.exists("/.dockerenv") else self.POSTGRES_PORT
            self.DATABASE_URL = f"postgresql://{self.POSTGRES_USER}{pw}@{self.POSTGRES_HOST}:{host_port}/{self.POSTGRES_DB}"
        elif not os.path.exists("/.dockerenv") and "@master-db:5432/" in self.DATABASE_URL:
            self.DATABASE_URL = self.DATABASE_URL.replace("@master-db:5432/", "@127.0.0.1:56322/")
        if not self.DIRECT_DATABASE_URL:
            self.DIRECT_DATABASE_URL = (
                self.DATABASE_URL
                .replace("@master-pgbouncer:6432/", "@master-db:5432/")
                .replace(":6432/", ":5432/")
            )
        if not self.REDIS_URL:
            auth = f":{self.REDIS_PASSWORD}@" if self.REDIS_PASSWORD else ""
            self.REDIS_URL = f"redis://{auth}{self.REDIS_HOST}:{self.REDIS_PORT}/0"
        self.SUPABASE_URL = (self.SUPABASE_URL or "http://master-kong:8000").rstrip("/")
        # Production secret hygiene guard (when not running unit tests)
        if os.environ.get("TESTING") != "1" and (self.ENVIRONMENT or "").strip().lower() == "production":
            bad = []
            app_sk = (self.APP_SECRET_KEY or "").strip()
            jwt_sk = (self.JWT_SECRET or "").strip()
            sup_jwt_sk = (self.SUPABASE_JWT_SECRET or "").strip()
            if app_sk in ("", "shamiit-master-secret-key-2026-change-in-prod-32c") or len(app_sk) < 16:
                bad.append("APP_SECRET_KEY")
            if jwt_sk in ("", "shamiit-master-jwt-secret-2026") or len(jwt_sk) < 16:
                bad.append("JWT_SECRET")
            if sup_jwt_sk in ("", "shamiit-master-jwt-secret-2026") or len(sup_jwt_sk) < 16:
                bad.append("SUPABASE_JWT_SECRET")
            if bad:
                raise RuntimeError(
                    f"FATAL SECURITY CONFIG: Production cannot boot with missing or weak default secret(s): {', '.join(bad)}"
                )
        # Export resolved keys to os.environ for helpers that inspect os.environ directly
        if self.SUPABASE_SERVICE_ROLE_KEY and not os.environ.get("SUPABASE_SERVICE_ROLE_KEY"):
            os.environ["SUPABASE_SERVICE_ROLE_KEY"] = self.SUPABASE_SERVICE_ROLE_KEY
        if self.SUPABASE_JWT_SECRET and not os.environ.get("SUPABASE_JWT_SECRET"):
            os.environ["SUPABASE_JWT_SECRET"] = self.SUPABASE_JWT_SECRET
        if self.SUPABASE_URL and not os.environ.get("SUPABASE_URL"):
            os.environ["SUPABASE_URL"] = self.SUPABASE_URL
        return self

    class Config:
        env_file = (
            os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".env")),
            os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".env")),
            ".env",
        )
        case_sensitive = True
        extra = "ignore"


@lru_cache()
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
