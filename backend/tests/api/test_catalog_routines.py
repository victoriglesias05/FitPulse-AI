"""Pruebas de catálogo, administración y CRUD de rutinas.

Ruta: backend/tests/api/test_catalog_routines.py
Ejecutar (desde backend/):  pytest tests/api -v
"""

from __future__ import annotations

from typing import Any

import pytest

pytest.importorskip("fastapi")

from tests.api.test_api import API, Client, api, assert_error, auth  # noqa: E402

pytestmark = pytest.mark.api

HOME = "dumbbells,bench,resistance_band"


def routine_body(**overrides: Any) -> dict[str, Any]:
    body: dict[str, Any] = {
        "name": "Rutina de prueba en casa",
        "description": "Dos días con mancuernas",
        "is_active": True,
        "exercises": [
            {"exercise_id": 4, "day_of_week": 1, "position": 1, "sets": 3, "reps_min": 8, "reps_max": 12,
             "rest_seconds": 90, "target_rpe": 7.5},
            {"exercise_id": 10, "day_of_week": 1, "position": 2, "sets": 3, "reps_min": 8, "reps_max": 12,
             "rest_seconds": 90},
            {"exercise_id": 15, "day_of_week": 3, "position": 1, "sets": 4, "reps_min": 10, "reps_max": 12,
             "rest_seconds": 90},
        ],
    }
    body.update(overrides)
    return body


# --- Catálogo -----------------------------------------------------------------------------
def test_catalog_lists_and_filters_by_equipment() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        equipment = await c.get(f"{API}/equipment", headers=h)
        assert equipment.status_code == 200 and len(equipment.json()) == 9

        everything = await c.get(f"{API}/exercises", headers=h)
        assert len(everything.json()) == 45
        home = await c.get(f"{API}/exercises", headers=h, params={"equipment": HOME})
        assert home.status_code == 200
        assert all(set(e["equipment_codes"]) <= set(HOME.split(",")) for e in home.json())
        assert "Jalón al pecho" not in {e["name"] for e in home.json()}  # necesita poleas

        mobility = await c.get(f"{API}/exercises", headers=h, params={"movement_pattern": "mobility"})
        assert len(mobility.json()) == 4
    api(t)


def test_only_admin_can_edit_catalog() -> None:
    async def t(c: Client) -> None:
        new = {"name": "Remo con kettlebell", "muscle_group": "back", "movement_pattern": "pull",
               "difficulty": 1, "equipment_codes": ["kettlebell"]}
        user = await auth(c)
        assert_error(await c.post(f"{API}/admin/exercises", headers=user, json=new), 403, "FORBIDDEN")

        admin = await auth(c, "admin@fitpulse.dev", "Admin1234!")
        created = await c.post(f"{API}/admin/exercises", headers=admin, json=new)
        assert created.status_code == 201, created.text
        assert created.json()["equipment_codes"] == ["kettlebell"]

        dup = await c.post(f"{API}/admin/exercises", headers=admin, json={**new, "name": "REMO CON KETTLEBELL"})
        assert_error(dup, 409, "CONFLICT")
        bad = await c.post(f"{API}/admin/exercises", headers=admin,
                           json={**new, "name": "Otro", "equipment_codes": ["teletransportador"]})
        assert_error(bad, 422, "VALIDATION_ERROR")

        off = await c.patch(f"{API}/admin/exercises/{created.json()['id']}", headers=admin,
                            json={"is_active": False, "equipment_codes": ["kettlebell", "bench"]})
        assert off.status_code == 200, off.text
        assert off.json()["is_active"] is False and off.json()["equipment_codes"] == ["bench", "kettlebell"]
        listed = await c.get(f"{API}/exercises", headers=user, params={"q": "kettlebell"})
        assert "Remo con kettlebell" not in {e["name"] for e in listed.json()}
    api(t)


# --- Rutinas ------------------------------------------------------------------------------
def test_routine_crud_and_single_active() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        before = (await c.get(f"{API}/routines", headers=h)).json()
        assert [r["is_active"] for r in before].count(True) == 1

        created = await c.post(f"{API}/routines", headers=h, json=routine_body())
        assert created.status_code == 201, created.text
        routine = created.json()
        assert routine["training_days"] == [1, 3] and routine["exercise_count"] == 3
        assert routine["exercises"][0]["exercise_name"] == "Press de banca con mancuernas"

        after = (await c.get(f"{API}/routines", headers=h)).json()
        active = [r for r in after if r["is_active"]]
        assert len(active) == 1 and active[0]["id"] == routine["id"]  # la anterior se desactivó

        replaced = await c.put(f"{API}/routines/{routine['id']}", headers=h,
                               json=routine_body(name="Rutina renombrada", exercises=routine_body()["exercises"][:1]))
        assert replaced.status_code == 200 and replaced.json()["exercise_count"] == 1
        assert replaced.json()["name"] == "Rutina renombrada"

        assert (await c.delete(f"{API}/routines/{routine['id']}", headers=h)).status_code == 204
        assert_error(await c.get(f"{API}/routines/{routine['id']}", headers=h), 404, "NOT_FOUND")
    api(t)


def test_routine_validation() -> None:
    async def t(c: Client) -> None:
        h = await auth(c)
        exercises = routine_body()["exercises"]
        same_slot = [exercises[0], {**exercises[1], "position": 1}]
        assert_error(await c.post(f"{API}/routines", headers=h, json=routine_body(exercises=same_slot)),
                     422, "VALIDATION_ERROR")
        unknown = [{**exercises[0], "exercise_id": 99999}]
        assert_error(await c.post(f"{API}/routines", headers=h, json=routine_body(exercises=unknown)),
                     422, "VALIDATION_ERROR")
        reps = [{**exercises[0], "reps_min": 12, "reps_max": 8}]
        assert_error(await c.post(f"{API}/routines", headers=h, json=routine_body(exercises=reps)),
                     422, "VALIDATION_ERROR")
    api(t)


def test_cannot_touch_other_users_routine() -> None:
    async def t(c: Client) -> None:
        maria = await auth(c)
        routine_id = (await c.get(f"{API}/routines", headers=maria)).json()[0]["id"]
        carlos = await auth(c, "carlos@fitpulse.dev")
        assert_error(await c.get(f"{API}/routines/{routine_id}", headers=carlos), 404, "NOT_FOUND")
        assert_error(await c.delete(f"{API}/routines/{routine_id}", headers=carlos), 404, "NOT_FOUND")
        assert_error(await c.put(f"{API}/routines/{routine_id}", headers=carlos, json=routine_body()),
                     404, "NOT_FOUND")
    api(t)
