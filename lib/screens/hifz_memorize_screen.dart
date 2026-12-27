import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:qcf_quran/qcf_quran.dart' as qcf;
import 'package:volume_key_board/volume_key_board.dart';
import '../data/medina_mushaf_pages.dart';
import '../data/offline_surah_names.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/mushaf_models.dart';
import '../theme/app_theme.dart';
import '../shared/localization.dart';
import 'mushaf_reader_screen.dart';
import '../data/quran_foundation_repository.dart';
import '../data/quran_repository.dart';
import '../models/hifz_task.dart';
import '../providers/hifz_session_provider.dart';
import '../providers/mushaf_audio_provider.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/notes_provider.dart';

import '../models/hifz_session_config.dart';
import '../database/hifz_repository.dart';
import '../providers/settings_provider.dart';
import 'hifz_new_verses_setup_screen.dart';
import 'hifz_review_setup_screen.dart';
import '../providers/ble_remote_provider.dart';
import 'hifz_settings_screen.dart';

import 'package:wakelock_plus/wakelock_plus.dart';
import '../providers/translation_manager_provider.dart';
import '../services/system_volume_service.dart';
import '../services/tajweed_service.dart';
import '../services/indopak_text_service.dart';
import '../theme/arabic_reading_typography.dart';
import '../widgets/arabic_verse_text.dart';
import '../widgets/word_by_word_strip.dart';
import '../widgets/auth_bottom_sheet.dart';
import '../shared/quran_translation_helper.dart';
import '../utils/html_parser.dart';
import '../providers/recitation_tracker_provider.dart';
import '../models/recitation_event.dart';
import '../widgets/voice_recitation_banner.dart';
import '../widgets/reciter_picker_sheet.dart';
import '../models/hifz_verse_chunk.dart';
import '../services/waqf_chunker_service.dart';
import '../widgets/mushaf_edition_picker_sheet.dart';
import '../widgets/mushaf_page_skeleton.dart';

class HifzMemorizeScreen extends StatefulWidget {
  final QuranRepository quranRepository;
  final QuranFoundationRepository foundationRepository;
  final int initialPage;
  final int surahNumber;
  final int startVerse;
  final int endVerse;
  final HifzSessionType? initialSessionType;
  final int? repeatStart;
  final bool? isSurahMode;
  final ReviewGranularity? reviewGranularity;
  final ReviewTargetParams? reviewTargetParams;
  final ActiveSessionSnapshot? resumeSessionSnapshot;
  final bool chunkLongVerses;

  const HifzMemorizeScreen({
    super.key,
    required this.quranRepository,
    required this.foundationRepository,
    this.initialPage = 1,
    this.surahNumber = 1,
    this.startVerse = 1,
    this.endVerse = 3,
    this.initialSessionType,
    this.repeatStart,
    this.isSurahMode,
    this.reviewGranularity,
    this.reviewTargetParams,
    this.resumeSessionSnapshot,
    this.chunkLongVerses = true,
  });

  @override
  State<HifzMemorizeScreen> createState() => _HifzMemorizeScreenState();
}

