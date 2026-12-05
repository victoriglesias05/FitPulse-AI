"""Construye la pasarela de IA según `AI_MODE`.

Ruta: backend/app/integrations/ai/factory.py

- `mock`: respuestas grabadas, sin red ni coste. Es el modo de la demo y de los tests.
  `AI_MOCK_FAIL_MODE=timeout|error|invalid` simula fallos para enseñar el respaldo.
- `live`: requiere elegir proveedor (decisión abierta, apartado 7 de la Fase 2). Hasta
  entonces se rechaza el arranque con un mensaje claro, en vez de fallar a mitad de una petición.
"""

from __future__ import annotations

from app.core.config import Settings
from app.integrations.ai.gateway import AIGateway
from app.integrations.ai.mock_provider import MockProvider


class AIConfigurationError(RuntimeError):
    pass


def build_gateway(settings: Settings) -> AIGateway:
    if settings.ai_mode == "mock":
        provider = MockProvider(fail_mode=settings.ai_mock_fail_mode)
        return AIGateway(provider, timeout_s=settings.ai_timeout_s, max_retries=settings.ai_max_retries)
    raise AIConfigurationError(
        "AI_MODE=live aún no tiene proveedor configurado. Usa AI_MODE=mock o elige el proveedor "
        "multimodal y añade su adaptador en app/integrations/ai/."
    )
