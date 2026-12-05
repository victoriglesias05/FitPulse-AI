"""Motor de ajuste por fatiga: orquesta reglas → IA → barreras → fallback.

Ruta: backend/app/services/fatigue_engine.py

    check-in ──► classify_risk ──► blocked ─────────────► movilidad   (source = rules)
                       │
                       ├──► low ───────────────────────► plan original (source = rules)
                       │
                       └──► moderate / high
                              ├── sin IA pedida ──────► reglas         (source = rules)
                              └── IA ──► contrato ──► barreras
                                           │             ├── ok ──────► propuesta IA (source = ai)
                                           └── fallo ────┴────────────► −25 % volumen (source = fallback)

Este servicio no toca la base de datos: recibe el plan original y el catálogo, y
devuelve un `AdjustmentOutcome` que el endpoint guardará en `session_adjustments`.
"""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass, field

from app.domain.rules.ai_guardrails import CatalogEntry, allowed_exercises, check_ai_proposal
from app.domain.rules.fatigue_rules import CheckIn, RiskLevel, SessionLimits, classify_risk
from app.domain.rules.plan_ops import (
    fallback_reduce_volume,
    mobility_plan,
    reduce_one_set,
    total_sets,
    trim_to_time,
)
from app.integrations.ai.gateway import AIGateway, AITask
from app.integrations.ai.prompts import FATIGUE_SYSTEM_PROMPT
from app.schemas.ai.fatigue import FatigueAdjustmentAI
from app.schemas.plans import SessionPlan

FALLBACK_RULE = "F1_VOLUME_MINUS_25"
_FATIGUE_SCHEMA = FatigueAdjustmentAI.model_json_schema()


@dataclass(frozen=True, slots=True)
class AdjustmentOutcome:
    risk_level: RiskLevel
    source: str  # rules | ai | fallback
    rules_applied: tuple[str, ...]
    original: SessionPlan
    adjusted: SessionPlan
    rationale: str
    warnings: tuple[str, ...] = ()
    ai_model: str | None = None
    ai_latency_ms: int | None = None
    ai_errors: tuple[str, ...] = field(default_factory=tuple)


async def adjust_session(
    checkin: CheckIn,
    original: SessionPlan,
    catalog: Mapping[int, CatalogEntry],
    gateway: AIGateway | None,
    *,
    use_ai: bool = True,
) -> AdjustmentOutcome:
    limits = classify_risk(checkin)

    if limits.mobility_only:
        mobility = {i: e.name for i, e in catalog.items() if e.is_mobility}
        return AdjustmentOutcome(
            risk_level=limits.risk_level,
            source="rules",
            rules_applied=limits.rules_applied,
            original=original,
            adjusted=mobility_plan(mobility, limits.max_duration_min),
            rationale=(
                f"Fatiga {checkin.fatigue}/10 y {checkin.sleep_hours:g} h de sueño: por seguridad se "
                "sustituye la sesión por movilidad suave. Esta decisión no la toma la IA."
            ),
        )

    if limits.risk_level == "low":
        adjusted = trim_to_time(original, limits.max_duration_min)
        return AdjustmentOutcome(
            risk_level="low",
            source="rules",
            rules_applied=limits.rules_applied + _trim_rule(original, adjusted),
            original=original,
            adjusted=adjusted,
            rationale=_low_rationale(original, adjusted, checkin.available_minutes),
        )

    if not (use_ai and gateway and limits.allow_ai):
        adjusted = trim_to_time(_rules_plan(original, limits), limits.max_duration_min)
        return AdjustmentOutcome(
            risk_level=limits.risk_level,
            source="rules",
            rules_applied=limits.rules_applied,
            original=original,
            adjusted=adjusted,
            rationale=_rules_rationale(checkin, limits),
        )

    allowed = allowed_exercises(catalog, checkin.equipment_codes)
    task = _build_task(checkin, original, limits, allowed)
    outcome = await gateway.run(task, FatigueAdjustmentAI)

    errors = list(outcome.errors)
    if outcome.ok and outcome.value is not None:
        guard = check_ai_proposal(outcome.value, original, limits, allowed)
        if guard.accepted and guard.plan is not None:
            return AdjustmentOutcome(
                risk_level=limits.risk_level,
                source="ai",
                rules_applied=limits.rules_applied,
                original=original,
                adjusted=guard.plan,
                rationale=outcome.value.rationale,
                warnings=tuple(outcome.value.warnings),
                ai_model=outcome.model_name,
                ai_latency_ms=outcome.latency_ms,
            )
        errors.extend(guard.violations)

    fallback = trim_to_time(
        fallback_reduce_volume(original, 0.75, limits.max_rpe or 7.0), limits.max_duration_min
    )
    return AdjustmentOutcome(
        risk_level=limits.risk_level,
        source="fallback",
        rules_applied=limits.rules_applied + (FALLBACK_RULE,),
        original=original,
        adjusted=fallback,
        rationale=(
            f"La propuesta de la IA no estuvo disponible o no superó las comprobaciones ({outcome.status}). "
            f"Se aplica el respaldo: −25 % de series y RPE máximo {limits.max_rpe or 7:g}."
        ),
        ai_model=outcome.model_name,
        ai_latency_ms=outcome.latency_ms,
        ai_errors=tuple(errors),
    )


