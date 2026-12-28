import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart';
import 'package:tts_mod_vault/src/state/provider.dart';

import 'test_env.dart';

const newUrl = 'https://z.example.com/new';

extension UrlTestEnv on TestEnv {
  Future<void> replaceUrl(String mod, String oldUrl,
      {String to = newUrl, bool renameFile = true}) {
    final selectedMod = this.mod(mod);
    return container.read(modsProvider.notifier).updateModAsset(
          selectedMod: selectedMod,
          oldAsset: selectedMod.getAllAssets().firstWhere((a) => a.url == oldUrl),
          assetType: AssetTypeEnum.image,
          newAssetUrl: to,
          renameFile: renameFile,
        );
  }

  Future<void> updatePrefix(String mod, String oldPrefix, String newPrefix) =>
      container.read(modsProvider.notifier).updateUrlPrefixes(
          this.mod(mod), oldPrefix.split('|'), newPrefix, true);

  List<String> urlsIn(String json) => [
        for (final object in readJson(json)['ObjectStates'] as List)
          (object as Map)['CustomImage']['ImageURL'] as String,
      ];
}
