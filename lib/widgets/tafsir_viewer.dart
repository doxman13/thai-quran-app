import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../data/offline_surah_names.dart';
import '../providers/settings_provider.dart';
import '../providers/thai_text_protection_provider.dart';
import '../providers/translation_manager_provider.dart';
import '../screens/ibn_kathir_reader_screen.dart';
import '../services/ibn_kathir_audio_controller.dart';
import '../services/ibn_kathir_tafsir_service.dart';
import '../services/tafsir_book_audio_service.dart';
import '../services/tafsir_book_sync_service.dart';
import '../services/tazkirul_tafsir_service.dart';
import '../shared/quran_translation_helper.dart';
import '../theme/app_theme.dart';
import '../theme/thai_reading_typography.dart';
import 'offline_tafsir_sheet.dart';

/// Multi-source Tafsir switcher (Al-Mukhtasar, Tazkirul Quran & Ibn Kathir)
/// with editorial `[หมายเหตุ: ...]` callouts, an optional full reader sheet,
/// and a dedicated full-screen book reader for Ibn Kathir.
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

  /// Maps an effective primary translation language (`'th'`, `'en'`, `'ms'`, ...)
  /// to the Tafsir dataset language (`'th'` or `'en'`).
  static String resolveTafsirLanguage(String effectiveTranslationLang) =>
      effectiveTranslationLang == 'th' ? 'th' : 'en';

  @override
  State<TafsirViewer> createState() => _TafsirViewerState();
}

class _TafsirViewerState extends State<TafsirViewer> {
  final TazkirulTafsirService _service = TazkirulTafsirService();
  final IbnKathirTafsirService _ibnKathirService =
      IbnKathirTafsirService.instance;

  SurahTazkirulData? _tazkirulData;
  bool _tazkirulLoading = false;
  TazkirulLoadException? _tazkirulError;

  SurahIbnKathirData? _ibnKathirData;
  bool _ibnKathirLoading = false;
  IbnKathirLoadException? _ibnKathirError;
  double _ibnKathirProgress = 0.0;
  String _modalLastSentKey = '';
  double _modalLastSentRatio = 0.0;
  bool _modalCompletedSent = false;

  String _activeTafsirLang = 'th';
  bool _didInitDeps = false;

  int get _surahNum => int.tryParse(widget.surahId) ?? 0;

  String _resolveTafsirLang({bool listen = false}) {
    try {
      final settings = Provider.of<SettingsProvider>(context, listen: listen);
      TranslationManagerProvider? transManager;
      try {
        transManager = Provider.of<TranslationManagerProvider>(
          context,
          listen: false,
        );
      } catch (_) {}
      final effective = resolveEffectiveTranslationLanguage(
        context,
        settings: settings,
        transManager: transManager,
      );
      return TafsirViewer.resolveTafsirLanguage(effective);
    } catch (_) {
      return widget.isThai ? 'th' : 'en';
    }
  }

