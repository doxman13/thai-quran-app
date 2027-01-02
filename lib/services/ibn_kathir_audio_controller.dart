import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/audio/umar_thai_audio.dart';
import '../data/offline_surah_names.dart';
import 'tafsir_book_audio_service.dart';
import 'tafsir_book_sync_service.dart';

enum TafsirAudioPhase { idle, ayahAr, ayahUmar, tafsir }

class TafsirActiveTrack {
  final int surahId;
  final String passageKey;
  final String verseRange;
  final int startAyah;
  final List<String> verses;

  const TafsirActiveTrack({
    required this.surahId,
    required this.passageKey,
    required this.verseRange,
    required this.startAyah,
    required this.verses,
  });

  List<int> get ayahNumbers {
    final out = <int>[];
    for (final v in verses) {
      final parts = v.split(':');
      final n = int.tryParse(parts.length > 1 ? parts[1] : parts[0]);
      if (n != null && n > 0) out.add(n);
    }
    return out;
  }
}

/// App-wide background-capable Tafsir Ibn Kathir (`169`) audiobook controller.
/// Streams directly from Cloudflare R2 on demand (`กอรี → อุมัร → อิบนุกะษีร`),
/// emits live `.sync.json` `block_id` highlights, and syncs resume position +
/// completion into [TafsirBookSyncService].
class IbnKathirAudioController extends ChangeNotifier {
  static const String _umarPrefKey = 'iqra_tafsir_169_umar_v1';

  final TafsirBookAudioService _audioService = TafsirBookAudioService.instance;
  final AudioPlayer _player = AudioPlayer();

  TafsirBookSyncService? _syncService;
  TafsirAudioManifest? _manifest;
  TafsirSyncData? _syncData;
  TafsirActiveTrack? _track;

  TafsirAudioPhase _phase = TafsirAudioPhase.idle;
  int _ayahIndex = 0;
  bool _isPlaying = false;
  bool _isBuffering = false;
  double _currentTime = 0.0;
  double _duration = 0.0;
  String? _activeBlockId;
  String? _activeAyahKey;
  String _activeCaption = '';
  String? _errorMessage;
  bool _followEnabled = true;
  bool _includeUmarThai = true;
  int? _sleepMinutes; // null = off, -1 = end of passage, >0 = minutes
  int? _sleepRemainingSec;
  String? _autoCompletedKey;
  double _lastSavedSec = 0.0;
  bool _disposed = false;

  Future<void> Function(TafsirActiveTrack finished)? onPassageEnded;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  Timer? _sleepTimer;

  final ValueNotifier<double> positionNotifier = ValueNotifier<double>(0.0);

  TafsirAudioManifest? get manifest => _manifest;
  TafsirSyncData? get syncData => _syncData;
  TafsirActiveTrack? get track => _track;
  TafsirAudioPhase get phase => _phase;
  int get ayahIndex => _ayahIndex;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  double get currentTime => _currentTime;
  double get duration =>
      _duration > 0 ? _duration : (_syncData?.durationSec ?? 0.0);
  String? get activeBlockId => _activeBlockId;
  String? get activeAyahKey => _activeAyahKey;
  String get activeCaption => _activeCaption;
  String? get errorMessage => _errorMessage;
  bool get followEnabled => _followEnabled;
  bool get includeUmarThai => _includeUmarThai;
  int? get sleepMinutes => _sleepMinutes;
  int? get sleepRemainingSec => _sleepRemainingSec;
  double get speed => _syncService?.state.audioSpeed ?? 1.0;
  String get qariId =>
      _syncService?.state.audioQariId ?? 'MaherAlMuaiqly128kbps';
  String get playMode =>
      _syncService?.state.audioPlayMode ?? 'interleaved_ayah';

  Map<String, double> get blockStartTimes =>
      buildBlockStartTimeMap(_syncData?.segments ?? const <TafsirSyncSegment>[]);

