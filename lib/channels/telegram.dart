import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../data.dart';
import 'channel_adapter.dart';
import 'tdlib_native.dart';

const _apiId = int.fromEnvironment('TG_API_ID');
const _apiHash = String.fromEnvironment('TG_API_HASH');

/// Sign-in steps shown in the connect screen.
enum TgStep { idle, starting, phone, code, password, ready, loggingOut, error }

/// A real Telegram account connected through TDLib (runs on the phone).
class TelegramService extends ChangeNotifier {
  TelegramService._();
  static final TelegramService I = TelegramService._();

  TdNative? _td;
  int _client = 0;
  StreamSubscription<Map<String, dynamic>>? _sub;
  static Stream<Map<String, dynamic>>? _stream;

  TgStep step = TgStep.idle;
  String? error;
  String? codeHint; // where the code was sent
  String? passwordHint;
  Map<String, dynamic>? me;

  final chats = <int, Map<String, dynamic>>{};
  final users = <int, Map<String, dynamic>>{};
  final chatFolders = <int, Set<int>>{}; // chat id -> folder ids
  List<(int, String)> folders = [];

  final _pending = <String, Completer<Map<String, dynamic>>>{};
  int _seq = 0;
  final _updateListeners = <void Function(Map<String, dynamic>)>[];

  bool get configured => _apiId != 0 && _apiHash.isNotEmpty;
  bool get ready => step == TgStep.ready;

  void addUpdateListener(void Function(Map<String, dynamic>) f) => _updateListeners.add(f);

  void _set(TgStep s, {String? err}) {
    step = s;
    error = err;
    notifyListeners();
  }

  /// Starts TDLib. If a session exists it goes straight to [TgStep.ready].
  Future<void> start({AppState? store}) async {
    if (step != TgStep.idle && step != TgStep.error) return;
    if (!configured) {
      _set(TgStep.error, err: 'api');
      return;
    }
    _td ??= TdNative.load();
    if (_td == null) {
      _set(TgStep.error, err: 'lib');
      return;
    }
    _set(TgStep.starting);
    _td!.execute({'@type': 'setLogVerbosityLevel', 'new_verbosity_level': 1});
    _stream ??= TdNative.receiveStream();
    _client = _td!.createClient();
    _sub ??= _stream!.listen(_onEvent);
    _proxyFrom = store;
    send({'@type': 'getOption', 'name': 'version'});
  }

  AppState? _proxyFrom;

  void send(Map<String, dynamic> req) => _td?.send(_client, req);

  Future<Map<String, dynamic>> query(Map<String, dynamic> req) {
    final id = 'q${_seq++}';
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    send({...req, '@extra': id});
    return c.future.timeout(const Duration(seconds: 40), onTimeout: () => {'@type': 'error', 'message': 'timeout'});
  }

  void _onEvent(Map<String, dynamic> e) {
    final extra = e['@extra'];
    if (extra is String && _pending.containsKey(extra)) {
      _pending.remove(extra)!.complete(e);
      return;
    }
    if (e['@client_id'] != null && e['@client_id'] != _client) return;
    switch (e['@type']) {
      case 'updateAuthorizationState':
        _onAuth(e['authorization_state'] as Map<String, dynamic>);
      case 'updateUser':
        final u = e['user'] as Map<String, dynamic>;
        users[(u['id'] as num).toInt()] = u;
      case 'updateNewChat':
        final c = e['chat'] as Map<String, dynamic>;
        final id = (c['id'] as num).toInt();
        chats[id] = c;
        for (final p in (c['positions'] as List? ?? [])) {
          _position(id, p as Map<String, dynamic>);
        }
      case 'updateChatPosition':
        _position((e['chat_id'] as num).toInt(), e['position'] as Map<String, dynamic>);
      case 'updateChatFolders':
        folders = [
          for (final f in (e['chat_folders'] as List? ?? []))
            ((f['id'] as num).toInt(), _folderName(f as Map<String, dynamic>)),
        ];
        notifyListeners();
      default:
        break;
    }
    for (final l in _updateListeners) {
      l(e);
    }
  }

  static String _folderName(Map<String, dynamic> f) {
    final n = f['name'];
    if (n is Map && n['text'] is Map) return (n['text']['text'] ?? '').toString();
    return (f['title'] ?? '').toString();
  }

