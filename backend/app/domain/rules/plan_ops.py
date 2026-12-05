"""Operaciones deterministas sobre planes de sesión.

Ruta: backend/app/domain/rules/plan_ops.py

Todas devuelven un `SessionPlan` NUEVO (los modelos son inmutables), así el plan
original se conserva intacto para guardarlo en `session_adjustments.original_plan`.
"""

from __future__ import annotations

import math
from collections.abc import Iterable, Mapping

from app.schemas.plans import PlannedExercise, SessionPlan

# Segundos de trabajo estimados por serie (además del descanso).
SECONDS_PER_SET = 45


def estimate_duration_min(exercises: Iterable[PlannedExercise]) -> int:
    """Misma fórmula que seed.sql: Σ series × (descanso + 45 s) / 60, mínimo 5."""
    total = sum(e.sets * (e.rest_seconds + SECONDS_PER_SET) for e in exercises)
    return max(5, total // 60)


def with_duration(plan: SessionPlan, session_type: str | None = None) -> SessionPlan:
    return plan.model_copy(
        update={
            "session_type": session_type or plan.session_type,
            "estimated_duration_min": estimate_duration_min(plan.exercises),
        }
    )


def reduce_one_set(plan: SessionPlan, max_rpe: float | None) -> SessionPlan:
    """Riesgo moderado: una serie menos por ejercicio (mínimo 1) y tope de RPE."""
    exercises = [
        _cap_rpe(e.model_copy(update={"sets": max(1, e.sets - 1)}), max_rpe) for e in plan.exercises
    ]
    return with_duration(plan.model_copy(update={"exercises": exercises}), "reduced")


def fallback_reduce_volume(plan: SessionPlan, factor: float = 0.75, max_rpe: float = 7.0) -> SessionPlan:
    """Respaldo sin IA: series × factor (redondeo estándar, mínimo 1) y RPE ≤ max_rpe."""
    exercises = [
        _cap_rpe(e.model_copy(update={"sets": max(1, _round_half_up(e.sets * factor))}), max_rpe)
        for e in plan.exercises
    ]
    return with_duration(plan.model_copy(update={"exercises": exercises}), "reduced")


def mobility_plan(catalog_mobility: Mapping[int, str], max_duration_min: int) -> SessionPlan:
    """Sesión de movilidad para el bloqueo de seguridad: 2 × 8-10 de cada ejercicio de movilidad."""
    if not catalog_mobility:
        raise ValueError("el catálogo no tiene ejercicios de movilidad")
    exercises = [
        PlannedExercise(exercise_id=ex_id, name=name, sets=2, reps_min=8, reps_max=10, rest_seconds=30)
        for ex_id, name in sorted(catalog_mobility.items())
    ]
    plan = SessionPlan(session_type="mobility", estimated_duration_min=25, exercises=exercises)
    return trim_to_time(plan, max_duration_min)


def trim_to_time(plan: SessionPlan, max_minutes: int) -> SessionPlan:
    """Quita ejercicios del final (los accesorios) hasta caber en el tiempo disponible."""
    exercises = list(plan.exercises)
    while len(exercises) > 1 and estimate_duration_min(exercises) > max_minutes:
        exercises.pop()
    return with_duration(plan.model_copy(update={"exercises": exercises}))


def total_sets(plan: SessionPlan) -> int:
    return sum(e.sets for e in plan.exercises)


def _cap_rpe(exercise: PlannedExercise, max_rpe: float | None) -> PlannedExercise:
    if max_rpe is None:
        return exercise
    current = exercise.target_rpe if exercise.target_rpe is not None else max_rpe
    return exercise.model_copy(update={"target_rpe": min(current, max_rpe)})


def _round_half_up(value: float) -> int:
    return int(math.floor(value + 0.5))
