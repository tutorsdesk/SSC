import 'package:flutter/material.dart';

/// Tutor's Desk — the calm classroom palette.
///
/// One warm off-white page, white cards with a hairline rim, emerald for
/// action, amber for anything a teacher has to look at twice. Nothing here
/// glows, blurs or gradients; the quiet surfaces are what make a stack of
/// forty scripts feel manageable.
abstract final class AppColors {
  static const onColor = Colors.white;

  // ── Emerald brand ────────────────────────────────────────────────
  static const emerald = Color(0xFF0D4F35);
  static const emeraldDeep = Color(0xFF093B27);
  static const emeraldMid = Color(0xFF157A52);
  static const mint = Color(0xFFEAF4EF);
  static const mintDeep = Color(0xFFD6E9DF);
  static const mintBorder = Color(0xFFCFE3D8);

  static const primary = emerald;
  static const primaryDark = emeraldDeep;
  static const secondary = emeraldMid;
  static const accent = emeraldMid;
  static const gradientEnd = mintDeep;
  static const light = Color(0xFFE5E4DF);

  // ── Surfaces ─────────────────────────────────────────────────────
  /// The page itself: a warm paper white, never pure white.
  static const scaffold = Color(0xFFF6F5F1);
  static const canvas = scaffold;
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFF1F0EB);
  static const heroSurface = Color(0xFFFFFFFF);
  static const warmSurface = mint;
  static const cyanSurface = mint;
  static const hairline = Color(0xFFE5E4DF);
  static const border = hairline;
  static const shadow = Color(0x0F171717);

  // ── Text ─────────────────────────────────────────────────────────
  static const text = Color(0xFF171717);
  static const muted = Color(0xFF6B7280);
  static const disabled = Color(0xFFA1A1A1);
  static const progressTrack = Color(0xFFECEAE4);
  static const appBar = scaffold;

  // ── OMR ──────────────────────────────────────────────────────────
  static const omr = Color(0xFF171717);
  static const omrSoft = Color(0xFFF1F0EB);

  // The printed template keeps its own drop-out pink: the scanner uses that
  // hue to tell template ink from a student's pen. Never repaint it.
  static const omrTemplateInk = Color(0xFFEB3897);
  static const omrTemplateSoft = Color(0xFFFCDEEE);

  // ── Section accents (kept subtle by design) ──────────────────────
  static const ai = emeraldMid;
  static const writing = Color(0xFF6B7280);
  static const science = Color(0xFF8A8A82);

  // ── Status ───────────────────────────────────────────────────────
  static const success = Color(0xFF15803D);
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFDC2626);

  // ── Amber "look at this" pair ────────────────────────────────────
  static const amberFill = Color(0xFFFEF3C7);
  static const amberBorder = Color(0xFFF2DCA0);
  static const amberCta = Color(0xFFFCD34D);
  static const amberCtaDeep = Color(0xFFF59E0B);
  static const amberInk = Color(0xFF92400E);

  // ── Navigation ───────────────────────────────────────────────────
  static const navBar = Color(0xFFFFFFFF);
  static const navInactive = Color(0xFF6B7280);

  /// The workspace tint is saved on the device. Keep eight entries in this
  /// order so an existing device keeps its saved index.
  static const workspaceBackgrounds = <Color>[
    scaffold,
    scaffold,
    scaffold,
    scaffold,
    scaffold,
    scaffold,
    scaffold,
    scaffold,
  ];
  static const workspaceAccents = <Color>[
    emerald,
    emerald,
    emerald,
    emerald,
    emerald,
    emerald,
    emerald,
    emerald,
  ];
}

abstract final class AppTypography {
  static const uiFont = 'Hind Siliguri';
  static const paperFont = 'Noto Serif Bengali';

  /// Greeting / screen names on the four tabs.
  static const display = TextStyle(
    fontFamily: uiFont,
    fontSize: 26,
    height: 1.18,
    fontWeight: FontWeight.w800,
    letterSpacing: -.2,
    color: AppColors.text,
  );
  static const titleLarge = TextStyle(
    fontFamily: uiFont,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: .1,
    color: AppColors.text,
  );
  static const titleMedium = TextStyle(
    fontFamily: uiFont,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: .1,
    color: AppColors.text,
  );
  /// Card headlines: paper titles, plan names, student names.
  static const cardTitle = TextStyle(
    fontFamily: uiFont,
    fontSize: 15,
    fontWeight: FontWeight.w700,
    height: 1.25,
    color: AppColors.text,
  );
  static const body = TextStyle(
    fontFamily: uiFont,
    fontSize: 13.5,
    height: 1.5,
    color: AppColors.text,
  );
  static const caption = TextStyle(
    fontFamily: uiFont,
    fontSize: 12.2,
    height: 1.45,
    color: AppColors.muted,
  );
  static const captionSmall = TextStyle(
    fontFamily: uiFont,
    fontSize: 11.4,
    height: 1.4,
    color: AppColors.muted,
  );
  static const label = TextStyle(
    fontFamily: uiFont,
    fontSize: 14.5,
    fontWeight: FontWeight.w700,
    color: AppColors.text,
  );
  static const button = TextStyle(
    fontFamily: uiFont,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );
  static const pill = TextStyle(
    fontFamily: uiFont,
    fontSize: 11.6,
    fontWeight: FontWeight.w600,
    height: 1.1,
    color: AppColors.text,
  );
  static const navLabel = TextStyle(
    fontFamily: uiFont,
    fontSize: 11.4,
    fontWeight: FontWeight.w500,
    height: 1.1,
    color: AppColors.navInactive,
  );
  static const appBarTitle = TextStyle(
    fontFamily: uiFont,
    fontSize: 17,
    fontWeight: FontWeight.w700,
    letterSpacing: .1,
    color: AppColors.text,
  );
}

abstract final class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const section = 32.0;

  /// The one gutter every tab uses.
  static const gutter = 18.0;

  static const buttonPadding = EdgeInsets.symmetric(
    horizontal: xl,
    vertical: 15,
  );
  static const inputPadding = EdgeInsets.symmetric(
    horizontal: lg,
    vertical: 14,
  );
}

abstract final class AppRadii {
  static const tooltip = 10.0;
  static const compact = 10.0;
  static const segment = 9.0;
  static const control = 12.0;
  static const action = 14.0;
  static const card = 16.0;
  static const dialog = 20.0;
  static const sheet = 22.0;
  static const pill = 999.0;
}

/// The only two shadows in the product: a whisper under a card, and a slightly
/// stronger one under a floating bar.
abstract final class AppShadows {
  static const card = <BoxShadow>[
    BoxShadow(
      color: AppColors.shadow,
      blurRadius: 3,
      offset: Offset(0, 1),
    ),
  ];
  static const floating = <BoxShadow>[
    BoxShadow(
      color: Color(0x14171717),
      blurRadius: 18,
      offset: Offset(0, 6),
    ),
  ];
}
