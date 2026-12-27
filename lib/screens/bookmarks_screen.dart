// lib/screens/bookmarks_screen.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';

import '../providers/local_reading_provider.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/notes_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/supabase_provider.dart';
import '../providers/translation_manager_provider.dart';
import '../services/footnote_service.dart';
import '../widgets/auth_bottom_sheet.dart';
import '../data/quran_repository.dart';
import '../data/quran_foundation_repository.dart';
import '../data/tadabbur_repository.dart';
import '../theme/app_theme.dart';
import '../theme/arabic_reading_typography.dart';
import 'mushaf_reader_screen.dart';
import '../models/mushaf_models.dart';
import '../models/tadabbur_note.dart';
import 'reading_screen.dart';
import 'tadabbur_community_screen.dart';
import '../shared/shared.dart';
import '../data/offline_surah_names.dart';
import '../data/medina_mushaf_pages.dart';
import '../widgets/arabic_verse_text.dart';
import '../widgets/verse_share_sheet.dart';

class _UnifiedItem {
  final DateTime timestamp;
  final String title;
  final String subtitle;
  final String mode; // 'meaning' or 'mushaf'
  final Widget widget;
  _UnifiedItem({
    required this.timestamp,
    required this.title,
    required this.subtitle,
    required this.mode,
    required this.widget,
  });
}

