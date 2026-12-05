"""Formato canónico de un plan de sesión.

Ruta: backend/app/schemas/plans.py

Es el JSON que se guarda en ``session_adjustments.original_plan`` y
``session_adjustments.adjusted_plan``. Lo producen tanto la plantilla de la rutina
como el motor de fatiga (reglas, IA o fallback), de modo que el cliente siempre
compara dos objetos con la misma forma.
"""

from __future__ import annotations

from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, model_validator

SessionType = Literal["normal", "reduced", "deload", "mobility"]


class PlannedExercise(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, frozen=True)

    exercise_id: Annotated[int, Field(ge=1)]
    name: Annotated[str, Field(min_length=3, max_length=80)]
    sets: Annotated[int, Field(ge=1, le=10)]
    reps_min: Annotated[int, Field(ge=1, le=50)]
    reps_max: Annotated[int, Field(ge=1, le=50)]
    rest_seconds: Annotated[int, Field(ge=0, le=600)]
    target_rpe: Annotated[float | None, Field(ge=1, le=10)] = None

    @model_validator(mode="after")
    def _reps_range(self) -> PlannedExercise:
        if self.reps_max < self.reps_min:
            raise ValueError("reps_max debe ser >= reps_min")
        return self


class SessionPlan(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, frozen=True)

    session_type: SessionType
    estimated_duration_min: Annotated[int, Field(ge=5, le=300)]
    exercises: Annotated[list[PlannedExercise], Field(min_length=1, max_length=20)]

    @property
    def total_sets(self) -> int:
        return sum(e.sets for e in self.exercises)
