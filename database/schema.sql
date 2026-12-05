-- =============================================================================
-- FitPulse AI · Esquema relacional (PostgreSQL 16)
-- Ruta: database/schema.sql
--
-- Script idempotente: elimina y recrea el esquema `fitpulse` completo.
-- Uso:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/schema.sql
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/seed.sql
--
-- Convenciones:
--   * Claves primarias BIGINT/SMALLINT GENERATED ALWAYS AS IDENTITY.
--   * Dominios cerrados con TEXT + CHECK (más fáciles de evolucionar que ENUM).
--   * Toda tabla con datos de usuario cuelga de users(id) con ON DELETE CASCADE
--     para cumplir el derecho de supresión (RGPD).
--   * Las restricciones CHECK son la última barrera: el backend valida antes
--     con Pydantic, pero la BD nunca acepta un valor físicamente imposible.
-- =============================================================================

DROP SCHEMA IF EXISTS fitpulse CASCADE;
CREATE SCHEMA fitpulse;
SET client_encoding = 'UTF8';  -- los .sql están en UTF-8 (evita tildes rotas en psql de Windows)
SET search_path TO fitpulse, public;

CREATE EXTENSION IF NOT EXISTS citext   WITH SCHEMA public;  -- email sin distinción de mayúsculas
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;  -- bcrypt en seed.sql (crypt/gen_salt)

-- -----------------------------------------------------------------------------
-- Función común: mantiene updated_at en cada UPDATE
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fitpulse.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

