import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'distribution.dart' show Links;
import 'server.dart';

/// One bubble in the INZO chat: from the Inzo team (the panel's messages and
/// support's answers) or from you (your replies, which go to support).
class InzoItem {
  InzoItem({required this.id, required this.mine, required this.text, required this.at, this.title, this.image, this.link, this.button, this.sending = false});

  final String id;
  final bool mine;
  final String text;
  final String? title;
  final String? image; // a stored name → [Inzo.media]
  final String? link;
  final String? button;
  final DateTime at;
  bool sending;

  factory InzoItem.fromJson(Map<String, dynamic> j) => InzoItem(
        id: '${j['id']}',
        mine: j['from'] == 'me',
        text: '${j['text'] ?? ''}',
        title: (j['title'] as String?)?.trim().isEmpty ?? true ? null : j['title'] as String,
        image: j['image'] as String?,
        link: j['link'] as String?,
        button: j['button'] as String?,
        at: DateTime.tryParse('${j['at']}')?.toLocal() ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': mine ? 'me' : 'inzo',
        'text': text,
        if (title != null) 'title': title,
        if (image != null) 'image': image,
        if (link != null) 'link': link,
        if (button != null) 'button': button,
        'at': at.toIso8601String(),
      };
}

/// A story from the Inzo team (what's new), shown on INZO's avatar.
class InzoStory {
  InzoStory({required this.id, required this.media, required this.video, this.caption, this.link, this.button, required this.at, this.seen = false});

  final int id;
  final String media;
  final bool video;
  final String? caption;
  final String? link;
  final String? button;
  final DateTime at;
  bool seen;

  factory InzoStory.fromJson(Map<String, dynamic> j) => InzoStory(
        id: (j['id'] as num).toInt(),
        media: '${j['media']}',
        video: j['video'] == true,
        caption: j['caption'] as String?,
        link: j['link'] as String?,
        button: j['button'] as String?,
        at: DateTime.tryParse('${j['at']}')?.toLocal() ?? DateTime.now(),
        seen: j['seen'] == true,
      );

  Map<String, dynamic> toJson() => {'id': id, 'media': media, 'video': video, 'caption': caption, 'link': link, 'button': button, 'at': at.toIso8601String(), 'seen': seen};
}

/// The «INZO» chat: one conversation in the All tab only (not counted with
/// customers' chats), with the team's messages and stories.
class Inzo extends ChangeNotifier {
  Inzo._();
  static final Inzo I = Inzo._();

  final items = <InzoItem>[];
  final stories = <InzoStory>[];
  DateTime _readAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool muted = false;
  bool _loaded = false;
  bool _loading = false;
  DateTime? _lastFetch;

  static String media(String name) => '${Links.api}/inzo/media/$name';

  bool get visible => items.isNotEmpty || stories.isNotEmpty;
  DateTime get lastAt => items.isEmpty ? (stories.isEmpty ? DateTime.fromMillisecondsSinceEpoch(0) : stories.last.at) : items.last.at;
  InzoItem? get last => items.isEmpty ? null : items.last;
  int get unread => items.where((x) => !x.mine && x.at.isAfter(_readAt)).length;
  bool get newStories => stories.any((s) => !s.seen);

  /// The copy kept on the phone (shown at once, and offline), then the server's.
  Future<void> start() async {
    if (!_loaded) {
      _loaded = true;
      try {
        final p = await SharedPreferences.getInstance();
        _readAt = DateTime.fromMillisecondsSinceEpoch(p.getInt('inzo_read') ?? 0);
        muted = p.getBool('inzo_muted') ?? false;
        final j = jsonDecode(p.getString('inzo_cache') ?? '{}') as Map<String, dynamic>;
        _apply(j);
      } catch (_) {}
    }
    await refresh();
  }

  void _apply(Map<String, dynamic> j) {
    final list = [for (final x in (j['items'] as List? ?? const [])) if (x is Map) InzoItem.fromJson(Map<String, dynamic>.from(x))];
    final st = [for (final x in (j['stories'] as List? ?? const [])) if (x is Map) InzoStory.fromJson(Map<String, dynamic>.from(x))];
    // replies still on their way stay
    final sending = items.where((x) => x.sending).toList();
    items
      ..clear()
      ..addAll(list)
      ..addAll(sending);
    // a story you watched here stays watched even before the server hears it
    final seen = {for (final s in stories) if (s.seen) s.id};
    stories
      ..clear()
      ..addAll(st.map((s) => s..seen = s.seen || seen.contains(s.id)));
    notifyListeners();
  }

  /// At most once a minute unless [force].
  Future<void> refresh({bool force = false}) async {
    if (!Server.hasSession || _loading) return;
    if (!force && _lastFetch != null && DateTime.now().difference(_lastFetch!).inSeconds < 60) return;
    _loading = true;
    try {
      final j = await Server.call('GET', '/inzo');
      _lastFetch = DateTime.now();
      _apply(j);
      final p = await SharedPreferences.getInstance();
      await p.setString('inzo_cache', jsonEncode({'items': items.where((x) => !x.sending).map((x) => x.toJson()).toList(), 'stories': stories.map((s) => s.toJson()).toList()}));
    } catch (_) {
    } finally {
      _loading = false;
    }
  }

  /// Opened: everything is read (and the panel counts who saw its messages).
  Future<void> markRead() async {
    final fresh = items.where((x) => !x.mine && x.at.isAfter(_readAt)).map((x) => x.id).where((id) => id.startsWith('m')).toList();
    _readAt = DateTime.now();
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('inzo_read', _readAt.millisecondsSinceEpoch);
    } catch (_) {}
    if (fresh.isNotEmpty) unawaited(Server.call('POST', '/inzo/seen', body: {'ids': fresh}).then((_) {}, onError: (_) {}));
  }

  Future<void> setMuted(bool v) async {
    muted = v;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('inzo_muted', v);
    } catch (_) {}
  }

  /// Your reply (it goes to Inzo's support). → an error to show, or null.
  Future<String?> reply(String text) async {
    final t = text.trim();
    if (t.isEmpty) return null;
    final x = InzoItem(id: 'local-${DateTime.now().microsecondsSinceEpoch}', mine: true, text: t, at: DateTime.now(), sending: true);
    items.add(x);
    notifyListeners();
    try {
      await Server.call('POST', '/inzo/reply', body: {'text': t});
      x.sending = false;
      notifyListeners();
      unawaited(Future<void>.delayed(const Duration(seconds: 2), () => refresh(force: true)));
      return null;
    } on ApiError catch (e) {
      items.remove(x);
      notifyListeners();
      return e.message;
    }
  }

  void storySeen(InzoStory s) {
    if (s.seen) return;
    s.seen = true;
    notifyListeners();
    unawaited(Server.call('POST', '/stories/${s.id}/seen').then((_) {}, onError: (_) {}));
  }

  void storyClicked(InzoStory s) => unawaited(Server.call('POST', '/stories/${s.id}/click').then((_) {}, onError: (_) {}));
}
