import 'dart:io' show Directory, File;
import 'dart:isolate' show Isolate;

import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/action_lock.dart'
    show isBlockedByAction;
import 'package:tts_mod_vault/src/state/cleanup/cleanup_state.dart'
    show CleanUpState, CleanUpStatusEnum;
import 'package:tts_mod_vault/src/state/delete_assets/delete_files.dart'
    show deleteFiles;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;
import 'package:tts_mod_vault/src/state/provider.dart'
    show cleanupProvider, directoriesProvider, logProvider, modsProvider;
import 'package:tts_mod_vault/src/utils.dart' show getAssetKeyFromPath;

class CleanupNotifier extends StateNotifier<CleanUpState> {
  final Ref ref;

  CleanupNotifier(this.ref) : super(const CleanUpState());

  Future<void> startCleanup(
    Function(int fileCount) onAwaitingConfirmation,
  ) async {
    final isBlocked = isBlockedByAction(ref, 'Cleanup',
        except: cleanupProvider, isBusy: _isBusy);
    if (isBlocked) return;

    try {
      state = CleanUpState(
        status: CleanUpStatusEnum.scanning,
        errorMessage: null,
        filesToDelete: [],
      );

      final references =
          await ref.read(modsProvider.notifier).readReferencesFromDisk();
      final referencedKeys = references.assetKeys;

      if (referencedKeys.isEmpty) {
        throw "none of your mods and saves use any assets, cancelling cleanup";
      }

      final results = await Future.wait(
        (await _getAssetDirectories()).map((directoryPath) => Isolate.run(() =>
            processDirectoryInIsolate(DirectoryProcessData(
              directoryPath: directoryPath,
              referencedFileNames: referencedKeys,
            )))),
      );
      final allFilesToDelete = results.expand((paths) => paths).toList();

      state = state.copyWith(
        filesToDelete: allFilesToDelete,
        status: allFilesToDelete.isNotEmpty
            ? CleanUpStatusEnum.awaitingConfirmation
            : CleanUpStatusEnum.idle,
      );

      onAwaitingConfirmation(state.filesToDelete.length);
    } catch (e) {
      _setError(e.toString());
    }
  }

  bool get _isBusy => switch (state.status) {
        CleanUpStatusEnum.scanning ||
        CleanUpStatusEnum.awaitingConfirmation ||
        CleanUpStatusEnum.deleting =>
          true,
        CleanUpStatusEnum.idle ||
        CleanUpStatusEnum.completed ||
        CleanUpStatusEnum.error =>
          false,
      };

  Future<List<String>> _getAssetDirectories() async {
    final directoriesNotifier = ref.read(directoriesProvider.notifier);
    final existing = <String>[];

    for (final type in AssetTypeEnum.values) {
      for (final directoryPath in [
        directoriesNotifier.getDirectoryByType(type),
        directoriesNotifier.getRawDirectoryByType(type),
      ].nonNulls) {
        if (await Directory(directoryPath).exists()) {
          existing.add(directoryPath);
        }
      }
    }
    return existing;
  }

  Future<void> executeDelete() async {
    if (state.status != CleanUpStatusEnum.awaitingConfirmation) return;

    try {
      state = state.copyWith(status: CleanUpStatusEnum.deleting);

      final List<String> filePaths = List<String>.from(state.filesToDelete);
      final result = await Isolate.run(() => deleteFiles(filePaths));
      ref.read(logProvider.notifier).addDeletedFiles(result);

      if (result.failed.isEmpty) {
        state = state.copyWith(status: CleanUpStatusEnum.completed);
      } else {
        _setError(
            '${result.failed.length} of ${filePaths.length} files could not be deleted. See the log for details.');
      }
    } catch (e) {
      _setError(e.toString());
    } finally {
      state = state.copyWith(filesToDelete: []);
    }
  }

  void _setError(String message) {
    ref.read(logProvider.notifier).addError('Cleanup error: $message');
    state = state.copyWith(
      status: CleanUpStatusEnum.error,
      errorMessage: message,
    );
  }

  void resetState() {
    state = const CleanUpState();
  }
}

class DirectoryProcessData {
  final String directoryPath;
  final Set<String> referencedFileNames;

  DirectoryProcessData({
    required this.directoryPath,
    required this.referencedFileNames,
  });
}

/// Returns the paths of the files that no JSON file uses.
/// Top-level function for isolate processing.
Future<List<String>> processDirectoryInIsolate(
    DirectoryProcessData data) async {
  final files =
      Directory(data.directoryPath).listSync().whereType<File>().toList();
  String stemOf(File file) => p.basenameWithoutExtension(file.path).toLowerCase();
  final stems = files.map(stemOf).toSet();

  return [
    for (final file in files)
      // Ignore rawt/rawm files that are not from URL download
      if (!stemOf(file).startsWith("file") &&
          (!data.referencedFileNames.contains(getAssetKeyFromPath(file.path)) ||
              _hasNewHostDuplicate(file.path, stemOf(file), stems)))
        file.path,
  ];
}

/// Whether the file is named after the old Steam host while the folder also has
/// the same asset under the new host name.
bool _hasNewHostDuplicate(String path, String stem, Set<String> stems) {
  final assetKey = getAssetKeyFromPath(path);
  return assetKey != stem && stems.contains(assetKey);
}
