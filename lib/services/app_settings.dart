import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Global app settings, persisted across launches.
///
///  • [omrPrefillCodes] — whether generated OMR sheets print the set &
///    subject code pre-filled (and whether scan results use the codes
///    read from the sheet) (default ON).
///  • [defaultPaperName] — default title for generated question papers and
///    OMR tests (empty = the built-in defaults).
class AppSettings {
  AppSettings._();

  static const _kPrefill = 'omr_prefill_codes';
  static const _kName = 'default_paper_name';
  static const _kReduceMotion = 'reduce_motion';
  static const _kGlass = 'glass_effect';
  static const _kGlassIntensity = 'glass_intensity';
  static const _kOfflineMode = 'offline_mode';
  static const _kSheetLanguage = 'sheet_language';
  static final ValueNotifier<bool> reduceMotion = ValueNotifier(false);

  /// Work offline: the app stops reaching for the network in the background
  /// (update check, promotion feed, question-bank sync) and everything the
  /// teacher needs on this device keeps working.
  static final ValueNotifier<bool> offlineMode = ValueNotifier<bool>(false);

  /// Language printed on an OMR sheet — 'bn' (default) or 'en'.
  static final ValueNotifier<String> sheetLanguage =
      ValueNotifier<String>('bn');

  /// Glossy glass look on cards and panels, plus its strength (0.0–1.0).
  static final ValueNotifier<bool> glassEffect = ValueNotifier<bool>(true);
  static final ValueNotifier<double> glassIntensity =
      ValueNotifier<double>(0.5);

  /// Live notifier so the Settings switch repaints instantly.
  static final ValueNotifier<bool> omrPrefillCodes = ValueNotifier<bool>(true);

  /// Live notifier for the default name field.
  static final ValueNotifier<String> defaultPaperName = ValueNotifier<String>(
    '',
  );

  static bool get omrPrefill => omrPrefillCodes.value;
  static String get defaultName => defaultPaperName.value;

  /// Must be awaited before screens read the values (called in main).
  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      omrPrefillCodes.value = p.getBool(_kPrefill) ?? true;
      reduceMotion.value = p.getBool(_kReduceMotion) ?? false;
      glassEffect.value = p.getBool(_kGlass) ?? true;
      glassIntensity.value =
          (p.getDouble(_kGlassIntensity) ?? 0.5).clamp(0.0, 1.0).toDouble();
      defaultPaperName.value = (p.getString(_kName) ?? '').trim();
      offlineMode.value = p.getBool(_kOfflineMode) ?? false;
      sheetLanguage.value =
          (p.getString(_kSheetLanguage) ?? 'bn') == 'en' ? 'en' : 'bn';
    } catch (_) {
      // Preferences unavailable — keep the defaults.
    }
  }

  static Future<void> setGlassEffect(bool on) async {
    glassEffect.value = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kGlass, on);
    } catch (_) {}
  }

  static Future<void> setGlassIntensity(double value) async {
    final v = value.clamp(0.0, 1.0).toDouble();
    glassIntensity.value = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(_kGlassIntensity, v);
    } catch (_) {}
  }

  static Future<void> setOfflineMode(bool on) async {
    offlineMode.value = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kOfflineMode, on);
    } catch (_) {}
  }

  /// `'bn'` or `'en'` — the language printed on the OMR sheet.
  static Future<void> setSheetLanguage(String code) async {
    final value = code == 'en' ? 'en' : 'bn';
    sheetLanguage.value = value;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kSheetLanguage, value);
    } catch (_) {}
  }

  static Future<void> setReduceMotion(bool on) async {
    reduceMotion.value = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kReduceMotion, on);
    } catch (_) {}
  }

  static Future<void> setOmriPrefill(bool on) async {
    omrPrefillCodes.value = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_kPrefill, on);
    } catch (_) {}
  }

  static Future<void> setDefaultPaperName(String name) async {
    final t = name.trim();
    defaultPaperName.value = t;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kName, t);
    } catch (_) {}
  }
}
