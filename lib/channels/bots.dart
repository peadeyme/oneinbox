import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../data.dart';
import 'channel_adapter.dart';

/// Bot-based messengers (Bale, Rubika). Every customer who talks to the shop's
/// bot becomes a separate conversation, like a PV. Messages are fetched by asking
/// the bot API every few seconds while Inzo runs (on Android it keeps running in
/// the background); the bot platform keeps undelivered messages meanwhile.
abstract class BotAdapter extends ChannelAdapter {
  BotAdapter(super.channel, this.store);

  final AppState store;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  Timer? _poll;
  bool _busy = false;
  bool _live = false;

  /// Bot name after a successful check, and the last problem (shown in Settings).
  String? botName;
  String? lastError;

  String get token => store.settings.botTokens[channel.id] ?? '';

  @override
  bool get isLive => _live;

  @override
  void start() {
    if (token.isEmpty) return;
    _check();
  }

  @override
  void stop() {
    _poll?.cancel();
    _poll = null;
    _live = false;
  }

  Future<void> _check() async {
    try {
      botName = await me();
      _live = botName != null;
      lastError = _live ? null : 'TOKEN';
    } catch (e) {
      _live = false;
      lastError = _short(e);
    }
    store.liveTick();
    // No network / server down (not a wrong token): try again shortly.
    if (!_live && lastError != 'TOKEN' && token.isNotEmpty) {
      _poll?.cancel();
      _poll = Timer(const Duration(seconds: 12), _check);
      return;
    }
    if (_live) {
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
      _tick();
    }
  }

