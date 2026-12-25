import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';

import '../models/mushaf_models.dart';
import '../providers/settings_provider.dart';
import '../services/tajweed_service.dart';
import 'medina_mushaf_pages.dart';

class QuranFoundationConfig {
  static const liveContentBaseUrl =
      'https://apis.quran.foundation/content/api/v4';
  static const preliveContentBaseUrl =
      'https://apis-prelive.quran.foundation/content/api/v4';
  static const contentBaseUrl = String.fromEnvironment(
    'QURAN_FOUNDATION_CONTENT_BASE_URL',
    defaultValue: liveContentBaseUrl,
  );
  static const authBaseUrl = String.fromEnvironment(
    'QURAN_FOUNDATION_AUTH_BASE_URL',
    defaultValue: 'https://oauth2.quran.foundation',
  );
  static const clientId = String.fromEnvironment(
    'QURAN_FOUNDATION_CLIENT_ID',
    defaultValue: 'eb0a66f1-c244-4281-8af2-46add645c1f8',
  );
  static const authToken = String.fromEnvironment(
    'QURAN_FOUNDATION_AUTH_TOKEN',
    defaultValue: 'dF_y_kC5K6u-w_kbivgM4Zz1-U',
  );

  static bool get isConfigured => clientId.isNotEmpty && authToken.isNotEmpty;
}

class _ResolvedQuranFoundationConfig {
  final String contentBaseUrl;
  final String authBaseUrl;
  final String clientId;
  final String authToken;

  const _ResolvedQuranFoundationConfig({
    required this.contentBaseUrl,
    required this.authBaseUrl,
    required this.clientId,
    required this.authToken,
  });

  bool get isConfigured => clientId.isNotEmpty && authToken.isNotEmpty;
}

class QuranSearchResultItem {
  final String verseKey;
  final String surahId;
  final String verseId;
  final String arabicText;
  final String translationText;

  QuranSearchResultItem({
    required this.verseKey,
    required this.surahId,
    required this.verseId,
    required this.arabicText,
    required this.translationText,
  });
}

class QuranSearchResult {
  final String query;
  final int totalResults;
  final List<QuranSearchResultItem> items;

  QuranSearchResult({
    required this.query,
    required this.totalResults,
    required this.items,
  });
}

class QuranFoundationException implements Exception {
  final String message;

  const QuranFoundationException(this.message);

  @override
  String toString() => message;
}

class QuranFoundationRepository {
  static const _cachePrefix = 'quran_foundation_cache_v7';
  static const _r2CdnBaseUrl = 'https://cdn.quran-th.com';
  static final Map<String, MushafPage> _memoryPageCache = {};
  static final Map<String, Future<MushafPage>> _inFlightPageFetches = {};
  static final Map<String, String> _fetchStages = {};
  final http.Client _client;

  static http.Client createConfiguredHttpClient({int maxConnections = 4}) {
    if (kIsWeb) return http.Client();
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..idleTimeout = const Duration(seconds: 4)
      ..maxConnectionsPerHost = maxConnections;
    return IOClient(io);
  }

  QuranFoundationRepository({http.Client? client})
    : _client = client ?? createConfiguredHttpClient(maxConnections: 4);

  String? lastFetchStage(
    int mushafId,
    int pageNumber, {
    bool isDark = false,
    bool v4Tajweed = false,
  }) {
    final pageStage = _fetchStages['$mushafId:$pageNumber'];
    final fontStage = DynamicFontLoader.lastFontStage(
      getFontFamily(
        mushafId,
        pageNumber,
        isDark: isDark,
        v4Tajweed: v4Tajweed,
      ),
    );
    if (pageStage == null && fontStage == null) return null;
    if (pageStage != null && fontStage != null) {
      return '$pageStage font=$fontStage';
    }
    return pageStage ?? 'font=$fontStage';
  }

  Future<QuranSearchResult> searchQuran({
    required String query,
    String language = 'th',
    int size = 20,
    int page = 1,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return QuranSearchResult(query: '', totalResults: 0, items: []);
    }

    try {
      final uri = Uri.parse(
        'https://api.quran.com/api/v4/search?q=${Uri.encodeComponent(cleanQuery)}&size=$size&page=$page&language=$language',
      );
      final response = await _client.get(
        uri,
        headers: {'accept': 'application/json'},
      );

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final search = decoded['search'] as Map<String, dynamic>?;
        if (search != null) {
          final totalResults = search['total_results'] as int? ?? 0;
          final rawResults = search['results'] as List<dynamic>? ?? [];
          final items = <QuranSearchResultItem>[];

          for (final raw in rawResults) {
            if (raw is Map<String, dynamic>) {
              final vk = raw['verse_key']?.toString() ?? '';
              final parts = vk.split(':');
              final sId = parts.isNotEmpty ? parts[0] : '';
              final vId = parts.length > 1 ? parts[1] : '';
              final text = raw['text']?.toString() ?? '';

              String transText = '';
              final translations = raw['translations'] as List<dynamic>?;
              if (translations != null && translations.isNotEmpty) {
                final firstTrans = translations.first;
                if (firstTrans is Map<String, dynamic>) {
                  transText = (firstTrans['text']?.toString() ?? '')
                      .replaceAll(RegExp(r'<[^>]+>'), '')
                      .trim();
                }
              }

              items.add(QuranSearchResultItem(
                verseKey: vk,
                surahId: sId,
                verseId: vId,
                arabicText: text,
                translationText: transText,
              ));
            }
          }

          return QuranSearchResult(
            query: cleanQuery,
            totalResults: totalResults,
            items: items,
          );
        }
      }
    } catch (e) {
      debugPrint('Quran search API error: $e');
    }

