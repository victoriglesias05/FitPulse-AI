// Ruta: mobile_app/lib/core/theme/app_theme.dart
import 'package:flutter/material.dart';

class AppTheme {
  const AppTheme._();

  static const Color seed = Color(0xFF00897B); // verde azulado: salud sin ser clínico

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      visualDensity: VisualDensity.standard,
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      cardTheme: const CardThemeData(margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias),
      appBarTheme: AppBarTheme(backgroundColor: scheme.surface, scrolledUnderElevation: 1),
    );
  }
}

/// Colores semánticos del nivel de riesgo (siempre acompañados de texto).
class RiskColors {
  const RiskColors._();

  static Color of(String risk, ColorScheme scheme) => switch (risk) {
        'low' => Colors.green.shade600,
        'moderate' => Colors.amber.shade700,
        'high' => Colors.deepOrange.shade600,
        'blocked' => scheme.error,
        _ => scheme.outline,
      };

  static String label(String risk) => switch (risk) {
        'low' => 'Riesgo bajo',
        'moderate' => 'Riesgo moderado',
        'high' => 'Riesgo alto',
        'blocked' => 'Bloqueo de seguridad',
        _ => risk,
      };
}
