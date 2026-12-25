import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';

const String kWhatsNewPrefsKey = 'whats_new_2026_12_v8';
const int kWhatsNewSlideCount = 4;

/// Exact welcome green palette matching `WelcomeSplashCanvas` (`assets/quran-th-logo-clean.svg`).
const Color _kHeaderGreen = Color(0xFF0E5C59);
const Color _kHeaderGreenHover = Color(0xFF0A4643);
const Color _kHeaderCream = Color(0xFFF4ECDB);
const Color _kHeaderGold = Color(0xFFE2C28B);

/// Checks if the current release walkthrough should be shown once.
Future<bool> shouldShowWhatsNewBanner() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool(kWhatsNewPrefsKey) ?? false;
    if (seen) return false;
    await prefs.setBool(kWhatsNewPrefsKey, true);
    return true;
  } catch (_) {
    return false;
  }
}

/// Presents a centered two-tone update modal (green welcome header + crisp
/// white content area with custom corner-peeking UI graphics) over the app.
Future<void> showWhatsNewScreen(
  BuildContext context, {
  required AppThemeColors colors,
  required bool isThai,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: isThai ? 'มีอะไรใหม่บ้าง' : "What's New",
    barrierColor: Colors.black.withValues(alpha: 0.65),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, _) {
      return WhatsNewBanner(
        colors: colors,
        isThai: isThai,
        onDismiss: () {
          final navigator = Navigator.of(dialogContext, rootNavigator: true);
          if (navigator.canPop()) {
            navigator.pop();
          }
        },
      );
    },
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: child,
      );
    },
  );
}

/// Centered update modal with a welcome-green header, crisp white body,
/// custom corner-anchored feature UI graphic, Skip, and CTA.
class WhatsNewBanner extends StatefulWidget {
  final AppThemeColors colors;
  final bool isThai;
  final VoidCallback onDismiss;

  const WhatsNewBanner({
    super.key,
    required this.colors,
    required this.isThai,
    required this.onDismiss,
  });

  @override
  State<WhatsNewBanner> createState() => _WhatsNewBannerState();
}

class _WhatsNewBannerState extends State<WhatsNewBanner> {
  late final PageController _pageController;
  int _currentIndex = 0;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _handleDismiss() {
    if (_dismissed) return;
    _dismissed = true;
    widget.onDismiss();
  }