    return QuranSearchResult(query: cleanQuery, totalResults: 0, items: []);
  }

  int _contentMushafId(int mushafId) {
    if (mushafId == qcfPackageMushafId) return 1;
    return mushafId;
  }

  Future<Map<String, dynamic>?> _fetchR2PageJson(
    int mushafId,
    int safePage, {
    http.Client? client,
  }) async {
    final folder = mushafId == 19
        ? 'qcf_v4_pages'
        : mushafId == 1
        ? 'qcf_v2_pages'
        : mushafId == 6
        ? 'indopak_15_pages'
        : null;
    if (folder == null) return null;
    final uri = Uri.parse('$_r2CdnBaseUrl/mushaf/$folder/page_$safePage.json');
    for (var attempt = 0; attempt < 2; attempt++) {
      http.Client? freshClient;
      try {
        final activeClient = attempt == 0
            ? (client ?? _client)
            : (freshClient = createConfiguredHttpClient(maxConnections: 2));
        final response = await activeClient
            .get(uri, headers: {'accept': 'application/json'})
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic> &&
              decoded['verses'] is List &&
              (decoded['verses'] as List).isNotEmpty) {
            return decoded;
          }
        }
        if (attempt == 0) continue;
      } catch (e) {
        debugPrint('R2 mushaf $mushafId page $safePage fetch failed (try ${attempt + 1}): $e');
      } finally {
        freshClient?.close();
      }
    }
    return null;
  }

  MushafPage? getCachedPageSync({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) {
    final resolvedMushafId = _contentMushafId(mushafId);
    final pageCount = mushafTypeById(resolvedMushafId).pageCount;
    final safePage = _clampInt(pageNumber, 1, pageCount);
    final cached = _memoryPageCache['$mushafId:$safePage'];
    if (cached == null) return null;
    if (mushafId == qcfPackageMushafId ||
        mushafId == 11 ||
        mushafId == 21 ||
        mushafId == 6) {
      return cached;
    }
    final fontFamily = getFontFamily(
      mushafId,
      safePage,
      isDark: isDark,
      v4Tajweed: v4Tajweed,
    );
    return DynamicFontLoader.isFontLoaded(fontFamily) ? cached : null;
  }

  void prefetchAdjacent({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) {
    if (mushafId == qcfPackageMushafId) return;
    final resolvedMushafId = _contentMushafId(mushafId);
    final pageCount = mushafTypeById(resolvedMushafId).pageCount;
    unawaited(() async {
      for (final delta in const [1, -1, 2]) {
        final target = pageNumber + delta;
        if (target < 1 || target > pageCount) continue;
        if (getCachedPageSync(
              mushafId: mushafId,
              pageNumber: target,
              isDark: isDark,
              v4Tajweed: v4Tajweed,
            ) !=
            null) {
          continue;
        }
        try {
          await _fetchPageWithOptions(
            mushafId: mushafId,
            pageNumber: target,
            isDark: isDark,
            v4Tajweed: v4Tajweed,
            prefetchNeighbors: false,
          );
        } catch (_) {}
      }
    }());
  }

  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) => _fetchPageWithOptions(
    mushafId: mushafId,
    pageNumber: pageNumber,
    isDark: isDark,
    v4Tajweed: v4Tajweed,
    prefetchNeighbors: true,
  );

  Future<MushafPage> _fetchPageWithOptions({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
    bool prefetchNeighbors = true,
  }) async {
    final resolvedMushafId = _contentMushafId(mushafId);
    final pageCount = mushafTypeById(resolvedMushafId).pageCount;
    final safePage = _clampInt(pageNumber, 1, pageCount);

    final syncHit = getCachedPageSync(
      mushafId: mushafId,
      pageNumber: safePage,
      isDark: isDark,
      v4Tajweed: v4Tajweed,
    );
    if (syncHit != null) {
      if (prefetchNeighbors) {
        prefetchAdjacent(
          mushafId: mushafId,
          pageNumber: safePage,
          isDark: isDark,
          v4Tajweed: v4Tajweed,
        );
      }
      return syncHit;
    }

    final inFlightKey = '$mushafId:$safePage:$isDark:$v4Tajweed';
    final existingFuture = _inFlightPageFetches[inFlightKey];
    if (existingFuture != null) {
      if (prefetchNeighbors) {
        unawaited(
          existingFuture.then(
            (_) => prefetchAdjacent(
              mushafId: mushafId,
              pageNumber: safePage,
              isDark: isDark,
              v4Tajweed: v4Tajweed,
            ),
            onError: (_) {},
          ),
        );
      }
      return existingFuture;
    }

    final fetchFuture = _fetchPageImpl(
      mushafId: mushafId,
      resolvedMushafId: resolvedMushafId,
      safePage: safePage,
      isDark: isDark,
      v4Tajweed: v4Tajweed,
      prefetchNeighbors: prefetchNeighbors,
    )
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            final stage = lastFetchStage(
              mushafId,
              safePage,
              isDark: isDark,
              v4Tajweed: v4Tajweed,
            );
            throw QuranFoundationException(
              'หมดเวลาในการโหลดหน้านี้ (กรุณาตรวจสอบอินเทอร์เน็ต หรือสลับเป็นมุศหัฟ 1405H)'
              '${stage != null ? '\n[$stage]' : ''}',
            );
          },
        )
        .whenComplete(() {
      _inFlightPageFetches.remove(inFlightKey);
    });
    _inFlightPageFetches[inFlightKey] = fetchFuture;

    return fetchFuture;
  }

  Never _throwFontLoadFailed(
    int mushafId,
    int safePage,
    bool isDark, {
    bool v4Tajweed = false,
  }) {
    final stage = lastFetchStage(
      mushafId,
      safePage,
      isDark: isDark,
      v4Tajweed: v4Tajweed,
    );
    throw QuranFoundationException(
      'ไม่สามารถโหลดฟอนต์ของหน้านี้ได้ (กรุณาเชื่อมต่ออินเทอร์เน็ต หรือสลับเป็นมุศหัฟ 1405H)'
      '${stage != null ? '\n[$stage]' : ''}',
    );
  }

  Future<MushafPage> _fetchPageImpl({
    required int mushafId,
    required int resolvedMushafId,
    required int safePage,
    required bool isDark,
    bool v4Tajweed = false,
    bool prefetchNeighbors = false,
  }) async {
    if (mushafId == 11 || mushafId == 21) {
      final basePage = await _fetchPageWithOptions(
        mushafId: 2,
        pageNumber: safePage,
        prefetchNeighbors: false,
      );
      await TajweedService.load(mushafId: mushafId);
      final augmented = TajweedService.augmentMushafPage(
        basePage,
        targetMushafId: mushafId,
      );
      _rememberPage(mushafId, safePage, augmented);
      if (prefetchNeighbors) {
        prefetchAdjacent(
          mushafId: mushafId,
          pageNumber: safePage,
          isDark: isDark,
        );
      }
      return augmented;
    }

    if (mushafId == qcfPackageMushafId) {
      final List<MushafVerse> verses = [];
      try {
        final pageItems = getMedinaMushafPageData(safePage);
        for (final item in pageItems) {
          final int surah = item['surah']!;
          final int start = item['start']!;
          final int end = item['end']!;
          for (int v = start; v <= end; v++) {
            verses.add(MushafVerse(
              verseKey: '$surah:$v',
              surahId: surah.toString(),
              verseId: v.toString(),
              words: [],
            ));
          }
        }
      } catch (e) {
        debugPrint('Error generating local QCF page data: $e');
      }
      final generated = MushafPage(
        mushafId: mushafId,
        pageNumber: safePage,
        verses: verses,
        lines: [],
      );
      _rememberPage(mushafId, safePage, generated);
      return generated;
    }

    final cacheKey = '$_cachePrefix:page:$mushafId:$resolvedMushafId:$safePage';
    final requiresRemoteFont = mushafId == 1 || mushafId == 19;
    final usesR2Pages = mushafId == 1 || mushafId == 19 || mushafId == 6;
    final stageKey = '$mushafId:$safePage';
    _fetchStages[stageKey] = 'start(m=$mushafId,p=$safePage,dark=$isDark)';

    final fontLoadFuture = loadFontForPage(
      mushafId: mushafId,
      pageNumber: safePage,
      isDark: isDark,
      v4Tajweed: v4Tajweed,
    );

    final memoryHit = _memoryPageCache['$mushafId:$safePage'];
    if (memoryHit != null && memoryHit.lines.isNotEmpty) {
      _fetchStages[stageKey] = 'memHit->awaitFont';
      final fontOk = await fontLoadFuture;
      if (requiresRemoteFont && !fontOk) {
        _throwFontLoadFailed(mushafId, safePage, isDark, v4Tajweed: v4Tajweed);
      }
      _fetchStages[stageKey] = 'done:mem';
      if (prefetchNeighbors) {
        prefetchAdjacent(
          mushafId: mushafId,
          pageNumber: safePage,
          isDark: isDark,
          v4Tajweed: v4Tajweed,
        );
      }
      return memoryHit;
    }

    // Try to load QCF V1 page layout from local assets first
    if (mushafId == 2) {
      try {
        _fetchStages[stageKey] = 'v1Asset';
        final localPath = 'assets/qcf_v1_pages/page_$safePage.json';
        final jsonStr = await rootBundle.loadString(localPath);
        final Map<String, dynamic> jsonMap = jsonDecode(jsonStr);
        final parsed = _parsePage(
          jsonMap,
          mushafId: mushafId,
          pageNumber: safePage,
        );
        _fetchStages[stageKey] = 'v1Asset->awaitFont';
        await fontLoadFuture;
        _fetchStages[stageKey] = 'done:v1Asset';
        _rememberPage(mushafId, safePage, parsed);
        if (prefetchNeighbors) {
          prefetchAdjacent(
            mushafId: mushafId,
            pageNumber: safePage,
            isDark: isDark,
            v4Tajweed: v4Tajweed,
          );
        }
        return parsed;
      } catch (e) {
        debugPrint('Failed to load local asset for page $safePage: $e');
      }
    }

    _fetchStages[stageKey] = 'readDisk';
    final diskCached = await _readDiskPageJson(mushafId, safePage);
    if (diskCached != null) {
      final parsed = _parsePage(
        diskCached,
        mushafId: mushafId,
        pageNumber: safePage,
      );
      _fetchStages[stageKey] = 'diskHit->awaitFont';
      final fontOk = await fontLoadFuture;
      if (requiresRemoteFont && !fontOk) {
        _throwFontLoadFailed(mushafId, safePage, isDark, v4Tajweed: v4Tajweed);
      }
      _fetchStages[stageKey] = 'done:disk';
      _rememberPage(mushafId, safePage, parsed);
      if (prefetchNeighbors) {
        prefetchAdjacent(
          mushafId: mushafId,
          pageNumber: safePage,
          isDark: isDark,
          v4Tajweed: v4Tajweed,
        );
      }
      return parsed;
    }

    _fetchStages[stageKey] = 'readPrefs';
    final cached = await _readCachedJson(cacheKey);
    if (cached != null) {
      final parsed = _parsePage(
        cached,
        mushafId: mushafId,
        pageNumber: safePage,
      );
      _fetchStages[stageKey] = 'prefsHit->awaitFont';
      final fontOk = await fontLoadFuture;
      if (requiresRemoteFont && !fontOk) {
        _throwFontLoadFailed(mushafId, safePage, isDark, v4Tajweed: v4Tajweed);
      }
      _fetchStages[stageKey] = 'done:prefs';
      _rememberPage(mushafId, safePage, parsed);
      if (prefetchNeighbors) {
        prefetchAdjacent(
          mushafId: mushafId,
          pageNumber: safePage,
          isDark: isDark,
          v4Tajweed: v4Tajweed,
        );
      }
      return parsed;
    }

    // For 1422H (V2), 1439H+ (V4), and IndoPak 15-Line (6), prefer our R2 static CDN page JSON first to avoid QF quota limits.
    if (usesR2Pages) {
      _fetchStages[stageKey] = 'r2Json';
      final r2Json = await _fetchR2PageJson(mushafId, safePage);
      if (r2Json != null) {
        await _writeDiskPageJson(mushafId, safePage, r2Json);
        final parsed = _parsePage(
          r2Json,
          mushafId: mushafId,
          pageNumber: safePage,
        );
        _fetchStages[stageKey] = 'r2Hit->awaitFont';
        final fontOk = await fontLoadFuture;
        if (requiresRemoteFont && !fontOk) {
          _throwFontLoadFailed(mushafId, safePage, isDark, v4Tajweed: v4Tajweed);
        }
        _fetchStages[stageKey] = 'done:r2';
        _rememberPage(mushafId, safePage, parsed);
        if (prefetchNeighbors) {
          prefetchAdjacent(
            mushafId: mushafId,
            pageNumber: safePage,
            isDark: isDark,
            v4Tajweed: v4Tajweed,
          );
        }
        return parsed;
      }
    }

    _fetchStages[stageKey] = 'qfApi';
    final config = await _resolveConfig();
    final uri = _uri('/verses/by_page/$safePage', {
      'mushaf': resolvedMushafId.toString(),
      'words': 'true',
      'include_words': 'true',
      if (mushafId == 11) 'fields': 'text_uthmani_tajweed',
      'word_fields':
          'code,code_v1,code_v2,text_uthmani,text_indopak,text_qpc_hafs,text,text_uthmani_tajweed',
    }, config);
    final json = await _getJson(uri, config);
    await _writeDiskPageJson(mushafId, safePage, json);
    final parsed = _parsePage(json, mushafId: mushafId, pageNumber: safePage);
    _fetchStages[stageKey] = 'qfHit->awaitFont';
    final fontOk = await fontLoadFuture;
    if (requiresRemoteFont && !fontOk) {
      _throwFontLoadFailed(mushafId, safePage, isDark, v4Tajweed: v4Tajweed);
    }
    _fetchStages[stageKey] = 'done:qf';
    _rememberPage(mushafId, safePage, parsed);
    if (prefetchNeighbors) {
      prefetchAdjacent(
        mushafId: mushafId,
        pageNumber: safePage,
        isDark: isDark,
        v4Tajweed: v4Tajweed,
      );
    }
    return parsed;
  }

  void _rememberPage(int mushafId, int safePage, MushafPage page) {
    if (_memoryPageCache.length > 240) {
      _memoryPageCache.remove(_memoryPageCache.keys.first);
    }
    _memoryPageCache['$mushafId:$safePage'] = page;
  }

  Future<int> countOfflinePages({
    required int mushafId,
    bool isDark = false,
  }) async {
    final totalPages = mushafTypeById(mushafId).pageCount;
    if (mushafId == 2 || mushafId == 11 || mushafId == 21) return totalPages;
    if (kIsWeb) return 0;
    try {
      final requiresDiskFont = mushafId == 1 || mushafId == 19;
      final supportDir = await getApplicationSupportDirectory();
      final jsonDir = Directory('${supportDir.path}/mushaf_pages/$mushafId');
      final fontsDir = Directory('${supportDir.path}/fonts');
      if (!await jsonDir.exists()) return 0;
      if (requiresDiskFont && !await fontsDir.exists()) return 0;
      final jsonFiles = <String>{};
      await for (final entity in jsonDir.list(followLinks: false)) {
        if (entity is File) {
          jsonFiles.add(entity.uri.pathSegments.last);
        }
      }
      final fontFiles = <String>{};
      if (requiresDiskFont) {
        await for (final entity in fontsDir.list(followLinks: false)) {
          if (entity is File) {
            fontFiles.add(entity.uri.pathSegments.last);
          }
        }
      }
      var ready = 0;
      for (var p = 1; p <= totalPages; p++) {
        if (!jsonFiles.contains('p$p.json')) continue;
        if (!requiresDiskFont ||
            fontFiles.contains(getDiskFontFileName(mushafId, p))) {
          ready++;
        }
      }
      return ready;
    } catch (_) {
      return 0;
    }
  }

  Future<({int completed, int failed})> downloadFullMushaf({
    required int mushafId,
    bool isDark = false,
    void Function(int completed, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final totalPages = mushafTypeById(mushafId).pageCount;
    if (mushafId != 1 && mushafId != 19 && mushafId != 6) {
      return (completed: totalPages, failed: 0);
    }
    if (kIsWeb) return (completed: 0, failed: 0);

    final requiresDiskFont = mushafId == 1 || mushafId == 19;
    final supportDir = await getApplicationSupportDirectory();
    final jsonDir = Directory('${supportDir.path}/mushaf_pages/$mushafId');
    final fontsDir = Directory('${supportDir.path}/fonts');
    if (!await jsonDir.exists()) await jsonDir.create(recursive: true);
    if (requiresDiskFont && !await fontsDir.exists()) {
      await fontsDir.create(recursive: true);
    }

    var completed = 0;
    var failed = 0;
    var nextPage = 1;
    // Keep background pack concurrency modest + isolated from active reader HTTP client.
    const concurrency = 2;
    final downloadClient = createConfiguredHttpClient(maxConnections: 2);

    Future<void> worker() async {
      while (true) {
        if (isCancelled != null && isCancelled()) return;
        if (nextPage > totalPages) return;
        final page = nextPage++;

        final jFile = File('${jsonDir.path}/p$page.json');
        var pageOk = true;
        if (!await jFile.exists()) {
          final r2 = await _fetchR2PageJson(
            mushafId,
            page,
            client: downloadClient,
          );
          if (r2 != null) {
            await jFile.writeAsString(jsonEncode(r2));
          } else {
            pageOk = false;
          }
        }

        if (isCancelled != null && isCancelled()) return;
        if (requiresDiskFont) {
          final diskFileName = getDiskFontFileName(mushafId, page);
          final fontUrl = getFontUrl(mushafId, page, isDark: isDark);
          final fFile = File('${fontsDir.path}/$diskFileName');
          if (fontUrl != null && !await fFile.exists()) {
            final fontOk = await DynamicFontLoader.downloadFontToDiskOnly(
              diskFileName: diskFileName,
              url: fontUrl,
              client: downloadClient,
            );
            if (!fontOk) pageOk = false;
          }
        }

        if (pageOk) {
          completed++;
        } else {
          failed++;
        }
        onProgress?.call(completed + failed, totalPages);
      }
    }

    try {
      await Future.wait(List.generate(concurrency, (_) => worker()));
    } finally {
      downloadClient.close();
    }
    return (completed: completed, failed: failed);
  }

  Future<void> deleteOfflineMushaf(int mushafId) async {
    if (mushafId != 1 && mushafId != 19 && mushafId != 6) return;
    _memoryPageCache.removeWhere((k, _) => k.startsWith('$mushafId:'));
    if (kIsWeb) return;
    try {
      final totalPages = mushafTypeById(mushafId).pageCount;
      final supportDir = await getApplicationSupportDirectory();
      final jsonDir = Directory('${supportDir.path}/mushaf_pages/$mushafId');
      if (await jsonDir.exists()) {
        await jsonDir.delete(recursive: true);
      }
      if (mushafId == 1 || mushafId == 19) {
        final fontsDir = Directory('${supportDir.path}/fonts');
        if (await fontsDir.exists()) {
          for (var p = 1; p <= totalPages; p++) {
            final file =
                File('${fontsDir.path}/${getDiskFontFileName(mushafId, p)}');
            if (await file.exists()) {
              await file.delete();
            }
            if (mushafId == 19) {
              for (final legacyName in [
                'p$p-v4-light.ttf',
                'p$p-v4-dark.ttf',
              ]) {
                final legacyFile = File('${fontsDir.path}/$legacyName');
                if (await legacyFile.exists()) {
                  await legacyFile.delete();
                }
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Failed clearing offline mushaf $mushafId: $e');
    }
  }

  String getDiskFontFileName(int mushafId, int pageNumber) {
    if (mushafId == 19) return 'p$pageNumber-v4.ttf';
    return '${getFontFamily(mushafId, pageNumber)}.ttf';
  }

  String getFontFamily(
    int mushafId,
    int pageNumber, {
    bool isDark = false,
    bool v4Tajweed = false,
  }) {
    if (mushafId == 1) {
      return 'qcf_v2_p$pageNumber';
    } else if (mushafId == 2) {
      return 'qcf_v1_p$pageNumber';
    } else if (mushafId == 11 || mushafId == 21) {
      return 'Tajweed';
    } else if (mushafId == 19) {
      return 'p$pageNumber-v4-${v4Tajweed ? 'tajweed' : 'plain'}-${isDark ? 'dark' : 'light'}';
    } else if (mushafId == 3 || mushafId == 6 || mushafId == 7) {
      return 'IndoPakNastaleeq';
    } else {
      return 'UthmanicHafs';
    }
  }

  String? getFontUrl(int mushafId, int pageNumber, {bool isDark = false}) {
    if (mushafId == 1) {
      return 'https://verses.quran.foundation/fonts/quran/hafs/v2/ttf/p$pageNumber.ttf';
    } else if (mushafId == 2) {
      return 'https://verses.quran.foundation/fonts/quran/hafs/v1/ttf/p$pageNumber.ttf';
    } else if (mushafId == 11 || mushafId == 21) {
      return null;
    } else if (mushafId == 19) {
      return '$_r2CdnBaseUrl/fonts/qcf_v4_plain_light/p$pageNumber.ttf';
    } else if (mushafId == 6) {
      // Bundled static asset font (`IndoPakNastaleeq` in pubspec.yaml) — no network download.
      return null;
    } else if (mushafId == 3 || mushafId == 7) {
      return 'https://verses.quran.foundation/fonts/quran/hafs/nastaleeq/indopak/indopak-nastaleeq-waqf-lazim-v4.2.1.ttf';
    }
    return null;
  }

  Future<bool> loadFontForPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async {
    if (mushafId == qcfPackageMushafId || mushafId == 6) return true;
    final fontFamily = getFontFamily(
      mushafId,
      pageNumber,
      isDark: isDark,
      v4Tajweed: v4Tajweed,
    );
    final fontUrl = getFontUrl(mushafId, pageNumber, isDark: isDark);
    if (fontUrl == null) return true;

    final List<int>? cpalPalette0 = mushafId == 19
        ? switch ((v4Tajweed, isDark)) {
            (false, false) => DynamicFontLoader.v4PlainLightPalette,
            (false, true) => DynamicFontLoader.v4PlainDarkPalette,
            (true, false) => DynamicFontLoader.v4TajweedLightPalette,
            (true, true) => DynamicFontLoader.v4TajweedDarkPalette,
          }
        : null;

    return DynamicFontLoader.loadFont(
      fontFamily: fontFamily,
      url: fontUrl,
      diskFileName: getDiskFontFileName(mushafId, pageNumber),
      cpalPalette0: cpalPalette0,
    );
  }

  Future<MushafPageRange> lookupBySurah({
    required int mushafId,
    required int surahNumber,
  }) {
    return _lookupRange(
      mushafId: mushafId,
      cacheSuffix: 'surah:$surahNumber',
      query: {'chapter_number': surahNumber.toString()},
    );
  }

  Future<MushafPageRange> lookupByJuz({
    required int mushafId,
    required int juzNumber,
  }) {
    return _lookupRange(
      mushafId: mushafId,
      cacheSuffix: 'juz:$juzNumber',
      query: {'juz_number': juzNumber.toString()},
    );
  }

  Future<MushafPageRange> lookupByVerseRange({
    required int mushafId,
    required String fromVerseKey,
    required String toVerseKey,
  }) {
    return _lookupRange(
      mushafId: mushafId,
      cacheSuffix: 'verses:$fromVerseKey:$toVerseKey',
      query: {'from': fromVerseKey, 'to': toVerseKey},
    );
  }

  Future<MushafPageRange> _lookupRange({
    required int mushafId,
    required String cacheSuffix,
    required Map<String, String> query,
  }) async {
    if (visibleMushafTypeIds.contains(mushafId)) {
      if (cacheSuffix.startsWith('surah:')) {
        final surahNumber = int.parse(cacheSuffix.substring(6));
        final range = getMedinaSurahPageRange(surahNumber, mushafId: mushafId);
        return MushafPageRange(
          startPage: range.startPage,
          endPage: range.endPage,
        );
      } else if (cacheSuffix.startsWith('juz:')) {
        final juzNumber = int.parse(cacheSuffix.substring(4)).clamp(1, 30);
        final canonJuzStarts = getJuzStartPagesForMushaf(2);
        final canonStart = canonJuzStarts[juzNumber - 1];
        final canonEnd =
            juzNumber == 30 ? 604 : canonJuzStarts[juzNumber] - 1;
        final range = resolveMushafGoalDisplayRange(
          canonStart,
          canonEnd,
          activeMushafId: mushafId,
        );
        return MushafPageRange(
          startPage: range.startPage,
          endPage: range.targetPage,
        );
      } else if (cacheSuffix.startsWith('verses:')) {
        final parts = cacheSuffix.substring(7).split(':');
        if (parts.length >= 4) {
          final fromSurah = int.parse(parts[0]);
          final fromVerse = int.parse(parts[1]);
          final toSurah = int.parse(parts[2]);
          final toVerse = int.parse(parts[3]);
          final startPage = getMedinaMushafPageNumber(
            fromSurah,
            fromVerse,
            mushafId: mushafId,
          );
          final endPage = getMedinaMushafPageNumber(
            toSurah,
            toVerse,
            mushafId: mushafId,
          );
          return MushafPageRange(startPage: startPage, endPage: endPage);
        }
      }
    }

    final resolvedMushafId = _contentMushafId(mushafId);
    final cacheKey =
        '$_cachePrefix:lookup:$mushafId:$resolvedMushafId:$cacheSuffix';
    final cached = await _readCachedJson(cacheKey);
    if (cached != null) {
      return _parseRange(cached, mushafId);
    }

    final config = await _resolveConfig();
    final uri = _uri('/pages/lookup', {
      'mushaf': resolvedMushafId.toString(),
      ...query,
    }, config);
    final json = await _getJson(uri, config);
    await _writeCachedJson(cacheKey, json);
    return _parseRange(json, mushafId);
  }

  Future<String> fetchAyahRecitationUrl({
    required int recitationId,
    required String verseKey,
  }) async {
    final config = await _resolveConfig();
    try {
      final json = await _getJson(
        _uri('/quran/recitations/$recitationId', {
          'verse_key': verseKey,
          'fields': 'verse_key,url',
          'per_page': '1',
        }, config),
        config,
      );

      final audioFiles = json['audio_files'];
      if (audioFiles is List && audioFiles.isNotEmpty) {
        final matchingFile = audioFiles.cast<dynamic>().firstWhere((item) {
          return item is Map && item['verse_key']?.toString() == verseKey;
        }, orElse: () => audioFiles.first);

        if (matchingFile is Map && matchingFile['url'] != null) {
          return _normalizeAudioUrl(matchingFile['url'].toString());
        }
      }
    } catch (e) {
      debugPrint('Failed to fetch recitation for reciter $recitationId: $e');
    }

    // Use deterministic EveryAyah URL for supported reciters before falling back
    // to another reciter's voice.
    final parts = verseKey.split(':');
    if (parts.length == 2) {
      final reciter = kSupportedReciters.cast<ReciterOption?>().firstWhere(
        (r) => r?.id == recitationId,
        orElse: () => null,
      );
      if (reciter != null && reciter.everyAyahFolder.isNotEmpty) {
        final chapter = parts[0].padLeft(3, '0');
        final ayah = parts[1].padLeft(3, '0');
        return 'https://everyayah.com/data/${reciter.everyAyahFolder}/$chapter$ayah.mp3';
      }
    }

    // Fallback to Mishari Rashid Al-Afasy (ID 7) if the primary reciter fails or is empty
    if (recitationId != 7) {
      debugPrint('Falling back to Mishari Rashid al-Afasy (ID 7) for $verseKey');
      return fetchAyahRecitationUrl(recitationId: 7, verseKey: verseKey);
    }

    throw QuranFoundationException('No audio file found for $verseKey.');
  }

  Future<Map<String, dynamic>> fetchChapterRecitation({
    required int reciterId,
    required int chapterNumber,
  }) async {
    final config = await _resolveConfig();
    final json = await _getJson(
      _uri('/chapter_recitations/$reciterId/$chapterNumber', {
        'segments': 'true',
      }, config),
      config,
    );

    final audioFile = json['audio_file'];
    if (audioFile is! Map) {
      throw const QuranFoundationException('Invalid chapter recitation response.');
    }

    final audioUrl = audioFile['audio_url']?.toString() ?? '';
    final timestampsList = audioFile['timestamps'] as List?;
    
    // Parse timestamps list into a map of verseKey -> (timestampFrom, timestampTo)
    final timestampsMap = <String, Map<String, int>>{};
    if (timestampsList != null) {
      for (final item in timestampsList) {
        if (item is Map) {
          final vk = item['verse_key']?.toString();
          final rawFrom = item['timestamp_from'];
          final rawTo = item['timestamp_to'];
          final from = rawFrom is num
              ? rawFrom.round()
              : double.tryParse(rawFrom?.toString() ?? '')?.round();
          final to = rawTo is num
              ? rawTo.round()
              : double.tryParse(rawTo?.toString() ?? '')?.round();
          if (vk != null && from != null && to != null) {
            timestampsMap[vk] = {
              'from': from,
              'to': to,
            };
          }
        }
      }
    }

    return {
      'audio_url': _normalizeAudioUrl(audioUrl),
      'timestamps': timestampsMap,
    };
  }

  String _normalizeAudioUrl(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    if (url.startsWith('//')) return 'https:$url';
    final path = url.replaceFirst(RegExp(r'^/+'), '');
    return 'https://verses.quran.foundation/$path';
  }

  Uri _uri(
    String path,
    Map<String, String> query,
    _ResolvedQuranFoundationConfig config,
  ) {
    final base = config.contentBaseUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base$path').replace(queryParameters: query);
  }

  bool _isTokenExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return true;
      final payload = parts[1];
      var normalized = payload.replaceAll('-', '+').replaceAll('_', '/');
      switch (normalized.length % 4) {
        case 0:
          break;
        case 2:
          normalized += '==';
          break;
        case 3:
          normalized += '=';
          break;
        default:
          return true;
      }
      final decoded = utf8.decode(base64.decode(normalized));
      final map = jsonDecode(decoded);
      if (map is Map && map.containsKey('exp')) {
        final exp = map['exp'] as int;
        final expiryDate = DateTime.fromMillisecondsSinceEpoch(exp * 1000);
        return DateTime.now()
            .add(const Duration(minutes: 5))
            .isAfter(expiryDate);
      }
    } catch (_) {
      return true;
    }
    return true;
  }

  Future<String> _fetchJwtToken(_ResolvedQuranFoundationConfig config) async {
    final authUrl = config.authBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$authUrl/oauth2/token');
    final credentials = base64Encode(
      utf8.encode('${config.clientId}:${config.authToken}'),
    );

    final response = await _client
        .post(
          uri,
          headers: {
            'accept': 'application/json',
            'content-type': 'application/x-www-form-urlencoded',
            'authorization': 'Basic $credentials',
          },
          body: {'grant_type': 'client_credentials', 'scope': 'content'},
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw QuranFoundationException(
        'Failed to obtain Quran Foundation access token (${response.statusCode}): ${response.body}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic> &&
        decoded.containsKey('access_token')) {
      final token = decoded['access_token'] as String;
      if (token.isNotEmpty) {
        return token;
      }
    }
    throw const QuranFoundationException(
      'Invalid token response from Quran Foundation.',
    );
  }

  Future<String> _getOrFetchToken(_ResolvedQuranFoundationConfig config) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cacheKey = '$_cachePrefix:access_token:${config.clientId}';
      final cachedToken = prefs.getString(cacheKey);

      if (cachedToken != null && !_isTokenExpired(cachedToken)) {
        return cachedToken;
      }

      final token = await _fetchJwtToken(config);
      await prefs.setString(cacheKey, token);
      return token;
    } catch (e) {
      debugPrint('Error getting or fetching Quran Foundation token: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _getJson(
    Uri uri,
    _ResolvedQuranFoundationConfig config,
  ) async {
    if (!config.isConfigured) {
      throw const QuranFoundationException(
        'Quran Foundation credentials are missing. Build with QURAN_FOUNDATION_CLIENT_ID and QURAN_FOUNDATION_AUTH_TOKEN.',
      );
    }

    final token = await _getOrFetchToken(config);

    var response = await _client
        .get(
          uri,
          headers: {
            'accept': 'application/json',
            'x-client-id': config.clientId,
            'x-auth-token': token,
          },
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode == 401 ||
        (response.statusCode == 400 &&
            response.body.contains('invalid_token'))) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final cacheKey = '$_cachePrefix:access_token:${config.clientId}';
        await prefs.remove(cacheKey);

        final newToken = await _getOrFetchToken(config);
        response = await _client
            .get(
              uri,
              headers: {
                'accept': 'application/json',
                'x-client-id': config.clientId,
                'x-auth-token': newToken,
              },
            )
            .timeout(const Duration(seconds: 12));
      } catch (retryError) {
        debugPrint('Retry token fetch failed: $retryError');
      }
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw QuranFoundationException(
        'Quran Foundation request failed (${response.statusCode}) for ${uri.path}. ${response.body}',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    throw const QuranFoundationException(
      'Quran Foundation returned an unexpected response.',
    );
  }

  Future<_ResolvedQuranFoundationConfig> _resolveConfig() async {
    if (QuranFoundationConfig.isConfigured) {
      return _ResolvedQuranFoundationConfig(
        contentBaseUrl: _resolveContentBaseUrl(
          QuranFoundationConfig.contentBaseUrl,
          QuranFoundationConfig.authBaseUrl,
        ),
        authBaseUrl: QuranFoundationConfig.authBaseUrl,
        clientId: QuranFoundationConfig.clientId,
        authToken: QuranFoundationConfig.authToken,
      );
    }

    final localEnv = await _readLocalEnv();
    final resolvedAuthBaseUrl =
        localEnv['QURAN_FOUNDATION_AUTH_BASE_URL'] ??
        localEnv['QURAN_FOUNDATION_BASE_URL'] ??
        QuranFoundationConfig.authBaseUrl;

    return _ResolvedQuranFoundationConfig(
      contentBaseUrl: _resolveContentBaseUrl(
        localEnv['QURAN_FOUNDATION_CONTENT_BASE_URL'] ??
            QuranFoundationConfig.contentBaseUrl,
        resolvedAuthBaseUrl,
      ),
      authBaseUrl: resolvedAuthBaseUrl,
      clientId:
          localEnv['QURAN_FOUNDATION_CLIENT_ID'] ??
          QuranFoundationConfig.clientId,
      authToken:
          localEnv['QURAN_FOUNDATION_AUTH_TOKEN'] ??
          QuranFoundationConfig.authToken,
    );
  }

  String _resolveContentBaseUrl(String configuredContentUrl, String authUrl) {
    final configured = configuredContentUrl.trim();
    final isPrelive = authUrl.toLowerCase().contains('prelive');
    if (isPrelive &&
        (configured.isEmpty ||
            configured == QuranFoundationConfig.liveContentBaseUrl)) {
      return QuranFoundationConfig.preliveContentBaseUrl;
    }
    if (configured.isNotEmpty) return configured;
    return QuranFoundationConfig.liveContentBaseUrl;
  }

  Future<Map<String, String>> _readLocalEnv() async {
    if (kIsWeb) return const {};
    try {
      final file = File('.env');
      if (!await file.exists()) return const {};
      final content = await file.readAsString();
      final values = <String, String>{};
      for (final line in const LineSplitter().convert(content)) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
        final separator = trimmed.indexOf('=');
        if (separator <= 0) continue;
        final key = trimmed.substring(0, separator).trim();
        final value = trimmed.substring(separator + 1).trim();
        values[key] = value;
      }
      return values;
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, dynamic>?> _readDiskPageJson(
    int mushafId,
    int safePage,
  ) async {
    if (kIsWeb) return null;
    try {
      final supportDir = await getApplicationSupportDirectory();
      final file = File(
        '${supportDir.path}/mushaf_pages/$mushafId/p$safePage.json',
      );
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDiskPageJson(
    int mushafId,
    int safePage,
    Map<String, dynamic> json,
  ) async {
    if (kIsWeb) {
      final resolvedMushafId = _contentMushafId(mushafId);
      await _writeCachedJson(
        '$_cachePrefix:page:$mushafId:$resolvedMushafId:$safePage',
        json,
      );
      return;
    }
    try {
      final supportDir = await getApplicationSupportDirectory();
      final dir = Directory('${supportDir.path}/mushaf_pages/$mushafId');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File('${dir.path}/p$safePage.json');
      await file.writeAsString(jsonEncode(json));
    } catch (error) {
      debugPrint('Mushaf disk cache write failed: $error');
    }
  }

  Future<Map<String, dynamic>?> _readCachedJson(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached = prefs.getString(key);
      if (cached == null || cached.isEmpty) return null;
      final decoded = jsonDecode(cached);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (error) {
      debugPrint('Mushaf cache read failed: $error');
      return null;
    }
  }

  Future<void> _writeCachedJson(String key, Map<String, dynamic> json) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(json));
    } catch (error) {
      debugPrint('Mushaf cache write failed: $error');
    }
  }

  MushafPage _parsePage(
    Map<String, dynamic> json, {
    required int mushafId,
    required int pageNumber,
  }) {
    final rawVerses = _verseList(json);
    final verses = <MushafVerse>[];
    final allWords = <MushafWord>[];

    for (final rawVerse in rawVerses) {
      if (rawVerse is! Map) continue;
      final verseMap = Map<String, dynamic>.from(rawVerse);
      final verseKey = _stringValue(verseMap, ['verse_key', 'verseKey', 'key']);
      final parts = verseKey.split(':');
      final surahId = parts.isNotEmpty
          ? parts.first
          : _stringValue(verseMap, ['chapter_id', 'surah_id', 'chapterNumber']);
      final verseId = parts.length > 1
          ? parts.last
          : _stringValue(verseMap, ['verse_number', 'verse_id', 'id']);
      final rawWords = _wordList(verseMap);
      final textUthmaniTajweed = mushafId == 11
          ? _stringValue(verseMap, ['text_uthmani_tajweed'])
          : '';
      if (kDebugMode &&
          mushafId == 11 &&
          textUthmaniTajweed.isNotEmpty) {
        _debugTajweedText(mushafId, verseKey, textUthmaniTajweed);
      }
      final tajweedWordParts = textUthmaniTajweed.trim().isNotEmpty
          ? _parseTajweedWordParts(textUthmaniTajweed, mushafId)
          : const <List<MushafTajweedPart>>[];
      final words = <MushafWord>[];
      var wordIndex = 0;

      for (final rawWord in rawWords) {
        if (rawWord is! Map) continue;
        final wordMap = Map<String, dynamic>.from(rawWord);
        final text = _wordText(wordMap, mushafId);
        if (text.trim().isEmpty) continue;
        final wordVerseKey =
            _stringValue(wordMap, ['verse_key', 'verseKey']) == ''
            ? verseKey
            : _stringValue(wordMap, ['verse_key', 'verseKey']);

        final position =
            _intValue(wordMap, [
              'position',
              'word_number',
              'wordNumber',
              'position_in_verse',
            ]) ??
            0;

        List<MushafTajweedPart> tajweedParts =
            wordIndex < tajweedWordParts.length
            ? tajweedWordParts[wordIndex]
            : const <MushafTajweedPart>[];
        wordIndex++;

        if (kDebugMode && mushafId == 11 && verseKey == '1:7') {
          _debugCleanTajweedParts(mushafId, wordVerseKey, text, tajweedParts);
        }

        final word = MushafWord(
          text: text,
          verseKey: wordVerseKey,
          lineNumber:
              _intValue(wordMap, [
                'line_number',
                'lineNumber',
                'page_line',
                'line',
              ]) ??
              _intValue(verseMap, ['line_number', 'lineNumber', 'page_line']) ??
              1,
          position: position,
          tajweedParts: tajweedParts,
        );
        words.add(word);
        allWords.add(word);
      }

      verses.add(
        MushafVerse(
          verseKey: verseKey,
          surahId: surahId,
          verseId: verseId,
          words: words,
        ),
      );
    }

    final grouped = <int, List<MushafWord>>{};
    for (final word in allWords) {
      grouped.putIfAbsent(word.lineNumber, () => []).add(word);
    }
    final lines = grouped.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    if (rawVerses.isEmpty || allWords.isEmpty) {
      throw QuranFoundationException(
        _pageParseErrorMessage(json, rawVerses.length, allWords.length),
      );
    }

    return MushafPage(
      mushafId: mushafId,
      pageNumber: pageNumber,
      verses: verses,
      lines: lines.map((entry) => entry.value).toList(),
    );
  }

  MushafPageRange _parseRange(Map<String, dynamic> json, int mushafId) {
    final candidates = [
      json['pages'],
      json['data']?['pages'],
      json['page'],
      json['data']?['page'],
      json['pages_range'],
      json['data']?['pages_range'],
    ];
    final pages = <int>[];

    for (final candidate in candidates) {
      if (candidate is List) {
        pages.addAll(
          candidate.map((item) => int.tryParse(item.toString()) ?? 0),
        );
      } else if (candidate is Map) {
        final map = Map<String, dynamic>.from(candidate);
        pages.addAll(
          [
            _intValue(map, ['from', 'start', 'first', 'start_page']),
            _intValue(map, ['to', 'end', 'last', 'end_page']),
          ].whereType<int>(),
        );
      } else if (candidate != null) {
        final page = int.tryParse(candidate.toString());
        if (page != null) pages.add(page);
      }
    }

    final dataMap = _asMap(json['data']);
    final start =
        _intValue(json, ['from', 'start', 'first', 'start_page']) ??
        _intValue(dataMap, ['from', 'start', 'first', 'start_page']);
    final end =
        _intValue(json, ['to', 'end', 'last', 'end_page']) ??
        _intValue(dataMap, ['to', 'end', 'last', 'end_page']);

    if (start != null) pages.add(start);
    if (end != null) pages.add(end);
    pages.removeWhere((page) => page < 1);
    if (pages.isEmpty) {
      throw const QuranFoundationException(
        'Could not determine Mushaf page range from Quran Foundation response.',
      );
    }

    pages.sort();
    final pageCount = mushafTypeById(mushafId).pageCount;
    return MushafPageRange(
      startPage: _clampInt(pages.first, 1, pageCount),
      endPage: _clampInt(pages.last, 1, pageCount),
    );
  }

  List<dynamic> _asList(dynamic value) {
    if (value is List) return value;
    return const [];
  }

  List<dynamic> _verseList(Map<String, dynamic> json) {
    final data = json['data'];
    for (final candidate in [
      json['verses'],
      data is Map ? data['verses'] : null,
      data is List ? data : null,
      json['results'],
      data is Map ? data['results'] : null,
    ]) {
      final list = _asList(candidate);
      if (list.isNotEmpty) return list;
    }
    return const [];
  }

  List<dynamic> _wordList(Map<String, dynamic> verseMap) {
    final data = verseMap['data'];
    for (final candidate in [
      verseMap['words'],
      data is Map ? data['words'] : null,
      verseMap['word'],
      verseMap['words_data'],
      verseMap['word_data'],
    ]) {
      final list = _asList(candidate);
      if (list.isNotEmpty) return list;
    }
    return const [];
  }

  String _pageParseErrorMessage(
    Map<String, dynamic> json,
    int verseCount,
    int wordCount,
  ) {
    final rootKeys = json.keys.take(12).join(', ');
    final data = json['data'];
    final dataKeys = data is Map
        ? Map<String, dynamic>.from(data).keys.take(12).join(', ')
        : data is List
        ? 'list(${data.length})'
        : data.runtimeType.toString();
    return 'Quran Foundation page response had $verseCount verses and $wordCount readable words. Root keys: [$rootKeys]. Data: [$dataKeys].';
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return const {};
  }

  List<List<MushafTajweedPart>> _parseTajweedWordParts(
    String html,
    int mushafId,
  ) {
    final words = <List<MushafTajweedPart>>[];
    var currentWord = <MushafTajweedPart>[];
    var buffer = StringBuffer();
    var bufferClass = '';
    final classStack = <String>[];

    String activeClass() => classStack.isEmpty ? '' : classStack.last;

    void flushBuffer() {
      if (buffer.isEmpty) return;
      currentWord.add(
        MushafTajweedPart(
          text: _normalizeUthmaniGlyphs(
            _decodeHtmlEntities(buffer.toString()),
            stripAnnotationMarks: false,
          ),
          className: bufferClass,
        ),
      );
      buffer = StringBuffer();
    }

    void finishWord() {
      flushBuffer();
      final adjusted = _adjustWordTajweedParts(currentWord);
      adjusted.removeWhere(_shouldDropTajweedPart);
      if (adjusted.isNotEmpty) words.add(adjusted);
      currentWord = <MushafTajweedPart>[];
    }

    void appendVisibleText(String text) {
      for (final rune in text.runes) {
        final char = String.fromCharCode(rune);
        if (char.trim().isEmpty) {
          finishWord();
          continue;
        }

        final nextClass = activeClass();
        if (buffer.isNotEmpty && bufferClass != nextClass) {
          flushBuffer();
        }
        bufferClass = nextClass;
        buffer.write(char);
      }
    }

    var index = 0;
    while (index < html.length) {
      final tagStart = html.indexOf('<', index);
      if (tagStart == -1) {
        appendVisibleText(html.substring(index));
        break;
      }

      if (tagStart > index) {
        appendVisibleText(html.substring(index, tagStart));
      }

      final tagEnd = html.indexOf('>', tagStart + 1);
      if (tagEnd == -1) {
        break;
      }

      final tag = html.substring(tagStart + 1, tagEnd).trim();
      final lowerTag = tag.toLowerCase();
      if (lowerTag.startsWith('/')) {
        if (classStack.isNotEmpty) classStack.removeLast();
      } else if (!lowerTag.startsWith('img') && !lowerTag.endsWith('/')) {
        final className = _extractHtmlClass(tag);
        classStack.add(className.isEmpty ? activeClass() : className);
      }

      index = tagEnd + 1;
    }

    finishWord();
    return words;
  }

  String _extractHtmlClass(String tag) {
    final match = RegExp(r'''class\s*=\s*["']?([^"'>\s]+)''').firstMatch(tag);
    if (match != null) return match.group(1) ?? '';

    final tagName = tag.split(RegExp(r'\s+')).first.toLowerCase();
    const structuralTags = {'span', 'b', 'i', 'u', 'strong', 'em', 'font'};
    return structuralTags.contains(tagName) ? '' : tagName;
  }

  String _decodeHtmlEntities(String value) {
    return value
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&thinsp;', ' ')
        .replaceAll('&zwj;', '\u200d')
        .replaceAll('&zwnj;', '\u200c')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (match) {
          final codePoint = int.tryParse(match.group(1)!, radix: 16);
          return codePoint == null
              ? match.group(0)!
              : String.fromCharCode(codePoint);
        })
        .replaceAllMapped(RegExp(r'&#([0-9]+);'), (match) {
          final codePoint = int.tryParse(match.group(1)!);
          return codePoint == null
              ? match.group(0)!
              : String.fromCharCode(codePoint);
        });
  }

  String _normalizeUthmaniGlyphs(
    String text, {
    bool stripAnnotationMarks = false,
  }) {
    var normalized = text
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'\S+\.png', caseSensitive: false), '')
        // Replace U+06DF first, then strip the Uthmani annotation marks that
        // some fallback fonts render as heavy black dots in Tajweed text.
        // U+0670 is dagger/superscript alif; it can look like a black drop
        // with the fallback font used by the color Tajweed path.
        .replaceAll('\u06df', '\u06e1')
        .replaceAll('\u0672', '\u0670')
        .replaceAll(
          '\u06ed',
          '\u06e2',
        ) // Fix floating Iqlab meem in UthmanicHafs font
        .replaceAll('هَٰٓ', 'هَـٰٓ') // Fix floating dagger alif on Haa ulaa
        .replaceAll('قَىٰ', 'قَـىٰ'); // Fix floating dagger alif on alqa

    if (stripAnnotationMarks) {
      normalized = _stripTajweedAnnotationMarks(normalized);
    }

    return normalized;
  }

  String _stripTajweedAnnotationMarks(String text) {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final isQuranicAnnotation =
          (rune >= 0x0610 && rune <= 0x061A) ||
          (rune >= 0x06D6 && rune <= 0x06ED);
      final isDotLikeCombiningMark =
          rune == 0x0653 || rune == 0x0656 || rune == 0x0657 || rune == 0x065F;
      final isTatweelCarrier = rune == 0x0640;
      if (isQuranicAnnotation || isDotLikeCombiningMark || isTatweelCarrier) {
        continue;
      }
      buffer.writeCharCode(rune);
    }
    return buffer.toString();
  }

  bool _shouldDropTajweedPart(MushafTajweedPart part) {
    if (part.text.trim().isEmpty) return true;
    var hasBaseGlyph = false;
    for (final rune in part.text.runes) {
      final isArabicLetter =
          (rune >= 0x0620 && rune <= 0x064A) ||
          (rune >= 0x066E && rune <= 0x06D3) ||
          rune == 0x06FA ||
          rune == 0x06FB ||
          rune == 0x06FC ||
          rune == 0x06FF;
      final isArabicIndicDigit =
          (rune >= 0x0660 && rune <= 0x0669) ||
          (rune >= 0x06F0 && rune <= 0x06F9);
      if (isArabicLetter || isArabicIndicDigit) {
        hasBaseGlyph = true;
        break;
      }
    }
    return !hasBaseGlyph;
  }

  String _wordText(Map<String, dynamic> map, int mushafId) {
    if (mushafId == 6 || mushafId == 7) {
      // Bypass _normalizeUthmaniGlyphs so IndoPak waqf/diacritic marks (U+06D6..U+06ED, etc.) are preserved intact.
      return _stringValue(map, [
        'text_indopak_nastaleeq',
        'text_indopak',
        'text',
        'text_uthmani',
      ]);
    }

    final text = () {
      if (mushafId == 1) {
        return _stringValue(map, [
          'code_v2',
          'code',
          'text_qpc_hafs',
          'text_uthmani',
          'text',
        ]);
      } else if (mushafId == 2) {
        return _stringValue(map, [
          'code_v1',
          'code',
          'code_v2',
          'text_qpc_hafs',
          'text_uthmani',
          'text',
        ]);
      } else if (mushafId == 19) {
        return _stringValue(map, [
          'code_v2',
          'code',
          'code_v1',
          'text_qpc_hafs',
          'text_uthmani',
          'text',
        ]);
      } else if (mushafId == 11) {
        return _stringValue(map, [
          'text_uthmani',
          'text',
          'code_v2',
          'code_v1',
        ]);
      } else if (mushafId == 3) {
        return _stringValue(map, ['text_indopak', 'text_uthmani', 'text']);
      } else {
        return _stringValue(map, ['text_qpc_hafs', 'text_uthmani', 'text']);
      }
    }();

    return _normalizeUthmaniGlyphs(text);
  }

  void _debugTajweedText(int mushafId, String verseKey, String html) {
    final visible = _decodeHtmlEntities(
      html.replaceAll(RegExp(r'<[^>]*>'), ' '),
    );
    final suspicious = visible.runes.where((rune) {
      return (rune >= 0x0610 && rune <= 0x061A) ||
          (rune >= 0x06D6 && rune <= 0x06ED) ||
          rune == 0x0670 ||
          rune == 0x0640 ||
          rune == 0x25CF ||
          rune == 0x2022;
    }).toSet();
    if (suspicious.isEmpty &&
        !html.contains('.png') &&
        !html.contains('<img')) {
      return;
    }
    final codePoints = suspicious
        .map(
          (rune) => 'U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}',
        )
        .join(', ');
    debugPrint(
      'Mushaf $mushafId tajweed inspect $verseKey: $codePoints '
      'raw="${html.length > 220 ? '${html.substring(0, 220)}...' : html}"',
    );
  }

  void _debugCleanTajweedParts(
    int mushafId,
    String verseKey,
    String fallbackWordText,
    List<MushafTajweedPart> parts,
  ) {
    if (verseKey != '1:7') return;
    final partsSummary = parts.isEmpty
        ? 'no tajweed parts'
        : parts
              .map((part) {
                final className = part.className.isEmpty
                    ? 'plain'
                    : part.className;
                return '$className="${part.text}" [${_debugCodePoints(part.text)}]';
              })
              .join(' | ');
    debugPrint(
      'TAJWEED CLEAN mushaf=$mushafId 1:7 fallback="$fallbackWordText" '
      'fallbackCodePoints=[${_debugCodePoints(fallbackWordText)}] '
      'parts=$partsSummary',
    );
  }

  String _debugCodePoints(String text) {
    if (text.isEmpty) return 'empty';
    return text.runes
        .map(
          (rune) => 'U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}',
        )
        .join(' ');
  }

  String _stringValue(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }
    return '';
  }

  int? _intValue(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final value = map[key];
      final parsed = int.tryParse(value?.toString() ?? '');
      if (parsed != null) return parsed;
    }
    return null;
  }

  bool _isArabicCombiningMark(int rune) {
    return (rune >= 0x0610 && rune <= 0x061A) ||
        (rune >= 0x064B && rune <= 0x065F) ||
        rune == 0x0670 ||
        (rune >= 0x06D6 && rune <= 0x06DC) ||
        (rune >= 0x06DF && rune <= 0x06E4) ||
        (rune >= 0x06E7 && rune <= 0x06E8) ||
        (rune >= 0x06EA && rune <= 0x06ED);
  }

  List<MushafTajweedPart> _adjustWordTajweedParts(
    List<MushafTajweedPart> parts,
  ) {
    final adjusted = <MushafTajweedPart>[];
    for (final part in parts) {
      adjusted.add(
        MushafTajweedPart(text: part.text, className: part.className),
      );
    }

    for (int i = 1; i < adjusted.length; i++) {
      final current = adjusted[i];
      final currentRunes = current.text.runes.toList();
      if (currentRunes.isEmpty) continue;

      // Check if current part contains only combining marks
      bool onlyCombining = true;
      for (final rune in currentRunes) {
        if (!_isArabicCombiningMark(rune)) {
          onlyCombining = false;
          break;
        }
      }

      if (onlyCombining) {
        // Find a preceding part that has a base character
        int prevIdx = i - 1;
        while (prevIdx >= 0 &&
            adjusted[prevIdx].text.runes.every(_isArabicCombiningMark)) {
          prevIdx--;
        }

        if (prevIdx >= 0) {
          final prevPart = adjusted[prevIdx];
          final prevRunes = prevPart.text.runes.toList();

          // Scan from the end of prevRunes to find the last base character
          int lastBaseIdx = -1;
          for (int r = prevRunes.length - 1; r >= 0; r--) {
            if (!_isArabicCombiningMark(prevRunes[r])) {
              lastBaseIdx = r;
              break;
            }
          }

          if (lastBaseIdx >= 0) {
            // Extract the suffix starting from the last base character
            final prefixRunes = prevRunes.sublist(0, lastBaseIdx);
            final suffixRunes = prevRunes.sublist(lastBaseIdx);

            adjusted[prevIdx] = MushafTajweedPart(
              text: String.fromCharCodes(prefixRunes),
              className: prevPart.className,
            );
            adjusted[i] = MushafTajweedPart(
              text: String.fromCharCodes(suffixRunes) + current.text,
              className: current.className,
            );
          }
        }
      }
    }

    // Filter out empty parts
    return adjusted.where((p) => p.text.isNotEmpty).toList();
  }
}

