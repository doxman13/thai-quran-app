import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'footnote_service.dart';
import 'offline_quran_database_service.dart';
import 'r2_data_manifest_service.dart';
import 'remote_content_cache.dart';
import 'tazkirul_tafsir_service.dart';

class RemoteContentKey {
  static const thaiV3 = 'thai_v3';
  static const quranThemes = 'quran_themes';
  static const mokhtasarTafsir = 'mokhtasar_short_tafsir';

  static const all = [thaiV3, quranThemes, mokhtasarTafsir];
}

class RemoteContentUpdateResult {
  final int checked;
  final int updated;
  final List<String> failedKeys;
  final int contentVersion;

  const RemoteContentUpdateResult({
    required this.checked,
    required this.updated,
    required this.failedKeys,
    this.contentVersion = RemoteContentService.bundledContentVersion,
  });

  bool get hasFailures => failedKeys.isNotEmpty;
}

/// Legacy bundled semantic version map retained for backwards compatibility.
class RemoteContentBundledVersions {
  static const Map<String, String> versions = {
    RemoteContentKey.thaiV3: '1.0.4',
    RemoteContentKey.quranThemes: '1.0.1',
    RemoteContentKey.mokhtasarTafsir: '1.0.1',
  };
}

int compareVersions(String v1, String v2) {
  final parts1 = v1.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final parts2 = v2.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final maxLength =
      parts1.length > parts2.length ? parts1.length : parts2.length;
  for (var i = 0; i < maxLength; i++) {
    final p1 = i < parts1.length ? parts1[i] : 0;
    final p2 = i < parts2.length ? parts2[i] : 0;
    if (p1 > p2) return 1;
    if (p1 < p2) return -1;
  }
  return 0;
}

typedef SqlitePatchApplier = Future<void> Function(Map<String, dynamic> patch);

/// Zero-Supabase over-the-air (OTA) delta-patch content updater backed by
/// Cloudflare R2 (`https://cdn.quran-th.com/ota/`).
///
/// Instead of re-downloading multi-MB JSONs or `quran_offline.db` from Supabase,
/// this fetches a tiny `manifest.json` and applies only changed records
/// (`patch_<N>.json`, typically 2–30 KB) atomically to:
///  1. Local writable `quran_offline.db` (`verses`, `words`, `qul_ayah_themes`)
///  2. Lightweight local `ota_overrides.json` merged on top of bundled JSONs
///     (`thai_v3`, `tafsir_thai_mokhtasar`, `thai_footnotes`, `tazkirul`, `themes`).
class RemoteContentService {
  static final RemoteContentService instance = RemoteContentService._();

  RemoteContentService._();

  final RemoteContentCache _cache = RemoteContentCache();

  /// Cloudflare R2 CDN origin (zero egress fees, zero Supabase load).
  static const String cdnOrigin =
      'https://cdn.quran-th.com';
  static const String manifestPath = 'ota/manifest.json';

  /// Matches `OfflineQuranDatabaseService._targetDbVersion` baked into this build.
  static const int bundledContentVersion = 52;

  /// Minimum floor build number (runtime `PackageInfo.buildNumber` overrides when higher).
  static const int appBuildCode = 32;

  static const _versionPrefix = 'remoteContentVersion_';
  static const _otaContentVersionKey = 'otaContentVersion';
  static const _lastAutoCheckKey = 'remoteContentLastAutoCheckAt';
  static const _lastKnownBuildKey = 'lastKnownAppBuildCode';
  static const _overridesCacheKey = 'ota_overrides';
  static const _autoCheckInterval = Duration(hours: 1);
  static const _requestTimeout = Duration(seconds: 12);

  /// Reactive content version notifier (updates when an OTA patch is applied).
  final ValueNotifier<int> contentVersionNotifier =
      ValueNotifier<int>(bundledContentVersion);

  Map<String, dynamic>? _memoryOverrides;

