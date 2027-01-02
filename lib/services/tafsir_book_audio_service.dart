import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Feature flag matching Web's `NEXT_PUBLIC_ENABLE_IBN_KATHIR_BOOK`.
/// Kept `false` by default in un-flagged release builds until 100% (1,896/1,896)
/// of Tafsir Ibn Kathir (`169`) audio passes L3 QA, Drive backup, and R2 upload.
const bool kEnableIbnKathirBookAudio = bool.fromEnvironment(
  'ENABLE_IBN_KATHIR_BOOK',
  defaultValue: false,
);

const String kTafsirAudioCdnBase = 'https://cdn.quran-th.com';
const String kTafsirAudioPrefix = '/audio/tafsir/169';

class TafsirQariOption {
  final String id;
  final String labelTh;
  final String labelEn;

  const TafsirQariOption({
    required this.id,
    required this.labelTh,
    required this.labelEn,
  });
}

const List<TafsirQariOption> kTafsirAudioQaris = <TafsirQariOption>[
  TafsirQariOption(
    id: 'MaherAlMuaiqly128kbps',
    labelTh: 'มาฮิร อัล-มุอัยกิลี',
    labelEn: 'Maher Al-Muaiqly',
  ),
  TafsirQariOption(
    id: 'Alafasy_128kbps',
    labelTh: 'มิชารี อัลอะฟาซี',
    labelEn: 'Mishary Alafasy',
  ),
  TafsirQariOption(
    id: 'Husary_128kbps',
    labelTh: 'อัลฮุศอรี',
    labelEn: 'Al-Husary',
  ),
  TafsirQariOption(
    id: 'Minshawy_Murattal_128kbps',
    labelTh: 'อัลมินชาวี',
    labelEn: 'Al-Minshawi',
  ),
  TafsirQariOption(
    id: 'Yasser_Ad-Dussary_128kbps',
    labelTh: 'ยาซิร อัด-ดุซะรี',
    labelEn: 'Yasser Ad-Dussary',
  ),
  TafsirQariOption(
    id: 'Abdul_Basit_Murattal_192kbps',
    labelTh: 'อับดุลบาซิต',
    labelEn: 'AbdulBaset',
  ),
];

const List<double> kTafsirAudioSpeeds = <double>[
  0.75,
  1.0,
  1.15,
  1.25,
  1.5,
  1.75,
  2.0,
];

class TafsirAudioManifestEntry {
  final int sizeBytes;
  final String? syncMd5;

  const TafsirAudioManifestEntry({
    required this.sizeBytes,
    this.syncMd5,
  });

  factory TafsirAudioManifestEntry.fromJson(Map<String, dynamic> json) {
    final rawMd5 = json['sync_md5']?.toString().trim();
    return TafsirAudioManifestEntry(
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      syncMd5: (rawMd5 != null && rawMd5.isNotEmpty) ? rawMd5 : null,
    );
  }
}

class TafsirAudioManifest {
  final String revision;
  final int count;
  final Map<String, TafsirAudioManifestEntry> passages;

  const TafsirAudioManifest({
    required this.revision,
    required this.count,
    required this.passages,
  });

  factory TafsirAudioManifest.fromJson(Map<String, dynamic> json) {
    final raw = json['passages'];
    final map = <String, TafsirAudioManifestEntry>{};
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is Map) {
          map[key.toString()] = TafsirAudioManifestEntry.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
      });
    }
    return TafsirAudioManifest(
      revision: json['revision']?.toString() ?? '',
      count: (json['count'] as num?)?.toInt() ?? map.length,
      passages: map,
    );
  }
}

class TafsirSyncSegment {
  final String id;
  final double start;
  final double end;
  final String text;
  final String? blockId;

  const TafsirSyncSegment({
    required this.id,
    required this.start,
    required this.end,
    required this.text,
    this.blockId,
  });

  factory TafsirSyncSegment.fromJson(Map<String, dynamic> json) {
    final rawBid = json['block_id']?.toString().trim();
    return TafsirSyncSegment(
      id: json['id']?.toString() ?? '',
      start: (json['start'] as num?)?.toDouble() ?? 0.0,
      end: (json['end'] as num?)?.toDouble() ?? 0.0,
      text: json['text']?.toString() ?? '',
      blockId: (rawBid != null && rawBid.isNotEmpty) ? rawBid : null,
    );
  }
}

class TafsirSyncData {
  final String key;
  final int surah;
  final String verseRange;
  final double durationSec;
  final List<TafsirSyncSegment> segments;

  const TafsirSyncData({
    required this.key,
    required this.surah,
    required this.verseRange,
    required this.durationSec,
    required this.segments,
  });

