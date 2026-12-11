import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/core/audio/umar_thai_audio.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/widgets/reciter_picker_sheet.dart';

class _StubAudioRepository extends QuranFoundationRepository {
  _StubAudioRepository();

  @override
  Future<Map<String, dynamic>> fetchChapterRecitation({
    required int reciterId,
    required int chapterNumber,
  }) async {
    return {
      'audio_url':
          'https://download.quranicaudio.com/qdc/test/$reciterId/$chapterNumber.mp3',
      'timestamps': {
        '$chapterNumber:1': {'from': 0, 'to': 3000},
        '$chapterNumber:2': {'from': 3000, 'to': 6000},
      },
    };
  }
}

MushafVerse _verse(int surah, int ayah) => MushafVerse(
  verseKey: '$surah:$ayah',
  surahId: surah.toString(),
  verseId: ayah.toString(),
  words: const [],
);

MediaItem? _mediaTag(AudioSource src) {
  if (src is IndexedAudioSource) return src.tag as MediaItem?;
  if (src is ClippingAudioSource) {
    return (src.tag ?? src.child.tag) as MediaItem?;
  }
  return null;
}

Uri? _sourceUri(AudioSource src) {
  if (src is UriAudioSource) return src.uri;
  if (src is ClippingAudioSource) return src.child.uri;
  return null;
}

Future<SettingsProvider> _createAndLoadSettings() async {
  final loaded = Completer<void>();
  final provider = SettingsProvider();
  void onNotify() {
    if (!loaded.isCompleted) {
      loaded.complete();
    }
  }

  provider.addListener(onNotify);
  await loaded.future.timeout(const Duration(seconds: 2));
  provider.removeListener(onNotify);
  return provider;
}

class _FakePreviewAudioPlayer extends Fake implements AudioPlayer {
  final StreamController<PlayerState> _stateController =
      StreamController<PlayerState>.broadcast();
  final List<String> playedUrls = [];
  String? lastUrl;
  Object? lastTag;
  int stopCalls = 0;

