import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tutors_desk/services/omr/omr_overlay_palette.dart';
import 'package:tutors_desk/services/omr/omr_scanner.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';
import 'package:tutors_desk/theme/app_theme.dart';
import 'package:tutors_desk/theme/design_tokens.dart';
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


/// A small, decodable JPEG standing in for the marked sheet.
Uint8List sheetJpeg({int width = 60, int height = 90}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(250, 250, 245));
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

Widget openHost(
  OmScanResult seeded, {
  Uint8List? annotatedJpeg,
  String title = 'Roll 2907?5',
  int unclearIndex = 0,
  int unclearTotal = 0,
}) =>
    host(
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => reviewOmrSheet(
                context,
                seeded,
                annotatedJpeg: annotatedJpeg,
                title: title,
                unclearIndex: unclearIndex,
                unclearTotal: unclearTotal,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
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

    testWidgets('the key uses the overlay colours: blue roll, teal set', (
      tester,
    ) async {
      await tester.pumpWidget(openHost(OmScanResult.fromRecord(record())));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Every dot in the legend is a 7×7 circle; collect their colours.
      final dots = <Color>{};
      for (final c in tester.widgetList<Container>(find.byType(Container))) {
        final decoration = c.decoration;
        if (decoration is! BoxDecoration) continue;
        if (decoration.shape != BoxShape.circle) continue;
        final color = decoration.color;
        if (color != null) dots.add(color);
      }
      expect(dots, contains(OmrOverlayColors.correct));
      expect(dots, contains(OmrOverlayColors.wrong));
      expect(dots, contains(OmrOverlayColors.review));
      // The two that used to be black and grey now match the markers the
      // scanner paints on the sheet.
      expect(dots, contains(OmrOverlayColors.identity));
      expect(dots, contains(OmrOverlayColors.set));
      expect(OmrOverlayColors.identity, isNot(AppColors.text));
      expect(OmrOverlayColors.set, isNot(AppColors.muted));
    });

    testWidgets('the preview shows the marked sheet when the scanner has one', (
      tester,
    ) async {
      final marked = sheetJpeg();
      await tester.pumpWidget(
        openHost(OmScanResult.fromRecord(record()), annotatedJpeg: marked),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final providers = [
        for (final image in tester.widgetList<Image>(find.byType(Image)))
          image.image,
      ];
      final shown = providers.whereType<MemoryImage>().toList();
      expect(shown, hasLength(1));
      expect(shown.single.bytes, marked);
    });

    testWidgets('no marked sheet and no crop means no preview frame', (
      tester,
    ) async {
      await tester.pumpWidget(openHost(OmScanResult.fromRecord(record())));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsNothing);
    });

    testWidgets('all ten registration boxes share one row', (tester) async {
      // A narrow phone: the 10-digit panel used to wrap 8 + 2 here.
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final seeded = OmScanResult.fromRecord(
        record(registration: '1234567890'),
      );
      await tester.pumpWidget(
        host(
          Scaffold(
            body: SingleChildScrollView(
              child: OmrAnswerReview(result: seeded, onChanged: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final card = find
          .ancestor(
            of: find.text('Registration'),
            matching: find.byType(TdCard),
          )
          .first;
      // The ten boxes are the only 21–34 dp wide, 40 dp tall squares in the
      // card; the Save pill is far wider, so it cannot sneak in.
      final boxes = tester
          .widgetList<Container>(
            find.descendant(of: card, matching: find.byType(Container)),
          )
          .where((c) {
            final size = tester.getSize(find.byWidget(c));
            return size.height == 40 &&
                size.width >= 21 &&
                size.width <= 34;
          })
          .toList();
      expect(boxes, hasLength(10));

      final tops = <double>{};
      for (final box in boxes) {
        tops.add(tester.getTopLeft(find.byWidget(box)).dy.roundToDouble());
      }
      expect(tops, hasLength(1), reason: 'ten boxes on one line');

      // And they fit: the row stays inside the card.
      final first = tester.getTopLeft(find.byWidget(boxes.first)).dx;
      final last = tester.getTopRight(find.byWidget(boxes.last)).dx;
      final cardRect = tester.getRect(card);
      expect(last - first, lessThanOrEqualTo(cardRect.width));
    });
  });
}