  void _position(int chatId, Map<String, dynamic> p) {
    final list = p['list'] as Map<String, dynamic>?;
    if (list == null || list['@type'] != 'chatListFolder') return;
    final folderId = (list['chat_folder_id'] as num).toInt();
    final set = chatFolders.putIfAbsent(chatId, () => <int>{});
    final order = p['order'];
    if (order == null || order.toString() == '0') {
      set.remove(folderId);
    } else {
      set.add(folderId);
    }
  }

  Future<void> _onAuth(Map<String, dynamic> s) async {
    switch (s['@type']) {
      case 'authorizationStateWaitTdlibParameters':
        final dir = (await getApplicationDocumentsDirectory()).path;
        send({
          '@type': 'setTdlibParameters',
          'use_test_dc': false,
          'database_directory': '$dir/tdlib',
          'files_directory': '$dir/tdlib_files',
          'database_encryption_key': '',
          'use_file_database': true,
          'use_chat_info_database': true,
          'use_message_database': true,
          'use_secret_chats': false,
          'api_id': _apiId,
          'api_hash': _apiHash,
          'system_language_code': PlatformDispatcher.instance.locale.languageCode,
          'device_model': Platform.isIOS ? 'iPhone' : 'Phone',
          'system_version': Platform.operatingSystemVersion,
          'application_version': 'Inzo 0.7',
        });
        _applyProxy();
      case 'authorizationStateWaitPhoneNumber':
        _set(TgStep.phone);
      case 'authorizationStateWaitCode':
        final info = s['code_info'] as Map<String, dynamic>?;
        final t = (info?['type'] as Map?)?['@type']?.toString() ?? '';
        codeHint = t.contains('TelegramMessage') ? 'app' : (t.contains('Sms') ? 'sms' : 'other');
        _set(TgStep.code);
      case 'authorizationStateWaitPassword':
        passwordHint = s['password_hint']?.toString();
        _set(TgStep.password);
      case 'authorizationStateReady':
        final r = await query({'@type': 'getMe'});
        if (r['@type'] == 'user') me = r;
        _set(TgStep.ready);
        send({'@type': 'loadChats', 'chat_list': {'@type': 'chatListMain'}, 'limit': 100});
      case 'authorizationStateLoggingOut':
        _set(TgStep.loggingOut);
      case 'authorizationStateClosed':
        chats.clear();
        users.clear();
        chatFolders.clear();
        folders = [];
        me = null;
        _set(TgStep.idle);
      default:
        break;
    }
  }

  /// MTProto (with secret) or SOCKS5 proxy from Settings › Proxy.
  void _applyProxy() {
    final s = _proxyFrom?.settings;
    if (s == null || !s.proxyOn || s.proxyHost.isEmpty) return;
    final port = int.tryParse(s.proxyPort) ?? 0;
    if (port == 0) return;
    send({
      '@type': 'addProxy',
      'proxy': {
        '@type': 'proxy',
        'server': s.proxyHost,
        'port': port,
        'type': s.proxySecret.isNotEmpty
            ? {'@type': 'proxyTypeMtproto', 'secret': s.proxySecret}
            : {'@type': 'proxyTypeSocks5', 'username': '', 'password': ''},
      },
      'enable': true,
      'comment': 'Inzo',
    });
  }

  // ───────────── sign-in ─────────────

  Future<String?> sendPhone(String phone) async {
    final r = await query({'@type': 'setAuthenticationPhoneNumber', 'phone_number': phone});
    return r['@type'] == 'error' ? r['message']?.toString() : null;
  }

  Future<String?> sendCode(String code) async {
    final r = await query({'@type': 'checkAuthenticationCode', 'code': code});
    return r['@type'] == 'error' ? r['message']?.toString() : null;
  }

  Future<String?> sendPassword(String password) async {
    final r = await query({'@type': 'checkAuthenticationPassword', 'password': password});
    return r['@type'] == 'error' ? r['message']?.toString() : null;
  }

  Future<void> logOut() async {
    send({'@type': 'logOut'});
  }

  // ───────────── helpers ─────────────

  String userName(int userId) {
    final u = users[userId];
    if (u == null) return 'Telegram';
    final n = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
    return n.isEmpty ? 'Telegram' : n;
  }

  bool isBot(int userId) => (users[userId]?['type'] as Map?)?['@type'] == 'userTypeBot';
}

/// Plugs the real Telegram account into Inzo's channel socket.
class TelegramAdapter extends ChannelAdapter {
  TelegramAdapter(this.store) : super(Channel.tg);