def _rules_plan(original: SessionPlan, limits: SessionLimits) -> SessionPlan:
    if limits.risk_level == "high":
        return fallback_reduce_volume(original, limits.max_sets_factor, limits.max_rpe or 7.0)
    return reduce_one_set(original, limits.max_rpe)


def _build_task(
    checkin: CheckIn, original: SessionPlan, limits: SessionLimits, allowed: Mapping[int, CatalogEntry]
) -> AITask:
    return AITask(
        kind="fatigue_adjustment",
        system_prompt=FATIGUE_SYSTEM_PROMPT,
        json_schema=_FATIGUE_SCHEMA,
        payload={
            "original_plan": original.model_dump(),
            "checkin": {
                "fatigue": checkin.fatigue,
                "sleep_hours": checkin.sleep_hours,
                "sleep_quality": checkin.sleep_quality,
                "available_minutes": checkin.available_minutes,
                "equipment": sorted(checkin.equipment_codes),
            },
            "limits": {
                "risk_level": limits.risk_level,
                "max_total_sets": int(total_sets(original) * limits.max_sets_factor),
                "max_rpe": limits.max_rpe,
                "max_duration_min": limits.max_duration_min,
            },
            "allowed_exercises": [{"exercise_id": i, "name": e.name} for i, e in sorted(allowed.items())],
        },
    )


def _trim_rule(original: SessionPlan, adjusted: SessionPlan) -> tuple[str, ...]:
    return ("T1_TRIM_TO_AVAILABLE_TIME",) if len(adjusted.exercises) < len(original.exercises) else ()


def _low_rationale(original: SessionPlan, adjusted: SessionPlan, minutes: int) -> str:
    if len(adjusted.exercises) < len(original.exercises):
        return (f"Fatiga y sueño en rango, pero solo hay {minutes} min: se quitan los últimos "
                "ejercicios accesorios para que la sesión quepa.")
    return "Fatiga y sueño dentro de rango: se mantiene la sesión planificada."


def _rules_rationale(checkin: CheckIn, limits: SessionLimits) -> str:
    if limits.risk_level == "high":
        return (f"Fatiga {checkin.fatigue}/10 y {checkin.sleep_hours:g} h de sueño: se reduce el volumen "
                f"un 25 % y el RPE máximo a {limits.max_rpe:g}.")
    return (f"Fatiga {checkin.fatigue}/10: se quita una serie por ejercicio y se limita el RPE a "
            f"{limits.max_rpe:g}.")
