"""Exporta los contratos Pydantic de la IA a JSON Schema.

Ruta: backend/scripts/export_json_schemas.py

Uso (desde backend/):
    python -m scripts.export_json_schemas            # escribe en ../docs/api/schemas
    python -m scripts.export_json_schemas --check    # falla si los .json están desactualizados (CI)

Los .json resultantes son los que se adjuntan a la petición de salida estructurada
al proveedor de IA y los que se citan en el capítulo 5 de la memoria. La fuente de
verdad son los modelos Pydantic: nunca se editan los .json a mano.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from pydantic import BaseModel

from app.schemas.ai import FatigueAdjustmentAI, LabelScanAI, MenuScanAI
from app.schemas.plans import SessionPlan

OUTPUT_DIR = Path(__file__).resolve().parents[2] / "docs" / "api" / "schemas"

CONTRACTS: dict[str, type[BaseModel]] = {
    "fatigue_adjustment_ai.schema.json": FatigueAdjustmentAI,
    "label_scan_ai.schema.json": LabelScanAI,
    "menu_scan_ai.schema.json": MenuScanAI,
    "session_plan.schema.json": SessionPlan,
}


def render(model: type[BaseModel]) -> str:
    schema = model.model_json_schema()
    schema["$schema"] = "https://json-schema.org/draft/2020-12/schema"
    return json.dumps(schema, indent=2, ensure_ascii=False, sort_keys=True) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="solo comprobar, no escribir")
    args = parser.parse_args()

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    stale: list[str] = []
    for filename, model in CONTRACTS.items():
        path = OUTPUT_DIR / filename
        content = render(model)
        if args.check:
            if not path.exists() or path.read_text(encoding="utf-8") != content:
                stale.append(filename)
        else:
            path.write_text(content, encoding="utf-8")
            print(f"escrito {path.relative_to(OUTPUT_DIR.parents[2])}")

    if stale:
        print("Esquemas desactualizados: " + ", ".join(stale), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
