// Ruta: mobile_app/lib/features/training/domain/training_models.dart
//
// Entidades del entrenamiento. Reflejan los contratos de la API
// (docs/api/endpoints.md y session_plan.schema.json).
import '../../../core/utils/formatters.dart';

class PlannedExercise {
  const PlannedExercise({
    required this.exerciseId,
    required this.name,
    required this.sets,
    required this.repsMin,
    required this.repsMax,
    required this.restSeconds,
    this.targetRpe,
  });

  final int exerciseId;
  final String name;
  final int sets;
  final int repsMin;
  final int repsMax;
  final int restSeconds;
  final double? targetRpe;

  String get prescription {
    final reps = repsMin == repsMax ? '$repsMin' : '$repsMin-$repsMax';
    final rpe = targetRpe == null ? '' : ' · RPE ${targetRpe!.toStringAsFixed(targetRpe! % 1 == 0 ? 0 : 1)}';
    return '$sets × $reps · ${restSeconds}s descanso$rpe';
  }

  factory PlannedExercise.fromJson(Map<String, dynamic> j) => PlannedExercise(
        exerciseId: j['exercise_id'] as int,
        name: j['name'] as String,
        sets: j['sets'] as int,
        repsMin: j['reps_min'] as int,
        repsMax: j['reps_max'] as int,
        restSeconds: j['rest_seconds'] as int,
        targetRpe: asDoubleOrNull(j['target_rpe']),
      );
}

class SessionPlan {
  const SessionPlan({required this.sessionType, required this.durationMin, required this.exercises});

  final String sessionType;
  final int durationMin;
  final List<PlannedExercise> exercises;

  int get totalSets => exercises.fold(0, (sum, e) => sum + e.sets);

  String get typeLabel => switch (sessionType) {
        'normal' => 'Sesión normal',
        'reduced' => 'Sesión reducida',
        'deload' => 'Descarga',
        'mobility' => 'Movilidad',
        _ => sessionType,
      };

  PlannedExercise? byId(int id) {
    for (final e in exercises) {
      if (e.exerciseId == id) return e;
    }
    return null;
  }

  factory SessionPlan.fromJson(Map<String, dynamic> j) => SessionPlan(
        sessionType: j['session_type'] as String,
        durationMin: j['estimated_duration_min'] as int,
        exercises: (j['exercises'] as List<dynamic>)
            .map((e) => PlannedExercise.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class Adjustment {
  const Adjustment({
    required this.sessionId,
    required this.sessionDate,
    required this.riskLevel,
    required this.source,
    required this.rulesApplied,
    required this.original,
    required this.adjusted,
    required this.rationale,
    required this.warnings,
    this.aiModel,
  });

  final int sessionId;
  final String sessionDate;
  final String riskLevel;
  final String source; // rules | ai | fallback
  final List<String> rulesApplied;
  final SessionPlan original;
  final SessionPlan adjusted;
  final String rationale;
  final List<String> warnings;
  final String? aiModel;

  String get sourceLabel => switch (source) {
        'ai' => 'Propuesta de IA validada',
        'fallback' => 'Respaldo sin IA',
        _ => 'Reglas de seguridad',
      };

  factory Adjustment.fromJson(Map<String, dynamic> j) => Adjustment(
        sessionId: j['session_id'] as int,
        sessionDate: j['session_date'] as String,
        riskLevel: j['risk_level'] as String,
        source: j['source'] as String,
        rulesApplied: (j['rules_applied'] as List<dynamic>).cast<String>(),
        original: SessionPlan.fromJson(j['original'] as Map<String, dynamic>),
        adjusted: SessionPlan.fromJson(j['adjusted'] as Map<String, dynamic>),
        rationale: j['rationale'] as String,
        warnings: (j['warnings'] as List<dynamic>? ?? const []).cast<String>(),
        aiModel: j['ai_model'] as String?,
      );
}

class Checkin {
  const Checkin({
    required this.id,
    required this.date,
    required this.fatigue,
    required this.sleepHours,
    required this.sleepQuality,
    required this.availableMinutes,
    required this.equipmentCodes,
    required this.riskLevel,
  });

  final int id;
  final String date;
  final int fatigue;
  final double sleepHours;
  final int sleepQuality;
  final int availableMinutes;
  final List<String> equipmentCodes;
  final String riskLevel;

  factory Checkin.fromJson(Map<String, dynamic> j) => Checkin(
        id: j['id'] as int,
        date: j['checkin_date'] as String,
        fatigue: j['fatigue'] as int,
        sleepHours: asDouble(j['sleep_hours']),
        sleepQuality: j['sleep_quality'] as int,
        availableMinutes: j['available_minutes'] as int,
        equipmentCodes: (j['equipment_codes'] as List<dynamic>).cast<String>(),
        riskLevel: j['risk_level'] as String,
      );
}

class WorkoutSession {
  const WorkoutSession({required this.id, required this.date, required this.status, this.adjustment});

  final int id;
  final String date;
  final String status;
  final Adjustment? adjustment;

  factory WorkoutSession.fromJson(Map<String, dynamic> j) => WorkoutSession(
        id: j['id'] as int,
        date: j['session_date'] as String,
        status: j['status'] as String,
        adjustment:
            j['adjustment'] == null ? null : Adjustment.fromJson(j['adjustment'] as Map<String, dynamic>),
      );
}

class Equipment {
  const Equipment({required this.code, required this.name});

  final String code;
  final String name;

  factory Equipment.fromJson(Map<String, dynamic> j) =>
      Equipment(code: j['code'] as String, name: j['name'] as String);
}

class CheckinDraft {
  const CheckinDraft({
    required this.date,
    required this.fatigue,
    required this.sleepHours,
    required this.sleepQuality,
    required this.availableMinutes,
    required this.equipmentCodes,
  });

  final DateTime date;
  final int fatigue;
  final double sleepHours;
  final int sleepQuality;
  final int availableMinutes;
  final Set<String> equipmentCodes;

  Map<String, dynamic> toJson() => {
        'checkin_date': isoDate(date),
        'fatigue': fatigue,
        'sleep_hours': sleepHours,
        'sleep_quality': sleepQuality,
        'available_minutes': availableMinutes,
        'equipment_codes': equipmentCodes.toList()..sort(),
      };
}
