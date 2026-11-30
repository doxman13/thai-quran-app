import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../providers/thai_text_protection_provider.dart';
import 'share_formatter.dart';

/// A single Word-by-Word token rendered inside a share slide.
class ShareWbwToken {
  final String arabic;
  final String meaning;

  const ShareWbwToken({
    required this.arabic,
    required this.meaning,
  });
}

/// A single footnote item rendered inside a share slide.
class ShareFootnoteEntry {
  final int id;
  final int index;
  final String text;

  const ShareFootnoteEntry({
    required this.id,
    required this.index,
    required this.text,
  });
}

/// Immutable content payload for one fixed-ratio share card slide.
class ShareSlideData {
  final int index;
  final int total;
  final String? arabicSegment;
  final List<ShareWbwToken> wbwTokens;
  final String? translationSegment;
  final String? reflectionSegment;
  final bool reflectionIsContinuation;
  final String? tafsirSegment;
  final bool tafsirIsContinuation;
  final List<ShareFootnoteEntry> footnoteEntries;
  final bool footnotesIsContinuation;

  const ShareSlideData({
    required this.index,
    required this.total,
    this.arabicSegment,
    this.wbwTokens = const [],
    this.translationSegment,
    this.reflectionSegment,
    this.reflectionIsContinuation = false,
    this.tafsirSegment,
    this.tafsirIsContinuation = false,
    this.footnoteEntries = const [],
    this.footnotesIsContinuation = false,
  });

  bool get isEmpty =>
      (arabicSegment == null || arabicSegment!.isEmpty) &&
      wbwTokens.isEmpty &&
      (translationSegment == null || translationSegment!.isEmpty) &&
      (reflectionSegment == null || reflectionSegment!.isEmpty) &&
      (tafsirSegment == null || tafsirSegment!.isEmpty) &&
      footnoteEntries.isEmpty;

  ShareSlideData copyWith({
    int? index,
    int? total,
    String? arabicSegment,
    List<ShareWbwToken>? wbwTokens,
    String? translationSegment,
    String? reflectionSegment,
    bool? reflectionIsContinuation,
    String? tafsirSegment,
    bool? tafsirIsContinuation,
    List<ShareFootnoteEntry>? footnoteEntries,
    bool? footnotesIsContinuation,
  }) {
    return ShareSlideData(
      index: index ?? this.index,
      total: total ?? this.total,
      arabicSegment: arabicSegment ?? this.arabicSegment,
      wbwTokens: wbwTokens ?? this.wbwTokens,
      translationSegment: translationSegment ?? this.translationSegment,
      reflectionSegment: reflectionSegment ?? this.reflectionSegment,
      reflectionIsContinuation:
          reflectionIsContinuation ?? this.reflectionIsContinuation,
      tafsirSegment: tafsirSegment ?? this.tafsirSegment,
      tafsirIsContinuation: tafsirIsContinuation ?? this.tafsirIsContinuation,
      footnoteEntries: footnoteEntries ?? this.footnoteEntries,
      footnotesIsContinuation:
          footnotesIsContinuation ?? this.footnotesIsContinuation,
    );
  }
}

/// Resolved typography & spacing geometry shared between [paginateShareSlides]
/// and the card renderer so pagination matches rendered pixel heights 1:1.
class ShareCardLayoutMetrics {
  final double cardWidth;
  final double cardHeight;
  final bool isWidescreen;
  final bool compact;
  final bool hasFullVerseStack;
  final double arabicSize;
  final double arabicLineHeight;
  final double wbwArabicSize;
  final double wbwMeaningSize;
  final double meaningSize;
  final double reflectionSize;
  final double tafsirSize;
  final double footnoteSize;
  final double headerLabelSize;
  final double reflectionLabelSize;
  final double reflectionAuthorSize;
  final double tafsirLabelSize;
  final double footnoteLabelSize;
  final double footerLabelSize;
  final double bodyPadH;
  final double bodyPadV;
  final double sectionGap;
  final double wbwGap;

  const ShareCardLayoutMetrics({
    required this.cardWidth,
    required this.cardHeight,
    required this.isWidescreen,
    required this.compact,
    required this.hasFullVerseStack,
    required this.arabicSize,
    required this.arabicLineHeight,
    required this.wbwArabicSize,
    required this.wbwMeaningSize,
    required this.meaningSize,
    required this.reflectionSize,
    required this.tafsirSize,
    required this.footnoteSize,
    required this.headerLabelSize,
    required this.reflectionLabelSize,
    required this.reflectionAuthorSize,
    required this.tafsirLabelSize,
    required this.footnoteLabelSize,
    required this.footerLabelSize,
    required this.bodyPadH,
    required this.bodyPadV,
    required this.sectionGap,
    required this.wbwGap,
  });

  double get bodyContentWidth => cardWidth - 2 - (bodyPadH * 2);
}

/// Callback that measures rendered text height for a given [text], [style],
/// and [maxWidth]. Injectable for deterministic unit testing.
typedef TextHeightMeasurer = double Function(
  String text,
  TextStyle style,
  double maxWidth, {
  TextDirection textDirection,
  Locale? locale,
});

