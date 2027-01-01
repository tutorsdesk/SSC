import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/services/omr/omr_scanner.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';
import 'package:tutors_desk/theme/app_theme.dart';
import 'package:tutors_desk/widgets/td_ui.dart';
import 'package:tutors_desk/widgets/omr_answer_review.dart';

/// A sheet whose roll came back with one unreadable digit, the way the
/// scanner writes it: six boxes, the fifth holding a `?`.
OmScanRecord record({String roll = '2907?5', String registration = '1234'}) =>
    OmScanRecord(
      id: 'sheet-1',
      date: DateTime(2026, 12, 29),
      paperTitle: 'Physics Model Test',
      subjectName: 'Physics',
      roll: roll,
      registration: registration,
      subjectCode: '১',
      setCode: 'ক',
      total: 4,
      score: 2,
      correct: 2,
      wrong: 1,
      blank: 1,
      ambiguous: 0,
      answers: const [0, 1, -1, 2],
      key: const [0, 1, 2, 3],
    );

Widget host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: child,
    );

void main() {
  group('sheet review', () {
    testWidgets('header carries the name, the exam and the queue position', (
      tester,
    ) async {
      final seeded = OmScanResult.fromRecord(record());
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => reviewOmrSheet(
                    context,
                    seeded,
                    title: 'Nusrat Jahan (4521)',
                    subtitle: 'Physics Model Test · Set A',
                    unclearIndex: 2,
                    unclearTotal: 3,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Nusrat Jahan (4521)'), findsOneWidget);
      expect(find.text('Physics Model Test · Set A'), findsOneWidget);
      expect(find.text('2 of 3 unclear'), findsOneWidget);
      expect(find.text('Review Grading'), findsOneWidget);
      // Compact legend: one dot per verdict, inline in the grading card.
      // Row status pills may repeat a word ("Review"), so only presence is
      // asserted here.
      for (final key in const ['Correct', 'Wrong', 'Review', 'Roll', 'Set']) {
        expect(find.text(key), findsWidgets, reason: key);
      }
    });

    testWidgets('a mid-queue sheet offers Next Unclear, the last one Done', (
      tester,
    ) async {
      OmReviewOutcome? outcome;
      final seeded = OmScanResult.fromRecord(record());

      Future<void> open({required int index, required int total}) async {
        outcome = null;
        await tester.pumpWidget(
          host(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () async {
                      outcome = await reviewOmrSheet(
                        context,
                        seeded,
                        title: 'Roll 2907?5',
                        unclearIndex: index,
                        unclearTotal: total,
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      await open(index: 1, total: 2);
      expect(find.text('Next Unclear'), findsOneWidget);
      expect(find.text('Done'), findsNothing);
      await tester.tap(find.text('Next Unclear'));
      await tester.pumpAndSettle();
      expect(outcome?.action, OmReviewAction.next);

      await open(index: 2, total: 2);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Next Unclear'), findsNothing);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(outcome?.action, OmReviewAction.done);
    });

    testWidgets('an unclear roll gets the amber digit fixer', (tester) async {
      var current = OmScanResult.fromRecord(record());
      await tester.pumpWidget(
        host(
          Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SingleChildScrollView(
                child: OmrAnswerReview(
                  result: current,
                  onChanged: (r) => setState(() => current = r),
                ),
              ),
            ),
          ),
        ),
      );

      // Only the roll is unclear; registration read cleanly.
      expect(find.text('Roll unclear'), findsOneWidget);
      expect(find.text('Registration unclear'), findsNothing);
      // Six digit boxes, the fifth carrying the scanner's `?`. (Digits 2, 3
      // and 4 also appear in the clean registration, so only the read-only
      // roll digits and the marker itself are counted here.)
      expect(find.text('?'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);

      // Save is inert until a digit is actually replaced.
      TdPillButton save() =>
          tester.widgetList<TdPillButton>(find.byType(TdPillButton)).first;
      expect(save().onTap, isNull);

      // Tapping the unreadable box opens the digit pad inline; `6` is the one
      // digit that appears nowhere else on the card, so the tap is unambiguous.
      expect(find.text('6'), findsNothing);
      await tester.tap(find.text('?'));
      await tester.pumpAndSettle();
      expect(find.text('Unreadable'), findsOneWidget);
      await tester.tap(find.text('6'));
      await tester.pumpAndSettle();
      expect(find.text('?'), findsNothing);
      expect(find.text('Unreadable'), findsNothing);
      expect(save().onTap, isNotNull);

      await tester.tap(find.text('Save').first);
      await tester.pumpAndSettle();
      // The fixed roll reaches the result, and the card settles back to the
      // quiet "Roll" state with nothing left to save.
      expect(current.roll, '290765');
      expect(find.text('Roll'), findsOneWidget);
      expect(find.text('Roll unclear'), findsNothing);
      expect(save().onTap, isNull);
    });
  });
}
