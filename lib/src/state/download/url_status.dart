enum UrlStatus {
  live,

  /// The server answered, but not with an asset.
  invalid,

  /// There was no answer. The server may be gone, or this computer is offline.
  unreachable,
}

/// How checking all URLs of a mod ended.
enum UrlCheckOutcome { checked, cancelled, noAnswer }
