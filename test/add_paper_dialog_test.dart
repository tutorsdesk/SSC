import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/theme/app_theme.dart';
import 'package:tutors_desk/widgets/add_paper_dialog.dart';
import 'package:tutors_desk/widgets/td_ui.dart';

Widget host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    );

/// Opens the dialog the way the Papers tab does.
Future<void> openDialog(
  WidgetTester tester, {
  String language = 'en',
}) async {
  await tester.pumpWidget(
    host(
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showDialog<AddPaperDraft>(
              context: context,
              builder: (_) => AddPaperDialog(language: language),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  group('add a paper dialog', () {
    testWidgets('the year field starts at the current year', (tester) async {
      await openDialog(tester);
      final year = DateTime.now().year.toString();
      final values = tester
          .widgetList<TextField>(find.byType(TextField))
          .map((f) => f.controller?.text)
          .toList();
      expect(values, contains(year));
      // And nothing is frozen to a literal from the year the app shipped.
      final source =
          File('lib/widgets/add_paper_dialog.dart').readAsStringSync();
      expect(source.contains('DateTime.now().year'), isTrue);
      expect(source.contains("'2026'"), isFalse);
    });

    testWidgets('English stays English in the labels and the buttons', (
      tester,
    ) async {
      await openDialog(tester);
      expect(find.text('Add a paper'), findsOneWidget);
      expect(find.text('From photos'), findsOneWidget);
      expect(find.text('From PDF'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      // No half-translated mix: none of the Bangla labels leak through.
      expect(find.text('বাতিল'), findsNothing);
      expect(find.text('ছবি থেকে'), findsNothing);
      expect(find.text('নতুন প্রশ্নপত্র যোগ করো'), findsNothing);
    });

    testWidgets('Bangla stays Bangla, buttons included', (tester) async {
      await openDialog(tester, language: 'bn');
      expect(find.text('নতুন প্রশ্নপত্র যোগ করো'), findsOneWidget);
      expect(find.text('বাতিল'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      expect(find.text('From photos'), findsNothing);
    });

    testWidgets('the two import buttons share the width', (tester) async {
      await openDialog(tester);
      final photos = tester.getSize(find.byType(TdPrimaryButton)).width;
      final pdf = tester.getSize(find.byType(TdGhostButton)).width;
      expect(photos, closeTo(pdf, 0.5));
    });

    testWidgets('a title is required before a source can be chosen', (
      tester,
    ) async {
      await openDialog(tester);
      await tester.tap(find.text('From photos'));
      await tester.pumpAndSettle();
      // Still open, with the reason on screen.
      expect(find.text('Enter a title'), findsOneWidget);
      expect(find.text('Add a paper'), findsOneWidget);
    });

    testWidgets('From photos returns a draft with the typed values', (
      tester,
    ) async {
      AddPaperDraft? draft;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () async {
                  draft = await showDialog<AddPaperDraft>(
                    context: context,
                    builder: (_) => const AddPaperDialog(language: 'en'),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Model Test 2');
      await tester.pump();
      await tester.tap(find.text('From photos'));
      await tester.pumpAndSettle();

      expect(draft, isNotNull);
      expect(draft!.title, 'Model Test 2');
      expect(draft!.fromPhotos, isTrue);
      expect(draft!.year, DateTime.now().year.toString());
    });
  });
}
