import os
from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    APP_ENV: str = os.getenv("APP_ENV", "development")
    DEBUG: bool = os.getenv("DEBUG", "true").lower() == "true"

    POSTGRES_HOST: str = os.getenv("POSTGRES_HOST", "127.0.0.1")
    POSTGRES_PORT: int = int(os.getenv("POSTGRES_PORT", "56322"))
    POSTGRES_DB: str = os.getenv("POSTGRES_DB", "postgres")
    POSTGRES_USER: str = os.getenv("POSTGRES_USER", "postgres")
    POSTGRES_PASSWORD: str = os.getenv("POSTGRES_PASSWORD", "shamiitMaster2026_pg")
    DATABASE_URL: str = os.getenv(
        "DATABASE_URL",
        f"postgresql://{os.getenv('POSTGRES_USER', 'postgres')}:{os.getenv('POSTGRES_PASSWORD', 'shamiitMaster2026_pg')}@{os.getenv('POSTGRES_HOST', '127.0.0.1')}:{os.getenv('POSTGRES_PORT', '56322')}/{os.getenv('POSTGRES_DB', 'postgres')}",
    )

    REDIS_HOST: str = os.getenv("REDIS_HOST", "127.0.0.1")
    REDIS_PORT: int = int(os.getenv("REDIS_PORT", "6479"))
    REDIS_PASSWORD: str = os.getenv("REDIS_PASSWORD", "shamiit_master_redis_2026")
    REDIS_URL: str = os.getenv(
        "REDIS_URL",
        f"redis://:{os.getenv('REDIS_PASSWORD', 'shamiit_master_redis_2026')}@{os.getenv('REDIS_HOST', '127.0.0.1')}:{os.getenv('REDIS_PORT', '6479')}/0",
    )

    SUPABASE_URL: str = os.getenv("SUPABASE_URL", "http://127.0.0.1:56321")
    SUPABASE_PUBLIC_URL: str = os.getenv("SUPABASE_PUBLIC_URL", "http://localhost:56321")
    SUPABASE_ANON_KEY: str = os.getenv("ANON_KEY", "")
    SUPABASE_SERVICE_ROLE_KEY: str = os.getenv("SERVICE_ROLE_KEY", "")
    SUPABASE_JWT_SECRET: str = os.getenv(
        "SUPABASE_JWT_SECRET", "shamiit-master-supabase-jwt-secret-2026-min32"
    )
    SUPABASE_STORAGE_BUCKET: str = os.getenv("SUPABASE_STORAGE_BUCKET", "master-assets")

    JWT_SECRET: str = os.getenv(
        "JWT_SECRET", "shamiit-master-supabase-jwt-secret-2026-min32"
    )
    APP_SECRET_KEY: str = os.getenv(
        "APP_SECRET_KEY", "shamiit-master-app-secret-key-2026-minimum-32chars"
    )
    JWT_ALGORITHM: str = "HS256"
    JWT_EXPIRY_MINUTES: int = int(os.getenv("JWT_EXPIRY_MINUTES", "10080"))

    OPENAI_API_KEY: str = os.getenv("OPENAI_API_KEY", "")
    GOOGLE_API_KEY: str = os.getenv("GOOGLE_API_KEY", "")
    PARTNER_PORTAL_HOSTS: str = os.getenv(
        "PARTNER_PORTAL_HOSTS", "shamiit.com,www.shamiit.com,master.shamiit.com"
    )

    class Config:
        extra = "ignore"


settings = Settings()
