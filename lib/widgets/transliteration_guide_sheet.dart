import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import '../services/ibn_kathir_tafsir_service.dart';
import '../theme/app_theme.dart';

class TransliterationSymbolItem {
  final String symbol;
  final String arabicLetter;
  final String descriptionTh;
  final String descriptionEn;
  final String arabicWord;
  final String transliteration;
  final String verseRef;
  final String audioUrl;

  const TransliterationSymbolItem({
    required this.symbol,
    required this.arabicLetter,
    required this.descriptionTh,
    required this.descriptionEn,
    required this.arabicWord,
    required this.transliteration,
    required this.verseRef,
    required this.audioUrl,
  });
}

const List<TransliterationSymbolItem> kTransliterationGuideItems = [
  TransliterationSymbolItem(
    symbol: 'dh',
    arabicLetter: 'ذ',
    descriptionTh:
        'ปลายลิ้นแตะปลายฟันบนเบา ๆ แล้วออกเสียงแบบมีเสียงก้อง (เสียงนุ่ม)',
    descriptionEn:
        'Tip of the tongue lightly touches the upper front teeth with voice',
    arabicWord: 'ذَٰلِكَ',
    transliteration: 'dhālika',
    verseRef: '2:2',
    audioUrl: 'https://audio.qurancdn.com/wbw/002_002_001.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'th',
    arabicLetter: 'ث',
    descriptionTh: 'ปลายลิ้นแตะปลายฟันบนเบา ๆ แล้วพ่นลมอ่อน ๆ ไม่มีเสียงก้อง',
    descriptionEn:
        'Tip of the tongue lightly touches the upper front teeth with gentle breath (unvoiced)',
    arabicWord: 'ثُمَّ',
    transliteration: 'thumma',
    verseRef: '102:4',
    audioUrl: 'https://audio.qurancdn.com/wbw/102_004_001.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'ḥ',
    arabicLetter: 'ح',
    descriptionTh: 'เสียง ฮ ลึกจากกลางลำคอ ใส นุ่ม ไม่ขรุขระ',
    descriptionEn:
        'Crisp, smooth breathy "h" articulated from the middle of the throat',
    arabicWord: 'ٱلْحَمْدُ',
    transliteration: 'al-ḥamdu',
    verseRef: '1:2',
    audioUrl: 'https://audio.qurancdn.com/wbw/001_002_001.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'kh',
    arabicLetter: 'خ',
    descriptionTh: 'เสียง ค ลึกจากลำคอส่วนบน มีเสียงขรุขระเบา ๆ',
    descriptionEn: 'Deep "kh" from the upper throat with gentle friction',
    arabicWord: 'خَلَقَ',
    transliteration: 'khalaqa',
    verseRef: '113:2',
    audioUrl: 'https://audio.qurancdn.com/wbw/113_002_004.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'ʿ',
    arabicLetter: 'ع',
    descriptionTh: 'เสียง อัยนฺ บีบกลางลำคอ ลึกและก้องกว่าเสียง อ ไทย',
    descriptionEn:
        'Deep voiced sound squeezed from the middle of the throat (ʿAyn)',
    arabicWord: 'نَعْبُدُ',
    transliteration: 'naʿbudu',
    verseRef: '1:5',
    audioUrl: 'https://audio.qurancdn.com/wbw/001_005_002.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'gh',
    arabicLetter: 'غ',
    descriptionTh: 'เสียง ฆ ลึกจากลำคอส่วนบน คล้ายกลั้วคอเบา ๆ',
    descriptionEn:
        'Deep voiced "gh" from the upper throat, similar to a gentle gargle',
    arabicWord: 'غَيْرِ',
    transliteration: 'ghayri',
    verseRef: '1:7',
    audioUrl: 'https://audio.qurancdn.com/wbw/001_007_005.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'q',
    arabicLetter: 'ق',
    descriptionTh: 'เสียง กอฟ ลึกจากโคนลิ้น หนักและก้องกว่า ก ไทย',
    descriptionEn:
        'Deep, heavy "q" articulated from the very back of the tongue',
    arabicWord: 'قُلْ',
    transliteration: 'qul',
    verseRef: '112:1',
    audioUrl: 'https://audio.qurancdn.com/wbw/112_001_001.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'ṣ',
    arabicLetter: 'ص',
    descriptionTh: 'เสียง ซ หนา ยกโคนลิ้น อู้อี้กว่า s',
    descriptionEn:
        'Heavy, emphatic "s" produced by raising the back of the tongue',
    arabicWord: 'صِرَٰطَ',
    transliteration: 'ṣirāṭa',
    verseRef: '1:7',
    audioUrl: 'https://audio.qurancdn.com/wbw/001_007_001.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'ḍ',
    arabicLetter: 'ض',
    descriptionTh: 'เสียง ด หนา ข้างลิ้นแนบฟันกรามบน',
    descriptionEn:
        'Heavy, emphatic "d" with the side of the tongue pressing the upper molars',
    arabicWord: 'ٱلضَّآلِّينَ',
    transliteration: 'l-ḍālīna',
    verseRef: '1:7',
    audioUrl: 'https://audio.qurancdn.com/wbw/001_007_009.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'ṭ',
    arabicLetter: 'ط',
    descriptionTh: 'เสียง ต หนา ยกโคนลิ้น หนักกว่า t',
    descriptionEn:
        'Heavy, emphatic "t" produced by raising the back of the tongue',
    arabicWord: 'طَيْرًا',
    transliteration: 'ṭayran',
    verseRef: '105:3',
    audioUrl: 'https://audio.qurancdn.com/wbw/105_003_003.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'ẓ',
    arabicLetter: 'ظ',
    descriptionTh: 'เสียง ซ หนา ปลายลิ้นแตะปลายฟันบน + ยกโคนลิ้น',
    descriptionEn:
        'Heavy, emphatic "dh" with tongue tip at upper teeth and back of tongue raised',
    arabicWord: 'ظُلُمَـٰتٍۢ',
    transliteration: 'ẓulumātin',
    verseRef: '2:17',
    audioUrl: 'https://audio.qurancdn.com/wbw/002_017_015.mp3',
  ),
  TransliterationSymbolItem(
    symbol: 'ā / ī / ū',
    arabicLetter: 'ا / ي / و',
    descriptionTh: 'สระเสียงยาว / มัดดฺ ลากเสียงยาวอย่างน้อย 2 จังหวะ',
    descriptionEn:
        'Long vowels (Madd) — hold the vowel sound for at least 2 counts',
    arabicWord: 'قَالُوٓا۟',
    transliteration: 'qālū',
    verseRef: '2:11',
    audioUrl: 'https://audio.qurancdn.com/wbw/002_011_008.mp3',
  ),
  TransliterationSymbolItem(
    symbol: "'",
    arabicLetter: 'ء',
    descriptionTh: "ฮัมซะฮฺ เสียง อ สะดุดสั้นคมชัด เช่น yu'minūna",
    descriptionEn: "Hamzah — crisp glottal stop, e.g. yu'minūna",
    arabicWord: 'يُؤْمِنُونَ',
    transliteration: "yu'minūna",
    verseRef: '2:3',
    audioUrl: 'https://audio.qurancdn.com/wbw/002_003_002.mp3',
  ),
];

