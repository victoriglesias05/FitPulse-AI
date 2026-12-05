"""Programas de entrenamiento predefinidos y recomendación por objetivo.

Ruta: backend/app/api/v1/endpoints/programs.py

- `GET /programs`: catálogo filtrable, ordenado por el recomendador determinista.
- `GET /programs/{slug}`: detalle con los días y ejercicios.
- `POST /programs/{slug}/start`: copia el programa como rutina activa del usuario.
  A partir de ahí es una rutina normal: el motor de fatiga la adapta cada día.
"""

from __future__ import annotations

from typing import Annotated, Literal

from fastapi import APIRouter, Query
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import CurrentUser, DbSession
from app.api.v1.endpoints.routines import deactivate_others, routine_detail
from app.core.errors import not_found
from app.db.models import (
    Exercise,
    ProgramTemplate,
    ProgramTemplateExercise,
    RoutineExercise,
    UserProfile,
    WorkoutRoutine,
)
from app.domain.rules.program_recommender import ProgramInfo, ProgramScore, UserPreferences, rank_programs
from app.schemas.api import ProgramDay, ProgramDayExercise, ProgramDetail, ProgramSummary, RoutineDetail

router = APIRouter(prefix="/programs", tags=["programs"])

ProgramGoal = Literal["fat_loss", "hypertrophy", "definition", "strength", "general"]
Place = Literal["gym", "home", "bodyweight"]


async def _scores(db: AsyncSession, user_id: int, templates: list[ProgramTemplate]) -> dict[str, ProgramScore]:
    profile = await db.get(UserProfile, user_id)
    if profile is None:
        return {}
    prefs = UserPreferences(
        goal=profile.goal,  # type: ignore[arg-type]
        level=profile.experience_level,  # type: ignore[arg-type]
        place=profile.training_place,  # type: ignore[arg-type]
        days_available=profile.days_available,
    )
    infos = [ProgramInfo(t.slug, t.goal, t.level, t.equipment_profile, t.days_per_week) for t in templates]
    return {s.slug: s for s in rank_programs(infos, prefs)}


async def _exercise_counts(db: AsyncSession) -> dict[int, int]:
    rows = await db.execute(
        select(ProgramTemplateExercise.template_id, func.count()).group_by(ProgramTemplateExercise.template_id)
    )
    return {template_id: count for template_id, count in rows}


def _summary(t: ProgramTemplate, count: int, score: ProgramScore | None) -> ProgramSummary:
    return ProgramSummary(
        slug=t.slug, name=t.name, goal=t.goal, level=t.level, equipment_profile=t.equipment_profile,
        days_per_week=t.days_per_week, duration_weeks=t.duration_weeks, summary=t.summary,
        exercise_count=count,
        score=score.score if score else None,
        feasible=score.feasible if score else True,
        recommended=score.recommended if score else False,
        reasons=list(score.reasons) if score else [],
    )


async def _get_template(db: AsyncSession, slug: str) -> ProgramTemplate:
    template = await db.scalar(
        select(ProgramTemplate).where(ProgramTemplate.slug == slug, ProgramTemplate.is_active)
    )
    if template is None:
        raise not_found("Programa")
    return template


@router.get("", response_model=list[ProgramSummary])
async def list_programs(
    user: CurrentUser,
    db: DbSession,
    goal: ProgramGoal | None = None,
    level: Literal["beginner", "intermediate", "advanced"] | None = None,
    equipment: Place | None = None,
    days: Annotated[int | None, Query(ge=2, le=6)] = None,
) -> list[ProgramSummary]:
    query = select(ProgramTemplate).where(ProgramTemplate.is_active)
    if goal:
        query = query.where(ProgramTemplate.goal == goal)
    if level:
        query = query.where(ProgramTemplate.level == level)
    if equipment:
        query = query.where(ProgramTemplate.equipment_profile == equipment)
    if days:
        query = query.where(ProgramTemplate.days_per_week == days)

    templates = list((await db.execute(query.order_by(ProgramTemplate.id))).scalars().all())
    # La recomendación se calcula sobre TODO el catálogo, no solo sobre lo filtrado.
    all_templates = list((await db.execute(select(ProgramTemplate).where(ProgramTemplate.is_active))).scalars())
    scores = await _scores(db, user.id, all_templates)
    counts = await _exercise_counts(db)

    result = [_summary(t, counts.get(t.id, 0), scores.get(t.slug)) for t in templates]
    return sorted(result, key=lambda p: (not p.recommended, -(p.score or 0), p.name))


@router.get("/{slug}", response_model=ProgramDetail)
async def get_program(slug: str, user: CurrentUser, db: DbSession) -> ProgramDetail:
    template = await _get_template(db, slug)
    rows = (
        await db.execute(
            select(ProgramTemplateExercise, Exercise.name, Exercise.muscle_group)
            .join(Exercise, Exercise.id == ProgramTemplateExercise.exercise_id)
            .where(ProgramTemplateExercise.template_id == template.id)
            .order_by(ProgramTemplateExercise.day_of_week, ProgramTemplateExercise.position)
        )
    ).all()

    days: dict[int, ProgramDay] = {}
    for item, name, muscle in rows:
        day = days.setdefault(item.day_of_week, ProgramDay(day_of_week=item.day_of_week,
                                                            day_name=item.day_name, exercises=[]))
        day.exercises.append(ProgramDayExercise(
            exercise_id=item.exercise_id, name=name, muscle_group=muscle, sets=item.sets,
            reps_min=item.reps_min, reps_max=item.reps_max, rest_seconds=item.rest_seconds,
            target_rpe=float(item.target_rpe) if item.target_rpe is not None else None,
        ))

    score = (await _scores(db, user.id, [template])).get(template.slug)
    summary = _summary(template, len(rows), score)
    return ProgramDetail(**summary.model_dump(), description=template.description, days=list(days.values()))


@router.post("/{slug}/start", status_code=201, response_model=RoutineDetail)
async def start_program(slug: str, user: CurrentUser, db: DbSession) -> RoutineDetail:
    template = await _get_template(db, slug)
    items = (
        await db.execute(
            select(ProgramTemplateExercise).where(ProgramTemplateExercise.template_id == template.id)
        )
    ).scalars().all()

    await deactivate_others(db, user.id, keep_id=None)
    routine = WorkoutRoutine(
        user_id=user.id, name=template.name, description=template.summary, is_active=True,
        source_template_id=template.id,
    )
    db.add(routine)
    await db.flush()
    db.add_all(
        RoutineExercise(
            routine_id=routine.id, exercise_id=i.exercise_id, day_of_week=i.day_of_week, position=i.position,
            sets=i.sets, reps_min=i.reps_min, reps_max=i.reps_max, rest_seconds=i.rest_seconds,
            target_rpe=i.target_rpe,
        )
        for i in items
    )
    await db.commit()
    await db.refresh(routine)
    return await routine_detail(db, routine)
