import 'dart:async';
import 'dart:convert';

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
import 'package:thai_quran_app/services/indopak_text_service.dart';
import 'package:thai_quran_app/widgets/reading_typography_pickers.dart';
import 'package:thai_quran_app/widgets/tafsir_viewer.dart';
import 'package:thai_quran_app/widgets/verse_card.dart';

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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    IndoPakTextService.instance.resetForTest();
  });

  test('SettingsProvider defaults WBW, transliteration, and tajweed to false and resets cleanly', () async {
    final settings = await _loadSettings();
    expect(settings.showWordByWord, isFalse);
    expect(settings.showTransliteration, isFalse);
    expect(settings.showTajweedColors, isFalse);
    expect(settings.arabicFontFamily, 'UthmanicHafs');
    expect(settings.thaiFontFamily, 'Noto Sans Thai');
    expect(settings.preferredMushafId, 2);

    settings.toggleShowWordByWord(true);
    await settings.setShowTransliteration(true);
    await settings.setArabicScriptStyle(
      fontFamily: 'IndoPak',
      tajweedColors: true,
    );
    expect(settings.arabicFontFamily, 'IndoPak');
    expect(settings.showTajweedColors, isFalse);

    await settings.setThaiFontFamily('Sarabun');
    expect(settings.thaiFontFamily, 'Sarabun');

    await settings.resetToDefaults();
    expect(settings.showWordByWord, isFalse);
    expect(settings.showTransliteration, isFalse);
    expect(settings.showTajweedColors, isFalse);
    expect(settings.arabicFontFamily, 'UthmanicHafs');
    expect(settings.thaiFontFamily, 'Noto Sans Thai');
    expect(settings.preferredMushafId, 2);
  });

  testWidgets('ArabicScriptStyleSelector and ThaiReadingFontSelector switch styles', (tester) async {
    final settings = await _loadSettings();
    final colors = settings.getAppColors();

    await tester.pumpWidget(
      _wrapWithProviders(
        settings: settings,
        child: Consumer<SettingsProvider>(
          builder: (context, live, _) {
            return Column(
              children: [
                ArabicScriptStyleSelector(
                  settings: live,
                  colors: colors,
                  isThai: true,
                  isDark: false,
                ),
                const SizedBox(height: 12),
                ThaiReadingFontSelector(
                  settings: live,
                  colors: colors,
                  isThai: true,
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.text('อุษมานี'), findsOneWidget);
    expect(find.text('ตัจญ์วีด'), findsOneWidget);
    expect(find.text('มะญีดี'), findsOneWidget);
    expect(find.text('สารบรรณ (Sarabun)'), findsOneWidget);

    await tester.tap(find.text('ตัจญ์วีด'));
    await tester.pump();
    expect(settings.arabicFontFamily, 'UthmanicHafs');
    expect(settings.showTajweedColors, isTrue);

    await tester.tap(find.text('มะญีดี'));
    await tester.pump();
    expect(settings.arabicFontFamily, 'IndoPak');
    expect(settings.showTajweedColors, isFalse);

    await tester.tap(find.text('สารบรรณ (Sarabun)'));
    await tester.pump();
    expect(settings.thaiFontFamily, 'Sarabun');
  });

  testWidgets('VerseCard renders IndoPakNastaleeq at 1.08x and Sarabun Thai translation', (tester) async {
    IndoPakTextService.instance.loadFromJsonString(
      jsonEncode([
        {
          'surah_id': 1,
          'ayah_number': 1,
          'indopak_text': 'بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِیْمِ',
        },
      ]),
    );

    final settings = await _loadSettings();
    await settings.setArabicFontFamily('IndoPak');
    await settings.setShowTajweedColors(true);
    await settings.setThaiFontFamily('Sarabun');

    final verse = Verse(
      id: '1',
      surahId: '1',
      arabic: 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
      thaiV3: 'ด้วยพระนามของอัลลอฮฺ ผู้ทรงกรุณาปรานี ผู้ทรงเมตตาเสมอ',
      thaiV2: '',
      english: 'In the name of Allah',
    );

    await tester.pumpWidget(
      _wrapWithProviders(
        settings: settings,
        child: VerseCard(
          verse: verse,
          repository: QuranRepository(),
          index: 0,
        ),
      ),
    );
    await tester.pump();

    final richTexts = tester.widgetList<RichText>(find.byType(RichText)).toList();
    final arabicRichText = richTexts.firstWhere(
      (rt) => rt.text.toPlainText().contains('بِسْمِ اللّٰهِ'),
    );
    final arabicSpan = arabicRichText.text as TextSpan;
    expect(arabicSpan.style?.fontFamily, 'IndoPakNastaleeq');
    expect(
      arabicSpan.style?.fontSize,
      closeTo(settings.arabicFontSize * 1.08, 0.01),
    );
    expect(arabicSpan.style?.height, 1.85);

    final thaiRichText = richTexts.firstWhere(
      (rt) => rt.text
          .toPlainText()
          .replaceAll('\u2060', '')
          .replaceAll('\u200B', '')
          .contains('ด้วยพระนามของอัลลอฮฺ'),
    );
    final thaiSpan = thaiRichText.text as TextSpan;
    final firstChildStyle =
        thaiSpan.children != null && thaiSpan.children!.isNotEmpty
            ? thaiSpan.children!.first.style
            : thaiSpan.style;
    expect(firstChildStyle?.fontFamily, contains('Sarabun'));
  });

  testWidgets('TafsirViewer uses Sarabun for Thai tafsir prose when selected', (tester) async {
    final settings = await _loadSettings();
    await settings.setThaiFontFamily('Sarabun');

    await tester.pumpWidget(
      _wrapWithProviders(
        settings: settings,
        child: const TafsirViewer(
          surahId: '1',
          verseId: '1',
          isThai: true,
          shortTafsir: 'คำอธิบายอายะฮฺตัวอย่างในภาษาไทย',
        ),
      ),
    );
    await tester.pump();

    final selectable = tester.widget<SelectableText>(
      find.byType(SelectableText),
    );
    expect(selectable.style?.fontFamily, contains('Sarabun'));
  });
}