  void _goToPage(int index) {
    final target = index.clamp(0, kWhatsNewSlideCount - 1);
    setState(() => _currentIndex = target);
    unawaited(
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _handleNext() {
    if (_currentIndex < kWhatsNewSlideCount - 1) {
      _goToPage(_currentIndex + 1);
    } else {
      _handleDismiss();
    }
  }

  Widget _buildMiniTabPill(
    AppThemeColors colors,
    String label, {
    bool active = false,
    TextStyle? textStyle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: active ? colors.primary : colors.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: (textStyle ?? GoogleFonts.notoSansThai()).copyWith(
          fontSize: 10.5,
          fontWeight: active ? FontWeight.w700 : FontWeight.w600,
          color: active ? Colors.white : colors.textMuted,
        ),
      ),
    );
  }

  Widget _buildMajeediGraphic(AppThemeColors colors, bool isThai) {
    return Container(
      height: 172,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Top card: 3-script switcher with Majeedi active
          Positioned(
            top: 14,
            left: 14,
            right: 22,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppTheme.radius),
                border: Border.all(color: colors.borderSoft),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Center(
                      child: _buildMiniTabPill(
                        colors,
                        isThai ? 'อุษมานี' : 'Uthmani',
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Center(
                      child: _buildMiniTabPill(
                        colors,
                        isThai ? 'ตัจญ์วีด' : 'Tajweed',
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Center(
                      child: _buildMiniTabPill(
                        colors,
                        isThai ? 'มะญีดี' : 'Majeedi',
                        active: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Corner-peeking parchment Majeedi 15-line card
          Positioned(
            bottom: -1,
            left: 24,
            right: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 11, 16, 12),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(AppTheme.radius),
                ),
                border: Border.all(color: colors.mushafGoldBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.menu_book_rounded,
                        size: 16,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          isThai ? 'มะญีดี 15 บรรทัด' : 'Majeedi 15-Line',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryLight,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isThai ? '610 หน้า' : '610p',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Text(
                      'بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِیْمِ',
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'IndoPakNastaleeq',
                        fontSize: 16.5,
                        color: colors.textStrong,
                        height: 1.7,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLandscapeGraphic(AppThemeColors colors, bool isThai) {
    return Container(
      height: 172,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Top card: Landscape orientation toggle bar
          Positioned(
            top: 14,
            left: 14,
            right: 22,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppTheme.radius),
                border: Border.all(color: colors.borderSoft),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.primaryLight,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Icon(
                      Icons.stay_current_landscape_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      isThai ? 'โหมดแนวนอน' : 'Landscape Mode',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textStrong,
                      ),
                    ),
                  ),
                  _buildMiniTabPill(
                    colors,
                    isThai ? 'ขยายเต็มตา' : 'Wider View',
                    active: true,
                  ),
                ],
              ),
            ),
          ),

          // Corner-peeking wide landscape Mushaf preview + docked side rail
          Positioned(
            bottom: -1,
            left: 24,
            right: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 11, 16, 12),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(AppTheme.radius),
                ),
                border: Border.all(color: colors.mushafGoldBorder),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(color: colors.borderSoft),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَـٰلَمِينَ',
                            textDirection: TextDirection.rtl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'UthmanicHafs',
                              fontSize: 16,
                              color: colors.textStrong,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ ۝ مَـٰلِكِ يَوْمِ ٱلدِّينِ',
                            textDirection: TextDirection.rtl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'UthmanicHafs',
                              fontSize: 15,
                              color: colors.foreground,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryLight,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      border: Border.all(color: colors.borderSoft),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.play_arrow_rounded,
                          size: 14,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 4),
                        Icon(
                          Icons.stay_current_portrait_rounded,
                          size: 13,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 4),
                        Icon(
                          Icons.tune_rounded,
                          size: 13,
                          color: colors.primary,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScalePill(
    AppThemeColors colors,
    String label, {
    bool active = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: active ? colors.primary : colors.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active ? colors.primary : colors.borderSoft,
        ),
      ),
      child: Text(
        label,
        style: GoogleFonts.notoSansThai(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : colors.textMuted,
        ),
      ),
    );
  }

  Widget _buildPinchZoomGraphic(AppThemeColors colors, bool isThai) {
    return Container(
      height: 172,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Top card: Zoom level selector
          Positioned(
            top: 14,
            left: 14,
            right: 22,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppTheme.radius),
                border: Border.all(color: colors.borderSoft),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.primaryLight,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Icon(
                      Icons.zoom_in_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      isThai ? 'จีบนิ้วซูม' : 'Pinch Zoom',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.textStrong,
                      ),
                    ),
                  ),
                  _buildScalePill(colors, '1×'),
                  const SizedBox(width: 4),
                  _buildScalePill(colors, '2×', active: true),
                  const SizedBox(width: 4),
                  _buildScalePill(colors, '3×'),
                ],
              ),
            ),
          ),

          // Corner-peeking zoomed Arabic card with Reset 1x pill
          Positioned(
            bottom: -1,
            left: 24,
            right: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(AppTheme.radius),
                ),
                border: Border.all(color: colors.mushafGoldBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'إِيَّاكَ نَعْبُدُ وَإِيَّاكَ نَسْتَعِينُ',
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'UthmanicHafs',
                      fontSize: 18.5,
                      color: colors.textStrong,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryLight,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: colors.borderSoft),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.zoom_out_map_rounded,
                            size: 13,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isThai ? 'รีเซ็ตซูม 1×' : 'Reset 1×',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSarabunGraphic(AppThemeColors colors, bool isThai) {
    return Container(
      height: 172,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Top card: Thai translation font selector
          Positioned(
            top: 14,
            left: 14,
            right: 22,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppTheme.radius),
                border: Border.all(color: colors.borderSoft),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Center(
                      child: _buildMiniTabPill(
                        colors,
                        'Noto Sans Thai',
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Center(
                      child: _buildMiniTabPill(
                        colors,
                        isThai ? 'สารบรรณ (Sarabun)' : 'Sarabun',
                        active: true,
                        textStyle: GoogleFonts.sarabun(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Corner-peeking Thai Sarabun preview card
          Positioned(
            bottom: -1,
            left: 24,
            right: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 11, 16, 12),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(AppTheme.radius),
                ),
                border: Border.all(color: colors.mushafGoldBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.font_download_outlined,
                        size: 15,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          isThai
                              ? 'ฟอนต์คำแปลภาษาไทย'
                              : 'Thai Translation Font',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.mushafGoldSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Sarabun',
                          style: GoogleFonts.sarabun(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: colors.mushafGold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Text(
                      'ด้วยพระนามของอัลลอฮฺ ผู้ทรงกรุณาปรานี ผู้ทรงเมตตาเสมอ',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.sarabun(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: colors.foreground,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlide({
    required AppThemeColors colors,
    required Widget graphic,
    required String title,
    String? highlightLine,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            graphic,
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: GoogleFonts.notoSansThai(
                fontSize: 20.5,
                fontWeight: FontWeight.w700,
                color: colors.textStrong,
                height: 1.35,
              ),
            ),
            if (highlightLine != null) ...[
              const SizedBox(height: 6),
              Text(
                highlightLine,
                textAlign: TextAlign.center,
                style: GoogleFonts.notoSansThai(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final isThai = widget.isThai;
    final isLastSlide = _currentIndex == kWhatsNewSlideCount - 1;
    final viewport = MediaQuery.sizeOf(context);
    final modalHeight = (viewport.height * 0.72).clamp(360.0, 520.0);

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Material(
              color: colors.surface,
              elevation: 16,
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: Container(
                height: modalHeight,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: colors.borderSoft, width: 1),
                ),
                child: Column(
                  children: [
                    // Green Header Band
                    Container(
                      width: double.infinity,
                      color: _kHeaderGreen,
                      padding: const EdgeInsets.fromLTRB(20, 12, 16, 18),
                      child: Column(
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              key: const ValueKey('whats_new_skip_button'),
                              onPressed: _handleDismiss,
                              style: TextButton.styleFrom(
                                foregroundColor: _kHeaderCream.withValues(
                                  alpha: 0.9,
                                ),
                                backgroundColor: _kHeaderGreenHover.withValues(
                                  alpha: 0.45,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusSm,
                                  ),
                                ),
                              ),
                              child: Text(
                                isThai ? 'ข้าม' : 'Skip',
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.auto_awesome_rounded,
                                size: 24,
                                color: _kHeaderGold,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  isThai ? 'มีอะไรใหม่บ้าง' : "What's New",
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                    height: 1.2,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // White Content Body + Controls
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: PageView(
                              controller: _pageController,
                              onPageChanged: (index) {
                                setState(() => _currentIndex = index);
                              },
                              children: [
                                _buildSlide(
                                  colors: colors,
                                  graphic: _buildMajeediGraphic(
                                    colors,
                                    isThai,
                                  ),
                                  title: isThai
                                      ? 'มุศหัฟมะญีดี 15 บรรทัด'
                                      : 'Mushaf Majeedi · 15-Line',
                                  highlightLine: isThai
                                      ? 'เพิ่มมุศหัฟแบบ 610 หน้าและตัวอักษรมะญีดีทั้งในโหมดมุศหัฟและโหมดความหมาย'
                                      : '610-page IndoPak Mushaf & Majeedi script in both Mushaf and Meaning Mode',
                                ),
                                _buildSlide(
                                  colors: colors,
                                  graphic: _buildLandscapeGraphic(
                                    colors,
                                    isThai,
                                  ),
                                  title: isThai
                                      ? 'อ่านมุศหัฟแนวนอนเต็มตา'
                                      : 'Landscape Mushaf Mode',
                                  highlightLine: isThai
                                      ? 'หมุนจอหรือแตะปุ่มแนวนอนเพื่อขยายตัวอักษรใหญ่ขึ้น พร้อมแถบเครื่องมือด้านข้าง'
                                      : 'Rotate or tap the landscape toggle for larger text with a side-docked toolbar',
                                ),
                                _buildSlide(
                                  colors: colors,
                                  graphic: _buildPinchZoomGraphic(
                                    colors,
                                    isThai,
                                  ),
                                  title: isThai
                                      ? 'จีบนิ้วซูมหน้ามุศหัฟได้ 1×–3×'
                                      : 'Pinch-to-Zoom Mushaf (1×–3×)',
                                  highlightLine: isThai
                                      ? 'ซูมขยายดูรายละเอียดตัวอักษรและเครื่องหมายวรรคตอน พร้อมปุ่มรีเซ็ต 1×'
                                      : 'Inspect crisp script details up to 3× with a floating Reset 1× button',
                                ),
                                _buildSlide(
                                  colors: colors,
                                  graphic: _buildSarabunGraphic(
                                    colors,
                                    isThai,
                                  ),
                                  title: isThai
                                      ? 'ฟอนต์สารบรรณ (Sarabun)'
                                      : 'Sarabun Thai Reading Font',
                                  highlightLine: isThai
                                      ? 'ตัวเลือกฟอนต์คำแปลภาษาไทยที่อ่านง่าย สบายตา เหมาะกับการอ่านต่อเนื่อง'
                                      : 'Clean, readable Sarabun typography option for Thai translations',
                                ),
                              ],
                            ),
                          ),

                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (kWhatsNewSlideCount > 1) ...[
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: List.generate(kWhatsNewSlideCount,
                                        (idx) {
                                      final active = idx == _currentIndex;
                                      return GestureDetector(
                                        key: ValueKey('whats_new_dot_$idx'),
                                        onTap: () => _goToPage(idx),
                                        behavior: HitTestBehavior.opaque,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 6,
                                          ),
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 200,
                                            ),
                                            width: active ? 26 : 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: active
                                                  ? colors.primary
                                                  : colors.borderSoft,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    key: const ValueKey(
                                      'whats_new_next_button',
                                    ),
                                    onPressed: _handleNext,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: colors.primary,
                                      foregroundColor: colors.textInverse,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 13,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppTheme.radius,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      isLastSlide
                                          ? (isThai
                                                ? 'เริ่มใช้งาน'
                                                : 'Get Started')
                                          : (isThai ? 'ถัดไป' : 'Next'),
                                      style: GoogleFonts.notoSansThai(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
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
      ),
    );
  }
}
