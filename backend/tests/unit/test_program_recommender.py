"""Pruebas del recomendador de programas.

Ruta: backend/tests/unit/test_program_recommender.py
"""

from __future__ import annotations

from app.domain.rules.program_recommender import ProgramInfo, UserPreferences, rank_programs, score_program

PROGRAMS = [
    ProgramInfo("perdida-grasa-full-body-3", "fat_loss", "beginner", "gym", 3),
    ProgramInfo("hipertrofia-torso-pierna-4", "hypertrophy", "intermediate", "gym", 4),
    ProgramInfo("definicion-ppl-3", "definition", "intermediate", "gym", 3),
    ProgramInfo("fuerza-basica-3", "strength", "intermediate", "gym", 3),
    ProgramInfo("casa-sin-material-3", "general", "beginner", "bodyweight", 3),
    ProgramInfo("casa-mancuernas-4", "hypertrophy", "beginner", "home", 4),
]


def top(prefs: UserPreferences) -> str:
    return rank_programs(PROGRAMS, prefs)[0].slug


def test_deficit_beginner_gym_gets_fat_loss() -> None:
    assert top(UserPreferences("deficit", "beginner", "gym", 3)) == "perdida-grasa-full-body-3"


def test_surplus_intermediate_gym_gets_hypertrophy() -> None:
    assert top(UserPreferences("surplus", "intermediate", "gym", 4)) == "hipertrofia-torso-pierna-4"


def test_maintenance_intermediate_gets_definition() -> None:
    assert top(UserPreferences("maintenance", "intermediate", "gym", 3)) == "definicion-ppl-3"


def test_home_user_never_gets_gym_program() -> None:
    ranked = rank_programs(PROGRAMS, UserPreferences("surplus", "beginner", "home", 4))
    assert ranked[0].slug == "casa-mancuernas-4"
    gym = [r for r in ranked if r.slug == "hipertrofia-torso-pierna-4"][0]
    assert not gym.feasible and gym.score == 0 and not gym.recommended


def test_bodyweight_user_only_bodyweight_feasible() -> None:
    ranked = rank_programs(PROGRAMS, UserPreferences("deficit", "beginner", "bodyweight", 3))
    assert [r.slug for r in ranked if r.feasible] == ["casa-sin-material-3"]
    assert ranked[0].recommended


def test_at_most_two_recommended_and_reasons_present() -> None:
    ranked = rank_programs(PROGRAMS, UserPreferences("surplus", "intermediate", "gym", 3))
    assert 1 <= sum(r.recommended for r in ranked) <= 2
    assert all(r.reasons for r in ranked)


def test_harder_level_is_flagged() -> None:
    s = score_program(PROGRAMS[3], UserPreferences("maintenance", "beginner", "gym", 3))
    assert "Exigente para tu nivel actual" in s.reasons


def test_ranking_is_deterministic() -> None:
    prefs = UserPreferences("maintenance", "beginner", "gym", 3)
    assert rank_programs(PROGRAMS, prefs) == rank_programs(list(reversed(PROGRAMS)), prefs)
