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
    expect(find.text('project_notes.pdf'), findsNothing);
    expect(find.text('No uploads in this session.'), findsOneWidget);
  });

  testWidgets('conversion has no fake selected file or output', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const FileForgeApp());
    await tester.tap(find.text('Convert').first);
    await tester.pumpAndSettle();

    expect(find.text('File Conversion'), findsOneWidget);
    expect(find.text('No file selected'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Convert'))
          .onPressed,
      isNull,
    );
    expect(find.text('document.docx'), findsNothing);
  });
}
