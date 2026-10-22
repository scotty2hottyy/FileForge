import 'dart:async';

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
part 'screens/conversion_pages.dart';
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

enum AppScreen { landing, upload, details, retrieve, convert, complete }

abstract final class AppColors {
  static const background = Color(0xFF081321);
  static const surface = Color(0xFF0D1B2B);
  static const raised = Color(0xFF12243A);
  static const border = Color(0xFF223A55);
  static const blue = Color(0xFF1683FF);
  static const blueLight = Color(0xFF42A5FF);
  static const text = Color(0xFFE8F0FC);
  static const muted = Color(0xFF91A5C0);
  static const green = Color(0xFF18B889);
  static const amber = Color(0xFFFFBC42);
  static const red = Color(0xFFFF5E65);
}

class FileForgeApp extends StatefulWidget {
  const FileForgeApp({super.key});

  @override
  State<FileForgeApp> createState() => _FileForgeAppState();
}

class _FileForgeAppState extends State<FileForgeApp> {
  AppScreen _screen = AppScreen.upload;

  final _selection = FileSelectionController();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  void _show(AppScreen screen) => setState(() => _screen = screen);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FileForge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColors.background,
        colorScheme: const ColorScheme.dark(
          primary: AppColors.blue,
          surface: AppColors.surface,
          onSurface: AppColors.text,
        ),
        fontFamily: 'Roboto',
        useMaterial3: true,
      ),
      home: _screen == AppScreen.landing
          ? LandingPage(onGetStarted: () => _show(AppScreen.upload))
          : AppShell(screen: _screen, onNavigate: _show, selection: _selection),
    );
  }
}
