import 'package:tts_mod_vault/src/state/enums/asset_type_enum.dart'
    show AssetTypeEnum;

/// How much of a file is looked at to tell text from binary data.
const _headerLength = 512;

/// PDF files may have other data before this mark.
const _pdfMark = '%PDF-';
const _pdfHeaderLength = 1024;

/// The first character of HTML, XML and JSON.
const _markupStart = {'<', '{', '['};

final _objVertex = RegExp(r'^\s*v\s', multiLine: true);

/// Whether [bytes] can be an asset of [type]. Servers often answer with an error
/// page or an empty body instead of the asset.
///
/// Only content that is certainly wrong is refused, because Tabletop Simulator
/// reads more formats than this app knows.
bool canBeAsset(AssetTypeEnum type, List<int> bytes) {
  if (bytes.isEmpty) return false;

  return switch (type) {
    AssetTypeEnum.model => _isObj(bytes),
    AssetTypeEnum.pdf =>
      String.fromCharCodes(bytes.take(_pdfHeaderLength)).contains(_pdfMark),
    AssetTypeEnum.image => !_isText(bytes) || _isSvg(bytes),
    AssetTypeEnum.assetBundle || AssetTypeEnum.audio => !_isText(bytes),
  };
}

/// Text has no control characters apart from white space. In 512 bytes of
/// binary data there is practically always one.
bool _isText(List<int> bytes) => !bytes.take(_headerLength).any(
    (byte) => byte < 0x20 && byte != 0x09 && byte != 0x0A && byte != 0x0D);

bool _isSvg(List<int> bytes) {
  final start = String.fromCharCodes(bytes.take(_headerLength)).toLowerCase();
  return start.contains('<svg') && !start.contains('<html');
}

bool _isObj(List<int> bytes) {
  final start = String.fromCharCodes(bytes.take(_headerLength)).trimLeft();
  if (start.isEmpty || _markupStart.contains(start[0])) return false;

  return _objVertex.hasMatch(String.fromCharCodes(bytes));
}
