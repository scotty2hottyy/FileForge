import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dir/main.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'file_selection_test.dart' show TestFile;

class MemoryHistory extends TransferHistoryStore {
  String? value;
  bool fail = false;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async {
    if (fail) throw StateError('disk unavailable');
    this.value = value;
  }
}

class FakeUploads extends UploadService {
  int uploads = 0;
  final Map<String, String?> statuses = {};
  final List<String> checked = [];
  Completer<void>? pending;
  bool fail = false;
  @override
  Future<TransferResult> upload({
    required List<SelectedFileItem> files,
    required String recipientEmail,
    required String token,
  }) async {
    if (pending != null) await pending!.future;
    if (fail) throw const UploadFailure('Network failure');
    uploads++;
    return TransferResult(
      code: 'Code000$uploads',
      recipientEmail: recipientEmail,
      fileCount: files.length,
      transferUrl:
          'https://fileforge.sonniersolution.com/transfer/Code000$uploads',
      files: files,
      jobId: 'job-$uploads',
    );
  }

  @override
  Future<String?> fetchJobStatus({
    required String jobId,
    required String token,
  }) async {
    checked.add(jobId);
    return statuses.containsKey(jobId) ? statuses[jobId] : 'submitted';
  }
}

Future<void> upload(FileSelectionController controller) async {
  controller.recipientEmail.text = 'test@example.com';
  await controller.pickFiles();
  expect(await controller.upload(() async => 'private-test-key'), isTrue);
  await controller.historySaved;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('theme toggle preserves navigation and selected files', (tester) async {
    lightModeNotifier.value = false;
    addTearDown(() => lightModeNotifier.value = false);
    final selection = FileSelectionController(
      picker: () async => [TestFile('kept.txt', 12)],
      historyStore: MemoryHistory(),
    );
    addTearDown(selection.dispose);
    await selection.pickFiles();
    await tester.pumpWidget(FileForgeApp(selection: selection));
    await tester.pumpAndSettle();
    await tester.tap(find.text('My Files'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Use light mode'));
    await tester.pumpAndSettle();
    expect(find.text('Recent transfers'), findsOneWidget);
    expect(Theme.of(tester.element(find.text('Recent transfers'))).brightness,
        Brightness.light);
    expect(selection.files.single.name, 'kept.txt');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(RecipientEmailInput), findsOneWidget);
    expect(selection.files.single.name, 'kept.txt');
    await tester.tap(find.byTooltip('Use dark mode'));
    await tester.pumpAndSettle();
    expect(lightModeNotifier.value, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('multiple transfers persist metadata, refresh each job, and retain terminal status', () async {
    final service = FakeUploads();
    final store = MemoryHistory();
    var name = 'one.txt';
    final controller = FileSelectionController(
      picker: () async => [TestFile(name, 12)],
      uploadService: service,
      historyStore: store,
    );
    addTearDown(controller.dispose);
    await upload(controller);
    name = 'two.png';
    await upload(controller);
    expect(controller.history.map((entry) => entry.title), [
      'two.png',
      'one.txt',
    ]);
    expect(store.value, isNot(contains('private-test-key')));
    expect(store.value, isNot(contains('openRead')));
    service.statuses.addAll({'job-1': 'downloaded', 'job-2': 'expired'});
    await controller.refreshStatus();
    await controller.historySaved;
    expect(service.checked.toSet(), {'job-1', 'job-2'});
    expect(controller.history.map((entry) => entry.status), [
      'expired',
      'downloaded',
    ]);
    final restored = FileSelectionController(
      historyStore: store,
      uploadService: service,
    );
    addTearDown(restored.dispose);
    await restored.restoreHistory();
    expect(restored.history.length, 2);
    expect(
      restored.history.first.transfer!.transferUrl,
      controller.history.first.transfer!.transferUrl,
    );
    expect(restored.hasStatusKey, isFalse);
    expect(restored.history.first.files.first.openRead, isNull);
    await restored.refreshStatus();
    expect(service.checked.length, 2);
  });

  test(
    'uploading, failed and interrupted states do not claim server completion',
    () async {
      final service = FakeUploads()..pending = Completer<void>();
      final store = MemoryHistory();
      final controller = FileSelectionController(
        picker: () async => [TestFile('file.txt', 1)],
        uploadService: service,
        historyStore: store,
      );
      addTearDown(controller.dispose);
      controller.recipientEmail.text = 'test@example.com';
      await controller.pickFiles();
      final attempt = controller.upload(() async => 'private-test-key');
      await Future<void>.delayed(Duration.zero);
      await controller.historySaved;
      expect(controller.history.single.status, 'uploading');
      expect(await controller.upload(() async => 'unused'), isFalse);
      final restored = FileSelectionController(historyStore: store);
      addTearDown(restored.dispose);
      await restored.restoreHistory();
      expect(restored.history.single.status, 'interrupted');
      expect(restored.history.single.transfer, isNull);
      service.fail = true;
      service.pending!.complete();
      expect(await attempt, isFalse);
      expect(controller.history.single.status, 'failed');
      expect(controller.files, isNotEmpty);
    },
  );

  test('restored pending entries require authorization; failed refresh keeps last known status', () async {
    final store = MemoryHistory();
    final service = FakeUploads();
    final original = FileSelectionController(
      picker: () async => [TestFile('one.txt', 1)],
      historyStore: store,
      uploadService: service,
    );
    await upload(original);
    original.dispose();
    final controller = FileSelectionController(
      historyStore: store,
      uploadService: service,
    );
    addTearDown(controller.dispose);
    await controller.restoreHistory();
    await controller.refreshStatus();
    expect(service.checked, isEmpty);
    service.statuses['job-1'] = null;
    await controller.authorizeStatusRefresh(() async => 'key');
    expect(controller.history.single.status, 'submitted');
    expect(controller.statusWarning, isNotNull);
    expect(controller.hasStatusKey, isFalse);
    service.statuses['job-1'] = 'downloaded';
    await controller.authorizeStatusRefresh(() async => 'key');
    expect(controller.history.single.status, 'downloaded');
  });

  test('preferences survive controller restart; corrupt entries and storage errors are handled', () async {
    final controller = FileSelectionController(
      picker: () async => [TestFile('saved.txt', 1)],
      uploadService: FakeUploads(),
    );
    await upload(controller);
    controller.dispose();
    final restored = FileSelectionController();
    addTearDown(restored.dispose);
    await restored.restoreHistory();
    expect(restored.history.single.title, 'saved.txt');
    final store = MemoryHistory()..value = '[{"invalid":true}]';
    final bad = FileSelectionController(historyStore: store);
    addTearDown(bad.dispose);
    await bad.restoreHistory();
    expect(bad.history, isEmpty);
    expect(bad.historyWarning, isNotNull);
    store.fail = true;
    final sessionOnly = FileSelectionController(
      historyStore: store,
      picker: () async => [TestFile('still-uploaded.txt', 1)],
      uploadService: FakeUploads(),
    );
    addTearDown(sessionOnly.dispose);
    await upload(sessionOnly);
    expect(sessionOnly.history.single.status, 'submitted');
    expect(sessionOnly.historyWarning, contains('could not be saved'));
  });

  test('job response must match requested ID and supported status', () async {
    for (final body in [
      {'job_id': 'other', 'status': 'downloaded'},
      {'job_id': 'job', 'status': 'invented'},
      {'job_id': 'job', 'status': 'downloaded'},
    ]) {
      final service = UploadService(
        clientFactory: () => MockClient((request) async {
          expect(request.followRedirects, isFalse);
          expect(request.headers['Authorization'], 'Bearer key');
          return http.Response(jsonEncode(body), 200);
        }),
      );
      expect(
        await service.fetchJobStatus(jobId: 'job', token: 'key'),
        body['job_id'] == 'job' && body['status'] == 'downloaded'
            ? 'downloaded'
            : isNull,
      );
    }
  });

  for (final width in [390.0, 1100.0]) {
    testWidgets(
      'history, nested retrieval, dialogs and Android Back at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final store = MemoryHistory();
        var name = 'first.txt';
        final controller = FileSelectionController(
          picker: () async => [TestFile(name, 1)],
          uploadService: FakeUploads(),
          historyStore: store,
        );
        await upload(controller);
        name = 'second.txt';
        await upload(controller);
        controller.dispose();
        // Restore to exercise the status authorization dialog without storing credentials.
        final restored = FileSelectionController(historyStore: store);
        addTearDown(restored.dispose);
        await tester.pumpWidget(FileForgeApp(selection: restored));
        await tester.pumpAndSettle();
        await tester.tap(find.text('My Files'));
        await tester.pumpAndSettle();
        expect(find.text('first.txt'), findsOneWidget);
        expect(find.text('second.txt'), findsOneWidget);
        await tester.tap(find.text('Authorize status refresh'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Recent transfers'), findsOneWidget);
        await tester.tap(find.text('first.txt'));
        await tester.pumpAndSettle();
        expect(find.text('Code0001'), findsOneWidget);
        expect(find.text('Code0002'), findsNothing);
        await tester.ensureVisible(find.text('Retrieve a file'));
        await tester.tap(find.text('Retrieve a file'));
        await tester.pumpAndSettle();
        expect(find.text('Retrieve File'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Code0001'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Recent transfers'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Upload File'), findsOneWidget);
        expect(
          Navigator.of(tester.element(find.text('Upload File'))).canPop(),
          isFalse,
        );
        await tester.tap(find.text('My Files'));
        await tester.pumpAndSettle();
        expect(find.text('first.txt'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Home retrieval validates empty codes then opens real URL using shared service',
    (tester) async {
      final controller = FileSelectionController(historyStore: MemoryHistory());
      addTearDown(controller.dispose);
      Uri? opened;
      var requests = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UploadPage(
              selection: controller,
              onOpenRetrieve: () {},
              retrievalService: RetrievalService(
                clientFactory: () => MockClient((request) async {
                  requests++;
                  return http.Response('', 200);
                }),
              ),
              openBrowser: (uri) async {
                opened = uri;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Retrieve Files'));
      await tester.tap(find.text('Retrieve Files'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Enter a valid transfer code'),
        findsOneWidget,
      );
      expect(requests, 0);
      await tester.enterText(find.byType(TextField).last, 'AbCd1234EfGh');
      await tester.ensureVisible(find.text('Retrieve Files'));
      await tester.tap(find.text('Retrieve Files'));
      await tester.pumpAndSettle();
      expect(
        opened.toString(),
        'https://fileforge.sonniersolution.com/transfer/AbCd1234EfGh',
      );
      expect(requests, 1);
      expect(
        find.text('Download page opened in your browser.'),
        findsOneWidget,
      );
    },
  );
}
