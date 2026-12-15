import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/database/hifz_repository.dart';
import 'package:thai_quran_app/data/medina_mushaf_pages.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/data/quran_repository.dart';
import 'package:thai_quran_app/models/hifz_session_config.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/models/recitation_event.dart';
import 'package:thai_quran_app/providers/ble_remote_provider.dart';
import 'package:thai_quran_app/providers/hifz_session_provider.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';
import 'package:thai_quran_app/providers/notes_provider.dart';
import 'package:thai_quran_app/providers/recitation_tracker_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/translation_manager_provider.dart';
import 'package:thai_quran_app/screens/hifz_memorize_screen.dart';
import 'package:thai_quran_app/screens/mushaf_reader_screen.dart';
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

class _FakeQuranFoundationRepository extends QuranFoundationRepository {
  @override
  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async {
    final segments = getMedinaMushafPageData(pageNumber);
    final verses = <MushafVerse>[];
    final lines = <List<MushafWord>>[];
    int lineNo = 1;
    for (final seg in segments) {
      final surah = seg['surah']!;
      final start = seg['start']!;
      final end = seg['end']!;
      for (int v = start; v <= end; v++) {
        final key = '$surah:$v';
        final currentLine = lineNo;
        lineNo++;
        final words = <MushafWord>[
          MushafWord(
            text: 'كلمة',
            verseKey: key,
            lineNumber: currentLine,
            position: 1,
          ),
          MushafWord(
            text: 'آية',
            verseKey: key,
            lineNumber: currentLine,
            position: 2,
          ),
          MushafWord(
            text: '﴿$v﴾',
            verseKey: key,
            lineNumber: currentLine,
            position: 3,
          ),
        ];
        verses.add(
          MushafVerse(
            verseKey: key,
            surahId: surah.toString(),
            verseId: v.toString(),
            words: words,
          ),
        );
        lines.add(words);
      }
    }
    return MushafPage(
      mushafId: mushafId,
      pageNumber: pageNumber,
      verses: verses,
      lines: lines,
    );
  }
}

MushafLine? _findMushafLineForVerse(WidgetTester tester, String verseKey) {
  for (final widget in tester.widgetList<MushafLine>(find.byType(MushafLine))) {
    if (widget.line.any((w) => w.verseKey == verseKey)) {
      return widget;
    }
  }
  return null;
}

