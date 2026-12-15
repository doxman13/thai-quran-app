import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import '../providers/thai_text_protection_provider.dart';
import '../services/tazkirul_tafsir_service.dart';
import '../theme/app_theme.dart';

/// Dual-source Tafsir switcher (Al-Mukhtasar & Tazkirul Quran) with
/// editorial `[หมายเหตุ: ...]` callouts and an optional full reader sheet.
class TafsirViewer extends StatefulWidget {
  final String surahId;
  final String? surahName;
  final String verseId;
  final String? shortTafsir;
  final String? shortTafsirSource;
  final String? surahSummaryText;
  final bool isThai;
  final bool allowExpand;
  final bool isModal;

  const TafsirViewer({
    super.key,
    required this.surahId,
    required this.verseId,
    required this.isThai,
    this.surahName,
    this.shortTafsir,
    this.shortTafsirSource,
    this.surahSummaryText,
    this.allowExpand = false,
    this.isModal = false,
  });

  @override
  State<TafsirViewer> createState() => _TafsirViewerState();
}

class _TafsirViewerState extends State<TafsirViewer> {
  final TazkirulTafsirService _service = TazkirulTafsirService();

  SurahTazkirulData? _tazkirulData;
  bool _tazkirulLoading = false;

  int get _surahNum => int.tryParse(widget.surahId) ?? 0;

  @override
  void initState() {
    super.initState();
    unawaited(_service.ensureSourceLoaded());
    _service.sourceNotifier.addListener(_onSourceChanged);
    if (_service.sourceNotifier.value == TafsirSourceId.tazkirul) {
      _loadTazkirulIfNeeded();
    }
  }

