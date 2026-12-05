// Ruta: mobile_app/lib/features/programs/presentation/programs_screen.dart
//
// Catálogo de programas (bloque 2): filtros por objetivo, días y material;
// los recomendados por el backend aparecen primero con sus motivos.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/labels.dart';
import '../../../core/widgets/async_states.dart';
import '../../../core/widgets/illustrations.dart';
import '../data/program_repository.dart';
import '../domain/program_models.dart';
import 'program_widgets.dart';

class ProgramsScreen extends ConsumerStatefulWidget {
  const ProgramsScreen({super.key});

  @override
  ConsumerState<ProgramsScreen> createState() => _ProgramsScreenState();
}

class _ProgramsScreenState extends ConsumerState<ProgramsScreen> {
  ProgramFilters _filters = const ProgramFilters();

  @override
  Widget build(BuildContext context) {
    final programs = ref.watch(programsProvider(_filters));
    final currentSlug = ref.watch(activeRoutineProvider).value?.programSlug;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Programas')),
      body: Column(
        children: [
          _FilterBar(filters: _filters, onChanged: (f) => setState(() => _filters = f)),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(programsProvider(_filters)),
              child: AsyncValueView(
                value: programs,
                onRetry: () => ref.invalidate(programsProvider(_filters)),
                loadingMessage: 'Buscando programas…',
                data: (items) {
                  if (items.isEmpty) {
                    return EmptyView(
                      icon: Icons.search_off,
                      title: 'Ningún programa con esos filtros',
                      action: TextButton(
                        onPressed: () => setState(() => _filters = const ProgramFilters()),
                        child: const Text('Quitar filtros'),
                      ),
                    );
                  }
                  final recommended = items.where((p) => p.recommended).toList();
                  final others = items.where((p) => !p.recommended).toList();
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      if (recommended.isNotEmpty) ...[
                        Text('Para ti', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        for (final p in recommended) ProgramCard(program: p, isCurrent: p.slug == currentSlug),
                        const SizedBox(height: 8),
                      ],
                      if (others.isNotEmpty) ...[
                        Text(recommended.isEmpty ? 'Catálogo' : 'Más programas', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        for (final p in others) ProgramCard(program: p, isCurrent: p.slug == currentSlug),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.filters, required this.onChanged});

  final ProgramFilters filters;
  final ValueChanged<ProgramFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[
      for (final e in programGoalLabels.entries)
        FilterChip(
          label: Text(e.value),
          selected: filters.goal == e.key,
          onSelected: (on) => onChanged(
            ProgramFilters(goal: on ? e.key : null, equipment: filters.equipment, days: filters.days),
          ),
        ),
      const VerticalDivider(width: 8),
      for (final e in placeLabels.entries)
        FilterChip(
          avatar: Icon(equipmentIcon(e.key), size: 18),
          label: Text(e.value),
          selected: filters.equipment == e.key,
          onSelected: (on) => onChanged(
            ProgramFilters(goal: filters.goal, equipment: on ? e.key : null, days: filters.days),
          ),
        ),
      const VerticalDivider(width: 8),
      for (final d in [3, 4])
        FilterChip(
          label: Text('$d días'),
          selected: filters.days == d,
          onSelected: (on) => onChanged(
            ProgramFilters(goal: filters.goal, equipment: filters.equipment, days: on ? d : null),
          ),
        ),
    ];
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => chips[i],
      ),
    );
  }
}
