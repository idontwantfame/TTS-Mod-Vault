import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show BindingBase;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart' show Hive;
import 'package:hooks_riverpod/hooks_riverpod.dart' show ProviderContainer;
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show Mod;
import 'package:tts_mod_vault/src/state/provider.dart';
import 'package:tts_mod_vault/src/state/settings/settings_state.dart'
    show SettingsState;
import 'package:tts_mod_vault/src/state/storage/storage.dart' show Storage;

const oldHost = 'http://cloud-3.steamusercontent.com/';
const newHost = 'https://steamusercontent-a.akamaihd.net/';

/// The name Tabletop Simulator gives a cached file: the URL without
/// punctuation, in its original case.
String ttsName(String url) => url.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');

/// Mod content that uses [urls] as images.
Map<String, dynamic> withImages(List<String> urls) => {
      'ObjectStates': [
        for (final url in urls)
          {
            'CustomImage': {'ImageURL': url}
          },
      ],
    };

/// Stores the data in the folder of the current [TestEnv], never in the real
/// documents folder of the user.
class TestStorage extends Storage {
  @override
  Future<void> initializeFolder() async {}
}

/// Waits for [future] while a test ends. What the interface of a widget test
/// started, such as writing to the storage, only goes on when the binding is
/// told to.
Future<void> _finish(Future<void> future) async {
  var isDone = false;
  final result = future.whenComplete(() => isDone = true)..ignore();
  while (!isDone) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    if (BindingBase.debugBindingType() == null) continue;
    final binding = TestWidgetsFlutterBinding.instance;
    if (binding.inTest) await binding.idle();
  }
  await result;
}

/// A temporary Tabletop Simulator folder and the app state that reads it.
/// Both are removed when the test ends.
class TestEnv {
  final Directory root;
  final ProviderContainer container;

  TestEnv._(this.root, this.container);

  static Future<TestEnv> create({
    Map<String, dynamic> settings = const {},
    String savesFolder = 'Saves',
  }) async {
    final root = Directory.systemTemp.createTempSync('tts_mod_vault_test');
    for (final folder in [
      'Mods/Workshop',
      'Mods/Images',
      'Mods/Models',
      'Mods/Assetbundles',
      'Mods/Audio',
      'Mods/PDF',
      '$savesFolder/Saved Objects',
      'Backups',
    ]) {
      Directory(p.join(root.path, folder)).createSync(recursive: true);
    }
    Hive.init(p.join(root.path, 'hive'));

    final container = ProviderContainer(
        overrides: [storageProvider.overrideWithValue(TestStorage())]);
    final env = TestEnv._(root, container);
    addTearDown(() async {
      container.dispose();
      await _finish(Hive.close());
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    final storage = container.read(storageProvider);
    await storage.initializeStorage();
    await container.read(backupCacheProvider).initialize();
    await container.read(settingsProvider.notifier).saveSettings(
        SettingsState.fromJson(
            {...SettingsState.defaultState().toJson(), ...settings}));
    await storage.saveModsDir(env.path('Mods'));
    await storage.saveSavesDir(env.path(savesFolder));
    await storage.saveBackupsDir(env.backups);
    container.read(directoriesProvider.notifier).initializeDirectories();
    await container.read(modsProvider.future);
    return env;
  }

  String path(String relative) => p.normalize(p.join(root.path, relative));

  String get backups => path('Backups');

  File file(String relative, [String content = 'x']) =>
      File(path(relative))
        ..createSync(recursive: true)
        ..writeAsStringSync(content);

  /// The cached image file for [url], named the way the game names it.
  File image(String url, [String content = 'x']) =>
      file('Mods/Images/${ttsName(url)}.png', content);

  File modJson(
    String relative,
    Map<String, dynamic> content, {
    String name = 'Name',
    String date = '',
    int? epoch,
  }) =>
      file(
        relative,
        const JsonEncoder.withIndent('  ').convert({
          'SaveName': name,
          if (epoch != null) 'EpochTime': epoch,
          'Date': date,
          ...content,
        }),
      );

  Map<String, dynamic> readJson(String relative) =>
      jsonDecode(File(path(relative)).readAsStringSync())
          as Map<String, dynamic>;

  Future<void> load() => container.read(modsProvider.notifier).loadModsData();

  List<Mod> get allMods => container.read(modsProvider.notifier).getAllMods();

  /// The loaded item whose path ends with [pathEnd], such as `A/Deck.json`.
  Mod mod(String pathEnd) => allMods.firstWhere(
      (m) => p.posix.joinAll(p.split(m.jsonFilePath)).endsWith(pathEnd));

  List<String> get logs =>
      container.read(logProvider).map((e) => e.fullLogLine).toList();

  /// File names in [relative], sorted.
  List<String> list(String relative) => Directory(path(relative))
      .listSync()
      .whereType<File>()
      .map((f) => p.basename(f.path))
      .toList()
    ..sort();
}

/// Entry names and contents of the archive at [path].
Map<String, String> readZip(String path) => {
      for (final file
          in ZipDecoder().decodeBytes(File(path).readAsBytesSync()).files)
        file.name: utf8.decode(file.content as List<int>, allowMalformed: true),
    };

/// Writes an archive with [entries] (name to content) and returns its path.
String writeZip(String path, Map<String, String> entries) {
  final archive = Archive();
  for (final entry in entries.entries) {
    final bytes = utf8.encode(entry.value);
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(ZipEncoder().encode(archive));
  return path;
}
