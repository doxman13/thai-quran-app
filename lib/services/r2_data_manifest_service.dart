import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ibn_kathir_tafsir_service.dart';
import 'offline_tafsir_manager.dart';
import 'tazkirul_tafsir_service.dart';

/// Result of syncing local R2-cached data files against `cdn.quran-th.com/data/manifest.json`.
class R2ManifestSyncResult {
  final String? revision;
  final int changedKeys;
  final int refreshedFiles;
  final int deletedStaleFiles;
  final List<String> failedKeys;

  const R2ManifestSyncResult({
    this.revision,
    this.changedKeys = 0,
    this.refreshedFiles = 0,
    this.deletedStaleFiles = 0,
    this.failedKeys = const <String>[],
  });

  bool get hadLocalChanges => refreshedFiles > 0 || deletedStaleFiles > 0;
}

/// Manages silent per-file cache invalidation and background refresh for all
/// mutable JSON datasets hosted on Cloudflare R2 (`https://cdn.quran-th.com/data/manifest.json`).
///
/// How it works:
///  1. On first launch after upgrading from a pre-manifest app build,
///     [ensureMinDiskCacheSchema] wipes legacy v1 tafsir disk caches once so stale
///     pre-Uthmani files cannot linger forever.
///  2. Periodically (called from [RemoteContentService.updateAll] / 24h auto-check
///     and manual Settings refresh), [syncWithRemote] fetches `data/manifest.json`
///     and diffs 8-char content hashes against local disk-cached files.
///  3. Any cached file whose hash changed on R2 is silently re-downloaded using
///     `?v=<hash>` (bypassing Cloudflare's 24h edge cache) and atomically swapped
///     on disk; if re-download fails offline, the stale file is deleted so the
///     next online read fetches fresh data cleanly.
class R2DataManifestService {
  static final R2DataManifestService instance = R2DataManifestService._();

  R2DataManifestService._([
    this._supportDirPathOverride,
    this._onAfterLocalChanges,
  ]);

  @visibleForTesting
  R2DataManifestService.forTest({
    String? supportDirPathOverride,
    Future<void> Function()? onAfterLocalChanges,
  }) : this._(supportDirPathOverride, onAfterLocalChanges);

  static const String cdnOrigin = 'https://cdn.quran-th.com';
  static const String manifestPath = 'data/manifest.json';

  /// Bump this whenever a breaking disk-cache migration is required on upgrade.
  /// v2 purges legacy pre-manifest v1 tafsir caches (before Uthmani Arabic cleanup).
  static const int minDiskCacheSchema = 2;

  static const String _schemaPrefKey = 'r2TafsirDiskCacheSchema';
  static const Duration _requestTimeout = Duration(seconds: 12);
  static const int _refreshConcurrency = 4;

  static final RegExp _ibnKathirThRe =
      RegExp(r'^data/tafsir/ibn_kathir/(\d{1,3})\.json$');
  static final RegExp _ibnKathirEnRe =
      RegExp(r'^data/tafsir/ibn_kathir/en/(\d{1,3})\.json$');
  static final RegExp _tazkirulThRe =
      RegExp(r'^data/tafsir/tazkirul/(\d{1,3})\.json$');
  static final RegExp _tazkirulEnRe =
      RegExp(r'^data/tafsir/tazkirul/en/(\d{1,3})\.json$');

  final String? _supportDirPathOverride;
  final Future<void> Function()? _onAfterLocalChanges;

  String? _cachedRevision;
  Map<String, String> _cachedFileHashes = <String, String>{};
  bool _localStateLoaded = false;

  /// Returns the latest known 8-char content hash for an R2 key (if synced),
  /// used to append `?v=<hash>` to CDN requests for instant edge cache-busting.
  String? hashForKey(String r2Key) {
    final normalized = r2Key.replaceFirst(RegExp(r'^/+'), '');
    final h = _cachedFileHashes[normalized];
    return (h != null && h.isNotEmpty) ? h : null;
  }

  /// Maps a mutable R2 key to its local disk-cache relative path under
  /// `ApplicationSupportDirectory`, or `null` if the mobile app does not
  /// disk-cache that R2 file.
  static String? localRelativePathForR2Key(String r2Key) {
    final mIkTh = _ibnKathirThRe.firstMatch(r2Key);
    if (mIkTh != null) return 'tafsir/ibn_kathir/${mIkTh.group(1)}.json';

    final mIkEn = _ibnKathirEnRe.firstMatch(r2Key);
    if (mIkEn != null) return 'tafsir/ibn_kathir/en_${mIkEn.group(1)}.json';

    final mTzTh = _tazkirulThRe.firstMatch(r2Key);
    if (mTzTh != null) return 'tafsir/tazkirul/${mTzTh.group(1)}.json';

    final mTzEn = _tazkirulEnRe.firstMatch(r2Key);
    if (mTzEn != null) return 'tafsir/tazkirul/en_${mTzEn.group(1)}.json';

    return null;
  }

