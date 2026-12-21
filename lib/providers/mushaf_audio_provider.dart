import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:audio_service/audio_service.dart';
import 'package:qcf_quran/qcf_quran.dart' as qcf;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/audio/umar_thai_audio.dart';
import '../data/medina_mushaf_pages.dart';
import '../data/quran_foundation_repository.dart';
import '../models/mushaf_models.dart';
import '../models/playback_settings.dart';
import '../services/background_download_service.dart';
import 'settings_provider.dart';

class MushafAudioProvider extends ChangeNotifier {
  final AudioPlayer _audioPlayer = AudioPlayer();
  final QuranFoundationRepository _audioRepository;

  bool _isPlaying = false;
  bool _isLoading = false;
  String? _currentVerseKey;
  int? _currentPageNumber;
  int? _mushafId;
  bool _isContinuous = false;
  bool _prependBismillah = false;

  // Playback mode / speed / repeat settings (device-level preferences).
  PlaybackMode _playbackMode = kDefaultPlaybackMode;
  double _playbackSpeed = kDefaultPlaybackSpeed;
  int _repeatCount = kInfiniteRepeatCount;
  PlaybackRange? _playbackRange;
  bool _autoAdvanceLoop = false;

  // The mode actually in force for the currently loaded playlist. Defaults to
  // the user's saved mode, but single-verse previews and Hifz ranges override
  // it to a one-shot behaviour.
  PlaybackMode _activePlaybackMode = kDefaultPlaybackMode;

  // Base context of the active playback, used to re-apply settings live.
  List<MushafVerse>? _baseVerses;
  int _baseStartIndex = 0;
  int? _baseMushafId;
  int? _basePageNumber;
  bool _baseForceOnce = false;

  List<MushafVerse> _playlist = [];
  List<int> _sourceToPlaylistIndex = [];
  int _playlistIndex = -1;

  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<int?>? _currentIndexSubscription;

  final Map<int, Map<String, dynamic>> _chapterDataCache = {};
  int _reciterId = 7;
  bool _playThaiTranslationAudio = false;
  bool _includeThaiTranslation = false;
  bool _needsReloadOnPlay = false;
  bool _reciterSyncedFromSettings = false;
  bool _thaiAudioSyncedFromSettings = false;
  bool _requestedAudioNotificationPermission = false;
  bool _disposed = false;

  int get reciterId => _reciterId;
  bool get playThaiTranslationAudio => _playThaiTranslationAudio;

  ReciterOption get currentReciter {
    return kSupportedReciters.firstWhere(
      (r) => r.id == _reciterId,
      orElse: () => kSupportedReciters.first,
    );
  }

  Future<bool> pauseForPreview() async {
    if (!_isPlaying) return false;
    await _audioPlayer.pause();
    return true;
  }

  Future<void> setReciterId(
    int id, {
    bool reloadIfActive = true,
    bool forceReload = false,
    bool deferNotify = false,
  }) async {
    _reciterSyncedFromSettings = true;
    if (_reciterId == id) {
      if (forceReload &&
          !_isPlaying &&
          _playlist.isNotEmpty &&
          _playlistIndex >= 0) {
        await _audioPlayer.play();
      }
      return;
    }
    _reciterId = id;
    _chapterDataCache.clear();
    final wasActive = _isPlaying || _isLoading;
    final hasLoadedPlaylist = _playlist.isNotEmpty && _playlistIndex >= 0;

    if (deferNotify) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }

