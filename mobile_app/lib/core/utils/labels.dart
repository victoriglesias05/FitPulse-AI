// Ruta: mobile_app/lib/core/utils/labels.dart
//
// Textos visibles para los valores que viajan en la API (en inglés, por contrato).
const goalLabels = {
  'deficit': 'Perder grasa',
  'maintenance': 'Definir y mantener',
  'surplus': 'Ganar músculo',
};

const goalDescriptions = {
  'deficit': 'Déficit calórico moderado (−15 %) sin perder fuerza.',
  'maintenance': 'Mismas calorías: mejorar composición y rendimiento.',
  'surplus': 'Superávit ligero (+10 %) para construir músculo.',
};

const programGoalLabels = {
  'fat_loss': 'Pérdida de grasa',
  'hypertrophy': 'Hipertrofia',
  'definition': 'Definición',
  'strength': 'Fuerza',
  'general': 'Forma general',
};

const levelLabels = {'beginner': 'Principiante', 'intermediate': 'Intermedio', 'advanced': 'Avanzado'};

const placeLabels = {'gym': 'Gimnasio', 'home': 'Casa con material', 'bodyweight': 'Sin material'};

const placeDescriptions = {
  'gym': 'Barras, máquinas y poleas',
  'home': 'Mancuernas, banco y bandas',
  'bodyweight': 'Solo tu peso corporal',
};

const activityLabels = {
  'sedentary': 'Sedentario',
  'light': 'Ligero',
  'moderate': 'Moderado',
  'active': 'Activo',
  'very_active': 'Muy activo',
};

const activityDescriptions = {
  'sedentary': 'Trabajo sentado y poco movimiento',
  'light': 'Caminas a diario o entrenas 1-2 días',
  'moderate': 'Entrenas 3-4 días por semana',
  'active': 'Entrenas 5-6 días o trabajo físico',
  'very_active': 'Doble sesión o trabajo muy exigente',
};

const muscleLabels = {
  'chest': 'Pecho',
  'back': 'Espalda',
  'legs': 'Pierna',
  'glutes': 'Glúteo',
  'shoulders': 'Hombro',
  'arms': 'Brazos',
  'core': 'Core',
  'full_body': 'Cuerpo completo',
};

const weekdayShort = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
const weekdayLong = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];

String label(Map<String, String> map, String key) => map[key] ?? key;
