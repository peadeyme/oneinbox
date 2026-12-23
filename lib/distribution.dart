import 'dart:io' show Platform;
import 'dart:math';

import 'server.dart';

export 'server.dart' show ApiError, Server, AppInfo, InboxNote;

/// Where this build is published, chosen at build time:
///   flutter build apk --dart-define=STORE=playstore   (playstore | direct)
///   iOS builds default to appstore, Windows to windows, Android to direct.
/// (0.51: no Bazaar or Myket — Android is Google Play, or the APK from inzo.chat.)
enum AppStore { direct, playstore, appstore, windows }

/// How a purchase is paid in this build.
enum PayRoute {
  /// Our own payment page in the browser (ZarinPal or card-to-card), then back to the app.
  web,

  /// Google Play and App Store builds: nothing is sold inside the app (their rules want their own
  /// billing for that). People buy on the website; the app only shows what the account has.
  none,
}

class Distribution {
  static const _store = String.fromEnvironment('STORE');

  /// App Store builds may link to web checkout only where Apple allows it
  /// (e.g. the US storefront). Off unless the build turns it on.
  static const appStoreLinkOut = bool.fromEnvironment('APPSTORE_LINKOUT');

  static AppStore get store {
    switch (_store) {
      case 'playstore':
        return AppStore.playstore;
      case 'appstore':
        return AppStore.appstore;
      case 'windows':
        return AppStore.windows;
      case 'direct':
        return AppStore.direct;
    }
    if (Platform.isIOS || Platform.isMacOS) return AppStore.appstore;
    if (Platform.isWindows) return AppStore.windows;
    return AppStore.direct;
  }

  static PayRoute get payRoute => switch (store) {
        AppStore.playstore => PayRoute.none,
        AppStore.appstore => appStoreLinkOut ? PayRoute.web : PayRoute.none,
        AppStore.direct || AppStore.windows => PayRoute.web,
      };

  /// This build may sell (the APK from the website and Windows).
  static bool get sells => payRoute == PayRoute.web;

  static bool get isAppStore => store == AppStore.appstore;
}

/// Addresses of the Inzo services.
class Links {
  static const site = 'https://inzo.chat';
  static const api = 'https://api.inzochat.ir';
  static const pay = 'https://pay.inzochat.ir';
  static const shopsDomain = 'inzoshop.ir';
  static const shopsCname = 'stores.inzoshop.ir';
  static const supportEmail = 'support@inzo.chat';

  /// Deep link the payment page sends people back with: inzo://paid?ref=...&item=...
  static const scheme = 'inzo';

  static String legal(String page, bool fa) => fa ? '$site/$page' : '$site/en/$page';
}

/// Account + purchases backend (api.inzochat.ir). A build made with
/// --dart-define=MOCK_BACKEND=true simulates everything on the phone instead.
class Backend {
  static const live = !bool.fromEnvironment('MOCK_BACKEND');
  static bool get mock => !live;

  /// Code that works in the simulated backend (and for the App Review test account).
  static const demoCode = '12345';
  static const reviewPhone = '09000000000';

  /// Sample shop for the App Review account. Live: comes from the server
  /// (GET $api/config -> review_demo) so it can be switched off without an update.
  static bool reviewDemo = true;

  static final _rnd = Random.secure();

  /// How many digits the code just sent has (the server says; one from before 0.83 sends five).
  static int codeDigits = 5;

