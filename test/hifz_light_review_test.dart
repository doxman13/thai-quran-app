import 'package:flutter_test/flutter_test.dart';
import 'package:thai_quran_app/database/hifz_repository.dart';
import 'package:thai_quran_app/models/hifz_session_config.dart';
import 'package:thai_quran_app/models/recitation_event.dart';
import 'package:thai_quran_app/providers/hifz_session_provider.dart';
import 'package:thai_quran_app/providers/recitation_tracker_provider.dart';
import 'package:thai_quran_app/services/ctc_matcher.dart';
import 'package:thai_quran_app/services/recitation_engine.dart';

class _MemoryHifzRepository implements HifzRepository {
  ActiveSessionSnapshot? lastSavedSnapshot;
  final List<HifzHistoryRecord> history = [];
  final Map<int, int> reviewCounts = {};
  int clearedCount = 0;

  @override
  Future<void> saveActiveSession(ActiveSessionSnapshot snapshot) async {
    lastSavedSnapshot = snapshot;
  }

  @override
  Future<void> incrementReviewCount(int surahNumber) async {
    reviewCounts[surahNumber] = (reviewCounts[surahNumber] ?? 0) + 1;
  }

  @override
  Future<void> recordHistory(HifzSessionType type, String title,
      {int? surahNumber}) async {
    history.insert(
      0,
      HifzHistoryRecord(
        id: 'h_${history.length + 1}',
        sessionType: type,
        surahNumber: surahNumber,
        title: title,
        completedAt: DateTime.now().toUtc(),
      ),
    );
  }

