import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_settings.dart';
import '../services/app_style.dart';
import '../services/omr/omr_batch.dart';
import '../services/omr/omr_report.dart';
import '../services/omr/omr_roster.dart';
import '../services/omr/omr_scanner.dart';
import '../services/omr/omr_store.dart';
import '../services/paper_pdf.dart';
import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';
import '../widgets/app_icon.dart';
import '../widgets/glass_card.dart';
import '../widgets/td_ui.dart';
import '../widgets/omr_answer_review.dart';
import 'omr_exam_history_screen.dart';
import 'omr_roster_sheet.dart';

/// OMR class analytics built from the on-device scan history:
/// overview, subject-wise breakdown, a class leaderboard (top scorers
/// across every saved scan) and the most-missed questions per paper.
class OMrAnalyticsScreen extends StatefulWidget {
  const OMrAnalyticsScreen({super.key});

  @override
  State<OMrAnalyticsScreen> createState() => _OMrAnalyticsScreenState();
}

class _OMrAnalyticsScreenState extends State<OMrAnalyticsScreen> {
  List<OmScanRecord>? _records;
  String? _error;

  @override
  void initState() {
    super.initState();
    AppStyle.mood.value = WorkspaceMood.omr;
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await OmrStore.loadHistory();
      if (!mounted) return;
      setState(() {
        _records = r;
        _error = null;
      });
    } catch (e) {
      // Without this the screen sat on a spinner for ever: the store can fail
      // on a corrupt history, and the teacher had no way back.
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('OMR Analytics')),
        body: SafeArea(child: _body()),
      );

  Widget _body() {
    final records = _records;
    final error = _error;
    if (error != null && records == null) return _failure(error);
    if (records == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (records.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No scans yet. Grade OMR sheets from the OMR Scanner and their '
            'results will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.muted),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
        children: [
          _overview(records),
          const SizedBox(height: 12),
          _bySubject(records),
          const SizedBox(height: 12),
          _leaderboard(records),
          const SizedBox(height: 12),
          _mostMissed(records),
        ],
      ),
    );
  }

  Widget _failure(String message) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Your scan history could not be read.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textDark,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12.5, color: AppTheme.muted),
              ),
              const SizedBox(height: 14),
              TdGhostButton(label: 'Try again', onPressed: _load),
            ],
          ),
        ),
      );

  // ── overview ────────────────────────────────────────────────────────

  Widget _overview(List<OmScanRecord> r) {
    var pctSum = 0.0, best = 0.0, durSum = 0;
    for (final x in r) {
      final pct = x.total == 0 ? 0.0 : x.score * 100.0 / x.total;
      pctSum += pct;
      if (pct > best) best = pct;
      durSum += x.durationMs;
    }
    final avgPct = pctSum / r.length;
    final avgSec = durSum / 1000.0 / r.length;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head('Overview', PhosphorIcons.article),
          const SizedBox(height: 10),
          Row(
            children: [
              _stat('${r.length}', 'scans'),
              _stat('${avgPct.toStringAsFixed(1)}%', 'avg score'),
              _stat('${best.toStringAsFixed(0)}%', 'best'),
              if (avgSec > 0)
                _stat('${avgSec.toStringAsFixed(1)}s', 'avg scan'),
            ],
          ),
        ],
      ),
    );
  }

  // ── subject-wise ────────────────────────────────────────────────────

  Widget _bySubject(List<OmScanRecord> r) {
    final bySubject = <String, List<OmScanRecord>>{};
    for (final x in r) {
      bySubject
          .putIfAbsent(x.subjectName.isEmpty ? '—' : x.subjectName, () => [])
          .add(x);
    }
    final rows = bySubject.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head('By subject', PhosphorIcons.bookOpen),
          const SizedBox(height: 10),
          for (final e in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      e.key,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      '${e.value.length} scans',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.muted,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      '${(_avgPct(e.value)).toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: _avgPct(e.value) >= 50
                            ? AppTheme.success
                            : AppTheme.warning,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      'best ${(_bestPct(e.value)).toStringAsFixed(0)}%',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── leaderboard ─────────────────────────────────────────────────────

  Widget _leaderboard(List<OmScanRecord> r) {
    final ranked = r.toList()
      ..sort((a, b) {
        final pa = a.total == 0 ? 0.0 : a.score * 100.0 / a.total;
        final pb = b.total == 0 ? 0.0 : b.score * 100.0 / b.total;
        return pb.compareTo(pa);
      });
    final top = ranked.take(10).toList();
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head('Leaderboard', PhosphorIcons.trophy),
          const SizedBox(height: 2),
          const Text(
            'Top 10 across all saved scans on this device',
            style: TextStyle(fontSize: 11, color: AppTheme.muted),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < top.length; i++) _leaderRow(i + 1, top[i]),
        ],
      ),
    );
  }

  Widget _leaderRow(int rank, OmScanRecord x) {
    final pct = x.total == 0 ? 0.0 : x.score * 100.0 / x.total;
    final medals = {
      1: const Color(0xFFE8B93C),
      2: const Color(0xFFB8C2D2),
      3: const Color(0xFFC98A4B),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: medals[rank] ?? AppTheme.border,
            ),
            alignment: Alignment.center,
            child: Text(
              '$rank',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  x.roll.isEmpty ? 'Roll —' : 'Roll ${x.roll}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${x.paperTitle.isEmpty ? '—' : x.paperTitle}${x.subjectName.isEmpty ? '' : ' • ${x.subjectName}'}',
                  style: const TextStyle(fontSize: 10.5, color: AppTheme.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${x.score}/${x.total}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primary,
                ),
              ),
              Text(
                '${pct.toStringAsFixed(1)}%   '
                'C${x.correct} W${x.wrong} B${x.blank}${x.ambiguous > 0 ? ' D${x.ambiguous}' : ''}',
                style: const TextStyle(fontSize: 10, color: AppTheme.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── most missed questions ───────────────────────────────────────────

  Widget _mostMissed(List<OmScanRecord> r) {
    // Aggregate per paper: attempts + correct per question number.
    final byPaper = <String, List<OmScanRecord>>{};
    for (final x in r) {
      byPaper
          .putIfAbsent(x.paperTitle.isEmpty ? '—' : x.paperTitle, () => [])
          .add(x);
    }
    final papers = byPaper.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    final shown = papers.take(4).toList();

    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head('Most missed questions', PhosphorIcons.question),
          const SizedBox(height: 2),
          const Text(
            'Questions with the lowest correct rate (needs at least 2 attempts).',
            style: TextStyle(fontSize: 11, color: AppTheme.muted),
          ),
          const SizedBox(height: 8),
          for (final e in shown) _missedBlock(e.key, e.value),
        ],
      ),
    );
  }

  Widget _missedBlock(String paper, List<OmScanRecord> recs) {
    final attempts = <int, int>{};
    final correct = <int, int>{};
    var maxNo = 0;
    for (final x in recs) {
      final n = math.min(x.answers.length, x.key.length);
      for (var i = 0; i < n; i++) {
        final no = i + 1;
        if (no > maxNo) maxNo = no;
        attempts[no] = (attempts[no] ?? 0) + 1;
        if (x.answers[i] == x.key[i]) correct[no] = (correct[no] ?? 0) + 1;
      }
    }
    final missed = <(int, int, int)>[]; // (no, correct, attempts)
    for (var no = 1; no <= maxNo; no++) {
      final a = attempts[no] ?? 0;
      if (a < 2) continue;
      missed.add((no, correct[no] ?? 0, a));
    }
    missed.sort((a, b) => (a.$2 / a.$3).compareTo(b.$2 / b.$3));
    if (missed.isEmpty) return const SizedBox.shrink();
    final top = missed.take(6).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            paper,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in top)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: m.$2 == 0
                        ? const Color(0x22E5484D)
                        : AppTheme.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: m.$2 == 0
                          ? const Color(0xFFE5484D).withOpacity(.5)
                          : AppTheme.border,
                    ),
                  ),
                  child: Text(
                    'Q${m.$1}  ${m.$2}/${m.$3}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: m.$2 == 0
                          ? const Color(0xFFE5484D)
                          : AppTheme.textDark,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ── helpers ─────────────────────────────────────────────────────────

  double _avgPct(List<OmScanRecord> r) {
    if (r.isEmpty) return 0;
    var s = 0.0;
    for (final x in r) {
      s += x.total == 0 ? 0.0 : x.score * 100.0 / x.total;
    }
    return s / r.length;
  }

  double _bestPct(List<OmScanRecord> r) {
    var best = 0.0;
    for (final x in r) {
      final p = x.total == 0 ? 0.0 : x.score * 100.0 / x.total;
      if (p > best) best = p;
    }
    return best;
  }

  Widget _head(String title, IconData icon) => Row(
        children: [
          AppIcon(icon, size: 18, color: AppTheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );

  Widget _stat(String value, String label) => Expanded(
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 10.5, color: AppTheme.muted),
            ),
          ],
        ),
      );
}

