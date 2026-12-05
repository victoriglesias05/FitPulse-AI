// Ruta: mobile_app/lib/features/profile/presentation/onboarding_screen.dart
//
// Asistente de bienvenida (bloque 1): 4 pasos de datos + un paso final con los
// objetivos calculados por el backend y el programa recomendado.
// También sirve para editar el perfil (editing: true).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/labels.dart';
import '../../../core/widgets/async_states.dart';
import '../../../core/widgets/illustrations.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/user.dart';
import '../../dashboard/data/dashboard_repository.dart';
import '../../nutrition/data/nutrition_repository.dart';
import '../../programs/data/program_repository.dart';
import '../../programs/domain/program_models.dart';
import '../../programs/presentation/program_widgets.dart';
import '../../programs/presentation/programs_screen.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.initial, this.initialConsent = false, this.editing = false});

  final ProfileDraft? initial;
  final bool initialConsent;
  final bool editing;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _dataSteps = 4;

  final _pages = PageController();
  late ProfileDraft _draft = widget.initial ?? ProfileDraft.initial();
  late bool _consent = widget.initialConsent;
  int _step = 0;
  bool _saving = false;
  Profile? _saved;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _update(ProfileDraft draft) => setState(() => _draft = draft);

  void _goTo(int step) {
    HapticFeedback.selectionClick();
    setState(() => _step = step);
    _pages.animateToPage(step, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
  }

  Future<void> _next() async {
    if (_step < _dataSteps - 1) return _goTo(_step + 1);
    setState(() => _saving = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      final profile = await repo.saveProfile(_draft);
      if (_consent != widget.initialConsent) await repo.setAiConsent(_consent);
      ref.invalidate(programsProvider); // las recomendaciones dependen del perfil nuevo
      if (!mounted) return;
      setState(() => _saved = profile);
      _goTo(_dataSteps);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Cierra el asistente: refresca los datos y vuelve a la app.
  void _finish() {
    ref.invalidate(meProvider);
    ref.invalidate(dashboardProvider);
    ref.invalidate(todaySummaryProvider);
    ref.invalidate(activeRoutineProvider);
    if (widget.editing && Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final onPlan = _step == _dataSteps;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editing ? 'Editar perfil' : 'Bienvenida'),
        leading: _step > 0 && !onPlan
            ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => _goTo(_step - 1))
            : null,
        automaticallyImplyLeading: widget.editing && _step == 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: LinearProgressIndicator(value: (_step + 1) / (_dataSteps + 1)),
        ),
      ),
      body: SafeArea(
        child: PageView(
          controller: _pages,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _StepAboutYou(draft: _draft, onChanged: _update),
            _StepActivity(draft: _draft, onChanged: _update),
            _StepGoal(draft: _draft, onChanged: _update),
            _StepTraining(
              draft: _draft,
              consent: _consent,
              onChanged: _update,
              onConsent: (v) => setState(() => _consent = v),
            ),
            if (_saved != null) _StepPlan(profile: _saved!, onFinish: _finish) else const SizedBox(),
          ],
        ),
      ),
      bottomNavigationBar: onPlan
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: FilledButton(
                  onPressed: _saving ? null : _next,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: _saving
                      ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(_step == _dataSteps - 1 ? 'Calcular mi plan' : 'Continuar'),
                ),
              ),
            ),
    );
  }
}

// --- Piezas comunes -------------------------------------------------------------------
class _StepScaffold extends StatelessWidget {
  const _StepScaffold({required this.title, required this.subtitle, required this.children});

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      children: [
        Text(title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 6),
        Text(subtitle, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 24),
        ...children,
      ],
    );
  }
}

class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
          color: selected ? scheme.primaryContainer.withValues(alpha: 0.4) : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 14)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Theme.of(context).textTheme.titleSmall),
                      if (subtitle != null) Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                Icon(selected ? Icons.check_circle : Icons.circle_outlined,
                    color: selected ? scheme.primary : scheme.outline),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ValueSlider extends StatelessWidget {
  const _ValueSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Text(label, style: theme.textTheme.titleSmall),
          const Spacer(),
          Text(format(value), style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary)),
        ]),
        Slider(value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: onChanged),
      ],
    );
  }
}

