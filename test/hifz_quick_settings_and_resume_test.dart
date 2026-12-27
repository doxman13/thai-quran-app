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
import 'package:thai_quran_app/widgets/mushaf_edition_picker_sheet.dart';
import 'package:thai_quran_app/widgets/reciter_picker_sheet.dart';

class _RecordingQuranFoundationRepository extends QuranFoundationRepository {
  final List<int> fetchedPages = [];

  @override
  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async {
    fetchedPages.add(pageNumber);
    final segments = getMedinaMushafPageData(pageNumber);
    final verses = <MushafVerse>[];
    final lines = <List<MushafWord>>[];
    int lineNo = 1;
    for (final seg in segments) {
      final surah = seg['surah']!;
      final start = seg['start']!;
      final end = seg['end']!;
      for (int v = start; v <= end; v++) {
        final key = '$surah:$v';
        final currentLine = lineNo++;
        final words = <MushafWord>[
          MushafWord(
            text: 'كلمة',
            verseKey: key,
            lineNumber: currentLine,
            position: 1,
          ),
          MushafWord(
            text: '﴿$v﴾',
            verseKey: key,
            lineNumber: currentLine,
            position: 2,
          ),
        ];
        verses.add(
          MushafVerse(
            verseKey: key,
            surahId: surah.toString(),
            verseId: v.toString(),
            words: words,
          ),
        );
        lines.add(words);
      }
    }
    return MushafPage(
      mushafId: mushafId,
      pageNumber: pageNumber,
      verses: verses,
      lines: lines,
    );
  }
}

