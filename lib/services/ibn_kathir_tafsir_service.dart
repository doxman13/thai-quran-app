import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/offline_surah_names.dart';
import 'r2_data_manifest_service.dart';

/// Typed failure thrown when loading Ibn Kathir tafsir from CDN / disk fails.
class IbnKathirLoadException implements Exception {
  final int surahId;
  final String message;
  final int? statusCode;
  final bool isOffline;

  const IbnKathirLoadException({
    required this.surahId,
    required this.message,
    this.statusCode,
    this.isOffline = false,
  });

  @override
  String toString() =>
      'IbnKathirLoadException(surahId: $surahId, statusCode: $statusCode, '
      'isOffline: $isOffline, message: $message)';
}

/// Content block inside an [IbnKathirPassage] (`'h1' | 'h2' | 'ar' | 'p'`).
class IbnKathirBlock {
  final String type;
  final String text;
  final String? blockId;

  const IbnKathirBlock({
    required this.type,
    required this.text,
    this.blockId,
  });

  factory IbnKathirBlock.fromJson(Map<String, dynamic> json) {
    final rawBid = json['block_id']?.toString().trim();
    return IbnKathirBlock(
      type: json['type']?.toString() ?? 'p',
      text: json['text']?.toString() ?? '',
      blockId: (rawBid != null && rawBid.isNotEmpty) ? rawBid : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': type,
        'text': text,
        if (blockId != null) 'block_id': blockId,
      };
}

/// A single commentary passage (may span one or multiple consecutive ayahs).
class IbnKathirPassage {
  final int id;
  final String? rawPassageKey;
  final String verseRange;
  final List<String> verses;
  final int estMinutes;
  final List<IbnKathirBlock> blocks;

  const IbnKathirPassage({
    required this.id,
    this.rawPassageKey,
    required this.verseRange,
    required this.verses,
    required this.estMinutes,
    required this.blocks,
  });

  /// Canonical passage key matching Web & R2 (`SSS_AAA_BBB`, e.g. `055_001_013`).
  String passageKeyFor(int surahId) {
    final explicit = rawPassageKey?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final nums = <int>[];
    for (final v in verses) {
      final parts = v.split(':');
      final ayah = int.tryParse(parts.length > 1 ? parts[1] : parts[0]);
      if (ayah != null && ayah > 0) nums.add(ayah);
    }
    var a1 = 1;
    var a2 = 1;
    if (nums.isNotEmpty) {
      nums.sort();
      a1 = nums.first;
      a2 = nums.last;
    } else {
      final m = RegExp(r'(\d+)\s*:\s*(\d+)(?:\s*-\s*(?:\d+\s*:\s*)?(\d+))?')
          .firstMatch(verseRange);
      if (m != null) {
        a1 = int.tryParse(m.group(2) ?? '') ?? 1;
        a2 = int.tryParse(m.group(3) ?? '') ?? a1;
      }
    }
    return '${surahId.toString().padLeft(3, '0')}_'
        '${a1.toString().padLeft(3, '0')}_'
        '${a2.toString().padLeft(3, '0')}';
  }

  int get startAyah {
    if (verses.isNotEmpty) {
      final parts = verses.first.split(':');
      final parsed = int.tryParse(parts.length > 1 ? parts[1] : parts[0]);
      if (parsed != null && parsed > 0) return parsed;
    }
    final m = RegExp(r':(\d+)').firstMatch(verseRange);
    return int.tryParse(m?.group(1) ?? '') ?? 1;
  }

  bool get isMultiVerseRange => verses.length > 1 || verseRange.contains('-');

  int get sectionCount {
    var count = 0;
    for (final b in blocks) {
      if (b.type == 'h2' && b.text.trim().isNotEmpty) count++;
    }
    return count;
  }

