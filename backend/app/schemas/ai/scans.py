"""Contratos de salida de la IA para el escáner de etiquetas y cartas/menús.

Ruta: backend/app/schemas/ai/scans.py

Todo valor que sale de aquí es una *estimación orientativa*: se guarda en
``ai_scan_history.result`` y solo llega a ``nutrition_logs`` tras la
confirmación del usuario (con ``is_estimate = TRUE``).
"""

from __future__ import annotations

from typing import Annotated

from pydantic import Field, model_validator

from app.schemas.ai.common import AIContract, Confidence, SchemaVersion, ShortText, Warnings

# Tolerancia para redondeos de etiqueta (p. ej. 33 + 35 + 12 + 21 = 101 g en 100 g).
_GRAMS_TOLERANCE = 2.0


# --- Etiquetas -----------------------------------------------------------------
class NutrientsPer100g(AIContract):
    kcal: Annotated[
        float, Field(ge=0, le=900, description="El límite físico es ~900 kcal/100 g (grasa pura).")
    ]
    protein_g: Annotated[float, Field(ge=0, le=100)]
    carbs_g: Annotated[float, Field(ge=0, le=100)]
    fat_g: Annotated[float, Field(ge=0, le=100)]
    sugars_g: Annotated[float | None, Field(ge=0, le=100)] = None
    fiber_g: Annotated[float | None, Field(ge=0, le=100)] = None
    salt_g: Annotated[float | None, Field(ge=0, le=100)] = None

    @model_validator(mode="after")
    def _physically_possible(self) -> NutrientsPer100g:
        total = self.protein_g + self.carbs_g + self.fat_g + (self.fiber_g or 0)
        if total > 100 + _GRAMS_TOLERANCE:
            raise ValueError(f"los macronutrientes suman {total:.1f} g en 100 g")
        if self.sugars_g is not None and self.sugars_g > self.carbs_g:
            raise ValueError("los azúcares no pueden superar a los carbohidratos")
        return self


class NutrientsPerServing(AIContract):
    kcal: Annotated[float, Field(ge=0, le=3000)]
    protein_g: Annotated[float, Field(ge=0, le=300)]
    carbs_g: Annotated[float, Field(ge=0, le=500)]
    fat_g: Annotated[float, Field(ge=0, le=300)]
    sugars_g: Annotated[float | None, Field(ge=0, le=500)] = None
    fiber_g: Annotated[float | None, Field(ge=0, le=200)] = None
    salt_g: Annotated[float | None, Field(ge=0, le=50)] = None


class LabelScanAI(AIContract):
    schema_version: SchemaVersion
    is_valid_input: bool = Field(description="False si la foto no es una etiqueta nutricional legible.")
    confidence: Confidence
    product_name: Annotated[str | None, Field(max_length=120)] = None
    serving_size_g: Annotated[float | None, Field(gt=0, le=2000)] = None
    per_100g: NutrientsPer100g | None = None
    per_serving: NutrientsPerServing | None = None
    warnings: Warnings

    @model_validator(mode="after")
    def _consistent(self) -> LabelScanAI:
        if self.is_valid_input and self.per_100g is None:
            raise ValueError("una etiqueta válida debe incluir per_100g")
        if not self.is_valid_input and (self.per_100g or self.per_serving):
            raise ValueError("una entrada no válida no puede traer valores nutricionales")
        if self.per_serving is not None and self.serving_size_g is None:
            raise ValueError("per_serving requiere serving_size_g")
        return self


# --- Cartas y menús --------------------------------------------------------------
class DishNutrients(AIContract):
    kcal: Annotated[float, Field(ge=0, le=3000)]
    protein_g: Annotated[float, Field(ge=0, le=250)]
    carbs_g: Annotated[float, Field(ge=0, le=400)]
    fat_g: Annotated[float, Field(ge=0, le=250)]


class MenuDish(AIContract):
    name: Annotated[str, Field(min_length=2, max_length=120)]
    portion_description: ShortText
    estimated: DishNutrients
    confidence: Confidence


class DishRecommendation(AIContract):
    dish_index: Annotated[int, Field(ge=0, description="Índice en la lista `dishes`.")]
    reason: ShortText


class MenuScanAI(AIContract):
    """La IA identifica platos y propone; el backend calcula el saldo y filtra."""

    schema_version: SchemaVersion
    is_valid_input: bool = Field(description="False si la foto no es una carta, menú o plato.")
    confidence: Confidence
    dishes: Annotated[list[MenuDish], Field(default_factory=list, max_length=15)]
    recommendations: Annotated[list[DishRecommendation], Field(default_factory=list, max_length=3)]
    warnings: Warnings

    @model_validator(mode="after")
    def _consistent(self) -> MenuScanAI:
        if not self.is_valid_input and self.dishes:
            raise ValueError("una entrada no válida no puede traer platos")
        indexes = [r.dish_index for r in self.recommendations]
        if any(i >= len(self.dishes) for i in indexes):
            raise ValueError("recomendación que apunta a un plato inexistente")
        if len(indexes) != len(set(indexes)):
            raise ValueError("plato recomendado dos veces")
        return self
