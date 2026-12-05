-- =============================================================================
-- FitPulse AI · Migración 001: programas de entrenamiento predefinidos
-- Ruta: database/migrations/001_program_templates.sql
--
-- Idempotente: se puede ejecutar varias veces sin duplicar nada.
--   psql "postgresql://fitpulse:fitpulse@localhost:5432/fitpulse" -v ON_ERROR_STOP=1 -f database/migrations/001_program_templates.sql
-- En Docker se carga automáticamente tras schema.sql y seed.sql (03_programs.sql).
-- =============================================================================
SET client_encoding = 'UTF8';
SET search_path TO fitpulse, public;

BEGIN;

CREATE TABLE IF NOT EXISTS program_templates (
    id                 SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    slug               TEXT     NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9-]{3,60}$'),
    name               TEXT     NOT NULL CHECK (length(name) BETWEEN 3 AND 80),
    goal               TEXT     NOT NULL
                       CHECK (goal IN ('fat_loss', 'hypertrophy', 'definition', 'strength', 'general')),
    level              TEXT     NOT NULL CHECK (level IN ('beginner', 'intermediate', 'advanced')),
    equipment_profile  TEXT     NOT NULL CHECK (equipment_profile IN ('gym', 'home', 'bodyweight')),
    days_per_week      SMALLINT NOT NULL CHECK (days_per_week BETWEEN 2 AND 6),
    duration_weeks     SMALLINT NOT NULL CHECK (duration_weeks BETWEEN 1 AND 24),
    summary            TEXT     NOT NULL CHECK (length(summary) BETWEEN 10 AND 160),
    description        TEXT     NOT NULL,
    is_active          BOOLEAN  NOT NULL DEFAULT TRUE
);

CREATE TABLE IF NOT EXISTS program_template_exercises (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    template_id   SMALLINT NOT NULL REFERENCES program_templates(id) ON DELETE CASCADE,
    exercise_id   BIGINT   NOT NULL REFERENCES exercises(id) ON DELETE RESTRICT,
    day_of_week   SMALLINT NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
    day_name      TEXT     NOT NULL CHECK (length(day_name) BETWEEN 2 AND 40),
    position      SMALLINT NOT NULL CHECK (position BETWEEN 1 AND 20),
    sets          SMALLINT NOT NULL CHECK (sets BETWEEN 1 AND 10),
    reps_min      SMALLINT NOT NULL CHECK (reps_min BETWEEN 1 AND 50),
    reps_max      SMALLINT NOT NULL CHECK (reps_max BETWEEN 1 AND 50),
    rest_seconds  SMALLINT NOT NULL CHECK (rest_seconds BETWEEN 0 AND 600),
    target_rpe    NUMERIC(3,1)       CHECK (target_rpe BETWEEN 1 AND 10),
    CONSTRAINT ck_template_reps CHECK (reps_max >= reps_min),
    CONSTRAINT uq_template_day_position UNIQUE (template_id, day_of_week, position)
);
CREATE INDEX IF NOT EXISTS ix_template_exercises_exercise ON program_template_exercises (exercise_id);

-- Qué programa originó cada rutina (para mostrar «programa actual»).
ALTER TABLE workout_routines
    ADD COLUMN IF NOT EXISTS source_template_id SMALLINT REFERENCES program_templates(id) ON DELETE SET NULL;

-- Preferencias del perfil que usa el recomendador de programas (asistente de bienvenida).
ALTER TABLE user_profiles
    ADD COLUMN IF NOT EXISTS training_place TEXT NOT NULL DEFAULT 'gym'
        CHECK (training_place IN ('gym', 'home', 'bodyweight')),
    ADD COLUMN IF NOT EXISTS days_available SMALLINT NOT NULL DEFAULT 3
        CHECK (days_available BETWEEN 2 AND 6);

