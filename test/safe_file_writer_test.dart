import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tts_mod_vault/src/utils/safe_file_writer.dart';

void main() {
  late Directory folder;
  late File file;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('safe_file_writer_test');
    file = File(p.join(folder.path, 'save.json'))..writeAsStringSync('old');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  List<String> names() =>
      folder.listSync().map((f) => p.basename(f.path)).toList()..sort();

  test('writes the new content and keeps the old one as a copy', () async {
    expect(await editTextFile(file, (text) => '$text + new'), isTrue);

    expect(file.readAsStringSync(), 'old + new');
    expect(File('${file.path}.bak').readAsStringSync(), 'old');
    expect(names(), ['save.json', 'save.json.bak']);
  });

  test('does not touch the file when nothing changes', () async {
    expect(await editTextFile(file, (text) => text), isFalse);

    expect(names(), ['save.json']);
  });

  test('AUDIT-011 keeps changes that another program makes meanwhile',
      () async {
    await expectLater(
      editTextFile(file, (text) {
        file
          ..writeAsStringSync('saved by the game')
          ..setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
        return 'new';
      }),
      throwsA(isA<FileChangedException>()),
    );

    expect(file.readAsStringSync(), 'saved by the game');
    expect(names(), ['save.json']);
  });

  test('AUDIT-011 keeps the file when the new content cannot be written',
      () async {
    Directory('${file.path}.tmp').createSync();

    await expectLater(editTextFile(file, (text) => 'new'),
        throwsA(isA<FileSystemException>()));

    expect(file.readAsStringSync(), 'old');
  });

  test('creates a file that does not exist yet', () async {
    final created = File(p.join(folder.path, 'new.json'));

    await replaceFileSafely(created, 'content');

    expect(created.readAsStringSync(), 'content');
    expect(names(), ['new.json', 'save.json']);
  });

  test('a link keeps pointing to the changed file', () async {
    final link = Link(p.join(folder.path, 'link.json'))
      ..createSync(file.path);

    await editTextFile(File(link.path), (text) => 'new');

    expect(link.existsSync(), isTrue);
    expect(file.readAsStringSync(), 'new');
  }, testOn: '!windows');
}
