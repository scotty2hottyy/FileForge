import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_dir/main.dart';

import 'local_actions_test.dart' show SavePicker;

void main() {
  testWidgets('QR export uses actual backend URL, not the demo link', (
    tester,
  ) async {
    const url = 'https://fileforge.sonniersolution.com/transfer/AbCd1234EfGh';
    final old = FilePickerPlatform.instance;
    final picker = SavePicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = old);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShareDetailsPage(
            onBack: () {},
            onPreviewRetrieve: () {},
            transfer: const TransferResult(
              code: 'AbCd1234EfGh',
              recipientEmail: 'test@example.com',
              fileCount: 1,
              transferUrl: url,
              files: [
                SelectedFileItem(name: 'real.txt', bytes: 4, identity: 'real'),
              ],
            ),
          ),
        ),
      ),
    );
    await expectQrUrl(tester, url);
    await tester.ensureVisible(find.text('Save QR'));
    await tester.runAsync(() async {
      final expected = await createLinkQrPng(url);
      final demo = await createLinkQrPng('https://example.com/demo');
      await tester.tap(find.text('Save QR'));
      for (var i = 0; i < 100 && picker.savedBytes == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(picker.savedBytes, orderedEquals(expected));
      expect(picker.savedBytes, isNot(orderedEquals(demo)));
      expect(expected.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    });
    await tester.pumpAndSettle();
    expect(find.text('QR image saved'), findsOneWidget);
    expect(find.text('Retrieve a file'), findsOneWidget);
  });
  testWidgets('empty details has no fake link, file or QR', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ShareDetailsPage(onBack: () {}, onPreviewRetrieve: () {}),
        ),
      ),
    );
    expect(find.text('No transfers yet'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Copy Link'), findsNothing);
    expect(find.text('project_notes.pdf'), findsNothing);
    expect(find.text('Retrieve a file'), findsOneWidget);
  });
  for (final width in [360.0, 1000.0]) {
    testWidgets('real transfer is scannable at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final selection = FileSelectionController();
      addTearDown(selection.dispose);
      selection.latestTransfer = const TransferResult(
        code: 'AbCd1234EfGh',
        recipientEmail: 'test@example.com',
        fileCount: 1,
        transferUrl:
            'https://fileforge.sonniersolution.com/transfer/AbCd1234EfGh',
        files: [
          SelectedFileItem(name: 'actual.txt', bytes: 123, identity: 'actual'),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(
            screen: AppScreen.details,
            onNavigate: (_) {},
            selection: selection,
          ),
        ),
      );
      await expectQrUrl(tester, selection.latestTransfer!.transferUrl);
      expect(
        tester.getSize(find.byType(QrImageView)).width,
        greaterThanOrEqualTo(200),
      );
      expect(find.text('actual.txt'), findsOneWidget);
      expect(find.text('AbCd1234EfGh'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(
            screen: AppScreen.upload,
            onNavigate: (_) {},
            selection: selection,
          ),
        ),
      );
      expect(find.text('actual.txt'), findsOneWidget);
      expect(find.text('123 B'), findsOneWidget);
      expect(find.text('project_notes.pdf'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> expectQrUrl(WidgetTester tester, String url) async {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(QrImageView),
      matching: find.byType(CustomPaint),
    ),
  );
  await tester.runAsync(() async {
    final actual = await (paint.painter! as QrPainter).toImageData(200);
    final expected = await QrPainter(
      data: url,
      version: QrVersions.auto,
      gapless: true,
    ).toImageData(200);
    expect(
      actual!.buffer.asUint8List(),
      orderedEquals(expected!.buffer.asUint8List()),
    );
  });
}
