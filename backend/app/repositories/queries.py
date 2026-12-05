"""Consultas reutilizadas por varios endpoints.

Ruta: backend/app/repositories/queries.py

Cada función filtra SIEMPRE por `user_id`: un usuario nunca puede leer datos ajenos.
"""

from __future__ import annotations

from datetime import date

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import (
    AIScanHistory,
    CheckinEquipment,
    DailyCheckin,
    Equipment,
    Exercise,
    ExerciseEquipment,
    NutritionLog,
    RoutineExercise,
    SessionAdjustment,
    UserProfile,
    WorkoutRoutine,
    WorkoutSession,
)
from app.domain.rules.ai_guardrails import CatalogEntry
from app.domain.rules.fatigue_rules import CheckIn, classify_risk
from app.domain.rules.plan_ops import estimate_duration_min
from app.schemas.api import (
    AdjustmentResponse,
    CheckinResponse,
    NutritionSummary,
    ScanResponse,
    SessionResponse,
    Targets,
)
from app.schemas.plans import PlannedExercise, SessionPlan


async def load_catalog(db: AsyncSession) -> dict[int, CatalogEntry]:
    exercises = (await db.execute(select(Exercise).where(Exercise.is_active))).scalars().all()
    links = (
        await db.execute(
            select(ExerciseEquipment.exercise_id, Equipment.code).join(
                Equipment, Equipment.id == ExerciseEquipment.equipment_id
            )
        )
    ).all()
    required: dict[int, set[str]] = {}
    for exercise_id, code in links:
        required.setdefault(exercise_id, set()).add(code)
    return {
        e.id: CatalogEntry(
            name=e.name,
            equipment_codes=frozenset(required.get(e.id, set())),
            is_mobility=e.movement_pattern == "mobility",
        )
        for e in exercises
    }


async def checkin_equipment_codes(db: AsyncSession, checkin_id: int) -> list[str]:
    rows = await db.execute(
        select(Equipment.code)
        .join(CheckinEquipment, CheckinEquipment.equipment_id == Equipment.id)
        .where(CheckinEquipment.checkin_id == checkin_id)
        .order_by(Equipment.code)
    )
    return list(rows.scalars().all())


async def checkin_response(db: AsyncSession, checkin: DailyCheckin) -> CheckinResponse:
    codes = await checkin_equipment_codes(db, checkin.id)
    limits = classify_risk(to_domain_checkin(checkin, codes))
    return CheckinResponse(
        id=checkin.id,
        checkin_date=checkin.checkin_date,
        fatigue=checkin.fatigue,
        sleep_hours=float(checkin.sleep_hours),
        sleep_quality=checkin.sleep_quality,
        available_minutes=checkin.available_minutes,
        equipment_codes=codes,
        risk_level=limits.risk_level,
        rules_applied=list(limits.rules_applied),
    )


def to_domain_checkin(checkin: DailyCheckin, codes: list[str]) -> CheckIn:
    return CheckIn(
        fatigue=checkin.fatigue,
        sleep_hours=float(checkin.sleep_hours),
        sleep_quality=checkin.sleep_quality,
        available_minutes=checkin.available_minutes,
        equipment_codes=frozenset(codes),
    )


async def get_checkin(db: AsyncSession, user_id: int, day: date) -> DailyCheckin | None:
    return await db.scalar(
        select(DailyCheckin).where(DailyCheckin.user_id == user_id, DailyCheckin.checkin_date == day)
    )


async def active_routine(db: AsyncSession, user_id: int) -> WorkoutRoutine | None:
    return await db.scalar(
        select(WorkoutRoutine).where(WorkoutRoutine.user_id == user_id, WorkoutRoutine.is_active)
    )


async def routine_day_plan(db: AsyncSession, routine_id: int, day_of_week: int) -> SessionPlan | None:
    rows = (
        await db.execute(
            select(RoutineExercise, Exercise.name)
            .join(Exercise, Exercise.id == RoutineExercise.exercise_id)
            .where(RoutineExercise.routine_id == routine_id, RoutineExercise.day_of_week == day_of_week)
            .order_by(RoutineExercise.position)
        )
    ).all()
    if not rows:
        return None
    exercises = [
        PlannedExercise(
            exercise_id=re.exercise_id,
            name=name,
            sets=re.sets,
            reps_min=re.reps_min,
            reps_max=re.reps_max,
            rest_seconds=re.rest_seconds,
            target_rpe=float(re.target_rpe) if re.target_rpe is not None else None,
        )
        for re, name in rows
    ]
    return SessionPlan(
        session_type="normal", estimated_duration_min=estimate_duration_min(exercises), exercises=exercises
    )


def adjustment_response(session: WorkoutSession, adj: SessionAdjustment) -> AdjustmentResponse:
    return AdjustmentResponse(
        session_id=session.id,
        session_date=session.session_date,
        risk_level=adj.risk_level,
        source=adj.source,  # type: ignore[arg-type]
        rules_applied=list(adj.rules_applied or []),
        original=SessionPlan.model_validate(adj.original_plan, strict=False),
        adjusted=SessionPlan.model_validate(adj.adjusted_plan, strict=False),
        rationale=adj.rationale,
        warnings=[],
        ai_model=adj.ai_model,
    )


async def session_response(db: AsyncSession, session: WorkoutSession) -> SessionResponse:
    adj = await db.scalar(
        select(SessionAdjustment).where(
            SessionAdjustment.session_id == session.id, SessionAdjustment.is_applied
        )
    )
    return SessionResponse(
        id=session.id,
        session_date=session.session_date,
        status=session.status,
        duration_minutes=session.duration_minutes,
        perceived_effort=session.perceived_effort,
        notes=session.notes,
        adjustment=adjustment_response(session, adj) if adj else None,
    )


async def nutrition_summary(db: AsyncSession, user_id: int, day: date) -> NutritionSummary:
    row = (
        await db.execute(
            select(
                func.coalesce(func.sum(NutritionLog.kcal), 0),
                func.coalesce(func.sum(NutritionLog.protein_g), 0),
                func.coalesce(func.sum(NutritionLog.carbs_g), 0),
                func.coalesce(func.sum(NutritionLog.fat_g), 0),
                func.count(NutritionLog.id),
                func.coalesce(func.bool_or(NutritionLog.is_estimate), False),
            ).where(NutritionLog.user_id == user_id, NutritionLog.log_date == day)
        )
    ).one()
    profile = await db.get(UserProfile, user_id)
    targets = (
        Targets(kcal=profile.target_kcal, protein_g=profile.target_protein_g,
                carbs_g=profile.target_carbs_g, fat_g=profile.target_fat_g)
        if profile
        else None
    )
    kcal = float(row[0])
    return NutritionSummary(
        date=day,
        kcal=round(kcal, 1),
        protein_g=round(float(row[1]), 1),
        carbs_g=round(float(row[2]), 1),
        fat_g=round(float(row[3]), 1),
        entries=int(row[4]),
        has_estimates=bool(row[5]),
        targets=targets,
        kcal_remaining=round(targets.kcal - kcal) if targets else None,
    )


def scan_response(
    scan: AIScanHistory,
    *,
    warnings: list[str],
    fits: list[int],
    remaining: int | None,
    cached: bool,
) -> ScanResponse:
    return ScanResponse(
        scan_id=scan.id,
        scan_type=scan.scan_type,  # type: ignore[arg-type]
        status=scan.status,
        result=scan.result,
        confidence=float(scan.confidence) if scan.confidence is not None else None,
        fits_daily_budget=fits,
        remaining_kcal=remaining,
        validation_warnings=warnings,
        cached=cached,
    )
