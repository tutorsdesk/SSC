import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../local_account_scope.dart';

/// One graded OMR scan, kept in the device history.
class OmScanRecord {
  final String id;
  final DateTime date;
  final String paperTitle;
  final String subjectName;
  final String roll;
  final String registration;
  final String subjectCode;
  final String setCode; // ক/খ/গ/ঘ or '—'
  final int total;
  final int score;
  final int correct;
  final int wrong;
  final int blank;
  final int ambiguous;
  final List<int> correctedIndices;
  final List<int> answers;
  final List<int> key;

  /// Scan + grade duration in milliseconds (0 for older records).
  final int durationMs;

  /// Question indices (0-based) the reader flagged as unclear, so the batch
  /// review can jump straight to them. Empty for a clean sheet and for
  /// records saved before this existed.
  final List<int> reviewIndices;

  /// Bitmask of identity panels that came back unclear — see
  /// `OmSheetFlags.rollBit` and friends. Zero on a clean sheet.
  final int unclearBits;

  const OmScanRecord({
    required this.id,
    required this.date,
    required this.paperTitle,
    required this.subjectName,
    required this.roll,
    required this.registration,
    required this.subjectCode,
    required this.setCode,
    required this.total,
    required this.score,
    required this.correct,
    required this.wrong,
    required this.blank,
    required this.ambiguous,
    required this.answers,
    required this.key,
    this.durationMs = 0,
    this.correctedIndices = const [],
    this.reviewIndices = const [],
    this.unclearBits = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'paperTitle': paperTitle,
        'subjectName': subjectName,
        'roll': roll,
        'registration': registration,
        'subjectCode': subjectCode,
        'setCode': setCode,
        'total': total,
        'score': score,
        'correct': correct,
        'wrong': wrong,
        'blank': blank,
        'ambiguous': ambiguous,
        'answers': answers,
        'correctedIndices': correctedIndices,
        'key': key,
        'durationMs': durationMs,
        if (reviewIndices.isNotEmpty) 'reviewIndices': reviewIndices,
        if (unclearBits != 0) 'unclearBits': unclearBits,
      };

  static OmScanRecord fromJson(Map<String, dynamic> m) => OmScanRecord(
        id: m['id'] as String,
        date: DateTime.tryParse(m['date'] as String? ?? '') ?? DateTime.now(),
        paperTitle: m['paperTitle'] as String? ?? '',
        subjectName: m['subjectName'] as String? ?? '',
        roll: m['roll'] as String? ?? '',
        registration: m['registration'] as String? ?? '',
        subjectCode: m['subjectCode'] as String? ?? '',
        setCode: m['setCode'] as String? ?? '—',
        total: (m['total'] as num?)?.toInt() ?? 0,
        score: (m['score'] as num?)?.toInt() ?? 0,
        correct: (m['correct'] as num?)?.toInt() ?? 0,
        wrong: (m['wrong'] as num?)?.toInt() ?? 0,
        blank: (m['blank'] as num?)?.toInt() ?? 0,
        ambiguous: (m['ambiguous'] as num?)?.toInt() ?? 0,
        answers: (m['answers'] as List? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        key: (m['key'] as List? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        durationMs: (m['durationMs'] as num? ?? 0).toInt(),
        correctedIndices: (m['correctedIndices'] as List? ?? const [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList(),
        reviewIndices: (m['reviewIndices'] as List? ?? const [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList(),
        unclearBits: (m['unclearBits'] as num? ?? 0).toInt(),
      );
}

/// An answer key saved so the tutor does not retype it for every student.
class OmKeyDraft {
  final String paperTitle;
  final int total;
  final List<int> key;
  final DateTime savedAt;

  const OmKeyDraft({
    required this.paperTitle,
    required this.total,
    required this.key,
    required this.savedAt,
  });

  Map<String, dynamic> toJson() => {
        'paperTitle': paperTitle,
        'total': total,
        'key': key,
        'savedAt': savedAt.toIso8601String(),
      };

  static OmKeyDraft fromJson(Map<String, dynamic> m) => OmKeyDraft(
        paperTitle: m['paperTitle'] as String? ?? '',
        total: m['total'] as int? ?? 0,
        key: (m['key'] as List? ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        savedAt:
            DateTime.tryParse(m['savedAt'] as String? ?? '') ?? DateTime.now(),
      );
}

class OmrStore {
  OmrStore._();

  static const _legacyHistoryKey = 'omr_scan_history';
  static const _legacySessionKey = 'omr_batch_session';
  static const _legacyLastScanKey = 'omr_last_scan';
  static const _legacyKeyDraftKey = 'omr_key_draft';
  static String get _historyKey => LocalAccountScope.key(_legacyHistoryKey);
  static String get _keyDraftKey => LocalAccountScope.key(_legacyKeyDraftKey);
  static String get _sessionKey => LocalAccountScope.key(_legacySessionKey);
  static String get _lastScanKey => LocalAccountScope.key(_legacyLastScanKey);
  static const _maxHistory = 60;

  /// `prefs.get` instead of `getString`: an older or damaged install can hold
  /// the wrong type under one of these keys, and `getString` throws a TypeError
  /// on that — which took out the whole history instead of reading as empty.
  static String? _string(SharedPreferences prefs, String key) {
    final value = prefs.get(key);
    return value is String && value.isNotEmpty ? value : null;
  }

  static Future<String?> _claimLegacy(
    SharedPreferences prefs,
    String scoped,
    String legacy,
  ) async {
    final current = _string(prefs, scoped);
    if (current != null) return current;
    final raw = _string(prefs, legacy);
    if (raw != null) {
      await prefs.setString(scoped, raw);
      await prefs.remove(legacy);
    }
    return raw;
  }

  static Future<List<OmScanRecord>> loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = await _claimLegacy(prefs, _historyKey, _legacyHistoryKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = json.decode(raw);
      if (decoded is! List) return const [];
      final records = <OmScanRecord>[];
      for (final item in decoded) {
        try {
          if (item is! Map) continue;
          records.add(OmScanRecord.fromJson(item.cast<String, dynamic>()));
        } catch (_) {
          // A single damaged scan must not hide the rest of the local history.
        }
      }
      return records;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> addRecord(OmScanRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final all = [
      record,
      ...(await loadHistory()).where((r) => r.id != record.id),
    ];
    final trimmed =
        all.length > _maxHistory ? all.sublist(0, _maxHistory) : all;
    if (!await prefs.setString(
      _historyKey,
      json.encode([for (final r in trimmed) r.toJson()]),
    ))
      throw StateError(
        'The scan could not be saved. Check device storage and retry.',
      );
  }

  static Future<void> deleteRecord(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final all = (await loadHistory())..removeWhere((r) => r.id == id);
    await prefs.setString(
      _historyKey,
      json.encode([for (final r in all) r.toJson()]),
    );
  }

  static Future<OmKeyDraft?> loadKeyDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _claimLegacy(prefs, _keyDraftKey, _legacyKeyDraftKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return OmKeyDraft.fromJson(
        (json.decode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveKeyDraft(OmKeyDraft draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDraftKey, json.encode(draft.toJson()));
  }
  // ── Active batch session
  // The models live in omr_batch.dart, which imports this file; taking the
  // encode/decode as callbacks keeps the store free of a circular import.

  /// The batch session left open (null when none, or when it was finished).
  static Future<T?> loadSession<T>({
    required T Function(Map<String, dynamic> json) decode,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _claimLegacy(prefs, _sessionKey, _legacySessionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is! Map) return null;
      return decode(decoded.cast<String, dynamic>());
    } catch (_) {
      return null; // a damaged session must not block scanning
    }
  }

  static Future<void> saveSession(Map<String, dynamic> jsonMap) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionKey, json.encode(jsonMap));
  }

  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
  }

  // ── Last used paper and key

  /// The paper the scanner should open with, so "Scan OMR" can go straight
  /// to the camera instead of a setup form.
  static Future<T?> loadLastScan<T>({
    required T Function(Map<String, dynamic> json) decode,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _claimLegacy(prefs, _lastScanKey, _legacyLastScanKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is! Map) return null;
      return decode(decoded.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveLastScan(Map<String, dynamic> jsonMap) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastScanKey, json.encode(jsonMap));
  }

  // ── Class rosters
  // A roster is a batch's roll → name list. It is keyed by the batch name the
  // teacher types, so the same list is reused for every exam that batch
  // sits. Stored as plain JSON here; the model and its parser live in
  // omr_roster.dart, which imports this file.

  static const _legacyRosterIndexKey = 'omr_roster_index';
  static const _legacyLastRosterKey = 'omr_last_roster';
  static const _legacyExamsKey = 'omr_exams';
  static String get _rosterIndexKey =>
      LocalAccountScope.key(_legacyRosterIndexKey);
  static String get _lastRosterKey =>
      LocalAccountScope.key(_legacyLastRosterKey);
  static String get _examsKey => LocalAccountScope.key(_legacyExamsKey);
  static String _rosterKey(String batchName) =>
      LocalAccountScope.key('omr_roster_${Uri.encodeComponent(batchName)}');
  static const _maxExams = 40;

  /// Batch names that carry a saved roster, most recently saved first.
  static Future<List<String>> loadRosterNames() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _claimLegacy(
      prefs,
      _rosterIndexKey,
      _legacyRosterIndexKey,
    );
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = json.decode(raw);
      if (decoded is! List) return const [];
      return decoded.whereType<String>().toList();
    } catch (_) {
      return const [];
    }
  }

  /// The roster saved under [batchName], or null when there is none (or it
  /// is unreadable — a damaged roster must never block scanning).
  static Future<Map<String, dynamic>?> loadRoster(String batchName) async {
    if (batchName.trim().isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_rosterKey(batchName.trim()));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is! Map) return null;
      return decoded.cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  /// Saves (or replaces) the roster for [batchName] and moves that name to
  /// the front of the list the switcher reads.
  static Future<void> saveRoster(
    String batchName,
    Map<String, dynamic> jsonMap,
  ) async {
    final name = batchName.trim();
    if (name.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_rosterKey(name), json.encode(jsonMap));
    final names = [
      name,
      ...(await loadRosterNames()).where((n) => n != name),
    ];
    await prefs.setString(_rosterIndexKey, json.encode(names));
    await prefs.setString(_lastRosterKey, name);
  }

  static Future<void> deleteRoster(String batchName) async {
    final name = batchName.trim();
    if (name.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_rosterKey(name));
    final names = (await loadRosterNames()).where((n) => n != name).toList();
    await prefs.setString(_rosterIndexKey, json.encode(names));
    if (prefs.getString(_lastRosterKey) == name) {
      if (names.isEmpty) {
        await prefs.remove(_lastRosterKey);
      } else {
        await prefs.setString(_lastRosterKey, names.first);
      }
    }
  }

  /// The batch whose roster the scanner loads without being asked.
  static Future<String?> loadLastRosterName() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _claimLegacy(
      prefs,
      _lastRosterKey,
      _legacyLastRosterKey,
    );
    if (raw == null || raw.trim().isEmpty) return null;
    return raw;
  }

  static Future<void> saveLastRosterName(String batchName) async {
    final prefs = await SharedPreferences.getInstance();
    final name = batchName.trim();
    if (name.isEmpty) {
      await prefs.remove(_lastRosterKey);
    } else {
      await prefs.setString(_lastRosterKey, name);
    }
  }

  // ── Exam history
  // Every finished sitting is archived here (the *active* session key holds
  // the one still being scanned). Decoding is a callback for the same reason
  // the session is: the batch model imports this file, not the other way.

  /// Archived sittings, newest first.
  static Future<List<T>> loadExams<T>({
    required T Function(Map<String, dynamic> json) decode,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _claimLegacy(prefs, _examsKey, _legacyExamsKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = json.decode(raw);
      if (decoded is! List) return const [];
      final out = <T>[];
      for (final item in decoded) {
        try {
          if (item is! Map) continue;
          out.add(decode(item.cast<String, dynamic>()));
        } catch (_) {
          // One damaged exam must not hide the rest of the history.
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Archives one sitting, replacing an earlier save of the same session —
  /// re-opening a finished exam and scanning two more sheets updates it
  /// rather than adding a second copy.
  static Future<void> saveExam(Map<String, dynamic> jsonMap) async {
    final id = jsonMap['id'] as String? ?? '';
    final prefs = await SharedPreferences.getInstance();
    final keep = <Map<String, dynamic>>[];
    for (final exam in await _rawExams(prefs)) {
      if (id.isNotEmpty && exam['id'] == id) continue;
      keep.add(exam);
    }
    final all = [jsonMap, ...keep];
    final trimmed = all.length > _maxExams ? all.sublist(0, _maxExams) : all;
    await prefs.setString(_examsKey, json.encode(trimmed));
  }

  static Future<void> deleteExam(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final keep = [
      for (final exam in await _rawExams(prefs))
        if (exam['id'] != id) exam,
    ];
    await prefs.setString(_examsKey, json.encode(keep));
  }

  static Future<List<Map<String, dynamic>>> _rawExams(
    SharedPreferences prefs,
  ) async {
    try {
      final raw = await _claimLegacy(prefs, _examsKey, _legacyExamsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = json.decode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map) item.cast<String, dynamic>(),
      ];
    } catch (_) {
      return const [];
    }
  }
}
