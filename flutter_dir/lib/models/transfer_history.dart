part of '../main.dart';

class TransferHistoryEntry {
  TransferHistoryEntry({
    required this.id,
    required this.createdAt,
    required this.files,
    required this.recipientEmail,
    this.status = 'uploading',
    this.transfer,
    this.checkedAt,
  });
  final String id;
  final DateTime createdAt;
  final List<SelectedFileItem> files;
  final String recipientEmail;
  String status;
  TransferResult? transfer;
  DateTime? checkedAt;
  String get title =>
      files.length == 1 ? files.first.name : '${files.length} files';
  String get statusLabel => switch (status) {
    'uploading' => 'Uploading',
    'submitted' => 'Upload complete · Awaiting receipt',
    'downloaded' => 'Received',
    'expired' => 'Expired',
    'failed' => 'Failed to confirm upload',
    _ => 'Upload interrupted · Outcome unknown',
  };
  Map<String, dynamic> toJson() => {
    'id': id,
    'created_at': createdAt.toUtc().toIso8601String(),
    'recipient_email': recipientEmail,
    'status': status,
    'checked_at': checkedAt?.toUtc().toIso8601String(),
    'files': files
        .map((file) => {'name': file.name, 'bytes': file.bytes})
        .toList(),
    if (transfer != null)
      'transfer': {
        'job_id': transfer!.jobId,
        'code': transfer!.code,
        'transfer_url': transfer!.transferUrl,
        'recipient_email': recipientEmail,
        'file_count': files.length,
      },
  };
  factory TransferHistoryEntry.fromJson(Map<String, dynamic> data) {
    final files = (data['files'] as List).map((item) {
      final name = item['name'] as String;
      final bytes = item['bytes'] as int;
      if (name.isEmpty || bytes < 0) throw const FormatException();
      return SelectedFileItem(name: name, bytes: bytes, identity: name);
    }).toList();
    if (files.isEmpty) throw const FormatException();
    final email = data['recipient_email'] as String;
    final transfer = data['transfer'] == null
        ? null
        : TransferResult.parse(jsonEncode(data['transfer']), files, email);
    final savedStatus = data['status'];
    if (![
      'uploading',
      'submitted',
      'downloaded',
      'expired',
      'failed',
      'interrupted',
    ].contains(savedStatus)) {
      throw const FormatException();
    }
    if (['submitted', 'downloaded', 'expired'].contains(savedStatus) &&
        transfer == null) {
      throw const FormatException();
    }
    return TransferHistoryEntry(
      id: data['id'] as String,
      createdAt: DateTime.parse(data['created_at'] as String),
      files: List.unmodifiable(files),
      recipientEmail: email,
      status: savedStatus == 'uploading'
          ? 'interrupted'
          : savedStatus as String,
      transfer: transfer,
      checkedAt: DateTime.tryParse(data['checked_at'] as String? ?? ''),
    );
  }
}

class TransferHistoryStore {
  static const key = 'fileforge.transferHistory.v1';
  Future<String?> read() async =>
      (await SharedPreferences.getInstance()).getString(key);
  Future<void> write(String value) async {
    if (!await (await SharedPreferences.getInstance()).setString(key, value)) {
      throw StateError('History could not be saved');
    }
  }
}
