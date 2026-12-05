"""Pruebas de la API completa contra la base de datos real, sin dejar rastro.

Ruta: backend/tests/api/test_api.py
Ejecutar (desde backend/, con la BD cargada):
    $env:DATABASE_URL = "postgresql://fitpulse:fitpulse@localhost:5432/fitpulse"   # PowerShell
    pytest tests/api -v

Cada prueba abre una conexión, inicia una transacción y la deshace al final:
los endpoints hacen `commit`, pero sobre un SAVEPOINT, así los datos demo no cambian.
La IA funciona en modo `mock` (sin red ni coste).
"""

from __future__ import annotations

import asyncio
import os
from collections.abc import Awaitable, Callable
from datetime import date
from typing import Any

import pytest

pytest.importorskip("fastapi")
pytest.importorskip("sqlalchemy")
pytest.importorskip("asyncpg")
httpx = pytest.importorskip("httpx")

from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine  # noqa: E402
from sqlalchemy.pool import NullPool  # noqa: E402

from app.core.config import Settings  # noqa: E402
from app.db.session import get_db  # noqa: E402
from app.domain.rules.nutrition_calc import BodyProfile, compute_targets  # noqa: E402
from app.main import create_app  # noqa: E402

DATABASE_URL = os.environ.get("DATABASE_URL")
pytestmark = [
    pytest.mark.api,
    pytest.mark.skipif(not DATABASE_URL, reason="requiere DATABASE_URL con schema.sql + seed.sql"),
]

API = "/api/v1"
ALL_EQUIPMENT = ["dumbbells", "barbell", "bench", "squat_rack", "pullup_bar", "kettlebell",
                 "resistance_band", "cable_machine", "leg_press"]
# Lunes y miércoles futuros: no chocan con el histórico del seed.
MONDAYS = [date(2030, 1, 7), date(2030, 1, 14), date(2030, 1, 21)]
WEDNESDAY = date(2030, 1, 9)
JPEG = b"\xff\xd8\xff\xe0" + b"fitpulse-test-label" * 10
PNG = b"\x89PNG\r\n\x1a\n" + b"fitpulse-test-menu" * 10
GIF = b"GIF89a" + b"x" * 50

Client = Any
TestFn = Callable[[Client], Awaitable[None]]


def api(test_fn: TestFn, **settings_overrides: Any) -> None:
    async def scenario() -> None:
        values: dict[str, Any] = {
            "database_url": str(DATABASE_URL),
            "jwt_secret": "clave-de-pruebas-suficientemente-larga",
            "ai_mode": "mock",
            "ai_timeout_s": 0.5,
            "ai_max_retries": 0,
        }
        settings = Settings(**(values | settings_overrides))
        app = create_app(settings)
        engine = create_async_engine(settings.async_database_url, poolclass=NullPool)
        try:
            async with engine.connect() as conn:
                outer = await conn.begin()
                maker = async_sessionmaker(bind=conn, expire_on_commit=False,
                                           join_transaction_mode="create_savepoint")

                async def override_db() -> Any:
                    async with maker() as session:
                        yield session

                app.dependency_overrides[get_db] = override_db
                transport = httpx.ASGITransport(app=app)
                async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
                    await test_fn(client)
                await outer.rollback()
        finally:
            await engine.dispose()
            await app.state.engine.dispose()

    asyncio.run(scenario())


async def auth(client: Client, email: str = "maria@fitpulse.dev", password: str = "Demo1234!") -> dict[str, str]:
    r = await client.post(f"{API}/auth/login", json={"email": email, "password": password})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


async def checkin(client: Client, headers: dict[str, str], day: date, fatigue: int, sleep: float,
                  equipment: list[str] | None = None) -> Any:
    r = await client.post(f"{API}/checkins", headers=headers, json={
        "checkin_date": day.isoformat(), "fatigue": fatigue, "sleep_hours": sleep, "sleep_quality": 3,
        "available_minutes": 60, "equipment_codes": ALL_EQUIPMENT if equipment is None else equipment,
    })
    assert r.status_code == 201, r.text
    return r.json()