    if ((forceReload || (reloadIfActive && wasActive)) && hasLoadedPlaylist) {
      final targetIndex = _playlistIndex;
      _currentIndexSubscription?.cancel();
      _currentIndexSubscription = null;
      await _audioPlayer.stop();
      await _loadAndPlayPlaylist(targetIndex);
    } else if (hasLoadedPlaylist && _currentVerseKey != null) {
      _needsReloadOnPlay = true;
      _currentIndexSubscription?.cancel();
      _currentIndexSubscription = null;
      await _audioPlayer.stop();
    }
  }

  void syncReciterFromSettings(int id) {
    _reciterSyncedFromSettings = true;
    if (_reciterId == id) return;
    final inBuild =
        WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
    unawaited(
      setReciterId(
        id,
        reloadIfActive: false,
        deferNotify: inBuild,
      ),
    );
  }

  Future<void> setPlayThaiTranslationAudio(
    bool enabled, {
    bool reloadIfActive = true,
    bool forceReload = false,
    bool deferNotify = false,
  }) async {
    _thaiAudioSyncedFromSettings = true;
    if (_playThaiTranslationAudio == enabled) {
      if (forceReload &&
          _includeThaiTranslation &&
          !_isPlaying &&
          _playlist.isNotEmpty &&
          _playlistIndex >= 0) {
        await _audioPlayer.play();
      }
      return;
    }
    _playThaiTranslationAudio = enabled;
    final wasActive = _isPlaying || _isLoading;
    final hasLoadedPlaylist =
        _includeThaiTranslation && _playlist.isNotEmpty && _playlistIndex >= 0;

    if (deferNotify) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }

    if ((forceReload || (reloadIfActive && wasActive)) && hasLoadedPlaylist) {
      final targetIndex = _playlistIndex;
      _currentIndexSubscription?.cancel();
      _currentIndexSubscription = null;
      await _audioPlayer.stop();
      await _loadAndPlayPlaylist(targetIndex);
    } else if (hasLoadedPlaylist && _currentVerseKey != null) {
      _needsReloadOnPlay = true;
      _currentIndexSubscription?.cancel();
      _currentIndexSubscription = null;
      await _audioPlayer.stop();
    }
  }

  void syncThaiTranslationFromSettings(bool enabled) {
    _thaiAudioSyncedFromSettings = true;
    if (_playThaiTranslationAudio == enabled) return;
    final inBuild =
        WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
    unawaited(
      setPlayThaiTranslationAudio(
        enabled,
        reloadIfActive: false,
        deferNotify: inBuild,
      ),
    );
  }

  MushafAudioProvider({QuranFoundationRepository? audioRepository})
      : _audioRepository = audioRepository ?? QuranFoundationRepository() {
    _initPlayerStateListener();
    _loadSavedVolume();
    _loadReciterPreference();
    _loadPlaybackPreferences();
  }

  Future<void> _loadReciterPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var changed = false;
      if (!_reciterSyncedFromSettings) {
        final savedId = prefs.getInt('selected_reciter_id') ?? 7;
        if (_reciterId != savedId) {
          _reciterId = savedId;
          _chapterDataCache.clear();
          changed = true;
        }
      }
      if (!_thaiAudioSyncedFromSettings) {
        final savedThai = prefs.getBool('play_thai_translation_audio') ?? false;
        if (_playThaiTranslationAudio != savedThai) {
          _playThaiTranslationAudio = savedThai;
          changed = true;
        }
      }
      if (changed && !_disposed) notifyListeners();
    } catch (_) {}
  }

  double _volume = 1.0;

  // Getters
  bool get isPlaying => _isPlaying;
  bool get isLoading => _isLoading;
  bool get hasActivePlayback => _currentVerseKey != null;
  bool get hasPreviousVerse =>
      _playlistIndex > 0 || (_isContinuous && (_currentPageNumber ?? 0) > 1);
  bool get hasNextVerse {
    if (_playlistIndex >= 0 && _playlistIndex + 1 < _playlist.length) {
      return true;
    }
    if (!_isContinuous) return false;
    // Mushaf page context: another page follows (unless already at the end).
    if (_currentPageNumber != null) {
      return _currentPageNumber! < mushafTypeById(_mushafId ?? 2).pageCount;
    }
    // Meaning mode: only continuous-next-surah advances past the surah end.
    return _activePlaybackMode == PlaybackMode.continuousNextSurah &&
        (currentSurahNumber ?? 0) < 114;
  }
  double get volume => _volume;
  String? get currentVerseKey => _currentVerseKey;
  int? get currentPageNumber => _currentPageNumber;
  int? get mushafId => _mushafId;
  bool get isContinuous => _isContinuous;
  List<MushafVerse> get playlist => _playlist;
  int get playlistIndex => _playlistIndex;

  PlaybackMode get playbackMode => _playbackMode;
  double get playbackSpeed => _playbackSpeed;
  int get repeatCount => _repeatCount;
  PlaybackRange? get playbackRange => _playbackRange;
  bool get autoAdvanceLoop => _autoAdvanceLoop;

  /// Resolves the surah number of the currently playing verse, if any.
  int? get currentSurahNumber {
    final parts = _currentVerseKey?.split(':');
    return parts != null && parts.length == 2
        ? int.tryParse(parts[0])
        : null;
  }

  Future<void> _loadSavedVolume() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedVol = prefs.getDouble('mushaf_audio_volume');
      if (savedVol != null) {
        _volume = savedVol.clamp(0.0, 1.0);
      }
      await _audioPlayer.setVolume(_volume);
      if (!_disposed) notifyListeners();
    } catch (e) {
      debugPrint('Failed to load saved audio volume: $e');
    }
  }

  Future<void> setVolume(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    _volume = clamped;
    if (!_disposed) notifyListeners();
    try {
      await _audioPlayer.setVolume(_volume);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('mushaf_audio_volume', _volume);
    } catch (e) {
      debugPrint('Error setting audio player volume: $e');
    }
  }

  static const String _playbackModeKey = 'quran_playback_mode';
  static const String _playbackSpeedKey = 'quran_playback_speed';
  static const String _playbackRepeatCountKey = 'quran_playback_repeat_count';
  static const String _autoAdvanceLoopKey = 'quran_playback_auto_advance';

  Future<void> _loadPlaybackPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final mode = normalizePlaybackMode(prefs.getString(_playbackModeKey));
      final speed = normalizePlaybackSpeed(prefs.getDouble(_playbackSpeedKey));
      final repeat = normalizeRepeatCount(prefs.getInt(_playbackRepeatCountKey));
      final autoAdvance = prefs.getBool(_autoAdvanceLoopKey) ?? false;
      if (_playbackMode != mode ||
          _playbackSpeed != speed ||
          _repeatCount != repeat ||
          _autoAdvanceLoop != autoAdvance) {
        _playbackMode = mode;
        _playbackSpeed = speed;
        _repeatCount = repeat;
        _autoAdvanceLoop = autoAdvance;
        await _audioPlayer.setSpeed(_playbackSpeed);
        if (!_disposed) notifyListeners();
      }
    } catch (_) {}
  }

  /// Re-applies the active playback with the current settings when a setting
  /// changes mid-play (mode / repeat count / range / auto-advance). Speed is
  /// handled separately (applied instantly without a restart).
  void _restartActivePlayback() {
    final base = _baseVerses;
    if (base == null || base.isEmpty || _currentVerseKey == null) return;
    final key = _currentVerseKey!;
    final idx = base.indexWhere((v) => v.verseKey == key);
    final startIndex = idx >= 0 ? idx : _baseStartIndex;
    unawaited(_startShapedPlayback(
      baseVerses: base,
      startIndex: startIndex,
      mushafId: _baseMushafId,
      pageNumber: _basePageNumber,
      forceOnce: _baseForceOnce,
    ));
  }

  Future<void> _persistPlaybackMode(PlaybackMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_playbackModeKey, mode.name);
    } catch (e) {
      debugPrint('Error saving playback mode: $e');
    }
  }

  Future<void> setPlaybackMode(PlaybackMode mode, {bool deferNotify = false}) async {
    if (_playbackMode == mode) return;
    _playbackMode = mode;
    if (deferNotify) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
    await _persistPlaybackMode(mode);
    _restartActivePlayback();
  }

  Future<void> setPlaybackSpeed(double speed, {bool deferNotify = false}) async {
    final normalized = normalizePlaybackSpeed(speed);
    if (_playbackSpeed == normalized) return;
    _playbackSpeed = normalized;
    if (deferNotify) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
    try {
      await _audioPlayer.setSpeed(_playbackSpeed);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_playbackSpeedKey, _playbackSpeed);
    } catch (e) {
      debugPrint('Error setting playback speed: $e');
    }
  }

  Future<void> setRepeatCount(int count, {bool deferNotify = false}) async {
    final normalized = normalizeRepeatCount(count);
    if (_repeatCount == normalized) return;
    _repeatCount = normalized;
    if (deferNotify) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_playbackRepeatCountKey, _repeatCount);
    } catch (e) {
      debugPrint('Error saving repeat count: $e');
    }
    _restartActivePlayback();
  }

  /// Sets the repeat range (session-only, not persisted).
  void setPlaybackRange(PlaybackRange? range) {
    if (_playbackRange == range) return;
    _playbackRange = range;
    notifyListeners();
    if (_activePlaybackMode == PlaybackMode.repeatRange) {
      _restartActivePlayback();
    }
  }

  Future<void> setAutoAdvanceLoop(bool enabled, {bool deferNotify = false}) async {
    if (_autoAdvanceLoop == enabled) return;
    _autoAdvanceLoop = enabled;
    if (deferNotify) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    } else {
      notifyListeners();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoAdvanceLoopKey, enabled);
    } catch (e) {
      debugPrint('Error saving auto-advance loop: $e');
    }
    if (isLoopPlaybackMode(_activePlaybackMode)) {
      _restartActivePlayback();
    }
  }

  Future<void> resetPlaybackSettings() async {
    _playbackMode = kDefaultPlaybackMode;
    _playbackSpeed = kDefaultPlaybackSpeed;
    _repeatCount = kInfiniteRepeatCount;
    _playbackRange = null;
    _autoAdvanceLoop = false;
    notifyListeners();
    try {
      await _audioPlayer.setSpeed(_playbackSpeed);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_playbackModeKey, kDefaultPlaybackMode.name);
      await prefs.setDouble(_playbackSpeedKey, kDefaultPlaybackSpeed);
      await prefs.setInt(_playbackRepeatCountKey, kInfiniteRepeatCount);
      await prefs.setBool(_autoAdvanceLoopKey, false);
    } catch (e) {
      debugPrint('Error resetting playback settings: $e');
    }
    _restartActivePlayback();
  }

  bool _isTransitioningPage = false;
  bool _isPreparingPlayback = false;

  void _initPlayerStateListener() {
    _playerStateSubscription = _audioPlayer.playerStateStream.listen((state) {
      _isPlaying = state.playing;
      final processingState = state.processingState;
      _isLoading = _isPreparingPlayback ||
          processingState == ProcessingState.loading ||
          processingState == ProcessingState.buffering;

      if (!_isPreparingPlayback && processingState == ProcessingState.completed) {
        _handlePlaybackCompleted();
      }
      notifyListeners();
    });
  }

  void _handlePlaybackCompleted() {
    switch (_activePlaybackMode) {
      case PlaybackMode.once:
      case PlaybackMode.repeatAyah:
      case PlaybackMode.repeatSurah:
      case PlaybackMode.repeatRange:
        // Finite repeats are pre-expanded into the source list, so completion
        // here means the selected count finished (infinite loops never emit
        // completed). Stop cleanly.
        stop();
        break;
      case PlaybackMode.continuous:
        _handleContinuousCompleted();
        break;
      case PlaybackMode.continuousNextSurah:
        _handleContinuousNextSurahCompleted();
        break;
    }
  }

  /// `continuous` = advance until the end of the current surah, then stop.
  void _handleContinuousCompleted() {
    if (_isTransitioningPage) return;
    // Meaning mode (whole-surah playlist) always ends at a surah boundary.
    if (_mushafId == null || _currentPageNumber == null) {
      stop();
      return;
    }
    // Mushaf page context: stop only when the page's closing verse is the
    // current surah's final ayah; otherwise continue onto the next page.
    final lastKey = _playlist.isNotEmpty ? _playlist.last.verseKey : null;
    final parts = lastKey?.split(':');
    final surah = parts != null && parts.length == 2 ? int.tryParse(parts[0]) : null;
    final verse = parts != null && parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (surah != null && verse != null && verse >= qcf.getVerseCount(surah)) {
      stop();
      return;
    }
    _isTransitioningPage = true;
    _loadAndPlayNextPage().whenComplete(() {
      _isTransitioningPage = false;
    });
  }

  /// `continuous-next-surah` = advance across surah / page boundaries forever.
  void _handleContinuousNextSurahCompleted() {
    if (_isTransitioningPage) return;
    if (_mushafId == null || _currentPageNumber == null) {
      // Meaning mode: move on to the next surah.
      _loadAndPlayNextSurah();
      return;
    }
    _isTransitioningPage = true;
    _loadAndPlayNextPage().whenComplete(() {
      _isTransitioningPage = false;
    });
  }

  Future<void> _stopForRestart() async {
    _needsReloadOnPlay = false;
    _currentIndexSubscription?.cancel();
    _currentIndexSubscription = null;
    await _audioPlayer.stop();
    _isPlaying = false;
  }

  Future<void> playPage({
    required int mushafId,
    required int pageNumber,
    required List<MushafVerse> verses,
    int startVerseIndex = 0,
  }) async {
    if (verses.isEmpty) return;
    await _startShapedPlayback(
      baseVerses: verses,
      startIndex: startVerseIndex,
      mushafId: mushafId,
      pageNumber: pageNumber,
    );
  }

  /// Returns whether [pageNumber] falls within the active [playbackRange].
  ///
  /// Uses exact Medina Mushaf page mapping for 604-page scripts, or checks
  /// [pageVerses] directly when provided.
  bool isPageInPlaybackRange(
    int pageNumber, {
    int? mushafId,
    List<MushafVerse>? pageVerses,
  }) {
    final range = _playbackRange;
    if (range == null) return false;
    if (pageVerses != null && pageVerses.isNotEmpty) {
      return pageVerses.any((v) => isVerseKeyInRange(v.verseKey, range));
    }
    final effectiveMushafId = mushafId ?? _mushafId ?? 2;
    if (mushafTypeById(effectiveMushafId).pageCount == 604) {
      final rangeStartPage = getMedinaMushafPageNumber(
        range.surahId,
        range.startVerse,
        mushafId: effectiveMushafId,
      );
      final rangeEndPage = getMedinaMushafPageNumber(
        range.surahId,
        range.endVerse,
        mushafId: effectiveMushafId,
      );
      return pageNumber >= rangeStartPage && pageNumber <= rangeEndPage;
    }
    return _basePageNumber != null && pageNumber == _basePageNumber;
  }

  /// Cancels [PlaybackMode.repeatRange] back to [PlaybackMode.continuous]
  /// without restarting the old range's playlist.
  ///
  /// If a range session is currently active (playing, loading, or paused with
  /// a loaded verse), playback is stopped so pressing Play on the new page
  /// begins cleanly from the first verse of that page.
  Future<void> cancelRangeLoopToDefault() async {
    if (_playbackMode != PlaybackMode.repeatRange) return;
    final shouldStopActiveRange =
        _activePlaybackMode == PlaybackMode.repeatRange &&
        (_isPlaying || _isLoading || _currentVerseKey != null);
    _playbackMode = PlaybackMode.continuous;
    if (!_disposed) {
      notifyListeners();
    }
    if (shouldStopActiveRange) {
      await stop();
    }
    await _persistPlaybackMode(PlaybackMode.continuous);
  }

  /// Returns whether [verseKey] (`"surah:ayah"`) falls inside [range].
  static bool isVerseKeyInRange(String verseKey, PlaybackRange range) {
    final parts = verseKey.split(':');
    if (parts.length != 2) return false;
    final surah = int.tryParse(parts[0]);
    final verse = int.tryParse(parts[1]);
    if (surah == null || verse == null) return false;
    return surah == range.surahId &&
        verse >= range.startVerse &&
        verse <= range.endVerse;
  }

  Future<void> playVerse({
    required int mushafId,
    required int pageNumber,
    required String verseKey,
    required List<MushafVerse> pageVerses,
    bool continuous = true,
  }) async {
    if (pageVerses.isEmpty) return;
    // Rule 1.2: Explicitly playing a verse outside the active repeat range
    // cancels range loop and switches back to continuous playback from that
    // verse. Playing a verse inside the range keeps repeatRange active and
    // starts from that verse within the loop.
    if (continuous &&
        _playbackMode == PlaybackMode.repeatRange &&
        _playbackRange != null &&
        !isVerseKeyInRange(verseKey, _playbackRange!)) {
      _playbackMode = PlaybackMode.continuous;
      if (!_disposed) notifyListeners();
      await _persistPlaybackMode(PlaybackMode.continuous);
    }
    final index = pageVerses.indexWhere((v) => v.verseKey == verseKey);
    await _startShapedPlayback(
      baseVerses: pageVerses,
      startIndex: index != -1 ? index : 0,
      mushafId: mushafId,
      pageNumber: pageNumber,
      forceOnce: !continuous,
    );
  }

  Future<void> playSurahVerses({
    required List<MushafVerse> verses,
    int startIndex = 0,
  }) async {
    if (verses.isEmpty) return;
    await _startShapedPlayback(
      baseVerses: verses,
      startIndex: startIndex,
      mushafId: null,
      pageNumber: null,
    );
  }

  Future<void> playSingleIndependentVerse(String verseKey) async {
    final parts = verseKey.split(':');
    final verse = MushafVerse(
      verseKey: verseKey,
      surahId: parts[0],
      verseId: parts.length > 1 ? parts[1] : '1',
      words: const [],
    );
    await _startShapedPlayback(
      baseVerses: [verse],
      startIndex: 0,
      mushafId: null,
      pageNumber: null,
      forceOnce: true,
    );
  }

  Future<void> playRange(
    String surahId,
    List<int> verseIds, {
    int verseRepeat = 1,
    int rangeRepeat = 1,
  }) async {
    final baseVerses = verseIds.map((vId) {
      return MushafVerse(
        verseKey: '$surahId:$vId',
        surahId: surahId,
        verseId: vId.toString(),
        words: const [],
      );
    }).toList();

    if (baseVerses.isEmpty) return;

    final vRep = verseRepeat.clamp(1, 20);
    final rRep = rangeRepeat.clamp(1, 20);

    final List<MushafVerse> expanded = [];
    for (int r = 0; r < rRep; r++) {
      for (final v in baseVerses) {
        for (int vr = 0; vr < vRep; vr++) {
          expanded.add(v);
        }
      }
    }

    _isPreparingPlayback = true;
    _activePlaybackMode = PlaybackMode.once;
    _isContinuous = false;
    _prependBismillah = false;
    _includeThaiTranslation = false;
    _currentPageNumber = null;
    _mushafId = null;
    _baseVerses = null;
    _playlist = expanded;
    _playlistIndex = 0;
    _currentVerseKey = _playlist[0].verseKey;
    _isLoading = true;
    notifyListeners();

    await _stopForRestart();
    await _loadAndPlayPlaylist(0);
  }

  Future<void> _startShapedPlayback({
    required List<MushafVerse> baseVerses,
    required int startIndex,
    required int? mushafId,
    required int? pageNumber,
    bool forceOnce = false,
  }) async {
    _activePlaybackMode = forceOnce ? PlaybackMode.once : _playbackMode;
    final (shaped, shapedStart) = _shapePlaylistForMode(baseVerses, startIndex);

    _baseVerses = baseVerses;
    _baseStartIndex = startIndex;
    _baseMushafId = mushafId;
    _basePageNumber = pageNumber;
    _baseForceOnce = forceOnce;

    _isPreparingPlayback = true;
    _mushafId = mushafId;
    _currentPageNumber = pageNumber;
    _playlist = shaped;
    _playlistIndex = shapedStart.clamp(0, shaped.length - 1);
    _isContinuous = isMultiVersePlaybackMode(_activePlaybackMode);
    _prependBismillah = true;
    _includeThaiTranslation = true;
    _currentVerseKey = _playlist[_playlistIndex].verseKey;
    _isLoading = true;
    notifyListeners();

    await _stopForRestart();
    await _loadAndPlayPlaylist(_playlistIndex);
  }

  /// Shapes the raw base verses (a page or a surah) into the list actually
  /// queued for the active playback mode.
  (List<MushafVerse>, int) _shapePlaylistForMode(
    List<MushafVerse> baseVerses,
    int startIndex,
  ) {
    final safeStart = startIndex.clamp(0, baseVerses.length - 1);
    final startVerse = baseVerses[safeStart];
    switch (_activePlaybackMode) {
      case PlaybackMode.once:
        return ([startVerse], 0);
      case PlaybackMode.repeatAyah:
        // "Chain" advances ayah-by-ayah through the rest of the current surah,
        // looping each ayah the selected finite number of times.
        if (_autoAdvanceLoop && _repeatCount > 0) {
          final surah = int.tryParse(startVerse.surahId) ?? 1;
          final startAyah = int.tryParse(startVerse.verseId) ?? 1;
          return (
            _chainVerseList(
              _buildVerseList(surah, startAyah, qcf.getVerseCount(surah)),
              _repeatCount,
            ),
            0,
          );
        }
        return (_repeatVerseList([startVerse]), 0);
      case PlaybackMode.repeatSurah:
        final surah = int.tryParse(startVerse.surahId) ?? 1;
        // "Chain" loops the current surah N times, then the next surah N times,
        // and so on through the end of the Quran.
        if (_autoAdvanceLoop && _repeatCount > 0) {
          return (_chainSurahs(surah, _repeatCount), 0);
        }
        return (
          _repeatVerseList(_buildVerseList(surah, 1, qcf.getVerseCount(surah))),
          0,
        );
      case PlaybackMode.repeatRange:
        final range = _playbackRange;
        if (range == null) return (_repeatVerseList([startVerse]), 0);
        final startOffset = isVerseKeyInRange(startVerse.verseKey, range)
            ? ((int.tryParse(startVerse.verseId) ?? range.startVerse) -
                    range.startVerse)
                .clamp(0, (range.endVerse - range.startVerse).clamp(0, 999999))
            : 0;
        // "Chain" loops the range block N times, then the next contiguous block
        // of the same length N times, through the end of the surah.
        if (_autoAdvanceLoop && _repeatCount > 0) {
          return (
            _chainRangeBlocks(
              range.surahId,
              range.startVerse,
              range.endVerse,
              _repeatCount,
            ),
            startOffset,
          );
        }
        return (
          _repeatVerseList(
            _buildVerseList(range.surahId, range.startVerse, range.endVerse),
          ),
          startOffset,
        );
      case PlaybackMode.continuous:
      case PlaybackMode.continuousNextSurah:
        return (baseVerses, safeStart);
    }
  }

  /// Expands [base] for a finite repeat count. For infinite repeats (`count`
  /// == 0) the list is left untouched and the audio player loops via
  /// [LoopMode.all] instead, avoiding an unbounded source list.
  List<MushafVerse> _repeatVerseList(List<MushafVerse> base) {
    final count = _repeatCount;
    if (count <= 0) return base;
    final out = <MushafVerse>[];
    for (int r = 0; r < count; r++) {
      out.addAll(base);
    }
    return out;
  }

  /// Chained expansion: each verse in [base] is repeated `count` times
  /// consecutively, producing a "loop ayah → next ayah → …" sequence.
  List<MushafVerse> _chainVerseList(List<MushafVerse> base, int count) {
    if (count <= 1) return base;
    final out = <MushafVerse>[];
    for (final v in base) {
      for (int r = 0; r < count; r++) {
        out.add(v);
      }
    }
    return out;
  }

  /// Chained surah looping: each surah from [startSurah] to 114 is repeated
  /// `count` times consecutively.
  List<MushafVerse> _chainSurahs(int startSurah, int count) {
    final out = <MushafVerse>[];
    for (int s = startSurah; s <= 114; s++) {
      final verses = _buildVerseList(s, 1, qcf.getVerseCount(s));
      for (int r = 0; r < count; r++) {
        out.addAll(verses);
      }
    }
    return out;
  }

  /// Chained range looping: each contiguous block of the same length as the
  /// selected range is repeated `count` times, advancing through the surah.
  List<MushafVerse> _chainRangeBlocks(
    int surah,
    int startVerse,
    int endVerse,
    int count,
  ) {
    final surahEnd = qcf.getVerseCount(surah);
    final blockLength = (endVerse - startVerse + 1).clamp(1, surahEnd);
    final out = <MushafVerse>[];
    int blockStart = startVerse;
    while (blockStart <= surahEnd) {
      final blockEnd = (blockStart + blockLength - 1) > surahEnd
          ? surahEnd
          : (blockStart + blockLength - 1);
      final block = _buildVerseList(surah, blockStart, blockEnd);
      for (int r = 0; r < count; r++) {
        out.addAll(block);
      }
      blockStart = blockEnd + 1;
    }
    return out;
  }

  List<MushafVerse> _buildVerseList(int surah, int startVerse, int endVerse) {
    return [
      for (int v = startVerse; v <= endVerse; v++)
        MushafVerse(
          verseKey: '$surah:$v',
          surahId: '$surah',
          verseId: '$v',
          words: const [],
        ),
    ];
  }

  Future<void> togglePlayPause() async {
    if (_isPlaying) {
      await _audioPlayer.pause();
    } else if (_needsReloadOnPlay &&
        _playlist.isNotEmpty &&
        _playlistIndex >= 0) {
      _needsReloadOnPlay = false;
      await _loadAndPlayPlaylist(_playlistIndex);
    } else {
      if (_currentVerseKey != null) {
        await _audioPlayer.play();
      }
    }
  }

  Future<void> stop() async {
    _isPreparingPlayback = false;
    _needsReloadOnPlay = false;
    _currentIndexSubscription?.cancel();
    _currentIndexSubscription = null;
    await _audioPlayer.setLoopMode(LoopMode.off);
    await _audioPlayer.stop();
    _isPlaying = false;
    _isLoading = false;
    _currentVerseKey = null;
    _baseVerses = null;
    _sourceToPlaylistIndex = [];
    _playlistIndex = -1;
    notifyListeners();
  }

  Future<void> nextVerse() async {
    if (_playlistIndex + 1 < _playlist.length) {
      final nextSourceIndex = _firstSourceIndexForPlaylistIndex(
        _playlistIndex + 1,
        _sourceToPlaylistIndex.length,
      );
      await _audioPlayer.seek(Duration.zero, index: nextSourceIndex);
    } else if (_currentPageNumber != null && _isContinuous) {
      await _loadAndPlayNextPage();
    } else if (_activePlaybackMode == PlaybackMode.continuousNextSurah) {
      await _loadAndPlayNextSurah();
    }
  }

  Future<void> previousVerse() async {
    if (_playlistIndex > 0) {
      final prevSourceIndex = _firstSourceIndexForPlaylistIndex(
        _playlistIndex - 1,
        _sourceToPlaylistIndex.length,
      );
      await _audioPlayer.seek(Duration.zero, index: prevSourceIndex);
    } else if (_isContinuous &&
        _currentPageNumber != null &&
        _currentPageNumber! > 1) {
      await _loadAndPlayPreviousPage();
    }
  }

  int _firstSourceIndexForPlaylistIndex(int playlistIdx, int sourceCount) {
    if (sourceCount <= 0) return 0;
    final mapped = _sourceToPlaylistIndex.indexOf(playlistIdx);
    if (mapped != -1 && mapped < sourceCount) return mapped;
    return playlistIdx.clamp(0, sourceCount - 1);
  }

  Future<void> _ensureAudioNotificationPermission() async {
    if (_requestedAudioNotificationPermission) return;
    _requestedAudioNotificationPermission = true;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await requestAndroidNotificationPermission();
  }

  Future<void> _loadAndPlayPlaylist(int startVerseIndex) async {
    _needsReloadOnPlay = false;
    _isLoading = true;
    notifyListeners();

    await _ensureAudioNotificationPermission();

    try {
      final built = await _buildAudioSources(
        _playlist,
        prependBismillah: _prependBismillah,
        includeThaiTranslation:
            _includeThaiTranslation && _playThaiTranslationAudio,
      );
      if (built.sources.isEmpty) {
        await stop();
        return;
      }

      _sourceToPlaylistIndex = built.sourceToPlaylistIndex;
      final initialSourceIndex = _firstSourceIndexForPlaylistIndex(
        startVerseIndex,
        built.sources.length,
      );

      _currentIndexSubscription?.cancel();

      await _audioPlayer.setAudioSources(
        built.sources,
        initialIndex: initialSourceIndex,
      );

      // Apply the loop configuration (infinite loops rely on just_audio's
      // LoopMode; finite repeats were pre-expanded into the source list).
      final loopMode =
          (isLoopPlaybackMode(_activePlaybackMode) && _repeatCount <= 0)
              ? LoopMode.all
              : LoopMode.off;
      await _audioPlayer.setLoopMode(loopMode);

      // Enforce current volume and playback speed on the newly set sources.
      await _audioPlayer.setVolume(_volume);
      await _audioPlayer.setSpeed(_playbackSpeed);

      _currentIndexSubscription = _audioPlayer.currentIndexStream.listen((index) {
        if (index != null &&
            index >= 0 &&
            index < _sourceToPlaylistIndex.length) {
          final playlistIdx = _sourceToPlaylistIndex[index];
          if (playlistIdx >= 0 && playlistIdx < _playlist.length) {
            _playlistIndex = playlistIdx;
            _currentVerseKey = _playlist[playlistIdx].verseKey;
            notifyListeners();
          }
        }
      });

      _isPreparingPlayback = false;
      _isLoading = false;
      _isPlaying = true;
      notifyListeners();

      await _audioPlayer.play();
    } catch (e) {
      debugPrint('Failed to load and play playlist: $e');
      await stop();
    } finally {
      _isPreparingPlayback = false;
    }
  }

  Future<void> _loadAndPlayNextPage() async {
    final mushafId = _mushafId ?? 2;
    if (_currentPageNumber == null) return;

    final type = mushafTypeById(mushafId);
    if (_currentPageNumber! >= type.pageCount) {
      await stop();
      return;
    }

    _isLoading = true;
    _currentPageNumber = _currentPageNumber! + 1;
    notifyListeners();

    try {
      final nextPageData = await _audioRepository.fetchPage(
        mushafId: mushafId,
        pageNumber: _currentPageNumber!,
      );

      if (nextPageData.verses.isEmpty) {
        await stop();
        return;
      }

      await _audioPlayer.stop();

      _mushafId = mushafId;
      _baseVerses = nextPageData.verses;
      _baseStartIndex = 0;
      _baseMushafId = mushafId;
      _basePageNumber = _currentPageNumber;
      _playlist = List.from(nextPageData.verses);
      _playlistIndex = 0;
      _currentVerseKey = _playlist[0].verseKey;
      await _loadAndPlayPlaylist(0);
    } catch (e) {
      debugPrint('Failed to load next page: $e');
      await stop();
    }
  }

  Future<void> _loadAndPlayPreviousPage() async {
    final mushafId = _mushafId ?? 2;
    if (_currentPageNumber == null || _currentPageNumber! <= 1) return;

    _isLoading = true;
    _currentPageNumber = _currentPageNumber! - 1;
    notifyListeners();

    try {
      final prevPageData = await _audioRepository.fetchPage(
        mushafId: mushafId,
        pageNumber: _currentPageNumber!,
      );

      if (prevPageData.verses.isEmpty) {
        await stop();
        return;
      }

      await _audioPlayer.stop();

      _mushafId = mushafId;
      _baseVerses = prevPageData.verses;
      _baseStartIndex = prevPageData.verses.length - 1;
      _baseMushafId = mushafId;
      _basePageNumber = _currentPageNumber;
      _playlist = List.from(prevPageData.verses);
      _playlistIndex = _playlist.length - 1;
      _currentVerseKey = _playlist[_playlistIndex].verseKey;
      await _loadAndPlayPlaylist(_playlistIndex);
    } catch (e) {
      debugPrint('Failed to load previous page: $e');
      await stop();
    }
  }

  /// Advances meaning-mode playback into the next surah (continuous-next-surah).
  Future<void> _loadAndPlayNextSurah() async {
    final surah = currentSurahNumber;
    if (surah == null || surah >= 114) {
      await stop();
      return;
    }
    final next = surah + 1;
    _currentPageNumber = null;
    _mushafId = null;
    final nextVerses = _buildVerseList(next, 1, qcf.getVerseCount(next));
    _baseVerses = nextVerses;
    _baseStartIndex = 0;
    _baseMushafId = null;
    _basePageNumber = null;
    _playlist = nextVerses;
    _playlistIndex = 0;
    _currentVerseKey = _playlist[0].verseKey;
    _prependBismillah = true;
    _includeThaiTranslation = true;
    await _loadAndPlayPlaylist(0);
  }

  Future<Map<String, dynamic>?> _getChapterData(int chapterNumber) async {
    if (_chapterDataCache.containsKey(chapterNumber)) {
      return _chapterDataCache[chapterNumber];
    }
    try {
      final data = await _audioRepository.fetchChapterRecitation(
        reciterId: _reciterId,
        chapterNumber: chapterNumber,
      );
      _chapterDataCache[chapterNumber] = data;
      return data;
    } catch (e) {
      debugPrint('Failed to fetch chapter recitation for $chapterNumber: $e');
      _chapterDataCache[chapterNumber] = {};
      return null;
    }
  }

  /// Returns whether Bismillah should precede [verseNumber] in [surahNumber].
  static bool shouldPrependBismillahForVerse({
    required int surahNumber,
    required int verseNumber,
    required bool prependBismillah,
  }) {
    // Surah 1 already starts with Bismillah as 1:1, and Surah 9 (At-Tawbah)
    // has no Bismillah in the Quran.
    return prependBismillah &&
        verseNumber == 1 &&
        surahNumber >= 2 &&
        surahNumber != 9;
  }

  /// Saad al-Ghamdi's Quran.com chapter_recitations files already include
  /// Bismillah inside the first verse's [from..to] timestamp slice.
  static bool chapterRecitationIncludesBismillah(int reciterId) {
    return reciterId == 13;
  }

  static const Set<int> _perVersePreferredReciterIds = {
    2, 3, 4, 6, 7, 9, 10, 12, 13, 159, 161, 168, 174, 201,
  };

  /// Returns true for supported reciters whose EveryAyah standalone per-verse
  /// MP3s are verified across Surahs 1..114, avoiding QDC chapter_recitations
  /// timestamp/VBR drift and chapter seek latency.
  static bool shouldPreferPerVerseAudio(int reciterId) {
    return _perVersePreferredReciterIds.contains(reciterId);
  }

  /// Returns true when the floating continuous audio bar should dock at the
  /// top of the Mushaf page so it does not cover verses near the bottom lines.
  static bool shouldDockPlayerAtTopForVerse({
    required List<MushafVerse> playlist,
    required int playlistIndex,
  }) {
    if (playlist.isEmpty ||
        playlistIndex < 0 ||
        playlistIndex >= playlist.length) {
      return false;
    }

    var pageMaxLine = 0;
    for (final verse in playlist) {
      for (final word in verse.words) {
        if (word.lineNumber > pageMaxLine) {
          pageMaxLine = word.lineNumber;
        }
      }
    }

    final activeVerse = playlist[playlistIndex];
    if (pageMaxLine > 0 && activeVerse.words.isNotEmpty) {
      var verseMinLine = activeVerse.words.first.lineNumber;
      var verseMaxLine = verseMinLine;
      for (final word in activeVerse.words) {
        if (word.lineNumber < verseMinLine) verseMinLine = word.lineNumber;
        if (word.lineNumber > verseMaxLine) verseMaxLine = word.lineNumber;
      }

      // Keep bar at bottom when a single long ayah spans from top lines (1..3)
      // down to bottom lines (e.g. 2:282) so its opening lines stay clear.
      if (verseMinLine < 4) return false;

      // Full Mushaf pages (3..604) run 14-16 lines: flip for the last 4 lines.
      // Short vertically centered pages (1..2) end at line 8: flip for last 2.
      final thresholdLine = pageMaxLine >= 12
          ? pageMaxLine - 3
          : pageMaxLine - 1;
      return verseMaxLine >= thresholdLine;
    }

    // Fallback when word line numbers are absent (e.g. QCF package Mushaf).
    return playlist.length >= 4 && playlistIndex >= playlist.length - 2;
  }

  /// Whether the floating player should move to top on [displayedPageNumber].
  bool shouldDockPlayerAtTopOnPage(int displayedPageNumber) {
    if (_currentPageNumber != displayedPageNumber) return false;
    return shouldDockPlayerAtTopForVerse(
      playlist: _playlist,
      playlistIndex: _playlistIndex,
    );
  }

  Future<AudioSource> _buildBismillahAudioSource({
    required MushafVerse forVerse,
    required ReciterOption reciter,
    required Uri defaultArtUri,
    required bool preferChapterRecitation,
  }) async {
    final tag = MediaItem(
      id: '${forVerse.verseKey}_bismillah',
      album: 'Mushaf Recitation',
      title: 'Bismillah · Surah ${forVerse.surahId} - Verse ${forVerse.verseId}',
      artist: reciter.name,
      artUri: defaultArtUri,
    );

    if (preferChapterRecitation) {
      try {
        final fatihahData = await _getChapterData(1);
        final String fatihahUrl = fatihahData?['audio_url'] ?? '';
        final Map<String, Map<String, int>> fatihahTimestamps =
            Map<String, Map<String, int>>.from(
              fatihahData?['timestamps'] ?? {},
            );
        final bismillahTime = fatihahTimestamps['1:1'];
        if (fatihahUrl.isNotEmpty && bismillahTime != null) {
          return ClippingAudioSource(
            child: AudioSource.uri(Uri.parse(fatihahUrl)),
            start: Duration(milliseconds: bismillahTime['from'] ?? 0),
            end: Duration(milliseconds: bismillahTime['to'] ?? 0),
            tag: tag,
          );
        }
      } catch (e) {
        debugPrint('Failed to load chapter 1 Bismillah clip: $e');
      }
    }

    final directUrl =
        'https://everyayah.com/data/${reciter.everyAyahFolder}/001001.mp3';
    return AudioSource.uri(Uri.parse(directUrl), tag: tag);
  }

  @visibleForTesting
  Future<({List<AudioSource> sources, List<int> sourceToPlaylistIndex})>
      buildAudioSourcesForTest(
    List<MushafVerse> verses, {
    required bool prependBismillah,
    bool includeThaiTranslation = false,
  }) =>
          _buildAudioSources(
            verses,
            prependBismillah: prependBismillah,
            includeThaiTranslation: includeThaiTranslation,
          );

  Future<({AudioSource source, bool fromChapterRecitation})> _resolveVerseSource(
    MushafVerse verse, {
    required int totalVerses,
    required ReciterOption reciter,
    required Uri defaultArtUri,
  }) async {
    try {
      if (shouldPreferPerVerseAudio(_reciterId) &&
          reciter.everyAyahFolder.isNotEmpty) {
        final chapter = verse.surahId.padLeft(3, '0');
        final ayah = verse.verseId.padLeft(3, '0');
        final directUrl =
            'https://everyayah.com/data/${reciter.everyAyahFolder}/$chapter$ayah.mp3';
        return (
          source: AudioSource.uri(
            Uri.parse(directUrl),
            tag: MediaItem(
              id: verse.verseKey,
              album: 'Mushaf Recitation',
              title: 'Surah ${verse.surahId} - Verse ${verse.verseId}',
              artist: reciter.name,
              artUri: defaultArtUri,
            ),
          ),
          fromChapterRecitation: false,
        );
      }

      final surahNumber = int.parse(verse.surahId);
      final chapterData = await _getChapterData(surahNumber);

      final String audioUrl = chapterData?['audio_url'] ?? '';
      final Map<String, Map<String, int>> timestamps =
          Map<String, Map<String, int>>.from(
            chapterData?['timestamps'] ?? {},
          );
      final verseTime = timestamps[verse.verseKey];

      if (audioUrl.isNotEmpty && verseTime != null) {
        final int fromMs = verseTime['from'] ?? 0;
        final int toMs = verseTime['to'] ?? 0;
        return (
          source: ClippingAudioSource(
            child: AudioSource.uri(Uri.parse(audioUrl)),
            start: Duration(milliseconds: fromMs),
            end: Duration(milliseconds: toMs),
            tag: MediaItem(
              id: verse.verseKey,
              album: 'Mushaf Recitation',
              title: 'Surah ${verse.surahId} - Verse ${verse.verseId}',
              artist: reciter.name,
              artUri: defaultArtUri,
            ),
          ),
          fromChapterRecitation: true,
        );
      }

      if (totalVerses > 10) {
        // When chapter segments are unavailable and verses > 10, skip per-verse
        // network calls to avoid sequential N+1 latency; use deterministic EveryAyah URL.
        final chapter = verse.surahId.padLeft(3, '0');
        final ayah = verse.verseId.padLeft(3, '0');
        final directUrl =
            'https://everyayah.com/data/${reciter.everyAyahFolder}/$chapter$ayah.mp3';
        return (
          source: AudioSource.uri(
            Uri.parse(directUrl),
            tag: MediaItem(
              id: verse.verseKey,
              album: 'Mushaf Recitation (EveryAyah)',
              title: 'Surah ${verse.surahId} - Verse ${verse.verseId}',
              artist: reciter.name,
              artUri: defaultArtUri,
            ),
          ),
          fromChapterRecitation: false,
        );
      }

      // Fallback single-ayah source from Quran Foundation for small verse counts
      final fallbackUrl = await _audioRepository.fetchAyahRecitationUrl(
        recitationId: _reciterId,
        verseKey: verse.verseKey,
      );
      return (
        source: AudioSource.uri(
          Uri.parse(fallbackUrl),
          tag: MediaItem(
            id: verse.verseKey,
            album: 'Mushaf Recitation (Fallback)',
            title: 'Surah ${verse.surahId} - Verse ${verse.verseId}',
            artist: reciter.name,
            artUri: defaultArtUri,
          ),
        ),
        fromChapterRecitation: false,
      );
    } catch (e) {
      debugPrint('Timing error or fallback failed for ${verse.verseKey}: $e, trying EveryAyah...');
      final chapter = verse.surahId.padLeft(3, '0');
      final ayah = verse.verseId.padLeft(3, '0');
      final fallbackUrl =
          'https://everyayah.com/data/${reciter.everyAyahFolder}/$chapter$ayah.mp3';
      return (
        source: AudioSource.uri(
          Uri.parse(fallbackUrl),
          tag: MediaItem(
            id: verse.verseKey,
            album: 'Mushaf Recitation (Fallback)',
            title: 'Surah ${verse.surahId} - Verse ${verse.verseId}',
            artist: reciter.name,
            artUri: defaultArtUri,
          ),
        ),
        fromChapterRecitation: false,
      );
    }
  }

  Future<({List<AudioSource> sources, List<int> sourceToPlaylistIndex})>
      _buildAudioSources(
    List<MushafVerse> verses, {
    bool prependBismillah = false,
    bool includeThaiTranslation = false,
  }) async {
    final List<AudioSource> sources = [];
    final List<int> sourceToPlaylistIndex = [];
    final reciter = currentReciter;
    final defaultArtUri = Uri.parse('https://quran-th.com/icons/icon-512x512.png');

    for (var playlistIdx = 0; playlistIdx < verses.length; playlistIdx++) {
      final verse = verses[playlistIdx];
      final resolved = await _resolveVerseSource(
        verse,
        totalVerses: verses.length,
        reciter: reciter,
        defaultArtUri: defaultArtUri,
      );

      final surahNumber = int.tryParse(verse.surahId) ?? 0;
      final verseNumber = int.tryParse(verse.verseId) ?? 0;
      final shouldPrepend = shouldPrependBismillahForVerse(
            surahNumber: surahNumber,
            verseNumber: verseNumber,
            prependBismillah: prependBismillah,
          ) &&
          !(resolved.fromChapterRecitation &&
              chapterRecitationIncludesBismillah(_reciterId));

      if (shouldPrepend) {
        final bismillahSource = await _buildBismillahAudioSource(
          forVerse: verse,
          reciter: reciter,
          defaultArtUri: defaultArtUri,
          preferChapterRecitation: resolved.fromChapterRecitation,
        );
        sources.add(bismillahSource);
        sourceToPlaylistIndex.add(playlistIdx);
      }

      sources.add(resolved.source);
      sourceToPlaylistIndex.add(playlistIdx);

      if (includeThaiTranslation) {
        final thaiUrl = getUmarThaiVerseAudioUrl(surahNumber, verseNumber);
        if (thaiUrl != null) {
          sources.add(
            AudioSource.uri(
              Uri.parse(thaiUrl),
              tag: MediaItem(
                id: '${verse.verseKey}_thai_umar',
                album: 'Thai Translation · $umarThaiGroupLabel',
                title:
                    'Surah ${verse.surahId} - Verse ${verse.verseId} ($umarThaiReciterNameTh)',
                artist: umarThaiReciterNameTh,
                artUri: defaultArtUri,
              ),
            ),
          );
          sourceToPlaylistIndex.add(playlistIdx);
        }
      }
    }
    return (
      sources: sources,
      sourceToPlaylistIndex: sourceToPlaylistIndex,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _playerStateSubscription?.cancel();
    _currentIndexSubscription?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }
}
