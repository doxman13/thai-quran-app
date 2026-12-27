// lib/screens/hifz_mushaf_range_picker_screen.dart
//
// Full-screen visual Mushaf verse range picker.
// Lets users browse the Mushaf, flip pages, and tap verses to select
// a start and end ayah range visually instead of picking raw numbers.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../data/medina_mushaf_pages.dart';

import '../data/quran_foundation_repository.dart';
import '../data/quran_repository.dart';
import '../models/mushaf_models.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';
import 'mushaf_reader_screen.dart';
import '../widgets/mushaf_edition_picker_sheet.dart';
import '../widgets/mushaf_page_skeleton.dart';
import '../widgets/surah_picker_sheet.dart';

/// Result returned from the visual range picker.
class HifzMushafRangePickerResult {
  final int surah;
  final int startVerse;
  final int endVerse;
  final int page;

  const HifzMushafRangePickerResult({
    required this.surah,
    required this.startVerse,
    required this.endVerse,
    required this.page,
  });
}

class HifzMushafRangePickerScreen extends StatefulWidget {
  final QuranRepository quranRepository;
  final QuranFoundationRepository foundationRepository;
  final int initialSurah;
  final int? initialStartVerse;
  final int? initialEndVerse;
  final int? initialPage;
  final int? mushafId;

  const HifzMushafRangePickerScreen({
    super.key,
    required this.quranRepository,
    required this.foundationRepository,
    this.initialSurah = 1,
    this.initialStartVerse,
    this.initialEndVerse,
    this.initialPage,
    this.mushafId,
  });

  @override
  State<HifzMushafRangePickerScreen> createState() =>
      _HifzMushafRangePickerScreenState();
}

