"""Catálogo de material y ejercicios; alta y edición solo para administradores (RF-09).

Ruta: backend/app/api/v1/endpoints/catalog.py
"""

from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Depends, Query
from sqlalchemy import Text, cast, delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import CurrentUser, DbSession, require_admin
from app.core.errors import AppError, not_found
from app.db.models import Equipment, Exercise, ExerciseEquipment, User
from app.schemas.api import (
    EquipmentResponse,
    ExerciseCreate,
    ExercisePatch,
    ExerciseResponse,
    MovementPattern,
    MuscleGroup,
)

router = APIRouter(tags=["catalog"])
AdminUser = Annotated[User, Depends(require_admin)]


async def _equipment_by_exercise(db: AsyncSession) -> dict[int, list[str]]:
    rows = await db.execute(
        select(ExerciseEquipment.exercise_id, Equipment.code)
        .join(Equipment, Equipment.id == ExerciseEquipment.equipment_id)
        .order_by(Equipment.code)
    )
    result: dict[int, list[str]] = {}
    for exercise_id, code in rows:
        result.setdefault(exercise_id, []).append(code)
    return result


def _exercise_response(e: Exercise, codes: list[str]) -> ExerciseResponse:
    return ExerciseResponse(
        id=e.id, name=e.name, muscle_group=e.muscle_group, movement_pattern=e.movement_pattern,
        difficulty=e.difficulty, description=e.description, is_active=e.is_active, equipment_codes=codes,
    )


async def _resolve_equipment(db: AsyncSession, codes: list[str]) -> list[Equipment]:
    wanted = sorted(set(codes))
    found = (await db.execute(select(Equipment).where(Equipment.code.in_(wanted)))).scalars().all()
    unknown = set(wanted) - {e.code for e in found}
    if unknown:
        raise AppError(422, "VALIDATION_ERROR", "Material desconocido.",
                       [{"field": "equipment_codes", "issue": "unknown", "values": sorted(unknown)}])
    return list(found)


async def _name_taken(db: AsyncSession, name: str, exclude_id: int | None = None) -> bool:
    query = select(Exercise.id).where(func.lower(cast(Exercise.name, Text)) == name.lower())
    if exclude_id is not None:
        query = query.where(Exercise.id != exclude_id)
    return (await db.scalar(query)) is not None


@router.get("/equipment", response_model=list[EquipmentResponse])
async def list_equipment(_: CurrentUser, db: DbSession) -> list[EquipmentResponse]:
    rows = (await db.execute(select(Equipment).order_by(Equipment.name))).scalars().all()
    return [EquipmentResponse(id=e.id, code=e.code, name=e.name) for e in rows]


@router.get("/exercises", response_model=list[ExerciseResponse])
async def list_exercises(
    _: CurrentUser,
    db: DbSession,
    muscle_group: MuscleGroup | None = None,
    movement_pattern: MovementPattern | None = None,
    equipment: Annotated[str | None, Query(description="Códigos separados por comas: solo ejercicios "
                                                       "que se pueden hacer con ese material")] = None,
    q: Annotated[str | None, Query(max_length=50)] = None,
    include_inactive: bool = False,
) -> list[ExerciseResponse]:
    query = select(Exercise).order_by(Exercise.name)
    if not include_inactive:
        query = query.where(Exercise.is_active)
    if muscle_group:
        query = query.where(Exercise.muscle_group == muscle_group)
    if movement_pattern:
        query = query.where(Exercise.movement_pattern == movement_pattern)
    if q:
        query = query.where(Exercise.name.ilike(f"%{q}%"))

    exercises = (await db.execute(query)).scalars().all()
    codes = await _equipment_by_exercise(db)
    available = {c.strip() for c in equipment.split(",") if c.strip()} if equipment is not None else None
    return [
        _exercise_response(e, codes.get(e.id, []))
        for e in exercises
        if available is None or set(codes.get(e.id, [])) <= available
    ]


@router.post("/admin/exercises", status_code=201, response_model=ExerciseResponse)
async def create_exercise(body: ExerciseCreate, _: AdminUser, db: DbSession) -> ExerciseResponse:
    if await _name_taken(db, body.name):
        raise AppError(409, "CONFLICT", "Ya existe un ejercicio con ese nombre.")
    equipment = await _resolve_equipment(db, body.equipment_codes)
    exercise = Exercise(name=body.name, muscle_group=body.muscle_group, movement_pattern=body.movement_pattern,
                        difficulty=body.difficulty, description=body.description)
    db.add(exercise)
    await db.flush()
    db.add_all(ExerciseEquipment(exercise_id=exercise.id, equipment_id=e.id) for e in equipment)
    await db.commit()
    await db.refresh(exercise)
    return _exercise_response(exercise, sorted(e.code for e in equipment))


@router.patch("/admin/exercises/{exercise_id}", response_model=ExerciseResponse)
async def patch_exercise(
    exercise_id: int, body: ExercisePatch, _: AdminUser, db: DbSession
) -> ExerciseResponse:
    exercise = await db.get(Exercise, exercise_id)
    if exercise is None:
        raise not_found("Ejercicio")
    changes = body.model_dump(exclude_unset=True)
    equipment_codes = changes.pop("equipment_codes", None)
    # Un null explícito solo tiene sentido en la descripción; el resto de columnas son NOT NULL.
    changes = {k: v for k, v in changes.items() if v is not None or k == "description"}
    if "name" in changes and await _name_taken(db, changes["name"], exclude_id=exercise_id):
        raise AppError(409, "CONFLICT", "Ya existe un ejercicio con ese nombre.")
    for field, value in changes.items():
        setattr(exercise, field, value)
    if equipment_codes is not None:
        equipment = await _resolve_equipment(db, equipment_codes)
        await db.execute(delete(ExerciseEquipment).where(ExerciseEquipment.exercise_id == exercise_id))
        db.add_all(ExerciseEquipment(exercise_id=exercise_id, equipment_id=e.id) for e in equipment)
    await db.commit()
    await db.refresh(exercise)
    codes = await _equipment_by_exercise(db)
    return _exercise_response(exercise, codes.get(exercise.id, []))
