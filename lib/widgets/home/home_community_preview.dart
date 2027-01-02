import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/offline_surah_names.dart';
import '../../models/tadabbur_note.dart';
import '../../providers/thai_text_protection_provider.dart';
import '../../theme/app_theme.dart';

/// Bright sunlit-parchment editorial Tadabbur card showing the Ayah, reflection
/// excerpt, clear "Read more" action, Random note switcher, Share, and See All.
class HomeCommunityPreview extends StatelessWidget {
  final TadabburNote? featuredNote;
  final String arabicText;
  final String translationText;
  final String authorName;
  final bool loading;
  final bool isOffline;
  final bool isThai;
  final AppThemeColors appColors;
  final VoidCallback onViewAll;
  final VoidCallback? onOpenEmpty;
  final VoidCallback? onRetry;
  final VoidCallback? onRandomTap;
  final ValueChanged<TadabburNote>? onOpenNote;
  final ValueChanged<TadabburNote>? onShareNote;

  const HomeCommunityPreview({
    super.key,
    required this.featuredNote,
    this.arabicText = '',
    required this.translationText,
    required this.authorName,
    required this.loading,
    this.isOffline = false,
    required this.isThai,
    required this.appColors,
    required this.onViewAll,
    this.onOpenEmpty,
    this.onRetry,
    this.onRandomTap,
    this.onOpenNote,
    this.onShareNote,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isThai ? 'ข้อคิดตะดับบุร' : 'Tadabbur & Reflections',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: appColors.textStrong,
                ),
              ),
            ),
            if (!loading && featuredNote != null && onRandomTap != null)
              Material(
                color: appColors.primaryLight,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                child: InkWell(
                  onTap: onRandomTap,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.shuffle_rounded,
                          size: 16,
                          color: appColors.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          isThai ? 'สุ่ม' : 'Random',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: appColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (loading || featuredNote == null)
              TextButton(
                onPressed: onViewAll,
                style: TextButton.styleFrom(
                  foregroundColor: appColors.primary,
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: const Size(44, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isThai ? 'ดูทั้งหมด' : 'See all',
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
        const SizedBox(height: 8),
        if (loading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: appColors.primary,
                ),
              ),
            ),
          )
        else if (featuredNote == null && isOffline)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: appColors.surface,
              borderRadius: BorderRadius.circular(AppTheme.radius),
              border: Border.all(color: appColors.borderSoft),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: appColors.mushafGoldSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.wifi_off_rounded,
                    size: 19,
                    color: appColors.mushafGold,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isThai
                            ? 'ไม่มีการเชื่อมต่ออินเทอร์เน็ต'
                            : 'No internet connection',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: appColors.textStrong,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        isThai
                            ? 'เชื่อมต่อเพื่อโหลดข้อคิดตะดับบุรจากชุมชน'
                            : 'Reconnect to load community reflections',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 12,
                          color: appColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      foregroundColor: appColors.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 34),
                    ),
                    child: Text(
                      isThai ? 'ลองใหม่' : 'Retry',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          )
        else if (featuredNote == null)
          Material(
            color: appColors.primaryLight,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            child: InkWell(
              onTap: onOpenEmpty ?? onViewAll,
              borderRadius: BorderRadius.circular(AppTheme.radius),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: appColors.surface,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.rate_review_outlined,
                        size: 20,
                        color: appColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        isThai
                            ? 'อ่านบันทึกข้อคิดตะดับบุรจากชุมชน'
                            : 'Explore community Tadabbur reflections',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: appColors.textStrong,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: appColors.primary,
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          _FeaturedReflectionPoster(
            note: featuredNote!,
            arabicText: arabicText,
            translationText: translationText,
            authorName: authorName,
            isThai: isThai,
            appColors: appColors,
            onTap: onOpenNote != null ? () => onOpenNote!(featuredNote!) : null,
            onShare:
                onShareNote != null ? () => onShareNote!(featuredNote!) : null,
            onSeeAll: onViewAll,
          ),
      ],
    );
  }
}

class _FeaturedReflectionPoster extends StatelessWidget {
  final TadabburNote note;
  final String arabicText;
  final String translationText;
  final String authorName;
  final bool isThai;
  final AppThemeColors appColors;
  final VoidCallback? onTap;
  final VoidCallback? onShare;
  final VoidCallback onSeeAll;

