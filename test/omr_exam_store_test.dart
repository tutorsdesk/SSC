import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutors_desk/services/local_account_scope.dart';
import 'package:tutors_desk/services/omr/omr_batch.dart';
import 'package:tutors_desk/services/omr/omr_scanner.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';

OmScanRecord sheet({
  required String id,
  String roll = '1',
  List<int> answers = const [0, 0, 0],
}) =>
    OmScanRecord(
      id: id,
      date: DateTime(2026, 12, 29),
      paperTitle: 'Physics',
      subjectName: 'Physics',
      roll: roll,
      registration: '0034567891',
      subjectCode: '136',
      setCode: 'ক',
      total: 3,
      score: 0,
      correct: 0,
      wrong: 3,
      blank: 0,
      ambiguous: 0,
      answers: answers,
      key: const [0, 0, 0],
    );

OmBatchSession sitting({
  required String id,
  String batchName = '',
  List<OmScanRecord> records = const [],
}) =>
    OmBatchSession(
      id: id,
      startedAt: DateTime(2026, 12, 29, 10),
      paperId: 'p1',
      paperTitle: 'Physics — Model Test',
      subject: 'Physics',
      setCode: 'ক',
      total: 3,
      key: const [0, 0, 0],
      records: records,
      batchName: batchName,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocalAccountScope.debugId = 'account_a';
  });
  tearDown(() => LocalAccountScope.debugId = null);

  group('exam archive', () {
    test('a finished sitting is archived and read back', () async {
      final s = sitting(id: 'b1', records: [sheet(id: 'r1')]);
      await OmrStore.saveExam(s.toJson());
      final exams = await OmrStore.loadExams<OmBatchSession>(
        decode: OmBatchSession.fromJson,
      );
      expect(exams.length, 1);
      expect(exams.single.id, 'b1');
      expect(exams.single.records.length, 1);
      expect(exams.single.paperTitle, 'Physics — Model Test');
    });

    test('re-saving a sitting updates it instead of adding a copy', () async {
      await OmrStore.saveExam(
        sitting(id: 'b1', records: [sheet(id: 'r1')]).toJson(),
      );
      await OmrStore.saveExam(
        sitting(
          id: 'b1',
          records: [sheet(id: 'r1'), sheet(id: 'r2', roll: '2')],
        ).toJson(),
      );
      final exams = await OmrStore.loadExams<OmBatchSession>(
        decode: OmBatchSession.fromJson,
      );
      expect(exams.length, 1);
      expect(exams.single.records.length, 2);
    });

    test('a newer sitting comes first', () async {
      await OmrStore.saveExam(sitting(id: 'older').toJson());
      await OmrStore.saveExam(sitting(id: 'newer').toJson());
      final exams = await OmrStore.loadExams<OmBatchSession>(
        decode: OmBatchSession.fromJson,
      );
      expect(exams.map((e) => e.id), ['newer', 'older']);
    });

    test('deleting an exam leaves the scans alone', () async {
      await OmrStore.addRecord(sheet(id: 'r1'));
      await OmrStore.saveExam(
        sitting(id: 'b1', records: [sheet(id: 'r1')]).toJson(),
      );
      await OmrStore.deleteExam('b1');
      expect(
        await OmrStore.loadExams<OmBatchSession>(
          decode: OmBatchSession.fromJson,
        ),
        isEmpty,
      );
      expect((await OmrStore.loadHistory()).length, 1);
    });

    test('a damaged archive row is skipped, not thrown', () async {
      await OmrStore.saveExam(sitting(id: 'good').toJson());
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(LocalAccountScope.key('omr_exams'))!;
      await prefs.setString(
        LocalAccountScope.key('omr_exams'),
        raw.replaceFirst('[', '[{"id": 5}, '),
      );
      final exams = await OmrStore.loadExams<OmBatchSession>(
        decode: OmBatchSession.fromJson,
      );
      expect(exams.length, 1);
      expect(exams.single.id, 'good');
    });
  });

  group('session roster link', () {
    test('the batch name survives a JSON round trip', () {
      final s = sitting(id: 'b1', batchName: 'HSC 27');
      final back = OmBatchSession.fromJson(s.toJson());
      expect(back.batchName, 'HSC 27');
      expect(back.withRecord(sheet(id: 'r1')).batchName, 'HSC 27');
      expect(back.withoutRecord('r1').batchName, 'HSC 27');
      expect(back.withBatchName('').batchName, '');
    });

    test('a sitting saved before rosters existed reads as unlinked', () {
      final json = sitting(id: 'b1').toJson()..remove('batchName');
      expect(OmBatchSession.fromJson(json).batchName, '');
    });
  });

  group('correcting a saved sheet', () {
    test('a correction keeps the identity and re-grades the reads', () {
      final record = sheet(id: 'r1', roll: '7', answers: [1, 1, 1]);
      final seeded = OmScanResult.fromRecord(record);
      expect(seeded.answers, [1, 1, 1]);
      expect(seeded.roll, '7');

      final fixed = seeded.corrected(answers: [0, 0, 1]);
      final graded = OMrScanner.grade(fixed, const [0, 0, 0]);
      final corrected = correctRecord(
        record,
        fixed,
        graded,
        prefill: true,
      );

      expect(corrected.id, 'r1');
      expect(corrected.date, record.date);
      expect(corrected.paperTitle, 'Physics');
      expect(corrected.answers, [0, 0, 1]);
      expect(corrected.score, 2);
      expect(corrected.key, const [0, 0, 0]);
      // The teacher's override cleared the read, so nothing is left to
      // review on those questions.
      expect(corrected.reviewIndices, isEmpty);
    });

    test('a short saved read is padded so the editor has a full row', () {
      final record = sheet(id: 'r1', answers: [0]);
      final seeded = OmScanResult.fromRecord(record);
      expect(seeded.answers, [0, -1, -1]);
    });
  });
}