int _clampInt(int value, int min, int max) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

class DynamicFontLoader {
  static final Set<String> _loadedFonts = {};
  static final Map<String, Future<bool>> _inFlightLoads = {};
  static final Map<String, String> _fontStages = {};
  static final http.Client _sharedClient =
      QuranFoundationRepository.createConfiguredHttpClient(maxConnections: 4);

  @visibleForTesting
  static Future<void> Function(String fontFamily, ByteData fontData)?
      registerFontOverride;

  @visibleForTesting
  static Future<Directory> Function()? supportDirOverride;

  @visibleForTesting
  static void resetForTest() {
    _loadedFonts.clear();
    _inFlightLoads.clear();
    _fontStages.clear();
    registerFontOverride = null;
    supportDirOverride = null;
  }

  static Future<void> _registerFontBytes(String fontFamily, ByteData fontData) {
    final override = registerFontOverride;
    if (override != null) {
      return override(fontFamily, fontData);
    }
    final fontLoader = FontLoader(fontFamily);
    fontLoader.addFont(Future.value(fontData));
    return fontLoader.load();
  }

  static Future<Directory> _getSupportDir() {
    final override = supportDirOverride;
    if (override != null) return override();
    return getApplicationSupportDirectory();
  }

  static const Set<String> _bundledStaticFonts = {
    'IndoPakNastaleeq',
    'Tajweed',
    'UthmanicHafs',
  };

