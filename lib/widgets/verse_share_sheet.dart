import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/quran_repository.dart';
import '../providers/settings_provider.dart';
import '../providers/thai_text_protection_provider.dart';
import '../providers/translation_manager_provider.dart';
import '../services/footnote_service.dart';
import '../services/offline_quran_database_service.dart';
import '../shared/quran_translation_helper.dart';
import '../shared/share_formatter.dart';
import '../shared/share_slide_paginator.dart';
import '../theme/app_theme.dart';

enum ShareCardTheme {
  emerald,
  parchment,
  midnight,
  minimal,
  mist,
  dusk,
  night,
  ocean,
}

enum ShareCardAspectRatio {
  square('1:1', '1:1', 480, 480),
  portrait('แนวตั้ง', 'Portrait', 420, 525),
  story('สตอรี่', 'Story 9:16', 390, 693),
  landscape('แนวนอน', 'Landscape', 640, 360);

  final String labelTh;
  final String labelEn;
  final double width;
  final double height;

  const ShareCardAspectRatio(
    this.labelTh,
    this.labelEn,
    this.width,
    this.height,
  );

  String labelFor(bool isThai) => isThai ? labelTh : labelEn;
}

class _ShareCardPalette {
  final Color containerBg;
  final Color containerBorder;
  final Color headerText;
  final Color headerSubText;
  final Color arabicText;
  final Color meaningText;
  final Color innerCardBg;
  final Color innerCardBorder;
  final Color reflectionBg;
  final Color reflectionBorder;
  final Color reflectionAccent;
  final Color divider;
  final Color footerText;
  final Color watermark;
  final Color accentLine;
  final String? backgroundAsset;

  const _ShareCardPalette({
    required this.containerBg,
    required this.containerBorder,
    required this.headerText,
    required this.headerSubText,
    required this.arabicText,
    required this.meaningText,
    required this.innerCardBg,
    required this.innerCardBorder,
    required this.reflectionBg,
    required this.reflectionBorder,
    required this.reflectionAccent,
    required this.divider,
    required this.footerText,
    required this.watermark,
    required this.accentLine,
    this.backgroundAsset,
  });

  static _ShareCardPalette of(ShareCardTheme theme) {
    switch (theme) {
      case ShareCardTheme.emerald:
        return _ShareCardPalette(
          containerBg: const Color(0xFFFDFBF7),
          containerBorder: const Color(0xFF0E5A4A).withValues(alpha: 0.25),
          headerText: const Color(0xFF0E5A4A),
          headerSubText: const Color(0xFF0E5A4A).withValues(alpha: 0.70),
          arabicText: const Color(0xFF1C1917),
          meaningText: const Color(0xFF44403C).withValues(alpha: 0.90),
          innerCardBg: const Color(0xFF0E5A4A).withValues(alpha: 0.05),
          innerCardBorder: Colors.transparent,
          reflectionBg: const Color(0xFF0E5A4A).withValues(alpha: 0.06),
          reflectionBorder: Colors.transparent,
          reflectionAccent: const Color(0xFF0E5A4A),
          divider: const Color(0xFF0E5A4A).withValues(alpha: 0.12),
          footerText: const Color(0xFF78716C),
          watermark: const Color(0xFF0E5A4A),
          accentLine: const Color(0xFF0E5A4A),
        );
      case ShareCardTheme.parchment:
        return _ShareCardPalette(
          containerBg: const Color(0xFFFAF6EE),
          containerBorder: const Color(0xFFCBAD5F).withValues(alpha: 0.50),
          headerText: const Color(0xFF73531F),
          headerSubText: const Color(0xFF8A6530).withValues(alpha: 0.76),
          arabicText: const Color(0xFF1C1917),
          meaningText: const Color(0xFF4A3E2F).withValues(alpha: 0.90),
          innerCardBg: const Color(0xFF8A6530).withValues(alpha: 0.06),
          innerCardBorder: Colors.transparent,
          reflectionBg: const Color(0xFF8A6530).withValues(alpha: 0.07),
          reflectionBorder: Colors.transparent,
          reflectionAccent: const Color(0xFF8A6530),
          divider: const Color(0xFF8A6530).withValues(alpha: 0.14),
          footerText: const Color(0xFF57534E),
          watermark: const Color(0xFF8A6530),
          accentLine: const Color(0xFF8A6530),
        );
      case ShareCardTheme.midnight:
        return _ShareCardPalette(
          containerBg: const Color(0xFF131210),
          containerBorder: const Color(0xFF2E2C27),
          headerText: const Color(0xFFFAF6EE),
          headerSubText: const Color(0xFF96928A),
          arabicText: const Color(0xFFFFFFFF),
          meaningText: const Color(0xFFD8D4CD).withValues(alpha: 0.90),
          innerCardBg: Colors.white.withValues(alpha: 0.055),
          innerCardBorder: Colors.transparent,
          reflectionBg: const Color(0xFF4A9E89).withValues(alpha: 0.12),
          reflectionBorder: Colors.transparent,
          reflectionAccent: const Color(0xFF4A9E89),
          divider: const Color(0xFFFFFFFF).withValues(alpha: 0.10),
          footerText: const Color(0xFF96928A),
          watermark: const Color(0xFF7ABFAE),
          accentLine: const Color(0xFF4A9E89),
        );
      case ShareCardTheme.minimal:
        return _ShareCardPalette(
          containerBg: const Color(0xFFFFFFFF),
          containerBorder: const Color(0xFFE7E5E4),
          headerText: const Color(0xFF1C1917),
          headerSubText: const Color(0xFF78716C),
          arabicText: const Color(0xFF1C1917),
          meaningText: const Color(0xFF44403C).withValues(alpha: 0.90),
          innerCardBg: const Color(0xFF1C1917).withValues(alpha: 0.04),
          innerCardBorder: Colors.transparent,
          reflectionBg: const Color(0xFF1C1917).withValues(alpha: 0.04),
          reflectionBorder: Colors.transparent,
          reflectionAccent: const Color(0xFF78716C),
          divider: const Color(0xFFE7E5E4),
          footerText: const Color(0xFF78716C),
          watermark: const Color(0xFF44403C),
          accentLine: const Color(0xFF78716C),
        );
      case ShareCardTheme.mist:
        return _ShareCardPalette(
          containerBg: const Color(0xFF1E2D2F),
          containerBorder: const Color(0xFFFFFFFF).withValues(alpha: 0.15),
          headerText: const Color(0xFFFFFFFF).withValues(alpha: 0.95),
          headerSubText: const Color(0xFFFFFFFF).withValues(alpha: 0.75),
          arabicText: const Color(0xFFFFFFFF),
          meaningText: const Color(0xFFFFFFFF).withValues(alpha: 0.90),
          innerCardBg: const Color(0xFF000000).withValues(alpha: 0.25),
          innerCardBorder: Colors.transparent,
          reflectionBg: const Color(0xFF000000).withValues(alpha: 0.25),
          reflectionBorder: Colors.transparent,
          reflectionAccent: const Color(0xFFA7F3D0),
          divider: const Color(0xFFFFFFFF).withValues(alpha: 0.20),
          footerText: const Color(0xFFFFFFFF).withValues(alpha: 0.70),
          watermark: const Color(0xFFA7F3D0),
          accentLine: const Color(0xFFFFFFFF),
          backgroundAsset: 'assets/images/share/scenic-mist.jpg',
        );
      case ShareCardTheme.dusk:
        return _ShareCardPalette(
          containerBg: const Color(0xFF241C18),
          containerBorder: const Color(0xFFFFFFFF).withValues(alpha: 0.15),
          headerText: const Color(0xFFFFFBEB),
          headerSubText: const Color(0xFFFEF3C7).withValues(alpha: 0.75),
          arabicText: const Color(0xFFFFFFFF),
          meaningText: const Color(0xFFFFFFFF).withValues(alpha: 0.90),
          innerCardBg: const Color(0xFF000000).withValues(alpha: 0.25),
          innerCardBorder: Colors.transparent,
          reflectionBg: const Color(0xFF000000).withValues(alpha: 0.25),
          reflectionBorder: Colors.transparent,
          reflectionAccent: const Color(0xFFFDE68A),
          divider: const Color(0xFFFFFFFF).withValues(alpha: 0.20),
          footerText: const Color(0xFFFFFFFF).withValues(alpha: 0.70),
          watermark: const Color(0xFFFDE68A),
          accentLine: const Color(0xFFFDE68A),
          backgroundAsset: 'assets/images/share/scenic-dusk.jpg',
        );
      case ShareCardTheme.night:
        return _ShareCardPalette(
          containerBg: const Color(0xFF0D1321),
          containerBorder: const Color(0xFFFFFFFF).withValues(alpha: 0.15),
          headerText: const Color(0xFFF1F5F9),
          headerSubText: const Color(0xFFE2E8F0).withValues(alpha: 0.75),
          arabicText: const Color(0xFFFFFFFF),
          meaningText: const Color(0xFFFFFFFF).withValues(alpha: 0.90),
          innerCardBg: const Color(0xFF000000).withValues(alpha: 0.30),
          innerCardBorder: Colors.transparent,
          reflectionBg: const Color(0xFF000000).withValues(alpha: 0.30),
          reflectionBorder: Colors.transparent,
          reflectionAccent: const Color(0xFFA7F3D0),
          divider: const Color(0xFFFFFFFF).withValues(alpha: 0.20),
          footerText: const Color(0xFFFFFFFF).withValues(alpha: 0.70),
          watermark: const Color(0xFFA7F3D0),
          accentLine: const Color(0xFFA7F3D0),
          backgroundAsset: 'assets/images/share/scenic-night.jpg',
        );
      case ShareCardTheme.ocean:
        return _ShareCardPalette(
          containerBg: const Color(0xFF1B5E86),
          containerBorder: const Color(0xFFFFFFFF).withValues(alpha: 0.20),
          headerText: const Color(0xFFFFFFFF),
          headerSubText: const Color(0xFFFFFFFF).withValues(alpha: 0.85),
          arabicText: const Color(0xFFFFFFFF),
          meaningText: const Color(0xFFFFFFFF).withValues(alpha: 0.92),
          innerCardBg: const Color(0xFF000000).withValues(alpha: 0.20),
          innerCardBorder: Colors.transparent,
          reflectionBg: const Color(0xFF000000).withValues(alpha: 0.20),
          reflectionBorder: Colors.transparent,
          reflectionAccent: const Color(0xFFFFFFFF),
          divider: const Color(0xFFFFFFFF).withValues(alpha: 0.25),
          footerText: const Color(0xFFFFFFFF).withValues(alpha: 0.80),
          watermark: const Color(0xFFFFFFFF),
          accentLine: const Color(0xFFFFFFFF),
          backgroundAsset: 'assets/images/share/scenic-ocean.jpg',
        );
    }
  }
}

