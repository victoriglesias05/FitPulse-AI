"""Escáner multimodal, diario nutricional y panel diario (RF-05, RF-06, RF-07).

Ruta: backend/app/api/v1/endpoints/nutrition.py
"""

from __future__ import annotations

from datetime import date
from decimal import Decimal
from typing import Annotated, Literal

from fastapi import APIRouter, File, Form, Response, UploadFile
from sqlalchemy import select

from app.api.deps import CurrentUser, DbSession, GatewayDep
from app.core.errors import AppError, not_found
from app.db.models import AIScanHistory, NutritionLog, UserProfile, WorkoutSession
from app.domain.rules.nutrition_plausibility import assess_label, assess_menu
from app.repositories.queries import (
    checkin_response,
    get_checkin,
    nutrition_summary,
    scan_response,
    session_response,
)
from app.schemas.ai.scans import LabelScanAI, MenuScanAI
from app.schemas.api import (
    DashboardResponse,
    NutritionLogRequest,
    NutritionLogResponse,
    NutritionSummary,
    ScanResponse,
)
from app.services.scanner_service import MAX_IMAGE_BYTES, ImageRejectedError, scan_image, validate_image

router = APIRouter(tags=["nutrition"])

_STATUS_FOR_CODE = {"IMAGE_TOO_LARGE": 413, "UNSUPPORTED_MEDIA_TYPE": 415, "EMPTY_IMAGE": 422}


def _dec(value: float | None) -> Decimal | None:
    return None if value is None else Decimal(str(value))


def _log_response(log: NutritionLog) -> NutritionLogResponse:
    return NutritionLogResponse(
        id=log.id,
        log_date=log.log_date,
        meal_type=log.meal_type,
        source=log.source,
        food_name=log.food_name,
        quantity_g=float(log.quantity_g) if log.quantity_g is not None else None,
        kcal=float(log.kcal),
        protein_g=float(log.protein_g),
        carbs_g=float(log.carbs_g),
        fat_g=float(log.fat_g),
        is_estimate=log.is_estimate,
        scan_id=log.scan_id,
    )


async def _assess_stored(db: DbSession, user_id: int, scan: AIScanHistory) -> tuple[list[str], list[int], int | None]:
    """Recalcula avisos y saldo para un escaneo guardado (el saldo cambia a lo largo del día)."""
    if scan.result is None:
        return [], [], None
    if scan.scan_type == "label":
        label = LabelScanAI.model_validate(scan.result, strict=False)
        return list(label.warnings) + list(assess_label(label).warnings), [], None
    menu = MenuScanAI.model_validate(scan.result, strict=False)
    profile = await db.get(UserProfile, user_id)
    summary = await nutrition_summary(db, user_id, date.today())
    assessed = assess_menu(menu, profile.target_kcal if profile else 0, summary.kcal)
    return list(menu.warnings) + list(assessed.warnings), list(assessed.fits_daily_budget), assessed.remaining_kcal


# --- Escáner ------------------------------------------------------------------------
@router.post("/scans", response_model=ScanResponse)
async def create_scan(
    user: CurrentUser,
    db: DbSession,
    gateway: GatewayDep,
    image: Annotated[UploadFile, File(description="JPEG, PNG o WebP de hasta 5 MB")],
    scan_type: Annotated[Literal["label", "menu"], Form()],
) -> ScanResponse:
    if user.ai_consent_at is None:
        raise AppError(403, "AI_CONSENT_REQUIRED",
                       "Debes aceptar el análisis de imágenes con IA antes de usar el escáner.")

    data = await image.read(MAX_IMAGE_BYTES + 1)
    try:
        validated = validate_image(data)
    except ImageRejectedError as exc:
        raise AppError(_STATUS_FOR_CODE[exc.code], exc.code, str(exc)) from exc

    # Caché: la misma imagen ya analizada con éxito no se vuelve a enviar a la IA.
    cached = await db.scalar(
        select(AIScanHistory)
        .where(AIScanHistory.user_id == user.id, AIScanHistory.scan_type == scan_type,
               AIScanHistory.image_sha256 == validated.sha256, AIScanHistory.status == "succeeded")
        .order_by(AIScanHistory.created_at.desc())
        .limit(1)
    )
    if cached is not None:
        warnings, fits, remaining = await _assess_stored(db, user.id, cached)
        return scan_response(cached, warnings=warnings, fits=fits, remaining=remaining, cached=True)

    profile = await db.get(UserProfile, user.id)
    summary = await nutrition_summary(db, user.id, date.today())
    outcome = await scan_image(
        validated,
        scan_type,
        gateway,
        goal=profile.goal if profile else "maintenance",
        target_kcal=profile.target_kcal if profile else 0,
        consumed_kcal=summary.kcal,
    )

    scan = AIScanHistory(
        user_id=user.id,
        scan_type=scan_type,
        image_sha256=validated.sha256,
        image_bytes=validated.size,
        mime_type=validated.mime_type,
        status=outcome.status,
        result=outcome.result,
        validation_errors=list(outcome.validation_errors) if outcome.status == "validation_failed" else None,
        confidence=_dec(round(outcome.confidence, 2)) if outcome.confidence is not None else None,
        ai_model=outcome.ai_model,
        latency_ms=outcome.latency_ms,
    )
    db.add(scan)
    await db.commit()
    await db.refresh(scan)
    return scan_response(
        scan,
        warnings=list(outcome.warnings),
        fits=list(outcome.fits_daily_budget),
        remaining=outcome.remaining_kcal,
        cached=False,
    )


