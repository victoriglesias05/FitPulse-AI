"""Plausibilidad de las estimaciones nutricionales y encaje en el saldo del día.

Ruta: backend/app/domain/rules/nutrition_plausibility.py

No rechaza la respuesta de la IA (eso ya lo hizo el contrato si era imposible):
genera avisos y decide el estado final del escaneo. Lo que cabe en el saldo del
día lo calcula siempre el backend, nunca la IA.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Literal

from app.schemas.ai.scans import LabelScanAI, MenuScanAI

ATWATER_TOLERANCE = 0.15  # ±15 % entre kcal declaradas y 4·P + 4·C + 9·G
ATWATER_SLACK_KCAL = 20  # margen absoluto para alimentos de pocas calorías
MIN_CONFIDENCE = 0.5

ScanStatus = Literal["succeeded", "low_confidence"]


def atwater_kcal(protein_g: float, carbs_g: float, fat_g: float) -> float:
    return 4 * protein_g + 4 * carbs_g + 9 * fat_g


def atwater_warning(name: str, kcal: float, protein_g: float, carbs_g: float, fat_g: float) -> str | None:
    expected = atwater_kcal(protein_g, carbs_g, fat_g)
    if abs(kcal - expected) <= max(expected * ATWATER_TOLERANCE, ATWATER_SLACK_KCAL):
        return None
    diff = (kcal - expected) / expected * 100 if expected else 100.0
    direction = "por encima" if diff > 0 else "por debajo"
    return f"{name}: kcal declaradas un {abs(diff):.0f} % {direction} de la suma de macros."


@dataclass(frozen=True, slots=True)
class LabelAssessment:
    status: ScanStatus
    warnings: tuple[str, ...]


@dataclass(frozen=True, slots=True)
class MenuAssessment:
    status: ScanStatus
    warnings: tuple[str, ...]
    fits_daily_budget: tuple[int, ...]  # índices de platos que caben en el saldo, en orden de la IA
    remaining_kcal: int


def assess_label(scan: LabelScanAI) -> LabelAssessment:
    warnings: list[str] = []
    if scan.per_100g is not None:
        n = scan.per_100g
        w = atwater_warning(scan.product_name or "Etiqueta", n.kcal, n.protein_g, n.carbs_g, n.fat_g)
        if w:
            warnings.append(w)
    status: ScanStatus = (
        "succeeded" if scan.is_valid_input and scan.confidence >= MIN_CONFIDENCE else "low_confidence"
    )
    return LabelAssessment(status, tuple(warnings))


def assess_menu(scan: MenuScanAI, target_kcal: int, consumed_kcal: float) -> MenuAssessment:
    remaining = round(target_kcal - consumed_kcal)
    warnings = [
        w
        for d in scan.dishes
        if (w := atwater_warning(d.name, d.estimated.kcal, d.estimated.protein_g,
                                 d.estimated.carbs_g, d.estimated.fat_g))
    ]
    # Primero las recomendaciones de la IA que caben; después el resto de platos que caben.
    recommended = [r.dish_index for r in scan.recommendations]
    others = [i for i in range(len(scan.dishes)) if i not in recommended]
    fits = tuple(i for i in recommended + others if scan.dishes[i].estimated.kcal <= remaining)
    status: ScanStatus = (
        "succeeded" if scan.is_valid_input and scan.confidence >= MIN_CONFIDENCE else "low_confidence"
    )
    return MenuAssessment(status, tuple(warnings), fits, remaining)
