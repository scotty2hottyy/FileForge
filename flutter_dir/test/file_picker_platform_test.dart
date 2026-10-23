import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dir/main.dart';

import 'file_selection_test.dart' show TestFile;

class RecordingPicker extends FilePickerPlatform {
  int calls = 0;
  List<PlatformFile> results = [];

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    calls++;
    expect(type, FileType.any);
    return results;
  }
}

void main() {
  testWidgets(
    'Home invokes the platform multi-file picker',
    (tester) async {
      final originalPicker = FilePickerPlatform.instance;
      final picker = RecordingPicker();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = originalPicker);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('desktop_drop'),
        (_) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('desktop_drop'),
          null,
        ),
      );
      final selection =
          FileSelectionController(); // Exercise the production picker callback.
      addTearDown(selection.dispose);
      picker.results = [
        TestFile('first.pdf', 1024),
        TestFile('second.txt', 10),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UploadPage(selection: selection, onOpenRetrieve: () {}),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('file-drop-zone')));
      await tester.pumpAndSettle();
      expect(picker.calls, 1);
      expect(find.text('Selected files (2)'), findsOneWidget);
      expect(find.text('first.pdf'), findsOneWidget);
      expect(find.text('second.txt'), findsOneWidget);

      picker.results = [TestFile('third.csv', 12)];
      await tester.tap(find.text('Add more files'));
      await tester.pumpAndSettle();
      expect(picker.calls, 2);
      expect(find.text('Selected files (3)'), findsOneWidget);

      picker.results = []; // Native cancellation.
      await tester.tap(find.text('Add more files'));
      await tester.pumpAndSettle();
      expect(selection.files.length, 3);
      expect(selection.error, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );

  test('selection accepts Android content and browser blob URIs without disk paths', () async {
    final selection = FileSelectionController(
      picker: () async => [
        TestFile(
          'android.pdf',
          100,
          location: 'content://documents/document/42',
        ),
        TestFile(
          'browser.txt',
          200,
          location: 'blob:https://fileforge.test/123',
        ),
      ],
    );
    addTearDown(selection.dispose);
    await selection.pickFiles();
    expect(selection.files.map((file) => file.name), [
      'android.pdf',
      'browser.txt',
    ]);
    expect(selection.files.map((file) => file.bytes), [100, 200]);
    expect(selection.error, isNull);
    await selection.pickFiles();
    expect(selection.files.length, 2);
  });
}
