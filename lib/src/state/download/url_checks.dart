import 'dart:io' show HttpStatus;
import 'dart:math' show max;

import 'package:dio/dio.dart'
    show CancelToken, DioException, DioExceptionType, Options, Response;
import 'package:flutter/material.dart' show debugPrint;
import 'package:tts_mod_vault/src/state/download/download_client.dart'
    show DownloadClient;
import 'package:tts_mod_vault/src/state/download/http_client.dart'
    show isTransientError, isTransientStatus;
import 'package:tts_mod_vault/src/state/download/url_status.dart'
    show UrlCheckOutcome, UrlStatus;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod;
import 'package:tts_mod_vault/src/state/provider.dart'
    show modsProvider, settingsProvider;

/// Finds out whether URLs still work.
mixin UrlChecks on DownloadClient {
  // MARK: Resolve URL
  Future<String> resolveUrlWithScheme(String url,
      {CancelToken? cancelToken}) async {
    // If URL already starts with http/https, return it directly
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }

    final httpsUrl = 'https://$url';
    final httpUrl = 'http://$url';

    if (await _checkUrl(httpsUrl, cancelToken: cancelToken) == UrlStatus.live) {
      return httpsUrl;
    } else if (await _checkUrl(httpUrl, cancelToken: cancelToken) ==
        UrlStatus.live) {
      return httpUrl;
    } else {
      return url; // Could not resolve; return original
    }
  }

  // MARK: Check URL
  /// Core URL checking logic (no scheme resolution to avoid circular dependency)
  /// First tries HEAD request, then falls back to GET if HEAD fails (some servers don't support HEAD)
  Future<UrlStatus> _checkUrl(String url, {CancelToken? cancelToken}) async {
    try {
      final head = await _requestForCheck(url, 'HEAD', cancelToken);
      if (_isValidResponse(head)) return UrlStatus.live;
      // CDNs sometimes return 200 with an HTML error page for deleted content
      if (_isSuccess(head)) return UrlStatus.invalid;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) return UrlStatus.unreachable;
      debugPrint('HEAD request failed for $url, trying GET: $e');
    }

    try {
      // Only request the first byte to check if the URL works
      final get = await _requestForCheck(url, 'GET', cancelToken,
          headers: {'Range': 'bytes=0-0'});
      if (_isValidResponse(get)) return UrlStatus.live;
      return isTransientStatus(get.statusCode)
          ? UrlStatus.unreachable
          : UrlStatus.invalid;
    } on DioException catch (e) {
      return e.response == null || isTransientError(e)
          ? UrlStatus.unreachable
          : UrlStatus.invalid;
    } catch (e) {
      debugPrint('Error checking URL $url: $e');
      return UrlStatus.invalid;
    }
  }

  Future<Response<dynamic>> _requestForCheck(
    String url,
    String method,
    CancelToken? cancelToken, {
    Map<String, dynamic>? headers,
  }) =>
      dio.request(
        url,
        cancelToken: cancelToken,
        options: Options(
          method: method,
          headers: headers,
          validateStatus: (status) => status != null && status < 500,
          followRedirects: true,
          maxRedirects: 5,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );

  bool _isSuccess(Response<dynamic> response) =>
      (response.statusCode ?? HttpStatus.badRequest) < HttpStatus.badRequest;

  bool _isValidResponse(Response<dynamic> response) =>
      _isSuccess(response) &&
      !(response.headers.value('content-type') ?? '').contains('text/html');

  // MARK: Is URL Live
  /// Checks if a URL is live (not invalid/404)
  /// Returns true if the URL returns a valid response (200-399 status code)
  Future<bool> isUrlLive(String url, {CancelToken? cancelToken}) async =>
      await _resolveAndCheckUrl(url, cancelToken) == UrlStatus.live;

  Future<UrlStatus> _resolveAndCheckUrl(
          String url, CancelToken? cancelToken) async =>
      _checkUrl(
        await resolveUrlWithScheme(url, cancelToken: cancelToken),
        cancelToken: cancelToken,
      );

  // MARK: Check all URLs
  /// Checks the URLs of [mod] and stores the invalid ones in it. Nothing is
  /// stored when the check is cancelled or when no server answers at all.
  Future<UrlCheckOutcome> checkModUrlsLive(Mod mod) =>
      runExclusively(UrlCheckOutcome.cancelled, () => _checkModUrlsLive(mod));

  Future<UrlCheckOutcome> _checkModUrlsLive(Mod mod) async {
    final statusByUrl = <String, UrlStatus>{};

    final allAssets = mod.getAllAssets();
    final batchSize = max(1, ref.read(settingsProvider).concurrentDownloads);

    // Not setting isDownloading, because the dialog shows the progress
    state = state.copyWith(
      progress: 0.0,
      statusMessage: 'Checked 0/${allAssets.length} URLs',
    );

    for (int i = 0; i < allAssets.length; i += batchSize) {
      final batch = allAssets.skip(i).take(batchSize);

      await Future.wait(batch.map((asset) async {
        statusByUrl[asset.url] =
            await _resolveAndCheckUrl(asset.url, actionCancelToken);
      }));

      if (actionCancelToken.isCancelled) break;

      // Update progress after each batch
      final checked = i + batch.length;
      state = state.copyWith(
        statusMessage: 'Checked $checked/${allAssets.length} URLs',
        progress: (checked / allAssets.length).clamp(0.0, 1.0),
      );
    }

    if (actionCancelToken.isCancelled) return UrlCheckOutcome.cancelled;
    if (statusByUrl.isNotEmpty &&
        statusByUrl.values.every((s) => s == UrlStatus.unreachable)) {
      return UrlCheckOutcome.noAnswer;
    }

    ref.read(modsProvider.notifier).updateModInvalidUrls(mod, [
      for (final entry in statusByUrl.entries)
        if (entry.value != UrlStatus.live) entry.key,
    ]);
    return UrlCheckOutcome.checked;
  }
}
