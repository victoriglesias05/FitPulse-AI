// Ruta: mobile_app/lib/core/network/api_exception.dart
//
// Traduce cualquier fallo de red o respuesta de error de la API al formato
// común {"error": {"code", "message", "details", "request_id"}}.
import 'package:dio/dio.dart';

class ApiException implements Exception {
  const ApiException({required this.code, required this.message, this.statusCode, this.requestId});

  final String code;
  final String message;
  final int? statusCode;
  final String? requestId;

  bool get isNetwork => code == 'NETWORK';
  bool get isUnauthorized => statusCode == 401;

  factory ApiException.fromDio(DioException e) {
    final data = e.response?.data;
    if (data is Map<String, dynamic> && data['error'] is Map<String, dynamic>) {
      final error = data['error'] as Map<String, dynamic>;
      return ApiException(
        code: (error['code'] ?? 'ERROR').toString(),
        message: (error['message'] ?? 'Error desconocido').toString(),
        statusCode: e.response?.statusCode,
        requestId: error['request_id']?.toString(),
      );
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.connectionError:
        return const ApiException(
          code: 'NETWORK',
          message: 'No se puede conectar con el servidor. ¿Está arrancada la API?',
        );
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return const ApiException(code: 'TIMEOUT', message: 'El servidor tarda demasiado en responder.');
      default:
        return ApiException(
          code: 'ERROR',
          message: 'Error inesperado (${e.response?.statusCode ?? 'sin respuesta'}).',
          statusCode: e.response?.statusCode,
        );
    }
  }

  @override
  String toString() => message;
}