Future<SettingsProvider> _createAndLoadSettings({
  String languageCode = 'th',
}) async {
  SharedPreferences.setMockInitialValues({
    'languageCode': languageCode,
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

Future<void> _pumpHifzScreen(
  WidgetTester tester, {
  required SettingsProvider settings,
  required _RecordingQuranFoundationRepository foundationRepo,
  ActiveSessionSnapshot? resumeSnapshot,
  int surahNumber = 112,
  int startVerse = 1,
  int endVerse = 4,
}) async {
  tester.view.physicalSize = const Size(390, 844);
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
          foundationRepository: foundationRepo,
          initialSessionType:
              resumeSnapshot == null ? HifzSessionType.newVerses : null,
          surahNumber: surahNumber,
          startVerse: startVerse,
          endVerse: endVerse,
          chunkLongVerses: false,
          resumeSessionSnapshot: resumeSnapshot,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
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
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
        ),
      );
    } catch (_) {}
  });

  group('Hifz Quick Settings & Ayah-by-Ayah Terminology', () {
    testWidgets(
      'Thai mode hides legacy รายการ label and filters view-specific toggles dynamically',
      (tester) async {
        final settings = await _createAndLoadSettings(languageCode: 'th');
        addTearDown(settings.dispose);
        final repo = _RecordingQuranFoundationRepository();

        await _pumpHifzScreen(
          tester,
          settings: settings,
          foundationRepo: repo,
        );

        // Top rail toggle shows ทีละอายะฮฺ (not รายการ)
        expect(find.text('ทีละอายะฮฺ'), findsOneWidget);
        expect(find.text('รายการ'), findsNothing);

        // Open Quick Settings
        await tester.tap(find.byIcon(Icons.tune_rounded).first);
        await tester.pumpAndSettle();

        expect(find.text('ตั้งค่าด่วน'), findsOneWidget);
        expect(find.text('รายการ'), findsNothing);
        expect(find.text('ตั้งค่ามุมมองมุศหัฟ'), findsOneWidget);
        expect(find.byType(MushafEditionPickerContent), findsOneWidget);
        expect(find.text('แสดงคำแปล'), findsNothing);
        expect(find.text('คำแปลทีละคำ (WBW)'), findsNothing);
        expect(find.byType(ReciterSelectorTile), findsOneWidget);

        // Switch to ทีละอายะฮฺ inside Quick Settings
        await tester.tap(find.text('ทีละอายะฮฺ').last);
        await tester.pumpAndSettle();

        expect(find.text('ตั้งค่ามุมมองทีละอายะฮฺ'), findsOneWidget);
        expect(find.text('แสดงคำแปล'), findsOneWidget);
        expect(find.text('คำแปลทีละคำ (WBW)'), findsOneWidget);
        expect(find.byType(MushafEditionPickerContent), findsNothing);
      },
    );

    testWidgets(
      'English mode hides legacy List label and filters view-specific toggles dynamically',
      (tester) async {
        final settings = await _createAndLoadSettings(languageCode: 'en');
        addTearDown(settings.dispose);
        final repo = _RecordingQuranFoundationRepository();

        await _pumpHifzScreen(
          tester,
          settings: settings,
          foundationRepo: repo,
        );

        expect(find.text('Ayahs'), findsOneWidget);
        expect(find.text('List'), findsNothing);

        await tester.tap(find.byIcon(Icons.tune_rounded).first);
        await tester.pumpAndSettle();

        expect(find.text('Quick Settings'), findsOneWidget);
        expect(find.text('List'), findsNothing);
        expect(find.text('MUSHAF VIEW'), findsOneWidget);
        expect(find.byType(MushafEditionPickerContent), findsOneWidget);
        expect(find.text('Show Translation'), findsNothing);
        expect(find.text('Word by Word (WBW)'), findsNothing);
        expect(find.byType(ReciterSelectorTile), findsOneWidget);

        await tester.tap(find.text('Ayah by Ayah'));
        await tester.pumpAndSettle();

        expect(find.text('AYAH-BY-AYAH VIEW'), findsOneWidget);
        expect(find.text('Show Translation'), findsOneWidget);
        expect(find.text('Word by Word (WBW)'), findsOneWidget);
        expect(find.byType(MushafEditionPickerContent), findsNothing);
      },
    );
  });

  group('Hifz Mushaf Resume No-Flash Initialization', () {
    testWidgets(
      'Resuming a chunked New Verses snapshot opens directly on snap.currentVerse page without fetching wrong page',
      (tester) async {
        final settings = await _createAndLoadSettings(languageCode: 'th');
        addTearDown(settings.dispose);
        final repo = _RecordingQuranFoundationRepository();

        // Surah 2:1 is on Page 2, whereas Surah 2:10 is on Page 3.
        // Pick an unaligned currentStepIndex so unchunked currentTask would differ from currentVerse=10.
        final expectedPage = getMedinaMushafPageNumber(2, 10);
        final wrongPage = getMedinaMushafPageNumber(2, 1);
        expect(expectedPage, isNot(wrongPage));

        final snapshot = ActiveSessionSnapshot(
          sessionId: 'nv_test_chunked',
          sessionType: HifzSessionType.newVerses,
          nvSurahNumber: 2,
          nvRepeatStart: 1,
          nvStartVerse: 1,
          nvEndVerse: 15,
          nvChunkLongVerses: true,
          currentVerse: 10,
          currentStepIndex: 1,
          currentMode: 'visible',
          currentTally: 2,
          targetTally: 5,
          lastUpdatedTimestamp: DateTime.now().millisecondsSinceEpoch,
        );

        await _pumpHifzScreen(
          tester,
          settings: settings,
          foundationRepo: repo,
          resumeSnapshot: snapshot,
          surahNumber: 2,
          startVerse: 1,
          endVerse: 15,
        );

        expect(repo.fetchedPages, isNotEmpty);
        expect(repo.fetchedPages.first, expectedPage);
        expect(repo.fetchedPages.contains(wrongPage), isFalse);

        final pageView = tester.widget<PageView>(find.byType(PageView));
        expect(pageView.controller?.keepPage, isFalse);
        expect(pageView.controller?.initialPage, expectedPage - 1);
      },
    );
  });
}
