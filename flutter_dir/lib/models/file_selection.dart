part of '../main.dart';

class FileSelectionController extends ChangeNotifier {
  FileSelectionController({Future<List<PlatformFile>> Function()? picker})
    : _picker = picker ?? (() => FilePicker.pickFiles(type: FileType.any));

  final Future<List<PlatformFile>> Function() _picker;
  final List<SelectedFileItem> _files = [];
  List<SelectedFileItem> get files => List.unmodifiable(_files);
  bool busy = false;
  String? error;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _append(SelectedFileItem file) {
    if (!_disposed &&
        !_files.any((existing) => existing.identity == file.identity)) {
      _files.add(file);
    }
  }

  Future<void> pickFiles() async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    _notify();
    try {
      final picked = await _picker(); // An empty list means cancellation.
      for (final file in picked) {
        if (_disposed) break;
        try {
          final bytes = file.lengthSync() ?? await file.length();
          if (bytes == null) throw StateError('Unknown file size');
          _append(
            SelectedFileItem(
              name: file.name,
              bytes: bytes,
              identity: file.uri.normalizePath().toString(),
            ),
          );
        } catch (_) {
          error = 'Some files could not be read. Please select them again.';
        }
      }
    } catch (_) {
      error = 'Could not open the file picker. Please try again.';
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> addDroppedFiles(List<DropItem> dropped) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    _notify();
    try {
      for (final file in dropped) {
        if (_disposed) break;
        if (file is DropItemDirectory) {
          error = 'Please select files rather than folders.';
          continue;
        }
        final bookmark = file.extraAppleBookmark;
        var scoped = false;
        try {
          if (!kIsWeb &&
              defaultTargetPlatform == TargetPlatform.macOS &&
              bookmark != null &&
              bookmark.isNotEmpty) {
            scoped = await DesktopDrop.instance
                .startAccessingSecurityScopedResource(bookmark: bookmark);
          }
          final bytes = await file.length();
          _append(
            SelectedFileItem(
              name: file.name,
              bytes: bytes,
              identity: Uri.file(
                file.path,
                windows: defaultTargetPlatform == TargetPlatform.windows,
              ).normalizePath().toString(),
            ),
          );
        } catch (_) {
          error = 'Some dropped files could not be read. Try selecting them with the file picker.';
        } finally {
          if (scoped) {
            await DesktopDrop.instance.stopAccessingSecurityScopedResource(
              bookmark: bookmark!,
            );
          }
        }
      }
    } catch (_) {
      error =
          'Could not finish reading dropped files. Please try the file picker.';
    } finally {
      busy = false;
      _notify();
    }
  }

  void clear() {
    if (busy || _disposed) return;
    _files.clear();
    error = null;
    _notify();
  }

  void removeAt(int index) {
    _files.removeAt(index);
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
