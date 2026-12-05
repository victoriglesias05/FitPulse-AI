// Ruta: mobile_app/lib/features/programs/presentation/program_detail_screen.dart
//
// Detalle de un programa: portada, por qué se recomienda, semana tipo y ejercicios.
// Devuelve `true` al cerrarse si el usuario empezó el programa.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/labels.dart';
import '../../../core/widgets/async_states.dart';
import '../../../core/widgets/illustrations.dart';
import '../data/program_repository.dart';
import '../domain/program_models.dart';
import 'program_widgets.dart';

class ProgramDetailScreen extends ConsumerWidget {
  const ProgramDetailScreen({super.key, required this.slug, required this.preview});

  final String slug;

  /// Datos del listado: permiten pintar la cabecera mientras carga el detalle.
  final ProgramSummary preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(programDetailProvider(slug));
    final active = ref.watch(activeRoutineProvider).value;
    final isCurrent = active?.programSlug == slug;
    final theme = Theme.of(context);
    final p = preview;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 200,
            pinned: true,
            foregroundColor: Colors.white,
            backgroundColor: GoalStyle.of(p.goal).colors.last,
            flexibleSpace: FlexibleSpaceBar(
              title: Text(p.name, style: const TextStyle(color: Colors.white)),
              background: Hero(
                tag: 'program-$slug',
                child: GoalArt(
                  goal: p.goal,
                  secondaryIcon: equipmentIcon(p.equipmentProfile),
                  height: 260,
                  borderRadius: 0,
                  iconSize: 72,
                  seed: p.artSeed,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            sliver: SliverList.list(
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    InfoChip(icon: Icons.flag_outlined, text: label(programGoalLabels, p.goal)),
                    InfoChip(icon: Icons.calendar_today_outlined, text: '${p.daysPerWeek} días/sem'),
                    InfoChip(icon: Icons.timelapse, text: '${p.durationWeeks} semanas'),
                    InfoChip(icon: Icons.signal_cellular_alt, text: label(levelLabels, p.level)),
                    InfoChip(icon: equipmentIcon(p.equipmentProfile), text: label(placeLabels, p.equipmentProfile)),
                  ],
                ),
                if (p.reasons.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Card(
                    color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.recommended ? 'Por qué te lo recomendamos' : 'Encaje con tu perfil',
                              style: theme.textTheme.titleSmall),
                          const SizedBox(height: 6),
                          for (final r in p.reasons)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: InfoChip(icon: Icons.check_circle_outline, text: r),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                detail.when(
                  loading: () => const Padding(padding: EdgeInsets.all(32), child: LoadingView()),
                  error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(programDetailProvider(slug))),
                  data: (d) => _DetailBody(detail: d),
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: isCurrent
          ? FloatingActionButton.extended(
              onPressed: null,
              icon: const Icon(Icons.check),
              label: const Text('Es tu programa actual'),
            )
          : FloatingActionButton.extended(
              onPressed: p.feasible
                  ? () async {
                      final started = await startProgram(context, ref, p);
                      if (started && context.mounted) Navigator.of(context).pop(true);
                    }
                  : null,
              icon: Icon(p.feasible ? Icons.play_arrow : Icons.block),
              label: Text(p.feasible ? 'Empezar este programa' : 'No encaja con tu material'),
            ),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({required this.detail});

  final ProgramDetail detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trainingDays = {for (final d in detail.days) d.dayOfWeek};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(detail.description, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 20),
        Text('Tu semana', style: theme.textTheme.titleMedium),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 7; i++)
              _WeekDot(letter: weekdayShort[i], active: trainingDays.contains(i + 1)),
          ],
        ),
        const SizedBox(height: 20),
        for (final day in detail.days) _DayTile(day: day, goal: detail.summary.goal),
      ],
    );
  }
}

class _WeekDot extends StatelessWidget {
  const _WeekDot({required this.letter, required this.active});

  final String letter;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: 18,
      backgroundColor: active ? scheme.primary : scheme.surfaceContainerHighest,
      child: Text(letter,
          style: TextStyle(color: active ? scheme.onPrimary : scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({required this.day, required this.goal});

  final ProgramDay day;
  final String goal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        leading: IconBadge(icon: Icons.event, goal: goal, size: 36),
        title: Text('${weekdayLong[day.dayOfWeek - 1]} · ${day.dayName}'),
        subtitle: Text('${day.exercises.length} ejercicios · ${day.totalSets} series'),
        children: [
          for (final e in day.exercises)
            ListTile(
              dense: true,
              leading: Icon(muscleIcon(e.muscleGroup), color: theme.colorScheme.primary),
              title: Text(e.name),
              subtitle: Text(label(muscleLabels, e.muscleGroup)),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(e.prescription, style: theme.textTheme.bodySmall),
                  if (e.targetRpe != null) Text('RPE ${e.targetRpe!.toStringAsFixed(0)}', style: theme.textTheme.labelSmall),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
