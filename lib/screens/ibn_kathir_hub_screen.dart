import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/offline_surah_names.dart';
import '../providers/settings_provider.dart';
import '../providers/supabase_provider.dart';
import '../services/ibn_kathir_audio_controller.dart';
import '../services/ibn_kathir_episodes.dart';
import '../services/tafsir_book_audio_service.dart';
import '../services/tafsir_book_sync_service.dart';
import '../widgets/ibn_kathir_audio_dock.dart';
import 'ibn_kathir_reader_screen.dart';

enum _HubMode { read, podcast }

enum _ReadTab { toc, saved }

enum _TocFilter { all, unread, completed }

/// Dedicated Ibn Kathir Hub with Read (Book TOC + Saved) and Podcast (Virtual Episodes)
/// modes sharing the exact same 3 Supabase tables (`user_tafsir_*`).
class IbnKathirHubScreen extends StatefulWidget {
  final bool isThai;
  final bool initialPodcastMode;

  const IbnKathirHubScreen({
    super.key,
    required this.isThai,
    this.initialPodcastMode = false,
  });

  @override
  State<IbnKathirHubScreen> createState() => _IbnKathirHubScreenState();
}

class _IbnKathirHubScreenState extends State<IbnKathirHubScreen> {
  static const String _prefModeKey = 'ik_hub_mode_v1';

  final TextEditingController _searchCtrl = TextEditingController();
  IbnKathirBookIndex? _bookIndex;
  List<VirtualEpisode> _allEpisodes = const <VirtualEpisode>[];
  bool _loading = true;
  bool _loadFailed = false;

  _HubMode _hubMode = _HubMode.read;
  _ReadTab _readTab = _ReadTab.toc;
  _TocFilter _tocFilter = _TocFilter.all;
  PodcastSeriesFilter _seriesFilter = PodcastSeriesFilter.all;
  PodcastStatusFilter _statusFilter = PodcastStatusFilter.all;
  String _query = '';
  final Set<int> _expandedSurahs = <int>{};

  @override
  void initState() {
    super.initState();
    _hubMode = widget.initialPodcastMode ? _HubMode.podcast : _HubMode.read;
    if (!widget.initialPodcastMode) {
      unawaited(_restoreHubMode());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _hydrateSync();
      if (kEnableIbnKathirBookAudio) {
        unawaited(context.read<IbnKathirAudioController>().ensureManifestLoaded());
      }
    });
    unawaited(_loadIndex());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _hydrateSync() {
    try {
      final userId = context.read<SupabaseProvider>().user?.id ?? '';
      unawaited(
        context.read<TafsirBookSyncService>().ensureHydrated(userId: userId),
      );
    } catch (_) {}
  }

