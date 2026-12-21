import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';

const String kWhatsNewPrefsKey = 'whats_new_2026_12_v7';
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
        style: GoogleFonts.notoSansThai(
          fontSize: 10.5,
          fontWeight: active ? FontWeight.w700 : FontWeight.w600,
          color: active ? Colors.white : colors.textMuted,
        ),
      ),
    );
  }

  Widget _buildIbnKathirGraphic(AppThemeColors colors, bool isThai) {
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
          // Top card: 3-source Tafsir switcher
          Positioned(
            top: 14,
            left: 14,
            right: 22,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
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
                  Expanded(
                    child: Center(
                      child: _buildMiniTabPill(
                        colors,
                        isThai ? 'อัลมุคตะศ็อร' : 'Mukhtasar',
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Center(
                      child: _buildMiniTabPill(
                        colors,
                        isThai ? 'ตัซกีรุลฯ' : 'Tazkirul',
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Center(
                      child: _buildMiniTabPill(
                        colors,
                        isThai ? 'อิบนุกะษีร' : 'Ibn Kathir',
                        active: true,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Corner-peeking parchment Book Mode card
          Positioned(
            bottom: -1,
            left: 24,
            right: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 11, 16, 12),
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
                          isThai
                              ? 'โหมดหนังสือ · 114 ซูเราะฮฺ'
                              : 'Book Mode · 114 Surahs',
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
                          'TH / EN',
                          style: GoogleFonts.notoSans(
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
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
                          textDirection: TextDirection.rtl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'UthmanicHafs',
                            fontSize: 14.5,
                            color: colors.textStrong,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Container(
                          width: 28,
                          height: 1,
                          color: colors.borderSoft,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isThai
                              ? 'ด้วยพระนามของอัลลอฮฺ ผู้ทรงกรุณาปรานี...'
                              : 'In the Name of Allah, the Most Gracious...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: colors.primary,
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

  Widget _buildTransliterationGraphic(AppThemeColors colors, bool isThai) {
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
          // Top card: Arabic + italicized transliteration
          Positioned(
            top: 14,
            left: 14,
            right: 22,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ',
                    textDirection: TextDirection.rtl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'UthmanicHafs',
                      fontSize: 15.5,
                      color: colors.textStrong,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    "bis'mi l-lahi l-raḥmāni l-raḥīmi",
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSans(
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Corner-peeking card: Symbol audio guide sample
          Positioned(
            bottom: -1,
            left: 24,
            right: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 13),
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'dh · ذ',
                      style: GoogleFonts.notoSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isThai ? 'คู่มืออ่านสัญลักษณ์' : 'Pronunciation Guide',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                        ),
                        Text(
                          isThai
                              ? 'เสียงกอรีรายคำ 13 สัญลักษณ์'
                              : '13 symbols with Qari word audio',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 11,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: colors.primaryLight,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.volume_up_rounded,
                      size: 17,
                      color: colors.primary,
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

  Widget _buildLoopPill(
    AppThemeColors colors,
    String label, {
    bool active = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : colors.textMuted,
        ),
      ),
    );
  }

  Widget _buildAudioLoopGraphic(AppThemeColors colors, bool isThai) {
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
          // Top card: Repeat count selector
          Positioned(
            top: 14,
            left: 14,
            right: 22,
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: colors.primaryLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.repeat_rounded,
                          size: 16,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          isThai ? 'เล่นวนซ้ำ' : 'Audio Loop',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                        ),
                      ),
                      _buildLoopPill(colors, '1×'),
                      const SizedBox(width: 4),
                      _buildLoopPill(colors, '3×', active: true),
                      const SizedBox(width: 4),
                      _buildLoopPill(colors, '∞'),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Corner-peeking card: Continue to next loop toggle
          Positioned(
            bottom: -1,
            left: 24,
            right: -1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 13),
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
                      Icons.skip_next_rounded,
                      size: 20,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isThai
                              ? 'เล่นต่อเนื่องรอบถัดไป'
                              : 'Continue to next loop',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isThai
                              ? 'ปรับตั้งค่าได้ทันทีขณะฟัง'
                              : 'Live-apply while listening',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 11.5,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 40,
                    height: 23,
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.centerRight,
                    child: Container(
                      width: 18,
                      height: 18,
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
                                  graphic: _buildIbnKathirGraphic(
                                    colors,
                                    isThai,
                                  ),
                                  title: isThai
                                      ? 'ตัฟซีรอิบนุกะษีร ครบ 114 ซูเราะฮฺ'
                                      : 'Tafsir Ibn Kathir · 114 Surahs',
                                  highlightLine: isThai
                                      ? 'ฉบับย่อ (Abridged) อ่านโหมดหนังสือ รองรับไทยและอังกฤษ พร้อมเก็บไว้อ่านออฟไลน์'
                                      : 'Abridged edition in Book Mode (Thai & English), cached for offline reading',
                                ),
                                _buildSlide(
                                  colors: colors,
                                  graphic: _buildTransliterationGraphic(
                                    colors,
                                    isThai,
                                  ),
                                  title: isThai
                                      ? 'คำอ่านอักษรอังกฤษและคู่มือฟังเสียง'
                                      : 'Transliteration & Audio Guide',
                                  highlightLine: isThai
                                      ? 'ตัวช่วยฝึกอ่านพร้อมตัวอย่างเสียงกอรีรายคำ 13 สัญลักษณ์สำคัญ'
                                      : 'Beginner reading aid with 13 symbol tips & real Qari word audio',
                                ),
                                _buildSlide(
                                  colors: colors,
                                  graphic: _buildAudioLoopGraphic(
                                    colors,
                                    isThai,
                                  ),
                                  title: isThai
                                      ? 'เล่นเสียงวนซ้ำและต่อเนื่องอัตโนมัติ'
                                      : 'Smart Audio Loop Playback',
                                  highlightLine: isThai
                                      ? 'ตั้งรอบวนซ้ำและเล่นต่ออัตโนมัติได้ทันทีขณะฟัง'
                                      : 'Repeat ayahs & auto-advance with live-apply controls',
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
