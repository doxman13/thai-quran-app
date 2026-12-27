import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../providers/settings_provider.dart';
import '../services/indopak_text_service.dart';
import '../theme/app_theme.dart';
import '../theme/arabic_reading_typography.dart';
import '../theme/thai_reading_typography.dart';
import 'tajweed_color_guide_sheet.dart';

/// Renders a live Arabic Bismillah preview matching the user's selected
/// Arabic script style (`UthmanicHafs`, `Tajweed`, or `IndoPakNastaleeq`).
class ArabicScriptPreviewText extends StatelessWidget {
  final String arabicFontFamily;
  final bool showTajweedColors;
  final double fontSize;
  final Color textColor;
  final bool isDark;

  const ArabicScriptPreviewText({
    super.key,
    required this.arabicFontFamily,
    required this.showTajweedColors,
    required this.fontSize,
    required this.textColor,
    required this.isDark,
  });

  static const String bismillahUthmani =
      'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ';
  static const String bismillahIndoPak =
      'بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِیْمِ';

  static const List<(String, String?)> _tajweedSegments = <(String, String?)>[
    ('بِسْمِ ', null),
    ('ٱ', 'ham_wasl'),
    ('للَّهِ ', null),
    ('ٱل', 'ham_wasl'),
    ('رَّحْمَ', null),
    ('ٰ', 'madda_normal'),
    ('نِ ', null),
    ('ٱل', 'ham_wasl'),
    ('رَّحِ', null),
    ('ي', 'madda_permissible'),
    ('مِ', null),
  ];

  @override
  Widget build(BuildContext context) {
    final mode = resolveMeaningArabicScriptFromValues(
      arabicFontFamily: arabicFontFamily,
      showTajweedColors: showTajweedColors,
    );
    if (mode == ArabicScriptMode.indopak) {
      return Text(
        bismillahIndoPak,
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
        locale: const Locale('ar'),
        style: arabicReadingTextStyle(
          mode,
          baseFontSize: fontSize,
          indopakHeight: 1.85,
          color: textColor,
        ),
      );
    }

    if (mode == ArabicScriptMode.tajweed) {
      return RichText(
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
        locale: const Locale('ar'),
        text: TextSpan(
          children: _tajweedSegments.map((seg) {
            final ruleColor = seg.$2 != null
                ? TajweedPalette.getColor(seg.$2!, isDark: isDark)
                : null;
            return TextSpan(
              text: seg.$1,
              style: TextStyle(
                fontFamily: 'Tajweed',
                fontSize: fontSize,
                height: 1.85,
                letterSpacing: 0,
                color: ruleColor ?? textColor,
              ),
            );
          }).toList(),
        ),
      );
    }

    return Text(
      bismillahUthmani,
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      locale: const Locale('ar'),
      style: arabicReadingTextStyle(
        mode,
        baseFontSize: fontSize,
        uthmaniHeight: 1.85,
        color: textColor,
      ),
    );
  }
}

/// Three-way Arabic script selector (`Uthmani` / `Tajweed` / `IndoPak`) with
/// optional live Bismillah preview and Tajweed color guide shortcut.
class ArabicScriptStyleSelector extends StatelessWidget {
  final SettingsProvider settings;
  final AppThemeColors colors;
  final bool isThai;
  final bool isDark;
  final bool showPreview;
  final double previewFontSize;
  final VoidCallback? onChanged;

  const ArabicScriptStyleSelector({
    super.key,
    required this.settings,
    required this.colors,
    required this.isThai,
    required this.isDark,
    this.showPreview = true,
    this.previewFontSize = 22.0,
    this.onChanged,
  });

  String get _activeKey {
    if (settings.arabicFontFamily == 'IndoPak') return 'indopak';
    if (settings.showTajweedColors) return 'tajweed';
    return 'uthmani';
  }