  final AppState store;
  final svc = TelegramService.I;
  final _localByTemp = <int, String>{}; // temporary TDLib id -> local message id
  final _tgByLocal = <String, (int, int)>{}; // local message id -> (chat id, message id)
  final _typingTimers = <int, Timer>{};
  bool _listening = false;
  Timer? _syncTimer;

  @override
  bool get isLive => svc.ready;

  @override
  void start() {
    if (!_listening) {
      svc.addUpdateListener(_onUpdate);
      _listening = true;
    }
    _scheduleSync();
  }

  @override
  void stop() {
    _syncTimer?.cancel();
  }

  // ───────────── which chats come into Inzo ─────────────

  bool _wanted(int chatId) {
    final c = svc.chats[chatId];
    if (c == null) return false;
    final s = store.settings;
    final type = c['type'] as Map<String, dynamic>;
    final t = type['@type'];
    bool ok;
    if (t == 'chatTypePrivate') {
      final uid = (type['user_id'] as num).toInt();
      final meId = (svc.me?['id'] as num?)?.toInt();
      ok = s.tgPv && uid != meId && uid != 777000 && !svc.isBot(uid);
    } else if (t == 'chatTypeSupergroup' && type['is_channel'] == true) {
      ok = s.tgChannels;
    } else if (t == 'chatTypeBasicGroup' || t == 'chatTypeSupergroup') {
      ok = s.tgGroups;
    } else {
      ok = false;
    }
    if (ok && s.tgFolders.isNotEmpty) {
      final f = svc.chatFolders[chatId] ?? {};
      ok = f.any(s.tgFolders.contains);
    }
    return ok;
  }

  String _convId(int chatId) => 'tg:$chatId';
  String _msgId(int chatId, int msgId) => 'tg:$chatId:$msgId';

  Conversation? _conv(int chatId, {bool create = true}) {
    final existing = store.conversation(_convId(chatId));
    if (existing != null || !create || !_wanted(chatId)) return existing;
    final c = svc.chats[chatId]!;
    final cust = store.ensureCustomer('tg:$chatId', (c['title'] ?? 'Telegram').toString());
    final conv = store.ensureConversation(_convId(chatId), cust.id, Channel.tg);
    conv.unread = (c['unread_count'] as num?)?.toInt() ?? 0;
    final last = c['last_message'];
    if (last is Map<String, dynamic>) _add(conv, last, live: false);
    return conv;
  }