  /// First non-empty prose paragraph for calm inline preview cards.
  String get previewTeaser {
    for (final b in blocks) {
      if (b.type == 'p') {
        final trimmed = b.text.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
    }
    return '';
  }

  factory IbnKathirPassage.fromJson(Map<String, dynamic> json) {
    final rawVerses = json['verses'];
    final rawBlocks = json['blocks'];
    final rawKey = json['passage_key']?.toString().trim();
    return IbnKathirPassage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      rawPassageKey: (rawKey != null && rawKey.isNotEmpty) ? rawKey : null,
      verseRange: json['verse_range']?.toString() ?? '',
      verses: rawVerses is List
          ? rawVerses.map((e) => e.toString()).toList(growable: false)
          : const <String>[],
      estMinutes: (json['est_minutes'] as num?)?.toInt() ?? 1,
      blocks: rawBlocks is List
          ? rawBlocks
              .whereType<Map>()
              .map(
                (item) => IbnKathirBlock.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false)
          : const <IbnKathirBlock>[],
    );
  }
}

/// Parsed surah-level Ibn Kathir dataset served from `cdn.quran-th.com`.
class SurahIbnKathirData {
  final int surahId;
  final List<IbnKathirPassage> passages;
  final Map<String, int> ayahToPassage;

  const SurahIbnKathirData({
    required this.surahId,
    required this.passages,
    required this.ayahToPassage,
  });

  const SurahIbnKathirData.empty(this.surahId)
      : passages = const <IbnKathirPassage>[],
        ayahToPassage = const <String, int>{};

  factory SurahIbnKathirData.fromJson(Map<String, dynamic> json) {
    final rawPassages = json['passages'];
    final passages = rawPassages is List
        ? rawPassages
            .whereType<Map>()
            .map(
              (item) => IbnKathirPassage.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(growable: false)
        : const <IbnKathirPassage>[];

    final rawMap = json['ayah_to_passage'];
    final ayahToPassage = <String, int>{};
    if (rawMap is Map) {
      rawMap.forEach((key, value) {
        final pid = (value as num?)?.toInt();
        if (pid != null) {
          ayahToPassage[key.toString()] = pid;
        }
      });
    }

    return SurahIbnKathirData(
      surahId: (json['surah_id'] as num?)?.toInt() ?? 0,
      passages: passages,
      ayahToPassage: ayahToPassage,
    );
  }

  /// Resolves the passage covering [verseId] (accepts `'1'`, `'1:1'`, etc.).
  IbnKathirPassage? resolvePassage(int surahId, String? verseId) {
    if (verseId == null || verseId.trim().isEmpty) return null;
    final clean = verseId.trim();
    final fullKey = clean.contains(':') ? clean : '$surahId:$clean';
    final pid = ayahToPassage[fullKey] ?? ayahToPassage[clean];
    if (pid == null) return null;
    for (final passage in passages) {
      if (passage.id == pid) return passage;
    }
    return null;
  }
}

/// Split result for leading Thai Quran translation paired with an Arabic block.
class IbnKathirTranslationSplit {
  final String transText;
  final String? ayahRef;
  final String rest;

