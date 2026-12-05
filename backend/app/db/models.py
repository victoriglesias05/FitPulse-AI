"""Modelos SQLAlchemy 2.0 que reflejan `database/schema.sql`.

Ruta: backend/app/db/models.py

La fuente de verdad del esquema es `schema.sql` (restricciones CHECK, índices
parciales, vista y triggers). Estos modelos solo describen columnas y relaciones
para poder consultar e insertar desde Python; no se usan para crear tablas.
"""

from __future__ import annotations

from datetime import date, datetime
from decimal import Decimal
from typing import Any

from sqlalchemy import (
    BigInteger,
    Boolean,
    Date,
    DateTime,
    ForeignKey,
    Identity,
    Integer,
    MetaData,
    Numeric,
    SmallInteger,
    String,
    Text,
    text,
)
from sqlalchemy.dialects.postgresql import ARRAY, JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

NOW = text("now()")


class Base(DeclarativeBase):
    metadata = MetaData(schema="fitpulse")


class User(Base):
    __tablename__ = "users"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    email: Mapped[str] = mapped_column(String)  # CITEXT en la BD
    password_hash: Mapped[str] = mapped_column(Text)
    role: Mapped[str] = mapped_column(Text, server_default=text("'user'"))
    is_active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    ai_consent_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class UserProfile(Base):
    __tablename__ = "user_profiles"

    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    birth_date: Mapped[date] = mapped_column(Date)
    sex: Mapped[str] = mapped_column(Text)
    height_cm: Mapped[Decimal] = mapped_column(Numeric(5, 1))
    weight_kg: Mapped[Decimal] = mapped_column(Numeric(5, 1))
    activity_level: Mapped[str] = mapped_column(Text)
    goal: Mapped[str] = mapped_column(Text)
    experience_level: Mapped[str] = mapped_column(Text, server_default=text("'beginner'"))
    target_kcal: Mapped[int] = mapped_column(Integer)
    target_protein_g: Mapped[int] = mapped_column(Integer)
    target_carbs_g: Mapped[int] = mapped_column(Integer)
    target_fat_g: Mapped[int] = mapped_column(Integer)
    training_place: Mapped[str] = mapped_column(Text, server_default=text("'gym'"))
    days_available: Mapped[int] = mapped_column(SmallInteger, server_default=text("3"))
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class Equipment(Base):
    __tablename__ = "equipment"

    id: Mapped[int] = mapped_column(SmallInteger, Identity(always=True), primary_key=True)
    code: Mapped[str] = mapped_column(Text, unique=True)
    name: Mapped[str] = mapped_column(Text)


class Exercise(Base):
    __tablename__ = "exercises"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    name: Mapped[str] = mapped_column(Text, unique=True)
    muscle_group: Mapped[str] = mapped_column(Text)
    movement_pattern: Mapped[str] = mapped_column(Text)
    difficulty: Mapped[int] = mapped_column(SmallInteger)
    description: Mapped[str | None] = mapped_column(Text)
    is_active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class ExerciseEquipment(Base):
    __tablename__ = "exercise_equipment"

    exercise_id: Mapped[int] = mapped_column(ForeignKey("exercises.id", ondelete="CASCADE"), primary_key=True)
    equipment_id: Mapped[int] = mapped_column(ForeignKey("equipment.id"), primary_key=True)


class WorkoutRoutine(Base):
    __tablename__ = "workout_routines"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    name: Mapped[str] = mapped_column(Text)
    description: Mapped[str | None] = mapped_column(Text)
    is_active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    source_template_id: Mapped[int | None] = mapped_column(
        ForeignKey("program_templates.id", ondelete="SET NULL")
    )
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class RoutineExercise(Base):
    __tablename__ = "routine_exercises"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    routine_id: Mapped[int] = mapped_column(ForeignKey("workout_routines.id", ondelete="CASCADE"))
    exercise_id: Mapped[int] = mapped_column(ForeignKey("exercises.id"))
    day_of_week: Mapped[int] = mapped_column(SmallInteger)
    position: Mapped[int] = mapped_column(SmallInteger)
    sets: Mapped[int] = mapped_column(SmallInteger)
    reps_min: Mapped[int] = mapped_column(SmallInteger)
    reps_max: Mapped[int] = mapped_column(SmallInteger)
    rest_seconds: Mapped[int] = mapped_column(SmallInteger)
    target_rpe: Mapped[Decimal | None] = mapped_column(Numeric(3, 1))


class DailyCheckin(Base):
    __tablename__ = "daily_checkins"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    checkin_date: Mapped[date] = mapped_column(Date)
    fatigue: Mapped[int] = mapped_column(SmallInteger)
    sleep_hours: Mapped[Decimal] = mapped_column(Numeric(3, 1))
    sleep_quality: Mapped[int] = mapped_column(SmallInteger)
    available_minutes: Mapped[int] = mapped_column(SmallInteger)
    notes: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class CheckinEquipment(Base):
    __tablename__ = "checkin_equipment"

    checkin_id: Mapped[int] = mapped_column(
        ForeignKey("daily_checkins.id", ondelete="CASCADE"), primary_key=True
    )
    equipment_id: Mapped[int] = mapped_column(ForeignKey("equipment.id"), primary_key=True)


