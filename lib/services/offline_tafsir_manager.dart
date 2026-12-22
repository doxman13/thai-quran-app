import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'background_download_service.dart';
import 'ibn_kathir_tafsir_service.dart';
import 'tazkirul_tafsir_service.dart';

/// Supported downloadable offline tafsir packs.
enum OfflineTafsirPack {
  ibnKathirTh(
    id: 'ibn_kathir_th',
    lang: 'th',
    subDir: 'ibn_kathir',
    estDiskLabelTh: '~20 MB (รับส่ง ~6 MB)',
    estDiskLabelEn: '~20 MB (~6 MB transfer)',
  ),
  ibnKathirEn(
    id: 'ibn_kathir_en',
    lang: 'en',
    subDir: 'ibn_kathir',
    estDiskLabelTh: '~11 MB',
    estDiskLabelEn: '~11 MB',
  ),
  tazkirulEn(
    id: 'tazkirul_en',
    lang: 'en',
    subDir: 'tazkirul',
    estDiskLabelTh: '~2.4 MB',
    estDiskLabelEn: '~2.4 MB',
  );

  static const int totalSurahs = 114;

  final String id;
  final String lang;
  final String subDir;
  final String estDiskLabelTh;
  final String estDiskLabelEn;

  const OfflineTafsirPack({
    required this.id,
    required this.lang,
    required this.subDir,
    required this.estDiskLabelTh,
    required this.estDiskLabelEn,
  });

  String title({required bool isThai}) {
    return switch (this) {
      OfflineTafsirPack.ibnKathirTh =>
        isThai ? 'ตัฟซีรอิบนุกะษีร (ภาษาไทย)' : 'Tafsir Ibn Kathir (Thai)',
      OfflineTafsirPack.ibnKathirEn =>
        isThai ? 'ตัฟซีรอิบนุกะษีร (ภาษาอังกฤษ)' : 'Tafsir Ibn Kathir (English)',
      OfflineTafsirPack.tazkirulEn =>
        isThai ? 'ตัซกีรุลกุรอาน (ภาษาอังกฤษ)' : 'Tazkirul Quran (English)',
    };
  }

  String estDiskLabel({required bool isThai}) =>
      isThai ? estDiskLabelTh : estDiskLabelEn;

  String diskFileName(int surahId) =>
      lang == 'en' ? 'en_$surahId.json' : '$surahId.json';

  String buildCdnUrl(int surahId) {
    return switch (this) {
      OfflineTafsirPack.ibnKathirTh =>
        IbnKathirTafsirService.buildCdnUrl(surahId, lang: 'th'),
      OfflineTafsirPack.ibnKathirEn =>
        IbnKathirTafsirService.buildCdnUrl(surahId, lang: 'en'),
      OfflineTafsirPack.tazkirulEn =>
        TazkirulTafsirService.buildCdnUrl(surahId, lang: 'en'),
    };
  }
}

/// Summary of valid cached surah files on disk for a single [OfflineTafsirPack].
class OfflineTafsirCacheStats {
  final int cachedSurahs;
  final int totalBytes;

  const OfflineTafsirCacheStats({
    required this.cachedSurahs,
    required this.totalBytes,
  });

  bool get isComplete => cachedSurahs >= OfflineTafsirPack.totalSurahs;

  String get formattedSizeMb =>
      (totalBytes / (1024 * 1024)).toStringAsFixed(1);
}

/// Typed exception thrown when a pack download finishes with one or more failed surahs.
class OfflineTafsirDownloadException implements Exception {
  final OfflineTafsirPack pack;
  final int completed;
  final int total;
  final List<int> failedSurahs;
  final String message;

  const OfflineTafsirDownloadException({
    required this.pack,
    required this.completed,
    required this.total,
    required this.failedSurahs,
    required this.message,
  });

  @override
  String toString() =>
      'OfflineTafsirDownloadException(pack: ${pack.id}, '
      'completed: $completed/$total, failed: ${failedSurahs.length}, '
      'message: $message)';
}

