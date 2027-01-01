import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/app_settings.dart';
import '../services/omr/omr_batch.dart';
import '../services/omr/omr_report.dart';
import '../services/omr/omr_store.dart';
import '../theme/design_tokens.dart';
import '../widgets/td_ui.dart';
import 'omr_analytics_screen.dart';
import 'omr_exam_history_screen.dart';

/// The Results tab: what the class scored, what needs a second look, and every
/// sitting that has already been archived.
///
/// Three numbers at the top answer the only question a teacher asks between
/// classes — "is anything wrong?" — and the amber row under them goes straight
/// to the sheets that were unclear.
class ResultsTabScreen extends StatefulWidget {
  /// When the four-tab shell hosts this screen it draws its own page chrome.
  final bool embedded;

  /// Local reads. Overridable so a test can hand in a throwing loader and a
  /// corrupt-row loader without touching SharedPreferences.
  final Future<List<OmScanRecord>> Function()? loadScans;
  final Future<List<OmBatchSession>> Function()? loadExams;

  const ResultsTabScreen({
    super.key,
    this.embedded = true,
    this.loadScans,
    this.loadExams,
  });

  @override
  State<ResultsTabScreen> createState() => _ResultsTabScreenState();
}

class _ResultsTabScreenState extends State<ResultsTabScreen> {
  List<OmScanRecord>? _scans;
  List<OmBatchSession>? _exams;
  bool _loading = true;
  bool _inFlight = false;
  String? _loadError;

