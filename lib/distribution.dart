import 'dart:io' show Platform;
import 'dart:math';

/// Where this build is published, chosen at build time:
///   flutter build apk --dart-define=STORE=bazaar   (bazaar | myket | playstore | direct)
///   iOS builds default to appstore, Windows to windows, Android to direct.
enum AppStore { direct, bazaar, myket, playstore, appstore, windows }

/// How a purchase is paid in this build.
enum PayRoute {
  /// Our own payment page in the browser (ZarinPal / BalePay), then back to the app.
  web,
  bazaar,
  myket,
  googlePlay,
  apple,
}

class Distribution {
  static const _store = String.fromEnvironment('STORE');

  /// App Store builds may link to web checkout only where Apple allows it
  /// (e.g. the US storefront). Off unless the build turns it on.
  static const appStoreLinkOut = bool.fromEnvironment('APPSTORE_LINKOUT');

  static AppStore get store {
    switch (_store) {
      case 'bazaar':
        return AppStore.bazaar;
      case 'myket':
        return AppStore.myket;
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
        AppStore.bazaar => PayRoute.bazaar,
        AppStore.myket => PayRoute.myket,
        AppStore.playstore => PayRoute.googlePlay,
        AppStore.appstore => appStoreLinkOut ? PayRoute.web : PayRoute.apple,
        AppStore.direct || AppStore.windows => PayRoute.web,
      };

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

/// Account + purchases backend. Until the server is live (built without
/// --dart-define=LIVE_BACKEND=true) everything is simulated on the phone.
class Backend {
  static const live = bool.fromEnvironment('LIVE_BACKEND');
  static bool get mock => !live;

  /// Code that works in the simulated backend (and for the App Review test account).
  static const demoCode = '12345';
  static const reviewPhone = '09000000000';

  /// Sample shop for the App Review account. Live: comes from the server
  /// (GET $api/config -> review_demo) so it can be switched off without an update.
  static bool reviewDemo = true;

  static final _rnd = Random.secure();

  static Future<void> requestCode(String phone) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    // live: POST $api/auth/code {phone}
  }

  /// Returns true when the code is right.
  static Future<bool> verify(String phone, String code) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    // live: POST $api/auth/verify {phone, code} -> session token
    return code == demoCode;
  }

  /// One-time token so the payment page already knows who is paying.
  static Future<String> checkoutToken(String itemId) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    // live: POST $api/checkout {item} -> token
    const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
    return List.generate(24, (_) => chars[_rnd.nextInt(chars.length)]).join();
  }

  static String checkoutUrl(String token, String itemId) => '${Links.pay}/checkout?t=$token&item=$itemId';

  static Future<void> deleteAccount() async {
    await Future<void>.delayed(const Duration(milliseconds: 800));
    // live: DELETE $api/account
  }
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
