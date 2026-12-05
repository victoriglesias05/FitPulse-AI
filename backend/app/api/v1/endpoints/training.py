"""Check-in diario y sesiones adaptadas por fatiga (RF-04, RF-08).

Ruta: backend/app/api/v1/endpoints/training.py
"""

from __future__ import annotations

from datetime import date
from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Query
from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError

from app.api.deps import CurrentUser, DbSession, GatewayDep
from app.core.errors import AppError, not_found
from app.db.models import CheckinEquipment, DailyCheckin, Equipment, SessionAdjustment, WorkoutSession
from app.repositories.queries import (
    active_routine,
    adjustment_response,
    checkin_equipment_codes,
    checkin_response,
    get_checkin,
    load_catalog,
    routine_day_plan,
    session_response,
    to_domain_checkin,
)
from app.schemas.api import (
    AdjustmentResponse,
    AdjustRequest,
    CheckinRequest,
    CheckinResponse,
    SessionPatch,
    SessionResponse,
)
from app.services.fatigue_engine import adjust_session

router = APIRouter(tags=["training"])


# --- Check-in ---------------------------------------------------------------------
@router.post("/checkins", status_code=201, response_model=CheckinResponse)
async def create_checkin(body: CheckinRequest, user: CurrentUser, db: DbSession) -> CheckinResponse:
    if await get_checkin(db, user.id, body.checkin_date):
        raise AppError(409, "CONFLICT", "Ya hay un check-in para ese día.")

    codes = sorted(set(body.equipment_codes))
    equipment = (await db.execute(select(Equipment).where(Equipment.code.in_(codes)))).scalars().all()
    unknown = set(codes) - {e.code for e in equipment}
    if unknown:
        raise AppError(422, "VALIDATION_ERROR", "Material desconocido.",
                       [{"field": "equipment_codes", "issue": "unknown", "values": sorted(unknown)}])

    checkin = DailyCheckin(
        user_id=user.id,
        checkin_date=body.checkin_date,
        fatigue=body.fatigue,
        sleep_hours=Decimal(str(body.sleep_hours)),  # asyncpg exige Decimal para NUMERIC
        sleep_quality=body.sleep_quality,
        available_minutes=body.available_minutes,
        notes=body.notes,
    )
    db.add(checkin)
    try:
        await db.flush()
    except IntegrityError as exc:
        await db.rollback()
        raise AppError(409, "CONFLICT", "Ya hay un check-in para ese día.") from exc
    db.add_all(CheckinEquipment(checkin_id=checkin.id, equipment_id=e.id) for e in equipment)
    await db.commit()
    return await checkin_response(db, checkin)


@router.get("/checkins", response_model=list[CheckinResponse])
async def list_checkins(
    user: CurrentUser,
    db: DbSession,
    date_from: Annotated[date, Query(alias="from")],
    date_to: Annotated[date, Query(alias="to")],
) -> list[CheckinResponse]:
    rows = (
        await db.execute(
            select(DailyCheckin)
            .where(DailyCheckin.user_id == user.id, DailyCheckin.checkin_date.between(date_from, date_to))
            .order_by(DailyCheckin.checkin_date.desc())
        )
    ).scalars().all()
    return [await checkin_response(db, c) for c in rows]


# --- Ajuste de la sesión ------------------------------------------------------------
@router.post("/sessions/{session_date}/adjust", response_model=AdjustmentResponse)
async def adjust(
    session_date: date, body: AdjustRequest, user: CurrentUser, db: DbSession, gateway: GatewayDep
) -> AdjustmentResponse:
    checkin = await get_checkin(db, user.id, session_date)
    if checkin is None:
        raise AppError(404, "NOT_FOUND", "Primero registra el check-in de ese día.")
    routine = await active_routine(db, user.id)
    if routine is None:
        raise AppError(404, "NOT_FOUND", "No tienes una rutina activa.")
    original = await routine_day_plan(db, routine.id, session_date.isoweekday())
    if original is None:
        raise AppError(404, "NOT_FOUND", "Tu rutina no tiene entrenamiento ese día de la semana.")

    session = await db.scalar(
        select(WorkoutSession).where(WorkoutSession.user_id == user.id,
                                     WorkoutSession.session_date == session_date)
    )
    if session is not None and session.status == "completed":
        raise AppError(409, "CONFLICT", "La sesión de ese día ya está completada.")

    codes = await checkin_equipment_codes(db, checkin.id)
    outcome = await adjust_session(
        to_domain_checkin(checkin, codes), original, await load_catalog(db), gateway, use_ai=body.use_ai
    )

    if session is None:
        session = WorkoutSession(user_id=user.id, routine_id=routine.id, checkin_id=checkin.id,
                                 session_date=session_date, status="adjusted")
        db.add(session)
        await db.flush()
    else:
        session.status = "adjusted"
        session.checkin_id = checkin.id
        # Solo un ajuste aplicado por sesión: los anteriores quedan como historial.
        await db.execute(
            update(SessionAdjustment)
            .where(SessionAdjustment.session_id == session.id, SessionAdjustment.is_applied)
            .values(is_applied=False)
        )

    adjustment = SessionAdjustment(
        session_id=session.id,
        source=outcome.source,
        risk_level=outcome.risk_level,
        original_plan=outcome.original.model_dump(mode="json"),
        adjusted_plan=outcome.adjusted.model_dump(mode="json"),
        rationale=outcome.rationale[:1000],
        rules_applied=list(outcome.rules_applied),
        ai_model=outcome.ai_model,
        ai_latency_ms=outcome.ai_latency_ms,
        is_applied=True,
    )
    db.add(adjustment)
    await db.commit()

    response = adjustment_response(session, adjustment)
    return response.model_copy(update={"warnings": list(outcome.warnings)})


@router.get("/sessions", response_model=list[SessionResponse])
async def list_sessions(
    user: CurrentUser,
    db: DbSession,
    date_from: Annotated[date, Query(alias="from")],
    date_to: Annotated[date, Query(alias="to")],
) -> list[SessionResponse]:
    rows = (
        await db.execute(
            select(WorkoutSession)
            .where(WorkoutSession.user_id == user.id,
                   WorkoutSession.session_date.between(date_from, date_to))
            .order_by(WorkoutSession.session_date.desc())
        )
    ).scalars().all()
    return [await session_response(db, s) for s in rows]


@router.get("/sessions/{session_id}", response_model=SessionResponse)
async def get_session(session_id: int, user: CurrentUser, db: DbSession) -> SessionResponse:
    session = await db.get(WorkoutSession, session_id)
    if session is None or session.user_id != user.id:  # 404 también si es ajena
        raise not_found("Sesión")
    return await session_response(db, session)


@router.patch("/sessions/{session_id}", response_model=SessionResponse)
async def patch_session(session_id: int, body: SessionPatch, user: CurrentUser, db: DbSession) -> SessionResponse:
    session = await db.get(WorkoutSession, session_id)
    if session is None or session.user_id != user.id:
        raise not_found("Sesión")
    for field, value in body.model_dump(exclude_unset=True).items():
        setattr(session, field, value)
    if session.status == "completed" and session.completed_at is None:
        raise AppError(422, "VALIDATION_ERROR", "Una sesión completada necesita completed_at.")
    try:
        await db.commit()
    except IntegrityError as exc:
        await db.rollback()
        raise AppError(422, "VALIDATION_ERROR", "Datos de la sesión incoherentes.") from exc
    await db.refresh(session)
    return await session_response(db, session)
