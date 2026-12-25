import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/medina_mushaf_pages.dart';
import '../data/quran_foundation_repository.dart';
import '../data/quran_repository.dart';
import '../models/mushaf_models.dart';
import '../providers/local_reading_provider.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/supabase_provider.dart';
import '../widgets/auth_bottom_sheet.dart';
import '../shared/shared.dart';
import '../theme/app_theme.dart';
import 'mushaf_reader_screen.dart';
import 'reading_screen.dart';

enum GoalFilterTab { all, meaning, mushaf }

class _GoalPreset {
  final String id;
  final String kind; // 'meaning' | 'mushaf'
  final String titleTh;
  final String titleEn;
  final String descTh;
  final String descEn;
  final String badgeTh;
  final String badgeEn;
  final IconData icon;

  // Meaning config
  final String? meaningPlanMode;
  final int? startJuz;
  final int? targetJuz;
  final String? startSurah;
  final String? targetSurah;

  // Mushaf config
  final String? mushafPlanMode; // 'page_range' | 'juz_range' | 'surah_range'
  final int? startPage;
  final int? targetPage;

  String resolvedTitle(bool isThai, int displayMushafId) {
    if (id == 'ramadan_khatam_mushaf') {
      final totalPages = getPagesCountForMushaf(displayMushafId);
      return isThai ? 'ค็อตม์มุศหัฟ $totalPages หน้า' : '$totalPages-Page Mushaf Khatam';
    }
    if (id == 'mushaf_habit_2pages') {
      final range = resolveMushafGoalDisplayRange(
        1,
        60,
        activeMushafId: displayMushafId,
      );
      final count = range.targetPage - range.startPage + 1;
      return isThai
          ? 'ฝึกอ่านมุศหัฟ $count หน้าแรก'
          : 'First $count Pages Mushaf Habit';
    }
    if (id == 'mushaf_juz_amma') {
      final range = resolveMushafGoalDisplayRange(
        582,
        604,
        activeMushafId: displayMushafId,
      );
      return isThai
          ? 'มุศหัฟญุซอ์ 30 (หน้า ${range.startPage}–${range.targetPage})'
          : 'Mushaf Juz 30 (Pages ${range.startPage}–${range.targetPage})';
    }
    return isThai ? titleTh : titleEn;
  }

  String resolvedDesc(bool isThai, int displayMushafId) {
    if (id == 'ramadan_khatam_mushaf') {
      final totalPages = getPagesCountForMushaf(displayMushafId);
      return isThai
          ? 'อ่านหน้ามุศหัฟจริงตั้งแต่หน้า 1 ถึง $totalPages (วันละ 20 หน้า)'
          : 'Read Mushaf from page 1 to $totalPages.';
    }
    if (id == 'mushaf_habit_2pages') {
      final range = resolveMushafGoalDisplayRange(
        1,
        60,
        activeMushafId: displayMushafId,
      );
      return isThai
          ? 'อ่านมุศหัฟวันละ 2 หน้า ต่อเนื่อง 30 วัน (หน้า ${range.startPage}–${range.targetPage})'
          : 'Read 2 Mushaf pages daily for 30 days (Pages ${range.startPage}–${range.targetPage}).';
    }
    if (id == 'mushaf_juz_amma') {
      final range = resolveMushafGoalDisplayRange(
        582,
        604,
        activeMushafId: displayMushafId,
      );
      final count = range.targetPage - range.startPage + 1;
      return isThai
          ? 'อ่านและทบทวนหน้ามุศหัฟเฉพาะญุซอ์อัมมา $count หน้า'
          : 'Read and review the $count pages of Juz Amma in Mushaf.';
    }
    return isThai ? descTh : descEn;
  }

  String resolvedBadge(bool isThai, int displayMushafId) {
    if (id == 'ramadan_khatam_mushaf') {
      final totalPages = getPagesCountForMushaf(displayMushafId);
      return isThai
          ? '$totalPages หน้า • 20 หน้า/วัน'
          : '$totalPages Pages • 20p/day';
    }
    if (id == 'mushaf_habit_2pages') {
      final range = resolveMushafGoalDisplayRange(
        1,
        60,
        activeMushafId: displayMushafId,
      );
      final count = range.targetPage - range.startPage + 1;
      return isThai
          ? '$count หน้า • 2 หน้า/วัน'
          : '$count Pages • 2p/day';
    }
    if (id == 'mushaf_juz_amma') {
      final range = resolveMushafGoalDisplayRange(
        582,
        604,
        activeMushafId: displayMushafId,
      );
      final count = range.targetPage - range.startPage + 1;
      return isThai ? '$count หน้า' : '$count Pages';
    }
    return isThai ? badgeTh : badgeEn;
  }

  const _GoalPreset({
    required this.id,
    required this.kind,
    required this.titleTh,
    required this.titleEn,
    required this.descTh,
    required this.descEn,
    required this.badgeTh,
    required this.badgeEn,
    required this.icon,
    this.meaningPlanMode,
    this.startJuz,
    this.targetJuz,
    this.startSurah,
    this.targetSurah,
    this.mushafPlanMode,
    this.startPage,
    this.targetPage,
  });
}

const List<_GoalPreset> _goalPresets = [
  _GoalPreset(
    id: 'ramadan_khatam_meaning',
    kind: 'meaning',
    titleTh: 'ค็อตม์เดือนรอมฎอน (30 ญุซอ์)',
    titleEn: 'Ramadan Khatam (30 Juz)',
    descTh: 'อ่านคำแปลไทยจบทั้งเล่ม 30 ญุซอ์ (วันละ 1 ญุซอ์)',
    descEn: 'Complete the entire Quran meaning across 30 Juz.',
    badgeTh: '30 วัน • 1 ญุซอ์/วัน',
    badgeEn: '30 Days • 1 Juz/day',
    icon: Icons.nightlight_round,
    meaningPlanMode: 'by_juz',
    startJuz: 1,
    targetJuz: 30,
  ),
  _GoalPreset(
    id: 'ramadan_khatam_mushaf',
    kind: 'mushaf',
    titleTh: 'ค็อตม์มุศหัฟ 604 หน้า',
    titleEn: '604-Page Mushaf Khatam',
    descTh: 'อ่านหน้ามุศหัฟจริงตั้งแต่หน้า 1 ถึง 604 (วันละ 20 หน้า)',
    descEn: 'Read authentic Madinah Mushaf from page 1 to 604.',
    badgeTh: '604 หน้า • 20 หน้า/วัน',
    badgeEn: '604 Pages • 20p/day',
    icon: Icons.import_contacts_rounded,
    mushafPlanMode: 'juz_range',
    startJuz: 1,
    targetJuz: 30,
    startPage: 1,
    targetPage: 604,
  ),
  _GoalPreset(
    id: 'full_khatam_meaning',
    kind: 'meaning',
    titleTh: 'อ่านเข้าใจความหมายทั้งเล่ม (114 ซูเราะฮฺ)',
    titleEn: 'Full Quran Meaning (114 Surahs)',
    descTh: 'เริ่มจากอัลฟาติหะฮฺ ถึง อันนาส อย่างต่อเนื่อง',
    descEn: 'Read from Al-Fatihah to An-Nas at your own pace.',
    badgeTh: '6,236 อายะฮฺ',
    badgeEn: '6,236 Ayahs',
    icon: Icons.menu_book_rounded,
    meaningPlanMode: 'by_surah',
    startSurah: '1',
    targetSurah: '114',
  ),
  _GoalPreset(
    id: 'deep_study_baqarah',
    kind: 'meaning',
    titleTh: 'ศึกษาเจาะลึกอัลบะเกาะเราะฮฺ',
    titleEn: 'Study Surah Al-Baqarah',
    descTh: 'อ่านและใคร่ครวญซูเราะฮฺที่ยาวที่สุด (286 อายะฮฺ)',
    descEn: 'Reflect deeply on the longest Surah (286 Ayahs).',
    badgeTh: '286 อายะฮฺ',
    badgeEn: '286 Ayahs',
    icon: Icons.auto_stories_rounded,
    meaningPlanMode: 'by_surah',
    startSurah: '2',
    targetSurah: '2',
  ),
  _GoalPreset(
    id: 'juz_amma_meaning',
    kind: 'meaning',
    titleTh: 'ศึกษาญุซอ์อัมมะฮฺ (ญุซอ์ที่ 30)',
    titleEn: 'Juz Amma Meaning (Juz 30)',
    descTh: 'เข้าใจความหมายของซูเราะฮฺสั้นที่ใช้ในละหมาด',
    descEn: 'Understand the short Surahs recited in daily prayers.',
    badgeTh: 'ญุซอ์ 30',
    badgeEn: 'Juz 30',
    icon: Icons.wb_sunny_outlined,
    meaningPlanMode: 'by_juz',
    startJuz: 30,
    targetJuz: 30,
  ),
  _GoalPreset(
    id: 'daily_habit_mulk',
    kind: 'meaning',
    titleTh: 'อ่านซูเราะฮฺอัลมุลก์ทุกคืน',
    titleEn: 'Surah Al-Mulk Nightly Habit',
    descTh: 'สร้างวินัยการอ่านอัลมุลก์ 30 อายะฮฺก่อนนอน',
    descEn: 'Build a nightly habit of reading 30 Ayahs of Al-Mulk.',
    badgeTh: '30 อายะฮฺ',
    badgeEn: '30 Ayahs',
    icon: Icons.shield_outlined,
    meaningPlanMode: 'by_surah',
    startSurah: '67',
    targetSurah: '67',
  ),
  _GoalPreset(
    id: 'mushaf_habit_2pages',
    kind: 'mushaf',
    titleTh: 'ฝึกอ่านมุศหัฟ 60 หน้าแรก',
    titleEn: 'First 60 Pages Mushaf Habit',
    descTh: 'อ่านมุศหัฟวันละ 2 หน้า ต่อเนื่อง 30 วัน (หน้า 1–60)',
    descEn: 'Read 2 Mushaf pages daily for 30 days (Pages 1–60).',
    badgeTh: '60 หน้า • 2 หน้า/วัน',
    badgeEn: '60 Pages • 2p/day',
    icon: Icons.bookmark_added_outlined,
    mushafPlanMode: 'page_range',
    startPage: 1,
    targetPage: 60,
  ),
  _GoalPreset(
    id: 'mushaf_juz_amma',
    kind: 'mushaf',
    titleTh: 'มุศหัฟญุซอ์ 30 (หน้า 582–604)',
    titleEn: 'Mushaf Juz 30 (Pages 582–604)',
    descTh: 'อ่านและทบทวนหน้ามุศหัฟเฉพาะญุซอ์อัมมา 23 หน้า',
    descEn: 'Read and review the 23 pages of Juz Amma in Mushaf.',
    badgeTh: '23 หน้า',
    badgeEn: '23 Pages',
    icon: Icons.stars_rounded,
    mushafPlanMode: 'juz_range',
    startJuz: 30,
    targetJuz: 30,
    startPage: 582,
    targetPage: 604,
  ),
];

