# FitPulse AI · Especificación de la API REST v1

Ruta: `docs/api/endpoints.md` · Base URL: `http://localhost:8000/api/v1` · Formato: JSON (UTF-8), salvo subida de imágenes (`multipart/form-data`).

La especificación OpenAPI completa la genera FastAPI en `/docs` (Swagger) y `/openapi.json` a partir de la Fase 3; este documento es el contrato de diseño que la implementación debe cumplir.

## Convenciones

- **Autenticación:** `Authorization: Bearer <access_token>`. Access token de 15 min, refresh token de 7 días. Claims: `sub` (id de usuario), `role`, `exp`, `type` (`access` | `refresh`).
- **Propiedad de los datos:** todo recurso se filtra por `user_id = sub`. Pedir un recurso ajeno devuelve `404` (no `403`) para no revelar que existe.
- **Fechas:** `YYYY-MM-DD` (fecha local del usuario); marcas de tiempo en ISO 8601 con zona.
- **Paginación:** `?limit=` (1-100, por defecto 20) y `?cursor=` opaco; respuesta `{ "items": [...], "next_cursor": "..." | null }`.
- **Errores:** formato único en todos los endpoints:

```json
{
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "La fatiga debe estar entre 1 y 10.",
    "details": [{ "field": "fatigue", "issue": "less_than_equal", "limit": 10 }],
    "request_id": "6f1c2b9e"
  }
}
```

| HTTP | `code` | Cuándo |
| --- | --- | --- |
| 400 | `BAD_REQUEST` | Petición mal formada |
| 401 | `UNAUTHORIZED` / `TOKEN_EXPIRED` | Sin token, token inválido o caducado |
| 403 | `FORBIDDEN` / `AI_CONSENT_REQUIRED` | Rol insuficiente; escaneo sin consentimiento de IA |
| 404 | `NOT_FOUND` | No existe o no es del usuario |
| 409 | `CONFLICT` | Duplicado (email, check-in del mismo día, rutina activa) |
| 413 | `IMAGE_TOO_LARGE` | Imagen > 5 MB |
| 415 | `UNSUPPORTED_MEDIA_TYPE` | Imagen que no es JPEG, PNG ni WebP |
| 422 | `VALIDATION_ERROR` | Falla la validación Pydantic |
| 429 | `RATE_LIMITED` | Más de 20 llamadas de IA por usuario y hora |
| 500 | `INTERNAL_ERROR` | Error no controlado (sin detalles internos) |

> Un fallo de la IA **nunca** devuelve 5xx al cliente: el backend responde `200` con `source: "fallback"` (ajuste) o `status: "ai_error" | "timeout"` (escáner) y la app ofrece la alternativa determinista.

## Endpoints

### Autenticación — `auth`

| Método | Ruta | Auth | Cuerpo → Respuesta | Códigos |
| --- | --- | --- | --- | --- |
| POST | `/auth/register` | — | `{email, password}` → `201 {id, email, role}` | 201, 409, 422 |
| POST | `/auth/login` | — | `{email, password}` → `{access_token, refresh_token, token_type: "bearer", expires_in: 900}` | 200, 401, 422 |
| POST | `/auth/refresh` | refresh | `{refresh_token}` → nuevo par de tokens | 200, 401 |
| POST | `/auth/logout` | access | — → `204` (el cliente borra los tokens; el refresh se invalida en lista de revocación) | 204, 401 |

Contraseña: 8-72 caracteres (límite de bcrypt), al menos una letra y un número.

### Usuario y perfil — `users`

| Método | Ruta | Auth | Cuerpo → Respuesta | Códigos |
| --- | --- | --- | --- | --- |
| GET | `/users/me` | access | → `{id, email, role, ai_consent_at, profile | null}` | 200, 401 |
| PUT | `/users/me/profile` | access | `{birth_date, sex, height_cm, weight_kg, activity_level, goal, experience_level}` → perfil con `targets` calculados | 200, 422 |
| PUT | `/users/me/ai-consent` | access | `{accepted: bool}` → `{ai_consent_at}` | 200 |
| DELETE | `/users/me` | access | — → `204`, borrado en cascada (RGPD) | 204 |

Los objetivos (`target_kcal`, `target_protein_g`, `target_carbs_g`, `target_fat_g`) **no se aceptan en la petición**: los calcula siempre el backend.

### Catálogo — `exercises`, `equipment`

| Método | Ruta | Auth | Notas | Códigos |
| --- | --- | --- | --- | --- |
| GET | `/equipment` | access | Lista de material | 200 |
| GET | `/exercises` | access | Filtros `?muscle_group=&movement_pattern=&equipment=dumbbells,bench&q=` | 200 |
| POST | `/admin/exercises` | admin | Alta de ejercicio con `equipment_codes` | 201, 403, 409, 422 |
| PATCH | `/admin/exercises/{id}` | admin | Edición o `is_active=false` (nunca borrado si está en uso) | 200, 403, 404 |

### Rutinas — `routines`

| Método | Ruta | Auth | Cuerpo → Respuesta | Códigos |
| --- | --- | --- | --- | --- |
| GET | `/routines` | access | → lista de rutinas (sin ejercicios) | 200 |
| POST | `/routines` | access | `{name, description?, is_active, exercises: [{exercise_id, day_of_week, position, sets, reps_min, reps_max, rest_seconds, target_rpe?}]}` | 201, 409, 422 |
| GET | `/routines/{id}` | access | → rutina con ejercicios agrupados por día | 200, 404 |
| PUT | `/routines/{id}` | access | Reemplazo completo (transacción única) | 200, 404, 422 |
| DELETE | `/routines/{id}` | access | Las sesiones pasadas conservan su snapshot | 204, 404 |

