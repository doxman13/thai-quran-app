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
import 'package:thai_quran_app/providers/ble_remote_provider.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';
import 'package:thai_quran_app/providers/notes_provider.dart';
import 'package:thai_quran_app/providers/recitation_tracker_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/translation_manager_provider.dart';
import 'package:thai_quran_app/screens/hifz_memorize_screen.dart';
import 'package:thai_quran_app/screens/mushaf_reader_screen.dart';

class _FifteenLineFakeRepository extends QuranFoundationRepository {
  @override
  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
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
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final ble = BleRemoteProvider(autoConnect: false);
  final tracker = RecitationTrackerProvider();
  addTearDown(ble.dispose);
  addTearDown(tracker.dispose);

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
          foundationRepository: _FifteenLineFakeRepository(),
          initialSessionType: sessionType,
          reviewGranularity: sessionType == HifzSessionType.review
              ? ReviewGranularity.byPage
              : null,
          reviewTargetParams: sessionType == HifzSessionType.review
              ? const ReviewTargetParams(startPage: 3, endPage: 3)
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
}
