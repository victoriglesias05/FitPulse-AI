// Ruta: mobile_app/lib/core/config/app_config.dart
//
// URL base de la API. Se puede fijar al compilar:
//   flutter run --dart-define=API_BASE_URL=http://192.168.1.50:8000
// Si no se indica, se elige según la plataforma:
//   - Emulador Android: 10.0.2.2 es el "localhost" del PC anfitrión.
//   - Web, Windows y simulador iOS: localhost.
import 'package:flutter/foundation.dart';

class AppConfig {
  const AppConfig._();

  static const String _fromEnvironment = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    final base = _fromEnvironment.isNotEmpty ? _fromEnvironment : _defaultHost();
    return '$base/api/v1';
  }

  static String _defaultHost() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000';
    }
    return 'http://localhost:8000';
  }

  static const Duration connectTimeout = Duration(seconds: 10);

  /// El ajuste con IA puede tardar: la API tiene 20 s por intento y 2 reintentos.
  static const Duration receiveTimeout = Duration(seconds: 75);
}
