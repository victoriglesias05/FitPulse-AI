// Ruta: mobile_app/lib/features/auth/data/auth_repository.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../domain/user.dart';

class AuthRepository {
  AuthRepository(this._api);

  final ApiClient _api;

  Future<void> login(String email, String password) async {
    final body = await _api.post<Map<String, dynamic>>('/auth/login', data: {'email': email, 'password': password});
    await _api.tokens.save(access: body['access_token'] as String, refresh: body['refresh_token'] as String);
  }

  Future<void> register(String email, String password) async {
    await _api.post<Map<String, dynamic>>('/auth/register', data: {'email': email, 'password': password});
    await login(email, password);
  }

  Future<void> logout() async {
    final refresh = await _api.tokens.readRefresh();
    try {
      if (refresh != null) await _api.post<dynamic>('/auth/logout', data: {'refresh_token': refresh});
    } finally {
      await _api.tokens.clear(); // aunque el servidor no responda, la sesión local se cierra
    }
  }

  Future<bool> hasSession() async => (await _api.tokens.readAccess()) != null;

  Future<Me> me() async => Me.fromJson(await _api.get<Map<String, dynamic>>('/users/me'));

  Future<void> setAiConsent(bool accepted) =>
      _api.put<Map<String, dynamic>>('/users/me/ai-consent', data: {'accepted': accepted});

  /// Guarda el perfil y devuelve los objetivos calculados por el backend.
  Future<Profile> saveProfile(ProfileDraft draft) async =>
      Profile.fromJson(await _api.put<Map<String, dynamic>>('/users/me/profile', data: draft.toJson()));

  /// Derecho de supresión (RGPD): borra la cuenta y todos sus datos.
  Future<void> deleteAccount() async {
    await _api.delete('/users/me');
    await _api.tokens.clear();
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(apiClientProvider)));

final meProvider = FutureProvider<Me>((ref) => ref.watch(authRepositoryProvider).me());
