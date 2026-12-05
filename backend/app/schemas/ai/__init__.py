"""Contratos estructurados de salida de la IA (JSON Schema + Pydantic)."""

from app.schemas.ai.common import SCHEMA_VERSION
from app.schemas.ai.fatigue import AdjustedExercise, FatigueAdjustmentAI
from app.schemas.ai.scans import LabelScanAI, MenuScanAI

__all__ = [
    "SCHEMA_VERSION",
    "AdjustedExercise",
    "FatigueAdjustmentAI",
    "LabelScanAI",
    "MenuScanAI",
]
