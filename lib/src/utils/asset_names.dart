import 'package:mime/mime.dart' show lookupMimeType;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;

const oldCloudUrl = "http://cloud-3.steamusercontent.com/";
const newSteamUserContentUrl = "https://steamusercontent-a.akamaihd.net/";

final _nonAlphanumericRegex = RegExp(r'[^a-zA-Z0-9]');

String getFileNameFromURL(String url) {
  return getAssetFileNameFromURL(url).toLowerCase();
}

/// The name, without extension, that Tabletop Simulator gives the file of the
/// asset at [url]. Use [getAssetKeyFromURL] to compare assets.
String getAssetFileNameFromURL(String url) =>
    url.replaceAll(_nonAlphanumericRegex, '');

/// Whether the host of [url] is one of [domains] or a subdomain. A domain can
/// also be entered without its ending, for example `imgur`.
bool isUrlOfDomains(String url, List<String> domains) {
  if (domains.isEmpty) return false;

  final host = Uri.tryParse(url.contains('://') ? url : 'https://$url')?.host;
  return host != null &&
      domains.map((domain) => domain.trim().toLowerCase()).any(
          (domain) => domain.isNotEmpty && '.$host.'.contains('.$domain.'));
}

String getFileNameFromPath(String path) {
  return p.basenameWithoutExtension(path);
}

/// The key that identifies the asset behind [url]. The old and the new Steam
/// host name give the same key.
String getAssetKeyFromURL(String url) =>
    _withNewHostName(getFileNameFromURL(url));

/// The key of the asset stored at [path]. It matches [getAssetKeyFromURL] for
/// the asset's URL, however the file name is written.
String getAssetKeyFromPath(String path) =>
    _withNewHostName(p.basenameWithoutExtension(path).toLowerCase());

String _withNewHostName(String assetKey) {
  final oldHostKey = getFileNameFromURL(oldCloudUrl);
  return assetKey.startsWith(oldHostKey)
      ? getFileNameFromURL(newSteamUserContentUrl) +
          assetKey.substring(oldHostKey.length)
      : assetKey;
}

String getExtensionByType(
  AssetTypeEnum type, [
  String filePath = '',
  List<int>? bytes,
]) {
  switch (type) {
    case AssetTypeEnum.assetBundle:
      return '.unity3d';

    case AssetTypeEnum.audio:
      {
        final mimeType = lookupMimeType(filePath, headerBytes: bytes);

        switch (mimeType) {
          case 'audio/ogg':
          case 'audio/vorbis':
            return '.ogg';

          case 'audio/wav':
          case 'audio/vnd.wave':
            return '.wav';

          case 'video/ogg':
          case 'video/ogv':
            return '.ogv';

          case 'audio/mpeg':
          default:
            return '.mp3';
        }
      }

    case AssetTypeEnum.image:
      {
        final mimeType = lookupMimeType(filePath, headerBytes: bytes);

        switch (mimeType) {
          // Unsupported by TTS 14.0
          case 'image/gif':
            return '.gif';

          case 'image/bmp':
          case 'image/x-windows-bmp':
            return '.bmp';

          case 'image/svg+xml':
            return '.svg';

          case 'image/tiff':
            return '.tiff';

          case 'image/x-icon':
            return '.ico';

          case 'image/avif':
            return '.avif';

          // Supported by TTS 14.0
          case 'image/jpeg':
            return '.jpg';

          case 'image/webp':
            return '.webp';

          case 'image/png':
          default:
            return '.png';
        }
      }

    case AssetTypeEnum.model:
      return '.obj';

    case AssetTypeEnum.pdf:
      return '.PDF';
  }
}
