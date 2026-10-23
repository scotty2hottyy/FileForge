part of '../main.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({required this.selection, required this.onOpen, super.key});
  final FileSelectionController selection;
  final ValueChanged<TransferHistoryEntry> onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: selection,
    builder: (context, _) => _PageScroll(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 870),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _PageTitle(
                title: 'Recent transfers',
                subtitle: 'Saved on this device · Last 50 upload attempts',
              ),
              const SizedBox(height: 12),
              const Text(
                'Statuses are last known results. Received requires the recipient to confirm receipt.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              if (selection.history.any(
                (entry) =>
                    entry.status == 'submitted' &&
                    entry.transfer?.jobId != null,
              ))
                TextButton.icon(
                  onPressed: selection.checkingStatus
                      ? null
                      : () => selection.authorizeStatusRefresh(
                          () => _requestUploadToken(context, forStatus: true),
                        ),
                  icon: const Icon(Icons.refresh),
                  label: Text(
                    selection.checkingStatus
                        ? 'Checking status…'
                        : selection.hasStatusKey
                        ? 'Refresh status'
                        : 'Authorize status refresh',
                  ),
                ),
              for (final warning in [
                selection.historyWarning,
                selection.statusWarning,
              ])
                if (warning != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      warning,
                      style: const TextStyle(color: AppColors.amber),
                    ),
                  ),
              const SizedBox(height: 12),
              if (selection.history.isEmpty)
                const _SurfaceCard(
                  child: Text(
                    'No transfers yet. Upload files from Home to start.',
                  ),
                ),
              for (final entry in selection.history) ...[
                _SurfaceCard(
                  padding: EdgeInsets.zero,
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    child: ListTile(
                      key: ValueKey(entry.id),
                      leading: FileTypeIcon(
                        type: entry.files.first.type,
                        size: 36,
                      ),
                      title: Text(entry.title, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${_date(context, entry.createdAt)}\n${entry.statusLabel}'
                        '${entry.checkedAt == null ? '' : '\nLast confirmed: ${_date(context, entry.checkedAt!)}'}'
                        '${entry.status == 'failed' || entry.status == 'interrupted' ? '\nCheck the recipient inbox before retrying.' : ''}',
                      ),
                      isThreeLine: true,
                      trailing: entry.transfer == null
                          ? null
                          : const Icon(Icons.chevron_right),
                      onTap: entry.transfer == null
                          ? null
                          : () => onOpen(entry),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  String _date(BuildContext context, DateTime value) {
    final date = value.toLocal();
    final local = MaterialLocalizations.of(context);
    return '${local.formatMediumDate(date)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
  }
}
