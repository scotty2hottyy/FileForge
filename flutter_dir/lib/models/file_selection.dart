part of '../main.dart';

class FileSelectionController extends ChangeNotifier {
  FileSelectionController({
    Future<List<PlatformFile>> Function()? picker,
    UploadService? uploadService,
  }) : _picker = picker ?? (() => FilePicker.pickFiles(type: FileType.any)),
       _uploadService = uploadService ?? UploadService();

  final Future<List<PlatformFile>> Function() _picker;
  final List<SelectedFileItem> _files = [];
  final UploadService _uploadService;
  final recipientEmail = TextEditingController();
  String? _sessionToken;
  bool uploading = false;
  TransferResult? latestTransfer;
  // One of the /jobs statuses: submitted, downloaded or expired.
  String transferStatus = 'submitted';
  Timer? _statusTimer;
  bool _checkingStatus = false;
  static const statusPollInterval = Duration(seconds: 15);

  void _startStatusPolling() {
    _statusTimer?.cancel();
    _statusTimer = null;
    final transfer = latestTransfer;
    if (_disposed || transfer?.jobId == null) return;
    _statusTimer = Timer.periodic(statusPollInterval, (_) => refreshStatus());
  }

  Future<void> refreshStatus() async {
    final transfer = latestTransfer;
    final token = _sessionToken;
    final jobId = transfer?.jobId;
    if (_disposed ||
        _checkingStatus ||
        transfer == null ||
        jobId == null ||
        token == null ||
        transferStatus != 'submitted') {
      return;
    }
    _checkingStatus = true;
    try {
      final status = await _uploadService.fetchJobStatus(
        jobId: jobId,
        token: token,
      );
      if (_disposed || !identical(transfer, latestTransfer)) return;
      if (status == 'downloaded' || status == 'expired') {
        transferStatus = status!;
        _statusTimer?.cancel();
        _statusTimer = null;
        _notify();
      }
    } finally {
      _checkingStatus = false;
    }
  }

  Future<bool> upload(Future<String?> Function() requestToken) async {
    if (busy || _disposed) return false;
    error = null;
    final email = recipientEmail.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      error = 'Enter a valid recipient email address.';
      _notify();
      return false;
    }
    if (_files.isEmpty) {
      error = 'Select at least one file.';
      _notify();
      return false;
    }
    // Lock selection and submission before opening the credential prompt.
    busy = true;
    _notify();
    try {
      _sessionToken ??= (await requestToken())?.trim();
      if (_disposed || _sessionToken == null || _sessionToken!.isEmpty) {
        _sessionToken = null;
        return false;
      }
      uploading = true;
      _notify();
      final result = await _uploadService.upload(
        files: List.of(_files),
        recipientEmail: email,
        token: _sessionToken!,
      );
      if (_disposed) return false;
      latestTransfer = result;
      transferStatus = 'submitted';
      _startStatusPolling();
      // Prevent accidentally submitting the same selection again.
      _files.clear();
      return true;
    } on UploadFailure catch (failure) {
      error = failure.message;
      if (failure.statusCode == 401 || failure.statusCode == 403) {
        _sessionToken = null;
      }
      return false;
    } catch (_) {
      error = 'Could not start the upload. Please try again.';
      return false;
    } finally {
      busy = false;
      uploading = false;
      _notify();
    }
  }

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
              openRead: file.readAsByteStream,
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
              openRead: () => _readDroppedFile(file),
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
    if (busy || _disposed) return;
    _files.removeAt(index);
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _statusTimer?.cancel();
    _sessionToken = null;
    recipientEmail.dispose();
    super.dispose();
  }
}

// Reacquire sandbox access when streaming, not just while reading metadata.
Stream<List<int>> _readDroppedFile(DropItem file) async* {
  final bookmark = file.extraAppleBookmark;
  var scoped = false;
  try {
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.macOS &&
        bookmark != null &&
        bookmark.isNotEmpty) {
      scoped = await DesktopDrop.instance.startAccessingSecurityScopedResource(
        bookmark: bookmark,
      );
      if (!scoped) throw StateError('File access unavailable');
    }
    yield* file.openRead();
  } finally {
    if (scoped) {
      await DesktopDrop.instance.stopAccessingSecurityScopedResource(
        bookmark: bookmark!,
      );
    }
  }
}