@router.get("/scans", response_model=list[ScanResponse])
async def list_scans(user: CurrentUser, db: DbSession, limit: int = 20) -> list[ScanResponse]:
    rows = (
        await db.execute(
            select(AIScanHistory)
            .where(AIScanHistory.user_id == user.id)
            .order_by(AIScanHistory.created_at.desc())
            .limit(max(1, min(limit, 100)))
        )
    ).scalars().all()
    return [scan_response(s, warnings=[], fits=[], remaining=None, cached=False) for s in rows]


# --- Diario nutricional ---------------------------------------------------------------
@router.post("/nutrition/logs", status_code=201, response_model=NutritionLogResponse)
async def create_log(body: NutritionLogRequest, user: CurrentUser, db: DbSession) -> NutritionLogResponse:
    source, is_estimate = "manual", False
    if body.scan_id is not None:
        scan = await db.get(AIScanHistory, body.scan_id)
        if scan is None or scan.user_id != user.id:
            raise not_found("Escaneo")
        if scan.status not in ("succeeded", "low_confidence"):
            raise AppError(409, "CONFLICT", "Ese escaneo no produjo un resultado utilizable.")
        source, is_estimate = f"scan_{scan.scan_type}", True  # sigue siendo estimación aunque se edite

    log = NutritionLog(
        user_id=user.id,
        scan_id=body.scan_id,
        log_date=body.log_date,
        meal_type=body.meal_type,
        source=source,
        food_name=body.food_name,
        quantity_g=_dec(body.quantity_g),
        kcal=_dec(body.kcal),
        protein_g=_dec(body.protein_g),
        carbs_g=_dec(body.carbs_g),
        fat_g=_dec(body.fat_g),
        is_estimate=is_estimate,
    )
    db.add(log)
    await db.commit()
    await db.refresh(log)
    return _log_response(log)


@router.get("/nutrition/logs", response_model=list[NutritionLogResponse])
async def list_logs(user: CurrentUser, db: DbSession, day: date | None = None) -> list[NutritionLogResponse]:
    rows = (
        await db.execute(
            select(NutritionLog)
            .where(NutritionLog.user_id == user.id, NutritionLog.log_date == (day or date.today()))
            .order_by(NutritionLog.created_at)
        )
    ).scalars().all()
    return [_log_response(r) for r in rows]


@router.delete("/nutrition/logs/{log_id}", status_code=204)
async def delete_log(log_id: int, user: CurrentUser, db: DbSession) -> Response:
    log = await db.get(NutritionLog, log_id)
    if log is None or log.user_id != user.id:
        raise not_found("Registro")
    await db.delete(log)
    await db.commit()
    return Response(status_code=204)


@router.get("/nutrition/summary", response_model=NutritionSummary)
async def summary(user: CurrentUser, db: DbSession, day: date | None = None) -> NutritionSummary:
    return await nutrition_summary(db, user.id, day or date.today())


# --- Panel diario -------------------------------------------------------------------
@router.get("/dashboard/today", response_model=DashboardResponse)
async def dashboard(user: CurrentUser, db: DbSession) -> DashboardResponse:
    today = date.today()
    checkin = await get_checkin(db, user.id, today)
    session = await db.scalar(
        select(WorkoutSession).where(WorkoutSession.user_id == user.id, WorkoutSession.session_date == today)
    )
    scans = (
        await db.execute(
            select(AIScanHistory)
            .where(AIScanHistory.user_id == user.id)
            .order_by(AIScanHistory.created_at.desc())
            .limit(3)
        )
    ).scalars().all()
    return DashboardResponse(
        date=today,
        checkin=await checkin_response(db, checkin) if checkin else None,
        session=await session_response(db, session) if session else None,
        nutrition=await nutrition_summary(db, user.id, today),
        last_scans=[scan_response(s, warnings=[], fits=[], remaining=None, cached=False) for s in scans],
    )
