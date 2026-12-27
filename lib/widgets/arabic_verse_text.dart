import 'dart:async';

import 'package:flutter/material.dart';

import '../services/indopak_text_service.dart';
import '../services/tajweed_service.dart';
import '../theme/arabic_reading_typography.dart';
import 'tajweed_text.dart';

/// Canonical Arabic verse renderer for both Meaning Mode and Mushaf Mode.
///
/// Callers must pass an explicit [scriptMode] resolved via either
/// [resolveMeaningArabicScript] or [resolveMushafArabicScript] so Meaning Mode
/// and Mushaf Mode script state can never leak into one another.
class ArabicVerseText extends StatefulWidget {
  final ArabicScriptMode scriptMode;
  final int surahId;
  final int verseId;
  final String uthmaniText;
  final double fontSize;
  final Color? color;
  final double? uthmaniHeight;
  final double? indopakHeight;
  final double? letterSpacing;
  final FontWeight fontWeight;
  final TextAlign textAlign;
  final TextAlign tajweedTextAlign;
  final bool includeVerseNumber;
  final int tajweedMushafId;
  final int? maxLines;
  final TextOverflow overflow;

  const ArabicVerseText({
    super.key,
    required this.scriptMode,
    required this.surahId,
    required this.verseId,
    required this.uthmaniText,
    required this.fontSize,
    this.color,
    this.uthmaniHeight,
    this.indopakHeight,
    this.letterSpacing = 0,
    this.fontWeight = FontWeight.w400,
    this.textAlign = TextAlign.right,
    this.tajweedTextAlign = TextAlign.justify,
    this.includeVerseNumber = true,
    this.tajweedMushafId = 11,
    this.maxLines,
    this.overflow = TextOverflow.clip,
  });

  @override
  State<ArabicVerseText> createState() => _ArabicVerseTextState();
}

class _ArabicVerseTextState extends State<ArabicVerseText> {
  bool _loadingIndoPak = false;
  bool _loadingTajweed = false;

  @override
  void initState() {
    super.initState();
    _ensureAssetsLoaded();
  }

  @override
  void didUpdateWidget(covariant ArabicVerseText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scriptMode != widget.scriptMode ||
        oldWidget.tajweedMushafId != widget.tajweedMushafId) {
      _ensureAssetsLoaded();
    }
  }

  void _ensureAssetsLoaded() {
    if (widget.scriptMode == ArabicScriptMode.indopak &&
        !IndoPakTextService.instance.isLoaded &&
        !_loadingIndoPak) {
      _loadingIndoPak = true;
      unawaited(
        IndoPakTextService.instance.ensureLoaded().whenComplete(() {
          _loadingIndoPak = false;
          if (mounted) setState(() {});
        }),
      );
    } else if (widget.scriptMode == ArabicScriptMode.tajweed &&
        TajweedService.getVerse(
              widget.surahId,
              widget.verseId,
              mushafId: widget.tajweedMushafId,
            ) ==
            null &&
        !_loadingTajweed) {
      _loadingTajweed = true;
      unawaited(
        TajweedService.load(mushafId: widget.tajweedMushafId).whenComplete(() {
          _loadingTajweed = false;
          if (mounted) setState(() {});
        }),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = arabicReadingTextStyle(
      widget.scriptMode,
      baseFontSize: widget.fontSize,
      color: widget.color,
      uthmaniHeight: widget.uthmaniHeight,
      indopakHeight: widget.indopakHeight,
      letterSpacing: widget.letterSpacing,
      fontWeight: widget.fontWeight,
    );

    if (widget.scriptMode == ArabicScriptMode.tajweed) {
      final tajweedText = TajweedService.getVerse(
        widget.surahId,
        widget.verseId,
        mushafId: widget.tajweedMushafId,
      );
      if (tajweedText != null && tajweedText.isNotEmpty) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: TajweedText(
            text: tajweedText,
            fontSize: style.fontSize ?? widget.fontSize,
            verseNumber: widget.includeVerseNumber
                ? widget.verseId.toString()
                : null,
            textColor: style.color,
            height: style.height ?? 2.0,
            textAlign: widget.tajweedTextAlign,
            maxLines: widget.maxLines,
            overflow: widget.overflow,
          ),
        );
      }
    }

    final formatted = formatArabicVerseForScript(
      mode: widget.scriptMode,
      surahId: widget.surahId,
      verseId: widget.verseId,
      uthmaniArabic: widget.uthmaniText,
      includeVerseNumber: widget.includeVerseNumber,
    );

    return Text(
      formatted,
      locale: const Locale('ar'),
      textDirection: TextDirection.rtl,
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      style: style,
    );
  }
}
