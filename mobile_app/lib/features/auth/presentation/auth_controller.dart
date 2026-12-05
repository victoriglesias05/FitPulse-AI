// Ruta: mobile_app/lib/features/auth/presentation/auth_controller.dart
//
// Estado de sesión de la app: desconocido (arrancando), sin sesión o con sesión.
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../data/auth_repository.dart';

enum AuthStatus { unknown, signedOut, signedIn }

class AuthController extends Notifier<AuthStatus> {
  @override
  AuthStatus build() {
    Future.microtask(_restore);
    return AuthStatus.unknown;
  }

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  Future<void> _restore() async {
    try {
      state = await _repo.hasSession() ? AuthStatus.signedIn : AuthStatus.signedOut;
    } catch (e, st) {
      // Si el almacenamiento seguro falla, se empieza sin sesión en vez de quedarse cargando.
      debugPrint('No se pudo restaurar la sesión: $e\n$st');
      state = AuthStatus.signedOut;
    }
  }

  void _changeSession(AuthStatus status) {
    ref.read(sessionEpochProvider.notifier).bump(); // limpia los datos del usuario anterior
    state = status;
  }

  Future<void> login(String email, String password) async {
    await _repo.login(email, password);
    _changeSession(AuthStatus.signedIn);
  }

  Future<void> register(String email, String password) async {
    await _repo.register(email, password);
    _changeSession(AuthStatus.signedIn);
  }

  Future<void> logout() async {
    try {
      await _repo.logout();
    } finally {
      _changeSession(AuthStatus.signedOut);
    }
  }

  Future<void> deleteAccount() async {
    await _repo.deleteAccount();
    _changeSession(AuthStatus.signedOut);
  }

  void sessionExpired() => _changeSession(AuthStatus.signedOut);
}

final authControllerProvider = NotifierProvider<AuthController, AuthStatus>(AuthController.new);
