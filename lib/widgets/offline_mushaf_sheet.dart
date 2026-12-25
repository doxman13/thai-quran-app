import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../data/quran_foundation_repository.dart';
import '../models/mushaf_models.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/settings_provider.dart';
import '../services/mushaf_offline_download_manager.dart';
import '../theme/app_theme.dart';

class OfflineMushafSheet extends StatefulWidget {
  final AppThemeColors colors;
  final QuranFoundationRepository repository;

  const OfflineMushafSheet({
    super.key,
    required this.colors,
    required this.repository,
  });

  static Future<void> show(
    BuildContext context, {
    required AppThemeColors colors,
    QuranFoundationRepository? repository,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => OfflineMushafSheet(
        colors: colors,
        repository: repository ?? QuranFoundationRepository(),
      ),
    );
  }

  @override
  State<OfflineMushafSheet> createState() => _OfflineMushafSheetState();
}

class _OfflineMushafSheetState extends State<OfflineMushafSheet> {
  @override
  void initState() {
    super.initState();
    unawaited(
      MushafOfflineDownloadManager.instance.refreshCounts(widget.repository),
    );
  }

  Future<void> _deleteEdition(int mushafId) async {
    final dl = MushafOfflineDownloadManager.instance;
    if (dl.isDownloading) return;
    final readingProvider = context.read<MushafReadingProvider>();
    final settingsProvider = context.read<SettingsProvider>();
    await dl.deleteOfflineMushaf(widget.repository, mushafId);
    if (readingProvider.displayMushafId == mushafId) {
      await readingProvider.setDisplayMushafId(2);
      unawaited(settingsProvider.setPreferredMushafId(2));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final isThai = settings.isThai;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = widget.colors;
    final dl = MushafOfflineDownloadManager.instance;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: ListenableBuilder(
          listenable: dl,
          builder: (context, _) {
            final isLoadingCounts = !dl.hasLoadedCounts;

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
                                ? 'ดาวน์โหลดมุศหัฟออฟไลน์'
                                : 'Offline Mushaf Editions',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: colors.textStrong,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isThai
                                ? 'ฉบับ 1405H มากับแอปแล้ว • ดาวน์โหลดฉบับอื่นเพื่ออ่านและพลิกหน้าได้ทันทีโดยไม่ใช้เน็ต'
                                : '1405H is bundled offline • Download other editions for instant zero-lag offline reading',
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
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ...visibleMushafTypes.map((mushaf) {
                  final pageCount = mushaf.pageCount;
                  final isBundled = mushaf.id == 2 || mushaf.id == 21;
                  final count =
                      isBundled ? pageCount : (dl.counts[mushaf.id] ?? 0);
                  final isDownloadingThis = dl.activeMushafId == mushaf.id;
                  final showSubtitle =
                      !isBundled && !isLoadingCounts && count < pageCount;
                  final sizeLabel = mushaf.id == 6 ? '~10 MB' : '~155 MB';
                  final subtitleText =
                      count > 0 ? '$count/$pageCount • $sizeLabel' : sizeLabel;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(
                          color: count >= pageCount
                              ? colors.primary.withValues(alpha: 0.4)
                              : colors.borderSoft,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      mushaf.name,
                                      style: GoogleFonts.notoSansThai(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: colors.textStrong,
                                      ),
                                    ),
                                    if (showSubtitle) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        subtitleText,
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 12,
                                          color: colors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (isBundled || count >= pageCount) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        colors.primary.withValues(alpha: 0.12),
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
                                        isThai ? 'พร้อมใช้' : 'Ready',
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: colors.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!isBundled) ...[
                                  const SizedBox(width: 6),
                                  IconButton(
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: colors.danger,
                                    ),
                                    tooltip:
                                        isThai ? 'ลบไฟล์ออฟไลน์' : 'Remove',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: !dl.isDownloading
                                        ? () => _deleteEdition(mushaf.id)
                                        : null,
                                  ),
                                ],
                              ] else if (isLoadingCounts) ...[
                                Text(
                                  '...',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (!isBundled && isDownloadingThis) ...[
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: dl.total > 0
                                    ? (dl.completed / dl.total).clamp(0.0, 1.0)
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
                                      ? 'กำลังดาวน์โหลด ${dl.completed}/${dl.total} หน้า...'
                                      : 'Downloading ${dl.completed}/${dl.total} pages...',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 11.5,
                                    color: colors.foreground,
                                  ),
                                ),
                                TextButton(
                                  onPressed: dl.isCancelling
                                      ? null
                                      : dl.cancelDownload,
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    foregroundColor: colors.danger,
                                  ),
                                  child: Text(
                                    dl.isCancelling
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
                                  ? 'สามารถปิดหน้าต่างนี้เพื่ออ่านต่อได้'
                                  : 'You can close this sheet and keep reading',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                color: colors.textMuted,
                              ),
                            ),
                          ] else if (!isBundled &&
                              !isLoadingCounts &&
                              count < pageCount) ...[
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: !dl.isDownloading
                                  ? () => unawaited(
                                        dl.startDownload(
                                          repo: widget.repository,
                                          mushafId: mushaf.id,
                                          isDark: isDark,
                                          isThai: isThai,
                                        ),
                                      )
                                  : null,
                              style: FilledButton.styleFrom(
                                backgroundColor: colors.primary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusSm,
                                  ),
                                ),
                              ),
                              icon: const Icon(
                                Icons.download_for_offline_outlined,
                                size: 17,
                              ),
                              label: Text(
                                isThai
                                    ? (count > 0
                                          ? 'ดาวน์โหลดต่อ ($count/$pageCount)'
                                          : 'ดาวน์โหลดทั้งเล่ม ($pageCount หน้า)')
                                    : (count > 0
                                          ? 'Resume Download ($count/$pageCount)'
                                          : 'Download Full Edition ($pageCount pages)'),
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
              ],
            );
          },
        ),
      ),
    );
  }
}