/// Web-standard Share Studio modal bottom sheet supporting both Quran Ayah cards
/// and Tadabbur Reflection cards with 4 themes, modular toggles, and 390px vertical PNG capture.
class VerseShareSheet extends StatefulWidget {
  final String surahId;
  final String verseId;
  final String surahName;
  final String? arabicText;
  final String? translationText;
  final String? translationId;
  final String? translationLabel;
  final String? shortTafsir;
  final String? shortTafsirSource;
  final List<FootnoteItem>? footnotes;
  final String? annotatedTranslationText;
  final String? reflectionText;
  final String? reflectionAuthor;
  final bool isQuranReflect;
  final String? shareUrlOverride;
  final List<Map<String, dynamic>>? wbwWords;
  final QuranRepository? repository;
  final bool? isThai;

  const VerseShareSheet({
    super.key,
    required this.surahId,
    required this.verseId,
    required this.surahName,
    this.arabicText,
    this.translationText,
    this.translationId,
    this.translationLabel,
    this.shortTafsir,
    this.shortTafsirSource,
    this.footnotes,
    this.annotatedTranslationText,
    this.reflectionText,
    this.reflectionAuthor,
    this.isQuranReflect = false,
    this.shareUrlOverride,
    this.wbwWords,
    this.repository,
    this.isThai,
  });

  static Future<void> show(
    BuildContext context, {
    required String surahId,
    required String verseId,
    required String surahName,
    String? arabicText,
    String? translationText,
    String? translationId,
    String? translationLabel,
    String? shortTafsir,
    String? shortTafsirSource,
    List<FootnoteItem>? footnotes,
    String? annotatedTranslationText,
    String? reflectionText,
    String? reflectionAuthor,
    bool isQuranReflect = false,
    String? shareUrlOverride,
    List<Map<String, dynamic>>? wbwWords,
    QuranRepository? repository,
    bool? isThai,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => VerseShareSheet(
        surahId: surahId,
        verseId: verseId,
        surahName: surahName,
        arabicText: arabicText,
        translationText: translationText,
        translationId: translationId,
        translationLabel: translationLabel,
        shortTafsir: shortTafsir,
        shortTafsirSource: shortTafsirSource,
        footnotes: footnotes,
        annotatedTranslationText: annotatedTranslationText,
        reflectionText: reflectionText,
        reflectionAuthor: reflectionAuthor,
        isQuranReflect: isQuranReflect,
        shareUrlOverride: shareUrlOverride,
        wbwWords: wbwWords,
        repository: repository,
        isThai: isThai,
      ),
    );
  }

  @override
  State<VerseShareSheet> createState() => _VerseShareSheetState();
}

class _VerseShareSheetState extends State<VerseShareSheet> {
  static const MethodChannel _mediaShareChannel = MethodChannel(
    'com.thaiquran.app/media_share',
  );

  final GlobalKey _cardKey = GlobalKey();
  final GlobalKey _exportCardKey = GlobalKey();
  final GlobalKey _shareButtonKey = GlobalKey();
  final PageController _pageController = PageController();

  late String _arabicText;
  late String _translationText;
  late String _translationLabel;
  String? _shortTafsir;
  late String _shortTafsirSource;
  List<FootnoteItem> _footnotes = const [];
  String? _annotatedTranslationText;
  List<Map<String, dynamic>> _wbwWords = const [];

  late bool _includeReflection;
  bool _includeArabic = true;
  bool _includeTranslation = true;
  bool _includeWbw = false;
  bool _includeTafsir = false;
  bool _includeFootnotes = false;
  ShareCardTheme _theme = ShareCardTheme.emerald;
  ShareCardAspectRatio _aspectRatio = ShareCardAspectRatio.portrait;
  bool _precachedScenic = false;
  double _fontScale = 1.0;
  int _activeSlideIndex = 0;
  ShareSlideData? _exportSlide;
  bool _isGenerating = false;
  bool _isCopyingImage = false;
  bool _isSavingImage = false;

  String? _toastMessage;
  Timer? _toastTimer;
  String _effectiveLang = 'th';
  String _primaryTranslationId = 'thai_v3';

  String get _verseKey => '${widget.surahId}:${widget.verseId}';
  bool get _hasReflectionInput =>
      widget.reflectionText != null && widget.reflectionText!.trim().isNotEmpty;

  String get _shareUrl {
    final override = widget.shareUrlOverride?.trim();
    if (override != null && override.isNotEmpty) return override;
    return 'https://quran-th.com/surah/${widget.surahId}#v-${widget.verseId}';
  }

  @override
  void initState() {
    super.initState();
    _arabicText = stripInvisibleShareChars(widget.arabicText ?? '').trim();
    _translationText = _cleanPlainTranslation(widget.translationText ?? '');
    _translationLabel = stripInvisibleShareChars(
      widget.translationLabel ?? '',
    ).trim();
    final rawTafsir = stripInvisibleShareChars(widget.shortTafsir ?? '').trim();
    _shortTafsir = rawTafsir.isNotEmpty ? rawTafsir : null;
    _shortTafsirSource = widget.shortTafsirSource?.trim().isNotEmpty == true
        ? widget.shortTafsirSource!.trim()
        : 'Al-Mukhtasar';
    _footnotes = widget.footnotes ?? const [];
    final rawAnnotated = widget.annotatedTranslationText?.trim();
    if (rawAnnotated != null && rawAnnotated.isNotEmpty) {
      _annotatedTranslationText = _cleanPlainTranslation(rawAnnotated);
    }
    _wbwWords = _filterWbwWords(widget.wbwWords);

    _includeReflection = _hasReflectionInput;

    _readProviderContext();
    _hydrateMissingData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precachedScenic) {
      _precachedScenic = true;
      for (final asset in const [
        'assets/images/share/scenic-mist.jpg',
        'assets/images/share/scenic-dusk.jpg',
        'assets/images/share/scenic-night.jpg',
        'assets/images/share/scenic-ocean.jpg',
      ]) {
        unawaited(precacheImage(AssetImage(asset), context).catchError((_) {}));
      }
    }
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  void _readProviderContext() {
    SettingsProvider? settings;
    TranslationManagerProvider? transManager;
    try {
      settings = Provider.of<SettingsProvider>(context, listen: false);
    } catch (_) {}
    try {
      transManager = Provider.of<TranslationManagerProvider>(
        context,
        listen: false,
      );
    } catch (_) {}

    final explicitTranslationId = widget.translationId?.trim();
    if (settings != null) {
      _primaryTranslationId = (explicitTranslationId != null &&
              explicitTranslationId.isNotEmpty)
          ? explicitTranslationId
          : settings.primaryTranslationId;
      _effectiveLang = resolveEffectiveTranslationLanguage(
        context,
        settings: settings,
        transManager: transManager,
        translationId: _primaryTranslationId,
      );
    } else {
      if (widget.isThai != null) {
        _effectiveLang = widget.isThai! ? 'th' : 'en';
      }
      _primaryTranslationId = resolveShareFootnoteTranslationKey(
        translationId: explicitTranslationId,
        translationLabel: _translationLabel,
        isThai: widget.isThai ?? true,
      );
    }

    if (_translationLabel.isEmpty) {
      _translationLabel = resolveTranslationShareLabel(
        _primaryTranslationId,
        transManager: transManager,
      );
    }

    if (_translationText.isEmpty && widget.repository != null) {
      final verse = widget.repository!.getVerse(widget.surahId, widget.verseId);
      if (verse != null) {
        if (settings != null) {
          final resolved = resolveVerseTranslationText(
            context: context,
            verseKey: _verseKey,
            verse: verse,
            settings: settings,
            transManager: transManager,
            repository: widget.repository,
          );
          if (resolved.isNotEmpty && resolved != 'Loading translation...') {
            _translationText = _cleanPlainTranslation(resolved);
          }
        } else {
          final fallback = _effectiveLang == 'en'
              ? (verse.english != 'N/A' ? verse.english : verse.thaiV3)
              : verse.thaiV3;
          _translationText = _cleanPlainTranslation(fallback);
        }
      }
    }

    if ((_shortTafsir == null || _shortTafsir!.isEmpty) &&
        widget.repository != null) {
      final verse = widget.repository!.getVerse(widget.surahId, widget.verseId);
      if (verse != null) {
        if (_effectiveLang == 'ms' &&
            verse.shortTafsirId?.trim().isNotEmpty == true) {
          _shortTafsir = verse.shortTafsirId!.trim();
          _shortTafsirSource = verse.shortTafsirSourceId ?? 'Mokhtasar (ID)';
        } else if (_effectiveLang != 'th' &&
            verse.shortTafsirEn?.trim().isNotEmpty == true) {
          _shortTafsir = verse.shortTafsirEn!.trim();
          _shortTafsirSource =
              verse.shortTafsirSourceEn ?? 'QuranEnc English Mokhtasar';
        } else if (verse.shortTafsir?.trim().isNotEmpty == true) {
          _shortTafsir = verse.shortTafsir!.trim();
          _shortTafsirSource =
              verse.shortTafsirSource ?? 'QuranEnc Thai Mokhtasar';
        }
      }
    }
  }

