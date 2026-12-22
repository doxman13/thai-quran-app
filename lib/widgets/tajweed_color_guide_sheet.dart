import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import '../theme/app_theme.dart';

const _husaryAudioBase =
    'https://mirrors.quranicaudio.com/everyayah/Husary_64kbps';

String _husaryUrl(int surah, int ayah) =>
    '$_husaryAudioBase/${surah.toString().padLeft(3, '0')}${ayah.toString().padLeft(3, '0')}.mp3';

class TajweedArabicSegment {
  final String text;
  final String? tajweedClass;

  const TajweedArabicSegment(this.text, [this.tajweedClass]);
}

class TajweedSample {
  final String id;
  final String verseKey;
  final String surahLabel;
  final String translit;
  final String note;
  final String audioUrl;
  final int startMs;
  final int endMs;
  final List<TajweedArabicSegment> segments;

  const TajweedSample({
    required this.id,
    required this.verseKey,
    required this.surahLabel,
    required this.translit,
    required this.note,
    required this.audioUrl,
    required this.startMs,
    required this.endMs,
    required this.segments,
  });
}

class TajweedRuleItem {
  final String id;
  final String colorGroup; // 'green' | 'blue' | 'red' | 'grey'
  final String name;
  final String nameAr;
  final String duration;
  final String description;
  final String howToTip;
  final String letters;
  final String lettersNote;
  final String exampleAr;
  final String exampleTranslit;
  final List<TajweedSample> samples;
  final Color color;
  final Color colorBg;
  final Color colorBorder;

  const TajweedRuleItem({
    required this.id,
    required this.colorGroup,
    required this.name,
    required this.nameAr,
    required this.duration,
    required this.description,
    required this.howToTip,
    required this.letters,
    required this.lettersNote,
    required this.exampleAr,
    required this.exampleTranslit,
    required this.samples,
    required this.color,
    required this.colorBg,
    required this.colorBorder,
  });
}

class TajweedColorGuideSheet extends StatefulWidget {
  final AppThemeColors colors;

  const TajweedColorGuideSheet({super.key, required this.colors});

  static Color _ruleColor(String id, bool isDark) =>
      TajweedPalette.getColor(id, isDark: isDark) ??
      (isDark ? const Color(0xFF7EE07E) : const Color(0xFF2B8A3E));

  static Color _ruleBg(String id, bool isDark) =>
      _ruleColor(id, isDark).withValues(alpha: isDark ? 0.14 : 0.08);

  static Color _ruleBorder(String id, bool isDark) =>
      _ruleColor(id, isDark).withValues(alpha: isDark ? 0.34 : 0.25);

