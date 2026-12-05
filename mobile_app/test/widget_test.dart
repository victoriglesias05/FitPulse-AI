// Ruta: mobile_app/test/widget_test.dart
// Ejecutar: flutter test
import 'package:fitpulse_app/features/auth/presentation/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('La pantalla de login valida el formulario y rellena la cuenta demo', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: LoginScreen())));

    await tester.tap(find.text('Entrar'));
    await tester.pump();
    expect(find.text('Introduce un email válido'), findsOneWidget);

    await tester.tap(find.text('María'));
    await tester.pump();
    expect(find.text('maria@fitpulse.dev'), findsOneWidget);
  });
}
