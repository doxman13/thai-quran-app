// lib/widgets/audio_playback_settings_sheet.dart
//
// Bottom sheet for configuring Quran audio playback mode, repeat range, loop
// count and speed. Mirrors `thai-quran-web/src/components/AudioPlaybackModal.tsx`
// and follows the app's editorial manuscript design system.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:qcf_quran/qcf_quran.dart' as qcf;

import '../data/offline_surah_names.dart';
import '../models/playback_settings.dart';
import '../providers/mushaf_audio_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';

class AudioPlaybackSettingsSheet extends StatefulWidget {
  const AudioPlaybackSettingsSheet({super.key});

  static Future<void> show(BuildContext context) {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final colors = settings.getAppColors();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radius)),
      ),
      builder: (_) => const AudioPlaybackSettingsSheet(),
    );
  }

  @override
  State<AudioPlaybackSettingsSheet> createState() =>
      _AudioPlaybackSettingsSheetState();
}

class _AudioPlaybackSettingsSheetState extends State<AudioPlaybackSettingsSheet> {
  late PlaybackMode _mode;
  late double _speed;
  late int _repeatCount;
  late PlaybackRange _range;
  late bool _autoAdvance;

  MushafAudioProvider get _audio => context.read<MushafAudioProvider>();
  SettingsProvider get _settings => context.read<SettingsProvider>();
  bool get _isThai => _settings.isThai;

  @override
  void initState() {
    super.initState();
    final audio = context.read<MushafAudioProvider>();
    _mode = audio.playbackMode;
    _speed = audio.playbackSpeed;
    _repeatCount = audio.repeatCount;
    _autoAdvance = audio.autoAdvanceLoop;
    final surah = audio.currentSurahNumber ?? 1;
    _range = audio.playbackRange ??
        PlaybackRange(
          surahId: surah,
          startVerse: 1,
          endVerse: qcf.getVerseCount(surah),
        );
  }

  int get _rangeVerseCount => qcf.getVerseCount(_range.surahId);

  void _setMode(PlaybackMode mode) {
    setState(() => _mode = mode);
    _audio.setPlaybackMode(mode);
  }

  void _setSpeed(double speed) {
    setState(() => _speed = speed);
    _audio.setPlaybackSpeed(speed);
  }

  void _setRepeatCount(int count) {
    setState(() => _repeatCount = count);
    _audio.setRepeatCount(count);
  }

  void _setAutoAdvance(bool enabled) {
    setState(() => _autoAdvance = enabled);
    _audio.setAutoAdvanceLoop(enabled);
  }

  void _setRange(PlaybackRange range) {
    setState(() => _range = range);
    _audio.setPlaybackRange(range);
  }

  void _handleSurahChange(int surahId) {
    _setRange(
      PlaybackRange(surahId: surahId, startVerse: 1, endVerse: qcf.getVerseCount(surahId)),
    );
  }

  void _handleStartVerseChange(int value) {
    final clamped = value.clamp(1, _rangeVerseCount);
    final nextEnd = _range.endVerse < clamped ? clamped : _range.endVerse;
    _setRange(PlaybackRange(surahId: _range.surahId, startVerse: clamped, endVerse: nextEnd));
  }

  void _handleEndVerseChange(int value) {
    final clamped = value.clamp(1, _rangeVerseCount);
    final nextStart = _range.startVerse > clamped ? clamped : _range.startVerse;
    _setRange(PlaybackRange(surahId: _range.surahId, startVerse: nextStart, endVerse: clamped));
  }

