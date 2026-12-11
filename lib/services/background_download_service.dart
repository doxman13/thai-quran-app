import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

const String notificationChannelId = 'translation_download_channel';
const String notificationChannelName = 'Translation Downloads';

Future<void> initializeDownloadService() async {
  // All translations are bundled offline-first in assets.
  // Foreground download service is disabled to prevent unnecessary foreground services on Android 14+.
  return;
}

Future<bool> requestAndroidNotificationPermission() async {
  try {
    final androidPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      final granted = await androidPlugin.requestNotificationsPermission();
      return granted ?? false;
    }
  } catch (e) {
    debugPrint('Error requesting Android notification permission: $e');
  }
  return false;
}

Future<bool> requestNotificationPermission() async {
  try {
    final androidPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      return await requestAndroidNotificationPermission();
    }

    final iosPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
    if (iosPlugin != null) {
      final granted = await iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }
  } catch (e) {
    debugPrint('Error requesting notification permission: $e');
  }
  return false;
}