class _CancelledDownloadSignal implements Exception {
  const _CancelledDownloadSignal();
}

/// Resumable offline bulk downloader and cache inspector for tafsir packs.
class OfflineTafsirManager extends ChangeNotifier {
  static final OfflineTafsirManager instance = OfflineTafsirManager._();

  OfflineTafsirManager._([
    this._httpClientFactory,
    this._retryBackoff = const Duration(milliseconds: 400),
    this._supportDirPathOverride,
  ]);

  @visibleForTesting
  OfflineTafsirManager.forTest({
    http.Client? Function()? httpClientFactory,
    Duration retryBackoff = const Duration(milliseconds: 10),
    String? supportDirPathOverride,
  }) : this._(
          httpClientFactory,
          retryBackoff,
          supportDirPathOverride,
        );

  static const int concurrency = 5;
  static const Duration _requestTimeout = Duration(seconds: 15);

  final http.Client? Function()? _httpClientFactory;
  final Duration _retryBackoff;
  final String? _supportDirPathOverride;

  OfflineTafsirPack? activePack;
  int completed = 0;
  int total = OfflineTafsirPack.totalSurahs;
  bool _cancelled = false;
  bool hasLoadedCounts = false;

  Map<OfflineTafsirPack, OfflineTafsirCacheStats> stats = {
    for (final pack in OfflineTafsirPack.values)
      pack: const OfflineTafsirCacheStats(cachedSurahs: 0, totalBytes: 0),
  };

  Map<OfflineTafsirPack, OfflineTafsirDownloadException?> errors = {};

  OfflineTafsirPack? get activeDownloadingPack => activePack;
  bool get isDownloading => activePack != null;
  bool isDownloadingPack(OfflineTafsirPack pack) => activePack == pack;
  bool get isCancelling => _cancelled && isDownloading;
  int get totalCount => OfflineTafsirPack.totalSurahs;

  int completedCount(OfflineTafsirPack pack) =>
      activePack == pack ? completed : statsFor(pack).cachedSurahs;

  OfflineTafsirCacheStats statsFor(OfflineTafsirPack pack) =>
      stats[pack] ??
      const OfflineTafsirCacheStats(cachedSurahs: 0, totalBytes: 0);

  OfflineTafsirCacheStats cachedStats(OfflineTafsirPack pack) => statsFor(pack);

  OfflineTafsirDownloadException? errorFor(OfflineTafsirPack pack) =>
      errors[pack];

  OfflineTafsirDownloadException? lastError(OfflineTafsirPack pack) =>
      errorFor(pack);

  Future<Directory?> _packDir(OfflineTafsirPack pack) async {
    if (kIsWeb) return null;
    try {
      final basePath = _supportDirPathOverride ??
          (await getApplicationSupportDirectory()).path;
      return Directory('$basePath/tafsir/${pack.subDir}');
    } catch (_) {
      return null;
    }
  }

