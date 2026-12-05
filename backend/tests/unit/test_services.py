"""Pruebas de la pasarela de IA, el motor de fatiga y el escáner.

Ruta: backend/tests/unit/test_services.py
Ejecutar (desde backend/):  pytest tests/unit/test_services.py -v

Se usa `asyncio.run` para no depender de plugins de pytest. Ninguna prueba
hace llamadas de red: el proveedor es `MockProvider` o un proveedor de prueba.
"""

from __future__ import annotations

import asyncio
from collections.abc import Coroutine
from typing import Any, TypeVar

import pytest

from app.domain.rules.ai_guardrails import CatalogEntry
from app.domain.rules.fatigue_rules import CheckIn
from app.domain.rules.plan_ops import estimate_duration_min, total_sets
from app.integrations.ai import AIGateway, AIProviderError, AITask, MockProvider
from app.schemas.ai import LabelScanAI
from app.schemas.plans import PlannedExercise, SessionPlan
from app.services.fatigue_engine import adjust_session
from app.services.scanner_service import ImageRejectedError, scan_image, sniff_mime, validate_image

R = TypeVar("R")


def run[R](coro: Coroutine[Any, Any, R]) -> R:
    return asyncio.run(coro)


async def no_sleep(_: float) -> None:
    return None


def gateway(provider: Any, *, timeout_s: float = 0.05, max_retries: int = 2) -> AIGateway:
    return AIGateway(provider, timeout_s=timeout_s, max_retries=max_retries, sleep=no_sleep)


class FlakyProvider:
    """Falla `failures` veces con un error transitorio y después responde bien."""

    model_name = "flaky-test"

    def __init__(self, failures: int, *, transient: bool = True) -> None:
        self.failures = failures
        self.transient = transient
        self.calls = 0

    async def generate(self, task: AITask) -> str:
        self.calls += 1
        if self.calls <= self.failures:
            raise AIProviderError("503", transient=self.transient)
        return await MockProvider().generate(task)


class ExplodingProvider:
    """Falla la prueba si alguien lo llama: sirve para demostrar que no se usa la IA."""

    model_name = "must-not-be-called"

    async def generate(self, task: AITask) -> str:
        raise AssertionError("la IA no debería haberse llamado")


LABEL_TASK = AITask(kind="label_scan", system_prompt="", payload={}, json_schema={})


# --- Pasarela -----------------------------------------------------------------------
def test_gateway_ok_first_try() -> None:
    out = run(gateway(MockProvider()).run(LABEL_TASK, LabelScanAI))
    assert out.ok and out.attempts == 1 and out.model_name == "mock-multimodal-v1"


def test_gateway_retries_transient_errors_then_succeeds() -> None:
    provider = FlakyProvider(failures=2)
    out = run(gateway(provider).run(LABEL_TASK, LabelScanAI))
    assert out.ok and out.attempts == 3 and provider.calls == 3


def test_gateway_gives_up_after_max_retries() -> None:
    out = run(gateway(FlakyProvider(failures=10)).run(LABEL_TASK, LabelScanAI))
    assert out.status == "error" and out.attempts == 3


def test_gateway_does_not_retry_permanent_errors() -> None:
    provider = FlakyProvider(failures=10, transient=False)
    out = run(gateway(provider).run(LABEL_TASK, LabelScanAI))
    assert out.status == "error" and provider.calls == 1


def test_gateway_timeout() -> None:
    out = run(gateway(MockProvider(fail_mode="timeout"), max_retries=1).run(LABEL_TASK, LabelScanAI))
    assert out.status == "timeout" and out.attempts == 2


def test_gateway_invalid_json_is_not_retried() -> None:
    provider = MockProvider(fail_mode="invalid")
    out = run(gateway(provider).run(LABEL_TASK, LabelScanAI))
    assert out.status == "invalid" and len(provider.calls) == 1
    assert any("campo_inventado" in e for e in out.errors)


# --- Motor de fatiga ----------------------------------------------------------------
CATALOG = {
    4: CatalogEntry("Press de banca con mancuernas", frozenset({"dumbbells", "bench"})),
    10: CatalogEntry("Remo con mancuerna a una mano", frozenset({"dumbbells", "bench"})),
    11: CatalogEntry("Jalón al pecho", frozenset({"cable_machine"})),
    13: CatalogEntry("Remo con banda elástica", frozenset({"resistance_band"})),
    28: CatalogEntry("Press de hombros con mancuernas", frozenset({"dumbbells"})),
    40: CatalogEntry("Movilidad de cadera 90/90", frozenset(), is_mobility=True),
    41: CatalogEntry("Gato-camello", frozenset(), is_mobility=True),
}
HOME = frozenset({"dumbbells", "bench", "resistance_band"})


def original_plan() -> SessionPlan:
    rows = [
        (4, 4, 8, 10, 90, 8.0), (10, 4, 8, 12, 90, 8.0), (28, 3, 8, 12, 90, 7.5), (11, 3, 10, 12, 75, 7.5),
    ]
    exercises = [
        PlannedExercise(exercise_id=i, name=CATALOG[i].name, sets=s, reps_min=a, reps_max=b,
                        rest_seconds=r, target_rpe=rpe)
        for i, s, a, b, r, rpe in rows
    ]
    return SessionPlan(session_type="normal", estimated_duration_min=estimate_duration_min(exercises),
                       exercises=exercises)


def test_blocked_day_never_calls_ai() -> None:
    out = run(adjust_session(CheckIn(9, 3.5, 1, 40, HOME), original_plan(), CATALOG,
                             gateway(ExplodingProvider())))
    assert out.source == "rules" and out.risk_level == "blocked"
    assert out.adjusted.session_type == "mobility"
    assert {e.exercise_id for e in out.adjusted.exercises} == {40, 41}


