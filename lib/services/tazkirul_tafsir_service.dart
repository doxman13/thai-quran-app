import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'remote_content_service.dart';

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

final RegExp _editorialNoteSplitRegex = RegExp(r'\[หมายเหตุ:\s*([^\]]+)\]');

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

  final ValueNotifier<TafsirSourceId> sourceNotifier =
      ValueNotifier<TafsirSourceId>(TafsirSourceId.mukhtasar);

  final Map<int, SurahTazkirulData> _cache = {};
  final Map<int, Future<SurahTazkirulData>> _pending = {};
  bool _prefLoaded = false;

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

  SurahTazkirulData? getCachedSurah(int surahId) => _cache[surahId];

  /// Clears in-memory cached surahs (e.g. after an OTA content patch is applied).
  void clearCache() {
    _cache.clear();
    _pending.clear();
  }

  Future<SurahTazkirulData> loadSurah(int surahId) {
    if (surahId < 1 || surahId > 114) {
      return Future.value(SurahTazkirulData.empty(surahId));
    }
    final cached = _cache[surahId];
    if (cached != null) return Future.value(cached);

    final existing = _pending[surahId];
    if (existing != null) return existing;

    final future = () async {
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
        final data = SurahTazkirulData.fromJson(decoded);
        _cache[surahId] = data;
        _pending.remove(surahId);
        return data;
      }
      throw const FormatException('Invalid Tazkirul surah payload');
    }()
        .catchError((Object err) {
      _pending.remove(surahId);
      debugPrint('Error loading Tazkirul tafsir for surah $surahId: $err');
      return SurahTazkirulData.empty(surahId);
    });

    _pending[surahId] = future;
    return future;
  }
}
