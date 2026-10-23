part of '../main.dart';

class AppShell extends StatelessWidget {
  const AppShell({
    required this.screen,
    required this.onNavigate,
    required this.selection,
    this.detailEntry,
    this.onOpenTransfer,
    super.key,
  });
  final FileSelectionController selection;
  final AppScreen screen;
  final ValueChanged<AppScreen> onNavigate;
  final TransferHistoryEntry? detailEntry;
  final ValueChanged<TransferHistoryEntry>? onOpenTransfer;

  void _back(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      onNavigate(AppScreen.upload);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (screen == AppScreen.retrieve) {
      return RetrievePage(onBack: () => _back(context));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        final inFiles =
            screen == AppScreen.history || screen == AppScreen.details;
        final navigation = [
          if (compact) ...[
            _CompactNavItem(
              label: 'Home',
              selected: !inFiles,
              onTap: () => onNavigate(AppScreen.upload),
            ),
            _CompactNavItem(
              label: 'My Files',
              selected: inFiles,
              onTap: () => onNavigate(AppScreen.history),
            ),
          ] else ...[
            _NavItem(
              icon: Icons.home_outlined,
              label: 'Home',
              selected: !inFiles,
              onTap: () => onNavigate(AppScreen.upload),
            ),
            _NavItem(
              icon: Icons.folder_open_outlined,
              label: 'My Files',
              selected: inFiles,
              onTap: () => onNavigate(AppScreen.history),
            ),
          ],
        ];
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Container(
                  height: 66,
                  padding: const EdgeInsets.symmetric(horizontal: 25),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    border: Border(bottom: BorderSide(color: AppColors.border)),
                  ),
                  child: Row(children: [
                    const BrandMark(),
                    const Spacer(),
                    IconButton(
                      tooltip: lightModeNotifier.value ? 'Use dark mode' : 'Use light mode',
                      icon: Icon(lightModeNotifier.value ? Icons.dark_mode_outlined : Icons.light_mode_outlined),
                      onPressed: () => lightModeNotifier.value = !lightModeNotifier.value,
                    ),
                  ]),
                ),
                if (compact)
                  Container(
                    height: 54,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(children: navigation),
                  ),
                Expanded(
                  child: Row(
                    children: [
                      if (!compact)
                        Container(
                          width: 208,
                          padding: const EdgeInsets.fromLTRB(16, 20, 14, 16),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            border: Border(
                              right: BorderSide(color: AppColors.border),
                            ),
                          ),
                          child: Column(children: navigation),
                        ),
                      Expanded(child: _content(context)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _content(BuildContext context) {
    switch (screen) {
      case AppScreen.upload:
        return UploadPage(
          selection: selection,
          onUploaded: () {
            if (onOpenTransfer != null && selection.history.isNotEmpty) {
              onOpenTransfer!(selection.history.first);
            } else {
              onNavigate(AppScreen.details);
            }
          },
          onOpenRetrieve: () => onNavigate(AppScreen.retrieve),
        );
      case AppScreen.history:
        return HistoryPage(
          selection: selection,
          onOpen: (entry) {
            if (onOpenTransfer != null) {
              onOpenTransfer!(entry);
            } else {
              onNavigate(AppScreen.details);
            }
          },
        );
      case AppScreen.details:
        return ListenableBuilder(
          listenable: selection,
          builder: (context, _) => ShareDetailsPage(
            transfer: detailEntry?.transfer ?? selection.latestTransfer,
            status: detailEntry?.status ?? selection.transferStatus,
            onBack: () => _back(context),
            onPreviewRetrieve: () => onNavigate(AppScreen.retrieve),
          ),
        );
      case AppScreen.landing:
        return LandingPage(onGetStarted: () => onNavigate(AppScreen.upload));
      case AppScreen.retrieve:
        return const SizedBox.shrink();
    }
  }
}

class _CompactNavItem extends StatelessWidget {
  const _CompactNavItem({
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: selected
              ? const Color(0xFF13385E)
              : Colors.transparent,
          foregroundColor: selected ? AppColors.blueLight : AppColors.muted,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          minimumSize: const Size(0, 36),
        ),
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: selected ? const Color(0xFF13385E) : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(7),
          child: SizedBox(
            height: 42,
            child: Row(
              children: [
                const SizedBox(width: 13),
                Icon(
                  icon,
                  size: 17,
                  color: selected ? AppColors.blueLight : AppColors.muted,
                ),
                const SizedBox(width: 11),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    color: selected ? AppColors.text : AppColors.muted,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