  @override
  Future<void> clearActiveSession({String? sessionId}) async {
    lastSavedSnapshot = null;
    clearedCount++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<int> _tokensForWords(CtcMatcher matcher, int surah, int ayah, List<int> wordIndices0) {
  final data = matcher.ayahsByKey['$surah:$ayah']!;
  final tokens = <int>[];
  for (final w in wordIndices0) {
    final start = data.offsets[w];
    final end = (w + 1 < data.offsets.length) ? data.offsets[w + 1] : data.phonemes.length;
    final slice = data.phonemes.substring(start, end);
    for (int i = 0; i < slice.length; i++) {
      final id = CtcMatcher.tokenToId[slice[i]];
      if (id != null) tokens.add(id);
    }
  }
  return tokens;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Light Review Word Masking & Alignment Utils', () {
    test('mapTilawaIndexToDisplayWordIndex maps 1:1 and scales 1-word splits cleanly', () {
      expect(mapTilawaIndexToDisplayWordIndex(0, 7, 7), 0);
      expect(mapTilawaIndexToDisplayWordIndex(6, 7, 7), 6);
      expect(mapTilawaIndexToDisplayWordIndex(-1, 7, 7), 0);

      // Merged particle example (37:130: Tilawa has 4 tokens, QCF has 3 glyphs)
      expect(mapTilawaIndexToDisplayWordIndex(0, 4, 3), 0);
      expect(mapTilawaIndexToDisplayWordIndex(1, 4, 3), 0);
      expect(mapTilawaIndexToDisplayWordIndex(2, 4, 3), 1);
      expect(mapTilawaIndexToDisplayWordIndex(3, 4, 3), 2);
    });

    test('doesTilawaIndexSetMatchDisplayWord and doesFlaggedWordSetMatchDisplayWord handle scaled splits', () {
      final flagged = {2}; // 3rd Tilawa word in 4-word ref -> maps to display word 1 in 3-glyph QCF
      expect(doesFlaggedWordSetMatchDisplayWord(flagged, 1, 3, tilawaTotalWords: 4), isTrue);
      expect(doesFlaggedWordSetMatchDisplayWord(flagged, 0, 3, tilawaTotalWords: 4), isFalse);

      final matched = {3}; // Last word in 4-word ref -> last glyph index 2
      expect(doesTilawaIndexSetMatchDisplayWord(matched, 2, 3, tilawaTotalWords: 4), isTrue);
      expect(doesTilawaIndexSetMatchDisplayWord(null, 0, 3, tilawaTotalWords: 4), isFalse);
    });

    test('shouldMaskWordInPartialMode keeps opening anchor visible and hides balanced partial words', () {
      expect(shouldMaskWordInPartialMode(68, 1, 0, totalWords: 1), isFalse);

      expect(shouldMaskWordInPartialMode(112, 2, 0, totalWords: 2), isFalse);
      expect(shouldMaskWordInPartialMode(112, 2, 1, totalWords: 2), isTrue);

      const totalWords = 11;
      final firstRun = List.generate(
        totalWords,
        (i) => shouldMaskWordInPartialMode(2, 255, i, totalWords: totalWords),
      );
      final secondRun = List.generate(
        totalWords,
        (i) => shouldMaskWordInPartialMode(2, 255, i, totalWords: totalWords),
      );
      expect(firstRun, secondRun);
      expect(firstRun[0], isFalse);
      final hiddenCount = firstRun.where((v) => v).length;
      expect(hiddenCount, inInclusiveRange(4, 6));
    });

    test('computeLightReviewWordVisualState enforces red mistake precedence, green unmasking, and Peek', () {
      final matched = {0, 1, 3};
      final flagged = {2};

      // Word 0: matched -> unmasked, correct
      final w0 = computeLightReviewWordVisualState(
        surahId: 1,
        ayahNum: 2,
        wordIndex0: 0,
        displayWordCount: 5,
        tilawaTotalWords: 5,
        wordMaskMode: WordMaskMode.hidden,
        isPeekActive: false,
        isVerseRevealed: true,
        matchedIndices0: matched,
        flaggedWordIndices0: flagged,
      );
      expect(w0.isMasked, isFalse);
      expect(w0.highlight, WordVisualHighlight.correct);

      // Word 2: flagged mistake -> unmasked & stays red even after whole verse finishes (`isVerseRevealed: true`)
      final w2 = computeLightReviewWordVisualState(
        surahId: 1,
        ayahNum: 2,
        wordIndex0: 2,
        displayWordCount: 5,
        tilawaTotalWords: 5,
        wordMaskMode: WordMaskMode.hidden,
        isPeekActive: false,
        isVerseRevealed: true,
        matchedIndices0: matched,
        flaggedWordIndices0: flagged,
      );
      expect(w2.isMasked, isFalse);
      expect(w2.highlight, WordVisualHighlight.mistake);

      // Matched word in partial mode unmasks even if that pair slot would normally be masked
      final partialMaskedIdx = List.generate(5, (i) => i).firstWhere(
        (i) => shouldMaskWordInPartialMode(1, 2, i, totalWords: 5),
      );
      final partialMatched = computeLightReviewWordVisualState(
        surahId: 1,
        ayahNum: 2,
        wordIndex0: partialMaskedIdx,
        displayWordCount: 5,
        tilawaTotalWords: 5,
        wordMaskMode: WordMaskMode.partial,
        isPeekActive: false,
        isVerseRevealed: false,
        matchedIndices0: {partialMaskedIdx},
        flaggedWordIndices0: null,
      );
      expect(partialMatched.isMasked, isFalse);
      expect(partialMatched.highlight, WordVisualHighlight.correct);

      // Unrecited word in hidden mode without peek -> masked
      final w4Hidden = computeLightReviewWordVisualState(
        surahId: 1,
        ayahNum: 2,
        wordIndex0: 4,
        displayWordCount: 5,
        tilawaTotalWords: 5,
        wordMaskMode: WordMaskMode.hidden,
        isPeekActive: false,
        isVerseRevealed: false,
        matchedIndices0: matched,
        flaggedWordIndices0: flagged,
      );
      expect(w4Hidden.isMasked, isTrue);
      expect(w4Hidden.highlight, WordVisualHighlight.none);

      // Peek uncovers hidden word without forcing fake green highlight while preserving existing highlights
      final w4Peek = computeLightReviewWordVisualState(
        surahId: 1,
        ayahNum: 2,
        wordIndex0: 4,
        displayWordCount: 5,
        tilawaTotalWords: 5,
        wordMaskMode: WordMaskMode.hidden,
        isPeekActive: true,
        isVerseRevealed: false,
        matchedIndices0: matched,
        flaggedWordIndices0: flagged,
      );
      expect(w4Peek.isMasked, isFalse);
      expect(w4Peek.highlight, WordVisualHighlight.none);

      final w2Peek = computeLightReviewWordVisualState(
        surahId: 1,
        ayahNum: 2,
        wordIndex0: 2,
        displayWordCount: 5,
        tilawaTotalWords: 5,
        wordMaskMode: WordMaskMode.hidden,
        isPeekActive: true,
        isVerseRevealed: false,
        matchedIndices0: matched,
        flaggedWordIndices0: flagged,
      );
      expect(w2Peek.isMasked, isFalse);
      expect(w2Peek.highlight, WordVisualHighlight.mistake);
    });

    test('isVerseInReviewSessionScope covers multi-surah pages like Medina page 604', () {
      expect(
        isVerseInReviewSessionScope(
          surahId: 114,
          ayahNum: 1,
          mushafPageNumber: 604,
          granularity: ReviewGranularity.byPage,
          targetParams: ReviewTargetParams.byPage(
            startPage: 604,
            endPage: 604,
            reviewStyle: ReviewStyle.light,
          ),
          activeSurahId: 112,
          isWordInActiveVerseSet: false,
        ),
        isTrue,
      );

      expect(
        isVerseInReviewSessionScope(
          surahId: 2,
          ayahNum: 254,
          mushafPageNumber: 42,
          granularity: ReviewGranularity.byVerses,
          targetParams: ReviewTargetParams.byVerses(
            surahNumber: 2,
            startVerse: 255,
            endVerse: 260,
            reviewStyle: ReviewStyle.light,
          ),
          activeSurahId: 2,
          isWordInActiveVerseSet: false,
        ),
        isFalse,
      );
    });

    test('ReviewTargetParams serializes and copies reviewStyle and wordMaskMode', () {
      final params = ReviewTargetParams.bySurah(
        startSurah: 112,
        endSurah: 114,
        reviewStyle: ReviewStyle.light,
        wordMaskMode: WordMaskMode.partial,
      );
      final restored = ReviewTargetParams.fromJson(params.toJson());
      expect(restored.reviewStyle, ReviewStyle.light);
      expect(restored.wordMaskMode, WordMaskMode.partial);

      final updated = restored.copyWith(wordMaskMode: WordMaskMode.hidden);
      expect(updated.reviewStyle, ReviewStyle.light);
      expect(updated.wordMaskMode, WordMaskMode.hidden);
      expect(updated.startSurah, 112);
      expect(updated.endSurah, 114);

      final legacy = ReviewTargetParams.fromJson({'startPage': 604, 'endPage': 604});
      expect(legacy.reviewStyle, ReviewStyle.standard);
      expect(legacy.wordMaskMode, WordMaskMode.visible);
    });
  });

