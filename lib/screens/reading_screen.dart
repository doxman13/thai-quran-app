import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../providers/progress_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/mushaf_audio_provider.dart';
import '../providers/local_reading_provider.dart';
import '../providers/translation_manager_provider.dart';
import '../providers/thai_text_protection_provider.dart';
import '../models/mushaf_models.dart';
import '../models/verse.dart';
import '../widgets/verse_card.dart';
import '../data/quran_repository.dart';
import '../data/quran_foundation_repository.dart';
import '../data/offline_surah_names.dart';
import '../services/indopak_text_service.dart';
import '../services/offline_quran_database_service.dart';
import '../services/remote_content_service.dart';
import '../services/tajweed_service.dart';
import '../theme/app_theme.dart';
import '../theme/arabic_reading_typography.dart';
import '../theme/thai_reading_typography.dart';
import '../shared/shared.dart';
import '../widgets/reading_typography_pickers.dart';
import '../widgets/reciter_picker_sheet.dart';
import '../widgets/audio_playback_settings_sheet.dart';
import '../widgets/translation_download_dialog.dart';
import '../widgets/transliteration_guide_sheet.dart';

/// Returns `-1` to jump to the previous Surah or `1` to advance to the next
/// Surah only when a horizontal overscroll at the root `PageView` crosses
/// [threshold] past the first or last verse. Vertical and nested scroll
/// notifications always return `0`.
@visibleForTesting
int detectHorizontalSurahOverscrollDirection(
  ScrollNotification notification, {
  required int currentIndex,
  required int verseCount,
  double threshold = 30.0,
}) {
  if (notification is! OverscrollNotification) return 0;
  if (notification.depth != 0 ||
      notification.metrics.axis != Axis.horizontal) {
    return 0;
  }
  if (notification.overscroll < -threshold && currentIndex == 0) {
    return -1;
  }
  if (notification.overscroll > threshold &&
      verseCount > 0 &&
      currentIndex >= verseCount - 1) {
    return 1;
  }
  return 0;
}

class ReadingScreen extends StatefulWidget {
  final QuranRepository repository;
  final QuranFoundationRepository? foundationRepository;
  final String? initialSurah;
  final int? initialVerseIndex;
  final String? initialVerseId;
  final bool openSettingsPanel;
  final bool saveToFreeReadOnly;
  final String? goalProfileId;

