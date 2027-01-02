import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../data/offline_surah_names.dart';
import '../providers/supabase_provider.dart';
import '../providers/thai_text_protection_provider.dart';
import '../services/ibn_kathir_audio_controller.dart';
import '../services/ibn_kathir_tafsir_service.dart';
import '../services/tafsir_book_audio_service.dart';
import '../services/tafsir_book_sync_service.dart';
import '../services/tazkirul_tafsir_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ibn_kathir_audio_dock.dart';
import '../widgets/offline_tafsir_sheet.dart';

class _ReaderPalette {
  final Color background;
  final Color surface;
  final Color quoteCard;
  final Color border;
  final Color ink;
  final Color inkStrong;
  final Color muted;
  final Color primary;
  final Color primarySoft;
  final Color gold;
  final Color goldSoft;
  final Color goldBorder;
  final bool isDark;

  const _ReaderPalette({
    required this.background,
    required this.surface,
    required this.quoteCard,
    required this.border,
    required this.ink,
    required this.inkStrong,
    required this.muted,
    required this.primary,
    required this.primarySoft,
    required this.gold,
    required this.goldSoft,
    required this.goldBorder,
    required this.isDark,
  });

  static _ReaderPalette resolve(String tone, Brightness platformBrightness) {
    final effectiveTone =
        tone == 'system'
            ? (platformBrightness == Brightness.dark ? 'dark' : 'light')
            : tone;
    return switch (effectiveTone) {
      'sepia' => const _ReaderPalette(
          background: Color(0xFFF4ECD8),
          surface: Color(0xFFEDE3CA),
          quoteCard: Color(0xFFEAE0C6),
          border: Color(0xFFD6C5A1),
          ink: Color(0xFF3B2F23),
          inkStrong: Color(0xFF281F16),
          muted: Color(0xFF76634D),
          primary: Color(0xFF155746),
          primarySoft: Color(0xFFE1E8DE),
          gold: Color(0xFF8A6530),
          goldSoft: Color(0xFFECE1C4),
          goldBorder: Color(0xFFCBB182),
          isDark: false,
        ),
      'dark' => const _ReaderPalette(
          background: Color(0xFF121619),
          surface: Color(0xFF191F23),
          quoteCard: Color(0xFF1B2227),
          border: Color(0xFF29333A),
          ink: Color(0xFFDDE2DF),
          inkStrong: Color(0xFFF3F5F3),
          muted: Color(0xFF8FA09A),
          primary: Color(0xFF53B39B),
          primarySoft: Color(0xFF182A26),
          gold: Color(0xFFCCA252),
          goldSoft: Color(0xFF282013),
          goldBorder: Color(0xFF543F20),
          isDark: true,
        ),
      _ => const _ReaderPalette(
          background: Color(0xFFFBF9F5),
          surface: Color(0xFFF5F1E9),
          quoteCard: Color(0xFFF4EFE4),
          border: Color(0xFFE6E0D3),
          ink: Color(0xFF2D3631),
          inkStrong: Color(0xFF1B241F),
          muted: Color(0xFF6B7972),
          primary: Color(0xFF0E5A4A),
          primarySoft: Color(0xFFE7F1EC),
          gold: Color(0xFF8A6530),
          goldSoft: Color(0xFFF6EFE1),
          goldBorder: Color(0xFFD5BE93),
          isDark: false,
        ),
    };
  }
}

class _TocEntry {
  final int blockIndex;
  final String title;
  final GlobalKey key;

  _TocEntry({
    required this.blockIndex,
    required this.title,
  }) : key = GlobalKey();
}

final RegExp _listLinePrefixRe = RegExp(r'^(?:[-•]\s|\d+\.\s)');

/// Full-screen calm book reader for Tafsir Ibn Kathir (`169`).
class IbnKathirReaderScreen extends StatefulWidget {
  final int surahId;
  final String? surahName;
  final String? initialVerseId;
  final SurahIbnKathirData? preloadedData;
  final bool isThai;
  final String? tafsirLang;

  const IbnKathirReaderScreen({
    super.key,
    required this.surahId,
    this.surahName,
    this.initialVerseId,
    this.preloadedData,
    required this.isThai,
    this.tafsirLang,
  });

  @override
  State<IbnKathirReaderScreen> createState() => _IbnKathirReaderScreenState();
}

class _IbnKathirReaderScreenState extends State<IbnKathirReaderScreen> {
  final IbnKathirTafsirService _service = IbnKathirTafsirService.instance;
  final ScrollController _scrollController = ScrollController();

  SurahIbnKathirData? _data;
  IbnKathirPassage? _currentPassage;
  bool _loading = false;
  IbnKathirLoadException? _error;

  String _fontScale = 'md';
  String _paperTone = 'system';

  bool _barsVisible = true;
  double _lastScrollOffset = 0.0;
  double _scrollProgress = 0.0;

  double? _resumeRatio;
  bool _showResumePill = false;

  Timer? _saveProgressDebounce;
  List<_TocEntry> _tocEntries = const <_TocEntry>[];
  String? _activeHeadingTitle;
  final Map<String, GlobalKey> _audioBlockKeys = <String, GlobalKey>{};
  String? _lastAutoScrolledBlockId;
  bool _whispersyncDismissed = false;
  IbnKathirAudioController? _audioController;
  TafsirBookSyncService? _syncService;

  String get _tafsirLang =>
      (widget.tafsirLang ?? (widget.isThai ? 'th' : 'en')) == 'en'
          ? 'en'
          : 'th';

  bool get _isContentThai => _tafsirLang == 'th';

  double get _thaiFontSize => switch (_fontScale) {
        'sm' => 15.5,
        'lg' => 19.0,
        _ => 17.0,
      };

  double get _enFontSize => switch (_fontScale) {
        'sm' => 15.0,
        'lg' => 18.0,
        _ => 16.5,
      };

  double get _bodyFontSize => _isContentThai ? _thaiFontSize : _enFontSize;

