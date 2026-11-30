import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:thai_quran_app/shared/share_slide_paginator.dart';

ShareCardLayoutMetrics _metricsFor({
  double width = 420,
  double height = 525,
  double scale = 1.0,
  bool isWidescreen = false,
}) {
  return ShareCardLayoutMetrics(
    cardWidth: width,
    cardHeight: height,
    isWidescreen: isWidescreen,
    compact: scale <= 0.90,
    hasFullVerseStack: false,
    arabicSize: 21.0 * scale,
    arabicLineHeight: 2.0,
    wbwArabicSize: 20.0 * scale,
    wbwMeaningSize: 10.0 * scale,
    meaningSize: 13.0 * scale,
    reflectionSize: 13.0 * scale,
    tafsirSize: 11.5 * scale,
    footnoteSize: 10.5 * scale,
    headerLabelSize: 12.0 * scale,
    reflectionLabelSize: 10.5 * scale,
    reflectionAuthorSize: 11.5 * scale,
    tafsirLabelSize: 11.0 * scale,
    footnoteLabelSize: 10.5 * scale,
    footerLabelSize: 11.0 * scale,
    bodyPadH: isWidescreen ? 34.0 : 26.0,
    bodyPadV: isWidescreen ? 12.0 : 16.0,
    sectionGap: 16.0,
    wbwGap: 16.0,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('share_slide_paginator unit tests', () {
    test('normalizeShareParagraphs collapses 3+ blank lines to \\n\\n', () {
      const raw = 'First\r\n\r\n\r\n\r\nSecond\n\n\nThird   \n\nFourth';
      expect(
        normalizeShareParagraphs(raw),
        'First\n\nSecond\n\nThird\n\nFourth',
      );
    });

    test('short verse stays on a single slide across all aspect ratios', () {
      for (final dims in const [
        (480.0, 480.0, false),
        (420.0, 525.0, false),
        (390.0, 693.0, false),
        (640.0, 360.0, true),
      ]) {
        final slides = paginateShareSlides(
          metrics: _metricsFor(
            width: dims.$1,
            height: dims.$2,
            isWidescreen: dims.$3,
          ),
          isThai: true,
          headerReferenceText: 'อัลฟาติหะฮฺ · 1:1',
          arabicText: 'بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ ١',
          translationText:
              'ด้วยพระนามของอัลลอฮฺ ผู้ทรงกรุณาปรานี ผู้ทรงเมตตาเสมอ',
          fontFamilyOverride: 'sans-serif',
        );
        expect(slides.length, 1);
        expect(slides.first.index, 0);
        expect(slides.first.total, 1);
        expect(slides.first.arabicSegment, isNotEmpty);
        expect(slides.first.translationSegment, isNotEmpty);
      }
    });

    test(
      'multi-paragraph Tadabbur reflection splits cleanly across slides with continuation header and zero Thai combining-mark corruption',
      () {
        final paragraphs = List.generate(
          10,
          (i) =>
              'ย่อหน้าที่ ${i + 1}: เมื่อเรานึกถึงความเมตตาของอัลลอฮฺในทุกวัน '
              'หัวใจที่เคยกังวลและเหนื่อยล้าจะค่อยๆ สงบลงด้วยความเชื่อมั่นว่าทุกสิ่งอยู่ภายใต้การดูแลของพระองค์',
        ).join('\n\n\n');

        final slides = paginateShareSlides(
          metrics: _metricsFor(width: 420, height: 525, scale: 1.0),
          isThai: true,
          headerReferenceText: 'ฆอฟิร · 40:49',
          arabicText:
              'وَقَالَ ٱلَّذِينَ فِي ٱلنَّارِ لِخَزَنَةِ جَهَنَّمَ ٱدۡعُواْ رَبَّكُمۡ ٤٩',
          translationText:
              'และบรรดาผู้ที่อยู่ในไฟนรกจะกล่าวแก่บรรดาผู้เฝ้านรกญะฮันนัมว่า จงวิงวอนต่อพระเจ้าของพวกท่านเถิด',
          reflectionText: paragraphs,
          resolvedAuthor: 'ผู้อ่านอัลกุรอาน',
          fontFamilyOverride: 'sans-serif',
        );

        expect(slides.length, greaterThan(1));
        expect(slides.first.reflectionIsContinuation, isFalse);
        for (var i = 0; i < slides.length; i++) {
          expect(slides[i].index, i);
          expect(slides[i].total, slides.length);
        }

        // Slide 2+ carrying reflection must mark continuation = true
        final reflectionSlides =
            slides.where((s) => s.reflectionSegment != null).toList();
        expect(reflectionSlides.length, greaterThan(1));
        expect(reflectionSlides.first.reflectionIsContinuation, isFalse);
        for (final contSlide in reflectionSlides.skip(1)) {
          expect(contSlide.reflectionIsContinuation, isTrue);
        }

        // No segment should start with a Thai combining vowel or tone mark
        final leadingCombining = RegExp(
          r'^[\u0E31\u0E34-\u0E3A\u0E47-\u0E4E]',
        );
        for (final s in reflectionSlides) {
          expect(leadingCombining.hasMatch(s.reflectionSegment!), isFalse);
        }
      },
    );

    test(
      'unspaced Thai string splits cleanly on grapheme clusters without splitting combining marks',
      () {
        final unspacedThai = List.filled(
          45,
          'ความเมตตาของอัลลอฮฺผู้ทรงกรุณาปรานี',
        ).join();

        final slides = paginateShareSlides(
          metrics: _metricsFor(width: 420, height: 525, scale: 1.25),
          isThai: true,
          headerReferenceText: 'อัลบะเกาะเราะฮฺ · 2:282',
          reflectionText: unspacedThai,
          resolvedAuthor: 'ผู้อ่านอัลกุรอาน',
          fontFamilyOverride: 'sans-serif',
        );

        expect(slides.length, greaterThan(1));
        final leadingCombining = RegExp(
          r'^[\u0E31\u0E34-\u0E3A\u0E47-\u0E4E]',
        );
        for (final s in slides) {
          expect(s.reflectionSegment, isNotNull);
          expect(leadingCombining.hasMatch(s.reflectionSegment!), isFalse);
        }
      },
    );

    test('increasing font scale naturally increases slide count', () {
      final reflection = List.generate(
        6,
        (i) =>
            'Reflection paragraph ${i + 1}: Patience and gratitude anchor the believer through every season of hardship and ease.',
      ).join('\n\n');

      final smallSlides = paginateShareSlides(
        metrics: _metricsFor(width: 420, height: 525, scale: 0.75),
        isThai: false,
        headerReferenceText: 'Ash-Sharh · 94:6',
        arabicText: 'إِنَّ مَعَ ٱلۡعُسۡرِ يُسۡرًا ٦',
        translationText: 'Indeed, with hardship will be ease.',
        reflectionText: reflection,
        resolvedAuthor: 'Quran Reader',
        fontFamilyOverride: 'sans-serif',
      );
      final largeSlides = paginateShareSlides(
        metrics: _metricsFor(width: 420, height: 525, scale: 1.45),
        isThai: false,
        headerReferenceText: 'Ash-Sharh · 94:6',
        arabicText: 'إِنَّ مَعَ ٱلۡعُسۡرِ يُسۡرًا ٦',
        translationText: 'Indeed, with hardship will be ease.',
        reflectionText: reflection,
        resolvedAuthor: 'Quran Reader',
        fontFamilyOverride: 'sans-serif',
      );

      expect(largeSlides.length, greaterThan(smallSlides.length));
    });

    test('WBW tokens, Short Tafsir, and Footnotes paginate cleanly and cap at maxSlides', () {
      final wbw = List.generate(
        35,
        (i) => ShareWbwToken(arabic: 'كَلِمَةٌ', meaning: 'word ${i + 1}'),
      );
      final footnotes = List.generate(
        10,
        (i) => ShareFootnoteEntry(
          id: i + 1,
          index: i,
          text:
              'Footnote ${i + 1}: Detailed scholarly explanation of the phrase and its linguistic context in Classical Arabic.',
        ),
      );
      final longTafsir = List.generate(
        12,
        (i) =>
            'Tafsir insight ${i + 1}: Ibn Kathir and Al-Mukhtasar note the mercy and guidance contained in this ayah.',
      ).join('\n\n');

      final slides = paginateShareSlides(
        metrics: _metricsFor(width: 640, height: 360, isWidescreen: true),
        isThai: false,
        headerReferenceText: 'Al-Baqarah · 2:255',
        arabicText: 'ٱللَّهُ لَا إِلَٰهَ إِلَّا هُوَ ٢٥٥',
        wbwTokens: wbw,
        translationText: 'Allah - there is no deity except Him.',
        tafsirText: longTafsir,
        tafsirSource: 'Al-Mukhtasar',
        footnotes: footnotes,
        maxSlides: 15,
        fontFamilyOverride: 'sans-serif',
      );

      expect(slides.length, greaterThan(1));
      expect(slides.length, lessThanOrEqualTo(15));
      expect(
        slides.where((s) => s.wbwTokens.isNotEmpty).fold<int>(
              0,
              (sum, s) => sum + s.wbwTokens.length,
            ),
        greaterThan(0),
      );
      expect(slides.any((s) => s.tafsirIsContinuation), isTrue);
    });
  });
}