def assert_error(r: Any, status: int, code: str) -> None:
    assert r.status_code == status, r.text
    body = r.json()["error"]
    assert body["code"] == code
    assert body["request_id"] and body["message"]


# --- Salud y autenticación ----------------------------------------------------------
def test_health() -> None:
    async def t(c: Client) -> None:
        r = await c.get(f"{API}/health")
        assert r.status_code == 200 and r.json() == {"status": "ok", "db": "ok", "ai": "mock"}
    api(t)


def test_login_ok_and_generic_error() -> None:
    async def t(c: Client) -> None:
        r = await c.post(f"{API}/auth/login", json={"email": "MARIA@fitpulse.dev", "password": "Demo1234!"})
        assert r.status_code == 200 and r.json()["token_type"] == "bearer"
        bad_pw = await c.post(f"{API}/auth/login", json={"email": "maria@fitpulse.dev", "password": "mal"})
        no_user = await c.post(f"{API}/auth/login", json={"email": "nadie@fitpulse.dev", "password": "mal"})
        assert_error(bad_pw, 401, "UNAUTHORIZED")
        assert bad_pw.json()["error"]["message"] == no_user.json()["error"]["message"]
    api(t)


def test_register_duplicate_and_weak_password() -> None:
    async def t(c: Client) -> None:
        r = await c.post(f"{API}/auth/register", json={"email": "nuevo@fitpulse.dev", "password": "Clave1234"})
        assert r.status_code == 201 and r.json()["role"] == "user"
        dup = await c.post(f"{API}/auth/register", json={"email": "NUEVO@fitpulse.dev", "password": "Clave1234"})
        assert_error(dup, 409, "CONFLICT")
        weak = await c.post(f"{API}/auth/register", json={"email": "otro@fitpulse.dev", "password": "sololetras"})
        assert_error(weak, 422, "VALIDATION_ERROR")
        await auth(c, "nuevo@fitpulse.dev", "Clave1234")
    api(t)


def test_protected_endpoint_requires_token() -> None:
    async def t(c: Client) -> None:
        assert_error(await c.get(f"{API}/users/me"), 401, "UNAUTHORIZED")
        bad = await c.get(f"{API}/users/me", headers={"Authorization": "Bearer no-es-un-jwt"})
        assert_error(bad, 401, "UNAUTHORIZED")
    api(t)


def test_refresh_token_rotation() -> None:
    async def t(c: Client) -> None:
        login = await c.post(f"{API}/auth/login", json={"email": "maria@fitpulse.dev", "password": "Demo1234!"})
        refresh = login.json()["refresh_token"]
        first = await c.post(f"{API}/auth/refresh", json={"refresh_token": refresh})
        assert first.status_code == 200
        reused = await c.post(f"{API}/auth/refresh", json={"refresh_token": refresh})
        assert_error(reused, 401, "UNAUTHORIZED")
        access = login.json()["access_token"]
        assert_error(await c.post(f"{API}/auth/refresh", json={"refresh_token": access}), 401, "UNAUTHORIZED")
    api(t)


# --- Perfil -------------------------------------------------------------------------
def test_profile_targets_are_computed_by_backend() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        body = {"birth_date": "1999-04-12", "sex": "female", "height_cm": 165, "weight_kg": 60,
                "activity_level": "moderate", "goal": "deficit", "experience_level": "intermediate"}
        r = await c.put(f"{API}/users/me/profile", headers=h, json=body)
        assert r.status_code == 200, r.text
        expected = compute_targets(BodyProfile(date(1999, 4, 12), "female", 165, 60, "moderate", "deficit"),
                                   date.today())
        assert r.json()["targets"] == {"kcal": expected.target_kcal, "protein_g": expected.protein_g,
                                       "carbs_g": expected.carbs_g, "fat_g": expected.fat_g}
        cheat = await c.put(f"{API}/users/me/profile", headers=h, json={**body, "target_kcal": 900})
        assert_error(cheat, 422, "VALIDATION_ERROR")  # el cliente no puede imponer objetivos
    api(t)