  TextStyle _readingStyle({
    required double fontSize,
    double? height,
    FontWeight fontWeight = FontWeight.w400,
    Color? color,
  }) {
    if (_isContentThai) {
      return GoogleFonts.sarabun(
        fontSize: fontSize,
        height: height,
        fontWeight: fontWeight,
        color: color,
      );
    }
    return GoogleFonts.notoSans(
      fontSize: fontSize,
      height: height,
      fontWeight: fontWeight,
      color: color,
    );
  }

  double get _arabicFontSize => switch (_fontScale) {
        'sm' => 21.0,
        'lg' => 27.0,
        _ => 24.0,
      };

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _initPrefsAndData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final supa = context.read<SupabaseProvider>();
      final sync = context.read<TafsirBookSyncService>();
      final audio = context.read<IbnKathirAudioController>();
      _syncService = sync;
      _audioController = audio;
      audio.attachSyncService(sync);
      audio.addListener(_onAudioUpdate);
      audio.onPassageEnded = _handleAudioPassageEnded;
      unawaited(sync.ensureHydrated(userId: supa.userId));
      if (kEnableIbnKathirBookAudio) {
        unawaited(audio.ensureManifestLoaded());
      }
    });
  }

  @override
  void dispose() {
    _audioController?.removeListener(_onAudioUpdate);
    if (_audioController?.onPassageEnded == _handleAudioPassageEnded) {
      _audioController?.onPassageEnded = null;
    }
    _saveProgressDebounce?.cancel();
    if (_currentPassage != null) {
      unawaited(
        _service.saveProgress(
          widget.surahId,
          _currentPassage!.id,
          _scrollProgress,
          lang: _tafsirLang,
        ),
      );
    }
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyForBlockId(String blockId) =>
      _audioBlockKeys.putIfAbsent(blockId, GlobalKey.new);

  TafsirActiveTrack _trackForPassage(IbnKathirPassage passage) =>
      TafsirActiveTrack(
        surahId: widget.surahId,
        passageKey: passage.passageKeyFor(widget.surahId),
        verseRange: passage.verseRange,
        startAyah: passage.startAyah,
        verses: passage.verses,
      );

  void _onAudioUpdate() {
    if (!mounted) return;
    final audio = _audioController;
    final cur = _currentPassage;
    if (audio == null || cur == null) return;
    final curKey = cur.passageKeyFor(widget.surahId);
    if (audio.track?.passageKey != curKey) return;
    final activeBid = audio.activeBlockId;
    if (audio.followEnabled &&
        activeBid != null &&
        activeBid != _lastAutoScrolledBlockId) {
      _lastAutoScrolledBlockId = activeBid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToAudioBlock(activeBid);
      });
    }
  }

  void _scrollToAudioBlock(String? blockId) {
    if (blockId == null) return;
    final key = _audioBlockKeys[blockId];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        alignment: 0.4,
      );
    }
  }

  void _handleLocateActiveAudio() {
    final audio = _audioController;
    final data = _data;
    if (audio == null || audio.track == null) return;
    audio.setFollowEnabled(true);
    final trackKey = audio.track!.passageKey;
    final cur = _currentPassage;
    if (cur != null && cur.passageKeyFor(widget.surahId) == trackKey) {
      _scrollToAudioBlock(audio.activeBlockId);
      return;
    }
    if (data != null && audio.track!.surahId == widget.surahId) {
      final target = data.passages.where(
        (p) => p.passageKeyFor(widget.surahId) == trackKey,
      );
      if (target.isNotEmpty) {
        _switchToPassage(target.first);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToAudioBlock(audio.activeBlockId);
        });
      }
    }
  }

  Future<void> _handleAudioPassageEnded(TafsirActiveTrack finished) async {
    final data = _data;
    final audio = _audioController;
    if (data == null || audio == null || finished.surahId != widget.surahId) {
      await audio?.stopPlayback();
      return;
    }
    final idx = data.passages.indexWhere(
      (p) => p.passageKeyFor(widget.surahId) == finished.passageKey,
    );
    if (idx < 0) {
      await audio.stopPlayback();
      return;
    }
    for (var j = idx + 1; j < data.passages.length; j++) {
      final cand = data.passages[j];
      final pk = cand.passageKeyFor(widget.surahId);
      if (audio.hasAudioForPassage(widget.surahId, pk)) {
        if (mounted) _switchToPassage(cand);
        await audio.playTrack(_trackForPassage(cand), startSec: 0.0);
        return;
      }
    }
    await audio.stopPlayback();
  }

  void _stepAudioPassage(int delta) {
    final data = _data;
    final audio = _audioController;
    if (data == null || audio == null || audio.track == null) return;
    final idx = data.passages.indexWhere(
      (p) => p.passageKeyFor(widget.surahId) == audio.track!.passageKey,
    );
    if (idx < 0) return;
    if (delta < 0 &&
        audio.phase == TafsirAudioPhase.tafsir &&
        audio.currentTime > 5.0) {
      unawaited(audio.seekTo(0.0));
      return;
    }
    for (var j = idx + delta; j >= 0 && j < data.passages.length; j += delta) {
      final cand = data.passages[j];
      if (audio.hasAudioForPassage(
        widget.surahId,
        cand.passageKeyFor(widget.surahId),
      )) {
        _switchToPassage(cand);
        unawaited(audio.playTrack(_trackForPassage(cand), startSec: 0.0));
        return;
      }
    }
  }

  bool _hasAdjacentAudioPassage(int delta) {
    final data = _data;
    final audio = _audioController;
    if (data == null || audio == null || audio.track == null) return false;
    final idx = data.passages.indexWhere(
      (p) => p.passageKeyFor(widget.surahId) == audio.track!.passageKey,
    );
    if (idx < 0) return false;
    for (var j = idx + delta; j >= 0 && j < data.passages.length; j += delta) {
      if (audio.hasAudioForPassage(
        widget.surahId,
        data.passages[j].passageKeyFor(widget.surahId),
      )) {
        return true;
      }
    }
    return false;
  }

  Future<void> _confirmAndClose(_ReaderPalette palette) async {
    final audio = _audioController;
    if (audio == null || !audio.isPlaying) {
      if (audio != null && audio.phase != TafsirAudioPhase.idle) {
        await audio.stopPlayback();
      }
      if (mounted) Navigator.of(context).pop();
      return;
    }

    final shouldStop = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: palette.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: palette.border),
        ),
        title: Row(
          children: [
            Icon(Icons.volume_up_rounded, size: 20, color: palette.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.isThai ? 'กำลังเล่นเสียงตัฟซีรอยู่' : 'Tafsir audio is playing',
                style: GoogleFonts.sarabun(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: palette.inkStrong,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          widget.isThai
              ? 'ต้องการหยุดเล่นเสียงและปิดหน้าต่างนี้หรือไม่? ระบบจะบันทึกตำแหน่งที่ฟังไว้ให้อัตโนมัติ'
              : 'Stop playback and close this reader? Your listening position is saved automatically.',
          style: GoogleFonts.sarabun(
            fontSize: 13.5,
            height: 1.55,
            color: palette.muted,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(
              widget.isThai ? 'หยุดและปิด' : 'Stop & close',
              style: GoogleFonts.sarabun(
                fontWeight: FontWeight.w700,
                color: palette.inkStrong,
              ),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            style: FilledButton.styleFrom(
              backgroundColor: palette.primary,
              foregroundColor: Colors.white,
            ),
            child: Text(
              widget.isThai ? 'ฟังต่อ' : 'Keep listening',
              style: GoogleFonts.sarabun(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (shouldStop == true) {
      await audio.stopPlayback();
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _initPrefsAndData() async {
    final scaleFuture = _service.getFontScale();
    final toneFuture = _service.getPaperTone();

    final preloaded = widget.preloadedData ??
        _service.getCachedSurah(widget.surahId, lang: _tafsirLang);
    if (preloaded != null) {
      _data = preloaded;
      _selectInitialPassage(preloaded);
    }

    final results = await Future.wait<String>([scaleFuture, toneFuture]);
    if (!mounted) return;
    setState(() {
      _fontScale = results[0];
      _paperTone = results[1];
    });

    if (_data == null) {
      await _loadData();
    } else if (_currentPassage != null) {
      await _loadProgressForPassage(_currentPassage!);
    }
  }

  void _selectInitialPassage(SurahIbnKathirData data) {
    final resolved =
        data.resolvePassage(widget.surahId, widget.initialVerseId) ??
            (data.passages.isNotEmpty ? data.passages.first : null);
    _currentPassage = resolved;
    _rebuildToc(resolved);
  }

  void _rebuildToc(IbnKathirPassage? passage) {
    if (passage == null) {
      _tocEntries = const <_TocEntry>[];
      _activeHeadingTitle = null;
      return;
    }
    final entries = <_TocEntry>[];
    for (var i = 0; i < passage.blocks.length; i++) {
      final b = passage.blocks[i];
      if (b.type == 'h2' && b.text.trim().isNotEmpty) {
        final formatted = formatIbnKathirHeading(
          b.text,
          surahId: widget.surahId,
          lang: _tafsirLang,
          blockIdx: i,
        );
        entries.add(_TocEntry(blockIndex: i, title: formatted));
      }
    }
    _tocEntries = entries;
    _activeHeadingTitle = entries.isNotEmpty ? entries.first.title : null;
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final loaded = await _service.loadSurah(
        widget.surahId,
        lang: _tafsirLang,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _data = loaded;
        _loading = false;
        _error = null;
        _selectInitialPassage(loaded);
      });
      if (_currentPassage != null) {
        await _loadProgressForPassage(_currentPassage!);
      }
    } on IbnKathirLoadException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = IbnKathirLoadException(
          surahId: widget.surahId,
          isOffline: true,
          message: e.toString(),
        );
      });
    }
  }

  Future<void> _loadProgressForPassage(IbnKathirPassage passage) async {
    final saved = await _service.getProgress(
      widget.surahId,
      passage.id,
      lang: _tafsirLang,
    );
    if (!mounted || _currentPassage?.id != passage.id) return;
    setState(() {
      if (saved >= 0.05 && saved <= 0.95) {
        _resumeRatio = saved;
        _showResumePill = true;
      } else {
        _resumeRatio = null;
        _showResumePill = false;
      }
      _scrollProgress = 0.0;
    });
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final offset = position.pixels;
    final maxExtent = position.maxScrollExtent;
    final ratio = maxExtent > 0 ? (offset / maxExtent).clamp(0.0, 1.0) : 0.0;

    final delta = offset - _lastScrollOffset;
    var nextBarsVisible = _barsVisible;
    if (offset <= 24) {
      nextBarsVisible = true;
    } else if (delta > 12 &&
        offset > 64 &&
        position.userScrollDirection == ScrollDirection.reverse) {
      nextBarsVisible = false;
    } else if (delta < -8 &&
        position.userScrollDirection == ScrollDirection.forward) {
      nextBarsVisible = true;
    }
    _lastScrollOffset = offset;

    final nextHeading = _detectActiveHeading();
    final progressChanged = (ratio - _scrollProgress).abs() >= 0.002;
    if (nextBarsVisible != _barsVisible ||
        progressChanged ||
        nextHeading != _activeHeadingTitle) {
      setState(() {
        _barsVisible = nextBarsVisible;
        _scrollProgress = ratio;
        if (nextHeading != null) {
          _activeHeadingTitle = nextHeading;
        }
      });
    }

    if (_currentPassage != null) {
      final pid = _currentPassage!.id;
      _saveProgressDebounce?.cancel();
      _saveProgressDebounce = Timer(const Duration(milliseconds: 600), () {
        unawaited(
          _service.saveProgress(
            widget.surahId,
            pid,
            ratio,
            lang: _tafsirLang,
          ),
        );
      });
    }
  }

  String? _detectActiveHeading() {
    if (_tocEntries.isEmpty) return null;
    String? active = _tocEntries.first.title;
    const thresholdY = 140.0;
    for (final entry in _tocEntries) {
      final ctx = entry.key.currentContext;
      if (ctx == null) continue;
      final renderObj = ctx.findRenderObject();
      if (renderObj is RenderBox && renderObj.hasSize) {
        final topY = renderObj.localToGlobal(Offset.zero).dy;
        if (topY <= thresholdY) {
          active = entry.title;
        } else {
          break;
        }
      }
    }
    return active;
  }

  void _scrollToResumePosition() {
    final targetRatio = _resumeRatio;
    setState(() {
      _showResumePill = false;
    });
    if (targetRatio == null || !_scrollController.hasClients) return;
    final targetOffset =
        (_scrollController.position.maxScrollExtent * targetRatio)
            .clamp(0.0, _scrollController.position.maxScrollExtent);
    _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _cycleFontScale(int direction) async {
    const scales = <String>['sm', 'md', 'lg'];
    final currentIdx = scales.indexOf(_fontScale);
    final nextIdx = (currentIdx + direction).clamp(0, scales.length - 1);
    final nextScale = scales[nextIdx];
    if (nextScale == _fontScale) return;
    setState(() => _fontScale = nextScale);
    await _service.setFontScale(nextScale);
  }

  Future<void> _cyclePaperTone() async {
    const tones = <String>['system', 'sepia', 'dark'];
    final currentIdx = tones.indexOf(_paperTone);
    final nextTone = tones[(currentIdx + 1) % tones.length];
    setState(() => _paperTone = nextTone);
    await _service.setPaperTone(nextTone);
  }

  Future<void> _openOfflineTafsirSheet(_ReaderPalette palette) async {
    await OfflineTafsirSheet.show(
      context,
      colors: AppTheme.colors(isDark: palette.isDark),
      isThai: widget.isThai,
    );
    if (mounted && _error != null) {
      unawaited(_loadData());
    }
  }

  void _switchToPassage(IbnKathirPassage nextPassage) {
    final prev = _currentPassage;
    if (prev != null) {
      _saveProgressDebounce?.cancel();
      unawaited(
        _service.saveProgress(
          widget.surahId,
          prev.id,
          _scrollProgress,
          lang: _tafsirLang,
        ),
      );
    }

    setState(() {
      _currentPassage = nextPassage;
      _rebuildToc(nextPassage);
      _audioBlockKeys.clear();
      _lastAutoScrolledBlockId = null;
      _barsVisible = true;
      _scrollProgress = 0.0;
      _showResumePill = false;
      _resumeRatio = null;
    });
    _syncService?.updateState(
      lastSurahId: widget.surahId,
      lastPassageKey: nextPassage.passageKeyFor(widget.surahId),
      lastVerseRange: nextPassage.verseRange,
      scrollRatio: 0.0,
    );

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }
    unawaited(_loadProgressForPassage(nextPassage));
  }

  void _openTocSheet(_ReaderPalette palette) {
    if (_tocEntries.isEmpty) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.65,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                  child: Column(
                    children: [
                      Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: palette.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Row(
                        children: [
                          Icon(
                            Icons.format_list_bulleted_rounded,
                            size: 20,
                            color: palette.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.isThai
                                  ? 'สารบัญหัวข้อในตอนนี้'
                                  : 'Table of Contents',
                              style: GoogleFonts.sarabun(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: palette.inkStrong,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            icon: Icon(
                              Icons.close_rounded,
                              color: palette.muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: palette.border),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _tocEntries.length,
                    separatorBuilder: (_, _) => Divider(
                      height: 1,
                      indent: 20,
                      endIndent: 20,
                      color: palette.border.withValues(alpha: 0.6),
                    ),
                    itemBuilder: (_, idx) {
                      final entry = _tocEntries[idx];
                      final isActive = entry.title == _activeHeadingTitle;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 2,
                        ),
                        leading: Text(
                          '${idx + 1}.',
                          style: GoogleFonts.sarabun(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: isActive ? palette.primary : palette.muted,
                          ),
                        ),
                        title: Text(
                          entry.title,
                          style: _readingStyle(
                            fontSize: _isContentThai ? 15.5 : 14.5,
                            height: _isContentThai ? 1.5 : 1.4,
                            fontWeight:
                                isActive ? FontWeight.w700 : FontWeight.w500,
                            color:
                                isActive ? palette.primary : palette.inkStrong,
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          _jumpToTocEntry(entry);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _jumpToTocEntry(_TocEntry entry) {
    final targetCtx = entry.key.currentContext;
    if (targetCtx != null) {
      setState(() => _activeHeadingTitle = entry.title);
      Scrollable.ensureVisible(
        targetCtx,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        alignment: 0.14,
      );
    }
  }

  String _toneTooltip() {
    return switch (_paperTone) {
      'sepia' => widget.isThai ? 'โทนกระดาษ: ซีเปีย' : 'Paper tone: Sepia',
      'dark' => widget.isThai ? 'โทนกระดาษ: มืด' : 'Paper tone: Dark',
      _ => widget.isThai ? 'โทนกระดาษ: ตามระบบ' : 'Paper tone: System',
    };
  }

  IconData _toneIcon() {
    return switch (_paperTone) {
      'sepia' => Icons.auto_stories_outlined,
      'dark' => Icons.dark_mode_outlined,
      _ => Icons.brightness_auto_outlined,
    };
  }

  Widget _wrapAudioHighlight({
    required Widget child,
    required bool isActive,
    required _ReaderPalette palette,
    String? blockId,
  }) {
    final key = blockId != null ? _keyForBlockId(blockId) : null;
    if (!isActive) {
      return key != null ? KeyedSubtree(key: key, child: child) : child;
    }
    return AnimatedContainer(
      key: key,
      duration: const Duration(milliseconds: 220),
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(10, 4, 8, 2),
      decoration: BoxDecoration(
        color: palette.primarySoft,
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(10),
          bottomRight: Radius.circular(10),
        ),
        border: Border(
          left: BorderSide(color: palette.primary, width: 3),
        ),
      ),
      child: child,
    );
  }

  Widget _buildProseParagraph({
    required String text,
    required _ReaderPalette palette,
    required ThaiTextProtectionProvider thaiProtection,
    bool allowIndent = true,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();

    final isList = _listLinePrefixRe.hasMatch(trimmed);
    final segments = splitEditorialNoteSegments(trimmed);
    final hasEditorial = segments.any((s) => s.isEditorialNote);
    final bodyHeight = _isContentThai ? 1.9 : 1.65;

    if (hasEditorial) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: segments.map((seg) {
            if (!seg.isEditorialNote) {
              final protectedText =
                  _isContentThai ? thaiProtection.protect(seg.text) : seg.text;
              return SelectableText(
                protectedText,
                style: _readingStyle(
                  fontSize: _bodyFontSize,
                  height: bodyHeight,
                  color: palette.ink,
                ),
              );
            }
            return Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
              decoration: BoxDecoration(
                color: palette.goldSoft,
                border: Border(
                  left: BorderSide(color: palette.gold, width: 3),
                ),
                borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(10),
                  bottomRight: Radius.circular(10),
                ),
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: _isContentThai ? 'หมายเหตุประกอบ: ' : 'Note: ',
                      style: _readingStyle(
                        fontSize: _bodyFontSize - 1.5,
                        fontWeight: FontWeight.w700,
                        color: palette.gold,
                      ),
                    ),
                    TextSpan(
                      text: _isContentThai
                          ? thaiProtection.protect(seg.text)
                          : seg.text,
                      style: _readingStyle(
                        fontSize: _bodyFontSize - 1.5,
                        height: _isContentThai ? 1.75 : 1.55,
                        color: palette.ink,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      );
    }

    final displayText =
        (allowIndent && !isList) ? '\u2003\u2003$trimmed' : trimmed;
    return Padding(
      padding: EdgeInsets.only(
        left: isList ? 10 : 0,
        bottom: isList ? 10 : 14,
      ),
      child: SelectableText(
        _isContentThai ? thaiProtection.protect(displayText) : displayText,
        style: _readingStyle(
          fontSize: _bodyFontSize,
          height: bodyHeight,
          fontWeight: FontWeight.w400,
          color: palette.ink,
        ),
      ),
    );
  }

  Widget _buildArabicQuoteCard({
    required String arabicText,
    required IbnKathirTranslationSplit? paired,
    required _ReaderPalette palette,
    required ThaiTextProtectionProvider thaiProtection,
    bool isAudioActive = false,
    String? blockId,
  }) {
    final arStyle = TextStyle(
      fontFamily: 'UthmanicHafs',
      fontSize: _arabicFontSize,
      height: 2.1,
      color: palette.inkStrong,
    );

    return Container(
      key: blockId != null ? _keyForBlockId(blockId) : null,
      margin: const EdgeInsets.symmetric(vertical: 16),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      decoration: BoxDecoration(
        color: isAudioActive ? palette.primarySoft : palette.quoteCard,
        borderRadius: BorderRadius.circular(16),
        border: isAudioActive
            ? Border.all(color: palette.primary, width: 1.5)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Directionality(
            textDirection: TextDirection.rtl,
            child: SelectableText.rich(
              TextSpan(children: buildUthmanicArabicSpans(arabicText, arStyle)),
              textAlign: TextAlign.center,
            ),
          ),
          if (paired != null) ...[
            const SizedBox(height: 14),
            Center(
              child: Container(
                width: 40,
                height: 1,
                color: palette.border.withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(height: 14),
            SelectableText.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: _isContentThai
                        ? thaiProtection.protect(paired.transText)
                        : paired.transText,
                    style: _readingStyle(
                      fontSize: _bodyFontSize - 1.0,
                      height: _isContentThai ? 1.8 : 1.55,
                      fontWeight: FontWeight.w500,
                      color: palette.primary,
                    ),
                  ),
                  if (paired.ayahRef != null)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: palette.primarySoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          paired.ayahRef!,
                          style: _readingStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: palette.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildBlockWidgets(
    IbnKathirPassage passage,
    _ReaderPalette palette,
    ThaiTextProtectionProvider thaiProtection, {
    String? activeAudioBlockId,
  }) {
    final blocks = passage.blocks;
    final widgets = <Widget>[];
    final h2KeyByIndex = <int, GlobalKey>{
      for (final entry in _tocEntries) entry.blockIndex: entry.key,
    };
    bool isBlockActive(IbnKathirBlock? blk) =>
        activeAudioBlockId != null &&
        blk?.blockId != null &&
        blk!.blockId == activeAudioBlockId;

    var i = 0;
    while (i < blocks.length) {
      final b = blocks[i];

      if (b.type == 'h1') {
        final formatted = formatIbnKathirHeading(
          b.text,
          surahId: widget.surahId,
          lang: _tafsirLang,
          blockIdx: i,
        );
        widgets.add(
          _wrapAudioHighlight(
            isActive: isBlockActive(b),
            palette: palette,
            blockId: b.blockId,
            child: Container(
              margin: const EdgeInsets.only(top: 6, bottom: 18),
              padding: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: palette.goldBorder.withValues(alpha: 0.75),
                  ),
                ),
              ),
              child: SelectableText(
                _isContentThai ? thaiProtection.protect(formatted) : formatted,
                textAlign: TextAlign.center,
                style: _readingStyle(
                  fontSize: _bodyFontSize + 5.0,
                  height: _isContentThai ? 1.45 : 1.35,
                  fontWeight: FontWeight.w700,
                  color: palette.primary,
                ),
              ),
            ),
          ),
        );
        i++;
        continue;
      }

      if (b.type == 'h2') {
        final formatted = formatIbnKathirHeading(
          b.text,
          surahId: widget.surahId,
          lang: _tafsirLang,
          blockIdx: i,
        );
        widgets.add(
          _wrapAudioHighlight(
            isActive: isBlockActive(b),
            palette: palette,
            blockId: b.blockId,
            child: Container(
              key: h2KeyByIndex[i],
              margin: const EdgeInsets.only(top: 24, bottom: 12),
              padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: palette.primary, width: 3.5),
                ),
              ),
              child: SelectableText(
                _isContentThai ? thaiProtection.protect(formatted) : formatted,
                style: _readingStyle(
                  fontSize: _bodyFontSize + 1.5,
                  height: _isContentThai ? 1.5 : 1.35,
                  fontWeight: FontWeight.w700,
                  color: palette.primary,
                ),
              ),
            ),
          ),
        );
        i++;
        continue;
      }

      if (b.type == 'ar') {
        final next = (i + 1 < blocks.length) ? blocks[i + 1] : null;
        final paired = (next != null && next.type == 'p')
            ? splitIbnKathirLeadingTranslation(next.text)
            : null;
        final arActive = isBlockActive(b) ||
            (paired != null && paired.rest.isEmpty && isBlockActive(next));

        widgets.add(
          _buildArabicQuoteCard(
            arabicText: b.text,
            paired: paired,
            palette: palette,
            thaiProtection: thaiProtection,
            isAudioActive: arActive,
            blockId: b.blockId,
          ),
        );

        if (paired != null) {
          if (paired.rest.isNotEmpty) {
            widgets.add(
              _wrapAudioHighlight(
                isActive: isBlockActive(next),
                palette: palette,
                blockId: next?.blockId,
                child: _buildProseParagraph(
                  text: paired.rest,
                  palette: palette,
                  thaiProtection: thaiProtection,
                ),
              ),
            );
          }
          i += 2;
        } else {
          i++;
        }
        continue;
      }

      widgets.add(
        _wrapAudioHighlight(
          isActive: isBlockActive(b),
          palette: palette,
          blockId: b.blockId,
          child: _buildProseParagraph(
            text: b.text,
            palette: palette,
            thaiProtection: thaiProtection,
          ),
        ),
      );
      i++;
    }

    return widgets;
  }

  Widget _buildPassageNavigator(_ReaderPalette palette) {
    final data = _data;
    final current = _currentPassage;
    if (data == null || current == null) {
      return const SizedBox.shrink();
    }
    final idx = data.passages.indexWhere((p) => p.id == current.id);
    final prev = idx > 0 ? data.passages[idx - 1] : null;
    final next =
        (idx >= 0 && idx < data.passages.length - 1) ? data.passages[idx + 1] : null;
    final hasRangeNav = prev != null || next != null;

    return Container(
      margin: const EdgeInsets.only(top: 24, bottom: 16),
      padding: const EdgeInsets.only(top: 20),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: palette.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasRangeNav) ...[
            Row(
              children: [
                Expanded(
                  child: prev != null
                      ? OutlinedButton(
                          onPressed: () => _switchToPassage(prev),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.inkStrong,
                            side: BorderSide(color: palette.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.chevron_left_rounded,
                                    size: 16,
                                    color: palette.primary,
                                  ),
                                  Text(
                                    widget.isThai ? 'ช่วงก่อนหน้า' : 'Previous',
                                    style: GoogleFonts.sarabun(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: palette.primary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                prev.verseRange,
                                style: GoogleFonts.sarabun(
                                  fontSize: 12.5,
                                  color: palette.muted,
                                ),
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: next != null
                      ? ElevatedButton(
                          onPressed: () => _switchToPassage(next),
                          style: ElevatedButton.styleFrom(
                            elevation: 0,
                            backgroundColor: palette.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    widget.isThai ? 'ช่วงถัดไป' : 'Next',
                                    style: GoogleFonts.sarabun(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right_rounded, size: 16),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                next.verseRange,
                                style: GoogleFonts.sarabun(
                                  fontSize: 12.5,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('ibn_kathir_bottom_close_button'),
              onPressed: () => unawaited(_confirmAndClose(palette)),
              icon: Icon(
                Icons.arrow_back_rounded,
                size: 16,
                color: palette.muted,
              ),
              label: Text(
                widget.isThai ? 'ปิด · กลับหน้าอ่าน' : 'Close · Back to Reading',
                style: GoogleFonts.sarabun(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.inkStrong,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.inkStrong,
                side: BorderSide(color: palette.border),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopChrome(_ReaderPalette palette) {
    final surahLabel = (widget.surahName?.trim().isNotEmpty == true)
        ? widget.surahName!.trim()
        : (_isContentThai
            ? (offlineSurahNamesTh[widget.surahId.toString()] ??
                'ซูเราะฮฺ ${widget.surahId}')
            : (offlineSurahNamesEn[widget.surahId.toString()] ??
                'Surah ${widget.surahId}'));
    final verseLabel = _currentPassage?.verseRange ??
        (widget.initialVerseId != null
            ? '${widget.surahId}:${widget.initialVerseId}'
            : '');

    return Material(
      color: palette.background.withValues(alpha: 0.96),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => unawaited(_confirmAndClose(palette)),
                  icon: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 19,
                    color: palette.inkStrong,
                  ),
                  tooltip: widget.isThai ? 'กลับ' : 'Back',
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        surahLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.sarabun(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: palette.inkStrong,
                        ),
                      ),
                      if (verseLabel.isNotEmpty)
                        Text(
                          widget.isThai
                              ? 'อิบนุกะษีร · อายะฮฺ $verseLabel'
                              : 'Ibn Kathir · $verseLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sarabun(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: palette.primary,
                          ),
                        ),
                    ],
                  ),
                ),
                // Font scale cycler (ก- / ก+)
                Container(
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        onTap: _fontScale == 'sm'
                            ? null
                            : () => unawaited(_cycleFontScale(-1)),
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(999),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          child: Text(
                            widget.isThai ? 'ก-' : 'A-',
                            style: GoogleFonts.sarabun(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: _fontScale == 'sm'
                                  ? palette.muted.withValues(alpha: 0.45)
                                  : palette.inkStrong,
                            ),
                          ),
                        ),
                      ),
                      Container(width: 1, height: 14, color: palette.border),
                      InkWell(
                        onTap: _fontScale == 'lg'
                            ? null
                            : () => unawaited(_cycleFontScale(1)),
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(999),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          child: Text(
                            widget.isThai ? 'ก+' : 'A+',
                            style: GoogleFonts.sarabun(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: _fontScale == 'lg'
                                  ? palette.muted.withValues(alpha: 0.45)
                                  : palette.inkStrong,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: () => unawaited(_cyclePaperTone()),
                  icon: Icon(_toneIcon(), size: 20, color: palette.primary),
                  tooltip: _toneTooltip(),
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  padding: EdgeInsets.zero,
                ),
                IconButton(
                  onPressed: () => unawaited(_openOfflineTafsirSheet(palette)),
                  icon: Icon(
                    Icons.download_for_offline_outlined,
                    size: 20,
                    color: palette.primary,
                  ),
                  tooltip: widget.isThai
                      ? 'ดาวน์โหลดออฟไลน์'
                      : 'Offline Downloads',
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          // Sticky 2px emerald reading progress bar
          Container(
            height: 2,
            width: double.infinity,
            color: palette.border.withValues(alpha: 0.55),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: _scrollProgress.clamp(0.0, 1.0),
              child: Container(height: 2, color: palette.primary),
            ),
          ),
          // Current h2 section pill -> Table of Contents sheet
          if (_tocEntries.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: palette.border.withValues(alpha: 0.7),
                  ),
                ),
              ),
              child: InkWell(
                onTap: () => _openTocSheet(palette),
                borderRadius: BorderRadius.circular(999),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.format_list_bulleted_rounded,
                        size: 15,
                        color: palette.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _activeHeadingTitle ?? _tocEntries.first.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sarabun(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        widget.isThai
                            ? 'สารบัญ (${_tocEntries.length})'
                            : 'TOC (${_tocEntries.length})',
                        style: GoogleFonts.sarabun(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: palette.primary,
                        ),
                      ),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: palette.primary,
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

  Widget _buildBodyState(_ReaderPalette palette) {
    final thaiProtection = context.watch<ThaiTextProtectionProvider>();

    if (_loading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: palette.primary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.isThai
                    ? 'กำลังดาวน์โหลดตัฟซีรอิบนุกะษีร...'
                    : 'Downloading Tafsir Ibn Kathir...',
                textAlign: TextAlign.center,
                style: GoogleFonts.sarabun(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: palette.inkStrong,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.isThai
                    ? 'ดาวน์โหลดครั้งแรกครั้งเดียว หลังจากนี้จะเปิดอ่านออฟไลน์ได้ตลอด'
                    : 'Downloaded once and cached permanently for offline reading.',
                textAlign: TextAlign.center,
                style: GoogleFonts.sarabun(
                  fontSize: 13.5,
                  height: 1.6,
                  color: palette.muted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 36,
                  color: palette.muted,
                ),
                const SizedBox(height: 12),
                Text(
                  widget.isThai
                      ? 'ยังโหลดซูเราะฮฺนี้ไม่ได้ในขณะนี้'
                      : 'Unable to load this surah right now',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.sarabun(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: palette.inkStrong,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.isThai
                      ? 'การเปิดอ่านครั้งแรกจำเป็นต้องใช้อินเทอร์เน็ต เมื่อโหลดสำเร็จแล้วระบบจะบันทึกไว้ให้อ่านออฟไลน์ได้ตลอดไป'
                      : 'An internet connection is needed the first time you open a surah. Once loaded, it is saved permanently for offline reading.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.sarabun(
                    fontSize: 14,
                    height: 1.7,
                    color: palette.muted,
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: () => unawaited(_loadData(forceRefresh: true)),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: palette.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(
                    widget.isThai ? 'ลองใหม่' : 'Retry',
                    style: GoogleFonts.sarabun(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => unawaited(_openOfflineTafsirSheet(palette)),
                  style: TextButton.styleFrom(
                    foregroundColor: palette.primary,
                  ),
                  child: Text(
                    widget.isThai
                        ? 'ดาวน์โหลดตัฟซีรออฟไลน์ทั้งหมด'
                        : 'Download offline tafsir packs',
                    style: GoogleFonts.sarabun(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final passage = _currentPassage;
    if (passage == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            widget.isThai
                ? 'ไม่พบคำอธิบายสำหรับอายะฮฺนี้'
                : 'No Ibn Kathir commentary found for this ayah.',
            style: GoogleFonts.sarabun(
              fontSize: 15.5,
              color: palette.muted,
            ),
          ),
        ),
      );
    }

    final audio = context.watch<IbnKathirAudioController>();
    final sync = context.watch<TafsirBookSyncService>();
    final passageKey = passage.passageKeyFor(widget.surahId);
    final hasAudio = _isContentThai &&
        audio.hasAudioForPassage(widget.surahId, passageKey);
    final isThisTrack = audio.track?.passageKey == passageKey &&
        audio.phase != TafsirAudioPhase.idle;
    final isThisPlaying = isThisTrack && audio.isPlaying;
    final activeAudioBlockId = isThisTrack ? audio.activeBlockId : null;
    final dockVisible = audio.track != null &&
        audio.phase != TafsirAudioPhase.idle;
    final savedAudioKey = sync.state.audioPassageKey;
    final savedAudioPos = sync.state.audioPositionSec;
    final showWhispersync = !_whispersyncDismissed &&
        !audio.isPlaying &&
        _isContentThai &&
        savedAudioKey != null &&
        savedAudioKey != passageKey &&
        savedAudioPos >= 5.0 &&
        sync.state.audioSurahId == widget.surahId &&
        audio.hasAudioForPassage(widget.surahId, savedAudioKey);

    final topPadding = _tocEntries.isNotEmpty ? 104.0 : 66.0;
    final bottomPadding = dockVisible ? 156.0 : 48.0;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        if (!_barsVisible) {
          setState(() => _barsVisible = true);
        }
      },
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: EdgeInsets.fromLTRB(20, topPadding, 20, bottomPadding),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_showResumePill && _resumeRatio != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: palette.goldSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.goldBorder),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.bookmark_outline_rounded,
                          size: 18,
                          color: palette.gold,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            onTap: _scrollToResumePosition,
                            child: Text(
                              widget.isThai
                                  ? 'อ่านต่อจากจุดเดิม (${(_resumeRatio! * 100).round()}%)'
                                  : 'Resume reading (${(_resumeRatio! * 100).round()}%)',
                              style: GoogleFonts.sarabun(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: palette.inkStrong,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () =>
                              setState(() => _showResumePill = false),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: palette.muted,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                  ),
                if (showWhispersync && _data != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: palette.goldSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: palette.goldBorder),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.volume_up_rounded,
                          size: 16,
                          color: palette.gold,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            onTap: () {
                              setState(() => _whispersyncDismissed = true);
                              final matches = _data!.passages.where(
                                (p) =>
                                    p.passageKeyFor(widget.surahId) ==
                                    savedAudioKey,
                              );
                              if (matches.isNotEmpty) {
                                final target = matches.first;
                                _switchToPassage(target);
                                unawaited(
                                  audio.playTrack(
                                    _trackForPassage(target),
                                    startSec: savedAudioPos,
                                    skipAyahIntro: true,
                                  ),
                                );
                              }
                            },
                            child: Text(
                              widget.isThai
                                  ? 'เสียงอ่านล่าสุดค้างอยู่ที่ ${formatTafsirAudioTime(savedAudioPos)} · ฟังต่อ →'
                                  : 'Audio stopped at ${formatTafsirAudioTime(savedAudioPos)} · Resume →',
                              style: GoogleFonts.sarabun(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: palette.inkStrong,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () =>
                              setState(() => _whispersyncDismissed = true),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: palette.muted,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                  ),
                // Subtle passage metadata strip
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      _metaChip(
                        palette: palette,
                        icon: Icons.menu_book_outlined,
                        label: passage.isMultiVerseRange
                            ? (widget.isThai
                                ? 'อธิบายรวมอายะฮฺ ${passage.verseRange}'
                                : 'Verses ${passage.verseRange}')
                            : (widget.isThai
                                ? 'อายะฮฺ ${passage.verseRange}'
                                : 'Ayah ${passage.verseRange}'),
                      ),
                      _metaChip(
                        palette: palette,
                        icon: Icons.schedule_rounded,
                        label: widget.isThai
                            ? 'อ่าน ~${passage.estMinutes} นาที'
                            : '~${passage.estMinutes} min read',
                      ),
                      if (hasAudio)
                        InkWell(
                          onTap: () {
                            if (isThisTrack) {
                              unawaited(audio.togglePlayPause());
                            } else {
                              unawaited(audio.playTrack(_trackForPassage(passage)));
                            }
                          },
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4.5,
                            ),
                            decoration: BoxDecoration(
                              color: isThisPlaying
                                  ? palette.primary
                                  : palette.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isThisPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 15,
                                  color: isThisPlaying
                                      ? Colors.white
                                      : palette.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isThisPlaying
                                      ? (widget.isThai ? 'กำลังฟัง' : 'Playing')
                                      : (widget.isThai ? 'ฟังเสียง' : 'Listen'),
                                  style: GoogleFonts.sarabun(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: isThisPlaying
                                        ? Colors.white
                                        : palette.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                ..._buildBlockWidgets(
                  passage,
                  palette,
                  thaiProtection,
                  activeAudioBlockId: activeAudioBlockId,
                ),
                _buildPassageNavigator(palette),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _isContentThai
                        ? 'ตัฟซีรอิบนุกะษีร ฉบับย่อ (อัลมิศบาฮุล มุนีร · Darussalam) · แปลไทยและตรวจเทียบต้นฉบับอาหรับ'
                        : 'Tafsir Ibn Kathir (Abridged · Al-Misbah al-Munir / Darussalam)',
                    textAlign: TextAlign.center,
                    style: _readingStyle(
                      fontSize: 12,
                      color: palette.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metaChip({
    required _ReaderPalette palette,
    required IconData icon,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: palette.primarySoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: palette.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: GoogleFonts.sarabun(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: palette.primary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final platformBrightness = Theme.of(context).brightness;
    final palette = _ReaderPalette.resolve(_paperTone, platformBrightness);
    final audio = context.watch<IbnKathirAudioController>();
    final sync = context.watch<TafsirBookSyncService>();
    final dockVisible = kEnableIbnKathirBookAudio &&
        audio.track != null &&
        audio.phase != TafsirAudioPhase.idle;
    final showFollowPill = dockVisible &&
        audio.activeBlockId != null &&
        !audio.followEnabled;
    final audioPalette = IbnKathirAudioPalette(
      background: palette.background,
      surface: palette.surface,
      border: palette.border,
      ink: palette.ink,
      inkStrong: palette.inkStrong,
      muted: palette.muted,
      primary: palette.primary,
      primarySoft: palette.primarySoft,
      gold: palette.gold,
      goldSoft: palette.goldSoft,
      goldBorder: palette.goldBorder,
    );

    return PopScope(
      canPop: !audio.isPlaying,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_confirmAndClose(palette));
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness:
              palette.isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness:
              palette.isDark ? Brightness.dark : Brightness.light,
        ),
        child: Scaffold(
          backgroundColor: palette.background,
          body: SafeArea(
            bottom: !dockVisible,
            child: Stack(
              children: [
                Positioned.fill(child: _buildBodyState(palette)),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: AnimatedSlide(
                    offset: _barsVisible ? Offset.zero : const Offset(0, -1),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: _barsVisible ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      child: IgnorePointer(
                        ignoring: !_barsVisible,
                        child: _buildTopChrome(palette),
                      ),
                    ),
                  ),
                ),
                if (showFollowPill)
                  Positioned(
                    bottom: 132,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Material(
                        color: palette.primary,
                        borderRadius: BorderRadius.circular(999),
                        elevation: 4,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: _handleLocateActiveAudio,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.volume_up_rounded,
                                  size: 15,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  widget.isThai
                                      ? 'ไปจุดที่กำลังฟัง'
                                      : 'Jump to playing text',
                                  style: GoogleFonts.sarabun(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (dockVisible)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IbnKathirAudioDock(
                      audio: audio,
                      sync: sync,
                      palette: audioPalette,
                      isThai: widget.isThai,
                      onLocateActive: _handleLocateActiveAudio,
                      onPrevPassage: _hasAdjacentAudioPassage(-1) ||
                              (audio.phase == TafsirAudioPhase.tafsir &&
                                  audio.currentTime > 5.0)
                          ? () => _stepAudioPassage(-1)
                          : null,
                      onNextPassage: _hasAdjacentAudioPassage(1)
                          ? () => _stepAudioPassage(1)
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
