import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges native OS media volume (Android AudioManager STREAM_MUSIC and
/// iOS AVAudioSession/MPVolumeView) so in-app volume sliders can raise or
/// lower device volume even when hardware volume buttons are intercepted
/// for Hifz remote shutter mode or the phone starts muted at 0.
class SystemVolumeService {
  static const MethodChannel _channel = MethodChannel(
    'com.thaiquran.app/system_volume',
  );

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Returns current OS media volume in [0.0, 1.0], or `null` if unavailable.
  static Future<double?> getVolume() async {
    if (!isSupported) return null;
    try {
      final result = await _channel.invokeMethod<num>('getVolume');
      if (result == null) return null;
      return result.toDouble().clamp(0.0, 1.0);
    } catch (_) {
      return null;
    }
  }

  /// Sets OS media volume in [0.0, 1.0].
  ///
  /// When [avoidIosBoundarySnap] is true on iOS (while VolumeKeyBoard is
  /// observing `outputVolume`), clamps hardware volume to [0.06, 0.94] so
  /// VolumeKeyBoard's 0/1 boundary reset does not snap volume back to 0.5 and
  /// hardware volume buttons remain responsive as shutter triggers.
  static Future<bool> setVolume(
    double volume, {
    bool avoidIosBoundarySnap = false,
  }) async {
    if (!isSupported) return false;
    var target = volume.clamp(0.0, 1.0);
    if (avoidIosBoundarySnap && defaultTargetPlatform == TargetPlatform.iOS) {
      target = target.clamp(0.06, 0.94);
    }
    try {
      final result = await _channel.invokeMethod<bool>('setVolume', {
        'volume': target,
      });
      return result ?? true;
    } catch (_) {
      return false;
    }
  }
}
