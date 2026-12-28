import 'dart:io' show File;

import 'package:tts_mod_vault/src/state/mods/cached_urls.dart' show CachedUrls;
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart' show readUrls;
import 'package:tts_mod_vault/src/utils/asset_url_editor.dart'
    show getUrlForms, replaceExactUrl;
import 'package:tts_mod_vault/src/utils/safe_file_writer.dart'
    show editTextFile;

class UpdateUrlPrefixesParams {
  final String modJsonFilePath;
  final List<String> oldPrefixes;
  final String newPrefix;
  final bool renameFile;
  final Map<String, String?> assets;

  UpdateUrlPrefixesParams(
    this.modJsonFilePath,
    this.oldPrefixes,
    this.newPrefix,
    this.renameFile,
    this.assets,
  );
}

class UpdateUrlPrefixesResult {
  /// The asset URLs of the changed file. Null when nothing was updated.
  final CachedUrls? urls;

  /// The new URLs of the asset files, by their current path.
  final Map<String, Set<String>> newUrlsByPath;

  const UpdateUrlPrefixesResult({
    this.urls,
    this.newUrlsByPath = const {},
  });

  bool get updated => urls != null;
}

/// Replaces URL prefixes in a JSON file. Renaming the asset files is left to the
/// caller, see [UpdateUrlPrefixesResult.newUrlsByPath].
Future<UpdateUrlPrefixesResult> updateUrlPrefixesFilesIsolate(
  UpdateUrlPrefixesParams params,
) async {
  final newUrlsByPath = <String, Set<String>>{};
  final file = File(params.modJsonFilePath);

  final updated = await editTextFile(file, (text) {
    var jsonString = _replaceSteamHost(text, params);

    for (final MapEntry(key: url, value: filePath) in params.assets.entries) {
      final newUrl = _getUrlWithNewPrefix(url, params);
      if (newUrl == null) continue;

      final newJsonString = _replaceAllForms(jsonString, url, newUrl);
      if (newJsonString == jsonString) continue;

      jsonString = newJsonString;
      if (params.renameFile && filePath != null) {
        newUrlsByPath.putIfAbsent(filePath, () => {}).add(newUrl);
      }
    }
    return jsonString;
  });
  if (!updated) return const UpdateUrlPrefixesResult();

  return UpdateUrlPrefixesResult(
    urls: await readUrls(file.path),
    newUrlsByPath: newUrlsByPath,
  );
}

/// Replaces the old Steam host name everywhere in the file, if that is what the
/// user asked for. Both names stand for the same file.
String _replaceSteamHost(String jsonString, UpdateUrlPrefixesParams params) {
  if (!params.newPrefix.contains('https://steamusercontent-a.akamaihd.net')) {
    return jsonString;
  }
  return params.oldPrefixes
      .where((prefix) => prefix.contains('http://cloud-3.steamusercontent.com'))
      .fold(jsonString,
          (text, prefix) => text.replaceAll(prefix, params.newPrefix));
}

/// Returns null when no form of [url] has one of the old prefixes.
String? _getUrlWithNewPrefix(String url, UpdateUrlPrefixesParams params) {
  for (final form in getUrlForms(url)) {
    for (final oldPrefix in params.oldPrefixes) {
      if (oldPrefix.isNotEmpty && form.startsWith(oldPrefix)) {
        return form.replaceFirst(oldPrefix, params.newPrefix);
      }
    }
  }
  return null;
}

String _replaceAllForms(String jsonString, String oldUrl, String newUrl) =>
    getUrlForms(oldUrl)
        .fold(jsonString, (text, form) => replaceExactUrl(text, form, newUrl));

/// Replaces [oldUrl] in the JSON file at [jsonFilePath]. Returns false if the
/// file doesn't contain it.
Future<bool> replaceUrlInJsonFile(
  String jsonFilePath,
  String oldUrl,
  String newUrl,
) =>
    editTextFile(
        File(jsonFilePath), (text) => _replaceAllForms(text, oldUrl, newUrl));