  Future<int?> _validFileByteLength(File file) async {
    try {
      if (!await file.exists()) return null;
      final byteLen = await file.length();
      if (byteLen <= 0) return null;
      final raw = await file.readAsString(encoding: utf8);
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['passages'] is List) {
        return byteLen;
      }
    } catch (_) {
      // Corrupt or incomplete files are not counted as cached.
    }
    return null;
  }

  /// Scans disk cache files for `1..114` matching [pack]'s exact filename
  /// convention and returns `{ cachedSurahs, totalBytes }`.
  Future<OfflineTafsirCacheStats> getCachedCount(OfflineTafsirPack pack) async {
    final dir = await _packDir(pack);
    if (dir == null || !await dir.exists()) {
      return const OfflineTafsirCacheStats(cachedSurahs: 0, totalBytes: 0);
    }

    var cached = 0;
    var totalBytes = 0;
    for (var surahId = 1; surahId <= OfflineTafsirPack.totalSurahs; surahId++) {
      final file = File('${dir.path}/${pack.diskFileName(surahId)}');
      final len = await _validFileByteLength(file);
      if (len != null) {
        cached++;
        totalBytes += len;
      }
    }
    return OfflineTafsirCacheStats(
      cachedSurahs: cached,
      totalBytes: totalBytes,
    );
  }

  /// Downloads all missing surahs (`1..114`) for [pack] with concurrency = 5,
  /// validating JSON before atomic write and supporting clean resumption and
  /// cancellation.
  Future<void> downloadPack(
    OfflineTafsirPack pack, {
    required void Function(int completed, int total) onProgress,
    bool Function()? isCancelled,
    http.Client? httpClient,
  }) async {
    final dir = await _packDir(pack);
    if (dir == null) {
      onProgress(0, OfflineTafsirPack.totalSurahs);
      return;
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    var initialCached = 0;
    final missingSurahs = <int>[];
    for (var surahId = 1; surahId <= OfflineTafsirPack.totalSurahs; surahId++) {
      if (isCancelled?.call() == true) {
        onProgress(initialCached, OfflineTafsirPack.totalSurahs);
        return;
      }
      final file = File('${dir.path}/${pack.diskFileName(surahId)}');
      final len = await _validFileByteLength(file);
      if (len != null) {
        initialCached++;
      } else {
        missingSurahs.add(surahId);
      }
    }

    onProgress(initialCached, OfflineTafsirPack.totalSurahs);
    if (missingSurahs.isEmpty || isCancelled?.call() == true) {
      return;
    }

    final ownsClient = httpClient == null;
    final client = httpClient ?? _httpClientFactory?.call() ?? http.Client();
    var currentCompleted = initialCached;
    var cursor = 0;
    final failedSurahs = <int>[];

    Future<void> worker() async {
      while (true) {
        if (isCancelled?.call() == true) return;
        if (cursor >= missingSurahs.length) return;
        final surahId = missingSurahs[cursor++];
        final targetFile = File('${dir.path}/${pack.diskFileName(surahId)}');

        try {
          final rawJson = await _fetchSurahJsonWithRetry(
            pack,
            surahId,
            client: client,
            isCancelled: isCancelled,
          );
          if (isCancelled?.call() == true) return;

          final decoded = jsonDecode(rawJson);
          if (decoded is! Map<String, dynamic> ||
              decoded['passages'] is! List) {
            throw FormatException(
              'Invalid tafsir payload for ${pack.id} surah $surahId',
            );
          }

          if (isCancelled?.call() == true) return;
          final wrote = await _writeAtomic(
            file: targetFile,
            rawJson: rawJson,
            isCancelled: isCancelled,
          );
          if (!wrote) return;

          currentCompleted++;
          onProgress(currentCompleted, OfflineTafsirPack.totalSurahs);
        } on _CancelledDownloadSignal {
          return;
        } catch (_) {
          if (isCancelled?.call() == true) return;
          failedSurahs.add(surahId);
        }
      }
    }

    try {
      final workerCount = min(concurrency, missingSurahs.length);
      await Future.wait(List.generate(workerCount, (_) => worker()));
    } finally {
      if (ownsClient) {
        client.close();
      }
    }

    if (isCancelled?.call() != true && failedSurahs.isNotEmpty) {
      failedSurahs.sort();
      throw OfflineTafsirDownloadException(
        pack: pack,
        completed: currentCompleted,
        total: OfflineTafsirPack.totalSurahs,
        failedSurahs: List<int>.unmodifiable(failedSurahs),
        message:
            'Failed to download ${failedSurahs.length} surah(s) for ${pack.id}',
      );
    }
  }

  Future<String> _fetchSurahJsonWithRetry(
    OfflineTafsirPack pack,
    int surahId, {
    required http.Client client,
    bool Function()? isCancelled,
  }) async {
    final uri = Uri.parse(pack.buildCdnUrl(surahId));
    for (var attempt = 0; attempt < 2; attempt++) {
      if (isCancelled?.call() == true) {
        throw const _CancelledDownloadSignal();
      }
      try {
        final resp = await client
            .get(uri, headers: const {'Accept': 'application/json'})
            .timeout(_requestTimeout);
        if (isCancelled?.call() == true) {
          throw const _CancelledDownloadSignal();
        }
        if (resp.statusCode == 200) {
          return utf8.decode(resp.bodyBytes);
        }
        final retryable = resp.statusCode == 429 || resp.statusCode >= 500;
        if (retryable && attempt == 0) {
          await Future<void>.delayed(_retryBackoff);
          continue;
        }
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      } on _CancelledDownloadSignal {
        rethrow;
      } on SocketException {
        if (attempt == 0) {
          await Future<void>.delayed(_retryBackoff);
          continue;
        }
        rethrow;
      } on TimeoutException {
        if (attempt == 0) {
          await Future<void>.delayed(_retryBackoff);
          continue;
        }
        rethrow;
      } on http.ClientException {
        if (attempt == 0) {
          await Future<void>.delayed(_retryBackoff);
          continue;
        }
        rethrow;
      }
    }
    throw HttpException('Failed after retry', uri: uri);
  }

  Future<bool> _writeAtomic({
    required File file,
    required String rawJson,
    bool Function()? isCancelled,
  }) async {
    final tmp = File('${file.path}.tmp');
    try {
      if (isCancelled?.call() == true) return false;
      await tmp.writeAsString(rawJson, encoding: utf8, flush: true);
      if (isCancelled?.call() == true) return false;
      await tmp.rename(file.path);
      return true;
    } finally {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _cleanupTempFiles(OfflineTafsirPack pack) async {
    final dir = await _packDir(pack);
    if (dir == null || !dir.existsSync()) return;
    for (var surahId = 1; surahId <= OfflineTafsirPack.totalSurahs; surahId++) {
      final tmp = File('${dir.path}/${pack.diskFileName(surahId)}.tmp');
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// Deletes ONLY [pack]'s disk cache files (`1..114`), evicts ONLY that
  /// language's entries from the corresponding in-memory cache, refreshes
  /// [pack]'s cached stats, and notifies listeners.
  ///
  /// Blocked while [pack] is actively downloading.
  Future<void> clearPack(OfflineTafsirPack pack) async {
    if (isDownloadingPack(pack)) return;

    switch (pack) {
      case OfflineTafsirPack.ibnKathirTh:
      case OfflineTafsirPack.ibnKathirEn:
        IbnKathirTafsirService.instance.clearMemoryCacheForLang(pack.lang);
      case OfflineTafsirPack.tazkirulEn:
        TazkirulTafsirService().clearCacheForLang(pack.lang);
    }

    final dir = await _packDir(pack);
    if (dir != null && await dir.exists()) {
      for (var surahId = 1;
          surahId <= OfflineTafsirPack.totalSurahs;
          surahId++) {
        final baseName = pack.diskFileName(surahId);
        final file = File('${dir.path}/$baseName');
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
        final tmp = File('${dir.path}/$baseName.tmp');
        if (await tmp.exists()) {
          try {
            await tmp.delete();
          } catch (_) {}
        }
      }
    }

    errors = {...errors}..remove(pack);
    stats = {
      ...stats,
      pack: await getCachedCount(pack),
    };
    notifyListeners();
  }

  Future<void> refreshStats() => refreshAllCounts();

  Future<void> refreshAllCounts() async {
    final updated = <OfflineTafsirPack, OfflineTafsirCacheStats>{};
    for (final pack in OfflineTafsirPack.values) {
      updated[pack] = await getCachedCount(pack);
    }
    stats = updated;
    hasLoadedCounts = true;
    notifyListeners();
  }

  Future<void> _prepareNotifications() async {
    await ensureDownloadNotificationsInitialized();
    await requestNotificationPermission();
  }

  String _progressBody(
    int done,
    int totalCount, {
    required bool isThai,
  }) =>
      isThai
          ? 'กำลังดาวน์โหลด $done/$totalCount ซูเราะฮฺ...'
          : 'Downloading $done/$totalCount surahs...';

  Future<void> startDownload(
    OfflineTafsirPack pack, {
    bool isThai = true,
    http.Client? httpClient,
  }) async {
    if (isDownloading) return;

    activePack = pack;
    completed = statsFor(pack).cachedSurahs;
    total = OfflineTafsirPack.totalSurahs;
    _cancelled = false;
    errors = {...errors}..remove(pack);
    notifyListeners();

    final throttler = DownloadNotificationThrottler();
    final packTitle = pack.title(isThai: isThai);
    var notifPrepared = false;
    var finished = false;

    final notifReady = _prepareNotifications().then((_) {
      notifPrepared = true;
      if (!finished &&
          !_cancelled &&
          activePack == pack &&
          !throttler.hasEmitted &&
          completed < total) {
        throttler.markEmitted(completed);
        unawaited(
          showDownloadProgressNotification(
            id: tafsirDownloadNotificationId,
            title: packTitle,
            body: _progressBody(completed, total, isThai: isThai),
            progress: completed,
            maxProgress: total,
          ),
        );
      }
    });

    final future = () async {
      try {
        await downloadPack(
          pack,
          httpClient: httpClient,
          isCancelled: () => _cancelled,
          onProgress: (done, totalCount) {
            completed = done;
            total = totalCount;
            final prevBytes = statsFor(pack).totalBytes;
            stats = {
              ...stats,
              pack: OfflineTafsirCacheStats(
                cachedSurahs: done,
                totalBytes: prevBytes,
              ),
            };
            notifyListeners();

            if (!_cancelled &&
                notifPrepared &&
                done < totalCount &&
                throttler.shouldEmit(done)) {
              unawaited(
                showDownloadProgressNotification(
                  id: tafsirDownloadNotificationId,
                  title: packTitle,
                  body: _progressBody(done, totalCount, isThai: isThai),
                  progress: done,
                  maxProgress: totalCount,
                ),
              );
            }
          },
        );
      } on OfflineTafsirDownloadException catch (e) {
        errors = {...errors, pack: e};
      } catch (e) {
        errors = {
          ...errors,
          pack: OfflineTafsirDownloadException(
            pack: pack,
            completed: completed,
            total: total,
            failedSurahs: const <int>[],
            message: e.toString(),
          ),
        };
      } finally {
        finished = true;
        final wasCancelled = _cancelled;
        final packError = errors[pack];
        if (wasCancelled) {
          await _cleanupTempFiles(pack);
        }
        activePack = null;
        _cancelled = false;
        await refreshAllCounts();
        await notifReady;

        if (wasCancelled) {
          await cancelDownloadNotification(tafsirDownloadNotificationId);
        } else if (packError != null || !statsFor(pack).isComplete) {
          final doneCount = statsFor(pack).cachedSurahs;
          await showDownloadFailedNotification(
            id: tafsirDownloadNotificationId,
            title: packTitle,
            body: isThai
                ? 'ดาวน์โหลดไม่สำเร็จ ($doneCount/$total ซูเราะฮฺ) แตะเพื่อลองใหม่'
                : 'Download incomplete ($doneCount/$total surahs) — tap to resume',
          );
        } else {
          await showDownloadCompleteNotification(
            id: tafsirDownloadNotificationId,
            title: packTitle,
            body: isThai
                ? 'ดาวน์โหลดครบ $total ซูเราะฮฺแล้ว พร้อมใช้งานออฟไลน์'
                : 'Downloaded all $total surahs for offline reading',
          );
        }
      }
    }();

    await future;
  }

  void cancelDownload([OfflineTafsirPack? pack]) {
    if (!isDownloading) return;
    if (pack != null && activePack != pack) return;
    _cancelled = true;
    notifyListeners();
    unawaited(cancelDownloadNotification(tafsirDownloadNotificationId));
  }

  Future<void> clearPackAndRefresh(OfflineTafsirPack pack) async {
    if (isDownloading) return;
    await clearPack(pack);
    errors = {...errors}..remove(pack);
    stats = {
      ...stats,
      pack: await getCachedCount(pack),
    };
    notifyListeners();
  }
}