class _HifzMemorizeScreenState extends State<HifzMemorizeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _channel = MethodChannel('com.thaiquran.app/key_events');
  int _lastBleClickCount = 0;
  bool _isBleListenerAttached = false;
  bool _isVolumeListenerAttached = false;
  DateTime? _lastShutterClickTime;
  late HifzSessionProvider _hifzProvider;
  bool _chunkLongVerses = true;
  Map<int, List<HifzVerseChunk>> _verseChunksMap = {};
  bool _isMushafView = true;
  int _mushafId = 2;
  bool _showWbw = true;
  bool _isSurahMode = true;
  int _selectedPage = 1;
  late int _selectedRepeatStart;
  late int _selectedStartVerse;
  late int _selectedEndVerse;
  late int _currentPage;
  final FocusNode _focusNode = FocusNode();
  final FocusNode _hiddenInputFocusNode = FocusNode();
  late PageController _newVersesPageController;
  late PageController _reviewPageController;
  bool _isTransitioningStep = false;
  String _transitionBannerMessage = '';

  // Voice recitation tracking state
  final Set<int> _voiceRevealedVerses = {};
  final Set<String> _voiceRevealedVerseKeys = {};
  final Set<String> _voiceSkippedVerseKeys = {};
  final Set<int> _weakOrAssistedVerses = {};
  final Set<String> _weakOrAssistedVerseKeys = {};
  int? _lastSkippedVerse;
  int? _hintedVerse;
  String? _hintedVerseKey;
  bool _isCompletingRevealedRound = false;
  DateTime? _suppressShutterUntil;

  // Controls whether the top/bottom UI chrome is visible
  bool _chromeVisible = true;
  bool _landscapeChromeCollapsed = false;
  late AnimationController _chromeAnimController;
  late Animation<double> _chromeAnim;

  // List view scrolling & item keys
  final ScrollController _listScrollController = ScrollController();
  final Map<String, GlobalKey> _verseItemKeys = {};

  // Landscape Mushaf auto-scroll & "Go to current word" state
  final Map<String, ScrollController> _mushafLandscapeScrollControllers = {};
  final Map<String, GlobalKey> _mushafLineKeys = {};
  final Map<int, List<List<MushafWord>>> _mushafPageLinesByPage = {};
  bool _mushafAutoFollowPaused = false;
  bool _isProgrammaticMushafScroll = false;
  bool _isProgrammaticPageChange = false;
  String? _lastAutoFollowedTargetSignature;
  ({
    int page,
    int surah,
    int ayah,
    int? wordPos,
    bool forceCenter,
    bool animate,
  })? _pendingMushafLineScroll;

  // Audio recitation tracking for page/list synchronization
  MushafAudioProvider? _audioProvider;
  RecitationTrackerProvider? _trackerProvider;
  BleRemoteProvider? _bleProvider;
  String? _lastObservedAudioVerseKey;
  bool _hifzAudioStartedInSession = false;
  bool _volumeShutterInterceptActive = false;
  double? _deviceVolume;
  final Map<String, Future<MushafPage>> _pageFutureCache = {};

  Future<void> _syncDeviceVolume() async {
    final sysVol = await SystemVolumeService.getVolume();
    if (!mounted || sysVol == null) return;
    if (_deviceVolume != sysVol) {
      setState(() {
        _deviceVolume = sysVol;
      });
    }
  }

  double _effectiveHifzVolume(MushafAudioProvider audio) {
    if (audio.volume <= 0.0) return 0.0;
    return (_deviceVolume ?? audio.volume).clamp(0.0, 1.0);
  }

  void _setHifzVolume(MushafAudioProvider audio, double value) {
    final clamped = value.clamp(0.0, 1.0);
    // Prevent iOS VolumeKeyBoard KVO observer from firing a false shutter click
    // when the user adjusts the in-app system volume slider.
    _suppressShutterUntil =
        DateTime.now().add(const Duration(milliseconds: 1200));
    if (mounted) {
      setState(() {
        _deviceVolume = clamped;
      });
    } else {
      _deviceVolume = clamped;
    }
    if (SystemVolumeService.isSupported) {
      unawaited(
        SystemVolumeService.setVolume(
          clamped,
          avoidIosBoundarySnap: _isVolumeListenerAttached,
        ),
      );
      unawaited(audio.setVolume(clamped <= 0.0 ? 0.0 : 1.0));
    } else {
      unawaited(audio.setVolume(clamped));
    }
  }

  void _startHifzAudioRange(
    MushafAudioProvider audio,
    String surahId,
    List<int> verseIds, {
    int verseRepeat = 1,
    int rangeRepeat = 1,
  }) {
    if (verseIds.isEmpty) return;
    setState(() {
      _hifzAudioStartedInSession = true;
    });
    // Release hardware volume-key shutter interception BEFORE audio starts so
    // phone Volume Up/Down buttons work as normal volume controls while playing.
    _syncVolumeShutterInterception(forceAudioActive: true);
    unawaited(_syncDeviceVolume());
    unawaited(
      audio.playRange(
        surahId,
        verseIds,
        verseRepeat: verseRepeat,
        rangeRepeat: rangeRepeat,
      ),
    );
  }

  void _stopHifzAudio(MushafAudioProvider audio) {
    if (mounted) {
      setState(() {
        _hifzAudioStartedInSession = false;
      });
    } else {
      _hifzAudioStartedInSession = false;
    }
    unawaited(
      audio.stop().whenComplete(() {
        if (!mounted) return;
        _syncVolumeShutterInterception();
        unawaited(_syncDeviceVolume());
      }),
    );
  }

  int get _totalPages => getPagesCountForMushaf(_mushafId);

  MushafReadingProvider? _maybeMushafProvider({bool listen = false}) {
    try {
      return Provider.of<MushafReadingProvider>(context, listen: listen);
    } catch (_) {
      return null;
    }
  }

  Future<MushafPage> _getMushafPageFuture(
    int mushafId,
    int pageNumber, {
    bool isDark = false,
    bool v4Tajweed = false,
  }) {
    final key = '$mushafId:$pageNumber:$isDark:$v4Tajweed';
    return _pageFutureCache.putIfAbsent(
      key,
      () => widget.foundationRepository.fetchPage(
        mushafId: mushafId,
        pageNumber: pageNumber,
        isDark: isDark,
        v4Tajweed: v4Tajweed,
      ),
    );
  }

  void _switchHifzMushaf(int newMushafId) {
    if (_mushafId == newMushafId) return;
    final oldMushafId = _mushafId;
    final mappedPage = mapMushafPageBetweenEditions(
      _currentPage,
      fromMushafId: oldMushafId,
      toMushafId: newMushafId,
    );
    final newMaxPages = getPagesCountForMushaf(newMushafId);
    final targetIndex = (mappedPage - 1).clamp(0, newMaxPages - 1);

    _pageFutureCache.clear();
    _mushafPageLinesByPage.clear();
    _mushafLineKeys.clear();

    setState(() {
      _mushafId = newMushafId;
      _currentPage = mappedPage;
      _selectedPage = mappedPage;
    });

    final v4Tajweed = _maybeMushafProvider()?.v4TajweedEnabled ?? false;
    _ensureScriptAssetsLoaded(
      resolveMushafArabicScript(newMushafId, v4TajweedEnabled: v4Tajweed),
    );

    _hifzProvider.setReviewMushafId(newMushafId, fromMushafId: oldMushafId);

    final isNewVerses = _hifzProvider.sessionType == HifzSessionType.newVerses;
    final controller =
        isNewVerses ? _newVersesPageController : _reviewPageController;
    if (controller.hasClients) {
      controller.jumpToPage(targetIndex);
    }

    final mushafProv = _maybeMushafProvider();
    if (mushafProv != null) {
      unawaited(mushafProv.setDisplayMushafId(newMushafId));
    }
    unawaited(
      Provider.of<SettingsProvider>(
        context,
        listen: false,
      ).setPreferredMushafId(newMushafId),
    );
  }

  GlobalKey _keyForVerse(int surah, int verse) {
    return _verseItemKeys.putIfAbsent('$surah:$verse', GlobalKey.new);
  }

  ArabicScriptMode _resolveOneVerseScriptMode({bool listen = false}) {
    final v4Tajweed =
        _maybeMushafProvider(listen: listen)?.v4TajweedEnabled ?? false;
    return resolveMushafArabicScript(
      _mushafId,
      v4TajweedEnabled: v4Tajweed,
    );
  }

  void _ensureScriptAssetsLoaded(ArabicScriptMode mode) {
    if (mode == ArabicScriptMode.indopak &&
        !IndoPakTextService.instance.isLoaded) {
      unawaited(
        IndoPakTextService.instance.ensureLoaded().whenComplete(() {
          if (mounted) setState(() {});
        }),
      );
    }
  }

  ScrollController _scrollControllerForMushafPage({
    required bool isReview,
    required int pageNumber,
  }) {
    final key = '${isReview ? 'r' : 'nv'}_$pageNumber';
    return _mushafLandscapeScrollControllers.putIfAbsent(
      key,
      ScrollController.new,
    );
  }

  GlobalKey _keyForMushafLine({
    required bool isReview,
    required int pageNumber,
    required int lineIndex,
  }) {
    final key = '${isReview ? 'r' : 'nv'}_${pageNumber}_$lineIndex';
    return _mushafLineKeys.putIfAbsent(key, GlobalKey.new);
  }

  int? _resolveTargetLineIndex(
    int pageNumber,
    int surah,
    int ayah, {
    int? wordPosition1Based,
  }) {
    final lines = _mushafPageLinesByPage[pageNumber];
    if (lines == null || lines.isEmpty) return null;
    final verseKey = '$surah:$ayah';
    int? firstLineIdx;
    int? lastLineIdxForVerse;
    for (int i = 0; i < lines.length; i++) {
      for (final w in lines[i]) {
        if (w.verseKey != verseKey) continue;
        firstLineIdx ??= i;
        lastLineIdxForVerse = i;
        if (wordPosition1Based != null && w.position == wordPosition1Based) {
          return i;
        }
      }
    }
    if (wordPosition1Based != null &&
        firstLineIdx != null &&
        lastLineIdxForVerse != null) {
      return wordPosition1Based > 1 ? lastLineIdxForVerse : firstLineIdx;
    }
    return firstLineIdx;
  }

  int _resolveTargetMushafPage(int surah, int ayah, {int? wordPos}) {
    final basePage = getMedinaMushafPageNumber(
      surah,
      ayah,
      mushafId: _mushafId,
    );
    if (wordPos == null || basePage >= _totalPages) return basePage;
    final baseLines = _mushafPageLinesByPage[basePage];
    if (baseLines == null) return basePage;
    final verseKey = '$surah:$ayah';
    for (final line in baseLines) {
      for (final w in line) {
        if (w.verseKey == verseKey && w.position == wordPos) {
          return basePage;
        }
      }
    }
    final nextPage = basePage + 1;
    final nextLines = _mushafPageLinesByPage[nextPage];
    if (nextLines != null) {
      for (final line in nextLines) {
        for (final w in line) {
          if (w.verseKey == verseKey && w.position == wordPos) {
            return nextPage;
          }
        }
      }
    }
    return basePage;
  }

  Future<void> _animateToMushafPage(int targetPage, {bool animate = true}) async {
    final maxPages = _totalPages;
    final clampedPage = targetPage.clamp(1, maxPages);
    final pageIndex = (clampedPage - 1).clamp(0, maxPages - 1);
    final isNewVerses = _hifzProvider.sessionType == HifzSessionType.newVerses;
    final controller =
        isNewVerses ? _newVersesPageController : _reviewPageController;
    final controllerAtTarget = !controller.hasClients ||
        ((controller.page?.round() ?? controller.initialPage) == pageIndex);
    if (_currentPage == clampedPage && controllerAtTarget) return;

    _currentPage = clampedPage;
    _selectedPage = clampedPage;

    if (!mounted) return;

    _isProgrammaticPageChange = true;
    try {
      if (controller.hasClients) {
        if (animate) {
          await controller.animateToPage(
            pageIndex,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeInOutCubic,
          );
        } else {
          controller.jumpToPage(pageIndex);
        }
      }
    } catch (e) {
      debugPrint('Error navigating to page $clampedPage: $e');
    } finally {
      _isProgrammaticPageChange = false;
    }
  }

  void _scrollActiveMushafLineIntoView(
    int surah,
    int ayah, {
    int? wordPos,
    bool forceCenter = false,
    bool animate = true,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isMushafView) return;
      final isReview = _hifzProvider.sessionType == HifzSessionType.review;
      final targetPage =
          _resolveTargetMushafPage(surah, ayah, wordPos: wordPos);
      if (_currentPage != targetPage) {
        _pendingMushafLineScroll = (
          page: targetPage,
          surah: surah,
          ayah: ayah,
          wordPos: wordPos,
          forceCenter: forceCenter,
          animate: animate,
        );
        return;
      }

      final lineIdx = _resolveTargetLineIndex(
        targetPage,
        surah,
        ayah,
        wordPosition1Based: wordPos,
      );
      if (lineIdx == null) {
        _pendingMushafLineScroll = (
          page: targetPage,
          surah: surah,
          ayah: ayah,
          wordPos: wordPos,
          forceCenter: forceCenter,
          animate: animate,
        );
        return;
      }

      final lineKey = _mushafLineKeys[
          '${isReview ? 'r' : 'nv'}_${targetPage}_$lineIdx'];
      final lineContext = lineKey?.currentContext;
      final scrollCtrl = _mushafLandscapeScrollControllers[
          '${isReview ? 'r' : 'nv'}_$targetPage'];
      if (lineContext == null ||
          scrollCtrl == null ||
          !scrollCtrl.hasClients ||
          !scrollCtrl.position.hasViewportDimension) {
        return;
      }

      final lineBox = lineContext.findRenderObject() as RenderBox?;
      final scrollBox =
          scrollCtrl.position.context.storageContext.findRenderObject()
              as RenderBox?;
      if (lineBox == null ||
          scrollBox == null ||
          !lineBox.hasSize ||
          !scrollBox.hasSize) {
        return;
      }

      final topLeft = lineBox.localToGlobal(Offset.zero, ancestor: scrollBox);
      final lineTop = topLeft.dy;
      final lineBottom = lineTop + lineBox.size.height;
      final viewportHeight = scrollBox.size.height;
      if (viewportHeight <= 0) return;

      final isComfortablyVisible = lineTop >= viewportHeight * 0.08 &&
          lineBottom <= viewportHeight * 0.72;
      if (!forceCenter && isComfortablyVisible) {
        return;
      }

      final desiredTop = viewportHeight * 0.22;
      final targetOffset = (scrollCtrl.offset + (lineTop - desiredTop))
          .clamp(0.0, scrollCtrl.position.maxScrollExtent);
      if ((targetOffset - scrollCtrl.offset).abs() < 4.0) return;

      _isProgrammaticMushafScroll = true;
      if (animate) {
        scrollCtrl
            .animateTo(
              targetOffset,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeInOutCubic,
            )
            .whenComplete(() {
          _isProgrammaticMushafScroll = false;
        });
      } else {
        scrollCtrl.jumpTo(targetOffset);
        _isProgrammaticMushafScroll = false;
      }
    });
  }

  Future<void> _followMushafTarget(
    int surah,
    int ayah, {
    int? wordPos,
    bool forceCenter = false,
    bool animate = true,
  }) async {
    final targetPage =
        _resolveTargetMushafPage(surah, ayah, wordPos: wordPos);
    if (_currentPage != targetPage) {
      _pendingMushafLineScroll = (
        page: targetPage,
        surah: surah,
        ayah: ayah,
        wordPos: wordPos,
        forceCenter: forceCenter,
        animate: animate,
      );
      await _animateToMushafPage(targetPage, animate: animate);
      if (!mounted) return;
    }
    _scrollActiveMushafLineIntoView(
      surah,
      ayah,
      wordPos: wordPos,
      forceCenter: forceCenter,
      animate: animate,
    );
  }

  void _registerMushafPageLines({
    required int pageNumber,
    required List<List<MushafWord>> lines,
  }) {
    _mushafPageLinesByPage[pageNumber] = lines;
    final pending = _pendingMushafLineScroll;
    if (pending != null && pending.page == pageNumber) {
      _pendingMushafLineScroll = null;
      _scrollActiveMushafLineIntoView(
        pending.surah,
        pending.ayah,
        wordPos: pending.wordPos,
        forceCenter: pending.forceCenter,
        animate: pending.animate,
      );
    }
  }

  Widget _wrapLandscapeMushafScrollView({
    required bool isReview,
    required int pageNumber,
    required Widget child,
  }) {
    final controller = _scrollControllerForMushafPage(
      isReview: isReview,
      pageNumber: pageNumber,
    );
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (!_isProgrammaticMushafScroll &&
            notification is ScrollUpdateNotification &&
            notification.dragDetails != null &&
            (notification.scrollDelta?.abs() ?? 0) > 1.0) {
          final tracker = _trackerProvider;
          if (tracker != null &&
              tracker.isListening &&
              !_mushafAutoFollowPaused) {
            setState(() {
              _mushafAutoFollowPaused = true;
            });
          }
        }
        return false;
      },
      child: SingleChildScrollView(
        controller: controller,
        child: child,
      ),
    );
  }

  void _scrollToVerse(int surah, int verse, {bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final key = _verseItemKeys['$surah:$verse'];
      final targetContext = key?.currentContext;
      if (targetContext != null) {
        Scrollable.ensureVisible(
          targetContext,
          duration: animate ? const Duration(milliseconds: 350) : Duration.zero,
          curve: Curves.easeInOutCubic,
          alignment: 0.12,
        );
      } else if (_listScrollController.hasClients) {
        final isNewVerses = _hifzProvider.sessionType == HifzSessionType.newVerses;
        int index = 0;
        if (isNewVerses) {
          final startDisplayVerse = _selectedRepeatStart < _selectedStartVerse
              ? _selectedRepeatStart
              : _selectedStartVerse;
          index = (verse - startDisplayVerse).clamp(0, 999);
        } else {
          final step = _hifzProvider.currentReviewStep;
          if (step != null) {
            final verses = _getVersesForReviewStep(step, _hifzProvider.reviewGranularity);
            final idx = verses.indexWhere((v) => v.$1 == surah && v.$2 == verse);
            if (idx >= 0) index = idx;
          }
        }
        final estimatedOffset = (index * 140.0).clamp(0.0, _listScrollController.position.maxScrollExtent);
        if (animate) {
          _listScrollController.animateTo(
            estimatedOffset,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeInOutCubic,
          );
        } else {
          _listScrollController.jumpTo(estimatedOffset);
        }
      }
    });
  }

  (int surah, int verse) _getLatestReadingVerse() {
    final surahNumber = _hifzProvider.currentSurahNumber;

    final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
    if (tracker.isListening) {
      final activeSurah = tracker.activeTrackingSurah ??
          _resolveActiveTrackingBounds(_hifzProvider)?.surahNumber ??
          surahNumber;
      return (activeSurah, tracker.currentExpectedAyah);
    }

    final audio = Provider.of<MushafAudioProvider>(context, listen: false);
    if (audio.currentVerseKey != null) {
      final parts = audio.currentVerseKey!.split(':');
      if (parts.length == 2) {
        final s = int.tryParse(parts[0]) ?? surahNumber;
        final v = int.tryParse(parts[1]);
        if (v != null) return (s, v);
      }
    }

    if (_voiceRevealedVerseKeys.isNotEmpty) {
      final parts = _voiceRevealedVerseKeys.last.split(':');
      if (parts.length == 2) {
        final s = int.tryParse(parts[0]) ?? surahNumber;
        final v = int.tryParse(parts[1]);
        if (v != null) return (s, v);
      }
    }

    if (_voiceRevealedVerses.isNotEmpty) {
      return (surahNumber, _voiceRevealedVerses.last);
    }

    if (_hifzProvider.sessionType == HifzSessionType.newVerses) {
      final task = _hifzProvider.currentTask;
      if (task != null && task.verseNumbers.isNotEmpty) {
        return (surahNumber, task.verseNumbers.first);
      }
      return (surahNumber, _selectedRepeatStart);
    }

    final step = _hifzProvider.currentReviewStep;
    if (step != null) {
      if (step.verseStart != null) {
        return (step.surahNumber ?? surahNumber, step.verseStart!);
      }
      final pageData = getMedinaMushafPageData(
        _currentPage,
        mushafId: _mushafId,
      );
      if (pageData.isNotEmpty) {
        final firstItem = pageData.first;
        return (firstItem['surah'] as int, firstItem['start'] as int);
      }
    }

    return (surahNumber, 1);
  }

  ({int surah, int ayah, int? wordPos, int page}) _getCurrentTargetPosition(
    HifzSessionProvider provider,
    RecitationTrackerProvider tracker,
  ) {
    final bounds = _resolveActiveTrackingBounds(provider);
    if (tracker.isListening) {
      final s = tracker.activeTrackingSurah ??
          bounds?.surahNumber ??
          provider.currentSurahNumber;
      final a = tracker.currentExpectedAyah;
      final wordPos = tracker.getActiveWordPosition1Based(s, a);
      return (
        surah: s,
        ayah: a,
        wordPos: wordPos,
        page: _resolveTargetMushafPage(s, a, wordPos: wordPos),
      );
    }
    if (tracker.hasAnyWordHighlights && bounds != null) {
      final next = _nextUnrevealedVerse(provider) ?? bounds.startAyah;
      final s = bounds.surahNumber;
      final wordPos = tracker.getActiveWordPosition1Based(s, next);
      return (
        surah: s,
        ayah: next,
        wordPos: wordPos,
        page: _resolveTargetMushafPage(s, next, wordPos: wordPos),
      );
    }
    final (s, a) = _getLatestReadingVerse();
    return (
      surah: s,
      ayah: a,
      wordPos: null,
      page: getMedinaMushafPageNumber(s, a, mushafId: _mushafId),
    );
  }

  Future<void> _jumpToCurrentWord() async {
    final tracker =
        _trackerProvider ?? Provider.of<RecitationTrackerProvider>(context, listen: false);
    final target = _getCurrentTargetPosition(_hifzProvider, tracker);
    setState(() {
      _mushafAutoFollowPaused = false;
      _lastAutoFollowedTargetSignature = null;
    });
    HapticFeedback.selectionClick();
    if (_isMushafView) {
      await _followMushafTarget(
        target.surah,
        target.ayah,
        wordPos: target.wordPos,
        forceCenter: true,
        animate: true,
      );
    } else {
      _scrollToVerse(target.surah, target.ayah, animate: true);
    }
  }

  void _onTrackerStateChanged() {
    if (!mounted) return;
    final tracker = _trackerProvider;
    if (tracker == null || !tracker.isListening) {
      _lastAutoFollowedTargetSignature = null;
      return;
    }

    final target = _getCurrentTargetPosition(_hifzProvider, tracker);
    if (_isMushafView) {
      final lineIdx = _resolveTargetLineIndex(
        target.page,
        target.surah,
        target.ayah,
        wordPosition1Based: target.wordPos,
      );
      final sig =
          '${target.surah}:${target.ayah}:${lineIdx ?? 'p${target.page}'}';
      if (sig == _lastAutoFollowedTargetSignature) return;
      _lastAutoFollowedTargetSignature = sig;
      if (_mushafAutoFollowPaused) return;
      unawaited(
        _followMushafTarget(
          target.surah,
          target.ayah,
          wordPos: target.wordPos,
        ),
      );
    } else {
      final sig = '${target.surah}:${target.ayah}';
      if (sig == _lastAutoFollowedTargetSignature) return;
      _lastAutoFollowedTargetSignature = sig;
      if (_mushafAutoFollowPaused) return;
      _scrollToVerse(target.surah, target.ayah, animate: true);
    }
  }

  void _toggleMushafListView() {
    final switchingToListView = _isMushafView;
    setState(() {
      _isMushafView = !_isMushafView;
      _mushafAutoFollowPaused = false;
    });
    if (switchingToListView) {
      final (surah, verse) = _getLatestReadingVerse();
      _scrollToVerse(surah, verse, animate: true);
    } else {
      final tracker = _trackerProvider;
      if (tracker != null && tracker.isListening) {
        final target = _getCurrentTargetPosition(_hifzProvider, tracker);
        unawaited(
          _followMushafTarget(
            target.surah,
            target.ayah,
            wordPos: target.wordPos,
            forceCenter: true,
            animate: false,
          ),
        );
      } else {
        final (surah, verse) = _getLatestReadingVerse();
        final targetPage = getMedinaMushafPageNumber(
          surah,
          verse,
          mushafId: _mushafId,
        );
        if (targetPage != _currentPage) {
          _animateToMushafPage(targetPage, animate: false);
        }
        _scrollActiveMushafLineIntoView(
          surah,
          verse,
          forceCenter: true,
          animate: false,
        );
      }
    }
  }

  void _handleRoundRestartOrStepChange(
    int surah,
    int startAyah, {
    bool animate = true,
  }) {
    _mushafAutoFollowPaused = false;
    _lastAutoFollowedTargetSignature = null;
    if (_isMushafView) {
      unawaited(
        _followMushafTarget(
          surah,
          startAyah,
          wordPos: 1,
          forceCenter: true,
          animate: animate,
        ),
      );
    } else {
      _scrollToVerse(surah, startAyah, animate: animate);
    }
  }

  void _syncToCurrentTaskOrStepStart({bool animate = true}) {
    // When the session just completed, stay on the completed Mushaf page /
    // verse instead of jumping back to Surah 1 (Al-Fatihah).
    if (_hifzProvider.isSessionCompleted) return;
    int surahNumber = _hifzProvider.currentSurahNumber;
    final int startAyah;
    if (_hifzProvider.sessionType == HifzSessionType.newVerses) {
      final task = _hifzProvider.currentTask;
      startAyah = task != null ? task.verseNumbers.first : _selectedRepeatStart;
    } else {
      final step = _hifzProvider.currentReviewStep;
      if (_hifzProvider.reviewGranularity == ReviewGranularity.byPage &&
          step != null) {
        final pageData = getMedinaMushafPageData(
          step.primaryIndex,
          mushafId: _mushafId,
        );
        if (pageData.isNotEmpty) {
          surahNumber = pageData.first['surah']!;
          startAyah = pageData.first['start']!;
        } else {
          startAyah = 1;
        }
      } else {
        surahNumber = step?.surahNumber ?? surahNumber;
        startAyah = step?.verseStart ?? 1;
      }
    }
    _handleRoundRestartOrStepChange(surahNumber, startAyah, animate: animate);
  }

  void _onAudioStateChanged() {
    final audio = _audioProvider;
    if (audio == null) return;
    if (!audio.isPlaying && !audio.isLoading && audio.currentVerseKey == null) {
      _hifzAudioStartedInSession = false;
      _lastObservedAudioVerseKey = null;
      _syncVolumeShutterInterception();
      unawaited(_syncDeviceVolume());
      return;
    }
    _syncVolumeShutterInterception();
    if (!_hifzAudioStartedInSession || !audio.isPlaying) return;

    // Audio Guide Feedback Protection: pause voice tracking during model recitation
    final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
    if (tracker.isListening) {
      tracker.toggleVoiceTracking(false);
    }

    final key = audio.currentVerseKey;
    if (key == null || key == _lastObservedAudioVerseKey) return;
    _lastObservedAudioVerseKey = key;

    final parts = key.split(':');
    if (parts.length != 2) return;
    final surah = int.tryParse(parts[0]);
    final verse = int.tryParse(parts[1]);
    if (surah == null || verse == null) return;

    final targetPage = getMedinaMushafPageNumber(
      surah,
      verse,
      mushafId: _mushafId,
    );
    if (_isMushafView) {
      if (!_mushafAutoFollowPaused) {
        if (targetPage != _currentPage) {
          _animateToMushafPage(targetPage, animate: true);
        }
        _scrollActiveMushafLineIntoView(surah, verse, animate: true);
      }
    } else {
      _scrollToVerse(surah, verse, animate: true);
    }
  }

  bool _isVerseHidden(int verseNum, HifzTask? currentTask) {
    if (_hifzProvider.isPeekActive) {
      return false;
    }

    final isReview = _hifzProvider.sessionType == HifzSessionType.review;
    if (isReview) {
      // In review mode: only hidden when in hidden review phase
      if (!_hifzProvider.isTargetHidden) {
        return false;
      }
      return !_voiceRevealedVerses.contains(verseNum);
    }

    if (verseNum < _selectedRepeatStart || verseNum > _selectedEndVerse) {
      return false;
    }

    // In New Verses mode:
    if (currentTask == null) return false;
    final targetVerse = currentTask.verseNumbers.last;
    if (verseNum > targetVerse) {
      // Future verses in progressive memorization are hidden
      return true;
    }

    final bool isStageHidden;
    if (verseNum < targetVerse) {
      if (currentTask.type == TaskType.cumulativeLink) {
        isStageHidden = _hifzProvider.isTargetHidden;
      } else {
        isStageHidden = false;
      }
    } else {
      isStageHidden = _hifzProvider.isTargetHidden;
    }

    if (!isStageHidden) {
      return false;
    }

    return !_voiceRevealedVerses.contains(verseNum);
  }

  bool _isWordHidden(int verseNum, int wordPosition, HifzTask? currentTask) {
    if (_hifzProvider.isPeekActive) {
      return false;
    }

    if (currentTask == null) return false;

    // Hint: reveal 1st word only
    if (_hintedVerse != null && verseNum == _hintedVerse) {
      return wordPosition != 1;
    }

    if (verseNum < _selectedRepeatStart || verseNum > _selectedEndVerse) {
      return false;
    }

    final targetVerse = currentTask.verseNumbers.last;
    if (verseNum > targetVerse) {
      // Future verses in progressive memorization are completely hidden
      return true;
    }

    if (verseNum < targetVerse) {
      if (currentTask.type == TaskType.cumulativeLink) {
        if (!_hifzProvider.isTargetHidden) return false;
        return !_voiceRevealedVerses.contains(verseNum);
      } else {
        return false;
      }
    }

    // verseNum == targetVerse (the active target verse)
    if (!currentTask.isChunk) {
      if (!_hifzProvider.isTargetHidden) return false;
      return !_voiceRevealedVerses.contains(verseNum);
    }

    // It's a sub-verse chunk task!
    final startWord = currentTask.startWordPosition ?? 1;
    final endWord = currentTask.endWordPosition ?? 999;

    // Words beyond this chunk in the verse are future unreached words
    if (wordPosition > endWord) {
      return true;
    }

    // Words before this chunk in the same verse:
    // Keep them visible (dimmed by the rendering layer) so the user sees context
    // of already-memorized portions, matching how earlier verses stay visible.
    if (wordPosition < startWord) {
      return false;
    }

    // Inside current chunk [startWord..endWord]
    if (!_hifzProvider.isTargetHidden) {
      return false;
    }

    return !_voiceRevealedVerses.contains(verseNum);
  }

  bool _isWordHighlighted(int verseNum, int wordPosition, HifzTask? currentTask) {
    if (currentTask == null) return false;
    if (!currentTask.verseNumbers.contains(verseNum)) return false;

    if (!currentTask.isChunk) {
      return true;
    }

    final startWord = currentTask.startWordPosition ?? 1;
    final endWord = currentTask.endWordPosition ?? 999;

    return wordPosition >= startWord && wordPosition <= endWord;
  }

  bool _isWordDimmed(int verseNum, int wordPosition, HifzTask? currentTask) {
    if (currentTask == null) return false;
    if (!currentTask.verseNumbers.contains(verseNum)) return false;

    if (!currentTask.isChunk) {
      return false;
    }

    final startWord = currentTask.startWordPosition ?? 1;
    return wordPosition < startWord;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentPage = widget.initialPage;
    _selectedPage = widget.initialPage;
    _chunkLongVerses = widget.resumeSessionSnapshot != null
        ? widget.resumeSessionSnapshot!.nvChunkLongVerses
        : widget.chunkLongVerses;

    _chromeAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1.0, // start visible
    );
    _chromeAnim = CurvedAnimation(
      parent: _chromeAnimController,
      curve: Curves.easeInOut,
    );

    // Apply initial input mode (Bluetooth shutter / BLE ring / in-app tally)
    _applyInputModeSettings();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _syncChromeForOrientation();
        TajweedService.load();
        _applyInputModeSettings();
        unawaited(_syncDeviceVolume());
        if (widget.resumeSessionSnapshot == null) {
          _checkForResumableSession();
        }

        // Ensure recitation tracking is strictly stopped when entering a session
        final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
        if (tracker.isListening) {
          tracker.stopTracking();
        }

        // Warm up recitation engine in the background
        final settings = Provider.of<SettingsProvider>(context, listen: false);
        if (settings.voiceRecitationEnabled && !tracker.isEngineReady) {
          tracker.initializeEngine();
        }

        // Warm up selected primary translation in the background
        final transManager = Provider.of<TranslationManagerProvider>(context, listen: false);
        transManager.loadTranslationIntoCache(settings.primaryTranslationId);
      }
    });

    final providerMushaf = _maybeMushafProvider()?.displayMushafId;
    final candidateMushaf =
        widget.resumeSessionSnapshot?.reviewTargetParams?.mushafId ??
        widget.reviewTargetParams?.mushafId ??
        providerMushaf ??
        2;
    _mushafId = visibleMushafTypeIds.contains(candidateMushaf)
        ? candidateMushaf
        : 2;

    if (widget.resumeSessionSnapshot != null) {
      final snap = widget.resumeSessionSnapshot!;
      final restored = snap.sessionType == HifzSessionType.newVerses
          ? HifzSessionProvider(
              surahNumber: snap.nvSurahNumber ?? widget.surahNumber,
              repeatStart: snap.nvRepeatStart ?? widget.startVerse,
              startVerse: snap.nvStartVerse ?? widget.startVerse,
              endVerse: snap.nvEndVerse ?? widget.endVerse,
              sessionId: snap.sessionId,
              chunkLongVerses: _chunkLongVerses,
            )
          : HifzSessionProvider.review(
              granularity: snap.reviewGranularity ?? ReviewGranularity.bySurah,
              targetParams: snap.reviewTargetParams ??
                  ReviewTargetParams.bySurah(startSurah: 100, endSurah: 114),
              sessionId: snap.sessionId,
            );
      restored.restoreFromSnapshot(snap);
      _hifzProvider = restored;

      if (snap.sessionType == HifzSessionType.newVerses) {
        _isSurahMode = true;
        _selectedRepeatStart = snap.nvRepeatStart ?? widget.startVerse;
        _selectedStartVerse = snap.nvStartVerse ?? widget.startVerse;
        _selectedEndVerse = snap.nvEndVerse ?? widget.endVerse;
        final targetSurah = snap.nvSurahNumber ?? widget.surahNumber;
        final resumeVerse = snap.currentVerse ??
            restored.currentTask?.verseNumbers.first ??
            _selectedStartVerse;
        _currentPage = getMedinaMushafPageNumber(
          targetSurah,
          resumeVerse,
          mushafId: _mushafId,
        );
        _selectedPage = _currentPage;
      } else {
        _isSurahMode = true;
        final step = restored.currentReviewStep;
        if (step != null) {
          if (snap.reviewGranularity == ReviewGranularity.byPage) {
            _currentPage = step.primaryIndex;
          } else {
            final surah = step.surahNumber ?? step.primaryIndex;
            final verse = step.verseStart ?? 1;
            _currentPage = getMedinaMushafPageNumber(
              surah,
              verse,
              mushafId: _mushafId,
            );
          }
        } else {
          _currentPage = widget.initialPage;
        }
        _selectedPage = _currentPage;
        _selectedRepeatStart = 1;
        _selectedStartVerse = 1;
        _selectedEndVerse = 1;
      }
    } else if (widget.initialSessionType == HifzSessionType.newVerses) {
      _isSurahMode = widget.isSurahMode ?? true;
      _selectedRepeatStart = widget.repeatStart ?? widget.startVerse;
      _selectedStartVerse = widget.startVerse;
      _selectedEndVerse = widget.endVerse;
      _currentPage = _isSurahMode
          ? getMedinaMushafPageNumber(
              widget.surahNumber,
              _selectedStartVerse,
              mushafId: _mushafId,
            )
          : widget.initialPage;
      _selectedPage = _currentPage;
      _hifzProvider = HifzSessionProvider(
        surahNumber: widget.surahNumber,
        repeatStart: _selectedRepeatStart,
        startVerse: _selectedStartVerse,
        endVerse: _selectedEndVerse,
        chunkLongVerses: _chunkLongVerses,
      );
    } else if (widget.initialSessionType == HifzSessionType.review) {
      _selectedRepeatStart = 1;
      _selectedStartVerse = 1;
      _selectedEndVerse = 1;
      _hifzProvider = HifzSessionProvider.review(
        granularity: widget.reviewGranularity!,
        targetParams: widget.reviewTargetParams!,
      );
      final step = _hifzProvider.currentReviewStep;
      if (step != null) {
        if (widget.reviewGranularity == ReviewGranularity.byPage) {
          _currentPage = step.primaryIndex;
        } else {
          final surah = step.surahNumber ?? step.primaryIndex;
          final verse = step.verseStart ?? 1;
          _currentPage = getMedinaMushafPageNumber(
            surah,
            verse,
            mushafId: _mushafId,
          );
        }
      } else {
        _currentPage = widget.initialPage;
      }
      _selectedPage = _currentPage;
    } else {
      _isSurahMode = widget.isSurahMode ?? true;
      _selectedRepeatStart = widget.repeatStart ?? widget.startVerse;
      _selectedStartVerse = widget.startVerse;
      _selectedEndVerse = widget.endVerse;
      _currentPage = _isSurahMode
          ? getMedinaMushafPageNumber(
              widget.surahNumber,
              _selectedStartVerse,
              mushafId: _mushafId,
            )
          : widget.initialPage;
      _selectedPage = _currentPage;
      _hifzProvider = HifzSessionProvider(
        surahNumber: widget.surahNumber,
        repeatStart: _selectedRepeatStart,
        startVerse: _selectedStartVerse,
        endVerse: _selectedEndVerse,
        chunkLongVerses: _chunkLongVerses,
      );
    }

    final initialPageIndex = (_currentPage - 1).clamp(0, _totalPages - 1);
    _newVersesPageController = PageController(
      initialPage: initialPageIndex,
      keepPage: false,
    );
    _reviewPageController = PageController(
      initialPage: initialPageIndex,
      keepPage: false,
    );

    if (_hifzProvider.sessionType == HifzSessionType.newVerses) {
      _loadVerseChunks(syncAfterHydration: widget.resumeSessionSnapshot != null);
    }
  }

  Future<void> _loadVerseChunks({
    bool regenerate = true,
    bool syncAfterHydration = false,
  }) async {
    if (!_chunkLongVerses) {
      if (mounted) {
        setState(() {
          _verseChunksMap = {};
        });
      }
      if (regenerate) {
        _hifzProvider.setVerseChunks({}, enable: false);
        if (syncAfterHydration) {
          _syncToCurrentTaskOrStepStart(animate: false);
        }
      }
      return;
    }
    final surah = _hifzProvider.surahNumber;
    final start = _selectedStartVerse;
    final end = _selectedEndVerse;
    try {
      final chunksMap = await WaqfChunkerService.getChunksForVerseRange(
        surah: surah,
        startVerse: start,
        endVerse: end,
        enabled: true,
      );
      if (!mounted) return;
      setState(() {
        _verseChunksMap = chunksMap;
      });
      if (regenerate) {
        _hifzProvider.setVerseChunks(chunksMap, enable: true);
        if (syncAfterHydration) {
          _syncToCurrentTaskOrStepStart(animate: false);
        }
      }
    } catch (e) {
      debugPrint('Error loading verse chunks: $e');
    }
  }

  void _handleRemoteShutterTrigger() {
    final audio = Provider.of<MushafAudioProvider>(context, listen: false);
    if (audio.isPlaying) return;
    if (_suppressShutterUntil != null &&
        DateTime.now().isBefore(_suppressShutterUntil!)) {
      return;
    }

    final now = DateTime.now();
    if (_lastShutterClickTime != null &&
        now.difference(_lastShutterClickTime!).inMilliseconds < 450) {
      return;
    }
    _lastShutterClickTime = now;
    if (mounted && !_hifzProvider.isSessionCompleted) {
      _handleIncrementOrAdvance();
      HapticFeedback.lightImpact();
    }
  }

  KeyEventResult _handleHardwareKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (!_shouldInterceptVolumeShutter()) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final isShutterKey = key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.audioVolumeUp ||
        key == LogicalKeyboardKey.audioVolumeDown;
    if (!isShutterKey) return KeyEventResult.ignored;
    _handleRemoteShutterTrigger();
    return KeyEventResult.handled;
  }

  bool _shouldInterceptVolumeShutter({
    MushafAudioProvider? audioOverride,
    bool forceAudioActive = false,
  }) {
    if (!mounted) return false;
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    if (settings.hifzInputMode != HifzInputMode.bluetoothShutter) {
      return false;
    }
    if (forceAudioActive) return false;
    final audio = audioOverride ??
        _audioProvider ??
        Provider.of<MushafAudioProvider>(context, listen: false);
    final isAudioActive = audio.isPlaying ||
        audio.isLoading ||
        (_hifzAudioStartedInSession && audio.currentVerseKey != null);
    return !isAudioActive;
  }

  void _syncVolumeShutterInterception({
    bool forceRefresh = false,
    bool forceAudioActive = false,
  }) {
    final shouldIntercept = _shouldInterceptVolumeShutter(
      forceAudioActive: forceAudioActive,
    );
    if (!forceRefresh && shouldIntercept == _volumeShutterInterceptActive) {
      return;
    }
    _volumeShutterInterceptActive = shouldIntercept;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _channel.invokeMethod<void>('setInputMode', {
        'mode': shouldIntercept ? 'bluetoothShutter' : 'none',
      }).catchError((Object _) {});
    }

    if (shouldIntercept) {
      _suppressShutterUntil =
          DateTime.now().add(const Duration(milliseconds: 900));
      _channel.setMethodCallHandler((call) async {
        if (call.method == "keyClick") {
          _handleRemoteShutterTrigger();
        }
      });
      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.iOS &&
          !_isVolumeListenerAttached) {
        _isVolumeListenerAttached = true;
        VolumeKeyBoard.instance.addListener((_) {
          if (mounted) {
            _handleRemoteShutterTrigger();
          }
        }).catchError((Object e) {
          _isVolumeListenerAttached = false;
          debugPrint('Unable to attach iOS VolumeKeyBoard listener: $e');
        });
      }
    } else {
      _channel.setMethodCallHandler(null);
      _detachVolumeKeyBoard();
    }
  }

  void _detachVolumeKeyBoard() {
    if (!_isVolumeListenerAttached) return;
    _isVolumeListenerAttached = false;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      VolumeKeyBoard.instance.removeListener().catchError((Object _) {});
    }
  }

  void _applyInputModeSettings() {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final inputMode = settings.hifzInputMode;

    // 1 & 2. Sync native volume-key shutter interception (auto-paused while audio is active)
    _syncVolumeShutterInterception(forceRefresh: true);

    // 3. Dynamically attach or detach BLE Smart Ring listener
    final bleProvider = Provider.of<BleRemoteProvider>(context, listen: false);
    if (inputMode == HifzInputMode.bleSmartRing) {
      _lastBleClickCount = bleProvider.clickCount;
      if (!_isBleListenerAttached) {
        bleProvider.addListener(_onBleClick);
        _isBleListenerAttached = true;
      }
    } else {
      if (_isBleListenerAttached) {
        bleProvider.removeListener(_onBleClick);
        _isBleListenerAttached = false;
      }
    }

    // 4. Update wakelock
    _updateWakelockState();

    // 5. Update word-by-word visibility
    _showWbw = settings.showWordByWord;
  }

  void _updateWakelockState() {
    if (!mounted) return;
    final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    if (tracker.isListening || settings.keepAwake) {
      WakelockPlus.enable();
    } else {
      WakelockPlus.disable();
    }
  }

  void _toggleVoiceRecitationMic(RecitationTrackerProvider tracker) async {
    if (tracker.isListening) {
      _suppressShutterUntil =
          DateTime.now().add(const Duration(milliseconds: 1500));
      await tracker.stopTracking();
      _hintedVerse = null;
      _hintedVerseKey = null;
      _updateWakelockState();
      if (mounted) setState(() {});
      return;
    }

    if (!_hifzProvider.isVoiceTrackingEligible) {
      return;
    }

    if (tracker.isStartingMic) {
      return;
    }

    if (tracker.isInitializing) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Recitation engine is warming up, please wait a moment...'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    final bounds = _resolveActiveTrackingBounds(_hifzProvider);
    if (bounds == null) return;
    final int surahNumber = bounds.surahNumber;
    final int startAyah = bounds.startAyah;
    final int endAyah = bounds.endAyah;
    final int totalNeeded = bounds.totalNeeded;

    final int? firstUnrevealed = _nextUnrevealedVerse(_hifzProvider);
    final int revealedCount = _revealedCountInBounds(bounds);
    final bool hasPriorPageSegmentsRevealed =
        _hifzProvider.sessionType == HifzSessionType.review &&
        _hifzProvider.reviewGranularity == ReviewGranularity.byPage &&
        _voiceRevealedVerseKeys.isNotEmpty &&
        _hasUnrevealedSegmentOnCurrentPage(_hifzProvider);
    final bool isMidSessionResume =
        ((revealedCount > 0 && revealedCount < totalNeeded) ||
            hasPriorPageSegmentsRevealed) &&
        firstUnrevealed != null;

    final int initialExpectedAyah;
    if (_hifzProvider.isLightReview) {
      initialExpectedAyah =
          (isMidSessionResume ? firstUnrevealed : null) ?? startAyah;
      _syncRevealedVersesForSurah(surahNumber);
      _lastSkippedVerse = null;
      _hintedVerse = null;
      _hintedVerseKey = null;
    } else if (isMidSessionResume) {
      initialExpectedAyah = firstUnrevealed;
      _syncRevealedVersesForSurah(surahNumber);
      _lastSkippedVerse = null;
      _hintedVerse = null;
      _hintedVerseKey = null;
    } else {
      _voiceRevealedVerses.clear();
      _voiceRevealedVerseKeys.clear();
      _voiceSkippedVerseKeys.clear();
      _lastSkippedVerse = null;
      _hintedVerse = null;
      _hintedVerseKey = null;
      initialExpectedAyah = startAyah;
    }

    // Suppress OS volume/route-change callbacks emitted while iOS switches AVAudioSession
    // into PlayAndRecord mode so shutter listeners cannot fire a false tally on mic start.
    _suppressShutterUntil =
        DateTime.now().add(const Duration(milliseconds: 1800));

    try {
      WakelockPlus.enable();
      await tracker.startTracking(
        surah: surahNumber,
        startAyah: startAyah,
        endAyah: endAyah,
        initialExpectedAyah: initialExpectedAyah,
        sensitivity: RecitationSensitivity.balanced,
        adaptiveNoise: true,
        preserveHighlights: _hifzProvider.isLightReview,
        onWordProgress: (event) {
          if (!mounted) return;
          setState(() {});
        },
        onVerseMatched: (ayah) {
          if (!mounted || _isCompletingRevealedRound || _isTransitioningStep) return;
          final activeBounds = _resolveActiveTrackingBounds(_hifzProvider);
          if (activeBounds == null) return;
          final sNum = activeBounds.surahNumber;
          final endA = activeBounds.endAyah;

          setState(() {
            _voiceRevealedVerses.add(ayah);
            _voiceRevealedVerseKeys.add('$sNum:$ayah');
            _lastSkippedVerse = null;
            if (_hintedVerse == ayah &&
                (_hintedVerseKey == null || _hintedVerseKey == '$sNum:$ayah')) {
              _hintedVerse = null;
              _hintedVerseKey = null;
            }
          });
          HapticFeedback.lightImpact();

          if (_revealedCountInBounds(activeBounds) >= activeBounds.totalNeeded) {
            if (_hasUnrevealedSegmentOnCurrentPage(_hifzProvider)) {
              _advanceToNextPageSegment(tracker);
            } else {
              _completeRevealedRound(
                surahNumber: sNum,
                startAyah: _firstStartAyahOfCurrentStep(_hifzProvider),
                tracker: tracker,
              );
            }
          } else {
            final nextAyah = ayah + 1;
            if (nextAyah <= endA) {
              _navigateToAyah(sNum, nextAyah, delayed: true);
            }
          }
        },
        onVerseSkipped: (expectedAyah, jumpedToAyah) {
          if (!mounted || _isCompletingRevealedRound || _isTransitioningStep) return;
          final activeBounds = _resolveActiveTrackingBounds(_hifzProvider);
          if (activeBounds == null) return;
          final sNum = activeBounds.surahNumber;
          final endA = activeBounds.endAyah;

          if (_hifzProvider.isLightReview) {
            HapticFeedback.mediumImpact();
            for (int v = expectedAyah; v < jumpedToAyah; v++) {
              tracker.revealAndFlagUnmatchedWords(sNum, v);
            }
            setState(() {
              for (int v = expectedAyah; v < jumpedToAyah; v++) {
                _voiceRevealedVerses.add(v);
                _voiceRevealedVerseKeys.add('$sNum:$v');
                _weakOrAssistedVerses.add(v);
                _weakOrAssistedVerseKeys.add('$sNum:$v');
                _voiceSkippedVerseKeys.add('$sNum:$v');
              }
              _voiceRevealedVerses.add(jumpedToAyah);
              _voiceRevealedVerseKeys.add('$sNum:$jumpedToAyah');
              _lastSkippedVerse = null;
              if (_hintedVerse == expectedAyah || _hintedVerse == jumpedToAyah) {
                _hintedVerse = null;
                _hintedVerseKey = null;
              }
            });

            if (_revealedCountInBounds(activeBounds) >=
                    activeBounds.totalNeeded ||
                jumpedToAyah >= endA) {
              if (_hasUnrevealedSegmentOnCurrentPage(_hifzProvider)) {
                _advanceToNextPageSegment(tracker);
              } else {
                _completeRevealedRound(
                  surahNumber: sNum,
                  startAyah: _firstStartAyahOfCurrentStep(_hifzProvider),
                  tracker: tracker,
                );
              }
            } else {
              final nextAyah = jumpedToAyah + 1;
              tracker.setExpectedAyah(nextAyah);
              _navigateToAyah(sNum, nextAyah, delayed: true);
            }
            return;
          }

          HapticFeedback.heavyImpact();
          setState(() {
            _lastSkippedVerse = expectedAyah;
          });
        },
      );

      _suppressShutterUntil =
          DateTime.now().add(const Duration(milliseconds: 800));
      _mushafAutoFollowPaused = false;
      _lastAutoFollowedTargetSignature = null;

      if (_isMushafView) {
        final wordPos =
            tracker.getActiveWordPosition1Based(surahNumber, initialExpectedAyah);
        unawaited(
          _followMushafTarget(
            surahNumber,
            initialExpectedAyah,
            wordPos: wordPos,
            forceCenter: true,
            animate: true,
          ),
        );
      } else {
        _scrollToVerse(surahNumber, initialExpectedAyah, animate: true);
      }
    } catch (e) {
      _updateWakelockState();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start voice tracking: $e')),
        );
      }
    }
    _updateWakelockState();
    if (mounted) setState(() {});
  }

  bool _isVerseSettledInTracking(int surah, int verse) {
    final key = '$surah:$verse';
    return _voiceRevealedVerseKeys.contains(key) ||
        _voiceSkippedVerseKeys.contains(key);
  }

  ({int surahNumber, int startAyah, int endAyah, int totalNeeded})?
      _resolveActiveTrackingBounds(HifzSessionProvider provider) {
    if (provider.sessionType == HifzSessionType.review) {
      final step = provider.currentReviewStep;
      if (provider.reviewGranularity == ReviewGranularity.byPage &&
          step != null) {
        final pageData = getMedinaMushafPageData(
          step.primaryIndex,
          mushafId: _mushafId,
        );
        if (pageData.isEmpty) return null;
        final item = pageData.firstWhere(
          (seg) {
            final s = seg['surah']!;
            final start = seg['start']!;
            final end = seg['end']!;
            for (int v = start; v <= end; v++) {
              if (!_isVerseSettledInTracking(s, v)) {
                return true;
              }
            }
            return false;
          },
          orElse: () => pageData.last,
        );
        final s = item['surah']!;
        final start = item['start']!;
        final end = item['end']!;
        return (
          surahNumber: s,
          startAyah: start,
          endAyah: end,
          totalNeeded: (end - start + 1).clamp(1, 300),
        );
      }
      final surahNumber = step?.surahNumber ?? provider.currentSurahNumber;
      final startAyah = step?.verseStart ?? 1;
      final endAyah = step?.verseEnd ?? qcf.getVerseCount(surahNumber);
      return (
        surahNumber: surahNumber,
        startAyah: startAyah,
        endAyah: endAyah,
        totalNeeded: (endAyah - startAyah + 1).clamp(1, 300),
      );
    }

    final surahNumber = provider.currentSurahNumber;
    final task = provider.currentTask;
    if (task != null) {
      final startAyah = task.verseNumbers.first;
      final endAyah = task.verseNumbers.last;
      return (
        surahNumber: surahNumber,
        startAyah: startAyah,
        endAyah: endAyah,
        totalNeeded: task.verseNumbers.length,
      );
    }
    return (
      surahNumber: surahNumber,
      startAyah: _selectedRepeatStart,
      endAyah: _selectedEndVerse,
      totalNeeded: (_selectedEndVerse - _selectedRepeatStart + 1).clamp(1, 300),
    );
  }

  bool _hasUnrevealedSegmentOnCurrentPage(HifzSessionProvider provider) {
    if (provider.sessionType != HifzSessionType.review ||
        provider.reviewGranularity != ReviewGranularity.byPage) {
      return false;
    }
    final step = provider.currentReviewStep;
    if (step == null) return false;
    final pageData = getMedinaMushafPageData(
      step.primaryIndex,
      mushafId: _mushafId,
    );
    for (final seg in pageData) {
      final s = seg['surah']!;
      final start = seg['start']!;
      final end = seg['end']!;
      for (int v = start; v <= end; v++) {
        if (!_isVerseSettledInTracking(s, v)) {
          return true;
        }
      }
    }
    return false;
  }

  int _firstStartAyahOfCurrentStep(HifzSessionProvider provider) {
    final step = provider.currentReviewStep;
    if (provider.sessionType == HifzSessionType.review &&
        provider.reviewGranularity == ReviewGranularity.byPage &&
        step != null) {
      final pageData = getMedinaMushafPageData(
        step.primaryIndex,
        mushafId: _mushafId,
      );
      if (pageData.isNotEmpty) {
        return pageData.first['start']!;
      }
    }
    return _resolveActiveTrackingBounds(provider)?.startAyah ?? 1;
  }

  void _syncRevealedVersesForSurah(int surahNumber) {
    _voiceRevealedVerses.clear();
    final prefix = '$surahNumber:';
    for (final key in _voiceRevealedVerseKeys) {
      if (key.startsWith(prefix)) {
        final v = int.tryParse(key.substring(prefix.length));
        if (v != null) _voiceRevealedVerses.add(v);
      }
    }
  }

  void _navigateToAyah(int surahNumber, int ayah, {bool delayed = false}) {
    if (_mushafAutoFollowPaused) return;
    final tracker = _trackerProvider;
    final wordPos = (tracker != null && tracker.isListening)
        ? tracker.getActiveWordPosition1Based(surahNumber, ayah)
        : 1;
    if (_isMushafView) {
      void runFollow() {
        if (!mounted || !_isMushafView || _mushafAutoFollowPaused) return;
        unawaited(
          _followMushafTarget(
            surahNumber,
            ayah,
            wordPos: wordPos,
            animate: true,
          ),
        );
      }

      final targetPage =
          _resolveTargetMushafPage(surahNumber, ayah, wordPos: wordPos);
      if (delayed && targetPage != _currentPage) {
        Future.delayed(const Duration(milliseconds: 350), runFollow);
      } else {
        runFollow();
      }
    } else {
      _scrollToVerse(surahNumber, ayah, animate: true);
    }
  }

  void _advanceToNextPageSegment(RecitationTrackerProvider? tracker) {
    final nextBounds = _resolveActiveTrackingBounds(_hifzProvider);
    if (nextBounds == null) return;
    setState(() {
      _syncRevealedVersesForSurah(nextBounds.surahNumber);
    });
    if (tracker != null && tracker.isListening) {
      tracker.updateActiveRange(
        surah: nextBounds.surahNumber,
        startAyah: nextBounds.startAyah,
        endAyah: nextBounds.endAyah,
        initialExpectedAyah: nextBounds.startAyah,
      );
    }
    _navigateToAyah(nextBounds.surahNumber, nextBounds.startAyah, delayed: true);
  }

  int? _nextUnrevealedVerse(HifzSessionProvider provider) {
    final bounds = _resolveActiveTrackingBounds(provider);
    if (bounds == null) return null;
    for (int v = bounds.startAyah; v <= bounds.endAyah; v++) {
      final isSettled =
          _isVerseSettledInTracking(bounds.surahNumber, v) ||
              (provider.reviewGranularity != ReviewGranularity.byPage &&
                  _voiceRevealedVerses.contains(v));
      if (!isSettled) {
        return v;
      }
    }
    return null;
  }

  int _revealedCountInBounds(
    ({int surahNumber, int startAyah, int endAyah, int totalNeeded}) bounds,
  ) {
    int count = 0;
    for (int v = bounds.startAyah; v <= bounds.endAyah; v++) {
      final isSettled =
          _isVerseSettledInTracking(bounds.surahNumber, v) ||
              (_hifzProvider.reviewGranularity != ReviewGranularity.byPage &&
                  _voiceRevealedVerses.contains(v));
      if (isSettled) {
        count++;
      }
    }
    return count;
  }

  void _completeRevealedRound({
    required int surahNumber,
    required int startAyah,
    RecitationTrackerProvider? tracker,
    Duration resetDelay = const Duration(milliseconds: 950),
  }) {
    if (_isCompletingRevealedRound) return;
    setState(() => _isCompletingRevealedRound = true);
    _handleIncrementOrAdvance(clearVoiceImmediately: false);
    Future.delayed(resetDelay, () {
      if (!mounted || _isTransitioningStep || !_isCompletingRevealedRound) {
        return;
      }
      _isCompletingRevealedRound = false;
      final effectiveTracker =
          tracker ?? Provider.of<RecitationTrackerProvider>(context, listen: false);
      effectiveTracker.clearWordHighlights();
      setState(() {
        _voiceRevealedVerses.clear();
        _voiceRevealedVerseKeys.clear();
        _voiceSkippedVerseKeys.clear();
        _hintedVerse = null;
        _hintedVerseKey = null;
      });
      final resetBounds = _resolveActiveTrackingBounds(_hifzProvider);
      final nextSurah = resetBounds?.surahNumber ?? surahNumber;
      final nextStart = resetBounds?.startAyah ?? startAyah;
      if (effectiveTracker.isListening) {
        if (resetBounds != null && resetBounds.surahNumber != surahNumber) {
          effectiveTracker.updateActiveRange(
            surah: resetBounds.surahNumber,
            startAyah: resetBounds.startAyah,
            endAyah: resetBounds.endAyah,
            initialExpectedAyah: resetBounds.startAyah,
          );
        } else {
          effectiveTracker.setExpectedAyah(nextStart);
        }
      }
      _handleRoundRestartOrStepChange(nextSurah, nextStart);
    });
  }

  void _revealNextHiddenVerse(HifzSessionProvider provider) {
    if (_isTransitioningStep || _isCompletingRevealedRound) return;
    final bounds = _resolveActiveTrackingBounds(provider);
    if (bounds == null) return;
    final nextVerse = _nextUnrevealedVerse(provider);
    if (nextVerse == null) return;

    setState(() {
      _voiceRevealedVerses.add(nextVerse);
      _voiceRevealedVerseKeys.add('${bounds.surahNumber}:$nextVerse');
      if (_hintedVerse == nextVerse &&
          (_hintedVerseKey == null ||
              _hintedVerseKey == '${bounds.surahNumber}:$nextVerse')) {
        _hintedVerse = null;
        _hintedVerseKey = null;
      }
    });
    HapticFeedback.lightImpact();

    if (_revealedCountInBounds(bounds) >= bounds.totalNeeded) {
      if (_hasUnrevealedSegmentOnCurrentPage(provider)) {
        _advanceToNextPageSegment(null);
        return;
      }
      // Revealing the final verse in the range completes 1 repetition round.
      _completeRevealedRound(
        surahNumber: bounds.surahNumber,
        startAyah: _firstStartAyahOfCurrentStep(provider),
      );
      return;
    }

    final lookaheadVerse =
        nextVerse < bounds.endAyah ? nextVerse + 1 : nextVerse;
    _navigateToAyah(bounds.surahNumber, lookaheadVerse);
  }

  void _handleHintCurrentVerse(RecitationTrackerProvider tracker) {
    if (!tracker.isListening || _isCompletingRevealedRound || _isTransitioningStep) return;
    final stuckAyah = tracker.currentExpectedAyah;
    final bounds = _resolveActiveTrackingBounds(_hifzProvider);
    if (bounds == null) return;
    tracker.hintNextWord(bounds.surahNumber, stuckAyah);
    setState(() {});
    HapticFeedback.lightImpact();
  }

  void _handleSkipCurrentVerse(RecitationTrackerProvider tracker) {
    if (!tracker.isListening || _isCompletingRevealedRound || _isTransitioningStep) return;

    final stuckAyah = tracker.currentExpectedAyah;
    final bounds = _resolveActiveTrackingBounds(_hifzProvider);
    if (bounds == null) return;
    final int surahNumber = bounds.surahNumber;
    final int endAyah = bounds.endAyah;
    final int totalNeeded = bounds.totalNeeded;

    // Preserve matched green words and flag all unmatched words red across all modes.
    tracker.revealAndFlagUnmatchedWords(surahNumber, stuckAyah);
    setState(() {
      _voiceRevealedVerses.add(stuckAyah);
      _voiceRevealedVerseKeys.add('$surahNumber:$stuckAyah');
      _weakOrAssistedVerses.add(stuckAyah);
      _weakOrAssistedVerseKeys.add('$surahNumber:$stuckAyah');
      _hintedVerse = null;
      _hintedVerseKey = null;
      _lastSkippedVerse = null;
    });

    HapticFeedback.mediumImpact();

    // Advance expected verse target if within range
    if (stuckAyah < endAyah) {
      tracker.setExpectedAyah(stuckAyah + 1);
    }

    // If all verses in the set are revealed, advance segment or repetition round
    if (_revealedCountInBounds(bounds) >= totalNeeded) {
      if (_hasUnrevealedSegmentOnCurrentPage(_hifzProvider)) {
        _advanceToNextPageSegment(tracker);
      } else {
        _completeRevealedRound(
          surahNumber: surahNumber,
          startAyah: _firstStartAyahOfCurrentStep(_hifzProvider),
          tracker: tracker,
        );
      }
    } else {
      final nextAyah = stuckAyah + 1;
      if (nextAyah <= endAyah) {
        _navigateToAyah(surahNumber, nextAyah, delayed: true);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
    if (_trackerProvider != tracker) {
      _trackerProvider?.removeListener(_onTrackerStateChanged);
      _trackerProvider = tracker;
      _trackerProvider?.addListener(_onTrackerStateChanged);
    }
    _bleProvider = Provider.of<BleRemoteProvider>(context, listen: false);
    _applyInputModeSettings();

    final audio = Provider.of<MushafAudioProvider>(context);
    if (_audioProvider != audio) {
      _audioProvider?.removeListener(_onAudioStateChanged);
      _audioProvider = audio;
      _lastObservedAudioVerseKey = audio.currentVerseKey;
      _audioProvider?.addListener(_onAudioStateChanged);
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncChromeForOrientation();
    });
  }

  // Landscape has very little vertical room, so start with the top chrome
  // collapsed. The pull-down handle remains available to reveal it again.
  void _syncChromeForOrientation() {
    if (!mounted) return;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    if (isLandscape && !_landscapeChromeCollapsed) {
      _landscapeChromeCollapsed = true;
      if (_chromeVisible) {
        setState(() => _chromeVisible = false);
        _chromeAnimController.reverse();
      }
    } else if (!isLandscape) {
      _landscapeChromeCollapsed = false;
    }
  }

  void _onBleClick() {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    if (settings.hifzInputMode != HifzInputMode.bleSmartRing) return;

    final bleProvider = Provider.of<BleRemoteProvider>(context, listen: false);
    if (bleProvider.clickCount > _lastBleClickCount) {
      _lastBleClickCount = bleProvider.clickCount;
      _handleIncrementOrAdvance();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _updateWakelockState();
      if (mounted) {
        setState(() {});
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(HifzRepository.instance.flushPendingActiveSessionSync());
    }
  }

  @override
  void dispose() {
    unawaited(HifzRepository.instance.flushPendingActiveSessionSync());
    WidgetsBinding.instance.removeObserver(this);
    _audioProvider?.removeListener(_onAudioStateChanged);
    _trackerProvider?.removeListener(_onTrackerStateChanged);
    final tracker = _trackerProvider;
    if (tracker != null && tracker.isListening) {
      tracker.stopTracking();
    }

    if (_isBleListenerAttached) {
      _bleProvider?.removeListener(_onBleClick);
      _isBleListenerAttached = false;
    }
    // Always disable volume/hardware key interception when leaving Hifz session
    _detachVolumeKeyBoard();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _channel
          .invokeMethod<void>('setInputMode', {'mode': 'none'})
          .catchError((Object _) {});
    }
    _channel.setMethodCallHandler(null);

    _listScrollController.dispose();
    for (final ctrl in _mushafLandscapeScrollControllers.values) {
      ctrl.dispose();
    }
    _mushafLandscapeScrollControllers.clear();
    _newVersesPageController.dispose();
    _reviewPageController.dispose();
    _hiddenInputFocusNode.dispose();
    _focusNode.dispose();

    _chromeAnimController.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  void _toggleChrome() {
    setState(() {
      _chromeVisible = !_chromeVisible;
    });
    if (_chromeVisible) {
      _chromeAnimController.forward();
    } else {
      _chromeAnimController.reverse();
    }
  }

  // ---------------------------------------------------------------------------
  // Session Recovery & Mode Selection Dialogs
  // ---------------------------------------------------------------------------

  Future<void> _checkForResumableSession() async {
    if (widget.initialSessionType != null) {
      return;
    }

    final repo = HifzRepository();
    final snap = widget.initialSessionType != null
        ? await repo.loadActiveSessionByConfig(
            sessionType: widget.initialSessionType!,
            nvSurahNumber: widget.surahNumber,
            nvStartVerse: widget.startVerse,
            nvEndVerse: widget.endVerse,
            reviewGranularity: widget.reviewGranularity,
            reviewTargetParams: widget.reviewTargetParams,
          )
        : await repo.loadActiveSession();
    if (!mounted) return;

    if (snap == null) {
      if (widget.initialSessionType != null) {
        return;
      }
      Navigator.pop(context);
      return;
    }

    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final isThai = settings.languageCode == 'th';

    final resume = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        final typeLabel = snap.sessionType == HifzSessionType.newVerses
            ? (isThai ? 'ท่องจำอายะฮฺใหม่ (Takrar)' : 'New Verses (Takrar)')
            : (isThai ? 'ทบทวนฮิฟซ์ (Review)' : 'Review Mode');
        final stepLabel = snap.sessionType == HifzSessionType.review
            ? (isThai
                ? 'ขั้นตอนที่ ${snap.currentStepIndex + 1} · ${snap.currentMode == 'hidden' ? 'ซ่อน' : 'แสดง'}'
                : 'Step ${snap.currentStepIndex + 1} · ${snap.currentMode == 'hidden' ? 'Hidden' : 'Visible'}')
            : (isThai
                ? 'งานที่ ${snap.currentStepIndex + 1} · จำนวนรอบ ${snap.currentTally}'
                : 'Task ${snap.currentStepIndex + 1} · tally ${snap.currentTally}');

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: colorScheme.surface,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.history_rounded, color: colorScheme.primary, size: 32),
              const SizedBox(height: 8),
              Text(
                isThai ? 'กู้คืนเซสชัน?' : 'Resume Session?',
                style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isThai
                    ? 'พบการเรียนที่ทำค้างไว้ของโหมดนี้:'
                    : 'A previous session of this type was found:',
                style: textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ResumeRow(isThai ? 'โหมด' : 'Mode', typeLabel, colorScheme),
                    const SizedBox(height: 4),
                    _ResumeRow(isThai ? 'ความคืบหน้า' : 'Progress', stepLabel, colorScheme),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx, false);
              },
              child: Text(isThai ? 'เริ่มใหม่' : 'Start New'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isThai ? 'ทำต่อ' : 'Resume'),
            ),
          ],
        );
      },
    );

    if (!mounted) return;
    if (resume == true) {
      _chunkLongVerses = snap.nvChunkLongVerses;
      final restored = snap.sessionType == HifzSessionType.newVerses
          ? HifzSessionProvider(
              surahNumber: snap.nvSurahNumber ?? widget.surahNumber,
              repeatStart: snap.nvRepeatStart ?? widget.startVerse,
              startVerse: snap.nvStartVerse ?? widget.startVerse,
              endVerse: snap.nvEndVerse ?? widget.endVerse,
              sessionId: snap.sessionId,
              chunkLongVerses: _chunkLongVerses,
            )
          : HifzSessionProvider.review(
              granularity: snap.reviewGranularity ?? ReviewGranularity.bySurah,
              targetParams: snap.reviewTargetParams ??
                  ReviewTargetParams.bySurah(startSurah: 100, endSurah: 114),
              sessionId: snap.sessionId,
            );
      restored.restoreFromSnapshot(snap);
      final restoredMushafId =
          snap.reviewTargetParams?.mushafId ??
          _maybeMushafProvider()?.displayMushafId ??
          _mushafId;
      final activeMushafId = visibleMushafTypeIds.contains(restoredMushafId)
          ? restoredMushafId
          : _mushafId;
      final maxPages = getPagesCountForMushaf(activeMushafId);

      int targetPage = 1;
      if (snap.sessionType == HifzSessionType.newVerses) {
        _selectedRepeatStart = snap.nvRepeatStart ?? _selectedRepeatStart;
        _selectedStartVerse = snap.nvStartVerse ?? _selectedStartVerse;
        _selectedEndVerse = snap.nvEndVerse ?? _selectedEndVerse;
        final targetVerse = snap.currentVerse ??
            restored.currentTask?.verseNumbers.first ??
            _selectedStartVerse;
        targetPage = getMedinaMushafPageNumber(
          restored.surahNumber,
          targetVerse,
          mushafId: activeMushafId,
        );
      } else {
        final step = restored.currentReviewStep;
        if (step != null) {
          if (snap.reviewGranularity == ReviewGranularity.byPage) {
            targetPage = step.primaryIndex;
          } else {
            final surah = step.surahNumber ?? step.primaryIndex;
            final verse = step.verseStart ?? 1;
            targetPage = getMedinaMushafPageNumber(
              surah,
              verse,
              mushafId: activeMushafId,
            );
          }
        }
      }

      final targetIndex = (targetPage - 1).clamp(0, maxPages - 1);
      setState(() {
        _mushafId = activeMushafId;
        _hifzProvider = restored;
        _currentPage = targetPage;
        _selectedPage = targetPage;
        if (!_newVersesPageController.hasClients) {
          _newVersesPageController.dispose();
          _newVersesPageController = PageController(
            initialPage: targetIndex,
            keepPage: false,
          );
        }
        if (!_reviewPageController.hasClients) {
          _reviewPageController.dispose();
          _reviewPageController = PageController(
            initialPage: targetIndex,
            keepPage: false,
          );
        }
      });

      if (_newVersesPageController.hasClients) {
        _newVersesPageController.jumpToPage(targetIndex);
      }
      if (_reviewPageController.hasClients) {
        _reviewPageController.jumpToPage(targetIndex);
      }
      if (restored.sessionType == HifzSessionType.newVerses) {
        unawaited(_loadVerseChunks(regenerate: true, syncAfterHydration: true));
      }
    } else {
      if (widget.initialSessionType != null) {
        return;
      }
      await repo.clearActiveSession(sessionId: snap.sessionId);
      if (mounted) {
        Navigator.pop(context);
      }
    }
  }


  Future<void> _openNewVersesSetup(BuildContext context) async {
    final result = await Navigator.push<NewVersesSetupResult>(
      context,
      MaterialPageRoute(
        builder: (_) => HifzNewVersesSetupScreen(
          quranRepository: widget.quranRepository,
          initialSurah: _hifzProvider.surahNumber,
          initialStartVerse: _selectedStartVerse,
          initialEndVerse: _selectedEndVerse,
          initialRepeatStart: _selectedRepeatStart,
          initialPage: _selectedPage,
          initialIsSurahMode: _isSurahMode,
          initialChunkLongVerses: _chunkLongVerses,
        ),
      ),
    );
    if (result != null && mounted) {
      final page = result.isSurahMode
          ? getMedinaMushafPageNumber(
              result.surah,
              result.startVerse,
              mushafId: _mushafId,
            )
          : result.page;
      setState(() {
        _chunkLongVerses = result.chunkLongVerses;
        _selectedRepeatStart = result.repeatStart;
        _selectedStartVerse = result.startVerse;
        _selectedEndVerse = result.endVerse;
        _isSurahMode = result.isSurahMode;
        _selectedPage = result.page;
        _currentPage = page;
      });
      await _loadVerseChunks(regenerate: false);
      _hifzProvider.initRoutine(
        result.repeatStart,
        result.startVerse,
        result.endVerse,
        surah: result.surah,
        chunkLongVerses: _chunkLongVerses,
        verseChunksMap: (_chunkLongVerses && _verseChunksMap.isNotEmpty) ? _verseChunksMap : null,
      );
      if (_newVersesPageController.hasClients) {
        _newVersesPageController.jumpToPage(
          (page - 1).clamp(0, _totalPages - 1),
        );
      }
    }
  }

  Future<void> _openReviewSetup(BuildContext context) async {
    final result = await Navigator.push<
        (ReviewGranularity, ReviewTargetParams, ActiveSessionSnapshot?)>(
      context,
      MaterialPageRoute(
        builder: (_) => HifzReviewSetupScreen(
          quranRepository: widget.quranRepository,
        ),
      ),
    );
    if (result != null && mounted) {
      final (granularity, params, _) = result;
      final tracker = Provider.of<RecitationTrackerProvider>(this.context, listen: false);
      tracker.clearWordHighlights();
      if (tracker.isListening) {
        tracker.stopTracking();
        _updateWakelockState();
      }
      setState(() {
        _hifzProvider.initReviewRoutine(granularity, params);
        _voiceRevealedVerses.clear();
        _voiceRevealedVerseKeys.clear();
        _voiceSkippedVerseKeys.clear();
        _weakOrAssistedVerses.clear();
        _weakOrAssistedVerseKeys.clear();
        _lastSkippedVerse = null;
        _hintedVerse = null;
        _hintedVerseKey = null;
        _isTransitioningStep = false;
        _isCompletingRevealedRound = false;
        final nextMushafId = params.mushafId ?? _mushafId;
        if (visibleMushafTypeIds.contains(nextMushafId)) {
          _mushafId = nextMushafId;
        }
        final step = _hifzProvider.currentReviewStep;
        if (step != null) {
          if (granularity == ReviewGranularity.byPage) {
            _currentPage = step.primaryIndex;
          } else {
            final surah = step.surahNumber ?? step.primaryIndex;
            final verse = step.verseStart ?? 1;
            _currentPage = getMedinaMushafPageNumber(
              surah,
              verse,
              mushafId: _mushafId,
            );
          }
          _selectedPage = _currentPage;
        }
        final targetIndex = (_currentPage - 1).clamp(0, _totalPages - 1);
        if (!_reviewPageController.hasClients) {
          _reviewPageController.dispose();
          _reviewPageController = PageController(
            initialPage: targetIndex,
            keepPage: false,
          );
        }
      });
      if (_reviewPageController.hasClients) {
        _reviewPageController.jumpToPage(
          (_currentPage - 1).clamp(0, _totalPages - 1),
        );
      }
    }
  }

  Widget _buildRepeatChipRow({
    required BuildContext context,
    required String title,
    required String subtitle,
    required int selectedValue,
    required ValueChanged<int> onSelected,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final options = [1, 2, 5, 10];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            Text(
              selectedValue == 1 ? '1× (Normal)' : '$selectedValue× Repeats',
              style: textTheme.labelSmall?.copyWith(
                color: selectedValue > 1
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
                fontWeight:
                    selectedValue > 1 ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: options.map((opt) {
            final isSelected = selectedValue == opt;
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: ChoiceChip(
                  label: Text('$opt×'),
                  selected: isSelected,
                  onSelected: (selected) {
                    if (selected) onSelected(opt);
                  },
                  showCheckmark: false,
                  labelStyle: TextStyle(
                    fontWeight:
                        isSelected ? FontWeight.bold : FontWeight.normal,
                    color: isSelected
                        ? colorScheme.onPrimary
                        : colorScheme.onSurface,
                  ),
                  selectedColor: colorScheme.primary,
                  backgroundColor: colorScheme.surfaceContainerHigh,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Future<void> _showNewVersesAudioOptionsDialog(
      BuildContext context, HifzSessionProvider provider) async {
    final audio = Provider.of<MushafAudioProvider>(context, listen: false);

    if (audio.isPlaying ||
        audio.isLoading ||
        (_hifzAudioStartedInSession && audio.currentVerseKey != null)) {
      _stopHifzAudio(audio);
      return;
    }

    await _syncDeviceVolume();
    if (!context.mounted) return;

    final currentTask = provider.currentTask;
    final currentTaskVerses = currentTask?.verseNumbers ?? [_selectedStartVerse];
    final surahStr = provider.surahNumber.toString();

    final fullRangeVerses = List.generate(
      _selectedEndVerse - _selectedRepeatStart + 1,
      (i) => _selectedRepeatStart + i,
    );

    final prefs = await SharedPreferences.getInstance();
    int verseRepeat = prefs.getInt('hifz_audio_verse_repeat') ?? 1;
    int rangeRepeat = prefs.getInt('hifz_audio_range_repeat') ?? 1;

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;

        final taskLabel = currentTask == null
            ? 'Current Verse ($surahStr:${currentTaskVerses.first})'
            : currentTask.isChunk
                ? (currentTask.type == TaskType.singleVerse
                    ? 'Current Chunk ($surahStr:${currentTaskVerses.first} Part ${currentTask.chunkIndex}/${currentTask.totalChunks})'
                    : 'Current Sequence ($surahStr:${currentTaskVerses.first} Link 1–${currentTask.chunkIndex}/${currentTask.totalChunks})')
                : currentTask.type == TaskType.singleVerse
                    ? 'Current Verse ($surahStr:${currentTaskVerses.first})'
                    : 'Current Sequence ($surahStr:${currentTaskVerses.first}–${currentTaskVerses.last})';

        final fullRangeLabel =
            'Full Selected Range ($surahStr:$_selectedRepeatStart–$_selectedEndVerse)';

        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color:
                            colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Audio Recitation',
                      style: textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Choose repetition options and playback range:',
                      style: textTheme.bodyMedium
                          ?.copyWith(color: colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 16),

                  // Repetition controls card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color:
                            colorScheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      children: [
                        _buildRepeatChipRow(
                          context: context,
                          title: 'Repeat Each Verse',
                          subtitle:
                              'Recite each ayah N times before moving to next',
                          selectedValue: verseRepeat,
                          onSelected: (v) {
                            setModalState(() => verseRepeat = v);
                            prefs.setInt('hifz_audio_verse_repeat', v);
                          },
                        ),
                        const SizedBox(height: 12),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                        _buildRepeatChipRow(
                          context: context,
                          title: 'Repeat Entire Range',
                          subtitle: 'Loop the full selected sequence M times',
                          selectedValue: rangeRepeat,
                          onSelected: (v) {
                            setModalState(() => rangeRepeat = v);
                            prefs.setInt('hifz_audio_range_repeat', v);
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Target Options
                  ListTile(
                    leading: Icon(Icons.play_circle_outline,
                        color: colorScheme.primary, size: 28),
                    title: Text('Play $taskLabel',
                        style: textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      verseRepeat > 1 || rangeRepeat > 1
                          ? 'Repeat verse: $verseRepeat× · Range: $rangeRepeat×'
                          : 'Recite active verse or current sequence',
                    ),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    tileColor: colorScheme.surfaceContainerLow,
                    onTap: () {
                      Navigator.pop(ctx);
                      _startHifzAudioRange(
                        audio,
                        surahStr,
                        currentTaskVerses,
                        verseRepeat: verseRepeat,
                        rangeRepeat: rangeRepeat,
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    leading: Icon(Icons.playlist_play_rounded,
                        color: colorScheme.primary, size: 28),
                    title: Text('Play $fullRangeLabel',
                        style: textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      verseRepeat > 1 || rangeRepeat > 1
                          ? 'Repeat verse: $verseRepeat× · Range: $rangeRepeat×'
                          : 'Recite entire selected range including sequence start',
                    ),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    tileColor: colorScheme.surfaceContainerLow,
                    onTap: () {
                      Navigator.pop(ctx);
                      _startHifzAudioRange(
                        audio,
                        surahStr,
                        fullRangeVerses,
                        verseRepeat: verseRepeat,
                        rangeRepeat: rangeRepeat,
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 12),

                  // Volume slider (adjusts real OS media volume + player mute)
                  Builder(
                    builder: (_) {
                      final effectiveVol = _effectiveHifzVolume(audio);
                      return Row(
                        children: [
                          Icon(
                            effectiveVol == 0.0
                                ? Icons.volume_off_rounded
                                : effectiveVol < 0.5
                                    ? Icons.volume_down_rounded
                                    : Icons.volume_up_rounded,
                            size: 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          Expanded(
                            child: Slider(
                              value: effectiveVol,
                              min: 0.0,
                              max: 1.0,
                              onChanged: (v) {
                                _setHifzVolume(audio, v);
                                setModalState(() {});
                              },
                              activeColor: colorScheme.primary,
                            ),
                          ),
                          Text(
                            '${(effectiveVol * 100).round()}%',
                            style: textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showReviewAudioOptionsDialog(
      BuildContext context, HifzSessionProvider provider) async {
    final audio = Provider.of<MushafAudioProvider>(context, listen: false);

    if (audio.isPlaying ||
        audio.isLoading ||
        (_hifzAudioStartedInSession && audio.currentVerseKey != null)) {
      _stopHifzAudio(audio);
      return;
    }

    await _syncDeviceVolume();
    if (!context.mounted) return;

    final step = provider.currentReviewStep;
    if (step == null) return;

    final granularity = provider.reviewGranularity;
    final int currentReviewPage = _currentPage.clamp(1, _totalPages);

    final prefs = await SharedPreferences.getInstance();
    int verseRepeat = prefs.getInt('hifz_audio_verse_repeat') ?? 1;
    int rangeRepeat = prefs.getInt('hifz_audio_range_repeat') ?? 1;

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;

        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color:
                            colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Review Audio Recitation',
                      style: textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Choose repetition options and playback range:',
                      style: textTheme.bodyMedium
                          ?.copyWith(color: colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 16),

                  // Repetition controls card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color:
                            colorScheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      children: [
                        _buildRepeatChipRow(
                          context: context,
                          title: 'Repeat Each Verse',
                          subtitle:
                              'Recite each ayah N times before moving to next',
                          selectedValue: verseRepeat,
                          onSelected: (v) {
                            setModalState(() => verseRepeat = v);
                            prefs.setInt('hifz_audio_verse_repeat', v);
                          },
                        ),
                        const SizedBox(height: 12),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                        _buildRepeatChipRow(
                          context: context,
                          title: 'Repeat Entire Range',
                          subtitle: 'Loop the full selected sequence M times',
                          selectedValue: rangeRepeat,
                          onSelected: (v) {
                            setModalState(() => rangeRepeat = v);
                            prefs.setInt('hifz_audio_range_repeat', v);
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  ListTile(
                    leading: Icon(Icons.play_circle_outline,
                        color: colorScheme.primary, size: 28),
                    title: Text('Play Current Step (${step.label})',
                        style: textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      verseRepeat > 1 || rangeRepeat > 1
                          ? 'Repeat verse: $verseRepeat× · Range: $rangeRepeat×'
                          : 'Recite active review step',
                    ),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    tileColor: colorScheme.surfaceContainerLow,
                    onTap: () {
                      Navigator.pop(ctx);
                      if (step.surahNumber != null ||
                          granularity != ReviewGranularity.byPage) {
                        final surahNum =
                            step.surahNumber ?? step.primaryIndex;
                        final vStart = step.verseStart ?? 1;
                        final vEnd =
                            step.verseEnd ?? qcf.getVerseCount(surahNum);
                        final verseList =
                            List.generate(vEnd - vStart + 1, (i) => vStart + i);
                        _startHifzAudioRange(
                          audio,
                          surahNum.toString(),
                          verseList,
                          verseRepeat: verseRepeat,
                          rangeRepeat: rangeRepeat,
                        );
                      } else {
                        _playPageAudio(
                          audio,
                          step.primaryIndex,
                          verseRepeat: verseRepeat,
                          rangeRepeat: rangeRepeat,
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    leading: Icon(Icons.menu_book_rounded,
                        color: colorScheme.primary, size: 28),
                    title: Text('Play Current Page (Page $currentReviewPage)',
                        style: textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      verseRepeat > 1 || rangeRepeat > 1
                          ? 'Repeat verse: $verseRepeat× · Range: $rangeRepeat×'
                          : 'Recite page currently displayed on screen',
                    ),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    tileColor: colorScheme.surfaceContainerLow,
                    onTap: () {
                      Navigator.pop(ctx);
                      _playPageAudio(
                        audio,
                        currentReviewPage,
                        verseRepeat: verseRepeat,
                        rangeRepeat: rangeRepeat,
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 12),

                  // Volume slider (adjusts real OS media volume + player mute)
                  Builder(
                    builder: (_) {
                      final effectiveVol = _effectiveHifzVolume(audio);
                      return Row(
                        children: [
                          Icon(
                            effectiveVol == 0.0
                                ? Icons.volume_off_rounded
                                : effectiveVol < 0.5
                                    ? Icons.volume_down_rounded
                                    : Icons.volume_up_rounded,
                            size: 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          Expanded(
                            child: Slider(
                              value: effectiveVol,
                              min: 0.0,
                              max: 1.0,
                              onChanged: (v) {
                                _setHifzVolume(audio, v);
                                setModalState(() {});
                              },
                              activeColor: colorScheme.primary,
                            ),
                          ),
                          Text(
                            '${(effectiveVol * 100).round()}%',
                            style: textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _playPageAudio(MushafAudioProvider audio, int pageNumber,
      {int verseRepeat = 1, int rangeRepeat = 1}) {
    final pageItems = getMedinaMushafPageData(pageNumber, mushafId: _mushafId);
    if (pageItems.isEmpty) return;
    final firstItem = pageItems.first;
    final int surah = firstItem['surah']!;
    final int start = firstItem['start']!;
    final int end = pageItems.last['end']!;
    final verseList = List.generate(end - start + 1, (i) => start + i);
    _startHifzAudioRange(
      audio,
      surah.toString(),
      verseList,
      verseRepeat: verseRepeat,
      rangeRepeat: rangeRepeat,
    );
  }


  Future<bool> _showExitConfirmationDialog(BuildContext context) async {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final isThai = settings.languageCode == 'th';

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          icon: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.errorContainer.withValues(alpha: 0.3),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.logout_rounded, color: colorScheme.error, size: 28),
          ),
          title: Text(
            isThai ? 'ออกจากโหมดท่องจำ?' : 'Exit Hifz Mode?',
            textAlign: TextAlign.center,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
              fontSize: 22,
            ),
          ),
          content: Text(
            isThai
                ? 'คุณแน่ใจหรือไม่ว่าต้องการออกจากโหมดท่องจำ? ระบบได้บันทึกความคืบหน้าของคุณโดยอัตโนมัติแล้ว'
                : 'Are you sure you want to exit Hifz mode? Your memorization progress has been saved automatically.',
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          actions: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text(isThai ? 'ยกเลิก' : 'Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.error,
                      foregroundColor: colorScheme.onError,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: Text(isThai ? 'ออก' : 'Exit'),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  Future<void> _confirmExit(BuildContext context) async {
    final shouldExit = await _showExitConfirmationDialog(context);
    if (shouldExit && context.mounted) {
      Navigator.pop(context);
    }
  }

  String _getVerseTranslationText(
      BuildContext context, int surahNumber, int verseNumber) {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final transManager = Provider.of<TranslationManagerProvider>(context, listen: false);
    final verseKey = '$surahNumber:$verseNumber';
    final verse = widget.quranRepository.getVerse(
      surahNumber.toString(),
      verseNumber.toString(),
    );

    return resolveVerseTranslationText(
      context: context,
      verseKey: verseKey,
      verse: verse,
      settings: settings,
      transManager: transManager,
      repository: widget.quranRepository,
    );
  }


  void _showRepetitionReportModal(BuildContext context, HifzSessionProvider provider) {
    final isReview = provider.sessionType == HifzSessionType.review;
    final String col1Title;
    if (isReview) {
      switch (provider.reviewGranularity) {
        case ReviewGranularity.bySurah:
          col1Title = 'Surah';
          break;
        case ReviewGranularity.byVerses:
          col1Title = 'Verse Range';
          break;
        case ReviewGranularity.byPage:
          col1Title = 'Page';
          break;
      }
    } else {
      col1Title = 'Verse';
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final colorScheme = Theme.of(context).colorScheme;
        final textTheme = Theme.of(context).textTheme;
        final isThai = Provider.of<SettingsProvider>(context, listen: false).languageCode == 'th';
        final elapsed = DateTime.now().difference(provider.startTime);
        final elapsedStr = '${elapsed.inMinutes}m ${elapsed.inSeconds % 60}s';

        return Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Session Analytics',
                style: textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildStatItem(context, 'Recitations',
                        '${provider.totalRecitationsCount}', Icons.repeat),
                    _buildStatItem(
                        context, 'Time', elapsedStr, Icons.timer_outlined),
                    _buildStatItem(
                        context,
                        'Progress',
                        '${(provider.routineProgress * 100).round()}%',
                        Icons.check_circle_outline),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                isReview
                    ? (isThai ? 'สรุปการทบทวน' : 'Review Summary')
                    : (isThai ? 'ตารางบันทึกการท่องซ้ำ (Takrar Grid)' : 'Takrar Repetition Grid'),
                style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Table(
                    border: TableBorder.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    children: [
                      TableRow(
                        decoration:
                            BoxDecoration(color: colorScheme.surfaceContainerHigh),
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Text(col1Title,
                                style: textTheme.bodyLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                                textAlign: TextAlign.center),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Text('Recitations',
                                style: textTheme.bodyLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                                textAlign: TextAlign.center),
                          ),
                        ],
                      ),
                      if (isReview)
                        for (int i = 0; i < provider.reviewSteps.length; i++)
                          _buildReviewTableRow(context, provider, i, colorScheme, textTheme)
                      else
                        for (int v = provider.startVerse; v <= provider.endVerse; v++)
                          TableRow(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(12.0),
                                child: Text('Verse $v',
                                    style: textTheme.bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                    textAlign: TextAlign.center),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(12.0),
                                child: Text(
                                  '${provider.verseTallyMap[v] ?? 0}x',
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.primary,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                  label: const Text('Close'),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  TableRow _buildReviewTableRow(
      BuildContext context,
      HifzSessionProvider provider,
      int index,
      ColorScheme colorScheme,
      TextTheme textTheme) {
    final step = provider.reviewSteps[index];
    final target = provider.reviewTargetTally;
    final String countStr;
    final bool isDone;

    if (provider.isReviewSessionCompleted || index < provider.reviewStepIndex) {
      countStr = '$target/$target';
      isDone = true;
    } else if (index == provider.reviewStepIndex) {
      countStr = '${provider.reviewTally}/$target';
      isDone = provider.reviewTally >= target;
    } else {
      countStr = '0/$target';
      isDone = false;
    }

    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.all(12.0),
          child: Text(
            step.label,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: isDone ? colorScheme.primary : colorScheme.onSurface,
            ),
            textAlign: TextAlign.center,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12.0),
          child: Text(
            countStr,
            style: textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: isDone ? colorScheme.primary : colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _buildStatItem(
      BuildContext context, String label, String value, IconData icon) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        Icon(icon, color: colorScheme.primary, size: 22),
        const SizedBox(height: 4),
        Text(value,
            style: textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold, color: colorScheme.onSurface)),
        const SizedBox(height: 2),
        Text(label,
            style:
                textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant)),
      ],
    );
  }

  Future<void> _showQuickSettingsSheet(
    BuildContext hostContext,
    HifzSessionProvider provider,
  ) async {
    final isReview = provider.sessionType == HifzSessionType.review;
    final initialColors =
        Provider.of<SettingsProvider>(hostContext, listen: false).getAppColors();

    await showModalBottomSheet<void>(
      context: hostContext,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: initialColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.radius),
        ),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final settings = Provider.of<SettingsProvider>(sheetCtx);
            final bleProvider = Provider.of<BleRemoteProvider>(sheetCtx);
            final colors = settings.getAppColors();
            final isThai = settings.languageCode == 'th';
            final maxHeight = MediaQuery.sizeOf(sheetCtx).height * 0.85;

            Widget sectionLabel(String text) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    text,
                    style: GoogleFonts.notoSansThai(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: colors.textMuted,
                    ),
                  ),
                );

            Widget toggleRow({
              required IconData icon,
              required String title,
              required bool value,
              required ValueChanged<bool> onChanged,
            }) {
              return SwitchListTile.adaptive(
                dense: true,
                activeThumbColor: colors.primary,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                secondary: Icon(icon, size: 20, color: colors.primary),
                title: Text(
                  title,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.textStrong,
                  ),
                ),
                value: value,
                onChanged: onChanged,
              );
            }

            Widget actionChipTile({
              required IconData icon,
              required String label,
              required VoidCallback onTap,
              Color? iconColor,
            }) {
              return Material(
                color: colors.surfaceMuted,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                  side: BorderSide(color: colors.borderSoft),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          icon,
                          size: 19,
                          color: iconColor ?? colors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.textStrong,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            Widget viewSegment({
              required IconData icon,
              required String label,
              required bool selected,
              required VoidCallback onTap,
            }) {
              return Expanded(
                child: Material(
                  color: selected ? colors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            icon,
                            size: 17,
                            color: selected
                                ? colors.textInverse
                                : colors.textMuted,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.notoSansThai(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? colors.textInverse
                                    : colors.textMuted,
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

            Widget inputSegment({
              required HifzInputMode mode,
              required IconData icon,
              required String label,
            }) {
              final selected = settings.hifzInputMode == mode;
              return Expanded(
                child: Material(
                  color: selected
                      ? colors.primaryLight
                      : colors.surfaceMuted,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    side: BorderSide(
                      color: selected
                          ? colors.primary
                          : colors.borderSoft,
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () async {
                      await settings.setHifzInputMode(mode);
                      if (mounted) {
                        _applyInputModeSettings();
                        setState(() {});
                      }
                      setSheetState(() {});
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 6,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 18,
                            color: selected
                                ? colors.primary
                                : colors.textMuted,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11.5,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w600,
                              color: selected
                                  ? colors.primary
                                  : colors.textStrong,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }

            final bleConnected =
                bleProvider.connectionState == BleConnectionState.connected;

            return Container(
              color: colors.surface,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: colors.borderSoft,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 20,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isThai ? 'ตั้งค่าด่วน' : 'Quick Settings',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: colors.textStrong,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: colors.textMuted,
                            ),
                            onPressed: () => Navigator.pop(sheetCtx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // ── 1. View Mode Switcher ──
                              Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: colors.surfaceMuted,
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radius),
                                  border: Border.all(color: colors.borderSoft),
                                ),
                                child: Row(
                                  children: [
                                    viewSegment(
                                      icon: Icons.menu_book_rounded,
                                      label: isThai ? 'มุศหัฟ' : 'Mushaf',
                                      selected: _isMushafView,
                                      onTap: () {
                                        if (!_isMushafView) {
                                          _toggleMushafListView();
                                          setSheetState(() {});
                                        }
                                      },
                                    ),
                                    viewSegment(
                                      icon: Icons.view_agenda_outlined,
                                      label: isThai
                                          ? 'ทีละอายะฮฺ'
                                          : 'Ayah by Ayah',
                                      selected: !_isMushafView,
                                      onTap: () {
                                        if (_isMushafView) {
                                          _toggleMushafListView();
                                          setSheetState(() {});
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),

                              // ── 2. Contextual View-Specific Section ──
                              sectionLabel(
                                _isMushafView
                                    ? (isThai
                                        ? 'ตั้งค่ามุมมองมุศหัฟ'
                                        : 'MUSHAF VIEW')
                                    : (isThai
                                        ? 'ตั้งค่ามุมมองทีละอายะฮฺ'
                                        : 'AYAH-BY-AYAH VIEW'),
                              ),
                              Material(
                                color: colors.surfaceMuted,
                                shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radius),
                                  side: BorderSide(color: colors.borderSoft),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: _isMushafView
                                    ? Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: MushafEditionPickerContent(
                                          colors: colors,
                                          selectedMushafId: _mushafId,
                                          v4TajweedEnabled:
                                              _maybeMushafProvider(listen: true)
                                                      ?.v4TajweedEnabled ??
                                                  false,
                                          foundationRepository:
                                              widget.foundationRepository,
                                          onMushafChanged: (id) {
                                            _switchHifzMushaf(id);
                                            setSheetState(() {});
                                          },
                                          onV4TajweedChanged: (val) {
                                            final mushafProv =
                                                _maybeMushafProvider();
                                            if (mushafProv != null) {
                                              unawaited(
                                                mushafProv
                                                    .setV4TajweedEnabled(val),
                                              );
                                            }
                                            _pageFutureCache.clear();
                                            setState(() {});
                                            setSheetState(() {});
                                          },
                                        ),
                                      )
                                    : Column(
                                        children: [
                                          toggleRow(
                                            icon: Icons.translate_rounded,
                                            title: isThai
                                                ? 'แสดงคำแปล'
                                                : 'Show Translation',
                                            value: settings.showTranslationText,
                                            onChanged: (val) {
                                              settings
                                                  .toggleAlwaysShowTranslation(
                                                val,
                                              );
                                              setState(() {});
                                              setSheetState(() {});
                                            },
                                          ),
                                          Divider(
                                            height: 1,
                                            color: colors.borderSoft,
                                          ),
                                          toggleRow(
                                            icon: Icons.spellcheck_rounded,
                                            title: isThai
                                                ? 'คำแปลทีละคำ (WBW)'
                                                : 'Word by Word (WBW)',
                                            value: _showWbw,
                                            onChanged: (val) {
                                              setState(() => _showWbw = val);
                                              settings
                                                  .toggleShowWordByWord(val);
                                              setSheetState(() {});
                                            },
                                          ),
                                        ],
                                      ),
                              ),
                              const SizedBox(height: 16),

                              // ── 3. Reciter / Audio Section ──
                              sectionLabel(
                                isThai ? 'เสียงผู้อ่าน' : 'RECITATION VOICE',
                              ),
                              const ReciterSelectorTile(
                                showThaiPairingBadge: false,
                              ),
                              const SizedBox(height: 16),

                              // ── 4. General & Session Section ──
                              sectionLabel(
                                isThai ? 'ทั่วไป' : 'GENERAL',
                              ),
                              Material(
                                color: colors.surfaceMuted,
                                shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radius),
                                  side: BorderSide(color: colors.borderSoft),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  children: [
                                    toggleRow(
                                      icon: Icons.dark_mode_rounded,
                                      title: isThai ? 'โหมดมืด' : 'Dark Mode',
                                      value: settings.isDarkMode,
                                      onChanged: (val) =>
                                          settings.toggleDarkMode(val),
                                    ),
                                    Divider(
                                      height: 1,
                                      color: colors.borderSoft,
                                    ),
                                    toggleRow(
                                      icon: Icons.brightness_high_rounded,
                                      title: isThai
                                          ? 'เปิดหน้าจอค้างไว้'
                                          : 'Keep Screen Awake',
                                      value: settings.keepAwake,
                                      onChanged: (val) {
                                        settings.toggleKeepAwake(val);
                                        _updateWakelockState();
                                        setSheetState(() {});
                                      },
                                    ),
                                    if (!isReview) ...[
                                      Divider(
                                        height: 1,
                                        color: colors.borderSoft,
                                      ),
                                      toggleRow(
                                        icon: Icons.auto_stories_rounded,
                                        title: isThai
                                            ? 'แบ่งย่อยอายะฮฺยาว'
                                            : 'Chunk Long Verses',
                                        value: _chunkLongVerses,
                                        onChanged: (val) async {
                                          setState(
                                            () => _chunkLongVerses = val,
                                          );
                                          setSheetState(() {});
                                          final prefs =
                                              await SharedPreferences
                                                  .getInstance();
                                          await prefs.setBool(
                                            'hifz_chunk_long_verses',
                                            val,
                                          );
                                          await _loadVerseChunks(
                                            regenerate: true,
                                          );
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),

                              // ── 5. Input Mode & Bluetooth Remote ──
                              sectionLabel(
                                isThai
                                    ? 'วิธีนับรอบ & รีโมทบลูทูธ'
                                    : 'INPUT & BLUETOOTH REMOTE',
                              ),
                              Row(
                                children: [
                                  inputSegment(
                                    mode: HifzInputMode.inAppTally,
                                    icon: Icons.touch_app_rounded,
                                    label: isThai ? 'ปุ่มบนจอ' : 'On-Screen',
                                  ),
                                  const SizedBox(width: 8),
                                  inputSegment(
                                    mode: HifzInputMode.bluetoothShutter,
                                    icon: Icons.bluetooth_searching_rounded,
                                    label:
                                        isThai ? 'รีโมทชัตเตอร์' : 'BT Remote',
                                  ),
                                  const SizedBox(width: 8),
                                  inputSegment(
                                    mode: HifzInputMode.bleSmartRing,
                                    icon: Icons.watch_rounded,
                                    label: 'Smart Ring',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              actionChipTile(
                                icon: bleConnected
                                    ? Icons.bluetooth_connected_rounded
                                    : Icons.devices_rounded,
                                label: bleConnected
                                    ? (isThai
                                        ? 'เชื่อมต่อ Smart Ring แล้ว • จัดการอุปกรณ์'
                                        : 'Smart Ring Connected • Manage Devices')
                                    : (isThai
                                        ? 'สแกนและตั้งค่าอุปกรณ์บลูทูธ'
                                        : 'Scan & Configure Bluetooth Devices'),
                                onTap: () async {
                                  Navigator.pop(sheetCtx);
                                  await HifzControlsSheet.show(hostContext);
                                  if (mounted) {
                                    _applyInputModeSettings();
                                    setState(() {});
                                  }
                                },
                              ),
                              const SizedBox(height: 8),
                            ],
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
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final statusBarStyle = AppTheme.statusBarOverlayStyle(
      isDark: Theme.of(context).brightness == Brightness.dark,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: statusBarStyle,
      child: ChangeNotifierProvider<HifzSessionProvider>.value(
      value: _hifzProvider,
      child: Consumer<HifzSessionProvider>(
        builder: (context, provider, child) {
          final isReview = provider.sessionType == HifzSessionType.review;

          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) async {
              if (didPop) return;
              await _confirmExit(context);
            },
            child: Focus(
              focusNode: _focusNode,
              autofocus: true,
              canRequestFocus: true,
              onKeyEvent: _handleHardwareKeyEvent,
              child: Scaffold(
              body: Stack(
                children: [
                  // Hidden input for key events
                  Positioned(
                    left: -100,
                    top: -100,
                    child: SizedBox(
                      width: 1,
                      height: 1,
                      child: TextField(
                        focusNode: _hiddenInputFocusNode,
                        readOnly: true,
                        showCursor: false,
                        enableInteractiveSelection: false,
                        decoration:
                            const InputDecoration(border: InputBorder.none),
                      ),
                    ),
                  ),

                  // Main content (Portrait: top/bottom bars; Landscape >= 600w: left/right side rails)
                  Positioned.fill(
                    child: LayoutBuilder(
                      builder: (context, rootConstraints) {
                        final useLandscapeSideRails =
                            rootConstraints.maxWidth > rootConstraints.maxHeight &&
                                rootConstraints.maxWidth >= 600;

                        final topChrome = SizeTransition(
                          sizeFactor: _chromeAnim,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildCompactTopBar(
                                  context, provider, colorScheme, textTheme, isReview),
                              Consumer<RecitationTrackerProvider>(
                                builder: (context, tracker, _) {
                                  // Normal listening feedback lives in the
                                  // compact mic droplet / side rail. Keep the
                                  // banner only for actionable alerts/errors.
                                  final showSkipAlert = !provider.isLightReview &&
                                      tracker.skippedFromAyah != null;
                                  if (!showSkipAlert &&
                                      tracker.errorMessage == null) {
                                    return const SizedBox.shrink();
                                  }
                                  return VoiceRecitationBanner(
                                    tracker: tracker,
                                    onDismissAlert: () {
                                      tracker.dismissSkipAlert();
                                      setState(() => _lastSkippedVerse = null);
                                    },
                                    onRetryVerse: (ayah) {
                                      tracker.retryVerse(ayah);
                                      setState(() => _lastSkippedVerse = null);
                                    },
                                    onAcceptSkip: (fromAyah, toAyah) {
                                      tracker.acceptSkip();
                                      setState(() => _lastSkippedVerse = null);
                                    },
                                  );
                                },
                              ),
                            ],
                          ),
                        );

                        final readingArea = Expanded(
                          child: AnimatedBuilder(
                            animation: _chromeAnimController,
                            builder: (context, child) {
                              final topPadding = useLandscapeSideRails
                                  ? 0.0
                                  : (MediaQuery.of(context).padding.top + 16.0) *
                                      (1.0 - _chromeAnim.value);
                              return Padding(
                                padding: EdgeInsets.only(top: topPadding),
                                child: child,
                              );
                            },
                            child: GestureDetector(
                              onTap: () {
                                // Single tap on reading area toggles top chrome
                                _toggleChrome();
                              },
                              behavior: HitTestBehavior.translucent,
                              child: isReview
                                  ? _buildReviewBody(
                                      context, provider, colorScheme, textTheme)
                                  : _buildNewVersesBody(
                                      context, provider, colorScheme, textTheme),
                            ),
                          ),
                        );

                        if (useLandscapeSideRails) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildLandscapeLeftRail(
                                context,
                                provider,
                                colorScheme,
                                isReview,
                              ),
                              Expanded(
                                child: Column(
                                  children: [
                                    topChrome,
                                    readingArea,
                                    _buildLandscapeCenterBottomOverlay(
                                      context,
                                      provider,
                                      colorScheme,
                                      textTheme,
                                      isReview,
                                    ),
                                  ],
                                ),
                              ),
                              _buildLandscapeRightRail(
                                context,
                                provider,
                                colorScheme,
                                isReview,
                              ),
                            ],
                          );
                        }

                        return Column(
                          children: [
                            topChrome,
                            readingArea,
                            // Bottom chrome - stays visible so user can see count and tap tally
                            _buildBottomBar(
                                context, provider, colorScheme, textTheme, isReview),
                          ],
                        );
                      },
                    ),
                  ),

                  // Step completion banner (always on top)
                  if (_isTransitioningStep)
                    Positioned(
                      top: _chromeVisible ? kToolbarHeight + 16 : 16,
                      left: 20,
                      right: 20,
                      child: Material(
                        elevation: 8,
                        borderRadius: BorderRadius.circular(16),
                        color: colorScheme.tertiaryContainer,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 14),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: colorScheme.tertiary,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.check_rounded,
                                    color: colorScheme.onTertiary, size: 20),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  _transitionBannerMessage,
                                  style: textTheme.titleMedium?.copyWith(
                                    color: colorScheme.onTertiaryContainer,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: colorScheme.tertiary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // Floating pull-down handle ("ติ่ง") when top chrome is collapsed (portrait only; landscape uses Left Rail)
                  if (!(MediaQuery.sizeOf(context).width >
                          MediaQuery.sizeOf(context).height &&
                      MediaQuery.sizeOf(context).width >= 600))
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: SafeArea(
                      bottom: false,
                      child: AnimatedOpacity(
                        opacity: !_chromeVisible ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 250),
                        child: IgnorePointer(
                          ignoring: _chromeVisible,
                          child: Stack(
                            children: [
                              Positioned(
                                left: 12,
                                top: 6,
                                child: InkWell(
                                  onTap: () => _confirmExit(context),
                                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: colorScheme.surfaceContainerHighest
                                          .withValues(alpha: 0.9),
                                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.12),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Icons.arrow_back_ios_new_rounded,
                                      size: 15,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                              Center(
                                child: GestureDetector(
                                  onTap: _toggleChrome,
                                  behavior: HitTestBehavior.opaque,
                                  child: Container(
                                    margin: const EdgeInsets.only(top: 6),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: colorScheme.surfaceContainerHighest
                                          .withValues(alpha: 0.9),
                                      borderRadius: BorderRadius.circular(16),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.12),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 16,
                                          color: colorScheme.primary,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          context.tr('menu'),
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: colorScheme.primary,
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
                  ),

                ],
              ),
            ),
          ),
        );
      },
    ),
    ),
  );
}

  // ---------------------------------------------------------------------------
  // Compact top bar (replaces AppBar)
  // ---------------------------------------------------------------------------
  Widget _buildCompactTopBar(BuildContext context, HifzSessionProvider provider,
      ColorScheme colorScheme, TextTheme textTheme, bool isReview) {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final isThai = settings.languageCode == 'th';
    final modeColor = isReview ? colorScheme.secondary : colorScheme.primary;
    final eyebrow = isReview ? 'HIFZ · REVIEW' : 'HIFZ · MEMORIZE';

    final String title;
    if (isReview) {
      final step = provider.currentReviewStep ??
          (provider.reviewSteps.isNotEmpty ? provider.reviewSteps.last : null);
      final stepNum = (provider.reviewStepIndex + 1)
          .clamp(1, provider.reviewSteps.isEmpty ? 1 : provider.reviewSteps.length);
      if (step != null && provider.reviewGranularity != ReviewGranularity.byPage) {
        final sNum = step.surahNumber ?? step.primaryIndex;
        final sName = surahDisplayName(sNum.toString(), isThai: isThai);
        title = isThai
            ? '$sName ($sNum) · ขั้น $stepNum/${provider.reviewSteps.length}'
            : '$sName ($sNum) · Step $stepNum/${provider.reviewSteps.length}';
      } else {
        final label = step?.label ?? (isThai ? 'ทบทวน' : 'Review');
        title = isThai
            ? '$label · ขั้น $stepNum/${provider.reviewSteps.length}'
            : '$label · Step $stepNum/${provider.reviewSteps.length}';
      }
    } else {
      final startDisplayVerse = _selectedRepeatStart < _selectedStartVerse
          ? _selectedRepeatStart
          : _selectedStartVerse;
      final surahName = widget.quranRepository
          .getSurahName(provider.surahNumber.toString())
          .replaceFirst(RegExp(r'^\d+\.\s*'), '');
      title = '$surahName ${provider.surahNumber}:$startDisplayVerse–$_selectedEndVerse';
    }

    Widget compactIcon({
      required Widget icon,
      required String tooltip,
      VoidCallback? onPressed,
      Color? color,
    }) {
      return IconButton(
        icon: icon,
        tooltip: tooltip,
        onPressed: onPressed,
        color: color,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 38, height: 38),
      );
    }

    Widget railButton({
      required Widget icon,
      required String label,
      required String tooltip,
      required VoidCallback onPressed,
      bool active = false,
      bool compact = false,
      Color? accentColor,
      Color? tintColor,
      Color? foregroundColor,
    }) {
      final resolvedAccent = accentColor ?? colorScheme.primary;
      final foreground = foregroundColor ??
          (active ? resolvedAccent : colorScheme.onSurfaceVariant);
      return Expanded(
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onPressed,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              child: Container(
                height: 34,
                padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 8),
                decoration: BoxDecoration(
                  color: active
                      ? (tintColor ?? resolvedAccent.withValues(alpha: 0.10))
                      : colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(
                    color: active
                        ? resolvedAccent.withValues(alpha: 0.45)
                        : colorScheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    icon,
                    SizedBox(width: compact ? 4 : 5),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 6,
        left: 4,
        right: 6,
        bottom: 8,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
        children: [
          compactIcon(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
            tooltip: isThai ? 'ออก' : 'Exit',
            onPressed: () => _confirmExit(context),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  eyebrow,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: modeColor,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          compactIcon(
            icon: const Icon(Icons.undo_rounded, size: 20),
            tooltip: isThai ? 'ย้อนการนับครั้งล่าสุด' : 'Undo last tally',
            color: colorScheme.onSurfaceVariant,
            onPressed: _handleUndo,
          ),
          compactIcon(
            icon: const Icon(Icons.refresh_rounded, size: 20),
            tooltip: isThai ? 'รีเซ็ตจำนวนรอบ' : 'Reset count',
            color: colorScheme.onSurfaceVariant,
            onPressed: () => _showResetDialog(context),
          ),
          compactIcon(
            icon: const Icon(Icons.tune_rounded, size: 20),
            tooltip: isThai ? 'ตั้งค่าด่วน' : 'Quick settings',
            color: colorScheme.onSurface,
            onPressed: () => _showQuickSettingsSheet(context, provider),
          ),
        ],
          ),
          const SizedBox(height: 6),
          Consumer<RecitationTrackerProvider>(
            builder: (context, tracker, _) {
              final isVoiceListening =
                  tracker.isListening && provider.isVoiceTrackingEligible;
              final activeBounds = _resolveActiveTrackingBounds(provider);
              final isHiddenState = provider.isLightReview
                  ? provider.hasMaskedWords
                  : provider.isTargetHidden;
              final showManualStepReveal = !isVoiceListening &&
                  !provider.isSessionCompleted &&
                  isHiddenState &&
                  activeBounds != null &&
                  activeBounds.totalNeeded > 1;
              final nextRevealAyah = showManualStepReveal
                  ? _nextUnrevealedVerse(provider)
                  : null;
              final useCompactRail = showManualStepReveal;
              final gapWidth = useCompactRail ? 6.0 : 8.0;
              return Row(
                children: [
                  railButton(
                    icon: Icon(
                      _isMushafView
                          ? Icons.view_agenda_outlined
                          : Icons.menu_book_rounded,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                    label: isThai
                        ? (_isMushafView ? 'ทีละอายะฮฺ' : 'มุศหัฟ')
                        : (_isMushafView ? 'Ayahs' : 'Mushaf'),
                    tooltip: isThai
                        ? (_isMushafView
                            ? 'สลับเป็นมุมมองทีละอายะฮฺ'
                            : 'สลับเป็นมุมมองมุศหัฟ')
                        : (_isMushafView
                            ? 'Switch to Ayah-by-Ayah View'
                            : 'Switch to Mushaf View'),
                    compact: useCompactRail,
                    onPressed: _toggleMushafListView,
                  ),
                  if (!provider.isSessionCompleted &&
                      !provider.isLightReview &&
                      provider.isCurrentStepDefaultHidden) ...[
                    SizedBox(width: gapWidth),
                    railButton(
                      icon: Icon(
                        provider.isTargetHidden
                            ? Icons.visibility_rounded
                            : Icons.visibility_off_rounded,
                        size: 16,
                        color: provider.isVisibilityOverridden
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      label: provider.isTargetHidden
                          ? (isThai ? 'แสดง' : 'Show')
                          : (isThai ? 'ซ่อน' : 'Hide'),
                      tooltip: isThai
                          ? (provider.isTargetHidden ? 'แสดงอายะฮฺ' : 'ซ่อนอายะฮฺ')
                          : (provider.isTargetHidden
                              ? 'Show Verse'
                              : 'Hide Verse'),
                      active: provider.isVisibilityOverridden,
                      compact: useCompactRail,
                      onPressed: () => provider.toggleVisibilityOverride(),
                    ),
                  ],
                  SizedBox(width: gapWidth),
                  Consumer<MushafAudioProvider>(
                    builder: (context, audio, _) {
                      final audioActive = audio.isPlaying ||
                          (_hifzAudioStartedInSession &&
                              audio.currentVerseKey != null);
                      return railButton(
                        icon: audio.isLoading
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colorScheme.primary,
                                ),
                              )
                            : Icon(
                                audioActive
                                    ? Icons.stop_circle_rounded
                                    : Icons.volume_up_rounded,
                                size: 16,
                              ),
                        label: audioActive
                            ? (isThai ? 'หยุด' : 'Stop')
                            : (isThai ? 'เสียง' : 'Audio'),
                        tooltip: audio.isLoading
                            ? 'Loading audio...'
                            : audioActive
                                ? (isThai ? 'หยุดเสียงอ่าน' : 'Stop Audio')
                                : (isThai ? 'เสียงอ่าน' : 'Audio Recitation'),
                        active: audioActive || audio.isLoading,
                        compact: useCompactRail,
                        onPressed: () {
                          if (isReview) {
                            _showReviewAudioOptionsDialog(context, provider);
                          } else {
                            _showNewVersesAudioOptionsDialog(context, provider);
                          }
                        },
                      );
                    },
                  ),
                  if (showManualStepReveal) ...[
                    SizedBox(width: gapWidth),
                    railButton(
                      icon: Icon(
                        nextRevealAyah != null
                            ? Icons.read_more_rounded
                            : Icons.check_circle_rounded,
                        size: 16,
                        color: nextRevealAyah == null ||
                                _voiceRevealedVerses.isNotEmpty ||
                                _voiceRevealedVerseKeys.isNotEmpty
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      label: nextRevealAyah != null
                          ? (isThai
                              ? 'ดู A.$nextRevealAyah'
                              : 'Ayah $nextRevealAyah')
                          : (isThai ? 'ครบแล้ว' : 'Done'),
                      tooltip: nextRevealAyah != null
                          ? (isThai
                              ? 'เปิดดูอายะฮฺที่ $nextRevealAyah'
                              : 'Reveal Ayah $nextRevealAyah')
                          : (isThai ? 'จบรอบแล้ว' : 'Round complete'),
                      active: nextRevealAyah == null ||
                          _voiceRevealedVerses.isNotEmpty ||
                          _voiceRevealedVerseKeys.isNotEmpty,
                      compact: true,
                      onPressed: () {
                        if (nextRevealAyah != null) {
                          _revealNextHiddenVerse(provider);
                        }
                      },
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Review body
  // ---------------------------------------------------------------------------
  Widget _buildReviewBody(BuildContext context, HifzSessionProvider provider,
      ColorScheme colorScheme, TextTheme textTheme) {
    final step = provider.currentReviewStep ??
        (provider.reviewSteps.isNotEmpty ? provider.reviewSteps.last : null);
    if (step == null) return const SizedBox();

    if (!_isMushafView) {
      return _buildReviewListView(context, provider, step, colorScheme, textTheme);
    }

    final isHiddenPhase = provider.isTargetHidden;
    final granularity = provider.reviewGranularity;

    final activeSurah = (granularity != ReviewGranularity.byPage)
        ? (step.surahNumber ?? step.primaryIndex)
        : null;
    final Set<String> highlightedVerseKeys = {
      for (final (s, v) in _getVersesForReviewStep(step, granularity)) '$s:$v'
    };

    return PageView.builder(
      key: const ValueKey('hifz_review_mushaf_pager'),
      controller: _reviewPageController,
      reverse: true,
      itemCount: _totalPages,
      onPageChanged: (index) {
        final newPage = index + 1;
        final tracker = _trackerProvider;
        final targetPage = tracker != null
            ? _getCurrentTargetPosition(provider, tracker).page
            : newPage;
        setState(() {
          _currentPage = newPage;
          _selectedPage = newPage;
          if (!_isProgrammaticPageChange &&
              tracker != null &&
              tracker.isListening &&
              newPage != targetPage) {
            _mushafAutoFollowPaused = true;
          }
        });
      },
      itemBuilder: (context, index) {
        final pageToShow = index + 1;
        return _buildReviewMushafView(
          key: ValueKey('review_page_$pageToShow'),
          context: context,
          provider: provider,
          step: step,
          colorScheme: colorScheme,
          pageToShow: pageToShow,
          activeSurah: activeSurah,
          highlightedVerseKeys: highlightedVerseKeys,
          isHiddenPhase: isHiddenPhase,
        );
      },
    );
  }

  void _markStepVersesRevealed(
    ReviewStep step,
    ReviewGranularity granularity,
  ) {
    for (final (s, v) in _getVersesForReviewStep(step, granularity)) {
      _voiceRevealedVerseKeys.add('$s:$v');
    }
  }

  void _clearVoiceStateForStep(
    ReviewStep step,
    ReviewGranularity granularity,
    RecitationTrackerProvider tracker,
  ) {
    final keysToClear = <String>[];
    for (final (s, v) in _getVersesForReviewStep(step, granularity)) {
      final key = '$s:$v';
      keysToClear.add(key);
      _voiceRevealedVerseKeys.remove(key);
      _voiceSkippedVerseKeys.remove(key);
      _weakOrAssistedVerseKeys.remove(key);
    }
    tracker.clearWordHighlightsForKeys(keysToClear);
  }

  List<(int surah, int verseNum)> _getVersesForReviewStep(
    ReviewStep step,
    ReviewGranularity granularity,
  ) {
    final List<(int surah, int verseNum)> verses = [];
    if (granularity == ReviewGranularity.byPage) {
      final pageData = getMedinaMushafPageData(
        step.primaryIndex,
        mushafId: _mushafId,
      );
      for (final item in pageData) {
        final int s = item['surah']!;
        final int start = item['start']!;
        final int end = item['end']!;
        for (int v = start; v <= end; v++) {
          verses.add((s, v));
        }
      }
    } else {
      final int s = step.surahNumber ?? step.primaryIndex;
      final int start = step.verseStart ?? 1;
      final int end = step.verseEnd ?? qcf.getVerseCount(s);
      for (int v = start; v <= end; v++) {
        verses.add((s, v));
      }
    }
    return verses;
  }

  List<InlineSpan> _buildWordByWordMaskedSpans({
    required BuildContext context,
    required String cleanedText,
    required int surahNum,
    required int verseNum,
    required WordMaskMode wordMaskMode,
    required bool isPeekActive,
    required bool isVerseRevealed,
    required RecitationTrackerProvider tracker,
    required TextStyle? baseBodyStyle,
    bool isLegacyFirstWordHint = false,
  }) {
    final colors = context.appColors;
    final tokens = cleanedText
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    String? verseMarkerToken;
    if (tokens.length > 1 && RegExp(r'^[\d٠-٩]+$').hasMatch(tokens.last)) {
      verseMarkerToken = tokens.removeLast();
    }

    final matchedIndices0 = tracker.getMatchedWordsForVerse(surahNum, verseNum);
    final flaggedIndices0 = tracker.getFlaggedWordsForVerse(surahNum, verseNum);
    final hintedIndices0 = tracker.getHintedWordsForVerse(surahNum, verseNum);
    final tilawaTotalWords =
        tracker.getTilawaTotalWordsForVerse(surahNum, verseNum);

    final spans = <InlineSpan>[];
    for (int wIdx = 0; wIdx < tokens.length; wIdx++) {
      final wordState = computeLightReviewWordVisualState(
        surahId: surahNum,
        ayahNum: verseNum,
        wordIndex0: wIdx,
        displayWordCount: tokens.length,
        tilawaTotalWords: tilawaTotalWords,
        wordMaskMode: wordMaskMode,
        isPeekActive: isPeekActive || (isLegacyFirstWordHint && wIdx == 0),
        isVerseRevealed: isVerseRevealed,
        matchedIndices0: matchedIndices0,
        flaggedWordIndices0: flaggedIndices0,
        hintedIndices0: hintedIndices0,
      );

      final TextStyle wordStyle;
      if (wordState.isMasked) {
        wordStyle = TextStyle(
          color: Colors.transparent,
          backgroundColor: colors.foreground.withValues(alpha: 0.08),
        );
      } else if (wordState.highlight == WordVisualHighlight.mistake) {
        wordStyle = TextStyle(
          color: colors.danger,
          backgroundColor: colors.danger.withValues(alpha: 0.16),
        );
      } else if (wordState.highlight == WordVisualHighlight.correct) {
        wordStyle = TextStyle(
          color: colors.primary,
          backgroundColor: colors.primary.withValues(alpha: 0.14),
        );
      } else if (wordState.highlight == WordVisualHighlight.hint) {
        wordStyle = TextStyle(
          color: colors.mushafGold,
          backgroundColor: colors.mushafGoldSoft,
        );
      } else {
        wordStyle = TextStyle(
          color: baseBodyStyle?.color,
        );
      }

      spans.add(TextSpan(text: tokens[wIdx], style: wordStyle));
      if (wIdx < tokens.length - 1 || verseMarkerToken != null) {
        spans.add(const TextSpan(text: ' '));
      }
    }

    if (verseMarkerToken != null) {
      spans.add(TextSpan(
        text: verseMarkerToken,
        style: TextStyle(
          color: baseBodyStyle?.color?.withValues(alpha: 0.78),
        ),
      ));
    }

    return spans;
  }

  Widget _buildReviewListView(
    BuildContext context,
    HifzSessionProvider provider,
    ReviewStep step,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final granularity = provider.reviewGranularity;
    final isHidden = provider.isTargetHidden;
    final isLightReview = provider.isLightReview;
    context.watch<TranslationManagerProvider>();
    final tracker = context.watch<RecitationTrackerProvider>();
    final activeTrackingSurah = _resolveActiveTrackingBounds(provider)?.surahNumber;
    final verses = _getVersesForReviewStep(step, granularity);
    final scriptMode = _resolveOneVerseScriptMode(listen: true);
    _ensureScriptAssetsLoaded(scriptMode);
    final arabicTextStyle = arabicReadingTextStyle(
      scriptMode,
      baseFontSize: 28,
      uthmaniHeight: 2.0,
    );

    if (verses.isEmpty) {
      return Center(
        child: Text(
          'No verses found for this step',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return ListView.separated(
      controller: _listScrollController,
      padding: EdgeInsets.symmetric(
        horizontal: isLandscape
            ? MediaQuery.sizeOf(context).width * 0.1
            : 16,
        vertical: 16,
      ),
      itemCount: verses.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final (surahNum, verseNum) = verses[index];
        final verseKey = '$surahNum:$verseNum';
        final translation = _getVerseTranslationText(context, surahNum, verseNum);
        final isVerseRevealed = _voiceRevealedVerseKeys.contains(verseKey) ||
            (granularity != ReviewGranularity.byPage &&
                _voiceRevealedVerses.contains(verseNum));
        final isVerseHidden = isLightReview
            ? (provider.hasMaskedWords &&
                !provider.isPeekActive &&
                !isVerseRevealed)
            : (isHidden && !isVerseRevealed);

        return KeyedSubtree(
          key: _keyForVerse(surahNum, verseNum),
          child: Consumer<MushafAudioProvider>(
          builder: (context, audio, _) {
            final isCurrentPlaying =
                audio.isPlaying && audio.currentVerseKey == verseKey;
            final isCurrentLoading =
                audio.isLoading && audio.currentVerseKey == verseKey;

            Widget playIcon;
            if (isCurrentLoading) {
              playIcon = SizedBox(
                width: 24,
                height: 24,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.primary,
                  ),
                ),
              );
            } else if (isCurrentPlaying) {
              playIcon = Icon(
                Icons.stop_circle_rounded,
                color: colorScheme.primary,
                size: 24,
              );
            } else {
              playIcon = const Icon(
                Icons.volume_up_outlined,
                size: 24,
              );
            }

            final notesProvider = context.watch<NotesProvider>();
            final readingProvider = context.watch<MushafReadingProvider>();
            final settings = context.watch<SettingsProvider>();
            final favorited = notesProvider.getNoteObjectForVerse(
                  surahNum.toString(),
                  verseNum.toString(),
                ) !=
                null;
            final bookmarked = readingProvider.isVerseBookmarked(
              1,
              1,
              verseKey,
            );

            final showBismillah =
                (verseNum == 1) && surahNum != 1 && surahNum != 9;

            final colors = context.appColors;
            final isThai = settings.languageCode == 'th';
            final matchedWords = tracker.getMatchedWordsForVerse(surahNum, verseNum);
            final flaggedWords = tracker.getFlaggedWordsForVerse(surahNum, verseNum);
            final hintedWords = tracker.getHintedWordsForVerse(surahNum, verseNum);
            final hasWordHighlights = (matchedWords?.isNotEmpty ?? false) ||
                (flaggedWords?.isNotEmpty ?? false) ||
                (hintedWords?.isNotEmpty ?? false);
            final isListeningCurrent = tracker.isListening &&
                activeTrackingSurah == surahNum &&
                tracker.currentExpectedAyah == verseNum;
            final isWeak = _weakOrAssistedVerseKeys.contains(verseKey) ||
                (granularity != ReviewGranularity.byPage &&
                    _weakOrAssistedVerses.contains(verseNum));
            final isHinted = (hintedWords?.isNotEmpty ?? false) ||
                (isVerseHidden &&
                    _hintedVerse == verseNum &&
                    (_hintedVerseKey == null || _hintedVerseKey == verseKey));
            final card = AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isWeak
                    ? colors.dangerSoft
                    : (isHinted
                        ? colors.mushafGoldSoft.withValues(alpha: 0.5)
                        : colors.surfaceMuted),
                borderRadius: BorderRadius.circular(AppTheme.radius),
                border: Border.all(
                  color: isWeak
                      ? colors.danger.withValues(alpha: 0.55)
                      : (isHinted
                          ? colors.mushafGold
                          : (isCurrentPlaying
                              ? colors.primary
                              : (isListeningCurrent
                                  ? colors.foreground.withValues(alpha: 0.40)
                                  : colors.borderSoft))),
                  width: (isCurrentPlaying ||
                          isListeningCurrent ||
                          isWeak ||
                          isHinted)
                      ? 1.5
                      : 1.0,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            verseKey,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isWeak
                                  ? colors.danger
                                  : colors.primary,
                            ),
                          ),
                          if (isWeak) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: colors.dangerSoft,
                                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                border: Border.all(color: colors.danger.withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.flag_outlined, size: 12, color: colors.danger),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Assisted',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colors.danger,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (isHinted) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: colors.mushafGoldSoft,
                                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                border: Border.all(color: colors.mushafGoldBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lightbulb_outline_rounded, size: 12, color: colors.mushafGold),
                                  const SizedBox(width: 3),
                                  Text(
                                    isThai
                                        ? 'ใบ้คำ (${hintedWords?.length ?? 1})'
                                        : 'Hint (${hintedWords?.length ?? 1})',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colors.mushafGold,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      PopupMenuButton<String>(
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          size: 20,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        onSelected: (val) async {
                          if (val == 'play') {
                            if (isCurrentPlaying || isCurrentLoading) {
                              _stopHifzAudio(audio);
                            } else {
                              _startHifzAudioRange(
                                audio,
                                surahNum.toString(),
                                [verseNum],
                              );
                            }
                          } else if (val == 'bookmark') {
                            if (!bookmarked) {
                              final ok =
                                  await GuestBookmarkWarningDialog.checkAndPrompt(
                                    context,
                                  );
                              if (!ok) return;
                            }
                            await readingProvider.toggleVerseBookmark(
                              mushafId: 1,
                              pageNumber: 1,
                              verseKey: verseKey,
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    bookmarked
                                        ? 'Bookmark removed'
                                        : 'Verse bookmarked',
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          } else if (val == 'favorite') {
                            final surahStr = surahNum.toString();
                            final verseStr = verseNum.toString();
                            if (favorited) {
                              await notesProvider.deleteNote(
                                  surahStr, verseStr);
                            } else {
                              await notesProvider.saveNote(
                                surahId: surahStr,
                                verseId: verseStr,
                                noteText: '',
                              );
                            }
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    favorited
                                        ? 'Removed from favorites'
                                        : 'Saved to favorites',
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          } else if (val == 'wbw') {
                            WordByWordSheet.show(context, verseKey: verseKey);
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'play',
                            child: Row(
                              children: [
                                Icon(
                                  isCurrentPlaying
                                      ? Icons.pause_circle_filled_rounded
                                      : Icons.play_circle_fill_rounded,
                                  size: 20,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  isCurrentPlaying
                                      ? 'Pause verse'
                                      : 'Play verse',
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'wbw',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.spellcheck_rounded,
                                  size: 20,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                const Text('แปลคำต่อคำ (Word by Word)'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'bookmark',
                            child: Row(
                              children: [
                                Icon(
                                  bookmarked
                                      ? Icons.bookmark_rounded
                                      : Icons.bookmark_border_rounded,
                                  size: 20,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  bookmarked
                                      ? 'Remove bookmark'
                                      : 'Bookmark',
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'favorite',
                            child: Row(
                              children: [
                                Icon(
                                  favorited
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 20,
                                  color: favorited
                                      ? Colors.red
                                      : colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  favorited
                                      ? 'Remove favorite'
                                      : 'Favorite',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (!isHidden)
                        IconButton(
                          icon: playIcon,
                          onPressed: () {
                            if (isCurrentPlaying || isCurrentLoading) {
                              _stopHifzAudio(audio);
                            } else {
                              _startHifzAudioRange(
                                audio,
                                surahNum.toString(),
                                [verseNum],
                              );
                            }
                          },
                        ),
                      Expanded(
                        child: FutureBuilder<String>(
                          future: widget.quranRepository.fetchArabicVerse(
                              surahNum.toString(), verseNum.toString()),
                          builder: (context, snapshot) {
                            final arabicText = snapshot.data ?? '';
                            final cleanedText = formatArabicVerseForScript(
                              mode: scriptMode,
                              surahId: surahNum,
                              verseId: verseNum,
                              uthmaniArabic: arabicText,
                            );
                            final isLegacyHintedVerse = isVerseHidden &&
                                _hintedVerse == verseNum &&
                                (_hintedVerseKey == null ||
                                    _hintedVerseKey == verseKey) &&
                                (activeTrackingSurah == null ||
                                    activeTrackingSurah == surahNum ||
                                    _hintedVerseKey == verseKey);
                            final useWordByWordMask =
                                isLightReview || isHidden || hasWordHighlights;
                            if (!useWordByWordMask &&
                                !isVerseHidden &&
                                scriptMode == ArabicScriptMode.tajweed) {
                              return ArabicVerseText(
                                scriptMode: scriptMode,
                                surahId: surahNum,
                                verseId: verseNum,
                                uthmaniText: arabicText,
                                fontSize: 28,
                                uthmaniHeight: 2.0,
                                color: textTheme.bodyLarge?.color,
                                textAlign: TextAlign.right,
                                tajweedTextAlign: TextAlign.right,
                                tajweedMushafId: _mushafId == 21 ? 21 : 11,
                              );
                            }
                            final List<InlineSpan> spans;
                            if (useWordByWordMask) {
                              spans = _buildWordByWordMaskedSpans(
                                context: context,
                                cleanedText: cleanedText,
                                surahNum: surahNum,
                                verseNum: verseNum,
                                wordMaskMode: isLightReview
                                    ? provider.wordMaskMode
                                    : (isHidden
                                        ? WordMaskMode.hidden
                                        : WordMaskMode.visible),
                                isPeekActive: provider.isPeekActive,
                                isVerseRevealed: isVerseRevealed,
                                tracker: tracker,
                                baseBodyStyle: textTheme.bodyLarge,
                                isLegacyFirstWordHint: isLegacyHintedVerse,
                              );
                            } else {
                              spans = [
                                TextSpan(
                                  text: cleanedText,
                                  style: TextStyle(
                                    color: isVerseHidden
                                        ? Colors.transparent
                                        : textTheme.bodyLarge?.color,
                                  ),
                                ),
                              ];
                            }

                            return Directionality(
                              textDirection: TextDirection.rtl,
                              child: RichText(
                                textAlign: TextAlign.right,
                                softWrap: true,
                                text: TextSpan(
                                  style: arabicTextStyle,
                                  children: spans,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_showWbw) ...[
                    const SizedBox(height: 12),
                    WordByWordView(
                      verseKey: verseKey,
                      isHidden: isVerseHidden,
                      isDarkMode:
                          Theme.of(context).brightness == Brightness.dark,
                    ),
                  ],
                  if (settings.showTranslationText && translation.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Divider(
                      height: 1,
                      thickness: 0.8,
                      color:
                          colorScheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                    const SizedBox(height: 10),
                    RichText(
                      softWrap: true,
                      text: TextSpan(
                        children: HtmlParser.parseTranslationText(
                          context,
                          translation,
                          getTranslationTextStyle(
                            context,
                            fontSize: settings.translationFontSize,
                            height: 1.5,
                            color: isVerseHidden
                                ? Colors.transparent
                                : colorScheme.onSurfaceVariant,
                            translationId: settings.primaryTranslationId,
                          ),
                          isVerseHidden ? Colors.transparent : colorScheme.primary,
                          verseKey: verseKey,
                          translationId: settings.primaryTranslationId,
                          isInteractive: !isVerseHidden,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );

            if (!showBismillah) return card;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 16),
                  child: Center(
                    child: Text(
                      'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
                      textDirection: TextDirection.rtl,
                      style: arabicReadingTextStyle(
                        scriptMode,
                        baseFontSize: 22,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                card,
              ],
            );
          },
        ),
        );
      },
    );
  }


  double _resolveMushafPageWidth(
    BoxConstraints constraints, {
    required bool isLandscape,
    bool clampPortraitTablet = false,
  }) {
    if (isLandscape) {
      return (constraints.maxWidth * 0.94).clamp(1.0, constraints.maxWidth);
    }
    if (clampPortraitTablet) {
      final isTablet = constraints.maxWidth > 600 || constraints.maxHeight > 900;
      if (isTablet) {
        return constraints.maxWidth.clamp(
          constraints.maxWidth < 300.0 ? constraints.maxWidth : 300.0,
          600.0,
        );
      }
    }
    return constraints.maxWidth;
  }

  Widget _buildReviewMushafView({
    Key? key,
    required BuildContext context,
    required HifzSessionProvider provider,
    required ReviewStep step,
    required ColorScheme colorScheme,
    required int pageToShow,
    required int? activeSurah,
    required Set<String> highlightedVerseKeys,
    required bool isHiddenPhase,
  }) {
    final tracker = context.watch<RecitationTrackerProvider>();
    final activeTrackingSurah =
        activeSurah ?? _resolveActiveTrackingBounds(provider)?.surahNumber;
    return Stack(
      key: key,
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isLandscape =
                  MediaQuery.orientationOf(context) == Orientation.landscape ||
                      constraints.maxWidth > constraints.maxHeight;
              final pageWidth = _resolveMushafPageWidth(
                constraints,
                isLandscape: isLandscape,
              );
              final double? pageHeight =
                  isLandscape ? null : constraints.maxHeight;
              final actualMushafId = _mushafId;
              final isDark = Theme.of(context).brightness == Brightness.dark;
              final v4Tajweed =
                  _maybeMushafProvider(listen: true)?.v4TajweedEnabled ?? false;
            final page = Padding(
                padding: const EdgeInsets.symmetric(vertical: 16.0),
                child: SizedBox(
                  width: pageWidth,
                  height: pageHeight,
                  child: InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 4.0,
            child: FutureBuilder<MushafPage>(
              future: _getMushafPageFuture(
                actualMushafId,
                pageToShow,
                isDark: isDark,
                v4Tajweed: v4Tajweed,
              ),
              builder: (context, snapshot) {
                if (!snapshot.hasData ||
                    snapshot.data!.pageNumber != pageToShow) {
                  return const MushafPageSkeleton();
                }
                final mushafPage = snapshot.data!;
                _registerMushafPageLines(
                  pageNumber: mushafPage.pageNumber,
                  lines: mushafPage.lines,
                );
                final layout = MushafLayoutProfile.forMushaf(actualMushafId);
                final fontFamily = widget.foundationRepository.getFontFamily(
                  actualMushafId,
                  pageToShow,
                  isDark: isDark,
                  v4Tajweed: v4Tajweed,
                );
                final bottomFrameSurah = inferBottomSurahFrameForPage(
                  mushafPage,
                  actualMushafId,
                );

                final surahStartsByLine = <int, List<String>>{};
                for (final v in mushafPage.verses) {
                  if (v.verseId != '1' || v.words.isEmpty) continue;
                  surahStartsByLine
                      .putIfAbsent(v.words.first.lineNumber, () => [])
                      .add(v.surahId);
                }
                final verseEndWords = <MushafWord>{};
                for (final v in mushafPage.verses) {
                  if (v.words.isNotEmpty) verseEndWords.add(v.words.last);
                }

                final Map<String, int> displayWordCountsByVerse = {};
                for (final l in mushafPage.lines) {
                  for (final w in l) {
                    if (!verseEndWords.contains(w)) {
                      final prev = displayWordCountsByVerse[w.verseKey] ?? 0;
                      if (w.position > prev) {
                        displayWordCountsByVerse[w.verseKey] = w.position;
                      }
                    }
                  }
                }

                WordVisualState? resolveReviewWordState(
                  String verseKey,
                  int wordPosition,
                ) {
                  final parts = verseKey.split(':');
                  if (parts.length != 2) return null;
                  final surahId = int.tryParse(parts[0]);
                  final ayahNum = int.tryParse(parts[1]);
                  if (surahId == null || ayahNum == null) return null;

                  final inScope = provider.isLightReview
                      ? isVerseInReviewSessionScope(
                          surahId: surahId,
                          ayahNum: ayahNum,
                          mushafPageNumber: mushafPage.pageNumber,
                          granularity: provider.reviewGranularity,
                          targetParams: provider.reviewTargetParams,
                          activeSurahId: activeSurah ?? surahId,
                          isWordInActiveVerseSet:
                              highlightedVerseKeys.contains(verseKey),
                        )
                      : highlightedVerseKeys.contains(verseKey);
                  if (!inScope) return null;

                  final matched =
                      tracker.getMatchedWordsForVerse(surahId, ayahNum);
                  final flagged =
                      tracker.getFlaggedWordsForVerse(surahId, ayahNum);
                  final hinted =
                      tracker.getHintedWordsForVerse(surahId, ayahNum);
                  final hasWordHighlights = (matched?.isNotEmpty ?? false) ||
                      (flagged?.isNotEmpty ?? false) ||
                      (hinted?.isNotEmpty ?? false);

                  if (!provider.isLightReview &&
                      !isHiddenPhase &&
                      !hasWordHighlights) {
                    return null;
                  }

                  final isRevealed =
                      _voiceRevealedVerseKeys.contains(verseKey) ||
                          (activeSurah == surahId &&
                              _voiceRevealedVerses.contains(ayahNum));
                  final isLegacyHintedFirstWord = _hintedVerse == ayahNum &&
                      wordPosition == 1 &&
                      (_hintedVerseKey == null ||
                          _hintedVerseKey == verseKey) &&
                      (activeTrackingSurah == null ||
                          activeTrackingSurah == surahId ||
                          _hintedVerseKey == verseKey);

                  return computeLightReviewWordVisualState(
                    surahId: surahId,
                    ayahNum: ayahNum,
                    wordIndex0: (wordPosition - 1).clamp(0, 999),
                    displayWordCount: displayWordCountsByVerse[verseKey] ?? 1,
                    tilawaTotalWords:
                        tracker.getTilawaTotalWordsForVerse(surahId, ayahNum),
                    wordMaskMode: provider.isLightReview
                        ? provider.wordMaskMode
                        : (isHiddenPhase
                            ? WordMaskMode.hidden
                            : WordMaskMode.visible),
                    isPeekActive:
                        provider.isPeekActive || isLegacyHintedFirstWord,
                    isVerseRevealed: isRevealed,
                    matchedIndices0: matched,
                    flaggedWordIndices0: flagged,
                    hintedIndices0: hinted,
                  );
                }

                final Set<String> standardRevealedKeys = {
                  ..._voiceRevealedVerseKeys,
                  if (activeSurah != null)
                    ..._voiceRevealedVerses.map((v) => '$activeSurah:$v'),
                };
                bool hasPerWordTrackerData(String verseKey) {
                  final parts = verseKey.split(':');
                  if (parts.length != 2) return false;
                  final s = int.tryParse(parts[0]);
                  final v = int.tryParse(parts[1]);
                  if (s == null || v == null) return false;
                  return (tracker.getMatchedWordsForVerse(s, v)?.isNotEmpty ??
                          false) ||
                      (tracker.getFlaggedWordsForVerse(s, v)?.isNotEmpty ??
                          false);
                }
                final Set<String> standardWeakKeys = {
                  for (final k in _weakOrAssistedVerseKeys)
                    if (!hasPerWordTrackerData(k)) k,
                  if (activeSurah != null)
                    for (final v in _weakOrAssistedVerses)
                      if (!hasPerWordTrackerData('$activeSurah:$v'))
                        '$activeSurah:$v',
                };
                final String? effectiveHintKey = _hintedVerseKey ??
                    ((activeTrackingSurah != null && _hintedVerse != null)
                        ? '$activeTrackingSurah:$_hintedVerse'
                        : null);

                return LayoutBuilder(
                  builder: (ctx, constraints) {
                    return Padding(
                      padding: EdgeInsets.symmetric(horizontal: layout.horizontalPadding),
                      child: FittedBox(
                        fit: BoxFit.contain,
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                        width: layout.pageWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int lineIndex = 0;
                                lineIndex < mushafPage.lines.length;
                                lineIndex++) ...[
                              for (final sid in surahStartsByLine[
                                          mushafPage.lines[lineIndex].first
                                              .lineNumber] ??
                                      const <String>[])
                                DecoratedBox(
                                  decoration: (provider.isLightReview &&
                                          activeSurah != null &&
                                          sid == activeSurah.toString())
                                      ? BoxDecoration(
                                          color: colorScheme.onSurface
                                              .withValues(
                                            alpha: Theme.of(ctx).brightness ==
                                                    Brightness.dark
                                                ? 0.10
                                                : 0.06,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                            color: colorScheme.onSurface
                                                .withValues(
                                              alpha: Theme.of(ctx).brightness ==
                                                      Brightness.dark
                                                  ? 0.24
                                                  : 0.16,
                                            ),
                                            width: 1,
                                          ),
                                        )
                                      : const BoxDecoration(),
                                  child: QcfSurahHeader(
                                    surahNumber: int.tryParse(sid) ?? 0,
                                    colors: AppTheme.colors(
                                        isDark: Theme.of(ctx).brightness ==
                                            Brightness.dark),
                                    showSurahFrame: shouldShowSurahFrameAboveLine(
                                      actualMushafId,
                                      sid,
                                      mushafPage.lines[lineIndex].first
                                          .lineNumber,
                                    ),
                                    showBismillahText: true,
                                    isIndoPak:
                                        isIndoPak15Layout(actualMushafId),
                                  ),
                                ),
                              MushafLine(
                                key: _keyForMushafLine(
                                  isReview: true,
                                  pageNumber: mushafPage.pageNumber,
                                  lineIndex: lineIndex,
                                ),
                                line: mushafPage.lines[lineIndex],
                                fontFamily: fontFamily,
                                mushafId: actualMushafId,
                                pageNumber: mushafPage.pageNumber,
                                lineWidth: layout.lineWidth,
                                lineHeight: layout.lineHeight,
                                lineVerticalPadding: layout.lineVerticalPadding,
                                wordPadding: layout.wordPadding,
                                verseEndWords: verseEndWords,
                                surahStartsByLine: surahStartsByLine,
                                highlightedVerseKey: null,
                                highlightedVerseKeys: provider.isLightReview
                                    ? highlightedVerseKeys
                                    : (isHiddenPhase
                                        ? standardRevealedKeys
                                        : highlightedVerseKeys),
                                weakVerseKeys: provider.isLightReview
                                    ? const <String>{}
                                    : standardWeakKeys,
                                hintedVerseKeys: effectiveHintKey != null
                                    ? {effectiveHintKey}
                                    : null,
                                onVerseTap: (verseKey) {
                                  if (provider.isLightReview) {
                                    if (provider.wordMaskMode !=
                                            WordMaskMode.visible &&
                                        highlightedVerseKeys
                                            .contains(verseKey)) {
                                      provider.toggleVisibilityOverride();
                                    } else {
                                      _toggleChrome();
                                    }
                                  } else if (provider
                                          .isCurrentStepDefaultHidden &&
                                      highlightedVerseKeys
                                          .contains(verseKey)) {
                                    provider.toggleVisibilityOverride();
                                  } else {
                                    _toggleChrome();
                                  }
                                },
                                onVerseLongPressStart: (_) {},
                                onVerseLongPress: (_) {},
                                isVerseHidden: (verseKey) {
                                  if (provider.isLightReview) return false;
                                  if (!isHiddenPhase) return false;
                                  if (!highlightedVerseKeys.contains(verseKey)) {
                                    return false;
                                  }
                                  if (_voiceRevealedVerseKeys.contains(verseKey)) {
                                    return false;
                                  }
                                  final parts = verseKey.split(':');
                                  if (activeSurah != null &&
                                      parts.length == 2 &&
                                      parts[0] == activeSurah.toString()) {
                                    final vNum = int.tryParse(parts[1]);
                                    if (vNum != null) {
                                      return !_voiceRevealedVerses.contains(vNum);
                                    }
                                  }
                                  return true;
                                },
                                isWordHidden: (verseKey, wordPosition) {
                                  final wordState = resolveReviewWordState(
                                      verseKey, wordPosition);
                                  if (wordState != null) {
                                    return wordState.isMasked;
                                  }
                                  if (effectiveHintKey != null &&
                                      verseKey == effectiveHintKey) {
                                    return wordPosition != 1;
                                  }
                                  if (!isHiddenPhase) return false;
                                  if (!highlightedVerseKeys.contains(verseKey)) {
                                    return false;
                                  }
                                  if (_voiceRevealedVerseKeys.contains(verseKey)) {
                                    return false;
                                  }
                                  final parts = verseKey.split(':');
                                  if (activeSurah != null &&
                                      parts.length == 2 &&
                                      parts[0] == activeSurah.toString()) {
                                    final vNum = int.tryParse(parts[1]);
                                    if (vNum != null) {
                                      return !_voiceRevealedVerses.contains(vNum);
                                    }
                                  }
                                  return true;
                                },
                                isWordMistake: (verseKey, wordPosition) =>
                                    resolveReviewWordState(
                                            verseKey, wordPosition)
                                        ?.highlight ==
                                    WordVisualHighlight.mistake,
                                hiddenWordBackgroundColor:
                                    (verseKey, wordPosition) {
                                  if (!provider.isLightReview ||
                                      provider.wordMaskMode !=
                                          WordMaskMode.partial) {
                                    return null;
                                  }
                                  final isDark = Theme.of(ctx).brightness ==
                                      Brightness.dark;
                                  final isActiveTarget =
                                      highlightedVerseKeys.contains(verseKey);
                                  return isActiveTarget
                                      ? colorScheme.onSurface.withValues(
                                          alpha: isDark ? 0.22 : 0.14)
                                      : colorScheme.onSurface.withValues(
                                          alpha: isDark ? 0.10 : 0.05);
                                },
                                isWordHighlighted: (verseKey, wordPosition) {
                                  final wordState = resolveReviewWordState(
                                      verseKey, wordPosition);
                                  if (wordState != null) {
                                    return wordState.highlight ==
                                        WordVisualHighlight.correct;
                                  }
                                  return false;
                                },
                                isWordActiveTarget: (verseKey, wordPosition) {
                                  if (!highlightedVerseKeys
                                      .contains(verseKey)) {
                                    return false;
                                  }
                                  final wordState = resolveReviewWordState(
                                      verseKey, wordPosition);
                                  if (wordState != null) {
                                    final isEndWord = wordPosition >
                                        (displayWordCountsByVerse[verseKey] ??
                                            0);
                                    return (isEndWord || !wordState.isMasked) &&
                                        wordState.highlight ==
                                            WordVisualHighlight.none;
                                  }
                                  return !provider.isLightReview &&
                                      !isHiddenPhase;
                                },
                                isWordHinted: (verseKey, wordPosition) =>
                                    resolveReviewWordState(
                                            verseKey, wordPosition)
                                        ?.highlight ==
                                    WordVisualHighlight.hint,
                                isPeekActive: provider.isPeekActive,
                              ),
                            ],
                            if (bottomFrameSurah != null)
                              QcfSurahHeader(
                                surahNumber: bottomFrameSurah,
                                colors: AppTheme.colors(
                                    isDark: Theme.of(ctx).brightness ==
                                        Brightness.dark),
                                showSurahFrame: true,
                                showBismillahText: false,
                              ),
                          ],
                        ),
                      ),
                    ),
                    );
                  },
                );
              },
            ),
          ),
        ),
      );

              return isLandscape
                  ? _wrapLandscapeMushafScrollView(
                      isReview: true,
                      pageNumber: pageToShow,
                      child: Center(child: page),
                    )
                  : page;
            },
          ),
        ),

        if (isHiddenPhase)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Container(
                height: 64,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      colorScheme.errorContainer.withValues(alpha: 0.18),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // New Verses body
  // ---------------------------------------------------------------------------
  Widget _buildNewVersesBody(BuildContext context, HifzSessionProvider provider,
      ColorScheme colorScheme, TextTheme textTheme) {
    final currentTask = provider.currentTask;

    return _isMushafView
        ? PageView.builder(
            key: const ValueKey('hifz_new_verses_mushaf_pager'),
            controller: _newVersesPageController,
            reverse: true,
            itemCount: _totalPages,
            onPageChanged: (index) {
              final newPage = index + 1;
              final tracker = _trackerProvider;
              final targetPage = tracker != null
                  ? _getCurrentTargetPosition(provider, tracker).page
                  : newPage;
              setState(() {
                _currentPage = newPage;
                if (!_isProgrammaticPageChange &&
                    tracker != null &&
                    tracker.isListening &&
                    newPage != targetPage) {
                  _mushafAutoFollowPaused = true;
                }
              });
            },
            itemBuilder: (context, index) {
              return _buildMushafView(
                  context, provider, currentTask, colorScheme, index + 1,
                  key: ValueKey('nv_mushaf_${index + 1}'));
            },
          )
        : _buildListView(context, provider, currentTask, colorScheme, textTheme);
  }

  // ---------------------------------------------------------------------------
  // Landscape side rails (Left: nav & visibility tools, Right: mic & tally)
  // ---------------------------------------------------------------------------
  Widget _buildLandscapeCenterBottomOverlay(
    BuildContext context,
    HifzSessionProvider provider,
    ColorScheme colorScheme,
    TextTheme textTheme,
    bool isReview,
  ) {
    final colors = context.appColors;
    return Consumer<MushafAudioProvider>(
      builder: (context, audio, _) {
        final showAudioPlayer = audio.isPlaying ||
            audio.isLoading ||
            (_hifzAudioStartedInSession && audio.currentVerseKey != null);
        final isCompleted = isReview
            ? provider.isReviewSessionCompleted
            : provider.isSessionCompleted;
        if (!showAudioPlayer && !isCompleted) {
          return const SizedBox.shrink();
        }
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(
              top: BorderSide(color: colors.borderSoft, width: 1.0),
            ),
          ),
          child: SafeArea(
            top: false,
            left: false,
            right: false,
            child: showAudioPlayer
                ? _buildLiveAudioPlayerBar(context, audio, colorScheme, textTheme)
                : _buildCompletedBottomBar(
                    context, provider, colorScheme, textTheme, isReview),
          ),
        );
      },
    );
  }

  Widget _buildLandscapeLeftRail(
    BuildContext context,
    HifzSessionProvider provider,
    ColorScheme colorScheme,
    bool isReview,
  ) {
    final colors = context.appColors;
    final isThai =
        Provider.of<SettingsProvider>(context, listen: false).languageCode ==
            'th';

    Widget railActionButton({
      required IconData icon,
      required String label,
      required bool active,
      required VoidCallback onTap,
      Color? activeColor,
      bool filled = false,
    }) {
      final resolved = activeColor ?? colorScheme.primary;
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: active
                  ? (filled ? resolved : resolved.withValues(alpha: 0.14))
                  : colors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(
                color: active ? resolved : colors.borderSoft,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: active
                      ? (filled ? colorScheme.onPrimary : resolved)
                      : colors.textMuted,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: active
                          ? (filled ? colorScheme.onPrimary : resolved)
                          : colors.foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          right: BorderSide(color: colors.borderSoft, width: 1.0),
        ),
      ),
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: 112,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top quick nav: Back + Toggle Top Bar Menu
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: isThai ? 'กลับ' : 'Back',
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => _confirmExit(context),
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                            child: Container(
                              height: 36,
                              decoration: BoxDecoration(
                                color: colors.surfaceMuted,
                                borderRadius:
                                    BorderRadius.circular(AppTheme.radiusSm),
                                border: Border.all(color: colors.borderSoft),
                              ),
                              child: Icon(
                                Icons.arrow_back_ios_new_rounded,
                                size: 15,
                                color: colors.foreground,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Tooltip(
                        message: context.tr('menu'),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: _toggleChrome,
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                            child: Container(
                              height: 36,
                              decoration: BoxDecoration(
                                color: _chromeVisible
                                    ? colorScheme.primary
                                        .withValues(alpha: 0.14)
                                    : colors.surfaceMuted,
                                borderRadius:
                                    BorderRadius.circular(AppTheme.radiusSm),
                                border: Border.all(
                                  color: _chromeVisible
                                      ? colorScheme.primary
                                      : colors.borderSoft,
                                ),
                              ),
                              child: Icon(
                                _chromeVisible
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.tune_rounded,
                                size: 17,
                                color: _chromeVisible
                                    ? colorScheme.primary
                                    : colors.foreground,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Divider(height: 1, color: colors.borderSoft),
                const SizedBox(height: 8),

                // Visibility & Mask tools
                Expanded(
                  child: SingleChildScrollView(
                    child: isReview && provider.isLightReview
                        ? Consumer<RecitationTrackerProvider>(
                            builder: (context, tracker, _) {
                              final showPeek =
                                  provider.wordMaskMode != WordMaskMode.visible;
                              final showReset = tracker.hasAnyWordHighlights ||
                                  _voiceRevealedVerses.isNotEmpty ||
                                  _voiceRevealedVerseKeys.isNotEmpty ||
                                  _voiceSkippedVerseKeys.isNotEmpty ||
                                  _weakOrAssistedVerses.isNotEmpty ||
                                  _weakOrAssistedVerseKeys.isNotEmpty;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  railActionButton(
                                    icon: Icons.visibility_rounded,
                                    label: isThai ? 'เปิดอ่าน' : 'Visible',
                                    active: provider.wordMaskMode ==
                                        WordMaskMode.visible,
                                    filled: true,
                                    onTap: () => provider
                                        .setWordMaskMode(WordMaskMode.visible),
                                  ),
                                  const SizedBox(height: 6),
                                  railActionButton(
                                    icon: Icons.contrast_rounded,
                                    label: isThai ? 'บางคำ' : 'Partial',
                                    active: provider.wordMaskMode ==
                                        WordMaskMode.partial,
                                    filled: true,
                                    onTap: () => provider
                                        .setWordMaskMode(WordMaskMode.partial),
                                  ),
                                  const SizedBox(height: 6),
                                  railActionButton(
                                    icon: Icons.visibility_off_rounded,
                                    label: isThai ? 'ซ่อนหมด' : 'Hidden',
                                    active: provider.wordMaskMode ==
                                        WordMaskMode.hidden,
                                    filled: true,
                                    onTap: () => provider
                                        .setWordMaskMode(WordMaskMode.hidden),
                                  ),
                                  if (showPeek) ...[
                                    const SizedBox(height: 8),
                                    railActionButton(
                                      icon: provider.isPeekActive
                                          ? Icons.visibility_rounded
                                          : Icons.remove_red_eye_outlined,
                                      label: isThai ? 'แอบดู' : 'Peek',
                                      active: provider.isPeekActive,
                                      activeColor: colorScheme.secondary,
                                      onTap: () =>
                                          provider.toggleVisibilityOverride(),
                                    ),
                                  ],
                                  if (showReset) ...[
                                    const SizedBox(height: 6),
                                    railActionButton(
                                      icon: Icons.cleaning_services_outlined,
                                      label: isThai ? 'ล้างสี' : 'Reset',
                                      active: false,
                                      onTap: () {
                                        tracker.clearWordHighlights();
                                        setState(() {
                                          _voiceRevealedVerses.clear();
                                          _voiceRevealedVerseKeys.clear();
                                          _voiceSkippedVerseKeys.clear();
                                          _weakOrAssistedVerses.clear();
                                          _weakOrAssistedVerseKeys.clear();
                                          _hintedVerse = null;
                                          _hintedVerseKey = null;
                                          _lastSkippedVerse = null;
                                        });
                                        final bounds =
                                            _resolveActiveTrackingBounds(
                                                provider);
                                        if (tracker.isListening &&
                                            bounds != null) {
                                          tracker.updateActiveRange(
                                            surah: bounds.surahNumber,
                                            startAyah: bounds.startAyah,
                                            endAyah: bounds.endAyah,
                                            initialExpectedAyah:
                                                bounds.startAyah,
                                          );
                                        }
                                      },
                                    ),
                                  ],
                                ],
                              );
                            },
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (provider.isCurrentStepDefaultHidden ||
                                  provider.isPeekActive)
                                railActionButton(
                                  icon: provider.isPeekActive
                                      ? Icons.visibility_rounded
                                      : Icons.visibility_off_rounded,
                                  label: provider.isPeekActive
                                      ? (isThai ? 'ซ่อนกลับ' : 'Hide')
                                      : (isThai ? 'แอบดู' : 'Peek'),
                                  active: provider.isPeekActive,
                                  activeColor: colorScheme.secondary,
                                  onTap: () =>
                                      provider.toggleVisibilityOverride(),
                                ),
                            ],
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

  Widget _buildLandscapeRightRail(
    BuildContext context,
    HifzSessionProvider provider,
    ColorScheme colorScheme,
    bool isReview,
  ) {
    final colors = context.appColors;
    final isThai =
        Provider.of<SettingsProvider>(context, listen: false).languageCode ==
            'th';
    final isCompleted = isReview
        ? provider.isReviewSessionCompleted
        : provider.isSessionCompleted;

    // Resolve tally button metadata (same logic as portrait bottom bar)
    Color accentColor = colorScheme.primary;
    String taskLabel = '';
    String value = '';
    if (isReview) {
      final tally = provider.reviewTally;
      final target = provider.reviewTargetTally;
      value = '$tally/$target';
      if (provider.isLightReview) {
        switch (provider.wordMaskMode) {
          case WordMaskMode.visible:
            accentColor = colorScheme.primary;
            break;
          case WordMaskMode.partial:
            accentColor = colorScheme.secondary;
            break;
          case WordMaskMode.hidden:
            accentColor = colorScheme.error;
            break;
        }
        taskLabel = provider.reviewSteps.length > 1
            ? '${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}'
            : (isThai ? '1 รอบ' : '1x');
      } else {
        accentColor = provider.reviewPhase == ReviewPhase.hidden
            ? colorScheme.error
            : colorScheme.primary;
        taskLabel = isThai
            ? 'ขั้น ${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}'
            : 'Step ${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}';
      }
    } else {
      final currentTask = provider.currentTask;
      if (currentTask != null) {
        accentColor = currentTask.mode == TextVisibilityMode.hidden
            ? colorScheme.error
            : colorScheme.primary;
        value = '${currentTask.currentProgress}/${currentTask.targetRepetitions}';
        taskLabel = currentTask.type == TaskType.singleVerse
            ? 'V${currentTask.verseNumbers.join('·')}'
            : 'V${currentTask.verseNumbers.first}–${currentTask.verseNumbers.last}';
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          left: BorderSide(color: colors.borderSoft, width: 1.0),
        ),
      ),
      child: SafeArea(
        left: false,
        child: SizedBox(
          width: 118,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top: Mic + Live Listening Tools (Hint / Reveal)
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (provider.isVoiceTrackingEligible)
                          Consumer<RecitationTrackerProvider>(
                            builder: (context, tracker, _) {
                              final isListening = tracker.isListening;
                              final isInitializing = tracker.isInitializing ||
                                  tracker.isStartingMic;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      onTap: () =>
                                          _toggleVoiceRecitationMic(tracker),
                                      borderRadius: BorderRadius.circular(
                                          AppTheme.radius),
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 180),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: isListening
                                              ? colorScheme.primary
                                                  .withValues(alpha: 0.14)
                                              : colors.surfaceMuted,
                                          borderRadius: BorderRadius.circular(
                                              AppTheme.radius),
                                          border: Border.all(
                                            color: isListening
                                                ? colorScheme.primary
                                                : colors.borderSoft,
                                            width: isListening ? 1.4 : 1.0,
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                if (isInitializing)
                                                  SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color:
                                                          colorScheme.primary,
                                                    ),
                                                  )
                                                else
                                                  Icon(
                                                    isListening
                                                        ? Icons.mic_rounded
                                                        : Icons.mic_off_rounded,
                                                    size: 18,
                                                    color: isListening
                                                        ? colorScheme.primary
                                                        : colors.textMuted,
                                                  ),
                                                const SizedBox(width: 5),
                                                Flexible(
                                                  child: Text(
                                                    isListening
                                                        ? (isThai
                                                            ? 'กำลังฟัง'
                                                            : 'Mic On')
                                                        : (isThai
                                                            ? 'เปิดไมค์'
                                                            : 'Mic Off'),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: GoogleFonts
                                                        .notoSansThai(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: isListening
                                                          ? colorScheme.primary
                                                          : colors.foreground,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            if (isListening) ...[
                                              const SizedBox(height: 6),
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    _BreathingDot(
                                                      color: colors.primary,
                                                      size: 6,
                                                    ),
                                                    const SizedBox(width: 5),
                                                    _buildMicLevelBars(
                                                      tracker.audioLevel,
                                                      colors.primary,
                                                      compact: true,
                                                    ),
                                                    const SizedBox(width: 5),
                                                    Text(
                                                      isThai
                                                          ? 'อายะฮฺ ${tracker.currentExpectedAyah}'
                                                          : 'A.${tracker.currentExpectedAyah}',
                                                      style: GoogleFonts
                                                          .notoSansThai(
                                                        fontSize: 10.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: colors.textStrong,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (isListening) ...[
                                    const SizedBox(height: 8),
                                    Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        onTap: () =>
                                            _handleHintCurrentVerse(tracker),
                                        borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 7),
                                          decoration: BoxDecoration(
                                            color: colors.surface,
                                            borderRadius: BorderRadius.circular(
                                                AppTheme.radiusSm),
                                            border: Border.all(
                                              color: colors.mushafGoldBorder,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Icon(
                                                Icons.lightbulb_outline_rounded,
                                                size: 14,
                                                color: colors.mushafGold,
                                              ),
                                              const SizedBox(width: 4),
                                              Flexible(
                                                child: Text(
                                                  isThai ? 'ใบ้คำ' : 'Hint',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style:
                                                      GoogleFonts.notoSansThai(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: colors.mushafGold,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        onTap: () =>
                                            _handleSkipCurrentVerse(tracker),
                                        borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 7),
                                          decoration: BoxDecoration(
                                            color: colors.dangerSoft,
                                            borderRadius: BorderRadius.circular(
                                                AppTheme.radiusSm),
                                            border: Border.all(
                                              color: colors.danger
                                                  .withValues(alpha: 0.45),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Icon(
                                                Icons.visibility_outlined,
                                                size: 14,
                                                color: colors.danger,
                                              ),
                                              const SizedBox(width: 4),
                                              Flexible(
                                                child: Text(
                                                  isThai ? 'เฉลย' : 'Reveal',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style:
                                                      GoogleFonts.notoSansThai(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: colors.danger,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                        Consumer<RecitationTrackerProvider>(
                          builder: (context, tracker, _) {
                            final target =
                                _getCurrentTargetPosition(provider, tracker);
                            final isOffPage =
                                _isMushafView && _currentPage != target.page;
                            final isAway =
                                _mushafAutoFollowPaused || isOffPage;
                            final showCurrentWord = tracker.isListening ||
                                tracker.hasAnyWordHighlights ||
                                isAway;
                            if (!showCurrentWord) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Tooltip(
                                message: isThai
                                    ? 'ไปคำ/อายะฮฺปัจจุบัน'
                                    : 'Go to current word',
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    key: const ValueKey(
                                        'hifz_go_to_current_button'),
                                    onTap: _jumpToCurrentWord,
                                    borderRadius: BorderRadius.circular(
                                        AppTheme.radiusSm),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: isAway
                                            ? colorScheme.primary
                                                .withValues(alpha: 0.14)
                                            : colors.surface,
                                        borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm),
                                        border: Border.all(
                                          color: isAway
                                              ? colorScheme.primary
                                              : colors.borderSoft,
                                          width: isAway ? 1.3 : 1.0,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.my_location_rounded,
                                            size: 14,
                                            color: isAway
                                                ? colorScheme.primary
                                                : colors.textStrong,
                                          ),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              isThai
                                                  ? 'คำปัจจุบัน'
                                                  : 'Current',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.notoSansThai(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: isAway
                                                    ? colorScheme.primary
                                                    : colors.textStrong,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom-right pinned Tally "+" button (right under right thumb!)
                if (!isCompleted && value.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Consumer<MushafAudioProvider>(
                    builder: (context, audio, _) {
                      return FilledButton(
                        onPressed: (audio.isPlaying || _isTransitioningStep)
                            ? null
                            : () => _handleIncrementOrAdvance(),
                        style: FilledButton.styleFrom(
                          backgroundColor: accentColor,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor:
                              accentColor.withValues(alpha: 0.35),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radius),
                          ),
                          padding: const EdgeInsets.symmetric(
                              vertical: 10, horizontal: 8),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (taskLabel.isNotEmpty)
                              Text(
                                taskLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.88),
                                ),
                              ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '${isThai ? 'นับ' : 'Tally'} $value',
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(Icons.add_rounded, size: 16),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Bottom bar
  // ---------------------------------------------------------------------------
  Widget _buildBottomBar(BuildContext context, HifzSessionProvider provider,
      ColorScheme colorScheme, TextTheme textTheme, bool isReview) {
    final colors = context.appColors;
    return Consumer<MushafAudioProvider>(
      builder: (context, audio, _) {
        final showAudioPlayer = audio.isPlaying ||
            audio.isLoading ||
            (_hifzAudioStartedInSession && audio.currentVerseKey != null);
        final isCompleted = isReview
            ? provider.isReviewSessionCompleted
            : provider.isSessionCompleted;

        return Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(
              top: BorderSide(color: colors.borderSoft, width: 1.0),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showAudioPlayer)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildLiveAudioPlayerBar(context, audio, colorScheme, textTheme),
                  )
                else if (isCompleted)
                  _buildCompletedBottomBar(context, provider, colorScheme, textTheme, isReview)
                else ...[
                  if (provider.isVoiceTrackingEligible)
                    Consumer<RecitationTrackerProvider>(
                      builder: (context, tracker, _) {
                        if (!tracker.isListening) {
                          return const SizedBox.shrink();
                        }
                        return _buildActiveVoiceRecitationStrip(context, tracker);
                      },
                    ),
                  if (isReview)
                    _buildReviewBottomBar(context, provider, colorScheme, textTheme)
                  else
                    _buildNewVersesBottomBar(context, provider, colorScheme, textTheme),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildActiveVoiceRecitationStrip(
    BuildContext context,
    RecitationTrackerProvider tracker,
  ) {
    final colors = context.appColors;
    final isThai =
        Provider.of<SettingsProvider>(context, listen: false).languageCode ==
            'th';
    final expectedAyah = tracker.currentExpectedAyah;
    final statusLabel = tracker.showAutoClearNotice
        ? (isThai
            ? 'เริ่มอ่านอายะฮฺที่ $expectedAyah ใหม่ได้เลย'
            : 'Ready · Ayah $expectedAyah')
        : (isThai
            ? 'กำลังฟัง อายะฮฺที่ $expectedAyah'
            : 'Listening · Ayah $expectedAyah');

    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: colors.primaryLight,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(
            color: colors.primaryLightBorder,
            width: 1.0,
          ),
        ),
        child: Row(
          children: [
            _BreathingDot(color: colors.primary, size: 7),
            const SizedBox(width: 6),
            _buildMicLevelBars(
              tracker.audioLevel,
              colors.primary,
              compact: true,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                statusLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textStrong,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message:
                  isThai ? 'ไปคำ/อายะฮฺปัจจุบัน' : 'Go to current word',
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: const ValueKey('hifz_portrait_go_to_current_button'),
                  onTap: _jumpToCurrentWord,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      border: Border.all(
                        color: colors.borderSoft,
                        width: 1.0,
                      ),
                    ),
                    child: Icon(
                      Icons.my_location_rounded,
                      size: 15,
                      color: colors.primary,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _handleHintCurrentVerse(tracker),
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: colors.mushafGoldBorder,
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.lightbulb_outline_rounded,
                        size: 14,
                        color: colors.mushafGold,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isThai ? 'ใบ้คำ' : 'Hint',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.mushafGold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _handleSkipCurrentVerse(tracker),
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.dangerSoft,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: colors.danger.withValues(alpha: 0.45),
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.visibility_outlined,
                        size: 14,
                        color: colors.danger,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isThai ? 'เฉลย/ถัดไป' : 'Reveal',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: colors.danger,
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
    );
  }

  Widget _buildLiveAudioPlayerBar(BuildContext context, MushafAudioProvider audio,
      ColorScheme colorScheme, TextTheme textTheme) {
    final volume = _effectiveHifzVolume(audio);
    final percentage = (volume * 100).round();
    final verseKey = audio.currentVerseKey ?? '';

    IconData volumeIcon;
    if (volume == 0.0) {
      volumeIcon = Icons.volume_off_rounded;
    } else if (volume < 0.5) {
      volumeIcon = Icons.volume_down_rounded;
    } else {
      volumeIcon = Icons.volume_up_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq_rounded, color: colorScheme.primary, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      verseKey.isNotEmpty
                          ? 'Reciting Verse $verseKey'
                          : 'Audio Recitation',
                      style: textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (audio.playlist.length > 1)
                      Text(
                        'Track ${audio.playlistIndex + 1} of ${audio.playlist.length}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: audio.isLoading
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.primary,
                        ),
                      )
                    : Icon(
                        audio.isPlaying
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_fill_rounded,
                        color: colorScheme.primary,
                        size: 24,
                      ),
                onPressed: () => audio.togglePlayPause(),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.stop_rounded, color: colorScheme.error, size: 22),
                onPressed: () => _stopHifzAudio(audio),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(volumeIcon, size: 16, color: colorScheme.onSurfaceVariant),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                  ),
                  child: Slider(
                    value: volume,
                    min: 0.0,
                    max: 1.0,
                    onChanged: (v) => _setHifzVolume(audio, v),
                    activeColor: colorScheme.primary,
                  ),
                ),
              ),
              Text(
                '$percentage%',
                style: textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBottomStatusPill({
    required IconData icon,
    required String label,
    required Color color,
    bool onFilled = false,
  }) {
    final foreground = onFilled ? Colors.white : color;
    final background = onFilled
        ? Colors.white.withValues(alpha: 0.16)
        : color.withValues(alpha: 0.10);
    final borderColor = onFilled
        ? Colors.white.withValues(alpha: 0.28)
        : color.withValues(alpha: 0.30);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 4),
          Text(
            label,
            style: GoogleFonts.notoSansThai(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTallyButton({
    required Color color,
    required String value,
    required String stateLabel,
    required IconData stateIcon,
    required String taskLabel,
    bool compact = false,
  }) {
    return Consumer<MushafAudioProvider>(
      builder: (context, audio, _) {
        final isThai =
            Provider.of<SettingsProvider>(context, listen: false)
                    .languageCode ==
                'th';
        return SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: (audio.isPlaying || _isTransitioningStep)
                ? null
                : () => _handleIncrementOrAdvance(),
            style: FilledButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              disabledBackgroundColor: color.withValues(alpha: 0.35),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius),
              ),
              padding: EdgeInsets.symmetric(
                vertical: compact ? 9 : 12,
                horizontal: compact ? 10 : 12,
              ),
              minimumSize: Size(0, compact ? 46 : 56),
              textStyle: const TextStyle(fontWeight: FontWeight.w700),
            ),
            child: Row(
              children: [
                _buildBottomStatusPill(
                  icon: stateIcon,
                  label: stateLabel,
                  color: color,
                  onFilled: true,
                ),
                SizedBox(width: compact ? 6 : 8),
                Expanded(
                  child: Text(
                    taskLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      fontSize: compact ? 10.5 : 11.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                ),
                SizedBox(width: compact ? 6 : 8),
                Flexible(
                  flex: 0,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${isThai ? 'นับ' : 'Tally'}  $value',
                          style: GoogleFonts.notoSansThai(
                            fontSize: compact ? 13 : 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.1,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.add_rounded, size: compact ? 17 : 20),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSessionTallyBar({
    required BuildContext context,
    required HifzSessionProvider provider,
    required ColorScheme colorScheme,
    required Color accentColor,
    required String stateLabel,
    required IconData stateIcon,
    required String taskLabel,
    required String value,
  }) {
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final compact = isLandscape || provider.isVoiceTrackingEligible;
    return Padding(
      padding: EdgeInsets.only(bottom: isLandscape ? 6 : 10),
      child: Row(
        children: [
          Expanded(
            child: _buildTallyButton(
              color: accentColor,
              value: value,
              stateLabel: stateLabel,
              stateIcon: stateIcon,
              taskLabel: taskLabel,
              compact: compact,
            ),
          ),
          if (provider.isVoiceTrackingEligible) ...[
            const SizedBox(width: 6),
            Consumer<RecitationTrackerProvider>(
              builder: (context, tracker, _) =>
                  _buildMicDroplet(context, tracker, colorScheme),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLightReviewVisibilityToolbar(
    BuildContext context,
    HifzSessionProvider provider,
    RecitationTrackerProvider tracker,
    ColorScheme colorScheme,
    bool isThai,
  ) {
    final colors = context.appColors;
    final showPeek = provider.wordMaskMode != WordMaskMode.visible;
    final showReset = tracker.hasAnyWordHighlights ||
        _voiceRevealedVerses.isNotEmpty ||
        _voiceRevealedVerseKeys.isNotEmpty ||
        _voiceSkippedVerseKeys.isNotEmpty ||
        _weakOrAssistedVerses.isNotEmpty ||
        _weakOrAssistedVerseKeys.isNotEmpty;

    Widget maskPill(WordMaskMode mode, String label) {
      final active = provider.wordMaskMode == mode;
      return InkWell(
        onTap: () => provider.setWordMaskMode(mode),
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active ? colorScheme.primary : colors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(
              color: active ? colorScheme.primary : colors.borderSoft,
            ),
          ),
          child: Text(
            label,
            style: GoogleFonts.notoSansThai(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: active ? colorScheme.onPrimary : colors.foreground,
            ),
          ),
        ),
      );
    }

    Widget actionChip({
      required IconData icon,
      required String label,
      required bool active,
      required VoidCallback onTap,
      Color? activeColor,
    }) {
      final resolvedActive = activeColor ?? colorScheme.primary;
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? resolvedActive.withValues(alpha: 0.14)
                : colors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(
              color: active ? resolvedActive : colors.borderSoft,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: active ? resolvedActive : colors.textMuted,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: GoogleFonts.notoSansThai(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: active ? resolvedActive : colors.foreground,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            maskPill(WordMaskMode.visible, isThai ? 'เปิดอ่าน' : 'Visible'),
            const SizedBox(width: 6),
            maskPill(WordMaskMode.partial, isThai ? 'บางคำ' : 'Partial'),
            const SizedBox(width: 6),
            maskPill(WordMaskMode.hidden, isThai ? 'ซ่อนหมด' : 'Hidden'),
            if (showPeek) ...[
              const SizedBox(width: 8),
              actionChip(
                icon: provider.isPeekActive
                    ? Icons.visibility_rounded
                    : Icons.remove_red_eye_outlined,
                label: isThai ? 'แอบดู' : 'Peek',
                active: provider.isPeekActive,
                activeColor: colorScheme.secondary,
                onTap: () => provider.toggleVisibilityOverride(),
              ),
            ],
            if (showReset) ...[
              const SizedBox(width: 6),
              actionChip(
                icon: Icons.cleaning_services_outlined,
                label: isThai ? 'ล้างสี' : 'Reset',
                active: false,
                onTap: () {
                  tracker.clearWordHighlights();
                  setState(() {
                    _voiceRevealedVerses.clear();
                    _voiceRevealedVerseKeys.clear();
                    _voiceSkippedVerseKeys.clear();
                    _weakOrAssistedVerses.clear();
                    _weakOrAssistedVerseKeys.clear();
                    _hintedVerse = null;
                    _hintedVerseKey = null;
                    _lastSkippedVerse = null;
                  });
                  final bounds = _resolveActiveTrackingBounds(provider);
                  if (tracker.isListening && bounds != null) {
                    tracker.updateActiveRange(
                      surah: bounds.surahNumber,
                      startAyah: bounds.startAyah,
                      endAyah: bounds.endAyah,
                      initialExpectedAyah: bounds.startAyah,
                    );
                  }
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReviewBottomBar(BuildContext context,
      HifzSessionProvider provider, ColorScheme colorScheme, TextTheme textTheme) {
    if (provider.isReviewSessionCompleted) {
      return _buildCompletedBottomBar(
          context, provider, colorScheme, textTheme, true);
    }

    final isThai =
        Provider.of<SettingsProvider>(context, listen: false).languageCode ==
            'th';
    final tally = provider.reviewTally;
    final target = provider.reviewTargetTally;

    if (provider.isLightReview) {
      final Color maskColor;
      final String maskLabel;
      final IconData maskIcon;
      switch (provider.wordMaskMode) {
        case WordMaskMode.visible:
          maskColor = colorScheme.primary;
          maskLabel = isThai ? 'เปิดอ่านทั้งหมด' : 'Visible';
          maskIcon = Icons.visibility_rounded;
          break;
        case WordMaskMode.partial:
          maskColor = colorScheme.secondary;
          maskLabel = isThai ? 'ซ่อนบางคำ' : 'Partial';
          maskIcon = Icons.contrast_rounded;
          break;
        case WordMaskMode.hidden:
          maskColor = colorScheme.error;
          maskLabel = isThai ? 'ซ่อนทั้งหมด' : 'Hidden';
          maskIcon = Icons.visibility_off_rounded;
          break;
      }
      final lightLabel = provider.reviewSteps.length > 1
          ? (isThai
              ? 'ทบทวน Light (1 รอบ) · ${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}'
              : 'Light Review (1x) · ${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}')
          : (isThai ? 'ทบทวน Light (1 รอบ)' : 'Light Review (1x)');

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Consumer<RecitationTrackerProvider>(
            builder: (context, tracker, _) =>
                _buildLightReviewVisibilityToolbar(
              context,
              provider,
              tracker,
              colorScheme,
              isThai,
            ),
          ),
          _buildSessionTallyBar(
            context: context,
            provider: provider,
            colorScheme: colorScheme,
            accentColor: maskColor,
            stateLabel: maskLabel,
            stateIcon: maskIcon,
            taskLabel: lightLabel,
            value: '$tally/$target',
          ),
        ],
      );
    }

    final phase = provider.reviewPhase;
    final phaseHidden = phase == ReviewPhase.hidden;
    final phaseColor =
        phaseHidden ? colorScheme.error : colorScheme.primary;
    final stepLabel = isThai
        ? 'ขั้น ${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}'
        : 'Step ${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}';

    return _buildSessionTallyBar(
      context: context,
      provider: provider,
      colorScheme: colorScheme,
      accentColor: phaseColor,
      stateLabel: phaseHidden
          ? (isThai ? 'ซ่อน' : 'Hidden')
          : (isThai ? 'แสดง' : 'Visible'),
      stateIcon: phaseHidden
          ? Icons.visibility_off_rounded
          : Icons.visibility_rounded,
      taskLabel: stepLabel,
      value: '$tally/$target',
    );
  }

  Widget _buildNewVersesBottomBar(BuildContext context,
      HifzSessionProvider provider, ColorScheme colorScheme, TextTheme textTheme) {
    final currentTask = provider.currentTask;

    if (currentTask == null) {
      return _buildCompletedBottomBar(
          context, provider, colorScheme, textTheme, false);
    }

    final isThai =
        Provider.of<SettingsProvider>(context, listen: false).languageCode ==
            'th';
    final isHiddenTask = currentTask.mode == TextVisibilityMode.hidden;
    final taskColor = isHiddenTask ? colorScheme.error : colorScheme.primary;
    final progress = currentTask.currentProgress;
    final target = currentTask.targetRepetitions;
    final taskLabel = currentTask.isChunk
        ? (currentTask.type == TaskType.singleVerse
            ? 'V${currentTask.verseNumbers.first} · ${currentTask.chunkIndex}/${currentTask.totalChunks}'
            : 'V${currentTask.verseNumbers.first} · 1–${currentTask.chunkIndex}/${currentTask.totalChunks}')
        : (currentTask.type == TaskType.singleVerse
            ? 'V${currentTask.verseNumbers.join(' · ')}'
            : 'V${currentTask.verseNumbers.first}–${currentTask.verseNumbers.last}');
    return _buildSessionTallyBar(
      context: context,
      provider: provider,
      colorScheme: colorScheme,
      accentColor: taskColor,
      stateLabel: isHiddenTask
          ? (isThai ? 'ซ่อน' : 'Hidden')
          : (isThai ? 'แสดง' : 'Visible'),
      stateIcon: isHiddenTask
          ? Icons.visibility_off_rounded
          : Icons.visibility_rounded,
      taskLabel: taskLabel,
      value: '$progress/$target',
    );
  }

  // ---------------------------------------------------------------------------
  // Mic droplet direct 1-tap toggle
  // ---------------------------------------------------------------------------
  Widget _buildMicDroplet(
    BuildContext context,
    RecitationTrackerProvider tracker,
    ColorScheme colorScheme,
  ) {
    final isThai =
        Provider.of<SettingsProvider>(context, listen: false).languageCode ==
            'th';
    final isListening = tracker.isListening;
    final isInitializing = tracker.isInitializing || tracker.isStartingMic;
    final accent = isListening
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant;
    final level = tracker.audioLevel.clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Tooltip(
        message: isListening
            ? (isThai ? 'ไมโครโฟนเปิดอยู่ · แตะเพื่อหยุดฟัง' : 'Mic is on · Tap to pause')
            : (isThai ? 'ไมโครโฟนปิด · แตะเพื่อเริ่มฟัง' : 'Mic is off · Tap to listen'),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _toggleVoiceRecitationMic(tracker),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(5),
            ),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: isListening
                    ? colorScheme.primary.withValues(alpha: 0.12)
                    : colorScheme.surfaceContainerHigh,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(5),
                ),
                border: Border.all(
                  color: isListening
                      ? colorScheme.primary.withValues(alpha: 0.55)
                      : colorScheme.outlineVariant.withValues(alpha: 0.6),
                  width: isListening ? 1.4 : 1.0,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (isInitializing)
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.primary,
                      ),
                    )
                  else
                    AnimatedScale(
                      scale: isListening ? 1.0 + (level * 0.18) : 1.0,
                      duration: const Duration(milliseconds: 90),
                      child: Icon(
                        isListening
                            ? Icons.mic_rounded
                            : Icons.mic_off_rounded,
                        size: 20,
                        color: accent,
                      ),
                    ),
                  if (isListening)
                    Positioned(
                      right: 7,
                      bottom: 7,
                      child: _BreathingDot(
                        color: colorScheme.primary,
                        size: 6.5,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMicLevelBars(
    double level,
    Color color, {
    bool compact = false,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(5, (index) {
        final threshold = 0.06 + (index * 0.16);
        final active = level >= threshold;
        final height = compact ? 8.0 + (index * 2.5) : 10.0 + (index * 4.0);
        return Container(
          width: compact ? 3 : 4,
          height: height,
          margin: const EdgeInsets.only(right: 3),
          decoration: BoxDecoration(
            color: active ? color : color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(2),
          ),
        );
      }),
    );
  }

  // ---------------------------------------------------------------------------
  // Increment / advance logic
  // ---------------------------------------------------------------------------
  void _handleIncrementOrAdvance({bool clearVoiceImmediately = true}) {
    if (_isTransitioningStep) return;

    final isNewVerses = _hifzProvider.sessionType == HifzSessionType.newVerses;
    final int currentCount = isNewVerses
        ? (_hifzProvider.currentTask?.currentProgress ?? 0)
        : _hifzProvider.reviewTally;
    final int targetCount = isNewVerses
        ? (_hifzProvider.currentTask?.targetRepetitions ?? 1)
        : _hifzProvider.reviewTargetTally;

    // Check if audio is playing, which should block tallying
    final audio = Provider.of<MushafAudioProvider>(context, listen: false);
    if (audio.isPlaying) return;

    // Already completed – advance to next step
    if (currentCount >= targetCount) {
      _triggerStepCompletionAndHold();
      return;
    }

    _hifzProvider.incrementProgress();
    HapticFeedback.lightImpact();

    // When advancing round via tally click, immediately clear revealed verses so the new round hides the range again
    if (clearVoiceImmediately) {
      final bounds = _resolveActiveTrackingBounds(_hifzProvider);
      final int startAyah = bounds?.startAyah ?? 1;
      final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
      if (_hifzProvider.isLightReview) {
        setState(() {
          _isCompletingRevealedRound = false;
        });
      } else {
        tracker.clearWordHighlights();
        setState(() {
          _voiceRevealedVerses.clear();
          _voiceRevealedVerseKeys.clear();
          _voiceSkippedVerseKeys.clear();
          _lastSkippedVerse = null;
          _hintedVerse = null;
          _hintedVerseKey = null;
          _isCompletingRevealedRound = false;
        });
        if (tracker.isListening) {
          tracker.setExpectedAyah(startAyah);
        }
        // Use the resolved bounds' surah number rather than currentSurahNumber.
        // In byPage review, steps carry no surahNumber, so currentSurahNumber
        // falls back to 1 and the mushaf would jump to page 1 on every tally.
        _handleRoundRestartOrStepChange(
          bounds?.surahNumber ?? _hifzProvider.currentSurahNumber,
          startAyah,
        );
      }
    }

    final int newCount = isNewVerses
        ? (_hifzProvider.currentTask?.currentProgress ?? 0)
        : _hifzProvider.reviewTally;

    // When reaching the target, show banner then advance
    if (newCount >= targetCount) {
      _triggerStepCompletionAndHold();
    }
  }

  void _triggerStepCompletionAndHold() {
    final isLightReview = _hifzProvider.isLightReview;
    final completedStep = _hifzProvider.currentReviewStep;
    final isAdvancingReviewStep = _hifzProvider.sessionType == HifzSessionType.review &&
        (isLightReview || _hifzProvider.reviewPhase == ReviewPhase.hidden);
    final nextStepIndex = _hifzProvider.reviewStepIndex + 1;
    final hasNextStep = isAdvancingReviewStep &&
        nextStepIndex < _hifzProvider.reviewSteps.length;
    final String bannerMessage;
    if (hasNextStep) {
      final nextStep = _hifzProvider.reviewSteps[nextStepIndex];
      final isThai =
          Provider.of<SettingsProvider>(context, listen: false).languageCode ==
              'th';
      if (_hifzProvider.reviewGranularity == ReviewGranularity.byPage) {
        bannerMessage = isThai
            ? 'หน้าถัดไป: ${nextStep.label} ✓'
            : 'Next: ${nextStep.label} ✓';
      } else {
        final nextSurah = nextStep.surahNumber ?? nextStep.primaryIndex;
        final nextName = surahDisplayName(nextSurah.toString(), isThai: isThai);
        bannerMessage = isThai
            ? 'ต่อไป: ซูเราะฮฺ $nextSurah · $nextName ✓'
            : 'Next: Surah $nextSurah · $nextName ✓';
      }
    } else {
      bannerMessage = 'Step Complete! ✓';
    }

    setState(() {
      _isTransitioningStep = true;
      _transitionBannerMessage = bannerMessage;
    });

    Future.delayed(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      final wasLightReview = _hifzProvider.isLightReview;
      final stepBeforeAdvance =
          completedStep ?? _hifzProvider.currentReviewStep;
      _hifzProvider.advanceStepOrPhase();
      final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);

      if (wasLightReview) {
        if (stepBeforeAdvance != null) {
          _markStepVersesRevealed(
            stepBeforeAdvance,
            _hifzProvider.reviewGranularity,
          );
        }
        _voiceRevealedVerses.clear();
        _weakOrAssistedVerses.clear();
        _lastSkippedVerse = null;
        _hintedVerse = null;
        _hintedVerseKey = null;

        if (_hifzProvider.isReviewSessionCompleted) {
          if (tracker.isListening) {
            tracker.stopTracking();
            _updateWakelockState();
          }
        } else if (tracker.isListening) {
          final nextBounds = _resolveActiveTrackingBounds(_hifzProvider);
          if (nextBounds != null) {
            tracker.updateActiveRange(
              surah: nextBounds.surahNumber,
              startAyah: nextBounds.startAyah,
              endAyah: nextBounds.endAyah,
              initialExpectedAyah: nextBounds.startAyah,
            );
          }
        }
      } else {
        _voiceRevealedVerses.clear();
        _voiceRevealedVerseKeys.clear();
        _voiceSkippedVerseKeys.clear();
        _weakOrAssistedVerses.clear();
        _weakOrAssistedVerseKeys.clear();
        _lastSkippedVerse = null;
        _hintedVerse = null;
        _hintedVerseKey = null;
        if (!_hifzProvider.isReviewSessionCompleted) {
          tracker.clearWordHighlights();
        }
        // Never auto-toggle mic for a new step or range: always stop tracking on step completion
        if (tracker.isListening) {
          tracker.stopTracking();
          _updateWakelockState();
        }
      }

      setState(() {
        _isTransitioningStep = false;
        _isCompletingRevealedRound = false;
        _transitionBannerMessage = '';
      });
      _syncToCurrentTaskOrStepStart();
    });
  }

  void _handleUndo() {
    if (_isTransitioningStep) return;
    final audio = Provider.of<MushafAudioProvider>(context, listen: false);
    if (audio.isPlaying) return;
    final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
    final isLightReview = _hifzProvider.isLightReview;
    final previousStep = _hifzProvider.currentReviewStep;

    _hifzProvider.undoLastIncrement();
    _voiceRevealedVerses.clear();
    _weakOrAssistedVerses.clear();
    _lastSkippedVerse = null;
    _hintedVerse = null;
    _hintedVerseKey = null;

    if (isLightReview) {
      final targetStep = _hifzProvider.currentReviewStep;
      if (previousStep != null) {
        _clearVoiceStateForStep(
          previousStep,
          _hifzProvider.reviewGranularity,
          tracker,
        );
      }
      if (targetStep != null && targetStep != previousStep) {
        _clearVoiceStateForStep(
          targetStep,
          _hifzProvider.reviewGranularity,
          tracker,
        );
      }
    } else {
      _voiceRevealedVerseKeys.clear();
      _voiceSkippedVerseKeys.clear();
      _weakOrAssistedVerseKeys.clear();
      tracker.clearWordHighlights();
    }

    if (tracker.isListening) {
      tracker.stopTracking();
      _updateWakelockState();
    }
    _syncToCurrentTaskOrStepStart();
    setState(() {});
  }

  Future<void> _showResetDialog(BuildContext context) async {
    final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final isThai = settings.languageCode == 'th';
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: colorScheme.surface,
          title: Text(
            isThai ? 'รีเซ็ตการนับ?' : 'Reset count?',
            style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          content: Text(
            isThai
                ? 'คุณต้องการรีเซ็ตเฉพาะอายะฮฺปัจจุบัน หรือรีเซ็ตทั้งลำดับ?'
                : 'Do you want to reset just the current verse, or the entire sequence?',
            style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: Text(isThai ? 'ยกเลิก' : 'Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'current'),
              child: Text(isThai ? 'รีเซ็ตอายะฮฺนี้' : 'Reset current verse'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'all'),
              style: FilledButton.styleFrom(backgroundColor: colorScheme.error),
              child: Text(isThai ? 'รีเซ็ตทั้งลำดับ' : 'Reset whole sequence'),
            ),
          ],
        );
      },
    );

    if (choice == null || !mounted) return;
    _voiceRevealedVerses.clear();
    _voiceRevealedVerseKeys.clear();
    _voiceSkippedVerseKeys.clear();
    _weakOrAssistedVerses.clear();
    _weakOrAssistedVerseKeys.clear();
    _lastSkippedVerse = null;
    _hintedVerse = null;
    _hintedVerseKey = null;
    tracker.clearWordHighlights();
    if (choice == 'current') {
      _hifzProvider.resetCurrentTask();
      if (!_hifzProvider.isVoiceTrackingEligible) {
        if (tracker.isListening) {
          tracker.stopTracking();
          _updateWakelockState();
        }
      }
      _syncToCurrentTaskOrStepStart();
      setState(() {});
    } else if (choice == 'all') {
      _hifzProvider.resetSession();
      if (tracker.isListening) {
        tracker.stopTracking();
        _updateWakelockState();
      }
      _syncToCurrentTaskOrStepStart();
      setState(() {});
    }
  }

  void _startImmediateReviewOfCompletedRange(HifzSessionProvider provider) {
    final surah = provider.surahNumber;
    final start = _selectedStartVerse;
    final end = _selectedEndVerse;
    final targetPage = getMedinaMushafPageNumber(
      surah,
      start,
      mushafId: _mushafId,
    );

    provider.initReviewRoutine(
      ReviewGranularity.byVerses,
      ReviewTargetParams.byVerses(
        surahNumber: surah,
        startVerse: start,
        endVerse: end,
        mushafId: _mushafId,
      ),
    );

    Provider.of<RecitationTrackerProvider>(context, listen: false)
        .clearWordHighlights();
    final targetIndex = (targetPage - 1).clamp(0, _totalPages - 1);
    setState(() {
      _selectedPage = targetPage;
      _currentPage = targetPage;
      _voiceRevealedVerses.clear();
      _voiceRevealedVerseKeys.clear();
      _voiceSkippedVerseKeys.clear();
      _weakOrAssistedVerses.clear();
      _weakOrAssistedVerseKeys.clear();
      _lastSkippedVerse = null;
      _hintedVerse = null;
      _hintedVerseKey = null;
      if (!_reviewPageController.hasClients) {
        _reviewPageController.dispose();
        _reviewPageController = PageController(
          initialPage: targetIndex,
          keepPage: false,
        );
      }
    });

    // The review pager replaces the New Verses pager in the same widget slot.
    // Wait until it is mounted, then reset it to the review range's base page.
    // Without this, the new pager can inherit the old scroll position and
    // resolve to clamped page 1 instead of the requested range.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_isMushafView) {
        if (_reviewPageController.hasClients) {
          _reviewPageController.jumpToPage(targetIndex);
        }
      } else {
        _scrollToVerse(surah, start, animate: false);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Completed Bottom Bar
  // ---------------------------------------------------------------------------
  Widget _buildCompletedBottomBar(
    BuildContext context,
    HifzSessionProvider provider,
    ColorScheme colorScheme,
    TextTheme textTheme,
    bool isReview,
  ) {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final isThai = settings.languageCode == 'th';

    final title = isReview
        ? (isThai ? 'ทบทวนเสร็จสมบูรณ์! 🎉' : 'Review Complete! 🎉')
        : (isThai ? 'ท่องจำเสร็จสมบูรณ์! 🎉' : 'Memorization Complete! 🎉');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Completion status pill / badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colorScheme.primary.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  color: colorScheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.assessment_outlined, size: 20),
                  tooltip: isThai ? 'รายงานสถิติ' : 'View Report',
                  color: colorScheme.primary,
                  onPressed: () => _showRepetitionReportModal(context, provider),
                ),
              ],
            ),
          ),

          // ── Prominent Review Reminder for New Verses Completion ──────────────
          if (!isReview) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colorScheme.tertiaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colorScheme.tertiary.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: colorScheme.tertiary,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.psychology_rounded,
                          size: 16,
                          color: colorScheme.onTertiary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isThai ? 'อย่าลืมทบทวนเพื่อล็อกความจำ!' : 'Lock it in with Review Mode!',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isThai
                        ? 'อายะฮฺใหม่จะเลือนหายไปอย่างรวดเร็วหากไม่ทบทวนทันที ทบทวนช่วงนี้แบบ 2x/2x เพื่อบันทึกลงความจำระยะยาว'
                        : 'New verses fade fast without immediate review. Review this range now with the 2x/2x cycle to solidify it.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onTertiaryContainer.withValues(alpha: 0.85),
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () => _startImmediateReviewOfCompletedRange(provider),
                    icon: const Icon(Icons.replay_rounded, size: 18),
                    label: Text(
                      isThai
                          ? 'เริ่มทบทวนช่วงนี้ทันที (ซูเราะฮฺ ${provider.surahNumber}:$_selectedStartVerse-$_selectedEndVerse)'
                          : 'Review This Range Now (${provider.surahNumber}:$_selectedStartVerse-$_selectedEndVerse)',
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.tertiary,
                      foregroundColor: colorScheme.onTertiary,
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),
          // Action Buttons: Exit | Repeat | New Range
          Row(
            children: [
              // Exit button
              Expanded(
                flex: 3,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text(isThai ? 'ออก' : 'Exit'),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Repeat button
              Expanded(
                flex: 3,
                child: FilledButton.tonalIcon(
                  onPressed: () => provider.resetSession(),
                  icon: const Icon(Icons.replay_rounded, size: 18),
                  label: Text(isThai ? 'ทำซ้ำ' : 'Repeat'),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // New Range button
              Expanded(
                flex: 4,
                child: FilledButton.icon(
                  onPressed: () {
                    if (isReview) {
                      _openReviewSetup(context);
                    } else {
                      _openNewVersesSetup(context);
                    }
                  },
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: Text(isThai ? 'เลือกช่วงใหม่' : 'New Range'),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mushaf view (new verses)
  // ---------------------------------------------------------------------------
  Widget _buildMushafView(BuildContext context, HifzSessionProvider provider,
      HifzTask? currentTask, ColorScheme colorScheme, int pageNumber, {Key? key}) {
    final tracker = context.watch<RecitationTrackerProvider>();
    return ClipRRect(
      key: key,
      borderRadius: BorderRadius.circular(8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final Set<String> highlightedKeys = currentTask != null
              ? currentTask.verseNumbers
                  .map((v) => '${provider.surahNumber}:$v')
                  .toSet()
              : {};
          final isLandscape =
              MediaQuery.orientationOf(context) == Orientation.landscape ||
                  constraints.maxWidth > constraints.maxHeight;
          final double paddedWidth = _resolveMushafPageWidth(
            constraints,
            isLandscape: isLandscape,
            clampPortraitTablet: true,
          );
          final double? pageHeight =
              isLandscape ? null : constraints.maxHeight;
          final actualMushafId = _mushafId;
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final v4Tajweed =
              _maybeMushafProvider(listen: true)?.v4TajweedEnabled ?? false;
          final page = Center(
                child: SizedBox(
                  width: paddedWidth,
                  height: pageHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16.0),
                    child: InteractiveViewer(
                      minScale: 1.0,
                    maxScale: 3.5,
                    child: FutureBuilder<MushafPage>(
                      future: _getMushafPageFuture(
                        actualMushafId,
                        pageNumber,
                        isDark: isDark,
                        v4Tajweed: v4Tajweed,
                      ),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData ||
                            snapshot.data!.pageNumber != pageNumber) {
                          return const MushafPageSkeleton();
                        }
                        final mushafPage = snapshot.data!;
                        _registerMushafPageLines(
                          pageNumber: mushafPage.pageNumber,
                          lines: mushafPage.lines,
                        );
                        final layout = MushafLayoutProfile.forMushaf(actualMushafId);
                        final fontFamily = widget.foundationRepository.getFontFamily(
                          actualMushafId,
                          pageNumber,
                          isDark: isDark,
                          v4Tajweed: v4Tajweed,
                        );
                        final bottomFrameSurah = inferBottomSurahFrameForPage(
                          mushafPage,
                          actualMushafId,
                        );

                        final surahStartsByLine = <int, List<String>>{};
                        for (final v in mushafPage.verses) {
                          if (v.verseId != '1' || v.words.isEmpty) continue;
                          surahStartsByLine
                              .putIfAbsent(v.words.first.lineNumber, () => [])
                              .add(v.surahId);
                        }
                        final verseEndWords = <MushafWord>{};
                        for (final v in mushafPage.verses) {
                          if (v.words.isNotEmpty) verseEndWords.add(v.words.last);
                        }

                        final Map<String, int> displayWordCountsByVerse = {};
                        for (final l in mushafPage.lines) {
                          for (final w in l) {
                            if (!verseEndWords.contains(w)) {
                              final prev = displayWordCountsByVerse[w.verseKey] ?? 0;
                              if (w.position > prev) {
                                displayWordCountsByVerse[w.verseKey] = w.position;
                              }
                            }
                          }
                        }

                        WordVisualState? resolveNewVersesWordState(
                          String verseKey,
                          int wordPosition,
                        ) {
                          if (currentTask == null ||
                              currentTask.isChunk ||
                              !provider.isVoiceTrackingEligible ||
                              !highlightedKeys.contains(verseKey)) {
                            return null;
                          }
                          final parts = verseKey.split(':');
                          if (parts.length != 2) return null;
                          final surahId = int.tryParse(parts[0]);
                          final ayahNum = int.tryParse(parts[1]);
                          if (surahId == null ||
                              ayahNum == null ||
                              surahId != provider.surahNumber) {
                            return null;
                          }

                          final matched =
                              tracker.getMatchedWordsForVerse(surahId, ayahNum);
                          final flagged =
                              tracker.getFlaggedWordsForVerse(surahId, ayahNum);
                          final hinted =
                              tracker.getHintedWordsForVerse(surahId, ayahNum);
                          final hasWordHighlights =
                              (matched?.isNotEmpty ?? false) ||
                                  (flagged?.isNotEmpty ?? false) ||
                                  (hinted?.isNotEmpty ?? false);

                          if (!provider.isTargetHidden && !hasWordHighlights) {
                            return null;
                          }

                          final isRevealed =
                              _voiceRevealedVerses.contains(ayahNum) ||
                                  _voiceRevealedVerseKeys.contains(verseKey);

                          return computeLightReviewWordVisualState(
                            surahId: surahId,
                            ayahNum: ayahNum,
                            wordIndex0: (wordPosition - 1).clamp(0, 999),
                            displayWordCount:
                                displayWordCountsByVerse[verseKey] ?? 1,
                            tilawaTotalWords: tracker
                                .getTilawaTotalWordsForVerse(surahId, ayahNum),
                            wordMaskMode: provider.isTargetHidden
                                ? WordMaskMode.hidden
                                : WordMaskMode.visible,
                            isPeekActive: provider.isPeekActive,
                            isVerseRevealed: isRevealed,
                            matchedIndices0: matched,
                            flaggedWordIndices0: flagged,
                            hintedIndices0: hinted,
                          );
                        }

                        final Set<String> newVersesWeakKeys = {
                          for (final v in _weakOrAssistedVerses)
                            if ((tracker
                                        .getMatchedWordsForVerse(
                                            provider.surahNumber, v)
                                        ?.isEmpty ??
                                    true) &&
                                (tracker
                                        .getFlaggedWordsForVerse(
                                            provider.surahNumber, v)
                                        ?.isEmpty ??
                                    true))
                              '${provider.surahNumber}:$v',
                        };

                        return Padding(
                          padding: EdgeInsets.symmetric(horizontal: layout.horizontalPadding),
                          child: FittedBox(
                            fit: BoxFit.contain,
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                            width: layout.pageWidth,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (int lineIndex = 0;
                                    lineIndex < mushafPage.lines.length;
                                    lineIndex++) ...[
                                  for (final sid in surahStartsByLine[
                                              mushafPage.lines[lineIndex].first
                                                  .lineNumber] ??
                                          const <String>[])
                                    QcfSurahHeader(
                                      surahNumber: int.tryParse(sid) ?? 0,
                                      colors: AppTheme.colors(
                                          isDark: Theme.of(context).brightness ==
                                              Brightness.dark),
                                      showSurahFrame: shouldShowSurahFrameAboveLine(
                                        actualMushafId,
                                        sid,
                                        mushafPage.lines[lineIndex].first
                                            .lineNumber,
                                      ),
                                      showBismillahText: true,
                                      isIndoPak:
                                          isIndoPak15Layout(actualMushafId),
                                    ),
                                  MushafLine(
                                    key: _keyForMushafLine(
                                      isReview: false,
                                      pageNumber: mushafPage.pageNumber,
                                      lineIndex: lineIndex,
                                    ),
                                    line: mushafPage.lines[lineIndex],
                                    fontFamily: fontFamily,
                                    mushafId: actualMushafId,
                                    pageNumber: mushafPage.pageNumber,
                                    lineWidth: layout.lineWidth,
                                    lineHeight: layout.lineHeight,
                                    lineVerticalPadding:
                                        layout.lineVerticalPadding,
                                    wordPadding: layout.wordPadding,
                                    verseEndWords: verseEndWords,
                                    surahStartsByLine: surahStartsByLine,
                                    highlightedVerseKey: null,
                                    highlightedVerseKeys: highlightedKeys,
                                    weakVerseKeys: newVersesWeakKeys,
                                    hintedVerseKeys: _hintedVerse != null
                                        ? {'${provider.surahNumber}:$_hintedVerse'}
                                        : null,
                                    onVerseTap: (verseKey) {
                                      if (provider
                                              .isCurrentStepDefaultHidden &&
                                          highlightedKeys
                                              .contains(verseKey)) {
                                        provider.toggleVisibilityOverride();
                                      } else {
                                        _toggleChrome();
                                      }
                                    },
                                    onVerseLongPressStart: (_) {},
                                    onVerseLongPress: (_) {},
                                    isVerseHidden: (verseKey) {
                                      if (currentTask == null) return false;
                                      final parts = verseKey.split(':');
                                      if (parts.length == 2 &&
                                          parts[0] ==
                                              provider.surahNumber.toString()) {
                                        final vNum = int.tryParse(parts[1]);
                                        if (vNum != null) {
                                          return _isVerseHidden(vNum, currentTask);
                                        }
                                      }
                                      return false;
                                    },
                                    isWordHidden: (verseKey, wordPosition) {
                                      if (currentTask == null) return false;
                                      final wordState =
                                          resolveNewVersesWordState(
                                              verseKey, wordPosition);
                                      if (wordState != null) {
                                        return wordState.isMasked;
                                      }
                                      if (_hintedVerse != null &&
                                          verseKey == '${provider.surahNumber}:$_hintedVerse') {
                                        return wordPosition != 1;
                                      }
                                      final parts = verseKey.split(':');
                                      if (parts.length == 2 &&
                                          parts[0] ==
                                              provider.surahNumber.toString()) {
                                        final vNum = int.tryParse(parts[1]);
                                        if (vNum != null) {
                                          return _isWordHidden(vNum, wordPosition, currentTask);
                                        }
                                      }
                                      return false;
                                    },
                                    isWordMistake: (verseKey, wordPosition) =>
                                        resolveNewVersesWordState(
                                                verseKey, wordPosition)
                                            ?.highlight ==
                                        WordVisualHighlight.mistake,
                                    isWordHinted: (verseKey, wordPosition) =>
                                        resolveNewVersesWordState(
                                                verseKey, wordPosition)
                                            ?.highlight ==
                                        WordVisualHighlight.hint,
                                    isWordHighlighted: (verseKey, wordPosition) {
                                      if (currentTask == null) return false;
                                      final wordState =
                                          resolveNewVersesWordState(
                                              verseKey, wordPosition);
                                      if (wordState != null) {
                                        return wordState.highlight ==
                                            WordVisualHighlight.correct;
                                      }
                                      return false;
                                    },
                                    isWordActiveTarget: (verseKey, wordPosition) {
                                      if (currentTask == null) return false;
                                      final parts = verseKey.split(':');
                                      if (parts.length != 2 ||
                                          parts[0] !=
                                              provider.surahNumber.toString()) {
                                        return false;
                                      }
                                      final vNum = int.tryParse(parts[1]);
                                      if (vNum == null ||
                                          !_isWordHighlighted(
                                              vNum, wordPosition, currentTask)) {
                                        return false;
                                      }
                                      final wordState =
                                          resolveNewVersesWordState(
                                              verseKey, wordPosition);
                                      if (wordState != null) {
                                        return !wordState.isMasked &&
                                            wordState.highlight ==
                                                WordVisualHighlight.none;
                                      }
                                      return true;
                                    },
                                    isWordDimmed: (verseKey, wordPosition) {
                                      if (currentTask == null) return false;
                                      final parts = verseKey.split(':');
                                      if (parts.length == 2 &&
                                          parts[0] ==
                                              provider.surahNumber.toString()) {
                                        final vNum = int.tryParse(parts[1]);
                                        if (vNum != null) {
                                          return _isWordDimmed(vNum, wordPosition, currentTask);
                                        }
                                      }
                                      return false;
                                    },
                                    isPeekActive: provider.isPeekActive,
                                  ),
                                ],
                                if (bottomFrameSurah != null)
                                  QcfSurahHeader(
                                    surahNumber: bottomFrameSurah,
                                    colors: AppTheme.colors(
                                        isDark: Theme.of(context).brightness ==
                                            Brightness.dark),
                                    showSurahFrame: true,
                                    showBismillahText: false,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        );
                      },
                    ),
                  ),
                ),
              ),
          );

          return Stack(
            children: [
              if (isLandscape)
                _wrapLandscapeMushafScrollView(
                  isReview: false,
                  pageNumber: pageNumber,
                  child: page,
                )
              else
                page,
            ],
          );
        },
      ),
    );
  }

  Widget _buildListView(BuildContext context, HifzSessionProvider provider,
      HifzTask? currentTask, ColorScheme colorScheme, TextTheme textTheme) {
    final tracker = context.watch<RecitationTrackerProvider>();
    final scriptMode = _resolveOneVerseScriptMode(listen: true);
    _ensureScriptAssetsLoaded(scriptMode);
    final arabicTextStyle = arabicReadingTextStyle(
      scriptMode,
      baseFontSize: 28,
      uthmaniHeight: 2.0,
    );
    final startDisplayVerse = _selectedRepeatStart < _selectedStartVerse
        ? _selectedRepeatStart
        : _selectedStartVerse;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    // Focused list view: while a single verse is being repeated (10x visible /
    // 5x hidden), only that verse is shown. During range/cumulative repeats,
    // show the whole selected range so the flow of ayat stays visible.
    final focusSingleVerse =
        currentTask != null && currentTask.type == TaskType.singleVerse;
    final List<int> displayVerses = focusSingleVerse
        ? (currentTask.verseNumbers.isEmpty
            ? <int>[startDisplayVerse]
            : currentTask.verseNumbers)
        : <int>[
            for (int v = startDisplayVerse; v <= _selectedEndVerse; v++) v
          ];

    return ListView.separated(
      controller: _listScrollController,
      padding: EdgeInsets.symmetric(
        horizontal: isLandscape
            ? MediaQuery.sizeOf(context).width * 0.1
            : 16,
        vertical: 16,
      ),
      itemCount: displayVerses.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final verseNum = displayVerses[index];
        final isTarget =
            currentTask != null && currentTask.verseNumbers.contains(verseNum);
        final isHidden = _isVerseHidden(verseNum, currentTask);
        final translation =
            _getVerseTranslationText(context, provider.surahNumber, verseNum);

        return KeyedSubtree(
          key: _keyForVerse(provider.surahNumber, verseNum),
          child: Consumer<MushafAudioProvider>(
          builder: (context, audio, _) {
            final isCurrentPlaying = audio.isPlaying &&
                audio.currentVerseKey == '${provider.surahNumber}:$verseNum';
            final isCurrentLoading = audio.isLoading &&
                audio.currentVerseKey == '${provider.surahNumber}:$verseNum';

            Widget playIcon;
            if (isCurrentLoading) {
              playIcon = SizedBox(
                width: 24,
                height: 24,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: isTarget ? colorScheme.primary : colorScheme.onSurfaceVariant,
                  ),
                ),
              );
            } else if (isCurrentPlaying) {
              playIcon = Icon(
                Icons.stop_circle_rounded,
                color: isTarget ? colorScheme.primary : colorScheme.onSurfaceVariant,
                size: 24,
              );
            } else {
              playIcon = Icon(
                Icons.volume_up_outlined,
                color: isTarget ? colorScheme.primary : null,
                size: 24,
              );
            }

            final verseKey = '${provider.surahNumber}:$verseNum';
            final notesProvider = context.watch<NotesProvider>();
            final readingProvider = context.watch<MushafReadingProvider>();
            final settings = context.watch<SettingsProvider>();
            context.watch<TranslationManagerProvider>();
            final favorited = notesProvider.getNoteObjectForVerse(
                  provider.surahNumber.toString(),
                  verseNum.toString(),
                ) !=
                null;
            final bookmarked = readingProvider.isVerseBookmarked(
              1,
              1,
              verseKey,
            );

            final showBismillah = verseNum == 1 &&
                provider.surahNumber != 1 &&
                provider.surahNumber != 9;

            final colors = context.appColors;
            final isThai = settings.languageCode == 'th';
            final matchedWords = tracker.getMatchedWordsForVerse(
                provider.surahNumber, verseNum);
            final flaggedWords = tracker.getFlaggedWordsForVerse(
                provider.surahNumber, verseNum);
            final hintedWords = tracker.getHintedWordsForVerse(
                provider.surahNumber, verseNum);
            final hasWordHighlights = (matchedWords?.isNotEmpty ?? false) ||
                (flaggedWords?.isNotEmpty ?? false) ||
                (hintedWords?.isNotEmpty ?? false);
            final isListeningCurrent = isTarget &&
                tracker.isListening &&
                tracker.currentExpectedAyah == verseNum;
            final isSkipped = _lastSkippedVerse == verseNum;
            final isWeak = _weakOrAssistedVerses.contains(verseNum);
            final isHinted = (hintedWords?.isNotEmpty ?? false) ||
                (isHidden && _hintedVerse == verseNum);
            final card = AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isWeak || isSkipped
                    ? colors.dangerSoft
                    : (isHinted
                        ? colors.mushafGoldSoft.withValues(alpha: 0.5)
                        : (isTarget
                            ? colors.primaryLight.withValues(alpha: isHidden ? 0.35 : 0.65)
                            : colors.surfaceMuted)),
                borderRadius: BorderRadius.circular(AppTheme.radius),
                border: Border.all(
                  color: isListeningCurrent || isCurrentPlaying
                      ? colors.primary
                      : (isWeak || isSkipped
                          ? colors.danger.withValues(alpha: 0.6)
                          : (isHinted
                              ? colors.mushafGold
                              : (isTarget
                                  ? colors.primaryLightBorder
                                  : colors.borderSoft))),
                  width: (isListeningCurrent ||
                          isCurrentPlaying ||
                          isWeak ||
                          isSkipped ||
                          isHinted)
                      ? 1.5
                      : 1.0,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            verseKey,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isWeak ? colors.danger : colors.primary,
                            ),
                          ),
                          if (isTarget && currentTask.isChunk) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: colors.primaryLight,
                                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                border: Border.all(color: colors.primaryLightBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.auto_stories_rounded, size: 12, color: colors.primary),
                                  const SizedBox(width: 3),
                                  Text(
                                    currentTask.type == TaskType.singleVerse
                                        ? 'Part ${currentTask.chunkIndex}/${currentTask.totalChunks}'
                                        : 'Link 1–${currentTask.chunkIndex}/${currentTask.totalChunks}',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 10,
                                    ),
                                  ),
                                  if (currentTask.waqfSign != null) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      currentTask.waqfSign!,
                                      style: const TextStyle(fontSize: 11, fontFamily: 'UthmanicHafs'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                          if (isWeak) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: colors.dangerSoft,
                                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                border: Border.all(color: colors.danger.withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.flag_outlined, size: 12, color: colors.danger),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Assisted',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colors.danger,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (isHinted) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: colors.mushafGoldSoft,
                                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                                border: Border.all(color: colors.mushafGoldBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lightbulb_outline_rounded, size: 12, color: colors.mushafGold),
                                  const SizedBox(width: 3),
                                  Text(
                                    isThai
                                        ? 'ใบ้คำ (${hintedWords?.length ?? 1})'
                                        : 'Hint (${hintedWords?.length ?? 1})',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colors.mushafGold,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      PopupMenuButton<String>(
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          size: 20,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        onSelected: (val) async {
                          if (val == 'play') {
                            if (isCurrentPlaying || isCurrentLoading) {
                              _stopHifzAudio(audio);
                            } else {
                              _startHifzAudioRange(
                                audio,
                                provider.surahNumber.toString(),
                                [verseNum],
                              );
                            }
                          } else if (val == 'bookmark') {
                            if (!bookmarked) {
                              final ok =
                                  await GuestBookmarkWarningDialog.checkAndPrompt(
                                    context,
                                  );
                              if (!ok) return;
                            }
                            await readingProvider.toggleVerseBookmark(
                              mushafId: 1,
                              pageNumber: 1,
                              verseKey: verseKey,
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    bookmarked
                                        ? 'Bookmark removed'
                                        : 'Verse bookmarked',
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          } else if (val == 'favorite') {
                            final surahStr = provider.surahNumber.toString();
                            final verseStr = verseNum.toString();
                            if (favorited) {
                              await notesProvider.deleteNote(surahStr, verseStr);
                            } else {
                              await notesProvider.saveNote(
                                surahId: surahStr,
                                verseId: verseStr,
                                noteText: '',
                              );
                            }
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    favorited
                                        ? 'Removed from favorites'
                                        : 'Saved to favorites',
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          } else if (val == 'wbw') {
                            WordByWordSheet.show(context, verseKey: verseKey);
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'play',
                            child: Row(
                              children: [
                                Icon(
                                  isCurrentPlaying
                                      ? Icons.pause_circle_filled_rounded
                                      : Icons.play_circle_fill_rounded,
                                  size: 20,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  isCurrentPlaying ? 'Pause verse' : 'Play verse',
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'wbw',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.spellcheck_rounded,
                                  size: 20,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                const Text('แปลคำต่อคำ (Word by Word)'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'bookmark',
                            child: Row(
                              children: [
                                Icon(
                                  bookmarked
                                      ? Icons.bookmark_rounded
                                      : Icons.bookmark_border_rounded,
                                  size: 20,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  bookmarked ? 'Remove bookmark' : 'Bookmark',
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'favorite',
                            child: Row(
                              children: [
                                Icon(
                                  favorited
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 20,
                                  color: favorited
                                      ? Colors.red
                                      : colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  favorited ? 'Remove favorite' : 'Favorite',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (!isHidden)
                        IconButton(
                          icon: playIcon,
                          onPressed: () {
                            if (isCurrentPlaying || isCurrentLoading) {
                              _stopHifzAudio(audio);
                            } else {
                              _startHifzAudioRange(
                                audio,
                                provider.surahNumber.toString(),
                                [verseNum],
                              );
                            }
                          },
                        ),
                      Expanded(
                        child: FutureBuilder<String>(
                          future: widget.quranRepository.fetchArabicVerse(
                              provider.surahNumber.toString(), verseNum.toString()),
                          builder: (context, snapshot) {
                            final arabicText = snapshot.data ?? '';
                            final cleanedText = formatArabicVerseForScript(
                              mode: scriptMode,
                              surahId: provider.surahNumber,
                              verseId: verseNum,
                              uthmaniArabic: arabicText,
                            );
                            final isLegacyHintedVerse =
                                isHidden && _hintedVerse == verseNum;
                            final useWordByWordMask = isTarget &&
                                !currentTask.isChunk &&
                                (isHidden || hasWordHighlights);
                            final isVerseRevealed =
                                _voiceRevealedVerses.contains(verseNum) ||
                                    _voiceRevealedVerseKeys.contains(verseKey);
                            if (!useWordByWordMask &&
                                !isLegacyHintedVerse &&
                                !(isTarget && currentTask.isChunk) &&
                                !isHidden &&
                                scriptMode == ArabicScriptMode.tajweed) {
                              return ArabicVerseText(
                                scriptMode: scriptMode,
                                surahId: provider.surahNumber,
                                verseId: verseNum,
                                uthmaniText: arabicText,
                                fontSize: 28,
                                uthmaniHeight: 2.0,
                                color: isTarget
                                    ? textTheme.bodyLarge?.color
                                    : textTheme.bodyLarge?.color
                                        ?.withValues(alpha: 0.6),
                                textAlign: TextAlign.right,
                                tajweedTextAlign: TextAlign.right,
                                tajweedMushafId: _mushafId == 21 ? 21 : 11,
                              );
                            }
                            final List<InlineSpan> spans;
                            if (useWordByWordMask) {
                              spans = _buildWordByWordMaskedSpans(
                                context: context,
                                cleanedText: cleanedText,
                                surahNum: provider.surahNumber,
                                verseNum: verseNum,
                                wordMaskMode: provider.isTargetHidden
                                    ? WordMaskMode.hidden
                                    : WordMaskMode.visible,
                                isPeekActive: provider.isPeekActive,
                                isVerseRevealed: isVerseRevealed,
                                tracker: tracker,
                                baseBodyStyle: textTheme.bodyLarge,
                                isLegacyFirstWordHint: isLegacyHintedVerse,
                              );
                            } else if (isLegacyHintedVerse) {
                              final firstSpaceIndex = cleanedText.indexOf(' ');
                              if (firstSpaceIndex != -1) {
                                spans = [
                                  TextSpan(
                                    text: cleanedText.substring(0, firstSpaceIndex),
                                    style: TextStyle(
                                      color: colors.mushafGold,
                                      backgroundColor: colors.mushafGoldSoft,
                                    ),
                                  ),
                                  TextSpan(
                                    text: cleanedText.substring(firstSpaceIndex),
                                    style: const TextStyle(
                                      color: Colors.transparent,
                                    ),
                                  ),
                                ];
                              } else {
                                spans = [
                                  TextSpan(
                                    text: cleanedText,
                                    style: TextStyle(
                                      color: colors.mushafGold,
                                      backgroundColor: colors.mushafGoldSoft,
                                    ),
                                  ),
                                ];
                              }
                            } else if (isTarget && currentTask.isChunk) {
                              // Use the same tokenizer as WaqfChunkerService so
                              // word positions match startWordPos/endWordPos.
                              final words = WaqfChunkerService.tokenizeVerseWords(arabicText);
                              final chunkSpans = <InlineSpan>[];
                              final startWord = currentTask.startWordPosition ?? 1;
                              final endWord = currentTask.endWordPosition ?? 999;
                              for (int w = 0; w < words.length; w++) {
                                final wordPos = w + 1;
                                final isWordHidden = _isWordHidden(verseNum, wordPos, currentTask);
                                final isChunkWord = wordPos >= startWord && wordPos <= endWord;
                                final wordText = w == words.length - 1 ? words[w] : '${words[w]} ';
                                chunkSpans.add(TextSpan(
                                  text: wordText,
                                  style: TextStyle(
                                    color: isWordHidden
                                        ? Colors.transparent
                                        : (isChunkWord
                                            ? textTheme.bodyLarge?.color
                                            : textTheme.bodyLarge?.color?.withValues(alpha: 0.4)),
                                    backgroundColor: (!isWordHidden && isChunkWord)
                                        ? colorScheme.primary.withValues(alpha: 0.12)
                                        : null,
                                    fontWeight: isChunkWord ? FontWeight.w600 : FontWeight.normal,
                                  ),
                                ));
                              }
                              // Append the verse number indicator (not part of chunk word positions)
                              final arabicVerseNum = toArabicDigits(verseNum.toString());
                              chunkSpans.add(TextSpan(
                                text: ' $arabicVerseNum',
                                style: TextStyle(
                                  color: textTheme.bodyLarge?.color?.withValues(alpha: 0.4),
                                ),
                              ));
                              spans = chunkSpans;
                            } else {
                              spans = [
                                TextSpan(
                                  text: cleanedText,
                                  style: TextStyle(
                                    color: isHidden
                                        ? Colors.transparent
                                        : (isTarget
                                            ? textTheme.bodyLarge?.color
                                            : textTheme.bodyLarge?.color
                                                ?.withValues(alpha: 0.6)),
                                  ),
                                ),
                              ];
                            }

                            return Directionality(
                              textDirection: TextDirection.rtl,
                              child: RichText(
                                textAlign: TextAlign.right,
                                softWrap: true,
                                text: TextSpan(
                                  style: arabicTextStyle,
                                  children: spans,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_showWbw) ...[
                    const SizedBox(height: 12),
                    WordByWordView(
                      verseKey: verseKey,
                      isHidden: isHidden,
                      isDarkMode: Theme.of(context).brightness == Brightness.dark,
                    ),
                  ],
                  if (settings.showTranslationText && translation.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Divider(
                      height: 1,
                      thickness: 0.8,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                    const SizedBox(height: 10),
                    RichText(
                      softWrap: true,
                      text: TextSpan(
                        children: HtmlParser.parseTranslationText(
                          context,
                          translation,
                          getTranslationTextStyle(
                            context,
                            fontSize: settings.translationFontSize,
                            height: 1.5,
                            color: isHidden
                                ? Colors.transparent
                                : colorScheme.onSurfaceVariant,
                            translationId: settings.primaryTranslationId,
                          ),
                          isHidden ? Colors.transparent : colorScheme.primary,
                          verseKey: verseKey,
                          translationId: settings.primaryTranslationId,
                          isInteractive: !isHidden,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );

            if (!showBismillah) return card;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 16),
                  child: Center(
                    child: SvgPicture.asset(
                      'assets/Bismillah_Calligraphy6.svg',
                      height: 48,
                      colorFilter: ColorFilter.mode(
                        colorScheme.onSurface,
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                ),
                card,
              ],
            );
          },
        ),
        );
      },
    );
  }
}



// =============================================================================
// Helper Widgets
// =============================================================================



class _ResumeRow extends StatelessWidget {
  final String label;
  final String value;
  final ColorScheme colorScheme;

  const _ResumeRow(this.label, this.value, this.colorScheme);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Text(
          '$label: ',
          style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
        ),
        Text(
          value,
          style: textTheme.bodySmall
              ?.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

class _BreathingDot extends StatefulWidget {
  final Color color;
  final double size;

  const _BreathingDot({
    required this.color,
    this.size = 6.0,
  });

  @override
  State<_BreathingDot> createState() => _BreathingDotState();
}

class _BreathingDotState extends State<_BreathingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacityAnim;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);

    _opacityAnim = Tween<double>(begin: 0.35, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    _scaleAnim = Tween<double>(begin: 0.82, end: 1.18).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Opacity(
          opacity: _opacityAnim.value,
          child: Transform.scale(
            scale: _scaleAnim.value,
            child: child,
          ),
        );
      },
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}