# --- Check-in y motor de fatiga --------------------------------------------------------
def test_blocked_day_returns_mobility_from_rules() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        ci = await checkin(c, h, MONDAYS[0], fatigue=9, sleep=3.5)
        assert ci["risk_level"] == "blocked"
        r = await c.post(f"{API}/sessions/{MONDAYS[0]}/adjust", headers=h, json={"use_ai": True})
        assert r.status_code == 200, r.text
        data = r.json()
        assert data["source"] == "rules" and data["adjusted"]["session_type"] == "mobility"
        assert len(data["original"]["exercises"]) == 6  # lunes · torso A intacto en el historial
    api(t)


def test_moderate_day_uses_ai_and_readjust_keeps_one_applied() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        await checkin(c, h, MONDAYS[1], fatigue=6, sleep=6.0)
        ai = await c.post(f"{API}/sessions/{MONDAYS[1]}/adjust", headers=h, json={"use_ai": True})
        assert ai.status_code == 200, ai.text
        assert ai.json()["source"] == "ai", ai.json()["rationale"]
        assert ai.json()["ai_model"] == "mock-multimodal-v1"

        rules = await c.post(f"{API}/sessions/{MONDAYS[1]}/adjust", headers=h, json={"use_ai": False})
        assert rules.json()["source"] == "rules"
        session = await c.get(f"{API}/sessions/{rules.json()['session_id']}", headers=h)
        assert session.json()["adjustment"]["source"] == "rules"  # solo el último queda aplicado
    api(t)


def test_ai_timeout_falls_back() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        await checkin(c, h, MONDAYS[2], fatigue=6, sleep=6.0)
        r = await c.post(f"{API}/sessions/{MONDAYS[2]}/adjust", headers=h, json={"use_ai": True})
        assert r.status_code == 200, r.text  # un fallo de la IA nunca es un 5xx
        assert r.json()["source"] == "fallback"
        assert "F1_VOLUME_MINUS_25" in r.json()["rules_applied"]
    api(t, ai_mock_fail_mode="timeout", ai_timeout_s=0.05)


def test_checkin_errors_and_day_without_training() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        await checkin(c, h, WEDNESDAY, fatigue=4, sleep=7.5)
        dup = await c.post(f"{API}/checkins", headers=h, json={
            "checkin_date": WEDNESDAY.isoformat(), "fatigue": 4, "sleep_hours": 7, "sleep_quality": 3,
            "available_minutes": 60})
        assert_error(dup, 409, "CONFLICT")
        bad = await c.post(f"{API}/checkins", headers=h, json={
            "checkin_date": "2030-02-01", "fatigue": 11, "sleep_hours": 7, "sleep_quality": 3,
            "available_minutes": 60})
        assert_error(bad, 422, "VALIDATION_ERROR")
        unknown = await c.post(f"{API}/checkins", headers=h, json={
            "checkin_date": "2030-02-02", "fatigue": 4, "sleep_hours": 7, "sleep_quality": 3,
            "available_minutes": 60, "equipment_codes": ["nave_espacial"]})
        assert_error(unknown, 422, "VALIDATION_ERROR")
        no_training = await c.post(f"{API}/sessions/{WEDNESDAY}/adjust", headers=h, json={})
        assert_error(no_training, 404, "NOT_FOUND")
    api(t)


def test_cannot_read_other_users_session() -> None:
    async def t(c: Client) -> None:
        maria = await auth(c)
        sessions = await c.get(f"{API}/sessions", headers=maria, params={"from": "2000-01-01", "to": "2100-01-01"})
        assert sessions.status_code == 200 and sessions.json()
        session_id = sessions.json()[0]["id"]
        carlos = await auth(c, "carlos@fitpulse.dev")
        assert_error(await c.get(f"{API}/sessions/{session_id}", headers=carlos), 404, "NOT_FOUND")
    api(t)