  group('HifzSessionProvider Light Review Mode', () {
    test('configures 1-pass tally, voice eligibility across all mask modes, Peek, and 1-pass advance', () async {
      final repo = _MemoryHifzRepository();
      final provider = HifzSessionProvider.review(
        repository: repo,
        granularity: ReviewGranularity.bySurah,
        targetParams: ReviewTargetParams.bySurah(
          startSurah: 112,
          endSurah: 113,
          reviewStyle: ReviewStyle.light,
          wordMaskMode: WordMaskMode.visible,
        ),
      );

      expect(provider.isLightReview, isTrue);
      expect(provider.reviewStyle, ReviewStyle.light);
      expect(provider.reviewTargetTally, 1);
      expect(provider.wordMaskMode, WordMaskMode.visible);
      expect(provider.hasMaskedWords, isFalse);
      expect(provider.isCurrentStepDefaultHidden, isFalse);
      expect(provider.isTargetHidden, isFalse);
      expect(provider.isVoiceTrackingEligible, isTrue);

      // Switching to partial keeps isTargetHidden false, enables hasMaskedWords, and preserves voice tracking
      provider.setWordMaskMode(WordMaskMode.partial);
      expect(provider.wordMaskMode, WordMaskMode.partial);
      expect(provider.hasMaskedWords, isTrue);
      expect(provider.isTargetHidden, isFalse);
      expect(provider.isVoiceTrackingEligible, isTrue);

      // Peek works in partial mode
      provider.toggleVisibilityOverride();
      expect(provider.isPeekActive, isTrue);
      provider.toggleVisibilityOverride();
      expect(provider.isPeekActive, isFalse);

      // Switching to hidden enables isCurrentStepDefaultHidden & isTargetHidden while keeping voice eligible
      provider.setWordMaskMode(WordMaskMode.hidden);
      expect(provider.isCurrentStepDefaultHidden, isTrue);
      expect(provider.isTargetHidden, isTrue);
      expect(provider.hasMaskedWords, isTrue);
      expect(provider.isVoiceTrackingEligible, isTrue);

      // Peek reveals temporarily without modifying wordMaskMode
      provider.toggleVisibilityOverride();
      expect(provider.isPeekActive, isTrue);
      expect(provider.isTargetHidden, isFalse);
      expect(provider.wordMaskMode, WordMaskMode.hidden);

      // Increment tally reaches 1/1 and clears Peek
      provider.incrementProgress();
      expect(provider.reviewTally, 1);
      expect(provider.isPeekActive, isFalse);
      expect(provider.routineProgress, closeTo(0.5, 1e-6));
      expect(provider.overallProgressFraction, closeTo(0.5, 1e-6));
      expect(provider.totalRecitationsCount, 1);

      // 1-pass advance goes directly to step 1 (no visible -> hidden second phase)
      provider.advanceStepOrPhase();
      expect(provider.reviewStepIndex, 1);
      expect(provider.reviewPhase, ReviewPhase.visible);
      expect(provider.reviewTally, 0);
      expect(repo.reviewCounts[112], 1);
      expect(repo.history.first.title, 'Surah 112 (Light Review)');

      // Completing final step marks session completed
      provider.incrementProgress();
      provider.advanceStepOrPhase();
      expect(provider.isSessionCompleted, isTrue);
      expect(provider.isVoiceTrackingEligible, isFalse);
      expect(repo.reviewCounts[113], 1);

      await Future<void>.delayed(Duration.zero);
      expect(repo.clearedCount, greaterThanOrEqualTo(1));
    });

    test('undoLastIncrement and snapshot restore preserve Light Review state', () {
      final repo = _MemoryHifzRepository();
      final provider = HifzSessionProvider.review(
        repository: repo,
        granularity: ReviewGranularity.bySurah,
        targetParams: ReviewTargetParams.bySurah(
          startSurah: 112,
          endSurah: 114,
          reviewStyle: ReviewStyle.light,
          wordMaskMode: WordMaskMode.partial,
        ),
      );

      provider.incrementProgress();
      expect(provider.reviewTally, 1);
      provider.undoLastIncrement();
      expect(provider.reviewTally, 0);

      provider.incrementProgress();
      provider.advanceStepOrPhase();
      expect(provider.reviewStepIndex, 1);

      provider.undoLastIncrement();
      expect(provider.reviewStepIndex, 0);
      expect(provider.reviewPhase, ReviewPhase.visible);

      provider.restoreFromSnapshot(
        ActiveSessionSnapshot(
          sessionId: 'light-snap-1',
          sessionType: HifzSessionType.review,
          reviewGranularity: ReviewGranularity.bySurah,
          reviewTargetParams: ReviewTargetParams.bySurah(
            startSurah: 112,
            endSurah: 114,
            reviewStyle: ReviewStyle.light,
            wordMaskMode: WordMaskMode.hidden,
          ),
          currentStepIndex: 1,
          currentMode: 'visible',
          currentTally: 0,
          targetTally: 1,
          lastUpdatedTimestamp: 1700000000000,
        ),
      );

      expect(provider.isLightReview, isTrue);
      expect(provider.wordMaskMode, WordMaskMode.hidden);
      expect(provider.reviewStepIndex, 1);
      expect(provider.reviewPhase, ReviewPhase.visible);
      expect(provider.reviewTally, 0);
    });
  });

