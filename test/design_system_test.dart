import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/theme/design_tokens.dart';

/// Guards for the calm classroom design system.
///
/// These are deliberately cheap source/const checks: they cannot prove a
/// screen looks right, but they stop the two things that quietly ruin a
/// palette — a token drifting back to grey, and a Material icon slipping into
/// the tab bar.
void main() {
  group('palette', () {
    test('the page is warm paper, the cards are white', () {
      expect(AppColors.canvas, const Color(0xFFF6F5F1));
      expect(AppColors.scaffold, AppColors.canvas);
      expect(AppColors.surface, const Color(0xFFFFFFFF));
      expect(AppColors.hairline, const Color(0xFFE5E4DF));
      // Cards read as white paper on a warm page, not the other way round.
      expect(
        AppColors.surface.computeLuminance(),
        greaterThan(AppColors.canvas.computeLuminance()),
      );
    });

    test('emerald, mint and amber are the three accent families', () {
      expect(AppColors.emerald, const Color(0xFF0D4F35));
      expect(AppColors.primary, AppColors.emerald);
      expect(AppColors.mint, const Color(0xFFEAF4EF));
      expect(AppColors.amberFill, const Color(0xFFFEF3C7));
      expect(AppColors.amberCta, const Color(0xFFFCD34D));
      expect(AppColors.amberCtaDeep, const Color(0xFFF59E0B));
      expect(AppColors.amberInk, const Color(0xFF92400E));
    });

    test('text is near-black on warm white', () {
      expect(AppColors.text, const Color(0xFF171717));
      expect(AppColors.muted, const Color(0xFF6B7280));
      expect(AppColors.text.computeLuminance(), lessThan(0.05));
      expect(AppColors.muted.computeLuminance(), lessThan(0.3));
    });

    test('the printed OMR template keeps its scanner pink', () {
      // The scanner tells template ink from a student's pen by this hue. It is
      // not part of the calm palette and must never be repainted.
      expect(AppColors.omrTemplateInk, const Color(0xFFEB3897));
      expect(AppColors.omrTemplateSoft, const Color(0xFFFCDEEE));
    });
  });

  group('screens', () {
    String source(String path) => File(path).readAsStringSync();

    test('the Blank OMR Sheet screen has one toggle, off by default', () {
      final blank = source('lib/screens/blank_omr_sheet_screen.dart');
      expect(blank.contains('Include QR Code'), isTrue);
      expect(blank.contains('bool _includeQr = false;'), isTrue);
      // The mockup's high-contrast control is not part of the shipped screen.
      expect(blank.toLowerCase().contains('high-contrast'), isFalse);
      expect(blank.contains('High contrast'), isFalse);
    });

    test('Settings keeps Offline Mode and Language, and no glass controls', () {
      final settings = source('lib/screens/settings_screen.dart');
      expect(settings.contains('Offline Mode'), isTrue);
      expect(settings.contains("'English'"), isTrue);
      expect(settings.contains("'Bangla'"), isTrue);
      expect(settings.contains('Glass effect'), isFalse);
      expect(settings.contains('Intensity'), isFalse);
      expect(settings.contains('Slider('), isFalse);
    });

    test('Plan & Billing prices come from the live plan rows', () {
      final subscription = source('lib/screens/subscription_screen.dart');
      expect(subscription.contains('_payments.plans()'), isTrue);
      expect(subscription.contains('RupantorPlan.fallbackPlans'), isTrue);
      // No mockup price may be typed into the screen.
      expect(subscription.contains('1,200'), isFalse);
      expect(subscription.contains('2,200'), isFalse);
      expect(subscription.contains('500 / mo'), isFalse);
    });

    test('the four tab labels live in exactly one place', () {
      final kit = source('lib/widgets/td_ui.dart');
      final labels = <String>['Home', 'Papers', 'Results', 'More'];
      for (final label in labels) {
        expect(kit.contains("'$label'"), isTrue);
      }
      // A tab screen must not paint its own bar with different words.
      for (final path in const [
        'lib/screens/teacher_home_screen.dart',
        'lib/screens/papers_library_screen.dart',
        'lib/screens/results_tab_screen.dart',
        'lib/screens/more_screen.dart',
      ]) {
        expect(source(path).contains('BottomNavigationBar'), isFalse);
      }
    });

    test('the sheet review is the mock, not a Material form', () {
      final review = source('lib/widgets/omr_answer_review.dart');
      // Header, grading card, amber digit fixer, queue-aware bottom action.
      expect(review.contains('TdTopBar('), isTrue);
      expect(review.contains('appBar: AppBar('), isFalse);
      expect(review.contains('Review Grading'), isTrue);
      expect(review.contains("'Next Unclear'"), isTrue);
      expect(review.contains('filled: true'), isTrue);
      // The one emerald action per card is the Save, never a Material Filled.
      expect(review.contains('FilledButton('), isFalse);
    });

    test('home no longer duplicates the workspace tiles', () {
      final home = source('lib/screens/teacher_home_screen.dart');
      expect(home.contains('BUY PLANS'), isFalse);
      expect(home.contains('Quick Actions'), isTrue);
      expect(home.contains('See all'), isTrue);
    });
  });
}
