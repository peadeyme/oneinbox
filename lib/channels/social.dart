import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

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

/// Instagram and WhatsApp DMs, through Inzo's server.
///
/// * New messages arrive as events (the server hears them the moment they
///   happen) — asked for every 4 s while the app is open, ~20 s in the background.
/// * The chat list is kept in step with Instagram by asking "what changed since
///   last time" every ~12 s, and in full every few minutes.
/// * Opening a chat loads its real history (photos, shares, story replies,
///   quotes, reactions, seen ticks).
class SocialAdapter extends ChannelAdapter {
  SocialAdapter(this.store, {required bool instagram}) : super(instagram ? Channel.ig : Channel.wa);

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

  /// Last problem (shown in Settings), null when fine.
  String? lastError;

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
    unawaited(_syncList(full: true));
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
  String convOf(Conversation c) => c.id.substring(channel.id.length + 1);

  /// Pull-to-refresh: list + new messages, now.
  Future<void> refreshNow() async {
    _since = null;
    await _syncList(full: true);
    await _tick(force: true);
  }

  void refresh() => unawaited(refreshNow());

  Future<void> _tick({bool force = false}) async {
    if (_busy || !Server.hasSession) return;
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
    // a chat whose history is on the phone: fetch the real messages (with media, quotes, ticks)
    if (_loaded.contains(c.id)) {
      final before = c.messages.where((m) => m.sender == Sender.customer).length;
      unawaited(loadHistory(c).then((_) {
        final after = c.messages.where((m) => m.sender == Sender.customer).length;
        if (d['out'] != true && after > before) {
          final m = c.lastFromCustomer;
          if (m != null) {
            // counts + notification + assistant, without adding it twice
            c.messages.remove(m);
            store.receive(c, m, automate: !ig || d['story'] == null);
          }
        }
      }));
      return;
    }
    final out = d['out'] == true;
    final text = '${d['text'] ?? ''}';
    final att = d['att'] is List ? (d['att'] as List).whereType<Map>().toList() : const <Map>[];
    final kind = att.isEmpty ? MsgKind.text : _kindOf('${att.first['type']}', '${att.first['mime'] ?? ''}', att.first['url']?.toString());
    final id = 'ev${e.id}';
    if (c.messages.any((m) => m.id == id)) return;
    _dropPlaceholder(c);
    if (out) {
      final dup = c.messages.reversed.take(8).any((m) => m.mine && m.text.trim() == text.trim() && e.at.difference(m.at).inMinutes.abs() < 5);
      if (dup) return;
      c.messages.add(Message(id: id, sender: Sender.me, kind: kind, text: text.isEmpty ? _label(kind) : text, at: e.at, status: 1, canEdit: false));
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
      canEdit: false,
    )..storyReply = story == 'reply';
    final url = att.isEmpty ? null : att.first['url']?.toString();
    if (url != null && url.startsWith('http')) unawaited(_attachFile(m, url));
    store.receive(c, m, automate: !ig || story == null);
  }

  Future<void> _attachFile(Message m, String url) async {
    final p = await Server.cacheUrl(url);
    if (p == null) return;
    m.localPath = p;
    final (w, h) = await imageSize(p);
    m.width = w;
    m.height = h;
    store.liveTick();
  }

  /// Display name: Instagram handles (like Instagram's own list), WhatsApp names.
  String _title(String name, String username) {
    if (ig) return username.isNotEmpty ? username : (name.isNotEmpty ? name : 'Instagram');
    return name.isNotEmpty ? name : (username.isNotEmpty ? username : 'WhatsApp');
  }

