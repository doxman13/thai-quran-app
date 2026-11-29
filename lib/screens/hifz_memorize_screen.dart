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
import '../services/tajweed_service.dart';
import '../widgets/word_by_word_strip.dart';
import '../widgets/auth_bottom_sheet.dart';
import '../shared/quran_translation_helper.dart';
import '../utils/html_parser.dart';
import '../providers/recitation_tracker_provider.dart';
import '../models/recitation_event.dart';
import '../widgets/voice_recitation_banner.dart';
import '../models/hifz_verse_chunk.dart';
import '../services/waqf_chunker_service.dart';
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
  bool _isTajweedMushaf = false;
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
  int _reviewPageOffset = 0;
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

  // Audio recitation tracking for page/list synchronization
  MushafAudioProvider? _audioProvider;
  RecitationTrackerProvider? _trackerProvider;
  BleRemoteProvider? _bleProvider;
  String? _lastObservedAudioVerseKey;

  GlobalKey _keyForVerse(int surah, int verse) {
    return _verseItemKeys.putIfAbsent('$surah:$verse', GlobalKey.new);
  }

  Future<void> _animateToMushafPage(int targetPage, {bool animate = true}) async {
    final clampedPage = targetPage.clamp(1, 604);
    if (_currentPage == clampedPage) return;

    _currentPage = clampedPage;
    _selectedPage = clampedPage;

    if (!mounted) return;

    try {
      final isNewVerses = _hifzProvider.sessionType == HifzSessionType.newVerses;
      if (isNewVerses) {
        if (_newVersesPageController.hasClients) {
          final pageIndex = (clampedPage - 1).clamp(0, 603);
          if (animate) {
            await _newVersesPageController.animateToPage(
              pageIndex,
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeInOutCubic,
            );
          } else {
            _newVersesPageController.jumpToPage(pageIndex);
          }
        }
      } else {
        if (_reviewPageController.hasClients) {
          final step = _hifzProvider.currentReviewStep;
          if (step != null) {
            final int basePageForStep;
            if (_hifzProvider.reviewGranularity == ReviewGranularity.byPage) {
              basePageForStep = step.primaryIndex;
            } else {
              final surah = step.surahNumber ?? step.primaryIndex;
              final verse = step.verseStart ?? 1;
              basePageForStep = getMedinaMushafPageNumber(surah, verse);
            }
            final offset = clampedPage - basePageForStep;
            _reviewPageOffset = offset;
            final targetIndex = 10000 + offset;
            if (animate) {
              await _reviewPageController.animateToPage(
                targetIndex,
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeInOutCubic,
              );
            } else {
              _reviewPageController.jumpToPage(targetIndex);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error navigating to page $clampedPage: $e');
    }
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
      return (surahNumber, tracker.currentExpectedAyah);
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
      final pageData = getMedinaMushafPageData(_currentPage);
      if (pageData.isNotEmpty) {
        final firstItem = pageData.first;
        return (firstItem['surah'] as int, firstItem['start'] as int);
      }
    }

    return (surahNumber, 1);
  }

  void _toggleMushafListView() {
    final switchingToListView = _isMushafView;
    setState(() {
      _isMushafView = !_isMushafView;
    });
    if (switchingToListView) {
      final (surah, verse) = _getLatestReadingVerse();
      _scrollToVerse(surah, verse, animate: true);
    } else {
      final (surah, verse) = _getLatestReadingVerse();
      final targetPage = getMedinaMushafPageNumber(surah, verse);
      if (targetPage != _currentPage) {
        _animateToMushafPage(targetPage, animate: false);
      }
    }
  }

  void _handleRoundRestartOrStepChange(int surah, int startAyah) {
    final targetPage = getMedinaMushafPageNumber(surah, startAyah);
    if (_isMushafView) {
      if (targetPage != _currentPage) {
        _animateToMushafPage(targetPage, animate: true);
      }
    } else {
      _scrollToVerse(surah, startAyah, animate: true);
    }
  }

  void _syncToCurrentTaskOrStepStart() {
    int surahNumber = _hifzProvider.currentSurahNumber;
    final int startAyah;
    if (_hifzProvider.sessionType == HifzSessionType.newVerses) {
      final task = _hifzProvider.currentTask;
      startAyah = task != null ? task.verseNumbers.first : _selectedRepeatStart;
    } else {
      final step = _hifzProvider.currentReviewStep;
      if (_hifzProvider.reviewGranularity == ReviewGranularity.byPage &&
          step != null) {
        final pageData = getMedinaMushafPageData(step.primaryIndex);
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
    _handleRoundRestartOrStepChange(surahNumber, startAyah);
  }

  void _onAudioStateChanged() {
    final audio = _audioProvider;
    if (audio == null || !audio.isPlaying) return;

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

    final targetPage = getMedinaMushafPageNumber(surah, verse);
    if (_isMushafView) {
      if (targetPage != _currentPage) {
        _animateToMushafPage(targetPage, animate: true);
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
        final resumeVerse = restored.currentTask?.verseNumbers.first ??
            snap.currentVerse ??
            _selectedStartVerse;
        _currentPage = getMedinaMushafPageNumber(targetSurah, resumeVerse);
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
            _currentPage = getMedinaMushafPageNumber(surah, verse);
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
          ? getMedinaMushafPageNumber(widget.surahNumber, _selectedStartVerse)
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
          _currentPage = getMedinaMushafPageNumber(surah, verse);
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
          ? getMedinaMushafPageNumber(widget.surahNumber, _selectedStartVerse)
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

    _newVersesPageController = PageController(initialPage: (_currentPage - 1).clamp(0, 603));
    _reviewPageController = PageController(initialPage: 10000 + _reviewPageOffset);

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
          _syncToCurrentTaskOrStepStart();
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
          _syncToCurrentTaskOrStepStart();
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
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    if (settings.hifzInputMode != HifzInputMode.bluetoothShutter) {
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

    // 1. Sync input mode to native channel (Android hardware key interception & iOS VolumeKeyBoard)
    final isShutter = inputMode == HifzInputMode.bluetoothShutter;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _channel.invokeMethod<void>('setInputMode', {
        'mode': isShutter ? 'bluetoothShutter' : 'none',
      }).catchError((Object _) {});
    }

    // 2. Configure method call handler & iOS volume shutter listener
    if (isShutter) {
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
    if (isMidSessionResume) {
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
      final settings = Provider.of<SettingsProvider>(context, listen: false);
      WakelockPlus.enable();
      await tracker.startTracking(
        surah: surahNumber,
        startAyah: startAyah,
        endAyah: endAyah,
        initialExpectedAyah: initialExpectedAyah,
        sensitivity: settings.voiceRecitationSensitivity,
        adaptiveNoise: settings.voiceRecitationAdaptiveNoise,
        onWordProgress: (event) {
          if (!mounted) return;
          setState(() {});
        },
        onVerseMatched: (ayah) {
          if (!mounted || _isCompletingRevealedRound) return;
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
          if (!mounted || _isCompletingRevealedRound) return;
          final activeBounds = _resolveActiveTrackingBounds(_hifzProvider);
          if (activeBounds == null) return;
          final sNum = activeBounds.surahNumber;
          final endA = activeBounds.endAyah;

          if (_hifzProvider.isLightReview) {
            HapticFeedback.mediumImpact();
            setState(() {
              for (int v = expectedAyah; v < jumpedToAyah; v++) {
                final matchedCount =
                    tracker.getMatchedWordsForVerse(sNum, v)?.length ?? 0;
                final totalW =
                    tracker.getTilawaTotalWordsForVerse(sNum, v) ?? 0;
                if (totalW > 0 &&
                    matchedCount >= (totalW * 0.4).floor().clamp(1, 999)) {
                  _voiceRevealedVerses.add(v);
                  _voiceRevealedVerseKeys.add('$sNum:$v');
                } else {
                  tracker.flagVerseWords(sNum, v, const [0]);
                  _weakOrAssistedVerses.add(v);
                  _weakOrAssistedVerseKeys.add('$sNum:$v');
                  _voiceSkippedVerseKeys.add('$sNum:$v');
                }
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

      if (isMidSessionResume && _isMushafView) {
        final resumePage = getMedinaMushafPageNumber(surahNumber, initialExpectedAyah);
        if (resumePage != _currentPage) {
          _animateToMushafPage(resumePage, animate: true);
        }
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
        final pageData = getMedinaMushafPageData(step.primaryIndex);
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
    final pageData = getMedinaMushafPageData(step.primaryIndex);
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
      final pageData = getMedinaMushafPageData(step.primaryIndex);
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
    final targetPage = getMedinaMushafPageNumber(surahNumber, ayah);
    if (_isMushafView) {
      if (targetPage != _currentPage) {
        if (delayed) {
          Future.delayed(const Duration(milliseconds: 350), () {
            if (mounted && _isMushafView && targetPage != _currentPage) {
              _animateToMushafPage(targetPage, animate: true);
            }
          });
        } else {
          _animateToMushafPage(targetPage, animate: true);
        }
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
      if (!mounted) return;
      _isCompletingRevealedRound = false;
      if (!_isTransitioningStep) {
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
        if (tracker != null && tracker.isListening) {
          if (resetBounds != null && resetBounds.surahNumber != surahNumber) {
            tracker.updateActiveRange(
              surah: resetBounds.surahNumber,
              startAyah: resetBounds.startAyah,
              endAyah: resetBounds.endAyah,
              initialExpectedAyah: resetBounds.startAyah,
            );
          } else {
            tracker.setExpectedAyah(nextStart);
          }
        }
        _handleRoundRestartOrStepChange(nextSurah, nextStart);
      }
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
    if (!tracker.isListening) return;
    final stuckAyah = tracker.currentExpectedAyah;
    final bounds = _resolveActiveTrackingBounds(_hifzProvider);
    final key = bounds != null ? '${bounds.surahNumber}:$stuckAyah' : null;
    if (_hintedVerse == stuckAyah && _hintedVerseKey == key) return;
    setState(() {
      _hintedVerse = stuckAyah;
      _hintedVerseKey = key;
    });
    HapticFeedback.lightImpact();
  }

  void _handleSkipCurrentVerse(RecitationTrackerProvider tracker) {
    if (!tracker.isListening || _isCompletingRevealedRound) return;

    final stuckAyah = tracker.currentExpectedAyah;
    final bounds = _resolveActiveTrackingBounds(_hifzProvider);
    if (bounds == null) return;
    final int surahNumber = bounds.surahNumber;
    final int endAyah = bounds.endAyah;
    final int totalNeeded = bounds.totalNeeded;

    // Full reveal, mark as assisted/weakness, and advance the tracker.
    if (_hifzProvider.isLightReview) {
      tracker.flagVerseWords(surahNumber, stuckAyah, const [0]);
    }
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
    _trackerProvider = Provider.of<RecitationTrackerProvider>(context, listen: false);
    _bleProvider = Provider.of<BleRemoteProvider>(context, listen: false);
    _applyInputModeSettings();

    final audio = Provider.of<MushafAudioProvider>(context);
    if (_audioProvider != audio) {
      _audioProvider?.removeListener(_onAudioStateChanged);
      _audioProvider = audio;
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

      int targetPage = 1;
      if (snap.sessionType == HifzSessionType.newVerses) {
        _selectedRepeatStart = snap.nvRepeatStart ?? _selectedRepeatStart;
        _selectedStartVerse = snap.nvStartVerse ?? _selectedStartVerse;
        _selectedEndVerse = snap.nvEndVerse ?? _selectedEndVerse;
        final targetVerse = restored.currentTask?.verseNumbers.first ??
            snap.currentVerse ??
            _selectedStartVerse;
        targetPage =
            getMedinaMushafPageNumber(restored.surahNumber, targetVerse);
      } else {
        final step = restored.currentReviewStep;
        if (step != null) {
          if (snap.reviewGranularity == ReviewGranularity.byPage) {
            targetPage = step.primaryIndex;
          } else {
            final surah = step.surahNumber ?? step.primaryIndex;
            final verse = step.verseStart ?? 1;
            targetPage = getMedinaMushafPageNumber(surah, verse);
          }
        }
      }

      setState(() {
        _hifzProvider = restored;
        _currentPage = targetPage;
        _selectedPage = targetPage;
        _reviewPageOffset = 0;
      });

      if (_newVersesPageController.hasClients) {
        _newVersesPageController.jumpToPage((targetPage - 1).clamp(0, 603));
      }
      if (_reviewPageController.hasClients) {
        _reviewPageController.jumpToPage(10000);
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
          ? getMedinaMushafPageNumber(result.surah, result.startVerse)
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
        _newVersesPageController.jumpToPage((page - 1).clamp(0, 603));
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
      setState(() {
        _hifzProvider.initReviewRoutine(granularity, params);
        _reviewPageOffset = 0;
        final step = _hifzProvider.currentReviewStep;
        if (step != null) {
          if (granularity == ReviewGranularity.byPage) {
            _currentPage = step.primaryIndex;
          } else {
            final surah = step.surahNumber ?? step.primaryIndex;
            final verse = step.verseStart ?? 1;
            _currentPage = getMedinaMushafPageNumber(surah, verse);
          }
          _selectedPage = _currentPage;
        }
      });
      if (_reviewPageController.hasClients) {
        _reviewPageController.jumpToPage(10000);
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

    if (audio.isPlaying) {
      audio.stop();
      return;
    }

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
                      audio.playRange(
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
                      audio.playRange(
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

                  // Volume slider
                  Row(
                    children: [
                      Icon(
                        audio.volume == 0.0
                            ? Icons.volume_off_rounded
                            : audio.volume < 0.5
                                ? Icons.volume_down_rounded
                                : Icons.volume_up_rounded,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      Expanded(
                        child: Slider(
                          value: audio.volume,
                          min: 0.0,
                          max: 1.0,
                          onChanged: (v) {
                            audio.setVolume(v);
                            setModalState(() {});
                          },
                          activeColor: colorScheme.primary,
                        ),
                      ),
                      Text(
                        '${(audio.volume * 100).round()}%',
                        style: textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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

    if (audio.isPlaying) {
      audio.stop();
      return;
    }

    final step = provider.currentReviewStep;
    if (step == null) return;

    final granularity = provider.reviewGranularity;
    final int basePageForStep;
    if (granularity == ReviewGranularity.byPage) {
      basePageForStep = step.primaryIndex;
    } else {
      final surah = step.surahNumber ?? step.primaryIndex;
      final verse = step.verseStart ?? 1;
      basePageForStep = getMedinaMushafPageNumber(surah, verse);
    }
    final int currentReviewPage =
        (basePageForStep + _reviewPageOffset).clamp(1, 604);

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
                        audio.playRange(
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

                  // Volume slider
                  Row(
                    children: [
                      Icon(
                        audio.volume == 0.0
                            ? Icons.volume_off_rounded
                            : audio.volume < 0.5
                                ? Icons.volume_down_rounded
                                : Icons.volume_up_rounded,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      Expanded(
                        child: Slider(
                          value: audio.volume,
                          min: 0.0,
                          max: 1.0,
                          onChanged: (v) {
                            audio.setVolume(v);
                            setModalState(() {});
                          },
                          activeColor: colorScheme.primary,
                        ),
                      ),
                      Text(
                        '${(audio.volume * 100).round()}%',
                        style: textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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
    final pageItems = getMedinaMushafPageData(pageNumber);
    if (pageItems.isEmpty) return;
    final firstItem = pageItems.first;
    final int surah = firstItem['surah']!;
    final int start = firstItem['start']!;
    final int end = pageItems.last['end']!;
    final verseList = List.generate(end - start + 1, (i) => start + i);
    audio.playRange(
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

    await showModalBottomSheet<void>(
      context: hostContext,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(hostContext).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final settings = Provider.of<SettingsProvider>(sheetCtx);
            final bleProvider = Provider.of<BleRemoteProvider>(sheetCtx);
            final colorScheme = Theme.of(sheetCtx).colorScheme;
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
                      color: colorScheme.onSurfaceVariant,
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
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                secondary: Icon(icon, size: 20, color: colorScheme.primary),
                title: Text(
                  title,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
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
                color: colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                  ),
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
                          color: iconColor ?? colorScheme.primary,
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
                              color: colorScheme.onSurface,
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
                  color: selected ? colorScheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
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
                                ? colorScheme.onPrimary
                                : colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.notoSansThai(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? colorScheme.onPrimary
                                    : colorScheme.onSurfaceVariant,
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
                      ? colorScheme.primaryContainer
                      : colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: selected
                          ? colorScheme.primary
                          : colorScheme.outlineVariant.withValues(alpha: 0.35),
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
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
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
                                  ? colorScheme.primary
                                  : colorScheme.onSurface,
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

            return ConstrainedBox(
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
                          color: colorScheme.outlineVariant
                              .withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 20,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isThai ? 'ตั้งค่าด่วน' : 'Quick Settings',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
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
                            // ── View Mode Switcher ──
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: colorScheme.outlineVariant
                                      .withValues(alpha: 0.35),
                                ),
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
                                    icon: Icons.view_list_rounded,
                                    label: isThai ? 'รายการ' : 'List',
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

                            // ── Display Toggles ──
                            sectionLabel(
                              isThai ? 'การแสดงผล' : 'DISPLAY & READING',
                            ),
                            Material(
                              color: colorScheme.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: colorScheme.outlineVariant
                                      .withValues(alpha: 0.35),
                                ),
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
                                    color: colorScheme.outlineVariant
                                        .withValues(alpha: 0.2),
                                  ),
                                  toggleRow(
                                    icon: Icons.color_lens_outlined,
                                    title: isThai
                                        ? 'มุศหัฟตัจญ์วีด'
                                        : 'Tajweed Mushaf',
                                    value: _isTajweedMushaf,
                                    onChanged: (val) {
                                      setState(() => _isTajweedMushaf = val);
                                      setSheetState(() {});
                                    },
                                  ),
                                  Divider(
                                    height: 1,
                                    color: colorScheme.outlineVariant
                                        .withValues(alpha: 0.2),
                                  ),
                                  toggleRow(
                                    icon: Icons.translate_rounded,
                                    title: isThai
                                        ? 'แสดงคำแปล'
                                        : 'Show Translation',
                                    value: settings.showTranslationText,
                                    onChanged: (val) {
                                      settings
                                          .toggleAlwaysShowTranslation(val);
                                      setState(() {});
                                    },
                                  ),
                                  Divider(
                                    height: 1,
                                    color: colorScheme.outlineVariant
                                        .withValues(alpha: 0.2),
                                  ),
                                  toggleRow(
                                    icon: Icons.spellcheck_rounded,
                                    title: isThai
                                        ? 'คำแปลทีละคำ (WBW)'
                                        : 'Word by Word (WBW)',
                                    value: _showWbw,
                                    onChanged: (val) {
                                      setState(() => _showWbw = val);
                                      settings.toggleShowWordByWord(val);
                                      setSheetState(() {});
                                    },
                                  ),
                                  if (!isReview) ...[
                                    Divider(
                                      height: 1,
                                      color: colorScheme.outlineVariant
                                          .withValues(alpha: 0.2),
                                    ),
                                    toggleRow(
                                      icon: Icons.auto_stories_rounded,
                                      title: isThai
                                          ? 'แบ่งย่อยอายะฮฺยาว'
                                          : 'Chunk Long Verses',
                                      value: _chunkLongVerses,
                                      onChanged: (val) async {
                                        setState(() => _chunkLongVerses = val);
                                        setSheetState(() {});
                                        final prefs = await SharedPreferences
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
                                  Divider(
                                    height: 1,
                                    color: colorScheme.outlineVariant
                                        .withValues(alpha: 0.2),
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
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),

                            // ── Input Mode & Remote Control ──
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
                                  label: isThai ? 'รีโมทชัตเตอร์' : 'BT Remote',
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

                  // Main content
                  Positioned.fill(
                    child: Column(
                      children: [
                        // Collapsible top chrome
                        SizeTransition(
                          sizeFactor: _chromeAnim,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildCompactTopBar(
                                  context, provider, colorScheme, textTheme, isReview),
                              Consumer<RecitationTrackerProvider>(
                                builder: (context, tracker, _) {
                                  // Normal listening feedback lives in the
                                  // compact mic droplet menu now. Keep the
                                  // banner only for actionable alerts/errors.
                                  final showSkipAlert = !provider.isLightReview &&
                                      tracker.skippedFromAyah != null;
                                  if (!showSkipAlert &&
                                      tracker.errorMessage == null) {
                                    return const SizedBox.shrink();
                                  }
                                  return VoiceRecitationBanner(
                                    tracker: tracker,
                                    onToggleMic: () => _toggleVoiceRecitationMic(tracker),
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
                                    onHintCurrentVerse: () => _handleHintCurrentVerse(tracker),
                                    onSkipCurrentVerse: () => _handleSkipCurrentVerse(tracker),
                                    isCurrentVerseHinted: _hintedVerse == tracker.currentExpectedAyah,
                                  );
                                },
                              ),
                            ],
                          ),
                        ),

                        // Reading area - takes all remaining space
                        Expanded(
                          child: AnimatedBuilder(
                            animation: _chromeAnimController,
                            builder: (context, child) {
                              final topPadding = (MediaQuery.of(context).padding.top + 16.0) * (1.0 - _chromeAnim.value);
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
                      ),

                        // Bottom chrome - stays visible so user can see count and tap tally
                        _buildBottomBar(
                            context, provider, colorScheme, textTheme, isReview),
                      ],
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

                  // Floating pull-down handle ("ติ่ง") when top chrome is collapsed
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

                  // 24px left-edge horizontal swipe detector for swipe back
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 24,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onHorizontalDragEnd: (details) {
                        if ((details.primaryVelocity ?? 0) > 250) {
                          _confirmExit(context);
                        }
                      },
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
      title = isThai
          ? 'ทบทวน · ขั้น ${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}'
          : 'Review · Step ${provider.reviewStepIndex + 1}/${provider.reviewSteps.length}';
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
              final showVoiceHintOrSkip =
                  tracker.isListening && provider.isVoiceTrackingEligible;
              final activeBounds = _resolveActiveTrackingBounds(provider);
              final isHiddenState = provider.isLightReview
                  ? provider.hasMaskedWords
                  : provider.isTargetHidden;
              final showManualStepReveal = !showVoiceHintOrSkip &&
                  !provider.isSessionCompleted &&
                  isHiddenState &&
                  activeBounds != null &&
                  activeBounds.totalNeeded > 1;
              final nextRevealAyah = showManualStepReveal
                  ? _nextUnrevealedVerse(provider)
                  : null;
              final isCurrentHinted =
                  _hintedVerse == tracker.currentExpectedAyah;
              final useCompactRail =
                  showVoiceHintOrSkip || showManualStepReveal;
              final gapWidth = useCompactRail ? 6.0 : 8.0;
              return Row(
                children: [
                  railButton(
                    icon: Icon(
                      _isMushafView
                          ? Icons.view_list_rounded
                          : Icons.menu_book_rounded,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                    label: isThai
                        ? (_isMushafView ? 'รายการ' : 'มุศหัฟ')
                        : (_isMushafView ? 'List' : 'Mushaf'),
                    tooltip: isThai
                        ? (_isMushafView
                            ? 'สลับเป็นมุมมองรายการ'
                            : 'สลับเป็นมุมมองมุศหัฟ')
                        : (_isMushafView
                            ? 'Switch to List View'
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
                                audio.isPlaying
                                    ? Icons.pause_circle_filled_rounded
                                    : Icons.volume_up_rounded,
                                size: 16,
                              ),
                        label: isThai ? 'เสียง' : 'Audio',
                        tooltip: audio.isLoading
                            ? 'Loading audio...'
                            : (isThai ? 'เสียงอ่าน' : 'Audio Recitation'),
                        active: audio.isPlaying,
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
                  if (showVoiceHintOrSkip) ...[
                    SizedBox(width: gapWidth),
                    railButton(
                      icon: Icon(
                        isCurrentHinted
                            ? Icons.arrow_forward_rounded
                            : Icons.lightbulb_outline_rounded,
                        size: 16,
                        color: isCurrentHinted
                            ? colorScheme.onError
                            : colorScheme.onPrimary,
                      ),
                      label: isCurrentHinted
                          ? (isThai ? 'ข้าม' : 'Skip')
                          : (isThai ? 'ใบ้คำ' : 'Hint'),
                      tooltip: isCurrentHinted
                          ? (isThai
                              ? 'ข้ามอายะฮฺที่ ${tracker.currentExpectedAyah}'
                              : 'Skip Ayah ${tracker.currentExpectedAyah}')
                          : (isThai
                              ? 'ใบ้คำแรกของอายะฮฺที่ ${tracker.currentExpectedAyah}'
                              : 'Hint first word of Ayah ${tracker.currentExpectedAyah}'),
                      active: true,
                      compact: true,
                      accentColor: isCurrentHinted
                          ? colorScheme.error
                          : colorScheme.primary,
                      tintColor: isCurrentHinted
                          ? colorScheme.error
                          : colorScheme.primary,
                      foregroundColor: isCurrentHinted
                          ? colorScheme.onError
                          : colorScheme.onPrimary,
                      onPressed: () {
                        if (isCurrentHinted) {
                          _handleSkipCurrentVerse(tracker);
                        } else {
                          _handleHintCurrentVerse(tracker);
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
        (provider.reviewSteps.isNotEmpty ? provider.reviewSteps.first : null);
    if (step == null) return const SizedBox();

    if (!_isMushafView) {
      return _buildReviewListView(context, provider, step, colorScheme, textTheme);
    }

    final isHiddenPhase = provider.isTargetHidden;
    final granularity = provider.reviewGranularity;

    final int basePageForStep;
    if (granularity == ReviewGranularity.byPage) {
      basePageForStep = step.primaryIndex;
    } else {
      final surah = step.surahNumber ?? step.primaryIndex;
      final verse = step.verseStart ?? 1;
      basePageForStep = getMedinaMushafPageNumber(surah, verse);
    }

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
      onPageChanged: (index) {
        setState(() {
          _reviewPageOffset = index - 10000;
          _currentPage = (basePageForStep + _reviewPageOffset).clamp(1, 604);
        });
      },
      itemBuilder: (context, index) {
        final pageOffset = index - 10000;
        final pageToShow = (basePageForStep + pageOffset).clamp(1, 604);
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

  List<(int surah, int verseNum)> _getVersesForReviewStep(
    ReviewStep step,
    ReviewGranularity granularity,
  ) {
    final List<(int surah, int verseNum)> verses = [];
    if (granularity == ReviewGranularity.byPage) {
      final pageData = getMedinaMushafPageData(step.primaryIndex);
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

            final isWeak = _weakOrAssistedVerseKeys.contains(verseKey) ||
                (granularity != ReviewGranularity.byPage &&
                    _weakOrAssistedVerses.contains(verseNum));
            final isHinted = isVerseHidden &&
                _hintedVerse == verseNum &&
                (_hintedVerseKey == null || _hintedVerseKey == verseKey);
            final card = AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isWeak
                    ? colorScheme.errorContainer.withValues(alpha: 0.20)
                    : (isHinted
                        ? colorScheme.primaryContainer.withValues(alpha: 0.15)
                        : colorScheme.surfaceContainerLow),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isCurrentPlaying
                      ? colorScheme.primary
                      : (isWeak
                          ? colorScheme.error.withValues(alpha: 0.55)
                          : (isHinted
                              ? colorScheme.primary.withValues(alpha: 0.5)
                              : colorScheme.outlineVariant.withValues(alpha: 0.3))),
                  width: (isCurrentPlaying || isWeak || isHinted) ? 1.5 : 1.0,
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
                              fontWeight: FontWeight.bold,
                              color: isWeak
                                  ? colorScheme.error
                                  : colorScheme.primary.withValues(alpha: 0.8),
                            ),
                          ),
                          if (isWeak) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: colorScheme.errorContainer.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colorScheme.error.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.flag_outlined, size: 12, color: colorScheme.error),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Assisted',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.error,
                                      fontWeight: FontWeight.bold,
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
                                color: colorScheme.primaryContainer.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colorScheme.primary.withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lightbulb_outline_rounded, size: 12, color: colorScheme.onPrimaryContainer),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Hint: 1st word',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.onPrimaryContainer,
                                      fontWeight: FontWeight.bold,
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
                              audio.stop();
                            } else {
                              audio.playRange(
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
                              audio.stop();
                            } else {
                              audio.playRange(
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
                            final cleanedText = formatArabicAyahText(
                              arabicText,
                              verseNumber: verseNum,
                            );
                            final isHintedVerse = isVerseHidden &&
                                _hintedVerse == verseNum &&
                                (_hintedVerseKey == null ||
                                    _hintedVerseKey == verseKey) &&
                                (activeTrackingSurah == null ||
                                    activeTrackingSurah == surahNum ||
                                    _hintedVerseKey == verseKey);
                            final List<InlineSpan> spans;
                            if (isLightReview) {
                              final tokens = cleanedText
                                  .split(RegExp(r'\s+'))
                                  .where((w) => w.isNotEmpty)
                                  .toList();
                              String? verseMarkerToken;
                              if (tokens.length > 1 &&
                                  RegExp(r'^[\d٠-٩]+$').hasMatch(tokens.last)) {
                                verseMarkerToken = tokens.removeLast();
                              }
                              spans = <InlineSpan>[];
                              for (int wIdx = 0; wIdx < tokens.length; wIdx++) {
                                final wordState =
                                    computeLightReviewWordVisualState(
                                  surahId: surahNum,
                                  ayahNum: verseNum,
                                  wordIndex0: wIdx,
                                  displayWordCount: tokens.length,
                                  tilawaTotalWords:
                                      tracker.getTilawaTotalWordsForVerse(
                                          surahNum, verseNum),
                                  wordMaskMode: provider.wordMaskMode,
                                  isPeekActive: provider.isPeekActive ||
                                      (isHintedVerse && wIdx == 0),
                                  isVerseRevealed: isVerseRevealed,
                                  matchedIndices0:
                                      tracker.getMatchedWordsForVerse(
                                          surahNum, verseNum),
                                  flaggedWordIndices0:
                                      tracker.getFlaggedWordsForVerse(
                                          surahNum, verseNum),
                                );
                                final TextStyle wordStyle;
                                if (wordState.isMasked) {
                                  wordStyle = TextStyle(
                                    color: Colors.transparent,
                                    backgroundColor: colorScheme.onSurface
                                        .withValues(alpha: 0.08),
                                  );
                                } else if (wordState.highlight ==
                                    WordVisualHighlight.mistake) {
                                  wordStyle = TextStyle(
                                    color: colorScheme.error,
                                    backgroundColor: colorScheme.error
                                        .withValues(alpha: 0.22),
                                  );
                                } else if (wordState.highlight ==
                                    WordVisualHighlight.correct) {
                                  wordStyle = TextStyle(
                                    color: colorScheme.primary,
                                    backgroundColor: colorScheme.primary
                                        .withValues(alpha: 0.16),
                                  );
                                } else {
                                  wordStyle = TextStyle(
                                    color: textTheme.bodyLarge?.color,
                                  );
                                }
                                spans.add(TextSpan(
                                  text: tokens[wIdx],
                                  style: wordStyle,
                                ));
                                if (wIdx < tokens.length - 1 ||
                                    verseMarkerToken != null) {
                                  spans.add(const TextSpan(text: ' '));
                                }
                              }
                              if (verseMarkerToken != null) {
                                spans.add(TextSpan(
                                  text: verseMarkerToken,
                                  style: TextStyle(
                                    color: textTheme.bodyLarge?.color
                                        ?.withValues(alpha: 0.78),
                                  ),
                                ));
                              }
                            } else if (isHintedVerse) {
                              final firstSpaceIndex = cleanedText.indexOf(' ');
                              if (firstSpaceIndex != -1) {
                                spans = [
                                  TextSpan(
                                    text: cleanedText.substring(0, firstSpaceIndex),
                                    style: TextStyle(
                                      color: textTheme.bodyLarge?.color,
                                      backgroundColor: colorScheme.primaryContainer.withValues(alpha: 0.6),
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
                                      color: textTheme.bodyLarge?.color,
                                      backgroundColor: colorScheme.primaryContainer.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ];
                              }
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
                                  style: const TextStyle(
                                    fontFamily: 'UthmanicHafs',
                                    fontSize: 28,
                                    height: 2.0,
                                  ),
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
                      style: TextStyle(
                        fontFamily: 'UthmanicHafs',
                        fontSize: 22,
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
                  constraints.maxWidth > constraints.maxHeight;
              final pageWidth = isLandscape
                  ? constraints.maxWidth * 0.8
                  : constraints.maxWidth;
              final pageHeight =
                  isLandscape ? pageWidth * 1.5 : constraints.maxHeight;
              final page = Padding(
                padding: const EdgeInsets.symmetric(vertical: 16.0),
                child: SizedBox(
                  width: pageWidth,
                  height: pageHeight,
                  child: InteractiveViewer(
                    minScale: 1.0,
                    maxScale: 4.0,
            child: FutureBuilder<MushafPage>(
              future: widget.foundationRepository.fetchPage(
                  mushafId: _isTajweedMushaf ? 11 : 2, pageNumber: pageToShow),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const MushafPageSkeleton();
                }
                final mushafPage = snapshot.data!;
                final actualMushafId = _isTajweedMushaf ? 11 : 2;
                final layout = MushafLayoutProfile.forMushaf(actualMushafId);
                final fontFamily = widget.foundationRepository.getFontFamily(actualMushafId, pageToShow);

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

                WordVisualState? resolveLightWordState(
                  String verseKey,
                  int wordPosition,
                ) {
                  if (!provider.isLightReview) return null;
                  final parts = verseKey.split(':');
                  if (parts.length != 2) return null;
                  final surahId = int.tryParse(parts[0]);
                  final ayahNum = int.tryParse(parts[1]);
                  if (surahId == null || ayahNum == null) return null;

                  final inScope = isVerseInReviewSessionScope(
                    surahId: surahId,
                    ayahNum: ayahNum,
                    mushafPageNumber: mushafPage.pageNumber,
                    granularity: provider.reviewGranularity,
                    targetParams: provider.reviewTargetParams,
                    activeSurahId: activeSurah ?? surahId,
                    isWordInActiveVerseSet:
                        highlightedVerseKeys.contains(verseKey),
                  );
                  if (!inScope) return null;

                  final isRevealed =
                      _voiceRevealedVerseKeys.contains(verseKey) ||
                          (activeSurah == surahId &&
                              _voiceRevealedVerses.contains(ayahNum));
                  final isHintedFirstWord = _hintedVerse == ayahNum &&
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
                    wordMaskMode: provider.wordMaskMode,
                    isPeekActive: provider.isPeekActive || isHintedFirstWord,
                    isVerseRevealed: isRevealed,
                    matchedIndices0:
                        tracker.getMatchedWordsForVerse(surahId, ayahNum),
                    flaggedWordIndices0:
                        tracker.getFlaggedWordsForVerse(surahId, ayahNum),
                  );
                }

                final Set<String> standardRevealedKeys = {
                  ..._voiceRevealedVerseKeys,
                  if (activeSurah != null)
                    ..._voiceRevealedVerses.map((v) => '$activeSurah:$v'),
                };
                final Set<String> standardWeakKeys = {
                  ..._weakOrAssistedVerseKeys,
                  if (activeSurah != null)
                    ..._weakOrAssistedVerses.map((v) => '$activeSurah:$v'),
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
                            for (final line in mushafPage.lines) ...[
                              for (final sid in surahStartsByLine[
                                          line.first.lineNumber] ??
                                      const <String>[])
                                QcfSurahHeader(
                                  surahNumber: int.tryParse(sid) ?? 0,
                                  colors: AppTheme.colors(
                                      isDark: Theme.of(ctx).brightness ==
                                          Brightness.dark),
                                  showSurahFrame: !surahsWithFrameOnPreviousPage.contains(sid),
                                  showBismillahText: true,
                                ),
                              MushafLine(
                                line: line,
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
                                  if (provider.isLightReview) {
                                    return resolveLightWordState(
                                            verseKey, wordPosition)
                                        ?.isMasked ??
                                        false;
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
                                isWordMistake: provider.isLightReview
                                    ? (verseKey, wordPosition) =>
                                        resolveLightWordState(
                                                verseKey, wordPosition)
                                            ?.highlight ==
                                        WordVisualHighlight.mistake
                                    : null,
                                isWordHighlighted: provider.isLightReview
                                    ? (verseKey, wordPosition) =>
                                        resolveLightWordState(
                                                verseKey, wordPosition)
                                            ?.highlight ==
                                        WordVisualHighlight.correct
                                    : null,
                                isPeekActive: provider.isPeekActive,
                              ),
                            ],
                            if (surahFrameOnPageBottom[mushafPage.pageNumber] != null)
                              QcfSurahHeader(
                                surahNumber: int.tryParse(surahFrameOnPageBottom[mushafPage.pageNumber]!) ?? 0,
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
                  ? SingleChildScrollView(child: Center(child: page))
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
            itemCount: 604,
            onPageChanged: (index) {
              setState(() {
                _currentPage = index + 1;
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
  // Bottom bar
  // ---------------------------------------------------------------------------
  Widget _buildBottomBar(BuildContext context, HifzSessionProvider provider,
      ColorScheme colorScheme, TextTheme textTheme, bool isReview) {
    return Consumer<MushafAudioProvider>(
      builder: (context, audio, _) {
        final showAudioPlayer = audio.isPlaying || audio.isLoading || audio.currentVerseKey != null;
        final isCompleted = isReview
            ? provider.isReviewSessionCompleted
            : provider.isSessionCompleted;

        return Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 8,
                offset: const Offset(0, -3),
              ),
            ],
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
                else if (isReview)
                  _buildReviewBottomBar(context, provider, colorScheme, textTheme)
                else
                  _buildNewVersesBottomBar(context, provider, colorScheme, textTheme),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLiveAudioPlayerBar(BuildContext context, MushafAudioProvider audio,
      ColorScheme colorScheme, TextTheme textTheme) {
    final volume = audio.volume;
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
                onPressed: () => audio.stop(),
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
                    onChanged: (v) => audio.setVolume(v),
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
  // Mic droplet status + full mic options sheet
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
            ? (isThai ? 'ไมโครโฟนเปิดอยู่ · แตะเพื่อตั้งค่า' : 'Mic is on · Tap for options')
            : (isThai ? 'ไมโครโฟนปิด · แตะเพื่อเปิด' : 'Mic is off · Tap for options'),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _showMicOptionsSheet(context, tracker),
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

  Widget _buildMicOptionTile({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
    String? trailingLabel,
    Color? iconColor,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final enabled = onTap != null;
    final resolvedColor = enabled
        ? (iconColor ?? colorScheme.primary)
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.45);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: resolvedColor.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 19, color: resolvedColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: enabled
                            ? colorScheme.onSurface
                            : colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailingLabel != null) ...[
                const SizedBox(width: 8),
                Text(
                  trailingLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    color: resolvedColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: enabled
                    ? colorScheme.onSurfaceVariant
                    : colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMicOptionsSheet(
    BuildContext context,
    RecitationTrackerProvider tracker,
  ) {
    final isThai =
        Provider.of<SettingsProvider>(context, listen: false).languageCode ==
            'th';
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hostContext = context;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppTheme.radiusLg)),
      ),
      builder: (sheetContext) {
        return AnimatedBuilder(
          animation: Listenable.merge([tracker, _hifzProvider]),
          builder: (context, _) {
            final listening = tracker.isListening;
            final initializing =
                tracker.isInitializing || tracker.isStartingMic;
            final expected = tracker.currentExpectedAyah;
            final sensitivity = tracker.sensitivity;
            final sensitivityLabel = switch (sensitivity) {
              RecitationSensitivity.quickRecap =>
                isThai ? 'รวดเร็ว' : 'Quick',
              RecitationSensitivity.strict => isThai ? 'เข้มงวด' : 'Strict',
              RecitationSensitivity.balanced => isThai ? 'สมดุล' : 'Balanced',
            };
            final statusTitle = initializing
                ? (isThai ? 'กำลังเตรียมไมโครโฟน...' : 'Preparing microphone...')
                : listening
                    ? (isThai
                        ? 'กำลังฟังอายะฮฺที่ $expected'
                        : 'Listening for verse $expected')
                    : (isThai
                        ? 'ไมโครโฟนปิดอยู่'
                        : 'Microphone is paused');
            final statusSubtitle = listening
                ? (tracker.lastRecognizedText?.isNotEmpty == true
                    ? tracker.lastRecognizedText!
                    : (isThai
                        ? 'อ่านอายะฮฺนี้เพื่อให้ระบบตรวจพบและแสดงผลอัตโนมัติ'
                        : 'Recite the verse to reveal it automatically.'))
                : (isThai
                    ? 'เปิดไมโครโฟนเพื่อให้ระบบช่วยฟังการท่องจำ'
                    : 'Turn the microphone on to track your recitation.');

            return ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.88,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colorScheme.outlineVariant
                              .withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: listening
                                ? colorScheme.primary.withValues(alpha: 0.12)
                                : colorScheme.surfaceContainerHigh,
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(18),
                              topRight: Radius.circular(18),
                              bottomLeft: Radius.circular(18),
                              bottomRight: Radius.circular(5),
                            ),
                            border: Border.all(
                              color: listening
                                  ? colorScheme.primary.withValues(alpha: 0.55)
                                  : colorScheme.outlineVariant
                                      .withValues(alpha: 0.6),
                            ),
                          ),
                          child: Icon(
                            listening ? Icons.mic_rounded : Icons.mic_off_rounded,
                            size: 21,
                            color: listening
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                isThai ? 'ไมโครโฟน' : 'Microphone',
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                isThai
                                    ? 'ตัวช่วยฟังเสียงท่องจำ'
                                    : 'Recitation listening controls',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: listening
                                ? colorScheme.primary.withValues(alpha: 0.10)
                                : colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                            border: Border.all(
                              color: listening
                                  ? colorScheme.primary.withValues(alpha: 0.35)
                                  : colorScheme.outlineVariant
                                      .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildMicLevelBars(
                                tracker.audioLevel,
                                colorScheme.primary,
                                compact: true,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                listening
                                    ? (isThai ? 'เปิด' : 'ON')
                                    : (isThai ? 'ปิด' : 'OFF'),
                                style: textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: listening
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: listening
                            ? colorScheme.primary.withValues(alpha: 0.05)
                            : colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(
                          color: listening
                              ? colorScheme.primary.withValues(alpha: 0.28)
                              : colorScheme.outlineVariant
                                  .withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            listening
                                ? Icons.graphic_eq_rounded
                                : Icons.mic_off_rounded,
                            size: 20,
                            color: listening
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  statusTitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  statusSubtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: initializing
                          ? null
                          : () {
                              final willTurnOn = !listening;
                              if (willTurnOn) {
                                Navigator.of(sheetContext).pop();
                              }
                              _toggleVoiceRecitationMic(tracker);
                            },
                      icon: Icon(
                        listening
                            ? Icons.pause_rounded
                            : Icons.mic_rounded,
                        size: 20,
                      ),
                      label: Text(
                        listening
                            ? (isThai ? 'หยุดฟังชั่วคราว' : 'Pause Microphone')
                            : (isThai ? 'เปิดไมโครโฟน' : 'Turn Microphone On'),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        backgroundColor: listening
                            ? colorScheme.error
                            : colorScheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppTheme.radius),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildMicOptionTile(
                      context: context,
                      icon: Icons.tune_rounded,
                      title: isThai ? 'ความแม่นยำการตรวจจับ' : 'Detection Precision',
                      subtitle: isThai
                          ? 'ปรับความไวให้เหมาะกับความเร็วในการอ่านของคุณ'
                          : 'Tune sensitivity for your recitation pace.',
                      trailingLabel: sensitivityLabel,
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        Future.microtask(() {
                          if (!mounted || !hostContext.mounted) return;
                          VoiceRecitationBanner.showSensitivitySheet(
                              hostContext, tracker);
                        });
                      },
                    ),
                    const SizedBox(height: 8),
                    _buildMicOptionTile(
                      context: context,
                      icon: Icons.lightbulb_outline_rounded,
                      title: isThai ? 'ใบ้คำแรกของอายะฮฺ' : 'Hint First Word',
                      subtitle: isThai
                          ? 'เผยคำแรกของอายะฮฺที่กำลังฟังอยู่'
                          : 'Reveal the first word of the expected verse.',
                      onTap: listening
                          ? () {
                              Navigator.of(sheetContext).pop();
                              _handleHintCurrentVerse(tracker);
                            }
                          : null,
                    ),
                    const SizedBox(height: 8),
                    _buildMicOptionTile(
                      context: context,
                      icon: Icons.arrow_forward_rounded,
                      iconColor: colorScheme.error,
                      title: isThai ? 'ข้ามอายะฮฺนี้' : 'Skip This Verse',
                      subtitle: isThai
                          ? 'บันทึกว่าอายะฮฺนี้ได้รับการช่วยเหลือ แล้วไปต่อ'
                          : 'Mark this verse assisted and move to the next one.',
                      onTap: listening
                          ? () {
                              Navigator.of(sheetContext).pop();
                              _handleSkipCurrentVerse(tracker);
                            }
                          : null,
                    ),
                    const SizedBox(height: 8),
                    _buildMicOptionTile(
                      context: context,
                      icon: Icons.refresh_rounded,
                      title: isThai ? 'ล้างเสียงอ่านและลองใหม่' : 'Reset & Retry',
                      subtitle: isThai
                          ? 'ล้างบัฟเฟอร์เสียงล่าสุด แล้วเริ่มฟังอายะฮฺนี้ใหม่'
                          : 'Clear the recent audio buffer and retry this verse.',
                      onTap: listening
                          ? () {
                              tracker.retryVerse(tracker.currentExpectedAyah);
                              Navigator.of(sheetContext).pop();
                            }
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Divider(
                      height: 1,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                    const SizedBox(height: 12),
                    _buildMicOptionTile(
                      context: context,
                      icon: Icons.settings_outlined,
                      title: isThai
                          ? 'ตั้งค่าฮิฟซ์และรีโมต'
                          : 'Hifz & Remote Options',
                      subtitle: isThai
                          ? 'โหมดปุ่มกด รีโมตบลูทูธ และการตั้งค่าเสียง'
                          : 'Input mode, Bluetooth remote and voice settings.',
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        await HifzControlsSheet.show(hostContext);
                        if (mounted) {
                          _applyInputModeSettings();
                          setState(() {});
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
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
      setState(() {
        _voiceRevealedVerses.clear();
        _voiceRevealedVerseKeys.clear();
        _voiceSkippedVerseKeys.clear();
        _lastSkippedVerse = null;
        _hintedVerse = null;
        _hintedVerseKey = null;
        _isCompletingRevealedRound = false;
      });
      final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
      if (tracker.isListening) {
        tracker.setExpectedAyah(startAyah);
      }
      _handleRoundRestartOrStepChange(_hifzProvider.currentSurahNumber, startAyah);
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
    setState(() {
      _isTransitioningStep = true;
      _transitionBannerMessage = 'Step Complete! ✓';
    });

    Future.delayed(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      _hifzProvider.advanceStepOrPhase();
      _voiceRevealedVerses.clear();
      _voiceRevealedVerseKeys.clear();
      _voiceSkippedVerseKeys.clear();
      _weakOrAssistedVerses.clear();
      _weakOrAssistedVerseKeys.clear();
      _lastSkippedVerse = null;
      _hintedVerse = null;
      _hintedVerseKey = null;
      final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
      if (!_hifzProvider.isReviewSessionCompleted) {
        tracker.clearWordHighlights();
      }
      // Never auto-toggle mic for a new step or range: always stop tracking on step completion
      if (tracker.isListening) {
        tracker.stopTracking();
        _updateWakelockState();
      }
      setState(() {
        _isTransitioningStep = false;
        _transitionBannerMessage = '';
      });
      _syncToCurrentTaskOrStepStart();
    });
  }

  void _handleUndo() {
    if (_isTransitioningStep) return;
    final audio = Provider.of<MushafAudioProvider>(context, listen: false);
    if (audio.isPlaying) return;
    _hifzProvider.undoLastIncrement();
    _voiceRevealedVerses.clear();
    _voiceRevealedVerseKeys.clear();
    _voiceSkippedVerseKeys.clear();
    _weakOrAssistedVerses.clear();
    _weakOrAssistedVerseKeys.clear();
    _lastSkippedVerse = null;
    _hintedVerse = null;
    _hintedVerseKey = null;
    final tracker = Provider.of<RecitationTrackerProvider>(context, listen: false);
    tracker.clearWordHighlights();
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
    final targetPage = getMedinaMushafPageNumber(surah, start);

    provider.initReviewRoutine(
      ReviewGranularity.byVerses,
      ReviewTargetParams.byVerses(
        surahNumber: surah,
        startVerse: start,
        endVerse: end,
      ),
    );

    Provider.of<RecitationTrackerProvider>(context, listen: false)
        .clearWordHighlights();
    setState(() {
      _selectedPage = targetPage;
      _currentPage = targetPage;
      _reviewPageOffset = 0;
      _voiceRevealedVerses.clear();
      _voiceRevealedVerseKeys.clear();
      _voiceSkippedVerseKeys.clear();
      _weakOrAssistedVerses.clear();
      _weakOrAssistedVerseKeys.clear();
      _lastSkippedVerse = null;
      _hintedVerse = null;
      _hintedVerseKey = null;
    });

    // The review pager replaces the New Verses pager in the same widget slot.
    // Wait until it is mounted, then reset it to the review range's base page.
    // Without this, the new pager can inherit the old scroll position and
    // resolve to clamped page 1 instead of the requested range.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_isMushafView) {
        if (_reviewPageController.hasClients) {
          _reviewPageController.jumpToPage(10000);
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
          final availWidth = constraints.maxWidth;
          final isLandscape = constraints.maxWidth > constraints.maxHeight;
          final isTablet = constraints.maxWidth > 600 || constraints.maxHeight > 900;
          final double paddedWidth = isLandscape
              ? constraints.maxWidth * 0.8
              : (isTablet ? availWidth.clamp(300.0, 600.0) : availWidth);
          final pageHeight =
              isLandscape ? paddedWidth * 1.5 : constraints.maxHeight;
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
                      future: widget.foundationRepository.fetchPage(
                          mushafId: _isTajweedMushaf ? 11 : 2, pageNumber: pageNumber),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) {
                          return const MushafPageSkeleton();
                        }
                        final mushafPage = snapshot.data!;
                        final actualMushafId = _isTajweedMushaf ? 11 : 2;
                        final layout = MushafLayoutProfile.forMushaf(actualMushafId);
                        final fontFamily = widget.foundationRepository.getFontFamily(actualMushafId, pageNumber);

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
                                for (final line in mushafPage.lines) ...[
                                  for (final sid in surahStartsByLine[
                                              line.first.lineNumber] ??
                                          const <String>[])
                                    QcfSurahHeader(
                                      surahNumber: int.tryParse(sid) ?? 0,
                                      colors: AppTheme.colors(
                                          isDark: Theme.of(context).brightness ==
                                              Brightness.dark),
                                      showSurahFrame: !surahsWithFrameOnPreviousPage.contains(sid),
                                      showBismillahText: true,
                                    ),
                                  MushafLine(
                                    line: line,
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
                                    weakVerseKeys: _weakOrAssistedVerses
                                        .map((v) => '${provider.surahNumber}:$v')
                                        .toSet(),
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
                                    isWordHighlighted: (verseKey, wordPosition) {
                                      if (currentTask == null) return false;
                                      final parts = verseKey.split(':');
                                      if (parts.length == 2 &&
                                          parts[0] ==
                                              provider.surahNumber.toString()) {
                                        final vNum = int.tryParse(parts[1]);
                                        if (vNum != null) {
                                          return _isWordHighlighted(vNum, wordPosition, currentTask);
                                        }
                                      }
                                      return false;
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
                                if (surahFrameOnPageBottom[mushafPage.pageNumber] != null)
                                  QcfSurahHeader(
                                    surahNumber: int.tryParse(surahFrameOnPageBottom[mushafPage.pageNumber]!) ?? 0,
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
                SingleChildScrollView(child: page)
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

            final isSkipped = _lastSkippedVerse == verseNum;
            final isWeak = _weakOrAssistedVerses.contains(verseNum);
            final isHinted = isHidden && _hintedVerse == verseNum;
            final card = AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isWeak
                    ? colorScheme.errorContainer.withValues(alpha: 0.20)
                    : (isSkipped
                        ? colorScheme.errorContainer.withValues(alpha: 0.15)
                        : (isHinted
                            ? colorScheme.primaryContainer.withValues(alpha: 0.15)
                            : (isTarget
                                ? (isHidden
                                    ? colorScheme.primaryContainer.withValues(alpha: 0.04)
                                    : colorScheme.primaryContainer.withValues(alpha: 0.08))
                                : colorScheme.surfaceContainerLow))),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isWeak
                      ? colorScheme.error.withValues(alpha: 0.55)
                      : (isSkipped
                          ? colorScheme.error
                          : (isHinted
                              ? colorScheme.primary.withValues(alpha: 0.5)
                              : (isTarget
                                  ? Colors.transparent
                                  : colorScheme.outlineVariant.withValues(alpha: 0.3)))),
                  width: (isWeak || isSkipped || isHinted) ? 2.0 : 1.0,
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
                              fontWeight: FontWeight.bold,
                              color: isWeak
                                  ? colorScheme.error
                                  : colorScheme.primary.withValues(alpha: 0.8),
                            ),
                          ),
                          if (isTarget && currentTask.isChunk) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colorScheme.primary.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.auto_stories_rounded, size: 12, color: colorScheme.onPrimaryContainer),
                                  const SizedBox(width: 3),
                                  Text(
                                    currentTask.type == TaskType.singleVerse
                                        ? 'Part ${currentTask.chunkIndex}/${currentTask.totalChunks}'
                                        : 'Link 1–${currentTask.chunkIndex}/${currentTask.totalChunks}',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.onPrimaryContainer,
                                      fontWeight: FontWeight.bold,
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
                                color: colorScheme.errorContainer.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colorScheme.error.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.flag_outlined, size: 12, color: colorScheme.error),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Assisted',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.error,
                                      fontWeight: FontWeight.bold,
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
                                color: colorScheme.primaryContainer.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colorScheme.primary.withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lightbulb_outline_rounded, size: 12, color: colorScheme.onPrimaryContainer),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Hint: 1st word',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colorScheme.onPrimaryContainer,
                                      fontWeight: FontWeight.bold,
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
                              audio.stop();
                            } else {
                              audio.playRange(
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
                              audio.stop();
                            } else {
                              audio.playRange(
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
                            final cleanedText = formatArabicAyahText(
                              arabicText,
                              verseNumber: verseNum,
                            );
                            final isHintedVerse = isHidden && _hintedVerse == verseNum;
                            final firstSpaceIndex = cleanedText.indexOf(' ');
                            final List<InlineSpan> spans;
                            if (isHintedVerse) {
                              if (firstSpaceIndex != -1) {
                                spans = [
                                  TextSpan(
                                    text: cleanedText.substring(0, firstSpaceIndex),
                                    style: TextStyle(
                                      color: textTheme.bodyLarge?.color,
                                      backgroundColor: colorScheme.primaryContainer.withValues(alpha: 0.6),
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
                                      color: textTheme.bodyLarge?.color,
                                      backgroundColor: colorScheme.primaryContainer.withValues(alpha: 0.6),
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
                                  style: const TextStyle(
                                    fontFamily: 'UthmanicHafs',
                                    fontSize: 28,
                                    height: 2.0,
                                  ),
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



