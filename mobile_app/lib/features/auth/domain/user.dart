// Ruta: mobile_app/lib/features/auth/domain/user.dart
import '../../../core/utils/formatters.dart';

class Targets {
  const Targets({required this.kcal, required this.proteinG, required this.carbsG, required this.fatG});

  final int kcal;
  final int proteinG;
  final int carbsG;
  final int fatG;

  factory Targets.fromJson(Map<String, dynamic> j) => Targets(
        kcal: j['kcal'] as int,
        proteinG: j['protein_g'] as int,
        carbsG: j['carbs_g'] as int,
        fatG: j['fat_g'] as int,
      );
}

/// Datos que el usuario introduce en el asistente o al editar el perfil.
class ProfileDraft {
  const ProfileDraft({
    required this.birthDate,
    required this.sex,
    required this.heightCm,
    required this.weightKg,
    required this.activityLevel,
    required this.goal,
    required this.experienceLevel,
    required this.trainingPlace,
    required this.daysAvailable,
  });

  final DateTime birthDate;
  final String sex;
  final double heightCm;
  final double weightKg;
  final String activityLevel;
  final String goal;
  final String experienceLevel;
  final String trainingPlace;
  final int daysAvailable;

  /// Valores iniciales razonables para un perfil nuevo.
  factory ProfileDraft.initial() => ProfileDraft(
        birthDate: DateTime(DateTime.now().year - 25, 1, 1),
        sex: 'female',
        heightCm: 168,
        weightKg: 65,
        activityLevel: 'moderate',
        goal: 'maintenance',
        experienceLevel: 'beginner',
        trainingPlace: 'gym',
        daysAvailable: 3,
      );

  ProfileDraft copyWith({
    DateTime? birthDate,
    String? sex,
    double? heightCm,
    double? weightKg,
    String? activityLevel,
    String? goal,
    String? experienceLevel,
    String? trainingPlace,
    int? daysAvailable,
  }) =>
      ProfileDraft(
        birthDate: birthDate ?? this.birthDate,
        sex: sex ?? this.sex,
        heightCm: heightCm ?? this.heightCm,
        weightKg: weightKg ?? this.weightKg,
        activityLevel: activityLevel ?? this.activityLevel,
        goal: goal ?? this.goal,
        experienceLevel: experienceLevel ?? this.experienceLevel,
        trainingPlace: trainingPlace ?? this.trainingPlace,
        daysAvailable: daysAvailable ?? this.daysAvailable,
      );

  int get age {
    final now = DateTime.now();
    final hadBirthday =
        now.month > birthDate.month || (now.month == birthDate.month && now.day >= birthDate.day);
    return now.year - birthDate.year - (hadBirthday ? 0 : 1);
  }

  // Los objetivos de kcal y macros NO se envían: los calcula siempre el backend.
  Map<String, dynamic> toJson() => {
        'birth_date': isoDate(birthDate),
        'sex': sex,
        'height_cm': double.parse(heightCm.toStringAsFixed(1)),
        'weight_kg': double.parse(weightKg.toStringAsFixed(1)),
        'activity_level': activityLevel,
        'goal': goal,
        'experience_level': experienceLevel,
        'training_place': trainingPlace,
        'days_available': daysAvailable,
      };
}

class Profile {
  const Profile({required this.data, required this.targets});

  final ProfileDraft data;
  final Targets targets;

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        data: ProfileDraft(
          birthDate: DateTime.parse(j['birth_date'] as String),
          sex: j['sex'] as String,
          heightCm: asDouble(j['height_cm']),
          weightKg: asDouble(j['weight_kg']),
          activityLevel: j['activity_level'] as String,
          goal: j['goal'] as String,
          experienceLevel: j['experience_level'] as String,
          trainingPlace: (j['training_place'] as String?) ?? 'gym',
          daysAvailable: (j['days_available'] as int?) ?? 3,
        ),
        targets: Targets.fromJson(j['targets'] as Map<String, dynamic>),
      );
}

class Me {
  const Me({required this.id, required this.email, required this.role, required this.aiConsent, this.profile});

  final int id;
  final String email;
  final String role;
  final bool aiConsent;
  final Profile? profile;

  String get displayName {
    final name = email.split('@').first;
    return name.isEmpty ? email : '${name[0].toUpperCase()}${name.substring(1)}';
  }

  String get initials => displayName.isEmpty ? '?' : displayName[0];

  factory Me.fromJson(Map<String, dynamic> j) => Me(
        id: j['id'] as int,
        email: j['email'] as String,
        role: j['role'] as String,
        aiConsent: j['ai_consent_at'] != null,
        profile: j['profile'] == null ? null : Profile.fromJson(j['profile'] as Map<String, dynamic>),
      );
}
