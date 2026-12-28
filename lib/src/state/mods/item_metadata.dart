import 'dart:convert' show LineSplitter, Utf8Decoder, jsonDecode;
import 'dart:io' show File;

import 'package:flutter/material.dart' show debugPrint;
import 'package:tts_mod_vault/src/state/mods/mod_model.dart' show ModTypeEnum;

final _saveNameRegex = RegExp(r'"SaveName"\s*:\s*"((?:[^"\\]|\\.)*)"');

/// Reads the name and the date of an item. This only reads as much of the file
/// as necessary.
Future<Map<String, String?>> extractInitialModMetadata(
  String jsonPath,
  String jsonFileName,
  ModTypeEnum modType,
) async {
  final file = File(jsonPath);

  String? saveName;
  String? dateTimeStamp;
  const chunkSize = 10;

  await for (final chunk in _readFileInChunks(file, chunkSize)) {
    if (modType == ModTypeEnum.savedObject) {
      saveName = jsonFileName;
    } else {
      // Try to extract data from current chunk
      saveName ??= extractSaveName(chunk);
    }
    dateTimeStamp ??= extractDateTimeStampFromString(chunk);

    // If we found both, we can stop
    if (saveName != null && dateTimeStamp != null) {
      break;
    }
  }

  return {
    'saveName': saveName ?? jsonFileName,
    'dateTimeStamp': dateTimeStamp,
  };
}

/// Like [File.openRead], which never ends when the disk reports an error.
Stream<List<int>> _readBytes(File file) async* {
  const blockSize = 64 * 1024;
  final openFile = await file.open();
  try {
    var block = await openFile.read(blockSize);
    while (block.isNotEmpty) {
      yield block;
      block = await openFile.read(blockSize);
    }
  } finally {
    await openFile.close();
  }
}

Stream<String> _readFileInChunks(File file, int linesPerChunk) async* {
  final lines = <String>[];
  int lineCount = 0;

  await for (final line in _readBytes(file)
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())) {
    lines.add(line);
    lineCount++;

    // When we reach chunk size, yield the chunk and reset
    if (lineCount % linesPerChunk == 0) {
      yield lines.join('\n');
      lines.clear();
    }
  }

  // Yield any remaining lines
  if (lines.isNotEmpty) {
    yield lines.join('\n');
  }
}

/// Returns the name of the mod or save in [jsonString], or null.
String? extractSaveName(String jsonString) {
  final name = _saveNameRegex.firstMatch(jsonString)?.group(1);
  if (name == null) return null;

  try {
    final decoded = jsonDecode('"$name"') as String;
    return decoded.replaceAll(RegExp(r'[\x00-\x1F]+'), ' ');
  } on FormatException {
    return name;
  }
}

String? extractDateTimeStampFromString(String jsonString) {
  try {
    // First, check for "EpochTime": value pattern (numeric, already in Unix timestamp format)
    final epochRegex = RegExp(r'"EpochTime"\s*:\s*(\d+)');
    final epochMatch = epochRegex.firstMatch(jsonString);
    if (epochMatch != null) {
      final epochValue = epochMatch.group(1);
      if (epochValue != null && epochValue.isNotEmpty) {
        return epochValue; // Already a Unix timestamp, return as-is
      }
    }

    // Fallback: Look for "Date":"value" pattern and convert to Unix timestamp
    final dateRegex = RegExp(r'"Date"\s*:\s*"([^"]*)"');
    final dateMatch = dateRegex.firstMatch(jsonString);
    if (dateMatch != null) {
      final dateValue = dateMatch.group(1);
      if (dateValue != null && dateValue.isNotEmpty) {
        return _dateTimeToUnixTimestampSync(dateValue);
      }
    }
  } catch (e) {
    debugPrint('extractDateTimeStampFromString error: $e');
  }

  return null;
}

/// A date as the game writes it, which depends on the language of the system.
final _dateRegex = RegExp(
  r'^(\d{1,4})([/.-])(\d{1,2})\2(\d{1,4})\.?,?\s+'
  r'(\d{1,2})[:.](\d{2})(?:[:.](\d{2}))?\s*([AP]M)?$',
  caseSensitive: false,
);

String? _dateTimeToUnixTimestampSync(String dateValue) {
  final match = _dateRegex.firstMatch(dateValue.trim());
  if (match == null) return null;

  final [first, second, third, hour, minute] = [
    for (final group in [1, 3, 4, 5, 6]) int.parse(match.group(group)!)
  ];
  final time = (
    _to24Hours(hour, match.group(8)),
    minute,
    int.parse(match.group(7) ?? '0'),
  );
  final monthFirst = _createDate(third, first, second, time);
  final dayFirst = _createDate(third, second, first, time);

  // Only US dates start with the month, and those have slashes
  final dateTime = match.group(1)!.length == 4
      ? _createDate(first, second, third, time)
      : match.group(2) == '/'
          ? monthFirst ?? dayFirst
          : dayFirst ?? monthFirst;

  return dateTime == null
      ? null
      : (dateTime.millisecondsSinceEpoch ~/ 1000).toString();
}

int _to24Hours(int hour, String? amOrPm) => switch (amOrPm?.toUpperCase()) {
      'AM' => hour == 12 ? 0 : hour,
      'PM' => hour == 12 ? 12 : hour + 12,
      _ => hour,
    };

/// Returns null if there is no such date.
DateTime? _createDate(
    int year, int month, int day, (int hour, int minute, int second) time) {
  const firstYear = 1000;
  final (hour, minute, second) = time;
  final isValid = year >= firstYear &&
      month >= 1 &&
      month <= DateTime.monthsPerYear &&
      day >= 1 &&
      day <= DateTime(year, month + 1, 0).day &&
      hour < Duration.hoursPerDay &&
      minute < Duration.minutesPerHour &&
      second < Duration.secondsPerMinute;
  return isValid ? DateTime(year, month, day, hour, minute, second) : null;
}
