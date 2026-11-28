import 'quran_contract.dart';

String formatVerseShareText(
  SharePayload payload,
  String option, {
  String language = 'th',
}) {
  final lines = <String>[
    '${payload.surahName} ${payload.surahId}:${payload.verseId}',
    '',
  ];
  final includeArabic =
      option == 'arabic_and_translation' ||
      option == 'arabic_translation_with_quick_note';
  final includeQuickNote =
      option == 'translation_with_quick_note' ||
      option == 'arabic_translation_with_quick_note';

  final arabic = payload.arabic?.trim();
  if (includeArabic && arabic != null && arabic.isNotEmpty) {
    lines
      ..add(arabic)
      ..add('');
  }

  lines.add(payload.translation.trim());

  final quickNote = payload.quickNote?.trim();
  if (includeQuickNote && quickNote != null && quickNote.isNotEmpty) {
    lines
      ..add('')
      ..add(language == 'th' ? 'บันทึกของฉัน:' : 'My note:')
      ..add(quickNote);
  }

  lines
    ..add('')
    ..add(language == 'th' ? 'อ่านต่อ:' : 'Read:')
    ..add(payload.url);

  return lines.join('\n');
}

/// Companion text attached alongside a shared verse or Tadabbur card image.
String formatImageShareCaption(String surahId, String verseId, String url) =>
    '$surahId:$verseId\n$url';

/// Returns the verse-local footnote number (`1, 2, ...`) matching inline
/// translation markers, never the source-book `origId`.
int getShareFootnoteNumber(int id, int index) => id > 0 ? id : index + 1;

/// Formats a single footnote entry for share display/copy using its verse-local
/// footnote number.
String formatShareFootnoteLine({
  required int id,
  required String text,
  required int index,
}) =>
    '[${getShareFootnoteNumber(id, index)}] $text';

/// Resolves the footnote dataset key from an explicit translation ID or label.
String resolveShareFootnoteTranslationKey({
  String? translationId,
  String? translationLabel,
  bool isThai = true,
}) {
  final explicit = translationId?.trim() ?? '';
  if (explicit.isNotEmpty) return explicit;

  final lbl = (translationLabel ?? '').trim().toLowerCase();
  if (lbl.isEmpty) return isThai ? 'thai_v3' : 'en_saheeh';
  if (lbl.contains('hilali') || lbl.contains('khan')) return 'en_hilali_khan';
  if (lbl.contains('bridges')) return 'en_bridges';
  if (lbl.contains('saheeh') || lbl.contains('sahih')) return 'en_saheeh';
  if (lbl.contains('usmani') ||
      lbl.contains('haleem') ||
      lbl.contains('basmeih') ||
      lbl.contains('malay')) {
    return '';
  }
  if (lbl.contains('ไทย') ||
      lbl.contains('thai') ||
      lbl.contains('king fahd') ||
      lbl.contains('สมาคม') ||
      RegExp(r'[\u0E00-\u0E7F]').hasMatch(lbl)) {
    return 'thai_v3';
  }
  return isThai ? 'thai_v3' : 'en_saheeh';
}
