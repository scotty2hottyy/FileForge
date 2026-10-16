import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dir/main.dart';

void main() {
  testWidgets('app opens directly to the empty upload selection', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const FileForgeApp());

    expect(find.text('Upload File'), findsOneWidget);
    expect(find.text('Recent Uploads'), findsOneWidget);
    expect(find.text('project_notes.pdf'), findsOneWidget);
  });

  testWidgets('conversion preview can show its static completion screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const FileForgeApp());
    await tester.tap(find.text('Convert').first);
    await tester.pumpAndSettle();

    expect(find.text('File Conversion'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Convert'));
    await tester.pumpAndSettle();

    expect(find.text('Conversion Complete!'), findsOneWidget);
    expect(find.text('document.docx'), findsOneWidget);
  });
}
