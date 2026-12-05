-- =============================================================================
-- FitPulse AI · Datos de demostración
-- Ruta: database/seed.sql   (ejecutar después de schema.sql)
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f database/seed.sql
--
-- Determinista: no usa random(). Las fechas son relativas a CURRENT_DATE para
-- que la demo siempre muestre los últimos 14 días con datos.
--
-- Cuentas de demostración (solo entorno local):
--   maria@fitpulse.dev  / Demo1234!   usuaria intermedia, déficit, rutina torso/pierna
--   carlos@fitpulse.dev / Demo1234!   usuario principiante, superávit, full body
--   admin@fitpulse.dev  / Admin1234!  administrador del catálogo
-- =============================================================================

SET client_encoding = 'UTF8';  -- los .sql están en UTF-8 (evita tildes rotas en psql de Windows)
SET search_path TO fitpulse, public;

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Material
-- -----------------------------------------------------------------------------
INSERT INTO equipment (code, name) VALUES
    ('dumbbells',       'Mancuernas'),
    ('barbell',         'Barra olímpica y discos'),
    ('bench',           'Banco'),
    ('squat_rack',      'Rack de sentadillas'),
    ('pullup_bar',      'Barra de dominadas'),
    ('kettlebell',      'Kettlebell'),
    ('resistance_band', 'Banda elástica'),
    ('cable_machine',   'Máquina de poleas'),
    ('leg_press',       'Prensa de piernas');