  /// Sends a login code. Throws [ApiError] with a message to show.
  static Future<void> requestCode(String phone) async {
    if (mock) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      return;
    }
    final j = await Server.call('POST', '/auth/code', body: {'phone': phone}, auth: false);
    codeDigits = (j['digits'] as num?)?.toInt() ?? 5;
  }

  /// Checks the code. Returns the account from the server (live) or an empty
  /// map (simulated); null when the code is wrong.
  static Future<Map<String, dynamic>?> verify(String phone, String code, {String? ref}) async {
    if (mock) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return code == demoCode ? <String, dynamic>{} : null;
    }
    try {
      final j = await Server.call('POST', '/auth/verify', body: {'phone': phone, 'code': code, if ((ref ?? '').isNotEmpty) 'ref': ref}, auth: false);
      await Server.setToken(j['token'] as String?);
      return j['user'] is Map ? Map<String, dynamic>.from(j['user'] as Map) : <String, dynamic>{};
    } on ApiError catch (e) {
      if (e.code == 'wrong_code') return null;
      if (e.code == 'too_many_devices') throw TooManyDevices.from(e);
      rethrow;
    }
  }

  /// After [TooManyDevices]: signs the chosen devices out and signs in here.
  static Future<Map<String, dynamic>> replaceDevices(String pending, List<String> drop) async {
    try {
      final j = await Server.call('POST', '/auth/replace', body: {'pending': pending, 'drop': drop}, auth: false);
      await Server.setToken(j['token'] as String?);
      return j['user'] is Map ? Map<String, dynamic>.from(j['user'] as Map) : <String, dynamic>{};
    } on ApiError catch (e) {
      if (e.code == 'too_many_devices') throw TooManyDevices.from(e);
      rethrow;
    }
  }

  /// The devices this number is signed in on, and how many it may be.
  /// (limit, devices, until when this device may sign out only itself and newer ones — null = settled).
  static Future<(int, List<SignedDevice>, DateTime?)> devices() async {
    final j = await Server.call('GET', '/sessions');
    final list = ((j['list'] as List?) ?? const []).map((e) => SignedDevice.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    final settle = (j['settleAt'] as num?)?.toInt();
    return ((j['limit'] as num?)?.toInt() ?? 3, list, settle == null ? null : DateTime.fromMillisecondsSinceEpoch(settle));
  }

  static Future<void> dropDevice(String id) => Server.call('DELETE', '/sessions/$id');

  /// Starts a purchase on the server; returns (token, payment page address).
  static Future<(String, String)> checkout(String itemId, {String? coupon}) async {
    if (mock) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
      final t = List.generate(24, (_) => chars[_rnd.nextInt(chars.length)]).join();
      return (t, checkoutUrl(t, itemId));
    }
    final j = await Server.call('POST', '/checkout', body: {'item': itemId, if ((coupon ?? '').isNotEmpty) 'coupon': coupon});
    final t = j['token'] as String;
    return (t, (j['url'] as String?) ?? checkoutUrl(t, itemId));
  }

  /// Where a checkout stands: (status, user json).
  static Future<(String, Map<String, dynamic>?)> checkoutStatus(String token) async {
    final j = await Server.call('GET', '/checkout/$token');
    return ((j['status'] ?? 'pending').toString(), j['user'] is Map ? Map<String, dynamic>.from(j['user'] as Map) : null);
  }

  static String checkoutUrl(String token, String itemId) => '${Links.pay}/checkout?t=$token&item=$itemId';

  static Future<void> signOut() async {
    if (live && Server.hasSession) {
      try {
        await Server.call('POST', '/auth/logout');
      } catch (_) {}
    }
    await Server.setToken(null);
  }

  /// [code]: the SMS code sent to this number just now (the server asks for it).
  static Future<void> deleteAccount([String? code]) async {
    if (mock) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      return;
    }
    if (Server.hasSession) await Server.call('DELETE', '/account', body: {'code': code ?? ''});
    await Server.setToken(null);
  }
}

/// A device this phone number is signed in on.
class SignedDevice {
  SignedDevice({required this.id, required this.name, required this.platform, required this.version, required this.lastSeen, required this.current, this.since});
  final String id;
  final String name;
  final String platform;
  final String version;
  final DateTime lastSeen;
  final bool current;
  /// When it signed in (for the 14-day rule).
  final DateTime? since;

  factory SignedDevice.fromJson(Map<String, dynamic> j) => SignedDevice(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        platform: (j['platform'] ?? '').toString(),
        version: (j['version'] ?? '').toString(),
        lastSeen: DateTime.fromMillisecondsSinceEpoch((j['lastSeen'] as num?)?.toInt() ?? 0),
        current: j['current'] == true,
        since: j['since'] is num ? DateTime.fromMillisecondsSinceEpoch((j['since'] as num).toInt()) : null,
      );
}

/// The number is already signed in on its limit of devices: pick which to sign out.
class TooManyDevices implements Exception {
  TooManyDevices(this.pending, this.limit, this.devices, this.message, {this.locked = false});
  /// A new device may not sign others out (14-day rule): only an old device or support can.
  final bool locked;
  final String pending;
  final int limit;
  final List<SignedDevice> devices;
  final String message;

  factory TooManyDevices.from(ApiError e) => TooManyDevices(
        (e.data['pending'] ?? '').toString(),
        (e.data['limit'] as num?)?.toInt() ?? 3,
        ((e.data['devices'] as List?) ?? const []).map((x) => SignedDevice.fromJson(Map<String, dynamic>.from(x as Map))).toList(),
        e.message,
        locked: e.data['locked'] == true,
      );
}

/// Something that can be bought: a package or an AI pack.
class PayItem {
  const PayItem({required this.id, required this.titleFa, required this.titleEn, required this.price, this.months = 0, this.aiMessages = 0});

  /// m3 / m6 / m12 for packages, ai500 / ai1500 / ai5000 for AI packs.
  final String id;
  final String titleFa;
  final String titleEn;
  final int price;
  final int months;
  final int aiMessages;

  bool get isPlan => months > 0;
}