  Future<int> _resolveCurrentBuildCode() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final parsed = int.tryParse(info.buildNumber.trim());
      if (parsed != null && parsed > 0) {
        return math.max(parsed, appBuildCode);
      }
    } catch (_) {}
    return appBuildCode;
  }

  Future<int> getCurrentContentVersion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_otaContentVersionKey) ?? bundledContentVersion;
      final effective = math.max(saved, bundledContentVersion);
      contentVersionNotifier.value = effective;
      return effective;
    } catch (_) {
      return bundledContentVersion;
    }
  }

  /// Automatically wipes all downloaded OTA cache/overrides whenever the app
  /// itself is upgraded to a newer store build.
  Future<void> cleanOnAppUpgrade({int? currentBuildCodeOverride}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastKnownBuild = prefs.getInt(_lastKnownBuildKey) ?? 0;
      final currentBuildCode =
          currentBuildCodeOverride ?? await _resolveCurrentBuildCode();
      if (lastKnownBuild < currentBuildCode) {
        try {
          await _cache.clearAll();
        } catch (_) {}
        _memoryOverrides = null;
        for (final key in RemoteContentKey.all) {
          await prefs.remove('$_versionPrefix$key');
        }
        await prefs.setInt(_otaContentVersionKey, bundledContentVersion);
        await prefs.setInt(_lastKnownBuildKey, currentBuildCode);
        contentVersionNotifier.value = bundledContentVersion;
      } else {
        await getCurrentContentVersion();
      }
      // Ensure pre-manifest v1 tafsir disk caches are purged once on upgrade.
      await R2DataManifestService.instance.ensureMinDiskCacheSchema();
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _loadOverrides() async {
    if (_memoryOverrides != null) return _memoryOverrides!;
    try {
      final prefs = await SharedPreferences.getInstance();
      final localVersion =
          prefs.getInt(_otaContentVersionKey) ?? bundledContentVersion;
      if (localVersion <= bundledContentVersion) {
        _memoryOverrides = <String, dynamic>{};
        return _memoryOverrides!;
      }

      final raw = await _cache.readContent(_overridesCacheKey);
      if (raw == null || raw.isEmpty) {
        _memoryOverrides = <String, dynamic>{};
        return _memoryOverrides!;
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _memoryOverrides = decoded;
        return _memoryOverrides!;
      }
    } catch (e) {
      debugPrint('RemoteContentService: failed reading OTA overrides: $e');
    }
    _memoryOverrides = <String, dynamic>{};
    return _memoryOverrides!;
  }

  /// Returns Thai footnote overrides keyed by `verse_key` (or null if none).
  Future<Map<String, dynamic>?> getFootnoteOverrides() async {
    final overrides = await _loadOverrides();
    final fn = overrides['footnotes'];
    if (fn is Map<String, dynamic> && fn.isNotEmpty) {
      return fn;
    }
    return null;
  }

  /// Returns in-memory `thai_v3` and `tafsir_mokhtasar` overrides for fast
  /// mid-session patching of [QuranRepository] without re-reading bundled assets.
  Future<({Map<String, String> thaiV3, Map<String, String> mokhtasar})>
      getRepositoryOverrides() async {
    final overrides = await _loadOverrides();
    final thaiV3 = <String, String>{};
    final rawV3 = overrides['thai_v3'];
    if (rawV3 is Map) {
      for (final e in rawV3.entries) {
        if (e.value is String) {
          thaiV3[e.key.toString()] = e.value as String;
        }
      }
    }

    final mokhtasar = <String, String>{};
    final rawMokh = overrides['tafsir_mokhtasar'];
    if (rawMokh is Map) {
      for (final e in rawMokh.entries) {
        if (e.value is String) {
          mokhtasar[e.key.toString()] = e.value as String;
        }
      }
    }

    return (thaiV3: thaiV3, mokhtasar: mokhtasar);
  }

  /// Returns Tazkirul Quran passage overrides for [surahId] keyed by passage ID
  /// string (or null if none).
  Future<Map<String, dynamic>?> getTazkirulSurahOverrides(int surahId) async {
    final overrides = await _loadOverrides();
    final taz = overrides['tafsir_tazkirul'];
    if (taz is Map<String, dynamic>) {
      final surahMap = taz[surahId.toString()];
      if (surahMap is Map<String, dynamic> && surahMap.isNotEmpty) {
        return surahMap;
      }
    }
    return null;
  }

  /// Loads a bundled JSON asset and merges any lightweight OTA overrides on top.
  /// When no overrides exist for [contentKey], returns the bundled asset string
  /// directly with zero extra JSON overhead.
  Future<String> loadString({
    required String contentKey,
    required String bundledAssetPath,
  }) async {
    final bundledStr = await rootBundle.loadString(bundledAssetPath);
    try {
      final overrides = await _loadOverrides();
      if (overrides.isEmpty) return bundledStr;

      if (contentKey == RemoteContentKey.thaiV3) {
        final map = overrides['thai_v3'];
        if (map is! Map || map.isEmpty) return bundledStr;
        final decoded = jsonDecode(bundledStr);
        if (decoded is Map<String, dynamic>) {
          for (final e in map.entries) {
            if (e.value is String) {
              decoded[e.key.toString()] = e.value;
            }
          }
          return jsonEncode(decoded);
        }
      } else if (contentKey == RemoteContentKey.mokhtasarTafsir) {
        final map = overrides['tafsir_mokhtasar'];
        if (map is! Map || map.isEmpty) return bundledStr;
        final decoded = jsonDecode(bundledStr);
        if (decoded is Map<String, dynamic>) {
          for (final e in map.entries) {
            final parts = e.key.toString().split(':');
            if (parts.length != 2 || e.value is! String) continue;
            final surahBucket = decoded[parts[0]];
            if (surahBucket is Map<String, dynamic>) {
              surahBucket[parts[1]] = e.value;
            }
          }
          return jsonEncode(decoded);
        }
      } else if (contentKey == RemoteContentKey.quranThemes) {
        final map = overrides['themes'];
        if (map is! Map || map.isEmpty) return bundledStr;
        final decoded = jsonDecode(bundledStr);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map<String, dynamic>) continue;
            final key =
                '${item['surah']}:${item['ayah_from']}-${item['ayah_to']}';
            final patch = map[key];
            if (patch is Map) {
              if (patch['title_th'] is String) {
                item['title_th'] = patch['title_th'];
              }
              if (patch['theme_th'] is String) {
                item['theme_th'] = patch['theme_th'];
              }
            }
          }
          return jsonEncode(decoded);
        }
      }
    } catch (e) {
      debugPrint(
        'RemoteContentService.loadString($contentKey) fallback to bundle: $e',
      );
    }

    return bundledStr;
  }

  /// Checks Cloudflare R2 `ota/manifest.json` (translations/Mukhtasar/footnotes/
  /// themes/SQLite delta patches) AND `data/manifest.json` (Ibn Kathir / Tazkirul
  /// per-file hash cache-busting) silently.
  Future<RemoteContentUpdateResult> updateAll({
    http.Client? httpClient,
    SqlitePatchApplier? sqlitePatchApplier,
    bool refreshInMemoryServices = true,
    bool syncR2DataManifest = true,
    bool forceCacheBust = false,
  }) async {
    final ownsClient = httpClient == null;
    final client = httpClient ?? http.Client();
    final currentVersion = await getCurrentContentVersion();
    var appliedVersion = currentVersion;
    var checked = 0;
    var updated = 0;
    final failedKeys = <String>[];

    try {
      final otaManifestUrl = forceCacheBust
          ? '$cdnOrigin/$manifestPath?t=${DateTime.now().millisecondsSinceEpoch}'
          : '$cdnOrigin/$manifestPath';
      final manifestResp = await client
          .get(
            Uri.parse(otaManifestUrl),
            headers: const {
              'Accept': 'application/json',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(_requestTimeout);

      if (manifestResp.statusCode != 200) {
        failedKeys.add('manifest:${manifestResp.statusCode}');
      } else {
        final manifestJson = jsonDecode(utf8.decode(manifestResp.bodyBytes));
        if (manifestJson is! Map<String, dynamic>) {
          failedKeys.add('manifest:invalid_json');
        } else {
          final latestVersion =
              (manifestJson['latest_version'] as num?)?.toInt() ??
                  currentVersion;
          final rawPatches = manifestJson['patches'];
          if (latestVersion > currentVersion && rawPatches is List) {
            final pendingPatches = rawPatches
                .whereType<Map<String, dynamic>>()
                .where(
                  (p) => ((p['version'] as num?)?.toInt() ?? 0) > currentVersion,
                )
                .toList()
              ..sort(
                (a, b) => ((a['version'] as num?)?.toInt() ?? 0)
                    .compareTo((b['version'] as num?)?.toInt() ?? 0),
              );

            if (pendingPatches.isNotEmpty) {
              final overrides =
                  Map<String, dynamic>.from(await _loadOverrides());
              final prefs = await SharedPreferences.getInstance();

              for (final meta in pendingPatches) {
                final targetVersion = (meta['version'] as num?)?.toInt() ?? 0;
                final path = meta['path']?.toString() ?? '';
                final expectedSha =
                    meta['sha256']?.toString().trim().toLowerCase();
                checked += 1;

                if (targetVersion <= appliedVersion || path.isEmpty) continue;

                try {
                  final patchUri =
                      path.startsWith('http://') || path.startsWith('https://')
                          ? Uri.parse(path)
                          : Uri.parse(
                              '$cdnOrigin/${path.replaceFirst(RegExp(r'^/+'), '')}',
                            );
                  final resp = await client
                      .get(patchUri, headers: {'Accept': 'application/json'})
                      .timeout(_requestTimeout);

                  if (resp.statusCode != 200) {
                    failedKeys
                        .add('patch_$targetVersion:http_${resp.statusCode}');
                    break; // Stop sequential application to preserve patch order
                  }

                  if (expectedSha != null && expectedSha.isNotEmpty) {
                    final actualSha =
                        sha256.convert(resp.bodyBytes).toString().toLowerCase();
                    if (actualSha != expectedSha) {
                      failedKeys.add('patch_$targetVersion:sha256_mismatch');
                      break;
                    }
                  }

                  final payload = jsonDecode(utf8.decode(resp.bodyBytes));
                  if (payload is! Map<String, dynamic>) {
                    failedKeys.add('patch_$targetVersion:invalid_payload');
                    break;
                  }

                  final payloadVersion = (payload['version'] as num?)?.toInt();
                  if (payloadVersion != null &&
                      payloadVersion != targetVersion) {
                    failedKeys.add('patch_$targetVersion:version_mismatch');
                    break;
                  }

                  // 1. Apply SQLite updates atomically (native mobile/desktop only)
                  if (sqlitePatchApplier != null) {
                    await sqlitePatchApplier(payload);
                  } else if (!kIsWeb) {
                    await OfflineQuranDatabaseService.applyDeltaPatch(payload);
                  }

                  // 2. Merge JSON overrides in memory + persist to RemoteContentCache
                  _mergePatchIntoOverrides(overrides, payload);
                  await _cache.writeContent(
                    _overridesCacheKey,
                    jsonEncode(overrides),
                  );
                  _memoryOverrides = overrides;

                  appliedVersion = targetVersion;
                  await prefs.setInt(_otaContentVersionKey, appliedVersion);
                  contentVersionNotifier.value = appliedVersion;
                  updated += 1;
                } catch (e) {
                  debugPrint(
                    'RemoteContentService: failed applying patch $targetVersion: $e',
                  );
                  failedKeys.add('patch_$targetVersion');
                  break;
                }
              }

              if (updated > 0 && refreshInMemoryServices) {
                try {
                  TazkirulTafsirService().clearCache();
                  await FootnoteService().reloadThaiFootnotes();
                } catch (e) {
                  debugPrint('RemoteContentService: cache reload warning: $e');
                }
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('RemoteContentService.updateAll error: $e');
      failedKeys.add('network');
    }

    // Always sync R2 data/manifest.json BEFORE returning so Ibn Kathir &
    // Tazkirul updates are silently fetched and reflected in `updated`.
    try {
      if (syncR2DataManifest && !kIsWeb && httpClient == null) {
        final r2Result = await R2DataManifestService.instance.syncWithRemote(
          httpClient: client,
          forceCacheBust: forceCacheBust,
        );
        updated += r2Result.refreshedFiles + r2Result.deletedStaleFiles;
      }
    } catch (e) {
      debugPrint('RemoteContentService: R2 manifest sync warning: $e');
    } finally {
      if (ownsClient) {
        client.close();
      }
    }

    return RemoteContentUpdateResult(
      checked: checked == 0 ? 1 : checked,
      updated: updated,
      failedKeys: failedKeys,
      contentVersion: appliedVersion,
    );
  }

  void _mergePatchIntoOverrides(
    Map<String, dynamic> target,
    Map<String, dynamic> patch,
  ) {
    final verses = patch['verses'];
    if (verses is Map) {
      final thaiV3 = Map<String, dynamic>.from(
        (target['thai_v3'] as Map?) ?? const {},
      );
      for (final e in verses.entries) {
        final raw = e.value;
        if (raw is Map && raw['translation_th'] is String) {
          thaiV3[e.key.toString()] = raw['translation_th'];
        }
      }
      if (thaiV3.isNotEmpty) target['thai_v3'] = thaiV3;
    }

    final mokh = patch['tafsir_mokhtasar'];
    if (mokh is Map && mokh.isNotEmpty) {
      final existing = Map<String, dynamic>.from(
        (target['tafsir_mokhtasar'] as Map?) ?? const {},
      );
      for (final e in mokh.entries) {
        if (e.value is String) {
          existing[e.key.toString()] = e.value;
        }
      }
      target['tafsir_mokhtasar'] = existing;
    }

    final footnotes = patch['footnotes'];
    if (footnotes is Map && footnotes.isNotEmpty) {
      final existing = Map<String, dynamic>.from(
        (target['footnotes'] as Map?) ?? const {},
      );
      for (final e in footnotes.entries) {
        if (e.value is Map) {
          existing[e.key.toString()] = e.value;
        }
      }
      target['footnotes'] = existing;
    }

    final taz = patch['tafsir_tazkirul'];
    if (taz is Map && taz.isNotEmpty) {
      final existing = Map<String, dynamic>.from(
        (target['tafsir_tazkirul'] as Map?) ?? const {},
      );
      for (final surahEntry in taz.entries) {
        final sid = surahEntry.key.toString();
        final passages = surahEntry.value;
        if (passages is! Map) continue;
        final existingSurah = Map<String, dynamic>.from(
          (existing[sid] as Map?) ?? const {},
        );
        for (final pEntry in passages.entries) {
          if (pEntry.value is Map) {
            existingSurah[pEntry.key.toString()] = pEntry.value;
          }
        }
        existing[sid] = existingSurah;
      }
      target['tafsir_tazkirul'] = existing;
    }

    final themes = patch['themes'];
    if (themes is Map && themes.isNotEmpty) {
      final existing = Map<String, dynamic>.from(
        (target['themes'] as Map?) ?? const {},
      );
      for (final e in themes.entries) {
        if (e.value is Map) {
          existing[e.key.toString()] = e.value;
        }
      }
      target['themes'] = existing;
    }
  }

  /// Auto-checks silently in the background (throttled to once per hour once a
  /// check succeeds; offline launches retry immediately on the next open).
  Future<RemoteContentUpdateResult?> updateAllIfDue() async {
    final prefs = await SharedPreferences.getInstance();
    final lastCheck = DateTime.tryParse(
      prefs.getString(_lastAutoCheckKey) ?? '',
    );
    final now = DateTime.now();
    if (lastCheck != null && now.difference(lastCheck) < _autoCheckInterval) {
      return null;
    }

    final result = await updateAll();
    if (!result.hasFailures) {
      await prefs.setString(_lastAutoCheckKey, now.toUtc().toIso8601String());
    }
    return result;
  }

  /// Reset in-memory override cache (primarily for unit tests).
  void resetInMemoryStateForTesting() {
    _memoryOverrides = null;
    contentVersionNotifier.value = bundledContentVersion;
  }
}
