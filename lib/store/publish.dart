import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../background.dart';
import '../server.dart';
import '../sync/blobs.dart';
import 'site.dart';

/// Puts the shop's site on the internet (<name>.inzoshop.ir) and brings the orders
/// placed there into the app. What's published is public on purpose: names, prices,
/// photos, shipping and the card number for card-to-card. Purchase prices and anything
/// about customers stay on the devices.
class StorePublisher {
  static const _kImgs = 'shop.imgs'; // local file → (size|modified) → server picture id

  /// One picture of the shop on Inzo's server (the same file is sent once): its id, or null.
  /// Used by the site and by the smart seller (C22: it sends the product's real photo).
  static Future<String?> uploadImage(String path) async {
    if (path.isEmpty || SyncBlobs.isRef(path) || path.startsWith('http')) return null;
    await SyncBlobs.init();
    final f = File(SyncBlobs.relocate(path));
    if (!f.existsSync()) return null;
    final p = await SharedPreferences.getInstance();
    final known = Map<String, String>.from(jsonDecode(p.getString(_kImgs) ?? '{}') as Map);
    final st = f.statSync();
    final sig = '${f.path}|${st.size}|${st.modified.millisecondsSinceEpoch}';
    final hit = known[sig];
    if (hit != null) return hit;
    final bytes = await shrinkForSync(await f.readAsBytes());
    final j = await Server.call('POST', '/shop/image', body: {'d': base64.encode(bytes)}, wait: const Duration(seconds: 60));
    final id = (j['id'] ?? '').toString();
    if (id.isEmpty) return null;
    known[sig] = id;
    await p.setString(_kImgs, jsonEncode(known));
    return id;
  }

  static String colorHex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// The address it lives at (before the first publish: what it will be).
  static String urlOf(StoreSite s) => s.liveUrl.isNotEmpty && !s.liveUrl.contains('shop.inzochat.ir') ? s.liveUrl : 'https://${s.subdomain}.inzoshop.ir';

  static Future<bool> isFree(String sub) async {
    final j = await Server.call('GET', '/shop/check?sub=${Uri.encodeQueryComponent(sub)}');
    return j['free'] == true;
  }

  /// Sends the pictures the server doesn't have, then the shop itself. Returns the address.
  static Future<String> publish(AppState store, {void Function(int done, int all)? progress}) async {
    final site = store.site;
    if (site == null || !site.isBuilt) throw ApiError(400, 'no_site', 'اول سایت رو بساز');
    if (site.subdomain.trim().isEmpty) throw ApiError(422, 'bad_sub', 'اول آدرس سایت رو انتخاب کن');
    Future<String?> up(String path) => uploadImage(path);

    final shown = site.products.where((x) => x.visible && x.active).toList();
    final all = shown.fold<int>(0, (n, x) => n + x.images.length.clamp(0, 6)) + 1;
    var done = 0;
    void tick() => progress?.call(++done, all);

    final logo = await up(site.logoPath.isNotEmpty ? site.logoPath : store.settings.shopLogo);
    tick();
    final products = <Map<String, dynamic>>[];
    for (final x in shown) {
      final imgs = <String>[];
      for (final path in x.images.take(6)) {
        final id = await up(path);
        tick();
        if (id != null) imgs.add(id);
      }
      products.add({
        'id': x.id,
        'name': x.name,
        'price': x.price,
        'compare': x.comparePrice,
        'desc': x.description,
        'cat': x.category,
        'imgs': imgs,
        'colors': [for (final c in x.colors) {'name': c.name, 'hex': colorHex(c.argb)}],
        'sizes': x.sizes,
        'stock': x.stock,
      });
    }

    final t = templateById(site.templateId);
    final s = store.settings;
    final data = {
      'name': site.name.isNotEmpty ? site.name : s.storeName,
      'tagline': site.tagline,
      'accent': colorHex(site.accent ?? t.accent.toARGB32()),
      'logo': logo,
      'card': site.cardToCard && s.cardNumber.replaceAll(RegExp(r'\D'), '').length >= 16 ? {'number': s.cardNumber, 'holder': s.cardHolder} : null,
      'cod': site.cashOnDelivery,
      'ship': [
        for (final m in site.shipping.where((m) => m.enabled)) {'id': m.id, 'name': m.name, 'price': m.price, 'days': m.days},
      ],
      'freeOver': s.freeShipOver,
      'discounts': [
        for (final d in site.discounts.where((d) => d.usable)) {'code': d.code, 'percent': d.percent, 'amount': d.amount},
      ],
      'enamad': site.enamadCode,
      'domain': site.customDomain,
      'contact': {'instagram': s.igUser, 'telegram': ''},
      // 15: about / contact / rules pages (eNamad asks for them); 18: the order code by SMS
      'pages': {'about': site.aboutText, 'rules': site.rulesText, 'phone': site.contactPhone, 'email': site.contactEmail, 'address': site.contactAddress},
      'smsOrder': site.smsOrder,
      'products': products,
    };
    final j = await Server.call('PUT', '/shop', body: {'sub': site.subdomain.trim().toLowerCase(), 'data': data}, wait: const Duration(seconds: 60));
    final url = (j['url'] ?? '').toString();
    store.markSitePublished(true, url);
    return url;
  }

