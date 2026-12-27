import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/data/quran_repository.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/models/verse.dart';
import 'package:thai_quran_app/providers/local_reading_provider.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';
import 'package:thai_quran_app/providers/notes_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/stats_provider.dart';
import 'package:thai_quran_app/providers/supabase_provider.dart';
import 'package:thai_quran_app/providers/thai_text_protection_provider.dart';
import 'package:thai_quran_app/providers/translation_manager_provider.dart';
import 'package:thai_quran_app/screens/mushaf_reader_screen.dart';
import 'package:thai_quran_app/services/indopak_text_service.dart';
import 'package:thai_quran_app/services/tajweed_service.dart';
import 'package:thai_quran_app/widgets/tajweed_text.dart';

MushafPage _fakePage(int mushafId, int pageNumber) {
  final words = [
    const MushafWord(
      text: 'بِسْمِ',
      verseKey: '1:1',
      lineNumber: 1,
      position: 1,
    ),
    const MushafWord(
      text: 'ٱللَّهِ',
      verseKey: '1:1',
      lineNumber: 1,
      position: 2,
    ),
  ];
  return MushafPage(
    mushafId: mushafId,
    pageNumber: pageNumber,
    verses: [
      MushafVerse(
        verseKey: '1:1',
        surahId: '1',
        verseId: '1',
        words: words,
      ),
    ],
    lines: [words],
  );
}

class _FakeFoundationRepository extends QuranFoundationRepository {
  @override
  Future<bool> loadFontForPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async =>
      true;

  @override
  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async =>
      _fakePage(mushafId, pageNumber);

  @override
  Future<int> countOfflinePages({
    required int mushafId,
    bool isDark = false,
  }) async =>
      mushafId == 6 ? 610 : 0;
}

class _FakeQuranRepository extends QuranRepository {
  final Map<String, Verse> _verses;

  _FakeQuranRepository(this._verses);

  @override
  Future<void> init() async {}

  @override
  Verse? getVerse(String surahId, String verseId) =>
      _verses['$surahId:$verseId'];

  @override
  List<Verse> getSurahVerses(String surahId) =>
      _verses.values.where((v) => v.surahId == surahId).toList();

  @override
  Future<String> fetchArabicVerse(String surahId, String verseId) async =>
      _verses['$surahId:$verseId']?.arabic ?? '';

  @override
  String getSurahName(String surahId, {bool? isThai}) =>
      (isThai ?? true) ? 'อัล-ฟาติหะฮฺ' : 'Al-Fatihah';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const justAudioChannel = MethodChannel('com.ryanheise.just_audio.methods');
  const audioSessionChannel = MethodChannel('com.ryanheise.audio_session');
  const appLinksMethodChannel = MethodChannel('com.llfbandit.app_links/messages');
  const appLinksEventChannel = EventChannel('com.llfbandit.app_links/events');

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'languageCode': 'en'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (message) async => const StandardMessageCodec().encodeMessage(<Object?>[]),
    );
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
        ),
      );
    } catch (_) {}
    await TajweedService.load(mushafId: 21);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({'languageCode': 'en'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioSessionChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          justAudioChannel,
          (_) async => <String, dynamic>{},
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(appLinksMethodChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(
          appLinksEventChannel,
          MockStreamHandler.inline(onListen: (_, _) {}),
        );
    IndoPakTextService.instance.loadFromJsonString(
      jsonEncode([
        {
          'surah_id': 1,
          'ayah_number': 1,
          'indopak_text': 'بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِیْمِ',
        },
      ]),
    );
  });

  tearDown(() {
    IndoPakTextService.instance.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(justAudioChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(audioSessionChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(appLinksMethodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockStreamHandler(appLinksEventChannel, null);
  });

  testWidgets(
    'Mushaf list view follows selected Mushaf edition instead of Meaning Mode IndoPak/Tajweed settings',
    (tester) async {
      tester.view.physicalSize = const Size(600, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final settings = SettingsProvider();
      settings.setLanguageCode('en');
      // Simulate user selecting Majeedi (IndoPak) + Tajweed in Meaning Mode.
      await settings.setArabicScriptStyle(
        fontFamily: 'IndoPak',
        tajweedColors: false,
      );
      await settings.setShowTajweedColors(true);

      final mushafReading = MushafReadingProvider();
      await mushafReading.openFreeRead(6);

      final foundationRepo = _FakeFoundationRepository();
      final quranRepo = _FakeQuranRepository({
        '1:1': Verse(
          id: '1',
          surahId: '1',
          arabic: 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
          thaiV3: 'ด้วยพระนามของอัลลอฮฺ',
          thaiV2: '',
          english: 'In the name of Allah',
        ),
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider(create: (_) => LocalReadingProvider()),
            ChangeNotifierProvider<MushafReadingProvider>.value(
              value: mushafReading,
            ),
            ChangeNotifierProvider(create: (_) => MushafAudioProvider()),
            ChangeNotifierProvider(create: (_) => StatsProvider()),
            ChangeNotifierProvider(create: (_) => SupabaseProvider()),
            ChangeNotifierProvider(create: (_) => NotesProvider()),
            ChangeNotifierProvider(
              create: (_) => TranslationManagerProvider(),
            ),
            ChangeNotifierProvider(
              create: (_) => ThaiTextProtectionProvider(),
            ),
          ],
          child: MaterialApp(
            home: MushafReaderScreen(
              quranRepository: quranRepo,
              foundationRepository: foundationRepo,
              initialPage: 1,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Switch to Mushaf List View.
      await tester.tap(find.byTooltip('Toggle Translation'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();

      RichText findArabicRowRichText() {
        return tester.widgetList<RichText>(find.byType(RichText)).firstWhere(
          (rt) {
            final plain = rt.text.toPlainText();
            return plain.contains('بِسْمِ') &&
                (rt.text is TextSpan) &&
                ((rt.text as TextSpan).style?.fontFamily == 'IndoPakNastaleeq' ||
                    (rt.text as TextSpan).style?.fontFamily == 'UthmanicHafs');
          },
        );
      }

      // 1) Mushaf = 6 (Majeedi): list view renders IndoPakNastaleeq.
      var arabicText = findArabicRowRichText();
      expect((arabicText.text as TextSpan).style?.fontFamily, 'IndoPakNastaleeq');
      expect(find.byType(TajweedText), findsNothing);

      // 2) Open Mushaf settings sheet and switch to Madinah (1405H, mushafId = 2).
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Madinah'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Close settings sheet.
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      // List view must now render UthmanicHafs (NOT stuck in IndoPakNastaleeq or Tajweed).
      expect(mushafReading.displayMushafId, 2);
      arabicText = findArabicRowRichText();
      expect((arabicText.text as TextSpan).style?.fontFamily, 'UthmanicHafs');
      expect(find.byType(TajweedText), findsNothing);

      // 3) Open Mushaf settings and toggle Tajweed Colors on 1405H -> mushafId = 21.
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byType(Switch).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(mushafReading.displayMushafId, 21);
      expect(find.byType(TajweedText), findsOneWidget);

      // 4) Switch back to Majeedi (mushafId = 6) -> list view switches back to IndoPakNastaleeq.
      await tester.tap(find.byIcon(Icons.settings_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Majeedi'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(mushafReading.displayMushafId, 6);
      arabicText = findArabicRowRichText();
      expect((arabicText.text as TextSpan).style?.fontFamily, 'IndoPakNastaleeq');

      // Clean up timers on MushafReaderScreen.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
