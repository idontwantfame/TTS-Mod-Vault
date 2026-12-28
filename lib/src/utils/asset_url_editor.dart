import 'package:tts_mod_vault/src/utils.dart'
    show newSteamUserContentUrl, oldCloudUrl;

// Characters that could end the URL or break the JSON file or Lua script that
// it is written to
final _forbiddenInUrl = RegExp(r'''[\s\x00-\x1F"'\\{}<>]''');

/// Returns why [url] can't be used as the URL of an asset, or null if it can.
String? findAssetUrlError(String url) =>
    findUrlPrefixError(url) ??
    ((Uri.tryParse(url)?.host ?? '').isEmpty ? 'This is not a valid URL' : null);

/// Returns why URLs can't start with [prefix], or null if they can.
String? findUrlPrefixError(String prefix) {
  if (!prefix.startsWith('http://') && !prefix.startsWith('https://')) {
    return 'The URL must start with http:// or https://';
  }
  if (_forbiddenInUrl.hasMatch(prefix)) {
    return 'The URL must not contain spaces, quotes, backslashes or brackets';
  }
  return null;
}

/// The ways that the file of a mod can contain [url]. The app shows the old
/// Steam host name as the new one.
List<String> getUrlForms(String url) => [
      url,
      if (url.startsWith(newSteamUserContentUrl))
        url.replaceFirst(newSteamUserContentUrl, oldCloudUrl),
    ];

/// Replaces [oldUrl] in [text] with [newUrl], but not where it is only a part of
/// a longer URL.
String replaceExactUrl(String text, String oldUrl, String newUrl) {
  // JSON may contain a slash as \/
  final url = RegExp.escape(oldUrl).replaceAll('/', r'\\*/');
  const start = r'(?:(?<![\w=/?&%])|(?<=\\[nrt]))';
  const end = r'''(?=["'\\{\s]|$)''';
  return text.replaceAll(RegExp('$start$url$end'), newUrl);
}
