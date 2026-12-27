// lib/screens/hifz_review_setup_screen.dart
//
// Dedicated setup screen for Review Mode.
// Three tabs: By Surah | By Verses | By Page
// Strictly UI-only — no business logic, only builds a ReviewTargetParams
// and pops it back to the caller.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:qcf_quran/qcf_quran.dart' as qcf;
import '../data/medina_mushaf_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/quran_foundation_repository.dart';
import '../data/quran_repository.dart';
import '../models/hifz_session_config.dart';
import '../database/hifz_repository.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';
import 'hifz_memorize_screen.dart';
import 'hifz_mushaf_range_picker_screen.dart';
import '../widgets/surah_picker_sheet.dart';

class HifzReviewSetupScreen extends StatefulWidget {
  final QuranRepository quranRepository;
  final QuranFoundationRepository? foundationRepository;
  final int? initialStartSurah;
  final int? initialEndSurah;
  final int? initialVersesSurah;
  final int? initialVersesStart;
  final int? initialVersesEnd;
  final int? initialStartPage;
  final int? initialEndPage;
  final int? initialTabIndex;

  const HifzReviewSetupScreen({
    super.key,
    required this.quranRepository,
    this.foundationRepository,
    this.initialStartSurah,
    this.initialEndSurah,
    this.initialVersesSurah,
    this.initialVersesStart,
    this.initialVersesEnd,
    this.initialStartPage,
    this.initialEndPage,
    this.initialTabIndex,
  });

  @override
  State<HifzReviewSetupScreen> createState() => _HifzReviewSetupScreenState();
}

