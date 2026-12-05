"""Pruebas de las reglas deterministas.

Ruta: backend/tests/unit/test_rules.py
Ejecutar (desde backend/):  pytest tests/unit/test_rules.py -v
"""

from __future__ import annotations

from datetime import date

import pytest

from app.domain.rules.ai_guardrails import CatalogEntry, allowed_exercises, check_ai_proposal
from app.domain.rules.fatigue_rules import CheckIn, classify_risk
from app.domain.rules.nutrition_calc import BodyProfile, age_on, compute_targets
from app.domain.rules.nutrition_plausibility import assess_label, assess_menu, atwater_warning
from app.domain.rules.plan_ops import (
    estimate_duration_min,
    fallback_reduce_volume,
    mobility_plan,
    reduce_one_set,
    trim_to_time,
)
from app.schemas.ai import FatigueAdjustmentAI, LabelScanAI, MenuScanAI
from app.schemas.plans import PlannedExercise, SessionPlan

REF_DATE = date(2026, 11, 30)
FULL_GYM = frozenset({"dumbbells", "barbell", "bench", "squat_rack", "pullup_bar", "kettlebell",
                      "resistance_band", "cable_machine", "leg_press"})


# --- Nutrición ----------------------------------------------------------------------
def test_age_handles_birthday_not_reached() -> None:
    assert age_on(date(1999, 12, 31), REF_DATE) == 26
    assert age_on(date(1999, 4, 12), REF_DATE) == 27


def test_targets_maria_match_seed() -> None:
    maria = BodyProfile(date(1999, 4, 12), "female", 165, 62, "moderate", "deficit")
    t = compute_targets(maria, REF_DATE)
    assert (t.bmr_kcal, t.tdee_kcal) == (1355, 2101)
    assert (t.target_kcal, t.protein_g, t.carbs_g, t.fat_g) == (1786, 112, 208, 56)


def test_targets_carlos_match_seed() -> None:
    carlos = BodyProfile(date(1995, 9, 3), "male", 180, 82, "active", "surplus")
    t = compute_targets(carlos, REF_DATE)
    assert (t.target_kcal, t.protein_g, t.carbs_g, t.fat_g) == (3406, 148, 537, 74)


def test_safety_floor_never_below_bmr() -> None:
    small = BodyProfile(date(1950, 1, 1), "female", 150, 42, "sedentary", "deficit")
    t = compute_targets(small, REF_DATE)
    assert t.floor_applied
    assert t.target_kcal >= max(t.bmr_kcal, 1200)


def test_macros_add_up_to_target() -> None:
    p = BodyProfile(date(2000, 1, 1), "male", 175, 70, "light", "maintenance")
    t = compute_targets(p, REF_DATE)
    total = 4 * t.protein_g + 4 * t.carbs_g + 9 * t.fat_g
    assert t.target_kcal - 4 < total <= t.target_kcal


@pytest.mark.parametrize("weight", [20, 400])
def test_invalid_profile_rejected(weight: float) -> None:
    with pytest.raises(ValueError):
        compute_targets(BodyProfile(date(2000, 1, 1), "male", 175, weight, "light", "maintenance"), REF_DATE)


# --- Fatiga -------------------------------------------------------------------------
def checkin(fatigue: int, sleep: float, quality: int = 3, minutes: int = 60) -> CheckIn:
    return CheckIn(fatigue, sleep, quality, minutes, FULL_GYM)


@pytest.mark.parametrize(
    ("fatigue", "sleep", "expected"),
    [
        (4, 7.5, "low"),
        (6, 7.0, "moderate"),
        (5, 6.0, "moderate"),
        (8, 7.0, "high"),
        (5, 4.5, "high"),
        (9, 8.0, "blocked"),
        (3, 3.5, "blocked"),
    ],
)
def test_risk_levels(fatigue: int, sleep: float, expected: str) -> None:
    assert classify_risk(checkin(fatigue, sleep)).risk_level == expected


def test_blocked_disables_ai_and_forces_mobility() -> None:
    limits = classify_risk(checkin(9, 3.5))
    assert not limits.allow_ai
    assert limits.mobility_only
    assert limits.rules_applied == ("R1_BLOCK_FATIGUE_OR_SLEEP",)


def test_poor_sleep_quality_escalates_one_level() -> None:
    assert classify_risk(checkin(4, 7.5, quality=1)).risk_level == "moderate"
    assert classify_risk(checkin(9, 7.5, quality=1)).risk_level == "blocked"