class WorkoutSession(Base):
    __tablename__ = "workout_sessions"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    routine_id: Mapped[int | None] = mapped_column(ForeignKey("workout_routines.id", ondelete="SET NULL"))
    checkin_id: Mapped[int | None] = mapped_column(ForeignKey("daily_checkins.id", ondelete="SET NULL"))
    session_date: Mapped[date] = mapped_column(Date)
    status: Mapped[str] = mapped_column(Text, server_default=text("'planned'"))
    started_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    duration_minutes: Mapped[int | None] = mapped_column(SmallInteger)
    perceived_effort: Mapped[int | None] = mapped_column(SmallInteger)
    notes: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class SessionAdjustment(Base):
    __tablename__ = "session_adjustments"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    session_id: Mapped[int] = mapped_column(ForeignKey("workout_sessions.id", ondelete="CASCADE"))
    source: Mapped[str] = mapped_column(Text)
    risk_level: Mapped[str] = mapped_column(Text)
    original_plan: Mapped[dict[str, Any]] = mapped_column(JSONB)
    adjusted_plan: Mapped[dict[str, Any]] = mapped_column(JSONB)
    rationale: Mapped[str] = mapped_column(Text)
    rules_applied: Mapped[list[str]] = mapped_column(ARRAY(Text), server_default=text("'{}'"))
    ai_model: Mapped[str | None] = mapped_column(Text)
    ai_latency_ms: Mapped[int | None] = mapped_column(Integer)
    is_applied: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class AIScanHistory(Base):
    __tablename__ = "ai_scan_history"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    scan_type: Mapped[str] = mapped_column(Text)
    image_sha256: Mapped[str] = mapped_column(String(64))
    image_bytes: Mapped[int] = mapped_column(Integer)
    mime_type: Mapped[str] = mapped_column(Text)
    status: Mapped[str] = mapped_column(Text)
    # none_as_null: un None de Python debe ser NULL de SQL (no el JSON `null`), o fallan los CHECK.
    result: Mapped[dict[str, Any] | None] = mapped_column(JSONB(none_as_null=True))
    validation_errors: Mapped[list[str] | None] = mapped_column(JSONB(none_as_null=True))
    confidence: Mapped[Decimal | None] = mapped_column(Numeric(3, 2))
    ai_model: Mapped[str | None] = mapped_column(Text)
    latency_ms: Mapped[int | None] = mapped_column(Integer)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class NutritionLog(Base):
    __tablename__ = "nutrition_logs"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    scan_id: Mapped[int | None] = mapped_column(ForeignKey("ai_scan_history.id", ondelete="SET NULL"))
    log_date: Mapped[date] = mapped_column(Date)
    meal_type: Mapped[str] = mapped_column(Text)
    source: Mapped[str] = mapped_column(Text)
    food_name: Mapped[str] = mapped_column(Text)
    quantity_g: Mapped[Decimal | None] = mapped_column(Numeric(6, 1))
    kcal: Mapped[Decimal] = mapped_column(Numeric(6, 1))
    protein_g: Mapped[Decimal] = mapped_column(Numeric(5, 1))
    carbs_g: Mapped[Decimal] = mapped_column(Numeric(5, 1))
    fat_g: Mapped[Decimal] = mapped_column(Numeric(5, 1))
    is_estimate: Mapped[bool] = mapped_column(Boolean, server_default=text("false"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=NOW)


class ProgramTemplate(Base):
    """Programa predefinido (database/migrations/001_program_templates.sql)."""

    __tablename__ = "program_templates"

    id: Mapped[int] = mapped_column(SmallInteger, Identity(always=True), primary_key=True)
    slug: Mapped[str] = mapped_column(Text, unique=True)
    name: Mapped[str] = mapped_column(Text)
    goal: Mapped[str] = mapped_column(Text)
    level: Mapped[str] = mapped_column(Text)
    equipment_profile: Mapped[str] = mapped_column(Text)
    days_per_week: Mapped[int] = mapped_column(SmallInteger)
    duration_weeks: Mapped[int] = mapped_column(SmallInteger)
    summary: Mapped[str] = mapped_column(Text)
    description: Mapped[str] = mapped_column(Text)
    is_active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))


class ProgramTemplateExercise(Base):
    __tablename__ = "program_template_exercises"

    id: Mapped[int] = mapped_column(BigInteger, Identity(always=True), primary_key=True)
    template_id: Mapped[int] = mapped_column(ForeignKey("program_templates.id", ondelete="CASCADE"))
    exercise_id: Mapped[int] = mapped_column(ForeignKey("exercises.id"))
    day_of_week: Mapped[int] = mapped_column(SmallInteger)
    day_name: Mapped[str] = mapped_column(Text)
    position: Mapped[int] = mapped_column(SmallInteger)
    sets: Mapped[int] = mapped_column(SmallInteger)
    reps_min: Mapped[int] = mapped_column(SmallInteger)
    reps_max: Mapped[int] = mapped_column(SmallInteger)
    rest_seconds: Mapped[int] = mapped_column(SmallInteger)
    target_rpe: Mapped[Decimal | None] = mapped_column(Numeric(3, 1))
