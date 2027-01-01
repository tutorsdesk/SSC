import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutors_desk/services/local_account_scope.dart';
import 'package:tutors_desk/services/omr/omr_roster.dart';
import 'package:tutors_desk/services/omr/omr_store.dart';

OmScanRecord scanned({
  required String id,
  required String roll,
  int score = 10,
  int total = 10,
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
      total: total,
      score: score,
      correct: score,
      wrong: total - score,
      blank: 0,
      ambiguous: 0,
      answers: List<int>.filled(total, 0),
      key: List<int>.filled(total, 0),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('digits and roll keys', () {
    test('Bengali digits become ASCII', () {
      expect(omAsciiDigits('০৪৫২১'), '04521');
      expect(omAsciiDigits('রোল ১২'), 'রোল 12');
      expect(omAsciiDigits('no digits'), 'no digits');
    });

    test('a roll key drops padding, punctuation and Bengali digits', () {
      expect(omRollKey('004521'), '4521');
      expect(omRollKey('০০৪৫২১'), '4521');
      expect(omRollKey(' 4521 '), '4521');
      expect(omRollKey('0'), '0');
      expect(omRollKey('9?'), '9');
      expect(omRollKey(''), '');
      expect(omRollKey('roll'), '');
    });
  });

  group('roster parser', () {
    test('comma, dash, tab and space all parse the same way', () {
      for (final line in [
        '12, Nusrat Jahan',
        '12 - Nusrat Jahan',
        '12\tNusrat Jahan',
        '12 Nusrat Jahan',
        '12 – Nusrat Jahan',
      ]) {
        final parsed = parseOmRoster(line);
        expect(parsed.entries.length, 1, reason: line);
        expect(parsed.entries.single.roll, '12', reason: line);
        expect(parsed.entries.single.name, 'Nusrat Jahan', reason: line);
      }
    });

    test('blank lines and a header row are dropped', () {
      final parsed = parseOmRoster('''
Roll, Name

12, Nusrat Jahan
13, Md. Rahman

''');
      expect(parsed.entries.length, 2);
      expect(parsed.headers, 1);
      expect(parsed.skipped, 0);
      expect(parsed.entries.first.roll, '12');
      expect(parsed.entries.last.name, 'Md. Rahman');
    });

    test('a header that happens to carry a digit is still a header', () {
      final parsed = parseOmRoster('SL\tRoll\tName\n1\t12\tNusrat Jahan');
      expect(parsed.headers, 1);
      expect(parsed.entries.single.roll, '12');
      expect(parsed.entries.single.name, 'Nusrat Jahan');
    });

    test('Bengali rolls are accepted and normalised', () {
      final parsed = parseOmRoster('০৪৫২১, নুসরাত জাহান\n৪৫২২ - রহিম উদ্দিন');
      expect(parsed.entries.length, 2);
      expect(parsed.entries.first.roll, '04521');
      expect(parsed.entries.first.key, '4521');
      expect(parsed.entries.first.name, 'নুসরাত জাহান');
      expect(parsed.entries.last.key, '4522');
    });

    test('a repeated roll keeps the first row', () {
      final parsed = parseOmRoster('12, Nusrat\n12, Someone Else\n13, Rahim');
      expect(parsed.entries.length, 2);
      expect(parsed.duplicates, 1);
      expect(parsed.entries.first.name, 'Nusrat');
      expect(parsed.note, '2 students · 1 repeated');
    });

    test('a spreadsheet serial column is dropped', () {
      final parsed = parseOmRoster('1, 12, Nusrat Jahan\n2, 13, Md. Rahman');
      expect(parsed.entries.length, 2);
      expect(parsed.entries.first.roll, '12');
      expect(parsed.entries.first.name, 'Nusrat Jahan');
      expect(parsed.entries.last.roll, '13');
    });

    test('quoted CSV fields and a BOM are tolerated', () {
      final parsed =
          parseOmRoster('\uFEFF"12","Nusrat Jahan"\n"13","Md. Rahman"');
      expect(parsed.entries.length, 2);
      expect(parsed.entries.first.roll, '12');
      expect(parsed.entries.first.name, 'Nusrat Jahan');
    });

    test('a line with no roll is skipped, a roll alone survives', () {
      final parsed = parseOmRoster('Roll, Name\nAttendance\n12\n13, Rahim');
      expect(parsed.entries.length, 2);
      expect(parsed.headers, 1);
      expect(parsed.skipped, 1);
      expect(parsed.entries.first.roll, '12');
      expect(parsed.entries.first.name, '');
    });

    test('a dash inside a name does not split the row twice', () {
      final parsed = parseOmRoster('12, Md. Rahman - Science');
      expect(parsed.entries.single.roll, '12');
      expect(parsed.entries.single.name, 'Md. Rahman - Science');
    });

    test('an empty paste parses to nothing', () {
      final parsed = parseOmRoster('   \n\n ');
      expect(parsed.isEmpty, isTrue);
      expect(parsed.note, '0 students');
    });
  });

  group('roster matching', () {
    final roster = OmRoster(
      batchName: 'HSC 27',
      entries: const [
        OmRosterEntry(roll: '4521', name: 'Nusrat Jahan'),
        OmRosterEntry(roll: '০৪৫২২', name: 'Md. Rahman'),
        OmRosterEntry(roll: '4523', name: 'Sumaiya'),
      ],
    );

    test('a padded scanned roll finds its student', () {
      expect(roster.nameFor('004521'), 'Nusrat Jahan');
      expect(roster.labelFor('004521'), 'Nusrat Jahan (4521)');
    });

    test('a roll stored in Bengali still matches', () {
      expect(roster.nameFor('4522'), 'Md. Rahman');
    });

    test('an unknown roll falls back to the roll alone', () {
      expect(roster.nameFor('9999'), isNull);
      expect(roster.labelFor('9999'), '9999');
      expect(roster.entryFor(''), isNull);
    });

    test('add, replace and remove keep roster order', () {
      final grown = roster.withEntry(
        const OmRosterEntry(roll: '4524', name: 'Tanvir'),
      );
      expect(grown.length, 4);
      final renamed = grown.withEntry(
        const OmRosterEntry(roll: '004523', name: 'Sumaiya Akter'),
      );
      expect(renamed.length, 4);
      expect(renamed.entryFor('4523')!.name, 'Sumaiya Akter');
      expect(renamed.withoutEntry('4521').length, 3);
    });

    test('a roster survives a JSON round trip', () {
      final back = OmRoster.fromJson(roster.toJson());
      expect(back.batchName, 'HSC 27');
      expect(back.entries.length, 3);
      expect(back.nameFor('004522'), 'Md. Rahman');
    });

    test('a damaged entry is skipped, not thrown', () {
      final back = OmRoster.fromJson({
        'batchName': 'X',
        'entries': [
          {'roll': '1', 'name': 'A'},
          'nonsense',
          {'roll': '', 'name': ''},
        ],
      });
      expect(back.entries.length, 1);
    });
  });

  group('absentees and unmatched rolls', () {
    final roster = OmRoster(
      batchName: 'HSC 27',
      entries: const [
        OmRosterEntry(roll: '4521', name: 'Nusrat Jahan'),
        OmRosterEntry(roll: '4522', name: 'Md. Rahman'),
        OmRosterEntry(roll: '4523', name: 'Sumaiya'),
      ],
    );

    test('the roster students nobody scanned are the absentees', () {
      final records = [
        scanned(id: 'a', roll: '004521'),
        scanned(id: 'b', roll: '4523'),
      ];
      final absent = omAbsentStudents(roster, records);
      expect(absent.length, 1);
      expect(absent.single.name, 'Md. Rahman');
    });

    test('no roster means no absente list to guess at', () {
      expect(omAbsentStudents(null, [scanned(id: 'a', roll: '1')]), isEmpty);
      expect(omAbsentStudents(OmRoster.empty, const []), isEmpty);
    });

    test('a scanned roll the roster does not know is unmatched', () {
      final records = [
        scanned(id: 'a', roll: '4521'),
        scanned(id: 'b', roll: '9999'),
        scanned(id: 'c', roll: ''),
      ];
      final unmatched = omUnmatchedRolls(roster, records);
      expect(unmatched.map((r) => r.id), ['b', 'c']);
    });
  });

  group('roster storage', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      LocalAccountScope.debugId = 'account_a';
    });
    tearDown(() => LocalAccountScope.debugId = null);

    test('a roster is saved by batch name and listed', () async {
      final roster = OmRoster(
        batchName: 'HSC 27',
        entries: const [OmRosterEntry(roll: '4521', name: 'Nusrat')],
      );
      await OmrStore.saveRoster('HSC 27', roster.toJson());
      final names = await OmrStore.loadRosterNames();
      expect(names, ['HSC 27']);
      final back = await OmrStore.loadRoster('HSC 27');
      expect(back, isNotNull);
      expect(OmRoster.fromJson(back!).nameFor('004521'), 'Nusrat');
      expect(await OmrStore.loadLastRosterName(), 'HSC 27');
    });

    test('a newer roster moves to the front of the list', () async {
      await OmrStore.saveRoster(
          'A',
          const OmRoster(
            batchName: 'A',
            entries: [OmRosterEntry(roll: '1', name: 'One')],
          ).toJson());
      await OmrStore.saveRoster(
          'B',
          const OmRoster(
            batchName: 'B',
            entries: [OmRosterEntry(roll: '2', name: 'Two')],
          ).toJson());
      expect(await OmrStore.loadRosterNames(), ['B', 'A']);
      await OmrStore.saveRoster(
          'A',
          const OmRoster(
            batchName: 'A',
            entries: [OmRosterEntry(roll: '1', name: 'One')],
          ).toJson());
      expect(await OmrStore.loadRosterNames(), ['A', 'B']);
    });

    test('deleting a roster removes it and its name', () async {
      await OmrStore.saveRoster(
          'A',
          const OmRoster(
            batchName: 'A',
            entries: [OmRosterEntry(roll: '1', name: 'One')],
          ).toJson());
      await OmrStore.deleteRoster('A');
      expect(await OmrStore.loadRosterNames(), isEmpty);
      expect(await OmrStore.loadRoster('A'), isNull);
      expect(await OmrStore.loadLastRosterName(), isNull);
    });

    test('a damaged roster reads as absent, not as a crash', () async {
      SharedPreferences.setMockInitialValues({
        LocalAccountScope.key('omr_roster_HSC%2027'): 'not json',
        LocalAccountScope.key('omr_roster_index'): '{"not": "a list"}',
      });
      expect(await OmrStore.loadRoster('HSC 27'), isNull);
      expect(await OmrStore.loadRosterNames(), isEmpty);
    });
  });
}
