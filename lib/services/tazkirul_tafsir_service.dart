import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'r2_data_manifest_service.dart';
import 'remote_content_service.dart';

/// Typed failure thrown when loading Tazkirul Quran tafsir from CDN / disk fails.
class TazkirulLoadException implements Exception {
  final int surahId;
  final String lang;
  final String message;
  final int? statusCode;
  final bool isOffline;

  const TazkirulLoadException({
    required this.surahId,
    required this.lang,
    required this.message,
    this.statusCode,
    this.isOffline = false,
  });

  @override
  String toString() =>
      'TazkirulLoadException(surahId: $surahId, lang: $lang, '
      'statusCode: $statusCode, isOffline: $isOffline, message: $message)';
}

enum TafsirSourceId { mukhtasar, tazkirul, ibnKathir }

class TazkirulPassage {
  final int id;
  final String verseRange;
  final List<String> paragraphs;
  final bool hasEditorialNote;

  const TazkirulPassage({
    required this.id,
    required this.verseRange,
    required this.paragraphs,
    required this.hasEditorialNote,
  });

  bool get isMultiVerseRange => verseRange.contains('-');

  factory TazkirulPassage.fromJson(Map<String, dynamic> json) {
    final rawParagraphs = json['paragraphs'];
    return TazkirulPassage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      verseRange: json['verse_range']?.toString() ?? '',
      paragraphs: rawParagraphs is List
          ? rawParagraphs.map((e) => e.toString()).toList(growable: false)
          : const <String>[],
      hasEditorialNote: json['has_editorial_note'] == true,
    );
  }
}

class SurahTazkirulData {
  final int surahId;
  final List<TazkirulPassage> passages;
  final Map<String, int> ayahToPassage;

  const SurahTazkirulData({
    required this.surahId,
    required this.passages,
    required this.ayahToPassage,
  });

  const SurahTazkirulData.empty(this.surahId)
      : passages = const <TazkirulPassage>[],
        ayahToPassage = const <String, int>{};

  factory SurahTazkirulData.fromJson(Map<String, dynamic> json) {
    final rawPassages = json['passages'];
    final passages = rawPassages is List
        ? rawPassages
            .whereType<Map>()
            .map(
              (item) => TazkirulPassage.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(growable: false)
        : const <TazkirulPassage>[];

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

    return SurahTazkirulData(
      surahId: (json['surah_id'] as num?)?.toInt() ?? 0,
      passages: passages,
      ayahToPassage: ayahToPassage,
    );
  }

  TazkirulPassage? resolvePassage(String? verseId) {
    if (verseId == null || verseId.trim().isEmpty) return null;
    final pid = ayahToPassage[verseId.trim()];
    if (pid == null) return null;
    for (final passage in passages) {
      if (passage.id == pid) return passage;
    }
    return null;
  }
}

class TafsirParagraphSegment {
  final String text;
  final bool isEditorialNote;

  const TafsirParagraphSegment({
    required this.text,
    required this.isEditorialNote,
  });
}

final RegExp _editorialNoteSplitRegex = RegExp(
  r'\[(?:หมายเหตุ|Note|Editorial Note):\s*([^\]]+)\]',
  caseSensitive: false,
);

/// Splits a paragraph into plain prose segments and `[หมายเหตุ: ...]` callout boxes.
List<TafsirParagraphSegment> splitEditorialNoteSegments(String paragraph) {
  if (paragraph.isEmpty) return const <TafsirParagraphSegment>[];
  final matches = _editorialNoteSplitRegex.allMatches(paragraph).toList();
  if (matches.isEmpty) {
    return <TafsirParagraphSegment>[
      TafsirParagraphSegment(text: paragraph, isEditorialNote: false),
    ];
  }

  final segments = <TafsirParagraphSegment>[];
  var cursor = 0;
  for (final match in matches) {
    if (match.start > cursor) {
      final before = paragraph.substring(cursor, match.start);
      if (before.isNotEmpty) {
        segments.add(
          TafsirParagraphSegment(text: before, isEditorialNote: false),
        );
      }
    }
    final inner = (match.group(1) ?? '').trim();
    if (inner.isNotEmpty) {
      segments.add(
        TafsirParagraphSegment(text: inner, isEditorialNote: true),
      );
    }
    cursor = match.end;
  }
  if (cursor < paragraph.length) {
    final after = paragraph.substring(cursor);
    if (after.isNotEmpty) {
      segments.add(
        TafsirParagraphSegment(text: after, isEditorialNote: false),
      );
    }
  }
  return segments;
}

/// Manages lazy-loading and persisted selection state for Tazkirul Quran Tafsir.
class TazkirulTafsirService {
  static final TazkirulTafsirService _instance = TazkirulTafsirService._();
  factory TazkirulTafsirService() => _instance;
  TazkirulTafsirService._();

