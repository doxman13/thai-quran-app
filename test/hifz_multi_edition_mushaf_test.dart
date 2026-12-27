import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thai_quran_app/data/medina_mushaf_pages.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/data/quran_repository.dart';
import 'package:thai_quran_app/models/hifz_session_config.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/providers/ble_remote_provider.dart';
import 'package:thai_quran_app/providers/hifz_session_provider.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';
import 'package:thai_quran_app/providers/notes_provider.dart';
import 'package:thai_quran_app/providers/recitation_tracker_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/translation_manager_provider.dart';
import 'package:thai_quran_app/screens/hifz_memorize_screen.dart';
import 'package:thai_quran_app/screens/mushaf_reader_screen.dart';
import 'package:thai_quran_app/services/indopak_text_service.dart';
import 'package:thai_quran_app/widgets/mushaf_edition_picker_sheet.dart';

class _MultiEditionFoundationRepo extends QuranFoundationRepository {
  final List<({int mushafId, int pageNumber, bool v4Tajweed})> fetchedCalls =
      [];

  @override
  Future<bool> loadFontForPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async =>
      true;

  @override
  Future<int> countOfflinePages({
    required int mushafId,
    bool isDark = false,
  }) async =>
      mushafId == 6 ? 610 : 604;

  @override
  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async {
    fetchedCalls.add((
      mushafId: mushafId,
      pageNumber: pageNumber,
      v4Tajweed: v4Tajweed,
    ));
    final segments = getMedinaMushafPageData(pageNumber, mushafId: mushafId);
    final first = segments.isNotEmpty
        ? segments.first
        : {'surah': 1, 'start': 1, 'end': 1};
    final surah = first['surah']!;
    final ayah = first['start']!;
    final words = [
      MushafWord(
        text: 'بِسْمِ',
        verseKey: '$surah:$ayah',
        lineNumber: 3,
        position: 1,
      ),
    ];
    return MushafPage(
      mushafId: mushafId,
      pageNumber: pageNumber,
      verses: [
        MushafVerse(
          verseKey: '$surah:$ayah',
          surahId: '$surah',
          verseId: '$ayah',
          words: words,
        ),
      ],
      lines: [words],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'languageCode': 'en'});
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
        ),
      );
    } catch (_) {}
  });

  group('Hifz multi-edition Mushaf config & helpers', () {
    test('ReviewTargetParams preserves optional mushafId in JSON roundtrip', () {
      final params = ReviewTargetParams.byPage(
        startPage: 586,
        endPage: 610,
        mushafId: 6,
      );
      final encoded = params.toJson();
      expect(encoded['mushafId'], 6);
      final decoded = ReviewTargetParams.fromJson(encoded);
      expect(decoded.mushafId, 6);
      expect(decoded.startPage, 586);
      expect(decoded.endPage, 610);

      // Legacy JSON without mushafId decodes with null safely.
      final legacy = ReviewTargetParams.fromJson({
        'startPage': 582,
        'endPage': 604,
      });
      expect(legacy.mushafId, isNull);
    });

    test('HifzSessionProvider.setReviewMushafId remaps byPage bounds across 604p and 610p', () {
      final provider = HifzSessionProvider.review(
        granularity: ReviewGranularity.byPage,
        targetParams: ReviewTargetParams.byPage(
          startPage: 582,
          endPage: 604,
          mushafId: 2,
        ),
      );
      expect(provider.reviewSteps.first.primaryIndex, 582);
      expect(provider.reviewSteps.last.primaryIndex, 604);

      provider.setReviewMushafId(6, fromMushafId: 2);
      expect(provider.reviewTargetParams?.mushafId, 6);
      expect(provider.reviewTargetParams?.startPage, 586);
      expect(provider.reviewTargetParams?.endPage, 610);
      expect(provider.reviewSteps.first.primaryIndex, 586);
      expect(provider.reviewSteps.last.primaryIndex, 610);
    });

    test('shouldShowSurahFrameAboveLine and inferBottomSurahFrameForPage handle editions dynamically', () {
      expect(shouldShowSurahFrameAboveLine(2, '4', 2), isFalse);
      expect(shouldShowSurahFrameAboveLine(2, '1', 2), isTrue);
      expect(shouldShowSurahFrameAboveLine(2, '9', 2), isTrue);
      expect(shouldShowSurahFrameAboveLine(6, '4', 2), isTrue);

      final pageEndingLine14 = MushafPage(
        mushafId: 2,
        pageNumber: 76,
        verses: const [],
        lines: [
          [
            const MushafWord(
              text: 'w',
              verseKey: '3:200',
              lineNumber: 14,
              position: 1,
            ),
          ],
        ],
      );
      expect(inferBottomSurahFrameForPage(pageEndingLine14, 2), 4);
      expect(inferBottomSurahFrameForPage(pageEndingLine14, 6), isNull);
    });

    testWidgets('MushafLine hides COLRv1 (mushafId 19) words with Opacity 0 while preserving layout', (tester) async {
      const word = MushafWord(
        text: 'ﭒ',
        verseKey: '1:1',
        lineNumber: 1,
        position: 1,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MushafLine(
              line: const [word],
              fontFamily: 'p1-v4-tajweed-light',
              mushafId: 19,
              pageNumber: 1,
              lineWidth: 358,
              lineHeight: 1.7,
              lineVerticalPadding: 2,
              wordPadding: 0,
              verseEndWords: const {},
              surahStartsByLine: const {},
              highlightedVerseKey: null,
              isWordHidden: (_, _) => true,
              onVerseTap: (_) {},
              onVerseLongPressStart: (_) {},
              onVerseLongPress: (_) {},
            ),
          ),
        ),
      );
      final opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, 0.0);
    });
  });

  group('HifzMemorizeScreen multi-edition Mushaf switching', () {
    testWidgets('initializes from MushafReadingProvider (610p) and switches live in Quick Settings', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({'languageCode': 'en'});
      final settings = SettingsProvider();
      final mushafReading = MushafReadingProvider();
      await mushafReading.openFreeRead(6);
      final foundationRepo = _MultiEditionFoundationRepo();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<MushafReadingProvider>.value(
              value: mushafReading,
            ),
            ChangeNotifierProvider(create: (_) => MushafAudioProvider()),
            ChangeNotifierProvider(create: (_) => NotesProvider()),
            ChangeNotifierProvider(create: (_) => TranslationManagerProvider()),
            ChangeNotifierProvider(create: (_) => BleRemoteProvider()),
            ChangeNotifierProvider(create: (_) => RecitationTrackerProvider()),
          ],
          child: MaterialApp(
            home: HifzMemorizeScreen(
              quranRepository: QuranRepository(),
              foundationRepository: foundationRepo,
              initialSessionType: HifzSessionType.review,
              reviewGranularity: ReviewGranularity.bySurah,
              reviewTargetParams: ReviewTargetParams.bySurah(
                startSurah: 112,
                endSurah: 114,
                mushafId: 6,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Starts on Majeedi (610 pages) at Surah 112 (page 610 in IndoPak 15-line).
      expect(
        foundationRepo.fetchedCalls.any((c) => c.mushafId == 6),
        isTrue,
      );
      var pager = tester.widget<PageView>(
        find.byKey(const ValueKey('hifz_review_mushaf_pager')),
      );
      expect(pager.childrenDelegate.estimatedChildCount, 610);

      // Open Quick Settings and switch to Madinah 1405H (mushafId 2, 604 pages).
      await tester.tap(find.byIcon(Icons.tune_rounded).first);
      await tester.pumpAndSettle();
      expect(find.byType(MushafEditionPickerContent), findsOneWidget);

      await tester.tap(find.text('Madinah'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();

      expect(mushafReading.displayMushafId, 2);
      expect(
        foundationRepo.fetchedCalls.any((c) => c.mushafId == 2),
        isTrue,
      );
      pager = tester.widget<PageView>(
        find.byKey(const ValueKey('hifz_review_mushaf_pager')),
      );
      expect(pager.childrenDelegate.estimatedChildCount, 604);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('One-verse / list view matches active Majeedi (mushafId 6) IndoPakNastaleeq script', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        IndoPakTextService.instance.resetForTest();
      });

      SharedPreferences.setMockInitialValues({'languageCode': 'en'});
      IndoPakTextService.instance.loadFromJsonString(
        '[{"surah_id":112,"ayah_number":1,"indopak_text":"قُلْ هُوَ اللّٰهُ اَحَدٌ"}]',
      );
      final settings = SettingsProvider();
      final mushafReading = MushafReadingProvider();
      await mushafReading.openFreeRead(6);
      final foundationRepo = _MultiEditionFoundationRepo();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<MushafReadingProvider>.value(
              value: mushafReading,
            ),
            ChangeNotifierProvider(create: (_) => MushafAudioProvider()),
            ChangeNotifierProvider(create: (_) => NotesProvider()),
            ChangeNotifierProvider(create: (_) => TranslationManagerProvider()),
            ChangeNotifierProvider(create: (_) => BleRemoteProvider()),
            ChangeNotifierProvider(create: (_) => RecitationTrackerProvider()),
          ],
          child: MaterialApp(
            home: HifzMemorizeScreen(
              quranRepository: QuranRepository(),
              foundationRepository: foundationRepo,
              initialSessionType: HifzSessionType.review,
              reviewGranularity: ReviewGranularity.bySurah,
              reviewTargetParams: ReviewTargetParams.bySurah(
                startSurah: 112,
                endSurah: 114,
                mushafId: 6,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Switch to One-Verse / Ayah-by-Ayah mode from the Quick Settings sheet.
      await tester.tap(find.byIcon(Icons.tune_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ayah by Ayah').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();

      final matchingRichTexts = tester.widgetList<RichText>(find.byType(RichText)).where((rt) {
        final text = rt.text;
        return text is TextSpan &&
            text.style?.fontFamily == 'IndoPakNastaleeq' &&
            text.toPlainText().contains('قُلْ هُوَ اللّٰهُ اَحَدٌ');
      }).toList();
      expect(matchingRichTexts, isNotEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