/// The end of a batch: the class at a glance, and only the exceptions in
/// the way.
///
/// Forty sheets produce maybe three that a teacher must look at. This screen
/// is built around that ratio: the summary answers "how did the class do",
/// the list is sortable so a roll can be found or a leaderboard read, and
/// the one prominent action walks through *only* the flagged sheets using
/// the same tap-to-correct editor as a single scan. A clean sheet is never
/// opened.
/// The class summary: what the sitting produced, who needs a look, and what
/// to re-teach — with one-tap ways to get it into the class group.
///
/// Usable straight from a live sitting (the scanner supplies the correction
/// editor and the export) and from the exam history, where the screen falls
/// back to correcting a saved record and exporting the PDF itself.
class OmBatchReviewScreen extends StatefulWidget {
  final OmBatchSession session;

  /// Overlay thumbnails per record id (missing for a sheet whose overlay
  /// could not be drawn, and for every sheet re-opened from history).
  final Map<String, Uint8List> overlays;

  /// The class roster the sitting is graded against, when one is linked.
  final OmRoster? roster;

  /// Opens one sheet in the host's correct editor. Null when there is no
  /// scan result behind the sheet — the history — and the screen then opens
  /// the record itself.
  final Future<OmScanRecord?> Function(OmScanRecord record)? onFix;

