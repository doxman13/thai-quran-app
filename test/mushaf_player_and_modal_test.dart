import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/data/quran_repository.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/models/verse.dart';
import 'package:thai_quran_app/providers/local_reading_provider.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/mushaf_reading_provider.dart';
import 'package:thai_quran_app/providers/notes_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/providers/stats_provider.dart';
import 'package:thai_quran_app/providers/supabase_provider.dart';
import 'package:thai_quran_app/providers/thai_text_protection_provider.dart';
import 'package:thai_quran_app/providers/translation_manager_provider.dart';
import 'package:thai_quran_app/screens/mushaf_reader_screen.dart';

MushafVerse _verseWithLines(int surah, int ayah, List<int> lines) {
  return MushafVerse(
    verseKey: '$surah:$ayah',
    surahId: surah.toString(),
    verseId: ayah.toString(),
    words: [
      for (int i = 0; i < lines.length; i++)
        MushafWord(
          text: 'كلمة${i + 1}',
          verseKey: '$surah:$ayah',
          lineNumber: lines[i],
          position: i + 1,
        ),
    ],
  );
}

class _FakeMushafFoundationRepository extends QuranFoundationRepository {
  final MushafPage page3;

  _FakeMushafFoundationRepository(this.page3);

  @override
  Future<bool> loadFontForPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async => true;

  @override
  Future<MushafPage> fetchPage({
    required int mushafId,
    required int pageNumber,
    bool isDark = false,
    bool v4Tajweed = false,
  }) async {
    return page3;
  }

  @override
  Future<Map<String, dynamic>> fetchChapterRecitation({
    required int reciterId,
    required int chapterNumber,
  }) async {
    return {
      'audio_url':
          'https://download.quranicaudio.com/qdc/test/$reciterId/$chapterNumber.mp3',
      'timestamps': {
        for (int v = 1; v <= 20; v++)
          '$chapterNumber:$v': {'from': (v - 1) * 2000, 'to': v * 2000},
      },
    };
  }

  @override
  Future<String> fetchAyahRecitationUrl({
    required int recitationId,
    required String verseKey,
  }) async {
    return 'https://everyayah.com/data/Alafasy_128kbps/002010.mp3';
  }
}

class _FakeQuranRepository extends QuranRepository {
  final Map<String, Verse> _verses;

  _FakeQuranRepository(this._verses);

  @override
  Future<void> init() async {}

  @override
  Verse? getVerse(String surahId, String verseId) =>
      _verses['$surahId:$verseId'];

  @override
  Future<String> fetchArabicVerse(String surahId, String verseId) async =>
      _verses['$surahId:$verseId']?.arabic ?? '';

  @override
  String getSurahName(String surahId, {bool? isThai}) =>
      (isThai ?? true) ? 'อัล-บะเกาะเราะฮฺ' : 'Al-Baqarah';
}

class _ControllableMushafAudioProvider extends MushafAudioProvider {
  bool _fakePlaying = false;
  bool _fakeLoading = false;
  String? _fakeVerseKey;
  int? _fakePageNumber;
  bool _fakeContinuous = false;
  List<MushafVerse> _fakePlaylist = const [];
  int _fakeIndex = -1;

  int? lastPlayPageStartIndex;
  final List<String> singleVerseCalls = [];
  int stopCalls = 0;

  @override
  bool get isPlaying => _fakePlaying;

  @override
  bool get isLoading => _fakeLoading;

  @override
  String? get currentVerseKey => _fakeVerseKey;

  @override
  int? get currentPageNumber => _fakePageNumber;

  @override
  bool get isContinuous => _fakeContinuous;

  @override
  List<MushafVerse> get playlist => _fakePlaylist;

  @override
  int get playlistIndex => _fakeIndex;

  @override
  bool shouldDockPlayerAtTopOnPage(int displayedPageNumber) {
    if (_fakePageNumber != displayedPageNumber) return false;
    return MushafAudioProvider.shouldDockPlayerAtTopForVerse(
      playlist: _fakePlaylist,
      playlistIndex: _fakeIndex,
    );
  }

  @override
  Future<void> playPage({
    required int mushafId,
    required int pageNumber,
    required List<MushafVerse> verses,
    int startVerseIndex = 0,
  }) async {
    lastPlayPageStartIndex = startVerseIndex;
    _fakePlaylist = List.from(verses);
    _fakeIndex = startVerseIndex.clamp(0, verses.length - 1);
    _fakePageNumber = pageNumber;
    _fakeContinuous = true;
    _fakeLoading = false;
    _fakePlaying = true;
    _fakeVerseKey = _fakePlaylist[_fakeIndex].verseKey;
    notifyListeners();
  }

