import 'dart:async';
import 'package:flutter/widgets.dart';
import '../models/recitation_event.dart';
import '../services/recitation_engine.dart';

class RecitationTrackerProvider extends ChangeNotifier with WidgetsBindingObserver {
  final RecitationEngine _engine = RecitationEngine();

  RecitationTrackerProvider() {
    WidgetsBinding.instance.addObserver(this);
  }

  RecitationStatus _status = RecitationStatus.idle;
  double _audioLevel = 0.0;
  int _currentExpectedAyah = 1;
  int? _lastMatchedAyah;
  int? _skippedFromAyah;
  int? _skippedToAyah;
  String? _lastRecognizedText;
  String? _errorMessage;
  bool _isInitializing = false;
  bool _isStartingMic = false;
  bool _isVoiceTrackingEnabled = true;
  RecitationSensitivity _sensitivity = RecitationSensitivity.balanced;
  bool _adaptiveNoise = true;
  bool _bufferAutoCleared = false;

  Timer? _inactivityTimer;
  Timer? _autoClearNoticeTimer;
  bool _isDisposed = false;
  static const Duration _inactivityDuration = Duration(minutes: 1);
  static const Duration _autoClearNoticeDuration = Duration(seconds: 4);

  // External UI callbacks
  void Function(int ayah)? _onVerseMatchedCallback;
  void Function(int expectedAyah, int jumpedToAyah)? _onVerseSkippedCallback;
  void Function(RecitationWordProgressEvent event)? _onWordProgressCallback;

  // Per-verse word-level highlights & mistake tracking
  final Map<String, Set<int>> _matchedWordsByVerse = {};
  final Map<String, Set<int>> _flaggedWordsByVerse = {};
  final Map<String, Set<int>> _hintedWordsByVerse = {};
  final Map<String, int> _tilawaTotalWordsByVerse = {};
  int? _activeTrackingSurah;

  @visibleForTesting
  int? get activeTrackingSurahForTest => _activeTrackingSurah;

  int? get activeTrackingSurah => _activeTrackingSurah;

  /// Returns the 1-based word position currently expected/active for [surah]:[ayah].
  int getActiveWordPosition1Based(int surah, int ayah, {int? maxWordPosition}) {
    final key = '$surah:$ayah';
    final matched = _matchedWordsByVerse[key];
    int pos = 1;
    if (matched != null && matched.isNotEmpty) {
      final highestMatched0 = matched.reduce((a, b) => a > b ? a : b);
      pos = highestMatched0 + 2;
    } else {
      final hinted = _hintedWordsByVerse[key];
      if (hinted != null && hinted.isNotEmpty) {
        pos = hinted.reduce((a, b) => a > b ? a : b) + 1;
      }
    }
    if (maxWordPosition != null && maxWordPosition > 0) {
      pos = pos.clamp(1, maxWordPosition);
    }
    return pos;
  }

  RecitationStatus get status => _status;
  double get audioLevel => _audioLevel;
  int get currentExpectedAyah => _currentExpectedAyah;
  int? get lastMatchedAyah => _lastMatchedAyah;
  int? get skippedFromAyah => _skippedFromAyah;
  int? get skippedToAyah => _skippedToAyah;
  String? get lastRecognizedText => _lastRecognizedText;
  String? get errorMessage => _errorMessage;
  bool get isEngineReady => _engine.isInitialized;
  bool get isListening => _engine.isListening;
  bool get isInitializing => _isInitializing;
  bool get isStartingMic => _isStartingMic;
  bool get isVoiceTrackingEnabled => _isVoiceTrackingEnabled;
  RecitationSensitivity get sensitivity => _sensitivity;
  bool get adaptiveNoise => _adaptiveNoise;
  bool get showAutoClearNotice => _bufferAutoCleared;

  Set<int>? getMatchedWordsForVerse(int surah, int ayah) =>
      _matchedWordsByVerse['$surah:$ayah'];

  Set<int>? getFlaggedWordsForVerse(int surah, int ayah) =>
      _flaggedWordsByVerse['$surah:$ayah'];