def test_checkin_out_of_range_rejected() -> None:
    with pytest.raises(ValueError):
        checkin(11, 7)


# --- Operaciones sobre planes -------------------------------------------------------
def make_plan() -> SessionPlan:
    exercises = [
        PlannedExercise(exercise_id=4, name="Press de banca con mancuernas", sets=4, reps_min=8,
                        reps_max=10, rest_seconds=90, target_rpe=8.0),
        PlannedExercise(exercise_id=10, name="Remo con mancuerna a una mano", sets=4, reps_min=8,
                        reps_max=12, rest_seconds=90, target_rpe=8.0),
        PlannedExercise(exercise_id=28, name="Press de hombros con mancuernas", sets=3, reps_min=8,
                        reps_max=12, rest_seconds=90, target_rpe=7.5),
        PlannedExercise(exercise_id=11, name="Jalón al pecho", sets=3, reps_min=10, reps_max=12,
                        rest_seconds=75, target_rpe=7.5),
    ]
    return SessionPlan(session_type="normal", estimated_duration_min=estimate_duration_min(exercises),
                       exercises=exercises)


def test_duration_formula_matches_seed() -> None:
    # 11 series × 135 s + 3 × 120 s = 1845 s → 30 min
    assert make_plan().estimated_duration_min == 30


def test_fallback_reduces_volume_and_caps_rpe() -> None:
    original = make_plan()
    reduced = fallback_reduce_volume(original)
    assert [e.sets for e in reduced.exercises] == [3, 3, 2, 2]
    assert all(e.target_rpe is not None and e.target_rpe <= 7 for e in reduced.exercises)
    assert reduced.session_type == "reduced"
    assert original.exercises[0].sets == 4  # el original no se modifica


def test_reduce_one_set_never_below_one() -> None:
    plan = reduce_one_set(fallback_reduce_volume(fallback_reduce_volume(make_plan(), 0.3)), 8.0)
    assert all(e.sets >= 1 for e in plan.exercises)


def test_trim_to_time_drops_accessories_from_the_end() -> None:
    trimmed = trim_to_time(make_plan(), 20)
    assert trimmed.estimated_duration_min <= 20
    assert trimmed.exercises[0].exercise_id == 4


def test_mobility_plan_uses_catalog_names() -> None:
    plan = mobility_plan({41: "Gato-camello", 40: "Movilidad de cadera 90/90"}, 30)
    assert plan.session_type == "mobility"
    assert [e.exercise_id for e in plan.exercises] == [40, 41]


# --- Barreras sobre la propuesta de la IA -------------------------------------------
CATALOG = {
    4: CatalogEntry("Press de banca con mancuernas", frozenset({"dumbbells", "bench"})),
    10: CatalogEntry("Remo con mancuerna a una mano", frozenset({"dumbbells", "bench"})),
    11: CatalogEntry("Jalón al pecho", frozenset({"cable_machine"})),
    13: CatalogEntry("Remo con banda elástica", frozenset({"resistance_band"})),
    28: CatalogEntry("Press de hombros con mancuernas", frozenset({"dumbbells"})),
}
HOME = frozenset({"dumbbells", "bench", "resistance_band"})


def proposal(**overrides: object) -> FatigueAdjustmentAI:
    data: dict[str, object] = {
        "schema_version": "1.0",
        "session_type": "reduced",
        "estimated_duration_min": 25,
        "exercises": [
            {"exercise_id": 4, "sets": 3, "reps_min": 8, "reps_max": 10, "rest_seconds": 90,
             "target_rpe": 7.0},
            {"exercise_id": 10, "sets": 3, "reps_min": 8, "reps_max": 12, "rest_seconds": 90,
             "target_rpe": 7.0},
            {"exercise_id": 13, "sets": 2, "reps_min": 12, "reps_max": 15, "rest_seconds": 60,
             "replaces_exercise_id": 11},
        ],
        "rationale": "Fatiga moderada: una serie menos y remo con banda porque no hay poleas.",
        "warnings": [],
    }
    data.update(overrides)
    return FatigueAdjustmentAI.model_validate(data)


def test_allowed_exercises_filters_by_equipment() -> None:
    assert set(allowed_exercises(CATALOG, HOME)) == {4, 10, 13, 28}