  const _FeaturedReflectionPoster({
    required this.note,
    required this.arabicText,
    required this.translationText,
    required this.authorName,
    required this.isThai,
    required this.appColors,
    this.onTap,
    this.onShare,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surahName = surahDisplayName(note.surahId, isThai: isThai);
    final refLabel = '$surahName (${note.surahId}:${note.verseId})';
    final cleanArabic = arabicText.trim();
    final cleanTranslation = translationText.trim();
    final hasVerse = cleanArabic.isNotEmpty || cleanTranslation.isNotEmpty;
    final cleanExcerpt = note.noteText
        .trim()
        .replaceAll(RegExp(r'\s*\n+\s*'), ' ')
        .replaceAll(RegExp(r'\s{2,}'), ' ');

    // Bright warm-parchment & daylight-sage editorial card to balance the dark
    // photography of Pinned Surahs right above it.
    final gradientColors = isDark
        ? const [
            Color(0xFF28241C),
            Color(0xFF212420),
            Color(0xFF1A2924),
          ]
        : const [
            Color(0xFFFFFCF6),
            Color(0xFFF6EFE2),
            Color(0xFFEDF5F1),
          ];
    final cardBorderColor = Color.lerp(
      appColors.borderSoft,
      appColors.mushafGoldBorder,
      0.45,
    )!;
    final badgeBg = isDark ? appColors.mushafGoldSoft : appColors.primaryLight;
    final badgeBorder = isDark
        ? appColors.mushafGoldBorder.withValues(alpha: 0.65)
        : appColors.primaryLightBorder.withValues(alpha: 0.7);
    final badgeFg = isDark ? appColors.mushafGold : appColors.primary;
    final subtleTextColor = appColors.foreground.withValues(
      alpha: isDark ? 0.78 : 0.76,
    );
    final shareBg = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : appColors.surface.withValues(alpha: 0.92);
    final shareBorder = isDark
        ? appColors.borderSoft
        : appColors.primaryLightBorder.withValues(alpha: 0.85);
    final shareIconColor = isDark ? appColors.mushafGold : appColors.primary;

    return Semantics(
      container: true,
      label: '$refLabel, $authorName',
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradientColors,
            stops: const [0.0, 0.54, 1.0],
          ),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: cardBorderColor, width: 1),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          child: Material(
            color: Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: badgeBg,
                                        borderRadius: BorderRadius.circular(
                                          AppTheme.radiusSm,
                                        ),
                                        border: Border.all(color: badgeBorder),
                                      ),
                                      child: Text(
                                        refLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: badgeFg,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (note.isQuranReflect) ...[
                                    const SizedBox(width: 8),
                                    Flexible(
                                      flex: 0,
                                      child: Text(
                                        'QuranReflect',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: subtleTextColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.favorite_outline_rounded,
                                  size: 15,
                                  color: subtleTextColor,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${note.likesCount}',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: subtleTextColor,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (hasVerse) ...[
                          const SizedBox(height: 14),
                          if (cleanArabic.isNotEmpty)
                            Text(
                              cleanArabic,
                              textDirection: TextDirection.rtl,
                              locale: const Locale('ar'),
                              textAlign: TextAlign.right,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'UthmanicHafs',
                                fontSize: 21,
                                height: 1.55,
                                letterSpacing: 0,
                                color: appColors.textStrong,
                              ),
                            ),
                          if (cleanTranslation.isNotEmpty) ...[
                            if (cleanArabic.isNotEmpty)
                              const SizedBox(height: 6),
                            Text(
                              '“${ThaiTextProtectionProvider.protectSafe(context, cleanTranslation)}”',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              locale: ThaiTextProtectionProvider.localeForText(
                                cleanTranslation,
                                forceThai: isThai,
                              ),
                              style: GoogleFonts.notoSansThai(
                                fontSize: 13,
                                fontWeight: FontWeight.w400,
                                height: 1.48,
                                color: appColors.foreground,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Container(
                              width: 44,
                              height: 1.5,
                              color:
                                  appColors.mushafGold.withValues(alpha: 0.55),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.only(left: 12),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: appColors.mushafGold,
                                width: 2.5,
                              ),
                            ),
                          ),
                          child: Text(
                            ThaiTextProtectionProvider.protectSafe(
                              context,
                              cleanExcerpt,
                            ),
                            textAlign: TextAlign.start,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            locale: ThaiTextProtectionProvider.localeForText(
                              cleanExcerpt,
                              forceThai: isThai,
                            ),
                            style: GoogleFonts.notoSansThai(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w500,
                              height: 1.55,
                              color: appColors.textStrong,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                isThai ? 'โดย $authorName' : 'By $authorName',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: subtleTextColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: onTap,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: appColors.mushafGold.withValues(
                                    alpha: isDark ? 0.18 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusSm,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      isThai ? 'อ่านต่อ' : 'Read more',
                                      style: GoogleFonts.notoSansThai(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: appColors.mushafGold,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: appColors.mushafGold,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale =
                          MediaQuery.textScalerOf(context).scale(1.0);
                      final stackActions = constraints.maxWidth < 275 ||
                          (constraints.maxWidth < 330 && textScale >= 1.25) ||
                          textScale >= 1.45;

                      final shareBtn = FilledButton(
                        onPressed: onShare ?? onTap,
                        style: FilledButton.styleFrom(
                          elevation: 0,
                          backgroundColor: shareBg,
                          foregroundColor: appColors.textStrong,
                          side: BorderSide(color: shareBorder),
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.share_outlined,
                              size: 17,
                              color: shareIconColor,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                isThai ? 'แชร์ตะดับบุร' : 'Share',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: appColors.textStrong,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );

                      final seeAllBtn = FilledButton(
                        onPressed: onSeeAll,
                        style: FilledButton.styleFrom(
                          elevation: 0,
                          backgroundColor: appColors.primary,
                          foregroundColor: appColors.textInverse,
                          side: BorderSide.none,
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                isThai ? 'ดูทั้งหมด' : 'See all',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: appColors.textInverse,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 17,
                              color: appColors.textInverse,
                            ),
                          ],
                        ),
                      );

                      if (stackActions) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            shareBtn,
                            const SizedBox(height: 8),
                            seeAllBtn,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: shareBtn),
                          const SizedBox(width: 10),
                          Expanded(child: seeAllBtn),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
