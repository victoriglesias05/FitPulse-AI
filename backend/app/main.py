"""Punto de entrada de la API FastAPI.

Ruta: backend/app/main.py

Arrancar en local (desde backend/, con el entorno virtual activo):
    uvicorn app.main:app --reload
Documentación interactiva: http://127.0.0.1:8000/docs
"""

from __future__ import annotations

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import APIRouter, FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text

from app.api.deps import DbSession, GatewayDep, SettingsDep
from app.api.v1.endpoints import auth, catalog, nutrition, programs, routines, training, users
from app.core.config import Settings, get_settings
from app.core.errors import register_error_handlers
from app.db.session import build_engine, build_sessionmaker
from app.integrations.ai.factory import build_gateway


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()
    engine = build_engine(settings.async_database_url)

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncIterator[None]:
        yield
        await engine.dispose()

    app = FastAPI(
        title="FitPulse AI API",
        version="0.5.0",
        description="Entrenamiento adaptativo por fatiga y escáner nutricional multimodal.",
        lifespan=lifespan,
    )
    app.state.settings = settings
    app.state.engine = engine
    app.state.sessionmaker = build_sessionmaker(engine)
    app.state.ai_gateway = build_gateway(settings)

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_methods=["*"],
        allow_headers=["*"],
        expose_headers=["X-Request-ID"],
    )
    register_error_handlers(app)

    v1 = APIRouter(prefix="/api/v1")
    for module in (auth, users, catalog, programs, routines, training, nutrition):
        v1.include_router(module.router)

    @v1.get("/health", tags=["health"])
    async def health(db: DbSession, settings: SettingsDep, _: GatewayDep) -> dict[str, str]:
        await db.execute(text("SELECT 1"))
        return {"status": "ok", "db": "ok", "ai": settings.ai_mode}

    app.include_router(v1)
    return app


def __getattr__(name: str) -> FastAPI:
    """`uvicorn app.main:app` crea la app al pedirla; importar el módulo no exige un .env."""
    if name == "app":
        return create_app()
    raise AttributeError(name)
