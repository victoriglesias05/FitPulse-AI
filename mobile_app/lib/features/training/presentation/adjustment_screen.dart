// Ruta: mobile_app/lib/features/training/presentation/adjustment_screen.dart
//
// Comparativa plan original → plan ajustado (RF-04, RF-08): el usuario ve qué
// cambió, por qué y quién lo decidió (reglas, IA validada o respaldo).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/async_states.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../data/training_repository.dart';
import '../domain/training_models.dart';

class AdjustmentScreen extends ConsumerWidget {
  const AdjustmentScreen({super.key, required this.adjustment});

  final Adjustment adjustment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = adjustment;
    return Scaffold(
      appBar: AppBar(title: const Text('Sesión de hoy')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _DecisionCard(adjustment: a),
          const SizedBox(height: 16),
          Row(
            children: [
              Text(a.adjusted.typeLabel, style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Text('${a.adjusted.totalSets} series · ~${a.adjusted.durationMin} min'),
            ],
          ),
          const SizedBox(height: 8),
          for (final e in a.adjusted.exercises) _ExerciseTile(exercise: e, original: a.original),
          const SizedBox(height: 8),
          Card.outlined(
            child: ExpansionTile(
              title: const Text('Plan original de tu rutina'),
              subtitle: Text('${a.original.totalSets} series · ~${a.original.durationMin} min'),
              children: [
                for (final e in a.original.exercises)
                  ListTile(dense: true, title: Text(e.name), subtitle: Text(e.prescription)),
              ],
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Marcar como completada'),
            onPressed: () => _complete(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _complete(BuildContext context, WidgetRef ref) async {
    final result = await showDialog<(int, int)>(
      context: context,
      builder: (_) => _CompleteDialog(defaultMinutes: adjustment.adjusted.durationMin),
    );
    if (result == null || !context.mounted) return;
    try {
      await ref.read(trainingRepositoryProvider).complete(adjustment.sessionId,
          durationMinutes: result.$1, effort: result.$2);
      ref.invalidate(dashboardProvider);
      ref.invalidate(sessionHistoryProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('¡Sesión registrada!')));
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

class _DecisionCard extends StatelessWidget {
  const _DecisionCard({required this.adjustment});

  final Adjustment adjustment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = RiskColors.of(adjustment.riskLevel, scheme);
    final icon = switch (adjustment.source) {
      'ai' => Icons.auto_awesome,
      'fallback' => Icons.shield_outlined,
      _ => Icons.rule,
    };
    return Card(
      color: color.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.circle, size: 12, color: color),
                const SizedBox(width: 8),
                Text(RiskColors.label(adjustment.riskLevel),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color)),
                const Spacer(),
                Chip(
                  avatar: Icon(icon, size: 16),
                  label: Text(adjustment.sourceLabel),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(adjustment.rationale),
            for (final w in adjustment.warnings)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, size: 18),
                    const SizedBox(width: 6),
                    Expanded(child: Text(w)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ExerciseTile extends StatelessWidget {
  const _ExerciseTile({required this.exercise, required this.original});

  final PlannedExercise exercise;
  final SessionPlan original;

  @override
  Widget build(BuildContext context) {
    final before = original.byId(exercise.exerciseId);
    final scheme = Theme.of(context).colorScheme;
    final String? change;
    if (before == null) {
      change = 'Nuevo';
    } else if (before.sets != exercise.sets) {
      change = '${before.sets} → ${exercise.sets} series';
    } else {
      change = null;
    }
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(exercise.name),
        subtitle: Text(exercise.prescription),
        trailing: change == null
            ? null
            : Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(change, style: TextStyle(color: scheme.onSecondaryContainer, fontSize: 12)),
              ),
      ),
    );
  }
}

class _CompleteDialog extends StatefulWidget {
  const _CompleteDialog({required this.defaultMinutes});

  final int defaultMinutes;

  @override
  State<_CompleteDialog> createState() => _CompleteDialogState();
}

class _CompleteDialogState extends State<_CompleteDialog> {
  late double _minutes = widget.defaultMinutes.clamp(5, 180).toDouble();
  double _effort = 7;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('¿Cómo ha ido?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Duración: ${_minutes.round()} min'),
          Slider(value: _minutes, min: 5, max: 180, divisions: 35, onChanged: (v) => setState(() => _minutes = v)),
          Text('Esfuerzo percibido: ${_effort.round()}/10'),
          Slider(value: _effort, min: 1, max: 10, divisions: 9, onChanged: (v) => setState(() => _effort = v)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () => Navigator.pop(context, (_minutes.round(), _effort.round())),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