-- -----------------------------------------------------------------------------
-- Programas
-- -----------------------------------------------------------------------------
INSERT INTO program_templates (slug, name, goal, level, equipment_profile, days_per_week, duration_weeks, summary, description)
VALUES
    ('perdida-grasa-full-body-3', 'Pérdida de grasa · Full body', 'fat_loss', 'beginner', 'gym', 3, 8,
     'Tres sesiones de cuerpo completo con descansos cortos y cardio suave al final.',
     'Circuito de básicos con descansos de 60 s para mantener el gasto alto sin castigar la recuperación. '
     'Cada sesión termina con caminata rápida. Combínalo con un déficit calórico moderado.'),
    ('hipertrofia-torso-pierna-4', 'Hipertrofia · Torso / Pierna', 'hypertrophy', 'intermediate', 'gym', 4, 10,
     'Cuatro días alternando torso y pierna con volumen moderado-alto en rangos de 8-12.',
     'Clásico reparto torso/pierna: cada grupo muscular se entrena dos veces por semana. '
     'Progresa añadiendo repeticiones dentro del rango antes de subir el peso.'),
    ('definicion-ppl-3', 'Definición · Empuje / Tirón / Pierna', 'definition', 'intermediate', 'gym', 3, 8,
     'Empuje, tirón y pierna una vez por semana, con un finisher metabólico en cada sesión.',
     'Mantiene la fuerza mientras se reduce grasa: volumen suficiente para conservar músculo '
     'y un trabajo final con kettlebell o burpees para aumentar el gasto.'),
    ('fuerza-basica-3', 'Fuerza básica · A/B', 'strength', 'intermediate', 'gym', 3, 12,
     'Sentadilla, press y peso muerto en series cortas y pesadas, alternando sesiones A y B.',
     'Programa de fuerza con descansos largos (2-3 min) y RPE alto en los básicos. '
     'La semana alterna A-B-A y B-A-B. Prioriza la técnica antes que el peso.'),
    ('casa-sin-material-3', 'En casa sin material', 'general', 'beginner', 'bodyweight', 3, 6,
     'Tres sesiones de 30-40 minutos solo con tu peso corporal. Ideal para empezar.',
     'Patrones básicos de empuje, piernas y core con progresiones sencillas. '
     'Cuando completes todas las series con buena técnica, sube repeticiones o pasa a la versión con mancuernas.'),
    ('casa-mancuernas-4', 'En casa con mancuernas', 'hypertrophy', 'beginner', 'home', 4, 8,
     'Cuatro días con mancuernas, banco y banda elástica para ganar músculo sin ir al gimnasio.',
     'Reparto torso/pierna adaptado a material doméstico. Las bandas sustituyen a las poleas '
     'en los tirones y los ejercicios unilaterales compensan la falta de carga.')
ON CONFLICT (slug) DO NOTHING;

