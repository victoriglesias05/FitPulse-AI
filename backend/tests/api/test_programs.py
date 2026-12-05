"""Pruebas de programas predefinidos y perfil ampliado.

Ruta: backend/tests/api/test_programs.py
Requiere haber aplicado database/migrations/001_program_templates.sql.
"""

from __future__ import annotations

import pytest

pytest.importorskip("fastapi")

from tests.api.test_api import API, Client, api, assert_error, auth  # noqa: E402

pytestmark = pytest.mark.api


def test_catalog_has_six_programs_with_recommendations() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)  # María: déficit, intermedia, gimnasio, 3 días
        r = await c.get(f"{API}/programs", headers=h)
        assert r.status_code == 200, r.text
        programs = r.json()
        assert len(programs) == 6
        recommended = [p["slug"] for p in programs if p["recommended"]]
        assert 1 <= len(recommended) <= 2
        assert "perdida-grasa-full-body-3" in recommended
        assert programs[0]["recommended"]  # las recomendadas van primero
        assert all(p["reasons"] for p in programs)
    api(t)


def test_filters() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        bodyweight = (await c.get(f"{API}/programs", headers=h, params={"equipment": "bodyweight"})).json()
        assert [p["slug"] for p in bodyweight] == ["casa-sin-material-3"]
        four_days = (await c.get(f"{API}/programs", headers=h, params={"days": 4})).json()
        assert {p["days_per_week"] for p in four_days} == {4}
        bad = await c.get(f"{API}/programs", headers=h, params={"goal": "volar"})
        assert_error(bad, 422, "VALIDATION_ERROR")
    api(t)


def test_program_detail_groups_days() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        r = await c.get(f"{API}/programs/hipertrofia-torso-pierna-4", headers=h)
        assert r.status_code == 200, r.text
        detail = r.json()
        assert [d["day_name"] for d in detail["days"]] == ["Torso A", "Pierna A", "Torso B", "Pierna B"]
        assert detail["exercise_count"] == sum(len(d["exercises"]) for d in detail["days"]) == 22
        assert_error(await c.get(f"{API}/programs/no-existe", headers=h), 404, "NOT_FOUND")
    api(t)


def test_start_program_becomes_active_routine() -> None:
    async def t(c: Client) -> None:
        h = await auth(c, "carlos@fitpulse.dev")
        r = await c.post(f"{API}/programs/casa-mancuernas-4/start", headers=h)
        assert r.status_code == 201, r.text
        routine = r.json()
        assert routine["is_active"] and routine["program_slug"] == "casa-mancuernas-4"
        assert routine["training_days"] == [1, 2, 4, 5] and routine["exercise_count"] == 18

        routines = (await c.get(f"{API}/routines", headers=h)).json()
        active = [x for x in routines if x["is_active"]]
        assert len(active) == 1 and active[0]["id"] == routine["id"]
    api(t)


def test_profile_preferences_change_recommendation() -> None:
    async def t(c: Client) -> None:
        h = await auth(c, "carlos@fitpulse.dev")
        body = {"birth_date": "1995-09-03", "sex": "male", "height_cm": 180, "weight_kg": 82,
                "activity_level": "active", "goal": "surplus", "experience_level": "beginner",
                "training_place": "bodyweight", "days_available": 3}
        profile = await c.put(f"{API}/users/me/profile", headers=h, json=body)
        assert profile.status_code == 200, profile.text
        assert profile.json()["training_place"] == "bodyweight"
        programs = (await c.get(f"{API}/programs", headers=h)).json()
        feasible = [p["slug"] for p in programs if p["feasible"]]
        assert feasible == ["casa-sin-material-3"]
        assert programs[0]["slug"] == "casa-sin-material-3" and programs[0]["recommended"]
    api(t)


def test_user_without_profile_gets_no_recommendation() -> None:
    async def t(c: Client) -> None:
        await c.post(f"{API}/auth/register", json={"email": "sinperfil@fitpulse.dev", "password": "Clave1234"})
        h = await auth(c, "sinperfil@fitpulse.dev", "Clave1234")
        programs = (await c.get(f"{API}/programs", headers=h)).json()
        assert len(programs) == 6 and not any(p["recommended"] for p in programs)
        me = (await c.get(f"{API}/users/me", headers=h)).json()
        assert me["profile"] is None
    api(t)
