import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dir/main.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const code = 'AbCd1234EfGh';
  final url = Uri.parse('https://fileforge.sonniersolution.com/transfer/$code');
  test(
    'code and link independently resolve to public page without credentials',
    () async {
      var calls = 0;
      final service = RetrievalService(
        clientFactory: () => MockClient((request) async {
          calls++;
          expect(request.url, url);
          expect(request.method, 'GET');
          expect(request.headers.containsKey('authorization'), isFalse);
          expect(request.followRedirects, isFalse);
          return http.Response('<html>Download</html>', 200);
        }),
      );
      expect(await service.resolve(code: ' $code '), url);
      expect(await service.resolve(link: '$url'), url);
      expect(calls, 2);
    },
  );
  test(
    'invalid input, foreign links and conflicting code rejected locally',
    () {
      for (final link in [
        'http://fileforge.sonniersolution.com/transfer/$code',
        'https://evil.example/transfer/$code',
        '$url?key=secret',
        '$url#fragment',
        'https://user@fileforge.sonniersolution.com/transfer/$code',
      ]) {
        expect(
          () => RetrievalService.transferUri(link: link),
          throwsA(isA<RetrievalFailure>()),
        );
      }
      for (final value in ['', '../download', 'abc', 'AbCd1234!']) {
        expect(
          () => RetrievalService.transferUri(code: value),
          throwsA(isA<RetrievalFailure>()),
        );
      }
      expect(
        () => RetrievalService.transferUri(code: 'DifferentCode', link: '$url'),
        throwsA(isA<RetrievalFailure>()),
      );
    },
  );
  for (final entry in {
    404: 'not found',
    410: 'expired',
    500: 'server',
    302: 'server',
  }.entries) {
    test('HTTP ${entry.key} gives actionable feedback', () async {
      final service = RetrievalService(
        clientFactory: () =>
            MockClient((_) async => http.Response('', entry.key)),
      );
      await expectLater(
        service.resolve(code: code),
        throwsA(
          isA<RetrievalFailure>().having(
            (e) => e.message,
            'message',
            contains(entry.value),
          ),
        ),
      );
    });
  }
  test('network failure and timeout are handled', () async {
    for (final client in [
      MockClient((_) async => throw http.ClientException('offline')),
      MockClient((_) => Completer<http.Response>().future),
    ]) {
      await expectLater(
        RetrievalService(
          clientFactory: () => client,
          timeout: const Duration(milliseconds: 5),
        ).resolve(code: code),
        throwsA(isA<RetrievalFailure>()),
      );
    }
  });
  testWidgets(
    'code opens validated URL, blocks duplicate clicks and reports launch failure',
    (tester) async {
      final pending = Completer<http.Response>();
      var checks = 0;
      Uri? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: RetrievePage(
            onBack: () {},
            service: RetrievalService(
              clientFactory: () => MockClient((_) {
                checks++;
                return pending.future;
              }),
            ),
            openBrowser: (uri) async {
              opened = uri;
              return false;
            },
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).last, code);
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(find.text('Checking…'), findsOneWidget);
      expect(checks, 1);
      pending.complete(http.Response('', 200));
      await tester.pumpAndSettle();
      expect(opened, url);
      expect(
        find.text('Could not open your browser. Please try again.'),
        findsOneWidget,
      );
    },
  );
  testWidgets('unavailable code stays in app and never opens browser', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RetrievePage(
          onBack: () {},
          service: RetrievalService(
            clientFactory: () =>
                MockClient((_) async => http.Response('', 410)),
          ),
          openBrowser: (_) async {
            fail('Must not launch unavailable transfer');
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).last, code);
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('expired or is no longer available'),
      findsOneWidget,
    );
  });
  testWidgets('valid share link opens browser without a code', (tester) async {
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: RetrievePage(
          onBack: () {},
          service: RetrievalService(
            clientFactory: () =>
                MockClient((_) async => http.Response('', 200)),
          ),
          openBrowser: (uri) async {
            opened = uri;
            return true;
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, '$url');
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(opened, url);
    expect(find.text('Download page opened in your browser.'), findsOneWidget);
  });
}
