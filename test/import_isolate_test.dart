import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/state/backup/import_isolate.dart';
import 'package:tts_mod_vault/src/state/directories/directories_state.dart';
import 'package:tts_mod_vault/src/utils.dart';

final directories =
    DirectoriesState.fromDirs('/tts/Mods', '/tts/Custom Saves', '/backups');

String? target(String name, {String? json, String? jsonFolder}) {
  final entry = parseBackupEntry(name, 'Custom Saves');
  if (entry == null) return null;
  final jsonEntry =
      json == null ? null : parseBackupEntry(json, 'Custom Saves');
  return getImportTarget(entry, directories, jsonEntry, jsonFolder);
}

void main() {
  final targets = {
    'Mods/Workshop/1.json': '/tts/Mods/Workshop/1.json',
    'Mods/Workshop/Sub/1.json': '/tts/Mods/Workshop/Sub/1.json',
    'Mods/AssetBundles/a.unity3d': '/tts/Mods/Assetbundles/a.unity3d',
    'Mods/PDF/a.PDF': '/tts/Mods/PDF/a.PDF',
    'Mods/Images/noextension': '/tts/Mods/Images/noextension',
    'Saves/TS_Save_1.json': '/tts/Custom Saves/TS_Save_1.json',
    'Saves/Images/TS_Save_1.json': '/tts/Custom Saves/Images/TS_Save_1.json',
    // Written by older versions
    r'Mods\Images\a.png': '/tts/Mods/Images/a.png',
    'Custom Saves/TS_Save_1.json': '/tts/Custom Saves/TS_Save_1.json',
    'Other Saves/TS_Save_1.json': '/tts/Custom Saves/TS_Save_1.json',
    'Other Mods/Audio/a.mp3': '/tts/Mods/Audio/a.mp3',
    // Not part of a backup
    'Mods/Images': null,
    'Mods/Images/a.exe': null,
    'Mods/Workshop/a.exe': null,
    'Mods/Other/a.png': null,
    'Saves/a.lnk': null,
    'readme.json': null,
  };
  for (final MapEntry(key: name, value: path) in targets.entries) {
    test('restores $name to $path', () {
      expect(target(name), path == null ? null : p.normalize(path));
    });
  }

  for (final name in ['C:/a.json', r'C:\a.json', '../a.json', '/a/b.json']) {
    test('rejects $name', () {
      expect(() => target(name), throwsFormatException);
    });
  }

  test('only the JSON file and its image follow a moved mod', () {
    const json = 'Mods/Workshop/Old/1.json';
    String? moved(String name) =>
        target(name, json: json, jsonFolder: '/tts/Mods/Workshop/New');

    expect(moved(json), p.normalize('/tts/Mods/Workshop/New/1.json'));
    expect(moved('Mods/Workshop/Old/1.png'),
        p.normalize('/tts/Mods/Workshop/New/1.png'));
    expect(moved('Mods/Images/a.png'), p.normalize('/tts/Mods/Images/a.png'));
  });

  testWidgets('AUDIT-033 a file of an unknown type is not opened',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openFile(context, '/tts/Mods/Images/tool.exe'),
            child: const Text('Open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pump();

    expect(find.textContaining('tool.exe'), findsOneWidget);
  });
}
