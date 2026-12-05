// Ruta: mobile_app/lib/features/programs/domain/program_models.dart
import '../../../core/utils/formatters.dart';

class ProgramSummary {
  const ProgramSummary({
    required this.slug,
    required this.name,
    required this.goal,
    required this.level,
    required this.equipmentProfile,
    required this.daysPerWeek,
    required this.durationWeeks,
    required this.summary,
    required this.exerciseCount,
    required this.feasible,
    required this.recommended,
    required this.reasons,
  });

  final String slug;
  final String name;
  final String goal;
  final String level;
  final String equipmentProfile;
  final int daysPerWeek;
  final int durationWeeks;
  final String summary;
  final int exerciseCount;
  final bool feasible;
  final bool recommended;
  final List<String> reasons;

  /// Varía la composición de la portada de forma estable para cada programa.
  int get artSeed => slug.codeUnits.fold(0, (a, b) => a + b);

  factory ProgramSummary.fromJson(Map<String, dynamic> j) => ProgramSummary(
        slug: j['slug'] as String,
        name: j['name'] as String,
        goal: j['goal'] as String,
        level: j['level'] as String,
        equipmentProfile: j['equipment_profile'] as String,
        daysPerWeek: j['days_per_week'] as int,
        durationWeeks: j['duration_weeks'] as int,
        summary: j['summary'] as String,
        exerciseCount: j['exercise_count'] as int,
        feasible: (j['feasible'] as bool?) ?? true,
        recommended: (j['recommended'] as bool?) ?? false,
        reasons: ((j['reasons'] as List<dynamic>?) ?? const []).cast<String>(),
      );
}

class ProgramExercise {
  const ProgramExercise({
    required this.exerciseId,
    required this.name,
    required this.muscleGroup,
    required this.sets,
    required this.repsMin,
    required this.repsMax,
    required this.restSeconds,
    this.targetRpe,
  });

  final int exerciseId;
  final String name;
  final String muscleGroup;
  final int sets;
  final int repsMin;
  final int repsMax;
  final int restSeconds;
  final double? targetRpe;

  String get prescription {
    final reps = repsMin == repsMax ? '$repsMin' : '$repsMin-$repsMax';
    return '$sets × $reps · ${restSeconds}s';
  }

  factory ProgramExercise.fromJson(Map<String, dynamic> j) => ProgramExercise(
        exerciseId: j['exercise_id'] as int,
        name: j['name'] as String,
        muscleGroup: j['muscle_group'] as String,
        sets: j['sets'] as int,
        repsMin: j['reps_min'] as int,
        repsMax: j['reps_max'] as int,
        restSeconds: j['rest_seconds'] as int,
        targetRpe: asDoubleOrNull(j['target_rpe']),
      );
}

class ProgramDay {
  const ProgramDay({required this.dayOfWeek, required this.dayName, required this.exercises});

  final int dayOfWeek;
  final String dayName;
  final List<ProgramExercise> exercises;

  int get totalSets => exercises.fold(0, (sum, e) => sum + e.sets);

  factory ProgramDay.fromJson(Map<String, dynamic> j) => ProgramDay(
        dayOfWeek: j['day_of_week'] as int,
        dayName: j['day_name'] as String,
        exercises: (j['exercises'] as List<dynamic>)
            .map((e) => ProgramExercise.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ProgramDetail {
  const ProgramDetail({required this.summary, required this.description, required this.days});

  final ProgramSummary summary;
  final String description;
  final List<ProgramDay> days;

  factory ProgramDetail.fromJson(Map<String, dynamic> j) => ProgramDetail(
        summary: ProgramSummary.fromJson(j),
        description: j['description'] as String,
        days: (j['days'] as List<dynamic>).map((d) => ProgramDay.fromJson(d as Map<String, dynamic>)).toList(),
      );
}

class ActiveRoutine {
  const ActiveRoutine({required this.id, required this.name, required this.trainingDays, this.programSlug});

  final int id;
  final String name;
  final List<int> trainingDays;
  final String? programSlug;

  factory ActiveRoutine.fromJson(Map<String, dynamic> j) => ActiveRoutine(
        id: j['id'] as int,
        name: j['name'] as String,
        trainingDays: (j['training_days'] as List<dynamic>).cast<int>(),
        programSlug: j['program_slug'] as String?,
      );
}

class ProgramFilters {
  const ProgramFilters({this.goal, this.equipment, this.days});

  final String? goal;
  final String? equipment;
  final int? days;

  bool get isEmpty => goal == null && equipment == null && days == null;

  Map<String, dynamic> toQuery() => {
        if (goal != null) 'goal': goal,
        if (equipment != null) 'equipment': equipment,
        if (days != null) 'days': days,
      };

  @override
  bool operator ==(Object other) =>
      other is ProgramFilters && other.goal == goal && other.equipment == equipment && other.days == days;

  @override
  int get hashCode => Object.hash(goal, equipment, days);
}
