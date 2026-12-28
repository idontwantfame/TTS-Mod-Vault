class DownloadState {
  /// A download, an update or a URL check is running.
  final bool isActive;

  /// The progress is shown in the panel of the mod. Actions with a dialog of
  /// their own are only [isActive].
  final bool isDownloading;
  final bool cancelledDownloads;
  final double progress;
  final String? statusMessage;

  const DownloadState({
    this.isActive = false,
    this.isDownloading = false,
    this.cancelledDownloads = false,
    this.progress = 0.0,
    this.statusMessage,
  });

  DownloadState copyWith({
    bool? isDownloading,
    bool? cancelledDownloads,
    double? progress,
    String? statusMessage,
  }) {
    return DownloadState(
      isActive: isActive,
      isDownloading: isDownloading ?? this.isDownloading,
      cancelledDownloads: cancelledDownloads ?? this.cancelledDownloads,
      progress: progress ?? this.progress,
      statusMessage: statusMessage ?? this.statusMessage,
    );
  }
}
