import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import '../assistant/studio_jobs.dart' show NextBound;
import '../background.dart';
import '../ai/sales_agent.dart';
import '../app_state.dart';
import '../data.dart';
import '../media.dart';
import '../media/ig_media.dart';
import '../server.dart';
import '../social/social_api.dart';
import 'channel_adapter.dart';

/// Whether a customer can still be answered (Instagram / WhatsApp rules).
enum ReplyWindow {
  /// Inside 24 hours of their last message.
  open,

  /// Instagram only: 24 h – 7 days, a person (not a bot) may still answer.
  humanOnly,

  /// Too late: they have to write first.
  closed,
}

/// Instagram and WhatsApp DMs, through Inzo's server.
///
/// * New messages arrive as events (the server hears them the moment they
///   happen) — asked for every 4 s while the app is open, ~20 s in the background.
/// * The chat list is kept in step with Instagram by asking "what changed since
///   last time" every ~12 s, and in full every few minutes.
/// * Opening a chat loads its real history (photos, shares, story replies,
///   quotes, reactions, seen ticks).
class SocialAdapter extends ChannelAdapter {
  SocialAdapter(this.store, {required bool instagram}) : super(instagram ? Channel.ig : Channel.wa) {
    unawaited(loadQuotes());
  }

  final AppState store;
  bool get ig => channel == Channel.ig;

  Timer? _poll;
  bool _busy = false;
  bool _live = false;
  int _ticks = 0;
  DateTime _lastFull = DateTime(2000);
  String? _since;

  /// Conversations whose full history is on the phone.
  final _loaded = <String>{};

  /// Zernio's own unread count per conversation, the last time we looked. Only
  /// the growth of that number counts: Zernio doesn't know what you read in the
  /// Instagram app itself, so its absolute number drifts upward.
  final _srvUnread = <String, int>{};

  /// Conversations whose history couldn't be fetched (the chat shows "try again").
  static final historyError = <String, String>{};

  /// Instagram's own link to each conversation (for "open in Instagram").
  static final convUrl = <String, String>{};

  /// Bump when what's cached on the phone must be thrown away and fetched again.
  static const _schema = 25;
  String get _prefsKey => 'social_${channel.id}';

  /// Last problem (shown in Settings), null when fine.
  String? lastError;

  /// C30 (19-12): how many checks in a row failed (one hiccup at start-up isn't «disconnected»).
  int errorRuns = 0;
  bool errorHard = false;

  /// Shown as «قطعه» only when it's real: Instagram said so, or it failed twice in a row.
  bool get reallyDown => lastError != null && (errorHard || errorRuns >= 2);

  void _failed(Object e) {
    lastError = e is ApiError ? e.message : e.toString();
    errorRuns++;
    errorHard = e is ApiError && (e.code == 'not_connected' || e.code == 'business_only' || e.code == 'sub_required');
  }

  void _fine() {
    lastError = null;
    errorRuns = 0;
    errorHard = false;
  }

  /// True while the first list is being fetched.
  bool syncing = false;

  /// WhatsApp free replies this month (from the server).
  static int waUsed = 0;
  static int waCap = 1000;

  /// Live adapters by channel: one of them asks for events and hands each to its owner.
  static final _alive = <Channel, SocialAdapter>{};

  @override
  bool get isLive => _live;

