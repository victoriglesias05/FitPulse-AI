-- =============================================================================
-- FitPulse AI · Pruebas de integridad del esquema
-- Ruta: database/tests/test_constraints.sql
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/tests/test_constraints.sql
--
-- Requiere schema.sql + seed.sql cargados. Todo se ejecuta en una transacción
-- que termina en ROLLBACK: no deja datos. Si un caso falla, psql sale con error.
-- =============================================================================
SET client_encoding = 'UTF8';  -- los .sql están en UTF-8 (evita tildes rotas en psql de Windows)
SET search_path TO fitpulse, public;
\set QUIET on
BEGIN;

-- Ejecuta `stmt` y exige que falle con el SQLSTATE esperado.
CREATE FUNCTION pg_temp.expect_error(label TEXT, stmt TEXT, expected_state TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE stmt;
    EXCEPTION WHEN OTHERS THEN
        IF SQLSTATE = expected_state THEN
            RAISE NOTICE 'PASS  %', label;
            RETURN;
        END IF;
        RAISE EXCEPTION 'FAIL  % -> SQLSTATE % (esperado %): %', label, SQLSTATE, expected_state, SQLERRM;
    END;
    RAISE EXCEPTION 'FAIL  % -> la sentencia no falló', label;
END;
$$;

-- Ejecuta `stmt` y exige que funcione.
CREATE FUNCTION pg_temp.expect_ok(label TEXT, stmt TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE stmt;
    RAISE NOTICE 'PASS  %', label;
END;
$$;

-- 23514 = check_violation · 23505 = unique_violation · 23503 = foreign_key_violation

-- Identidad ------------------------------------------------------------------
SELECT pg_temp.expect_error('email duplicado sin distinguir mayúsculas',
  $q$INSERT INTO users (email, password_hash) VALUES ('MARIA@fitpulse.dev', (SELECT password_hash FROM users LIMIT 1))$q$, '23505');
SELECT pg_temp.expect_error('contraseña en claro rechazada (no es bcrypt)',
  $q$INSERT INTO users (email, password_hash) VALUES ('x@fitpulse.dev', 'Demo1234!')$q$, '23514');
SELECT pg_temp.expect_error('rol inexistente',
  $q$UPDATE users SET role = 'superuser' WHERE email = 'maria@fitpulse.dev'$q$, '23514');

-- Perfil ---------------------------------------------------------------------
SELECT pg_temp.expect_error('peso fuera de rango (400 kg)',
  $q$UPDATE user_profiles SET weight_kg = 400 WHERE user_id = (SELECT id FROM users WHERE email = 'maria@fitpulse.dev')$q$, '23514');
SELECT pg_temp.expect_error('objetivo calórico imposible (800 kcal)',
  $q$UPDATE user_profiles SET target_kcal = 800 WHERE user_id = (SELECT id FROM users WHERE email = 'maria@fitpulse.dev')$q$, '23514');

-- Rutinas --------------------------------------------------------------------
SELECT pg_temp.expect_error('dos rutinas activas para el mismo usuario',
  $q$INSERT INTO workout_routines (user_id, name) SELECT id, 'Otra rutina' FROM users WHERE email = 'maria@fitpulse.dev'$q$, '23505');
SELECT pg_temp.expect_error('reps_max menor que reps_min',
  $q$UPDATE routine_exercises SET reps_min = 12, reps_max = 8 WHERE id = (SELECT min(id) FROM routine_exercises)$q$, '23514');
SELECT pg_temp.expect_error('día de la semana 8',
  $q$UPDATE routine_exercises SET day_of_week = 8 WHERE id = (SELECT min(id) FROM routine_exercises)$q$, '23514');
SELECT pg_temp.expect_error('borrar un ejercicio usado en una rutina',
  $q$DELETE FROM exercises WHERE id = (SELECT exercise_id FROM routine_exercises LIMIT 1)$q$, '23503');

-- Check-in -------------------------------------------------------------------
SELECT pg_temp.expect_error('fatiga 11',
  $q$INSERT INTO daily_checkins (user_id, checkin_date, fatigue, sleep_hours, sleep_quality, available_minutes)
     SELECT id, CURRENT_DATE, 11, 7, 3, 60 FROM users WHERE email = 'maria@fitpulse.dev'$q$, '23514');
SELECT pg_temp.expect_error('sueño de 25 horas',
  $q$INSERT INTO daily_checkins (user_id, checkin_date, fatigue, sleep_hours, sleep_quality, available_minutes)
     SELECT id, CURRENT_DATE, 5, 25, 3, 60 FROM users WHERE email = 'maria@fitpulse.dev'$q$, '23514');
SELECT pg_temp.expect_ok('check-in válido de hoy',
  $q$INSERT INTO daily_checkins (user_id, checkin_date, fatigue, sleep_hours, sleep_quality, available_minutes)
     SELECT id, CURRENT_DATE, 5, 7, 3, 60 FROM users WHERE email = 'maria@fitpulse.dev'$q$);
SELECT pg_temp.expect_error('segundo check-in el mismo día',
  $q$INSERT INTO daily_checkins (user_id, checkin_date, fatigue, sleep_hours, sleep_quality, available_minutes)
     SELECT id, CURRENT_DATE, 6, 7, 3, 60 FROM users WHERE email = 'maria@fitpulse.dev'$q$, '23505');

-- Sesiones y ajustes ---------------------------------------------------------
SELECT pg_temp.expect_error('sesión completada sin hora de fin',
  $q$UPDATE workout_sessions SET completed_at = NULL WHERE status = 'completed' AND id = (SELECT min(id) FROM workout_sessions WHERE status = 'completed')$q$, '23514');
SELECT pg_temp.expect_error('ajuste de IA sin modelo registrado',
  $q$INSERT INTO session_adjustments (session_id, source, risk_level, original_plan, adjusted_plan, rationale, is_applied)
     SELECT id, 'ai', 'low', '{}', '{}', 'Propuesta sin modelo', FALSE FROM workout_sessions LIMIT 1$q$, '23514');
SELECT pg_temp.expect_error('bloqueo de seguridad firmado por la IA',
  $q$INSERT INTO session_adjustments (session_id, source, risk_level, original_plan, adjusted_plan, rationale, ai_model, is_applied)
     SELECT id, 'ai', 'blocked', '{}', '{}', 'La IA dice que bloquea', 'x', FALSE FROM workout_sessions LIMIT 1$q$, '23514');
SELECT pg_temp.expect_error('dos ajustes aplicados en la misma sesión',
  $q$INSERT INTO session_adjustments (session_id, source, risk_level, original_plan, adjusted_plan, rationale)
     SELECT id, 'rules', 'low', '{}', '{}', 'Segundo ajuste aplicado' FROM workout_sessions LIMIT 1$q$, '23505');
SELECT pg_temp.expect_error('plan ajustado que no es un objeto JSON',
  $q$INSERT INTO session_adjustments (session_id, source, risk_level, original_plan, adjusted_plan, rationale, is_applied)
     SELECT id, 'rules', 'low', '{}', '[]', 'Plan con forma incorrecta', FALSE FROM workout_sessions LIMIT 1$q$, '23514');

-- Escáner y nutrición --------------------------------------------------------
SELECT pg_temp.expect_error('imagen de más de 5 MB',
  $q$INSERT INTO ai_scan_history (user_id, scan_type, image_sha256, image_bytes, mime_type, status, validation_errors)
     SELECT id, 'label', repeat('a', 64), 6000000, 'image/jpeg', 'validation_failed', '[]' FROM users LIMIT 1$q$, '23514');
SELECT pg_temp.expect_error('escaneo correcto sin resultado',
  $q$INSERT INTO ai_scan_history (user_id, scan_type, image_sha256, image_bytes, mime_type, status)
     SELECT id, 'label', repeat('a', 64), 1000, 'image/jpeg', 'succeeded' FROM users LIMIT 1$q$, '23514');
SELECT pg_temp.expect_error('formato de imagen no permitido (GIF)',
  $q$INSERT INTO ai_scan_history (user_id, scan_type, image_sha256, image_bytes, mime_type, status)
     SELECT id, 'label', repeat('a', 64), 1000, 'image/gif', 'ai_error' FROM users LIMIT 1$q$, '23514');
SELECT pg_temp.expect_error('comida escaneada no marcada como estimación',
  $q$INSERT INTO nutrition_logs (user_id, log_date, meal_type, source, food_name, kcal, protein_g, carbs_g, fat_g, is_estimate)
     SELECT id, CURRENT_DATE, 'snack', 'scan_label', 'Barrita', 170, 15, 16, 5, FALSE FROM users LIMIT 1$q$, '23514');
SELECT pg_temp.expect_error('calorías negativas',
  $q$INSERT INTO nutrition_logs (user_id, log_date, meal_type, source, food_name, kcal, protein_g, carbs_g, fat_g)
     SELECT id, CURRENT_DATE, 'snack', 'manual', 'Error', -50, 0, 0, 0 FROM users LIMIT 1$q$, '23514');

-- RGPD: borrar la cuenta elimina todos sus datos en cascada -------------------
DO $$
DECLARE v_user BIGINT; v_left INTEGER;
BEGIN
    SELECT id INTO v_user FROM users WHERE email = 'maria@fitpulse.dev';
    DELETE FROM users WHERE id = v_user;
    SELECT (SELECT count(*) FROM user_profiles    WHERE user_id = v_user)
         + (SELECT count(*) FROM workout_routines WHERE user_id = v_user)
         + (SELECT count(*) FROM daily_checkins   WHERE user_id = v_user)
         + (SELECT count(*) FROM workout_sessions WHERE user_id = v_user)
         + (SELECT count(*) FROM ai_scan_history  WHERE user_id = v_user)
         + (SELECT count(*) FROM nutrition_logs   WHERE user_id = v_user)
    INTO v_left;
    IF v_left <> 0 THEN
        RAISE EXCEPTION 'FAIL  borrado en cascada: quedan % filas', v_left;
    END IF;
    RAISE NOTICE 'PASS  borrar la cuenta elimina todos sus datos (RGPD)';
END;
$$;

ROLLBACK;
\echo 'Todas las pruebas de integridad han pasado.'