  @override
  void initState() {
    super.initState();
    _activeTafsirLang = widget.isThai ? 'th' : 'en';
    unawaited(_service.ensureSourceLoaded());
    _service.sourceNotifier.addListener(_onSourceChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextLang = _resolveTafsirLang(listen: true);
    final langChanged = _activeTafsirLang != nextLang;
    if (!_didInitDeps || langChanged) {
      _didInitDeps = true;
      _activeTafsirLang = nextLang;
      final activeSource = _service.sourceNotifier.value;
      if (langChanged) {
        _tazkirulData = _service.getCachedSurah(_surahNum, lang: nextLang);
        _tazkirulError = null;
        _ibnKathirData =
            _ibnKathirService.getCachedSurah(_surahNum, lang: nextLang);
        _ibnKathirError = null;
        _ibnKathirProgress = 0.0;
      }
      if (activeSource == TafsirSourceId.tazkirul) {
        _loadTazkirulIfNeeded();
      } else if (activeSource == TafsirSourceId.ibnKathir) {
        _loadIbnKathirIfNeeded();
      }
    }
  }

  @override
  void didUpdateWidget(TafsirViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final activeSource = _service.sourceNotifier.value;
    if (oldWidget.surahId != widget.surahId) {
      if (activeSource == TafsirSourceId.tazkirul) {
        _tazkirulData =
            _service.getCachedSurah(_surahNum, lang: _activeTafsirLang);
        _tazkirulError = null;
        _loadTazkirulIfNeeded();
      } else if (activeSource == TafsirSourceId.ibnKathir) {
        _ibnKathirData =
            _ibnKathirService.getCachedSurah(_surahNum, lang: _activeTafsirLang);
        _ibnKathirError = null;
        _ibnKathirProgress = 0.0;
        _loadIbnKathirIfNeeded();
      }
    } else if (oldWidget.verseId != widget.verseId &&
        activeSource == TafsirSourceId.ibnKathir) {
      unawaited(_refreshIbnKathirProgress());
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
    final activeSource = _service.sourceNotifier.value;
    if (activeSource == TafsirSourceId.tazkirul) {
      _loadTazkirulIfNeeded();
    } else if (activeSource == TafsirSourceId.ibnKathir) {
      _loadIbnKathirIfNeeded();
    }
  }

  void _loadTazkirulIfNeeded({bool forceRefresh = false}) {
    final sNum = _surahNum;
    final lang = _activeTafsirLang;
    if (sNum < 1 || sNum > 114) return;
    if (!forceRefresh) {
      final cached = _service.getCachedSurah(sNum, lang: lang);
      if (cached != null) {
        if (_tazkirulData != cached ||
            _tazkirulLoading ||
            _tazkirulError != null) {
          setState(() {
            _tazkirulData = cached;
            _tazkirulLoading = false;
            _tazkirulError = null;
          });
        }
        return;
      }
    }

    setState(() {
      _tazkirulLoading = true;
      _tazkirulError = null;
    });
    _service.loadSurah(sNum, lang: lang, forceRefresh: forceRefresh).then(
      (loaded) {
        if (!mounted || _surahNum != sNum || _activeTafsirLang != lang) return;
        setState(() {
          _tazkirulData = loaded;
          _tazkirulLoading = false;
          _tazkirulError = null;
        });
      },
      onError: (Object err) {
        if (!mounted || _surahNum != sNum || _activeTafsirLang != lang) return;
        setState(() {
          _tazkirulLoading = false;
          _tazkirulError = err is TazkirulLoadException
              ? err
              : TazkirulLoadException(
                  surahId: sNum,
                  lang: lang,
                  isOffline: true,
                  message: err.toString(),
                );
        });
      },
    );
  }

  void _loadIbnKathirIfNeeded({bool forceRefresh = false}) {
    final sNum = _surahNum;
    final lang = _activeTafsirLang;
    if (sNum < 1 || sNum > 114) return;
    if (!forceRefresh) {
      final cached = _ibnKathirService.getCachedSurah(sNum, lang: lang);
      if (cached != null) {
        if (_ibnKathirData != cached ||
            _ibnKathirLoading ||
            _ibnKathirError != null) {
          setState(() {
            _ibnKathirData = cached;
            _ibnKathirLoading = false;
            _ibnKathirError = null;
          });
        }
        unawaited(_refreshIbnKathirProgress());
        return;
      }
    }

    setState(() {
      _ibnKathirLoading = true;
      _ibnKathirError = null;
    });
    _ibnKathirService
        .loadSurah(sNum, lang: lang, forceRefresh: forceRefresh)
        .then(
      (loaded) {
        if (!mounted || _surahNum != sNum || _activeTafsirLang != lang) return;
        setState(() {
          _ibnKathirData = loaded;
          _ibnKathirLoading = false;
          _ibnKathirError = null;
        });
        unawaited(_refreshIbnKathirProgress());
      },
      onError: (Object err) {
        if (!mounted || _surahNum != sNum || _activeTafsirLang != lang) return;
        setState(() {
          _ibnKathirLoading = false;
          _ibnKathirError = err is IbnKathirLoadException
              ? err
              : IbnKathirLoadException(
                  surahId: sNum,
                  isOffline: true,
                  message: err.toString(),
                );
        });
      },
    );
  }

  Future<void> _refreshIbnKathirProgress() async {
    final sNum = _surahNum;
    final lang = _activeTafsirLang;
    final data = _ibnKathirData ??
        _ibnKathirService.getCachedSurah(sNum, lang: lang);
    final passage = data?.resolvePassage(sNum, widget.verseId);
    if (passage == null) {
      if (mounted && _ibnKathirProgress != 0.0) {
        setState(() => _ibnKathirProgress = 0.0);
      }
      return;
    }
    final progress =
        await _ibnKathirService.getProgress(sNum, passage.id, lang: lang);
    if (!mounted || _surahNum != sNum || _activeTafsirLang != lang) return;
    if ((progress - _ibnKathirProgress).abs() >= 0.005) {
      setState(() => _ibnKathirProgress = progress);
    }
  }

  Future<void> _openIbnKathirBookReader() async {
    final sNum = _surahNum;
    final lang = _activeTafsirLang;
    if (sNum < 1 || sNum > 114) return;
    final localizedSurahName = lang == 'en'
        ? (offlineSurahNamesEn[widget.surahId] ?? widget.surahName)
        : (offlineSurahNamesTh[widget.surahId] ?? widget.surahName);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => IbnKathirReaderScreen(
          surahId: sNum,
          surahName: localizedSurahName,
          initialVerseId: widget.verseId,
          preloadedData: _ibnKathirData ??
              _ibnKathirService.getCachedSurah(sNum, lang: lang),
          isThai: widget.isThai,
          tafsirLang: lang,
        ),
      ),
    );
    if (mounted) {
      await _refreshIbnKathirProgress();
    }
  }