  /// Checks a token before saving it. Returns the bot's name, or throws.
  Future<String> verify(String t) async {
    final old = store.settings.botTokens[channel.id];
    store.settings.botTokens[channel.id] = t;
    try {
      final n = await me();
      if (n == null) throw 'TOKEN';
      return n;
    } finally {
      if (old == null) {
        store.settings.botTokens.remove(channel.id);
      } else {
        store.settings.botTokens[channel.id] = old;
      }
    }
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      await pollOnce();
      if (lastError != null) {
        lastError = null;
        store.liveTick();
      }
    } catch (e) {
      final first = lastError == null;
      lastError = _short(e);
      if (first) store.liveTick();
    } finally {
      _busy = false;
    }
  }

  static String _short(Object e) {
    final s = e.toString();
    return s.length > 160 ? s.substring(0, 160) : s;
  }

  // ── what each platform implements ──
  Future<String?> me();
  Future<void> pollOnce();
  Future<bool> sendText(String chatId, String text);
  Future<bool> sendMedia(String chatId, Message m);
  Future<String?> download(String fileRef, String name);

  // ── shared helpers ──
  Conversation conversationFor(String chatId, String name) {
    final id = '${channel.id}:$chatId';
    final cust = store.ensureCustomer(id, name.isEmpty ? channel.nameFa : name, nameEn: name.isEmpty ? channel.nameEn : name);
    if (name.isNotEmpty && cust.name != name) {
      cust.name = name;
      cust.nameEn = name;
    }
    return store.ensureConversation(id, cust.id, channel);
  }

  String chatIdOf(Conversation c) => c.id.substring(channel.id.length + 1);

  /// A message from a customer arrives.
  void incoming(Conversation c, Message m) {
    if (c.messages.any((x) => x.id == m.id)) return;
    store.receive(c, m, automate: false);
    if (m.kind != MsgKind.text && m.localPath == null && m.fileName != null) {
      final ref = m.fileName!.split('|').first;
      download(ref, m.fileName!.split('|').last).then((p) {
        if (p != null) {
          m.localPath = p;
          m.fileName = m.fileName!.split('|').last;
          store.liveTick();
        }
      });
    }
  }

  @override
  void send(Conversation c, Message m) async {
    final chatId = chatIdOf(c);
    try {
      final ok = m.kind == MsgKind.text || m.localPath == null ? await sendText(chatId, m.text) : await sendMedia(chatId, m);
      m.status = ok ? 1 : -1;
      if (!ok) m.error ??= 'SEND_FAILED';
    } catch (e) {
      m.status = -1;
      m.error = _short(e);
    }
    store.liveTick();
  }

  // ── HTTP ──
  Future<Map<String, dynamic>> postJson(String url, Map<String, dynamic> body) async {
    final req = await _http.postUrl(Uri.parse(url));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close().timeout(const Duration(seconds: 30));
    final text = await res.transform(utf8.decoder).join();
    final j = jsonDecode(text);
    if (j is! Map<String, dynamic>) throw 'BAD_RESPONSE ${res.statusCode}';
    return j;
  }

  /// multipart/form-data upload (one file + text fields).
  Future<Map<String, dynamic>> postFile(String url, String field, String path, Map<String, String> fields) async {
    final boundary = '----inzo${DateTime.now().microsecondsSinceEpoch}';
    final req = await _http.postUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.contentTypeHeader, 'multipart/form-data; boundary=$boundary');
    final name = path.split('/').last;
    final parts = <List<int>>[];
    fields.forEach((k, v) {
      parts.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="$k"\r\n\r\n$v\r\n'));
    });
    parts.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="$field"; filename="$name"\r\nContent-Type: application/octet-stream\r\n\r\n'));
    parts.add(await File(path).readAsBytes());
    parts.add(utf8.encode('\r\n--$boundary--\r\n'));
    for (final p in parts) {
      req.add(p);
    }
    final res = await req.close().timeout(const Duration(minutes: 3));
    final text = await res.transform(utf8.decoder).join();
    final j = jsonDecode(text);
    if (j is! Map<String, dynamic>) throw 'BAD_RESPONSE ${res.statusCode}';
    return j;
  }

  Future<String?> saveUrl(String url, String name) async {
    final req = await _http.getUrl(Uri.parse(url));
    final res = await req.close().timeout(const Duration(minutes: 3));
    if (res.statusCode != 200) return null;
    final dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/${channel.id}_${DateTime.now().microsecondsSinceEpoch}_$name');
    final sink = f.openWrite();
    await res.pipe(sink);
    return f.path;
  }

  static MsgKind kindFromName(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.jpg') || n.endsWith('.jpeg') || n.endsWith('.png') || n.endsWith('.webp')) return MsgKind.photo;
    if (n.endsWith('.mp4') || n.endsWith('.mov')) return MsgKind.video;
    if (n.endsWith('.ogg') || n.endsWith('.oga') || n.endsWith('.opus')) return MsgKind.voice;
    if (n.endsWith('.mp3') || n.endsWith('.m4a') || n.endsWith('.aac') || n.endsWith('.wav')) return MsgKind.audio;
    return MsgKind.file;
  }

  static String labelOf(MsgKind k) => switch (k) {
        MsgKind.photo => 'عکس',
        MsgKind.video => 'ویدیو',
        MsgKind.voice => 'پیام صوتی',
        MsgKind.audio => 'موزیک',
        _ => 'فایل',
      };
}

/// Bale bots (API modelled on Telegram's Bot API): https://tapi.bale.ai/bot<token>/METHOD
class BaleAdapter extends BotAdapter {
  BaleAdapter(AppState store) : super(Channel.bl, store);

  int _offset = 0;
  String get _base => 'https://tapi.bale.ai/bot$token';

  Map<String, dynamic> _ok(Map<String, dynamic> j) {
    if (j['ok'] != true) throw (j['description'] ?? 'ERROR').toString();
    return j;
  }

  @override
  Future<String?> me() async {
    final j = _ok(await postJson('$_base/getMe', {}));
    final r = j['result'] as Map? ?? {};
    return (r['first_name'] ?? r['username'] ?? 'Bale bot').toString();
  }