  Conversation _conversation(String conv, String name, String username, String? picture) {
    final id = _cid(conv);
    final title = _title(name, username);
    final cust = store.ensureCustomer(id, title, nameEn: title);
    // events sometimes carry only a display name: never swap a handle for it
    final better = ig ? username.isNotEmpty : (name.isNotEmpty || username.isNotEmpty);
    if (better && cust.name != title) {
      cust.name = title;
      cust.nameEn = title;
    }
    final have = cust.photoPath;
    if (picture != null && picture.startsWith('http') && (have == null || !File(have).existsSync())) {
      Server.cacheUrl(picture, ext: '.jpg').then((p) {
        if (p != null) {
          cust.photoPath = p;
          store.liveTick();
        }
      });
    }
    return store.ensureConversation(id, cust.id, channel);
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
    if (k.contains('sticker') || k.contains('like')) return '❤️';
    return 'پیوست';
  }

  static MsgKind _kindOfLast(String shown) => switch (shown) {
        'عکس' || 'پست' || 'استوری' => MsgKind.photo,
        'ویدیو' || 'ریلز' => MsgKind.video,
        'پیام صوتی' => MsgKind.voice,
        'پیوست' => MsgKind.file,
        _ => MsgKind.text,
      };

  void _dropPlaceholder(Conversation c) => c.messages.removeWhere((m) => m.id.startsWith('last:'));

  /// The chat list: everything (full) or only what changed since last time.
  Future<void> _syncList({required bool full}) async {
    if (full) _lastFull = DateTime.now();
    final first = !store.conversations.any((c) => c.channel == channel);
    if (first) {
      syncing = true;
      store.liveTick();
    }
    try {
      final list = <SocialConv>[];
      if (full || _since == null) {
        String? cursor;
        for (var page = 0; page < 3; page++) {
          final (l, next) = await SocialApi.conversations(ig, cursor: cursor);
          list.addAll(l);
          if (next == null || l.isEmpty) break;
          cursor = next;
        }
      } else {
        final (l, _) = await SocialApi.conversations(ig, since: _since);
        list.addAll(l);
      }
      _since = SocialApi.lastServerTime;
      for (final s in list) {
        if (s.id.isEmpty) continue;
        final existed = store.conversation(_cid(s.id)) != null;
        final c = _conversation(s.id, s.name, s.username, s.picture);
        if (s.archived && !c.archived) c.archived = true;
        final at = s.at;
        if (at == null) continue;
        final newer = c.messages.isEmpty || at.difference(c.lastAt).inSeconds > 1;
        if (!newer) continue;
        if (_loaded.contains(c.id)) {
          // its history is on the phone: bring in the real new messages
          unawaited(loadHistory(c));
          continue;
        }
        final shown = _lastText(s.last);
        final kind = _kindOfLast(shown);
        _dropPlaceholder(c);
        c.messages.add(Message(
          id: 'last:${s.id}',
          sender: Sender.customer,
          kind: kind,
          text: shown.isEmpty ? '…' : shown,
          at: at,
          canEdit: false,
          fileName: kind == MsgKind.file ? shown : null,
        ));
        // the first time, the old history counts as read (as on Instagram itself)
        if (first || !existed) {
          c.unread = 0;
          c.status = ConvStatus.done;
        } else if (s.unread > 0) {
          c.unread = s.unread.clamp(0, 99);
          c.status = ConvStatus.waiting;
        }
      }
      lastError = null;
    } catch (e) {
      lastError = e is ApiError ? e.message : e.toString();
    }
    if (syncing) syncing = false;
    store.liveTick();
  }

