// Ruta: mobile_app/lib/features/nutrition/presentation/scanner_screen.dart
//
// Escáner multimodal (RF-05): foto de etiqueta o carta → análisis → revisión →
// guardado en el diario. Si la IA falla, se ofrece la entrada manual.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/async_states.dart';
import '../../auth/data/auth_repository.dart';
import '../data/nutrition_repository.dart';
import '../domain/nutrition_models.dart';
import 'log_form.dart';

class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key, required this.scanType});

  final String scanType; // label | menu

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  final _picker = ImagePicker();
  Uint8List? _image;
  String _filename = 'foto.jpg';
  ScanResult? _result;
  bool _busy = false;

  bool get _isLabel => widget.scanType == 'label';

  Future<void> _pick(ImageSource source) async {
    try {
      // Se reduce en el dispositivo: menos datos, menos latencia (decisión de la Fase 1).
      final file = await _picker.pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 85);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      setState(() {
        _image = bytes;
        _filename = file.name;
        _result = null;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _analyze() async {
    final image = _image;
    if (image == null) return;
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(nutritionRepositoryProvider)
          .scan(bytes: image, filename: _filename, scanType: widget.scanType);
      setState(() => _result = result);
    } on ApiException catch (e) {
      if (e.code == 'AI_CONSENT_REQUIRED' && mounted) {
        await _askConsent();
      } else if (mounted) {
        showError(context, e);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askConsent() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.privacy_tip_outlined),
        title: const Text('Análisis de imágenes con IA'),
        content: const Text(
          'Para estimar los valores nutricionales, la foto se envía a un servicio de IA. '
          'Solo se guarda una huella (hash) de la imagen, nunca la imagen. '
          'Los resultados son estimaciones orientativas. Puedes retirar el permiso cuando quieras.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Ahora no')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Acepto')),
        ],
      ),
    );
    if (accepted != true) return;
    await ref.read(authRepositoryProvider).setAiConsent(true);
    ref.invalidate(meProvider);
    await _analyze();
  }

  Future<void> _save(LogDraft draft) async {
    await ref.read(nutritionRepositoryProvider).addLog(draft, DateTime.now());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Guardado en tu diario')));
    }
  }

  Future<void> _openForm({LogDraft? initial, bool estimate = true}) async {
    final saved = await showLogSheet(context, onSave: _save, initial: initial, isEstimate: estimate);
    if (saved && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(_isLabel ? 'Escanear etiqueta' : 'Escanear carta o plato')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: Card.outlined(
              child: _image == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_isLabel ? Icons.receipt_long : Icons.restaurant_menu,
                              size: 48, color: theme.colorScheme.outline),
                          const SizedBox(height: 8),
                          Text(_isLabel ? 'Haz una foto de la tabla nutricional' : 'Haz una foto de la carta o del plato'),
                        ],
                      ),
                    )
                  : Image.memory(_image!, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Cámara'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Galería'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _image == null || _busy ? null : _analyze,
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Analizar'),
          ),
          TextButton(
            onPressed: _busy ? null : () => _openForm(estimate: false),
            child: const Text('Prefiero introducirlo a mano'),
          ),
          const SizedBox(height: 8),
          if (_busy) const Padding(padding: EdgeInsets.all(24), child: LoadingView(message: 'Analizando la imagen…')),
          if (!_busy && _result != null) _buildResult(_result!),
        ],
      ),
    );
  }

  Widget _buildResult(ScanResult r) {
    if (!r.usable || !r.isValidInput) {
      return Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(r.statusMessage, style: Theme.of(context).textTheme.titleSmall),
              for (final w in r.warnings) Padding(padding: const EdgeInsets.only(top: 6), child: Text(w)),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => _openForm(estimate: false),
                child: const Text('Introducir los valores a mano'),
              ),
            ],
          ),
        ),
      );
    }
    return _isLabel ? _labelResult(r) : _menuResult(r);
  }

  Widget _header(ScanResult r) => Row(
        children: [
          const EstimateBadge(),
          const Spacer(),
          if (r.cached) const Chip(label: Text('Ya analizada'), visualDensity: VisualDensity.compact),
          if (r.confidence != null) Text('  Confianza ${(r.confidence! * 100).round()} %'),
        ],
      );

  Widget _labelResult(ScanResult r) {
    final per100 = r.per100g!;
    final serving = r.perServing;
    final size = r.servingSizeG;
    final defaultMacros = serving ?? per100;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(r),
            const SizedBox(height: 8),
            Text(r.productName ?? 'Producto', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _MacroTable(columns: {
              'Por 100 g': per100,
              if (serving != null) 'Por ración${size != null ? ' (${grams(size)})' : ''}': serving,
            }),
            for (final w in r.warnings) Padding(padding: const EdgeInsets.only(top: 6), child: Text('• $w')),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _openForm(
                initial: LogDraft(
                  mealType: mealForNow(),
                  foodName: r.productName ?? 'Producto escaneado',
                  quantityG: serving != null ? size : 100.0,
                  macros: defaultMacros,
                  scanId: r.scanId,
                ),
              ),
              child: const Text('Revisar y guardar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menuResult(ScanResult r) {
    final dishes = r.dishes;
    final recommendations = r.recommendations;
    final fits = r.fitsDailyBudget.toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(r),
        if (r.remainingKcal != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('Te quedan ${r.remainingKcal} kcal hoy. Calculado por la app, no por la IA.'),
          ),
        for (final w in r.warnings) Text('• $w', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        for (var i = 0; i < dishes.length; i++)
          Card.outlined(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(dishes[i].name),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${dishes[i].portion} · P ${dishes[i].macros.proteinG.round()} · '
                      'H ${dishes[i].macros.carbsG.round()} · G ${dishes[i].macros.fatG.round()}'),
                  if (recommendations[i] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Recomendado: ${recommendations[i]}',
                          style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                    ),
                ],
              ),
              isThreeLine: recommendations[i] != null,
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(kcal(dishes[i].macros.kcal)),
                  Text(fits.contains(i) ? 'Cabe' : 'Te pasas',
                      style: TextStyle(
                        fontSize: 12,
                        color: fits.contains(i) ? Colors.green.shade700 : Theme.of(context).colorScheme.error,
                      )),
                ],
              ),
              onTap: () => _openForm(
                initial: LogDraft(
                  mealType: mealForNow(),
                  foodName: dishes[i].name,
                  macros: dishes[i].macros,
                  scanId: r.scanId,
                ),
              ),
            ),
          ),
        Text('Toca un plato para registrarlo.', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

class _MacroTable extends StatelessWidget {
  const _MacroTable({required this.columns});

  final Map<String, Macros> columns;

  @override
  Widget build(BuildContext context) {
    TableRow row(String label, String Function(Macros) value) => TableRow(
          children: [
            Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(label)),
            for (final m in columns.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(value(m), textAlign: TextAlign.end),
              ),
          ],
        );
    return Table(
      columnWidths: const {0: FlexColumnWidth(1.2)},
      children: [
        TableRow(children: [
          const SizedBox(),
          for (final title in columns.keys)
            Text(title, textAlign: TextAlign.end, style: Theme.of(context).textTheme.labelMedium),
        ]),
        row('Energía', (m) => kcal(m.kcal)),
        row('Proteína', (m) => grams(m.proteinG)),
        row('Hidratos', (m) => grams(m.carbsG)),
        row('Grasa', (m) => grams(m.fatG)),
      ],
    );
  }
}