  ({double start, double end})? blockTimeSpan(String blockId) {
    final segs = _syncData?.segments;
    if (segs == null || segs.isEmpty) return null;
    double? minStart;
    double? maxEnd;
    for (final s in segs) {
      if (s.blockId == blockId && s.end > s.start) {
        if (minStart == null || s.start < minStart) minStart = s.start;
        if (maxEnd == null || s.end > maxEnd) maxEnd = s.end;
      }
    }
    if (minStart == null || maxEnd == null || maxEnd <= minStart) return null;
    return (start: minStart, end: maxEnd);
  }

  bool hasAudioForPassage(int surahId, String passageKey) {
    if (!kEnableIbnKathirBookAudio) return false;
    return _manifest?.passages.containsKey(passageKey) ?? false;
  }

  IbnKathirAudioController() {
    _loadUmarPref();
    _posSub = _player.positionStream.listen(_handlePosition);
    _durSub = _player.durationStream.listen((d) {
      if (_phase == TafsirAudioPhase.tafsir && d != null && d.inMilliseconds > 0) {
        _duration = d.inMilliseconds / 1000.0;
        notifyListeners();
      }
    });
    _stateSub = _player.playerStateStream.listen(_handlePlayerState);
  }

  void attachSyncService(TafsirBookSyncService sync) {
    _syncService = sync;
  }

