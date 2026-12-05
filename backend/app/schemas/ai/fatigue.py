"""Contrato de salida de la IA para el ajuste por fatiga.

Ruta: backend/app/schemas/ai/fatigue.py

Flujo (Fase 3, ``services/fatigue_engine.py``):
1. Las reglas deterministas clasifican el riesgo. Si es ``blocked`` NO se llama a la IA.
2. Se envía a la IA el plan original, el check-in y la lista cerrada de
   ``exercise_id`` permitidos (catálogo filtrado por el material del día).
3. La respuesta se valida contra ``FatigueAdjustmentAI``.
4. Las reglas posteriores comprueban catálogo, duración y topes de volumen/RPE.
   Si algo falla → fallback determinista (−25 % de series).
"""

from __future__ import annotations

from typing import Annotated, Literal

from pydantic import Field, model_validator

from app.schemas.ai.common import AIContract, SchemaVersion, ShortText, Warnings


class AdjustedExercise(AIContract):
    exercise_id: Annotated[int, Field(ge=1, description="Debe pertenecer a la lista de IDs permitidos.")]
    sets: Annotated[int, Field(ge=1, le=10)]
    reps_min: Annotated[int, Field(ge=1, le=50)]
    reps_max: Annotated[int, Field(ge=1, le=50)]
    rest_seconds: Annotated[int, Field(ge=0, le=600)]
    target_rpe: Annotated[float | None, Field(ge=1, le=10)] = None
    replaces_exercise_id: Annotated[
        int | None,
        Field(ge=1, description="Ejercicio del plan original al que sustituye, si aplica."),
    ] = None
    note: ShortText | None = None

    @model_validator(mode="after")
    def _coherent(self) -> AdjustedExercise:
        if self.reps_max < self.reps_min:
            raise ValueError("reps_max debe ser >= reps_min")
        if self.replaces_exercise_id == self.exercise_id:
            raise ValueError("un ejercicio no puede sustituirse a sí mismo")
        return self


class FatigueAdjustmentAI(AIContract):
    """Propuesta de sesión adaptada. Es una *propuesta*: las reglas tienen la última palabra."""

    schema_version: SchemaVersion
    session_type: Literal["normal", "reduced", "deload", "mobility"]
    estimated_duration_min: Annotated[int, Field(ge=5, le=240)]
    exercises: Annotated[list[AdjustedExercise], Field(min_length=1, max_length=12)]
    rationale: Annotated[
        str,
        Field(min_length=20, max_length=600, description="Justificación legible para el usuario."),
    ]
    warnings: Warnings

    @model_validator(mode="after")
    def _unique_exercises(self) -> FatigueAdjustmentAI:
        ids = [e.exercise_id for e in self.exercises]
        if len(ids) != len(set(ids)):
            raise ValueError("exercise_id repetido en la propuesta")
        return self