class BookmarksScreen extends StatefulWidget {
  final QuranRepository repository;
  final VoidCallback? onBackToHome;
  final int initialTab;
  const BookmarksScreen({
    super.key,
    required this.repository,
    this.onBackToHome,
    this.initialTab = 0,
  });

  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen> {
  final QuranFoundationRepository _foundationRepository =
      QuranFoundationRepository();
  late int _selectedMenuIndex;
  String _recentFilter = 'all'; // 'all', 'meaning', 'mushaf'
  String _bookmarkFilter = 'all'; // 'all', 'meaning', 'mushaf'
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedMenuIndex = widget.initialTab.clamp(0, 2);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openReading({
    required String surahId,
    String? verseId,
    int? verseIndex,
    bool saveToFreeReadOnly = false,
    bool recordRecentRead = true,
    // Preserve the original goal context even if activeProfile changes
    // during the session (e.g. switchToFreeReadIfOutside fires).
    String? fallbackProfileId,
  }) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReadingScreen(
          repository: widget.repository,
          initialSurah: surahId,
          initialVerseId: verseId,
          initialVerseIndex:
              verseIndex ?? ((int.tryParse(verseId ?? '1') ?? 1) - 1),
          saveToFreeReadOnly: saveToFreeReadOnly,
        ),
      ),
    );
    if (!mounted || result is! Map) return;
    final resultSurahId = result['surahId']?.toString();
    final resultVerseId = result['verseId']?.toString();
    if (resultSurahId != null && resultVerseId != null) {
      final localReading = context.read<LocalReadingProvider>();
      final resultProfileId = result['profileId']?.toString();

      // Resolve which profile to tag this recent read with.
      // Prefer the result's profileId, but if it resolves to a free-read
      // profile (or is missing) and we had an explicit goal, use the fallback.
      LocalReadingProfile? profile = resultProfileId != null
          ? localReading.profileById(resultProfileId)
          : null;

      if ((profile == null || isFreeReadProfile(profile)) &&
          fallbackProfileId != null &&
          !saveToFreeReadOnly) {
        final fallback = localReading.profileById(fallbackProfileId);
        if (fallback != null && !isFreeReadProfile(fallback)) {
          profile = fallback;
        }
      }

      if (profile != null && isShortcutProfile(profile)) {
        profile = null;
      }

      profile ??= saveToFreeReadOnly
          ? localReading.freeReadProfile
          : localReading.activeProfile;

      if (recordRecentRead) {
        await localReading.addRecentReading(
          verse: toVerseRef(resultSurahId, resultVerseId),
          profileId: profile?.id,
        );
      }
    }
  }

  void _openMushaf(
    String? profileId,
    int mushafId, {
    int? pageNumber,
    int? surahContext,
    String? highlightedVerseKey,
  }) async {
    final provider = context.read<MushafReadingProvider>();
    String targetProfileId = profileId ?? '';

    final isFreeReadId =
        targetProfileId.startsWith('free-read') ||
        targetProfileId.startsWith('mushaf-free');
    final existingProfile = targetProfileId.isEmpty
        ? null
        : provider.profileById(targetProfileId);
    if (targetProfileId.isEmpty ||
        isFreeReadId ||
        existingProfile == null ||
        existingProfile.isArchived) {
      // Continue in Free Read of the same mushaf type.
      final profile = await provider.openFreeRead(mushafId);
      targetProfileId = profile.id;
    } else {
      await provider.setActiveProfile(targetProfileId);
    }

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MushafReaderScreen(
          quranRepository: widget.repository,
          foundationRepository: _foundationRepository,
          profileId: targetProfileId,
          initialPage: pageNumber,
          initialHighlightVerseKey: highlightedVerseKey,
          initialSurahContext: surahContext,
        ),
      ),
    );
  }

  void _handleMushafRecentTap(
    MushafRecentReading reading,
    MushafReadingProvider provider,
  ) {
    final profile = reading.profileId != null
        ? provider.profileById(reading.profileId!)
        : null;
    // Archived goals are history only. Never reactivate them from a recent
    // reading; continue on the shared Free Read mushaf instead.
    if (profile != null && !profile.isArchived && !profile.isFreeRead) {
      final effMushaf = visibleMushafTypeIds.contains(profile.mushafId)
          ? provider.displayMushafId
          : provider.effectiveMushafIdForProfile(profile);
      final mapped = provider.displayPagesForProfile(
        profile,
        overrideDisplayMushafId: effMushaf,
      );
      _openMushaf(
        reading.profileId,
        effMushaf,
        pageNumber: mapped.lastViewedPage,
        surahContext: reading.surahId,
      );
      return;
    }
    final targetMushafId = provider.displayMushafId;
    final mappedPage = mapMushafPageBetweenEditions(
      reading.pageNumber,
      fromMushafId: reading.mushafId,
      toMushafId: targetMushafId,
    );
    _openMushaf(
      null,
      targetMushafId,
      pageNumber: mappedPage,
      surahContext: reading.surahId,
    );
  }

  void _handleVerseRecentTap(
    dynamic reading,
    LocalReadingProvider provider,
  ) async {
    final surahId =
        (reading is Map ? reading['surahId'] : reading.verse.surahId)
            ?.toString();
    final verseId = reading is Map
        ? reading['verseId']?.toString()
        : reading.verse.verseId;
    final profileId = reading is Map ? null : reading.profileId;
    final verseIndex = reading is Map ? reading['verseIndex'] : null;
    if (surahId == null || surahId.isEmpty) return;

    final profile = (profileId != null && profileId.isNotEmpty)
        ? provider.profileById(profileId)
        : null;
    final isInside = profile != null &&
        !isShortcutProfile(profile) &&
        (profile.target == null ||
            provider.isVerseInsideProfile(profile, surahId, verseId));
    final hasProfile = profile != null && !profile.isArchived && isInside;
    if (hasProfile) {
      await provider.setActiveProfile(profileId);
      if (!mounted) return;
      // Pass the original profileId as fallback so the goal is preserved
      // in the recent-read entry even if the session changes activeProfile.
      _openReading(
        surahId: surahId,
        verseId: verseId,
        verseIndex: verseIndex,
        fallbackProfileId: profileId,
      );
      return;
    }

    _openReading(
      surahId: surahId,
      verseId: verseId,
      verseIndex: verseIndex,
      saveToFreeReadOnly: true,
    );
  }

  String _getVerseSnippet(String surahId, String verseId, SettingsProvider settings) {
    try {
      final verses = widget.repository.getSurahVerses(surahId);
      final verse = verses.where((v) => v.id == verseId).firstOrNull;
      if (verse != null) {
        final text = resolveVerseTranslationText(
          context: context,
          verseKey: '$surahId:$verseId',
          verse: verse,
          settings: settings,
        );
        if (text.isNotEmpty) return text;
        if (verse.thaiV3.isNotEmpty) return verse.thaiV3;
        return verse.english;
      }
    } catch (_) {}
    return '';
  }

  Widget _buildSectionTitle(String title, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
      child: Text(
        title,
        style: GoogleFonts.notoSansThai(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: colorScheme.primary,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  String _formatTimestamp(DateTime dt, bool isThai) {
    final localDt = sanitizeSyncTimestamp(dt).normalized.toLocal();
    final now = DateTime.now();
    final diff = now.difference(localDt);
    if (diff.inMinutes < 1) {
      return isThai ? 'เมื่อสักครู่' : 'Just now';
    } else if (diff.inMinutes < 60) {
      return isThai ? '${diff.inMinutes} นาทีที่แล้ว' : '${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return isThai ? '${diff.inHours} ชม.ที่แล้ว' : '${diff.inHours}h ago';
    } else if (diff.inDays < 7) {
      return isThai ? '${diff.inDays} วันที่แล้ว' : '${diff.inDays}d ago';
    } else {
      return '${localDt.day}/${localDt.month}/${localDt.year}';
    }
  }

  Future<void> _shareVerse({
    required String surahId,
    required String verseId,
    required SettingsProvider settings,
    required bool isThai,
  }) async {
    TranslationManagerProvider? transManager;
    try {
      transManager = context.read<TranslationManagerProvider>();
    } catch (_) {}
    final verseKey = '$surahId:$verseId';
    final verseObj = widget.repository.getVerse(surahId, verseId);
    final translationText = resolveVerseTranslationText(
      context: context,
      verseKey: verseKey,
      verse: verseObj,
      settings: settings,
      transManager: transManager,
      repository: widget.repository,
    );
    final fnEntry = FootnoteService().getEntry(
      verseKey,
      settings.primaryTranslationId,
    );
    await VerseShareSheet.show(
      context,
      surahId: surahId,
      verseId: verseId,
      surahName: surahDisplayName(surahId, isThai: isThai),
      arabicText: verseObj?.arabic,
      translationText: translationText,
      translationId: settings.primaryTranslationId,
      translationLabel: resolveTranslationShareLabel(
        settings.primaryTranslationId,
        transManager: transManager,
      ),
      footnotes: fnEntry?.footnotes,
      annotatedTranslationText: fnEntry?.annotated,
      repository: widget.repository,
      isThai: isThai,
    );
  }

  Widget _buildVerseItem(
    ColorScheme colorScheme, {
    required String title,
    required String subtitle,
    String? arabicTitle,
    String? meaningSnippet,
    DateTime? timestamp,
    String? badgeText,
    required String readModeLabel,
    required bool isMushaf,
    required VoidCallback onTap,
    VoidCallback? onOpenMushaf,
    VoidCallback? onShare,
    Widget? trailing,
    bool isThai = true,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isMushaf
                            ? const Color(0xFFF6EFE3)
                            : const Color(0xFFEAF2EE),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isMushaf
                              ? const Color(0xFFD7C299)
                              : const Color(0xFFB7D4C7),
                          width: 0.5,
                        ),
                      ),
                      child: Text(
                        readModeLabel,
                        style: GoogleFonts.notoSansThai(
                          color: isMushaf
                              ? const Color(0xFF8A6530)
                              : const Color(0xFF0E5A4A),
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: GoogleFonts.notoSansThai(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (arabicTitle != null && arabicTitle.isNotEmpty)
                      Text(
                        sanitizeUthmanicText(arabicTitle),
                        textDirection: TextDirection.rtl,
                        locale: const Locale('ar'),
                        style: const TextStyle(
                          fontFamily: 'UthmanicHafs',
                          fontWeight: FontWeight.w400,
                          fontSize: 16,
                          color: Color(0xFF0E5A4A),
                        ),
                      ),
                  ],
                ),
                if (meaningSnippet != null && meaningSnippet.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    meaningSnippet,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.notoSansThai(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Text(
                          timestamp != null
                              ? '$subtitle • ${_formatTimestamp(timestamp, isThai)}'
                              : subtitle,
                          style: GoogleFonts.notoSansThai(
                            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                            fontSize: 11,
                          ),
                        ),
                        if (badgeText != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              badgeText,
                              style: GoogleFonts.notoSansThai(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onOpenMushaf != null) ...[
                          InkWell(
                            onTap: onOpenMushaf,
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF6EFE3),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: const Color(0xFFD7C299), width: 0.5),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.import_contacts_outlined, size: 10.5, color: Color(0xFF8A6530)),
                                  const SizedBox(width: 3),
                                  Text(
                                    isThai ? 'มุศหัฟ' : 'Mushaf',
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: const Color(0xFF8A6530),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        if (onShare != null) ...[
                          IconButton(
                            icon: Icon(
                              Icons.share_outlined,
                              size: 17,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            padding: const EdgeInsets.all(4),
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            tooltip: isThai ? 'แชร์อายะฮฺ' : 'Share Verse',
                            onPressed: onShare,
                          ),
                          const SizedBox(width: 2),
                        ],
                        if (trailing != null)
                          trailing
                        else
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCapsuleSelector(
    ColorScheme colorScheme,
    TextTheme textTheme,
    bool isThai, {
    required int recentCount,
    required int bookmarkCount,
    required int notesCount,
  }) {
    final tabs = [
      {
        'title': isThai ? 'อ่านล่าสุด' : 'Recent',
        'count': recentCount,
        'icon': Icons.history,
        'index': 0,
      },
      {
        'title': isThai ? 'บุ๊กมาร์ก' : 'Bookmarks',
        'count': bookmarkCount,
        'icon': Icons.bookmark_border_rounded,
        'index': 1,
      },
      {
        'title': isThai ? 'บันทึกส่วนตัว' : 'Notes',
        'count': notesCount,
        'icon': Icons.edit_note_rounded,
        'index': 2,
      },
    ];

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final tab = tabs[index];
          final tabIndex = tab['index'] as int;
          final isActive = _selectedMenuIndex == tabIndex;

          return Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _selectedMenuIndex = tabIndex),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isActive ? const Color(0xFF0E5A4A) : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      tab['icon'] as IconData,
                      size: 16,
                      color: isActive ? Colors.white : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '${tab['title']} (${tab['count']})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 11.5,
                          color: isActive ? Colors.white : colorScheme.onSurfaceVariant,
                          fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildFilterChips({
    required String activeFilter,
    required ValueChanged<String> onFilterChanged,
    required int totalCount,
    required int meaningCount,
    required int mushafCount,
    required bool isThai,
    required ColorScheme colorScheme,
  }) {
    final filters = [
      ('all', isThai ? 'ทั้งหมด' : 'All', totalCount),
      ('meaning', isThai ? 'ความหมาย' : 'Meaning', meaningCount),
      ('mushaf', isThai ? 'มุศหัฟ' : 'Mushaf', mushafCount),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: filters.map((f) {
          final isSelected = activeFilter == f.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () => onFilterChanged(f.$1),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isSelected ? const Color(0xFF0E5A4A) : colorScheme.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isSelected ? const Color(0xFF0E5A4A) : colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  '${f.$2} (${f.$3})',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11.5,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    color: isSelected ? Colors.white : colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildSearchBar({
    required bool isThai,
    required ColorScheme colorScheme,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        height: 42,
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: TextField(
          controller: _searchController,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: isThai ? 'ค้นหาในรายการ (ชื่อซูเราะฮฺ, เลขหน้า, ข้อความ)...' : 'Filter by name, page, or text...',
            hintStyle: GoogleFonts.notoSansThai(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 11),
            prefixIcon: Icon(
              Icons.search,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () {
                      _searchController.clear();
                      setState(() {});
                    },
                  )
                : null,
          ),
          style: GoogleFonts.notoSansThai(
            fontSize: 13,
            color: colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _buildGuestRetentionNotice({
    required bool isThai,
    required ColorScheme colorScheme,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7).withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFFD97706),
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isThai
                  ? 'ที่คั่นหน้าถูกเก็บในเครื่องนี้ (จะถูกล้างหากไม่ได้ใช้งานเกิน 30 วัน)'
                  : 'Bookmarks are stored on this device only (cleared after 30 days inactive).',
              style: GoogleFonts.notoSansThai(
                fontSize: 11.5,
                color: const Color(0xFF92400E),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => AuthBottomSheet.show(context),
            child: Text(
              isThai ? 'เข้าสู่ระบบ' : 'Sign In',
              style: GoogleFonts.notoSansThai(
                fontSize: 11.5,
                color: const Color(0xFFB45309),
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String description,
    required bool isThai,
    required ColorScheme colorScheme,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: const Color(0xFFEAF2EE),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFB7D4C7)),
              ),
              child: Icon(icon, color: const Color(0xFF0E5A4A), size: 28),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: GoogleFonts.notoSansThai(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              description,
              textAlign: TextAlign.center,
              style: GoogleFonts.notoSansThai(
                fontSize: 12.5,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => _openReading(
                    surahId: '1',
                    verseId: '1',
                    saveToFreeReadOnly: true,
                  ),
                  icon: const Icon(Icons.menu_book, size: 14),
                  label: Text(
                    isThai ? 'อ่านฉบับแปล (อัลฟาติหะฮฺ)' : 'Read Meaning (Al-Fatihah)',
                    style: GoogleFonts.notoSansThai(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0E5A4A),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    elevation: 0,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _openMushaf(
                    null,
                    context.read<MushafReadingProvider>().displayMushafId,
                    pageNumber: 1,
                  ),
                  icon: const Icon(Icons.import_contacts, size: 14),
                  label: Text(
                    isThai ? 'เปิดมุศหัฟ (หน้า 1)' : 'Open Mushaf (Page 1)',
                    style: GoogleFonts.notoSansThai(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF8A6530)),
                    foregroundColor: const Color(0xFF8A6530),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final localReading = Provider.of<LocalReadingProvider>(context);
    final mushafReading = Provider.of<MushafReadingProvider>(context);
    final notesProv = Provider.of<NotesProvider>(context);
    final settings = Provider.of<SettingsProvider>(context);
    final colors = settings.getAppColors();
    final canPop = Navigator.canPop(context);
    final hasBackAction = canPop || widget.onBackToHome != null;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = settings.languageCode == 'th';
    final query = _searchController.text.trim().toLowerCase();

    final meaningfulReadLabel = isThai ? 'ความหมาย' : 'Meaning';
    final mushafReadLabel = isThai ? 'มุศหัฟ' : 'Mushaf';

    // 1. Build Unified Recent Readings
    final rawRecent = <_UnifiedItem>[];

    if (localReading.recentReadings.isNotEmpty) {
      final seenRecentKeys = <String>{};
      final deduplicatedRecent = localReading.recentReadings.where((reading) {
        final key = '${reading.userId}-${reading.verse.surahId}-${reading.profileId}';
        return seenRecentKeys.add(key);
      }).toList();

      rawRecent.addAll(
        deduplicatedRecent.map((reading) {
          final profile = reading.profileId != null
              ? localReading.profileById(reading.profileId!)
              : null;
          final hasGoalProfile = profile != null && !isFreeReadProfile(profile);
          final isArchivedGoal = hasGoalProfile && profile.isArchived;
          final profileLabel = isArchivedGoal
              ? (isThai
                    ? '${profile.name} · เก็บถาวร'
                    : '${profile.name} · Archived')
              : hasGoalProfile
              ? profile.name
              : (isThai ? 'ฉบับแปล' : 'Meaning');
          final profileBadge = isArchivedGoal
              ? (isThai ? 'เก็บถาวร · อ่านอิสระ' : 'Archived · Free read')
              : hasGoalProfile
              ? profile.name
              : null;
          final sName = widget.repository.getSurahName(reading.verse.surahId).replaceFirst(RegExp(r'^\d+\.\s*'), '');
          final sNum = int.tryParse(reading.verse.surahId) ?? 1;
          final vNum = int.tryParse(reading.verse.verseId) ?? 1;
          final displayMushafId = mushafReading.displayMushafId;
          final pageNum = getMedinaMushafPageNumber(
            sNum,
            vNum,
            mushafId: displayMushafId,
          );
          final arName = offlineSurahNamesAr[reading.verse.surahId] ?? '';
          final snippet = _getVerseSnippet(reading.verse.surahId, reading.verse.verseId, settings);

          return _UnifiedItem(
            timestamp: reading.readAt,
            title: isThai
                ? 'ซูเราะฮฺ$sName (${reading.verse.surahId}:${reading.verse.verseId})'
                : 'Surah $sName (${reading.verse.surahId}:${reading.verse.verseId})',
            subtitle: profileLabel,
            mode: 'meaning',
            widget: _buildVerseItem(
              colorScheme,
              title: isThai
                  ? 'ซูเราะฮฺ$sName (${reading.verse.surahId}:${reading.verse.verseId})'
                  : 'Surah $sName (${reading.verse.surahId}:${reading.verse.verseId})',
              subtitle: profileLabel,
              arabicTitle: arName,
              meaningSnippet: snippet,
              timestamp: reading.readAt,
              badgeText: profileBadge,
              readModeLabel: meaningfulReadLabel,
              isMushaf: false,
              isThai: isThai,
              onTap: () => _handleVerseRecentTap(reading, localReading),
              onOpenMushaf: () => _openMushaf(
                null,
                displayMushafId,
                pageNumber: pageNum,
                highlightedVerseKey:
                    '${reading.verse.surahId}:${reading.verse.verseId}',
              ),
              onShare: () => _shareVerse(
                surahId: reading.verse.surahId,
                verseId: reading.verse.verseId,
                settings: settings,
                isThai: isThai,
              ),
            ),
          );
        }),
      );
    }

    if (mushafReading.recentReadings.isNotEmpty) {
      final sortedMushafRecents = [...mushafReading.recentReadings]
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      final seenMushafKeys = <String>{};
      final dedupedMushafRecents = sortedMushafRecents.where((reading) {
        final profile = reading.profileId != null
            ? mushafReading.profileById(reading.profileId!)
            : null;
        final isActiveGoal =
            profile != null && !profile.isFreeRead && !profile.isArchived;
        final key = isActiveGoal
            ? 'goal:${profile.id}'
            : (reading.recentKey?.trim().isNotEmpty == true
                  ? reading.recentKey!.trim()
                  : 'free:surah:${reading.surahId ?? getPrimarySurahOnMedinaPage(reading.pageNumber, mushafId: reading.mushafId)}');
        return seenMushafKeys.add(key);
      });
      rawRecent.addAll(
        dedupedMushafRecents.map((reading) {
          final maxPages = getPagesCountForMushaf(reading.mushafId);
          final isKnownMushaf =
              visibleMushafTypeIds.contains(reading.mushafId) &&
              reading.pageNumber >= 1 &&
              reading.pageNumber <= maxPages;
          final profile = reading.profileId != null
              ? mushafReading.profileById(reading.profileId!)
              : null;
          final hasGoalProfile = profile != null && !profile.isFreeRead;
          final isArchivedGoal = hasGoalProfile && profile.isArchived;
          final activeGoalMushafId = hasGoalProfile && !isArchivedGoal
              ? (visibleMushafTypeIds.contains(profile.mushafId)
                    ? mushafReading.displayMushafId
                    : mushafReading.effectiveMushafIdForProfile(profile))
              : mushafReading.displayMushafId;
          final displayPage = hasGoalProfile && !isArchivedGoal
              ? mushafReading
                    .displayPagesForProfile(
                      profile,
                      overrideDisplayMushafId: activeGoalMushafId,
                    )
                    .lastViewedPage
              : mapMushafPageBetweenEditions(
                  reading.pageNumber,
                  fromMushafId: reading.mushafId,
                  toMushafId: activeGoalMushafId,
                );
          final resolvedSurahId =
              reading.surahId ??
              (isKnownMushaf
                  ? getPrimarySurahOnMedinaPage(
                      displayPage,
                      mushafId: activeGoalMushafId,
                    )
                  : 1);
          final sId = resolvedSurahId.toString();
          final surahName = reading.surahId != null
              ? surahDisplayName(sId, isThai: isThai)
              : getSurahNameForPage(
                  displayPage,
                  widget.repository,
                  isThai: isThai,
                  mushafId: activeGoalMushafId,
                );
          final arName = offlineSurahNamesAr[sId] ?? '';
          final profileBadge = isArchivedGoal
              ? (isThai
                    ? '${profile.name} · เก็บถาวร · อ่านอิสระ'
                    : '${profile.name} · Archived · Free read')
              : hasGoalProfile
              ? profile.name
              : null;

          return _UnifiedItem(
            timestamp: reading.updatedAt,
            title: '${isThai ? 'หน้ามุศหัฟ' : 'Mushaf Page'} $displayPage',
            subtitle: surahName,
            mode: 'mushaf',
            widget: _buildVerseItem(
              colorScheme,
              title: '${isThai ? 'หน้ามุศหัฟ' : 'Mushaf Page'} $displayPage',
              subtitle: surahName,
              arabicTitle: arName,
              timestamp: reading.updatedAt,
              badgeText: profileBadge,
              readModeLabel: mushafReadLabel,
              isMushaf: true,
              isThai: isThai,
              onTap: () => _handleMushafRecentTap(reading, mushafReading),
            ),
          );
        }),
      );
    }

    rawRecent.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    final meaningRecentCount = rawRecent.where((e) => e.mode == 'meaning').length;
    final mushafRecentCount = rawRecent.where((e) => e.mode == 'mushaf').length;
    final totalRecentCount = rawRecent.length;

    final filteredRecent = rawRecent.where((item) {
      if (_recentFilter == 'meaning' && item.mode != 'meaning') return false;
      if (_recentFilter == 'mushaf' && item.mode != 'mushaf') return false;
      if (query.isNotEmpty) {
        return item.title.toLowerCase().contains(query) ||
            item.subtitle.toLowerCase().contains(query);
      }
      return true;
    }).toList();

    // 2. Build Unified Bookmarks
    final rawBookmarks = <_UnifiedItem>[];

    if (localReading.bookmarks.isNotEmpty) {
      rawBookmarks.addAll(
        localReading.bookmarks.map((bookmark) {
          final rawSurahId = int.parse(bookmark.verse.surahId).toString();
          final rawVerseId = bookmark.verse.verseId;
          final sName = widget.repository.getSurahName(rawSurahId).replaceFirst(RegExp(r'^\d+\.\s*'), '');
          final sNum = int.tryParse(rawSurahId) ?? 1;
          final vNum = int.tryParse(rawVerseId) ?? 1;
          final displayMushafId = mushafReading.displayMushafId;
          final pageNum = getMedinaMushafPageNumber(
            sNum,
            vNum,
            mushafId: displayMushafId,
          );
          final arName = offlineSurahNamesAr[rawSurahId] ?? '';
          final snippet = _getVerseSnippet(rawSurahId, rawVerseId, settings);

          return _UnifiedItem(
            timestamp: bookmark.createdAt,
            title: isThai
                ? 'ซูเราะฮฺ$sName ($rawSurahId:$rawVerseId)'
                : 'Surah $sName ($rawSurahId:$rawVerseId)',
            subtitle: isThai ? 'อายะฮฺที่บันทึกไว้' : 'Saved Ayah',
            mode: 'meaning',
            widget: _buildVerseItem(
              colorScheme,
              title: isThai
                  ? 'ซูเราะฮฺ$sName ($rawSurahId:$rawVerseId)'
                  : 'Surah $sName ($rawSurahId:$rawVerseId)',
              subtitle: isThai ? 'อายะฮฺที่บันทึกไว้' : 'Saved Ayah',
              arabicTitle: arName,
              meaningSnippet: snippet,
              timestamp: bookmark.createdAt,
              readModeLabel: meaningfulReadLabel,
              isMushaf: false,
              isThai: isThai,
              onTap: () {
                _openReading(
                  surahId: rawSurahId,
                  verseId: rawVerseId,
                  saveToFreeReadOnly: true,
                );
              },
              onOpenMushaf: () => _openMushaf(
                null,
                displayMushafId,
                pageNumber: pageNum,
                highlightedVerseKey: '$rawSurahId:$rawVerseId',
              ),
              onShare: () => _shareVerse(
                surahId: rawSurahId,
                verseId: rawVerseId,
                settings: settings,
                isThai: isThai,
              ),
              trailing: IconButton(
                icon: Icon(
                  Icons.delete_outline,
                  color: colorScheme.error,
                  size: 20,
                ),
                tooltip: isThai ? 'ลบที่คั่นหน้า' : 'Remove Bookmark',
                onPressed: () => localReading.removeBookmark(bookmark.id),
              ),
            ),
          );
        }),
      );
    }

    if (mushafReading.pageBookmarks.isNotEmpty) {
      final displayMushafId = mushafReading.displayMushafId;
      final displayMaxPages = getPagesCountForMushaf(displayMushafId);
      rawBookmarks.addAll(
        mushafReading.pageBookmarks.map((bookmark) {
          var displayPage = bookmark.pageNumber;
          if (visibleMushafTypeIds.contains(bookmark.mushafId) &&
              bookmark.mushafId != displayMushafId) {
            final pageData = getMedinaMushafPageData(
              bookmark.pageNumber,
              mushafId: bookmark.mushafId,
            );
            if (pageData.isNotEmpty) {
              final firstSurah = pageData.first['surah'] ?? 1;
              final firstVerse = pageData.first['start'] ?? 1;
              displayPage = getMedinaMushafPageNumber(
                firstSurah,
                firstVerse,
                mushafId: displayMushafId,
              );
            }
          }
          displayPage = displayPage.clamp(1, displayMaxPages);
          final surahName = getSurahNameForPage(
            displayPage,
            widget.repository,
            isThai: isThai,
            mushafId: displayMushafId,
          );
          final sId = getPrimarySurahOnMedinaPage(
            displayPage,
            mushafId: displayMushafId,
          ).toString();
          final arName = offlineSurahNamesAr[sId] ?? '';

          return _UnifiedItem(
            timestamp: bookmark.createdAt,
            title: '${isThai ? 'หน้ามุศหัฟ' : 'Mushaf Page'} $displayPage',
            subtitle: surahName,
            mode: 'mushaf',
            widget: _buildVerseItem(
              colorScheme,
              title: '${isThai ? 'หน้ามุศหัฟ' : 'Mushaf Page'} $displayPage',
              subtitle: surahName,
              arabicTitle: arName,
              timestamp: bookmark.createdAt,
              readModeLabel: mushafReadLabel,
              isMushaf: true,
              isThai: isThai,
              onTap: () => _openMushaf(
                null,
                displayMushafId,
                pageNumber: displayPage,
              ),
              trailing: IconButton(
                icon: Icon(
                  Icons.delete_outline,
                  color: colorScheme.error,
                  size: 20,
                ),
                tooltip: isThai ? 'ลบที่คั่นหน้า' : 'Remove Bookmark',
                onPressed: () => mushafReading.togglePageBookmark(
                  bookmark.mushafId,
                  bookmark.pageNumber,
                ),
              ),
            ),
          );
        }),
      );
    }

    if (mushafReading.verseBookmarks.isNotEmpty) {
      final displayMushafId = mushafReading.displayMushafId;
      final displayMaxPages = getPagesCountForMushaf(displayMushafId);
      rawBookmarks.addAll(
        mushafReading.verseBookmarks.map((bookmark) {
          final parts = bookmark.verseKey.split(':');
          final surahId = parts.isNotEmpty ? parts[0] : '';
          final verseId = parts.length > 1 ? parts[1] : '';
          final sNum = int.tryParse(surahId) ?? 0;
          final vNum = int.tryParse(verseId) ?? 0;
          final displayPage = (sNum >= 1 && sNum <= 114 && vNum >= 1)
              ? getMedinaMushafPageNumber(
                  sNum,
                  vNum,
                  mushafId: displayMushafId,
                )
              : bookmark.pageNumber.clamp(1, displayMaxPages);
          final formattedSurahName = widget.repository.getSurahName(surahId);
          final sName = formattedSurahName.replaceFirst(RegExp(r'^\d+\.\s*'), '');
          final arName = offlineSurahNamesAr[surahId] ?? '';
          final snippet = _getVerseSnippet(surahId, verseId, settings);

          return _UnifiedItem(
            timestamp: bookmark.createdAt,
            title: isThai
                ? 'ซูเราะฮฺ$sName ($surahId:$verseId)'
                : 'Surah $sName ($surahId:$verseId)',
            subtitle: '${isThai ? 'หน้ามุศหัฟ' : 'Mushaf Page'} $displayPage',
            mode: 'mushaf',
            widget: _buildVerseItem(
              colorScheme,
              title: isThai
                  ? 'ซูเราะฮฺ$sName ($surahId:$verseId)'
                  : 'Surah $sName ($surahId:$verseId)',
              subtitle: '${isThai ? 'หน้ามุศหัฟ' : 'Mushaf Page'} $displayPage',
              arabicTitle: arName,
              meaningSnippet: snippet,
              timestamp: bookmark.createdAt,
              readModeLabel: mushafReadLabel,
              isMushaf: true,
              isThai: isThai,
              onTap: () => _openMushaf(
                null,
                displayMushafId,
                pageNumber: displayPage,
                highlightedVerseKey: bookmark.verseKey,
              ),
              onShare: () => _shareVerse(
                surahId: surahId,
                verseId: verseId,
                settings: settings,
                isThai: isThai,
              ),
              trailing: IconButton(
                icon: Icon(
                  Icons.delete_outline,
                  color: colorScheme.error,
                  size: 20,
                ),
                tooltip: isThai ? 'ลบที่คั่นหน้า' : 'Remove Bookmark',
                onPressed: () => mushafReading.toggleVerseBookmark(
                  mushafId: bookmark.mushafId,
                  pageNumber: bookmark.pageNumber,
                  verseKey: bookmark.verseKey,
                ),
              ),
            ),
          );
        }),
      );
    }

    rawBookmarks.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    final meaningBookmarkCount = rawBookmarks.where((e) => e.mode == 'meaning').length;
    final mushafBookmarkCount = rawBookmarks.where((e) => e.mode == 'mushaf').length;
    final totalBookmarkCount = rawBookmarks.length;

    final filteredBookmarks = rawBookmarks.where((item) {
      if (_bookmarkFilter == 'meaning' && item.mode != 'meaning') return false;
      if (_bookmarkFilter == 'mushaf' && item.mode != 'mushaf') return false;
      if (query.isNotEmpty) {
        return item.title.toLowerCase().contains(query) ||
            item.subtitle.toLowerCase().contains(query);
      }
      return true;
    }).toList();

    // 3. Notes Entries
    final noteEntries = notesProv.personalNotes.entries.toList()
      ..sort((a, b) {
        final aParts = a.key.split(':');
        final bParts = b.key.split(':');
        final aSurah = int.tryParse(aParts[0]) ?? 0;
        final bSurah = int.tryParse(bParts[0]) ?? 0;
        if (aSurah != bSurah) return aSurah.compareTo(bSurah);
        final aVerse = int.tryParse(aParts[1]) ?? 0;
        final bVerse = int.tryParse(bParts[1]) ?? 0;
        return aVerse.compareTo(bVerse);
      });

    final filteredNoteEntries = noteEntries.where((entry) {
      if (query.isEmpty) return true;
      final keyParts = entry.key.split(':');
      final sName = widget.repository.getSurahName(keyParts[0]);
      return entry.key.contains(query) ||
          sName.toLowerCase().contains(query) ||
          entry.value.noteText.toLowerCase().contains(query);
    }).toList();

    final totalNotesAndFavsCount = noteEntries.length;

    // Helper functions for Note Cards & Community banner
    Widget buildCommunityLinkCard() {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFEAF2EE),
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(color: const Color(0xFFB7D4C7)),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radius),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      TadabburCommunityScreen(repository: widget.repository),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFB7D4C7), width: 0.5),
                    ),
                    child: const Icon(
                      Icons.forum_rounded,
                      color: Color(0xFF0E5A4A),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isThai
                              ? 'แบ่งปันตะดับบุรในชุมชน'
                              : 'Share Tadabbur in Community',
                          style: GoogleFonts.notoSansThai(
                            color: const Color(0xFF0E5A4A),
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isThai
                              ? 'อ่านบันทึกและแบ่งปันความคิดร่วมกับพี่น้องในชุมชน'
                              : 'Read and share reflections with the community',
                          style: GoogleFonts.notoSansThai(
                            color: const Color(0xFF0E5A4A).withValues(alpha: 0.8),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF0E5A4A),
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    void showEditNoteDialog(
      BuildContext context,
      TadabburNote note,
      NotesProvider notesProv,
      ColorScheme colorScheme,
      bool isThai,
    ) {
      final textController = TextEditingController(text: note.noteText);
      bool isPublic = note.isPublic;
      const bool isAnonymous = true;

      showDialog(
        context: context,
        builder: (ctx) {
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              return AlertDialog(
                backgroundColor: colorScheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: colorScheme.outlineVariant),
                ),
                title: Row(
                  children: [
                    Icon(Icons.edit_note_rounded, color: colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      isThai ? 'แก้ไขบันทึกส่วนตัว' : 'Edit Note',
                      style: GoogleFonts.notoSansThai(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: textController,
                        maxLines: 4,
                        autofocus: true,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 14,
                          color: colorScheme.onSurface,
                        ),
                        decoration: InputDecoration(
                          hintText: isThai
                              ? 'ข้อความบันทึกส่วนตัว...'
                              : 'Write your personal note...',
                          hintStyle: GoogleFonts.notoSansThai(
                            color: colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.6,
                            ),
                          ),
                          filled: true,
                          fillColor: colorScheme.surfaceContainerLow,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(
                              color: colorScheme.outlineVariant,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(
                              color: colorScheme.primary,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: colorScheme.outlineVariant.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            isThai
                                ? 'สาธารณะ (แชร์ในชุมชน)'
                                : 'Public (Share to Community)',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          subtitle: Text(
                            isThai
                                ? 'ให้ผู้อื่นอ่านบทเรียนตะดับบุรของคุณ'
                                : 'Allow others to read your reflection',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          value: isPublic,
                          onChanged: (val) {
                            setDialogState(() {
                              isPublic = val;
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(
                      isThai ? 'ยกเลิก' : 'Cancel',
                      style: GoogleFonts.notoSansThai(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () async {
                      final newText = textController.text.trim();
                      if (newText.isEmpty) {
                        await notesProv.deleteNote(note.surahId, note.verseId);
                        if (ctx.mounted) Navigator.pop(ctx);
                        return;
                      }

                      final textChanged = newText != note.noteText.trim();
                      if (isPublic && (!note.isPublic || textChanged)) {
                        final confirm = await showDialog<bool>(
                          context: ctx,
                          builder: (confirmCtx) => AlertDialog(
                            backgroundColor: colorScheme.surface,
                            title: Row(
                              children: [
                                Icon(
                                  Icons.rate_review_outlined,
                                  color: colorScheme.primary,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'ส่งให้แอดมินตรวจสอบ',
                                    style: GoogleFonts.notoSansThai(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            content: Text(
                              'เพื่อรักษาความถูกต้องและคุณภาพของเนื้อหา บันทึกนี้จะถูกส่งให้แอดมินตรวจสอบก่อนแสดงในชุมชนสาธารณะ เมื่อได้รับอนุมัติ บันทึกจะแสดงสู่สาธารณะโดยอัตโนมัติ',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 13,
                                height: 1.5,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.pop(confirmCtx, false),
                                child: Text(
                                  'ยกเลิก',
                                  style: GoogleFonts.notoSansThai(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              ElevatedButton(
                                onPressed: () =>
                                    Navigator.pop(confirmCtx, true),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: colorScheme.primary,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                child: Text(
                                  'ส่งตรวจสอบ',
                                  style: GoogleFonts.notoSansThai(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );

                        if (confirm != true) return;

                        try {
                          await notesProv.saveNote(
                            surahId: note.surahId,
                            verseId: note.verseId,
                            noteText: newText,
                            isPublic: false,
                            isAnonymous: isAnonymous,
                          );
                          final savedNote =
                              notesProv.getNoteObjectForVerse(
                                note.surahId,
                                note.verseId,
                              ) ??
                              note;
                          await TadabburRepository().submitForPublicReview(
                            savedNote,
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'ส่งบันทึกให้แอดมินตรวจสอบเรียบร้อยแล้ว',
                                ),
                                backgroundColor: Color(0xFF0E5A4A),
                              ),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('เกิดข้อผิดพลาด: $e'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                        return;
                      }

                      await notesProv.saveNote(
                        surahId: note.surahId,
                        verseId: note.verseId,
                        noteText: newText,
                        isPublic: isPublic,
                        isAnonymous: isAnonymous,
                      );
                      if (note.isPublic && !isPublic) {
                        await TadabburRepository().cancelReviewRequest(note.id);
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(
                      isThai ? 'บันทึก' : 'Save',
                      style: GoogleFonts.notoSansThai(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
    }

    Widget buildNoteCard({
      required String surahName,
      required TadabburNote note,
      required VoidCallback onTap,
      required VoidCallback onEdit,
      required VoidCallback onDelete,
    }) {
      return _BookmarkNoteCard(
        repository: widget.repository,
        surahName: surahName,
        note: note,
        isThai: isThai,
        colors: colors,
        onTap: onTap,
        onEdit: onEdit,
        onDelete: onDelete,
      );
    }

    return Scaffold(
      backgroundColor: colors.background,
      appBar: hasBackAction
          ? AppBar(
              elevation: 0,
              scrolledUnderElevation: 0,
              backgroundColor: colors.background,
              leading: IconButton(
                icon: Icon(Icons.arrow_back, color: colors.primary),
                onPressed: () {
                  if (canPop) {
                    Navigator.pop(context);
                  } else if (widget.onBackToHome != null) {
                    widget.onBackToHome!();
                  }
                },
              ),
              title: Text(
                isThai ? 'ที่คั่นหน้า & บันทึก' : 'Bookmarks & Notes',
                style: GoogleFonts.notoSansThai(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          _buildCapsuleSelector(
            colorScheme,
            textTheme,
            isThai,
            recentCount: totalRecentCount,
            bookmarkCount: totalBookmarkCount,
            notesCount: totalNotesAndFavsCount,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 4, bottom: 32),
              children: [
                if (_selectedMenuIndex == 0) ...[
                  _buildSearchBar(isThai: isThai, colorScheme: colorScheme),
                  _buildFilterChips(
                    activeFilter: _recentFilter,
                    onFilterChanged: (f) => setState(() => _recentFilter = f),
                    totalCount: totalRecentCount,
                    meaningCount: meaningRecentCount,
                    mushafCount: mushafRecentCount,
                    isThai: isThai,
                    colorScheme: colorScheme,
                  ),
                  const SizedBox(height: 6),
                  if (filteredRecent.isEmpty)
                    _buildEmptyState(
                      icon: Icons.history,
                      title: isThai ? 'ไม่มีประวัติการอ่าน' : 'No Reading History',
                      description: isThai
                          ? 'เมื่อคุณเริ่มอ่านอัลกุรอาน หน้าและอายะฮฺที่อ่านล่าสุดจะแสดงที่นี่'
                          : 'Pages and ayahs you read will be recorded here.',
                      isThai: isThai,
                      colorScheme: colorScheme,
                    )
                  else
                    ...filteredRecent.map((e) => e.widget),
                ] else if (_selectedMenuIndex == 1) ...[
                  if (!context.watch<SupabaseProvider>().isLoggedIn)
                    _buildGuestRetentionNotice(
                      isThai: isThai,
                      colorScheme: colorScheme,
                    ),
                  _buildSearchBar(isThai: isThai, colorScheme: colorScheme),
                  _buildFilterChips(
                    activeFilter: _bookmarkFilter,
                    onFilterChanged: (f) => setState(() => _bookmarkFilter = f),
                    totalCount: totalBookmarkCount,
                    meaningCount: meaningBookmarkCount,
                    mushafCount: mushafBookmarkCount,
                    isThai: isThai,
                    colorScheme: colorScheme,
                  ),
                  const SizedBox(height: 6),
                  if (filteredBookmarks.isEmpty)
                    _buildEmptyState(
                      icon: Icons.bookmark_border_rounded,
                      title: isThai ? 'ไม่มีที่คั่นหน้า' : 'No Bookmarks Saved',
                      description: isThai
                          ? 'แตะไอคอนที่คั่นหน้าขณะอ่าน เพื่อบันทึกอายะฮฺหรือหน้าที่ต้องการกลับมาอ่านซ้ำ'
                          : 'Tap the bookmark icon while reading to save verses or pages.',
                      isThai: isThai,
                      colorScheme: colorScheme,
                    )
                  else
                    ...filteredBookmarks.map((e) => e.widget),
                ] else if (_selectedMenuIndex == 2) ...[
                  buildCommunityLinkCard(),
                  _buildSectionTitle(
                    isThai ? 'บันทึกส่วนตัวของฉัน (${noteEntries.length})' : 'My Personal Notes (${noteEntries.length})',
                    colorScheme,
                  ),
                  if (noteEntries.length > 3)
                    _buildSearchBar(isThai: isThai, colorScheme: colorScheme),
                  if (filteredNoteEntries.isEmpty)
                    _buildEmptyState(
                      icon: Icons.edit_note_rounded,
                      title: isThai ? 'ยังไม่มีบันทึกส่วนตัว' : 'No Personal Notes Yet',
                      description: isThai
                          ? 'คุณสามารถเพิ่มบันทึกตะดับบุรในอายะฮฺต่าง ๆ ขณะอ่านอัลกุรอานเพื่อทบทวนบทเรียนชีวิต'
                          : 'You can reflect and save personal notes on any verse while reading.',
                      isThai: isThai,
                      colorScheme: colorScheme,
                    )
                  else
                    ...filteredNoteEntries.map((entry) {
                      final note = entry.value;
                      final keyParts = entry.key.split(':');
                      final surahId = keyParts[0];
                      final verseId = keyParts[1];
                      final surahName = widget.repository.getSurahName(surahId);

                      return buildNoteCard(
                        surahName: surahName,
                        note: note,
                        onTap: () {
                          _openReading(
                            surahId: surahId,
                            verseId: verseId,
                            saveToFreeReadOnly: true,
                            recordRecentRead: false,
                          );
                        },
                        onEdit: () {
                          showEditNoteDialog(
                            context,
                            note,
                            notesProv,
                            colorScheme,
                            isThai,
                          );
                        },
                        onDelete: () {
                          showDialog(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              backgroundColor: colorScheme.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: colorScheme.outlineVariant,
                                ),
                              ),
                              title: Text(
                                isThai ? 'ลบบันทึก?' : 'Delete Note?',
                                style: GoogleFonts.notoSansThai(
                                  fontWeight: FontWeight.bold,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                              content: Text(
                                isThai
                                    ? 'คุณแน่ใจหรือไม่ว่าต้องการลบบันทึกส่วนตัวนี้?'
                                    : 'Are you sure you want to delete this personal note?',
                                style: GoogleFonts.notoSansThai(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: Text(isThai ? 'ยกเลิก' : 'Cancel'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: colorScheme.error,
                                    foregroundColor: colorScheme.onError,
                                  ),
                                  onPressed: () {
                                    notesProv.deleteNote(surahId, verseId);
                                    Navigator.pop(ctx);
                                  },
                                  child: Text(isThai ? 'ลบ' : 'Delete'),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    }),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BookmarkNoteCard extends StatefulWidget {
  final QuranRepository repository;
  final String surahName;
  final TadabburNote note;
  final bool isThai;
  final AppThemeColors colors;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _BookmarkNoteCard({
    required this.repository,
    required this.surahName,
    required this.note,
    required this.isThai,
    required this.colors,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_BookmarkNoteCard> createState() => _BookmarkNoteCardState();
}

class _BookmarkNoteCardState extends State<_BookmarkNoteCard> {
  late Future<String> _arabicFuture;

  @override
  void initState() {
    super.initState();
    _arabicFuture = widget.repository.fetchArabicVerse(
      widget.note.surahId,
      widget.note.verseId,
    );
  }

  @override
  void didUpdateWidget(covariant _BookmarkNoteCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.note.surahId != widget.note.surahId ||
        oldWidget.note.verseId != widget.note.verseId) {
      _arabicFuture = widget.repository.fetchArabicVerse(
        widget.note.surahId,
        widget.note.verseId,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final note = widget.note;
    final surahId = note.surahId;
    final verseId = note.verseId;
    final cleanSurahName = widget.surahName.replaceFirst(
      RegExp(r'^\d+\.\s*'),
      '',
    );
    final arName = offlineSurahNamesAr[surahId] ?? '';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primaryLight,
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusSm,
                            ),
                            border: Border.all(
                              color: colors.primaryLightBorder,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.edit_note_rounded,
                                size: 14,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  '$cleanSurahName $surahId:$verseId',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.notoSansThai(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                    color: colors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: note.isPublic
                                ? colors.mushafGoldSoft
                                : colors.surfaceMuted,
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusSm,
                            ),
                            border: Border.all(
                              color: note.isPublic
                                  ? colors.mushafGoldBorder
                                  : colors.borderSoft,
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                note.isPublic
                                    ? Icons.public
                                    : Icons.lock_outline_rounded,
                                size: 11,
                                color: note.isPublic
                                    ? colors.mushafGold
                                    : colors.textMuted,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                note.isPublic
                                    ? (widget.isThai ? 'สาธารณะ' : 'Public')
                                    : (widget.isThai ? 'ส่วนตัว' : 'Private'),
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: note.isPublic
                                      ? colors.mushafGold
                                      : colors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (arName.isNotEmpty)
                          Text(
                            sanitizeUthmanicText(arName),
                            textDirection: TextDirection.rtl,
                            locale: const Locale('ar'),
                            style: TextStyle(
                              fontFamily: 'UthmanicHafs',
                              fontWeight: FontWeight.w400,
                              fontSize: 14,
                              color: colors.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(
                      Icons.share_outlined,
                      color: colors.textMuted,
                      size: 18,
                    ),
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    tooltip: widget.isThai ? 'แชร์' : 'Share',
                    onPressed: () {
                      final verseObj = widget.repository.getVerse(
                        surahId,
                        verseId,
                      );
                      final translationText = resolveVerseTranslationText(
                        context: context,
                        verseKey: '$surahId:$verseId',
                        verse: verseObj,
                        repository: widget.repository,
                      );
                      VerseShareSheet.show(
                        context,
                        surahId: surahId,
                        verseId: verseId,
                        surahName: surahDisplayName(
                          surahId,
                          isThai: widget.isThai,
                        ),
                        translationText: translationText,
                        reflectionText: note.noteText.trim().isNotEmpty
                            ? note.noteText
                            : null,
                        reflectionAuthor: resolveShareReflectionAuthor(
                          isThai: widget.isThai,
                        ),
                        shareUrlOverride: buildTadabburShareUrl(
                          surahId: surahId,
                          verseId: verseId,
                          isPublic: note.isPublic,
                          noteId: note.id,
                        ),
                        repository: widget.repository,
                        isThai: widget.isThai,
                      );
                    },
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.edit_outlined,
                      color: colors.primary,
                      size: 18,
                    ),
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    tooltip: widget.isThai ? 'แก้ไข' : 'Edit',
                    onPressed: widget.onEdit,
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: colors.danger,
                      size: 18,
                    ),
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    tooltip: widget.isThai ? 'ลบ' : 'Delete',
                    onPressed: widget.onDelete,
                  ),
                ],
              ),
              FutureBuilder<String>(
                future: _arabicFuture,
                builder: (context, snapshot) {
                  final arabic = snapshot.data;
                  if (arabic == null || arabic.trim().isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(color: colors.borderSoft),
                      ),
                      child: ArabicVerseText(
                        scriptMode: resolveMeaningArabicScript(
                          context.watch<SettingsProvider>(),
                        ),
                        surahId: int.tryParse(note.surahId) ?? 1,
                        verseId: int.tryParse(verseId) ?? 1,
                        uthmaniText: arabic,
                        fontSize: 17,
                        color: colors.textStrong,
                      ),
                    ),
                  );
                },
              ),
              if (note.noteText.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(color: colors.borderSoft),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(width: 3, color: colors.primary),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                note.noteText,
                                style: GoogleFonts.notoSansThai(
                                  fontSize: 13.5,
                                  color: colors.foreground,
                                  height: 1.55,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    widget.isThai ? 'เปิดอ่านอายะฮฺ' : 'Open Ayah',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 11,
                      color: colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 12,
                    color: colors.primary,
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
