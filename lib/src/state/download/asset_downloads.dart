import 'dart:async' show unawaited;
import 'dart:io'
    show Directory, File, FileSystemEntity, FileSystemException, HttpStatus;
import 'dart:math' show max, min;
import 'dart:typed_data' show Uint8List;

import 'package:collection/collection.dart' show IterableExtension;
import 'package:dio/dio.dart' show CancelToken, DioException;
import 'package:flutter/foundation.dart' show protected;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/download/asset_content.dart'
    show canBeAsset;
import 'package:tts_mod_vault/src/state/download/download_client.dart'
    show DownloadClient;
import 'package:tts_mod_vault/src/state/download/http_client.dart'
    show describeRequestError, getRetryDelay, isTransientError;
import 'package:tts_mod_vault/src/state/download/url_checks.dart'
    show UrlChecks;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod;
import 'package:tts_mod_vault/src/state/provider.dart'
    show
        directoriesProvider,
        existingAssetListsProvider,
        logProvider,
        settingsProvider;
import 'package:tts_mod_vault/src/utils.dart'
    show
        getAssetFileNameFromURL,
        getAssetKeyFromURL,
        getExtensionByType,
        isUrlOfDomains,
        newSteamUserContentUrl;

/// How often a failed download is tried again.
const _maxRetries = 3;

/// Far more than any asset has. Without a limit, a server could fill the disk.
const _maxAssetSize = 2 * 1024 * 1024 * 1024;

/// Models can start with long comments.
const _maxHeaderSize = 16 * 1024 * 1024;

