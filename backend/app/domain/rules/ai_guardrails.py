"""Barrera 2: reglas deterministas que se aplican DESPUÉS de que la IA responda.

Ruta: backend/app/domain/rules/ai_guardrails.py

El contrato Pydantic (barrera 1) garantiza que la respuesta tiene la forma
correcta. Aquí se comprueba que además es *aceptable hoy*:
- todos los ejercicios existen en el catálogo y su material está disponible;
- el volumen total no supera el tope del nivel de riesgo;
- ningún RPE supera el máximo permitido;
- la sesión cabe en el tiempo disponible.
Si hay cualquier violación, el motor descarta la propuesta y usa el fallback.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass

from app.domain.rules.fatigue_rules import SessionLimits
from app.domain.rules.plan_ops import estimate_duration_min, total_sets
from app.schemas.ai.fatigue import FatigueAdjustmentAI
from app.schemas.plans import PlannedExercise, SessionPlan


@dataclass(frozen=True, slots=True)
class CatalogEntry:
    name: str
    equipment_codes: frozenset[str]  # vacío = peso corporal
    is_mobility: bool = False


@dataclass(frozen=True, slots=True)
class GuardrailResult:
    plan: SessionPlan | None
    violations: tuple[str, ...]

    @property
    def accepted(self) -> bool:
        return self.plan is not None and not self.violations


def allowed_exercises(
    catalog: Mapping[int, CatalogEntry], available_equipment: frozenset[str]
) -> dict[int, CatalogEntry]:
    """Ejercicios que se pueden hacer hoy con el material disponible (lista cerrada para la IA)."""
    return {
        ex_id: entry
        for ex_id, entry in catalog.items()
        if entry.equipment_codes <= available_equipment
    }


def check_ai_proposal(
    proposal: FatigueAdjustmentAI,
    original: SessionPlan,
    limits: SessionLimits,
    allowed: Mapping[int, CatalogEntry],
) -> GuardrailResult:
    violations: list[str] = []

    unknown = [e.exercise_id for e in proposal.exercises if e.exercise_id not in allowed]
    if unknown:
        violations.append(f"ejercicios no permitidos hoy o inexistentes: {unknown}")

    if limits.max_rpe is not None:
        over = [e.exercise_id for e in proposal.exercises if (e.target_rpe or 0) > limits.max_rpe]
        if over:
            violations.append(f"RPE por encima de {limits.max_rpe} en {over}")

    if violations:
        return GuardrailResult(None, tuple(violations))

    exercises = [
        PlannedExercise(
            exercise_id=e.exercise_id,
            name=allowed[e.exercise_id].name,  # el nombre sale del catálogo, nunca de la IA
            sets=e.sets,
            reps_min=e.reps_min,
            reps_max=e.reps_max,
            rest_seconds=e.rest_seconds,
            # Sin RPE propuesto y con tope activo, se fija el tope (nunca se deja libre).
            target_rpe=e.target_rpe if limits.max_rpe is None else (e.target_rpe or limits.max_rpe),
        )
        for e in proposal.exercises
    ]

    max_sets = int(total_sets(original) * limits.max_sets_factor)
    proposed_sets = sum(e.sets for e in exercises)
    if proposed_sets > max_sets:
        violations.append(f"volumen {proposed_sets} series > máximo {max_sets}")

    duration = estimate_duration_min(exercises)
    if duration > limits.max_duration_min:
        violations.append(f"duración estimada {duration} min > {limits.max_duration_min} min disponibles")

    if violations:
        return GuardrailResult(None, tuple(violations))

    plan = SessionPlan(
        session_type=proposal.session_type, estimated_duration_min=max(5, duration), exercises=exercises
    )
    return GuardrailResult(plan, ())
