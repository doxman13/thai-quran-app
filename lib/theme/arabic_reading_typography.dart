import 'package:flutter/material.dart';

import '../providers/settings_provider.dart';
import '../services/indopak_text_service.dart';
import '../shared/quran_translation_helper.dart';

/// Canonical Arabic script modes across Meaning Mode and Mushaf Mode.
enum ArabicScriptMode { uthmani, tajweed, indopak }

/// Resolves the Meaning Mode Arabic script strictly from [SettingsProvider].
///
/// Meaning Mode must never depend on Mushaf Mode's `displayMushafId` or
/// `v4TajweedEnabled`.
ArabicScriptMode resolveMeaningArabicScript(SettingsProvider settings) {
  return resolveMeaningArabicScriptFromValues(
    arabicFontFamily: settings.arabicFontFamily,
    showTajweedColors: settings.showTajweedColors,
  );
}

/// Pure value-based variant of [resolveMeaningArabicScript].
ArabicScriptMode resolveMeaningArabicScriptFromValues({
  required String arabicFontFamily,
  required bool showTajweedColors,
}) {
  if (arabicFontFamily == 'IndoPak') return ArabicScriptMode.indopak;
  if (showTajweedColors) return ArabicScriptMode.tajweed;
  return ArabicScriptMode.uthmani;
}

/// Resolves the Mushaf Mode Arabic script strictly from the active Mushaf
/// edition ([mushafId] and [v4TajweedEnabled]).
///
/// Mushaf Mode must never leak Meaning Mode's `arabicFontFamily` or
/// `showTajweedColors`.
ArabicScriptMode resolveMushafArabicScript(
  int mushafId, {
  bool v4TajweedEnabled = false,
}) {
  if (mushafId == 6 || mushafId == 3 || mushafId == 7) {
    return ArabicScriptMode.indopak;
  }
  if (mushafId == 21 ||
      mushafId == 11 ||
      (mushafId == 19 && v4TajweedEnabled)) {
    return ArabicScriptMode.tajweed;
  }
  return ArabicScriptMode.uthmani;
}

/// Returns the plain-text font family for [mode] (`IndoPakNastaleeq` or
/// `UthmanicHafs`). Tajweed-colored rendering uses `TajweedText` (`Tajweed`).
String arabicFontFamilyForScript(ArabicScriptMode mode) {
  return mode == ArabicScriptMode.indopak ? 'IndoPakNastaleeq' : 'UthmanicHafs';
}

/// Builds a standardized [TextStyle] for Quranic Arabic text in [mode],
/// applying the calibrated `1.08x` scale and `1.85` height for `IndoPakNastaleeq`.
TextStyle arabicReadingTextStyle(
  ArabicScriptMode mode, {
  required double baseFontSize,
  Color? color,
  double? uthmaniHeight,
  double? indopakHeight,
  double? letterSpacing = 0,
  FontWeight fontWeight = FontWeight.w400,
}) {
  final isIndoPak = mode == ArabicScriptMode.indopak;
  return TextStyle(
    fontFamily: arabicFontFamilyForScript(mode),
    fontWeight: fontWeight,
    fontSize: isIndoPak ? baseFontSize * 1.08 : baseFontSize,
    height: isIndoPak ? (indopakHeight ?? 1.85) : (uthmaniHeight ?? 2.0),
    letterSpacing: letterSpacing,
    color: color,
  );
}

/// Formats an ayah string for [mode], preferring [IndoPakTextService] when
/// [mode] is [ArabicScriptMode.indopak] and loaded, and falling back to
/// sanitized Uthmanic text with an Arabic-Indic verse marker.
String formatArabicVerseForScript({
  required ArabicScriptMode mode,
  required int surahId,
  required int verseId,
  required String uthmaniArabic,
  bool includeVerseNumber = true,
}) {
  final verseStr = verseId.toString();
  if (mode == ArabicScriptMode.indopak) {
    final indoPakText = IndoPakTextService.instance.getVerseText(
      surahId,
      verseId,
    );
    if (indoPakText != null && indoPakText.isNotEmpty) {
      return includeVerseNumber
          ? '${indoPakText.trim()} ${toArabicDigits(verseStr)}'
          : indoPakText.trim();
    }
  }
  return includeVerseNumber
      ? formatArabicAyahText(uthmaniArabic, verseNumber: verseStr)
      : sanitizeUthmanicText(uthmaniArabic);
}