-- -----------------------------------------------------------------------------
-- 2. Catálogo de ejercicios (45) con su material requerido
--    equipo vacío = peso corporal
-- -----------------------------------------------------------------------------
WITH catalog(name, muscle_group, movement_pattern, difficulty, equipment_codes, description) AS (
    VALUES
    -- Pecho
    ('Flexiones',                          'chest',     'push',     1, ARRAY[]::text[],                    'Empuje horizontal con peso corporal.'),
    ('Flexiones inclinadas',               'chest',     'push',     1, ARRAY[]::text[],                    'Manos elevadas; versión regresiva de las flexiones.'),
    ('Press de banca con barra',           'chest',     'push',     2, ARRAY['barbell','bench'],           NULL),
    ('Press de banca con mancuernas',      'chest',     'push',     2, ARRAY['dumbbells','bench'],         NULL),
    ('Press inclinado con mancuernas',     'chest',     'push',     2, ARRAY['dumbbells','bench'],         NULL),
    ('Aperturas en polea',                 'chest',     'push',     2, ARRAY['cable_machine'],             NULL),
    -- Espalda
    ('Dominadas',                          'back',      'pull',     3, ARRAY['pullup_bar'],                NULL),
    ('Remo invertido',                     'back',      'pull',     2, ARRAY['pullup_bar'],                'Barra baja; cuerpo recto.'),
    ('Remo con barra',                     'back',      'pull',     2, ARRAY['barbell'],                   NULL),
    ('Remo con mancuerna a una mano',      'back',      'pull',     1, ARRAY['dumbbells','bench'],         NULL),
    ('Jalón al pecho',                     'back',      'pull',     1, ARRAY['cable_machine'],             NULL),
    ('Remo en polea baja',                 'back',      'pull',     1, ARRAY['cable_machine'],             NULL),
    ('Remo con banda elástica',            'back',      'pull',     1, ARRAY['resistance_band'],           NULL),
    -- Pierna (cuádriceps)
    ('Sentadilla trasera con barra',       'legs',      'squat',    3, ARRAY['barbell','squat_rack'],      NULL),
    ('Sentadilla goblet',                  'legs',      'squat',    1, ARRAY['dumbbells'],                 NULL),
    ('Sentadilla con peso corporal',       'legs',      'squat',    1, ARRAY[]::text[],                    NULL),
    ('Prensa de piernas',                  'legs',      'squat',    1, ARRAY['leg_press'],                 NULL),
    ('Zancadas con mancuernas',            'legs',      'lunge',    2, ARRAY['dumbbells'],                 NULL),
    ('Zancadas alternas',                  'legs',      'lunge',    1, ARRAY[]::text[],                    NULL),
    ('Sentadilla búlgara',                 'legs',      'lunge',    2, ARRAY['dumbbells','bench'],         NULL),
    -- Cadena posterior
    ('Peso muerto rumano con barra',       'glutes',    'hinge',    2, ARRAY['barbell'],                   NULL),
    ('Peso muerto rumano con mancuernas',  'glutes',    'hinge',    2, ARRAY['dumbbells'],                 NULL),
    ('Hip thrust con barra',               'glutes',    'hinge',    2, ARRAY['barbell','bench'],           NULL),
    ('Puente de glúteo',                   'glutes',    'hinge',    1, ARRAY[]::text[],                    NULL),
    ('Swing con kettlebell',               'full_body', 'hinge',    2, ARRAY['kettlebell'],                NULL),
    ('Peso muerto convencional',           'full_body', 'hinge',    3, ARRAY['barbell'],                   NULL),
    -- Hombro
    ('Press militar con barra',            'shoulders', 'push',     3, ARRAY['barbell'],                   NULL),
    ('Press de hombros con mancuernas',    'shoulders', 'push',     2, ARRAY['dumbbells'],                 NULL),
    ('Elevaciones laterales',              'shoulders', 'push',     1, ARRAY['dumbbells'],                 NULL),
    ('Face pull con banda',                'shoulders', 'pull',     1, ARRAY['resistance_band'],           NULL),
    ('Flexiones en pica',                  'shoulders', 'push',     2, ARRAY[]::text[],                    NULL),
    -- Brazos
    ('Curl de bíceps con mancuernas',      'arms',      'pull',     1, ARRAY['dumbbells'],                 NULL),
    ('Curl de bíceps con barra',           'arms',      'pull',     1, ARRAY['barbell'],                   NULL),
    ('Extensión de tríceps en polea',      'arms',      'push',     1, ARRAY['cable_machine'],             NULL),
    ('Fondos en banco',                    'arms',      'push',     1, ARRAY['bench'],                     NULL),
    -- Core y transporte
    ('Plancha frontal',                    'core',      'core',     1, ARRAY[]::text[],                    'Repeticiones = segundos / 10.'),
    ('Dead bug',                           'core',      'core',     1, ARRAY[]::text[],                    NULL),
    ('Pallof press con banda',             'core',      'core',     2, ARRAY['resistance_band'],           NULL),
    ('Paseo del granjero',                 'full_body', 'carry',    2, ARRAY['dumbbells'],                 NULL),
    -- Movilidad (usados en sesiones de descarga)
    ('Movilidad de cadera 90/90',          'full_body', 'mobility', 1, ARRAY[]::text[],                    NULL),
    ('Gato-camello',                       'core',      'mobility', 1, ARRAY[]::text[],                    NULL),
    ('Rotaciones torácicas',               'back',      'mobility', 1, ARRAY[]::text[],                    NULL),
    ('Estiramiento de flexores de cadera', 'legs',      'mobility', 1, ARRAY[]::text[],                    NULL),
    -- Cardio
    ('Caminata rápida',                    'full_body', 'cardio',   1, ARRAY[]::text[],                    'Repeticiones = minutos.'),
    ('Burpees',                            'full_body', 'cardio',   2, ARRAY[]::text[],                    NULL)
),
inserted AS (
    INSERT INTO exercises (name, muscle_group, movement_pattern, difficulty, description)
    SELECT name, muscle_group, movement_pattern, difficulty, description FROM catalog
    RETURNING id, name
)
INSERT INTO exercise_equipment (exercise_id, equipment_id)
SELECT i.id, e.id
FROM inserted i
JOIN catalog c ON c.name = i.name
CROSS JOIN LATERAL unnest(c.equipment_codes) AS req(equipment_code)
JOIN equipment e ON e.code = req.equipment_code;

-- -----------------------------------------------------------------------------
-- 3. Usuarios (bcrypt coste 12 vía pgcrypto) y perfiles
--    Objetivos precalculados con Mifflin-St Jeor (ver memoria, cap. 5):
--      María : TMB 1355 × 1,55 = 2101 TDEE; déficit -15 %  → 1786 kcal
--      Carlos: TMB 1795 × 1,725 = 3096 TDEE; superávit +10 % → 3406 kcal
--      Proteína 1,8 g/kg · grasa 0,9 g/kg · resto en carbohidratos
-- -----------------------------------------------------------------------------
INSERT INTO users (email, password_hash, role, ai_consent_at) VALUES
    ('maria@fitpulse.dev',  crypt('Demo1234!',  gen_salt('bf', 12)), 'user',  now() - INTERVAL '20 days'),
    ('carlos@fitpulse.dev', crypt('Demo1234!',  gen_salt('bf', 12)), 'user',  NULL),
    ('admin@fitpulse.dev',  crypt('Admin1234!', gen_salt('bf', 12)), 'admin', NULL);

