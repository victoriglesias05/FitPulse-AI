// Ruta: mobile_app/lib/features/training/data/training_repository.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/utils/formatters.dart';
import '../domain/training_models.dart';

class TrainingRepository {
  TrainingRepository(this._api);

  final ApiClient _api;

  Future<List<Equipment>> equipment() async {
    final rows = await _api.get<List<dynamic>>('/equipment');
    return rows.map((e) => Equipment.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Checkin> createCheckin(CheckinDraft draft) async =>
      Checkin.fromJson(await _api.post<Map<String, dynamic>>('/checkins', data: draft.toJson()));

  Future<Adjustment> adjust(DateTime date, {bool useAi = true}) async => Adjustment.fromJson(
        await _api.post<Map<String, dynamic>>('/sessions/${isoDate(date)}/adjust', data: {'use_ai': useAi}),
      );

  Future<List<WorkoutSession>> history({int days = 30}) async {
    final today = DateTime.now();
    final rows = await _api.get<List<dynamic>>('/sessions', query: {
      'from': isoDate(today.subtract(Duration(days: days))),
      'to': isoDate(today),
    });
    return rows.map((e) => WorkoutSession.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<WorkoutSession> complete(int sessionId, {required int durationMinutes, required int effort}) async {
    final now = DateTime.now().toUtc();
    return WorkoutSession.fromJson(await _api.patch<Map<String, dynamic>>('/sessions/$sessionId', data: {
      'status': 'completed',
      'started_at': now.subtract(Duration(minutes: durationMinutes)).toIso8601String(),
      'completed_at': now.toIso8601String(),
      'duration_minutes': durationMinutes,
      'perceived_effort': effort,
    }));
  }
}

final trainingRepositoryProvider =
    Provider<TrainingRepository>((ref) => TrainingRepository(ref.watch(apiClientProvider)));

final equipmentProvider = FutureProvider<List<Equipment>>((ref) => ref.watch(trainingRepositoryProvider).equipment());

final sessionHistoryProvider =
    FutureProvider<List<WorkoutSession>>((ref) => ref.watch(trainingRepositoryProvider).history());
