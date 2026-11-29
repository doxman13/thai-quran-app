/// Recitation detection sensitivity / speed mode.
enum RecitationSensitivity {
  /// Low precision / Hadr (حدر):
  /// Forgiving matching for rapid review, whispered recitation, or murmur recaps.
  quickRecap,

  /// Medium precision / Tadweer (تدوير):
  /// Balanced smart adaptive tracking for everyday practice (default).
  balanced,

  /// High precision / Tahqeeq (تحقيق):
  /// Strict exam mode requiring clear articulation and complete verse endings.
  strict,
}

enum RecitationStatus {
  idle,
  listening,
  processing,
  matched,
  skipped,
  error,
}

class RecitationMatchResult {
  final int surah;
  final int expectedAyah;
  final int detectedAyah;
  final double confidence;
  final bool isSkip;
  final List<int> matchedTokens;
  final String? decodedText;
  final int tokensConsumed;
  final int wordsConsumed;
  final List<int> matchedWordIndices0;
  final List<int> flaggedWordIndices0;
  final int totalWords;

  const RecitationMatchResult({
    required this.surah,
    required this.expectedAyah,
    required this.detectedAyah,
    required this.confidence,
    required this.isSkip,
    this.matchedTokens = const [],
    this.decodedText,
    this.tokensConsumed = 0,
    this.wordsConsumed = 0,
    this.matchedWordIndices0 = const [],
    this.flaggedWordIndices0 = const [],
    this.totalWords = 0,
  });

  @override
  String toString() =>
      'RecitationMatchResult(surah: $surah, expected: $expectedAyah, detected: $detectedAyah, conf: ${confidence.toStringAsFixed(2)}, isSkip: $isSkip)';
}

abstract class RecitationEvent {
  const RecitationEvent();
}

class RecitationStatusEvent extends RecitationEvent {
  final RecitationStatus status;
  final double audioLevel; // 0.0 to 1.0 for mic visualizer
  final int currentExpectedAyah;
  final String? partialTranscript;

  const RecitationStatusEvent({
    required this.status,
    this.audioLevel = 0.0,
    required this.currentExpectedAyah,
    this.partialTranscript,
  });
}

class RecitationMatchedEvent extends RecitationEvent {
  final int surah;
  final int ayah;
  final double confidence;
  final String? text;
  final List<int> matchedWordIndices0;
  final List<int> flaggedWordIndices0;
  final int totalWords;

  const RecitationMatchedEvent({
    required this.surah,
    required this.ayah,
    required this.confidence,
    this.text,
    this.matchedWordIndices0 = const [],
    this.flaggedWordIndices0 = const [],
    this.totalWords = 0,
  });
}

class RecitationWordProgressEvent extends RecitationEvent {
  final int surah;
  final int ayah;
  final int wordIndex1Based;
  final int totalWords;
  final List<int> matchedIndices0;
  final List<int> flaggedIndices0;
  final String? partialTranscript;

  const RecitationWordProgressEvent({
    required this.surah,
    required this.ayah,
    required this.wordIndex1Based,
    required this.totalWords,
    required this.matchedIndices0,
    this.flaggedIndices0 = const [],
    this.partialTranscript,
  });
}

class RecitationSkippedEvent extends RecitationEvent {
  final int surah;
  final int expectedAyah;
  final int jumpedToAyah;
  final double confidence;

  const RecitationSkippedEvent({
    required this.surah,
    required this.expectedAyah,
    required this.jumpedToAyah,
    required this.confidence,
  });
}

/// Emitted when a partially accumulated buffer is discarded after a long
/// silence, so the UI can tell the user they can start the verse again.
class RecitationBufferClearedEvent extends RecitationEvent {
  const RecitationBufferClearedEvent();
}

class RecitationErrorEvent extends RecitationEvent {
  final String message;

  const RecitationErrorEvent(this.message);
}
