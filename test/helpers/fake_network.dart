import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bson/bson.dart' show BsonCodec;
import 'package:flutter_test/flutter_test.dart';

import 'test_env.dart';
import 'test_server.dart';

typedef RequestHandler = FutureOr<void> Function(HttpRequest request);

/// Sends every connection of the app, whatever the host, to a server on this
/// computer. It answers for the Steam Workshop; [onAsset] answers for all other
/// addresses.
class FakeNetwork {
  final TestServer server;

  /// The hosts that were contacted, with `direct` or `proxy`.
  final List<String> connections = [];

  /// The JSON content of every Workshop mod.
  Map<String, dynamic> modContent = {'SaveName': 'Mod', 'ObjectStates': []};

  /// Holds back answers of the Workshop while it isn't completed.
  Completer<void>? steamGate;

  /// Workshop IDs that the Workshop doesn't know.
  final Set<String> missingMods = {};

  FakeNetwork._(this.server);

  static Future<FakeNetwork> start(RequestHandler onAsset) async {
    late final FakeNetwork network;
    network = FakeNetwork._(await TestServer.start(
        (request) => network._handle(request, onAsset)));
    HttpOverrides.global = _Redirect(network);
    addTearDown(() => HttpOverrides.global = null);
    return network;
  }

  Future<void> _handle(HttpRequest request, RequestHandler onAsset) async {
    switch (request.uri.path) {
      case '/ISteamRemoteStorage/GetPublishedFileDetails/v1/':
        final body = await utf8.decodeStream(request);
        await steamGate?.future;
        final id = Uri.splitQueryString(body)['publishedfileids[0]'];
        if (missingMods.contains(id)) {
          request.response.statusCode = HttpStatus.notFound;
          return;
        }
        request.response.write(jsonEncode({
          'response': {
            'publishedfiledetails': [
              {
                'publishedfileid': id,
                'consumer_app_id': 286160,
                'file_url': 'http://files.example.com/bson',
                'preview_url': null,
                'time_updated': 9999999999,
                'title': 'New title',
              }
            ]
          }
        }));
      case '/bson':
        request.response.add(BsonCodec.serialize(modContent).byteList);
      default:
        await onAsset(request);
    }
  }
}

class _Redirect extends HttpOverrides {
  final FakeNetwork network;

  _Redirect(this.network);

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (uri, proxyHost, proxyPort) {
          network.connections
              .add('${uri.host} ${proxyHost == null ? 'direct' : 'proxy'}');
          return Socket.startConnect(
              InternetAddress.loopbackIPv4, network.server.port);
        };
}

void sendPng(HttpRequest request) => request.response.add(pngBytes);

extension DownloadTestEnv on TestEnv {
  /// The names and contents of the image files.
  Map<String, List<int>> get images => {
        for (final name in list('Mods/Images'))
          name: File(path('Mods/Images/$name')).readAsBytesSync(),
      };
}