  static bool isFontLoaded(String fontFamily) =>
      _bundledStaticFonts.contains(fontFamily) ||
      _loadedFonts.contains(fontFamily);

  static String? lastFontStage(String fontFamily) => _fontStages[fontFamily];

  static const int _tagColr = 0x434F4C52; // 'COLR'
  static const int _tagCpal = 0x4350414C; // 'CPAL'
  static const int _tagHead = 0x68656164; // 'head'

  /// Strips OpenType color font tables (`COLR`, `CPAL`) from an SFNT font so
  /// Android Impeller's runtime `FontLoader` renders the complete monochrome
  /// `glyf` outlines without deadlocking on color-font decoding.
  static Uint8List stripColorFontTables(Uint8List data) {
    if (data.length < 12) return data;
    final view = ByteData.sublistView(data);
    final sfntVersion = view.getUint32(0, Endian.big);
    if (sfntVersion != 0x00010000 && sfntVersion != 0x4F54544F) {
      return data;
    }
    final numTables = view.getUint16(4, Endian.big);
    if (numTables == 0 || data.length < 12 + numTables * 16) {
      return data;
    }

    var hasColorTables = false;
    final kept = <({int tag, int checkSum, int offset, int length})>[];
    for (var i = 0; i < numTables; i++) {
      final recOffset = 12 + i * 16;
      final tag = view.getUint32(recOffset, Endian.big);
      final checkSum = view.getUint32(recOffset + 4, Endian.big);
      final offset = view.getUint32(recOffset + 8, Endian.big);
      final length = view.getUint32(recOffset + 12, Endian.big);
      if (offset > data.length || length > data.length - offset) {
        return data;
      }
      if (tag == _tagColr || tag == _tagCpal) {
        hasColorTables = true;
        continue;
      }
      kept.add((tag: tag, checkSum: checkSum, offset: offset, length: length));
    }

    if (!hasColorTables || kept.isEmpty) {
      return data;
    }

    kept.sort((a, b) => a.tag.compareTo(b.tag));

    final n = kept.length;
    final maxPow2 = 1 << (n.bitLength - 1);
    final searchRange = maxPow2 * 16;
    final entrySelector = maxPow2.bitLength - 1;
    final rangeShift = n * 16 - searchRange;

    final headerSize = 12 + n * 16;
    var totalSize = headerSize;
    for (final rec in kept) {
      totalSize += (rec.length + 3) & ~3;
    }

    final out = Uint8List(totalSize);
    final outView = ByteData.sublistView(out);
    outView.setUint32(0, sfntVersion, Endian.big);
    outView.setUint16(4, n, Endian.big);
    outView.setUint16(6, searchRange, Endian.big);
    outView.setUint16(8, entrySelector, Endian.big);
    outView.setUint16(10, rangeShift, Endian.big);

    int? headOffset;
    var writeOffset = headerSize;
    for (var i = 0; i < n; i++) {
      final rec = kept[i];
      out.setRange(writeOffset, writeOffset + rec.length, data, rec.offset);
      if (rec.tag == _tagHead && rec.length >= 12) {
        headOffset = writeOffset;
        outView.setUint32(writeOffset + 8, 0, Endian.big);
      }

      final paddedLen = (rec.length + 3) & ~3;
      var tableSum = 0;
      for (var pos = 0; pos < paddedLen; pos += 4) {
        tableSum =
            (tableSum + outView.getUint32(writeOffset + pos, Endian.big)) &
            0xFFFFFFFF;
      }

      final recOut = 12 + i * 16;
      outView.setUint32(recOut, rec.tag, Endian.big);
      outView.setUint32(recOut + 4, tableSum, Endian.big);
      outView.setUint32(recOut + 8, writeOffset, Endian.big);
      outView.setUint32(recOut + 12, rec.length, Endian.big);

      writeOffset += paddedLen;
    }

    if (headOffset != null) {
      var totalSum = 0;
      for (var pos = 0; pos < totalSize; pos += 4) {
        totalSum = (totalSum + outView.getUint32(pos, Endian.big)) & 0xFFFFFFFF;
      }
      final adjustment = (0xB1B0AFBA - totalSum) & 0xFFFFFFFF;
      outView.setUint32(headOffset + 8, adjustment, Endian.big);
    }

    return out;
  }

