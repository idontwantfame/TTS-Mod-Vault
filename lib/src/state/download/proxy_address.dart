/// The address of an HTTP proxy.
class ProxyAddress {
  /// `user:password`, never shown or logged.
  final String? _credentials;

  /// `host:port`
  final String _hostAndPort;

  const ProxyAddress._(this._credentials, this._hostAndPort);

  static final _pattern = RegExp(
    r'^(?:([a-z][a-z0-9+.-]*)://)?(?:([^@/\s]*)@)?([^@/\s;]+:\d+)/*$',
    caseSensitive: false,
  );

  /// `HttpClient` refuses anything else with an error that contains the
  /// password. A semicolon would start the next proxy in its list.
  static final _credentialsPattern = RegExp(r'^[^:;]+:[^;]+$');

  /// Returns null if [text] is empty. Throws a [FormatException] with a message
  /// for the user if it isn't the address of an HTTP proxy.
  static ProxyAddress? parse(String text) {
    final address = text.trim();
    if (address.isEmpty) return null;

    if (address.toLowerCase().startsWith('socks')) {
      throw const FormatException(
          'SOCKS proxies are not supported. Enter the address of an HTTP proxy');
    }

    final match = _pattern.firstMatch(address);
    final scheme = match?.group(1)?.toLowerCase() ?? 'http';
    if (match == null || (scheme != 'http' && scheme != 'https')) {
      throw const FormatException(
          'Enter the proxy as host:port or http://host:port');
    }
    final credentials = match.group(2);
    if (credentials != null && !_credentialsPattern.hasMatch(credentials)) {
      throw const FormatException('Enter the user name and the password of the '
          'proxy as user:password@host:port, without semicolons');
    }
    return ProxyAddress._(credentials, match.group(3)!);
  }

  /// The value that `HttpClient.findProxy` expects.
  String get findProxyResult => _credentials == null
      ? 'PROXY $_hostAndPort'
      : 'PROXY $_credentials@$_hostAndPort';

  @override
  String toString() => _hostAndPort;
}

/// Returns what is wrong with the proxy address [text], or null.
String? findProxyError(String text) {
  try {
    ProxyAddress.parse(text);
    return null;
  } on FormatException catch (e) {
    return e.message;
  }
}
