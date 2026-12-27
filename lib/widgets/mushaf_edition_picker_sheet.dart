import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../data/medina_mushaf_pages.dart';
import '../data/quran_foundation_repository.dart';
import '../providers/mushaf_reading_provider.dart';
import '../providers/settings_provider.dart';
import '../services/mushaf_offline_download_manager.dart';
import '../theme/app_theme.dart';
import 'tajweed_color_guide_sheet.dart';

class MushafEditionPickerContent extends StatefulWidget {
  final AppThemeColors colors;
  final int selectedMushafId;
  final bool v4TajweedEnabled;
  final ValueChanged<int> onMushafChanged;
  final ValueChanged<bool> onV4TajweedChanged;
  final QuranFoundationRepository? foundationRepository;

  const MushafEditionPickerContent({
    super.key,
    required this.colors,
    required this.selectedMushafId,
    required this.v4TajweedEnabled,
    required this.onMushafChanged,
    required this.onV4TajweedChanged,
    this.foundationRepository,
  });

  @override
  State<MushafEditionPickerContent> createState() =>
      _MushafEditionPickerContentState();
}

class _MushafEditionPickerContentState
    extends State<MushafEditionPickerContent> {
  late int _mushafId;
  late bool _v4TajweedEnabled;
  late bool _showMadinahTab;
  bool _didRequestCounts = false;

  @override
  void initState() {
    super.initState();
    _mushafId = widget.selectedMushafId;
    _v4TajweedEnabled = widget.v4TajweedEnabled;
    _showMadinahTab = _mushafId != 6;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didRequestCounts && widget.foundationRepository != null) {
      _didRequestCounts = true;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          MushafOfflineDownloadManager.instance.refreshCounts(
            widget.foundationRepository!,
            isDark: isDark,
          ),
        );
      });
    }
  }

  @override
  void didUpdateWidget(covariant MushafEditionPickerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedMushafId != widget.selectedMushafId) {
      _mushafId = widget.selectedMushafId;
      _showMadinahTab = _mushafId != 6;
    }
    if (oldWidget.v4TajweedEnabled != widget.v4TajweedEnabled) {
      _v4TajweedEnabled = widget.v4TajweedEnabled;
    }
  }

  bool _isBundled(int id) => id == 2 || id == 21;

  bool _isReady(int id, MushafOfflineDownloadManager dl) {
    if (_isBundled(id)) return true;
    return (dl.counts[id] ?? 0) >= getPagesCountForMushaf(id);
  }

  void _selectMushaf(int id) {
    if (_mushafId == id) return;
    setState(() {
      _mushafId = id;
      _showMadinahTab = id != 6;
    });
    widget.onMushafChanged(id);
  }

  Future<void> _deleteEdition(
    MushafOfflineDownloadManager dl,
    int mushafId,
  ) async {
    final repo = widget.foundationRepository;
    if (repo == null || dl.isDownloading) return;
    await dl.deleteOfflineMushaf(repo, mushafId);
    if (!mounted) return;
    if (_mushafId == mushafId) {
      _selectMushaf(2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final isThai = settings.isThai;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = widget.colors;
    final dl = MushafOfflineDownloadManager.instance;

    return ListenableBuilder(
      listenable: dl,
      builder: (context, _) {
        final isLoadingCounts =
            widget.foundationRepository != null && !dl.hasLoadedCounts;
        final is1405Active = _mushafId == 2 || _mushafId == 21;
        final is1439Active = _mushafId == 19;
        final isTajweedSupported = is1405Active || is1439Active;
        final isTajweedOn =
            (_mushafId == 21) || (is1439Active && _v4TajweedEnabled);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Level 1: Compact 2-column Script Family Toggle
            Row(
              children: [
                Expanded(
                  child: _buildFamilyTab(
                    colors: colors,
                    label: isThai ? 'มะดีนะฮฺ' : 'Madinah',
                    badge: isThai ? '604 หน้า' : '604p',
                    isSelected: _showMadinahTab,
                    onTap: () {
                      setState(() => _showMadinahTab = true);
                      if (_mushafId == 6) {
                        _selectMushaf(2);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildFamilyTab(
                    colors: colors,
                    label: isThai ? 'มะญีดี' : 'Majeedi',
                    badge: isThai ? '610 หน้า' : '610p',
                    isSelected: !_showMadinahTab,
                    onTap: () {
                      setState(() => _showMadinahTab = false);
                      if (_isReady(6, dl)) {
                        _selectMushaf(6);
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            if (_showMadinahTab) ...[
              // Level 2 (Madinah): Compact 3-pill edition selector
              Row(
                children: [
                  Expanded(
                    child: _buildMadinahPill(
                      colors: colors,
                      isDark: isDark,
                      isThai: isThai,
                      dl: dl,
                      isLoadingCounts: isLoadingCounts,
                      editionId: 2,
                      label: '1405H',
                      isSelected: is1405Active,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _buildMadinahPill(
                      colors: colors,
                      isDark: isDark,
                      isThai: isThai,
                      dl: dl,
                      isLoadingCounts: isLoadingCounts,
                      editionId: 1,
                      label: '1422H',
                      isSelected: _mushafId == 1,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _buildMadinahPill(
                      colors: colors,
                      isDark: isDark,
                      isThai: isThai,
                      dl: dl,
                      isLoadingCounts: isLoadingCounts,
                      editionId: 19,
                      label: '1439H+',
                      isSelected: is1439Active,
                    ),
                  ),
                ],
              ),

              if (dl.activeMushafId == 1 || dl.activeMushafId == 19) ...[
                const SizedBox(height: 8),
                _buildDownloadProgressBar(
                  colors: colors,
                  isThai: isThai,
                  dl: dl,
                ),
              ],

              // Subtle delete row only if active Madinah edition is a downloaded remote pack
              if ((_mushafId == 1 || _mushafId == 19) &&
                  _isReady(_mushafId, dl) &&
                  widget.foundationRepository != null) ...[
                const SizedBox(height: 6),
                _buildRemoveCacheLink(
                  colors: colors,
                  isThai: isThai,
                  dl: dl,
                  mushafId: _mushafId,
                ),
              ],

              // Clean single-line Tajweed toggle (only when supported: 1405H / 1439H+)
              if (isTajweedSupported) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: isTajweedOn
                          ? colors.mushafGoldBorder
                          : colors.borderSoft,
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(
                        isThai ? 'สีตัจญ์วีด' : 'Tajweed Colors',
                        style: GoogleFonts.notoSansThai(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.textStrong,
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () {
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: colors.surface,
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.vertical(
                                top: Radius.circular(20),
                              ),
                            ),
                            builder: (_) =>
                                TajweedColorGuideSheet(colors: colors),
                          );
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Switch.adaptive(
                        value: isTajweedOn,
                        activeThumbColor: colors.primary,
                        onChanged: (val) {
                          if (is1405Active) {
                            _selectMushaf(val ? 21 : 2);
                          } else if (is1439Active) {
                            setState(() => _v4TajweedEnabled = val);
                            widget.onV4TajweedChanged(val);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ] else ...[
              // Level 2 (Majeedi 15-Line · 610p): Clean action/status row
              _buildMajeediActionPanel(
                colors: colors,
                isDark: isDark,
                isThai: isThai,
                dl: dl,
                isLoadingCounts: isLoadingCounts,
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildFamilyTab({
    required AppThemeColors colors,
    required String label,
    required String badge,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? colors.primaryLight : colors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? colors.primary : colors.borderSoft,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.notoSansThai(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: isSelected ? colors.primary : colors.textStrong,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              badge,
              style: GoogleFonts.notoSansThai(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isSelected ? colors.primary : colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMadinahPill({
    required AppThemeColors colors,
    required bool isDark,
    required bool isThai,
    required MushafOfflineDownloadManager dl,
    required bool isLoadingCounts,
    required int editionId,
    required String label,
    required bool isSelected,
  }) {
    final isReady = _isReady(editionId, dl);
    final isDownloadingThis = dl.activeMushafId == editionId;
    final canDownload =
        !isReady &&
        !isLoadingCounts &&
        !dl.isDownloading &&
        widget.foundationRepository != null;

    return InkWell(
      onTap: isReady
          ? () => _selectMushaf(editionId)
          : (canDownload
                ? () => unawaited(
                    dl.startDownload(
                      repo: widget.foundationRepository!,
                      mushafId: editionId,
                      isDark: isDark,
                      isThai: isThai,
                    ),
                  )
                : null),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected ? colors.primary : colors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? colors.primary : colors.borderSoft,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? Colors.white : colors.textStrong,
                  ),
                ),
                if (!isReady && !isLoadingCounts && !isDownloadingThis) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.download_rounded,
                    size: 13,
                    color: isSelected ? Colors.white : colors.textMuted,
                  ),
                ],
              ],
            ),
            if (!isReady && !isLoadingCounts)
              Text(
                isDownloadingThis
                    ? '${dl.completed}/${dl.total}'
                    : '~155 MB',
                style: GoogleFonts.notoSansThai(
                  fontSize: 10,
                  color: isSelected
                      ? Colors.white.withValues(alpha: 0.85)
                      : colors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMajeediActionPanel({
    required AppThemeColors colors,
    required bool isDark,
    required bool isThai,
    required MushafOfflineDownloadManager dl,
    required bool isLoadingCounts,
  }) {
    const id = 6;
    final isReady = _isReady(id, dl);
    final isDownloadingThis = dl.activeMushafId == id;

    if (isDownloadingThis) {
      return _buildDownloadProgressBar(colors: colors, isThai: isThai, dl: dl);
    }

    if (isReady) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: colors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(color: colors.borderSoft),
        ),
        child: Row(
          children: [
            Icon(Icons.offline_pin_rounded, size: 16, color: colors.primary),
            const SizedBox(width: 6),
            Text(
              isThai ? 'มะญีดี 15 บรรทัด · พร้อมใช้' : 'Majeedi 15-Line · Ready',
              style: GoogleFonts.notoSansThai(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.textStrong,
              ),
            ),
            const Spacer(),
            if (widget.foundationRepository != null)
              InkWell(
                onTap: !dl.isDownloading ? () => _deleteEdition(dl, id) : null,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: colors.danger,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return FilledButton.icon(
      onPressed: (!isLoadingCounts &&
              !dl.isDownloading &&
              widget.foundationRepository != null)
          ? () => unawaited(
                dl.startDownload(
                  repo: widget.foundationRepository!,
                  mushafId: id,
                  isDark: isDark,
                  isThai: isThai,
                ),
              )
          : null,
      style: FilledButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
      ),
      icon: const Icon(Icons.download_rounded, size: 17),
      label: Text(
        isThai
            ? 'ดาวน์โหลดมะญีดี 15 บรรทัด (~10 MB)'
            : 'Download Majeedi 15-Line (~10 MB)',
        style: GoogleFonts.notoSansThai(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildDownloadProgressBar({
    required AppThemeColors colors,
    required bool isThai,
    required MushafOfflineDownloadManager dl,
  }) {
    final progress = dl.total > 0
        ? (dl.completed / dl.total).clamp(0.0, 1.0)
        : 0.0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: colors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '${dl.completed}/${dl.total}',
                style: GoogleFonts.notoSansThai(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.textStrong,
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: dl.isCancelling ? null : dl.cancelDownload,
                child: Text(
                  isThai ? 'ยกเลิก' : 'Cancel',
                  style: GoogleFonts.notoSansThai(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.danger,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: colors.surface,
              valueColor: AlwaysStoppedAnimation(colors.primary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRemoveCacheLink({
    required AppThemeColors colors,
    required bool isThai,
    required MushafOfflineDownloadManager dl,
    required int mushafId,
  }) {
    return Align(
      alignment: Alignment.centerRight,
      child: InkWell(
        onTap: !dl.isDownloading ? () => _deleteEdition(dl, mushafId) : null,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delete_outline_rounded, size: 14, color: colors.danger),
              const SizedBox(width: 4),
              Text(
                isThai ? 'ลบไฟล์ออฟไลน์' : 'Remove offline files',
                style: GoogleFonts.notoSansThai(
                  fontSize: 11.5,
                  color: colors.danger,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String mushafEditionShortLabel(
  int mushafId, {
  bool v4TajweedEnabled = false,
  required bool isThai,
}) {
  switch (mushafId) {
    case 6:
      return isThai ? 'มะญีดี 15 บรรทัด' : 'Majeedi 15-Line';
    case 1:
      return isThai ? 'มะดีนะฮฺ 1422H' : 'Madinah 1422H';
    case 19:
      final suffix = v4TajweedEnabled
          ? (isThai ? ' (ตัจญ์วีด)' : ' (Tajweed)')
          : '';
      return isThai ? 'มะดีนะฮฺ 1439H+$suffix' : 'Madinah 1439H+$suffix';
    case 21:
    case 11:
      return isThai ? '1405H (ตัจญ์วีด)' : '1405H (Tajweed)';
    case 2:
    default:
      return isThai ? 'มะดีนะฮฺ 1405H' : 'Madinah 1405H';
  }
}

class MushafEditionPickerSheet {
  static Future<void> show(
    BuildContext context, {
    required AppThemeColors colors,
    QuranFoundationRepository? repository,
    String? title,
    int? selectedMushafId,
    bool? v4TajweedEnabled,
    ValueChanged<int>? onMushafChanged,
    ValueChanged<bool>? onV4TajweedChanged,
  }) {
    final repo = repository ?? QuranFoundationRepository();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        final settings = sheetContext.watch<SettingsProvider>();
        final mushafProv = sheetContext.watch<MushafReadingProvider>();
        final isThai = settings.isThai;
        final activeId = selectedMushafId ?? mushafProv.displayMushafId;
        final activeV4Tajweed = v4TajweedEnabled ?? mushafProv.v4TajweedEnabled;

        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.of(sheetContext).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title ??
                            (isThai
                                ? 'ฉบับมุศหัฟเริ่มต้น'
                                : 'Default Mushaf Edition'),
                        style: GoogleFonts.notoSansThai(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: colors.textStrong,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(sheetContext),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                MushafEditionPickerContent(
                  colors: colors,
                  selectedMushafId: activeId,
                  v4TajweedEnabled: activeV4Tajweed,
                  foundationRepository: repo,
                  onMushafChanged: (id) {
                    if (onMushafChanged != null) {
                      onMushafChanged(id);
                    } else {
                      unawaited(mushafProv.setDisplayMushafId(id));
                      unawaited(settings.setPreferredMushafId(id));
                    }
                  },
                  onV4TajweedChanged: (val) {
                    if (onV4TajweedChanged != null) {
                      onV4TajweedChanged(val);
                    } else {
                      unawaited(mushafProv.setV4TajweedEnabled(val));
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
