"""Escáner multimodal de etiquetas y cartas/menús.

Ruta: backend/app/services/scanner_service.py

Flujo: validar imagen (tipo real por "magic bytes" y tamaño) → IA con contrato
→ plausibilidad y saldo del día calculados por el backend → `ScanOutcome`.
El resultado es SIEMPRE una estimación orientativa: el endpoint lo guarda en
`ai_scan_history` y solo pasa a `nutrition_logs` cuando el usuario lo confirma.
"""

from __future__ import annotations

import hashlib
from dataclasses import dataclass, field
from typing import Any, Literal

from app.domain.rules.nutrition_plausibility import assess_label, assess_menu
from app.integrations.ai.gateway import AIGateway, AITask
from app.integrations.ai.prompts import LABEL_SYSTEM_PROMPT, MENU_SYSTEM_PROMPT
from app.schemas.ai.scans import LabelScanAI, MenuScanAI

MAX_IMAGE_BYTES = 5 * 1024 * 1024
ScanType = Literal["label", "menu"]
ScanStatus = Literal["succeeded", "low_confidence", "validation_failed", "ai_error", "timeout"]

_LABEL_SCHEMA = LabelScanAI.model_json_schema()
_MENU_SCHEMA = MenuScanAI.model_json_schema()


class ImageRejectedError(ValueError):
    """La imagen no se envía a la IA. `code` coincide con el código de error de la API."""

    def __init__(self, code: Literal["IMAGE_TOO_LARGE", "UNSUPPORTED_MEDIA_TYPE", "EMPTY_IMAGE"], msg: str):
        super().__init__(msg)
        self.code = code


@dataclass(frozen=True, slots=True)
class ValidatedImage:
    data: bytes
    mime_type: str
    sha256: str

    @property
    def size(self) -> int:
        return len(self.data)


@dataclass(frozen=True, slots=True)
class ScanOutcome:
    scan_type: ScanType
    status: ScanStatus
    result: dict[str, Any] | None
    confidence: float | None
    warnings: tuple[str, ...] = ()
    fits_daily_budget: tuple[int, ...] = ()
    remaining_kcal: int | None = None
    validation_errors: tuple[str, ...] = field(default_factory=tuple)
    ai_model: str | None = None
    latency_ms: int | None = None
    is_estimate: bool = True


def validate_image(data: bytes) -> ValidatedImage:
    """Comprueba el tipo REAL del archivo (no la extensión ni el Content-Type del cliente)."""
    if not data:
        raise ImageRejectedError("EMPTY_IMAGE", "la imagen está vacía")
    if len(data) > MAX_IMAGE_BYTES:
        raise ImageRejectedError("IMAGE_TOO_LARGE", f"la imagen ocupa {len(data)} bytes (máx. 5 MB)")
    mime = sniff_mime(data)
    if mime is None:
        raise ImageRejectedError("UNSUPPORTED_MEDIA_TYPE", "solo se admiten JPEG, PNG o WebP")
    return ValidatedImage(data, mime, hashlib.sha256(data).hexdigest())


def sniff_mime(data: bytes) -> str | None:
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return None


async def scan_image(
    image: ValidatedImage,
    scan_type: ScanType,
    gateway: AIGateway,
    *,
    goal: str,
    target_kcal: int,
    consumed_kcal: float,
) -> ScanOutcome:
    is_label = scan_type == "label"
    task = AITask(
        kind="label_scan" if is_label else "menu_scan",
        system_prompt=LABEL_SYSTEM_PROMPT if is_label else MENU_SYSTEM_PROMPT,
        json_schema=_LABEL_SCHEMA if is_label else _MENU_SCHEMA,
        payload={"goal": goal},  # el saldo NO se envía: lo calcula el backend
        image=image.data,
        image_mime=image.mime_type,
    )

    if is_label:
        label = await gateway.run(task, LabelScanAI)
        if not label.ok or label.value is None:
            return _failed(scan_type, label.status, label.errors, label.model_name, label.latency_ms)
        assessed = assess_label(label.value)
        return ScanOutcome(
            scan_type=scan_type,
            status=assessed.status,
            result=label.value.model_dump(),
            confidence=label.value.confidence,
            warnings=tuple(label.value.warnings) + assessed.warnings,
            ai_model=label.model_name,
            latency_ms=label.latency_ms,
        )

    menu = await gateway.run(task, MenuScanAI)
    if not menu.ok or menu.value is None:
        return _failed(scan_type, menu.status, menu.errors, menu.model_name, menu.latency_ms)
    assessed_menu = assess_menu(menu.value, target_kcal, consumed_kcal)
    return ScanOutcome(
        scan_type=scan_type,
        status=assessed_menu.status,
        result=menu.value.model_dump(),
        confidence=menu.value.confidence,
        warnings=tuple(menu.value.warnings) + assessed_menu.warnings,
        fits_daily_budget=assessed_menu.fits_daily_budget,
        remaining_kcal=assessed_menu.remaining_kcal,
        ai_model=menu.model_name,
        latency_ms=menu.latency_ms,
    )


def _failed(
    scan_type: ScanType, status: str, errors: tuple[str, ...], model: str, latency: int
) -> ScanOutcome:
    mapped: ScanStatus = {"timeout": "timeout", "invalid": "validation_failed"}.get(status, "ai_error")  # type: ignore[assignment]
    return ScanOutcome(
        scan_type=scan_type,
        status=mapped,
        result=None,
        confidence=None,
        warnings=("No se pudo analizar la imagen. Puedes introducir los valores a mano.",),
        validation_errors=errors,
        ai_model=model,
        latency_ms=latency,
    )