class GoalsScreen extends StatefulWidget {
  final QuranRepository repository;
  final QuranFoundationRepository foundationRepository;
  final bool isEmbedded;

  const GoalsScreen({
    super.key,
    required this.repository,
    required this.foundationRepository,
    this.isEmbedded = false,
  });

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  GoalFilterTab _filterTab = GoalFilterTab.all;
  bool _isArchivedExpanded = false;
  Timer? _snackBarTimer;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>?
      _activeSnackBarController;
  ScaffoldMessengerState? _scaffoldMessenger;
  bool _isSyncingCloud = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_syncGoalsFromCloud());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scaffoldMessenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    _snackBarTimer?.cancel();
    _snackBarTimer = null;
    _dismissActiveSnackBar();
    super.dispose();
  }

  void _dismissActiveSnackBar() {
    try {
      _activeSnackBarController?.close();
    } catch (_) {}
    _activeSnackBarController = null;
  }

  void _showTimedSnackBar(
    String message, {
    String? actionLabel,
    Future<void> Function()? onAction,
    Duration duration = const Duration(seconds: 4),
  }) {
    if (!mounted) return;
    final messenger = _scaffoldMessenger ?? ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    _snackBarTimer?.cancel();
    _dismissActiveSnackBar();
    messenger.clearSnackBars();

    final controller = messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: duration,
        behavior: SnackBarBehavior.floating,
        dismissDirection: DismissDirection.horizontal,
        showCloseIcon: true,
        action: actionLabel != null && onAction != null
            ? SnackBarAction(
                label: actionLabel,
                onPressed: () {
                  _snackBarTimer?.cancel();
                  _activeSnackBarController = null;
                  unawaited(onAction());
                },
              )
            : null,
      ),
    );
    _activeSnackBarController = controller;
    _snackBarTimer = Timer(duration, () {
      if (_activeSnackBarController == controller) {
        _dismissActiveSnackBar();
      }
    });
    controller.closed.then((_) {
      if (_activeSnackBarController == controller) {
        _snackBarTimer?.cancel();
        _activeSnackBarController = null;
      }
    });
  }

  Future<void> _syncGoalsFromCloud() async {
    if (_isSyncingCloud) return;
    String? userId;
    try {
      userId = Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return;
    }
    if (userId == null) return;

    _isSyncingCloud = true;
    try {
      final readingProv = context.read<LocalReadingProvider>();
      final mushafProv = context.read<MushafReadingProvider>();
      await Future.wait([
        readingProv.reconcileProfilesOnBoot(userId),
        mushafProv.syncWithSupabase(userId),
      ]);
    } catch (e) {
      debugPrint('Error syncing goals from cloud: $e');
    } finally {
      _isSyncingCloud = false;
    }
  }

  String _formatGoalActionError(Object error, bool isThai) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('active reading profiles') ||
        msg.contains('active mushaf profiles')) {
      return isThai
          ? 'สร้างเป้าหมายที่กำลังอ่านได้สูงสุด 10 รายการพร้อมกัน'
          : 'You can have at most 10 active goals at a time.';
    }
    return isThai ? 'เกิดข้อผิดพลาด กรุณาลองใหม่อีกครั้ง' : 'Something went wrong. Please try again.';
  }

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

  static const List<int> _mushafJuzStarts = [
    1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
    201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
    402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
  ];

  VerseRef _juzStartRef(int juz) {
    final s = _juzStarts[(juz - 1).clamp(0, _juzStarts.length - 1)];
    return toVerseRef(s[0], s[1]);
  }

  VerseRef _juzEndRef(int juz) {
    if (juz >= _juzStarts.length) {
      final lastCount = widget.repository.getSurahVerses('114').length;
      return toVerseRef(114, lastCount > 0 ? lastCount : 6);
    }
    final nextStart = _juzStarts[juz];
    var surah = nextStart[0];
    var ayah = nextStart[1] - 1;
    if (ayah < 1) {
      surah -= 1;
      final c = widget.repository.getSurahVerses(surah.toString()).length;
      ayah = c > 0 ? c : 1;
    }
    return toVerseRef(surah, ayah);
  }

  int _mushafJuzStartPage(int juz) {
    return _mushafJuzStarts[(juz - 1).clamp(0, _mushafJuzStarts.length - 1)];
  }

  int _mushafJuzEndPage(int juz, int maxPages) {
    if (juz >= 30) return maxPages;
    return (_mushafJuzStartPage(juz + 1) - 1).clamp(1, maxPages);
  }

  int _surahStartPage(int surah) {
    return getMedinaMushafPageNumber(surah.clamp(1, 114), 1);
  }

  int _surahEndPage(int surah, int maxPages) {
    if (surah >= 114) return maxPages;
    return (_surahStartPage(surah + 1) - 1).clamp(1, maxPages);
  }

  int _inferMushafJuzForPage(int pageNumber) {
    for (int i = _mushafJuzStarts.length - 1; i >= 0; i--) {
      if (pageNumber >= _mushafJuzStarts[i]) {
        return i + 1;
      }
    }
    return 1;
  }

  int _inferMushafSurahForPage(int pageNumber) {
    for (int s = 114; s >= 1; s--) {
      if (pageNumber >= _surahStartPage(s)) {
        return s;
      }
    }
    return 1;
  }

  ({int done, int total, int percent}) _calculateMeaningProgress(
    LocalReadingProfile profile,
  ) {
    final startIdx = absoluteVerseIndex(profile.start);
    final endIdx = profile.target != null
        ? absoluteVerseIndex(profile.target!)
        : 6236;
    final currIdx = profile.furthestUnreadIndex;
    final total = (endIdx - startIdx + 1).clamp(1, 6236);
    final done = (currIdx - startIdx + 1).clamp(0, total);
    final percent = ((done / total) * 100).round().clamp(0, 100);
    return (done: done, total: total, percent: percent);
  }

  ({int done, int total, int percent}) _calculateMushafProgress(
    MushafProfile profile, {
    MushafReadingProvider? mushafProv,
  }) {
    final displayMushafId = mushafProv != null &&
            visibleMushafTypeIds.contains(profile.mushafId)
        ? mushafProv.displayMushafId
        : profile.mushafId;
    final maxPages = getPagesCountForMushaf(displayMushafId);
    final mapped = mushafProv != null
        ? mushafProv.displayPagesForProfile(
            profile,
            overrideDisplayMushafId: displayMushafId,
          )
        : (
            startPage: profile.startPage,
            targetPage: profile.targetPage,
            currentPage: profile.currentPage,
            lastViewedPage: profile.lastViewedPage,
          );
    final total = (mapped.targetPage - mapped.startPage + 1).clamp(1, maxPages);
    final done = (mapped.currentPage - mapped.startPage + 1).clamp(
      0,
      total,
    );
    final percent = ((done / total) * 100).round().clamp(0, 100);
    return (done: done, total: total, percent: percent);
  }

  Future<void> _openMeaningGoal(LocalReadingProfile profile) async {
    final readingProv = context.read<LocalReadingProvider>();
    await readingProv.setActiveProfile(profile.id);
    if (!mounted) return;
    final resume = profile.furthestUnread;
    final verses = widget.repository.getSurahVerses(resume.surahId);
    int vIdx = verses.indexWhere((v) => v.id == resume.verseId);
    if (vIdx == -1) vIdx = 0;

    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReadingScreen(
          repository: widget.repository,
          initialSurah: resume.surahId,
          initialVerseIndex: vIdx,
          initialVerseId: resume.verseId,
        ),
      ),
    );
    if (!mounted || result is! Map) return;
    final resultSurahId = result['surahId']?.toString();
    final resultVerseId = result['verseId']?.toString();
    if (resultSurahId != null && resultVerseId != null) {
      final resultProfileId = result['profileId']?.toString();
      var resolvedProfile = resultProfileId != null
          ? readingProv.profileById(resultProfileId)
          : null;
      if (resolvedProfile == null || isFreeReadProfile(resolvedProfile)) {
        resolvedProfile = readingProv.profileById(profile.id);
      }
      await readingProv.addRecentReading(
        verse: toVerseRef(resultSurahId, resultVerseId),
        profileId: resolvedProfile?.id,
      );
      if (mounted) {
        setState(() {});
      }
    }
  }

  Future<void> _openMushafGoal(MushafProfile profile, {int? page}) async {
    final mushafProv = context.read<MushafReadingProvider>();
    await mushafProv.setActiveProfile(profile.id);
    if (!mounted) return;
    final displayMushafId = visibleMushafTypeIds.contains(profile.mushafId)
        ? mushafProv.displayMushafId
        : profile.mushafId;
    final mapped = mushafProv.displayPagesForProfile(
      profile,
      overrideDisplayMushafId: displayMushafId,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MushafReaderScreen(
          quranRepository: widget.repository,
          foundationRepository: widget.foundationRepository,
          profileId: profile.id,
          initialPage: page ?? mapped.lastViewedPage,
        ),
      ),
    );
  }

  Future<void> _showUnifiedGoalModal({
    String initialKind = 'meaning',
    _GoalPreset? initialPreset,
    LocalReadingProfile? editingMeaningProfile,
    MushafProfile? editingMushafProfile,
  }) async {
    final isThai = context.read<SettingsProvider>().languageCode == 'th';
    final supabaseProv = context.read<SupabaseProvider>();
    if (!supabaseProv.isLoggedIn) {
      final loggedIn = await AuthRequiredDialog.show(
        context,
        featureName: isThai ? 'เป้าหมายการอ่าน' : 'Reading Goals',
        reason: isThai
            ? 'การสร้างและติดตามเป้าหมายการอ่านจำเป็นต้องเข้าสู่ระบบ เพื่อบันทึกความคืบหน้าบนคลาวด์'
            : 'Creating and tracking reading goals requires signing in to save your progress in the cloud.',
      );
      if (!loggedIn || !mounted) return;
    }

    final readingProv = context.read<LocalReadingProvider>();
    final mushafProv = context.read<MushafReadingProvider>();
    final displayMushafId = mushafProv.displayMushafId;
    final displayTotalPages = getPagesCountForMushaf(displayMushafId);

    String selectedKind = editingMushafProfile != null
        ? 'mushaf'
        : editingMeaningProfile != null
            ? 'meaning'
            : (initialPreset?.kind ?? initialKind);

    String? selectedPresetId = initialPreset?.id;

    final nameController = TextEditingController(
      text: editingMeaningProfile?.name ??
          editingMushafProfile?.name ??
          (initialPreset != null
              ? initialPreset.resolvedTitle(isThai, displayMushafId)
              : ''),
    );

    // Meaning fields
    String meaningPlanMode = editingMeaningProfile?.planMode ??
        initialPreset?.meaningPlanMode ??
        'by_juz';
    if (!['by_juz', 'by_surah', 'by_ayat', 'custom'].contains(meaningPlanMode)) {
      meaningPlanMode = 'by_juz';
    }
    int meaningStartJuz =
        editingMeaningProfile?.startJuz ?? initialPreset?.startJuz ?? 1;
    int meaningTargetJuz =
        editingMeaningProfile?.targetJuz ?? initialPreset?.targetJuz ?? 30;
    String meaningStartSurah = editingMeaningProfile?.start.surahId ??
        initialPreset?.startSurah ??
        '1';
    String meaningStartVerse = editingMeaningProfile?.start.verseId ?? '1';
    String meaningTargetSurah = editingMeaningProfile?.target?.surahId ??
        initialPreset?.targetSurah ??
        '114';
    String meaningTargetVerse = editingMeaningProfile?.target?.verseId ?? '6';
    int meaningAyatCount = 50;

    // Custom Mushaf goals are stored canonically in 1405H (mushafId = 2) and
    // mapped dynamically at read time to the device's active Mushaf edition.
    final int mushafId = editingMushafProfile?.mushafId ?? 2;
    final int maxPages = mushafTypeById(mushafId).pageCount;
    String mushafPlanMode = switch (editingMushafProfile?.planMode ??
        initialPreset?.mushafPlanMode) {
      'by_juz' || 'juz_range' => 'juz_range',
      'by_surah' || 'surah_range' => 'surah_range',
      'page_range' when editingMushafProfile != null || initialPreset != null =>
        'page_range',
      _ => 'juz_range',
    };
    int mushafStartPage =
        editingMushafProfile?.startPage ?? initialPreset?.startPage ?? 1;
    int mushafTargetPage = editingMushafProfile?.targetPage ??
        initialPreset?.targetPage ??
        maxPages;
    int mushafStartJuz = editingMushafProfile != null
        ? _inferMushafJuzForPage(editingMushafProfile.startPage)
        : (initialPreset?.startJuz ?? 1);
    int mushafTargetJuz = editingMushafProfile != null
        ? _inferMushafJuzForPage(editingMushafProfile.targetPage)
        : (initialPreset?.targetJuz ?? 30);
    String mushafStartSurah = editingMushafProfile != null
        ? _inferMushafSurahForPage(editingMushafProfile.startPage).toString()
        : (initialPreset?.startSurah ?? '1');
    String mushafTargetSurah = editingMushafProfile != null
        ? _inferMushafSurahForPage(editingMushafProfile.targetPage).toString()
        : (initialPreset?.targetSurah ?? '114');

    String? formError;
    bool isSaving = false;
    final bool initialEditing =
        editingMeaningProfile != null || editingMushafProfile != null;
    bool showCustomScope = initialEditing || initialPreset == null;

    void applyPreset(_GoalPreset preset, StateSetter setModalState) {
      setModalState(() {
        selectedPresetId = preset.id;
        selectedKind = preset.kind;
        nameController.text = preset.resolvedTitle(isThai, displayMushafId);
        formError = null;
        showCustomScope = false;
        if (preset.kind == 'meaning') {
          meaningPlanMode = preset.meaningPlanMode ?? 'by_juz';
          if (preset.startJuz != null) meaningStartJuz = preset.startJuz!;
          if (preset.targetJuz != null) meaningTargetJuz = preset.targetJuz!;
          if (preset.startSurah != null) meaningStartSurah = preset.startSurah!;
          if (preset.targetSurah != null) {
            meaningTargetSurah = preset.targetSurah!;
          }
        } else {
          mushafPlanMode = preset.mushafPlanMode ?? 'juz_range';
          if (preset.startPage != null) mushafStartPage = preset.startPage!;
          if (preset.targetPage != null) mushafTargetPage = preset.targetPage!;
          if (preset.startJuz != null) mushafStartJuz = preset.startJuz!;
          if (preset.targetJuz != null) mushafTargetJuz = preset.targetJuz!;
          if (preset.startSurah != null) mushafStartSurah = preset.startSurah!;
          if (preset.targetSurah != null) {
            mushafTargetSurah = preset.targetSurah!;
          }
        }
      });
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final colorScheme = Theme.of(context).colorScheme;
            final colors = context.read<SettingsProvider>().getAppColors();
            final isEditing =
                editingMeaningProfile != null || editingMushafProfile != null;
            final activeAccent = selectedKind == 'meaning'
                ? colorScheme.primary
                : const Color(0xFF8A6530);

            final currentKindPresets = _goalPresets
                .where((p) => p.kind == selectedKind)
                .toList();

            String formatScopeSummary() {
              if (selectedKind == 'meaning') {
                return switch (meaningPlanMode) {
                  'by_juz' => isThai
                      ? 'ญุซอ์ $meaningStartJuz – $meaningTargetJuz'
                      : 'Juz $meaningStartJuz – $meaningTargetJuz',
                  'by_surah' =>
                    '${widget.repository.getSurahName(meaningStartSurah)} – ${widget.repository.getSurahName(meaningTargetSurah)}',
                  'by_ayat' =>
                    '${widget.repository.getSurahName(meaningStartSurah)}:$meaningStartVerse (+$meaningAyatCount)',
                  _ =>
                    '${widget.repository.getSurahName(meaningStartSurah)}:$meaningStartVerse – ${widget.repository.getSurahName(meaningTargetSurah)}:$meaningTargetVerse',
                };
              }
              if (mushafPlanMode == 'juz_range') {
                return isThai
                    ? 'ญุซอ์ $mushafStartJuz – $mushafTargetJuz'
                    : 'Juz $mushafStartJuz – $mushafTargetJuz';
              }
              if (mushafPlanMode == 'surah_range') {
                return '${widget.repository.getSurahName(mushafStartSurah)} – ${widget.repository.getSurahName(mushafTargetSurah)}';
              }
              final displayRange = resolveMushafGoalDisplayRange(
                mushafStartPage,
                mushafTargetPage,
                activeMushafId: displayMushafId,
              );
              return isThai
                  ? 'หน้า ${displayRange.startPage} – ${displayRange.targetPage}'
                  : 'Pages ${displayRange.startPage} – ${displayRange.targetPage}';
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Header
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isEditing
                                ? (isThai
                                      ? 'แก้ไขเป้าหมายการอ่าน'
                                      : 'Edit Reading Goal')
                                : (isThai
                                      ? 'ตั้งเป้าหมายการอ่านใหม่'
                                      : 'Set New Reading Goal'),
                            style: GoogleFonts.notoSansThai(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(modalContext),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Mode Selector (Meaning vs Mushaf)
                    if (!isEditing) ...[
                      Text(
                        isThai ? 'รูปแบบการอ่าน' : 'Reading Mode',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Material(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: colors.borderSoft),
                          ),
                          child: Row(
                            children: [
                              for (final option in [
                                (
                                  'meaning',
                                  Icons.menu_book_rounded,
                                  isThai ? 'ฉบับแปลความหมาย' : 'Meaning',
                                  colorScheme.primary,
                                ),
                                (
                                  'mushaf',
                                  Icons.import_contacts_rounded,
                                  isThai
                                      ? 'มุศหัฟ $displayTotalPages หน้า'
                                      : 'Mushaf ${displayTotalPages}p',
                                  const Color(0xFF8A6530),
                                ),
                              ])
                                Expanded(
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => setModalState(() {
                                      selectedKind = option.$1;
                                      selectedPresetId = null;
                                      showCustomScope = true;
                                      formError = null;
                                    }),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 160),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 10,
                                        horizontal: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selectedKind == option.$1
                                            ? option.$4
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            option.$2,
                                            size: 16,
                                            color: selectedKind == option.$1
                                                ? Colors.white
                                                : colorScheme.onSurfaceVariant,
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              option.$3,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.notoSansThai(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: selectedKind == option.$1
                                                    ? Colors.white
                                                    : colorScheme
                                                          .onSurfaceVariant,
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
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Recommended Presets
                      Text(
                        isThai ? 'แผนแนะนำ' : 'Recommended Presets',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 64,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: currentKindPresets.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final preset = currentKindPresets[index];
                            final isSelected = selectedPresetId == preset.id;
                            return Material(
                              color: isSelected
                                  ? activeAccent.withValues(alpha: 0.08)
                                  : colors.surfaceMuted,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                onTap: () => applyPreset(preset, setModalState),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  width: 210,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isSelected
                                          ? activeAccent
                                          : colors.borderSoft,
                                      width: isSelected ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            preset.icon,
                                            size: 15,
                                            color: activeAccent,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              preset.resolvedTitle(
                                                isThai,
                                                displayMushafId,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.notoSansThai(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: colorScheme.onSurface,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        preset.resolvedBadge(
                                          isThai,
                                          displayMushafId,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.notoSansThai(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: activeAccent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Goal Name
                    Text(
                      isThai ? 'ชื่อเป้าหมาย' : 'Goal Name',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: nameController,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        hintText: selectedKind == 'meaning'
                            ? (isThai
                                  ? 'เช่น ค็อตม์เดือนรอมฎอน, อ่านซูเราะฮฺยาว'
                                  : 'e.g. Ramadan Khatam')
                            : (isThai
                                  ? 'เช่น ค็อตม์มุศหัฟ $displayTotalPages หน้า'
                                  : 'e.g. $displayTotalPages Pages Khatam'),
                        filled: true,
                        fillColor: colors.surfaceMuted,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: colors.borderSoft),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(color: colors.borderSoft),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(
                            color: activeAccent,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Scope & Range Settings (collapsed when preset is selected)
                    if (!showCustomScope)
                      Material(
                        color: colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          onTap: () => setModalState(() {
                            showCustomScope = true;
                            if (!isEditing && mushafPlanMode == 'page_range') {
                              mushafPlanMode = 'juz_range';
                            }
                          }),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: colors.borderSoft),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 16,
                                  color: activeAccent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${isThai ? 'ขอบเขต' : 'Range'}: ${formatScopeSummary()}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isThai ? 'ปรับเอง' : 'Edit',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: activeAccent,
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: activeAccent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else ...[
                      Divider(height: 1, color: colors.borderSoft),
                      const SizedBox(height: 14),
                      selectedKind == 'meaning'
                          ? _buildMeaningScopeControls(
                              isThai: isThai,
                              colorScheme: colorScheme,
                              activeAccent: activeAccent,
                              meaningPlanMode: meaningPlanMode,
                              meaningStartJuz: meaningStartJuz,
                              meaningTargetJuz: meaningTargetJuz,
                              meaningStartSurah: meaningStartSurah,
                              meaningStartVerse: meaningStartVerse,
                              meaningTargetSurah: meaningTargetSurah,
                              meaningTargetVerse: meaningTargetVerse,
                              meaningAyatCount: meaningAyatCount,
                              onModeChanged: (mode) => setModalState(() {
                                meaningPlanMode = mode;
                                formError = null;
                              }),
                              onStartJuzChanged: (v) => setModalState(() {
                                meaningStartJuz = v;
                                if (meaningTargetJuz < v) meaningTargetJuz = v;
                              }),
                              onTargetJuzChanged: (v) => setModalState(() {
                                meaningTargetJuz = v;
                              }),
                              onStartSurahChanged: (v) => setModalState(() {
                                meaningStartSurah = v;
                                meaningStartVerse = '1';
                                if (int.parse(meaningTargetSurah) <
                                    int.parse(v)) {
                                  meaningTargetSurah = v;
                                }
                              }),
                              onStartVerseChanged: (v) => setModalState(() {
                                meaningStartVerse = v;
                              }),
                              onTargetSurahChanged: (v) => setModalState(() {
                                meaningTargetSurah = v;
                                final maxV = widget.repository
                                    .getSurahVerses(v)
                                    .length;
                                meaningTargetVerse =
                                    (maxV > 0 ? maxV : 1).toString();
                              }),
                              onTargetVerseChanged: (v) => setModalState(() {
                                meaningTargetVerse = v;
                              }),
                              onAyatCountChanged: (v) => setModalState(() {
                                meaningAyatCount = v;
                              }),
                            )
                          : _buildMushafScopeControls(
                              isThai: isThai,
                              colorScheme: colorScheme,
                              activeAccent: activeAccent,
                              maxPages: maxPages,
                              allowLegacyPageRange:
                                  isEditing && mushafPlanMode == 'page_range',
                              mushafPlanMode: mushafPlanMode,
                              mushafStartPage: mushafStartPage,
                              mushafTargetPage: mushafTargetPage,
                              mushafStartJuz: mushafStartJuz,
                              mushafTargetJuz: mushafTargetJuz,
                              mushafStartSurah: mushafStartSurah,
                              mushafTargetSurah: mushafTargetSurah,
                              onModeChanged: (mode) => setModalState(() {
                                mushafPlanMode = mode;
                                formError = null;
                              }),
                              onStartPageChanged: (v) => setModalState(() {
                                mushafStartPage = v;
                                if (mushafTargetPage < v) mushafTargetPage = v;
                              }),
                              onTargetPageChanged: (v) => setModalState(() {
                                mushafTargetPage = v;
                              }),
                              onStartJuzChanged: (v) => setModalState(() {
                                mushafStartJuz = v;
                                if (mushafTargetJuz < v) mushafTargetJuz = v;
                              }),
                              onTargetJuzChanged: (v) => setModalState(() {
                                mushafTargetJuz = v;
                              }),
                              onStartSurahChanged: (v) => setModalState(() {
                                mushafStartSurah = v;
                                if (int.parse(mushafTargetSurah) <
                                    int.parse(v)) {
                                  mushafTargetSurah = v;
                                }
                              }),
                              onTargetSurahChanged: (v) => setModalState(() {
                                mushafTargetSurah = v;
                              }),
                            ),
                    ],

                    if (formError != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          formError!,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: isSaving
                                ? null
                                : () => Navigator.pop(modalContext),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: Text(
                              isThai ? 'ยกเลิก' : 'Cancel',
                              style: GoogleFonts.notoSansThai(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: FilledButton(
                            onPressed: isSaving
                                ? null
                                : () async {
                                    final name = nameController.text.trim();
                                    if (name.isEmpty) {
                                      setModalState(() {
                                        formError = isThai
                                            ? 'กรุณาระบุชื่อเป้าหมาย'
                                            : 'Please enter a goal name';
                                      });
                                      return;
                                    }

                                    setModalState(() {
                                      isSaving = true;
                                      formError = null;
                                    });

                                    try {
                                      if (selectedKind == 'meaning') {
                                        late VerseRef startRef;
                                        late VerseRef targetRef;
                                        if (meaningPlanMode == 'by_juz') {
                                          startRef =
                                              _juzStartRef(meaningStartJuz);
                                          targetRef =
                                              _juzEndRef(meaningTargetJuz);
                                        } else if (meaningPlanMode ==
                                            'by_surah') {
                                          startRef = toVerseRef(
                                            meaningStartSurah,
                                            1,
                                          );
                                          final endCount = widget.repository
                                              .getSurahVerses(
                                                meaningTargetSurah,
                                              )
                                              .length;
                                          targetRef = toVerseRef(
                                            meaningTargetSurah,
                                            endCount > 0 ? endCount : 1,
                                          );
                                        } else if (meaningPlanMode ==
                                            'by_ayat') {
                                          startRef = toVerseRef(
                                            meaningStartSurah,
                                            meaningStartVerse,
                                          );
                                          final startIdx =
                                              absoluteVerseIndex(startRef);
                                          final endIdx = (startIdx +
                                                  meaningAyatCount -
                                                  1)
                                              .clamp(startIdx, 6236);
                                          targetRef =
                                              verseRefFromAbsoluteIndex(endIdx);
                                        } else {
                                          startRef = toVerseRef(
                                            meaningStartSurah,
                                            meaningStartVerse,
                                          );
                                          targetRef = toVerseRef(
                                            meaningTargetSurah,
                                            meaningTargetVerse,
                                          );
                                        }

                                        if (absoluteVerseIndex(targetRef) <
                                            absoluteVerseIndex(startRef)) {
                                          setModalState(() {
                                            isSaving = false;
                                            formError = isThai
                                                ? 'จุดสิ้นสุดต้องอยู่หลังจุดเริ่มต้น'
                                                : 'End verse must be after start verse.';
                                          });
                                          return;
                                        }

                                        if (editingMeaningProfile != null) {
                                          await readingProv.updateProfile(
                                            profileId:
                                                editingMeaningProfile.id,
                                            name: name,
                                            planMode: meaningPlanMode,
                                            startJuz:
                                                meaningPlanMode == 'by_juz'
                                                    ? meaningStartJuz
                                                    : null,
                                            targetJuz:
                                                meaningPlanMode == 'by_juz'
                                                    ? meaningTargetJuz
                                                    : null,
                                            start: startRef,
                                            target: targetRef,
                                          );
                                        } else {
                                          await readingProv.createProfile(
                                            name: name,
                                            planMode: meaningPlanMode,
                                            startJuz:
                                                meaningPlanMode == 'by_juz'
                                                    ? meaningStartJuz
                                                    : null,
                                            targetJuz:
                                                meaningPlanMode == 'by_juz'
                                                    ? meaningTargetJuz
                                                    : null,
                                            start: startRef,
                                            target: targetRef,
                                            context: context,
                                          );
                                        }
                                      } else {
                                        late int resolvedStart;
                                        late int resolvedTarget;
                                        late String storedPlanMode;
                                        if (mushafPlanMode == 'juz_range') {
                                          resolvedStart =
                                              _mushafJuzStartPage(mushafStartJuz);
                                          resolvedTarget = _mushafJuzEndPage(
                                            mushafTargetJuz,
                                            maxPages,
                                          );
                                          storedPlanMode = 'by_juz';
                                        } else if (mushafPlanMode ==
                                            'surah_range') {
                                          resolvedStart = _surahStartPage(
                                            int.parse(mushafStartSurah),
                                          );
                                          resolvedTarget = _surahEndPage(
                                            int.parse(mushafTargetSurah),
                                            maxPages,
                                          );
                                          storedPlanMode = 'by_surah';
                                        } else {
                                          resolvedStart = mushafStartPage.clamp(
                                            1,
                                            maxPages,
                                          );
                                          resolvedTarget = mushafTargetPage
                                              .clamp(resolvedStart, maxPages);
                                          storedPlanMode = 'page_range';
                                        }

                                        if (editingMushafProfile != null) {
                                          await mushafProv.updateProfileRange(
                                            profileId: editingMushafProfile.id,
                                            name: name,
                                            planMode: storedPlanMode,
                                            startPage: resolvedStart,
                                            targetPage: resolvedTarget,
                                          );
                                        } else {
                                          await mushafProv
                                              .createPageRangeProfile(
                                                name: name,
                                                mushafId: mushafId,
                                                startPage: resolvedStart,
                                                targetPage: resolvedTarget,
                                                planMode: storedPlanMode,
                                              );
                                        }
                                      }

                                      if (modalContext.mounted) {
                                        Navigator.pop(modalContext);
                                      }
                                    } catch (e) {
                                      if (!modalContext.mounted) return;
                                      setModalState(() {
                                        isSaving = false;
                                        formError = e.toString();
                                      });
                                    }
                                  },
                            style: FilledButton.styleFrom(
                              backgroundColor: activeAccent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: Text(
                              isSaving
                                  ? (isThai ? 'กำลังบันทึก...' : 'Saving...')
                                  : isEditing
                                      ? (isThai
                                            ? 'บันทึกการแก้ไข'
                                            : 'Save Changes')
                                      : (isThai
                                            ? 'สร้างเป้าหมายการอ่าน'
                                            : 'Create Reading Goal'),
                              style: GoogleFonts.notoSansThai(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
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

  Widget _buildMeaningScopeControls({
    required bool isThai,
    required ColorScheme colorScheme,
    required Color activeAccent,
    required String meaningPlanMode,
    required int meaningStartJuz,
    required int meaningTargetJuz,
    required String meaningStartSurah,
    required String meaningStartVerse,
    required String meaningTargetSurah,
    required String meaningTargetVerse,
    required int meaningAyatCount,
    required ValueChanged<String> onModeChanged,
    required ValueChanged<int> onStartJuzChanged,
    required ValueChanged<int> onTargetJuzChanged,
    required ValueChanged<String> onStartSurahChanged,
    required ValueChanged<String> onStartVerseChanged,
    required ValueChanged<String> onTargetSurahChanged,
    required ValueChanged<String> onTargetVerseChanged,
    required ValueChanged<int> onAyatCountChanged,
  }) {
    final modes = [
      ('by_juz', isThai ? 'ตามญุซอ์' : 'By Juz'),
      ('by_surah', isThai ? 'ตามซูเราะฮฺ' : 'By Surah'),
      ('by_ayat', isThai ? 'จำนวนอายะฮฺ' : 'By Ayahs'),
      ('custom', isThai ? 'กำหนดเอง' : 'Custom'),
    ];

    final startSurahMaxVerse = widget.repository
        .getSurahVerses(meaningStartSurah)
        .length
        .clamp(1, 286);
    final targetSurahMaxVerse = widget.repository
        .getSurahVerses(meaningTargetSurah)
        .length
        .clamp(1, 286);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isThai ? 'รูปแบบการคำนวณขอบเขต' : 'Range Calculation Method',
          style: GoogleFonts.notoSansThai(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: modes.map((m) {
            final isSelected = meaningPlanMode == m.$1;
            return ChoiceChip(
              label: Text(
                m.$2,
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? Colors.white : colorScheme.onSurface,
                ),
              ),
              selected: isSelected,
              selectedColor: activeAccent,
              onSelected: (_) => onModeChanged(m.$1),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        if (meaningPlanMode == 'by_juz')
          Row(
            children: [
              Expanded(
                child: _buildIntDropdown(
                  label: isThai ? 'ญุซอ์เริ่มต้น' : 'Start Juz',
                  value: meaningStartJuz,
                  min: 1,
                  max: 30,
                  itemLabel: (v) => isThai ? 'ญุซอ์ที่ $v' : 'Juz $v',
                  onChanged: onStartJuzChanged,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildIntDropdown(
                  label: isThai ? 'ญุซอ์เป้าหมาย' : 'Target Juz',
                  value: meaningTargetJuz.clamp(meaningStartJuz, 30),
                  min: meaningStartJuz,
                  max: 30,
                  itemLabel: (v) => isThai ? 'ญุซอ์ที่ $v' : 'Juz $v',
                  onChanged: onTargetJuzChanged,
                ),
              ),
            ],
          )
        else if (meaningPlanMode == 'by_surah')
          Column(
            children: [
              _buildSurahDropdown(
                label: isThai ? 'ซูเราะฮฺเริ่มต้น' : 'Start Surah',
                value: meaningStartSurah,
                minSurah: 1,
                onChanged: onStartSurahChanged,
              ),
              const SizedBox(height: 10),
              _buildSurahDropdown(
                label: isThai ? 'ซูเราะฮฺสิ้นสุด' : 'End Surah',
                value: meaningTargetSurah,
                minSurah: int.tryParse(meaningStartSurah) ?? 1,
                onChanged: onTargetSurahChanged,
              ),
            ],
          )
        else if (meaningPlanMode == 'by_ayat')
          Column(
            children: [
              _buildSurahDropdown(
                label: isThai ? 'ซูเราะฮฺเริ่มต้น' : 'Start Surah',
                value: meaningStartSurah,
                minSurah: 1,
                onChanged: onStartSurahChanged,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildIntDropdown(
                      label: isThai ? 'อายะฮฺเริ่มต้น' : 'Start Ayah',
                      value: (int.tryParse(meaningStartVerse) ?? 1).clamp(
                        1,
                        startSurahMaxVerse,
                      ),
                      min: 1,
                      max: startSurahMaxVerse,
                      itemLabel: (v) => '$v',
                      onChanged: (v) => onStartVerseChanged(v.toString()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildIntDropdown(
                      label: isThai ? 'จำนวนอายะฮฺ' : 'Ayah Count',
                      value: meaningAyatCount.clamp(1, 300),
                      min: 1,
                      max: 300,
                      itemLabel: (v) =>
                          isThai ? '$v อายะฮฺ' : '$v Ayahs',
                      onChanged: onAyatCountChanged,
                    ),
                  ),
                ],
              ),
            ],
          )
        else
          Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _buildSurahDropdown(
                      label: isThai ? 'ซูเราะฮฺเริ่มต้น' : 'Start Surah',
                      value: meaningStartSurah,
                      minSurah: 1,
                      onChanged: onStartSurahChanged,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildIntDropdown(
                      label: isThai ? 'อายะฮฺเริ่ม' : 'Start Ayah',
                      value: (int.tryParse(meaningStartVerse) ?? 1).clamp(
                        1,
                        startSurahMaxVerse,
                      ),
                      min: 1,
                      max: startSurahMaxVerse,
                      itemLabel: (v) => '$v',
                      onChanged: (v) => onStartVerseChanged(v.toString()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _buildSurahDropdown(
                      label: isThai ? 'ซูเราะฮฺสิ้นสุด' : 'End Surah',
                      value: meaningTargetSurah,
                      minSurah: int.tryParse(meaningStartSurah) ?? 1,
                      onChanged: onTargetSurahChanged,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildIntDropdown(
                      label: isThai ? 'อายะฮฺสิ้นสุด' : 'End Ayah',
                      value: (int.tryParse(meaningTargetVerse) ?? 1).clamp(
                        1,
                        targetSurahMaxVerse,
                      ),
                      min: 1,
                      max: targetSurahMaxVerse,
                      itemLabel: (v) => '$v',
                      onChanged: (v) => onTargetVerseChanged(v.toString()),
                    ),
                  ),
                ],
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildMushafScopeControls({
    required bool isThai,
    required ColorScheme colorScheme,
    required Color activeAccent,
    required int maxPages,
    required bool allowLegacyPageRange,
    required String mushafPlanMode,
    required int mushafStartPage,
    required int mushafTargetPage,
    required int mushafStartJuz,
    required int mushafTargetJuz,
    required String mushafStartSurah,
    required String mushafTargetSurah,
    required ValueChanged<String> onModeChanged,
    required ValueChanged<int> onStartPageChanged,
    required ValueChanged<int> onTargetPageChanged,
    required ValueChanged<int> onStartJuzChanged,
    required ValueChanged<int> onTargetJuzChanged,
    required ValueChanged<String> onStartSurahChanged,
    required ValueChanged<String> onTargetSurahChanged,
  }) {
    final modes = [
      if (allowLegacyPageRange)
        ('page_range', isThai ? 'ช่วงหน้า (เดิม)' : 'Page Range (Legacy)'),
      ('juz_range', isThai ? 'ตามญุซอ์' : 'By Juz'),
      ('surah_range', isThai ? 'ตามซูเราะฮฺ' : 'By Surah'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isThai
              ? 'รูปแบบการคำนวณหน้ามุศหัฟ'
              : 'Mushaf Range Calculation',
          style: GoogleFonts.notoSansThai(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: modes.map((m) {
            final isSelected = mushafPlanMode == m.$1;
            return ChoiceChip(
              label: Text(
                m.$2,
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? Colors.white : colorScheme.onSurface,
                ),
              ),
              selected: isSelected,
              selectedColor: activeAccent,
              onSelected: (_) => onModeChanged(m.$1),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        if (mushafPlanMode == 'page_range')
          Row(
            children: [
              Expanded(
                child: _buildIntDropdown(
                  label: isThai ? 'หน้าเริ่มต้น' : 'Start Page',
                  value: mushafStartPage.clamp(1, maxPages),
                  min: 1,
                  max: maxPages,
                  itemLabel: (v) => isThai ? 'หน้า $v' : 'Page $v',
                  onChanged: onStartPageChanged,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildIntDropdown(
                  label: isThai ? 'หน้าสิ้นสุด' : 'End Page',
                  value: mushafTargetPage.clamp(mushafStartPage, maxPages),
                  min: mushafStartPage,
                  max: maxPages,
                  itemLabel: (v) => isThai ? 'หน้า $v' : 'Page $v',
                  onChanged: onTargetPageChanged,
                ),
              ),
            ],
          )
        else if (mushafPlanMode == 'juz_range')
          Row(
            children: [
              Expanded(
                child: _buildIntDropdown(
                  label: isThai ? 'ญุซอ์เริ่มต้น' : 'Start Juz',
                  value: mushafStartJuz,
                  min: 1,
                  max: 30,
                  itemLabel: (v) => isThai ? 'ญุซอ์ที่ $v' : 'Juz $v',
                  onChanged: onStartJuzChanged,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildIntDropdown(
                  label: isThai ? 'ญุซอ์เป้าหมาย' : 'Target Juz',
                  value: mushafTargetJuz.clamp(mushafStartJuz, 30),
                  min: mushafStartJuz,
                  max: 30,
                  itemLabel: (v) => isThai ? 'ญุซอ์ที่ $v' : 'Juz $v',
                  onChanged: onTargetJuzChanged,
                ),
              ),
            ],
          )
        else
          Column(
            children: [
              _buildSurahDropdown(
                label: isThai ? 'ซูเราะฮฺเริ่มต้น' : 'Start Surah',
                value: mushafStartSurah,
                minSurah: 1,
                onChanged: onStartSurahChanged,
              ),
              const SizedBox(height: 10),
              _buildSurahDropdown(
                label: isThai ? 'ซูเราะฮฺสิ้นสุด' : 'End Surah',
                value: mushafTargetSurah,
                minSurah: int.tryParse(mushafStartSurah) ?? 1,
                onChanged: onTargetSurahChanged,
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildIntDropdown({
    required String label,
    required int value,
    required int min,
    required int max,
    required String Function(int) itemLabel,
    required ValueChanged<int> onChanged,
  }) {
    final safeVal = value.clamp(min, max);
    return DropdownButtonFormField<int>(
      initialValue: safeVal,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      items: [
        for (int i = min; i <= max; i++)
          DropdownMenuItem(
            value: i,
            child: Text(
              itemLabel(i),
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.notoSansThai(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _buildSurahDropdown({
    required String label,
    required String value,
    required int minSurah,
    required ValueChanged<String> onChanged,
  }) {
    final parsed = (int.tryParse(value) ?? minSurah).clamp(minSurah, 114);
    return DropdownButtonFormField<String>(
      initialValue: parsed.toString(),
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      items: [
        for (int s = minSurah; s <= 114; s++)
          DropdownMenuItem(
            value: s.toString(),
            child: Text(
              widget.repository.getSurahName(s.toString()),
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.notoSansThai(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context);
    final readingProv = Provider.of<LocalReadingProvider>(context);
    final mushafProv = Provider.of<MushafReadingProvider>(context);
    final colorScheme = Theme.of(context).colorScheme;
    final colors = settings.getAppColors();
    final isThai = settings.languageCode == 'th';

    final meaningGoals = readingProv.activeProfiles
        .where((p) => !isFreeReadProfile(p) && !isShortcutProfile(p))
        .toList();
    final mushafGoals = mushafProv.activeCustomProfiles;

    final archivedMeaning = readingProv.archivedProfiles
        .where((p) => !isShortcutProfile(p))
        .toList();
    final archivedMushaf = mushafProv.archivedCustomProfiles;

    final totalActive = meaningGoals.length + mushafGoals.length;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: widget.isEmbedded
          ? null
          : AppBar(
              backgroundColor: colors.background,
              foregroundColor: colorScheme.onSurface,
              elevation: 0,
              scrolledUnderElevation: 0,
              title: Text(
                isThai ? 'เป้าหมายการอ่าน' : 'Reading Goals',
                style: GoogleFonts.notoSansThai(
                  fontWeight: FontWeight.w700,
                  fontSize: 19,
                ),
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FilledButton.icon(
                    onPressed: () => _showUnifiedGoalModal(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(
                      isThai ? 'ตั้งเป้าหมายใหม่' : 'New Goal',
                      style: GoogleFonts.notoSansThai(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
      body: RefreshIndicator(
        onRefresh: _syncGoalsFromCloud,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // Header Section (when embedded as a tab)
                if (widget.isEmbedded) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isThai
                                  ? 'การวางแผนและติดตามการอ่าน'
                                  : 'READING GOALS & PLANS',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isThai
                                  ? 'เป้าหมายการอ่านอัลกุรอาน'
                                  : 'Quran Reading Goals',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _showUnifiedGoalModal(),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          isThai ? 'ตั้งเป้าหมายใหม่' : 'New Goal',
                          style: GoogleFonts.notoSansThai(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],

                // Guest Info Banner (if not logged in)
                if (!context.watch<SupabaseProvider>().isLoggedIn)
                  _buildGuestGoalBanner(
                    isThai: isThai,
                    colorScheme: colorScheme,
                    colors: colors,
                  ),

                // 1. แม่แบบเป้าหมายยอดนิยม (Presets Strip)
                _buildPresetsStripCard(
                  isThai: isThai,
                  colorScheme: colorScheme,
                  colors: colors,
                ),
                const SizedBox(height: 20),

                // 6. Filter Tabs (All / Meaning / Mushaf)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    border: Border.all(color: colors.borderSoft),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _FilterTabPill(
                          label: isThai
                              ? 'ทั้งหมด ($totalActive)'
                              : 'All ($totalActive)',
                          isSelected: _filterTab == GoalFilterTab.all,
                          activeColor: colorScheme.primary,
                          onTap: () =>
                              setState(() => _filterTab = GoalFilterTab.all),
                        ),
                      ),
                      Expanded(
                        child: _FilterTabPill(
                          label: isThai
                              ? 'ความหมาย (${meaningGoals.length}/$maxActiveReadingProfiles)'
                              : 'Meaning (${meaningGoals.length}/$maxActiveReadingProfiles)',
                          isSelected: _filterTab == GoalFilterTab.meaning,
                          activeColor: colorScheme.primary,
                          onTap: () => setState(
                            () => _filterTab = GoalFilterTab.meaning,
                          ),
                        ),
                      ),
                      Expanded(
                        child: _FilterTabPill(
                          label: isThai
                              ? 'มุศหัฟ (${mushafGoals.length}/$maxActiveMushafProfiles)'
                              : 'Mushaf (${mushafGoals.length}/$maxActiveMushafProfiles)',
                          isSelected: _filterTab == GoalFilterTab.mushaf,
                          activeColor: const Color(0xFF8A6530),
                          onTap: () =>
                              setState(() => _filterTab = GoalFilterTab.mushaf),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // 7. Meaning Goals Section
                if (_filterTab == GoalFilterTab.all ||
                    _filterTab == GoalFilterTab.meaning) ...[
                  _buildSectionHeader(
                    icon: Icons.menu_book_rounded,
                    accentColor: colorScheme.primary,
                    title: isThai
                        ? 'เป้าหมายโหมดแปลความหมาย'
                        : 'Meaning Reading Goals',
                    countLabel: isThai
                        ? '${meaningGoals.length}/$maxActiveReadingProfiles เป้าหมาย'
                        : '${meaningGoals.length}/$maxActiveReadingProfiles active',
                    colorScheme: colorScheme,
                  ),
                  const SizedBox(height: 12),
                  if (meaningGoals.isEmpty)
                    _buildEmptyGoalCard(
                      isThai: isThai,
                      isMeaning: true,
                      colorScheme: colorScheme,
                      colors: colors,
                      onAddTap: () => _showUnifiedGoalModal(
                        initialKind: 'meaning',
                        initialPreset: _goalPresets.first,
                      ),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: colors.borderSoft),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: meaningGoals.length,
                        separatorBuilder: (c, i) => Divider(
                          height: 1,
                          thickness: 1,
                          color: colors.borderSoft,
                        ),
                        itemBuilder: (context, idx) {
                          final profile = meaningGoals[idx];
                          return _buildMeaningGoalRow(
                            profile: profile,
                            isActive:
                                readingProv.primaryGoal?.id == profile.id,
                            isThai: isThai,
                            colorScheme: colorScheme,
                            colors: colors,
                            readingProv: readingProv,
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 16),
                ],

                // 8. Mushaf Goals Section
                if (_filterTab == GoalFilterTab.all ||
                    _filterTab == GoalFilterTab.mushaf) ...[
                  _buildSectionHeader(
                    icon: Icons.import_contacts_rounded,
                    accentColor: const Color(0xFF8A6530),
                    title: isThai
                        ? 'เป้าหมายโหมดมุศหัฟ ${getPagesCountForMushaf(mushafProv.displayMushafId)} หน้า'
                        : 'Mushaf Reading Goals',
                    countLabel: isThai
                        ? '${mushafGoals.length}/$maxActiveMushafProfiles เป้าหมาย'
                        : '${mushafGoals.length}/$maxActiveMushafProfiles active',
                    colorScheme: colorScheme,
                  ),
                  const SizedBox(height: 12),
                  if (mushafGoals.isEmpty)
                    _buildEmptyGoalCard(
                      isThai: isThai,
                      isMeaning: false,
                      displayTotalPages:
                          getPagesCountForMushaf(mushafProv.displayMushafId),
                      colorScheme: colorScheme,
                      colors: colors,
                      onAddTap: () => _showUnifiedGoalModal(
                        initialKind: 'mushaf',
                        initialPreset: _goalPresets[1],
                      ),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(AppTheme.radius),
                        border: Border.all(color: colors.borderSoft),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: mushafGoals.length,
                        separatorBuilder: (c, i) => Divider(
                          height: 1,
                          thickness: 1,
                          color: colors.borderSoft,
                        ),
                        itemBuilder: (context, idx) {
                          final profile = mushafGoals[idx];
                          return _buildMushafGoalRow(
                            profile: profile,
                            isThai: isThai,
                            colorScheme: colorScheme,
                            colors: colors,
                            mushafProv: mushafProv,
                          );
                        },
                      ),
                    ),
                ],

                // 9. Archived Goals Drawer (collapsed by default)
                if (archivedMeaning.isNotEmpty ||
                    archivedMushaf.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _buildArchivedGoalsCard(
                    archivedMeaning: archivedMeaning,
                    archivedMushaf: archivedMushaf,
                    readingProv: readingProv,
                    mushafProv: mushafProv,
                    isThai: isThai,
                    colorScheme: colorScheme,
                    colors: colors,
                  ),
                ],
              ]),
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required Color accentColor,
    required String title,
    required String countLabel,
    required ColorScheme colorScheme,
  }) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 15, color: accentColor),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.notoSansThai(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            countLabel,
            style: GoogleFonts.notoSansThai(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyGoalCard({
    required bool isThai,
    required bool isMeaning,
    int displayTotalPages = 604,
    required ColorScheme colorScheme,
    required AppThemeColors colors,
    required VoidCallback onAddTap,
  }) {
    final accent = isMeaning ? colorScheme.primary : const Color(0xFF8A6530);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isMeaning
                  ? Icons.menu_book_rounded
                  : Icons.import_contacts_rounded,
              color: accent,
              size: 22,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            isMeaning
                ? (isThai
                      ? 'ยังไม่มีเป้าหมายโหมดแปลความหมาย'
                      : 'No Meaning reading goals yet')
                : (isThai
                      ? 'ยังไม่มีเป้าหมายโหมดมุศหัฟ $displayTotalPages หน้า'
                      : 'No Mushaf reading goals yet'),
            style: GoogleFonts.notoSansThai(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isMeaning
                ? (isThai
                      ? 'เริ่มต้นตั้งเป้าหมายการอ่านคำแปลรายญุซอ์ หรือรายซูเราะฮฺ'
                      : 'Track your Quran meaning reading by Juz, Surah, or Ayahs.')
                : (isThai
                      ? 'เริ่มต้นวางแผนการอ่านมุศหัฟตามหน้าจริง (1–$displayTotalPages หน้า)'
                      : 'Plan your Mushaf reading across $displayTotalPages pages.'),
            textAlign: TextAlign.center,
            style: GoogleFonts.notoSansThai(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onAddTap,
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
            ),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: Text(
              isMeaning
                  ? (isThai ? 'เริ่มค็อตม์ 30 ญุซอ์' : 'Start 30 Juz Khatam')
                  : (isThai
                        ? 'เริ่มตั้งเป้าหมาย $displayTotalPages หน้า'
                        : 'Start $displayTotalPages Pages Khatam'),
              style: GoogleFonts.notoSansThai(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuestGoalBanner({
    required bool isThai,
    required ColorScheme colorScheme,
    required AppThemeColors colors,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.lock_outline_rounded,
              color: Color(0xFF2563EB),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isThai
                      ? 'เข้าสู่ระบบเพื่อใช้งานเป้าหมาย'
                      : 'Sign In Required for Goals',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.textStrong,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isThai
                      ? 'บันทึกความคืบหน้าอย่างปลอดภัยและซิงค์ข้ามอุปกรณ์'
                      : 'Preserve reading progress permanently across devices.',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11.5,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => AuthBottomSheet.show(context),
            child: Text(
              isThai ? 'เข้าสู่ระบบ' : 'Sign In',
              style: GoogleFonts.notoSansThai(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetsStripCard({
    required bool isThai,
    required ColorScheme colorScheme,
    required AppThemeColors colors,
  }) {
    final displayMushafId =
        context.watch<MushafReadingProvider>().displayMushafId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              size: 16,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 6),
            Text(
              isThai ? 'แม่แบบเป้าหมายยอดนิยม' : 'Popular Goal Presets',
              style: GoogleFonts.notoSansThai(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 120,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _goalPresets.length,
            separatorBuilder: (c, i) => const SizedBox(width: 10),
            itemBuilder: (context, idx) {
              final preset = _goalPresets[idx];
              final isMushaf = preset.kind == 'mushaf';
              final accent = isMushaf
                  ? const Color(0xFF8A6530)
                  : colorScheme.primary;

              return InkWell(
                onTap: () => _showUnifiedGoalModal(initialPreset: preset),
                borderRadius: BorderRadius.circular(AppTheme.radius),
                child: Container(
                  width: 190,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    border: Border.all(color: colors.borderSoft),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              isMushaf ? 'มุศหัฟ' : 'แปลความหมาย',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            preset.resolvedTitle(isThai, displayMushafId),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            preset.resolvedDesc(isThai, displayMushafId),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 10,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            isThai ? 'เลือกใช้' : 'Select',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 12,
                            color: accent,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMeaningGoalRow({
    required LocalReadingProfile profile,
    required bool isActive,
    required bool isThai,
    required ColorScheme colorScheme,
    required AppThemeColors colors,
    required LocalReadingProvider readingProv,
  }) {
    final progress = _calculateMeaningProgress(profile);
    final resume = profile.furthestUnread;
    final startSurahName = widget.repository.getSurahName(
      profile.start.surahId,
    );
    final targetSurahName = profile.target != null
        ? widget.repository.getSurahName(profile.target!.surahId)
        : '';
    final resumeSurahName = widget.repository.getSurahName(resume.surahId);
    final emerald = colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: emerald,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      profile.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    if (isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: emerald.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isThai ? 'เป้าหมายหลัก' : 'Main goal',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: emerald,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '$startSurahName → ${targetSurahName.isNotEmpty ? targetSurahName : (isThai ? 'อัน-นาส' : 'An-Nas')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: progress.total > 0
                        ? (progress.done / progress.total)
                        : 0.0,
                    minHeight: 5,
                    backgroundColor: colors.surfaceMuted,
                    valueColor: AlwaysStoppedAnimation<Color>(emerald),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        '${progress.percent}% • ${progress.done} / ${progress.total} ${isThai ? 'อายะฮฺ' : 'ayahs'}',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: emerald,
                        ),
                      ),
                      Text(
                        '${isThai ? 'อ่านถึง' : 'At'} $resumeSurahName ${resume.verseKey}',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 10,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: () => _openMeaningGoal(profile),
            style: FilledButton.styleFrom(
              backgroundColor: emerald,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Text(
              isThai ? 'อ่านต่อ' : 'Read',
              style: GoogleFonts.notoSansThai(
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(
              Icons.more_vert_rounded,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            onSelected: (val) async {
              if (val == 'edit') {
                _showUnifiedGoalModal(editingMeaningProfile: profile);
              } else if (val == 'active') {
                await readingProv.setPrimaryGoal(profile.id);
                if (mounted) {
                  _showTimedSnackBar(
                    isThai
                        ? 'ตั้ง "${profile.name}" เป็นเป้าหมายหลักแล้ว'
                        : 'Set "${profile.name}" as main goal',
                  );
                }
              } else if (val == 'archive') {
                await readingProv.archiveProfile(profile.id);
                if (mounted) {
                  _showTimedSnackBar(
                    isThai ? 'จัดเก็บเป้าหมายแล้ว' : 'Goal archived',
                    actionLabel: isThai ? 'เลิกทำ' : 'Undo',
                    onAction: () async {
                      try {
                        await readingProv.restoreProfile(profile.id);
                      } catch (e) {
                        _showTimedSnackBar(_formatGoalActionError(e, isThai));
                      }
                    },
                  );
                }
              }
            },
            itemBuilder: (_) => [
              if (!isActive)
                PopupMenuItem(
                  value: 'active',
                  child: Text(
                    isThai ? 'ตั้งเป็นเป้าหมายหลัก' : 'Set as main goal',
                    style: GoogleFonts.notoSansThai(fontSize: 12),
                  ),
                ),
              PopupMenuItem(
                value: 'edit',
                child: Text(
                  isThai ? 'แก้ไขเป้าหมาย' : 'Edit goal',
                  style: GoogleFonts.notoSansThai(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'archive',
                child: Text(
                  isThai ? 'จัดเก็บเป้าหมาย' : 'Archive goal',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12,
                    color: colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMushafGoalRow({
    required MushafProfile profile,
    required bool isThai,
    required ColorScheme colorScheme,
    required AppThemeColors colors,
    required MushafReadingProvider mushafProv,
  }) {
    final progress = _calculateMushafProgress(profile, mushafProv: mushafProv);
    final displayMushafId = visibleMushafTypeIds.contains(profile.mushafId)
        ? mushafProv.displayMushafId
        : profile.mushafId;
    final mappedRange = mushafProv.displayPagesForProfile(
      profile,
      overrideDisplayMushafId: displayMushafId,
    );
    const amber = Color(0xFF8A6530);
    final isActive = mushafProv.primaryGoal?.id == profile.id;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: amber,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      profile.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    if (isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: amber.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isThai ? 'เป้าหมายหลัก' : 'Main goal',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: amber,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${isThai ? 'หน้า' : 'Pages'} ${mappedRange.startPage} – ${mappedRange.targetPage}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: progress.total > 0
                        ? (progress.done / progress.total)
                        : 0.0,
                    minHeight: 5,
                    backgroundColor: colors.surfaceMuted,
                    valueColor: const AlwaysStoppedAnimation<Color>(amber),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        '${progress.percent}% • ${progress.done} / ${progress.total} ${isThai ? 'หน้า' : 'pages'}',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: amber,
                        ),
                      ),
                      Text(
                        '${isThai ? 'อ่านถึงหน้าที่' : 'Page'} ${mappedRange.lastViewedPage}',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 10,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: () => _openMushafGoal(profile),
            style: FilledButton.styleFrom(
              backgroundColor: amber,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Text(
              isThai ? 'เปิดอ่าน' : 'Read',
              style: GoogleFonts.notoSansThai(
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          PopupMenuButton<String>(
            icon: Icon(
              Icons.more_vert_rounded,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            onSelected: (val) async {
              if (val == 'edit') {
                _showUnifiedGoalModal(editingMushafProfile: profile);
              } else if (val == 'active') {
                await mushafProv.setPrimaryGoal(profile.id);
                if (mounted) {
                  _showTimedSnackBar(
                    isThai
                        ? 'ตั้ง "${profile.name}" เป็นเป้าหมายหลักแล้ว'
                        : 'Set "${profile.name}" as main goal',
                  );
                }
              } else if (val == 'archive') {
                await mushafProv.archiveProfile(profile.id);
                if (mounted) {
                  _showTimedSnackBar(
                    isThai ? 'จัดเก็บเป้าหมายแล้ว' : 'Goal archived',
                    actionLabel: isThai ? 'เลิกทำ' : 'Undo',
                    onAction: () async {
                      try {
                        await mushafProv.restoreProfile(profile.id);
                      } catch (e) {
                        _showTimedSnackBar(_formatGoalActionError(e, isThai));
                      }
                    },
                  );
                }
              }
            },
            itemBuilder: (_) => [
              if (!isActive)
                PopupMenuItem(
                  value: 'active',
                  child: Text(
                    isThai ? 'ตั้งเป็นเป้าหมายหลัก' : 'Set as main goal',
                    style: GoogleFonts.notoSansThai(fontSize: 12),
                  ),
                ),
              PopupMenuItem(
                value: 'edit',
                child: Text(
                  isThai ? 'แก้ไขเป้าหมาย' : 'Edit goal',
                  style: GoogleFonts.notoSansThai(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'archive',
                child: Text(
                  isThai ? 'จัดเก็บเป้าหมาย' : 'Archive goal',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12,
                    color: colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDeleteGoal({
    required String name,
    required bool isThai,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isThai ? 'ลบเป้าหมายถาวร?' : 'Delete goal permanently?',
          style: GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
        ),
        content: Text(
          isThai
              ? '“$name” จะถูกซ่อนจากทุกอุปกรณ์และลบถาวรหลัง 30 วัน'
              : '“$name” will be hidden on every device and permanently removed after 30 days.',
          style: GoogleFonts.notoSansThai(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(isThai ? 'ยกเลิก' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(isThai ? 'ลบ' : 'Delete'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Widget _buildArchivedGoalsCard({
    required List<LocalReadingProfile> archivedMeaning,
    required List<MushafProfile> archivedMushaf,
    required LocalReadingProvider readingProv,
    required MushafReadingProvider mushafProv,
    required bool isThai,
    required ColorScheme colorScheme,
    required AppThemeColors colors,
  }) {
    final totalArchived = archivedMeaning.length + archivedMushaf.length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () =>
                setState(() => _isArchivedExpanded = !_isArchivedExpanded),
            borderRadius: BorderRadius.circular(8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.archive_outlined,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isThai
                          ? 'เป้าหมายที่จัดเก็บถาวร'
                          : 'Archived Goals',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text(
                      '$totalArchived ${isThai ? 'รายการ' : 'items'}',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _isArchivedExpanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_isArchivedExpanded) ...[
            const SizedBox(height: 10),
            Divider(height: 1, thickness: 1, color: colors.borderSoft),
            const SizedBox(height: 8),
            ...archivedMeaning.map(
              (profile) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.name,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            '${isThai ? 'ความหมาย' : 'Meaning'} • ${profile.start.verseKey} → ${profile.target?.verseKey ?? '114:6'}',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton(
                          onPressed: () async {
                            try {
                              await readingProv.restoreProfile(profile.id);
                              _showTimedSnackBar(
                                isThai
                                    ? 'กู้คืนเป้าหมาย "${profile.name}" แล้ว'
                                    : 'Restored "${profile.name}"',
                              );
                            } catch (e) {
                              _showTimedSnackBar(
                                _formatGoalActionError(e, isThai),
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            isThai ? 'กู้คืน' : 'Restore',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () async {
                            final confirmed = await _confirmDeleteGoal(
                              name: profile.name,
                              isThai: isThai,
                            );
                            if (confirmed) {
                              await readingProv.deleteProfile(profile.id);
                              _showTimedSnackBar(
                                isThai
                                    ? 'ลบเป้าหมาย "${profile.name}" แล้ว'
                                    : 'Deleted "${profile.name}"',
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: colorScheme.error,
                            side: BorderSide(
                              color: colorScheme.error.withValues(alpha: 0.45),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            isThai ? 'ลบ' : 'Delete',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ...archivedMushaf.map(
              (profile) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.name,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            '${isThai ? 'มุศหัฟ' : 'Mushaf'} • ${isThai ? 'หน้า' : 'Pages'} ${profile.startPage}–${profile.targetPage}',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton(
                          onPressed: () async {
                            try {
                              await mushafProv.restoreProfile(profile.id);
                              _showTimedSnackBar(
                                isThai
                                    ? 'กู้คืนเป้าหมาย "${profile.name}" แล้ว'
                                    : 'Restored "${profile.name}"',
                              );
                            } catch (e) {
                              _showTimedSnackBar(
                                _formatGoalActionError(e, isThai),
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            isThai ? 'กู้คืน' : 'Restore',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          onPressed: () async {
                            final confirmed = await _confirmDeleteGoal(
                              name: profile.name,
                              isThai: isThai,
                            );
                            if (confirmed) {
                              await mushafProv.deleteProfile(profile.id);
                              _showTimedSnackBar(
                                isThai
                                    ? 'ลบเป้าหมาย "${profile.name}" แล้ว'
                                    : 'Deleted "${profile.name}"',
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: colorScheme.error,
                            side: BorderSide(
                              color: colorScheme.error.withValues(alpha: 0.45),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            isThai ? 'ลบ' : 'Delete',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterTabPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Color activeColor;
  final VoidCallback onTap;

  const _FilterTabPill({
    required this.label,
    required this.isSelected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.notoSansThai(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
