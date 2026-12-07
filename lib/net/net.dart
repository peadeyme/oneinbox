import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding, AppLifecycleState;
import 'package:path_provider/path_provider.dart';

import '../background.dart' show Notifier;
import '../server.dart';

/// Inzo to Inzo: shops talking to shops.
///
/// What is written is locked on this phone (AES-256-GCM, one key per chat) before
/// it leaves; Inzo's server keeps only that locked text, who wrote to whom and when.
/// Each chat's key is kept locked on the server (like sync) so a new phone gets the
/// history back with just the number and code.

class NetShop {
  NetShop({required this.id, required this.handle, required this.title, this.bio = '', this.kind = 'shop', this.city = '', this.listed = false, this.seen});

  final String id;
  final String handle;
  final String title;
  final String bio;
  /// shop | wholesale | both
  final String kind;
  final String city;
  final bool listed;
  final DateTime? seen;

  bool get wholesale => kind == 'wholesale' || kind == 'both';

  factory NetShop.fromJson(Map<String, dynamic> j) => NetShop(
        id: '${j['id'] ?? ''}',
        handle: '${j['handle'] ?? ''}',
        title: '${j['title'] ?? ''}',
        bio: '${j['bio'] ?? ''}',
        kind: '${j['kind'] ?? 'shop'}',
        city: '${j['city'] ?? ''}',
        listed: j['listed'] == true,
        seen: j['seen'] == null ? null : DateTime.tryParse('${j['seen']}')?.toLocal(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'handle': handle,
        'title': title,
        'bio': bio,
        'kind': kind,
        'city': city,
        'listed': listed,
        if (seen != null) 'seen': seen!.toIso8601String(),
      };
}

class NetLink {
  NetLink({required this.id, required this.status, required this.dir, required this.peer, this.blockedByMe = false, this.unread = 0, this.peerRead = 0, required this.at, this.note = ''});

  final int id;
  /// pending | accepted | declined | blocked
  String status;
  /// for pending: in (they asked) | out (you asked)
  String dir;
  bool blockedByMe;
  NetShop peer;
  int unread;
  int peerRead;
  DateTime at;
  String note;

  bool get accepted => status == 'accepted';
  bool get incoming => status == 'pending' && dir == 'in';
  bool get outgoing => status == 'pending' && dir == 'out';
  bool get blocked => status == 'blocked';

  factory NetLink.fromJson(Map<String, dynamic> j) => NetLink(
        id: (j['id'] as num).toInt(),
        status: '${j['status'] ?? 'pending'}',
        dir: '${j['dir'] ?? ''}',
        blockedByMe: j['blockedByMe'] == true,
        peer: NetShop.fromJson(Map<String, dynamic>.from(j['peer'] as Map)),
        unread: (j['unread'] as num?)?.toInt() ?? 0,
        peerRead: (j['peerRead'] as num?)?.toInt() ?? 0,
        at: DateTime.tryParse('${j['at']}')?.toLocal() ?? DateTime.now(),
        note: '${j['note'] ?? ''}',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'status': status,
        'dir': dir,
        'blockedByMe': blockedByMe,
        'peer': peer.toJson(),
        'unread': unread,
        'peerRead': peerRead,
        'at': at.toIso8601String(),
        'note': note,
      };
}

/// One message. [data]: what was written (opened on this phone):
/// t = text · p = a product · items = a catalog · dur = voice seconds · w/h = photo size.
class NetMsg {
  NetMsg({this.id = 0, required this.cid, required this.link, required this.mine, required this.kind, required this.at, Map<String, dynamic>? data, this.media, this.raw, this.localPath, this.deleted = false, this.state = 1})
      : data = data ?? {};

  int id;
  final String cid;
  final int link;
  final bool mine;
  /// text | photo | voice | product | catalog | price
  final String kind;
  DateTime at;
  Map<String, dynamic> data;
  String? media;
  /// Still locked (its chat key hasn't arrived yet).
  String? raw;
  /// The opened photo / voice on this phone.
  String? localPath;
  bool deleted;
  /// 0 = sending · 1 = sent · -1 = didn't go
  int state;

