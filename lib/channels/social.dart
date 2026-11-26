import 'dart:async';

import '../app_state.dart';
import '../data.dart';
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

/// Instagram and WhatsApp DMs, through Inzo's server. New messages arrive as
/// events (the server is told the moment they happen); the app asks for them
/// every few seconds while open and every 20 s in the background (Android keeps
/// running thanks to the "stay connected" service).
class SocialAdapter extends ChannelAdapter {
  SocialAdapter(this.store, {required bool instagram}) : super(instagram ? Channel.ig : Channel.wa);

  final AppState store;
  bool get ig => channel == Channel.ig;

  Timer? _poll;
  bool _busy = false;
  bool _live = false;
  DateTime _lastFull = DateTime(2000);

  /// Last problem (shown in Settings), null when fine.
  String? lastError;

  /// WhatsApp free replies this month (from the server).
  static int waUsed = 0;
  static int waCap = 1000;

  @override
  bool get isLive => _live;

  @override
  void start() {
    _live = true;
    _alive[channel] = this;
    _syncList();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 6), (_) {
      // in the background: every ~20 s is plenty
      if (!store.appActive && DateTime.now().second % 20 > 5) return;
      _tick();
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
  String convOf(Conversation c) => c.id.substring(channel.id.length + 1);

  /// Live adapters by channel: one of them asks for events and hands each to its owner.
  static final _alive = <Channel, SocialAdapter>{};

  /// Everything since the last time.
  Future<void> _tick() async {
    if (_busy || !Server.hasSession) return;
    _busy = true;
    try {
      // the list itself now and then (names, photos, chats answered on the phone's own app)
      if (DateTime.now().difference(_lastFull).inMinutes >= 10) await _syncList();
      // Instagram's adapter fetches for both; WhatsApp's only when Instagram isn't running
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
      if (lastError != null) {
        lastError = null;
        store.liveTick();
      }
    } catch (e) {
      lastError = e is ApiError ? e.message : e.toString();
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
      lastError = ig ? 'اینستاگرام قطع شد؛ از تنظیمات دوباره وصلش کن' : 'واتس‌اپ قطع شد؛ از تنظیمات دوباره وصلش کن';
      store.liveTick();
      return;
    }
    if (e.kind != 'message' && e.kind != 'story') return;
    final conv = '${d['conv'] ?? ''}';
    if (conv.isEmpty) return;
    final c = _conversation(conv, '${d['name'] ?? ''}', '${d['username'] ?? ''}', d['picture']?.toString());
    final out = d['out'] == true;
    final text = '${d['text'] ?? ''}';
    final att = d['att'] is List ? (d['att'] as List).whereType<Map>().toList() : const <Map>[];
    final kind = att.isEmpty ? MsgKind.text : _kindOf('${att.first['type']}');
    final id = 'ev${e.id}';
    if (c.messages.any((m) => m.id == id)) return;
    if (out) {
      // our own send coming back: already in the chat
      final dup = c.messages.reversed.take(8).any((m) => m.mine && m.text.trim() == text.trim() && e.at.difference(m.at).inMinutes.abs() < 5);
      if (dup) return;
      c.messages.add(Message(id: id, sender: Sender.me, kind: kind, text: text.isEmpty ? _label(kind) : text, at: e.at, status: 1));
      store.liveTick();
      return;
    }
    final story = d['story']?.toString();
    final m = Message(
      id: id,
      sender: Sender.customer,
      kind: kind,
      text: story == 'mention' ? 'تو استوریش ازت اسم برد' : (text.isEmpty ? _label(kind) : text),
      at: e.at,
    )..storyReply = story == 'reply';
    // media: the full message (with its file link) comes with the history
    if (kind != MsgKind.text) unawaited(_fetchMedia(c, m));
    store.receive(c, m, automate: !ig || story == null);
  }

  /// Instagram/WhatsApp file links come with the conversation's messages; fetch and keep the file.
  Future<void> _fetchMedia(Conversation c, Message m) async {
    try {
      final (list, _) = await SocialApi.messages(ig, convOf(c));
      SocialMsg? best;
      for (final x in list.reversed) {
        if (!x.out && x.att.isNotEmpty && x.at.difference(m.at).inMinutes.abs() < 10) {
          best = x;
          break;
        }
      }
      final url = best?.att.first.url;
      if (url == null) return;
      final p = await Server.cacheUrl(url);
      if (p != null) {
        m.localPath = p;
        store.liveTick();
      }
    } catch (_) {}
  }

  Conversation _conversation(String conv, String name, String username, String? picture) {
    final id = _cid(conv);
    final title = name.isNotEmpty ? name : (username.isNotEmpty ? username : channel.nameFa);
    final cust = store.ensureCustomer(id, title, nameEn: title);
    if ((name.isNotEmpty || username.isNotEmpty) && cust.name != title) {
      cust.name = title;
      cust.nameEn = title;
    }
    if (picture != null && picture.startsWith('http') && cust.photoPath == null) {
      Server.cacheUrl(picture, ext: '.jpg').then((p) {
        if (p != null) {
          cust.photoPath = p;
          store.liveTick();
        }
      });
    }
    return store.ensureConversation(id, cust.id, channel);
  }

  /// The chat list (first 50) with names, photos and the last message.
  Future<void> _syncList() async {
    _lastFull = DateTime.now();
    try {
      final (list, _) = await SocialApi.conversations(ig);
      for (final s in list) {
        if (s.id.isEmpty) continue;
        final c = _conversation(s.id, s.name, s.username, s.picture);
        if (c.messages.isEmpty && s.last.isNotEmpty) {
          c.messages.add(Message(id: 'last:${s.id}', sender: Sender.customer, kind: MsgKind.text, text: s.last, at: s.at ?? DateTime.now()));
          c.unread = s.unread;
          c.status = s.unread > 0 ? ConvStatus.waiting : ConvStatus.done;
        }
      }
      lastError = null;
      store.liveTick();
    } catch (e) {
      lastError = e.toString();
    }
  }

  void refresh() {
    _lastFull = DateTime(2000);
    _tick();
  }

  @override
  Future<void> loadHistory(Conversation c) async {
    try {
      final (list, _) = await SocialApi.messages(ig, convOf(c));
      if (list.isEmpty) return;
      final pending = c.messages.where((m) => m.mine && m.status <= 0).toList();
      final old = {for (final m in c.messages) m.id: m};
      final fresh = <Message>[];
      for (final s in list) {
        final kind = s.att.isEmpty ? MsgKind.text : _kindOf(s.att.first.type);
        final id = 'z:${s.id}';
        final keep = old[id];
        if (keep != null) {
          fresh.add(keep);
          continue;
        }
        final m = Message(
          id: id,
          sender: s.out ? Sender.me : Sender.customer,
          kind: kind,
          text: s.deleted
              ? 'پیام پاک شد'
              : s.storyMention
                  ? 'تو استوریش ازت اسم برد'
                  : (s.text.isEmpty ? _label(kind) : s.text),
          at: s.at,
          status: 1,
          canEdit: false,
        )..storyReply = s.storyReply;
        final url = s.att.isEmpty ? null : s.att.first.url;
        if (url != null) {
          Server.cacheUrl(url).then((p) {
            if (p != null) {
              m.localPath = p;
              store.liveTick();
            }
          });
        }
        fresh.add(m);
      }
      // keep receipts / orders you attached to older messages
      for (final m in c.messages) {
        if ((m.paid || m.orderId != null) && !fresh.any((x) => x.id == m.id)) fresh.add(m);
      }
      fresh.addAll(pending);
      fresh.sort((a, b) => a.at.compareTo(b.at));
      c.messages
        ..clear()
        ..addAll(fresh);
      store.liveTick();
    } catch (_) {}
  }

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
      m.error = ig ? 'از آخرین پیام این مشتری بیشتر از ۷ روز گذشته؛ اینستاگرام اجازه‌ی جواب نمی‌ده تا خودش پیام بده.' : 'از آخرین پیام این مشتری بیشتر از ۲۴ ساعت گذشته؛ واتس‌اپ اجازه‌ی پیام رایگان نمی‌ده تا خودش پیام بده.';
      store.liveTick();
      return;
    }
    // the assistant can't use Instagram's 7-day window: that one is for people only
    if (w == ReplyWindow.humanOnly && m.sender == Sender.bot) {
      m.status = -1;
      m.error = 'بعد از ۲۴ ساعت فقط خودت می‌تونی جواب بدی (نه دستیار).';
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
        url = await SocialApi.upload(m.localPath!);
        type = switch (m.kind) {
          MsgKind.photo => 'image',
          MsgKind.video || MsgKind.videoNote => 'video',
          MsgKind.voice || MsgKind.audio => 'audio',
          _ => 'file',
        };
      }
      await SocialApi.send(ig, conv, text: url == null ? m.text : m.caption, url: url, type: type, humanAgent: w == ReplyWindow.humanOnly);
      m.status = 1;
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

  @override
  void markRead(Conversation c) {
    final ghost = ig ? store.settings.ghostIg : store.settings.ghostWa;
    if (ghost) return;
    unawaited(SocialApi.read(ig, convOf(c)).then((_) {}, onError: (_) {}));
  }

  static MsgKind _kindOf(String t) => switch (t) {
        'image' || 'photo' || 'sticker' => MsgKind.photo,
        'video' || 'reel' => MsgKind.video,
        'audio' || 'voice' => MsgKind.voice,
        'share' || 'story_mention' || 'story' => MsgKind.photo,
        _ => MsgKind.file,
      };

  static String _label(MsgKind k) => switch (k) {
        MsgKind.photo => 'عکس',
        MsgKind.video => 'ویدیو',
        MsgKind.voice => 'پیام صوتی',
        _ => 'فایل',
      };
}