// --- Paso 1: datos físicos ---------------------------------------------------------
class _StepAboutYou extends StatelessWidget {
  const _StepAboutYou({required this.draft, required this.onChanged});

  final ProfileDraft draft;
  final ValueChanged<ProfileDraft> onChanged;

  Future<void> _pickDate(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: draft.birthDate,
      firstDate: DateTime(1930),
      lastDate: DateTime(now.year - 14, now.month, now.day),
      helpText: 'Fecha de nacimiento',
    );
    if (picked != null) onChanged(draft.copyWith(birthDate: picked));
  }

  @override
  Widget build(BuildContext context) {
    return _StepScaffold(
      title: 'Cuéntanos sobre ti',
      subtitle: 'Con estos datos calculamos tus calorías y macros. Puedes cambiarlos cuando quieras.',
      children: [
        Text('Sexo biológico', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'female', label: Text('Mujer'), icon: Icon(Icons.female)),
            ButtonSegment(value: 'male', label: Text('Hombre'), icon: Icon(Icons.male)),
          ],
          selected: {draft.sex},
          onSelectionChanged: (s) => onChanged(draft.copyWith(sex: s.first)),
        ),
        const SizedBox(height: 4),
        Text('Solo se usa en la fórmula de gasto energético (Mifflin-St Jeor).',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 20),
        Card.outlined(
          child: ListTile(
            leading: const Icon(Icons.cake_outlined),
            title: const Text('Fecha de nacimiento'),
            subtitle: Text('${draft.birthDate.day}/${draft.birthDate.month}/${draft.birthDate.year} · '
                '${draft.age} años'),
            trailing: const Icon(Icons.edit_calendar_outlined),
            onTap: () => _pickDate(context),
          ),
        ),
        const SizedBox(height: 20),
        _ValueSlider(
          label: 'Altura',
          value: draft.heightCm, min: 140, max: 210, divisions: 70,
          format: (v) => '${v.round()} cm',
          onChanged: (v) => onChanged(draft.copyWith(heightCm: v.roundToDouble())),
        ),
        _ValueSlider(
          label: 'Peso',
          value: draft.weightKg, min: 35, max: 180, divisions: 290,
          format: (v) => '${v.toStringAsFixed(1)} kg',
          onChanged: (v) => onChanged(draft.copyWith(weightKg: (v * 2).round() / 2)),
        ),
      ],
    );
  }
}

// --- Paso 2: actividad -------------------------------------------------------------
class _StepActivity extends StatelessWidget {
  const _StepActivity({required this.draft, required this.onChanged});

  final ProfileDraft draft;
  final ValueChanged<ProfileDraft> onChanged;

  static const _icons = {
    'sedentary': Icons.weekend_outlined,
    'light': Icons.directions_walk,
    'moderate': Icons.directions_bike,
    'active': Icons.directions_run,
    'very_active': Icons.sports_gymnastics,
  };

  @override
  Widget build(BuildContext context) {
    return _StepScaffold(
      title: '¿Cuánto te mueves?',
      subtitle: 'Incluye trabajo, desplazamientos y entrenos de una semana normal.',
      children: [
        for (final entry in activityLabels.entries)
          ChoiceCard(
            title: entry.value,
            subtitle: activityDescriptions[entry.key],
            leading: Icon(_icons[entry.key]),
            selected: draft.activityLevel == entry.key,
            onTap: () => onChanged(draft.copyWith(activityLevel: entry.key)),
          ),
      ],
    );
  }
}

// --- Paso 3: objetivo y nivel ----------------------------------------------------------
class _StepGoal extends StatelessWidget {
  const _StepGoal({required this.draft, required this.onChanged});

  final ProfileDraft draft;
  final ValueChanged<ProfileDraft> onChanged;