  /// The tab starts out treated as hidden: the shell mounts every tab at once
  /// and only the selected one is on screen, so the first visible transition
  /// is what should refresh, not the initial build.
  bool _wasVisible = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Coming back to Results after scanning a class set shows the new sitting
    // straight away instead of waiting for a pull-to-refresh.
    final visible = TdTabScope.isVisible(context) ?? true;
    if (visible && !_wasVisible && !_loading) unawaited(_load());
    _wasVisible = visible;
  }

  /// Reads the local history. Every path ends with `_loading = false`: a
  /// device whose preferences cannot be read, or a single row that throws
  /// while decoding, must never leave the tab on a spinner forever.
  Future<void> _load() async {
    if (_inFlight) return;
    _inFlight = true;
    var scans = _scans ?? const <OmScanRecord>[];
    var exams = _exams ?? const <OmBatchSession>[];
    String? error;
    try {
      scans = await (widget.loadScans ?? OmrStore.loadHistory)();
      final loaded = await (widget.loadExams ??
          () => OmrStore.loadExams<OmBatchSession>(
                decode: OmBatchSession.fromJson,
              ))();
      exams = List<OmBatchSession>.of(loaded)
        ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    } catch (e) {
      // Keep whatever was already on screen; the banner explains the refresh.
      error = e.toString();
    } finally {
      _inFlight = false;
      if (mounted) {
        setState(() {
          if (error == null) {
            _scans = List<OmScanRecord>.unmodifiable(scans);
            _exams = List<OmBatchSession>.unmodifiable(exams);
          }
          _loadError = error;
          _loading = false;
        });
      } else {
        _loading = false;
      }
    }
    // Rows are already skipped individually by OmrStore; anything that still
    // throws leaves the previous view in place with a retry on screen.
  }

  int get _flagged {
    final prefill = AppSettings.omrPrefill;
    return (_scans ?? const <OmScanRecord>[])
        .where((r) => OmSheetFlags.needsReview(r, prefill: prefill))
        .length;
  }

  double get _averagePercent {
    final scans = _scans ?? const <OmScanRecord>[];
    if (scans.isEmpty) return 0;
    var sum = 0.0;
    for (final r in scans) {
      sum += r.total == 0 ? 0 : r.score * 100.0 / r.total;
    }
    return sum / scans.length;
  }

  /// The newest sitting that still has unclear sheets — where "Review N
  /// unclear" should land.
  OmBatchSession? get _reviewTarget {
    final prefill = AppSettings.omrPrefill;
    for (final session in _exams ?? const <OmBatchSession>[]) {
      final summary = OmBatchSummary.of(session.records, prefill: prefill);
      if (summary.unclear > 0) return session;
    }
    return null;
  }

  Future<void> _openExam(OmBatchSession session) async {
    await openOmArchivedExam(context, session);
    if (mounted) await _load();
  }

  Future<void> _openHistory() async {
    await openOmExamHistory(context, onOpen: openOmArchivedExam);
    if (mounted) await _load();
  }

  Future<void> _openAnalytics() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const OMrAnalyticsScreen()),
    );
    if (mounted) await _load();
  }

  Future<void> _review() async {
    final target = _reviewTarget;
    if (target != null) {
      await _openExam(target);
      return;
    }
    await _openAnalytics();
  }

  Future<void> _share(OmBatchSession session) async {
    final text = buildOmrShareText(
      title: session.paperTitle,
      date: session.startedAt,
      records: session.records,
      subject: session.subject,
      batchName: session.batchName,
      prefill: AppSettings.omrPrefill,
    );
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Class summary',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: SingleChildScrollView(
                  child: Text(
                    text,
                    style: const TextStyle(
                      fontSize: 12.6,
                      height: 1.5,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TdGhostButton(
                      label: 'Close',
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TdPrimaryButton(
                      label: 'Copy text',
                      leadingIcon: PhosphorIconsRegular.copy,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: text));
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = RefreshIndicator(
      color: AppColors.emerald,
      backgroundColor: AppColors.surface,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          8,
          AppSpacing.gutter,
          28,
        ),
        children: [
          _header(),
          const SizedBox(height: 14),
          _stats(),
          if (_loadError != null && _hasStaleData) ...[
            const SizedBox(height: 12),
            TdAmberBanner(
              text: 'Results could not refresh — tap to retry',
              onTap: _load,
            ),
          ],
          if (_flagged > 0) ...[
            const SizedBox(height: 12),
            TdAmberBanner(
              text: 'Review $_flagged unclear',
              onTap: _review,
            ),
          ],
          const SizedBox(height: 22),
          TdSectionHeading(
            'Exam History',
            trailing: (_exams ?? const <OmBatchSession>[]).isEmpty
                ? null
                : TextButton(
                    onPressed: _openHistory,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.emerald,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'View All',
                      style: TextStyle(fontSize: 12.4),
                    ),
                  ),
          ),
          ..._history(),
        ],
      ),
    );

    if (!widget.embedded) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(child: content),
      );
    }
    return content;
  }

  Widget _header() => Row(
        children: [
          const Expanded(
            child: Text('Results', style: AppTypography.display),
          ),
          TdIconButton(
            icon: PhosphorIconsRegular.chartBar,
            tooltip: 'Class analytics',
            background: AppColors.surface,
            onTap: _openAnalytics,
          ),
        ],
      );

  Widget _stats() {
    final graded = (_scans ?? const <OmScanRecord>[]).length;
    final average = _averagePercent;
    return TdStatStrip(
      stats: [
        TdStat('$graded', 'Graded'),
        TdStat(
          graded == 0 ? '—' : '${average.round()}%',
          'Avg Score',
        ),
        TdStat(
          '$_flagged',
          'Flagged',
          color: _flagged > 0 ? AppColors.amberInk : AppColors.text,
          icon: _flagged > 0 ? PhosphorIconsRegular.warningCircle : null,
        ),
      ],
    );
  }

  bool get _hasStaleData =>
      (_scans ?? const <OmScanRecord>[]).isNotEmpty ||
      (_exams ?? const <OmBatchSession>[]).isNotEmpty;

  List<Widget> _history() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 26),
          child: Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: AppColors.emerald,
              ),
            ),
          ),
        ),
      ];
    }
    final exams = _exams ?? const <OmBatchSession>[];
    if (exams.isEmpty && _loadError != null) {
      return [
        TdEmptyState(
          icon: PhosphorIconsRegular.warningCircle,
          title: 'Could not load results',
          message: 'The stored exam history could not be read. Nothing was '
              'deleted — tap below to try again.',
          action: SizedBox(
            width: 170,
            child: TdPrimaryButton(
              label: 'Try again',
              leadingIcon: PhosphorIconsRegular.arrowsClockwise,
              onPressed: _load,
            ),
          ),
        ),
      ];
    }
    if (exams.isEmpty) {
      return [
        TdEmptyState(
          icon: PhosphorIconsRegular.chartLineUp,
          title: 'No results yet',
          message: 'Scan a class set with the OMR scanner and the sitting '
              'lands here, with the questions to re-teach.',
        ),
      ];
    }
    return [
      for (final session in exams.take(6))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _examCard(session),
        ),
    ];
  }

  Widget _examCard(OmBatchSession session) {
    final prefill = AppSettings.omrPrefill;
    final summary = OmBatchSummary.of(session.records, prefill: prefill);
    final title = session.paperTitle.trim().isEmpty
        ? 'Untitled paper'
        : session.paperTitle.trim();
    final reviewQuestions =
        omClassReviewQuestions(omQuestionMiss(session.records));
    final meta = <String>[
      '${summary.count} ${summary.count == 1 ? 'student' : 'students'}',
      if (summary.count > 0) '${summary.averagePercent.round()}% avg',
      'Graded ${_ago(session.startedAt)}',
    ].join(' · ');

    return TdCard(
      onTap: () => _openExam(session),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cardTitle,
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  onTap: () => _share(session),
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    alignment: Alignment.center,
                    child: const TdIcon(
                      PhosphorIconsRegular.shareNetwork,
                      size: 14,
                      color: AppColors.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.8, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          if (summary.unclear == 0)
            const TdInlinePill(
              'Completed',
              tone: TdTone.emerald,
              icon: PhosphorIconsRegular.checkCircle,
            )
          else if (reviewQuestions.isEmpty)
            TdInlinePill(
              'Needs review: ${summary.unclear} unclear sheets',
              tone: TdTone.amber,
              icon: PhosphorIconsRegular.warningCircle,
            )
          else
            TdInlinePill(
              'Needs review: ${_questionList(reviewQuestions)} missed > 50%',
              tone: TdTone.amber,
              icon: PhosphorIconsRegular.warningCircle,
            ),
        ],
      ),
    );
  }

  String _questionList(List<OmQuestionMiss> questions) {
    final labels = [for (final q in questions.take(2)) 'Q${q.question}'];
    return labels.join(' & ');
  }

  /// `1d ago` / `3h ago` / `just now` — short enough for a card subtitle.
  String _ago(DateTime when) {
    final delta = DateTime.now().difference(when.toLocal());
    if (delta.inMinutes < 2) return 'just now';
    if (delta.inMinutes < 60) return '${delta.inMinutes}m ago';
    if (delta.inHours < 24) return '${delta.inHours}h ago';
    if (delta.inDays < 7) return '${delta.inDays}d ago';
    return omShortDate(when.toLocal());
  }
}
