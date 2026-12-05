"""Usuario actual, perfil con objetivos calculados y consentimiento de IA (RF-02, RNF-06).

Ruta: backend/app/api/v1/endpoints/users.py
"""

from __future__ import annotations

from datetime import UTC, date, datetime
from decimal import Decimal

from fastapi import APIRouter, Response

from app.api.deps import CurrentUser, DbSession
from app.core.errors import AppError
from app.db.models import UserProfile
from app.domain.rules.nutrition_calc import BodyProfile, compute_targets
from app.schemas.api import ConsentRequest, MeResponse, ProfileRequest, ProfileResponse, Targets

router = APIRouter(prefix="/users", tags=["users"])


def _profile_response(p: UserProfile) -> ProfileResponse:
    return ProfileResponse(
        birth_date=p.birth_date,
        sex=p.sex,
        height_cm=float(p.height_cm),
        weight_kg=float(p.weight_kg),
        activity_level=p.activity_level,
        goal=p.goal,
        experience_level=p.experience_level,
        training_place=p.training_place,
        days_available=p.days_available,
        targets=Targets(kcal=p.target_kcal, protein_g=p.target_protein_g,
                        carbs_g=p.target_carbs_g, fat_g=p.target_fat_g),
    )


@router.get("/me", response_model=MeResponse)
async def me(user: CurrentUser, db: DbSession) -> MeResponse:
    profile = await db.get(UserProfile, user.id)
    return MeResponse(
        id=user.id,
        email=user.email,
        role=user.role,
        ai_consent_at=user.ai_consent_at,
        profile=_profile_response(profile) if profile else None,
    )


@router.put("/me/profile", response_model=ProfileResponse)
async def put_profile(body: ProfileRequest, user: CurrentUser, db: DbSession) -> ProfileResponse:
    body_profile = BodyProfile(
        birth_date=body.birth_date,
        sex=body.sex,
        height_cm=body.height_cm,
        weight_kg=body.weight_kg,
        activity_level=body.activity_level,
        goal=body.goal,
    )
    try:
        targets = compute_targets(body_profile, date.today())  # el cliente nunca envía los objetivos
    except ValueError as exc:
        raise AppError(422, "VALIDATION_ERROR", str(exc)) from exc

    profile = await db.get(UserProfile, user.id)
    if profile is None:
        profile = UserProfile(user_id=user.id)
        db.add(profile)
    profile.birth_date = body.birth_date
    profile.sex = body.sex
    profile.height_cm = Decimal(str(body.height_cm))
    profile.weight_kg = Decimal(str(body.weight_kg))
    profile.activity_level = body.activity_level
    profile.goal = body.goal
    profile.experience_level = body.experience_level
    profile.training_place = body.training_place
    profile.days_available = body.days_available
    profile.target_kcal = targets.target_kcal
    profile.target_protein_g = targets.protein_g
    profile.target_carbs_g = targets.carbs_g
    profile.target_fat_g = targets.fat_g
    await db.commit()
    await db.refresh(profile)
    return _profile_response(profile)


@router.put("/me/ai-consent")
async def put_ai_consent(body: ConsentRequest, user: CurrentUser, db: DbSession) -> dict[str, datetime | None]:
    user.ai_consent_at = datetime.now(UTC) if body.accepted else None
    await db.commit()
    return {"ai_consent_at": user.ai_consent_at}


@router.delete("/me", status_code=204)
async def delete_me(user: CurrentUser, db: DbSession) -> Response:
    await db.delete(user)  # ON DELETE CASCADE borra todos sus datos (RGPD)
    await db.commit()
    return Response(status_code=204)
