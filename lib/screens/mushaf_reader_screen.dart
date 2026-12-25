import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:qcf_quran/qcf_quran.dart';
import 'package:qcf_quran/qcf_quran.dart' as qcf;
import '../data/medina_mushaf_pages.dart';
import '../data/offline_surah_names.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../data/quran_foundation_repository.dart';
import '../data/quran_repository.dart';
import '../models/mushaf_models.dart';
import '../models/playback_settings.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/mushaf_audio_provider.dart';
import '../providers/notes_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/translation_manager_provider.dart';
import '../providers/thai_text_protection_provider.dart';
import '../services/footnote_service.dart';
import '../services/indopak_text_service.dart';
import '../services/mushaf_offline_download_manager.dart';
import '../services/tajweed_service.dart';
import '../models/verse.dart';
import '../theme/app_theme.dart';
import '../theme/thai_reading_typography.dart';
import '../shared/shared.dart';
import '../widgets/tajweed_text.dart';
import '../widgets/tadabbur_panel.dart';
import '../widgets/auth_bottom_sheet.dart';
import '../widgets/verse_share_sheet.dart';
import '../providers/supabase_provider.dart';
import 'reading_screen.dart';
import 'settings_screen.dart';
import '../widgets/reciter_picker_sheet.dart';
import '../widgets/audio_playback_settings_sheet.dart';
import '../widgets/tafsir_viewer.dart';
import '../widgets/mushaf_edition_picker_sheet.dart';
import '../widgets/word_by_word_strip.dart';

class MushafReaderScreen extends StatefulWidget {
  final QuranRepository quranRepository;
  final QuranFoundationRepository foundationRepository;
  final String? profileId;
  final int? initialPage;
  final String? initialHighlightVerseKey;
  final Set<String>? initialHighlightVerseKeys;
  final int? initialSurahContext;

  const MushafReaderScreen({
    super.key,
    required this.quranRepository,
    required this.foundationRepository,
    this.profileId,
    this.initialPage,
    this.initialHighlightVerseKey,
    this.initialHighlightVerseKeys,
    this.initialSurahContext,
  });

  @override
  State<MushafReaderScreen> createState() => _MushafReaderScreenState();
}

class _MushafReaderScreenState extends State<MushafReaderScreen> {
  late int _pageNumber;
  late PageController _pageController;
  bool _isTranslationView = false;
  bool _isMenuVisible = true;
  bool _isLandscapeForced = false;
  bool _isVerseSheetOpen = false;
  final TransformationController _zoomController = TransformationController();
  final Set<int> _activePointers = <int>{};
  bool _isPageZoomed = false;
  String? _highlightedVerseKey;
  Timer? _highlightTimer;
  Timer? _menuAutoHideTimer;
  Timer? _pagePersistTimer;
  int? _lastAudioPageNumber;
  int? _activeSurahContext;
  String? _activeProfileId;
  bool _isAudioDrivenPageChange = false;
  int? _preserveHighlightForPage;

  void _resetZoom() {
    if (!_isPageZoomed && _zoomController.value.getMaxScaleOnAxis() <= 1.001) {
      return;
    }
    _zoomController.value = Matrix4.identity();
    if (_isPageZoomed && mounted) {
      setState(() => _isPageZoomed = false);
    }
  }

  void _syncZoomState({bool snapIfNearOne = false}) {
    final scale = _zoomController.value.getMaxScaleOnAxis();
    if (snapIfNearOne && scale <= 1.04) {
      _zoomController.value = Matrix4.identity();
      if (_isPageZoomed && mounted) {
        setState(() => _isPageZoomed = false);
      }
      return;
    }
    final zoomed = scale > 1.02;
    if (zoomed != _isPageZoomed && mounted) {
      setState(() => _isPageZoomed = zoomed);
    }
  }

