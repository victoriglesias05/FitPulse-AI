"""Configuración de la aplicación a partir de variables de entorno y `.env`.

Ruta: backend/app/core/config.py

Orden de prioridad: variables de entorno > archivo `.env` (raíz del repo o backend/).
No se usa pydantic-settings para no añadir dependencias: un parser mínimo de `.env`
y un modelo Pydantic con validación bastan.
"""

from __future__ import annotations

import os
from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import BaseModel, Field, field_validator

BACKEND_DIR = Path(__file__).resolve().parents[2]
ENV_FILES = (BACKEND_DIR.parent / ".env", BACKEND_DIR / ".env")


class Settings(BaseModel):
    database_url: str = Field(description="postgresql://usuario:clave@host:puerto/bd")
    jwt_secret: str = Field(min_length=16)
    jwt_access_minutes: int = Field(default=15, ge=1, le=1440)
    jwt_refresh_days: int = Field(default=7, ge=1, le=90)
    ai_mode: Literal["mock", "live"] = "mock"
    ai_mock_fail_mode: Literal["none", "timeout", "error", "invalid"] = "none"
    ai_timeout_s: float = Field(default=20.0, gt=0, le=120)
    ai_max_retries: int = Field(default=2, ge=0, le=5)
    cors_origins: list[str] = Field(default_factory=lambda: ["*"])

    @field_validator("database_url")
    @classmethod
    def _postgres_only(cls, value: str) -> str:
        if not value.startswith(("postgresql://", "postgresql+asyncpg://", "postgres://")):
            raise ValueError("DATABASE_URL debe ser una URL de PostgreSQL")
        return value

    @property
    def async_database_url(self) -> str:
        """URL para SQLAlchemy asíncrono con el driver asyncpg."""
        url = self.database_url
        for prefix in ("postgresql+asyncpg://", "postgresql://", "postgres://"):
            if url.startswith(prefix):
                return "postgresql+asyncpg://" + url[len(prefix):]
        return url


def read_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    if not path.is_file():
        return values
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        values[key.strip()] = value.strip().strip('"').strip("'")
    return values


def load_settings() -> Settings:
    merged: dict[str, str] = {}
    for env_file in ENV_FILES:
        merged.update(read_env_file(env_file))
    merged.update(os.environ)

    data: dict[str, object] = {}
    for field_name in Settings.model_fields:
        key = field_name.upper()
        if merged.get(key):
            data[field_name] = merged[key]
    if "cors_origins" in data:
        data["cors_origins"] = [o.strip() for o in str(data["cors_origins"]).split(",") if o.strip()]
    return Settings.model_validate(data)


@lru_cache
def get_settings() -> Settings:
    return load_settings()
