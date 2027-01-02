import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'ibn_kathir_tafsir_service.dart';
import 'tafsir_book_audio_service.dart';

/// Lightweight passage summary entry from `data/tafsir/ibn_kathir/index.json`.
class IbnKathirIndexPassage {
  final int id;
  final String passageKey;
  final String verseRange;
  final int startAyah;
  final int endAyah;
  final int estMinutes;
  final String title;
  final String titleEn;
  final double? audioSec;

  const IbnKathirIndexPassage({
    required this.id,
    required this.passageKey,
    required this.verseRange,
    required this.startAyah,
    required this.endAyah,
    required this.estMinutes,
    required this.title,
    required this.titleEn,
    this.audioSec,
  });

  factory IbnKathirIndexPassage.fromJson(Map<String, dynamic> json) {
    return IbnKathirIndexPassage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      passageKey: json['passage_key']?.toString() ?? '',
      verseRange: json['verse_range']?.toString() ?? '1:1',
      startAyah: (json['start_ayah'] as num?)?.toInt() ?? 1,
      endAyah: (json['end_ayah'] as num?)?.toInt() ?? 1,
      estMinutes: (json['est_minutes'] as num?)?.toInt() ?? 1,
      title: json['title']?.toString() ?? '',
      titleEn: json['title_en']?.toString() ?? '',
      audioSec: (json['audio_sec'] as num?)?.toDouble(),
    );
  }

  List<String> verseListFor(int surahId) => <String>[
        for (int a = startAyah; a <= endAyah; a++) '$surahId:$a',
      ];
}

class IbnKathirIndexSurah {
  final int surahId;
  final int passageCount;
  final int totalEstMinutes;
  final List<IbnKathirIndexPassage> passages;

  const IbnKathirIndexSurah({
    required this.surahId,
    required this.passageCount,
    required this.totalEstMinutes,
    required this.passages,
  });

  factory IbnKathirIndexSurah.fromJson(Map<String, dynamic> json) {
    final rawPassages = json['passages'];
    final passages = rawPassages is List
        ? rawPassages
            .whereType<Map>()
            .map(
              (p) => IbnKathirIndexPassage.fromJson(
                Map<String, dynamic>.from(p),
              ),
            )
            .toList(growable: false)
        : const <IbnKathirIndexPassage>[];
    return IbnKathirIndexSurah(
      surahId: (json['surah_id'] as num?)?.toInt() ?? 0,
      passageCount: (json['passage_count'] as num?)?.toInt() ?? passages.length,
      totalEstMinutes: (json['total_est_minutes'] as num?)?.toInt() ?? 0,
      passages: passages,
    );
  }
}

class IbnKathirBookIndex {
  final int totalSurahs;
  final int totalPassages;
  final int totalEstMinutes;
  final List<IbnKathirIndexSurah> surahs;

  const IbnKathirBookIndex({
    required this.totalSurahs,
    required this.totalPassages,
    required this.totalEstMinutes,
    required this.surahs,
  });

  factory IbnKathirBookIndex.fromJson(Map<String, dynamic> json) {
    final rawSurahs = json['surahs'];
    final surahs = rawSurahs is List
        ? rawSurahs
            .whereType<Map>()
            .map(
              (s) => IbnKathirIndexSurah.fromJson(Map<String, dynamic>.from(s)),
            )
            .toList(growable: false)
        : const <IbnKathirIndexSurah>[];
    return IbnKathirBookIndex(
      totalSurahs: (json['total_surahs'] as num?)?.toInt() ?? surahs.length,
      totalPassages: (json['total_passages'] as num?)?.toInt() ?? 1896,
      totalEstMinutes: (json['total_est_minutes'] as num?)?.toInt() ?? 0,
      surahs: surahs,
    );
  }
}

enum PodcastSeriesFilter { all, popular, juzAmma }

enum PodcastStatusFilter { all, unplayed, played }

const Set<int> kPopularPodcastSurahs = <int>{1, 18, 36, 55, 56, 67};

class VirtualEpisode {
  final String id;
  final int surahId;
  final int episodeIndex;
  final int totalInSurah;
  final String verseRangeSpan;
  final int startAyah;
  final int endAyah;
  final String titleTh;
  final String titleEn;
  final List<IbnKathirIndexPassage> passages;
  final int estMinutes;
  final int estSeconds;

  const VirtualEpisode({
    required this.id,
    required this.surahId,
    required this.episodeIndex,
    required this.totalInSurah,
    required this.verseRangeSpan,
    required this.startAyah,
    required this.endAyah,
    required this.titleTh,
    required this.titleEn,
    required this.passages,
    required this.estMinutes,
    required this.estSeconds,
  });
}

class EpisodeProgress {
  final int playableCount;
  final int completedCount;
  final bool isFullyPlayed;
  final int progressPct;
  final IbnKathirIndexPassage? resumePassage;

  const EpisodeProgress({
    required this.playableCount,
    required this.completedCount,
    required this.isFullyPlayed,
    required this.progressPct,
    this.resumePassage,
  });
}

