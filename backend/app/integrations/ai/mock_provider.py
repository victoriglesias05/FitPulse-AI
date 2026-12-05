"""Proveedor de IA simulado para tests y para la demo sin conexión (`AI_MODE=mock`).

Ruta: backend/app/integrations/ai/mock_provider.py

Devuelve respuestas grabadas (las mismas fixtures de los tests) y permite
simular fallos para enseñar el fallback en directo ante el tribunal:
    MockProvider(fail_mode="timeout")  → la pasarela agota el tiempo
    MockProvider(fail_mode="error")    → error 503 transitorio
    MockProvider(fail_mode="invalid")  → JSON con un campo inventado
"""

from __future__ import annotations

import asyncio
import json
from pathlib import Path
from typing import Literal

from app.integrations.ai.gateway import AIProviderError, AITask, TaskKind

FIXTURES_DIR = Path(__file__).resolve().parents[3] / "tests" / "fixtures" / "ai"

DEFAULT_FIXTURES: dict[TaskKind, str] = {
    "fatigue_adjustment": "fatigue_adjustment_moderate.json",
    "label_scan": "label_scan_valid.json",
    "menu_scan": "menu_scan_valid.json",
}

FailMode = Literal["none", "timeout", "error", "invalid"]


class MockProvider:
    model_name = "mock-multimodal-v1"

    def __init__(
        self,
        *,
        fail_mode: FailMode = "none",
        responses: dict[TaskKind, str] | None = None,
        fixtures_dir: Path = FIXTURES_DIR,
    ) -> None:
        self.fail_mode = fail_mode
        self._responses = responses or {}
        self._fixtures_dir = fixtures_dir
        self.calls: list[AITask] = []

    async def generate(self, task: AITask) -> str:
        self.calls.append(task)
        match self.fail_mode:
            case "timeout":
                await asyncio.sleep(3600)
            case "error":
                raise AIProviderError("503 Service Unavailable (simulado)", transient=True)
            case "invalid":
                data = json.loads(self._raw(task.kind))
                data["campo_inventado"] = True
                return json.dumps(data)
        return self._raw(task.kind)

    def _raw(self, kind: TaskKind) -> str:
        if kind in self._responses:
            return self._responses[kind]
        return (self._fixtures_dir / DEFAULT_FIXTURES[kind]).read_text(encoding="utf-8")
