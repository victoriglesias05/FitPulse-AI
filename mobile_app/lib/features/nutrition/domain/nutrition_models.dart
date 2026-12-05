// Ruta: mobile_app/lib/features/nutrition/domain/nutrition_models.dart
import '../../../core/utils/formatters.dart';
import '../../auth/domain/user.dart';

class Macros {
  const Macros({required this.kcal, required this.proteinG, required this.carbsG, required this.fatG});

  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;

  Macros scaled(double factor) =>
      Macros(kcal: kcal * factor, proteinG: proteinG * factor, carbsG: carbsG * factor, fatG: fatG * factor);

  factory Macros.fromJson(Map<String, dynamic> j) => Macros(
        kcal: asDouble(j['kcal']),
        proteinG: asDouble(j['protein_g']),
        carbsG: asDouble(j['carbs_g']),
        fatG: asDouble(j['fat_g']),
      );
}

class NutritionSummary {
  const NutritionSummary({
    required this.consumed,
    required this.entries,
    required this.hasEstimates,
    this.targets,
    this.kcalRemaining,
  });

  final Macros consumed;
  final int entries;
  final bool hasEstimates;
  final Targets? targets;
  final int? kcalRemaining;

  double get progress =>
      targets == null || targets!.kcal == 0 ? 0 : (consumed.kcal / targets!.kcal).clamp(0, 1.5).toDouble();

  factory NutritionSummary.fromJson(Map<String, dynamic> j) => NutritionSummary(
        consumed: Macros.fromJson(j),
        entries: j['entries'] as int,
        hasEstimates: j['has_estimates'] as bool,
        targets: j['targets'] == null ? null : Targets.fromJson(j['targets'] as Map<String, dynamic>),
        kcalRemaining: j['kcal_remaining'] as int?,
      );
}

class NutritionLog {
  const NutritionLog({
    required this.id,
    required this.mealType,
    required this.source,
    required this.foodName,
    required this.macros,
    required this.isEstimate,
    this.quantityG,
  });

  final int id;
  final String mealType;
  final String source;
  final String foodName;
  final Macros macros;
  final bool isEstimate;
  final double? quantityG;

  factory NutritionLog.fromJson(Map<String, dynamic> j) => NutritionLog(
        id: j['id'] as int,
        mealType: j['meal_type'] as String,
        source: j['source'] as String,
        foodName: j['food_name'] as String,
        macros: Macros.fromJson(j),
        isEstimate: j['is_estimate'] as bool,
        quantityG: asDoubleOrNull(j['quantity_g']),
      );
}

const mealTypes = {'breakfast': 'Desayuno', 'lunch': 'Comida', 'dinner': 'Cena', 'snack': 'Snack'};

String mealLabel(String key) => mealTypes[key] ?? key;

/// Comida sugerida según la hora (para preseleccionar en los formularios).
String mealForNow([DateTime? now]) {
  final h = (now ?? DateTime.now()).hour;
  if (h < 11) return 'breakfast';
  if (h < 16) return 'lunch';
  if (h < 19) return 'snack';
  return 'dinner';
}

class LogDraft {
  const LogDraft({
    required this.mealType,
    required this.foodName,
    required this.macros,
    this.quantityG,
    this.scanId,
  });

  final String mealType;
  final String foodName;
  final Macros macros;
  final double? quantityG;
  final int? scanId;

  Map<String, dynamic> toJson(DateTime date) => {
        'log_date': isoDate(date),
        'meal_type': mealType,
        'food_name': foodName,
        if (quantityG != null) 'quantity_g': double.parse(quantityG!.toStringAsFixed(1)),
        'kcal': double.parse(macros.kcal.toStringAsFixed(1)),
        'protein_g': double.parse(macros.proteinG.toStringAsFixed(1)),
        'carbs_g': double.parse(macros.carbsG.toStringAsFixed(1)),
        'fat_g': double.parse(macros.fatG.toStringAsFixed(1)),
        if (scanId != null) 'scan_id': scanId,
      };
}

// --- Escáner -------------------------------------------------------------------------
class MenuDish {
  const MenuDish({required this.name, required this.portion, required this.macros, required this.confidence});

  final String name;
  final String portion;
  final Macros macros;
  final double confidence;
}

class ScanResult {
  const ScanResult({
    required this.scanId,
    required this.scanType,
    required this.status,
    required this.result,
    required this.fitsDailyBudget,
    required this.warnings,
    required this.cached,
    this.confidence,
    this.remainingKcal,
  });

  final int scanId;
  final String scanType; // label | menu
  final String status;
  final Map<String, dynamic>? result;
  final double? confidence;
  final List<int> fitsDailyBudget;
  final int? remainingKcal;
  final List<String> warnings;
  final bool cached;

  bool get usable => result != null && (status == 'succeeded' || status == 'low_confidence');
  bool get isValidInput => result?['is_valid_input'] == true;

  String get statusMessage => switch (status) {
        'succeeded' => 'Análisis completado',
        'low_confidence' => 'La IA no está segura: revisa los valores o repite la foto',
        'validation_failed' => 'La respuesta de la IA no superó las comprobaciones',
        'timeout' => 'La IA ha tardado demasiado',
        'ai_error' => 'El servicio de IA no está disponible',
        _ => status,
      };

  // Etiqueta
  String? get productName => result?['product_name'] as String?;
  double? get servingSizeG => asDoubleOrNull(result?['serving_size_g']);
  Macros? get per100g =>
      result?['per_100g'] == null ? null : Macros.fromJson(result!['per_100g'] as Map<String, dynamic>);
  Macros? get perServing =>
      result?['per_serving'] == null ? null : Macros.fromJson(result!['per_serving'] as Map<String, dynamic>);

  // Carta / menú
  List<MenuDish> get dishes => ((result?['dishes'] as List<dynamic>?) ?? const [])
      .map((d) => d as Map<String, dynamic>)
      .map((d) => MenuDish(
            name: d['name'] as String,
            portion: d['portion_description'] as String,
            macros: Macros.fromJson(d['estimated'] as Map<String, dynamic>),
            confidence: asDouble(d['confidence']),
          ))
      .toList();

  Map<int, String> get recommendations => {
        for (final r in (result?['recommendations'] as List<dynamic>?) ?? const <dynamic>[])
          ((r as Map<String, dynamic>)['dish_index'] as int): r['reason'] as String,
      };

  factory ScanResult.fromJson(Map<String, dynamic> j) => ScanResult(
        scanId: j['scan_id'] as int,
        scanType: j['scan_type'] as String,
        status: j['status'] as String,
        result: j['result'] as Map<String, dynamic>?,
        confidence: asDoubleOrNull(j['confidence']),
        fitsDailyBudget: (j['fits_daily_budget'] as List<dynamic>).cast<int>(),
        remainingKcal: j['remaining_kcal'] as int?,
        warnings: (j['validation_warnings'] as List<dynamic>).cast<String>(),
        cached: j['cached'] as bool,
      );
}