### Check-in y sesiones — `checkins`, `sessions`

| Método | Ruta | Auth | Cuerpo → Respuesta | Códigos |
| --- | --- | --- | --- | --- |
| POST | `/checkins` | access | `{checkin_date, fatigue, sleep_hours, sleep_quality, available_minutes, equipment_codes[], notes?}` → check-in + `risk_level` previo | 201, 409, 422 |
| GET | `/checkins?from=&to=` | access | Histórico | 200 |
| POST | `/sessions/{date}/adjust` | access | `{use_ai: true}` → `AdjustmentResponse` (abajo) | 200, 404 (sin check-in o sin rutina ese día), 429 |
| GET | `/sessions?from=&to=` | access | Sesiones con su ajuste aplicado | 200 |
| GET | `/sessions/{id}` | access | Sesión + todos los ajustes (aplicado y propuestas) | 200, 404 |
| PATCH | `/sessions/{id}` | access | `{status, started_at?, completed_at?, duration_minutes?, perceived_effort?, notes?}` | 200, 404, 422 |

**`AdjustmentResponse`** (lo que recibe la app tras el ajuste):

```json
{
  "session_id": 42,
  "risk_level": "moderate",
  "source": "ai",
  "rules_applied": ["R3_MODERATE_CAP_RPE_8"],
  "original": { "$ref": "docs/api/schemas/session_plan.schema.json" },
  "adjusted": { "$ref": "docs/api/schemas/session_plan.schema.json" },
  "rationale": "Fatiga 6/10 y 6 h de sueño: ...",
  "warnings": [],
  "is_estimate": false
}
```

`source` vale `rules` (bloqueo o riesgo bajo, sin IA), `ai` (propuesta de IA validada) o `fallback` (la IA falló o su respuesta no pasó la validación).

### Escáner — `scans`

| Método | Ruta | Auth | Cuerpo → Respuesta | Códigos |
| --- | --- | --- | --- | --- |
| POST | `/scans` | access | `multipart/form-data`: `image` (≤ 5 MB, JPEG/PNG/WebP), `scan_type` (`label` \| `menu`), `log_date?` → `ScanResponse` | 200, 403 `AI_CONSENT_REQUIRED`, 413, 415, 429 |
| GET | `/scans?limit=&cursor=` | access | Histórico de escaneos | 200 |
| GET | `/scans/{id}` | access | Escaneo con resultado | 200, 404 |

**`ScanResponse`:**

```json
{
  "scan_id": 17,
  "scan_type": "menu",
  "status": "succeeded",
  "is_estimate": true,
  "result": { "$ref": "docs/api/schemas/menu_scan_ai.schema.json" },
  "fits_daily_budget": [0, 1],
  "remaining_kcal": 900,
  "validation_warnings": ["Ensalada César: kcal declaradas un 9 % por encima de la suma de macros."],
  "cached": false
}
```

`status`: `succeeded`, `low_confidence` (confianza < 0,5: la app pide repetir la foto), `validation_failed`, `ai_error` o `timeout` (la app abre el formulario manual). `fits_daily_budget` lo calcula el backend, no la IA.

### Nutrición — `nutrition`

| Método | Ruta | Auth | Cuerpo → Respuesta | Códigos |
| --- | --- | --- | --- | --- |
| POST | `/nutrition/logs` | access | `{log_date, meal_type, food_name, quantity_g?, kcal, protein_g, carbs_g, fat_g, scan_id?}` → log creado. Con `scan_id`, el `source` se deduce del escaneo y `is_estimate = true` | 201, 404 (`scan_id` ajeno), 422 |
| GET | `/nutrition/logs?date=` | access | Comidas del día | 200 |
| PATCH | `/nutrition/logs/{id}` | access | Edición parcial | 200, 404, 422 |
| DELETE | `/nutrition/logs/{id}` | access | — | 204, 404 |
| GET | `/nutrition/summary?date=` | access | `{kcal, protein_g, carbs_g, fat_g, targets, kcal_remaining, has_estimates}` (vista `v_daily_nutrition_summary`) | 200 |

### Panel — `dashboard`

| Método | Ruta | Auth | Respuesta | Códigos |
| --- | --- | --- | --- | --- |
| GET | `/dashboard/today` | access | `{date, checkin \| null, session \| null, nutrition_summary, last_scans[3]}` en una sola llamada | 200 |

### Salud del servicio

| Método | Ruta | Auth | Respuesta |
| --- | --- | --- | --- |
| GET | `/health` | — | `{status: "ok", db: "ok", ai: "ok" \| "degraded" \| "mock"}` |

## Contratos de salida de la IA

Fuente de verdad: modelos Pydantic en `backend/app/schemas/ai/`. Los JSON Schema se generan con `python -m scripts.export_json_schemas` y se versionan en `docs/api/schemas/`:

| Archivo | Modelo | Uso |
| --- | --- | --- |
| `fatigue_adjustment_ai.schema.json` | `FatigueAdjustmentAI` | Propuesta de sesión adaptada |
| `label_scan_ai.schema.json` | `LabelScanAI` | Lectura de etiqueta nutricional |
| `menu_scan_ai.schema.json` | `MenuScanAI` | Platos estimados y recomendaciones de una carta |
| `session_plan.schema.json` | `SessionPlan` | Formato de `original_plan` / `adjusted_plan` |
