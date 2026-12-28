import 'dart:io' show HttpClient, HttpDate, HttpException, HttpHeaders, HttpStatus, SocketException;

import 'package:dio/dio.dart' show DioException, DioExceptionType, Response;
import 'package:dio/io.dart' show IOHttpClientAdapter;
import 'package:tts_mod_vault/src/state/download/proxy_address.dart'
    show ProxyAddress;

const _maxRetryDelay = Duration(minutes: 1);

/// Sends requests through the proxy at [proxyUrl]. If that isn't a usable
/// address, all requests fail, because a direct connection could reveal what the
/// user wants to hide.
IOHttpClientAdapter createHttpAdapter(String proxyUrl) => IOHttpClientAdapter(
      createHttpClient: () => HttpClient()
        ..findProxy = (_) =>
            ProxyAddress.parse(proxyUrl)?.findProxyResult ?? 'DIRECT',
    );

/// Whether a server that answers with [status] may answer differently later.
bool isTransientStatus(int? status) =>
    status != null &&
    (status >= HttpStatus.internalServerError ||
        status == HttpStatus.tooManyRequests ||
        status == HttpStatus.requestTimeout);

/// Whether the same request can succeed later.
bool isTransientError(DioException error) {
  final status = error.response?.statusCode;
  if (status != null) return isTransientStatus(status);

  return switch (error.type) {
    DioExceptionType.connectionError ||
    DioExceptionType.connectionTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.sendTimeout =>
      true,
    // The connection broke while the answer was sent
    DioExceptionType.unknown =>
      error.error is HttpException || error.error is SocketException,
    _ => false,
  };
}

/// How long to wait before the next attempt: as long as the server asks for,
/// otherwise 1, 2, 4… seconds.
Duration getRetryDelay(Response<dynamic>? response, int attempt) {
  final delay = _parseRetryAfter(
          response?.headers.value(HttpHeaders.retryAfterHeader)) ??
      Duration(seconds: 1 << (attempt - 1));
  if (delay.isNegative) return Duration.zero;
  return delay > _maxRetryDelay ? _maxRetryDelay : delay;
}

Duration? _parseRetryAfter(String? value) {
  if (value == null) return null;

  final seconds = int.tryParse(value.trim());
  if (seconds != null) return Duration(seconds: seconds);
  try {
    return HttpDate.parse(value).difference(DateTime.now());
  } on HttpException {
    return null;
  }
}

/// Describes [error] in a few words for the user.
String describeRequestError(Object error) {
  if (error is FormatException) return error.message;
  if (error is! DioException) return '$error';
  if (error.type == DioExceptionType.cancel) return 'Cancelled by user';

  final status = error.response?.statusCode;
  if (status != null) return 'HTTP $status';

  final cause = error.error;
  return cause == null ? error.type.name : describeRequestError(cause);
}
