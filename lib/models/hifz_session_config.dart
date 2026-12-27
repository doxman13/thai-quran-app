// lib/models/hifz_session_config.dart
//
// Core configuration models for the dual-mode Hifz system.
// This file ONLY contains pure data models — zero UI, zero DB logic.

import '../utils/hifz_light_review_utils.dart';
export '../utils/hifz_light_review_utils.dart';

/// Top-level mode that determines which learning routine to run.
enum HifzSessionType {
  /// 10x visible / 5x hidden Takrar method, per verse/sub-chunk.
  newVerses,

  /// 2x visible / 2x hidden sequential review routine.
  review,
}

/// Granularity scope for Review mode. Only used when [HifzSessionType.review].
enum ReviewGranularity {
  /// Review full Surah by Surah (e.g. Surahs 100 to 114).
  bySurah,

  /// Review a specific verse range inside one Surah (e.g. Surah 2, Verses 255–260).
  byVerses,

  /// Review page by page (e.g. Pages 590 to 592).
  byPage,
}

/// Encapsulates the user-selected target for a review session.
class ReviewTargetParams {
  // --- bySurah fields ---
  final int? startSurah; // inclusive
  final int? endSurah; // inclusive

  // --- byVerses fields ---
  final int? surahNumber;
  final int? startVerse;
  final int? endVerse;

  // --- byPage fields ---
  final int? startPage; // inclusive
  final int? endPage; // inclusive

  // --- Light Review & Mushaf Edition fields ---
  final ReviewStyle reviewStyle;
  final WordMaskMode wordMaskMode;
  final int? mushafId;

  const ReviewTargetParams({
    this.startSurah,
    this.endSurah,
    this.surahNumber,
    this.startVerse,
    this.endVerse,
    this.startPage,
    this.endPage,
    this.reviewStyle = ReviewStyle.standard,
    this.wordMaskMode = WordMaskMode.visible,
    this.mushafId,
  });

  /// Creates a params object for bySurah mode.
  factory ReviewTargetParams.bySurah({
    required int startSurah,
    required int endSurah,
    ReviewStyle reviewStyle = ReviewStyle.standard,
    WordMaskMode wordMaskMode = WordMaskMode.visible,
    int? mushafId,
  }) =>
      ReviewTargetParams(
        startSurah: startSurah,
        endSurah: endSurah,
        reviewStyle: reviewStyle,
        wordMaskMode: wordMaskMode,
        mushafId: mushafId,
      );

  /// Creates a params object for byVerses mode.
  factory ReviewTargetParams.byVerses({
    required int surahNumber,
    required int startVerse,
    required int endVerse,
    ReviewStyle reviewStyle = ReviewStyle.standard,
    WordMaskMode wordMaskMode = WordMaskMode.visible,
    int? mushafId,
  }) =>
      ReviewTargetParams(
        surahNumber: surahNumber,
        startVerse: startVerse,
        endVerse: endVerse,
        reviewStyle: reviewStyle,
        wordMaskMode: wordMaskMode,
        mushafId: mushafId,
      );

  /// Creates a params object for byPage mode.
  factory ReviewTargetParams.byPage({
    required int startPage,
    required int endPage,
    ReviewStyle reviewStyle = ReviewStyle.standard,
    WordMaskMode wordMaskMode = WordMaskMode.visible,
    int? mushafId,
  }) =>
      ReviewTargetParams(
        startPage: startPage,
        endPage: endPage,
        reviewStyle: reviewStyle,
        wordMaskMode: wordMaskMode,
        mushafId: mushafId,
      );

  ReviewTargetParams copyWith({
    int? startSurah,
    int? endSurah,
    int? surahNumber,
    int? startVerse,
    int? endVerse,
    int? startPage,
    int? endPage,
    ReviewStyle? reviewStyle,
    WordMaskMode? wordMaskMode,
    int? mushafId,
  }) =>
      ReviewTargetParams(
        startSurah: startSurah ?? this.startSurah,
        endSurah: endSurah ?? this.endSurah,
        surahNumber: surahNumber ?? this.surahNumber,
        startVerse: startVerse ?? this.startVerse,
        endVerse: endVerse ?? this.endVerse,
        startPage: startPage ?? this.startPage,
        endPage: endPage ?? this.endPage,
        reviewStyle: reviewStyle ?? this.reviewStyle,
        wordMaskMode: wordMaskMode ?? this.wordMaskMode,
        mushafId: mushafId ?? this.mushafId,
      );