  Future<void> _loadUmarPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_umarPrefKey);
      if (saved != null) {
        _includeUmarThai = saved;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> ensureManifestLoaded() async {
    if (!kEnableIbnKathirBookAudio) return;
    final m = await _audioService.fetchManifest();
    if (m != null) {
      _manifest = m;
      notifyListeners();
    }
  }

  void setFollowEnabled(bool value) {
    if (_followEnabled == value) return;
    _followEnabled = value;
    notifyListeners();
  }

  Future<void> setIncludeUmarThai(bool value) async {
    _includeUmarThai = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_umarPrefKey, value);
    } catch (_) {}
  }

  Future<void> setSpeed(double value) async {
    _syncService?.updateState(audioSpeed: value);
    if (_phase == TafsirAudioPhase.tafsir || _phase == TafsirAudioPhase.ayahUmar) {
      await _player.setSpeed(value);
    }
    notifyListeners();
  }

  void setQari(String nextQariId) {
    _syncService?.updateState(audioQariId: nextQariId);
    final t = _track;
    if (t != null && _phase == TafsirAudioPhase.ayahAr && _isPlaying) {
      unawaited(_startAyahForTrack(t, _ayahIndex, qariOverride: nextQariId));
    }
    notifyListeners();
  }

  void setPlayMode(String mode) {
    _syncService?.updateState(audioPlayMode: mode);
    notifyListeners();
  }

  void setSleepTimer(int? option) {
    _sleepTimer?.cancel();
    _sleepMinutes = option;
    if (option != null && option > 0) {
      _sleepRemainingSec = option * 60;
      _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!_isPlaying) return;
        final rem = (_sleepRemainingSec ?? 0) - 1;
        if (rem <= 0) {
          _sleepTimer?.cancel();
          _sleepMinutes = null;
          _sleepRemainingSec = null;
          unawaited(pause());
        } else {
          _sleepRemainingSec = rem;
          notifyListeners();
        }
      });
    } else {
      _sleepRemainingSec = null;
    }
    notifyListeners();
  }

  MediaItem _mediaItemFor(TafsirActiveTrack t, String subtitle) {
    final surahTh =
        offlineSurahNamesTh[t.surahId.toString()] ?? 'ซูเราะฮฺ ${t.surahId}';
    return MediaItem(
      id: 'tafsir_169_${t.passageKey}_$_phase',
      album: 'ตัฟซีร อิบนุ กะษีร · quran-th.com',
      title: '$surahTh (${t.verseRange})',
      artist: subtitle,
    );
  }

  Future<void> playTrack(
    TafsirActiveTrack nextTrack, {
    double? startSec,
    bool skipAyahIntro = false,
  }) async {
    if (!kEnableIbnKathirBookAudio) return;
    if (_manifest == null) {
      await ensureManifestLoaded();
    }
    if (!hasAudioForPassage(nextTrack.surahId, nextTrack.passageKey)) return;

    final saved = _syncService?.state;
    final resumeSec = startSec ??
        ((saved?.audioPassageKey == nextTrack.passageKey &&
                (saved?.audioPositionSec ?? 0) > 2)
            ? saved!.audioPositionSec
            : 0.0);

    _track = nextTrack;
    _activeCaption = '';
    _activeBlockId = null;
    _errorMessage = null;
    _lastSavedSec = resumeSec;
    _autoCompletedKey = null;
    notifyListeners();

    final entry = _manifest?.passages[nextTrack.passageKey];
    unawaited(
      _audioService
          .fetchSyncData(
            nextTrack.surahId,
            nextTrack.passageKey,
            syncMd5: entry?.syncMd5,
          )
          .then((sync) {
        if (_track?.passageKey == nextTrack.passageKey && sync != null) {
          _syncData = sync;
          if (sync.durationSec > 0 && _duration <= 0) {
            _duration = sync.durationSec;
          }
          notifyListeners();
        }
      }),
    );

    final nums = nextTrack.ayahNumbers;
    if (playMode == 'interleaved_ayah' &&
        !skipAyahIntro &&
        resumeSec <= 0 &&
        nums.isNotEmpty) {
      await _startAyahForTrack(nextTrack, 0);
    } else {
      await _startTafsirForTrack(nextTrack, resumeSec);
    }
  }

  Future<void> skipToTafsir() async {
    final t = _track;
    if (t == null) return;
    await _startTafsirForTrack(t, 0.0);
  }

  Future<void> playFromBlock(TafsirActiveTrack target, String blockId) async {
    if (!hasAudioForPassage(target.surahId, target.passageKey)) return;
    _followEnabled = true;
    if (_track?.passageKey == target.passageKey && _syncData != null) {
      final sec = buildBlockStartTimeMap(_syncData!.segments)[blockId] ?? 0.0;
      await _startTafsirForTrack(target, sec);
      return;
    }
    final entry = _manifest?.passages[target.passageKey];
    final sync = await _audioService.fetchSyncData(
      target.surahId,
      target.passageKey,
      syncMd5: entry?.syncMd5,
    );
    _syncData = sync;
    final sec = sync != null
        ? (buildBlockStartTimeMap(sync.segments)[blockId] ?? 0.0)
        : 0.0;
    await playTrack(target, startSec: sec, skipAyahIntro: true);
  }

  Future<void> _startAyahForTrack(
    TafsirActiveTrack t,
    int idx, {
    String? qariOverride,
  }) async {
    final nums = t.ayahNumbers;
    if (idx < 0 || idx >= nums.length) {
      await _startTafsirForTrack(t, 0.0);
      return;
    }
    final ayahNum = nums[idx];
    final url = _audioService.getEveryAyahUrl(
      qariOverride ?? qariId,
      t.surahId,
      ayahNum,
    );
    _phase = TafsirAudioPhase.ayahAr;
    _ayahIndex = idx;
    _activeBlockId = null;
    _activeAyahKey = '${t.surahId}:$ayahNum';
    _activeCaption = '';
    notifyListeners();
    try {
      await _player.setSpeed(1.0);
      await _player.setAudioSource(
        AudioSource.uri(
          Uri.parse(url),
          tag: _mediaItemFor(t, 'กอรี · อายะฮฺ ${t.surahId}:$ayahNum'),
        ),
      );
      await _player.play();
    } catch (err) {
      debugPrint('IbnKathirAudioController._startAyahForTrack failed: $err');
      if (_includeUmarThai) {
        await _startUmarForTrack(t, idx);
      } else if (idx + 1 < nums.length) {
        await _startAyahForTrack(t, idx + 1);
      } else {
        await _startTafsirForTrack(t, 0.0);
      }
    }
  }

  Future<void> _startUmarForTrack(TafsirActiveTrack t, int idx) async {
    final nums = t.ayahNumbers;
    if (idx < 0 || idx >= nums.length) {
      await _startTafsirForTrack(t, 0.0);
      return;
    }
    final ayahNum = nums[idx];
    final umarUrl = getUmarThaiVerseAudioUrl(t.surahId, ayahNum);
    if (umarUrl == null) {
      if (idx + 1 < nums.length) {
        await _startAyahForTrack(t, idx + 1);
      } else {
        await _startTafsirForTrack(t, 0.0);
      }
      return;
    }
    _phase = TafsirAudioPhase.ayahUmar;
    _ayahIndex = idx;
    _activeBlockId = null;
    _activeAyahKey = '${t.surahId}:$ayahNum';
    _activeCaption = '';
    notifyListeners();
    try {
      await _player.setSpeed(speed);
      await _player.setAudioSource(
        AudioSource.uri(
          Uri.parse(umarUrl),
          tag: _mediaItemFor(t, 'คุณอุมัร · อายะฮฺ ${t.surahId}:$ayahNum'),
        ),
      );
      await _player.play();
    } catch (err) {
      debugPrint('IbnKathirAudioController._startUmarForTrack failed: $err');
      if (idx + 1 < nums.length) {
        await _startAyahForTrack(t, idx + 1);
      } else {
        await _startTafsirForTrack(t, 0.0);
      }
    }
  }

  Future<void> _startTafsirForTrack(TafsirActiveTrack t, double startSec) async {
    final url = _audioService.getTafsirAudioUrl(t.surahId, t.passageKey);
    _phase = TafsirAudioPhase.tafsir;
    _activeAyahKey = null;
    _errorMessage = null;
    _currentTime = startSec;
    notifyListeners();
    try {
      await _player.setSpeed(speed);
      await _player
          .setAudioSource(
            AudioSource.uri(
              Uri.parse(url),
              tag: _mediaItemFor(t, 'ตัฟซีร อิบนุ กะษีร'),
            ),
            initialPosition: startSec > 0
                ? Duration(milliseconds: (startSec * 1000).round())
                : null,
          )
          .timeout(const Duration(seconds: 12));
      await _player.play();
    } catch (err) {
      debugPrint('IbnKathirAudioController._startTafsirForTrack failed: $err');
      _isBuffering = false;
      _isPlaying = false;
      _errorMessage = 'offline';
      notifyListeners();
    }
  }

  Future<void> togglePlayPause() async {
    final t = _track;
    if (t == null) return;
    if (_isPlaying) {
      await pause();
    } else if (_errorMessage != null) {
      await _startTafsirForTrack(t, _currentTime);
    } else if (_phase == TafsirAudioPhase.idle) {
      await playTrack(t);
    } else {
      await _player.play();
    }
  }

  Future<void> pause() async {
    await _player.pause();
    final t = _track;
    if (t != null && _phase == TafsirAudioPhase.tafsir && _currentTime > 0) {
      _syncService?.updateState(
        audioSurahId: t.surahId,
        audioPassageKey: t.passageKey,
        audioPositionSec: _currentTime,
        debounce: const Duration(milliseconds: 250),
      );
    }
  }

  Future<void> stopPlayback() async {
    final t = _track;
    if (t != null && _phase == TafsirAudioPhase.tafsir && _currentTime > 0) {
      _syncService?.updateState(
        audioSurahId: t.surahId,
        audioPassageKey: t.passageKey,
        audioPositionSec: _currentTime,
        debounce: const Duration(milliseconds: 100),
      );
    }
    _sleepTimer?.cancel();
    _sleepMinutes = null;
    _sleepRemainingSec = null;
    await _player.stop();
    _isPlaying = false;
    _isBuffering = false;
    _phase = TafsirAudioPhase.idle;
    _activeBlockId = null;
    _activeAyahKey = null;
    _activeCaption = '';
    _errorMessage = null;
    positionNotifier.value = _currentTime;
    notifyListeners();
  }

  Future<void> seekTo(double seconds) async {
    if (_phase != TafsirAudioPhase.tafsir) return;
    final maxDur = duration > 0 ? duration : seconds;
    final clamped = seconds.clamp(0.0, maxDur);
    _currentTime = clamped;
    positionNotifier.value = clamped;
    await _player.seek(Duration(milliseconds: (clamped * 1000).round()));
    notifyListeners();
  }

  Future<void> seekBy(double deltaSeconds) async {
    await seekTo(_currentTime + deltaSeconds);
  }

  void _handlePosition(Duration pos) {
    if (_phase != TafsirAudioPhase.tafsir || _track == null) return;
    final t = _track!;
    final sec = pos.inMilliseconds / 1000.0;
    _currentTime = sec;
    positionNotifier.value = sec;

    final sync = _syncData;
    var changed = false;
    if (sync != null && sync.segments.isNotEmpty) {
      final seg = findActiveSyncSegment(sync.segments, sec);
      final bid = seg?.blockId;
      if (bid != _activeBlockId) {
        _activeBlockId = bid;
        changed = true;
      }
      if (seg != null && seg.text.isNotEmpty && seg.text != _activeCaption) {
        _activeCaption = seg.text;
        changed = true;
      }
    }

    if ((sec - _lastSavedSec).abs() >= 8.0) {
      _lastSavedSec = sec;
      _syncService?.updateState(
        audioSurahId: t.surahId,
        audioPassageKey: t.passageKey,
        audioPositionSec: sec,
      );
    }

    final total = duration;
    if (_autoCompletedKey != t.passageKey && total > 10 && sec / total >= 0.9) {
      _autoCompletedKey = t.passageKey;
      unawaited(
        _syncService?.markPassageCompleted(
          passageKey: t.passageKey,
          surahId: t.surahId,
          verseRange: t.verseRange,
          completedVia: 'audio',
        ),
      );
    }

    if (changed) {
      notifyListeners();
    }
  }

  void _handlePlayerState(PlayerState ps) {
    final nextPlaying = ps.playing;
    final nextBuffering = ps.processingState == ProcessingState.loading ||
        ps.processingState == ProcessingState.buffering;
    if (nextPlaying != _isPlaying || nextBuffering != _isBuffering) {
      _isPlaying = nextPlaying;
      _isBuffering = nextBuffering;
      notifyListeners();
    }
    if (ps.processingState == ProcessingState.completed) {
      unawaited(_handleCompleted());
    }
  }

  Future<void> _handleCompleted() async {
    final t = _track;
    if (t == null) return;
    final nums = t.ayahNumbers;
    if (_phase == TafsirAudioPhase.ayahAr) {
      if (_includeUmarThai) {
        await _startUmarForTrack(t, _ayahIndex);
      } else if (_ayahIndex + 1 < nums.length) {
        await _startAyahForTrack(t, _ayahIndex + 1);
      } else {
        await _startTafsirForTrack(t, 0.0);
      }
      return;
    }
    if (_phase == TafsirAudioPhase.ayahUmar) {
      if (_ayahIndex + 1 < nums.length) {
        await _startAyahForTrack(t, _ayahIndex + 1);
      } else {
        await _startTafsirForTrack(t, 0.0);
      }
      return;
    }

    // Tafsir passage finished
    _activeBlockId = null;
    if (_autoCompletedKey != t.passageKey) {
      _autoCompletedKey = t.passageKey;
      await _syncService?.markPassageCompleted(
        passageKey: t.passageKey,
        surahId: t.surahId,
        verseRange: t.verseRange,
        completedVia: 'audio',
      );
    }
    _syncService?.updateState(
      audioSurahId: t.surahId,
      audioPassageKey: t.passageKey,
      audioPositionSec: 0.0,
      debounce: const Duration(milliseconds: 250),
    );
    if (_sleepMinutes == -1) {
      _sleepMinutes = null;
      await stopPlayback();
      return;
    }
    if (onPassageEnded != null) {
      await onPassageEnded!(t);
    } else {
      await stopPlayback();
    }
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sleepTimer?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    positionNotifier.dispose();
    _player.dispose();
    super.dispose();
  }
}