Future<void> _pumpReviewScreen(
  WidgetTester tester, {
  required ReviewGranularity granularity,
  required ReviewTargetParams targetParams,
  required RecitationTrackerProvider tracker,
  required SettingsProvider settings,
  required BleRemoteProvider ble,
}) async {
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<BleRemoteProvider>.value(value: ble),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider(create: (_) => MushafAudioProvider()),
        ChangeNotifierProvider(create: (_) => MushafReadingProvider()),
        ChangeNotifierProvider(create: (_) => NotesProvider()),
        ChangeNotifierProvider<RecitationTrackerProvider>.value(value: tracker),
        ChangeNotifierProvider(create: (_) => TranslationManagerProvider()),
      ],
      child: MaterialApp(
        home: HifzMemorizeScreen(
          quranRepository: QuranRepository(),
          foundationRepository: _FakeQuranFoundationRepository(),
          initialSessionType: HifzSessionType.review,
          reviewGranularity: granularity,
          reviewTargetParams: targetParams,
          surahNumber: targetParams.startSurah ?? targetParams.surahNumber ?? 112,
          startVerse: 1,
          endVerse: 4,
          chunkLongVerses: false,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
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
  GoogleFonts.config.allowRuntimeFetching = false;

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

    test('Test 1: zero-gap skipped word in evaluateLiveWordProgress and computeLightReviewWordVisualState', () {
      // Surah 1:7 has 9 words; recite 0, 1, SKIP 2, recite 3, 4
      final skippedMiddleTokens = _tokensForWords(matcher, 1, 7, [0, 1, 3, 4]);
      final progress = matcher.evaluateLiveWordProgress(
        surah: 1,
        expectedAyah: 7,
        candidateTokens: skippedMiddleTokens,
      );

      expect(progress, isNotNull);
      final highest = progress!.matchedIndices0.last;
      // Every word strictly before highestMatchedW MUST be in either matchedIndices0 or flaggedIndices0 (zero gaps)
      for (int w = 0; w < highest; w++) {
        final isMatched = progress.matchedIndices0.contains(w);
        final isFlagged = progress.flaggedIndices0.contains(w);
        expect(isMatched || isFlagged, isTrue, reason: 'Word $w behind $highest must not be a blank gap');
        expect(isMatched && isFlagged, isFalse);
      }
      expect(progress.flaggedIndices0, contains(2));

      // Even if UI only receives matchedIndices0 = {0, 3} with an empty flagged set,
      // computeLightReviewWordVisualState enforces zero-gap invariant -> words 1 & 2 are mistake (unmasked red)
      for (final skippedW in [1, 2]) {
        final state = computeLightReviewWordVisualState(
          surahId: 1,
          ayahNum: 7,
          wordIndex0: skippedW,
          displayWordCount: 9,
          tilawaTotalWords: 9,
          wordMaskMode: WordMaskMode.hidden,
          isPeekActive: false,
          isVerseRevealed: false,
          matchedIndices0: const {0, 3},
          flaggedWordIndices0: const <int>{},
        );
        expect(state.isMasked, isFalse);
        expect(state.highlight, WordVisualHighlight.mistake);
      }

      // Hinted word after highest matched renders as hint (unmasked)
      final hintedState = computeLightReviewWordVisualState(
        surahId: 1,
        ayahNum: 7,
        wordIndex0: 4,
        displayWordCount: 9,
        tilawaTotalWords: 9,
        wordMaskMode: WordMaskMode.hidden,
        isPeekActive: false,
        isVerseRevealed: false,
        matchedIndices0: const {0, 3},
        hintedIndices0: const {4},
      );
      expect(hintedState.isMasked, isFalse);
      expect(hintedState.highlight, WordVisualHighlight.hint);
    });

    test('Test 2: repeating opening words when stuck on 112:3 or 1:7 does NOT match later words', () {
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

    test('Test 3: accidental single word near end with <50% match or dirty stumble does NOT reveal verse', () async {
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

      // User reads words 0..3 of 1:7 (4/9 = 44% < 50%), gets stuck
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
        reason: 'Forgetting words 4..7 and stumbling before word 8 must never reveal 1:7',
      );
      expect(engine.currentExpectedAyah, 7);
    });

    test('Test 4: 50%+ with last word on flush reveals full verse with red marks and advances', () async {
      // Case A: 1:2 words [0, 1, 3] (3/4 = 75% + last word) on flush
      final events75 = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 2,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events75.add,
      );

      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [0, 1]),
        isFlush: false,
      );
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [3]),
        isFlush: true,
      );
      final matches75 = events75.whereType<RecitationMatchedEvent>().toList();
      expect(matches75, hasLength(1));
      expect(matches75.first.ayah, 2);
      expect(matches75.first.matchedWordIndices0, equals([0, 1, 3]));
      expect(matches75.first.flaggedWordIndices0, equals([2]));
      expect(engine.currentExpectedAyah, 3);

      // Case B: 1:2 words [0, 3] (2/4 = 50% + last word) on flush
      final events50 = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 2,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events50.add,
      );
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [0]),
        isFlush: false,
      );
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [3]),
        isFlush: true,
      );
      final matches50 = events50.whereType<RecitationMatchedEvent>().toList();
      expect(matches50, hasLength(1));
      expect(matches50.first.ayah, 2);
      expect(matches50.first.matchedWordIndices0, equals([0, 3]));
      expect(matches50.first.flaggedWordIndices0, equals([1, 2]));
      expect(engine.currentExpectedAyah, 3);
    });

    test('Test 5: seamless next-verse auto-advance settles V2 without RecitationSkippedEvent, while 2+ verse jump still emits skip', () async {
      // Part A: Read 50% of 1:2, then recite 1:3 -> auto-reveals 1:2 with red marks, matches 1:3, NO skip popup!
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

      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [0, 1]),
        isFlush: true,
      );
      expect(events.whereType<RecitationMatchedEvent>(), isEmpty);

      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(1, 3)!,
        isFlush: true,
      );

      expect(events.whereType<RecitationSkippedEvent>(), isEmpty);
      final matched = events.whereType<RecitationMatchedEvent>().toList();
      expect(matched.map((m) => m.ayah).toList(), equals([2, 3]));
      expect(matched.first.matchedWordIndices0, equals([0, 1]));
      expect(matched.first.flaggedWordIndices0, equals([2, 3]));
      expect(engine.currentExpectedAyah, 4);

      // Part B: Read 50% of 1:2, then recite opening of 1:3 (with 4-word verse 1:4->1:5 or 1:2->1:3)
      // Specifically test flow into opening of next verse (1:3 has 2 words; test 1:4 which has 3 words after 50% of 1:3, or 1:2 -> 1:3 opening)
      final flowEvents = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 1,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: flowEvents.add,
      );
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 1, [0, 1]),
        isFlush: false,
      );
      await engine.processHifzTokensForTest(
        _tokensForWords(matcher, 1, 2, [0, 1]),
        isFlush: true,
      );
      expect(flowEvents.whereType<RecitationSkippedEvent>(), isEmpty);
      final flowMatched = flowEvents.whereType<RecitationMatchedEvent>().toList();
      expect(flowMatched, hasLength(1));
      expect(flowMatched.first.ayah, 1);
      expect(flowMatched.first.matchedWordIndices0, equals([0, 1]));
      expect(flowMatched.first.flaggedWordIndices0, equals([2, 3]));
      expect(engine.currentExpectedAyah, 2);
      expect(engine.activeAyahMatchedWords0ForTest, containsAll([0, 1]));

      // Part C: Jumping 2+ verses ahead (1:2 -> 1:4) DOES still emit RecitationSkippedEvent
      final skipEvents = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 1,
        startAyah: 1,
        endAyah: 7,
        initialExpectedAyah: 2,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: skipEvents.add,
      );
      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(1, 4)!,
        isFlush: true,
      );
      final skips = skipEvents.whereType<RecitationSkippedEvent>().toList();
      expect(skips, hasLength(1));
      expect(skips.first.expectedAyah, 2);
      expect(skips.first.jumpedToAyah, 4);
    });

    test('Test 6: RecitationTrackerProvider.hintNextWord and revealAndFlagUnmatchedWords', () {
      final tracker = RecitationTrackerProvider();

      // Hint word 0 first when nothing is matched
      expect(tracker.hintNextWord(1, 2, totalWords: 4), 0);
      expect(tracker.getHintedWordsForVerse(1, 2), equals({0}));

      // Match words 0 and 1 via progress event -> clears hint on 0, next hint is 2
      tracker.handleEngineEventForTest(
        const RecitationWordProgressEvent(
          surah: 1,
          ayah: 2,
          wordIndex1Based: 2,
          totalWords: 4,
          matchedIndices0: [0, 1],
        ),
      );
      expect(tracker.getHintedWordsForVerse(1, 2), isNull);
      expect(tracker.hintNextWord(1, 2, totalWords: 4), 2);
      expect(tracker.getHintedWordsForVerse(1, 2), equals({2}));

      // Next hint skips already-hinted 2 and hints 3, then returns null when exhausted
      expect(tracker.hintNextWord(1, 2, totalWords: 4), 3);
      expect(tracker.hintNextWord(1, 2, totalWords: 4), isNull);

      // Reveal & flag marks unmatched words (2, 3) red and clears hints
      tracker.revealAndFlagUnmatchedWords(1, 2, totalWords: 4);
      expect(tracker.getMatchedWordsForVerse(1, 2), equals({0, 1}));
      expect(tracker.getFlaggedWordsForVerse(1, 2), equals({2, 3}));
      expect(tracker.getHintedWordsForVerse(1, 2), isNull);

      tracker.dispose();
    });

    test('CtcMatcher getRequiredWordCount and balanced 60% fraction work cleanly on 1-6+ word verses', () {
      expect(CtcMatcher.getMinWordFraction(RecitationSensitivity.balanced), 0.60);
      expect(CtcMatcher.getMinWordFraction(RecitationSensitivity.strict), 0.95);
      // 1:2 (4 words) -> 2, 1:1 (4 words) -> 2, 1:3 (2 words) -> 2, 1:7 (9 words) -> 5
      expect(matcher.getRequiredWordCount(1, 3), 2);
      expect(matcher.getRequiredWordCount(1, 2), 2);
      expect(matcher.getRequiredWordCount(1, 7), 5);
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

  group('Similar Consecutive Verses Anti-False-Skip Guards', () {
    late CtcMatcher matcher;

    setUpAll(() async {
      matcher = await CtcMatcher.load();
    });

    test('Al-Falaq 113:3 -> 113:4 -> 113:5: partial opening stays on 113:3, full 113:3 completes only 113:3, real skip to 113:4 settles 113:3', () async {
      // Case A: Reciting words 0..1 ("وَمِن شَرِّ") of 113:3 must stay on 113:3 (never advance to 113:4)
      final partialEvents = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 113,
        startAyah: 1,
        endAyah: 5,
        initialExpectedAyah: 3,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: partialEvents.add,
      );

      final w01 = _tokensForWords(matcher, 113, 3, [0, 1]);
      await engine.processHifzTokensForTest(w01, isFlush: false);
      expect(partialEvents.whereType<RecitationMatchedEvent>(), isEmpty);
      expect(engine.currentExpectedAyah, 3);

      await engine.processHifzTokensForTest(const [], isFlush: true);
      expect(partialEvents.whereType<RecitationMatchedEvent>(), isEmpty);
      expect(engine.currentExpectedAyah, 3);
      expect(engine.activeAyahMatchedWords0ForTest, equals({0, 1}));

      // Case B: Reciting full 113:3 completes ONLY 113:3, sets expectedAyah == 4, and leaves 113:4 clean
      final full113_3Events = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 113,
        startAyah: 1,
        endAyah: 5,
        initialExpectedAyah: 3,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: full113_3Events.add,
      );
      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(113, 3)!,
        isFlush: true,
      );
      final matched113_3 = full113_3Events.whereType<RecitationMatchedEvent>().toList();
      expect(matched113_3.map((e) => e.ayah).toList(), equals([3]));
      expect(engine.currentExpectedAyah, 4);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);

      // Case C: Genuinely skipping 113:3 and reciting full 113:4 settles 113:3 (red) and completes 113:4
      final skipEvents = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 113,
        startAyah: 1,
        endAyah: 5,
        initialExpectedAyah: 3,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: skipEvents.add,
      );
      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(113, 4)!,
        isFlush: true,
      );
      expect(skipEvents.whereType<RecitationSkippedEvent>(), isEmpty);
      final skipMatched = skipEvents.whereType<RecitationMatchedEvent>().toList();
      expect(skipMatched.map((e) => e.ayah).toList(), equals([3, 4]));
      expect(skipMatched.first.matchedWordIndices0, isEmpty);
      expect(skipMatched.first.flaggedWordIndices0, equals([0, 1, 2, 3, 4]));
      expect(engine.currentExpectedAyah, 5);
    });

    test('Al-Inshirah 94:5 -> 94:6: full 94:5 and dropped-fa 94:5 both complete ONLY 94:5', () async {
      final engine = RecitationEngine();

      // Full 94:5
      final eventsFull = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 94,
        startAyah: 1,
        endAyah: 8,
        initialExpectedAyah: 5,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: eventsFull.add,
      );
      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(94, 5)!,
        isFlush: true,
      );
      expect(
        eventsFull.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([5]),
      );
      expect(engine.currentExpectedAyah, 6);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);

      // Dropped opening letter ("إِنَّ مَعَ الْعُسْرِ يُسْرًا", identical to 94:6) when expecting 94:5
      final eventsDroppedFa = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 94,
        startAyah: 1,
        endAyah: 8,
        initialExpectedAyah: 5,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: eventsDroppedFa.add,
      );
      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(94, 6)!,
        isFlush: true,
      );
      expect(eventsDroppedFa.whereType<RecitationSkippedEvent>(), isEmpty);
      expect(
        eventsDroppedFa.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([5]),
      );
      expect(engine.currentExpectedAyah, 6);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);

      // Reciting 94:5 AND 94:6 back-to-back in one flush DOES complete both 94:5 and 94:6
      final eventsBoth = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 94,
        startAyah: 1,
        endAyah: 8,
        initialExpectedAyah: 5,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: eventsBoth.add,
      );
      await engine.processHifzTokensForTest(
        [
          ...matcher.getTargetTokens(94, 5)!,
          ...matcher.getTargetTokens(94, 6)!,
        ],
        isFlush: true,
      );
      expect(
        eventsBoth.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([5, 6]),
      );
      expect(engine.currentExpectedAyah, 7);
    });

    test('At-Takathur 102:3 -> 102:4: reciting 102:3 completes ONLY 102:3', () async {
      final events = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 102,
        startAyah: 1,
        endAyah: 8,
        initialExpectedAyah: 3,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events.add,
      );

      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(102, 3)!,
        isFlush: true,
      );

      expect(
        events.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([3]),
      );
      expect(engine.currentExpectedAyah, 4);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);
    });

    test('Al-Kafirun 109:3 -> 109:4 -> 109:5: each verse completes only itself', () async {
      final events = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 109,
        startAyah: 1,
        endAyah: 6,
        initialExpectedAyah: 3,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events.add,
      );

      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(109, 3)!,
        isFlush: true,
      );
      expect(
        events.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([3]),
      );
      expect(engine.currentExpectedAyah, 4);

      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(109, 4)!,
        isFlush: true,
      );
      expect(
        events.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([3, 4]),
      );
      expect(engine.currentExpectedAyah, 5);
    });

    test('An-Nas 114:1 -> 114:2 -> 114:3: reciting 114:1 and 114:2 each leaves next verse clean', () async {
      final events = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 114,
        startAyah: 1,
        endAyah: 6,
        initialExpectedAyah: 1,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events.add,
      );

      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(114, 1)!,
        isFlush: true,
      );
      expect(
        events.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([1]),
      );
      expect(engine.currentExpectedAyah, 2);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);

      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(114, 2)!,
        isFlush: true,
      );
      expect(
        events.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([1, 2]),
      );
      expect(engine.currentExpectedAyah, 3);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);

      // Trailing echo/Madd of 114:1's ending ("النَّاسِ" repeated) must NOT bleed into 114:2
      final echoEvents = <RecitationEvent>[];
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 114,
        startAyah: 1,
        endAyah: 6,
        initialExpectedAyah: 1,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: echoEvents.add,
      );
      await engine.processHifzTokensForTest(
        [
          ...matcher.getTargetTokens(114, 1)!,
          ..._tokensForWords(matcher, 114, 1, [3]),
        ],
        isFlush: true,
      );
      expect(
        echoEvents.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([1]),
      );
      expect(engine.currentExpectedAyah, 2);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);
    });

    test('Al-Qariah 101:1 -> 101:2 -> 101:3: reciting 101:1 and 101:2 each completes only itself', () async {
      final events = <RecitationEvent>[];
      final engine = RecitationEngine();
      engine.setHifzModeForTest(
        matcher: matcher,
        surah: 101,
        startAyah: 1,
        endAyah: 11,
        initialExpectedAyah: 1,
        sensitivity: RecitationSensitivity.balanced,
        onEvent: events.add,
      );

      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(101, 1)!,
        isFlush: true,
      );
      expect(
        events.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([1]),
      );
      expect(engine.currentExpectedAyah, 2);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);

      await engine.processHifzTokensForTest(
        matcher.getTargetTokens(101, 2)!,
        isFlush: true,
      );
      expect(
        events.whereType<RecitationMatchedEvent>().map((e) => e.ayah).toList(),
        equals([1, 2]),
      );
      expect(engine.currentExpectedAyah, 3);
      expect(engine.activeAyahMatchedWords0ForTest, isEmpty);
    });
  });

  group('Multi-Surah Review & Light Review State/Page Transition Fixes', () {
    test('RecitationTrackerProvider preserves highlights with preserveHighlights: true and tracks surah on updateActiveRange', () async {
      final tracker = RecitationTrackerProvider();

      tracker.handleEngineEventForTest(
        const RecitationMatchedEvent(
          surah: 112,
          ayah: 1,
          confidence: 0.95,
          matchedWordIndices0: [0, 1, 2, 3],
          totalWords: 4,
        ),
      );
      tracker.flagVerseWords(112, 2, [1], totalWords: 2);

      // updateActiveRange updates _activeTrackingSurah without clearing prior surah highlights
      tracker.updateActiveRange(
        surah: 113,
        startAyah: 1,
        endAyah: 5,
        initialExpectedAyah: 1,
      );
      expect(tracker.activeTrackingSurahForTest, 113);
      expect(tracker.currentExpectedAyah, 1);
      expect(tracker.getMatchedWordsForVerse(112, 1), equals({0, 1, 2, 3}));
      expect(tracker.getFlaggedWordsForVerse(112, 2), equals({1}));

      // startTracking with preserveHighlights: true keeps 112 highlights even when switching to 114
      try {
        await tracker.startTracking(
          surah: 114,
          startAyah: 1,
          endAyah: 6,
          initialExpectedAyah: 1,
          preserveHighlights: true,
        );
      } catch (_) {
        // Native audio/ONNX channel unavailable in unit tests; highlight handling runs before startListening.
      }
      expect(tracker.activeTrackingSurahForTest, 114);
      expect(tracker.getMatchedWordsForVerse(112, 1), equals({0, 1, 2, 3}));
      expect(tracker.getFlaggedWordsForVerse(112, 2), equals({1}));

      // startTracking with preserveHighlights: false on a new surah clears prior highlights
      try {
        await tracker.startTracking(
          surah: 113,
          startAyah: 1,
          endAyah: 5,
          initialExpectedAyah: 1,
          preserveHighlights: false,
        );
      } catch (_) {}
      expect(tracker.activeTrackingSurahForTest, 113);
      expect(tracker.hasAnyWordHighlights, isFalse);

      tracker.dispose();
    });

    testWidgets(
      'Multi-surah Light Review crossing multi-page surah (Surah 100 p.599->600 to Surah 101 p.600) stays on page 600',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'languageCode': 'en',
          'voice_recitation_enabled': false,
        });
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = SettingsProvider();
        final tracker = RecitationTrackerProvider();
        final ble = BleRemoteProvider(autoConnect: false);
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await settings.setVoiceRecitationEnabled(false);
        });
        addTearDown(() {
          settings.dispose();
          ble.dispose();
        });

        await _pumpReviewScreen(
          tester,
          granularity: ReviewGranularity.bySurah,
          targetParams: ReviewTargetParams.bySurah(
            startSurah: 100,
            endSurah: 103,
            reviewStyle: ReviewStyle.light,
            wordMaskMode: WordMaskMode.hidden,
          ),
          tracker: tracker,
          settings: settings,
          ble: ble,
        );

        // Starts on Surah 100 at Medina Mushaf page 599 (index 598)
        final pagerFinder = find.byKey(const ValueKey('hifz_review_mushaf_pager'));
        expect(pagerFinder, findsOneWidget);
        final pager = tester.widget<PageView>(pagerFinder);
        expect(pager.controller!.page?.round(), 598);
        expect(find.byKey(const ValueKey('review_page_599')), findsOneWidget);

        // User reads Surah 100 across pages 599 -> 600
        pager.controller!.jumpToPage(599);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(pager.controller!.page?.round(), 599);
        expect(find.byKey(const ValueKey('review_page_600')), findsOneWidget);

        // Finish Surah 100 via tally -> advances to Surah 101 (starts on page 600)
        await tester.tap(find.textContaining('0/1'));
        await tester.pump();
        // Transition banner announces next surah
        expect(find.textContaining('101'), findsWidgets);
        await tester.pump(const Duration(milliseconds: 1700));
        await tester.pump(const Duration(milliseconds: 100));

        // Must stay on page 600 (Surah 101), NEVER jump ahead to page 601 (Surah 103)!
        expect(pager.controller!.page?.round(), 599);
        expect(find.byKey(const ValueKey('review_page_600')), findsOneWidget);
        expect(find.byKey(const ValueKey('review_page_601')), findsNothing);
        expect(find.textContaining('101'), findsWidgets);
      },
    );

    testWidgets(
      'Multi-surah Light Review on shared page 604 preserves Surah 112 revealed state and highlights when advancing to Surah 113 and on Undo',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'languageCode': 'en',
          'voice_recitation_enabled': false,
        });
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = SettingsProvider();
        final tracker = RecitationTrackerProvider();
        final ble = BleRemoteProvider(autoConnect: false);
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await settings.setVoiceRecitationEnabled(false);
        });
        addTearDown(() {
          settings.dispose();
          ble.dispose();
        });

        await _pumpReviewScreen(
          tester,
          granularity: ReviewGranularity.bySurah,
          targetParams: ReviewTargetParams.bySurah(
            startSurah: 112,
            endSurah: 114,
            reviewStyle: ReviewStyle.light,
            wordMaskMode: WordMaskMode.hidden,
          ),
          tracker: tracker,
          settings: settings,
          ble: ble,
        );

        expect(find.byKey(const ValueKey('review_page_604')), findsOneWidget);

        // Initially Surah 112 is active (emerald-tinted mask), Surah 113 & 114 are upcoming (neutral muted mask)
        final line112Before = _findMushafLineForVerse(tester, '112:1')!;
        final line113Before = _findMushafLineForVerse(tester, '113:1')!;
        expect(line112Before.isWordHidden!('112:1', 1), isTrue);
        expect(line113Before.isWordHidden!('113:1', 1), isTrue);
        final activeMaskColor = line112Before.hiddenWordBackgroundColor!('112:1', 1);
        final upcomingMaskColor = line113Before.hiddenWordBackgroundColor!('113:1', 1);
        expect(activeMaskColor, isNotNull);
        expect(upcomingMaskColor, isNotNull);
        expect(activeMaskColor, isNot(equals(upcomingMaskColor)));

        // Simulate word-level match + mistake on Surah 112 while reciting
        tracker.handleEngineEventForTest(
          const RecitationMatchedEvent(
            surah: 112,
            ayah: 1,
            confidence: 0.95,
            matchedWordIndices0: [0, 1],
            totalWords: 2,
          ),
        );
        tracker.handleEngineEventForTest(
          const RecitationMatchedEvent(
            surah: 112,
            ayah: 2,
            confidence: 0.90,
            matchedWordIndices0: [1],
            flaggedWordIndices0: [0],
            totalWords: 2,
          ),
        );
        await tester.pump();

        // Complete Surah 112 via tally -> transitions to Surah 113
        await tester.tap(find.textContaining('0/1'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1700));
        await tester.pump(const Duration(milliseconds: 100));

        // Now Surah 113 is active; Surah 112 MUST stay revealed with its green/red highlights!
        final line112After = _findMushafLineForVerse(tester, '112:1')!;
        final line112v2After = _findMushafLineForVerse(tester, '112:2')!;
        final line112v4After = _findMushafLineForVerse(tester, '112:4')!;
        final line113After = _findMushafLineForVerse(tester, '113:1')!;
        final line114After = _findMushafLineForVerse(tester, '114:1')!;

        expect(line112After.isWordHidden!('112:1', 1), isFalse);
        expect(line112After.isWordHighlighted!('112:1', 1), isTrue);
        expect(line112v2After.isWordMistake!('112:2', 1), isTrue);
        expect(line112v4After.isWordHidden!('112:4', 1), isFalse);
        expect(line112v4After.isWordHighlighted!('112:4', 1), isTrue);

        // Surah 113 is now the active masked surah; Surah 114 remains upcoming neutral masked
        expect(line113After.isWordHidden!('113:1', 1), isTrue);
        expect(line114After.isWordHidden!('114:1', 1), isTrue);
        expect(
          line113After.hiddenWordBackgroundColor!('113:1', 1),
          equals(activeMaskColor),
        );
        expect(
          line114After.hiddenWordBackgroundColor!('114:1', 1),
          equals(upcomingMaskColor),
        );

        // Complete Surah 113 via step-by-step Ayah reveal (exercises _completeRevealedRound + 950ms/1600ms transition guard)
        for (int ayah = 1; ayah <= 5; ayah++) {
          await tester.tap(find.text('Ayah $ayah'));
          await tester.pump();
        }
        // At 1000ms (> 950ms _completeRevealedRound delay, < 1600ms step transition), transition banner must still hold
        // and Surah 112 & 113 must remain revealed (950ms timer must not wipe highlights early!)
        await tester.pump(const Duration(milliseconds: 1000));
        expect(find.textContaining('114'), findsWidgets);
        expect(_findMushafLineForVerse(tester, '112:1')!.isWordHidden!('112:1', 1), isFalse);
        expect(_findMushafLineForVerse(tester, '113:1')!.isWordHidden!('113:1', 1), isFalse);

        // Complete the remaining 700ms so step transitions cleanly to Surah 114
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump(const Duration(milliseconds: 100));
        expect(_findMushafLineForVerse(tester, '112:1')!.isWordHidden!('112:1', 1), isFalse);
        expect(_findMushafLineForVerse(tester, '113:1')!.isWordHidden!('113:1', 1), isFalse);
        expect(_findMushafLineForVerse(tester, '114:1')!.isWordHidden!('114:1', 1), isTrue);

        // Undo from Surah 114 -> goes back to Surah 113 (clears 113) while keeping Surah 112 revealed!
        await tester.tap(find.byTooltip('Undo last tally'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final line112AfterUndo = _findMushafLineForVerse(tester, '112:1')!;
        final line113AfterUndo = _findMushafLineForVerse(tester, '113:1')!;
        expect(line112AfterUndo.isWordHidden!('112:1', 1), isFalse);
        expect(line112AfterUndo.isWordHighlighted!('112:1', 1), isTrue);
        expect(line113AfterUndo.isWordHidden!('113:1', 1), isTrue);
        expect(tracker.getMatchedWordsForVerse(112, 1), equals({0, 1}));

        // Unmount screen and dispose tracker before testWidgets verifies pending timers
        await tester.pumpWidget(const SizedBox.shrink());
        tracker.dispose();
      },
    );

    testWidgets(
      'Standard Review on shared page 604 does NOT hide completed Surah 112 during Surah 113 hidden phase',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'languageCode': 'en',
          'voice_recitation_enabled': false,
        });
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = SettingsProvider();
        final tracker = RecitationTrackerProvider();
        final ble = BleRemoteProvider(autoConnect: false);
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await settings.setVoiceRecitationEnabled(false);
        });
        addTearDown(() {
          settings.dispose();
          ble.dispose();
        });

        await _pumpReviewScreen(
          tester,
          granularity: ReviewGranularity.bySurah,
          targetParams: ReviewTargetParams.bySurah(
            startSurah: 112,
            endSurah: 114,
            reviewStyle: ReviewStyle.standard,
          ),
          tracker: tracker,
          settings: settings,
          ble: ble,
        );

        Future<void> completeStandardPhase() async {
          await tester.tap(find.textContaining('Tally  0/2'));
          await tester.pump();
          await tester.tap(find.textContaining('Tally  1/2'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 1700));
          await tester.pump(const Duration(milliseconds: 100));
        }

        // Complete Surah 112 visible -> hidden -> advance to Surah 113 visible -> hidden
        await completeStandardPhase();
        await completeStandardPhase();
        await completeStandardPhase();

        expect(find.text('Hidden'), findsOneWidget);
        final line112 = _findMushafLineForVerse(tester, '112:1')!;
        final line113 = _findMushafLineForVerse(tester, '113:1')!;
        final line114 = _findMushafLineForVerse(tester, '114:1')!;

        expect(line113.isWordHidden!('113:1', 1), isTrue);
        expect(line112.isWordHidden!('112:1', 1), isFalse);
        expect(line114.isWordHidden!('114:1', 1), isFalse);
      },
    );

    testWidgets(
      'Completing Surah review keeps Mushaf on finished Surah instead of jumping to Al-Fatihah',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final tracker = RecitationTrackerProvider();
        final settings = SettingsProvider();
        final ble = BleRemoteProvider(autoConnect: false);
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await settings.setVoiceRecitationEnabled(false);
        });
        addTearDown(() {
          settings.dispose();
          ble.dispose();
        });

        await _pumpReviewScreen(
          tester,
          granularity: ReviewGranularity.bySurah,
          targetParams: ReviewTargetParams.bySurah(
            startSurah: 114,
            endSurah: 114,
            reviewStyle: ReviewStyle.light,
          ),
          tracker: tracker,
          settings: settings,
          ble: ble,
        );

        // Complete the single light-review step for Surah 114 (page 604).
        await tester.tap(find.textContaining('Tally  0/1'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1700));
        await tester.pump(const Duration(milliseconds: 100));

        // Completion banner shows, and Mushaf MUST remain on Surah 114 (page 604),
        // NOT jump to page 1 (Al-Fatihah).
        expect(find.textContaining('Review Complete'), findsOneWidget);
        expect(_findMushafLineForVerse(tester, '114:1'), isNotNull);
        expect(_findMushafLineForVerse(tester, '1:1'), isNull);
      },
    );
  });
}
