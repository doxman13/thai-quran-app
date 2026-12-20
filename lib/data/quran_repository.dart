// lib/data/quran_repository.dart
import 'dart:convert';
import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import '../models/verse.dart';
import '../services/remote_content_service.dart';
import '../shared/quran_translation_helper.dart';
import 'offline_surah_names.dart';

class QuranRepository {
  Map<String, dynamic>? _quranData;
  Map<String, dynamic>? _tafsirData;
  Map<String, dynamic>? _tafsirDataEn;
  Map<String, dynamic>? _tafsirDataId;
  Map<String, String> _offlineArabicData = {};
  bool _otaListenerAttached = false;

  void _attachOtaListener() {
    if (_otaListenerAttached) return;
    _otaListenerAttached = true;
    RemoteContentService.instance.contentVersionNotifier
        .addListener(_onRemoteContentUpdated);
  }

  void _onRemoteContentUpdated() {
    applyRemoteOverridesInMemory();
  }

  /// Patches only the modified `thai_v3` and `tafsir_mokhtasar` keys directly
  /// into the in-memory maps so OTA updates take effect immediately mid-session
  /// without restarting the app or re-reading multi-MB bundled assets.
  Future<void> applyRemoteOverridesInMemory() async {
    if (_quranData == null && _tafsirData == null) return;
    try {
      final overrides =
          await RemoteContentService.instance.getRepositoryOverrides();
      if (_quranData != null && overrides.thaiV3.isNotEmpty) {
        for (final entry in overrides.thaiV3.entries) {
          _quranData![entry.key] = entry.value;
        }
      }
      if (_tafsirData != null && overrides.mokhtasar.isNotEmpty) {
        for (final entry in overrides.mokhtasar.entries) {
          final parts = entry.key.split(':');
          if (parts.length != 2) continue;
          final surahBucket = _tafsirData![parts[0]];
          if (surahBucket is Map<String, dynamic>) {
            surahBucket[parts[1]] = entry.value;
          }
        }
      }
    } catch (e) {
      debugPrint('Error applying OTA overrides in QuranRepository: $e');
    }
  }
  
  /// Legacy default used by [getSurahName] when no explicit language is
  /// passed. SettingsProvider keeps it in sync with the UI language; new code
  /// should prefer passing `isThai` or the pure helpers in
  /// `offline_surah_names.dart`.
  static bool globalIsThaiName = true;
  final Map<String, String> surahNames = {};

  // Loads all Surahs from the local JSON asset and fetches Surah Names
  Future<void> init() async {
    if (_quranData != null) {
      if (_tafsirData == null) {
        try {
          final String tafsirResponse = await RemoteContentService.instance
              .loadString(
                contentKey: RemoteContentKey.mokhtasarTafsir,
                bundledAssetPath: 'assets/tafsir_thai_mokhtasar.json',
              );
          _tafsirData = json.decode(tafsirResponse);
        } catch (e) {
          debugPrint('Error loading tafsir_thai_mokhtasar.json: $e');
        }
      }

      if (_tafsirDataEn == null) {
        try {
          final String tafsirEnResponse = await rootBundle.loadString(
            'assets/tafsir_eng_mokhtasar.json',
          );
          _tafsirDataEn = json.decode(tafsirEnResponse);
        } catch (e) {
          debugPrint('Error loading tafsir_eng_mokhtasar.json: $e');
        }
      }

      if (_tafsirDataId == null) {
        try {
          final String tafsirIdResponse = await rootBundle.loadString(
            'assets/tafsir_id_mokhtasar.json',
          );
          _tafsirDataId = json.decode(tafsirIdResponse);
        } catch (e) {
          debugPrint('Error loading tafsir_id_mokhtasar.json: $e');
        }
      }

      // Offline surah names are loaded synchronously via offline_surah_names.dart
      return;
    }

    // If init() is called directly without initOfflineMushaf, call initOfflineMushaf() to handle everything.
    await initOfflineMushaf();
  }

  // Removed _loadSurahNames() as it is now offline

