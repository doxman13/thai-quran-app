import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/recitation_tracker_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';

/// Actionable alert banner for voice recitation tracking (skip alerts & engine errors).
class VoiceRecitationBanner extends StatelessWidget {
  final RecitationTrackerProvider tracker;
  final VoidCallback onDismissAlert;
  final void Function(int ayah)? onRetryVerse;
  final void Function(int fromAyah, int toAyah)? onAcceptSkip;

  const VoiceRecitationBanner({
    super.key,
    required this.tracker,
    required this.onDismissAlert,
    this.onRetryVerse,
    this.onAcceptSkip,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';

    // 1. Verse skip alert (>= 2 verses jumped)
    if (tracker.skippedFromAyah != null && tracker.skippedToAyah != null) {
      final fromAyah = tracker.skippedFromAyah!;
      final toAyah = tracker.skippedToAyah!;

      return AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.dangerSoft,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(
            color: colors.danger.withValues(alpha: 0.45),
            width: 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: colors.danger.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Icon(
                    Icons.error_outline_rounded,
                    color: colors.danger,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isThai ? 'อ่านข้ามอายะฮฺ?' : 'Ayah Skipped?',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: colors.textStrong,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isThai
                            ? 'คาดหวังอายะฮฺที่ $fromAyah แต่ตรวจพบอายะฮฺที่ $toAyah'
                            : 'Expected Ayah $fromAyah, but heard Ayah $toAyah.',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.foreground,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: colors.textMuted, size: 20),
                  onPressed: onDismissAlert,
                  visualDensity: VisualDensity.compact,
                  tooltip: isThai ? 'อยู่ที่อายะฮฺ $fromAyah' : 'Stay on Ayah $fromAyah',
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    if (onRetryVerse != null) {
                      onRetryVerse!(fromAyah);
                    } else {
                      onDismissAlert();
                    }
                  },
                  icon: const Icon(Icons.replay_rounded, size: 15),
                  label: Text(
                    isThai ? 'อยู่ที่อายะฮฺ $fromAyah' : 'Stay on Ayah $fromAyah',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: colors.surface,
                    foregroundColor: colors.textStrong,
                    side: BorderSide(color: colors.borderSoft),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
                if (onAcceptSkip != null) ...[
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: () => onAcceptSkip!(fromAyah, toAyah),
                    icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                    label: Text(
                      isThai ? 'ข้ามไปอายะฮฺ $toAyah' : 'Jump to Ayah $toAyah',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.danger,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      );
    }

    // 2. Engine Error Banner
    if (tracker.errorMessage != null) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: colors.dangerSoft,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(
            color: colors.danger.withValues(alpha: 0.45),
            width: 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: colors.danger, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isThai ? 'เกิดข้อผิดพลาดในการฟังเสียง' : 'Voice Tracking Error',
                    style: textTheme.labelLarge?.copyWith(
                      color: colors.textStrong,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tracker.errorMessage!,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.foreground,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: Icon(Icons.close_rounded, color: colors.textMuted, size: 20),
              onPressed: onDismissAlert,
              visualDensity: VisualDensity.compact,
              tooltip: isThai ? 'ปิด' : 'Dismiss',
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
