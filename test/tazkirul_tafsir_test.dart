import 'package:flutter_test/flutter_test.dart';
import 'package:thai_quran_app/services/tazkirul_tafsir_service.dart';

void main() {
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
  });
}
