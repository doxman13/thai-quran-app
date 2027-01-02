import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/audio/umar_thai_audio.dart';
import '../data/offline_surah_names.dart';
import '../services/ibn_kathir_audio_controller.dart';
import '../services/tafsir_book_audio_service.dart';
import '../services/tafsir_book_sync_service.dart';

class IbnKathirAudioPalette {
  final Color background;
  final Color surface;
  final Color border;
  final Color ink;
  final Color inkStrong;
  final Color muted;
  final Color primary;
  final Color primarySoft;
  final Color gold;
  final Color goldSoft;
  final Color goldBorder;

  const IbnKathirAudioPalette({
    required this.background,
    required this.surface,
    required this.border,
    required this.ink,
    required this.inkStrong,
    required this.muted,
    required this.primary,
    required this.primarySoft,
    required this.gold,
    required this.goldSoft,
    required this.goldBorder,
  });
}

/// Compact portrait/landscape-safe persistent mini-player & settings sheet
/// for Tafsir Ibn Kathir (`169`) audio inside `IbnKathirReaderScreen`.
class IbnKathirAudioDock extends StatelessWidget {
  final IbnKathirAudioController audio;
  final TafsirBookSyncService sync;
  final IbnKathirAudioPalette palette;
  final bool isThai;
  final VoidCallback onLocateActive;
  final VoidCallback? onPrevPassage;
  final VoidCallback? onNextPassage;
  final VoidCallback? onMinimize;

  const IbnKathirAudioDock({
    super.key,
    required this.audio,
    required this.sync,
    required this.palette,
    required this.isThai,
    required this.onLocateActive,
    this.onPrevPassage,
    this.onNextPassage,
    this.onMinimize,
  });

  String _phaseLabel() {
    return switch (audio.phase) {
      TafsirAudioPhase.ayahAr => isThai ? 'กอรี' : 'Qari',
      TafsirAudioPhase.ayahUmar => isThai ? 'อุมัร' : 'Umar',
      _ => isThai ? 'อิบนุกะษีร' : 'Ibn Kathir',
    };
  }

  String _subtitle(TafsirActiveTrack track) {
    final nums = track.ayahNumbers;
    final ayahNum = (audio.ayahIndex >= 0 && audio.ayahIndex < nums.length)
        ? nums[audio.ayahIndex]
        : track.startAyah;
    return switch (audio.phase) {
      TafsirAudioPhase.ayahAr => isThai
          ? 'กำลังอ่านอายะฮฺ ${track.surahId}:$ayahNum (อาหรับ · ${audio.ayahIndex + 1}/${nums.length})'
          : 'Reciting ${track.surahId}:$ayahNum (${audio.ayahIndex + 1}/${nums.length})',
      TafsirAudioPhase.ayahUmar => isThai
          ? 'คำแปลไทย (คุณอุมัร) · อายะฮฺ ${track.surahId}:$ayahNum'
          : 'Thai (Umar) · ${track.surahId}:$ayahNum',
      _ => audio.errorMessage != null
          ? (isThai
              ? 'ไม่มีการเชื่อมต่ออินเทอร์เน็ต — แตะเล่นเพื่อลองใหม่'
              : 'No internet — tap play to retry')
          : audio.isBuffering
              ? (isThai ? 'กำลังโหลดเสียง...' : 'Buffering...')
              : (audio.activeCaption.isNotEmpty
                  ? audio.activeCaption
                  : (isThai
                      ? 'เสียงบรรยายตัฟซีร อิบนุ กะษีร'
                      : 'Tafsir Ibn Kathir Audiobook')),
    };
  }

