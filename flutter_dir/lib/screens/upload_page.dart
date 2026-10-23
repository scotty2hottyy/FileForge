part of '../main.dart';

class UploadPage extends StatelessWidget {
  const UploadPage({
    required this.onOpenDetails,
    required this.selection,
    this.onUploaded,
    super.key,
  });

  final VoidCallback onOpenDetails;
  final VoidCallback? onUploaded;
  final FileSelectionController selection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: selection,
      builder: (context, _) {
        final selectedFiles = selection.files;
        final onAddFiles = selection.busy ? null : selection.pickFiles;
        return _PageScroll(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 870),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _PageTitle(
                    title: 'Upload File',
                    subtitle: 'Share files securely with a simple link.',
                  ),
                  const SizedBox(height: 24),
                  _DashedDropZone(
                    onTap: onAddFiles,
                    onDrop: selection.addDroppedFiles,
                  ),
                  if (selection.error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      selection.error!,
                      style: const TextStyle(
                        color: AppColors.red,
                        fontSize: 12,
                      ),
                    ),
                  ],

                  const SizedBox(height: 15),
                  _SelectedFilesHeader(
                    count: selectedFiles.length,
                    onAddFiles: onAddFiles,
                  ),
                  const SizedBox(height: 8),
                  if (selectedFiles.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        'No files selected. Tap above to choose files.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ),
                  for (var i = 0; i < selectedFiles.length; i++) ...[
                    _SelectedFileRow(
                      file: selectedFiles[i],
                      onRemove: selection.busy
                          ? null
                          : () => selection.removeAt(i),
                    ),
                    if (i < selectedFiles.length - 1) const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 17),
                  const Text(
                    'Recipient email',
                    style: TextStyle(color: AppColors.muted, fontSize: 10),
                  ),
                  const SizedBox(height: 6),
                  RecipientEmailInput(
                    controller: selection.recipientEmail,
                    enabled: !selection.busy,
                  ),
                  const SizedBox(height: 13),
                  const Text(
                    'Files are removed after receipt confirmation or expire after 7 days.',
                    style: TextStyle(color: AppColors.muted, fontSize: 11),
                  ),
                  const SizedBox(height: 15),
                  _PrimaryButton(
                    label: selection.uploading
                        ? 'Uploading…'
                        : selectedFiles.length > 1
                        ? 'Upload ${selectedFiles.length} Files'
                        : selectedFiles.isEmpty
                        ? 'Upload'
                        : 'Upload 1 File',
                    onPressed: selectedFiles.isEmpty || selection.busy
                        ? null
                        : () async {
                            final uploaded = await selection.upload(
                              () => _requestUploadToken(context),
                            );
                            if (!context.mounted) return;
                            _showUploadResultMessage(
                              context,
                              success: uploaded,
                              message: uploaded
                                  ? 'Upload successful!'
                                  : selection.error ??
                                        'Upload failed. Please try again.',
                            );
                            if (uploaded) onUploaded?.call();
                          },
                    width: double.infinity,
                    height: 44,
                  ),
                  if (selection.uploading) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                  ],
                  const SizedBox(height: 27),
                  _SectionHeading(
                    title: 'Recent Uploads',
                    trailing: TextButton(
                      onPressed: onOpenDetails,
                      child: const Text(
                        'View Details',
                        style: TextStyle(
                          color: AppColors.blueLight,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _RecentUploads(
                    onOpenDetails: onOpenDetails,
                    transfer: selection.latestTransfer,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

void _showUploadResultMessage(
  BuildContext context, {
  required bool success,
  required String message,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: success ? AppColors.green : AppColors.red,
        content: Row(
          children: [
            Icon(
              success ? Icons.check_circle_outline : Icons.error_outline,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message, style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
}

class _DashedDropZone extends StatefulWidget {
  const _DashedDropZone({this.onTap, required this.onDrop});
  final VoidCallback? onTap;
  final Future<void> Function(List<DropItem>) onDrop;

  @override
  State<_DashedDropZone> createState() => _DashedDropZoneState();
}

class _DashedDropZoneState extends State<_DashedDropZone> {
  bool _dragging = false;
  bool get _supportsDrop =>
      !kIsWeb &&
      const [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ].contains(defaultTargetPlatform);

  @override
  Widget build(BuildContext context) {
    final zone = Material(
      color: _dragging ? AppColors.raised : const Color(0xFF0B1929),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        key: const Key('file-drop-zone'),
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          width: double.infinity,
          height: 166,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: _dragging ? AppColors.blueLight : AppColors.border,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.cloud_upload_outlined,
                color: AppColors.blueLight,
                size: 36,
              ),
              const SizedBox(height: 9),
              Text(
                widget.onTap == null
                    ? 'Opening files…'
                    : _dragging
                    ? 'Drop files here'
                    : _supportsDrop
                    ? 'Drag and drop files here'
                    : 'Tap to select files',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 4),
              Text(
                _supportsDrop
                    ? 'or click to select one or more files'
                    : 'Choose one or more files from your device',
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
    if (!_supportsDrop) return zone;
    return DropTarget(
      enable: widget.onTap != null,
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) {
        setState(() => _dragging = false);
        widget.onDrop(details.files);
      },
      child: zone,
    );
  }
}

class _SelectedFilesHeader extends StatelessWidget {
  const _SelectedFilesHeader({required this.count, this.onAddFiles});

  final int count;
  final VoidCallback? onAddFiles;

  @override
  Widget build(BuildContext context) {
    return _SectionHeading(
      title: 'Selected files ($count)',
      trailing: TextButton.icon(
        onPressed: onAddFiles,
        icon: const Icon(Icons.add, size: 14),
        label: const Text('Add more files', style: TextStyle(fontSize: 12)),
        style: TextButton.styleFrom(foregroundColor: AppColors.blueLight),
      ),
    );
  }
}

class _SelectedFileRow extends StatelessWidget {
  const _SelectedFileRow({required this.file, this.onRemove});

  final SelectedFileItem file;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          FileTypeIcon(type: file.type),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 3),
                Text(
                  '${file.type} · ${file.size}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 10),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onRemove,
            icon: const Icon(Icons.close, size: 16, color: AppColors.muted),
            tooltip: 'Remove file',
          ),
        ],
      ),
    );
  }
}

class _RecentUploads extends StatelessWidget {
  const _RecentUploads({required this.onOpenDetails, this.transfer});

  final TransferResult? transfer;

  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          const _UploadTableHeader(),
          if (transfer == null)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('No uploads in this session.'),
            )
          else
            for (final file in transfer!.files)
              _UploadRow(
                name: file.name,
                type: file.type,
                size: file.size,
                created: 'This session',
                onTap: onOpenDetails,
                last: true,
              ),
        ],
      ),
    );
  }
}

