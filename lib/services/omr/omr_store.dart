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

  static Future<String?> _claimLegacy(
    SharedPreferences prefs,
    String scoped,
    String legacy,
  ) async {
    var raw = prefs.getString(scoped);
    if (raw != null) return raw;
    raw = prefs.getString(legacy);
    if (raw != null) {
      await prefs.setString(scoped, raw);
      await prefs.remove(legacy);
    }
    return raw;
  }

  static Future<List<OmScanRecord>> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = await _claimLegacy(prefs, _historyKey, _legacyHistoryKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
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
}
