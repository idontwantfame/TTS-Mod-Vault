import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Answers every folder dialog with [folder] until the test ends.
void useFakeFolderPicker(String? folder) =>
    _useFakePicker(_FakeFilePicker(folder: folder));

/// Answers every file dialog with [file] until the test ends.
void useFakeFilePicker(String file) =>
    _useFakePicker(_FakeFilePicker(file: file));

void _useFakePicker(FilePicker picker) {
  FilePicker.platform = picker;
  addTearDown(() => FilePicker.platform = _FakeFilePicker());
}

class _FakeFilePicker extends FilePicker {
  final String? folder;
  final String? file;

  _FakeFilePicker({this.folder, this.file});

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async =>
      folder;

  // Has the parameters of all recent versions of the package
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function? onFileLoading,
    bool? allowCompression,
    int? compressionQuality,
    bool allowMultiple = false,
    bool? withData,
    bool? withReadStream,
    bool lockParentWindow = false,
    bool? readSequential,
    bool? cancelUploadOnWindowBlur,
  }) async {
    final path = file;
    if (path == null) return null;
    return FilePickerResult(
        [PlatformFile(path: path, name: p.basename(path), size: 1)]);
  }
}
