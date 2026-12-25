import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

const String notificationChannelId = 'translation_download_channel';
const String notificationChannelName = 'Translation Downloads';

const String offlineDownloadProgressChannelId = 'offline_downloads_channel';
const String offlineDownloadProgressChannelName = 'Offline Downloads';
const String offlineDownloadProgressChannelDescription =
    'Shows progress for offline Mushaf and Tafsir downloads';

const String offlineDownloadStatusChannelId =
    'offline_downloads_status_channel';
const String offlineDownloadStatusChannelName = 'Offline Download Status';
const String offlineDownloadStatusChannelDescription =
    'Notifications when offline Mushaf or Tafsir downloads finish';

const int tafsirDownloadNotificationId = 4101;
const int mushafDownloadNotificationId = 4102;

enum DownloadNotificationKind {
  progress,
  complete,
  failed,
  cancelled,
}

@visibleForTesting
class DownloadNotificationEvent {
  final DownloadNotificationKind kind;
  final int id;
  final String? title;
  final String? body;
  final int? progress;
  final int? maxProgress;

  const DownloadNotificationEvent({
    required this.kind,
    required this.id,
    this.title,
    this.body,
    this.progress,
    this.maxProgress,
  });
}

@visibleForTesting
void Function(DownloadNotificationEvent event)?
    debugDownloadNotificationObserver;

@visibleForTesting
bool debugSkipPlatformNotificationPlugin = false;

bool _notificationsInitialized = false;
Future<void>? _notificationsInitFuture;

@visibleForTesting
void debugResetDownloadNotificationsForTest() {
  _notificationsInitialized = false;
  _notificationsInitFuture = null;
  debugDownloadNotificationObserver = null;
  debugSkipPlatformNotificationPlugin = false;
}

Future<void> initializeDownloadService() async {
  await ensureDownloadNotificationsInitialized();
}

Future<void> ensureDownloadNotificationsInitialized() async {
  if (_notificationsInitialized || debugSkipPlatformNotificationPlugin) {
    return;
  }
  final inFlight = _notificationsInitFuture;
  if (inFlight != null) {
    await inFlight;
    return;
  }

  final completer = Completer<void>();
  _notificationsInitFuture = completer.future;
  try {
    const androidSettings = AndroidInitializationSettings('ic_notification');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestSoundPermission: false,
      requestBadgePermission: false,
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );
    await flutterLocalNotificationsPlugin.initialize(initSettings);
    _notificationsInitialized = true;
  } on MissingPluginException {
    // Headless unit/widget test environments without native platform channels.
  } catch (e) {
    debugPrint('Error initializing download notifications: $e');
  } finally {
    _notificationsInitFuture = null;
    if (!completer.isCompleted) {
      completer.complete();
    }
  }
}

Future<bool> requestAndroidNotificationPermission() async {
  if (debugSkipPlatformNotificationPlugin) return true;
  try {
    final androidPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      final granted = await androidPlugin.requestNotificationsPermission();
      return granted ?? false;
    }
  } on MissingPluginException {
    return false;
  } catch (e) {
    debugPrint('Error requesting Android notification permission: $e');
  }
  return false;
}

Future<bool> requestNotificationPermission() async {
  if (debugSkipPlatformNotificationPlugin) return true;
  try {
    await ensureDownloadNotificationsInitialized();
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
  } on MissingPluginException {
    return false;
  } catch (e) {
    debugPrint('Error requesting notification permission: $e');
  }
  return false;
}

/// Throttles progress notifications by item delta and elapsed wall time so
/// Android's notification shade stays responsive without flooding updates.
class DownloadNotificationThrottler {
  final int minStepDelta;
  final Duration minInterval;

  int? _lastNotifiedCount;
  DateTime? _lastNotifiedAt;

  DownloadNotificationThrottler({
    this.minStepDelta = 5,
    this.minInterval = const Duration(milliseconds: 500),
  });

  bool get hasEmitted => _lastNotifiedAt != null;

  bool shouldEmit(int currentCount, {DateTime? now}) {
    final timestamp = now ?? DateTime.now();
    final lastCount = _lastNotifiedCount;
    final lastAt = _lastNotifiedAt;
    if (lastCount == null || lastAt == null) {
      _lastNotifiedCount = currentCount;
      _lastNotifiedAt = timestamp;
      return true;
    }
    if ((currentCount - lastCount) >= minStepDelta ||
        timestamp.difference(lastAt) >= minInterval) {
      _lastNotifiedCount = currentCount;
      _lastNotifiedAt = timestamp;
      return true;
    }
    return false;
  }