def test_valid_proposal_accepted_with_catalog_names() -> None:
    limits = classify_risk(CheckIn(6, 7, 3, 60, HOME))
    result = check_ai_proposal(proposal(), make_plan(), limits, allowed_exercises(CATALOG, HOME))
    assert result.accepted, result.violations
    assert result.plan is not None
    assert result.plan.exercises[2].name == "Remo con banda elástica"
    assert result.plan.exercises[2].target_rpe == 8.0  # tope fijado aunque la IA no lo diera


def test_exercise_without_equipment_rejected() -> None:
    limits = classify_risk(CheckIn(6, 7, 3, 60, HOME))
    bad = proposal(exercises=[{"exercise_id": 11, "sets": 2, "reps_min": 8, "reps_max": 10,
                               "rest_seconds": 60}])
    result = check_ai_proposal(bad, make_plan(), limits, allowed_exercises(CATALOG, HOME))
    assert not result.accepted
    assert "no permitidos" in result.violations[0]


def test_more_volume_than_allowed_rejected() -> None:
    limits = classify_risk(CheckIn(8, 7, 3, 120, HOME))  # high → máx. 75 % de 14 series = 10
    heavy = proposal(exercises=[
        {"exercise_id": 4, "sets": 5, "reps_min": 8, "reps_max": 10, "rest_seconds": 60, "target_rpe": 7.0},
        {"exercise_id": 10, "sets": 5, "reps_min": 8, "reps_max": 10, "rest_seconds": 60, "target_rpe": 7.0},
        {"exercise_id": 28, "sets": 2, "reps_min": 8, "reps_max": 10, "rest_seconds": 60, "target_rpe": 7.0},
    ])
    result = check_ai_proposal(heavy, make_plan(), limits, allowed_exercises(CATALOG, HOME))
    assert not result.accepted
    assert any("volumen" in v for v in result.violations)


def test_rpe_above_cap_rejected() -> None:
    limits = classify_risk(CheckIn(8, 7, 3, 60, HOME))  # high → RPE ≤ 7
    hard = proposal(exercises=[{"exercise_id": 4, "sets": 2, "reps_min": 5, "reps_max": 6,
                                "rest_seconds": 90, "target_rpe": 9.0}])
    assert not check_ai_proposal(hard, make_plan(), limits, allowed_exercises(CATALOG, HOME)).accepted


def test_longer_than_available_time_rejected() -> None:
    limits = classify_risk(CheckIn(6, 7, 3, 10, HOME))
    result = check_ai_proposal(proposal(), make_plan(), limits, allowed_exercises(CATALOG, HOME))
    assert any("duración" in v for v in result.violations)


# --- Plausibilidad nutricional ------------------------------------------------------
def test_atwater_accepts_coherent_values() -> None:
    assert atwater_warning("Avena", 425, 18, 68, 9) is None


def test_atwater_flags_incoherent_values() -> None:
    warning = atwater_warning("Ensalada", 900, 20, 20, 20)
    assert warning is not None and "por encima" in warning


def test_label_low_confidence_status() -> None:
    raw = {"schema_version": "1.0", "is_valid_input": True, "confidence": 0.3,
           "per_100g": {"kcal": 100, "protein_g": 5, "carbs_g": 15, "fat_g": 2}, "warnings": []}
    assert assess_label(LabelScanAI.model_validate(raw)).status == "low_confidence"


def test_menu_budget_is_computed_by_backend() -> None:
    menu = MenuScanAI.model_validate({
        "schema_version": "1.0", "is_valid_input": True, "confidence": 0.8,
        "dishes": [
            {"name": "Ensalada César con pollo", "portion_description": "plato",
             "estimated": {"kcal": 520, "protein_g": 38, "carbs_g": 22, "fat_g": 31}, "confidence": 0.7},
            {"name": "Lubina con verduras", "portion_description": "plato",
             "estimated": {"kcal": 430, "protein_g": 42, "carbs_g": 18, "fat_g": 20}, "confidence": 0.75},
            {"name": "Hamburguesa con patatas", "portion_description": "plato",
             "estimated": {"kcal": 1050, "protein_g": 42, "carbs_g": 88, "fat_g": 58}, "confidence": 0.8},
        ],
        "recommendations": [{"dish_index": 1, "reason": "proteína"}, {"dish_index": 2, "reason": "x"}],
        "warnings": [],
    })
    result = assess_menu(menu, target_kcal=1786, consumed_kcal=886)
    assert result.remaining_kcal == 900
    assert result.fits_daily_budget == (1, 0)  # la hamburguesa queda fuera aunque la IA la recomiende
