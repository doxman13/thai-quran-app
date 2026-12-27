// lib/screens/hifz_wizard_setup_screen.dart
//
// Guided 2-Step Setup Wizard for Hifz (Memorization) Mode.
// Step 1: Portion & Range (Mode toggle + Surah/Page/Review range selection)
// Step 2: Session Plan & Launch (Duration estimate, chunking options, start CTA)
//
// Strictly follows Antigravity UI Refactoring Rules:
// - Zero business logic alteration (launches HifzMemorizeScreen with exact standard config)
// - Theme tokens only (M3 colorScheme, surfaceContainer, primary, etc.)
// - Clean typography hierarchy & 8px grid layout.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:qcf_quran/qcf_quran.dart' as qcf;
import '../data/medina_mushaf_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/offline_surah_names.dart';
import '../data/quran_foundation_repository.dart';
import '../data/quran_repository.dart';
import '../models/hifz_session_config.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/mushaf_edition_picker_sheet.dart';
import '../widgets/surah_picker_sheet.dart';
import 'hifz_memorize_screen.dart';
import 'hifz_mushaf_range_picker_screen.dart';

class HifzWizardSetupScreen extends StatefulWidget {
  final QuranRepository quranRepository;
  final QuranFoundationRepository foundationRepository;
  final HifzSessionType? initialMode;
  final int? initialSurah;
  final int? initialStartVerse;
  final int? initialEndVerse;
  final int? initialRepeatStart;
  final int? initialPage;
  final int? initialStartSurah;
  final int? initialEndSurah;
  final int? initialStartPage;
  final int? initialEndPage;
  final int initialStep;

  const HifzWizardSetupScreen({
    super.key,
    required this.quranRepository,
    required this.foundationRepository,
    this.initialMode,
    this.initialSurah,
    this.initialStartVerse,
    this.initialEndVerse,
    this.initialRepeatStart,
    this.initialPage,
    this.initialStartSurah,
    this.initialEndSurah,
    this.initialStartPage,
    this.initialEndPage,
    this.initialStep = 0,
  });

  @override
  State<HifzWizardSetupScreen> createState() => _HifzWizardSetupScreenState();
}

class _HifzWizardSetupScreenState extends State<HifzWizardSetupScreen> {
  late int _currentStep;
  late HifzSessionType _selectedMode;
  bool _isNewVerses = true;

  // New Verses & shared Surah/Verse/Page state
  // 0 = By Surah, 1 = By Page
  int _nvScopeIndex = 0;
  late int _nvSurah;
  late int _nvStartVerse;
  late int _nvEndVerse;
  late int _nvStartPage;
  late int _nvEndPage;
  int _repeatStart = 1;

  int _pageSurah = 1;
  int _pageStart = 1;
  int _pageEnd = 3;

  // Compatibility accessors used across Step 2 & Step 3 UI
  bool get _isSurahScope => _nvScopeIndex == 0;
  set _isSurahScope(bool value) => _nvScopeIndex = value ? 0 : 1;

  // ignore: unnecessary_getters_setters
  int get _surah => _nvSurah;
  set _surah(int value) => _nvSurah = value;

  // ignore: unnecessary_getters_setters
  int get _startVerse => _nvStartVerse;
  set _startVerse(int value) => _nvStartVerse = value;

  // ignore: unnecessary_getters_setters
  int get _endVerse => _nvEndVerse;
  set _endVerse(int value) => _nvEndVerse = value;

  // ignore: unnecessary_getters_setters
  int get _page => _nvStartPage;
  set _page(int value) => _nvStartPage = value;

  // Review Mode multi-surah & multi-page range state
  // 0 = By Surah Range (multi-surah), 1 = By Verses, 2 = By Page Range
  int _reviewScopeIndex = 0;
  late int _reviewStartSurah;
  late int _reviewEndSurah;
  late int _reviewStartPage;
  late int _reviewEndPage;
  ReviewStyle _reviewStyle = ReviewStyle.standard;
  WordMaskMode _wordMaskMode = WordMaskMode.visible;

  // Session Preferences
  bool _chunkLongVerses = true;

  MushafReadingProvider? _maybeMushafProvider({bool listen = false}) {
    try {
      return Provider.of<MushafReadingProvider>(context, listen: listen);
    } catch (_) {
      return null;
    }
  }

  int _resolveActiveMushafId({bool listen = false}) =>
      _maybeMushafProvider(listen: listen)?.displayMushafId ?? 2;

  @override
  void initState() {
    super.initState();
    final activeMushafId = _resolveActiveMushafId();
    // Legacy step 1 (mode selection) was removed; callers passing 0 or 1 land on
    // Range Selection (step 0), and step >= 2 opens Summary (step 1).
    _currentStep = widget.initialStep >= 2 ? 1 : 0;
    _selectedMode = widget.initialMode ?? HifzSessionType.newVerses;
    _isNewVerses = _selectedMode == HifzSessionType.newVerses;

    _nvSurah = widget.initialSurah ?? widget.initialStartSurah ?? 67; // Default Al-Mulk
    final total = qcf.getVerseCount(_nvSurah);
    _nvStartVerse = (widget.initialStartVerse ?? 1).clamp(1, total);
    _nvEndVerse = (widget.initialEndVerse ?? (_nvStartVerse + 4)).clamp(_nvStartVerse, total);
    _repeatStart = widget.initialRepeatStart ?? 1;
    if (_repeatStart > _nvStartVerse) _repeatStart = _nvStartVerse;

    _nvStartPage = widget.initialPage ??
        widget.initialStartPage ??
        getMedinaMushafPageNumber(
          _nvSurah,
          _nvStartVerse,
          mushafId: activeMushafId,
        );
    _nvEndPage = widget.initialEndPage ??
        getMedinaMushafPageNumber(
          _nvSurah,
          _nvEndVerse,
          mushafId: activeMushafId,
        );
    _initFromPage(_nvStartPage, mushafId: activeMushafId);

    _reviewStartSurah = widget.initialStartSurah ?? _nvSurah;
    _reviewEndSurah = widget.initialEndSurah ?? _reviewStartSurah;
    _reviewStartPage = widget.initialStartPage ?? _nvStartPage;
    _reviewEndPage = widget.initialEndPage ?? _nvEndPage;

    if (widget.initialStartPage != null || widget.initialPage != null) {
      _reviewScopeIndex = 2;
    } else if (widget.initialStartVerse != null && widget.initialStartVerse! > 1) {
      _reviewScopeIndex = 1;
    } else {
      _reviewScopeIndex = 0;
    }

    _loadSavedPreferences();
  }

  void _initFromPage(int page, {int? mushafId}) {
    final activeMushafId = mushafId ?? _resolveActiveMushafId();
    final items = getMedinaMushafPageData(page, mushafId: activeMushafId);
    if (items.isNotEmpty) {
      _pageSurah = items.first['surah']!;
      _pageStart = items.first['start']!;
      _pageEnd = items.last['end']!;
      if (_repeatStart > _pageStart) _repeatStart = _pageStart;
    }
  }

