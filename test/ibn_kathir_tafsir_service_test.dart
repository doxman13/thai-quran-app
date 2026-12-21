import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/services/ibn_kathir_tafsir_service.dart';
import 'package:thai_quran_app/services/tazkirul_tafsir_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  late Directory tempSupportDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    IbnKathirTafsirService.instance.clearMemoryCache();
    tempSupportDir =
        await Directory.systemTemp.createTemp('ibn_kathir_tafsir_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      return tempSupportDir.path;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempSupportDir.exists()) {
      await tempSupportDir.delete(recursive: true);
    }
  });

  group('splitIbnKathirLeadingTranslation', () {
    test('keeps multi-ayah consecutive parenthesized translations together', () {
      const input =
          '(1. อะลิฟ ลาม มีม) (2. คัมภีร์นี้) (3. บรรดาผู้ศรัทธา) '
          '(4. และบรรดาผู้ศรัทธาในสิ่งที่ถูกประทาน) (5. ชนเหล่านั้นอยู่บนทางนำ) '
          'ท่านอิบนุอับบาสกล่าวว่า...';
      final result = splitIbnKathirLeadingTranslation(input);

      expect(result, isNotNull);
      expect(
        result!.transText,
        '(1. อะลิฟ ลาม มีม) (2. คัมภีร์นี้) (3. บรรดาผู้ศรัทธา) '
        '(4. และบรรดาผู้ศรัทธาในสิ่งที่ถูกประทาน) (5. ชนเหล่านั้นอยู่บนทางนำ)',
      );
      expect(result.ayahRef, isNull);
      expect(result.rest, 'ท่านอิบนุอับบาสกล่าวว่า...');
    });

    test('handles nested parentheses inside translation', () {
      const input = '(โอ้มนุษยชาติเอ๋ย (ทั้งมวล) จงเคารพภักดี) (2:21) คำอธิบายต่อ';
      final result = splitIbnKathirLeadingTranslation(input);

      expect(result, isNotNull);
      expect(result!.transText, '(โอ้มนุษยชาติเอ๋ย (ทั้งมวล) จงเคารพภักดี)');
      expect(result.ayahRef, '(2:21)');
      expect(result.rest, 'คำอธิบายต่อ');
    });

    test('handles closing quote before parenthesized ayah ref ” (83:14)', () {
      const input = '(มิใช่เช่นนั้น แต่สนิมได้จับหัวใจของพวกเขา)” (83:14) นั่นหมายถึงบาป';
      final result = splitIbnKathirLeadingTranslation(input);

      expect(result, isNotNull);
      expect(result!.transText, '(มิใช่เช่นนั้น แต่สนิมได้จับหัวใจของพวกเขา)”');
      expect(result.ayahRef, '(83:14)');
      expect(result.rest, 'นั่นหมายถึงบาป');
    });

    test('normalizes bare ayah references to parenthesized form', () {
      const input = '(พวกเจ้าจะไม่ได้รับคุณธรรมเลย) 3:92 จนกว่าพวกเจ้าจะบริจาค';
      final result = splitIbnKathirLeadingTranslation(input);

      expect(result, isNotNull);
      expect(result!.transText, '(พวกเจ้าจะไม่ได้รับคุณธรรมเลย)');
      expect(result.ayahRef, '(3:92)');
      expect(result.rest, 'จนกว่าพวกเจ้าจะบริจาค');

      final range = splitIbnKathirLeadingTranslation('(ข้อความ) 15:14-15 ต่อ');
      expect(range?.ayahRef, '(15:14-15)');

      final comma = splitIbnKathirLeadingTranslation('(ข้อความ) 3:124,125 ต่อ');
      expect(comma?.ayahRef, '(3:124,125)');
    });

    test('supports leading quote before opening parenthesis', () {
      const input = '“(แท้จริงอัลลอฮฺทรงอยู่กับผู้อดทน) 2:153” และพระองค์ทรงช่วยเหลือ';
      final result = splitIbnKathirLeadingTranslation(input);

      expect(result, isNotNull);
      expect(result!.transText, '“(แท้จริงอัลลอฮฺทรงอยู่กับผู้อดทน) (2:153)”');
      expect(result.ayahRef, isNull);
      expect(result.rest, 'และพระองค์ทรงช่วยเหลือ');
    });

    test('matches Bismillah prefix as full translation', () {
      const input = 'ด้วยพระนามของอัลลอฮฺ ผู้ทรงกรุณาปรานี ผู้ทรงเมตตาเสมอ';
      final result = splitIbnKathirLeadingTranslation(input);

      expect(result, isNotNull);
      expect(result!.transText, input);
      expect(result.ayahRef, isNull);
      expect(result.rest, isEmpty);
    });

    test('treats unclosed opening parenthesis as multi-paragraph quote', () {
      const input = '(และจงรำลึกเมื่อเราได้กล่าวแก่มลาอิกะฮฺว่า จงสุญูดต่ออาดัม';
      final result = splitIbnKathirLeadingTranslation(input);

      expect(result, isNotNull);
      expect(result!.transText, input);
      expect(result.ayahRef, isNull);
      expect(result.rest, isEmpty);
    });

    test('handles dash separator between consecutive translation groups', () {
      const input = '(ประโยคแรก) – (ประโยคสอง) (15:14-15) อธิบาย';
      final result = splitIbnKathirLeadingTranslation(input);

      expect(result, isNotNull);
      expect(result!.transText, '(ประโยคแรก) – (ประโยคสอง)');
      expect(result.ayahRef, '(15:14-15)');
      expect(result.rest, 'อธิบาย');
    });

    test('returns null for normal commentary paragraph', () {
      expect(
        splitIbnKathirLeadingTranslation(
          'ท่านอิบนุกะษีรกล่าวว่าอายะฮฺนี้ถูกประทานลงมา ณ นครมักกะฮฺ',
        ),
        isNull,
      );
      expect(splitIbnKathirLeadingTranslation('   '), isNull);
    });
  });

  group('sanitizeUthmanicArabic & buildUthmanicArabicSpans', () {
    test('normalizes problem glyphs and tanween pairs', () {
      const raw = 'قَالَ\u06DF وَ\u06E0 \u06E3 \u06EB\u25CC\u06DD \u064B\u06ED \u064C\u06E2 \u064B\u06E2 \u064D\u06ED | ١';
      final cleaned = sanitizeUthmanicArabic(raw);

      expect(cleaned, contains('\u06E1'));
      expect(cleaned, isNot(contains('\u06DF')));
      expect(cleaned, isNot(contains('\u06E0')));
      expect(cleaned, isNot(contains('\u06E3')));
      expect(cleaned, contains('\u06DC'));
      expect(cleaned, isNot(contains('\u06EB')));
      expect(cleaned, isNot(contains('\u25CC')));
      expect(cleaned, isNot(contains('\u06DD')));
      expect(cleaned, contains('\u064F\u06E2'));
      expect(cleaned, contains('\u064E\u06E2'));
      expect(cleaned, contains('\u0650\u06ED'));
      expect(cleaned.endsWith(' ١'), isTrue);
    });

    test('isolates Arabic punctuation into fallback font spans', () {
      const baseStyle = TextStyle(fontFamily: 'UthmanicHafs', fontSize: 22);
      final spans = buildUthmanicArabicSpans('نَعَمْ، هٰذَا؛ أَمْ؟', baseStyle);

      expect(spans.length, 6);
      expect(spans[0].text, 'نَعَمْ');
      expect(spans[0].style?.fontFamily, 'UthmanicHafs');
      expect(spans[1].text, '،');
      expect(spans[1].style?.fontFamily, isNot('UthmanicHafs'));
      expect(spans[3].text, '؛');
      expect(spans[3].style?.fontFamily, isNot('UthmanicHafs'));
      expect(spans[5].text, '؟');
      expect(spans[5].style?.fontFamily, isNot('UthmanicHafs'));
    });
  });

  group('SurahIbnKathirData.fromJson & resolvePassage', () {
    test('parses global passage IDs and resolves full or bare ayah keys', () {
      final data = SurahIbnKathirData.fromJson(<String, dynamic>{
        'surah_id': 2,
        'passages': [
          {
            'id': 7,
            'verse_range': '2:1-2:2',
            'verses': ['2:1', '2:2'],
            'est_minutes': 12,
            'blocks': [
              {'type': 'h1', 'text': 'ซูเราะฮฺอัลบะเกาะเราะฮฺ'},
              {'type': 'h2', 'text': 'หัวข้อที่หนึ่ง'},
              {'type': 'ar', 'text': 'الم'},
              {'type': 'p', 'text': '(อะลิฟ ลาม มีม) คำอธิบายย่อ'},
              {'type': 'h2', 'text': 'หัวข้อที่สอง'},
            ],
          },
        ],
        'ayah_to_passage': {
          '2:1': 7,
          '2:2': 7,
        },
      });

      final pByBare = data.resolvePassage(2, '1');
      final pByFull = data.resolvePassage(2, '2:2');
      final missing = data.resolvePassage(2, '999');

      expect(pByBare, isNotNull);
      expect(pByBare!.id, 7);
      expect(pByFull?.id, 7);
      expect(pByBare.isMultiVerseRange, isTrue);
      expect(pByBare.sectionCount, 2);
      expect(pByBare.estMinutes, 12);
      expect(pByBare.previewTeaser, '(อะลิฟ ลาม มีม) คำอธิบายย่อ');
      expect(missing, isNull);
    });
  });

  group('IbnKathirTafsirService 3-tier cache & prefs', () {
    test('retries once on 503, caches to disk atomically, and serves offline thereafter', () async {
      final payload = jsonEncode(<String, dynamic>{
        'surah_id': 112,
        'passages': [
          {
            'id': 600,
            'verse_range': '112:1-112:4',
            'verses': ['112:1', '112:2', '112:3', '112:4'],
            'est_minutes': 6,
            'blocks': [
              {'type': 'p', 'text': 'คำอธิบายซูเราะฮฺอัลอิคลาศ'},
            ],
          },
        ],
        'ayah_to_passage': {'112:1': 600},
      });

      var calls = 0;
      final retryClient = MockClient((request) async {
        calls++;
        if (calls == 1) return http.Response('Service Unavailable', 503);
        return http.Response.bytes(
          utf8.encode(payload),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = IbnKathirTafsirService.instance;
      final first = await service.loadSurah(112, httpClient: retryClient);
      expect(calls, 2);
      expect(first.resolvePassage(112, '1')?.id, 600);

      final diskFile =
          File('${tempSupportDir.path}/tafsir/ibn_kathir/112.json');
      expect(await diskFile.exists(), isTrue);

      // Clear memory cache and pass an always-failing client -> must hit disk cache offline!
      service.clearMemoryCache();
      final offlineClient = MockClient((_) async => http.Response('Offline', 503));
      final offlineLoaded =
          await service.loadSurah(112, httpClient: offlineClient);
      expect(offlineLoaded.resolvePassage(112, '1')?.id, 600);
    });

    test('throws IbnKathirLoadException on failure and never caches failed future', () async {
      var calls = 0;
      final failingClient = MockClient((_) async {
        calls++;
        return http.Response('Not found', 404);
      });

      final service = IbnKathirTafsirService.instance;
      await expectLater(
        () => service.loadSurah(113, httpClient: failingClient),
        throwsA(isA<IbnKathirLoadException>()),
      );
      expect(calls, 1);

      // Second attempt should hit network again rather than returning cached failure.
      final okClient = MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'surah_id': 113,
              'passages': [
                {
                  'id': 601,
                  'verse_range': '113:1',
                  'verses': ['113:1'],
                  'est_minutes': 3,
                  'blocks': [
                    {'type': 'p', 'text': 'อัลฟะลัก'},
                  ],
                },
              ],
              'ayah_to_passage': {'113:1': 601},
            }),
          ),
          200,
        );
      });
      final recovered = await service.loadSurah(113, httpClient: okClient);
      expect(recovered.resolvePassage(113, '1')?.id, 601);
    });

    test('persists progress, fontScale, paperTone, and TazkirulTafsirService source', () async {
      final ik = IbnKathirTafsirService.instance;
      await ik.saveProgress(1, 0, 0.42);
      expect(await ik.getProgress(1, 0), closeTo(0.42, 0.001));
      await ik.saveProgress(1, 0, 1.5);
      expect(await ik.getProgress(1, 0), 1.0);

      expect(await ik.getFontScale(), 'md');
      await ik.setFontScale('lg');
      expect(await ik.getFontScale(), 'lg');

      expect(await ik.getPaperTone(), 'system');
      await ik.setPaperTone('sepia');
      expect(await ik.getPaperTone(), 'sepia');

      final taz = TazkirulTafsirService();
      await taz.setSource(TafsirSourceId.ibnKathir);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(TazkirulTafsirService.prefStorageKey),
        'ibn_kathir',
      );
    });
  });
}