  void _scheduleSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!svc.ready) return;
      for (final id in svc.chats.keys) {
        _conv(id);
      }
      // Drop chats that no longer match the chosen chat types / folders.
      store.conversations.removeWhere((c) => c.channel == Channel.tg && c.id.startsWith('tg:') && !_wanted(int.parse(c.id.substring(3))));
      store.touch();
    });
  }

  /// Re-applies the chat-type / folder choice.
  void resync() => _scheduleSync();

  // ───────────── TDLib message → Inzo message ─────────────

  Message? _toMessage(Map<String, dynamic> m) {
    final chatId = (m['chat_id'] as num).toInt();
    final id = (m['id'] as num).toInt();
    final content = m['content'] as Map<String, dynamic>? ?? {};
    final type = content['@type'];
    MsgKind kind = MsgKind.text;
    String text;
    switch (type) {
      case 'messageText':
        text = (content['text'] as Map?)?['text']?.toString() ?? '';
      case 'messagePhoto':
        kind = MsgKind.photo;
        text = (content['caption'] as Map?)?['text']?.toString() ?? '';
        if (text.isEmpty) text = 'عکس';
      case 'messageVoiceNote':
        kind = MsgKind.voice;
        text = 'پیام صوتی';
      case 'messageSticker':
        text = (content['sticker'] as Map?)?['emoji']?.toString() ?? '🙂';
      case 'messageVideo':
        text = '🎬 ویدیو';
      case 'messageDocument':
        text = '📎 فایل';
      case 'messageAnimation':
        text = 'GIF';
      case 'messageContact':
        text = '👤 مخاطب';
      case 'messageLocation':
        text = '📍 موقعیت';
      default:
        return null; // service messages etc.
    }
    final outgoing = m['is_outgoing'] == true;
    String? replyTo;
    final r = m['reply_to'];
    if (r is Map && r['@type'] == 'messageReplyToMessage' && r['message_id'] != null) {
      replyTo = _msgId(chatId, (r['message_id'] as num).toInt());
    }
    final msg = Message(
      id: _msgId(chatId, id),
      sender: outgoing ? Sender.me : Sender.customer,
      kind: kind,
      text: text,
      at: DateTime.fromMillisecondsSinceEpoch(((m['date'] as num?)?.toInt() ?? 0) * 1000),
      replyToId: replyTo,
      edited: ((m['edit_date'] as num?)?.toInt() ?? 0) != 0,
    );
    if (kind == MsgKind.photo) _downloadPhoto(msg, content);
    return msg;
  }

  void _add(Conversation conv, Map<String, dynamic> m, {required bool live}) {
    final msg = _toMessage(m);
    if (msg == null || conv.byId(msg.id) != null) return;
    final temp = (m['id'] as num).toInt();
    if (_localByTemp.containsKey(temp)) return; // our own message, already shown
    if (live && msg.sender == Sender.me) {
      // Sent from Inzo a moment ago? Link it instead of showing it twice.
      for (final x in conv.messages.reversed.take(10)) {
        if (x.sender == Sender.me && !x.id.startsWith('tg:') && !_tgByLocal.containsKey(x.id) && (x.text == msg.text || x.kind == MsgKind.photo)) {
          _localByTemp[temp] = x.id;
          _tgByLocal[x.id] = ((m['chat_id'] as num).toInt(), temp);
          return;
        }
      }
    }
    if (live && msg.sender == Sender.customer) {
      store.receive(conv, msg, automate: store.settings.tgAutomate);
    } else {
      conv.messages.add(msg);
      conv.messages.sort((a, b) => a.at.compareTo(b.at));
      store.touch();
    }
  }

  Future<void> _downloadPhoto(Message msg, Map<String, dynamic> content) async {
    final sizes = ((content['photo'] as Map?)?['sizes'] as List?) ?? [];
    if (sizes.isEmpty) return;
    final best = sizes.length > 1 ? sizes[sizes.length - 2] : sizes.last; // a medium size is enough for chat
    final file = (best as Map)['photo'] as Map;
    final local = file['local'] as Map?;
    if (local?['is_downloading_completed'] == true) {
      msg.localPath = local!['path'].toString();
      return;
    }
    if (!store.settings.autoPhotos) return;
    final r = await svc.query({'@type': 'downloadFile', 'file_id': file['id'], 'priority': 1, 'offset': 0, 'limit': 0, 'synchronous': true});
    final path = (r['local'] as Map?)?['path']?.toString();
    if (path != null && path.isNotEmpty) {
      msg.localPath = path;
      store.touch();
    }
  }

  // ───────────── updates from Telegram ─────────────

  void _onUpdate(Map<String, dynamic> e) {
    switch (e['@type']) {
      case 'updateAuthorizationState':
        if ((e['authorization_state'] as Map)['@type'] == 'authorizationStateReady') _scheduleSync();
      case 'updateNewChat':
      case 'updateChatPosition':
      case 'updateChatFolders':
        if (svc.ready) _scheduleSync();
      case 'updateNewMessage':
        final m = e['message'] as Map<String, dynamic>;
        final chatId = (m['chat_id'] as num).toInt();
        final conv = _conv(chatId);
        if (conv != null) _add(conv, m, live: true);
      case 'updateMessageSendSucceeded':
        final old = (e['old_message_id'] as num).toInt();
        final local = _localByTemp.remove(old);
        final m = e['message'] as Map<String, dynamic>;
        if (local != null) {
          _tgByLocal[local] = ((m['chat_id'] as num).toInt(), (m['id'] as num).toInt());
          _localByTemp[(m['id'] as num).toInt()] = local;
        }
      case 'updateChatReadInbox':
        final conv = _conv((e['chat_id'] as num).toInt(), create: false);
        if (conv != null) {
          conv.unread = (e['unread_count'] as num?)?.toInt() ?? 0;
          store.touch();
        }
      case 'updateDeleteMessages':
        if (e['is_permanent'] != true) break;
        final chatId = (e['chat_id'] as num).toInt();
        final conv = _conv(chatId, create: false);
        if (conv == null) break;
        final ids = (e['message_ids'] as List).map((x) => _msgId(chatId, (x as num).toInt())).toSet();
        conv.messages.removeWhere((m) => ids.contains(m.id));
        store.touch();
      case 'updateMessageContent':
        final chatId = (e['chat_id'] as num).toInt();
        final conv = _conv(chatId, create: false);
        final msg = conv?.byId(_msgId(chatId, (e['message_id'] as num).toInt()));
        final nc = e['new_content'] as Map?;
        if (msg != null && nc?['@type'] == 'messageText') {
          msg.text = (nc!['text'] as Map?)?['text']?.toString() ?? msg.text;
          msg.edited = true;
          store.touch();
        }
      case 'updateChatAction':
        final chatId = (e['chat_id'] as num).toInt();
        final conv = _conv(chatId, create: false);
        if (conv == null) break;
        final typing = (e['action'] as Map?)?['@type'] == 'chatActionTyping';
        _typingTimers[chatId]?.cancel();
        store.setTyping(conv, typing);
        if (typing) _typingTimers[chatId] = Timer(const Duration(seconds: 6), () => store.setTyping(conv, false));
      default:
        break;
    }
  }

  // ───────────── actions from Inzo ─────────────

  int? _chatId(Conversation c) => c.id.startsWith('tg:') ? int.tryParse(c.id.substring(3)) : null;

  (int, int)? _ids(Message m) {
    final known = _tgByLocal[m.id];
    if (known != null) return known;
    final parts = m.id.split(':');
    if (parts.length == 3 && parts[0] == 'tg') return (int.parse(parts[1]), int.parse(parts[2]));
    return null;
  }

  @override
  void send(Conversation c, Message m) async {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready) return;
    Map<String, dynamic>? replyTo;
    final rid = m.replyToId == null ? null : _ids(Message(id: m.replyToId!, sender: Sender.me, kind: MsgKind.text, text: '', at: DateTime.now()));
    if (rid != null) replyTo = {'@type': 'inputMessageReplyToMessage', 'message_id': rid.$2};
    final content = m.kind == MsgKind.photo && m.localPath != null
        ? {
            '@type': 'inputMessagePhoto',
            'photo': {'@type': 'inputPhoto', 'photo': {'@type': 'inputFileLocal', 'path': m.localPath}},
          }
        : {
            '@type': 'inputMessageText',
            'text': {'@type': 'formattedText', 'text': m.text},
          };
    final r = await svc.query({
      '@type': 'sendMessage',
      'chat_id': chatId,
      if (replyTo != null) 'reply_to': replyTo,
      'input_message_content': content,
    });
    if (r['@type'] == 'message') {
      final temp = (r['id'] as num).toInt();
      _localByTemp[temp] = m.id;
      _tgByLocal[m.id] = (chatId, temp);
    }
  }

  @override
  void markRead(Conversation c) {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready) return;
    final ids = <int>[];
    for (final m in c.messages.reversed.take(30)) {
      final x = _ids(m);
      if (x != null) ids.add(x.$2);
    }
    if (ids.isEmpty) return;
    svc.send({'@type': 'viewMessages', 'chat_id': chatId, 'message_ids': ids, 'source': {'@type': 'messageSourceChatHistory'}, 'force_read': true});
  }

  @override
  void edit(Conversation c, Message m) {
    final x = _ids(m);
    if (x == null || !svc.ready) return;
    svc.send({
      '@type': 'editMessageText',
      'chat_id': x.$1,
      'message_id': x.$2,
      'input_message_content': {'@type': 'inputMessageText', 'text': {'@type': 'formattedText', 'text': m.text}},
    });
  }

  @override
  void delete(Conversation c, Message m) {
    final x = _ids(m);
    if (x == null || !svc.ready) return;
    svc.send({'@type': 'deleteMessages', 'chat_id': x.$1, 'message_ids': [x.$2], 'revoke': true});
  }

  @override
  void react(Conversation c, Message m) {
    final x = _ids(m);
    if (x == null || !svc.ready) return;
    final r = m.reaction;
    if (r == null) return;
    svc.send({
      '@type': 'addMessageReaction',
      'chat_id': x.$1,
      'message_id': x.$2,
      'reaction_type': {'@type': 'reactionTypeEmoji', 'emoji': r},
      'is_big': false,
      'update_recent_reactions': true,
    });
  }

  @override
  void deleteChat(Conversation c) {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready) return;
    svc.send({'@type': 'deleteChatHistory', 'chat_id': chatId, 'remove_from_chat_list': true, 'revoke': false});
  }

  @override
  Future<void> loadHistory(Conversation c) async {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready) return;
    var from = 0;
    for (var page = 0; page < 2; page++) {
      final r = await svc.query({'@type': 'getChatHistory', 'chat_id': chatId, 'from_message_id': from, 'offset': 0, 'limit': 50, 'only_local': false});
      final list = (r['messages'] as List?) ?? [];
      if (list.isEmpty) break;
      for (final m in list) {
        _add(c, m as Map<String, dynamic>, live: false);
      }
      from = ((list.last as Map)['id'] as num).toInt();
    }
  }
}