-- =============================================================================
-- 1. Identidad y perfil
-- =============================================================================
CREATE TABLE users (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email           CITEXT      NOT NULL UNIQUE
                    CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    password_hash   TEXT        NOT NULL
                    CHECK (password_hash ~ '^\$2[aby]\$\d{2}\$.{53}$'),  -- formato bcrypt
    role            TEXT        NOT NULL DEFAULT 'user'
                    CHECK (role IN ('user', 'admin')),
    is_active       BOOLEAN     NOT NULL DEFAULT TRUE,
    ai_consent_at   TIMESTAMPTZ,            -- NULL = no ha aceptado enviar imágenes a la IA
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
COMMENT ON COLUMN users.ai_consent_at IS
    'Momento del consentimiento explícito para analizar imágenes con IA (RNF-06).';

CREATE TABLE user_profiles (
    user_id           BIGINT       PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    birth_date        DATE         NOT NULL
                      CHECK (birth_date BETWEEN DATE '1900-01-01' AND CURRENT_DATE - INTERVAL '14 years'),
    sex               TEXT         NOT NULL CHECK (sex IN ('male', 'female')),
    height_cm         NUMERIC(5,1) NOT NULL CHECK (height_cm BETWEEN 100 AND 250),
    weight_kg         NUMERIC(5,1) NOT NULL CHECK (weight_kg BETWEEN 30 AND 300),
    activity_level    TEXT         NOT NULL
                      CHECK (activity_level IN ('sedentary', 'light', 'moderate', 'active', 'very_active')),
    goal              TEXT         NOT NULL CHECK (goal IN ('deficit', 'maintenance', 'surplus')),
    experience_level  TEXT         NOT NULL DEFAULT 'beginner'
                      CHECK (experience_level IN ('beginner', 'intermediate', 'advanced')),
    -- Objetivos calculados por el backend (domain/rules/nutrition_calc.py).
    -- Se guardan como snapshot para que el histórico no cambie si cambia la fórmula.
    target_kcal       INTEGER      NOT NULL CHECK (target_kcal BETWEEN 1200 AND 6000),
    target_protein_g  INTEGER      NOT NULL CHECK (target_protein_g BETWEEN 0 AND 500),
    target_carbs_g    INTEGER      NOT NULL CHECK (target_carbs_g  BETWEEN 0 AND 900),
    target_fat_g      INTEGER      NOT NULL CHECK (target_fat_g    BETWEEN 0 AND 300),
    updated_at        TIMESTAMPTZ  NOT NULL DEFAULT now()
);

-- =============================================================================
-- 2. Catálogo de entrenamiento
-- =============================================================================
CREATE TABLE equipment (
    id    SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code  TEXT NOT NULL UNIQUE CHECK (code ~ '^[a-z_]{2,40}$'),
    name  TEXT NOT NULL
);
COMMENT ON TABLE equipment IS
    'Material. Un ejercicio sin filas en exercise_equipment se hace con peso corporal.';

CREATE TABLE exercises (
    id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name              TEXT     NOT NULL UNIQUE CHECK (length(name) BETWEEN 3 AND 80),
    muscle_group      TEXT     NOT NULL
                      CHECK (muscle_group IN ('chest', 'back', 'legs', 'glutes', 'shoulders',
                                              'arms', 'core', 'full_body')),
    movement_pattern  TEXT     NOT NULL
                      CHECK (movement_pattern IN ('push', 'pull', 'squat', 'hinge', 'lunge',
                                                  'carry', 'core', 'mobility', 'cardio')),
    difficulty        SMALLINT NOT NULL CHECK (difficulty BETWEEN 1 AND 3),
    description       TEXT,
    is_active         BOOLEAN  NOT NULL DEFAULT TRUE,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE exercise_equipment (
    exercise_id   BIGINT   NOT NULL REFERENCES exercises(id) ON DELETE CASCADE,
    equipment_id  SMALLINT NOT NULL REFERENCES equipment(id) ON DELETE RESTRICT,
    PRIMARY KEY (exercise_id, equipment_id)
);
CREATE INDEX ix_exercise_equipment_equipment ON exercise_equipment (equipment_id);

-- =============================================================================
-- 3. Rutinas (plantillas del usuario)
-- =============================================================================
CREATE TABLE workout_routines (
    id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id      BIGINT  NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name         TEXT    NOT NULL CHECK (length(name) BETWEEN 3 AND 80),
    description  TEXT,
    is_active    BOOLEAN NOT NULL DEFAULT TRUE,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Como máximo una rutina activa por usuario: el motor de fatiga sabe qué plan usar.
CREATE UNIQUE INDEX ux_routines_one_active_per_user
    ON workout_routines (user_id) WHERE is_active;

CREATE TABLE routine_exercises (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    routine_id    BIGINT   NOT NULL REFERENCES workout_routines(id) ON DELETE CASCADE,
    exercise_id   BIGINT   NOT NULL REFERENCES exercises(id) ON DELETE RESTRICT,
    day_of_week   SMALLINT NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),   -- ISO: 1 = lunes
    position      SMALLINT NOT NULL CHECK (position BETWEEN 1 AND 20),
    sets          SMALLINT NOT NULL CHECK (sets BETWEEN 1 AND 10),
    reps_min      SMALLINT NOT NULL CHECK (reps_min BETWEEN 1 AND 50),
    reps_max      SMALLINT NOT NULL CHECK (reps_max BETWEEN 1 AND 50),
    rest_seconds  SMALLINT NOT NULL CHECK (rest_seconds BETWEEN 0 AND 600),
    target_rpe    NUMERIC(3,1)       CHECK (target_rpe BETWEEN 1 AND 10),
    CONSTRAINT ck_routine_exercises_reps CHECK (reps_max >= reps_min),
    CONSTRAINT uq_routine_day_position UNIQUE (routine_id, day_of_week, position)
);
CREATE INDEX ix_routine_exercises_exercise ON routine_exercises (exercise_id);

-- =============================================================================
-- 4. Check-in diario y sesiones
-- =============================================================================
CREATE TABLE daily_checkins (
    id                 BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id            BIGINT       NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    checkin_date       DATE         NOT NULL,
    fatigue            SMALLINT     NOT NULL CHECK (fatigue BETWEEN 1 AND 10),
    sleep_hours        NUMERIC(3,1) NOT NULL CHECK (sleep_hours BETWEEN 0 AND 24),
    sleep_quality      SMALLINT     NOT NULL CHECK (sleep_quality BETWEEN 1 AND 5),
    available_minutes  SMALLINT     NOT NULL CHECK (available_minutes BETWEEN 10 AND 240),
    notes              TEXT         CHECK (length(notes) <= 500),
    created_at         TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_checkin_user_date UNIQUE (user_id, checkin_date)
);

-- Material disponible ese día (N:M). Sin filas = solo peso corporal.
CREATE TABLE checkin_equipment (
    checkin_id    BIGINT   NOT NULL REFERENCES daily_checkins(id) ON DELETE CASCADE,
    equipment_id  SMALLINT NOT NULL REFERENCES equipment(id) ON DELETE RESTRICT,
    PRIMARY KEY (checkin_id, equipment_id)
);

CREATE TABLE workout_sessions (
    id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id           BIGINT   NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    routine_id        BIGINT   REFERENCES workout_routines(id) ON DELETE SET NULL,
    checkin_id        BIGINT   UNIQUE REFERENCES daily_checkins(id) ON DELETE SET NULL,
    session_date      DATE     NOT NULL,
    status            TEXT     NOT NULL DEFAULT 'planned'
                      CHECK (status IN ('planned', 'adjusted', 'completed', 'skipped')),
    started_at        TIMESTAMPTZ,
    completed_at      TIMESTAMPTZ,
    duration_minutes  SMALLINT CHECK (duration_minutes BETWEEN 1 AND 300),
    perceived_effort  SMALLINT CHECK (perceived_effort BETWEEN 1 AND 10),  -- RPE de sesión
    notes             TEXT     CHECK (length(notes) <= 1000),
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_session_user_date UNIQUE (user_id, session_date),
    CONSTRAINT ck_session_times CHECK (completed_at IS NULL OR started_at IS NULL OR completed_at >= started_at),
    CONSTRAINT ck_session_completed CHECK (status <> 'completed' OR completed_at IS NOT NULL)
);
CREATE INDEX ix_sessions_routine ON workout_sessions (routine_id);

-- Trazabilidad del ajuste: plan original y ajustado se guardan completos (JSONB)
-- para que el histórico no dependa de cambios posteriores en la rutina.
CREATE TABLE session_adjustments (
    id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    session_id     BIGINT  NOT NULL REFERENCES workout_sessions(id) ON DELETE CASCADE,
    source         TEXT    NOT NULL CHECK (source IN ('rules', 'ai', 'fallback')),
    risk_level     TEXT    NOT NULL CHECK (risk_level IN ('low', 'moderate', 'high', 'blocked')),
    original_plan  JSONB   NOT NULL CHECK (jsonb_typeof(original_plan) = 'object'),
    adjusted_plan  JSONB   NOT NULL CHECK (jsonb_typeof(adjusted_plan) = 'object'),
    rationale      TEXT    NOT NULL CHECK (length(rationale) BETWEEN 10 AND 1000),
    rules_applied  TEXT[]  NOT NULL DEFAULT '{}',
    ai_model       TEXT,
    ai_latency_ms  INTEGER CHECK (ai_latency_ms >= 0),
    is_applied     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Si el origen es la IA, debe constar qué modelo la generó.
    CONSTRAINT ck_adjustment_ai_model CHECK (source <> 'ai' OR ai_model IS NOT NULL),
    -- Un bloqueo de seguridad nunca puede venir firmado como propuesta libre de la IA.
    CONSTRAINT ck_adjustment_blocked_source CHECK (risk_level <> 'blocked' OR source = 'rules')
);
-- Solo un ajuste aplicado por sesión; los demás quedan como historial de propuestas.
CREATE UNIQUE INDEX ux_adjustments_one_applied
    ON session_adjustments (session_id) WHERE is_applied;
CREATE INDEX ix_adjustments_session ON session_adjustments (session_id, created_at DESC);

-- =============================================================================
-- 5. Nutrición y escáner
-- =============================================================================
CREATE TABLE ai_scan_history (
    id                 BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id            BIGINT  NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    scan_type          TEXT    NOT NULL CHECK (scan_type IN ('label', 'menu')),
    image_sha256       CHAR(64) NOT NULL CHECK (image_sha256 ~ '^[0-9a-f]{64}$'),
    image_bytes        INTEGER NOT NULL CHECK (image_bytes BETWEEN 1 AND 5242880),  -- ≤ 5 MB
    mime_type          TEXT    NOT NULL CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp')),
    status             TEXT    NOT NULL
                       CHECK (status IN ('succeeded', 'low_confidence', 'validation_failed',
                                         'ai_error', 'timeout')),
    result             JSONB,              -- salida de la IA ya validada (LabelScanAI / MenuScanAI)
    validation_errors  JSONB,              -- errores de Pydantic o de rangos, para la memoria y depuración
    confidence         NUMERIC(3,2) CHECK (confidence BETWEEN 0 AND 1),
    ai_model           TEXT,
    latency_ms         INTEGER CHECK (latency_ms >= 0),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_scan_result_present
        CHECK ((status IN ('succeeded', 'low_confidence')) = (result IS NOT NULL)),
    CONSTRAINT ck_scan_errors_present
        CHECK (status <> 'validation_failed' OR validation_errors IS NOT NULL)
);
CREATE INDEX ix_scans_user_created ON ai_scan_history (user_id, created_at DESC);
-- Caché: misma imagen + mismo tipo => reutilizar resultado sin volver a llamar a la IA.
CREATE INDEX ix_scans_cache ON ai_scan_history (user_id, scan_type, image_sha256)
    WHERE status = 'succeeded';

CREATE TABLE nutrition_logs (
    id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id      BIGINT       NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    scan_id      BIGINT       REFERENCES ai_scan_history(id) ON DELETE SET NULL,
    log_date     DATE         NOT NULL,
    meal_type    TEXT         NOT NULL CHECK (meal_type IN ('breakfast', 'lunch', 'dinner', 'snack')),
    source       TEXT         NOT NULL CHECK (source IN ('manual', 'scan_label', 'scan_menu')),
    food_name    TEXT         NOT NULL CHECK (length(food_name) BETWEEN 1 AND 120),
    quantity_g   NUMERIC(6,1) CHECK (quantity_g > 0 AND quantity_g <= 5000),
    kcal         NUMERIC(6,1) NOT NULL CHECK (kcal BETWEEN 0 AND 5000),
    protein_g    NUMERIC(5,1) NOT NULL CHECK (protein_g BETWEEN 0 AND 500),
    carbs_g      NUMERIC(5,1) NOT NULL CHECK (carbs_g   BETWEEN 0 AND 500),
    fat_g        NUMERIC(5,1) NOT NULL CHECK (fat_g     BETWEEN 0 AND 500),
    -- TRUE si los valores provienen de una estimación de IA (aunque el usuario los haya editado).
    is_estimate  BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at   TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ  NOT NULL DEFAULT now(),
    -- Todo lo que viene del escáner queda marcado como estimación orientativa.
    CONSTRAINT ck_log_scan_is_estimate CHECK (source = 'manual' OR is_estimate)
);
CREATE INDEX ix_nutrition_user_date ON nutrition_logs (user_id, log_date);
CREATE INDEX ix_nutrition_scan ON nutrition_logs (scan_id) WHERE scan_id IS NOT NULL;

-- =============================================================================
-- 6. Triggers updated_at
-- =============================================================================
CREATE TRIGGER trg_users_updated_at          BEFORE UPDATE ON users
    FOR EACH ROW EXECUTE FUNCTION fitpulse.set_updated_at();
CREATE TRIGGER trg_profiles_updated_at       BEFORE UPDATE ON user_profiles
    FOR EACH ROW EXECUTE FUNCTION fitpulse.set_updated_at();
CREATE TRIGGER trg_routines_updated_at       BEFORE UPDATE ON workout_routines
    FOR EACH ROW EXECUTE FUNCTION fitpulse.set_updated_at();
CREATE TRIGGER trg_sessions_updated_at       BEFORE UPDATE ON workout_sessions
    FOR EACH ROW EXECUTE FUNCTION fitpulse.set_updated_at();
CREATE TRIGGER trg_nutrition_updated_at      BEFORE UPDATE ON nutrition_logs
    FOR EACH ROW EXECUTE FUNCTION fitpulse.set_updated_at();

-- =============================================================================
-- 7. Vista para el panel diario (RF-07)
-- =============================================================================
CREATE VIEW v_daily_nutrition_summary AS
SELECT
    n.user_id,
    n.log_date,
    round(sum(n.kcal), 1)       AS kcal,
    round(sum(n.protein_g), 1)  AS protein_g,
    round(sum(n.carbs_g), 1)    AS carbs_g,
    round(sum(n.fat_g), 1)      AS fat_g,
    count(*)                    AS entries,
    bool_or(n.is_estimate)      AS has_estimates,
    p.target_kcal,
    p.target_kcal - round(sum(n.kcal))::INTEGER AS kcal_remaining
FROM nutrition_logs n
JOIN user_profiles p ON p.user_id = n.user_id
GROUP BY n.user_id, n.log_date, p.target_kcal;
