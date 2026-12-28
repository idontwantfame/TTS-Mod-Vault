import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/utils/zip_central_directory_reader.dart';

const _fiveGigabytes = 5 * 1024 * 1024 * 1024;
const _inExtraField = 0xFFFFFFFF;

/// The end of an archive: a central directory with one entry called `a`, and the
/// end record. The files themselves are left out.
Future<String> writeDirectory({
  required int size,
  List<int> extraField = const [],
  int? declaredDirectorySize,
}) async {
  final entry = ByteData(46)
    ..setUint32(0, 0x02014b50, Endian.little)
    ..setUint32(24, size, Endian.little)
    ..setUint16(28, 1, Endian.little)
    ..setUint16(30, extraField.length, Endian.little);
  final directory = [...entry.buffer.asUint8List(), 'a'.codeUnitAt(0), ...extraField];
  final end = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, 1, Endian.little)
    ..setUint16(10, 1, Endian.little)
    ..setUint32(12, declaredDirectorySize ?? directory.length, Endian.little);

  final folder = Directory.systemTemp.createTempSync('zip');
  addTearDown(() => folder.deleteSync(recursive: true));
  final file = File('${folder.path}/a.ttsmod')
    ..writeAsBytesSync([...directory, ...end.buffer.asUint8List()]);
  return file.path;
}

List<int> _field(int id, List<int> values) {
  final data = ByteData(4 + values.length * 8)
    ..setUint16(0, id, Endian.little)
    ..setUint16(2, values.length * 8, Endian.little);
  for (final (i, value) in values.indexed) {
    data.setUint64(4 + i * 8, value, Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  test('reads the size of a normal entry', () async {
    final path = await writeDirectory(size: 7);

    final entries = await ZipCentralDirectoryReader.readEntries(path);

    expect(entries.single.name, 'a');
    expect(entries.single.uncompressedSize, 7);
  });

  test('review: reads sizes over 4 GB, which are in an extra field', () async {
    final path = await writeDirectory(size: _inExtraField, extraField: [
      ..._field(0x5455, [1]),
      ..._field(0x0001, [_fiveGigabytes, 1, 2]),
    ]);

    final entries = await ZipCentralDirectoryReader.readEntries(path);

    expect(entries.single.uncompressedSize, _fiveGigabytes);
  });

  test('review: a cut-off extra field is not read past its end', () async {
    final path = await writeDirectory(
        size: _inExtraField, extraField: _field(0x0001, [1]).sublist(0, 9));

    final entries = await ZipCentralDirectoryReader.readEntries(path);

    expect(entries.single.uncompressedSize, _inExtraField);
  });

  test('review: a directory that is larger than the file is not read',
      () async {
    final path = await writeDirectory(size: 7, declaredDirectorySize: 1 << 31);

    expect(await ZipCentralDirectoryReader.readEntries(path), isEmpty);
  });
}