/// Callback that measures rendered text width on a single line.
typedef TextWidthMeasurer = double Function(
  String text,
  TextStyle style, {
  TextDirection textDirection,
  Locale? locale,
});

double defaultMeasureTextHeight(
  String text,
  TextStyle style,
  double maxWidth, {
  TextDirection textDirection = TextDirection.ltr,
  Locale? locale,
}) {
  if (text.isEmpty) return 0;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    locale: locale,
  )..layout(maxWidth: math.max(1.0, maxWidth));
  return painter.size.height;
}

double defaultMeasureTextWidth(
  String text,
  TextStyle style, {
  TextDirection textDirection = TextDirection.ltr,
  Locale? locale,
}) {
  if (text.isEmpty) return 0;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
    locale: locale,
    maxLines: 1,
  )..layout(maxWidth: double.infinity);
  return painter.size.width;
}

/// Normalizes `\r\n` and collapses 3+ consecutive newlines (`\n\n\n+`) to `\n\n`
/// so excessive blank lines never create mostly-empty slides.
String normalizeShareParagraphs(String text) {
  if (text.isEmpty) return '';
  return text
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// Splits enabled verse/Tadabbur sections into fixed-ratio [ShareSlideData]
/// pages using exact `TextPainter` layout measurements.
List<ShareSlideData> paginateShareSlides({
  required ShareCardLayoutMetrics metrics,
  required bool isThai,
  required String headerReferenceText,
  String? arabicText,
  List<ShareWbwToken> wbwTokens = const [],
  String? translationText,
  String? reflectionText,
  String? resolvedAuthor,
  String? tafsirText,
  String? tafsirSource,
  List<ShareFootnoteEntry> footnotes = const [],
  int maxSlides = 15,
  double safetyBufferPx = 24.0,
  TextHeightMeasurer measureHeight = defaultMeasureTextHeight,
  TextWidthMeasurer measureWidth = defaultMeasureTextWidth,
  String Function(String)? protectThai,
  String? fontFamilyOverride,
}) {
  final protect = protectThai ?? (s) => s;

  TextStyle uiTextStyle({
    required double fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    bool latinOnly = false,
  }) {
    if (fontFamilyOverride != null) {
      return TextStyle(
        fontFamily: fontFamilyOverride,
        fontSize: fontSize,
        fontWeight: fontWeight,
        height: height,
        letterSpacing: letterSpacing,
      );
    }
    if (latinOnly) {
      return GoogleFonts.notoSans(
        fontSize: fontSize,
        fontWeight: fontWeight,
        height: height,
        letterSpacing: letterSpacing,
      );
    }
    return GoogleFonts.notoSansThai(
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  final headerPadH = metrics.isWidescreen
      ? 28.0
      : (metrics.hasFullVerseStack ? 24.0 : 28.0);
  final headerMaxW = math.max(80.0, metrics.cardWidth - 2.0 - (headerPadH * 2));
  final headerPadTop =
      metrics.hasFullVerseStack ? 14.0 : (metrics.isWidescreen ? 16.0 : 20.0);
  final headerPadBottom = metrics.hasFullVerseStack ? 4.0 : 6.0;
  final headerGap = metrics.hasFullVerseStack ? 5.0 : 7.0;
  final headerTextStyle = uiTextStyle(
    fontSize: metrics.headerLabelSize,
    fontWeight: FontWeight.w600,
    height: 1.35,
    letterSpacing: 0.3,
  );
  // Header is rendered single-line with ellipsis so long surah names never steal body space.
  final headerOneLineH = measureHeight(
    'آ',
    headerTextStyle,
    headerMaxW,
    locale: ThaiTextProtectionProvider.localeForText(
      headerReferenceText,
      forceThai: isThai,
    ),
  );
  final headerTextH = math.max(
    headerOneLineH,
    metrics.headerLabelSize * 1.35,
  );
  final headerTotalH =
      headerPadTop + headerTextH + headerGap + 5.0 + headerPadBottom;

  final footerPadTop = metrics.hasFullVerseStack ? 2.0 : 4.0;
  final footerPadBottom =
      metrics.hasFullVerseStack ? 12.0 : (metrics.isWidescreen ? 14.0 : 18.0);
  final footerTextStyle = uiTextStyle(
    fontSize: metrics.footerLabelSize,
    fontWeight: FontWeight.w500,
    height: 1.35,
    letterSpacing: 0.6,
    latinOnly: true,
  );
  final footerTextH = measureHeight(
    'quran-th.com  ·  99 / 99',
    footerTextStyle,
    headerMaxW,
  );
  final footerTotalH = footerPadTop + footerTextH + footerPadBottom;

  final availableBodyHeight = math.max(
    80.0,
    (metrics.cardHeight - 2.0) -
        headerTotalH -
        footerTotalH -
        (metrics.bodyPadV * 2) -
        safetyBufferPx,
  );
  final contentWidth = math.max(80.0, metrics.bodyContentWidth);

  final arabicStyle = TextStyle(
    fontFamily: 'UthmanicHafs',
    fontWeight: FontWeight.w400,
    fontSize: metrics.arabicSize,
    height: metrics.arabicLineHeight,
    letterSpacing: 0,
  );
  final translationStyle = uiTextStyle(
    fontSize: metrics.meaningSize,
    fontWeight: FontWeight.w500,
    height: 1.6,
  );
  final reflectionStyle = uiTextStyle(
    fontSize: metrics.reflectionSize,
    fontWeight: FontWeight.w500,
    height: 1.56,
  );
  final tafsirStyle = uiTextStyle(
    fontSize: metrics.tafsirSize,
    height: 1.55,
  );
  final footnoteStyle = uiTextStyle(
    fontSize: metrics.footnoteSize,
    height: 1.5,
  );

  final normArabic = normalizeShareParagraphs(arabicText ?? '');
  final normTranslation = normalizeShareParagraphs(translationText ?? '');
  final normReflection = normalizeShareParagraphs(reflectionText ?? '');
  final normTafsir = normalizeShareParagraphs(tafsirText ?? '');

  final slides = <_MutableSlide>[_MutableSlide()];
  double remaining = availableBodyHeight;

  void startNewSlide() {
    if (slides.length >= maxSlides) return;
    slides.add(_MutableSlide());
    remaining = availableBodyHeight;
  }

  bool canAddSlide() => slides.length < maxSlides;

  // 1. Arabic Verse
  if (normArabic.isNotEmpty) {
    final oneLineArabicH = measureHeight(
      'بِسۡمِ',
      arabicStyle,
      contentWidth,
      textDirection: TextDirection.rtl,
      locale: const Locale('ar'),
    );
    var pending = normArabic;
    while (pending.isNotEmpty) {
      final chunk = _takeFittingTextPrefix(
        text: pending,
        maxHeight: remaining,
        maxWidth: contentWidth,
        style: arabicStyle,
        measureHeight: measureHeight,
        textDirection: TextDirection.rtl,
        locale: const Locale('ar'),
      );
      if (chunk.head.isEmpty) {
        if (!slides.last.isEmpty && canAddSlide()) {
          startNewSlide();
          continue;
        }
        // Force at least one token on empty slide
        final forced = _forceMinimalPrefix(pending);
        slides.last.arabicSegment = forced.head;
        pending = forced.tail;
        if (pending.isNotEmpty && canAddSlide()) {
          startNewSlide();
          continue;
        }
        break;
      }

      if (chunk.tail.isNotEmpty &&
          !slides.last.isEmpty &&
          measureHeight(
                chunk.head,
                arabicStyle,
                contentWidth,
                textDirection: TextDirection.rtl,
                locale: const Locale('ar'),
              ) <
              oneLineArabicH * 1.8 &&
          canAddSlide()) {
        startNewSlide();
        continue;
      }

      final usedH = measureHeight(
        chunk.head,
        arabicStyle,
        contentWidth,
        textDirection: TextDirection.rtl,
        locale: const Locale('ar'),
      );
      slides.last.arabicSegment = chunk.head;
      remaining -= usedH;
      pending = chunk.tail;
      if (pending.isNotEmpty) {
        if (canAddSlide()) {
          startNewSlide();
        } else {
          slides.last.arabicSegment = '${slides.last.arabicSegment}…';
          break;
        }
      }
    }
  }

  // 2. Word-by-Word tokens
  if (wbwTokens.isNotEmpty) {
    final hasPrecedingOnSlide = !slides.last.isEmpty;
    final dividerH = hasPrecedingOnSlide
        ? (slides.last.arabicSegment != null
            ? (metrics.sectionGap * 2 + 1.0)
            : metrics.sectionGap)
        : 0.0;

    final wbwArabicStyle = TextStyle(
      fontFamily: 'UthmanicHafs',
      fontWeight: FontWeight.w400,
      fontSize: metrics.wbwArabicSize,
      height: 1.4,
      letterSpacing: 0,
    );
    final wbwMeaningStyle = uiTextStyle(
      fontSize: metrics.wbwMeaningSize,
      fontWeight: FontWeight.w500,
      height: 1.35,
    );

    final chipSpacing = metrics.hasFullVerseStack ? 16.0 : 22.0;
    final chipRunSpacing = metrics.hasFullVerseStack ? 8.0 : 14.0;
    final chipPadH = metrics.hasFullVerseStack ? 4.0 : 5.0;
    final chipPadV = metrics.hasFullVerseStack ? 1.0 : 3.0;
    final chipInnerGap = metrics.hasFullVerseStack ? 2.0 : 4.0;

    final tokenSizes = wbwTokens.map((tok) {
      final arW = measureWidth(
        tok.arabic,
        wbwArabicStyle,
        textDirection: TextDirection.rtl,
        locale: const Locale('ar'),
      );
      final arH = measureHeight(
        tok.arabic,
        wbwArabicStyle,
        contentWidth,
        textDirection: TextDirection.rtl,
        locale: const Locale('ar'),
      );
      final protectedMeaning = protect(tok.meaning);
      final trW = tok.meaning.isNotEmpty
          ? measureWidth(
              protectedMeaning,
              wbwMeaningStyle,
              locale: ThaiTextProtectionProvider.localeForText(
                tok.meaning,
                forceThai: isThai,
              ),
            )
          : 0.0;
      final trH = tok.meaning.isNotEmpty
          ? measureHeight(
              protectedMeaning,
              wbwMeaningStyle,
              contentWidth,
              locale: ThaiTextProtectionProvider.localeForText(
                tok.meaning,
                forceThai: isThai,
              ),
            )
          : 0.0;
      final w = math.min(
        contentWidth,
        math.max(arW, trW) + (chipPadH * 2),
      );
      final h = arH +
          (tok.meaning.isNotEmpty ? (chipInnerGap + trH) : 0.0) +
          (chipPadV * 2);
      return Size(w, h);
    }).toList();

    double measureWbwSliceHeight(int start, int endExclusive) {
      if (endExclusive <= start) return 0;
      var x = 0.0;
      var totalH = 0.0;
      var rowMaxH = 0.0;
      for (var i = start; i < endExclusive; i++) {
        final sz = tokenSizes[i];
        final neededW = x == 0 ? sz.width : (chipSpacing + sz.width);
        if (x > 0 && x + neededW > contentWidth) {
          totalH += rowMaxH + chipRunSpacing;
          x = sz.width;
          rowMaxH = sz.height;
        } else {
          x += neededW;
          rowMaxH = math.max(rowMaxH, sz.height);
        }
      }
      totalH += rowMaxH;
      return totalH;
    }

    var cursor = 0;
    var extraDivider = dividerH;
    while (cursor < wbwTokens.length) {
      final budget = remaining - extraDivider;
      var end = cursor;
      while (end < wbwTokens.length &&
          measureWbwSliceHeight(cursor, end + 1) <= budget) {
        end++;
      }
      if (end == cursor) {
        if (!slides.last.isEmpty && canAddSlide()) {
          startNewSlide();
          extraDivider = 0.0;
          continue;
        }
        end = cursor + 1;
      }
      slides.last.wbwTokens = wbwTokens.sublist(cursor, end);
      remaining -= (extraDivider + measureWbwSliceHeight(cursor, end));
      cursor = end;
      extraDivider = 0.0;
      if (cursor < wbwTokens.length) {
        if (canAddSlide()) {
          startNewSlide();
        } else {
          break;
        }
      }
    }
  }

  // 3. Translation
  if (normTranslation.isNotEmpty) {
    final trLocale = ThaiTextProtectionProvider.localeForText(
      normTranslation,
      forceThai: isThai,
    );
    final oneLineTrH = measureHeight(
      'ตัวอย่าง',
      translationStyle,
      contentWidth,
      locale: trLocale,
    );

    var pending = normTranslation;
    var firstTrChunk = true;
    while (pending.isNotEmpty) {
      final hasPrev = !slides.last.isEmpty;
      double preGap = 0.0;
      if (hasPrev && firstTrChunk) {
        if (slides.last.wbwTokens.isNotEmpty) {
          preGap = metrics.wbwGap * 2 + 1.0;
        } else if (slides.last.arabicSegment != null) {
          preGap = metrics.sectionGap * 2 + 1.0;
        }
      } else if (hasPrev) {
        preGap = metrics.sectionGap;
      }

      final budget = remaining - preGap;
      final chunk = _takeFittingTextPrefix(
        text: pending,
        maxHeight: budget,
        maxWidth: contentWidth,
        style: translationStyle,
        measureHeight: (txt, st, w, {textDirection = TextDirection.ltr, locale}) =>
            measureHeight(
          protect(txt),
          st,
          w,
          textDirection: textDirection,
          locale: trLocale,
        ),
        locale: trLocale,
      );

      final chunkText = chunk.head;
      if (chunkText.isEmpty) {
        if (!slides.last.isEmpty && canAddSlide()) {
          startNewSlide();
          continue;
        }
        final forced = _forceMinimalPrefix(pending);
        slides.last.translationSegment = forced.head;
        pending = forced.tail;
        firstTrChunk = false;
        if (pending.isNotEmpty && canAddSlide()) {
          startNewSlide();
          continue;
        }
        break;
      }

      final usedH = measureHeight(
        protect(chunkText),
        translationStyle,
        contentWidth,
        locale: trLocale,
      );
      if (chunk.tail.isNotEmpty &&
          hasPrev &&
          usedH < oneLineTrH * 1.8 &&
          canAddSlide()) {
        startNewSlide();
        continue;
      }

      slides.last.translationSegment = chunkText;
      remaining -= (preGap + usedH);
      pending = chunk.tail;
      firstTrChunk = false;
      if (pending.isNotEmpty) {
        if (canAddSlide()) {
          startNewSlide();
        } else {
          slides.last.translationSegment =
              '${slides.last.translationSegment}…';
          break;
        }
      }
    }
  }

  // 4. Tadabbur Reflection Card
  if (normReflection.isNotEmpty) {
    final authorText = (resolvedAuthor ?? '').trim().isNotEmpty
        ? resolvedAuthor!.trim()
        : (isThai ? 'ผู้อ่านอัลกุรอาน' : 'Quran Reader');
    final firstTitle =
        isThai ? 'ข้อคิดตะดับบุร • Tadabbur' : 'Reflection • Tadabbur';
    final contTitle = isThai
        ? 'ข้อคิดตะดับบุร (ต่อ) — $authorText'
        : 'Tadabbur Reflection (cont.) — $authorText';
    final authorLine = '— $authorText';

    final isLongReflection = normReflection.length > 240;
    final boxPadH = isLongReflection ? 15.0 : 16.0;
    final boxPadV = isLongReflection ? 11.0 : 13.0;
    final effectiveReflectionStyle = reflectionStyle.copyWith(
      height: isLongReflection ? 1.52 : 1.6,
    );

    final titleStyle = uiTextStyle(
      fontSize: metrics.reflectionLabelSize,
      fontWeight: FontWeight.w700,
      height: 1.35,
    );
    final authorStyle = uiTextStyle(
      fontSize: metrics.reflectionAuthorSize,
      fontWeight: FontWeight.w600,
      height: 1.35,
    );
    final reflLocale = ThaiTextProtectionProvider.localeForText(
      normReflection,
      forceThai: isThai,
    );
    final oneLineReflH = measureHeight(
      'ตัวอย่าง',
      effectiveReflectionStyle,
      contentWidth - (boxPadH * 2),
      locale: reflLocale,
    );

    var pending = normReflection;
    var isCont = false;
    while (pending.isNotEmpty) {
      final hasPrev = !slides.last.isEmpty;
      final preGap = hasPrev ? metrics.sectionGap : 0.0;
      final innerW = math.max(60.0, contentWidth - (boxPadH * 2));

      final titleStr = isCont ? contTitle : firstTitle;
      final titleH = measureHeight(
        protect(titleStr),
        titleStyle,
        innerW,
        locale: ThaiTextProtectionProvider.localeForText(
          titleStr,
          forceThai: isThai,
        ),
      );
      final authorH = isCont
          ? 0.0
          : (6.0 +
              measureHeight(
                protect(authorLine),
                authorStyle,
                innerW,
                locale: ThaiTextProtectionProvider.localeForText(
                  authorLine,
                  forceThai: isThai,
                ),
              ));
      final chromeH = (boxPadV * 2) + titleH + 5.0 + authorH;
      final budget = remaining - preGap - chromeH;

      final fullBodyH = measureHeight(
        protect(pending),
        effectiveReflectionStyle,
        innerW,
        locale: reflLocale,
      );
      if (hasPrev &&
          fullBodyH > budget &&
          budget < (oneLineReflH * 2.0) &&
          canAddSlide()) {
        startNewSlide();
        continue;
      }

      final chunk = _takeFittingTextPrefix(
        text: pending,
        maxHeight: budget,
        maxWidth: innerW,
        style: effectiveReflectionStyle,
        measureHeight: (txt, st, w, {textDirection = TextDirection.ltr, locale}) =>
            measureHeight(
          protect(txt),
          st,
          w,
          textDirection: textDirection,
          locale: reflLocale,
        ),
        locale: reflLocale,
      );

      if (chunk.head.isEmpty) {
        if (hasPrev && canAddSlide()) {
          startNewSlide();
          continue;
        }
        final forced = _forceMinimalPrefix(pending);
        slides.last.reflectionSegment = forced.head;
        slides.last.reflectionIsContinuation = isCont;
        pending = forced.tail;
        isCont = true;
        if (pending.isNotEmpty && canAddSlide()) {
          startNewSlide();
          continue;
        }
        break;
      }

      final bodyH = measureHeight(
        protect(chunk.head),
        effectiveReflectionStyle,
        innerW,
        locale: reflLocale,
      );
      if (chunk.tail.isNotEmpty &&
          hasPrev &&
          bodyH < oneLineReflH * 1.8 &&
          canAddSlide()) {
        startNewSlide();
        continue;
      }

      slides.last.reflectionSegment = chunk.head;
      slides.last.reflectionIsContinuation = isCont;
      remaining -= (preGap + chromeH + bodyH);
      pending = chunk.tail;
      isCont = true;
      if (pending.isNotEmpty) {
        if (canAddSlide()) {
          startNewSlide();
        } else {
          slides.last.reflectionSegment =
              '${slides.last.reflectionSegment}…';
          break;
        }
      }
    }
  }

  // 5. Short Tafsir Card
  if (normTafsir.isNotEmpty) {
    final source = (tafsirSource ?? '').trim().isNotEmpty
        ? tafsirSource!.trim()
        : 'Al-Mukhtasar';
    final firstTitle = isThai
        ? 'ตัฟซีรฉบับย่อ ($source)'
        : 'Short Tafsir ($source)';
    final contTitle = isThai ? 'ตัฟซีรสั้น (ต่อ)' : 'Short Tafsir (cont.)';

    final titleStyle = uiTextStyle(
      fontSize: metrics.tafsirLabelSize,
      fontWeight: FontWeight.w700,
      height: 1.35,
    );
    final tafsirLocale = ThaiTextProtectionProvider.localeForText(
      normTafsir,
      forceThai: isThai,
    );
    const boxPadH = 16.0;
    const boxPadV = 13.0;
    final innerW = math.max(60.0, contentWidth - (boxPadH * 2));
    final oneLineTafsirH = measureHeight(
      'ตัวอย่าง',
      tafsirStyle,
      innerW,
      locale: tafsirLocale,
    );

    var pending = normTafsir;
    var isCont = false;
    while (pending.isNotEmpty) {
      final hasPrev = !slides.last.isEmpty;
      final preGap = hasPrev ? metrics.sectionGap : 0.0;
      final titleStr = isCont ? contTitle : firstTitle;
      final titleH = math.max(
        13.0,
        measureHeight(
          protect(titleStr),
          titleStyle,
          innerW - 18,
          locale: ThaiTextProtectionProvider.localeForText(
            titleStr,
            forceThai: isThai,
          ),
        ),
      );
      final chromeH = (boxPadV * 2) + titleH + 5.0;
      final budget = remaining - preGap - chromeH;

      final fullBodyH = measureHeight(
        protect(pending),
        tafsirStyle,
        innerW,
        locale: tafsirLocale,
      );
      if (hasPrev &&
          fullBodyH > budget &&
          budget < (oneLineTafsirH * 2.0) &&
          canAddSlide()) {
        startNewSlide();
        continue;
      }

      final chunk = _takeFittingTextPrefix(
        text: pending,
        maxHeight: budget,
        maxWidth: innerW,
        style: tafsirStyle,
        measureHeight: (txt, st, w, {textDirection = TextDirection.ltr, locale}) =>
            measureHeight(
          protect(txt),
          st,
          w,
          textDirection: textDirection,
          locale: tafsirLocale,
        ),
        locale: tafsirLocale,
      );

      if (chunk.head.isEmpty) {
        if (hasPrev && canAddSlide()) {
          startNewSlide();
          continue;
        }
        final forced = _forceMinimalPrefix(pending);
        slides.last.tafsirSegment = forced.head;
        slides.last.tafsirIsContinuation = isCont;
        pending = forced.tail;
        isCont = true;
        if (pending.isNotEmpty && canAddSlide()) {
          startNewSlide();
          continue;
        }
        break;
      }

      final bodyH = measureHeight(
        protect(chunk.head),
        tafsirStyle,
        innerW,
        locale: tafsirLocale,
      );
      if (chunk.tail.isNotEmpty &&
          hasPrev &&
          bodyH < oneLineTafsirH * 1.8 &&
          canAddSlide()) {
        startNewSlide();
        continue;
      }
      slides.last.tafsirSegment = chunk.head;
      slides.last.tafsirIsContinuation = isCont;
      remaining -= (preGap + chromeH + bodyH);
      pending = chunk.tail;
      isCont = true;
      if (pending.isNotEmpty) {
        if (canAddSlide()) {
          startNewSlide();
        } else {
          slides.last.tafsirSegment = '${slides.last.tafsirSegment}…';
          break;
        }
      }
    }
  }

  // 6. Footnotes
  if (footnotes.isNotEmpty) {
    final firstTitle = isThai ? 'เชิงอรรถทั้งหมด' : 'Footnotes';
    final contTitle = isThai ? 'เชิงอรรถ (ต่อ)' : 'Footnotes (cont.)';
    final titleStyle = uiTextStyle(
      fontSize: metrics.footnoteLabelSize,
      fontWeight: FontWeight.w700,
      height: 1.35,
    );
    final fnLocale = isThai ? const Locale('th', 'TH') : null;
    final oneLineFnH = measureHeight(
      '[1] ตัวอย่าง',
      footnoteStyle,
      contentWidth,
      locale: fnLocale,
    );

    final queue = footnotes.toList();
    var isCont = false;
    while (queue.isNotEmpty) {
      final hasPrev = !slides.last.isEmpty;
      final preGap = hasPrev ? metrics.sectionGap : 0.0;
      final titleStr = isCont ? contTitle : firstTitle;
      final titleH = math.max(
        13.0,
        measureHeight(
          titleStr,
          titleStyle,
          contentWidth - 18,
          locale: fnLocale,
        ),
      );
      final chromeH = 12.0 + 1.0 + titleH + 5.0;

      final firstLine = formatShareFootnoteLine(
        id: queue.first.id,
        text: queue.first.text,
        index: queue.first.index,
      );
      final firstLineH = measureHeight(
        protect(firstLine),
        footnoteStyle,
        contentWidth,
        locale: ThaiTextProtectionProvider.localeForText(
          firstLine,
          forceThai: isThai,
        ),
      );

      final budget = remaining - preGap - chromeH;
      if (hasPrev &&
          budget < math.min(firstLineH + 3.0, oneLineFnH * 1.8) &&
          canAddSlide()) {
        startNewSlide();
        continue;
      }

      var localBudget = budget;
      final picked = <ShareFootnoteEntry>[];
      while (queue.isNotEmpty) {
        final item = queue.first;
        final line = formatShareFootnoteLine(
          id: item.id,
          text: item.text,
          index: item.index,
        );
        final itemLocale = ThaiTextProtectionProvider.localeForText(
          line,
          forceThai: isThai,
        );
        final lineH = measureHeight(
              protect(line),
              footnoteStyle,
              contentWidth,
              locale: itemLocale,
            ) +
            3.0;
        if (lineH <= localBudget) {
          picked.add(item);
          queue.removeAt(0);
          localBudget -= lineH;
        } else if (picked.isEmpty && !hasPrev) {
          // Single ultra-long footnote on an otherwise empty slide: split text
          final prefix = '[${getShareFootnoteNumber(item.id, item.index)}] ';
          final chunk = _takeFittingTextPrefix(
            text: item.text,
            maxHeight: localBudget - 3.0,
            maxWidth: contentWidth,
            style: footnoteStyle,
            measureHeight: (txt, st, w,
                    {textDirection = TextDirection.ltr, locale}) =>
                measureHeight(
              protect('$prefix$txt'),
              st,
              w,
              textDirection: textDirection,
              locale: itemLocale,
            ),
            locale: itemLocale,
          );
          if (chunk.head.isNotEmpty && chunk.tail.isNotEmpty) {
            picked.add(
              ShareFootnoteEntry(
                id: item.id,
                index: item.index,
                text: chunk.head,
              ),
            );
            queue[0] = ShareFootnoteEntry(
              id: item.id,
              index: item.index,
              text: chunk.tail,
            );
            localBudget = 0;
            break;
          }
          // Fallback: force fit first item on empty slide
          picked.add(item);
          queue.removeAt(0);
          localBudget = 0;
          break;
        } else {
          break;
        }
      }

      if (picked.isEmpty) {
        if (canAddSlide()) {
          startNewSlide();
          continue;
        }
        break;
      }

      slides.last.footnoteEntries = picked;
      slides.last.footnotesIsContinuation = isCont;
      remaining = localBudget;
      isCont = true;
      if (queue.isNotEmpty) {
        if (canAddSlide()) {
          startNewSlide();
        } else {
          break;
        }
      }
    }
  }

  final total = slides.length;
  return [
    for (var i = 0; i < total; i++) slides[i].toData(index: i, total: total),
  ];
}

class _MutableSlide {
  String? arabicSegment;
  List<ShareWbwToken> wbwTokens = const [];
  String? translationSegment;
  String? reflectionSegment;
  bool reflectionIsContinuation = false;
  String? tafsirSegment;
  bool tafsirIsContinuation = false;
  List<ShareFootnoteEntry> footnoteEntries = const [];
  bool footnotesIsContinuation = false;

  bool get isEmpty =>
      (arabicSegment == null || arabicSegment!.isEmpty) &&
      wbwTokens.isEmpty &&
      (translationSegment == null || translationSegment!.isEmpty) &&
      (reflectionSegment == null || reflectionSegment!.isEmpty) &&
      (tafsirSegment == null || tafsirSegment!.isEmpty) &&
      footnoteEntries.isEmpty;

  ShareSlideData toData({required int index, required int total}) =>
      ShareSlideData(
        index: index,
        total: total,
        arabicSegment: arabicSegment,
        wbwTokens: wbwTokens,
        translationSegment: translationSegment,
        reflectionSegment: reflectionSegment,
        reflectionIsContinuation: reflectionIsContinuation,
        tafsirSegment: tafsirSegment,
        tafsirIsContinuation: tafsirIsContinuation,
        footnoteEntries: footnoteEntries,
        footnotesIsContinuation: footnotesIsContinuation,
      );
}

({String head, String tail}) _forceMinimalPrefix(String text) {
  final spaceIdx = text.indexOf(' ');
  if (spaceIdx > 0) {
    return (
      head: text.substring(0, spaceIdx).trim(),
      tail: text.substring(spaceIdx + 1).trimLeft(),
    );
  }
  final chars = text.characters;
  if (chars.length <= 1) return (head: text, tail: '');
  final takeCount = math.min(chars.length, 24);
  return (
    head: chars.take(takeCount).toString(),
    tail: chars.skip(takeCount).toString().trimLeft(),
  );
}

/// Finds the largest clean prefix of [text] whose measured height is <= [maxHeight].
/// Splits preferentially on `\n\n` paragraphs, then `\n` lines, then spaces,
/// and finally grapheme clusters (`Characters`) so Thai vowels/tone marks are never split.
({String head, String tail}) _takeFittingTextPrefix({
  required String text,
  required double maxHeight,
  required double maxWidth,
  required TextStyle style,
  required TextHeightMeasurer measureHeight,
  TextDirection textDirection = TextDirection.ltr,
  Locale? locale,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return (head: '', tail: '');
  if (maxHeight <= 0) return (head: '', tail: trimmed);

  final fullH = measureHeight(
    trimmed,
    style,
    maxWidth,
    textDirection: textDirection,
    locale: locale,
  );
  if (fullH <= maxHeight) {
    return (head: trimmed, tail: '');
  }

  // 1. Try paragraph-level (\n\n) split
  if (trimmed.contains('\n\n')) {
    final paras = trimmed.split('\n\n');
    var fitParas = 0;
    for (var i = 1; i <= paras.length; i++) {
      final candidate = paras.take(i).join('\n\n');
      final h = measureHeight(
        candidate,
        style,
        maxWidth,
        textDirection: textDirection,
        locale: locale,
      );
      if (h <= maxHeight) {
        fitParas = i;
      } else {
        break;
      }
    }

    if (fitParas > 0) {
      final headBase = paras.take(fitParas).join('\n\n');
      final nextPara = paras[fitParas];
      final restAfterNext = paras.skip(fitParas + 1).join('\n\n');

      // Check if part of nextPara also fits cleanly underneath headBase
      final combined = _takeSubBlockFittingAfterPrefix(
        prefix: '$headBase\n\n',
        block: nextPara,
        maxHeight: maxHeight,
        maxWidth: maxWidth,
        style: style,
        measureHeight: measureHeight,
        textDirection: textDirection,
        locale: locale,
      );
      if (combined.head.isNotEmpty) {
        final fullTail = [
          if (combined.tail.isNotEmpty) combined.tail,
          if (restAfterNext.isNotEmpty) restAfterNext,
        ].join('\n\n');
        return (head: '$headBase\n\n${combined.head}', tail: fullTail);
      }

      return (
        head: headBase,
        tail: paras.skip(fitParas).join('\n\n'),
      );
    }
  }

  // 2. Try line-level (\n) split
  if (trimmed.contains('\n')) {
    final lines = trimmed.split('\n');
    var fitLines = 0;
    for (var i = 1; i <= lines.length; i++) {
      final candidate = lines.take(i).join('\n');
      final h = measureHeight(
        candidate,
        style,
        maxWidth,
        textDirection: textDirection,
        locale: locale,
      );
      if (h <= maxHeight) {
        fitLines = i;
      } else {
        break;
      }
    }

    if (fitLines > 0) {
      final headBase = lines.take(fitLines).join('\n');
      final nextLine = lines[fitLines];
      final restAfterNext = lines.skip(fitLines + 1).join('\n');

      final combined = _takeSubBlockFittingAfterPrefix(
        prefix: '$headBase\n',
        block: nextLine,
        maxHeight: maxHeight,
        maxWidth: maxWidth,
        style: style,
        measureHeight: measureHeight,
        textDirection: textDirection,
        locale: locale,
      );
      if (combined.head.isNotEmpty) {
        final fullTail = [
          if (combined.tail.isNotEmpty) combined.tail,
          if (restAfterNext.isNotEmpty) restAfterNext,
        ].join('\n');
        return (head: '$headBase\n${combined.head}', tail: fullTail);
      }

      return (
        head: headBase,
        tail: lines.skip(fitLines).join('\n'),
      );
    }
  }

  // 3. Single block without breaks: split on spaces or Thai grapheme clusters
  return _takeSubBlockFittingAfterPrefix(
    prefix: '',
    block: trimmed,
    maxHeight: maxHeight,
    maxWidth: maxWidth,
    style: style,
    measureHeight: measureHeight,
    textDirection: textDirection,
    locale: locale,
  );
}

({String head, String tail}) _takeSubBlockFittingAfterPrefix({
  required String prefix,
  required String block,
  required double maxHeight,
  required double maxWidth,
  required TextStyle style,
  required TextHeightMeasurer measureHeight,
  TextDirection textDirection = TextDirection.ltr,
  Locale? locale,
}) {
  final cleanBlock = block.trim();
  if (cleanBlock.isEmpty) return (head: '', tail: '');

  // Try word-by-word (space separated) binary search first
  final words = cleanBlock.split(' ');
  if (words.length > 1) {
    var lo = 1;
    var hi = words.length;
    var best = 0;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final candidate = '$prefix${words.take(mid).join(' ')}';
      final h = measureHeight(
        candidate,
        style,
        maxWidth,
        textDirection: textDirection,
        locale: locale,
      );
      if (h <= maxHeight) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (best > 0) {
      return (
        head: words.take(best).join(' '),
        tail: words.skip(best).join(' ').trimLeft(),
      );
    }
    // Even the first space-delimited token exceeded maxHeight; check if it's a
    // long unspaced Thai phrase where grapheme-cluster splitting can salvage lines.
    final firstWord = words.first;
    final firstFits = measureHeight(
          '$prefix$firstWord',
          style,
          maxWidth,
          textDirection: textDirection,
          locale: locale,
        ) <=
        maxHeight;
    if (!firstFits && firstWord.characters.length > 24 && prefix.isEmpty) {
      // Fall through to grapheme-cluster binary search on full cleanBlock
    } else {
      return (head: '', tail: cleanBlock);
    }
  }

  // Grapheme-cluster binary search (safe for Thai combining marks & tone marks)
  final clusters = cleanBlock.characters.toList();
  var lo = 1;
  var hi = clusters.length;
  var best = 0;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    final candidate = '$prefix${clusters.take(mid).join()}';
    final h = measureHeight(
      candidate,
      style,
      maxWidth,
      textDirection: textDirection,
      locale: locale,
    );
    if (h <= maxHeight) {
      best = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }

  if (best <= 0) {
    return (head: '', tail: cleanBlock);
  }

  // Snap backward to a nearby space or ZWSP (\u200B) if within last 20 clusters
  var cut = best;
  final searchStart = math.max(1, best - 20);
  for (var i = best; i >= searchStart; i--) {
    final c = clusters[i - 1];
    if (c == ' ' || c == '\u200B') {
      cut = i;
      break;
    }
  }

  final headStr = clusters.take(cut).join().trimRight();
  final tailStr = clusters.skip(cut).join().trimLeft();
  return (head: headStr, tail: tailStr);
}