  String get text => '${data['t'] ?? ''}';
  Map<String, dynamic>? get product => data['p'] is Map ? Map<String, dynamic>.from(data['p'] as Map) : null;
  List<Map<String, dynamic>> get items => (data['items'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  factory NetMsg.fromJson(Map<String, dynamic> j) => NetMsg(
        id: (j['id'] as num?)?.toInt() ?? 0,
        cid: '${j['cid'] ?? ''}',
        link: (j['link'] as num).toInt(),
        mine: j['mine'] == true,
        kind: '${j['kind'] ?? 'text'}',
        at: DateTime.tryParse('${j['at']}')?.toLocal() ?? DateTime.now(),
        data: j['data'] is Map ? Map<String, dynamic>.from(j['data'] as Map) : null,
        media: j['media'] as String?,
        raw: j['raw'] as String?,
        localPath: j['local'] as String?,
        deleted: j['deleted'] == true,
        state: (j['state'] as num?)?.toInt() ?? 1,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'cid': cid,
        'link': link,
        'mine': mine,
        'kind': kind,
        'at': at.toIso8601String(),
        'data': data,
        if (media != null) 'media': media,
        if (raw != null) 'raw': raw,
        if (localPath != null) 'local': localPath,
        if (deleted) 'deleted': true,
        // a message that was still going out when the app closed: show it as not sent
        'state': state == 0 ? -1 : state,
      };
}

/// What this shop did with a product it got from another shop.
class NetAdopt {
  NetAdopt({required this.link, required this.src, required this.wholesale, required this.mode, required this.value, this.auto = true});

  final int link;
  /// The other shop's product id.
  final String src;
  int wholesale;
  /// percent | fixed | custom
  String mode;
  int value;
  /// The price follows the other shop's price changes.
  bool auto;

  int priceFor(int w) => switch (mode) {
        'percent' => (w * (100 + value) / 100 / 1000).round() * 1000,
        'fixed' => w + value,
        _ => value,
      };

  factory NetAdopt.fromJson(Map<String, dynamic> j) => NetAdopt(
        link: (j['link'] as num).toInt(),
        src: '${j['src']}',
        wholesale: (j['w'] as num?)?.toInt() ?? 0,
        mode: '${j['mode'] ?? 'percent'}',
        value: (j['v'] as num?)?.toInt() ?? 0,
        auto: j['auto'] != false,
      );

  Map<String, dynamic> toJson() => {'link': link, 'src': src, 'w': wholesale, 'mode': mode, 'v': value, 'auto': auto};
}

class InzoNet extends ChangeNotifier {
  InzoNet._();
  static final InzoNet I = InzoNet._();

  NetShop? me;
  String suggest = '';
  /// Why this shop can't send right now ('' = it can).
  String limit = '';
  final links = <NetLink>[];
  final msgs = <int, List<NetMsg>>{};
  final _keys = <int, Uint8List>{};
  int _after = 0;
  bool loaded = false;
  bool _busy = false;
  Timer? _timer;
  int _ticks = 0;
  /// The chat on screen (its messages are read, no notification).
  int? openLink;

  /// Products this shop sent to others (id → price when sent): a new price goes to the shops that added it.
  final _shared = <String, int>{};
  /// My products that came from another shop (my product id → where from and how it's priced).
  final adopted = <String, NetAdopt>{};

  /// Price changes waiting for the app (my product id → new price) — applied by [onPrice].
  void Function(String productId, int newPrice, int wholesale)? onPrice;
  /// My products now (for price changes): id → (name, price).
  Map<String, (String, int)> Function()? myProducts;

  static final _aes = AesGcm.with256bits();

  int get unread => links.where((l) => l.accepted).fold<int>(0, (a, l) => a + l.unread) + links.where((l) => l.incoming).length;
  List<NetLink> get chats => links.where((l) => l.accepted || l.incoming || (l.blocked && (msgs[l.id]?.isNotEmpty ?? false))).toList();
  NetLink? link(int id) {
    for (final l in links) {
      if (l.id == id) return l;
    }
    return null;
  }

  NetMsg? last(int id) {
    final m = msgs[id];
    if (m == null || m.isEmpty) return null;
    return m.last;
  }

  // ───────────── start / stop ─────────────

  Future<void> start() async {
    if (!loaded) await _load();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) {
      _ticks++;
      final fg = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      // in the background about every 35 s
      if (!fg && _ticks % 5 != 0) return;
      unawaited(sync());
    });
    unawaited(sync(keys: true));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Signed out: nothing of it stays on this phone.
  Future<void> clear() async {
    stop();
    me = null;
    links.clear();
    msgs.clear();
    _keys.clear();
    _shared.clear();
    adopted.clear();
    _after = 0;
    notifyListeners();
    try {
      final f = await _file();
      if (f.existsSync()) f.deleteSync();
      final d = await _mediaDir();
      if (d.existsSync()) d.deleteSync(recursive: true);
    } catch (_) {}
  }

  // ───────────── the server ─────────────

  Future<void> sync({bool keys = false}) async {
    if (_busy || !Server.hasSession) return;
    _busy = true;
    try {
      // a chat without its key yet: ask for the keys (it's written down on the server each time)
      final needKeys = keys || links.any((l) => (l.accepted || l.blocked) && !_keys.containsKey(l.id));
      var more = true;
      var rounds = 0;
      while (more && rounds < 10) {
        rounds++;
        final j = await Server.call('GET', '/net/sync?after=$_after${needKeys && rounds == 1 ? '&keys=1' : ''}');
        me = j['me'] is Map ? NetShop.fromJson(Map<String, dynamic>.from(j['me'] as Map)) : null;
        limit = '${j['limit'] ?? ''}';
        final fresh = <NetLink>[];
        for (final x in (j['links'] as List? ?? const []).whereType<Map>()) {
          final m = Map<String, dynamic>.from(x);
          final l = NetLink.fromJson(m);
          final k = m['key'];
          if (k is String && k.isNotEmpty) _keys[l.id] = base64Decode(k);
          fresh.add(l);
        }
        final before = {for (final l in links) l.id: l};
        links
          ..clear()
          ..addAll(fresh);
        // a new request: tell the owner
        for (final l in fresh) {
          if (l.incoming && !before.containsKey(l.id) && loaded) {
            unawaited(Notifier.show(l.peer.title, 'درخواست ارتباط در اینزو'));
          }
        }
        for (final x in (j['messages'] as List? ?? const []).whereType<Map>()) {
          await _take(Map<String, dynamic>.from(x));
        }
        for (final g in (j['gone'] as List? ?? const [])) {
          final id = (g as num).toInt();
          for (final list in msgs.values) {
            for (final m in list) {
              if (m.id == id && !m.deleted) {
                m.deleted = true;
                m.data = {};
              }
            }
          }
        }
        more = j['more'] == true;
      }
      // what was still locked when its key came
      for (final e in msgs.entries) {
        final key = _keys[e.key];
        if (key == null) continue;
        for (final m in e.value.where((m) => m.raw != null)) {
          final d = await _open(key, m.raw!);
          if (d != null) {
            m.data = d;
            m.raw = null;
          }
        }
      }
      final ol = openLink;
      if (ol != null) {
        final l = link(ol);
        if (l != null && l.unread > 0) unawaited(markRead(l));
      }
      unawaited(_pricesChanged());
      loaded = true;
      notifyListeners();
      _save();
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  Future<void> _take(Map<String, dynamic> x) async {
    final id = (x['id'] as num).toInt();
    final lid = (x['link'] as num).toInt();
    if (id > _after) _after = id;
    final list = msgs.putIfAbsent(lid, () => []);
    if (list.any((m) => m.id == id)) return;
    final body = x['body'] as String?;
    final key = _keys[lid];
    Map<String, dynamic>? data;
    String? raw;
    if (body != null && body.isNotEmpty) {
      data = key == null ? null : await _open(key, body);
      if (data == null) raw = body;
    }
    final mine = x['mine'] == true;
    // my own message that I'm sending from this phone: just mark it sent
    if (mine && data != null) {
      final cid = '${data['c'] ?? ''}';
      for (final m in list) {
        if (m.mine && m.id == 0 && m.cid == cid && cid.isNotEmpty) {
          m.id = id;
          m.state = 1;
          return;
        }
      }
    }
    final m = NetMsg(
      id: id,
      cid: '${data?['c'] ?? ''}',
      link: lid,
      mine: mine,
      kind: '${x['kind'] ?? 'text'}',
      at: DateTime.tryParse('${x['at']}')?.toLocal() ?? DateTime.now(),
      data: data,
      media: x['media'] as String?,
      raw: raw,
      deleted: x['deleted'] == true,
    );
    list.add(m);
    list.sort((a, b) => (a.id == 0 ? 1 << 62 : a.id).compareTo(b.id == 0 ? 1 << 62 : b.id));
    if (!mine && loaded && openLink != lid && !m.deleted) {
      final l = link(lid);
      unawaited(Notifier.show(l?.peer.title ?? 'اینزو', preview(m)));
    }
    if (!mine && m.kind == 'price' && data != null) _priceIn(lid, m);
  }

  /// One line for lists and notifications.
  static String preview(NetMsg m) {
    if (m.deleted) return 'پیام پاک شد';
    if (m.raw != null) return '🔒 پیام';
    return switch (m.kind) {
      'photo' => m.text.isEmpty ? '🖼 عکس' : '🖼 ${m.text}',
      'voice' => '🎤 ویس',
      'product' => '🛍 ${m.product?['name'] ?? 'محصول'}',
      'catalog' => '📚 کاتالوگ ${m.items.length} محصول',
      'price' => '💲 قیمت تازه‌ی ${m.product?['name'] ?? ''}',
      _ => m.text,
    };
  }

  // ───────────── locking ─────────────

  Future<String> _lock(Uint8List key, Map<String, dynamic> j) async {
    final nonce = _aes.newNonce();
    final box = await _aes.encrypt(utf8.encode(jsonEncode(j)), secretKey: SecretKey(key), nonce: nonce);
    return base64Encode([...nonce, ...box.cipherText, ...box.mac.bytes]);
  }

  Future<Map<String, dynamic>?> _open(Uint8List key, String b64) async {
    try {
      final raw = base64Decode(b64);
      if (raw.length < 29) return null;
      final box = SecretBox(raw.sublist(12, raw.length - 16), nonce: raw.sublist(0, 12), mac: Mac(raw.sublist(raw.length - 16)));
      final clear = await _aes.decrypt(box, secretKey: SecretKey(key));
      final j = jsonDecode(utf8.decode(clear));
      return j is Map ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<int>> _lockBytes(Uint8List key, List<int> bytes) async {
    final nonce = _aes.newNonce();
    final box = await _aes.encrypt(bytes, secretKey: SecretKey(key), nonce: nonce);
    return [...nonce, ...box.cipherText, ...box.mac.bytes];
  }

  Future<List<int>?> _openBytes(Uint8List key, List<int> raw) async {
    try {
      if (raw.length < 29) return null;
      final box = SecretBox(raw.sublist(12, raw.length - 16), nonce: raw.sublist(0, 12), mac: Mac(raw.sublist(raw.length - 16)));
      return await _aes.decrypt(box, secretKey: SecretKey(key));
    } catch (_) {
      return null;
    }
  }

  // ───────────── actions ─────────────

  Future<void> saveProfile({required String handle, required String title, String bio = '', bool listed = true, String kind = 'shop', String city = ''}) async {
    final j = await Server.call('PUT', '/net/me', body: {'handle': handle, 'title': title, 'bio': bio, 'listed': listed, 'kind': kind, 'city': city});
    me = j['me'] is Map ? NetShop.fromJson(Map<String, dynamic>.from(j['me'] as Map)) : me;
    notifyListeners();
    _save();
  }

  Future<void> loadMe() async {
    try {
      final j = await Server.call('GET', '/net/me');
      me = j['me'] is Map ? NetShop.fromJson(Map<String, dynamic>.from(j['me'] as Map)) : null;
      suggest = '${j['suggest'] ?? ''}';
      limit = '${j['limit'] ?? ''}';
      notifyListeners();
    } catch (_) {}
  }

  Future<List<NetShop>> find(String q) async {
    final j = await Server.call('GET', '/net/find?q=${Uri.encodeQueryComponent(q)}');
    return (j['list'] as List? ?? const []).whereType<Map>().map((e) => NetShop.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  Future<NetLink> request(String handle, {String note = ''}) async {
    final j = await Server.call('POST', '/net/request', body: {'handle': handle, 'note': note});
    final l = NetLink.fromJson(Map<String, dynamic>.from(j['link'] as Map));
    _put(l);
    unawaited(sync(keys: l.accepted));
    return l;
  }

  Future<void> answer(NetLink l, bool accept) async {
    final j = await Server.call('POST', '/net/answer', body: {'id': l.id, 'accept': accept});
    final m = Map<String, dynamic>.from(j['link'] as Map);
    final k = m['key'];
    if (k is String && k.isNotEmpty) _keys[l.id] = base64Decode(k);
    _put(NetLink.fromJson(m));
    await sync();
  }

  Future<void> block(NetLink l, bool on) async {
    final j = await Server.call('POST', '/net/block', body: {'id': l.id, 'on': on});
    _put(NetLink.fromJson(Map<String, dynamic>.from(j['link'] as Map)));
  }

  void _put(NetLink l) {
    final i = links.indexWhere((x) => x.id == l.id);
    if (i >= 0) {
      links[i] = l;
    } else {
      links.insert(0, l);
    }
    notifyListeners();
    _save();
  }

  Future<void> markRead(NetLink l) async {
    final list = msgs[l.id];
    if (list == null || list.isEmpty) return;
    final top = list.where((m) => m.id > 0).fold<int>(0, (a, m) => max(a, m.id));
    if (l.unread == 0 && top == 0) return;
    l.unread = 0;
    notifyListeners();
    try {
      await Server.call('POST', '/net/read', body: {'link': l.id, 'upTo': top});
    } catch (_) {}
  }

  static String _cid() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random.secure().nextInt(1 << 30).toRadixString(36)}';

  /// Sends a message. [file]: a photo / voice on this phone (locked before it's uploaded).
  Future<String?> send(int linkId, String kind, Map<String, dynamic> data, {String? file}) async {
    final key = _keys[linkId];
    if (key == null) {
      unawaited(sync(keys: true));
      return 'کلید این گفتگو هنوز نرسیده؛ چند ثانیه بعد دوباره بفرست';
    }
    if (limit.isNotEmpty) return limit;
    final cid = _cid();
    final m = NetMsg(cid: cid, link: linkId, mine: true, kind: kind, at: DateTime.now(), data: {...data, 'c': cid}, localPath: file, state: 0);
    msgs.putIfAbsent(linkId, () => []).add(m);
    link(linkId)?.at = m.at;
    notifyListeners();
    return _deliver(m, key);
  }

  Future<String?> retry(NetMsg m) async {
    final key = _keys[m.link];
    if (key == null) return 'کلید این گفتگو هنوز نرسیده';
    m.state = 0;
    notifyListeners();
    return _deliver(m, key);
  }

  Future<String?> _deliver(NetMsg m, Uint8List key) async {
    try {
      if (m.localPath != null && m.media == null) {
        final bytes = await File(m.localPath!).readAsBytes();
        final locked = await _lockBytes(key, bytes);
        final tmp = File('${(await getTemporaryDirectory()).path}/net_${m.cid}.bin');
        await tmp.writeAsBytes(locked, flush: true);
        try {
          final up = await Server.upload('/net/media?link=${m.link}', tmp.path);
          m.media = '${up['id']}';
        } finally {
          try {
            tmp.deleteSync();
          } catch (_) {}
        }
      }
      final body = await _lock(key, m.data);
      final j = await Server.call('POST', '/net/send', body: {'link': m.link, 'kind': m.kind, 'body': body, 'cid': m.cid, if (m.media != null) 'media': m.media});
      m.id = (j['id'] as num).toInt();
      m.state = 1;
      notifyListeners();
      _save();
      return null;
    } on ApiError catch (e) {
      m.state = -1;
      notifyListeners();
      _save();
      return e.message;
    } catch (_) {
      m.state = -1;
      notifyListeners();
      return 'نرفت؛ دوباره امتحان کن';
    }
  }

  Future<String?> delete(NetMsg m) async {
    if (m.id == 0) {
      msgs[m.link]?.remove(m);
      notifyListeners();
      _save();
      return null;
    }
    try {
      await Server.call('POST', '/net/delete', body: {'id': m.id});
      m.deleted = true;
      m.data = {};
      notifyListeners();
      _save();
      return null;
    } on ApiError catch (e) {
      return e.message;
    }
  }

  Future<String?> report(NetMsg m, {required String reason, String note = '', List<int> context = const [], bool block = false}) async {
    try {
      await Server.call('POST', '/net/report', body: {'id': m.id, 'reason': reason, 'note': note, 'context': context, 'block': block});
      if (block) await sync();
      return null;
    } on ApiError catch (e) {
      return e.message;
    }
  }

  /// The photo / voice of a message, opened on this phone (downloaded once).
  final _fetching = <String, Future<String?>>{};
  Future<String?> mediaFile(NetMsg m) {
    if (m.localPath != null && File(m.localPath!).existsSync()) return Future.value(m.localPath);
    final id = m.media;
    final key = _keys[m.link];
    if (id == null || key == null) return Future.value(null);
    return _fetching[id] ??= () async {
      try {
        final raw = await Server.callBytes('GET', '/net/media/$id');
        final clear = await _openBytes(key, raw);
        if (clear == null) return null;
        final d = await _mediaDir();
        if (!d.existsSync()) d.createSync(recursive: true);
        final f = File('${d.path}/$id${m.kind == 'voice' ? '.ogg' : '.jpg'}');
        await f.writeAsBytes(clear, flush: true);
        m.localPath = f.path;
        _save();
        return f.path;
      } catch (_) {
        return null;
      } finally {
        _fetching.remove(id);
      }
    }();
  }

  // ───────────── products ─────────────

  /// Sends one of my products (with its first photo) to a shop.
  Future<String?> sendProduct(int linkId, Map<String, dynamic> p, {String? photo, String note = ''}) async {
    _shared['${p['id']}'] = (p['price'] as num?)?.toInt() ?? 0;
    _save();
    return send(linkId, 'product', {'p': p, if (note.isNotEmpty) 't': note}, file: photo);
  }

  Future<String?> sendCatalog(int linkId, List<Map<String, dynamic>> items, {String note = ''}) async {
    for (final p in items) {
      _shared['${p['id']}'] = (p['price'] as num?)?.toInt() ?? 0;
    }
    _save();
    return send(linkId, 'catalog', {'items': items, if (note.isNotEmpty) 't': note});
  }

  /// "I added your product": the other shop's phone tells us when its price changes.
  Future<void> adopt(String myProductId, NetAdopt a) async {
    adopted[myProductId] = a;
    _save();
    notifyListeners();
    try {
      await Server.call('POST', '/net/adopt', body: {'link': a.link, 'product': a.src});
    } catch (_) {}
  }

  Future<void> forget(String myProductId) async {
    final a = adopted.remove(myProductId);
    _save();
    if (a == null) return;
    try {
      await Server.call('POST', '/net/adopt', body: {'link': a.link, 'product': a.src, 'off': true});
    } catch (_) {}
  }

  /// My product whose price changed since I sent it: tell the shops that added it.
  Future<void> _pricesChanged() async {
    final now = myProducts?.call();
    if (now == null || _shared.isEmpty) return;
    for (final e in _shared.entries.toList()) {
      final p = now[e.key];
      if (p == null || p.$2 == e.value || p.$2 <= 0) continue;
      final old = e.value;
      _shared[e.key] = p.$2;
      _save();
      try {
        final j = await Server.call('GET', '/net/adopters?product=${Uri.encodeQueryComponent(e.key)}');
        for (final l in (j['links'] as List? ?? const [])) {
          await send((l as num).toInt(), 'price', {'p': {'id': e.key, 'name': p.$1, 'price': p.$2, 'old': old}});
        }
      } catch (_) {}
    }
  }

  void _priceIn(int lid, NetMsg m) {
    final p = m.product;
    if (p == null) return;
    final src = '${p['id']}';
    final price = (p['price'] as num?)?.toInt() ?? 0;
    for (final e in adopted.entries) {
      final a = e.value;
      if (a.link != lid || a.src != src || price <= 0) continue;
      a.wholesale = price;
      if (a.auto) onPrice?.call(e.key, a.priceFor(price), price);
      m.data['applied'] = a.auto;
    }
    _save();
  }

  // ───────────── on the phone ─────────────

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/net.json');
  Future<Directory> _mediaDir() async => Directory('${(await getApplicationSupportDirectory()).path}/net_media');

  Future<void> _load() async {
    try {
      final f = await _file();
      if (!f.existsSync()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is! Map) return;
      _after = (j['after'] as num?)?.toInt() ?? 0;
      if (j['me'] is Map) me = NetShop.fromJson(Map<String, dynamic>.from(j['me'] as Map));
      links
        ..clear()
        ..addAll((j['links'] as List? ?? const []).whereType<Map>().map((e) => NetLink.fromJson(Map<String, dynamic>.from(e))));
      (j['keys'] as Map? ?? const {}).forEach((k, v) => _keys[int.parse('$k')] = base64Decode('$v'));
      (j['msgs'] as Map? ?? const {}).forEach((k, v) {
        msgs[int.parse('$k')] = (v as List).whereType<Map>().map((e) => NetMsg.fromJson(Map<String, dynamic>.from(e))).toList();
      });
      (j['shared'] as Map? ?? const {}).forEach((k, v) => _shared['$k'] = (v as num).toInt());
      (j['adopted'] as Map? ?? const {}).forEach((k, v) => adopted['$k'] = NetAdopt.fromJson(Map<String, dynamic>.from(v as Map)));
      loaded = true;
      notifyListeners();
    } catch (_) {}
  }

  Timer? _saveTimer;
  void _save() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), () async {
      try {
        final f = await _file();
        await f.writeAsString(jsonEncode({
          'after': _after,
          if (me != null) 'me': me!.toJson(),
          'links': links.map((l) => l.toJson()).toList(),
          'keys': _keys.map((k, v) => MapEntry('$k', base64Encode(v))),
          // the last 400 of each chat stay on the phone (older ones come back from the server)
          'msgs': msgs.map((k, v) => MapEntry('$k', (v.length > 400 ? v.sublist(v.length - 400) : v).map((m) => m.toJson()).toList())),
          'shared': _shared,
          'adopted': adopted.map((k, v) => MapEntry(k, v.toJson())),
        }));
      } catch (_) {}
    });
  }
}