  Set<int>? getHintedWordsForVerse(int surah, int ayah) =>
      _hintedWordsByVerse['$surah:$ayah'];

  int? getTilawaTotalWordsForVerse(int surah, int ayah) =>
      _tilawaTotalWordsByVerse['$surah:$ayah'];

  int? getWordCountForVerse(int surah, int ayah) =>
      _tilawaTotalWordsByVerse['$surah:$ayah'] ?? _engine.getWordCount(surah, ayah);

  bool get hasAnyWordHighlights =>
      _matchedWordsByVerse.values.any((s) => s.isNotEmpty) ||
      _flaggedWordsByVerse.values.any((s) => s.isNotEmpty) ||
      _hintedWordsByVerse.values.any((s) => s.isNotEmpty);

  int? hintNextWord(int surah, int ayah, {int? totalWords}) {
    final key = '$surah:$ayah';
    final count = totalWords ?? getWordCountForVerse(surah, ayah);
    if (count != null && count > 0) {
      _tilawaTotalWordsByVerse[key] = count;
    }
    final limit = count ?? 100;
    final matched = _matchedWordsByVerse[key] ?? const <int>{};
    final flagged = _flaggedWordsByVerse[key] ?? const <int>{};
    final hinted = _hintedWordsByVerse[key] ?? const <int>{};
    for (int w = 0; w < limit; w++) {
      if (!matched.contains(w) && !flagged.contains(w) && !hinted.contains(w)) {
        _hintedWordsByVerse.putIfAbsent(key, () => <int>{}).add(w);
        notifyListeners();
        return w;
      }
    }
    return null;
  }

  void revealAndFlagUnmatchedWords(int surah, int ayah, {int? totalWords}) {
    final key = '$surah:$ayah';
    final count = totalWords ?? getWordCountForVerse(surah, ayah) ?? 0;
    if (count > 0) {
      _tilawaTotalWordsByVerse[key] = count;
    }
    final matched = _matchedWordsByVerse[key] ?? const <int>{};
    final flagged = _flaggedWordsByVerse.putIfAbsent(key, () => <int>{});
    if (count > 0) {
      for (int w = 0; w < count; w++) {
        if (!matched.contains(w)) {
          flagged.add(w);
        }
      }
    } else if (matched.isEmpty) {
      flagged.add(0);
    }
    _hintedWordsByVerse.remove(key);
    notifyListeners();
  }

  void clearWordHighlights({int? surah, int? ayah}) {
    if (surah != null && ayah != null) {
      final key = '$surah:$ayah';
      _matchedWordsByVerse.remove(key);
      _flaggedWordsByVerse.remove(key);
      _hintedWordsByVerse.remove(key);
    } else if (surah != null) {
      final prefix = '$surah:';
      _matchedWordsByVerse.removeWhere((k, _) => k.startsWith(prefix));
      _flaggedWordsByVerse.removeWhere((k, _) => k.startsWith(prefix));
      _hintedWordsByVerse.removeWhere((k, _) => k.startsWith(prefix));
    } else {
      _matchedWordsByVerse.clear();
      _flaggedWordsByVerse.clear();
      _hintedWordsByVerse.clear();
    }
    notifyListeners();
  }

