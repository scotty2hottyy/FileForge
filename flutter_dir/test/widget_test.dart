import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dir/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'Home contains upload and receive without placeholder navigation',
    (tester) async {
      await tester.pumpWidget(const FileForgeApp());
      await tester.pumpAndSettle();
      expect(find.text('Upload File'), findsOneWidget);
      expect(find.text('Receive Files'), findsOneWidget);
      expect(find.text('Recent Uploads'), findsNothing);
      expect(find.text('Settings'), findsNothing);
      expect(find.text('Convert'), findsNothing);
      expect(find.byIcon(Icons.person_rounded), findsNothing);
      await tester.tap(find.text('My Files'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No transfers yet.'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Upload File'), findsOneWidget);
    },
  );
}