  @override
  Future<void> playVerse({
    required int mushafId,
    required int pageNumber,
    required String verseKey,
    required List<MushafVerse> pageVerses,
    bool continuous = true,
  }) async {
    final idx = pageVerses.indexWhere((v) => v.verseKey == verseKey);
    await playPage(
      mushafId: mushafId,
      pageNumber: pageNumber,
      verses: pageVerses,
      startVerseIndex: idx >= 0 ? idx : 0,
    );
  }

  @override
  Future<void> playSingleIndependentVerse(String verseKey) async {
    singleVerseCalls.add(verseKey);
    _fakeContinuous = false;
    _fakePageNumber = null;
    _fakePlaylist = [
      MushafVerse(
        verseKey: verseKey,
        surahId: verseKey.split(':').first,
        verseId: verseKey.split(':').last,
        words: const [],
      ),
    ];
    _fakeIndex = 0;
    _fakeLoading = false;
    _fakePlaying = true;
    _fakeVerseKey = verseKey;
    notifyListeners();
  }

  @override
  Future<void> togglePlayPause() async {
    if (_fakeVerseKey == null) return;
    _fakePlaying = !_fakePlaying;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _fakePlaying = false;
    _fakeLoading = false;
    _fakeVerseKey = null;
    _fakeContinuous = false;
    _fakePageNumber = null;
    _fakePlaylist = const [];
    _fakeIndex = -1;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const justAudioChannel = MethodChannel('com.ryanheise.just_audio.methods');
  const audioSessionChannel = MethodChannel('com.ryanheise.audio_session');
  const appLinksMethodChannel = MethodChannel('com.llfbandit.app_links/messages');
  const appLinksEventChannel = EventChannel('com.llfbandit.app_links/events');

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'languageCode': 'en'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (message) async => const StandardMessageCodec().encodeMessage(<Object?>[]),
    );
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

