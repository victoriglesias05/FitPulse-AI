// Ruta: mobile_app/lib/features/programs/data/program_repository.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../domain/program_models.dart';

class ProgramRepository {
  ProgramRepository(this._api);

  final ApiClient _api;

  Future<List<ProgramSummary>> list([ProgramFilters filters = const ProgramFilters()]) async {
    final rows = await _api.get<List<dynamic>>('/programs', query: filters.toQuery());
    return rows.map((e) => ProgramSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<ProgramDetail> detail(String slug) async =>
      ProgramDetail.fromJson(await _api.get<Map<String, dynamic>>('/programs/$slug'));

  Future<ActiveRoutine> start(String slug) async =>
      ActiveRoutine.fromJson(await _api.post<Map<String, dynamic>>('/programs/$slug/start'));

  Future<ActiveRoutine?> activeRoutine() async {
    final rows = await _api.get<List<dynamic>>('/routines');
    for (final r in rows.cast<Map<String, dynamic>>()) {
      if (r['is_active'] == true) return ActiveRoutine.fromJson(r);
    }
    return null;
  }
}

final programRepositoryProvider =
    Provider<ProgramRepository>((ref) => ProgramRepository(ref.watch(apiClientProvider)));

final programsProvider = FutureProvider.family<List<ProgramSummary>, ProgramFilters>(
  (ref, filters) => ref.watch(programRepositoryProvider).list(filters),
);

final programDetailProvider = FutureProvider.family<ProgramDetail, String>(
  (ref, slug) => ref.watch(programRepositoryProvider).detail(slug),
);

final activeRoutineProvider =
    FutureProvider<ActiveRoutine?>((ref) => ref.watch(programRepositoryProvider).activeRoutine());