  static List<TajweedRuleItem> getRules(String lang, bool isDark) {
    final gColor = _ruleColor('ghunnah', isDark);
    final gBg = _ruleBg('ghunnah', isDark);
    final gBorder = _ruleBorder('ghunnah', isDark);

    final bColor = _ruleColor('qalqalah', isDark);
    final bBg = _ruleBg('qalqalah', isDark);
    final bBorder = _ruleBorder('qalqalah', isDark);

    final rColor = _ruleColor('madda_obligatory', isDark);
    final rBg = _ruleBg('madda_obligatory', isDark);
    final rBorder = _ruleBorder('madda_obligatory', isDark);

    final sColor = _ruleColor('silent', isDark);
    final sBg = _ruleBg('silent', isDark);
    final sBorder = _ruleBorder('silent', isDark);

    if (lang == 'en') {
      return [
        TajweedRuleItem(
          id: 'ghunnah',
          colorGroup: 'green',
          name: 'Ghunnah',
          nameAr: 'غُنَّة',
          duration: 'Hold 2 Harakat',
          description:
              'Nasalized resonance held for 2 counts on Noon Mushaddadah (نّ) or Meem Mushaddadah (مّ).',
          howToTip:
              'Let the vibration resonate through the nasal passage for two full beats before releasing into the vowel.',
          letters: 'نّ, مّ',
          lettersNote: 'Noon or Meem with Shaddah',
          exampleAr: 'إِنَّ ٱللَّهَ • ثُمَّ',
          exampleTranslit: 'Inna Allāha • Thumma',
          samples: [
            TajweedSample(
              id: 'ghunnah-1',
              verseKey: '2:20',
              surahLabel: 'Al-Baqarah 2:20',
              translit: 'Inna Allāha',
              note: 'Noon Mushaddadah (نّ)',
              audioUrl: _husaryUrl(2, 20),
              startMs: 36200,
              endMs: 38650,
              segments: const [
                TajweedArabicSegment('إِ'),
                TajweedArabicSegment('نَّ', 'ghunnah'),
                TajweedArabicSegment(' ٱللَّهَ'),
              ],
            ),
            TajweedSample(
              id: 'ghunnah-2',
              verseKey: '102:4',
              surahLabel: 'At-Takathur 102:4',
              translit: 'Thumma',
              note: 'Meem Mushaddadah (مّ)',
              audioUrl: _husaryUrl(102, 4),
              startMs: 200,
              endMs: 1490,
              segments: const [
                TajweedArabicSegment('ثُ'),
                TajweedArabicSegment('مَّ', 'ghunnah'),
              ],
            ),
          ],
          color: gColor,
          colorBg: gBg,
          colorBorder: gBorder,
        ),
        TajweedRuleItem(
          id: 'idgham',
          colorGroup: 'green',
          name: 'Idgham',
          nameAr: 'إِدْغَام',
          duration: 'Merge 2 Harakat (Except ل, ر)',
          description:
              'Merging Noon Sakinah or Tanween seamlessly into the following letter of Yarmaloon.',
          howToTip:
              'Hold nasalization for 2 beats before (ي ن م و), and merge directly without nasalization before (ل ر).',
          letters: 'ي, ر, م, ل, و, ن',
          lettersNote: 'Yarmaloon (يَرْمَلُونَ)',
          exampleAr: 'مَن يَقُولُ • غَفُورٌ رَّحِيمٌ',
          exampleTranslit: 'May-yaqūlu • Ghafūrur-Rahīm',
          samples: [
            TajweedSample(
              id: 'idgham-1',
              verseKey: '2:8',
              surahLabel: 'Al-Baqarah 2:8',
              translit: 'May-yaqūlu',
              note: 'With Ghunnah · into ي',
              audioUrl: _husaryUrl(2, 8),
              startMs: 3040,
              endMs: 5110,
              segments: const [
                TajweedArabicSegment('مَ'),
                TajweedArabicSegment('ن يَ', 'idgham'),
                TajweedArabicSegment('قُولُ'),
              ],
            ),
            TajweedSample(
              id: 'idgham-2',
              verseKey: '2:173',
              surahLabel: 'Al-Baqarah 2:173',
              translit: 'Ghafūrur-Rahīm',
              note: 'Without Ghunnah · into ر',
              audioUrl: _husaryUrl(2, 173),
              startMs: 40530,
              endMs: 44350,
              segments: const [
                TajweedArabicSegment('غَفُو'),
                TajweedArabicSegment('رٌ رَّ', 'silent'),
                TajweedArabicSegment('حِيمٌ'),
              ],
            ),
          ],
          color: gColor,
          colorBg: gBg,
          colorBorder: gBorder,
        ),
        TajweedRuleItem(
          id: 'ikhfa',
          colorGroup: 'green',
          name: 'Ikhfa',
          nameAr: 'الإِخْفَاء',
          duration: 'Conceal 2 Harakat',
          description:
              'Pronouncing Noon Sakinah or Tanween softly midway between clear Izhar and full merging, with a 2-beat nasal sound.',
          howToTip:
              'Keep the tongue hovering near the upcoming letter instead of touching the Noon articulation spot, while humming nasally for 2 beats.',
          letters: 'ت, ث, ج, د, ذ, ز, س, ش, ص, ض, ط, ظ, ف, ق, ك',
          lettersNote: '15 letters',
          exampleAr: 'مِن قَبْلِكَ • أَنفُسَكُمْ',
          exampleTranslit: 'Min qablika • Anfusakum',
          samples: [
            TajweedSample(
              id: 'ikhfa-1',
              verseKey: '2:4',
              surahLabel: 'Al-Baqarah 2:4',
              translit: 'Min qablika',
              note: 'Across words · before ق',
              audioUrl: _husaryUrl(2, 4),
              startMs: 12760,
              endMs: 14790,
              segments: const [
                TajweedArabicSegment('مِ'),
                TajweedArabicSegment('ن قَ', 'ikhfa'),
                TajweedArabicSegment('بْلِكَ'),
              ],
            ),
            TajweedSample(
              id: 'ikhfa-2',
              verseKey: '2:54',
              surahLabel: 'Al-Baqarah 2:54',
              translit: 'Anfusakum',
              note: 'Within one word · before ف',
              audioUrl: _husaryUrl(2, 54),
              startMs: 29460,
              endMs: 33050,
              segments: const [
                TajweedArabicSegment('أَ'),
                TajweedArabicSegment('نفُ', 'ikhfa'),
                TajweedArabicSegment('سَكُمْ'),
              ],
            ),
          ],
          color: gColor,
          colorBg: gBg,
          colorBorder: gBorder,
        ),
        TajweedRuleItem(
          id: 'iqlab',
          colorGroup: 'green',
          name: 'Iqlab',
          nameAr: 'الإِقْلَاب',
          duration: 'Convert 2 Harakat',
          description:
              'Converting Noon Sakinah or Tanween into a soft Meem (م) sound when followed by Ba (ب).',
          howToTip:
              'Look for the small Meem ( ۢ ) sign; bring your lips gently together into an "m" sound with nasalization for 2 beats before releasing Ba.',
          letters: 'ب',
          lettersNote: 'Small Meem ( ۢ ) before ب',
          exampleAr: 'مِنۢ بَعْدِ • عَلِيمٌۢ بِذَاتِ',
          exampleTranslit: "Mim-ba'di • 'Alīmum-bi-dhāti",
          samples: [
            TajweedSample(
              id: 'iqlab-1',
              verseKey: '2:27',
              surahLabel: 'Al-Baqarah 2:27',
              translit: "Mim-ba'di",
              note: 'Noon Sakinah before ب',
              audioUrl: _husaryUrl(2, 27),
              startMs: 8370,
              endMs: 10400,
              segments: const [
                TajweedArabicSegment('مِ'),
                TajweedArabicSegment('نۢ بَ', 'iqlab'),
                TajweedArabicSegment('عْدِ'),
              ],
            ),
            TajweedSample(
              id: 'iqlab-2',
              verseKey: '3:119',
              surahLabel: "Ali 'Imran 3:119",
              translit: "'Alīmum-bi-dhāti",
              note: 'Tanween before ب',
              audioUrl: _husaryUrl(3, 119),
              startMs: 60200,
              endMs: 63920,
              segments: const [
                TajweedArabicSegment('عَلِي'),
                TajweedArabicSegment('مٌۢ بِ', 'iqlab'),
                TajweedArabicSegment('ذَاتِ'),
              ],
            ),
          ],
          color: gColor,
          colorBg: gBg,
          colorBorder: gBorder,
        ),
        TajweedRuleItem(
          id: 'qalqalah',
          colorGroup: 'blue',
          name: 'Qalqalah',
          nameAr: 'القَلْقَلَة',
          duration: 'Echoing Bounce',
          description:
              'A crisp echoing bounce released when a Qalqalah letter carries Sukoon or is stopped upon at the end of recitation.',
          howToTip:
              'Light bounce when mid-word (Sughra), and a stronger clear bounce when stopping at the end of an ayah (Kubra).',
          letters: 'ق, ط, ب, ج, د',
          lettersNote: 'Qutb Jad (قُطْبُ جَدّ)',
          exampleAr: 'يَجْعَلُونَ • ٱلْفَلَقِ',
          exampleTranslit: "Yaj'alūna • Al-Falaq",
          samples: [
            TajweedSample(
              id: 'qalqalah-1',
              verseKey: '2:19',
              surahLabel: 'Al-Baqarah 2:19',
              translit: "Yaj'alūna",
              note: 'Mid-word (Qalqalah Sughra)',
              audioUrl: _husaryUrl(2, 19),
              startMs: 15900,
              endMs: 17460,
              segments: const [
                TajweedArabicSegment('يَ'),
                TajweedArabicSegment('جْ', 'qalqalah'),
                TajweedArabicSegment('عَلُونَ'),
              ],
            ),
            TajweedSample(
              id: 'qalqalah-2',
              verseKey: '113:1',
              surahLabel: 'Al-Falaq 113:1',
              translit: 'Al-Falaq',
              note: 'On stop (Qalqalah Kubra)',
              audioUrl: _husaryUrl(113, 1),
              startMs: 4100,
              endMs: 5330,
              segments: const [
                TajweedArabicSegment('ٱلْفَلَ'),
                TajweedArabicSegment('قِ', 'qalqalah'),
              ],
            ),
          ],
          color: bColor,
          colorBg: bBg,
          colorBorder: bBorder,
        ),
        TajweedRuleItem(
          id: 'madd',
          colorGroup: 'red',
          name: 'Madd Elongation (2–6 Harakat)',
          nameAr: 'المَدّ الطَّبِيعِي / الوَاجِب / اللَّازِم',
          duration: '2–6 Harakat',
          description:
              'Sustained vowel elongation: red for 2-beat natural Madd (dagger alif ٰ) and 4–5 beat Madd before Hamzah (~), and deep crimson for 6-beat Madd Lazim.',
          howToTip:
              'Hold steadily without wobbling: 2 beats on natural Madd (ٰ), 4–5 beats with (~) before Hamzah, or a full 6 beats in deep crimson.',
          letters: 'ـٰ, آ, آ, وٓ, يٓ',
          lettersNote: 'Dagger alif (ٰ) & wavy mark (ٓ)',
          exampleAr: 'جَآءَ • ٱلصَّآخَّةُ',
          exampleTranslit: "Jāaa'a • As-Sāaakh-khah",
          samples: [
            TajweedSample(
              id: 'madd-1',
              verseKey: '110:1',
              surahLabel: 'An-Nasr 110:1',
              translit: "Jāaa'a",
              note: '4–5 Harakat (Madd Wajib)',
              audioUrl: _husaryUrl(110, 1),
              startMs: 1940,
              endMs: 3900,
              segments: const [
                TajweedArabicSegment('جَ'),
                TajweedArabicSegment('آ', 'madda_obligatory'),
                TajweedArabicSegment('ءَ'),
              ],
            ),
            TajweedSample(
              id: 'madd-2',
              verseKey: '80:33',
              surahLabel: "'Abasa 80:33",
              translit: 'As-Sāaakh-khah',
              note: '6 Harakat (Madd Lazim)',
              audioUrl: _husaryUrl(80, 33),
              startMs: 4200,
              endMs: 8350,
              segments: const [
                TajweedArabicSegment('ٱلصَّ'),
                TajweedArabicSegment('آ', 'madda_necessary'),
                TajweedArabicSegment('خَّةُ'),
              ],
            ),
          ],
          color: rColor,
          colorBg: rBg,
          colorBorder: rBorder,
        ),
        TajweedRuleItem(
          id: 'silent',
          colorGroup: 'grey',
          name: 'Silent & Assimilated Letters',
          nameAr: 'حُرُوف لَا تُلْفَظ',
          duration: 'Skipped / Silent',
          description:
              'Written Uthmani letters bypassed during connected recitation, including Hamzatul Wasl (ٱ) and Lam Shamsiyah.',
          howToTip:
              'Light grey marks letters not pronounced when reading continuously; connect the previous vowel directly to the next pronounced letter.',
          letters: 'ٱ, ل, و۟, ا۟',
          lettersNote: 'Hamzatul Wasl & Lam Shamsiyah',
          exampleAr: 'وَٱلشَّمْسِ • ٱلرَّحْمَـٰنِ',
          exampleTranslit: 'Wash-shamsi • Ar-Rahmāni',
          samples: [
            TajweedSample(
              id: 'silent-1',
              verseKey: '91:1',
              surahLabel: 'Ash-Shams 91:1',
              translit: 'Wash-shamsi',
              note: 'Bypass ٱ & ل straight into ش',
              audioUrl: _husaryUrl(91, 1),
              startMs: 600,
              endMs: 1660,
              segments: const [
                TajweedArabicSegment('وَ'),
                TajweedArabicSegment('ٱل', 'silent'),
                TajweedArabicSegment('شَّمْسِ'),
              ],
            ),
            TajweedSample(
              id: 'silent-2',
              verseKey: '1:3',
              surahLabel: 'Al-Fatihah 1:3',
              translit: 'Ar-Rahmāni',
              note: 'Lam Shamsiyah · silent ل',
              audioUrl: _husaryUrl(1, 3),
              startMs: 150,
              endMs: 1400,
              segments: const [
                TajweedArabicSegment('ٱ'),
                TajweedArabicSegment('ل', 'silent'),
                TajweedArabicSegment('رَّحْمَـٰنِ'),
              ],
            ),
          ],
          color: sColor,
          colorBg: sBg,
          colorBorder: sBorder,
        ),
      ];
    }

    if (lang == 'ms') {
      return [
        TajweedRuleItem(
          id: 'ghunnah',
          colorGroup: 'green',
          name: 'Ghunnah (Dengung)',
          nameAr: 'غُنَّة',
          duration: 'Dengung 2 Harakat',
          description:
              'Mendengungkan suara ke pangkal hidung selama 2 harakat apabila bertemu Nun Syaddah (نّ) atau Mim Syaddah (مّ).',
          howToTip:
              'Tahan bunyi dengung di rongga hidung selama dua ketukan penuh sebelum beralih ke huruf berikutnya.',
          letters: 'نّ, مّ',
          lettersNote: 'Nun dan Mim bersyaddah',
          exampleAr: 'إِنَّ ٱللَّهَ • ثُمَّ',
          exampleTranslit: 'Inna Allāha • Thumma',
          samples: [
            TajweedSample(
              id: 'ghunnah-1',
              verseKey: '2:20',
              surahLabel: 'Al-Baqarah 2:20',
              translit: 'Inna Allāha',
              note: 'Nun Syaddah (نّ)',
              audioUrl: _husaryUrl(2, 20),
              startMs: 36200,
              endMs: 38650,
              segments: const [
                TajweedArabicSegment('إِ'),
                TajweedArabicSegment('نَّ', 'ghunnah'),
                TajweedArabicSegment(' ٱللَّهَ'),
              ],
            ),
            TajweedSample(
              id: 'ghunnah-2',
              verseKey: '102:4',
              surahLabel: 'At-Takathur 102:4',
              translit: 'Thumma',
              note: 'Mim Syaddah (مّ)',
              audioUrl: _husaryUrl(102, 4),
              startMs: 200,
              endMs: 1490,
              segments: const [
                TajweedArabicSegment('ثُ'),
                TajweedArabicSegment('مَّ', 'ghunnah'),
              ],
            ),
          ],
          color: gColor,
          colorBg: gBg,
          colorBorder: gBorder,
        ),
        TajweedRuleItem(
          id: 'idgham',
          colorGroup: 'green',
          name: 'Idgham (Memasukkan Bunyi)',
          nameAr: 'إِدْغَام',
          duration: 'Dengung 2 Harakat (Kecuali ل, ر)',
          description:
              'Memasukkan bunyi Nun Mati atau Tanwin ke dalam huruf selepasnya daripada kumpulan Yarmalun.',
          howToTip:
              'Dengung 2 harakat apabila bertemu (ي ن م و), dan gabungkan terus tanpa dengung apabila bertemu (ل ر).',
          letters: 'ي, ر, م, ل, و, ن',
          lettersNote: 'Yarmalun (يَرْمَلُونَ)',
          exampleAr: 'مَن يَقُولُ • غَفُورٌ رَّحِيمٌ',
          exampleTranslit: 'May-yaqūlu • Ghafūrur-Rahīm',
          samples: [
            TajweedSample(
              id: 'idgham-1',
              verseKey: '2:8',
              surahLabel: 'Al-Baqarah 2:8',
              translit: 'May-yaqūlu',
              note: 'Dengan Ghunnah · ke huruf ي',
              audioUrl: _husaryUrl(2, 8),
              startMs: 3040,
              endMs: 5110,
              segments: const [
                TajweedArabicSegment('مَ'),
                TajweedArabicSegment('ن يَ', 'idgham'),
                TajweedArabicSegment('قُولُ'),
              ],
            ),
            TajweedSample(
              id: 'idgham-2',
              verseKey: '2:173',
              surahLabel: 'Al-Baqarah 2:173',
              translit: 'Ghafūrur-Rahīm',
              note: 'Tanpa Ghunnah · ke huruf ر',
              audioUrl: _husaryUrl(2, 173),
              startMs: 40530,
              endMs: 44350,
              segments: const [
                TajweedArabicSegment('غَفُو'),
                TajweedArabicSegment('رٌ رَّ', 'silent'),
                TajweedArabicSegment('حِيمٌ'),
              ],
            ),
          ],
          color: gColor,
          colorBg: gBg,
          colorBorder: gBorder,
        ),
        TajweedRuleItem(
          id: 'ikhfa',
          colorGroup: 'green',
          name: "Ikhfa' (Menyembunyikan)",
          nameAr: 'الإِخْفَاء',
          duration: 'Dengung 2 Harakat',
          description:
              'Membaca Nun Mati atau Tanwin secara samar di antara Izhar dan Idgham berserta dengung 2 harakat.',
          howToTip:
              'Jangan sentuhkan hujung lidah pada makhraj Nun; posisikan lidah menghampiri huruf berikutnya sambil berdengung 2 harakat.',
          letters: 'ت, ث, ج, د, ذ, ز, س, ش, ص, ض, ط, ظ, ف, ق, ك',
          lettersNote: '15 huruf',
          exampleAr: 'مِن قَبْلِكَ • أَنفُسَكُمْ',
          exampleTranslit: 'Min qablika • Anfusakum',
          samples: [
            TajweedSample(
              id: 'ikhfa-1',
              verseKey: '2:4',
              surahLabel: 'Al-Baqarah 2:4',
              translit: 'Min qablika',
              note: 'Antara dua kalimah · sebelum ق',
              audioUrl: _husaryUrl(2, 4),
              startMs: 12760,
              endMs: 14790,
              segments: const [
                TajweedArabicSegment('مِ'),
                TajweedArabicSegment('ن قَ', 'ikhfa'),
                TajweedArabicSegment('بْلِكَ'),
              ],
            ),
            TajweedSample(
              id: 'ikhfa-2',
              verseKey: '2:54',
              surahLabel: 'Al-Baqarah 2:54',
              translit: 'Anfusakum',
              note: 'Dalam satu kalimah · sebelum ف',
              audioUrl: _husaryUrl(2, 54),
              startMs: 29460,
              endMs: 33050,
              segments: const [
                TajweedArabicSegment('أَ'),
                TajweedArabicSegment('نفُ', 'ikhfa'),
                TajweedArabicSegment('سَكُمْ'),
              ],
            ),
          ],
          color: gColor,
          colorBg: gBg,
          colorBorder: gBorder,
        ),
        TajweedRuleItem(
          id: 'iqlab',
          colorGroup: 'green',
          name: 'Iqlab (Menukar Bunyi)',
          nameAr: 'الإِقْلَاب',
          duration: 'Dengung 2 Harakat',
          description:
              'Menukarkan bunyi Nun Mati atau Tanwin kepada bunyi Mim (م) berserta dengung apabila bertemu huruf Ba (ب).',
          howToTip:
              'Rapatkan kedua bibir secara ringan untuk menghasilkan bunyi "m" dengan dengung 2 harakat sebelum menyebut huruf Ba.',
          letters: 'ب',
          lettersNote: 'Mim kecil ( ۢ ) sebelum ب',
          exampleAr: 'مِنۢ بَعْدِ • عَلِيمٌۢ بِذَاتِ',
          exampleTranslit: "Mim-ba'di • 'Alīmum-bi-dhāti",
          samples: [
            TajweedSample(
              id: 'iqlab-1',
              verseKey: '2:27',
              surahLabel: 'Al-Baqarah 2:27',
              translit: "Mim-ba'di",
              note: 'Nun Mati sebelum ب',
              audioUrl: _husaryUrl(2, 27),
              startMs: 8370,
              endMs: 10400,
              segments: const [
                TajweedArabicSegment('مِ'),
                TajweedArabicSegment('نۢ بَ', 'iqlab'),
                TajweedArabicSegment('عْدِ'),
              ],
            ),
            TajweedSample(
              id: 'iqlab-2',
              verseKey: '3:119',
              surahLabel: "Ali 'Imran 3:119",
              translit: "'Alīmum-bi-dhāti",
              note: 'Tanwin sebelum ب',
              audioUrl: _husaryUrl(3, 119),
              startMs: 60200,
              endMs: 63920,
              segments: const [
                TajweedArabicSegment('عَلِي'),
                TajweedArabicSegment('مٌۢ بِ', 'iqlab'),
                TajweedArabicSegment('ذَاتِ'),
              ],
            ),
          ],
          color: gColor,
          colorBg: gBg,
          colorBorder: gBorder,
        ),
        TajweedRuleItem(
          id: 'qalqalah',
          colorGroup: 'blue',
          name: 'Qalqalah (Lantunan)',
          nameAr: 'القَلْقَلَة',
          duration: 'Lantunan Suara',
          description:
              'Melantunkan bunyi huruf apabila huruf Qalqalah bertanda Sukun (mati) atau diwaqafkan (berhenti).',
          howToTip:
              'Lantunan sederhana apabila di tengah kalimah (Sughra), dan lantunan lebih jelas apabila berhenti di hujung ayat (Kubra).',
          letters: 'ق, ط, ب, ج, د',
          lettersNote: 'Qutbu Jaddin (قُطْبُ جَدّ)',
          exampleAr: 'يَجْعَلُونَ • ٱلْفَلَقِ',
          exampleTranslit: "Yaj'alūna • Al-Falaq",
          samples: [
            TajweedSample(
              id: 'qalqalah-1',
              verseKey: '2:19',
              surahLabel: 'Al-Baqarah 2:19',
              translit: "Yaj'alūna",
              note: 'Di tengah kalimah (Sughra)',
              audioUrl: _husaryUrl(2, 19),
              startMs: 15900,
              endMs: 17460,
              segments: const [
                TajweedArabicSegment('يَ'),
                TajweedArabicSegment('جْ', 'qalqalah'),
                TajweedArabicSegment('عَلُونَ'),
              ],
            ),
            TajweedSample(
              id: 'qalqalah-2',
              verseKey: '113:1',
              surahLabel: 'Al-Falaq 113:1',
              translit: 'Al-Falaq',
              note: 'Ketika waqaf (Kubra)',
              audioUrl: _husaryUrl(113, 1),
              startMs: 4100,
              endMs: 5330,
              segments: const [
                TajweedArabicSegment('ٱلْفَلَ'),
                TajweedArabicSegment('قِ', 'qalqalah'),
              ],
            ),
          ],
          color: bColor,
          colorBg: bBg,
          colorBorder: bBorder,
        ),
        TajweedRuleItem(
          id: 'madd',
          colorGroup: 'red',
          name: 'Mad (2–6 Harakat)',
          nameAr: 'المَدّ الطَّبِيعِي / الوَاجِب / اللَّازِم',
          duration: 'Panjang 2–6 Harakat',
          description:
              'Pemanjangan vokal: merah untuk Mad Asli 2 harakat (alif kecil ٰ) & Mad 4–5 harakat (~) sebelum Hamzah, dan merah tua untuk Mad Lazim 6 harakat.',
          howToTip:
              'Panjangkan suara secara sekata: 2 harakat bagi alif kecil (ٰ), 4–5 harakat bagi tanda (~), atau 6 harakat penuh bagi warna merah tua.',
          letters: 'ـٰ, آ, آ, وٓ, يٓ',
          lettersNote: 'Alif kecil (ٰ) & simbol ombak (ٓ)',
          exampleAr: 'جَآءَ • ٱلصَّآخَّةُ',
          exampleTranslit: "Jāaa'a • As-Sāaakh-khah",
          samples: [
            TajweedSample(
              id: 'madd-1',
              verseKey: '110:1',
              surahLabel: 'An-Nasr 110:1',
              translit: "Jāaa'a",
              note: '4–5 Harakat (Mad Wajib)',
              audioUrl: _husaryUrl(110, 1),
              startMs: 1940,
              endMs: 3900,
              segments: const [
                TajweedArabicSegment('جَ'),
                TajweedArabicSegment('آ', 'madda_obligatory'),
                TajweedArabicSegment('ءَ'),
              ],
            ),
            TajweedSample(
              id: 'madd-2',
              verseKey: '80:33',
              surahLabel: "'Abasa 80:33",
              translit: 'As-Sāaakh-khah',
              note: '6 Harakat (Mad Lazim)',
              audioUrl: _husaryUrl(80, 33),
              startMs: 4200,
              endMs: 8350,
              segments: const [
                TajweedArabicSegment('ٱلصَّ'),
                TajweedArabicSegment('آ', 'madda_necessary'),
                TajweedArabicSegment('خَّةُ'),
              ],
            ),
          ],
          color: rColor,
          colorBg: rBg,
          colorBorder: rBorder,
        ),
        TajweedRuleItem(
          id: 'silent',
          colorGroup: 'grey',
          name: 'Huruf Tidak Dibunyikan (Silent)',
          nameAr: 'حُرُوف لَا تُلْفَظ',
          duration: 'Dilangkau / Senyap',
          description:
              'Huruf bertulisan Uthmani yang digugurkan bunyinya ketika bacaan bersambung seperti Hamzah Wasal (ٱ) dan Lam Syamsiyah.',
          howToTip:
              'Huruf berwarna kelabu menandakan huruf senyap; teruskan bacaan daripada baris sebelumnya kepada huruf hidup selepasnya.',
          letters: 'ٱ, ل, و۟, ا۟',
          lettersNote: 'Hamzah Wasal & Lam Syamsiyah',
          exampleAr: 'وَٱلشَّمْسِ • ٱلرَّحْمَـٰنِ',
          exampleTranslit: 'Wash-shamsi • Ar-Rahmāni',
          samples: [
            TajweedSample(
              id: 'silent-1',
              verseKey: '91:1',
              surahLabel: 'Ash-Shams 91:1',
              translit: 'Wash-shamsi',
              note: 'Langkau ٱ & ل terus ke ش',
              audioUrl: _husaryUrl(91, 1),
              startMs: 600,
              endMs: 1660,
              segments: const [
                TajweedArabicSegment('وَ'),
                TajweedArabicSegment('ٱل', 'silent'),
                TajweedArabicSegment('شَّمْسِ'),
              ],
            ),
            TajweedSample(
              id: 'silent-2',
              verseKey: '1:3',
              surahLabel: 'Al-Fatihah 1:3',
              translit: 'Ar-Rahmāni',
              note: 'Lam Syamsiyah · ل senyap',
              audioUrl: _husaryUrl(1, 3),
              startMs: 150,
              endMs: 1400,
              segments: const [
                TajweedArabicSegment('ٱ'),
                TajweedArabicSegment('ل', 'silent'),
                TajweedArabicSegment('رَّحْمَـٰنِ'),
              ],
            ),
          ],
          color: sColor,
          colorBg: sBg,
          colorBorder: sBorder,
        ),
      ];
    }

    // Default Thai ('th') following Thai Islamic Terminology Standards
    return [
      TajweedRuleItem(
        id: 'ghunnah',
        colorGroup: 'green',
        name: 'ฆุนนะฮฺ (Ghunnah)',
        nameAr: 'غُنَّة',
        duration: 'หน่วงเสียง 2 ฮะเราะกะฮฺ',
        description:
            'หน่วงเสียงขึ้นจมูกอย่างชัดเจน 2 จังหวะ เมื่อพบนูนชัดดะฮฺ (نّ) หรือมีมชัดดะฮฺ (مّ)',
        howToTip:
            'เมื่อแตะถึงอักษรนูนหรือมีมที่มีชัดดะฮฺ ( ّ ) ให้กักลมและปล่อยเสียงสั่นเบาๆ ในโพรงจมูกประมาณ 2 จังหวะก่อนปล่อยคำถัดไป',
        letters: 'نّ, مّ',
        lettersNote: 'นูนและมีมที่มีชัดดะฮฺ',
        exampleAr: 'إِنَّ ٱللَّهَ • ثُمَّ',
        exampleTranslit: 'อินนัลลอฮะ • ษุมมะ',
        samples: [
          TajweedSample(
            id: 'ghunnah-1',
            verseKey: '2:20',
            surahLabel: 'อัล-บะเกาะเราะฮฺ 2:20',
            translit: 'อินนัลลอฮะ',
            note: 'นูนชัดดะฮฺ (نّ)',
            audioUrl: _husaryUrl(2, 20),
            startMs: 36200,
            endMs: 38650,
            segments: const [
              TajweedArabicSegment('إِ'),
              TajweedArabicSegment('نَّ', 'ghunnah'),
              TajweedArabicSegment(' ٱللَّهَ'),
            ],
          ),
          TajweedSample(
            id: 'ghunnah-2',
            verseKey: '102:4',
            surahLabel: 'อัต-ตะกาษุร 102:4',
            translit: 'ษุมมะ',
            note: 'มีมชัดดะฮฺ (مّ)',
            audioUrl: _husaryUrl(102, 4),
            startMs: 200,
            endMs: 1490,
            segments: const [
              TajweedArabicSegment('ثُ'),
              TajweedArabicSegment('مَّ', 'ghunnah'),
            ],
          ),
        ],
        color: gColor,
        colorBg: gBg,
        colorBorder: gBorder,
      ),
      TajweedRuleItem(
        id: 'idgham',
        colorGroup: 'green',
        name: 'อิดฆอม (Idgham)',
        nameAr: 'إِدْغَام',
        duration: 'กล้ำเสียง 2 ฮะเราะกะฮฺ (ยกเว้น ل, ر)',
        description:
            'การอ่านกล้ำเสียงนูนสุกูน (นูนตาย) หรือตันวีน เข้าเป็นเนื้อเดียวกับอักษรตัวถัดไปในกลุ่ม "ยัรมะลูน"',
        howToTip:
            'แบ่งเป็น 2 แบบ: กล้ำพร้อมหน่วงเสียงขึ้นจมูกเมื่อพบ (ي ن م و) และกล้ำทันทีโดยไม่หน่วงเสียงขึ้นจมูกเมื่อพบ (ل ر)',
        letters: 'ي, ر, م, ل, و, ن',
        lettersNote: 'ยัรมะลูน (يَرْمَلُونَ)',
        exampleAr: 'مَن يَقُولُ • غَفُورٌ رَّحِيمٌ',
        exampleTranslit: 'มัยยะกูลุ • เฆาะฟูรุรเราะฮีม',
        samples: [
          TajweedSample(
            id: 'idgham-1',
            verseKey: '2:8',
            surahLabel: 'อัล-บะเกาะเราะฮฺ 2:8',
            translit: 'มัยยะกูลุ',
            note: 'มีฆุนนะฮฺ · กล้ำเข้า ي',
            audioUrl: _husaryUrl(2, 8),
            startMs: 3040,
            endMs: 5110,
            segments: const [
              TajweedArabicSegment('مَ'),
              TajweedArabicSegment('ن يَ', 'idgham'),
              TajweedArabicSegment('قُولُ'),
            ],
          ),
          TajweedSample(
            id: 'idgham-2',
            verseKey: '2:173',
            surahLabel: 'อัล-บะเกาะเราะฮฺ 2:173',
            translit: 'เฆาะฟูรุรเราะฮีม',
            note: 'ไม่มีฆุนนะฮฺ · กล้ำเข้า ر',
            audioUrl: _husaryUrl(2, 173),
            startMs: 40530,
            endMs: 44350,
            segments: const [
              TajweedArabicSegment('غَفُو'),
              TajweedArabicSegment('رٌ رَّ', 'silent'),
              TajweedArabicSegment('حِيمٌ'),
            ],
          ),
        ],
        color: gColor,
        colorBg: gBg,
        colorBorder: gBorder,
      ),
      TajweedRuleItem(
        id: 'ikhfa',
        colorGroup: 'green',
        name: 'อิคฟาอ์ (Ikhfa)',
        nameAr: 'الإِخْفَاء',
        duration: 'ซ่อนเสียง 2 ฮะเราะกะฮฺ',
        description:
            'การอ่านอำพรางเสียงนูนสุกูนหรือตันวีนให้อยู่กึ่งกลางระหว่างอิซฮารและอิดฆอม พร้อมหน่วงเสียงขึ้นจมูก 2 จังหวะ',
        howToTip:
            'ห้ามเอาปลายลิ้นแตะเพดานปากตรงตัวนูน แต่ให้จัดตำแหน่งลิ้นเตรียมรับอักษรถัดไป พร้อมส่งเสียงขึ้นจมูก 2 จังหวะ',
        letters: 'ت, ث, ج, د, ذ, ز, س, ش, ص, ض, ط, ظ, ف, ق, ك',
        lettersNote: '15 อักษร',
        exampleAr: 'مِن قَبْلِكَ • أَنفُسَكُمْ',
        exampleTranslit: 'มิงก็อบลิกะ • อันฟุสะกุม',
        samples: [
          TajweedSample(
            id: 'ikhfa-1',
            verseKey: '2:4',
            surahLabel: 'อัล-บะเกาะเราะฮฺ 2:4',
            translit: 'มิงก็อบลิกะ',
            note: 'ข้ามคำ · นูนก่อน ق',
            audioUrl: _husaryUrl(2, 4),
            startMs: 12760,
            endMs: 14790,
            segments: const [
              TajweedArabicSegment('مِ'),
              TajweedArabicSegment('ن قَ', 'ikhfa'),
              TajweedArabicSegment('بْلِكَ'),
            ],
          ),
          TajweedSample(
            id: 'ikhfa-2',
            verseKey: '2:54',
            surahLabel: 'อัล-บะเกาะเราะฮฺ 2:54',
            translit: 'อันฟุสะกุม',
            note: 'ในคำเดียวกัน · นูนก่อน ف',
            audioUrl: _husaryUrl(2, 54),
            startMs: 29460,
            endMs: 33050,
            segments: const [
              TajweedArabicSegment('أَ'),
              TajweedArabicSegment('نفُ', 'ikhfa'),
              TajweedArabicSegment('سَكُمْ'),
            ],
          ),
        ],
        color: gColor,
        colorBg: gBg,
        colorBorder: gBorder,
      ),
      TajweedRuleItem(
        id: 'iqlab',
        colorGroup: 'green',
        name: 'อิกลาบ (Iqlab)',
        nameAr: 'الإِقْلَاب',
        duration: 'แปลงเสียง 2 ฮะเราะกะฮฺ',
        description:
            'การเปลี่ยนเสียงนูนสุกูนหรือตันวีน ให้เป็นเสียงมีม (م) พร้อมหน่วงเสียงขึ้นจมูกเมื่อพบกับอักษรบาอ์ (ب)',
        howToTip:
            'สังเกตอักษรมีมตัวเล็ก (ۢ) เหนือนูนหรือสระซ้อน ให้แตะริมฝีปากเข้าหากันเบาๆ เป็นเสียง "ม" พร้อมหน่วง 2 จังหวะก่อนออกเสียงบาอ์',
        letters: 'ب',
        lettersNote: 'มีมตัวเล็ก ( ۢ ) ก่อนอักษร ب',
        exampleAr: 'مِنۢ بَعْدِ • عَلِيمٌۢ بِذَاتِ',
        exampleTranslit: 'มิมบะอ์ดิ • อะลีมัมบิซาติ',
        samples: [
          TajweedSample(
            id: 'iqlab-1',
            verseKey: '2:27',
            surahLabel: 'อัล-บะเกาะเราะฮฺ 2:27',
            translit: 'มิมบะอ์ดิ',
            note: 'นูนสุกูนก่อน ب',
            audioUrl: _husaryUrl(2, 27),
            startMs: 8370,
            endMs: 10400,
            segments: const [
              TajweedArabicSegment('مِ'),
              TajweedArabicSegment('نۢ بَ', 'iqlab'),
              TajweedArabicSegment('عْدِ'),
            ],
          ),
          TajweedSample(
            id: 'iqlab-2',
            verseKey: '3:119',
            surahLabel: 'อาลิ อิมรอน 3:119',
            translit: 'อะลีมัมบิซาติ',
            note: 'ตันวีนก่อน ب',
            audioUrl: _husaryUrl(3, 119),
            startMs: 60200,
            endMs: 63920,
            segments: const [
              TajweedArabicSegment('عَلِي'),
              TajweedArabicSegment('مٌۢ بِ', 'iqlab'),
              TajweedArabicSegment('ذَاتِ'),
            ],
          ),
        ],
        color: gColor,
        colorBg: gBg,
        colorBorder: gBorder,
      ),
      TajweedRuleItem(
        id: 'qalqalah',
        colorGroup: 'blue',
        name: 'ก็อลเกาะละฮฺ (Qalqalah)',
        nameAr: 'القَلْقَلَة',
        duration: 'เสียงสะท้อน / กระดอน',
        description:
            'การปล่อยให้เสียงสะท้อนกังวานออกมาอย่างชัดเจน เมื่ออักษรก็อลเกาะละฮฺมีสุกูนเดิมหรือเมื่อหยุดอ่านที่อักษรนั้น',
        howToTip:
            'หากอยู่กลางคำ (ศุฆรอ) ให้สะท้อนเสียงพอประมาณ หากเป็นตัวสุดท้ายก่อนหยุดอ่าน (กุบรอ) ให้สะท้อนเสียงชัดและก้องขึ้น',
        letters: 'ق, ط, ب, ج, د',
        lettersNote: 'กุฏบุญัดด์ (قُطْبُ جَدّ)',
        exampleAr: 'يَجْعَلُونَ • ٱلْفَلَقِ',
        exampleTranslit: 'ยัจญ์อะลูน • อัลฟะลัก',
        samples: [
          TajweedSample(
            id: 'qalqalah-1',
            verseKey: '2:19',
            surahLabel: 'อัล-บะเกาะเราะฮฺ 2:19',
            translit: 'ยัจญ์อะลูน',
            note: 'กลางคำ (ก็อลเกาะละฮฺ ศุฆรอ)',
            audioUrl: _husaryUrl(2, 19),
            startMs: 15900,
            endMs: 17460,
            segments: const [
              TajweedArabicSegment('يَ'),
              TajweedArabicSegment('جْ', 'qalqalah'),
              TajweedArabicSegment('عَلُونَ'),
            ],
          ),
          TajweedSample(
            id: 'qalqalah-2',
            verseKey: '113:1',
            surahLabel: 'อัล-ฟะลัก 113:1',
            translit: 'อัลฟะลัก',
            note: 'ท้ายอายะฮฺ (ก็อลเกาะละฮฺ กุบรอ)',
            audioUrl: _husaryUrl(113, 1),
            startMs: 4100,
            endMs: 5330,
            segments: const [
              TajweedArabicSegment('ٱلْفَلَ'),
              TajweedArabicSegment('قِ', 'qalqalah'),
            ],
          ),
        ],
        color: bColor,
        colorBg: bBg,
        colorBorder: bBorder,
      ),
      TajweedRuleItem(
        id: 'madd',
        colorGroup: 'red',
        name: 'มัดด์ (Madd 2–6 Harakat)',
        nameAr: 'المَدّ الطَّبِيعِي / الوَاجِب / اللَّازِم',
        duration: 'ลากยาว 2–6 ฮะเราะกะฮฺ',
        description:
            'การลากเสียงสระยาวตั้งแต่ 2 จังหวะ (มัดด์ฏอบีอี เช่น อะลิฟเล็ก ٰ ), 4–5 จังหวะเมื่อพบเครื่องหมายคลื่น ( ٓ ) ก่อนฮัมซะฮฺ และ 6 จังหวะ (สีแดงเข้ม)',
        howToTip:
            'นับนิ้วช้าๆ สม่ำเสมอตามประเภท: สีแดง (2 ฮะเราะกะฮฺสำหรับ ٰ / 4–5 ฮะเราะกะฮฺเมื่อมี ٓ ) และสีแดงเข้ม (6 ฮะเราะกะฮฺเมื่อตามด้วยชัดดะฮฺหรือสุกูนแท้)',
        letters: 'ـٰ, آ, آ, وٓ, يٓ',
        lettersNote: 'อะลิฟเล็ก ٰ (2) และเครื่องหมายคลื่น ٓ (4–6)',
        exampleAr: 'جَآءَ • ٱلصَّآخَّةُ',
        exampleTranslit: 'ญาาาอะ • อัศศออออคเคาะฮฺ',
        samples: [
          TajweedSample(
            id: 'madd-1',
            verseKey: '110:1',
            surahLabel: 'อัน-นัศร์ 110:1',
            translit: 'ญาาาอะ',
            note: 'สีแดง · ลากยาว 4–5 ฮะเราะกะฮฺ',
            audioUrl: _husaryUrl(110, 1),
            startMs: 1940,
            endMs: 3900,
            segments: const [
              TajweedArabicSegment('جَ'),
              TajweedArabicSegment('آ', 'madda_obligatory'),
              TajweedArabicSegment('ءَ'),
            ],
          ),
          TajweedSample(
            id: 'madd-2',
            verseKey: '80:33',
            surahLabel: 'อะบะสะ 80:33',
            translit: 'อัศศออออคเคาะฮฺ',
            note: 'สีแดงเข้ม · มัดด์ลาซิม 6 ฮะเราะกะฮฺ',
            audioUrl: _husaryUrl(80, 33),
            startMs: 4200,
            endMs: 8350,
            segments: const [
              TajweedArabicSegment('ٱلصَّ'),
              TajweedArabicSegment('آ', 'madda_necessary'),
              TajweedArabicSegment('خَّةُ'),
            ],
          ),
        ],
        color: rColor,
        colorBg: rBg,
        colorBorder: rBorder,
      ),
      TajweedRuleItem(
        id: 'silent',
        colorGroup: 'grey',
        name: 'อักษรที่ไม่ออกเสียง (Silent / Assimilated)',
        nameAr: 'حُرُوف لَا تُلْفَظ',
        duration: 'อ่านข้าม / ไม่ออกเสียง',
        description:
            'ตัวอักษรที่เขียนไว้ตามหลักอักขรวิธี แต่เวลาอ่านต่อเนื่องจะถูกข้ามหรือกลืนเสียงหายไป เช่น ฮัมซะตุลวัศล์ (ٱ) และ ลามชัมซียะฮฺ',
        howToTip:
            'เมื่อเชื่อมคำก่อนหน้า อักษรสีเทาจางจะไม่ถูกออกเสียง ให้เชื่อมจากสระก่อนหน้าตรงไปยังตัวอักษรที่มีชัดดะฮฺหรือสุกูนถัดไปทันที',
        letters: 'ٱ, ل, و۟, ا۟',
        lettersNote: 'ฮัมซะตุลวัศล์, ลามชัมซียะฮฺ, ศิฟรฺมุสตะดีร',
        exampleAr: 'وَٱلشَّمْسِ • ٱلرَّحْمَـٰنِ',
        exampleTranslit: 'วัชชัมสิ • อัรเราะฮฺมานิ',
        samples: [
          TajweedSample(
            id: 'silent-1',
            verseKey: '91:1',
            surahLabel: 'อัช-ชัมส์ 91:1',
            translit: 'วัชชัมสิ',
            note: 'ข้าม ٱ และ ل อ่านเชื่อมเข้า ش',
            audioUrl: _husaryUrl(91, 1),
            startMs: 600,
            endMs: 1660,
            segments: const [
              TajweedArabicSegment('وَ'),
              TajweedArabicSegment('ٱل', 'silent'),
              TajweedArabicSegment('شَّمْسِ'),
            ],
          ),
          TajweedSample(
            id: 'silent-2',
            verseKey: '1:3',
            surahLabel: 'อัล-ฟาติหะฮฺ 1:3',
            translit: 'อัรเราะฮฺมานิ',
            note: 'ลามชัมซียะฮฺ · ไม่ออกเสียง ل',
            audioUrl: _husaryUrl(1, 3),
            startMs: 150,
            endMs: 1400,
            segments: const [
              TajweedArabicSegment('ٱ'),
              TajweedArabicSegment('ل', 'silent'),
              TajweedArabicSegment('رَّحْمَـٰنِ'),
            ],
          ),
        ],
        color: sColor,
        colorBg: sBg,
        colorBorder: sBorder,
      ),
    ];
  }

