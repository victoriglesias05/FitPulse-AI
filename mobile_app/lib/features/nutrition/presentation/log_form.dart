// Ruta: mobile_app/lib/features/nutrition/presentation/log_form.dart
//
// Formulario reutilizable para confirmar o introducir una comida. Lo que viene
// del escáner llega prerrelleno y marcado como estimación; el usuario siempre
// puede corregirlo antes de guardar (RF-06).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/async_states.dart';
import '../domain/nutrition_models.dart';

class LogForm extends StatefulWidget {
  const LogForm({super.key, required this.onSave, this.initial, this.isEstimate = false});

  final LogDraft? initial;
  final bool isEstimate;
  final Future<void> Function(LogDraft draft) onSave;

  @override
  State<LogForm> createState() => _LogFormState();
}

class _LogFormState extends State<LogForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial?.foodName ?? '');
  late final _grams = TextEditingController(text: _fmt(widget.initial?.quantityG));
  late final _kcal = TextEditingController(text: _fmt(widget.initial?.macros.kcal));
  late final _protein = TextEditingController(text: _fmt(widget.initial?.macros.proteinG));
  late final _carbs = TextEditingController(text: _fmt(widget.initial?.macros.carbsG));
  late final _fat = TextEditingController(text: _fmt(widget.initial?.macros.fatG));
  late String _meal = widget.initial?.mealType ?? mealForNow();
  bool _busy = false;

  static String _fmt(double? v) => v == null ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

  @override
  void dispose() {
    for (final c in [_name, _grams, _kcal, _protein, _carbs, _fat]) {
      c.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.')) ?? 0;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await widget.onSave(LogDraft(
        mealType: _meal,
        foodName: _name.text.trim(),
        quantityG: _grams.text.trim().isEmpty ? null : _num(_grams),
        macros: Macros(kcal: _num(_kcal), proteinG: _num(_protein), carbsG: _num(_carbs), fatG: _num(_fat)),
        scanId: widget.initial?.scanId,
      ));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _range(String? v, double max) {
    final n = double.tryParse((v ?? '').replaceAll(',', '.'));
    if (n == null) return 'Número';
    if (n < 0 || n > max) return '0-${max.round()}';
    return null;
  }

  Widget _numberField(TextEditingController c, String label, double max, {bool optional = false}) {
    return Expanded(
      child: TextFormField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        decoration: InputDecoration(labelText: label, isDense: true),
        validator: (v) => optional && (v == null || v.isEmpty) ? null : _range(v, max),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.isEstimate) ...[
            const Align(alignment: Alignment.centerLeft, child: EstimateBadge()),
            const SizedBox(height: 4),
            Text('Revisa y corrige los valores antes de guardarlos.',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
          ],
          SegmentedButton<String>(
            segments: [
              for (final e in mealTypes.entries) ButtonSegment(value: e.key, label: Text(e.value)),
            ],
            selected: {_meal},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _meal = s.first),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Alimento o plato'),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Escribe qué has comido' : null,
          ),
          const SizedBox(height: 12),
          Row(children: [
            _numberField(_grams, 'Cantidad (g)', 5000, optional: true),
            const SizedBox(width: 8),
            _numberField(_kcal, 'kcal', 5000),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            _numberField(_protein, 'Proteína (g)', 500),
            const SizedBox(width: 8),
            _numberField(_carbs, 'Hidratos (g)', 500),
            const SizedBox(width: 8),
            _numberField(_fat, 'Grasa (g)', 500),
          ]),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Guardar en el diario'),
          ),
        ],
      ),
    );
  }
}

/// Abre el formulario en una hoja inferior. Devuelve true si se guardó.
Future<bool> showLogSheet(
  BuildContext context, {
  required Future<void> Function(LogDraft) onSave,
  LogDraft? initial,
  bool isEstimate = false,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(sheetContext).viewInsets.bottom),
      child: SingleChildScrollView(
        child: LogForm(
          initial: initial,
          isEstimate: isEstimate,
          onSave: (draft) async {
            await onSave(draft);
            if (sheetContext.mounted) Navigator.pop(sheetContext, true);
          },
        ),
      ),
    ),
  );
  return saved ?? false;
}
