import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/supabase_provider.dart';
import 'package:thai_quran_app/providers/thai_text_protection_provider.dart';
import 'package:thai_quran_app/screens/ibn_kathir_hub_screen.dart';
import 'package:thai_quran_app/screens/ibn_kathir_reader_screen.dart';
import 'package:thai_quran_app/services/ibn_kathir_audio_controller.dart';
import 'package:thai_quran_app/services/ibn_kathir_tafsir_service.dart';
import 'package:thai_quran_app/services/tafsir_book_sync_service.dart';
import 'package:thai_quran_app/widgets/tafsir_viewer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // Stub just_audio & audio_session channels cleanly for headless widget tests
    const channels = <String>[
      'com.ryanheise.just_audio.methods',
      'com.ryanheise.audio_session',
    ];
    for (final name in channels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'init') return null;
        return null;
      });
    }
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

  Widget wrapWithProviders(Widget child, {required Size size}) {
    final sync = TafsirBookSyncService();
    final audio = IbnKathirAudioController()..attachSyncService(sync);
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>(create: (_) => SettingsProvider()),
        ChangeNotifierProvider<SupabaseProvider>(create: (_) => SupabaseProvider()),
        ChangeNotifierProvider<ThaiTextProtectionProvider>(
          create: (_) => ThaiTextProtectionProvider(),
        ),
        ChangeNotifierProvider<TafsirBookSyncService>.value(value: sync),
        ChangeNotifierProvider<IbnKathirAudioController>.value(value: audio),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size),
          child: child,
        ),
      ),
    );
  }

  SurahIbnKathirData buildMultiPageSurahFixture() {
    final filler = 'คำอธิบายตัฟซีรตัวอย่างสำหรับทดสอบการแบ่งหน้าหนังสือ ' * 28;
    final blocks = <IbnKathirBlock>[
      const IbnKathirBlock(
        type: 'h1',
        text: 'บทนำสู่ซูเราะฮฺอันนาส',
        blockId: 'P114_B001',
      ),
      const IbnKathirBlock(
        type: 'h2',
        text: 'ซูเราะฮฺอันนาส ซึ่งถูกประทานลงมา ณ นครมักกะฮฺ',
        blockId: 'P114_B002',
      ),
      for (var i = 1; i <= 10; i++)
        IbnKathirBlock(
          type: 'p',
          text: 'ย่อหน้าที่ $i $filler',
          blockId: 'P114_B${(i + 2).toString().padLeft(3, '0')}',
        ),
    ];

    return SurahIbnKathirData(
      surahId: 114,
      passages: <IbnKathirPassage>[
        IbnKathirPassage(
          id: 1,
          rawPassageKey: '114_001_006',
          verseRange: '114:1-114:6',
          verses: const <String>[
            '114:1',
            '114:2',
            '114:3',
            '114:4',
            '114:5',
            '114:6',
          ],
          estMinutes: 9,
          blocks: blocks,
        ),
      ],
      ayahToPassage: const <String, int>{
        '114:1': 1,
        '114:2': 1,
        '114:3': 1,
        '114:4': 1,
        '114:5': 1,
        '114:6': 1,
      },
    );
  }

  testWidgets('IbnKathirHubScreen switches Read/Podcast without overflow in portrait and landscape', (tester) async {
    for (final sz in const <Size>[Size(360, 780), Size(780, 360)]) {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrapWithProviders(const IbnKathirHubScreen(isThai: true), size: sz),
      );
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('อ่าน'), findsOneWidget);
      expect(find.text('ฟัง (Podcast)'), findsOneWidget);

      await tester.tap(find.text('ฟัง (Podcast)'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('IbnKathirReaderScreen paginates multi-page passage, opens Page Outline, and has zero overflow', (tester) async {
    final fixture = buildMultiPageSurahFixture();
    for (final sz in const <Size>[Size(360, 780), Size(780, 360)]) {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        wrapWithProviders(
          IbnKathirReaderScreen(
            surahId: 114,
            surahName: 'อันนาส',
            initialVerseId: '1',
            preloadedData: fixture,
            isThai: true,
            tafsirLang: 'th',
          ),
          size: sz,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Page 1 shows pagination indicator (หน้า 1/N) and zero layout errors
      expect(find.textContaining('หน้า 1/'), findsWidgets);
      expect(find.textContaining('หน้าถัดไป'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap Next Page -> advances to Page 2 compact banner
      final nextBtn = find.textContaining('หน้าถัดไป');
      await tester.ensureVisible(nextBtn);
      await tester.pump();
      await tester.tap(nextBtn);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('หน้า 2 /'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Open Page Outline sheet and jump back to Page 1
      await tester.tap(find.textContaining('หน้า 2/').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('สารบัญหน้า'), findsOneWidget);
      expect(find.text('บทนำสู่ซูเราะฮฺอันนาส'), findsWidgets);
      final page1Tile = find.descendant(
        of: find.byType(ListTile).first,
        matching: find.text('บทนำสู่ซูเราะฮฺอันนาส'),
      );
      await tester.ensureVisible(page1Tile);
      await tester.pumpAndSettle();
      await tester.tap(page1Tile);
      await tester.pumpAndSettle();
      expect(find.textContaining('หน้า 1/'), findsWidgets);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('TafsirViewer modal stays single-scroll without pagination controls', (tester) async {
    const sz = Size(390, 844);
    tester.view.physicalSize = sz;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      wrapWithProviders(
        const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: TafsirViewer(
              surahId: '1',
              surahName: 'อัลฟาติหะฮฺ',
              verseId: '1',
              shortTafsir: 'คำอธิบายสั้นตัวอย่าง',
              isThai: true,
              allowExpand: false,
              isModal: true,
            ),
          ),
        ),
        size: sz,
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.textContaining('หน้าถัดไป'), findsNothing);
    expect(find.textContaining('สารบัญหน้า'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
