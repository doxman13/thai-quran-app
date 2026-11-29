import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/offline_surah_names.dart';
import '../../theme/app_theme.dart';

class HomeQuickSurahItem {
  final String id;
  final int surahNumber;
  final String label;
  final bool isLocked;

  const HomeQuickSurahItem({
    required this.id,
    required this.surahNumber,
    required this.label,
    required this.isLocked,
  });
}

/// Photographic horizontal gallery of Pinned Surahs (borderless, no white box cards).
class HomeQuickSurahs extends StatelessWidget {
  final List<HomeQuickSurahItem> items;
  final bool canPinMore;
  final bool isThai;
  final AppThemeColors appColors;
  final VoidCallback onPinTap;
  final VoidCallback? onManageTap;
  final ValueChanged<HomeQuickSurahItem> onItemTap;
  final ValueChanged<HomeQuickSurahItem>? onItemLongPress;

  const HomeQuickSurahs({
    super.key,
    required this.items,
    required this.canPinMore,
    required this.isThai,
    required this.appColors,
    required this.onPinTap,
    this.onManageTap,
    required this.onItemTap,
    this.onItemLongPress,
  });

  static String _photoAssetForSurah(int surahNumber) {
    switch (surahNumber) {
      case 67:
        return 'assets/images/shortcuts/mulk.jpg';
      case 18:
        return 'assets/images/shortcuts/cave.jpg';
      case 55:
        return 'assets/images/shortcuts/rahman.jpg';
      case 36:
        return 'assets/images/shortcuts/quran.jpg';
      case 78:
        return 'assets/images/shortcuts/nature.jpg';
      case 12:
        return 'assets/images/shortcuts/well.jpg';
      case 27:
        return 'assets/images/shortcuts/ant.jpg';
      case 56:
        return 'assets/images/shortcuts/waqiah.jpg';
      case 2:
        return 'assets/images/shortcuts/baqarah.jpg';
      default:
        const fallbacks = [
          'assets/images/share/scenic-mist.jpg',
          'assets/images/share/scenic-dusk.jpg',
          'assets/images/share/scenic-night.jpg',
          'assets/images/share/scenic-ocean.jpg',
        ];
        return fallbacks[surahNumber % fallbacks.length];
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFriday = DateTime.now().weekday == DateTime.friday;
    final scaler = MediaQuery.textScalerOf(context);
    final listHeight =
        (54 + scaler.scale(52) * 1.3).ceilToDouble().clamp(124.0, 178.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isThai ? 'ซูเราะฮฺที่ปักหมุด' : 'Pinned Surahs',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: appColors.textStrong,
                ),
              ),
            ),
            if (onManageTap != null)
              TextButton(
                onPressed: onManageTap,
                style: TextButton.styleFrom(
                  foregroundColor: appColors.textMuted,
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: const Size(44, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  isThai ? 'จัดการ' : 'Manage',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: appColors.textMuted,
                  ),
                ),
              ),
            if (canPinMore)
              TextButton.icon(
                onPressed: onPinTap,
                icon: Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: appColors.primary,
                ),
                label: Text(
                  isThai ? 'ปักหมุด' : 'Pin',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: appColors.primary,
                  ),
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: const Size(44, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: listHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final item = items[index];
              final sId = item.surahNumber.toString();
              final surahName = surahDisplayName(sId, isThai: isThai);
              final arName = offlineSurahNamesAr[sId] ?? '';
              final isFridayKahf = isFriday && item.surahNumber == 18;
              final contextLabel = item.label.trim().isNotEmpty
                  ? item.label.trim()
                  : (isThai
                      ? 'ซูเราะฮฺที่ ${item.surahNumber}'
                      : 'Surah ${item.surahNumber}');
              final fallbackBg = isFridayKahf
                  ? const Color(0xFF4A371B)
                  : const Color(0xFF15382F);

              return Semantics(
                button: true,
                label: '$sId $surahName, $contextLabel',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                  child: Material(
                    color: fallbackBg,
                    child: InkWell(
                      onTap: () => onItemTap(item),
                      onLongPress: onItemLongPress != null && !item.isLocked
                          ? () => onItemLongPress!(item)
                          : null,
                      child: SizedBox(
                        width: 170,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.asset(
                              _photoAssetForSurah(item.surahNumber),
                              fit: BoxFit.cover,
                              cacheWidth: 480,
                              errorBuilder: (_, _, _) =>
                                  ColoredBox(color: fallbackBg),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withValues(alpha: 0.22),
                                    Colors.black.withValues(alpha: 0.42),
                                    Colors.black.withValues(alpha: 0.84),
                                  ],
                                  stops: const [0.0, 0.45, 1.0],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isFridayKahf
                                              ? const Color(0xFFD4A853)
                                                  .withValues(alpha: 0.90)
                                              : Colors.black
                                                  .withValues(alpha: 0.45),
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm,
                                          ),
                                        ),
                                        child: Text(
                                          sId,
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: isFridayKahf
                                                ? const Color(0xFF1C2520)
                                                : Colors.white,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (arName.isNotEmpty)
                                        Expanded(
                                          child: Text(
                                            arName,
                                            textDirection: TextDirection.rtl,
                                            locale: const Locale('ar'),
                                            textAlign: TextAlign.end,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: 'UthmanicHafs',
                                              fontSize: 17.5,
                                              letterSpacing: 0,
                                              color: Color(0xFFF6E3BA),
                                              height: 1.1,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        surahName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                          height: 1.2,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        contextLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: isFridayKahf
                                              ? const Color(0xFFF6E3BA)
                                              : Colors.white
                                                  .withValues(alpha: 0.80),
                                          height: 1.2,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
