import 'omr_scanner.dart';
import 'omr_store.dart';

/// What a teacher still has to look at on one scanned sheet.
///
/// A batch of forty sheets should not be *read* forty times: almost every
/// sheet is clean, and the three or four that are not are the only ones
/// worth opening. These flags are computed once, when the sheet is graded,
/// and stored on the record — so the review screen can list, count, sort and
/// step through exactly the flagged sheets without re-reading any photo.
class OmSheetFlags {
  /// Bit for a roll number that could not be read cleanly.
  static const int rollBit = 1;

  /// Bit for an unreadable registration number.
  static const int registrationBit = 2;

  /// Bit for an unreadable subject code.
  static const int subjectBit = 4;

  /// Bit for an unreadable (or missing) set code.
  static const int setBit = 8;

  const OmSheetFlags._();

  /// A panel is unclear when the scanner had to write `?` into it, or when
  /// it came back empty. A blank subject code is only a problem when the
  /// sheet was *supposed* to carry one — [prefill] is the same setting the
  /// scanner uses to decide whether to read the printed codes at all.
  static int bitsOf(
    OmScanRecord record, {
    required bool prefill,
  }) =>
      bitsFor(
        roll: record.roll,
        registration: record.registration,
        subjectCode: record.subjectCode,
        setCode: record.setCode,
        prefill: prefill,
      );

  /// The same computation for a sheet that is not a record yet — the
  /// scanner knows its reads before it builds the record.
  static int bitsFor({
    required String roll,
    required String registration,
    required String subjectCode,
    required String setCode,
    required bool prefill,
  }) {
    var bits = 0;
    if (roll.isEmpty || roll.contains('?')) bits |= rollBit;
    if (registration.isEmpty || registration.contains('?')) {
      bits |= registrationBit;
    }
    if (prefill) {
      if (subjectCode.isEmpty || subjectCode.contains('?')) bits |= subjectBit;
      if (setCode.isEmpty || setCode == '—' || setCode.contains('?')) {
        bits |= setBit;
      }
    }
    return bits;
  }

  /// True when [record] needs a human look for any reason: an unclear
  /// identity panel, or at least one question the reader flagged.
  static bool needsReview(OmScanRecord record, {required bool prefill}) =>
      record.unclearBits != 0 ||
      record.reviewIndices.isNotEmpty ||
      bitsOf(record, prefill: prefill) != 0;

  /// Whole-number count of distinct problems on [record] — the sort key for
  /// "needs review first". Identity panels count once each.
  static int weightOf(OmScanRecord record, {required bool prefill}) {
    final bits = record.unclearBits | bitsOf(record, prefill: prefill);
    var n = 0;
    for (final bit in const [rollBit, registrationBit, subjectBit, setBit]) {
      if (bits & bit != 0) n++;
    }
    return n + record.reviewIndices.length;
  }

  /// Panel names to show as amber badges, in reading order.
  static List<String> panelLabels(
    OmScanRecord record, {
    required bool prefill,
  }) {
    final bits = record.unclearBits | bitsOf(record, prefill: prefill);
    return [
      if (bits & rollBit != 0) 'Roll',
      if (bits & registrationBit != 0) 'Reg',
      if (bits & subjectBit != 0) 'Subject',
      if (bits & setBit != 0) 'Set',
    ];
  }
}

/// [record] rewritten with the teacher's corrections.
///
/// A correction keeps the sheet's id — so it replaces the original in the
/// sitting, in history and in an archived exam rather than appearing twice —
/// along with its date, paper and key. Only the reads, the marks and the
/// review flags change. [OmSheetFlags] is recomputed from the corrected
/// panels for the same reason the scanner does it on a fresh sheet.
OmScanRecord correctRecord(
  OmScanRecord record,
  OmScanResult result,
  OmGraded graded, {
  required bool prefill,
}) {
  const letters = ['ক', 'খ', 'গ', 'ঘ'];
  final setCode =
      prefill && result.setCode >= 0 && result.setCode < letters.length
          ? letters[result.setCode]
          : '—';
  final subjectCode = prefill ? result.subjectCode : '';
  return OmScanRecord(
    id: record.id,
    date: record.date,
    paperTitle: record.paperTitle,
    subjectName: record.subjectName,
    roll: result.roll,
    registration: result.registration,
    subjectCode: subjectCode,
    setCode: setCode,
    total: record.total,
    score: graded.score,
    correct: graded.correct,
    wrong: graded.wrong,
    blank: graded.blank,
    ambiguous: graded.ambiguous,
    answers: List.of(result.answers),
    correctedIndices: result.correctedIndices,
    key: record.key,
    durationMs: record.durationMs,
    reviewIndices: [
      for (var i = 0; i < graded.needsReview.length; i++)
        if (graded.needsReview[i]) i,
    ],
    unclearBits: OmSheetFlags.bitsFor(
      roll: result.roll,
      registration: result.registration,
      subjectCode: subjectCode,
      setCode: setCode,
      prefill: prefill,
    ),
  );
}

