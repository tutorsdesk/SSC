import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/app_settings.dart';
import '../services/app_style.dart';
import '../services/omr/omr_batch.dart';
import '../services/omr/omr_store.dart';
import '../theme/app_theme.dart';
import '../theme/design_tokens.dart';
import '../widgets/glass_card.dart';
import '../widgets/app_icon.dart';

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
    final r = await OmrStore.loadHistory();
    if (!mounted) return;
    setState(() => _records = r);
  }

  @override
  Widget build(BuildContext context) {
    final records = _records;
    return Scaffold(
      appBar: AppBar(title: const Text('OMR Analytics')),
      body: SafeArea(
        child: records == null
            ? const Center(child: CircularProgressIndicator())
            : records.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No scans yet. Grade OMR sheets from the OMR Scanner and their results will appear here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.muted),
                      ),
                    ),
                  )
                : RefreshIndicator(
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
                  ),
      ),
    );
  }

  // ── overview ────────────────────────────────────────────────────────

  Widget _overview(List<OmScanRecord> r) {
    var scoreSum = 0, pctSum = 0.0, best = 0.0, durSum = 0;
    for (final x in r) {
      scoreSum += x.score;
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
class OmBatchReviewScreen extends StatefulWidget {
  final OmBatchSession session;

  /// Overlay thumbnails per record id (missing for a sheet whose overlay
  /// could not be drawn).
  final Map<String, Uint8List> overlays;

  /// Opens one sheet in the correct editor and returns the filed record, or
  /// null when the teacher backed out without changing anything.
  final Future<OmScanRecord?> Function(OmScanRecord record) onFix;

  /// Class analytics for the whole history.
  final Future<void> Function() onAnalytics;

  /// Export / share the list.
  final Future<void> Function(List<OmScanRecord> records) onShare;

  const OmBatchReviewScreen({
    super.key,
    required this.session,
    this.overlays = const {},
    required this.onFix,
    required this.onAnalytics,
    required this.onShare,
  });

  @override
  State<OmBatchReviewScreen> createState() => _OmBatchReviewScreenState();
}

class _OmBatchReviewScreenState extends State<OmBatchReviewScreen> {
  late List<OmScanRecord> _records = List<OmScanRecord>.of(
    widget.session.records,
  );
  OmBatchSort _sort = OmBatchSort.roll;
  bool _stepping = false;

  bool get _prefill => AppSettings.omrPrefill;

  OmBatchSummary get _summary =>
      OmBatchSummary.of(_records, prefill: _prefill);

  List<OmScanRecord> get _flagged =>
      flaggedRecords(_records, prefill: _prefill, by: _sort);

  List<OmScanRecord> get _visible =>
      sortRecords(_records, _sort, prefill: _prefill);

  Future<void> _fixOne(OmScanRecord record) async {
    if (_stepping) return;
    final fixed = await widget.onFix(record);
    if (fixed == null || !mounted) return;
    final at = _records.indexWhere((r) => r.id == fixed.id);
    if (at < 0) return;
    setState(() => _records[at] = fixed);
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
        final fixed = await widget.onFix(queue[index]);
        if (fixed == null || !mounted) break;
        final at = _records.indexWhere((r) => r.id == fixed.id);
        if (at >= 0) setState(() => _records[at] = fixed);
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

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final flagged = _flagged;
    final rows = _visible;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Class summary'),
        actions: [
          IconButton(
            tooltip: 'Export / share',
            onPressed: _records.isEmpty
                ? null
                : () async => widget.onShare(List.of(_records)),
            icon: const AppIcon(PhosphorIcons.fileText),
          ),
          IconButton(
            tooltip: 'Analytics',
            onPressed: () async => widget.onAnalytics(),
            icon: const AppDuotoneIcon(PhosphorIcons.chartBarDuotone),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            _summaryCard(summary, flagged.length),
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
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _finish,
                icon: const AppIcon(
                  PhosphorIcons.checkCircle,
                  color: AppColors.onColor,
                  size: 18,
                ),
                label: Text('Done · ${_records.length} sheets'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard(OmBatchSummary summary, int flagged) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.session.paperTitle.trim().isEmpty
                ? 'This sitting'
                : widget.session.paperTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            [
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
              _stat('${summary.count}', 'scanned'),
              _stat('${summary.averagePercent.round()}%', 'average'),
              _stat('${summary.bestPercent.round()}%', 'highest'),
              _stat('${summary.worstPercent.round()}%', 'lowest'),
            ],
          ),
          if (flagged > 0) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _stepping ? null : _stepFlagged,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.warning,
                  foregroundColor: AppColors.onColor,
                ),
                icon: _stepping
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.onColor,
                        ),
                      )
                    : const AppIcon(
                        PhosphorIcons.caretRight,
                        size: 17,
                        color: AppColors.onColor,
                      ),
                label: Text('Review $flagged unclear'),
              ),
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
        ],
      ),
    );
  }

  Widget _stat(String value, String label) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 10.5, color: AppTheme.muted),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: _stepping ? null : () => _fixOne(record),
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
                )
              else
                const SizedBox(width: 0),
              if (overlay != null) const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          record.roll.isEmpty
                              ? 'Roll —'
                              : 'Roll ${record.roll}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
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
                    if (flagged)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final label in labels)
                              _badge(label),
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
    return indices.length > 6
        ? 'Q $shown +${indices.length - 6}'
        : 'Q $shown';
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
}
