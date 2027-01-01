import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutors_desk/services/local_account_scope.dart';
import 'package:tutors_desk/services/omr/omr_batch.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';

/// A history record with just enough shape for the batch logic.
OmScanRecord rec(
  String roll, {
  String id = '',
  int score = 0,
  int total = 10,
  String registration = '1234567890',
  String subjectCode = '109',
  String setCode = 'ক',
  List<int> reviewIndices = const [],
  int unclearBits = 0,
}) =>
    OmScanRecord(
      id: id.isEmpty ? 'r_$roll' : id,
      date: DateTime(2026, 9, 24),
      paperTitle: 'Physics',
      subjectName: 'Physics',
      roll: roll,
      registration: registration,
      subjectCode: subjectCode,
      setCode: setCode,
      total: total,
      score: score,
      correct: score,
      wrong: total - score,
      blank: 0,
      ambiguous: 0,
      answers: List<int>.filled(total, 0),
      key: List<int>.filled(total, 0),
      reviewIndices: reviewIndices,
      unclearBits: unclearBits,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocalAccountScope.debugId = 'account_a';
  });
  tearDown(() => LocalAccountScope.debugId = null);

  group('sheet flags', () {
    test('a clean sheet needs no review in either prefill mode', () {
      final r = rec('290723', score: 9);
      expect(OmSheetFlags.needsReview(r, prefill: true), isFalse);
      expect(OmSheetFlags.needsReview(r, prefill: false), isFalse);
      expect(OmSheetFlags.weightOf(r, prefill: true), 0);
      expect(OmSheetFlags.panelLabels(r, prefill: true), isEmpty);
    });

    test('a ? in the roll is flagged', () {
      final r = rec('29?723');
      expect(OmSheetFlags.bitsOf(r, prefill: true) & OmSheetFlags.rollBit,
          isNot(0));
      expect(OmSheetFlags.panelLabels(r, prefill: true), ['Roll']);
    });

    test('codes are only flagged when the sheet carries them', () {
      final r = rec('1234', subjectCode: '', setCode: '—');
      // Prefill off: the scanner deliberately leaves the printed codes out.
      expect(OmSheetFlags.needsReview(r, prefill: false), isFalse);
      // Prefill on: an empty subject code is a missing read.
      expect(OmSheetFlags.panelLabels(r, prefill: true), ['Subject', 'Set']);
    });

    test('flagged questions alone are enough to need review', () {
      final r = rec('1234', reviewIndices: [2, 7]);
      expect(OmSheetFlags.needsReview(r, prefill: true), isTrue);
      expect(OmSheetFlags.weightOf(r, prefill: true), 2);
    });

    test('weight counts each unclear panel once, whatever the read', () {
      final r = rec(
        '12?4',
        registration: '?234567890',
        setCode: '?',
        reviewIndices: [0],
      );
      expect(OmSheetFlags.weightOf(r, prefill: true), 4);
    });
  });

  group('sorting', () {
    final sheets = [
      rec('10', score: 5),
      rec('2', score: 5),
      rec('9?', score: 10, reviewIndices: [1, 2, 3]),
      rec('7', score: 9),
    ];

    test('roll order is numeric, unreadable rolls last', () {
      final out = sortRecords(sheets, OmBatchSort.roll, prefill: true);
      expect(out.map((r) => r.roll), ['2', '7', '10', '9?']);
    });

    test('score order is highest first, roll breaking ties', () {
      final out = sortRecords(sheets, OmBatchSort.score, prefill: true);
      // The two 5/10 sheets tie on score, so the smaller roll number comes
      // first — "2" before "10", not lexicographic order.
      expect(out.map((r) => r.roll), ['9?', '7', '2', '10']);
    });

    test('review order puts the most flagged sheet in front', () {
      final out = sortRecords(sheets, OmBatchSort.review, prefill: true);
      // The unreadable roll is the worst sheet; the 5/10 pair tie on both
      // flag weight and score and keep their scan order behind it.
      expect(out.map((r) => r.roll), ['9?', '7', '10', '2']);
    });

    test('sorting never mutates the caller list', () {
      final before = sheets.map((r) => r.roll).toList();
      sortRecords(sheets, OmBatchSort.score, prefill: true);
      expect(sheets.map((r) => r.roll), before);
    });

    test('flaggedRecords keeps only the sheets that need a look', () {
      expect(
        flaggedRecords(sheets, prefill: true).map((r) => r.roll),
        ['9?'],
      );
      expect(flaggedRecords(sheets, prefill: false).map((r) => r.roll), ['9?']);
    });
  });

  group('summary', () {
    test('empty batch has a zero summary', () {
      expect(OmBatchSummary.of([], prefill: true).count, 0);
      expect(OmBatchSummary.of([], prefill: true).averagePercent, 0);
    });

    test('average, best, worst and median over mixed sheets', () {
      final s = OmBatchSummary.of(
        [
          rec('1', score: 10),
          rec('2', score: 5),
          rec('3', score: 0, reviewIndices: [0]),
        ],
        prefill: true,
      );
      expect(s.count, 3);
      expect(s.unclear, 1);
      expect(s.bestPercent, 100);
      expect(s.worstPercent, 0);
      expect(s.averagePercent, closeTo(50, 1e-9));
      expect(s.medianPercent, closeTo(50, 1e-9));
    });

    test('median of an even class is the mean of the two middle scores', () {
      final s = OmBatchSummary.of(
        [
          rec('1', score: 10),
          rec('2', score: 6),
          rec('3', score: 4),
          rec('4', score: 0)
        ],
        prefill: true,
      );
      expect(s.medianPercent, closeTo(50, 1e-9));
    });
  });

  group('session', () {
    OmBatchSession session() => OmBatchSession(
          id: 'b_1',
          startedAt: DateTime(2026, 9, 24, 10),
          paperId: 'p_17',
          paperTitle: 'Physics',
          subject: 'Physics',
          setCode: 'ক',
          total: 10,
          key: List<int>.filled(10, 0),
          records: const [],
        );

    test('a sheet is appended and replaces its own earlier version', () {
      final s = session().withRecord(rec('1')).withRecord(rec('2'));
      expect(s.records.map((r) => r.roll), ['1', '2']);
      final again = s.withRecord(rec('1', score: 7, id: 'r_1'));
      expect(again.records.length, 2);
      expect(again.records.first.score, 7);
    });

    test('a removed sheet leaves the rest in scan order', () {
      final s = session()
          .withRecord(rec('1'))
          .withRecord(rec('2'))
          .withoutRecord('r_1');
      expect(s.records.map((r) => r.roll), ['2']);
    });

    test('the session survives a JSON round trip', () {
      final s =
          session().withRecord(rec('1', reviewIndices: [3], unclearBits: 1));
      final back = OmBatchSession.fromJson(s.toJson());
      expect(back.paperTitle, 'Physics');
      expect(back.key.length, 10);
      expect(back.records.single.reviewIndices, [3]);
      expect(back.records.single.unclearBits, 1);
      expect(back.summary(prefill: true).unclear, 1);
    });

    test('a damaged session record is skipped, not fatal', () {
      final json = session().withRecord(rec('1')).toJson();
      (json['records'] as List).add({'id': 42, 'answers': 'bad'});
      expect(OmBatchSession.fromJson(json).records.length, 1);
      expect(OmBatchSession.fromJson(json).records.single.roll, '1');
    });

    test('saving and clearing the session round-trips through the store',
        () async {
      final s = session().withRecord(rec('1'));
      await OmrStore.saveSession(s.toJson());
      final back = await OmrStore.loadSession(decode: OmBatchSession.fromJson);
      expect(back?.records.single.roll, '1');
      await OmrStore.clearSession();
      expect(
        await OmrStore.loadSession(decode: OmBatchSession.fromJson),
        isNull,
      );
    });

    test('the session belongs to the signed-in account', () async {
      await OmrStore.saveSession(session().toJson());
      LocalAccountScope.debugId = 'account_b';
      expect(
        await OmrStore.loadSession(decode: OmBatchSession.fromJson),
        isNull,
      );
    });
  });

  group('last used paper', () {
    OmLastScan last({int total = 30, List<int>? key}) => OmLastScan(
          paperId: 'p_17',
          paperTitle: 'Physics',
          subject: 'Physics',
          setCode: 'ক',
          total: total,
          key: key ?? List<int>.filled(total, 1),
          savedAt: DateTime(2026, 9, 24, 10),
        );

    test('a complete key is usable; a short or open key is not', () {
      expect(last().usable, isTrue);
      expect(last(key: [1, 1]).usable, isFalse);
      expect(last(key: List<int>.filled(30, -1)).usable, isFalse);
    });

    test('the camera pill reads like the paper', () {
      expect(last().pill, 'Physics · 30Q · Set ক');
      expect(
        OmLastScan(
          paperId: '',
          paperTitle: '',
          subject: '',
          setCode: '',
          total: 50,
          key: const [],
          savedAt: DateTime(2026),
        ).pill,
        '50Q',
      );
    });

    test('round-trips through the store', () async {
      await OmrStore.saveLastScan(last().toJson());
      final back = await OmrStore.loadLastScan(decode: OmLastScan.fromJson);
      expect(back?.paperId, 'p_17');
      expect(back?.batchMode, isTrue);
      expect(back?.usable, isTrue);
    });
  });

  group('record fields', () {
    test('legacy records read back with no flags', () {
      final json = rec('1').toJson()
        ..remove('reviewIndices')
        ..remove('unclearBits');
      final back = OmScanRecord.fromJson(json);
      expect(back.reviewIndices, isEmpty);
      expect(back.unclearBits, 0);
    });
  });
}