  Future<void> initOfflineMushaf() async {
    _attachOtaListener();
    if (_offlineArabicData.isNotEmpty && _quranData != null) return;
    try {
      final String arabicJsonStr = await rootBundle.loadString(
        'assets/quran_arabic.json',
      );
      final String thaiJsonStr = await RemoteContentService.instance.loadString(
        contentKey: RemoteContentKey.thaiV3,
        bundledAssetPath: 'assets/thai_v3.json',
      );

      final input = OfflineMushafInput(arabicJsonStr, thaiJsonStr);
      final result = await compute(_parseAndMergeMushaf, input);

      _offlineArabicData = result.arabicMap;
      _quranData = result.thaiMap;
    } catch (e) {
      debugPrint('Error initializing offline Mushaf: $e');
      if (_quranData == null) {
        try {
          final String response = await RemoteContentService.instance
              .loadString(
                contentKey: RemoteContentKey.thaiV3,
                bundledAssetPath: 'assets/thai_v3.json',
              );
          _quranData = json.decode(response);
        } catch (err) {
          debugPrint('Error loading fallback thai_v3.json: $err');
        }
      }
    }

    if (_tafsirData == null) {
      try {
        final String tafsirResponse = await RemoteContentService.instance
            .loadString(
              contentKey: RemoteContentKey.mokhtasarTafsir,
              bundledAssetPath: 'assets/tafsir_thai_mokhtasar.json',
            );
        _tafsirData = json.decode(tafsirResponse);
      } catch (e) {
        debugPrint('Error loading tafsir_thai_mokhtasar.json: $e');
      }
    }

    if (_tafsirDataEn == null) {
      try {
        final String tafsirEnResponse = await rootBundle.loadString(
          'assets/tafsir_eng_mokhtasar.json',
        );
        _tafsirDataEn = json.decode(tafsirEnResponse);
      } catch (e) {
        debugPrint('Error loading tafsir_eng_mokhtasar.json: $e');
      }
    }

    if (_tafsirDataId == null) {
      try {
        final String tafsirIdResponse = await rootBundle.loadString(
          'assets/tafsir_id_mokhtasar.json',
        );
        _tafsirDataId = json.decode(tafsirIdResponse);
      } catch (e) {
        debugPrint('Error loading tafsir_id_mokhtasar.json: $e');
      }
    }

    // Offline surah names are loaded synchronously via offline_surah_names.dart
  }

  Future<void> reloadRemoteContent() async {
    _quranData = null;
    _tafsirData = null;
    _tafsirDataEn = null;
    _tafsirDataId = null;
    _offlineArabicData = {};
    await initOfflineMushaf();
  }

  String getSurahName(String surahId, {bool? isThai}) {
    final useThai = isThai ?? globalIsThaiName;
    return '$surahId. ${surahDisplayName(surahId, isThai: useThai)}';
  }

  // Gets the verses for a specific Surah
  List<Verse> getSurahVerses(String surahId) {
    final versesMap = _getVersesMap(surahId);
    if (versesMap.isEmpty) {
      return [];
    }

    final List<Verse> versesList = [];

    final sortedKeys = versesMap.keys.toList()
      ..sort((a, b) => int.parse(a).compareTo(int.parse(b)));

    for (var key in sortedKeys) {
      final textTh = versesMap[key].toString();
      final shortTafsir = _tafsirData?[surahId]?[key]?.toString();
      final enTafsirRaw = _tafsirDataEn?['$surahId:$key'];
      final shortTafsirEn = enTafsirRaw is Map ? enTafsirRaw['text']?.toString() : enTafsirRaw?.toString();
      final idTafsirRaw = _tafsirDataId?['$surahId:$key'];
      final shortTafsirId = idTafsirRaw is Map ? idTafsirRaw['text']?.toString() : idTafsirRaw?.toString();

      versesList.add(
        Verse(
          id: key,
          surahId: surahId,
          thaiV3: textTh,
          thaiV2: textTh,
          english: 'N/A',
          shortTafsir: shortTafsir?.trim().isEmpty == true ? null : shortTafsir,
          shortTafsirSource: shortTafsir == null
              ? null
              : 'QuranEnc Thai Mokhtasar',
          shortTafsirEn: shortTafsirEn?.trim().isEmpty == true ? null : shortTafsirEn,
          shortTafsirSourceEn: shortTafsirEn == null ? null : 'QuranEnc English Mokhtasar',
          shortTafsirId: shortTafsirId?.trim().isEmpty == true ? null : shortTafsirId,
          shortTafsirSourceId: shortTafsirId == null ? null : 'Mokhtasar (ID)',
          arabic: '', // Initially empty, will be fetched via API
        ),
      );
    }

    return versesList;
  }

  Verse? getVerse(String surahId, String verseId) {
    final versesMap = _getVersesMap(surahId);
    final thaiV3Text = versesMap[verseId];
    if (thaiV3Text == null) return null;

    final textTh = thaiV3Text.toString();
    final shortTafsir = _tafsirData?[surahId]?[verseId]?.toString();
    final enTafsirRaw = _tafsirDataEn?['$surahId:$verseId'];
    final shortTafsirEn = enTafsirRaw is Map ? enTafsirRaw['text']?.toString() : enTafsirRaw?.toString();
    final idTafsirRaw = _tafsirDataId?['$surahId:$verseId'];
    final shortTafsirId = idTafsirRaw is Map ? idTafsirRaw['text']?.toString() : idTafsirRaw?.toString();

    return Verse(
      id: verseId,
      surahId: surahId,
      thaiV3: textTh,
      thaiV2: textTh,
      english: 'N/A',
      shortTafsir: shortTafsir?.trim().isEmpty == true ? null : shortTafsir,
      shortTafsirSource: shortTafsir == null ? null : 'QuranEnc Thai Mokhtasar',
      shortTafsirEn: shortTafsirEn?.trim().isEmpty == true ? null : shortTafsirEn,
      shortTafsirSourceEn: shortTafsirEn == null ? null : 'QuranEnc English Mokhtasar',
      shortTafsirId: shortTafsirId?.trim().isEmpty == true ? null : shortTafsirId,
      shortTafsirSourceId: shortTafsirId == null ? null : 'Mokhtasar (ID)',
      arabic: '',
    );
  }