class _HifzMushafRangePickerScreenState
    extends State<HifzMushafRangePickerScreen> {
  late int _mushafId;
  late int _currentPage;
  late int _selectedSurah;
  int? _startVerse;
  int? _endVerse;
  // 0 = next tap picks the Start verse, 1 = next tap picks the End verse.
  int _selectionStep = 0;
  Set<String> _highlightedVerseKeys = {};
  bool _isBarCollapsed = false;
  late final PageController _pageController;

  MushafReadingProvider? _maybeMushafProvider({bool listen = false}) {
    try {
      return Provider.of<MushafReadingProvider>(context, listen: listen);
    } catch (_) {
      return null;
    }
  }

  int get _totalPages => getPagesCountForMushaf(_mushafId);

  @override
  void initState() {
    super.initState();
    final providerMushaf = _maybeMushafProvider()?.displayMushafId;
    final candidateMushaf = widget.mushafId ?? providerMushaf ?? 2;
    _mushafId =
        visibleMushafTypeIds.contains(candidateMushaf) ? candidateMushaf : 2;
    _selectedSurah = widget.initialSurah;
    _startVerse = widget.initialStartVerse;
    _endVerse = widget.initialEndVerse ?? widget.initialStartVerse;

    final maxPages = getPagesCountForMushaf(_mushafId);
    if (widget.initialPage != null &&
        widget.initialPage! >= 1 &&
        widget.initialPage! <= maxPages) {
      _currentPage = widget.initialPage!;
    } else if (_startVerse != null) {
      _currentPage = getMedinaMushafPageNumber(
        _selectedSurah,
        _startVerse!,
        mushafId: _mushafId,
      );
    } else {
      _currentPage = getMedinaMushafPageNumber(
        _selectedSurah,
        1,
        mushafId: _mushafId,
      );
    }

    // Page-targeted pickers don't pass a surah. Derive the header surah from
    // the page so it never says "Surah 1" while showing page 300.
    if (_startVerse == null) {
      final pageData = getMedinaMushafPageData(
        _currentPage,
        mushafId: _mushafId,
      );
      if (pageData.isNotEmpty) {
        _selectedSurah = pageData.first['surah']!;
      }
    }

    _pageController = PageController(
      initialPage: (_currentPage - 1).clamp(0, maxPages - 1),
    );
    _updateHighlightedKeys();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _updateHighlightedKeys() {
    if (_startVerse == null) {
      _highlightedVerseKeys = {};
      return;
    }
    final s = _startVerse!;
    final e = _endVerse ?? _startVerse!;
    final minV = s < e ? s : e;
    final maxV = s < e ? e : s;
    _highlightedVerseKeys = {
      for (int v = minV; v <= maxV; v++) '$_selectedSurah:$v'
    };
  }

  void _handleVerseTap(String verseKey) {
    final parts = verseKey.split(':');
    if (parts.length != 2) return;
    final surah = int.tryParse(parts[0]);
    final verse = int.tryParse(parts[1]);
    if (surah == null || verse == null) return;

    setState(() {
      if (_selectionStep == 0 ||
          _startVerse == null ||
          surah != _selectedSurah) {
        // Step 1: the first tap always sets a brand-new Start verse, so no
        // "Reset" press is needed even when the screen opened with a range.
        _selectedSurah = surah;
        _startVerse = verse;
        _endVerse = verse;
        _selectionStep = 1;
        HapticFeedback.lightImpact();
      } else {
        // Step 2: set the End verse (auto-sort if tapped before the start).
        if (verse >= _startVerse!) {
          _endVerse = verse;
        } else {
          _endVerse = _startVerse;
          _startVerse = verse;
        }
        _selectionStep = 0;
        HapticFeedback.mediumImpact();
      }
      _updateHighlightedKeys();
    });
  }

  void _resetSelection() {
    setState(() {
      _startVerse = null;
      _endVerse = null;
      _selectionStep = 0;
      _highlightedVerseKeys = {};
    });
    HapticFeedback.selectionClick();
  }

  void _confirmSelection() {
    if (_startVerse == null) return;
    final s = _startVerse!;
    final e = _endVerse ?? _startVerse!;
    final minV = s < e ? s : e;
    final maxV = s < e ? e : s;
    final page = getMedinaMushafPageNumber(
      _selectedSurah,
      minV,
      mushafId: _mushafId,
    );

    Navigator.pop(
      context,
      HifzMushafRangePickerResult(
        surah: _selectedSurah,
        startVerse: minV,
        endVerse: maxV,
        page: page,
      ),
    );
  }

  void _switchMushaf(int newMushafId) {
    if (_mushafId == newMushafId) return;
    final mappedPage = _startVerse != null
        ? getMedinaMushafPageNumber(
            _selectedSurah,
            _startVerse!,
            mushafId: newMushafId,
          )
        : mapMushafPageBetweenEditions(
            _currentPage,
            fromMushafId: _mushafId,
            toMushafId: newMushafId,
          );
    setState(() {
      _mushafId = newMushafId;
      _currentPage = mappedPage;
      if (_startVerse == null) {
        final pageData = getMedinaMushafPageData(
          mappedPage,
          mushafId: newMushafId,
        );
        if (pageData.isNotEmpty) {
          _selectedSurah = pageData.first['surah']!;
        }
      }
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(mappedPage - 1);
    }
    final mushafProv = _maybeMushafProvider();
    if (mushafProv != null) {
      unawaited(mushafProv.setDisplayMushafId(newMushafId));
    }
    unawaited(context.read<SettingsProvider>().setPreferredMushafId(newMushafId));
  }

  Future<void> _showEditionPicker() async {
    final mushafProv = _maybeMushafProvider();
    if (mushafProv == null) return;
    final settings = context.read<SettingsProvider>();
    await MushafEditionPickerSheet.show(
      context,
      colors: settings.getAppColors(),
      repository: widget.foundationRepository,
      selectedMushafId: _mushafId,
      onMushafChanged: _switchMushaf,
    );
  }

  Future<void> _showSurahSelector() async {
    final isThai = context.read<SettingsProvider>().languageCode == 'th';
    final picked = await SurahPickerSheet.show(
      context,
      selectedSurah: _selectedSurah,
      title: isThai ? 'เลือกซูเราะฮฺ' : 'Select Surah',
    );
    if (picked == null || !mounted) return;

    final startPage = getMedinaMushafPageNumber(
      picked,
      1,
      mushafId: _mushafId,
    );
    setState(() {
      _selectedSurah = picked;
      _currentPage = startPage;
      // A range from the previous Surah is no longer meaningful.
      _startVerse = null;
      _endVerse = null;
      _selectionStep = 0;
      _highlightedVerseKeys = {};
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(startPage - 1);
    }
  }

  void _showPageJumpDialog() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.read<SettingsProvider>().languageCode == 'th';
    final controller = TextEditingController(text: '$_currentPage');

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text(
            isThai ? 'ไปยังหน้าที่' : 'Jump to Page',
            style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(
              hintText: '1 - $_totalPages',
              filled: true,
              fillColor: colorScheme.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(isThai ? 'ยกเลิก' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final page = int.tryParse(controller.text);
                if (page != null && page >= 1 && page <= _totalPages) {
                  Navigator.pop(ctx);
                  setState(() {
                    _currentPage = page;
                    if (_startVerse == null) {
                      final pageData = getMedinaMushafPageData(
                        page,
                        mushafId: _mushafId,
                      );
                      if (pageData.isNotEmpty) {
                        _selectedSurah = pageData.first['surah']!;
                      }
                    }
                  });
                  if (_pageController.hasClients) {
                    _pageController.jumpToPage(page - 1);
                  }
                }
              },
              child: Text(isThai ? 'ไป' : 'Go'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMushafPickerPage(BuildContext context, int pageNumber) {
    final mushafProv = _maybeMushafProvider(listen: true);
    final v4Tajweed = mushafProv?.v4TajweedEnabled ?? false;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeMushafId = _mushafId;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availWidth = constraints.maxWidth;
        final isTablet = constraints.maxWidth > 600 || constraints.maxHeight > 900;
        final double paddedWidth =
            isTablet ? availWidth.clamp(300.0, 600.0) : availWidth;

        return Center(
          child: SizedBox(
            width: paddedWidth,
            height: constraints.maxHeight,
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 3.0,
              child: FutureBuilder<MushafPage>(
                future: widget.foundationRepository.fetchPage(
                  mushafId: activeMushafId,
                  pageNumber: pageNumber,
                  isDark: isDark,
                  v4Tajweed: v4Tajweed,
                ),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const FittedBox(
                      fit: BoxFit.contain,
                      child: MushafPageSkeleton(),
                    );
                  }
                  final mushafPage = snapshot.data!;
                  final layout = MushafLayoutProfile.forMushaf(activeMushafId);
                  final fontFamily = widget.foundationRepository.getFontFamily(
                    activeMushafId,
                    pageNumber,
                    isDark: isDark,
                    v4Tajweed: v4Tajweed,
                  );
                  final bottomFrameSurah = inferBottomSurahFrameForPage(
                    mushafPage,
                    activeMushafId,
                  );

                  final surahStartsByLine = <int, List<String>>{};
                  for (final v in mushafPage.verses) {
                    if (v.verseId != '1' || v.words.isEmpty) continue;
                    surahStartsByLine
                        .putIfAbsent(v.words.first.lineNumber, () => [])
                        .add(v.surahId);
                  }
                  final verseEndWords = <MushafWord>{};
                  for (final v in mushafPage.verses) {
                    if (v.words.isNotEmpty) verseEndWords.add(v.words.last);
                  }

                  return Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: layout.horizontalPadding,
                      vertical: 8.0,
                    ),
                    child: FittedBox(
                      fit: BoxFit.contain,
                      alignment: Alignment.center,
                      child: SizedBox(
                        width: layout.pageWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final line in mushafPage.lines) ...[
                              for (final sid in surahStartsByLine[
                                      line.first.lineNumber] ??
                                  const <String>[])
                                QcfSurahHeader(
                                  surahNumber: int.tryParse(sid) ?? 0,
                                  colors: AppTheme.colors(isDark: isDark),
                                  showSurahFrame: shouldShowSurahFrameAboveLine(
                                    activeMushafId,
                                    sid,
                                    line.first.lineNumber,
                                  ),
                                  showBismillahText: true,
                                  isIndoPak: isIndoPak15Layout(activeMushafId),
                                ),
                              MushafLine(
                                line: line,
                                fontFamily: fontFamily,
                                mushafId: activeMushafId,
                                pageNumber: mushafPage.pageNumber,
                                lineWidth: layout.lineWidth,
                                lineHeight: layout.lineHeight,
                                lineVerticalPadding: layout.lineVerticalPadding,
                                wordPadding: layout.wordPadding,
                                verseEndWords: verseEndWords,
                                surahStartsByLine: surahStartsByLine,
                                highlightedVerseKey: null,
                                highlightedVerseKeys: _highlightedVerseKeys,
                                enableVerseTap: true,
                                onVerseTap: _handleVerseTap,
                                onVerseLongPressStart: (_) {},
                                onVerseLongPress: (_) {},
                              ),
                            ],
                            if (bottomFrameSurah != null)
                              QcfSurahHeader(
                                surahNumber: bottomFrameSurah,
                                colors: AppTheme.colors(isDark: isDark),
                                showSurahFrame: true,
                                showBismillahText: false,
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';

    final surahName =
        widget.quranRepository.getSurahName(_selectedSurah.toString());
    final hasSelection = _startVerse != null;
    final isRangeComplete = _startVerse != null && _endVerse != null;

    final s = _startVerse ?? 1;
    final e = _endVerse ?? s;
    final minV = s < e ? s : e;
    final maxV = s < e ? e : s;
    final verseCount = hasSelection ? (maxV - minV + 1) : 0;
    final startPage = hasSelection
        ? getMedinaMushafPageNumber(
            _selectedSurah,
            minV,
            mushafId: _mushafId,
          )
        : _currentPage;
    final endPage = hasSelection
        ? getMedinaMushafPageNumber(
            _selectedSurah,
            maxV,
            mushafId: _mushafId,
          )
        : _currentPage;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Material(
            elevation: 0,
            borderRadius: BorderRadius.circular(20),
            color: colorScheme.surfaceContainerLow,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                  width: 1,
                ),
              ),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeInOut,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: _isBarCollapsed
                      ? _buildCollapsedBar(
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                          isThai: isThai,
                          surahName: surahName,
                          hasSelection: hasSelection,
                          isRangeComplete: isRangeComplete,
                          minV: minV,
                          maxV: maxV,
                          verseCount: verseCount,
                        )
                      : _buildExpandedBar(
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                          isThai: isThai,
                          surahName: surahName,
                          hasSelection: hasSelection,
                          isRangeComplete: isRangeComplete,
                          minV: minV,
                          maxV: maxV,
                          verseCount: verseCount,
                          startPage: startPage,
                          endPage: endPage,
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsedBar({
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required bool isThai,
    required String surahName,
    required bool hasSelection,
    required bool isRangeComplete,
    required int minV,
    required int maxV,
    required int verseCount,
  }) {
    return InkWell(
      onTap: () => setState(() => _isBarCollapsed = false),
      borderRadius: BorderRadius.circular(16),
      child: Row(
        children: [
          Icon(
            hasSelection
                ? Icons.bookmark_added_rounded
                : Icons.touch_app_rounded,
            color: colorScheme.primary,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              hasSelection
                  ? '$surahName ${isRangeComplete ? '$minV–$maxV ($verseCount ${isThai ? 'อายะฮฺ' : 'ayat'})' : '${isThai ? 'เริ่ม' : 'Start'} $minV'}'
                  : (isThai
                      ? 'แตะเลือกอายะฮฺบนหน้ามุศหัฟ'
                      : 'Tap verses on page to select'),
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (hasSelection) ...[
            IconButton(
              icon: const Icon(Icons.refresh_rounded, size: 18),
              tooltip: isThai ? 'รีเซ็ต' : 'Reset',
              visualDensity: VisualDensity.compact,
              onPressed: _resetSelection,
            ),
            IconButton.filled(
              icon: const Icon(Icons.check_rounded, size: 18),
              tooltip: isThai ? 'ยืนยัน' : 'Confirm',
              visualDensity: VisualDensity.compact,
              onPressed: _confirmSelection,
            ),
          ],
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 22),
            tooltip: isThai ? 'ขยายกล่อง' : 'Expand',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _isBarCollapsed = false),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedBar({
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required bool isThai,
    required String surahName,
    required bool hasSelection,
    required bool isRangeComplete,
    required int minV,
    required int maxV,
    required int verseCount,
    required int startPage,
    required int endPage,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildStepSelector(colorScheme, textTheme, isThai),
        const SizedBox(height: 12),
        if (!hasSelection) ...[
          Row(
            children: [
              Icon(Icons.touch_app_rounded,
                  color: colorScheme.primary, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isThai
                          ? 'แตะอายะฮฺเพื่อกำหนดจุดเริ่มต้น'
                          : 'Tap an ayah to set range start',
                      style: textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      isThai
                          ? 'ปัดซ้าย-ขวาเพื่อเปิดหน้า หรือเปลี่ยนซูเราะฮฺด้านบน'
                          : 'Swipe left/right to browse, or jump to surah above',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 22),
                tooltip: isThai ? 'ย่อกล่อง' : 'Collapse',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _isBarCollapsed = true),
              ),
            ],
          ),
        ] else ...[
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.bookmark_added_rounded,
                  color: colorScheme.onPrimaryContainer,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      surahName,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.primary,
                      ),
                    ),
                    Text(
                      isRangeComplete
                          ? '${isThai ? 'อายะฮฺ' : 'Ayat'} $minV – $maxV ($verseCount ${isThai ? 'อายะฮฺ' : 'verses'} · ${isThai ? 'หน้า' : 'P.'} $startPage${startPage != endPage ? '–$endPage' : ''})'
                          : '${isThai ? 'อายะฮฺเริ่ม' : 'Start Ayah'}: $minV · ${isThai ? 'แตะอายะฮฺสิ้นสุด' : 'Tap ending ayah'}',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 22),
                tooltip: isThai ? 'ย่อกล่อง' : 'Collapse',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _isBarCollapsed = true),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _resetSelection,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(isThai ? 'รีเซ็ต' : 'Reset'),
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _confirmSelection,
                  icon: const Icon(Icons.check_rounded, size: 20),
                  label: Text(
                    isRangeComplete
                        ? (isThai ? 'ยืนยันช่วงนี้' : 'Confirm Range')
                        : (isThai
                            ? 'เลือก 1 อายะฮฺนี้'
                            : 'Select Single Ayah'),
                  ),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildStepSelector(
    ColorScheme colorScheme,
    TextTheme textTheme,
    bool isThai,
  ) {
    final endEnabled = _startVerse != null;
    return Row(
      children: [
        Expanded(
          child: _buildStepPill(
            colorScheme: colorScheme,
            textTheme: textTheme,
            active: _selectionStep == 0,
            enabled: true,
            icon: Icons.trip_origin_rounded,
            label: isThai ? '1. จุดเริ่มต้น' : '1. Start',
            onTap: () => setState(() => _selectionStep = 0),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildStepPill(
            colorScheme: colorScheme,
            textTheme: textTheme,
            active: _selectionStep == 1,
            enabled: endEnabled,
            icon: Icons.adjust_rounded,
            label: isThai ? '2. จุดสิ้นสุด' : '2. End',
            onTap: endEnabled
                ? () => setState(() => _selectionStep = 1)
                : null,
          ),
        ),
      ],
    );
  }

  Widget _buildStepPill({
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required bool active,
    required bool enabled,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) {
    final highlighted = active && enabled;
    final foreground = !enabled
        ? colorScheme.onSurfaceVariant.withValues(alpha: 0.4)
        : highlighted
            ? colorScheme.onPrimaryContainer
            : colorScheme.onSurfaceVariant;
    return Material(
      color: highlighted
          ? colorScheme.primaryContainer.withValues(alpha: 0.6)
          : colorScheme.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: highlighted
                  ? colorScheme.primary.withValues(alpha: 0.6)
                  : colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: highlighted ? colorScheme.primary : foreground,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isThai = context.watch<SettingsProvider>().languageCode == 'th';

    final surahName =
        widget.quranRepository.getSurahName(_selectedSurah.toString());

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        centerTitle: false,
        title: InkWell(
          onTap: _showSurahSelector,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  surahName,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.arrow_drop_down_rounded,
                    color: colorScheme.primary, size: 24),
              ],
            ),
          ),
        ),
        actions: [
          if (_maybeMushafProvider() != null)
            IconButton(
              tooltip:
                  isThai ? 'เปลี่ยนฉบับมุศหัฟ' : 'Mushaf Edition',
              onPressed: _showEditionPicker,
              icon: Icon(
                Icons.menu_book_rounded,
                size: 20,
                color: colorScheme.primary,
              ),
            ),
          TextButton.icon(
            onPressed: _showPageJumpDialog,
            icon: const Icon(Icons.auto_stories_outlined, size: 18),
            label: Text(
              '${isThai ? 'หน้า' : 'P.'} $_currentPage',
              style: textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.primary,
              ),
            ),
            style: TextButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: true,
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                reverse: true,
                itemCount: _totalPages,
                onPageChanged: (index) {
                  final page = index + 1;
                  setState(() {
                    _currentPage = page;
                    if (_startVerse == null) {
                      final pageData = getMedinaMushafPageData(
                        page,
                        mushafId: _mushafId,
                      );
                      if (pageData.isNotEmpty) {
                        _selectedSurah = pageData.first['surah']!;
                      }
                    }
                  });
                },
                itemBuilder: (context, index) {
                  final pageNumber = index + 1;
                  return _buildMushafPickerPage(context, pageNumber);
                },
              ),
            ),
            _buildBottomBar(context),
          ],
        ),
      ),
    );
  }
}