INSERT INTO user_profiles (user_id, birth_date, sex, height_cm, weight_kg, activity_level, goal,
                           experience_level, target_kcal, target_protein_g, target_carbs_g, target_fat_g)
SELECT u.id, p.birth_date, p.sex, p.height_cm, p.weight_kg, p.activity_level, p.goal,
       p.experience_level, p.kcal, p.protein, p.carbs, p.fat
FROM (VALUES
    ('maria@fitpulse.dev',  DATE '1999-04-12', 'female', 165.0, 62.0, 'moderate', 'deficit', 'intermediate', 1786, 112, 208, 56),
    ('carlos@fitpulse.dev', DATE '1995-09-03', 'male',   180.0, 82.0, 'active',   'surplus', 'beginner',     3406, 148, 537, 74)
) AS p(email, birth_date, sex, height_cm, weight_kg, activity_level, goal, experience_level, kcal, protein, carbs, fat)
JOIN users u ON u.email = p.email;

-- -----------------------------------------------------------------------------
-- 4. Rutinas
-- -----------------------------------------------------------------------------
INSERT INTO workout_routines (user_id, name, description)
SELECT id, 'Torso / Pierna 4 días', 'Lunes y jueves torso; martes y viernes pierna.'
FROM users WHERE email = 'maria@fitpulse.dev';

INSERT INTO workout_routines (user_id, name, description)
SELECT id, 'Full body principiante', 'Tres sesiones por semana con básicos técnicos.'
FROM users WHERE email = 'carlos@fitpulse.dev';

-- Rutina de María
INSERT INTO routine_exercises (routine_id, exercise_id, day_of_week, position, sets, reps_min, reps_max, rest_seconds, target_rpe)
SELECT r.id, e.id, v.dow, v.pos, v.sets, v.rmin, v.rmax, v.rest, v.rpe
FROM (VALUES
    -- Lunes · Torso A
    (1, 1, 'Press de banca con mancuernas',     4,  8, 10,  90, 8.0),
    (1, 2, 'Remo con mancuerna a una mano',     4,  8, 12,  90, 8.0),
    (1, 3, 'Press de hombros con mancuernas',   3,  8, 12,  90, 7.5),
    (1, 4, 'Jalón al pecho',                    3, 10, 12,  75, 7.5),
    (1, 5, 'Curl de bíceps con mancuernas',     2, 12, 15,  60, 8.0),
    (1, 6, 'Extensión de tríceps en polea',     2, 12, 15,  60, 8.0),
    -- Martes · Pierna A
    (2, 1, 'Sentadilla trasera con barra',      4,  5,  8, 150, 8.0),
    (2, 2, 'Peso muerto rumano con barra',      3,  8, 10, 120, 7.5),
    (2, 3, 'Sentadilla búlgara',                3, 10, 12,  90, 8.0),
    (2, 4, 'Hip thrust con barra',              3, 10, 12,  90, 8.0),
    (2, 5, 'Dead bug',                          3, 10, 12,  45, NULL),
    -- Jueves · Torso B
    (4, 1, 'Press inclinado con mancuernas',    4,  8, 12,  90, 8.0),
    (4, 2, 'Dominadas',                         4,  5,  8, 120, 8.5),
    (4, 3, 'Press militar con barra',           3,  6,  8, 120, 8.0),
    (4, 4, 'Remo en polea baja',                3, 10, 12,  75, 7.5),
    (4, 5, 'Elevaciones laterales',             3, 12, 15,  60, 8.5),
    (4, 6, 'Face pull con banda',               2, 15, 20,  45, NULL),
    -- Viernes · Pierna B
    (5, 1, 'Prensa de piernas',                 4, 10, 12, 120, 8.0),
    (5, 2, 'Peso muerto rumano con mancuernas', 3, 10, 12,  90, 7.5),
    (5, 3, 'Zancadas con mancuernas',           3, 10, 12,  90, 8.0),
    (5, 4, 'Puente de glúteo',                  3, 12, 15,  60, NULL),
    (5, 5, 'Pallof press con banda',            3, 10, 12,  45, NULL)
) AS v(dow, pos, exercise_name, sets, rmin, rmax, rest, rpe)
JOIN exercises e ON e.name = v.exercise_name
JOIN workout_routines r ON r.name = 'Torso / Pierna 4 días';

