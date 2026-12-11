const String umarThaiAssetCdnOrigin =
    'https://thai-quran-assets.doxman13.workers.dev';

const String umarThaiReciterNameTh = 'คุณอุมัร อภิชาต สุจิตวรรณศรี';
const String umarThaiReciterNameEn = 'Umar Aphichat Sujitwansri';
const String umarThaiGroupLabel = 'เพจ ด้วยรักทีวี';
const String umarThaiGroupLabelEn = 'DuayRak TV Page';

/// 3 final-verse clips omitted from the published Umar Thai audio bundle
/// because the source @AlhamdTV YouTube uploads truncated before finishing
/// those closing ayahs (silence / mid-word cut-off). Players skip Thai cleanly.
const Set<String> unavailableUmarThaiVerses = {'67:30', '69:52', '70:44'};

/// Returns the R2 CDN URL for Umar Sujitwansri's Thai-only verse narration
/// (`{SSS}{AAA}.mp3`), or `null` if [surah]/[ayah] is invalid or in
/// [unavailableUmarThaiVerses].
String? getUmarThaiVerseAudioUrl(int surah, int ayah) {
  if (surah < 1 || surah > 114 || ayah < 1) return null;
  if (unavailableUmarThaiVerses.contains('$surah:$ayah')) {
    return null;
  }
  final sPad = surah.toString().padLeft(3, '0');
  final aPad = ayah.toString().padLeft(3, '0');
  return '$umarThaiAssetCdnOrigin/audio/thai/umar/$sPad$aPad.mp3';
}

/// Convenience helper for `surah:ayah` verse keys (e.g. `'1:2'`).
String? getUmarThaiVerseAudioUrlForKey(String verseKey) {
  final parts = verseKey.trim().split(':');
  if (parts.length != 2) return null;
  final surah = int.tryParse(parts[0]);
  final ayah = int.tryParse(parts[1]);
  if (surah == null || ayah == null) return null;
  return getUmarThaiVerseAudioUrl(surah, ayah);
}

/// Returns the R2 CDN URL for Umar Sujitwansri's surah introduction clip
/// (`intro/{SSS}.mp3`), or `null` if [surah] is outside `1..114`.
String? getUmarThaiIntroAudioUrl(int surah) {
  if (surah < 1 || surah > 114) return null;
  final sPad = surah.toString().padLeft(3, '0');
  return '$umarThaiAssetCdnOrigin/audio/thai/umar/intro/$sPad.mp3';
}
