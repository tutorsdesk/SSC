import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/app_settings.dart';
import '../services/app_style.dart';
import '../services/omr/omr_batch.dart';
import '../services/omr/omr_report.dart';
import '../services/omr/omr_store.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/glass_card.dart';

/// Every finished sitting, newest first.
///
/// The active session key only holds the stack being scanned right now; this
/// is the archive behind it, so a teacher can go back to last week's test,
/// check who was flagged, re-share the report, or re-open a sheet that was
/// left unclear.
class OmExamHistoryScreen extends StatefulWidget {
  /// Opens one archived exam — the caller owns where the summary comes from,
  /// so this screen never needs to know about the review UI.
  final Future<void> Function(BuildContext context, OmBatchSession session)
      onOpen;

  const OmExamHistoryScreen({super.key, required this.onOpen});

  @override
  State<OmExamHistoryScreen> createState() => _OmExamHistoryScreenState();
}

class _OmExamHistoryScreenState extends State<OmExamHistoryScreen> {
  List<OmBatchSession>? _exams;

  @override
  void initState() {
    super.initState();
    AppStyle.mood.value = WorkspaceMood.omr;
    _load();
  }

  Future<void> _load() async {
    final exams = await OmrStore.loadExams<OmBatchSession>(
      decode: OmBatchSession.fromJson,
    );
    if (!mounted) return;
    setState(() {
      _exams = exams..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    });
  }

  Future<void> _open(OmBatchSession session) async {
    await widget.onOpen(context, session);
    // The summary may have corrected a sheet; reload when it closes.
    if (mounted) await _load();
  }

  Future<void> _delete(OmBatchSession session) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this exam?'),
        content: Text(
          '${session.records.length} sheets from '
          '${omShortDate(session.startedAt)} are removed from the exam '
          'history. The individual scans stay in the scan history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (go != true) return;
    await OmrStore.deleteExam(session.id);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final exams = _exams;
    return Scaffold(
      appBar: AppBar(title: const Text('Exam history')),
      body: SafeArea(
        child: exams == null
            ? const Center(child: CircularProgressIndicator())
            : exams.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No exams yet. A sitting is saved here when you tap '
                        'Done on its class summary.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.muted),
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                      children: _grouped(exams),
                    ),
                  ),
      ),
    );
  }

  /// The list, grouped by day: a teacher looking for "the test we sat on
  /// Sunday" should not have to read eleven dates in a row.
  List<Widget> _grouped(List<OmBatchSession> exams) {
    final out = <Widget>[];
    String? day;
    for (final session in exams) {
      final label = omShortDate(session.startedAt);
      if (label != day) {
        day = label;
        out.add(
          Padding(
            padding: EdgeInsets.fromLTRB(2, out.isEmpty ? 0 : 10, 2, 8),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: AppTheme.muted,
                letterSpacing: .3,
              ),
            ),
          ),
        );
      }
      out.add(_card(session));
    }
    return out;
  }

  Widget _card(OmBatchSession session) {
    final prefill = AppSettings.omrPrefill;
    final summary = OmBatchSummary.of(session.records, prefill: prefill);
    final flagged = summary.unclear;
    final title = session.paperTitle.trim().isEmpty
        ? 'Untitled paper'
        : session.paperTitle.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () => _open(session),
        onLongPress: () => _delete(session),
        borderRadius: BorderRadius.circular(16),
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (flagged > 0) _flagBadge(flagged),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                [
                  omShortDate(session.startedAt),
                  if (session.batchName.trim().isNotEmpty)
                    session.batchName.trim(),
                  '${session.total}Q',
                  if (session.subject.trim().isNotEmpty) session.subject.trim(),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: AppTheme.muted),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _stat('${summary.count}', 'sheets'),
                  _stat('${summary.averagePercent.round()}%', 'average'),
                  _stat('${summary.bestPercent.round()}%', 'highest'),
                  const Spacer(),
                  const AppIcon(
                    PhosphorIcons.caretRight,
                    size: 14,
                    color: AppTheme.muted,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _flagBadge(int count) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppTheme.warning.withOpacity(.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '$count to review',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.warning,
          ),
        ),
      );

  Widget _stat(String value, String label) => Padding(
        padding: const EdgeInsets.only(right: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 10, color: AppTheme.muted),
            ),
          ],
        ),
      );
}

/// Convenience for the OMR hub: pops the history screen when one is picked.
Future<void> openOmExamHistory(
  BuildContext context, {
  required Future<void> Function(BuildContext context, OmBatchSession session)
      onOpen,
}) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => OmExamHistoryScreen(onOpen: onOpen)),
    );