  Future<void> _persistWizardSelection() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hifz_wizard_is_new_verses', _isNewVerses);
    await prefs.setInt('hifz_wizard_nv_scope_index', _nvScopeIndex);
    await prefs.setInt('hifz_nv_surah', _nvSurah);
    await prefs.setInt('hifz_nv_start_verse', _nvStartVerse);
    await prefs.setInt('hifz_nv_end_verse', _nvEndVerse);
    await prefs.setInt('hifz_nv_start_page', _nvStartPage);
    await prefs.setInt('hifz_nv_end_page', _nvEndPage);
    await prefs.setInt('hifz_nv_page', _nvStartPage);
    await prefs.setBool('hifz_nv_is_surah_mode', _isSurahScope);
    await prefs.setInt('hifz_nv_repeat_start', _repeatStart);
    await prefs.setInt('hifz_review_scope_index', _reviewScopeIndex);
    await prefs.setInt('hifz_review_start_surah', _reviewStartSurah);
    await prefs.setInt('hifz_review_end_surah', _reviewEndSurah);
    await prefs.setInt('hifz_review_start_page', _reviewStartPage);
    await prefs.setInt('hifz_review_end_page', _reviewEndPage);
    await prefs.setString('hifz_review_style', _reviewStyle.name);
    await prefs.setString('hifz_review_word_mask_mode', _wordMaskMode.name);
    await prefs.setBool('hifz_chunk_long_verses', _chunkLongVerses);
  }

  Future<void> _loadSavedPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _chunkLongVerses = prefs.getBool('hifz_chunk_long_verses') ?? true;
      final savedStyle = prefs.getString('hifz_review_style');
      _reviewStyle = savedStyle == 'light'
          ? ReviewStyle.light
          : ReviewStyle.standard;
      final savedMask = prefs.getString('hifz_review_word_mask_mode');
      _wordMaskMode = WordMaskMode.values.firstWhere(
        (m) => m.name == savedMask,
        orElse: () => WordMaskMode.visible,
      );

      if (widget.initialMode == null) {
        final savedIsNew = prefs.getBool('hifz_wizard_is_new_verses');
        if (savedIsNew != null) {
          _isNewVerses = savedIsNew;
          _selectedMode =
              savedIsNew ? HifzSessionType.newVerses : HifzSessionType.review;
        }
      }

      if (widget.initialPage == null && widget.initialSurah == null) {
        final savedNvScope = prefs.getInt('hifz_wizard_nv_scope_index');
        if (savedNvScope != null) {
          _nvScopeIndex = savedNvScope.clamp(0, 1);
        } else {
          final savedSurahMode = prefs.getBool('hifz_nv_is_surah_mode');
          if (savedSurahMode != null) {
            _nvScopeIndex = savedSurahMode ? 0 : 1;
          }
        }
      }

      if (widget.initialSurah == null && widget.initialStartSurah == null) {
        final savedSurah = prefs.getInt('hifz_nv_surah');
        if (savedSurah != null) {
          _nvSurah = savedSurah.clamp(1, 114);
        }
      }

      final total = qcf.getVerseCount(_nvSurah);
      if (widget.initialStartVerse == null) {
        final savedStart = prefs.getInt('hifz_nv_start_verse');
        if (savedStart != null) {
          _nvStartVerse = savedStart.clamp(1, total);
        }
      }
      if (widget.initialEndVerse == null) {
        final savedEnd = prefs.getInt('hifz_nv_end_verse');
        if (savedEnd != null) {
          _nvEndVerse = savedEnd.clamp(_nvStartVerse, total);
        } else {
          _nvEndVerse = (_nvStartVerse + 4).clamp(_nvStartVerse, total);
        }
      }

      final activeMushafId = _resolveActiveMushafId();
      final totalPages = getPagesCountForMushaf(activeMushafId);
      if (widget.initialPage == null && widget.initialStartPage == null) {
        final savedStartPage =
            prefs.getInt('hifz_nv_start_page') ?? prefs.getInt('hifz_nv_page');
        final savedEndPage = prefs.getInt('hifz_nv_end_page');
        _nvStartPage = (savedStartPage ??
                getMedinaMushafPageNumber(
                  _nvSurah,
                  _nvStartVerse,
                  mushafId: activeMushafId,
                ))
            .clamp(1, totalPages);
        _nvEndPage = (savedEndPage ??
                getMedinaMushafPageNumber(
                  _nvSurah,
                  _nvEndVerse,
                  mushafId: activeMushafId,
                ))
            .clamp(_nvStartPage, totalPages);
        _initFromPage(_nvStartPage, mushafId: activeMushafId);
      }

      if (widget.initialStartSurah == null && widget.initialSurah == null) {
        _reviewStartSurah =
            (prefs.getInt('hifz_review_start_surah') ?? _nvSurah).clamp(1, 114);
      }
      if (widget.initialEndSurah == null && widget.initialSurah == null) {
        _reviewEndSurah =
            (prefs.getInt('hifz_review_end_surah') ?? _reviewStartSurah)
                .clamp(_reviewStartSurah, 114);
      }
      if (widget.initialStartPage == null && widget.initialSurah == null) {
        _reviewStartPage =
            (prefs.getInt('hifz_review_start_page') ?? _nvStartPage)
                .clamp(1, totalPages);
      }
      if (widget.initialEndPage == null && widget.initialSurah == null) {
        _reviewEndPage =
            (prefs.getInt('hifz_review_end_page') ?? _reviewStartPage)
                .clamp(_reviewStartPage, totalPages);
      }
      if (widget.initialStartPage == null &&
          widget.initialPage == null &&
          widget.initialStartVerse == null &&
          widget.initialStartSurah == null &&
          widget.initialSurah == null) {
        final savedRevScope = prefs.getInt('hifz_review_scope_index');
        if (savedRevScope != null) {
          _reviewScopeIndex = savedRevScope.clamp(0, 2);
        }
      }

      if (widget.initialRepeatStart == null) {
        final savedRepeat = prefs.getInt('hifz_nv_repeat_start');
        final currentStart = _isSurahScope ? _nvStartVerse : _pageStart;
        if (savedRepeat != null) {
          _repeatStart = savedRepeat.clamp(1, currentStart);
        }
      }
    });
  }

  int get _totalVersesInSurah => qcf.getVerseCount(_surah);

  int _getJuzForPage(int page) {
    final activeMushafId = _resolveActiveMushafId();
    try {
      final items = getMedinaMushafPageData(page, mushafId: activeMushafId);
      if (items.isNotEmpty) {
        final surah = items.first['surah'] ?? 1;
        final start = items.first['start'] ?? 1;
        return qcf.getJuzNumber(surah, start);
      }
    } catch (_) {}
    return 1;
  }

  void _nextStep() {
    if (_currentStep < 1) {
      setState(() => _currentStep++);
      _persistWizardSelection();
    } else {
      _launchSession();
    }
  }

  void _prevStep() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    } else {
      Navigator.pop(context);
    }
  }

  /// Synchronizes the active Surah, verse bounds, and corresponding Mushaf pages
  /// across both New Verses (`bySurah` / `byPage`) and Review (`bySurah` / `byVerses` / `byPage`) tabs,
  /// and persists the updated state to [SharedPreferences].
  void _syncActiveSurah(
    int surahId, {
    int? startVerse,
    int? endVerse,
    int? page,
    bool? forNewVerses,
  }) {
    final clampedSurah = surahId.clamp(1, 114);
    final total = qcf.getVerseCount(clampedSurah);
    final useNewVerses =
        forNewVerses ?? (_selectedMode == HifzSessionType.newVerses);
    final sVerse = (startVerse ?? 1).clamp(1, total);
    final defaultEnd = useNewVerses ? (sVerse + 4).clamp(1, total) : total;
    final eVerse = (endVerse ?? defaultEnd).clamp(sVerse, total);
    final activeMushafId = _resolveActiveMushafId();
    final totalPages = getPagesCountForMushaf(activeMushafId);
    final startPage = page != null
        ? page.clamp(1, totalPages)
        : getMedinaMushafPageNumber(
            clampedSurah,
            sVerse,
            mushafId: activeMushafId,
          );
    final endPage = page != null
        ? page.clamp(1, totalPages)
        : getMedinaMushafPageNumber(
            clampedSurah,
            eVerse,
            mushafId: activeMushafId,
          );

    setState(() {
      _nvSurah = clampedSurah;
      _nvStartVerse = sVerse;
      _nvEndVerse = eVerse;
      _repeatStart = 1;

      _nvStartPage = startPage;
      _nvEndPage = endPage;
      _initFromPage(startPage, mushafId: activeMushafId);

      _reviewStartSurah = clampedSurah;
      _reviewEndSurah = clampedSurah;
      _reviewStartPage = startPage;
      _reviewEndPage = endPage;
    });
    _persistWizardSelection();
  }

  void _syncSurahSelection(
    int newSurah, {
    int? startVerse,
    int? endVerse,
    bool forNewVerses = true,
  }) {
    _syncActiveSurah(
      newSurah,
      startVerse: startVerse,
      endVerse: endVerse,
      forNewVerses: forNewVerses,
    );
  }

  void _applyReviewStartSurah(int picked) {
    final activeMushafId = _resolveActiveMushafId();
    final clamped = picked.clamp(1, 114);
    setState(() {
      _reviewStartSurah = clamped;
      if (_reviewEndSurah < _reviewStartSurah) {
        _reviewEndSurah = _reviewStartSurah;
      }
      _nvSurah = clamped;
      final total = qcf.getVerseCount(clamped);
      _nvStartVerse = 1;
      _nvEndVerse = total;
      _reviewStartPage = getMedinaMushafPageNumber(
        _reviewStartSurah,
        1,
        mushafId: activeMushafId,
      );
      _reviewEndPage = getMedinaMushafPageNumber(
        _reviewEndSurah,
        qcf.getVerseCount(_reviewEndSurah),
        mushafId: activeMushafId,
      );
      _nvStartPage = _reviewStartPage;
      _nvEndPage = _reviewEndPage;
      _initFromPage(_nvStartPage, mushafId: activeMushafId);
    });
    _persistWizardSelection();
  }

  void _applyReviewEndSurah(int picked) {
    final activeMushafId = _resolveActiveMushafId();
    final clamped = picked.clamp(1, 114);
    setState(() {
      _reviewEndSurah = clamped;
      if (_reviewEndSurah < _reviewStartSurah) {
        _reviewStartSurah = _reviewEndSurah;
      }
      _reviewEndPage = getMedinaMushafPageNumber(
        _reviewEndSurah,
        qcf.getVerseCount(_reviewEndSurah),
        mushafId: activeMushafId,
      );
      _nvEndPage = _reviewEndPage;
    });
    _persistWizardSelection();
  }

  Future<void> _openVisualPicker() async {
    final activeMushafId = _resolveActiveMushafId();
    final isReviewPageScope =
        _selectedMode == HifzSessionType.review && _reviewScopeIndex == 2;
    final curPage = isReviewPageScope
        ? _reviewStartPage
        : (_isSurahScope
            ? getMedinaMushafPageNumber(
                _surah,
                _startVerse,
                mushafId: activeMushafId,
              )
            : _page);

    final result = await Navigator.push<HifzMushafRangePickerResult>(
      context,
      MaterialPageRoute(
        builder: (_) => HifzMushafRangePickerScreen(
          quranRepository: widget.quranRepository,
          foundationRepository: widget.foundationRepository,
          initialSurah: _surah,
          initialStartVerse: _startVerse,
          initialEndVerse: _endVerse,
          initialPage: curPage,
          mushafId: activeMushafId,
        ),
      ),
    );

    if (result != null && mounted) {
      final latestMushafId = _resolveActiveMushafId();
      if (isReviewPageScope) {
        setState(() {
          _reviewStartPage = result.page;
          _reviewEndPage = result.page;
          _nvStartPage = result.page;
          _nvEndPage = result.page;
          _initFromPage(_nvStartPage, mushafId: latestMushafId);
          _nvSurah = _pageSurah;
          _nvStartVerse = _pageStart;
          _nvEndVerse = _pageEnd;
          _reviewStartSurah = _nvSurah;
          _reviewEndSurah = _nvSurah;
        });
        _persistWizardSelection();
      } else {
        _syncActiveSurah(
          result.surah,
          startVerse: result.startVerse,
          endVerse: result.endVerse,
          page: result.page,
        );
      }
    }
  }

  void _applyQuickPreset(int count) {
    final activeMushafId = _resolveActiveMushafId();
    setState(() {
      if (count == -1) {
        _nvStartVerse = 1;
        _nvEndVerse = _totalVersesInSurah;
      } else {
        _nvEndVerse = (_nvStartVerse + count - 1).clamp(1, _totalVersesInSurah);
      }
      _nvStartPage = getMedinaMushafPageNumber(
        _nvSurah,
        _nvStartVerse,
        mushafId: activeMushafId,
      );
      _nvEndPage = getMedinaMushafPageNumber(
        _nvSurah,
        _nvEndVerse,
        mushafId: activeMushafId,
      );
      _reviewStartPage = _nvStartPage;
      _reviewEndPage = _nvEndPage;
      _initFromPage(_nvStartPage, mushafId: activeMushafId);
    });
    _persistWizardSelection();
  }

  Future<void> _openMushafPickerSheet() async {
    final mushafProv = _maybeMushafProvider();
    if (mushafProv == null) return;
    final settings = context.read<SettingsProvider>();
    final prevMushafId = mushafProv.displayMushafId;
    await MushafEditionPickerSheet.show(
      context,
      colors: settings.getAppColors(),
      repository: widget.foundationRepository,
    );
    if (!mounted) return;
    final nextMushafId = mushafProv.displayMushafId;
    if (nextMushafId != prevMushafId) {
      final totalPages = getPagesCountForMushaf(nextMushafId);
      setState(() {
        _nvStartPage = mapMushafPageBetweenEditions(
          _nvStartPage,
          fromMushafId: prevMushafId,
          toMushafId: nextMushafId,
        ).clamp(1, totalPages);
        _nvEndPage = mapMushafPageBetweenEditions(
          _nvEndPage,
          fromMushafId: prevMushafId,
          toMushafId: nextMushafId,
        ).clamp(_nvStartPage, totalPages);
        _reviewStartPage = mapMushafPageBetweenEditions(
          _reviewStartPage,
          fromMushafId: prevMushafId,
          toMushafId: nextMushafId,
        ).clamp(1, totalPages);
        _reviewEndPage = mapMushafPageBetweenEditions(
          _reviewEndPage,
          fromMushafId: prevMushafId,
          toMushafId: nextMushafId,
        ).clamp(_reviewStartPage, totalPages);
        _initFromPage(_nvStartPage, mushafId: nextMushafId);
      });
      _persistWizardSelection();
    }
  }

  Future<void> _launchSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hifz_chunk_long_verses', _chunkLongVerses);

    if (!mounted) return;
    final activeMushafId = _resolveActiveMushafId();

    if (_selectedMode == HifzSessionType.newVerses) {
      final finalSurah = _isSurahScope ? _surah : _pageSurah;
      final finalStart = _isSurahScope ? _startVerse : _pageStart;
      final finalEnd = _isSurahScope ? _endVerse : _pageEnd;
      final finalPage = _isSurahScope
          ? getMedinaMushafPageNumber(
              finalSurah,
              finalStart,
              mushafId: activeMushafId,
            )
          : _page;

      final finalRepeat = _repeatStart.clamp(1, finalStart);
      await prefs.setInt('hifz_nv_surah', finalSurah);
      await prefs.setInt('hifz_nv_start_verse', finalStart);
      await prefs.setInt('hifz_nv_end_verse', finalEnd);
      await prefs.setInt('hifz_nv_repeat_start', finalRepeat);
      await prefs.setInt('hifz_nv_page', finalPage);
      await prefs.setBool('hifz_nv_is_surah_mode', _isSurahScope);

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HifzMemorizeScreen(
            quranRepository: widget.quranRepository,
            foundationRepository: widget.foundationRepository,
            surahNumber: finalSurah,
            startVerse: finalStart,
            endVerse: finalEnd,
            initialSessionType: HifzSessionType.newVerses,
            repeatStart: finalRepeat,
            initialPage: finalPage,
            isSurahMode: _isSurahScope,
            chunkLongVerses: _chunkLongVerses,
          ),
        ),
      );
    } else {
      // Review Mode
      await prefs.setString('hifz_review_style', _reviewStyle.name);
      await prefs.setString('hifz_review_word_mask_mode', _wordMaskMode.name);
      if (!mounted) return;
      ReviewGranularity granularity;
      ReviewTargetParams params;

      if (_reviewScopeIndex == 0) {
        granularity = ReviewGranularity.bySurah;
        params = ReviewTargetParams.bySurah(
          startSurah: _reviewStartSurah,
          endSurah: _reviewEndSurah,
          reviewStyle: _reviewStyle,
          wordMaskMode: _wordMaskMode,
          mushafId: activeMushafId,
        );
      } else if (_reviewScopeIndex == 1) {
        granularity = ReviewGranularity.byVerses;
        params = ReviewTargetParams.byVerses(
          surahNumber: _surah,
          startVerse: _startVerse,
          endVerse: _endVerse,
          reviewStyle: _reviewStyle,
          wordMaskMode: _wordMaskMode,
          mushafId: activeMushafId,
        );
      } else {
        granularity = ReviewGranularity.byPage;
        params = ReviewTargetParams.byPage(
          startPage: _reviewStartPage,
          endPage: _reviewEndPage,
          reviewStyle: _reviewStyle,
          wordMaskMode: _wordMaskMode,
          mushafId: activeMushafId,
        );
      }

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HifzMemorizeScreen(
            quranRepository: widget.quranRepository,
            foundationRepository: widget.foundationRepository,
            initialSessionType: HifzSessionType.review,
            reviewGranularity: granularity,
            reviewTargetParams: params,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        centerTitle: true,
        elevation: 0,
        backgroundColor: colorScheme.surface,
        leading: IconButton(
          icon: Icon(
            _currentStep > 0 ? Icons.arrow_back_rounded : Icons.close_rounded,
            color: colorScheme.onSurface,
          ),
          onPressed: _prevStep,
        ),
        title: Text(
          isThai ? 'เตรียมการท่องจำ' : 'Hifz Setup Wizard',
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
        actions: [
          if (_maybeMushafProvider(listen: true) != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ActionChip(
                avatar: Icon(
                  Icons.menu_book_rounded,
                  size: 16,
                  color: colorScheme.primary,
                ),
                label: Text(
                  mushafEditionShortLabel(
                    _resolveActiveMushafId(listen: true),
                    v4TajweedEnabled:
                        _maybeMushafProvider(listen: true)?.v4TajweedEnabled ??
                            false,
                    isThai: isThai,
                  ),
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                onPressed: _openMushafPickerSheet,
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // ── Stepper Indicator ─────────────────────────────────────────────
            _buildStepIndicator(colorScheme, textTheme, isThai),
            const SizedBox(height: 8),

            // ── Step Content ──────────────────────────────────────────────────
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (child, anim) {
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.05, 0),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: _buildCurrentStepView(colorScheme, textTheme, isThai),
              ),
            ),

            // ── Sticky Bottom Bar ─────────────────────────────────────────────
            _buildBottomBar(colorScheme, textTheme, isThai),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // Step Indicator Widget
  // ===========================================================================

  Widget _buildStepIndicator(
      ColorScheme colorScheme, TextTheme textTheme, bool isThai) {
    final stepLabels = isThai
        ? ['1. กำหนดช่วง', '2. สรุป & เริ่ม']
        : ['1. Portion', '2. Confirm'];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Column(
        children: [
          Row(
            children: List.generate(2, (index) {
              final isPassed = index < _currentStep;
              final isCurrent = index == _currentStep;

              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    height: 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      color: isPassed || isCurrent
                          ? colorScheme.primary
                          : colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(2, (index) {
              final isCurrent = index == _currentStep;
              return Text(
                stepLabels[index],
                style: textTheme.labelSmall?.copyWith(
                  fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
                  color: isCurrent
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // Step View Switcher
  // ===========================================================================

  Widget _buildCurrentStepView(
      ColorScheme colorScheme, TextTheme textTheme, bool isThai) {
    switch (_currentStep) {
      case 0:
        return _buildStep2RangeSelection(colorScheme, textTheme, isThai);
      case 1:
      default:
        return _buildStep3Summary(colorScheme, textTheme, isThai);
    }
  }

  // ===========================================================================
  // STEP 1: Portion & Range Selection (with inline Mode Switch)
  // ===========================================================================

  Widget _buildStep2RangeSelection(
      ColorScheme colorScheme, TextTheme textTheme, bool isThai) {
    return Column(
      key: ValueKey('range_step_$_selectedMode'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
          child: Material(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  for (final option in [
                    (
                      HifzSessionType.newVerses,
                      Icons.menu_book_rounded,
                      isThai ? 'ท่องอายะฮฺใหม่' : 'New Verses',
                      colorScheme.primary,
                      colorScheme.onPrimary,
                    ),
                    (
                      HifzSessionType.review,
                      Icons.replay_rounded,
                      isThai ? 'ทบทวนความจำ' : 'Review',
                      colorScheme.tertiary,
                      colorScheme.onTertiary,
                    ),
                  ])
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          if (_selectedMode == option.$1) return;
                          setState(() {
                            _selectedMode = option.$1;
                            _isNewVerses =
                                _selectedMode == HifzSessionType.newVerses;
                          });
                          _persistWizardSelection();
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _selectedMode == option.$1
                                ? option.$4
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                option.$2,
                                size: 17,
                                color: _selectedMode == option.$1
                                    ? option.$5
                                    : colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  option.$3,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: _selectedMode == option.$1
                                        ? option.$5
                                        : colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _selectedMode == HifzSessionType.review
              ? _buildReviewStep2RangeSelection(colorScheme, textTheme, isThai)
              : _buildNewVersesStep2RangeSelection(colorScheme, textTheme, isThai),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // STEP 2A: Review Mode Range Selection (Multi-Surah, Verses, or Page Range)
  // ---------------------------------------------------------------------------

  Widget _buildReviewStep2RangeSelection(
      ColorScheme colorScheme, TextTheme textTheme, bool isThai) {
    final names = surahNamePair(_surah.toString());
    final cardName = isThai ? names.th : names.en;
    final otherName = isThai ? names.en : names.th;
    final cardSubName = otherName == cardName ? '' : otherName;
    final verseCount = _endVerse - _startVerse + 1;

    return ListView(
      key: const ValueKey('review_step2'),
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          isThai ? 'เลือกขอบเขตการทบทวน' : 'Select Review Scope',
          style: textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          isThai
              ? 'ทบทวนต่อเนื่องหลายซูเราะฮฺ, เจาะจงอายะฮฺ หรือทบทวนตามช่วงหน้า'
              : 'Review across multiple full Surahs, specific verses, or a page range.',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),

        // Scope Switch: By Surah Range (0) vs By Verses (1) vs By Page Range (2)
        SegmentedButton<int>(
          segments: [
            ButtonSegment<int>(
              value: 0,
              icon: const Icon(Icons.menu_book_rounded, size: 18),
              label: Text(isThai ? 'ช่วงซูเราะฮฺ' : 'By Surah'),
            ),
            ButtonSegment<int>(
              value: 1,
              icon: const Icon(Icons.format_list_numbered_rounded, size: 18),
              label: Text(isThai ? 'ตามอายะฮฺ' : 'By Verses'),
            ),
            ButtonSegment<int>(
              value: 2,
              icon: const Icon(Icons.auto_stories_rounded, size: 18),
              label: Text(isThai ? 'ช่วงหน้า' : 'By Page'),
            ),
          ],
          selected: {_reviewScopeIndex},
          onSelectionChanged: (set) {
            setState(() => _reviewScopeIndex = set.first);
          },
          style: ButtonStyle(
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(height: 16),

        _buildReviewStyleSelector(context, isThai),
        const SizedBox(height: 20),

        if (_reviewScopeIndex == 0) ...[
          // Multi-Surah Range Selector
          SurahSelectorTile(
            surahNumber: _reviewStartSurah,
            label: isThai ? 'ซูเราะฮฺเริ่มต้น' : 'Start Surah',
            onPrevious: _reviewStartSurah > 1
                ? () => _applyReviewStartSurah(_reviewStartSurah - 1)
                : null,
            onNext: _reviewStartSurah < 114
                ? () => _applyReviewStartSurah(_reviewStartSurah + 1)
                : null,
            onTap: () async {
              final picked = await SurahPickerSheet.show(
                context,
                selectedSurah: _reviewStartSurah,
                title: isThai ? 'เลือกซูเราะฮฺเริ่มต้น' : 'Select Start Surah',
              );
              if (picked != null && mounted) {
                _applyReviewStartSurah(picked);
              }
            },
          ),
          const SizedBox(height: 16),
          SurahSelectorTile(
            surahNumber: _reviewEndSurah,
            label: isThai ? 'ซูเราะฮฺสิ้นสุด' : 'End Surah',
            onPrevious: _reviewEndSurah > 1
                ? () => _applyReviewEndSurah(_reviewEndSurah - 1)
                : null,
            onNext: _reviewEndSurah < 114
                ? () => _applyReviewEndSurah(_reviewEndSurah + 1)
                : null,
            onTap: () async {
              final picked = await SurahPickerSheet.show(
                context,
                selectedSurah: _reviewEndSurah,
                title: isThai ? 'เลือกซูเราะฮฺสิ้นสุด' : 'Select End Surah',
              );
              if (picked != null && mounted) {
                _applyReviewEndSurah(picked);
              }
            },
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: Icon(Icons.bolt_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? 'ซูเราะฮฺเดียว' : 'Single Surah'),
                onPressed: () {
                  setState(() => _reviewEndSurah = _reviewStartSurah);
                },
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                backgroundColor: colorScheme.surfaceContainerLow,
              ),
              ActionChip(
                avatar: Icon(Icons.menu_book_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? 'ญุซอ์ 30 (78–114)' : 'Juz 30 (78–114)'),
                onPressed: () {
                  setState(() {
                    _reviewStartSurah = 78;
                    _reviewEndSurah = 114;
                  });
                },
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                backgroundColor: colorScheme.surfaceContainerLow,
              ),
              ActionChip(
                avatar: Icon(Icons.auto_stories_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? 'อัลมุลก์–อันนาส (67–114)' : 'Al-Mulk–An-Nas (67–114)'),
                onPressed: () {
                  setState(() {
                    _reviewStartSurah = 67;
                    _reviewEndSurah = 114;
                  });
                },
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                backgroundColor: colorScheme.surfaceContainerLow,
              ),
              ActionChip(
                avatar: Icon(Icons.stars_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? '10 ซูเราะฮฺสุดท้าย (105–114)' : 'Last 10 (105–114)'),
                onPressed: () {
                  setState(() {
                    _reviewStartSurah = 105;
                    _reviewEndSurah = 114;
                  });
                },
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                backgroundColor: colorScheme.surfaceContainerLow,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colorScheme.primary.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, size: 20, color: colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isThai
                        ? 'ทบทวนทั้งหมด ${(_reviewEndSurah - _reviewStartSurah + 1).clamp(1, 114)} ซูเราะฮฺ (ท่องต่อเนื่องเรียงลำดับ)'
                        : 'Reviewing ${(_reviewEndSurah - _reviewStartSurah + 1).clamp(1, 114)} Surahs in sequence',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else if (_reviewScopeIndex == 1) ...[
          // Surah Card with Calligraphy + Verse RangeSlider
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              SurahStepButton(
                icon: Icons.chevron_left_rounded,
                tooltip: isThai ? 'ซูเราะฮฺก่อนหน้า' : 'Previous Surah',
                onPressed: _surah > 1
                    ? () => _syncSurahSelection(
                          _surah - 1,
                          forNewVerses: false,
                        )
                    : null,
              ),
              const SizedBox(width: 4),
              SurahStepButton(
                icon: Icons.chevron_right_rounded,
                tooltip: isThai ? 'ซูเราะฮฺถัดไป' : 'Next Surah',
                onPressed: _surah < 114
                    ? () => _syncSurahSelection(
                          _surah + 1,
                          forNewVerses: false,
                        )
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: () async {
              final picked = await SurahPickerSheet.show(
                context,
                selectedSurah: _surah,
                title: isThai ? 'เลือกซูเราะฮฺ' : 'Select Surah',
              );
              if (picked != null && mounted) {
                _syncSurahSelection(picked, forNewVerses: false);
              }
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$_surah',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cardName,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          cardSubName.isEmpty
                              ? '$_totalVersesInSurah ${isThai ? 'อายะฮฺ' : 'verses'}'
                              : '$cardSubName · $_totalVersesInSurah ${isThai ? 'อายะฮฺ' : 'verses'}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    String.fromCharCode(0xe000 + _surah),
                    style: const TextStyle(
                      fontFamily: 'QcfSurahName',
                      fontSize: 34,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.unfold_more_rounded,
                      color: colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Interactive Verse Range Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isThai ? 'ช่วงอายะฮฺ' : 'Verse Range',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isThai
                      ? 'อายะฮฺ $_startVerse – $_endVerse ($verseCount อายะฮฺ)'
                      : 'Verse $_startVerse – $_endVerse ($verseCount Verses)',
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Range Slider
          if (_totalVersesInSurah > 1) ...[
            RangeSlider(
              values: RangeValues(
                _startVerse.clamp(1, _totalVersesInSurah).toDouble(),
                _endVerse.clamp(_startVerse.clamp(1, _totalVersesInSurah), _totalVersesInSurah).toDouble(),
              ),
              min: 1,
              max: _totalVersesInSurah.toDouble(),
              divisions: _totalVersesInSurah > 1 ? _totalVersesInSurah - 1 : 1,
              labels: RangeLabels('$_startVerse', '$_endVerse'),
              onChanged: (vals) {
                setState(() {
                  _startVerse = vals.start.round();
                  _endVerse = vals.end.round();
                });
              },
            ),
          ],

          // Quick Range Presets
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: Icon(Icons.bolt_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? '+5 อายะฮฺ' : '+5 Verses'),
                onPressed: () => _applyQuickPreset(5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              ActionChip(
                avatar: Icon(Icons.add_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? '+10 อายะฮฺ' : '+10 Verses'),
                onPressed: () => _applyQuickPreset(10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              ActionChip(
                avatar: Icon(Icons.menu_book_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? 'ทั้งซูเราะฮฺ' : 'Full Surah'),
                onPressed: () => _applyQuickPreset(-1),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ],
          ),
        ] else ...[
          // By Page Range Selector
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isThai
                          ? 'หน้า $_reviewStartPage ถึง $_reviewEndPage'
                          : 'Pages $_reviewStartPage to $_reviewEndPage',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        isThai
                            ? '${_reviewEndPage - _reviewStartPage + 1} หน้า'
                            : '${_reviewEndPage - _reviewStartPage + 1} pages',
                        style: textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  isThai ? 'หน้าเริ่มต้น: $_reviewStartPage' : 'Start Page: $_reviewStartPage',
                  style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                Slider(
                  value: _reviewStartPage
                      .clamp(1, getPagesCountForMushaf(_resolveActiveMushafId(listen: true)))
                      .toDouble(),
                  min: 1,
                  max: getPagesCountForMushaf(_resolveActiveMushafId(listen: true))
                      .toDouble(),
                  divisions:
                      getPagesCountForMushaf(_resolveActiveMushafId(listen: true)) - 1,
                  label: '$_reviewStartPage',
                  onChanged: (v) {
                    setState(() {
                      _reviewStartPage = v.round();
                      if (_reviewEndPage < _reviewStartPage) _reviewEndPage = _reviewStartPage;
                    });
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  isThai ? 'หน้าสิ้นสุด: $_reviewEndPage' : 'End Page: $_reviewEndPage',
                  style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                Slider(
                  value: _reviewEndPage
                      .clamp(1, getPagesCountForMushaf(_resolveActiveMushafId(listen: true)))
                      .toDouble(),
                  min: 1,
                  max: getPagesCountForMushaf(_resolveActiveMushafId(listen: true))
                      .toDouble(),
                  divisions:
                      getPagesCountForMushaf(_resolveActiveMushafId(listen: true)) - 1,
                  label: '$_reviewEndPage',
                  onChanged: (v) {
                    setState(() {
                      _reviewEndPage = v.round();
                      if (_reviewEndPage < _reviewStartPage) _reviewStartPage = _reviewEndPage;
                    });
                  },
                ),
                const SizedBox(height: 8),
                Builder(
                  builder: (context) {
                    final activeMushafId = _resolveActiveMushafId(listen: true);
                    final totalPages = getPagesCountForMushaf(activeMushafId);
                    final juz30Start = getMedinaMushafPageNumber(
                      78,
                      1,
                      mushafId: activeMushafId,
                    );
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ActionChip(
                          avatar: Icon(Icons.bolt_rounded, size: 16, color: colorScheme.primary),
                          label: Text(isThai ? 'หน้าเดียว' : 'Single Page'),
                          onPressed: () {
                            setState(() => _reviewEndPage = _reviewStartPage);
                          },
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                          backgroundColor: colorScheme.surface,
                        ),
                        ActionChip(
                          avatar: Icon(Icons.add_rounded, size: 16, color: colorScheme.primary),
                          label: Text(isThai ? '+2 หน้า' : '+2 Pages'),
                          onPressed: () {
                            setState(() => _reviewEndPage = (_reviewStartPage + 1).clamp(1, totalPages));
                          },
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                          backgroundColor: colorScheme.surface,
                        ),
                        ActionChip(
                          avatar: Icon(Icons.add_rounded, size: 16, color: colorScheme.primary),
                          label: Text(isThai ? '+5 หน้า' : '+5 Pages'),
                          onPressed: () {
                            setState(() => _reviewEndPage = (_reviewStartPage + 4).clamp(1, totalPages));
                          },
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                          backgroundColor: colorScheme.surface,
                        ),
                        ActionChip(
                          avatar: Icon(Icons.menu_book_rounded, size: 16, color: colorScheme.primary),
                          label: Text(
                            isThai
                                ? 'ญุซอ์ 30 ($juz30Start–$totalPages)'
                                : 'Juz 30 ($juz30Start–$totalPages)',
                          ),
                          onPressed: () {
                            setState(() {
                              _reviewStartPage = juz30Start;
                              _reviewEndPage = totalPages;
                            });
                          },
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                          backgroundColor: colorScheme.surface,
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _openVisualPicker,
            icon: const Icon(Icons.auto_stories_outlined, size: 18),
            label: Text(
              isThai ? 'เปิดดูหน้ามุศหัฟจริง' : 'Browse Visual Mushaf',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ],
      ],
    );
  }

  String _maskModeSummaryLabel(bool isThai) {
    switch (_wordMaskMode) {
      case WordMaskMode.visible:
        return isThai ? 'เปิดอ่านทั้งหมด' : 'Visible';
      case WordMaskMode.partial:
        return isThai ? 'ซ่อนบางคำ' : 'Partial';
      case WordMaskMode.hidden:
        return isThai ? 'ซ่อนทั้งหมด' : 'Hidden';
    }
  }

  Widget _buildReviewStyleSelector(BuildContext context, bool isThai) {
    final colors = context.appColors;

    Widget buildStyleCard({
      required ReviewStyle style,
      required String title,
      required String badge,
      required String subtitle,
      required IconData icon,
    }) {
      final selected = _reviewStyle == style;
      return InkWell(
        onTap: () {
          if (_reviewStyle == style) return;
          setState(() => _reviewStyle = style);
          _persistWizardSelection();
        },
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? colors.primaryLight : colors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            border: Border.all(
              color: selected ? colors.primary : colors.borderSoft,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: selected ? colors.primary : colors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: selected ? colors.textInverse : colors.textMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: selected ? colors.primary : colors.textStrong,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? colors.primary.withValues(alpha: 0.14)
                                : colors.surfaceMuted,
                            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                            border: Border.all(
                              color: selected
                                  ? colors.primaryLightBorder
                                  : colors.borderSoft,
                            ),
                          ),
                          child: Text(
                            badge,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: selected ? colors.primary : colors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isThai ? 'รูปแบบการทบทวน' : 'Review Style',
            style: GoogleFonts.notoSansThai(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: colors.textStrong,
            ),
          ),
          const SizedBox(height: 10),
          buildStyleCard(
            style: ReviewStyle.light,
            title: isThai ? 'ทบทวนอิสระ Light' : 'Light Review',
            badge: isThai ? '1 รอบ · ไมค์สด' : '1x · Live Mic',
            subtitle: isThai
                ? 'อ่านรวดเดียว ไฮไลต์คำถูกเขียว-ผิดแดง'
                : 'Single pass with live green/red word highlights',
            icon: Icons.graphic_eq_rounded,
          ),
          const SizedBox(height: 8),
          buildStyleCard(
            style: ReviewStyle.standard,
            title: isThai ? 'ทบทวนมาตรฐาน' : 'Standard Review',
            badge: isThai ? '2 ดู + 2 ซ่อน' : '2x + 2x',
            subtitle: isThai
                ? 'อ่านดูตัวบท 2 รอบ และปิดซ่อน 2 รอบ'
                : '2x visible + 2x hidden passes',
            icon: Icons.repeat_rounded,
          ),
          if (_reviewStyle == ReviewStyle.light) ...[
            const SizedBox(height: 12),
            Text(
              isThai ? 'ตัวบทเริ่มต้น' : 'Initial Text',
              style: GoogleFonts.notoSansThai(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.foreground,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final item in [
                  (
                    WordMaskMode.visible,
                    isThai ? 'เปิดอ่านทั้งหมด' : 'Visible',
                  ),
                  (
                    WordMaskMode.partial,
                    isThai ? 'ซ่อนบางคำ' : 'Partial',
                  ),
                  (
                    WordMaskMode.hidden,
                    isThai ? 'ซ่อนทั้งหมด' : 'Hidden',
                  ),
                ]) ...[
                  if (item.$1 != WordMaskMode.visible) const SizedBox(width: 6),
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        if (_wordMaskMode == item.$1) return;
                        setState(() => _wordMaskMode = item.$1);
                        _persistWizardSelection();
                      },
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _wordMaskMode == item.$1
                              ? colors.primary
                              : colors.surface,
                          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                          border: Border.all(
                            color: _wordMaskMode == item.$1
                                ? colors.primary
                                : colors.borderSoft,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          item.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _wordMaskMode == item.$1
                                ? colors.textInverse
                                : colors.foreground,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // STEP 2B: New Verses Range Selection
  // ---------------------------------------------------------------------------

  Widget _buildNewVersesStep2RangeSelection(
      ColorScheme colorScheme, TextTheme textTheme, bool isThai) {
    final names = surahNamePair(_surah.toString());
    final cardName = isThai ? names.th : names.en;
    final otherName = isThai ? names.en : names.th;
    final cardSubName = otherName == cardName ? '' : otherName;
    final verseCount = _endVerse - _startVerse + 1;

    return ListView(
      key: const ValueKey(1),
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          isThai ? 'เลือกช่วงที่ต้องการท่อง' : 'Select Quran Portion',
          style: textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          isThai
              ? 'แนะนำเลือก 3 ถึง 5 อายะฮฺต่อวัน เพื่อผลลัพธ์ที่ดีที่สุด'
              : '3 to 5 verses per session are recommended for optimal retention.',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),

        // Scope Switch: By Surah vs By Page
        SegmentedButton<bool>(
          segments: [
            ButtonSegment<bool>(
              value: true,
              icon: const Icon(Icons.menu_book_rounded, size: 18),
              label: Text(isThai ? 'ตามซูเราะฮฺ' : 'By Surah'),
            ),
            ButtonSegment<bool>(
              value: false,
              icon: const Icon(Icons.auto_stories_rounded, size: 18),
              label: Text(isThai ? 'ตามหน้ามุศหัฟ' : 'By Page'),
            ),
          ],
          selected: {_isSurahScope},
          onSelectionChanged: (set) {
            setState(() => _isSurahScope = set.first);
          },
          style: ButtonStyle(
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(height: 20),

        if (_isSurahScope) ...[
          // Surah Card with Official QcfSurahName Calligraphy
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              SurahStepButton(
                icon: Icons.chevron_left_rounded,
                tooltip: isThai ? 'ซูเราะฮฺก่อนหน้า' : 'Previous Surah',
                onPressed: _surah > 1
                    ? () => _syncSurahSelection(
                          _surah - 1,
                          forNewVerses: true,
                        )
                    : null,
              ),
              const SizedBox(width: 4),
              SurahStepButton(
                icon: Icons.chevron_right_rounded,
                tooltip: isThai ? 'ซูเราะฮฺถัดไป' : 'Next Surah',
                onPressed: _surah < 114
                    ? () => _syncSurahSelection(
                          _surah + 1,
                          forNewVerses: true,
                        )
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: () async {
              final picked = await SurahPickerSheet.show(
                context,
                selectedSurah: _surah,
                title: isThai ? 'เลือกซูเราะฮฺ' : 'Select Surah',
              );
              if (picked != null && mounted) {
                _syncSurahSelection(picked, forNewVerses: true);
              }
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  // Surah Number
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$_surah',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),

                  // Surah Names
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cardName,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          cardSubName.isEmpty
                              ? '$_totalVersesInSurah ${isThai ? 'อายะฮฺ' : 'verses'}'
                              : '$cardSubName · $_totalVersesInSurah ${isThai ? 'อายะฮฺ' : 'verses'}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Official Calligraphy Badge
                  Text(
                    String.fromCharCode(0xe000 + _surah),
                    style: const TextStyle(
                      fontFamily: 'QcfSurahName',
                      fontSize: 34,
                      color: Color(0xFF1B5E20),
                    ),
                  ),
                  const SizedBox(width: 8),

                  Icon(Icons.unfold_more_rounded,
                      color: colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Interactive Verse Range Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isThai ? 'ช่วงอายะฮฺ' : 'Verse Range',
                style: textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isThai
                      ? 'อายะฮฺ $_startVerse – $_endVerse ($verseCount อายะฮฺ)'
                      : 'Verse $_startVerse – $_endVerse ($verseCount Verses)',
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Range Slider (Smooth alternative to dropdown scrolling)
          if (_totalVersesInSurah > 1) ...[
            RangeSlider(
              values: RangeValues(
                _startVerse.clamp(1, _totalVersesInSurah).toDouble(),
                _endVerse.clamp(_startVerse.clamp(1, _totalVersesInSurah), _totalVersesInSurah).toDouble(),
              ),
              min: 1,
              max: _totalVersesInSurah.toDouble(),
              divisions: _totalVersesInSurah > 1 ? _totalVersesInSurah - 1 : 1,
              labels: RangeLabels('$_startVerse', '$_endVerse'),
              onChanged: (vals) {
                setState(() {
                  _startVerse = vals.start.round();
                  _endVerse = vals.end.round();
                  if (_repeatStart > _startVerse) _repeatStart = _startVerse;
                });
              },
            ),
          ],

          // Quick Range Presets
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: Icon(Icons.bolt_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? '+3 อายะฮฺ' : '+3 Verses'),
                onPressed: () => _applyQuickPreset(3),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              ActionChip(
                avatar: Icon(Icons.add_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? '+5 อายะฮฺ' : '+5 Verses'),
                onPressed: () => _applyQuickPreset(5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              ActionChip(
                avatar: Icon(Icons.add_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? '+10 อายะฮฺ' : '+10 Verses'),
                onPressed: () => _applyQuickPreset(10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              ActionChip(
                avatar: Icon(Icons.menu_book_rounded, size: 16, color: colorScheme.primary),
                label: Text(isThai ? 'ทั้งซูเราะฮฺ' : 'Full Surah'),
                onPressed: () => _applyQuickPreset(-1),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ],
          ),

          // Repeat / Linking start selector for By Surah mode
          _buildRepeatStartControl(colorScheme, textTheme, isThai),

          const SizedBox(height: 20),

          // Visual Mushaf Picker Link
          OutlinedButton.icon(
            onPressed: _openVisualPicker,
            icon: const Icon(Icons.auto_stories_outlined, size: 18),
            label: Text(
              isThai ? 'แตะเลือกบนหน้ามุศหัฟจริง' : 'Select on Mushaf Page',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ] else ...[
          // Page Scope Selection
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isThai ? 'หน้ามุศหัฟ: $_page' : 'Mushaf Page: $_page',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Juz ${_getJuzForPage(_page)}',
                        style: textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Slider(
                  value: _page
                      .clamp(1, getPagesCountForMushaf(_resolveActiveMushafId(listen: true)))
                      .toDouble(),
                  min: 1,
                  max: getPagesCountForMushaf(_resolveActiveMushafId(listen: true))
                      .toDouble(),
                  divisions:
                      getPagesCountForMushaf(_resolveActiveMushafId(listen: true)) - 1,
                  label: '$_page',
                  onChanged: (val) {
                    setState(() {
                      _page = val.round();
                      _initFromPage(_page);
                      _surah = _pageSurah;
                      _startVerse = _pageStart;
                      _endVerse = _pageEnd;
                      _reviewStartSurah = _surah;
                      _reviewEndSurah = _surah;
                      _reviewStartPage = _page;
                      _reviewEndPage = _page;
                    });
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  '${surahDisplayName(_pageSurah.toString(), isThai: isThai)} (${isThai ? 'อายะฮฺ' : 'verses'} $_pageStart – $_pageEnd)',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),

          // Repeat / Linking start selector for By Page mode
          _buildRepeatStartControl(colorScheme, textTheme, isThai),

          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: _openVisualPicker,
            icon: const Icon(Icons.auto_stories_outlined, size: 18),
            label: Text(
              isThai ? 'เปิดดูหน้ามุศหัฟจริง' : 'Browse Visual Mushaf',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ],
      ],
    );
  }

  // ===========================================================================
  // Repeat Start Control (Sequence Linking from)
  // ===========================================================================

  Widget _buildRepeatStartControl(
      ColorScheme colorScheme, TextTheme textTheme, bool isThai) {
    if (_selectedMode != HifzSessionType.newVerses) return const SizedBox.shrink();

    final currentStart = _isSurahScope ? _startVerse : _pageStart;
    final currentEnd = _isSurahScope ? _endVerse : _pageEnd;

    if (currentStart <= 1) {
      return Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.link_rounded, size: 20, color: colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                isThai
                    ? 'เริ่มจากต้นซูเราะฮฺ (เชื่อมโยงตั้งแต่ อายะฮฺ 1)'
                    : 'Starting from the beginning (Linked from Verse 1)',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final safeRepeat = _repeatStart.clamp(1, currentStart);

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(Icons.link_rounded, size: 20, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    isThai ? 'ลำดับเชื่อมโยงย้อนหลัง' : 'Sequence Linked From',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isThai
                      ? 'อายะฮฺ $safeRepeat → $currentEnd'
                      : 'V$safeRepeat → V$currentEnd',
                  style: textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            isThai
                ? '💡 เช่น ท่องอายะฮฺ $currentStart–$currentEnd ให้เลือกเริ่มจาก 1 เพื่อเชื่อมโยงเนื้อหาของวันก่อนหน้าเข้ากับรอบนี้'
                : '💡 e.g. Memorizing V$currentStart–V$currentEnd: start from 1 to bridge yesterday\'s session into today\'s drill.',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 10),
          if (currentStart > 1) ...[
            Slider(
              value: safeRepeat.toDouble(),
              min: 1,
              max: currentStart.toDouble(),
              divisions: currentStart - 1 > 0 ? currentStart - 1 : 1,
              label: 'อายะฮฺ $safeRepeat',
              onChanged: (val) {
                setState(() {
                  _repeatStart = val.round();
                });
              },
            ),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => _repeatStart = 1),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    backgroundColor: safeRepeat == 1 ? colorScheme.primaryContainer.withValues(alpha: 0.4) : null,
                  ),
                  child: Text(
                    isThai ? 'จากต้น (อายะฮฺ 1)' : 'From Start (V1)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: safeRepeat == 1 ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => _repeatStart = currentStart),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    backgroundColor: safeRepeat == currentStart ? colorScheme.primaryContainer.withValues(alpha: 0.4) : null,
                  ),
                  child: Text(
                    isThai ? 'เฉพาะวันนี้ (อายะฮฺ $currentStart)' : 'Today (V$currentStart)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: safeRepeat == currentStart ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // STEP 3: Confirm & Launch
  // ===========================================================================

  Widget _buildStep3Summary(
      ColorScheme colorScheme, TextTheme textTheme, bool isThai) {
    final isNew = _selectedMode == HifzSessionType.newVerses;
    final finalSurah = _isSurahScope ? _surah : _pageSurah;
    final finalStart = _isSurahScope ? _startVerse : _pageStart;
    final finalEnd = _isSurahScope ? _endVerse : _pageEnd;
    final count = finalEnd - finalStart + 1;
    final surahName = surahDisplayName(
      finalSurah.toString(),
      isThai: isThai,
    );

    final String planTitle;
    final String planSubtitle;
    final int estMinutes;

    if (isNew) {
      planTitle = '$surahName ($finalSurah:$finalStart–$finalEnd)';
      planSubtitle = isThai
          ? 'จำนวน $count อายะฮฺ · ซ้ำ 15 รอบ/อายะฮฺ + เชื่อมโยง'
          : '$count Verses · 15x drills per verse + linking';
      estMinutes = (count * 2.5).ceil();
    } else {
      final isLight = _reviewStyle == ReviewStyle.light;
      if (_reviewScopeIndex == 0) {
        final totalSurahs = (_reviewEndSurah - _reviewStartSurah + 1).clamp(1, 114);
        final sStartName = surahDisplayName(
          _reviewStartSurah.toString(),
          isThai: isThai,
        );
        final sEndName = surahDisplayName(
          _reviewEndSurah.toString(),
          isThai: isThai,
        );
        planTitle = _reviewStartSurah == _reviewEndSurah
            ? sStartName
            : '$sStartName – $sEndName';
        planSubtitle = isLight
            ? (isThai
                ? 'ทบทวนอิสระ Light (1 รอบ) · $totalSurahs ซูเราะฮฺ พร้อมไฮไลต์คำถูก-ผิดสด'
                : 'Light Review (1× pass) · $totalSurahs Surahs with live word highlights')
            : (isThai
                ? 'ทบทวนทั้งซูเราะฮฺ รวม $totalSurahs ซูเราะฮฺ (ดู 2 รอบ + ซ่อน 2 รอบ)'
                : 'Reviewing $totalSurahs Surahs in sequence (2× visible + 2× hidden)');
        estMinutes = isLight
            ? (totalSurahs * 1.5).ceil().clamp(2, 60)
            : (totalSurahs * 4).clamp(5, 120);
      } else if (_reviewScopeIndex == 1) {
        planTitle = '$surahName ($finalSurah:$_startVerse–$_endVerse)';
        final verseCnt = _endVerse - _startVerse + 1;
        planSubtitle = isLight
            ? (isThai
                ? 'ทบทวนอิสระ Light (1 รอบ) · $verseCnt อายะฮฺ พร้อมไฮไลต์คำถูก-ผิดสด'
                : 'Light Review (1× pass) · $verseCnt Verses with live word highlights')
            : (isThai
                ? 'จำนวน $verseCnt อายะฮฺ (ดู 2 รอบ + ซ่อน 2 รอบ)'
                : '$verseCnt Verses (2× visible + 2× hidden passes)');
        estMinutes = isLight
            ? (verseCnt * 0.3).ceil().clamp(1, 30)
            : (verseCnt * 0.8).ceil().clamp(3, 60);
      } else {
        final maxPages = getPagesCountForMushaf(_resolveActiveMushafId(listen: true));
        final totalPages = (_reviewEndPage - _reviewStartPage + 1).clamp(1, maxPages);
        planTitle = isThai
            ? 'หน้า $_reviewStartPage ถึง $_reviewEndPage'
            : 'Pages $_reviewStartPage to $_reviewEndPage';
        planSubtitle = isLight
            ? (isThai
                ? 'ทบทวนอิสระ Light (1 รอบ) · $totalPages หน้ามุศหัฟ'
                : 'Light Review (1× pass) · $totalPages Mushaf pages')
            : (isThai
                ? 'ทบทวนตามหน้ามุศหัฟ รวม $totalPages หน้า (ดู 2 รอบ + ซ่อน 2 รอบ)'
                : 'Reviewing $totalPages Mushaf pages (2× visible + 2× hidden)');
        estMinutes = isLight
            ? totalPages.clamp(2, 45)
            : (totalPages * 3).clamp(5, 90);
      }
    }

    return ListView(
      key: const ValueKey(2),
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          isThai ? 'สรุปแผนการท่องจำ' : 'Session Plan Summary',
          style: textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          isThai
              ? 'ตรวจสอบความพร้อมและปรับแต่งตัวเลือกก่อนเริ่ม'
              : 'Review your session parameters and start when ready.',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),

        // Hero Summary Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                (isNew ? colorScheme.primaryContainer : colorScheme.tertiaryContainer)
                    .withValues(alpha: 0.7),
                colorScheme.surfaceContainerLow,
              ],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: isNew ? colorScheme.primary : colorScheme.tertiary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isNew
                          ? (isThai ? '🌟 ท่องจำอายะฮฺใหม่' : '🌟 New Verses')
                          : (isThai ? '🔄 ทบทวนความจำ' : '🔄 Review'),
                      style: textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Text(
                    isThai ? 'ประมาณ ~$estMinutes นาที' : 'Est. ~$estMinutes min',
                    style: textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Text(
                planTitle,
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                planSubtitle,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (isNew) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: colorScheme.surface.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    isThai
                        ? '🔗 เชื่อมโยงลำดับ: อายะฮฺ ${_repeatStart.clamp(1, finalStart)} → $finalEnd'
                        : '🔗 Sequence link: Verse ${_repeatStart.clamp(1, finalStart)} → $finalEnd',
                    style: textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: context.appColors.surface,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(color: context.appColors.borderSoft),
                  ),
                  child: Text(
                    _reviewStyle == ReviewStyle.light
                        ? (isThai
                            ? 'ทบทวนอิสระ Light · 1 รอบ · ${_maskModeSummaryLabel(isThai)}'
                            : 'Light Review · 1× pass · ${_maskModeSummaryLabel(isThai)}')
                        : (isThai
                            ? 'ทบทวนมาตรฐาน · 2 ดู + 2 ซ่อน'
                            : 'Standard Review · 2× visible + 2× hidden'),
                    style: GoogleFonts.notoSansThai(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: context.appColors.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 24),

        // Mode-specific Settings
        if (isNew) ...[
          // Chunk long verses toggle
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.splitscreen_rounded,
                      color: colorScheme.primary, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isThai ? 'แบ่งท่อนอายะฮฺยาว' : 'Chunk Long Verses',
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        isThai
                            ? 'แบ่งตามเครื่องหมายวักฟ์เพื่อจำง่ายขึ้น'
                            : 'Splits by Waqf stops for easier memorization.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: _chunkLongVerses,
                  onChanged: (val) {
                    setState(() => _chunkLongVerses = val);
                  },
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ===========================================================================
  // Bottom Action Bar
  // ===========================================================================

  Widget _buildBottomBar(
      ColorScheme colorScheme, TextTheme textTheme, bool isThai) {
    final isLast = _currentStep == 1;

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Row(
        children: [
          if (_currentStep > 0) ...[
            OutlinedButton(
              onPressed: _prevStep,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(96, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Text(isThai ? 'ย้อนกลับ' : 'Back'),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton.icon(
              onPressed: _nextStep,
              icon: Icon(
                isLast ? Icons.play_arrow_rounded : Icons.arrow_forward_rounded,
                size: 22,
              ),
              label: Text(
                isLast
                    ? (_selectedMode == HifzSessionType.newVerses
                        ? (isThai ? 'เริ่มท่องจำทันที' : 'Start Memorizing')
                        : (isThai ? 'เริ่มทบทวนทันที' : 'Start Review'))
                    : (isThai ? 'ถัดไป' : 'Next Step'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: isLast && _selectedMode == HifzSessionType.review
                    ? colorScheme.tertiary
                    : colorScheme.primary,
                foregroundColor: isLast && _selectedMode == HifzSessionType.review
                    ? colorScheme.onTertiary
                    : colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