  static const String prefStorageKey = 'thai_quran_tafsir_source';
  static const String cdnBaseUrl =
      'https://cdn.quran-th.com/data/tafsir/tazkirul';
  static const Duration _requestTimeout = Duration(seconds: 15);
  static const Duration _retryBackoff = Duration(milliseconds: 400);

  final ValueNotifier<TafsirSourceId> sourceNotifier =
      ValueNotifier<TafsirSourceId>(TafsirSourceId.mukhtasar);

  final Map<String, SurahTazkirulData> _cache = {};
  final Map<String, Future<SurahTazkirulData>> _pending = {};
  bool _prefLoaded = false;

  static String normalizeLang(String? lang) => lang == 'en' ? 'en' : 'th';

  static String _cacheKey(int surahId, String lang) =>
      '${normalizeLang(lang)}:$surahId';

  static String buildCdnUrl(int surahId, {String lang = 'th'}) {
    final normalized = normalizeLang(lang);
    final relKey = normalized == 'en'
        ? 'data/tafsir/tazkirul/en/$surahId.json'
        : 'data/tafsir/tazkirul/$surahId.json';
    final baseUrl = normalized == 'en'
        ? '$cdnBaseUrl/en/$surahId.json'
        : '$cdnBaseUrl/$surahId.json';
    final hash = R2DataManifestService.instance.hashForKey(relKey);
    return hash != null ? '$baseUrl?v=$hash' : baseUrl;
  }

  Future<void> ensureSourceLoaded() async {
    if (_prefLoaded) return;
    _prefLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(prefStorageKey);
      sourceNotifier.value = switch (saved) {
        'tazkirul' => TafsirSourceId.tazkirul,
        'ibn_kathir' => TafsirSourceId.ibnKathir,
        _ => TafsirSourceId.mukhtasar,
      };
    } catch (_) {
      // SharedPreferences may be uninitialized in headless unit tests.
    }
  }

  Future<void> setSource(TafsirSourceId next) async {
    _prefLoaded = true;
    if (sourceNotifier.value != next) {
      sourceNotifier.value = next;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = switch (next) {
        TafsirSourceId.tazkirul => 'tazkirul',
        TafsirSourceId.ibnKathir => 'ibn_kathir',
        TafsirSourceId.mukhtasar => 'mukhtasar',
      };
      await prefs.setString(prefStorageKey, stored);
    } catch (_) {
      // Ignore storage persistence errors cleanly.
    }
  }

  SurahTazkirulData? getCachedSurah(int surahId, {String lang = 'th'}) =>
      _cache[_cacheKey(surahId, lang)];

  /// Clears in-memory cached surahs (e.g. after an OTA content patch is applied).
  void clearCache() {
    _cache.clear();
    _pending.clear();
  }

