// lib/screens/browse_screen.dart
//
// Modern Material 3 Quran Index / Browse screen.
// Allows browsing by Surah (1-114), Juz (1-30), Topics, and Page (1-604),
// with instant search, translation lookups, voice search, and seamless
// access to Verse-by-Verse (Meaning), Mushaf reading, and Hifz memorization.

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:qcf_quran/qcf_quran.dart' as qcf;

import '../data/medina_mushaf_pages.dart';
import '../data/offline_surah_names.dart';
import '../data/quran_foundation_repository.dart';
import '../data/quran_repository.dart';
import '../providers/local_reading_provider.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';
import '../shared/shared.dart';
import '../widgets/voice_search_sheet.dart';
import '../services/offline_quran_database_service.dart';
import '../services/tafsir_book_audio_service.dart';
import 'hifz_wizard_setup_screen.dart';
import 'ibn_kathir_reader_screen.dart';
import 'topic_verses_screen.dart';
import 'mushaf_reader_screen.dart';
import 'topics_screen.dart';

class BrowseScreen extends StatefulWidget {
  final QuranRepository repository;
  final QuranFoundationRepository? foundationRepository;
  final AppThemeColors colors;
  final void Function(String surahId, String verseId) onOpen;
  final void Function(String surahId, String verseId)? onOpenMeaning;
  final ValueChanged<int> onOpenPage;
  final void Function(int page, {String? highlightVerseKey})? onOpenMushafPage;

  const BrowseScreen({
    super.key,
    required this.repository,
    this.foundationRepository,
    required this.colors,
    required this.onOpen,
    this.onOpenMeaning,
    required this.onOpenPage,
    this.onOpenMushafPage,
  });

  @override
  State<BrowseScreen> createState() => BrowseScreenState();
}

class BrowseScreenState extends State<BrowseScreen> {
  static const List<List<int>> _juzStarts = [
    [1, 1],
    [2, 142],
    [2, 253],
    [3, 93],
    [4, 24],
    [4, 148],
    [5, 82],
    [6, 111],
    [7, 88],
    [8, 41],
    [9, 93],
    [11, 6],
    [12, 53],
    [15, 1],
    [17, 1],
    [18, 75],
    [21, 1],
    [23, 1],
    [25, 21],
    [27, 56],
    [29, 46],
    [33, 31],
    [36, 28],
    [39, 32],
    [41, 47],
    [46, 1],
    [51, 31],
    [58, 1],
    [67, 1],
    [78, 1],
  ];

  static List<int>? getJuzEnd(int juzIndex) {
    if (juzIndex < 29) {
      final nextJuz = _juzStarts[juzIndex + 1];
      if (nextJuz[1] == 1) {
        return [nextJuz[0] - 1, 9999]; // To the end of the previous surah
      }
      return [nextJuz[0], nextJuz[1] - 1];
    }
    return [114, 6];
  }

  String _mode = 'surah';
  String _surahFilter = 'all'; // 'all', 'fav', 'juz'

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  late final QuranFoundationRepository _foundationRepo;
  QuranSearchResult? _apiSearchResult;
  bool _isApiSearching = false;
  List<Map<String, dynamic>> _topicSearchResults = [];
  Timer? _debounceTimer;

  QuranDirectRef? _directRef;
  QuranPageRef? _directPageRef;
  List<Map<String, dynamic>> _offlineVerseResults = [];
  bool _isOfflineSearching = false;

  @override
  void initState() {
    super.initState();
    _foundationRepo =
        widget.foundationRepository ?? QuranFoundationRepository();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void focusSearch() {
    if (!mounted) return;
    if (_mode != 'surah') {
      setState(() => _mode = 'surah');
    } else if (_searchFocusNode.canRequestFocus) {
      _searchFocusNode.requestFocus();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchFocusNode.canRequestFocus) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void openVoiceSearch() {
    if (!mounted) return;
    VoiceSearchSheet.show(
      context,
      repository: widget.repository,
      onOpenPage: (page, {highlightVerseKey}) {
        if (widget.onOpenMushafPage != null) {
          widget.onOpenMushafPage!(
            page,
            highlightVerseKey: highlightVerseKey,
          );
        } else {
          widget.onOpenPage(page);
        }
      },
    );
  }

  void _openMushafPage(int pageNumber) {
    if (widget.onOpenMushafPage != null) {
      widget.onOpenMushafPage!(pageNumber);
      return;
    }
    final mushafProvider = context.read<MushafReadingProvider>();
    final targetMushafId = mushafProvider.displayMushafId;
    final profile = mushafProvider.freeReadProfileForMushaf(targetMushafId);
    unawaited(mushafProvider.openFreeRead(targetMushafId));
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MushafReaderScreen(
          quranRepository: widget.repository,
          foundationRepository: _foundationRepo,
          profileId: profile.id,
          initialPage: pageNumber,
        ),
      ),
    );
  }

  QuranPageRef? _parsePageReferenceForMushaf(String query, int mushafId) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return null;

    final match =
        RegExp(r'^(?:p\.?|page|หน้า)\s*([1-9]\d{0,2})$', caseSensitive: false)
            .firstMatch(trimmed) ??
        RegExp(r'^([1-9]\d{0,2})$').firstMatch(trimmed);

    if (match == null) return null;
    final pageNum = int.tryParse(match.group(1)!);
    final maxPages = getPagesCountForMushaf(mushafId);
    if (pageNum == null || pageNum < 1 || pageNum > maxPages) return null;

    final surahId = getPrimarySurahOnMedinaPage(pageNum, mushafId: mushafId);
    final sStr = surahId.toString();
    final juzStarts = getJuzStartPagesForMushaf(mushafId);
    var juzNumber = 1;
    for (int j = 0; j < juzStarts.length; j++) {
      if (juzStarts[j] <= pageNum) {
        juzNumber = j + 1;
      } else {
        break;
      }
    }

