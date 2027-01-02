import 'package:flutter_test/flutter_test.dart';
import 'package:thai_quran_app/services/ibn_kathir_episodes.dart';

void main() {
  IbnKathirIndexPassage p({
    required int id,
    required String key,
    required int start,
    required int end,
    required int min,
    String title = '',
    String titleEn = '',
  }) =>
      IbnKathirIndexPassage(
        id: id,
        passageKey: key,
        verseRange: start == end ? '55:$start' : '55:$start-$end',
        startAyah: start,
        endAyah: end,
        estMinutes: min,
        title: title,
        titleEn: titleEn,
      );

  test('buildVirtualEpisodesForSurah groups short passages and isolates long ones', () {
    final surah = IbnKathirIndexSurah(
      surahId: 55,
      passageCount: 5,
      totalEstMinutes: 46,
      passages: <IbnKathirIndexPassage>[
        p(id: 1, key: '055_001_013', start: 1, end: 13, min: 8, title: 'ซูเราะฮฺอัรเราะฮฺมาน ซึ่งถูกประทานลงมา ณ นครมักกะฮฺ'),
        p(id: 2, key: '055_014_025', start: 14, end: 25, min: 10, title: 'การสร้างมนุษย์และญิน'),
        p(id: 3, key: '055_026_030', start: 26, end: 30, min: 9),
        p(id: 4, key: '055_031_045', start: 31, end: 45, min: 16, title: 'การสอบสวนในวันกิยามะฮฺ'),
        p(id: 5, key: '055_046_061', start: 46, end: 61, min: 3, title: 'สวนสวรรค์สองแห่ง'),
      ],
    );

    final eps = buildVirtualEpisodesForSurah(surah);
    expect(eps.length, 4);
    expect(eps[0].id, 'ep_055_01');
    expect(eps[0].verseRangeSpan, '55:1-25');
    expect(eps[0].estMinutes, 18);
    expect(eps[0].titleTh, 'การสร้างมนุษย์และญิน');
    expect(eps[1].id, 'ep_055_02');
    expect(eps[1].verseRangeSpan, '55:26-30');
    expect(eps[2].id, 'ep_055_03');
    expect(eps[2].estMinutes, 16);
    expect(eps[3].id, 'ep_055_04');
    expect(eps[3].episodeIndex, 4);
    expect(eps[3].totalInSurah, 4);
  });

  test('computeEpisodeProgress shares completion and active audio across Read and Podcast', () {
    final surah = IbnKathirIndexSurah(
      surahId: 55,
      passageCount: 2,
      totalEstMinutes: 20,
      passages: <IbnKathirIndexPassage>[
        p(id: 1, key: '055_001_013', start: 1, end: 13, min: 10),
        p(id: 2, key: '055_014_025', start: 14, end: 25, min: 10),
      ],
    );
    final ep = buildVirtualEpisodesForSurah(surah).single;

    final prog = computeEpisodeProgress(
      episode: ep,
      completedKeys: const <String>{'055_001_013'},
      hasAudioForPassage: (_, key) => key == '055_014_025',
      activePassageKey: '055_014_025',
      activePosSec: 300,
      activeDurSec: 600,
    );

    expect(prog.completedCount, 1);
    expect(prog.playableCount, 1);
    expect(prog.isFullyPlayed, isFalse);
    expect(prog.progressPct, 75);
    expect(prog.resumePassage?.passageKey, '055_014_025');

    final doneProg = computeEpisodeProgress(
      episode: ep,
      completedKeys: const <String>{'055_001_013', '055_014_025'},
      hasAudioForPassage: (_, _) => false,
      activePassageKey: null,
      activePosSec: 0,
      activeDurSec: 0,
    );
    expect(doneProg.isFullyPlayed, isTrue);
    expect(doneProg.progressPct, 100);
    expect(doneProg.playableCount, 0);
  });

  test('matchesPodcastSeries filters popular and juzAmma', () {
    expect(matchesPodcastSeries(1, PodcastSeriesFilter.popular), isTrue);
    expect(matchesPodcastSeries(67, PodcastSeriesFilter.popular), isTrue);
    expect(matchesPodcastSeries(2, PodcastSeriesFilter.popular), isFalse);
    expect(matchesPodcastSeries(78, PodcastSeriesFilter.juzAmma), isTrue);
    expect(matchesPodcastSeries(114, PodcastSeriesFilter.juzAmma), isTrue);
    expect(matchesPodcastSeries(77, PodcastSeriesFilter.juzAmma), isFalse);
  });
}