  @override
  Widget build(BuildContext context) {
    return _StepScaffold(
      title: '¿Cuál es tu objetivo?',
      subtitle: 'Define tus calorías diarias y los programas que te recomendamos.',
      children: [
        for (final entry in goalLabels.entries)
          ChoiceCard(
            title: entry.value,
            subtitle: goalDescriptions[entry.key],
            leading: SizedBox(
              width: 56,
              child: GoalArt(goal: entry.key, height: 56, iconSize: 28, borderRadius: 14),
            ),
            selected: draft.goal == entry.key,
            onTap: () => onChanged(draft.copyWith(goal: entry.key)),
          ),
        const SizedBox(height: 16),
        Text('Tu experiencia entrenando', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: [for (final e in levelLabels.entries) ButtonSegment(value: e.key, label: Text(e.value))],
          selected: {draft.experienceLevel},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onChanged(draft.copyWith(experienceLevel: s.first)),
        ),
      ],
    );
  }
}

// --- Paso 4: cómo entrenas y consentimiento ---------------------------------------------
class _StepTraining extends StatelessWidget {
  const _StepTraining({
    required this.draft,
    required this.consent,
    required this.onChanged,
    required this.onConsent,
  });

  final ProfileDraft draft;
  final bool consent;
  final ValueChanged<ProfileDraft> onChanged;
  final ValueChanged<bool> onConsent;

  @override
  Widget build(BuildContext context) {
    return _StepScaffold(
      title: '¿Dónde y cuánto entrenas?',
      subtitle: 'Así solo te proponemos programas que puedas hacer de verdad.',
      children: [
        for (final entry in placeLabels.entries)
          ChoiceCard(
            title: entry.value,
            subtitle: placeDescriptions[entry.key],
            leading: IconBadge(icon: equipmentIcon(entry.key), goal: 'general'),
            selected: draft.trainingPlace == entry.key,
            onTap: () => onChanged(draft.copyWith(trainingPlace: entry.key)),
          ),
        const SizedBox(height: 12),
        Text('Días por semana', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<int>(
          segments: [for (var d = 2; d <= 6; d++) ButtonSegment(value: d, label: Text('$d'))],
          selected: {draft.daysAvailable},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onChanged(draft.copyWith(daysAvailable: s.first)),
        ),
        const SizedBox(height: 20),
        Card.outlined(
          child: SwitchListTile(
            value: consent,
            onChanged: onConsent,
            secondary: const Icon(Icons.auto_awesome),
            title: const Text('Analizar fotos con IA'),
            subtitle: const Text('Para el escáner de etiquetas y cartas. Solo se guarda una huella de la imagen. '
                'Puedes cambiarlo en tu perfil.'),
          ),
        ),
      ],
    );
  }
}

// --- Paso final: tu plan ------------------------------------------------------------------
class _StepPlan extends ConsumerWidget {
  const _StepPlan({required this.profile, required this.onFinish});

  final Profile profile;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = profile.targets;
    final programs = ref.watch(programsProvider(const ProgramFilters()));
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        GoalArt(goal: profile.data.goal, height: 120, iconSize: 48),
        const SizedBox(height: 20),
        Text('Tu plan diario', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text('${label(goalLabels, profile.data.goal)} · calculado con tus datos',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _Target(value: '${t.kcal}', unit: 'kcal', big: true),
                _Target(value: '${t.proteinG} g', unit: 'proteína'),
                _Target(value: '${t.carbsG} g', unit: 'hidratos'),
                _Target(value: '${t.fatG} g', unit: 'grasa'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text('Programa recomendado', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        programs.when(
          loading: () => const Padding(padding: EdgeInsets.all(24), child: LoadingView()),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(programsProvider)),
          data: (items) {
            final best = items.where((p) => p.recommended).toList();
            if (best.isEmpty) return const Text('Explora el catálogo para elegir tu programa.');
            return ProgramCard(program: best.first, onStarted: onFinish);
          },
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.grid_view),
          label: const Text('Ver todos los programas'),
          onPressed: () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProgramsScreen()));
            onFinish();
          },
        ),
        TextButton(onPressed: onFinish, child: const Text('Ahora no, ir a la app')),
      ],
    );
  }
}

class _Target extends StatelessWidget {
  const _Target({required this.value, required this.unit, this.big = false});

  final String value;
  final String unit;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      flex: big ? 4 : 3,
      child: Column(
        children: [
          Text(value, style: big ? theme.textTheme.headlineSmall : theme.textTheme.titleMedium),
          Text(unit, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