/// Downloads the asset files of mods.
mixin AssetDownloads on DownloadClient, UrlChecks {
  // MARK: DL all files
  /// Returns the keys of the downloaded assets.
  Future<Set<String>> downloadAllFiles(Mod mod, {bool force = false}) =>
      runExclusively({}, () => downloadFilesOfMod(mod, force: force));

  /// Like [downloadAllFiles], but for use inside a running action.
  @protected
  Future<Set<String>> downloadFilesOfMod(Mod mod, {bool force = false}) async {
    final log = ref.read(logProvider.notifier);
    final urlsByType = {
      for (final type in AssetTypeEnum.values)
        type: _selectUrls(
            mod.getAssetsByType(type).map((asset) => asset.url), type, force),
    };
    final expected =
        urlsByType.values.fold(0, (sum, urls) => sum + urls.length);
    if (expected == 0) {
      final isExcluded = mod
          .getAllAssets()
          .any((asset) => !asset.fileExists && _isExcluded(asset.url));
      log.addSuccess(isExcluded
          ? 'The missing assets of ${mod.saveName} belong to excluded domains'
          : 'All assets already present for: ${mod.saveName}');
      return {};
    }

    log.addInfo('Downloading $expected ${force ? '' : 'missing '}assets for: '
        '${mod.saveName}');
    final downloaded = <String>{};
    for (final MapEntry(key: type, value: urls) in urlsByType.entries) {
      downloaded.addAll(await _downloadFiles(urls, type));
    }

    final result = 'Downloaded ${downloaded.length} of $expected assets for: '
        '${mod.saveName}';
    if (downloaded.length == expected) {
      log.addSuccess(result);
    } else if (actionCancelToken.isCancelled) {
      log.addWarning('$result (cancelled)');
    } else {
      log.addWarning('$result (${expected - downloaded.length} failed)');
    }
    return downloaded;
  }

  // MARK: Force re-download all files
  Future<Set<String>> redownloadAllFiles(Mod mod) =>
      downloadAllFiles(mod, force: true);

  // MARK: DL FILES
  /// Returns the keys of the downloaded assets.
  Future<List<String>> downloadFiles({
    required List<String> modAssetListUrls,
    required AssetTypeEnum type,
    bool force = false,
  }) =>
      runExclusively(
        [],
        () => _downloadFiles(_selectUrls(modAssetListUrls, type, force), type),
      );

  /// Leaves out the URLs of excluded domains and, unless [force] is set, of
  /// existing files. URLs that belong to the same file are only returned once.
  List<String> _selectUrls(
    Iterable<String> urls,
    AssetTypeEnum type,
    bool force,
  ) {
    final existingAssets = ref.read(existingAssetListsProvider.notifier);
    final urlsByKey = <String, String>{};
    for (final url in urls) {
      final key = getAssetKeyFromURL(url);
      if (!force && existingAssets.doesAssetFileExist(key, type)) continue;
      if (!_isExcluded(url)) urlsByKey.putIfAbsent(key, () => url);
    }
    return urlsByKey.values.toList();
  }

  bool _isExcluded(String url) =>
      isUrlOfDomains(url, ref.read(settingsProvider).ignoredDomains);

  Future<List<String>> _downloadFiles(
      List<String> urls, AssetTypeEnum type) async {
    if (urls.isEmpty || actionCancelToken.isCancelled) return [];

    ref.read(logProvider.notifier).addDebug(
        'Downloading ${type.label}: ${urls.length} file${urls.length == 1 ? '' : 's'}');
    state = state.copyWith(
      isDownloading: true,
      progress: 0.01,
      statusMessage: 'Downloading ${type.label}',
    );

    final directory =
        ref.read(directoriesProvider.notifier).getDirectoryByType(type);
    final batchSize = max(1, ref.read(settingsProvider).concurrentDownloads);
    final pathsByKey = <String, String>{};
    var completed = 0;

    for (final batch in urls.slices(batchSize)) {
      if (actionCancelToken.isCancelled) break;

      await Future.wait(batch.map((url) async {
        final path = await _downloadAsset(url, type, directory,
            showProgress: batch.length == 1);
        if (path != null) pathsByKey[getAssetKeyFromURL(url)] = path;
      }));
      completed += batch.length;
      _reportProgress(
          type, completed, batch.length, urls.length, pathsByKey.length);
    }

    // Add successful downloads in one state update instead of N updates
    ref.read(existingAssetListsProvider.notifier).addExistingAssetsBatch(
        type, [for (final e in pathsByKey.entries) (e.key, e.value)]);
    return pathsByKey.keys.toList();
  }

  void _reportProgress(AssetTypeEnum type, int completed, int batchLength,
      int total, int saved) {
    if (batchLength > 1 && !actionCancelToken.isCancelled) {
      state = state.copyWith(
        statusMessage: 'Downloading ${type.label} $completed/$total',
        progress: (completed / total).clamp(0.0, 1.0),
      );
    }

    // Log progress at 25 % milestones
    if (total <= 10) return;
    int quarterOf(int count) => count * 4 ~/ total;
    final quarter = quarterOf(completed);
    if (quarter > quarterOf(completed - batchLength)) {
      ref
          .read(logProvider.notifier)
          .addDebug('${type.label} ${quarter * 25}% — $saved/$completed saved');
    }
  }

  // MARK: DL asset
  /// Downloads one asset to [directory]. Returns its path, or null if that
  /// failed. An existing file is only replaced by a valid one.
  Future<String?> _downloadAsset(
    String originalUrl,
    AssetTypeEnum type,
    String directory, {
    required bool showProgress,
  }) async {
    final key = getAssetKeyFromURL(originalUrl);
    final tempFile = File(p.join(directory, '${key}_temp'));

    try {
      await Directory(directory).create(recursive: true);
      final url = await resolveUrlWithScheme(originalUrl,
          cancelToken: actionCancelToken);
      await _downloadUrlWithRetry(url, tempFile.path, showProgress);

      final bytes = await _readStart(tempFile);
      if (!canBeAsset(type, bytes)) {
        throw const FormatException(
            'the server sent an error page or an empty file');
      }

      final path = p.join(
          directory,
          getAssetFileNameFromURL(originalUrl) +
              getExtensionByType(type, tempFile.path, bytes));
      await tempFile.rename(path);
      await _deleteReplacedFile(key, type, path);
      return path;
    } catch (e) {
      if (!actionCancelToken.isCancelled) {
        ref.read(logProvider.notifier).addWarning(
            'Download failed (${describeRequestError(e)}): $originalUrl');
      }
      return null;
    } finally {
      await _deleteTempFile(tempFile);
    }
  }

  /// Reads enough of [file] to recognise its type.
  Future<Uint8List> _readStart(File file) async {
    final openFile = await file.open();
    try {
      return await openFile.read(min(await openFile.length(), _maxHeaderSize));
    } finally {
      await openFile.close();
    }
  }

  Future<void> _deleteTempFile(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (e) {
      ref
          .read(logProvider.notifier)
          .addWarning('Could not delete the temporary file ${file.path}: $e');
    }
  }

  /// Deletes the previous file of an asset if [newPath] has another name, for
  /// example because the image is a PNG now and no longer a JPG.
  Future<void> _deleteReplacedFile(
      String key, AssetTypeEnum type, String newPath) async {
    final oldPath = ref
        .read(existingAssetListsProvider.notifier)
        .getAssetFilePath(key, type);
    if (oldPath == null) return;

    try {
      // Names that only differ in case can mean the same file
      if (!await File(oldPath).exists() ||
          await FileSystemEntity.identical(oldPath, newPath)) {
        return;
      }
      await File(oldPath).delete();
    } on FileSystemException catch (e) {
      ref.read(logProvider.notifier).addWarning(
          'Could not delete $oldPath, which was replaced by $newPath: $e');
    }
  }

  // MARK: DL URL
  Future<void> _downloadUrl(
      String url, String tempPath, bool showProgress) async {
    var lastProgressMs = 0;
    var isTooLarge = false;
    final cancelToken = CancelToken();
    unawaited(actionCancelToken.whenCancel.then((_) => cancelToken.cancel()));

    final download = dio.download(
      url,
      tempPath,
      cancelToken: cancelToken,
      onReceiveProgress: (received, total) {
        if (max(received, total) > _maxAssetSize) {
          isTooLarge = true;
          cancelToken.cancel();
        }
        if (total <= 0 || !showProgress || cancelToken.isCancelled) return;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastProgressMs < 100) return;
        lastProgressMs = now;
        state = state.copyWith(progress: received / total);
      },
    );
    try {
      await download;
    } on DioException {
      if (isTooLarge) throw const FormatException('the file is too large');
      rethrow;
    }
  }

  // MARK: DL URL with retry
  Future<void> _downloadUrlWithRetry(
      String url, String tempPath, bool showProgress) async {
    for (var attempt = 1;; attempt++) {
      try {
        return await _downloadUrl(url, tempPath, showProgress);
      } on DioException catch (e) {
        // Steam CDN 404 missing trailing slash — retry once, no backoff
        if (e.response?.statusCode == HttpStatus.notFound &&
            url.startsWith(newSteamUserContentUrl) &&
            !url.endsWith('/')) {
          return await _downloadUrl('$url/', tempPath, showProgress);
        }

        if (attempt > _maxRetries || !isTransientError(e)) rethrow;

        final delay = getRetryDelay(e.response, attempt);
        ref
            .read(logProvider.notifier)
            .addDebug('Retry $attempt/$_maxRetries in ${delay.inSeconds}s'
                ' (${describeRequestError(e)}): $url');
        await Future.any([Future.delayed(delay), actionCancelToken.whenCancel]);
      }
    }
  }
}
