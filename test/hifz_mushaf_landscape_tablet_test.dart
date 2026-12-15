import 'dart:async';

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
import 'package:thai_quran_app/models/recitation_event.dart';
import 'package:thai_quran_app/providers/ble_remote_provider.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';
import 'package:thai_quran_app/providers/notes_provider.dart';
import 'package:thai_quran_app/providers/recitation_tracker_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/translation_manager_provider.dart';
import 'package:thai_quran_app/screens/hifz_memorize_screen.dart';
import 'package:thai_quran_app/screens/mushaf_reader_screen.dart';

class _FakeListeningTracker extends RecitationTrackerProvider {
  bool listening = false;

  @override
  bool get isListening => listening;

  @override
  Future<void> stopTracking() async {
    listening = false;
    await super.stopTracking();
  }
}

class _MultiLineVerseFakeRepository extends QuranFoundationRepository {
  @override
  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async {
    final segments = getMedinaMushafPageData(pageNumber);
    final surah = segments.isNotEmpty ? segments.first['surah']! : 2;
    final start = segments.isNotEmpty ? segments.first['start']! : 6;
    final key = '$surah:$start';
    final lines = <List<MushafWord>>[];
    final allWords = <MushafWord>[];
    int pos = 1;
    for (int lineNo = 1; lineNo <= 15; lineNo++) {
      final words = <MushafWord>[
        MushafWord(
          text: 'كلمة',
          verseKey: key,
          lineNumber: lineNo,
          position: pos++,
        ),
        MushafWord(
          text: 'أخرى',
          verseKey: key,
          lineNumber: lineNo,
          position: pos++,
        ),
      ];
      allWords.addAll(words);
      lines.add(words);
    }
    return MushafPage(
      mushafId: mushafId,
      pageNumber: pageNumber,
      verses: [
        MushafVerse(
          verseKey: key,
          surahId: surah.toString(),
          verseId: start.toString(),
          words: allWords,
        ),
      ],
      lines: lines,
    );
  }
}

class _FifteenLineFakeRepository extends QuranFoundationRepository {
  @override
  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async {
    final segments = getMedinaMushafPageData(pageNumber);
    final surah = segments.isNotEmpty ? segments.first['surah']! : 2;
    final start = segments.isNotEmpty ? segments.first['start']! : 1;
    final verses = <MushafVerse>[];
    final lines = <List<MushafWord>>[];

    for (int lineNo = 1; lineNo <= 15; lineNo++) {
      final ayah = start + lineNo - 1;
      final key = '$surah:$ayah';
      final words = <MushafWord>[
        MushafWord(
          text: 'كلمة',
          verseKey: key,
          lineNumber: lineNo,
          position: 1,
        ),
        MushafWord(
          text: 'أخرى',
          verseKey: key,
          lineNumber: lineNo,
          position: 2,
        ),
        MushafWord(
          text: '﴿$ayah﴾',
          verseKey: key,
          lineNumber: lineNo,
          position: 3,
        ),
      ];
      verses.add(
        MushafVerse(
          verseKey: key,
          surahId: surah.toString(),
          verseId: ayah.toString(),
          words: words,
        ),
      );
      lines.add(words);
    }

    return MushafPage(
      mushafId: mushafId,
      pageNumber: pageNumber,
      verses: verses,
      lines: lines,
    );
  }
}

Future<SettingsProvider> _createSettings() async {
  SharedPreferences.setMockInitialValues({
    'languageCode': 'th',
    'keepAwake': false,
    'voice_recitation_enabled': false,
  });
  final loaded = Completer<void>();
  final provider = SettingsProvider();
  void onNotify() {
    if (!loaded.isCompleted) loaded.complete();
  }

  provider.addListener(onNotify);
  await loaded.future.timeout(const Duration(seconds: 2));
  provider.removeListener(onNotify);
  return provider;
}

