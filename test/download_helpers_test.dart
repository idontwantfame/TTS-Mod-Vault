import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_mod_vault/src/state/download/asset_content.dart';
import 'package:tts_mod_vault/src/state/download/http_client.dart';
import 'package:tts_mod_vault/src/state/download/proxy_address.dart';
import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart';
import 'package:tts_mod_vault/src/utils.dart';
import 'package:tts_mod_vault/src/utils/version.dart';

import 'helpers/test_server.dart';

void main() {
  group('canBeAsset', () {
    const htmlPage = '<!doctype html><title>Gone</title>';

    test('accepts the content of each type', () {
      final unityHeader = [...utf8.encode('UnityFS'), 0, 0, 0, 7];

      expect(canBeAsset(AssetTypeEnum.assetBundle, unityHeader), isTrue);
      expect(
          canBeAsset(AssetTypeEnum.audio, [0xFF, 0xFB, 0x90, 0x00]), isTrue);
      expect(canBeAsset(AssetTypeEnum.image, pngBytes), isTrue);
      expect(
          canBeAsset(AssetTypeEnum.image,
              utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"/>')),
          isTrue);
      expect(
          canBeAsset(AssetTypeEnum.model,
              utf8.encode('# Blender\nmtllib a.mtl\no Cube\nv 1.0 1.0 -1.0\n')),
          isTrue);
      expect(canBeAsset(AssetTypeEnum.pdf, utf8.encode('%PDF-1.7\n1 0 obj')),
          isTrue);
    });

    for (final type in AssetTypeEnum.values) {
      test('refuses pages, messages and empty files as ${type.label}', () {
        for (final text in ['', htmlPage, '{"ok": false}', 'Not Found']) {
          expect(canBeAsset(type, utf8.encode(text)), isFalse, reason: text);
        }
      });
    }
  });

  group('ProxyAddress', () {
    test('accepts addresses with and without scheme', () {
      for (final text in [
        'host:3128',
        'http://host:3128',
        'HTTPS://host:3128/',
        '  host:3128 ',
      ]) {
        expect(ProxyAddress.parse(text)?.findProxyResult, 'PROXY host:3128');
      }
      expect(ProxyAddress.parse(' '), isNull);
    });

    test('passes credentials on, but never shows them', () {
      final proxy = ProxyAddress.parse('http://me:secret@host:1')!;

      expect(proxy.findProxyResult, 'PROXY me:secret@host:1');
      expect('$proxy', 'host:1');
    });

    test('explains what is wrong', () {
      expect(findProxyError('socks5://host:1'), contains('SOCKS'));
      expect(findProxyError('http://host'), contains('host:port'));
      expect(findProxyError('ftp://host:1'), contains('host:port'));
      expect(findProxyError('host:1'), isNull);
      expect(findProxyError(''), isNull);
    });
  });

  group('requests that failed', () {
    final options = RequestOptions(path: 'http://host/a');
    Response<dynamic> answer(int status, [String? retryAfter]) => Response(
          requestOptions: options,
          statusCode: status,
          headers: Headers.fromMap({
            if (retryAfter != null) 'retry-after': [retryAfter],
          }),
        );
    DioException error(Object cause) =>
        DioException(requestOptions: options, error: cause);

    test('are only repeated if that can help', () {
      bool isTransient(int status) => isTransientError(
          DioException(requestOptions: options, response: answer(status)));

      expect([500, 503, 429, 408].every(isTransient), isTrue);
      expect([400, 403, 404].any(isTransient), isFalse);
      expect(isTransientError(error(const HttpException('closed'))), isTrue);
      expect(isTransientError(error(const SocketException('reset'))), isTrue);
      expect(isTransientError(error(const FileSystemException('disk full'))),
          isFalse);
    });

    test('wait as long as the server asks for, but not too long', () {
      final inTenSeconds =
          HttpDate.format(DateTime.now().add(const Duration(seconds: 10)));

      expect(getRetryDelay(answer(429, '7'), 1), const Duration(seconds: 7));
      expect(getRetryDelay(answer(429, '9999'), 1), const Duration(minutes: 1));
      expect(getRetryDelay(answer(429, '-5'), 1), Duration.zero);
      expect(getRetryDelay(answer(503, inTenSeconds), 1).inSeconds,
          inInclusiveRange(7, 10));
      expect(getRetryDelay(answer(503, 'soon'), 3), const Duration(seconds: 4));
      expect(getRetryDelay(null, 1), const Duration(seconds: 1));
    });

    test('are described by their cause', () {
      expect(describeRequestError(error(const FormatException('Bad proxy'))),
          'Bad proxy');
      expect(
          describeRequestError(DioException(
              requestOptions: options, response: answer(404))),
          'HTTP 404');
    });
  });

  group('names and domains', () {
    test('file names keep their case, keys do not', () {
      expect(getAssetFileNameFromURL('http://a.B/C_d'), 'httpaBCd');
      expect(getFileNameFromURL('http://a.B/C_d'), 'httpabcd');
    });

    test('domains match with their subdomains', () {
      bool matches(String url, String domain) => isUrlOfDomains(url, [domain]);

      expect(matches('http://imgur.com/a', 'imgur.com'), isTrue);
      expect(matches('http://i.Imgur.com/a', 'IMGUR.com '), isTrue);
      expect(matches('i.imgur.com/a', 'imgur.com'), isTrue);
      expect(matches('http://i.imgur.com/a', 'imgur'), isTrue);
      expect(matches('http://notimgur.com/a', 'imgur.com'), isFalse);
      expect(matches('http://a.com/imgur.com', 'imgur.com'), isFalse);
      expect(matches('http://a.com/', ''), isFalse);
    });
  });

  test('AUDIT-056 versions are compared by number and label', () {
    for (final (current, latest) in [
      ('3.5.3', '3.5.4'),
      ('3.5.9', '3.5.10'),
      ('3.5.3', 'v3.6'),
      ('3.6.0-beta', '3.6.0'),
      ('3.6.0-beta.9', '3.6.0-beta.10'),
      ('3.5.3+1', '4.0.0'),
    ]) {
      expect(isNewerVersion(current, latest), isTrue,
          reason: '$latest > $current');
      expect(isNewerVersion(latest, current), isFalse,
          reason: '$current < $latest');
    }
    expect(isNewerVersion('3.5.3', '3.5.3+2'), isFalse);
    expect(isNewerVersion('3.5.3', 'nightly'), isFalse);
  });
}
