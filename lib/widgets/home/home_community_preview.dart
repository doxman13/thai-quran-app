import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/offline_surah_names.dart';
import '../../models/tadabbur_note.dart';
import '../../providers/thai_text_protection_provider.dart';
import '../../theme/app_theme.dart';

/// Atmospheric editorial Tadabbur poster showing the Ayah, reflection excerpt,
/// clear "Read more" action, Random note switcher, Share, and See All actions.
class HomeCommunityPreview extends StatelessWidget {
  final TadabburNote? featuredNote;
  final String arabicText;
  final String translationText;
  final String authorName;
  final bool loading;
  final bool isThai;
  final AppThemeColors appColors;
  final VoidCallback onViewAll;
  final VoidCallback? onOpenEmpty;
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
    required this.isThai,
    required this.appColors,
    required this.onViewAll,
    this.onOpenEmpty,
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
  final VoidCallback? onTap;
  final VoidCallback? onShare;
  final VoidCallback onSeeAll;

  const _FeaturedReflectionPoster({
    required this.note,
    required this.arabicText,
    required this.translationText,
    required this.authorName,
    required this.isThai,
    this.onTap,
    this.onShare,
    required this.onSeeAll,
  });

  static const Color _posterFallbackBg = Color(0xFF16342C);
  static const Color _posterIvory = Color(0xFFFAF6EE);
  static const Color _posterGold = Color(0xFFF3D58D);
  static const Color _posterJade = Color(0xFF0E5A4A);

  String _backdropAsset() {
    final surahIdx = int.tryParse(note.surahId) ?? 1;
    const assets = [
      'assets/images/share/scenic-mist.jpg',
      'assets/images/share/scenic-dusk.jpg',
      'assets/images/share/scenic-night.jpg',
    ];
    return assets[surahIdx % assets.length];
  }

  @override
  Widget build(BuildContext context) {
    final surahName = surahDisplayName(note.surahId, isThai: isThai);
    final refLabel = '$surahName (${note.surahId}:${note.verseId})';
    final cleanArabic = arabicText.trim();
    final cleanTranslation = translationText.trim();
    final hasVerse = cleanArabic.isNotEmpty || cleanTranslation.isNotEmpty;
    final cleanExcerpt = note.noteText
        .trim()
        .replaceAll(RegExp(r'\s*\n+\s*'), ' ')
        .replaceAll(RegExp(r'\s{2,}'), ' ');

    return Semantics(
      container: true,
      label: '$refLabel, $authorName',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Material(
          color: _posterFallbackBg,
          child: Stack(
            children: [
              Positioned.fill(
                child: Image.asset(
                  _backdropAsset(),
                  fit: BoxFit.cover,
                  cacheWidth: 900,
                  errorBuilder: (_, _, _) =>
                      const ColoredBox(color: _posterFallbackBg),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        const Color(0xFF0E221C).withValues(alpha: 0.78),
                        const Color(0xFF0A1613).withValues(alpha: 0.72),
                        const Color(0xFF081210).withValues(alpha: 0.90),
                      ],
                      stops: const [0.0, 0.48, 1.0],
                    ),
                  ),
                ),
              ),
              Column(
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
                                          color: Colors.white
                                              .withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm,
                                          ),
                                        ),
                                        child: Text(
                                          refLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: _posterGold,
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
                                            color: Colors.white
                                                .withValues(alpha: 0.78),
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
                                    color: Colors.white.withValues(alpha: 0.85),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${note.likesCount}',
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color:
                                          Colors.white.withValues(alpha: 0.85),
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
                                style: const TextStyle(
                                  fontFamily: 'UthmanicHafs',
                                  fontSize: 21,
                                  height: 1.55,
                                  letterSpacing: 0,
                                  color: _posterIvory,
                                ),
                              ),
                            if (cleanTranslation.isNotEmpty) ...[
                              if (cleanArabic.isNotEmpty)
                                const SizedBox(height: 6),
                              Text(
                                '“${ThaiTextProtectionProvider.protectSafe(context, cleanTranslation)}”',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                locale:
                                    ThaiTextProtectionProvider.localeForText(
                                  cleanTranslation,
                                  forceThai: isThai,
                                ),
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                  height: 1.48,
                                  color: Colors.white.withValues(alpha: 0.78),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Container(
                                width: 44,
                                height: 1.5,
                                color: _posterGold.withValues(alpha: 0.45),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.only(left: 12),
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: _posterGold.withValues(alpha: 0.85),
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
                                color: Colors.white.withValues(alpha: 0.96),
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
                                    color: Colors.white.withValues(alpha: 0.74),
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
                                    color: _posterGold.withValues(alpha: 0.16),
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
                                          color: _posterGold,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        size: 16,
                                        color: _posterGold,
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
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.16),
                            foregroundColor: _posterIvory,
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
                              const Icon(
                                Icons.share_outlined,
                                size: 17,
                                color: _posterGold,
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
                                    color: _posterIvory,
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
                            backgroundColor: _posterIvory,
                            foregroundColor: _posterJade,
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
                                    color: _posterJade,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                                color: _posterJade,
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
            ],
          ),
        ),
      ),
    );
  }
}