  @override
  Future<void> loadHistory(Conversation c) async {
    try {
      final (list, _) = await SocialApi.messages(ig, convOf(c));
      if (list.isEmpty) return;
      final pending = c.messages.where((m) => m.mine && m.status <= 0 && !m.id.startsWith('z:')).toList();
      final old = {for (final m in c.messages) m.id: m};
      final fresh = <Message>[];
      final files = <Future<void>>[];
      for (final s in list) {
        final base = 'z:${s.id}';
        final sender = s.out ? Sender.me : Sender.customer;
        final status = s.failed ? -1 : (s.read ? 2 : 1);
        final quoted = s.quoted == null ? null : 'z:${s.quoted}';
        // one message per attachment (several photos → one album), then the text
        final atts = s.att.where((a) => a.url != null || a.preview != null || a.link != null).toList();
        final album = atts.length > 1 ? base : null;
        for (var i = 0; i < atts.length; i++) {
          final a = atts[i];
          final id = i == 0 && s.text.isEmpty ? base : '$base#$i';
          final keep = old[id];
          if (keep != null) {
            keep.status = status;
            keep.reaction = s.reaction;
            fresh.add(keep);
            continue;
          }
          final share = a.type == 'share' || a.type == 'template' || a.kind.contains('share') || a.kind.contains('reel') || a.kind == 'story_mention';
          final link = a.link ?? (share ? a.url : null);
          final fileUrl = share ? (a.preview ?? (a.url != null && !a.url!.contains('instagram.com/') ? a.url : null)) : (a.url ?? a.preview);
          var kind = share ? MsgKind.photo : _kindOf(a.type, a.mime, a.url);
          if (share && fileUrl == null) kind = MsgKind.text;
          final label = share
              ? [
                  if ((a.title ?? '').isNotEmpty) a.title!,
                  a.kind.contains('reel') ? 'ریلز' : (a.kind == 'story_mention' ? 'منشن در استوری' : 'پست'),
                  if (link != null && link.contains('instagram.com')) link,
                ].join('\n')
              : _label(kind);
          final m = Message(
            id: id,
            sender: sender,
            kind: kind,
            text: label,
            at: s.at,
            status: status,
            canEdit: false,
            replyToId: i == 0 ? quoted : null,
            reaction: s.text.isEmpty && i == atts.length - 1 ? s.reaction : null,
            fileName: kind == MsgKind.file ? (a.name ?? 'فایل') : null,
          )
            ..albumId = album
            ..storyReply = s.storyReply && i == 0;
          if (fileUrl != null && kind != MsgKind.text) {
            files.add(Server.cacheUrl(fileUrl).then((p) async {
              if (p == null) return;
              m.localPath = p;
              final (w, h) = await imageSize(p);
              m.width = w;
              m.height = h;
            }));
          }
          fresh.add(m);
        }
        if (s.text.isNotEmpty || atts.isEmpty) {
          final keep = old[base];
          if (keep != null) {
            keep.status = status;
            keep.reaction = s.reaction;
            fresh.add(keep);
          } else {
            final m = Message(
              id: base,
              sender: sender,
              kind: MsgKind.text,
              text: s.deleted
                  ? 'این پیام حذف شد'
                  : s.hidden
                      ? 'این پیام فقط تو خود اینستاگرام دیده می‌شه'
                      : s.storyMention
                          ? 'تو استوریش ازت اسم برد'
                          : (s.text.isEmpty ? (s.att.isNotEmpty ? 'پیوست' : '…') : s.text),
              at: s.at,
              status: status,
              canEdit: false,
              replyToId: atts.isEmpty ? quoted : null,
              reaction: s.reaction,
            )..storyReply = s.storyReply && atts.isEmpty;
            // the story they answered: a small picture on the bubble
            final story = s.storyUrl;
            if (s.storyReply && story != null) {
              files.add(Server.cacheUrl(story).then((p) {
                if (p != null) m.thumbPath = p;
              }));
            }
            fresh.add(m);
          }
        }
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
      _loaded.add(c.id);
      store.liveTick();
      if (files.isNotEmpty) {
        await Future.wait(files);
        store.liveTick();
      }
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
      // WhatsApp quotes the message you answered; Instagram's API doesn't allow it
      String? replyTo;
      final r = m.replyToId;
      if (!ig && r != null && r.startsWith('z:')) replyTo = r.substring(2).split('#').first;
      await SocialApi.send(ig, conv,
          text: url == null ? m.text : m.caption, url: url, type: type, humanAgent: w == ReplyWindow.humanOnly, replyTo: replyTo);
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
    unawaited(SocialApi.read(ig, convOf(c)).then((_) {}, onError: (_) {}));
  }

  static MsgKind _kindOf(String t, [String mime = '', String? url]) {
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