final RegExp _revelationOnlyThRe = RegExp(
  r'^(?:(?:บทนำสู่)?ซูเราะฮฺ\s*\S+\s*)?(?:ซึ่ง)?(?:ถูก)?ประทาน(?:ลงมา)?\s*(?:ณ|ที่)\s*(?:นคร)?(?:มักกะฮฺ|มะดีนะฮฺ)',
);
final RegExp _revelationOnlyEnRe = RegExp(
  r'^(?:which was )?revealed (?:in|at) (?:makkah|mecca|madinah|medina)\.?$',
  caseSensitive: false,
);

bool isRevelationOnlyHeading(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return true;
  if (text.length <= 90 &&
      (_revelationOnlyThRe.hasMatch(text) ||
          _revelationOnlyEnRe.hasMatch(text))) {
    return true;
  }
  return false;
}

/// Deterministic Virtual Episode grouper matching Web `src/lib/ibnKathirEpisodes.ts`.
/// Groups consecutive passages inside each Surah targeting ~15–24 min per episode.
List<VirtualEpisode> buildVirtualEpisodesForSurah(
  IbnKathirIndexSurah surah, {
  int targetMaxMinutes = 24,
  int standaloneMinMinutes = 15,
}) {
  final passages = surah.passages;
  if (passages.isEmpty) return const <VirtualEpisode>[];

  final groups = <List<IbnKathirIndexPassage>>[];
  var current = <IbnKathirIndexPassage>[];
  var currentMin = 0;

  for (final p in passages) {
    final pMin = p.estMinutes > 0 ? p.estMinutes : 1;
    if (current.isEmpty) {
      current.add(p);
      currentMin = pMin;
      if (pMin >= standaloneMinMinutes) {
        groups.add(current);
        current = <IbnKathirIndexPassage>[];
        currentMin = 0;
      }
      continue;
    }

    if (pMin >= standaloneMinMinutes || currentMin + pMin > targetMaxMinutes) {
      groups.add(current);
      current = <IbnKathirIndexPassage>[p];
      currentMin = pMin;
      if (pMin >= standaloneMinMinutes) {
        groups.add(current);
        current = <IbnKathirIndexPassage>[];
        currentMin = 0;
      }
    } else {
      current.add(p);
      currentMin += pMin;
    }
  }
  if (current.isNotEmpty) groups.add(current);

  final totalInSurah = groups.length;
  final sPad = surah.surahId.toString().padLeft(3, '0');
  final out = <VirtualEpisode>[];

  for (var i = 0; i < groups.length; i++) {
    final group = groups[i];
    final startAyah = group.first.startAyah;
    final endAyah = group.last.endAyah;
    final span = startAyah == endAyah
        ? '${surah.surahId}:$startAyah'
        : '${surah.surahId}:$startAyah-$endAyah';

    var titleTh = '';
    var titleEn = '';
    var estMinutes = 0;
    var estSeconds = 0;

    for (final p in group) {
      final m = p.estMinutes > 0 ? p.estMinutes : 1;
      estMinutes += m;
      estSeconds += (p.audioSec != null && p.audioSec! > 0)
          ? p.audioSec!.round()
          : (m * 60);
      if (titleTh.isEmpty &&
          p.title.isNotEmpty &&
          !isRevelationOnlyHeading(p.title)) {
        titleTh = p.title;
      }
      if (titleEn.isEmpty &&
          p.titleEn.isNotEmpty &&
          !isRevelationOnlyHeading(p.titleEn)) {
        titleEn = p.titleEn;
      }
    }

    out.add(
      VirtualEpisode(
        id: 'ep_${sPad}_${(i + 1).toString().padLeft(2, '0')}',
        surahId: surah.surahId,
        episodeIndex: i + 1,
        totalInSurah: totalInSurah,
        verseRangeSpan: span,
        startAyah: startAyah,
        endAyah: endAyah,
        titleTh: titleTh,
        titleEn: titleEn,
        passages: group,
        estMinutes: estMinutes,
        estSeconds: estSeconds,
      ),
    );
  }
  return out;
}

List<VirtualEpisode> buildAllVirtualEpisodes(IbnKathirBookIndex? index) {
  if (index == null) return const <VirtualEpisode>[];
  final out = <VirtualEpisode>[];
  for (final s in index.surahs) {
    out.addAll(buildVirtualEpisodesForSurah(s));
  }
  return out;
}

bool matchesPodcastSeries(int surahId, PodcastSeriesFilter series) {
  switch (series) {
    case PodcastSeriesFilter.juzAmma:
      return surahId >= 78 && surahId <= 114;
    case PodcastSeriesFilter.popular:
      return kPopularPodcastSurahs.contains(surahId);
    case PodcastSeriesFilter.all:
      return true;
  }
}