class _HifzReviewSetupScreenState extends State<HifzReviewSetupScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  // --- bySurah ---
  int _startSurah = 67;
  int _endSurah = 67;

  // --- byVerses ---
  int _versesSurah = 67;
  int _versesStart = 1;
  int _versesEnd = 10;

  // --- byPage ---
  late int _startPage;
  late int _endPage;

  // --- Review Style & Light Word Mask Mode ---
  ReviewStyle _reviewStyle = ReviewStyle.standard;
  WordMaskMode _wordMaskMode = WordMaskMode.visible;

  static const _prefKey = 'hifz_review_last_setup';

  int _resolveActiveMushafId({bool listen = false}) {
    try {
      return Provider.of<MushafReadingProvider>(context, listen: listen)
          .displayMushafId;
    } catch (_) {
      return 2;
    }
  }

  @override
  void initState() {
    super.initState();
    final activeMushafId = _resolveActiveMushafId();
    _startPage = getMedinaMushafPageNumber(67, 1, mushafId: activeMushafId);
    _endPage = getMedinaMushafPageNumber(67, 1, mushafId: activeMushafId);
    final tab = (widget.initialTabIndex ??
            (widget.initialStartPage != null
                ? 2
                : (widget.initialVersesSurah != null ? 1 : 0)))
        .clamp(0, 2);
    _tabController = TabController(length: 3, vsync: this, initialIndex: tab);

    if (widget.initialStartSurah != null) {
      _startSurah = widget.initialStartSurah!;
      _endSurah = widget.initialEndSurah ?? widget.initialStartSurah!;
    }
    if (widget.initialVersesSurah != null) {
      _versesSurah = widget.initialVersesSurah!;
      _versesStart = widget.initialVersesStart ?? 1;
      _versesEnd = widget.initialVersesEnd ??
          (_versesStart + 9).clamp(1, qcf.getVerseCount(_versesSurah));
    }
    if (widget.initialStartPage != null) {
      _startPage = widget.initialStartPage!;
      _endPage = widget.initialEndPage ?? widget.initialStartPage!;
    }

    _loadLastSetup();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _checkForResumableSession();
      }
    });
  }

  Future<void> _checkForResumableSession() async {
    final repo = HifzRepository();
    final allSessions = await repo.getAllActiveSessions();
    
    ActiveSessionSnapshot? snap;
    for (var s in allSessions) {
      if (s.sessionType == HifzSessionType.review) {
        snap = s;
        break;
      }
    }
    
    if (snap == null) return;
    if (!mounted) return;

    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final isThai = settings.languageCode == 'th';

    final resume = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        final typeLabel = isThai ? 'ทบทวนฮิฟซ์ (Review)' : 'Review Mode';
        final stepLabel = isThai
                ? 'ขั้นตอนที่ ${snap!.currentStepIndex + 1} · ${snap.currentMode == 'hidden' ? 'ซ่อน' : 'แสดง'}'
                : 'Step ${snap!.currentStepIndex + 1} · ${snap.currentMode == 'hidden' ? 'Hidden' : 'Visible'}';

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: colorScheme.surface,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.history_rounded, color: colorScheme.primary, size: 32),
              const SizedBox(height: 8),
              Text(
                isThai ? 'กู้คืนเซสชัน?' : 'Resume Session?',
                style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isThai
                    ? 'พบการเรียนที่ทำค้างไว้ของโหมดนี้:'
                    : 'A previous session of this type was found:',
                style: textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ResumeRow(isThai ? 'โหมด' : 'Mode', typeLabel, colorScheme),
                    const SizedBox(height: 4),
                    _ResumeRow(isThai ? 'ความคืบหน้า' : 'Progress', stepLabel, colorScheme),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx, false);
              },
              child: Text(isThai ? 'เริ่มใหม่' : 'Start New'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isThai ? 'ทำต่อ' : 'Resume'),
            ),
          ],
        );
      },
    );

    if (!mounted) return;
    if (resume == true) {
      if (widget.foundationRepository != null) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => HifzMemorizeScreen(
              quranRepository: widget.quranRepository,
              foundationRepository: widget.foundationRepository!,
              resumeSessionSnapshot: snap,
            ),
          ),
        );
        return;
      }
      Navigator.pop(
        context,
        (snap.reviewGranularity ?? ReviewGranularity.bySurah, snap.reviewTargetParams ?? ReviewTargetParams.bySurah(startSurah: 114, endSurah: 114), snap),
      );
    } else if (resume == false) {
      await repo.clearActiveSession(sessionId: snap.sessionId);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadLastSetup() async {
    final hasExplicit = widget.initialStartSurah != null ||
        widget.initialVersesSurah != null ||
        widget.initialStartPage != null ||
        widget.initialTabIndex != null;

    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefKey);
    if (saved == null || !mounted) return;

    try {
      final data = jsonDecode(saved) as Map<String, dynamic>;
      final savedStyle = data['reviewStyle'] as String?;
      _reviewStyle = savedStyle == 'light'
          ? ReviewStyle.light
          : ReviewStyle.standard;
      final savedMask = data['wordMaskMode'] as String?;
      _wordMaskMode = WordMaskMode.values.firstWhere(
        (m) => m.name == savedMask,
        orElse: () => WordMaskMode.visible,
      );

      if (!hasExplicit) {
        final tabIndex = data['tabIndex'] as int? ?? 0;
        _tabController.index = tabIndex.clamp(0, 2);

        if (tabIndex == 0) {
          _startSurah = (data['startSurah'] as int?) ?? 67;
          _endSurah = (data['endSurah'] as int?) ?? 67;
        } else if (tabIndex == 1) {
          _versesSurah = (data['versesSurah'] as int?) ?? 67;
          _versesStart = (data['versesStart'] as int?) ?? 1;
          _versesEnd = (data['versesEnd'] as int?) ?? 10;
        } else {
          _startPage = (data['startPage'] as int?) ?? _startPage;
          _endPage = (data['endPage'] as int?) ?? _endPage;
        }
      }

      setState(() {});
    } catch (_) {}
  }

  Future<void> _saveLastSetup() async {
    final prefs = await SharedPreferences.getInstance();
    final data = <String, dynamic>{
      'tabIndex': _tabController.index,
      'reviewStyle': _reviewStyle.name,
      'wordMaskMode': _wordMaskMode.name,
    };
    if (_tabController.index == 0) {
      data['startSurah'] = _startSurah;
      data['endSurah'] = _endSurah;
    } else if (_tabController.index == 1) {
      data['versesSurah'] = _versesSurah;
      data['versesStart'] = _versesStart;
      data['versesEnd'] = _versesEnd;
    } else {
      data['startPage'] = _startPage;
      data['endPage'] = _endPage;
    }
    await prefs.setString(_prefKey, jsonEncode(data));
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _confirmAndReturn() async {
    final idx = _tabController.index;
    ReviewGranularity granularity;
    ReviewTargetParams params;

    final activeMushafId = _resolveActiveMushafId();
    switch (idx) {
      case 0:
        granularity = ReviewGranularity.bySurah;
        params = ReviewTargetParams.bySurah(
          startSurah: _startSurah,
          endSurah: _endSurah,
          reviewStyle: _reviewStyle,
          wordMaskMode: _wordMaskMode,
          mushafId: activeMushafId,
        );
        break;
      case 1:
        granularity = ReviewGranularity.byVerses;
        params = ReviewTargetParams.byVerses(
          surahNumber: _versesSurah,
          startVerse: _versesStart,
          endVerse: _versesEnd,
          reviewStyle: _reviewStyle,
          wordMaskMode: _wordMaskMode,
          mushafId: activeMushafId,
        );
        break;
      case 2:
      default:
        granularity = ReviewGranularity.byPage;
        params = ReviewTargetParams.byPage(
          startPage: _startPage,
          endPage: _endPage,
          reviewStyle: _reviewStyle,
          wordMaskMode: _wordMaskMode,
          mushafId: activeMushafId,
        );
        break;
    }

    await _saveLastSetup();
    if (widget.foundationRepository != null && mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HifzMemorizeScreen(
            quranRepository: widget.quranRepository,
            foundationRepository: widget.foundationRepository!,
            initialSessionType: HifzSessionType.review,
            reviewGranularity: granularity,
            reviewTargetParams: params,
          ),
        ),
      );
      return;
    }
    if (mounted) {
      Navigator.pop(context, (granularity, params, null));
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(
          isThai ? 'ตั้งค่าโหมดทบทวน' : 'Review Mode Setup',
          style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: colorScheme.primary,
          indicatorColor: colorScheme.primary,
          unselectedLabelColor: colorScheme.onSurfaceVariant,
          tabs: [
            Tab(
              icon: const Icon(Icons.menu_book_outlined),
              text: isThai ? 'ตามซูเราะฮฺ' : 'By Surah',
            ),
            Tab(
              icon: const Icon(Icons.format_list_numbered),
              text: isThai ? 'ตามอายะฮฺ' : 'By Verses',
            ),
            Tab(
              icon: const Icon(Icons.auto_stories_outlined),
              text: isThai ? 'ตามหน้า' : 'By Page',
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _BySurahTab(
            startSurah: _startSurah,
            endSurah: _endSurah,
            reviewStyle: _reviewStyle,
            wordMaskMode: _wordMaskMode,
            onReviewStyleChanged: (s) => setState(() => _reviewStyle = s),
            onWordMaskModeChanged: (m) => setState(() => _wordMaskMode = m),
            quranRepository: widget.quranRepository,
            onChanged: (s, e) {
              final mId = _resolveActiveMushafId();
              setState(() {
                _startSurah = s;
                _endSurah = e;
                _versesSurah = s;
                _versesStart = 1;
                _versesEnd = qcf.getVerseCount(s);
                _startPage = getMedinaMushafPageNumber(s, 1, mushafId: mId);
                _endPage = getMedinaMushafPageNumber(
                  e,
                  qcf.getVerseCount(e),
                  mushafId: mId,
                );
              });
            },
          ),
          _ByVersesTab(
            surah: _versesSurah,
            startVerse: _versesStart,
            endVerse: _versesEnd,
            reviewStyle: _reviewStyle,
            wordMaskMode: _wordMaskMode,
            onReviewStyleChanged: (s) => setState(() => _reviewStyle = s),
            onWordMaskModeChanged: (m) => setState(() => _wordMaskMode = m),
            quranRepository: widget.quranRepository,
            foundationRepository: widget.foundationRepository,
            onChanged: (surah, vs, ve) {
              final mId = _resolveActiveMushafId();
              setState(() {
                _versesSurah = surah;
                _versesStart = vs;
                _versesEnd = ve;
                _startSurah = surah;
                _endSurah = surah;
                _startPage = getMedinaMushafPageNumber(surah, vs, mushafId: mId);
                _endPage = getMedinaMushafPageNumber(surah, ve, mushafId: mId);
              });
            },
          ),
          _ByPageTab(
            startPage: _startPage,
            endPage: _endPage,
            reviewStyle: _reviewStyle,
            wordMaskMode: _wordMaskMode,
            onReviewStyleChanged: (s) => setState(() => _reviewStyle = s),
            onWordMaskModeChanged: (m) => setState(() => _wordMaskMode = m),
            quranRepository: widget.quranRepository,
            foundationRepository: widget.foundationRepository,
            onChanged: (sp, ep) => setState(() {
              _startPage = sp;
              _endPage = ep;
            }),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: FilledButton.icon(
            onPressed: _confirmAndReturn,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(isThai ? 'เริ่มทบทวน' : 'Start Review Session'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Tab 1: By Surah
// =============================================================================

class _BySurahTab extends StatefulWidget {
  final int startSurah;
  final int endSurah;
  final ReviewStyle reviewStyle;
  final WordMaskMode wordMaskMode;
  final ValueChanged<ReviewStyle> onReviewStyleChanged;
  final ValueChanged<WordMaskMode> onWordMaskModeChanged;
  final QuranRepository quranRepository;
  final void Function(int start, int end) onChanged;

  const _BySurahTab({
    required this.startSurah,
    required this.endSurah,
    required this.reviewStyle,
    required this.wordMaskMode,
    required this.onReviewStyleChanged,
    required this.onWordMaskModeChanged,
    required this.quranRepository,
    required this.onChanged,
  });

  @override
  State<_BySurahTab> createState() => _BySurahTabState();
}

class _BySurahTabState extends State<_BySurahTab> {
  late int _start;
  late int _end;

  @override
  void initState() {
    super.initState();
    _start = widget.startSurah;
    _end = widget.endSurah;
  }

  @override
  void didUpdateWidget(covariant _BySurahTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startSurah != widget.startSurah || oldWidget.endSurah != widget.endSurah) {
      _start = widget.startSurah;
      _end = widget.endSurah;
    }
  }

  void _notify() => widget.onChanged(_start, _end);

  void _applyStartSurah(int picked) {
    setState(() {
      _start = picked;
      if (_end < _start) _end = _start;
    });
    _notify();
  }

  void _applyEndSurah(int picked) {
    setState(() {
      _end = picked;
      if (_end < _start) _start = _end;
    });
    _notify();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';
    final count = (_end - _start + 1).clamp(0, 114);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _SectionHeader(
          isThai ? 'เลือกช่วงซูเราะฮฺ' : 'Select Surah Range',
          widget.reviewStyle == ReviewStyle.light
              ? (isThai
                  ? 'ทบทวนทั้งซูเราะฮฺ — อ่าน 1 รอบ พร้อมไฮไลต์คำถูก-ผิดสด'
                  : 'Review entire Surahs — 1× continuous pass with live word highlights.')
              : (isThai
                  ? 'ทบทวนทั้งซูเราะฮฺ — เห็น 2× แล้วซ่อน 2× เลื่อนอัตโนมัติ'
                  : 'Review entire Surahs — 2× visible then 2× hidden, auto-advance.'),
        ),
        const SizedBox(height: 18),
        _ReviewStyleSelector(
          reviewStyle: widget.reviewStyle,
          wordMaskMode: widget.wordMaskMode,
          onReviewStyleChanged: widget.onReviewStyleChanged,
          onWordMaskModeChanged: widget.onWordMaskModeChanged,
        ),
        const SizedBox(height: 20),
        SurahSelectorTile(
          surahNumber: _start,
          label: isThai ? 'ซูเราะฮฺเริ่มต้น' : 'Start Surah',
          onPrevious: _start > 1 ? () => _applyStartSurah(_start - 1) : null,
          onNext: _start < 114 ? () => _applyStartSurah(_start + 1) : null,
          onTap: () async {
            final picked = await SurahPickerSheet.show(
              context,
              selectedSurah: _start,
              title: isThai ? 'เลือกซูเราะฮฺเริ่มต้น' : 'Select Start Surah',
            );
            if (picked != null && mounted) {
              _applyStartSurah(picked);
            }
          },
        ),
        const SizedBox(height: 16),
        SurahSelectorTile(
          surahNumber: _end,
          label: isThai ? 'ซูเราะฮฺสิ้นสุด' : 'End Surah',
          onPrevious: _end > 1 ? () => _applyEndSurah(_end - 1) : null,
          onNext: _end < 114 ? () => _applyEndSurah(_end + 1) : null,
          onTap: () async {
            final picked = await SurahPickerSheet.show(
              context,
              selectedSurah: _end,
              title: isThai ? 'เลือกซูเราะฮฺสิ้นสุด' : 'Select End Surah',
            );
            if (picked != null && mounted) {
              _applyEndSurah(picked);
            }
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: Icon(Icons.bolt_rounded, size: 16, color: colorScheme.primary),
              label: Text(isThai ? 'ซูเราะฮฺเดียว' : 'Single Surah'),
              onPressed: () {
                setState(() => _end = _start);
                _notify();
              },
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
              backgroundColor: colorScheme.surfaceContainerLow,
            ),
            ActionChip(
              avatar: Icon(Icons.menu_book_rounded, size: 16, color: colorScheme.primary),
              label: Text(isThai ? 'ญุซอ์ 30 (78–114)' : 'Juz 30 (78–114)'),
              onPressed: () {
                setState(() {
                  _start = 78;
                  _end = 114;
                });
                _notify();
              },
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
              backgroundColor: colorScheme.surfaceContainerLow,
            ),
            ActionChip(
              avatar: Icon(Icons.auto_stories_rounded, size: 16, color: colorScheme.primary),
              label: Text(isThai ? 'อัลมุลก์–อันนาส (67–114)' : 'Al-Mulk–An-Nas (67–114)'),
              onPressed: () {
                setState(() {
                  _start = 67;
                  _end = 114;
                });
                _notify();
              },
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
              backgroundColor: colorScheme.surfaceContainerLow,
            ),
          ],
        ),
        const SizedBox(height: 24),
        _SummaryCard(
          colorScheme: colorScheme,
          textTheme: textTheme,
          items: [
            (isThai ? 'ซูเราะฮฺ' : 'Surahs', '$count'),
            (
              isThai ? 'เฟส/ซูเราะฮฺ' : 'Phases/Surah',
              widget.reviewStyle == ReviewStyle.light
                  ? (isThai ? '1 รอบ' : '1× Light')
                  : '2V + 2H',
            ),
            (isThai ? 'ทั้งหมด' : 'Total Steps', '$count'),
          ],
        ),
      ],
    );
  }
}

// =============================================================================
// Tab 2: By Verses
// =============================================================================

class _ByVersesTab extends StatefulWidget {
  final int surah;
  final int startVerse;
  final int endVerse;
  final ReviewStyle reviewStyle;
  final WordMaskMode wordMaskMode;
  final ValueChanged<ReviewStyle> onReviewStyleChanged;
  final ValueChanged<WordMaskMode> onWordMaskModeChanged;
  final QuranRepository quranRepository;
  final QuranFoundationRepository? foundationRepository;
  final void Function(int surah, int start, int end) onChanged;

  const _ByVersesTab({
    required this.surah,
    required this.startVerse,
    required this.endVerse,
    required this.reviewStyle,
    required this.wordMaskMode,
    required this.onReviewStyleChanged,
    required this.onWordMaskModeChanged,
    required this.quranRepository,
    this.foundationRepository,
    required this.onChanged,
  });

  @override
  State<_ByVersesTab> createState() => _ByVersesTabState();
}

class _ByVersesTabState extends State<_ByVersesTab> {
  late int _surah;
  late int _start;
  late int _end;

  @override
  void initState() {
    super.initState();
    _surah = widget.surah;
    _start = widget.startVerse;
    _end = widget.endVerse;
  }

  @override
  void didUpdateWidget(covariant _ByVersesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surah != widget.surah ||
        oldWidget.startVerse != widget.startVerse ||
        oldWidget.endVerse != widget.endVerse) {
      _surah = widget.surah;
      _start = widget.startVerse;
      _end = widget.endVerse;
    }
  }

  void _notify() => widget.onChanged(_surah, _start, _end);

  void _applySurah(int picked) {
    setState(() {
      _surah = picked;
      final total = qcf.getVerseCount(picked);
      _start = 1;
      _end = total > 6 ? 6 : total;
    });
    _notify();
  }

  int get _totalVerses => qcf.getVerseCount(_surah);

  Future<void> _openVisualPicker() async {
    int activeMushafId = 2;
    try {
      activeMushafId = context.read<MushafReadingProvider>().displayMushafId;
    } catch (_) {}
    final initialPage = getMedinaMushafPageNumber(
      _surah,
      _start,
      mushafId: activeMushafId,
    );
    final result = await Navigator.push<HifzMushafRangePickerResult>(
      context,
      MaterialPageRoute(
        builder: (_) => HifzMushafRangePickerScreen(
          quranRepository: widget.quranRepository,
          foundationRepository:
              widget.foundationRepository ?? QuranFoundationRepository(),
          initialSurah: _surah,
          initialStartVerse: _start,
          initialEndVerse: _end,
          initialPage: initialPage,
          mushafId: activeMushafId,
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _surah = result.surah;
        _start = result.startVerse;
        _end = result.endVerse;
      });
      _notify();
    }
  }

  void _applyRangePreset(int count) {
    setState(() {
      if (count == -1) {
        _start = 1;
        _end = _totalVerses;
      } else {
        _end = (_start + count - 1).clamp(1, _totalVerses);
      }
    });
    _notify();
  }

  Widget _buildQuickRangePresets(bool isThai, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isThai ? 'ช่วงอายะฮฺแบบรวดเร็ว' : 'Quick Range Presets',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: Icon(Icons.bolt_rounded, size: 16, color: colorScheme.primary),
              label: Text(isThai ? '+5 อายะฮฺ' : '+5 Verses'),
              onPressed: () => _applyRangePreset(5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
              backgroundColor: colorScheme.surfaceContainerLow,
            ),
            ActionChip(
              avatar: Icon(Icons.bolt_rounded, size: 16, color: colorScheme.primary),
              label: Text(isThai ? '+10 อายะฮฺ' : '+10 Verses'),
              onPressed: () => _applyRangePreset(10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
              backgroundColor: colorScheme.surfaceContainerLow,
            ),
            ActionChip(
              avatar: Icon(Icons.menu_book_rounded, size: 16, color: colorScheme.primary),
              label: Text(isThai ? 'ทั้งซูเราะฮฺ' : 'Full Surah'),
              onPressed: () => _applyRangePreset(-1),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              side: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
              backgroundColor: colorScheme.surfaceContainerLow,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';
    final count = (_end - _start + 1).clamp(0, _totalVerses);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _SectionHeader(
          isThai ? 'เลือกช่วงอายะฮฺ' : 'Select Verse Range',
          widget.reviewStyle == ReviewStyle.light
              ? (isThai
                  ? 'ทบทวนอายะฮฺที่เป็นชุด — อ่าน 1 รอบ พร้อมไฮไลต์คำถูก-ผิดสด'
                  : 'Review a specific verse block — 1× continuous pass with live word highlights.')
              : (isThai
                  ? 'ทบทวนอายะฮฺที่เป็นชุด — เห็น 2× แล้วซ่อน 2×'
                  : 'Review a specific verse block — displayed as a single unit, 2× visible then 2× hidden.'),
        ),
        const SizedBox(height: 18),
        _ReviewStyleSelector(
          reviewStyle: widget.reviewStyle,
          wordMaskMode: widget.wordMaskMode,
          onReviewStyleChanged: widget.onReviewStyleChanged,
          onWordMaskModeChanged: widget.onWordMaskModeChanged,
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _openVisualPicker,
          icon: const Icon(Icons.auto_stories_rounded, size: 20),
          label: Text(
            isThai
                ? 'เลือกช่วงจากหน้ามุศหัฟ (Visual Picker)'
                : 'Select Range from Mushaf (Visual)',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            side:
                BorderSide(color: colorScheme.primary.withValues(alpha: 0.6)),
          ),
        ),
        const SizedBox(height: 20),
        SurahSelectorTile(
          surahNumber: _surah,
          label: isThai ? 'ซูเราะฮฺ' : 'Surah',
          onPrevious: _surah > 1 ? () => _applySurah(_surah - 1) : null,
          onNext: _surah < 114 ? () => _applySurah(_surah + 1) : null,
          onTap: () async {
            final picked = await SurahPickerSheet.show(
              context,
              selectedSurah: _surah,
              title: isThai ? 'เลือกซูเราะฮฺสำหรับทบทวน' : 'Select Surah for Review',
            );
            if (picked != null && mounted) {
              _applySurah(picked);
            }
          },
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _LabeledDropdown<int>(
                label: isThai ? 'อายะฮฺเริ่ม' : 'Start Verse',
                value: _start,
                items: List.generate(_totalVerses, (i) => i + 1),
                itemLabel: (v) => isThai ? 'อายะฮฺ $v' : 'Verse $v',
                onChanged: (v) {
                  setState(() {
                    _start = v;
                    if (_end < _start) _end = _start;
                  });
                  _notify();
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _LabeledDropdown<int>(
                label: isThai ? 'อายะฮฺสิ้นสุด' : 'End Verse',
                value: _end,
                items: List.generate(_totalVerses - _start + 1, (i) => _start + i),
                itemLabel: (v) => isThai ? 'อายะฮฺ $v' : 'Verse $v',
                onChanged: (v) {
                  setState(() => _end = v);
                  _notify();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildQuickRangePresets(isThai, colorScheme),
        const SizedBox(height: 24),
        _SummaryCard(
          colorScheme: colorScheme,
          textTheme: textTheme,
          items: [
            (isThai ? 'อายะฮฺ' : 'Verses', '$count'),
            (isThai ? 'ชุดเดียว' : 'Single Block', isThai ? 'ใช่' : 'Yes'),
            (
              isThai ? 'เฟส' : 'Phases',
              widget.reviewStyle == ReviewStyle.light
                  ? (isThai ? '1 รอบ' : '1× Light')
                  : '2V + 2H',
            ),
          ],
        ),
      ],
    );
  }
}

// =============================================================================
// Tab 3: By Page
// =============================================================================

class _ByPageTab extends StatefulWidget {
  final int startPage;
  final int endPage;
  final ReviewStyle reviewStyle;
  final WordMaskMode wordMaskMode;
  final ValueChanged<ReviewStyle> onReviewStyleChanged;
  final ValueChanged<WordMaskMode> onWordMaskModeChanged;
  final QuranRepository? quranRepository;
  final QuranFoundationRepository? foundationRepository;
  final void Function(int start, int end) onChanged;

  const _ByPageTab({
    required this.startPage,
    required this.endPage,
    required this.reviewStyle,
    required this.wordMaskMode,
    required this.onReviewStyleChanged,
    required this.onWordMaskModeChanged,
    this.quranRepository,
    this.foundationRepository,
    required this.onChanged,
  });

  @override
  State<_ByPageTab> createState() => _ByPageTabState();
}

class _ByPageTabState extends State<_ByPageTab> {
  late int _start;
  late int _end;

  @override
  void initState() {
    super.initState();
    _start = widget.startPage;
    _end = widget.endPage;
  }

  @override
  void didUpdateWidget(covariant _ByPageTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startPage != widget.startPage || oldWidget.endPage != widget.endPage) {
      _start = widget.startPage;
      _end = widget.endPage;
    }
  }

  void _notify() => widget.onChanged(_start, _end);

  Future<void> _openVisualPicker() async {
    if (widget.quranRepository == null) return;
    int activeMushafId = 2;
    try {
      activeMushafId = context.read<MushafReadingProvider>().displayMushafId;
    } catch (_) {}
    final result = await Navigator.push<HifzMushafRangePickerResult>(
      context,
      MaterialPageRoute(
        builder: (_) => HifzMushafRangePickerScreen(
          quranRepository: widget.quranRepository!,
          foundationRepository:
              widget.foundationRepository ?? QuranFoundationRepository(),
          initialPage: _start,
          mushafId: activeMushafId,
        ),
      ),
    );
    if (result != null && mounted) {
      final endP = getMedinaMushafPageNumber(
        result.surah,
        result.endVerse,
        mushafId: activeMushafId,
      );
      setState(() {
        _start = result.page;
        _end = endP >= _start ? endP : _start;
      });
      _notify();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';
    int activeMushafId = 2;
    try {
      activeMushafId = context.watch<MushafReadingProvider>().displayMushafId;
    } catch (_) {}
    final totalPages = getPagesCountForMushaf(activeMushafId);
    final safeStart = _start.clamp(1, totalPages);
    final safeEnd = _end.clamp(safeStart, totalPages);
    final count = (safeEnd - safeStart + 1).clamp(0, totalPages);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _SectionHeader(
          isThai ? 'เลือกช่วงหน้า' : 'Select Page Range',
          widget.reviewStyle == ReviewStyle.light
              ? (isThai
                  ? 'ทบทวนทีละหน้า — อ่าน 1 รอบ พร้อมไฮไลต์คำถูก-ผิดสด'
                  : 'Review page by page — 1× continuous pass with live word highlights.')
              : (isThai
                  ? 'ทบทวนทีละหน้า — เห็น 2× แล้วซ่อน 2× เลื่อนอัตโนมัติ'
                  : 'Review page by page — 2× visible then 2× hidden, auto-advance to next page.'),
        ),
        const SizedBox(height: 18),
        _ReviewStyleSelector(
          reviewStyle: widget.reviewStyle,
          wordMaskMode: widget.wordMaskMode,
          onReviewStyleChanged: widget.onReviewStyleChanged,
          onWordMaskModeChanged: widget.onWordMaskModeChanged,
        ),
        if (widget.quranRepository != null) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _openVisualPicker,
            icon: const Icon(Icons.auto_stories_rounded, size: 20),
            label: Text(
              isThai
                  ? 'เลือกหน้าจากมุศหัฟ (Visual Picker)'
                  : 'Select Page from Mushaf (Visual)',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              side: BorderSide(
                  color: colorScheme.primary.withValues(alpha: 0.6)),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: _LabeledDropdown<int>(
                label: isThai ? 'หน้าเริ่ม' : 'Start Page',
                value: safeStart,
                items: List.generate(totalPages, (i) => i + 1),
                itemLabel: (v) => isThai ? 'หน้า $v' : 'Page $v',
                onChanged: (v) {
                  setState(() {
                    _start = v;
                    if (_end < _start) _end = _start;
                  });
                  _notify();
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _LabeledDropdown<int>(
                label: isThai ? 'หน้าสุดท้าย' : 'End Page',
                value: safeEnd,
                items: List.generate(totalPages - safeStart + 1, (i) => safeStart + i),
                itemLabel: (v) => isThai ? 'หน้า $v' : 'Page $v',
                onChanged: (v) {
                  setState(() => _end = v);
                  _notify();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        _SummaryCard(
          colorScheme: colorScheme,
          textTheme: textTheme,
          items: [
            (isThai ? 'หน้า' : 'Pages', '$count'),
            (
              isThai ? 'เฟส/หน้า' : 'Phases/Page',
              widget.reviewStyle == ReviewStyle.light
                  ? (isThai ? '1 รอบ' : '1× Light')
                  : '2V + 2H',
            ),
            (isThai ? 'ทั้งหมด' : 'Total Steps', '$count'),
          ],
        ),
      ],
    );
  }
}

// =============================================================================
// Shared helper widgets (private to this file)
// =============================================================================

class _ReviewStyleSelector extends StatelessWidget {
  final ReviewStyle reviewStyle;
  final WordMaskMode wordMaskMode;
  final ValueChanged<ReviewStyle> onReviewStyleChanged;
  final ValueChanged<WordMaskMode> onWordMaskModeChanged;

  const _ReviewStyleSelector({
    required this.reviewStyle,
    required this.wordMaskMode,
    required this.onReviewStyleChanged,
    required this.onWordMaskModeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';

    Widget buildStyleCard({
      required ReviewStyle style,
      required String title,
      required String badge,
      required String subtitle,
      required IconData icon,
    }) {
      final selected = reviewStyle == style;
      return InkWell(
        onTap: () => onReviewStyleChanged(style),
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? colors.primaryLight : colors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            border: Border.all(
              color: selected ? colors.primary : colors.borderSoft,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: selected ? colors.primary : colors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: selected ? colors.textInverse : colors.textMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: selected ? colors.primary : colors.textStrong,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? colors.primary.withValues(alpha: 0.14)
                                : colors.surfaceMuted,
                            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                            border: Border.all(
                              color: selected
                                  ? colors.primaryLightBorder
                                  : colors.borderSoft,
                            ),
                          ),
                          child: Text(
                            badge,
                            style: GoogleFonts.notoSansThai(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: selected ? colors.primary : colors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isThai ? 'รูปแบบการทบทวน' : 'Review Style',
            style: GoogleFonts.notoSansThai(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: colors.textStrong,
            ),
          ),
          const SizedBox(height: 10),
          buildStyleCard(
            style: ReviewStyle.light,
            title: isThai ? 'ทบทวนอิสระ Light' : 'Light Review',
            badge: isThai ? '1 รอบ · ไมค์สด' : '1x · Live Mic',
            subtitle: isThai
                ? 'อ่านรวดเดียว ไฮไลต์คำถูกเขียว-ผิดแดง'
                : 'Single pass with live green/red word highlights',
            icon: Icons.graphic_eq_rounded,
          ),
          const SizedBox(height: 8),
          buildStyleCard(
            style: ReviewStyle.standard,
            title: isThai ? 'ทบทวนมาตรฐาน' : 'Standard Review',
            badge: isThai ? '2 ดู + 2 ซ่อน' : '2x + 2x',
            subtitle: isThai
                ? 'อ่านดูตัวบท 2 รอบ และปิดซ่อน 2 รอบ'
                : '2x visible + 2x hidden passes',
            icon: Icons.repeat_rounded,
          ),
          if (reviewStyle == ReviewStyle.light) ...[
            const SizedBox(height: 12),
            Text(
              isThai ? 'ตัวบทเริ่มต้น' : 'Initial Text',
              style: GoogleFonts.notoSansThai(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.foreground,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final item in [
                  (
                    WordMaskMode.visible,
                    isThai ? 'เปิดอ่านทั้งหมด' : 'Visible',
                  ),
                  (
                    WordMaskMode.partial,
                    isThai ? 'ซ่อนบางคำ' : 'Partial',
                  ),
                  (
                    WordMaskMode.hidden,
                    isThai ? 'ซ่อนทั้งหมด' : 'Hidden',
                  ),
                ]) ...[
                  if (item.$1 != WordMaskMode.visible) const SizedBox(width: 6),
                  Expanded(
                    child: InkWell(
                      onTap: () => onWordMaskModeChanged(item.$1),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: wordMaskMode == item.$1
                              ? colors.primary
                              : colors.surface,
                          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                          border: Border.all(
                            color: wordMaskMode == item.$1
                                ? colors.primary
                                : colors.borderSoft,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          item.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: wordMaskMode == item.$1
                                ? colors.textInverse
                                : colors.foreground,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  const _SectionHeader(this.title, this.subtitle);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.bold, color: colorScheme.primary)),
        const SizedBox(height: 6),
        Text(subtitle,
            style:
                textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

class _LabeledDropdown<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<T> items;
  final String Function(T) itemLabel;
  final void Function(T) onChanged;

  const _LabeledDropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.itemLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        DropdownButtonFormField<T>(
          // ignore: deprecated_member_use
          value: value,
          isExpanded: true,
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          items: items
              .map((v) => DropdownMenuItem<T>(
                    value: v,
                    child: Text(itemLabel(v), overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final ColorScheme colorScheme;
  final TextTheme textTheme;
  final List<(String, String)> items;

  const _SummaryCard({
    required this.colorScheme,
    required this.textTheme,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: items
            .map((item) => Column(
                  children: [
                    Text(item.$2,
                        style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.primary)),
                    const SizedBox(height: 4),
                    Text(item.$1,
                        style: textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant)),
                  ],
                ))
            .toList(),
      ),
    );
  }
}

class _ResumeRow extends StatelessWidget {
  final String label;
  final String value;
  final ColorScheme colorScheme;

  const _ResumeRow(this.label, this.value, this.colorScheme);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Text(
          '$label: ',
          style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
        ),
        Text(
          value,
          style: textTheme.bodySmall
              ?.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}
