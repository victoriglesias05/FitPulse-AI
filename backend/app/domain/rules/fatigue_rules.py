"""Clasificación determinista del riesgo por fatiga y sueño.

Ruta: backend/app/domain/rules/fatigue_rules.py

Estas reglas deciden QUÉ se permite hoy. La IA solo puede proponer dentro de
los límites que devuelve `classify_risk`; si se sale, la propuesta se rechaza.

Umbrales (mismos que el seed y la memoria, apartado 7 de la Fase 2):
    blocked  : fatiga >= 9  o sueño < 4 h    → movilidad obligatoria, sin IA
    high     : fatiga >= 8  o sueño < 5 h    → series × 0,75, RPE ≤ 7
    moderate : fatiga >= 6  o sueño < 6,5 h  → series − 1, RPE ≤ 8
    low      : resto                          → plan original
La calidad de sueño 1/5 sube un nivel el riesgo (salvo que ya esté bloqueado).
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Literal

RiskLevel = Literal["low", "moderate", "high", "blocked"]
_ORDER: tuple[RiskLevel, ...] = ("low", "moderate", "high", "blocked")


@dataclass(frozen=True, slots=True)
class CheckIn:
    fatigue: int  # 1-10
    sleep_hours: float  # 0-24
    sleep_quality: int  # 1-5
    available_minutes: int  # 10-240
    equipment_codes: frozenset[str]

    def __post_init__(self) -> None:
        if not 1 <= self.fatigue <= 10:
            raise ValueError("fatiga fuera de 1-10")
        if not 0 <= self.sleep_hours <= 24:
            raise ValueError("sueño fuera de 0-24 h")
        if not 1 <= self.sleep_quality <= 5:
            raise ValueError("calidad de sueño fuera de 1-5")
        if not 10 <= self.available_minutes <= 240:
            raise ValueError("minutos disponibles fuera de 10-240")


@dataclass(frozen=True, slots=True)
class SessionLimits:
    """Límites que cualquier plan del día (de la IA o no) debe respetar."""

    risk_level: RiskLevel
    rules_applied: tuple[str, ...]
    allow_ai: bool
    max_sets_factor: float  # total de series ≤ original × factor
    max_rpe: float | None
    max_duration_min: int
    mobility_only: bool


def classify_risk(checkin: CheckIn) -> SessionLimits:
    rules: list[str] = []

    if checkin.fatigue >= 9 or checkin.sleep_hours < 4:
        level: RiskLevel = "blocked"
        rules.append("R1_BLOCK_FATIGUE_OR_SLEEP")
    elif checkin.fatigue >= 8 or checkin.sleep_hours < 5:
        level = "high"
        rules.append("R2_HIGH_FATIGUE")
    elif checkin.fatigue >= 6 or checkin.sleep_hours < 6.5:
        level = "moderate"
        rules.append("R3_MODERATE_CAP_RPE_8")
    else:
        level = "low"

    if checkin.sleep_quality == 1 and level != "blocked":
        level = _ORDER[_ORDER.index(level) + 1]
        rules.append("R4_POOR_SLEEP_QUALITY_ESCALATES")

    return _limits_for(level, tuple(rules), checkin.available_minutes)


def _limits_for(level: RiskLevel, rules: tuple[str, ...], minutes: int) -> SessionLimits:
    match level:
        case "blocked":
            return SessionLimits(level, rules, False, 0.0, None, min(minutes, 30), True)
        case "high":
            return SessionLimits(level, rules, True, 0.75, 7.0, minutes, False)
        case "moderate":
            return SessionLimits(level, rules, True, 0.85, 8.0, minutes, False)
        case _:
            return SessionLimits(level, rules, True, 1.0, None, minutes, False)
