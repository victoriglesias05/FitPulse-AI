// Ruta: mobile_app/lib/main.dart
//
// Ejecutar (con la API arrancada: `uvicorn app.main:app --reload` en backend/):
//   flutter run -d chrome          # web, vista de móvil con F12 → modo dispositivo
//   flutter run -d emulator-5554   # emulador Android (usa 10.0.2.2 automáticamente)
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: FitPulseApp()));
}
