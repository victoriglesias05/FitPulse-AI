// Ruta: mobile_app/test/profile_programs_test.dart
// Ejecutar: flutter test test/profile_programs_test.dart
//
// Bloques 1 y 2: perfil completo y programas leen/escriben el JSON exacto de la API.
import 'package:fitpulse_app/features/auth/domain/user.dart';
import 'package:fitpulse_app/features/programs/domain/program_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final meJson = {
    'id': 1,
    'email': 'maria@fitpulse.dev',
    'role': 'user',
    'ai_consent_at': '2030-01-01T10:00:00Z',
    'profile': {
      'birth_date': '1995-03-12',
      'sex': 'female',
      'height_cm': 165.0,
      'weight_kg': 62,
      'activity_level': 'moderate',
      'goal': 'deficit',
      'experience_level': 'intermediate',
      'training_place': 'home',
      'days_available': 4,
      'targets': {'kcal': 1786, 'protein_g': 112, 'carbs_g': 196, 'fat_g': 56},
    },
  };

  test('Me lee el perfil completo, incluidas las preferencias de entreno', () {
    final me = Me.fromJson(meJson);
    expect(me.displayName, 'Maria');
    expect(me.aiConsent, isTrue);
    final p = me.profile!;
    expect(p.data.weightKg, 62.0);
    expect(p.data.trainingPlace, 'home');
    expect(p.data.daysAvailable, 4);
    expect(p.targets.kcal, 1786);
  });

  test('Me sin perfil (usuario nuevo) → profile null y sin consentimiento', () {
    final me = Me.fromJson({'id': 2, 'email': 'x@y.z', 'role': 'user', 'ai_consent_at': null, 'profile': null});
    expect(me.profile, isNull);
    expect(me.aiConsent, isFalse);
  });

  test('ProfileDraft.toJson envía solo datos del usuario, nunca objetivos', () {
    final json = Profile.fromJson(meJson['profile']! as Map<String, dynamic>).data.toJson();
    expect(json['birth_date'], '1995-03-12');
    expect(json['training_place'], 'home');
    expect(json.containsKey('targets'), isFalse);
    expect(json.containsKey('target_kcal'), isFalse);
  });

  test('ProgramDetail agrupa días y calcula series totales', () {
    final d = ProgramDetail.fromJson({
      'slug': 'casa-mancuernas-4',
      'name': 'Casa con mancuernas',
      'goal': 'hypertrophy',
      'level': 'beginner',
      'equipment_profile': 'home',
      'days_per_week': 4,
      'duration_weeks': 8,
      'summary': 'Resumen',
      'exercise_count': 2,
      'score': 8,
      'feasible': true,
      'recommended': true,
      'reasons': ['Encaja con tu objetivo'],
      'description': 'Descripción',
      'days': [
        {
          'day_of_week': 1,
          'day_name': 'Torso A',
          'exercises': [
            {'exercise_id': 1, 'name': 'Press', 'muscle_group': 'chest', 'sets': 4, 'reps_min': 8,
             'reps_max': 12, 'rest_seconds': 90, 'target_rpe': 8},
            {'exercise_id': 2, 'name': 'Remo', 'muscle_group': 'back', 'sets': 3, 'reps_min': 10,
             'reps_max': 10, 'rest_seconds': 60, 'target_rpe': null},
          ],
        },
      ],
    });
    expect(d.summary.recommended, isTrue);
    expect(d.days.single.totalSets, 7);
    expect(d.days.single.exercises.first.prescription, '4 × 8-12 · 90s');
    expect(d.days.single.exercises.last.prescription, '3 × 10 · 60s');
  });

  test('ProgramFilters solo envía los filtros activos', () {
    expect(const ProgramFilters().toQuery(), isEmpty);
    expect(const ProgramFilters(goal: 'strength', days: 3).toQuery(), {'goal': 'strength', 'days': 3});
    expect(const ProgramFilters(goal: 'a'), const ProgramFilters(goal: 'a'));
  });
}