  const ReadingScreen({
    super.key,
    required this.repository,
    this.foundationRepository,
    this.initialSurah,
    this.initialVerseIndex,
    this.initialVerseId,
    this.openSettingsPanel = false,
    this.saveToFreeReadOnly = false,
    this.goalProfileId,
  });

  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen> {
  static const Set<int> _medinanSurahs = {
    2, 3, 4, 5, 8, 9, 13, 22, 24, 33, 47, 48, 49,
    57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 76, 98, 110,
  };

  List<Verse> verses = [];
  String _currentSurah = '1';
  bool _isLoading = true;
  bool _isMenuVisible = true;
  bool _hasIntroPage = false;
  int _currentPageIndex = 0;

  bool get _isOnIntroPage => _hasIntroPage && _currentPageIndex == 0;
  int get _introOffset => _hasIntroPage ? 1 : 0;
  int _pageIndexForVerseIndex(int verseIndex) => _introOffset + verseIndex;
  int? _verseIndexForPageIndex(int pageIndex) {
    if (_hasIntroPage && pageIndex == 0) return null;
    final idx = pageIndex - _introOffset;
    if (idx < 0 || idx >= verses.length) return null;
    return idx;
  }
  Map<int, Map<int, _ThaiThemeSection>> _themeSectionsBySurah = {};
  Map<String, _SurahObjective> _surahObjectives = {};
  Map<String, _SurahObjective> _surahObjectivesEn = {};
  late final PageController _versePageController;
  late final VerseCardController _verseCardController;
  bool _isProgrammaticPageMove = false;
  bool _isSurahTransitionInFlight = false;
  Timer? _menuAutoHideTimer;
  DateTime? _lastSurahSwitchTime;
  MushafAudioProvider? _audioProviderListenerRef;
  String? _lastSyncedAudioVerseKey;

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

  @override
  void initState() {
    super.initState();
    _verseCardController = VerseCardController();
    _versePageController = PageController();
    _initData();

    _startAutoHideTimer();

    // Enable Wakelock if keepAwake setting is true
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final settings = Provider.of<SettingsProvider>(context, listen: false);
    if (settings.arabicFontFamily == 'IndoPak') {
      unawaited(IndoPakTextService.instance.ensureLoaded());
    }
        if (settings.keepAwake) {
          WakelockPlus.enable();
        }
        if (settings.arabicFontFamily == 'IndoPak') {
          unawaited(IndoPakTextService.instance.ensureLoaded());
        }
        final transManager = Provider.of<TranslationManagerProvider>(context, listen: false);
        if (settings.primaryTranslationId.isNotEmpty) {
          transManager.loadTranslationIntoCache(settings.primaryTranslationId);
        }
        if (settings.secondaryTranslationId != null && settings.secondaryTranslationId!.isNotEmpty) {
          transManager.loadTranslationIntoCache(settings.secondaryTranslationId);
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final audioProv = Provider.of<MushafAudioProvider>(context, listen: false);
    if (!identical(_audioProviderListenerRef, audioProv)) {
      _audioProviderListenerRef?.removeListener(_handleAudioVerseChanged);
      _audioProviderListenerRef = audioProv;
      _audioProviderListenerRef!.addListener(_handleAudioVerseChanged);
    }
  }

  void _handleAudioVerseChanged() {
    if (!mounted) return;
    final key = _audioProviderListenerRef?.currentVerseKey;
    if (key == null) {
      _lastSyncedAudioVerseKey = null;
      return;
    }
    if (key == _lastSyncedAudioVerseKey || verses.isEmpty) return;
    _lastSyncedAudioVerseKey = key;

    final targetIndex = verses.indexWhere((v) => '${v.surahId}:${v.id}' == key);
    if (targetIndex == -1) return;
    final progress = Provider.of<ProgressProvider>(context, listen: false);
    if (progress.lastVerseIndex == targetIndex &&
        _currentPageIndex == _pageIndexForVerseIndex(targetIndex)) {
      return;
    }
    unawaited(_goToVerseIndex(targetIndex, stopAudio: false));
  }

  @override
  void dispose() {
    _audioProviderListenerRef?.removeListener(_handleAudioVerseChanged);
    _verseCardController.dispose();
    _versePageController.dispose();
    _menuAutoHideTimer?.cancel();
    WakelockPlus.disable();
    super.dispose();
  }

  Map<String, String>? _currentReadingResult() {
    if (verses.isEmpty) return null;
    final provider = Provider.of<ProgressProvider>(context, listen: false);
    final localReading = Provider.of<LocalReadingProvider>(
      context,
      listen: false,
    );
    final progressProfile = _progressProfile(localReading);
    final index = provider.lastVerseIndex.clamp(0, verses.length - 1);
    final verse = verses[index];
    return {
      'surahId': verse.surahId,
      'verseId': verse.id,
      if (progressProfile != null) 'profileId': progressProfile.id,
    };
  }

  void _closeReader() {
    Navigator.pop(context, _currentReadingResult());
  }

  Future<void> _initData() async {
    TajweedService.load();
    unawaited(
      Future.wait([
        _loadThemeSections(),
        _loadSurahObjectives(),
      ]).then((_) {
        if (mounted) setState(() {});
      }),
    );
    await widget.repository.init();
    if (!mounted) return;

    if (widget.initialSurah != null) {
      _loadSurah(
        widget.initialSurah!,
        jumpToIndex: widget.initialVerseIndex ?? 0,
        jumpToVerseId: widget.initialVerseId,
      );

      if (widget.openSettingsPanel) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _showSettingsSheet();
        });
      }
    } else {
      final localReading = Provider.of<LocalReadingProvider>(
        context,
        listen: false,
      );
      final progressProfile = _progressProfile(localReading);
      if (progressProfile != null) {
        _loadSurah(
          progressProfile.current.surahId,
          jumpToVerseId: progressProfile.current.verseId,
        );
        return;
      }

      final provider = Provider.of<ProgressProvider>(context, listen: false);
      while (!provider.isInitialized) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      if (!mounted) return;
      _loadSurah(provider.currentSurahId, jumpToIndex: provider.lastVerseIndex);
    }
  }

  Future<void> _loadThemeSections() async {
    try {
      final jsonString = await RemoteContentService.instance.loadString(
        contentKey: RemoteContentKey.quranThemes,
        bundledAssetPath: 'assets/qul_ayah_themes.json',
      );
      final decoded = jsonDecode(jsonString);
      if (decoded is! List) return;

      final sectionsBySurah = <int, Map<int, _ThaiThemeSection>>{};
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;

        final surah = _parseFlexibleInt(item['surah']);
        final ayahFrom = _parseFlexibleInt(item['ayah_from']);
        final ayahTo = _parseFlexibleInt(item['ayah_to']);
        final titleTh = item['title_th']?.toString().trim();
        final titleEn = item['title_en']?.toString().trim();
        final titleMs = item['title_ms']?.toString().trim();
        final descTh = item['theme_th']?.toString().trim();
        final descEn = item['theme_en']?.toString().trim();
        final descMs = item['theme_ms']?.toString().trim();

        if (surah == null ||
            ayahFrom == null ||
            ayahTo == null ||
            titleTh == null ||
            titleTh.isEmpty) {
          continue;
        }

        final verseRange = '$ayahFrom-$ayahTo';
        sectionsBySurah.putIfAbsent(surah, () => {})[ayahFrom] =
            _ThaiThemeSection(
              titleTh: titleTh,
              titleEn: titleEn,
              titleMs: titleMs,
              descriptionTh: descTh,
              descriptionEn: descEn,
              descriptionMs: descMs,
              verseRange: verseRange,
            );
      }

      _themeSectionsBySurah = sectionsBySurah;
    } catch (error) {
      debugPrint('Unable to load QUL Quran theme sections: $error');
    }
  }

  Future<void> _loadSurahObjectives() async {
    try {
      final jsonString = await rootBundle.loadString(
        'assets/surah_summary_th_exact.json',
      );
      final decoded = jsonDecode(jsonString);
      if (decoded is! Map<String, dynamic>) return;

      final objectives = <String, _SurahObjective>{};
      decoded.forEach((surahId, value) {
        if (value is! Map<String, dynamic>) return;

        final text = value['text']?.toString().trim();
        final source = value['source']?.toString().trim();
        if (text == null || text.isEmpty || source == null || source.isEmpty) {
          return;
        }

        objectives[surahId] = _SurahObjective(text: text, source: source);
      });

      _surahObjectives = objectives;
    } catch (error) {
      debugPrint('Unable to load Thai surah objectives: $error');
    }

    try {
      final jsonStringEn = await rootBundle.loadString(
        'assets/surah_summary_en_exact.json',
      );
      final decodedEn = jsonDecode(jsonStringEn);
      if (decodedEn is! Map<String, dynamic>) return;

      final objectivesEn = <String, _SurahObjective>{};
      decodedEn.forEach((surahId, value) {
        if (value is! Map<String, dynamic>) return;

        final text = value['text']?.toString().trim();
        final source = value['source']?.toString().trim();
        if (text == null || text.isEmpty || source == null || source.isEmpty) {
          return;
        }

        objectivesEn[surahId] = _SurahObjective(text: text, source: source);
      });

      _surahObjectivesEn = objectivesEn;
    } catch (error) {
      debugPrint('Unable to load English surah objectives: $error');
    }
  }

  String _primaryTranslationLang(BuildContext context, {bool listen = false}) {
    final settings = Provider.of<SettingsProvider>(context, listen: listen);
    final transManager =
        Provider.of<TranslationManagerProvider>(context, listen: false);
    return resolveEffectiveTranslationLanguage(
      context,
      settings: settings,
      transManager: transManager,
    );
  }

  bool _isNonThaiPrimary(BuildContext context, {bool listen = false}) {
    return _primaryTranslationLang(context, listen: listen) != 'th';
  }

  int? _parseFlexibleInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '');
  }

  _ThaiThemeSection? _getActiveTheme(int verseNumber) {
    final surah = int.tryParse(_currentSurah);
    if (surah == null) return null;

    final themes = _themeSectionsBySurah[surah];
    if (themes == null || themes.isEmpty) return null;

    int activeStartVerse = -1;
    for (final startVerse in themes.keys) {
      if (startVerse <= verseNumber && startVerse > activeStartVerse) {
        activeStartVerse = startVerse;
      }
    }

    if (activeStartVerse == -1) return null;
    final activeTheme = themes[activeStartVerse]!;

    // Ensure verseNumber is within the end verse of this theme
    final rangeParts = activeTheme.verseRange.split('-');
    if (rangeParts.isNotEmpty) {
      final endVerseStr = rangeParts.length > 1 ? rangeParts[1] : rangeParts[0];
      final endVerse =
          int.tryParse(endVerseStr.trim().replaceAll(RegExp(r'[^0-9]'), '')) ??
          9999;
      if (verseNumber > endVerse) return null;
    }

    return activeTheme;
  }

  bool shouldShowHeader(int verseNumber) {
    return _getActiveTheme(verseNumber) != null;
  }

  String getHeaderTitle(BuildContext context, int verseNumber) {
    final section = _getActiveTheme(verseNumber);
    if (section == null) return '';
    final transLang = _primaryTranslationLang(context);

    String themeText;
    if (transLang == 'ms' && section.titleMs != null && section.titleMs!.isNotEmpty) {
      themeText = section.titleMs!;
    } else if (transLang != 'th' && section.titleEn != null && section.titleEn!.isNotEmpty) {
      themeText = section.titleEn!;
    } else {
      themeText = section.titleTh;
    }

    final protectedTheme = transLang == 'th'
        ? Provider.of<ThaiTextProtectionProvider>(
            context,
            listen: false,
          ).protect(themeText)
        : themeText;
    final ayahLabel = transLang == 'th'
        ? 'อายะฮฺ'
        : (transLang == 'ms' ? 'Ayat' : 'Ayah');
    return '$protectedTheme ($ayahLabel ${section.verseRange})';
  }

  Future<void> _loadSurah(
    String surahId, {
    int jumpToIndex = 0,
    String? jumpToVerseId,
    bool skipIntroIfFirstVerse = false,
  }) async {
    _verseCardController.stopAudio?.call();
    final provider = Provider.of<ProgressProvider>(context, listen: false);
    final localReading = Provider.of<LocalReadingProvider>(
      context,
      listen: false,
    );
    provider.setChangingSurah(true); // Disable listener

    setState(() {
      _isLoading = true;
      _currentSurah = surahId;
    });

    provider.setCurrentSurah(surahId);

    final settings = Provider.of<SettingsProvider>(context, listen: false);
    if (settings.arabicFontFamily == 'IndoPak') {
      unawaited(IndoPakTextService.instance.ensureLoaded());
    }
    final surahNum = int.tryParse(surahId);
    if (surahNum != null &&
        (settings.showWordByWord || settings.showTransliteration)) {
      unawaited(OfflineQuranDatabaseService.getSurahWords(surahNum));
    }

    final allSurahVerses = widget.repository.getSurahVerses(surahId);
    final progressProfile = _progressProfile(localReading);
    final requestedVerseId =
        jumpToVerseId ??
        _defaultVisibleVerseIdForSurah(surahId, progressProfile) ??
        ((jumpToIndex >= 0 && jumpToIndex < allSurahVerses.length)
            ? allSurahVerses[jumpToIndex].id
            : allSurahVerses.firstOrNull?.id ?? '1');

    if (!widget.saveToFreeReadOnly) {
      await localReading.switchToFreeReadIfOutside(surahId, requestedVerseId);
    }
    if (!mounted) return;

    final loadedVerses = _visibleVersesForActiveProfile(
      surahId,
      allSurahVerses,
    );
    final targetIndex = jumpToVerseId == null
        ? loadedVerses.indexWhere((verse) => verse.id == requestedVerseId)
        : loadedVerses.indexWhere((verse) => verse.id == jumpToVerseId);
    final safeTargetIndex = targetIndex < 0
        ? 0
        : targetIndex.clamp(
            0,
            loadedVerses.isEmpty ? 0 : loadedVerses.length - 1,
          );
    final hasIntroPage =
        loadedVerses.isNotEmpty && loadedVerses.first.id == '1';
    final targetPageIndex =
        (safeTargetIndex == 0 && hasIntroPage && !skipIntroIfFirstVerse)
            ? 0
            : (hasIntroPage ? 1 : 0) + safeTargetIndex;
    provider.setTotalVerses(loadedVerses.length);

    setState(() {
      verses = loadedVerses;
      _hasIntroPage = hasIntroPage;
      _currentPageIndex = targetPageIndex;
      _isLoading = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 150), () {
        if (!mounted || verses.isEmpty) return;
        _isProgrammaticPageMove = true;
        if (_versePageController.hasClients) {
          _versePageController.jumpToPage(targetPageIndex);
        }
        _isProgrammaticPageMove = false;
        provider.setVerseIndexAndScroll(safeTargetIndex);
        // Safely re-enable listener after jump finishes
        Future.delayed(const Duration(milliseconds: 420), () {
          provider.setChangingSurah(false);
        });
      });
    });
  }

  List<Verse> _visibleVersesForActiveProfile(
    String surahId,
    List<Verse> allSurahVerses,
  ) {
    final localReading = Provider.of<LocalReadingProvider>(
      context,
      listen: false,
    );
    final profile = _progressProfile(localReading);
    if (profile == null ||
        profile.target == null ||
        isFreeReadProfile(profile)) {
      return allSurahVerses;
    }

    final visible = allSurahVerses
        .where(
          (verse) => localReading.isVerseInsideProfile(
            profile,
            verse.surahId,
            verse.id,
          ),
        )
        .toList();
    return visible.isEmpty ? allSurahVerses : visible;
  }

  String? _defaultVisibleVerseIdForSurah(
    String surahId,
    LocalReadingProfile? profile,
  ) {
    if (profile == null ||
        profile.target == null ||
        isFreeReadProfile(profile)) {
      return null;
    }

    final surah = int.tryParse(surahId);
    final startSurah = int.tryParse(profile.start.surahId);
    final targetSurah = int.tryParse(profile.target!.surahId);
    if (surah == null || startSurah == null || targetSurah == null) {
      return null;
    }
    if (surah < startSurah || surah > targetSurah) return null;
    if (surah == startSurah) return profile.start.verseId;
    return '1';
  }

  bool _activeProfileHasVisibleVersesInSurah(String surahId) {
    final allVerses = widget.repository.getSurahVerses(surahId);
    if (allVerses.isEmpty) return false;

    final localReading = Provider.of<LocalReadingProvider>(
      context,
      listen: false,
    );
    final profile = _progressProfile(localReading);
    if (profile == null ||
        profile.target == null ||
        isFreeReadProfile(profile)) {
      return true;
    }

    return allVerses.any(
      (verse) =>
          localReading.isVerseInsideProfile(profile, verse.surahId, verse.id),
    );
  }

  String? _adjacentVisibleSurahId(int direction) {
    final currentSurahInt = int.tryParse(_currentSurah);
    if (currentSurahInt == null || direction == 0) return null;

    var candidate = currentSurahInt + direction.sign;
    while (candidate >= 1 && candidate <= 114) {
      final surahId = candidate.toString();
      if (_activeProfileHasVisibleVersesInSurah(surahId)) return surahId;
      candidate += direction.sign;
    }
    return null;
  }

  void _scheduleAdjacentSurah(int direction) {
    if (_isSurahTransitionInFlight) return;
    _isSurahTransitionInFlight = true;
    _lastSurahSwitchTime = DateTime.now();
    Future.microtask(() {
      if (!mounted) {
        _isSurahTransitionInFlight = false;
        return;
      }
      _goToAdjacentSurah(direction, alreadyLocked: true);
    });
  }

  Future<void> _goToAdjacentSurah(
    int direction, {
    bool alreadyLocked = false,
  }) async {
    if (!alreadyLocked && _isSurahTransitionInFlight) return;
    _isSurahTransitionInFlight = true;
    try {
      final surahId = _adjacentVisibleSurahId(direction);
      if (surahId == null) return;

      final isThai = Provider.of<SettingsProvider>(context, listen: false).isThai;
      final targetVerses = _visibleVersesForActiveProfile(
        surahId,
        widget.repository.getSurahVerses(surahId),
      );
      final targetVerseId = direction.isNegative && targetVerses.isNotEmpty
          ? targetVerses.last.id
          : null;

      await _loadSurah(surahId, jumpToVerseId: targetVerseId);
      if (!mounted) return;

      final surahName = widget.repository.getSurahName(surahId, isThai: isThai);
      final ayahCount = widget.repository.getSurahVerses(surahId).length;
      final settings = Provider.of<SettingsProvider>(context, listen: false);
    if (settings.arabicFontFamily == 'IndoPak') {
      unawaited(IndoPakTextService.instance.ensureLoaded());
    }
      final isThaiLang = settings.languageCode == 'th';
      final cleanSurahName = surahName.replaceFirst(RegExp(r'^\d+\.\s*'), '');

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isThaiLang
                  ? 'ซูเราะฮฺ $surahId: $cleanSurahName - $ayahCount อายะฮฺ'
                  : 'Surah $surahId: $cleanSurahName - $ayahCount verses',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
    } finally {
      _isSurahTransitionInFlight = false;
    }
  }

  void _selectVerseIndex(int index) {
    _goToVerseIndex(index);
  }

  Future<void> _goToVerseIndex(int index, {bool stopAudio = true}) async {
    if (verses.isEmpty) return;
    if (stopAudio) {
      _verseCardController.stopAudio?.call();
    }
    final provider = Provider.of<ProgressProvider>(context, listen: false);
    final targetVerseIndex = index.clamp(0, verses.length - 1).toInt();
    final targetPageIndex = _pageIndexForVerseIndex(targetVerseIndex);

    _isProgrammaticPageMove = true;
    try {
      if (mounted && _currentPageIndex != targetPageIndex) {
        setState(() {
          _currentPageIndex = targetPageIndex;
        });
      }
      await provider.setVerseIndexAndScroll(targetVerseIndex);
      if (_versePageController.hasClients) {
        await _versePageController.animateToPage(
          targetPageIndex,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOutCubic,
        );
      }
    } finally {
      _isProgrammaticPageMove = false;
    }
  }

  Future<void> _goToIntroPage() async {
    if (!_hasIntroPage) return;
    _verseCardController.stopAudio?.call();
    final provider = Provider.of<ProgressProvider>(context, listen: false);

    _isProgrammaticPageMove = true;
    try {
      if (mounted && _currentPageIndex != 0) {
        setState(() {
          _currentPageIndex = 0;
        });
      }
      await provider.setVerseIndexAndScroll(0);
      if (_versePageController.hasClients) {
        await _versePageController.animateToPage(
          0,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOutCubic,
        );
      }
    } finally {
      _isProgrammaticPageMove = false;
    }
  }

  void _handleVersePageChanged(int index, ProgressProvider provider) {
    final audioActive =
        Provider.of<MushafAudioProvider>(context, listen: false)
            .hasActivePlayback;
    if (!_isProgrammaticPageMove && !audioActive) {
      _verseCardController.stopAudio?.call();
    }
    if (_isMenuVisible) {
      setState(() {
        _isMenuVisible = false;
      });
      _cancelAutoHideTimer();
    }
    if (_hasIntroPage && index == 0) {
      _verseCardController.updateState(
        isAudioPlaying: false,
        isAudioLoading: false,
        showTafsirBox: false,
        showAuditBox: false,
        hasTafsir: false,
      );
      if (!_isProgrammaticPageMove && !provider.isChangingSurah) {
        if (_currentPageIndex != 0) {
          setState(() {
            _currentPageIndex = 0;
          });
        }
        provider.setVerseIndexAndScroll(0);
      }
      return;
    }
    if (index >= _introOffset + verses.length) {
      _verseCardController.updateState(
        isAudioPlaying: false,
        isAudioLoading: false,
        showTafsirBox: false,
        showAuditBox: false,
        hasTafsir: false,
      );
      if (!_isProgrammaticPageMove &&
          !provider.isChangingSurah &&
          !_isSurahTransitionInFlight &&
          _adjacentVisibleSurahId(1) != null) {
        _scheduleAdjacentSurah(1);
      }
      return;
    }
    if (_isProgrammaticPageMove || provider.isChangingSurah) return;

    final verseIndex = index - _introOffset;
    final currentVerseIndex = provider.lastVerseIndex;
    final delta = verseIndex - currentVerseIndex;
    final targetVerseIndex = delta.abs() <= 1
        ? verseIndex
        : (currentVerseIndex + delta.sign).clamp(0, verses.length - 1).toInt();
    final targetPageIndex = _pageIndexForVerseIndex(targetVerseIndex);

    if (_currentPageIndex != targetPageIndex) {
      setState(() {
        _currentPageIndex = targetPageIndex;
      });
    }
    provider.setVerseIndexAndScroll(targetVerseIndex);
    if (targetPageIndex != index && _versePageController.hasClients) {
      _isProgrammaticPageMove = true;
      _versePageController
          .animateToPage(
            targetPageIndex,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeInOutCubic,
          )
          .whenComplete(() => _isProgrammaticPageMove = false);
    }
  }

  bool _handlePageViewScrollNotification(
    ScrollNotification notification,
    ProgressProvider provider,
  ) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.horizontal) {
      return false;
    }
    if (_isProgrammaticPageMove ||
        provider.isChangingSurah ||
        _isSurahTransitionInFlight) {
      return false;
    }

    final totalPages = verses.length + _introOffset;
    final direction = detectHorizontalSurahOverscrollDirection(
      notification,
      currentIndex: _currentPageIndex,
      verseCount: totalPages,
    );
    if (direction == 0) return false;

    final now = DateTime.now();
    if (_lastSurahSwitchTime != null &&
        now.difference(_lastSurahSwitchTime!) < const Duration(milliseconds: 900)) {
      return false;
    }
    if (_adjacentVisibleSurahId(direction) == null) return false;

    _lastSurahSwitchTime = now;
    _goToAdjacentSurah(direction);
    return true;
  }

  bool _handleVerseEdgeScroll(ScrollNotification notification, int index) {
    return false;
  }

  Widget _buildSurahIntroPage(SettingsProvider settings, bool isDark) {
    final colors = settings.getAppColors();
    final isThai = settings.languageCode == 'th';
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final isNonThaiObj = _isNonThaiPrimary(context);
    final objective =
        isNonThaiObj ? _surahObjectivesEn[_currentSurah] : _surahObjectives[_currentSurah];
    final objTitle =
        isNonThaiObj ? "Surah's Objective" : 'เป้าหมายหลักของซูเราะฮ์';
    final objSourceLabel = isNonThaiObj ? 'Source: ' : 'ที่มา: ';

    final surahNum = int.tryParse(_currentSurah) ?? 1;
    final isMedinan = _medinanSurahs.contains(surahNum);
    final verseCount = widget.repository.getSurahVerses(_currentSurah).length;
    final arabicName = offlineSurahNamesAr[_currentSurah] ?? '';
    final cleanName = widget.repository
        .getSurahName(_currentSurah, isThai: isThai)
        .replaceFirst(RegExp(r'^\d+\.\s*'), '');
    final revelationLabel = isMedinan
        ? (isThai ? 'มะดะนียะฮฺ' : 'Medinan')
        : (isThai ? 'มักกียะฮฺ' : 'Meccan');
    final metadataLine = isThai
        ? 'ซูเราะฮฺที่ $_currentSurah · $verseCount อายะฮฺ · $revelationLabel'
        : 'Surah $_currentSurah · $verseCount Verses · $revelationLabel';

    return LayoutBuilder(
      builder: (context, constraints) {
        final vPad = isLandscape ? 12.0 : 20.0;
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: 28, vertical: vPad),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - vPad * 2).clamp(
                0.0,
                double.infinity,
              ),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_currentSurah != '9') ...[
                      SvgPicture.asset(
                        'assets/Bismillah_Calligraphy6.svg',
                        height: isLandscape ? 42 : 52,
                        colorFilter: ColorFilter.mode(
                          colors.textStrong,
                          BlendMode.srcIn,
                        ),
                      ),
                      SizedBox(height: isLandscape ? 12 : 18),
                    ],
                    if (arabicName.isNotEmpty) ...[
                      Builder(
                        builder: (context) {
                          final scriptMode = resolveMeaningArabicScript(settings);
                          final isIndoPak =
                              scriptMode == ArabicScriptMode.indopak;
                          return Text(
                            arabicName,
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.center,
                            locale: const Locale('ar'),
                            style: TextStyle(
                              fontFamily: arabicFontFamilyForScript(scriptMode),
                              fontSize: isIndoPak
                                  ? (isLandscape ? 28 : 32)
                                  : (isLandscape ? 26 : 30),
                              height: isIndoPak ? 1.65 : 1.35,
                              color: colors.primary,
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      cleanName,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.notoSansThai(
                        fontSize: isLandscape ? 20 : 22,
                        fontWeight: FontWeight.w800,
                        color: colors.textStrong,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      metadataLine,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                      ),
                    ),
                    SizedBox(height: isLandscape ? 12 : 18),
                    Container(
                      width: 48,
                      height: 2,
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                    if (objective != null) ...[
                      SizedBox(height: isLandscape ? 12 : 18),
                      Text(
                        objTitle,
                        textAlign: TextAlign.center,
                        locale: isNonThaiObj ? null : const Locale('th', 'TH'),
                        style: GoogleFonts.notoSansThai(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        objective.text,
                        textAlign: TextAlign.center,
                        locale: isNonThaiObj ? null : const Locale('th', 'TH'),
                        style: isNonThaiObj
                            ? GoogleFonts.notoSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                height: 1.6,
                                color: colors.textStrong,
                              )
                            : thaiReadingTextStyle(
                                settings.thaiFontFamily,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                height: 1.6,
                                color: colors.textStrong,
                              ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$objSourceLabel${objective.source}',
                        textAlign: TextAlign.center,
                        locale: isNonThaiObj ? null : const Locale('th', 'TH'),
                        style: GoogleFonts.notoSansThai(
                          fontSize: 11,
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                    SizedBox(height: isLandscape ? 16 : 24),
                    FilledButton(
                      onPressed: () => _goToVerseIndex(0),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.textInverse,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                        elevation: 0,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isThai ? 'เริ่มอ่าน' : 'Start Reading',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.arrow_forward_rounded, size: 17),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFocusedVersePage({
    required int index,
    required ProgressProvider provider,
    required SettingsProvider settings,
    required bool isDark,
  }) {
    if (_hasIntroPage && index == 0) {
      return _buildSurahIntroPage(settings, isDark);
    }

    final verseIndex = _verseIndexForPageIndex(index);
    if (verseIndex == null) {
      return Center(
        child: CircularProgressIndicator(
          color: settings.getPrimaryColor(),
        ),
      );
    }

    final localReading = Provider.of<LocalReadingProvider>(
      context,
      listen: false,
    );
    final progressProfile = _progressProfile(localReading);
    final currentVerse = verses[verseIndex];
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    final card = VerseCard(
      key: ValueKey('${currentVerse.surahId}_${currentVerse.id}'),
      verse: currentVerse,
      repository: widget.repository,
      index: verseIndex,
      progressProfileId: progressProfile?.id,
      useExplicitProgressProfile: true,
      splitLandscape: isLandscape,
      controller: _verseCardController,
      onPlayFromVerse: () async {
        final audioProvider = context.read<MushafAudioProvider>();
        final mushafVerses = verses
            .map(
              (v) => MushafVerse(
                verseKey: '${v.surahId}:${v.id}',
                surahId: v.surahId,
                verseId: v.id,
                words: const [],
              ),
            )
            .toList(growable: false);
        _lastSyncedAudioVerseKey = '${currentVerse.surahId}:${currentVerse.id}';
        await audioProvider.playSurahVerses(
          verses: mushafVerses,
          startIndex: verseIndex,
        );
      },
    );

    final verseNumber = int.tryParse(currentVerse.id) ?? -1;
    final showThemeHeader =
        shouldShowHeader(verseNumber);

    final pageScrollableBody = NotificationListener<ScrollNotification>(
      onNotification: (notification) =>
          _handleVerseEdgeScroll(notification, verseIndex),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(
              horizontal: isLandscape ? 28 : 20,
              vertical: isLandscape ? 10 : 14,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 48).clamp(
                  0.0,
                  double.infinity,
                ),
              ),
              child: Align(
                alignment: const Alignment(0.0, -0.7),
                child: card,
              ),
            ),
          );
        },
      ),
    );

    return Column(
      children: [
        if (showThemeHeader && !isLandscape)
          Padding(
            padding: const EdgeInsets.only(left: 20, right: 20, top: 12),
            child: AnimatedBuilder(
              animation: _versePageController,
              builder: (context, child) {
                double page = _versePageController.hasClients
                    ? _versePageController.page ?? index.toDouble()
                    : index.toDouble();
                double width = MediaQuery.of(context).size.width;
                double offsetX = 0.0;

                int leftPage = page.floor();
                int rightPage = page.ceil();

                String getThemeForPageIndex(int pageIdx) {
                  final vIdx = _verseIndexForPageIndex(pageIdx);
                  if (vIdx == null) return '';
                  final v = verses[vIdx];
                  final vNum = int.tryParse(v.id);
                  if (vNum != null && shouldShowHeader(vNum)) {
                    return getHeaderTitle(context, vNum);
                  }
                  return '';
                }

                String themeLeft = getThemeForPageIndex(leftPage);
                String themeRight = getThemeForPageIndex(rightPage);

                // If both transitioning pages share the exact same theme range,
                // counteract horizontal page sliding completely so it stays pinned.
                if (themeLeft.isNotEmpty && themeLeft == themeRight) {
                  offsetX = -(index.toDouble() - page) * width;
                }

                return Transform.translate(
                  offset: Offset(offsetX, 0.0),
                  child: _buildThemeHeader(settings, isDark, verseNumber),
                );
              },
            ),
          ),
        Expanded(child: pageScrollableBody),
      ],
    );
  }

  LocalReadingProfile? _progressProfile(LocalReadingProvider localReading) {
    if (widget.saveToFreeReadOnly) {
      return localReading.freeReadProfile;
    }
    if (widget.goalProfileId != null) {
      return localReading.profileById(widget.goalProfileId!);
    }
    return localReading.activeProfile;
  }

  bool _isBoundedCreatedProfile(LocalReadingProfile? profile) {
    return profile != null &&
        profile.target != null &&
        !isFreeReadProfile(profile);
  }

  int _verseOrdinal(String surahId, String verseId) {
    var ordinal = 0;
    for (var surah = 1; surah <= 114; surah++) {
      final id = surah.toString();
      final count = widget.repository.getSurahVerses(id).length;
      if (id == surahId) return ordinal + (int.tryParse(verseId) ?? 1);
      ordinal += count;
    }
    return ordinal;
  }

  int _profileTotalAyahs(LocalReadingProfile profile) {
    if (profile.target == null) return verses.length;
    final start = _verseOrdinal(profile.start.surahId, profile.start.verseId);
    final target = _verseOrdinal(
      profile.target!.surahId,
      profile.target!.verseId,
    );
    return (target - start + 1).clamp(0, 6236).toInt();
  }

  int _profileReadPosition(LocalReadingProfile profile, VerseRef current) {
    final totalAyahs = _profileTotalAyahs(profile);
    if (totalAyahs <= 0) return 0;
    final start = _verseOrdinal(profile.start.surahId, profile.start.verseId);
    final currentOrdinal = _verseOrdinal(current.surahId, current.verseId);
    return (currentOrdinal - start + 1).clamp(1, totalAyahs).toInt();
  }

  String _ayahLeftLabel(int count) {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    if (settings.arabicFontFamily == 'IndoPak') {
      unawaited(IndoPakTextService.instance.ensureLoaded());
    }
    if (settings.languageCode == 'th') {
      return 'เหลืออีก $count อายะฮฺ';
    }
    return count == 1 ? '1 ayah left' : '$count ayahs left';
  }

  void _showSettingsSheet() {
    _cancelAutoHideTimer();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      builder: (context) {
        return Consumer2<SettingsProvider, TranslationManagerProvider>(
          builder: (context, settings, transManager, child) {
            final colors = settings.getAppColors();
            final isThai = settings.languageCode == 'th';

            return Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    14,
                    18,
                    20 + MediaQuery.of(context).viewInsets.bottom,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Drag Handle
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: colors.borderSoft,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),

                        // Header Row
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isThai ? 'การตั้งค่าการอ่าน' : 'Reading Settings',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: colors.textStrong,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 20),
                              onPressed: () => Navigator.pop(context),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // ── 1. Display Toggles Group ──
                        Container(
                          decoration: BoxDecoration(
                            color: colors.surfaceMuted,
                            borderRadius: BorderRadius.circular(AppTheme.radius),
                            border: Border.all(color: colors.borderSoft),
                          ),
                          child: Column(
                            children: [
                              _buildQuickSettingTile(
                                icon: settings.isDarkMode
                                    ? Icons.dark_mode_rounded
                                    : Icons.light_mode_rounded,
                                iconBg: const Color(0xFFFFEDD5),
                                iconColor: const Color(0xFFEA580C),
                                title: isThai ? 'โหมดมืด (Dark Mode)' : 'Dark Mode',
                                colors: colors,
                                trailing: Switch.adaptive(
                                  value: settings.isDarkMode,
                                  activeThumbColor: colors.primary,
                                  onChanged: (val) => settings.toggleDarkMode(val),
                                ),
                              ),
                              Divider(height: 1, thickness: 1, color: colors.borderSoft, indent: 56),
                              _buildQuickSettingTile(
                                icon: Icons.translate_rounded,
                                iconBg: const Color(0xFFF0FDFA),
                                iconColor: const Color(0xFF0F766E),
                                title: isThai ? 'คำแปลทีละคำ (WBW)' : 'Word by Word',
                                colors: colors,
                                trailing: Switch.adaptive(
                                  value: settings.showWordByWord,
                                  activeThumbColor: colors.primary,
                                  onChanged: (val) {
                                    settings.toggleShowWordByWord(val);
                                    if (val) {
                                      final sNum = int.tryParse(_currentSurah);
                                      if (sNum != null) {
                                        unawaited(
                                          OfflineQuranDatabaseService
                                              .getSurahWords(sNum),
                                        );
                                      }
                                    }
                                  },
                                ),
                              ),
                              Divider(height: 1, thickness: 1, color: colors.borderSoft, indent: 56),
                              _buildQuickSettingTile(
                                icon: Icons.record_voice_over_rounded,
                                iconBg: colors.primaryLight,
                                iconColor: colors.primary,
                                title: isThai
                                    ? 'คำอ่าน (อักษรอังกฤษ)'
                                    : 'Transliteration',
                                colors: colors,
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextButton(
                                      onPressed: () {
                                        Navigator.pop(context);
                                        TransliterationGuideSheet.show(
                                          this.context,
                                          colors: colors,
                                        );
                                      },
                                      style: TextButton.styleFrom(
                                        foregroundColor: colors.primary,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: Text(
                                        isThai ? 'คู่มืออ่าน' : 'Guide',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Switch.adaptive(
                                      value: settings.showTransliteration,
                                      activeThumbColor: colors.primary,
                                      onChanged: (val) {
                                        settings.setShowTransliteration(val);
                                        if (val) {
                                          final sNum =
                                              int.tryParse(_currentSurah);
                                          if (sNum != null) {
                                            unawaited(
                                              OfflineQuranDatabaseService
                                                  .getSurahWords(sNum),
                                            );
                                          }
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // ── Arabic Script Picker (Uthmani / Tajweed / IndoPak) ──
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colors.surfaceMuted,
                            borderRadius: BorderRadius.circular(AppTheme.radius),
                            border: Border.all(color: colors.borderSoft),
                          ),
                          child: ArabicScriptStyleSelector(
                            settings: settings,
                            colors: colors,
                            isThai: isThai,
                            isDark: settings.isDarkMode,
                            showPreview: true,
                            previewFontSize: 22.0,
                          ),
                        ),
                        const SizedBox(height: 14),

                        // ── Reciter Quick Selector ──
                        const ReciterSelectorTile(),
                        const SizedBox(height: 14),

                        // ── 2. Translations Group ──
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
                              Text(
                                isThai ? 'ชุดคำแปลหลัก' : 'Primary Translation',
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textMuted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              DropdownButtonFormField<String>(
                                initialValue: _availableTranslationOptions(transManager).any((o) => o.id == settings.primaryTranslationId)
                                    ? settings.primaryTranslationId
                                    : TranslationConstants.resolveTranslationId(settings.primaryTranslationId),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: colors.surface,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                    borderSide: BorderSide(color: colors.borderSoft),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                    borderSide: BorderSide(color: colors.borderSoft),
                                  ),
                                ),
                                isExpanded: true,
                                itemHeight: 54,
                                selectedItemBuilder: (ctx) {
                                  return _availableTranslationOptions(transManager).map((opt) {
                                    return Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        opt.displayName(settings.languageCode),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: colors.textStrong,
                                        ),
                                      ),
                                    );
                                  }).toList();
                                },
                                items: _availableTranslationOptions(transManager).map((opt) {
                                  final isDownloaded = transManager.isDownloaded(opt.id);
                                  return DropdownMenuItem<String>(
                                    value: opt.id,
                                    child: _buildTranslationDropdownItem(
                                      opt: opt,
                                      uiLanguageCode: settings.languageCode,
                                      colors: colors,
                                      isDownloaded: isDownloaded,
                                      isThai: isThai,
                                    ),
                                  );
                                }).toList(),
                                onChanged: (val) async {
                                  if (val != null) {
                                    final options = _availableTranslationOptions(transManager);
                                    final opt = options.firstWhere(
                                      (o) => o.id == val,
                                      orElse: () => TranslationConstants.getKnownOption(val) ?? TranslationConstants.builtInThaiV3,
                                    );
                                    if (transManager.isDownloaded(val)) {
                                      settings.updateTranslationSlot('primary', val);
                                      transManager.loadTranslationIntoCache(val);
                                    } else {
                                      final downloaded = await TranslationDownloadDialog.show(
                                        context,
                                        option: opt,
                                        isPrimary: true,
                                      );
                                      if (downloaded) {
                                        setState(() {});
                                      }
                                    }
                                  }
                                },
                              ),
                              const SizedBox(height: 10),
                              Text(
                                isThai ? 'ชุดคำแปลรอง (เปรียบเทียบ)' : 'Secondary Translation',
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textMuted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              DropdownButtonFormField<String>(
                                initialValue: (settings.secondaryTranslationId != null &&
                                        _availableTranslationOptions(transManager).any((o) => o.id == settings.secondaryTranslationId))
                                    ? settings.secondaryTranslationId
                                    : (settings.secondaryTranslationId != null
                                        ? TranslationConstants.resolveTranslationId(settings.secondaryTranslationId)
                                        : ''),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: colors.surface,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                    borderSide: BorderSide(color: colors.borderSoft),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                    borderSide: BorderSide(color: colors.borderSoft),
                                  ),
                                ),
                                isExpanded: true,
                                itemHeight: 54,
                                selectedItemBuilder: (ctx) {
                                  return [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        isThai ? 'ไม่เลือก' : 'None',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.notoSansThai(fontSize: 13, color: colors.textMuted),
                                      ),
                                    ),
                                    ..._availableTranslationOptions(transManager).map((opt) {
                                      return Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          opt.displayName(settings.languageCode),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: colors.textStrong,
                                          ),
                                        ),
                                      );
                                    }),
                                  ];
                                },
                                items: [
                                  DropdownMenuItem<String>(
                                    value: '',
                                    child: Text(
                                      isThai ? 'ไม่เลือก' : 'None',
                                      style: GoogleFonts.notoSansThai(fontSize: 13),
                                    ),
                                  ),
                                  ..._availableTranslationOptions(transManager).map((opt) {
                                    final isDownloaded = transManager.isDownloaded(opt.id);
                                    return DropdownMenuItem<String>(
                                      value: opt.id,
                                      child: _buildTranslationDropdownItem(
                                        opt: opt,
                                        uiLanguageCode: settings.languageCode,
                                        colors: colors,
                                        isDownloaded: isDownloaded,
                                        isThai: isThai,
                                      ),
                                    );
                                  }),
                                ],
                                onChanged: (val) async {
                                  if (val == null || val.isEmpty) {
                                    settings.updateTranslationSlot('secondary', null);
                                  } else if (val != settings.primaryTranslationId) {
                                    final options = _availableTranslationOptions(transManager);
                                    final opt = options.firstWhere(
                                      (o) => o.id == val,
                                      orElse: () => TranslationConstants.getKnownOption(val) ?? TranslationConstants.builtInThaiV3,
                                    );
                                    if (transManager.isDownloaded(val)) {
                                      settings.updateTranslationSlot('secondary', val);
                                      transManager.loadTranslationIntoCache(val);
                                    } else {
                                      final downloaded = await TranslationDownloadDialog.show(
                                        context,
                                        option: opt,
                                        isPrimary: false,
                                      );
                                      if (downloaded) {
                                        setState(() {});
                                      }
                                    }
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // ── 3. Typography & Sizing Group ──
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
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    isThai ? 'ขนาดตัวอักษรอาหรับ' : 'Arabic Size',
                                    style: GoogleFonts.notoSansThai(
                                      fontWeight: FontWeight.w700,
                                      color: colors.textStrong,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    '${settings.arabicFontSize.round()} px',
                                    style: GoogleFonts.notoSansThai(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              Slider(
                                value: settings.arabicFontSize,
                                min: 18.0,
                                max: 44.0,
                                activeColor: colors.primary,
                                onChanged: (val) => settings.setArabicFontSize(val),
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [22.0, 28.0, 34.0, 40.0].map((sz) {
                                  final isSel = (settings.arabicFontSize - sz).abs() < 2;
                                  return InkWell(
                                    onTap: () => settings.setArabicFontSize(sz),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isSel ? colors.primary : colors.surface,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: colors.borderSoft),
                                      ),
                                      child: Text(
                                        '${sz.round()}px',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: isSel ? Colors.white : colors.textStrong,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    isThai ? 'ขนาดตัวอักษรคำแปล' : 'Translation Size',
                                    style: GoogleFonts.notoSansThai(
                                      fontWeight: FontWeight.w700,
                                      color: colors.textStrong,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    '${settings.translationFontSize.round()} px',
                                    style: GoogleFonts.notoSansThai(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              Slider(
                                value: settings.translationFontSize,
                                min: 12.0,
                                max: 26.0,
                                activeColor: colors.primary,
                                onChanged: (val) => settings.setTranslationFontSize(val),
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [13.0, 15.0, 18.0, 22.0].map((sz) {
                                  final isSel = (settings.translationFontSize - sz).abs() < 1.5;
                                  return InkWell(
                                    onTap: () => settings.setTranslationFontSize(sz),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isSel ? colors.primary : colors.surface,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: colors.borderSoft),
                                      ),
                                      child: Text(
                                        '${sz.round()}px',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: isSel ? Colors.white : colors.textStrong,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 16),
                              ThaiReadingFontSelector(
                                settings: settings,
                                colors: colors,
                                isThai: isThai,
                                showPreview: true,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    ).then((_) {
      if (mounted && _isMenuVisible) {
        _startAutoHideTimer();
      }
    });
  }

  Widget _buildQuickSettingTile({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required AppThemeColors colors,
    required Widget trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Icon(icon, size: 18, color: iconColor),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.notoSansThai(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textStrong,
              ),
            ),
          ),
          trailing,
        ],
      ),
    );
  }

  List<AppTranslationOption> _availableTranslationOptions(TranslationManagerProvider transManager) {
    return TranslationConstants.getAllOptions(
      downloadedTranslations: transManager.downloadedTranslations,
    );
  }

  Widget _buildTranslationDropdownItem({
    required AppTranslationOption opt,
    required String uiLanguageCode,
    required AppThemeColors colors,
    required bool isDownloaded,
    required bool isThai,
  }) {
    final translator = opt.translatorLabel(uiLanguageCode);
    final subtitle = isDownloaded
        ? translator
        : '$translator (${isThai ? 'ดาวน์โหลด' : 'Download'})';

    return Row(
      children: [
        if (!isDownloaded) ...[
          Icon(
            Icons.download_for_offline_outlined,
            size: 16,
            color: colors.primary,
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                opt.languageTitle(uiLanguageCode),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: isDownloaded ? colors.textStrong : colors.primary,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: colors.textMuted,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showThemeDetailSheet({
    required _ThaiThemeSection section,
    required String surahId,
    required String surahName,
  }) {
    final initialLang = _primaryTranslationLang(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ThemeDetailSheet(
        section: section,
        surahId: surahId,
        surahName: surahName,
        initialLanguage: initialLang,
      ),
    );
  }

  Widget _buildThemeHeader(
    SettingsProvider settings,
    bool isDark,
    int verseNumber,
  ) {
    final colors = settings.getAppColors();
    final section = _getActiveTheme(verseNumber);
    final transLang = _primaryTranslationLang(context);

    String titleText = '';

    if (section != null) {
      if (transLang == 'ms') {
        titleText = (section.descriptionMs != null && section.descriptionMs!.isNotEmpty)
            ? section.descriptionMs!
            : (section.titleMs ?? section.titleTh);
      } else if (transLang != 'th') {
        titleText = (section.descriptionEn != null && section.descriptionEn!.isNotEmpty)
            ? section.descriptionEn!
            : (section.titleEn ?? section.titleTh);
      } else {
        titleText = (section.descriptionTh != null && section.descriptionTh!.isNotEmpty)
            ? section.descriptionTh!
            : section.titleTh;
      }
    } else {
      titleText = getHeaderTitle(context, verseNumber);
    }

    final ayahLabel = transLang == 'th'
        ? 'อายะฮฺ'
        : (transLang == 'ms' ? 'Ayat' : 'Ayah');

    final surahName = widget.repository.getSurahName(
      _currentSurah,
      isThai: settings.isThai,
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: section != null
            ? () => _showThemeDetailSheet(
                  section: section,
                  surahId: _currentSurah,
                  surahName: surahName,
                )
            : null,
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 8),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              colors.primary.withValues(alpha: isDark ? 0.05 : 0.022),
              colors.background,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colors.borderSoft.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: isDark ? 0.14 : 0.07),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  section != null ? '$ayahLabel ${section.verseRange}' : '',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: colors.primary.withValues(alpha: 0.85),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  titleText,
                  locale: transLang == 'th' ? const Locale('th', 'TH') : null,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    color: colors.textStrong,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: colors.primary.withValues(alpha: 0.65),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppBarTitle(
    BuildContext context,
    AppThemeColors colors,
    ProgressProvider progressProv,
    LocalReadingProfile? progressProfile,
  ) {
    final hasGoal = _isBoundedCreatedProfile(progressProfile);

    if (hasGoal) {
      final profile = progressProfile!;
      final currentIndex = progressProv.lastVerseIndex;
      final currentVerse = currentIndex >= 0 && currentIndex < verses.length
          ? toVerseRef(verses[currentIndex].surahId, verses[currentIndex].id)
          : profile.current;
      final totalAyahs = _profileTotalAyahs(profile);
      final readPosition = _profileReadPosition(profile, currentVerse);
      final remaining = totalAyahs <= 0
          ? 0
          : (totalAyahs - readPosition + 1).clamp(1, totalAyahs).toInt();

      final progressPercent = totalAyahs > 0
          ? ((readPosition / totalAyahs) * 100).clamp(0.0, 100.0).toInt()
          : 0;

      final theme = Theme.of(context);

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.gps_fixed, // target icon
              color: theme.colorScheme.primary,
              size: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    profile.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${profile.start.verseKey}-${profile.target!.verseKey} • ${_ayahLeftLabel(remaining)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '$progressPercent%',
              style: GoogleFonts.notoSansThai(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w900,
                fontSize: 20, // covers two lines in height
                height: 1.0,
              ),
            ),
          ],
        ),
      );
    } else {
      final currentIndex = progressProv.lastVerseIndex;
      final safeIndex = verses.isEmpty
          ? 0
          : currentIndex.clamp(0, verses.length - 1).toInt();
      final activeVerseId = verses.isNotEmpty ? verses[safeIndex].id : '1';
      final isThai = Provider.of<SettingsProvider>(context, listen: false).isThai;
      final surahName = widget.repository.getSurahName(_currentSurah, isThai: isThai);

      return InkWell(
        onTap: () => _showSurahVersePickerSheet(
          context,
          colors,
          isThai,
          _isOnIntroPage ? -1 : safeIndex,
        ),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: colors.primary.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_stories_rounded, size: 15, color: colors.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  surahName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.notoSansThai(
                    color: colors.textStrong,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _isOnIntroPage ? (isThai ? 'บทนำ' : 'Intro') : activeVerseId,
                  style: TextStyle(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: colors.primary,
                size: 18,
              ),
            ],
          ),
        ),
      );
    }
  }

  void _showSurahVersePickerSheet(
    BuildContext context,
    AppThemeColors colors,
    bool isThai,
    int currentAyahIndex,
  ) {
    var selectedSurah = _currentSurah;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final surahVerses = widget.repository.getSurahVerses(selectedSurah);
            final totalAyahs = surahVerses.length;

            return Container(
              height: MediaQuery.of(context).size.height * 0.58,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.12),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isThai ? 'เลือกซูเราะฮฺและอายะฮฺ' : 'Select Surah & Verse',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: colors.textStrong,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.pop(sheetCtx),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.25),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        // Left: Surah Slider
                        Expanded(
                          flex: 6,
                          child: ListView.builder(
                            physics: const BouncingScrollPhysics(),
                            itemCount: 114,
                            itemBuilder: (context, idx) {
                              final sId = (idx + 1).toString();
                              final isSelected = sId == selectedSurah;
                              final name = widget.repository.getSurahName(sId, isThai: isThai);
                              final arName = offlineSurahNamesAr[sId] ?? '';

                              return InkWell(
                                onTap: () {
                                  setSheetState(() {
                                    selectedSurah = sId;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? colors.primary.withValues(alpha: isDark ? 0.22 : 0.1)
                                        : Colors.transparent,
                                    border: Border(
                                      left: BorderSide(
                                        color: isSelected ? colors.primary : Colors.transparent,
                                        width: 3.5,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 26,
                                        height: 26,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isSelected
                                              ? colors.primary
                                              : colors.primary.withValues(alpha: 0.1),
                                        ),
                                        child: Text(
                                          sId,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: isSelected ? Colors.white : colors.primary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.notoSansThai(
                                                fontSize: 13,
                                                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                                color: isSelected ? colors.primary : colors.textStrong,
                                              ),
                                            ),
                                            if (arName.isNotEmpty)
                                              Builder(
                                                builder: (context) {
                                                  final scriptMode =
                                                      resolveMeaningArabicScript(
                                                    Provider.of<SettingsProvider>(
                                                      context,
                                                    ),
                                                  );
                                                  return Text(
                                                    arName,
                                                    locale: const Locale('ar'),
                                                    style: TextStyle(
                                                      fontFamily:
                                                          arabicFontFamilyForScript(
                                                        scriptMode,
                                                      ),
                                                      fontSize:
                                                          scriptMode ==
                                                              ArabicScriptMode
                                                                  .indopak
                                                          ? 13
                                                          : 12,
                                                      color: colors.mushafGold
                                                          .withValues(
                                                            alpha: 0.85,
                                                          ),
                                                    ),
                                                  );
                                                },
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.25),
                        ),
                        // Right: Ayah Slider
                        Expanded(
                          flex: 4,
                          child: ListView.builder(
                            physics: const BouncingScrollPhysics(),
                            itemCount: totalAyahs,
                            itemBuilder: (context, idx) {
                              final ayahNum = idx + 1;
                              final isCurrentAyah = (selectedSurah == _currentSurah) && (idx == currentAyahIndex);

                              return InkWell(
                                onTap: () {
                                  Navigator.pop(sheetCtx);
                                  if (selectedSurah != _currentSurah) {
                                    _loadSurah(
                                      selectedSurah,
                                      jumpToIndex: idx,
                                      jumpToVerseId: ayahNum.toString(),
                                      skipIntroIfFirstVerse: true,
                                    );
                                  } else {
                                    _selectVerseIndex(idx);
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  decoration: BoxDecoration(
                                    color: isCurrentAyah
                                        ? colors.primary.withValues(alpha: isDark ? 0.22 : 0.1)
                                        : Colors.transparent,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '${isThai ? 'อายะฮฺ' : 'Ayah'} $ayahNum',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 13,
                                          fontWeight: isCurrentAyah ? FontWeight.w800 : FontWeight.w600,
                                          color: isCurrentAyah ? colors.primary : colors.textStrong,
                                        ),
                                      ),
                                      if (isCurrentAyah)
                                        Icon(
                                          Icons.check_circle_rounded,
                                          size: 16,
                                          color: colors.primary,
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<ProgressProvider>(context, listen: false);
    final settings = Provider.of<SettingsProvider>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = settings.getPrimaryColor();
    final colors = settings.getAppColors();
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    final localReading = Provider.of<LocalReadingProvider>(context);
    final progressProfile = _progressProfile(localReading);
    final hasGoal = _isBoundedCreatedProfile(progressProfile);
    final topMenuHeight = hasGoal ? 72.0 : 56.0;

    final systemUiOverlayStyle = AppTheme.statusBarOverlayStyle(isDark: isDark);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemUiOverlayStyle,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _closeReader();
        },
        child: Scaffold(
          backgroundColor: colors.background,
          appBar: null,
          bottomNavigationBar: null,
          body: _isLoading
              ? Center(child: CircularProgressIndicator(color: primaryColor))
              : Listener(
                  onPointerDown: (_) {
                    if (_isMenuVisible) {
                      _startAutoHideTimer();
                    }
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // 1. Full Screen Reading Area
                      Positioned.fill(
                        child: SafeArea(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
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
                            child: AnimatedPadding(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeInOut,
                              padding: EdgeInsets.only(
                                top: _isMenuVisible ? topMenuHeight : 4,
                                bottom: _isMenuVisible
                                    ? (isLandscape
                                        ? 72
                                        : (_isOnIntroPage ? 74 : 112))
                                    : (isLandscape ? 8 : 64),
                              ),
                              child: Column(
                                children: [
                                  Consumer<ProgressProvider>(
                                    builder: (context, progressProv, child) {
                                      if (verses.isEmpty) {
                                        return const SizedBox.shrink();
                                      }
                                      if (_isMenuVisible && !isLandscape) {
                                        return const SizedBox.shrink();
                                      }
                                      final currentIndex =
                                          progressProv.lastVerseIndex;
                                      final safeIndex = currentIndex
                                          .clamp(0, verses.length - 1)
                                          .toInt();
                                      final activeVerseId =
                                          verses[safeIndex].id;
                                      final surahAyahCount = widget.repository
                                          .getSurahVerses(_currentSurah)
                                          .length;
                                      final surahName = widget.repository
                                          .getSurahName(_currentSurah, isThai: settings.isThai);
                                      final theme = Theme.of(context);
                                      final activeVerseNumber =
                                          int.tryParse(activeVerseId) ?? -1;
                                      final activeTheme = _isOnIntroPage
                                          ? null
                                          : _getActiveTheme(
                                              activeVerseNumber,
                                            );

                                      return Padding(
                                        padding: EdgeInsets.only(
                                          left: isLandscape ? 16 : (!_isMenuVisible ? 12 : 20),
                                          right: isLandscape ? 12 : (!_isMenuVisible ? 16 : 20),
                                          top: isLandscape ? 4 : (!_isMenuVisible ? 4 : 12),
                                          bottom: isLandscape ? 2 : 4,
                                        ),
                                        child: Row(
                                          children: [
                                            if (!_isMenuVisible) ...[
                                              InkWell(
                                                onTap: _closeReader,
                                                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                                  child: Icon(
                                                    Icons.arrow_back_ios_new_rounded,
                                                    size: 15,
                                                    color: theme.colorScheme.onSurface,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.start,
                                                  children: [
                                                    Icon(
                                                      Icons.menu_book_rounded,
                                                      color: theme
                                                          .colorScheme
                                                          .primary,
                                                      size: 16,
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Flexible(
                                                      child: Text(
                                                        _isOnIntroPage
                                                            ? surahName
                                                            : '$surahName : $activeVerseId/$surahAyahCount',
                                                        maxLines: 1,
                                                        overflow:
                                                            TextOverflow.ellipsis,
                                                        style: GoogleFonts.notoSansThai(
                                                          color: theme
                                                              .colorScheme
                                                              .onSurface,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          fontSize: 13,
                                                        ),
                                                      ),
                                                    ),
                                                    if (isLandscape &&
                                                        activeTheme !=
                                                            null) ...[
                                                      const SizedBox(width: 4),
                                                      IconButton(
                                                        tooltip:
                                                            settings
                                                                    .languageCode ==
                                                                'th'
                                                            ? 'หัวข้อและช่วงอายะฮ์'
                                                            : 'Theme & verse range',
                                                        visualDensity:
                                                            VisualDensity.compact,
                                                        padding:
                                                            EdgeInsets.zero,
                                                        constraints:
                                                            const BoxConstraints(
                                                              minWidth: 30,
                                                              minHeight: 30,
                                                            ),
                                                        icon: Icon(
                                                          Icons
                                                              .auto_stories_rounded,
                                                          size: 16,
                                                          color: theme
                                                              .colorScheme
                                                              .primary,
                                                        ),
                                                        onPressed: () =>
                                                            _showThemeDetailSheet(
                                                              section: activeTheme,
                                                              surahId:
                                                                  _currentSurah,
                                                              surahName: surahName,
                                                            ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ] else ...[
                                              const Spacer(),
                                              if (isLandscape &&
                                                  activeTheme != null)
                                                IconButton(
                                                  tooltip:
                                                      settings.languageCode ==
                                                              'th'
                                                          ? 'หัวข้อและช่วงอายะฮ์'
                                                          : 'Theme & verse range',
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  padding: EdgeInsets.zero,
                                                  constraints:
                                                      const BoxConstraints(
                                                        minWidth: 30,
                                                        minHeight: 30,
                                                      ),
                                                  icon: Icon(
                                                    Icons.auto_stories_rounded,
                                                    size: 16,
                                                    color: theme
                                                        .colorScheme
                                                        .primary,
                                                  ),
                                                  onPressed: () =>
                                                      _showThemeDetailSheet(
                                                        section: activeTheme,
                                                        surahId: _currentSurah,
                                                        surahName: surahName,
                                                      ),
                                                ),
                                            ],
                                            if (isLandscape)
                                              _buildFixedActionMenu(
                                                context,
                                                colors,
                                                isDark,
                                                compact: true,
                                              ),
                                            if (!_isMenuVisible) ...[
                                              const SizedBox(width: 8),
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
                                                    horizontal: 10,
                                                    vertical: 4,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: colors.surface.withValues(
                                                      alpha: 0.94,
                                                    ),
                                                    borderRadius: BorderRadius.circular(14),
                                                    border: Border.all(
                                                      color: colors.borderSoft,
                                                    ),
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
                                                          fontSize: 11.5,
                                                          fontWeight: FontWeight.w700,
                                                          color: colors.primary,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                  if (settings.showTransliteration &&
                                      !_isOnIntroPage)
                                    Padding(
                                      padding: EdgeInsets.fromLTRB(
                                        isLandscape ? 16 : 20,
                                        isLandscape ? 2 : 4,
                                        isLandscape ? 16 : 20,
                                        2,
                                      ),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: Material(
                                          color: colors.primaryLight,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            onTap: () =>
                                                TransliterationGuideSheet.show(
                                              context,
                                              colors: colors,
                                            ),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 11,
                                                vertical: 5,
                                              ),
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                border: Border.all(
                                                  color:
                                                      colors.primaryLightBorder,
                                                ),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons
                                                        .record_voice_over_rounded,
                                                    size: 13.5,
                                                    color: colors.primary,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    settings.languageCode ==
                                                            'th'
                                                        ? 'คู่มือคำอ่าน (อักษรอังกฤษ)'
                                                        : 'Transliteration Guide',
                                                    style: GoogleFonts
                                                        .notoSansThai(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: colors.primary,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 3),
                                                  Icon(
                                                    Icons
                                                        .chevron_right_rounded,
                                                    size: 15,
                                                    color: colors.primary,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  Expanded(
                                    child: NotificationListener<ScrollNotification>(
                                      onNotification: (notification) =>
                                          _handlePageViewScrollNotification(
                                            notification,
                                            provider,
                                          ),
                                      child: PageView.builder(
                                        controller: _versePageController,
                                        scrollDirection: Axis.horizontal,
                                        reverse: false,
                                        physics:
                                            const PageScrollPhysics(parent: BouncingScrollPhysics()),
                                        itemCount: verses.length +
                                            _introOffset +
                                            (_adjacentVisibleSurahId(1) != null ? 1 : 0),
                                        onPageChanged: (index) =>
                                            _handleVersePageChanged(
                                              index,
                                              provider,
                                            ),
                                        itemBuilder: (context, index) =>
                                            _buildFocusedVersePage(
                                              index: index,
                                              provider: provider,
                                              settings: settings,
                                              isDark: isDark,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // 2. Animated Custom AppBar Container
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          ignoring: !_isMenuVisible,
                          child: AnimatedSlide(
                            offset: _isMenuVisible
                                ? Offset.zero
                                : const Offset(0, -1),
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeInOut,
                            child: Container(
                              color: colors.surfaceMuted,
                              child: SafeArea(
                                bottom: false,
                                child: AppBar(
                                  primary: false,
                                  backgroundColor: Colors.transparent,
                                  elevation: 0,
                                  toolbarHeight: topMenuHeight,
                                  centerTitle: true,
                                  leading: IconButton(
                                    icon: Icon(
                                      Icons.arrow_back,
                                      color: colors.textStrong,
                                    ),
                                    onPressed: _closeReader,
                                  ),
                                  title:
                                      Consumer2<
                                        LocalReadingProvider,
                                        ProgressProvider
                                      >(
                                        builder:
                                            (
                                              context,
                                              localReading,
                                              progressProv,
                                              child,
                                            ) {
                                              final progressProfile =
                                                  _progressProfile(
                                                    localReading,
                                                  );
                                              return _buildAppBarTitle(
                                                context,
                                                colors,
                                                progressProv,
                                                progressProfile,
                                              );
                                            },
                                      ),
                                  actions: [
                                    IconButton(
                                      icon: Icon(
                                        Icons.settings_rounded,
                                        color: colors.primary,
                                      ),
                                      tooltip: 'Settings',
                                      onPressed: _showSettingsSheet,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // 3. Animated Bottom Bar Container (Previous, Save Progress, Next)
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          ignoring: !_isMenuVisible,
                          child: AnimatedSlide(
                            offset: _isMenuVisible
                                ? Offset.zero
                                : const Offset(0, 1),
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeInOut,
                            child: Container(
                              color: colors.background,
                              child: SafeArea(
                                top: false,
                                child: Container(
                                  padding: const EdgeInsets.only(
                                    left: 16,
                                    right: 16,
                                    top: 10,
                                    bottom: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      top: BorderSide(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .outline
                                            .withValues(alpha: 0.2),
                                        width: 1,
                                      ),
                                    ),
                                  ),
                                  child: Consumer2<LocalReadingProvider, ProgressProvider>(
                                    builder: (context, localReading, progressProv, child) {
                                      final currentIndex =
                                          progressProv.lastVerseIndex;
                                      final totalCount = verses.length;
                                      final onIntro = _isOnIntroPage;
                                      final hasPrevVerse =
                                          !onIntro && currentIndex > 0;
                                      final canReturnToIntro =
                                          !onIntro &&
                                          currentIndex == 0 &&
                                          _hasIntroPage;
                                      final hasPrevSurah =
                                          (onIntro ||
                                              (!hasPrevVerse &&
                                                  !canReturnToIntro)) &&
                                          _adjacentVisibleSurahId(-1) != null;
                                      final hasNext =
                                          onIntro ||
                                          currentIndex < totalCount - 1;
                                      final hasNextSurah =
                                          !hasNext &&
                                          _adjacentVisibleSurahId(1) != null;
                                      final theme = Theme.of(context);

                                      return Row(
                                        children: [
                                          Expanded(
                                            flex: 2,
                                            child: _VerseReaderActionButton(
                                              icon: Icons
                                                  .keyboard_arrow_left_rounded,
                                              label: context.tr(
                                                'previous_ayah',
                                              ),
                                              compact: true,
                                              onPressed: hasPrevVerse
                                                  ? () {
                                                      _goToVerseIndex(
                                                        currentIndex - 1,
                                                      );
                                                    }
                                                  : canReturnToIntro
                                                  ? _goToIntroPage
                                                  : hasPrevSurah
                                                  ? () {
                                                      _goToAdjacentSurah(-1);
                                                    }
                                                  : null,
                                              backgroundColor: theme
                                                  .colorScheme
                                                  .surfaceContainerLow,
                                              foregroundColor:
                                                  theme.colorScheme.primary,
                                              disabledBackgroundColor: theme
                                                  .colorScheme
                                                  .surfaceContainerLow
                                                  .withValues(alpha: 0.5),
                                              disabledForegroundColor: theme
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.3),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            flex: 5,
                                            child: _VerseReaderActionButton(
                                              icon: Icons.save_outlined,
                                              label: context.tr(
                                                'save_progress',
                                              ),
                                              onPressed: () async {
                                                  var progressProfile =
                                                      _progressProfile(
                                                        localReading,
                                                      );
                                                  final currentIndex =
                                                      progressProv.lastVerseIndex;
                                                  if (progressProfile != null &&
                                                      isShortcutProfile(
                                                        progressProfile,
                                                      )) {
                                                    progressProfile =
                                                        localReading
                                                            .freeReadProfile;
                                                  }
                                                  if (progressProfile != null &&
                                                      currentIndex >= 0 &&
                                                      currentIndex <
                                                          verses.length) {
                                                  final currentVerse =
                                                      verses[currentIndex];
                                                  final verseRef = toVerseRef(
                                                    currentVerse.surahId,
                                                    currentVerse.id,
                                                  );

                                                  await localReading
                                                      .updateProfileProgress(
                                                        progressProfile.id,
                                                        verseRef,
                                                        context: context,
                                                      );
                                                  await localReading
                                                      .addRecentReading(
                                                        verse: verseRef,
                                                        profileId:
                                                            progressProfile.id,
                                                      );
                                                  await localReading
                                                      .flushPendingRecentReadingSync();
                                                  await localReading
                                                      .flushPendingReadingStateSync();
                                                  await localReading
                                                      .flushPendingProfileSyncs();
                                                }
                                                if (context.mounted) {
                                                  Navigator.pop(
                                                    context,
                                                    _currentReadingResult(),
                                                  );
                                                }
                                              },
                                              backgroundColor:
                                                  theme.colorScheme.primary,
                                              foregroundColor:
                                                  theme.colorScheme.onPrimary,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            flex: 2,
                                            child: _VerseReaderActionButton(
                                              icon: Icons
                                                  .keyboard_arrow_right_rounded,
                                              label: context.tr('next_ayah'),
                                              compact: true,
                                              iconOnRight: true,
                                              onPressed: hasNext
                                                  ? () {
                                                      _goToVerseIndex(
                                                        onIntro
                                                            ? 0
                                                            : currentIndex + 1,
                                                      );
                                                    }
                                                  : hasNextSurah
                                                  ? () {
                                                      _goToAdjacentSurah(1);
                                                    }
                                                  : null,
                                              backgroundColor: theme
                                                  .colorScheme
                                                  .surfaceContainerLow,
                                              foregroundColor:
                                                  theme.colorScheme.primary,
                                              disabledBackgroundColor: theme
                                                  .colorScheme
                                                  .surfaceContainerLow
                                                  .withValues(alpha: 0.5),
                                              disabledForegroundColor: theme
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: 0.3),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // 4. Floating Verse Action Menu / Audio Player Bar
                      if (isLandscape)
                        Positioned(
                          bottom: 10,
                          left: 16,
                          right: 16,
                          child: Consumer<MushafAudioProvider>(
                            builder: (context, audioProvider, _) {
                              if (!audioProvider.hasActivePlayback) {
                                return const SizedBox.shrink();
                              }
                              return SafeArea(
                                top: false,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 480,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surface,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: colors.borderSoft,
                                          width: 1,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: isDark ? 0.35 : 0.08,
                                            ),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: _buildMeaningAudioControlBar(
                                        context,
                                        colors,
                                        isDark,
                                        audioProvider,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        )
                      else
                        Positioned(
                          bottom: 0,
                          left: 16,
                          right: 16,
                          child: Consumer2<ProgressProvider, MushafAudioProvider>(
                            builder: (
                              context,
                              progressProv,
                              audioProvider,
                              child,
                            ) {
                              final currentIndex = progressProv.lastVerseIndex;
                              final hasActiveVerse =
                                  verses.isNotEmpty &&
                                  !_isOnIntroPage &&
                                  currentIndex >= 0 &&
                                  currentIndex < verses.length;
                              final isAudioBarActive =
                                  audioProvider.hasActivePlayback;
                              final showBar =
                                  hasActiveVerse || isAudioBarActive;

                              return IgnorePointer(
                                ignoring: !showBar,
                                child: SafeArea(
                                  top: false,
                                  child: AnimatedPadding(
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeInOut,
                                    padding: EdgeInsets.only(
                                      bottom: _isMenuVisible ? 74 : 10,
                                    ),
                                    child: AnimatedSlide(
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      curve: Curves.easeInOut,
                                      offset: showBar
                                          ? Offset.zero
                                          : const Offset(0, 2.0),
                                      child: AnimatedOpacity(
                                        duration: const Duration(
                                          milliseconds: 200,
                                        ),
                                        opacity: showBar ? 1.0 : 0.0,
                                        child: Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal:
                                                isAudioBarActive ? 14 : 0,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isAudioBarActive
                                                ? colors.surface
                                                : colors.background,
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            border: Border.all(
                                              color: isAudioBarActive
                                                  ? colors.borderSoft
                                                  : isDark
                                                  ? Colors.blueGrey.shade800
                                                        .withValues(alpha: 0.4)
                                                  : Colors.grey.shade200,
                                              width: 1,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(
                                                  alpha: isDark ? 0.3 : 0.06,
                                                ),
                                                blurRadius: 10,
                                                offset: const Offset(0, 4),
                                              ),
                                            ],
                                          ),
                                          child: AnimatedSwitcher(
                                            duration: const Duration(
                                              milliseconds: 220,
                                            ),
                                            switchInCurve: Curves.easeOutCubic,
                                            switchOutCurve: Curves.easeInCubic,
                                            child: isAudioBarActive
                                                ? KeyedSubtree(
                                                    key: const ValueKey(
                                                      'meaning_audio_player',
                                                    ),
                                                    child:
                                                        _buildMeaningAudioControlBar(
                                                      context,
                                                      colors,
                                                      isDark,
                                                      audioProvider,
                                                    ),
                                                  )
                                                : KeyedSubtree(
                                                    key: const ValueKey(
                                                      'meaning_action_menu',
                                                    ),
                                                    child:
                                                        _buildFixedActionMenu(
                                                      context,
                                                      colors,
                                                      isDark,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildMeaningAudioControlBar(
    BuildContext context,
    AppThemeColors colors,
    bool isDark,
    MushafAudioProvider audioProvider,
  ) {
    final settings = context.watch<SettingsProvider>();
    final isThai = settings.isThai;
    final currentKey = audioProvider.currentVerseKey ?? '';
    final parts = currentKey.split(':');
    final activeSurahId = parts.isNotEmpty && parts[0].isNotEmpty
        ? parts[0]
        : _currentSurah;
    final surahName = widget.repository
        .getSurahName(activeSurahId, isThai: isThai)
        .replaceFirst(RegExp(r'^\d+\.\s*'), '');
    final verseLabel = parts.length > 1
        ? (isThai ? 'อายะฮฺ ${parts[1]}' : 'Ayah ${parts[1]}')
        : '';

    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                verseLabel.isNotEmpty ? '$surahName · $verseLabel' : surahName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.textStrong,
                ),
              ),
              const SizedBox(height: 3),
              Material(
                color: colors.primaryLight,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  onTap: () {
                    _cancelAutoHideTimer();
                    ReciterPickerSheet.show(context).then((_) {
                      if (mounted && _isMenuVisible) {
                        _startAutoHideTimer();
                      }
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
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
        const SizedBox(width: 4),
        IconButton(
          tooltip: isThai ? 'อายะฮฺก่อนหน้า' : 'Previous Ayah',
          icon: const Icon(Icons.skip_previous_rounded),
          iconSize: 24,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          padding: EdgeInsets.zero,
          color: colors.primary,
          disabledColor: colors.textMuted.withValues(alpha: 0.35),
          onPressed: audioProvider.hasPreviousVerse
              ? audioProvider.previousVerse
              : null,
        ),
        IconButton(
          tooltip: audioProvider.isPlaying
              ? (isThai ? 'พักเสียง' : 'Pause')
              : (isThai ? 'เล่นต่อ' : 'Resume'),
          icon: audioProvider.isLoading
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: colors.primary,
                  ),
                )
              : Icon(
                  audioProvider.isPlaying
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_fill_rounded,
                ),
          iconSize: 34,
          constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
          padding: EdgeInsets.zero,
          color: colors.primary,
          onPressed: audioProvider.togglePlayPause,
        ),
        IconButton(
          tooltip: isThai ? 'อายะฮฺถัดไป' : 'Next Ayah',
          icon: const Icon(Icons.skip_next_rounded),
          iconSize: 24,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          padding: EdgeInsets.zero,
          color: colors.primary,
          disabledColor: colors.textMuted.withValues(alpha: 0.35),
          onPressed: audioProvider.hasNextVerse
              ? audioProvider.nextVerse
              : null,
        ),
        IconButton(
          tooltip: isThai ? 'ตั้งค่าเสียงอ่าน' : 'Audio Settings',
          icon: const Icon(Icons.tune_rounded),
          iconSize: 24,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          padding: EdgeInsets.zero,
          color: colors.primary,
          onPressed: () => AudioPlaybackSettingsSheet.show(context),
        ),
        IconButton(
          tooltip: isThai ? 'หยุดเล่นและกลับเมนูเดิม' : 'Stop Audio',
          icon: const Icon(Icons.stop_rounded),
          iconSize: 24,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          padding: EdgeInsets.zero,
          color: colors.danger,
          onPressed: audioProvider.stop,
        ),
      ],
    );
  }

  Widget _buildFixedActionMenu(
    BuildContext context,
    AppThemeColors colors,
    bool isDark, {
    bool compact = false,
  }) {
    return AnimatedBuilder(
      animation: _verseCardController,
      builder: (context, _) {
        final isThaiLang = Provider.of<SettingsProvider>(context, listen: false).languageCode == 'th';
        return Row(
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          mainAxisAlignment: compact
              ? MainAxisAlignment.end
              : MainAxisAlignment.spaceEvenly,
          children: [
            // 1. Play Audio (Clean prominent icon)
            _buildPlayAudioButton(context, isThaiLang, compact: compact),

            // 2. Word by Word
            _buildMenuActionIcon(
              context: context,
              tooltip: isThaiLang ? 'แปลคำต่อคำ (Word by Word)' : 'Word by Word',
              icon: Icons.translate_rounded,
              active: false,
              compact: compact,
              onPressed: _verseCardController.showWordByWord,
            ),

            // 3. Tafsir
            _buildMenuActionIcon(
              context: context,
              tooltip: isThaiLang ? 'คำอธิบายอย่างย่อ (ตัฟซีร)' : 'Short tafsir',
              icon: Icons.menu_book_rounded,
              active: _verseCardController.showTafsirBox,
              compact: compact,
              onPressed: _verseCardController.hasTafsir
                  ? _verseCardController.toggleTafsir
                  : null,
            ),

            // Landscape top row: bookmark + favorite sit with the rest.
            if (compact) ...[
              _buildMenuActionIcon(
                context: context,
                tooltip: isThaiLang ? 'คั่นอายะฮ์' : 'Bookmark',
                icon: _verseCardController.isBookmarked
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_border_rounded,
                active: _verseCardController.isBookmarked,
                compact: true,
                onPressed: _verseCardController.toggleBookmark,
              ),
              _buildMenuActionIcon(
                context: context,
                tooltip: isThaiLang ? 'อายะฮ์ที่ชอบ' : 'Favorite',
                icon: _verseCardController.isFavorited
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                active: _verseCardController.isFavorited,
                compact: true,
                onPressed: _verseCardController.toggleFavorite,
              ),
            ],

            // '...' More Options
            _buildMenuActionIcon(
              context: context,
              tooltip: isThaiLang ? 'ตัวเลือกเพิ่มเติม' : 'More options',
              icon: Icons.more_horiz_rounded,
              active: false,
              compact: compact,
              onPressed: () => _showMoreVerseActionsSheet(context, colors, isDark, isThaiLang),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPlayAudioButton(
    BuildContext context,
    bool isThaiLang, {
    bool compact = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final isPlaying = _verseCardController.isAudioPlaying;
    final isLoading = _verseCardController.isAudioLoading;

    return GestureDetector(
      onLongPress: () {
        HapticFeedback.selectionClick();
        _cancelAutoHideTimer();
        ReciterPickerSheet.show(context).then((_) {
          if (mounted && _isMenuVisible) {
            _startAutoHideTimer();
          }
        });
      },
      child: IconButton(
        tooltip: isPlaying
            ? (isThaiLang ? 'หยุดเล่นเสียงอายะฮฺ' : 'Stop Audio')
            : (isThaiLang
                  ? 'เล่นเสียงอายะฮฺ (กดค้างเปลี่ยนผู้อ่าน)'
                  : 'Play Ayah (long-press to change reciter)'),
        iconSize: compact ? 24 : 28,
        constraints: BoxConstraints(
          minWidth: compact ? 38 : 44,
          minHeight: compact ? 38 : 44,
        ),
        padding: EdgeInsets.zero,
        icon: isLoading
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: colorScheme.primary,
                ),
              )
            : Icon(
                isPlaying
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_fill_rounded,
                size: compact ? 28 : 32,
                color: colorScheme.primary,
              ),
        onPressed: _verseCardController.playAudio,
      ),
    );
  }

  void _showMoreVerseActionsSheet(
    BuildContext context,
    AppThemeColors colors,
    bool isDark,
    bool isThaiLang,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                ListTile(
                  leading: Icon(Icons.graphic_eq_rounded, color: colors.primary),
                  title: Text(
                    isThaiLang ? 'เปลี่ยนผู้อ่าน (Qari)' : 'Change Reciter',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textStrong,
                    ),
                  ),
                  subtitle: Builder(
                    builder: (subCtx) {
                      final reciterSettings = Provider.of<SettingsProvider>(
                        subCtx,
                        listen: false,
                      );
                      return Row(
                        children: [
                          Flexible(
                            child: Text(
                              reciterSettings.reciterDisplayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.notoSansThai(
                                fontSize: 12,
                                color: colors.textMuted,
                              ),
                            ),
                          ),
                          if (reciterSettings.playThaiTranslationAudio) ...[
                            const SizedBox(width: 6),
                            ThaiTranslationAudioBadge(
                              colors: colors,
                              isThai: isThaiLang,
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _cancelAutoHideTimer();
                    ReciterPickerSheet.show(context).then((_) {
                      if (mounted && _isMenuVisible) {
                        _startAutoHideTimer();
                      }
                    });
                  },
                ),
                ListTile(
                  leading: Icon(Icons.edit_note_rounded, color: colors.primary),
                  title: Text(
                    isThaiLang ? 'บันทึกตะดับบุร' : 'Tadabbur Note',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textStrong,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _verseCardController.openTadabbur?.call();
                  },
                ),
                ListTile(
                  leading: Icon(Icons.content_copy_rounded, color: colors.primary),
                  title: Text(
                    isThaiLang ? 'คัดลอกข้อความอายะฮฺ' : 'Copy Verse Text',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textStrong,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _verseCardController.copyText?.call();
                  },
                ),
                ListTile(
                  leading: Icon(Icons.share_outlined, color: colors.primary),
                  title: Text(
                    isThaiLang ? 'แชร์อายะฮฺ' : 'Share Verse',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textStrong,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _verseCardController.shareImage?.call();
                  },
                ),
                ListTile(
                  leading: Icon(Icons.report_problem_outlined, color: Theme.of(context).colorScheme.error),
                  title: Text(
                    isThaiLang ? 'รายงานข้อผิดพลาด' : 'Report Error',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textStrong,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _verseCardController.toggleAudit?.call();
                  },
                ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMenuActionIcon({
    required BuildContext context,
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    bool active = false,
    bool compact = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disabled = onPressed == null;

    return IconButton(
      tooltip: tooltip,
      iconSize: compact ? 20 : 22,
      constraints: BoxConstraints(
        minWidth: compact ? 34 : 40,
        minHeight: compact ? 34 : 40,
      ),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        backgroundColor: active && !disabled
            ? colorScheme.primary.withValues(alpha: isDark ? 0.15 : 0.08)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: active && !disabled
                ? colorScheme.primary.withValues(alpha: isDark ? 0.3 : 0.15)
                : Colors.transparent,
            width: 1,
          ),
        ),
      ),
      icon: Icon(
        icon,
        color: disabled
            ? colorScheme.onSurfaceVariant.withValues(alpha: 0.2)
            : active
            ? colorScheme.primary
            : colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
      ),
      onPressed: onPressed,
    );
  }
}

class _VerseReaderActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? disabledBackgroundColor;
  final Color? disabledForegroundColor;
  final bool compact;
  final bool iconOnRight;

  const _VerseReaderActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.backgroundColor,
    required this.foregroundColor,
    this.disabledBackgroundColor,
    this.disabledForegroundColor,
    this.compact = false,
    this.iconOnRight = false,
  });

  @override
  Widget build(BuildContext context) {
    final iconSize = compact ? 16.0 : 18.0;
    final fontSize = compact ? 10.0 : 11.0;

    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (!iconOnRight) ...[
          Icon(icon, size: iconSize),
          SizedBox(width: compact ? 2 : 4),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: GoogleFonts.notoSansThai(
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (iconOnRight) ...[
          SizedBox(width: compact ? 2 : 4),
          Icon(icon, size: iconSize),
        ],
      ],
    );

    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
        disabledBackgroundColor: disabledBackgroundColor,
        disabledForegroundColor: disabledForegroundColor,
        elevation: 0,
        minimumSize: const Size(0, 44),
        padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: child,
    );
  }
}

class _ThaiThemeSection {
  final String titleTh;
  final String? titleEn;
  final String? titleMs;
  final String? descriptionTh;
  final String? descriptionEn;
  final String? descriptionMs;
  final String verseRange;

  const _ThaiThemeSection({
    required this.titleTh,
    this.titleEn,
    this.titleMs,
    this.descriptionTh,
    this.descriptionEn,
    this.descriptionMs,
    required this.verseRange,
  });

  String get themeTh => titleTh;
  String? get themeEn => titleEn;
}

class _SurahObjective {
  final String text;
  final String source;

  const _SurahObjective({required this.text, required this.source});
}

class _ThemeDetailSheet extends StatefulWidget {
  final _ThaiThemeSection section;
  final String surahId;
  final String surahName;
  final String initialLanguage;

  const _ThemeDetailSheet({
    required this.section,
    required this.surahId,
    required this.surahName,
    required this.initialLanguage,
  });

  @override
  State<_ThemeDetailSheet> createState() => _ThemeDetailSheetState();
}

class _ThemeDetailSheetState extends State<_ThemeDetailSheet> {
  late String _selectedLanguage;

  @override
  void initState() {
    super.initState();
    _selectedLanguage =
        (widget.initialLanguage == 'en' || widget.initialLanguage == 'ms')
            ? widget.initialLanguage
            : 'th';
  }

  String? _firstNonEmpty(List<String?> candidates) {
    for (final value in candidates) {
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final (title, description) = switch (_selectedLanguage) {
      'ms' => (
          _firstNonEmpty([widget.section.titleMs, widget.section.titleTh]) ??
              widget.section.titleTh,
          _firstNonEmpty([
            widget.section.descriptionMs,
            widget.section.descriptionTh,
          ]),
        ),
      'en' => (
          _firstNonEmpty([widget.section.titleEn, widget.section.titleTh]) ??
              widget.section.titleTh,
          _firstNonEmpty([
            widget.section.descriptionEn,
            widget.section.descriptionTh,
          ]),
        ),
      _ => (
          widget.section.titleTh,
          _firstNonEmpty([widget.section.descriptionTh]),
        ),
    };

    final hasMultiLang =
        (widget.section.titleEn?.isNotEmpty ?? false) ||
        (widget.section.titleMs?.isNotEmpty ?? false) ||
        (widget.section.descriptionEn?.isNotEmpty ?? false) ||
        (widget.section.descriptionMs?.isNotEmpty ?? false);

    final textLocale =
        _selectedLanguage == 'th' ? const Locale('th', 'TH') : null;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Drag Handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 16),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // 2. Header (Surah Name + Ayah Range Badge + Language Chips + Close Button)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${widget.surahName} (${widget.section.verseRange})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.notoSansThai(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                          if (hasMultiLang)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildLangChip('th', '🇹🇭 TH'),
                                const SizedBox(width: 4),
                                _buildLangChip('en', '🇬🇧 EN'),
                                const SizedBox(width: 4),
                                _buildLangChip('ms', '🇲🇾 MS'),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 3. Theme Title & Full Description Content
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        locale: textLocale,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          height: 1.4,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (description != null &&
                          description.isNotEmpty &&
                          description != title) ...[
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            description,
                            locale: textLocale,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                              height: 1.65,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLangChip(String code, String label) {
    final isSelected = _selectedLanguage == code;
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () {
        setState(() {
          _selectedLanguage = code;
        });
      },
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: isSelected
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: GoogleFonts.notoSansThai(
            fontSize: 10,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
