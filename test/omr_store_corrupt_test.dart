import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutors_desk/services/local_account_scope.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';

/// The scan history lives in SharedPreferences. A store written by another
/// build (or a damaged one) can hold the wrong type under the same key, and
/// `getString` throws a TypeError on that — which used to take out the whole
/// history, the analytics screen and the save path with it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalAccountScope.debugId = 'account_a';
  });
  tearDown(() => LocalAccountScope.debugId = null);

  OmScanRecord record() => OmScanRecord(
        id: 'corrupt-1',
        date: DateTime(2026, 9, 24),
        paperTitle: 'Physics',
        subjectName: 'Physics',
        roll: '12',
        registration: '34',
        subjectCode: '136',
        setCode: 'ক',
        total: 2,
        score: 2,
        correct: 2,
        wrong: 0,
        blank: 0,
        ambiguous: 0,
        answers: const [0, 1],
        key: const [0, 1],
        correctedIndices: const [],
      );

  test('a history stored as a wrong type reads as empty', () async {
    SharedPreferences.setMockInitialValues({'omr_scan_history_account_a': 42});
    expect(await OmrStore.loadHistory(), isEmpty);
  });

  test('a history stored as a string list reads as empty', () async {
    SharedPreferences.setMockInitialValues({
      'omr_scan_history_account_a': <String>['not', 'history'],
    });
    expect(await OmrStore.loadHistory(), isEmpty);
  });

  test('one damaged record does not hide the good ones', () async {
    await SharedPreferences.setMockInitialValues({});
    await OmrStore.addRecord(record());
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('omr_scan_history_account_a')!;
    final rows = jsonDecode(raw) as List<dynamic>;
    await prefs.setString(
      'omr_scan_history_account_a',
      jsonEncode([42, ...rows]),
    );

    final history = await OmrStore.loadHistory();

    expect(history.length, 1);
    expect(history.single.id, 'corrupt-1');
  });

  test('saving a scan still works on top of a damaged history', () async {
    SharedPreferences.setMockInitialValues({'omr_scan_history_account_a': 42});

    await OmrStore.addRecord(record());

    final history = await OmrStore.loadHistory();
    expect(history.single.id, 'corrupt-1');
  });
}
