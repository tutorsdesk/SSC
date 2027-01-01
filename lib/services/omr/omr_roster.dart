import 'omr_store.dart';

/// Bengali digits, in order — `০` … `৯`.
const String _bengaliDigits = '০১২৩৪৫৬৭৮৯';

/// Every Bengali digit in [text] as its ASCII counterpart.
///
/// The printed sheets carry ASCII digits, the scanner reads ASCII digits, and
/// a roster pasted out of a Bengali spreadsheet or typed on a Bengali
/// keyboard carries `০–৯`. Matching the two without this is how a roll of
/// `০৪৫২১` silently becomes "not in roster" on every sheet.
String omAsciiDigits(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    final at = _bengaliDigits.indexOf(String.fromCharCode(rune));
    if (at >= 0) {
      out.write(at);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// The key a roll is matched on: ASCII digits, leading zeros dropped.
///
/// A scanned `004521` and a roster `4521` are the same student — the sheet
/// prints padding, the teacher does not type it. An empty string means the
/// roll carries no digits at all (unreadable, or blank).
String omRollKey(String roll) {
  final digits = omAsciiDigits(roll).replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return '';
  // Keep at least one digit, so a roll of "0" stays "0".
  return digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
}

/// A scanned roll for display: the roll itself, or an em dash when the
/// reader could not make one out.
String omRollText(String roll) {
  final text = roll.trim();
  return text.isEmpty ? '—' : text;
}

/// One student on the roster: the roll as printed, and a name.
class OmRosterEntry {
  final String roll;
  final String name;

  const OmRosterEntry({required this.roll, required this.name});

  /// Matching key — see [omRollKey].
  String get key => omRollKey(roll);

  /// `Nusrat Jahan (290723)` when both are known, else whichever exists.
  String get label {
    final n = name.trim();
    if (n.isEmpty) return roll.trim();
    if (roll.trim().isEmpty) return n;
    return '$n (${roll.trim()})';
  }

  Map<String, dynamic> toJson() => {'roll': roll, 'name': name};

  static OmRosterEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final roll = (raw['roll'] as String? ?? '').trim();
    final name = (raw['name'] as String? ?? '').trim();
    if (roll.isEmpty && name.isEmpty) return null;
    return OmRosterEntry(roll: roll, name: name);
  }
}

/// A class roster: the students a sitting is expected to contain.
///
/// Keyed by batch name so a teacher builds "HSC 27" once and the same roll
/// list and absentees come back for every exam that batch sits. Matching is
/// on roll only — names are for display and absenteeism, never for grading.
class OmRoster {
  final String batchName;
  final List<OmRosterEntry> entries;

  const OmRoster({required this.batchName, required this.entries});

  static const OmRoster empty = OmRoster(batchName: '', entries: []);

  bool get isEmpty => entries.isEmpty;
  int get length => entries.length;

  /// The roster entry for [roll], or null when the roll is not on it.
  OmRosterEntry? entryFor(String roll) {
    final key = omRollKey(roll);
    if (key.isEmpty) return null;
    for (final e in entries) {
      if (e.key == key) return e;
    }
    return null;
  }

  /// The student's name for [roll], or null when the roll is not on the
  /// roster (or their name was never filled in).
  String? nameFor(String roll) {
    final name = entryFor(roll)?.name.trim() ?? '';
    return name.isEmpty ? null : name;
  }

  /// `Nusrat Jahan (290723)` — falling back to just the roll string when the
  /// student is not on the roster.
  String labelFor(String roll) {
    final entry = entryFor(roll);
    if (entry == null) return roll.trim();
    return entry.label;
  }

  OmRoster copyWith({String? batchName, List<OmRosterEntry>? entries}) =>
      OmRoster(
        batchName: batchName ?? this.batchName,
        entries: entries ?? this.entries,
      );

  /// Adds or replaces one roll, keeping roster order.
  OmRoster withEntry(OmRosterEntry entry) {
    final next = List<OmRosterEntry>.of(entries);
    final at = next.indexWhere((e) => e.key == entry.key);
    if (at < 0) {
      next.add(entry);
    } else {
      next[at] = entry;
    }
    return copyWith(entries: next);
  }

  OmRoster withoutEntry(String roll) {
    final key = omRollKey(roll);
    return copyWith(
      entries: [
        for (final e in entries)
          if (e.key != key) e,
      ],
    );
  }

  Map<String, dynamic> toJson() => {
        'batchName': batchName,
        'entries': [for (final e in entries) e.toJson()],
      };

  static OmRoster fromJson(Map<String, dynamic> m) {
    final entries = <OmRosterEntry>[];
    for (final raw in m['entries'] as List? ?? const []) {
      final entry = OmRosterEntry.fromJson(raw);
      if (entry != null) entries.add(entry);
    }
    return OmRoster(
      batchName: (m['batchName'] as String? ?? '').trim(),
      entries: entries,
    );
  }
}

/// Roster students who have not been scanned in this sitting, in roster
/// order — the absentees a teacher reads out at the end of a class.
List<OmRosterEntry> omAbsentStudents(
  OmRoster? roster,
  List<OmScanRecord> records,
) {
  if (roster == null || roster.isEmpty) return const [];
  final seen = <String>{};
  for (final r in records) {
    final key = omRollKey(r.roll);
    if (key.isNotEmpty) seen.add(key);
  }
  return [
    for (final e in roster.entries)
      if (e.key.isNotEmpty && !seen.contains(e.key)) e,
  ];
}

/// Scanned sheets whose roll is not on the roster — the typos, and the
/// students who joined after the list was drawn up.
List<OmScanRecord> omUnmatchedRolls(
  OmRoster? roster,
  List<OmScanRecord> records,
) {
  if (roster == null || roster.isEmpty) return const [];
  return [
    for (final r in records)
      if (roster.entryFor(r.roll) == null) r,
  ];
}

/// What a paste produced: the rows that survived, and what was dropped.
class OmRosterParse {
  final List<OmRosterEntry> entries;

  /// Lines recognised as a header rather than a student.
  final int headers;

  /// Non-empty lines with no roll on them.
  final int skipped;

  /// Rolls that appeared twice; the first one wins.
  final int duplicates;

  const OmRosterParse({
    required this.entries,
    this.headers = 0,
    this.skipped = 0,
    this.duplicates = 0,
  });

  bool get isEmpty => entries.isEmpty;

  /// A one-line account of the paste, for the editor's status line.
  String get note {
    final parts = <String>[
      '${entries.length} ${entries.length == 1 ? 'student' : 'students'}',
      if (duplicates > 0) '$duplicates repeated',
      if (skipped > 0) '$skipped skipped',
    ];
    return parts.join(' · ');
  }
}

const List<String> _headerWords = [
  'roll',
  'roll no',
  'rollno',
  'sl',
  'sl.',
  'no',
  'no.',
  'name',
  'student',
  'student name',
  'রোল',
  'নাম',
  'ক্রম',
];

/// Parses a pasted or imported class list.
///
/// Accepts the shapes a teacher actually pastes: `12, Nusrat Jahan`,
/// `12 - Nusrat Jahan`, `12\tNusrat Jahan`, and plain `12 Nusrat Jahan`.
/// Blank lines and header rows are dropped, Bengali digits are accepted in
/// the roll, and a repeated roll keeps its first row. A leading serial
/// column (`1, 12, Nusrat`) is recognised and dropped, so a CSV copied out of
/// Excel imports as-is.
OmRosterParse parseOmRoster(String text) {
  final entries = <OmRosterEntry>[];
  final seen = <String>{};
  var headers = 0;
  var skipped = 0;
  var duplicates = 0;
  var first = true;

  final clean = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  for (final rawLine in clean.split('\n')) {
    // A spreadsheet export quotes its columns and may carry a BOM; neither is
    // ever part of a roll or a name here.
    final line = rawLine
        .replaceAll('\uFEFF', '')
        .replaceAll('"', '')
        .trim();
    if (line.isEmpty) continue;

    final hasDigit = RegExp(r'[0-9০-৯]').hasMatch(line);
    if (first) {
      first = false;
      final head = line.toLowerCase().split(RegExp(r'[,\t;]')).first.trim();
      // "Roll, Name" and friends carry no digits, so they are headers either
      // way; a header that happens to contain a digit is caught by name.
      if (!hasDigit || _headerWords.contains(head)) {
        headers++;
        continue;
      }
    }
    if (!hasDigit) {
      skipped++;
      continue;
    }

    final split = _splitLine(line);
    if (split == null) {
      skipped++;
      continue;
    }
    final entry = OmRosterEntry(roll: split.$1, name: split.$2);
    if (entry.key.isEmpty) {
      skipped++;
      continue;
    }
    if (!seen.add(entry.key)) {
      duplicates++;
      continue;
    }
    entries.add(entry);
  }

  return OmRosterParse(
    entries: entries,
    headers: headers,
    skipped: skipped,
    duplicates: duplicates,
  );
}

/// Splits one line into (roll, name), or null when it carries no roll.
///
/// Order matters: tab and comma are unambiguous, a dash only separates when
/// the left side reads as a roll, and whitespace is the last resort.
(String, String)? _splitLine(String line) {
  final tab = _fields(line, '\t');
  if (tab.length >= 2) return _pick(tab);

  final comma = _fields(line, RegExp(r'[,;]'));
  if (comma.length >= 2) return _pick(comma);

  for (final m in RegExp(r'\s*[–—-]\s*').allMatches(line)) {
    if (m.start == 0) continue;
    if (!_looksLikeRoll(line.substring(0, m.start))) continue;
    final roll = _cleanRoll(line.substring(0, m.start));
    final name = line.substring(m.end).trim();
    if (roll.isNotEmpty && name.isNotEmpty) return (roll, name);
    break;
  }

  // "12 Nusrat Jahan" — the first token is the roll, the rest the name.
  final at = line.indexOf(RegExp(r'\s'));
  if (at < 0) {
    final roll = _cleanRoll(line);
    return roll.isEmpty ? null : (roll, '');
  }
  final roll = _cleanRoll(line.substring(0, at));
  if (!_looksLikeRoll(roll)) return null;
  return (roll, line.substring(at).trim());
}

/// Non-empty, trimmed pieces of [line] split on [sep].
List<String> _fields(String line, Pattern sep) => line
    .split(sep)
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

/// The (roll, name) of a row already split into fields.
(String, String) _pick(List<String> fields) {
  var rollAt = 0;
  // "1, 12, Nusrat" — a bare number in front of the roll is a spreadsheet
  // row number, not a student.
  if (fields.length >= 3 && _isSerial(fields[0]) && _looksLikeRoll(fields[1])) {
    rollAt = 1;
  }
  final roll = _cleanRoll(fields[rollAt]);
  final name = fields.skip(rollAt + 1).join(' ').trim();
  return (roll, name);
}

/// A roll as stored: ASCII digits, no wrapping punctuation or quotes.
String _cleanRoll(String raw) {
  var text = raw.trim();
  const wrap = {' ', '"', "'", '.', '#', ':', '\t'};
  while (text.isNotEmpty && wrap.contains(text[0])) {
    text = text.substring(1);
  }
  while (text.isNotEmpty && wrap.contains(text[text.length - 1])) {
    text = text.substring(0, text.length - 1);
  }
  return omAsciiDigits(text).trim();
}

/// A spreadsheet row number: `1`, `12.`, `7)`.
bool _isSerial(String field) => RegExp(r'^[0-9]{1,3}[.)]?$').hasMatch(field);

/// Something that could be a roll: short, one token, carrying a digit.
bool _looksLikeRoll(String field) {
  final text = field.trim();
  if (text.isEmpty || text.length > 12) return false;
  if (text.contains(RegExp(r'\s'))) return false;
  return RegExp(r'[0-9০-৯]').hasMatch(text);
}