  Future<String?> _resolveSupportDirPath() async {
    if (_supportDirPathOverride != null) return _supportDirPathOverride;
    if (kIsWeb) return null;
    try {
      return (await getApplicationSupportDirectory()).path;
    } catch (_) {
      return null;
    }
  }

  Future<File?> _stateFile() async {
    final base = await _resolveSupportDirPath();
    if (base == null) return null;
    return File('$base/tafsir/r2_manifest_state.json');
  }

  Future<void> _ensureLocalStateLoaded() async {
    if (_localStateLoaded) return;
    _localStateLoaded = true;
    final file = await _stateFile();
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final raw = await file.readAsString(encoding: utf8);
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _cachedRevision = decoded['revision']?.toString();
        final files = decoded['files'];
        if (files is Map) {
          _cachedFileHashes = <String, String>{
            for (final e in files.entries)
              if (e.value is String && (e.value as String).isNotEmpty)
                e.key.toString(): e.value as String,
          };
        }
      }
    } catch (e) {
      debugPrint('R2DataManifestService: failed loading local state: $e');
    }
  }

  Future<void> _saveLocalState() async {
    final file = await _stateFile();
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      final payload = jsonEncode(<String, dynamic>{
        'schema': 1,
        'revision': _cachedRevision,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'files': _cachedFileHashes,
      });
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, encoding: utf8, flush: true);
      await tmp.rename(file.path);
    } catch (e) {
      debugPrint('R2DataManifestService: failed saving local state: $e');
    }
  }

  /// One-time migration on app upgrade: clears pre-manifest legacy disk-cached
  /// tafsir JSONs (`schema < minDiskCacheSchema`) so outdated files are never
  /// served forever.
  Future<bool> ensureMinDiskCacheSchema() async {
    if (kIsWeb && _supportDirPathOverride == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedSchema = prefs.getInt(_schemaPrefKey) ?? 1;
      if (savedSchema >= minDiskCacheSchema) {
        await _ensureLocalStateLoaded();
        return false;
      }

      final base = await _resolveSupportDirPath();
      if (base != null) {
        for (final subDir in const ['tafsir/ibn_kathir', 'tafsir/tazkirul']) {
          final dir = Directory('$base/$subDir');
          if (await dir.exists()) {
            await for (final entity in dir.list(followLinks: false)) {
              if (entity is File && entity.path.endsWith('.json')) {
                try {
                  await entity.delete();
                } catch (_) {}
              }
            }
          }
        }
        final state = await _stateFile();
        if (state != null && await state.exists()) {
          try {
            await state.delete();
          } catch (_) {}
        }
      }

      _cachedRevision = null;
      _cachedFileHashes = <String, String>{};
      _localStateLoaded = true;
      IbnKathirTafsirService().clearMemoryCache();
      TazkirulTafsirService().clearCache();
      await prefs.setInt(_schemaPrefKey, minDiskCacheSchema);
      return true;
    } catch (e) {
      debugPrint('R2DataManifestService.ensureMinDiskCacheSchema warning: $e');
      return false;
    }
  }

  /// Fetches `data/manifest.json` from R2, diffs against tracked hashes, and
  /// silently refreshes (or deletes if offline) any stale disk-cached files.
  Future<R2ManifestSyncResult> syncWithRemote({
    http.Client? httpClient,
    bool forceCacheBust = false,
  }) async {
    if (kIsWeb && _supportDirPathOverride == null) {
      return const R2ManifestSyncResult();
    }
    await _ensureLocalStateLoaded();

    final ownsClient = httpClient == null;
    final client = httpClient ?? http.Client();

    try {
      final manifestUrl = forceCacheBust
          ? '$cdnOrigin/$manifestPath?t=${DateTime.now().millisecondsSinceEpoch}'
          : '$cdnOrigin/$manifestPath';
      final resp = await client
          .get(
            Uri.parse(manifestUrl),
            headers: const {
              'Accept': 'application/json',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(_requestTimeout);

      if (resp.statusCode != 200) {
        return R2ManifestSyncResult(
          revision: _cachedRevision,
          failedKeys: <String>['data_manifest:http_${resp.statusCode}'],
        );
      }

      final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
      if (decoded is! Map<String, dynamic> || decoded['files'] is! Map) {
        return R2ManifestSyncResult(
          revision: _cachedRevision,
          failedKeys: const <String>['data_manifest:invalid_json'],
        );
      }

      final remoteRevision = decoded['revision']?.toString();
      final rawFiles = decoded['files'] as Map;

      // Filter down to R2 keys this app actually caches on disk.
      final trackedRemote = <String, String>{};
      for (final entry in rawFiles.entries) {
        final key = entry.key.toString();
        final hash = entry.value?.toString() ?? '';
        if (hash.isNotEmpty && localRelativePathForR2Key(key) != null) {
          trackedRemote[key] = hash;
        }
      }

      if (remoteRevision != null &&
          remoteRevision == _cachedRevision &&
          _cachedFileHashes.isNotEmpty) {
        return R2ManifestSyncResult(revision: remoteRevision);
      }

      final base = await _resolveSupportDirPath();
      if (base == null) {
        _cachedFileHashes = trackedRemote;
        _cachedRevision = remoteRevision;
        return R2ManifestSyncResult(revision: remoteRevision);
      }

      final changedDiskTargets = <({String r2Key, String hash, File file})>[];
      final nextHashes = Map<String, String>.from(_cachedFileHashes);

      for (final entry in trackedRemote.entries) {
        final r2Key = entry.key;
        final remoteHash = entry.value;
        final prevHash = _cachedFileHashes[r2Key];
        if (prevHash == remoteHash) continue;

        final relPath = localRelativePathForR2Key(r2Key)!;
        final diskFile = File('$base/$relPath');
        if (await diskFile.exists()) {
          changedDiskTargets.add((
            r2Key: r2Key,
            hash: remoteHash,
            file: diskFile,
          ));
        } else {
          // File is not cached on disk — record current hash so future fetches
          // append `?v=<hash>` without unnecessary downloads.
          nextHashes[r2Key] = remoteHash;
        }
      }

      var refreshed = 0;
      var deletedStale = 0;
      final failedKeys = <String>[];

      // Refresh changed on-disk files with bounded concurrency.
      var cursor = 0;
      Future<void> worker() async {
        while (true) {
          final idx = cursor++;
          if (idx >= changedDiskTargets.length) return;
          final target = changedDiskTargets[idx];
          final fileUrl = '$cdnOrigin/${target.r2Key}?v=${target.hash}';
          try {
            final fileResp = await client
                .get(
                  Uri.parse(fileUrl),
                  headers: const {'Accept': 'application/json'},
                )
                .timeout(_requestTimeout);
            if (fileResp.statusCode == 200) {
              final rawJson = utf8.decode(fileResp.bodyBytes);
              final parsed = jsonDecode(rawJson);
              if (parsed is Map<String, dynamic> &&
                  parsed['passages'] is List) {
                await target.file.parent.create(recursive: true);
                final tmp = File('${target.file.path}.tmp');
                await tmp.writeAsString(rawJson, encoding: utf8, flush: true);
                await tmp.rename(target.file.path);
                nextHashes[target.r2Key] = target.hash;
                refreshed += 1;
                continue;
              }
            }
            // Refresh failed: remove stale disk file so next online read is fresh.
            if (await target.file.exists()) {
              await target.file.delete();
              deletedStale += 1;
            }
            nextHashes.remove(target.r2Key);
            failedKeys.add(target.r2Key);
          } catch (_) {
            try {
              if (await target.file.exists()) {
                await target.file.delete();
                deletedStale += 1;
              }
            } catch (_) {}
            nextHashes.remove(target.r2Key);
            failedKeys.add(target.r2Key);
          }
        }
      }

      if (changedDiskTargets.isNotEmpty) {
        final workerCount = changedDiskTargets.length < _refreshConcurrency
            ? changedDiskTargets.length
            : _refreshConcurrency;
        await Future.wait(List.generate(workerCount, (_) => worker()));
      }

      _cachedFileHashes = nextHashes;
      // Only advance stored revision if every changed file succeeded; otherwise
      // keep prior revision so the next sync retries any failed files.
      if (failedKeys.isEmpty) {
        _cachedRevision = remoteRevision;
      }
      await _saveLocalState();

      if (refreshed > 0 || deletedStale > 0) {
        IbnKathirTafsirService().clearMemoryCache();
        TazkirulTafsirService().clearCache();
        if (_onAfterLocalChanges != null) {
          await _onAfterLocalChanges();
        } else {
          try {
            await OfflineTafsirManager.instance.refreshStats();
          } catch (_) {}
        }
      }

      return R2ManifestSyncResult(
        revision: _cachedRevision,
        changedKeys: changedDiskTargets.length,
        refreshedFiles: refreshed,
        deletedStaleFiles: deletedStale,
        failedKeys: failedKeys,
      );
    } catch (e) {
      debugPrint('R2DataManifestService.syncWithRemote error: $e');
      return R2ManifestSyncResult(
        revision: _cachedRevision,
        failedKeys: const <String>['data_manifest:network'],
      );
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  @visibleForTesting
  void resetForTesting() {
    _cachedRevision = null;
    _cachedFileHashes = <String, String>{};
    _localStateLoaded = false;
  }
}
