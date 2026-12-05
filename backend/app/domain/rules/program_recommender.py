"""Recomendador determinista de programas de entrenamiento.

Ruta: backend/app/domain/rules/program_recommender.py

No usa IA: puntúa cada plantilla según el perfil y explica por qué la recomienda.
Así la recomendación es reproducible y defendible («te sale esta porque…»).

Puntuación (máx. 10):
    objetivo   0-4  (déficit → pérdida de grasa; superávit → hipertrofia; mantenimiento → definición)
    nivel      0-3  (igual al tuyo = 3; uno por debajo = 2; uno por encima = 0)
    días       0-2  (mismos días = 2; ±1 día = 1)
    material   1    (si puedes hacerlo con lo que tienes); si no, el programa se descarta
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Literal

Goal = Literal["deficit", "maintenance", "surplus"]
Level = Literal["beginner", "intermediate", "advanced"]
Place = Literal["gym", "home", "bodyweight"]

GOAL_AFFINITY: dict[str, dict[str, int]] = {
    "deficit": {"fat_loss": 4, "definition": 3, "general": 2, "strength": 1, "hypertrophy": 1},
    "maintenance": {"definition": 4, "general": 3, "strength": 3, "hypertrophy": 2, "fat_loss": 1},
    "surplus": {"hypertrophy": 4, "strength": 3, "general": 1, "definition": 1, "fat_loss": 0},
}
GOAL_TEXT = {
    "fat_loss": "pérdida de grasa",
    "hypertrophy": "ganar músculo",
    "definition": "definición",
    "strength": "fuerza",
    "general": "forma física general",
}
_LEVELS: tuple[Level, ...] = ("beginner", "intermediate", "advanced")
# Material que necesita cada perfil de programa, de menos a más.
_PLACE_RANK: dict[str, int] = {"bodyweight": 0, "home": 1, "gym": 2}
RECOMMEND_MIN_SCORE = 7


@dataclass(frozen=True, slots=True)
class UserPreferences:
    goal: Goal
    level: Level
    place: Place
    days_available: int


@dataclass(frozen=True, slots=True)
class ProgramInfo:
    slug: str
    goal: str
    level: str
    equipment_profile: str
    days_per_week: int


@dataclass(frozen=True, slots=True)
class ProgramScore:
    slug: str
    score: int
    feasible: bool
    reasons: tuple[str, ...]
    recommended: bool = False


def score_program(program: ProgramInfo, prefs: UserPreferences) -> ProgramScore:
    feasible = _PLACE_RANK[program.equipment_profile] <= _PLACE_RANK[prefs.place]
    reasons: list[str] = []

    goal_points = GOAL_AFFINITY[prefs.goal].get(program.goal, 0)
    if goal_points >= 3:
        reasons.append(f"Encaja con tu objetivo ({GOAL_TEXT[program.goal]})")

    diff = _LEVELS.index(program.level) - _LEVELS.index(prefs.level)  # type: ignore[arg-type]
    level_points = {0: 3, -1: 2, -2: 1}.get(diff, 0)
    if diff == 0:
        reasons.append("Adecuado para tu nivel")
    elif diff > 0:
        reasons.append("Exigente para tu nivel actual")

    day_gap = abs(program.days_per_week - prefs.days_available)
    day_points = {0: 2, 1: 1}.get(day_gap, 0)
    if day_gap == 0:
        reasons.append(f"{program.days_per_week} días por semana, como tienes disponibles")

    if feasible:
        reasons.append("Puedes hacerlo con tu material")
    else:
        reasons.append("Necesita más material del que tienes")

    total = goal_points + level_points + day_points + (1 if feasible else 0)
    return ProgramScore(program.slug, total if feasible else 0, feasible, tuple(reasons))


def rank_programs(programs: list[ProgramInfo], prefs: UserPreferences) -> list[ProgramScore]:
    """Ordena de mejor a peor. Se recomiendan como máximo 2, y solo si son viables y puntúan alto."""
    scored = sorted((score_program(p, prefs) for p in programs), key=lambda s: (-s.score, s.slug))
    recommended = {s.slug for s in scored[:2] if s.feasible and s.score >= RECOMMEND_MIN_SCORE}
    if not recommended and scored and scored[0].feasible:
        recommended = {scored[0].slug}  # siempre al menos una sugerencia viable
    return [
        ProgramScore(s.slug, s.score, s.feasible, s.reasons, s.slug in recommended) for s in scored
    ]
