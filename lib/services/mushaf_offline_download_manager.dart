import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/quran_foundation_repository.dart';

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
  Map<int, int> counts = {1: 0, 19: 0};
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
    counts = {1: c1, 19: c19};
    hasLoadedCounts = true;
    notifyListeners();
  }

  Future<void> startDownload({
    required QuranFoundationRepository repo,
    required int mushafId,
    bool isDark = false,
  }) async {
    if (isDownloading) return;
    if (mushafId != 1 && mushafId != 19) return;

    activeMushafId = mushafId;
    completed = counts[mushafId] ?? 0;
    total = 604;
    _cancelled = false;
    notifyListeners();

    final future = () async {
      try {
        await repo.downloadFullMushaf(
          mushafId: mushafId,
          isDark: isDark,
          isCancelled: () => _cancelled,
          onProgress: (done, totalCount) {
            completed = done;
            total = totalCount;
            counts = {...counts, mushafId: done};
            notifyListeners();
          },
        );
      } finally {
        activeMushafId = null;
        _cancelled = false;
        _activeFuture = null;
        await refreshCounts(repo, isDark: isDark);
      }
    }();

    _activeFuture = future;
    await future;
  }

  void cancelDownload() {
    if (!isDownloading) return;
    _cancelled = true;
    notifyListeners();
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