  /// Clears in-memory cached surahs for a single language (`'th'` or `'en'`).
  void clearCacheForLang(String lang) {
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
      return File('${supportDir.path}/tafsir/tazkirul/$fileName');
    } catch (_) {
      return null;
    }
  }

  Future<SurahTazkirulData?> _readFromDisk(int surahId, String lang) async {
    final file = await _diskCacheFile(surahId, lang);
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final raw = await file.readAsString(encoding: utf8);
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['passages'] is List) {
        return SurahTazkirulData.fromJson(decoded);
      }
    } catch (e) {
      debugPrint('TazkirulTafsirService: corrupt disk cache $lang:$surahId: $e');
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
      debugPrint('TazkirulTafsirService: failed disk write $lang:$surahId: $e');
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
          throw TazkirulLoadException(
            surahId: surahId,
            lang: lang,
            statusCode: resp.statusCode,
            message: 'HTTP ${resp.statusCode}',
          );
        } on TazkirulLoadException {
          rethrow;
        } on SocketException catch (e) {
          if (attempt == 0) {
            await Future<void>.delayed(_retryBackoff);
            continue;
          }
          throw TazkirulLoadException(
            surahId: surahId,
            lang: lang,
            isOffline: true,
            message: e.message,
          );
        } on TimeoutException catch (e) {
          if (attempt == 0) {
            await Future<void>.delayed(_retryBackoff);
            continue;
          }
          throw TazkirulLoadException(
            surahId: surahId,
            lang: lang,
            isOffline: true,
            message: e.message ?? 'Request timed out',
          );
        } on http.ClientException catch (e) {
          if (attempt == 0) {
            await Future<void>.delayed(_retryBackoff);
            continue;
          }
          throw TazkirulLoadException(
            surahId: surahId,
            lang: lang,
            isOffline: true,
            message: e.message,
          );
        }
      }
      throw TazkirulLoadException(
        surahId: surahId,
        lang: lang,
        message: 'Failed after retry',
      );
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  Future<SurahTazkirulData?> _tryLoadBundledThai(int surahId) async {
    try {
      final raw = await rootBundle.loadString(
        'assets/tafsir/tazkirul/$surahId.json',
      );
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final overrides = await RemoteContentService.instance
            .getTazkirulSurahOverrides(surahId);
        if (overrides != null && overrides.isNotEmpty) {
          final passages = decoded['passages'];
          if (passages is List) {
            for (final item in passages) {
              if (item is Map) {
                final pid = item['id']?.toString();
                final patch = pid != null ? overrides[pid] : null;
                if (patch is Map) {
                  if (patch['paragraphs'] is List) {
                    item['paragraphs'] = patch['paragraphs'];
                  }
                  if (patch['verse_range'] is String &&
                      (patch['verse_range'] as String).isNotEmpty) {
                    item['verse_range'] = patch['verse_range'];
                  }
                }
              }
            }
          }
        }
        return SurahTazkirulData.fromJson(decoded);
      }
    } catch (_) {
      // Bundled asset may be unavailable in isolated unit tests; fall back to disk/CDN.
    }
    return null;
  }

  Future<SurahTazkirulData> loadSurah(
    int surahId, {
    String lang = 'th',
    http.Client? httpClient,
    bool forceRefresh = false,
  }) {
    if (surahId < 1 || surahId > 114) {
      return Future.value(SurahTazkirulData.empty(surahId));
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
      if (normalizedLang == 'th' && httpClient == null && !forceRefresh) {
        final bundled = await _tryLoadBundledThai(surahId);
        if (bundled != null) {
          _cache[key] = bundled;
          return bundled;
        }
      }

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
        throw TazkirulLoadException(
          surahId: surahId,
          lang: normalizedLang,
          message: 'Invalid JSON: ${e.message}',
        );
      }
      if (decoded is! Map<String, dynamic> || decoded['passages'] is! List) {
        throw TazkirulLoadException(
          surahId: surahId,
          lang: normalizedLang,
          message: 'Invalid Tazkirul surah payload',
        );
      }

      final data = SurahTazkirulData.fromJson(decoded);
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
}