-- Rutina de Carlos: misma sesión lunes, miércoles y viernes
INSERT INTO routine_exercises (routine_id, exercise_id, day_of_week, position, sets, reps_min, reps_max, rest_seconds, target_rpe)
SELECT r.id, e.id, d.dow, v.pos, v.sets, v.rmin, v.rmax, v.rest, NULL
FROM (VALUES
    (1, 'Sentadilla goblet',             3, 10, 12, 90),
    (2, 'Flexiones',                     3,  8, 12, 90),
    (3, 'Remo con mancuerna a una mano', 3, 10, 12, 90),
    (4, 'Puente de glúteo',              3, 12, 15, 60),
    (5, 'Dead bug',                      2, 10, 12, 45)
) AS v(pos, exercise_name, sets, rmin, rmax, rest)
CROSS JOIN (VALUES (1), (3), (5)) AS d(dow)
JOIN exercises e ON e.name = v.exercise_name
JOIN workout_routines r ON r.name = 'Full body principiante';

-- -----------------------------------------------------------------------------
-- 5. Histórico de María: 14 días de check-ins, sesiones y ajustes
--    Reglas aplicadas (las mismas que implementará domain/rules/fatigue_rules.py):
--      blocked  : fatiga >= 9 o sueño < 4 h      → movilidad, origen 'rules'
--      high     : fatiga >= 8 o sueño < 5 h      → -25 % series, origen 'fallback' (IA no disponible en la demo)
--      moderate : fatiga >= 6 o sueño < 6,5 h    → -1 serie por ejercicio, origen 'ai'
--      low      : resto                          → sin cambios, origen 'rules'
-- -----------------------------------------------------------------------------
DO $$
DECLARE
    v_user      BIGINT;
    v_routine   BIGINT;
    v_checkin   BIGINT;
    v_session   BIGINT;
    v_date      DATE;
    v_dow       SMALLINT;
    v_fatigue   SMALLINT;
    v_sleep     NUMERIC(3,1);
    v_minutes   SMALLINT;
    v_risk      TEXT;
    v_source    TEXT;
    v_rules     TEXT[];
    v_reason    TEXT;
    v_original  JSONB;
    v_adjusted  JSONB;
    -- Índice 1 = domingo pasado, 14 = lunes de hace dos semanas
    a_fatigue   SMALLINT[]     := ARRAY[4, 5, 3, 6, 7, 9, 5, 4, 6, 8, 3, 5, 7, 4];
    a_sleep     NUMERIC(3,1)[] := ARRAY[7.5, 7.0, 8.0, 6.5, 6.0, 3.5, 7.0, 7.5, 6.0, 4.5, 8.0, 7.0, 6.0, 7.5];
    a_quality   SMALLINT[]     := ARRAY[4, 4, 5, 3, 3, 1, 4, 4, 3, 2, 5, 4, 3, 4];
    a_minutes   SMALLINT[]     := ARRAY[60, 60, 75, 45, 60, 40, 60, 90, 60, 45, 60, 60, 30, 60];