  /// Told when the teacher links, edits or unlinks the roster, so the host
  /// can keep its own copy (and the live toast's names) in step.
  final void Function(OmRoster? roster)? onRosterLinked;

  /// Class analytics for the whole history; hidden when null.
  final Future<void> Function()? onAnalytics;

  /// Export / share the list as a PDF. Null exports it right here.
  final Future<void> Function(List<OmScanRecord> records)? onShare;

  const OmBatchReviewScreen({
    super.key,
    required this.session,
    this.overlays = const {},
    this.roster,
    this.onFix,
    this.onRosterLinked,
    this.onAnalytics,
    this.onShare,
  });

  @override
  State<OmBatchReviewScreen> createState() => _OmBatchReviewScreenState();
}

class _OmBatchReviewScreenState extends State<OmBatchReviewScreen> {
  late List<OmScanRecord> _records = List<OmScanRecord>.of(
    widget.session.records,
  );
  late OmRoster? _roster = widget.roster;
  OmBatchSort _sort = OmBatchSort.roll;
  bool _stepping = false;
  bool _includeAll = false;

  bool get _prefill => AppSettings.omrPrefill;

  String get _title => widget.session.paperTitle.trim().isEmpty
      ? 'OMR result'
      : widget.session.paperTitle.trim();

  OmBatchSummary get _summary => OmBatchSummary.of(_records, prefill: _prefill);

  List<OmScanRecord> get _flagged =>
      flaggedRecords(_records, prefill: _prefill, by: _sort);

  List<OmScanRecord> get _visible =>
      sortRecords(_records, _sort, prefill: _prefill);

  List<OmRosterEntry> get _absent => omAbsentStudents(_roster, _records);

  List<OmScanRecord> get _unmatched => omUnmatchedRolls(_roster, _records);

