import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import '../services/offline_tafsir_manager.dart';
import '../theme/app_theme.dart';

/// Modal bottom sheet for managing resumable offline downloads of
/// Ibn Kathir (Thai/English) and Tazkirul Quran (English).
class OfflineTafsirSheet extends StatefulWidget {
  final AppThemeColors colors;
  final OfflineTafsirManager? manager;
  final bool? isThai;

  const OfflineTafsirSheet({
    super.key,
    required this.colors,
    this.manager,
    this.isThai,
  });

  static Future<void> show(
    BuildContext context, {
    required AppThemeColors colors,
    OfflineTafsirManager? manager,
    bool? isThai,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => OfflineTafsirSheet(
        colors: colors,
        manager: manager,
        isThai: isThai,
      ),
    );
  }

  @override
  State<OfflineTafsirSheet> createState() => _OfflineTafsirSheetState();
}

class _OfflineTafsirSheetState extends State<OfflineTafsirSheet> {
  late final OfflineTafsirManager _manager;

  @override
  void initState() {
    super.initState();
    _manager = widget.manager ?? OfflineTafsirManager.instance;
    unawaited(_manager.refreshAllCounts());
  }

  bool _resolveIsThai(BuildContext context) {
    if (widget.isThai != null) return widget.isThai!;
    try {
      return context.watch<SettingsProvider>().isThai;
    } catch (_) {
      return true;
    }
  }

