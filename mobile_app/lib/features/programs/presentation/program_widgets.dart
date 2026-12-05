// Ruta: mobile_app/lib/features/programs/presentation/program_widgets.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/labels.dart';
import '../../../core/widgets/async_states.dart';
import '../../../core/widgets/illustrations.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../training/data/training_repository.dart';
import '../data/program_repository.dart';
import '../domain/program_models.dart';
import 'program_detail_screen.dart';

/// Etiqueta compacta con icono (días, semanas, nivel…).
class InfoChip extends StatelessWidget {
  const InfoChip({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(text, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// Tarjeta de programa con portada ilustrada. Abre el detalle al pulsar.
class ProgramCard extends StatelessWidget {
  const ProgramCard({super.key, required this.program, this.onStarted, this.isCurrent = false});

  final ProgramSummary program;
  final VoidCallback? onStarted;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = program;
    return Opacity(
      opacity: p.feasible ? 1 : 0.55,
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: const EdgeInsets.only(bottom: 14),
        child: InkWell(
          onTap: () async {
            final started = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => ProgramDetailScreen(slug: p.slug, preview: p)),
            );
            if (started == true) onStarted?.call();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  Hero(
                    tag: 'program-${p.slug}',
                    child: GoalArt(
                      goal: p.goal,
                      secondaryIcon: equipmentIcon(p.equipmentProfile),
                      height: 110,
                      borderRadius: 0,
                      seed: p.artSeed,
                    ),
                  ),
                  if (isCurrent || p.recommended)
                    Positioned(
                      left: 12,
                      top: 12,
                      child: _Ribbon(
                        text: isCurrent ? 'Tu programa' : 'Recomendado',
                        icon: isCurrent ? Icons.check : Icons.star,
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(p.summary, style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      children: [
                        InfoChip(icon: Icons.flag_outlined, text: label(programGoalLabels, p.goal)),
                        InfoChip(icon: Icons.calendar_today_outlined, text: '${p.daysPerWeek} días/sem'),
                        InfoChip(icon: Icons.timelapse, text: '${p.durationWeeks} semanas'),
                        InfoChip(icon: Icons.signal_cellular_alt, text: label(levelLabels, p.level)),
                      ],
                    ),
                    if (!p.feasible) ...[
                      const SizedBox(height: 8),
                      InfoChip(
                        icon: Icons.block,
                        text: 'Necesita: ${label(placeDescriptions, p.equipmentProfile).toLowerCase()}',
                      ),
                    ] else if (p.recommended && p.reasons.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final r in p.reasons.take(2))
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: InfoChip(icon: Icons.check_circle_outline, text: r),
                        ),
                    ],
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

class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.black87),
          const SizedBox(width: 4),
          Text(text, style: const TextStyle(color: Colors.black87, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Lógica común de «Empezar este programa»: confirma, llama a la API y refresca.
Future<bool> startProgram(BuildContext context, WidgetRef ref, ProgramSummary program) async {
  ActiveRoutine? current;
  try {
    current = await ref.read(activeRoutineProvider.future);
  } catch (_) {
    current = null; // si falla la consulta, se confirma sin el aviso de sustitución
  }
  if (!context.mounted) return false;
  // Nombre de la rutina que se sustituiría (null si no hay otra activa).
  final replacedName = current != null && current.programSlug != program.slug ? current.name : null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Empezar «${program.name}»'),
      content: Text(replacedName != null
          ? 'Sustituirá a tu rutina activa «$replacedName». Tu historial de sesiones se conserva.'
          : 'Se creará tu rutina con ${program.daysPerWeek} días por semana.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Empezar')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    await ref.read(programRepositoryProvider).start(program.slug);
    ref
      ..invalidate(activeRoutineProvider)
      ..invalidate(sessionHistoryProvider)
      ..invalidate(dashboardProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('¡Listo! «${program.name}» es tu nueva rutina.')),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}