/// How the class list is ordered. All three orders are stable and put the
/// same sheets in front: a teacher sorts by score to see the class, by roll
/// to find a student who came back, and by review to fix the few unclear
/// ones.
enum OmBatchSort {
  /// Roll number, numerically (2 before 10), unreadable rolls last.
  roll,

  /// Highest score first.
  score,

  /// Most flagged first, then score.
  review,
}

/// A numeric roll for sorting; null when the roll has a `?` or no digits.
int? _rollValue(String roll) {
  final digits = roll.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  if (roll.contains('?')) return null;
  return int.tryParse(digits);
}

double _percent(OmScanRecord r) => r.total == 0 ? 0 : r.score * 100.0 / r.total;

/// [records] ordered by [by], without mutating the input.
List<OmScanRecord> sortRecords(
  List<OmScanRecord> records,
  OmBatchSort by, {
  required bool prefill,
}) {
  final out = List<OmScanRecord>.of(records);
  switch (by) {
    case OmBatchSort.roll:
      out.sort((a, b) {
        final ra = _rollValue(a.roll), rb = _rollValue(b.roll);
        if (ra != null && rb != null && ra != rb) return ra.compareTo(rb);
        if (ra == null && rb != null) return 1; // unreadable rolls last
        if (ra != null && rb == null) return -1;
        return a.roll.compareTo(b.roll);
      });
    case OmBatchSort.score:
      out.sort((a, b) {
        final d = _percent(b).compareTo(_percent(a));
        if (d != 0) return d;
        final ra = _rollValue(a.roll), rb = _rollValue(b.roll);
        if (ra != null && rb != null) return ra.compareTo(rb);
        return a.roll.compareTo(b.roll);
      });
    case OmBatchSort.review:
      out.sort((a, b) {
        final d = OmSheetFlags.weightOf(b, prefill: prefill)
            .compareTo(OmSheetFlags.weightOf(a, prefill: prefill));
        if (d != 0) return d;
        return _percent(b).compareTo(_percent(a));
      });
  }
  return out;
}

/// Only the sheets that need a human look, in the given order.
List<OmScanRecord> flaggedRecords(
  List<OmScanRecord> records, {
  required bool prefill,
  OmBatchSort by = OmBatchSort.roll,
}) =>
    sortRecords(
      [
        for (final r in records)
          if (OmSheetFlags.needsReview(r, prefill: prefill)) r,
      ],
      by,
      prefill: prefill,
    );

/// The class's numbers at a glance.
class OmBatchSummary {
  final int count;
  final int unclear;
  final double averagePercent;
  final double bestPercent;
  final double worstPercent;

  /// Percent for the class median — the honest middle for a small group,
  /// where one perfect script would drag a mean up.
  final double medianPercent;

  const OmBatchSummary({
    required this.count,
    required this.unclear,
    required this.averagePercent,
    required this.bestPercent,
    required this.worstPercent,
    required this.medianPercent,
  });

  static const OmBatchSummary empty = OmBatchSummary(
    count: 0,
    unclear: 0,
    averagePercent: 0,
    bestPercent: 0,
    worstPercent: 0,
    medianPercent: 0,
  );

  static OmBatchSummary of(
    List<OmScanRecord> records, {
    required bool prefill,
  }) {
    if (records.isEmpty) return empty;
    final percents = [for (final r in records) _percent(r)]..sort();
    final sum = percents.fold<double>(0, (a, b) => a + b);
    final middle = percents.length ~/ 2;
    final median = percents.length.isOdd
        ? percents[middle]
        : (percents[middle - 1] + percents[middle]) / 2;
    return OmBatchSummary(
      count: records.length,
      unclear: records
          .where((r) => OmSheetFlags.needsReview(r, prefill: prefill))
          .length,
      averagePercent: sum / percents.length,
      bestPercent: percents.last,
      worstPercent: percents.first,
      medianPercent: median,
    );
  }
}

/// One sitting of "scan the whole class": the paper it is grading against,
/// and every sheet captured so far.
///
/// The session is stored as soon as it starts and rewritten after every
/// sheet, so closing the app mid-stack loses at most the sheet in the
/// camera — never the twenty already scanned.
class OmBatchSession {
  final String id;
  final DateTime startedAt;
  final String paperId;
  final String paperTitle;
  final String subject;
  final String setCode;
  final int total;
  final List<int> key;
  final List<OmScanRecord> records;

  /// The class roster this sitting is graded against — a batch name, so the
  /// same roll → name list is reused for every exam the batch sits. Empty
  /// when no roster is linked, and the sitting then shows rolls only.
  final String batchName;

  const OmBatchSession({
    required this.id,
    required this.startedAt,
    required this.paperId,
    required this.paperTitle,
    required this.subject,
    required this.setCode,
    required this.total,
    required this.key,
    required this.records,
    this.batchName = '',
  });

  /// This sitting linked to [name] (or unlinked when it is empty).
  OmBatchSession withBatchName(String name) => OmBatchSession(
        id: id,
        startedAt: startedAt,
        paperId: paperId,
        paperTitle: paperTitle,
        subject: subject,
        setCode: setCode,
        total: total,
        key: key,
        records: records,
        batchName: name.trim(),
      );

