// Ruta: mobile_app/lib/core/widgets/illustrations.dart
//
// Estilo de ilustración propio de FitPulse, dibujado en código: degradado por
// objetivo + formas orgánicas + pictograma (Material Icons, licencia Apache 2.0).
// Sin imágenes de terceros: no hay riesgo de copyright y todo es coherente.
import 'dart:math' as math;

import 'package:flutter/material.dart';

class GoalStyle {
  const GoalStyle(this.colors, this.icon);

  final List<Color> colors;
  final IconData icon;

  static GoalStyle of(String goal) => switch (goal) {
        'fat_loss' || 'deficit' => const GoalStyle([Color(0xFFFF8A3D), Color(0xFFE5484D)], Icons.local_fire_department),
        'hypertrophy' || 'surplus' => const GoalStyle([Color(0xFF5B6CF9), Color(0xFF2E3DB8)], Icons.fitness_center),
        'definition' || 'maintenance' => const GoalStyle([Color(0xFF14B8A6), Color(0xFF0E7490)], Icons.bolt),
        'strength' => const GoalStyle([Color(0xFF9B5DE5), Color(0xFF5B21B6)], Icons.military_tech),
        _ => const GoalStyle([Color(0xFF4CAF50), Color(0xFF1B7F5A)], Icons.self_improvement),
      };
}

IconData equipmentIcon(String profile) => switch (profile) {
      'gym' => Icons.fitness_center,
      'home' => Icons.home_outlined,
      _ => Icons.accessibility_new,
    };

IconData muscleIcon(String group) => switch (group) {
      'chest' || 'shoulders' || 'arms' => Icons.sports_martial_arts,
      'back' => Icons.rowing,
      'legs' || 'glutes' => Icons.directions_run,
      'core' => Icons.self_improvement,
      _ => Icons.accessibility_new,
    };

/// Portada ilustrada (programas, objetivos del asistente, cabeceras).
class GoalArt extends StatelessWidget {
  const GoalArt({
    super.key,
    required this.goal,
    this.secondaryIcon,
    this.height = 140,
    this.borderRadius = 16,
    this.iconSize = 56,
    this.seed = 0,
  });

  final String goal;
  final IconData? secondaryIcon;
  final double height;
  final double borderRadius;
  final double iconSize;

  /// Varía la composición de formas entre portadas del mismo objetivo.
  final int seed;

  @override
  Widget build(BuildContext context) {
    final style = GoalStyle.of(goal);
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: style.colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: CustomPaint(
            painter: _ShapesPainter(seed),
            child: Stack(
              children: [
                Center(child: Icon(style.icon, size: iconSize, color: Colors.white)),
                if (secondaryIcon != null)
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(secondaryIcon, size: 18, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShapesPainter extends CustomPainter {
  const _ShapesPainter(this.seed);

  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..color = Colors.white.withValues(alpha: 0.12);
    final lighter = Paint()..color = Colors.white.withValues(alpha: 0.07);
    final shift = (seed % 5) / 10;

    canvas.drawCircle(Offset(size.width * (0.12 + shift), size.height * 0.2), size.height * 0.45, lighter);
    canvas.drawCircle(Offset(size.width * (0.88 - shift), size.height * 0.95), size.height * 0.55, light);
    canvas.drawCircle(Offset(size.width * 0.75, size.height * 0.1), size.height * 0.18, light);

    // Onda inferior: sugiere movimiento y ritmo.
    final wave = Path()..moveTo(0, size.height * 0.78);
    for (double x = 0; x <= size.width; x += 4) {
      wave.lineTo(x, size.height * 0.78 + math.sin(x / size.width * math.pi * 2 + seed) * size.height * 0.06);
    }
    wave
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(wave, lighter);
  }

  @override
  bool shouldRepaint(covariant _ShapesPainter oldDelegate) => oldDelegate.seed != seed;
}

/// Pictograma pequeño para listas (ejercicios, grupos musculares).
class IconBadge extends StatelessWidget {
  const IconBadge({super.key, required this.icon, required this.goal, this.size = 40});

  final IconData icon;
  final String goal;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = GoalStyle.of(goal).colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: Colors.white, size: size * 0.55),
    );
  }
}