  Future<void> _selectKey(String key) async {
    switch (key) {
      case 'indopak':
        unawaited(IndoPakTextService.instance.ensureLoaded());
        await settings.setArabicScriptStyle(
          fontFamily: 'IndoPak',
          tajweedColors: false,
        );
        break;
      case 'tajweed':
        await settings.setArabicScriptStyle(
          fontFamily: 'UthmanicHafs',
          tajweedColors: true,
        );
        break;
      case 'uthmani':
      default:
        await settings.setArabicScriptStyle(
          fontFamily: 'UthmanicHafs',
          tajweedColors: false,
        );
        break;
    }
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final active = _activeKey;
    final options = <(String, String)>[
      ('uthmani', isThai ? 'อุษมานี' : 'Uthmani'),
      ('tajweed', isThai ? 'ตัจญ์วีด' : 'Tajweed'),
      ('indopak', isThai ? 'มะญีดี' : 'Majeedi'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                isThai ? 'รูปแบบอักษรอาหรับ' : 'Arabic Script',
                style: GoogleFonts.notoSansThai(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.textStrong,
                ),
              ),
            ),
            if (active == 'tajweed')
              TextButton.icon(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: colors.surface,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(20),
                      ),
                    ),
                    builder: (_) => TajweedColorGuideSheet(colors: colors),
                  );
                },
                style: TextButton.styleFrom(
                  foregroundColor: colors.mushafGold,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.palette_outlined, size: 14),
                label: Text(
                  isThai ? 'คู่มือสีตัจญ์วีด' : 'Color Guide',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (int i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _buildOptionButton(
                  optionKey: options[i].$1,
                  label: options[i].$2,
                  isSelected: active == options[i].$1,
                ),
              ),
            ],
          ],
        ),
        if (showPreview) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(color: colors.borderSoft),
            ),
            child: ArabicScriptPreviewText(
              arabicFontFamily: settings.arabicFontFamily,
              showTajweedColors: settings.showTajweedColors,
              fontSize: previewFontSize,
              textColor: colors.textStrong,
              isDark: isDark,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildOptionButton({
    required String optionKey,
    required String label,
    required bool isSelected,
  }) {
    final isTajweed = optionKey == 'tajweed';
    final selectedBg = isTajweed ? colors.mushafGoldSoft : colors.primaryLight;
    final selectedBorder =
        isTajweed ? colors.mushafGold : colors.primary;
    final selectedText = isTajweed ? colors.mushafGold : colors.primary;

    return InkWell(
      onTap: () => unawaited(_selectKey(optionKey)),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected ? selectedBg : colors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? selectedBorder : colors.borderSoft,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.notoSansThai(
              fontSize: 12.5,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              color: isSelected ? selectedText : colors.foreground,
            ),
          ),
        ),
      ),
    );
  }
}

/// Two-way Thai reading typography selector (`Noto Sans Thai` / `Sarabun`)
/// with live Thai preview.
class ThaiReadingFontSelector extends StatelessWidget {
  final SettingsProvider settings;
  final AppThemeColors colors;
  final bool isThai;
  final bool showPreview;
  final VoidCallback? onChanged;

  const ThaiReadingFontSelector({
    super.key,
    required this.settings,
    required this.colors,
    required this.isThai,
    this.showPreview = true,
    this.onChanged,
  });

  static const String sampleThaiText =
      'ด้วยพระนามของอัลลอฮฺ ผู้ทรงกรุณาปรานี ผู้ทรงเมตตาเสมอ';

  @override
  Widget build(BuildContext context) {
    final activeFont = normalizeThaiReadingFont(settings.thaiFontFamily);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isThai ? 'ฟอนต์คำแปลภาษาไทย' : 'Thai Translation Font',
          style: GoogleFonts.notoSansThai(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: colors.textStrong,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (int i = 0; i < kSupportedThaiReadingFonts.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _buildFontButton(
                  fontFamily: kSupportedThaiReadingFonts[i],
                  isSelected: activeFont == kSupportedThaiReadingFonts[i],
                ),
              ),
            ],
          ],
        ),
        if (showPreview) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(color: colors.borderSoft),
            ),
            child: Text(
              sampleThaiText,
              textAlign: TextAlign.center,
              locale: const Locale('th', 'TH'),
              style: thaiReadingTextStyle(
                activeFont,
                fontSize: settings.translationFontSize.clamp(13.0, 18.0),
                height: 1.55,
                color: colors.foreground,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFontButton({
    required String fontFamily,
    required bool isSelected,
  }) {
    final displayLabel = fontFamily == 'Sarabun'
        ? (isThai ? 'สารบรรณ (Sarabun)' : 'Sarabun')
        : 'Noto Sans Thai';

    return InkWell(
      onTap: () {
        unawaited(
          settings.setThaiFontFamily(fontFamily).then((_) {
            onChanged?.call();
          }),
        );
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected ? colors.primaryLight : colors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? colors.primary : colors.borderSoft,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Center(
          child: Text(
            displayLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: thaiReadingTextStyle(
              fontFamily,
              fontSize: 12.5,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              color: isSelected ? colors.primary : colors.foreground,
            ),
          ),
        ),
      ),
    );
  }
}