  group('MushafAudioProvider.shouldDockPlayerAtTopForVerse & single-verse playback', () {
    MockStreamHandlerEventSink? eventSink;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(audioSessionChannel, (_) async => null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(justAudioChannel, (call) async {
        if (call.method == 'init') {
          final id = (call.arguments as Map)['id']?.toString();
          if (id != null) {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.events.$id'),
              MockStreamHandler.inline(
                onListen: (_, sink) {
                  eventSink = sink;
                },
                onCancel: (_) {
                  eventSink = null;
                },
              ),
            );
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.data.$id'),
              MockStreamHandler.inline(onListen: (_, _) {}),
            );
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(
              MethodChannel('com.ryanheise.just_audio.methods.$id'),
              (playerCall) async {
                if (playerCall.method == 'load') {
                  final args =
                      Map<String, dynamic>.from(playerCall.arguments as Map);
                  eventSink?.success(<String, dynamic>{
                    'processingState': 3,
                    'updateTime': DateTime.now().millisecondsSinceEpoch,
                    'updatePosition': 0,
                    'bufferedPosition': 0,
                    'duration': 3000000,
                    'currentIndex': args['initialIndex'] ?? 0,
                  });
                }
                return <String, dynamic>{};
              },
            );
          }
        }
        return <String, dynamic>{};
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(justAudioChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(audioSessionChannel, null);
    });

    test('docks at bottom for upper lines and flips to top for bottom lines on 15-line page', () {
      final pageVerses = [
        _verseWithLines(2, 6, [1, 2]),
        _verseWithLines(2, 10, [7, 8]),
        _verseWithLines(2, 13, [10, 11]),
        _verseWithLines(2, 14, [11, 13]),
        _verseWithLines(2, 16, [14, 15]),
      ];

      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: pageVerses,
          playlistIndex: 0,
        ),
        isFalse,
      );
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: pageVerses,
          playlistIndex: 2,
        ),
        isFalse,
      );
      // Lines 11..13 touch the bottom 4 lines (12..15)
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: pageVerses,
          playlistIndex: 3,
        ),
        isTrue,
      );
      // Last verse on lines 14..15 docks at top
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: pageVerses,
          playlistIndex: 4,
        ),
        isTrue,
      );
    });

    test('docks at top for bottom-header 14-line pages, Page 1 last ayah, and keeps mega-verse at bottom', () {
      final bottomHeaderPage = [
        _verseWithLines(4, 175, [1, 2]),
        _verseWithLines(4, 176, [11, 14]),
      ];
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: bottomHeaderPage,
          playlistIndex: 0,
        ),
        isFalse,
      );
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: bottomHeaderPage,
          playlistIndex: 1,
        ),
        isTrue,
      );

      final fatihah = [
        _verseWithLines(1, 1, [2]),
        _verseWithLines(1, 6, [5, 6]),
        _verseWithLines(1, 7, [6, 8]),
      ];
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: fatihah,
          playlistIndex: 1,
        ),
        isFalse,
      );
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: fatihah,
          playlistIndex: 2,
        ),
        isTrue,
      );

      final megaVerse = [
        _verseWithLines(2, 282, [1, 8, 15]),
      ];
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: megaVerse,
          playlistIndex: 0,
        ),
        isFalse,
      );
    });

    test('handles wordless fallback and stops without auto-advancing after playSingleIndependentVerse', () async {
      final wordless = [
        for (int v = 1; v <= 6; v++)
          MushafVerse(
            verseKey: '112:$v',
            surahId: '112',
            verseId: '$v',
            words: const [],
          ),
      ];
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: wordless,
          playlistIndex: 2,
        ),
        isFalse,
      );
      expect(
        MushafAudioProvider.shouldDockPlayerAtTopForVerse(
          playlist: wordless,
          playlistIndex: 5,
        ),
        isTrue,
      );

      final repo = _FakeMushafFoundationRepository(
        MushafPage(
          mushafId: 2,
          pageNumber: 3,
          verses: [_verseWithLines(2, 10, [8])],
          lines: const [],
        ),
      );
      final audio = MushafAudioProvider(audioRepository: repo);
      addTearDown(audio.dispose);

      unawaited(audio.playSingleIndependentVerse('2:10'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.currentVerseKey, '2:10');
      expect(audio.isContinuous, isFalse);
      expect(audio.currentPageNumber, isNull);
      expect(audio.playlist.length, 1);

      // Emitting ProcessingState.completed (4) stops playback cleanly without advancing.
      eventSink?.success(<String, dynamic>{
        'processingState': 4,
        'updateTime': DateTime.now().millisecondsSinceEpoch,
        'updatePosition': 2000000,
        'bufferedPosition': 2000000,
        'duration': 2000000,
        'currentIndex': 0,
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(audio.currentVerseKey, isNull);
      expect(audio.isPlaying, isFalse);
    });
  });

  group('MushafReaderScreen soft-select, top dock, and modal single-verse playback', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({'languageCode': 'en'});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(audioSessionChannel, (_) async => null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(justAudioChannel, (_) async => <String, dynamic>{});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(appLinksMethodChannel, (_) async => null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
        appLinksEventChannel,
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(justAudioChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(audioSessionChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(appLinksMethodChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(appLinksEventChannel, null);
    });

    testWidgets(
      'soft-selecting last ayah starts playback from it and docks player at top; modal Listen plays single verse without closing or auto-advancing',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final vFirst = _verseWithLines(2, 6, [1]);
        final vMid = _verseWithLines(2, 10, [8]);
        final vLast = _verseWithLines(2, 16, [15]);
        final page3 = MushafPage(
          mushafId: 2,
          pageNumber: 3,
          verses: [vFirst, vMid, vLast],
          lines: [vFirst.words, vMid.words, vLast.words],
        );

        final foundationRepo = _FakeMushafFoundationRepository(page3);
        final quranRepo = _FakeQuranRepository({
          '2:6': Verse(
            id: '6',
            surahId: '2',
            arabic: 'إِنَّ الَّذِينَ',
            thaiV3: 'แท้จริงบรรดาผู้ที่',
            thaiV2: '',
            english: 'Indeed, those who disbelieve...',
          ),
          '2:10': Verse(
            id: '10',
            surahId: '2',
            arabic: 'فِي قُلُوبِهِم',
            thaiV3: 'ในหัวใจของพวกเขา',
            thaiV2: '',
            english: 'In their hearts is disease...',
          ),
          '2:16': Verse(
            id: '16',
            surahId: '2',
            arabic: 'أُولَٰئِكَ الَّذِينَ',
            thaiV3: 'ชนเหล่านั้นคือผู้ที่',
            thaiV2: '',
            english: 'Those are the ones who purchased error...',
          ),
        });
        final audioProvider = _ControllableMushafAudioProvider();
        addTearDown(audioProvider.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => SettingsProvider()),
              ChangeNotifierProvider(create: (_) => LocalReadingProvider()),
              ChangeNotifierProvider(create: (_) => MushafReadingProvider()),
              ChangeNotifierProvider<MushafAudioProvider>.value(
                value: audioProvider,
              ),
              ChangeNotifierProvider(create: (_) => StatsProvider()),
              ChangeNotifierProvider(create: (_) => SupabaseProvider()),
              ChangeNotifierProvider(create: (_) => NotesProvider()),
              ChangeNotifierProvider(
                create: (_) => TranslationManagerProvider(),
              ),
              ChangeNotifierProvider(
                create: (_) => ThaiTextProtectionProvider(),
              ),
            ],
            child: MaterialApp(
              home: MushafReaderScreen(
                quranRepository: quranRepo,
                foundationRepository: foundationRepo,
                initialPage: 3,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Ensure MushafLine widgets built with enableVerseTap enabled.
        final mushafLines =
            tester.widgetList<MushafLine>(find.byType(MushafLine)).toList();
        expect(mushafLines.length, 3);
        expect(mushafLines.every((l) => l.enableVerseTap), isTrue);

        // Single-tap the last verse line (2:16) to soft-select it, tap again to deselect, then re-select.
        await tester.tap(find.byType(MushafLine).last);
        await tester.pump();
        expect(
          tester.widgetList<MushafLine>(find.byType(MushafLine)).last.highlightedVerseKey,
          '2:16',
        );

        await tester.tap(find.byType(MushafLine).last);
        await tester.pump();
        expect(
          tester.widgetList<MushafLine>(find.byType(MushafLine)).last.highlightedVerseKey,
          isNull,
        );

        await tester.tap(find.byType(MushafLine).last);
        await tester.pump();
        final lastLineSelected =
            tester.widgetList<MushafLine>(find.byType(MushafLine)).last;
        expect(lastLineSelected.highlightedVerseKey, '2:16');
        expect(audioProvider.currentVerseKey, isNull);

        // Click Play on the top bar -> starts continuous playback from 2:16 (index 2).
        await tester.tap(find.byTooltip('Play recitation'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(audioProvider.lastPlayPageStartIndex, 2);
        expect(audioProvider.isContinuous, isTrue);
        expect(audioProvider.currentVerseKey, '2:16');
        expect(audioProvider.currentPageNumber, 3);
        expect(audioProvider.shouldDockPlayerAtTopOnPage(3), isTrue);

        // Floating audio bar wrapper docks at Alignment.topCenter for line 15.
        final topAlign = tester.widget<AnimatedAlign>(
          find.byType(AnimatedAlign),
        );
        expect(topAlign.alignment, Alignment.topCenter);

        // Advancing to the first verse (line 1) docks the player back at bottomCenter.
        await audioProvider.playPage(
          mushafId: 2,
          pageNumber: 3,
          verses: page3.verses,
          startVerseIndex: 0,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(audioProvider.currentVerseKey, '2:6');
        expect(audioProvider.shouldDockPlayerAtTopOnPage(3), isFalse);
        final bottomAlign = tester.widget<AnimatedAlign>(
          find.byType(AnimatedAlign),
        );
        expect(bottomAlign.alignment, Alignment.bottomCenter);

        // Long-press the middle verse (2:10) to open the press-and-hold meaning modal.
        await tester.longPress(find.byType(MushafLine).at(1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('2:10'), findsOneWidget);
        expect(find.text('Listen'), findsOneWidget);

        // Tap Listen inside the modal -> plays 2:10 alone without closing or auto-advancing.
        await tester.tap(find.text('Listen'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('2:10'), findsOneWidget);
        expect(audioProvider.singleVerseCalls, ['2:10']);
        expect(audioProvider.currentVerseKey, '2:10');
        expect(audioProvider.isContinuous, isFalse);
        expect(audioProvider.currentPageNumber, isNull);
        expect(audioProvider.playlist.length, 1);

        // Closing the modal stops the single-verse modal playback cleanly.
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('2:10'), findsNothing);
        expect(audioProvider.stopCalls, greaterThanOrEqualTo(1));
        expect(audioProvider.currentVerseKey, isNull);

        // Unmount MushafReaderScreen so periodic UI timers are disposed before teardown.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
