import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/omr/omr_scanner.dart';
import '../theme/design_tokens.dart';
import 'td_ui.dart';

/// The four printed option letters, in scan order.
const _omOptionLabels = <String>['ক', 'খ', 'গ', 'ঘ'];

/// True when question [i] was read with a margin a teacher should check: a
/// blank/double mark, or an ink gap too small to call.
///
/// The row list and the "Review Grading" progress bar both use this one
/// predicate, so a sheet can never claim progress over a row that still shows
/// an amber flag.
bool omQuestionUnclear(OmScanResult result, int i) {
  if (i < 0 || i >= result.answers.length) return false;
  final inks = i < result.inks.length ? result.inks[i] : const <double>[];
  final sorted = List<double>.of(inks)..sort((a, b) => b.compareTo(a));
  final gap = sorted.length >= 2 ? sorted[0] - sorted[1] : 0.0;
  return result.answers[i] < 0 || gap < OMrScanner.minOptionMargin + 0.08;
}

/// What the teacher chose at the bottom of the sheet review.
enum OmReviewAction { done, next }

/// The corrected sheet and the teacher's choice: file it, or walk on to the
/// next unclear sheet in the queue.
class OmReviewOutcome {
  final OmScanResult result;
  final OmReviewAction action;

  const OmReviewOutcome(this.result, this.action);
}

/// Tap-to-correct review of one sheet: identity digits first (only amber when
/// a panel came back unclear), then one row per question.
///
/// The row list is rendered inline by the exam flow as well as inside
/// [reviewOmrSheet], so it stays a plain column of cards.
class OmrAnswerReview extends StatelessWidget {
  final OmScanResult result;
  final ValueChanged<OmScanResult> onChanged;

  /// The pushed review screen owns its own heading and grading card, so it
  /// drops the inline introduction.
  final bool compact;

