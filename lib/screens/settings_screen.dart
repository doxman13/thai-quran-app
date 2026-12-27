import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/medina_mushaf_pages.dart';
import '../data/quran_foundation_repository.dart';
import '../data/quran_repository.dart';
import '../database/hifz_repository.dart';
import '../models/mushaf_models.dart';
import '../providers/local_reading_provider.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/notes_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stats_provider.dart';
import '../providers/supabase_provider.dart';
import '../providers/translation_manager_provider.dart';
import '../services/app_update_service.dart';
import '../services/offline_tafsir_manager.dart';
import '../services/remote_content_service.dart';
import '../shared/shared.dart';
import '../theme/app_theme.dart';
import '../theme/thai_reading_typography.dart';
import '../widgets/mushaf_edition_picker_sheet.dart';
import '../widgets/reading_typography_pickers.dart';
import '../widgets/support_dialog.dart';
import '../widgets/transliteration_guide_sheet.dart';
import '../widgets/offline_mushaf_sheet.dart';
import '../widgets/offline_tafsir_sheet.dart';
import '../widgets/translation_download_dialog.dart';
import '../widgets/auth_bottom_sheet.dart';
import '../widgets/reciter_picker_sheet.dart';
import '../widgets/whats_new_banner.dart';
import 'bookmarks_screen.dart';
import 'goals_screen.dart';
import 'hifz_settings_screen.dart' show HifzControlsSheet;
import 'tadabbur_private_screen.dart';

enum SettingsCategoryTab {
  profile,
  reading,
  translations,
  appearance,
  hifz,
}

class SettingsScreen extends StatefulWidget {
  final QuranRepository? repository;
  final SettingsCategoryTab initialCategory;

