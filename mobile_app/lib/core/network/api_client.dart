// Ruta: mobile_app/lib/core/network/api_client.dart
//
// Cliente HTTP único (Dio) con:
// - Cabecera `Authorization: Bearer <access>` en cada petición.
// - Renovación automática: ante un 401 se usa el refresh token UNA vez y se
//   repite la petición. `QueuedInterceptor` evita refrescos simultáneos.
// - Si el refresco falla, se borra la sesión y se avisa a la app (logout).
import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../storage/token_storage.dart';
import 'api_exception.dart';

typedef SessionExpiredCallback = void Function();

class ApiClient {
  ApiClient(this._tokens, {SessionExpiredCallback? onSessionExpired})
      : dio = Dio(
          BaseOptions(
            baseUrl: AppConfig.apiBaseUrl,
            connectTimeout: AppConfig.connectTimeout,
            receiveTimeout: AppConfig.receiveTimeout,
            // Sin contentType fijo: Dio usa JSON para mapas y multipart para FormData.
          ),
        ) {
    dio.interceptors.add(_AuthInterceptor(dio, _tokens, onSessionExpired));
  }

  final Dio dio;
  final TokenStorage _tokens;

  TokenStorage get tokens => _tokens;

  Future<T> get<T>(String path, {Map<String, dynamic>? query}) =>
      _call(() => dio.get<T>(path, queryParameters: query));

  Future<T> post<T>(String path, {Object? data}) => _call(() => dio.post<T>(path, data: data));

  Future<T> put<T>(String path, {Object? data}) => _call(() => dio.put<T>(path, data: data));

  Future<T> patch<T>(String path, {Object? data}) => _call(() => dio.patch<T>(path, data: data));

  Future<void> delete(String path) => _call<dynamic>(() => dio.delete<dynamic>(path));

  Future<T> _call<T>(Future<Response<T>> Function() request) async {
    try {
      final response = await request();
      return response.data as T;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}

class _AuthInterceptor extends QueuedInterceptor {
  _AuthInterceptor(this._dio, this._tokens, this._onSessionExpired);

  final Dio _dio;
  final TokenStorage _tokens;
  final SessionExpiredCallback? _onSessionExpired;

  static const _retriedFlag = 'fitpulse_retried';

  bool _isAuthRoute(RequestOptions o) => o.path.startsWith('/auth/');

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (!_isAuthRoute(options)) {
      final access = await _tokens.readAccess();
      if (access != null) options.headers['Authorization'] = 'Bearer $access';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    final unauthorized = err.response?.statusCode == 401;
    if (!unauthorized || _isAuthRoute(options) || options.extra[_retriedFlag] == true) {
      return handler.next(err);
    }

    final refresh = await _tokens.readRefresh();
    if (refresh == null) {
      _onSessionExpired?.call();
      return handler.next(err);
    }

    try {
      // Dio aparte, sin interceptores, para no entrar en bucle.
      final plain = Dio(BaseOptions(baseUrl: _dio.options.baseUrl, connectTimeout: AppConfig.connectTimeout));
      final response = await plain.post<Map<String, dynamic>>('/auth/refresh', data: {'refresh_token': refresh});
      final body = response.data!;
      await _tokens.save(access: body['access_token'] as String, refresh: body['refresh_token'] as String);

      options.extra[_retriedFlag] = true;
      options.headers['Authorization'] = 'Bearer ${body['access_token']}';
      return handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException {
      await _tokens.clear();
      _onSessionExpired?.call();
      return handler.next(err);
    }
  }
}
