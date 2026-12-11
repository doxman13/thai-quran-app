import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';

const String kWhatsNewPrefsKey = 'whats_new_2026_12_v5';
const int kWhatsNewSlideCount = 3;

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

/// Centered 3-slide update modal with a welcome-green header, crisp white
/// body, custom corner-anchored feature UI graphics, Skip, dots, and CTA.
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

  Widget _buildThaiVoiceGraphic(AppThemeColors colors, bool isThai) {
    return Container(
      height: 172,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Toggle setting card
          Positioned(
            top: 14,
            left: 14,
            right: 28,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.borderSoft),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: colors.primaryLight,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.volume_up_rounded,
                      size: 17,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isThai ? 'เสียงแปลไทย' : 'Thai Voice',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textStrong,
                      ),
                    ),
                  ),
                  // Custom active toggle track graphic
                  Container(
                    width: 42,
                    height: 24,
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.centerRight,
                    child: Container(
                      width: 19,
                      height: 19,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Corner-peeking mini player bar
          Positioned(
            bottom: -1,
            left: 26,
            right: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                ),
                border: Border.all(color: colors.mushafGoldBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.07),
                    blurRadius: 12,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isThai ? 'อาหรับ → แปลไทย' : 'AR → TH',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.mushafGold,
                              ),
                            ),
                            Text(
                              '01:02',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.mushafGold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: 0.62,
                            minHeight: 5,
                            backgroundColor: colors.primaryLight,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              colors.primary,
                            ),
                          ),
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

  Widget _buildTafsirGraphic(AppThemeColors colors) {
    return Container(
      height: 172,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Faint verse placeholder bar at top
          Positioned(
            top: 14,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 92,
                  height: 9,
                  decoration: BoxDecoration(
                    color: colors.borderSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Container(
                  width: 58,
                  height: 9,
                  decoration: BoxDecoration(
                    color: colors.borderSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ],
            ),
          ),

          // Corner-peeking Tafsir Modal / Tab Sheet
          Positioned(
            top: 36,
            left: 20,
            right: -1,
            bottom: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                ),
                border: Border.all(color: colors.mushafGoldBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                    offset: const Offset(-2, -2),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Tabs Row
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceMuted,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Al-Mukhtasar',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.mushafGoldSoft,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: colors.mushafGoldBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.menu_book_rounded,
                              size: 13,
                              color: colors.mushafGold,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Tazkirul Quran',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: colors.mushafGold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Abstract reading bars
                  Container(
                    height: 9,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: colors.borderSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 9),
                  FractionallySizedBox(
                    widthFactor: 0.82,
                    child: Container(
                      height: 9,
                      decoration: BoxDecoration(
                        color: colors.borderSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  FractionallySizedBox(
                    widthFactor: 0.6,
                    child: Container(
                      height: 9,
                      decoration: BoxDecoration(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ],
              ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQariGraphic(AppThemeColors colors, bool isThai) {
    return Container(
      height: 172,
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Corner-peeking Qari Sheet
          Positioned(
            top: 16,
            left: 20,
            right: -1,
            bottom: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 14, 10),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                ),
                border: Border.all(color: colors.primaryLightBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                    offset: const Offset(-2, -2),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Featured Qari row
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryLight,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.primaryLightBorder),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(
                            Icons.mic_rounded,
                            size: 17,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Dr. Ayman Sowaid',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textStrong,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  _waveBar(colors.primary, 7),
                                  _waveBar(colors.primary, 13),
                                  _waveBar(colors.primary, 9),
                                  _waveBar(colors.primary, 11),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.mushafGoldSoft,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: colors.mushafGoldBorder),
                          ),
                          child: Text(
                            isThai ? 'แนะนำ' : 'Top',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: colors.mushafGold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Secondary Qari row peeking at bottom
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.borderSoft),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: colors.borderSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                height: 8,
                                width: 100,
                                decoration: BoxDecoration(
                                  color: colors.borderSoft,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              const SizedBox(height: 5),
                              Container(
                                height: 6,
                                width: 62,
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: BorderRadius.circular(999),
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
        ],
      ),
    );
  }

  Widget _waveBar(Color color, double height) {
    return Container(
      width: 3,
      height: height,
      margin: const EdgeInsets.only(right: 2.5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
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
                  fontSize: 15,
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
                                  graphic: _buildThaiVoiceGraphic(
                                    colors,
                                    isThai,
                                  ),
                                  title: isThai
                                      ? 'เพิ่มเสียงอ่านความหมายภาษาไทย'
                                      : 'Thai Translation Audio Added',
                                ),
                                _buildSlide(
                                  colors: colors,
                                  graphic: _buildTafsirGraphic(colors),
                                  title: isThai
                                      ? 'ตัฟซีรฉบับใคร่ครวญ'
                                      : 'Reflective Tafsir Added',
                                ),
                                _buildSlide(
                                  colors: colors,
                                  graphic: _buildQariGraphic(colors, isThai),
                                  title: isThai
                                      ? 'ตัวเลือกนักอ่านเพิ่มขึ้น'
                                      : 'More Reciters Added',
                                  highlightLine: isThai
                                      ? 'ขอแนะนำ Dr. Ayman Rushdi Sowaid'
                                      : 'Featuring Dr. Ayman Rushdi Sowaid',
                                ),
                              ],
                            ),
                          ),

                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: List.generate(kWhatsNewSlideCount, (
                                    idx,
                                  ) {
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
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                ),
                                const SizedBox(height: 10),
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
