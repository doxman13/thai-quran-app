import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/models/playback_settings.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';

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
        for (var v = 1; v <= 10; v++)
          '$chapterNumber:$v': {'from': (v - 1) * 3000, 'to': v * 3000},
      },
    };
  }

  @override
  Future<String> fetchAyahRecitationUrl({
    required int recitationId,
    required String verseKey,
  }) async {
    final parts = verseKey.split(':');
    final ch = parts[0].padLeft(3, '0');
    final ay = parts[1].padLeft(3, '0');
    return 'https://everyayah.com/data/Alafasy_128kbps/$ch$ay.mp3';
  }
}

MushafVerse _verse(int surah, int ayah) => MushafVerse(
  verseKey: '$surah:$ayah',
  surahId: surah.toString(),
  verseId: ayah.toString(),
  words: const [],
);

class _JustAudioHarness {
  static const _justAudioChannel =
      MethodChannel('com.ryanheise.just_audio.methods');
  static const _audioSessionChannel =
      MethodChannel('com.ryanheise.audio_session');

  int? lastInitialIndex;
  int? lastSourceCount;
  int? lastLoopMode;
  int loadCount = 0;
  Completer<void>? _loadCompleter;
  MockStreamHandlerEventSink? _eventSink;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_audioSessionChannel, (_) async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_justAudioChannel, (call) async {
      if (call.method == 'init') {
        final id = (call.arguments as Map)['id']?.toString();
        if (id != null) {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockStreamHandler(
            EventChannel('com.ryanheise.just_audio.events.$id'),
            MockStreamHandler.inline(
              onListen: (_, sink) => _eventSink = sink,
              onCancel: (_) => _eventSink = null,
            ),
          );
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.methods.$id'),
            (playerCall) async {
              if (playerCall.method == 'load') {
                final args =
                    Map<String, dynamic>.from(playerCall.arguments as Map);
                lastInitialIndex = args['initialIndex'] as int?;
                final audioSource = args['audioSource'] as Map?;
                final children = audioSource?['children'] as List?;
                lastSourceCount = children?.length ?? 1;
                loadCount += 1;
                _eventSink?.success(<String, dynamic>{
                  'processingState': 3,
                  'updateTime': DateTime.now().millisecondsSinceEpoch,
                  'updatePosition': 0,
                  'bufferedPosition': 0,
                  'duration': 3000000,
                  'currentIndex': lastInitialIndex ?? 0,
                });
                _loadCompleter?.complete();
                _loadCompleter = null;
              } else if (playerCall.method == 'setLoopMode') {
                final args =
                    Map<String, dynamic>.from(playerCall.arguments as Map);
                lastLoopMode = args['loopMode'] as int?;
              }
              return <String, dynamic>{};
            },
          );
        }
      }
      return <String, dynamic>{};
    });
  }

  Future<void> waitForNextLoad(Future<void> Function() action) async {
    _loadCompleter = Completer<void>();
    final future = action();
    await _loadCompleter!.future;
    await future;
    await Future<void>.delayed(Duration.zero);
  }

  void dispose() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_justAudioChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_audioSessionChannel, null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _JustAudioHarness harness;
  late MushafAudioProvider provider;

  final page2Verses = [
    _verse(2, 1),
    _verse(2, 2),
    _verse(2, 3),
    _verse(2, 4),
    _verse(2, 5),
  ];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    harness = _JustAudioHarness()..install();
    provider = MushafAudioProvider(audioRepository: _StubAudioRepository());
    await Future<void>.delayed(Duration.zero);
  });

  tearDown(() {
    provider.dispose();
    harness.dispose();
  });

  test('isVerseKeyInRange handles boundaries and different surahs', () {
    const range = PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5);
    expect(MushafAudioProvider.isVerseKeyInRange('2:3', range), isTrue);
    expect(MushafAudioProvider.isVerseKeyInRange('2:4', range), isTrue);
    expect(MushafAudioProvider.isVerseKeyInRange('2:5', range), isTrue);
    expect(MushafAudioProvider.isVerseKeyInRange('2:2', range), isFalse);
    expect(MushafAudioProvider.isVerseKeyInRange('2:6', range), isFalse);
    expect(MushafAudioProvider.isVerseKeyInRange('3:4', range), isFalse);
    expect(MushafAudioProvider.isVerseKeyInRange('invalid', range), isFalse);
  });

  test(
    'tapping outside active repeatRange cancels loop, switches to continuous, and plays tapped verse',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );
      expect(provider.playbackMode, PlaybackMode.repeatRange);

      await harness.waitForNextLoad(
        () => provider.playVerse(
          mushafId: 1,
          pageNumber: 2,
          verseKey: '2:2',
          pageVerses: page2Verses,
        ),
      );

      expect(provider.playbackMode, PlaybackMode.continuous);
      expect(provider.currentVerseKey, '2:2');
      expect(provider.playlist.map((v) => v.verseKey), [
        '2:1',
        '2:2',
        '2:3',
        '2:4',
        '2:5',
      ]);
      // LoopMode.off == 0 in just_audio protocol.
      expect(harness.lastLoopMode, 0);
      // Only one playlist load occurred (no duplicate restart from mode change).
      expect(harness.loadCount, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('quran_playback_mode'), PlaybackMode.continuous.name);
    },
  );

  test(
    'tapping verse from another surah outside repeatRange switches to continuous',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );

      final surah3Verses = [_verse(3, 1), _verse(3, 2)];
      await harness.waitForNextLoad(
        () => provider.playVerse(
          mushafId: 1,
          pageNumber: 50,
          verseKey: '3:1',
          pageVerses: surah3Verses,
        ),
      );

      expect(provider.playbackMode, PlaybackMode.continuous);
      expect(provider.currentVerseKey, '3:1');
      expect(provider.playlist.map((v) => v.verseKey), ['3:1', '3:2']);
      expect(harness.lastLoopMode, 0);
      expect(harness.loadCount, 1);
    },
  );

  test(
    'tapping inside active repeatRange keeps loop active and starts at tapped verse (infinite)',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );
      await provider.setRepeatCount(kInfiniteRepeatCount);

      await harness.waitForNextLoad(
        () => provider.playVerse(
          mushafId: 1,
          pageNumber: 2,
          verseKey: '2:4',
          pageVerses: page2Verses,
        ),
      );

      expect(provider.playbackMode, PlaybackMode.repeatRange);
      expect(provider.playlist.map((v) => v.verseKey), ['2:3', '2:4', '2:5']);
      expect(provider.playlistIndex, 1);
      expect(provider.currentVerseKey, '2:4');
      expect(harness.lastInitialIndex, 1);
      // LoopMode.all == 2 in just_audio protocol.
      expect(harness.lastLoopMode, 2);
    },
  );

  test(
    'tapping inside active repeatRange starts at tapped verse in first pass (finite and chained)',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );
      await provider.setRepeatCount(2);

      // Non-chained finite repeat: [2:3, 2:4, 2:5, 2:3, 2:4, 2:5], start at 2:4 (index 1).
      await harness.waitForNextLoad(
        () => provider.playVerse(
          mushafId: 1,
          pageNumber: 2,
          verseKey: '2:4',
          pageVerses: page2Verses,
        ),
      );

      expect(provider.playbackMode, PlaybackMode.repeatRange);
      expect(provider.playlist.map((v) => v.verseKey), [
        '2:3',
        '2:4',
        '2:5',
        '2:3',
        '2:4',
        '2:5',
      ]);
      expect(provider.playlistIndex, 1);
      expect(provider.currentVerseKey, '2:4');
      expect(harness.lastLoopMode, 0);

      // Chained finite repeat: first block repeated twice, still starts at 2:4 (index 1).
      await harness.waitForNextLoad(() => provider.setAutoAdvanceLoop(true));
      await harness.waitForNextLoad(
        () => provider.playVerse(
          mushafId: 1,
          pageNumber: 2,
          verseKey: '2:4',
          pageVerses: page2Verses,
        ),
      );

      expect(provider.playbackMode, PlaybackMode.repeatRange);
      expect(provider.playlist.take(6).map((v) => v.verseKey), [
        '2:3',
        '2:4',
        '2:5',
        '2:3',
        '2:4',
        '2:5',
      ]);
      expect(provider.playlistIndex, 1);
      expect(provider.currentVerseKey, '2:4');
    },
  );

  test(
    'playPage without explicit verse tap preserves repeatRange and starts at range.startVerse',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );

      await harness.waitForNextLoad(
        () => provider.playPage(
          mushafId: 1,
          pageNumber: 2,
          verses: page2Verses,
        ),
      );

      expect(provider.playbackMode, PlaybackMode.repeatRange);
      expect(provider.playlist.map((v) => v.verseKey), ['2:3', '2:4', '2:5']);
      expect(provider.playlistIndex, 0);
      expect(provider.currentVerseKey, '2:3');
      expect(harness.lastLoopMode, 2);
    },
  );

  test(
    'playSingleIndependentVerse and continuous:false preserve repeatRange mode',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );

      await harness.waitForNextLoad(
        () => provider.playSingleIndependentVerse('2:1'),
      );
      expect(provider.playbackMode, PlaybackMode.repeatRange);
      expect(provider.isContinuous, isFalse);
      expect(provider.currentVerseKey, '2:1');

      await harness.waitForNextLoad(
        () => provider.playVerse(
          mushafId: 1,
          pageNumber: 2,
          verseKey: '2:1',
          pageVerses: page2Verses,
          continuous: false,
        ),
      );
      expect(provider.playbackMode, PlaybackMode.repeatRange);
      expect(provider.isContinuous, isFalse);
      expect(provider.currentVerseKey, '2:1');
    },
  );

  test(
    'isPageInPlaybackRange checks Medina page spans, null range, pageVerses override, and non-604 fallback',
    () async {
      // Null range never matches.
      expect(provider.isPageInPlaybackRange(2, mushafId: 1), isFalse);

      // Single-page range: Al-Baqarah 2:3-5 lives strictly on page 2.
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );
      expect(provider.isPageInPlaybackRange(1, mushafId: 1), isFalse);
      expect(provider.isPageInPlaybackRange(2, mushafId: 1), isTrue);
      expect(provider.isPageInPlaybackRange(3, mushafId: 1), isFalse);

      // Cross-page range: Al-Baqarah 2:4-8 spans pages 2 and 3.
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 4, endVerse: 8),
      );
      expect(provider.isPageInPlaybackRange(1, mushafId: 1), isFalse);
      expect(provider.isPageInPlaybackRange(2, mushafId: 1), isTrue);
      expect(provider.isPageInPlaybackRange(3, mushafId: 1), isTrue);
      expect(provider.isPageInPlaybackRange(4, mushafId: 1), isFalse);

      // Explicit pageVerses override works regardless of mushaf page count.
      expect(
        provider.isPageInPlaybackRange(
          99,
          mushafId: 6, // non-604 layout (610 pages)
          pageVerses: [_verse(2, 6)],
        ),
        isTrue,
      );
      expect(
        provider.isPageInPlaybackRange(
          99,
          mushafId: 6,
          pageVerses: [_verse(2, 9)],
        ),
        isFalse,
      );

      // Non-604 mushaf without pageVerses falls back to _basePageNumber.
      await harness.waitForNextLoad(
        () => provider.playPage(
          mushafId: 6,
          pageNumber: 5,
          verses: [_verse(2, 4), _verse(2, 5)],
        ),
      );
      expect(provider.isPageInPlaybackRange(5, mushafId: 6), isTrue);
      expect(provider.isPageInPlaybackRange(6, mushafId: 6), isFalse);
    },
  );

  test(
    'cancelRangeLoopToDefault stops active range loop, resets to continuous, persists, and notifies',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );

      await harness.waitForNextLoad(
        () => provider.playPage(
          mushafId: 1,
          pageNumber: 2,
          verses: page2Verses,
        ),
      );
      expect(provider.isPlaying, isTrue);
      expect(provider.currentVerseKey, '2:3');
      expect(harness.lastLoopMode, 2);

      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.cancelRangeLoopToDefault();

      expect(provider.playbackMode, PlaybackMode.continuous);
      expect(provider.isPlaying, isFalse);
      expect(provider.currentVerseKey, isNull);
      expect(harness.lastLoopMode, 0);
      expect(notifications, greaterThan(0));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('quran_playback_mode'), PlaybackMode.continuous.name);
    },
  );

  test(
    'cancelRangeLoopToDefault resets paused range session so next Play starts fresh',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );
      await harness.waitForNextLoad(
        () => provider.playPage(
          mushafId: 1,
          pageNumber: 2,
          verses: page2Verses,
        ),
      );
      await provider.togglePlayPause(); // pause
      expect(provider.currentVerseKey, '2:3');

      await provider.cancelRangeLoopToDefault();

      expect(provider.playbackMode, PlaybackMode.continuous);
      expect(provider.currentVerseKey, isNull);
      expect(provider.isPlaying, isFalse);
    },
  );

  test(
    'cancelRangeLoopToDefault resets idle repeatRange and is a no-op outside repeatRange',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      var notifications = 0;
      provider.addListener(() => notifications++);

      await provider.cancelRangeLoopToDefault();

      expect(provider.playbackMode, PlaybackMode.continuous);
      expect(notifications, 1);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('quran_playback_mode'), PlaybackMode.continuous.name);

      // No-op when already continuous.
      await provider.cancelRangeLoopToDefault();
      expect(notifications, 1);

      // No-op when in repeatAyah.
      await provider.setPlaybackMode(PlaybackMode.repeatAyah);
      final afterSet = notifications;
      await provider.cancelRangeLoopToDefault();
      expect(provider.playbackMode, PlaybackMode.repeatAyah);
      expect(notifications, afterSet);
    },
  );

  test(
    'cancelRangeLoopToDefault keeps unrelated single-verse preview playing',
    () async {
      await provider.setPlaybackMode(PlaybackMode.repeatRange);
      provider.setPlaybackRange(
        const PlaybackRange(surahId: 2, startVerse: 3, endVerse: 5),
      );
      await harness.waitForNextLoad(
        () => provider.playSingleIndependentVerse('2:1'),
      );
      expect(provider.isPlaying, isTrue);
      expect(provider.currentVerseKey, '2:1');

      await provider.cancelRangeLoopToDefault();

      expect(provider.playbackMode, PlaybackMode.continuous);
      expect(provider.isPlaying, isTrue);
      expect(provider.currentVerseKey, '2:1');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('quran_playback_mode'), PlaybackMode.continuous.name);
    },
  );
}