  /// `Nusrat Jahan (290723)` with a roster, `Roll 290723` without.
  String _who(OmScanRecord record) {
    final name = _roster?.nameFor(record.roll);
    final roll = omRollText(record.roll);
    if (name == null) return 'Roll $roll';
    return '$name ($roll)';
  }

  /// True when a roster is linked and this roll is not on it — a typo, or a
  /// student who joined after the list was drawn up.
  bool _notInRoster(OmScanRecord record) =>
      _roster != null && _roster!.entryFor(record.roll) == null;

  // ── review ──────────────────────────────────────────────────────────

  Future<OmScanRecord?> _fix(OmScanRecord record) async {
    final fixed = await (widget.onFix ?? _fixSaved)(record);
    if (fixed == null || !mounted) return null;
    final at = _records.indexWhere((r) => r.id == fixed.id);
    if (at >= 0) setState(() => _records[at] = fixed);
    return fixed;
  }

  /// A sheet from an archived exam: the reads are rebuilt from the record,
  /// corrected in the same tap-to-correct editor, and filed back over the
  /// original in history.
  Future<OmScanRecord?> _fixSaved(OmScanRecord record) async {
    final seeded = OmScanResult.fromRecord(record);
    final reviewed = await reviewOmrSheet(
      context,
      seeded,
      title: _roster == null ? 'Roll ${omRollText(record.roll)}' : _who(record),
      subtitle: widget.session.paperTitle,
    );
    if (reviewed == null || !mounted) return null;
    final fixed = reviewed.result;
    final key = record.key.isEmpty ? widget.session.key : record.key;
    final graded = OMrScanner.grade(fixed, key);
    final corrected = correctRecord(record, fixed, graded, prefill: _prefill);
    await OmrStore.addRecord(corrected);
    return corrected;
  }

  /// Walks the flagged sheets one after another; a cancel stops the queue
  /// where it is, so a teacher can stop after the first sheet.
  Future<void> _stepFlagged() async {
    if (_stepping) return;
    setState(() => _stepping = true);
    try {
      var queue = _flagged;
      var index = 0;
      while (index < queue.length && mounted) {
        final fixed = await _fix(queue[index]);
        if (fixed == null || !mounted) break;
        queue = _flagged;
        if (queue.isEmpty) break;
        final next = queue.indexWhere((r) => r.id == fixed.id);
        index = next < 0 ? 0 : next + 1;
      }
    } finally {
      if (mounted) setState(() => _stepping = false);
    }
  }

  void _finish() => Navigator.of(context).pop(_records);

  // ── roster ──────────────────────────────────────────────────────────

  Future<void> _editRoster() async {
    final roster = await showOmRosterEditor(
      context,
      batchName: _roster?.batchName ?? widget.session.batchName,
    );
    if (roster == null || !mounted) return;
    setState(() => _roster = roster);
    widget.onRosterLinked?.call(roster);
  }

  void _unlinkRoster() {
    setState(() => _roster = null);
    widget.onRosterLinked?.call(null);
  }

  // ── share ───────────────────────────────────────────────────────────

  String get _shareText => buildOmrShareText(
        title: _title,
        date: widget.session.startedAt,
        records: _records,
        subject: widget.session.subject,
        batchName: widget.session.batchName,
        roster: _roster,
        includeAll: _includeAll,
        prefill: _prefill,
      );

