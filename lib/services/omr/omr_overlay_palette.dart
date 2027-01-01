import 'dart:ui' show Color;

/// The colours the graded-sheet overlay paints its markers with.
///
/// One source of truth on purpose: the marker painter (the OMR scanner
/// screen) and every legend that explains it draw the same six hues, so a
/// key can never drift from the dots it describes. The verdict hues are the
/// app's status colours; the two accents mark the reads that are *not*
/// graded — indigo for the identity panels (roll / registration / subject)
/// and teal for the set code — so a tutor can tell at a glance which part of
/// the sheet a marker belongs to.
abstract final class OmrOverlayColors {
  /// A question whose marked option is in the answer key.
  static const Color correct = Color(0xFF12A150);

  /// A question answered wrong, or double-marked.
  static const Color wrong = Color(0xFFE5484D);

  /// A reading the scanner could not call — a teacher should check it.
  static const Color review = Color(0xFFE08700);

  /// A blank question.
  static const Color blank = Color(0xFF8A93A6);

  /// Roll / registration / subject digits.
  static const Color identity = Color(0xFF3157D5);

  /// The set code (ক / খ / গ / ঘ).
  static const Color set = Color(0xFF0E9488);
}