  const OmrAnswerReview({
    super.key,
    required this.result,
    required this.onChanged,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compact) ...[
            const Text(
              'Review the detected answers',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'Compare with the photo. Amber rows need attention. Tap an option '
              'to correct a reading; leave real double marks as Double.',
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          _IdentityCard(
            label: 'Roll',
            value: result.roll,
            onSaved: (roll) => onChanged(result.corrected(roll: roll)),
          ),
          const SizedBox(height: AppSpacing.md),
          _IdentityCard(
            label: 'Registration',
            value: result.registration,
            onSaved: (reg) => onChanged(result.corrected(registration: reg)),
          ),
          const SizedBox(height: AppSpacing.lg),
          _questionBand(),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Ink gap is the darkest bubble minus the next darkest. It is a '
            'scan-quality signal, not a probability that the answer is correct.',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ],
      );

  /// Questions side by side, five to a column, scrolling left → right.
  ///
  /// A 30-question sheet used to be 30 tall cards — a teacher checking a class
  /// set scrolled down forever. Swiping across columns keeps the whole paper
  /// one gesture wide, and the cards stay small enough that five fit on a
  /// phone screen.
  Widget _questionBand() {
    const perColumn = 5;
    const width = 286.0;
    final columns = <List<int>>[];
    for (var i = 0; i < result.total; i += perColumn) {
      columns.add([
        for (var j = i; j < i + perColumn && j < result.total; j++) j,
      ]);
    }
    if (columns.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Questions',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const Spacer(),
            if (columns.length > 1)
              const Text(
                'swipe for the rest ›',
                style: TextStyle(fontSize: 11.4, color: AppColors.muted),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          key: const Key('omr-review-hgrid'),
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columns.length; c++) ...[
                if (c > 0) const SizedBox(width: 10),
                SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final i in columns[c]) _row(i)],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(int i) {
    final inks = i < result.inks.length ? result.inks[i] : const <double>[];
    final sorted = List<double>.of(inks)..sort((a, b) => b.compareTo(a));
    final gap = sorted.length >= 2 ? sorted[0] - sorted[1] : 0.0;
    final uncertain = omQuestionUnclear(result, i);
    final corrected = result.correctedIndices.contains(i);
    final flagged = uncertain && !corrected;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: flagged ? AppColors.amberFill : AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(
          color: flagged ? AppColors.amberBorder : AppColors.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                'Q${i + 1}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: flagged ? AppColors.amberInk : AppColors.text,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'gap ${gap.toStringAsFixed(2)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.6,
                    color: AppColors.muted,
                  ),
                ),
              ),
              TdInlinePill(
                corrected
                    ? 'Corrected'
                    : flagged
                        ? 'Review'
                        : 'Clear',
                tone: corrected
                    ? TdTone.emerald
                    : flagged
                        ? TdTone.amber
                        : TdTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final answer in [0, 1, 2, 3, -1, -2])
                TdChip(
                  label: answer == -1
                      ? 'Blank'
                      : answer == -2
                          ? 'Dbl'
                          : _omOptionLabels[answer],
                  selected: result.answers[i] == answer,
                  onTap: () {
                    final next = List<int>.of(result.answers)..[i] = answer;
                    onChanged(result.corrected(answers: next));
                  },
                ),
            ],
          ),
          if (inks.length == 4) ...[
            const SizedBox(height: 7),
            Row(
              children: [
                for (var o = 0; o < 4; o++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 3),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: inks[o].clamp(0.0, 1.0).toDouble(),
                          backgroundColor: AppColors.progressTrack,
                          color: inks[o] >= 0.5
                              ? AppColors.emeraldMid
                              : AppColors.hairline,
                          minHeight: 3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One identity panel (roll or registration) as single-digit boxes.
///
/// A `?` is the scanner saying it could not read that column; it is shown on
/// amber and is the only box that has to be filled, but any digit can be
/// tapped. Edits stay local until [onSaved], so a half-typed roll never leaks
/// into the graded record.
class _IdentityCard extends StatefulWidget {
  final String label;
  final String value;
  final ValueChanged<String> onSaved;

  const _IdentityCard({
    required this.label,
    required this.value,
    required this.onSaved,
  });

  @override
  State<_IdentityCard> createState() => _IdentityCardState();
}

class _IdentityCardState extends State<_IdentityCard> {
  late String _draft = widget.value;

  /// Index of the box being edited; the digit pad sits inline under the boxes
  /// so a correction never leaves the card (and never opens a sheet over it).
  int? _active;

  @override
  void didUpdateWidget(covariant _IdentityCard old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _draft = widget.value;
  }

  bool get _dirty => _draft != widget.value;
  bool get _unclear => _draft.contains('?');
  List<String> get _digits => _draft.isEmpty ? const ['?'] : _draft.split('');

  void _setDigit(int at, String digit) {
    final digits = List<String>.of(_digits);
    final next = digits.length > at
        ? (digits..[at] = digit).join()
        : '${digits.join()}$digit';
    setState(() {
      _draft = next;
      _active = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final unclear = _unclear;
    final digits = _digits;
    return TdCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      color: unclear ? AppColors.amberFill : null,
      borderColor: unclear ? AppColors.amberBorder : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TdIcon(
                unclear
                    ? PhosphorIconsRegular.warning
                    : PhosphorIconsRegular.pencilSimple,
                size: 15,
                color: unclear ? AppColors.amberInk : AppColors.muted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  unclear ? '${widget.label} unclear' : widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: unclear ? AppColors.amberInk : AppColors.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TdPillButton(
                label: 'Save',
                icon: PhosphorIconsRegular.check,
                filled: true,
                onTap: _dirty ? () => widget.onSaved(_draft) : null,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < digits.length; i++)
                _DigitBox(
                  digit: digits[i],
                  active: _active == i,
                  onTap: () =>
                      setState(() => _active = _active == i ? null : i),
                ),
            ],
          ),
          if (_active != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final digit in const [
                  '0',
                  '1',
                  '2',
                  '3',
                  '4',
                  '5',
                  '6',
                  '7',
                  '8',
                  '9',
                  '?',
                ])
                  TdChip(
                    label: digit == '?' ? 'Unreadable' : digit,
                    selected:
                        _active! < digits.length && digits[_active!] == digit,
                    onTap: () => _setDigit(_active!, digit),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DigitBox extends StatelessWidget {
  final String digit;
  final bool active;
  final VoidCallback onTap;

  const _DigitBox({
    required this.digit,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final unread = digit == '?';
    return Material(
      color: unread ? AppColors.amberCta : AppColors.surfaceAlt,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.pill),
        onTap: onTap,
        child: Container(
          width: 34,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: active
                  ? AppColors.emerald
                  : unread
                      ? AppColors.amberCtaDeep
                      : AppColors.hairline,
              width: active ? 1.6 : 1,
            ),
          ),
          child: Text(
            digit,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: unread ? AppColors.amberInk : AppColors.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// The pushed per-sheet review: one sheet, the class queue it sits in, and a
/// bottom action that walks to the next unclear sheet (or finishes).
Future<OmReviewOutcome?> reviewOmrSheet(
  BuildContext context,
  OmScanResult initial, {
  String title = 'Review OMR sheet',
  String? subtitle,

  /// 1-based position in the queue of unclear sheets, and the queue size.
  /// Zero hides the amber counter and leaves a single Done button.
  int unclearIndex = 0,
  int unclearTotal = 0,
}) =>
    Navigator.push<OmReviewOutcome>(
      context,
      MaterialPageRoute(
        builder: (_) => _ReviewScreen(
          initial: initial,
          title: title,
          subtitle: subtitle,
          unclearIndex: unclearIndex,
          unclearTotal: unclearTotal,
        ),
      ),
    );

class _ReviewScreen extends StatefulWidget {
  final OmScanResult initial;
  final String title;
  final String? subtitle;
  final int unclearIndex;
  final int unclearTotal;

  const _ReviewScreen({
    required this.initial,
    required this.title,
    required this.subtitle,
    required this.unclearIndex,
    required this.unclearTotal,
  });

  @override
  State<_ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<_ReviewScreen> {
  late OmScanResult result = widget.initial;
  late final int _openAtStart = _openItems(widget.initial);

  /// Everything still waiting on the teacher: unclear questions that have not
  /// been corrected, plus any identity panel still holding a `?`.
  int _openItems(OmScanResult r) {
    var open = 0;
    for (var i = 0; i < r.total; i++) {
      if (omQuestionUnclear(r, i) && !r.correctedIndices.contains(i)) open++;
    }
    if (r.roll.contains('?')) open++;
    if (r.registration.contains('?')) open++;
    return open;
  }

  double get _progress {
    if (_openAtStart == 0) return 1;
    final done = 1 - _openItems(result) / _openAtStart;
    return done.clamp(0.0, 1.0).toDouble();
  }

  bool get _hasNext => widget.unclearTotal > widget.unclearIndex;

  void _finish(OmReviewAction action) => Navigator.pop(
        context,
        OmReviewOutcome(result, action),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              TdTopBar(
                title: widget.title,
                subtitle: widget.subtitle,
                onBack: () => Navigator.pop(context),
                actions: [
                  if (widget.unclearTotal > 0)
                    TdInlinePill(
                      '${widget.unclearIndex} of ${widget.unclearTotal} unclear',
                      tone: TdTone.amber,
                      icon: PhosphorIconsRegular.warning,
                    ),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    AppSpacing.sm,
                    AppSpacing.gutter,
                    AppSpacing.xl,
                  ),
                  children: [
                    _gradingCard(),
                    const SizedBox(height: AppSpacing.lg),
                    OmrAnswerReview(
                      compact: true,
                      result: result,
                      onChanged: (r) => setState(() => result = r),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.hairline)),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            10,
            AppSpacing.gutter,
            12,
          ),
          child: SafeArea(
            top: false,
            child: TdPrimaryButton(
              label: _hasNext ? 'Next Unclear' : 'Done',
              trailingIcon: _hasNext
                  ? PhosphorIconsRegular.caretRight
                  : PhosphorIconsRegular.check,
              onPressed: () => _finish(
                _hasNext ? OmReviewAction.next : OmReviewAction.done,
              ),
            ),
          ),
        ),
      );

  Widget _gradingCard() {
    final pct = (_progress * 100).round();
    return TdCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Review Grading',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const Spacer(),
              TdInlinePill(
                '$pct%',
                tone: pct == 100 ? TdTone.emerald : TdTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            child: LinearProgressIndicator(
              value: _progress,
              minHeight: 6,
              backgroundColor: AppColors.progressTrack,
              color: AppColors.emerald,
            ),
          ),
          if (result.rectifiedJpeg != null) ...[
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: AppColors.mint,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.emerald, width: 1.4),
              ),
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                height: 230,
                width: double.infinity,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Image.memory(
                      result.rectifiedJpeg!,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          const Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _LegendDot('Correct', AppColors.emerald),
              _LegendDot('Wrong', AppColors.danger),
              _LegendDot('Review', AppColors.amberCtaDeep),
              _LegendDot('Roll', AppColors.text),
              _LegendDot('Set', AppColors.muted),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final String label;
  final Color color;

  const _LegendDot(this.label, this.color);

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(fontSize: 10.8, color: AppColors.muted),
          ),
        ],
      );
}
