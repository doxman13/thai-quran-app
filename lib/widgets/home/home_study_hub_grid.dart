import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../theme/app_theme.dart';

/// Borderless single-row 4-action quick bar using muted manuscript pigments
/// (lapis blue, sepia brown, jade green, plum purple). Falls back to 2x2 only at
/// extreme widths or accessibility text scales.
class HomeStudyHubGrid extends StatelessWidget {
  final bool isThai;
  final AppThemeColors appColors;
  final String? hifzSubtitleOverride;
  final String? goalsSubtitleOverride;
  final VoidCallback onOpenMeaning;
  final VoidCallback onOpenMushaf;
  final VoidCallback onOpenHifz;
  final VoidCallback onOpenGoals;

  const HomeStudyHubGrid({
    super.key,
    required this.isThai,
    required this.appColors,
    this.hifzSubtitleOverride,
    this.goalsSubtitleOverride,
    required this.onOpenMeaning,
    required this.onOpenMushaf,
    required this.onOpenHifz,
    required this.onOpenGoals,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Mineral pigments aligned with TajweedPalette & AppThemeColors (blue, brown, green, purple)
    final blueCircle = isDark ? const Color(0xFF1F2330) : const Color(0xFFEDF0F7);
    final blueIcon = isDark ? const Color(0xFF9AA6C8) : const Color(0xFF4A5578);
    final purpleCircle =
        isDark ? const Color(0xFF2B1F27) : const Color(0xFFF4ECF1);
    final purpleIcon =
        isDark ? const Color(0xFFC08FB4) : const Color(0xFF7A4A6B);

    final shortcuts = [
      _ShortcutItem(
        icon: Icons.menu_book_rounded,
        title: isThai ? 'ความหมาย' : 'Meaning',
        semanticDetail: isThai ? 'คำแปลและตัฟซีร' : 'Translation and tafsir',
        circleBg: blueCircle,
        iconColor: blueIcon,
        onTap: onOpenMeaning,
      ),
      _ShortcutItem(
        icon: Icons.auto_stories_rounded,
        title: isThai ? 'มุศหัฟ' : 'Mushaf',
        semanticDetail: isThai ? '604 หน้ามาดีนะฮฺ' : '604-page Mushaf',
        circleBg: appColors.mushafGoldSoft,
        iconColor: appColors.mushafGold,
        onTap: onOpenMushaf,
      ),
      _ShortcutItem(
        icon: Icons.lightbulb_rounded,
        title: isThai ? 'ท่องจำ' : 'Hifz',
        semanticDetail: hifzSubtitleOverride,
        circleBg: appColors.primaryLight,
        iconColor: appColors.primary,
        hasBadgeDot: hifzSubtitleOverride != null,
        onTap: onOpenHifz,
      ),
      _ShortcutItem(
        icon: Icons.flag_rounded,
        title: isThai ? 'เป้าหมาย' : 'Goals',
        semanticDetail: goalsSubtitleOverride,
        circleBg: purpleCircle,
        iconColor: purpleIcon,
        onTap: onOpenGoals,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final useTwoByTwo = constraints.maxWidth < 300 || textScale >= 1.55;
        if (useTwoByTwo) {
          return Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _CircularShortcutButton(
                      item: shortcuts[0],
                      appColors: appColors,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CircularShortcutButton(
                      item: shortcuts[1],
                      appColors: appColors,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _CircularShortcutButton(
                      item: shortcuts[2],
                      appColors: appColors,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CircularShortcutButton(
                      item: shortcuts[3],
                      appColors: appColors,
                    ),
                  ),
                ],
              ),
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: shortcuts
              .map(
                (item) => Expanded(
                  child: _CircularShortcutButton(
                    item: item,
                    appColors: appColors,
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _ShortcutItem {
  final IconData icon;
  final String title;
  final String? semanticDetail;
  final Color circleBg;
  final Color iconColor;
  final bool hasBadgeDot;
  final VoidCallback onTap;

  const _ShortcutItem({
    required this.icon,
    required this.title,
    this.semanticDetail,
    required this.circleBg,
    required this.iconColor,
    this.hasBadgeDot = false,
    required this.onTap,
  });
}

class _CircularShortcutButton extends StatelessWidget {
  final _ShortcutItem item;
  final AppThemeColors appColors;

  const _CircularShortcutButton({
    required this.item,
    required this.appColors,
  });

  @override
  Widget build(BuildContext context) {
    final semanticLabel = item.semanticDetail != null
        ? '${item.title}, ${item.semanticDetail}'
        : item.title;

    return Semantics(
      button: true,
      label: semanticLabel,
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: item.circleBg,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      item.icon,
                      size: 26,
                      color: item.iconColor,
                    ),
                  ),
                  if (item.hasBadgeDot)
                    Positioned(
                      right: 1,
                      top: 1,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: appColors.mushafGold,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: appColors.background,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: appColors.textStrong,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
