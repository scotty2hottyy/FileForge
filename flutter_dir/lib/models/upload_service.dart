part of '../main.dart';

class UploadFailure implements Exception {
  const UploadFailure(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class TransferResult {
  const TransferResult({
    required this.code,
    required this.recipientEmail,
    required this.fileCount,
    required this.transferUrl,
    required this.files,
    this.jobId,
  });
  final String? jobId;
  final String code;
  final String recipientEmail;
  final int fileCount;
  final String transferUrl;
  final List<SelectedFileItem> files;

  factory TransferResult.parse(
    String body,
    List<SelectedFileItem> files,
    String email,
  ) {
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic> ||
        data['code'] is! String ||
        (data['code'] as String).isEmpty ||
        data['recipient_email'] != email ||
        data['file_count'] is! int ||
        data['file_count'] != files.length ||
        data['transfer_url'] is! String) {
      throw const FormatException('Invalid upload response');
    }
    final url = Uri.tryParse(data['transfer_url'] as String);
    if (url == null ||
        url.scheme != 'https' ||
        url.host != UploadService.endpoint.host ||
        url.userInfo.isNotEmpty ||
        url.port != 443) {
      throw const FormatException('Invalid transfer URL');
    }
    return TransferResult(
      jobId: data['job_id'] is String ? data['job_id'] as String : null,
      code: data['code'] as String,
      recipientEmail: email,
      fileCount: files.length,
      transferUrl: data['transfer_url'] as String,
      files: List.unmodifiable(files),
    );
  }
}

class UploadService {
  UploadService({
    http.Client Function()? clientFactory,
    this.timeout = const Duration(minutes: 10),
  }) : _clientFactory = clientFactory ?? http.Client.new;
  static final endpoint = Uri.https('fileforge.sonniersolution.com', '/upload');
  final http.Client Function() _clientFactory;
  final Duration timeout;

  /// Returns `submitted`, `downloaded` or `expired`; null if it can't be determined.
  Future<String?> fetchJobStatus({
    required String jobId,
    required String token,
  }) async {
    final client = _clientFactory();
    try {
      final request =
          http.Request(
              'GET',
              Uri.https(endpoint.host, '/jobs/${Uri.encodeComponent(jobId)}'),
            )
            ..followRedirects = false
            ..headers['Authorization'] = 'Bearer ${token.trim()}';
      final response = await (() async => http.Response.fromStream(
        await client.send(request),
      ))().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      if (data is! Map || data['job_id'] != jobId) return null;
      final status = data['status'];
      return ['submitted', 'downloaded', 'expired'].contains(status)
          ? status as String
          : null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<TransferResult> upload({
    required List<SelectedFileItem> files,
    required String recipientEmail,
    required String token,
  }) async {
    final email = recipientEmail.trim();
    if (token.trim().isEmpty || token.contains('\r') || token.contains('\n')) {
      throw const UploadFailure('A valid development API key is required.');
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      throw const UploadFailure('Enter a valid recipient email address.');
    }
    if (files.isEmpty) throw const UploadFailure('Select at least one file.');
    if (files.map((file) => file.name).toSet().length != files.length) {
      throw const UploadFailure(
        'Each file must have a different filename. Remove or rename duplicates.',
      );
    }
    if (files.any((file) => file.openRead == null)) {
      throw const UploadFailure(
        'A selected file is no longer available. Select it again.',
      );
    }
    final client = _clientFactory();
    try {
      final request = http.MultipartRequest('POST', endpoint)
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer ${token.trim()}'
        ..fields['recipient_email'] = email;
      for (final file in files) {
        request.files.add(
          http.MultipartFile(
            'files',
            file.openRead!(),
            file.bytes,
            filename: file.name,
          ),
        );
      }
      final response = await (() async {
        final streamed = await client.send(request);
        return http.Response.fromStream(streamed);
      })().timeout(timeout);
      if (response.statusCode != 200) {
        String detail = 'The server could not complete this upload.';
        try {
          final data = jsonDecode(response.body);
          if (data is Map && data['detail'] is String) {
            detail = data['detail'] as String;
          } else if (data is Map && data['detail'] is List) {
            detail = 'The server rejected the upload fields. Check the files and recipient email.';
          }
        } catch (_) {
          /* Non-JSON proxy/server error. */
        }
        // Never display a key even if a server echoes it in an error.
        detail = detail.replaceAll(token.trim(), '[redacted]');
        if (detail.length > 300) detail = '${detail.substring(0, 300)}…';
        throw UploadFailure(
          'Upload failed (HTTP ${response.statusCode}): $detail',
          statusCode: response.statusCode,
        );
      }
      try {
        return TransferResult.parse(response.body, files, email);
      } catch (_) {
        throw const UploadFailure(
          'The server returned an invalid upload confirmation. Check the recipient inbox before retrying.',
        );
      }
    } on UploadFailure {
      rethrow;
    } on TimeoutException {
      throw const UploadFailure(
        'Upload timed out. It may have reached the server; check the recipient inbox before retrying.',
      );
    } catch (_) {
      throw const UploadFailure(
        'Could not complete the upload. Check your connection and file access. Check the recipient inbox before retrying.',
      );
    } finally {
      client.close();
    }
  }
}