  @override
  Stream<PlayerState> get playerStateStream => _stateController.stream;

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    int? initialIndex,
    Duration? initialPosition,
    bool preload = true,
  }) async {
    if (source is UriAudioSource) {
      lastUrl = source.uri.toString();
      lastTag = source.tag;
      playedUrls.add(lastUrl!);
    }
    return const Duration(seconds: 4);
  }

  @override
  Future<void> play() async {
    _stateController.add(PlayerState(true, ProcessingState.ready));
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _stateController.add(PlayerState(false, ProcessingState.idle));
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const justAudioChannel = MethodChannel('com.ryanheise.just_audio.methods');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(justAudioChannel, null);
  });

  group('umar_thai_audio helper', () {
    test('exposes exact metadata constants and unavailable verses set', () {
      expect(umarThaiReciterNameTh, 'คุณอุมัร อภิชาต สุจิตวรรณศรี');
      expect(umarThaiReciterNameEn, 'Umar Aphichat Sujitwansri');
      expect(umarThaiGroupLabel, 'เพจ ด้วยรักทีวี');
      expect(umarThaiGroupLabelEn, 'DuayRak TV Page');
      expect(unavailableUmarThaiVerses, {'67:30', '69:52', '70:44'});
    });

    test('getUmarThaiVerseAudioUrl returns zero-padded R2 CDN URLs for valid verses', () {
      expect(
        getUmarThaiVerseAudioUrl(1, 1),
        'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/001001.mp3',
      );
      expect(
        getUmarThaiVerseAudioUrl(1, 2),
        'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/001002.mp3',
      );
      expect(
        getUmarThaiVerseAudioUrl(2, 255),
        'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/002255.mp3',
      );
      expect(
        getUmarThaiVerseAudioUrl(114, 6),
        'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/114006.mp3',
      );
      expect(
        getUmarThaiVerseAudioUrlForKey('2:255'),
        'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/002255.mp3',
      );
      expect(
        getUmarThaiIntroAudioUrl(2),
        'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/intro/002.mp3',
      );
    });

    test('getUmarThaiVerseAudioUrl returns null for excluded and invalid verses', () {
      expect(getUmarThaiVerseAudioUrl(67, 30), isNull);
      expect(getUmarThaiVerseAudioUrl(69, 52), isNull);
      expect(getUmarThaiVerseAudioUrl(70, 44), isNull);
      expect(getUmarThaiVerseAudioUrlForKey('67:30'), isNull);

      expect(getUmarThaiVerseAudioUrl(0, 1), isNull);
      expect(getUmarThaiVerseAudioUrl(115, 1), isNull);
      expect(getUmarThaiVerseAudioUrl(1, 0), isNull);
      expect(getUmarThaiVerseAudioUrl(-1, 2), isNull);
      expect(getUmarThaiVerseAudioUrlForKey('bad'), isNull);
      expect(getUmarThaiIntroAudioUrl(0), isNull);
      expect(getUmarThaiIntroAudioUrl(115), isNull);
    });
  });

  group('SettingsProvider playThaiTranslationAudio', () {
    test('defaults to false and persists locally under play_thai_translation_audio', () async {
      SharedPreferences.setMockInitialValues({});
      final first = await _createAndLoadSettings();
      expect(first.playThaiTranslationAudio, isFalse);

      await first.setPlayThaiTranslationAudio(true);
      expect(first.playThaiTranslationAudio, isTrue);
      first.dispose();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('play_thai_translation_audio'), isTrue);

      final reloaded = await _createAndLoadSettings();
      addTearDown(reloaded.dispose);
      expect(reloaded.playThaiTranslationAudio, isTrue);
    });
  });

  group('MushafAudioProvider Thai translation pairing', () {
    test('buildAudioSourcesForTest appends Thai clip after Arabic and locks sourceToPlaylistIndex per ayah', () async {
      final provider = MushafAudioProvider(
        audioRepository: _StubAudioRepository(),
      );
      addTearDown(provider.dispose);

      final built = await provider.buildAudioSourcesForTest(
        [_verse(2, 1), _verse(2, 2), _verse(67, 30)],
        prependBismillah: true,
        includeThaiTranslation: true,
      );

      // 2:1 -> Bismillah (0), Arabic (0), Thai (0)
      // 2:2 -> Arabic (1), Thai (1)
      // 67:30 -> Arabic (2) only (Thai unavailable -> skipped cleanly)
      expect(
        built.sources.map((s) => _mediaTag(s)?.id).toList(),
        [
          '2:1_bismillah',
          '2:1',
          '2:1_thai_umar',
          '2:2',
          '2:2_thai_umar',
          '67:30',
        ],
      );
      expect(built.sourceToPlaylistIndex, [0, 0, 0, 1, 1, 2]);
      expect(
        _sourceUri(built.sources[2])?.toString(),
        'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/002001.mp3',
      );
      expect(
        _sourceUri(built.sources[4])?.toString(),
        'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/002002.mp3',
      );
    });

    test('playPage pairs Thai audio while playRange (Hifz) remains strictly Arabic-only', () async {
      const audioSessionChannel = MethodChannel('com.ryanheise.audio_session');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(audioSessionChannel, (call) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(audioSessionChannel, null);
      });

      int? lastInitialIndex;
      int? lastSourceCount;
      final seeks = <int?>[];
      Completer<void>? loadCompleter;
      MockStreamHandlerEventSink? eventSink;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(justAudioChannel, (call) async {
        if (call.method == 'init') {
          final id = (call.arguments as Map)['id']?.toString();
          if (id != null) {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.events.$id'),
              MockStreamHandler.inline(
                onListen: (_, sink) => eventSink = sink,
                onCancel: (_) => eventSink = null,
              ),
            );
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(
              MethodChannel('com.ryanheise.just_audio.methods.$id'),
              (playerCall) async {
                if (playerCall.method == 'load') {
                  final args = Map<String, dynamic>.from(
                    playerCall.arguments as Map,
                  );
                  lastInitialIndex = args['initialIndex'] as int?;
                  final audioSource = args['audioSource'] as Map?;
                  final children = audioSource?['children'] as List?;
                  lastSourceCount = children?.length ?? 1;
                  eventSink?.success(<String, dynamic>{
                    'processingState': 3,
                    'updateTime': DateTime.now().millisecondsSinceEpoch,
                    'updatePosition': 0,
                    'bufferedPosition': 0,
                    'duration': 3000000,
                    'currentIndex': lastInitialIndex ?? 0,
                  });
                  loadCompleter?.complete();
                  loadCompleter = null;
                } else if (playerCall.method == 'seek') {
                  final args = Map<String, dynamic>.from(
                    playerCall.arguments as Map,
                  );
                  final idx = args['index'] as int?;
                  seeks.add(idx);
                  if (idx != null) {
                    eventSink?.success(<String, dynamic>{
                      'processingState': 3,
                      'updateTime': DateTime.now().millisecondsSinceEpoch,
                      'updatePosition': 0,
                      'bufferedPosition': 0,
                      'duration': 3000000,
                      'currentIndex': idx,
                    });
                  }
                }
                return <String, dynamic>{};
              },
            );
          }
        }
        return <String, dynamic>{};
      });

      final provider = MushafAudioProvider(
        audioRepository: _StubAudioRepository(),
      );
      addTearDown(provider.dispose);
      provider.syncThaiTranslationFromSettings(true);
      await Future<void>.delayed(Duration.zero);

      // Mushaf playPage on Surah 2 verses 1..2 with Thai audio ON:
      // 2:1 -> Bismillah(0), Arabic(1), Thai(2)
      // 2:2 -> Arabic(3), Thai(4)
      loadCompleter = Completer<void>();
      unawaited(
        provider.playPage(
          mushafId: 1,
          pageNumber: 2,
          verses: [_verse(2, 1), _verse(2, 2)],
          startVerseIndex: 0,
        ),
      );
      await loadCompleter!.future;
      await Future<void>.delayed(Duration.zero);
      expect(lastSourceCount, 5);
      expect(lastInitialIndex, 0);
      expect(provider.currentVerseKey, '2:1');

      // Advancing into Thai audio clip (source index 2) keeps currentVerseKey locked on '2:1'
      eventSink?.success(<String, dynamic>{
        'processingState': 3,
        'updateTime': DateTime.now().millisecondsSinceEpoch,
        'updatePosition': 0,
        'bufferedPosition': 0,
        'duration': 3000000,
        'currentIndex': 2,
      });
      await Future<void>.delayed(Duration.zero);
      expect(provider.currentVerseKey, '2:1');

      // nextVerse jumps from 2:1 (source 2) to 2:2 Arabic (source 3)
      await provider.nextVerse();
      await Future<void>.delayed(Duration.zero);
      expect(seeks.last, 3);
      expect(provider.currentVerseKey, '2:2');

      // Hifz playRange remains strictly Arabic-only (2 sources only, NO Bismillah, NO Thai)
      loadCompleter = Completer<void>();
      unawaited(provider.playRange('2', [1, 2]));
      await loadCompleter!.future;
      await Future<void>.delayed(Duration.zero);
      expect(lastSourceCount, 2);
      expect(lastInitialIndex, 0);
      expect(provider.currentVerseKey, '2:1');
    });
  });

  group('ReciterPickerSheet Thai translation audio UI', () {
    testWidgets(
      'renders Thai translation card above filters, previews 001002.mp3 cleanly, toggles setting, and shows + ไทย badge',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({'languageCode': 'th'});
        final settings = await _createAndLoadSettings();
        addTearDown(settings.dispose);

        final fakePlayer = _FakePreviewAudioPlayer();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
              ChangeNotifierProxyProvider<SettingsProvider, MushafAudioProvider>(
                create: (_) => MushafAudioProvider(),
                update: (_, s, audio) =>
                    (audio ?? MushafAudioProvider())
                      ..syncReciterFromSettings(s.reciterId)
                      ..syncThaiTranslationFromSettings(
                        s.playThaiTranslationAudio,
                      ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Builder(
                    builder: (context) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const ReciterSelectorTile(),
                        const SizedBox(height: 12),
                        const ReciterSelectorTile(showThaiPairingBadge: false),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: () => ReciterPickerSheet.show(
                            context,
                            previewPlayerFactory: () => fakePlayer,
                          ),
                          child: const Text('Open'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('+ ไทย'), findsNothing);

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('thai_translation_audio_card')),
          findsOneWidget,
        );
        expect(
          find.text('เล่นพร้อมเสียงแปลไทยหลังจบอายะฮฺ'),
          findsOneWidget,
        );
        expect(
          find.text('$umarThaiReciterNameTh · $umarThaiGroupLabel'),
          findsOneWidget,
        );

        // Preview Thai translation audio plays 001002.mp3 from R2 CDN
        await tester.tap(
          find.byKey(const ValueKey('thai_translation_preview')),
        );
        await tester.pumpAndSettle();

        expect(
          fakePlayer.lastUrl,
          'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/001002.mp3',
        );
        expect(find.byType(ReciterPickerSheet), findsOneWidget);

        // Switching to Qari preview stops Thai preview cleanly and plays Qari 001002.mp3
        await tester.ensureVisible(
          find.byKey(const ValueKey('reciter_preview_2')),
        );
        await tester.tap(find.byKey(const ValueKey('reciter_preview_2')));
        await tester.pumpAndSettle();

        expect(
          fakePlayer.lastUrl,
          'https://everyayah.com/data/Abdul_Basit_Murattal_192kbps/001002.mp3',
        );
        expect(fakePlayer.playedUrls, [
          'https://thai-quran-assets.doxman13.workers.dev/audio/thai/umar/001002.mp3',
          'https://everyayah.com/data/Abdul_Basit_Murattal_192kbps/001002.mp3',
        ]);
        expect(fakePlayer.stopCalls, 1);

        // Toggle Thai translation audio ON via switch
        await tester.tap(
          find.byKey(const ValueKey('thai_translation_audio_switch')),
        );
        await tester.pumpAndSettle();

        expect(settings.playThaiTranslationAudio, isTrue);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('play_thai_translation_audio'), isTrue);

        // Close sheet and verify + ไทย badge appears on Meaning/Mushaf selector tile (not Hifz)
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();

        expect(find.text('+ ไทย'), findsOneWidget);
        final element = tester.element(find.byType(ReciterSelectorTile).first);
        final audio = Provider.of<MushafAudioProvider>(element, listen: false);
        expect(audio.playThaiTranslationAudio, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
