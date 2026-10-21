part of '../main.dart';

class AppShell extends StatelessWidget {
  const AppShell({
    required this.screen,
    required this.onNavigate,
    required this.selection,
    super.key,
  });

  final FileSelectionController selection;
  final AppScreen screen;
  final ValueChanged<AppScreen> onNavigate;

  @override
  Widget build(BuildContext context) {
    final isStandalone = screen == AppScreen.retrieve;
    if (isStandalone) {
      return RetrievePage(
        onBack: () => onNavigate(AppScreen.upload),
        onContinue: () => onNavigate(AppScreen.complete),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                _AppHeader(),
                if (compact)
                  _CompactNavigation(
                    screen: screen,
                    onNavigate: onNavigate,
                    onSettings: () => _showLocalSettings(context, selection),
                  ),
                Expanded(
                  child: Row(
                    children: [
                      if (!compact)
                        _Sidebar(
                          screen: screen,
                          onNavigate: onNavigate,
                          onSettings: () =>
                              _showLocalSettings(context, selection),
                        ),
                      Expanded(child: _screenContent(context)),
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

  Widget _screenContent(BuildContext context) {
    switch (screen) {
      case AppScreen.upload:
        return UploadPage(
          selection: selection,
          onUploaded: () => onNavigate(AppScreen.details),
          onOpenDetails: () => onNavigate(AppScreen.details),
        );
      case AppScreen.details:
        return ListenableBuilder(
          listenable: selection,
          builder: (context, _) => ShareDetailsPage(
            transfer: selection.latestTransfer,
            status: selection.transferStatus,
            onBack: () => onNavigate(AppScreen.upload),
            onPreviewRetrieve: () => onNavigate(AppScreen.retrieve),
          ),
        );
      case AppScreen.convert:
        return ConversionPage(
          onPreviewComplete: () => onNavigate(AppScreen.complete),
        );
      case AppScreen.complete:
        return CompletionPage(
          onConvertAnother: () => onNavigate(AppScreen.convert),
        );
      case AppScreen.landing:
      case AppScreen.retrieve:
        return const SizedBox.shrink();
    }
  }
}

class _AppHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 66,
      padding: const EdgeInsets.symmetric(horizontal: 25),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          const BrandMark(),
          const Spacer(),
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: AppColors.raised,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.person_rounded,
              size: 19,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.screen,
    required this.onNavigate,
    required this.onSettings,
  });

  final VoidCallback onSettings;

  final AppScreen screen;
  final ValueChanged<AppScreen> onNavigate;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 208,
      padding: const EdgeInsets.fromLTRB(16, 20, 14, 16),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        children: [
          _NavItem(
            icon: Icons.home_outlined,
            label: 'Home',
            selected: screen == AppScreen.upload,
            onTap: () => onNavigate(AppScreen.upload),
          ),
          _NavItem(
            icon: Icons.folder_open_outlined,
            label: 'My Files',
            selected: screen == AppScreen.details,
            onTap: () => onNavigate(AppScreen.details),
          ),
          _NavItem(
            icon: Icons.swap_horiz_rounded,
            label: 'Convert',
            selected:
                screen == AppScreen.convert || screen == AppScreen.complete,
            onTap: () => onNavigate(AppScreen.convert),
          ),
          _NavItem(
            icon: Icons.settings_outlined,
            label: 'Settings',
            selected: false,
            onTap: onSettings,
          ),
        ],
      ),
    );
  }
}

class _CompactNavigation extends StatelessWidget {
  const _CompactNavigation({
    required this.screen,
    required this.onNavigate,
    required this.onSettings,
  });

  final VoidCallback onSettings;

  final AppScreen screen;
  final ValueChanged<AppScreen> onNavigate;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 54,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            _CompactNavItem(
              label: 'Home',
              selected: screen == AppScreen.upload,
              onTap: () => onNavigate(AppScreen.upload),
            ),
            _CompactNavItem(
              label: 'My Files',
              selected: screen == AppScreen.details,
              onTap: () => onNavigate(AppScreen.details),
            ),
            _CompactNavItem(
              label: 'Convert',
              selected:
                  screen == AppScreen.convert || screen == AppScreen.complete,
              onTap: () => onNavigate(AppScreen.convert),
            ),
            _CompactNavItem(label: 'Settings', onTap: onSettings),
          ],
        ),
      ),
    );
  }
}

void _doNothing() {}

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
