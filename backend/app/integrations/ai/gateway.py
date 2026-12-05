"""Pasarela única hacia el proveedor de IA multimodal.

Ruta: backend/app/integrations/ai/gateway.py

Responsabilidades (RNF-03):
- Timeout por intento (`AI_TIMEOUT_S`, 20 s por defecto).
- Reintentos con backoff exponencial SOLO para errores transitorios
  (timeout, 429, 5xx). Una respuesta inválida no se reintenta: es una
  alucinación, no un fallo de red, y repetir cuesta dinero sin garantías.
- Validación estricta de la respuesta contra el contrato Pydantic.
- Nunca lanza excepciones hacia los servicios: devuelve un `AIOutcome` con
  estado `ok | timeout | error | invalid` para que el servicio decida el fallback.

El proveedor concreto se inyecta (`AIProvider`), así los servicios y los tests
no dependen de ningún SDK y la demo puede funcionar con `MockProvider` sin red.
"""

from __future__ import annotations

import asyncio
import time
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from typing import Any, Literal, Protocol, TypeVar

from pydantic import BaseModel, ValidationError

TaskKind = Literal["fatigue_adjustment", "label_scan", "menu_scan"]
OutcomeStatus = Literal["ok", "timeout", "error", "invalid"]
T = TypeVar("T", bound=BaseModel)


@dataclass(frozen=True, slots=True)
class AITask:
    kind: TaskKind
    system_prompt: str
    payload: dict[str, Any]
    json_schema: dict[str, Any]
    image: bytes | None = None
    image_mime: str | None = None


class AIProviderError(Exception):
    """Error del proveedor. `transient=True` → merece reintento (429, 5xx, red)."""

    def __init__(self, message: str, *, transient: bool) -> None:
        super().__init__(message)
        self.transient = transient


class AIProvider(Protocol):
    model_name: str

    async def generate(self, task: AITask) -> str:
        """Devuelve el JSON en bruto producido por el modelo."""
        ...


@dataclass(frozen=True, slots=True)
class AIOutcome[T: BaseModel]:
    status: OutcomeStatus
    value: T | None
    model_name: str
    attempts: int
    latency_ms: int
    errors: tuple[str, ...] = field(default_factory=tuple)

    @property
    def ok(self) -> bool:
        return self.status == "ok" and self.value is not None


class AIGateway:
    def __init__(
        self,
        provider: AIProvider,
        *,
        timeout_s: float = 20.0,
        max_retries: int = 2,
        backoff_base_s: float = 0.5,
        sleep: Callable[[float], Awaitable[None]] = asyncio.sleep,
    ) -> None:
        self._provider = provider
        self._timeout_s = timeout_s
        self._max_retries = max_retries
        self._backoff_base_s = backoff_base_s
        self._sleep = sleep

    async def run(self, task: AITask, contract: type[T]) -> AIOutcome[T]:
        started = time.perf_counter()
        errors: list[str] = []
        last_status: OutcomeStatus = "error"
        attempts = 0

        for attempt in range(self._max_retries + 1):
            attempts = attempt + 1
            try:
                raw = await asyncio.wait_for(self._provider.generate(task), timeout=self._timeout_s)
            except TimeoutError:
                last_status = "timeout"
                errors.append(f"intento {attempts}: timeout tras {self._timeout_s:g} s")
            except AIProviderError as exc:
                last_status = "error"
                errors.append(f"intento {attempts}: {exc}")
                if not exc.transient:
                    break
            else:
                try:
                    value = contract.model_validate_json(raw)
                except ValidationError as exc:
                    errors.extend(_format_validation(exc))
                    return self._outcome("invalid", None, attempts, started, errors)
                return self._outcome("ok", value, attempts, started, errors)

            if attempt < self._max_retries:
                await self._sleep(self._backoff_base_s * 2**attempt)

        return self._outcome(last_status, None, attempts, started, errors)

    def _outcome(
        self, status: OutcomeStatus, value: T | None, attempts: int, started: float, errors: list[str]
    ) -> AIOutcome[T]:
        return AIOutcome(
            status=status,
            value=value,
            model_name=self._provider.model_name,
            attempts=attempts,
            latency_ms=round((time.perf_counter() - started) * 1000),
            errors=tuple(errors),
        )


def _format_validation(exc: ValidationError) -> list[str]:
    return [
        f"{'.'.join(str(p) for p in err['loc']) or '(raíz)'}: {err['msg']}"
        for err in exc.errors(include_url=False)
    ]
