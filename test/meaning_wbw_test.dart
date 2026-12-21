import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thai_quran_app/data/quran_repository.dart';
import 'package:thai_quran_app/models/verse.dart';
import 'package:thai_quran_app/providers/local_reading_provider.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/notes_provider.dart';
import 'package:thai_quran_app/providers/progress_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/stats_provider.dart';
import 'package:thai_quran_app/providers/thai_text_protection_provider.dart';
import 'package:thai_quran_app/providers/translation_manager_provider.dart';
import 'package:thai_quran_app/widgets/tafsir_viewer.dart';
import 'package:thai_quran_app/widgets/transliteration_guide_sheet.dart';
import 'package:thai_quran_app/widgets/verse_card.dart';
import 'package:thai_quran_app/widgets/word_by_word_strip.dart';

Future<SettingsProvider> _loadSettings() async {
  final completer = Completer<void>();
  final settings = SettingsProvider();
  void listener() {
    if (!completer.isCompleted) completer.complete();
  }

  settings.addListener(listener);
  await completer.future.timeout(const Duration(seconds: 2));
  settings.removeListener(listener);
  return settings;
}

Widget _wrapWithProviders({
  required SettingsProvider settings,
  required Widget child,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider(create: (_) => MushafAudioProvider()),
      ChangeNotifierProvider(create: (_) => ProgressProvider()),
      ChangeNotifierProvider(create: (_) => NotesProvider()),
      ChangeNotifierProvider(create: (_) => LocalReadingProvider()),
      ChangeNotifierProvider(create: (_) => StatsProvider()),
      ChangeNotifierProvider(create: (_) => TranslationManagerProvider()),
      ChangeNotifierProvider(create: (_) => ThaiTextProtectionProvider()),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      );
    } catch (_) {}
  });

  test('VerseCardController updateState forceNotify notifies when callbacks bind', () {
    final controller = VerseCardController();
    var notifications = 0;
    controller.addListener(() => notifications++);

    // Setting unchanged defaults with forceNotify: false should not notify
    controller.updateState(
      isAudioPlaying: false,
      isAudioLoading: false,
      showTafsirBox: false,
      showAuditBox: false,
      hasTafsir: false,
      isBookmarked: false,
      isFavorited: false,
    );
    expect(notifications, 0);

    // Binding callbacks uses forceNotify: true so action bar updates onPress handlers
    controller.showWordByWord = () {};
    controller.updateState(
      isAudioPlaying: false,
      isAudioLoading: false,
      showTafsirBox: false,
      showAuditBox: false,
      hasTafsir: false,
      isBookmarked: false,
      isFavorited: false,
      forceNotify: true,
    );
    expect(notifications, 1);
  });

  testWidgets(
    'VerseCard renders WordByWordView in both portrait and landscape and binds showWordByWord',
    (tester) async {
      SharedPreferences.setMockInitialValues({'showWordByWord': true});
      final settings = await _loadSettings();
      final repo = QuranRepository();
      final controller = VerseCardController();
      final verse = Verse(
        id: '1',
        surahId: '1',
        arabic: 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
        thaiV3: 'ด้วยพระนามแห่งอัลลอฮฺ',
        thaiV2: '',
        english: 'In the name of Allah',
      );

      // 1. Portrait mode
      await tester.pumpWidget(
        _wrapWithProviders(
          settings: settings,
          child: VerseCard(
            verse: verse,
            repository: repo,
            index: 0,
            splitLandscape: false,
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(settings.showWordByWord, isTrue);
      expect(find.byType(WordByWordView), findsOneWidget);
      expect(controller.showWordByWord, isNotNull);

      // 2. Landscape split mode: full-width WBW rendered above translation & Arabic
      tester.view.physicalSize = const Size(900, 440);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrapWithProviders(
          settings: settings,
          child: VerseCard(
            key: const ValueKey('landscape_card'),
            verse: verse,
            repository: repo,
            index: 0,
            splitLandscape: true,
            controller: controller,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(WordByWordView), findsOneWidget);
      final wbwRect = tester.getRect(find.byType(WordByWordView));
      expect(wbwRect.width, greaterThan(600));
    },
  );

  test('joinWbwTransliteration joins tokens cleanly and skips ayah-end markers', () {
    final joined = joinWbwTransliteration([
      {'char_type': 'word', 'transliteration': "bis'mi"},
      {'char_type': 'word', 'transliteration': 'l-lahi'},
      {'char_type': 'word', 'transliteration': '  l-raḥmāni '},
      {'char_type': 'word', 'transliteration': ''},
      {'char_type': 'word', 'transliteration': null},
      {'char_type': 'word', 'transliteration': 'l-raḥīmi'},
      {'char_type': 'end', 'transliteration': '1'},
    ]);
    expect(joined, "bis'mi l-lahi l-raḥmāni l-raḥīmi");
  });

  test('SettingsProvider defaults showTransliteration to false and persists changes', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await _loadSettings();
    expect(settings.showTransliteration, isFalse);

    await settings.setShowTransliteration(true);
    expect(settings.showTransliteration, isTrue);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('showTransliteration'), isTrue);
  });

  test('kTransliterationGuideItems contains all 13 verified symbols and WBW audio URLs', () {
    expect(kTransliterationGuideItems.length, 13);
    for (final item in kTransliterationGuideItems) {
      expect(item.audioUrl, startsWith('https://audio.qurancdn.com/wbw/'));
      expect(item.audioUrl, endsWith('.mp3'));
      expect(item.descriptionTh, isNotEmpty);
      expect(item.descriptionEn, isNotEmpty);
    }
  });

  testWidgets('TransliterationGuideSheet renders single-language Thai callout and guide symbols', (tester) async {
    SharedPreferences.setMockInitialValues({'languageCode': 'th'});
    final settings = await _loadSettings();

    await tester.pumpWidget(
      _wrapWithProviders(
        settings: settings,
        child: const SizedBox(
          height: 600,
          child: TransliterationGuideSheet(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('คู่มืออ่านอักษรอังกฤษ'), findsOneWidget);
    expect(
      find.textContaining('คำอ่านอักษรอังกฤษเป็นตัวช่วยฝึกอ่านเบื้องต้นเท่านั้น'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Transliteration is a beginner learning aid only'),
      findsNothing,
    );
    expect(find.text('dh'), findsOneWidget);
    expect(find.text('dhālika'), findsOneWidget);
  });

  testWidgets('TransliterationGuideSheet renders pure English when languageCode is en', (tester) async {
    SharedPreferences.setMockInitialValues({'languageCode': 'en'});
    final settings = await _loadSettings();

    await tester.pumpWidget(
      _wrapWithProviders(
        settings: settings,
        child: const SizedBox(
          height: 600,
          child: TransliterationGuideSheet(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transliteration Guide'), findsOneWidget);
    expect(
      find.textContaining('Transliteration is a beginner learning aid only'),
      findsOneWidget,
    );
    expect(
      find.textContaining('คำอ่านอักษรอังกฤษเป็นตัวช่วยฝึกอ่านเบื้องต้นเท่านั้น'),
      findsNothing,
    );
  });

  test('TafsirViewer.resolveTafsirLanguage routes Thai vs English/Malay translations', () {
    expect(TafsirViewer.resolveTafsirLanguage('th'), 'th');
    expect(TafsirViewer.resolveTafsirLanguage('en'), 'en');
    expect(TafsirViewer.resolveTafsirLanguage('ms'), 'en');
  });
}
