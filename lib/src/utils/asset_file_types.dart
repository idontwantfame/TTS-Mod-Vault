import 'package:path/path.dart' as p show extension;

/// The types of files that Tabletop Simulator and this app store as assets.
const _assetFileExtensions = {
  // Images, and videos used as images
  '.png', '.jpg', '.jpeg', '.bmp', '.gif', '.webp', '.svg', '.tif', '.tiff',
  '.ico', '.avif', '.mp4', '.m4v', '.mov', '.webm', '.avi', '.wmv',
  // Audio
  '.mp3', '.ogg', '.ogv', '.wav', '.m4a', '.aac', '.flac',
  // Models, AssetBundles and documents
  '.obj', '.unity3d', '.pdf',
};

/// Whether [path] has the extension of an asset. Other files, for example
/// programs, must not be opened with the system's default handler.
bool isAssetFile(String path) =>
    _assetFileExtensions.contains(p.extension(path).toLowerCase());
