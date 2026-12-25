import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thai_quran_app/data/medina_mushaf_pages.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';
import 'package:thai_quran_app/screens/mushaf_reader_screen.dart';
import 'package:thai_quran_app/services/background_download_service.dart';
import 'package:thai_quran_app/services/mushaf_offline_download_manager.dart';
import 'package:thai_quran_app/theme/app_theme.dart';
import 'package:thai_quran_app/widgets/tajweed_color_guide_sheet.dart';

void main() {
  group('Medina V2/V4 page mapper and canonical 1405H goal mapping', () {
    test('covers all 604 pages and 6,236 contiguous verses for V2/V4', () {
      expect(medinaV2PageStarts.length, 604);
      var totalVerses = 0;
      for (var page = 1; page <= 604; page++) {
        final data = getMedinaMushafPageData(page, mushafId: 19);
        expect(data, isNotEmpty, reason: 'Page $page should not be empty');
        for (final item in data) {
          totalVerses += (item['end']! - item['start']! + 1);
        }
      }
      expect(totalVerses, 6236);
    });

    test('accurately maps shifted Juz Amma Surah start pages in V2/V4', () {
      // 1405H (V1) vs 1422H/1439H+ (V2/V4) shifted starts
      expect(getMedinaMushafStartPageForSurah(87, mushafId: 2), 591);
      expect(getMedinaMushafStartPageForSurah(87, mushafId: 19), 591);
      expect(getMedinaMushafPageNumber(87, 1, mushafId: 1), 591);

      expect(getMedinaMushafStartPageForSurah(88, mushafId: 2), 592);
      expect(getMedinaMushafStartPageForSurah(88, mushafId: 19), 592);

      // Surah 88 ends on p592 in V1 vs p593 in V2/V4; Surah 94 ends on p596 in V1 vs p597 in V2/V4
      expect(getMedinaMushafStartPageForSurah(88, mushafId: 2), 592);
      expect(getMedinaMushafEndPageForSurah(88, mushafId: 2), 592);
      expect(getMedinaMushafEndPageForSurah(88, mushafId: 19), 593);

      expect(getMedinaMushafStartPageForSurah(94, mushafId: 2), 596);
      expect(getMedinaMushafEndPageForSurah(94, mushafId: 2), 596);
      expect(getMedinaMushafEndPageForSurah(94, mushafId: 19), 597);

      // Surah 80:41 is on p585 in V1 vs p586 in V2/V4; 84:25 is on p589 in V1 vs p590 in V2/V4
      expect(getMedinaMushafPageNumber(80, 41, mushafId: 2), 585);
      expect(getMedinaMushafPageNumber(80, 41, mushafId: 19), 586);
      expect(getMedinaMushafPageNumber(80, 42, mushafId: 19), 586);
      expect(getMedinaMushafPageNumber(81, 1, mushafId: 19), 586);

      expect(getMedinaMushafPageNumber(84, 25, mushafId: 2), 589);
      expect(getMedinaMushafPageNumber(84, 25, mushafId: 19), 590);
      expect(getMedinaMushafPageNumber(85, 1, mushafId: 19), 590);
    });

    test('resolveMushafGoalDisplayRange and roundtrip preserve canonical 1405H goals', () {
      // Standard goal 1..10 is identical across V1/V2/V4
      expect(
        resolveMushafGoalDisplayRange(1, 10, activeMushafId: 19),
        (startPage: 1, targetPage: 10),
      );
      expect(
        mapDisplayGoalPageToCanonical(5, 1, 10, activeMushafId: 19),
        5,
      );

      // Canonical 595..596 covers 91:1..94:8 -> spans p595..p597 in V2/V4
      final rangeV4 = resolveMushafGoalDisplayRange(595, 596, activeMushafId: 19);
      expect(rangeV4.startPage, 595);
      expect(rangeV4.targetPage, 597);
      expect(
        mapDisplayGoalPageToCanonical(rangeV4.targetPage, 595, 596, activeMushafId: 19),
        596,
      );
      expect(
        mapCanonicalGoalPageToDisplay(596, 595, 596, activeMushafId: 19),
        596,
      );
    });

    test('exposes visible 5 Mushaf editions ordered with 1405 first and IndoPak 15-Line', () {
      expect(visibleMushafTypeIds, {2, 1, 19, 21, 6});
      expect(visibleMushafTypes.map((m) => m.id).toList(), [2, 1, 19, 21, 6]);
      expect(mushafTypeById(1).name, 'Mushaf Al Madinah (1422H)');
      expect(mushafTypeById(19).name, 'Mushaf Al Madinah (1439H+)');
      expect(mushafTypeById(6).name, 'IndoPak 15-Line (Majeedi)');
      expect(mushafTypeById(6).pageCount, 610);
    });
  });

  group('Unified 4-color TajweedPalette and Color Guide', () {
    test('returns unified brightened 4-color palette matching Web', () {
      // Green nasal group
      for (final tag in ['ghunnah', 'idgham', 'idgham_ghunnah', 'ikhfa', 'iqlab']) {
        expect(TajweedPalette.getColor(tag, isDark: false), const Color(0xFF2B8A3E));
        expect(TajweedPalette.getColor(tag, isDark: true), const Color(0xFF7EE07E));
      }
      // Blue Qalqalah
      expect(TajweedPalette.getColor('qalqalah', isDark: false), const Color(0xFF3B66A8));
      expect(TajweedPalette.getColor('qalaqah', isDark: true), const Color(0xFF8CB4F0));
      // Red Madd 2-5 + Deep Crimson Madd 6
      expect(TajweedPalette.getColor('madda_obligatory', isDark: false), const Color(0xFFC93B3B));
      expect(TajweedPalette.getColor('madda_obligatory', isDark: true), const Color(0xFFF27D7D));
      expect(TajweedPalette.getColor('madda_necessary', isDark: false), const Color(0xFFA11D2D));
      expect(TajweedPalette.getColor('madda_necessary', isDark: true), const Color(0xFFFF9494));
      // Grey Silent / Idgham wo Ghunnah
      for (final tag in ['silent', 'ham_wasl', 'laam_shamsiyah', 'idgham_wo_ghunnah']) {
        expect(TajweedPalette.getColor(tag, isDark: false), const Color(0xFF9E988E));
        expect(TajweedPalette.getColor(tag, isDark: true), const Color(0xFFA8A49A));
      }
    });

    test('TajweedColorGuideSheet provides 7 rules with Al-Husary sample audio in th/en/ms', () {
      for (final lang in ['th', 'en', 'ms']) {
        final rules = TajweedColorGuideSheet.getRules(lang, false);
        expect(rules.length, 7);
        for (final rule in rules) {
          expect(rule.samples.length, 2, reason: '${rule.id} ($lang) should have 2 samples');
          for (final sample in rule.samples) {
            expect(sample.startMs, lessThan(sample.endMs));
            expect(sample.audioUrl, contains('Husary_64kbps/'));
            expect(sample.segments, isNotEmpty);
          }
        }
      }
    });
  });

  group('DynamicFontLoader SFNT color table stripping & V4 monochrome unification', () {
    Uint8List buildSyntheticSfnt(List<({int tag, Uint8List payload})> tables) {
      final sorted = [...tables]..sort((a, b) => a.tag.compareTo(b.tag));
      final n = sorted.length;
      final maxPow2 = 1 << (n.bitLength - 1);
      final searchRange = maxPow2 * 16;
      final entrySelector = maxPow2.bitLength - 1;
      final rangeShift = n * 16 - searchRange;

      final headerSize = 12 + n * 16;
      var totalSize = headerSize;
      for (final t in sorted) {
        totalSize += (t.payload.length + 3) & ~3;
      }

      final out = Uint8List(totalSize);
      final view = ByteData.sublistView(out);
      view.setUint32(0, 0x00010000, Endian.big);
      view.setUint16(4, n, Endian.big);
      view.setUint16(6, searchRange, Endian.big);
      view.setUint16(8, entrySelector, Endian.big);
      view.setUint16(10, rangeShift, Endian.big);

      var writeOffset = headerSize;
      int? headOffset;
      for (var i = 0; i < n; i++) {
        final t = sorted[i];
        out.setRange(writeOffset, writeOffset + t.payload.length, t.payload);
        if (t.tag == 0x68656164 && t.payload.length >= 12) {
          headOffset = writeOffset;
          view.setUint32(writeOffset + 8, 0, Endian.big);
        }
        final paddedLen = (t.payload.length + 3) & ~3;
        var sum = 0;
        for (var p = 0; p < paddedLen; p += 4) {
          sum = (sum + view.getUint32(writeOffset + p, Endian.big)) & 0xFFFFFFFF;
        }
        final rec = 12 + i * 16;
        view.setUint32(rec, t.tag, Endian.big);
        view.setUint32(rec + 4, sum, Endian.big);
        view.setUint32(rec + 8, writeOffset, Endian.big);
        view.setUint32(rec + 12, t.payload.length, Endian.big);
        writeOffset += paddedLen;
      }

      if (headOffset != null) {
        var totalSum = 0;
        for (var p = 0; p < totalSize; p += 4) {
          totalSum = (totalSum + view.getUint32(p, Endian.big)) & 0xFFFFFFFF;
        }
        view.setUint32(
          headOffset + 8,
          (0xB1B0AFBA - totalSum) & 0xFFFFFFFF,
          Endian.big,
        );
      }
      return out;
    }

    test('stripColorFontTables removes COLR/CPAL, preserves head/glyf, and fixes checksum', () {
      const tagColr = 0x434F4C52;
      const tagCpal = 0x4350414C;
      const tagGlyf = 0x676C7966;
      const tagHead = 0x68656164;

      final headPayload = Uint8List(54)..[0] = 1..[53] = 7;
      final glyfPayload = Uint8List.fromList([0x01, 0x02, 0x03, 0x04, 0x05]);
      final colrPayload = Uint8List.fromList([0x00, 0x00, 0xAA, 0xBB]);
      final cpalPayload = Uint8List.fromList([0x00, 0x00, 0xCC, 0xDD]);

      final colorFont = buildSyntheticSfnt([
        (tag: tagColr, payload: colrPayload),
        (tag: tagCpal, payload: cpalPayload),
        (tag: tagGlyf, payload: glyfPayload),
        (tag: tagHead, payload: headPayload),
      ]);

      final stripped = DynamicFontLoader.stripColorFontTables(colorFont);
      final view = ByteData.sublistView(stripped);

      expect(view.getUint32(0, Endian.big), 0x00010000);
      expect(view.getUint16(4, Endian.big), 2);
      expect(view.getUint16(6, Endian.big), 32); // searchRange for n=2
      expect(view.getUint16(8, Endian.big), 1); // entrySelector for n=2
      expect(view.getUint16(10, Endian.big), 0); // rangeShift for n=2

      final tags = <int>[];
      var glyfOutOffset = 0;
      var glyfOutLen = 0;
      for (var i = 0; i < 2; i++) {
        final rec = 12 + i * 16;
        final tag = view.getUint32(rec, Endian.big);
        tags.add(tag);
        if (tag == tagGlyf) {
          glyfOutOffset = view.getUint32(rec + 8, Endian.big);
          glyfOutLen = view.getUint32(rec + 12, Endian.big);
        }
      }
      expect(tags, [tagGlyf, tagHead]);
      expect(glyfOutLen, glyfPayload.length);
      expect(
        stripped.sublist(glyfOutOffset, glyfOutOffset + glyfOutLen),
        glyfPayload,
      );

      // Whole-file 32-bit big-endian sum must equal 0xB1B0AFBA.
      var totalSum = 0;
      for (var p = 0; p < stripped.length; p += 4) {
        totalSum = (totalSum + view.getUint32(p, Endian.big)) & 0xFFFFFFFF;
      }
      expect(totalSum, 0xB1B0AFBA);
    });

    test('stripColorFontTables returns non-color TTFs untouched', () {
      const tagGlyf = 0x676C7966;
      const tagHead = 0x68656164;

      final monoFont = buildSyntheticSfnt([
        (tag: tagGlyf, payload: Uint8List.fromList([1, 2, 3, 4])),
        (tag: tagHead, payload: Uint8List(54)),
      ]);

      final result = DynamicFontLoader.stripColorFontTables(monoFont);
      expect(identical(result, monoFont), isTrue);
    });

    test('QuranFoundationRepository maps 1439H+ (mushafId=19) to 4 CPAL family names and single p{N}-v4.ttf disk file', () {
      final repo = QuranFoundationRepository();
      expect(
        repo.getFontFamily(19, 2, isDark: false, v4Tajweed: false),
        'p2-v4-plain-light',
      );
      expect(
        repo.getFontFamily(19, 2, isDark: true, v4Tajweed: false),
        'p2-v4-plain-dark',
      );
      expect(
        repo.getFontFamily(19, 2, isDark: false, v4Tajweed: true),
        'p2-v4-tajweed-light',
      );
      expect(
        repo.getFontFamily(19, 2, isDark: true, v4Tajweed: true),
        'p2-v4-tajweed-dark',
      );
      expect(repo.getDiskFontFileName(19, 2), 'p2-v4.ttf');
      expect(
        repo.getFontUrl(19, 2, isDark: false),
        'https://cdn.quran-th.com/fonts/qcf_v4_plain_light/p2.ttf',
      );
      expect(
        repo.getFontUrl(19, 2, isDark: true),
        'https://cdn.quran-th.com/fonts/qcf_v4_plain_light/p2.ttf',
      );
    });

    test('patchCpalPalette0 patches 16 BGRA entries, updates CPAL checksum, and keeps whole-file checksum 0xB1B0AFBA', () {
      const tagColr = 0x434F4C52;
      const tagCpal = 0x4350414C;
      const tagGlyf = 0x676C7966;
      const tagHead = 0x68656164;

      // CPAL v0 header (12B) + 1 palette index (2B) + 16 BGRA color records (64B) = 78B
      // Wait: CPAL header = version(2) + numPaletteEntries(2) + numPalettes(2) + numColorRecords(2) + offsetFirstColorRecord(4) + paletteEntryIndex(2*numPalettes)
      final cpalPayload = Uint8List(14 + 16 * 4);
      final cpalView = ByteData.sublistView(cpalPayload);
      cpalView.setUint16(0, 0, Endian.big); // version 0
      cpalView.setUint16(2, 16, Endian.big); // numPaletteEntries
      cpalView.setUint16(4, 1, Endian.big); // numPalettes
      cpalView.setUint16(6, 16, Endian.big); // numColorRecords
      cpalView.setUint32(8, 14, Endian.big); // firstColorRecordOffset
      cpalView.setUint16(12, 0, Endian.big); // palette[0] start index = 0

      final font = buildSyntheticSfnt([
        (tag: tagColr, payload: Uint8List.fromList([0, 0, 0, 1])),
        (tag: tagCpal, payload: cpalPayload),
        (tag: tagGlyf, payload: Uint8List.fromList([1, 2, 3, 4])),
        (tag: tagHead, payload: Uint8List(54)),
      ]);

      final patched = DynamicFontLoader.patchCpalPalette0(
        font,
        DynamicFontLoader.v4TajweedLightPalette,
      );
      expect(identical(patched, font), isFalse);

      final outView = ByteData.sublistView(patched);
      final numTables = outView.getUint16(4, Endian.big);
      int? cpalRecOffset;
      int cpalOffset = 0;
      int cpalLength = 0;
      for (var i = 0; i < numTables; i++) {
        final rec = 12 + i * 16;
        if (outView.getUint32(rec, Endian.big) == tagCpal) {
          cpalRecOffset = rec;
          cpalOffset = outView.getUint32(rec + 8, Endian.big);
          cpalLength = outView.getUint32(rec + 12, Endian.big);
        }
      }
      expect(cpalRecOffset, isNotNull);

      final firstColorRecordOffset = outView.getUint32(
        cpalOffset + 8,
        Endian.big,
      );
      final recordsStart = cpalOffset + firstColorRecordOffset;
      for (var i = 0; i < 16; i++) {
        final expectedArgb = DynamicFontLoader.v4TajweedLightPalette[i];
        final p = recordsStart + i * 4;
        expect(patched[p], expectedArgb & 0xFF); // B
        expect(patched[p + 1], (expectedArgb >> 8) & 0xFF); // G
        expect(patched[p + 2], (expectedArgb >> 16) & 0xFF); // R
        expect(patched[p + 3], (expectedArgb >> 24) & 0xFF); // A
      }

      // Verify CPAL directory checksum
      var expectedCpalSum = 0;
      final fullWords = cpalLength & ~3;
      for (var pos = 0; pos < fullWords; pos += 4) {
        expectedCpalSum =
            (expectedCpalSum + outView.getUint32(cpalOffset + pos, Endian.big)) &
            0xFFFFFFFF;
      }
      final rem = cpalLength - fullWords;
      if (rem > 0) {
        var tail = 0;
        for (var k = 0; k < rem; k++) {
          tail |= patched[cpalOffset + fullWords + k] << (24 - k * 8);
        }
        expectedCpalSum = (expectedCpalSum + tail) & 0xFFFFFFFF;
      }
      expect(outView.getUint32(cpalRecOffset! + 4, Endian.big), expectedCpalSum);

      // Verify whole-file checksum equals 0xB1B0AFBA
      var totalSum = 0;
      for (var pos = 0; pos < patched.length; pos += 4) {
        totalSum = (totalSum + outView.getUint32(pos, Endian.big)) & 0xFFFFFFFF;
      }
      expect(totalSum, 0xB1B0AFBA);
    });

    test('loadFont completes without cyclic whenComplete deadlock, deduplicates concurrent calls, and caches result', () async {
      final tempDir = await Directory.systemTemp.createTemp('font_loader_test_');
      addTearDown(() async {
        DynamicFontLoader.resetForTest();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final fontsDir = Directory('${tempDir.path}/fonts');
      await fontsDir.create(recursive: true);
      final fontFile = File('${fontsDir.path}/test_p1.ttf');
      final fontBytes = buildSyntheticSfnt([
        (tag: 0x676C7966, payload: Uint8List(600)),
        (tag: 0x68656164, payload: Uint8List(54)),
      ]);
      await fontFile.writeAsBytes(fontBytes);

      var registerCalls = 0;
      DynamicFontLoader.resetForTest();
      DynamicFontLoader.supportDirOverride = () async => tempDir;
      DynamicFontLoader.registerFontOverride = (fontFamily, fontData) async {
        registerCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 30));
      };

      // Two concurrent calls share the in-flight future and resolve promptly (< 2s)
      final f1 = DynamicFontLoader.loadFont(
        fontFamily: 'test_p1',
        url: 'https://example.com/test_p1.ttf',
      );
      final f2 = DynamicFontLoader.loadFont(
        fontFamily: 'test_p1',
        url: 'https://example.com/test_p1.ttf',
      );
      final results = await Future.wait([f1, f2]).timeout(
        const Duration(seconds: 2),
      );

      expect(results, [true, true]);
      expect(registerCalls, 1);
      expect(DynamicFontLoader.isFontLoaded('test_p1'), isTrue);
      expect(DynamicFontLoader.lastFontStage('test_p1'), 'disk:done');

      // Third call hits _loadedFonts synchronously without calling registerFontOverride again
      final third = await DynamicFontLoader.loadFont(
        fontFamily: 'test_p1',
        url: 'https://example.com/test_p1.ttf',
      ).timeout(const Duration(seconds: 1));
      expect(third, isTrue);
      expect(registerCalls, 1);
    });
  });

  group('MushafOfflineDownloadManager', () {
    tearDown(debugResetDownloadNotificationsForTest);

    test('tracks progress, blocks duplicate concurrent downloads, and cleans up on finish/delete', () async {
      final events = <DownloadNotificationEvent>[];
      debugSkipPlatformNotificationPlugin = true;
      debugDownloadNotificationObserver = events.add;

      final repo = _FakeOfflineRepository();
      final manager = MushafOfflineDownloadManager.forTest();

      await manager.refreshCounts(repo);
      expect(manager.hasLoadedCounts, isTrue);
      expect(manager.counts, {1: 0, 19: 0, 6: 0});

      final firstFuture = manager.startDownload(
        repo: repo,
        mushafId: 19,
        isThai: true,
      );
      expect(manager.isDownloading, isTrue);
      expect(manager.activeMushafId, 19);

      // Duplicate download while active must be ignored.
      await manager.startDownload(repo: repo, mushafId: 1);
      expect(repo.startedDownloads, [19]);

      repo.emitProgress(120, 604);
      expect(manager.completed, 120);
      expect(manager.counts[19], 120);

      repo.finishDownload(604);
      await firstFuture;

      expect(manager.isDownloading, isFalse);
      expect(manager.activeMushafId, isNull);
      expect(manager.counts[19], 604);

      expect(
        events.every((e) => e.id == mushafDownloadNotificationId),
        isTrue,
      );
      expect(
        events.any(
          (e) =>
              e.kind == DownloadNotificationKind.progress && e.progress == 120,
        ),
        isTrue,
      );
      expect(events.last.kind, DownloadNotificationKind.complete);
      expect(events.last.body, 'ดาวน์โหลดมุศหัฟครบ 604 หน้าแล้ว');

      await manager.deleteOfflineMushaf(repo, 19);
      expect(manager.counts[19], 0);
      expect(repo.deletedIds, [19]);
    });

    test('cancelling Mushaf download dismisses notification cleanly', () async {
      final events = <DownloadNotificationEvent>[];
      debugSkipPlatformNotificationPlugin = true;
      debugDownloadNotificationObserver = events.add;

      final repo = _FakeOfflineRepository();
      final manager = MushafOfflineDownloadManager.forTest();

      final future = manager.startDownload(
        repo: repo,
        mushafId: 1,
        isThai: false,
      );
      await Future<void>.delayed(Duration.zero);

      repo.emitProgress(30, 604);
      manager.cancelDownload();
      expect(manager.isCancelling, isTrue);

      repo.finishDownload(30);
      await future;

      expect(manager.isDownloading, isFalse);
      expect(events.last.kind, DownloadNotificationKind.cancelled);
      expect(events.last.id, mushafDownloadNotificationId);
    });
  });

  group('MushafReadingProvider v4Tajweed & MushafLine custom backdrop highlighting', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      try {
        await Supabase.initialize(
          url: 'https://example.supabase.co',
          publishableKey: 'test-anon-key',
          authOptions: const FlutterAuthClientOptions(
            localStorage: EmptyLocalStorage(),
          ),
        );
      } catch (_) {}
    });

    test('MushafReadingProvider.setV4TajweedEnabled toggles and persists to SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = MushafReadingProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(provider.v4TajweedEnabled, isFalse);

      await provider.setV4TajweedEnabled(true);
      expect(provider.v4TajweedEnabled, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('mushaf_v4_tajweed_enabled'), isTrue);

      final reloaded = MushafReadingProvider();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reloaded.v4TajweedEnabled, isTrue);
    });

    testWidgets('MushafLine renders highlighted verse via merged _MushafHighlightBackdrop without TextSpan.backgroundColor', (tester) async {
      final words = [
        MushafWord(
          text: 'بِسْمِ',
          verseKey: '1:1',
          lineNumber: 3,
          position: 1,
          tajweedParts: const [MushafTajweedPart(text: 'بِسْمِ', className: '')],
        ),
        MushafWord(
          text: 'اللَّهِ',
          verseKey: '1:1',
          lineNumber: 3,
          position: 2,
          tajweedParts: const [
            MushafTajweedPart(text: 'اللَّهِ', className: 'madda_normal'),
          ],
        ),
        MushafWord(
          text: 'الْحَمْدُ',
          verseKey: '1:2',
          lineNumber: 3,
          position: 3,
          tajweedParts: const [MushafTajweedPart(text: 'الْحَمْدُ', className: '')],
        ),
      ];

      for (final entry in <(int mushafId, double topOutset, double bottomOutset)>[
        (2, 5.0, 4.5),
        (19, 0.0, 0.0),
        (21, 5.5, 4.5),
      ]) {
        final (mushafId, expectedTop, expectedBottom) = entry;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.light(),
            home: Scaffold(
              body: MushafLine(
                line: words,
                fontFamily: 'UthmanicHafs',
                mushafId: mushafId,
                pageNumber: 3,
                lineWidth: 380,
                lineHeight: mushafId == 19 ? 1.90 : 1.35,
                lineVerticalPadding: mushafId == 19 ? 3.0 : 7.5,
                wordPadding: 0,
                verseEndWords: const {},
                surahStartsByLine: const {},
                highlightedVerseKey: '1:1',
                onVerseTap: (_) {},
                onVerseLongPressStart: (_) {},
                onVerseLongPress: (_) {},
              ),
            ),
          ),
        );

        final backdropFinder = find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_MushafHighlightBackdrop',
        );
        expect(backdropFinder, findsOneWidget, reason: 'mushafId=$mushafId');

        final dynamic renderBackdrop = tester.renderObject(backdropFinder);
        expect(renderBackdrop.debugRunCount, 1, reason: 'mushafId=$mushafId');
        expect(renderBackdrop.debugTopOutset, expectedTop);
        expect(renderBackdrop.debugBottomOutset, expectedBottom);

        // Verify NO TextSpan anywhere uses style.backgroundColor
        final richTexts = tester.widgetList<RichText>(find.byType(RichText));
        expect(richTexts, isNotEmpty);
        for (final rt in richTexts) {
          rt.text.visitChildren((span) {
            if (span is TextSpan) {
              expect(
                span.style?.backgroundColor,
                isNull,
                reason: 'mushafId=$mushafId should not use TextSpan.backgroundColor',
              );
            }
            return true;
          });
        }
      }
    });
  });
}

