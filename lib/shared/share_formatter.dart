import '../models/tadabbur_note.dart';
import 'quran_contract.dart';

/// Removes invisible Thai text-protection joiners (`\u2060`, `\u200B`) before
/// copying text to the clipboard or calculating visible character counts.
String stripInvisibleShareChars(String text) {
  if (text.isEmpty) return '';
  return text.replaceAll(RegExp(r'[\u2060\u200B]'), '');
}

/// Removes inline `[1]`, `[2]`, ... footnote markers from translation text.
String stripFootnoteMarkers(String text) {
  if (text.isEmpty) return '';
  return text
      .replaceAll(RegExp(r'\s*\[\d+\]'), '')
      .replaceAll(RegExp(r' {2,}'), ' ')
      .trim();
}

/// Cleans HTML tags, invisible protection characters, and loading placeholders
/// from translation text for share cards and clipboard copy.
String cleanShareTranslationText(
  String raw, {
  bool keepFootnoteMarkers = false,
}) {
  final stripped = stripInvisibleShareChars(raw).trim();
  if (stripped.isEmpty || stripped == 'Loading translation...') return '';

  var cleaned = stripped
      .replaceAll('\r\n', '\n')
      .replaceAllMapped(
        RegExp(
          r'''<sup(?:\s+[^>]*)?>\s*(\d+)\s*<\/sup>''',
          caseSensitive: false,
        ),
        (m) => keepFootnoteMarkers ? '[${m.group(1)}]' : '',
      )
      .replaceAll(RegExp(r'''<br\s*/?>''', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r' *\n *'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  if (!keepFootnoteMarkers) {
    cleaned = stripFootnoteMarkers(cleaned);
  }
  if (cleaned == 'Loading translation...') return '';
  return cleaned;
}

String formatVerseShareText(
  SharePayload payload,
  String option, {
  String language = 'th',
  String? shortTafsir,
  String? shortTafsirLabel,
}) {
  final isThai = language == 'th';
  final lines = <String>[
    '${stripInvisibleShareChars(payload.surahName).trim()} (${payload.surahId}:${payload.verseId})',
    '',
  ];
  final includeArabic =
      option == 'arabic_and_translation' ||
      option == 'arabic_translation_with_quick_note';
  final includeQuickNote =
      option == 'translation_with_quick_note' ||
      option == 'arabic_translation_with_quick_note';

  final arabic = stripInvisibleShareChars(payload.arabic ?? '').trim();
  if (includeArabic && arabic.isNotEmpty) {
    lines
      ..add(arabic)
      ..add('');
  }

  final translation = cleanShareTranslationText(
    payload.translation,
    keepFootnoteMarkers: false,
  );
  if (translation.isNotEmpty) {
    lines.add(translation);
  }

  final tafsir = stripInvisibleShareChars(shortTafsir ?? '').trim();
  if (tafsir.isNotEmpty) {
    final label = (shortTafsirLabel ?? '').trim();
    lines
      ..add('')
      ..add(
        label.isNotEmpty
            ? '📖 ${isThai ? 'ตัฟซีรสั้น' : 'Short Tafsir'} ($label): $tafsir'
            : '📖 ${isThai ? 'ตัฟซีรสั้น' : 'Short Tafsir'}: $tafsir',
      );
  }

  final quickNote = stripInvisibleShareChars(payload.quickNote ?? '').trim();
  if (includeQuickNote && quickNote.isNotEmpty) {
    lines
      ..add('')
      ..add(isThai ? 'บันทึกของฉัน:' : 'My note:')
      ..add(quickNote);
  }

  lines
    ..add('')
    ..add('${isThai ? 'อ่านต่อ' : 'Read'}: ${payload.url}');

  return lines.join('\n');
}

/// Resolves the UI display author name for a [TadabburNote] feed/preview card.
String resolveTadabburDisplayAuthor(
  TadabburNote note, {
  bool isThai = true,
}) {
  if (note.isQuranReflect) {
    final raw = (note.userEmail ?? '').trim();
    return raw.isNotEmpty ? raw : 'QuranReflect';
  }
  if (note.isAnonymous) {
    return isThai ? 'ผู้อ่านอัลกุรอาน' : 'Quran Reader';
  }
  final raw = (note.userEmail ?? '').trim();
  if (raw.isEmpty) {
    return isThai ? 'ผู้อ่านอัลกุรอาน' : 'Quran Reader';
  }
  return raw.contains('@') ? raw.split('@').first : raw;
}

/// Resolves the canonical attribution label rendered on Share Cards and Copy Text.
///
/// - QuranReflect notes: `<Author> · QuranReflect` (or `QuranReflect` if blank).
/// - Internal Supabase private/community notes: localized `ผู้อ่านอัลกุรอาน` / `Quran Reader`.
String resolveShareReflectionAuthor({
  String? reflectionAuthor,
  bool isQuranReflect = false,
  bool isThai = true,
}) {
  final raw = stripInvisibleShareChars(reflectionAuthor ?? '').trim();
  final detectedQr =
      isQuranReflect || raw.toLowerCase().contains('quranreflect');
  if (detectedQr) {
    final cleaned = raw
        .replaceAll(
          RegExp(r'\s*[·•\-]\s*quranreflect\s*$', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'^quranreflect$', caseSensitive: false), '')
        .trim();
    if (cleaned.isNotEmpty) {
      return '$cleaned · QuranReflect';
    }
    return 'QuranReflect';
  }
  return isThai ? 'ผู้อ่านอัลกุรอาน' : 'Quran Reader';
}

/// Builds the canonical share URL for a Tadabbur note (including `&note=<id>`
/// when sharing a public note).
String buildTadabburShareUrl({
  required String surahId,
  required String verseId,
  bool isPublic = true,
  String? noteId,
}) {
  if (!isPublic) {
    return 'https://quran-th.com/surah/$surahId#v-$verseId';
  }
  final cleanId = (noteId ?? '').trim();
  final base =
      'https://quran-th.com/tadabbur/community?surah=$surahId&ayah=$verseId';
  if (cleanId.isNotEmpty) {
    return '$base&note=${Uri.encodeQueryComponent(cleanId)}';
  }
  return base;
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
