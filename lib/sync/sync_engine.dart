import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../secrets.dart';
import '../app_state.dart';
import '../server.dart';
import 'blobs.dart';

enum SyncState {
  /// Not signed in (or this is the review / demo account).
  off,
  working,
  ok,
  /// End-to-end mode and this device doesn't have the key yet: approve it from an old device.
  needKey,
  /// This device's key isn't the account's (signed in with an old key): approve it again.
  wrongKey,
  /// The last try failed (no internet…); it tries again by itself.
  error,
  /// Turned off by the owner in the privacy centre (the server copy was deleted).
  paused,
}

/// Keeps the shop the same on every device: products, stock, orders, customers, settings.
///
/// Every item is sealed on the device (AES-256-GCM) before it goes to the server;
/// what changed is found by comparing each item with what was sent last time.
/// Changes go out ~1.5 s after they happen and come in every 12 s (and when the app
/// comes back to the front), and are shown at once.
class SyncEngine extends ChangeNotifier with WidgetsBindingObserver {
  SyncEngine._();
  static final I = SyncEngine._();

  static const _kKey = 'sync.key';
  static const _kRev = 'sync.rev';
  static const _kHashes = 'sync.hashes';
  static const _kOwner = 'sync.owner';
  static const _kSent = 'sync.photos2'; // v2: photos are sent as smaller copies
  // the key of the account that signed out here, kept for the same number only
  static const _kParked = 'sync.parked';

  /// Photos the server already has (by hash).
  Set<String> _sent = {};

  /// The server is older than v29 (doesn't keep chat state): don't send it.
  bool _oldServer = false;

  AppState? _store;
  SharedPreferences? _prefs;
  Timer? _poll;
  bool _running = false;

  /// Rounds that failed in a row; the next try waits longer (12s → 30s → 1m → 2m),
  /// so a phone without internet doesn't keep knocking.
  int _fails = 0;
  static const _waits = [12, 30, 60, 120];

  void _schedule() {
    _poll?.cancel();
    if (!_running) return;
    final s = _waits[min(_fails, _waits.length - 1)];
    _poll = Timer(Duration(seconds: s), syncNow);
  }
  Timer? _pushSoon;
  bool _busy = false;
  bool _again = false;

  SyncState state = SyncState.off;
  DateTime? lastOk;
  String? lastError;
  /// End-to-end mode (panel setting): the key is never kept on the server.
  /// Off (the default since 0.47): the server keeps it locked with its own key, so a new
  /// phone only needs the number and the SMS code — no recovery key, no approving.
  bool e2e = false;

  List<int>? _key;
  int _rev = 0;
  Map<String, String> _hashes = {};

  bool get hasKey => _key != null;

  /// Devices waiting to be let in (a new phone of the owner, a team member's phone): seen
  /// on every device that has the key, approved with one tap — no code to pass around.
  final pending = ValueNotifier<List<PairRequest>>([]);

  /// The owner wrote the recovery key down (asked once; until then a card reminds them).
  bool get recoverySaved => !e2e || (_prefs?.getBool('sync.recSaved.${_prefs?.getString(_kOwner) ?? ''}') ?? false);

  Future<void> markRecoverySaved() async {
    await _prefs?.setBool('sync.recSaved.${_prefs?.getString(_kOwner) ?? ''}', true);
    notifyListeners();
  }

  Future<void> refreshPending() async {
    if (_key == null || !Server.hasSession) {
      if (pending.value.isNotEmpty) pending.value = [];
      return;
    }
    try {
      final j = await Server.call('GET', '/sync/pair/pending');
      pending.value = [for (final x in (j['list'] as List? ?? const [])) if (x is Map) PairRequest.fromJson(Map<String, dynamic>.from(x))];
    } catch (_) {}
  }

  /// Lets a waiting device in: the key goes to it sealed for its own public key only.
  Future<void> approveRequest(PairRequest r) async {
    final j = await Server.call('GET', '/sync/pair/by-id?id=${r.id}');
    await approvePairing('', (j['pub'] ?? '').toString(), id: r.id);
    pending.value = pending.value.where((x) => x.id != r.id).toList();
  }

  Future<void> declineRequest(PairRequest r) async {
    await Server.call('POST', '/sync/pair/decline', body: {'id': r.id});
    pending.value = pending.value.where((x) => x.id != r.id).toList();
  }

