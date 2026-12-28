import 'package:dio/dio.dart'
    show BaseOptions, CancelToken, Dio, InterceptorsWrapper, Options;
import 'package:flutter/foundation.dart' show protected;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show actionInProgressMessage;
import 'package:tts_mod_vault/src/state/download/download_state.dart'
    show DownloadState;
import 'package:tts_mod_vault/src/state/download/http_client.dart'
    show createHttpAdapter, describeRequestError;
import 'package:tts_mod_vault/src/state/download/proxy_address.dart'
    show ProxyAddress, findProxyError;
import 'package:tts_mod_vault/src/state/provider.dart'
    show logProvider, settingsProvider;

/// Sends the requests of the app and runs one download action at a time.
abstract class DownloadClient extends StateNotifier<DownloadState> {
  final Ref ref;

  /// Sends all requests of the app, so that the proxy is used for each of them.
  final Dio dio;

  /// Cancels the requests of the running action.
  @protected
  CancelToken actionCancelToken = CancelToken();

  /// ` via host:port` for log messages.
  String _viaProxy = '';

  DownloadClient(this.ref)
      : dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 60),
        )),
        super(const DownloadState()) {
    _configureProxy();
    _addHttpLogger();
  }

  void _addHttpLogger() {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final headers = options.headers.entries
              .map((e) => '  ${e.key}: ${e.value}')
              .join('\n');
          final body = options.data != null
              ? '\n  body: ${options.data.toString().length > 200 ? '${options.data.toString().substring(0, 200)}…' : options.data}'
              : '';
          ref.read(logProvider.notifier).addDebug(
              '→ ${options.method} ${options.uri}$_viaProxy\n$headers$body');
          handler.next(options);
        },
        onResponse: (response, handler) {
          final status = response.statusCode ?? 0;
          final uri = response.requestOptions.uri;
          final headers = response.headers.map.entries
              .map((e) => '  ${e.key}: ${e.value.join(', ')}')
              .join('\n');
          final msg = '← $status $uri\n$headers';
          if (status >= 400) {
            ref.read(logProvider.notifier).addWarning(msg);
          } else {
            ref.read(logProvider.notifier).addDebug(msg);
          }
          handler.next(response);
        },
        onError: (error, handler) {
          final headers = error.requestOptions.headers.entries
              .map((e) => '  ${e.key}: ${e.value}')
              .join('\n');
          ref.read(logProvider.notifier).addError(
              '✗ ${error.requestOptions.uri} — ${describeRequestError(error)}\n$headers');
          handler.next(error);
        },
      ),
    );
  }

  /// Applies the proxy setting. The client keeps its connections, so it has to be
  /// replaced.
  void _configureProxy() {
    final proxyUrl = ref.read(settingsProvider).proxyUrl;
    final oldAdapter = dio.httpClientAdapter;
    dio.httpClientAdapter = createHttpAdapter(proxyUrl);
    oldAdapter.close();

    _viaProxy = findProxyError(proxyUrl) == null && proxyUrl.isNotEmpty
        ? ' via ${ProxyAddress.parse(proxyUrl)}'
        : '';
  }

  void updateProxySettings() {
    _configureProxy();

    final log = ref.read(logProvider.notifier);
    final proxyUrl = ref.read(settingsProvider).proxyUrl;
    if (findProxyError(proxyUrl) case final error?) {
      log.addError('The proxy setting can\'t be used, so all requests will '
          'fail. $error');
    } else {
      log.addInfo(
          _viaProxy.isEmpty ? 'Proxy disabled' : 'Requests are sent$_viaProxy');
    }
  }

  /// Tests connectivity using [proxyUrl] without saving it.
  /// Creates a temporary Dio instance so the live proxy config is untouched.
  Future<String> testConnectionWithUrl(String proxyUrl) async {
    final testDio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ))
      ..httpClientAdapter = createHttpAdapter(proxyUrl);
    try {
      final proxy = ProxyAddress.parse(proxyUrl);
      final response = await testDio.get(
        'https://steamcommunity.com',
        options: Options(validateStatus: (s) => s != null && s < 600),
      );
      return 'OK — ${response.statusCode}'
          '${proxy == null ? ' (no proxy)' : ' via $proxy'}';
    } catch (e) {
      return 'Failed: ${describeRequestError(e)}';
    } finally {
      testDio.close();
    }
  }

  // MARK: Lock
  /// Runs [action], or returns [ifBusy] when there is already one.
  @protected
  Future<T> runExclusively<T>(T ifBusy, Future<T> Function() action) async {
    if (state.isActive) {
      ref
          .read(logProvider.notifier)
          .addWarning('The download was not started. $actionInProgressMessage');
      return ifBusy;
    }

    actionCancelToken = CancelToken();
    state = const DownloadState(isActive: true);
    try {
      return await action();
    } finally {
      if (mounted) state = const DownloadState();
    }
  }
}
