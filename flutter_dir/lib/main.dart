import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:url_launcher/url_launcher.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';

part 'screens/landing_page.dart';
part 'screens/app_shell.dart';
part 'screens/upload_page.dart';
part 'screens/share_details_page.dart';
part 'screens/retrieve_page.dart';
part 'screens/history_page.dart';
part 'widgets/receive_files_form.dart';
part 'models/transfer_history.dart';
part 'models/selected_file_item.dart';
part 'models/file_selection.dart';
part 'models/upload_service.dart';
part 'models/retrieval_service.dart';
part 'widgets/upload_credentials.dart';
part 'widgets/brand_mark.dart';
part 'widgets/buttons.dart';
part 'widgets/file_type_icon.dart';
part 'widgets/inputs.dart';
part 'widgets/local_actions.dart';
part 'widgets/layout.dart';
part 'widgets/status_pill.dart';

void main() {
  runApp(const FileForgeApp());
}

enum AppScreen { landing, upload, history, details, retrieve }

final ValueNotifier<bool> lightModeNotifier = ValueNotifier<bool>(false);

abstract final class AppColors {
  static bool get _light => lightModeNotifier.value;
  static Color get background =>
      _light ? const Color(0xFFF3F6FB) : const Color(0xFF081321);
  static Color get surface =>
      _light ? const Color(0xFFFFFFFF) : const Color(0xFF0D1B2B);
  static Color get raised =>
      _light ? const Color(0xFFE9EFF8) : const Color(0xFF12243A);
  static Color get border =>
      _light ? const Color(0xFFD0DAE8) : const Color(0xFF223A55);
  static const blue = Color(0xFF1683FF);
  static const blueLight = Color(0xFF42A5FF);
  static Color get text =>
      _light ? const Color(0xFF0F1C2E) : const Color(0xFFE8F0FC);
  static Color get muted =>
      _light ? const Color(0xFF5B6B82) : const Color(0xFF91A5C0);
  static const green = Color(0xFF18B889);
  static const amber = Color(0xFFFFBC42);
  static const red = Color(0xFFFF5E65);
}

class FileForgeApp extends StatefulWidget {
  const FileForgeApp({super.key, this.selection});
  final FileSelectionController? selection;

  @override
  State<FileForgeApp> createState() => _FileForgeAppState();
}

class _FileForgeAppState extends State<FileForgeApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final FileSelectionController _selection;

  @override
  void initState() {
    super.initState();
    _selection = widget.selection ?? FileSelectionController();
    unawaited(_selection.restoreHistory());
  }

  @override
  void dispose() {
    if (widget.selection == null) _selection.dispose();
    super.dispose();
  }

  void _show(AppScreen screen, {TransferHistoryEntry? entry}) {
    if (screen == AppScreen.upload) {
      _navigator.currentState!.popUntil((route) => route.isFirst);
    } else {
      _navigator.currentState!.pushNamed(screen.name, arguments: entry);
    }
  }

  Widget _screen(AppScreen screen, [TransferHistoryEntry? entry]) => AppShell(
    screen: screen,
    selection: _selection,
    detailEntry: entry,
    onNavigate: (target) {
      if (target != screen) _show(target);
    },
    onOpenTransfer: (entry) => _show(AppScreen.details, entry: entry),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: lightModeNotifier,
      builder: (context, light, _) => MaterialApp(
        title: 'FileForge',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: light ? Brightness.light : Brightness.dark,
          scaffoldBackgroundColor: AppColors.background,
          colorScheme: light
              ? ColorScheme.light(
                  primary: AppColors.blue,
                  surface: AppColors.surface,
                  onSurface: AppColors.text,
                )
              : ColorScheme.dark(
                  primary: AppColors.blue,
                  surface: AppColors.surface,
                  onSurface: AppColors.text,
                ),
          fontFamily: 'Roboto',
          useMaterial3: true,
        ),
        navigatorKey: _navigator,
        home: _screen(AppScreen.upload),
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => _screen(
            AppScreen.values.byName(settings.name!),
            settings.arguments as TransferHistoryEntry?,
          ),
        ),
      ),
    );
  }
}
