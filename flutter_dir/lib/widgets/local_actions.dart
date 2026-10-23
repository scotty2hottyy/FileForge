part of '../main.dart';

void _notice(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _copyText(BuildContext context, String value) async {
  try {
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) _notice(context, 'Copied to clipboard');
  } catch (_) {
    if (context.mounted) _notice(context, 'Could not copy. Please try again.');
  }
}

/// Render a black QR on white, including a quiet zone for reliable scanning.
Future<Uint8List> createLinkQrPng(String link) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(Colors.white, BlendMode.src);
  canvas.translate(64, 64);
  QrPainter(
    data: link,
    version: QrVersions.auto,
    gapless: true,
  ).paint(canvas, const Size(384, 384));
  final picture = recorder.endRecording();
  final image = await picture.toImage(512, 512);
  picture.dispose();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('Could not encode QR image');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
  }
}

class _DownloadLinkQrButton extends StatefulWidget {
  const _DownloadLinkQrButton({required this.link});
  final String link;
  @override
  State<_DownloadLinkQrButton> createState() => _DownloadLinkQrButtonState();
}

class _DownloadLinkQrButtonState extends State<_DownloadLinkQrButton> {
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final bytes = await createLinkQrPng(widget.link);
      if (!mounted) return;
      final saved = await FilePicker.saveFile(
        fileName: 'fileforge-link-qr.png',
        bytes: bytes,
        mimeType: 'image/png',
      );
      if (mounted && saved != null) _notice(context, 'QR image saved');
    } catch (_) {
      if (mounted) {
        _notice(context, 'Could not save the QR image. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _SecondaryButton(
    label: 'Save QR',
    icon: Icons.qr_code_2_rounded,
    onPressed: _saving ? null : _save,
  );
}

void _showLearnMore(BuildContext context) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('About FileForge'),
      content: const SingleChildScrollView(
        child: Text(
          'FileForge is being built for temporary file sharing and file conversion.\n\n'
          'You can currently select multiple files, add or remove them, and view their names and sizes. '
          'Desktop users can also drag files onto Home.\n\n'
          'Selected files stay in this session until you clear them or close the app. '
          'Uploads require a development API key and email the recipient a download link. Sign-in and conversion are not connected yet. '
          'Recent uploads and share details show the latest successful transfer in this session.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

void _showLocalSettings(
  BuildContext context,
  FileSelectionController selection,
) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => ListenableBuilder(
      listenable: selection,
      builder: (context, _) => AlertDialog(
        title: const Text('Settings'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${selection.files.length} selected files'),
            const SizedBox(height: 12),
            ValueListenableBuilder<bool>(
              valueListenable: lightModeNotifier,
              builder: (context, light, _) => SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Light mode'),
                value: light,
                onChanged: (value) => lightModeNotifier.value = value,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Selections are stored only for this session. Clearing the list does not delete files from your device.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: selection.files.isEmpty || selection.busy
                ? null
                : () async {
                    final confirmed = await showDialog<bool>(
                      context: dialogContext,
                      builder: (confirmContext) => AlertDialog(
                        title: const Text('Clear selected files?'),
                        content: const Text(
                          'This only clears your selection. Your original files will remain on your device.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(confirmContext, false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () =>
                                Navigator.pop(confirmContext, true),
                            child: const Text('Clear'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true && dialogContext.mounted) {
                      selection.clear();
                    }
                  },
            child: const Text('Clear selected files'),
          ),
        ],
      ),
    ),
  );
}
