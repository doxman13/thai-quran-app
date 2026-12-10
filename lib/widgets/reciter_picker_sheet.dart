import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:provider/provider.dart';

import '../providers/mushaf_audio_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';

class ReciterPickerSheet extends StatefulWidget {
  final AudioPlayer Function()? previewPlayerFactory;

  const ReciterPickerSheet({
    super.key,
    this.previewPlayerFactory,
  });

  static Future<void> show(
    BuildContext context, {
    AudioPlayer Function()? previewPlayerFactory,
  }) {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    final colors = settings.getAppColors();

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.radius),
        ),
      ),
      builder: (_) => ReciterPickerSheet(
        previewPlayerFactory: previewPlayerFactory,
      ),
    );
  }

  @override
  State<ReciterPickerSheet> createState() => _ReciterPickerSheetState();
}

class _ReciterPickerSheetState extends State<ReciterPickerSheet> {
  AudioPlayer? _previewPlayer;
  int? _previewingReciterId;
  int? _loadingPreviewReciterId;
  ReciterCategory? _selectedCategory;
  bool _pausedMainAudioForPreview = false;
  int _previewRequestToken = 0;
  StreamSubscription<PlayerState>? _previewStateSub;

  @override
  void dispose() {
    _previewRequestToken++;
    _previewStateSub?.cancel();
    final player = _previewPlayer;
    _previewPlayer = null;
    if (player != null) {
      unawaited(_disposePlayerSafely(player));
    }
    super.dispose();
  }

  Future<void> _disposePlayerSafely(AudioPlayer player) async {
    try {
      await player.stop();
    } catch (_) {}
    try {
      await player.dispose();
    } catch (_) {}
  }

  AudioPlayer _ensurePreviewPlayer() {
    final existing = _previewPlayer;
    if (existing != null) return existing;

    final player = widget.previewPlayerFactory?.call() ?? AudioPlayer();
    _previewPlayer = player;
    _previewStateSub = player.playerStateStream.listen((state) {
      if (!mounted) return;
      if (state.processingState == ProcessingState.completed) {
        setState(() {
          _previewingReciterId = null;
          _loadingPreviewReciterId = null;
        });
      }
    });
    return player;
  }

  Future<void> _stopPreview({bool incrementToken = true}) async {
    if (incrementToken) {
      _previewRequestToken++;
    }
    if (mounted &&
        (_previewingReciterId != null || _loadingPreviewReciterId != null)) {
      setState(() {
        _previewingReciterId = null;
        _loadingPreviewReciterId = null;
      });
    }
    final player = _previewPlayer;
    if (player != null) {
      try {
        await player.stop();
      } catch (_) {}
    }
  }