  const IbnKathirTranslationSplit({
    required this.transText,
    this.ayahRef,
    required this.rest,
  });
}

final RegExp _ikAyahRefPrefixRe =
    RegExp(r'^\s*(\(?\d{1,3}:\d{1,3}(?:[-–,]\d{1,3})*\)?)');
final RegExp _ikLeadQuoteParenRe = RegExp('^([“"\'‘]+)\\(');
final RegExp _ikNextGroupRe = RegExp(r'^\s*(?:[-–—]\s*)?\(');
final RegExp _ikTrailQuoteRe = RegExp('^\\s*([”"\'’]+)');
final RegExp _ikArPunctSplitRe = RegExp(r'([،؛؟])');
final RegExp _ikEnBasmalahRe =
    RegExp(r'^In the Name of Allah\b', caseSensitive: false);
final RegExp _ikThOpeningHeadingRe = RegExp(r'^(?:ซึ่ง)?(?:ถูก)?ประทานลงมา');
final RegExp _ikEnOpeningHeadingRe =
    RegExp(r'^(?:which\s+was\s+)?revealed\b', caseSensitive: false);

/// Prepends the localized Surah name on opening revelation headings
/// (`blockIdx == 0`, `h1`/`h2`) when the source heading begins directly with a
/// revelation clause (`ประทานลงมา...` / `Revealed in...`).
String formatIbnKathirHeading(
  String text, {
  required int surahId,
  required String lang,
  int blockIdx = 0,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty || blockIdx != 0) return trimmed;

  final normalizedLang = lang == 'en' ? 'en' : 'th';
  final key = surahId.toString();

  if (normalizedLang == 'th') {
    if (_ikThOpeningHeadingRe.hasMatch(trimmed) &&
        !trimmed.startsWith('ซูเราะฮฺ')) {
      final rawName = offlineSurahNamesTh[key]?.trim() ?? '';
      final shortName = rawName.isEmpty
          ? ''
          : rawName.split(RegExp(r'[\s(]+')).first.trim();
      if (shortName.isNotEmpty) {
        return 'ซูเราะฮฺ$shortName $trimmed';
      }
    }
    return trimmed;
  }

  if (_ikEnOpeningHeadingRe.hasMatch(trimmed) &&
      !trimmed.toLowerCase().startsWith('surah ')) {
    final enName = offlineSurahNamesEn[key]?.trim() ?? '';
    if (enName.isNotEmpty) {
      return 'Surah $enName — $trimmed';
    }
  }
  return trimmed;
}

/// Splits a paragraph following an Arabic quote into its leading Thai/English
/// translation (optionally with an ayah reference badge) and trailing prose.
///
/// Exact parity with the web v2 parser:
/// - Matches `ด้วยพระนามของอัลลอฮฺ...` or `In the Name of Allah...` -> full translation
/// - Supports optional leading quote `[“"'‘]+` before `(`
/// - Loops consecutive balanced `(...)` groups separated by optional
///   whitespace / `[-–—]`, stopping before an ayah ref
/// - Treats unclosed `(` as a multi-paragraph quote (full paragraph)
/// - Normalizes bare or parenthesized ayah refs (`3:92`, `(83:14)`,
///   `15:14-15`, `3:124,125`) to `(...)`
IbnKathirTranslationSplit? splitIbnKathirLeadingTranslation(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;

  var scanPos = 0;
  if (trimmed.startsWith('(')) {
    scanPos = 0;
  } else {
    final leadQuote = _ikLeadQuoteParenRe.firstMatch(trimmed);
    if (leadQuote != null) {
      scanPos = leadQuote.group(1)!.length;
    } else if (trimmed.startsWith('ด้วยพระนามของอัลลอฮฺ') ||
        _ikEnBasmalahRe.hasMatch(trimmed)) {
      return IbnKathirTranslationSplit(transText: trimmed, rest: '');
    } else {
      return null;
    }
  }

  var endIdx = -1;
  while (scanPos < trimmed.length && trimmed[scanPos] == '(') {
    var depth = 0;
    var groupEnd = -1;
    for (var i = scanPos; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (ch == '(') {
        depth++;
      } else if (ch == ')') {
        depth--;
        if (depth == 0) {
          groupEnd = i;
          break;
        }
      }
    }
    if (groupEnd < 0) {
      return IbnKathirTranslationSplit(transText: trimmed, rest: '');
    }
    endIdx = groupEnd;

    final after = trimmed.substring(endIdx + 1);
    if (_ikAyahRefPrefixRe.hasMatch(after)) break;
    final nextGroup = _ikNextGroupRe.firstMatch(after);
    if (nextGroup == null) break;
    scanPos = endIdx + 1 + nextGroup.group(0)!.length - 1;
  }

  if (endIdx < 0) return null;

  var transText = trimmed.substring(0, endIdx + 1);
  var tail = trimmed.substring(endIdx + 1);

  final quoteBeforeRef = _ikTrailQuoteRe.firstMatch(tail);
  if (quoteBeforeRef != null) {
    transText += quoteBeforeRef.group(1)!;
    tail = tail.substring(quoteBeforeRef.group(0)!.length);
  }

  String? ayahRef;
  final refMatch = _ikAyahRefPrefixRe.firstMatch(tail);
  if (refMatch != null) {
    final rawRef = refMatch.group(1)!;
    ayahRef = rawRef.startsWith('(') ? rawRef : '($rawRef)';
    tail = tail.substring(refMatch.group(0)!.length);
  }

  final quoteAfterRef = _ikTrailQuoteRe.firstMatch(tail);
  if (quoteAfterRef != null) {
    transText =
        '$transText${ayahRef != null ? ' $ayahRef' : ''}${quoteAfterRef.group(1)!}';
    tail = tail.substring(quoteAfterRef.group(0)!.length);
    ayahRef = null;
  }

  return IbnKathirTranslationSplit(
    transText: transText,
    ayahRef: ayahRef,
    rest: tail.trim(),
  );
}

/// Normalizes Uthmanic Arabic glyphs so `UthmanicHafs` (KFGQPC HAFS v0.18) renders
/// all three distinct Medina Mushaf marks cleanly (exact parity with `quran_translation_helper.dart`):
/// - `U+06DF` (Sifr Mustadir rounded zero ۟) -> `U+0652` (KFGQPC rounded zero glyph)
/// - `U+06E0` (Sifr Mustatil upright oval zero ۠, e.g. أَنَا۠) -> preserved intact
/// - `U+06E1` (regular Sukun head-of-khah ۡ) -> preserved intact
String sanitizeUthmanicArabic(String text) {
  if (text.isEmpty) return '';
  return text
      .replaceAll('\u06DF', '\u0652')
      .replaceAll('\u06E3', '\u06DC')
      .replaceAll(RegExp(r'[\u06EB\u25CC\u06DD]'), '')
      .replaceAll('\u0654\u0652', '\u0654\u06E1')
      .replaceAll('\u064B\u06ED', '\u064B')
      .replaceAll('\u064C\u06ED', '\u064C')
      .replaceAll('\u064D\u06E2', '\u064D')
      .replaceAll('\u064C\u06E2', '\u064F\u06E2')
      .replaceAll('\u064B\u06E2', '\u064E\u06E2')
      .replaceAll('\u064D\u06ED', '\u0650\u06ED')
      .replaceAllMapped(RegExp(r'\s*\|\s*([\d٠-٩]+)\s*$'), (m) => ' ${m[1]}');
}

/// Splits Arabic text into [TextSpan]s, routing `،`, `؛`, `؟` to a fallback font
/// family so `UthmanicHafs` never renders missing-glyph black circles.
List<TextSpan> buildUthmanicArabicSpans(String text, TextStyle baseStyle) {
  final clean = sanitizeUthmanicArabic(text);
  if (clean.isEmpty) return const <TextSpan>[];

  final punctStyle = baseStyle.copyWith(
    fontFamily: 'sans-serif',
    fontFamilyFallback: const <String>[
      'Geeza Pro',
      'Noto Naskh Arabic',
      'Amiri',
      'Arial',
    ],
  );

  final spans = <TextSpan>[];
  var cursor = 0;
  for (final match in _ikArPunctSplitRe.allMatches(clean)) {
    if (match.start > cursor) {
      spans.add(
        TextSpan(
          text: clean.substring(cursor, match.start),
          style: baseStyle,
        ),
      );
    }
    spans.add(
      TextSpan(
        text: match.group(1),
        style: punctStyle,
      ),
    );
    cursor = match.end;
  }
  if (cursor < clean.length) {
    spans.add(
      TextSpan(
        text: clean.substring(cursor),
        style: baseStyle,
      ),
    );
  }
  return spans;
}

/// Lazy 3-tier cached loader (memory -> permanent disk -> CDN with retry) and
/// reading preference/progress store for Tafsir Ibn Kathir.
class IbnKathirTafsirService {
  static final IbnKathirTafsirService _instance = IbnKathirTafsirService._();
  factory IbnKathirTafsirService() => _instance;
  static IbnKathirTafsirService get instance => _instance;
  IbnKathirTafsirService._();

