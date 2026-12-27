import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thai_quran_app/data/medina_mushaf_pages.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        publishableKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(),
        ),
      );
    } catch (_) {
      // Ignore if already initialized in the test isolate.
    }
  });

  group('Medina & IndoPak 15-Line Mushaf page tables', () {
    const editionConfigs = [
      (label: 'V1 (1405H)', mushafId: 2, expectedPages: 604),
      (label: 'V2 (1422H)', mushafId: 1, expectedPages: 604),
      (label: 'V4 (1439H+)', mushafId: 19, expectedPages: 604),
      (label: 'IndoPak 15-Line (Majeedi)', mushafId: 6, expectedPages: 610),
    ];

    test('total pages and contiguous 6,236-verse coverage for V1, V2, V4, and IndoPak', () {
      expect(medinaMushafPages.length, 604);
      expect(medinaV2PageStarts.length, 604);
      expect(indopak15PageStarts.length, 610);
      expect(getPagesCountForMushaf(null), 604);

      for (final cfg in editionConfigs) {
        expect(
          getPagesCountForMushaf(cfg.mushafId),
          cfg.expectedPages,
          reason: '${cfg.label} page count mismatch',
        );
        expect(
          mushafTypeById(cfg.mushafId).pageCount,
          cfg.expectedPages,
          reason: '${cfg.label} MushafType pageCount mismatch',
        );

        var totalVerses = 0;
        var expectedSurah = 1;
        var expectedVerse = 1;

        for (var page = 1; page <= cfg.expectedPages; page++) {
          final portions = getMedinaMushafPageData(page, mushafId: cfg.mushafId);
          expect(
            portions,
            isNotEmpty,
            reason: '${cfg.label} page $page should have verses',
          );
          for (final portion in portions) {
            final surah = portion['surah']!;
            final start = portion['start']!;
            final end = portion['end']!;
            expect(surah, expectedSurah, reason: '${cfg.label} page $page surah order');
            expect(start, expectedVerse, reason: '${cfg.label} page $page verse start');
            expect(end, greaterThanOrEqualTo(start));
            expect(end, lessThanOrEqualTo(getSurahVerseCount(surah)));

            totalVerses += (end - start + 1);
            if (end == getSurahVerseCount(surah)) {
              expectedSurah++;
              expectedVerse = 1;
            } else {
              expectedVerse = end + 1;
            }
          }
        }

        expect(totalVerses, 6236, reason: '${cfg.label} total verses');
        expect(expectedSurah, 115, reason: '${cfg.label} should finish Surah 114');
        expect(expectedVerse, 1);
        expect(getMedinaMushafPageData(0, mushafId: cfg.mushafId), isEmpty);
        expect(
          getMedinaMushafPageData(cfg.expectedPages + 1, mushafId: cfg.mushafId),
          isEmpty,
        );
      }
    });

    test('Surah 1 and Surah 114 boundaries across V1, V2, V4, and IndoPak 610', () {
      for (final cfg in editionConfigs) {
        final s1 = getMedinaSurahPageRange(1, mushafId: cfg.mushafId);
        expect(s1, (startPage: 1, endPage: 1), reason: '${cfg.label} Surah 1');
        expect(getMedinaMushafPageNumber(1, 1, mushafId: cfg.mushafId), 1);
        expect(getMedinaMushafPageNumber(1, 7, mushafId: cfg.mushafId), 1);

        final s114 = getMedinaSurahPageRange(114, mushafId: cfg.mushafId);
        expect(
          s114,
          (startPage: cfg.expectedPages, endPage: cfg.expectedPages),
          reason: '${cfg.label} Surah 114',
        );
        expect(
          getMedinaMushafPageNumber(114, 1, mushafId: cfg.mushafId),
          cfg.expectedPages,
        );
        expect(
          getMedinaMushafPageNumber(114, 6, mushafId: cfg.mushafId),
          cfg.expectedPages,
        );

        final starts = getSurahStartPagesForMushaf(cfg.mushafId);
        expect(starts.length, 114);
        expect(starts.first, 1);
        expect(starts.last, cfg.expectedPages);

        var prevStart = 1;
        for (var s = 1; s <= 114; s++) {
          final range = getMedinaSurahPageRange(s, mushafId: cfg.mushafId);
          expect(range.startPage, starts[s - 1]);
          expect(range.startPage, greaterThanOrEqualTo(prevStart));
          expect(range.endPage, greaterThanOrEqualTo(range.startPage));
          expect(range.endPage, lessThanOrEqualTo(cfg.expectedPages));
          prevStart = range.startPage;
        }
      }
    });

    test('Juz 1..30 boundaries across V1, V2, V4, and IndoPak 610', () {
      const expectedMedinaJuzStarts = [
        1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
        201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
        402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
      ];

      expect(juzVerseStarts.length, 30);

      for (final mushafId in [2, 1, 19]) {
        expect(
          getJuzStartPagesForMushaf(mushafId),
          expectedMedinaJuzStarts,
          reason: 'Medina mushafId $mushafId Juz 1..30 starts',
        );
      }

      final indopakJuzStarts = getJuzStartPagesForMushaf(6);
      expect(indopakJuzStarts.length, 30);
      expect(indopakJuzStarts.first, 1);
      expect(indopakJuzStarts.last, 586);

      for (final cfg in editionConfigs) {
        final juzStarts = getJuzStartPagesForMushaf(cfg.mushafId);
        for (var i = 0; i < 30; i++) {
          final page = juzStarts[i];
          if (i > 0) {
            expect(
              page,
              greaterThan(juzStarts[i - 1]),
              reason: '${cfg.label} Juz ${i + 1} should strictly advance',
            );
          }
          expect(page, inInclusiveRange(1, cfg.expectedPages));

          final (surah, verse) = juzVerseStarts[i];
          expect(
            getMedinaMushafPageNumber(surah, verse, mushafId: cfg.mushafId),
            page,
          );
          final data = getMedinaMushafPageData(page, mushafId: cfg.mushafId);
          final containsStart = data.any(
            (p) =>
                p['surah'] == surah &&
                verse >= p['start']! &&
                verse <= p['end']!,
          );
          expect(
            containsStart,
            isTrue,
            reason: '${cfg.label} page $page should contain Juz ${i + 1} start $surah:$verse',
          );
        }
      }
    });

    test('Khatam 1..604 -> 1..610 and Juz 30 582..604 -> 586..610 goal mapping', () {
      expect(
        resolveMushafGoalDisplayRange(1, 604, activeMushafId: 6),
        (startPage: 1, targetPage: 610),
      );
      expect(
        resolveMushafGoalDisplayRange(1, 604, activeMushafId: 1),
        (startPage: 1, targetPage: 604),
      );
      expect(
        resolveMushafGoalDisplayRange(1, 604, activeMushafId: 19),
        (startPage: 1, targetPage: 604),
      );

      expect(
        resolveMushafGoalDisplayRange(582, 604, activeMushafId: 6),
        (startPage: 586, targetPage: 610),
      );
      expect(
        resolveMushafGoalDisplayRange(582, 604, activeMushafId: 2),
        (startPage: 582, targetPage: 604),
      );
    });

    test('monotonic canonical<->display round-trip mapping across Khatam and Juz 30', () {
      for (final cfg in editionConfigs) {
        for (final bounds in const [(1, 604), (582, 604)]) {
          final canonStart = bounds.$1;
          final canonEnd = bounds.$2;
          final range = resolveMushafGoalDisplayRange(
            canonStart,
            canonEnd,
            activeMushafId: cfg.mushafId,
          );

          expect(
            mapCanonicalGoalPageToDisplay(
              canonStart,
              canonStart,
              canonEnd,
              activeMushafId: cfg.mushafId,
            ),
            range.startPage,
          );
          final expectedCanonEndDisplay = cfg.mushafId == 6 ? 609 : range.targetPage;
          expect(
            mapCanonicalGoalPageToDisplay(
              canonEnd,
              canonStart,
              canonEnd,
              activeMushafId: cfg.mushafId,
            ),
            expectedCanonEndDisplay,
          );

          var prevDisplay = range.startPage;
          for (var c = canonStart; c <= canonEnd; c++) {
            final d = mapCanonicalGoalPageToDisplay(
              c,
              canonStart,
              canonEnd,
              activeMushafId: cfg.mushafId,
            );
            expect(d, inInclusiveRange(range.startPage, range.targetPage));
            expect(
              d,
              greaterThanOrEqualTo(prevDisplay),
              reason: '${cfg.label} canonical->display must be monotonic at c=$c',
            );
            prevDisplay = d;

            if (cfg.mushafId == 2) {
              expect(
                mapDisplayGoalPageToCanonical(
                  d,
                  canonStart,
                  canonEnd,
                  activeMushafId: cfg.mushafId,
                ),
                c,
              );
            }
          }

          expect(
            mapDisplayGoalPageToCanonical(
              range.startPage,
              canonStart,
              canonEnd,
              activeMushafId: cfg.mushafId,
            ),
            canonStart,
          );
          expect(
            mapDisplayGoalPageToCanonical(
              range.targetPage,
              canonStart,
              canonEnd,
              activeMushafId: cfg.mushafId,
            ),
            canonEnd,
          );

          var prevCanon = canonStart;
          for (var d = range.startPage; d <= range.targetPage; d++) {
            final c = mapDisplayGoalPageToCanonical(
              d,
              canonStart,
              canonEnd,
              activeMushafId: cfg.mushafId,
            );
            expect(c, inInclusiveRange(canonStart, canonEnd));
            expect(
              c,
              greaterThanOrEqualTo(prevCanon),
              reason: '${cfg.label} display->canonical must be monotonic at d=$d',
            );
            prevCanon = c;
          }
        }
      }
    });
  });

  group('IndoPak 610 repository and MushafReadingProvider integration', () {
    test('QuranFoundationRepository serves bundled IndoPakNastaleeq without network font loading', () async {
      final repo = QuranFoundationRepository();
      expect(repo.getFontFamily(6, 1), 'IndoPakNastaleeq');
      expect(repo.getFontFamily(6, 610), 'IndoPakNastaleeq');
      expect(repo.getFontUrl(6, 1), isNull);
      expect(repo.getFontUrl(6, 610), isNull);
      expect(DynamicFontLoader.isFontLoaded('IndoPakNastaleeq'), isTrue);
      expect(await repo.loadFontForPage(mushafId: 6, pageNumber: 610), isTrue);

      final mockPageJson = jsonEncode({
        'verses': [
          {
            'verse_key': '1:1',
            'words': [
              {
                'position': 1,
                'line_number': 1,
                'text_indopak_nastaleeq': 'بِسْمِ\u0672\u06df\u06ed',
                'text_indopak': 'fallback_indopak',
                'text_uthmani': 'fallback_uthmani',
              },
            ],
          },
        ],
      });
      SharedPreferences.setMockInitialValues({
        'quran_foundation_cache_v7:page:6:6:1': mockPageJson,
        'quran_foundation_cache_v7:page:6:6:2': mockPageJson,
        'quran_foundation_cache_v7:page:6:6:3': mockPageJson,
      });
      final page = await repo.fetchPage(mushafId: 6, pageNumber: 1);
      expect(page.verses.single.words.single.text, 'بِسْمِ\u0672\u06df\u06ed');
    });

    test('MushafReadingProvider projects canonical goals, free-read 610 pages, and recent surahs for mushafId 6', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = MushafReadingProvider();
      while (!provider.isLoaded) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(visibleMushafTypeIds.contains(6), isTrue);
      await provider.setDisplayMushafId(6);
      expect(provider.preferredMedinaMushafId(), 6);

      final free6 = provider.freeReadProfileForMushaf(6);
      expect(free6.targetPage, 610);

      // Recording page 610 in free-read IndoPak must not clamp to 604.
      await provider.recordFreeReadPage(pageNumber: 610, mushafId: 6, surahId: 114);
      expect(provider.freeReadProfileForMushaf(6).lastViewedPage, 610);

      // Recording Surah 78 beyond opening page 586 on mushafId 6 is discoverable by latestRecentForSurah.
      await provider.recordFreeReadPage(pageNumber: 587, mushafId: 6, surahId: 78);
      final nabaRecent = provider.latestRecentForSurah(78);
      expect(nabaRecent?.mushafId, 6);
      expect(nabaRecent?.pageNumber, 587);

      // Canonical Juz 30 goal (582..604) projects to 586..610 on mushafId 6 and maps back to 604.
      await provider.createPageRangeProfile(
        name: 'Juz 30',
        mushafId: 2,
        startPage: 582,
        targetPage: 604,
        planMode: 'by_juz',
      );
      final goal = provider.activeCustomProfiles.first;
      expect(provider.effectiveMushafIdForProfile(goal), 6);
      expect(
        provider.displayPagesForProfile(goal),
        (startPage: 586, targetPage: 610, currentPage: 586, lastViewedPage: 586),
      );
      expect(provider.canonicalPageFromDisplay(goal, 610), 604);

      await provider.updateDisplayProgress(
        profileId: goal.id,
        displayPageNumber: 610,
        displayMushafId: 6,
        surahId: 114,
      );
      expect(provider.profileById(goal.id)?.isComplete, isTrue);
      expect(provider.profileById(goal.id)?.currentPage, 604);

      final repo = QuranFoundationRepository();
      await provider.createSurahProfile(
        name: 'An-Nas',
        mushafId: 6,
        surahNumber: 114,
        repository: repo,
      );
      final surahGoal = provider.activeCustomProfiles.last;
      expect(surahGoal.startPage, 604);
      expect(surahGoal.targetPage, 604);
      expect(
        provider.displayPagesForProfile(surahGoal),
        (startPage: 609, targetPage: 610, currentPage: 609, lastViewedPage: 609),
      );

      provider.dispose();
    });

    test('mapMushafPageBetweenEditions anchors across 604 and 610 editions', () {
      expect(
        mapMushafPageBetweenEditions(582, fromMushafId: 2, toMushafId: 6),
        586,
      );
      expect(
        mapMushafPageBetweenEditions(586, fromMushafId: 6, toMushafId: 2),
        582,
      );
      expect(
        mapMushafPageBetweenEditions(610, fromMushafId: 6, toMushafId: 2),
        604,
      );
      expect(
        mapMushafPageBetweenEditions(610, fromMushafId: 6, toMushafId: 6),
        610,
      );
    });
  });
}
