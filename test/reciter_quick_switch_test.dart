import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/providers/settings_provider.dart';
import 'package:thai_quran_app/widgets/reciter_picker_sheet.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsProvider reciter support', () {
    test(
      'reciterDisplayName returns Thai and English names based on languageCode',
      () async {
        SharedPreferences.setMockInitialValues({'languageCode': 'th'});
        final thProvider = await _createAndLoadSettings();
        addTearDown(thProvider.dispose);

        expect(thProvider.reciterId, 7);
        expect(thProvider.reciterDisplayName, 'มิชารี รอชิด อัลอะฟาซี');

        await thProvider.setReciterId(201);
        expect(thProvider.reciterDisplayName, 'ดร.อัยมัน รุชดี สุวัยดฺ');

        await thProvider.setReciterId(159);
        expect(thProvider.reciterDisplayName, 'มาฮิร อัล-มุอัยกิลี');

        await thProvider.setReciterId(2);
        expect(thProvider.reciterDisplayName, 'อับดุลบาซิต อับดุศศอมัด (มุร็อตตัล)');

        await thProvider.setReciterId(13);
        expect(thProvider.reciterDisplayName, 'สะอัด อัลฆอมิดี');

        await thProvider.setReciterId(3);
        expect(thProvider.reciterDisplayName, 'อับดุรเราะฮ์มาน อัส-สุดัยส์');

        SharedPreferences.setMockInitialValues({
          'languageCode': 'en',
          'selected_reciter_id': 6,
        });
        final enProvider = await _createAndLoadSettings();
        addTearDown(enProvider.dispose);

        expect(enProvider.reciterId, 6);
        expect(enProvider.reciterDisplayName, 'Mahmoud Khalil Al-Husary');
      },
    );

    test(
      'setReciterId persists selected_reciter_id and settingsUpdatedAt without Supabase',
      () async {
        SharedPreferences.setMockInitialValues({});
        final first = await _createAndLoadSettings();

        await first.setReciterId(4);
        expect(first.reciterId, 4);
        first.dispose();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt('selected_reciter_id'), 4);
        expect(prefs.getString('settingsUpdatedAt'), isNotNull);

        final reloaded = await _createAndLoadSettings();
        addTearDown(reloaded.dispose);
        expect(reloaded.reciterId, 4);
      },
    );

    test(
      'kSupportedReciters contains 14 unique reciters (9 murattal, 5 learning) with Alafasy first',
      () {
        expect(kSupportedReciters.length, 14);
        expect(kSupportedReciters.first.id, 7);
        expect(kSupportedReciters.map((r) => r.id).toSet().length, 14);
        expect(
          kSupportedReciters.map((r) => r.everyAyahFolder).toSet().length,
          14,
        );
        expect(
          kSupportedReciters
              .where((r) => r.category == ReciterCategory.murattal)
              .length,
          9,
        );
        expect(
          kSupportedReciters
              .where((r) => r.category == ReciterCategory.learning)
              .length,
          5,
        );
        for (final removedId in [1, 5, 19, 158]) {
          expect(
            kSupportedReciters.any((r) => r.id == removedId),
            isFalse,
          );
        }
        expect(kSupportedReciters.any((r) => r.id == 201), isTrue);
      },
    );

    test(
      'ReciterOption.previewAudioUrl returns EveryAyah 001002.mp3 URL for all supported reciters',
      () {
        expect(ReciterOption.previewVerseKey, '1:2');
        for (final reciter in kSupportedReciters) {
          expect(
            reciter.previewAudioUrl,
            startsWith('https://everyayah.com/data/'),
          );
          expect(reciter.previewAudioUrl, endsWith('/001002.mp3'));
          expect(
            reciter.previewAudioUrl,
            'https://everyayah.com/data/${reciter.everyAyahFolder}/001002.mp3',
          );
        }
      },
    );
  });

  group('MushafAudioProvider reciter sync', () {
    test('syncReciterFromSettings updates reciterId when idle', () async {
      SharedPreferences.setMockInitialValues({});
      final audio = MushafAudioProvider();
      addTearDown(audio.dispose);

      expect(audio.reciterId, 7);
      audio.syncReciterFromSettings(161);
      await Future<void>.delayed(Duration.zero);

      expect(audio.reciterId, 161);
      expect(audio.currentReciter.id, 161);
    });
  });

  group('ReciterSelectorTile & ReciterPickerSheet widget tests', () {
    testWidgets(
      'renders active Qari name, opens ReciterPickerSheet on tap, and updates reciterId',
      (tester) async {
        SharedPreferences.setMockInitialValues({'languageCode': 'th'});
        final settings = await _createAndLoadSettings();
        addTearDown(settings.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
              ChangeNotifierProxyProvider<SettingsProvider, MushafAudioProvider>(
                create: (_) => MushafAudioProvider(),
                update: (_, s, audio) =>
                    (audio ?? MushafAudioProvider())
                      ..syncReciterFromSettings(s.reciterId),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(16),
                  child: ReciterSelectorTile(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('เสียงผู้อ่านกุรอาน'), findsOneWidget);
        expect(find.text('มิชารี รอชิด อัลอะฟาซี'), findsOneWidget);

        await tester.tap(find.byType(ReciterSelectorTile));
        await tester.pumpAndSettle();

        expect(find.byType(ReciterPickerSheet), findsOneWidget);
        for (final reciter in kSupportedReciters) {
          expect(
            find.descendant(
              of: find.byType(ReciterPickerSheet),
              matching: find.text(reciter.nameTh),
            ),
            findsOneWidget,
          );
        }

        await tester.ensureVisible(find.text('อับดุลบาซิต อับดุศศอมัด (มุร็อตตัล)'));
        await tester.tap(find.text('อับดุลบาซิต อับดุศศอมัด (มุร็อตตัล)'));
        await tester.pumpAndSettle();

        expect(find.byType(ReciterPickerSheet), findsNothing);
        expect(settings.reciterId, 2);
        expect(find.text('อับดุลบาซิต อับดุศศอมัด (มุร็อตตัล)'), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt('selected_reciter_id'), 2);

        final element = tester.element(find.byType(ReciterSelectorTile));
        final audio = Provider.of<MushafAudioProvider>(element, listen: false);
        expect(audio.reciterId, 2);
      },
    );

    testWidgets(
      'ReciterSelectorTile works even without MushafAudioProvider in tree',
      (tester) async {
        SharedPreferences.setMockInitialValues({'languageCode': 'en'});
        final settings = await _createAndLoadSettings();
        addTearDown(settings.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settings,
            child: const MaterialApp(
              home: Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(16),
                  child: ReciterSelectorTile(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Recitation Voice'), findsOneWidget);
        expect(find.text('Mishary Rashid Alafasy'), findsOneWidget);

        await tester.tap(find.byType(ReciterSelectorTile));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Abu Bakr Al-Shatri'));
        await tester.tap(find.text('Abu Bakr Al-Shatri'));
        await tester.pumpAndSettle();

        expect(settings.reciterId, 4);
        expect(find.text('Abu Bakr Al-Shatri'), findsOneWidget);
      },
    );

    testWidgets(
      'Preview button renders on every row on 360px screen without overflow and tapping it does not select reciter or close sheet',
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
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settings,
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => ReciterPickerSheet.show(
                      context,
                      previewPlayerFactory: () => fakePlayer,
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.byType(ReciterPickerSheet), findsOneWidget);
        expect(find.text('ลองฟัง'), findsNWidgets(kSupportedReciters.length));
        for (final reciter in kSupportedReciters) {
          expect(
            find.byKey(ValueKey('reciter_preview_${reciter.id}')),
            findsOneWidget,
          );
        }

        // Tapping preview on AbdulBaset Murattal (id: 2) plays 001002.mp3 without selecting him or closing sheet
        await tester.ensureVisible(find.byKey(const ValueKey('reciter_preview_2')));
        await tester.tap(find.byKey(const ValueKey('reciter_preview_2')));
        await tester.pumpAndSettle();

        expect(
          fakePlayer.lastUrl,
          'https://everyayah.com/data/Abdul_Basit_Murattal_192kbps/001002.mp3',
        );
        expect(fakePlayer.lastTag, isA<MediaItem>());
        expect(find.byType(ReciterPickerSheet), findsOneWidget);
        expect(settings.reciterId, 7);
        expect(find.text('หยุด'), findsOneWidget);
        expect(find.text('ลองฟัง'), findsNWidgets(kSupportedReciters.length - 1));

        // Tapping the same preview button again stops preview
        await tester.tap(find.byKey(const ValueKey('reciter_preview_2')));
        await tester.pumpAndSettle();

        expect(fakePlayer.stopCalls, greaterThanOrEqualTo(1));
        expect(find.text('ลองฟัง'), findsNWidgets(kSupportedReciters.length));
        expect(settings.reciterId, 7);

        // Category filter pills filter down to learning (5) without overflow on 360x640
        expect(find.byKey(const ValueKey('reciter_filter_all')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('reciter_filter_murattal')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('reciter_filter_learning')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('reciter_filter_learning')));
        await tester.pumpAndSettle();

        expect(find.text('ลองฟัง'), findsNWidgets(5));
        expect(find.text('ดร.อัยมัน รุชดี สุวัยดฺ'), findsOneWidget);
        expect(find.text('มิชารี รอชิด อัลอะฟาซี'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _FakePreviewAudioPlayer extends Fake implements AudioPlayer {
  final StreamController<PlayerState> _stateController =
      StreamController<PlayerState>.broadcast();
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