  @override
  void didUpdateWidget(TafsirViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surahId != widget.surahId &&
        _service.sourceNotifier.value == TafsirSourceId.tazkirul) {
      _tazkirulData = _service.getCachedSurah(_surahNum);
      _loadTazkirulIfNeeded();
    }
  }

  @override
  void dispose() {
    _service.sourceNotifier.removeListener(_onSourceChanged);
    super.dispose();
  }

  void _onSourceChanged() {
    if (!mounted) return;
    setState(() {});
    if (_service.sourceNotifier.value == TafsirSourceId.tazkirul) {
      _loadTazkirulIfNeeded();
    }
  }

  void _loadTazkirulIfNeeded() {
    final sNum = _surahNum;
    if (sNum < 1 || sNum > 114) return;
    final cached = _service.getCachedSurah(sNum);
    if (cached != null) {
      if (_tazkirulData != cached || _tazkirulLoading) {
        setState(() {
          _tazkirulData = cached;
          _tazkirulLoading = false;
        });
      }
      return;
    }

    setState(() {
      _tazkirulLoading = true;
    });
    _service.loadSurah(sNum).then((loaded) {
      if (!mounted || _surahNum != sNum) return;
      setState(() {
        _tazkirulData = loaded;
        _tazkirulLoading = false;
      });
    });
  }

  void _openExpandedModal(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final colors = settings.getAppColors();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (modalCtx) {
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(modalCtx).height * 0.86,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                  child: Column(
                    children: [
                      Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: colors.borderSoft,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: colors.primaryLight,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: colors.primaryLightBorder,
                              ),
                            ),
                            child: Icon(
                              Icons.menu_book_rounded,
                              size: 18,
                              color: colors.primary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.isThai
                                      ? 'ตัฟซีรและคำอธิบาย'
                                      : 'Tafsir & Commentary',
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textStrong,
                                  ),
                                ),
                                Text(
                                  '${widget.surahName != null && widget.surahName!.isNotEmpty ? '${widget.surahName} · ' : ''}${widget.isThai ? 'อายะฮฺที่' : 'Ayah'} ${widget.surahId}:${widget.verseId}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.notoSansThai(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(modalCtx),
                            icon: Icon(
                              Icons.close_rounded,
                              color: colors.textMuted,
                            ),
                            tooltip: widget.isThai ? 'ปิด' : 'Close',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.borderSoft),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: TafsirViewer(
                      surahId: widget.surahId,
                      surahName: widget.surahName,
                      verseId: widget.verseId,
                      shortTafsir: widget.shortTafsir,
                      shortTafsirSource: widget.shortTafsirSource,
                      surahSummaryText: widget.surahSummaryText,
                      isThai: widget.isThai,
                      allowExpand: false,
                      isModal: true,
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

  Widget _buildTabButton({
    required TafsirSourceId id,
    required String shortType,
    required String bookName,
    required TafsirSourceId activeSource,
    required AppThemeColors colors,
  }) {
    final isSelected = activeSource == id;
    return InkWell(
      onTap: () => unawaited(_service.setSource(id)),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 7),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isSelected ? colors.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              shortType,
              style: GoogleFonts.notoSansThai(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: isSelected ? colors.primary : colors.textMuted,
              ),
            ),
            Text(
              bookName,
              style: GoogleFonts.notoSansThai(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isSelected ? colors.primary : colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProseText({
    required String text,
    required AppThemeColors colors,
    required ThaiTextProtectionProvider thaiProtection,
  }) {
    final isThaiText = RegExp(r'[\u0E00-\u0E7F]').hasMatch(text);
    final protectedText = isThaiText ? thaiProtection.protect(text) : text;
    return SelectableText(
      protectedText,
      style: GoogleFonts.notoSansThai(
        fontSize: widget.isModal ? 17.0 : 15.0,
        height: widget.isModal ? 1.85 : 1.75,
        fontWeight: FontWeight.w400,
        color: colors.foreground,
      ),
    );
  }

  Widget _buildEditorialParagraph({
    required String paragraph,
    required AppThemeColors colors,
    required ThaiTextProtectionProvider thaiProtection,
  }) {
    final segments = splitEditorialNoteSegments(paragraph);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: segments.map((seg) {
        if (!seg.isEditorialNote) {
          return _buildProseText(
            text: seg.text,
            colors: colors,
            thaiProtection: thaiProtection,
          );
        }
        return Container(
          margin: EdgeInsets.symmetric(vertical: widget.isModal ? 10 : 8),
          padding: EdgeInsets.fromLTRB(12, widget.isModal ? 8 : 6, 10, widget.isModal ? 8 : 6),
          decoration: BoxDecoration(
            color: colors.mushafGoldSoft,
            border: Border(
              left: BorderSide(color: colors.mushafGold, width: 2.5),
            ),
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(8),
              bottomRight: Radius.circular(8),
            ),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'หมายเหตุประกอบ: ',
                  style: GoogleFonts.notoSansThai(
                    fontSize: widget.isModal ? 14.5 : 13.5,
                    fontWeight: FontWeight.w700,
                    color: colors.mushafGold,
                  ),
                ),
                TextSpan(
                  text: thaiProtection.protect(seg.text),
                  style: GoogleFonts.notoSansThai(
                    fontSize: widget.isModal ? 14.5 : 13.5,
                    height: 1.7,
                    color: colors.foreground,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final colors = settings.getAppColors();
    final thaiProtection = context.watch<ThaiTextProtectionProvider>();
    final activeSource = _service.sourceNotifier.value;

    final mukhtasarText = (widget.shortTafsir?.trim().isNotEmpty == true)
        ? widget.shortTafsir!.trim()
        : (widget.surahSummaryText?.trim().isNotEmpty == true)
            ? widget.surahSummaryText!.trim()
            : (widget.isThai
                ? 'ไม่มีตัฟซีรเฉพาะสำหรับอายะฮฺนี้'
                : 'Tafsir for this ayah will appear here when available.');

    final tazkirulPassage =
        (_tazkirulData ?? _service.getCachedSurah(_surahNum))
            ?.resolvePassage(widget.verseId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Adaptive 2-Tab Header + Expand Button
        Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.borderSoft)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _buildTabButton(
                        id: TafsirSourceId.mukhtasar,
                        shortType: widget.isThai ? 'ตัฟซีรสั้น' : 'Short',
                        bookName:
                            widget.isThai ? 'อัลมุคตะศ็อร' : 'Al-Mukhtasar',
                        activeSource: activeSource,
                        colors: colors,
                      ),
                      const SizedBox(width: 14),
                      _buildTabButton(
                        id: TafsirSourceId.tazkirul,
                        shortType:
                            widget.isThai ? 'แบบใคร่ครวญ' : 'Reflective',
                        bookName:
                            widget.isThai ? 'ตัซกีรุลกุรอาน' : 'Tazkirul Quran',
                        activeSource: activeSource,
                        colors: colors,
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.allowExpand) ...[
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: () => _openExpandedModal(context),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textMuted,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.open_in_full_rounded, size: 13),
                  label: Text(
                    widget.isThai ? 'ขยาย' : 'Expand',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Content Card
        Container(
          padding: EdgeInsets.all(widget.isModal ? 16 : 12),
          decoration: BoxDecoration(
            color: colors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            border: Border.all(color: colors.mushafGoldBorder.withValues(alpha: 0.65)),
          ),
          child: activeSource == TafsirSourceId.mukhtasar
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.surahName != null &&
                        widget.surahName!.isNotEmpty) ...[
                      Row(
                        children: [
                          Icon(
                            Icons.auto_stories_rounded,
                            size: 14,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${widget.surahName} · ${widget.isThai ? 'อายะฮฺ' : 'Ayah'} ${widget.surahId}:${widget.verseId}',
                              style: GoogleFonts.notoSansThai(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: colors.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Divider(height: 1, color: colors.borderSoft),
                      const SizedBox(height: 8),
                    ],
                    _buildProseText(
                      text: mukhtasarText,
                      colors: colors,
                      thaiProtection: thaiProtection,
                    ),
                  ],
                )
              : _tazkirulLoading
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Center(
                        child: Text(
                          widget.isThai
                              ? 'กำลังโหลดตัฟซีรตัซกีรุลกุรอาน...'
                              : 'Loading Tazkirul Quran commentary...',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 14,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    )
                  : tazkirulPassage != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.only(left: 10, bottom: 8),
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: colors.primary,
                                    width: 2.5,
                                  ),
                                  bottom: BorderSide(
                                    color: colors.borderSoft,
                                    width: 1,
                                  ),
                                ),
                              ),
                              child: Text(
                                tazkirulPassage.isMultiVerseRange
                                    ? (widget.isThai
                                        ? 'อธิบายรวมช่วงอายะฮฺ ${tazkirulPassage.verseRange}'
                                        : 'Combined Commentary: Verses ${tazkirulPassage.verseRange}')
                                    : (widget.isThai
                                        ? 'คำอธิบายอายะฮฺ ${tazkirulPassage.verseRange}'
                                        : 'Commentary on Verse ${tazkirulPassage.verseRange}'),
                                style: GoogleFonts.notoSansThai(
                                  fontSize: widget.isModal ? 14.5 : 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                            ...tazkirulPassage.paragraphs
                                .asMap()
                                .entries
                                .map((entry) {
                              return Padding(
                                padding: EdgeInsets.only(
                                  bottom: entry.key <
                                          tazkirulPassage.paragraphs.length - 1
                                      ? (widget.isModal ? 14 : 10)
                                      : 0,
                                ),
                                child: _buildEditorialParagraph(
                                  paragraph: entry.value,
                                  colors: colors,
                                  thaiProtection: thaiProtection,
                                ),
                              );
                            }),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.isThai
                                  ? 'ช่วงท้ายของซูเราะฮฺนี้ไม่มีคำอธิบายแยกในต้นฉบับตัซกีรุลกุรอาน (ผู้เขียนอธิบายรวมไว้ในชุดอายะฮฺก่อนหน้าแล้ว)'
                                  : 'No separate Tazkirul Quran note is mapped for this trailing verse in the source edition.',
                              style: GoogleFonts.notoSansThai(
                                fontSize: widget.isModal ? 15.0 : 14.0,
                                height: 1.7,
                                color: colors.foreground,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: () =>
                                  unawaited(_service.setSource(TafsirSourceId.mukhtasar)),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                foregroundColor: colors.primary,
                              ),
                              child: Text(
                                widget.isThai
                                    ? 'ดูคำอธิบายในอัลมุคตะศ็อร →'
                                    : 'View in Al-Mukhtasar →',
                                style: GoogleFonts.notoSansThai(
                                  fontSize: widget.isModal ? 14.5 : 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
        ),
        const SizedBox(height: 6),

        // Source Footer
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            activeSource == TafsirSourceId.mukhtasar
                ? (widget.shortTafsirSource?.trim().isNotEmpty == true
                    ? '${widget.isThai ? 'แหล่งที่มา: ' : 'Source: '}${widget.shortTafsirSource}'
                    : (widget.isThai
                        ? 'แหล่งที่มา: อัลมุคตะศ็อร ฟี ตัฟซีร'
                        : 'Source: Al-Mukhtasar fi Tafsir'))
                : (widget.isThai
                    ? 'แหล่งที่มา: ตัซกีรุลกุรอาน (Tazkirul Quran) · เมาลานา วะฮีดุดดีน ข่าน'
                    : 'Source: Tazkirul Quran · Maulana Wahiduddin Khan'),
            style: GoogleFonts.notoSansThai(
              fontSize: 11,
              color: colors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}