    return QuranPageRef(
      page: pageNum,
      juzNumber: juzNumber,
      surahId: surahId,
      surahNameThai: offlineSurahNamesTh[sStr] ?? 'ซูเราะฮฺ $sStr',
      surahNameEn: offlineSurahNamesEn[sStr] ?? 'Surah $sStr',
    );
  }

  void _onSearchQueryChanged(String query) {
    final trimmed = query.trim();
    final displayMushafId =
        context.read<MushafReadingProvider>().displayMushafId;

    // Direct reference and page reference evaluated immediately
    final rawDirectRef = parseQuranReference(trimmed);
    final dRef = rawDirectRef != null
        ? QuranDirectRef(
            surahId: rawDirectRef.surahId,
            verseId: rawDirectRef.verseId,
            surahNameThai: rawDirectRef.surahNameThai,
            surahNameEn: rawDirectRef.surahNameEn,
            matchedText: rawDirectRef.matchedText,
            pageNumber: getMedinaMushafPageNumber(
              rawDirectRef.surahId,
              rawDirectRef.verseId,
              mushafId: displayMushafId,
            ),
          )
        : null;
    final pRef =
        dRef == null ? _parsePageReferenceForMushaf(trimmed, displayMushafId) : null;

    setState(() {
      _directRef = dRef;
      _directPageRef = pRef;
    });

    _debounceTimer?.cancel();
    if (trimmed.length < 2) {
      setState(() {
        _topicSearchResults = [];
        _offlineVerseResults = [];
        _isOfflineSearching = false;
        _apiSearchResult = null;
        _isApiSearching = false;
      });
      return;
    }

    setState(() {
      _isOfflineSearching = true;
      _isApiSearching = true;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 180), () async {
      final topicsFuture = OfflineQuranDatabaseService.searchTopics(trimmed);
      final versesFuture =
          OfflineQuranDatabaseService.searchVerses(trimmed, limit: 35);
      final apiFuture = _foundationRepo.searchQuran(query: trimmed);

      final results = await Future.wait([topicsFuture, versesFuture]);
      if (mounted && _searchController.text.trim() == trimmed) {
        setState(() {
          _topicSearchResults = results[0];
          _offlineVerseResults = results[1];
          _isOfflineSearching = false;
        });
      }

      try {
        final apiRes = await apiFuture;
        if (mounted && _searchController.text.trim() == trimmed) {
          setState(() {
            _apiSearchResult = apiRes;
            _isApiSearching = false;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _isApiSearching = false;
          });
        }
      }
    });
  }

  Widget _buildDirectVerseJumpCard(
    BuildContext context,
    QuranDirectRef ref,
    bool isThai,
  ) {
    final displayMushafId =
        context.watch<MushafReadingProvider>().displayMushafId;
    final displayPage = getMedinaMushafPageNumber(
      ref.surahId,
      ref.verseId,
      mushafId: displayMushafId,
    );
    return Container(
      decoration: BoxDecoration(
        color: widget.colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(
          color: const Color(0xFF0E5A4A),
          width: 1.5,
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFF0E5A4A),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Center(
                  child: Text(
                    '⚡',
                    style: TextStyle(fontSize: 16),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isThai ? 'ตรงกับอายะฮฺที่ระบุทันที' : 'DIRECT AYAH MATCH',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0E5A4A),
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${ref.surahNameThai} (${ref.surahId}:${ref.verseId})',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                        color: widget.colors.textStrong,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF8A6530).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isThai ? 'หน้า $displayPage' : 'Page $displayPage',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF8A6530),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: _buildVerseActionButtons(
              context: context,
              surahId: ref.surahId.toString(),
              verseId: ref.verseId.toString(),
              isThai: isThai,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDirectPageJumpCard(
    BuildContext context,
    QuranPageRef pageRef,
    bool isThai,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: widget.colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(
          color: const Color(0xFF8A6530),
          width: 1.5,
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFF8A6530),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Center(
                  child: Text(
                    '📄',
                    style: TextStyle(fontSize: 16),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isThai ? 'ไปยังหน้ามุศหัฟทันที' : 'DIRECT MUSHAF PAGE JUMP',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF8A6530),
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      isThai
                          ? 'หน้า ${pageRef.page} · ${pageRef.surahNameThai} (ญุซอ์ ${pageRef.juzNumber})'
                          : 'Page ${pageRef.page} · ${pageRef.surahNameEn} (Juz ${pageRef.juzNumber})',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                        color: widget.colors.textStrong,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              FilledButton.icon(
                onPressed: () {
                  if (widget.onOpenMushafPage != null) {
                    widget.onOpenMushafPage!(pageRef.page);
                  } else {
                    widget.onOpenPage(pageRef.page);
                  }
                },
                icon: const Icon(Icons.import_contacts, size: 14),
                label: Text(
                  isThai
                      ? 'เปิดหน้า ${pageRef.page} ในมุศหัฟ'
                      : 'Open Page ${pageRef.page} in Mushaf',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  minimumSize: const Size(0, 32),
                  backgroundColor: const Color(0xFF8A6530),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openMushafForVerse(String surahId, String verseId) {
    final sId = int.tryParse(surahId) ?? 1;
    final vId = int.tryParse(verseId) ?? 1;
    final mushafProvider = context.read<MushafReadingProvider>();
    final targetMushafId = mushafProvider.displayMushafId;
    final pageNumber = getMedinaMushafPageNumber(
      sId,
      vId,
      mushafId: targetMushafId,
    );

    if (widget.onOpenMushafPage != null) {
      widget.onOpenMushafPage!(pageNumber, highlightVerseKey: '$sId:$vId');
      return;
    }

    final profile = mushafProvider.freeReadProfileForMushaf(targetMushafId);
    unawaited(mushafProvider.openFreeRead(targetMushafId));
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MushafReaderScreen(
          quranRepository: widget.repository,
          foundationRepository: _foundationRepo,
          profileId: profile.id,
          initialPage: pageNumber,
          initialHighlightVerseKey: '$sId:$vId',
        ),
      ),
    );
  }

  void _openHifzForVerse(String surahId, String verseId) {
    final sId = int.tryParse(surahId) ?? 1;
    final vId = int.tryParse(verseId) ?? 1;
    final totalVerses = qcf.getVerseCount(sId);
    final endVerse = math.min(vId + 4, totalVerses);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => HifzWizardSetupScreen(
          quranRepository: widget.repository,
          foundationRepository: _foundationRepo,
          initialSurah: sId,
          initialStartVerse: vId,
          initialEndVerse: endVerse,
          initialStep: 0,
        ),
      ),
    );
  }

  Widget _buildVerseActionButtons({
    required BuildContext context,
    required String surahId,
    required String verseId,
    required bool isThai,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        _buildModePill(
          icon: Icons.menu_book_rounded,
          label: isThai ? 'ฉบับแปล' : 'Meaning',
          color: const Color(0xFF0E5A4A),
          onTap: () {
            if (widget.onOpenMeaning != null) {
              widget.onOpenMeaning!(surahId, verseId);
            } else {
              widget.onOpen(surahId, verseId);
            }
          },
        ),
        _buildModePill(
          icon: Icons.auto_stories_rounded,
          label: isThai ? 'มุศหัฟ' : 'Mushaf',
          color: const Color(0xFF8A6530),
          onTap: () => _openMushafForVerse(surahId, verseId),
        ),
        _buildModePill(
          icon: Icons.psychology_rounded,
          label: isThai ? 'ท่องจำ' : 'Hifz',
          color: const Color(0xFF2D6A4F),
          onTap: () => _openHifzForVerse(surahId, verseId),
        ),
      ],
    );
  }

  Widget _buildModePill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: color.withValues(alpha: 0.28),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSurahReadOptionsModal({
    required BuildContext context,
    required String surahId,
    required String surahName,
    required String surahNameEn,
    required String arabicTitle,
    required int verseCount,
    required int startPage,
    required bool isCompleted,
  }) {
    final settings = context.read<SettingsProvider>();
    final isIndoPak = isIndoPak15Layout(
      context.read<MushafReadingProvider>().displayMushafId,
    );
    final isThai = settings.languageCode == 'th';
    final colors = settings.getAppColors();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (modalCtx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderSoft,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colorScheme.primary.withValues(alpha: 0.2),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        surahId,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  isThai ? surahName : surahNameEn,
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textStrong,
                                  ),
                                ),
                              ),
                              if (isCompleted) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: 15,
                                  color: colors.primary,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isThai
                                ? '$verseCount อายะฮฺ · หน้า $startPage'
                                : '$verseCount verses · Page $startPage',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 12,
                              color: colors.foreground.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (arabicTitle.isNotEmpty)
                      Text(
                        arabicTitle,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: 'UthmanicHafs',
                          fontSize: 24,
                          color: colors.primary,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Divider(height: 1, color: colors.borderSoft),
                const SizedBox(height: 12),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    onTap: () {
                      Navigator.pop(modalCtx);
                      if (widget.onOpenMeaning != null) {
                        widget.onOpenMeaning!(surahId, '1');
                      } else {
                        widget.onOpen(surahId, '1');
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E5A4A).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(
                          color: const Color(0xFF0E5A4A).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0E5A4A),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.menu_book_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isThai ? 'อ่านฉบับแปลความหมาย' : 'Meaning Reader (Verse-by-Verse)',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textStrong,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isThai
                                      ? 'แปลไทยพร้อมตัฟซีร, คำแปลศัพท์ & เสียงอ่าน'
                                      : 'Thai & English translation, tafsir & audio',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    color: colors.foreground.withValues(alpha: 0.65),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 14,
                            color: colors.foreground.withValues(alpha: 0.4),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    onTap: () {
                      Navigator.pop(modalCtx);
                      _openMushafPage(startPage);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8A6530).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(
                          color: const Color(0xFF8A6530).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF8A6530),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.auto_stories_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isIndoPak
                                      ? (isThai
                                            ? 'อ่านมุศหัฟอินโดปาก 15 บรรทัด'
                                            : 'IndoPak 15-Line Mushaf')
                                      : (isThai
                                            ? 'อ่านมุศหัฟมะดีนะฮฺ'
                                            : 'Medina Mushaf (Page View)'),
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textStrong,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isIndoPak
                                      ? (isThai
                                            ? 'เปิดอ่านมุศหัฟ 15 บรรทัด 610 หน้า (หน้าที่ $startPage)'
                                            : '15-line IndoPak Majeedi script (Page $startPage)')
                                      : (isThai
                                            ? 'เปิดอ่าน 15 บรรทัดมาตรฐาน (หน้าที่ $startPage)'
                                            : 'Standard 15-line Medina Mushaf (Page $startPage)'),
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    color: colors.foreground.withValues(alpha: 0.65),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 14,
                            color: colors.foreground.withValues(alpha: 0.4),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (kEnableIbnKathirBookAudio) ...[
                  const SizedBox(height: 10),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      onTap: () {
                        Navigator.pop(modalCtx);
                        final sId = int.tryParse(surahId) ?? 1;
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => IbnKathirReaderScreen(
                              surahId: sId,
                              surahName: surahDisplayName(surahId, isThai: isThai),
                              initialVerseId: '1',
                              isThai: isThai,
                              tafsirLang: isThai ? 'th' : 'en',
                            ),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF8A6530).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(AppTheme.radius),
                          border: Border.all(
                            color: const Color(0xFF8A6530).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF8A6530),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.headphones_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          isThai
                                              ? 'ตัฟซีร อิบนุ กะษีร (ฉบับย่อ)'
                                              : 'Tafsir Ibn Kathir',
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.bold,
                                            color: colors.textStrong,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF8A6530),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          isThai ? 'ใหม่' : 'NEW',
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                            height: 1.2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isThai
                                        ? 'อ่านและฟังเสียงบรรยายตัฟซีรทั้งซูเราะฮฺ'
                                        : 'Read & listen to full Surah tafsir audio',
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 12,
                                      color: colors.foreground.withValues(alpha: 0.65),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 14,
                              color: colors.foreground.withValues(alpha: 0.4),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    onTap: () {
                      Navigator.pop(modalCtx);
                      final sId = int.tryParse(surahId) ?? 1;
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => HifzWizardSetupScreen(
                            quranRepository: widget.repository,
                            foundationRepository: _foundationRepo,
                            initialSurah: sId,
                            initialStartVerse: 1,
                            initialEndVerse: math.min(5, verseCount),
                            initialStep: 0,
                          ),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2D6A4F).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(
                          color: const Color(0xFF2D6A4F).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2D6A4F),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.psychology_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isThai ? 'ท่องจำฮิฟซ์' : 'Hifz Memorize',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textStrong,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isThai
                                      ? 'เลือกโหมดท่องจำอายะฮฺใหม่ (Takrar) หรือทบทวน (Muraja\'ah)'
                                      : 'Choose New Verses (Takrar) or Review (Muraja\'ah) mode',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    color: colors.foreground.withValues(alpha: 0.65),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 14,
                            color: colors.foreground.withValues(alpha: 0.4),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showJuzReadOptionsModal({
    required BuildContext context,
    required int juzNumber,
    required String startSurahName,
    required String startSurahId,
    required String startAyah,
    required String endSurahName,
    required String endSurahId,
    required String endAyah,
    required int startPage,
    required int endPage,
  }) {
    final settings = context.read<SettingsProvider>();
    final isIndoPak = isIndoPak15Layout(
      context.read<MushafReadingProvider>().displayMushafId,
    );
    final isThai = settings.languageCode == 'th';
    final colors = settings.getAppColors();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (modalCtx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderSoft,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isThai ? 'ญุซอ์ที่ $juzNumber' : 'Juz $juzNumber',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: colors.textStrong,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isThai
                      ? (endAyah.isNotEmpty
                          ? '$startSurahName ($startSurahId:$startAyah) ถึง $endSurahName ($endSurahId:$endAyah) · หน้า $startPage-$endPage'
                          : '$startSurahName ($startSurahId:$startAyah) ถึง $endSurahName · หน้า $startPage-$endPage')
                      : (endAyah.isNotEmpty
                          ? '$startSurahName ($startSurahId:$startAyah) to $endSurahName ($endSurahId:$endAyah) · Page $startPage-$endPage'
                          : '$startSurahName ($startSurahId:$startAyah) to $endSurahName · Page $startPage-$endPage'),
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12.5,
                    color: colors.foreground.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 16),
                Divider(height: 1, color: colors.borderSoft),
                const SizedBox(height: 12),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    onTap: () {
                      Navigator.pop(modalCtx);
                      if (widget.onOpenMeaning != null) {
                        widget.onOpenMeaning!(startSurahId, startAyah);
                      } else {
                        widget.onOpen(startSurahId, startAyah);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0E5A4A).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: const Color(0xFF0E5A4A).withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0E5A4A),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.menu_book_rounded, size: 20, color: Colors.white),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isThai ? 'อ่านฉบับแปลความหมาย' : 'Meaning Reader',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textStrong,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isThai
                                      ? '$startSurahName อายะฮฺที่ $startAyah'
                                      : '$startSurahName Ayah $startAyah',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    color: colors.foreground.withValues(alpha: 0.65),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.arrow_forward_ios_rounded, size: 14, color: colors.foreground.withValues(alpha: 0.4)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    onTap: () {
                      Navigator.pop(modalCtx);
                      _openMushafPage(startPage);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8A6530).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: const Color(0xFF8A6530).withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF8A6530),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.auto_stories_rounded, size: 20, color: Colors.white),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isIndoPak
                                      ? (isThai
                                            ? 'อ่านมุศหัฟอินโดปาก 15 บรรทัด'
                                            : 'IndoPak 15-Line Mushaf')
                                      : (isThai ? 'อ่านมุศหัฟมะดีนะฮฺ' : 'Medina Mushaf'),
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textStrong,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isThai ? 'เปิดหน้าที่ $startPage' : 'Open page $startPage',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    color: colors.foreground.withValues(alpha: 0.65),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.arrow_forward_ios_rounded, size: 14, color: colors.foreground.withValues(alpha: 0.4)),
                        ],
                      ),
                    ),
                  ),
                ),
                if (kEnableIbnKathirBookAudio) ...[
                  const SizedBox(height: 10),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppTheme.radius),
                      onTap: () {
                        Navigator.pop(modalCtx);
                        final sId = int.tryParse(startSurahId) ?? 1;
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => IbnKathirReaderScreen(
                              surahId: sId,
                              surahName: surahDisplayName(startSurahId, isThai: isThai),
                              initialVerseId: startAyah,
                              isThai: isThai,
                              tafsirLang: isThai ? 'th' : 'en',
                            ),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF8A6530).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(AppTheme.radius),
                          border: Border.all(
                            color: const Color(0xFF8A6530).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF8A6530),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.headphones_rounded, size: 20, color: Colors.white),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          isThai
                                              ? 'ตัฟซีร อิบนุ กะษีร (ฉบับย่อ)'
                                              : 'Tafsir Ibn Kathir',
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.bold,
                                            color: colors.textStrong,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF8A6530),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          isThai ? 'ใหม่' : 'NEW',
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                            height: 1.2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isThai ? 'อ่านและฟังเสียงบรรยายตัฟซีร' : 'Read & listen to tafsir audio',
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 12,
                                      color: colors.foreground.withValues(alpha: 0.65),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.arrow_forward_ios_rounded, size: 14, color: colors.foreground.withValues(alpha: 0.4)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  int _compareRefs(VerseRef left, VerseRef right) {
    final leftSurah = int.tryParse(left.surahId) ?? 0;
    final rightSurah = int.tryParse(right.surahId) ?? 0;
    if (leftSurah != rightSurah) return leftSurah.compareTo(rightSurah);

    final leftVerse = int.tryParse(left.verseId) ?? 0;
    final rightVerse = int.tryParse(right.verseId) ?? 0;
    return leftVerse.compareTo(rightVerse);
  }

  Set<String> _completedSurahs(LocalReadingProvider provider) {
    final completed = <String>{};
    final profiles = [...provider.activeProfiles, ...provider.archivedProfiles];

    for (final profile in profiles) {
      final target = profile.target;
      if (target == null || isFreeReadProfile(profile)) continue;
      if (_compareRefs(profile.current, target) < 0) continue;

      final startSurah = int.tryParse(profile.start.surahId);
      final targetSurah = int.tryParse(target.surahId);
      if (startSurah == null || targetSurah == null) continue;

      for (var surah = startSurah; surah <= targetSurah; surah++) {
        completed.add(surah.toString());
      }
    }

    return completed;
  }

  Widget _buildQuickFilterButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF0E5A4A) : widget.colors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? const Color(0xFF0E5A4A)
                : widget.colors.borderSoft,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: GoogleFonts.notoSansThai(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? Colors.white : widget.colors.foreground,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final settings = context.watch<SettingsProvider>();
    final isThai = settings.languageCode == 'th';
    final query = _searchController.text.toLowerCase();
    final isSearching = query.isNotEmpty;
    final readingProvider = context.watch<LocalReadingProvider>();
    final completedSurahs = _completedSurahs(readingProvider);
    final favoriteSurahIds = readingProvider.bookmarks
        .map((bookmark) => int.tryParse(bookmark.verse.surahId))
        .whereType<int>()
        .toSet();

    // Build surah list with optional translation search and filter
    final displayMushafId =
        context.watch<MushafReadingProvider>().displayMushafId;
    final totalPages = getPagesCountForMushaf(displayMushafId);
    final juzStartPages = getJuzStartPagesForMushaf(displayMushafId);
    final surahs = [
      for (var id = 1; id <= 114; id++)
        (
          id: id.toString(),
          num: id,
          name: surahDisplayName(id.toString(), isThai: isThai),
          nameEn: offlineSurahNamesEn[id.toString()] ?? '',
          nameTh: offlineSurahNamesTh[id.toString()] ?? '',
          arabic: offlineSurahNamesAr[id.toString()] ?? '',
          count: widget.repository.getSurahVerses(id.toString()).length,
          startPage: getMedinaMushafStartPageForSurah(
            id,
            mushafId: displayMushafId,
          ),
        ),
    ].where((surah) {
      if (isSearching) {
        return matchesSurahQuery(surah.id, query);
      }
      if (_surahFilter == 'fav') return favoriteSurahIds.contains(surah.num);
      return true;
    }).toList();

    final juz = [
      for (
        var index = 0;
        index < BrowseScreenState._juzStarts.length;
        index++
      )
        () {
          final sSurah = BrowseScreenState._juzStarts[index][0];
          final sAyah = BrowseScreenState._juzStarts[index][1];
          final end = BrowseScreenState.getJuzEnd(index);
          final eSurah = end != null ? end[0] : 114;
          final eAyah = end != null ? end[1] : 6;
          final startPage = juzStartPages[index];
          final endPage =
              index < 29 ? juzStartPages[index + 1] - 1 : totalPages;
          return (
            id: index + 1,
            startSurah: sSurah.toString(),
            startAyah: sAyah.toString(),
            startSurahName: widget.repository.getSurahName(sSurah.toString(), isThai: isThai).replaceFirst(RegExp(r'^\d+\.\s*'), ''),
            endSurah: eSurah.toString(),
            endAyah: eAyah == 9999 ? '' : eAyah.toString(),
            endSurahName: widget.repository.getSurahName(eSurah.toString(), isThai: isThai).replaceFirst(RegExp(r'^\d+\.\s*'), ''),
            startPage: startPage,
            endPage: endPage >= startPage ? endPage : startPage,
          );
        }(),
    ].where((item) {
      return query.isEmpty ||
          item.id.toString().contains(query) ||
          'juz ${item.id}'.contains(query) ||
          'ญุซอ์ ${item.id}'.contains(query) ||
          matchesSurahQuery(item.startSurah, query) ||
          matchesSurahQuery(item.endSurah, query);
    }).toList();

    return Scaffold(
      backgroundColor: widget.colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Search Field ────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Container(
                decoration: BoxDecoration(
                  color: widget.colors.surface,
                  borderRadius: BorderRadius.circular(AppTheme.radius),
                  border: Border.all(color: widget.colors.borderSoft),
                ),
                child: TextField(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  onChanged: _onSearchQueryChanged,
                  decoration: InputDecoration(
                    hintText: context.tr('search_hint'),
                    hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 14.0, right: 8.0),
                      child: Icon(
                        Icons.search,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    suffixIcon: query.isNotEmpty
                        ? Padding(
                            padding: const EdgeInsets.only(right: 8.0),
                            child: IconButton(
                              icon: Icon(
                                Icons.close,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                _onSearchQueryChanged('');
                              },
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.only(right: 8.0),
                            child: IconButton(
                              icon: Icon(
                                Icons.mic_rounded,
                                color: colorScheme.primary,
                                size: 20,
                              ),
                              tooltip: isThai
                                  ? 'ค้นหาด้วยเสียง (อัลกุรอานภาษาอาหรับ)'
                                  : 'Voice Search (Arabic Quran)',
                              onPressed: openVoiceSearch,
                            ),
                          ),
                  ),
                ),
              ),
            ),

            // ── Fixed quick filters (no horizontal hiding) ──────────────────
            if (!isSearching) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildQuickFilterButton(
                        label: isThai ? 'ทั้งหมด' : 'All',
                        selected: _surahFilter == 'all' && _mode == 'surah',
                        onTap: () => setState(() {
                          _surahFilter = 'all';
                          _mode = 'surah';
                        }),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildQuickFilterButton(
                        label: isThai ? 'ญุซอ์' : 'Juz',
                        selected: _mode == 'juz',
                        onTap: () => setState(() {
                          _surahFilter = 'juz';
                          _mode = 'juz';
                        }),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildQuickFilterButton(
                        label: isThai ? 'โปรด' : 'Fav',
                        selected: _surahFilter == 'fav',
                        onTap: () => setState(() {
                          _surahFilter = 'fav';
                          _mode = 'surah';
                        }),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildQuickFilterButton(
                        label: isThai ? 'หัวข้อ' : 'Topics',
                        selected: false,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const TopicsScreen(),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],

            const SizedBox(height: 12),

            // ── Content List ────────────────────────────────────────────────
            Expanded(
              child: ClipRect(
                child: ListView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 0,
                    ),
                    children: [
                    if (isSearching) ...[
                      // Direct Reference Jump Card (e.g. 2:255, 72:1, ญิน 1, jin 1)
                      if (_directRef != null) ...[
                        _buildDirectVerseJumpCard(context, _directRef!, isThai),
                        const SizedBox(height: 14),
                      ],
                      // Direct Mushaf Page Jump Card (e.g. p 293, หน้า 293, 293)
                      if (_directPageRef != null && _directRef == null) ...[
                        _buildDirectPageJumpCard(context, _directPageRef!, isThai),
                        const SizedBox(height: 14),
                      ],
                      // Surah matches
                      if (surahs.isNotEmpty) ...[
                        Text(
                          context.tr('surah'),
                          style: textTheme.labelLarge?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...surahs.map(
                          (surah) => _SimpleLinkRow(
                            colors: widget.colors,
                            index: surah.id,
                            title: surah.name.replaceFirst(RegExp(r'^\d+\.\s*'), ''),
                            arabicTitle: surah.arabic,
                            subtitle: context.tr(
                              'ayat_count',
                              args: {'count': '${surah.count}'},
                            ),
                            icon: Icons.menu_book_outlined,
                            completed: completedSurahs.contains(surah.id),
                            onTap: () => _showSurahReadOptionsModal(
                              context: context,
                              surahId: surah.id,
                              surahName: surah.name.replaceFirst(RegExp(r'^\d+\.\s*'), ''),
                              surahNameEn: surah.nameEn,
                              arabicTitle: surah.arabic,
                              verseCount: surah.count,
                              startPage: surah.startPage,
                              isCompleted: completedSurahs.contains(surah.id),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      // Topic matches
                      if (_topicSearchResults.isNotEmpty) ...[
                        Text(
                          isThai
                              ? 'หัวข้ออัลกุรอาน (${_topicSearchResults.length})'
                              : 'Quran Topics (${_topicSearchResults.length})',
                          style: textTheme.labelLarge?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ..._topicSearchResults.map((t) {
                          final topicId = t['id'] as int;
                          final titleTh = t['title_th'] as String? ?? '';
                          final titleEn = t['title_en'] as String? ?? '';
                          final catTitleTh = t['category_title_th'] as String? ?? '';
                          final catTitleEn = t['category_title_en'] as String? ?? '';
                          final catTitle = isThai ? catTitleTh : (catTitleEn.isNotEmpty ? catTitleEn : catTitleTh);
                          final versesCount = t['verses_count'] as int? ?? 0;

                          final primaryTopicTitle = isThai
                              ? titleTh
                              : (titleEn.isNotEmpty ? titleEn : titleTh);
                          final secondaryTopicTitle = isThai
                              ? (titleEn.isNotEmpty ? '$titleEn • $catTitle' : catTitle)
                              : catTitle;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(AppTheme.radius),
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => TopicVersesScreen(
                                        topicId: topicId,
                                        topicTitleTh: titleTh,
                                        topicTitleEn: titleEn,
                                        versesCount: versesCount,
                                      ),
                                    ),
                                  );
                                },
                                child: _SectionCard(
                                  colors: widget.colors,
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: colorScheme.primary.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: Icon(
                                          Icons.topic_rounded,
                                          color: colorScheme.primary,
                                          size: 22,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              primaryTopicTitle,
                                              style: GoogleFonts.notoSansThai(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w700,
                                                color: colorScheme.onSurface,
                                              ),
                                            ),
                                            Text(
                                              secondaryTopicTitle,
                                              style: GoogleFonts.notoSans(
                                                fontSize: 12,
                                                color: colorScheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: colorScheme.secondaryContainer.withValues(alpha: 0.7),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '$versesCount ${isThai ? 'อายะฮฺ' : 'verses'}',
                                          style: GoogleFonts.notoSansThai(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: colorScheme.onSecondaryContainer,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                        const SizedBox(height: 16),
                      ],
                      // Offline verse & translation matches (cross-language, bilingual, and exact)
                      if (_offlineVerseResults.isNotEmpty) ...[
                        Text(
                          isThai
                              ? 'อายะฮฺและคำแปลที่พบ (${_offlineVerseResults.length})'
                              : 'Verses & Translations (${_offlineVerseResults.length})',
                          style: textTheme.labelLarge?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ..._offlineVerseResults.map((verse) {
                          final sId = verse['surah_id'].toString();
                          final vId = verse['verse_id'].toString();
                          final vKey = verse['verse_key'] as String? ?? '$sId:$vId';
                          final thText = verse['translation_th'] as String? ?? '';
                          final enText = verse['translation_en'] as String? ?? '';
                          final arText = verse['text_uthmani'] as String? ?? '';
                          final surahName = surahDisplayName(sId, isThai: isThai);

                          final isLatin = RegExp(r'^[a-zA-Z0-9\s]+$').hasMatch(_searchController.text.trim());
                          final displayText = !isThai
                              ? (enText.isNotEmpty ? enText : thText)
                              : ((isLatin && enText.isNotEmpty && thText.isNotEmpty)
                                  ? '$thText ($enText)'
                                  : (thText.isNotEmpty ? thText : enText));

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(AppTheme.radius),
                              child: _SectionCard(
                                colors: widget.colors,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: colorScheme.primaryContainer,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            isThai
                                                ? 'ซูเราะฮฺ $surahName ($vKey)'
                                                : 'Surah $surahName ($vKey)',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: colorScheme.onPrimaryContainer,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (arText.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          arText,
                                          textDirection: TextDirection.rtl,
                                          style: GoogleFonts.amiri(
                                            fontSize: 16,
                                            height: 1.8,
                                            color: widget.colors.textStrong,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 6),
                                    Text(
                                      displayText,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: widget.colors.foreground,
                                        fontSize: 13,
                                        height: 1.4,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: _buildVerseActionButtons(
                                        context: context,
                                        surahId: sId,
                                        verseId: vId,
                                        isThai: isThai,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                        const SizedBox(height: 16),
                      ],
                      // Loading indicator
                      if ((_isOfflineSearching || _isApiSearching) && _offlineVerseResults.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: widget.colors.primary,
                              ),
                            ),
                          ),
                        ),
                      if (_apiSearchResult != null && _apiSearchResult!.items.isNotEmpty) ...[
                        Text(
                          isThai
                              ? 'ผลการค้นหาจากอัลกุรอาน (${_apiSearchResult!.items.length})'
                              : 'Quran Search Results (${_apiSearchResult!.items.length})',
                          style: textTheme.labelLarge?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            letterSpacing: 1.2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ..._apiSearchResult!.items.map(
                          (item) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(AppTheme.radius),
                              child: _SectionCard(
                                colors: widget.colors,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: colorScheme.primaryContainer,
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            isThai
                                                ? 'ซูเราะฮฺ ${widget.repository.getSurahName(item.surahId, isThai: true).replaceFirst(RegExp(r'^\d+\.\s*'), '')} (${item.verseKey})'
                                                : 'Surah ${widget.repository.getSurahName(item.surahId, isThai: false).replaceFirst(RegExp(r'^\d+\.\s*'), '')} (${item.verseKey})',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: colorScheme.onPrimaryContainer,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (item.arabicText.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          item.arabicText,
                                          textDirection: TextDirection.rtl,
                                          style: GoogleFonts.amiri(
                                            fontSize: 16,
                                            height: 1.8,
                                            color: widget.colors.textStrong,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (item.translationText.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        item.translationText,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: widget.colors.foreground,
                                          fontSize: 12,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: _buildVerseActionButtons(
                                        context: context,
                                        surahId: item.surahId,
                                        verseId: item.verseId,
                                        isThai: context.read<SettingsProvider>().languageCode == 'th',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (surahs.isEmpty &&
                          _topicSearchResults.isEmpty &&
                          _offlineVerseResults.isEmpty &&
                          (_apiSearchResult == null ||
                              _apiSearchResult!.items.isEmpty) &&
                          _directRef == null &&
                          _directPageRef == null &&
                          !_isOfflineSearching &&
                          !_isApiSearching)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Text(
                              context.tr(
                                'no_results_for',
                                args: {'query': query},
                              ),
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ] else ...[
                      if (_surahFilter == 'juz' || _mode == 'juz')
                        ...juz.map(
                          (item) => _JuzCard(
                            colors: widget.colors,
                            isThai: isThai,
                            juzNumber: item.id,
                            startSurahName: item.startSurahName,
                            startSurahId: item.startSurah,
                            startAyah: item.startAyah,
                            endSurahName: item.endSurahName,
                            endSurahId: item.endSurah,
                            endAyah: item.endAyah,
                            startPage: item.startPage,
                            endPage: item.endPage,
                            onTap: () => _showJuzReadOptionsModal(
                              context: context,
                              juzNumber: item.id,
                              startSurahName: item.startSurahName,
                              startSurahId: item.startSurah,
                              startAyah: item.startAyah,
                              endSurahName: item.endSurahName,
                              endSurahId: item.endSurah,
                              endAyah: item.endAyah,
                              startPage: item.startPage,
                              endPage: item.endPage,
                            ),
                          ),
                        )
                      else if (surahs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 48,
                          ),
                          child: Center(
                            child: Text(
                              isThai
                                  ? 'ยังไม่มีซูเราะฮ์ที่บันทึกไว้'
                                  : 'No bookmarked surahs yet.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.notoSansThai(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        )
                      else
                        ...surahs.map(
                          (surah) => _SurahCard(
                            colors: widget.colors,
                            isThai: isThai,
                            id: surah.id,
                            title: surah.nameTh.isNotEmpty ? surah.nameTh : surah.name.replaceFirst(RegExp(r'^\d+\.\s*'), ''),
                            englishTitle: surah.nameEn,
                            arabicTitle: surah.arabic,
                            count: surah.count,
                            startPage: surah.startPage,
                            completed: completedSurahs.contains(surah.id),
                            onTap: () => _showSurahReadOptionsModal(
                              context: context,
                              surahId: surah.id,
                              surahName: surah.nameTh.isNotEmpty ? surah.nameTh : surah.name.replaceFirst(RegExp(r'^\d+\.\s*'), ''),
                              surahNameEn: surah.nameEn,
                              arabicTitle: surah.arabic,
                              verseCount: surah.count,
                              startPage: surah.startPage,
                              isCompleted: completedSurahs.contains(surah.id),
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SurahCard extends StatelessWidget {
  final AppThemeColors colors;
  final bool isThai;
  final String id;
  final String title;
  final String englishTitle;
  final String arabicTitle;
  final int count;
  final int startPage;
  final bool completed;
  final VoidCallback onTap;

  const _SurahCard({
    required this.colors,
    this.isThai = true,
    required this.id,
    required this.title,
    required this.englishTitle,
    required this.arabicTitle,
    required this.count,
    required this.startPage,
    required this.completed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primaryTitle = isThai ? title : englishTitle;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              border: Border.all(color: colors.borderSoft),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Surah Number Badge
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.borderSoft),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    id,
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: colors.textStrong,
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // Surah Name & Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              primaryTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.notoSansThai(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: colors.textStrong,
                              ),
                            ),
                          ),
                          if (completed) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: colors.primaryLight,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.check_rounded,
                                      size: 10.5, color: colors.primary),
                                  const SizedBox(width: 2),
                                  Text(
                                    isThai ? 'อ่านจบ' : 'Completed',
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                      color: colors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isThai
                            ? '$count อายะฮฺ · หน้า $startPage'
                            : '$count verses · Page $startPage',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSans(
                          fontSize: 11,
                          color: colors.foreground.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                // Arabic Name + Arrow
                if (arabicTitle.isNotEmpty) ...[
                  Text(
                    arabicTitle,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: 'UthmanicHafs',
                      fontSize: 18,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.foreground.withValues(alpha: 0.35),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _JuzCard extends StatelessWidget {
  final AppThemeColors colors;
  final bool isThai;
  final int juzNumber;
  final String startSurahName;
  final String startSurahId;
  final String startAyah;
  final String endSurahName;
  final String endSurahId;
  final String endAyah;
  final int startPage;
  final int endPage;
  final VoidCallback onTap;

  const _JuzCard({
    required this.colors,
    this.isThai = true,
    required this.juzNumber,
    required this.startSurahName,
    required this.startSurahId,
    required this.startAyah,
    required this.endSurahName,
    required this.endSurahId,
    required this.endAyah,
    required this.startPage,
    required this.endPage,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radius),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              border: Border.all(color: colors.borderSoft),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.borderSoft),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$juzNumber',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: colors.textStrong,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isThai ? 'ญุซอ์ที่ $juzNumber' : 'Juz $juzNumber',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: colors.textStrong,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isThai
                            ? (endAyah.isNotEmpty
                                ? '$startSurahName ($startSurahId:$startAyah) ถึง $endSurahName ($endSurahId:$endAyah)'
                                : '$startSurahName ($startSurahId:$startAyah) ถึง $endSurahName')
                            : (endAyah.isNotEmpty
                                ? '$startSurahName ($startSurahId:$startAyah) to $endSurahName ($endSurahId:$endAyah)'
                                : '$startSurahName ($startSurahId:$startAyah) to $endSurahName'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 11.5,
                          color: colors.foreground.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  isThai
                      ? 'หน้า $startPage-$endPage'
                      : 'Page $startPage-$endPage',
                  style: GoogleFonts.notoSans(
                    fontSize: 11,
                    color: colors.foreground.withValues(alpha: 0.5),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.foreground.withValues(alpha: 0.35),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final AppThemeColors colors;
  final Widget child;

  const _SectionCard({required this.colors, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: child,
    );
  }
}

class _SimpleLinkRow extends StatelessWidget {
  final AppThemeColors colors;
  final String? index;
  final String title;
  final String? arabicTitle;
  final String subtitle;
  final IconData icon;
  final bool completed;
  final VoidCallback onTap;

  const _SimpleLinkRow({
    required this.colors,
    this.index,
    required this.title,
    this.arabicTitle,
    required this.subtitle,
    required this.icon,
    this.completed = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              border: Border.all(color: colors.borderSoft),
            ),
            child: Row(
              children: [
                if (index != null) ...[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: colors.borderSoft),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      index!,
                      style: GoogleFonts.notoSansThai(
                        color: colors.primary,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ] else ...[
                  Icon(icon, color: colors.primary),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.notoSansThai(
                          color: colors.textStrong,
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: GoogleFonts.notoSansThai(
                          color: colors.foreground.withValues(alpha: 0.7),
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (arabicTitle != null && arabicTitle!.isNotEmpty) ...[
                  Text(
                    arabicTitle!,
                    style: const TextStyle(
                      fontFamily: 'UthmanicHafs',
                      fontSize: 17,
                      color: Color(0xFF0E5A4A),
                    ),
                    textDirection: TextDirection.rtl,
                  ),
                  const SizedBox(width: 8),
                ],
                if (completed) ...[
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF0E5A4A),
                    size: 18,
                  ),
                ],
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.foreground.withValues(alpha: 0.5),
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
