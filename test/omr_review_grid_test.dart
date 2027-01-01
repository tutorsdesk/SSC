import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/services/omr/omr_layout_hint.dart';
import 'package:tutors_desk/services/omr/omr_scanner.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';
import 'package:tutors_desk/theme/app_theme.dart';
import 'package:tutors_desk/widgets/omr_answer_review.dart';

/// A full paper, every question answered in a repeating pattern.
OmScanResult paperOf(int total) => OmScanResult.fromRecord(
      OmScanRecord(
        id: 'sheet-$total',
        date: DateTime(2026, 12, 29),
        paperTitle: 'Physics Model Test',
        subjectName: 'Physics',
        roll: '290745',
        registration: '1234',
        subjectCode: '১',
        setCode: 'ক',
        total: total,
        score: total,
        correct: total,
        wrong: 0,
        blank: 0,
        ambiguous: 0,
        answers: [for (var i = 0; i < total; i++) i % 4],
        key: [for (var i = 0; i < total; i++) i % 4],
      ),
    );

Widget host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    );

void main() {
  group('review grid', () {
    testWidgets('questions sit side by side and scroll horizontally', (
      tester,
    ) async {
      // A tall surface keeps the whole reviewer on screen in the test.
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: OmrAnswerReview(
              result: paperOf(30),
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final grid = find.byKey(const Key('omr-review-hgrid'));
      expect(grid, findsOneWidget);
      final view = tester.widget<SingleChildScrollView>(grid);
      expect(view.scrollDirection, Axis.horizontal);

      // Five questions per column, so thirty questions are wider than the
      // screen and the grid has somewhere to scroll to.
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: grid, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      expect(position.pixels, 0);

      await tester.drag(grid, const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));

      // Every question is in the layout, not just the first column.
      expect(find.text('Q1'), findsOneWidget);
      expect(find.text('Q30'), findsOneWidget);
    });

    testWidgets('a tap still corrects the answer it lands on', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      OmScanResult? corrected;
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: OmrAnswerReview(
              result: paperOf(10),
              onChanged: (r) => corrected = r,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Question 1 is answered 'ক'; tapping 'খ' in that card rewrites it and
      // records the correction.
      await tester.tap(find.text('খ').first);
      await tester.pumpAndSettle();
      expect(corrected?.answers.first, 1);
      expect(corrected?.correctedIndices, contains(0));
    });
  });

  group('layout hint', () {
    test('counts map to the columns the geometry prints', () {
      expect(omrColumnsFor(25), 1);
      expect(omrColumnsFor(30), 2);
      expect(omrColumnsFor(50), 2);
      expect(omrColumnsFor(100), 4);
    });

    test('a mostly blank one-column read suggests the two-column master', () {
      expect(omrLayoutSuggestion(total: 25, blank: 18, unclear: 2), 30);
      expect(omrLayoutSuggestion(total: 20, blank: 15, unclear: 1), 30);
    });

    test('a clean read, or a multi-column count, suggests nothing', () {
      expect(omrLayoutSuggestion(total: 25, blank: 1, unclear: 0), isNull);
      expect(omrLayoutSuggestion(total: 30, blank: 24, unclear: 4), isNull);
      expect(omrLayoutSuggestion(total: 50, blank: 40, unclear: 5), isNull);
      expect(omrLayoutSuggestion(total: 0, blank: 0, unclear: 0), isNull);
    });
  });
}
