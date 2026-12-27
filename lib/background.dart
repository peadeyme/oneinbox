import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' hide Message;

/// Real notifications for new messages (shown while Inzo is in the background).
class Notifier {
  static final _p = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static int _id = 1;

  static Future<void> init() async {
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const ios = DarwinInitializationSettings(requestAlertPermission: true, requestBadgePermission: true, requestSoundPermission: true);
      // Windows: a normal Windows notification (Action Center), like Telegram Desktop
      const windows = WindowsInitializationSettings(appName: 'Inzo', appUserModelId: 'com.peadey.inzo', guid: '8f3b2c1e-5d4a-4e6b-9c7f-2a1b3c4d5e6f');
      await _p.initialize(const InitializationSettings(android: android, iOS: ios, windows: windows));
      if (Platform.isAndroid) {
        await _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      }
      _ready = true;
    } catch (_) {
      _ready = false;
    }
  }

  static DateTime _rang = DateTime(2000);

  /// [quiet]: no sound or buzz (the messenger it came from already rang). Several
  /// messages in a row ring once, not a beep for each.
  static Future<void> show(String title, String body, {bool quiet = false}) async {
    if (!_ready) return;
    final now = DateTime.now();
    final silent = quiet || now.difference(_rang).inSeconds < 4;
    if (!silent) _rang = now;
    try {
      await _p.show(
        _id++,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails('messages', 'پیام‌ها',
              channelDescription: 'New messages', importance: Importance.high, priority: Priority.high, silent: silent, onlyAlertOnce: true),
          iOS: DarwinNotificationDetails(presentSound: !silent),
          windows: const WindowsNotificationDetails(),
        ),
      );
    } catch (_) {}
  }
}

/// Android: a small always-on service keeps Inzo running in the background, so
/// Telegram, Bale and Rubika messages arrive (and notify) even with the app closed.
class StayConnected {
  static bool _inited = false;

  static void _init() {
    if (_inited) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'inzo_connection',
        channelName: 'اتصال Inzo',
        channelDescription: 'Keeps Inzo connected for new messages',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(showNotification: false),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
    _inited = true;
  }

  static Future<void> start() async {
    if (!Platform.isAndroid) return;
    try {
      _init();
      if (await FlutterForegroundTask.isRunningService) return;
      await FlutterForegroundTask.startService(
        serviceId: 4711,
        notificationTitle: 'Inzo',
        notificationText: 'متصل — پیام‌های جدید رو دریافت می‌کنم',
      );
    } catch (_) {}
  }

  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {}
  }
}