  static const String cdnBaseUrl =
      'https://cdn.quran-th.com/data/tafsir/ibn_kathir';
  static const String fontScalePrefKey = 'ibn_kathir_font_scale';
  static const String paperTonePrefKey = 'ibn_kathir_paper_tone';
  static const String _progressPrefPrefix = 'ibn_kathir_progress_';
  static const Duration _requestTimeout = Duration(seconds: 15);
  static const Duration _retryBackoff = Duration(milliseconds: 400);

  final Map<String, SurahIbnKathirData> _cache = {};
  final Map<String, Future<SurahIbnKathirData>> _pending = {};
  final Map<String, double> _progressCache = {};

  static String normalizeLang(String? lang) => lang == 'en' ? 'en' : 'th';

  static String _cacheKey(int surahId, String lang) =>
      '${normalizeLang(lang)}:$surahId';

  static String buildCdnUrl(int surahId, {String lang = 'th'}) {
    final normalized = normalizeLang(lang);
    final relKey = normalized == 'en'
        ? 'data/tafsir/ibn_kathir/en/$surahId.json'
        : 'data/tafsir/ibn_kathir/$surahId.json';
    final baseUrl = normalized == 'en'
        ? '$cdnBaseUrl/en/$surahId.json'
        : '$cdnBaseUrl/$surahId.json';
    final hash = R2DataManifestService.instance.hashForKey(relKey);
    return hash != null ? '$baseUrl?v=$hash' : baseUrl;
  }