  /// The recovery key (shown once in e2e mode; it opens the data on a new device).
  String? get recoveryKey => _key == null ? null : _group(base64Url.encode(_key!).replaceAll('=', ''));

  static String _group(String s) => [for (var i = 0; i < s.length; i += 4) s.substring(i, min(i + 4, s.length))].join('-');

  static String checkOf(List<int> key) => hashes.sha256.convert([...key, ...utf8.encode('inzo-sync-check')]).toString();

  Future<void> start(AppState store) async {
    _store = store;
    _prefs ??= await SharedPreferences.getInstance();
    store.onSaved = _onLocalChange;
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.addObserver(this);
    if (!Server.hasSession || store.account == null) {
      _set(SyncState.off);
      return;
    }
    // another account was signed in on this device before: start clean
    // the phone and whose shop (a team member works on its owner's)
    final owner = '${store.account!.phone}|${store.shopKey}';
    // saved by an older version as the phone alone: the same account, nothing to forget
    if (_prefs!.getString(_kOwner) == store.account!.phone && store.shopKey.isEmpty) await _prefs!.setString(_kOwner, owner);
    if (_prefs!.getString(_kOwner) != owner) {
      await Secrets.write(_kKey, null);
      await _prefs!.remove(_kRev);
      await _prefs!.remove(_kHashes);
      await _prefs!.remove(_kSent);
      await _prefs!.setString(_kOwner, owner);
    }
    // signed out here earlier with this same number: the key comes back without a code.
    // Another number signing in takes the old one off the device for good.
    final parked = await Secrets.read(_kParked);
    if (parked != null) {
      try {
        final j = jsonDecode(parked) as Map;
        if (j['owner'] == owner && await Secrets.read(_kKey) == null) await Secrets.write(_kKey, j['key'] as String);
      } catch (_) {}
      await Secrets.write(_kParked, null);
    }
    await SyncBlobs.init();
    _sent = (_prefs!.getStringList(_kSent) ?? const []).toSet();
    final k = await Secrets.read(_kKey);
    _key = k == null ? null : base64.decode(k);
    _rev = _prefs!.getInt(_kRev) ?? 0;
    try {
      _hashes = Map<String, String>.from(jsonDecode(_prefs!.getString(_kHashes) ?? '{}') as Map);
    } catch (_) {
      _hashes = {};
    }
    _fails = 0;
    _running = true;
    await syncNow();
  }