  /// Serialises to a JSON-compatible map for database storage.
  Map<String, dynamic> toJson() => {
        'startSurah': startSurah,
        'endSurah': endSurah,
        'surahNumber': surahNumber,
        'startVerse': startVerse,
        'endVerse': endVerse,
        'startPage': startPage,
        'endPage': endPage,
        'reviewStyle': reviewStyle.name,
        'wordMaskMode': wordMaskMode.name,
        if (mushafId != null) 'mushafId': mushafId,
      };

  /// Deserialises from a JSON-compatible map.
  factory ReviewTargetParams.fromJson(Map<String, dynamic> json) =>
      ReviewTargetParams(
        startSurah: json['startSurah'] as int?,
        endSurah: json['endSurah'] as int?,
        surahNumber: json['surahNumber'] as int?,
        startVerse: json['startVerse'] as int?,
        endVerse: json['endVerse'] as int?,
        startPage: json['startPage'] as int?,
        endPage: json['endPage'] as int?,
        reviewStyle: json['reviewStyle'] == 'light'
            ? ReviewStyle.light
            : ReviewStyle.standard,
        wordMaskMode: json['wordMaskMode'] == 'partial'
            ? WordMaskMode.partial
            : (json['wordMaskMode'] == 'hidden'
                ? WordMaskMode.hidden
                : WordMaskMode.visible),
        mushafId: json['mushafId'] as int?,
      );
}

/// Immutable snapshot of an active session. Used for saving/restoring state.
class ActiveSessionSnapshot {
  final String sessionId;
  final HifzSessionType sessionType;

  // --- New Verses fields ---
  final int? nvSurahNumber;
  final int? nvRepeatStart;
  final int? nvStartVerse;
  final int? nvEndVerse;
  final bool nvChunkLongVerses;
  final String? currentTaskId;
  final int? currentVerse;
  final int? totalSteps;
  final Map<int, int>? verseTallyMap;

  // --- Review fields ---
  final ReviewGranularity? reviewGranularity;
  final ReviewTargetParams? reviewTargetParams;

  // --- Shared progress ---
  final int currentStepIndex; // task index for newVerses; surah/page offset for review
  final String currentMode; // 'visible' | 'hidden'
  final int currentTally;
  final int targetTally; // 10 or 5 for NV; 2 for Review
  final int lastUpdatedTimestamp;

  const ActiveSessionSnapshot({
    required this.sessionId,
    required this.sessionType,
    this.nvSurahNumber,
    this.nvRepeatStart,
    this.nvStartVerse,
    this.nvEndVerse,
    this.nvChunkLongVerses = true,
    this.currentTaskId,
    this.currentVerse,
    this.totalSteps,
    this.verseTallyMap,
    this.reviewGranularity,
    this.reviewTargetParams,
    required this.currentStepIndex,
    required this.currentMode,
    required this.currentTally,
    required this.targetTally,
    required this.lastUpdatedTimestamp,
  });
}

/// Persisted record for a single Surah's completion progress.
class SurahCompletionRecord {
  final int surahNumber;
  final bool newVersesCompleted;
  final int reviewCount;
  final String? lastCompletedAt;

  const SurahCompletionRecord({
    required this.surahNumber,
    required this.newVersesCompleted,
    required this.reviewCount,
    this.lastCompletedAt,
  });

  SurahCompletionRecord copyWith({
    bool? newVersesCompleted,
    int? reviewCount,
    String? lastCompletedAt,
  }) =>
      SurahCompletionRecord(
        surahNumber: surahNumber,
        newVersesCompleted: newVersesCompleted ?? this.newVersesCompleted,
        reviewCount: reviewCount ?? this.reviewCount,
        lastCompletedAt: lastCompletedAt ?? this.lastCompletedAt,
      );
}

/// Describes the current visibility phase inside a review step.
enum ReviewPhase { visible, hidden }

/// A single step in a review session (one Surah / verse block / page pass).
class ReviewStep {
  /// Human-readable label (e.g. "Surah 112 Al-Ikhlas", "Verse 255–260", "Page 604").
  final String label;

  /// For bySurah: surah number; for byVerses: surah number; for byPage: page number.
  final int primaryIndex;

  /// For byVerses: verse range within the surah.
  final int? verseStart;
  final int? verseEnd;

  /// For bySurah / byVerses: which surah to resolve verses against (Mushaf display).
  final int? surahNumber;

  const ReviewStep({
    required this.label,
    required this.primaryIndex,
    this.verseStart,
    this.verseEnd,
    this.surahNumber,
  });
}

class HifzHistoryRecord {
  final String id;
  final HifzSessionType sessionType;
  final int? surahNumber;
  final String title;
  final DateTime completedAt;

  const HifzHistoryRecord({
    required this.id,
    required this.sessionType,
    this.surahNumber,
    required this.title,
    required this.completedAt,
  });
}
