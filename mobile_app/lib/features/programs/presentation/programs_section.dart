// Ruta: mobile_app/lib/features/programs/presentation/programs_section.dart
//
// Bloque de la pestaña Entreno: programa actual + carrusel de recomendados.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/labels.dart';
import '../../../core/widgets/illustrations.dart';
import '../data/program_repository.dart';
import '../domain/program_models.dart';
import 'program_detail_screen.dart';
import 'programs_screen.dart';

class ProgramsSection extends ConsumerWidget {
  const ProgramsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final active = ref.watch(activeRoutineProvider).value;
    final programs = ref.watch(programsProvider(const ProgramFilters())).value ?? const <ProgramSummary>[];
    final current = programs.where((p) => p.slug == active?.programSlug).firstOrNull;
    final suggestions = programs.where((p) => p.recommended && p.slug != current?.slug).toList();

    void openAll() =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProgramsScreen()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Tu programa', style: theme.textTheme.titleMedium),
            const Spacer(),
            TextButton(onPressed: openAll, child: const Text('Ver todos')),
          ],
        ),
        if (active == null)
          Card.outlined(
            child: ListTile(
              leading: const Icon(Icons.explore_outlined),
              title: const Text('Aún no sigues ningún programa'),
              subtitle: const Text('Elige uno adaptado a tu objetivo y material.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: openAll,
            ),
          )
        else
          _CurrentProgram(name: active.name, days: active.trainingDays, program: current),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(active == null ? 'Recomendados para ti' : 'También te encajan', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SizedBox(
            height: 170,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: suggestions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _MiniProgramCard(program: suggestions[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _CurrentProgram extends StatelessWidget {
  const _CurrentProgram({required this.name, required this.days, this.program});

  final String name;
  final List<int> days;
  final ProgramSummary? program;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = program;
    final today = DateTime.now().weekday;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: p == null
            ? null
            : () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => ProgramDetailScreen(slug: p.slug, preview: p))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: GoalArt(
                  goal: p?.goal ?? 'general',
                  height: 64,
                  iconSize: 30,
                  borderRadius: 14,
                  seed: p?.artSeed ?? 0,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (var d = 1; d <= 7; d++)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: _DayPill(
                              letter: weekdayShort[d - 1],
                              training: days.contains(d),
                              today: d == today,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (p != null) const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayPill extends StatelessWidget {
  const _DayPill({required this.letter, required this.training, required this.today});

  final String letter;
  final bool training;
  final bool today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: training ? scheme.primary : scheme.surfaceContainerHighest,
        border: today ? Border.all(color: scheme.tertiary, width: 2) : null,
      ),
      child: Text(
        letter,
        style: TextStyle(fontSize: 11, color: training ? scheme.onPrimary : scheme.onSurfaceVariant),
      ),
    );
  }
}

class _MiniProgramCard extends StatelessWidget {
  const _MiniProgramCard({required this.program});

  final ProgramSummary program;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 200,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => ProgramDetailScreen(slug: program.slug, preview: program)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GoalArt(
                goal: program.goal,
                secondaryIcon: equipmentIcon(program.equipmentProfile),
                height: 90,
                borderRadius: 0,
                iconSize: 38,
                seed: program.artSeed,
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(program.name, style: theme.textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text('${program.daysPerWeek} días · ${label(levelLabels, program.level)}',
                        style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