-- -----------------------------------------------------------------------------
-- Ejercicios de cada programa (por nombre del catálogo; solo si el programa está vacío)
-- -----------------------------------------------------------------------------
WITH plan(slug, dow, day_name, pos, exercise_name, sets, rmin, rmax, rest, rpe) AS (
    VALUES
    -- Pérdida de grasa · L/X/V la misma sesión
    ('perdida-grasa-full-body-3', 1, 'Full body', 1, 'Sentadilla goblet',                 3, 12, 15,  60, 7.0),
    ('perdida-grasa-full-body-3', 1, 'Full body', 2, 'Press de banca con mancuernas',     3, 10, 12,  60, 7.0),
    ('perdida-grasa-full-body-3', 1, 'Full body', 3, 'Remo en polea baja',                3, 12, 15,  60, 7.0),
    ('perdida-grasa-full-body-3', 1, 'Full body', 4, 'Peso muerto rumano con mancuernas', 3, 10, 12,  60, 7.0),
    ('perdida-grasa-full-body-3', 1, 'Full body', 5, 'Dead bug',                          3, 10, 12,  45, NULL),
    ('perdida-grasa-full-body-3', 1, 'Full body', 6, 'Caminata rápida',                   1, 15, 20,   0, NULL),
    ('perdida-grasa-full-body-3', 3, 'Full body', 1, 'Prensa de piernas',                 3, 12, 15,  60, 7.0),
    ('perdida-grasa-full-body-3', 3, 'Full body', 2, 'Press de hombros con mancuernas',   3, 10, 12,  60, 7.0),
    ('perdida-grasa-full-body-3', 3, 'Full body', 3, 'Jalón al pecho',                    3, 12, 15,  60, 7.0),
    ('perdida-grasa-full-body-3', 3, 'Full body', 4, 'Zancadas con mancuernas',           3, 10, 12,  60, 7.0),
    ('perdida-grasa-full-body-3', 3, 'Full body', 5, 'Pallof press con banda',            3, 10, 12,  45, NULL),
    ('perdida-grasa-full-body-3', 3, 'Full body', 6, 'Caminata rápida',                   1, 15, 20,   0, NULL),
    ('perdida-grasa-full-body-3', 5, 'Full body', 1, 'Swing con kettlebell',              4, 12, 15,  60, 7.0),
    ('perdida-grasa-full-body-3', 5, 'Full body', 2, 'Flexiones',                         3,  8, 15,  60, NULL),
    ('perdida-grasa-full-body-3', 5, 'Full body', 3, 'Remo con mancuerna a una mano',     3, 10, 12,  60, 7.0),
    ('perdida-grasa-full-body-3', 5, 'Full body', 4, 'Puente de glúteo',                  3, 12, 15,  45, NULL),
    ('perdida-grasa-full-body-3', 5, 'Full body', 5, 'Paseo del granjero',                3,  4,  6,  60, NULL),
    ('perdida-grasa-full-body-3', 5, 'Full body', 6, 'Caminata rápida',                   1, 15, 20,   0, NULL),
    -- Hipertrofia · Torso / Pierna
    ('hipertrofia-torso-pierna-4', 1, 'Torso A', 1, 'Press de banca con barra',          4,  6, 10, 120, 8.0),
    ('hipertrofia-torso-pierna-4', 1, 'Torso A', 2, 'Remo con barra',                    4,  8, 10, 120, 8.0),
    ('hipertrofia-torso-pierna-4', 1, 'Torso A', 3, 'Press de hombros con mancuernas',   3,  8, 12,  90, 8.0),
    ('hipertrofia-torso-pierna-4', 1, 'Torso A', 4, 'Jalón al pecho',                    3, 10, 12,  75, 8.0),
    ('hipertrofia-torso-pierna-4', 1, 'Torso A', 5, 'Curl de bíceps con mancuernas',     3, 10, 15,  60, 8.5),
    ('hipertrofia-torso-pierna-4', 1, 'Torso A', 6, 'Extensión de tríceps en polea',     3, 10, 15,  60, 8.5),
    ('hipertrofia-torso-pierna-4', 2, 'Pierna A', 1, 'Sentadilla trasera con barra',     4,  6, 10, 150, 8.0),
    ('hipertrofia-torso-pierna-4', 2, 'Pierna A', 2, 'Peso muerto rumano con barra',     3,  8, 10, 120, 8.0),
    ('hipertrofia-torso-pierna-4', 2, 'Pierna A', 3, 'Sentadilla búlgara',               3, 10, 12,  90, 8.0),
    ('hipertrofia-torso-pierna-4', 2, 'Pierna A', 4, 'Hip thrust con barra',             3, 10, 12,  90, 8.0),
    ('hipertrofia-torso-pierna-4', 2, 'Pierna A', 5, 'Pallof press con banda',           3, 10, 12,  45, NULL),
    ('hipertrofia-torso-pierna-4', 4, 'Torso B', 1, 'Press inclinado con mancuernas',    4,  8, 12,  90, 8.0),
    ('hipertrofia-torso-pierna-4', 4, 'Torso B', 2, 'Dominadas',                         4,  6, 10, 120, 8.5),
    ('hipertrofia-torso-pierna-4', 4, 'Torso B', 3, 'Aperturas en polea',                3, 12, 15,  60, 8.5),
    ('hipertrofia-torso-pierna-4', 4, 'Torso B', 4, 'Remo en polea baja',                3, 10, 12,  75, 8.0),
    ('hipertrofia-torso-pierna-4', 4, 'Torso B', 5, 'Elevaciones laterales',             4, 12, 15,  60, 9.0),
    ('hipertrofia-torso-pierna-4', 4, 'Torso B', 6, 'Face pull con banda',               3, 15, 20,  45, NULL),
    ('hipertrofia-torso-pierna-4', 5, 'Pierna B', 1, 'Prensa de piernas',                4, 10, 12, 120, 8.0),
    ('hipertrofia-torso-pierna-4', 5, 'Pierna B', 2, 'Peso muerto rumano con mancuernas',3, 10, 12,  90, 8.0),
    ('hipertrofia-torso-pierna-4', 5, 'Pierna B', 3, 'Zancadas con mancuernas',          3, 10, 12,  90, 8.0),
    ('hipertrofia-torso-pierna-4', 5, 'Pierna B', 4, 'Puente de glúteo',                 3, 12, 15,  60, NULL),
    ('hipertrofia-torso-pierna-4', 5, 'Pierna B', 5, 'Dead bug',                         3, 10, 12,  45, NULL),
    -- Definición · Empuje / Tirón / Pierna
    ('definicion-ppl-3', 1, 'Empuje', 1, 'Press de banca con mancuernas',                4,  8, 12,  90, 8.0),
    ('definicion-ppl-3', 1, 'Empuje', 2, 'Press militar con barra',                      3,  6, 10, 120, 8.0),
    ('definicion-ppl-3', 1, 'Empuje', 3, 'Aperturas en polea',                           3, 12, 15,  60, 8.0),
    ('definicion-ppl-3', 1, 'Empuje', 4, 'Elevaciones laterales',                        3, 12, 15,  60, 8.5),
    ('definicion-ppl-3', 1, 'Empuje', 5, 'Extensión de tríceps en polea',                3, 12, 15,  60, 8.5),
    ('definicion-ppl-3', 1, 'Empuje', 6, 'Burpees',                                      3, 10, 12,  60, NULL),
    ('definicion-ppl-3', 3, 'Tirón', 1, 'Dominadas',                                     4,  6, 10, 120, 8.5),
    ('definicion-ppl-3', 3, 'Tirón', 2, 'Remo con barra',                                3,  8, 10, 120, 8.0),
    ('definicion-ppl-3', 3, 'Tirón', 3, 'Remo en polea baja',                            3, 10, 12,  75, 8.0),
    ('definicion-ppl-3', 3, 'Tirón', 4, 'Face pull con banda',                           3, 15, 20,  45, NULL),
    ('definicion-ppl-3', 3, 'Tirón', 5, 'Curl de bíceps con barra',                      3, 10, 12,  60, 8.5),
    ('definicion-ppl-3', 3, 'Tirón', 6, 'Swing con kettlebell',                          4, 15, 20,  45, NULL),
    ('definicion-ppl-3', 5, 'Pierna', 1, 'Sentadilla trasera con barra',                 4,  6, 10, 150, 8.0),
    ('definicion-ppl-3', 5, 'Pierna', 2, 'Hip thrust con barra',                         3,  8, 12,  90, 8.0),
    ('definicion-ppl-3', 5, 'Pierna', 3, 'Sentadilla búlgara',                           3, 10, 12,  90, 8.0),
    ('definicion-ppl-3', 5, 'Pierna', 4, 'Peso muerto rumano con mancuernas',            3, 10, 12,  90, 8.0),
    ('definicion-ppl-3', 5, 'Pierna', 5, 'Paseo del granjero',                           3,  4,  6,  60, NULL),
    -- Fuerza básica · A (L, V) / B (X)
    ('fuerza-basica-3', 1, 'Sesión A', 1, 'Sentadilla trasera con barra',                5,  3,  5, 180, 8.5),
    ('fuerza-basica-3', 1, 'Sesión A', 2, 'Press de banca con barra',                    5,  3,  5, 180, 8.5),
    ('fuerza-basica-3', 1, 'Sesión A', 3, 'Remo con barra',                              3,  5,  8, 120, 8.0),
    ('fuerza-basica-3', 1, 'Sesión A', 4, 'Dead bug',                                    3, 10, 12,  45, NULL),
    ('fuerza-basica-3', 3, 'Sesión B', 1, 'Peso muerto convencional',                    3,  3,  5, 180, 8.5),
    ('fuerza-basica-3', 3, 'Sesión B', 2, 'Press militar con barra',                     5,  3,  5, 180, 8.5),
    ('fuerza-basica-3', 3, 'Sesión B', 3, 'Dominadas',                                   3,  4,  8, 150, 8.5),
    ('fuerza-basica-3', 3, 'Sesión B', 4, 'Paseo del granjero',                          3,  4,  6,  90, NULL),
    ('fuerza-basica-3', 5, 'Sesión A', 1, 'Sentadilla trasera con barra',                5,  3,  5, 180, 8.5),
    ('fuerza-basica-3', 5, 'Sesión A', 2, 'Press de banca con barra',                    5,  3,  5, 180, 8.5),
    ('fuerza-basica-3', 5, 'Sesión A', 3, 'Remo con barra',                              3,  5,  8, 120, 8.0),
    ('fuerza-basica-3', 5, 'Sesión A', 4, 'Dead bug',                                    3, 10, 12,  45, NULL),
    -- En casa sin material
    ('casa-sin-material-3', 1, 'Cuerpo completo', 1, 'Sentadilla con peso corporal',     3, 15, 20,  60, NULL),
    ('casa-sin-material-3', 1, 'Cuerpo completo', 2, 'Flexiones inclinadas',             3,  8, 15,  60, NULL),
    ('casa-sin-material-3', 1, 'Cuerpo completo', 3, 'Puente de glúteo',                 3, 15, 20,  45, NULL),
    ('casa-sin-material-3', 1, 'Cuerpo completo', 4, 'Dead bug',                         3, 10, 12,  45, NULL),
    ('casa-sin-material-3', 1, 'Cuerpo completo', 5, 'Plancha frontal',                  3,  3,  6,  45, NULL),
    ('casa-sin-material-3', 3, 'Cuerpo completo', 1, 'Zancadas alternas',                3, 10, 12,  60, NULL),
    ('casa-sin-material-3', 3, 'Cuerpo completo', 2, 'Flexiones',                        3,  6, 12,  60, NULL),
    ('casa-sin-material-3', 3, 'Cuerpo completo', 3, 'Flexiones en pica',                3,  6, 10,  60, NULL),
    ('casa-sin-material-3', 3, 'Cuerpo completo', 4, 'Burpees',                          3,  8, 10,  60, NULL),
    ('casa-sin-material-3', 3, 'Cuerpo completo', 5, 'Gato-camello',                     2,  8, 10,  30, NULL),
    ('casa-sin-material-3', 5, 'Cuerpo completo', 1, 'Sentadilla con peso corporal',     4, 15, 20,  60, NULL),
    ('casa-sin-material-3', 5, 'Cuerpo completo', 2, 'Flexiones',                        3,  6, 12,  60, NULL),
    ('casa-sin-material-3', 5, 'Cuerpo completo', 3, 'Puente de glúteo',                 3, 15, 20,  45, NULL),
    ('casa-sin-material-3', 5, 'Cuerpo completo', 4, 'Plancha frontal',                  3,  3,  6,  45, NULL),
    ('casa-sin-material-3', 5, 'Cuerpo completo', 5, 'Caminata rápida',                  1, 20, 30,   0, NULL),
    -- En casa con mancuernas
    ('casa-mancuernas-4', 1, 'Torso A', 1, 'Press de banca con mancuernas',              4,  8, 12,  90, 8.0),
    ('casa-mancuernas-4', 1, 'Torso A', 2, 'Remo con mancuerna a una mano',              4,  8, 12,  90, 8.0),
    ('casa-mancuernas-4', 1, 'Torso A', 3, 'Press de hombros con mancuernas',            3,  8, 12,  90, 8.0),
    ('casa-mancuernas-4', 1, 'Torso A', 4, 'Remo con banda elástica',                    3, 12, 15,  60, NULL),
    ('casa-mancuernas-4', 1, 'Torso A', 5, 'Curl de bíceps con mancuernas',              3, 10, 15,  60, 8.5),
    ('casa-mancuernas-4', 2, 'Pierna A', 1, 'Sentadilla goblet',                         4, 10, 15,  90, 8.0),
    ('casa-mancuernas-4', 2, 'Pierna A', 2, 'Peso muerto rumano con mancuernas',         3, 10, 12,  90, 8.0),
    ('casa-mancuernas-4', 2, 'Pierna A', 3, 'Sentadilla búlgara',                        3, 10, 12,  90, 8.0),
    ('casa-mancuernas-4', 2, 'Pierna A', 4, 'Puente de glúteo',                          3, 12, 15,  60, NULL),
    ('casa-mancuernas-4', 4, 'Torso B', 1, 'Press inclinado con mancuernas',             4,  8, 12,  90, 8.0),
    ('casa-mancuernas-4', 4, 'Torso B', 2, 'Remo con banda elástica',                    4, 12, 15,  60, NULL),
    ('casa-mancuernas-4', 4, 'Torso B', 3, 'Elevaciones laterales',                      3, 12, 15,  60, 8.5),
    ('casa-mancuernas-4', 4, 'Torso B', 4, 'Face pull con banda',                        3, 15, 20,  45, NULL),
    ('casa-mancuernas-4', 4, 'Torso B', 5, 'Fondos en banco',                            3, 10, 15,  60, NULL),
    ('casa-mancuernas-4', 5, 'Pierna B', 1, 'Zancadas con mancuernas',                   4, 10, 12,  90, 8.0),
    ('casa-mancuernas-4', 5, 'Pierna B', 2, 'Sentadilla goblet',                         3, 12, 15,  90, 8.0),
    ('casa-mancuernas-4', 5, 'Pierna B', 3, 'Puente de glúteo',                          3, 15, 20,  60, NULL),
    ('casa-mancuernas-4', 5, 'Pierna B', 4, 'Pallof press con banda',                    3, 10, 12,  45, NULL)
)
INSERT INTO program_template_exercises
    (template_id, exercise_id, day_of_week, day_name, position, sets, reps_min, reps_max, rest_seconds, target_rpe)
SELECT t.id, e.id, p.dow, p.day_name, p.pos, p.sets, p.rmin, p.rmax, p.rest, p.rpe
FROM plan p
JOIN program_templates t ON t.slug = p.slug
JOIN exercises e ON e.name = p.exercise_name
WHERE NOT EXISTS (SELECT 1 FROM program_template_exercises x WHERE x.template_id = t.id);

-- Comprobación: todos los ejercicios del plan existen en el catálogo.
DO $$
DECLARE v_missing INTEGER;
BEGIN
    SELECT count(*) INTO v_missing FROM program_templates t
    WHERE NOT EXISTS (SELECT 1 FROM program_template_exercises x WHERE x.template_id = t.id);
    IF v_missing > 0 THEN
        RAISE EXCEPTION 'Hay % programas sin ejercicios: revisa los nombres del catálogo', v_missing;
    END IF;
END;
$$;

COMMIT;

SELECT t.name, t.days_per_week AS dias, count(x.id) AS ejercicios
FROM program_templates t JOIN program_template_exercises x ON x.template_id = t.id
GROUP BY t.id ORDER BY t.id;
