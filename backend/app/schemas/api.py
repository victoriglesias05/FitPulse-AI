"""Contratos de entrada y salida de la API REST v1 (DTOs).

Ruta: backend/app/schemas/api.py

Toda petición se valida aquí antes de llegar a los servicios. Los rangos
coinciden con los CHECK de schema.sql, así un error se detecta con un 422
claro en lugar de un fallo de base de datos.
"""

from __future__ import annotations

from datetime import date, datetime
from typing import Annotated, Any, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

from app.schemas.plans import SessionPlan

EMAIL_PATTERN = r"^[^@\s]+@[^@\s]+\.[^@\s]+$"


class APIModel(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


# --- Autenticación ----------------------------------------------------------------
class RegisterRequest(APIModel):
    email: Annotated[str, Field(pattern=EMAIL_PATTERN, max_length=254)]
    password: Annotated[str, Field(min_length=8, max_length=72)]

    @field_validator("password")
    @classmethod
    def _strong_enough(cls, value: str) -> str:
        if not any(c.isalpha() for c in value) or not any(c.isdigit() for c in value):
            raise ValueError("la contraseña debe tener al menos una letra y un número")
        if len(value.encode("utf-8")) > 72:
            raise ValueError("la contraseña supera 72 bytes")
        return value


class LoginRequest(APIModel):
    email: Annotated[str, Field(max_length=254)]
    password: Annotated[str, Field(max_length=200)]


class RefreshRequest(APIModel):
    refresh_token: str


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: Literal["bearer"] = "bearer"
    expires_in: int


class UserCreated(BaseModel):
    id: int
    email: str
    role: str


# --- Perfil -----------------------------------------------------------------------
class ProfileRequest(APIModel):
    birth_date: date
    sex: Literal["male", "female"]
    height_cm: Annotated[float, Field(ge=100, le=250)]
    weight_kg: Annotated[float, Field(ge=30, le=300)]
    activity_level: Literal["sedentary", "light", "moderate", "active", "very_active"]
    goal: Literal["deficit", "maintenance", "surplus"]
    experience_level: Literal["beginner", "intermediate", "advanced"] = "beginner"
    training_place: Literal["gym", "home", "bodyweight"] = "gym"
    days_available: Annotated[int, Field(ge=2, le=6)] = 3


class Targets(BaseModel):
    kcal: int
    protein_g: int
    carbs_g: int
    fat_g: int


class ProfileResponse(BaseModel):
    birth_date: date
    sex: str
    height_cm: float
    weight_kg: float
    activity_level: str
    goal: str
    experience_level: str
    training_place: str
    days_available: int
    targets: Targets


class MeResponse(BaseModel):
    id: int
    email: str
    role: str
    ai_consent_at: datetime | None
    profile: ProfileResponse | None


class ConsentRequest(APIModel):
    accepted: bool


# --- Check-in y sesiones ---------------------------------------------------------------
class CheckinRequest(APIModel):
    checkin_date: date
    fatigue: Annotated[int, Field(ge=1, le=10)]
    sleep_hours: Annotated[float, Field(ge=0, le=24)]
    sleep_quality: Annotated[int, Field(ge=1, le=5)]
    available_minutes: Annotated[int, Field(ge=10, le=240)]
    equipment_codes: Annotated[list[str], Field(default_factory=list, max_length=20)]
    notes: Annotated[str | None, Field(max_length=500)] = None


class CheckinResponse(BaseModel):
    id: int
    checkin_date: date
    fatigue: int
    sleep_hours: float
    sleep_quality: int
    available_minutes: int
    equipment_codes: list[str]
    risk_level: str
    rules_applied: list[str]


class AdjustRequest(APIModel):
    use_ai: bool = True


class AdjustmentResponse(BaseModel):
    session_id: int
    session_date: date
    risk_level: str
    source: Literal["rules", "ai", "fallback"]
    rules_applied: list[str]
    original: SessionPlan
    adjusted: SessionPlan
    rationale: str
    warnings: list[str]
    ai_model: str | None
    is_estimate: bool = False


class SessionResponse(BaseModel):
    id: int
    session_date: date
    status: str
    duration_minutes: int | None
    perceived_effort: int | None
    notes: str | None
    adjustment: AdjustmentResponse | None


class SessionPatch(APIModel):
    status: Literal["planned", "adjusted", "completed", "skipped"] | None = None
    started_at: datetime | None = None
    completed_at: datetime | None = None
    duration_minutes: Annotated[int | None, Field(ge=1, le=300)] = None
    perceived_effort: Annotated[int | None, Field(ge=1, le=10)] = None
    notes: Annotated[str | None, Field(max_length=1000)] = None


# --- Escáner y nutrición ----------------------------------------------------------------
class ScanResponse(BaseModel):
    scan_id: int
    scan_type: Literal["label", "menu"]
    status: str
    is_estimate: bool = True
    result: dict[str, Any] | None
    confidence: float | None
    fits_daily_budget: list[int]
    remaining_kcal: int | None
    validation_warnings: list[str]
    cached: bool


class NutritionLogRequest(APIModel):
    log_date: date
    meal_type: Literal["breakfast", "lunch", "dinner", "snack"]
    food_name: Annotated[str, Field(min_length=1, max_length=120)]
    quantity_g: Annotated[float | None, Field(gt=0, le=5000)] = None
    kcal: Annotated[float, Field(ge=0, le=5000)]
    protein_g: Annotated[float, Field(ge=0, le=500)]
    carbs_g: Annotated[float, Field(ge=0, le=500)]
    fat_g: Annotated[float, Field(ge=0, le=500)]
    scan_id: int | None = None


class NutritionLogResponse(BaseModel):
    id: int
    log_date: date
    meal_type: str
    source: str
    food_name: str
    quantity_g: float | None
    kcal: float
    protein_g: float
    carbs_g: float
    fat_g: float
    is_estimate: bool
    scan_id: int | None


class NutritionSummary(BaseModel):
    date: date
    kcal: float
    protein_g: float
    carbs_g: float
    fat_g: float
    entries: int
    has_estimates: bool
    targets: Targets | None
    kcal_remaining: int | None


class DashboardResponse(BaseModel):
    date: date
    checkin: CheckinResponse | None
    session: SessionResponse | None
    nutrition: NutritionSummary
    last_scans: list[ScanResponse]


# --- Catálogo -------------------------------------------------------------------------
MuscleGroup = Literal["chest", "back", "legs", "glutes", "shoulders", "arms", "core", "full_body"]
MovementPattern = Literal["push", "pull", "squat", "hinge", "lunge", "carry", "core", "mobility", "cardio"]


class EquipmentResponse(BaseModel):
    id: int
    code: str
    name: str


class ExerciseResponse(BaseModel):
    id: int
    name: str
    muscle_group: str
    movement_pattern: str
    difficulty: int
    description: str | None
    is_active: bool
    equipment_codes: list[str]


class ExerciseCreate(APIModel):
    name: Annotated[str, Field(min_length=3, max_length=80)]
    muscle_group: MuscleGroup
    movement_pattern: MovementPattern
    difficulty: Annotated[int, Field(ge=1, le=3)]
    description: Annotated[str | None, Field(max_length=500)] = None
    equipment_codes: Annotated[list[str], Field(default_factory=list, max_length=10)]


class ExercisePatch(APIModel):
    name: Annotated[str | None, Field(min_length=3, max_length=80)] = None
    muscle_group: MuscleGroup | None = None
    movement_pattern: MovementPattern | None = None
    difficulty: Annotated[int | None, Field(ge=1, le=3)] = None
    description: Annotated[str | None, Field(max_length=500)] = None
    is_active: bool | None = None
    equipment_codes: Annotated[list[str] | None, Field(max_length=10)] = None


# --- Rutinas ------------------------------------------------------------------------------
class RoutineExerciseIn(APIModel):
    exercise_id: Annotated[int, Field(ge=1)]
    day_of_week: Annotated[int, Field(ge=1, le=7)]
    position: Annotated[int, Field(ge=1, le=20)]
    sets: Annotated[int, Field(ge=1, le=10)]
    reps_min: Annotated[int, Field(ge=1, le=50)]
    reps_max: Annotated[int, Field(ge=1, le=50)]
    rest_seconds: Annotated[int, Field(ge=0, le=600)]
    target_rpe: Annotated[float | None, Field(ge=1, le=10)] = None

    @model_validator(mode="after")
    def _reps(self) -> RoutineExerciseIn:
        if self.reps_max < self.reps_min:
            raise ValueError("reps_max debe ser >= reps_min")
        return self


class RoutineIn(APIModel):
    name: Annotated[str, Field(min_length=3, max_length=80)]
    description: Annotated[str | None, Field(max_length=500)] = None
    is_active: bool = True
    exercises: Annotated[list[RoutineExerciseIn], Field(min_length=1, max_length=70)]

    @model_validator(mode="after")
    def _unique_slots(self) -> RoutineIn:
        slots = [(e.day_of_week, e.position) for e in self.exercises]
        if len(slots) != len(set(slots)):
            raise ValueError("hay dos ejercicios con el mismo día y posición")
        return self


class RoutineExerciseOut(RoutineExerciseIn):
    model_config = ConfigDict(extra="ignore")
    id: int
    exercise_name: str


class RoutineSummary(BaseModel):
    id: int
    name: str
    description: str | None
    is_active: bool
    program_slug: str | None = None
    training_days: list[int]
    exercise_count: int


class RoutineDetail(RoutineSummary):
    exercises: list[RoutineExerciseOut]



# --- Programas predefinidos --------------------------------------------------------------
class ProgramSummary(BaseModel):
    slug: str
    name: str
    goal: str
    level: str
    equipment_profile: str
    days_per_week: int
    duration_weeks: int
    summary: str
    exercise_count: int
    score: int | None = None
    feasible: bool = True
    recommended: bool = False
    reasons: list[str] = Field(default_factory=list)


class ProgramDayExercise(BaseModel):
    exercise_id: int
    name: str
    muscle_group: str
    sets: int
    reps_min: int
    reps_max: int
    rest_seconds: int
    target_rpe: float | None


class ProgramDay(BaseModel):
    day_of_week: int
    day_name: str
    exercises: list[ProgramDayExercise]


class ProgramDetail(ProgramSummary):
    description: str
    days: list[ProgramDay]
