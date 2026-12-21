import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:thai_quran_app/services/tazkirul_tafsir_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  group('SurahTazkirulData & TazkirulPassage', () {
    test('parses JSON and resolves multi-verse ranges cleanly', () {
      final data = SurahTazkirulData.fromJson({
        'surah_id': 1,
        'passages': [
          {
            'id': 1,
            'verse_range': '1:1',
            'paragraphs': ['เริ่มต้นด้วยพระนามของอัลลอฮฺ'],
            'has_editorial_note': false,
          },
          {
            'id': 2,
            'verse_range': '1:2-1:7',
            'paragraphs': [
              'ย่อหน้าแรก',
              'ย่อหน้าสอง [หมายเหตุ: คำอธิบายเพิ่มเติมจากบรรณาธิการ]',
            ],
            'has_editorial_note': true,
          },
        ],
        'ayah_to_passage': {
          '1': 1,
          '2': 2,
          '7': 2,
        },
      });

      final p1 = data.resolvePassage('1');
      final p7 = data.resolvePassage('7');
      final missing = data.resolvePassage('99');

      expect(p1?.verseRange, '1:1');
      expect(p1?.isMultiVerseRange, isFalse);
      expect(p7?.verseRange, '1:2-1:7');
      expect(p7?.isMultiVerseRange, isTrue);
      expect(p7?.paragraphs.length, 2);
      expect(missing, isNull);
    });
  });

  group('splitEditorialNoteSegments', () {
    test('splits inline editorial note callouts from prose', () {
      const input =
          'เนื้อหาหลักตอนต้น [หมายเหตุ: นี่คือหมายเหตุประกอบ] และเนื้อหาต่อท้าย';
      final segments = splitEditorialNoteSegments(input);

      expect(segments.length, 3);
      expect(segments[0].isEditorialNote, isFalse);
      expect(segments[0].text, 'เนื้อหาหลักตอนต้น ');
      expect(segments[1].isEditorialNote, isTrue);
      expect(segments[1].text, 'นี่คือหมายเหตุประกอบ');
      expect(segments[2].isEditorialNote, isFalse);
      expect(segments[2].text, ' และเนื้อหาต่อท้าย');
    });

    test('returns single plain segment when no editorial note exists', () {
      final segments = splitEditorialNoteSegments('ข้อความธรรมดาไม่มีหมายเหตุ');
      expect(segments.length, 1);
      expect(segments.first.isEditorialNote, isFalse);
      expect(segments.first.text, 'ข้อความธรรมดาไม่มีหมายเหตุ');
    });

    test('splits English [Note: ...] callouts cleanly', () {
      const input = 'Main text [Note: Editorial clarification] and more.';
      final segments = splitEditorialNoteSegments(input);
      expect(segments.length, 3);
      expect(segments[0].isEditorialNote, isFalse);
      expect(segments[1].isEditorialNote, isTrue);
      expect(segments[1].text, 'Editorial clarification');
      expect(segments[2].isEditorialNote, isFalse);
    });
  });

  group('TazkirulTafsirService lang-scoped CDN & cache', () {
    late Directory tempSupportDir;

    setUp(() async {
      TazkirulTafsirService().clearCache();
      tempSupportDir =
          await Directory.systemTemp.createTemp('tazkirul_tafsir_test_');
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

    test('fetches English vs Thai URLs and isolates memory & disk caches', () async {
      final requestedUris = <Uri>[];
      final client = MockClient((request) async {
        requestedUris.add(request.url);
        final isEn = request.url.path.contains('/en/');
        final payload = jsonEncode({
          'surah_id': 112,
          'passages': [
            {
              'id': isEn ? 2 : 1,
              'verse_range': '112:1-112:4',
              'paragraphs': [isEn ? 'English Tazkirul' : 'ไทยตัซกีรุล'],
              'has_editorial_note': false,
            },
          ],
          'ayah_to_passage': {'1': isEn ? 2 : 1},
        });
        return http.Response.bytes(
          utf8.encode(payload),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = TazkirulTafsirService();
      final enData = await service.loadSurah(112, lang: 'en', httpClient: client);
      final thData = await service.loadSurah(112, lang: 'th', httpClient: client);

      expect(
        requestedUris.map((u) => u.toString()).toList(),
        [
          'https://cdn.quran-th.com/data/tafsir/tazkirul/en/112.json',
          'https://cdn.quran-th.com/data/tafsir/tazkirul/112.json',
        ],
      );
      expect(enData.resolvePassage('1')?.paragraphs.first, 'English Tazkirul');
      expect(thData.resolvePassage('1')?.paragraphs.first, 'ไทยตัซกีรุล');
      expect(
        service.getCachedSurah(112, lang: 'en')?.resolvePassage('1')?.id,
        2,
      );
      expect(
        service.getCachedSurah(112, lang: 'th')?.resolvePassage('1')?.id,
        1,
      );
      expect(
        await File('${tempSupportDir.path}/tafsir/tazkirul/en_112.json').exists(),
        isTrue,
      );
      expect(
        await File('${tempSupportDir.path}/tafsir/tazkirul/112.json').exists(),
        isTrue,
      );

      // Clear memory cache and verify offline disk fallback for both languages.
      service.clearCache();
      final offlineClient = MockClient((_) async => http.Response('Offline', 503));
      final enDisk =
          await service.loadSurah(112, lang: 'en', httpClient: offlineClient);
      final thDisk =
          await service.loadSurah(112, lang: 'th', httpClient: offlineClient);
      expect(enDisk.resolvePassage('1')?.id, 2);
      expect(thDisk.resolvePassage('1')?.id, 1);
    });
  });
}
