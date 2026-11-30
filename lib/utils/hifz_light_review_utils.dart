// lib/utils/hifz_light_review_utils.dart
//
// Pure helpers for Light Review word masking, scope matching, and Tilawa word-index alignment.
// Ported 1:1 from thai-quran-web/src/lib/hifz/wordMasking.ts.

import '../models/hifz_session_config.dart';

enum ReviewStyle { standard, light }

enum WordMaskMode { visible, partial, hidden }

enum WordVisualHighlight { none, correct, mistake, hint }

class WordVisualState {
  final bool isMasked;
  final WordVisualHighlight highlight;

  const WordVisualState({
    required this.isMasked,
    required this.highlight,
  });
}

/// Maps a 0-based word index emitted by the Tilawa ref-v2 corpus to a 0-based
/// display word index (QCF v1 non-end words or whitespace-split verse tokens).
int mapTilawaIndexToDisplayWordIndex(
  int tilawaWordIndex0,
  int tilawaTotalWords,
  int displayWordCount,
) {
  if (tilawaWordIndex0 < 0) return 0;
  if (displayWordCount <= 0) return tilawaWordIndex0;
  if (tilawaTotalWords <= 0 || tilawaTotalWords == displayWordCount) {
    return tilawaWordIndex0.clamp(0, displayWordCount - 1);
  }
  return ((tilawaWordIndex0 * displayWordCount) ~/ tilawaTotalWords)
      .clamp(0, displayWordCount - 1);
}

/// Checks whether a display word (0-based index) corresponds to any index in a
/// 0-based Tilawa index set, accounting for rare 1-word QCF vs ref-v2 splits.
bool doesTilawaIndexSetMatchDisplayWord(
  Set<int>? indexSet,
  int displayWordIndex0,
  int displayWordCount, {
  int? tilawaTotalWords,
}) {
  if (indexSet == null || indexSet.isEmpty || displayWordIndex0 < 0) {
    return false;
  }
  if (tilawaTotalWords == null ||
      tilawaTotalWords <= 0 ||
      displayWordCount <= 0 ||
      tilawaTotalWords == displayWordCount) {
    return indexSet.contains(displayWordIndex0);
  }
  for (final tilawaIdx in indexSet) {
    if (mapTilawaIndexToDisplayWordIndex(
          tilawaIdx,
          tilawaTotalWords,
          displayWordCount,
        ) ==
        displayWordIndex0) {
      return true;
    }
  }
  return false;
}

/// Checks whether a display word (0-based index) corresponds to any 0-based flagged
/// mistake word index for the same verse.
bool doesFlaggedWordSetMatchDisplayWord(
  Set<int>? flaggedWordIndices0,
  int displayWordIndex0,
  int displayWordCount, {
  int? tilawaTotalWords,
}) {
  return doesTilawaIndexSetMatchDisplayWord(
    flaggedWordIndices0,
    displayWordIndex0,
    displayWordCount,
    tilawaTotalWords: tilawaTotalWords,
  );
}

/// Deterministic ~50% partial-word mask across an ayah.
/// Keeps the opening word visible as an anchor cue and uses balanced 2-word pairs
/// so lines never flicker across renders and never leave long hidden runs.
bool shouldMaskWordInPartialMode(
  int surahId,
  int ayahNum,
  int wordIndex0, {
  int? totalWords,
}) {
  if (wordIndex0 <= 0) return false;
  if (totalWords != null && totalWords <= 1) return false;
  if (totalWords == 2) return wordIndex0 == 1;

  final pairIndex = (wordIndex0 - 1) ~/ 2;
  final posInPair = (wordIndex0 - 1) % 2;
  final hideFirstInPair =
      ((surahId * 7 + ayahNum * 13 + pairIndex * 5) & 1) == 1;
  return hideFirstInPair ? posInPair == 0 : posInPair == 1;
}