  group('CtcMatcher Live Word Alignment & Mistake Flagging', () {
    late CtcMatcher matcher;

    setUpAll(() async {
      matcher = await CtcMatcher.load();
    });

    test('evaluateLiveWordProgress matches prefix words incrementally without flagging current active word', () {
      // Surah 1 Ayah 2: "الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ" (4 words)
      final firstTwoWordsTokens = _tokensForWords(matcher, 1, 2, [0, 1]);
      final event = matcher.evaluateLiveWordProgress(
        surah: 1,
        expectedAyah: 2,
        candidateTokens: firstTwoWordsTokens,
      );

      expect(event, isNotNull);
      expect(event!.surah, 1);
      expect(event.ayah, 2);
      expect(event.totalWords, 4);
      expect(event.matchedIndices0, containsAll(<int>[0, 1]));
      expect(event.flaggedIndices0, isEmpty);
      expect(event.wordIndex1Based, greaterThanOrEqualTo(2));
    });

    test('evaluateLiveWordProgress flags skipped earlier word only after a later word matches', () {
      // Surah 1 Ayah 7 has >= 9 words; recite words 0, 1, SKIP 2, then 3, 4
      final data = matcher.ayahsByKey['1:7']!;
      expect(data.words.length, greaterThanOrEqualTo(6));
      final skippedMiddleTokens = _tokensForWords(matcher, 1, 7, [0, 1, 3, 4]);

      final event = matcher.evaluateLiveWordProgress(
        surah: 1,
        expectedAyah: 7,
        candidateTokens: skippedMiddleTokens,
      );

      expect(event, isNotNull);
      expect(event!.matchedIndices0, containsAll(<int>[0, 1, 3, 4]));
      expect(event.flaggedIndices0, contains(2));
      // Must never flag words >= highestMatchedW
      final highest = event.matchedIndices0.last;
      expect(event.flaggedIndices0.every((w) => w < highest), isTrue);
    });

    test('evaluateLiveWordProgress continues from where reciter left off (e.g. reciting only the missing last word)', () {
      // Surah 1 Ayah 2: 4 words (0, 1, 2, 3).
      // Step 1: Reciter speaks words 0, 1, 2 and pauses (missing last word 3).
      final firstThreeTokens = _tokensForWords(matcher, 1, 2, [0, 1, 2]);
      final step1 = matcher.evaluateLiveWordProgress(
        surah: 1,
        expectedAyah: 2,
        candidateTokens: firstThreeTokens,
      );
      expect(step1, isNotNull);
      expect(step1!.matchedIndices0, equals([0, 1, 2]));

      // Step 2: Reciter now speaks ONLY word 3 (the missing last word) without repeating words 0..2!
      final onlyLastWordTokens = _tokensForWords(matcher, 1, 2, [3]);
      final step2 = matcher.evaluateLiveWordProgress(
        surah: 1,
        expectedAyah: 2,
        candidateTokens: onlyLastWordTokens,
        alreadyMatchedWords0: step1.matchedIndices0.toSet(),
      );
      expect(step2, isNotNull);
      expect(step2!.matchedIndices0, equals([0, 1, 2, 3]));
      expect(step2.flaggedIndices0, isEmpty);
      expect(step2.wordIndex1Based, 4);
    });

    test('alignAyahToObs returns word-level matchedWordIndices0 and flaggedWordIndices0', () {
      final data = matcher.ayahsByKey['1:2']!;
      final fullTokens = matcher.getTargetTokens(1, 2)!;
      final obs = matcher.tokensToPhonemes(fullTokens);

      final align = matcher.alignAyahToObs(
        data,
        obs,
        requireLastWord: true,
        effectiveRecall: 0.70,
        effectiveScore: 0.70,
      );

      expect(align, isNotNull);
      expect(align!.totalWords, 4);
      expect(align.matchedWordIndices0, equals([0, 1, 2, 3]));
      expect(align.flaggedWordIndices0, isEmpty);
    });

    test('RecitationTrackerProvider tracks per-verse matched and flagged word sets', () {
      final tracker = RecitationTrackerProvider();

      tracker.handleEngineEventForTest(
        const RecitationWordProgressEvent(
          surah: 1,
          ayah: 7,
          wordIndex1Based: 5,
          totalWords: 9,
          matchedIndices0: [0, 1, 3, 4],
          flaggedIndices0: [2],
          partialTranscript: 'test',
        ),
      );

      expect(tracker.hasAnyWordHighlights, isTrue);
      expect(tracker.getMatchedWordsForVerse(1, 7), equals({0, 1, 3, 4}));
      expect(tracker.getFlaggedWordsForVerse(1, 7), equals({2}));
      expect(tracker.getTilawaTotalWordsForVerse(1, 7), 9);

      // Final match fills remaining non-flagged words while keeping flagged word 2 red
      tracker.handleEngineEventForTest(
        const RecitationMatchedEvent(
          surah: 1,
          ayah: 7,
          confidence: 0.92,
          matchedWordIndices0: [0, 1, 2, 3, 4, 5, 6, 7, 8],
          flaggedWordIndices0: [2],
          totalWords: 9,
        ),
      );
      expect(tracker.getFlaggedWordsForVerse(1, 7), equals({2}));
      expect(tracker.getMatchedWordsForVerse(1, 7)!.contains(2), isFalse);
      expect(tracker.getMatchedWordsForVerse(1, 7)!.contains(8), isTrue);

      tracker.flagVerseWords(1, 2, [1], totalWords: 4);
      expect(tracker.getFlaggedWordsForVerse(1, 2), equals({1}));

      tracker.clearWordHighlights(surah: 1, ayah: 7);
      expect(tracker.getMatchedWordsForVerse(1, 7), isNull);
      expect(tracker.getFlaggedWordsForVerse(1, 7), isNull);
      expect(tracker.getFlaggedWordsForVerse(1, 2), equals({1}));

      tracker.clearWordHighlights();
      expect(tracker.hasAnyWordHighlights, isFalse);
      tracker.dispose();
    });
  });