Future<void> _pumpLandscapeMushaf(
  WidgetTester tester, {
  required Size size,
  required HifzSessionType sessionType,
  required SettingsProvider settings,
  RecitationTrackerProvider? trackerOverride,
  ReviewStyle reviewStyle = ReviewStyle.standard,
  QuranFoundationRepository? repositoryOverride,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final ble = BleRemoteProvider(autoConnect: false);
  final tracker = trackerOverride ?? RecitationTrackerProvider();
  addTearDown(ble.dispose);
  if (trackerOverride == null) {
    addTearDown(tracker.dispose);
  }

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<BleRemoteProvider>.value(value: ble),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider(create: (_) => MushafAudioProvider()),
        ChangeNotifierProvider(create: (_) => MushafReadingProvider()),
        ChangeNotifierProvider(create: (_) => NotesProvider()),
        ChangeNotifierProvider<RecitationTrackerProvider>.value(value: tracker),
        ChangeNotifierProvider(create: (_) => TranslationManagerProvider()),
      ],
      child: MaterialApp(
        home: HifzMemorizeScreen(
          quranRepository: QuranRepository(),
          foundationRepository:
              repositoryOverride ?? _FifteenLineFakeRepository(),
          initialSessionType: sessionType,
          reviewGranularity: sessionType == HifzSessionType.review
              ? ReviewGranularity.byPage
              : null,
          reviewTargetParams: sessionType == HifzSessionType.review
              ? ReviewTargetParams(
                  startPage: 3,
                  endPage: 3,
                  reviewStyle: reviewStyle,
                )
              : null,
          surahNumber: 2,
          startVerse: 6,
          endVerse: 10,
          chunkLongVerses: false,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'languageCode': 'th',
      'voice_recitation_enabled': false,
    });
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-anon-key',
      );
    } catch (_) {
      // Already initialized in test suite.
    }
  });

  group('Hifz Mushaf landscape tablet sizing', () {
    testWidgets(
        'New Verses Mushaf view uses wide width-scaled layout on tablet landscape',
        (tester) async {
      final settings = await _createSettings();
      await _pumpLandscapeMushaf(
        tester,
        size: const Size(1194, 834),
        sessionType: HifzSessionType.newVerses,
        settings: settings,
      );

      final interactiveFinder = find.byType(InteractiveViewer);
      expect(interactiveFinder, findsOneWidget);
      final interactiveRect = tester.getRect(interactiveFinder);

      // Center reading area is 1194 - 232 (side rails) = 962px.
      // 94% of 962 is ~904px (previously capped at 560px).
      expect(interactiveRect.width, greaterThan(850));

      // Verify MushafLine renders and scales wider than the old 560px cap.
      final firstLineRect = tester.getRect(find.byType(MushafLine).first);
      expect(firstLineRect.width, greaterThan(800));

      // Verify vertical scrolling works inside landscape Mushaf view.
      final firstLineBeforeScroll = tester.getTopLeft(find.byType(MushafLine).first);
      await tester.dragFrom(const Offset(594, 400), const Offset(0, -250));
      await tester.pumpAndSettle();
      final firstLineAfterScroll = tester.getTopLeft(find.byType(MushafLine).first);
      expect(firstLineAfterScroll.dy, lessThan(firstLineBeforeScroll.dy));

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Review Mushaf view uses wide width-scaled layout on tablet landscape',
        (tester) async {
      final settings = await _createSettings();
      await _pumpLandscapeMushaf(
        tester,
        size: const Size(1194, 834),
        sessionType: HifzSessionType.review,
        settings: settings,
      );

      final interactiveFinder = find.byType(InteractiveViewer);
      expect(interactiveFinder, findsOneWidget);
      final interactiveRect = tester.getRect(interactiveFinder);

      expect(interactiveRect.width, greaterThan(850));

      final firstLineRect = tester.getRect(find.byType(MushafLine).first);
      expect(firstLineRect.width, greaterThan(800));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Phone landscape still fits cleanly between side rails without overflow',
        (tester) async {
      final settings = await _createSettings();
      await _pumpLandscapeMushaf(
        tester,
        size: const Size(844, 390),
        sessionType: HifzSessionType.newVerses,
        settings: settings,
      );

      final interactiveFinder = find.byType(InteractiveViewer);
      expect(interactiveFinder, findsOneWidget);
      final interactiveRect = tester.getRect(interactiveFinder);

      // Center reading area is 844 - 232 = 612px; 94% is ~575px.
      expect(interactiveRect.width, inInclusiveRange(540, 612));
      expect(tester.takeException(), isNull);
    });
  });

  group('Hifz Mushaf landscape mic auto-scroll & return button', () {
    testWidgets(
        'Auto-scrolls off-screen active verse into view when mic expected ayah advances',
        (tester) async {
      final settings = await _createSettings();
      final tracker = _FakeListeningTracker();
      addTearDown(tracker.dispose);

      await _pumpLandscapeMushaf(
        tester,
        size: const Size(844, 390),
        sessionType: HifzSessionType.review,
        reviewStyle: ReviewStyle.light,
        settings: settings,
        trackerOverride: tracker,
      );

      final line11Finder = find.byType(MushafLine).at(10);
      final beforeRect = tester.getRect(line11Finder);
      // Page 3 covers 2:6-2:16; line 11 (2:16) starts below the 390px viewport.
      expect(beforeRect.bottom, greaterThan(390));

      // User turns mic on after entering the session.
      tracker.listening = true;
      // Advance expected ayah to 16 (on Page 3, line 11).
      tracker.handleEngineEventForTest(
        const RecitationStatusEvent(
          status: RecitationStatus.listening,
          currentExpectedAyah: 16,
        ),
      );
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final afterRect = tester.getRect(line11Finder);
      expect(afterRect.top, greaterThanOrEqualTo(0));
      expect(afterRect.bottom, lessThanOrEqualTo(390));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Manual drag pauses auto-follow and tapping Current button returns to active word',
        (tester) async {
      final settings = await _createSettings();
      final tracker = _FakeListeningTracker();
      addTearDown(tracker.dispose);

      await _pumpLandscapeMushaf(
        tester,
        size: const Size(844, 390),
        sessionType: HifzSessionType.review,
        reviewStyle: ReviewStyle.light,
        settings: settings,
        trackerOverride: tracker,
      );

      // User turns mic on after entering the session.
      tracker.listening = true;
      // Move active verse to line 11 (ayah 16 on page 3) so it auto-scrolls down.
      tracker.handleEngineEventForTest(
        const RecitationStatusEvent(
          status: RecitationStatus.listening,
          currentExpectedAyah: 16,
        ),
      );
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final line11Finder = find.byType(MushafLine).at(10);
      expect(tester.getRect(line11Finder).bottom, lessThanOrEqualTo(390));

      // User manually drags back toward the top of the page.
      await tester.dragFrom(const Offset(422, 180), const Offset(0, 450));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.getRect(line11Finder).bottom, greaterThan(390));

      // Word progress on another word of ayah 16 should NOT fight the manual scroll.
      tracker.handleEngineEventForTest(
        const RecitationWordProgressEvent(
          surah: 2,
          ayah: 16,
          wordIndex1Based: 1,
          totalWords: 2,
          matchedIndices0: [0],
        ),
      );
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.getRect(line11Finder).bottom, greaterThan(390));

      // Tap the Current button in the landscape right rail to snap back.
      final goCurrentBtn = find.byKey(const ValueKey('hifz_go_to_current_button'));
      expect(goCurrentBtn, findsOneWidget);
      await tester.tap(goCurrentBtn);
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(tester.getRect(line11Finder).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(line11Finder).bottom, lessThanOrEqualTo(390));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Tapping Current button after swiping to another page returns to active page and line',
        (tester) async {
      final settings = await _createSettings();
      final tracker = _FakeListeningTracker();
      addTearDown(tracker.dispose);

      await _pumpLandscapeMushaf(
        tester,
        size: const Size(844, 390),
        sessionType: HifzSessionType.review,
        reviewStyle: ReviewStyle.light,
        settings: settings,
        trackerOverride: tracker,
      );

      // User turns mic on after entering the session.
      tracker.listening = true;
      // Advance expected ayah to 16 (page 3, line 11).
      tracker.handleEngineEventForTest(
        const RecitationStatusEvent(
          status: RecitationStatus.listening,
          currentExpectedAyah: 16,
        ),
      );
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Swipe RTL PageView to another page.
      await tester.dragFrom(const Offset(422, 200), const Offset(350, 0));
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Tap Current button to snap back to page 3 line 11.
      final goCurrentBtn = find.byKey(const ValueKey('hifz_go_to_current_button'));
      expect(goCurrentBtn, findsOneWidget);
      await tester.tap(goCurrentBtn);
      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final line11Finder = find.byType(MushafLine).at(10);
      expect(tester.getRect(line11Finder).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(line11Finder).bottom, lessThanOrEqualTo(390));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Auto-scrolls within a multi-line verse as words progress onto off-screen lines',
        (tester) async {
      final settings = await _createSettings();
      final tracker = _FakeListeningTracker();
      addTearDown(tracker.dispose);

      await _pumpLandscapeMushaf(
        tester,
        size: const Size(844, 390),
        sessionType: HifzSessionType.review,
        reviewStyle: ReviewStyle.light,
        settings: settings,
        trackerOverride: tracker,
        repositoryOverride: _MultiLineVerseFakeRepository(),
      );

      final line12Finder = find.byType(MushafLine).at(11);
      expect(tester.getRect(line12Finder).bottom, greaterThan(390));

      tracker.listening = true;
      // Same ayah 2:6, matching through word index 21 (0-based 21 -> next word 23 is on line 12).
      tracker.handleEngineEventForTest(
        const RecitationStatusEvent(
          status: RecitationStatus.listening,
          currentExpectedAyah: 6,
        ),
      );
      tracker.handleEngineEventForTest(
        const RecitationWordProgressEvent(
          surah: 2,
          ayah: 6,
          wordIndex1Based: 22,
          totalWords: 30,
          matchedIndices0: [21],
        ),
      );
      await tester.pump();
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final afterRect = tester.getRect(line12Finder);
      expect(afterRect.top, greaterThanOrEqualTo(0));
      expect(afterRect.bottom, lessThanOrEqualTo(390));
      expect(tester.takeException(), isNull);
    });
  });
}