  Future<void> _togglePreview(ReciterOption reciter) async {
    if (_previewingReciterId == reciter.id ||
        _loadingPreviewReciterId == reciter.id) {
      await _stopPreview();
      return;
    }

    final token = ++_previewRequestToken;
    await _stopPreview(incrementToken: false);
    if (!mounted || token != _previewRequestToken) return;

    setState(() {
      _loadingPreviewReciterId = reciter.id;
      _previewingReciterId = null;
    });

    MushafAudioProvider? mushafAudio;
    try {
      mushafAudio = Provider.of<MushafAudioProvider>(context, listen: false);
    } catch (_) {
      mushafAudio = null;
    }

    try {
      if (mushafAudio != null && mushafAudio.isPlaying) {
        final didPause = await mushafAudio.pauseForPreview();
        if (didPause) {
          _pausedMainAudioForPreview = true;
        }
      }
      if (!mounted || token != _previewRequestToken) return;

      final player = _ensurePreviewPlayer();
      await player.setAudioSource(
        AudioSource.uri(
          Uri.parse(reciter.previewAudioUrl),
          tag: MediaItem(
            id: 'reciter_preview_${reciter.id}',
            album: 'Quran Reciter Preview',
            title: 'Al-Fatihah 1:2',
            artist: reciter.name,
          ),
        ),
      );
      if (!mounted || token != _previewRequestToken) return;

      setState(() {
        _loadingPreviewReciterId = null;
        _previewingReciterId = reciter.id;
      });
      await player.play();
    } catch (e) {
      debugPrint('[ReciterPickerSheet] preview audio error: $e');
      if (!mounted || token != _previewRequestToken) return;
      setState(() {
        _loadingPreviewReciterId = null;
        _previewingReciterId = null;
      });
      final settings = Provider.of<SettingsProvider>(context, listen: false);
      final isThai = settings.isThai;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isThai
                  ? 'ไม่สามารถโหลดเสียงตัวอย่างได้ในขณะนี้'
                  : 'Unable to load preview audio right now',
            ),
          ),
        );
    }
  }

  void _selectReciter(ReciterOption reciter) {
    final settings = Provider.of<SettingsProvider>(context, listen: false);
    MushafAudioProvider? mushafAudio;
    try {
      mushafAudio = Provider.of<MushafAudioProvider>(context, listen: false);
    } catch (_) {
      mushafAudio = null;
    }

    unawaited(_stopPreview());
    mushafAudio?.setReciterId(
      reciter.id,
      forceReload: _pausedMainAudioForPreview,
    );
    settings.setReciterId(reciter.id);
    Navigator.pop(context);
  }

  Widget _buildPreviewButton({
    required ReciterOption reciter,
    required AppThemeColors colors,
    required bool isThai,
    required bool isLoading,
    required bool isPlaying,
  }) {
    final label = isPlaying
        ? (isThai ? 'หยุด' : 'Stop')
        : (isThai ? 'ลองฟัง' : 'Preview');

    return Tooltip(
      message: isPlaying
          ? (isThai ? 'หยุดฟังตัวอย่าง' : 'Stop preview')
          : (isThai
              ? 'ลองฟัง ${reciter.nameTh} (อายะฮฺ 1:2)'
              : 'Preview ${reciter.name} (1:2)'),
      child: Material(
        color: isPlaying ? colors.primary : colors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: InkWell(
          key: ValueKey('reciter_preview_${reciter.id}'),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          onTap: () => _togglePreview(reciter),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              border: Border.all(
                color: isPlaying ? colors.primary : colors.borderSoft,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isLoading)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.primary,
                    ),
                  )
                else
                  Icon(
                    isPlaying
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded,
                    size: 16,
                    color: isPlaying ? colors.textInverse : colors.primary,
                  ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isPlaying ? colors.textInverse : colors.textStrong,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required Key chipKey,
    required String label,
    required bool isActive,
    required AppThemeColors colors,
    required VoidCallback onTap,
  }) {
    return Material(
      color: isActive ? colors.primary : colors.surfaceMuted,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        key: chipKey,
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: isActive ? colors.primary : colors.borderSoft,
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: GoogleFonts.notoSansThai(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isActive ? colors.textInverse : colors.foreground,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final colors = settings.getAppColors();
    final isThai = settings.isThai;
    final murattalCount = kSupportedReciters
        .where((r) => r.category == ReciterCategory.murattal)
        .length;
    final learningCount = kSupportedReciters
        .where((r) => r.category == ReciterCategory.learning)
        .length;
    final filteredReciters = _selectedCategory == null
        ? kSupportedReciters
        : kSupportedReciters
            .where((r) => r.category == _selectedCategory)
            .toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: colors.borderSoft,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          isThai ? 'เสียงผู้อ่านอัลกุรอาน' : 'Quran Reciter',
                          style: GoogleFonts.notoSansThai(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: colors.textMuted,
                        ),
                        onPressed: () => Navigator.pop(context),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isThai
                        ? 'กดปุ่มลองฟัง (อัลฟาติหะฮฺ 1:2) เพื่อฟังเสียงก่อนเลือก'
                        : 'Tap Preview (Al-Fatihah 1:2) to sample before selecting',
                    style: GoogleFonts.notoSansThai(
                      fontSize: 12,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildFilterChip(
                        chipKey: const ValueKey('reciter_filter_all'),
                        label: isThai
                            ? 'ทั้งหมด (${kSupportedReciters.length})'
                            : 'All (${kSupportedReciters.length})',
                        isActive: _selectedCategory == null,
                        colors: colors,
                        onTap: () => setState(() => _selectedCategory = null),
                      ),
                      _buildFilterChip(
                        chipKey: const ValueKey('reciter_filter_murattal'),
                        label: isThai
                            ? 'มุร็อตตัล ($murattalCount)'
                            : 'Murattal ($murattalCount)',
                        isActive:
                            _selectedCategory == ReciterCategory.murattal,
                        colors: colors,
                        onTap: () => setState(
                          () => _selectedCategory = ReciterCategory.murattal,
                        ),
                      ),
                      _buildFilterChip(
                        chipKey: const ValueKey('reciter_filter_learning'),
                        label: isThai
                            ? 'ฝึกอ่าน · ท่องจำ ($learningCount)'
                            : 'Tajweed & Hifz ($learningCount)',
                        isActive:
                            _selectedCategory == ReciterCategory.learning,
                        colors: colors,
                        onTap: () => setState(
                          () => _selectedCategory = ReciterCategory.learning,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: filteredReciters.map((reciter) {
                    final isSelected = settings.reciterId == reciter.id;
                    final isLoadingPreview =
                        _loadingPreviewReciterId == reciter.id;
                    final isPlayingPreview = _previewingReciterId == reciter.id;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colors.primaryLight.withValues(alpha: 0.45)
                              : colors.surface,
                          borderRadius: BorderRadius.circular(AppTheme.radius),
                          border: Border.all(
                            color: isSelected
                                ? colors.primaryLightBorder
                                : colors.borderSoft,
                            width: 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(AppTheme.radius),
                                ),
                                onTap: () => _selectReciter(reciter),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    10,
                                    8,
                                    10,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? colors.primaryLight
                                              : colors.surfaceMuted,
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.graphic_eq_rounded,
                                          size: 20,
                                          color: isSelected
                                              ? colors.primary
                                              : colors.textMuted,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              reciter.displayName(
                                                settings.languageCode,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.notoSansThai(
                                                fontSize: 14,
                                                fontWeight: isSelected
                                                    ? FontWeight.w700
                                                    : FontWeight.w600,
                                                color: isSelected
                                                    ? colors.primary
                                                    : colors.textStrong,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    reciter.style,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style:
                                                        GoogleFonts.notoSansThai(
                                                          fontSize: 12,
                                                          color:
                                                              colors.textMuted,
                                                        ),
                                                  ),
                                                ),
                                                if (isSelected) ...[
                                                  const SizedBox(width: 6),
                                                  Icon(
                                                    Icons.check_circle_rounded,
                                                    size: 15,
                                                    color: colors.primary,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: _buildPreviewButton(
                                reciter: reciter,
                                colors: colors,
                                isThai: isThai,
                                isLoading: isLoadingPreview,
                                isPlaying: isPlayingPreview,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ReciterSelectorTile extends StatelessWidget {
  const ReciterSelectorTile({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final colors = settings.getAppColors();
    final isThai = settings.isThai;

    return Material(
      color: colors.surfaceMuted,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        onTap: () => ReciterPickerSheet.show(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radius),
            border: Border.all(color: colors.borderSoft, width: 1),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colors.primaryLight,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
                child: Icon(
                  Icons.graphic_eq_rounded,
                  size: 18,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isThai ? 'เสียงผู้อ่านกุรอาน' : 'Recitation Voice',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textStrong,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      settings.reciterDisplayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.notoSansThai(
                        fontSize: 12,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
