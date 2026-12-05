"""Configuración común de pytest.

Ruta: backend/tests/conftest.py
"""

from __future__ import annotations

import pytest


def pytest_configure(config: pytest.Config) -> None:
    # Se registra aquí (además de en pyproject.toml) para que funcione con cualquier versión de pytest.
    config.addinivalue_line("markers", "db: requiere una base de datos con schema.sql + seed.sql (DATABASE_URL)")
    config.addinivalue_line("markers", "api: pruebas de la API FastAPI contra la base de datos real")
