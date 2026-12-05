// Ruta: mobile_app/lib/features/training/presentation/training_screen.dart
//
// Pestaña «Entreno»: check-in del día → ajuste → comparativa, más el historial.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/async_states.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../programs/data/program_repository.dart';
import '../../programs/presentation/programs_section.dart';
import '../data/training_repository.dart';
import '../domain/training_models.dart';
import 'adjustment_screen.dart';

class TrainingScreen extends ConsumerWidget {
  const TrainingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(dashboardProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Entreno')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(dashboardProvider);
          ref.invalidate(sessionHistoryProvider);
          ref.invalidate(activeRoutineProvider);
          ref.invalidate(programsProvider);
        },
        child: AsyncValueView(
          value: dashboard,
          onRetry: () => ref.invalidate(dashboardProvider),
          data: (d) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (d.checkin == null)
                const CheckinForm()
              else
                _TodayCard(checkin: d.checkin!, session: d.session),
              const SizedBox(height: 24),
              const ProgramsSection(),
              const SizedBox(height: 24),
              Text('Últimas sesiones', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              const _History(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lanza el ajuste y abre la comparativa. Gestiona el caso de día sin entreno.
Future<void> runAdjustment(BuildContext context, WidgetRef ref, {bool useAi = true}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: SizedBox(height: 120, child: LoadingView(message: 'Adaptando tu sesión…')),
    ),
  );
  // Se refresca el panel al final (también si falla): el check-in ya está guardado.
  void refresh() {
    ref.invalidate(dashboardProvider);
    ref.invalidate(sessionHistoryProvider);
  }

  try {
    final adjustment = await ref.read(trainingRepositoryProvider).adjust(DateTime.now(), useAi: useAi);
    navigator.pop();
    refresh();
    await navigator.push(MaterialPageRoute<void>(builder: (_) => AdjustmentScreen(adjustment: adjustment)));
  } catch (e) {
    navigator.pop();
    refresh();
    final message = e is ApiException ? e.message : 'No se pudo adaptar la sesión.';
    messenger.showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }
}

class _TodayCard extends ConsumerWidget {
  const _TodayCard({required this.checkin, this.session});

  final Checkin checkin;
  final WorkoutSession? session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final adjustment = session?.adjustment;
    final completed = session?.status == 'completed';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Check-in de hoy', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(label: Text('Fatiga ${checkin.fatigue}/10')),
                Chip(label: Text('${checkin.sleepHours.toStringAsFixed(1)} h de sueño')),
                Chip(label: Text('${checkin.availableMinutes} min')),
                Chip(
                  avatar: Icon(Icons.circle, size: 12, color: RiskColors.of(checkin.riskLevel, scheme)),
                  label: Text(RiskColors.label(checkin.riskLevel)),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (completed)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.emoji_events_outlined),
                title: Text('Sesión completada. ¡Buen trabajo!'),
              )
            else if (adjustment != null) ...[
              FilledButton.icon(
                icon: const Icon(Icons.fitness_center),
                label: const Text('Ver mi sesión adaptada'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => AdjustmentScreen(adjustment: adjustment)),
                ),
              ),
              TextButton(
                onPressed: () => runAdjustment(context, ref, useAi: false),
                child: const Text('Recalcular solo con reglas (sin IA)'),
              ),
            ] else
              FilledButton.icon(
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Adaptar la sesión de hoy'),
                onPressed: () => runAdjustment(context, ref),
              ),
          ],
        ),
      ),
    );
  }
}

class CheckinForm extends ConsumerStatefulWidget {
  const CheckinForm({super.key});

  @override
  ConsumerState<CheckinForm> createState() => _CheckinFormState();
}

class _CheckinFormState extends ConsumerState<CheckinForm> {
  double _fatigue = 5;
  double _sleep = 7;
  double _quality = 3;
  double _minutes = 60;
  Set<String>? _equipment; // null hasta cargar el catálogo: por defecto, todo marcado
  bool _busy = false;

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      await ref.read(trainingRepositoryProvider).createCheckin(CheckinDraft(
            date: DateTime.now(),
            fatigue: _fatigue.round(),
            sleepHours: double.parse(_sleep.toStringAsFixed(1)),
            sleepQuality: _quality.round(),
            availableMinutes: _minutes.round(),
            equipmentCodes: _equipment ?? {},
          ));
      // runAdjustment refresca el panel al terminar; hacerlo antes desmontaría este formulario.
      if (mounted) await runAdjustment(context, ref);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final equipment = ref.watch(equipmentProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('¿Cómo llegas hoy?', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('Ajustamos tu sesión a tu fatiga, tu sueño y el tiempo que tienes.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            _LabeledSlider(
              label: 'Fatiga',
              valueLabel: '${_fatigue.round()}/10',
              hint: _fatigue >= 9 ? 'Con fatiga 9 o más la sesión será de movilidad' : null,
              value: _fatigue, min: 1, max: 10, divisions: 9,
              onChanged: (v) => setState(() => _fatigue = v),
            ),
            _LabeledSlider(
              label: 'Horas de sueño',
              valueLabel: '${_sleep.toStringAsFixed(1)} h',
              value: _sleep, min: 0, max: 12, divisions: 24,
              onChanged: (v) => setState(() => _sleep = v),
            ),
            _LabeledSlider(
              label: 'Calidad del sueño',
              valueLabel: '${_quality.round()}/5',
              value: _quality, min: 1, max: 5, divisions: 4,
              onChanged: (v) => setState(() => _quality = v),
            ),
            _LabeledSlider(
              label: 'Tiempo disponible',
              valueLabel: '${_minutes.round()} min',
              value: _minutes, min: 10, max: 180, divisions: 34,
              onChanged: (v) => setState(() => _minutes = v),
            ),
            const SizedBox(height: 8),
            Text('Material disponible', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            equipment.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text('No se pudo cargar el material: $e'),
              data: (items) {
                final selected = _equipment ??= items.map((e) => e.code).toSet();
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in items)
                      FilterChip(
                        label: Text(item.name),
                        selected: selected.contains(item.code),
                        onSelected: (on) => setState(() => on ? selected.add(item.code) : selected.remove(item.code)),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Guardar y adaptar mi sesión'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.hint,
  });

  final String label;
  final String valueLabel;
  final String? hint;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [Text(label), const Spacer(), Text(valueLabel, style: theme.textTheme.titleSmall)]),
        Slider(value: value, min: min, max: max, divisions: divisions, label: valueLabel, onChanged: onChanged),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(hint!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
          ),
      ],
    );
  }
}

class _History extends ConsumerWidget {
  const _History();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(sessionHistoryProvider);
    final scheme = Theme.of(context).colorScheme;
    return history.when(
      loading: () => const Padding(padding: EdgeInsets.all(24), child: LoadingView()),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(sessionHistoryProvider)),
      data: (sessions) {
        if (sessions.isEmpty) {
          return const EmptyView(icon: Icons.history, title: 'Aún no hay sesiones registradas');
        }
        return Column(
          children: [
            for (final s in sessions)
              Card.outlined(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    s.status == 'completed' ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: s.adjustment == null ? null : RiskColors.of(s.adjustment!.riskLevel, scheme),
                  ),
                  title: Text(s.adjustment?.adjusted.typeLabel ?? 'Sesión'),
                  subtitle: Text('${s.date} · ${s.adjustment?.sourceLabel ?? s.status}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: s.adjustment == null
                      ? null
                      : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => AdjustmentScreen(adjustment: s.adjustment!)),
                          ),
                ),
              ),
          ],
        );
      },
    );
  }
}
