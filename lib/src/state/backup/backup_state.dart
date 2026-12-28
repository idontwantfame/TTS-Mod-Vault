import 'dart:isolate' show SendPort;

enum BackupStatusEnum {
  idle,
  awaitingBackupFolder,
  backingUp,
}

class BackupState {
  final BackupStatusEnum status;
  final int totalCount;
  final int currentCount;
  final String message;

  const BackupState({
    this.status = BackupStatusEnum.idle,
    this.totalCount = 0,
    this.currentCount = 0,
    this.message = "",
  });

  BackupState copyWith({
    BackupStatusEnum? status,
    int? totalCount,
    int? currentCount,
    String? message,
  }) {
    return BackupState(
      status: status ?? this.status,
      totalCount: totalCount ?? this.totalCount,
      currentCount: currentCount ?? this.currentCount,
      message: message ?? this.message,
    );
  }
}

// Message types for isolate communication
abstract class BackupMessage {}

class BackupProgressMessage extends BackupMessage {
  final int current;
  final int total;

  BackupProgressMessage(this.current, this.total);
}

class BackupCompleteMessage extends BackupMessage {
  final BackupResult result;

  BackupCompleteMessage(this.result);
}

enum BackupOutcome {
  created,

  /// The user didn't choose a folder.
  cancelled,

  /// The existing backup has assets that a new one would lack, so it was kept.
  keptExisting,

  failed,
}

class BackupResult {
  final BackupOutcome outcome;
  final String message;

  /// Paths of the asset files that the finished archive is known to contain.
  final Set<String> backedUpPaths;

  /// Files that were left out because they could not be read, with the reason.
  final Map<String, String> unreadable;

  const BackupResult(
    this.outcome, {
    this.message = '',
    this.backedUpPaths = const {},
    this.unreadable = const {},
  });

  bool get isCreated => outcome == BackupOutcome.created;

  BackupResult withMessage(String message) => BackupResult(
        outcome,
        message: message,
        backedUpPaths: backedUpPaths,
        unreadable: unreadable,
      );
}

// Data to send to isolate
class BackupIsolateData {
  final String jsonFilePath;
  final String? imageFilePath;
  final List<String> assetFilePaths;
  final String targetBackupFilePath;
  final String modsPath;
  final String savesPath;

  /// Whether to replace an existing backup that has assets the new one lacks.
  final bool replaceFullerBackup;
  final SendPort sendPort;

  BackupIsolateData({
    required this.jsonFilePath,
    required this.imageFilePath,
    required this.assetFilePaths,
    required this.targetBackupFilePath,
    required this.modsPath,
    required this.savesPath,
    required this.replaceFullerBackup,
    required this.sendPort,
  });

  /// The archive is written here and only renamed once it is complete.
  String get partFilePath => '$targetBackupFilePath.part';
}
