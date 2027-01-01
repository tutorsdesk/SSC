import 'omr_geometry.dart';

/// The question counts the app's printed OMR masters use.
const List<int> omPrinterCounts = <int>[20, 25, 30, 50, 100];

/// How many question columns a sheet of [total] questions prints.
///
/// Read straight from [OMrGeometry] so the hint below can never disagree with
/// the grid the scanner actually samples: 25 → one column, 30/50 → two,
/// 100 → four.
int omrColumnsFor(int total) {
  final safe = total.clamp(1, 100).toInt();
  return OMrGeometry(safe).questionColumns;
}

/// The count to offer as a rescan when the read does not match the chosen
/// layout, or null when nothing looks wrong.
///
/// A 25-question sheet prints as a single column; a 30-question master prints
/// as two. Scanning the two-column sheet as 25 samples the wrong row pitch, so
/// most questions come back blank instead of raising an error — the teacher
/// sees a near-zero scorecard rather than a failure. When most of the paper
/// reads blank or unclear on a one-column count, suggest the next two-column
/// master instead; a multi-column count is left alone.
int? omrLayoutSuggestion({
  required int total,
  required int blank,
  required int unclear,
}) {
  if (total <= 0) return null;
  if (omrColumnsFor(total) != 1) return null;
  final weak = blank + unclear;
  if (weak * 10 < total * 3) return null;
  for (final candidate in const <int>[30, 50, 100]) {
    if (candidate > total) return candidate;
  }
  return null;
}
