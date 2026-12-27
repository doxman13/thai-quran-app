import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/services/indopak_text_service.dart';
import 'package:thai_quran_app/services/tajweed_service.dart';
import 'package:thai_quran_app/theme/arabic_reading_typography.dart';
import 'package:thai_quran_app/widgets/arabic_verse_text.dart';
import 'package:thai_quran_app/widgets/tajweed_text.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await TajweedService.load(mushafId: 11);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    IndoPakTextService.instance.resetForTest();
  });

  tearDown(() {
    IndoPakTextService.instance.resetForTest();
  });

  group('ArabicScriptMode resolvers stay strictly isolated', () {
    test('resolveMeaningArabicScript respects SettingsProvider only', () async {
      final settings = SettingsProvider();
      await settings.setPreferredMushafId(6); // Must not affect Meaning Mode.

      await settings.setArabicScriptStyle(
        fontFamily: 'UthmanicHafs',
        tajweedColors: false,
      );
      expect(resolveMeaningArabicScript(settings), ArabicScriptMode.uthmani);

      await settings.setArabicScriptStyle(
        fontFamily: 'UthmanicHafs',
        tajweedColors: true,
      );
      expect(resolveMeaningArabicScript(settings), ArabicScriptMode.tajweed);

      await settings.setArabicScriptStyle(
        fontFamily: 'IndoPak',
        tajweedColors: false,
      );
      expect(resolveMeaningArabicScript(settings), ArabicScriptMode.indopak);
    });

    test('resolveMushafArabicScript ignores Meaning Mode IndoPak/Tajweed', () {
      expect(resolveMushafArabicScript(2), ArabicScriptMode.uthmani);
      expect(resolveMushafArabicScript(1), ArabicScriptMode.uthmani);
      expect(
        resolveMushafArabicScript(19, v4TajweedEnabled: false),
        ArabicScriptMode.uthmani,
      );
      expect(
        resolveMushafArabicScript(19, v4TajweedEnabled: true),
        ArabicScriptMode.tajweed,
      );
      expect(resolveMushafArabicScript(21), ArabicScriptMode.tajweed);
      expect(resolveMushafArabicScript(6), ArabicScriptMode.indopak);
      expect(
        resolveMushafArabicScript(6, v4TajweedEnabled: true),
        ArabicScriptMode.indopak,
      );
    });

    test('arabicReadingTextStyle applies 1.08x / 1.85 calibration for IndoPak', () {
      final uthmani = arabicReadingTextStyle(
        ArabicScriptMode.uthmani,
        baseFontSize: 24,
      );
      expect(uthmani.fontFamily, 'UthmanicHafs');
      expect(uthmani.fontSize, 24);
      expect(uthmani.height, 2.0);

      final indopak = arabicReadingTextStyle(
        ArabicScriptMode.indopak,
        baseFontSize: 24,
      );
      expect(indopak.fontFamily, 'IndoPakNastaleeq');
      expect(indopak.fontSize, closeTo(24 * 1.08, 0.001));
      expect(indopak.height, 1.85);
    });
  });

  group('ArabicVerseText widget rendering', () {
    testWidgets('renders Uthmani, IndoPak, and Tajweed accurately', (tester) async {
      IndoPakTextService.instance.loadFromJsonString(
        jsonEncode([
          {
            'surah_id': 1,
            'ayah_number': 1,
            'indopak_text': 'بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِیْمِ',
          },
        ]),
      );

      Widget wrap(ArabicScriptMode mode) {
        return MaterialApp(
          home: Scaffold(
            body: ArabicVerseText(
              scriptMode: mode,
              surahId: 1,
              verseId: 1,
              uthmaniText: 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
              fontSize: 24,
              color: Colors.black,
            ),
          ),
        );
      }

      await tester.pumpWidget(wrap(ArabicScriptMode.indopak));
      await tester.pump();
      final indopakRt = tester.widget<RichText>(find.byType(RichText));
      expect(
        (indopakRt.text as TextSpan).style?.fontFamily,
        'IndoPakNastaleeq',
      );
      expect(
        indopakRt.text.toPlainText(),
        contains('بِسْمِ اللّٰهِ'),
      );

      await tester.pumpWidget(wrap(ArabicScriptMode.uthmani));
      await tester.pump();
      final uthmaniRt = tester.widget<RichText>(find.byType(RichText));
      expect(
        (uthmaniRt.text as TextSpan).style?.fontFamily,
        'UthmanicHafs',
      );

      await tester.pumpWidget(wrap(ArabicScriptMode.tajweed));
      await tester.pump();
      expect(find.byType(TajweedText), findsOneWidget);
    });
  });
}
