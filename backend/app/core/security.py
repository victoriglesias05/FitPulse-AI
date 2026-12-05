"""Contraseñas (bcrypt) y tokens JWT de acceso y refresco.

Ruta: backend/app/core/security.py

- bcrypt con coste 12; compatible con los hashes `$2a$` que genera pgcrypto en seed.sql.
- Access token 15 min y refresh token 7 días (configurable). Claims: sub, role, type, iat, exp, jti.
- Logout: el `jti` del refresh se añade a una lista de revocación en memoria. Es suficiente
  para la demo; en producción iría a Redis o a una tabla (mejora futura documentada).
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from typing import Literal

import bcrypt
import jwt

from app.core.config import Settings
from app.core.errors import AppError

TokenType = Literal["access", "refresh"]
ALGORITHM = "HS256"
BCRYPT_ROUNDS = 12
MAX_PASSWORD_BYTES = 72  # límite de bcrypt

_revoked_jti: set[str] = set()


@dataclass(frozen=True, slots=True)
class TokenPayload:
    user_id: int
    role: str
    type: TokenType
    jti: str
    expires_at: datetime


def hash_password(password: str) -> str:
    raw = password.encode("utf-8")
    if len(raw) > MAX_PASSWORD_BYTES:
        raise ValueError("la contraseña supera 72 bytes")
    return bcrypt.hashpw(raw, bcrypt.gensalt(BCRYPT_ROUNDS)).decode("ascii")


def verify_password(password: str, password_hash: str) -> bool:
    try:
        return bcrypt.checkpw(password.encode("utf-8"), password_hash.encode("ascii"))
    except ValueError:
        return False


def create_token(user_id: int, role: str, token_type: TokenType, settings: Settings) -> str:
    now = datetime.now(UTC)
    lifetime = (
        timedelta(minutes=settings.jwt_access_minutes)
        if token_type == "access"
        else timedelta(days=settings.jwt_refresh_days)
    )
    payload = {
        "sub": str(user_id),
        "role": role,
        "type": token_type,
        "iat": now,
        "exp": now + lifetime,
        "jti": uuid.uuid4().hex,
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=ALGORITHM)


def decode_token(token: str, expected: TokenType, settings: Settings) -> TokenPayload:
    try:
        data = jwt.decode(token, settings.jwt_secret, algorithms=[ALGORITHM],
                          options={"require": ["sub", "exp", "type", "jti"]})
    except jwt.ExpiredSignatureError as exc:
        raise AppError(401, "TOKEN_EXPIRED", "La sesión ha caducado.") from exc
    except jwt.PyJWTError as exc:
        raise AppError(401, "UNAUTHORIZED", "Token no válido.") from exc

    if data.get("type") != expected:
        raise AppError(401, "UNAUTHORIZED", "Tipo de token incorrecto.")
    if data["jti"] in _revoked_jti:
        raise AppError(401, "UNAUTHORIZED", "La sesión se ha cerrado.")
    return TokenPayload(
        user_id=int(data["sub"]),
        role=str(data.get("role", "user")),
        type=expected,
        jti=str(data["jti"]),
        expires_at=datetime.fromtimestamp(int(data["exp"]), UTC),
    )


def revoke(jti: str) -> None:
    _revoked_jti.add(jti)
