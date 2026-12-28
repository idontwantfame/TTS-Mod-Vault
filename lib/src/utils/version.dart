final _versionPattern = RegExp(r'^v?(\d+(?:\.\d+)*)(?:-([^+]+))?(?:\+.*)?$');

/// Whether version [latest] is newer than [current], for example `3.6.0` than
/// `3.6.0-beta` and `3.5.3`. False if one of them isn't a version.
bool isNewerVersion(String current, String latest) {
  final currentMatch = _versionPattern.firstMatch(current.trim());
  final latestMatch = _versionPattern.firstMatch(latest.trim());
  if (currentMatch == null || latestMatch == null) return false;

  final difference =
      _compareParts(latestMatch.group(1)!, currentMatch.group(1)!);
  if (difference != 0) return difference > 0;

  final currentLabel = currentMatch.group(2);
  final latestLabel = latestMatch.group(2);
  // A version with a label such as "beta" comes before the same one without it
  if (currentLabel == null) return false;
  if (latestLabel == null) return true;
  return _compareParts(latestLabel, currentLabel) > 0;
}

int _compareParts(String a, String b) {
  final aParts = a.split('.');
  final bParts = b.split('.');
  final length = aParts.length > bParts.length ? aParts.length : bParts.length;

  for (var i = 0; i < length; i++) {
    final aPart = i < aParts.length ? aParts[i] : '0';
    final bPart = i < bParts.length ? bParts[i] : '0';
    final aNumber = int.tryParse(aPart);
    final bNumber = int.tryParse(bPart);
    final result = aNumber != null && bNumber != null
        ? aNumber.compareTo(bNumber)
        : aPart.compareTo(bPart);
    if (result != 0) return result;
  }
  return 0;
}
