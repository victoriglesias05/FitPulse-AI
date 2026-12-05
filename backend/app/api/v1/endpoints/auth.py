"""Autenticación: registro, login, refresco y cierre de sesión (RF-01).

Ruta: backend/app/api/v1/endpoints/auth.py
"""

from __future__ import annotations

from fastapi import APIRouter, Response
from sqlalchemy import Text, cast, func, select
from sqlalchemy.exc import IntegrityError

from app.api.deps import DbSession, SettingsDep
from app.core.errors import AppError
from app.core.security import create_token, decode_token, hash_password, revoke, verify_password
from app.db.models import User
from app.schemas.api import LoginRequest, RefreshRequest, RegisterRequest, TokenResponse, UserCreated

router = APIRouter(prefix="/auth", tags=["auth"])

# Mismo mensaje para email inexistente y contraseña incorrecta: no revela qué cuentas existen.
_BAD_CREDENTIALS = AppError(401, "UNAUTHORIZED", "Email o contraseña incorrectos.")


def _tokens(user: User, settings: SettingsDep) -> TokenResponse:
    return TokenResponse(
        access_token=create_token(user.id, user.role, "access", settings),
        refresh_token=create_token(user.id, user.role, "refresh", settings),
        expires_in=settings.jwt_access_minutes * 60,
    )


@router.post("/register", status_code=201, response_model=UserCreated)
async def register(body: RegisterRequest, db: DbSession) -> UserCreated:
    exists = await db.scalar(select(User.id).where(func.lower(cast(User.email, Text)) == body.email.lower()))
    if exists:
        raise AppError(409, "CONFLICT", "Ya existe una cuenta con ese email.")
    user = User(email=body.email, password_hash=hash_password(body.password), role="user")
    db.add(user)
    try:
        await db.commit()
    except IntegrityError as exc:  # carrera entre dos registros simultáneos
        await db.rollback()
        raise AppError(409, "CONFLICT", "Ya existe una cuenta con ese email.") from exc
    await db.refresh(user)
    return UserCreated(id=user.id, email=user.email, role=user.role)


@router.post("/login", response_model=TokenResponse)
async def login(body: LoginRequest, db: DbSession, settings: SettingsDep) -> TokenResponse:
    user = await db.scalar(select(User).where(func.lower(cast(User.email, Text)) == body.email.lower()))
    if user is None or not user.is_active or not verify_password(body.password, user.password_hash):
        raise _BAD_CREDENTIALS
    return _tokens(user, settings)


@router.post("/refresh", response_model=TokenResponse)
async def refresh(body: RefreshRequest, db: DbSession, settings: SettingsDep) -> TokenResponse:
    payload = decode_token(body.refresh_token, "refresh", settings)
    user = await db.get(User, payload.user_id)
    if user is None or not user.is_active:
        raise AppError(401, "UNAUTHORIZED", "Usuario no válido.")
    revoke(payload.jti)  # rotación: cada refresh token sirve una sola vez
    return _tokens(user, settings)


@router.post("/logout", status_code=204)
async def logout(body: RefreshRequest, settings: SettingsDep) -> Response:
    payload = decode_token(body.refresh_token, "refresh", settings)
    revoke(payload.jti)
    return Response(status_code=204)