  Map<String, String> _getVersesMap(String surahId) {
    final quranData = _quranData;
    if (quranData == null) return {};

    final oldSurahData = quranData[surahId];
    if (oldSurahData is Map<String, dynamic>) {
      final oldVerses = oldSurahData['verses'];
      if (oldVerses is Map<String, dynamic>) {
        return oldVerses.map(
          (verseId, verseText) => MapEntry(verseId, verseText.toString()),
        );
      }
    }

    final versePrefix = '$surahId:';
    final verses = <String, String>{};

    for (final entry in quranData.entries) {
      final key = entry.key;
      if (!key.startsWith(versePrefix)) continue;

      final verseId = key.substring(versePrefix.length);
      if (int.tryParse(verseId) == null) continue;

      verses[verseId] = entry.value.toString();
    }

    return verses;
  }

  // Normalizes Uthmanic Arabic characters so black-circle and floating-meem glyphs
  // render cleanly with UthmanicHafs.
  String _normalizeArabicText(String text) {
    return sanitizeUthmanicText(text);
  }

  Future<String> fetchArabicVerse(String surahId, String verseId) async {
    // 0. Check in-memory offline Arabic mushaf data first
    final offlineKey = '$surahId:$verseId';
    final offlineText = _offlineArabicData[offlineKey];
    if (offlineText != null && offlineText.isNotEmpty) {
      return _normalizeArabicText(offlineText);
    }

    final cacheKey = 'arabic_qpc_v3_${surahId}_$verseId';
    final prefs = await SharedPreferences.getInstance();

    // 1. Check local cache first (using new cache key to avoid old cache)
    final cached = prefs.getString(cacheKey);
    if (cached != null && cached.isNotEmpty) {
      return _normalizeArabicText(cached);
    }

    // 2. Fetch from internet if not cached
    try {
      // Try to load QPC Hafs word-by-word data first
      final url = Uri.parse(
        'https://api.quran.com/api/v4/verses/by_key/$surahId:$verseId?words=true&word_fields=text_qpc_hafs,text_uthmani',
      );
      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final words = data['verse']?['words'] as List?;
        if (words != null && words.isNotEmpty) {
          final List<String> mainWords = [];
          String endGlyph = '';

          for (var w in words) {
            final qpc = w['text_qpc_hafs']?.toString();
            final uthmani = w['text_uthmani']?.toString();
            final text = (qpc != null && qpc.isNotEmpty)
                ? qpc
                : (uthmani ?? '');
            if (text.isNotEmpty) {
              if (w['char_type_name'] == 'end') {
                endGlyph = text;
              } else {
                mainWords.add(text);
              }
            }
          }

          if (mainWords.isNotEmpty) {
            final qpcText = endGlyph.isNotEmpty
                ? '${mainWords.join(' ')} | $endGlyph'
                : mainWords.join(' ');
            await prefs.setString(cacheKey, qpcText);
            return _normalizeArabicText(qpcText);
          }
        }
      }
    } catch (e) {
      // Fallback to text_uthmani below if QPC Hafs fetching fails
    }

    // 3. Fallback: load Uthmani text if QPC Hafs loading failed
    try {
      final fallbackUrl = Uri.parse(
        'https://api.quran.com/api/v4/verses/by_key/$surahId:$verseId?fields=text_uthmani',
      );
      final response = await http.get(fallbackUrl);

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final arabicText = data['verse']?['text_uthmani'] as String?;

        if (arabicText != null && arabicText.isNotEmpty) {
          await prefs.setString(cacheKey, arabicText);
          return _normalizeArabicText(arabicText);
        }
      }
    } catch (e) {
      // Return empty if completely offline or error
      return '';
    }
    return '';
  }
}

class OfflineMushafInput {
  final String arabicJsonStr;
  final String thaiJsonStr;

  const OfflineMushafInput(this.arabicJsonStr, this.thaiJsonStr);
}

class OfflineMushafResult {
  final Map<String, String> arabicMap;
  final Map<String, dynamic> thaiMap;

  const OfflineMushafResult(this.arabicMap, this.thaiMap);
}

OfflineMushafResult _parseAndMergeMushaf(OfflineMushafInput input) {
  final Map<String, dynamic> decodedThai = json.decode(input.thaiJsonStr);
  final List<dynamic> decodedArabic = json.decode(input.arabicJsonStr);

  final Map<String, String> arabicMap = {};
  for (var item in decodedArabic) {
    if (item is Map) {
      final sId = item['surah_id'].toString();
      final aNum = item['ayah_number'].toString();
      final text = item['uthmani_text'].toString();
      arabicMap['$sId:$aNum'] = text;
    }
  }

  return OfflineMushafResult(arabicMap, decodedThai);
}
