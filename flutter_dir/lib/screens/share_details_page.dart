part of '../main.dart';

class ShareDetailsPage extends StatelessWidget {
  const ShareDetailsPage({
    required this.onBack,
    this.transfer,
    this.status = 'submitted',
    required this.onPreviewRetrieve,
    super.key,
  });

  static const shareLink = 'https://fileforge.app/r/7f3a9c2e';
  static const accessCode = '7f3a9c2e';

  final TransferResult? transfer;
  final String status;
  final VoidCallback onBack;
  final VoidCallback onPreviewRetrieve;

  @override
  Widget build(BuildContext context) {
    final link = transfer?.transferUrl ?? shareLink;
    final code = transfer?.code ?? accessCode;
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
                          transfer == null
                              ? 'project_notes.pdf'
                              : transfer!.fileCount == 1
                              ? first!.name
                              : '${transfer!.fileCount} files',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          transfer == null
                              ? '2.4 MB  ·  PDF  ·  Uploaded 2 hours ago'
                              : 'Sent to ${transfer!.recipientEmail}',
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
                      'Share this download link with the recipient:',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 13),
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
                      '(or after 7 days if not accessed).',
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
              if (transfer == null)
                TextButton.icon(
                  onPressed: onPreviewRetrieve,
                  icon: const Icon(Icons.open_in_new, size: 14),
                  label: const Text('Preview recipient retrieval screen'),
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
