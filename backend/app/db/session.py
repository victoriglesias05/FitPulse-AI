"""Motor y sesiones asíncronas de SQLAlchemy (driver asyncpg).

Ruta: backend/app/db/session.py

El motor se crea al construir la app y vive en `app.state`, así las pruebas
pueden sustituir `get_db` por una sesión dentro de una transacción que se deshace.
"""

from __future__ import annotations

from collections.abc import AsyncIterator

from fastapi import Request
from sqlalchemy.ext.asyncio import AsyncEngine, AsyncSession, async_sessionmaker, create_async_engine


def build_engine(async_url: str) -> AsyncEngine:
    return create_async_engine(async_url, pool_pre_ping=True, pool_size=5, max_overflow=5)


def build_sessionmaker(engine: AsyncEngine) -> async_sessionmaker[AsyncSession]:
    return async_sessionmaker(engine, expire_on_commit=False)


async def get_db(request: Request) -> AsyncIterator[AsyncSession]:
    maker: async_sessionmaker[AsyncSession] = request.app.state.sessionmaker
    async with maker() as session:
        yield session