  void clearWordHighlightsForKeys(Iterable<String> verseKeys) {
    bool changed = false;
    for (final key in verseKeys) {
      if (_matchedWordsByVerse.remove(key) != null) changed = true;
      if (_flaggedWordsByVerse.remove(key) != null) changed = true;
      if (_hintedWordsByVerse.remove(key) != null) changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  void flagVerseWords(
    int surah,
    int ayah,
    Iterable<int> wordIndices0, {
    int? totalWords,
  }) {
    final key = '$surah:$ayah';
    _flaggedWordsByVerse.putIfAbsent(key, () => <int>{}).addAll(wordIndices0);
    if (totalWords != null && totalWords > 0) {
      _tilawaTotalWordsByVerse[key] = totalWords;
    }
    notifyListeners();
  }

  void _dismissAutoClearNotice() {
    _autoClearNoticeTimer?.cancel();
    _autoClearNoticeTimer = null;
    _bufferAutoCleared = false;
  }

  void _showAutoClearNotice() {
    _autoClearNoticeTimer?.cancel();
    _bufferAutoCleared = true;
    _autoClearNoticeTimer = Timer(_autoClearNoticeDuration, () {
      _autoClearNoticeTimer = null;
      _bufferAutoCleared = false;
      notifyListeners();
    });
  }

  void setSensitivity(RecitationSensitivity sensitivity) {
    if (_sensitivity == sensitivity) return;
    _sensitivity = sensitivity;
    _engine.setSensitivity(sensitivity);
    notifyListeners();
  }

  void setAdaptiveNoise(bool enabled) {
    _adaptiveNoise = true;
    _engine.setAdaptiveNoise(true);
    notifyListeners();
  }

  void toggleVoiceTracking(bool enabled) {
    _isVoiceTrackingEnabled = enabled;
    if (!enabled && isListening) {
      stopTracking();
    }
    notifyListeners();
  }

  /// Initializes ONNX model and token dictionary in the background.
  Future<void> initializeEngine() async {
    if (_engine.isInitialized || _isInitializing) return;
    _isInitializing = true;
    notifyListeners();

    try {
      await _engine.initialize();
    } catch (e) {
      _errorMessage = 'Failed to initialize recitation model: $e';
    } finally {
      _isInitializing = false;
      notifyListeners();
    }
  }

  /// Starts real-time recitation tracking for a session.
  Future<void> startTracking({
    required int surah,
    required int startAyah,
    required int endAyah,
    int? initialExpectedAyah,
    RecitationSensitivity? sensitivity,
    bool? adaptiveNoise,
    bool preserveHighlights = false,
    void Function(int ayah)? onVerseMatched,
    void Function(int expectedAyah, int jumpedToAyah)? onVerseSkipped,
    void Function(RecitationWordProgressEvent event)? onWordProgress,
  }) async {
    if (sensitivity != null) {
      _sensitivity = sensitivity;
      _engine.setSensitivity(sensitivity);
    }
    _adaptiveNoise = true;
    _engine.setAdaptiveNoise(true);
    _onVerseMatchedCallback = onVerseMatched;
    _onVerseSkippedCallback = onVerseSkipped;
    _onWordProgressCallback = onWordProgress;
    final effectiveExpected = initialExpectedAyah ?? startAyah;
    final isResumingSameSurah =
        _activeTrackingSurah == surah &&
        initialExpectedAyah != null &&
        initialExpectedAyah > startAyah;
    if (!isResumingSameSurah && !preserveHighlights) {
      _matchedWordsByVerse.clear();
      _flaggedWordsByVerse.clear();
      _hintedWordsByVerse.clear();
    }
    _activeTrackingSurah = surah;
    _currentExpectedAyah = effectiveExpected;
    _skippedFromAyah = null;
    _skippedToAyah = null;
    _errorMessage = null;
    _dismissAutoClearNotice();

    if (_isStartingMic) return;
    _isStartingMic = true;
    notifyListeners();

    try {
      if (!_engine.isInitialized) {
        _isInitializing = true;
        notifyListeners();
      }

      await _engine.startListening(
        surah: surah,
        startAyah: startAyah,
        endAyah: endAyah,
        initialExpectedAyah: effectiveExpected,
        adaptiveNoise: true,
        onEvent: _handleEngineEvent,
      );
      _startInactivityTimer();
    } catch (e) {
      _errorMessage = 'Failed to start tracking: $e';
      rethrow;
    } finally {
      _isInitializing = false;
      _isStartingMic = false;
      notifyListeners();
    }
  }

  void _startInactivityTimer() {
    _inactivityTimer?.cancel();
    _inactivityTimer = Timer(_inactivityDuration, _handleInactivityTimeout);
  }

  void _cancelInactivityTimer() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
  }

  void _handleInactivityTimeout() {
    if (isListening) {
      stopTracking();
      _errorMessage = 'Voice tracking paused (1 minute inactivity)';
      notifyListeners();
    }
  }

  /// Stops tracking.
  Future<void> stopTracking() async {
    _cancelInactivityTimer();
    _dismissAutoClearNotice();
    await _engine.stopListening();
    if (_isDisposed) return;
    _status = RecitationStatus.idle;
    _audioLevel = 0.0;
    notifyListeners();
  }

  /// Synchronizes expected Ayah when user navigates manually.
  void setExpectedAyah(int ayah) {
    _currentExpectedAyah = ayah;
    _engine.setExpectedAyah(ayah);
    if (isListening) _startInactivityTimer();
    _dismissAutoClearNotice();
    notifyListeners();
  }

  /// Updates active range for progressive tracking.
  void updateActiveRange({int? surah, required int startAyah, required int endAyah, int? initialExpectedAyah}) {
    final effectiveExpected = initialExpectedAyah ?? startAyah;
    if (surah != null) {
      _activeTrackingSurah = surah;
    }
    _currentExpectedAyah = effectiveExpected;
    _engine.updateRange(surah: surah, startAyah: startAyah, endAyah: endAyah, initialExpectedAyah: effectiveExpected);
    if (isListening) _startInactivityTimer();
    _dismissAutoClearNotice();
    notifyListeners();
  }

  /// Dismisses an active skip or error alert banner in UI, ensuring the engine stays on the expected verse.
  void dismissSkipAlert() {
    if (_skippedFromAyah != null) {
      _currentExpectedAyah = _skippedFromAyah!;
      _engine.setExpectedAyah(_skippedFromAyah!);
    }
    _skippedFromAyah = null;
    _skippedToAyah = null;
    _errorMessage = null;
    if (isListening) _startInactivityTimer();
    _dismissAutoClearNotice();
    notifyListeners();
  }

  /// Explicitly retries / stays on a specific verse.
  void retryVerse(int ayah) {
    _currentExpectedAyah = ayah;
    _lastRecognizedText = null;
    _engine.setExpectedAyah(ayah);
    _skippedFromAyah = null;
    _skippedToAyah = null;
    _errorMessage = null;
    if (isListening) _startInactivityTimer();
    _dismissAutoClearNotice();
    notifyListeners();
  }

  /// Accepts a detected skip, revealing the jumped verse and advancing expected ayah past it.
  void acceptSkip() {
    if (_skippedToAyah != null) {
      final jumpedAyah = _skippedToAyah!;
      _lastMatchedAyah = jumpedAyah;
      _currentExpectedAyah = jumpedAyah + 1;
      _engine.setExpectedAyah(jumpedAyah + 1);
      final callback = _onVerseMatchedCallback;
      _skippedFromAyah = null;
      _skippedToAyah = null;
      _errorMessage = null;
      if (isListening) _startInactivityTimer();
      _dismissAutoClearNotice();
      notifyListeners();
      callback?.call(jumpedAyah);
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @visibleForTesting
  void handleEngineEventForTest(RecitationEvent event) =>
      _handleEngineEvent(event);

  void _handleEngineEvent(RecitationEvent event) {
    if (event is RecitationStatusEvent) {
      _status = event.status;
      _audioLevel = event.audioLevel;
      _currentExpectedAyah = event.currentExpectedAyah;
      if (event.partialTranscript != null && event.partialTranscript!.isNotEmpty) {
        _lastRecognizedText = event.partialTranscript;
        _dismissAutoClearNotice();
        _startInactivityTimer(); // Voice transcript arrived: reset inactivity timer!
      } else if (event.audioLevel > 0.08) {
        _startInactivityTimer(); // Voice audio activity detected: reset inactivity timer!
      }
      notifyListeners();
    } else if (event is RecitationWordProgressEvent) {
      final key = '${event.surah}:${event.ayah}';
      if (event.totalWords > 0) {
        _tilawaTotalWordsByVerse[key] = event.totalWords;
      }
      final matchedSet = _matchedWordsByVerse.putIfAbsent(key, () => <int>{});
      matchedSet.addAll(event.matchedIndices0);
      if (event.flaggedIndices0.isNotEmpty) {
        _flaggedWordsByVerse
            .putIfAbsent(key, () => <int>{})
            .addAll(event.flaggedIndices0);
      }
      final hinted = _hintedWordsByVerse[key];
      if (hinted != null) {
        hinted.removeAll(event.matchedIndices0);
        hinted.removeAll(event.flaggedIndices0);
        if (hinted.isEmpty) {
          _hintedWordsByVerse.remove(key);
        }
      }
      _startInactivityTimer();
      _dismissAutoClearNotice();
      if (event.partialTranscript != null &&
          event.partialTranscript!.isNotEmpty) {
        _lastRecognizedText = event.partialTranscript;
      }
      notifyListeners();
      _onWordProgressCallback?.call(event);
    } else if (event is RecitationMatchedEvent) {
      final key = '${event.surah}:${event.ayah}';
      _hintedWordsByVerse.remove(key);
      if (event.totalWords > 0) {
        _tilawaTotalWordsByVerse[key] = event.totalWords;
      }
      if (event.flaggedWordIndices0.isNotEmpty) {
        _flaggedWordsByVerse
            .putIfAbsent(key, () => <int>{})
            .addAll(event.flaggedWordIndices0);
      }
      final flagged = _flaggedWordsByVerse[key] ?? const <int>{};
      final matchedSet = _matchedWordsByVerse.putIfAbsent(key, () => <int>{});
      if (event.matchedWordIndices0.isNotEmpty) {
        matchedSet.addAll(
          event.matchedWordIndices0.where((w) => !flagged.contains(w)),
        );
      } else if (event.totalWords > 0) {
        for (int w = 0; w < event.totalWords; w++) {
          if (!flagged.contains(w)) matchedSet.add(w);
        }
      }
      _lastMatchedAyah = event.ayah;
      _lastRecognizedText = event.text;
      _skippedFromAyah = null;
      _skippedToAyah = null;
      _status = RecitationStatus.matched;
      _dismissAutoClearNotice();
      _startInactivityTimer(); // Activity detected: verse matched!
      notifyListeners();

      _onVerseMatchedCallback?.call(event.ayah);
    } else if (event is RecitationSkippedEvent) {
      _skippedFromAyah = event.expectedAyah;
      _skippedToAyah = event.jumpedToAyah;
      _status = RecitationStatus.skipped;
      _dismissAutoClearNotice();
      notifyListeners();

      _onVerseSkippedCallback?.call(event.expectedAyah, event.jumpedToAyah);
    } else if (event is RecitationBufferClearedEvent) {
      _lastRecognizedText = null;
      _status = RecitationStatus.listening;
      _showAutoClearNotice();
      notifyListeners();
    } else if (event is RecitationErrorEvent) {
      _errorMessage = event.message;
      _status = RecitationStatus.error;
      notifyListeners();
    }
  }

  bool _wasListeningBeforeBackground = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      // Device screen locked or app backgrounded:
      // IMMEDIATELY pause native AudioRecord to prevent JNI deadlock and black screen upon unlocking.
      if (isListening) {
        _wasListeningBeforeBackground = true;
        pauseForBackground();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_wasListeningBeforeBackground) {
        _wasListeningBeforeBackground = false;
        // On unlock, ensure status is clean and notify so UI redraws fresh without black screen.
        _status = RecitationStatus.idle;
        _audioLevel = 0.0;
        notifyListeners();
      }
    }
  }

  /// Cleanly pauses listening when app goes into background or device is locked.
  Future<void> pauseForBackground() async {
    _cancelInactivityTimer();
    _dismissAutoClearNotice();
    try {
      await _engine.stopListening().timeout(
        const Duration(milliseconds: 600),
        onTimeout: () {
          debugPrint('[RecitationTracker] Background stopListening timed out');
        },
      );
    } catch (e) {
      debugPrint('[RecitationTracker] Error in pauseForBackground: $e');
    }
    _status = RecitationStatus.idle;
    _audioLevel = 0.0;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _cancelInactivityTimer();
    _autoClearNoticeTimer?.cancel();
    _engine.dispose();
    super.dispose();
  }
}