  factory TafsirSyncData.fromJson(Map<String, dynamic> json) {
    final rawSegs = json['segments'];
    final segments = rawSegs is List
        ? rawSegs
            .whereType<Map>()
            .map(
              (s) => TafsirSyncSegment.fromJson(Map<String, dynamic>.from(s)),
            )
            .toList(growable: false)
        : const <TafsirSyncSegment>[];
    return TafsirSyncData(
      key: json['key']?.toString() ?? '',
      surah: (json['surah'] as num?)?.toInt() ?? 0,
      verseRange: json['verse_range']?.toString() ?? '',
      durationSec: (json['duration_sec'] as num?)?.toDouble() ?? 0.0,
      segments: segments,
    );
  }
}

/// On-demand R2 loader for Tafsir Ibn Kathir (`169`) audio manifest & `.sync.json`.
/// Never bundles audio assets inside the app binary.
class TafsirBookAudioService {
  TafsirBookAudioService._();

  static final TafsirBookAudioService instance = TafsirBookAudioService._();
  static const Duration _manifestTtl = Duration(minutes: 5);

  TafsirAudioManifest? _cachedManifest;
  DateTime? _manifestFetchedAt;
  Future<TafsirAudioManifest?>? _manifestInFlight;
  final Map<String, TafsirSyncData> _syncCache = <String, TafsirSyncData>{};

  TafsirAudioManifest? get cachedManifest => _cachedManifest;

  Future<TafsirAudioManifest?> fetchManifest({bool force = false}) {
    final now = DateTime.now();
    if (!force &&
        _cachedManifest != null &&
        _manifestFetchedAt != null &&
        now.difference(_manifestFetchedAt!) < _manifestTtl) {
      return Future<TafsirAudioManifest?>.value(_cachedManifest);
    }
    if (!force && _manifestInFlight != null) {
      return _manifestInFlight!;
    }

    final url = Uri.parse('$kTafsirAudioCdnBase$kTafsirAudioPrefix/manifest.json');
    final future = http
        .get(url, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 12))
        .then((res) {
          if (res.statusCode == 200) {
            final decoded = json.decode(utf8.decode(res.bodyBytes));
            if (decoded is Map) {
              _cachedManifest = TafsirAudioManifest.fromJson(
                Map<String, dynamic>.from(decoded),
              );
              _manifestFetchedAt = DateTime.now();
            }
          }
          return _cachedManifest;
        })
        .catchError((Object err) {
          debugPrint('TafsirBookAudioService.fetchManifest failed: $err');
          return _cachedManifest;
        })
        .whenComplete(() {
          _manifestInFlight = null;
        });

    _manifestInFlight = future;
    return future;
  }

  String getTafsirAudioUrl(int surahId, String passageKey) {
    final s = surahId.toString().padLeft(3, '0');
    return '$kTafsirAudioCdnBase$kTafsirAudioPrefix/$s/$passageKey.mp3';
  }

  String getEveryAyahUrl(String qariFolder, int surahId, int ayahNum) {
    final s = surahId.toString().padLeft(3, '0');
    final a = ayahNum.toString().padLeft(3, '0');
    return 'https://everyayah.com/data/$qariFolder/$s$a.mp3';
  }

  Future<TafsirSyncData?> fetchSyncData(
    int surahId,
    String passageKey, {
    String? syncMd5,
  }) async {
    final cacheKey = '$passageKey:${syncMd5 ?? ''}';
    final cached = _syncCache[cacheKey];
    if (cached != null) return cached;

    final s = surahId.toString().padLeft(3, '0');
    final qs = (syncMd5 != null && syncMd5.isNotEmpty)
        ? '?v=${Uri.encodeComponent(syncMd5)}'
        : '';
    final url = Uri.parse(
      '$kTafsirAudioCdnBase$kTafsirAudioPrefix/$s/$passageKey.sync.json$qs',
    );
    try {
      final res = await http
          .get(url, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final decoded = json.decode(utf8.decode(res.bodyBytes));
      if (decoded is! Map) return null;
      final data = TafsirSyncData.fromJson(Map<String, dynamic>.from(decoded));
      _syncCache[cacheKey] = data;
      return data;
    } catch (err) {
      debugPrint('TafsirBookAudioService.fetchSyncData($passageKey) failed: $err');
      return null;
    }
  }
}

TafsirSyncSegment? findActiveSyncSegment(
  List<TafsirSyncSegment> segments,
  double currentTimeSec,
) {
  if (segments.isEmpty) return null;
  var lo = 0;
  var hi = segments.length - 1;
  var candidate = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (segments[mid].start <= currentTimeSec + 0.08) {
      candidate = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return candidate < 0 ? null : segments[candidate];
}

Map<String, double> buildBlockStartTimeMap(List<TafsirSyncSegment> segments) {
  final map = <String, double>{};
  for (final seg in segments) {
    final bid = seg.blockId;
    if (bid != null && bid.isNotEmpty && !map.containsKey(bid)) {
      map[bid] = seg.start;
    }
  }
  return map;
}

String formatTafsirAudioTime(double seconds) {
  if (!seconds.isFinite || seconds < 0) return '0:00';
  final total = seconds.floor();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:$ss';
  }
  return '$m:$ss';
}