BEGIN
    SELECT id INTO v_user    FROM users WHERE email = 'maria@fitpulse.dev';
    SELECT id INTO v_routine FROM workout_routines WHERE user_id = v_user AND is_active;

    FOR d IN 1..14 LOOP
        -- Anclado al lunes de la semana actual: siempre las dos últimas semanas
        -- completas (lunes-domingo), así el reparto de riesgos no depende del día
        -- en que se cargue el seed.
        v_date    := date_trunc('week', CURRENT_DATE)::date - d;
        v_dow     := EXTRACT(ISODOW FROM v_date);
        v_fatigue := a_fatigue[d];
        v_sleep   := a_sleep[d];
        v_minutes := a_minutes[d];

        INSERT INTO daily_checkins (user_id, checkin_date, fatigue, sleep_hours, sleep_quality, available_minutes)
        VALUES (v_user, v_date, v_fatigue, v_sleep, a_quality[d], v_minutes)
        RETURNING id INTO v_checkin;

        -- Con poco tiempo entrena en casa (mancuernas, banco y banda); si no, gimnasio completo.
        INSERT INTO checkin_equipment (checkin_id, equipment_id)
        SELECT v_checkin, id FROM equipment
        WHERE v_minutes > 45 OR code IN ('dumbbells', 'bench', 'resistance_band');

        -- Solo días con entreno en la rutina
        CONTINUE WHEN NOT EXISTS (
            SELECT 1 FROM routine_exercises WHERE routine_id = v_routine AND day_of_week = v_dow);

        -- Plan original (snapshot de la plantilla)
        SELECT jsonb_build_object(
                   'session_type', 'normal',
                   'estimated_duration_min', sum(re.sets * (re.rest_seconds + 45)) / 60,
                   'exercises', jsonb_agg(jsonb_build_object(
                       'exercise_id', re.exercise_id, 'name', e.name, 'sets', re.sets,
                       'reps_min', re.reps_min, 'reps_max', re.reps_max,
                       'rest_seconds', re.rest_seconds, 'target_rpe', re.target_rpe)
                       ORDER BY re.position))
        INTO v_original
        FROM routine_exercises re JOIN exercises e ON e.id = re.exercise_id
        WHERE re.routine_id = v_routine AND re.day_of_week = v_dow;

        -- Clasificación determinista del riesgo
        IF v_fatigue >= 9 OR v_sleep < 4 THEN
            v_risk := 'blocked';  v_source := 'rules';    v_rules := ARRAY['R1_BLOCK_FATIGUE_OR_SLEEP'];
            v_reason := format('Fatiga %s/10 y %s h de sueño: se sustituye la sesión por movilidad suave para priorizar la recuperación.', v_fatigue, v_sleep);
            SELECT jsonb_build_object(
                       'session_type', 'mobility',
                       'estimated_duration_min', 25,
                       'exercises', jsonb_agg(jsonb_build_object(
                           'exercise_id', e.id, 'name', e.name, 'sets', 2, 'reps_min', 8, 'reps_max', 10,
                           'rest_seconds', 30, 'target_rpe', NULL) ORDER BY e.id))
            INTO v_adjusted
            FROM exercises e WHERE e.movement_pattern = 'mobility';
        ELSIF v_fatigue >= 8 OR v_sleep < 5 THEN
            v_risk := 'high';     v_source := 'fallback'; v_rules := ARRAY['R2_HIGH_FATIGUE', 'F1_VOLUME_MINUS_25'];
            v_reason := format('Fatiga %s/10 con %s h de sueño. La IA no respondió y se aplicó el respaldo: -25 %% de series y RPE máximo 7.', v_fatigue, v_sleep);
            SELECT jsonb_set(v_original, '{session_type}', '"reduced"')
                   || jsonb_build_object('exercises', jsonb_agg(
                        x || jsonb_build_object('sets', greatest(1, round((x->>'sets')::int * 0.75)),
                                                'target_rpe', least(coalesce((x->>'target_rpe')::numeric, 7), 7))))
            INTO v_adjusted
            FROM jsonb_array_elements(v_original->'exercises') AS x;
        ELSIF v_fatigue >= 6 OR v_sleep < 6.5 THEN
            v_risk := 'moderate'; v_source := 'ai';       v_rules := ARRAY['R3_MODERATE_CAP_RPE_8'];
            v_reason := format('Fatiga %s/10: se mantiene la estructura, se quita una serie por ejercicio y se limita el RPE a 8 para llegar descansada a la próxima sesión.', v_fatigue);
            SELECT jsonb_set(v_original, '{session_type}', '"reduced"')
                   || jsonb_build_object('exercises', jsonb_agg(
                        x || jsonb_build_object('sets', greatest(1, (x->>'sets')::int - 1))))
            INTO v_adjusted
            FROM jsonb_array_elements(v_original->'exercises') AS x;
        ELSE
            v_risk := 'low';      v_source := 'rules';    v_rules := ARRAY[]::TEXT[];
            v_reason := 'Fatiga y sueño dentro de rango: se mantiene la sesión planificada.';
            v_adjusted := v_original;
        END IF;

        INSERT INTO workout_sessions (user_id, routine_id, checkin_id, session_date, status,
                                      started_at, completed_at, duration_minutes, perceived_effort)
        VALUES (v_user, v_routine, v_checkin, v_date,
                CASE WHEN d = 13 THEN 'skipped' ELSE 'completed' END,
                CASE WHEN d = 13 THEN NULL ELSE v_date + TIME '18:30' END,
                CASE WHEN d = 13 THEN NULL ELSE v_date + TIME '18:30' + make_interval(mins => least(v_minutes, (v_adjusted->>'estimated_duration_min')::int)) END,
                CASE WHEN d = 13 THEN NULL ELSE least(v_minutes, (v_adjusted->>'estimated_duration_min')::int) END,
                CASE WHEN d = 13 THEN NULL ELSE least(10, v_fatigue + 2) END)
        RETURNING id INTO v_session;

        INSERT INTO session_adjustments (session_id, source, risk_level, original_plan, adjusted_plan,
                                         rationale, rules_applied, ai_model, ai_latency_ms)
        VALUES (v_session, v_source, v_risk, v_original, v_adjusted, v_reason, v_rules,
                CASE v_source WHEN 'ai' THEN 'mock-multimodal-v1' WHEN 'fallback' THEN 'mock-multimodal-v1' END,
                CASE v_source WHEN 'ai' THEN 4200 WHEN 'fallback' THEN 20000 END);
    END LOOP;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. Escaneos de IA de María (resultados conformes a LabelScanAI / MenuScanAI)
