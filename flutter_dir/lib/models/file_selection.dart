part of '../main.dart';

class FileSelectionController extends ChangeNotifier {
  FileSelectionController({
    Future<List<PlatformFile>> Function()? picker,
    UploadService? uploadService,
    TransferHistoryStore? historyStore,
  }) : _picker = picker ?? (() => FilePicker.pickFiles(type: FileType.any)),
       _uploadService = uploadService ?? UploadService(),
       _historyStore = historyStore ?? TransferHistoryStore();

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

  final TransferHistoryStore _historyStore;
  final List<TransferHistoryEntry> _history = [];
  List<TransferHistoryEntry> get history => List.unmodifiable(_history);
  String? historyWarning;
  String? statusWarning;
  Future<void>? _restoring;
  Future<void> _writes = Future.value();
  bool get checkingStatus => _checkingStatus;
  bool get hasStatusKey => _sessionToken != null;
  Future<void> get historySaved => _writes;

  Future<void> restoreHistory() => _restoring ??= _loadHistory();
  Future<void> _loadHistory() async {
    try {
      final raw = await _historyStore.read().timeout(
        const Duration(seconds: 3),
      );
      if (_disposed || raw == null) return;
      final records = jsonDecode(raw) as List;
      for (final record in records.take(50)) {
        try {
          final entry = TransferHistoryEntry.fromJson(
            record as Map<String, dynamic>,
          );
          if (!_history.any((existing) => existing.id == entry.id)) {
            _history.add(entry);
          }
        } catch (_) {
          historyWarning = 'Some saved history could not be read.';
        }
      }
      _history.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (_) {
      historyWarning = 'Saved history is unavailable. New transfers remain visible in this session.';
    } finally {
      _notify();
    }
  }

  void _saveHistory() {
    final snapshot = jsonEncode(
      _history.take(50).map((entry) => entry.toJson()).toList(),
    );
    _writes = _writes.then((_) async {
      try {
        await _historyStore.write(snapshot);
      } catch (_) {
        historyWarning =
            'History could not be saved. It remains available in this session.';
        _notify();
      }
    });
  }

  void _startStatusPolling() {
    _statusTimer?.cancel();
    _statusTimer = null;
    if (_disposed || _sessionToken == null) return;
    if (!_history.any(
          (entry) =>
              entry.status == 'submitted' && entry.transfer?.jobId != null,
        ) &&
        latestTransfer?.jobId == null) {
      return;
    }
    _statusTimer = Timer.periodic(statusPollInterval, (_) => refreshStatus());
  }

  Future<void> authorizeStatusRefresh(
    Future<String?> Function() requestToken,
  ) async {
    if (_checkingStatus || _disposed) return;
    _sessionToken ??= (await requestToken())?.trim();
    if (_disposed) {
      _sessionToken = null;
      return;
    }
    if (_sessionToken == null || _sessionToken!.isEmpty) {
      _sessionToken = null;
      return;
    }
    _startStatusPolling();
    await refreshStatus();
  }

  Future<void> refreshStatus() async {
    final token = _sessionToken;
    if (_disposed || _checkingStatus || token == null) return;
    _checkingStatus = true;
    statusWarning = null;
    _notify();
    try {
      final pending = _history
          .where(
            (entry) =>
                entry.status == 'submitted' && entry.transfer?.jobId != null,
          )
          .toList();
      for (final entry in pending) {
        final status = await _uploadService.fetchJobStatus(
          jobId: entry.transfer!.jobId!,
          token: token,
        );
        if (_disposed) return;
        if (!['submitted', 'downloaded', 'expired'].contains(status)) {
          statusWarning = 'Could not refresh status. Showing last known results; authorize again to retry.';
          _sessionToken = null;
          break;
        }
        entry.status = status!;
        entry.checkedAt = DateTime.now();
        if (identical(entry.transfer, latestTransfer)) transferStatus = status;
      }
      _saveHistory();
      if (_sessionToken == null ||
          !_history.any(
            (entry) =>
                entry.status == 'submitted' && entry.transfer?.jobId != null,
          )) {
        _statusTimer?.cancel();
        _statusTimer = null;
      }
    } finally {
      _checkingStatus = false;
      _notify();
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
    TransferHistoryEntry? attempt;
    // Lock selection and submission before opening the credential prompt.
    busy = true;
    _notify();
    try {
      _sessionToken ??= (await requestToken())?.trim();
      if (_disposed || _sessionToken == null || _sessionToken!.isEmpty) {
        _sessionToken = null;
        return false;
      }
      await restoreHistory();
      if (_disposed) return false;
      attempt = TransferHistoryEntry(
        id: '${DateTime.now().microsecondsSinceEpoch}-${_history.length}',
        createdAt: DateTime.now(),
        files: List.unmodifiable(_files),
        recipientEmail: email,
      );
      _history.insert(0, attempt);
      if (_history.length > 50) _history.removeRange(50, _history.length);
      _saveHistory();
      uploading = true;
      _notify();
      final result = await _uploadService.upload(
        files: List.of(_files),
        recipientEmail: email,
        token: _sessionToken!,
      );
      if (_disposed) return false;
      attempt.transfer = result;
      attempt.status = 'submitted';
      attempt.checkedAt = DateTime.now();
      _saveHistory();
      latestTransfer = result;
      transferStatus = 'submitted';
      _startStatusPolling();
      // Prevent accidentally submitting the same selection again.
      _files.clear();
      return true;
    } on UploadFailure catch (failure) {
      if (attempt != null) {
        attempt.status = 'failed';
        _saveHistory();
      }
      error = failure.message;
      if (failure.statusCode == 401 || failure.statusCode == 403) {
        _sessionToken = null;
      }
      return false;
    } catch (_) {
      if (attempt != null) {
        attempt.status = 'failed';
        _saveHistory();
      }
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