  static Future<void> unpublish(AppState store) async {
    await Server.call('DELETE', '/shop');
    store.markSitePublished(false, store.site?.liveUrl ?? '');
  }

  /// The order's state for the customer's tracking page on the site (best effort).
  static Future<void> tellStatus(String code, String status, String track) async {
    if (!Server.hasSession) return;
    try {
      await Server.call('POST', '/shop/orders/status', body: {'code': code, 'status': status, 'track': track});
    } catch (_) {}
  }

  static bool _pulling = false;

  /// New orders from the site → orders in the app (with the receipt picture, if any).
  static Future<int> pullOrders(AppState store) async {
    if (_pulling || !Server.hasSession || store.account == null || !store.can('orders')) return 0;
    final site = store.site;
    if (site == null || !site.isBuilt || !site.published) return 0;
    _pulling = true;
    try {
      final j = await Server.call('GET', '/shop/orders');
      final list = (j['list'] as List?) ?? const [];
      if (list.isEmpty) return 0;
      final ids = <int>[];
      Directory? dir;
      for (final raw in list) {
        if (raw is! Map) continue;
        final o = Map<String, dynamic>.from(raw);
        var receipt = '';
        final r = o['receipt'] as String?;
        if (r != null && r.isNotEmpty) {
          dir ??= Directory('${(await getApplicationDocumentsDirectory()).path}/receipts')..createSync(recursive: true);
          final f = File('${dir.path}/site_${o['code']}.jpg');
          await f.writeAsBytes(base64.decode(r), flush: true);
          receipt = f.path;
        }
        if (store.importSiteOrder('${o['code']}', Map<String, dynamic>.from((o['data'] as Map?) ?? const {}), receipt)) {
          final d = o['data'] as Map?;
          unawaited(Notifier.show(store.isFa ? 'سفارش جدید از سایت' : 'New order from your site',
              store.settings.hidePreviews || store.locked ? (store.isFa ? 'یه سفارش تازه ثبت شد' : 'A new order came in') : '${d?['name'] ?? ''} · ${money((d?['total'] as num?)?.toInt() ?? 0, store.isFa)}${d?['pay'] == 'online' ? (store.isFa ? ' · آنلاین پرداخت شد' : ' · paid online') : ''}'));
        }
        ids.add((o['id'] as num).toInt());
      }
      if (ids.isNotEmpty) await Server.call('POST', '/shop/orders/ack', body: {'ids': ids});
      return ids.length;
    } catch (_) {
      return 0;
    } finally {
      _pulling = false;
    }
  }
}
