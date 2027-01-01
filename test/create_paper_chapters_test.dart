import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Chapters step is guarded in the screen itself (the selection lives in
/// the shared CreatePaperController, which needs the question bank), so these
/// assertions pin the guard's wiring rather than pumping the wizard.
void main() {
  final source =
      File('lib/screens/create_paper_screen.dart').readAsStringSync();

  test('the Chapters step offers an explicit All chapters toggle', () {
    expect(source.contains("label: 'All chapters'"), isTrue);
    expect(source.contains('void _toggleAllChapters()'), isTrue);
    expect(source.contains('bool get _allChaptersChosen'), isTrue);
  });

  test('Continue is disabled until a chapter or All chapters is chosen', () {
    expect(source.contains('bool get _continueAllowed'), isTrue);
    // The guard is wired into the button, not only into next().
    expect(source.contains('!_continueAllowed'), isTrue);
    expect(
      source.contains('Choose at least one chapter, or tap All chapters.'),
      isTrue,
    );
  });

  test('chapter titles ask for the Bengali family at a medium weight', () {
    // A synthetic bold fallback is what made ১ look wrong beside ২ ৩ ৪.
    expect(source.contains('static const TextStyle _chapterStyle'), isTrue);
    expect(source.contains('fontFamily: AppTypography.uiFont'), isTrue);
    expect(source.contains('fontWeight: FontWeight.w500'), isTrue);
    expect(source.contains('title: Text(ch, style: _chapterStyle)'), isTrue);
  });

  test('the whole-bank shortcut is now a deliberate choice', () {
    // The old copy told teachers to leave everything unchecked; the step now
    // requires a decision either way.
    expect(source.contains('Leave all unchecked'), isFalse);
  });
}
