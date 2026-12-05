"""Cálculo determinista de objetivos energéticos y de macronutrientes.

Ruta: backend/app/domain/rules/nutrition_calc.py

Fórmula de Mifflin-St Jeor para la tasa metabólica basal (TMB):
    hombre: 10·peso + 6,25·altura − 5·edad + 5
    mujer:  10·peso + 6,25·altura − 5·edad − 161
TDEE = TMB × factor de actividad; después se aplica el ajuste por objetivo.

Reparto de macros (decisión documentada en la memoria, cap. 5):
    proteína 1,8 g/kg · grasa 0,9 g/kg · el resto de kcal en carbohidratos.

Este módulo NO usa IA ni base de datos: mismo input → mismo output, siempre.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date
from typing import Literal

Sex = Literal["male", "female"]
ActivityLevel = Literal["sedentary", "light", "moderate", "active", "very_active"]
Goal = Literal["deficit", "maintenance", "surplus"]

ACTIVITY_FACTORS: dict[ActivityLevel, float] = {
    "sedentary": 1.2,
    "light": 1.375,
    "moderate": 1.55,
    "active": 1.725,
    "very_active": 1.9,
}
GOAL_ADJUSTMENT: dict[Goal, float] = {"deficit": -0.15, "maintenance": 0.0, "surplus": 0.10}

PROTEIN_G_PER_KG = 1.8
FAT_G_PER_KG = 0.9
KCAL_PER_G_PROTEIN = 4
KCAL_PER_G_CARBS = 4
KCAL_PER_G_FAT = 9

# Suelo de seguridad: nunca se propone menos que la TMB ni que estos mínimos.
MIN_KCAL: dict[Sex, int] = {"female": 1200, "male": 1500}


@dataclass(frozen=True, slots=True)
class BodyProfile:
    birth_date: date
    sex: Sex
    height_cm: float
    weight_kg: float
    activity_level: ActivityLevel
    goal: Goal


@dataclass(frozen=True, slots=True)
class NutritionTargets:
    bmr_kcal: int
    tdee_kcal: int
    target_kcal: int
    protein_g: int
    carbs_g: int
    fat_g: int
    floor_applied: bool


def age_on(birth_date: date, on: date) -> int:
    """Edad cumplida en una fecha concreta (las pruebas fijan `on` para ser reproducibles)."""
    had_birthday = (on.month, on.day) >= (birth_date.month, birth_date.day)
    return on.year - birth_date.year - (0 if had_birthday else 1)


def bmr_mifflin_st_jeor(profile: BodyProfile, on: date) -> float:
    age = age_on(profile.birth_date, on)
    base = 10 * profile.weight_kg + 6.25 * profile.height_cm - 5 * age
    return base + (5 if profile.sex == "male" else -161)


def compute_targets(profile: BodyProfile, on: date) -> NutritionTargets:
    """Objetivos diarios. Lanza ValueError si el perfil está fuera de rangos físicos."""
    _validate(profile, on)

    bmr = bmr_mifflin_st_jeor(profile, on)
    tdee = bmr * ACTIVITY_FACTORS[profile.activity_level]
    raw_target = tdee * (1 + GOAL_ADJUSTMENT[profile.goal])

    floor = max(round(bmr), MIN_KCAL[profile.sex])
    target = max(round(raw_target), floor)

    protein = round(PROTEIN_G_PER_KG * profile.weight_kg)
    fat = round(FAT_G_PER_KG * profile.weight_kg)
    remaining = target - protein * KCAL_PER_G_PROTEIN - fat * KCAL_PER_G_FAT
    carbs = max(0, remaining // KCAL_PER_G_CARBS)

    return NutritionTargets(
        bmr_kcal=round(bmr),
        tdee_kcal=round(tdee),
        target_kcal=target,
        protein_g=protein,
        carbs_g=int(carbs),
        fat_g=fat,
        floor_applied=target != round(raw_target),
    )


def _validate(profile: BodyProfile, on: date) -> None:
    age = age_on(profile.birth_date, on)
    if not 14 <= age <= 100:
        raise ValueError(f"edad fuera de rango: {age}")
    if not 100 <= profile.height_cm <= 250:
        raise ValueError(f"altura fuera de rango: {profile.height_cm} cm")
    if not 30 <= profile.weight_kg <= 300:
        raise ValueError(f"peso fuera de rango: {profile.weight_kg} kg")