  void markEmitted(int currentCount, {DateTime? now}) {
    _lastNotifiedCount = currentCount;
    _lastNotifiedAt = now ?? DateTime.now();
  }
}

Future<void> showDownloadProgressNotification({
  required int id,
  required String title,
  required String body,
  required int progress,
  required int maxProgress,
}) async {
  final clampedMax = maxProgress > 0 ? maxProgress : 1;
  final clampedProgress = progress.clamp(0, clampedMax);
  debugDownloadNotificationObserver?.call(
    DownloadNotificationEvent(
      kind: DownloadNotificationKind.progress,
      id: id,
      title: title,
      body: body,
      progress: clampedProgress,
      maxProgress: clampedMax,
    ),
  );
  if (debugSkipPlatformNotificationPlugin) return;

  try {
    await ensureDownloadNotificationsInitialized();
    final androidDetails = AndroidNotificationDetails(
      offlineDownloadProgressChannelId,
      offlineDownloadProgressChannelName,
      channelDescription: offlineDownloadProgressChannelDescription,
      importance: Importance.low,
      priority: Priority.low,
      onlyAlertOnce: true,
      showProgress: true,
      maxProgress: clampedMax,
      progress: clampedProgress,
      ongoing: true,
      autoCancel: false,
      playSound: false,
      enableVibration: false,
      showWhen: false,
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: false,
      presentBanner: false,
      presentSound: false,
      presentList: false,
    );
    await flutterLocalNotificationsPlugin.show(
      id,
      title,
      body,
      NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
        macOS: darwinDetails,
      ),
    );
  } on MissingPluginException {
    // Safe no-op in headless tests.
  } catch (e) {
    debugPrint('Error showing download progress notification: $e');
  }
}

Future<void> _showDownloadStatusNotification({
  required DownloadNotificationKind kind,
  required int id,
  required String title,
  required String body,
  required String errorContext,
}) async {
  debugDownloadNotificationObserver?.call(
    DownloadNotificationEvent(
      kind: kind,
      id: id,
      title: title,
      body: body,
    ),
  );
  if (debugSkipPlatformNotificationPlugin) return;

  try {
    await ensureDownloadNotificationsInitialized();
    // Clear the ongoing progress notification first so the status alert
    // renders cleanly with default importance and can be swiped away.
    await flutterLocalNotificationsPlugin.cancel(id);
    const androidDetails = AndroidNotificationDetails(
      offlineDownloadStatusChannelId,
      offlineDownloadStatusChannelName,
      channelDescription: offlineDownloadStatusChannelDescription,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      ongoing: false,
      autoCancel: true,
      showWhen: true,
    );
    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBanner: true,
      presentSound: true,
      presentList: true,
    );
    await flutterLocalNotificationsPlugin.show(
      id,
      title,
      body,
      const NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
        macOS: darwinDetails,
      ),
    );
  } on MissingPluginException {
    // Safe no-op in headless tests.
  } catch (e) {
    debugPrint('Error showing download $errorContext notification: $e');
  }
}

Future<void> showDownloadCompleteNotification({
  required int id,
  required String title,
  required String body,
}) =>
    _showDownloadStatusNotification(
      kind: DownloadNotificationKind.complete,
      id: id,
      title: title,
      body: body,
      errorContext: 'complete',
    );

Future<void> showDownloadFailedNotification({
  required int id,
  required String title,
  required String body,
}) =>
    _showDownloadStatusNotification(
      kind: DownloadNotificationKind.failed,
      id: id,
      title: title,
      body: body,
      errorContext: 'failed',
    );

Future<void> cancelDownloadNotification(int id) async {
  debugDownloadNotificationObserver?.call(
    DownloadNotificationEvent(
      kind: DownloadNotificationKind.cancelled,
      id: id,
    ),
  );
  if (debugSkipPlatformNotificationPlugin) return;

  try {
    await ensureDownloadNotificationsInitialized();
    await flutterLocalNotificationsPlugin.cancel(id);
  } on MissingPluginException {
    // Safe no-op in headless tests.
  } catch (e) {
    debugPrint('Error cancelling download notification: $e');
  }
}