def test_low_risk_keeps_plan_without_ai() -> None:
    out = run(adjust_session(CheckIn(3, 8, 4, 90, HOME), original_plan(), CATALOG,
                             gateway(ExplodingProvider())))
    assert out.source == "rules" and out.adjusted == out.original


def test_low_risk_with_little_time_trims_accessories() -> None:
    out = run(adjust_session(CheckIn(3, 8, 4, 20, HOME), original_plan(), CATALOG, None))
    assert out.adjusted.estimated_duration_min <= 20
    assert "T1_TRIM_TO_AVAILABLE_TIME" in out.rules_applied


def test_moderate_with_valid_ai_proposal() -> None:
    out = run(adjust_session(CheckIn(6, 6, 3, 60, HOME), original_plan(), CATALOG, gateway(MockProvider())))
    assert out.source == "ai", out.ai_errors
    assert out.ai_model == "mock-multimodal-v1"
    assert total_sets(out.adjusted) <= total_sets(out.original)
    assert all(e.target_rpe is not None and e.target_rpe <= 8 for e in out.adjusted.exercises)
    assert out.original == original_plan()  # trazabilidad: el original no cambia


@pytest.mark.parametrize("fail_mode", ["timeout", "error", "invalid"])
def test_ai_failure_falls_back_deterministically(fail_mode: str) -> None:
    out = run(adjust_session(CheckIn(6, 6, 3, 60, HOME), original_plan(), CATALOG,
                             gateway(MockProvider(fail_mode=fail_mode), max_retries=1)))  # type: ignore[arg-type]
    assert out.source == "fallback"
    assert "F1_VOLUME_MINUS_25" in out.rules_applied
    assert [e.sets for e in out.adjusted.exercises] == [3, 3, 2, 2]
    assert out.ai_errors


def test_ai_proposal_breaking_rules_falls_back() -> None:
    # Hoy no hay poleas: la fixture usa el ejercicio 13 (banda). Sin banda, se rechaza.
    no_band = frozenset({"dumbbells", "bench"})
    out = run(adjust_session(CheckIn(6, 6, 3, 60, no_band), original_plan(), CATALOG,
                             gateway(MockProvider())))
    assert out.source == "fallback"
    assert any("no permitidos" in e for e in out.ai_errors)


def test_without_ai_uses_rules_for_high_risk() -> None:
    out = run(adjust_session(CheckIn(8, 7, 3, 60, HOME), original_plan(), CATALOG,
                             gateway(ExplodingProvider()), use_ai=False))
    assert out.source == "rules" and out.risk_level == "high"
    assert all(e.target_rpe == 7.0 for e in out.adjusted.exercises)


def test_ai_receives_only_allowed_exercises() -> None:
    provider = MockProvider()
    run(adjust_session(CheckIn(6, 6, 3, 60, HOME), original_plan(), CATALOG, gateway(provider)))
    sent = {e["exercise_id"] for e in provider.calls[0].payload["allowed_exercises"]}
    assert 11 not in sent  # jalón: requiere poleas, no disponibles hoy
    assert provider.calls[0].payload["limits"]["max_rpe"] == 8.0


# --- Escáner ------------------------------------------------------------------------
JPEG = b"\xff\xd8\xff\xe0" + b"0" * 100
PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 100
WEBP = b"RIFF\x00\x00\x00\x00WEBP" + b"0" * 100


@pytest.mark.parametrize(("data", "mime"), [(JPEG, "image/jpeg"), (PNG, "image/png"), (WEBP, "image/webp")])
def test_sniff_mime(data: bytes, mime: str) -> None:
    assert sniff_mime(data) == mime


@pytest.mark.parametrize(
    ("data", "code"),
    [(b"", "EMPTY_IMAGE"), (b"GIF89a" + b"0" * 10, "UNSUPPORTED_MEDIA_TYPE"),
     (JPEG + b"0" * (5 * 1024 * 1024), "IMAGE_TOO_LARGE")],
)
def test_rejected_images(data: bytes, code: str) -> None:
    with pytest.raises(ImageRejectedError) as exc:
        validate_image(data)
    assert exc.value.code == code


def test_label_scan_ok() -> None:
    out = run(scan_image(validate_image(JPEG), "label", gateway(MockProvider()),
                         goal="deficit", target_kcal=1786, consumed_kcal=0))
    assert out.status == "succeeded" and out.is_estimate
    assert out.result is not None and out.result["per_100g"]["kcal"] == 380


def test_menu_scan_budget_and_image_sent() -> None:
    provider = MockProvider()
    out = run(scan_image(validate_image(PNG), "menu", gateway(provider),
                         goal="deficit", target_kcal=1786, consumed_kcal=886))
    assert out.remaining_kcal == 900
    assert out.fits_daily_budget == (1, 0)
    assert provider.calls[0].image_mime == "image/png"
    assert "remaining_kcal" not in provider.calls[0].payload  # el saldo no se delega a la IA


@pytest.mark.parametrize(("fail_mode", "status"),
                         [("timeout", "timeout"), ("error", "ai_error"), ("invalid", "validation_failed")])
def test_scan_failures_map_to_status(fail_mode: str, status: str) -> None:
    out = run(scan_image(validate_image(JPEG), "label",
                         gateway(MockProvider(fail_mode=fail_mode), max_retries=0),  # type: ignore[arg-type]
                         goal="deficit", target_kcal=1786, consumed_kcal=0))
    assert out.status == status and out.result is None
    assert "a mano" in out.warnings[0]