class _UploadTableHeader extends StatelessWidget {
  const _UploadTableHeader();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    child: Row(
      children: [
        Expanded(flex: 4, child: _TableLabel('File Name')),
        Expanded(flex: 2, child: _TableLabel('Type')),
        Expanded(flex: 2, child: _TableLabel('Size')),
        Expanded(flex: 3, child: _TableLabel('Created')),
        Expanded(flex: 2, child: _TableLabel('Status')),
      ],
    ),
  );
}

class _TableLabel extends StatelessWidget {
  const _TableLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(
      color: AppColors.muted,
      fontSize: 10,
      fontWeight: FontWeight.w500,
    ),
  );
}

class _UploadRow extends StatelessWidget {
  const _UploadRow({
    required this.name,
    required this.type,
    required this.size,
    required this.created,
    required this.onTap,
    this.last = false,
  });

  final String name;
  final String type;
  final String size;
  final String created;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 47),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: AppColors.border.withValues(alpha: 0.7)),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    FileTypeIcon(type: type, compact: true),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(flex: 2, child: _TableLabel(type)),
              Expanded(flex: 2, child: _TableLabel(size)),
              Expanded(flex: 3, child: _TableLabel(created)),
              const Expanded(
                flex: 2,
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 7, color: AppColors.amber),
                    SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Uploaded',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppColors.amber, fontSize: 10),
                      ),
                    ),
                  ],
                ),
              ),
              if (!last)
                const Icon(Icons.more_horiz, size: 17, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
