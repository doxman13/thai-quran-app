import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/offline_surah_names.dart';
import '../../models/hifz_session_config.dart';
import '../../theme/app_theme.dart';
import '../../utils/hifz_mastery_utils.dart';

/// Borderless warm-gold tonal resume strip shown whenever a midway Hifz session exists.
class HomeHifzResumeBanner extends StatelessWidget {
  final ActiveSessionSnapshot snapshot;
  final bool isThai;
  final AppThemeColors appColors;
  final VoidCallback onResume;
  final VoidCallback onDiscard;

  const HomeHifzResumeBanner({
    super.key,
    required this.snapshot,
    required this.isThai,
    required this.appColors,
    required this.onResume,
    required this.onDiscard,
  });

  @override
  Widget build(BuildContext context) {
    final isNewVerses = snapshot.sessionType == HifzSessionType.newVerses;
    final String header;
    final String subtitle;

    if (isNewVerses) {
      final surah = snapshot.nvSurahNumber ?? 1;
      final start = snapshot.nvStartVerse ?? 1;
      final end = snapshot.nvEndVerse ?? 1;
      final surahName = surahDisplayName(surah.toString(), isThai: isThai);
      header = isThai ? 'ท่องจำต่อ · $surahName' : 'Resume Hifz · $surahName';

      final stepNum = snapshot.totalSteps != null && snapshot.totalSteps! > 0
          ? (snapshot.currentStepIndex + 1).clamp(1, snapshot.totalSteps!)
          : snapshot.currentStepIndex + 1;
      final stepPart = snapshot.totalSteps != null && snapshot.totalSteps! > 0
          ? '$stepNum/${snapshot.totalSteps}'
          : (isThai ? 'ขั้น $stepNum' : 'Step $stepNum');
      final versePart = snapshot.currentVerse != null
          ? (isThai
              ? 'อายะฮฺที่ ${snapshot.currentVerse}'
              : 'Ayah ${snapshot.currentVerse}')
          : null;
      subtitle = ['$surah:$start–$end', ?versePart, stepPart].join(' · ');
    } else {
      header = isThai ? 'ทบทวนต่อ · ฮิฟซ์' : 'Resume Hifz Review';
      subtitle = formatActiveSessionSubtitle(snapshot, isThai: isThai);
    }

    return Semantics(
      container: true,
      button: true,
      label: '$header: $subtitle',
      child: Material(
        color: appColors.mushafGoldSoft,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: InkWell(
          onTap: onResume,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: appColors.mushafGold,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: 22,
                    color: appColors.surface,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        header,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: appColors.textStrong,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: appColors.foreground,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  onPressed: onResume,
                  icon: Text(
                    isThai ? 'ต่อ' : 'Continue',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: appColors.mushafGold,
                    ),
                  ),
                  label: Icon(
                    Icons.arrow_forward_rounded,
                    size: 16,
                    color: appColors.mushafGold,
                  ),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    minimumSize: const Size(44, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                IconButton(
                  onPressed: onDiscard,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: appColors.textMuted,
                  ),
                  tooltip: isThai ? 'ยกเลิกเซสชันนี้' : 'Discard session',
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints(minWidth: 36, minHeight: 36),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