  static const List<int> v4PlainLightPalette = [
    0xFF020617,
    0xFF020617,
    0xFF020617,
    0xFF020617,
    0xFF020617,
    0xFF020617,
    0xFF020617,
    0xFF020617,
    0xFF020617,
    0xFF020617,
    0xFF0E5A4A,
    0xFF8A6530,
    0xFFEAF2EE,
    0xFF020617,
    0xFF020617,
    0xFF020617,
  ];

  static const List<int> v4PlainDarkPalette = [
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFF5CD6C1,
    0xFFF0B94E,
    0xFF1E2924,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFF8FAFC,
  ];

  static const List<int> v4TajweedLightPalette = [
    0xFF020617,
    0xFF9E988E,
    0xFF9E988E,
    0xFFA11D2D,
    0xFFC93B3B,
    0xFFC93B3B,
    0xFF2B8A3E,
    0xFF020617,
    0xFF3B66A8,
    0xFFC93B3B,
    0xFF0E5A4A,
    0xFF8A6530,
    0xFFEAF2EE,
    0xFF020617,
    0xFF020617,
    0xFF9E988E,
  ];

  static const List<int> v4TajweedDarkPalette = [
    0xFFF8FAFC,
    0xFFA8A49A,
    0xFFA8A49A,
    0xFFFF9494,
    0xFFF27D7D,
    0xFFF27D7D,
    0xFF7EE07E,
    0xFFF8FAFC,
    0xFF8CB4F0,
    0xFFF27D7D,
    0xFF5CD6C1,
    0xFFF0B94E,
    0xFF1E2924,
    0xFFF8FAFC,
    0xFFF8FAFC,
    0xFFA8A49A,
  ];

