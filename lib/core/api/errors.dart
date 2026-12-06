// Maps every failure of the HTTP layer to [ApiException] (docs/SPEC.md §6: error body `{code,message,data:{status,…}}`).
import 'package:dio/dio.dart';

import '../json.dart';
import '../models/common.dart';

abstract final class ApiErrorCodes {
  static const network = 'appcanvas_network';
  static const timeout = 'appcanvas_timeout';
  static const badResponse = 'appcanvas_bad_response';
  static const tokenExpired = 'appcanvas_token_expired';
  static const tokenInvalid = 'appcanvas_token_invalid';
  static const deviceMismatch = 'appcanvas_token_device_mismatch';
  static const sessionExpired = 'appcanvas_session_expired';
  static const tooManyRequests = 'appcanvas_too_many_requests';
  static const checkoutInvalid = 'appcanvas_checkout_invalid';
}

/// Field errors: `data.fields` may hold strings or lists of strings (first one wins).
Map<String, String> _fields(Object? v) {
  if (v is! Map) return const {};
  final out = <String, String>{};
  for (final e in v.entries) {
    final value = e.value;
    final msg = value is List ? (value.isEmpty ? '' : str(value.first)) : (value is Map ? str(value['message']) : str(value));
    out[e.key.toString()] = msg;
  }
  return out;
}

ApiException apiExceptionFromBody(int status, Object? body) {
  final j = asMap(body);
  final data = asMap(j['data']);
  final code = strOrNull(j['code']) ?? 'appcanvas_http_$status';
  final message = strOrNull(j['message']) ?? _defaultMessage(status);
  return ApiException(code: code, message: message, status: status, fields: _fields(data['fields']), data: data);
}

String _defaultMessage(int status) => switch (status) {
      401 => 'Please sign in to continue.',
      403 => 'You are not allowed to do that.',
      404 => 'Not found.',
      429 => 'Too many attempts. Please wait a moment and try again.',
      >= 500 => 'The store is temporarily unavailable. Please try again.',
      _ => 'Something went wrong. Please try again.',
    };

ApiException apiExceptionFromDio(DioException e) {
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return ApiException(code: ApiErrorCodes.timeout, message: 'The connection timed out. Please try again.');
    case DioExceptionType.badResponse:
      final r = e.response;
      return apiExceptionFromBody(r?.statusCode ?? 0, r?.data);
    case DioExceptionType.cancel:
    case DioExceptionType.badCertificate:
    case DioExceptionType.connectionError:
    case DioExceptionType.unknown:
      return ApiException(code: ApiErrorCodes.network, message: 'No connection. Check your internet and try again.');
  }
}
