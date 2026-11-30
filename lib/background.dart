import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart' hide Message;
import 'package:notification_listener_service/notification_event.dart';
import 'package:notification_listener_service/notification_listener_service.dart';

import 'app_state.dart';
import 'data.dart';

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

/// Android: messages from other messengers' notifications (Bale, Rubika, Eitaa,
/// Instagram, WhatsApp PVs) appear in the inbox — no passwords, nothing sent to
/// those apps' servers. Reply works when the app's notification offers "Reply".
class NotifBridge {
  static StreamSubscription<ServiceNotificationEvent>? _sub;
  static final replies = <String, ServiceNotificationEvent>{};

  static const _apps = {
    'ir.nasim': Channel.bl,
    'ai.bale.pwa': Channel.bl,
    'app.rbmain.a': Channel.rb,
    'ir.resaneh1.iptv': Channel.rb,
    'ir.eitaa.messenger': Channel.et,
    'com.instagram.android': Channel.ig,
    'com.whatsapp': Channel.wa,
    'com.whatsapp.w4b': Channel.wa,
  };

  static Future<bool> granted() async {
    if (!Platform.isAndroid) return false;
    try {
      return await NotificationListenerService.isPermissionGranted();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> ask() async {
    if (!Platform.isAndroid) return false;
    try {
      return await NotificationListenerService.requestPermission();
    } catch (_) {
      return false;
    }
  }

  static Future<void> start(AppState store) async {
    if (!Platform.isAndroid || _sub != null) return;
    if (!await granted()) return;
    _sub = NotificationListenerService.notificationsStream.listen((e) {
      final ch = _apps[e.packageName ?? ''];
      if (ch == null || e.hasRemoved == true) return;
      final who = (e.title ?? '').trim();
      final text = (e.content ?? '').trim();
      if (who.isEmpty || text.isEmpty) return;
      final id = 'nb:${ch.id}:$who';
      final cust = store.ensureCustomer(id, who, nameEn: who);
      final conv = store.ensureConversation(id, cust.id, ch);
      // the same notification is often posted twice (update); skip exact repeats
      final last = conv.messages.isEmpty ? null : conv.messages.last;
      if (last != null && last.text == text && DateTime.now().difference(last.at).inSeconds < 20) return;
      if (e.canReply == true) replies[id] = e;
      store.receive(
        conv,
        Message(id: 'nb${DateTime.now().microsecondsSinceEpoch}', sender: Sender.customer, kind: MsgKind.text, text: text, at: DateTime.now()),
        automate: false,
      );
    });
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  /// Sends a reply through the messenger's own notification. False if not possible.
  static Future<bool> reply(String convId, String text) async {
    final e = replies[convId];
    if (e == null) return false;
    try {
      return await e.sendReply(text);
    } catch (_) {
      return false;
    }
  }
}