  @override
  State<TajweedColorGuideSheet> createState() => _TajweedColorGuideSheetState();
}

class _TajweedColorGuideSheetState extends State<TajweedColorGuideSheet> {
  final AudioPlayer _player = AudioPlayer();
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _playerStateSub;
  Timer? _endGuardTimer;

  String _selectedColorGroup = 'all';
  String? _activeSampleId;
  bool _isLoadingAudio = false;
  bool _isPlayingAudio = false;
  String? _errorSampleId;
  int _playSession = 0;

  @override
  void dispose() {
    _positionSub?.cancel();
    _playerStateSub?.cancel();
    _endGuardTimer?.cancel();
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _stopSampleAudio() async {
    _playSession++;
    _positionSub?.cancel();
    _positionSub = null;
    _playerStateSub?.cancel();
    _playerStateSub = null;
    _endGuardTimer?.cancel();
    _endGuardTimer = null;
    try {
      await _player.stop();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _activeSampleId = null;
      _isLoadingAudio = false;
      _isPlayingAudio = false;
    });
  }

  Future<void> _toggleSample(TajweedSample sample) async {
    if (_activeSampleId == sample.id && (_isPlayingAudio || _isLoadingAudio)) {
      await _stopSampleAudio();
      return;
    }

    final session = ++_playSession;
    _positionSub?.cancel();
    _positionSub = null;
    _playerStateSub?.cancel();
    _playerStateSub = null;
    _endGuardTimer?.cancel();
    _endGuardTimer = null;

    setState(() {
      _activeSampleId = sample.id;
      _isLoadingAudio = true;
      _isPlayingAudio = false;
      _errorSampleId = null;
    });

    try {
      await _player.stop();
      await _player.setAudioSource(
        AudioSource.uri(
          Uri.parse(sample.audioUrl),
          tag: MediaItem(
            id: '${sample.audioUrl}#${sample.id}',
            title: sample.id,
            album: 'Tajweed Audio Sample',
          ),
        ),
      );
      if (!mounted || session != _playSession) return;
      await _player.seek(Duration(milliseconds: sample.startMs));
      if (!mounted || session != _playSession) return;

      _positionSub = _player.positionStream.listen((pos) {
        if (session != _playSession) return;
        if (pos.inMilliseconds >= sample.endMs) {
          unawaited(_stopSampleAudio());
        }
      });

      _playerStateSub = _player.playerStateStream.listen((state) {
        if (session != _playSession) return;
        if (state.processingState == ProcessingState.completed) {
          unawaited(_stopSampleAudio());
        }
      });

      final durationMs = (sample.endMs - sample.startMs).clamp(350, 15000);
      _endGuardTimer = Timer(Duration(milliseconds: durationMs + 450), () {
        if (session == _playSession && mounted) {
          unawaited(_stopSampleAudio());
        }
      });

      if (mounted && session == _playSession) {
        setState(() {
          _isLoadingAudio = false;
          _isPlayingAudio = true;
        });
      }
      await _player.play();
    } catch (e) {
      debugPrint('Tajweed sample audio error: $e');
      if (!mounted || session != _playSession) return;
      setState(() {
        _activeSampleId = null;
        _isLoadingAudio = false;
        _isPlayingAudio = false;
        _errorSampleId = sample.id;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    String lang = 'th';
    try {
      lang = context.watch<SettingsProvider>().languageCode;
    } catch (_) {}

    final allRules = TajweedColorGuideSheet.getRules(lang, isDark);
    final filteredRules = _selectedColorGroup == 'all'
        ? allRules
        : allRules.where((r) => r.colorGroup == _selectedColorGroup).toList();

    final title = switch (lang) {
      'en' => 'Tajweed Color Rules Guide',
      'ms' => 'Panduan Kod Warna Tajwid',
      _ => 'คู่มือสีกฎตัจญ์วีด',
    };
    final subtitle = switch (lang) {
      'en' =>
        'Identify each color in the Mushaf and listen to real Qari phrase examples.',
      'ms' =>
        'Kenali kod warna pada huruf Al-Quran dan dengar contoh bacaan sebenar.',
      _ =>
        'สังเกตสีบนตัวอักษรอาหรับพร้อมฟังเสียงอ่านตัวอย่างเพื่อฝึกออกเสียงอย่างถูกต้อง',
    };
    final reciterBadge = switch (lang) {
      'en' => 'Audio examples: Sheikh Al-Husary',
      'ms' => 'Contoh bacaan: Syeikh Al-Husary',
      _ => 'เสียงตัวอย่าง: เชค มะฮ์มูด เคาะลีล อัลฮุศอรี',
    };
    final allLabel = switch (lang) {
      'en' => 'All',
      'ms' => 'Semua',
      _ => 'ทั้งหมด',
    };
    final filters = [
      (
        group: 'green',
        color: TajweedPalette.getColor('ghunnah', isDark: isDark)!,
        label: switch (lang) {
          'en' => 'Green · Nasal (4)',
          'ms' => 'Hijau · Dengung (4)',
          _ => 'สีเขียว · หน่วงเสียง (4)',
        },
      ),
      (
        group: 'blue',
        color: TajweedPalette.getColor('qalqalah', isDark: isDark)!,
        label: switch (lang) {
          'en' => 'Blue · Qalqalah',
          'ms' => 'Biru · Qalqalah',
          _ => 'สีน้ำเงิน · ก็อลเกาะละฮฺ',
        },
      ),
      (
        group: 'red',
        color: TajweedPalette.getColor('madda_obligatory', isDark: isDark)!,
        label: switch (lang) {
          'en' => 'Red · Madd 2–6',
          'ms' => 'Merah · Mad 2–6',
          _ => 'สีแดง · มัดด์ 2–6',
        },
      ),
      (
        group: 'grey',
        color: TajweedPalette.getColor('silent', isDark: isDark)!,
        label: switch (lang) {
          'en' => 'Grey · Silent',
          'ms' => 'Kelabu · Senyap',
          _ => 'สีเทา · ไม่ออกเสียง',
        },
      ),
    ];

    final howToLabel = switch (lang) {
      'en' => 'How to Recite',
      'ms' => 'Cara Bacaan',
      _ => 'วิธีอ่านและจุดสังเกต',
    };
    final lettersLabel = switch (lang) {
      'en' => 'Applicable Letters',
      'ms' => 'Huruf Terlibat',
      _ => 'อักษรที่เกี่ยวข้อง',
    };
    final examplesLabel = switch (lang) {
      'en' => 'Audio Examples',
      'ms' => 'Contoh Audio',
      _ => 'ตัวอย่างเสียงอ่าน',
    };
    final playLabel = switch (lang) {
      'en' => 'Listen',
      'ms' => 'Dengar',
      _ => 'ฟังเสียง',
    };
    final stopLabel = switch (lang) {
      'en' => 'Playing',
      'ms' => 'Sedang Main',
      _ => 'กำลังเล่น',
    };
    final audioErrorLabel = switch (lang) {
      'en' => 'Unable to load audio clip right now',
      'ms' => 'Audio tidak dapat dimuatkan buat sementara',
      _ => 'ไม่สามารถโหลดไฟล์เสียงได้ชั่วคราว',
    };
    final gotItLabel = switch (lang) {
      'en' => 'Got it',
      'ms' => 'Faham',
      _ => 'เข้าใจแล้ว',
    };

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      padding: EdgeInsets.fromLTRB(
        18,
        10,
        18,
        MediaQuery.of(context).viewInsets.bottom + 18,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.notoSansThai(
                        color: widget.colors.textStrong,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: GoogleFonts.notoSansThai(
                        color: widget.colors.foreground,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: widget.colors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(color: widget.colors.borderSoft),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.volume_up_rounded,
                            size: 14,
                            color: widget.colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              reciterBadge,
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: widget.colors.textStrong,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  unawaited(_stopSampleAudio());
                  Navigator.pop(context);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 4-color filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterChipItem(
                  label: allLabel,
                  isSelected: _selectedColorGroup == 'all',
                  dotColor: null,
                  colors: widget.colors,
                  onTap: () => setState(() => _selectedColorGroup = 'all'),
                ),
                const SizedBox(width: 8),
                ...filters.map(
                  (f) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _FilterChipItem(
                      label: f.label,
                      isSelected: _selectedColorGroup == f.group,
                      dotColor: f.color,
                      colors: widget.colors,
                      onTap: () => setState(() => _selectedColorGroup = f.group),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: filteredRules.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final r = filteredRules[index];
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: r.colorBg,
                    borderRadius: BorderRadius.circular(AppTheme.radius),
                    border: Border.all(color: r.colorBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: r.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              r.name,
                              style: GoogleFonts.notoSansThai(
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                                color: r.color,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            r.nameAr,
                            textDirection: TextDirection.rtl,
                            style: TextStyle(
                              fontFamily: 'Tajweed',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: widget.colors.textStrong,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: widget.colors.surface.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                          border: Border.all(color: widget.colors.borderSoft),
                        ),
                        child: Text(
                          r.duration,
                          style: GoogleFonts.notoSansThai(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: widget.colors.textStrong,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        r.description,
                        style: GoogleFonts.notoSansThai(
                          fontSize: 12.5,
                          color: widget.colors.textStrong,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: widget.colors.surface.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                          border: Border.all(
                            color: widget.colors.borderSoft.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              howToLabel,
                              style: GoogleFonts.notoSansThai(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: widget.colors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              r.howToTip,
                              style: GoogleFonts.notoSansThai(
                                fontSize: 12,
                                color: widget.colors.foreground,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '$lettersLabel:',
                            style: GoogleFonts.notoSansThai(
                              fontWeight: FontWeight.w600,
                              fontSize: 11.5,
                              color: widget.colors.textMuted,
                            ),
                          ),
                          Text(
                            r.letters,
                            textDirection: TextDirection.rtl,
                            style: TextStyle(
                              fontFamily: 'Tajweed',
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: widget.colors.textStrong,
                            ),
                          ),
                          Text(
                            '(${r.lettersNote})',
                            style: GoogleFonts.notoSansThai(
                              fontSize: 11,
                              color: widget.colors.textMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        examplesLabel,
                        style: GoogleFonts.notoSansThai(
                          fontWeight: FontWeight.w600,
                          fontSize: 11.5,
                          color: widget.colors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ...r.samples.map((sample) {
                        final isCurrent = _activeSampleId == sample.id;
                        final isPlaying = isCurrent && _isPlayingAudio;
                        final isLoading = isCurrent && _isLoadingAudio;
                        final isError = _errorSampleId == sample.id;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: widget.colors.surface,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusSm,
                              ),
                              border: Border.all(
                                color: isPlaying
                                    ? r.color
                                    : widget.colors.borderSoft,
                                width: isPlaying ? 1.5 : 1.0,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          RichText(
                                            textDirection: TextDirection.rtl,
                                            text: TextSpan(
                                              children: sample.segments.map((
                                                seg,
                                              ) {
                                                final segColor =
                                                    seg.tajweedClass != null
                                                    ? TajweedPalette.getColor(
                                                        seg.tajweedClass!,
                                                        isDark: isDark,
                                                      )
                                                    : null;
                                                return TextSpan(
                                                  text: seg.text,
                                                  style: TextStyle(
                                                    fontFamily: 'Tajweed',
                                                    fontSize: 21,
                                                    height: 1.5,
                                                    color:
                                                        segColor ??
                                                        widget
                                                            .colors
                                                            .textStrong,
                                                  ),
                                                );
                                              }).toList(),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${sample.translit} · ${sample.surahLabel}',
                                            style: GoogleFonts.notoSansThai(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: widget.colors.foreground,
                                            ),
                                          ),
                                          Text(
                                            sample.note,
                                            style: GoogleFonts.notoSansThai(
                                              fontSize: 11,
                                              color: widget.colors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () => _toggleSample(sample),
                                      borderRadius: BorderRadius.circular(
                                        AppTheme.radiusSm,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isPlaying
                                              ? r.color
                                              : widget.colors.surfaceMuted,
                                          borderRadius: BorderRadius.circular(
                                            AppTheme.radiusSm,
                                          ),
                                          border: Border.all(
                                            color: isPlaying
                                                ? r.color
                                                : widget.colors.borderSoft,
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
                                                  color: widget.colors.primary,
                                                ),
                                              )
                                            else
                                              Icon(
                                                isPlaying
                                                    ? Icons.stop_rounded
                                                    : Icons.play_arrow_rounded,
                                                size: 16,
                                                color: isPlaying
                                                    ? Colors.white
                                                    : widget.colors.primary,
                                              ),
                                            const SizedBox(width: 4),
                                            Text(
                                              isPlaying ? stopLabel : playLabel,
                                              style: GoogleFonts.notoSansThai(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: isPlaying
                                                    ? Colors.white
                                                    : widget.colors.textStrong,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (isError) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    audioErrorLabel,
                                    style: GoogleFonts.notoSansThai(
                                      fontSize: 11,
                                      color: widget.colors.danger,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          ElevatedButton(
            onPressed: () {
              unawaited(_stopSampleAudio());
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: widget.colors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radius),
              ),
            ),
            child: Text(
              gotItLabel,
              style: GoogleFonts.notoSansThai(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Color? dotColor;
  final AppThemeColors colors;
  final VoidCallback onTap;

  const _FilterChipItem({
    required this.label,
    required this.isSelected,
    required this.dotColor,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? colors.primary.withValues(alpha: 0.12)
              : colors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? colors.primary : colors.borderSoft,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: GoogleFonts.notoSansThai(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isSelected ? colors.primary : colors.textStrong,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
