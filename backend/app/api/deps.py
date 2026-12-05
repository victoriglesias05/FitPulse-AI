"""Dependencias comunes de los endpoints: sesión de BD, usuario actual, pasarela de IA.

Ruta: backend/app/api/deps.py
"""

from __future__ import annotations

from typing import Annotated

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import Settings
from app.core.errors import AppError
from app.core.security import decode_token
from app.db.models import User
from app.db.session import get_db
from app.integrations.ai.gateway import AIGateway

_bearer = HTTPBearer(auto_error=False)

DbSession = Annotated[AsyncSession, Depends(get_db)]


def get_settings_dep(request: Request) -> Settings:
    settings: Settings = request.app.state.settings
    return settings


def get_gateway(request: Request) -> AIGateway:
    gateway: AIGateway = request.app.state.ai_gateway
    return gateway


SettingsDep = Annotated[Settings, Depends(get_settings_dep)]
GatewayDep = Annotated[AIGateway, Depends(get_gateway)]


async def get_current_user(
    db: DbSession,
    settings: SettingsDep,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
) -> User:
    if credentials is None:
        raise AppError(401, "UNAUTHORIZED", "Falta el token de acceso.")
    payload = decode_token(credentials.credentials, "access", settings)
    user = await db.get(User, payload.user_id)
    if user is None or not user.is_active:
        raise AppError(401, "UNAUTHORIZED", "Usuario no válido.")
    return user


CurrentUser = Annotated[User, Depends(get_current_user)]


async def require_admin(user: CurrentUser) -> User:
    if user.role != "admin":
        raise AppError(403, "FORBIDDEN", "Se requiere rol de administrador.")
    return user
