"""Pasarela de IA multimodal: proveedor inyectable, reintentos, timeout y validación."""

from app.integrations.ai.gateway import AIGateway, AIOutcome, AIProvider, AIProviderError, AITask
from app.integrations.ai.mock_provider import MockProvider

__all__ = ["AIGateway", "AIOutcome", "AIProvider", "AIProviderError", "AITask", "MockProvider"]