  group('Strict Web-Parity Matching & Stuck-Recitation Guards', () {
    late CtcMatcher matcher;

    setUpAll(() async {
      matcher = await CtcMatcher.load();
    });

    test('repeating opening words when stuck on 112:3 or 1:7 does NOT match later words', () {
      // 112:3: "لَمْ يَلِدْ وَلَمْ يُولَدْ" (4 words). User knows 0..1, forgets 2..3, repeats 0..1.
      final v112_3Open = _tokensForWords(matcher, 112, 3, [0, 1]);
      final progress112 = matcher.evaluateLiveWordProgress(
        surah: 112,
        expectedAyah: 3,
        candidateTokens: v112_3Open,
        alreadyMatchedWords0: const {0, 1},
      );
      if (progress112 != null) {
        expect(progress112.matchedIndices0, equals([0, 1]));
        expect(progress112.flaggedIndices0, isEmpty);
      }

      // 1:7: word 3 and word 6 are both "عَلَيْهِمْ". User reads 0..3, gets stuck on 4, repeats "عَلَيْهِمْ".
      final word3Alayhim = _tokensForWords(matcher, 1, 7, [3]);
      final progress1_7 = matcher.evaluateLiveWordProgress(
        surah: 1,
        expectedAyah: 7,
        candidateTokens: word3Alayhim,
        alreadyMatchedWords0: const {0, 1, 2, 3},
      );
      if (progress1_7 != null) {
        expect(progress1_7.matchedIndices0, equals([0, 1, 2, 3]));
        expect(progress1_7.matchedIndices0.contains(6), isFalse);
      }
    });

    test('accidental single word near end or dirty buffer tail does NOT reveal whole verse in RecitationEngine', () async {
      final events = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 7,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events.add,
      );

      // User reads words 0..3 of 1:7 (4/9 = 44%), gets stuck
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 7, [0, 1, 2, 3]),
        isFlush: false,
      );
      expect(events.whereType<RecitationMatchedEvent>(), isEmpty);

      // User stumbles/repeats random words and hits something matching word 8 (last word)
      final stumblePlusLastWord = [
        ..._tokensForWords(matcher, 1, 7, [0, 1, 2, 3]),
        ..._tokensForWords(matcher, 112, 4, [1, 2, 3]),
        ..._tokensForWords(matcher, 1, 7, [8]),
      ];
      await engine.processHifzTokensForTest(stumblePlusLastWord, isFlush: true);

      expect(
        events.whereType<RecitationMatchedEvent>(),
        isEmpty,
        reason: 'Forgetting words 4..7 and hitting only word 8 must never reveal 1:7',
      );
      expect(engine.currentExpectedAyah, 7);
    });

    test('forgetting later half of short verse (1:2) + accidental last word or starting next verse does NOT complete verse', () async {
      final events = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 2,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events.add,
      );

      // User reads only words 0, 1 of 1:2 (50%), pauses
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [0, 1]),
        isFlush: true,
      );
      expect(events.whereType<RecitationMatchedEvent>(), isEmpty);

      // User repeats or says only the final word 3 (skipping word 2) -> still 3/4 = 75% < 85% balanced!
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [3]),
        isFlush: true,
      );
      expect(
        events.whereType<RecitationMatchedEvent>(),
        isEmpty,
        reason: 'Missing word 2 in 4-word verse must not complete in Balanced (85%) mode',
      );

      // Even if user starts opening of 1:3 after only 50% of 1:2, must NOT reveal 1:2!
      events.clear();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 2,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events.add,
      );
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [0, 1]),
        isFlush: false,
      );
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 3, [0]),
        isFlush: false,
      );
      expect(events.whereType<RecitationMatchedEvent>(), isEmpty);
    });

    test('sensitivity levels enforce Web fractions (70% quickRecap, 85% balanced, 95% strict)', () async {
      // 1:7 has 9 words. Missing 1 middle word (8/9 = 88.9%): passes quickRecap & balanced, fails strict.
      final eightOfNine = _tokensForWords(matcher, 1, 7, [0, 1, 3, 4, 5, 6, 7, 8]);

      final balancedEvents = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 7,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: balancedEvents.add,
      );
      await engine.processHifzTokensForTest(eightOfNine, isFlush: true);
      final balancedMatches = balancedEvents.whereType<RecitationMatchedEvent>().toList();
      expect(balancedMatches, hasLength(1));
      expect(balancedMatches.first.flaggedWordIndices0, contains(2));

      // Strict requires 95% (9/9) -> 8/9 must NOT complete
      final strictEvents = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 7,
        sensitivity: RecitationSensitivity.strict,
        onEvent: strictEvents.add,
      );
      await engine.processHifzTokensForTest(eightOfNine, isFlush: true);
      expect(strictEvents.whereType<RecitationMatchedEvent>(), isEmpty);

      // Missing 2 middle words (7/9 = 77.8%): fails balanced (85%), passes quickRecap (70%)
      final sevenOfNine = _tokensForWords(matcher, 1, 7, [0, 1, 4, 5, 6, 7, 8]);
      final balancedEvents2 = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 7,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: balancedEvents2.add,
      );
      await engine.processHifzTokensForTest(sevenOfNine, isFlush: true);
      expect(balancedEvents2.whereType<RecitationMatchedEvent>(), isEmpty);

      final quickEvents = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 7,
        sensitivity: RecitationSensitivity.quickRecap,
        onEvent: quickEvents.add,
      );
      await engine.processHifzTokensForTest(sevenOfNine, isFlush: true);
      final quickMatches = quickEvents.whereType<RecitationMatchedEvent>().toList();
      expect(quickMatches, hasLength(1));
      expect(quickMatches.first.flaggedWordIndices0, containsAll([2, 3]));
    });

    test('genuine continuation after pause completes 1:2 on flush and stale chatter clears after 7.5s', () async {
      final events = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 2,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events.add,
      );

      // Step 1: Reciter says 0, 1, 2 (75%) and pauses
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [0, 1, 2]),
        isFlush: true,
      );
      expect(events.whereType<RecitationMatchedEvent>(), isEmpty);
      expect(engine.activeAyahMatchedWords0ForTest, equals({0, 1, 2}));

      // Simulate >= 7.5s of stuck repeating without new word progress: clears dirty buffer while preserving {0, 1, 2}
      engine.setLastNewWordProgressTimeForTest(
        DateTime.now().subtract(const Duration(seconds: 8)),
      );
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [0, 1]),
        isFlush: false,
      );
      expect(engine.accumulatedTokenCountForTest, 0);
      expect(engine.activeAyahMatchedWords0ForTest, equals({0, 1, 2}));

      // Step 2: Reciter remembers word 3 cleanly and pauses (isFlush: true) -> completes!
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [3]),
        isFlush: true,
      );
      final matches = events.whereType<RecitationMatchedEvent>().toList();
      expect(matches, hasLength(1));
      expect(matches.first.ayah, 2);
      expect(matches.first.matchedWordIndices0, equals([0, 1, 2, 3]));
      expect(matches.first.flaggedWordIndices0, isEmpty);
    });
  });
}