  static String _progressKey(int surahId, int passageId, {String lang = 'th'}) {
    final normalized = normalizeLang(lang);
    return normalized == 'en'
        ? '${_progressPrefPrefix}en_${surahId}_$passageId'
        : '$_progressPrefPrefix${surahId}_$passageId';
  }

  SurahIbnKathirData? getCachedSurah(int surahId, {String lang = 'th'}) =>
      _cache[_cacheKey(surahId, lang)];

  double getCachedProgress(
    int surahId,
    int passageId, {
    String lang = 'th',
  }) =>
      _progressCache[_progressKey(surahId, passageId, lang: lang)] ?? 0.0;

  void clearMemoryCache() {
    _cache.clear();
    _pending.clear();
  }

  /// Clears in-memory cached surahs for a single language (`'th'` or `'en'`).
  void clearMemoryCacheForLang(String lang) {
    final prefix = '${normalizeLang(lang)}:';
    _cache.removeWhere((key, _) => key.startsWith(prefix));
    _pending.removeWhere((key, _) => key.startsWith(prefix));
  }

  Future<File?> _diskCacheFile(int surahId, String lang) async {
    if (kIsWeb) return null;
    try {
      final supportDir = await getApplicationSupportDirectory();
      final fileName =
          normalizeLang(lang) == 'en' ? 'en_$surahId.json' : '$surahId.json';
      return File('${supportDir.path}/tafsir/ibn_kathir/$fileName');
    } catch (_) {
      return null;
    }
  }

  Future<SurahIbnKathirData?> _readFromDisk(int surahId, String lang) async {
    final file = await _diskCacheFile(surahId, lang);
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final raw = await file.readAsString(encoding: utf8);
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['passages'] is List) {
        return SurahIbnKathirData.fromJson(decoded);
      }
    } catch (e) {
      debugPrint(
        'IbnKathirTafsirService: corrupt disk cache $lang:$surahId: $e',
      );
    }
    return null;
  }

