import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../store/site.dart';
import '../team.dart';
import 'social_api.dart';

/// The price and stock on a smart DM's product card stay right (29-12): when the product changes,
/// the card at Instagram's side is changed too. Only the shop's own words: its price, in stock or not.
class CardSync {
  CardSync._();
  static const _key = 'dm_card_products_v1';

  /// product → the line its card shows now.
  static Map<String, String>? _cards;
  static Timer? _timer;
  static bool _busy = false;

  static String line(SiteProduct p) => '${money(p.price, true)} · ${p.active && p.inStock ? 'موجود' : 'ناموجود'}';

  /// The rules just came from the server.
  static Future<void> learn(List<Automation> autos) async {
    _cards = {for (final a in autos) if (a.pid.isNotEmpty && a.hasCard && a.active) a.pid: a.cardSub};
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_key, [for (final e in _cards!.entries) '${e.key}\n${e.value}']);
  }

  static bool _off(AppState store) => _cards!.entries.any((e) {
        final p = store.productById(e.key);
        return p != null && line(p) != e.value;
      });

  /// Something in the shop changed: is a card out of date? (cheap: a few products at most)
  static void look(AppState store) {
    if (_cards == null) {
      _cards = {};
      SharedPreferences.getInstance().then((sp) {
        _cards = {
          for (final x in sp.getStringList(_key) ?? const <String>[])
            if (x.contains('\n')) x.substring(0, x.indexOf('\n')): x.substring(x.indexOf('\n') + 1),
        };
      }, onError: (_) {});
      return;
    }
    if (_cards!.isEmpty || _busy || (_timer?.isActive ?? false) || store.settings.personal || !store.can(Perm.automation) || !_off(store)) return;
    // a few changes in a row (stock of three sizes) make one visit
    _timer = Timer(const Duration(seconds: 20), () => _send(store));
  }

  static Future<void> _send(AppState store) async {
    _busy = true;
    try {
      // the rules as they are now (another phone may have changed them)
      for (final a in await SocialApi.automations()) {
        final p = a.pid.isEmpty || !a.hasCard || a.postId == 'next' ? null : store.productById(a.pid);
        if (p == null || line(p) == a.cardSub) continue;
        await SocialApi.saveAutomation(a.copy()..cardSub = line(p));
      }
      await SocialApi.automations();
    } catch (_) {
      // no internet: the next change (or opening the page) tries again
    }
    _busy = false;
  }
}
