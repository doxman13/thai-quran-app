import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/services/background_download_service.dart';
import 'package:thai_quran_app/services/ibn_kathir_tafsir_service.dart';
import 'package:thai_quran_app/services/offline_tafsir_manager.dart';
import 'package:thai_quran_app/services/tazkirul_tafsir_service.dart';
import 'package:thai_quran_app/theme/app_theme.dart';
import 'package:thai_quran_app/widgets/offline_tafsir_sheet.dart';

String _sampleIbnKathirJson(int surahId, {String lang = 'th'}) => jsonEncode({
      'surah_id': surahId,
      'passages': [
        {
          'id': surahId * 10,
          'verse_range': '$surahId:1',
          'verses': ['$surahId:1'],
          'est_minutes': 3,
          'blocks': [
            {
              'type': 'p',
              'text': lang == 'en'
                  ? 'English Ibn Kathir surah $surahId'
                  : 'คำอธิบายอิบนุกะษีร ซูเราะฮฺ $surahId',
            },
          ],
        },
      ],
      'ayah_to_passage': {'$surahId:1': surahId * 10},
    });

String _sampleTazkirulJson(int surahId) => jsonEncode({
      'surah_id': surahId,
      'passages': [
        {
          'id': surahId,
          'verse_range': '$surahId:1',
          'paragraphs': ['English Tazkirul surah $surahId'],
          'has_editorial_note': false,
        },
      ],
      'ayah_to_passage': {'1': surahId},
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory tempSupportDir;
  late OfflineTafsirManager manager;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    IbnKathirTafsirService.instance.clearMemoryCache();
    TazkirulTafsirService().clearCache();
    tempSupportDir =
        await Directory.systemTemp.createTemp('offline_tafsir_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      return tempSupportDir.path;
    });
    manager = OfflineTafsirManager.forTest(
      retryBackoff: const Duration(milliseconds: 5),
    );
  });

  tearDown(() async {
    debugResetDownloadNotificationsForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempSupportDir.exists()) {
      await tempSupportDir.delete(recursive: true);
    }
  });

  group('OfflineTafsirManager cache inspection & bulk download', () {
    test('getCachedCount isolates packs and ignores empty/corrupt/tmp files',
        () async {
      final ikDir = Directory('${tempSupportDir.path}/tafsir/ibn_kathir');
      await ikDir.create(recursive: true);
      final tazDir = Directory('${tempSupportDir.path}/tafsir/tazkirul');
      await tazDir.create(recursive: true);

      // Valid Thai Ibn Kathir surahs 1 & 2
      final th1 = _sampleIbnKathirJson(1, lang: 'th');
      final th2 = _sampleIbnKathirJson(2, lang: 'th');
      await File('${ikDir.path}/1.json').writeAsString(th1);
      await File('${ikDir.path}/2.json').writeAsString(th2);

      // Invalid / leftover files in same dir that must be ignored
      await File('${ikDir.path}/3.json').writeAsString('');
      await File('${ikDir.path}/4.json').writeAsString('{broken json');
      await File('${ikDir.path}/5.json').writeAsString('{"surah_id": 5}');
      await File('${ikDir.path}/6.json.tmp').writeAsString(th1);

      // Valid English Ibn Kathir surah 1 only
      final en1 = _sampleIbnKathirJson(1, lang: 'en');
      await File('${ikDir.path}/en_1.json').writeAsString(en1);

      // Valid English Tazkirul surahs 1..3
      for (var s = 1; s <= 3; s++) {
        await File('${tazDir.path}/en_$s.json')
            .writeAsString(_sampleTazkirulJson(s));
      }

      final thStats = await manager.getCachedCount(OfflineTafsirPack.ibnKathirTh);
      final enStats = await manager.getCachedCount(OfflineTafsirPack.ibnKathirEn);
      final tazStats = await manager.getCachedCount(OfflineTafsirPack.tazkirulEn);

      expect(thStats.cachedSurahs, 2);
      expect(
        thStats.totalBytes,
        utf8.encode(th1).length + utf8.encode(th2).length,
      );
      expect(enStats.cachedSurahs, 1);
      expect(enStats.totalBytes, utf8.encode(en1).length);
      expect(tazStats.cachedSurahs, 3);
    });

    test('resumable download skips already-cached surahs and starts from 60/114',
        () async {
      final ikDir = Directory('${tempSupportDir.path}/tafsir/ibn_kathir');
      await ikDir.create(recursive: true);

      // Pre-populate surahs 1..60
      for (var s = 1; s <= 60; s++) {
        await File('${ikDir.path}/$s.json')
            .writeAsString(_sampleIbnKathirJson(s, lang: 'th'));
      }

      final requestedSurahs = <int>[];
      final client = MockClient((request) async {
        final match = RegExp(r'/(\d+)\.json$').firstMatch(request.url.path);
        final surahId = int.parse(match!.group(1)!);
        requestedSurahs.add(surahId);
        return http.Response.bytes(
          utf8.encode(_sampleIbnKathirJson(surahId, lang: 'th')),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final progressEvents = <(int, int)>[];
      await manager.downloadPack(
        OfflineTafsirPack.ibnKathirTh,
        httpClient: client,
        onProgress: (completed, total) {
          progressEvents.add((completed, total));
        },
      );

      // Immediately reported initial 60/114 and ended at 114/114
      expect(progressEvents.first, (60, 114));
      expect(progressEvents.last, (114, 114));
      // Only missing surahs 61..114 were fetched
      expect(requestedSurahs.length, 54);
      expect(requestedSurahs.toSet(), {for (var s = 61; s <= 114; s++) s});

      final stats = await manager.getCachedCount(OfflineTafsirPack.ibnKathirTh);
      expect(stats.cachedSurahs, 114);
      expect(stats.isComplete, isTrue);
    });

    test(
        'downloads tazkirulEn URLs, retries transient 503 once, and throws cleanly if any surah fails',
        () async {
      final attempts = <int, int>{};
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          startsWith('https://cdn.quran-th.com/data/tafsir/tazkirul/en/'),
        );
        final match = RegExp(r'/(\d+)\.json$').firstMatch(request.url.path);
        final surahId = int.parse(match!.group(1)!);
        attempts[surahId] = (attempts[surahId] ?? 0) + 1;

        // Surah 5 fails transiently once then succeeds
        if (surahId == 5 && attempts[surahId] == 1) {
          return http.Response('Temporary error', 503);
        }
        // Surah 10 fails permanently
        if (surahId == 10) {
          return http.Response('Not found', 404);
        }

        return http.Response.bytes(
          utf8.encode(_sampleTazkirulJson(surahId)),
          200,
        );
      });

      await expectLater(
        () => manager.downloadPack(
          OfflineTafsirPack.tazkirulEn,
          httpClient: client,
          onProgress: (_, _) {},
        ),
        throwsA(
          isA<OfflineTafsirDownloadException>()
              .having((e) => e.completed, 'completed', 113)
              .having((e) => e.failedSurahs, 'failedSurahs', [10]),
        ),
      );

      expect(attempts[5], 2);
      expect(attempts[10], 1);
      final stats = await manager.getCachedCount(OfflineTafsirPack.tazkirulEn);
      expect(stats.cachedSurahs, 113);
    });

    test(
        'cancellation stops download mid-way, leaves no .tmp files, and preserves completed files',
        () async {
      var cancelled = false;
      var fetchedCount = 0;

      final client = MockClient((request) async {
        fetchedCount++;
        final match = RegExp(r'/(\d+)\.json$').firstMatch(request.url.path);
        final surahId = int.parse(match!.group(1)!);
        if (fetchedCount >= 8) {
          cancelled = true;
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
        return http.Response.bytes(
          utf8.encode(_sampleIbnKathirJson(surahId, lang: 'en')),
          200,
        );
      });

      await manager.downloadPack(
        OfflineTafsirPack.ibnKathirEn,
        httpClient: client,
        isCancelled: () => cancelled,
        onProgress: (_, _) {},
      );

      final dir = Directory('${tempSupportDir.path}/tafsir/ibn_kathir');
      final entries = await dir.list().toList();
      final tmpFiles =
          entries.where((e) => e.path.endsWith('.tmp')).toList();
      expect(tmpFiles, isEmpty);

      final stats = await manager.getCachedCount(OfflineTafsirPack.ibnKathirEn);
      expect(stats.cachedSurahs, greaterThan(0));
      expect(stats.cachedSurahs, lessThan(114));
      expect(fetchedCount, lessThan(114));
    });

    test(
        'clearPack deletes only target pack files and memory cache without touching other packs or progress',
        () async {
      // Load both Thai and English into disk + memory cache via service
      final client = MockClient((request) async {
        final isEn = request.url.path.contains('/en/');
        return http.Response.bytes(
          utf8.encode(_sampleIbnKathirJson(1, lang: isEn ? 'en' : 'th')),
          200,
        );
      });

      final ikService = IbnKathirTafsirService.instance;
      await ikService.loadSurah(1, lang: 'th', httpClient: client);
      await ikService.loadSurah(1, lang: 'en', httpClient: client);
      await ikService.saveProgress(1, 10, 0.65, lang: 'th');
      await ikService.saveProgress(1, 10, 0.40, lang: 'en');

      expect(ikService.getCachedSurah(1, lang: 'th'), isNotNull);
      expect(ikService.getCachedSurah(1, lang: 'en'), isNotNull);

      // Clear Thai Ibn Kathir only
      await manager.clearPack(OfflineTafsirPack.ibnKathirTh);

      // Thai memory & disk cleared, English memory & disk untouched!
      expect(ikService.getCachedSurah(1, lang: 'th'), isNull);
      expect(ikService.getCachedSurah(1, lang: 'en'), isNotNull);
      expect(
        await File('${tempSupportDir.path}/tafsir/ibn_kathir/1.json').exists(),
        isFalse,
      );
      expect(
        await File('${tempSupportDir.path}/tafsir/ibn_kathir/en_1.json')
            .exists(),
        isTrue,
      );

      // Reading progress for both languages remains untouched
      expect(
        await ikService.getProgress(1, 10, lang: 'th'),
        closeTo(0.65, 0.001),
      );
      expect(
        await ikService.getProgress(1, 10, lang: 'en'),
        closeTo(0.40, 0.001),
      );
    });

    test(
        'startDownload emits throttled progress and completion notifications, and clearPack is blocked while active',
        () async {
      final events = <DownloadNotificationEvent>[];
      debugSkipPlatformNotificationPlugin = true;
      debugDownloadNotificationObserver = events.add;

      final client = MockClient((request) async {
        final match = RegExp(r'/(\d+)\.json$').firstMatch(request.url.path);
        final surahId = int.parse(match!.group(1)!);
        return http.Response.bytes(
          utf8.encode(_sampleTazkirulJson(surahId)),
          200,
        );
      });

      final downloadFuture = manager.startDownload(
        OfflineTafsirPack.tazkirulEn,
        isThai: true,
        httpClient: client,
      );
      expect(manager.isDownloadingPack(OfflineTafsirPack.tazkirulEn), isTrue);

      // Blocked while active
      await manager.clearPack(OfflineTafsirPack.tazkirulEn);
      expect(manager.isDownloadingPack(OfflineTafsirPack.tazkirulEn), isTrue);

      await downloadFuture;

      expect(manager.isDownloading, isFalse);
      expect(
        manager.cachedStats(OfflineTafsirPack.tazkirulEn).isComplete,
        isTrue,
      );
      expect(events, isNotEmpty);
      expect(
        events.every((e) => e.id == tafsirDownloadNotificationId),
        isTrue,
      );
      final progressEvents =
          events.where((e) => e.kind == DownloadNotificationKind.progress);
      expect(progressEvents, isNotEmpty);
      // Throttled: far fewer than 114 progress notifications
      expect(progressEvents.length, lessThan(40));
      expect(events.last.kind, DownloadNotificationKind.complete);
      expect(events.last.body, contains('114'));
    });

    test(
        'startDownload cancel preserves completed surahs, cleans .tmp, and dismisses notification',
        () async {
      final events = <DownloadNotificationEvent>[];
      debugSkipPlatformNotificationPlugin = true;
      debugDownloadNotificationObserver = events.add;

      var fetched = 0;
      final client = MockClient((request) async {
        fetched++;
        final match = RegExp(r'/(\d+)\.json$').firstMatch(request.url.path);
        final surahId = int.parse(match!.group(1)!);
        if (fetched >= 8) {
          manager.cancelDownload(OfflineTafsirPack.ibnKathirEn);
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
        return http.Response.bytes(
          utf8.encode(_sampleIbnKathirJson(surahId, lang: 'en')),
          200,
        );
      });

      await manager.startDownload(
        OfflineTafsirPack.ibnKathirEn,
        isThai: false,
        httpClient: client,
      );

      expect(manager.isDownloading, isFalse);
      final stats = manager.cachedStats(OfflineTafsirPack.ibnKathirEn);
      expect(stats.cachedSurahs, greaterThan(0));
      expect(stats.cachedSurahs, lessThan(114));

      final dir = Directory('${tempSupportDir.path}/tafsir/ibn_kathir');
      final tmpFiles = (await dir.list().toList())
          .where((e) => e.path.endsWith('.tmp'))
          .toList();
      expect(tmpFiles, isEmpty);
      expect(events.last.kind, DownloadNotificationKind.cancelled);
      expect(events.last.id, tafsirDownloadNotificationId);
    });
  });

  group('OfflineTafsirSheet widget tests', () {
    setUp(() {
      debugSkipPlatformNotificationPlugin = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, null);
    });

    testWidgets('renders all 3 packs cleanly in Thai and English',
        (tester) async {
      final fakeManager = _FakeWidgetTafsirManager(
        supportDirPathOverride: tempSupportDir.path,
      );

      // Thai mode
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfflineTafsirSheet(
              colors: AppTheme.colors(isDark: false),
              manager: fakeManager,
              isThai: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ดาวน์โหลดตัฟซีรออฟไลน์'), findsOneWidget);
      expect(find.text('ตัฟซีรอิบนุกะษีร (ภาษาไทย)'), findsOneWidget);
      expect(find.text('ตัฟซีรอิบนุกะษีร (ภาษาอังกฤษ)'), findsOneWidget);
      expect(find.text('ตัซกีรุลกุรอาน (ภาษาอังกฤษ)'), findsOneWidget);
      expect(
        find.text(
          'อัลมุคตะศ็อร และตัซกีรุลกุรอาน (ไทย) พร้อมใช้งานออฟไลน์ในเครื่องอยู่แล้ว',
        ),
        findsOneWidget,
      );
      expect(find.text('Offline Tafsir Packs'), findsNothing);

      // English mode
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfflineTafsirSheet(
              colors: AppTheme.colors(isDark: false),
              manager: fakeManager,
              isThai: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Offline Tafsir Packs'), findsOneWidget);
      expect(find.text('Tafsir Ibn Kathir (Thai)'), findsOneWidget);
      expect(find.text('Tafsir Ibn Kathir (English)'), findsOneWidget);
      expect(find.text('Tazkirul Quran (English)'), findsOneWidget);
      expect(
        find.text(
          'Al-Mukhtasar and Tazkirul Quran (Thai) are already built in for offline reading.',
        ),
        findsOneWidget,
      );
      expect(find.text('ดาวน์โหลดตัฟซีรออฟไลน์'), findsNothing);
    });

    testWidgets(
        'shows partial resume copy, complete badge, and confirmation dialog for clearPack',
        (tester) async {
      final fakeManager = _FakeWidgetTafsirManager(
        supportDirPathOverride: tempSupportDir.path,
        initialStats: {
          OfflineTafsirPack.ibnKathirTh: const OfflineTafsirCacheStats(
            cachedSurahs: 60,
            totalBytes: 10 * 1024 * 1024,
          ),
          OfflineTafsirPack.ibnKathirEn: const OfflineTafsirCacheStats(
            cachedSurahs: 0,
            totalBytes: 0,
          ),
          OfflineTafsirPack.tazkirulEn: const OfflineTafsirCacheStats(
            cachedSurahs: 114,
            totalBytes: 2516582,
          ),
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfflineTafsirSheet(
              colors: AppTheme.colors(isDark: false),
              manager: fakeManager,
              isThai: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('ดาวน์โหลดแล้ว 60/114 — แตะเพื่อโหลดต่อ'),
        findsOneWidget,
      );
      expect(find.text('ดาวน์โหลดต่อ (60/114)'), findsOneWidget);
      expect(find.text('ครบ 114 ซูเราะฮฺ · 2.4 MB'), findsOneWidget);

      // Tap delete icon on the first pack with cached files -> opens confirmation dialog
      await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
      await tester.pumpAndSettle();

      expect(find.text('ลบแคชตัฟซีร?'), findsOneWidget);
      expect(find.text('ลบแคช'), findsOneWidget);

      // Confirm deletion
      await tester.tap(find.text('ลบแคช'));
      await tester.pumpAndSettle();

      expect(
        fakeManager.statsFor(OfflineTafsirPack.ibnKathirTh).cachedSurahs,
        0,
      );
      expect(
        fakeManager.statsFor(OfflineTafsirPack.tazkirulEn).cachedSurahs,
        114,
      );
    });

    testWidgets(
        'closing OfflineTafsirSheet does NOT cancel background download and reopening shows live progress & completion',
        (tester) async {
      final gate = Completer<void>();
      final fakeManager = _FakeWidgetTafsirManager(
        downloadGate: gate,
        supportDirPathOverride: tempSupportDir.path,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfflineTafsirSheet(
              colors: AppTheme.colors(isDark: false),
              manager: fakeManager,
              isThai: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final downloadFuture = fakeManager.startDownload(
        OfflineTafsirPack.tazkirulEn,
        isThai: true,
      );
      await tester.pump();
      expect(fakeManager.isDownloading, isTrue);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        find.text('ดาวน์โหลดต่อในพื้นหลังได้แม้ปิดหน้าต่างนี้'),
        findsOneWidget,
      );

      // Unmount / close sheet -> download MUST continue in background!
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      expect(fakeManager.isDownloading, isTrue);
      expect(fakeManager.isCancelling, isFalse);

      // Simulate progress while sheet is closed, then reopen sheet.
      fakeManager.emitProgress(42);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfflineTafsirSheet(
              colors: AppTheme.colors(isDark: false),
              manager: fakeManager,
              isThai: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('กำลังดาวน์โหลด 42/114 ซูเราะฮฺ...'), findsOneWidget);

      // Complete download while reopened sheet is visible
      gate.complete();
      await downloadFuture;
      await tester.pumpAndSettle();
      expect(fakeManager.isDownloading, isFalse);
      expect(find.text('ครบ 114 ซูเราะฮฺ · 1.0 MB'), findsOneWidget);
    });

    testWidgets('explicit Cancel button stops download and preserves progress',
        (tester) async {
      final gate = Completer<void>();
      final fakeManager = _FakeWidgetTafsirManager(
        downloadGate: gate,
        supportDirPathOverride: tempSupportDir.path,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfflineTafsirSheet(
              colors: AppTheme.colors(isDark: false),
              manager: fakeManager,
              isThai: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final downloadFuture = fakeManager.startDownload(
        OfflineTafsirPack.tazkirulEn,
        isThai: false,
      );
      await tester.pump();
      expect(
        find.text('Continues downloading in the background if you close this sheet'),
        findsOneWidget,
      );

      fakeManager.emitProgress(25);
      await tester.pump();
      expect(find.text('Downloading 25/114 surahs...'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(fakeManager.isCancelling, isTrue);

      gate.complete();
      await downloadFuture;
      await tester.pumpAndSettle();
      expect(fakeManager.isDownloading, isFalse);
      expect(
        fakeManager.statsFor(OfflineTafsirPack.tazkirulEn).cachedSurahs,
        25,
      );
      expect(find.text('Resume (25/114)'), findsOneWidget);
    });
  });
}

class _FakeWidgetTafsirManager extends OfflineTafsirManager {
  final Map<OfflineTafsirPack, OfflineTafsirCacheStats> _backingStats;
  final Completer<void>? downloadGate;
  void Function(int completed, int total)? _activeOnProgress;
  OfflineTafsirPack? _activeFakePack;

  _FakeWidgetTafsirManager({
    Map<OfflineTafsirPack, OfflineTafsirCacheStats>? initialStats,
    this.downloadGate,
    super.supportDirPathOverride,
  })  : _backingStats = {
          for (final pack in OfflineTafsirPack.values)
            pack: initialStats?[pack] ??
                const OfflineTafsirCacheStats(cachedSurahs: 0, totalBytes: 0),
        },
        super.forTest();

  void emitProgress(int completed) {
    final pack = _activeFakePack;
    if (pack != null) {
      _backingStats[pack] = OfflineTafsirCacheStats(
        cachedSurahs: completed,
        totalBytes: completed * 1024,
      );
    }
    _activeOnProgress?.call(completed, 114);
  }

  @override
  Future<OfflineTafsirCacheStats> getCachedCount(OfflineTafsirPack pack) async {
    return _backingStats[pack] ??
        const OfflineTafsirCacheStats(cachedSurahs: 0, totalBytes: 0);
  }

  @override
  Future<void> clearPack(OfflineTafsirPack pack) async {
    _backingStats[pack] =
        const OfflineTafsirCacheStats(cachedSurahs: 0, totalBytes: 0);
  }

  @override
  Future<void> downloadPack(
    OfflineTafsirPack pack, {
    required void Function(int completed, int total) onProgress,
    bool Function()? isCancelled,
    http.Client? httpClient,
  }) async {
    _activeFakePack = pack;
    _activeOnProgress = onProgress;
    onProgress(_backingStats[pack]?.cachedSurahs ?? 0, 114);
    if (downloadGate != null) {
      await downloadGate!.future;
    }
    _activeOnProgress = null;
    _activeFakePack = null;
    if (isCancelled?.call() == true) return;
    _backingStats[pack] = const OfflineTafsirCacheStats(
      cachedSurahs: 114,
      totalBytes: 1024 * 1024,
    );
    onProgress(114, 114);
  }
}