  @override
  void start() {
    _live = true;
    _alive[channel] = this;
    unawaited(_restore().then((_) => _syncList(full: true)));
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) {
      _ticks++;
      // in the background every ~20 s is plenty
      if (!store.appActive && _ticks % 5 != 0) return;
      unawaited(_tick());
    });
  }

  @override
  void stop() {
    _poll?.cancel();
    _poll = null;
    _live = false;
    if (_alive[channel] == this) _alive.remove(channel);
  }

  String _cid(String conv) => '${channel.id}:$conv';

  /// The id Instagram / WhatsApp knows this chat by (for sending, history, read).
  String convOf(Conversation c) => _send[c.id] ?? c.id.substring(channel.id.length + 1);

  // ── one chat per person ──
  // The same person can reach us under two chat ids (the list's id and the id a
  // live event carries). Each person (their account id, else their username) keeps
  // the first chat they had on this phone; the list's id is what we send to.

  /// Another id of a chat → the id of the chat it is shown in.
  final _alias = <String, String>{};

  /// A person ('p:<id>' / 'u:<username>') → the id of their chat.
  final _who = <String, String>{};

  /// Chat (full id) → the id to send to, when that isn't its own id.
  final _send = <String, String>{};

  String _canon(String conv) => _alias[conv] ?? conv;

  List<String> _keys(String participant, String username) => [
        if (participant.isNotEmpty) 'p:$participant',
        if (username.isNotEmpty) 'u:${username.toLowerCase()}',
      ];

  /// Which chat [conv] belongs in. [fromList]: the id came from the chat list,
  /// so it's the one to send to.
  String _resolve(String conv, {String participant = '', String username = '', bool fromList = false}) {
    if (conv.isEmpty) return conv;
    var canon = _alias[conv];
    final keys = _keys(participant, username);
    if (canon == null) {
      for (final k in keys) {
        final c = _who[k];
        if (c != null) {
          canon = _canon(c);
          break;
        }
      }
    }
    canon ??= conv;
    if (canon != conv) {
      _alias[conv] = canon;
      // a chat this phone already had under the other id: one chat from now on
      final dup = store.conversation(_cid(conv));
      final into = store.conversation(_cid(canon));
      if (dup != null && into != null && !identical(dup, into)) _merge(dup, into);
      _saveAlias();
    }
    for (final k in keys) {
      if (_who[k] != canon) {
        _who[k] = canon;
        _saveAlias();
      }
    }
    if (fromList && canon != conv && _send[_cid(canon)] != conv) {
      _send[_cid(canon)] = conv;
      _saveAlias();
    }
    return canon;
  }

  /// Moves one chat's messages and state into another and drops it.
  void _merge(Conversation from, Conversation into) {
    if (store.openChatId == from.id) return; // not under the user's eyes; next time
    for (final m in from.messages) {
      if (m.id.startsWith('last:')) continue;
      final same = into.messages.any((x) => x.id == m.id || (x.mine == m.mine && x.text.trim() == m.text.trim() && x.kind == m.kind && x.at.difference(m.at).inSeconds.abs() < 180));
      if (!same) into.messages.add(m);
    }
    into.messages.sort((a, b) => a.at.compareTo(b.at));
    if (into.messages.where((m) => !m.id.startsWith('last:')).isNotEmpty) {
      // a placeholder older than real messages isn't the last word any more
      final real = into.messages.lastWhere((m) => !m.id.startsWith('last:'));
      into.messages.removeWhere((m) => m.id.startsWith('last:') && m.at.isBefore(real.at));
    }
    into.unread = (into.unread > from.unread ? into.unread : from.unread).clamp(0, 99);
    if (from.status == ConvStatus.waiting) into.status = ConvStatus.waiting;
    into.pinned = into.pinned || from.pinned;
    into.personal = into.personal || from.personal;
    into.assignee ??= from.assignee;
    into.followUp ??= from.followUp;
    final a = store.customer(into.customerId), b = store.customer(from.customerId);
    if (!identical(a, b)) {
      if ((a.photoPath == null || !File(a.photoPath!).existsSync()) && b.photoPath != null) a.photoPath = b.photoPath;
      if ((a.handle ?? '').isEmpty) a.handle = b.handle;
      if (a.note.trim().isEmpty) a.note = b.note;
      if (a.phone.trim().isEmpty) a.phone = b.phone;
      if (a.address.trim().isEmpty) a.address = b.address;
      if (a.postal.trim().isEmpty) a.postal = b.postal;
    }
    store.conversations.remove(from);
    store.convMeta.remove(from.id);
    _loaded.remove(from.id);
    store.liveTick();
  }

  /// Chats this phone already has twice (from before this version): one per username.
  void _mergeOld(Set<String> listed) {
    final mine = store.conversations.where((c) => c.channel == channel).toList();
    final byUser = <String, List<Conversation>>{};
    for (final c in mine) {
      final h = (store.customer(c.customerId).handle ?? '').trim().toLowerCase();
      if (h.isEmpty) continue;
      (byUser[h] ??= []).add(c);
    }
    for (final e in byUser.entries) {
      final list = e.value;
      if (list.length < 2) continue;
      // keep the one the list knows (it's the id to send to), else the newest
      list.sort((a, b) {
        final la = listed.contains(convOf(a)) ? 1 : 0, lb = listed.contains(convOf(b)) ? 1 : 0;
        if (la != lb) return lb - la;
        return b.lastAt.compareTo(a.lastAt);
      });
      final keep = list.first;
      for (final d in list.skip(1)) {
        final conv = d.id.substring(channel.id.length + 1);
        _alias[conv] = keep.id.substring(channel.id.length + 1);
        _merge(d, keep);
      }
      _who['u:${e.key}'] = keep.id.substring(channel.id.length + 1);
    }
    _saveAlias();
  }

  Timer? _aliasTimer;
  void _saveAlias() {
    _aliasTimer?.cancel();
    _aliasTimer = Timer(const Duration(seconds: 2), () async {
      try {
        final p = await SharedPreferences.getInstance();
        await p.setString('${_prefsKey}_alias', jsonEncode({'a': _alias, 'w': _who, 's': _send}));
      } catch (_) {}
    });
  }

  /// Old versions kept placeholders ("[Attachment]", "File") and wrong counts on the
  /// phone: the first start of this version throws those away and fetches again.
  Future<void> _restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      final al = p.getString('${_prefsKey}_alias');
      if (al != null) {
        final m = jsonDecode(al);
        if (m is Map) {
          (m['a'] as Map? ?? {}).forEach((k, v) => _alias['$k'] = '$v');
          (m['w'] as Map? ?? {}).forEach((k, v) => _who['$k'] = '$v');
          (m['s'] as Map? ?? {}).forEach((k, v) => _send['$k'] = '$v');
        }
      }
      final raw = p.getString('${_prefsKey}_unread');
      if (raw != null) {
        final m = jsonDecode(raw);
        if (m is Map) m.forEach((k, v) => _srvUnread['$k'] = v is num ? v.toInt() : 0);
      }
      if ((p.getInt('${_prefsKey}_schema') ?? 0) < _schema) {
        _purge(all: true);
        await p.setInt('${_prefsKey}_schema', _schema);
      }
    } catch (_) {}
  }

  Timer? _saveTimer;
  void _saveUnread() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () async {
      try {
        final p = await SharedPreferences.getInstance();
        await p.setString('${_prefsKey}_unread', jsonEncode(_srvUnread));
      } catch (_) {}
    });
  }

  /// Forgets what's cached for this channel's chats (keeps receipts / orders).
  void _purge({bool all = false}) {
    for (final c in store.conversations.where((c) => c.channel == channel)) {
      // what you are typing / sending right now stays
      c.messages.removeWhere((m) => !(m.paid || m.orderId != null) && !(m.mine && m.status <= 0 && !m.id.startsWith('z:')));
      if (all) {
        c.unread = 0;
        c.status = ConvStatus.done;
      }
    }
    _loaded.clear();
    historyError.clear();
    if (all) _srvUnread.clear();
    store.liveTick();
  }

  /// Pull-to-refresh: fetches the list again (newest first) without emptying the
  /// screen; open chats reload their history.
  Future<void> refreshNow() async {
    _since = null;
    historyError.clear();
    _asked.clear();
    _picTried.clear();
    await _syncList(full: true);
    final open = store.conversation(store.openChatId ?? '');
    if (open != null && open.channel == channel) await loadHistory(open);
    await _tick(force: true);
  }

  void refresh() => unawaited(refreshNow());

  /// Instagram (through Zernio) asked us to slow down: no calls until then.
  static DateTime _coolUntil = DateTime(2000);
  static bool get _cooling => DateTime.now().isBefore(_coolUntil);
  static void _cool(Object e) {
    if (e is ApiError && (e.code == 'busy' || e.status == 429 || e.status == 503)) {
      _coolUntil = DateTime.now().add(const Duration(seconds: 30));
    }
  }

  Future<void> _tick({bool force = false}) async {
    if (_busy || !Server.hasSession || _cooling) return;
    _busy = true;
    try {
      // the list: what changed every ~12 s, everything every 5 minutes
      if (DateTime.now().difference(_lastFull).inMinutes >= 5) {
        await _syncList(full: true);
      } else if (force || _ticks % 3 == 0) {
        await _syncList(full: false);
      }
      // Instagram's adapter fetches events for both; WhatsApp's only when Instagram isn't running
      final other = _alive[Channel.ig];
      if (ig || other == null || !other._live) {
        final events = await SocialApi.events(store.settings.socialAfter);
        var after = store.settings.socialAfter;
        for (final e in events) {
          if (e.id > after) after = e.id;
          _alive[e.ig ? Channel.ig : Channel.wa]?._apply(e);
        }
        if (after != store.settings.socialAfter) store.updateSettings((x) => x.socialAfter = after);
      }
      if (lastError != null || errorRuns > 0) {
        _fine();
        store.liveTick();
      }
    } catch (e) {
      _cool(e);
      // a short "wait" from Instagram isn't an error to show
      if (!_cooling) _failed(e);
      if (e is ApiError && (e.code == 'not_connected' || e.code == 'business_only' || e.code == 'sub_required')) {
        _live = false;
        store.liveTick();
      }
    } finally {
      _busy = false;
    }
  }

  void _apply(SocialEvent e) {
    final d = e.data;
    if (e.kind == 'status' && d['status'] == 'disconnected') {
      lastError = ig ? tl('اینستاگرام قطع شد؛ از تنظیمات دوباره وصلش کن', 'Instagram was disconnected — reconnect it in Settings') : tl('واتس‌اپ قطع شد؛ از تنظیمات دوباره وصلش کن', 'WhatsApp was disconnected — reconnect it in Settings');
      errorHard = true;
      store.liveTick();
      return;
    }
    // they saw your messages
    if (e.kind == 'read') {
      final c = store.conversation(_cid(_canon('${d['conv'] ?? ''}')));
      if (c == null) return;
      for (final m in c.messages) {
        if (m.mine && m.status == 1) m.status = 2;
      }
      store.liveTick();
      return;
    }
    // T7: the smart seller answered on Inzo's server while this phone was away
    if (e.kind == 'seller') {
      final c = store.conversation(_cid(_canon('${d['conv'] ?? ''}')));
      if (c != null) SalesAgent.fromServer(store, c, Map<String, dynamic>.from(d));
      return;
    }
    // C5 (24-12): the smart DM for the next post found its post
    if (e.kind == 'next_bound') {
      unawaited(NextBound.came(d, e.at));
      if (store.settings.localNotifs && DateTime.now().difference(e.at).inHours < 12) {
        unawaited(Notifier.show('Inzo', store.isFa ? 'دایرکت هوشمند روی «${d['title'] ?? 'پست تازه'}» روشن شد. اگه این پست نبود، تو اینزو بگو «این نبود»' : 'The smart DM is on for “${d['title'] ?? 'your new post'}”. Not this one? Say so in Inzo'));
      }
      return;
    }
    if (e.kind != 'message' && e.kind != 'story') return;
    final conv = '${d['conv'] ?? ''}';
    if (conv.isEmpty) return;
    final out = d['out'] == true;
    // your own answer in a chat this phone doesn't have under that id, and nothing
    // says whose chat it is: the list brings it in its right place (no second chat)
    if (out && '${d['participant'] ?? ''}'.isEmpty && store.conversation(_cid(_canon(conv))) == null) {
      store.liveTick();
      return;
    }
    final c = _conversation(conv, out ? '' : '${d['name'] ?? ''}', out ? '' : '${d['username'] ?? ''}', out ? null : d['picture']?.toString(), participant: '${d['participant'] ?? ''}');
    // an answer (from Inzo or from the Instagram app itself): nothing is waiting any more
    if (out) {
      c.unread = 0;
      if (c.status == ConvStatus.waiting) c.status = ConvStatus.done;
    } else {
      // Zernio's own counter will grow by one for this message: don't count it twice
      _srvUnread[conv] = (_srvUnread[conv] ?? 0) + 1;
      _saveUnread();
    }
    // a chat whose history is on the phone: fetch the real messages (with media, quotes, ticks)
    if (_loaded.contains(c.id)) {
      final before = c.messages.where((m) => m.sender == Sender.customer).length;
      unawaited(loadHistory(c).then((_) {
        final after = c.messages.where((m) => m.sender == Sender.customer).length;
        if (!out && after > before) {
          final m = c.lastFromCustomer;
          if (m != null) {
            // counts + notification + assistant, without adding it twice
            c.messages.remove(m);
            store.receive(c, m, openNow: store.openChatId == c.id, automate: !ig || d['story'] == null);
          }
        }
      }));
      return;
    }
    final text = '${d['text'] ?? ''}';
    final att = d['att'] is List ? (d['att'] as List).whereType<Map>().toList() : const <Map>[];
    final first = att.isEmpty ? null : att.first;
    final shown = text.isNotEmpty ? text : (first == null ? '' : _attLabel('${first['type']}', '${first['kind'] ?? ''}'));
    final kind = first == null ? MsgKind.text : _kindFor('${first['type']}', '${first['kind'] ?? ''}');
    final id = 'ev${e.id}';
    if (c.messages.any((m) => m.id == id)) return;
    _dropPlaceholder(c);
    if (out) {
      final dup = c.messages.reversed.take(8).any((m) => m.mine && m.text.trim() == text.trim() && e.at.difference(m.at).inMinutes.abs() < 5);
      if (!dup) c.messages.add(Message(id: id, sender: Sender.me, kind: MsgKind.text, text: shown.isEmpty ? '❤️' : shown, at: e.at, status: 1, canEdit: false));
      store.liveTick();
      return;
    }
    final story = d['story']?.toString();
    final m = Message(
      id: id,
      sender: Sender.customer,
      kind: text.isEmpty ? kind : MsgKind.text,
      text: story == 'mention' ? 'تو استوریش ازت اسم برد' : (shown.isEmpty ? '❤️' : shown),
      at: e.at,
      canEdit: false,
    )..storyReply = story == 'reply';
    store.receive(c, m, openNow: store.openChatId == c.id, automate: !ig || story == null);
    // the real message (with its picture) as soon as it's there
    if (att.isNotEmpty || store.openChatId == c.id) unawaited(loadHistory(c));
  }

  /// Display name: the person's name (Instagram full name, WhatsApp name);
  /// the username shows in their profile.
  String _title(String name, String username) {
    if (ig) return name.isNotEmpty ? name : (username.isNotEmpty ? username : 'Instagram');
    return name.isNotEmpty ? name : (username.isNotEmpty ? username : 'WhatsApp');
  }

  Conversation _conversation(String conv, String name, String username, String? picture, {String participant = '', bool fromList = false}) {
    conv = _resolve(conv, participant: participant, username: username, fromList: fromList);
    final id = _cid(conv);
    final title = _title(name, username);
    final cust = store.ensureCustomer(id, title, nameEn: title);
    if (username.isNotEmpty) cust.handle = username;
    // a real name wins; a bare handle only replaces a placeholder or another handle
    final placeholder = cust.name == 'Instagram' || cust.name == 'WhatsApp' || cust.name == cust.handle || cust.name.isEmpty;
    final better = name.isNotEmpty || (username.isNotEmpty && placeholder);
    if (better && cust.name != title) {
      cust.name = title;
      cust.nameEn = title;
    }
    _photo(conv, cust, picture);
    return store.ensureConversation(id, cust.id, channel);
  }

  // ── profile photos ──
  // Instagram's own link first (it may have expired, or not open without a VPN);
  // then through Inzo's server, which keeps a copy and takes a fresh link from Zernio.
  // Kept for good in Inzo's folder under the chat's own name, so it shows at
  // once next time with no network. A failed try is retried later (1, 5, 30
  // minutes), and a photo already on the phone stays until a new one arrives.

  final _picTried = <String, (int, DateTime)>{}; // conv → (tries, not before)
  final _picJobs = <Future<void> Function()>[];
  int _picRunning = 0;
  int _directFails = 0;
  static const _picWait = [Duration(minutes: 1), Duration(minutes: 5), Duration(minutes: 30)];

  File _picFile(String conv) {
    final root = Media.docs.isNotEmpty ? Media.docs : Directory.systemTemp.path;
    final safe = conv.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return File('$root/inzo_avatars/${channel.name}_$safe.jpg');
  }

  void _photo(String conv, Customer cust, String? picture) {
    final have = cust.photoPath;
    if (have != null && File(have).existsSync()) return;
    final kept = _picFile(conv);
    if (kept.existsSync() && kept.lengthSync() > 0) {
      cust.photoPath = kept.path;
      return;
    }
    final t = _picTried[conv];
    if (t != null && (t.$1 > _picWait.length || DateTime.now().isBefore(t.$2))) return;
    final tries = (t?.$1 ?? 0) + 1;
    _picTried[conv] = (tries, DateTime.now().add(_picWait[(tries - 1).clamp(0, _picWait.length - 1)]));
    _picJobs.add(() async {
      String? p;
      // (after three links in a row that don't open, straight to the server)
      if (picture != null && picture.startsWith('http') && _directFails < 3) {
        p = await Server.cacheUrl(picture, ext: '.jpg');
        _directFails = p == null ? _directFails + 1 : 0;
      }
      p ??= await _serverPic(conv);
      if (p == null) return;
      try {
        kept.parent.createSync(recursive: true);
        final tmp = File('${kept.path}.part');
        await File(p).copy(tmp.path);
        await tmp.rename(kept.path);
        p = kept.path;
      } catch (_) {}
      cust.photoPath = p;
      _picTried.remove(conv);
      store.liveTick();
    });
    _pumpPics();
  }

  void _pumpPics() {
    while (_picRunning < 4 && _picJobs.isNotEmpty) {
      final job = _picJobs.removeAt(0);
      _picRunning++;
      job().catchError((Object _) {}).whenComplete(() {
        _picRunning--;
        _pumpPics();
      });
    }
  }

  Future<String?> _serverPic(String conv) async {
    if (_cooling) return null;
    try {
      final bytes = await SocialApi.pic(ig, conv);
      if (bytes.length < 100) return null;
      final root = Media.docs.isNotEmpty ? Media.docs : Directory.systemTemp.path;
      final dir = Directory('$root/inzo_social');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final f = File('${dir.path}/pic_${ig ? 'ig' : 'wa'}_${conv.hashCode.toUnsigned(32).toRadixString(16)}_${conv.length}.jpg');
      await f.writeAsBytes(bytes, flush: true);
      return f.path;
    } catch (_) {
      return null;
    }
  }

  static final _bracket = RegExp(r'^\[(.+)\]$');

  /// Zernio's list says "[Attachment]", "[Shared post]"… → our words.
  static String _lastText(String s) {
    final m = _bracket.firstMatch(s.trim());
    if (m == null) return s;
    final k = m.group(1)!.toLowerCase();
    if (k.contains('story')) return 'استوری';
    if (k.contains('reel')) return 'ریلز';
    if (k.contains('share') || k.contains('post')) return 'پست';
    if (k.contains('audio') || k.contains('voice')) return 'پیام صوتی';
    if (k.contains('video')) return 'ویدیو';
    if (k.contains('image') || k.contains('photo')) return 'عکس';
    if (k.contains('sticker') || k.contains('like') || k.contains('heart')) return '❤️';
    if (k.contains('file') || k.contains('document')) return 'فایل';
    if (k.contains('gif')) return 'گیف';
    return 'پیام';
  }

  static MsgKind _kindOfLast(String shown) => switch (shown) {
        'عکس' || 'گیف' => MsgKind.photo,
        'ویدیو' => MsgKind.video,
        'پیام صوتی' => MsgKind.voice,
        'فایل' => MsgKind.file,
        _ => MsgKind.text,
      };

  void _dropPlaceholder(Conversation c) => c.messages.removeWhere((m) => m.id.startsWith('last:'));

  /// Where the next (older) page of the chat list starts; null = all loaded.
  String? _moreCursor;
  bool _moreBusy = false;
  bool get hasMore => _moreCursor != null;

  /// The chat list: the newest page first (shown right away), then a second one;
  /// older chats come in as you scroll down ([loadMore]). Or only what changed.
  Future<void> _syncList({required bool full}) async {
    if (full) _lastFull = DateTime.now();
    final first = !store.conversations.any((c) => c.channel == channel && c.messages.isNotEmpty);
    if (first) {
      syncing = true;
      store.liveTick();
    }
    try {
      if (full || _since == null) {
        String? cursor;
        for (var page = 0; page < 2; page++) {
          final (l, next) = await SocialApi.conversations(ig, cursor: cursor);
          _applyList(l, first: first && page == 0);
          if (syncing) syncing = false;
          store.liveTick(); // each page shows as soon as it's here, newest first
          cursor = next;
          if (next == null || l.isEmpty) break;
        }
        _moreCursor = cursor;
      } else {
        final (l, _) = await SocialApi.conversations(ig, since: _since);
        _applyList(l, first: false);
      }
      _since = SocialApi.lastServerTime;
      _saveUnread();
      _fine();
      unawaited(_enrich());
    } catch (e) {
      _failed(e);
    }
    if (syncing) syncing = false;
    store.liveTick();
  }

  /// The next page of older chats (the inbox asks near the end of the list).
  Future<void> loadMore() async {
    final cursor = _moreCursor;
    if (cursor == null || _moreBusy || !_live) return;
    _moreBusy = true;
    try {
      final (l, next) = await SocialApi.conversations(ig, cursor: cursor);
      _applyList(l, first: false, older: true);
      _moreCursor = (next == null || l.isEmpty) ? null : next;
      _saveUnread();
      store.liveTick();
      unawaited(_enrich());
    } catch (_) {
    } finally {
      _moreBusy = false;
    }
  }

  /// All running Instagram / WhatsApp lists: one more page each.
  static Future<void> loadMoreAll() async {
    for (final a in _alive.values.toList()) {
      await a.loadMore();
    }
  }

  static bool get anyMore => _alive.values.any((a) => a._live && a.hasMore);

  void _applyList(List<SocialConv> list, {required bool first, bool older = false}) {
    for (final s in list) {
      if (s.id.isEmpty) continue;
      if (s.url != null) convUrl[s.id] = s.url!;
      final existed = store.conversation(_cid(_resolve(s.id, participant: s.participant, username: s.username, fromList: true))) != null;
      final c = _conversation(s.id, s.name, s.username, s.picture, participant: s.participant, fromList: true);
      if (s.archived && !c.archived) c.archived = true;
      if (s.follows != null) _follows[c.id] = s.follows!;
      if (s.verified) _verified.add(c.id);
      // unread: only what came in since we last looked (see [_srvUnread])
      final prev = _srvUnread[s.id];
      _srvUnread[s.id] = s.unread;
      var grew = 0;
      if (first || older) {
        // what was already there before this phone looked isn't "new" — unless another
        // device of this account says it's still unread / waiting (then that came with it)
        if (!existed && !store.convMeta.containsKey(c.id)) {
          c.unread = 0;
          c.status = ConvStatus.done;
        }
      } else if (!existed) {
        grew = s.unread > 0 ? s.unread : 1;
      } else if (prev != null && s.unread > prev) {
        grew = s.unread - prev;
      }
      if (grew > 0) {
        c.unread = (c.unread + grew).clamp(0, 99);
        c.status = ConvStatus.waiting;
      } else if (!first && !older && s.unread == 0 && c.unread > 0) {
        // read somewhere else (in Instagram itself): not unread here either
        c.unread = 0;
      } else if (s.unread > 0 && c.unread > s.unread) {
        // never more than Instagram itself says
        c.unread = s.unread;
      }
      // the last word is yours: nothing waiting
      if (s.lastOut == true && c.unread > 0) c.unread = 0;
      final at = s.at;
      if (at == null) continue;
      final newer = c.messages.isEmpty || at.difference(c.lastAt).inSeconds > 1;
      final placeholder = c.messages.isNotEmpty && c.messages.last.id == 'last:${s.id}';
      if (!newer && !(placeholder && s.lastOut != null)) continue;
      if (_loaded.contains(c.id)) {
        // its history is on the phone: bring in the real new messages
        if (newer) unawaited(loadHistory(c));
        continue;
      }
      _setLast(c, s, theirsGuess: grew > 0 || ((first || older) && s.unread > 0) || (prev == null && !first && !older));
    }
    if (first) _mergeOld(list.map((s) => s.id).toSet());
  }

  /// The one-line preview of a chat whose history isn't on the phone yet.
  void _setLast(Conversation c, SocialConv s, {required bool theirsGuess}) {
    final at = s.at;
    if (at == null) return;
    var shown = _lastText(s.last);
    final k = (s.lastKind ?? '').toLowerCase();
    if ((shown.isEmpty || shown == 'پیام') && k.isNotEmpty && k != 'text') shown = _lastText('[$k]');
    // who wrote it: the server knows; otherwise a growing counter means them
    final theirs = s.lastOut != null ? !s.lastOut! : theirsGuess;
    _dropPlaceholder(c);
    c.messages.add(Message(
      id: 'last:${s.id}',
      sender: theirs ? Sender.customer : Sender.me,
      kind: _kindOfLast(shown),
      text: shown.isEmpty ? 'پیام' : shown,
      at: at,
      status: 1,
      canEdit: false,
    ));
    if (!theirs) {
      c.unread = 0;
      if (c.status == ConvStatus.waiting) c.status = ConvStatus.done;
    }
  }

  /// Chats asked about this session (photo / name / last message), so we ask once.
  final _asked = <String>{};
  bool _enriching = false;
  DateTime _lastEnrich = DateTime(2000);

  /// Fills in the photo, full name and real last message for chats the list left
  /// blank — a few at a time, newest first, cached on the server after the first time.
  Future<void> _enrich() async {
    if (_enriching) return;
    _enriching = true;
    // one small batch at a time, at most every 20 s (each chat costs Zernio two requests)
    if (_cooling || DateTime.now().difference(_lastEnrich).inSeconds < 20) {
      _enriching = false;
      return;
    }
    _lastEnrich = DateTime.now();
    try {
      for (var round = 0; round < 1; round++) {
        final need = <String>[];
        final mine = store.conversations.where((c) => c.channel == channel && !c.archived).toList()..sort((a, b) => b.lastAt.compareTo(a.lastAt));
        for (final c in mine) {
          final conv = convOf(c);
          if (_asked.contains(conv)) continue;
          final cust = store.customer(c.customerId);
          final noPhoto = cust.photoPath == null || !File(cust.photoPath!).existsSync();
          final last = c.messages.isEmpty ? null : c.messages.last;
          final vague = last != null && last.id.startsWith('last:') && (last.text == 'پیام' || last.text.isEmpty);
          if (noPhoto || vague) need.add(conv);
          if (need.length >= 6) break;
        }
        if (need.isEmpty) break;
        _asked.addAll(need);
        final got = await SocialApi.enrich(ig, need);
        for (final s in got) {
          final c = store.conversation(_cid(_canon(s.id)));
          if (c == null) continue;
          _conversation(s.id, s.name, s.username, s.picture);
          final last = c.messages.isEmpty ? null : c.messages.last;
          if (last != null && last.id.startsWith('last:') && s.at != null && (s.at!.difference(last.at).inSeconds.abs() <= 90)) {
            _setLast(c, s, theirsGuess: last.sender == Sender.customer);
          }
        }
        store.liveTick();
      }
    } catch (e) {
      _cool(e);
    } finally {
      _enriching = false;
    }
  }

  /// Instagram: whether a person follows your page / has a blue tick (from the list).
  static final _follows = <String, bool>{};
  static final _verified = <String>{};
  static bool? follows(Conversation c) => _follows[c.id];
  static bool verified(Conversation c) => _verified.contains(c.id);

  final _loading = <String, Future<void>>{};
  Set<String> _recent = {};

  @override
  Future<void> loadHistory(Conversation c) {
    // one fetch at a time per chat (events and the list can both ask)
    return _loading[c.id] ??= _load(c).whenComplete(() => _loading.remove(c.id));
  }

  Future<void> _load(Conversation c) async {
    final conv = convOf(c);
    try {
      final (list, _) = await SocialApi.messages(ig, conv);
      historyError.remove(c.id);
      // still sending / failed, and just sent but not in Instagram's history yet (it lags
      // a little): both stay, or the message vanishes until the next reload
      final now = DateTime.now();
      final pending = c.messages.where((m) => m.mine && !m.id.startsWith('z:') && !m.id.startsWith('last:') && (m.status <= 0 || now.difference(m.at).inMinutes < 15)).toList();
      final old = {for (final m in c.messages) m.id: m};
      final fresh = <Message>[];
      final files = <Future<void>>[];
      // only the newest messages ask Instagram for fresh links on their own; older ones when tapped
      _recent = list.reversed.take(40).map((x) => x.id).toSet();
      for (final s in list) {
        fresh.addAll(_build(c, conv, s, old, files));
      }
      if (list.isEmpty && c.messages.every((m) => m.id.startsWith('last:'))) {
        // nothing came back: keep the preview rather than an empty chat
        _loaded.add(c.id);
        return;
      }
      // keep receipts / orders you attached to older messages
      for (final m in c.messages) {
        if ((m.paid || m.orderId != null) && !fresh.any((x) => x.id == m.id)) fresh.add(m);
      }
      // a just-sent one that the history now has (same kind, same text, close in time) isn't kept twice
      bool inHistory(Message p) => fresh.any((x) =>
          x.mine && x.id.startsWith('z:') && x.kind == p.kind && (p.kind != MsgKind.text || x.text.trim() == p.text.trim()) && x.at.difference(p.at).inMinutes.abs() <= 5);
      fresh.addAll(pending.where((p) => p.status <= 0 || !inHistory(p)));
      final hidden = store.settings.hiddenMsgs.toSet(); // deleted "for me"
      if (hidden.isNotEmpty) fresh.removeWhere((m) => hidden.contains(m.id));
      fresh.sort((a, b) => a.at.compareTo(b.at));
      // seen works like a watermark: everything before the last seen message was seen too,
      // and so was everything before their newest reply
      final seenAt = fresh.where((m) => m.mine && m.status == 2).fold<DateTime?>(null, (t, m) => t == null || m.at.isAfter(t) ? m.at : t);
      final repliedAt = fresh.where((m) => m.sender == Sender.customer).fold<DateTime?>(null, (t, m) => t == null || m.at.isAfter(t) ? m.at : t);
      for (final m in fresh) {
        if (!m.mine || m.status != 1) continue;
        if ((seenAt != null && !m.at.isAfter(seenAt)) || (repliedAt != null && m.at.isBefore(repliedAt))) m.status = 2;
      }
      c.messages
        ..clear()
        ..addAll(fresh);
      _loaded.add(c.id);
      // answered (here or in the Instagram app): nothing is waiting
      final last = c.messages.lastWhere((m) => m.sender != Sender.system, orElse: () => c.messages.isEmpty ? Message(id: '', sender: Sender.system, kind: MsgKind.text, text: '', at: DateTime(2000)) : c.messages.last);
      if (last.mine) {
        c.unread = 0;
        if (c.status == ConvStatus.waiting) c.status = ConvStatus.done;
      }
      store.liveTick();
      if (files.isNotEmpty) {
        await Future.wait(files);
        store.liveTick();
      }
    } catch (e) {
      historyError[c.id] = e is ApiError ? e.message : tl('پیام‌های این گفتگو نیومدن؛ اینترنت رو چک کن و دوباره امتحان کن', 'This chat’s messages didn’t load — check your internet and try again');
      store.liveTick();
    }
  }

  /// One message from Instagram / WhatsApp → the bubbles Inzo shows (one per photo, then the text).
  List<Message> _build(Conversation c, String conv, SocialMsg s, Map<String, Message> old, List<Future<void>> files) {
    final out = <Message>[];
    final base = 'z:${s.id}';
    final sender = s.out ? Sender.me : Sender.customer;
    final status = s.failed ? -1 : (s.read ? 2 : 1);
    // G1 (23-12): Instagram's copy may come back without the quote you made: Inzo keeps it
    final quoted = s.quoted == null ? _quotes[s.id] : 'z:${s.quoted}';
    final atts = s.att.where((a) => a.url != null || a.preview != null || a.link != null || a.refresh || a.type == 'sticker').toList();
    final album = atts.where((a) => _isMedia(a)).length > 1 ? base : null;

    void fetch(Message m, SocialAtt a, String? url) {
      final ref = '${ig ? 'ig' : 'wa'}|$conv|${s.id}|${a.index}';
      m.remote = a.refresh || url != null ? ref : null;
      final prev = old[m.id];
      // already on the phone from before
      if (prev?.localPath != null && File(prev!.localPath!).existsSync()) {
        m.localPath = prev.localPath;
        m.width = prev.width;
        m.height = prev.height;
        return;
      }
      // E14 (21-12): something you just sent from Inzo comes back from the server under its
      // own id — keep the file you sent (and its length / waveform) instead of a download
      if (prev == null && s.out) {
        final mine = c.messages.where((x) =>
            !x.id.startsWith('z:') && x.mine && x.kind == m.kind && x.localPath != null &&
            File(Media.resolve(x.localPath!)).existsSync() && (x.at.difference(s.at).inSeconds).abs() < 300).toList();
        if (mine.isNotEmpty) {
          final x = mine.last;
          m.localPath = x.localPath;
          m.width = x.width;
          m.height = x.height;
          if (m.duration == 0) m.duration = x.duration;
          m.waveform ??= x.waveform;
          return;
        }
      }
      // a video's cover picture comes by itself (the video when you tap it)
      if (m.kind == MsgKind.video && a.preview != null) {
        files.add(Server.cacheUrl(a.preview!, key: 'zprev:$ref').then((p) {
          if (p != null) m.thumbPath = p;
        }));
      }
      // photos come by themselves; videos, voice and files when you tap them
      if (m.kind != MsgKind.photo) return;
      final recent = _recent.contains(s.id);
      if (url == null && !(a.refresh && recent)) return;
      files.add(_download(m, url, ref, refresh: recent));
    }

    for (var i = 0; i < atts.length; i++) {
      final a = atts[i];
      final id = i == 0 && s.text.isEmpty ? base : '$base#$i';
      final shareKind = _shareOf(a);
      Message m;
      if (a.type == 'sticker' && a.url == null) {
        // Instagram's ❤️
        m = Message(id: id, sender: sender, kind: MsgKind.text, text: '❤️', at: s.at, status: status, canEdit: false, replyToId: i == 0 ? quoted : null);
      } else if (shareKind != null) {
        // a shared post / reel / story: its picture (or the reel itself) + a link to open it
        final pic = a.preview ?? (a.type == 'image' || a.type == 'share' ? a.url : null);
        final reel = pic == null && a.type == 'video' && (a.url != null || a.refresh);
        final title = (a.title ?? '').trim();
        m = Message(
          id: id,
          sender: sender,
          kind: reel ? MsgKind.video : (pic != null || (a.refresh && a.type != 'video') ? MsgKind.photo : MsgKind.text),
          text: [shareKind, if (title.isNotEmpty) title].join('\n'),
          at: s.at,
          status: status,
          canEdit: false,
          replyToId: i == 0 ? quoted : null,
        )..link = a.link ?? _profileLink(c);
        if (m.kind != MsgKind.text) fetch(m, a, reel ? a.url : pic);
      } else if (a.type == 'template') {
        m = Message(
          id: id,
          sender: sender,
          kind: MsgKind.text,
          text: [a.title, a.subtitle].whereType<String>().where((x) => x.trim().isNotEmpty).join('\n').trim().isEmpty
              ? 'پیام دکمه‌دار'
              : [a.title, a.subtitle].whereType<String>().where((x) => x.trim().isNotEmpty).join('\n'),
          at: s.at,
          status: status,
          canEdit: false,
          replyToId: i == 0 ? quoted : null,
        )..link = a.link;
      } else {
        final kind = _kindOf(a.type, a.mime, a.url);
        m = Message(
          id: id,
          sender: sender,
          kind: kind,
          text: _label(kind),
          at: s.at,
          status: status,
          canEdit: false,
          replyToId: i == 0 ? quoted : null,
          fileName: kind == MsgKind.file ? (a.name ?? 'فایل') : null,
        );
        fetch(m, a, a.url ?? a.preview);
      }
      if (a.buttons.isNotEmpty) m.buttons = [for (var k = 0; k < a.buttons.length; k += 3) a.buttons.sublist(k, (k + 3).clamp(0, a.buttons.length))];
      m
        ..albumId = _isMedia(a) ? album : null
        ..storyReply = s.storyReply && i == 0;
      m.reaction = s.text.isEmpty && i == atts.length - 1 ? s.reaction : null;
      _keepLocal(m, old);
      out.add(m);
    }

    if (s.text.isNotEmpty || atts.isEmpty) {
      String? text;
      String? link;
      if (s.deleted) {
        text = 'این پیام حذف شد';
      } else if (s.storyMention) {
        text = 'تو استوریش ازت اسم برد';
        link = _profileLink(c);
      } else if (s.text.isNotEmpty) {
        text = s.text;
      } else if (s.hidden || s.att.isNotEmpty) {
        // Instagram keeps this one to itself (e.g. a reel from a private page, a GIF, a call):
        // a quiet note in the middle of the chat, tap to open it in Instagram
        final label = s.att.isNotEmpty ? _attLabel(s.att.first.type, s.att.first.kind) : null;
        out.add(Message(
          id: base,
          sender: Sender.system,
          kind: MsgKind.text,
          text: label == null
              ? (s.out ? 'یه پیام فرستادی که فقط تو اینستاگرام دیده می‌شه' : 'یه پیام اومد که فقط تو اینستاگرام دیده می‌شه')
              : '$label · فقط تو اینستاگرام دیده می‌شه',
          at: s.at,
          canEdit: false,
        )
          ..service = true
          ..link = _openLink(conv, c));
        return out;
      }
      if (text != null) {
        final m = Message(
          id: base,
          sender: sender,
          kind: MsgKind.text,
          text: text,
          at: s.at,
          status: status,
          canEdit: false,
          replyToId: atts.isEmpty ? quoted : null,
          reaction: s.reaction,
        )
          ..storyReply = s.storyReply && atts.isEmpty
          ..link = link;
        if (s.quick.isNotEmpty) {
          m.buttons = [for (var k = 0; k < s.quick.length; k += 3) s.quick.sublist(k, (k + 3).clamp(0, s.quick.length))];
          m.keyboard = true;
        }
        // the story they answered: a small picture on the bubble
        final story = s.storyUrl;
        if (s.storyReply && story != null) {
          files.add(Server.cacheUrl(story, key: 'story:${s.id}').then((p) {
            if (p != null) m.thumbPath = p;
          }));
        }
        _keepLocal(m, old);
        out.add(m);
      }
    }
    return out;
  }

  // G1: your quotes on Instagram (message id → the one it answers), the last 400, on this phone
  static Map<String, String> _quotes = {};
  static bool _quotesIn = false;

  static Future<void> loadQuotes() async {
    if (_quotesIn) return;
    _quotesIn = true;
    try {
      final s = (await SharedPreferences.getInstance()).getString('ig_quotes');
      if (s != null) _quotes = {...(jsonDecode(s) as Map).map((k, v) => MapEntry('$k', '$v')), ..._quotes};
    } catch (_) {}
  }

  static void _keepQuote(String id, String of) {
    _quotes[id] = of;
    while (_quotes.length > 400) {
      _quotes.remove(_quotes.keys.first);
    }
    unawaited(SharedPreferences.getInstance().then((p) => p.setString('ig_quotes', jsonEncode(_quotes))));
  }

  /// Receipts and orders attached to a message survive a refresh.
  void _keepLocal(Message m, Map<String, Message> old) {
    final p = old[m.id];
    if (p == null) return;
    m.paid = p.paid;
    m.amount = p.amount;
    m.orderId = p.orderId;
  }

  Future<void> _download(Message m, String? url, String ref, {bool refresh = true}) async {
    String? p;
    if (url != null) p = await Server.cacheUrl(url, key: 'zatt:$ref');
    // Instagram's link expired: ask for a fresh one
    if (p == null && m.remote != null && refresh) {
      try {
        final parts = ref.split('|');
        final fresh = await SocialApi.attachmentUrl(parts[0] == 'ig', parts[1], parts[2], int.tryParse(parts[3]) ?? 0);
        if (fresh != null) p = await Server.cacheUrl(fresh, key: 'zatt:$ref');
      } catch (_) {}
    }
    if (p == null) return;
    m.localPath = p;
    if (m.kind == MsgKind.photo) {
      final (w, h) = await imageSize(p);
      m.width = w;
      m.height = h;
    }
  }

  /// Attachments being downloaded right now (the chat shows a ring on them).
  static final downloading = ValueNotifier<Set<String>>(<String>{});

  /// Bytes so far / total of each download in [downloading] (by its remote ref).
  static final progress = <String, (int, int)>{};
  static final progressTick = ValueNotifier<int>(0);

  static final _cancelled = <String>{};

  /// Stops a download (the × on the ring); the half file is thrown away.
  static void cancelDownload(String ref) {
    if (downloading.value.contains(ref)) _cancelled.add(ref);
  }

  static double? fractionOf(String? ref) {
    if (ref == null || !downloading.value.contains(ref)) return null;
    final p = progress[ref];
    if (p == null || p.$2 <= 0) return 0;
    return (p.$1 / p.$2).clamp(0.0, 1.0);
  }

  /// Downloads (again) a message's photo / video / file when it's opened.
  static Future<String?> fetchRemote(Message m) async {
    final r = m.remote;
    if (r == null) return null;
    final parts = r.split('|');
    if (parts.length < 4) return null;
    if (downloading.value.contains(r)) return null;
    downloading.value = {...downloading.value, r};
    try {
      final url = await SocialApi.attachmentUrl(parts[0] == 'ig', parts[1], parts[2], int.tryParse(parts[3]) ?? 0);
      if (url == null) return null;
      final p = await Server.cacheUrl(url, key: 'zatt:$r', onProgress: (done, total) {
        if (_cancelled.remove(r)) throw StateError('cancelled');
        progress[r] = (done, total);
        progressTick.value++;
      });
      if (p != null) {
        m.localPath = p;
        if (m.size == 0) m.size = progress[r]?.$2 ?? 0;
        if (m.kind == MsgKind.photo && m.width == 0) {
          final (w, h) = await imageSize(p);
          m.width = w;
          m.height = h;
        }
      }
      return p;
    } catch (_) {
      return null;
    } finally {
      _cancelled.remove(r);
      progress.remove(r);
      downloading.value = {...downloading.value}..remove(r);
    }
  }

  static bool _isMedia(SocialAtt a) => a.type == 'image' || a.type == 'video' || (a.type == 'share' && a.preview != null);

  /// "پست" / "ریلز" / "استوری" when this attachment is something shared from Instagram.
  static String? _shareOf(SocialAtt a) {
    final k = a.kind.toLowerCase();
    if (k.contains('reel')) return 'ریلز';
    if (k == 'ig_story' || k == 'story') return 'استوری';
    if (k == 'story_mention') return 'منشن در استوری';
    if (k == 'ig_post' || k == 'post') return 'پست';
    if (k == 'unsupported_type') return 'پست اینستاگرام';
    if (a.type == 'share') return 'پست';
    return null;
  }

  static String _attLabel(String type, String kind) {
    final k = kind.toLowerCase();
    if (k.contains('reel')) return 'ریلز';
    if (k.contains('story')) return 'استوری';
    if (k.contains('post') || type == 'share') return 'پست';
    return switch (type) {
      'image' => 'عکس',
      'video' => 'ویدیو',
      'audio' => 'پیام صوتی',
      'sticker' => '❤️',
      'template' => 'پیام دکمه‌دار',
      'file' => 'فایل',
      _ => 'پیام',
    };
  }

  static MsgKind _kindFor(String type, String kind) {
    final l = _attLabel(type, kind);
    return _kindOfLast(l);
  }

  String? _profileLink(Conversation c) {
    if (!ig) return null;
    final h = store.customer(c.customerId).name;
    return RegExp(r'^[A-Za-z0-9._]{1,30}$').hasMatch(h) ? 'https://instagram.com/$h' : null;
  }

  String _openLink(String conv, Conversation c) => convUrl[conv] ?? (ig ? 'https://www.instagram.com/direct/inbox/' : 'https://web.whatsapp.com/');

  /// Instagram's link to this chat (for "open in Instagram").
  String openInApp(Conversation c) => _openLink(convOf(c), c);

  /// Instagram: 24 h normal, up to 7 days a person may answer; WhatsApp: 24 h only.
  static ReplyWindow windowOf(Conversation c) {
    final last = c.lastFromCustomer;
    if (last == null) return ReplyWindow.closed;
    final h = DateTime.now().difference(last.at).inMinutes / 60;
    if (h < 24) return ReplyWindow.open;
    if (c.channel == Channel.ig && h < 24 * 7) return ReplyWindow.humanOnly;
    return ReplyWindow.closed;
  }

  static bool get waCapped => waUsed >= waCap && waCap > 0;

  @override
  void send(Conversation c, Message m) async {
    final conv = convOf(c);
    final w = windowOf(c);
    if (w == ReplyWindow.closed) {
      m.status = -1;
      m.error = ig
          ? 'از آخرین پیام این مشتری بیشتر از ۷ روز گذشته؛ اینستاگرام اجازه‌ی جواب نمی‌ده تا خودش پیام بده.'
          : 'از آخرین پیام این مشتری بیشتر از ۲۴ ساعت گذشته؛ واتس‌اپ اجازه‌ی پیام رایگان نمی‌ده تا خودش پیام بده.';
      store.liveTick();
      return;
    }
    // the assistant can't use Instagram's 7-day window: that one is for people only
    if (w == ReplyWindow.humanOnly && m.sender == Sender.bot) {
      m.status = -1;
      m.error = 'بعد از ۲۴ ساعت فقط خودت می‌تونی جواب بدی (نه دستیار).';
      // S32 (23-12): said plainly, so you can write it yourself
      if (c.messages.lastOrNull?.id == m.id) store.addSystemNote(c, 'این پیام خودکار نرفت: از آخرین پیام مشتری بیشتر از ۲۴ ساعت گذشته. اگه لازمه خودت بنویس', 'This automatic message wasn’t sent: over 24 hours since their last message. Write it yourself if needed');
      store.liveTick();
      return;
    }
    if (!ig && waCapped) {
      m.status = -1;
      m.error = 'سقف $waCap جواب رایگان واتس‌اپ این ماه پر شده.';
      store.liveTick();
      return;
    }
    try {
      String? url;
      var type = 'image';
      if (m.kind != MsgKind.text && m.localPath != null) {
        // WhatsApp takes documents too; Instagram doesn't. Both want JPG photos.
        final (ready, why) = !ig && m.kind != MsgKind.photo
            ? (m.localPath!, null)
            : await IgMedia.prepare(m.localPath!,
            photo: m.kind == MsgKind.photo,
            video: m.kind == MsgKind.video || m.kind == MsgKind.videoNote,
            audio: m.kind == MsgKind.voice || m.kind == MsgKind.audio,
            dm: true);
        if (ready == null) {
          m.status = -1;
          m.error = why;
          store.liveTick();
          return;
        }
        url = await SocialApi.upload(ready);
        type = switch (m.kind) {
          MsgKind.photo => 'image',
          MsgKind.video || MsgKind.videoNote => 'video',
          MsgKind.voice || MsgKind.audio => 'audio',
          _ => 'file',
        };
      }
      // the message you answered goes along; Instagram may refuse it (the server then sends it as a
      // normal one), so the quote is also kept here
      String? replyTo;
      final r = m.replyToId;
      if (r != null && r.startsWith('z:')) replyTo = r.substring(2).split('#').first;
      final sentId = await SocialApi.send(ig, conv,
          text: url == null ? m.text : m.caption, url: url, type: type, humanAgent: w == ReplyWindow.humanOnly, replyTo: replyTo);
      m.status = 1;
      if (ig && r != null && (sentId ?? '').isNotEmpty) _keepQuote(sentId!, r);
      if (!ig) waUsed++;
    } on ApiError catch (e) {
      m.status = -1;
      m.error = e.message;
      if (e.code == 'wa_cap') waUsed = waCap;
    } catch (e) {
      m.status = -1;
      m.error = e.toString();
    }
    store.liveTick();
  }

  /// Instagram's ❤️ (the like sticker).
  Future<void> sendHeart(Conversation c) async {
    try {
      await SocialApi.send(ig, convOf(c), heart: true);
    } catch (_) {}
  }

  @override
  void markRead(Conversation c) {
    final ghost = ig ? store.settings.ghostIg : store.settings.ghostWa;
    if (ghost) return;
    _srvUnread[convOf(c)] = 0;
    _saveUnread();
    unawaited(SocialApi.read(ig, convOf(c)).then((_) {}, onError: (_) {}));
  }

  static MsgKind _kindOf(String t, [String mime = '', String? url]) {
    // sent as a file stays a file (a photo or PDF sent «as file» isn't turned into a picture)
    if (t == 'file' || t == 'document') return MsgKind.file;
    if (mime.startsWith('image/')) return MsgKind.photo;
    if (mime.startsWith('video/')) return MsgKind.video;
    if (mime.startsWith('audio/')) return MsgKind.voice;
    final u = (url ?? '').toLowerCase().split('?').first;
    final MsgKind? byExt = (u.endsWith('.jpg') || u.endsWith('.jpeg') || u.endsWith('.png') || u.endsWith('.webp') || u.endsWith('.heic'))
        ? MsgKind.photo
        : (u.endsWith('.mp4') || u.endsWith('.mov'))
            ? MsgKind.video
            : (u.endsWith('.m4a') || u.endsWith('.aac') || u.endsWith('.ogg') || u.endsWith('.mp3'))
                ? MsgKind.voice
                : null;
    return switch (t) {
      'image' || 'photo' || 'sticker' || 'animated_image' || 'gif' => MsgKind.photo,
      'video' || 'reel' || 'ig_reel' => MsgKind.video,
      'audio' || 'voice' => MsgKind.voice,
      'share' || 'story_mention' || 'story' => MsgKind.photo,
      _ => byExt ?? MsgKind.file,
    };
  }

  static String _label(MsgKind k) => switch (k) {
        MsgKind.photo => 'عکس',
        MsgKind.video => 'ویدیو',
        MsgKind.voice => 'پیام صوتی',
        _ => 'فایل',
      };
}

/// Pixel size of a picture file (0×0 when it isn't one).
Future<(int, int)> imageSize(String path) async {
  try {
    final buf = await ui.ImmutableBuffer.fromFilePath(path);
    final d = await ui.ImageDescriptor.encoded(buf);
    final r = (d.width, d.height);
    d.dispose();
    buf.dispose();
    return r;
  } catch (_) {
    return (0, 0);
  }
}
