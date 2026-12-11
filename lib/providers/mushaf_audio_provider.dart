import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:audio_service/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/audio/umar_thai_audio.dart';
import '../data/quran_foundation_repository.dart';
import '../models/mushaf_models.dart';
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
  bool get hasNextVerse =>
      (_playlistIndex >= 0 && _playlistIndex + 1 < _playlist.length) ||
      _isContinuous;
  double get volume => _volume;
  String? get currentVerseKey => _currentVerseKey;
  int? get currentPageNumber => _currentPageNumber;
  int? get mushafId => _mushafId;
  bool get isContinuous => _isContinuous;
  List<MushafVerse> get playlist => _playlist;
  int get playlistIndex => _playlistIndex;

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
    if (_isContinuous && !_isTransitioningPage) {
      _isTransitioningPage = true;
      _loadAndPlayNextPage().whenComplete(() {
        _isTransitioningPage = false;
      });
    } else if (!_isContinuous) {
      stop();
    }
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

    _isPreparingPlayback = true;
    _mushafId = mushafId;
    _currentPageNumber = pageNumber;
    _playlist = List.from(verses);
    _playlistIndex = startVerseIndex.clamp(0, verses.length - 1);
    _isContinuous = true;
    _prependBismillah = true;
    _includeThaiTranslation = true;
    _currentVerseKey = _playlist[_playlistIndex].verseKey;
    _isLoading = true;
    notifyListeners();

    await _stopForRestart();
    await _loadAndPlayPlaylist(_playlistIndex);
  }

  Future<void> playVerse({
    required int mushafId,
    required int pageNumber,
    required String verseKey,
    required List<MushafVerse> pageVerses,
    bool continuous = true,
  }) async {
    _isPreparingPlayback = true;
    _mushafId = mushafId;
    _currentPageNumber = pageNumber;
    _playlist = List.from(pageVerses);
    _isContinuous = continuous;
    _prependBismillah = true;
    _includeThaiTranslation = true;

    final index = _playlist.indexWhere((v) => v.verseKey == verseKey);
    final startIndex = index != -1 ? index : 0;
    _playlistIndex = startIndex;
    _currentVerseKey = _playlist[_playlistIndex].verseKey;
    _isLoading = true;
    notifyListeners();

    await _stopForRestart();
    await _loadAndPlayPlaylist(startIndex);
  }

  Future<void> playSurahVerses({
    required List<MushafVerse> verses,
    int startIndex = 0,
  }) async {
    if (verses.isEmpty) return;

    _isPreparingPlayback = true;
    _isContinuous = false;
    _prependBismillah = true;
    _includeThaiTranslation = true;
    _currentPageNumber = null;
    _mushafId = null;
    _playlist = List.from(verses);
    _playlistIndex = startIndex.clamp(0, verses.length - 1);
    _currentVerseKey = _playlist[_playlistIndex].verseKey;
    _isLoading = true;
    notifyListeners();

    await _stopForRestart();
    await _loadAndPlayPlaylist(_playlistIndex);
  }

  Future<void> playSingleIndependentVerse(String verseKey) async {
    _isPreparingPlayback = true;
    _isContinuous = false;
    _prependBismillah = true;
    _includeThaiTranslation = true;
    _currentPageNumber = null;
    _mushafId = null;

    final parts = verseKey.split(':');
    final surahId = parts[0];
    final verseId = parts.length > 1 ? parts[1] : '1';

    final verse = MushafVerse(
      verseKey: verseKey,
      surahId: surahId,
      verseId: verseId,
      words: [],
    );
    _playlist = [verse];
    _playlistIndex = 0;
    _currentVerseKey = verseKey;
    _isLoading = true;
    notifyListeners();

    await _stopForRestart();
    await _loadAndPlayPlaylist(_playlistIndex);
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
        words: [],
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
    _isContinuous = false;
    _prependBismillah = false;
    _includeThaiTranslation = false;
    _currentPageNumber = null;
    _mushafId = null;
    _playlist = expanded;
    _playlistIndex = 0;
    _currentVerseKey = _playlist[0].verseKey;
    _isLoading = true;
    notifyListeners();

    await _stopForRestart();
    await _loadAndPlayPlaylist(0);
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
    await _audioPlayer.stop();
    _isPlaying = false;
    _isLoading = false;
    _currentVerseKey = null;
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
    } else if (_isContinuous) {
      await _loadAndPlayNextPage();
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

      // Enforce current volume on the newly set audio sources
      await _audioPlayer.setVolume(_volume);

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
      _playlist = List.from(prevPageData.verses);
      _playlistIndex = _playlist.length - 1;
      _currentVerseKey = _playlist[_playlistIndex].verseKey;
      await _loadAndPlayPlaylist(_playlistIndex);
    } catch (e) {
      debugPrint('Failed to load previous page: $e');
      await stop();
    }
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