  /// Patches `CPAL` palette 0 BGRA color entries in an SFNT font in-memory,
  /// updating the `CPAL` table checksum and `head.checkSumAdjustment`.
  static Uint8List patchCpalPalette0(Uint8List data, List<int> argbColors) {
    if (data.length < 12 || argbColors.isEmpty) return data;
    final view = ByteData.sublistView(data);
    final sfntVersion = view.getUint32(0, Endian.big);
    if (sfntVersion != 0x00010000 && sfntVersion != 0x4F54544F) {
      return data;
    }
    final numTables = view.getUint16(4, Endian.big);
    if (numTables == 0 || data.length < 12 + numTables * 16) {
      return data;
    }

    int? cpalRecOffset;
    int cpalOffset = 0;
    int cpalLength = 0;
    int? headOffset;
    int headLength = 0;

    for (var i = 0; i < numTables; i++) {
      final recOffset = 12 + i * 16;
      final tag = view.getUint32(recOffset, Endian.big);
      final offset = view.getUint32(recOffset + 8, Endian.big);
      final length = view.getUint32(recOffset + 12, Endian.big);
      if (offset > data.length || length > data.length - offset) {
        return data;
      }
      if (tag == _tagCpal) {
        cpalRecOffset = recOffset;
        cpalOffset = offset;
        cpalLength = length;
      } else if (tag == _tagHead) {
        headOffset = offset;
        headLength = length;
      }
    }

    if (cpalRecOffset == null || cpalLength < 12) {
      return data;
    }

    final numPaletteEntries = view.getUint16(cpalOffset + 2, Endian.big);
    final numPalettes = view.getUint16(cpalOffset + 4, Endian.big);
    final numColorRecords = view.getUint16(cpalOffset + 6, Endian.big);
    final firstColorRecordOffset = view.getUint32(cpalOffset + 8, Endian.big);

    if (numPalettes == 0 ||
        numPaletteEntries == 0 ||
        numColorRecords < numPaletteEntries ||
        firstColorRecordOffset > cpalLength) {
      return data;
    }

    final count = numPaletteEntries < argbColors.length
        ? numPaletteEntries
        : argbColors.length;
    if (count * 4 > cpalLength - firstColorRecordOffset) {
      return data;
    }

    final out = Uint8List.fromList(data);
    final outView = ByteData.sublistView(out);
    final recordsStart = cpalOffset + firstColorRecordOffset;
    for (var i = 0; i < count; i++) {
      final argb = argbColors[i];
      final p = recordsStart + i * 4;
      out[p] = argb & 0xFF; // B
      out[p + 1] = (argb >> 8) & 0xFF; // G
      out[p + 2] = (argb >> 16) & 0xFF; // R
      out[p + 3] = (argb >> 24) & 0xFF; // A
    }

    var cpalSum = 0;
    final fullCpalWords = cpalLength & ~3;
    for (var pos = 0; pos < fullCpalWords; pos += 4) {
      cpalSum =
          (cpalSum + outView.getUint32(cpalOffset + pos, Endian.big)) &
          0xFFFFFFFF;
    }
    final cpalRem = cpalLength - fullCpalWords;
    if (cpalRem > 0) {
      var tail = 0;
      for (var k = 0; k < cpalRem; k++) {
        tail |= out[cpalOffset + fullCpalWords + k] << (24 - k * 8);
      }
      cpalSum = (cpalSum + tail) & 0xFFFFFFFF;
    }
    outView.setUint32(cpalRecOffset + 4, cpalSum, Endian.big);

    if (headOffset != null && headLength >= 12) {
      outView.setUint32(headOffset + 8, 0, Endian.big);
      var totalSum = 0;
      final fullFileWords = out.length & ~3;
      for (var pos = 0; pos < fullFileWords; pos += 4) {
        totalSum = (totalSum + outView.getUint32(pos, Endian.big)) & 0xFFFFFFFF;
      }
      final fileRem = out.length - fullFileWords;
      if (fileRem > 0) {
        var tail = 0;
        for (var k = 0; k < fileRem; k++) {
          tail |= out[fullFileWords + k] << (24 - k * 8);
        }
        totalSum = (totalSum + tail) & 0xFFFFFFFF;
      }
      outView.setUint32(
        headOffset + 8,
        (0xB1B0AFBA - totalSum) & 0xFFFFFFFF,
        Endian.big,
      );
    }

    return out;
  }