class _FakeOfflineRepository extends QuranFoundationRepository {
  final Map<int, int> _diskCounts = {1: 0, 19: 0};
  final List<int> startedDownloads = [];
  final List<int> deletedIds = [];
  Completer<void>? _activeCompleter;
  void Function(int, int)? _onProgress;
  int? _activeMushafId;

  @override
  Future<int> countOfflinePages({
    required int mushafId,
    bool isDark = false,
  }) async {
    return _diskCounts[mushafId] ?? 0;
  }

  @override
  Future<({int completed, int failed})> downloadFullMushaf({
    required int mushafId,
    bool isDark = false,
    void Function(int completed, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    startedDownloads.add(mushafId);
    _activeMushafId = mushafId;
    _onProgress = onProgress;
    _activeCompleter = Completer<void>();
    await _activeCompleter!.future;
    return (completed: _diskCounts[mushafId] ?? 0, failed: 0);
  }

  void emitProgress(int done, int total) {
    _onProgress?.call(done, total);
  }

  void finishDownload(int finalCount) {
    if (_activeMushafId != null) {
      _diskCounts[_activeMushafId!] = finalCount;
    }
    _activeCompleter?.complete();
  }

  @override
  Future<void> deleteOfflineMushaf(int mushafId) async {
    deletedIds.add(mushafId);
    _diskCounts[mushafId] = 0;
  }
}
