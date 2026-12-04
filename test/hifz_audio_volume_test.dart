import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/providers/mushaf_audio_provider.dart';
import 'package:thai_quran_app/services/system_volume_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const volumeChannel = MethodChannel('com.thaiquran.app/system_volume');
  const justAudioChannel = MethodChannel('com.ryanheise.just_audio.methods');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(volumeChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(justAudioChannel, null);
  });

  group('SystemVolumeService', () {
    test('reads and raises Android system media volume from 0.0', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      double mockSystemVol = 0.0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(volumeChannel, (call) async {
        if (call.method == 'getVolume') {
          return mockSystemVol;
        }
        if (call.method == 'setVolume') {
          mockSystemVol = ((call.arguments as Map)['volume'] as num).toDouble();
          return true;
        }
        return null;
      });

      expect(await SystemVolumeService.getVolume(), 0.0);
      final ok = await SystemVolumeService.setVolume(0.75);
      expect(ok, isTrue);
      expect(mockSystemVol, closeTo(0.75, 0.0001));
      expect(await SystemVolumeService.getVolume(), closeTo(0.75, 0.0001));
    });

    test('clamps iOS system volume to [0.06, 0.94] when shutter mode avoids boundary snap', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final recorded = <double>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(volumeChannel, (call) async {
        if (call.method == 'setVolume') {
          recorded.add(((call.arguments as Map)['volume'] as num).toDouble());
          return true;
        }
        return null;
      });

      await SystemVolumeService.setVolume(0.0, avoidIosBoundarySnap: true);
      await SystemVolumeService.setVolume(1.0, avoidIosBoundarySnap: true);
      await SystemVolumeService.setVolume(0.5, avoidIosBoundarySnap: true);
      await SystemVolumeService.setVolume(1.0, avoidIosBoundarySnap: false);

      expect(recorded, [0.06, 0.94, 0.5, 1.0]);
    });
  });

  group('MushafAudioProvider.playRange state transitions', () {
    test('does not emit spurious idle reset before loading when starting playRange', () async {
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        justAudioChannel,
        (call) async {
          if (call.method == 'init') {
            final id = (call.arguments as Map)['id']?.toString();
            if (id != null) {
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                  .setMockMethodCallHandler(
                MethodChannel('com.ryanheise.just_audio.methods.$id'),
                (playerCall) async {
                  if (playerCall.method == 'load') {
                    throw PlatformException(code: 'test_abort');
                  }
                  return <String, dynamic>{};
                },
              );
            }
          }
          return <String, dynamic>{};
        },
      );
      final provider = MushafAudioProvider();
      addTearDown(provider.dispose);

      final states = <({bool isPlaying, bool isLoading, String? verseKey})>[];
      provider.addListener(() {
        states.add((
          isPlaying: provider.isPlaying,
          isLoading: provider.isLoading,
          verseKey: provider.currentVerseKey,
        ));
      });

      // Trigger playRange; in unit tests without native just_audio it will
      // eventually fail/stop, but the initial transition must immediately enter
      // loading with currentVerseKey set rather than emitting an idle stop first.
      final future = provider.playRange('1', [1, 2]);
      expect(states, isNotEmpty);
      expect(states.first.isLoading, isTrue);
      expect(states.first.verseKey, '1:1');

      await future.catchError((_) {});
    });
  });
}
