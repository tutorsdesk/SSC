import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/screens/results_tab_screen.dart';
import 'package:tutors_desk/services/omr/omr_batch.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';
import 'package:tutors_desk/theme/app_theme.dart';

/// A sitting with nothing unclear: one clean sheet, graded.
OmBatchSession sitting(
        {String id = 's1', String title = 'Physics Model Test'}) =>
    OmBatchSession(
      id: id,
      startedAt: DateTime(2026, 12, 29),
      paperId: 'p1',
      paperTitle: title,
      subject: 'Physics',
      setCode: 'ক',
      total: 4,
      key: const [0, 1, 2, 3],
      records: [
        OmScanRecord(
          id: 'r1',
          date: DateTime(2026, 12, 29),
          paperTitle: title,
          subjectName: 'Physics',
          roll: '290745',
          registration: '1234',
          subjectCode: '১',
          setCode: 'ক',
          total: 4,
          score: 4,
          correct: 4,
          wrong: 0,
          blank: 0,
          ambiguous: 0,
          answers: const [0, 1, 2, 3],
          key: const [0, 1, 2, 3],
        ),
      ],
    );

Widget host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: child),
    );

void main() {
  group('results tab recovery', () {
    testWidgets('a throwing read never leaves the tab on a spinner', (
      tester,
    ) async {
      var attempts = 0;
      await tester.pumpWidget(
        host(
          ResultsTabScreen(
            loadScans: () async => const <OmScanRecord>[],
            loadExams: () async {
              attempts++;
              throw const FormatException('preferences are unreadable');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(attempts, 1);
      // Loading finished even though the read threw.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Could not load results'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      // The retry really calls the loader again and lands on a real state.
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a corrupt row is skipped, not fatal', (tester) async {
      await tester.pumpWidget(
        host(
          ResultsTabScreen(
            loadScans: () async => const <OmScanRecord>[],
            // OmrStore drops a damaged row and returns the good ones; the tab
            // must render those instead of retrying forever.
            loadExams: () async => [sitting()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Could not load results'), findsNothing);
      expect(find.textContaining('Physics Model Test'), findsWidgets);
    });

    testWidgets('a failed refresh keeps the loaded sitting on screen', (
      tester,
    ) async {
      var failing = false;
      await tester.pumpWidget(
        host(
          ResultsTabScreen(
            loadScans: () async => const <OmScanRecord>[],
            loadExams: () async {
              if (failing) throw StateError('storage went away');
              return [sitting()];
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Physics Model Test'), findsWidgets);

      failing = true;
      await tester.drag(find.byType(ListView), const Offset(0, 320));
      await tester.pumpAndSettle();

      // The old sitting stays, the banner explains the failed refresh, and
      // nothing is stuck loading.
      expect(find.textContaining('Physics Model Test'), findsWidgets);
      expect(find.text('Results could not refresh — tap to retry'),
          findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });
}