# --- Escáner y diario -------------------------------------------------------------------
def test_scan_requires_consent() -> None:
    async def t(c: Client) -> None:
        carlos = await auth(c, "carlos@fitpulse.dev")
        r = await c.post(f"{API}/scans", headers=carlos, data={"scan_type": "label"},
                         files={"image": ("etiqueta.jpg", JPEG, "image/jpeg")})
        assert_error(r, 403, "AI_CONSENT_REQUIRED")
    api(t)


def test_label_scan_cache_and_confirmed_log() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        first = await c.post(f"{API}/scans", headers=h, data={"scan_type": "label"},
                             files={"image": ("etiqueta.jpg", JPEG, "image/jpeg")})
        assert first.status_code == 200, first.text
        assert first.json()["status"] == "succeeded" and first.json()["is_estimate"] is True
        assert first.json()["cached"] is False

        again = await c.post(f"{API}/scans", headers=h, data={"scan_type": "label"},
                             files={"image": ("otra.jpg", JPEG, "image/jpeg")})
        assert again.json()["cached"] is True and again.json()["scan_id"] == first.json()["scan_id"]

        before = (await c.get(f"{API}/nutrition/summary", headers=h)).json()
        log = await c.post(f"{API}/nutrition/logs", headers=h, json={
            "log_date": date.today().isoformat(), "meal_type": "snack", "food_name": "Barrita proteica",
            "quantity_g": 45, "kcal": 171, "protein_g": 14.9, "carbs_g": 15.8, "fat_g": 5.4,
            "scan_id": first.json()["scan_id"]})
        assert log.status_code == 201, log.text
        assert log.json()["source"] == "scan_label" and log.json()["is_estimate"] is True
        after = (await c.get(f"{API}/nutrition/summary", headers=h)).json()
        assert after["entries"] == before["entries"] + 1 and after["has_estimates"] is True
    api(t)


def test_menu_scan_budget_comes_from_backend() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        r = await c.post(f"{API}/scans", headers=h, data={"scan_type": "menu"},
                         files={"image": ("carta.png", PNG, "image/png")})
        assert r.status_code == 200, r.text
        data = r.json()
        dishes = data["result"]["dishes"]
        assert all(dishes[i]["estimated"]["kcal"] <= data["remaining_kcal"] for i in data["fits_daily_budget"])
    api(t)


def test_scan_rejects_unsupported_image() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        r = await c.post(f"{API}/scans", headers=h, data={"scan_type": "label"},
                         files={"image": ("foto.jpg", GIF, "image/jpeg")})  # extensión mentirosa
        assert_error(r, 415, "UNSUPPORTED_MEDIA_TYPE")
    api(t)


def test_scan_ai_error_is_not_a_server_error() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        r = await c.post(f"{API}/scans", headers=h, data={"scan_type": "label"},
                         files={"image": ("e.jpg", JPEG + b"distinta", "image/jpeg")})
        assert r.status_code == 200 and r.json()["status"] == "validation_failed"
        assert r.json()["result"] is None
    api(t, ai_mock_fail_mode="invalid")


# --- Panel y RGPD ----------------------------------------------------------------------
def test_dashboard_today() -> None:
    async def t(c: Client) -> None:
        r = await c.get(f"{API}/dashboard/today", headers=await auth(c))
        assert r.status_code == 200, r.text
        assert r.json()["nutrition"]["targets"] is not None
    api(t)


def test_delete_account_removes_access() -> None:
    async def t(c: Client) -> None:
        await c.post(f"{API}/auth/register", json={"email": "borrar@fitpulse.dev", "password": "Clave1234"})
        h = await auth(c, "borrar@fitpulse.dev", "Clave1234")
        assert (await c.delete(f"{API}/users/me", headers=h)).status_code == 204
        r = await c.post(f"{API}/auth/login", json={"email": "borrar@fitpulse.dev", "password": "Clave1234"})
        assert_error(r, 401, "UNAUTHORIZED")
    api(t)
