// Ruta: mobile_app/lib/features/dashboard/presentation/dashboard_screen.dart
//
// Pestaña «Hoy» (RF-07): estado del día en un vistazo y accesos directos.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/async_states.dart';
import '../../auth/data/auth_repository.dart';
import '../../nutrition/presentation/diary_screen.dart';
import '../../profile/presentation/profile_screen.dart';
import '../../training/presentation/adjustment_screen.dart';
import '../data/dashboard_repository.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key, required this.onGoToTab});

  /// Cambia de pestaña en la barra inferior (1 = Entreno, 2 = Nutrición).
  final ValueChanged<int> onGoToTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(dashboardProvider);
    final me = ref.watch(meProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(me.when(data: (m) => 'Hola, ${m.displayName}', loading: () => 'Hoy', error: (_, _) => 'Hoy')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              tooltip: 'Mi perfil',
              icon: CircleAvatar(
                radius: 16,
                child: Text(me.value?.initials ?? '?'),
              ),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen())),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(dashboardProvider);
          ref.invalidate(meProvider);
        },
        child: AsyncValueView(
          value: dashboard,
          onRetry: () => ref.invalidate(dashboardProvider),
          loadingMessage: 'Cargando tu día…',
          data: (d) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(longDate(DateTime.now()), style: theme.textTheme.titleMedium),
              const SizedBox(height: 16),
              _TrainingCard(dashboard: d, onGoToTraining: () => onGoToTab(1)),
              const SizedBox(height: 16),
              InkWell(onTap: () => onGoToTab(2), child: NutritionSummaryCard(summary: d.nutrition)),
              if (d.lastScans.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('Últimos escaneos', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final s in d.lastScans)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(s.scanType == 'label' ? Icons.receipt_long : Icons.restaurant_menu),
                    title: Text(s.scanType == 'label' ? (s.productName ?? 'Etiqueta') : 'Carta o plato'),
                    subtitle: Text(s.statusMessage),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TrainingCard extends StatelessWidget {
  const _TrainingCard({required this.dashboard, required this.onGoToTraining});

  final Dashboard dashboard;
  final VoidCallback onGoToTraining;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final checkin = dashboard.checkin;
    final adjustment = dashboard.session?.adjustment;
    final completed = dashboard.session?.status == 'completed';

    final String title;
    final String subtitle;
    final IconData icon;
    if (checkin == null) {
      title = 'Haz tu check-in';
      subtitle = 'Cuéntanos cómo llegas y adaptamos la sesión de hoy.';
      icon = Icons.how_to_reg_outlined;
    } else if (completed) {
      title = 'Sesión completada';
      subtitle = adjustment?.adjusted.typeLabel ?? '¡Buen trabajo!';
      icon = Icons.emoji_events_outlined;
    } else if (adjustment != null) {
      title = adjustment.adjusted.typeLabel;
      subtitle = '${adjustment.adjusted.exercises.length} ejercicios · ~${adjustment.adjusted.durationMin} min · '
          '${adjustment.sourceLabel}';
      icon = Icons.fitness_center;
    } else {
      title = 'Check-in hecho';
      subtitle = 'Adapta la sesión cuando quieras entrenar.';
      icon = Icons.fitness_center;
    }

    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: CircleAvatar(
          backgroundColor: checkin == null
              ? theme.colorScheme.primaryContainer
              : RiskColors.of(checkin.riskLevel, theme.colorScheme).withValues(alpha: 0.2),
          child: Icon(icon),
        ),
        title: Text(title, style: theme.textTheme.titleMedium),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(subtitle),
            if (checkin != null)
              Text('${RiskColors.label(checkin.riskLevel)} · fatiga ${checkin.fatigue}/10',
                  style: theme.textTheme.bodySmall),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: adjustment != null && !completed
            ? () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => AdjustmentScreen(adjustment: adjustment)),
                )
            : onGoToTraining,
      ),
    );
  }
}
