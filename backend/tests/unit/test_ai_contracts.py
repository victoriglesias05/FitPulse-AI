"""Pruebas de los contratos de salida de la IA.

Ruta: backend/tests/unit/test_ai_contracts.py
Ejecutar (desde backend/):  pytest tests/unit -v

Cada caso inválido simula una alucinación o un error típico del modelo y
comprueba que el contrato lo rechaza ANTES de que llegue a la lógica de negocio.
"""

from __future__ import annotations

import copy
import json
from collections.abc import Callable
from pathlib import Path
from typing import Any

import pytest
from pydantic import BaseModel, ValidationError

from app.schemas.ai import FatigueAdjustmentAI, LabelScanAI, MenuScanAI

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures" / "ai"


def load(name: str) -> dict[str, Any]:
    return json.loads((FIXTURES / name).read_text(encoding="utf-8"))


# --- Casos válidos ----------------------------------------------------------------
@pytest.mark.parametrize(
    ("fixture", "model"),
    [
        ("fatigue_adjustment_moderate.json", FatigueAdjustmentAI),
        ("label_scan_valid.json", LabelScanAI),
        ("label_scan_not_a_label.json", LabelScanAI),
        ("menu_scan_valid.json", MenuScanAI),
    ],
)
def test_valid_fixtures_are_accepted(fixture: str, model: type[BaseModel]) -> None:
    raw = (FIXTURES / fixture).read_text(encoding="utf-8")
    parsed = model.model_validate_json(raw)
    assert parsed.schema_version == "1.0"  # type: ignore[attr-defined]


def test_label_values_are_kept_exactly() -> None:
    scan = LabelScanAI.model_validate(load("label_scan_valid.json"))
    assert scan.per_100g is not None
    assert scan.per_100g.kcal == 380
    assert scan.per_serving is not None and scan.per_serving.protein_g == pytest.approx(14.9)


# --- Casos inválidos: alucinaciones y errores típicos ----------------------------
Mutation = Callable[[dict[str, Any]], None]


def _set(path: list[str | int], value: Any) -> Mutation:
    def apply(data: dict[str, Any]) -> None:
        target: Any = data
        for key in path[:-1]:
            target = target[key]
        target[path[-1]] = value

    return apply


INVALID_CASES: list[tuple[str, str, type[BaseModel], Mutation]] = [
    # Fatiga
    ("campo inventado por la IA", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["intensity_boost"], 1.2)),
    ("número como texto", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["exercises", 0, "sets"], "3")),
    ("11 series", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["exercises", 0, "sets"], 11)),
    ("reps_max < reps_min", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["exercises", 0, "reps_max"], 5)),
    ("ejercicio repetido", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["exercises", 1, "exercise_id"], 4)),
    ("tipo de sesión desconocido", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["session_type"], "beast_mode")),
    ("sin justificación", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["rationale"], "ok")),
    ("lista de ejercicios vacía", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["exercises"], [])),
    ("versión de esquema distinta", "fatigue_adjustment_moderate.json", FatigueAdjustmentAI,
     _set(["schema_version"], "2.0")),
    # Etiquetas
    ("más de 900 kcal/100 g", "label_scan_valid.json", LabelScanAI,
     _set(["per_100g", "kcal"], 1200)),
    ("macros que suman más de 100 g", "label_scan_valid.json", LabelScanAI,
     _set(["per_100g", "protein_g"], 70)),
    ("azúcares > carbohidratos", "label_scan_valid.json", LabelScanAI,
     _set(["per_100g", "sugars_g"], 50)),
    ("confianza > 1", "label_scan_valid.json", LabelScanAI,
     _set(["confidence"], 1.4)),
    ("proteína negativa", "label_scan_valid.json", LabelScanAI,
     _set(["per_100g", "protein_g"], -3)),
    ("etiqueta válida sin valores", "label_scan_valid.json", LabelScanAI,
     _set(["per_100g"], None)),
    ("entrada no válida con valores", "label_scan_not_a_label.json", LabelScanAI,
     _set(["per_100g"], {"kcal": 100, "protein_g": 1, "carbs_g": 1, "fat_g": 1})),
    ("ración sin tamaño de ración", "label_scan_valid.json", LabelScanAI,
     _set(["serving_size_g"], None)),
    # Menús
    ("recomienda un plato inexistente", "menu_scan_valid.json", MenuScanAI,
     _set(["recommendations", 0, "dish_index"], 7)),
    ("recomienda dos veces el mismo plato", "menu_scan_valid.json", MenuScanAI,
     _set(["recommendations", 1, "dish_index"], 1)),
    ("plato de 5000 kcal", "menu_scan_valid.json", MenuScanAI,
     _set(["dishes", 2, "estimated", "kcal"], 5000)),
    ("más de 3 recomendaciones", "menu_scan_valid.json", MenuScanAI,
     _set(["recommendations"], [{"dish_index": i % 3, "reason": "x"} for i in range(4)])),
    ("entrada no válida con platos", "menu_scan_valid.json", MenuScanAI,
     _set(["is_valid_input"], False)),
]


@pytest.mark.parametrize(
    ("label", "fixture", "model", "mutate"),
    INVALID_CASES,
    ids=[case[0] for case in INVALID_CASES],
)
def test_invalid_outputs_are_rejected(
    label: str, fixture: str, model: type[BaseModel], mutate: Mutation
) -> None:
    data = copy.deepcopy(load(fixture))
    mutate(data)
    with pytest.raises(ValidationError):
        model.model_validate_json(json.dumps(data))


def test_malformed_json_is_rejected() -> None:
    with pytest.raises(ValidationError):
        LabelScanAI.model_validate_json('{"schema_version": "1.0", "is_valid_input": tru')