EpisodeProgress computeEpisodeProgress({
  required VirtualEpisode episode,
  required Set<String> completedKeys,
  required bool Function(int surahId, String passageKey) hasAudioForPassage,
  required String? activePassageKey,
  required double activePosSec,
  required double activeDurSec,
}) {
  var playableCount = 0;
  var completedCount = 0;
  IbnKathirIndexPassage? firstUnplayedPlayable;
  IbnKathirIndexPassage? firstPlayable;
  IbnKathirIndexPassage? activeMatch;
  var partialRatio = 0.0;

  for (final p in episode.passages) {
    final isDone = completedKeys.contains(p.passageKey);
    if (isDone) completedCount++;

    if (hasAudioForPassage(episode.surahId, p.passageKey)) {
      playableCount++;
      firstPlayable ??= p;
      if (!isDone) firstUnplayedPlayable ??= p;
      if (activePassageKey == p.passageKey) {
        activeMatch = p;
        final fallbackDur = (p.audioSec != null && p.audioSec! > 0)
            ? p.audioSec!
            : ((p.estMinutes > 0 ? p.estMinutes : 1) * 60.0);
        final dur = activeDurSec > 0 ? activeDurSec : fallbackDur;
        if (!isDone && activePosSec > 0 && dur > 0) {
          final r = activePosSec / dur;
          partialRatio = r > 0.95 ? 0.95 : r;
        }
      }
    }
  }

  final total = episode.passages.length;
  final isFullyPlayed = total > 0 && completedCount >= total;
  final progressPct = total > 0
      ? (((completedCount + partialRatio) / total) * 100).round().clamp(0, 100)
      : 0;
  final resumePassage = activeMatch ??
      firstUnplayedPlayable ??
      firstPlayable ??
      (episode.passages.isNotEmpty ? episode.passages.first : null);

  return EpisodeProgress(
    playableCount: playableCount,
    completedCount: completedCount,
    isFullyPlayed: isFullyPlayed,
    progressPct: progressPct,
    resumePassage: resumePassage,
  );
}

/// Cached loader for the lightweight 114-Surah `data/tafsir/ibn_kathir/index.json` on R2.
class IbnKathirBookIndexService {
  IbnKathirBookIndexService._();

  static final IbnKathirBookIndexService instance =
      IbnKathirBookIndexService._();

  static const String _cacheFileName = 'ibn_kathir_book_index_v1.json';
  IbnKathirBookIndex? _cached;
  Future<IbnKathirBookIndex?>? _inFlight;

  IbnKathirBookIndex? get cached => _cached;

  Future<IbnKathirBookIndex?> load({bool force = false}) {
    if (!force && _cached != null) {
      return Future<IbnKathirBookIndex?>.value(_cached);
    }
    if (!force && _inFlight != null) return _inFlight!;

    final future = _fetchOrReadDisk().whenComplete(() {
      _inFlight = null;
    });
    _inFlight = future;
    return future;
  }

  Future<IbnKathirBookIndex?> _fetchOrReadDisk() async {
    File? diskFile;
    try {
      final dir = await getApplicationSupportDirectory();
      diskFile = File('${dir.path}/$_cacheFileName');
    } catch (_) {}

    // Serve disk cache quickly if present? Try network with short timeout, fall back to disk.
    final url =
        Uri.parse('$kTafsirAudioCdnBase/data/tafsir/ibn_kathir/index.json');
    try {
      final res = await http
          .get(url, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final raw = utf8.decode(res.bodyBytes);
        final decoded = json.decode(raw);
        if (decoded is Map) {
          _cached = IbnKathirBookIndex.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          if (diskFile != null) {
            unawaited(diskFile.writeAsString(raw, flush: false));
          }
          return _cached;
        }
      }
    } catch (err) {
      debugPrint('IbnKathirBookIndexService network load failed: $err');
    }

    if (diskFile != null && await diskFile.exists()) {
      try {
        final decoded = json.decode(await diskFile.readAsString());
        if (decoded is Map) {
          _cached = IbnKathirBookIndex.fromJson(
            Map<String, dynamic>.from(decoded),
          );
          return _cached;
        }
      } catch (err) {
        debugPrint('IbnKathirBookIndexService disk load failed: $err');
      }
    }

    // Never throw for optional hub browse — caller shows clean retry UI.
    return _cached;
  }

  static String formatHoursMinutes(int totalMinutes, {required bool isThai}) {
    if (totalMinutes <= 0) return isThai ? 'เสร็จสิ้นแล้ว' : 'Complete';
    final hours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;
    if (hours == 0) return isThai ? '$mins นาที' : '${mins}m';
    if (mins == 0) return isThai ? '$hours ชม.' : '${hours}h';
    return isThai ? '$hours ชม. $mins นาที' : '${hours}h ${mins}m';
  }

  static bool matchesSurahQuery(
    int surahId,
    String query, {
    required String nameTh,
    required String nameEn,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return surahId.toString() == q ||
        surahId.toString().padLeft(3, '0').contains(q) ||
        nameTh.toLowerCase().contains(q) ||
        nameEn.toLowerCase().contains(q);
  }

  /// Helper mapping `IbnKathirPassage` (unused import guard removed if needed).
  static String passageKeyFor(int surahId, IbnKathirPassage p) =>
      p.passageKeyFor(surahId);
}
