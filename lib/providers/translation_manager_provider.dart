import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../data/translation_database.dart';
import '../services/offline_quran_database_service.dart';
import '../services/translation_downloader.dart';
import '../shared/translation_constants.dart';

class TranslationManagerProvider extends ChangeNotifier {
  final TranslationDatabase _db = TranslationDatabase.instance;
  
  List<Map<String, dynamic>> _downloadedTranslations = [];
  final Map<dynamic, Map<String, String>> _activeTranslationsCache = {};
  final Set<dynamic> _loadingIds = {}; // Track currently loading IDs
  final Map<int, double> _downloadProgress = {};

  List<Map<String, dynamic>> get downloadedTranslations => _downloadedTranslations;
  Set<dynamic> get loadingIds => _loadingIds;
  Map<int, double> get downloadProgress => _downloadProgress;

  TranslationManagerProvider() {
    refreshDownloadedList();
  }

  Future<void> startBackgroundDownload({
    required int id,
    required String name,
    required String author,
    required String language,
  }) async {
    if (_loadingIds.contains(id)) return;

    _loadingIds.add(id);
    _downloadProgress[id] = 0.0;
    notifyListeners();

    try {
      final success = await TranslationDownloader.downloadTranslation(
        id,
        name,
        author,
        language,
        onProgress: (progress) {
          _downloadProgress[id] = progress;
          notifyListeners();
        },
      );
      _downloadProgress.remove(id);
      _loadingIds.remove(id);
      if (success) {
        await refreshDownloadedList();
      } else {
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error downloading translation $id: $e');
      _downloadProgress.remove(id);
      _loadingIds.remove(id);
      notifyListeners();
    }
  }

  Future<void> refreshDownloadedList() async {
    try {
      _downloadedTranslations = await _db.getDownloadedTranslations();
      notifyListeners();
    } catch (e) {
      debugPrint('Could not refresh downloaded translations: $e');
    }
  }

  bool isDownloaded(dynamic id) {
    if (id == null) return false;
    if (TranslationConstants.isBuiltIn(id)) return true;
    final apiId = TranslationConstants.resolveApiId(id);
    final canonicalId = TranslationConstants.resolveTranslationId(id);
    return _downloadedTranslations.any((t) {
      final tId = t['id'];
      return tId == apiId ||
          tId.toString() == canonicalId ||
          tId.toString() == id.toString();
    });
  }

  bool isTranslationLoaded(dynamic id) {
    if (id == null) return false;
    final canonicalId = TranslationConstants.resolveTranslationId(id);
    final apiId = TranslationConstants.resolveApiId(id);
    return _activeTranslationsCache.containsKey(id) ||
        _activeTranslationsCache.containsKey(canonicalId) ||
        (apiId != null && _activeTranslationsCache.containsKey(apiId));
  }

  /// Load a translation into memory cache if not already loaded.
  Future<void> loadTranslationIntoCache(dynamic id) async {
    if (id == null) return;
    final canonicalId = TranslationConstants.resolveTranslationId(id);
    final apiId = TranslationConstants.resolveApiId(id);

    if (_activeTranslationsCache.containsKey(id) ||
        _activeTranslationsCache.containsKey(canonicalId) ||
        (apiId != null && _activeTranslationsCache.containsKey(apiId))) {
      return;
    }
    if (_loadingIds.contains(id) || _loadingIds.contains(canonicalId)) return; // Prevent duplicate concurrent loads!
    
    _loadingIds.add(id);
    _loadingIds.add(canonicalId);
    try {
      Map<String, String> verses = {};

      if (canonicalId == 'en_usmani' || canonicalId == 'english') {
        try {
          final jsonStr = await rootBundle.loadString('assets/en_usmani.json');
          final decoded = json.decode(jsonStr) as Map<String, dynamic>;
          verses = decoded.map((k, v) => MapEntry(k, v.toString()));
        } catch (_) {
          verses = await OfflineQuranDatabaseService.getAllTranslations(lang: 'en');
        }
      } else if (canonicalId == 'ms_basmeih' || canonicalId == 'malay') {
        try {
          final jsonStr = await rootBundle.loadString('assets/ms_basmeih.json');
          final decoded = json.decode(jsonStr) as Map<String, dynamic>;
          verses = decoded.map((k, v) => MapEntry(k, v.toString()));
        } catch (_) {
          verses = await OfflineQuranDatabaseService.getAllTranslations(lang: 'ms');
        }
      } else if (canonicalId == 'thai_v3' || canonicalId == 'th') {
        verses = await OfflineQuranDatabaseService.getAllTranslations(lang: 'th');
      } else if (canonicalId == '20' || canonicalId == 'en_saheeh') {
        final jsonStr = await rootBundle.loadString('assets/en_saheeh.json');
        final decoded = json.decode(jsonStr) as Map<String, dynamic>;
        verses = decoded.map((k, v) => MapEntry(k, v.toString()));
      } else if (canonicalId == '203' || canonicalId == 'en_hilali_khan') {
        final jsonStr = await rootBundle.loadString('assets/en_hilali_khan.json');
        final decoded = json.decode(jsonStr) as Map<String, dynamic>;
        verses = decoded.map((k, v) => MapEntry(k, v.toString()));
      } else if (canonicalId == '149' || canonicalId == 'en_bridges') {
        final jsonStr = await rootBundle.loadString('assets/en_bridges.json');
        final decoded = json.decode(jsonStr) as Map<String, dynamic>;
        verses = decoded.map((k, v) => MapEntry(k, v.toString()));
      } else if (canonicalId == '85' || canonicalId == 'en_haleem') {
        final jsonStr = await rootBundle.loadString('assets/en_haleem.json');
        final decoded = json.decode(jsonStr) as Map<String, dynamic>;
        verses = decoded.map((k, v) => MapEntry(k, v.toString()));
      } else if (apiId != null) {
        verses = await _db.getAllVersesForTranslation(apiId);
      }

      if (verses.isNotEmpty) {
        _activeTranslationsCache[id] = verses;
        _activeTranslationsCache[canonicalId] = verses;
        if (apiId != null) {
          _activeTranslationsCache[apiId] = verses;
          _activeTranslationsCache[apiId.toString()] = verses;
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error loading translation $id into cache: $e');
    } finally {
      _loadingIds.remove(id);
      _loadingIds.remove(canonicalId);
    }
  }

  /// Remove from memory cache if no longer needed.
  void removeTranslationFromCache(dynamic id) {
    if (id == null) return;
    final canonicalId = TranslationConstants.resolveTranslationId(id);
    final apiId = TranslationConstants.resolveApiId(id);

    _activeTranslationsCache.remove(id);
    _activeTranslationsCache.remove(id.toString());
    _activeTranslationsCache.remove(canonicalId);
    if (apiId != null) {
      _activeTranslationsCache.remove(apiId);
      _activeTranslationsCache.remove(apiId.toString());
    }
    _loadingIds.remove(id);
    _loadingIds.remove(canonicalId);
  }

  /// Get the translation text synchronously from memory.
  /// If it is not in the cache, it schedules a lazy load and returns null.
  String? getVerseTranslation(dynamic id, String verseKey) {
    if (id == null) return null;
    final canonicalId = TranslationConstants.resolveTranslationId(id);
    final apiId = TranslationConstants.resolveApiId(id);

    if (_activeTranslationsCache.containsKey(id)) {
      return _activeTranslationsCache[id]?[verseKey];
    }
    if (_activeTranslationsCache.containsKey(canonicalId)) {
      return _activeTranslationsCache[canonicalId]?[verseKey];
    }
    if (apiId != null && _activeTranslationsCache.containsKey(apiId)) {
      return _activeTranslationsCache[apiId]?[verseKey];
    }

    loadTranslationIntoCache(id);
    return null;
  }

  Future<void> deleteTranslation(int id) async {
    await _db.removeTranslation(id);
    removeTranslationFromCache(id);
    await refreshDownloadedList();
  }
}
