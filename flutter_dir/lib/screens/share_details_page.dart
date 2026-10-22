part of '../main.dart';

class ShareDetailsPage extends StatelessWidget {
  const ShareDetailsPage({
    required this.onBack,
    this.transfer,
    this.status = 'submitted',
    required this.onPreviewRetrieve,
    super.key,
  });

  final TransferResult? transfer;
  final String status;
  final VoidCallback onBack;
  final VoidCallback onPreviewRetrieve;

  @override
  Widget build(BuildContext context) {
    if (transfer == null) {
      return _PageScroll(
        child: _SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'No transfers yet',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              const Text(
                'Upload files to see their share link, access code and QR code here.',
              ),
              TextButton(onPressed: onBack, child: const Text('Upload files')),
              TextButton(
                onPressed: onPreviewRetrieve,
                child: const Text('Retrieve a file'),
              ),
            ],
          ),
        ),
      );
    }
    final link = transfer!.transferUrl;
    final code = transfer!.code;
    final first = transfer?.files.first;
    return _PageScroll(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton.icon(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back, size: 15),
                label: const Text('Back to Files'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.muted,
                  padding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 21),
              Row(
                children: [
                  FileTypeIcon(type: first?.type ?? 'PDF', size: 40),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          transfer!.fileCount == 1
                              ? first!.name
                              : '${transfer!.fileCount} files',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'Sent to ${transfer!.recipientEmail}',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 15),
              _StatusPill(
                label: switch (status) {
                  'downloaded' => 'Downloaded by recipient',
                  'expired' => 'Expired',
                  _ => 'Waiting for retrieval',
                },
                color: switch (status) {
                  'downloaded' => AppColors.blueLight,
                  'expired' => AppColors.red,
                  _ => AppColors.green,
                },
                icon: switch (status) {
                  'downloaded' => Icons.check_circle_outline_rounded,
                  'expired' => Icons.timer_off_outlined,
                  _ => Icons.access_time_rounded,
                },
              ),
              const SizedBox(height: 22),
              _SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Scan the QR code, copy the link, or use the access code:',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: Semantics(
                        label: 'Scan to open the transfer download page',
                        child: QrImageView(
                          data: link,
                          version: QrVersions.auto,
                          size: 248,
                          padding: const EdgeInsets.all(24),
                          backgroundColor: Colors.white,
                          eyeStyle: const QrEyeStyle(
                            eyeShape: QrEyeShape.square,
                            color: Colors.black,
                          ),
                          dataModuleStyle: const QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.square,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Share Link',
                      style: TextStyle(color: AppColors.muted, fontSize: 10),
                    ),
                    const SizedBox(height: 6),
                    _CopyField(value: link, buttonLabel: 'Copy Link'),
                    const SizedBox(height: 14),
                    const Text(
                      'Access Code',
                      style: TextStyle(color: AppColors.muted, fontSize: 10),
                    ),
                    const SizedBox(height: 6),
                    _CopyField(value: code, buttonLabel: 'Copy Code'),
                    const SizedBox(height: 13),
                    const Text(
                      'Files are removed after download receipt is confirmed\n'
                      '(or expire 7 days after upload without confirmation).',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 10,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 17),
              _SurfaceCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'File Actions',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 9,
                      runSpacing: 9,
                      children: [
                        _DownloadLinkQrButton(link: link),
                        _SecondaryButton(
                          label: 'Copy Link & Code',
                          icon: Icons.link_rounded,
                          onPressed: () => _copyText(
                            context,
                            'Link: $link\nAccess code: $code',
                          ),
                        ),
                        _SecondaryButton(
                          label: 'Delete File',
                          icon: Icons.delete_outline,
                          color: AppColors.red,
                          onPressed: () {},
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 17),
              TextButton.icon(
                onPressed: onPreviewRetrieve,
                icon: const Icon(Icons.open_in_new, size: 14),
                label: const Text('Retrieve a file'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.blueLight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
