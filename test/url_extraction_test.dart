import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/mods/mods_isolates.dart';

void main() {
  const url = 'https://i.example.com/a.obj';

  test('finds links in plain JSON', () {
    expect(extractUrlsFromJsonString('{"MeshURL": "$url"}'), {url: 'MeshURL'});
  });

  test('ignores empty links and local files', () {
    expect(
        extractUrlsFromJsonString(
            '{"MeshURL": "", "ImageURL": "file:///C:/a.png"}'),
        isEmpty);
  });

  test('AUDIT-015 finds links in JSON stored as text at any depth', () {
    var text = jsonEncode({'MeshURL': url});
    for (var depth = 1; depth <= 3; depth++) {
      text = jsonEncode({'LuaScriptState': text});

      expect(extractUrlsFromJsonString(text), {url: 'MeshURL'},
          reason: 'depth $depth');
    }
  });

  test('AUDIT-015 finds Lua assignments with either kind of quote', () {
    final text = jsonEncode({
      'LuaScript': 'params = {MeshURL = "$url", '
          "ImageURL = 'https://i.example.com/b.png'}"
    });

    expect(extractUrlsFromJsonString(text),
        {url: 'MeshURL', 'https://i.example.com/b.png': 'ImageURL'});
  });

  test('AUDIT-015 finds Lua table keys in brackets', () {
    final text = jsonEncode({
      'LuaScript': '''params = {["MeshURL"] = "$url", '''
          '''['ImageURL'] = 'https://i.example.com/b.png'}'''
    });

    expect(extractUrlsFromJsonString(text),
        {url: 'MeshURL', 'https://i.example.com/b.png': 'ImageURL'});
  });

  test('keeps every language of a localised link', () {
    final urls = extractUrlsFromJsonString(
        '{"ImageURL": "{en}https://a.example.com/x{fr}https://b.example.com/y"}');

    expect(urls.keys, ['https://a.example.com/x', 'https://b.example.com/y']);
  });
}