-- -----------------------------------------------------------------------------
INSERT INTO ai_scan_history (user_id, scan_type, image_sha256, image_bytes, mime_type, status,
                             result, confidence, ai_model, latency_ms, created_at)
SELECT u.id, s.scan_type, encode(sha256(convert_to(s.image_key, 'UTF8')), 'hex'), s.bytes, 'image/jpeg',
       s.status, s.result::jsonb, s.confidence, 'mock-multimodal-v1', s.latency,
       (CURRENT_DATE - s.days_ago) + TIME '13:05'
FROM users u
CROSS JOIN (VALUES
    ('label', 'demo-label-barrita', 412345, 'succeeded', 0.92, 3800, 3,
     '{"schema_version":"1.0","is_valid_input":true,"confidence":0.92,"product_name":"Barrita proteica sabor cacao","serving_size_g":45,
       "per_100g":{"kcal":380,"protein_g":33,"carbs_g":35,"fat_g":12,"sugars_g":4,"fiber_g":12,"salt_g":0.4},
       "per_serving":{"kcal":171,"protein_g":14.9,"carbs_g":15.8,"fat_g":5.4,"sugars_g":1.8,"fiber_g":5.4,"salt_g":0.2},
       "warnings":[]}'),
    ('menu', 'demo-menu-restaurante', 1298344, 'succeeded', 0.78, 6100, 6,
     '{"schema_version":"1.0","is_valid_input":true,"confidence":0.78,
       "dishes":[
         {"name":"Ensalada César con pollo","portion_description":"plato individual (~350 g)","estimated":{"kcal":520,"protein_g":38,"carbs_g":22,"fat_g":31},"confidence":0.7},
         {"name":"Lubina a la plancha con verduras","portion_description":"plato individual (~400 g)","estimated":{"kcal":430,"protein_g":42,"carbs_g":18,"fat_g":20},"confidence":0.75},
         {"name":"Hamburguesa con patatas fritas","portion_description":"plato individual (~450 g)","estimated":{"kcal":1050,"protein_g":42,"carbs_g":88,"fat_g":58},"confidence":0.8}],
       "recommendations":[
         {"dish_index":1,"reason":"Alta en proteína y moderada en grasa; encaja con un objetivo de déficit."},
         {"dish_index":0,"reason":"Buena proteína; pide la salsa aparte para reducir grasa."}],
       "warnings":["Estimación orientativa: las raciones reales pueden variar."]}')
) AS s(scan_type, image_key, bytes, status, confidence, latency, days_ago, result)
WHERE u.email = 'maria@fitpulse.dev';

