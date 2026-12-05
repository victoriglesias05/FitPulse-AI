"""Piezas comunes de los contratos de salida de la IA.

Ruta: backend/app/schemas/ai/common.py

Estos modelos son la *primera barrera* contra respuestas inválidas de la IA:
- ``extra="forbid"``: un campo que el modelo se invente provoca rechazo.
- ``strict=True``: no se aceptan coerciones ("12" no es un entero válido).
- Rangos físicos con ``Field(ge=..., le=...)``: se exportan también al JSON Schema
  que se envía al proveedor de IA, así ambos lados comparten el mismo contrato.

La plausibilidad fina (p. ej. coherencia kcal ≈ 4·P + 4·C + 9·G) NO se decide aquí:
la evalúan las reglas deterministas de ``app/domain/rules`` en la Fase 3, que
pueden marcar avisos o bajar la confianza sin rechazar la respuesta entera.
"""

from __future__ import annotations

from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field

SCHEMA_VERSION = "1.0"
SchemaVersion = Literal["1.0"]


class AIContract(BaseModel):
    """Base de todos los contratos: inmutable, estricto y sin campos extra."""

    model_config = ConfigDict(
        extra="forbid",
        strict=True,
        frozen=True,
        str_strip_whitespace=True,
    )


Confidence = Annotated[float, Field(ge=0.0, le=1.0, description="Confianza de la IA entre 0 y 1.")]
ShortText = Annotated[str, Field(min_length=1, max_length=200)]
Warnings = Annotated[
    list[ShortText],
    Field(default_factory=list, max_length=5, description="Avisos para mostrar al usuario."),
]