  @override
  Future<void> pollOnce() async {
    final j = _ok(await postJson('$_base/getUpdates', {'offset': _offset, 'limit': 50, 'timeout': 0}));
    for (final u in (j['result'] as List? ?? [])) {
      final up = u as Map;
      _offset = ((up['update_id'] as num?) ?? 0).toInt() + 1;
      final msg = up['message'] as Map?;
      if (msg == null) continue;
      final chat = msg['chat'] as Map? ?? {};
      if (chat['type'] != null && chat['type'] != 'private') continue;
      final from = msg['from'] as Map? ?? {};
      final name = '${from['first_name'] ?? ''} ${from['last_name'] ?? ''}'.trim();
      final conv = conversationFor('${chat['id']}', name.isEmpty ? (from['username'] ?? '').toString() : name);
      var kind = MsgKind.text;
      String? ref;
      String fname = 'file';
      var duration = 0;
      if (msg['photo'] is List && (msg['photo'] as List).isNotEmpty) {
        kind = MsgKind.photo;
        ref = ((msg['photo'] as List).last as Map)['file_id']?.toString();
        fname = 'photo.jpg';
      } else if (msg['voice'] is Map) {
        kind = MsgKind.voice;
        ref = (msg['voice'] as Map)['file_id']?.toString();
        duration = (((msg['voice'] as Map)['duration'] as num?) ?? 0).toInt();
        fname = 'voice.ogg';
      } else if (msg['video'] is Map) {
        kind = MsgKind.video;
        ref = (msg['video'] as Map)['file_id']?.toString();
        fname = 'video.mp4';
      } else if (msg['audio'] is Map) {
        kind = MsgKind.audio;
        ref = (msg['audio'] as Map)['file_id']?.toString();
        fname = ((msg['audio'] as Map)['file_name'] ?? 'music.mp3').toString();
      } else if (msg['document'] is Map) {
        kind = MsgKind.file;
        ref = (msg['document'] as Map)['file_id']?.toString();
        fname = ((msg['document'] as Map)['file_name'] ?? 'file').toString();
      } else if (msg['sticker'] is Map) {
        kind = MsgKind.text;
      }
      final text = (msg['text'] ?? msg['caption'] ?? (kind == MsgKind.text ? '🙂' : BotAdapter.labelOf(kind))).toString();
      incoming(
        conv,
        Message(
          id: 'bl:${chat['id']}:${msg['message_id']}',
          sender: Sender.customer,
          kind: kind,
          text: text,
          at: DateTime.fromMillisecondsSinceEpoch((((msg['date'] as num?) ?? 0).toInt()) * 1000),
          duration: duration,
          fileName: ref == null ? null : '$ref|$fname',
        )..title = kind == MsgKind.audio ? fname : null,
      );
    }
  }

  @override
  Future<bool> sendText(String chatId, String text) async {
    _ok(await postJson('$_base/sendMessage', {'chat_id': chatId, 'text': text}));
    return true;
  }

  @override
  Future<bool> sendMedia(String chatId, Message m) async {
    final (method, field) = switch (m.kind) {
      MsgKind.photo => ('sendPhoto', 'photo'),
      MsgKind.video || MsgKind.videoNote => ('sendVideo', 'video'),
      MsgKind.voice => ('sendVoice', 'voice'),
      MsgKind.audio => ('sendAudio', 'audio'),
      _ => ('sendDocument', 'document'),
    };
    final caption = m.caption;
    _ok(await postFile('$_base/$method', field, m.localPath!, {'chat_id': chatId, if (caption.isNotEmpty) 'caption': caption}));
    return true;
  }

  @override
  Future<String?> download(String fileRef, String name) async {
    final j = _ok(await postJson('$_base/getFile', {'file_id': fileRef}));
    final path = (j['result'] as Map?)?['file_path']?.toString();
    if (path == null) return null;
    return saveUrl('https://tapi.bale.ai/file/bot$token/$path', name);
  }
}

/// Rubika bots: https://botapi.rubika.ir/v3/<token>/METHOD (POST JSON, {"status":"OK","data":{…}}).
class RubikaAdapter extends BotAdapter {
  RubikaAdapter(AppState store) : super(Channel.rb, store);

  String? _offset;
  final _names = <String, String>{};
  String get _base => 'https://botapi.rubika.ir/v3/$token';