  Future<void> _shareSheet() async {
    if (_records.isEmpty) {
      _toast('Nothing to share yet — scan a sheet first.');
      return;
    }
    var includeAll = _includeAll;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Share summary',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  'A message the class group can read at a glance.',
                  style: TextStyle(fontSize: 11.5, color: AppTheme.muted),
                ),
                CheckboxListTile(
                  value: includeAll,
                  onChanged: (v) => setSheet(() => includeAll = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    'Include all students',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Every row is appended after the numbers.',
                    style: TextStyle(fontSize: 11, color: AppTheme.muted),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.of(c).pop('share'),
                        icon: const AppIcon(
                          PhosphorIcons.shareNetwork,
                          size: 16,
                          color: AppColors.onColor,
                        ),
                        label: const Text('Share'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(c).pop('copy'),
                        icon: const AppIcon(PhosphorIcons.copy, size: 16),
                        label: const Text('Copy text'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    setState(() => _includeAll = includeAll);
    if (action == 'copy') {
      await _copySummary();
    } else {
      await _shareSummary();
    }
  }

  Future<void> _copySummary() async {
    final text = _shareText;
    await Clipboard.setData(ClipboardData(text: text));
    _toast('Copied — paste it in your class group.');
  }

  /// WhatsApp first (the app, or the web fallback), clipboard when there is
  /// nothing to open it with. A long class list is copied rather than pushed
  /// through a URL.
  Future<void> _shareSummary() async {
    final text = _shareText;
    if (text.length <= 3500) {
      final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
      try {
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
          return;
        }
      } catch (_) {
        // fall through to the clipboard
      }
    }
    await _copySummary();
  }

  Future<void> _sharePdf() async {
    final host = widget.onShare;
    if (host != null) {
      await host(List<OmScanRecord>.of(_records));
      return;
    }
    try {
      await PaperPdf.shareOmrClassList(
        title: _title,
        subject: widget.session.subject,
        setCode: widget.session.setCode,
        total: widget.session.total,
        records: List<OmScanRecord>.of(_records),
        prefill: _prefill,
        names: _names,
      );
    } catch (error) {
      _toast('Export failed: $error');
    }
  }

  /// Roll key → name, for the PDF's name column.
  Map<String, String> get _names {
    final out = <String, String>{};
    for (final record in _records) {
      final name = _roster?.nameFor(record.roll);
      final key = omRollKey(record.roll);
      if (name != null && key.isNotEmpty) out[key] = name;
    }
    return out;
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // ── build ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final flagged = _flagged;
    final rows = _visible;
    final absent = _absent;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: TdTopBar(
                title: _title,
                centered: true,
                onBack: () => Navigator.of(context).maybePop(),
                actions: [
                  TdIconButton(
                    icon: PhosphorIconsRegular.clockCounterClockwise,
                    tooltip: 'Exam history',
                    onTap: () => openOmExamHistory(
                      context,
                      onOpen: openOmArchivedExam,
                    ),
                  ),
                  TdIconButton(
                    icon: PhosphorIconsRegular.shareNetwork,
                    tooltip: 'Export / share PDF',
                    onTap: _records.isEmpty ? null : _sharePdf,
                  ),
                  if (widget.onAnalytics != null)
                    TdIconButton(
                      icon: PhosphorIconsRegular.chartBar,
                      tooltip: 'Analytics',
                      onTap: () async => widget.onAnalytics!(),
                    ),
                ],
              ),
            ),
            Expanded(child: _body(summary, flagged.length, rows, absent)),
          ],
        ),
      ),
      bottomNavigationBar: _bottomActions(),
    );
  }

  /// The scrollable half of the summary: numbers, the nudge, the roster and
  /// every sheet in the sitting.
  Widget _body(
    OmBatchSummary summary,
    int flagged,
    List<OmScanRecord> rows,
    List<OmRosterEntry> absent,
  ) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        _summaryCard(summary, flagged),
        const SizedBox(height: 12),
        _sortRow(),
        const SizedBox(height: 6),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                'No sheets in this sitting.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ),
        for (final record in rows) _sheetRow(record),
        if (absent.isNotEmpty) ..._absentSection(absent),
        ..._missSection(),
        const SizedBox(height: 16),
        TdPrimaryButton(
          label: 'Done · ${_records.length} sheets',
          leadingIcon: PhosphorIconsRegular.checkCircle,
          onPressed: _finish,
        ),
      ],
    );
  }

  /// Share Summary · Export PDF, pinned to the bottom of the page.
  Widget _bottomActions() => Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.hairline)),
        ),
        child: Row(
          children: [
            Expanded(
              child: TdGhostButton(
                label: 'Share Summary',
                icon: PhosphorIconsRegular.shareNetwork,
                onPressed: _records.isEmpty ? null : _shareSheet,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TdPrimaryButton(
                label: 'Export PDF',
                leadingIcon: PhosphorIconsRegular.filePdf,
                onPressed: _records.isEmpty ? null : _sharePdf,
              ),
            ),
          ],
        ),
      );

  Widget _summaryCard(OmBatchSummary summary, int flagged) {
    final roster = _roster;
    final unmatched = _unmatched.length;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            [
              omShortDate(widget.session.startedAt),
              if (roster != null && roster.batchName.trim().isNotEmpty)
                roster.batchName.trim(),
              '${widget.session.total}Q',
              if (widget.session.setCode.isNotEmpty)
                'Set ${widget.session.setCode}',
              if (widget.session.subject.isNotEmpty) widget.session.subject,
            ].join(' · '),
            style: const TextStyle(fontSize: 11.5, color: AppTheme.muted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _stat('${summary.count}', 'Scanned'),
              _stat('${summary.averagePercent.round()}%', 'Avg Score'),
              _stat('${summary.unclear}', 'Unclear', color: AppColors.amberInk),
            ],
          ),
          if (flagged > 0) ...[
            const SizedBox(height: 14),
            TdAmberBanner(
              text: 'Review $flagged unclear',
              showChevron: true,
              onTap: _stepping ? null : _stepFlagged,
            ),
          ] else ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const AppIcon(
                  PhosphorIcons.checkCircle,
                  size: 16,
                  color: AppTheme.success,
                ),
                const SizedBox(width: 6),
                Text(
                  'Every sheet reads cleanly.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.success,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (roster == null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _editRoster,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const AppDuotoneIcon(
                  PhosphorIcons.usersThreeDuotone,
                  size: 16,
                ),
                label: const Text('Link a class roster'),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: _editRoster,
                    behavior: HitTestBehavior.opaque,
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      children: [
                        const AppDuotoneIcon(
                          PhosphorIcons.usersThreeDuotone,
                          size: 16,
                        ),
                        Text(
                          roster.batchName.trim().isEmpty
                              ? '${roster.length} students'
                              : '${roster.batchName.trim()} · '
                                  '${roster.length} students',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (unmatched > 0) _badge('$unmatched not in roster'),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Unlink roster',
                  onPressed: _unlinkRoster,
                  visualDensity: VisualDensity.compact,
                  icon: const AppIcon(
                    PhosphorIcons.x,
                    size: 15,
                    color: AppTheme.muted,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _stat(String value, String label, {Color? color}) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 18,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: color ?? AppColors.text,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 10.8, color: AppColors.muted),
            ),
          ],
        ),
      );

  Widget _sortRow() {
    Widget chip(String label, OmBatchSort sort) {
      final on = _sort == sort;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: GestureDetector(
          onTap: () => setState(() => _sort = sort),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: on ? AppColors.omr : Colors.transparent,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: on ? AppColors.omr : AppTheme.muted.withOpacity(.4),
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: on ? AppColors.onColor : AppTheme.muted,
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip('Roll', OmBatchSort.roll),
        chip('Score', OmBatchSort.score),
        chip('Needs review', OmBatchSort.review),
      ],
    );
  }

  Widget _sheetRow(OmScanRecord record) {
    final flagged = OmSheetFlags.needsReview(record, prefill: _prefill);
    final labels = OmSheetFlags.panelLabels(record, prefill: _prefill);
    final percent =
        record.total == 0 ? 0 : (record.score * 100 / record.total).round();
    final overlay = widget.overlays[record.id];
    final notInRoster = _notInRoster(record);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: _stepping ? null : () => _fix(record),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: flagged
                  ? AppTheme.warning.withOpacity(.55)
                  : Colors.black.withOpacity(.06),
            ),
          ),
          child: Row(
            children: [
              if (overlay != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 34,
                    height: 44,
                    child: Image.memory(overlay, fit: BoxFit.cover),
                  ),
                ),
              if (overlay != null) const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _who(record),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${record.score}/${record.total} · $percent%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.muted,
                          ),
                        ),
                      ],
                    ),
                    if (flagged || notInRoster)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (notInRoster) _badge('Not in roster'),
                            for (final label in labels) _badge(label),
                            if (record.reviewIndices.isNotEmpty)
                              _badge(_questionList(record.reviewIndices)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const AppIcon(
                PhosphorIcons.caretRight,
                size: 14,
                color: AppTheme.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _questionList(List<int> indices) {
    final shown = indices.take(6).map((i) => i + 1).join(', ');
    return indices.length > 6 ? 'Q $shown +${indices.length - 6}' : 'Q $shown';
  }

  Widget _badge(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: AppTheme.warning.withOpacity(.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.warning,
          ),
        ),
      );

  // ── absentees ───────────────────────────────────────────────────────

  List<Widget> _absentSection(List<OmRosterEntry> absent) => [
        const SizedBox(height: 6),
        GlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const AppDuotoneIcon(
                    PhosphorIcons.usersThreeDuotone,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Absent · ${absent.length}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'On the roster, not scanned in this sitting.',
                style: TextStyle(fontSize: 11, color: AppTheme.muted),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final entry in absent)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Text(
                        entry.label,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ];

  // ── question miss rate ──────────────────────────────────────────────

  List<Widget> _missSection() {
    final stats = omQuestionMiss(_records);
    if (stats.isEmpty) return const [];
    final review = omClassReviewQuestions(stats);
    final worst = omWorstQuestions(stats, limit: 6);
    return [
      const SizedBox(height: 10),
      GlassCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const AppDuotoneIcon(
                  PhosphorIcons.chartBarDuotone,
                  size: 17,
                ),
                const SizedBox(width: 6),
                const Text(
                  'Question miss rate',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Wrong or left blank, per question across the sitting.',
              style: TextStyle(fontSize: 11, color: AppTheme.muted),
            ),
            if (review.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final q in review)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.warning.withOpacity(.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.warning.withOpacity(.45),
                        ),
                      ),
                      child: Text(
                        'Q${q.question} · ${q.missPercent.round()}%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.warning,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Needs class review — missed by more than half the class.',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.warning,
                ),
              ),
            ],
            const SizedBox(height: 10),
            for (final q in worst) _missRow(q),
          ],
        ),
      ),
    ];
  }

  Widget _missRow(OmQuestionMiss q) {
    final highlight = q.needsClassReview;
    final accent = highlight ? AppTheme.warning : AppColors.omr;
    return Tooltip(
      message: 'Q${q.question} — ${q.wrongPercent.round()}% wrong, '
          '${q.blankPercent.round()}% blank, '
          '${q.correctPercent.round()}% correct '
          '(${q.total} sheets)',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Text(
                'Q${q.question}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  height: 7,
                  color: AppTheme.surfaceAlt,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor:
                        (q.missPercent / 100).clamp(0.02, 1.0).toDouble(),
                    child: Container(color: accent),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 92,
              child: Text(
                '${q.missPercent.round()}% · ${q.wrong}w ${q.blank}b',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: highlight ? AppTheme.warning : AppTheme.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens an archived exam's class summary: roster matching, correction of the
/// saved sheets, the share text and the PDF all work without the scanner.
Future<void> openOmArchivedExam(
  BuildContext context,
  OmBatchSession session,
) async {
  var current = session;
  final rosterJson = current.batchName.trim().isEmpty
      ? null
      : await OmrStore.loadRoster(current.batchName);
  final roster = rosterJson == null ? null : OmRoster.fromJson(rosterJson);
  if (!context.mounted) return;
  final updated = await Navigator.of(context).push<List<OmScanRecord>>(
    MaterialPageRoute(
      builder: (_) => OmBatchReviewScreen(
        session: current,
        roster: roster,
        onRosterLinked: (r) {
          current = current.withBatchName(r?.batchName ?? '');
        },
      ),
    ),
  );
  if (updated == null) return;
  var merged = current;
  for (final record in updated) {
    merged = merged.withRecord(record);
  }
  await OmrStore.saveExam(merged.toJson());
}