/// Modal bottom sheet showing the 13-symbol transliteration pronunciation guide
/// with authentic Qari word-by-word audio playback.
class TransliterationGuideSheet extends StatefulWidget {
  final AppThemeColors? colors;

  const TransliterationGuideSheet({super.key, this.colors});

  static Future<void> show(
    BuildContext context, {
    AppThemeColors? colors,
  }) {
    final resolvedColors = colors ??
        Provider.of<SettingsProvider>(context, listen: false).getAppColors();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: resolvedColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TransliterationGuideSheet(colors: resolvedColors),
    );
  }

  @override
  State<TransliterationGuideSheet> createState() =>
      _TransliterationGuideSheetState();
}

class _TransliterationGuideSheetState extends State<TransliterationGuideSheet> {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<PlayerState>? _playerStateSub;
  int? _loadingIndex;
  int? _playingIndex;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _playerStateSub = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      if (state.processingState == ProcessingState.completed) {
        setState(() {
          _loadingIndex = null;
          _playingIndex = null;
        });
      }
    });
  }

  @override
  void dispose() {
    unawaited(_playerStateSub?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _togglePlay(int index, TransliterationSymbolItem item) async {
    final isThai =
        Provider.of<SettingsProvider>(context, listen: false).languageCode ==
            'th';
    if (_playingIndex == index || _loadingIndex == index) {
      await _player.stop();
      if (mounted) {
        setState(() {
          _loadingIndex = null;
          _playingIndex = null;
          _errorText = null;
        });
      }
      return;
    }

    setState(() {
      _loadingIndex = index;
      _playingIndex = null;
      _errorText = null;
    });

    try {
      await _player.stop();
      await _player.setAudioSource(
        AudioSource.uri(
          Uri.parse(item.audioUrl),
          tag: MediaItem(
            id: item.audioUrl,
            title: '${item.symbol} (${item.transliteration})',
            album: isThai ? 'คู่มืออ่านสัญลักษณ์' : 'Pronunciation Guide',
          ),
        ),
      );
      if (!mounted) return;
      setState(() {
        _loadingIndex = null;
        _playingIndex = index;
      });
      await _player.play();
    } catch (e) {
      debugPrint('TransliterationGuideSheet audio error (${item.verseRef}): $e');
      if (!mounted) return;
      setState(() {
        _loadingIndex = null;
        _playingIndex = null;
        _errorText = isThai
            ? 'ไม่สามารถเล่นเสียงตัวอย่างได้ในขณะนี้ กรุณาตรวจสอบการเชื่อมต่ออินเทอร์เน็ต'
            : 'Unable to play sample audio right now. Please check your connection.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final colors = widget.colors ?? settings.getAppColors();
    final isThai = settings.languageCode == 'th';

    final titleStyle = isThai
        ? GoogleFonts.notoSansThai(
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            color: colors.textStrong,
          )
        : GoogleFonts.notoSans(
            fontSize: 16.5,
            fontWeight: FontWeight.w700,
            color: colors.textStrong,
          );
    final bodyStyle = isThai
        ? GoogleFonts.notoSansThai(
            fontSize: 13.0,
            height: 1.55,
            color: colors.foreground,
          )
        : GoogleFonts.notoSans(
            fontSize: 13.0,
            height: 1.5,
            color: colors.foreground,
          );

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.86,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle + Header
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
              child: Column(
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: colors.borderSoft,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: colors.primaryLight,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: colors.primaryLightBorder),
                        ),
                        child: Icon(
                          Icons.record_voice_over_rounded,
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
                              isThai
                                  ? 'คู่มืออ่านอักษรอังกฤษ'
                                  : 'Transliteration Guide',
                              style: titleStyle,
                            ),
                            Text(
                              isThai
                                  ? '13 สัญลักษณ์สำคัญพร้อมเสียงกอรีตัวอย่าง'
                                  : '13 key symbols with real Qari word audio',
                              style: (isThai
                                      ? GoogleFonts.notoSansThai
                                      : GoogleFonts.notoSans)(
                                fontSize: 12,
                                color: colors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          color: colors.textMuted,
                        ),
                        tooltip: isThai ? 'ปิด' : 'Close',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.borderSoft),

            if (_errorText != null)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colors.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: colors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorText!,
                        style: bodyStyle.copyWith(
                          fontSize: 12,
                          color: colors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                itemCount: kTransliterationGuideItems.length + 1,
                separatorBuilder: (_, idx) =>
                    SizedBox(height: idx == 0 ? 14 : 10),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.mushafGoldSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border(
                          left: BorderSide(color: colors.mushafGold, width: 3),
                        ),
                      ),
                      child: Text(
                        isThai
                            ? 'คำอ่านอักษรอังกฤษเป็นตัวช่วยฝึกอ่านเบื้องต้นเท่านั้น อักษรภาษาอังกฤษไม่สามารถแทนฐานเกิดเสียง (มัคร็อจ) และตัจญ์วีดได้ทั้งหมด แนะนำให้ฟังเสียงกอรีควบคู่ไปด้วยเสมอ'
                            : 'Transliteration is a beginner learning aid only and cannot fully represent Arabic articulation (Makharij) or Tajweed. Always pair it with Qari audio.',
                        style: bodyStyle.copyWith(
                          fontSize: 12.5,
                          color: colors.textStrong,
                        ),
                      ),
                    );
                  }

                  final itemIdx = index - 1;
                  final item = kTransliterationGuideItems[itemIdx];
                  final isLoading = _loadingIndex == itemIdx;
                  final isPlaying = _playingIndex == itemIdx;

                  return Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isPlaying
                          ? colors.primaryLight.withValues(alpha: 0.55)
                          : colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isPlaying
                            ? colors.primary.withValues(alpha: 0.5)
                            : colors.borderSoft,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // Symbol badge + Arabic letter
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primaryLight,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: colors.primaryLightBorder,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    item.symbol,
                                    style: GoogleFonts.notoSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      fontStyle: FontStyle.italic,
                                      color: colors.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    item.arabicLetter,
                                    textDirection: TextDirection.rtl,
                                    style: const TextStyle(
                                      fontFamily: 'UthmanicHafs',
                                      fontSize: 19,
                                      height: 1.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            // Word example + Play button
                            Text(
                              sanitizeUthmanicArabic(item.arabicWord),
                              textDirection: TextDirection.rtl,
                              locale: const Locale('ar'),
                              style: TextStyle(
                                fontFamily: 'UthmanicHafs',
                                fontSize: 22,
                                height: 1.4,
                                color: colors.textStrong,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  item.transliteration,
                                  style: GoogleFonts.notoSans(
                                    fontSize: 12.5,
                                    fontStyle: FontStyle.italic,
                                    fontWeight: FontWeight.w600,
                                    color: colors.primary,
                                  ),
                                ),
                                Text(
                                  item.verseRef,
                                  style: GoogleFonts.notoSans(
                                    fontSize: 10.5,
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              onPressed: () =>
                                  unawaited(_togglePlay(itemIdx, item)),
                              style: IconButton.styleFrom(
                                backgroundColor: isPlaying
                                    ? colors.primary
                                    : colors.primaryLight,
                                foregroundColor: isPlaying
                                    ? colors.textInverse
                                    : colors.primary,
                                minimumSize: const Size(38, 38),
                                padding: EdgeInsets.zero,
                              ),
                              tooltip: isThai ? 'ฟังเสียง' : 'Listen',
                              icon: isLoading
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.primary,
                                      ),
                                    )
                                  : Icon(
                                      isPlaying
                                          ? Icons.stop_rounded
                                          : Icons.volume_up_rounded,
                                      size: 18,
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isThai ? item.descriptionTh : item.descriptionEn,
                          style: bodyStyle,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