  Future<void> _writeToDiskAtomic(
    int surahId,
    String lang,
    String rawJson,
  ) async {
    final file = await _diskCacheFile(surahId, lang);
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(rawJson, encoding: utf8, flush: true);
      await tmp.rename(file.path);
    } catch (e) {
      debugPrint(
        'IbnKathirTafsirService: failed disk write $lang:$surahId: $e',
      );
    }
  }

  Future<String> _fetchFromCdnWithRetry(
    int surahId, {
    required String lang,
    http.Client? httpClient,
  }) async {
    final ownsClient = httpClient == null;
    final client = httpClient ?? http.Client();
    final uri = Uri.parse(buildCdnUrl(surahId, lang: lang));

    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final resp = await client
              .get(uri, headers: const {'Accept': 'application/json'})
              .timeout(_requestTimeout);
          if (resp.statusCode == 200) {
            return utf8.decode(resp.bodyBytes);
          }
          final retryable = resp.statusCode == 429 || resp.statusCode >= 500;
          if (retryable && attempt == 0) {
            await Future<void>.delayed(_retryBackoff);
            continue;
          }
          throw IbnKathirLoadException(
            surahId: surahId,
            statusCode: resp.statusCode,
            message: 'HTTP ${resp.statusCode}',
          );
        } on IbnKathirLoadException {
          rethrow;
        } on SocketException catch (e) {
          if (attempt == 0) {
            await Future<void>.delayed(_retryBackoff);
            continue;
          }
          throw IbnKathirLoadException(
            surahId: surahId,
            isOffline: true,
            message: e.message,
          );
        } on TimeoutException catch (e) {
          if (attempt == 0) {
            await Future<void>.delayed(_retryBackoff);
            continue;
          }
          throw IbnKathirLoadException(
            surahId: surahId,
            isOffline: true,
            message: e.message ?? 'Request timed out',
          );
        } on http.ClientException catch (e) {
          if (attempt == 0) {
            await Future<void>.delayed(_retryBackoff);
            continue;
          }
          throw IbnKathirLoadException(
            surahId: surahId,
            isOffline: true,
            message: e.message,
          );
        }
      }
      throw IbnKathirLoadException(
        surahId: surahId,
        message: 'Failed after retry',
      );
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  /// Loads surah [surahId] through memory -> permanent disk -> CDN with 1 retry.
  ///
  /// Throws [IbnKathirLoadException] on failure so callers can display an
  /// offline/retry UI. Failed futures are never permanently cached.
  Future<SurahIbnKathirData> loadSurah(
    int surahId, {
    String lang = 'th',
    http.Client? httpClient,
    bool forceRefresh = false,
  }) {
    if (surahId < 1 || surahId > 114) {
      return Future.value(SurahIbnKathirData.empty(surahId));
    }
    final normalizedLang = normalizeLang(lang);
    final key = _cacheKey(surahId, normalizedLang);

    if (!forceRefresh) {
      final cached = _cache[key];
      if (cached != null) return Future.value(cached);

      final existing = _pending[key];
      if (existing != null) return existing;
    }

    final future = () async {
      if (!forceRefresh) {
        final diskData = await _readFromDisk(surahId, normalizedLang);
        if (diskData != null) {
          _cache[key] = diskData;
          return diskData;
        }
      }

      final rawJson = await _fetchFromCdnWithRetry(
        surahId,
        lang: normalizedLang,
        httpClient: httpClient,
      );
      final dynamic decoded;
      try {
        decoded = jsonDecode(rawJson);
      } on FormatException catch (e) {
        throw IbnKathirLoadException(
          surahId: surahId,
          message: 'Invalid JSON: ${e.message}',
        );
      }
      if (decoded is! Map<String, dynamic> || decoded['passages'] is! List) {
        throw IbnKathirLoadException(
          surahId: surahId,
          message: 'Invalid Ibn Kathir surah payload',
        );
      }

      final data = SurahIbnKathirData.fromJson(decoded);
      _cache[key] = data;
      await _writeToDiskAtomic(surahId, normalizedLang, rawJson);
      return data;
    }();

    _pending[key] = future;
    future.whenComplete(() {
      if (identical(_pending[key], future)) {
        _pending.remove(key);
      }
    }).ignore();
    return future;
  }

  Future<void> saveProgress(
    int surahId,
    int passageId,
    double ratio, {
    String lang = 'th',
  }) async {
    final clamped = ratio.clamp(0.0, 1.0);
    final key = _progressKey(surahId, passageId, lang: lang);
    _progressCache[key] = clamped;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(key, clamped);
    } catch (_) {
      // Ignore storage errors in restricted environments / headless tests.
    }
  }

  Future<double> getProgress(
    int surahId,
    int passageId, {
    String lang = 'th',
  }) async {
    final key = _progressKey(surahId, passageId, lang: lang);
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getDouble(key);
      if (saved != null) {
        final clamped = saved.clamp(0.0, 1.0);
        _progressCache[key] = clamped;
        return clamped;
      }
    } catch (_) {
      // Ignore storage errors cleanly.
    }
    return _progressCache[key] ?? 0.0;
  }

  /// Returns `'sm' | 'md' | 'lg'` (defaults to `'md'`).
  Future<String> getFontScale() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(fontScalePrefKey);
      if (saved == 'sm' || saved == 'md' || saved == 'lg') return saved!;
    } catch (_) {}
    return 'md';
  }

  Future<void> setFontScale(String scale) async {
    if (scale != 'sm' && scale != 'md' && scale != 'lg') return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(fontScalePrefKey, scale);
    } catch (_) {}
  }

  /// Returns `'system' | 'sepia' | 'dark'` (defaults to `'system'`).
  Future<String> getPaperTone() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(paperTonePrefKey);
      if (saved == 'system' || saved == 'sepia' || saved == 'dark') {
        return saved!;
      }
    } catch (_) {}
    return 'system';
  }

  Future<void> setPaperTone(String tone) async {
    if (tone != 'system' && tone != 'sepia' && tone != 'dark') return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(paperTonePrefKey, tone);
    } catch (_) {}
  }
}
