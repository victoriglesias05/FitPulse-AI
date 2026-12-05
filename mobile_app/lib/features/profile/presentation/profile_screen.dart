// Ruta: mobile_app/lib/features/profile/presentation/profile_screen.dart
//
// Perfil (bloque 1): datos, objetivos calculados, programa actual, consentimiento
// de IA, cierre de sesión y borrado de cuenta (RGPD).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/labels.dart';
import '../../../core/widgets/async_states.dart';
import '../../../core/widgets/illustrations.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/user.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../programs/data/program_repository.dart';
import '../../programs/presentation/programs_screen.dart';
import 'onboarding_screen.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mi perfil')),
      body: AsyncValueView(
        value: me,
        onRetry: () => ref.invalidate(meProvider),
        data: (m) => _ProfileBody(me: m),
      ),
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const _ProfileBody({required this.me});

  final Me me;

  Future<void> _edit(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => OnboardingScreen(initial: me.profile?.data, initialConsent: me.aiConsent, editing: true),
        ),
      );

  Future<void> _toggleConsent(BuildContext context, WidgetRef ref, bool value) async {
    try {
      await ref.read(authRepositoryProvider).setAiConsent(value);
      ref.invalidate(meProvider);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: const Text('¿Borrar tu cuenta?'),
        content: const Text('Se eliminarán tu perfil, rutinas, sesiones, comidas y escaneos. '
            'Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Borrar definitivamente'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    // Se obtiene todo antes de cerrar la pantalla: después `ref` ya no es usable.
    final auth = ref.read(authControllerProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await auth.deleteAccount();
    } catch (e) {
      if (context.mounted) showError(context, e);
      return;
    }
    messenger.showSnackBar(const SnackBar(content: Text('Cuenta eliminada.')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profile = me.profile;
    final active = ref.watch(activeRoutineProvider).value;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            CircleAvatar(radius: 30, child: Text(me.initials, style: theme.textTheme.headlineSmall)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(me.displayName, style: theme.textTheme.titleLarge),
                  Text(me.email, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (profile == null)
          EmptyView(
            icon: Icons.person_outline,
            title: 'Aún no has completado tu perfil',
            action: FilledButton(onPressed: () => _edit(context), child: const Text('Completar ahora')),
          )
        else ...[
          GoalArt(goal: profile.data.goal, height: 90, iconSize: 40),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label(goalLabels, profile.data.goal), style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('${profile.targets.kcal} kcal · P ${profile.targets.proteinG} g · '
                      'C ${profile.targets.carbsG} g · G ${profile.targets.fatG} g'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Card.outlined(
            child: Column(
              children: [
                _Row(Icons.cake_outlined, 'Edad', '${profile.data.age} años'),
                _Row(Icons.height, 'Altura', '${profile.data.heightCm.round()} cm'),
                _Row(Icons.monitor_weight_outlined, 'Peso', '${profile.data.weightKg.toStringAsFixed(1)} kg'),
                _Row(Icons.directions_walk, 'Actividad', label(activityLabels, profile.data.activityLevel)),
                _Row(Icons.signal_cellular_alt, 'Nivel', label(levelLabels, profile.data.experienceLevel)),
                _Row(equipmentIcon(profile.data.trainingPlace), 'Entrenas en',
                    label(placeLabels, profile.data.trainingPlace)),
                _Row(Icons.calendar_today_outlined, 'Días/semana', '${profile.data.daysAvailable}'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Editar datos y objetivo'),
            onPressed: () => _edit(context),
          ),
        ],
        const SizedBox(height: 16),
        Card.outlined(
          child: ListTile(
            leading: const Icon(Icons.event_note),
            title: const Text('Programa actual'),
            subtitle: Text(active?.name ?? 'Sin rutina activa'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const ProgramsScreen())),
          ),
        ),
        const SizedBox(height: 8),
        Card.outlined(
          child: SwitchListTile(
            secondary: const Icon(Icons.auto_awesome),
            title: const Text('Análisis de fotos con IA'),
            subtitle: const Text('Necesario para el escáner. Puedes retirarlo cuando quieras.'),
            value: me.aiConsent,
            onChanged: (v) => _toggleConsent(context, ref, v),
          ),
        ),
        const SizedBox(height: 16),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Cerrar sesión'),
          onTap: () {
            final auth = ref.read(authControllerProvider.notifier);
            Navigator.of(context).popUntil((r) => r.isFirst);
            auth.logout();
          },
        ),
        ListTile(
          leading: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
          title: Text('Borrar mi cuenta', style: TextStyle(color: theme.colorScheme.error)),
          onTap: () => _deleteAccount(context, ref),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.title, this.value);

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        leading: Icon(icon),
        title: Text(title),
        trailing: Text(value, style: Theme.of(context).textTheme.titleSmall),
      );
}
