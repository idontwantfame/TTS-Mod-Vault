import 'dart:io' show File;

/// The asset URLs of a JSON file and the state of the file they were read from.
class CachedUrls {
  final Map<String, String> urls;
  final String fileStamp;

  const CachedUrls(this.urls, this.fileStamp);
}

/// Changes whenever the file at [path] is written. The date inside a JSON file
/// doesn't, because this app and other tools leave it alone.
Future<String> getFileStamp(String path) async {
  final stat = await File(path).stat();
  return '${stat.modified.millisecondsSinceEpoch}|${stat.size}';
}
