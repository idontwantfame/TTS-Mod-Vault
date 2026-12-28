import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The start of a PNG file, enough to be recognised as one.
const pngBytes = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4];

/// A web server on this computer that is stopped when the test ends.
class TestServer {
  final HttpServer _server;

  /// The paths that were requested, in order.
  final List<String> requests = [];

  TestServer._(this._server);

  static Future<TestServer> start(
      FutureOr<void> Function(HttpRequest request) handle) async {
    final server =
        TestServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    server._server.listen((request) async {
      server.requests.add(request.uri.path);
      try {
        await handle(request);
        await request.response.close();
      } on IOException {
        // The client closed the connection
      }
    });
    addTearDown(server.stop);
    return server;
  }

  int get port => _server.port;

  String url(String path) => 'http://127.0.0.1:${_server.port}/$path';

  Future<void> stop() => _server.close(force: true);
}