  Map<String, dynamic> _data(Map<String, dynamic> j) {
    if ((j['status'] ?? '').toString().toUpperCase() != 'OK') throw (j['status_det'] ?? j['status'] ?? 'ERROR').toString();
    final d = j['data'];
    return d is Map<String, dynamic> ? d : {};
  }

  @override
  Future<String?> me() async {
    final d = _data(await postJson('$_base/getMe', {}));
    final b = d['bot'] as Map? ?? d;
    return (b['bot_title'] ?? b['username'] ?? 'Rubika bot').toString();
  }

  Future<String> _name(String chatId) async {
    final hit = _names[chatId];
    if (hit != null) return hit;
    try {
      final d = _data(await postJson('$_base/getChat', {'chat_id': chatId}));
      final c = d['chat'] as Map? ?? {};
      final n = '${c['first_name'] ?? ''} ${c['last_name'] ?? ''}'.trim();
      return _names[chatId] = n.isEmpty ? (c['username'] ?? c['title'] ?? '').toString() : n;
    } catch (_) {
      return _names[chatId] = '';
    }
  }

  @override
  Future<void> pollOnce() async {
    final d = _data(await postJson('$_base/getUpdates', {'limit': 50, if (_offset != null) 'offset_id': _offset}));
    final next = d['next_offset_id']?.toString();
    if (next != null && next.isNotEmpty) _offset = next;
    for (final u in (d['updates'] as List? ?? [])) {
      final up = u as Map;
      if (up['type'] != 'NewMessage') continue;
      final chatId = up['chat_id']?.toString();
      final msg = up['new_message'] as Map?;
      if (chatId == null || msg == null) continue;
      if (msg['sender_type'] != null && msg['sender_type'] == 'Bot') continue;
      final conv = conversationFor(chatId, await _name(chatId));
      var kind = MsgKind.text;
      String? ref;
      var fname = 'file';
      final file = msg['file'] as Map?;
      if (file != null) {
        ref = file['file_id']?.toString();
        fname = (file['file_name'] ?? 'file').toString();
        kind = BotAdapter.kindFromName(fname);
      }
      final t = (msg['text'] ?? '').toString();
      final secs = int.tryParse('${msg['time'] ?? ''}') ?? 0;
      incoming(
        conv,
        Message(
          id: 'rb:$chatId:${msg['message_id']}',
          sender: Sender.customer,
          kind: kind,
          text: t.isNotEmpty ? t : (kind == MsgKind.text ? '🙂' : BotAdapter.labelOf(kind)),
          at: secs > 0 ? DateTime.fromMillisecondsSinceEpoch(secs * 1000) : DateTime.now(),
          fileName: ref == null ? null : '$ref|$fname',
        ),
      );
    }
  }

  @override
  Future<bool> sendText(String chatId, String text) async {
    _data(await postJson('$_base/sendMessage', {'chat_id': chatId, 'text': text}));
    return true;
  }

  @override
  Future<bool> sendMedia(String chatId, Message m) async {
    final type = switch (m.kind) {
      MsgKind.photo => 'Image',
      MsgKind.voice => 'Voice',
      MsgKind.audio => 'Music',
      MsgKind.video || MsgKind.videoNote => 'Video',
      _ => 'File',
    };
    final up = _data(await postJson('$_base/requestSendFile', {'type': type}));
    final url = up['upload_url']?.toString();
    if (url == null) throw 'NO_UPLOAD_URL';
    final r = await postFile(url, 'file', m.localPath!, {});
    final fileId = ((r['data'] as Map?)?['file_id'] ?? r['file_id'])?.toString();
    if (fileId == null) throw 'UPLOAD_FAILED';
    final caption = m.caption;
    _data(await postJson('$_base/sendFile', {'chat_id': chatId, 'file_id': fileId, if (caption.isNotEmpty) 'text': caption}));
    return true;
  }

  @override
  Future<String?> download(String fileRef, String name) async {
    final d = _data(await postJson('$_base/getFile', {'file_id': fileRef}));
    final url = d['download_url']?.toString();
    return url == null ? null : saveUrl(url, name);
  }
}
