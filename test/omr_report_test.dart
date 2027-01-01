import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/services/omr/omr_report.dart';
import 'package:tutors_desk/services/omr/omr_roster.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';

/// One sheet: [answers] graded against [key].
OmScanRecord sheet({
  required String id,
  String roll = '1',
  required List<int> answers,
  required List<int> key,
  String paperTitle = 'Physics — Model Test',
  DateTime? date,
}) {
  var score = 0, blank = 0, wrong = 0;
  for (var i = 0; i < answers.length && i < key.length; i++) {
    if (answers[i] < 0) {
      blank++;
    } else if (answers[i] == key[i]) {
      score++;
    } else {
      wrong++;
    }
  }
  return OmScanRecord(
    id: id,
    date: date ?? DateTime(2026, 12, 29),
    paperTitle: paperTitle,
    subjectName: 'Physics',
    roll: roll,
    registration: '0034567891',
    subjectCode: '136',
    setCode: 'ক',
    total: key.length,
    score: score,
    correct: score,
    wrong: wrong,
    blank: blank,
    ambiguous: 0,
    answers: answers,
    key: key,
  );
}

void main() {
  group('question miss rate', () {
    // Q1 all right, Q2 three of four wrong, Q3 exactly half, Q4 all blank.
    final key = [0, 0, 0, 0];
    final records = [
      sheet(id: 'a', answers: [0, 1, 0, -1], key: key),
      sheet(id: 'b', answers: [0, 1, 1, -1], key: key),
      sheet(id: 'c', answers: [0, 1, 0, -1], key: key),
      sheet(id: 'd', answers: [0, 0, 1, -1], key: key),
    ];
    final stats = omQuestionMiss(records);

    test('every question is counted once per sheet', () {
      expect(stats.length, 4);
      expect(stats.map((s) => s.question), [1, 2, 3, 4]);
      for (final s in stats) {
        expect(s.total, 4);
      }
    });

    test('correct, wrong and blank are separated', () {
      expect(stats[0].correct, 4);
      expect(stats[0].missPercent, 0);
      expect(stats[1].wrong, 3);
      expect(stats[1].correct, 1);
      expect(stats[1].wrongPercent, 75);
      expect(stats[3].blank, 4);
      expect(stats[3].blankPercent, 100);
      expect(stats[3].missPercent, 100);
    });

    test('half the class is not "more than half"', () {
      expect(stats[2].missPercent, 50);
      expect(stats[2].needsClassReview, isFalse);
      expect(stats[1].needsClassReview, isTrue);
      expect(stats[0].needsClassReview, isFalse);
    });

    test('the class-review list is flagged and worst first', () {
      final flagged = omClassReviewQuestions(stats);
      expect(flagged.map((s) => s.question), [4, 2]);
    });

    test('the worst-question list drops questions nobody missed', () {
      final worst = omWorstQuestions(stats);
      expect(worst.map((s) => s.question), [4, 2, 3]);
      expect(omWorstQuestions(stats, limit: 1).single.question, 4);
    });

    test('a class that missed nothing yields no worst questions', () {
      final perfect = [
        sheet(id: 'p', answers: [0, 0, 0, 0], key: key),
      ];
      expect(omWorstQuestions(omQuestionMiss(perfect)), isEmpty);
    });

    test('short or older reads only count the questions they carry', () {
      final mixed = [
        sheet(id: 'a', answers: [0, 0], key: key),
        sheet(id: 'b', answers: [0, 1, 0, 0], key: key),
      ];
      final s = omQuestionMiss(mixed);
      expect(s.length, 4);
      expect(s[0].total, 2);
      expect(s[3].total, 1);
    });

    test('no records means no per-question data', () {
      expect(omQuestionMiss(const []), isEmpty);
    });
  });

  group('share text', () {
    final key = [0, 0, 0, 0, 1];
    final roster = OmRoster(
      batchName: 'HSC 27',
      entries: const [
        OmRosterEntry(roll: '4521', name: 'Nusrat Jahan'),
        OmRosterEntry(roll: '4522', name: 'Md. Rahman'),
        OmRosterEntry(roll: '4523', name: 'Sumaiya'),
        OmRosterEntry(roll: '4524', name: 'Tanvir'),
      ],
    );
    final records = [
      sheet(id: 'a', roll: '004521', answers: [0, 0, 0, 0, 1], key: key),
      sheet(id: 'b', roll: '4522', answers: [0, 1, 1, 0, 1], key: key),
      sheet(id: 'c', roll: '9999', answers: [1, 1, 1, 0, 0], key: key),
    ];

    test('with a roster it names students and counts the absent', () {
      final text = buildOmrShareText(
        title: 'Physics — Model Test',
        date: DateTime(2026, 12, 29),
        batchName: 'HSC 27',
        records: records,
        roster: roster,
      );
      expect(text, contains('*Physics — Model Test*'));
      expect(text, contains('29 Dec 2026 · Batch: HSC 27'));
      expect(text, contains('3 sheets scanned · 2 absent · 4 on roster'));
      expect(text, contains('1. Nusrat Jahan (004521) — 5/5 (100%)'));
      expect(text, contains('*Weakest questions*'));
      expect(text, contains('% missed'));
      expect(text, isNot(contains('Full class')));
    });

    test('without a roster it falls back to Roll', () {
      final text = buildOmrShareText(
        title: 'Physics',
        date: DateTime(2026, 12, 29),
        records: records,
      );
      expect(text, contains('1. Roll 004521 — 5/5 (100%)'));
      expect(text, isNot(contains('absent')));
      expect(text, isNot(contains('on roster')));
    });

    test('the full class list only appears when asked for', () {
      final text = buildOmrShareText(
        title: 'Physics',
        date: DateTime(2026, 12, 29),
        records: records,
        roster: roster,
        includeAll: true,
      );
      expect(text, contains('*Full class (3)*'));
      // Roll order, and the roll the roster does not know is called out.
      expect(text, contains('Nusrat Jahan (004521) — 5/5 (100%)'));
      expect(text, contains('Md. Rahman (4522) — 3/5 (60%)'));
      expect(text, contains('Roll 9999 — 1/5 (20%) (not in roster)'));
    });

    test('an empty sitting says so and stops', () {
      final text = buildOmrShareText(
        title: 'Physics',
        date: DateTime(2026, 12, 29),
        records: const [],
        roster: roster,
      );
      expect(text, contains('*Physics*'));
      expect(text, contains('No sheets scanned yet.'));
      expect(text, isNot(contains('Average')));
      expect(text, isNot(contains('Top scorers')));
    });

    test('a single sheet still reads as a report', () {
      final text = buildOmrShareText(
        title: 'Physics',
        date: DateTime(2026, 12, 29),
        records: [records.first],
      );
      expect(text, contains('1 sheet scanned'));
      expect(text, contains('Average 100% · Highest 100% · Lowest 100%'));
      expect(text, contains('*Top scorers*'));
      expect(text, contains('1. Roll 004521 — 5/5 (100%)'));
      expect(text, isNot(contains('2. ')));
      // Nothing was missed, so there is nothing to re-teach.
      expect(text, isNot(contains('Weakest questions')));
    });

    test('a question the whole class missed is marked for class review', () {
      final text = buildOmrShareText(
        title: 'Physics',
        date: DateTime(2026, 12, 29),
        records: [
          sheet(id: 'a', answers: [1, 0, 0, 0, 1], key: key),
          sheet(id: 'b', answers: [1, 0, 0, 0, 1], key: key),
          sheet(id: 'c', answers: [1, 0, 0, 0, 1], key: key),
        ],
      );
      expect(text, contains('Q1 — 100% missed (needs class review)'));
    });

    test('top scorers are capped and ordered', () {
      final many = [
        for (var i = 0; i < 7; i++)
          sheet(
            id: 's$i',
            roll: '${10 + i}',
            answers: [if (i < 7) 0, 0, 0, 0, i.isEven ? 1 : 0],
            key: key,
          ),
      ];
      final text = buildOmrShareText(
        title: 'Physics',
        date: DateTime(2026, 12, 29),
        records: many,
        topCount: 3,
      );
      expect(text, contains('1. Roll'));
      expect(text, contains('3. Roll'));
      expect(text, isNot(contains('4. Roll')));
    });

    test('the date is spelled out, not ISO', () {
      expect(omShortDate(DateTime(2026, 1, 5)), '5 Jan 2026');
      expect(omShortDate(DateTime(2027, 12, 31)), '31 Dec 2027');
    });
  });
}
