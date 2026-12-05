"""Comprueba que los JSONB guardados por seed.sql cumplen los contratos Pydantic.

Ruta: backend/tests/integration/test_seed_contracts.py
Ejecutar (desde backend/, con la BD cargada):
    DATABASE_URL=postgresql://postgres:postgres@localhost:5432/fitpulse pytest -m db -v

Usa el cliente `psql` para no depender todavía del driver de la Fase 3.
Se omite automáticamente si no hay DATABASE_URL o no está `psql`.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess

import pytest

from app.schemas.ai import LabelScanAI, MenuScanAI
from app.schemas.plans import SessionPlan

DATABASE_URL = os.environ.get("DATABASE_URL")

pytestmark = [
    pytest.mark.db,
    pytest.mark.skipif(not DATABASE_URL or not shutil.which("psql"), reason="requiere DATABASE_URL y psql"),
]


def query_json_rows(sql: str) -> list[dict]:
    # En Windows, psql no reordena argumentos: las opciones deben ir ANTES de la URL
    # (si van detrás, las ignora y no ejecuta la consulta). Por eso se usa -d.
    result = subprocess.run(
        ["psql", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-d", str(DATABASE_URL), "-c", sql],
        capture_output=True,
        env={**os.environ, "PGCLIENTENCODING": "UTF8"},
    )
    stdout = result.stdout.decode("utf-8")
    stderr = result.stderr.decode("utf-8", errors="replace")
    assert result.returncode == 0, f"psql falló: {stderr}"
    assert "ignored" not in stderr and "ignorado" not in stderr, f"psql ignoró argumentos: {stderr}"
    return [json.loads(line) for line in stdout.splitlines() if line.strip()]


def test_session_plans_match_contract() -> None:
    rows = query_json_rows(
        "SELECT json_build_object('o', original_plan, 'a', adjusted_plan) FROM fitpulse.session_adjustments"
    )
    assert rows, "seed.sql debería crear ajustes"
    for row in rows:
        original = SessionPlan.model_validate(row["o"])
        adjusted = SessionPlan.model_validate(row["a"])
        # Un ajuste nunca aumenta el volumen total.
        if adjusted.session_type != "mobility":
            assert adjusted.total_sets <= original.total_sets


def test_scan_results_match_contract() -> None:
    rows = query_json_rows(
        "SELECT json_build_object('type', scan_type, 'result', result) "
        "FROM fitpulse.ai_scan_history WHERE result IS NOT NULL"
    )
    assert {r["type"] for r in rows} == {"label", "menu"}
    for row in rows:
        model = LabelScanAI if row["type"] == "label" else MenuScanAI
        model.model_validate_json(json.dumps(row["result"]))