  static String newId() => 'b_${DateTime.now().microsecondsSinceEpoch}';

  /// Adds [record], or replaces the sheet it corrects *in place*: a
  /// finished sheet keeps its place in the sitting, so the list does not
  /// reshuffle under the teacher after every correction.
  OmBatchSession withRecord(OmScanRecord record) {
    final index = records.indexWhere((r) => r.id == record.id);
    final next = List<OmScanRecord>.of(records);
    if (index < 0) {
      next.add(record);
    } else {
      next[index] = record;
    }
    return _copyWith(next);
  }

  OmBatchSession _copyWith(List<OmScanRecord> next) => OmBatchSession(
        id: id,
        startedAt: startedAt,
        paperId: paperId,
        paperTitle: paperTitle,
        subject: subject,
        setCode: setCode,
        total: total,
        key: key,
        records: next,
        batchName: batchName,
      );

  OmBatchSession withoutRecord(String recordId) => OmBatchSession(
        id: id,
        startedAt: startedAt,
        paperId: paperId,
        paperTitle: paperTitle,
        subject: subject,
        setCode: setCode,
        total: total,
        key: key,
        records: [
          for (final r in records)
            if (r.id != recordId) r,
        ],
        batchName: batchName,
      );

  OmBatchSummary summary({required bool prefill}) =>
      OmBatchSummary.of(records, prefill: prefill);

  static List<OmScanRecord> _decodeRecords(List<dynamic>? raw) {
    final out = <OmScanRecord>[];
    for (final item in raw ?? const []) {
      final record = _decodeRecord(item);
      if (record != null) out.add(record);
    }
    return out;
  }

  /// One sheet, or null when its stored form is unusable.
  static OmScanRecord? _decodeRecord(Object? item) {
    if (item is! Map) return null;
    try {
      return OmScanRecord.fromJson(item.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'paperId': paperId,
        'paperTitle': paperTitle,
        'subject': subject,
        'setCode': setCode,
        'total': total,
        'key': key,
        'records': [for (final r in records) r.toJson()],
        if (batchName.isNotEmpty) 'batchName': batchName,
      };

  static OmBatchSession fromJson(Map<String, dynamic> m) => OmBatchSession(
        id: m['id'] as String? ?? newId(),
        startedAt: DateTime.tryParse(m['startedAt'] as String? ?? '') ??
            DateTime.now(),
        paperId: m['paperId'] as String? ?? '',
        paperTitle: m['paperTitle'] as String? ?? '',
        subject: m['subject'] as String? ?? '',
        setCode: m['setCode'] as String? ?? '',
        total: (m['total'] as num?)?.toInt() ?? 0,
        key: (m['key'] as List? ?? const [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList(),
        records: _decodeRecords(m['records'] as List?),
        batchName: m['batchName'] as String? ?? '',
      );
}

/// The paper and key the scanner opens with next time.
///
/// Tapping "Scan OMR" should land on the camera, not on a form: the tutor
/// marks the same paper all afternoon. This is the small piece of state
/// that makes that possible, and it is deliberately separate from
/// [OmKeyDraft] (which is the key draft the *setup* screen restores).
class OmLastScan {
  final String paperId;
  final String paperTitle;
  final String subject;
  final String setCode;
  final int total;
  final List<int> key;
  final bool batchMode;
  final DateTime savedAt;

  const OmLastScan({
    required this.paperId,
    required this.paperTitle,
    required this.subject,
    required this.setCode,
    required this.total,
    required this.key,
    this.batchMode = true,
    required this.savedAt,
  });

  /// A ready-to-scan configuration: the key is complete and matches [total].
  bool get usable =>
      total > 0 && key.length == total && key.every((k) => k >= 0);

  /// `Physics · 30Q · Set ক` — the camera pill.
  String get pill {
    final parts = <String>[
      if (paperTitle.trim().isNotEmpty) paperTitle.trim(),
      '${total}Q',
      if (setCode.trim().isNotEmpty) 'Set $setCode',
    ];
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
        'paperId': paperId,
        'paperTitle': paperTitle,
        'subject': subject,
        'setCode': setCode,
        'total': total,
        'key': key,
        'batchMode': batchMode,
        'savedAt': savedAt.toIso8601String(),
      };

  static OmLastScan fromJson(Map<String, dynamic> m) => OmLastScan(
        paperId: m['paperId'] as String? ?? '',
        paperTitle: m['paperTitle'] as String? ?? '',
        subject: m['subject'] as String? ?? '',
        setCode: m['setCode'] as String? ?? '',
        total: (m['total'] as num?)?.toInt() ?? 0,
        key: (m['key'] as List? ?? const [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList(),
        batchMode: m['batchMode'] as bool? ?? true,
        savedAt:
            DateTime.tryParse(m['savedAt'] as String? ?? '') ?? DateTime.now(),
      );
}
