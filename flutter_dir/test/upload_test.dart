import 'package:desktop_drop/desktop_drop.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dir/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

const testToken = 'unit-test-token-not-a-real-credential';
const testEmail = 'recipient@example.com';
const testUrl = 'https://fileforge.sonniersolution.com/transfer/TestCode1234';

String confirmation(int count, {String url = testUrl}) => jsonEncode({
  'code': 'TestCode1234',
  'recipient_email': testEmail,
  'file_count': count,
  'transfer_url': url,
});

class RecordingClient extends http.BaseClient {
  RecordingClient(this.respond);
  final Future<http.StreamedResponse> Function(http.MultipartRequest) respond;
  int calls = 0;
  bool closed = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    calls++;
    return respond(request as http.MultipartRequest);
  }

  @override
  void close() {
    closed = true;
  }
}

http.StreamedResponse response(String body, [int status = 200]) =>
    http.StreamedResponse(Stream.value(utf8.encode(body)), status);

final class TransferFile extends PlatformFile {
  TransferFile(this.name, this.contents);
  @override
  final String name;
  final List<int> contents;
  @override
  Uri get uri => Uri.parse('content://test/$name');
  @override
  int? lengthSync() => contents.length;
  @override
  Future<int?> length() async => contents.length;
  @override
  Stream<Uint8List> readAsByteStream() =>
      Stream.value(Uint8List.fromList(contents));
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unused file API');
}

