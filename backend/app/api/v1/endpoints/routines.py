"""CRUD de rutinas semanales del usuario (RF-03).

Ruta: backend/app/api/v1/endpoints/routines.py

- Solo puede haber una rutina activa: al activar una, las demás se desactivan
  (el índice único parcial de la BD lo garantiza en último término).
- `PUT` reemplaza la rutina entera en una sola transacción.
- Borrar una rutina no borra el historial: las sesiones guardan su propio snapshot.
"""

from __future__ import annotations

from decimal import Decimal

from fastapi import APIRouter, Response
from sqlalchemy import delete, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import CurrentUser, DbSession
from app.core.errors import AppError, not_found
from app.db.models import Exercise, ProgramTemplate, RoutineExercise, WorkoutRoutine
from app.schemas.api import RoutineDetail, RoutineExerciseOut, RoutineIn, RoutineSummary

router = APIRouter(prefix="/routines", tags=["routines"])


async def _owned(db: AsyncSession, routine_id: int, user_id: int) -> WorkoutRoutine:
    routine = await db.get(WorkoutRoutine, routine_id)
    if routine is None or routine.user_id != user_id:  # 404 también si es ajena
        raise not_found("Rutina")
    return routine


async def _check_exercises(db: AsyncSession, body: RoutineIn) -> None:
    ids = {e.exercise_id for e in body.exercises}
    found = set((await db.execute(select(Exercise.id).where(Exercise.id.in_(ids), Exercise.is_active))).scalars())
    missing = sorted(ids - found)
    if missing:
        raise AppError(422, "VALIDATION_ERROR", "Hay ejercicios que no existen o están desactivados.",
                       [{"field": "exercises", "issue": "unknown_exercise", "values": missing}])


async def deactivate_others(db: AsyncSession, user_id: int, keep_id: int | None) -> None:
    query = update(WorkoutRoutine).where(WorkoutRoutine.user_id == user_id, WorkoutRoutine.is_active)
    if keep_id is not None:
        query = query.where(WorkoutRoutine.id != keep_id)
    await db.execute(query.values(is_active=False))


def _add_exercises(db: AsyncSession, routine_id: int, body: RoutineIn) -> None:
    db.add_all(
        RoutineExercise(
            routine_id=routine_id,
            **e.model_dump(exclude={"target_rpe"}),
            # asyncpg exige Decimal para columnas NUMERIC
            target_rpe=Decimal(str(e.target_rpe)) if e.target_rpe is not None else None,
        )
        for e in body.exercises
    )


async def routine_detail(db: AsyncSession, routine: WorkoutRoutine) -> RoutineDetail:
    rows = (
        await db.execute(
            select(RoutineExercise, Exercise.name)
            .join(Exercise, Exercise.id == RoutineExercise.exercise_id)
            .where(RoutineExercise.routine_id == routine.id)
            .order_by(RoutineExercise.day_of_week, RoutineExercise.position)
        )
    ).all()
    exercises = [
        RoutineExerciseOut(
            id=re.id, exercise_id=re.exercise_id, exercise_name=name, day_of_week=re.day_of_week,
            position=re.position, sets=re.sets, reps_min=re.reps_min, reps_max=re.reps_max,
            rest_seconds=re.rest_seconds, target_rpe=float(re.target_rpe) if re.target_rpe is not None else None,
        )
        for re, name in rows
    ]
    program_slug = (
        await db.scalar(select(ProgramTemplate.slug).where(ProgramTemplate.id == routine.source_template_id))
        if routine.source_template_id is not None
        else None
    )
    return RoutineDetail(
        id=routine.id, name=routine.name, description=routine.description, is_active=routine.is_active,
        program_slug=program_slug,
        training_days=sorted({e.day_of_week for e in exercises}), exercise_count=len(exercises),
        exercises=exercises,
    )


@router.get("", response_model=list[RoutineSummary])
async def list_routines(user: CurrentUser, db: DbSession) -> list[RoutineSummary]:
    routines = (
        await db.execute(
            select(WorkoutRoutine).where(WorkoutRoutine.user_id == user.id)
            .order_by(WorkoutRoutine.is_active.desc(), WorkoutRoutine.created_at.desc())
        )
    ).scalars().all()
    summaries = []
    for r in routines:
        detail = await routine_detail(db, r)
        summaries.append(RoutineSummary(**detail.model_dump(exclude={"exercises"})))
    return summaries


@router.post("", status_code=201, response_model=RoutineDetail)
async def create_routine(body: RoutineIn, user: CurrentUser, db: DbSession) -> RoutineDetail:
    await _check_exercises(db, body)
    if body.is_active:
        await deactivate_others(db, user.id, keep_id=None)
    routine = WorkoutRoutine(user_id=user.id, name=body.name, description=body.description,
                             is_active=body.is_active)
    db.add(routine)
    await db.flush()
    _add_exercises(db, routine.id, body)
    await db.commit()
    await db.refresh(routine)
    return await routine_detail(db, routine)


@router.get("/{routine_id}", response_model=RoutineDetail)
async def get_routine(routine_id: int, user: CurrentUser, db: DbSession) -> RoutineDetail:
    return await routine_detail(db, await _owned(db, routine_id, user.id))


@router.put("/{routine_id}", response_model=RoutineDetail)
async def replace_routine(routine_id: int, body: RoutineIn, user: CurrentUser, db: DbSession) -> RoutineDetail:
    routine = await _owned(db, routine_id, user.id)
    await _check_exercises(db, body)
    if body.is_active:
        await deactivate_others(db, user.id, keep_id=routine.id)
    routine.name = body.name
    routine.description = body.description
    routine.is_active = body.is_active
    await db.execute(delete(RoutineExercise).where(RoutineExercise.routine_id == routine.id))
    _add_exercises(db, routine.id, body)
    await db.commit()
    await db.refresh(routine)
    return await routine_detail(db, routine)


@router.delete("/{routine_id}", status_code=204)
async def delete_routine(routine_id: int, user: CurrentUser, db: DbSession) -> Response:
    routine = await _owned(db, routine_id, user.id)
    await db.delete(routine)
    await db.commit()
    return Response(status_code=204)
