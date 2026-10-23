import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dir/main.dart';

final class TestFile extends PlatformFile {
  TestFile(this.name, this.bytes, {String? location})
    : uri = Uri.parse(location ?? 'file:///tmp/$name');
  @override
  final String name;
  final int? bytes;
  @override
  final Uri uri;
  @override
  int? lengthSync() => bytes;
  @override
  Future<int?> length() async => bytes;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('No content reads in selection');
}

void main() {
  test('metadata handles extensions, zero bytes, and binary size units', () {
    const file = SelectedFileItem(
      name: 'REPORT.PdF',
      bytes: 1536,
      identity: '1',
    );
    expect(file.type, 'PDF');
    expect(file.size, '1.5 KB');
    for (final name in ['README', '.gitignore', 'name.']) {
      final item = SelectedFileItem(name: name, bytes: 0, identity: name);
      expect(item.type, 'FILE');
      expect(item.size, '0 B');
    }
  });

  test('picker appends, deduplicates identities, and cancellation preserves selection', () async {
    var results = <PlatformFile>[
      TestFile('one.pdf', 1024),
      TestFile('two.txt', 0),
    ];
    final selection = FileSelectionController(picker: () async => results);
    addTearDown(selection.dispose);
    await selection.pickFiles();
    results = [
      TestFile('one.pdf', 1024),
      TestFile('one.pdf', 1024, location: 'file:///elsewhere/one.pdf'),
    ];
    await selection.pickFiles();
    expect(selection.files.length, 3);
    results = [];
    await selection.pickFiles();
    expect(selection.files.length, 3);
    expect(selection.error, isNull);
    selection.removeAt(1);
    expect(selection.files.length, 2);
  });

  test('picker errors and unreadable files are recoverable', () async {
    var fail = true;
    final selection = FileSelectionController(
      picker: () async {
        if (fail) throw PlatformException(code: 'unavailable');
        return [TestFile('bad.txt', null), TestFile('good.txt', 5)];
      },
    );
    addTearDown(selection.dispose);
    await selection.pickFiles();
    expect(selection.error, contains('Could not open'));
    expect(selection.busy, isFalse);
    fail = false;
    await selection.pickFiles();
    expect(selection.files.single.name, 'good.txt');
    expect(selection.error, contains('could not be read'));
  });

  test(
    'only one picker opens, and completion after disposal is safe',
    () async {
      final pending = Completer<List<PlatformFile>>();
      var calls = 0;
      final selection = FileSelectionController(
        picker: () {
          calls++;
          return pending.future;
        },
      );
      final first = selection.pickFiles();
      await selection.pickFiles();
      expect(calls, 1);
      selection.dispose();
      pending.complete([TestFile('late.txt', 1)]);
      await first;
      expect(selection.files, isEmpty);
    },
  );

  test(
    'drops append files, deduplicate picker paths, and skip folders',
    () async {
      final selection = FileSelectionController(
        picker: () async => [TestFile('same.txt', 3)],
      );
      addTearDown(selection.dispose);
      await selection.pickFiles();
      await selection.addDroppedFiles([
        DropItemFile.fromData(
          Uint8List(3),
          name: 'same.txt',
          path: '/tmp/same.txt',
        ),
        DropItemDirectory('/tmp/folder', []),
        DropItemFile.fromData(
          Uint8List(7),
          name: 'new.csv',
          path: '/tmp/new.csv',
        ),
      ]);
      expect(selection.files.map((f) => f.name), ['same.txt', 'new.csv']);
      expect(selection.files.last.bytes, 7);
      expect(selection.error, contains('folders'));
    },
  );

  testWidgets('phone picker, append/remove, labels, and navigation retention', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var results = <PlatformFile>[
      TestFile('alpha.pdf', 2048),
      TestFile('beta.txt', 0),
    ];
    final selection = FileSelectionController(picker: () async => results);
    addTearDown(selection.dispose);
    var screen = AppScreen.upload;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => AppShell(
            screen: screen,
            selection: selection,
            onNavigate: (next) => setState(() => screen = next),
          ),
        ),
      ),
    );
    expect(find.byType(DropTarget), findsNothing);
    expect(find.text('Selected files (0)'), findsOneWidget);
    expect(find.textContaining('No files selected.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Upload'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const Key('file-drop-zone')));
    await tester.pumpAndSettle();
    expect(find.text('alpha.pdf'), findsOneWidget);
    expect(find.text('PDF · 2.0 KB'), findsOneWidget);
    expect(find.text('Selected files (2)'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Upload 2 Files'),
          )
          .onPressed,
      isNotNull,
    );
    results = [TestFile('gamma.csv', 10)];
    await tester.tap(find.text('Add more files'));
    await tester.pumpAndSettle();
    expect(find.text('Selected files (3)'), findsOneWidget);
    await tester.tap(find.text('My Files').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('gamma.csv'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip('Remove file').first);
      await tester.pumpAndSettle();
      if (i == 1) expect(find.text('Upload 1 File'), findsOneWidget);
    }
    expect(find.text('Selected files (0)'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Upload'))
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop drop target passes dropped files to local state', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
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
    final selection = FileSelectionController(picker: () async => []);
    addTearDown(selection.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UploadPage(selection: selection, onOpenRetrieve: () {}),
        ),
      ),
    );
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    target.onDragDone!(
      DropDoneDetails(
        files: [
          DropItemFile.fromData(
            Uint8List(20),
            name: 'dropped.txt',
            path: '/tmp/dropped.txt',
          ),
        ],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('dropped.txt'), findsOneWidget);
    expect(find.text('Selected files (1)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    debugDefaultTargetPlatformOverride = null;
  });
}