  static Future<Uint8List?> _downloadBytesWithRetry(
    String url, {
    http.Client? client,
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      http.Client? freshClient;
      try {
        final activeClient = attempt == 0
            ? (client ?? _sharedClient)
            : (freshClient = QuranFoundationRepository.createConfiguredHttpClient(
                maxConnections: 2,
              ));
        final response = await activeClient
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 10));
        if (response.statusCode == 200 && response.bodyBytes.length > 512) {
          return response.bodyBytes;
        }
      } catch (e) {
        debugPrint('Font download error (try ${attempt + 1}) for $url: $e');
      } finally {
        freshClient?.close();
      }
    }
    return null;
  }

  static Future<bool> downloadFontToDiskOnly({
    required String diskFileName,
    required String url,
    http.Client? client,
  }) async {
    if (kIsWeb) return false;
    try {
      final supportDir = await _getSupportDir();
      final fontsDir = Directory('${supportDir.path}/fonts');
      if (!await fontsDir.exists()) {
        await fontsDir.create(recursive: true);
      }
      final localFile = File('${fontsDir.path}/$diskFileName');
      if (await localFile.exists()) {
        final len = await localFile.length();
        if (len > 512) return true;
        await localFile.delete();
      }
      final bytes = await _downloadBytesWithRetry(url, client: client);
      if (bytes != null) {
        await localFile.writeAsBytes(bytes);
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Offline font cache failed for $diskFileName: $e');
      return false;
    }
  }

  static Future<bool> loadFont({
    required String fontFamily,
    required String url,
    String? diskFileName,
    List<int>? cpalPalette0,
  }) {
    if (isFontLoaded(fontFamily)) return Future.value(true);
    final existing = _inFlightLoads[fontFamily];
    if (existing != null) return existing;

    final future = _loadFontImpl(
      fontFamily: fontFamily,
      url: url,
      diskFileName: diskFileName,
      cpalPalette0: cpalPalette0,
    ).whenComplete(
      () {
        _inFlightLoads.remove(fontFamily);
      },
    );
    _inFlightLoads[fontFamily] = future;
    return future;
  }

  static Future<void> _registerWithOptionalCpal(
    String fontFamily,
    Uint8List rawBytes,
    List<int>? cpalPalette0,
  ) async {
    if (cpalPalette0 == null) {
      await _registerFontBytes(
        fontFamily,
        ByteData.sublistView(rawBytes),
      ).timeout(const Duration(seconds: 6));
      return;
    }
    final patched = patchCpalPalette0(rawBytes, cpalPalette0);
    try {
      await _registerFontBytes(
        fontFamily,
        ByteData.sublistView(patched),
      ).timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint(
        'CPAL font registration failed for $fontFamily, falling back to monochrome strip: $e',
      );
      final stripped = stripColorFontTables(rawBytes);
      await _registerFontBytes(
        fontFamily,
        ByteData.sublistView(stripped),
      ).timeout(const Duration(seconds: 6));
    }
  }

  static Future<bool> _loadFontImpl({
    required String fontFamily,
    required String url,
    String? diskFileName,
    List<int>? cpalPalette0,
  }) async {
    if (_loadedFonts.contains(fontFamily)) return true;
    _fontStages[fontFamily] = 'start';

    try {
      // Try to load QCF V1 font from local assets first
      if (fontFamily.startsWith('qcf_v1_p')) {
        final pageNum = fontFamily.substring(8);
        final assetPath = 'assets/qcf_v1_fonts/p$pageNum.ttf';
        try {
          _fontStages[fontFamily] = 'asset:load';
          final fontData = await rootBundle.load(assetPath);
          _fontStages[fontFamily] = 'asset:register';
          await _registerFontBytes(fontFamily, fontData)
              .timeout(const Duration(seconds: 6));
          _loadedFonts.add(fontFamily);
          _fontStages[fontFamily] = 'asset:done';
          return true;
        } on TimeoutException catch (e) {
          _fontStages[fontFamily] = 'asset:timeout';
          debugPrint('Asset font load timed out for $fontFamily: $e');
          return false;
        } catch (e) {
          _fontStages[fontFamily] = 'asset:err';
          debugPrint('Failed to load local asset font for $fontFamily: $e');
        }
      }

      if (kIsWeb) {
        _fontStages[fontFamily] = 'web:download';
        final bytes = await _downloadBytesWithRetry(url);
        if (bytes != null) {
          _fontStages[fontFamily] = 'web:register';
          await _registerWithOptionalCpal(fontFamily, bytes, cpalPalette0);
          _loadedFonts.add(fontFamily);
          _fontStages[fontFamily] = 'web:done';
          return true;
        }
        _fontStages[fontFamily] = 'web:downloadFailed';
        return false;
      }

      final supportDir = await _getSupportDir();
      final fontsDir = Directory('${supportDir.path}/fonts');
      if (!await fontsDir.exists()) {
        await fontsDir.create(recursive: true);
      }

      final fileExtension = url.split('.').last.split('?').first;
      final resolvedFileName = diskFileName ?? '$fontFamily.$fileExtension';
      final localFile = File('${fontsDir.path}/$resolvedFileName');

      if (await localFile.exists()) {
        _fontStages[fontFamily] = 'disk:read';
        final bytes = await localFile.readAsBytes();
        if (bytes.length > 512) {
          try {
            _fontStages[fontFamily] = 'disk:register';
            await _registerWithOptionalCpal(fontFamily, bytes, cpalPalette0);
            _loadedFonts.add(fontFamily);
            _fontStages[fontFamily] = 'disk:done';
            return true;
          } on TimeoutException catch (e) {
            _fontStages[fontFamily] = 'disk:timeout';
            debugPrint('Cached font $fontFamily registration timed out: $e');
            return false;
          } catch (e) {
            _fontStages[fontFamily] = 'disk:err';
            debugPrint('Cached font $fontFamily invalid, re-downloading: $e');
          }
        }
        await localFile.delete();
      }

      _fontStages[fontFamily] = 'net:download';
      final bytes = await _downloadBytesWithRetry(url);
      if (bytes == null) {
        _fontStages[fontFamily] = 'net:downloadFailed';
        return false;
      }
      await localFile.writeAsBytes(bytes);
      _fontStages[fontFamily] = 'net:register';
      await _registerWithOptionalCpal(fontFamily, bytes, cpalPalette0);
      _loadedFonts.add(fontFamily);
      _fontStages[fontFamily] = 'net:done';
      return true;
    } on TimeoutException catch (e) {
      _fontStages[fontFamily] = '${_fontStages[fontFamily] ?? 'load'}:timeout';
      debugPrint('Font load timed out for $fontFamily from $url: $e');
      return false;
    } catch (e) {
      _fontStages[fontFamily] = '${_fontStages[fontFamily] ?? 'load'}:err';
      debugPrint('Error loading font $fontFamily from $url: $e');
      return false;
    }
  }
}
