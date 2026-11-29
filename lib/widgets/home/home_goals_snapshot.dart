import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../theme/app_theme.dart';

class HomeGoalSnapshotItem {
  final String modeLabel;
  final bool isMushaf;
  final String title;
  final String subtitle;
  final double progress;
  final VoidCallback onTap;

  const HomeGoalSnapshotItem({
    required this.modeLabel,
    required this.isMushaf,
    required this.title,
    this.subtitle = '',
    required this.progress,
    required this.onTap,
  });
}

/// Borderless open-canvas Reading Goals progress tracker.
/// Hidden when no active goals exist to avoid duplicating the Goals menu tile.
class HomeGoalsSnapshot extends StatelessWidget {
  final List<HomeGoalSnapshotItem> items;
  final int totalActiveCount;
  final bool isThai;
  final AppThemeColors appColors;
  final VoidCallback onManageTap;

  const HomeGoalsSnapshot({
    super.key,
    required this.items,
    required this.totalActiveCount,
    required this.isThai,
    required this.appColors,
    required this.onManageTap,
  });

  @override
  Widget build(BuildContext context) {
    final visibleItems = items.take(2).toList();
    if (totalActiveCount <= 0 || visibleItems.isEmpty) {
      return const SizedBox.shrink();
    }

    final extraCount = totalActiveCount - visibleItems.length;
    final viewAllLabel = extraCount > 0
        ? (isThai ? 'ทั้งหมด +$extraCount' : 'See all +$extraCount')
        : (isThai ? 'ทั้งหมด' : 'See all');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isThai ? 'เป้าหมายการอ่าน' : 'Your Goals',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: appColors.textStrong,
                ),
              ),
            ),
            TextButton(
              onPressed: onManageTap,
              style: TextButton.styleFrom(
                foregroundColor: appColors.primary,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                minimumSize: const Size(44, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    viewAllLabel,
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: appColors.primary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: appColors.primary,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (int i = 0; i < visibleItems.length; i++) ...[
          _OpenGoalProgressRow(
            item: visibleItems[i],
            appColors: appColors,
          ),
          if (i < visibleItems.length - 1)
            Divider(
              height: 1,
              thickness: 1,
              color: appColors.borderSoft.withValues(alpha: 0.45),
            ),
        ],
      ],
    );
  }
}

class _OpenGoalProgressRow extends StatelessWidget {
  final HomeGoalSnapshotItem item;
  final AppThemeColors appColors;

  const _OpenGoalProgressRow({
    required this.item,
    required this.appColors,
  });

  @override
  Widget build(BuildContext context) {
    final accent = item.isMushaf ? appColors.mushafGold : appColors.primary;
    final softBg =
        item.isMushaf ? appColors.mushafGoldSoft : appColors.primaryLight;
    final pct = (item.progress * 100).round().clamp(0, 100);
    final detailText = item.subtitle.trim().isNotEmpty
        ? '${item.modeLabel} · ${item.subtitle.trim()}'
        : item.modeLabel;

    return Semantics(
      button: true,
      label: '${item.title}, $detailText, $pct%',
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: softBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  item.isMushaf
                      ? Icons.auto_stories_rounded
                      : Icons.menu_book_rounded,
                  size: 20,
                  color: accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: appColors.textStrong,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '$pct%',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detailText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: appColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: item.progress,
                        minHeight: 5,
                        backgroundColor:
                            appColors.borderSoft.withValues(alpha: 0.55),
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
