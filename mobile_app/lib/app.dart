// Ruta: mobile_app/lib/app.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'core/widgets/async_states.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/auth/presentation/auth_controller.dart';
import 'features/auth/presentation/login_screen.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/nutrition/presentation/diary_screen.dart';
import 'features/profile/presentation/onboarding_screen.dart';
import 'features/training/presentation/training_screen.dart';

class FitPulseApp extends ConsumerWidget {
  const FitPulseApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(authControllerProvider);
    return MaterialApp(
      title: 'FitPulse AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: switch (status) {
        AuthStatus.unknown => const Scaffold(body: LoadingView()),
        AuthStatus.signedOut => const LoginScreen(),
        AuthStatus.signedIn => const _ProfileGate(),
      },
    );
  }
}

/// Si el usuario aún no tiene perfil, muestra el asistente de bienvenida.
class _ProfileGate extends ConsumerWidget {
  const _ProfileGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    // Se usa el último valor conocido para no perder el estado de la app al refrescar.
    final current = me.value;
    if (current != null) return current.profile == null ? const OnboardingScreen() : const HomeShell();
    if (me.hasError) {
      return Scaffold(body: ErrorView(error: me.error!, onRetry: () => ref.invalidate(meProvider)));
    }
    return const Scaffold(body: LoadingView(message: 'Preparando tu espacio…'));
  }
}

/// Navegación principal con barra inferior: Hoy · Entreno · Nutrición.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(onGoToTab: (i) => setState(() => _index = i)),
      const TrainingScreen(),
      const DiaryScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: 'Hoy'),
          NavigationDestination(
            icon: Icon(Icons.fitness_center_outlined),
            selectedIcon: Icon(Icons.fitness_center),
            label: 'Entreno',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            selectedIcon: Icon(Icons.restaurant),
            label: 'Nutrición',
          ),
        ],
      ),
    );
  }
}
