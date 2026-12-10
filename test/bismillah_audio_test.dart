import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/data/quran_foundation_repository.dart';
import 'package:thai_quran_app/models/mushaf_models.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';

class _StubAudioRepository extends QuranFoundationRepository {
  _StubAudioRepository();

  @override
  Future<Map<String, dynamic>> fetchChapterRecitation({
    required int reciterId,
    required int chapterNumber,
  }) async {
    return {
      'audio_url': 'https://download.quranicaudio.com/qdc/test/$reciterId/$chapterNumber.mp3',
      'timestamps': {
        '$chapterNumber:1': {'from': 0, 'to': 3000},
        '$chapterNumber:2': {'from': 3000, 'to': 6000},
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

MediaItem? _mediaTag(AudioSource src) {
  if (src is IndexedAudioSource) return src.tag as MediaItem?;
  if (src is ClippingAudioSource) {
    return (src.tag ?? src.child.tag) as MediaItem?;
  }
  return null;
}

Uri? _sourceUri(AudioSource src) {
  if (src is UriAudioSource) return src.uri;
  if (src is ClippingAudioSource) {
    return src.child.uri;
  }
  return null;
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

  group('MushafAudioProvider Bismillah rules', () {
    test('shouldPrependBismillahForVerse excludes Surah 1, Surah 9, non-first verses, and Hifz mode', () {
      expect(
        MushafAudioProvider.shouldPrependBismillahForVerse(
          surahNumber: 2,
          verseNumber: 1,
          prependBismillah: true,
        ),
        isTrue,
      );
      expect(
        MushafAudioProvider.shouldPrependBismillahForVerse(
          surahNumber: 112,
          verseNumber: 1,
          prependBismillah: true,
        ),
        isTrue,
      );
      expect(
        MushafAudioProvider.shouldPrependBismillahForVerse(
          surahNumber: 1,
          verseNumber: 1,
          prependBismillah: true,
        ),
        isFalse,
      );
      expect(
        MushafAudioProvider.shouldPrependBismillahForVerse(
          surahNumber: 9,
          verseNumber: 1,
          prependBismillah: true,
        ),
        isFalse,
      );
      expect(
        MushafAudioProvider.shouldPrependBismillahForVerse(
          surahNumber: 2,
          verseNumber: 2,
          prependBismillah: true,
        ),
        isFalse,
      );
      expect(
        MushafAudioProvider.shouldPrependBismillahForVerse(
          surahNumber: 2,
          verseNumber: 1,
          prependBismillah: false,
        ),
        isFalse,
      );
    });

    test('prepends Bismillah (1:1) before every verse 1 on multi-surah Juz Amma page and maps indices', () async {
      final provider = MushafAudioProvider(audioRepository: _StubAudioRepository());
      addTearDown(provider.dispose);

      final result = await provider.buildAudioSourcesForTest(
        [_verse(112, 1), _verse(112, 2), _verse(113, 1), _verse(114, 1)],
        prependBismillah: true,
      );

      final ids = result.sources.map((s) => _mediaTag(s)?.id).toList();
      expect(ids, [
        '112:1_bismillah',
        '112:1',
        '112:2',
        '113:1_bismillah',
        '113:1',
        '114:1_bismillah',
        '114:1',
      ]);
      expect(result.sourceToPlaylistIndex, [0, 0, 1, 2, 2, 3, 3]);
    });

    test('does not prepend Bismillah for Surah 1, Surah 9, or Hifz mode (prependBismillah: false)', () async {
      final provider = MushafAudioProvider(audioRepository: _StubAudioRepository());
      addTearDown(provider.dispose);

      final surah1And9 = await provider.buildAudioSourcesForTest(
        [_verse(1, 1), _verse(9, 1)],
        prependBismillah: true,
      );
      expect(
        surah1And9.sources.map((s) => _mediaTag(s)?.id).toList(),
        ['1:1', '9:1'],
      );
      expect(surah1And9.sourceToPlaylistIndex, [0, 1]);

      final hifzRange = await provider.buildAudioSourcesForTest(
        [_verse(2, 1), _verse(2, 2)],
        prependBismillah: false,
      );
      expect(
        hifzRange.sources.map((s) => _mediaTag(s)?.id).toList(),
        ['2:1', '2:2'],
      );
      expect(hifzRange.sourceToPlaylistIndex, [0, 1]);
    });

    test('routes all 14 supported reciters directly to EveryAyah per-verse MP3s with Bismillah while preserving chapter-recitation helper', () async {
      expect(MushafAudioProvider.chapterRecitationIncludesBismillah(13), isTrue);
      expect(MushafAudioProvider.chapterRecitationIncludesBismillah(7), isFalse);

      expect(kSupportedReciters.length, 14);
      for (final reciter in kSupportedReciters) {
        expect(
          MushafAudioProvider.shouldPreferPerVerseAudio(reciter.id),
          isTrue,
          reason: 'Expected reciter ${reciter.id} (${reciter.name}) to prefer per-verse audio',
        );
      }
      expect(MushafAudioProvider.shouldPreferPerVerseAudio(201), isTrue);
      for (final removedId in [1, 5, 19, 158, 9999]) {
        expect(MushafAudioProvider.shouldPreferPerVerseAudio(removedId), isFalse);
      }

      // Even when chapter repo succeeds, Ghamdi (13), Tunaiji (161), and
      // Dr. Ayman Sowaid (201) resolve directly to EveryAyah per-verse MP3s
      // and prepend 001001.mp3 before 2:1.
      final chapterRepo = _StubAudioRepository();
      final ghamdiProvider = MushafAudioProvider(audioRepository: chapterRepo);
      addTearDown(ghamdiProvider.dispose);
      await ghamdiProvider.setReciterId(13, reloadIfActive: false);

      final ghamdiSources = await ghamdiProvider.buildAudioSourcesForTest(
        [_verse(2, 1), _verse(2, 2)],
        prependBismillah: true,
      );
      expect(
        ghamdiSources.sources.map((s) => _mediaTag(s)?.id).toList(),
        ['2:1_bismillah', '2:1', '2:2'],
      );
      expect(
        ghamdiSources.sources.map((s) => _sourceUri(s)?.toString()).toList(),
        [
          'https://everyayah.com/data/Ghamadi_40kbps/001001.mp3',
          'https://everyayah.com/data/Ghamadi_40kbps/002001.mp3',
          'https://everyayah.com/data/Ghamadi_40kbps/002002.mp3',
        ],
      );

      final tunaijiProvider = MushafAudioProvider(audioRepository: chapterRepo);
      addTearDown(tunaijiProvider.dispose);
      await tunaijiProvider.setReciterId(161, reloadIfActive: false);

      final tunaijiSources = await tunaijiProvider.buildAudioSourcesForTest(
        [_verse(2, 1), _verse(2, 2)],
        prependBismillah: true,
      );
      expect(
        tunaijiSources.sources.map((s) => _mediaTag(s)?.id).toList(),
        ['2:1_bismillah', '2:1', '2:2'],
      );
      expect(
        tunaijiSources.sources.map((s) => _sourceUri(s)?.toString()).toList(),
        [
          'https://everyayah.com/data/khalefa_al_tunaiji_64kbps/001001.mp3',
          'https://everyayah.com/data/khalefa_al_tunaiji_64kbps/002001.mp3',
          'https://everyayah.com/data/khalefa_al_tunaiji_64kbps/002002.mp3',
        ],
      );

      final sowaidProvider = MushafAudioProvider(audioRepository: chapterRepo);
      addTearDown(sowaidProvider.dispose);
      await sowaidProvider.setReciterId(201, reloadIfActive: false);

      final sowaidSources = await sowaidProvider.buildAudioSourcesForTest(
        [_verse(2, 1), _verse(2, 2)],
        prependBismillah: true,
      );
      expect(
        sowaidSources.sources.map((s) => _mediaTag(s)?.id).toList(),
        ['2:1_bismillah', '2:1', '2:2'],
      );
      expect(
        sowaidSources.sources.map((s) => _sourceUri(s)?.toString()).toList(),
        [
          'https://everyayah.com/data/Ayman_Sowaid_64kbps/001001.mp3',
          'https://everyayah.com/data/Ayman_Sowaid_64kbps/002001.mp3',
          'https://everyayah.com/data/Ayman_Sowaid_64kbps/002002.mp3',
        ],
      );
    });

    test('playPage maps initialIndex past Bismillah when starting on verse 2, while playRange omits Bismillah', () async {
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
                onListen: (_, sink) {
                  eventSink = sink;
                },
                onCancel: (_) {
                  eventSink = null;
                },
              ),
            );
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(
              MethodChannel('com.ryanheise.just_audio.methods.$id'),
              (playerCall) async {
                if (playerCall.method == 'load') {
                  final args = Map<String, dynamic>.from(playerCall.arguments as Map);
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
                  final args = Map<String, dynamic>.from(playerCall.arguments as Map);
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

      final provider = MushafAudioProvider(audioRepository: _StubAudioRepository());
      addTearDown(provider.dispose);

      // Mushaf page starting at verse 1 -> Bismillah (source 0) + 2:1 (source 1) + 2:2 (source 2)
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
      expect(lastSourceCount, 3);
      expect(lastInitialIndex, 0);
      expect(provider.currentVerseKey, '2:1');

      // Advancing from Bismillah (0) to 2:1 (1) keeps currentVerseKey on '2:1'
      eventSink?.success(<String, dynamic>{
        'processingState': 3,
        'updateTime': DateTime.now().millisecondsSinceEpoch,
        'updatePosition': 0,
        'bufferedPosition': 0,
        'duration': 3000000,
        'currentIndex': 1,
      });
      await Future<void>.delayed(Duration.zero);
      expect(provider.currentVerseKey, '2:1');

      // nextVerse from 2:1 jumps to source index 2 (2:2)
      await provider.nextVerse();
      await Future<void>.delayed(Duration.zero);
      expect(seeks.last, 2);
      expect(provider.currentVerseKey, '2:2');

      // Mushaf page starting at verse 2 -> initialIndex jumps directly to source index 2 (2:2)
      loadCompleter = Completer<void>();
      unawaited(
        provider.playPage(
          mushafId: 1,
          pageNumber: 2,
          verses: [_verse(2, 1), _verse(2, 2)],
          startVerseIndex: 1,
        ),
      );
      await loadCompleter!.future;
      await Future<void>.delayed(Duration.zero);
      expect(lastSourceCount, 3);
      expect(lastInitialIndex, 2);
      expect(provider.currentVerseKey, '2:2');

      // previousVerse from 2:2 jumps to source index 0 (Bismillah for 2:1)
      await provider.previousVerse();
      await Future<void>.delayed(Duration.zero);
      expect(seeks.last, 0);
      expect(provider.currentVerseKey, '2:1');

      // Hifz mode playRange -> NO Bismillah prepended (2 sources only)
      loadCompleter = Completer<void>();
      unawaited(provider.playRange('2', [1, 2]));
      await loadCompleter!.future;
      await Future<void>.delayed(Duration.zero);
      expect(lastSourceCount, 2);
      expect(lastInitialIndex, 0);
      expect(provider.currentVerseKey, '2:1');
    });
  });
}
