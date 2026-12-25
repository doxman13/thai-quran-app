import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Lazy-loaded in-memory index of IndoPak Nastaleeq verse text (`assets/quran_indopak.json`)
/// for Meaning Mode rendering when the user selects the IndoPak Arabic script.
class IndoPakTextService {
  static final IndoPakTextService instance = IndoPakTextService._();

  IndoPakTextService._();

  Map<String, String>? _versesByKey;
  Future<void>? _inFlightLoad;

  bool get isLoaded => _versesByKey != null;

  /// Ensures `assets/quran_indopak.json` is loaded and indexed once.
  /// Concurrent callers safely share the same in-flight Future.
  Future<void> ensureLoaded() {
    if (_versesByKey != null) return Future.value();
    final existing = _inFlightLoad;
    if (existing != null) return existing;

    final future = _loadImpl().whenComplete(() {
      _inFlightLoad = null;
    });
    _inFlightLoad = future;
    return future;
  }

  Future<void> _loadImpl() async {
    if (_versesByKey != null) return;
    final jsonStr = await rootBundle.loadString('assets/quran_indopak.json');
    loadFromJsonString(jsonStr);
  }

  @visibleForTesting
  void loadFromJsonString(String jsonStr) {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! List) return;
    final map = <String, String>{};
    for (final entry in decoded) {
      if (entry is! Map) continue;
      final surahId = entry['surah_id'];
      final ayahNumber = entry['ayah_number'];
      final text = entry['indopak_text']?.toString();
      if (surahId == null || ayahNumber == null || text == null || text.isEmpty) {
        continue;
      }
      map['$surahId:$ayahNumber'] = text;
    }
    _versesByKey = map;
  }

  @visibleForTesting
  void resetForTest() {
    _versesByKey = null;
    _inFlightLoad = null;
  }

  /// Returns the IndoPak Nastaleeq text for `[surahId]:[verseId]`, or `null` if
  /// the dataset has not finished loading or the verse key is missing.
  String? getVerseText(int surahId, int verseId) {
    return _versesByKey?['$surahId:$verseId'];
  }
}