  void _openSettingsSheet(BuildContext context) {
    final track = audio.track;
    if (track == null) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.background,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[audio, sync]),
          builder: (_, _) {
            const sleepOptions = <(int?, String, String)>[
              (null, 'ปิด', 'Off'),
              (15, '15 นาที', '15m'),
              (30, '30 นาที', '30m'),
              (45, '45 นาที', '45m'),
              (60, '60 นาที', '60m'),
              (-1, 'จบช่วงนี้', 'End of passage'),
            ];

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: palette.border,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isThai
                                ? 'ตั้งค่าเสียงตัฟซีร'
                                : 'Tafsir Audio Settings',
                            style: GoogleFonts.sarabun(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: palette.inkStrong,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            unawaited(
                              sync.addAudioBookmark(
                                surahId: track.surahId,
                                passageKey: track.passageKey,
                                verseRange: track.verseRange,
                                blockId: audio.activeBlockId,
                                audioSec: audio.currentTime,
                                excerpt: audio.activeCaption.isNotEmpty
                                    ? audio.activeCaption
                                    : (isThai
                                        ? 'จุดเสียงอ่านที่ ${formatTafsirAudioTime(audio.currentTime)}'
                                        : 'Audio mark at ${formatTafsirAudioTime(audio.currentTime)}'),
                              ),
                            );
                            Navigator.of(sheetCtx).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isThai
                                      ? 'บันทึกจุดเสียงอ่านแล้ว'
                                      : 'Audio bookmark saved',
                                  style: GoogleFonts.sarabun(),
                                ),
                              ),
                            );
                          },
                          icon: Icon(
                            Icons.bookmark_add_outlined,
                            size: 15,
                            color: palette.gold,
                          ),
                          label: Text(
                            formatTafsirAudioTime(audio.currentTime),
                            style: GoogleFonts.sarabun(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: palette.gold,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: palette.goldSoft,
                            side: BorderSide(color: palette.goldBorder),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isThai ? 'โหมดการฟัง' : 'Listening Mode',
                      style: GoogleFonts.sarabun(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _ChoicePill(
                            label: isThai ? 'อายะฮฺนำ + ตัฟซีร' : 'Ayah + Tafsir',
                            active: audio.playMode == 'interleaved_ayah',
                            palette: palette,
                            onTap: () => audio.setPlayMode('interleaved_ayah'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ChoicePill(
                            label: isThai ? 'ฟังตัฟซีรต่อเนื่อง' : 'Tafsir Only',
                            active: audio.playMode == 'tafsir_only',
                            palette: palette,
                            onTap: () => audio.setPlayMode('tafsir_only'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isThai ? 'กอรีอ่านอายะฮฺนำ' : 'Quran Reciter',
                      style: GoogleFonts.sarabun(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: kTafsirAudioQaris
                              .any((q) => q.id == audio.qariId)
                          ? audio.qariId
                          : kTafsirAudioQaris.first.id,
                      dropdownColor: palette.surface,
                      style: GoogleFonts.sarabun(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.inkStrong,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: palette.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: palette.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: palette.border),
                        ),
                      ),
                      items: kTafsirAudioQaris
                          .map(
                            (q) => DropdownMenuItem<String>(
                              value: q.id,
                              child: Text(isThai ? q.labelTh : q.labelEn),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: (v) {
                        if (v != null) audio.setQari(v);
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isThai
                          ? 'เสียงแปลไทย (${umarThaiReciterNameTh.split(' ').first})'
                          : 'Thai Verse Voice (${umarThaiReciterNameEn.split(' ').first})',
                      style: GoogleFonts.sarabun(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _ChoicePill(
                            label: isThai ? 'เปิด (คุณอุมัร)' : 'On (Umar)',
                            active: audio.includeUmarThai &&
                                audio.playMode == 'interleaved_ayah',
                            palette: palette,
                            onTap: audio.playMode == 'interleaved_ayah'
                                ? () => unawaited(audio.setIncludeUmarThai(true))
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ChoicePill(
                            label: isThai ? 'อาหรับเท่านั้น' : 'Arabic Only',
                            active: !audio.includeUmarThai &&
                                audio.playMode == 'interleaved_ayah',
                            palette: palette,
                            onTap: audio.playMode == 'interleaved_ayah'
                                ? () =>
                                    unawaited(audio.setIncludeUmarThai(false))
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isThai ? 'ความเร็วเสียง' : 'Playback Speed',
                      style: GoogleFonts.sarabun(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: kTafsirAudioSpeeds
                          .map(
                            (sp) => _SmallChip(
                              label: '$sp×',
                              active: (audio.speed - sp).abs() < 0.01,
                              palette: palette,
                              onTap: () => unawaited(audio.setSpeed(sp)),
                            ),
                          )
                          .toList(growable: false),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      audio.sleepRemainingSec != null
                          ? (isThai
                              ? 'ตั้งเวลาหยุด (${formatTafsirAudioTime(audio.sleepRemainingSec!.toDouble())})'
                              : 'Sleep Timer (${formatTafsirAudioTime(audio.sleepRemainingSec!.toDouble())})')
                          : (isThai ? 'ตั้งเวลาหยุดอัตโนมัติ' : 'Sleep Timer'),
                      style: GoogleFonts.sarabun(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: sleepOptions
                          .map(
                            (opt) => _SmallChip(
                              label: isThai ? opt.$2 : opt.$3,
                              active: audio.sleepMinutes == opt.$1,
                              palette: palette,
                              onTap: () => audio.setSleepTimer(opt.$1),
                            ),
                          )
                          .toList(growable: false),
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

  @override
  Widget build(BuildContext context) {
    final track = audio.track;
    if (track == null || audio.phase == TafsirAudioPhase.idle) {
      return const SizedBox.shrink();
    }

    final size = MediaQuery.sizeOf(context);
    final isCompactLandscape = size.width > size.height && size.height <= 500;
    final isNarrowPortrait = size.width < 560;
    final surahName = isThai
        ? (offlineSurahNamesTh[track.surahId.toString()] ??
            'ซูเราะฮฺ ${track.surahId}')
        : (offlineSurahNamesEn[track.surahId.toString()] ??
            'Surah ${track.surahId}');
    final dur = audio.duration > 0 ? audio.duration : 1.0;

    final badgeColor = audio.phase == TafsirAudioPhase.ayahUmar
        ? palette.gold
        : palette.primary;
    final badgeBg = audio.phase == TafsirAudioPhase.ayahUmar
        ? palette.goldSoft
        : palette.primarySoft;

    final trackInfo = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: audio.phase == TafsirAudioPhase.ayahUmar
                        ? palette.goldBorder
                        : palette.border,
                  ),
                ),
                child: Text(
                  _phaseLabel(),
                  style: GoogleFonts.sarabun(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$surahName · ${track.verseRange}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.sarabun(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.inkStrong,
                  ),
                ),
              ),
            ],
          ),
          if (!isCompactLandscape)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                _subtitle(track),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.sarabun(
                  fontSize: 11.5,
                  color: palette.muted,
                ),
              ),
            ),
        ],
      ),
    );

    final utilityRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _MiniBtn(
          label: '${audio.speed}×',
          palette: palette,
          onTap: () {
            final idx = kTafsirAudioSpeeds
                .indexWhere((s) => (s - audio.speed).abs() < 0.01);
            final next = kTafsirAudioSpeeds[(idx + 1) % kTafsirAudioSpeeds.length];
            unawaited(audio.setSpeed(next));
          },
        ),
        const SizedBox(width: 4),
        InkWell(
          onTap: onLocateActive,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.volume_up_rounded, size: 13, color: palette.primary),
                const SizedBox(width: 3),
                Text(
                  isThai ? (isNarrowPortrait ? 'จุดฟัง' : 'ไปจุดที่ฟัง') : 'Locate',
                  style: GoogleFonts.sarabun(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: palette.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        InkWell(
          onTap: () => audio.setFollowEnabled(!audio.followEnabled),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(5.5),
            decoration: BoxDecoration(
              color: audio.followEnabled ? palette.primarySoft : palette.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: audio.followEnabled ? palette.primary : palette.border,
              ),
            ),
            child: Icon(
              Icons.visibility_outlined,
              size: 15,
              color: audio.followEnabled ? palette.primary : palette.muted,
            ),
          ),
        ),
        const SizedBox(width: 4),
        InkWell(
          onTap: () => _openSettingsSheet(context),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.all(5.5),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.border),
            ),
            child: Icon(
              Icons.tune_rounded,
              size: 15,
              color: palette.ink,
            ),
          ),
        ),
        if (onMinimize != null) ...[
          const SizedBox(width: 4),
          Tooltip(
            message: isThai ? 'ซ่อนตัวเล่น' : 'Hide player',
            child: InkWell(
              onTap: onMinimize,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.all(5.5),
                decoration: BoxDecoration(
                  color: palette.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.border),
                ),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: palette.muted,
                ),
              ),
            ),
          ),
        ],
      ],
    );

    final transportRow = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          onPressed: onPrevPassage,
          icon: Icon(
            Icons.skip_previous_rounded,
            size: 20,
            color: onPrevPassage != null
                ? palette.inkStrong
                : palette.muted.withValues(alpha: 0.35),
          ),
          visualDensity: VisualDensity.compact,
          tooltip: isThai ? 'ช่วงก่อนหน้า' : 'Previous',
        ),
        if (audio.phase == TafsirAudioPhase.ayahAr ||
            audio.phase == TafsirAudioPhase.ayahUmar)
          TextButton(
            onPressed: () => unawaited(audio.skipToTafsir()),
            style: TextButton.styleFrom(
              foregroundColor: palette.primary,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              isThai ? 'ข้ามไปตัฟซีร →' : 'Skip →',
              style: GoogleFonts.sarabun(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          )
        else
          TextButton(
            onPressed: () => unawaited(audio.seekBy(-15)),
            style: TextButton.styleFrom(
              foregroundColor: palette.inkStrong,
              minimumSize: const Size(42, 34),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              '−15s',
              style: GoogleFonts.sarabun(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        const SizedBox(width: 2),
        Material(
          color: palette.primary,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => unawaited(audio.togglePlayPause()),
            child: SizedBox(
              width: isCompactLandscape ? 36 : 42,
              height: isCompactLandscape ? 36 : 42,
              child: Icon(
                audio.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
                size: isCompactLandscape ? 20 : 24,
              ),
            ),
          ),
        ),
        const SizedBox(width: 2),
        TextButton(
          onPressed: audio.phase == TafsirAudioPhase.tafsir
              ? () => unawaited(audio.seekBy(15))
              : null,
          style: TextButton.styleFrom(
            foregroundColor: palette.inkStrong,
            minimumSize: const Size(42, 34),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            visualDensity: VisualDensity.compact,
          ),
          child: Text(
            '+15s',
            style: GoogleFonts.sarabun(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        IconButton(
          onPressed: onNextPassage,
          icon: Icon(
            Icons.skip_next_rounded,
            size: 20,
            color: onNextPassage != null
                ? palette.inkStrong
                : palette.muted.withValues(alpha: 0.35),
          ),
          visualDensity: VisualDensity.compact,
          tooltip: isThai ? 'ช่วงถัดไป' : 'Next',
        ),
      ],
    );

    return Material(
      color: palette.surface,
      elevation: 8,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: palette.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              isCompactLandscape ? 4 : 6,
              12,
              isCompactLandscape ? 4 : 6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Scrub bar (isolated ValueListenableBuilder so 5Hz audio ticks never rebuild parent screens)
                ValueListenableBuilder<double>(
                  valueListenable: audio.positionNotifier,
                  builder: (context, posSec, _) {
                    final liveCur = posSec.clamp(0.0, dur);
                    return Row(
                      children: [
                        SizedBox(
                          width: 42,
                          child: Text(
                            audio.phase == TafsirAudioPhase.tafsir
                                ? formatTafsirAudioTime(liveCur)
                                : '${track.surahId}:${track.startAyah}',
                            textAlign: TextAlign.right,
                            style: GoogleFonts.sarabun(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: palette.muted,
                            ),
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderThemeData(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5.5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12,
                              ),
                              activeTrackColor: palette.primary,
                              inactiveTrackColor: palette.border,
                              thumbColor: palette.primary,
                            ),
                            child: Slider(
                              value: audio.phase == TafsirAudioPhase.tafsir
                                  ? liveCur
                                  : 0,
                              min: 0,
                              max: dur,
                              onChanged: audio.phase == TafsirAudioPhase.tafsir
                                  ? (v) => unawaited(audio.seekTo(v))
                                  : null,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 42,
                          child: Text(
                            formatTafsirAudioTime(audio.duration),
                            style: GoogleFonts.sarabun(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: palette.muted,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (isNarrowPortrait) ...[
                  Row(children: [trackInfo, const SizedBox(width: 8), utilityRow]),
                  const SizedBox(height: 2),
                  transportRow,
                ] else
                  Row(
                    children: [
                      trackInfo,
                      const SizedBox(width: 8),
                      transportRow,
                      const SizedBox(width: 8),
                      utilityRow,
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniBtn extends StatelessWidget {
  final String label;
  final IbnKathirAudioPalette palette;
  final VoidCallback onTap;

  const _MiniBtn({
    required this.label,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: palette.border),
        ),
        child: Text(
          label,
          style: GoogleFonts.sarabun(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: palette.inkStrong,
          ),
        ),
      ),
    );
  }
}

class _ChoicePill extends StatelessWidget {
  final String label;
  final bool active;
  final IbnKathirAudioPalette palette;
  final VoidCallback? onTap;

  const _ChoicePill({
    required this.label,
    required this.active,
    required this.palette,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: active ? palette.primary : palette.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? palette.primary : palette.border,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.sarabun(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: active
                ? Colors.white
                : (onTap == null
                    ? palette.muted.withValues(alpha: 0.45)
                    : palette.inkStrong),
          ),
        ),
      ),
    );
  }
}

class _SmallChip extends StatelessWidget {
  final String label;
  final bool active;
  final IbnKathirAudioPalette palette;
  final VoidCallback onTap;

  const _SmallChip({
    required this.label,
    required this.active,
    required this.palette,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? palette.primary : palette.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? palette.primary : palette.border,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.sarabun(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : palette.inkStrong,
          ),
        ),
      ),
    );
  }
}