-- -----------------------------------------------------------------------------
-- 7. Diario nutricional de María (14 días + hoy)
-- -----------------------------------------------------------------------------
WITH maria AS (SELECT id FROM users WHERE email = 'maria@fitpulse.dev'),
meals(meal_type, slot, food_name, quantity_g, kcal, protein_g, carbs_g, fat_g) AS (
    VALUES
    ('breakfast', 0, 'Avena con leche y plátano',                  350, 425, 18, 68,  9),
    ('breakfast', 1, 'Tostadas integrales con huevo y aguacate',   220, 440, 22, 38, 22),
    ('lunch',     0, 'Pechuga de pollo con arroz y verduras',      450, 600, 48, 70, 14),
    ('lunch',     1, 'Lentejas estofadas con verduras',            400, 510, 28, 72, 12),
    ('lunch',     2, 'Salmón con patata y ensalada',               420, 620, 38, 48, 30),
    ('dinner',    0, 'Tortilla francesa con ensalada y pan',       300, 465, 26, 40, 22),
    ('dinner',    1, 'Merluza al horno con verduras',              380, 370, 36, 24, 14),
    ('snack',     0, 'Yogur griego con frutos rojos y nueces',     200, 280, 16, 18, 16),
    ('snack',     1, 'Batido de proteína con leche',               300, 225, 30, 14,  5)
),
days AS (SELECT g AS days_ago FROM generate_series(0, 14) AS g)
INSERT INTO nutrition_logs (user_id, log_date, meal_type, source, food_name, quantity_g,
                            kcal, protein_g, carbs_g, fat_g, is_estimate)
SELECT (SELECT id FROM maria), CURRENT_DATE - d.days_ago, m.meal_type, 'manual', m.food_name, m.quantity_g,
       m.kcal, m.protein_g, m.carbs_g, m.fat_g, FALSE
FROM days d
JOIN meals m ON m.slot = d.days_ago % (CASE m.meal_type WHEN 'lunch' THEN 3 ELSE 2 END)
-- Hoy solo hay desayuno registrado: el panel mostrará el saldo restante.
-- Los días 3 y 6 la merienda / comida vienen del escáner (ver inserciones siguientes).
WHERE (d.days_ago <> 0 OR m.meal_type = 'breakfast')
  AND NOT (d.days_ago = 3 AND m.meal_type = 'snack')
  AND NOT (d.days_ago = 6 AND m.meal_type = 'lunch');

-- Comidas confirmadas desde el escáner (estimaciones, enlazadas a su escaneo)
INSERT INTO nutrition_logs (user_id, scan_id, log_date, meal_type, source, food_name, quantity_g,
                            kcal, protein_g, carbs_g, fat_g, is_estimate)
SELECT s.user_id, s.id, s.created_at::date, v.meal_type, v.source, v.food_name, v.quantity_g,
       v.kcal, v.protein_g, v.carbs_g, v.fat_g, TRUE
FROM ai_scan_history s
JOIN (VALUES
    ('label', 'snack', 'scan_label', 'Barrita proteica sabor cacao',     45, 171, 14.9, 15.8,  5.4),
    ('menu',  'lunch', 'scan_menu',  'Lubina a la plancha con verduras', 400, 430, 42.0, 18.0, 20.0)
) AS v(scan_type, meal_type, source, food_name, quantity_g, kcal, protein_g, carbs_g, fat_g)
  ON v.scan_type = s.scan_type
JOIN users u ON u.id = s.user_id AND u.email = 'maria@fitpulse.dev';

COMMIT;

-- Resumen rápido tras la carga
SELECT 'users' AS tabla, count(*) FROM users
UNION ALL SELECT 'exercises', count(*) FROM exercises
UNION ALL SELECT 'routine_exercises', count(*) FROM routine_exercises
UNION ALL SELECT 'daily_checkins', count(*) FROM daily_checkins
UNION ALL SELECT 'workout_sessions', count(*) FROM workout_sessions
UNION ALL SELECT 'session_adjustments', count(*) FROM session_adjustments
UNION ALL SELECT 'ai_scan_history', count(*) FROM ai_scan_history
UNION ALL SELECT 'nutrition_logs', count(*) FROM nutrition_logs;
