// Ruta: mobile_app/lib/features/nutrition/data/nutrition_repository.dart
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../core/utils/formatters.dart';
import '../domain/nutrition_models.dart';

class NutritionRepository {
  NutritionRepository(this._api);

  final ApiClient _api;

  Future<NutritionSummary> summary(DateTime day) async => NutritionSummary.fromJson(
        await _api.get<Map<String, dynamic>>('/nutrition/summary', query: {'day': isoDate(day)}),
      );

  Future<List<NutritionLog>> logs(DateTime day) async {
    final rows = await _api.get<List<dynamic>>('/nutrition/logs', query: {'day': isoDate(day)});
    return rows.map((e) => NutritionLog.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<NutritionLog> addLog(LogDraft draft, DateTime day) async =>
      NutritionLog.fromJson(await _api.post<Map<String, dynamic>>('/nutrition/logs', data: draft.toJson(day)));

  Future<void> deleteLog(int id) => _api.delete('/nutrition/logs/$id');

  /// Envía la imagen como multipart. El tipo real lo comprueba el servidor (firma binaria).
  Future<ScanResult> scan({required Uint8List bytes, required String filename, required String scanType}) async {
    final form = FormData.fromMap({
      'scan_type': scanType,
      'image': MultipartFile.fromBytes(bytes, filename: filename),
    });
    return ScanResult.fromJson(await _api.post<Map<String, dynamic>>('/scans', data: form));
  }
}

final nutritionRepositoryProvider =
    Provider<NutritionRepository>((ref) => NutritionRepository(ref.watch(apiClientProvider)));

final todaySummaryProvider =
    FutureProvider<NutritionSummary>((ref) => ref.watch(nutritionRepositoryProvider).summary(DateTime.now()));

final todayLogsProvider =
    FutureProvider<List<NutritionLog>>((ref) => ref.watch(nutritionRepositoryProvider).logs(DateTime.now()));
