import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/quran_foundation_repository.dart';
import '../models/mushaf_models.dart';
import 'background_download_service.dart';

/// App-wide singleton managing background offline Mushaf downloads so
/// closing bottom sheets or navigating between screens never interrupts
/// an ongoing download.
class MushafOfflineDownloadManager extends ChangeNotifier {
  static final MushafOfflineDownloadManager instance =
      MushafOfflineDownloadManager._();

  MushafOfflineDownloadManager._();

  @visibleForTesting
  MushafOfflineDownloadManager.forTest();

  int? activeMushafId;
  int completed = 0;
  int total = 604;
  bool _cancelled = false;
  Map<int, int> counts = {1: 0, 19: 0, 6: 0};
  bool hasLoadedCounts = false;
  Future<void>? _activeFuture;

  bool get isDownloading => activeMushafId != null;
  bool get isCancelling => _cancelled && isDownloading;

  Future<void> refreshCounts(
    QuranFoundationRepository repo, {
    bool isDark = false,
  }) async {
    final c1 = await repo.countOfflinePages(mushafId: 1, isDark: isDark);
    final c19 = await repo.countOfflinePages(mushafId: 19, isDark: isDark);
    final c6 = await repo.countOfflinePages(mushafId: 6, isDark: isDark);
    counts = {1: c1, 19: c19, 6: c6};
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
          ? 'กำลังดาวน์โหลดมุศหัฟ ($done/$totalCount หน้า)'
          : 'Downloading Mushaf ($done/$totalCount pages)';

  Future<void> startDownload({
    required QuranFoundationRepository repo,
    required int mushafId,
    bool isDark = false,
    bool isThai = true,
  }) async {
    if (isDownloading) return;
    if (mushafId != 1 && mushafId != 19 && mushafId != 6) return;

    activeMushafId = mushafId;
    completed = counts[mushafId] ?? 0;
    total = mushafTypeById(mushafId).pageCount;
    _cancelled = false;
    notifyListeners();

    final throttler = DownloadNotificationThrottler();
    final editionTitle = mushafTypeById(mushafId).name;
    var notifPrepared = false;
    var finished = false;

    final notifReady = _prepareNotifications().then((_) {
      notifPrepared = true;
      if (!finished &&
          !_cancelled &&
          activeMushafId == mushafId &&
          !throttler.hasEmitted &&
          completed < total) {
        throttler.markEmitted(completed);
        unawaited(
          showDownloadProgressNotification(
            id: mushafDownloadNotificationId,
            title: editionTitle,
            body: _progressBody(completed, total, isThai: isThai),
            progress: completed,
            maxProgress: total,
          ),
        );
      }
    });

    final future = () async {
      var didThrow = false;
      ({int completed, int failed})? result;
      try {
        result = await repo.downloadFullMushaf(
          mushafId: mushafId,
          isDark: isDark,
          isCancelled: () => _cancelled,
          onProgress: (done, totalCount) {
            completed = done;
            total = totalCount;
            counts = {...counts, mushafId: done};
            notifyListeners();

            if (!_cancelled &&
                notifPrepared &&
                done < totalCount &&
                throttler.shouldEmit(done)) {
              unawaited(
                showDownloadProgressNotification(
                  id: mushafDownloadNotificationId,
                  title: editionTitle,
                  body: _progressBody(done, totalCount, isThai: isThai),
                  progress: done,
                  maxProgress: totalCount,
                ),
              );
            }
          },
        );
      } catch (_) {
        didThrow = true;
        rethrow;
      } finally {
        finished = true;
        final wasCancelled = _cancelled;
        activeMushafId = null;
        _cancelled = false;
        _activeFuture = null;
        await refreshCounts(repo, isDark: isDark);
        await notifReady;

        final finalCount = counts[mushafId] ?? 0;
        if (wasCancelled) {
          await cancelDownloadNotification(mushafDownloadNotificationId);
        } else if (!didThrow &&
            finalCount >= total &&
            (result?.failed ?? 0) == 0) {
          await showDownloadCompleteNotification(
            id: mushafDownloadNotificationId,
            title: editionTitle,
            body: isThai
                ? 'ดาวน์โหลดมุศหัฟครบ $total หน้าแล้ว'
                : 'Mushaf download complete ($total pages)',
          );
        } else {
          await showDownloadFailedNotification(
            id: mushafDownloadNotificationId,
            title: editionTitle,
            body: isThai
                ? 'ดาวน์โหลดไม่สำเร็จ ($finalCount/$total หน้า) แตะเพื่อลองใหม่'
                : 'Download incomplete ($finalCount/$total pages) — tap to retry',
          );
        }
      }
    }();

    _activeFuture = future;
    await future;
  }

  void cancelDownload() {
    if (!isDownloading) return;
    _cancelled = true;
    notifyListeners();
    unawaited(cancelDownloadNotification(mushafDownloadNotificationId));
  }

  Future<void> deleteOfflineMushaf(
    QuranFoundationRepository repo,
    int mushafId,
  ) async {
    if (activeMushafId == mushafId) {
      cancelDownload();
      await _activeFuture;
    }
    await repo.deleteOfflineMushaf(mushafId);
    counts = {...counts, mushafId: 0};
    notifyListeners();
  }
}
