// Ruta: mobile_app/lib/features/dashboard/data/dashboard_repository.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../nutrition/domain/nutrition_models.dart';
import '../../training/domain/training_models.dart';

class Dashboard {
  const Dashboard({required this.nutrition, required this.lastScans, this.checkin, this.session});

  final Checkin? checkin;
  final WorkoutSession? session;
  final NutritionSummary nutrition;
  final List<ScanResult> lastScans;

  factory Dashboard.fromJson(Map<String, dynamic> j) => Dashboard(
        checkin: j['checkin'] == null ? null : Checkin.fromJson(j['checkin'] as Map<String, dynamic>),
        session: j['session'] == null ? null : WorkoutSession.fromJson(j['session'] as Map<String, dynamic>),
        nutrition: NutritionSummary.fromJson(j['nutrition'] as Map<String, dynamic>),
        lastScans: (j['last_scans'] as List<dynamic>)
            .map((e) => ScanResult.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

final dashboardProvider = FutureProvider<Dashboard>((ref) async {
  final json = await ref.watch(apiClientProvider).get<Map<String, dynamic>>('/dashboard/today');
  return Dashboard.fromJson(json);
});