  Future<void> _hydrateMissingData() async {
    final futures = <Future<void>>[];

    if (_arabicText.isEmpty) {
      futures.add(_fetchArabic());
    }
    if (_wbwWords.isEmpty && widget.wbwWords == null) {
      futures.add(_fetchWbw());
    }
    if (widget.footnotes == null) {
      futures.add(_fetchFootnotes());
    }
    if (_translationText.isEmpty) {
      futures.add(_fetchTranslationFallback());
    }
    if (_shortTafsir == null || _shortTafsir!.isEmpty) {
      futures.add(_fetchTafsirFallback());
    }

    if (futures.isNotEmpty) {
      await Future.wait(futures);
    }
  }

  Future<void> _fetchArabic() async {
    try {
      String fetched = '';
      if (widget.repository != null) {
        fetched = await widget.repository!.fetchArabicVerse(
          widget.surahId,
          widget.verseId,
        );
      }
      if (fetched.trim().isEmpty) {
        final row = await OfflineQuranDatabaseService.getVerse(_verseKey);
        final dbText = row?['text_uthmani']?.toString() ?? '';
        if (dbText.isNotEmpty) {
          fetched = sanitizeUthmanicText(dbText);
        }
      }
      if (mounted && fetched.trim().isNotEmpty) {
        setState(() => _arabicText = fetched.trim());
      }
    } catch (_) {}
  }

  Future<void> _fetchWbw() async {
    try {
      final words = await OfflineQuranDatabaseService.getVerseWords(_verseKey);
      final filtered = _filterWbwWords(words);
      if (mounted && filtered.isNotEmpty) {
        setState(() => _wbwWords = filtered);
      }
    } catch (_) {}
  }