  Future<void> _setLandscapeMode(bool enableLandscape) async {
    if (_isLandscapeForced == enableLandscape) return;
    setState(() {
      _isLandscapeForced = enableLandscape;
    });
    if (enableLandscape) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      // Re-enable natural orientation after snapping back to portrait.
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (!mounted || _isLandscapeForced) return;
        unawaited(
          SystemChrome.setPreferredOrientations([
            DeviceOrientation.portraitUp,
            DeviceOrientation.portraitDown,
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]),
        );
      });
    }
  }

  void _startAutoHideTimer() {
    _menuAutoHideTimer?.cancel();
    _menuAutoHideTimer = Timer(const Duration(seconds: 7), () {
      if (mounted && _isMenuVisible) {
        setState(() {
          _isMenuVisible = false;
        });
      }
    });
  }

  void _cancelAutoHideTimer() {
    _menuAutoHideTimer?.cancel();
  }

  MushafProfile? _getProfile() {
    final provider = context.read<MushafReadingProvider>();
    return provider.profileById(_activeProfileId ?? widget.profileId) ??
        provider.activeProfile;
  }

  ({int startPage, int targetPage, int currentPage, int lastViewedPage})
  _displayRangeFor(MushafReadingProvider provider, MushafProfile? profile) {
    if (profile == null) {
      return (
        startPage: 1,
        targetPage: getPagesCountForMushaf(provider.displayMushafId),
        currentPage: 1,
        lastViewedPage: 1,
      );
    }
    final activeMushaf = provider.effectiveMushafIdForProfile(profile);
    return provider.displayPagesForProfile(
      profile,
      overrideDisplayMushafId: activeMushaf,
    );
  }

  @override
  void initState() {
    super.initState();
    _activeProfileId = widget.profileId;
    final provider = context.read<MushafReadingProvider>();
    final profile = _getProfile();
    final range = _displayRangeFor(provider, profile);
    final rawInitial = widget.initialPage ?? range.currentPage;
    _pageNumber = _clampInt(rawInitial, range.startPage, range.targetPage);
    _activeSurahContext = widget.initialSurahContext;
    _pageController = PageController(
      initialPage: _pageToIndex(range.startPage, range.targetPage, _pageNumber),
      keepPage: false,
    );
    _highlightedVerseKey = widget.initialHighlightVerseKey;

    _startAutoHideTimer();

    // Enable Wakelock if keepAwake setting is true
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        final settings = Provider.of<SettingsProvider>(context, listen: false);
        final transManager = Provider.of<TranslationManagerProvider>(context, listen: false);
        transManager.loadTranslationIntoCache(settings.primaryTranslationId);
        if (settings.keepAwake) {
          WakelockPlus.enable();
        }
        final readingProv = context.read<MushafReadingProvider>();
        final currentProfile = _getProfile();
        if (currentProfile != null) {
          final activeMushaf = readingProv.effectiveMushafIdForProfile(currentProfile);
          if (visibleMushafTypeIds.contains(activeMushaf)) {
            _activeSurahContext = getPrimarySurahOnMedinaPage(
              _pageNumber,
              preferredSurahId: _activeSurahContext,
              mushafId: activeMushaf,
            );
          }
          await readingProv.updateDisplayProgress(
            profileId: currentProfile.id,
            displayPageNumber: _pageNumber,
            displayMushafId: activeMushaf,
            surahId: _activeSurahContext,
          );
          unawaited(_logMushafPageRead(activeMushaf, _pageNumber));
        }
      }
    });
  }

  @override
  void didUpdateWidget(MushafReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.profileId != oldWidget.profileId) {
      _activeProfileId = widget.profileId;
    }
    if (widget.initialPage != null &&
        widget.initialPage != oldWidget.initialPage) {
      final provider = context.read<MushafReadingProvider>();
      final profile = _getProfile();
      final range = _displayRangeFor(provider, profile);
      _pageNumber = _clampInt(widget.initialPage!, range.startPage, range.targetPage);
      _highlightedVerseKey = widget.initialHighlightVerseKey;
      final audioProvider = context.read<MushafAudioProvider>();
      final activeMushaf = profile != null
          ? provider.effectiveMushafIdForProfile(profile)
          : provider.displayMushafId;
      if (audioProvider.playbackMode == PlaybackMode.repeatRange &&
          !audioProvider.isPageInPlaybackRange(
            _pageNumber,
            mushafId: activeMushaf,
          )) {
        unawaited(audioProvider.cancelRangeLoopToDefault());
      }
      final index = _pageToIndex(range.startPage, range.targetPage, _pageNumber);
      if (_pageController.hasClients) {
        _pageController.jumpToPage(index);
      }
    }
  }

  @override
  void dispose() {
    WakelockPlus.disable();
    _highlightTimer?.cancel();
    _menuAutoHideTimer?.cancel();
    _pagePersistTimer?.cancel();
    _pageController.dispose();
    _zoomController.dispose();
    if (_isLandscapeForced) {
      unawaited(
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
    }
    super.dispose();
  }

  int _pageToIndex(int startPage, int targetPage, int page) {
    return _clampInt(page, startPage, targetPage) - startPage;
  }

  int _indexToPage(int startPage, int targetPage, int index) {
    return _clampInt(startPage + index, startPage, targetPage);
  }

  Future<void> _handlePageChanged(
    MushafProfile profile,
    int page, {
    bool isAudioDriven = false,
  }) async {
    final effectiveIsAudioDriven = isAudioDriven || _isAudioDrivenPageChange;
    final preserveHighlight =
        effectiveIsAudioDriven || _preserveHighlightForPage == page;
    _preserveHighlightForPage = null;
    _highlightTimer?.cancel();
    _resetZoom();
    setState(() {
      _pageNumber = page;
      if (!preserveHighlight) {
        _highlightedVerseKey = null;
      }
      if (_isMenuVisible) {
        _isMenuVisible = false;
      }
    });
    _cancelAutoHideTimer();
    final provider = context.read<MushafReadingProvider>();
    final activeMushaf = provider.effectiveMushafIdForProfile(profile);
    if (!effectiveIsAudioDriven) {
      final audioProvider = context.read<MushafAudioProvider>();
      if (audioProvider.playbackMode == PlaybackMode.repeatRange &&
          !audioProvider.isPageInPlaybackRange(page, mushafId: activeMushaf)) {
        unawaited(audioProvider.cancelRangeLoopToDefault());
      }
    }
    if (visibleMushafTypeIds.contains(activeMushaf)) {
      _activeSurahContext = getPrimarySurahOnMedinaPage(
        page,
        preferredSurahId: _activeSurahContext,
        mushafId: activeMushaf,
      );
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    widget.foundationRepository.prefetchAdjacent(
      mushafId: activeMushaf,
      pageNumber: page,
      isDark: isDark,
      v4Tajweed: provider.v4TajweedEnabled,
    );
    _pagePersistTimer?.cancel();
    _pagePersistTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      unawaited(
        provider.updateDisplayProgress(
          profileId: profile.id,
          displayPageNumber: page,
          displayMushafId: activeMushaf,
          surahId: _activeSurahContext,
        ),
      );
      unawaited(_logMushafPageRead(activeMushaf, page));
    });
  }

  Future<void> _logMushafPageRead(int mushafId, int pageNumber) async {
    try {
      final isDark = mounted && Theme.of(context).brightness == Brightness.dark;
      final v4Tajweed =
          mounted && context.read<MushafReadingProvider>().v4TajweedEnabled;
      final page = await widget.foundationRepository.fetchPage(
        mushafId: mushafId,
        pageNumber: pageNumber,
        isDark: isDark,
        v4Tajweed: v4Tajweed,
      );
      if (!mounted || page.verses.isEmpty) return;
      final verse = page.verses.first;
      await context.read<StatsProvider>().logVerseRead(
        verse.surahId,
        verse.verseId,
      );
    } catch (e) {
      debugPrint('Error logging Mushaf page read: $e');
    }
  }

  Future<void> _goToPage(int page, {bool isAudioDriven = false}) async {
    final profile = _getProfile();
    if (profile == null) return;
    final provider = context.read<MushafReadingProvider>();
    final range = _displayRangeFor(provider, profile);
    final safePage = _clampInt(page, range.startPage, range.targetPage);
    final index = _pageToIndex(range.startPage, range.targetPage, safePage);
    if (!isAudioDriven) {
      _dismissTranslation();
    }
    if (_pageController.hasClients) {
      if (isAudioDriven) {
        _isAudioDrivenPageChange = true;
      }
      try {
        await _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOutCubic,
        );
      } finally {
        if (isAudioDriven) {
          _isAudioDrivenPageChange = false;
        }
      }
    } else {
      await _handlePageChanged(
        profile,
        safePage,
        isAudioDriven: isAudioDriven,
      );
    }
  }

  Future<void> _switchMushaf(int newMushafId) async {
    final provider = context.read<MushafReadingProvider>();
    final currentProfile = _getProfile();
    final oldMushafId = currentProfile != null
        ? provider.effectiveMushafIdForProfile(currentProfile)
        : provider.displayMushafId;
    debugPrint('[Mushaf] _switchMushaf $oldMushafId -> $newMushafId at page $_pageNumber');
    if (oldMushafId == newMushafId) return;

    final currentData = getMedinaMushafPageData(
      _pageNumber,
      mushafId: oldMushafId,
    );
    final topSurah = currentData.isNotEmpty
        ? (currentData.first['surah'] ?? 1)
        : 1;
    final topVerse = currentData.isNotEmpty
        ? (currentData.first['start'] ?? 1)
        : 1;
    var targetPage = getMedinaMushafPageNumber(
      topSurah,
      topVerse,
      mushafId: newMushafId,
    );

    final settings = context.read<SettingsProvider>();
    await provider.setDisplayMushafId(newMushafId);
    unawaited(settings.setPreferredMushafId(newMushafId));
    if (!mounted) return;

    if (currentProfile != null && currentProfile.isFreeRead) {
      final newProfile = await provider.openFreeRead(newMushafId);
      if (!mounted) return;
      targetPage = _clampInt(
        targetPage,
        newProfile.startPage,
        newProfile.targetPage,
      );
      _activeSurahContext = getPrimarySurahOnMedinaPage(
        targetPage,
        preferredSurahId: topSurah,
        mushafId: newMushafId,
      );
      setState(() {
        _activeProfileId = newProfile.id;
        _pageNumber = targetPage;
        _highlightedVerseKey = null;
      });
      final idx = _pageToIndex(
        newProfile.startPage,
        newProfile.targetPage,
        targetPage,
      );
      if (_pageController.hasClients) {
        _pageController.jumpToPage(idx);
      }
      await provider.updateDisplayProgress(
        profileId: newProfile.id,
        displayPageNumber: targetPage,
        displayMushafId: newMushafId,
        surahId: _activeSurahContext,
      );
      return;
    }

    if (currentProfile != null) {
      final newRange = provider.displayPagesForProfile(
        currentProfile,
        overrideDisplayMushafId: newMushafId,
      );
      targetPage = _clampInt(
        targetPage,
        newRange.startPage,
        newRange.targetPage,
      );
      _activeSurahContext = getPrimarySurahOnMedinaPage(
        targetPage,
        preferredSurahId: topSurah,
        mushafId: newMushafId,
      );
      setState(() {
        _pageNumber = targetPage;
        _highlightedVerseKey = null;
      });
      final idx = _pageToIndex(
        newRange.startPage,
        newRange.targetPage,
        targetPage,
      );
      if (_pageController.hasClients) {
        _pageController.jumpToPage(idx);
      }
      await provider.updateDisplayProgress(
        profileId: currentProfile.id,
        displayPageNumber: targetPage,
        displayMushafId: newMushafId,
        surahId: _activeSurahContext,
      );
    }
  }

  void _dismissTranslation() {
    _highlightTimer?.cancel();
    if (_highlightedVerseKey == null) return;
    setState(() {
      _highlightedVerseKey = null;
    });
  }

  void _handleSoftSelectVerse(String verseKey) {
    _highlightTimer?.cancel();
    HapticFeedback.selectionClick();
    final isDeselecting = _highlightedVerseKey == verseKey;
    setState(() {
      _highlightedVerseKey = isDeselecting ? null : verseKey;
      if (!isDeselecting) {
        _isMenuVisible = true;
      }
    });
    if (_isMenuVisible) {
      _startAutoHideTimer();
    }
  }

  Future<void> _playCurrentPage() async {
    final audioProvider = context.read<MushafAudioProvider>();
    final selectedVerseKey = _highlightedVerseKey;
    final isPlayingCurrentPage =
        audioProvider.isPlaying &&
        audioProvider.currentPageNumber == _pageNumber &&
        audioProvider.isContinuous;

    if (isPlayingCurrentPage &&
        (selectedVerseKey == null ||
            selectedVerseKey == audioProvider.currentVerseKey)) {
      await audioProvider.togglePlayPause();
      return;
    }

    if (selectedVerseKey == null &&
        audioProvider.currentVerseKey != null &&
        audioProvider.currentPageNumber == _pageNumber &&
        audioProvider.isContinuous) {
      await audioProvider.togglePlayPause();
      return;
    }

    final provider = context.read<MushafReadingProvider>();
    final profile = _getProfile();
    final activeMushafId = profile != null
        ? provider.effectiveMushafIdForProfile(profile)
        : provider.displayMushafId;
    _lastAudioPageNumber = _pageNumber;
    try {
      final pageData = await widget.foundationRepository.fetchPage(
        mushafId: activeMushafId,
        pageNumber: _pageNumber,
        isDark: Theme.of(context).brightness == Brightness.dark,
      );
      if (pageData.verses.isNotEmpty) {
        if (mounted && _highlightedVerseKey != null) {
          setState(() => _highlightedVerseKey = null);
        }
        if (selectedVerseKey != null) {
          await audioProvider.playVerse(
            mushafId: activeMushafId,
            pageNumber: _pageNumber,
            verseKey: selectedVerseKey,
            pageVerses: pageData.verses,
          );
        } else {
          await audioProvider.playPage(
            mushafId: activeMushafId,
            pageNumber: _pageNumber,
            verses: pageData.verses,
            startVerseIndex: 0,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load page audio: $e')),
        );
      }
    }
  }

  void _beginVersePress(
    MushafProfile profile,
    String verseKey,
    int pageNumber,
  ) {
    _highlightTimer?.cancel();
    setState(() => _highlightedVerseKey = verseKey);
  }

  Future<void> _showVerseDetailSheet(
    MushafProfile profile,
    String verseKey,
    int pageNumber,
  ) async {
    if (_isVerseSheetOpen) return;
    final parts = verseKey.split(':');
    if (parts.length != 2) return;
    _isVerseSheetOpen = true;
    try {
      final surahId = parts[0];
      final verseId = parts[1];
      final verse = widget.quranRepository.getVerse(surahId, verseId);

      final settings = context.read<SettingsProvider>();
      final transManager = context.read<TranslationManagerProvider>();
      final thaiTextProtection = context.read<ThaiTextProtectionProvider>();

      if (!transManager.isTranslationLoaded(settings.primaryTranslationId)) {
        await transManager.loadTranslationIntoCache(
          settings.primaryTranslationId,
        );
      }
      if (!mounted) return;

      String resolved = resolveVerseTranslationText(
        context: context,
        verseKey: verseKey,
        verse: verse,
        settings: settings,
        transManager: transManager,
        repository: widget.quranRepository,
      );

      if (resolved.isEmpty) {
        if (verse != null) {
          resolved = verse.thaiV3.isNotEmpty
              ? verse.thaiV3
              : (verse.english.isNotEmpty
                    ? verse.english
                    : 'Translation not found.');
        } else {
          resolved = 'Translation not found.';
        }
      }

      final effectiveTransLang = resolveEffectiveTranslationLanguage(
        context,
        settings: settings,
        translationId: settings.primaryTranslationId,
      );
      final isThai = effectiveTransLang == 'th';
      final translation = isThai
          ? thaiTextProtection.protect(resolved)
          : resolved;
      final readingProv = context.read<MushafReadingProvider>();
      final activeMushafId = readingProv.effectiveMushafIdForProfile(profile);
      final isBookmarked = readingProv.isVerseBookmarked(
        activeMushafId,
        pageNumber,
        verseKey,
      );

      final arabicText = verse?.arabic.isNotEmpty == true ? verse!.arabic : '';
      final shortTafsir = switch (effectiveTransLang) {
        'ms' =>
          (verse?.shortTafsirId?.trim().isNotEmpty == true)
              ? verse?.shortTafsirId
              : (verse?.shortTafsirEn ?? verse?.shortTafsir),
        'en' =>
          (verse?.shortTafsirEn?.trim().isNotEmpty == true)
              ? verse?.shortTafsirEn
              : verse?.shortTafsir,
        _ => verse?.shortTafsir,
      };

      _highlightTimer?.cancel();
      setState(() {
        _highlightedVerseKey = verseKey;
      });

      if (!mounted) return;

      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) {
          return _MushafVerseDetailSheet(
            verseKey: verseKey,
            surahId: surahId,
            verseId: verseId,
            pageNumber: pageNumber,
            arabicText: arabicText,
            translationText: translation,
            shortTafsir: shortTafsir,
            isBookmarked: isBookmarked,
            quranRepository: widget.quranRepository,
            foundationRepository: widget.foundationRepository,
            onToggleBookmark: () async {
              await _toggleVerseBookmark(profile, verseKey);
            },
            onPlayAudio: () {
              _toggleSingleVerseAudioInModal(verseKey);
            },
            onOpenTadabbur: () {
              Navigator.pop(sheetContext);
              _openTadabburModalForVerse(surahId, verseId);
            },
            onOpenMeaning: () {
              Navigator.pop(sheetContext);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ReadingScreen(
                    repository: widget.quranRepository,
                    foundationRepository: widget.foundationRepository,
                    initialSurah: surahId,
                    initialVerseId: verseId,
                    saveToFreeReadOnly: true,
                  ),
                ),
              );
            },
          );
        },
      );

      if (mounted) {
        final audioProvider = context.read<MushafAudioProvider>();
        if (!audioProvider.isContinuous &&
            audioProvider.currentVerseKey == verseKey) {
          unawaited(audioProvider.stop());
        }
        setState(() {
          if (_highlightedVerseKey == verseKey) {
            _highlightedVerseKey = null;
          }
        });
      }
    } finally {
      _isVerseSheetOpen = false;
    }
  }

  Future<void> _toggleSingleVerseAudioInModal(String verseKey) async {
    final audioProvider = context.read<MushafAudioProvider>();
    final isModalSingleActive =
        !audioProvider.isContinuous &&
        audioProvider.currentVerseKey == verseKey;
    if (isModalSingleActive) {
      await audioProvider.togglePlayPause();
      return;
    }
    await audioProvider.playSingleIndependentVerse(verseKey);
  }

  Future<void> _toggleVerseBookmark(
    MushafProfile profile,
    String verseKey,
  ) async {
    final provider = context.read<MushafReadingProvider>();
    final activeMushafId = provider.effectiveMushafIdForProfile(profile);
    final isBookmarked = provider.isVerseBookmarked(
      activeMushafId,
      _pageNumber,
      verseKey,
    );
    if (!isBookmarked) {
      final ok = await GuestBookmarkWarningDialog.checkAndPrompt(context);
      if (!ok || !mounted) return;
    }

    await provider.toggleVerseBookmark(
      mushafId: activeMushafId,
      pageNumber: _pageNumber,
      verseKey: verseKey,
    );
  }

  Future<void> _playVerseOnCurrentPage(String verseKey) async {
    final audioProvider = context.read<MushafAudioProvider>();
    final provider = context.read<MushafReadingProvider>();
    final profile = _getProfile();
    final activeMushafId = profile != null
        ? provider.effectiveMushafIdForProfile(profile)
        : provider.displayMushafId;
    if (audioProvider.isPlaying && audioProvider.currentVerseKey == verseKey) {
      await audioProvider.togglePlayPause();
      return;
    }

    final pageData = await widget.foundationRepository.fetchPage(
      mushafId: activeMushafId,
      pageNumber: _pageNumber,
      isDark: Theme.of(context).brightness == Brightness.dark,
    );
    await audioProvider.playVerse(
      mushafId: activeMushafId,
      pageNumber: _pageNumber,
      verseKey: verseKey,
      pageVerses: pageData.verses,
    );
  }

  Future<void> _openTadabburModalForVerse(
    String surahId,
    String verseId,
  ) async {
    final supabaseProv = Provider.of<SupabaseProvider>(context, listen: false);
    if (!supabaseProv.isLoggedIn) {
      AuthRequiredDialog.show(
        context,
        featureName: 'บันทึกตะดับบุร (Tadabbur Notes)',
        reason:
            'การบันทึกข้อคิดตะดับบุรจำเป็นต้องเข้าสู่ระบบ เพื่อจัดเก็บข้อมูลอย่างถาวรและซิงค์ข้ามอุปกรณ์',
      );
      return;
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: TadabburPanel(
            surahId: surahId,
            verseId: verseId,
            onClose: () => Navigator.pop(ctx),
          ),
        );
      },
    );
  }

  Future<void> _askToAddNote(String surahId, String verseId) async {
    final addNote = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colors = context.read<SettingsProvider>().getAppColors();
        return AlertDialog(
          title: Text(
            context.tr('add_note_title'),
            style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
          ),
          content: Text(
            context.tr('favorite_add_note_prompt'),
            style: GoogleFonts.notoSansThai(color: colors.foreground),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                context.tr('later'),
                style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                context.tr('add_note'),
                style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );

    if (addNote == true && mounted) {
      await _openTadabburModalForVerse(surahId, verseId);
    }
  }

  Future<void> _toggleCurrentVerseFavorite({bool askForNote = false}) async {
    final verseKey = _highlightedVerseKey;
    await _toggleVerseFavorite(verseKey, askForNote: askForNote);
  }

  Future<void> _toggleVerseFavorite(
    String? verseKey, {
    bool askForNote = false,
  }) async {
    final supabaseProv = Provider.of<SupabaseProvider>(context, listen: false);
    if (!supabaseProv.isLoggedIn) {
      AuthRequiredDialog.show(
        context,
        featureName: 'บันทึกอายะฮ์ที่ชอบ (Favorite Verse)',
        reason:
            'การบันทึกอายะฮ์ที่ชอบและข้อคิดจำเป็นต้องเข้าสู่ระบบ เพื่อซิงค์ข้อมูลกับบัญชีของคุณ',
      );
      return;
    }

    final parts = verseKey?.split(':') ?? const <String>[];
    if (parts.length != 2) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.tr('tap_ayah_first'))));
      return;
    }

    final notes = context.read<NotesProvider>();
    final existing = notes.getNoteObjectForVerse(parts[0], parts[1]);
    final hasNoteText = existing?.noteText.trim().isNotEmpty ?? false;
    if (existing == null) {
      await notes.saveNote(surahId: parts[0], verseId: parts[1], noteText: '');
      if (!mounted) return;
      if (askForNote) {
        await _askToAddNote(parts[0], parts[1]);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(context.tr('verse_saved_favorite'))),
          );
      }
      return;
    }

    if (!hasNoteText) {
      await notes.deleteNote(parts[0], parts[1]);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.tr('removed_from_favorites'))),
        );
      return;
    }

    final remove = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colors = context.read<SettingsProvider>().getAppColors();
        return AlertDialog(
          title: Text(
            context.tr('remove_favorite_title'),
            style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
          ),
          content: Text(
            context.tr('remove_favorite_with_note'),
            style: GoogleFonts.notoSansThai(color: colors.foreground),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                context.tr('cancel'),
                style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                context.tr('remove'),
                style: GoogleFonts.notoSansThai(
                  fontWeight: FontWeight.w700,
                  color: Colors.red.shade500,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (remove == true) {
      await notes.deleteNote(parts[0], parts[1]);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.tr('removed_from_favorites'))),
        );
    }
  }

  Future<void> _showReaderSettings(MushafProfile profile) async {
    _dismissTranslation();
    _cancelAutoHideTimer();
    final provider = context.read<MushafReadingProvider>();
    final action = await showModalBottomSheet<_MushafSettingsAction>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final currentlyLandscape =
            MediaQuery.orientationOf(context) == Orientation.landscape;
        return _MushafReaderSettingsSheet(
          displayMushafId: provider.effectiveMushafIdForProfile(profile),
          currentPage: _pageNumber,
          profileName: profile.name,
          isLandscape: currentlyLandscape,
          onToggleLandscape: (val) => _setLandscapeMode(val),
          quranRepository: widget.quranRepository,
          foundationRepository: widget.foundationRepository,
          onDisplayMushafChanged: (mushafId) => _switchMushaf(mushafId),
          onSeeAllProfiles: () {
            Navigator.pop(sheetContext, _MushafSettingsAction.seeAllProfiles);
          },
        );
      },
    );
    if (!mounted) return;
    if (_isMenuVisible) {
      _startAutoHideTimer();
    }
    if (action == _MushafSettingsAction.seeAllProfiles) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _showSurahSelector(
    BuildContext context,
    QuranRepository quranRepository,
  ) async {
    _dismissTranslation();
    _cancelAutoHideTimer();
    final provider = context.read<MushafReadingProvider>();
    final profile = _getProfile();
    final activeMushafId = profile != null
        ? provider.effectiveMushafIdForProfile(profile)
        : provider.displayMushafId;
    final result = await showModalBottomSheet<MushafNavigationResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = context.read<SettingsProvider>().getAppColors();
        return _MushafNavigatorSheet(
          colors: colors,
          quranRepository: quranRepository,
          currentPage: _pageNumber,
          mushafId: activeMushafId,
        );
      },
    );
    if (mounted && _isMenuVisible) {
      _startAutoHideTimer();
    }
    if (result != null) {
      await _jumpToPageTarget(
        result.pageNumber,
        targetVerseKey: result.highlightVerseKey,
      );
    }
  }

  Future<void> _jumpToPageTarget(
    int targetPage, {
    String? targetVerseKey,
  }) async {
    final provider = context.read<MushafReadingProvider>();
    final currentProfile = _getProfile();
    if (currentProfile == null) return;

    final activeMushafId = provider.effectiveMushafIdForProfile(currentProfile);
    final safePage = _clampInt(
      targetPage,
      1,
      getPagesCountForMushaf(activeMushafId),
    );
    final freeProfile = await provider.openFreeRead(activeMushafId);
    if (visibleMushafTypeIds.contains(activeMushafId)) {
      _activeSurahContext = getPrimarySurahOnMedinaPage(
        safePage,
        preferredSurahId: _activeSurahContext,
        mushafId: activeMushafId,
      );
    }

    await provider.updateDisplayProgress(
      profileId: freeProfile.id,
      displayPageNumber: safePage,
      displayMushafId: activeMushafId,
      surahId: _activeSurahContext,
    );
    await provider.setActiveProfile(freeProfile.id);

    if (!mounted) return;

    final index = safePage - freeProfile.startPage;
    final audioProvider = context.read<MushafAudioProvider>();
    if (audioProvider.playbackMode == PlaybackMode.repeatRange &&
        !audioProvider.isPageInPlaybackRange(
          safePage,
          mushafId: activeMushafId,
        )) {
      unawaited(audioProvider.cancelRangeLoopToDefault());
    }
    final previousPage = _pageNumber;
    setState(() {
      _activeProfileId = freeProfile.id;
      _pageNumber = safePage;
      _highlightedVerseKey = targetVerseKey;
    });
    if (_pageController.hasClients) {
      if (targetVerseKey != null && safePage != previousPage) {
        _preserveHighlightForPage = safePage;
      }
      _pageController.jumpToPage(index);
    }
  }

  Future<bool> _confirmExitReader(BuildContext context) async {
    final isThai = context.read<SettingsProvider>().languageCode == 'th';
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final theme = Theme.of(dialogCtx);
        final colorScheme = theme.colorScheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radius),
          ),
          title: Row(
            children: [
              Icon(
                Icons.exit_to_app_rounded,
                size: 22,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isThai ? 'ต้องการออกจากหน้าอ่าน?' : 'Exit Reading Mode?',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            isThai
                ? 'ตำแหน่งการอ่านของคุณถูกบันทึกเรียบร้อยแล้ว ต้องการกลับไปหน้าก่อนหน้าหรือไม่?'
                : 'Your reading position is saved. Do you want to return to the previous screen?',
            style: GoogleFonts.notoSansThai(
              fontSize: 14,
              color: colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          actions: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: Text(
                isThai ? 'อ่านต่อ' : 'Continue Reading',
                style: GoogleFonts.notoSansThai(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: Text(
                isThai ? 'ออกจากหน้าอ่าน' : 'Exit',
                style: GoogleFonts.notoSansThai(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  Future<void> _handleBackAndExit() async {
    final shouldExit = await _confirmExitReader(context);
    if (shouldExit && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context);
    final colors = settings.getAppColors();
    final provider = Provider.of<MushafReadingProvider>(context);
    final profile = _getProfile();
    final audioProvider = context.watch<MushafAudioProvider>();
    final canvasColor = _mushafCanvasColor(context);
    final statusBarStyle = AppTheme.statusBarOverlayStyle(
      isDark: ThemeData.estimateBrightnessForColor(canvasColor) ==
          Brightness.dark,
    );

    if (profile == null) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: statusBarStyle,
        child: Scaffold(
          backgroundColor: colors.background,
          body: const Center(child: Text('Mushaf profile not found.')),
        ),
      );
    }

    final audioPage = audioProvider.currentPageNumber;
    if (audioPage != null && audioPage != _lastAudioPageNumber) {
      _lastAudioPageNumber = audioPage;
      if (audioProvider.hasActivePlayback) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pageNumber != audioPage) {
            _goToPage(audioPage, isAudioDriven: true);
          }
        });
      }
    }

    final activeHighlightKey =
        _highlightedVerseKey ??
        ((audioProvider.isPlaying ||
                (audioProvider.isLoading && audioProvider.isContinuous))
            ? audioProvider.currentVerseKey
            : null);
    final hasDifferentSoftSelection =
        _highlightedVerseKey != null &&
        _highlightedVerseKey != audioProvider.currentVerseKey;
    final dockPlayerAtTop =
        !_isTranslationView &&
        audioProvider.shouldDockPlayerAtTopOnPage(_pageNumber);

    final displayMushafId = provider.effectiveMushafIdForProfile(profile);
    final type = mushafTypeById(displayMushafId);
    final displayRange = _displayRangeFor(provider, profile);
    final pageCount = displayRange.targetPage - displayRange.startPage + 1;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final favoriteVerseKey = _highlightedVerseKey;
    final favoriteParts = favoriteVerseKey?.split(':') ?? const <String>[];
    final verseFavorited =
        favoriteParts.length == 2 &&
        context.watch<NotesProvider>().getNoteObjectForVerse(
              favoriteParts[0],
              favoriteParts[1],
            ) !=
            null;

    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    // Landscape gives the page more vertical room: the top page indicator is
    // hidden and the reading area starts much closer to the top edge.
    final topMenuInset = _isMenuVisible ? 56.0 : (isLandscape ? 8.0 : 36.0);
    final bottomMenuInset = _isMenuVisible ? 64.0 : 8.0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: statusBarStyle,
      child: PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackAndExit();
        }
      },
      child: Scaffold(
        backgroundColor: canvasColor,
        body: Listener(
          onPointerDown: (event) {
            final hadMulti = _activePointers.length >= 2;
            _activePointers.add(event.pointer);
            if (!hadMulti && _activePointers.length >= 2 && mounted) {
              setState(() {});
            }
            if (_isMenuVisible) {
              _startAutoHideTimer();
            }
          },
          onPointerUp: (event) {
            final hadMulti = _activePointers.length >= 2;
            _activePointers.remove(event.pointer);
            if (hadMulti && _activePointers.length < 2 && mounted) {
              setState(() {});
            }
          },
          onPointerCancel: (event) {
            final hadMulti = _activePointers.length >= 2;
            _activePointers.remove(event.pointer);
            if (hadMulti && _activePointers.length < 2 && mounted) {
              setState(() {});
            }
          },
          child: Stack(
            children: [
              // 1. Full Screen Reading Area
              Positioned.fill(
                child: SafeArea(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: AnimatedPadding(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeInOut,
                          padding: EdgeInsets.only(
                            top: topMenuInset,
                            bottom: bottomMenuInset,
                          ),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onDoubleTap: _isPageZoomed ? _resetZoom : null,
                            onTap: () {
                              setState(() {
                                _isMenuVisible = !_isMenuVisible;
                                if (_isMenuVisible) {
                                  _startAutoHideTimer();
                                } else {
                                  _cancelAutoHideTimer();
                                }
                              });
                            },
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: Directionality(
                                    textDirection: TextDirection.rtl,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.translucent,
                                      onVerticalDragEnd:
                                          (_isPageZoomed ||
                                                  _activePointers.length >= 2)
                                          ? null
                                          : (details) {
                                              final velocity =
                                                  details.primaryVelocity;
                                              if (velocity != null &&
                                                  velocity.abs() > 100) {
                                                setState(() {
                                                  _isMenuVisible =
                                                      !_isMenuVisible;
                                                  if (_isMenuVisible) {
                                                    _startAutoHideTimer();
                                                  } else {
                                                    _cancelAutoHideTimer();
                                                  }
                                                });
                                              }
                                            },
                                      child: InteractiveViewer(
                                        transformationController:
                                            _zoomController,
                                        minScale: 1.0,
                                        maxScale: 3.0,
                                        scaleEnabled: !_isTranslationView,
                                        panEnabled:
                                            _isPageZoomed ||
                                            _activePointers.length >= 2,
                                        onInteractionUpdate: (_) =>
                                            _syncZoomState(),
                                        onInteractionEnd: (_) =>
                                            _syncZoomState(snapIfNearOne: true),
                                        child: PageView.builder(
                                          controller: _pageController,
                                          allowImplicitScrolling: false,
                                          physics:
                                              (_isPageZoomed ||
                                                      _activePointers.length >=
                                                          2)
                                              ? const NeverScrollableScrollPhysics()
                                              : const BouncingScrollPhysics(
                                                  parent:
                                                      AlwaysScrollableScrollPhysics(),
                                                ),
                                          itemCount: pageCount,
                                        onPageChanged: (index) =>
                                            _handlePageChanged(
                                              profile,
                                              _indexToPage(
                                                displayRange.startPage,
                                                displayRange.targetPage,
                                                index,
                                              ),
                                            ),
                                        itemBuilder: (context, index) {
                                          final page = _indexToPage(
                                            displayRange.startPage,
                                            displayRange.targetPage,
                                            index,
                                          );
                                          final renderPage = _clampInt(
                                            page,
                                            1,
                                            type.pageCount,
                                          );
                                          if (_isTranslationView) {
                                            return _PageTranslationListView(
                                              pageNumber: renderPage,
                                              mushafId: displayMushafId,
                                              foundationRepository:
                                                  widget.foundationRepository,
                                              quranRepository:
                                                  widget.quranRepository,
                                              settings: settings,
                                              highlightedVerseKey:
                                                  activeHighlightKey,
                                              onVerseTap: _handleSoftSelectVerse,
                                              onVerseLongPress: (verseKey) {
                                                HapticFeedback.lightImpact();
                                                _showVerseDetailSheet(
                                                  profile,
                                                  verseKey,
                                                  page,
                                                );
                                              },
                                              onPlayVerse:
                                                  _playVerseOnCurrentPage,
                                              onBookmarkVerse: (verseKey) =>
                                                  _toggleVerseBookmark(
                                                    profile,
                                                    verseKey,
                                                  ),
                                              onFavoriteVerse: (verseKey) =>
                                                  _toggleVerseFavorite(
                                                    verseKey,
                                                    askForNote: true,
                                                  ),
                                            );
                                          }
                                          if (displayMushafId ==
                                              qcfPackageMushafId) {
                                            return _QcfPackagePageView(
                                              colors: colors,
                                              pageNumber: renderPage,
                                              highlightedVerseKey:
                                                  activeHighlightKey,
                                              onVerseTap: (surah, verse) =>
                                                  _handleSoftSelectVerse(
                                                    '$surah:$verse',
                                                  ),
                                              onVerseLongPressStart:
                                                  (surah, verse) =>
                                                      _beginVersePress(
                                                        profile,
                                                        '$surah:$verse',
                                                        page,
                                                      ),
                                              onVerseLongPress:
                                                  (surah, verse) {
                                                    HapticFeedback.lightImpact();
                                                    _showVerseDetailSheet(
                                                      profile,
                                                      '$surah:$verse',
                                                      page,
                                                    );
                                                  },
                                            );
                                          }
                                          return _MushafRemotePageView(
                                            key: ValueKey(
                                              'remote_page_${displayMushafId}_${renderPage}_${isDark}_${provider.v4TajweedEnabled}',
                                            ),
                                            colors: colors,
                                            pageNumber: renderPage,
                                            mushafId: displayMushafId,
                                            isDark: isDark,
                                            v4Tajweed: provider.v4TajweedEnabled,
                                            repository:
                                                widget.foundationRepository,
                                            highlightedVerseKey:
                                                activeHighlightKey,
                                            highlightedVerseKeys: widget.initialHighlightVerseKeys,
                                            onVerseTap: _handleSoftSelectVerse,
                                            onVerseLongPressStart: (verseKey) =>
                                                _beginVersePress(
                                                  profile,
                                                  verseKey,
                                                  page,
                                                ),
                                            onVerseLongPress: (verseKey) {
                                              HapticFeedback.lightImpact();
                                              _showVerseDetailSheet(
                                                profile,
                                                verseKey,
                                                page,
                                              );
                                            },
                                            onFallbackTo1405: () =>
                                                _switchMushaf(2),
                                          );
                                        },
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (audioProvider.currentVerseKey != null &&
                                    audioProvider.isContinuous)
                                  Positioned.fill(
                                    child: AnimatedAlign(
                                      alignment: dockPlayerAtTop
                                          ? Alignment.topCenter
                                          : Alignment.bottomCenter,
                                      duration: const Duration(
                                        milliseconds: 280,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(
                                          14,
                                          dockPlayerAtTop &&
                                                  isLandscape &&
                                                  !_isMenuVisible
                                              ? 28
                                              : 8,
                                          14,
                                          12,
                                        ),
                                        child: _FloatingAudioControlBar(
                                          colors: colors,
                                          audioProvider: audioProvider,
                                          quranRepository:
                                              widget.quranRepository,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (!isLandscape &&
                          !_isMenuVisible &&
                          audioProvider.currentVerseKey == null)
                        Positioned(
                          top: 4,
                          left: 16,
                          right: 16,
                          child: _BookPageIndicator(
                            colors: colors,
                            pageNumber: _pageNumber,
                            mushafId: displayMushafId,
                            quranRepository: widget.quranRepository,
                            onBack: _handleBackAndExit,
                          ),
                        ),
                      if (!_isMenuVisible &&
                          (isLandscape || audioProvider.currentVerseKey != null))
                        Positioned(
                          top: 4,
                          left: 12,
                          child: InkWell(
                            onTap: _handleBackAndExit,
                            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                              child: Icon(
                                Icons.arrow_back_ios_new_rounded,
                                size: 14,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // 2. Animated Top Bar Custom Container
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !_isMenuVisible,
                  child: AnimatedSlide(
                    offset: _isMenuVisible ? Offset.zero : const Offset(0, -1),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    child: Container(
                      decoration: BoxDecoration(
                        color: _mushafPageColor(context),
                        border: Border(
                          bottom: BorderSide(
                            color: Theme.of(
                              context,
                            ).colorScheme.outline.withValues(alpha: 0.15),
                            width: 1,
                          ),
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: _ReaderTopBar(
                          colors: colors,
                          profile: profile,
                          type: type,
                          pageNumber: _pageNumber,
                          onBack: _handleBackAndExit,
                          pageBookmarked: provider.isPageBookmarked(
                            displayMushafId,
                            _pageNumber,
                          ),
                          onSettings: () => _showReaderSettings(profile),
                          onBookmarkPage: () async {
                            final isBookmarked = provider.isPageBookmarked(
                              displayMushafId,
                              _pageNumber,
                            );
                            if (!isBookmarked) {
                              final ok =
                                  await GuestBookmarkWarningDialog.checkAndPrompt(
                                    context,
                                  );
                              if (!ok) return;
                            }
                            await provider.togglePageBookmark(
                              displayMushafId,
                              _pageNumber,
                            );
                          },
                          verseFavorited: verseFavorited,
                          onFavoriteVerse: () => _toggleCurrentVerseFavorite(),
                          quranRepository: widget.quranRepository,
                          canSelectSurah: profile.isFreeRead,
                          onTitleTap: () {
                            if (!profile.isFreeRead) {
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      context.tr('mushaf_goal_surah_locked'),
                                    ),
                                  ),
                                );
                              return;
                            }
                            _showSurahSelector(context, widget.quranRepository);
                          },
                          isAudioPlaying:
                              !hasDifferentSoftSelection &&
                              audioProvider.isPlaying &&
                              audioProvider.currentPageNumber == _pageNumber &&
                              audioProvider.isContinuous,
                          isAudioLoading:
                              !hasDifferentSoftSelection &&
                              audioProvider.isLoading &&
                              audioProvider.currentPageNumber == _pageNumber &&
                              audioProvider.isContinuous,
                          onPlay: _playCurrentPage,
                          isLandscape: isLandscape,
                          onToggleLandscape: () =>
                              _setLandscapeMode(!isLandscape),
                          showTranslationList: _isTranslationView,
                          onToggleTranslation: () {
                            _resetZoom();
                            setState(
                              () => _isTranslationView = !_isTranslationView,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // 3. Animated Bottom Bar Custom Container
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !_isMenuVisible,
                  child: AnimatedSlide(
                    offset: _isMenuVisible ? Offset.zero : const Offset(0, 1),
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    child: Container(
                      decoration: BoxDecoration(
                        color: _mushafPageColor(context),
                        border: Border(
                          top: BorderSide(
                            color: Theme.of(
                              context,
                            ).colorScheme.outline.withValues(alpha: 0.15),
                            width: 1,
                          ),
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: _ReaderBottomBar(
                          colors: colors,
                          onNext: _pageNumber < displayRange.targetPage
                              ? () => _goToPage(_pageNumber + 1)
                              : null,
                          onDone: () async {
                            if (visibleMushafTypeIds.contains(displayMushafId)) {
                              _activeSurahContext =
                                  getPrimarySurahOnMedinaPage(
                                    _pageNumber,
                                    preferredSurahId: _activeSurahContext,
                                    mushafId: displayMushafId,
                                  );
                            }
                            await provider.updateDisplayProgress(
                              profileId: profile.id,
                              displayPageNumber: _pageNumber,
                              displayMushafId: displayMushafId,
                              surahId: _activeSurahContext,
                            );
                            await provider.flushPendingRecentReadingSync();
                            await provider.flushPendingProfileSyncs();
                            if (context.mounted) {
                              Navigator.pop(context);
                            }
                          },
                          onPrevious: _pageNumber > displayRange.startPage
                              ? () => _goToPage(_pageNumber - 1)
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Small persistent "menu" handle when the chrome is hidden.
              // In landscape, dock it in the right side margin so it never covers the Mushaf text.
              if (isLandscape)
                Positioned(
                  right: 8,
                  top: 0,
                  bottom: 0,
                  child: SafeArea(
                    left: false,
                    child: Center(
                      child: AnimatedOpacity(
                        opacity: _isMenuVisible ? 0 : 1,
                        duration: const Duration(milliseconds: 220),
                        child: IgnorePointer(
                          ignoring: _isMenuVisible,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _isMenuVisible = true;
                                    _startAutoHideTimer();
                                  });
                                },
                                behavior: HitTestBehavior.opaque,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surface.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: colors.borderSoft),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.10),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.menu_rounded,
                                        size: 16,
                                        color: colors.primary,
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        context.tr('menu'),
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: colors.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              GestureDetector(
                                onTap: () => _setLandscapeMode(false),
                                behavior: HitTestBehavior.opaque,
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: colors.surface.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: colors.borderSoft),
                                  ),
                                  child: Icon(
                                    Icons.stay_current_portrait_rounded,
                                    size: 16,
                                    color: colors.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Center(
                      child: AnimatedOpacity(
                        opacity: _isMenuVisible ? 0 : 1,
                        duration: const Duration(milliseconds: 220),
                        child: IgnorePointer(
                          ignoring: _isMenuVisible,
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                _isMenuVisible = true;
                                _startAutoHideTimer();
                              });
                            },
                            behavior: HitTestBehavior.opaque,
                            child: Container(
                              margin: const EdgeInsets.only(top: 4),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surface.withValues(alpha: 0.94),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: colors.borderSoft),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.08),
                                    blurRadius: 6,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 15,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    context.tr('menu'),
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: colors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // Floating 1x zoom reset badge shown only while pinched-in
              if (_isPageZoomed && !_isTranslationView)
                Positioned(
                  right: 14,
                  bottom: _isMenuVisible ? 76 : 18,
                  child: SafeArea(
                    top: false,
                    child: Material(
                      color: colors.surface.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(18),
                      elevation: 2,
                      child: InkWell(
                        onTap: _resetZoom,
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: colors.borderSoft),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.zoom_out_map_rounded,
                                size: 15,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                settings.isThai ? 'รีเซ็ตซูม 1×' : 'Reset 1×',
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

int _clampInt(int value, int min, int max) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

Color _mushafPageColor(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return isDark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFDF9);
}

Color _mushafCanvasColor(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return isDark ? const Color(0xFF121212) : const Color(0xFFF7F4EC);
}

enum _MushafSettingsAction { seeAllProfiles }

class _MushafReaderSettingsSheet extends StatefulWidget {
  final int displayMushafId;
  final int currentPage;
  final String profileName;
  final bool isLandscape;
  final ValueChanged<bool> onToggleLandscape;
  final ValueChanged<int> onDisplayMushafChanged;
  final VoidCallback onSeeAllProfiles;
  final QuranRepository? quranRepository;
  final QuranFoundationRepository? foundationRepository;

  const _MushafReaderSettingsSheet({
    required this.displayMushafId,
    required this.currentPage,
    required this.profileName,
    required this.isLandscape,
    required this.onToggleLandscape,
    required this.onDisplayMushafChanged,
    required this.onSeeAllProfiles,
    this.quranRepository,
    this.foundationRepository,
  });

  @override
  State<_MushafReaderSettingsSheet> createState() =>
      _MushafReaderSettingsSheetState();
}

class _MushafReaderSettingsSheetState
    extends State<_MushafReaderSettingsSheet> {
  late int _mushafId;
  late bool _isLandscape;

  @override
  void initState() {
    super.initState();
    _mushafId = widget.displayMushafId;
    _isLandscape = widget.isLandscape;
    final repo = widget.foundationRepository;
    if (repo != null) {
      unawaited(MushafOfflineDownloadManager.instance.refreshCounts(repo));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context);
    final readingProvider = context.watch<MushafReadingProvider>();
    final colors = settings.getAppColors();
    final isThai = settings.isThai;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          MediaQuery.of(context).viewInsets.bottom + 28,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                context.tr('mushaf_settings'),
                style: GoogleFonts.notoSansThai(
                  color: colors.textStrong,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Current Profile Card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppTheme.radius),
              border: Border.all(color: colors.primary.withValues(alpha: 0.15)),
            ),
            child: Row(
              children: [
                Icon(Icons.person_outline, color: colors.primary, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.tr('current_profile'),
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: colors.primary,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: widget.onSeeAllProfiles,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 0,
                              ),
                              minimumSize: const Size(0, 28),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              context.tr('see_all'),
                              style: GoogleFonts.notoSansThai(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.profileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colors.textStrong,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Clean compact toggles: Dark Mode + Landscape Mode
          Container(
            decoration: BoxDecoration(
              color: colors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radius),
              border: Border.all(color: colors.borderSoft),
            ),
            child: Column(
              children: [
                SwitchListTile(
                  dense: true,
                  activeTrackColor: colors.primary,
                  secondary: Icon(
                    settings.isDarkMode ? Icons.dark_mode : Icons.light_mode,
                    color: colors.primary,
                    size: 20,
                  ),
                  title: Text(
                    context.tr('dark_mode'),
                    style: GoogleFonts.notoSansThai(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                      color: colors.textStrong,
                    ),
                  ),
                  value: settings.isDarkMode,
                  onChanged: (val) => settings.toggleDarkMode(val),
                ),
                Divider(height: 1, color: colors.borderSoft),
                SwitchListTile(
                  dense: true,
                  activeTrackColor: colors.primary,
                  secondary: Icon(
                    _isLandscape
                        ? Icons.stay_current_landscape_rounded
                        : Icons.screen_rotation_rounded,
                    color: colors.primary,
                    size: 20,
                  ),
                  title: Text(
                    isThai ? 'อ่านแนวนอน (ขยายใหญ่)' : 'Landscape View (Larger)',
                    style: GoogleFonts.notoSansThai(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                      color: colors.textStrong,
                    ),
                  ),
                  value: _isLandscape,
                  onChanged: (val) {
                    setState(() => _isLandscape = val);
                    Navigator.pop(context);
                    widget.onToggleLandscape(val);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Reciter Quick Selector
          const ReciterSelectorTile(),
          const SizedBox(height: 12),

          // Display Mushaf Selection Label
          Text(
            context.tr('mushaf_font_layout'),
            style: GoogleFonts.notoSansThai(
              color: colors.textStrong,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),

          MushafEditionPickerContent(
            colors: colors,
            selectedMushafId: _mushafId,
            v4TajweedEnabled: readingProvider.v4TajweedEnabled,
            foundationRepository: widget.foundationRepository,
            onMushafChanged: (newId) {
              if (newId == _mushafId) return;
              setState(() => _mushafId = newId);
              widget.onDisplayMushafChanged(newId);
            },
            onV4TajweedChanged: (val) =>
                readingProvider.setV4TajweedEnabled(val),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    repository: widget.quranRepository,
                  ),
                ),
              );
            },
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              side: BorderSide(color: colors.borderSoft),
            ),
            icon: Icon(Icons.settings_outlined, size: 20, color: colors.textStrong),
            label: Text(
              settings.languageCode == 'th' ? 'การตั้งค่าทั้งหมด' : 'All Settings',
              style: GoogleFonts.notoSansThai(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: colors.textStrong,
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

String getSurahNameForPage(
  int pageNumber,
  QuranRepository quranRepository, {
  bool? isThai,
  int? mushafId,
}) {
  final surahId = getPrimarySurahOnMedinaPage(
    pageNumber,
    mushafId: mushafId,
  );
  return quranRepository.getSurahName(surahId.toString(), isThai: isThai);
}

class _ReaderTopBar extends StatelessWidget {
  final AppThemeColors colors;
  final MushafProfile profile;
  final MushafType type;
  final int pageNumber;
  final VoidCallback onBack;
  final bool pageBookmarked;
  final VoidCallback onSettings;
  final VoidCallback onBookmarkPage;
  final bool verseFavorited;
  final VoidCallback onFavoriteVerse;
  final QuranRepository quranRepository;
  final bool canSelectSurah;
  final VoidCallback onTitleTap;
  final bool isAudioPlaying;
  final bool isAudioLoading;
  final VoidCallback onPlay;
  final bool isLandscape;
  final VoidCallback onToggleLandscape;
  final bool showTranslationList;
  final VoidCallback onToggleTranslation;

  const _ReaderTopBar({
    required this.colors,
    required this.profile,
    required this.type,
    required this.pageNumber,
    required this.onBack,
    required this.pageBookmarked,
    required this.onSettings,
    required this.onBookmarkPage,
    required this.verseFavorited,
    required this.onFavoriteVerse,
    required this.quranRepository,
    required this.canSelectSurah,
    required this.onTitleTap,
    required this.isAudioPlaying,
    required this.isAudioLoading,
    required this.onPlay,
    required this.isLandscape,
    required this.onToggleLandscape,
    required this.showTranslationList,
    required this.onToggleTranslation,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final surahName = getSurahNameForPage(
      pageNumber,
      quranRepository,
      isThai: settings.isThai,
      mushafId: type.id,
    );
    final juz = getOfflineJuzForPage(pageNumber, mushafId: type.id);
    final hizb = getOfflineHizbForPage(pageNumber, mushafId: type.id);
    final hizbLabel = settings.languageCode == 'th'
        ? 'ฮิซบฺ'
        : 'Hizb';

    return AppBar(
      primary: false,
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      leadingWidth: 48,
      titleSpacing: 0,
      leading: IconButton(
        icon: Icon(Icons.arrow_back, color: colors.textStrong),
        onPressed: onBack,
      ),
      title: InkWell(
        onTap: onTitleTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    surahName,
                    style: GoogleFonts.notoSansThai(
                      color: colors.textStrong,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (canSelectSurah)
                    Icon(
                      Icons.arrow_drop_down,
                      color: colors.primary,
                      size: 18,
                    ),
                ],
              ),
              Text(
                '${context.tr('page')} $pageNumber • ${context.tr('juz')} $juz • $hizbLabel $hizb',
                style: GoogleFonts.notoSansThai(
                  color: colors.foreground.withValues(alpha: 0.7),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        IconButton(
          tooltip: pageBookmarked ? 'Remove page bookmark' : 'Bookmark page',
          onPressed: onBookmarkPage,
          icon: Icon(
            pageBookmarked
                ? Icons.bookmark_rounded
                : Icons.bookmark_border_rounded,
            color: pageBookmarked ? colors.primary : colors.foreground,
            size: 24,
          ),
        ),
        IconButton(
          tooltip: isAudioPlaying ? 'Pause recitation' : 'Play recitation',
          onPressed: onPlay,
          icon: isAudioLoading
              ? SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.primary,
                  ),
                )
              : Icon(
                  isAudioPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: colors.primary,
                ),
        ),
        if (showTranslationList)
          IconButton(
            tooltip: settings.languageCode == 'th'
                ? 'คำแปลทีละคำ (WBW)'
                : 'Word by Word',
            icon: Icon(
              Icons.translate_rounded,
              color: settings.showWordByWord
                  ? colors.primary
                  : colors.foreground,
            ),
            onPressed: () {
              settings.toggleShowWordByWord(!settings.showWordByWord);
            },
          ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: settings.isThai
              ? (isLandscape ? 'กลับเป็นแนวตั้ง' : 'หมุนเป็นแนวนอน (ขยายใหญ่)')
              : (isLandscape ? 'Portrait View' : 'Landscape View (Larger)'),
          icon: Icon(
            isLandscape
                ? Icons.stay_current_portrait_rounded
                : Icons.stay_current_landscape_rounded,
            color: isLandscape ? colors.primary : colors.foreground,
            size: 22,
          ),
          onPressed: onToggleLandscape,
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'Toggle Translation',
          icon: Icon(
            showTranslationList
                ? Icons.menu_book_rounded
                : Icons.view_list_rounded,
            color: showTranslationList ? colors.primary : colors.foreground,
          ),
          onPressed: onToggleTranslation,
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: context.tr('mushaf_settings'),
          icon: Icon(Icons.settings_rounded, color: colors.primary),
          onPressed: onSettings,
        ),
      ],
    );
  }
}

class _BookPageIndicator extends StatelessWidget {
  final AppThemeColors colors;
  final int pageNumber;
  final int? mushafId;
  final QuranRepository quranRepository;
  final VoidCallback? onBack;

  const _BookPageIndicator({
    required this.colors,
    required this.pageNumber,
    this.mushafId,
    required this.quranRepository,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isThai = context.watch<SettingsProvider>().isThai;
    final surahName = getSurahNameForPage(
      pageNumber,
      quranRepository,
      isThai: isThai,
      mushafId: mushafId,
    );
    return SizedBox(
      height: 28,
      child: Stack(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onBack != null) ...[
                  InkWell(
                    onTap: onBack,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 14,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    surahName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${context.tr('page')} $pageNumber',
              style: GoogleFonts.notoSansThai(
                color: colorScheme.onSurfaceVariant,
                fontSize: 12,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReaderBottomBar extends StatelessWidget {
  final AppThemeColors colors;
  final VoidCallback? onNext;
  final VoidCallback onDone;
  final VoidCallback? onPrevious;

  const _ReaderBottomBar({
    required this.colors,
    required this.onNext,
    required this.onDone,
    required this.onPrevious,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: SizedBox(
        height: 44,
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            Expanded(
              flex: 2,
              child: _SmallReaderButton(
                icon: Icons.keyboard_arrow_left_rounded,
                label: context.tr('next_ayah'),
                onPressed: onNext,
                backgroundColor: colorScheme.surfaceContainerLow,
                foregroundColor: colorScheme.primary,
                disabledBackgroundColor: colorScheme.surfaceContainerLow
                    .withValues(alpha: 0.5),
                disabledForegroundColor: colorScheme.onSurface.withValues(
                  alpha: 0.3,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: _SmallReaderButton(
                icon: Icons.check_rounded,
                label: context.tr('save_progress'),
                onPressed: onDone,
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _SmallReaderButton(
                icon: Icons.keyboard_arrow_right_rounded,
                label: context.tr('previous_ayah'),
                onPressed: onPrevious,
                iconOnRight: true,
                backgroundColor: colorScheme.surfaceContainerLow,
                foregroundColor: colorScheme.primary,
                disabledBackgroundColor: colorScheme.surfaceContainerLow
                    .withValues(alpha: 0.5),
                disabledForegroundColor: colorScheme.onSurface.withValues(
                  alpha: 0.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallReaderButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool iconOnRight;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? disabledBackgroundColor;
  final Color? disabledForegroundColor;

  const _SmallReaderButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.iconOnRight = false,
    required this.backgroundColor,
    required this.foregroundColor,
    this.disabledBackgroundColor,
    this.disabledForegroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final labelWidget = Flexible(
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: GoogleFonts.notoSansThai(
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final iconWidget = Icon(icon, size: 16);
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        disabledBackgroundColor: disabledBackgroundColor,
        disabledForegroundColor: disabledForegroundColor,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        minimumSize: const Size(0, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (!iconOnRight) ...[iconWidget, const SizedBox(width: 4)],
          labelWidget,
          if (iconOnRight) ...[const SizedBox(width: 4), iconWidget],
        ],
      ),
    );
  }
}

class _QcfPackagePageView extends StatelessWidget {
  final AppThemeColors colors;
  final int pageNumber;
  final String? highlightedVerseKey;
  final void Function(int surahNumber, int verseNumber)? onVerseTap;
  final void Function(int surahNumber, int verseNumber) onVerseLongPressStart;
  final void Function(int surahNumber, int verseNumber) onVerseLongPress;

  const _QcfPackagePageView({
    required this.colors,
    required this.pageNumber,
    required this.highlightedVerseKey,
    this.onVerseTap,
    required this.onVerseLongPressStart,
    required this.onVerseLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = Theme.of(context).colorScheme.onSurface;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEvenPage = pageNumber % 2 == 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final horizontalPadding = 8.0;
        final topPadding = 28.0;
        final bottomPadding = 44.0;

        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        // Landscape uses a centered 80% page width. QcfPage keeps its own
        // vertical scroll, so the page still gets the larger type without
        // shrinking to fit the short height.
        final responsiveMaxWidth = isLandscape
            ? (constraints.maxWidth * 0.8).clamp(280.0, constraints.maxWidth)
            : constraints.maxWidth;
        final effectiveWidth = responsiveMaxWidth;

        final paddedWidth = (effectiveWidth - (horizontalPadding * 2))
            .clamp(100.0, double.infinity);
        final paddedHeight =
            (constraints.maxHeight - (topPadding + bottomPadding)).clamp(
              100.0,
              double.infinity,
            );

        final landscapeScale = isLandscape
            ? (paddedWidth / 390).clamp(1.0, 2.0)
            : 1.0;
        final qcfFontSize = (paddedWidth / 20.2).clamp(
          16.0,
          isLandscape ? 42.0 : 21.0,
        );
        final qcfScale = (0.93 * landscapeScale).clamp(0.93, 1.9);
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: responsiveMaxWidth),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              decoration: BoxDecoration(
                color: _mushafPageColor(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? const Color(0xFF2E2E2E) : const Color(0xFFE8DFC8),
                  width: 1,
                ),
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: isEvenPage ? null : 0,
                    right: isEvenPage ? 0 : null,
                    width: 6,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: isEvenPage ? Alignment.centerRight : Alignment.centerLeft,
                          end: isEvenPage ? Alignment.centerLeft : Alignment.centerRight,
                          colors: [
                            (isDark ? Colors.black : const Color(0xFF8A6530)).withValues(alpha: isDark ? 0.3 : 0.08),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      topPadding,
                      horizontalPadding,
                      bottomPadding,
                    ),
                    child: MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(size: Size(paddedWidth, paddedHeight)),
                      child: QcfPage(
                        pageNumber: pageNumber,
                        fontSize: qcfFontSize,
                        sp: qcfScale,
                        h: 0.94,
                        theme: QcfThemeData(
                          pageBackgroundColor: _mushafPageColor(context),
                          verseTextColor: textColor,
                          verseNumberColor: colors.primary,
                          basmalaColor: textColor,
                          headerTextColor: textColor,
                          headerBackgroundColor: Colors.transparent,
                          customHeaderBuilder: (surahNumber) => QcfSurahHeader(
                            surahNumber: surahNumber,
                            colors: colors,
                            showBismillahText: false,
                          ),
                        ),
                        verseBackgroundColor: (surah, verse) {
                          return highlightedVerseKey == '$surah:$verse'
                              ? colors.primaryLight.withValues(alpha: 0.75)
                              : null;
                        },
                        onTap: onVerseTap,
                        onLongPressDown:
                            (surah, verse, LongPressStartDetails details) =>
                                onVerseLongPressStart(surah, verse),
                        onLongPress: onVerseLongPress,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MushafRemotePageView extends StatefulWidget {
  final AppThemeColors colors;
  final int pageNumber;
  final int mushafId;
  final bool isDark;
  final bool v4Tajweed;
  final QuranFoundationRepository repository;
  final String? highlightedVerseKey;
  final Set<String>? highlightedVerseKeys;
  final ValueChanged<String> onVerseTap;
  final ValueChanged<String> onVerseLongPressStart;
  final ValueChanged<String> onVerseLongPress;
  final VoidCallback? onFallbackTo1405;

  const _MushafRemotePageView({
    super.key,
    required this.colors,
    required this.pageNumber,
    required this.mushafId,
    required this.isDark,
    this.v4Tajweed = false,
    required this.repository,
    required this.highlightedVerseKey,
    this.highlightedVerseKeys,
    required this.onVerseTap,
    required this.onVerseLongPressStart,
    required this.onVerseLongPress,
    this.onFallbackTo1405,
  });

  @override
  State<_MushafRemotePageView> createState() => _MushafRemotePageViewState();
}

class _MushafRemotePageViewState extends State<_MushafRemotePageView> {
  late Future<MushafPage> _future;
  MushafPage? _cachedSync;

  @override
  void initState() {
    super.initState();
    _initFuture();
  }

  @override
  void didUpdateWidget(_MushafRemotePageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mushafId != widget.mushafId ||
        oldWidget.pageNumber != widget.pageNumber ||
        oldWidget.isDark != widget.isDark ||
        oldWidget.v4Tajweed != widget.v4Tajweed) {
      _initFuture();
    }
  }

  void _initFuture() {
    _cachedSync = widget.repository.getCachedPageSync(
      mushafId: widget.mushafId,
      pageNumber: widget.pageNumber,
      isDark: widget.isDark,
      v4Tajweed: widget.v4Tajweed,
    );
    debugPrint('[Mushaf] page=${widget.pageNumber} mushaf=${widget.mushafId} dark=${widget.isDark} v4Tajweed=${widget.v4Tajweed} cachedSync=${_cachedSync != null}');
    if (_cachedSync != null) {
      widget.repository.prefetchAdjacent(
        mushafId: widget.mushafId,
        pageNumber: widget.pageNumber,
        isDark: widget.isDark,
        v4Tajweed: widget.v4Tajweed,
      );
      _future = Future.value(_cachedSync!);
    } else {
      _future = widget.repository
          .fetchPage(
            mushafId: widget.mushafId,
            pageNumber: widget.pageNumber,
            isDark: widget.isDark,
            v4Tajweed: widget.v4Tajweed,
          )
          .timeout(
            const Duration(seconds: 22),
            onTimeout: () {
              final stage = widget.repository.lastFetchStage(
                widget.mushafId,
                widget.pageNumber,
                isDark: widget.isDark,
                v4Tajweed: widget.v4Tajweed,
              );
              throw QuranFoundationException(
                'หมดเวลาในการโหลดหน้านี้ (กรุณาตรวจสอบอินเทอร์เน็ต หรือสลับเป็นมุศหัฟ 1405H)'
                '${stage != null ? '\n[$stage]' : ''}',
              );
            },
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cached = _cachedSync;
    if (cached != null && cached.lines.isNotEmpty) {
      return MushafPageView(
        colors: widget.colors,
        page: cached,
        fontFamily: widget.repository.getFontFamily(
          widget.mushafId,
          widget.pageNumber,
          isDark: widget.isDark,
          v4Tajweed: widget.v4Tajweed,
        ),
        mushafId: widget.mushafId,
        highlightedVerseKey: widget.highlightedVerseKey,
        highlightedVerseKeys: widget.highlightedVerseKeys,
        onVerseTap: widget.onVerseTap,
        onVerseLongPressStart: widget.onVerseLongPressStart,
        onVerseLongPress: widget.onVerseLongPress,
      );
    }
    return FutureBuilder<MushafPage>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: _mushafPageColor(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: widget.isDark
                      ? const Color(0xFF2E2E2E)
                      : const Color(0xFFE8DFC8),
                  width: 1,
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: widget.colors.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${context.tr('page')} ${widget.pageNumber}',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        color: widget.colors.textMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (snapshot.hasError) {
          return _MushafError(
            colors: widget.colors,
            message: snapshot.error.toString(),
            onRetry: () => setState(_initFuture),
            onFallbackTo1405: (widget.mushafId == 1 ||
                    widget.mushafId == 19 ||
                    widget.mushafId == 6)
                ? widget.onFallbackTo1405
                : null,
          );
        }
        final page = snapshot.data;
        if (page == null || page.lines.isEmpty) {
          return _MushafError(
            colors: widget.colors,
            message: 'No words found for this Mushaf page.',
            onRetry: () => setState(_initFuture),
            onFallbackTo1405: (widget.mushafId == 1 ||
                    widget.mushafId == 19 ||
                    widget.mushafId == 6)
                ? widget.onFallbackTo1405
                : null,
          );
        }
        return MushafPageView(
          colors: widget.colors,
          page: page,
          fontFamily: widget.repository.getFontFamily(
            widget.mushafId,
            widget.pageNumber,
            isDark: widget.isDark,
            v4Tajweed: widget.v4Tajweed,
          ),
          mushafId: widget.mushafId,
          highlightedVerseKey: widget.highlightedVerseKey,
          highlightedVerseKeys: widget.highlightedVerseKeys,
          onVerseTap: widget.onVerseTap,
          onVerseLongPressStart: widget.onVerseLongPressStart,
          onVerseLongPress: widget.onVerseLongPress,
        );
      },
    );
  }
}

class MushafPageView extends StatelessWidget {
  final AppThemeColors colors;
  final MushafPage page;
  final String fontFamily;
  final int mushafId;
  final String? highlightedVerseKey;
  final Set<String>? highlightedVerseKeys;
  final ValueChanged<String> onVerseTap;
  final ValueChanged<String> onVerseLongPressStart;
  final ValueChanged<String> onVerseLongPress;

  const MushafPageView({
    super.key,
    required this.colors,
    required this.page,
    required this.fontFamily,
    required this.mushafId,
    required this.highlightedVerseKey,
    this.highlightedVerseKeys,
    required this.onVerseTap,
    required this.onVerseLongPressStart,
    required this.onVerseLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final surahStartsByLine = _surahStartsByLine(page);
    final layout = MushafLayoutProfile.forMushaf(mushafId);
    final verseEndWords = _verseEndWords(page);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEvenPage = page.pageNumber % 2 == 0;

    final maxLineNumber = page.lines.isEmpty
        ? 0
        : page.lines
              .map((l) => l.first.lineNumber)
              .reduce((a, b) => a > b ? a : b);
    final int? bottomFrameSurah = (!isIndoPak15Layout(mushafId) &&
            mushafTypeById(mushafId).pageCount == 604 &&
            page.pageNumber >= 3 &&
            page.pageNumber <= 600 &&
            maxLineNumber == 14)
        ? () {
            final nextData = getMedinaMushafPageData(
              page.pageNumber + 1,
              mushafId: mushafId,
            );
            if (nextData.isEmpty) return null;
            final nextSurah = nextData.first['surah'];
            final nextStart = nextData.first['start'];
            if (nextSurah != null && nextStart == 1 && nextSurah != 9) {
              return nextSurah;
            }
            return null;
          }()
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final content = SizedBox(
          width: layout.pageWidth,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final line in page.lines) ...[
                for (final surahId
                    in surahStartsByLine[line.first.lineNumber] ??
                        const <String>[])
                  QcfSurahHeader(
                    surahNumber: int.tryParse(surahId) ?? 0,
                    colors: colors,
                    showSurahFrame: isIndoPak15Layout(mushafId) ||
                        surahId == '1' ||
                        surahId == '9' ||
                        line.first.lineNumber != 2,
                    showBismillahText: true,
                    isIndoPak: isIndoPak15Layout(mushafId),
                  ),
                Builder(
                  builder: (context) {
                    return MushafLine(
                      line: line,
                      fontFamily: fontFamily,
                      mushafId: mushafId,
                      pageNumber: page.pageNumber,
                      lineWidth: layout.lineWidth,
                      lineHeight: layout.lineHeight,
                      lineVerticalPadding: layout.lineVerticalPadding,
                      wordPadding: layout.wordPadding,
                      verseEndWords: verseEndWords,
                      surahStartsByLine: surahStartsByLine,
                      highlightedVerseKey: highlightedVerseKey,
                      highlightedVerseKeys: highlightedVerseKeys,
                      onVerseTap: onVerseTap,
                      onVerseLongPressStart: onVerseLongPressStart,
                      onVerseLongPress: onVerseLongPress,
                      enableVerseTap: true,
                    );
                  },
                ),
              ],
              if (bottomFrameSurah != null)
                QcfSurahHeader(
                  surahNumber: bottomFrameSurah,
                  colors: colors,
                  showSurahFrame: true,
                  showBismillahText: false,
                ),
            ],
          ),
        );
        final topPadding = MediaQuery.paddingOf(context).top;
        final isLandscape = constraints.maxWidth > constraints.maxHeight;
        final availableHeight = (constraints.maxHeight - 18 - topPadding).clamp(
          1.0,
          double.infinity,
        );
        // Landscape uses a centered 80% page width: it keeps the larger type
        // while leaving calm margins on both sides. Portrait stays edge-to-edge.
        final pageWidth = isLandscape
            ? (constraints.maxWidth * 0.8).clamp(280.0, constraints.maxWidth)
            : (constraints.maxWidth - 8).clamp(1.0, double.infinity);
        final availableWidth =
            (pageWidth - (layout.horizontalPadding * 2)).clamp(
              1.0,
              double.infinity,
            );

        // Landscape uses the full screen width. The page is scaled by width
        // and becomes vertically scrollable instead of shrinking to fit height
        // (which made the Quran text tiny on phones and tablets).
        final pageBody = isLandscape
            ? SizedBox(
                width: availableWidth,
                child: FittedBox(
                  fit: BoxFit.contain,
                  alignment: Alignment.topCenter,
                  child: content,
                ),
              )
            : SizedBox(
                width: availableWidth,
                height: availableHeight,
                child: FittedBox(
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  child: content,
                ),
              );

        final pageWidget = Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: pageWidth),
            child: Container(
              width: pageWidth,
              margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              decoration: BoxDecoration(
                color: _mushafPageColor(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? const Color(0xFF2E2E2E) : const Color(0xFFE8DFC8),
                  width: 1,
                ),
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: isEvenPage ? null : 0,
                    right: isEvenPage ? 0 : null,
                    width: 6,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: isEvenPage ? Alignment.centerRight : Alignment.centerLeft,
                          end: isEvenPage ? Alignment.centerLeft : Alignment.centerRight,
                          colors: [
                            (isDark ? Colors.black : const Color(0xFF8A6530)).withValues(alpha: isDark ? 0.3 : 0.08),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      left: layout.horizontalPadding,
                      right: layout.horizontalPadding,
                      top: 4 + topPadding,
                      bottom: isLandscape ? 12 : 4,
                    ),
                    child: pageBody,
                  ),
                ],
              ),
            ),
          ),
        );

        return RepaintBoundary(
          child: isLandscape
              ? SingleChildScrollView(child: pageWidget)
              : pageWidget,
        );
      },
    );
  }

  Map<int, List<String>> _surahStartsByLine(MushafPage page) {
    final starts = <int, List<String>>{};
    for (final verse in page.verses) {
      if (verse.verseId != '1' || verse.words.isEmpty) continue;
      final lineNumber = verse.words.first.lineNumber;
      starts.putIfAbsent(lineNumber, () => []).add(verse.surahId);
    }
    return starts;
  }

  Set<MushafWord> _verseEndWords(MushafPage page) {
    final ends = <MushafWord>{};
    for (final verse in page.verses) {
      if (verse.words.isNotEmpty) {
        ends.add(verse.words.last);
      }
    }
    return ends;
  }
}

class MushafLayoutProfile {
  final double pageWidth;
  final double lineWidth;
  final double lineHeight;
  final double lineVerticalPadding;
  final double horizontalPadding;
  final double wordPadding;

  const MushafLayoutProfile({
    required this.pageWidth,
    required this.lineWidth,
    required this.lineHeight,
    required this.lineVerticalPadding,
    required this.horizontalPadding,
    required this.wordPadding,
  });

  factory MushafLayoutProfile.forMushaf(int mushafId) {
    return switch (mushafId) {
      // QCF page fonts already carry their own spacing; keep padding at zero
      // and the canonical canvas tight so phone/tablet screens do not feel tiny.
      1 => const MushafLayoutProfile(
        pageWidth: 410,
        lineWidth: 410,
        lineHeight: 1.90,
        lineVerticalPadding: 3.0,
        horizontalPadding: 16,
        wordPadding: 0,
      ),
      2 => const MushafLayoutProfile(
        pageWidth: 412,
        lineWidth: 412,
        lineHeight: 1.35, // Reduced to shrink the highlight box vertical size
        lineVerticalPadding: 7.5, // Increased to compensate for line spacing
        horizontalPadding: 14,
        wordPadding: 0,
      ),
      11 || 21 => const MushafLayoutProfile(
        pageWidth: 412,
        lineWidth: 412,
        lineHeight: 1.35,
        lineVerticalPadding: 8.5,
        horizontalPadding: 14,
        wordPadding: 0,
      ),
      19 => const MushafLayoutProfile(
        pageWidth: 410,
        lineWidth: 410,
        lineHeight: 1.90,
        lineVerticalPadding: 3.0,
        horizontalPadding: 16,
        wordPadding: 0,
      ),
      4 => const MushafLayoutProfile(
        pageWidth: 390,
        lineWidth: 358,
        lineHeight: 1.8,
        lineVerticalPadding: 3,
        horizontalPadding: 16,
        wordPadding: 0.0,
      ),
      6 => const MushafLayoutProfile(
        pageWidth: 410,
        lineWidth: 410,
        lineHeight: 1.74,
        lineVerticalPadding: 2.8,
        horizontalPadding: 16,
        wordPadding: 0,
      ),
      _ => const MushafLayoutProfile(
        pageWidth: 390,
        lineWidth: 358,
        lineHeight: 1.7,
        lineVerticalPadding: 2,
        horizontalPadding: 16,
        wordPadding: 0.0,
      ),
    };
  }
}

class QcfSurahHeader extends StatelessWidget {
  final int surahNumber;
  final AppThemeColors colors;
  final bool showSurahFrame;
  final bool showBismillahText;
  final bool isIndoPak;

  const QcfSurahHeader({
    super.key,
    required this.surahNumber,
    required this.colors,
    this.showSurahFrame = true,
    this.showBismillahText = true,
    this.isIndoPak = false,
  });

  @override
  Widget build(BuildContext context) {
    if (surahNumber <= 0 || surahNumber > 114) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerTextColor = const Color(0xFF111827);
    final bismillahColor = isDark
        ? const Color(0xFFE5E7EB)
        : const Color(0xFF111827);
    final showBismillah =
        showBismillahText && surahNumber != 1 && surahNumber != 9;

    if (!showSurahFrame && !showBismillah) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: showSurahFrame && showBismillah ? 8 : (showSurahFrame ? 4 : 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showSurahFrame)
            ColorFiltered(
            colorFilter: isDark
                ? const ColorFilter.matrix([
                    -0.2126,
                    -0.7152,
                    -0.0722,
                    0,
                    255,
                    -0.2126,
                    -0.7152,
                    -0.0722,
                    0,
                    255,
                    -0.2126,
                    -0.7152,
                    -0.0722,
                    0,
                    255,
                    0,
                    0,
                    0,
                    1,
                    0,
                  ])
                : const ColorFilter.matrix([
                    0.2126,
                    0.7152,
                    0.0722,
                    0,
                    0,
                    0.2126,
                    0.7152,
                    0.0722,
                    0,
                    0,
                    0.2126,
                    0.7152,
                    0.0722,
                    0,
                    0,
                    0,
                    0,
                    0,
                    1,
                    0,
                  ]),
            child: Opacity(
              opacity: isDark ? 0.82 : 1,
              child: HeaderWidget(
                suraNumber: surahNumber,
                theme: QcfThemeData(
                  headerTextColor: headerTextColor,
                  headerBackgroundColor: Colors.transparent,
                  headerWidthSmall: 455,
                  headerWidthLarge: 400,
                  headerFontSizeSmall: 34,
                  headerFontSizeLarge: 22,
                ),
              ),
            ),
          ),
          if (showBismillah)
            Padding(
              padding: const EdgeInsets.only(top: 7, bottom: 2),
              child: isIndoPak
                  ? Text(
                      'بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِیْمِ',
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      strutStyle: const StrutStyle(
                        fontFamily: 'IndoPakNastaleeq',
                        fontSize: 24,
                        height: 1.55,
                        forceStrutHeight: true,
                      ),
                      textHeightBehavior: const TextHeightBehavior(
                        applyHeightToFirstAscent: false,
                        applyHeightToLastDescent: false,
                      ),
                      style: TextStyle(
                        fontFamily: 'IndoPakNastaleeq',
                        fontSize: 24,
                        height: 1.55,
                        color: bismillahColor,
                      ),
                    )
                  : Text(
                      '\ufc41  \ufc42\ufc43\ufc44',
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: 'QCF_P001',
                        package: 'qcf_quran',
                        fontSize: 23,
                        height: 1.05,
                        color: bismillahColor,
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

class MushafLine extends StatelessWidget {
  final List<MushafWord> line;
  final String fontFamily;
  final int mushafId;
  final int pageNumber;
  final double lineWidth;
  final double lineHeight;
  final double lineVerticalPadding;
  final double wordPadding;
  final Set<MushafWord> verseEndWords;
  final Map<int, List<String>> surahStartsByLine;
  final String? highlightedVerseKey;
  final Set<String>? highlightedVerseKeys;
  final Set<String>? weakVerseKeys;
  final Set<String>? hintedVerseKeys;
  final ValueChanged<String> onVerseTap;
  final ValueChanged<String> onVerseLongPressStart;
  final ValueChanged<String> onVerseLongPress;
  final bool Function(String)? isVerseHidden;
  final bool Function(String verseKey, int wordPosition)? isWordHidden;
  final bool Function(String verseKey, int wordPosition)? isWordHighlighted;
  final bool Function(String verseKey, int wordPosition)? isWordActiveTarget;
  final bool Function(String verseKey, int wordPosition)? isWordMistake;
  final bool Function(String verseKey, int wordPosition)? isWordHinted;
  final bool Function(String verseKey, int wordPosition)? isWordDimmed;
  final Color? Function(String verseKey, int wordPosition)? hiddenWordBackgroundColor;
  final bool isPeekActive;

  /// When true, a short tap on a word selects its verse. Used by the visual
  /// Hifz range picker. Reader screens keep this false so tapping falls
  /// through to the surrounding menu toggle.
  final bool enableVerseTap;

  const MushafLine({
    super.key,
    required this.line,
    required this.fontFamily,
    required this.mushafId,
    required this.pageNumber,
    required this.lineWidth,
    required this.lineHeight,
    required this.lineVerticalPadding,
    required this.wordPadding,
    required this.verseEndWords,
    required this.surahStartsByLine,
    required this.highlightedVerseKey,
    this.highlightedVerseKeys,
    this.weakVerseKeys,
    this.hintedVerseKeys,
    required this.onVerseTap,
    required this.onVerseLongPressStart,
    required this.onVerseLongPress,
    this.isVerseHidden,
    this.isWordHidden,
    this.isWordHighlighted,
    this.isWordActiveTarget,
    this.isWordMistake,
    this.isWordHinted,
    this.isWordDimmed,
    this.hiddenWordBackgroundColor,
    this.isPeekActive = false,
    this.enableVerseTap = false,
  });

  /// Fits an IndoPak opening-page line (pages 1–2) to its justified
  /// [targetWidth] by deriving the font size from the line's natural width.
  /// This keeps inter-word gaps tight (~0.16em) instead of stretching short
  /// lines (e.g. Fatiha lines 3 & 5) with large gaps.
  double _fitIndoPakOpeningFontSize({
    required double baseFontSize,
    required double targetWidth,
  }) {
    final refStyle = TextStyle(fontFamily: fontFamily, fontSize: 100);
    double totalEm = 0;
    int groupedEndCount = 0;
    int unitCount = 0;
    for (int i = 0; i < line.length; i++) {
      final word = line[i];
      final isEndWord = verseEndWords.contains(word);
      final painter = TextPainter(
        text: TextSpan(text: word.text, style: refStyle),
        textDirection: TextDirection.rtl,
      )..layout();
      double wordEm = painter.width / 100;
      painter.dispose();
      if (!isEndWord &&
          RegExp(r'\s[\u0610-\u061A\u06D6-\u06ED]+$').hasMatch(word.text)) {
        wordEm += 0.24;
      }
      final grouped =
          isEndWord &&
          unitCount > 0 &&
          i > 0 &&
          line[i - 1].verseKey == word.verseKey;
      if (grouped) {
        groupedEndCount++;
      } else {
        unitCount++;
      }
      totalEm += wordEm;
    }
    if (unitCount <= 1) return baseFontSize;
    final gapCount = unitCount - 1;
    const double targetGapEm = 0.16;
    final double fitted =
        (targetWidth - groupedEndCount * 4.0) /
        (totalEm + gapCount * targetGapEm);
    return fitted.clamp(baseFontSize * 0.85, baseFontSize * 1.35).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final bool isIndoPak = mushafId == 6;
    final bool isIndoPakSurah1Bismillah =
        isIndoPak &&
        pageNumber == 1 &&
        line.isNotEmpty &&
        line.every((w) => w.verseKey == '1:1');
    final double effectiveLineWidth =
        (isIndoPak && pageNumber <= 2) ? lineWidth * 0.80 : lineWidth;
    final double effectiveLineHeight =
        (isIndoPak && pageNumber <= 2) ? 1.92 : lineHeight;
    final double effectiveLineVerticalPadding =
        (isIndoPak && pageNumber <= 2) ? 7.0 : lineVerticalPadding;
    bool isShortLine = false;

    if (line.isNotEmpty) {
      if (isIndoPak) {
        if (isIndoPakSurah1Bismillah) {
          isShortLine = true;
        } else if (pageNumber <= 2) {
          isShortLine = false;
        } else {
          final nonEndWords =
              line.where((w) => !verseEndWords.contains(w)).length;
          final baseChars = line
              .map((w) => w.text)
              .join(' ')
              .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED]'), '')
              .length;
          final containsFinalVerseOfSurah = line.any((w) {
            if (!verseEndWords.contains(w)) return false;
            final parts = w.verseKey.split(':');
            if (parts.length != 2) return false;
            final sId = int.tryParse(parts[0]) ?? 0;
            final vNum = int.tryParse(parts[1]) ?? 0;
            return sId >= 1 && sId <= 114 && vNum == getSurahVerseCount(sId);
          });
          isShortLine = nonEndWords <= 3 ||
              (containsFinalVerseOfSurah &&
                  (baseChars < 36 || nonEndWords <= 5));
        }
      } else {
        final isLastLineOfSurahOnPage = surahStartsByLine.containsKey(
          line.first.lineNumber + 1,
        );

        if (pageNumber == 1 || pageNumber == 2) {
          isShortLine = true;
        } else if (pageNumber >= 582) {
          // Juz 30
          isShortLine = true;
        } else if (isLastLineOfSurahOnPage) {
          isShortLine = true;
        } else if (line.length < 4) {
          isShortLine = true;
        }
      }
    }

    final double indoPakOpeningFontSize = effectiveLineWidth / 9.6;
    final fontSize = switch (mushafId) {
      1 => pageNumber <= 2 ? 34.0 : 25.2,
      2 => pageNumber <= 2 ? 38.0 : 30.5,
      4 => 23.5,
      6 => isIndoPakSurah1Bismillah
          ? indoPakOpeningFontSize
          // Opening pages: derive base type size from the 80% column so it
          // stays ~9.6em like thai-quran-web, then fit each justified line
          // so its word gaps stay tight instead of stretching to the edges.
          : (pageNumber <= 2
                ? _fitIndoPakOpeningFontSize(
                    baseFontSize: indoPakOpeningFontSize,
                    targetWidth: effectiveLineWidth,
                  )
                : 30.0),
      11 || 21 => pageNumber <= 2 ? 36.0 : 30.5,
      19 => pageNumber <= 2 ? 34.0 : 25.2,
      _ => 22.5,
    };
    final bool isQcf = mushafId == 1 || mushafId == 2 || mushafId == 19 || mushafId == 11 || mushafId == 21;
    final bool usesExplicitMetrics = isQcf || isIndoPak;
    final isUthmaniTajweed = mushafId == 11 || mushafId == 21;
    final baseStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: fontSize,
      height: usesExplicitMetrics ? effectiveLineHeight : null,
      color: Theme.of(context).textTheme.bodyMedium?.color,
      fontWeight: isUthmaniTajweed ? FontWeight.w500 : FontWeight.w400,
    );
    final strutStyle = usesExplicitMetrics
        ? StrutStyle.fromTextStyle(baseStyle, forceStrutHeight: true)
        : null;
    final textHeightBehavior = usesExplicitMetrics
        ? const TextHeightBehavior(
            applyHeightToFirstAscent: false,
            applyHeightToLastDescent: false,
          )
        : null;

    final textSpans = <InlineSpan>[];
    final wordWidgets = <Widget>[];
    final wordUnitWidths = <double>[];
    final highlightRuns = <_MushafHighlightRun>[];
    final appColors = context.appColors;
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    var charCursor = 0;

    for (int i = 0; i < line.length; i++) {
      final word = line[i];
      final isEndWord = verseEndWords.contains(word);
      final isWordHiddenBool = ((isWordHidden != null)
              ? isWordHidden!(word.verseKey, word.position)
              : (isVerseHidden?.call(word.verseKey) ?? false)) &&
          !isPeekActive &&
          !isEndWord;
      final isWeak = (weakVerseKeys?.contains(word.verseKey) ?? false) && !isWordHiddenBool;
      final isMistakeWord = (isWordMistake != null && isWordMistake!(word.verseKey, word.position)) && !isWordHiddenBool;
      final isHinted = ((isWordHinted != null && isWordHinted!(word.verseKey, word.position)) ||
              ((hintedVerseKeys?.contains(word.verseKey) ?? false) && word.position == 1)) &&
          !isWordHiddenBool;
      final isHighlighted = (isWordHighlighted != null
              ? isWordHighlighted!(word.verseKey, word.position)
              : ((highlightedVerseKeys?.contains(word.verseKey) ?? false) || highlightedVerseKey == word.verseKey)) &&
          !isWordHiddenBool;
      final isActiveTarget = (isWordActiveTarget != null &&
              isWordActiveTarget!(word.verseKey, word.position)) &&
          !isWordHiddenBool;
      final isDimmed = (isWordDimmed != null && isWordDimmed!(word.verseKey, word.position)) && !isWordHiddenBool;

      final _MushafHighlightStyle? wordHighlightStyle;
      if (isWordHiddenBool) {
        final hiddenBg = hiddenWordBackgroundColor?.call(
          word.verseKey,
          word.position,
        );
        wordHighlightStyle = hiddenBg != null
            ? _MushafHighlightStyle(
                fillColor: hiddenBg,
                borderColor: null,
                isHiddenWord: true,
              )
            : null;
      } else if (isMistakeWord || isWeak) {
        wordHighlightStyle = _MushafHighlightStyle(
          fillColor: appColors.danger.withValues(alpha: isDarkMode ? 0.28 : 0.16),
          borderColor: null,
          isHiddenWord: false,
        );
      } else if (isHinted) {
        wordHighlightStyle = _MushafHighlightStyle(
          fillColor: appColors.mushafGold.withValues(
            alpha: isDarkMode ? 0.24 : 0.16,
          ),
          borderColor: null,
          isHiddenWord: false,
        );
      } else if (isHighlighted) {
        wordHighlightStyle = _MushafHighlightStyle(
          fillColor: isDarkMode
              ? const Color(0xFFCCA252).withValues(alpha: 0.22)
              : const Color(0xFF8A6530).withValues(alpha: 0.16),
          borderColor: null,
          isHiddenWord: false,
        );
      } else if (isActiveTarget) {
        final onSurface = Theme.of(context).colorScheme.onSurface;
        wordHighlightStyle = _MushafHighlightStyle(
          fillColor: onSurface.withValues(alpha: isDarkMode ? 0.14 : 0.08),
          borderColor: null,
          isHiddenWord: false,
        );
      } else {
        wordHighlightStyle = null;
      }

      final wordColor = isWordHiddenBool
          ? Colors.transparent
          : null;

      // In selection mode (visual range picker) a short tap selects the verse.
      // Otherwise keep the original long-press-only behavior so tapping the
      // mushaf still falls through to the reader's menu toggle.
      final GestureRecognizer recognizer;
      if (enableVerseTap) {
        Timer? longPressTimer;
        bool longPressFired = false;
        recognizer = TapGestureRecognizer()
          ..onTapDown = (_) {
            longPressFired = false;
            longPressTimer?.cancel();
            // kPressTimeout (~100ms) + 360ms ≈ 460ms triggers cleanly before
            // the 500ms finger-lift threshold on a press-and-hold gesture.
            longPressTimer = Timer(const Duration(milliseconds: 360), () {
              longPressFired = true;
              HapticFeedback.lightImpact();
              onVerseLongPressStart(word.verseKey);
              onVerseLongPress(word.verseKey);
            });
          }
          ..onTapUp = (_) {
            longPressTimer?.cancel();
          }
          ..onTapCancel = () {
            longPressTimer?.cancel();
          }
          ..onTap = () {
            longPressTimer?.cancel();
            if (!longPressFired) {
              onVerseTap(word.verseKey);
            }
          };
      } else {
        recognizer = LongPressGestureRecognizer()
          ..onLongPress = () {
            HapticFeedback.lightImpact();
            onVerseLongPressStart(word.verseKey);
            onVerseLongPress(word.verseKey);
          };
      }

      final wordStartOffset = charCursor;
      final wordSpans = <InlineSpan>[];
      if ((mushafId == 11 || mushafId == 21) && word.tajweedParts.isNotEmpty) {
        for (final part in word.tajweedParts) {
          final tajweedColor = _getTajweedColor(part.className, context) ?? baseStyle.color;
          final span = TextSpan(
            text: part.text,
            style: baseStyle.copyWith(
              color: wordColor ?? (isDimmed ? tajweedColor?.withValues(alpha: 0.4) : tajweedColor),
            ),
            recognizer: recognizer,
          );
          textSpans.add(span);
          wordSpans.add(span);
          charCursor += part.text.length;
        }
      } else {
        final overrideFont = ((mushafId == 11 || mushafId == 21) && isEndWord) ? 'qcf_v1_p$pageNumber' : null;
        final overrideFontSize = ((mushafId == 11 || mushafId == 21) && isEndWord) ? (pageNumber <= 2 ? 38.0 : 30.5) : baseStyle.fontSize;
        final defaultColor = baseStyle.color;
        final wordSpan = TextSpan(
          text: word.text,
          style: baseStyle.copyWith(
            color: wordColor ?? (isDimmed ? defaultColor?.withValues(alpha: 0.4) : defaultColor),
            fontFamily: overrideFont,
            fontSize: overrideFontSize,
          ),
          recognizer: recognizer,
        );
        textSpans.add(wordSpan);
        wordSpans.add(wordSpan);
        charCursor += word.text.length;
      }

      if (_shouldShowIndopakVerseMarker(word)) {
        final verseNumber = int.tryParse(word.verseKey.split(':').last) ?? 0;
        final marker =
            '${String.fromCharCode(0x06dd)}${_arabicIndicDigits(verseNumber)}';
        final markerSpan = TextSpan(
          text: marker,
          style: TextStyle(
            fontFamily: 'UthmanicHafs',
            fontSize: 13,
            height: 1,
            color: isWordHiddenBool
                ? Colors.transparent
                : Theme.of(
                    context,
                  ).textTheme.bodyMedium?.color?.withValues(alpha: 0.78),
          ),
          recognizer: recognizer,
        );
        textSpans.add(markerSpan);
        wordSpans.add(markerSpan);
        charCursor += marker.length;
      }

      final wordEndOffset = charCursor;
      textSpans.add(
        TextSpan(
          text: ' ',
          style: baseStyle,
          recognizer: recognizer,
        ),
      );
      charCursor += 1;

      final bool hasTrailingWaqfMark =
          isIndoPak &&
          !isEndWord &&
          RegExp(r'\s[\u0610-\u061A\u06D6-\u06ED]+$').hasMatch(word.text);
      // Waqf signs (ۖ ۗ ۘ ۙ ۚ ۛ ؕ ؗ) are zero-width OpenType marks that overhang
      // ~0.37em into the next word's space. Reserve 0.24em (mirrors
      // thai-quran-web) only on words carrying a trailing waqf sign.
      final double waqfSpacing = hasTrailingWaqfMark ? fontSize * 0.24 : 0.0;
      final Widget currentWordWidget = Padding(
        padding: EdgeInsets.only(left: waqfSpacing),
        child: RichText(
          textDirection: TextDirection.rtl,
          strutStyle: strutStyle,
          textHeightBehavior: textHeightBehavior,
          softWrap: false,
          overflow: isIndoPak ? TextOverflow.visible : TextOverflow.clip,
          text: TextSpan(children: wordSpans),
        ),
      );

      double currentWordWidth = 0;
      if (isIndoPak) {
        final wordPainter = TextPainter(
          text: TextSpan(children: wordSpans),
          textDirection: TextDirection.rtl,
          strutStyle: strutStyle,
          textHeightBehavior: textHeightBehavior,
        )..layout();
        currentWordWidth = wordPainter.width + waqfSpacing;
        wordPainter.dispose();
      }

      final bool groupedWithPrevious =
          isIndoPak &&
          isEndWord &&
          wordWidgets.isNotEmpty &&
          i > 0 &&
          line[i - 1].verseKey == word.verseKey;

      if (groupedWithPrevious) {
        final prevWidget = wordWidgets.removeLast();
        if (isIndoPak) {
          wordUnitWidths[wordUnitWidths.length - 1] += 4.0 + currentWordWidth;
        }
        wordWidgets.add(
          Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.rtl,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              prevWidget,
              Padding(
                padding: const EdgeInsets.only(right: 4.0),
                child: currentWordWidget,
              ),
            ],
          ),
        );
        if (wordHighlightStyle != null && highlightRuns.isNotEmpty) {
          final prevRun = highlightRuns.last;
          if (!wordHighlightStyle.isHiddenWord &&
              !prevRun.isHiddenWord &&
              prevRun.endWordIndex == wordWidgets.length - 1 &&
              prevRun.fillColor == wordHighlightStyle.fillColor &&
              prevRun.borderColor == wordHighlightStyle.borderColor) {
            highlightRuns[highlightRuns.length - 1] = _MushafHighlightRun(
              startWordIndex: prevRun.startWordIndex,
              endWordIndex: prevRun.endWordIndex,
              startCharOffset: prevRun.startCharOffset,
              endCharOffset: wordEndOffset,
              fillColor: prevRun.fillColor,
              borderColor: prevRun.borderColor,
              isHiddenWord: false,
            );
          }
        }
      } else {
        final unitIdx = wordWidgets.length;
        wordWidgets.add(currentWordWidget);
        if (isIndoPak) {
          wordUnitWidths.add(currentWordWidth);
        }

        if (wordHighlightStyle != null) {
          final prevRun = highlightRuns.isNotEmpty ? highlightRuns.last : null;
          if (prevRun != null &&
              !wordHighlightStyle.isHiddenWord &&
              !prevRun.isHiddenWord &&
              prevRun.endWordIndex == unitIdx - 1 &&
              prevRun.fillColor == wordHighlightStyle.fillColor &&
              prevRun.borderColor == wordHighlightStyle.borderColor) {
            highlightRuns[highlightRuns.length - 1] = _MushafHighlightRun(
              startWordIndex: prevRun.startWordIndex,
              endWordIndex: unitIdx,
              startCharOffset: prevRun.startCharOffset,
              endCharOffset: wordEndOffset,
              fillColor: prevRun.fillColor,
              borderColor: prevRun.borderColor,
              isHiddenWord: false,
            );
          } else {
            highlightRuns.add(
              _MushafHighlightRun(
                startWordIndex: unitIdx,
                endWordIndex: unitIdx,
                startCharOffset: wordStartOffset,
                endCharOffset: wordEndOffset,
                fillColor: wordHighlightStyle.fillColor,
                borderColor: wordHighlightStyle.borderColor,
                isHiddenWord: wordHighlightStyle.isHiddenWord,
              ),
            );
          }
        }
      }
    }

    final richText = RichText(
      textAlign: isShortLine ? TextAlign.center : TextAlign.justify,
      textDirection: TextDirection.rtl,
      strutStyle: strutStyle,
      textHeightBehavior: textHeightBehavior,
      softWrap:
          false, // ensures it calculates width identically to Row without wrapping
      text: TextSpan(children: textSpans),
    );

    final bool isJustifiedRow =
        (mushafId == 11 || mushafId == 21) &&
        !isShortLine &&
        wordWidgets.length > 1;
    Widget contentWidget;
    double lineBoxWidth = lineWidth;
    if (isIndoPak && wordWidgets.isNotEmpty) {
      if (wordWidgets.length == 1) {
        contentWidget = Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.rtl,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: wordWidgets,
        );
      } else {
        final pureWordsWidth = wordUnitWidths.fold<double>(0, (s, w) => s + w);
        final gapCount = wordWidgets.length - 1;
        // Measure words without IndoPakNastaleeq's wide U+0020 space glyph (~0.30em)
        // so normal/dense lines do not fall back to richText and shrink via FittedBox.
        final double minRowWidth = pureWordsWidth + gapCount * 4.5;
        final double rowWidth;
        if (pageNumber <= 2 && !isShortLine) {
          rowWidth = math.max(minRowWidth, effectiveLineWidth);
          // Mirror web's lineFit: if an opening line is naturally wider than
          // the 80% opening column, fit that line down to the column width
          // instead of letting it overhang the justified edges.
          if (minRowWidth > effectiveLineWidth) {
            lineBoxWidth = effectiveLineWidth;
          }
        } else {
          final double maxRowWidth =
              pureWordsWidth + gapCount * (isShortLine ? 5.0 : 7.0);
          rowWidth = minRowWidth >= effectiveLineWidth
              ? minRowWidth
              : math.min(effectiveLineWidth, maxRowWidth);
        }
        contentWidget = SizedBox(
          width: rowWidth,
          child: Row(
            textDirection: TextDirection.rtl,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: wordWidgets,
          ),
        );
      }
    } else if (isJustifiedRow) {
      final painter = TextPainter(
        text: TextSpan(children: textSpans),
        textDirection: TextDirection.rtl,
        strutStyle: strutStyle,
        textHeightBehavior: textHeightBehavior,
      )..layout();
      final naturalWidth = painter.width;
      painter.dispose();

      if (naturalWidth < effectiveLineWidth) {
        contentWidget = SizedBox(
          width: effectiveLineWidth,
          child: Row(
            textDirection: TextDirection.rtl,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: wordWidgets,
          ),
        );
      } else {
        contentWidget = ConstrainedBox(
          constraints: BoxConstraints(minWidth: effectiveLineWidth),
          child: richText,
        );
      }
    } else {
      contentWidget = ConstrainedBox(
        constraints: BoxConstraints(minWidth: effectiveLineWidth),
        child: richText,
      );
    }

    final (double topOutset, double bottomOutset) = switch (mushafId) {
      2 => (5.0, 4.5),
      11 || 21 => (5.5, 4.5),
      1 || 19 => (0.0, 0.0),
      6 => (1.5, 1.5),
      _ => (1.0, 1.0),
    };

    return Padding(
      padding: EdgeInsets.symmetric(vertical: effectiveLineVerticalPadding),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPressStart: enableVerseTap
            ? null
            : (_) {
                if (highlightedVerseKey != null) {
                  onVerseLongPressStart(highlightedVerseKey!);
                }
              },
        onLongPress: enableVerseTap
            ? null
            : () {
                if (highlightedVerseKey != null) {
                  onVerseLongPress(highlightedVerseKey!);
                }
              },
        child: SizedBox(
          width: lineBoxWidth,
          height: isIndoPak ? fontSize * effectiveLineHeight : null,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: _MushafHighlightBackdrop(
              runs: highlightRuns,
              topOutset: topOutset,
              bottomOutset: bottomOutset,
              cornerRadius: 8.0,
              isShortLine: isShortLine,
              totalWords: wordWidgets.length,
              child: contentWidget,
            ),
          ),
        ),
      ),
    );
  }

  bool _shouldShowIndopakVerseMarker(MushafWord word) {
    if (mushafId != 3 && mushafId != 6 && mushafId != 7) return false;
    if (!verseEndWords.contains(word)) return false;
    return !RegExp(
      '[\u06dd\u06de\u0660-\u0669\u06f0-\u06f9\uf500-\uf8ff]',
    ).hasMatch(word.text);
  }

  Color? _getTajweedColor(String className, BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TajweedPalette.getColor(className, isDark: isDark);
  }

  String _arabicIndicDigits(int value) {
    const digits = [
      0x0660,
      0x0661,
      0x0662,
      0x0663,
      0x0664,
      0x0665,
      0x0666,
      0x0667,
      0x0668,
      0x0669,
    ];
    return value
        .toString()
        .split('')
        .map((digit) => String.fromCharCode(digits[int.parse(digit)]))
        .join();
  }
}

class _MushafHighlightStyle {
  final Color fillColor;
  final Color? borderColor;
  final bool isHiddenWord;

  const _MushafHighlightStyle({
    required this.fillColor,
    required this.borderColor,
    required this.isHiddenWord,
  });
}

class _MushafHighlightRun {
  final int startWordIndex;
  final int endWordIndex;
  final int startCharOffset;
  final int endCharOffset;
  final Color fillColor;
  final Color? borderColor;
  final bool isHiddenWord;

  const _MushafHighlightRun({
    required this.startWordIndex,
    required this.endWordIndex,
    required this.startCharOffset,
    required this.endCharOffset,
    required this.fillColor,
    required this.borderColor,
    required this.isHiddenWord,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _MushafHighlightRun &&
        other.startWordIndex == startWordIndex &&
        other.endWordIndex == endWordIndex &&
        other.startCharOffset == startCharOffset &&
        other.endCharOffset == endCharOffset &&
        other.fillColor == fillColor &&
        other.borderColor == borderColor &&
        other.isHiddenWord == isHiddenWord;
  }

  @override
  int get hashCode => Object.hash(
        startWordIndex,
        endWordIndex,
        startCharOffset,
        endCharOffset,
        fillColor,
        borderColor,
        isHiddenWord,
      );
}

class _MushafHighlightBackdrop extends SingleChildRenderObjectWidget {
  final List<_MushafHighlightRun> runs;
  final double topOutset;
  final double bottomOutset;
  final double cornerRadius;
  final bool isShortLine;
  final int totalWords;

  const _MushafHighlightBackdrop({
    required this.runs,
    required this.topOutset,
    required this.bottomOutset,
    required this.cornerRadius,
    required this.isShortLine,
    required this.totalWords,
    required super.child,
  });

  @override
  _RenderMushafHighlightBackdrop createRenderObject(BuildContext context) {
    return _RenderMushafHighlightBackdrop(
      runs,
      topOutset,
      bottomOutset,
      cornerRadius,
      isShortLine,
      totalWords,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMushafHighlightBackdrop renderObject,
  ) {
    renderObject.updateConfig(
      runs: runs,
      topOutset: topOutset,
      bottomOutset: bottomOutset,
      cornerRadius: cornerRadius,
      isShortLine: isShortLine,
      totalWords: totalWords,
    );
  }
}

class _RenderMushafHighlightBackdrop extends RenderProxyBox {
  List<_MushafHighlightRun> _runs;
  double _topOutset;
  double _bottomOutset;
  double _cornerRadius;
  bool _isShortLine;
  int _totalWords;

  _RenderMushafHighlightBackdrop(
    this._runs,
    this._topOutset,
    this._bottomOutset,
    this._cornerRadius,
    this._isShortLine,
    this._totalWords,
  );

  @visibleForTesting
  int get debugRunCount => _runs.length;

  @visibleForTesting
  double get debugTopOutset => _topOutset;

  @visibleForTesting
  double get debugBottomOutset => _bottomOutset;

  void updateConfig({
    required List<_MushafHighlightRun> runs,
    required double topOutset,
    required double bottomOutset,
    required double cornerRadius,
    required bool isShortLine,
    required int totalWords,
  }) {
    final runsUnchanged =
        _runs.length == runs.length &&
        List.generate(runs.length, (i) => _runs[i] == runs[i]).every((e) => e);
    if (runsUnchanged &&
        _topOutset == topOutset &&
        _bottomOutset == bottomOutset &&
        _cornerRadius == cornerRadius &&
        _isShortLine == isShortLine &&
        _totalWords == totalWords) {
      return;
    }
    _runs = runs;
    _topOutset = topOutset;
    _bottomOutset = bottomOutset;
    _cornerRadius = cornerRadius;
    _isShortLine = isShortLine;
    _totalWords = totalWords;
    markNeedsPaint();
  }

  (RenderObject, Offset)? _findTarget(RenderObject node, Offset offset) {
    if (node is RenderFlex || node is RenderParagraph) {
      return (node, offset);
    }
    (RenderObject, Offset)? found;
    node.visitChildren((child) {
      if (found != null) return;
      final pd = child.parentData;
      final childOffset = pd is BoxParentData ? pd.offset : Offset.zero;
      found = _findTarget(child, offset + childOffset);
    });
    return found;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_runs.isNotEmpty && child != null) {
      final pd = child!.parentData;
      final childOffset = pd is BoxParentData ? pd.offset : Offset.zero;
      final located = _findTarget(child!, childOffset);
      if (located != null) {
        final (target, targetOffset) = located;
        final top = offset.dy - _topOutset;
        final bottom = offset.dy + size.height + _bottomOutset;

        for (final run in _runs) {
          double? minLeft;
          double? maxRight;

          if (target is RenderFlex) {
            var idx = 0;
            var flexChild = target.firstChild;
            while (flexChild != null) {
              final fpd = flexChild.parentData as FlexParentData;
              if (idx >= run.startWordIndex && idx <= run.endWordIndex) {
                final cLeft = targetOffset.dx + fpd.offset.dx;
                final cRight = cLeft + flexChild.size.width;
                minLeft = minLeft == null ? cLeft : math.min(minLeft, cLeft);
                maxRight =
                    maxRight == null ? cRight : math.max(maxRight, cRight);
              }
              flexChild = fpd.nextSibling;
              idx++;
            }
          } else if (target is RenderParagraph) {
            final boxes = target.getBoxesForSelection(
              TextSelection(
                baseOffset: run.startCharOffset,
                extentOffset: run.endCharOffset,
              ),
            );
            for (final b in boxes) {
              final bLeft = targetOffset.dx + b.left;
              final bRight = targetOffset.dx + b.right;
              minLeft = minLeft == null ? bLeft : math.min(minLeft, bLeft);
              maxRight = maxRight == null ? bRight : math.max(maxRight, bRight);
            }
          }

          if (minLeft == null || maxRight == null) continue;

          final hPad = run.isHiddenWord ? 2.0 : 5.0;
          var left = (minLeft - hPad).clamp(-4.0, size.width + 4.0);
          var right = (maxRight + hPad).clamp(-4.0, size.width + 4.0);
          if (!_isShortLine &&
              !run.isHiddenWord &&
              run.startWordIndex == 0 &&
              run.endWordIndex == _totalWords - 1) {
            left = -3.0;
            right = size.width + 3.0;
          }

          final rrect = RRect.fromLTRBR(
            offset.dx + left,
            top,
            offset.dx + right,
            bottom,
            Radius.circular(run.isHiddenWord ? 6.0 : _cornerRadius),
          );
          context.canvas.drawRRect(
            rrect,
            Paint()
              ..color = run.fillColor
              ..style = PaintingStyle.fill,
          );
          if (run.borderColor != null) {
            context.canvas.drawRRect(
              rrect.deflate(0.425),
              Paint()
                ..color = run.borderColor!
                ..style = PaintingStyle.stroke
                ..strokeWidth = 0.85,
            );
          }
        }
      }
    }
    super.paint(context, offset);
  }
}

class _MushafError extends StatelessWidget {
  final AppThemeColors colors;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onFallbackTo1405;

  const _MushafError({
    required this.colors,
    required this.message,
    required this.onRetry,
    this.onFallbackTo1405,
  });

  @override
  Widget build(BuildContext context) {
    final isThai = context.watch<SettingsProvider>().isThai;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined, color: colors.primary, size: 40),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.notoSansThai(
                color: colors.foreground,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            if (onFallbackTo1405 != null) ...[
              FilledButton.icon(
                onPressed: onFallbackTo1405,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                  ),
                ),
                icon: const Icon(Icons.offline_pin_rounded, size: 18),
                label: Text(
                  isThai
                      ? 'สลับเป็นมุศหัฟ 1405H (ออฟไลน์)'
                      : 'Switch to 1405H (Offline)',
                  style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 10),
            ],
            OutlinedButton.icon(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.textStrong,
                side: BorderSide(color: colors.borderSoft),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                ),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                isThai ? 'ลองโหลดใหม่' : 'Retry',
                style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

int getStartPageForSurah(int surahNumber) {
  const List<int> surahStartPages = [
    1,
    2,
    50,
    77,
    106,
    128,
    151,
    177,
    187,
    208,
    221,
    235,
    249,
    255,
    262,
    267,
    282,
    293,
    305,
    312,
    322,
    332,
    342,
    350,
    359,
    367,
    377,
    385,
    396,
    404,
    411,
    415,
    418,
    428,
    434,
    440,
    446,
    453,
    458,
    467,
    477,
    483,
    489,
    496,
    499,
    502,
    507,
    511,
    515,
    518,
    520,
    523,
    526,
    528,
    531,
    534,
    537,
    542,
    545,
    549,
    551,
    553,
    554,
    556,
    558,
    560,
    562,
    564,
    566,
    568,
    570,
    572,
    574,
    575,
    577,
    578,
    580,
    582,
    583,
    585,
    586,
    587,
    587,
    589,
    590,
    591,
    591,
    592,
    593,
    594,
    595,
    595,
    596,
    596,
    597,
    597,
    598,
    598,
    599,
    599,
    600,
    600,
    601,
    601,
    601,
    602,
    602,
    602,
    603,
    603,
    603,
    604,
    604,
    604,
  ];
  if (surahNumber < 1 || surahNumber > 114) return 1;
  return surahStartPages[surahNumber - 1];
}

int getSurahNumberForPage(int pageNumber) {
  int surahId = 1;
  for (int i = 1; i <= 114; i++) {
    if (getStartPageForSurah(i) <= pageNumber) {
      surahId = i;
    } else {
      break;
    }
  }
  return surahId;
}

class MushafNavigationResult {
  final int pageNumber;
  final String? highlightVerseKey;

  const MushafNavigationResult({
    required this.pageNumber,
    this.highlightVerseKey,
  });
}

class _MushafNavigatorSheet extends StatefulWidget {
  final AppThemeColors colors;
  final QuranRepository quranRepository;
  final int currentPage;
  final int mushafId;

  const _MushafNavigatorSheet({
    required this.colors,
    required this.quranRepository,
    required this.currentPage,
    this.mushafId = 2,
  });

  @override
  State<_MushafNavigatorSheet> createState() => _MushafNavigatorSheetState();
}

class _MushafNavigatorSheetState extends State<_MushafNavigatorSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _searchController = TextEditingController();
  final _pageInputController = TextEditingController();
  String _query = '';
  late int _selectedSurahForAyah;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _selectedSurahForAyah = getPrimarySurahOnMedinaPage(
      widget.currentPage,
      mushafId: widget.mushafId,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _pageInputController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: widget.colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: Border.all(color: widget.colors.borderSoft, width: 1.0),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            // Drag handle
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: widget.colors.borderSoft,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  Text(
                    isThai ? 'นำทางมุศหัฟ' : 'Mushaf Navigator',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: widget.colors.textStrong,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: widget.colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: widget.colors.borderSoft),
                    ),
                    child: Text(
                      isThai
                          ? 'กำลังอ่าน: หน้า ${widget.currentPage}'
                          : 'Reading: Page ${widget.currentPage}',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 11,
                        color: widget.colors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: widget.colors.textMuted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            // Tab Bar
            Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: widget.colors.borderSoft),
                ),
              ),
              child: TabBar(
                controller: _tabController,
                labelColor: widget.colors.primary,
                unselectedLabelColor: widget.colors.textMuted,
                indicatorColor: widget.colors.primary,
                indicatorWeight: 2.5,
                labelStyle: GoogleFonts.notoSansThai(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
                unselectedLabelStyle: GoogleFonts.notoSansThai(
                  fontSize: 13,
                  fontWeight: FontWeight.normal,
                ),
                tabs: [
                  Tab(text: isThai ? 'ซูเราะฮฺ' : 'Surah'),
                  Tab(text: isThai ? 'อายะฮฺ' : 'Ayah'),
                  Tab(text: isThai ? 'ญุซอ์' : 'Juz'),
                  Tab(text: isThai ? 'หน้า' : 'Page'),
                ],
              ),
            ),
            // Tab Views
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildSurahsTab(isDark, isThai),
                  _buildAyahsTab(isDark, isThai),
                  _buildJuzsTab(isDark, isThai),
                  _buildPagesTab(isDark, isThai),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSurahsTab(bool isDark, bool isThai) {
    final surahs = List.generate(114, (index) => index + 1).where((surahNumber) {
      if (_query.trim().isEmpty) return true;
      return matchesSurahQuery(surahNumber.toString(), _query);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _searchController,
            onChanged: (val) => setState(() => _query = val),
            style: GoogleFonts.notoSansThai(
              fontSize: 14,
              color: widget.colors.textStrong,
            ),
            decoration: InputDecoration(
              hintText: isThai
                  ? 'ค้นหาซูเราะฮฺ (ชื่อ หรือ หมายเลข)...'
                  : 'Search Surah (name or number)...',
              hintStyle: GoogleFonts.notoSansThai(
                fontSize: 13,
                color: widget.colors.textMuted,
              ),
              prefixIcon: Icon(Icons.search_rounded, color: widget.colors.primary, size: 20),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: widget.colors.surfaceMuted,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius),
                borderSide: BorderSide(color: widget.colors.borderSoft),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius),
                borderSide: BorderSide(color: widget.colors.borderSoft),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius),
                borderSide: BorderSide(color: widget.colors.primary, width: 1.5),
              ),
            ),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            itemCount: surahs.length,
            separatorBuilder: (_, _) => Divider(height: 1, color: widget.colors.borderSoft),
            itemBuilder: (context, index) {
              final surahNumber = surahs[index];
              final rawName = widget.quranRepository.getSurahName(surahNumber.toString());
              final cleanThaiName = rawName.replaceFirst(RegExp(r'^\d+\.\s*'), '');
              final enName = offlineSurahNamesEn[surahNumber.toString()] ?? '';
              final arName = offlineSurahNamesAr[surahNumber.toString()] ?? '';
              final verseCount = qcf.getVerseCount(surahNumber);
              final startPage = getMedinaMushafStartPageForSurah(
                surahNumber,
                mushafId: widget.mushafId,
              );

              return InkWell(
                onTap: () {
                  Navigator.pop(
                    context,
                    MushafNavigationResult(pageNumber: startPage),
                  );
                },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: widget.colors.surfaceMuted,
                          shape: BoxShape.circle,
                          border: Border.all(color: widget.colors.borderSoft),
                        ),
                        child: Text(
                          '$surahNumber',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: widget.colors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isThai ? cleanThaiName : (enName.isNotEmpty ? enName : cleanThaiName),
                              style: GoogleFonts.notoSansThai(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: widget.colors.textStrong,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$verseCount ${isThai ? 'อายะฮฺ' : 'verses'} • ${isThai ? 'หน้า' : 'Page'} $startPage',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                color: widget.colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (arName.isNotEmpty)
                        Text(
                          arName,
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: 19,
                            color: isDark ? const Color(0xFF80CBC4) : const Color(0xFF0E5A4A),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: widget.colors.textMuted.withValues(alpha: 0.5),
                        size: 20,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAyahsTab(bool isDark, bool isThai) {
    final verseCount = qcf.getVerseCount(_selectedSurahForAyah);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: widget.colors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radius),
              border: Border.all(color: widget.colors.borderSoft),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: _selectedSurahForAyah,
                isExpanded: true,
                dropdownColor: widget.colors.surface,
                icon: Icon(Icons.arrow_drop_down_rounded, color: widget.colors.primary),
                items: List.generate(114, (i) => i + 1).map((sNum) {
                  final sName = widget.quranRepository.getSurahName(sNum.toString(), isThai: isThai).replaceFirst(RegExp(r'^\d+\.\s*'), '');
                  return DropdownMenuItem<int>(
                    value: sNum,
                    child: Text(
                      '${isThai ? "ซูเราะฮฺ" : "Surah"} $sNum. $sName (${qcf.getVerseCount(sNum)} ${isThai ? "อายะฮฺ" : "verses"})',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: widget.colors.textStrong,
                      ),
                    ),
                  );
                }).toList(),
                onChanged: (newSurah) {
                  if (newSurah != null) {
                    setState(() => _selectedSurahForAyah = newSurah);
                  }
                },
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Text(
                isThai
                    ? 'เลือกอายะฮฺ (1 ถึง $verseCount):'
                    : 'Select Ayah (1 to $verseCount):',
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: widget.colors.textMuted,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 6,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.1,
            ),
            itemCount: verseCount,
            itemBuilder: (context, index) {
              final ayahNum = index + 1;
              return InkWell(
                onTap: () {
                  final targetPage = getMedinaMushafPageNumber(
                    _selectedSurahForAyah,
                    ayahNum,
                    mushafId: widget.mushafId,
                  );
                  Navigator.pop(
                    context,
                    MushafNavigationResult(
                      pageNumber: targetPage,
                      highlightVerseKey: '$_selectedSurahForAyah:$ayahNum',
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: widget.colors.borderSoft),
                  ),
                  child: Text(
                    '$ayahNum',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: widget.colors.textStrong,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildJuzsTab(bool isDark, bool isThai) {
    final currentJuz = getOfflineJuzForPage(
      widget.currentPage,
      mushafId: widget.mushafId,
    );
    final juzStarts = getJuzStartPagesForMushaf(widget.mushafId);

    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.25,
      ),
      itemCount: 30,
      itemBuilder: (context, index) {
        final juzNum = index + 1;
        final startPage = juzStarts[index];
        final isCurrent = juzNum == currentJuz;

        return InkWell(
          onTap: () {
            Navigator.pop(
              context,
              MushafNavigationResult(pageNumber: startPage),
            );
          },
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isCurrent
                  ? widget.colors.primary.withValues(alpha: 0.12)
                  : widget.colors.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isCurrent ? widget.colors.primary : widget.colors.borderSoft,
                width: isCurrent ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  isThai ? 'ญุซอ์ที่ $juzNum' : 'Juz $juzNum',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isCurrent ? widget.colors.primary : widget.colors.textStrong,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isThai ? 'หน้า $startPage' : 'Page $startPage',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11,
                    color: widget.colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPagesTab(bool isDark, bool isThai) {
    final totalPages = getPagesCountForMushaf(widget.mushafId);
    final p1 = getMedinaMushafStartPageForSurah(1, mushafId: widget.mushafId);
    final p2 = getMedinaMushafStartPageForSurah(2, mushafId: widget.mushafId);
    final p3 = getMedinaMushafStartPageForSurah(3, mushafId: widget.mushafId);
    final p5 = getMedinaMushafStartPageForSurah(5, mushafId: widget.mushafId);
    final p17 = getMedinaMushafStartPageForSurah(17, mushafId: widget.mushafId);
    final p18 = getMedinaMushafStartPageForSurah(18, mushafId: widget.mushafId);
    final p36 = getMedinaMushafStartPageForSurah(36, mushafId: widget.mushafId);
    final p78 = getMedinaMushafPageNumber(78, 1, mushafId: widget.mushafId);
    final milestones = [
      {'page': p1, 'label': isThai ? '1. อัล-ฟาติหะฮฺ (หน้า $p1)' : '1. Al-Fatihah (p. $p1)'},
      {'page': p2, 'label': isThai ? '2. อัล-บะเกาะเราะฮฺ (หน้า $p2)' : '2. Al-Baqarah (p. $p2)'},
      {'page': p3, 'label': isThai ? '3. อาลิ อิมรอน (หน้า $p3)' : '3. Ali \'Imran (p. $p3)'},
      {'page': p5, 'label': isThai ? '5. อัล-มาอิดะฮฺ (หน้า $p5)' : '5. Al-Ma\'idah (p. $p5)'},
      {'page': p17, 'label': isThai ? '17. อัล-อิสรออ์ / กึ่งกลาง (หน้า $p17)' : '17. Al-Isra / Midpoint (p. $p17)'},
      {'page': p18, 'label': isThai ? '18. อัล-กะฮฺฟ์ (หน้า $p18)' : '18. Al-Kahf (p. $p18)'},
      {'page': p36, 'label': isThai ? '36. ยาซีน (หน้า $p36)' : '36. Ya-Sin (p. $p36)'},
      {'page': p78, 'label': isThai ? '78. ญุซอ์ อัมมา (หน้า $p78)' : '78. Juz \'Amma (p. $p78)'},
      {'page': totalPages, 'label': isThai ? '114. อัน-นาส / จบเล่ม (หน้า $totalPages)' : '114. An-Nas / End (p. $totalPages)'},
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isThai
                ? 'ระบุเลขหน้าโดยตรง (1 - $totalPages):'
                : 'Jump directly to page (1 - $totalPages):',
            style: GoogleFonts.notoSansThai(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: widget.colors.textStrong,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _pageInputController,
                  keyboardType: TextInputType.number,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: widget.colors.textStrong,
                  ),
                  decoration: InputDecoration(
                    hintText: isThai ? 'ใส่เลขหน้า 1 - $totalPages...' : 'Enter page number 1 - $totalPages...',
                    hintStyle: GoogleFonts.notoSansThai(
                      fontSize: 13,
                      color: widget.colors.textMuted,
                    ),
                    filled: true,
                    fillColor: widget.colors.surfaceMuted,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: widget.colors.borderSoft),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: widget.colors.borderSoft),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: widget.colors.primary, width: 1.5),
                    ),
                  ),
                  onSubmitted: (val) {
                    final p = int.tryParse(val.trim());
                    if (p != null && p >= 1 && p <= totalPages) {
                      Navigator.pop(context, MushafNavigationResult(pageNumber: p));
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.colors.primary,
                  foregroundColor: widget.colors.textInverse,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  elevation: 0,
                ),
                onPressed: () {
                  final p = int.tryParse(_pageInputController.text.trim());
                  if (p != null && p >= 1 && p <= totalPages) {
                    Navigator.pop(context, MushafNavigationResult(pageNumber: p));
                  }
                },
                child: Text(
                  isThai ? 'ไปยังหน้า' : 'Go',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            isThai
                ? 'จุดสำคัญในมุศหัฟ (Quick Milestones):'
                : 'Quick Milestones:',
            style: GoogleFonts.notoSansThai(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: widget.colors.textStrong,
            ),
          ),
          const SizedBox(height: 10),
          Column(
            children: milestones.map((m) {
              final targetPage = m['page'] as int;
              final label = m['label'] as String;
              final isCurrent = targetPage == widget.currentPage;

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  onTap: () {
                    Navigator.pop(
                      context,
                      MushafNavigationResult(pageNumber: targetPage),
                    );
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? widget.colors.primary.withValues(alpha: 0.12)
                          : widget.colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isCurrent ? widget.colors.primary : widget.colors.borderSoft,
                        width: isCurrent ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.bookmark_border_rounded,
                          size: 18,
                          color: isCurrent ? widget.colors.primary : widget.colors.textMuted,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            label,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13,
                              fontWeight: isCurrent ? FontWeight.bold : FontWeight.w600,
                              color: isCurrent ? widget.colors.primary : widget.colors.textStrong,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: widget.colors.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

int getOfflineJuzForPage(int pageNumber, {int? mushafId}) {
  final starts = getJuzStartPagesForMushaf(mushafId);
  for (int i = starts.length - 1; i >= 0; i--) {
    if (pageNumber >= starts[i]) return i + 1;
  }
  return 1;
}

int getOfflineHizbForPage(int pageNumber, {int? mushafId}) {
  final juz = getOfflineJuzForPage(pageNumber, mushafId: mushafId);
  final starts = getJuzStartPagesForMushaf(mushafId);
  final totalPages = getPagesCountForMushaf(mushafId);
  final juzIndex = juz - 1;
  final startPage = starts[juzIndex];
  final endPage = juzIndex < 29 ? starts[juzIndex + 1] - 1 : totalPages;
  final midPage = startPage + (endPage - startPage) ~/ 2;

  if (pageNumber > midPage) {
    return juz * 2;
  } else {
    return juz * 2 - 1;
  }
}

class _FloatingAudioControlBar extends StatelessWidget {
  final AppThemeColors colors;
  final MushafAudioProvider audioProvider;
  final QuranRepository quranRepository;

  const _FloatingAudioControlBar({
    required this.colors,
    required this.audioProvider,
    required this.quranRepository,
  });

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final isThai = settings.isThai;
    final currentKey = audioProvider.currentVerseKey ?? '';
    final parts = currentKey.split(':');
    final surahName = parts.isNotEmpty
        ? quranRepository.getSurahName(parts[0], isThai: isThai)
        : '';
    final verseText = parts.length > 1
        ? (isThai ? 'อายะฮฺ ${parts[1]}' : 'Ayah ${parts[1]}')
        : '';

    return Material(
      color: Colors.transparent,
      elevation: 8,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surface.withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              border: Border.all(color: colors.borderSoft, width: 1),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        surahName,
                        style: GoogleFonts.notoSansThai(
                          color: colors.textStrong,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (verseText.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          verseText,
                          style: GoogleFonts.notoSansThai(
                            color: colors.textMuted,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 4),
                      Material(
                        color: colors.primaryLight,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                          onTap: () => ReciterPickerSheet.show(context),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusSm,
                              ),
                              border: Border.all(
                                color: colors.primaryLightBorder,
                                width: 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.graphic_eq_rounded,
                                  size: 13,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    settings.reciterDisplayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                                if (settings.playThaiTranslationAudio) ...[
                                  const SizedBox(width: 5),
                                  ThaiTranslationAudioBadge(
                                    colors: colors,
                                    isThai: isThai,
                                    onLightAccent: true,
                                  ),
                                ],
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 14,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.skip_previous_rounded),
                  color: colors.primary,
                  onPressed: audioProvider.previousVerse,
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: audioProvider.isLoading
                      ? SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.primary,
                          ),
                        )
                      : Icon(
                          audioProvider.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                  color: colors.primary,
                  iconSize: 32,
                  onPressed: audioProvider.togglePlayPause,
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.skip_next_rounded),
                  color: colors.primary,
                  onPressed: audioProvider.nextVerse,
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.tune_rounded),
                  color: colors.primary,
                  tooltip: 'Audio Settings',
                  onPressed: () => AudioPlaybackSettingsSheet.show(context),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.stop_rounded),
                  color: Colors.redAccent,
                  onPressed: audioProvider.stop,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PageTranslationListView extends StatefulWidget {
  final int pageNumber;
  final int mushafId;
  final QuranFoundationRepository foundationRepository;
  final QuranRepository quranRepository;
  final SettingsProvider settings;
  final String? highlightedVerseKey;
  final ValueChanged<String> onVerseTap;
  final ValueChanged<String> onVerseLongPress;
  final ValueChanged<String> onPlayVerse;
  final ValueChanged<String> onBookmarkVerse;
  final ValueChanged<String> onFavoriteVerse;

  const _PageTranslationListView({
    required this.pageNumber,
    required this.mushafId,
    required this.foundationRepository,
    required this.quranRepository,
    required this.settings,
    required this.highlightedVerseKey,
    required this.onVerseTap,
    required this.onVerseLongPress,
    required this.onPlayVerse,
    required this.onBookmarkVerse,
    required this.onFavoriteVerse,
  });

  @override
  State<_PageTranslationListView> createState() =>
      _PageTranslationListViewState();
}

class _PageTranslationListViewState extends State<_PageTranslationListView> {
  late Future<MushafPage> _pageFuture;
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _verseKeys = {};
  String? _lastScrolledVerseKey;

  @override
  void initState() {
    super.initState();
    _pageFuture = _fetchPage();
  }

  @override
  void didUpdateWidget(_PageTranslationListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageNumber != widget.pageNumber ||
        oldWidget.mushafId != widget.mushafId) {
      _pageFuture = _fetchPage();
      _verseKeys.clear();
      _lastScrolledVerseKey = null;
    }
    if (oldWidget.highlightedVerseKey != widget.highlightedVerseKey) {
      _scheduleScrollToHighlighted();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<MushafPage> _fetchPage() {
    return widget.foundationRepository.fetchPage(
      mushafId: widget.mushafId,
      pageNumber: widget.pageNumber,
    );
  }

  GlobalKey _keyForVerse(String verseKey) {
    return _verseKeys.putIfAbsent(verseKey, GlobalKey.new);
  }

  void _scheduleScrollToHighlighted() {
    final verseKey = widget.highlightedVerseKey;
    if (verseKey == null || verseKey == _lastScrolledVerseKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = _verseKeys[verseKey]?.currentContext;
      if (context == null) return;
      _lastScrolledVerseKey = verseKey;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: 0.26,
      );
    });
  }

  Widget _buildSurahHeaderBanner({
    required String surahId,
    required AppThemeColors colors,
    required bool isThai,
  }) {
    final surahName = surahDisplayName(surahId, isThai: isThai);
    final arabicName = offlineSurahNamesAr[surahId] ?? '';
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: colors.primaryLight,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: colors.primaryLightBorder),
            ),
            child: Text(
              isThai ? 'ซูเราะฮฺที่ $surahId' : 'Surah $surahId',
              style: GoogleFonts.notoSansThai(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.primary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              surahName,
              style: GoogleFonts.notoSansThai(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: colors.textStrong,
              ),
            ),
          ),
          if (arabicName.isNotEmpty)
            Text(
              arabicName,
              style: TextStyle(
                fontFamily: 'Amiri',
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: colors.primary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBismillahBanner({
    required AppThemeColors colors,
    required bool isDark,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: isDark
            ? colors.surfaceMuted.withValues(alpha: 0.5)
            : colors.primaryLight.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Center(
        child: SvgPicture.asset(
          'assets/Bismillah_Calligraphy6.svg',
          height: 44,
          colorFilter: ColorFilter.mode(colors.textStrong, BlendMode.srcIn),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.settings.getAppColors();
    final audioProvider = context.watch<MushafAudioProvider>();
    final readingProvider = context.watch<MushafReadingProvider>();
    final notesProvider = context.watch<NotesProvider>();
    return FutureBuilder<MushafPage>(
      future: _pageFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError ||
            snapshot.data == null ||
            snapshot.data!.verses.isEmpty) {
          return const Center(child: Text('Failed to load page translations.'));
        }
        final verses = snapshot.data!.verses;
        _scheduleScrollToHighlighted();
        return Directionality(
          textDirection: TextDirection.ltr,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPadding = constraints.maxWidth < 430
                  ? 12.0
                  : 24.0;
              return ListView.separated(
                controller: _scrollController,
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  10,
                  horizontalPadding,
                  90,
                ),
                itemCount: verses.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final mv = verses[index];
                  final surahId = mv.surahId;
                  final verseId = mv.verseId;
                  final verseKey = '$surahId:$verseId';
                  final isFirstVerseOfSurah = verseId == '1';
                  final shouldShowBismillah =
                      isFirstVerseOfSurah && surahId != '1' && surahId != '9';
                  final surahVerses = widget.quranRepository.getSurahVerses(
                    surahId,
                  );
                  final verse = surahVerses.firstWhere(
                    (v) => v.id == verseId,
                    orElse: () => Verse(
                      id: verseId,
                      surahId: surahId,
                      arabic: '',
                      thaiV3: '',
                      thaiV2: '',
                      english: '',
                    ),
                  );
                  final isHighlighted =
                      widget.highlightedVerseKey == verseKey ||
                      audioProvider.currentVerseKey == verseKey;
                  final isAudioActive =
                      audioProvider.currentVerseKey == verseKey;
                  final bookmarked = readingProvider.isVerseBookmarked(
                    widget.mushafId,
                    widget.pageNumber,
                    verseKey,
                  );
                  final favorited =
                      notesProvider.getNoteObjectForVerse(surahId, verseId) !=
                      null;

                  final row = _TranslationVerseRow(
                    key: _keyForVerse(verseKey),
                    verse: verse,
                    verseKey: verseKey,
                    mushafId: widget.mushafId,
                    v4TajweedEnabled: readingProvider.v4TajweedEnabled,
                    quranRepository: widget.quranRepository,
                    settings: widget.settings,
                    colors: colors,
                    isHighlighted: isHighlighted,
                    isAudioPlaying:
                        audioProvider.isPlaying && isAudioActive,
                    isAudioLoading:
                        audioProvider.isLoading && isAudioActive,
                    bookmarked: bookmarked,
                    favorited: favorited,
                    onTap: () => widget.onVerseTap(verseKey),
                    onLongPress: () => widget.onVerseLongPress(verseKey),
                    onPlay: () => widget.onPlayVerse(verseKey),
                    onBookmark: () => widget.onBookmarkVerse(verseKey),
                    onFavorite: () => widget.onFavoriteVerse(verseKey),
                  );

                  Widget content = row;
                  if (isFirstVerseOfSurah) {
                    content = Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildSurahHeaderBanner(
                          surahId: surahId,
                          colors: colors,
                          isThai: widget.settings.languageCode == 'th',
                        ),
                        if (shouldShowBismillah)
                          _buildBismillahBanner(
                            colors: colors,
                            isDark:
                                Theme.of(context).brightness == Brightness.dark,
                          ),
                        row,
                      ],
                    );
                  }

                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: content,
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }
}

class _TranslationVerseRow extends StatefulWidget {
  final Verse verse;
  final String verseKey;
  final int mushafId;
  final bool v4TajweedEnabled;
  final QuranRepository quranRepository;
  final SettingsProvider settings;
  final AppThemeColors colors;
  final bool isHighlighted;
  final bool isAudioPlaying;
  final bool isAudioLoading;
  final bool bookmarked;
  final bool favorited;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onPlay;
  final VoidCallback onBookmark;
  final VoidCallback onFavorite;

  const _TranslationVerseRow({
    super.key,
    required this.verse,
    required this.verseKey,
    required this.mushafId,
    required this.v4TajweedEnabled,
    required this.quranRepository,
    required this.settings,
    required this.colors,
    required this.isHighlighted,
    required this.isAudioPlaying,
    required this.isAudioLoading,
    required this.bookmarked,
    required this.favorited,
    required this.onTap,
    required this.onLongPress,
    required this.onPlay,
    required this.onBookmark,
    required this.onFavorite,
  });

  @override
  State<_TranslationVerseRow> createState() => _TranslationVerseRowState();
}

class _TranslationVerseRowState extends State<_TranslationVerseRow> {
  late Future<String> _arabicTextFuture;

  @override
  void initState() {
    super.initState();
    _arabicTextFuture = widget.verse.arabic.isNotEmpty
        ? Future.value(widget.verse.arabic)
        : widget.quranRepository.fetchArabicVerse(
            widget.verse.surahId,
            widget.verse.id,
          );
  }

  @override
  void didUpdateWidget(_TranslationVerseRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.verse.id != widget.verse.id ||
        oldWidget.verse.surahId != widget.verse.surahId) {
      _arabicTextFuture = widget.verse.arabic.isNotEmpty
          ? Future.value(widget.verse.arabic)
          : widget.quranRepository.fetchArabicVerse(
              widget.verse.surahId,
              widget.verse.id,
            );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final useIndoPak =
        widget.mushafId == 6 || settings.arabicFontFamily == 'IndoPak';
    if (useIndoPak && !IndoPakTextService.instance.isLoaded) {
      unawaited(
        IndoPakTextService.instance.ensureLoaded().then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
    final useTajweed =
        !useIndoPak &&
        (widget.mushafId == 21 ||
            (widget.mushafId == 19 && widget.v4TajweedEnabled) ||
            settings.showTajweedColors);
    final arabicStyle = TextStyle(
      fontFamily: useIndoPak ? 'IndoPakNastaleeq' : 'UthmanicHafs',
      fontWeight: FontWeight.w400,
      fontSize: useIndoPak
          ? settings.arabicFontSize * 1.08
          : settings.arabicFontSize,
      height: useIndoPak ? 1.85 : 2.0,
      color: widget.colors.textStrong,
    );

    final transManager = context.watch<TranslationManagerProvider>();
    final resolvedText = resolveVerseTranslationText(
      context: context,
      verseKey: widget.verseKey,
      verse: widget.verse,
      settings: widget.settings,
      transManager: transManager,
      repository: widget.quranRepository,
    );
    final rawTranslation = resolvedText.isNotEmpty
        ? resolvedText
        : (widget.verse.thaiV3.isNotEmpty
            ? widget.verse.thaiV3
            : widget.verse.thaiV2);

    final effectiveLang = resolveEffectiveTranslationLanguage(
      context,
      settings: widget.settings,
      translationId: widget.settings.primaryTranslationId,
    );
    final thaiTextProtection = Provider.of<ThaiTextProtectionProvider>(context);
    final translation = effectiveLang == 'th'
        ? thaiTextProtection.protect(rawTranslation)
        : rawTranslation;
    final translationStyle = getTranslationTextStyle(
      context,
      fontSize: widget.settings.translationFontSize,
      height: 1.5,
      color: widget.colors.foreground,
      translationId: widget.settings.primaryTranslationId,
    );

    return Material(
      color: widget.isHighlighted
          ? widget.colors.primaryLight.withValues(alpha: 0.64)
          : widget.colors.surface.withValues(alpha: 0.42),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.isHighlighted
                  ? widget.colors.primary.withValues(alpha: 0.32)
                  : widget.colors.borderSoft.withValues(alpha: 0.68),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.verseKey,
                      textAlign: TextAlign.left,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: widget.colors.primary.withValues(alpha: 0.78),
                      ),
                    ),
                  ),
                  _VerseActionMenu(
                    colors: widget.colors,
                    isAudioPlaying: widget.isAudioPlaying,
                    isAudioLoading: widget.isAudioLoading,
                    bookmarked: widget.bookmarked,
                    favorited: widget.favorited,
                    onPlay: widget.onPlay,
                    onBookmark: widget.onBookmark,
                    onFavorite: widget.onFavorite,
                    onShare: () {
                      final isThai = widget.settings.languageCode == 'th';
                      final sName = surahDisplayName(
                        widget.verse.surahId,
                        isThai: isThai,
                      );
                      final shortTafsir = switch (effectiveLang) {
                        'ms' => (widget.verse.shortTafsirId?.trim().isNotEmpty == true)
                            ? widget.verse.shortTafsirId
                            : (widget.verse.shortTafsirEn ?? widget.verse.shortTafsir),
                        'en' => (widget.verse.shortTafsirEn?.trim().isNotEmpty == true)
                            ? widget.verse.shortTafsirEn
                            : widget.verse.shortTafsir,
                        _ => widget.verse.shortTafsir,
                      };
                      final shortTafsirSource = switch (effectiveLang) {
                        'ms' => widget.verse.shortTafsirSourceId ??
                            widget.verse.shortTafsirSourceEn ??
                            widget.verse.shortTafsirSource,
                        'en' => widget.verse.shortTafsirSourceEn ??
                            widget.verse.shortTafsirSource,
                        _ => widget.verse.shortTafsirSource,
                      };
                      final footnoteEntry = FootnoteService().getEntry(
                        widget.verseKey,
                        widget.settings.primaryTranslationId,
                      );
                      final translationLabel = resolveTranslationShareLabel(
                        widget.settings.primaryTranslationId,
                        transManager: transManager,
                      );
                      VerseShareSheet.show(
                        context,
                        surahId: widget.verse.surahId,
                        verseId: widget.verse.id,
                        surahName: sName,
                        arabicText: widget.verse.arabic,
                        translationText: rawTranslation,
                        translationId: widget.settings.primaryTranslationId,
                        translationLabel: translationLabel,
                        shortTafsir: shortTafsir,
                        shortTafsirSource: shortTafsirSource,
                        footnotes: footnoteEntry?.footnotes,
                        annotatedTranslationText: footnoteEntry?.annotated,
                        repository: widget.quranRepository,
                        isThai: isThai,
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FutureBuilder<String>(
                future: _arabicTextFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Align(
                      alignment: Alignment.centerRight,
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: widget.colors.primary,
                        ),
                      ),
                    );
                  }
                  final text = snapshot.data ?? '';
                  final sId = int.tryParse(widget.verse.surahId) ?? 1;
                  final vId = int.tryParse(widget.verse.id) ?? 1;
                  if (useTajweed) {
                    final tajweedText = TajweedService.getVerse(sId, vId);
                    if (tajweedText != null && tajweedText.isNotEmpty) {
                      return Directionality(
                        textDirection: TextDirection.rtl,
                        child: TajweedText(
                          text: tajweedText,
                          fontSize: arabicStyle.fontSize ?? 26.0,
                          verseNumber: widget.verse.id,
                          textColor: arabicStyle.color,
                          height: arabicStyle.height ?? 2.0,
                        ),
                      );
                    }
                  }
                  final indoPakText = useIndoPak
                      ? IndoPakTextService.instance.getVerseText(sId, vId)
                      : null;
                  final cleanArabicText =
                      (indoPakText != null && indoPakText.isNotEmpty)
                          ? '${indoPakText.trim()} ${toArabicDigits(widget.verse.id)}'
                          : formatArabicAyahText(
                              text,
                              verseNumber: widget.verse.id,
                            );
                  return Directionality(
                    textDirection: TextDirection.rtl,
                    child: RichText(
                      locale: const Locale('ar'),
                      textAlign: TextAlign.right,
                      text: TextSpan(
                        style: arabicStyle,
                        children: [TextSpan(text: cleanArabicText)],
                      ),
                    ),
                  );
                },
              ),
              if (settings.showTransliteration) ...[
                const SizedBox(height: 10),
                VerseTransliterationLine(
                  verseKey: widget.verseKey,
                  fontSize: (widget.settings.translationFontSize - 0.5)
                      .clamp(13.0, 18.0),
                ),
              ],
              if (settings.showWordByWord) ...[
                const SizedBox(height: 12),
                WordByWordView(
                  verseKey: widget.verseKey,
                  isDarkMode: isDark,
                ),
              ],
              const SizedBox(height: 16),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  translation,
                  textAlign: TextAlign.left,
                  style: translationStyle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VerseActionMenu extends StatelessWidget {
  final AppThemeColors colors;
  final bool isAudioPlaying;
  final bool isAudioLoading;
  final bool bookmarked;
  final bool favorited;
  final VoidCallback onPlay;
  final VoidCallback onBookmark;
  final VoidCallback onFavorite;
  final VoidCallback onShare;

  const _VerseActionMenu({
    required this.colors,
    required this.isAudioPlaying,
    required this.isAudioLoading,
    required this.bookmarked,
    required this.favorited,
    required this.onPlay,
    required this.onBookmark,
    required this.onFavorite,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final isThai = context.watch<SettingsProvider>().isThai;
    return PopupMenuButton<String>(
      tooltip: isThai ? 'ตัวเลือกอายะฮฺ' : 'Verse actions',
      icon: isAudioLoading
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.primary,
              ),
            )
          : Icon(
              Icons.more_horiz_rounded,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      onSelected: (value) {
        if (value == 'play') {
          onPlay();
        } else if (value == 'bookmark') {
          onBookmark();
        } else if (value == 'favorite') {
          onFavorite();
        } else if (value == 'share') {
          onShare();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'play',
          child: _VerseActionMenuItem(
            icon: isAudioPlaying
                ? Icons.pause_circle_filled_rounded
                : Icons.play_circle_fill_rounded,
            label: isThai
                ? (isAudioPlaying ? 'หยุดเสียง' : 'ฟังอายะฮฺ')
                : (isAudioPlaying ? 'Pause verse' : 'Play verse'),
            colors: colors,
          ),
        ),
        PopupMenuItem(
          value: 'bookmark',
          child: _VerseActionMenuItem(
            icon: bookmarked ? Icons.bookmark_rounded : Icons.bookmark_border,
            label: isThai
                ? (bookmarked ? 'ลบบุ๊กมาร์ก' : 'บุ๊กมาร์ก')
                : (bookmarked ? 'Remove bookmark' : 'Bookmark'),
            colors: colors,
          ),
        ),
        PopupMenuItem(
          value: 'favorite',
          child: _VerseActionMenuItem(
            icon: favorited
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            label: isThai
                ? (favorited ? 'ลบรายการโปรด' : 'บันทึกตะดับบุร / ถูกใจ')
                : (favorited ? 'Remove favorite' : 'Favorite'),
            colors: colors,
          ),
        ),
        PopupMenuItem(
          value: 'share',
          child: _VerseActionMenuItem(
            icon: Icons.share_outlined,
            label: isThai ? 'แชร์' : 'Share',
            colors: colors,
          ),
        ),
      ],
    );
  }
}

class _VerseActionMenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final AppThemeColors colors;

  const _VerseActionMenuItem({
    required this.icon,
    required this.label,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: colors.primary),
        const SizedBox(width: 12),
        Text(
          label,
          style: GoogleFonts.notoSansThai(
            color: colors.textStrong,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _MushafVerseDetailSheet extends StatefulWidget {
  final String verseKey;
  final String surahId;
  final String verseId;
  final int pageNumber;
  final String arabicText;
  final String translationText;
  final String? shortTafsir;
  final bool isBookmarked;
  final QuranRepository quranRepository;
  final QuranFoundationRepository foundationRepository;
  final Future<void> Function() onToggleBookmark;
  final VoidCallback onPlayAudio;
  final VoidCallback onOpenTadabbur;
  final VoidCallback onOpenMeaning;

  const _MushafVerseDetailSheet({
    required this.verseKey,
    required this.surahId,
    required this.verseId,
    required this.pageNumber,
    required this.arabicText,
    required this.translationText,
    this.shortTafsir,
    required this.isBookmarked,
    required this.quranRepository,
    required this.foundationRepository,
    required this.onToggleBookmark,
    required this.onPlayAudio,
    required this.onOpenTadabbur,
    required this.onOpenMeaning,
  });

  @override
  State<_MushafVerseDetailSheet> createState() => _MushafVerseDetailSheetState();
}

class _MushafVerseDetailSheetState extends State<_MushafVerseDetailSheet> {
  late bool _bookmarked;
  bool _showWbw = false;
  late String _arabicText;

  @override
  void initState() {
    super.initState();
    _bookmarked = widget.isBookmarked;
    _arabicText = widget.arabicText.trim();
    if (_arabicText.isEmpty) {
      _loadArabic();
    }
  }

  Future<void> _loadArabic() async {
    try {
      final fetched = await widget.quranRepository.fetchArabicVerse(
        widget.surahId,
        widget.verseId,
      );
      if (mounted && fetched.trim().isNotEmpty) {
        setState(() => _arabicText = fetched.trim());
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final colors = settings.getAppColors();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isThai = settings.isThai;
    final audioProvider = context.watch<MushafAudioProvider>();
    final isModalVerseCurrent =
        audioProvider.currentVerseKey == widget.verseKey;
    final isAudioLoading =
        audioProvider.isLoading && isModalVerseCurrent;
    final isAudioPlaying =
        audioProvider.isPlaying && isModalVerseCurrent;

    final surahName = surahDisplayName(widget.surahId.toString(), isThai: isThai);
    final surahArName = offlineSurahNamesAr[widget.surahId] ?? '';

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border.all(color: colors.borderSoft, width: 1.0),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.borderSoft,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colors.borderSoft),
                    ),
                    child: Text(
                      '${widget.surahId}:${widget.verseId}',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isThai ? 'ซูเราะฮฺ $surahName' : 'Surah $surahName',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: colors.textStrong,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          isThai ? 'หน้า ${widget.pageNumber}' : 'Page ${widget.pageNumber}',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 12,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (surahArName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        sanitizeUthmanicText(surahArName),
                        textDirection: TextDirection.rtl,
                        locale: const Locale('ar'),
                        style: TextStyle(
                          fontFamily: 'UthmanicHafs',
                          fontWeight: FontWeight.w400,
                          fontSize: 18,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: isThai ? 'แชร์' : 'Share',
                    icon: Icon(Icons.share_outlined, color: colors.primary),
                    onPressed: () {
                      final transManager =
                          context.read<TranslationManagerProvider>();
                      final verse = widget.quranRepository.getVerse(
                        widget.surahId,
                        widget.verseId,
                      );
                      final effectiveLang = resolveEffectiveTranslationLanguage(
                        context,
                        settings: settings,
                        transManager: transManager,
                        translationId: settings.primaryTranslationId,
                      );
                      final shortTafsirSource = verse == null
                          ? null
                          : switch (effectiveLang) {
                              'ms' => verse.shortTafsirSourceId ??
                                  verse.shortTafsirSourceEn ??
                                  verse.shortTafsirSource,
                              'en' => verse.shortTafsirSourceEn ??
                                  verse.shortTafsirSource,
                              _ => verse.shortTafsirSource,
                            };
                      final footnoteEntry = FootnoteService().getEntry(
                        widget.verseKey,
                        settings.primaryTranslationId,
                      );
                      final translationLabel = resolveTranslationShareLabel(
                        settings.primaryTranslationId,
                        transManager: transManager,
                      );
                      VerseShareSheet.show(
                        context,
                        surahId: widget.surahId,
                        verseId: widget.verseId,
                        surahName: surahName,
                        arabicText: _arabicText,
                        translationText: stripInvisibleShareChars(
                          widget.translationText,
                        ),
                        translationId: settings.primaryTranslationId,
                        translationLabel: translationLabel,
                        shortTafsir: widget.shortTafsir,
                        shortTafsirSource: shortTafsirSource,
                        footnotes: footnoteEntry?.footnotes,
                        annotatedTranslationText: footnoteEntry?.annotated,
                        repository: widget.quranRepository,
                        isThai: isThai,
                      );
                    },
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: colors.textMuted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.borderSoft),
            // Scrollable Content
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Arabic Box
                    if (_arabicText.isNotEmpty)
                      Builder(
                        builder: (context) {
                          final mushafProv =
                              context.watch<MushafReadingProvider>();
                          final useIndoPak =
                              mushafProv.displayMushafId == 6 ||
                              settings.arabicFontFamily == 'IndoPak';
                          if (useIndoPak &&
                              !IndoPakTextService.instance.isLoaded) {
                            unawaited(
                              IndoPakTextService.instance.ensureLoaded().then((
                                _,
                              ) {
                                if (mounted) setState(() {});
                              }),
                            );
                          }
                          final sId = int.tryParse(widget.surahId) ?? 1;
                          final vId = int.tryParse(widget.verseId) ?? 1;
                          final indoPakText = useIndoPak
                              ? IndoPakTextService.instance.getVerseText(
                                  sId,
                                  vId,
                                )
                              : null;
                          final displayArabic =
                              (indoPakText != null && indoPakText.isNotEmpty)
                                  ? '${indoPakText.trim()} ${toArabicDigits(widget.verseId)}'
                                  : formatArabicAyahText(
                                      _arabicText,
                                      verseNumber: widget.verseId,
                                    );
                          return Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: colors.surfaceMuted,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radius,
                              ),
                              border: Border.all(color: colors.borderSoft),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Directionality(
                                  textDirection: TextDirection.rtl,
                                  child: Text(
                                    displayArabic,
                                    textAlign: TextAlign.right,
                                    locale: const Locale('ar'),
                                    style: TextStyle(
                                      fontFamily: useIndoPak
                                          ? 'IndoPakNastaleeq'
                                          : 'UthmanicHafs',
                                      fontWeight: FontWeight.w400,
                                      fontSize: useIndoPak ? 26 : 24,
                                      height: useIndoPak ? 1.85 : 2.0,
                                      color: colors.textStrong,
                                    ),
                                  ),
                                ),
                                if (settings.showTransliteration) ...[
                                  const SizedBox(height: 10),
                                  VerseTransliterationLine(
                                    verseKey: widget.verseKey,
                                    fontSize:
                                        (settings.translationFontSize - 0.5)
                                            .clamp(13.0, 18.0),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    if (_arabicText.isEmpty && settings.showTransliteration) ...[
                      const SizedBox(height: 8),
                      VerseTransliterationLine(
                        verseKey: widget.verseKey,
                        fontSize: (settings.translationFontSize - 0.5)
                            .clamp(13.0, 18.0),
                      ),
                    ],
                    if (_showWbw) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceMuted,
                          borderRadius: BorderRadius.circular(AppTheme.radius),
                          border: Border.all(color: colors.borderSoft),
                        ),
                        child: WordByWordView(
                          verseKey: widget.verseKey,
                          isDarkMode: isDark,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    // Translation Box
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: colors.borderSoft),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.translate_rounded, size: 14, color: colors.primary),
                              const SizedBox(width: 6),
                              Text(
                                isThai ? 'ความหมาย' : 'Translation',
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: colors.primary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            widget.translationText,
                            style: thaiReadingTextStyle(
                              settings.thaiFontFamily,
                              fontSize: 15,
                              height: 1.6,
                              color: colors.textStrong,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Dual-Source Tafsir Switcher (Al-Mukhtasar & Tazkirul Quran)
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: colors.borderSoft),
                      ),
                      child: TafsirViewer(
                        surahId: widget.surahId,
                        surahName: surahName,
                        verseId: widget.verseId,
                        shortTafsir: widget.shortTafsir,
                        isThai: isThai,
                        allowExpand: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: colors.borderSoft),
            // Action Buttons Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _buildCompactActionButton(
                        colors: colors,
                        isActive: isAudioPlaying || isAudioLoading,
                        activeBorderColor: colors.primary,
                        activeBackgroundColor:
                            colors.primary.withValues(alpha: 0.1),
                        icon: isAudioLoading
                            ? Icons.hourglass_top_rounded
                            : (isAudioPlaying
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_fill_rounded),
                        iconColor: colors.primary,
                        label: isAudioLoading
                            ? (isThai ? 'กำลังโหลด' : 'Loading')
                            : (isAudioPlaying
                                ? (isThai ? 'หยุดเสียง' : 'Pause')
                                : (isThai ? 'ฟังเสียง' : 'Listen')),
                        labelColor: colors.textStrong,
                        onPressed: widget.onPlayAudio,
                      ),
                      const SizedBox(width: 6),
                      _buildCompactActionButton(
                        colors: colors,
                        isActive: _showWbw,
                        activeBorderColor: colors.primary,
                        activeBackgroundColor:
                            colors.primary.withValues(alpha: 0.1),
                        icon: Icons.translate_rounded,
                        iconColor:
                            _showWbw ? colors.primary : colors.textMuted,
                        label: isThai ? 'คำต่อคำ' : 'WBW',
                        labelColor:
                            _showWbw ? colors.primary : colors.textStrong,
                        onPressed: () => setState(() => _showWbw = !_showWbw),
                      ),
                      const SizedBox(width: 6),
                      _buildCompactActionButton(
                        colors: colors,
                        isActive: _bookmarked,
                        activeBorderColor: const Color(0xFFD97706),
                        activeBackgroundColor:
                            const Color(0xFFD97706).withValues(alpha: 0.1),
                        icon: _bookmarked
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        iconColor: _bookmarked
                            ? const Color(0xFFD97706)
                            : colors.textMuted,
                        label: _bookmarked
                            ? (isThai ? 'คั่นแล้ว' : 'Saved')
                            : (isThai ? 'คั่นอายะฮฺ' : 'Bookmark'),
                        labelColor: colors.textStrong,
                        onPressed: () {
                          setState(() => _bookmarked = !_bookmarked);
                          widget.onToggleBookmark();
                        },
                      ),
                      const SizedBox(width: 6),
                      _buildCompactActionButton(
                        colors: colors,
                        isActive: false,
                        activeBorderColor: colors.primary,
                        activeBackgroundColor: colors.surfaceMuted,
                        icon: Icons.edit_note_rounded,
                        iconColor: colors.primary,
                        label: isThai ? 'บันทึก' : 'Notes',
                        labelColor: colors.textStrong,
                        onPressed: widget.onOpenTadabbur,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Primary CTA: Open in Meaning Reader
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.textInverse,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: widget.onOpenMeaning,
                      icon: const Icon(Icons.menu_book_rounded, size: 18),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          isThai
                              ? 'เปิดอ่านในฉบับความหมาย (Meaning Reader)'
                              : 'Open in Meaning Reader',
                          maxLines: 1,
                          softWrap: false,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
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

  Widget _buildCompactActionButton({
    required AppThemeColors colors,
    required bool isActive,
    required Color activeBorderColor,
    required Color activeBackgroundColor,
    required IconData icon,
    required Color iconColor,
    required String label,
    required Color labelColor,
    required VoidCallback onPressed,
  }) {
    return Expanded(
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: isActive ? activeBackgroundColor : colors.surfaceMuted,
          side: BorderSide(
            color: isActive ? activeBorderColor : colors.borderSoft,
          ),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: iconColor),
            const SizedBox(width: 3),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: labelColor,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
