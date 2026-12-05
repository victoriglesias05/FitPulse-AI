// Ruta: mobile_app/test/models_test.dart
// Ejecutar: flutter test
//
// Comprueba que los modelos leen exactamente el JSON que devuelve la API.
import 'package:dio/dio.dart';
import 'package:fitpulse_app/core/network/api_exception.dart';
import 'package:fitpulse_app/core/utils/formatters.dart';
import 'package:fitpulse_app/features/nutrition/domain/nutrition_models.dart';
import 'package:fitpulse_app/features/training/domain/training_models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> plan(String type, List<int> sets) => {
      'session_type': type,
      'estimated_duration_min': 30,
      'exercises': [
        for (var i = 0; i < sets.length; i++)
          {
            'exercise_id': i + 1,
            'name': 'Ejercicio ${i + 1}',
            'sets': sets[i],
            'reps_min': 8,
            'reps_max': 12,
            'rest_seconds': 90,
            'target_rpe': i == 0 ? 8.0 : null,
          },
      ],
    };

void main() {
  test('Adjustment lee la respuesta de /sessions/{fecha}/adjust', () {
    final a = Adjustment.fromJson({
      'session_id': 7,
      'session_date': '2030-01-14',
      'risk_level': 'moderate',
      'source': 'ai',
      'rules_applied': ['R3_MODERATE_CAP_RPE_8'],
      'original': plan('normal', [4, 4, 3]),
      'adjusted': plan('reduced', [3, 3, 2]),
      'rationale': 'Fatiga moderada: una serie menos.',
      'warnings': <String>[],
      'ai_model': 'mock-multimodal-v1',
      'is_estimate': false,
    });
    expect(a.original.totalSets, 11);
    expect(a.adjusted.totalSets, 8);
    expect(a.sourceLabel, 'Propuesta de IA validada');
    expect(a.adjusted.exercises.first.prescription, '3 × 8-12 · 90s descanso · RPE 8');
  });

  test('ScanResult de carta: platos, recomendaciones y saldo', () {
    final r = ScanResult.fromJson({
      'scan_id': 3,
      'scan_type': 'menu',
      'status': 'succeeded',
      'is_estimate': true,
      'confidence': 0.78,
      'fits_daily_budget': [1, 0],
      'remaining_kcal': 900,
      'validation_warnings': <String>[],
      'cached': false,
      'result': {
        'schema_version': '1.0',
        'is_valid_input': true,
        'confidence': 0.78,
        'dishes': [
          {'name': 'Ensalada', 'portion_description': 'plato', 'confidence': 0.7,
           'estimated': {'kcal': 520, 'protein_g': 38, 'carbs_g': 22, 'fat_g': 31}},
          {'name': 'Lubina', 'portion_description': 'plato', 'confidence': 0.75,
           'estimated': {'kcal': 430, 'protein_g': 42, 'carbs_g': 18, 'fat_g': 20}},
        ],
        'recommendations': [
          {'dish_index': 1, 'reason': 'Alta en proteína'},
        ],
        'warnings': <String>[],
      },
    });
    expect(r.usable, isTrue);
    expect(r.dishes, hasLength(2));
    expect(r.dishes[1].macros.kcal, 430);
    expect(r.recommendations[1], 'Alta en proteína');
    expect(r.fitsDailyBudget, [1, 0]);
  });

  test('Un escaneo fallido no es utilizable', () {
    final r = ScanResult.fromJson({
      'scan_id': 4, 'scan_type': 'label', 'status': 'timeout', 'result': null, 'confidence': null,
      'fits_daily_budget': <int>[], 'remaining_kcal': null, 'validation_warnings': ['Introduce los valores a mano.'],
      'cached': false,
    });
    expect(r.usable, isFalse);
    expect(r.statusMessage, contains('tardado'));
  });

  test('LogDraft envía el JSON que espera POST /nutrition/logs', () {
    final json = const LogDraft(
      mealType: 'snack',
      foodName: 'Barrita',
      quantityG: 45,
      macros: Macros(kcal: 171.04, proteinG: 14.9, carbsG: 15.8, fatG: 5.4),
      scanId: 3,
    ).toJson(DateTime(2026, 11, 30));
    expect(json['log_date'], '2026-11-30');
    expect(json['kcal'], 171.0);
    expect(json['scan_id'], 3);
  });

  test('ApiException entiende el formato de error de la API', () {
    final e = ApiException.fromDio(DioException(
      requestOptions: RequestOptions(path: '/scans'),
      response: Response(
        requestOptions: RequestOptions(path: '/scans'),
        statusCode: 403,
        data: {'error': {'code': 'AI_CONSENT_REQUIRED', 'message': 'Acepta primero', 'details': <dynamic>[],
                         'request_id': 'ab12cd34'}},
      ),
    ));
    expect(e.code, 'AI_CONSENT_REQUIRED');
    expect(e.statusCode, 403);
    expect(e.requestId, 'ab12cd34');
  });

  test('Sin conexión se muestra un mensaje claro', () {
    final e = ApiException.fromDio(DioException(
      requestOptions: RequestOptions(path: '/health'),
      type: DioExceptionType.connectionError,
    ));
    expect(e.isNetwork, isTrue);
  });

  test('Formato de fechas', () {
    expect(isoDate(DateTime(2030, 1, 7)), '2030-01-07');
    expect(longDate(DateTime(2026, 11, 30)), 'lunes, 30 de noviembre');
    expect(mealForNow(DateTime(2026, 1, 1, 9)), 'breakfast');
  });
}