  void _handleReset() {
    setState(() {
      _mode = kDefaultPlaybackMode;
      _speed = kDefaultPlaybackSpeed;
      _repeatCount = kInfiniteRepeatCount;
      _autoAdvance = false;
      _range = PlaybackRange(
        surahId: _range.surahId,
        startVerse: 1,
        endVerse: _rangeVerseCount,
      );
    });
    _audio.resetPlaybackSettings();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _settings.getAppColors();
    final isThai = _isThai;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(context, colors, isThai),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildModeSection(colors, isThai),
                    if (_mode == PlaybackMode.repeatRange) ...[
                      const SizedBox(height: 16),
                      _buildRangeSection(colors, isThai),
                    ],
                    if (isLoopPlaybackMode(_mode)) ...[
                      const SizedBox(height: 16),
                      _buildLoopCountSection(colors, isThai),
                    ],
                    if (isLoopPlaybackMode(_mode)) ...[
                      const SizedBox(height: 16),
                      _buildAutoAdvanceSection(colors, isThai),
                    ],
                    const SizedBox(height: 16),
                    _buildSpeedSection(colors, isThai),
                    const SizedBox(height: 8),
                    _buildFooter(colors, isThai),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, AppThemeColors colors, bool isThai) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colors.borderSoft, width: 1),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: colors.primaryLight,
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            ),
            child: Icon(Icons.graphic_eq_rounded, size: 16, color: colors.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isThai ? 'ตัวเลือกเสียงอ่าน' : 'Audio Playback Options',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.textStrong,
                  ),
                ),
                Text(
                  isThai ? 'โหมดเล่น • ช่วงอายะฮฺ • ความเร็ว' : 'Mode • Verse range • Speed',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, color: colors.textMuted),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, AppThemeColors colors) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: GoogleFonts.notoSansThai(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: colors.mushafGold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildModeSection(AppThemeColors colors, bool isThai) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(isThai ? 'โหมดเล่น' : 'Playback Mode', colors),
        ...PlaybackMode.values.map((mode) {
          final isActive = _mode == mode;
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _buildModeTile(colors, isThai, mode, isActive),
          );
        }),
      ],
    );
  }

  Widget _buildModeTile(
    AppThemeColors colors,
    bool isThai,
    PlaybackMode mode,
    bool isActive,
  ) {
    return Material(
      color: isActive ? colors.primaryLight : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: BorderSide(
          color: isActive ? colors.primary : colors.borderSoft,
          width: 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        onTap: () => _setMode(mode),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: isActive ? colors.primary : colors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Icon(
                  playbackModeIcon(mode),
                  size: 15,
                  color: isActive ? colors.surface : colors.textMuted,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playbackModeLabel(mode, isThai: isThai),
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: isActive ? colors.primary : colors.textStrong,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      playbackModeDescription(mode, isThai),
                      style: GoogleFonts.notoSansThai(
                        fontSize: 11,
                        fontWeight: FontWeight.w400,
                        color: colors.textMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRangeSection(AppThemeColors colors, bool isThai) {
    final verseCount = _rangeVerseCount;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _sectionHeader(
                  isThai ? 'ช่วงอายะฮฺที่เล่นซ้ำ' : 'Repeat Range',
                  colors,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.primaryLight,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  border: Border.all(color: colors.primaryLightBorder, width: 1),
                ),
                child: Text(
                  '${isThai ? 'อายะฮฺ' : 'Ayah'} ${_range.startVerse}–${_range.endVerse}',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
          Text(
            isThai ? 'อ้างอิงเลขอายะฮฺภายในซูเราะฮฺ' : 'Based on verse numbers within the surah',
            style: GoogleFonts.notoSansThai(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: colors.textMuted,
            ),
          ),
          const SizedBox(height: 12),
          _buildSurahDropdown(colors, isThai),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildVerseDropdown(
                  colors,
                  isThai,
                  label: isThai ? 'จากอายะฮฺที่' : 'From ayah',
                  value: _range.startVerse,
                  max: verseCount,
                  onChanged: _handleStartVerseChange,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildVerseDropdown(
                  colors,
                  isThai,
                  label: isThai ? 'ถึงอายะฮฺที่' : 'To ayah',
                  value: _range.endVerse,
                  max: verseCount,
                  onChanged: _handleEndVerseChange,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSurahDropdown(AppThemeColors colors, bool isThai) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isThai ? 'ซูเราะฮฺ' : 'Surah',
          style: GoogleFonts.notoSansThai(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colors.textStrong,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: colors.borderSoft, width: 1),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: _range.surahId,
              isExpanded: true,
              isDense: true,
              items: [
                for (int s = 1; s <= 114; s++)
                  DropdownMenuItem<int>(
                    value: s,
                    child: Text(
                      '$s. ${surahDisplayName('$s', isThai: isThai)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textStrong,
                      ),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value != null) _handleSurahChange(value);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVerseDropdown(
    AppThemeColors colors,
    bool isThai, {
    required String label,
    required int value,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.notoSansThai(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colors.textStrong,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: colors.borderSoft, width: 1),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: value.clamp(1, max),
              isExpanded: true,
              isDense: true,
              items: [
                for (int v = 1; v <= max; v++)
                  DropdownMenuItem<int>(
                    value: v,
                    child: Text(
                      '$v',
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.textStrong,
                      ),
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLoopCountSection(AppThemeColors colors, bool isThai) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _sectionHeader(isThai ? 'จำนวนรอบการวน' : 'Loop Count', colors),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.primaryLight,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              child: Text(
                _repeatCount == 0 ? '∞' : '$_repeatCount×',
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildChipRow<int>(
          colors,
          kRepeatCountOptions,
          _repeatCount,
          (v) => _setRepeatCount(v),
          label: (v) => v == 0 ? '∞' : '$v×',
        ),
        const SizedBox(height: 6),
        Text(
          _repeatCount == 0
              ? (isThai ? 'วนซ้ำไม่จำกัดจนกว่าจะหยุด' : 'Loop indefinitely until paused')
              : (_mode == PlaybackMode.repeatAyah
                  ? (isThai
                      ? 'เล่นอายะฮฺซ้ำทั้งหมด $_repeatCount ครั้งแล้วหยุด'
                      : 'Play the ayah $_repeatCount times, then stop')
                  : (isThai
                      ? 'เล่นซ้ำทั้งหมด $_repeatCount รอบแล้วหยุด'
                      : 'Repeat for $_repeatCount full rounds, then stop')),
          style: GoogleFonts.notoSansThai(
            fontSize: 10,
            fontWeight: FontWeight.w400,
            color: colors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildAutoAdvanceSection(AppThemeColors colors, bool isThai) {
    final canChain = _repeatCount > 0;
    final String description;
    if (_mode == PlaybackMode.repeatAyah) {
      description = isThai
          ? 'เมื่อวนอายะฮฺครบแล้ว ให้วนอายะฮฺถัดไปต่อโดยอัตโนมัติจนจบซูเราะฮฺ'
          : 'After each loop finishes, loop the next ayah automatically until the end of the surah';
    } else if (_mode == PlaybackMode.repeatSurah) {
      description = isThai
          ? 'เมื่อวนซูเราะฮฺครบแล้ว ให้วนซูเราะฮฺถัดไปต่อโดยอัตโนมัติจนจบอัลกุรอาน'
          : 'After each surah loop finishes, loop the next surah automatically until the end of the Quran';
    } else {
      description = isThai
          ? 'เมื่อวนช่วงอายะฮฺครบแล้ว ให้วนช่วงถัดไปต่อโดยอัตโนมัติจนจบซูเราะฮฺ'
          : 'After each range loop finishes, loop the next block automatically until the end of the surah';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(color: colors.borderSoft, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.fast_forward_rounded,
            size: 18,
            color: canChain ? colors.primary : colors.textMuted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  isThai ? 'วนต่อไปยังหน่วยถัดไป' : 'Continue to the next loop',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textStrong,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  description,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w400,
                    color: colors.textMuted,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: _autoAdvance && canChain,
            onChanged: canChain
                ? (value) => _setAutoAdvance(value)
                : null,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            activeTrackColor: colors.primary,
            activeThumbColor: colors.surface,
            inactiveTrackColor: colors.borderSoft,
            inactiveThumbColor: colors.textMuted,
          ),
        ],
      ),
    );
  }

  Widget _buildSpeedSection(AppThemeColors colors, bool isThai) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _sectionHeader(isThai ? 'ความเร็วเสียงอ่าน' : 'Playback Speed', colors),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.primaryLight,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              child: Text(
                '${_speed}x',
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildChipRow<double>(
          colors,
          kPlaybackSpeeds,
          _speed,
          (v) => _setSpeed(v),
          label: (v) => '${v}x',
        ),
      ],
    );
  }

  Widget _buildChipRow<T>(
    AppThemeColors colors,
    List<T> options,
    T selected,
    ValueChanged<T> onChanged, {
    required String Function(T) label,
    int crossCount = 6,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = options.length <= 5 ? options.length : crossCount;
        final width = (constraints.maxWidth - (count - 1) * 6) / count;
        return Wrap(
          spacing: 6,
          runSpacing: 6,
          children: options.map((option) {
            final isActive = option == selected;
            return SizedBox(
              width: width,
              child: Material(
                color: isActive ? colors.primary : colors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  onTap: () => onChanged(option),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Center(
                      child: Text(
                        label(option),
                        style: GoogleFonts.notoSansThai(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isActive ? colors.surface : colors.textStrong,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildFooter(AppThemeColors colors, bool isThai) {
    final isDefault = _mode == kDefaultPlaybackMode &&
        _speed == kDefaultPlaybackSpeed &&
        _repeatCount == kInfiniteRepeatCount;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: isDefault ? null : _handleReset,
            icon: const Icon(Icons.restart_alt_rounded, size: 16),
            label: Text(isThai ? 'คืนค่าเริ่มต้น' : 'Reset to default'),
            style: OutlinedButton.styleFrom(
              foregroundColor: colors.textStrong,
              side: BorderSide(color: colors.borderSoft),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.surface,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius),
              ),
            ),
            child: Text(
              isThai ? 'เสร็จสิ้น' : 'Done',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }
}
