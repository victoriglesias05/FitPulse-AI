// Ruta: mobile_app/lib/features/nutrition/presentation/diary_screen.dart
//
// Pestaña «Nutrición»: saldo del día, comidas registradas y accesos al escáner.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/widgets/async_states.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../data/nutrition_repository.dart';
import '../domain/nutrition_models.dart';
import 'log_form.dart';
import 'scanner_screen.dart';

void refreshNutrition(WidgetRef ref) {
  ref.invalidate(todaySummaryProvider);
  ref.invalidate(todayLogsProvider);
  ref.invalidate(dashboardProvider);
}

class DiaryScreen extends ConsumerWidget {
  const DiaryScreen({super.key});

  Future<void> _addManual(BuildContext context, WidgetRef ref) async {
    final saved = await showLogSheet(
      context,
      onSave: (draft) => ref.read(nutritionRepositoryProvider).addLog(draft, DateTime.now()),
    );
    if (saved) refreshNutrition(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(todaySummaryProvider);
    final logs = ref.watch(todayLogsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Nutrición')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addManual(context, ref),
        icon: const Icon(Icons.edit_note),
        label: const Text('Añadir a mano'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => refreshNutrition(ref),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            summary.when(
              loading: () => const SizedBox(height: 140, child: LoadingView()),
              error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(todaySummaryProvider)),
              data: (s) => NutritionSummaryCard(summary: s),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _ScanButton(
                    icon: Icons.qr_code_scanner,
                    label: 'Escanear etiqueta',
                    onTap: () => _openScanner(context, ref, 'label'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _ScanButton(
                    icon: Icons.restaurant_menu,
                    label: 'Escanear carta',
                    onTap: () => _openScanner(context, ref, 'menu'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text('Comidas de hoy', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            logs.when(
              loading: () => const Padding(padding: EdgeInsets.all(24), child: LoadingView()),
              error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(todayLogsProvider)),
              data: (items) => items.isEmpty
                  ? const EmptyView(
                      icon: Icons.restaurant_outlined,
                      title: 'Aún no has registrado comidas hoy',
                      subtitle: 'Escanea una etiqueta o una carta, o añádela a mano.',
                    )
                  : Column(children: [for (final log in items) _LogTile(log: log)]),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openScanner(BuildContext context, WidgetRef ref, String type) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ScannerScreen(scanType: type)));
    refreshNutrition(ref);
  }
}

class NutritionSummaryCard extends StatelessWidget {
  const NutritionSummaryCard({super.key, required this.summary});

  final NutritionSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = summary.targets;
    final remaining = summary.kcalRemaining;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(kcal(summary.consumed.kcal), style: theme.textTheme.headlineSmall),
                if (t != null) Text('  de ${t.kcal} kcal', style: theme.textTheme.bodyMedium),
                const Spacer(),
                if (summary.hasEstimates) const EstimateBadge(label: 'Incluye estimaciones'),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: summary.progress.clamp(0, 1).toDouble(),
              minHeight: 10,
              borderRadius: BorderRadius.circular(8),
              color: summary.progress > 1 ? theme.colorScheme.error : null,
            ),
            const SizedBox(height: 8),
            if (remaining != null)
              Text(remaining >= 0 ? 'Te quedan $remaining kcal' : 'Te has pasado ${-remaining} kcal',
                  style: theme.textTheme.bodyMedium),
            if (t == null)
              Text('Completa tu perfil para calcular tus objetivos.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Row(
              children: [
                _Macro(label: 'Proteína', value: summary.consumed.proteinG, target: t?.proteinG),
                _Macro(label: 'Hidratos', value: summary.consumed.carbsG, target: t?.carbsG),
                _Macro(label: 'Grasa', value: summary.consumed.fatG, target: t?.fatG),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Macro extends StatelessWidget {
  const _Macro({required this.label, required this.value, this.target});

  final String label;
  final double value;
  final int? target;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          Text(target == null ? grams(value) : '${value.round()} / $target g', style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}

class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card.filled(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
          child: Column(
            children: [
              Icon(icon, size: 32, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(label, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogTile extends ConsumerWidget {
  const _LogTile({required this.log});

  final NutritionLog log;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = log.macros;
    return Dismissible(
      key: ValueKey(log.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Theme.of(context).colorScheme.errorContainer,
        child: const Icon(Icons.delete_outline),
      ),
      confirmDismiss: (_) async {
        try {
          await ref.read(nutritionRepositoryProvider).deleteLog(log.id);
          return true;
        } catch (e) {
          if (context.mounted) showError(context, e);
          return false;
        }
      },
      onDismissed: (_) => refreshNutrition(ref),
      child: Card.outlined(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text(log.foodName),
          subtitle: Text('${mealLabel(log.mealType)} · P ${m.proteinG.round()} · H ${m.carbsG.round()} · '
              'G ${m.fatG.round()}'),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(kcal(m.kcal), style: Theme.of(context).textTheme.titleSmall),
              if (log.isEstimate)
                Icon(Icons.auto_awesome, size: 14, color: Theme.of(context).colorScheme.tertiary),
            ],
          ),
        ),
      ),
    );
  }
}