  const SettingsScreen({
    super.key,
    this.repository,
    this.initialCategory = SettingsCategoryTab.profile,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final QuranFoundationRepository _foundationRepository =
      QuranFoundationRepository();
  bool _isSyncing = false;
  bool _isCheckingUpdate = false;
  String _appVersion = '1.0.3';
  String _appBuildNumber = '14';

  static const String _previewTranslationTh =
      'ด้วยพระนามของอัลลอฮฺ ผู้ทรงกรุณาปรานี ผู้ทรงเมตตาเสมอ';

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Provider.of<SupabaseProvider>(context, listen: false).refreshCurrentUser();
      if (widget.initialCategory != SettingsCategoryTab.profile) {
        _handleInitialCategoryNavigation();
      }
    });
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final version = info.version.split('+').first.trim();
      final build = info.buildNumber.trim();
      setState(() {
        if (version.isNotEmpty) _appVersion = version;
        if (build.isNotEmpty) _appBuildNumber = build;
      });
    } catch (_) {
      // Keep fallback version constants if platform info is unavailable in tests.
    }
  }

  Future<void> _handleCheckForUpdates(
    BuildContext context,
    AppThemeColors colors,
    bool isThai,
  ) async {
    if (_isCheckingUpdate) return;
    setState(() => _isCheckingUpdate = true);
    try {
      // Check both OTA content patches (Cloudflare R2) and Store app version.
      final otaFuture = RemoteContentService.instance.updateAll(
        forceCacheBust: true,
      );
      final result =
          await AppUpdateService.instance.checkManuallyAndPrompt(context);
      final otaResult = await otaFuture;
      if (!context.mounted) return;
      if (otaResult.updated > 0 && (result == null || !result.hasUpdate)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isThai
                  ? 'อัปเดตเนื้อหาคำแปลและตัฟซีรเป็นรุ่น v${otaResult.contentVersion} แล้ว'
                  : 'Quran content updated to v${otaResult.contentVersion}.',
              style: GoogleFonts.notoSansThai(),
            ),
            backgroundColor: colors.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (result == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isThai
                  ? 'ไม่สามารถตรวจสอบการอัปเดตได้ในขณะนี้'
                  : 'Unable to check for updates right now.',
              style: GoogleFonts.notoSansThai(),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else if (!result.hasUpdate) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isThai
                  ? 'คุณกำลังใช้งานเวอร์ชันล่าสุดอยู่แล้ว (v$_appVersion • เนื้อหา v${otaResult.contentVersion})'
                  : 'You are already on the latest version (v$_appVersion • Content v${otaResult.contentVersion}).',
              style: GoogleFonts.notoSansThai(),
            ),
            backgroundColor: colors.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isCheckingUpdate = false);
      }
    }
  }

  void _handleInitialCategoryNavigation() {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final colors = settings.getAppColors();
    final isThai = settings.languageCode == 'th';

    switch (widget.initialCategory) {
      case SettingsCategoryTab.hifz:
        _showHifzDevicesSheet(context, colors, isThai);
        break;
      case SettingsCategoryTab.reading:
        _showTypographySheet(context, settings, colors, isThai);
        break;
      case SettingsCategoryTab.translations:
        _showTranslationsSheet(context, settings, colors, isThai);
        break;
      case SettingsCategoryTab.appearance:
        _showAppearanceSheet(context, settings, colors, isThai);
        break;
      default:
        break;
    }
  }

  // ── Sync Handler ─────────────────────────────────────────────────────────────
  Future<void> _handleManualSync(
    BuildContext context,
    SupabaseProvider supabaseProv,
    SettingsProvider settingsProv,
    LocalReadingProvider readingProv,
    MushafReadingProvider mushafProv,
    NotesProvider notesProv,
    StatsProvider statsProv,
    bool isThai,
  ) async {
    if (!supabaseProv.isLoggedIn) {
      _showAuthBottomSheet(context, isThai, settingsProv.getAppColors());
      return;
    }

    if (_isSyncing) return;
    setState(() => _isSyncing = true);

    try {
      await supabaseProv.refreshCurrentUser();
      await readingProv.flushPendingProfileSyncs();
      await readingProv.flushPendingRecentReadingSync();
      await readingProv.flushPendingReadingStateSync();
      await mushafProv.flushPendingProfileSyncs();
      await mushafProv.flushPendingRecentReadingSync();
      await statsProv.flushPendingSave();

      await settingsProv.syncWithSupabase(supabaseProv.userId);
      if (visibleMushafTypeIds.contains(settingsProv.preferredMushafId) &&
          settingsProv.preferredMushafId != mushafProv.displayMushafId) {
        final targetId = settingsProv.preferredMushafId;
        final isBundled = targetId == 2 || targetId == 21;
        if (isBundled ||
            await QuranFoundationRepository().countOfflinePages(
                  mushafId: targetId,
                ) >=
                mushafTypeById(targetId).pageCount) {
          await mushafProv.setDisplayMushafId(targetId);
        }
      }
      await readingProv.syncBookmarksAndProfilesWithSupabase(
        supabaseProv.userId,
      );
      await readingProv.syncReadingStateWithSupabase(supabaseProv.userId);
      await mushafProv.syncWithSupabase(supabaseProv.userId);
      await notesProv.syncWithSupabase();
      await statsProv.syncWithSupabase(supabaseProv.userId);
      await HifzRepository.instance.syncWithSupabase();
      await HifzRepository.instance.syncHistoryWithSupabase();

      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              isThai
                  ? 'ซิงค์ข้อมูลกับคลาวด์สำเร็จเรียบร้อย'
                  : 'Cloud data synchronized successfully',
              style: GoogleFonts.notoSansThai(),
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              isThai ? 'เกิดข้อผิดพลาดในการซิงค์: $e' : 'Sync error: $e',
              style: GoogleFonts.notoSansThai(),
            ),
            backgroundColor: Colors.red.shade700,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  // ── Reset Defaults ───────────────────────────────────────────────────────────
  Future<void> _confirmAndResetDefaults(
    BuildContext context,
    SettingsProvider settings,
    AppThemeColors colors,
    bool isThai,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          side: BorderSide(color: colors.borderSoft),
        ),
        title: Text(
          isThai ? 'คืนค่าเริ่มต้นทั้งหมด?' : 'Reset All Settings?',
          style: GoogleFonts.notoSansThai(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            color: colors.textStrong,
          ),
        ),
        content: Text(
          isThai
              ? 'ขนาดตัวอักษร ธีมแสดงผล คำแปล และค่าการอ่านจะถูกคืนเป็นค่ามาตรฐานดั้งเดิม (ไม่กระทบบุ๊กมาร์กและบันทึก)'
              : 'Typography, theme, active translations, and reading options will be restored to defaults. Your bookmarks and notes will not be affected.',
          style: GoogleFonts.notoSansThai(
            fontSize: 13,
            color: colors.textMuted,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              isThai ? 'ยกเลิก' : 'Cancel',
              style: GoogleFonts.notoSansThai(
                color: colors.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              isThai ? 'คืนค่าเริ่มต้น' : 'Reset to Defaults',
              style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await settings.resetToDefaults();
      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              isThai
                  ? 'คืนค่าเริ่มต้นเรียบร้อยแล้ว'
                  : 'Settings restored to defaults',
              style: GoogleFonts.notoSansThai(),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Sign Out & Delete Account ───────────────────────────────────────────────
  Future<void> _confirmSignOut(
    BuildContext context,
    SupabaseProvider supabaseProv,
    AppThemeColors colors,
    bool isThai,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          side: BorderSide(color: colors.borderSoft),
        ),
        title: Text(
          isThai ? 'ออกจากระบบ?' : 'Sign Out?',
          style: GoogleFonts.notoSansThai(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            color: colors.textStrong,
          ),
        ),
        content: Text(
          isThai
              ? 'คุณต้องการออกจากระบบใช่หรือไม่? ข้อมูลของคุณที่ซิงค์ไว้จะปลอดภัยอยู่บนคลาวด์ และข้อมูลบัญชีในเครื่องนี้จะถูกล้างออก'
              : 'Are you sure you want to sign out? Your synced data remains safely backed up in the cloud, and account data on this device will be cleared.',
          style: GoogleFonts.notoSansThai(
            fontSize: 13,
            color: colors.textMuted,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              isThai ? 'ยกเลิก' : 'Cancel',
              style: GoogleFonts.notoSansThai(
                color: colors.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              isThai ? 'ออกจากระบบ' : 'Sign Out',
              style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final localReadingProv = this.context.read<LocalReadingProvider>();
      final mushafProv = this.context.read<MushafReadingProvider>();
      final notesProv = this.context.read<NotesProvider>();
      final statsProv = this.context.read<StatsProvider>();

      try {
        await localReadingProv.flushPendingProfileSyncs();
        await localReadingProv.flushPendingRecentReadingSync();
        await localReadingProv.flushPendingReadingStateSync();
        await mushafProv.flushPendingProfileSyncs();
        await mushafProv.flushPendingRecentReadingSync();
        await statsProv.flushPendingSave();
      } catch (_) {}

      await supabaseProv.signOut();

      await localReadingProv.clearAllLocal();
      await mushafProv.clearAllLocal();
      await notesProv.clearAllLocal();
      await statsProv.clearAllLocal();
      await HifzRepository.instance.clearAllLocalData();

      if (mounted) {
        ScaffoldMessenger.of(this.context).showSnackBar(
          SnackBar(
            content: Text(
              isThai ? 'ออกจากระบบเรียบร้อยแล้ว' : 'Signed out successfully',
              style: GoogleFonts.notoSansThai(),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _confirmDeleteAccount(
    BuildContext context,
    SupabaseProvider supabaseProv,
    AppThemeColors colors,
    bool isThai,
  ) async {
    final localReadingProv = context.read<LocalReadingProvider>();
    final mushafProv = context.read<MushafReadingProvider>();
    final notesProv = context.read<NotesProvider>();
    final statsProv = context.read<StatsProvider>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          side: BorderSide(color: colors.borderSoft),
        ),
        title: Text(
          isThai ? 'ลบบัญชีผู้ใช้ถาวร?' : 'Delete Account Permanently?',
          style: GoogleFonts.notoSansThai(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            color: const Color(0xFFDC2626),
          ),
        ),
        content: Text(
          isThai
              ? 'การกระทำนี้ไม่สามารถย้อนกลับได้ ข้อมูลการซิงค์คลาวด์ บุ๊กมาร์ก และบันทึกตะดับบุรที่เชื่อมโยงกับบัญชีนี้จะถูกนำออกจากระบบ'
              : 'This action cannot be undone. All cloud backups, bookmarks, and sync records tied to this account will be permanently removed.',
          style: GoogleFonts.notoSansThai(
            fontSize: 13,
            color: colors.textMuted,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              isThai ? 'ยกเลิก' : 'Cancel',
              style: GoogleFonts.notoSansThai(
                color: colors.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              isThai ? 'ยืนยันลบบัญชี' : 'Delete Account',
              style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final ok = await supabaseProv.deleteAccount();
      if (!mounted) return;

      if (ok) {
        await localReadingProv.clearAllLocal();
        await mushafProv.clearAllLocal();
        await notesProv.clearAllLocal();
        await statsProv.clearAllLocal();
        await HifzRepository.instance.clearAllLocalData();

        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text(
                isThai
                    ? 'ลบบัญชีและล้างข้อมูลทั้งหมดเรียบร้อยแล้ว'
                    : 'Account deleted and all data cleared',
                style: GoogleFonts.notoSansThai(),
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text(
                isThai
                    ? 'เกิดข้อผิดพลาดในการลบบัญชี โปรดลองใหม่อีกครั้ง'
                    : 'Failed to delete account. Please try again.',
                style: GoogleFonts.notoSansThai(),
              ),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  // ── Navigation Shortcuts ───────────────────────────────────────────────────
  void _openGoals() {
    final supabaseProv = Provider.of<SupabaseProvider>(context, listen: false);
    if (!supabaseProv.isLoggedIn) {
      AuthRequiredDialog.show(
        context,
        featureName: 'เป้าหมายการอ่าน (Reading Goals)',
        reason:
            'การสร้างและติดตามเป้าหมายการอ่านจำเป็นต้องเข้าสู่ระบบ เพื่อบันทึกความคืบหน้าบนคลาวด์',
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GoalsScreen(
          repository: widget.repository ?? QuranRepository(),
          foundationRepository: _foundationRepository,
        ),
      ),
    );
  }

  void _openBookmarks() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BookmarksScreen(
          repository: widget.repository ?? QuranRepository(),
        ),
      ),
    );
  }

  void _openTadabburNotes() {
    final supabaseProv = Provider.of<SupabaseProvider>(context, listen: false);
    if (!supabaseProv.isLoggedIn) {
      AuthRequiredDialog.show(
        context,
        featureName: 'บันทึกตะดับบุร (Tadabbur Notes)',
        reason:
            'การดูและจัดการบันทึกตะดับบุรจำเป็นต้องเข้าสู่ระบบ เพื่อจัดเก็บข้อมูลอย่างปลอดภัยบนคลาวด์',
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TadabburPrivateScreen(
          repository: widget.repository ?? QuranRepository(),
        ),
      ),
    );
  }

  // ── Main Build Method ──────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context);
    final supabaseProv = Provider.of<SupabaseProvider>(context);
    final readingProv = Provider.of<LocalReadingProvider>(context);
    final mushafProv = Provider.of<MushafReadingProvider>(context);
    final notesProv = Provider.of<NotesProvider>(context);
    final statsProv = Provider.of<StatsProvider>(context);
    final colors = settings.getAppColors();
    final isThai = settings.languageCode == 'th';
    final canPop = Navigator.canPop(context);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: canPop
          ? AppBar(
              backgroundColor: colors.background,
              elevation: 0,
              foregroundColor: colors.primary,
              title: Text(
                isThai ? 'โปรไฟล์ & การตั้งค่า' : 'Profile & Settings',
                style: GoogleFonts.notoSansThai(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: colors.primary,
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── 1. Profile Avatar & User Identity ────────────────────────
              _buildProfileHeader(
                context,
                supabaseProv,
                settings,
                colors,
                isThai,
              ),
              const SizedBox(height: 20),

              // ── 2. Category: ACCOUNT ─────────────────────────────────────
              _buildSectionHeader(isThai ? 'บัญชีผู้ใช้' : 'ACCOUNT', colors),
              const SizedBox(height: 8),
              _buildGroupCard(
                colors: colors,
                children: [
                  _RevealListTile(
                    icon: Icons.star_rounded,
                    iconBg: const Color(0xFFFEF3C7),
                    iconColor: const Color(0xFFD97706),
                    title: isThai ? 'สถานะบัญชี' : 'Membership',
                    subtitle: supabaseProv.isLoggedIn
                        ? (isThai
                            ? 'บัญชีสมาชิกคลาวด์'
                            : 'Cloud Account')
                        : (isThai
                            ? 'ผู้ใช้งานทั่วไป (ออฟไลน์)'
                            : 'Local Guest Mode'),
                    trailing: _isSyncing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: Color(0xFF9CA3AF),
                          ),
                    onTap: () => _handleManualSync(
                      context,
                      supabaseProv,
                      settings,
                      readingProv,
                      mushafProv,
                      notesProv,
                      statsProv,
                      isThai,
                    ),
                  ),
                  _RevealListTile(
                    icon: Icons.person_rounded,
                    iconBg: const Color(0xFFEFF6FF),
                    iconColor: const Color(0xFF2563EB),
                    title: isThai ? 'ข้อมูลโปรไฟล์' : 'Edit Profile',
                    subtitle: supabaseProv.isLoggedIn
                        ? (supabaseProv.displayName.isNotEmpty
                            ? supabaseProv.displayName
                            : (supabaseProv.userEmail.isNotEmpty
                                ? supabaseProv.userEmail
                                : (isThai ? 'แก้ไขชื่อ & บัญชี' : 'Edit details')))
                        : (isThai
                            ? 'เข้าสู่ระบบ / ลงทะเบียน'
                            : 'Sign In / Register'),
                    onTap: () {
                      if (supabaseProv.isLoggedIn) {
                        _showEditDisplayNameDialog(
                          context,
                          supabaseProv,
                          colors,
                          isThai,
                        );
                      } else {
                        _showAuthBottomSheet(context, isThai, colors);
                      }
                    },
                  ),
                  _RevealListTile(
                    icon: Icons.timer_outlined,
                    iconBg: const Color(0xFFDCFCE7),
                    iconColor: const Color(0xFF16A34A),
                    title: isThai ? 'เป้าหมายการอ่าน' : 'Reading Goals',
                    subtitle: isThai
                        ? 'จัดการเป้าหมายและแผนการอ่าน'
                        : 'Manage reading goals & plans',
                    onTap: _openGoals,
                  ),
                  _RevealListTile(
                    icon: Icons.chat_bubble_outline_rounded,
                    iconBg: const Color(0xFFF3E8FF),
                    iconColor: const Color(0xFF9333EA),
                    title: isThai ? 'บันทึกตะดับบุร' : 'My Tadabbur Notes',
                    subtitle: isThai
                        ? '${notesProv.personalNotes.length} บันทึกข้อคิด'
                        : '${notesProv.personalNotes.length} notes',
                    onTap: _openTadabburNotes,
                  ),
                  _RevealListTile(
                    icon: Icons.bookmark_border_rounded,
                    iconBg: const Color(0xFFFFFBEB),
                    iconColor: const Color(0xFFB45309),
                    title: isThai ? 'ที่คั่นหน้า & ประวัติ' : 'Bookmarks & History',
                    subtitle: isThai
                        ? 'ดูรายการที่คั่นและอ่านค้าง'
                        : 'Saved bookmarks & history',
                    onTap: _openBookmarks,
                  ),
                  _RevealListTile(
                    icon: Icons.devices_rounded,
                    iconBg: const Color(0xFFE0F2FE),
                    iconColor: const Color(0xFF0284C7),
                    title: isThai ? 'อุปกรณ์ฮิฟซ์ & รีโมท' : 'Manage Devices',
                    subtitle: isThai
                        ? 'เชื่อมต่อรีโมทเปลี่ยนหน้าบลูทูธ'
                        : 'Bluetooth page turners',
                    onTap: () => _showHifzDevicesSheet(context, colors, isThai),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // ── 5. Category: APPEARANCE ──────────────────────────────────
              _buildSectionHeader(isThai ? 'การแสดงผล' : 'APPEARANCE', colors),
              const SizedBox(height: 8),
              _buildGroupCard(
                colors: colors,
                children: [
                  _RevealListTile(
                    icon: Icons.palette_outlined,
                    iconBg: const Color(0xFFFFEDD5),
                    iconColor: const Color(0xFFEA580C),
                    title: isThai ? 'ธีมหน้าจอ' : 'Appearance',
                    subtitle: switch (settings.themeModePreference) {
                      AppThemeModePreference.system =>
                        isThai ? 'ตามระบบ (อัตโนมัติ)' : 'Follow system',
                      AppThemeModePreference.light =>
                        isThai ? 'โหมดสว่าง (Light)' : 'Light',
                      AppThemeModePreference.dark =>
                        isThai ? 'โหมดมืด (Dark)' : 'Dark',
                    },
                    onTap: () =>
                        _showAppearanceSheet(context, settings, colors, isThai),
                  ),
                  _RevealListTile(
                    icon: Icons.view_compact_alt_rounded,
                    iconBg: const Color(0xFFFCE7F3),
                    iconColor: const Color(0xFFDB2777),
                    title: isThai ? 'รูปแบบการแสดงผล' : 'Display Mode',
                    subtitle: settings.readingDisplayMode == SettingsProvider.quranOnlyMode
                        ? (isThai ? 'เฉพาะภาษาอาหรับ' : 'Arabic Only')
                        : settings.readingDisplayMode == SettingsProvider.translationOnlyMode
                            ? (isThai ? 'เฉพาะคำแปล' : 'Translation Only')
                            : (isThai ? 'อาหรับพร้อมคำแปล' : 'Arabic & Translation'),
                    onTap: () => _showDisplayModeSheet(
                      context,
                      settings,
                      colors,
                      isThai,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // ── 6. Category: READING PREFERENCES ─────────────────────────
              _buildSectionHeader(
                isThai ? 'การตั้งค่าการอ่าน' : 'READING PREFERENCES',
                colors,
              ),
              const SizedBox(height: 8),
              _buildGroupCard(
                colors: colors,
                children: [
                  _RevealListTile(
                    icon: Icons.language_rounded,
                    iconBg: const Color(0xFFEFF6FF),
                    iconColor: const Color(0xFF2563EB),
                    title: isThai ? 'ภาษาของแอป' : 'App Language',
                    subtitle:
                        settings.languageCode == 'th' ? 'ภาษาไทย' : 'English',
                    onTap: () =>
                        _showLanguageSheet(context, settings, colors, isThai),
                  ),
                  _RevealListTile(
                    icon: Icons.text_fields_rounded,
                    iconBg: colors.primaryLight,
                    iconColor: colors.primary,
                    title: isThai ? 'แบบอักษร & ขนาด' : 'Typography & Font Size',
                    subtitle: _typographySummarySubtitle(settings, isThai),
                    onTap: () => _showTypographySheet(
                      context,
                      settings,
                      colors,
                      isThai,
                    ),
                  ),
                  _RevealListTile(
                    icon: Icons.auto_stories_rounded,
                    iconBg: colors.mushafGoldSoft,
                    iconColor: colors.mushafGold,
                    title: isThai
                        ? 'ฉบับมุศหัฟเริ่มต้น'
                        : 'Default Mushaf Edition',
                    subtitle: _mushafEditionSummarySubtitle(
                      mushafProv.displayMushafId,
                      mushafProv.v4TajweedEnabled,
                      isThai,
                    ),
                    onTap: () => MushafEditionPickerSheet.show(
                      context,
                      colors: colors,
                      repository: _foundationRepository,
                    ),
                  ),
                  _RevealListTile(
                    icon: Icons.menu_book_rounded,
                    iconBg: const Color(0xFFEAF2EE),
                    iconColor: const Color(0xFF0E5A4A),
                    title: isThai ? 'ชุดคำแปลอัลกุรอาน' : 'Translations',
                    subtitle: _resolveTranslationDisplayName(
                      settings.primaryTranslationId,
                      settings.languageCode,
                    ),
                    onTap: () => _showTranslationsSheet(
                      context,
                      settings,
                      colors,
                      isThai,
                    ),
                  ),
                  _RevealListTile(
                    icon: Icons.graphic_eq_rounded,
                    iconBg: colors.primaryLight,
                    iconColor: colors.primary,
                    title: isThai ? 'เสียงผู้อ่านกุรอาน' : 'Recitation Voice',
                    subtitle: settings.playThaiTranslationAudio
                        ? '${settings.reciterDisplayName} · ${isThai ? '+ ไทย' : '+ TH'}'
                        : settings.reciterDisplayName,
                    onTap: () => _showReciterSheet(
                      context,
                      settings,
                      colors,
                      isThai,
                    ),
                  ),
                  _RevealListTile(
                    icon: Icons.translate_rounded,
                    iconBg: const Color(0xFFF0FDFA),
                    iconColor: const Color(0xFF0F766E),
                    title: isThai ? 'คำแปลทีละคำ (WBW)' : 'Word by Word',
                    subtitle: isThai
                        ? 'แสดงความหมายใต้คำศัพท์'
                        : 'Show translation per word',
                    trailing: Switch.adaptive(
                      value: settings.showWordByWord,
                      activeThumbColor: colors.primary,
                      onChanged: (val) => settings.toggleShowWordByWord(val),
                    ),
                  ),
                  _RevealListTile(
                    icon: Icons.record_voice_over_rounded,
                    iconBg: colors.primaryLight,
                    iconColor: colors.primary,
                    title: isThai
                        ? 'คำอ่าน (อักษรอังกฤษ)'
                        : 'Transliteration',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => TransliterationGuideSheet.show(
                            context,
                            colors: colors,
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: colors.primary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            isThai ? 'คู่มืออ่าน' : 'Guide',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Switch.adaptive(
                          value: settings.showTransliteration,
                          activeThumbColor: colors.primary,
                          onChanged: (val) =>
                              settings.setShowTransliteration(val),
                        ),
                      ],
                    ),
                    onTap: () => settings.setShowTransliteration(
                      !settings.showTransliteration,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: ArabicScriptStyleSelector(
                      settings: settings,
                      colors: colors,
                      isThai: isThai,
                      isDark: settings.isDarkMode,
                      showPreview: false,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // ── 7. Category: STORAGE & DATA ──────────────────────────────
              _buildSectionHeader(
                isThai ? 'ข้อมูลและระบบ' : 'STORAGE & DATA',
                colors,
              ),
              const SizedBox(height: 8),
              _buildGroupCard(
                colors: colors,
                children: [
                  _RevealListTile(
                    icon: Icons.download_for_offline_outlined,
                    iconBg: colors.primaryLight,
                    iconColor: colors.primary,
                    title: isThai
                        ? 'ดาวน์โหลดมุศหัฟออฟไลน์'
                        : 'Offline Mushaf Editions',
                    subtitle: isThai
                        ? 'ดาวน์โหลดฉบับ 1439H+ และ 1422H ไว้อ่านไม่ใช้เน็ต'
                        : 'Download 1439H+ & 1422H for offline use',
                    onTap: () => OfflineMushafSheet.show(
                      context,
                      colors: colors,
                    ),
                  ),
                  ListenableBuilder(
                    listenable: OfflineTafsirManager.instance,
                    builder: (context, _) {
                      final tafsirDl = OfflineTafsirManager.instance;
                      final subtitle = tafsirDl.activePack != null
                          ? (isThai
                              ? 'กำลังดาวน์โหลด ${tafsirDl.completed}/${tafsirDl.total} ซูเราะฮฺ...'
                              : 'Downloading ${tafsirDl.completed}/${tafsirDl.total} surahs...')
                          : (isThai
                              ? 'บันทึกอิบนุกะษีรและตัซกีรุลกุรอานไว้อ่านไม่ใช้เน็ต'
                              : 'Save Ibn Kathir & Tazkirul Quran for offline use');
                      return _RevealListTile(
                        icon: Icons.menu_book_outlined,
                        iconBg: colors.primaryLight,
                        iconColor: colors.primary,
                        title: isThai
                            ? 'ดาวน์โหลดตัฟซีรออฟไลน์'
                            : 'Offline Tafsir Packs',
                        subtitle: subtitle,
                        onTap: () => OfflineTafsirSheet.show(
                          context,
                          colors: colors,
                        ),
                      );
                    },
                  ),
                  _RevealListTile(
                    icon: Icons.restart_alt_rounded,
                    iconBg: const Color(0xFFF3F4F6),
                    iconColor: const Color(0xFF4B5563),
                    title: isThai ? 'คืนค่าเริ่มต้น' : 'Reset Defaults',
                    subtitle: isThai
                        ? 'รีเซ็ตการตั้งค่ากลับสู่ค่ามาตรฐาน'
                        : 'Restore settings to default',
                    onTap: () => _confirmAndResetDefaults(
                      context,
                      settings,
                      colors,
                      isThai,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // ── 8. Category: SUPPORT ─────────────────────────────────────
              _buildSectionHeader(isThai ? 'สนับสนุน & ข้อมูล' : 'SUPPORT', colors),
              const SizedBox(height: 8),
              _buildGroupCard(
                colors: colors,
                children: [
                  _RevealListTile(
                    icon: Icons.mail_outline_rounded,
                    iconBg: const Color(0xFFE0F2FE),
                    iconColor: const Color(0xFF0284C7),
                    title: isThai ? 'ส่งความคิดเห็น & แจ้งปัญหา' : 'Send Feedback',
                    subtitle: isThai
                        ? 'ช่วยเราพัฒนาแอปให้ดียิ่งขึ้น'
                        : 'Help us improve the app',
                    onTap: () {
                      launchUrl(
                        Uri.parse(
                          'mailto:support@quran-th.com?subject=Thai%20Quran%20App%20Feedback',
                        ),
                        mode: LaunchMode.externalApplication,
                      );
                    },
                  ),
                  _RevealListTile(
                    icon: Icons.favorite_outline_rounded,
                    iconBg: const Color(0xFFFEF3C7),
                    iconColor: const Color(0xFF8A6530),
                    title: isThai ? 'สนับสนุนผู้พัฒนา' : 'Support Developer',
                    subtitle: isThai
                        ? 'ร่วมสนับสนุนโครงการอัลกุรอาน'
                        : 'Support ongoing development',
                    onTap: () => SupportDialog.show(context),
                  ),
                  _RevealListTile(
                    icon: Icons.info_outline_rounded,
                    iconBg: const Color(0xFFF3F4F6),
                    iconColor: const Color(0xFF4B5563),
                    title: isThai ? 'เกี่ยวกับแอปพลิเคชัน' : 'About',
                    subtitle: 'Thai Quran v$_appVersion ($_appBuildNumber)',
                    onTap: () => _showAboutSheet(context, colors, isThai),
                  ),
                  _RevealListTile(
                    icon: Icons.auto_awesome_rounded,
                    iconBg: const Color(0xFFECFDF5),
                    iconColor: const Color(0xFF0E5A4A),
                    title: isThai ? 'ฟีเจอร์ใหม่' : 'New Features',
                    subtitle: isThai
                        ? 'ดูไฮไลท์และความสามารถใหม่ล่าสุด'
                        : 'Explore the latest highlights & updates',
                    onTap: () => showWhatsNewScreen(
                      context,
                      colors: colors,
                      isThai: isThai,
                    ),
                  ),
                  _RevealListTile(
                    icon: Icons.system_update_rounded,
                    iconBg: colors.primaryLight,
                    iconColor: colors.primary,
                    title: isThai ? 'ตรวจสอบการอัปเดต' : 'Check for Updates',
                    subtitle: _isCheckingUpdate
                        ? (isThai ? 'กำลังตรวจสอบ...' : 'Checking...')
                        : (isThai
                            ? 'เวอร์ชันปัจจุบัน v$_appVersion'
                            : 'Current version v$_appVersion'),
                    trailing: _isCheckingUpdate
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colors.primary,
                            ),
                          )
                        : null,
                    onTap: _isCheckingUpdate
                        ? null
                        : () => _handleCheckForUpdates(context, colors, isThai),
                  ),
                  _RevealListTile(
                    icon: Icons.privacy_tip_outlined,
                    iconBg: const Color(0xFFF3F4F6),
                    iconColor: const Color(0xFF4B5563),
                    title: isThai ? 'นโยบายความเป็นส่วนตัว' : 'Privacy Policy',
                    subtitle: 'https://quran-th.com/privacy',
                    onTap: () async {
                      final uri = Uri.parse('https://quran-th.com/privacy');
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                  ),
                  if (supabaseProv.isLoggedIn) ...[
                    _RevealListTile(
                      icon: Icons.delete_outline_rounded,
                      iconBg: const Color(0xFFFEE2E2),
                      iconColor: const Color(0xFFDC2626),
                      title: isThai ? 'ลบบัญชีผู้ใช้' : 'Delete Account',
                      subtitle: isThai
                          ? 'ลบข้อมูลและประวัติทั้งหมดถาวร'
                          : 'Permanently delete account',
                      isDestructive: true,
                      onTap: () => _confirmDeleteAccount(
                        context,
                        supabaseProv,
                        colors,
                        isThai,
                      ),
                    ),
                    _RevealListTile(
                      icon: Icons.logout_rounded,
                      iconBg: const Color(0xFFFEE2E2),
                      iconColor: const Color(0xFFDC2626),
                      title: isThai ? 'ออกจากระบบ' : 'Sign Out',
                      subtitle: isThai
                          ? 'ออกจากบัญชีในอุปกรณ์นี้'
                          : 'Sign out on this device',
                      isDestructive: true,
                      onTap: () => _confirmSignOut(
                        context,
                        supabaseProv,
                        colors,
                        isThai,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  // ── Header Widget ──────────────────────────────────────────────────────────
  Widget _buildProfileHeader(
    BuildContext context,
    SupabaseProvider supabaseProv,
    SettingsProvider settings,
    AppThemeColors colors,
    bool isThai,
  ) {
    final isLoggedIn = supabaseProv.isLoggedIn;
    final displayName = isLoggedIn
        ? (supabaseProv.displayName.isNotEmpty
            ? supabaseProv.displayName
            : (supabaseProv.userEmail.isNotEmpty
                ? supabaseProv.userEmail.split('@').first
                : (isThai ? 'ผู้ใช้งาน' : 'User')))
        : (isThai ? 'ผู้ใช้งานทั่วไป' : 'Guest User');
    final subtitle = isLoggedIn
        ? (supabaseProv.userEmail.isNotEmpty
            ? supabaseProv.userEmail
            : (isThai ? 'เข้าสู่ระบบแล้ว' : 'Signed in'))
        : (isThai
            ? 'เข้าสู่ระบบเพื่อสำรองข้อมูลและซิงค์คลาวด์'
            : 'Sign in to sync your data across devices');

    final initialLetter = displayName.isNotEmpty
        ? displayName.characters.first.toUpperCase()
        : 'Q';

    return Column(
      children: [
        // Avatar circle with pencil badge
        Center(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              GestureDetector(
                onTap: () {
                  if (isLoggedIn) {
                    _showEditDisplayNameDialog(
                      context,
                      supabaseProv,
                      colors,
                      isThai,
                    );
                  } else {
                    _showAuthBottomSheet(context, isThai, colors);
                  }
                },
                child: Container(
                  width: 86,
                  height: 86,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5EBE1),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFE8DACB),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Center(
                    child: isLoggedIn
                        ? Text(
                            initialLetter,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF8A6530),
                            ),
                          )
                        : const Icon(
                            Icons.person_outline_rounded,
                            size: 42,
                            color: Color(0xFF8A6530),
                          ),
                  ),
                ),
              ),
              Positioned(
                right: -2,
                bottom: 0,
                child: GestureDetector(
                  onTap: () {
                    if (isLoggedIn) {
                      _showEditDisplayNameDialog(
                        context,
                        supabaseProv,
                        colors,
                        isThai,
                      );
                    } else {
                      _showAuthBottomSheet(context, isThai, colors);
                    }
                  },
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: const Color(0xFF5A3825),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(
                      Icons.edit_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Display Name
        Text(
          displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.notoSansThai(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: colors.textStrong,
          ),
        ),
        const SizedBox(height: 4),

        // Subtitle / Email
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.notoSansThai(
            fontSize: 13,
            color: colors.textMuted,
          ),
        ),
        const SizedBox(height: 12),

        // Status Badge Pill
        InkWell(
          onTap: () {
            if (isLoggedIn) {
              _handleManualSync(
                context,
                supabaseProv,
                settings,
                Provider.of<LocalReadingProvider>(context, listen: false),
                Provider.of<MushafReadingProvider>(context, listen: false),
                Provider.of<NotesProvider>(context, listen: false),
                Provider.of<StatsProvider>(context, listen: false),
                isThai,
              );
            } else {
              _showAuthBottomSheet(context, isThai, colors);
            }
          },
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.star_rounded,
                  size: 15,
                  color: Color(0xFFB45309),
                ),
                const SizedBox(width: 6),
                Text(
                  isLoggedIn
                      ? (isThai
                          ? 'บัญชีคลาวด์ (ซิงค์แล้ว)'
                          : 'Cloud Member (Synced)')
                      : (isThai
                          ? 'โหมดออฟไลน์ (แตะเพื่อเชื่อมต่อ)'
                          : 'Offline Mode (Tap to sync)'),
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFB45309),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── Section Header ─────────────────────────────────────────────────────────
  Widget _buildSectionHeader(String title, AppThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 2),
      child: Text(
        title,
        style: GoogleFonts.notoSansThai(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: const Color(0xFF8A6530),
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  // ── Group Card Container ───────────────────────────────────────────────────
  Widget _buildGroupCard({
    required AppThemeColors colors,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Column(
          children: [
            for (int i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  color: colors.borderSoft.withValues(alpha: 0.7),
                  indent: 58,
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }

  // ── Helper: Resolve Translation Name ───────────────────────────────────────
  String _resolveTranslationDisplayName(String id, String langCode) {
    final opt = TranslationConstants.getKnownOption(id);
    if (opt != null) {
      return opt.displayName(langCode);
    }
    return id == 'thai_v3'
        ? (langCode == 'th'
            ? 'ภาษาไทย · สมาคมนักเรียนเก่าอาหรับฯ'
            : 'Thai · Arab Alumni Association')
        : id;
  }

  String _typographySummarySubtitle(
    SettingsProvider settings,
    bool isThai,
  ) {
    final scriptLabel = settings.arabicFontFamily == 'IndoPak'
        ? (isThai ? 'มะญีดี' : 'Majeedi')
        : (settings.showTajweedColors
            ? (isThai ? 'ตัจญ์วีด' : 'Tajweed')
            : (isThai ? 'อุษมานี' : 'Uthmani'));
    final thaiFontLabel = normalizeThaiReadingFont(settings.thaiFontFamily);
    return '$scriptLabel · $thaiFontLabel · ${settings.arabicFontSize.round()}/${settings.translationFontSize.round()}px';
  }

  String _mushafEditionSummarySubtitle(
    int mushafId,
    bool v4TajweedEnabled,
    bool isThai,
  ) {
    final pages = getPagesCountForMushaf(mushafId);
    final pagesSuffix = isThai ? '$pages หน้า' : '$pages pages';
    switch (mushafId) {
      case 6:
        return isThai
            ? 'มะญีดี 15 บรรทัด · $pagesSuffix'
            : 'Majeedi 15-Line · $pagesSuffix';
      case 1:
        return isThai
            ? 'มุศหัฟมะดีนะฮฺ 1422H · $pagesSuffix'
            : 'Madinah 1422H · $pagesSuffix';
      case 19:
        final tajweedSuffix =
            v4TajweedEnabled ? (isThai ? ' (ตัจญ์วีด)' : ' (Tajweed)') : '';
        return isThai
            ? 'มุศหัฟมะดีนะฮฺ 1439H+$tajweedSuffix · $pagesSuffix'
            : 'Madinah 1439H+$tajweedSuffix · $pagesSuffix';
      case 21:
        return isThai
            ? 'มุศหัฟมะดีนะฮฺ 1405H (ตัจญ์วีด) · $pagesSuffix'
            : 'Madinah 1405H (Tajweed) · $pagesSuffix';
      case 2:
      default:
        return isThai
            ? 'มุศหัฟมะดีนะฮฺ 1405H · $pagesSuffix'
            : 'Madinah 1405H · $pagesSuffix';
    }
  }

  // ── Bottom Sheet: Typography & Font Size ───────────────────────────────────
  void _showTypographySheet(
    BuildContext context,
    SettingsProvider settings,
    AppThemeColors colors,
    bool isThai,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Consumer<SettingsProvider>(
          builder: (context, liveSettings, _) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  24 + MediaQuery.of(context).viewInsets.bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: colors.borderSoft,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isThai
                              ? 'แบบอักษร & ขนาดตัวหนังสือ'
                              : 'Typography & Font Size',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Live Verse Preview Box
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: colors.borderSoft),
                      ),
                      child: Column(
                        children: [
                          ArabicScriptPreviewText(
                            arabicFontFamily: liveSettings.arabicFontFamily,
                            showTajweedColors: liveSettings.showTajweedColors,
                            fontSize: liveSettings.arabicFontSize,
                            textColor: colors.textStrong,
                            isDark: liveSettings.isDarkMode,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _previewTranslationTh,
                            textAlign: TextAlign.center,
                            locale: const Locale('th', 'TH'),
                            style: thaiReadingTextStyle(
                              liveSettings.thaiFontFamily,
                              fontSize: liveSettings.translationFontSize,
                              color: colors.textMuted,
                              height: 1.55,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    // 3-Way Arabic Script Selector (Uthmani / Tajweed / IndoPak)
                    ArabicScriptStyleSelector(
                      settings: liveSettings,
                      colors: colors,
                      isThai: isThai,
                      isDark: liveSettings.isDarkMode,
                      showPreview: false,
                    ),
                    const SizedBox(height: 18),

                    // 2-Way Thai Translation Font Selector (Noto Sans Thai / Sarabun)
                    ThaiReadingFontSelector(
                      settings: liveSettings,
                      colors: colors,
                      isThai: isThai,
                      showPreview: false,
                    ),
                    const SizedBox(height: 20),

                    // Arabic Font Size
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isThai ? 'ขนาดตัวอักษรภาษาอาหรับ' : 'Arabic Font Size',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                        ),
                        Text(
                          '${liveSettings.arabicFontSize.round()} px',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: liveSettings.arabicFontSize,
                      min: 18.0,
                      max: 44.0,
                      activeColor: colors.primary,
                      onChanged: (val) => liveSettings.setArabicFontSize(val),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [22.0, 28.0, 34.0, 40.0].map((sz) {
                        final isSel =
                            (liveSettings.arabicFontSize - sz).abs() < 2;
                        return InkWell(
                          onTap: () => liveSettings.setArabicFontSize(sz),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isSel ? colors.primary : colors.surfaceMuted,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${sz.round()}px',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isSel ? Colors.white : colors.textStrong,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),

                    // Translation Font Size
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isThai ? 'ขนาดตัวอักษรคำแปล' : 'Translation Font Size',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                        ),
                        Text(
                          '${liveSettings.translationFontSize.round()} px',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: liveSettings.translationFontSize,
                      min: 12.0,
                      max: 26.0,
                      activeColor: colors.primary,
                      onChanged: (val) =>
                          liveSettings.setTranslationFontSize(val),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [13.0, 15.0, 18.0, 22.0].map((sz) {
                        final isSel =
                            (liveSettings.translationFontSize - sz).abs() < 1.5;
                        return InkWell(
                          onTap: () => liveSettings.setTranslationFontSize(sz),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isSel ? colors.primary : colors.surfaceMuted,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${sz.round()}px',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isSel ? Colors.white : colors.textStrong,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ── Bottom Sheet: Appearance / Theme ───────────────────────────────────────
  void _showAppearanceSheet(
    BuildContext context,
    SettingsProvider settings,
    AppThemeColors colors,
    bool isThai,
  ) {
    final sheetColors = context.appColors;
    showModalBottomSheet(
      context: context,
      backgroundColor: sheetColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radius)),
      ),
      builder: (ctx) {
        final modalColors = ctx.appColors;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: modalColors.borderSoft,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  isThai ? 'เลือกธีมหน้าจอ' : 'Choose Appearance',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: modalColors.textStrong,
                  ),
                ),
                const SizedBox(height: 16),
                _buildRadioTile(
                  title: isThai ? 'ตามระบบ (อัตโนมัติ)' : 'Follow system',
                  subtitle: isThai
                      ? 'ปรับสว่าง/มืดตามการตั้งค่าเครื่อง'
                      : 'Match device appearance',
                  icon: Icons.brightness_auto_outlined,
                  iconColor: modalColors.primary,
                  isSelected:
                      settings.themeModePreference ==
                      AppThemeModePreference.system,
                  colors: modalColors,
                  onTap: () {
                    settings.setThemeModePreference(
                      AppThemeModePreference.system,
                    );
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 8),
                _buildRadioTile(
                  title: isThai ? 'โหมดสว่าง (Light)' : 'Light',
                  subtitle: isThai ? 'พื้นหลังกระดาษนวลตา' : 'Warm paper tone',
                  icon: Icons.light_mode_outlined,
                  iconColor: modalColors.mushafGold,
                  isSelected:
                      settings.themeModePreference ==
                      AppThemeModePreference.light,
                  colors: modalColors,
                  onTap: () {
                    settings.setThemeModePreference(
                      AppThemeModePreference.light,
                    );
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 8),
                _buildRadioTile(
                  title: isThai ? 'โหมดมืด (Dark)' : 'Dark',
                  subtitle: isThai
                      ? 'มืดสนิทเพื่อการอ่านกลางคืน'
                      : 'Comfortable for night reading',
                  icon: Icons.dark_mode_outlined,
                  iconColor: modalColors.textStrong,
                  isSelected:
                      settings.themeModePreference ==
                      AppThemeModePreference.dark,
                  colors: modalColors,
                  onTap: () {
                    settings.setThemeModePreference(
                      AppThemeModePreference.dark,
                    );
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Bottom Sheet: Display Mode ─────────────────────────────────────────────
  void _showDisplayModeSheet(
    BuildContext context,
    SettingsProvider settings,
    AppThemeColors colors,
    bool isThai,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: colors.borderSoft,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  isThai ? 'รูปแบบการแสดงผลหน้าอ่าน' : 'Reading Display Mode',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: colors.textStrong,
                  ),
                ),
                const SizedBox(height: 16),
                _buildRadioTile(
                  title: isThai ? 'อาหรับพร้อมคำแปล (มาตรฐาน)' : 'Arabic & Translation',
                  subtitle: isThai ? 'แสดงตัวบทอาหรับและคำแปลคู่กัน' : 'Display Arabic text with translations',
                  icon: Icons.menu_book_rounded,
                  iconColor: colors.primary,
                  isSelected: settings.readingDisplayMode == SettingsProvider.quranTranslationMode,
                  colors: colors,
                  onTap: () {
                    settings.setReadingDisplayMode(SettingsProvider.quranTranslationMode);
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 8),
                _buildRadioTile(
                  title: isThai ? 'เฉพาะภาษาอาหรับ (ท่องจำ)' : 'Arabic Only',
                  subtitle: isThai ? 'ซ่อนคำแปลเพื่อฝึกท่องจำ' : 'Hide translation for memorization',
                  icon: Icons.auto_stories_rounded,
                  iconColor: const Color(0xFF0284C7),
                  isSelected: settings.readingDisplayMode == SettingsProvider.quranOnlyMode,
                  colors: colors,
                  onTap: () {
                    settings.setReadingDisplayMode(SettingsProvider.quranOnlyMode);
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 8),
                _buildRadioTile(
                  title: isThai ? 'เฉพาะคำแปลภาษาไทย' : 'Translation Only',
                  subtitle: isThai ? 'อ่านความหมายอย่างต่อเนื่อง' : 'Read translation only',
                  icon: Icons.translate_rounded,
                  iconColor: const Color(0xFF8A6530),
                  isSelected: settings.readingDisplayMode == SettingsProvider.translationOnlyMode,
                  colors: colors,
                  onTap: () {
                    settings.setReadingDisplayMode(SettingsProvider.translationOnlyMode);
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRadioTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
    required bool isSelected,
    required AppThemeColors colors,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? colors.primary.withValues(alpha: 0.08) : colors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? colors.primary : colors.borderSoft,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      fontSize: 14,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: colors.textStrong,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      fontSize: 12,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Icon(Icons.check_circle_rounded, color: colors.primary, size: 20),
          ],
        ),
      ),
    );
  }

  // ── Bottom Sheet: App Language ─────────────────────────────────────────────
  void _showLanguageSheet(
    BuildContext context,
    SettingsProvider settings,
    AppThemeColors colors,
    bool isThai,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: colors.borderSoft,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  isThai ? 'ภาษาของแอปพลิเคชัน' : 'App Language',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: colors.textStrong,
                  ),
                ),
                const SizedBox(height: 16),
                _buildRadioTile(
                  title: 'ภาษาไทย (Thai)',
                  subtitle: 'แสดงเมนูและคำแนะนำเป็นภาษาไทย',
                  icon: Icons.language_rounded,
                  iconColor: const Color(0xFF2563EB),
                  isSelected: settings.languageCode == 'th',
                  colors: colors,
                  onTap: () {
                    settings.setLanguageCode('th');
                    Navigator.pop(ctx);
                  },
                ),
                const SizedBox(height: 8),
                _buildRadioTile(
                  title: 'English',
                  subtitle: 'Use English interface',
                  icon: Icons.language_rounded,
                  iconColor: const Color(0xFF2563EB),
                  isSelected: settings.languageCode == 'en',
                  colors: colors,
                  onTap: () {
                    settings.setLanguageCode('en');
                    Navigator.pop(ctx);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Bottom Sheet: Translations ─────────────────────────────────────────────
  void _showTranslationsSheet(
    BuildContext context,
    SettingsProvider settings,
    AppThemeColors colors,
    bool isThai,
  ) {
    final transManager = Provider.of<TranslationManagerProvider>(
      context,
      listen: false,
    );
    final allOptions = TranslationConstants.getAllOptions(
      downloadedTranslations: transManager.downloadedTranslations,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.7,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: colors.borderSoft,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            isThai
                                ? 'เลือกชุดคำแปลหลัก'
                                : 'Select Translation',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: colors.textStrong,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: ListView.separated(
                          itemCount: allOptions.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            color: colors.borderSoft,
                          ),
                          itemBuilder: (context, idx) {
                            final opt = allOptions[idx];
                            final isSelected =
                                settings.primaryTranslationId == opt.id;
                            final isDownloaded =
                                transManager.isDownloaded(opt.id);

                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              title: Text(
                                opt.languageTitle(settings.languageCode),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: isSelected
                                      ? colors.primary
                                      : colors.textStrong,
                                ),
                              ),
                              subtitle: Text(
                                opt.translatorLabel(settings.languageCode),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 12,
                                  color: colors.textMuted,
                                ),
                              ),
                              trailing: isSelected
                                  ? Icon(
                                      Icons.check_circle_rounded,
                                      color: colors.primary,
                                    )
                                  : (!isDownloaded
                                      ? Icon(
                                          Icons.download_for_offline_outlined,
                                          size: 20,
                                          color: colors.textMuted,
                                        )
                                      : null),
                              onTap: () async {
                                if (isDownloaded) {
                                  settings.updateTranslationSlot(
                                    'primary',
                                    opt.id,
                                  );
                                  transManager.loadTranslationIntoCache(opt.id);
                                  Navigator.pop(ctx);
                                } else {
                                  final downloaded =
                                      await TranslationDownloadDialog.show(
                                    context,
                                    option: opt,
                                    isPrimary: true,
                                  );
                                  if (downloaded) {
                                    setSheetState(() {});
                                    if (mounted) setState(() {});
                                  }
                                }
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ── Bottom Sheet: Reciter Audio ────────────────────────────────────────────
  void _showReciterSheet(
    BuildContext context,
    SettingsProvider settings,
    AppThemeColors colors,
    bool isThai,
  ) {
    ReciterPickerSheet.show(context);
  }

  // ── Bottom Sheet: Hifz & Bluetooth Devices ─────────────────────────────────
  void _showHifzDevicesSheet(
    BuildContext context,
    AppThemeColors colors,
    bool isThai,
  ) {
    HifzControlsSheet.show(context);
  }

  // ── Bottom Sheet: About ────────────────────────────────────────────────────
  void _showAboutSheet(
    BuildContext context,
    AppThemeColors colors,
    bool isThai,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: colors.borderSoft,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  'Thai Quran: อัลกุรอานแปลไทย',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: colors.textStrong,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Version $_appVersion (Build $_appBuildNumber) • quran-th.com',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isThai
                      ? 'แอปพลิเคชันอัลกุรอานแปลไทยเพื่อพี่น้องมุสลิมไทย มุ่งเน้นการอ่านที่สงบ สะอาด สบายตา ไม่มีโฆษณารบกวน พร้อมระบบเป้าหมายการอ่าน ตะดับบุร และความหมายคำต่อคำ'
                      : 'Thai Quran app designed for calm, ad-free reflection and memorization with word-by-word analysis and reading journeys.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13,
                    color: colors.textMuted,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.primary,
                    side: BorderSide(color: colors.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                    ),
                  ),
                  onPressed: () {
                    launchUrl(
                      Uri.parse('https://quran-th.com'),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                  child: Text(
                    isThai ? 'เยี่ยมชมเว็บไซต์ quran-th.com' : 'Visit quran-th.com',
                    style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Bottom Sheet: Auth Modal (Sign In / Register) ──────────────────────────
  void _showAuthBottomSheet(
    BuildContext context,
    bool isThai,
    AppThemeColors colors,
  ) {
    AuthBottomSheet.show(context);
  }

  // ── Dialog: Edit Display Name ──────────────────────────────────────────────
  void _showEditDisplayNameDialog(
    BuildContext context,
    SupabaseProvider supabaseProv,
    AppThemeColors colors,
    bool isThai,
  ) {
    final controller = TextEditingController(
      text: supabaseProv.displayName,
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          side: BorderSide(color: colors.borderSoft),
        ),
        title: Text(
          isThai ? 'แก้ไขชื่อที่แสดง' : 'Edit Display Name',
          style: GoogleFonts.notoSansThai(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            color: colors.textStrong,
          ),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: GoogleFonts.notoSansThai(color: colors.textStrong),
          decoration: InputDecoration(
            hintText: isThai ? 'ใส่ชื่อของคุณ' : 'Enter your name',
            filled: true,
            fillColor: colors.surfaceMuted,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              borderSide: BorderSide(color: colors.borderSoft),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              isThai ? 'ยกเลิก' : 'Cancel',
              style: GoogleFonts.notoSansThai(
                color: colors.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
            ),
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                await supabaseProv.updateDisplayName(newName);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) setState(() {});
              }
            },
            child: Text(
              isThai ? 'บันทึก' : 'Save',
              style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Reveal List Tile Component ───────────────────────────────────────────────
class _RevealListTile extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool isDestructive;

  const _RevealListTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context);
    final colors = settings.getAppColors();

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            // Pastel square icon badge
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Icon(
                  icon,
                  size: 20,
                  color: iconColor,
                ),
              ),
            ),
            const SizedBox(width: 12),

            // Title & Current value subtitle
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isDestructive
                          ? const Color(0xFFDC2626)
                          : colors.textStrong,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        color: isDestructive
                            ? const Color(0xFFEF4444)
                            : colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),

            // Trailing element
            if (trailing != null)
              trailing!
            else
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: isDestructive
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF9CA3AF),
              ),
          ],
        ),
      ),
    );
  }
}