  Future<void> _restoreHubMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefModeKey);
      if (!mounted || saved == null) return;
      if (saved == 'podcast' && _hubMode != _HubMode.podcast) {
        setState(() => _hubMode = _HubMode.podcast);
      }
    } catch (_) {}
  }

  Future<void> _setHubMode(_HubMode next) async {
    if (_hubMode == next) return;
    setState(() => _hubMode = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefModeKey,
        next == _HubMode.podcast ? 'podcast' : 'read',
      );
    } catch (_) {}
  }

  Future<void> _loadIndex({bool force = false}) async {
    if (mounted) {
      setState(() {
        _loading = _bookIndex == null;
        _loadFailed = false;
      });
    }
    final loaded = await IbnKathirBookIndexService.instance.load(force: force);
    if (!mounted) return;
    setState(() {
      _bookIndex = loaded;
      _allEpisodes = buildAllVirtualEpisodes(loaded);
      _loading = false;
      _loadFailed = loaded == null;
    });
  }

  String _surahName(int surahId) {
    final key = surahId.toString();
    return widget.isThai
        ? (offlineSurahNamesTh[key] ?? 'ซูเราะฮฺ $surahId')
        : (offlineSurahNamesEn[key] ?? 'Surah $surahId');
  }

  void _openReader(int surahId, {int startAyah = 1}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => IbnKathirReaderScreen(
          surahId: surahId,
          surahName: _surahName(surahId),
          initialVerseId: startAyah.toString(),
          isThai: widget.isThai,
          tafsirLang: widget.isThai ? 'th' : 'en',
        ),
      ),
    );
  }

  void _playPassage(
    IbnKathirAudioController audio,
    int surahId,
    IbnKathirIndexPassage p,
  ) {
    if (audio.track?.passageKey == p.passageKey &&
        audio.phase != TafsirAudioPhase.idle) {
      unawaited(audio.togglePlayPause());
      return;
    }
    unawaited(
      audio.playTrack(
        TafsirActiveTrack(
          surahId: surahId,
          passageKey: p.passageKey,
          verseRange: p.verseRange,
          startAyah: p.startAyah,
          verses: p.verseListFor(surahId),
        ),
      ),
    );
  }

  String _formatSec(double rawSec) {
    final sec = rawSec.isFinite && rawSec > 0 ? rawSec.floor() : 0;
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$m:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<SettingsProvider>().getAppColors();
    final sync = context.watch<TafsirBookSyncService>();
    final audio = context.watch<IbnKathirAudioController>();
    final isThai = widget.isThai;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bgColor = isDark ? const Color(0xFF121619) : const Color(0xFFFBF9F5);
    final cardColor = isDark ? const Color(0xFF191F23) : Colors.white;
    final warmCard =
        isDark ? const Color(0xFF1F1C14) : const Color(0xFFFBF7EE);
    final primary = isDark ? const Color(0xFF53B39B) : const Color(0xFF0E5A4A);
    final gold = isDark ? const Color(0xFFCCA252) : const Color(0xFF8A6530);
    final borderColor =
        isDark ? const Color(0xFF29333A) : const Color(0xFFE6E0D3);
    final inkStrong =
        isDark ? const Color(0xFFF3F5F3) : const Color(0xFF1B241F);
    final inkMuted = isDark ? const Color(0xFF8FA09A) : const Color(0xFF6B7972);

    final dockVisible = kEnableIbnKathirBookAudio &&
        audio.track != null &&
        audio.phase != TafsirAudioPhase.idle;
    final audioPalette = IbnKathirAudioPalette(
      background: bgColor,
      surface: cardColor,
      border: borderColor,
      ink: colors.foreground,
      inkStrong: inkStrong,
      muted: inkMuted,
      primary: primary,
      primarySoft: isDark ? const Color(0xFF182A26) : const Color(0xFFE7F1EC),
      gold: gold,
      goldSoft: isDark ? const Color(0xFF282013) : const Color(0xFFF6EFE1),
      goldBorder: isDark ? const Color(0xFF543F20) : const Color(0xFFD5BE93),
    );

    final index = _bookIndex;
    final completedKeys = sync.completedKeys;
    final totalPassages = index?.totalPassages ?? 1896;
    final completedCount = completedKeys.length;
    final progressPct = totalPassages > 0
        ? ((completedCount / totalPassages) * 100).clamp(0.0, 100.0)
        : 0.0;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              size: 19, color: inkStrong),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isThai ? 'ตัฟซีร อิบนุ กะษีร' : 'Tafsir Ibn Kathir',
              style: GoogleFonts.sarabun(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: inkStrong,
              ),
            ),
            Text(
              isThai
                  ? '114 ซูเราะฮฺ · $totalPassages ช่วงอายะฮฺ'
                  : '114 Surahs · $totalPassages passages',
              style: GoogleFonts.sarabun(
                fontSize: 11.5,
                color: inkMuted,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => unawaited(_loadIndex(force: true)),
            tooltip: isThai ? 'รีเฟรชสารบัญ' : 'Refresh index',
            icon: Icon(Icons.refresh_rounded, color: inkMuted, size: 21),
          ),
        ],
      ),
      body: Stack(
        children: [
          RefreshIndicator(
            color: primary,
            onRefresh: () async {
              await _loadIndex(force: true);
              if (kEnableIbnKathirBookAudio) {
                await audio.ensureManifestLoaded();
              }
            },
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                dockVisible ? 148 : 32,
              ),
              children: [
                // 2-Segment Switch: Read | Listen (Podcast)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _SegmentButton(
                          active: _hubMode == _HubMode.read,
                          activeColor: primary,
                          inactiveTextColor: inkMuted,
                          icon: Icons.menu_book_rounded,
                          label: isThai ? 'อ่าน' : 'Read',
                          onTap: () => unawaited(_setHubMode(_HubMode.read)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _SegmentButton(
                          active: _hubMode == _HubMode.podcast,
                          activeColor: gold,
                          inactiveTextColor: inkMuted,
                          icon: Icons.headphones_rounded,
                          label: isThai ? 'ฟัง (Podcast)' : 'Listen (Podcast)',
                          onTap: () => unawaited(_setHubMode(_HubMode.podcast)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isThai
                      ? 'ซิงค์ความคืบหน้าเดียวกันทั้งโหมดอ่าน · หน้าต่างอายะฮฺ · และ Podcast'
                      : 'Synced across Read, Verse Modal, and Podcast mode',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.sarabun(fontSize: 11.5, color: inkMuted),
                ),
                const SizedBox(height: 14),

                // Shared Search Pill
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: GoogleFonts.sarabun(fontSize: 14, color: inkStrong),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: cardColor,
                    prefixIcon: Icon(Icons.search_rounded,
                        size: 20, color: primary),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                            icon: Icon(Icons.close_rounded,
                                size: 18, color: inkMuted),
                          )
                        : null,
                    hintText: isThai
                        ? 'ค้นหาชื่อซูเราะฮฺ เลขซูเราะฮฺ หรือหัวข้อ...'
                        : 'Search Surah name, number, or topic...',
                    hintStyle: GoogleFonts.sarabun(
                        fontSize: 13.5, color: inkMuted),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 11),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(color: primary, width: 1.4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                if (_loading)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: CircularProgressIndicator(color: primary),
                    ),
                  )
                else if (_loadFailed || index == null)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.wifi_off_rounded,
                            size: 32, color: inkMuted),
                        const SizedBox(height: 8),
                        Text(
                          isThai
                              ? 'ไม่สามารถโหลดสารบัญได้ กรุณาตรวจสอบอินเทอร์เน็ตแล้วลองใหม่'
                              : 'Unable to load the index. Check your internet and retry.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.sarabun(
                              fontSize: 13.5, color: inkMuted),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: () => unawaited(_loadIndex(force: true)),
                          style: ElevatedButton.styleFrom(
                            elevation: 0,
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: Text(isThai ? 'ลองใหม่' : 'Retry'),
                        ),
                      ],
                    ),
                  )
                else if (_hubMode == _HubMode.podcast)
                  ..._buildPodcastView(
                    index: index,
                    sync: sync,
                    audio: audio,
                    completedKeys: completedKeys,
                    cardColor: cardColor,
                    warmCard: warmCard,
                    borderColor: borderColor,
                    primary: primary,
                    gold: gold,
                    inkStrong: inkStrong,
                    inkMuted: inkMuted,
                  )
                else
                  ..._buildReadView(
                    index: index,
                    sync: sync,
                    audio: audio,
                    completedKeys: completedKeys,
                    completedCount: completedCount,
                    totalPassages: totalPassages,
                    progressPct: progressPct,
                    cardColor: cardColor,
                    warmCard: warmCard,
                    borderColor: borderColor,
                    primary: primary,
                    gold: gold,
                    inkStrong: inkStrong,
                    inkMuted: inkMuted,
                  ),
              ],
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
                isThai: isThai,
                onLocateActive: () {
                  final t = audio.track;
                  if (t != null) {
                    _openReader(t.surahId, startAyah: t.startAyah);
                  }
                },
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildPodcastView({
    required IbnKathirBookIndex index,
    required TafsirBookSyncService sync,
    required IbnKathirAudioController audio,
    required Set<String> completedKeys,
    required Color cardColor,
    required Color warmCard,
    required Color borderColor,
    required Color primary,
    required Color gold,
    required Color inkStrong,
    required Color inkMuted,
  }) {
    final isThai = widget.isThai;
    final allEpisodes = _allEpisodes;
    final activePassageKey = audio.track?.passageKey ?? sync.state.audioPassageKey;
    final activePosSec = audio.track != null
        ? audio.currentTime
        : sync.state.audioPositionSec;
    final activeDurSec = audio.track != null ? audio.duration : 0.0;

    bool hasAudio(int surahId, String pKey) =>
        kEnableIbnKathirBookAudio &&
        isThai &&
        audio.hasAudioForPassage(surahId, pKey);

    var totalEp = 0;
    var playedEp = 0;
    var playableEp = 0;
    final items = <({VirtualEpisode ep, EpisodeProgress prog})>[];
    ({VirtualEpisode ep, EpisodeProgress prog})? nextUnplayed;

    for (final ep in allEpisodes) {
      if (!matchesPodcastSeries(ep.surahId, _seriesFilter)) continue;
      final prog = computeEpisodeProgress(
        episode: ep,
        completedKeys: completedKeys,
        hasAudioForPassage: hasAudio,
        activePassageKey: activePassageKey,
        activePosSec: activePosSec,
        activeDurSec: activeDurSec,
      );
      totalEp++;
      if (prog.isFullyPlayed) playedEp++;
      if (prog.playableCount > 0) playableEp++;

      if (_statusFilter == PodcastStatusFilter.unplayed && prog.isFullyPlayed) {
        continue;
      }
      if (_statusFilter == PodcastStatusFilter.played && !prog.isFullyPlayed) {
        continue;
      }
      if (_query.trim().isNotEmpty) {
        final q = _query.trim().toLowerCase();
        final nameHit = IbnKathirBookIndexService.matchesSurahQuery(
          ep.surahId,
          q,
          nameTh: _surahName(ep.surahId),
          nameEn: offlineSurahNamesEn[ep.surahId.toString()] ?? '',
        );
        final textHit = ep.verseRangeSpan.toLowerCase().contains(q) ||
            ep.titleTh.toLowerCase().contains(q) ||
            ep.titleEn.toLowerCase().contains(q);
        if (!nameHit && !textHit) continue;
      }

      final entry = (ep: ep, prog: prog);
      items.add(entry);
      if (nextUnplayed == null &&
          !prog.isFullyPlayed &&
          prog.playableCount > 0 &&
          prog.resumePassage != null) {
        nextUnplayed = entry;
      }
    }

    // Resume listening card info
    final hasHistory =
        sync.state.audioSurahId != null && sync.state.audioPassageKey != null;

    return <Widget>[
      // Hero Card
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: warmCard,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: gold.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: gold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    isThai
                        ? 'ตอนจำลอง ~15–25 นาที'
                        : 'Virtual episodes ~15–25m',
                    style: GoogleFonts.sarabun(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: gold,
                    ),
                  ),
                ),
                Text(
                  isThai
                      ? 'ฟังจบ $playedEp/$totalEp ตอน · พร้อมเสียง $playableEp'
                      : '$playedEp/$totalEp played · $playableEp ready',
                  style: GoogleFonts.sarabun(fontSize: 11.5, color: inkMuted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              hasHistory
                  ? (isThai
                      ? 'ฟังต่อ · ซูเราะฮฺ${_surahName(sync.state.audioSurahId!)}'
                      : 'Resume · ${_surahName(sync.state.audioSurahId!)}')
                  : (isThai
                      ? 'พอดแคสต์ตัฟซีร อิบนุ กะษีร'
                      : 'Tafsir Ibn Kathir Podcast'),
              style: GoogleFonts.sarabun(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: inkStrong,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              hasHistory
                  ? (isThai
                      ? 'ค้างไว้ที่ ${_formatSec(activePosSec)} · กดเล่นต่อเนื่องได้ทันที'
                      : 'Stopped at ${_formatSec(activePosSec)} · Tap to continue')
                  : (isThai
                      ? 'รวมช่วงสั้น ๆ ให้ฟังต่อเนื่องข้ามช่วงและข้ามซูเราะฮฺ'
                      : 'Short passages grouped for seamless playback across Surahs'),
              style: GoogleFonts.sarabun(fontSize: 12.5, color: inkMuted),
            ),
            if (nextUnplayed != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _playPassage(
                    audio,
                    nextUnplayed!.ep.surahId,
                    nextUnplayed.prog.resumePassage!,
                  ),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: gold,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(
                    isThai
                        ? 'เล่นตอนที่ยังไม่ได้ฟัง'
                        : 'Play Next Unplayed',
                    style: GoogleFonts.sarabun(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),

      // Series filter pills
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _FilterPill(
              active: _seriesFilter == PodcastSeriesFilter.all,
              activeColor: gold,
              borderColor: borderColor,
              cardColor: cardColor,
              textColor: inkMuted,
              label: isThai ? 'ทั้งหมด (114)' : 'All (114)',
              onTap: () =>
                  setState(() => _seriesFilter = PodcastSeriesFilter.all),
            ),
            const SizedBox(width: 8),
            _FilterPill(
              active: _seriesFilter == PodcastSeriesFilter.popular,
              activeColor: gold,
              borderColor: borderColor,
              cardColor: cardColor,
              textColor: inkMuted,
              label: isThai ? 'ซูเราะฮฺยอดนิยม' : 'Popular',
              onTap: () =>
                  setState(() => _seriesFilter = PodcastSeriesFilter.popular),
            ),
            const SizedBox(width: 8),
            _FilterPill(
              active: _seriesFilter == PodcastSeriesFilter.juzAmma,
              activeColor: gold,
              borderColor: borderColor,
              cardColor: cardColor,
              textColor: inkMuted,
              label: isThai ? 'ญุซอ์อัมมา (78–114)' : 'Juz Amma (78–114)',
              onTap: () =>
                  setState(() => _seriesFilter = PodcastSeriesFilter.juzAmma),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      // Status filter pills
      Row(
        children: [
          _FilterPill(
            active: _statusFilter == PodcastStatusFilter.all,
            activeColor: primary,
            borderColor: borderColor,
            cardColor: cardColor,
            textColor: inkMuted,
            label: isThai ? 'ทั้งหมด' : 'All',
            onTap: () =>
                setState(() => _statusFilter = PodcastStatusFilter.all),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            active: _statusFilter == PodcastStatusFilter.unplayed,
            activeColor: primary,
            borderColor: borderColor,
            cardColor: cardColor,
            textColor: inkMuted,
            label: isThai ? 'ยังไม่ได้ฟัง' : 'Unplayed',
            onTap: () =>
                setState(() => _statusFilter = PodcastStatusFilter.unplayed),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            active: _statusFilter == PodcastStatusFilter.played,
            activeColor: primary,
            borderColor: borderColor,
            cardColor: cardColor,
            textColor: inkMuted,
            label: isThai ? 'ฟังจบแล้ว' : 'Played',
            onTap: () =>
                setState(() => _statusFilter = PodcastStatusFilter.played),
          ),
        ],
      ),
      const SizedBox(height: 12),

      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Text(
            isThai
                ? 'ไม่พบตอนพอดแคสต์ที่ตรงกับตัวกรอง'
                : 'No episodes match this filter.',
            textAlign: TextAlign.center,
            style: GoogleFonts.sarabun(fontSize: 13.5, color: inkMuted),
          ),
        )
      else ...[
        for (final item in items.take(120)) ...[
          _buildEpisodeCard(
            ep: item.ep,
            prog: item.prog,
            audio: audio,
            cardColor: cardColor,
            warmCard: warmCard,
            borderColor: borderColor,
            primary: primary,
            gold: gold,
            inkStrong: inkStrong,
            inkMuted: inkMuted,
          ),
          const SizedBox(height: 9),
        ],
        if (items.length > 120)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              isThai
                  ? 'แสดง 120 ตอนแรกจาก ${items.length} ตอน — พิมพ์ค้นหาหรือเลือกซีรีส์เพื่อกรอง'
                  : 'Showing first 120 of ${items.length} episodes — search or pick a series to filter.',
              textAlign: TextAlign.center,
              style: GoogleFonts.sarabun(fontSize: 12, color: inkMuted),
            ),
          ),
      ],
    ];
  }

  Widget _buildEpisodeCard({
    required VirtualEpisode ep,
    required EpisodeProgress prog,
    required IbnKathirAudioController audio,
    required Color cardColor,
    required Color warmCard,
    required Color borderColor,
    required Color primary,
    required Color gold,
    required Color inkStrong,
    required Color inkMuted,
  }) {
    final isThai = widget.isThai;
    final hasPlayable = prog.playableCount > 0 && prog.resumePassage != null;
    final isThisEpActive = audio.track != null &&
        ep.passages.any((p) => p.passageKey == audio.track!.passageKey);
    final isThisEpPlaying = isThisEpActive && audio.isPlaying;
    final surahTitle = _surahName(ep.surahId);
    final subtitle = isThai
        ? (ep.titleTh.isNotEmpty ? ep.titleTh : ep.titleEn)
        : (ep.titleEn.isNotEmpty ? ep.titleEn : ep.titleTh);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: isThisEpActive ? warmCard : cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isThisEpActive ? gold : borderColor,
        ),
      ),
      child: Row(
        children: [
          if (hasPlayable)
            InkWell(
              onTap: () => _playPassage(audio, ep.surahId, prog.resumePassage!),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: isThisEpPlaying ? primary : gold,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isThisEpPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            )
          else
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: borderColor.withValues(alpha: 0.35),
                shape: BoxShape.circle,
                border: Border.all(color: borderColor),
              ),
              child: Icon(Icons.volume_off_rounded, color: inkMuted, size: 19),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      ep.totalInSurah > 1
                          ? (isThai
                              ? 'ซูเราะฮฺ ${ep.surahId} · ตอนที่ ${ep.episodeIndex}/${ep.totalInSurah}'
                              : 'Surah ${ep.surahId} · Ep ${ep.episodeIndex}/${ep.totalInSurah}')
                          : (isThai
                              ? 'ซูเราะฮฺ ${ep.surahId}'
                              : 'Surah ${ep.surahId}'),
                      style: GoogleFonts.sarabun(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: gold,
                      ),
                    ),
                    Text(
                      '· ${ep.verseRangeSpan} · ${IbnKathirBookIndexService.formatHoursMinutes(ep.estMinutes, isThai: isThai)}',
                      style: GoogleFonts.sarabun(
                        fontSize: 11,
                        color: inkMuted,
                      ),
                    ),
                    if (prog.isFullyPlayed)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isThai ? '✓ จบแล้ว' : '✓ Played',
                          style: GoogleFonts.sarabun(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                      ),
                    if (!hasPlayable)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: borderColor.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isThai ? 'เสียงเร็วๆ นี้' : 'Audio coming soon',
                          style: GoogleFonts.sarabun(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: inkMuted,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle.isNotEmpty ? '$surahTitle — $subtitle' : surahTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.sarabun(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: inkStrong,
                  ),
                ),
                if (prog.progressPct > 0 && !prog.isFullyPlayed) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: prog.progressPct / 100.0,
                            minHeight: 4,
                            backgroundColor: borderColor.withValues(alpha: 0.5),
                            color: gold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${prog.progressPct}%',
                        style: GoogleFonts.sarabun(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: gold,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: () => _openReader(
              ep.surahId,
              startAyah: (prog.resumePassage ?? ep.passages.first).startAyah,
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: primary,
              side: BorderSide(color: borderColor),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            child: Text(
              isThai ? 'อ่าน' : 'Read',
              style: GoogleFonts.sarabun(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildReadView({
    required IbnKathirBookIndex index,
    required TafsirBookSyncService sync,
    required IbnKathirAudioController audio,
    required Set<String> completedKeys,
    required int completedCount,
    required int totalPassages,
    required double progressPct,
    required Color cardColor,
    required Color warmCard,
    required Color borderColor,
    required Color primary,
    required Color gold,
    required Color inkStrong,
    required Color inkMuted,
  }) {
    final isThai = widget.isThai;
    final state = sync.state;
    final lastSurahId = state.lastSurahId ?? 1;
    final hasLastRead = state.lastSurahId != null && state.lastPassageKey != null;

    var completedSurahs = 0;
    for (final s in index.surahs) {
      if (s.passageCount > 0 &&
          s.passages.every((p) => completedKeys.contains(p.passageKey))) {
        completedSurahs++;
      }
    }

    final q = _query.trim().toLowerCase();
    final filteredSurahs = <IbnKathirIndexSurah>[];
    for (final s in index.surahs) {
      final doneCount =
          s.passages.where((p) => completedKeys.contains(p.passageKey)).length;
      final isDone = s.passageCount > 0 && doneCount >= s.passageCount;
      if (_tocFilter == _TocFilter.completed && doneCount == 0) continue;
      if (_tocFilter == _TocFilter.unread && isDone) continue;
      if (q.isNotEmpty) {
        final nameHit = IbnKathirBookIndexService.matchesSurahQuery(
          s.surahId,
          q,
          nameTh: _surahName(s.surahId),
          nameEn: offlineSurahNamesEn[s.surahId.toString()] ?? '',
        );
        final pHit = s.passages.any(
          (p) =>
              p.verseRange.toLowerCase().contains(q) ||
              p.title.toLowerCase().contains(q) ||
              p.titleEn.toLowerCase().contains(q),
        );
        if (!nameHit && !pHit) continue;
      }
      filteredSurahs.add(s);
    }

    return <Widget>[
      // Continue Reading Card + Book Stats
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  hasLastRead
                      ? (isThai ? 'อ่านต่อ' : 'Continue Reading')
                      : (isThai ? 'เริ่มอ่าน' : 'Start Reading'),
                  style: GoogleFonts.sarabun(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: primary,
                  ),
                ),
                Text(
                  hasLastRead
                      ? '${(state.scrollRatio * 100).round()}%'
                      : '1:1',
                  style: GoogleFonts.sarabun(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: inkMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              hasLastRead
                  ? '${_surahName(lastSurahId)}${state.lastVerseRange != null ? ' · ${state.lastVerseRange}' : ''}'
                  : (isThai
                      ? 'บทนำ ซูเราะฮฺอัลฟาติฮะฮฺ'
                      : 'Al-Fatihah Introduction'),
              style: GoogleFonts.sarabun(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: inkStrong,
              ),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progressPct / 100.0,
                minHeight: 6,
                backgroundColor: borderColor.withValues(alpha: 0.5),
                color: primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isThai
                  ? 'อ่านจบแล้ว $completedCount / $totalPassages ช่วง · $completedSurahs / 114 ซูเราะฮฺ (${progressPct.toStringAsFixed(1)}%)'
                  : '$completedCount / $totalPassages passages · $completedSurahs / 114 Surahs (${progressPct.toStringAsFixed(1)}%)',
              style: GoogleFonts.sarabun(fontSize: 12, color: inkMuted),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  final startAyah = _parseStartAyah(state.lastVerseRange);
                  _openReader(lastSurahId, startAyah: startAyah);
                },
                style: ElevatedButton.styleFrom(
                  elevation: 0,
                  backgroundColor: primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.menu_book_rounded, size: 18),
                label: Text(
                  hasLastRead
                      ? (isThai ? 'เปิดอ่านต่อ' : 'Resume Reading')
                      : (isThai ? 'เริ่มอ่านบทนำ' : 'Start Reading'),
                  style: GoogleFonts.sarabun(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),

      // Sub-tabs: 114-Surah TOC | Saved
      Row(
        children: [
          _FilterPill(
            active: _readTab == _ReadTab.toc,
            activeColor: primary,
            borderColor: borderColor,
            cardColor: cardColor,
            textColor: inkMuted,
            label: isThai ? 'สารบัญ 114 ซูเราะฮฺ' : '114 Surahs',
            onTap: () => setState(() => _readTab = _ReadTab.toc),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            active: _readTab == _ReadTab.saved,
            activeColor: gold,
            borderColor: borderColor,
            cardColor: cardColor,
            textColor: inkMuted,
            label: isThai
                ? 'ที่บันทึกไว้ (${sync.bookmarks.length})'
                : 'Saved (${sync.bookmarks.length})',
            onTap: () => setState(() => _readTab = _ReadTab.saved),
          ),
        ],
      ),
      const SizedBox(height: 12),

      if (_readTab == _ReadTab.saved) ...[
        if (sync.bookmarks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(
              isThai
                  ? 'ยังไม่มีที่คั่นหน้าหรือบันทึกส่วนตัว'
                  : 'No saved passages or notes yet.',
              textAlign: TextAlign.center,
              style: GoogleFonts.sarabun(fontSize: 13.5, color: inkMuted),
            ),
          )
        else
          for (final bm in sync.bookmarks) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_surahName(bm.surahId)} · ${bm.verseRange}',
                          style: GoogleFonts.sarabun(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => unawaited(sync.removeBookmark(bm.id)),
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 18, color: inkMuted),
                        tooltip: isThai ? 'ลบ' : 'Remove',
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  if ((bm.excerpt ?? '').isNotEmpty)
                    Text(
                      bm.excerpt!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.sarabun(fontSize: 13, color: inkMuted),
                    ),
                  if ((bm.note ?? '').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: warmCard,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        bm.note!,
                        style:
                            GoogleFonts.sarabun(fontSize: 12.5, color: gold),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => _openReader(
                        bm.surahId,
                        startAyah: _parseStartAyah(bm.verseRange),
                      ),
                      child: Text(
                        isThai ? 'เปิดอ่าน →' : 'Open →',
                        style: GoogleFonts.sarabun(
                          fontWeight: FontWeight.w700,
                          color: primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 9),
          ],
      ] else ...[
        Row(
          children: [
            _FilterPill(
              active: _tocFilter == _TocFilter.all,
              activeColor: primary,
              borderColor: borderColor,
              cardColor: cardColor,
              textColor: inkMuted,
              label: isThai ? 'ทั้งหมด' : 'All',
              onTap: () => setState(() => _tocFilter = _TocFilter.all),
            ),
            const SizedBox(width: 8),
            _FilterPill(
              active: _tocFilter == _TocFilter.unread,
              activeColor: primary,
              borderColor: borderColor,
              cardColor: cardColor,
              textColor: inkMuted,
              label: isThai ? 'ยังไม่อ่าน' : 'Unread',
              onTap: () => setState(() => _tocFilter = _TocFilter.unread),
            ),
            const SizedBox(width: 8),
            _FilterPill(
              active: _tocFilter == _TocFilter.completed,
              activeColor: primary,
              borderColor: borderColor,
              cardColor: cardColor,
              textColor: inkMuted,
              label: isThai ? 'อ่านจบแล้ว' : 'Completed',
              onTap: () => setState(() => _tocFilter = _TocFilter.completed),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final s in filteredSurahs) ...[
          _buildSurahTile(
            surah: s,
            sync: sync,
            audio: audio,
            completedKeys: completedKeys,
            cardColor: cardColor,
            borderColor: borderColor,
            primary: primary,
            gold: gold,
            inkStrong: inkStrong,
            inkMuted: inkMuted,
          ),
          const SizedBox(height: 8),
        ],
      ],
    ];
  }

  Widget _buildSurahTile({
    required IbnKathirIndexSurah surah,
    required TafsirBookSyncService sync,
    required IbnKathirAudioController audio,
    required Set<String> completedKeys,
    required Color cardColor,
    required Color borderColor,
    required Color primary,
    required Color gold,
    required Color inkStrong,
    required Color inkMuted,
  }) {
    final isThai = widget.isThai;
    final doneCount = surah.passages
        .where((p) => completedKeys.contains(p.passageKey))
        .length;
    final isDone = surah.passageCount > 0 && doneCount >= surah.passageCount;
    final expanded = _expandedSurahs.contains(surah.surahId);

    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () {
              setState(() {
                if (expanded) {
                  _expandedSurahs.remove(surah.surahId);
                } else {
                  _expandedSurahs.add(surah.surahId);
                }
              });
            },
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: isDone
                          ? primary
                          : primary.withValues(alpha: doneCount > 0 ? 0.14 : 0.06),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    alignment: Alignment.center,
                    child: isDone
                        ? const Icon(Icons.check_rounded,
                            size: 18, color: Colors.white)
                        : Text(
                            '${surah.surahId}',
                            style: GoogleFonts.sarabun(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: primary,
                            ),
                          ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _surahName(surah.surahId),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sarabun(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: inkStrong,
                          ),
                        ),
                        Text(
                          isThai
                              ? '$doneCount/${surah.passageCount} ช่วง · ~${IbnKathirBookIndexService.formatHoursMinutes(surah.totalEstMinutes, isThai: true)}'
                              : '$doneCount/${surah.passageCount} passages · ~${IbnKathirBookIndexService.formatHoursMinutes(surah.totalEstMinutes, isThai: false)}',
                          style: GoogleFonts.sarabun(
                              fontSize: 11.5, color: inkMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => _openReader(surah.surahId),
                    icon: Icon(Icons.open_in_new_rounded,
                        size: 18, color: primary),
                    tooltip: isThai ? 'เปิดอ่าน' : 'Read',
                    visualDensity: VisualDensity.compact,
                  ),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 1, color: borderColor),
            for (final p in surah.passages) ...[
              _buildPassageRow(
                surahId: surah.surahId,
                passage: p,
                sync: sync,
                audio: audio,
                isDone: completedKeys.contains(p.passageKey),
                primary: primary,
                gold: gold,
                inkStrong: inkStrong,
                inkMuted: inkMuted,
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildPassageRow({
    required int surahId,
    required IbnKathirIndexPassage passage,
    required TafsirBookSyncService sync,
    required IbnKathirAudioController audio,
    required bool isDone,
    required Color primary,
    required Color gold,
    required Color inkStrong,
    required Color inkMuted,
  }) {
    final isThai = widget.isThai;
    final hasAudio = kEnableIbnKathirBookAudio &&
        isThai &&
        audio.hasAudioForPassage(surahId, passage.passageKey);
    final isPlayingThis =
        hasAudio && audio.track?.passageKey == passage.passageKey && audio.isPlaying;
    final rawTitle = isThai
        ? (passage.title.isNotEmpty ? passage.title : passage.titleEn)
        : (passage.titleEn.isNotEmpty ? passage.titleEn : passage.title);
    final title = isRevelationOnlyHeading(rawTitle) ? '' : rawTitle;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 8, 4),
      child: Row(
        children: [
          Checkbox(
            value: isDone,
            activeColor: primary,
            visualDensity: VisualDensity.compact,
            onChanged: (_) {
              if (isDone) {
                unawaited(sync.unmarkPassageCompleted(passage.passageKey));
              } else {
                unawaited(
                  sync.markPassageCompleted(
                    passageKey: passage.passageKey,
                    surahId: surahId,
                    verseRange: passage.verseRange,
                    completedVia: 'manual',
                  ),
                );
              }
            },
          ),
          Expanded(
            child: InkWell(
              onTap: () => _openReader(surahId, startAyah: passage.startAyah),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${passage.verseRange} · ~${passage.estMinutes} ${isThai ? 'นาที' : 'm'}',
                      style: GoogleFonts.sarabun(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: primary,
                      ),
                    ),
                    if (title.isNotEmpty)
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.sarabun(
                          fontSize: 12.5,
                          color: isDone ? inkMuted : inkStrong,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (hasAudio)
            IconButton(
              onPressed: () => _playPassage(audio, surahId, passage),
              icon: Icon(
                isPlayingThis
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_filled_rounded,
                color: isPlayingThis ? primary : gold,
                size: 26,
              ),
              tooltip: isThai ? 'ฟังเสียง' : 'Listen',
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }

  int _parseStartAyah(String? verseRange) {
    if (verseRange == null) return 1;
    final m = RegExp(r'^\d+:(\d+)').firstMatch(verseRange.trim());
    return int.tryParse(m?.group(1) ?? '') ?? 1;
  }
}

class _SegmentButton extends StatelessWidget {
  final bool active;
  final Color activeColor;
  final Color inactiveTextColor;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.active,
    required this.activeColor,
    required this.inactiveTextColor,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(
          color: active ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 16, color: active ? Colors.white : inactiveTextColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.sarabun(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: active ? Colors.white : inactiveTextColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final bool active;
  final Color activeColor;
  final Color borderColor;
  final Color cardColor;
  final Color textColor;
  final String label;
  final VoidCallback onTap;

  const _FilterPill({
    required this.active,
    required this.activeColor,
    required this.borderColor,
    required this.cardColor,
    required this.textColor,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6.5),
        decoration: BoxDecoration(
          color: active ? activeColor : cardColor,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? activeColor : borderColor),
        ),
        child: Text(
          label,
          style: GoogleFonts.sarabun(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : textColor,
          ),
        ),
      ),
    );
  }
}