  /// Signed out: forget this account's sync state on this device.
  Future<void> stop({bool forget = false}) async {
    _running = false;
    _poll?.cancel();
    _pushSoon?.cancel();
    if (forget) {
      // the key stays on this device for the same number (it is already here, never on the server)
      final owner = _prefs?.getString(_kOwner);
      // (only end-to-end: with the server backup it comes back after signing in, so nothing stays)
      if (e2e && _key != null && owner != null && !(_store?.team?.isMember ?? false)) {
        await Secrets.write(_kParked, jsonEncode({'owner': owner, 'key': base64.encode(_key!)}));
      }
      _key = null;
      _rev = 0;
      _hashes = {};
      await Secrets.write(_kKey, null);
      await _prefs?.remove(_kRev);
      await _prefs?.remove(_kHashes);
      await _prefs?.remove(_kSent);
      await _prefs?.remove(_kOwner);
      _sent = {};
    }
    _set(SyncState.off);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _fails = 0;
      syncNow();
      _watchPending();
    } else if (s == AppLifecycleState.paused) {
      _pendingTimer?.cancel();
      _pendingTimer = null;
    }
  }

  Timer? _pendingTimer;

  /// While the app is open, a device asking to be let in shows up within seconds
  /// (not only after the next sync), so the old device can approve it right away.
  void _watchPending() {
    _pendingTimer?.cancel();
    if (_key == null) return;
    unawaited(refreshPending());
    _pendingTimer = Timer.periodic(const Duration(seconds: 6), (_) => refreshPending());
  }

  void _onLocalChange() {
    if (state == SyncState.off || _key == null) return;
    _pushSoon?.cancel();
    _pushSoon = Timer(const Duration(milliseconds: 1500), syncNow);
  }

  void _set(SyncState s, [String? err]) {
    state = s;
    lastError = err;
    if (s == SyncState.ok) lastOk = DateTime.now();
    notifyListeners();
  }

  /// One round: make sure of the key, take the other devices' changes, send ours.
  Future<void> syncNow() async {
    final store = _store;
    if (store == null || !Server.hasSession || store.account == null) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      if (_key == null || state == SyncState.wrongKey || state == SyncState.needKey) {
        if (!await _ensureKey()) return;
      }
      if (state != SyncState.ok) _set(SyncState.working);
      if (_rev == 0) {
        // the first time on this device: take what the account already has before sending
        // anything, so a fresh device never writes its empty defaults over the real shop
        await _pull();
        await _sendPhotos();
        await _push();
      } else {
        // ours first: a change made here a moment ago is the newest one
        await _sendPhotos();
        await _push();
        await _pull();
      }
      await _fetchPhotos();
      _fails = 0;
      _set(SyncState.ok);
      if (_pendingTimer == null) {
        _watchPending();
      } else {
        unawaited(refreshPending());
      }
    } on ApiError catch (e) {
      _fails++;
      if (e.code == 'sync_off') {
        // switched off in the privacy centre: quiet until it's switched on again
        _running = false;
        _set(SyncState.paused);
      } else if (e.code == 'wrong_key') {
        _set(SyncState.wrongKey, e.message);
      } else {
        _set(SyncState.error, e.message);
      }
    } catch (e) {
      _fails++;
      _set(SyncState.error, '$e');
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        Future<void>.delayed(const Duration(milliseconds: 300), syncNow);
      } else {
        _schedule();
      }
    }
  }

  /// Gets the account's key: kept on the server (escrow), or made here for a new account.
  Future<bool> _ensureKey() async {
    final j = await Server.call('GET', '/sync/key${_key != null ? '?have=1' : ''}');
    e2e = j['e2e'] == true;
    final check = j['check'] as String?;
    final kept = j['key'] as String?;
    if (_key != null) {
      if (check == null || check == checkOf(_key!)) {
        // first time, or the server backup isn't holding it yet (an account from the
        // end-to-end days): hand it over so the next new phone opens with the SMS code only
        if (check == null || (!e2e && j['kept'] != true)) await _upload();
        return true;
      }
      if (kept != null && checkOf(base64.decode(kept)) == check) {
        await _saveKey(base64.decode(kept));
        return true;
      }
      _set(SyncState.wrongKey);
      return false;
    }
    if (kept != null && (check == null || checkOf(base64.decode(kept)) == check)) {
      await _saveKey(base64.decode(kept));
      return true;
    }
    if (check == null) {
      // the very first device of this account: make the key
      final r = Random.secure();
      await _saveKey(List<int>.generate(32, (_) => r.nextInt(256)));
      await _upload();
      return true;
    }
    _set(SyncState.needKey);
    return false;
  }

  Future<void> _upload() async {
    final k = _key;
    if (k == null) return;
    // end-to-end: only the check goes up. Server backup: the key too (the server locks it
    // with its own key, kept apart from the database).
    await Server.call('PUT', '/sync/key', body: {'key': e2e ? '' : base64.encode(k), 'check': checkOf(k)});
  }

  Future<void> _saveKey(List<int> k) async {
    final changed = _key != null && base64.encode(_key!) != base64.encode(k);
    _key = k;
    await Secrets.write(_kKey, base64.encode(k));
    if (changed) {
      // everything again with the right key
      _rev = 0;
      _hashes = {};
      await _prefs?.setInt(_kRev, 0);
      await _prefs?.setString(_kHashes, '{}');
    }
  }

  // ───────────── sealing ─────────────

  final _aes = AesGcm.with256bits();

  Future<String> _seal(String plain) async {
    final box = await _aes.encrypt(utf8.encode(plain), secretKey: SecretKey(_key!), nonce: _aes.newNonce());
    return base64.encode(box.concatenation());
  }

  Future<String?> _open(String sealed) async {
    try {
      final box = SecretBox.fromConcatenation(base64.decode(sealed), nonceLength: 12, macLength: 16);
      return utf8.decode(await _aes.decrypt(box, secretKey: SecretKey(_key!)));
    } catch (_) {
      return null;
    }
  }

  static String _hash(Map<String, dynamic> j) => hashes.sha1.convert(utf8.encode(jsonEncode(j))).toString();

  // ───────────── in and out ─────────────

  Future<void> _pull() async {
    final store = _store!;
    var any = false;
    final touched = <String>[];
    for (var round = 0; round < 20; round++) {
      final j = await Server.call('GET', '/sync?since=$_rev', wait: const Duration(seconds: 30));
      e2e = j['e2e'] == true;
      final check = j['check'] as String?;
      if (check != null && _key != null && check != checkOf(_key!)) {
        _set(SyncState.wrongKey);
        throw ApiError(409, 'wrong_key', 'کلید همگام‌سازی این دستگاه با بقیه فرق داره');
      }
      // signed out while this was on its way: nothing of the account comes back onto the device
      if (!_running || store.account == null) return;
      final items = (j['items'] as List?) ?? const [];
      for (final raw in items) {
        final it = Map<String, dynamic>.from(raw as Map);
        final kind = it['k'] as String;
        final id = it['id'] as String;
        final key = '$kind|$id';
        if (it['del'] == true) {
          if (_hashes.remove(key) != null) {
            store.applySynced(kind, id, null);
            any = true;
          }
          continue;
        }
        final plain = await _open((it['d'] ?? '') as String);
        if (plain == null) continue;
        final data = Map<String, dynamic>.from(jsonDecode(plain) as Map);
        // our own change coming back
        if (_hashes[key] == _hash(data)) continue;
        store.applySynced(kind, id, data);
        touched.add(key);
        any = true;
      }
      _rev = (j['rev'] as num?)?.toInt() ?? _rev;
      if (j['more'] != true) break;
    }
    if (any) {
      // what we hold now for those items is what the server has: don't send them back
      final now = store.syncSnapshot();
      for (final k in touched) {
        final v = now[k];
        if (v != null) _hashes[k] = _hash(v);
      }
      store.syncApplied();
    }
    await _prefs?.setInt(_kRev, _rev);
    await _prefs?.setString(_kHashes, jsonEncode(_hashes));
  }

  Future<void> _push() async {
    final store = _store!;
    final snap = store.syncSnapshot();
    final out = <(String, String?, String)>[]; // key, sealed (null = removed), hash
    for (final e in snap.entries) {
      if (_oldServer && (e.key.startsWith('conv|') || e.key.startsWith('note|'))) continue;
      final h = _hash(e.value);
      if (_hashes[e.key] == h) continue;
      out.add((e.key, await _seal(jsonEncode(e.value)), h));
    }
    for (final k in _hashes.keys.toList()) {
      if (!snap.containsKey(k)) out.add((k, null, ''));
    }
    if (out.isEmpty) return;
    for (var i = 0; i < out.length; i += 100) {
      final part = out.sublist(i, min(i + 100, out.length));
      final res = await Server.call('POST', '/sync', wait: const Duration(seconds: 40), body: {
        'check': checkOf(_key!),
        'items': [
          for (final (key, sealed, _) in part)
            {
              'k': key.substring(0, key.indexOf('|')),
              'id': key.substring(key.indexOf('|') + 1),
              if (sealed == null) 'del': true else 'd': sealed,
            },
        ],
      });
      // what the server kept; anything else goes again next time (too big, or a kind an
      // older server doesn't know yet — chat state needs server v29)
      final kept = (res['ok'] as List?)?.map((e) => e.toString()).toSet();
      _oldServer = kept == null;
      for (final (key, sealed, h) in part) {
        if (kept != null ? !kept.contains(key) : (key.startsWith('conv|') || key.startsWith('note|'))) continue;
        if (sealed == null) {
          _hashes.remove(key);
        } else {
          _hashes[key] = h;
        }
      }
      await _prefs?.setString(_kHashes, jsonEncode(_hashes));
    }
  }

  // ───────────── product photos ─────────────

  Future<String> _sealBytes(List<int> bytes) async {
    final box = await _aes.encrypt(bytes, secretKey: SecretKey(_key!), nonce: _aes.newNonce());
    return base64.encode(box.concatenation());
  }

  Future<List<int>?> _openBytes(String sealed) async {
    try {
      final box = SecretBox.fromConcatenation(base64.decode(sealed), nonceLength: 12, macLength: 16);
      return await _aes.decrypt(box, secretKey: SecretKey(_key!));
    } catch (_) {
      return null;
    }
  }

  /// Photos of products that the server doesn't have yet go first (sealed), so another
  /// device never gets a product whose photo it can't fetch.
  Future<void> _sendPhotos() async {
    if (_oldServer) return;
    final store = _store!;
    final need = <String, String>{}; // sha → file
    for (final p in [...store.products.map((p) => p.images), [store.settings.shopLogo], store.book.map((e) => e.photo)]) {
      for (final x in p) {
        if (x.isEmpty) continue;
        if (x.startsWith('http') || SyncBlobs.isRef(x)) continue;
        final r = SyncBlobs.refOf(x);
        if (r == null) continue;
        final sha = SyncBlobs.shaOfRef(r);
        if (!_sent.contains(sha)) need[sha] = x;
      }
    }
    if (need.isEmpty) return;
    final ids = need.keys.take(200).toList();
    final j = await Server.call('POST', '/sync/blobs/missing', body: {'ids': ids});
    final missing = ((j['missing'] as List?) ?? const []).map((e) => e.toString()).toSet();
    for (final sha in ids) {
      if (missing.contains(sha)) {
        final bytes = await shrinkForSync(await File(need[sha]!).readAsBytes());
        if (bytes.length > 3 * 1024 * 1024) continue; // can't be made small: stays on this device
        try {
          await Server.call('PUT', '/sync/blob?id=$sha', wait: const Duration(seconds: 90), body: {'d': await _sealBytes(bytes)});
        } on ApiError catch (e) {
          if (e.code == 'full' || e.code == 'too_large' || e.status == 413) {
            photoNote = e.message;
            continue;
          }
          rethrow;
        }
      }
      _sent.add(sha);
    }
    await _prefs?.setStringList(_kSent, _sent.toList());
    if (need.keys.every(_sent.contains)) photoNote = null;
  }

  /// Why a photo couldn't be sent last time (shown on the sync page); null = fine.
  String? photoNote;

  /// Photos from other devices still on their way here.
  int get photosComing => SyncBlobs.wanted.length;

  /// Photos the server didn't have yet (the other device sends them next time it's on).
  final _missingPhotos = <String, DateTime>{};

  /// Photos another device added: a few per round.
  Future<void> _fetchPhotos() async {
    final store = _store!;
    final now = DateTime.now();
    _missingPhotos.removeWhere((_, at) => now.difference(at).inSeconds >= 60);
    final todo = SyncBlobs.wanted.where((x) => !_missingPhotos.containsKey(x)).take(8).toList();
    for (final sha in todo) {
      try {
        final j = await Server.call('GET', '/sync/blob?id=$sha', wait: const Duration(seconds: 60));
        final bytes = await _openBytes((j['d'] ?? '') as String);
        final path = bytes == null ? null : await SyncBlobs.save(sha, bytes);
        if (path == null) {
          _missingPhotos[sha] = now;
          continue;
        }
        _sent.add(sha);
        store.blobArrived(sha, path);
      } on ApiError catch (e) {
        if (e.code == 'not_found') {
          _missingPhotos[sha] = now; // not sent yet by the other device: asked again in a few minutes
        } else {
          return;
        }
      }
    }
  }

  // ───────────── privacy centre ─────────────

  /// What the server holds for this account.
  Future<Map<String, dynamic>> serverStatus() => Server.call('GET', '/sync/status');

  /// Deletes every synced copy on the server and stops syncing. This device keeps its data.
  Future<void> wipeServer() async {
    await Server.call('POST', '/sync/wipe');
    _running = false;
    _poll?.cancel();
    _rev = 0;
    _hashes = {};
    _sent = {};
    await _prefs?.remove(_kRev);
    await _prefs?.remove(_kHashes);
    await _prefs?.remove(_kSent);
    _set(SyncState.paused);
  }

  /// Syncing again after it was switched off: this device's data goes up as the new copy.
  Future<void> turnOn() async {
    await Server.call('POST', '/sync/on');
    _rev = 0;
    _hashes = {};
    await _prefs?.remove(_kRev);
    await _prefs?.remove(_kHashes);
    final store = _store;
    if (store != null) await start(store);
  }

  // ───────────── approving a new device (end-to-end mode) ─────────────

  final _x = X25519();
  SimpleKeyPair? _pairKeys;

  /// New device: asks to be approved; returns the 6-digit code to type on an old device.
  Future<String> requestPairing() async {
    _pairKeys = await _x.newKeyPair();
    final pub = await _pairKeys!.extractPublicKey();
    final j = await Server.call('POST', '/sync/pair', body: {'pub': base64.encode(pub.bytes)});
    return (j['code'] ?? '').toString();
  }

  /// New device: true once an old device approved it (call every few seconds).
  Future<bool> checkPairing(String code) async {
    final j = await Server.call('GET', '/sync/pair/wait?code=$code');
    final sealed = j['sealed'] as String?;
    if (sealed == null || _pairKeys == null) return false;
    final raw = base64.decode(sealed);
    final theirPub = SimplePublicKey(raw.sublist(0, 32), type: KeyPairType.x25519);
    final shared = await _x.sharedSecretKey(keyPair: _pairKeys!, remotePublicKey: theirPub);
    final k = SecretKey(hashes.sha256.convert(await shared.extractBytes()).bytes);
    final box = SecretBox.fromConcatenation(raw.sublist(32), nonceLength: 12, macLength: 16);
    final key = await _aes.decrypt(box, secretKey: k);
    await _saveKey(key);
    _set(SyncState.working);
    syncNow();
    return true;
  }

  /// Old device: who is asking with this code (their device name).
  Future<(String, String)> lookupPairing(String code) async {
    final j = await Server.call('GET', '/sync/pair?code=$code');
    return ((j['pub'] ?? '').toString(), (j['name'] ?? '').toString());
  }

  /// Old device: hands the key to the new device, sealed so only it can open it.
  Future<void> approvePairing(String code, String theirPub, {String? id}) async {
    final k = _key;
    if (k == null) throw StateError('no key');
    final mine = await _x.newKeyPair();
    final minePub = await mine.extractPublicKey();
    final shared = await _x.sharedSecretKey(keyPair: mine, remotePublicKey: SimplePublicKey(base64.decode(theirPub), type: KeyPairType.x25519));
    final wrap = SecretKey(hashes.sha256.convert(await shared.extractBytes()).bytes);
    final box = await _aes.encrypt(k, secretKey: wrap, nonce: _aes.newNonce());
    await Server.call('POST', '/sync/pair/seal', body: {
      'code': code,
      if (id != null) 'id': id,
      'sealed': base64.encode(Uint8List.fromList([...minePub.bytes, ...box.concatenation()])),
    });
  }

  /// New device: the recovery key typed in. False when it isn't this account's.
  Future<bool> useRecoveryKey(String typed) async {
    var s = typed.replaceAll(RegExp(r'[\s-]'), '');
    while (s.length % 4 != 0) {
      s += '=';
    }
    List<int> k;
    try {
      k = base64Url.decode(s);
    } catch (_) {
      return false;
    }
    if (k.length != 32) return false;
    final j = await Server.call('GET', '/sync/key');
    final check = j['check'] as String?;
    if (check != null && check != checkOf(k)) return false;
    await _saveKey(k);
    _set(SyncState.working);
    syncNow();
    return true;
  }
}

/// A device asking to be let into the shop's data.
class PairRequest {
  PairRequest({required this.id, required this.device, this.who, this.owner = false, this.at, this.code});
  final String id;
  /// C28: the code on the new device's screen (compare before approving).
  final String? code;
  final String device;
  /// The team member's name (null: the owner's own new device).
  final String? who;
  final bool owner;
  final DateTime? at;

  factory PairRequest.fromJson(Map<String, dynamic> j) => PairRequest(
        id: '${j['id']}',
        device: '${j['device'] ?? ''}',
        who: j['who'] as String?,
        owner: j['owner'] == true,
        at: DateTime.tryParse('${j['at'] ?? ''}')?.toLocal(),
        code: (j['code'] as String?)?.trim().isEmpty ?? true ? null : (j['code'] as String).trim(),
      );

  /// «۴۸۲ ۱۹۳» as it's shown on the new device.
  String prettyCode(bool fa) {
    final c = code ?? '';
    final p = c.length == 6 ? '${c.substring(0, 3)} ${c.substring(3)}' : c;
    return fa ? p.replaceAllMapped(RegExp('[0-9]'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]) : p;
  }
}
