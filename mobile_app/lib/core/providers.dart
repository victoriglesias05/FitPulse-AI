// Ruta: mobile_app/lib/core/providers.dart
//
// Proveedores raíz: almacenamiento de tokens, "época" de sesión y cliente HTTP.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/presentation/auth_controller.dart';
import 'network/api_client.dart';
import 'storage/token_storage.dart';

final tokenStorageProvider = Provider<TokenStorage>((ref) => const TokenStorage());

/// Contador que sube en cada login/logout. El cliente HTTP depende de él, así que
/// al cambiar de sesión se recrean en cascada todos los proveedores de datos y
/// nunca se ven datos del usuario anterior. (Depender directamente del controlador
/// de sesión crearía un ciclo: controlador → repositorio → cliente → controlador.)
class SessionEpoch extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final sessionEpochProvider = NotifierProvider<SessionEpoch, int>(SessionEpoch.new);

final apiClientProvider = Provider<ApiClient>((ref) {
  ref.watch(sessionEpochProvider);
  return ApiClient(
    ref.watch(tokenStorageProvider),
    // Si el refresh token caduca o se revoca, la app vuelve al login.
    onSessionExpired: () => ref.read(authControllerProvider.notifier).sessionExpired(),
  );
});