  Future<void> _fetchFootnotes() async {
    if (_primaryTranslationId.isEmpty) return;
    try {
      final service = FootnoteService();
      final fns = await service.getVerseFootnotes(
        _verseKey,
        translationId: _primaryTranslationId,
      );
      final entry = service.getEntry(_verseKey, _primaryTranslationId);
      if (mounted && (fns.isNotEmpty || entry != null)) {
        setState(() {
          if (widget.footnotes == null && fns.isNotEmpty) {
            _footnotes = fns;
          }
          if (_annotatedTranslationText == null &&
              entry != null &&
              entry.annotated.trim().isNotEmpty) {
            _annotatedTranslationText = _cleanPlainTranslation(entry.annotated);
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _fetchTranslationFallback() async {
    try {
      final text = await OfflineQuranDatabaseService.getTranslation(
        _verseKey,
        lang: _effectiveLang,
      );
      if (mounted &&
          text != null &&
          text.trim().isNotEmpty &&
          text.trim() != 'Loading translation...') {
        setState(() => _translationText = _cleanPlainTranslation(text));
      }
    } catch (_) {}
  }

  Future<void> _fetchTafsirFallback() async {
    try {
      final tafsir = await OfflineQuranDatabaseService.getTafsir(_verseKey);
      if (mounted && tafsir != null && tafsir.trim().isNotEmpty) {
        setState(() {
          _shortTafsir = tafsir.trim();
          _shortTafsirSource = 'QuranEnc Thai Mokhtasar';
        });
      }
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _filterWbwWords(
    List<Map<String, dynamic>>? words,
  ) {
    if (words == null || words.isEmpty) return const [];
    final numeralOnly = RegExp(r'^[\u0660-\u06690-9()]+$');
    return words.where((w) {
      final charType = (w['char_type'] ?? w['type'] ?? '').toString();
      if (charType == 'end') return false;
      final ar = (w['text_uthmani'] ?? w['text'] ?? w['arabic'] ?? '')
          .toString()
          .trim();
      if (ar.isEmpty || numeralOnly.hasMatch(ar)) return false;
      return true;
    }).toList();
  }

  static String _cleanPlainTranslation(String raw) {
    return cleanShareTranslationText(raw, keepFootnoteMarkers: true);
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    if (!mounted) return;
    setState(() => _toastMessage = message);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  bool _isThaiUi() {
    if (widget.isThai != null) return widget.isThai!;
    try {
      return Provider.of<SettingsProvider>(context, listen: false).isThai;
    } catch (_) {
      return true;
    }
  }

  String _wbwWordArabic(Map<String, dynamic> w) {
    final raw = (w['text_uthmani'] ?? w['text'] ?? w['arabic'] ?? '')
        .toString();
    return sanitizeWbwUthmanicText(raw).trim();
  }

  String _wbwWordMeaning(Map<String, dynamic> w) {
    String pick;
    if (_effectiveLang == 'ms') {
      pick = (w['translation_ms'] ?? w['ms'] ?? '').toString();
    } else if (_effectiveLang == 'en') {
      pick = (w['translation_en'] ?? w['en'] ?? w['english'] ?? w['translation'] ?? '')
          .toString();
    } else {
      pick = (w['translation_th'] ?? w['th'] ?? w['thai'] ?? '').toString();
    }
    if (pick.trim().isEmpty) {
      pick = (w['translation_th'] ??
              w['th'] ??
              w['translation_en'] ??
              w['en'] ??
              w['translation'] ??
              w['transliteration'] ??
              w['tr'] ??
              '')
          .toString();
    }
    return pick.trim();
  }

  bool get _hasReflection => _includeReflection && _hasReflectionInput;
  bool get _hasTafsir =>
      _includeTafsir && (_shortTafsir?.trim().isNotEmpty ?? false);
  bool get _hasFootnotes => _includeFootnotes && _footnotes.isNotEmpty;
  bool get _hasWbw => _includeWbw && _wbwWords.isNotEmpty;

  bool get _isWidescreen => _aspectRatio == ShareCardAspectRatio.landscape;
  double get _cardWidth => _aspectRatio.width;
  double get _cardHeight => _aspectRatio.height;
  int get _fontScalePercent => (_fontScale * 100).round();

  String get _displayTranslationText {
    final base = _translationText.trim() == 'Loading translation...'
        ? ''
        : _translationText;
    if (_hasFootnotes) {
      if (_annotatedTranslationText != null &&
          _annotatedTranslationText!.isNotEmpty &&
          !RegExp(r'\[\d+\]').hasMatch(base)) {
        return _annotatedTranslationText!;
      }
      return base;
    }
    return stripFootnoteMarkers(base);
  }

  bool get _isMultiContent =>
      (_hasTafsir && _hasFootnotes) ||
      ((_hasTafsir || _hasFootnotes || _hasWbw || _hasReflection) &&
          (_includeArabic || _includeTranslation));

  bool get _useCompactMode => _fontScale <= 0.90;

  int get _activeContentCount {
    var count = 0;
    if (_hasReflection) count++;
    if (_includeArabic && _arabicText.isNotEmpty) count++;
    if (_includeTranslation && _translationText.isNotEmpty) count++;
    if (_hasWbw) count++;
    if (_hasTafsir) count++;
    if (_hasFootnotes) count++;
    return count;
  }

  void _toggleContentSection(
    bool currentValue,
    VoidCallback applyToggle,
    bool isThai,
  ) {
    if (currentValue && _activeContentCount <= 1) {
      _showToast(
        isThai
            ? 'ต้องเปิดแสดงเนื้อหาอย่างน้อย 1 ส่วน'
            : 'At least one section must stay enabled',
      );
      return;
    }
    setState(applyToggle);
  }

  String _resolvedReflectionAuthor(bool isThai) {
    return resolveShareReflectionAuthor(
      reflectionAuthor: widget.reflectionAuthor,
      isQuranReflect: widget.isQuranReflect,
      isThai: isThai,
    );
  }

  ShareCardLayoutMetrics _buildLayoutMetrics(String translationDisplay) {
    final compact = _useCompactMode;
    final hasFullVerseStack = _includeArabic &&
        _arabicText.isNotEmpty &&
        _hasWbw &&
        _includeTranslation &&
        translationDisplay.isNotEmpty;

    final scale = _fontScale;
    final scaleT = ((scale - 0.75) / 0.75).clamp(0.0, 1.0);
    final arabicLineHeight = hasFullVerseStack
        ? ui.lerpDouble(2.0, 1.82, scaleT)!
        : ui.lerpDouble(2.18, 1.98, scaleT)!;

    final baseArabic = _isMultiContent ? 21.0 : 25.0;
    final baseMeaning = _isMultiContent ? 13.0 : 14.5;

    return ShareCardLayoutMetrics(
      cardWidth: _cardWidth,
      cardHeight: _cardHeight,
      isWidescreen: _isWidescreen,
      compact: compact,
      hasFullVerseStack: hasFullVerseStack,
      arabicSize: (baseArabic * scale).clamp(14.0, 42.0),
      arabicLineHeight: arabicLineHeight,
      wbwArabicSize: (20.0 * scale).clamp(14.0, 32.0),
      wbwMeaningSize: (10.0 * scale).clamp(9.0, 15.0),
      meaningSize: (baseMeaning * scale).clamp(10.5, 24.0),
      reflectionSize: ((_isMultiContent ? 13.0 : 14.0) * scale).clamp(10.5, 23.0),
      tafsirSize: (11.5 * scale).clamp(10.0, 19.0),
      footnoteSize: (10.5 * scale).clamp(9.0, 17.0),
      headerLabelSize: (12.0 * scale).clamp(10.0, 16.0),
      reflectionLabelSize: (10.5 * scale).clamp(9.5, 14.5),
      reflectionAuthorSize: (11.5 * scale).clamp(10.0, 15.5),
      tafsirLabelSize: (11.0 * scale).clamp(9.5, 15.0),
      footnoteLabelSize: (10.5 * scale).clamp(9.5, 14.5),
      footerLabelSize: (11.0 * scale).clamp(9.5, 14.0),
      bodyPadH: _isWidescreen
          ? (hasFullVerseStack ? 28.0 : 34.0)
          : (hasFullVerseStack ? 20.0 : (compact ? 22.0 : 26.0)),
      bodyPadV: hasFullVerseStack
          ? 8.0
          : (_isWidescreen ? 12.0 : (compact ? 12.0 : 16.0)),
      sectionGap: hasFullVerseStack ? 9.0 : (compact ? 12.0 : 16.0),
      wbwGap: hasFullVerseStack ? 8.0 : (compact ? 12.0 : 16.0),
    );
  }

  List<ShareSlideData> _computeSlides({
    required ShareCardLayoutMetrics metrics,
    required bool isThai,
    required String translationDisplay,
  }) {
    final formattedArabic = (_includeArabic && _arabicText.isNotEmpty)
        ? formatArabicAyahText(_arabicText, verseNumber: widget.verseId)
        : null;
    final wbwTokens = _hasWbw
        ? [
            for (final w in _wbwWords)
              ShareWbwToken(
                arabic: _wbwWordArabic(w),
                meaning: _wbwWordMeaning(w),
              ),
          ]
        : const <ShareWbwToken>[];
    final cleanTranslation = (_includeTranslation &&
            translationDisplay.isNotEmpty &&
            translationDisplay != 'Loading translation...')
        ? translationDisplay
        : null;
    final footnotes = _hasFootnotes
        ? [
            for (var i = 0; i < _footnotes.length; i++)
              ShareFootnoteEntry(
                id: _footnotes[i].id,
                index: i,
                text: _footnotes[i].text,
              ),
          ]
        : const <ShareFootnoteEntry>[];

    return paginateShareSlides(
      metrics: metrics,
      isThai: isThai,
      headerReferenceText: '${widget.surahName} · $_verseKey',
      arabicText: formattedArabic,
      wbwTokens: wbwTokens,
      translationText: cleanTranslation,
      reflectionText: _hasReflection ? widget.reflectionText : null,
      resolvedAuthor: _hasReflection ? _resolvedReflectionAuthor(isThai) : null,
      tafsirText: _hasTafsir ? _shortTafsir : null,
      tafsirSource: _hasTafsir ? _shortTafsirSource : null,
      footnotes: footnotes,
      protectThai: (s) => ThaiTextProtectionProvider.protectSafe(context, s),
    );
  }

  void _goToSlide(int index, int totalSlides) {
    final maxIdx = totalSlides > 0 ? totalSlides - 1 : 0;
    final target = index.clamp(0, maxIdx);
    setState(() => _activeSlideIndex = target);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _handleCopyText() async {
    final isThai = _isThaiUi();
    final lines = <String>['${widget.surahName} ($_verseKey)', ''];

    if (_hasReflection) {
      lines.add(widget.reflectionText!.trim());
      lines.add('— ${_resolvedReflectionAuthor(isThai)}');
      lines.add('');
    }

    if (_includeArabic && _arabicText.isNotEmpty) {
      lines.add(
        formatArabicAyahText(_arabicText, verseNumber: widget.verseId),
      );
      lines.add('');
    }

    if (_hasWbw) {
      lines.add(isThai ? 'คำต่อคำ:' : 'Word by Word:');
      final wbwPairs = _wbwWords.map((w) {
        final ar = _wbwWordArabic(w);
        final tr = _wbwWordMeaning(w);
        return tr.isNotEmpty ? '$ar = $tr' : ar;
      }).toList();
      lines.add(wbwPairs.join(' | '));
      lines.add('');
    }

    final translationCopy = _displayTranslationText.trim();
    if (_includeTranslation &&
        translationCopy.isNotEmpty &&
        translationCopy != 'Loading translation...') {
      lines.add(translationCopy);
      final cleanLabel = _translationLabel.replaceAll('(ปรับปรุง)', '').trim();
      if (cleanLabel.isNotEmpty) {
        lines.add('($cleanLabel)');
      }
      lines.add('');
    }

    if (_hasTafsir) {
      lines.add(
        '📖 ${isThai ? 'ตัฟซีรสั้น' : 'Short Tafsir'} ($_shortTafsirSource): ${_shortTafsir!.trim()}',
      );
      lines.add('');
    }

    if (_hasFootnotes) {
      lines.add(isThai ? 'เชิงอรรถ:' : 'Footnotes:');
      for (var i = 0; i < _footnotes.length; i++) {
        final fn = _footnotes[i];
        lines.add(formatShareFootnoteLine(id: fn.id, text: fn.text, index: i));
      }
      lines.add('');
    }

    lines.add('${isThai ? 'อ่านต่อ' : 'Read more'}: $_shareUrl');

    final cleanedCopy = stripInvisibleShareChars(lines.join('\n'));
    await Clipboard.setData(ClipboardData(text: cleanedCopy));
    _showToast(isThai ? 'คัดลอกข้อความแล้ว' : 'Copied text');
  }

  Future<void> _handleCopyLink() async {
    final isThai = _isThaiUi();
    await Clipboard.setData(ClipboardData(text: _shareUrl));
    _showToast(isThai ? 'คัดลอกลิงก์แล้ว' : 'Link copied');
  }

  Future<Uint8List> _captureBoundaryPngBytes(
    GlobalKey key, {
    bool waitForEndOfFrame = true,
  }) async {
    final bgAsset = _ShareCardPalette.of(_theme).backgroundAsset;
    if (bgAsset != null && mounted) {
      await precacheImage(AssetImage(bgAsset), context).catchError((_) {});
    }
    if (waitForEndOfFrame) {
      await WidgetsBinding.instance.endOfFrame;
    }
    final boundary = key.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null) {
      throw StateError('Share card render boundary is unavailable.');
    }

    final size = boundary.size;
    final maxDim = math.max(size.width, size.height);
    final double pixelRatio = maxDim > 0
        ? math.min(3.0, 4096.0 / maxDim).clamp(1.0, 3.0)
        : 3.0;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData?.buffer.asUint8List();
    if (bytes == null) {
      throw StateError('Failed to encode share card PNG.');
    }
    return bytes;
  }

  Future<Uint8List> _captureSlidePngBytes(
    ShareSlideData slide,
    int totalSlides,
  ) async {
    if (totalSlides <= 1) {
      return _captureBoundaryPngBytes(_cardKey);
    }
    setState(() => _exportSlide = slide);
    await WidgetsBinding.instance.endOfFrame;
    return _captureBoundaryPngBytes(_exportCardKey, waitForEndOfFrame: false);
  }

  Future<({Uint8List bytes, String ext, String mime})>
  _encodeJpegOrFallback(Uint8List pngBytes) async {
    if (!kIsWeb) {
      try {
        final encoded = await _mediaShareChannel.invokeMethod<Object?>(
          'encodeJpeg',
          {'bytes': pngBytes, 'quality': 95},
        );
        if (encoded is Uint8List && encoded.isNotEmpty) {
          return (bytes: encoded, ext: 'jpg', mime: 'image/jpeg');
        }
      } on MissingPluginException {
        // Native channel unavailable (e.g., unit tests); fall back to PNG bytes.
      } catch (_) {}
    }
    return (bytes: pngBytes, ext: 'png', mime: 'image/png');
  }

  Future<void> _handleCopyImage(List<ShareSlideData> slides) async {
    if (_isCopyingImage || _isSavingImage || _isGenerating) return;
    final isThai = _isThaiUi();
    if (kIsWeb) {
      _showToast(
        isThai
            ? 'ฟีเจอร์นี้ยังไม่รองรับบนเว็บ กรุณาใช้แชร์หรือคัดลอกข้อความ'
            : 'Copy image is not supported on Web',
      );
      return;
    }
    setState(() => _isCopyingImage = true);
    final safeIdx = _activeSlideIndex.clamp(0, math.max(0, slides.length - 1));

    try {
      final bytes = await _captureBoundaryPngBytes(_cardKey);
      final suffix = slides.length > 1 ? '_${safeIdx + 1}of${slides.length}' : '';
      await _mediaShareChannel.invokeMethod<bool>('copyImage', {
        'bytes': bytes,
        'fileName': 'quran_${widget.surahId}_${widget.verseId}$suffix.png',
      });
      _showToast(
        slides.length > 1
            ? (isThai
                ? 'คัดลอกรูปสไลด์ ${safeIdx + 1}/${slides.length} แล้ว'
                : 'Copied slide ${safeIdx + 1}/${slides.length}')
            : (isThai
                ? 'คัดลอกรูปภาพแล้ว กดวางได้เลย'
                : 'Image copied to clipboard'),
      );
    } catch (e) {
      debugPrint('Error copying verse card image: $e');
      _showToast(
        isThai ? 'ไม่สามารถคัดลอกรูปภาพได้' : 'Could not copy image',
      );
    } finally {
      if (mounted) {
        setState(() => _isCopyingImage = false);
      }
    }
  }

  Future<void> _handleSaveImage(List<ShareSlideData> slides) async {
    if (_isSavingImage || _isCopyingImage || _isGenerating) return;
    final isThai = _isThaiUi();
    if (kIsWeb) {
      _showToast(
        isThai
            ? 'ฟีเจอร์นี้ยังไม่รองรับบนเว็บ กรุณาใช้แชร์หรือคัดลอกข้อความ'
            : 'Save image is not supported on Web',
      );
      return;
    }
    setState(() => _isSavingImage = true);

    try {
      final prefix = _hasReflection ? 'tadabbur' : 'quran';
      if (slides.length <= 1) {
        final pngBytes = await _captureSlidePngBytes(slides.first, 1);
        await _mediaShareChannel.invokeMethod<bool>('saveImage', {
          'bytes': pngBytes,
          'fileName': '${prefix}_${widget.surahId}_${widget.verseId}.jpg',
        });
        _showToast(
          isThai ? 'บันทึกรูปภาพลงอัลบั้มสำเร็จ' : 'Image saved to Photos',
        );
      } else {
        for (var i = 0; i < slides.length; i++) {
          if (!mounted) break;
          _showToast(
            isThai
                ? 'กำลังบันทึก ${i + 1}/${slides.length}...'
                : 'Saving ${i + 1}/${slides.length}...',
          );
          final pngBytes = await _captureSlidePngBytes(slides[i], slides.length);
          await _mediaShareChannel.invokeMethod<bool>('saveImage', {
            'bytes': pngBytes,
            'fileName':
                '${prefix}_${widget.surahId}_${widget.verseId}_${i + 1}of${slides.length}.jpg',
          });
        }
        _showToast(
          isThai
              ? 'บันทึกครบทั้ง ${slides.length} สไลด์แล้ว'
              : 'Saved all ${slides.length} slides',
        );
      }
    } on PlatformException catch (e) {
      debugPrint('Error saving verse card image: $e');
      if (e.code == 'permission_denied') {
        _showToast(
          isThai
              ? 'กรุณาอนุญาตการเข้าถึงคลังรูปภาพเพื่อบันทึก'
              : 'Please allow photo library access to save',
        );
      } else {
        _showToast(
          isThai ? 'ไม่สามารถบันทึกรูปภาพได้' : 'Could not save image',
        );
      }
    } catch (e) {
      debugPrint('Error saving verse card image: $e');
      _showToast(
        isThai ? 'ไม่สามารถบันทึกรูปภาพได้' : 'Could not save image',
      );
    } finally {
      if (mounted) {
        setState(() {
          _exportSlide = null;
          _isSavingImage = false;
        });
      }
    }
  }

  Future<void> _cleanupOldShareTempFiles(Directory dir) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : '';
          if ((name.startsWith('quran_') || name.startsWith('tadabbur_')) &&
              (name.endsWith('.jpg') || name.endsWith('.png'))) {
            await entity.delete().catchError((_) => entity);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _handleShareImage(List<ShareSlideData> slides) async {
    if (_isGenerating || _isCopyingImage || _isSavingImage) return;
    final isThai = _isThaiUi();
    setState(() => _isGenerating = true);

    try {
      final capturedSlides = <({Uint8List bytes, String ext, String mime})>[];
      for (var i = 0; i < slides.length; i++) {
        final pngBytes = await _captureSlidePngBytes(slides[i], slides.length);
        capturedSlides.add(await _encodeJpegOrFallback(pngBytes));
      }

      Rect? origin;
      final btnBox = _shareButtonKey.currentContext?.findRenderObject()
          as RenderBox?;
      if (btnBox != null && btnBox.hasSize) {
        origin = btnBox.localToGlobal(Offset.zero) & btnBox.size;
      }

      final caption = formatImageShareCaption(
        widget.surahId,
        widget.verseId,
        _shareUrl,
      );

      final prefix = _hasReflection ? 'tadabbur' : 'quran';
      final tempFiles = <File>[];
      final xFiles = <XFile>[];

      if (kIsWeb) {
        for (var i = 0; i < capturedSlides.length; i++) {
          final cap = capturedSlides[i];
          final suffix =
              capturedSlides.length > 1 ? '-${i + 1}of${capturedSlides.length}' : '';
          xFiles.add(
            XFile.fromData(
              cap.bytes,
              mimeType: cap.mime,
              name:
                  '$prefix-${widget.surahId}-${widget.verseId}$suffix.${cap.ext}',
            ),
          );
        }
      } else {
        final dir = await getTemporaryDirectory();
        await _cleanupOldShareTempFiles(dir);
        for (var i = 0; i < capturedSlides.length; i++) {
          final cap = capturedSlides[i];
          final suffix =
              capturedSlides.length > 1 ? '_${i + 1}of${capturedSlides.length}' : '';
          final file = File(
            '${dir.path}/${prefix}_${widget.surahId}_${widget.verseId}$suffix.${cap.ext}',
          );
          await file.writeAsBytes(cap.bytes, flush: true);
          tempFiles.add(file);
          xFiles.add(XFile(file.path, mimeType: cap.mime));
        }
      }

      // Reset loading spinner & export overlay BEFORE opening native share sheet
      // so it never stays stuck behind the iPad popover.
      if (mounted) {
        setState(() {
          _exportSlide = null;
          _isGenerating = false;
        });
      }

      if (!kIsWeb && Platform.isIOS && tempFiles.isNotEmpty) {
        try {
          final status = await _mediaShareChannel.invokeMethod<String>(
            'shareImage',
            {
              'filePath': tempFiles.first.path,
              'filePaths': tempFiles.map((f) => f.path).toList(),
              'text': caption,
              'originX': origin?.left,
              'originY': origin?.top,
              'originWidth': origin?.width,
              'originHeight': origin?.height,
            },
          );
          if (status == 'completed') {
            _showToast(isThai ? 'แชร์รูปภาพสำเร็จ' : 'Shared successfully');
          }
          return;
        } on MissingPluginException {
          // Fall back to SharePlus if native channel is unavailable (e.g. tests).
        }
      }

      final shareResult = await SharePlus.instance.share(
        ShareParams(
          files: xFiles,
          text: caption,
          sharePositionOrigin: origin,
        ),
      );
      if (shareResult.status == ShareResultStatus.success) {
        _showToast(isThai ? 'แชร์รูปภาพสำเร็จ' : 'Shared successfully');
      }
    } catch (e) {
      debugPrint('Error sharing verse card image: $e');
      _showToast(
        isThai ? 'ไม่สามารถสร้างรูปภาพสำหรับแชร์ได้' : 'Could not share image',
      );
    } finally {
      if (mounted && (_isGenerating || _exportSlide != null)) {
        setState(() {
          _exportSlide = null;
          _isGenerating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isThai = _isThaiUi();
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;
    final palette = _ShareCardPalette.of(_theme);
    final translationDisplay = _displayTranslationText;
    final metrics = _buildLayoutMetrics(translationDisplay);
    final slides = _computeSlides(
      metrics: metrics,
      isThai: isThai,
      translationDisplay: translationDisplay,
    );
    final safeSlideIndex = _activeSlideIndex.clamp(0, slides.length - 1);
    if (safeSlideIndex != _activeSlideIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() => _activeSlideIndex = safeSlideIndex);
          if (_pageController.hasClients) {
            _pageController.jumpToPage(safeSlideIndex);
          }
        }
      });
    }

    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 560),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppTheme.radius),
            ),
            border: Border(top: BorderSide(color: colors.borderSoft)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildSheetHeader(colors, isThai),
                Divider(height: 1, color: colors.borderSoft),
                Flexible(
                  child: Stack(
                    children: [
                      SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildControlsPanel(colors, isThai),
                            if (slides.length > 1) ...[
                              const SizedBox(height: 10),
                              _buildMultiSlideBanner(
                                colors,
                                isThai,
                                slides.length,
                              ),
                            ],
                            const SizedBox(height: 14),
                            LayoutBuilder(
                              builder: (ctx, box) {
                                final previewScale = math.min(
                                  1.0,
                                  box.maxWidth / _cardWidth,
                                );
                                final previewHeight =
                                    _cardHeight * previewScale;

                                if (slides.length <= 1) {
                                  return Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.topCenter,
                                      child: RepaintBoundary(
                                        key: _cardKey,
                                        child: MediaQuery(
                                          data: MediaQuery.of(context).copyWith(
                                            textScaler: TextScaler.noScaling,
                                          ),
                                          child: SizedBox(
                                            width: _cardWidth,
                                            height: _cardHeight,
                                            child: _buildShareCard(
                                              slide: slides.first,
                                              metrics: metrics,
                                              palette: palette,
                                              isThai: isThai,
                                              cardKey: const ValueKey(
                                                'verse_share_card',
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }

                                return SizedBox(
                                  height: previewHeight,
                                  child: PageView.builder(
                                    controller: _pageController,
                                    itemCount: slides.length,
                                    onPageChanged: (idx) {
                                      if (idx != _activeSlideIndex) {
                                        setState(() => _activeSlideIndex = idx);
                                      }
                                    },
                                    itemBuilder: (_, idx) {
                                      final isCurrent = idx == safeSlideIndex;
                                      return Center(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.topCenter,
                                          child: RepaintBoundary(
                                            key: isCurrent ? _cardKey : null,
                                            child: MediaQuery(
                                              data: MediaQuery.of(
                                                context,
                                              ).copyWith(
                                                textScaler:
                                                    TextScaler.noScaling,
                                              ),
                                              child: SizedBox(
                                                width: _cardWidth,
                                                height: _cardHeight,
                                                child: _buildShareCard(
                                                  slide: slides[idx],
                                                  metrics: metrics,
                                                  palette: palette,
                                                  isThai: isThai,
                                                  cardKey: isCurrent
                                                      ? const ValueKey(
                                                          'verse_share_card',
                                                        )
                                                      : ValueKey(
                                                          'verse_share_card_$idx',
                                                        ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                            if (slides.length > 1) ...[
                              const SizedBox(height: 10),
                              _buildCarouselNavRow(
                                colors: colors,
                                isThai: isThai,
                                activeIndex: safeSlideIndex,
                                totalSlides: slides.length,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (_exportSlide != null)
                        Positioned(
                          left: -10000,
                          top: 0,
                          child: ExcludeSemantics(
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                key: _exportCardKey,
                                child: MediaQuery(
                                  data: MediaQuery.of(context).copyWith(
                                    textScaler: TextScaler.noScaling,
                                  ),
                                  child: SizedBox(
                                    width: _cardWidth,
                                    height: _cardHeight,
                                    child: _buildShareCard(
                                      slide: _exportSlide!,
                                      metrics: metrics,
                                      palette: palette,
                                      isThai: isThai,
                                      cardKey: const ValueKey(
                                        'verse_share_export_card',
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_toastMessage != null)
                        Positioned(
                          left: 24,
                          right: 24,
                          bottom: 12,
                          child: IgnorePointer(
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.textStrong,
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusSm,
                                  ),
                                ),
                                child: Text(
                                  _toastMessage!,
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textInverse,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _buildStickyBottomBar(colors, isThai, slides),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMultiSlideBanner(
    AppThemeColors colors,
    bool isThai,
    int totalSlides,
  ) {
    return Container(
      key: const ValueKey('share_multi_slide_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colors.mushafGoldSoft,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.mushafGoldBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.auto_awesome_motion_outlined,
            size: 16,
            color: colors.mushafGold,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isThai
                  ? 'แบ่งเป็น $totalSlides สไลด์อัตโนมัติตามสัดส่วนที่เลือก · ปรับขนาดตัวอักษรเพื่อเปลี่ยนจำนวนสไลด์'
                  : 'Auto-split into $totalSlides slides to keep exact ratio · Adjust font size to change slide count',
              style: GoogleFonts.notoSansThai(
                fontSize: 11.5,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: colors.textStrong,
              ),
            ),
          ),
          if (totalSlides >= 4) ...[
            const SizedBox(width: 8),
            InkWell(
              onTap: _handleCopyText,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(color: colors.mushafGoldBorder),
                ),
                child: Text(
                  isThai ? 'คัดลอกข้อความ' : 'Copy Text',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.mushafGold,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCarouselNavRow({
    required AppThemeColors colors,
    required bool isThai,
    required int activeIndex,
    required int totalSlides,
  }) {
    final canPrev = activeIndex > 0;
    final canNext = activeIndex < totalSlides - 1;
    final slideLabel = isThai
        ? 'สไลด์ ${activeIndex + 1} / $totalSlides'
        : 'Slide ${activeIndex + 1} / $totalSlides';

    return Row(
      key: const ValueKey('share_carousel_nav'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        InkWell(
          key: const ValueKey('share_slide_prev'),
          onTap: canPrev ? () => _goToSlide(activeIndex - 1, totalSlides) : null,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          child: Opacity(
            opacity: canPrev ? 1.0 : 0.35,
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: colors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                border: Border.all(color: colors.borderSoft),
              ),
              child: Icon(
                Icons.chevron_left_rounded,
                size: 20,
                color: colors.textStrong,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: colors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: colors.borderSoft),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (totalSlides <= 8) ...[
                for (var i = 0; i < totalSlides; i++)
                  GestureDetector(
                    onTap: () => _goToSlide(i, totalSlides),
                    child: Container(
                      width: i == activeIndex ? 14 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: i == activeIndex
                            ? colors.primary
                            : colors.borderSoft,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
              ],
              Text(
                slideLabel,
                style: GoogleFonts.notoSansThai(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textStrong,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        InkWell(
          key: const ValueKey('share_slide_next'),
          onTap: canNext ? () => _goToSlide(activeIndex + 1, totalSlides) : null,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          child: Opacity(
            opacity: canNext ? 1.0 : 0.35,
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: colors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                border: Border.all(color: colors.borderSoft),
              ),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colors.textStrong,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSheetHeader(AppThemeColors colors, bool isThai) {
    final title = _hasReflectionInput
        ? (isThai ? 'แชร์ข้อคิดตะดับบุร' : 'Share Reflection')
        : (isThai ? 'แชร์อายะฮฺ' : 'Share Verse');
    final subtitle = '${widget.surahName} · $_verseKey';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: colors.borderSoft,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 12, 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colors.primaryLight,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(color: colors.primaryLightBorder),
                ),
                child: Icon(
                  Icons.share_outlined,
                  size: 18,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textStrong,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: isThai ? 'ปิด' : 'Close',
                onPressed: () => Navigator.of(context).pop(),
                style: IconButton.styleFrom(
                  backgroundColor: colors.surfaceMuted,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    side: BorderSide(color: colors.borderSoft),
                  ),
                  minimumSize: const Size(34, 34),
                  padding: EdgeInsets.zero,
                ),
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildControlsPanel(AppThemeColors colors, bool isThai) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Text(
                  isThai ? 'แสดงในภาพ:' : 'Include:',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textMuted,
                  ),
                ),
              ),
              if (_hasReflectionInput)
                _buildTogglePill(
                  colors: colors,
                  label: isThai ? 'ข้อคิดตะดับบุร' : 'Reflection',
                  selected: _includeReflection,
                  onTap: () => _toggleContentSection(
                    _includeReflection,
                    () => _includeReflection = !_includeReflection,
                    isThai,
                  ),
                ),
              if (_arabicText.isNotEmpty)
                _buildTogglePill(
                  colors: colors,
                  label: isThai ? 'ภาษาอาหรับ' : 'Arabic',
                  selected: _includeArabic,
                  onTap: () => _toggleContentSection(
                    _includeArabic,
                    () => _includeArabic = !_includeArabic,
                    isThai,
                  ),
                ),
              if (_translationText.isNotEmpty)
                _buildTogglePill(
                  colors: colors,
                  label: isThai ? 'คำแปล' : 'Translation',
                  selected: _includeTranslation,
                  onTap: () => _toggleContentSection(
                    _includeTranslation,
                    () => _includeTranslation = !_includeTranslation,
                    isThai,
                  ),
                ),
              if (_wbwWords.isNotEmpty)
                _buildTogglePill(
                  colors: colors,
                  label: isThai ? 'คำต่อคำ (WBW)' : 'Word-by-Word',
                  selected: _includeWbw,
                  onTap: () => _toggleContentSection(
                    _includeWbw,
                    () => _includeWbw = !_includeWbw,
                    isThai,
                  ),
                ),
              if (_shortTafsir != null && _shortTafsir!.isNotEmpty)
                _buildTogglePill(
                  colors: colors,
                  label: isThai ? 'ตัฟซีรสั้น' : 'Short Tafsir',
                  selected: _includeTafsir,
                  onTap: () => _toggleContentSection(
                    _includeTafsir,
                    () => _includeTafsir = !_includeTafsir,
                    isThai,
                  ),
                ),
              if (_footnotes.isNotEmpty)
                _buildTogglePill(
                  colors: colors,
                  label: isThai
                      ? 'เชิงอรรถทั้งหมด (${_footnotes.length})'
                      : 'All Footnotes (${_footnotes.length})',
                  selected: _includeFootnotes,
                  onTap: () => _toggleContentSection(
                    _includeFootnotes,
                    () => _includeFootnotes = !_includeFootnotes,
                    isThai,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.borderSoft),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                isThai ? 'พื้นหลัง:' : 'Style:',
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textMuted,
                ),
              ),
              _buildThemePill(
                colors: colors,
                theme: ShareCardTheme.emerald,
                label: isThai ? 'มรกต' : 'Emerald',
                swatchColor: const Color(0xFF0E5A4A),
                activeBg: const Color(0xFF0E5A4A),
                activeFg: const Color(0xFFFFFFFF),
              ),
              _buildThemePill(
                colors: colors,
                theme: ShareCardTheme.parchment,
                label: isThai ? 'ครีมทอง' : 'Parchment',
                swatchColor: const Color(0xFF8A6530),
                activeBg: const Color(0xFF8A6530),
                activeFg: const Color(0xFFFAF6EE),
              ),
              _buildThemePill(
                colors: colors,
                theme: ShareCardTheme.midnight,
                label: isThai ? 'ราตรี' : 'Midnight',
                swatchColor: const Color(0xFF131210),
                activeBg: const Color(0xFF131210),
                activeFg: const Color(0xFF4A9E89),
              ),
              _buildThemePill(
                colors: colors,
                theme: ShareCardTheme.minimal,
                label: isThai ? 'มินิมอล' : 'Minimal',
                swatchColor: const Color(0xFF44403C),
                activeBg: const Color(0xFF1C1917),
                activeFg: const Color(0xFFFFFFFF),
              ),
              _buildThemePill(
                colors: colors,
                theme: ShareCardTheme.mist,
                label: isThai ? 'ขุนเขาหมอก' : 'Mist',
                swatchColor: const Color(0xFF1E2D2F),
                activeBg: const Color(0xFF0E5A4A),
                activeFg: const Color(0xFFFFFFFF),
                thumbnailAsset: 'assets/images/share/scenic-mist.jpg',
              ),
              _buildThemePill(
                colors: colors,
                theme: ShareCardTheme.dusk,
                label: isThai ? 'ทะเลทราย' : 'Dusk',
                swatchColor: const Color(0xFF8A6530),
                activeBg: const Color(0xFF0E5A4A),
                activeFg: const Color(0xFFFFFFFF),
                thumbnailAsset: 'assets/images/share/scenic-dusk.jpg',
              ),
              _buildThemePill(
                colors: colors,
                theme: ShareCardTheme.night,
                label: isThai ? 'ฟ้าราตรี' : 'Night',
                swatchColor: const Color(0xFF0D1321),
                activeBg: const Color(0xFF0E5A4A),
                activeFg: const Color(0xFFFFFFFF),
                thumbnailAsset: 'assets/images/share/scenic-night.jpg',
              ),
              _buildThemePill(
                colors: colors,
                theme: ShareCardTheme.ocean,
                label: isThai ? 'ทะเลฟ้าคราม' : 'Ocean',
                swatchColor: const Color(0xFF1B5E86),
                activeBg: const Color(0xFF0E5A4A),
                activeFg: const Color(0xFFFFFFFF),
                thumbnailAsset: 'assets/images/share/scenic-ocean.jpg',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.borderSoft),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                isThai ? 'ขนาด:' : 'Size:',
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textMuted,
                ),
              ),
              for (final ratio in ShareCardAspectRatio.values)
                _buildRatioPill(
                  colors: colors,
                  ratio: ratio,
                  label: ratio.labelFor(isThai),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _buildFontSizeControl(colors, isThai),
        ],
      ),
    );
  }

  Widget _buildTogglePill({
    required AppThemeColors colors,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? colors.primary : colors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: selected ? colors.primary : colors.borderSoft,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 13, color: colors.textInverse),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: GoogleFonts.notoSansThai(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: selected ? colors.textInverse : colors.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThemePill({
    required AppThemeColors colors,
    required ShareCardTheme theme,
    required String label,
    required Color swatchColor,
    required Color activeBg,
    required Color activeFg,
    String? thumbnailAsset,
  }) {
    final isSelected = _theme == theme;
    return InkWell(
      onTap: () => setState(() => _theme = theme),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? activeBg : colors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? activeBg : colors.borderSoft,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (thumbnailAsset != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Image.asset(
                  thumbnailAsset,
                  width: 14,
                  height: 14,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    width: 14,
                    height: 14,
                    color: swatchColor,
                  ),
                ),
              )
            else
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: isSelected ? activeFg : swatchColor,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected
                        ? activeFg.withValues(alpha: 0.4)
                        : colors.borderSoft,
                  ),
                ),
              ),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.notoSansThai(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isSelected ? activeFg : colors.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRatioPill({
    required AppThemeColors colors,
    required ShareCardAspectRatio ratio,
    required String label,
  }) {
    final isSelected = _aspectRatio == ratio;
    return InkWell(
      onTap: () => setState(() => _aspectRatio = ratio),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? colors.primary : colors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? colors.primary : colors.borderSoft,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.notoSansThai(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: isSelected ? colors.textInverse : colors.foreground,
          ),
        ),
      ),
    );
  }

  Widget _buildFontSizeControl(AppThemeColors colors, bool isThai) {
    final percent = _fontScalePercent;
    return Row(
      children: [
        Text(
          isThai ? 'ตัวอักษร:' : 'Font:',
          style: GoogleFonts.notoSansThai(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.textMuted,
          ),
        ),
        const SizedBox(width: 6),
        _buildFontStepButton(
          key: const ValueKey('share_font_decrease'),
          colors: colors,
          label: 'A-',
          enabled: _fontScale > 0.751,
          onTap: () => setState(
            () => _fontScale = (_fontScale - 0.05).clamp(0.75, 1.50),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: colors.primary,
              inactiveTrackColor: colors.borderSoft,
              thumbColor: colors.primary,
            ),
            child: Slider(
              key: const ValueKey('share_font_slider'),
              value: _fontScale.clamp(0.75, 1.50),
              min: 0.75,
              max: 1.50,
              divisions: 15,
              onChanged: (v) => setState(() => _fontScale = v),
            ),
          ),
        ),
        _buildFontStepButton(
          key: const ValueKey('share_font_increase'),
          colors: colors,
          label: 'A+',
          enabled: _fontScale < 1.499,
          onTap: () => setState(
            () => _fontScale = (_fontScale + 0.05).clamp(0.75, 1.50),
          ),
        ),
        const SizedBox(width: 6),
        InkWell(
          onTap: percent == 100 ? null : () => setState(() => _fontScale = 1.0),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(color: colors.borderSoft),
            ),
            child: Text(
              '$percent%',
              style: GoogleFonts.notoSans(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: colors.textStrong,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFontStepButton({
    Key? key,
    required AppThemeColors colors,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Opacity(
        opacity: enabled ? 1.0 : 0.4,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: colors.borderSoft),
          ),
          child: Text(
            label,
            style: GoogleFonts.notoSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: colors.textStrong,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShareCard({
    required ShareSlideData slide,
    required ShareCardLayoutMetrics metrics,
    required _ShareCardPalette palette,
    required bool isThai,
    required Key cardKey,
  }) {
    final arabicWidget = (slide.arabicSegment != null &&
            slide.arabicSegment!.isNotEmpty)
        ? SizedBox(
            width: double.infinity,
            child: Text(
              slide.arabicSegment!,
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              locale: const Locale('ar'),
              style: TextStyle(
                fontFamily: 'UthmanicHafs',
                fontWeight: FontWeight.w400,
                fontSize: metrics.arabicSize,
                height: metrics.arabicLineHeight,
                letterSpacing: 0,
                color: palette.arabicText,
              ),
            ),
          )
        : null;

    final wbwWidget = slide.wbwTokens.isNotEmpty
        ? Directionality(
            textDirection: TextDirection.rtl,
            child: Wrap(
              spacing: metrics.hasFullVerseStack ? 16 : 22,
              runSpacing: metrics.hasFullVerseStack ? 8 : 14,
              alignment: WrapAlignment.center,
              children: [
                for (final word in slide.wbwTokens)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.hasFullVerseStack ? 4 : 5,
                      vertical: metrics.hasFullVerseStack ? 1 : 3,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          word.arabic,
                          textDirection: TextDirection.rtl,
                          locale: const Locale('ar'),
                          style: TextStyle(
                            fontFamily: 'UthmanicHafs',
                            fontWeight: FontWeight.w400,
                            fontSize: metrics.wbwArabicSize,
                            height: 1.4,
                            letterSpacing: 0,
                            color: palette.arabicText,
                          ),
                        ),
                        if (word.meaning.isNotEmpty) ...[
                          SizedBox(
                            height: metrics.hasFullVerseStack ? 2 : 4,
                          ),
                          Builder(
                            builder: (ctx) {
                              return Text(
                                ThaiTextProtectionProvider.protectSafe(
                                  ctx,
                                  word.meaning,
                                ),
                                textDirection: TextDirection.ltr,
                                textAlign: TextAlign.center,
                                locale:
                                    ThaiTextProtectionProvider.localeForText(
                                  word.meaning,
                                  forceThai: isThai,
                                ),
                                style: GoogleFonts.notoSansThai(
                                  fontSize: metrics.wbwMeaningSize,
                                  fontWeight: FontWeight.w500,
                                  height: 1.35,
                                  color: palette.meaningText,
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          )
        : null;

    final translationWidget = (slide.translationSegment != null &&
            slide.translationSegment!.isNotEmpty)
        ? Text(
            ThaiTextProtectionProvider.protectSafe(
              context,
              slide.translationSegment!,
            ),
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            locale: ThaiTextProtectionProvider.localeForText(
              slide.translationSegment!,
              forceThai: isThai,
            ),
            style: GoogleFonts.notoSansThai(
              fontSize: metrics.meaningSize,
              fontWeight: FontWeight.w500,
              height: 1.6,
              color: palette.meaningText,
            ),
          )
        : null;

    final isLongReflection =
        normalizeShareParagraphs(widget.reflectionText ?? '').length > 240;
    final reflectionWidget = (slide.reflectionSegment != null &&
            slide.reflectionSegment!.isNotEmpty)
        ? _buildReflectionCardBox(
            palette,
            isThai,
            metrics.reflectionSize,
            text: slide.reflectionSegment!,
            isContinuation: slide.reflectionIsContinuation,
            isLongReflection: isLongReflection,
            labelSize: metrics.reflectionLabelSize,
            authorSize: metrics.reflectionAuthorSize,
          )
        : null;

    final tafsirTitle = slide.tafsirIsContinuation
        ? (isThai ? 'ตัฟซีรสั้น (ต่อ)' : 'Short Tafsir (cont.)')
        : (isThai
            ? 'ตัฟซีรฉบับย่อ ($_shortTafsirSource)'
            : 'Short Tafsir ($_shortTafsirSource)');
    final tafsirWidget = (slide.tafsirSegment != null &&
            slide.tafsirSegment!.isNotEmpty)
        ? Container(
            key: const ValueKey('share_card_tafsir'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            decoration: BoxDecoration(
              color: palette.innerCardBg,
              borderRadius: BorderRadius.circular(AppTheme.radius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      size: 13,
                      color: palette.watermark,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        ThaiTextProtectionProvider.protectSafe(
                          context,
                          tafsirTitle,
                        ),
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.center,
                        locale: ThaiTextProtectionProvider.localeForText(
                          tafsirTitle,
                          forceThai: isThai,
                        ),
                        style: GoogleFonts.notoSansThai(
                          fontSize: metrics.tafsirLabelSize,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                          color: palette.headerText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  ThaiTextProtectionProvider.protectSafe(
                    context,
                    slide.tafsirSegment!,
                  ),
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  locale: ThaiTextProtectionProvider.localeForText(
                    slide.tafsirSegment!,
                    forceThai: isThai,
                  ),
                  style: GoogleFonts.notoSansThai(
                    fontSize: metrics.tafsirSize,
                    height: 1.55,
                    color: palette.meaningText,
                  ),
                ),
              ],
            ),
          )
        : null;

    final footnotesTitle = slide.footnotesIsContinuation
        ? (isThai ? 'เชิงอรรถ (ต่อ)' : 'Footnotes (cont.)')
        : (isThai ? 'เชิงอรรถทั้งหมด' : 'Footnotes');
    final footnotesWidget = slide.footnoteEntries.isNotEmpty
        ? Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: palette.divider, width: 1),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.notes_rounded,
                      size: 13,
                      color: palette.watermark,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      footnotesTitle,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      locale: isThai ? const Locale('th', 'TH') : null,
                      style: GoogleFonts.notoSansThai(
                        fontSize: metrics.footnoteLabelSize,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        color: palette.headerText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                for (final fn in slide.footnoteEntries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Builder(
                      builder: (ctx) {
                        final fnLine = formatShareFootnoteLine(
                          id: fn.id,
                          text: fn.text,
                          index: fn.index,
                        );
                        return Text(
                          ThaiTextProtectionProvider.protectSafe(ctx, fnLine),
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.center,
                          locale: ThaiTextProtectionProvider.localeForText(
                            fnLine,
                            forceThai: isThai,
                          ),
                          style: GoogleFonts.notoSansThai(
                            fontSize: metrics.footnoteSize,
                            height: 1.5,
                            color: palette.meaningText,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          )
        : null;

    final bodyContent = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: metrics.bodyPadH,
        vertical: metrics.bodyPadV,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (arabicWidget != null) ...[
                arabicWidget,
                if (wbwWidget != null || translationWidget != null) ...[
                  SizedBox(height: metrics.sectionGap),
                  Container(
                    width: 80,
                    height: 1,
                    color: palette.accentLine.withValues(alpha: 0.20),
                  ),
                  SizedBox(height: metrics.sectionGap),
                ] else if (reflectionWidget != null ||
                    tafsirWidget != null ||
                    footnotesWidget != null)
                  SizedBox(height: metrics.sectionGap),
              ],
              if (wbwWidget != null) ...[
                wbwWidget,
                if (translationWidget != null) ...[
                  SizedBox(height: metrics.wbwGap),
                  Container(
                    width: 56,
                    height: 1,
                    color: palette.accentLine.withValues(alpha: 0.14),
                  ),
                  SizedBox(height: metrics.wbwGap),
                ] else if (reflectionWidget != null ||
                    tafsirWidget != null ||
                    footnotesWidget != null)
                  SizedBox(height: metrics.sectionGap),
              ],
              if (translationWidget != null)
                SizedBox(width: double.infinity, child: translationWidget),
              if (reflectionWidget != null) ...[
                if (arabicWidget != null ||
                    wbwWidget != null ||
                    translationWidget != null)
                  SizedBox(height: metrics.sectionGap),
                reflectionWidget,
              ],
              if (tafsirWidget != null) ...[
                if (arabicWidget != null ||
                    wbwWidget != null ||
                    translationWidget != null ||
                    reflectionWidget != null)
                  SizedBox(height: metrics.sectionGap),
                tafsirWidget,
              ],
            ],
          ),
          if (footnotesWidget != null) ...[
            if (arabicWidget != null ||
                wbwWidget != null ||
                translationWidget != null ||
                reflectionWidget != null ||
                tafsirWidget != null)
              SizedBox(height: metrics.sectionGap),
            footnotesWidget,
          ],
        ],
      ),
    );

    final headerText = '${widget.surahName} · $_verseKey';
    final footerText = slide.total > 1
        ? 'quran-th.com  ·  ${slide.index + 1} / ${slide.total}'
        : 'quran-th.com';

    final foregroundColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Minimal Centered Top Reference
        Padding(
          padding: EdgeInsets.fromLTRB(
            _isWidescreen ? 28 : (metrics.hasFullVerseStack ? 24 : 28),
            metrics.hasFullVerseStack ? 14 : (_isWidescreen ? 16 : 20),
            _isWidescreen ? 28 : (metrics.hasFullVerseStack ? 24 : 28),
            metrics.hasFullVerseStack ? 4 : 6,
          ),
          child: Column(
            children: [
              Text(
                ThaiTextProtectionProvider.protectSafe(context, headerText),
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                locale: ThaiTextProtectionProvider.localeForText(
                  headerText,
                  forceThai: isThai,
                ),
                style: GoogleFonts.notoSansThai(
                  fontSize: metrics.headerLabelSize,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  letterSpacing: 0.3,
                  color: palette.headerSubText,
                ),
              ),
              SizedBox(height: metrics.hasFullVerseStack ? 5 : 7),
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 32,
                    height: 1,
                    color: palette.accentLine.withValues(alpha: 0.35),
                  ),
                  const SizedBox(width: 8),
                  Transform.rotate(
                    angle: 0.785398,
                    child: Container(
                      width: 5,
                      height: 5,
                      color: palette.accentLine.withValues(alpha: 0.45),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 32,
                    height: 1,
                    color: palette.accentLine.withValues(alpha: 0.35),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Strict Fixed-Ratio Body: centered inside exact aspect ratio with
        // zero inner FittedBox squeezing.
        Expanded(
          child: Center(
            child: bodyContent,
          ),
        ),

        // Quiet Centered Bottom Watermark + Slide Counter
        Padding(
          padding: EdgeInsets.fromLTRB(
            _isWidescreen ? 28 : (metrics.hasFullVerseStack ? 24 : 28),
            metrics.hasFullVerseStack ? 2 : 4,
            _isWidescreen ? 28 : (metrics.hasFullVerseStack ? 24 : 28),
            metrics.hasFullVerseStack ? 12 : (_isWidescreen ? 14 : 18),
          ),
          child: Text(
            footerText,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.notoSans(
              fontSize: metrics.footerLabelSize,
              fontWeight: FontWeight.w500,
              height: 1.35,
              letterSpacing: 0.6,
              color: palette.footerText.withValues(alpha: 0.78),
            ),
          ),
        ),
      ],
    );

    return Container(
      key: cardKey,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: palette.containerBg,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: palette.containerBorder, width: 1),
      ),
      child: palette.backgroundAsset != null
          ? Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: Image.asset(
                    palette.backgroundAsset!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.48, 1.0],
                        colors: _theme == ShareCardTheme.ocean
                            ? [
                                const Color(0xFF0A2A44).withValues(alpha: 0.24),
                                const Color(0xFF0A2A44).withValues(alpha: 0.30),
                                const Color(0xFF09243C).withValues(alpha: 0.46),
                              ]
                            : _theme == ShareCardTheme.night
                            ? [
                                const Color(0xFF0A162E).withValues(alpha: 0.22),
                                const Color(0xFF0A162E).withValues(alpha: 0.28),
                                const Color(0xFF081022).withValues(alpha: 0.44),
                              ]
                            : [
                                const Color(0xFF0A0E12).withValues(alpha: 0.60),
                                const Color(0xFF0A0E12).withValues(alpha: 0.48),
                                const Color(0xFF0A0E12).withValues(alpha: 0.75),
                              ],
                      ),
                    ),
                  ),
                ),
                foregroundColumn,
              ],
            )
          : foregroundColumn,
    );
  }

  Widget _buildReflectionCardBox(
    _ShareCardPalette palette,
    bool isThai,
    double reflectionFontSize, {
    required String text,
    required bool isContinuation,
    required bool isLongReflection,
    required double labelSize,
    required double authorSize,
  }) {
    final authorName = _resolvedReflectionAuthor(isThai);
    final authorLabel = '— $authorName';
    final headerTitle = isContinuation
        ? (isThai
            ? 'ข้อคิดตะดับบุร (ต่อ) — $authorName'
            : 'Tadabbur Reflection (cont.) — $authorName')
        : (isThai ? 'ข้อคิดตะดับบุร • Tadabbur' : 'Reflection • Tadabbur');

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isLongReflection ? 15 : 16,
        vertical: isLongReflection ? 11 : 13,
      ),
      decoration: BoxDecoration(
        color: palette.reflectionBg,
        borderRadius: BorderRadius.circular(AppTheme.radius),
      ),
      child: Column(
        crossAxisAlignment: isLongReflection
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Text(
            ThaiTextProtectionProvider.protectSafe(context, headerTitle),
            textDirection: TextDirection.ltr,
            textAlign: isLongReflection ? TextAlign.start : TextAlign.center,
            locale: ThaiTextProtectionProvider.localeForText(
              headerTitle,
              forceThai: isThai,
            ),
            style: GoogleFonts.notoSansThai(
              fontSize: labelSize,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: palette.watermark,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            ThaiTextProtectionProvider.protectSafe(
              context,
              text,
            ),
            textDirection: TextDirection.ltr,
            textAlign: isLongReflection ? TextAlign.start : TextAlign.center,
            locale: ThaiTextProtectionProvider.localeForText(
              text,
              forceThai: isThai,
            ),
            style: GoogleFonts.notoSansThai(
              fontSize: reflectionFontSize,
              fontWeight: FontWeight.w500,
              height: isLongReflection ? 1.52 : 1.6,
              color: palette.meaningText,
            ),
          ),
          if (!isContinuation) ...[
            const SizedBox(height: 6),
            Text(
              ThaiTextProtectionProvider.protectSafe(
                context,
                authorLabel,
              ),
              textDirection: TextDirection.ltr,
              textAlign: isLongReflection ? TextAlign.start : TextAlign.center,
              locale: ThaiTextProtectionProvider.localeForText(
                authorLabel,
                forceThai: isThai,
              ),
              style: GoogleFonts.notoSansThai(
                fontSize: authorSize,
                fontWeight: FontWeight.w600,
                height: 1.35,
                color: palette.headerSubText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSecondaryActionButton({
    required AppThemeColors colors,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool isLoading = false,
    bool compact = false,
  }) {
    return Expanded(
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.surfaceMuted,
          foregroundColor: colors.textStrong,
          side: BorderSide(color: colors.borderSoft),
          padding: EdgeInsets.symmetric(
            vertical: 10,
            horizontal: compact ? 6 : 8,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: compact ? 14 : 15,
                height: compact ? 14 : 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              )
            else
              Icon(
                icon,
                size: compact ? 15 : 16,
                color: colors.textMuted,
              ),
            SizedBox(width: compact ? 4 : 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: compact ? 12 : 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStickyBottomBar(
    AppThemeColors colors,
    bool isThai,
    List<ShareSlideData> slides,
  ) {
    final anyBusy = _isGenerating || _isCopyingImage || _isSavingImage;
    final shareLabel = _isGenerating
        ? (isThai ? 'กำลังสร้าง...' : 'Sharing...')
        : (slides.length > 1
            ? (isThai
                ? 'แชร์ทั้งหมด (${slides.length} สไลด์)'
                : 'Share All (${slides.length} Slides)')
            : (isThai ? 'แชร์' : 'Share'));
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.borderSoft)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _buildSecondaryActionButton(
                colors: colors,
                icon: Icons.copy_rounded,
                label: isThai ? 'คัดลอกข้อความ' : 'Copy Text',
                onPressed: _handleCopyText,
              ),
              const SizedBox(width: 8),
              _buildSecondaryActionButton(
                colors: colors,
                icon: Icons.link_rounded,
                label: isThai ? 'คัดลอกลิงก์' : 'Copy Link',
                onPressed: _handleCopyLink,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildSecondaryActionButton(
                colors: colors,
                icon: Icons.image_outlined,
                label: isThai ? 'คัดลอกรูป' : 'Copy Image',
                isLoading: _isCopyingImage,
                compact: true,
                onPressed: anyBusy ? null : () => _handleCopyImage(slides),
              ),
              const SizedBox(width: 6),
              _buildSecondaryActionButton(
                colors: colors,
                icon: Icons.download_rounded,
                label: isThai ? 'บันทึกภาพ' : 'Save Image',
                isLoading: _isSavingImage,
                compact: true,
                onPressed: anyBusy ? null : () => _handleSaveImage(slides),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton(
                  key: _shareButtonKey,
                  onPressed: anyBusy ? null : () => _handleShareImage(slides),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_isGenerating)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      else
                        const Icon(
                          Icons.share_outlined,
                          size: 15,
                          color: Colors.white,
                        ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          shareLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