/// Computes combined visibility (blur/mask) and green/red/hint highlight status
/// for a single Quranic word during Light Review or standard Hifz.
WordVisualState computeLightReviewWordVisualState({
  required int surahId,
  required int ayahNum,
  required int wordIndex0,
  required int displayWordCount,
  int? tilawaTotalWords,
  required WordMaskMode wordMaskMode,
  required bool isPeekActive,
  required bool isVerseRevealed,
  Set<int>? matchedIndices0,
  Set<int>? flaggedWordIndices0,
  Set<int>? hintedIndices0,
}) {
  final isMistake = doesFlaggedWordSetMatchDisplayWord(
    flaggedWordIndices0,
    wordIndex0,
    displayWordCount,
    tilawaTotalWords: tilawaTotalWords,
  );
  final isWordMatched = doesTilawaIndexSetMatchDisplayWord(
    matchedIndices0,
    wordIndex0,
    displayWordCount,
    tilawaTotalWords: tilawaTotalWords,
  );
  final isHinted = doesTilawaIndexSetMatchDisplayWord(
    hintedIndices0,
    wordIndex0,
    displayWordCount,
    tilawaTotalWords: tilawaTotalWords,
  );

  int highestRevealedDisplayIdx = -1;
  void trackHighest(Set<int>? indices0) {
    if (indices0 == null || indices0.isEmpty) return;
    for (final tilawaIdx in indices0) {
      final displayIdx = (tilawaTotalWords == null ||
              tilawaTotalWords <= 0 ||
              displayWordCount <= 0 ||
              tilawaTotalWords == displayWordCount)
          ? tilawaIdx
          : mapTilawaIndexToDisplayWordIndex(
              tilawaIdx,
              tilawaTotalWords,
              displayWordCount,
            );
      if (displayIdx > highestRevealedDisplayIdx) {
        highestRevealedDisplayIdx = displayIdx;
      }
    }
  }

  trackHighest(matchedIndices0);
  trackHighest(flaggedWordIndices0);

  // 1. Explicit mistake
  if (isMistake) {
    return const WordVisualState(
      isMasked: false,
      highlight: WordVisualHighlight.mistake,
    );
  }
  // 2. Explicit matched word
  if (isWordMatched) {
    return const WordVisualState(
      isMasked: false,
      highlight: WordVisualHighlight.correct,
    );
  }
  // 3. Zero-Gap UI Invariant: never leave an empty hole behind a revealed word
  if (highestRevealedDisplayIdx >= 0 &&
      wordIndex0 < highestRevealedDisplayIdx) {
    return const WordVisualState(
      isMasked: false,
      highlight: WordVisualHighlight.mistake,
    );
  }
  // 4. Whole verse revealed
  if (isVerseRevealed) {
    return const WordVisualState(
      isMasked: false,
      highlight: WordVisualHighlight.correct,
    );
  }
  // 5. Progressive hint
  if (isHinted) {
    return const WordVisualState(
      isMasked: false,
      highlight: WordVisualHighlight.hint,
    );
  }
  // 6. Temporary peek
  if (isPeekActive) {
    return const WordVisualState(
      isMasked: false,
      highlight: WordVisualHighlight.none,
    );
  }

  if (wordMaskMode == WordMaskMode.hidden) {
    return const WordVisualState(
      isMasked: true,
      highlight: WordVisualHighlight.none,
    );
  }

  if (wordMaskMode == WordMaskMode.partial) {
    return WordVisualState(
      isMasked: shouldMaskWordInPartialMode(
        surahId,
        ayahNum,
        wordIndex0,
        totalWords: displayWordCount,
      ),
      highlight: WordVisualHighlight.none,
    );
  }

  return const WordVisualState(
    isMasked: false,
    highlight: WordVisualHighlight.none,
  );
}

/// Determines whether a Mushaf word belongs to the current Light Review session
/// so multi-surah pages (like page 604) mask/reveal consistently across the whole page.
bool isVerseInReviewSessionScope({
  required int surahId,
  required int ayahNum,
  required int mushafPageNumber,
  ReviewGranularity? granularity,
  ReviewTargetParams? targetParams,
  required int activeSurahId,
  required bool isWordInActiveVerseSet,
}) {
  if (isWordInActiveVerseSet) return true;
  if (granularity == null || targetParams == null) return false;

  if (granularity == ReviewGranularity.byPage) {
    final startPage = targetParams.startPage ?? 1;
    final endPage = targetParams.endPage ?? startPage;
    return mushafPageNumber >= startPage && mushafPageNumber <= endPage;
  }

  if (granularity == ReviewGranularity.bySurah) {
    final startSurah = targetParams.startSurah ?? activeSurahId;
    final endSurah = targetParams.endSurah ?? startSurah;
    return surahId >= startSurah && surahId <= endSurah;
  }

  final targetSurah = targetParams.surahNumber ?? activeSurahId;
  final startVerse = targetParams.startVerse ?? 1;
  final endVerse = targetParams.endVerse ?? 286;
  return surahId == targetSurah && ayahNum >= startVerse && ayahNum <= endVerse;
}