SelectedFileItem selected(String name, String content) => SelectedFileItem(
  name: name,
  bytes: utf8.encode(content).length,
  identity: name,
  openRead: () => Stream.value(utf8.encode(content)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('dropped files retain a readable stream for multipart upload', () async {
    final client = RecordingClient((request) async {
      expect(
        await request.finalize().bytesToString(),
        contains('dropped payload'),
      );
      return response(confirmation(1));
    });
    final selection = FileSelectionController(
      uploadService: UploadService(clientFactory: () => client),
    );
    addTearDown(selection.dispose);
    await selection.addDroppedFiles([
      DropItemFile.fromData(
        Uint8List.fromList(utf8.encode('dropped payload')),
        name: 'drop.txt',
        path: '/tmp/drop.txt',
      ),
    ]);
    selection.recipientEmail.text = testEmail;
    expect(await selection.upload(() async => testToken), isTrue);
    expect(selection.latestTransfer!.files.single.name, 'drop.txt');
  });

  test(
    'failed upload preserves selection and retry reads a fresh stream',
    () async {
      var attempt = 0;
      final selection = FileSelectionController(
        picker: () async => [
          TransferFile('retry.txt', utf8.encode('retry payload')),
        ],
        uploadService: UploadService(
          clientFactory: () => RecordingClient((request) async {
            expect(
              await request.finalize().bytesToString(),
              contains('retry payload'),
            );
            if (attempt++ == 0) throw http.ClientException('offline');
            return response(confirmation(1));
          }),
        ),
      );
      addTearDown(selection.dispose);
      await selection.pickFiles();
      selection.recipientEmail.text = testEmail;
      expect(await selection.upload(() async => testToken), isFalse);
      expect(selection.files.single.name, 'retry.txt');
      expect(selection.latestTransfer, isNull);
      expect(selection.error, contains('Could not complete'));
      expect(selection.busy, isFalse);
      expect(
        await selection.upload(
          () async => throw StateError('Should reuse session credential'),
        ),
        isTrue,
      );
      expect(selection.error, isNull);
    },
  );

  test(
    'multipart sends every file, recipient and Bearer header to HTTPS endpoint',
    () async {
      final files = [
        selected('notes.txt', 'hello world'),
        selected('résumé.csv', 'a,b\n1,2'),
      ];
      final client = RecordingClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url,
          Uri.parse('https://fileforge.sonniersolution.com/upload'),
        );
        expect(request.followRedirects, isFalse);
        expect(request.headers['Authorization'], 'Bearer $testToken');
        expect(request.fields, {'recipient_email': testEmail});
        expect(request.files.map((f) => f.field), ['files', 'files']);
        expect(request.files.map((f) => f.filename), [
          'notes.txt',
          'résumé.csv',
        ]);
        final body = await request.finalize().bytesToString();
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data; boundary='),
        );
        expect(body, contains('name="recipient_email"'));
        expect(body, contains('hello world'));
        expect(body, contains('a,b\n1,2'));
        return response(confirmation(2));
      });
      final result = await UploadService(
        clientFactory: () => client,
      ).upload(files: files, recipientEmail: ' $testEmail ', token: testToken);
      expect(result.transferUrl, testUrl);
      expect(result.fileCount, 2);
      expect(result.files.first.name, 'notes.txt');
      expect(client.closed, isTrue);
    },
  );

  for (final status in [400, 401, 403, 413, 422, 500, 502]) {
    test(
      'HTTP $status is surfaced with status/detail and credentials redacted',
      () async {
        final client = RecordingClient(
          (_) async =>
              response(jsonEncode({'detail': 'Rejected $testToken'}), status),
        );
        await expectLater(
          UploadService(clientFactory: () => client).upload(
            files: [selected('a.txt', 'a')],
            recipientEmail: testEmail,
            token: testToken,
          ),
          throwsA(
            isA<UploadFailure>()
                .having((e) => e.statusCode, 'status', status)
                .having(
                  (e) => e.message,
                  'redacted',
                  allOf(
                    contains('Rejected [redacted]'),
                    isNot(contains(testToken)),
                  ),
                ),
          ),
        );
        expect(client.closed, isTrue);
      },
    );
  }

  test('non-JSON server errors use a safe fallback', () async {
    final client = RecordingClient(
      (_) async => response('<html>Gateway down</html>', 503),
    );
    await expectLater(
      UploadService(clientFactory: () => client).upload(
        files: [selected('a', 'a')],
        recipientEmail: testEmail,
        token: testToken,
      ),
      throwsA(
        isA<UploadFailure>().having(
          (e) => e.message,
          'message',
          contains('HTTP 503'),
        ),
      ),
    );
  });

  test('malformed success, missing fields, wrong counts and unsafe URLs are rejected', () async {
    for (final body in [
      'not json',
      '{}',
      confirmation(2),
      confirmation(1, url: 'javascript:alert(1)'),
      confirmation(1, url: 'https://other.example/transfer/code'),
    ]) {
      final client = RecordingClient((_) async => response(body));
      await expectLater(
        UploadService(clientFactory: () => client).upload(
          files: [selected('a', 'a')],
          recipientEmail: testEmail,
          token: testToken,
        ),
        throwsA(
          isA<UploadFailure>().having(
            (e) => e.message,
            'message',
            contains('invalid upload confirmation'),
          ),
        ),
      );
    }
  });

  test('network and file stream errors preserve safe retry guidance', () async {
    for (final failInStream in [false, true]) {
      final client = RecordingClient((request) async {
        if (failInStream) await request.finalize().drain<void>();
        throw http.ClientException('connection failed $testToken');
      });
      final file = failInStream
          ? SelectedFileItem(
              name: 'a',
              bytes: 1,
              identity: 'a',
              openRead: () => Stream.error(StateError('file unavailable')),
            )
          : selected('a', 'a');
      await expectLater(
        UploadService(clientFactory: () => client)
            .upload(files: [file], recipientEmail: testEmail, token: testToken),
        throwsA(
          isA<UploadFailure>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('Check the recipient inbox'),
              isNot(contains(testToken)),
            ),
          ),
        ),
      );
      expect(client.closed, isTrue);
    }
  });

  test(
    'timeout closes the request client and does not retry automatically',
    () async {
      final client = RecordingClient(
        (_) => Completer<http.StreamedResponse>().future,
      );
      await expectLater(
        UploadService(
          clientFactory: () => client,
          timeout: const Duration(milliseconds: 10),
        ).upload(
          files: [selected('a', 'a')],
          recipientEmail: testEmail,
          token: testToken,
        ),
        throwsA(
          isA<UploadFailure>().having(
            (e) => e.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
      expect(client.calls, 1);
      expect(client.closed, isTrue);
    },
  );

  test(
    'missing credentials, bad email and duplicate names fail before sending',
    () async {
      final client = RecordingClient((_) async => response(confirmation(1)));
      final service = UploadService(clientFactory: () => client);
      await expectLater(
        service.upload(
          files: [selected('a', 'a')],
          recipientEmail: testEmail,
          token: '',
        ),
        throwsA(isA<UploadFailure>()),
      );
      await expectLater(
        service.upload(
          files: [selected('a', 'a')],
          recipientEmail: '',
          token: testToken,
        ),
        throwsA(isA<UploadFailure>()),
      );
      await expectLater(
        service.upload(
          files: [selected('a', 'a'), selected('a', 'b')],
          recipientEmail: testEmail,
          token: testToken,
        ),
        throwsA(isA<UploadFailure>()),
      );
      expect(client.calls, 0);
    },
  );

  test(
    'controller locks submission and selection, then stores actual result',
    () async {
      final pending = Completer<http.StreamedResponse>();
      final client = RecordingClient((request) async {
        final body = await request.finalize().bytesToString();
        expect(body, contains('actual bytes'));
        return pending.future;
      });
      final selection = FileSelectionController(
        picker: () async => [
          TransferFile('a.txt', utf8.encode('actual bytes')),
        ],
        uploadService: UploadService(clientFactory: () => client),
      );
      addTearDown(selection.dispose);
      await selection.pickFiles();
      selection.recipientEmail.text = testEmail;
      var prompts = 0;
      Future<String?> key() async {
        prompts++;
        return testToken;
      }

      final first = selection.upload(key);
      expect(await selection.upload(key), isFalse);
      selection.removeAt(0);
      selection.clear();
      expect(selection.files.length, 1);
      pending.complete(response(confirmation(1)));
      expect(await first, isTrue);
      expect(prompts, 1);
      expect(client.calls, 1);
      expect(selection.files, isEmpty);
      expect(selection.latestTransfer!.transferUrl, testUrl);
      expect(selection.busy, isFalse);
    },
  );

  test('credential cancellation preserves files; rejected key prompts again on retry', () async {
    var attempt = 0;
    final selection = FileSelectionController(
      picker: () async => [
        TransferFile('a', [1]),
      ],
      uploadService: UploadService(
        clientFactory: () => RecordingClient((_) async {
          attempt++;
          return attempt == 1
              ? response('{"detail":"Unauthorized"}', 401)
              : response(confirmation(1));
        }),
      ),
    );
    addTearDown(selection.dispose);
    await selection.pickFiles();
    selection.recipientEmail.text = testEmail;
    expect(await selection.upload(() async => null), isFalse);
    expect(attempt, 0);
    expect(selection.files.length, 1);
    var prompts = 0;
    Future<String?> key() async {
      prompts++;
      return testToken;
    }

    expect(await selection.upload(key), isFalse);
    expect(selection.error, contains('401'));
    expect(selection.files.length, 1);
    expect(await selection.upload(key), isTrue);
    expect(prompts, 2);
    expect(selection.error, isNull);
  });

  testWidgets(
    'upload form authorizes, locks, navigates, and copies returned link',
    (tester) async {
      final pending = Completer<http.StreamedResponse>();
      final client = RecordingClient((request) async {
        expect(request.headers['Authorization'], 'Bearer $testToken');
        expect(request.fields['recipient_email'], testEmail);
        expect(
          await request.finalize().bytesToString(),
          contains('file payload'),
        );
        return pending.future;
      });
      final selection = FileSelectionController(
        picker: () async => [
          TransferFile('real.txt', utf8.encode('file payload')),
        ],
        uploadService: UploadService(clientFactory: () => client),
      );
      addTearDown(selection.dispose);
      await selection.pickFiles();
      var screen = AppScreen.upload;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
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
      await tester.enterText(find.byType(TextField).first, testEmail);
      await tester.ensureVisible(find.text('Upload 1 File'));
      await tester.tap(find.text('Upload 1 File'));
      await tester.pumpAndSettle();
      expect(find.text('Authorize upload'), findsOneWidget);
      final tokenField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(tokenField).obscureText, isTrue);
      await tester.enterText(tokenField, testToken);
      await tester.tap(find.widgetWithText(TextButton, 'Upload'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Uploading…'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Uploading…'),
            )
            .onPressed,
        isNull,
      );
      pending.complete(response(confirmation(1)));
      await tester.pump();
      expect(find.text('Upload successful!'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('real.txt'), findsOneWidget);
      expect(find.text(testUrl), findsOneWidget);
      expect(find.text('https://fileforge.app/r/7f3a9c2e'), findsNothing);
      await tester.ensureVisible(find.text('Copy Link'));
      await tester.tap(find.text('Copy Link'));
      await tester.pumpAndSettle();
      expect(copied, testUrl);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('upload failure surfaces an error snack bar and keeps the files', (
    tester,
  ) async {
    final client = RecordingClient(
      (_) async => response(jsonEncode({'detail': 'Server exploded'}), 500),
    );
    final selection = FileSelectionController(
      picker: () async => [
        TransferFile('real.txt', utf8.encode('file payload')),
      ],
      uploadService: UploadService(clientFactory: () => client),
    );
    addTearDown(selection.dispose);
    await selection.pickFiles();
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
    await tester.enterText(
      find.descendant(
        of: find.byType(RecipientEmailInput),
        matching: find.byType(TextField),
      ),
      testEmail,
    );
    await tester.ensureVisible(find.text('Upload 1 File'));
    await tester.tap(find.text('Upload 1 File'));
    await tester.pumpAndSettle();
    final tokenField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(tokenField, testToken);
    await tester.tap(find.widgetWithText(TextButton, 'Upload'));
    await tester.pumpAndSettle();
    expect(
      find.text('Upload failed (HTTP 500): Server exploded'),
      findsWidgets,
    );
    expect(find.text('real.txt'), findsOneWidget);
    expect(screen, AppScreen.upload);
    expect(tester.takeException(), isNull);
  });
}