  void _handleModalScroll(ScrollNotification notification) {
    if (notification is! ScrollUpdateNotification) return;
    if (_service.sourceNotifier.value != TafsirSourceId.ibnKathir) return;
    final maxScroll = notification.metrics.maxScrollExtent;
    if (maxScroll <= 40) return;
    final sNum = _surahNum;
    if (sNum < 1 || sNum > 114) return;
    final data = _ibnKathirData ??
        _ibnKathirService.getCachedSurah(sNum, lang: _activeTafsirLang);
    final passage = data?.resolvePassage(sNum, widget.verseId);
    if (passage == null) return;

    final ratio = (notification.metrics.pixels / maxScroll).clamp(0.0, 1.0);
    if (ratio < 0.03) return;
    final pKey = passage.passageKeyFor(sNum);
    if (_modalLastSentKey != pKey) {
      _modalLastSentKey = pKey;
      _modalLastSentRatio = 0.0;
      _modalCompletedSent = false;
    }
    final hitComplete = ratio >= 0.92 && !_modalCompletedSent;
    if (!hitComplete && (ratio - _modalLastSentRatio).abs() < 0.02) return;
    _modalLastSentRatio = ratio;
    if (hitComplete) _modalCompletedSent = true;

    unawaited(
      _ibnKathirService.saveProgress(
        sNum,
        passage.id,
        ratio,
        lang: _activeTafsirLang,
      ),
    );
    try {
      final sync = Provider.of<TafsirBookSyncService>(context, listen: false);
      sync.updateState(
        lastSurahId: sNum,
        lastPassageKey: pKey,
        lastVerseRange: passage.verseRange,
        scrollRatio: ratio,
        debounce: const Duration(milliseconds: 900),
      );
      if (hitComplete) {
        unawaited(
          sync.markPassageCompleted(
            passageKey: pKey,
            surahId: sNum,
            verseRange: passage.verseRange,
            completedVia: 'read',
          ),
        );
      }
    } catch (_) {
      // Provider optional in isolated widget tests.
    }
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
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      _handleModalScroll(n);
                      return false;
                    },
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
    final thaiFont = context.watch<SettingsProvider>().thaiFontFamily;
    return SelectableText(
      protectedText,
      style: isThaiText
          ? thaiReadingTextStyle(
              thaiFont,
              fontSize: widget.isModal ? 17.0 : 15.0,
              height: widget.isModal ? 1.85 : 1.75,
              fontWeight: FontWeight.w400,
              color: colors.foreground,
            )
          : GoogleFonts.notoSans(
              fontSize: widget.isModal ? 16.0 : 14.5,
              height: widget.isModal ? 1.7 : 1.62,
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
    final isContentThai = _activeTafsirLang == 'th';
    final thaiFont = context.watch<SettingsProvider>().thaiFontFamily;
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
        final noteText = isContentThai
            ? thaiProtection.protect(seg.text)
            : seg.text;
        return Container(
          margin: EdgeInsets.symmetric(vertical: widget.isModal ? 10 : 8),
          padding: EdgeInsets.fromLTRB(
            12,
            widget.isModal ? 8 : 6,
            10,
            widget.isModal ? 8 : 6,
          ),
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
                  text: isContentThai ? 'หมายเหตุประกอบ: ' : 'Note: ',
                  style: isContentThai
                      ? GoogleFonts.notoSansThai(
                          fontSize: widget.isModal ? 14.5 : 13.5,
                          fontWeight: FontWeight.w700,
                          color: colors.mushafGold,
                        )
                      : GoogleFonts.notoSans(
                          fontSize: widget.isModal ? 14.0 : 13.0,
                          fontWeight: FontWeight.w700,
                          color: colors.mushafGold,
                        ),
                ),
                TextSpan(
                  text: noteText,
                  style: isContentThai
                      ? thaiReadingTextStyle(
                          thaiFont,
                          fontSize: widget.isModal ? 14.5 : 13.5,
                          height: 1.7,
                          color: colors.foreground,
                        )
                      : GoogleFonts.notoSans(
                          fontSize: widget.isModal ? 14.0 : 13.0,
                          height: 1.6,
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

  Widget _buildIbnKathirMetaBadge({
    required IconData icon,
    required String label,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: GoogleFonts.notoSansThai(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIbnKathirContent({
    required AppThemeColors colors,
    required ThaiTextProtectionProvider thaiProtection,
  }) {
    if (_ibnKathirLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              widget.isThai
                  ? 'กำลังดาวน์โหลดตัฟซีรอิบนุกะษีร...'
                  : 'Loading Tafsir Ibn Kathir...',
              textAlign: TextAlign.center,
              style: GoogleFonts.notoSansThai(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: colors.textStrong,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.isThai
                  ? 'โหลดครั้งแรกครั้งเดียว หลังจากนี้เปิดอ่านออฟไลน์ได้ตลอด'
                  : 'Cached permanently for offline reading after first open.',
              textAlign: TextAlign.center,
              style: GoogleFonts.notoSansThai(
                fontSize: 12,
                color: colors.textMuted,
              ),
            ),
          ],
        ),
      );
    }

    if (_ibnKathirError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_off_rounded, size: 20, color: colors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.isThai
                        ? 'ต้องเชื่อมต่ออินเทอร์เน็ตเพื่อดาวน์โหลดซูเราะฮฺนี้ครั้งแรก'
                        : 'Internet required for first-time download of this surah',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textStrong,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              widget.isThai
                  ? 'เมื่อดาวน์โหลดสำเร็จแล้ว ระบบจะเก็บไว้ในเครื่องให้อ่านออฟไลน์ได้ตลอดไป'
                  : 'Once downloaded, it is saved locally for offline reading forever.',
              style: GoogleFonts.notoSansThai(
                fontSize: 12.5,
                height: 1.6,
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _loadIbnKathirIfNeeded(forceRefresh: true),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: colors.primary,
                    foregroundColor: colors.textInverse,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: Text(
                    widget.isThai ? 'ลองใหม่' : 'Retry',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await OfflineTafsirSheet.show(
                      context,
                      colors: colors,
                      isThai: widget.isThai,
                    );
                    if (mounted && _ibnKathirError != null) {
                      _loadIbnKathirIfNeeded();
                    }
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: colors.primary,
                  ),
                  child: Text(
                    widget.isThai
                        ? 'ดาวน์โหลดตัฟซีรออฟไลน์'
                        : 'Offline Tafsir Packs',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final passage = (_ibnKathirData ??
            _ibnKathirService.getCachedSurah(
              _surahNum,
              lang: _activeTafsirLang,
            ))
        ?.resolvePassage(_surahNum, widget.verseId);

    if (passage == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.isThai
                ? 'ไม่พบคำอธิบายแยกสำหรับอายะฮฺนี้ในชุดอิบนุกะษีร'
                : 'No separate Ibn Kathir entry is mapped for this ayah.',
            style: GoogleFonts.notoSansThai(
              fontSize: widget.isModal ? 15.0 : 13.5,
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
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      );
    }

    final progressPct = (_ibnKathirProgress * 100).round();
    final teaser = passage.previewTeaser;
    final sectionCount = passage.sectionCount;
    final isContentThai = _activeTafsirLang == 'th';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _buildIbnKathirMetaBadge(
              icon: Icons.auto_stories_rounded,
              label: passage.isMultiVerseRange
                  ? (widget.isThai
                      ? 'อธิบายรวมอายะฮฺ ${passage.verseRange}'
                      : 'Verses ${passage.verseRange}')
                  : (widget.isThai
                      ? 'อายะฮฺ ${passage.verseRange}'
                      : 'Ayah ${passage.verseRange}'),
              bg: colors.primaryLight,
              fg: colors.primary,
            ),
            _buildIbnKathirMetaBadge(
              icon: Icons.schedule_rounded,
              label: widget.isThai
                  ? 'อ่าน ~${passage.estMinutes} นาที'
                  : '~${passage.estMinutes} min',
              bg: colors.surface,
              fg: colors.textMuted,
            ),
            if (sectionCount > 0)
              _buildIbnKathirMetaBadge(
                icon: Icons.format_list_bulleted_rounded,
                label: widget.isThai
                    ? '$sectionCount หัวข้อ'
                    : '$sectionCount sections',
                bg: colors.surface,
                fg: colors.textMuted,
              ),
            if (progressPct > 0)
              _buildIbnKathirMetaBadge(
                icon: Icons.bookmark_rounded,
                label: widget.isThai
                    ? 'อ่านไปแล้ว $progressPct%'
                    : '$progressPct% read',
                bg: colors.mushafGoldSoft,
                fg: colors.mushafGold,
              ),
          ],
        ),
        if (teaser.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            isContentThai ? thaiProtection.protect(teaser) : teaser,
            maxLines: widget.isModal ? 5 : 3,
            overflow: TextOverflow.ellipsis,
            style: isContentThai
                ? thaiReadingTextStyle(
                    context.watch<SettingsProvider>().thaiFontFamily,
                    fontSize: widget.isModal ? 15.5 : 14.5,
                    height: 1.75,
                    color: colors.foreground,
                  )
                : GoogleFonts.notoSans(
                    fontSize: widget.isModal ? 15.0 : 14.0,
                    height: 1.6,
                    color: colors.foreground,
                  ),
          ),
        ],
        const SizedBox(height: 14),
        Builder(
          builder: (ctx) {
            final audio = kEnableIbnKathirBookAudio
                ? ctx.watch<IbnKathirAudioController>()
                : null;
            final passageKey = passage.passageKeyFor(_surahNum);
            final hasAudio = audio != null &&
                isContentThai &&
                audio.hasAudioForPassage(_surahNum, passageKey);
            final isPlayingThis = hasAudio &&
                audio.track?.passageKey == passageKey &&
                audio.isPlaying;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasAudio) ...[
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        if (audio.track?.passageKey == passageKey) {
                          unawaited(audio.togglePlayPause());
                        } else {
                          unawaited(
                            audio.playTrack(
                              TafsirActiveTrack(
                                surahId: _surahNum,
                                passageKey: passageKey,
                                verseRange: passage.verseRange,
                                startAyah: passage.startAyah,
                                verses: passage.verses,
                              ),
                            ),
                          );
                        }
                        unawaited(_openIbnKathirBookReader());
                      },
                      style: ElevatedButton.styleFrom(
                        elevation: 0,
                        backgroundColor: colors.mushafGold,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12.5,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: Icon(
                        isPlayingThis
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_filled_rounded,
                        size: 20,
                      ),
                      label: Text(
                        isPlayingThis
                            ? (widget.isThai
                                ? 'กำลังฟังเสียงตัฟซีร (แตะเพื่อเปิด)'
                                : 'Playing audio (tap to open)')
                            : (widget.isThai
                                ? 'ฟังเสียงตัฟซีร · ~${passage.estMinutes} นาที'
                                : 'Listen to Tafsir · ~${passage.estMinutes} min'),
                        style: GoogleFonts.notoSansThai(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else if (audio != null && isContentThai) ...[
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: null,
                      style: OutlinedButton.styleFrom(
                        disabledForegroundColor: colors.textMuted,
                        backgroundColor: colors.surface,
                        side: BorderSide(color: colors.borderSoft),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(
                        Icons.volume_off_rounded,
                        size: 18,
                      ),
                      label: Text(
                        widget.isThai
                            ? 'เสียงเร็วๆ นี้'
                            : 'Audio coming soon',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: hasAudio
                      ? OutlinedButton.icon(
                          onPressed: () => unawaited(_openIbnKathirBookReader()),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.primary,
                            side: BorderSide(
                              color: colors.primary.withValues(alpha: 0.4),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.menu_book_rounded, size: 18),
                          label: Text(
                            widget.isThai
                                ? 'เปิดอ่านเต็มหน้าจอ (โหมดหนังสือ)'
                                : 'Open Full-Screen Book Mode',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : ElevatedButton.icon(
                          onPressed: () => unawaited(_openIbnKathirBookReader()),
                          style: ElevatedButton.styleFrom(
                            elevation: 0,
                            backgroundColor: colors.primary,
                            foregroundColor: colors.textInverse,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.menu_book_rounded, size: 18),
                          label: Text(
                            widget.isThai
                                ? 'เปิดอ่านเต็มหน้าจอ (โหมดหนังสือ)'
                                : 'Open Full-Screen Book Mode',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildTazkirulContent({
    required AppThemeColors colors,
    required ThaiTextProtectionProvider thaiProtection,
  }) {
    final tazkirulPassage = (_tazkirulData ??
            _service.getCachedSurah(_surahNum, lang: _activeTafsirLang))
        ?.resolvePassage(widget.verseId);

    if (_tazkirulLoading) {
      return Padding(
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
      );
    }

    if (_tazkirulError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_off_rounded, size: 20, color: colors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.isThai
                        ? 'ต้องเชื่อมต่ออินเทอร์เน็ตเพื่อดาวน์โหลดตัซกีรุลกุรอานครั้งแรก'
                        : 'Internet required for first-time download of this surah',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textStrong,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              widget.isThai
                  ? 'เมื่อดาวน์โหลดสำเร็จแล้ว ระบบจะเก็บไว้ในเครื่องให้อ่านออฟไลน์ได้ตลอดไป'
                  : 'Once downloaded, it is saved locally for offline reading forever.',
              style: GoogleFonts.notoSansThai(
                fontSize: 12.5,
                height: 1.6,
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _loadTazkirulIfNeeded(forceRefresh: true),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: colors.primary,
                    foregroundColor: colors.textInverse,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: Text(
                    widget.isThai ? 'ลองใหม่' : 'Retry',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await OfflineTafsirSheet.show(
                      context,
                      colors: colors,
                      isThai: widget.isThai,
                    );
                    if (mounted && _tazkirulError != null) {
                      _loadTazkirulIfNeeded();
                    }
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: colors.primary,
                  ),
                  child: Text(
                    widget.isThai
                        ? 'ดาวน์โหลดตัฟซีรออฟไลน์'
                        : 'Offline Tafsir Packs',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (tazkirulPassage != null) {
      final isContentThai = _activeTafsirLang == 'th';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.only(left: 10, bottom: 8),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: colors.primary, width: 2.5),
                bottom: BorderSide(color: colors.borderSoft, width: 1),
              ),
            ),
            child: Text(
              tazkirulPassage.isMultiVerseRange
                  ? (isContentThai
                      ? 'อธิบายรวมช่วงอายะฮฺ ${tazkirulPassage.verseRange}'
                      : 'Combined Commentary: Verses ${tazkirulPassage.verseRange}')
                  : (isContentThai
                      ? 'คำอธิบายอายะฮฺ ${tazkirulPassage.verseRange}'
                      : 'Commentary on Verse ${tazkirulPassage.verseRange}'),
              style: isContentThai
                  ? GoogleFonts.notoSansThai(
                      fontSize: widget.isModal ? 14.5 : 13.5,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    )
                  : GoogleFonts.notoSans(
                      fontSize: widget.isModal ? 14.0 : 13.0,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
            ),
          ),
          ...tazkirulPassage.paragraphs.asMap().entries.map((entry) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: entry.key < tazkirulPassage.paragraphs.length - 1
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
      );
    }

    return Column(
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Adaptive 3-Tab Header + Expand Button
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
                      const SizedBox(width: 14),
                      _buildTabButton(
                        id: TafsirSourceId.ibnKathir,
                        shortType: widget.isThai ? 'เชิงลึก' : 'In-Depth',
                        bookName:
                            widget.isThai ? 'อิบนุกะษีร' : 'Ibn Kathir',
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
                  onPressed: () => activeSource == TafsirSourceId.ibnKathir
                      ? unawaited(_openIbnKathirBookReader())
                      : _openExpandedModal(context),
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
          padding: EdgeInsets.all(
            activeSource == TafsirSourceId.ibnKathir
                ? (widget.isModal ? 18 : 14)
                : (widget.isModal ? 16 : 12),
          ),
          decoration: BoxDecoration(
            color: colors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            border: activeSource == TafsirSourceId.ibnKathir
                ? null
                : Border.all(
                    color: colors.mushafGoldBorder.withValues(alpha: 0.65),
                  ),
          ),
          child: switch (activeSource) {
            TafsirSourceId.mukhtasar => Column(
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
              ),
            TafsirSourceId.tazkirul => _buildTazkirulContent(
                colors: colors,
                thaiProtection: thaiProtection,
              ),
            TafsirSourceId.ibnKathir => _buildIbnKathirContent(
                colors: colors,
                thaiProtection: thaiProtection,
              ),
          },
        ),
        const SizedBox(height: 6),

        // Source Footer
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            switch (activeSource) {
              TafsirSourceId.mukhtasar =>
                widget.shortTafsirSource?.trim().isNotEmpty == true
                    ? '${_activeTafsirLang == 'en' ? 'Source: ' : (widget.isThai ? 'แหล่งที่มา: ' : 'Source: ')}${widget.shortTafsirSource}'
                    : (_activeTafsirLang == 'en'
                        ? 'Source: Al-Mukhtasar fi Tafsir'
                        : (widget.isThai
                            ? 'แหล่งที่มา: อัลมุคตะศ็อร ฟี ตัฟซีร'
                            : 'Source: Al-Mukhtasar fi Tafsir')),
              TafsirSourceId.tazkirul => _activeTafsirLang == 'en'
                  ? 'Source: Tazkirul Quran · Maulana Wahiduddin Khan'
                  : (widget.isThai
                      ? 'แหล่งที่มา: ตัซกีรุลกุรอาน (Tazkirul Quran) · เมาลานา วะฮีดุดดีน ข่าน'
                      : 'Source: Tazkirul Quran · Maulana Wahiduddin Khan'),
              TafsirSourceId.ibnKathir => _activeTafsirLang == 'en'
                  ? 'Source: Tafsir Ibn Kathir (Abridged · Al-Misbah al-Munir / Darussalam)'
                  : (widget.isThai
                      ? 'แหล่งที่มา: ตัฟซีรอิบนุกะษีร ฉบับย่อ (อัลมิศบาฮุล มุนีร · Darussalam) · แปลไทยและตรวจเทียบอาหรับ'
                      : 'Source: Tafsir Ibn Kathir (Abridged · Al-Misbah al-Munir / Darussalam)'),
            },
            style: _activeTafsirLang == 'en'
                ? GoogleFonts.notoSans(
                    fontSize: 11,
                    color: colors.textMuted,
                  )
                : GoogleFonts.notoSansThai(
                    fontSize: 11,
                    color: colors.textMuted,
                  ),
          ),
        ),
      ],
    );
  }
}
