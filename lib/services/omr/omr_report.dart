import 'omr_batch.dart';
import 'omr_roster.dart';
import 'omr_store.dart';

/// One question's worth of the class's answers.
///
/// A teacher re-teaches what the class got wrong, so the interesting numbers
/// are per question, not per student: `Q14` missed by three quarters of the
/// room is a lesson plan, not a mark.
class OmQuestionMiss {
  /// 0-based question index, exactly as [OmScanRecord.answers] stores it.
  final int index;

  final int correct;
  final int wrong;
  final int blank;

  const OmQuestionMiss({
    required this.index,
    required this.correct,
    required this.wrong,
    required this.blank,
  });

  /// 1-based question number, as printed on the sheet.
  int get question => index + 1;

  int get total => correct + wrong + blank;

  double get correctPercent => total == 0 ? 0 : correct * 100.0 / total;
  double get wrongPercent => total == 0 ? 0 : wrong * 100.0 / total;
  double get blankPercent => total == 0 ? 0 : blank * 100.0 / total;

  /// Everything that was not the right bubble: wrong and left blank. A
  /// double-marked answer counts as wrong — it is not a mark either.
  double get missPercent => total == 0 ? 0 : (wrong + blank) * 100.0 / total;

  /// Missed by **more than half** the class — the questions to go over
  /// before the next paper.
  bool get needsClassReview => total > 0 && (wrong + blank) * 2 > total;

  /// `Q14 · 62% missed` — the one-line form used in lists and share text.
  String get label => 'Q$question · ${missPercent.round()}% missed';
}

/// Per-question correct / wrong / blank counts across [records], in question
/// order.
///
/// Each record is measured against *its own* stored key, so a mixed set
/// (ক / খ) sitting still produces honest per-question numbers. Questions a
/// record does not carry (a short or older read) are simply not counted.
List<OmQuestionMiss> omQuestionMiss(List<OmScanRecord> records) {
  var count = 0;
  for (final r in records) {
    final n = r.answers.length < r.key.length ? r.answers.length : r.key.length;
    if (n > count) count = n;
  }
  if (count == 0) return const [];

  final correct = List<int>.filled(count, 0);
  final wrong = List<int>.filled(count, 0);
  final blank = List<int>.filled(count, 0);
  for (final r in records) {
    final n = r.answers.length < r.key.length ? r.answers.length : r.key.length;
    for (var i = 0; i < n; i++) {
      final a = r.answers[i];
      if (a < 0) {
        blank[i]++;
      } else if (a == r.key[i]) {
        correct[i]++;
      } else {
        wrong[i]++;
      }
    }
  }

  return [
    for (var i = 0; i < count; i++)
      if (correct[i] + wrong[i] + blank[i] > 0)
        OmQuestionMiss(
          index: i,
          correct: correct[i],
          wrong: wrong[i],
          blank: blank[i],
        ),
  ];
}

/// The questions missed by more than half the class, worst first.
List<OmQuestionMiss> omClassReviewQuestions(List<OmQuestionMiss> stats) {
  final out = [
    for (final s in stats)
      if (s.needsClassReview) s,
  ];
  out.sort((a, b) {
    final d = b.missPercent.compareTo(a.missPercent);
    return d != 0 ? d : a.index.compareTo(b.index);
  });
  return out;
}

/// The most-missed questions overall, worst first, limited to [limit].
///
/// Questions nobody missed are dropped — "0% missed" is not a finding — so
/// this can come back empty on a strong class.
List<OmQuestionMiss> omWorstQuestions(
  List<OmQuestionMiss> stats, {
  int limit = 5,
}) {
  final out = [
    for (final s in stats)
      if (s.missPercent > 0) s,
  ];
  out.sort((a, b) {
    final d = b.missPercent.compareTo(a.missPercent);
    return d != 0 ? d : a.index.compareTo(b.index);
  });
  return out.take(limit).toList();
}

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// `29 Dec 2026` — spelled out without pulling in a date package.
String omShortDate(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';

/// The copy-and-paste report a coach drops into a WhatsApp or Messenger
/// group: what the class scored, who came top, which questions to re-teach,
/// and — only when asked — the full list.
///
/// Pure and dependency-free so the wording is unit-tested rather than
/// discovered by a teacher staring at a half-empty message.
String buildOmrShareText({
  required String title,
  required DateTime date,
  required List<OmScanRecord> records,
  String subject = '',
  String batchName = '',
  OmRoster? roster,
  bool includeAll = false,
  bool prefill = true,
  int topCount = 5,
  int weakCount = 5,
}) {
  final summary = OmBatchSummary.of(records, prefill: prefill);
  final absent = omAbsentStudents(roster, records).length;
  final head = title.trim().isEmpty ? 'OMR result' : title.trim();
  final lines = <String>[];

  // Header
  lines.add('*$head*');
  final meta = <String>[
    omShortDate(date),
    if (batchName.trim().isNotEmpty) 'Batch: ${batchName.trim()}',
    if (subject.trim().isNotEmpty) subject.trim(),
  ];
  lines.add(meta.join(' · '));

  if (records.isEmpty) {
    lines.add('');
    lines.add('No sheets scanned yet.');
    return lines.join('\n');
  }

  // How many sat, and how many did not.
  final count = <String>[
    '${summary.count} ${summary.count == 1 ? 'sheet' : 'sheets'} scanned',
  ];
  if (roster != null && !roster.isEmpty) {
    count.add('$absent absent');
    count.add('${roster.length} on roster');
  }
  lines.add('');
  lines.add(count.join(' · '));

  // Class numbers.
  lines.add('');
  lines.add(
    'Average ${summary.averagePercent.round()}% · '
    'Highest ${summary.bestPercent.round()}% · '
    'Lowest ${summary.worstPercent.round()}%',
  );

  // Top scorers.
  final ranked = sortRecords(records, OmBatchSort.score, prefill: prefill);
  lines.add('');
  lines.add('*Top scorers*');
  for (var i = 0; i < ranked.length && i < topCount; i++) {
    final r = ranked[i];
    final percent = r.total == 0 ? 0 : (r.score * 100 / r.total).round();
    lines.add('${i + 1}. ${_student(r, roster)} — ${r.score}/${r.total} '
        '($percent%)');
  }

  // What to re-teach.
  final weak = omWorstQuestions(
    omQuestionMiss(records),
    limit: weakCount,
  );
  if (weak.isNotEmpty) {
    lines.add('');
    lines.add('*Weakest questions*');
    for (final q in weak) {
      lines.add(
        'Q${q.question} — ${q.missPercent.round()}% missed'
        '${q.needsClassReview ? ' (needs class review)' : ''}',
      );
    }
  }

  // The whole class, on request.
  if (includeAll) {
    final all = sortRecords(records, OmBatchSort.roll, prefill: prefill);
    lines.add('');
    lines.add('*Full class (${all.length})*');
    for (final r in all) {
      final percent = r.total == 0 ? 0 : (r.score * 100 / r.total).round();
      final mark = roster != null && roster.entryFor(r.roll) == null
          ? ' (not in roster)'
          : '';
      lines.add('${_student(r, roster)} — ${r.score}/${r.total} '
          '($percent%)$mark');
    }
  }

  return lines.join('\n');
}

/// `Nusrat Jahan (290723)` with a roster, `Roll 290723` without.
String _student(OmScanRecord record, OmRoster? roster) {
  final name = roster?.nameFor(record.roll);
  final roll = omRollText(record.roll);
  if (name == null) return 'Roll $roll';
  return '$name ($roll)';
}