  Future<void> _confirmAndClearPack(
    OfflineTafsirPack pack,
    bool isThai,
  ) async {
    if (_manager.isDownloading) return;
    final colors = widget.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Text(
          isThai ? 'ลบแคชตัฟซีร?' : 'Clear Tafsir Cache?',
          style: GoogleFonts.notoSansThai(
            fontSize: 16.5,
            fontWeight: FontWeight.bold,
            color: colors.textStrong,
          ),
        ),
        content: Text(
          isThai
              ? 'ต้องการลบไฟล์ออฟไลน์ของ "${pack.title(isThai: true)}" เพื่อเพิ่มพื้นที่ว่างในเครื่องใช่หรือไม่?'
              : 'Remove offline files for "${pack.title(isThai: false)}" to free storage?',
          style: GoogleFonts.notoSansThai(
            fontSize: 13.5,
            height: 1.5,
            color: colors.foreground,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(
              isThai ? 'ยกเลิก' : 'Cancel',
              style: GoogleFonts.notoSansThai(
                fontWeight: FontWeight.w600,
                color: colors.textMuted,
              ),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.danger,
              foregroundColor: Colors.white,
            ),
            child: Text(
              isThai ? 'ลบแคช' : 'Clear',
              style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted && !_manager.isDownloading) {
      await _manager.clearPackAndRefresh(pack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isThai = _resolveIsThai(context);
    final colors = widget.colors;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: ListenableBuilder(
          listenable: _manager,
          builder: (context, _) {
            final isLoadingCounts = !_manager.hasLoadedCounts;

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isThai
                                ? 'ดาวน์โหลดตัฟซีรออฟไลน์'
                                : 'Offline Tafsir Packs',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: colors.textStrong,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isThai
                                ? 'บันทึกคำอธิบายอัลกุรอานไว้ในเครื่อง เพื่อเปิดอ่านได้ทันทีแม้ไม่มีอินเทอร์เน็ต'
                                : 'Save Quran commentaries locally for instant offline reading anytime',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 12,
                              color: colors.foreground,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: isThai ? 'ปิด' : 'Close',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ...OfflineTafsirPack.values.map((pack) {
                  final stats = _manager.statsFor(pack);
                  final cached = stats.cachedSurahs;
                  final isComplete = stats.isComplete;
                  final isDownloadingThis = _manager.activePack == pack;
                  final hasError = _manager.errorFor(pack) != null;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(
                          color: isComplete
                              ? colors.primary.withValues(alpha: 0.4)
                              : colors.borderSoft,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      pack.title(isThai: isThai),
                                      style: GoogleFonts.notoSansThai(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: colors.textStrong,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    if (isLoadingCounts)
                                      Text(
                                        '...',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 12,
                                          color: colors.textMuted,
                                        ),
                                      )
                                    else if (isComplete && !isDownloadingThis)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colors.primary
                                              .withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.offline_pin_rounded,
                                              size: 14,
                                              color: colors.primary,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              isThai
                                                  ? 'ครบ 114 ซูเราะฮฺ · ${stats.formattedSizeMb} MB'
                                                  : '114 / 114 surahs · ${stats.formattedSizeMb} MB',
                                              style: GoogleFonts.notoSansThai(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: colors.primary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else if (isDownloadingThis)
                                      Text(
                                        isThai
                                            ? '${_manager.completed} / ${OfflineTafsirPack.totalSurahs} ซูเราะฮฺ'
                                            : '${_manager.completed} / ${OfflineTafsirPack.totalSurahs} surahs',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: colors.primary,
                                        ),
                                      )
                                    else if (hasError || cached > 0)
                                      Text(
                                        isThai
                                            ? 'ดาวน์โหลดแล้ว $cached/114 — แตะเพื่อโหลดต่อ'
                                            : 'Downloaded $cached/114 — Tap to resume',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: hasError
                                              ? colors.danger
                                              : colors.textMuted,
                                        ),
                                      )
                                    else
                                      Text(
                                        isThai
                                            ? '0 / 114 ซูเราะฮฺ · ${pack.estDiskLabel(isThai: true)}'
                                            : '0 / 114 surahs · ${pack.estDiskLabel(isThai: false)}',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 12,
                                          color: colors.textMuted,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (!isLoadingCounts &&
                                  cached > 0 &&
                                  !isDownloadingThis)
                                IconButton(
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: colors.danger,
                                  ),
                                  tooltip: isThai ? 'ลบแคช' : 'Clear cache',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: !_manager.isDownloading
                                      ? () => _confirmAndClearPack(pack, isThai)
                                      : null,
                                ),
                            ],
                          ),
                          if (isDownloadingThis) ...[
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: _manager.total > 0
                                    ? (_manager.completed / _manager.total)
                                        .clamp(0.0, 1.0)
                                    : 0.0,
                                minHeight: 6,
                                backgroundColor: colors.surface,
                                valueColor: AlwaysStoppedAnimation(
                                  colors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isThai
                                      ? 'กำลังดาวน์โหลด ${_manager.completed}/${_manager.total} ซูเราะฮฺ...'
                                      : 'Downloading ${_manager.completed}/${_manager.total} surahs...',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 11.5,
                                    color: colors.foreground,
                                  ),
                                ),
                                TextButton(
                                  onPressed: _manager.isCancelling
                                      ? null
                                      : () => _manager.cancelDownload(pack),
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    foregroundColor: colors.danger,
                                  ),
                                  child: Text(
                                    _manager.isCancelling
                                        ? (isThai
                                            ? 'กำลังยกเลิก...'
                                            : 'Cancelling...')
                                        : (isThai ? 'ยกเลิก' : 'Cancel'),
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              isThai
                                  ? 'ดาวน์โหลดต่อในพื้นหลังได้แม้ปิดหน้าต่างนี้'
                                  : 'Continues downloading in the background if you close this sheet',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                color: colors.textMuted,
                              ),
                            ),
                          ] else if (!isLoadingCounts && !isComplete) ...[
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: !_manager.isDownloading
                                  ? () => unawaited(
                                        _manager.startDownload(
                                          pack,
                                          isThai: isThai,
                                        ),
                                      )
                                  : null,
                              style: FilledButton.styleFrom(
                                backgroundColor: colors.primary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 16,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(
                                Icons.download_for_offline_outlined,
                                size: 17,
                              ),
                              label: Text(
                                isThai
                                    ? (cached > 0
                                        ? 'ดาวน์โหลดต่อ ($cached/114)'
                                        : 'ดาวน์โหลดทั้งหมด (114 ซูเราะฮฺ)')
                                    : (cached > 0
                                        ? 'Resume ($cached/114)'
                                        : 'Download All (114 surahs)'),
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceMuted.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.offline_pin_outlined,
                        size: 15,
                        color: colors.textMuted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isThai
                              ? 'อัลมุคตะศ็อร และตัซกีรุลกุรอาน (ไทย) พร้อมใช้งานออฟไลน์ในเครื่องอยู่แล้ว'
                              : 'Al-Mukhtasar and Tazkirul Quran (Thai) are already built in for offline reading.',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 11.5,
                            height: 1.45,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
