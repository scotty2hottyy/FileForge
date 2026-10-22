import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_dir/main.dart';

import 'file_selection_test.dart' show TestFile;

class SavePicker extends FilePickerPlatform {
  Uint8List? savedBytes;
  Uri? result = Uri.parse('file:///tmp/fileforge-link-qr.png');
  bool fail = false;
  int calls = 0;
  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    calls++;
    if (fail) throw PlatformException(code: 'save_failed');
    expect(fileName, 'fileforge-link-qr.png');
    expect(mimeType, 'image/png');
    savedBytes = bytes;
    return result;
  }
}

const testLink = 'https://fileforge.sonniersolution.com/transfer/AbCd1234EfGh';
const testCode = 'AbCd1234EfGh';
const testTransfer = TransferResult(
  code: testCode,
  recipientEmail: 'test@example.com',
  fileCount: 1,
  transferUrl: testLink,
  files: [
    SelectedFileItem(name: 'fixture.txt', bytes: 12, identity: 'fixture'),
  ],
);

Future<void> details(WidgetTester tester) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: ShareDetailsPage(
        transfer: testTransfer,
        onBack: () {},
        onPreviewRetrieve: () {},
      ),
    ),
  ),
);

void main() {
  testWidgets('copy buttons copy the displayed values and report errors', (
    tester,
  ) async {
    String? clipboard;
    var fail = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          if (fail) throw PlatformException(code: 'denied');
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await details(tester);
    for (final entry in {
      'Copy Link': testLink,
      'Copy Code': testCode,
      'Copy Link & Code': 'Link: $testLink\nAccess code: $testCode',
    }.entries) {
      await tester.ensureVisible(find.text(entry.key));
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      expect(clipboard, entry.value);
      expect(find.text('Copied to clipboard'), findsOneWidget);
    }
    fail = true;
    await tester.ensureVisible(find.text('Copy Link'));
    await tester.tap(find.text('Copy Link'));
    await tester.pumpAndSettle();
    expect(find.text('Could not copy. Please try again.'), findsOneWidget);
  });

  testWidgets('QR button saves an actual PNG and handles cancel and failure', (
    tester,
  ) async {
    final oldPicker = FilePickerPlatform.instance;
    final picker = SavePicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = oldPicker);
    await details(tester);
    Future<void> save() async {
      await tester.ensureVisible(find.text('Save QR'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Save QR'));
        // Let the engine finish PNG encoding outside the fake test clock.
        for (
          var i = 0;
          i < 100 &&
              picker.savedBytes == null &&
              !picker.fail &&
              picker.calls == 0;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
    }

    await save();
    expect(picker.savedBytes!.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    final header = ByteData.sublistView(picker.savedBytes!);
    expect(header.getUint32(16), 512);
    expect(header.getUint32(20), 512);
    expect(find.text('QR image saved'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    picker.result = null;
    await save();
    expect(find.text('QR image saved'), findsNothing);
    picker.fail = true;
    await save();
    expect(
      find.text('Could not save the QR image. Please try again.'),
      findsOneWidget,
    );
    expect(picker.calls, 3);
  });

  testWidgets('Learn More opens and closes the feature explanation', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: LandingPage(onGetStarted: () {})),
    );
    await tester.ensureVisible(find.text('Learn More'));
    await tester.tap(find.text('Learn More'));
    await tester.pumpAndSettle();
    expect(find.text('About FileForge'), findsOneWidget);
    expect(
      find.textContaining(
        'Uploads require a development API key and email the recipient a download link.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('About FileForge'), findsNothing);
  });

  for (final width in [430.0, 1000.0]) {
    testWidgets('Settings clear requires confirmation at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final selection = FileSelectionController(
        picker: () async => [TestFile('local.txt', 10)],
      );
      addTearDown(selection.dispose);
      await selection.pickFiles();
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(
            screen: AppScreen.upload,
            onNavigate: (_) {},
            selection: selection,
          ),
        ),
      );
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected files'), findsOneWidget);
      await tester.tap(find.text('Clear selected files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(selection.files.length, 1);
      await tester.tap(find.text('Clear selected files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(selection.files, isEmpty);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Clear selected files'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Selected files (0)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
