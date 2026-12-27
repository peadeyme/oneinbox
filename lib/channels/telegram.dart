import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../secrets.dart';
import '../app_state.dart';
import '../data.dart';
import '../net_type.dart';
import '../server.dart';
import 'channel_adapter.dart';
import 'tg_notes.dart';
import '../media/voice_engine.dart';
import 'tdlib_native.dart';

const _apiId = int.fromEnvironment('TG_API_ID');
const _apiHash = String.fromEnvironment('TG_API_HASH');

/// Sign-in steps shown in the connect screen.
enum TgStep { idle, starting, phone, qr, code, password, ready, loggingOut, error }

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

  /// Network state from TDLib (updateConnectionState): ready, updating,
  /// connecting, connectingToProxy or waitingForNetwork.
  String conn = 'connecting';
  String? codeHint; // where the code was sent
  String? passwordHint;

  /// How many digits the login code has (Telegram says; usually 5).
  int codeLength = 5;
  Map<String, dynamic>? me;

  final chats = <int, Map<String, dynamic>>{};
  final users = <int, Map<String, dynamic>>{};
  /// Group sizes from Telegram (basic groups / supergroups by their own ids).
  final basicCounts = <int, int>{};
  final superCounts = <int, int>{};
  final chatFolders = <int, Set<int>>{}; // chat id -> folder ids
  List<(int, String)> folders = [];

  final _pending = <String, Completer<Map<String, dynamic>>>{};
  int _seq = 0;
  final _updateListeners = <void Function(Map<String, dynamic>)>[];

  bool get configured => _apiId != 0 && _apiHash.isNotEmpty;
  bool get ready => step == TgStep.ready;

  void addUpdateListener(void Function(Map<String, dynamic>) f) => _updateListeners.add(f);
  void removeUpdateListener(void Function(Map<String, dynamic>) f) => _updateListeners.remove(f);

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
      case 'updateConnectionState':
        final t = (e['state'] as Map?)?['@type']?.toString() ?? '';
        final raw = t.replaceFirst('connectionState', '');
        final next = raw.isEmpty ? '' : raw[0].toLowerCase() + raw.substring(1);
        if (next.isNotEmpty && next != conn) {
          conn = next;
          _watchProxy();
          notifyListeners();
        }
      case 'updateUser':
        final u = e['user'] as Map<String, dynamic>;
        users[(u['id'] as num).toInt()] = u;
      case 'updateBasicGroup':
        final g = e['basic_group'] as Map?;
        if (g != null) basicCounts[(g['id'] as num).toInt()] = (g['member_count'] as num?)?.toInt() ?? 0;
      case 'updateSupergroup':
        final g = e['supergroup'] as Map?;
        if (g != null) superCounts[(g['id'] as num).toInt()] = (g['member_count'] as num?)?.toInt() ?? 0;
      case 'updateNewChat':
        final c = e['chat'] as Map<String, dynamic>;
        final id = (c['id'] as num).toInt();
        chats[id] = c;
        for (final p in (c['positions'] as List? ?? [])) {
          _position(id, p as Map<String, dynamic>);
        }
      case 'updateChatPosition':
        _position((e['chat_id'] as num).toInt(), e['position'] as Map<String, dynamic>);
      case 'updateUserStatus':
        final uid = (e['user_id'] as num).toInt();
        users[uid]?['status'] = e['status'];
      case 'updateChatReadOutbox':
        chats[(e['chat_id'] as num).toInt()]?['last_read_outbox_message_id'] = e['last_read_outbox_message_id'];
      case 'updateChatLastMessage':
        final lc = chats[(e['chat_id'] as num).toInt()];
        if (lc != null) lc['last_message'] = e['last_message'];
        for (final p in (e['positions'] as List? ?? [])) {
          _position((e['chat_id'] as num).toInt(), p as Map<String, dynamic>);
        }
      case 'updateChatPhoto':
        chats[(e['chat_id'] as num).toInt()]?['photo'] = e['photo'];
      case 'updateChatTitle':
        chats[(e['chat_id'] as num).toInt()]?['title'] = e['title'];
      case 'updateChatReadInbox':
        chats[(e['chat_id'] as num).toInt()]?['unread_count'] = e['unread_count'];
      case 'updateFile':
        _onFile(e['file'] as Map<String, dynamic>);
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

  static const _keyName = 'td_key';

  /// Opens Telegram's database on this device. It's locked with a key that only this phone's
  /// safe holds (lib/secrets.dart): the files alone, copied off the phone, open nothing.
  /// One from before 0.83 has no lock yet; it gets one once Telegram is up ([_lockDatabase]).
  Future<void> _openDatabase() async {
    final docs = (await getApplicationDocumentsDirectory()).path;
    final db = Directory('$docs/tdlib');
    var key = await Secrets.read(_keyName);
    final fresh = !File('${db.path}/td.binlog').existsSync();
    if (key == null && fresh && await Secrets.works) {
      final k = _newKey();
      if (await Secrets.write(_keyName, k)) {
        key = k;
      } else {
        await Secrets.write(_keyName, null);
      }
    }
    Map<String, dynamic> params(String k) => {
          '@type': 'setTdlibParameters',
          'use_test_dc': false,
          'database_directory': db.path,
          'files_directory': '$docs/tdlib_files',
          'database_encryption_key': k,
          'use_file_database': true,
          'use_chat_info_database': true,
          'use_message_database': true,
          'use_secret_chats': false,
          'api_id': _apiId,
          'api_hash': _apiHash,
          'system_language_code': PlatformDispatcher.instance.locale.languageCode,
          'device_model': _deviceName(),
          'system_version': Platform.operatingSystemVersion,
          'application_version': 'Inzo ${AppInfo.version}',
        };
    bool wrongKey(Map<String, dynamic> r) => r['@type'] == 'error' && '${r['message']}'.toLowerCase().contains('encryption key');
    _locked = false;
    for (final k in [if (key != null) key, '']) {
      final r = await query(params(k));
      if (!wrongKey(r)) {
        _locked = k.isNotEmpty && r['@type'] == 'ok';
        return;
      }
    }
    // the key is gone (the app's data was copied to another phone, or the phone's safe was wiped):
    // nobody can open this database any more. A clean one, and signing in again.
    try {
      if (db.existsSync()) db.deleteSync(recursive: true);
    } catch (_) {}
    await Secrets.write(_keyName, null);
    final r = await query(params(''));
    if (r['@type'] == 'error') _set(TgStep.error, err: '${r['message']}');
  }

  bool _locked = false;
  bool _opening = false;

  static String _newKey() {
    final r = Random.secure();
    return base64.encode(List<int>.generate(32, (_) => r.nextInt(256)));
  }

  /// The key goes into the safe first, then the lock on the door: whatever stops half-way, one
  /// of «this key» and «no key» still opens it.
  Future<void> _lockDatabase() async {
    if (_locked || !await Secrets.works) return;
    final k = await Secrets.read(_keyName) ?? _newKey();
    if (!await Secrets.write(_keyName, k)) {
      await Secrets.write(_keyName, null);
      return;
    }
    final r = await query({'@type': 'setDatabaseEncryptionKey', 'new_encryption_key': k});
    if (r['@type'] == 'ok') _locked = true;
  }

  /// How this device shows in Telegram's own «Devices» list. A team member's says whose it is,
  /// so the shop's owner can find it there (and Inzo can end it when they leave).
  String _deviceName() {
    final base = Platform.isIOS ? 'iPhone' : (Platform.isWindows ? 'Windows PC' : (Server.model.isEmpty ? 'Phone' : Server.model));
    final t = _proxyFrom?.team;
    if (t == null || !t.isMember) return base;
    final name = t.members.where((m) => m.id == t.me).map((m) => m.name).firstOrNull ?? '';
    return '$base · $name (${t.me})';
  }

  /// The shop's Telegram on a team member's phone: its sessions (empty when none, null when it couldn't be asked).
  Future<List<Map<String, dynamic>>?> memberSessions(String memberId) async {
    if (!ready) return null;
    final r = await query({'@type': 'getActiveSessions'});
    if (r['@type'] == 'error') return null;
    return [
      for (final s in (r['sessions'] as List? ?? const []))
        if (s is Map && s['is_current'] != true && '${s['device_model']}'.contains('($memberId)')) Map<String, dynamic>.from(s),
    ];
  }

  /// Signs those sessions out of Telegram. Null when done, else why not.
  Future<String?> endSessions(List<Map<String, dynamic>> list) async {
    for (final s in list) {
      final r = await query({'@type': 'terminateSession', 'session_id': s['id']});
      if (r['@type'] == 'error') return '${r['message']}';
    }
    return null;
  }

  Future<void> _onAuth(Map<String, dynamic> s) async {
    switch (s['@type']) {
      case 'authorizationStateWaitTdlibParameters':
        if (!_opening) {
          _opening = true;
          try {
            await _openDatabase();
          } finally {
            _opening = false;
          }
        }
        applyProxy();
      case 'authorizationStateWaitPhoneNumber':
        _set(TgStep.phone);
      // signing in by scanning a QR with Telegram on the phone (Settings → Devices → Link Desktop Device)
      case 'authorizationStateWaitOtherDeviceConfirmation':
        qrLink = s['link']?.toString();
        _set(TgStep.qr);
      case 'authorizationStateWaitCode':
        final info = s['code_info'] as Map<String, dynamic>?;
        final t = (info?['type'] as Map?)?['@type']?.toString() ?? '';
        codeHint = t.contains('TelegramMessage') ? 'app' : (t.contains('Sms') ? 'sms' : 'other');
        final len = (info?['type'] as Map?)?['length'];
        codeLength = len is int && len >= 4 && len <= 8 ? len : 5;
        _set(TgStep.code);
      case 'authorizationStateWaitPassword':
        passwordHint = s['password_hint']?.toString();
        _set(TgStep.password);
      case 'authorizationStateReady':
        final r = await query({'@type': 'getMe'});
        if (r['@type'] == 'user') {
          me = r;
          _proxyFrom?.telegramIs((r['id'] as num?)?.toInt() ?? 0);
        }
        _set(TgStep.ready);
        _loadAllChats();
        applyOnline();
        // when the first rush of chats is over
        if (!_locked) Future<void>.delayed(const Duration(seconds: 20), () => ready ? _lockDatabase() : null);
        final st = _proxyFrom?.settings;
        if (st != null) autoClean(keepDays: st.keepMediaDays, maxGb: st.maxCacheGb);
      case 'authorizationStateLoggingOut':
        _set(TgStep.loggingOut);
      case 'authorizationStateClosed':
        chats.clear();
        users.clear();
        chatFolders.clear();
        folders = [];
        me = null;
        progress.clear();
        _set(TgStep.idle);
        // signed out: a fresh TDLib right away, so the screen asks for a phone number again
        if (_loggingOut) {
          _loggingOut = false;
          Future<void>.delayed(const Duration(milliseconds: 400), () => start(store: _proxyFrom));
        }
      default:
        break;
    }
  }

  // ───────────── proxy ─────────────

  Timer? _proxyWatch;
  bool _switching = false;

  /// Puts the proxy in use into TDLib, or turns proxies off. Inzo's own list
  /// (Settings › Telegram proxy) is what counts; TDLib keeps only the active one.
  Future<void> applyProxy() async {
    final s = _proxyFrom?.settings;
    if (_td == null || s == null) return;
    final r = await query({'@type': 'getProxies'});
    for (final p in (r['proxies'] as List? ?? const [])) {
      final id = (p is Map) ? p['id'] : null;
      if (id is num) send({'@type': 'removeProxy', 'proxy_id': id.toInt()});
    }
    final p = s.proxyOn ? s.activeProxy : null;
    if (p == null) {
      send({'@type': 'disableProxy'});
      return;
    }
    final added = await query({'@type': 'addProxy', 'proxy': p.toTd(), 'enable': true, 'comment': 'Inzo'});
    if (added['@type'] == 'error') {
      // older TDLib: the proxy fields are passed flat
      final td = p.toTd();
      await query({'@type': 'addProxy', 'server': td['server'], 'port': td['port'], 'type': td['type'], 'enable': true});
    }
  }

  /// Round trip to a proxy in milliseconds, or null when it doesn't answer.
  Future<int?> pingProxy(ProxyEntry p) async {
    if (_td == null) return null;
    final r = await query({'@type': 'pingProxy', 'proxy': p.toTd()}).timeout(const Duration(seconds: 12), onTimeout: () => {'@type': 'error'});
    if (r['@type'] != 'seconds') return null;
    return ((((r['seconds'] as num?) ?? 0).toDouble()) * 1000).round();
  }

  /// Stuck on "connecting to proxy": like Telegram, move to the fastest other proxy.
  void _watchProxy() {
    _proxyWatch?.cancel();
    final s = _proxyFrom?.settings;
    if (conn != 'connectingToProxy' || s == null || !s.proxyOn || !s.proxyAutoSwitch || s.proxies.length < 2) return;
    _proxyWatch = Timer(const Duration(seconds: 14), _autoSwitch);
  }

  Future<void> _autoSwitch() async {
    final store = _proxyFrom;
    if (_switching || store == null || conn != 'connectingToProxy') return;
    _switching = true;
    try {
      final s = store.settings;
      final current = s.activeProxy;
      final others = s.proxies.where((p) => p.id != current?.id).toList();
      final pings = await Future.wait(others.map(pingProxy));
      ProxyEntry? best;
      var bestMs = 1 << 30;
      for (var i = 0; i < others.length; i++) {
        final ms = pings[i];
        if (ms != null && ms < bestMs) {
          bestMs = ms;
          best = others[i];
        }
      }
      if (best != null && conn == 'connectingToProxy') {
        final pick = best;
        store.updateSettings((x) => x.proxyActive = pick.id);
        await applyProxy();
      }
    } finally {
      _switching = false;
      _watchProxy();
    }
  }

  // ───────────── sign-in ─────────────

  /// tg://login?token=… while signing in with a QR (it renews itself every ~30 s).
  String? qrLink;

  /// Sign in by scanning a QR with Telegram on another device instead of a code.
  Future<String?> requestQr() async {
    final r = await query({'@type': 'requestQrCodeAuthentication', 'other_user_ids': <int>[]});
    return r['@type'] == 'error' ? r['message']?.toString() : null;
  }

  /// Back from the QR to typing the number (TDLib accepts a number in the QR state).
  void backToPhone() => _set(TgStep.phone);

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

  bool _loggingOut = false;

  /// Signs out of Telegram; everything Telegram showed in Inzo is dropped at once.
  Future<void> logOut() async {
    _loggingOut = true;
    chats.clear();
    users.clear();
    chatFolders.clear();
    folders = [];
    send({'@type': 'logOut'});
    notifyListeners();
  }

  // ───────────── helpers ─────────────

  String userName(int userId) {
    final u = users[userId];
    if (u == null) return 'Telegram';
    final n = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
    return n.isEmpty ? 'Telegram' : n;
  }

  bool isBot(int userId) => (users[userId]?['type'] as Map?)?['@type'] == 'userTypeBot';

  /// "online" / "last seen recently" for a private chat, like Telegram's header.
  /// Your own chat with yourself (Saved Messages).
  bool isSelfChat(int chatId) {
    final type = chats[chatId]?['type'] as Map?;
    final meId = (me?['id'] as num?)?.toInt();
    return type?['@type'] == 'chatTypePrivate' && meId != null && (type!['user_id'] as num?)?.toInt() == meId;
  }

  /// «۳ عضو» for a group (13-12, Q4), null when Telegram hasn't said.
  String? members(int chatId, bool fa) {
    final type = chats[chatId]?['type'] as Map?;
    final n = switch (type?['@type']) {
      'chatTypeBasicGroup' => basicCounts[(type!['basic_group_id'] as num).toInt()],
      'chatTypeSupergroup' => superCounts[(type!['supergroup_id'] as num).toInt()],
      _ => null,
    };
    if (n == null || n <= 0) return null;
    final channel = type?['is_channel'] == true;
    if (fa) {
      const d = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
      final x = '$n'.split('').map((c) => d[int.parse(c)]).join();
      return channel ? '$x مشترک' : '$x عضو';
    }
    return channel ? '$n subscribers' : '$n members';
  }

  String? presence(int chatId, bool fa) {
    final type = chats[chatId]?['type'] as Map?;
    if (type?['@type'] != 'chatTypePrivate') return members(chatId, fa);
    if (type?['@type'] != 'chatTypePrivate' || isSelfChat(chatId)) return null;
    final st = (users[(type!['user_id'] as num).toInt()]?['status'] as Map?)?['@type'];
    return switch (st) {
      'userStatusOnline' => fa ? 'آنلاین' : 'online',
      'userStatusRecently' => fa ? 'اخیراً آنلاین' : 'last seen recently',
      'userStatusLastWeek' => fa ? 'هفته‌ی گذشته آنلاین' : 'last seen within a week',
      'userStatusLastMonth' => fa ? 'ماه گذشته آنلاین' : 'last seen within a month',
      'userStatusOffline' => fa ? 'آفلاین' : 'offline',
      _ => null,
    };
  }

  /// Bytes used per file type: photo, video, voice, videoNote, document, sticker, other.
  Future<Map<String, int>> storageByType() async {
    final r = await query({'@type': 'getStorageStatistics', 'chat_limit': 0});
    final out = <String, int>{};
    for (final chat in (r['by_chat'] as List? ?? [])) {
      for (final f in ((chat as Map)['by_file_type'] as List? ?? [])) {
        final t = ((f as Map)['file_type'] as Map?)?['@type']?.toString() ?? '';
        final key = switch (t) {
          'fileTypePhoto' || 'fileTypeThumbnail' || 'fileTypeProfilePhoto' => 'photo',
          'fileTypeVideo' || 'fileTypeAnimation' => 'video',
          'fileTypeVoiceNote' || 'fileTypeAudio' => 'voice',
          'fileTypeVideoNote' => 'videoNote',
          'fileTypeDocument' => 'document',
          'fileTypeSticker' => 'sticker',
          _ => 'other',
        };
        out[key] = (out[key] ?? 0) + ((f['size'] as num?)?.toInt() ?? 0);
      }
    }
    return out;
  }

  /// The chats using the most space on this phone: (chat id, bytes), biggest first.
  Future<List<(int, int)>> storageByChat({int limit = 25}) async {
    final r = await query({'@type': 'getStorageStatistics', 'chat_limit': limit});
    final out = <(int, int)>[];
    for (final chat in (r['by_chat'] as List? ?? [])) {
      final id = ((chat as Map)['chat_id'] as num?)?.toInt() ?? 0;
      final size = (chat['size'] as num?)?.toInt() ?? 0;
      if (id != 0 && size > 0) out.add((id, size));
    }
    out.sort((a, b) => b.$2.compareTo(a.$2));
    return out;
  }

  /// Deletes this chat's cached files (they stay in Telegram).
  Future<void> clearChatCache(int chatId) async {
    await query({
      '@type': 'optimizeStorage',
      'size': 0,
      'ttl': 0,
      'count': 0,
      'immunity_delay': 0,
      'file_types': <Map<String, dynamic>>[],
      'chat_ids': [chatId],
      'exclude_chat_ids': <int>[],
      'return_deleted_file_statistics': false,
      'chat_limit': 0,
    });
  }

  /// Title of a chat as Telegram has it.
  String chatTitle(int chatId) {
    if (isSelfChat(chatId)) return 'Saved Messages';
    final t = (chats[chatId]?['title'] ?? '').toString();
    return t.isEmpty ? 'Telegram' : t;
  }

  static const _typesFor = {
    'photo': ['fileTypePhoto', 'fileTypeThumbnail', 'fileTypeProfilePhoto'],
    'video': ['fileTypeVideo', 'fileTypeAnimation'],
    'voice': ['fileTypeVoiceNote', 'fileTypeAudio'],
    'videoNote': ['fileTypeVideoNote'],
    'document': ['fileTypeDocument'],
    'sticker': ['fileTypeSticker'],
    'other': ['fileTypeUnknown', 'fileTypeWallpaper', 'fileTypeSecret', 'fileTypeSecretThumbnail'],
  };

  /// Deletes cached files of the given kinds (they stay in Telegram and can be downloaded again).
  Future<void> clearCache(Iterable<String> kinds) async {
    final types = [for (final k in kinds) ...?_typesFor[k]].map((t) => {'@type': t}).toList();
    if (types.isEmpty) return;
    await query({
      '@type': 'optimizeStorage',
      'size': 0,
      'ttl': 0,
      'count': 0,
      'immunity_delay': 0,
      'file_types': types,
      'chat_ids': <int>[],
      'exclude_chat_ids': <int>[],
      'return_deleted_file_statistics': false,
      'chat_limit': 0,
    });
  }

  /// Automatic clean-up from Settings › Data and storage (runs at start).
  Future<void> autoClean({required int keepDays, required int maxGb}) async {
    if (keepDays <= 0 && maxGb <= 0) return;
    await query({
      '@type': 'optimizeStorage',
      'size': maxGb > 0 ? maxGb * 1024 * 1024 * 1024 : -1,
      'ttl': keepDays > 0 ? keepDays * 86400 : -1,
      'count': -1,
      'immunity_delay': -1,
      'file_types': <Map<String, dynamic>>[],
      'chat_ids': <int>[],
      'exclude_chat_ids': <int>[],
      'return_deleted_file_statistics': false,
      'chat_limit': 0,
    });
  }

  /// Telegram hands chats over in pages; keep asking until it says there are no more.
  Future<void> _loadAllChats() async {
    for (var i = 0; i < 40; i++) {
      final r = await query({'@type': 'loadChats', 'chat_list': {'@type': 'chatListMain'}, 'limit': 100});
      if (r['@type'] == 'error') break; // 404 = everything is loaded
    }
  }

  /// Ghost mode: stay "offline" for your contacts.
  bool hideOnline = false;
  void applyOnline() {
    if (!ready) return;
    send({'@type': 'setOption', 'name': 'online', 'value': {'@type': 'optionValueBoolean', 'value': !hideOnline}});
  }

  // ───────────── downloads with progress ─────────────

  /// fileId -> (downloaded bytes, total bytes)
  final progress = <int, (int, int)>{};
  final _done = <int, String>{};
  final _uploading = <int>{};
  final _waiting = <int, List<Completer<String?>>>{};
  final fileTick = ValueNotifier<int>(0);

  void _onFile(Map<String, dynamic> f) {
    final id = (f['id'] as num).toInt();
    final local = f['local'] as Map? ?? {};
    final total = ((f['size'] as num?) ?? (f['expected_size'] as num?) ?? 0).toInt();
    final got = ((local['downloaded_size'] as num?) ?? 0).toInt();
    if (local['is_downloading_completed'] == true) {
      final path = local['path']?.toString() ?? '';
      if (path.isNotEmpty) {
        _done[id] = path;
        progress.remove(id);
        for (final c in _waiting.remove(id) ?? <Completer<String?>>[]) {
          if (!c.isCompleted) c.complete(path);
        }
      }
    } else if (local['is_downloading_active'] == true) {
      progress[id] = (got, total);
    }
    final remote = f['remote'] as Map? ?? {};
    if (remote['is_uploading_active'] == true) {
      _uploading.add(id);
      progress[id] = (((remote['uploaded_size'] as num?) ?? 0).toInt(), total);
    } else if (remote['is_uploading_completed'] == true && _uploading.remove(id)) {
      // only the end of OUR upload clears the ring: every file already on Telegram
      // says "upload completed", and that used to wipe a download's progress
      progress.remove(id);
    }
    fileTick.value++;
  }

  /// Stops a download (the ✕ on a file being downloaded).
  void cancelDownload(int fileId) {
    send({'@type': 'cancelDownloadFile', 'file_id': fileId, 'only_if_pending': false});
    progress.remove(fileId);
    for (final c in _waiting.remove(fileId) ?? <Completer<String?>>[]) {
      if (!c.isCompleted) c.complete(null);
    }
    fileTick.value++;
  }

  /// (downloaded bytes, total bytes) while a file moves, null otherwise.
  (int, int)? bytesOf(int? fileId) => fileId == null ? null : progress[fileId];

  /// 0..1 while downloading, null otherwise.
  double? progressOf(int? fileId) {
    final p = fileId == null ? null : progress[fileId];
    if (p == null || p.$2 <= 0) return p == null ? null : 0;
    return (p.$1 / p.$2).clamp(0.0, 1.0);
  }

  /// Downloads a Telegram file completely and returns its local path.
  Future<String?> download(int fileId, {int priority = 16}) async {
    final known = _done[fileId];
    if (known != null && File(known).existsSync()) return known;
    final waiter = Completer<String?>();
    _waiting.putIfAbsent(fileId, () => []).add(waiter);
    // the ring starts spinning right away (Telegram fills it in as the bytes come)
    progress[fileId] ??= (0, 0);
    fileTick.value++;
    final r = await query({'@type': 'downloadFile', 'file_id': fileId, 'priority': priority, 'offset': 0, 'limit': 0, 'synchronous': false});
    final local = r['local'] as Map?;
    if (local?['is_downloading_completed'] == true) {
      final path = local!['path'].toString();
      _done[fileId] = path;
      _waiting.remove(fileId);
      progress.remove(fileId);
      fileTick.value++;
      return path;
    }
    if (r['@type'] == 'error') {
      _waiting.remove(fileId);
      progress.remove(fileId);
      fileTick.value++;
      return null;
    }
    progress[fileId] = (((local?['downloaded_size'] as num?) ?? 0).toInt(), ((r['size'] as num?) ?? 0).toInt());
    fileTick.value++;
    return waiter.future.timeout(const Duration(minutes: 3), onTimeout: () => null);
  }

  /// What Telegram allows for one message right now (edit / delete for everyone / delete for me).
  Future<(bool, bool, bool)> messageProperties(int chatId, int messageId) async {
    final r = await query({'@type': 'getMessageProperties', 'chat_id': chatId, 'message_id': messageId});
    if (r['@type'] != 'messageProperties') return (false, false, true);
    return (r['can_be_edited'] == true, r['can_be_deleted_for_all_users'] == true, r['can_be_deleted_only_for_self'] == true);
  }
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
  DateTime _lastTyping = DateTime(2000);

  /// True while chats are still coming in after connecting.
  bool syncing = false;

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
    if (_listening) {
      svc.removeUpdateListener(_onUpdate);
      _listening = false;
    }
  }

  // ───────────── which chats come into Inzo ─────────────

  /// Chats opened from a link that aren't part of the inbox (shown until the app restarts).
  final _peek = <int>{};

  bool _wanted(int chatId) {
    final c = svc.chats[chatId];
    if (c == null) return false;
    // Telegram's own chat, where login codes arrive: never on a team member's phone, however it's asked for
    if ((store.team?.isMember ?? false) && (c['type'] as Map?)?['@type'] == 'chatTypePrivate' && ((c['type'] as Map)['user_id'] as num?)?.toInt() == 777000) return false;
    final s = store.settings;
    // Picked one by one (Settings › Telegram › Add chats) or opened from a link.
    if (s.tgPicked.contains(chatId) || _peek.contains(chatId)) return true;
    final type = c['type'] as Map<String, dynamic>;
    final t = type['@type'];
    bool ok;
    if (t == 'chatTypePrivate') {
      final uid = (type['user_id'] as num).toInt();
      final meId = (svc.me?['id'] as num?)?.toInt();
      ok = s.tgPv && uid != meId && uid != 777000 && !svc.isBot(uid);
    } else if (t == 'chatTypeBasicGroup' || t == 'chatTypeSupergroup') {
      // groups and channels only come in when picked one by one (above)
      ok = false;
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
    final type = c['type'] as Map?;
    final t = type?['@type'];
    conv.kind = t == 'chatTypePrivate' ? 'private' : (t == 'chatTypeSupergroup' && type?['is_channel'] == true ? 'channel' : 'group');
    if (svc.isSelfChat(chatId)) _markSaved(conv, cust);
    conv.unread = (c['unread_count'] as num?)?.toInt() ?? 0;
    conv.pinned = store.settings.tgPins.contains(chatId);
    final last = c['last_message'];
    if (last is Map<String, dynamic>) _add(conv, last, live: false, notify: false);
    return conv;
  }

  /// Full pass (after connecting or when the chat selection changes). Chats also
  /// appear one by one as Telegram sends them, see [_syncOne].
  void _scheduleSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(milliseconds: 300), () async {
      if (!svc.ready) return;
      // Real Telegram replaces the demo Telegram chats.
      store.conversations.removeWhere((c) => c.channel == Channel.tg && !c.id.startsWith('tg:'));
      syncing = true;
      final ids = svc.chats.keys.toList();
      for (var i = 0; i < ids.length; i++) {
        _syncOne(ids[i], notify: false);
        if (i % 30 == 29) {
          store.liveTick();
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
      }
      store.conversations.removeWhere((c) => c.channel == Channel.tg && c.id.startsWith('tg:') && !_wanted(int.parse(c.id.substring(3))));
      syncing = false;
      store.liveTick();
    });
  }

  Timer? _touchTimer;

  /// Redraw at most ~7 times a second while lots of updates arrive.
  void _touch() {
    _touchTimer ??= Timer(const Duration(milliseconds: 150), () {
      _touchTimer = null;
      store.liveTick();
    });
  }

  /// Adds or refreshes one chat the moment Telegram tells us about it.
  void _syncOne(int chatId, {bool notify = true}) {
    if (!svc.ready) return;
    store.conversations.removeWhere((c) => c.channel == Channel.tg && !c.id.startsWith('tg:'));
    final c = svc.chats[chatId];
    if (c == null) return;
    if (!_wanted(chatId)) {
      final had = store.conversations.length;
      store.conversations.removeWhere((x) => x.id == _convId(chatId));
      if (notify && had != store.conversations.length) _touch();
      return;
    }
    final conv = _conv(chatId);
    if (conv == null) return;
    final cust = store.customer(conv.customerId);
    final title = (c['title'] ?? '').toString();
    if (svc.isSelfChat(chatId)) {
      _markSaved(conv, cust);
    } else if (title.isNotEmpty && cust.name != title) {
      cust.name = title;
      cust.nameEn = title;
    }
    conv.unread = (c['unread_count'] as num?)?.toInt() ?? conv.unread;
    final last = c['last_message'];
    if (last is Map<String, dynamic>) _add(conv, last, live: false, notify: false);
    // the last thing there isn't something we show: the ones before it say where the chat stands
    if (conv.messages.isEmpty && last is Map && _filled.add(chatId)) {
      svc.query({'@type': 'getChatHistory', 'chat_id': chatId, 'from_message_id': 0, 'offset': 0, 'limit': 10, 'only_local': false}).then((r) {
        for (final x in (r['messages'] as List? ?? const []).whereType<Map<String, dynamic>>()) {
          _add(conv, x, live: false, notify: false);
        }
        _touch();
      }, onError: (_) {});
    }
    _presenceOf(chatId, cust);
    if (notify) _touch();
  }

  final _filled = <int>{};
  final _photoAsked = <int>{};

  final _photoQueue = <(int, void Function(String path))>[];
  int _photoActive = 0;

  /// Profile photo for a chat that is on screen (asked by the row as it is drawn),
  /// downloaded three at a time — never all chats at once.
  void ensurePhoto(Conversation c) {
    final chatId = _chatId(c);
    if (chatId == null) return;
    final cust = store.customer(c.customerId);
    if (cust.photoPath != null || cust.special == 'saved') return;
    final small = ((svc.chats[chatId]?['photo'] as Map?)?['small'] as Map?);
    final id = (small?['id'] as num?)?.toInt();
    if (id == null || _photoAsked.contains(id)) return;
    _photoAsked.add(id);
    _photoQueue.add((id, (p) => cust.photoPath = p));
    _pumpPhotos();
  }

  final _faces = <String, String>{};

  @override
  String? faceOf(String id) {
    final known = _faces[id];
    if (known != null) return known;
    final n = int.tryParse(id.substring(1));
    if (n == null || !svc.ready) return null;
    final owner = id.startsWith('u') ? svc.users[n] : svc.chats[n];
    final photo = owner?[id.startsWith('u') ? 'profile_photo' : 'photo'];
    final small = (photo as Map?)?['small'] as Map?;
    final here = _localOf(small);
    if (here != null) return _faces[id] = here;
    final file = (small?['id'] as num?)?.toInt();
    if (file != null && _photoAsked.add(file)) {
      _photoQueue.add((file, (p) => _faces[id] = p));
      _pumpPhotos();
    }
    return null;
  }

  // ───────────── who wrote it (26-12) ─────────────

  static String? _senderOf(Object? s) => s is! Map
      ? null
      : switch (s['@type']) {
          'messageSenderUser' => 'u${(s['user_id'] as num).toInt()}',
          'messageSenderChat' => 'c${(s['chat_id'] as num).toInt()}',
          _ => null,
        };

  /// Their (name, first name); null when Telegram hasn't told us about them yet.
  (String, String)? _named(String id) {
    final n = int.parse(id.substring(1));
    if (id.startsWith('c')) {
      final t = svc.chats[n]?['title']?.toString() ?? '';
      return t.isEmpty ? null : (t, t);
    }
    final u = svc.users[n];
    if (u == null) return null;
    final first = u['first_name']?.toString().trim() ?? '';
    final all = '$first ${u['last_name'] ?? ''}'.trim();
    if (all.isEmpty) return ('حساب حذف‌شده', 'حساب حذف‌شده');
    return (all, first.isEmpty ? all : first);
  }

  final _asking = <String, List<void Function()>>{};

  /// Asks Telegram who [id] is; [then] fills in what was waiting for the name.
  void _learn(String id, void Function() then) {
    final waiting = _asking[id];
    if (waiting != null) {
      waiting.add(then);
      return;
    }
    _asking[id] = [then];
    final n = int.parse(id.substring(1));
    svc.query(id.startsWith('u') ? {'@type': 'getUser', 'user_id': n} : {'@type': 'getChat', 'chat_id': n}).then((r) {
      if (r['@type'] == 'user') svc.users[n] ??= r;
      if (r['@type'] == 'chat') svc.chats[n] ??= r;
      final l = _asking.remove(id) ?? const [];
      if (_named(id) == null) return;
      for (final f in l) {
        f();
      }
      _touch();
    }, onError: (_) {
      _asking.remove(id);
    });
  }

  /// The name of where a message first came from (a forward, an answer to another chat).
  void _origin(Object? o, void Function(String name) put) {
    if (o is! Map) return;
    final sign = o['author_signature']?.toString() ?? '';
    final String id;
    switch (o['@type']) {
      case 'messageOriginHiddenUser':
        put(o['sender_name']?.toString() ?? '');
        return;
      case 'messageOriginUser':
        id = 'u${(o['sender_user_id'] as num).toInt()}';
      case 'messageOriginChat':
        id = 'c${(o['sender_chat_id'] as num).toInt()}';
      case 'messageOriginChannel':
        id = 'c${(o['chat_id'] as num).toInt()}';
      default:
        return;
    }
    void now() {
      final n = _named(id)?.$1;
      if (n != null) put(sign.isEmpty ? n : '$n ($sign)');
    }

    now();
    if (_named(id) == null) _learn(id, now);
  }

  /// A few words for a message from another chat, which only comes as its content.
  static String _words(Object? content) {
    if (content is! Map) return '';
    final cap = ((content['text'] ?? content['caption']) as Map?)?['text']?.toString().replaceAll('\n', ' ').trim() ?? '';
    if (cap.isNotEmpty) return cap;
    return switch (content['@type']) {
      'messagePhoto' => '📷 عکس',
      'messageVideo' || 'messageAnimation' => '🎬 ویدیو',
      'messageVideoNote' => '⏺ ویدیو مسیج',
      'messageVoiceNote' => '🎤 پیام صوتی',
      'messageAudio' => '🎵 ${(content['audio'] as Map?)?['title'] ?? ''}'.trim(),
      'messageDocument' => '📎 ${(content['document'] as Map?)?['file_name'] ?? ''}'.trim(),
      'messageSticker' => '${(content['sticker'] as Map?)?['emoji'] ?? ''} استیکر'.trim(),
      _ => 'پیام',
    };
  }

  final _quoteAsked = <String>{};

  @override
  void loadQuote(Conversation c, Message m) {
    final id = m.replyToId, ids = _ids(m);
    if (id == null || ids == null || !svc.ready || c.quoted.containsKey(id) || !_quoteAsked.add(id)) return;
    svc.query({'@type': 'getRepliedMessage', 'chat_id': ids.$1, 'message_id': ids.$2}).then((r) {
      if (r['@type'] == 'message') {
        c.quoted[id] = _toMessage(r, fetch: false);
      } else if (((r['code'] as num?) ?? 0) == 404 || (r['message']?.toString() ?? '').toLowerCase().contains('not found')) {
        c.quoted[id] = null; // deleted
      } else {
        // no connection…: asked again a little later
        Timer(const Duration(seconds: 20), () => _quoteAsked.remove(id));
        return;
      }
      _touch();
    }, onError: (_) {
      _quoteAsked.remove(id);
    });
  }

  void _pumpPhotos() {
    while (_photoActive < 3 && _photoQueue.isNotEmpty) {
      final (id, put) = _photoQueue.removeAt(0);
      _photoActive++;
      svc.download(id, priority: 1).then((path) {
        _photoActive--;
        if (path != null) {
          put(path);
          _touch();
        }
        _pumpPhotos();
      });
    }
  }

  /// Saved Messages: bookmark avatar and its own name, never your photo or "online".
  void _markSaved(Conversation conv, Customer cust) {
    conv.kind = 'saved';
    cust.special = 'saved';
    cust.name = 'پیام‌های ذخیره‌شده';
    cust.nameEn = 'Saved Messages';
    cust.online = false;
    cust.photoPath = null;
  }

  void _presenceOf(int chatId, Customer cust) {
    final type = svc.chats[chatId]?['type'] as Map?;
    if (type?['@type'] != 'chatTypePrivate' || cust.special == 'saved') return;
    final st = (svc.users[(type!['user_id'] as num).toInt()]?['status'] as Map?)?['@type'];
    cust.online = st == 'userStatusOnline';
  }

  void resync() => _scheduleSync();

  // ───────────── TDLib message → Inzo message ─────────────

  static String? _mini(Map? obj) => (obj?['minithumbnail'] as Map?)?['data']?.toString();

  /// Path of a TDLib file that is fully on the phone, or null.
  static String? _localOf(Map? file) {
    final local = file?['local'] as Map?;
    if (local?['is_downloading_completed'] != true) return null;
    final p = local?['path']?.toString() ?? '';
    if (p.isEmpty) return null;
    try {
      return File(p).existsSync() ? p : null;
    } catch (_) {
      return null;
    }
  }

  /// [fetch]: false for one that is only quoted (nothing is downloaded for it).
  Message? _toMessage(Map<String, dynamic> m, {bool fetch = true}) {
    final chatId = (m['chat_id'] as num).toInt();
    final chatType = svc.chats[chatId]?['type'] as Map?;
    final private = chatType?['@type'] == 'chatTypePrivate' || chatType?['@type'] == 'chatTypeSecret';
    final post = m['is_channel_post'] == true;
    final from = _senderOf(m['sender_id']);
    ({String fa, String en})? note;
    final id = (m['id'] as num).toInt();
    final content = m['content'] as Map<String, dynamic>? ?? {};
    MsgKind kind = MsgKind.text;
    String text = '';
    int? fileId;
    String? fileName;
    String? thumb;
    String? waveform;
    String? stickerFormat;
    int? stickerThumb;
    var service = false;
    var listened = true;
    var pw = 0, ph = 0, size = 0;
    int? thumbFile;
    Map? fileObj; // the message's main file (to know if it is already on the phone)
    Map? thumbObj;
    String? title, performer;
    var duration = 0;
    String caption() => (content['caption'] as Map?)?['text']?.toString() ?? '';
    switch (content['@type']) {
      case 'messageText':
        text = (content['text'] as Map?)?['text']?.toString() ?? '';
      case 'messagePhoto':
        kind = MsgKind.photo;
        text = caption();
        final sizes = ((content['photo'] as Map?)?['sizes'] as List?) ?? [];
        if (sizes.isNotEmpty) {
          final best = (sizes.length > 1 ? sizes[sizes.length - 2] : sizes.last) as Map;
          fileId = (best['photo'] as Map)['id'] as int?;
          fileObj = best['photo'] as Map?;
          final big = sizes.last as Map;
          size = (((best['photo'] as Map)['size'] as num?) ?? 0).toInt();
          pw = ((big['width'] as num?) ?? 0).toInt();
          ph = ((big['height'] as num?) ?? 0).toInt();
        }
        thumb = _mini(content['photo'] as Map?);
      case 'messageVoiceNote':
        kind = MsgKind.voice;
        final v = content['voice_note'] as Map?;
        fileId = (v?['voice'] as Map?)?['id'] as int?;
        fileObj = v?['voice'] as Map?;
        duration = (v?['duration'] as num?)?.toInt() ?? 0;
        waveform = v?['waveform']?.toString();
        listened = content['is_listened'] == true;
        text = caption();
      case 'messageVideoNote':
        kind = MsgKind.videoNote;
        final v = content['video_note'] as Map?;
        fileId = (v?['video'] as Map?)?['id'] as int?;
        fileObj = v?['video'] as Map?;
        duration = (v?['duration'] as num?)?.toInt() ?? 0;
        thumb = _mini(v);
        listened = content['is_viewed'] == true;
      case 'messageVideo':
      case 'messageAnimation':
        kind = MsgKind.video;
        final key = content['@type'] == 'messageVideo' ? 'video' : 'animation';
        final v = content[key] as Map?;
        fileId = (v?[key] as Map?)?['id'] as int?;
        fileObj = v?[key] as Map?;
        duration = (v?['duration'] as num?)?.toInt() ?? 0;
        fileName = v?['file_name']?.toString();
        thumb = _mini(v);
        pw = ((v?['width'] as num?) ?? 0).toInt();
        ph = ((v?['height'] as num?) ?? 0).toInt();
        size = (((v?[key] as Map?)?['size'] as num?) ?? 0).toInt();
        thumbFile = (((v?['thumbnail'] as Map?)?['file'] as Map?)?['id'] as num?)?.toInt();
        thumbObj = (v?['thumbnail'] as Map?)?['file'] as Map?;
        text = caption();
      case 'messageAudio':
        kind = MsgKind.audio;
        final a = content['audio'] as Map?;
        fileId = (a?['audio'] as Map?)?['id'] as int?;
        fileObj = a?['audio'] as Map?;
        size = (((a?['audio'] as Map?)?['size'] as num?) ?? 0).toInt();
        duration = (a?['duration'] as num?)?.toInt() ?? 0;
        fileName = a?['file_name']?.toString() ?? 'music.mp3';
        title = (a?['title']?.toString() ?? '').isEmpty ? fileName.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '') : a!['title'].toString();
        performer = a?['performer']?.toString() ?? '';
        thumbFile = (((a?['album_cover_thumbnail'] as Map?)?['file'] as Map?)?['id'] as num?)?.toInt();
        thumbObj = (a?['album_cover_thumbnail'] as Map?)?['file'] as Map?;
        thumb = _mini(a);
        text = caption();
      case 'messageDocument':
        kind = MsgKind.file;
        final v = content['document'] as Map?;
        fileId = (v?['document'] as Map?)?['id'] as int?;
        fileObj = v?['document'] as Map?;
        size = (((v?['document'] as Map?)?['size'] as num?) ?? 0).toInt();
        fileName = v?['file_name']?.toString() ?? 'file';
        text = caption();
      case 'messageSticker':
        kind = MsgKind.sticker;
        final st = content['sticker'] as Map?;
        text = st?['emoji']?.toString() ?? '🙂';
        final fmt = (st?['format'] as Map?)?['@type'];
        stickerFormat = fmt == 'stickerFormatTgs' ? 'tgs' : (fmt == 'stickerFormatWebm' ? 'webm' : 'webp');
        fileId = (st?['sticker'] as Map?)?['id'] as int?;
        fileObj = st?['sticker'] as Map?;
        stickerThumb = ((st?['thumbnail'] as Map?)?['file'] as Map?)?['id'] as int?;
      case 'messageContact':
        final ct = content['contact'] as Map?;
        text = '👤 ${ct?['first_name'] ?? ''} ${ct?['phone_number'] ?? ''}'.trim();
      case 'messageLocation':
        text = '📍 موقعیت مکانی';
      case 'messageAnimatedEmoji':
        kind = MsgKind.sticker;
        final ae = content['animated_emoji'] as Map?;
        text = content['emoji']?.toString() ?? '🙂';
        final st = ae?['sticker'] as Map?;
        if (st != null) {
          final fmt = (st['format'] as Map?)?['@type'];
          stickerFormat = fmt == 'stickerFormatTgs' ? 'tgs' : (fmt == 'stickerFormatWebm' ? 'webm' : 'webp');
          fileId = (st['sticker'] as Map?)?['id'] as int?;
          stickerThumb = ((st['thumbnail'] as Map?)?['file'] as Map?)?['id'] as int?;
        } else {
          kind = MsgKind.text;
        }
      case 'messageStory':
        text = '📖 استوری';
      case 'messageDice':
        text = content['emoji']?.toString() ?? '🎲';
      case 'messagePoll':
        text = '📊 ${((content['poll'] as Map?)?['question'] as Map?)?['text'] ?? 'نظرسنجی'}';
      case 'messageCall':
        text = '📞 تماس';
      case 'messageVenue':
        text = '📍 ${(content['venue'] as Map?)?['title'] ?? 'مکان'}';
      case 'messageGame':
        text = '🎮 بازی';
      case 'messageInvoice':
        text = '🧾 صورتحساب';
      case 'messageContactRegistered' when private:
        text = 'به تلگرام پیوست';
        service = true;
      case 'messagePinMessage' when private:
        text = 'یه پیام رو پین کرد';
        service = true;
      case 'messageExpiredPhoto':
        text = '⌛️ عکس منقضی شده';
      case 'messageExpiredVideo':
      case 'messageExpiredVideoNote':
        text = '⌛️ ویدیو منقضی شده';
      case 'messageExpiredVoiceNote':
        text = '⌛️ پیام صوتی منقضی شده';
      case 'messagePaidMedia':
        text = '⭐️ ${caption().isEmpty ? 'عکس یا ویدیوی پولی؛ توی تلگرام ببین' : caption()}';
      case 'messageChecklist':
        text = '☑️ ${((content['list'] as Map?)?['title'] as Map?)?['text'] ?? 'چک‌لیست'}';
      case 'messageGift':
      case 'messageUpgradedGift':
      case 'messageGiftedPremium':
      case 'messageGiftedStars':
        text = '🎁 هدیه؛ توی تلگرام ببین';
      case 'messageGiveaway':
      case 'messageGiveawayWinners':
        text = '🎁 قرعه‌کشی؛ توی تلگرام ببین';
      case 'messageUnsupported':
        text = 'این پیام فقط توی تلگرام دیده می‌شه';
      default:
        // what happened in the group, in its own words; what we don't know isn't shown
        note = _noteOf(m, content, from, post);
        if (note == null) return null;
        text = note.fa;
        service = true;
    }
    if (m['scheduling_state'] != null) return null; // shown by Telegram when it is actually sent
    final outgoing = m['is_outgoing'] == true;
    String? replyTo;
    final r = m['reply_to'];
    String? piece, otherBody;
    if (r is Map && r['@type'] == 'messageReplyToMessage') {
      final rid = (r['message_id'] as num?)?.toInt() ?? 0;
      final rchat = (r['chat_id'] as num?)?.toInt() ?? 0;
      // one of ours sent a moment ago is still under its own name here
      if (rid != 0 && (rchat == 0 || rchat == chatId) && r['origin'] == null) replyTo = _localByTemp[rid] ?? _msgId(chatId, rid);
      final q = r['quote'];
      if (q is Map && (q['is_manual'] == true || replyTo == null)) piece = (q['text'] as Map?)?['text']?.toString();
      // a message of another chat: its words come with it
      if (replyTo == null && r['origin'] != null) otherBody = _words(r['content']);
    }
    final storyReply = r is Map && r['@type'] == 'messageReplyToStory';
    var status = 2;
    if (outgoing) {
      final st = (m['sending_state'] as Map?)?['@type'];
      if (st == 'messageSendingStatePending') {
        status = 0;
      } else if (st == 'messageSendingStateFailed') {
        status = -1;
      } else {
        final read = (svc.chats[chatId]?['last_read_outbox_message_id'] as num?)?.toInt() ?? 0;
        status = id <= read ? 2 : 1;
      }
    }
    final msg = Message(
      id: _msgId(chatId, id),
      sender: outgoing ? Sender.me : Sender.customer,
      kind: kind,
      text: text,
      textEn: note?.en,
      at: DateTime.fromMillisecondsSinceEpoch(((m['date'] as num?)?.toInt() ?? 0) * 1000),
      replyToId: replyTo,
      edited: ((m['edit_date'] as num?)?.toInt() ?? 0) != 0,
      status: status,
      fileId: fileId,
      fileName: fileName,
      duration: duration,
      thumb: thumb,
      canDeleteAll: m['can_be_deleted_for_all_users'] == true,
      canDeleteSelf: m['can_be_deleted_only_for_self'] != false,
      canEdit: m['can_be_edited'] == true,
    )
      ..waveform = waveform
      ..stickerFormat = stickerFormat
      ..thumbFileId = stickerThumb
      ..albumId = (m['media_album_id']?.toString() ?? '0') == '0' ? null : 'tg${m['media_album_id']}'
      ..storyReply = storyReply
      ..listened = listened
      ..service = service
      ..wholeNote = note != null
      ..quotePart = (piece ?? '').trim().isEmpty ? null : piece
      ..quoteBody = otherBody
      ..width = pw
      ..height = ph
      ..size = size
      ..title = title
      ..performer = performer
      ..reaction = _reactionOf(m['interaction_info'])
      ..ents = MsgEnt.fromTd(content['@type'] == 'messageText' ? content['text'] : content['caption'])
      ..preview = _previewOf(content)
      ..topic = _topicOf(m);
    _readMarkup(msg, m['reply_markup']);
    final sign = m['author_signature']?.toString() ?? '';
    if (sign.isNotEmpty) msg.sign = sign;
    // who wrote it: only where more than one person writes
    if (!private && !post && !outgoing && from != null) {
      msg.fromId = from;
      void name() {
        final n = _named(from);
        if (n == null) return;
        msg.fromName = n.$1;
        msg.fromFirst = n.$2;
      }

      name();
      if (msg.fromName == null) _learn(from, name);
    }
    if (otherBody != null) _origin((r as Map)['origin'], (n) => msg.quoteName = n);
    if (m['forward_info'] case final Map f) _origin(f['origin'], (n) => msg.forwarded = n);
    if (note != null) {
      // names Telegram hadn't told us yet: the sentence is made again when they come
      for (final id in _notePeople(content, from)) {
        if (_named(id) == null) {
          _learn(id, () {
            final again = _noteOf(m, content, from, post);
            if (again != null) {
              msg.text = again.fa;
              msg.textEn = again.en;
            }
          });
        }
      }
    }
    // Already downloaded earlier (Telegram keeps the file): use it right away —
    // no download button again after reopening the app.
    final have = _localOf(fileObj);
    if (have != null) {
      msg.localPath = have;
      if (kind == MsgKind.voice && store.openChatId == _convId(chatId)) VoiceEngine.I.prepare(have);
    }
    final haveThumb = _localOf(thumbObj);
    if (haveThumb != null) msg.thumbPath = haveThumb;
    if (!fetch) return msg;
    // Media downloads by itself only in the chat you have open (like Telegram), never for the whole list.
    final open = store.openChatId == _convId(chatId);
    if (open && kind == MsgKind.sticker && stickerFormat == 'webm' && stickerThumb != null) {
      svc.download(stickerThumb, priority: 6).then((p) {
        if (p != null) {
          msg.localPath = p;
          _touch();
        }
      });
    } else if (open && (kind == MsgKind.photo || kind == MsgKind.sticker) && fileId != null && msg.localPath == null && store.settings.autoPhotos && _netOk) {
      _fetch(msg);
    }
    if (open && (kind == MsgKind.voice || kind == MsgKind.videoNote) && fileId != null && msg.localPath == null && store.settings.autoVoice && _netOk) _fetch(msg);
    // Settings › Data › auto-download: videos, files and music up to a size
    final st = store.settings;
    final wanted = (kind == MsgKind.video && st.autoVideo) || (kind == MsgKind.file && st.autoFiles) || (kind == MsgKind.audio && st.autoMusic);
    if (open && wanted && fileId != null && msg.localPath == null && _netOk && size > 0 && size <= st.autoMaxMb * 1024 * 1024) _fetch(msg);
    if (open && thumbFile != null && (kind == MsgKind.video || kind == MsgKind.audio)) {
      svc.download(thumbFile, priority: 5).then((p) {
        if (p != null) {
          msg.thumbPath = p;
          _touch();
        }
      });
    }
    return msg;
  }

  ({String fa, String en})? _noteOf(Map m, Map content, String? from, bool post) => tgNote(
        content,
        who: from == null ? '' : (_named(from)?.$1 ?? 'یه نفر'),
        me: m['is_outgoing'] == true && !post,
        user: (id) => id == (svc.me?['id'] as num?)?.toInt() ? 'شما' : (_named('u$id')?.$1 ?? 'یه نفر'),
        fromUser: from != null && from.startsWith('u') ? int.parse(from.substring(1)) : 0,
        channel: post,
      );

  static Iterable<String> _notePeople(Map content, String? from) => {
        if (from != null) from,
        for (final k in ['member_user_ids', 'user_ids'])
          for (final x in (content[k] as List?) ?? const <Object?>[])
            if (x is num) 'u${x.toInt()}',
        if (content['user_id'] is num) 'u${(content['user_id'] as num).toInt()}',
      };

  /// Auto-download allowed on this connection (Wi-Fi, or mobile data when allowed).
  bool get _netOk => store.settings.autoOnMobile || NetType.wifi;

  Future<void> _fetch(Message msg) async {
    final id = msg.fileId;
    if (id == null) return;
    final path = await svc.download(id, priority: msg.kind == MsgKind.photo ? 8 : 4);
    if (path != null) {
      msg.localPath = path;
      if (msg.kind == MsgKind.voice) VoiceEngine.I.prepare(path); // ready before you tap play
      _touch();
    }
  }

  /// Asks Telegram what is allowed for this message (edit / delete for both / delete for me).
  Future<void> refreshPermissions(Message m) async {
    final x = _ids(m);
    if (x == null || !svc.ready) return;
    try {
      final p = await svc.messageProperties(x.$1, x.$2).timeout(const Duration(seconds: 2));
      m.canEdit = p.$1;
      m.canDeleteAll = p.$2;
      m.canDeleteSelf = p.$3;
    } catch (_) {}
  }

  /// Downloads a message's media (voice, video, file) and returns the local path.
  /// You played a voice / video message: tell Telegram (the sender's dot goes away) — not in ghost mode.
  void markListened(Message m) {
    m.listened = true;
    final x = _ids(m);
    if (x == null || !svc.ready || store.settings.ghostTg || m.mine) return;
    svc.send({'@type': 'openMessageContent', 'chat_id': x.$1, 'message_id': x.$2});
  }

  /// First emoji reaction on a message (theirs or yours), like the badge Telegram shows.
  static String? _reactionOf(dynamic info) {
    final list = ((info as Map?)?['reactions'] as Map?)?['reactions'] as List?;
    if (list == null || list.isEmpty) return null;
    for (final x in list) {
      final t = (x as Map)['type'] as Map?;
      if (t?['@type'] == 'reactionTypeEmoji') return t!['emoji']?.toString();
    }
    return null;
  }

  /// If an upload never starts (blocked network / missing proxy), say so instead of waiting forever.
  void _watchUpload(Message m) {
    Timer(const Duration(seconds: 40), () {
      if (m.status != 0) return;
      final p = svc.progressOf(m.fileId);
      if (p == null || p == 0) {
        m.status = -1;
        m.error = 'UPLOAD_STALLED — آپلود شروع نشد. اتصال اینترنت یا پراکسی (تنظیمات › پراکسی) رو چک کن و دوباره بفرست.';
        _touch();
      }
    });
  }

  static int? _fileIdOfContent(Map? content) {
    if (content == null) return null;
    int? id(Map? f) => (f?['id'] as num?)?.toInt();
    switch (content['@type']) {
      case 'messagePhoto':
        final sizes = ((content['photo'] as Map?)?['sizes'] as List?) ?? [];
        return sizes.isEmpty ? null : id((sizes.last as Map)['photo'] as Map?);
      case 'messageVideo':
        return id((content['video'] as Map?)?['video'] as Map?);
      case 'messageVoiceNote':
        return id((content['voice_note'] as Map?)?['voice'] as Map?);
      case 'messageVideoNote':
        return id((content['video_note'] as Map?)?['video'] as Map?);
      case 'messageDocument':
        return id((content['document'] as Map?)?['document'] as Map?);
    }
    return null;
  }

  // ───────────── contacts ─────────────

  /// Your Telegram contacts: (user id, name, has a private chat already).
  Future<List<(int, String)>> contacts() async {
    final r = await svc.query({'@type': 'getContacts'});
    final ids = ((r['user_ids'] as List?) ?? []).map((e) => (e as num).toInt()).toList();
    final out = <(int, String)>[];
    for (final id in ids) {
      var u = svc.users[id];
      u ??= await svc.query({'@type': 'getUser', 'user_id': id});
      var name = '${u['first_name'] ?? ''} ${u['last_name'] ?? ''}'.trim();
      // saved without a name: their chat's title, then @username, and the number only as a last resort
      if (name.isEmpty) name = (svc.chats[id]?['title'] ?? '').toString().trim();
      if (name.isEmpty) {
        final un = ((u['usernames'] as Map?)?['active_usernames'] as List?)?.firstOrNull;
        if (un != null) name = '@$un';
      }
      if (name.isEmpty) {
        final ph = '${u['phone_number'] ?? ''}';
        name = ph.isEmpty ? 'Telegram' : '+$ph';
      }
      out.add((id, name));
    }
    out.sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
    return out;
  }

  /// Phone contacts → which of them are on Telegram (only with your permission).
  Future<int> importPhoneContacts(List<(String, String, String)> people) async {
    if (people.isEmpty) return 0;
    final r = await svc.query({
      '@type': 'importContacts',
      'contacts': [for (final p in people) {'@type': 'contact', 'phone_number': p.$1, 'first_name': p.$2, 'last_name': p.$3, 'vcard': '', 'user_id': 0}],
    });
    return ((r['user_ids'] as List?) ?? []).where((e) => (e as num) != 0).length;
  }

  /// Opens any Telegram chat inside Inzo (from a link or a mention), even one that
  /// isn't part of the inbox. Returns its Inzo conversation id.
  Future<String?> openAnyChat(int chatId) async {
    if (!svc.chats.containsKey(chatId)) {
      final r = await svc.query({'@type': 'getChat', 'chat_id': chatId});
      if (r['@type'] != 'chat') return null;
      svc.chats[chatId] = r;
    }
    if (!_wanted(chatId)) {
      _peek.add(chatId);
      store.peekIds.add(_convId(chatId));
    }
    final conv = _conv(chatId);
    _touch();
    return conv?.id;
  }

  /// A chat opened from a link becomes a normal inbox chat.
  void keepChat(Conversation c) {
    final id = _chatId(c);
    if (id == null) return;
    _peek.remove(id);
    store.peekIds.remove(c.id);
    store.updateSettings((x) {
      if (!x.tgPicked.contains(id)) x.tgPicked.add(id);
    });
  }

  /// t.me/username → chat id (null if there is no such public chat).
  Future<int?> resolveUsername(String username) async {
    final r = await svc.query({'@type': 'searchPublicChat', 'username': username});
    if (r['@type'] != 'chat') return null;
    final id = (r['id'] as num).toInt();
    svc.chats[id] ??= Map<String, dynamic>.from(r);
    return id;
  }

  /// Invite link (t.me/+…, t.me/joinchat/…): (chat id if already a member, title, members, is channel).
  Future<(int, String, int, bool)?> checkInvite(String link) async {
    final r = await svc.query({'@type': 'checkChatInviteLink', 'invite_link': link});
    if (r['@type'] != 'chatInviteLinkInfo') return null;
    final type = r['type'] as Map?;
    final channel = type?['@type'] == 'inviteLinkChatTypeChannel' || type?['is_channel'] == true;
    return (((r['chat_id'] as num?) ?? 0).toInt(), (r['title'] ?? '').toString(), ((r['member_count'] as num?) ?? 0).toInt(), channel);
  }

  Future<int?> joinInvite(String link) async {
    final r = await svc.query({'@type': 'joinChatByInviteLink', 'invite_link': link});
    if (r['@type'] != 'chat') return null;
    final id = (r['id'] as num).toInt();
    svc.chats[id] ??= Map<String, dynamic>.from(r);
    return id;
  }

  /// Every chat Telegram knows about, for the "add chats" picker: (id, title, kind).
  /// kind: saved | private | bot | group | channel
  List<(int, String, String)> allChats() {
    final meId = (svc.me?['id'] as num?)?.toInt();
    final out = <(int, String, String, int)>[];
    for (final e in svc.chats.entries) {
      final c = e.value;
      final type = c['type'] as Map?;
      final t = type?['@type'];
      String kind;
      if (t == 'chatTypePrivate') {
        final uid = (type!['user_id'] as num).toInt();
        if (uid == 777000) continue;
        kind = uid == meId ? 'saved' : (svc.isBot(uid) ? 'bot' : 'private');
      } else if (t == 'chatTypeSupergroup' && type?['is_channel'] == true) {
        kind = 'channel';
      } else if (t == 'chatTypeBasicGroup' || t == 'chatTypeSupergroup') {
        kind = 'group';
      } else {
        continue;
      }
      final last = ((c['last_message'] as Map?)?['date'] as num?)?.toInt() ?? 0;
      out.add((e.key, kind == 'saved' ? 'Saved Messages' : (c['title'] ?? '').toString(), kind, last));
    }
    out.sort((a, b) {
      if (a.$3 == 'saved') return -1;
      if (b.$3 == 'saved') return 1;
      return b.$4.compareTo(a.$4);
    });
    return [for (final x in out) (x.$1, x.$2, x.$3)];
  }

  /// Whether a chat would come into Inzo by the kind/folder rules alone (without picking).
  bool wantedByKind(int chatId) {
    if (store.settings.tgPicked.contains(chatId)) {
      store.settings.tgPicked.remove(chatId);
      final r = _wanted(chatId);
      store.settings.tgPicked.add(chatId);
      return r && !_peek.contains(chatId);
    }
    return _wanted(chatId) && !_peek.contains(chatId);
  }

  /// Opens (or creates) the private chat with a user and returns its Inzo conversation id.
  Future<String?> openChatWith(int userId) async {
    final r = await svc.query({'@type': 'createPrivateChat', 'user_id': userId, 'force': false});
    final id = (r['id'] as num?)?.toInt();
    if (id == null) return null;
    svc.chats[id] ??= r;
    final conv = _conv(id);
    _touch();
    return conv?.id;
  }

  // ───────────── stories: views and reactions ─────────────

  /// Your active stories: (story id, date, view count, reaction count).
  Future<List<(int, DateTime, int, int)>> myStories() async {
    final meId = (svc.me?['id'] as num?)?.toInt();
    if (meId == null) return [];
    final r = await svc.query({'@type': 'getChatActiveStories', 'chat_id': meId});
    final out = <(int, DateTime, int, int)>[];
    for (final s in ((r['stories'] as List?) ?? [])) {
      final sid = ((s as Map)['story_id'] as num).toInt();
      final full = await svc.query({'@type': 'getStory', 'story_poster_chat_id': meId, 'story_id': sid, 'only_local': false});
      final info = full['interaction_info'] as Map?;
      out.add((
        sid,
        DateTime.fromMillisecondsSinceEpoch(((s['date'] as num?) ?? 0).toInt() * 1000),
        ((info?['view_count'] as num?) ?? 0).toInt(),
        ((info?['reaction_count'] as num?) ?? 0).toInt(),
      ));
    }
    return out;
  }

  /// Who viewed a story and their reaction: (name, reaction emoji or null).
  Future<List<(String, String?)>> storyViewers(int storyId) async {
    final r = await svc.query({
      '@type': 'getStoryInteractions',
      'story_id': storyId,
      'query': '',
      'only_contacts': false,
      'prefer_forwards': false,
      'prefer_with_reaction': true,
      'offset': '',
      'limit': 100,
    });
    final out = <(String, String?)>[];
    for (final it in ((r['interactions'] as List?) ?? [])) {
      final actor = (it as Map)['actor_id'] as Map?;
      final uid = (actor?['user_id'] as num?)?.toInt();
      final u = uid == null ? null : (svc.users[uid] ?? await svc.query({'@type': 'getUser', 'user_id': uid}));
      final name = '${u?['first_name'] ?? ''} ${u?['last_name'] ?? ''}'.trim();
      final rt = ((it['type'] as Map?)?['chosen_reaction_type'] as Map?);
      out.add((name.isEmpty ? '—' : name, rt?['@type'] == 'reactionTypeEmoji' ? rt!['emoji']?.toString() : null));
    }
    return out;
  }

  bool get isPremium => svc.me?['is_premium'] == true;

  Future<String?> mediaPath(Message m) async {
    if (m.localPath != null && File(m.localPath!).existsSync()) return m.localPath;
    final id = m.fileId;
    if (id == null) return null;
    final p = await svc.download(id);
    if (p != null) m.localPath = p;
    return p;
  }

  void _add(Conversation conv, Map<String, dynamic> m, {required bool live, bool notify = true}) {
    final msg = _toMessage(m);
    if (msg == null || conv.byId(msg.id) != null) return;
    final temp = (m['id'] as num).toInt();
    if (_localByTemp.containsKey(temp)) return; // our own message, already shown
    if (live && msg.sender == Sender.me) {
      // Sent from Inzo a moment ago? Link it instead of showing it twice.
      for (final x in conv.messages.reversed.take(10)) {
        // yours or the assistant's (welcome, auto-reply): the same message coming back
        if ((x.sender == Sender.me || x.sender == Sender.bot) && !x.id.startsWith('tg:') && !_tgByLocal.containsKey(x.id) && (x.text == msg.text || x.kind != MsgKind.text)) {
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
      if (notify) store.liveTick();
    }
  }

  Message? _local(int chatId, int msgId) {
    final conv = _conv(chatId, create: false);
    if (conv == null) return null;
    final localId = _localByTemp[msgId];
    return conv.byId(localId ?? _msgId(chatId, msgId));
  }

  // ───────────── updates from Telegram ─────────────

  void _onUpdate(Map<String, dynamic> e) {
    switch (e['@type']) {
      case 'updateAuthorizationState':
        if ((e['authorization_state'] as Map)['@type'] == 'authorizationStateReady') _scheduleSync();
      case 'updateNewChat':
        _syncOne(((e['chat'] as Map)['id'] as num).toInt());
      case 'updateChatPosition':
      case 'updateChatLastMessage':
      case 'updateChatPhoto':
      case 'updateChatTitle':
        _syncOne((e['chat_id'] as num).toInt());
      case 'updateChatFolders':
        if (svc.ready) _scheduleSync();
      case 'updateNewMessage':
        final m = e['message'] as Map<String, dynamic>;
        final conv = _conv((m['chat_id'] as num).toInt());
        if (conv != null) _add(conv, m, live: true);
      case 'updateMessageSendSucceeded':
        final old = (e['old_message_id'] as num).toInt();
        final local = _localByTemp.remove(old);
        final m = e['message'] as Map<String, dynamic>;
        final chatId = (m['chat_id'] as num).toInt();
        final newId = (m['id'] as num).toInt();
        if (local != null) {
          _tgByLocal[local] = (chatId, newId);
          _localByTemp[newId] = local;
          final msg = _conv(chatId, create: false)?.byId(local);
          if (msg != null) {
            msg.status = 1;
            msg.canDeleteAll = m['can_be_deleted_for_all_users'] == true;
            msg.canEdit = m['can_be_edited'] == true;
            store.liveTick();
          }
        }
      case 'updateMessageSendFailed':
        final m = e['message'] as Map<String, dynamic>;
        final msg = _local((m['chat_id'] as num).toInt(), (e['old_message_id'] as num).toInt());
        if (msg != null) {
          msg.status = -1;
          msg.error = ((e['error'] as Map?)?['message'] ?? e['error_message'] ?? 'UNKNOWN').toString();
          store.liveTick();
        }
      case 'updateChatReadOutbox':
        final chatId = (e['chat_id'] as num).toInt();
        final upTo = (e['last_read_outbox_message_id'] as num).toInt();
        final conv = _conv(chatId, create: false);
        if (conv == null) break;
        for (final m in conv.messages) {
          if (m.sender != Sender.me || m.status != 1) continue;
          final ids = _ids(m);
          if (ids != null && ids.$2 <= upTo) m.status = 2;
        }
        store.liveTick();
      case 'updateChatReadInbox':
        final conv = _conv((e['chat_id'] as num).toInt(), create: false);
        if (conv != null) {
          conv.unread = (e['unread_count'] as num?)?.toInt() ?? 0;
          store.liveTick();
        }
      case 'updateDeleteMessages':
        if (e['is_permanent'] != true) break;
        final chatId = (e['chat_id'] as num).toInt();
        final conv = _conv(chatId, create: false);
        if (conv == null) break;
        final ids = (e['message_ids'] as List).map((x) => (x as num).toInt()).toSet();
        conv.messages.removeWhere((m) {
          final x = _ids(m);
          return x != null && ids.contains(x.$2);
        });
        store.liveTick();
      case 'updateMessageContentOpened':
        final om = _local((e['chat_id'] as num).toInt(), (e['message_id'] as num).toInt());
        if (om != null) {
          om.listened = true;
          _touch();
        }
      case 'updateMessageInteractionInfo':
        final rmsg = _local((e['chat_id'] as num).toInt(), (e['message_id'] as num).toInt());
        if (rmsg != null) {
          rmsg.reaction = _reactionOf(e['interaction_info']);
          _touch();
        }
      case 'updateMessageEdited':
        // a bot changed its buttons (e.g. after you pressed one)
        final emsg = _local((e['chat_id'] as num).toInt(), (e['message_id'] as num).toInt());
        if (emsg != null) {
          emsg.buttons = null;
          _readMarkup(emsg, e['reply_markup']);
          store.liveTick();
        }
      case 'updateMessageContent':
        final chatId = (e['chat_id'] as num).toInt();
        final msg = _local(chatId, (e['message_id'] as num).toInt());
        final nc = e['new_content'] as Map?;
        if (msg != null && nc?['@type'] == 'messageText') {
          final nt = (nc!['text'] as Map?)?['text']?.toString() ?? msg.text;
          // D3: a link preview that just loaded isn't an edit (only a changed text is)
          final same = nt == msg.text;
          msg.text = nt;
          msg.ents = MsgEnt.fromTd(nc['text']);
          msg.preview = _previewOf(nc);
          if (!same) msg.edited = true;
          store.liveTick();
        } else if (msg != null && nc?['caption'] is Map && const {MsgKind.photo, MsgKind.video, MsgKind.file, MsgKind.audio, MsgKind.voice}.contains(msg.kind)) {
          // the words under a photo, a video or a file
          final nt = (nc!['caption'] as Map)['text']?.toString() ?? '';
          if (nt != msg.caption) {
            msg.text = nt;
            msg.ents = MsgEnt.fromTd(nc['caption']);
            msg.edited = true;
            store.liveTick();
          }
        }
      case 'updateUserStatus':
        final uid = (e['user_id'] as num).toInt();
        final conv = _conv(uid, create: false); // private chat id == user id
        if (conv != null) {
          store.customer(conv.customerId).online = (e['status'] as Map?)?['@type'] == 'userStatusOnline';
          _touch();
        }
      case 'updateChatAction':
        final chatId = (e['chat_id'] as num).toInt();
        final conv = _conv(chatId, create: false);
        if (conv == null) break;
        final typing = (e['action'] as Map?)?['@type'] == 'chatActionTyping' || (e['action'] as Map?)?['@type'] == 'chatActionRecordingVoiceNote';
        _typingTimers[chatId]?.cancel();
        store.setTyping(conv, typing);
        if (typing) _typingTimers[chatId] = Timer(const Duration(seconds: 6), () => store.setTyping(conv, false));
      default:
        break;
    }
  }

  // ───────────── buttons and topics ─────────────

  /// The forum topic of a message (TDLib: message_thread_id / topic_id).
  /// D3 (20-12): Telegram's own link preview of a text message (TDLib «link_preview»,
  /// older «web_page»): site name, title, description.
  static ({String url, String site, String title, String desc})? _previewOf(Map content) {
    if (content['@type'] != 'messageText') return null;
    final p = (content['link_preview'] ?? content['web_page']) as Map?;
    if (p == null) return null;
    String txt(Object? v) => v is Map ? (v['text']?.toString() ?? '') : (v?.toString() ?? '');
    final site = txt(p['site_name']).trim();
    final title = txt(p['title']).trim();
    final desc = txt(p['description']).trim();
    if (site.isEmpty && title.isEmpty && desc.isEmpty) return null;
    return (url: (p['url'] ?? p['display_url'] ?? '').toString(), site: site, title: title, desc: desc);
  }

  static int? _topicOf(Map m) {
    final t = m['topic_id'];
    if (t is Map) {
      final id = (t['forum_topic_id'] as num?)?.toInt();
      if (id != null) return id;
    }
    if (m['is_topic_message'] == true) return (m['message_thread_id'] as num?)?.toInt();
    return null;
  }

  /// Bot buttons: inline (under the message) and reply keyboards.
  static void _readMarkup(Message msg, Object? rm) {
    if (rm is! Map) return;
    final t = rm['@type'];
    if (t == 'replyMarkupInlineKeyboard') {
      final rows = <List<MsgButton>>[];
      for (final r in (rm['rows'] as List? ?? const [])) {
        final row = <MsgButton>[];
        for (final b in (r as List? ?? const []).whereType<Map>()) {
          final ty = b['type'] as Map?;
          final text = b['text']?.toString() ?? '';
          row.add(switch (ty?['@type']) {
            'inlineKeyboardButtonTypeCallback' => MsgButton(text, 'callback', ty?['data']?.toString()),
            'inlineKeyboardButtonTypeUrl' => MsgButton(text, 'url', ty?['url']?.toString()),
            'inlineKeyboardButtonTypeLoginUrl' => MsgButton(text, 'url', ty?['url']?.toString()),
            'inlineKeyboardButtonTypeWebApp' => MsgButton(text, 'url', ty?['url']?.toString()),
            _ => MsgButton(text, 'other'),
          });
        }
        if (row.isNotEmpty) rows.add(row);
      }
      msg.buttons = rows.isEmpty ? null : rows;
      msg.keyboard = false;
    } else if (t == 'replyMarkupShowKeyboard') {
      final rows = <List<MsgButton>>[];
      for (final r in (rm['rows'] as List? ?? const [])) {
        final row = [for (final b in (r as List? ?? const []).whereType<Map>()) MsgButton(b['text']?.toString() ?? '', 'text')];
        if (row.isNotEmpty) rows.add(row);
      }
      msg.buttons = rows.isEmpty ? null : rows;
      msg.keyboard = true;
    }
  }

  /// Where a message goes in a group with topics: the topic of the message it answers,
  /// else the topic open in Inzo (null = General / no topics).
  int? _topicFor(Conversation c, Message m) {
    if (c.topics == null) return null;
    if (m.replyToId != null) {
      for (final x in c.messages) {
        if (x.id == m.replyToId && x.topic != null) return x.topic;
      }
    }
    final t = c.topic;
    return t == null || t == 0 || c.topics![t] == 'General' ? null : t;
  }

  /// A group's topics (Telegram forum), loaded when its chat opens.
  @override
  Future<void> loadTopics(Conversation c) async {
    final id = _chatId(c);
    if (id == null || c.isPrivate) return;
    try {
      final r = await svc.query({'@type': 'getForumTopics', 'chat_id': id, 'query': '', 'offset_date': 0, 'offset_message_id': 0, 'offset_forum_topic_id': 0, 'limit': 100});
      if (r['@type'] != 'forumTopics') return;
      final map = <int, String>{};
      for (final t in (r['topics'] as List? ?? const []).whereType<Map>()) {
        final info = t['info'] as Map?;
        final tid = (info?['forum_topic_id'] as num?)?.toInt();
        if (tid == null || info?['is_hidden'] == true) continue;
        map[tid] = info?['is_general'] == true ? 'General' : (info?['name']?.toString() ?? '#$tid');
      }
      if (map.isNotEmpty) {
        c.topics = map;
        store.liveTick();
      }
    } catch (_) {}
  }

  @override
  Future<String?> pressButton(Conversation c, Message m, MsgButton b) async {
    final ids = _ids(m);
    if (ids == null || b.type != 'callback' || b.data == null) return null;
    try {
      final r = await svc.query({
        '@type': 'getCallbackQueryAnswer',
        'chat_id': ids.$1,
        'message_id': ids.$2,
        'payload': {'@type': 'callbackQueryPayloadData', 'data': b.data},
      });
      final text = r['text']?.toString() ?? '';
      final url = r['url']?.toString() ?? '';
      return text.isNotEmpty ? text : (url.isNotEmpty ? url : '');
    } catch (_) {
      return null;
    }
  }

  // ───────────── actions from Inzo ─────────────

  int? _chatId(Conversation c) => c.id.startsWith('tg:') ? int.tryParse(c.id.substring(3)) : null;

  @override
  Future<bool> isFirstContact(Conversation c, Message m) async {
    final ids = _ids(m);
    if (ids == null) return false;
    try {
      // the messages before this one, from Telegram itself (an old contact whose history isn't loaded here)
      final r = await svc.query({'@type': 'getChatHistory', 'chat_id': ids.$1, 'from_message_id': ids.$2, 'offset': 0, 'limit': 5, 'only_local': false});
      final list = (r['messages'] as List?) ?? const [];
      if (list.any((x) => x is Map && (x['id'] as num?)?.toInt() != ids.$2)) return false;
      // K1 (17-12): and nothing from you after it either — answered straight from Telegram while
      // Inzo was closed means no welcome when Inzo opens
      final after = await svc.query({'@type': 'getChatHistory', 'chat_id': ids.$1, 'from_message_id': ids.$2, 'offset': -5, 'limit': 6, 'only_local': false});
      final newer = (after['messages'] as List?) ?? const [];
      return !newer.any((x) => x is Map && x['is_outgoing'] == true);
    } catch (_) {
      return false; // not sure: no welcome
    }
  }

  (int, int)? _ids(Message m) {
    final known = _tgByLocal[m.id];
    if (known != null) return known;
    final parts = m.id.split(':');
    if (parts.length == 3 && parts[0] == 'tg') return (int.parse(parts[1]), int.parse(parts[2]));
    return null;
  }

  String? presence(Conversation c, bool fa) {
    final id = _chatId(c);
    return id == null ? null : svc.presence(id, fa);
  }

  @override
  void send(Conversation c, Message m) async {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready) return;
    m.status = 0;
    Map<String, dynamic>? replyTo;
    final rid = m.replyToId == null ? null : _ids(Message(id: m.replyToId!, sender: Sender.me, kind: MsgKind.text, text: '', at: DateTime.now()));
    if (rid != null) replyTo = {'@type': 'inputMessageReplyToMessage', 'message_id': rid.$2};
    Map<String, dynamic> file(String path) => {'@type': 'inputFileLocal', 'path': path};
    final caption = {'@type': 'formattedText', 'text': m.caption};
    final Map<String, dynamic> content = switch (m.kind) {
      MsgKind.photo when m.localPath != null => tdPhoto(m.localPath!, caption),
      MsgKind.video when m.localPath != null => tdVideo(m.localPath!, caption, duration: m.duration),
      MsgKind.voice when m.localPath != null => {
          '@type': 'inputMessageVoiceNote',
          'voice_note': {'@type': 'inputVoiceNote', 'voice_note': file(m.localPath!), 'duration': m.duration},
          'caption': caption,
        },
      MsgKind.file when m.localPath != null => {
          '@type': 'inputMessageDocument',
          'document': {'@type': 'inputDocument', 'document': file(m.localPath!)},
          'caption': caption,
        },
      MsgKind.videoNote when m.localPath != null => {
          '@type': 'inputMessageVideoNote',
          'video_note': {'@type': 'inputVideoNote', 'video_note': file(m.localPath!), 'duration': m.duration, 'length': 384},
        },
      _ => {'@type': 'inputMessageText', 'text': {'@type': 'formattedText', 'text': m.text}},
    };
    final r = await svc.query({
      '@type': 'sendMessage',
      'chat_id': chatId,
      if (_topicFor(c, m) case final t?) 'topic_id': {'@type': 'messageTopicForum', 'forum_topic_id': t},
      if (replyTo != null) 'reply_to': replyTo,
      'input_message_content': content,
    });
    if (r['@type'] == 'message') {
      final temp = (r['id'] as num).toInt();
      _localByTemp[temp] = m.id;
      m.fileId ??= _fileIdOfContent(r['content'] as Map?);
      if (m.kind != MsgKind.text) _watchUpload(m);
      _tgByLocal[m.id] = (chatId, temp);
    } else {
      m.status = -1;
      m.error = (r['message'] ?? 'UNKNOWN').toString();
      store.liveTick();
    }
  }

  /// Sends several photos / videos as one album (one bubble, like Telegram).
  Future<void> sendAlbum(Conversation c, List<Message> items, String caption) async {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready || items.isEmpty) return;
    final contents = <Map<String, dynamic>>[];
    for (var i = 0; i < items.length; i++) {
      final m = items[i];
      final cap = {'@type': 'formattedText', 'text': i == 0 ? caption : ''};
      final f = {'@type': 'inputFileLocal', 'path': m.localPath!};
      contents.add(m.kind == MsgKind.video
          ? tdVideo(f['path'] as String, cap)
          : tdPhoto(f['path'] as String, cap));
    }
    if (contents.length == 1) {
      send(c, items.first);
      return;
    }
    final r = await svc.query({
      '@type': 'sendMessageAlbum',
      'chat_id': chatId,
      if (_topicFor(c, items.first) case final t?) 'topic_id': {'@type': 'messageTopicForum', 'forum_topic_id': t},
      'input_message_contents': contents,
    });
    final list = (r['messages'] as List?) ?? [];
    if (r['@type'] == 'messages' && list.length == items.length) {
      for (var i = 0; i < items.length; i++) {
        final temp = ((list[i] as Map)['id'] as num).toInt();
        _localByTemp[temp] = items[i].id;
        _tgByLocal[items[i].id] = (chatId, temp);
      }
    } else {
      for (final m in items) {
        m.status = -1;
        m.error = (r['message'] ?? 'UNKNOWN').toString();
      }
      store.liveTick();
    }
  }

  // ───────────── Studio: stories and channel posts ─────────────

  /// Your own channels where you can post (creator, or admin with "post messages").
  Future<List<(int, String)>> adminChannels() async {
    final out = <(int, String)>[];
    for (final e in svc.chats.entries.toList()) {
      final type = e.value['type'] as Map?;
      if (type?['@type'] != 'chatTypeSupergroup' || type?['is_channel'] != true) continue;
      final r = await svc.query({'@type': 'getSupergroup', 'supergroup_id': type!['supergroup_id']});
      final st = r['status'] as Map?;
      final t = st?['@type'];
      final canPost = t == 'chatMemberStatusCreator' || (t == 'chatMemberStatusAdministrator' && (st?['rights'] as Map?)?['can_post_messages'] == true);
      if (canPost) out.add((e.key, (e.value['title'] ?? '').toString()));
    }
    return out;
  }

  /// A channel's recent posts with their numbers (views, shares, reactions), newest first,
  /// for the channel stats page. Only posts from the last [days] days.
  Future<List<PostStat>> channelStats(int chatId, {int days = 30, int max = 400}) async {
    if (!svc.ready) return [];
    final since = DateTime.now().subtract(Duration(days: days));
    final out = <PostStat>[];
    var from = 0;
    while (out.length < max) {
      final r = await svc.query({'@type': 'getChatHistory', 'chat_id': chatId, 'from_message_id': from, 'offset': 0, 'limit': 100, 'only_local': false});
      final list = (r['messages'] as List?) ?? [];
      if (list.isEmpty) break;
      var old = false;
      for (final raw in list) {
        final m = raw as Map;
        final at = DateTime.fromMillisecondsSinceEpoch(((m['date'] as num?) ?? 0).toInt() * 1000);
        if (at.isBefore(since)) {
          old = true;
          break;
        }
        final info = m['interaction_info'] as Map?;
        final content = m['content'] as Map?;
        final type = (content?['@type'] ?? '').toString();
        // a post in an album counts once (its first piece)
        final album = ((m['media_album_id'] ?? '0').toString());
        if (album != '0' && out.any((p) => p.album == album)) continue;
        var reactions = 0;
        for (final x in ((info?['reactions'] as Map?)?['reactions'] as List?) ?? const []) {
          reactions += (((x as Map)['total_count'] as num?) ?? 0).toInt();
        }
        final text = ((content?['text'] as Map?)?['text'] ?? (content?['caption'] as Map?)?['text'] ?? '').toString();
        out.add(PostStat(
          id: ((m['id'] as num?) ?? 0).toInt(),
          at: at,
          views: ((info?['view_count'] as num?) ?? 0).toInt(),
          forwards: ((info?['forward_count'] as num?) ?? 0).toInt(),
          reactions: reactions,
          text: text.replaceAll('\n', ' ').trim(),
          kind: switch (type) {
            'messagePhoto' => 'photo',
            'messageVideo' || 'messageAnimation' => 'video',
            'messageAudio' || 'messageVoiceNote' => 'audio',
            'messageDocument' => 'file',
            _ => 'text',
          },
          album: album,
        ));
      }
      if (old || list.length < 5) break;
      from = ((list.last as Map)['id'] as num).toInt();
    }
    return out;
  }

  /// Members of a channel (Telegram's own count), or null.
  Future<int?> channelMembers(int chatId) async {
    try {
      final type = (svc.chats[chatId]?['type'] as Map?);
      final id = type?['supergroup_id'];
      if (id == null) return null;
      final r = await svc.query({'@type': 'getSupergroupFullInfo', 'supergroup_id': id});
      return (r['member_count'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }

  /// Recent photo posts of a channel, for turning posts into store products:
  /// (message id, caption, photo file id or null). Newest first.
  Future<List<(int, String, int?)>> channelPosts(int chatId, {int limit = 60}) async {
    if (!svc.ready) return [];
    final out = <(int, String, int?)>[];
    var from = 0;
    while (out.length < limit) {
      final r = await svc.query({'@type': 'getChatHistory', 'chat_id': chatId, 'from_message_id': from, 'offset': 0, 'limit': 50, 'only_local': false});
      final list = (r['messages'] as List?) ?? [];
      if (list.isEmpty) break;
      for (final raw in list) {
        final m = raw as Map;
        final content = m['content'] as Map?;
        if (content?['@type'] != 'messagePhoto') continue;
        final caption = (content?['caption'] as Map?)?['text']?.toString() ?? '';
        if (caption.trim().isEmpty) continue;
        final sizes = ((content?['photo'] as Map?)?['sizes'] as List?) ?? [];
        int? fileId;
        if (sizes.isNotEmpty) fileId = ((sizes.last as Map)['photo'] as Map?)?['id'] as int?;
        out.add(((m['id'] as num).toInt(), caption, fileId));
      }
      from = ((list.last as Map)['id'] as num).toInt();
      if (list.length < 5) break;
    }
    return out.take(limit).toList();
  }

  /// Posts photos/videos (+ caption) to a channel. Returns an error text, or null when it worked.
  /// With [at], Telegram itself keeps it and posts it then (even with every phone off).
  Future<String?> postToChannel(int chatId, List<(String, bool)> media, String caption, {DateTime? at}) async {
    if (!svc.ready) return 'NOT_CONNECTED';
    final options = at == null
        ? null
        : {'@type': 'messageSendOptions', 'scheduling_state': {'@type': 'messageSchedulingStateSendAtDate', 'send_date': at.millisecondsSinceEpoch ~/ 1000}};
    final contents = [
      for (var i = 0; i < media.length; i++)
        media[i].$2
            ? tdVideo(media[i].$1, {'@type': 'formattedText', 'text': i == 0 ? caption : ''})
            : tdPhoto(media[i].$1, {'@type': 'formattedText', 'text': i == 0 ? caption : ''}),
    ];
    final Map<String, dynamic> r;
    if (contents.isEmpty) {
      r = await svc.query({'@type': 'sendMessage', 'chat_id': chatId, if (options != null) 'options': options, 'input_message_content': {'@type': 'inputMessageText', 'text': {'@type': 'formattedText', 'text': caption}}});
    } else if (contents.length == 1) {
      r = await svc.query({'@type': 'sendMessage', 'chat_id': chatId, if (options != null) 'options': options, 'input_message_content': contents.first});
    } else {
      r = await svc.query({'@type': 'sendMessageAlbum', 'chat_id': chatId, if (options != null) 'options': options, 'input_message_contents': contents});
    }
    return r['@type'] == 'error' ? (r['message'] ?? 'ERROR').toString() : null;
  }

  /// Posts a story on your own account. Returns an error text, or null when it worked.
  Future<String?> postStory(String path, bool video, String caption, {String? link}) async {
    final meId = (svc.me?['id'] as num?)?.toInt();
    if (!svc.ready || meId == null) return 'NOT_CONNECTED';
    final hasLink = link != null && link.trim().isNotEmpty;
    // Links on stories are a Telegram Premium feature; otherwise the link goes into the caption.
    if (hasLink && !isPremium) caption = caption.isEmpty ? link.trim() : '$caption\n${link.trim()}';
    final r = await svc.query({
      if (hasLink && isPremium)
        'areas': {
          '@type': 'inputStoryAreas',
          'areas': [
            {
              '@type': 'inputStoryArea',
              'position': {'@type': 'storyAreaPosition', 'x_percentage': 50, 'y_percentage': 84, 'width_percentage': 64, 'height_percentage': 8, 'rotation_angle': 0, 'corner_radius_percentage': 30},
              'type': {'@type': 'inputStoryAreaTypeLink', 'url': link.trim()},
            }
          ],
        },
      '@type': 'postStory',
      'chat_id': meId,
      'content': video
          ? {'@type': 'inputStoryContentVideo', 'video': {'@type': 'inputFileLocal', 'path': path}, 'added_sticker_file_ids': <int>[], 'duration': 0, 'is_animation': false}
          : {'@type': 'inputStoryContentPhoto', 'photo': {'@type': 'inputFileLocal', 'path': path}, 'added_sticker_file_ids': <int>[]},
      'caption': {'@type': 'formattedText', 'text': caption},
      'privacy_settings': {'@type': 'storyPrivacySettingsEveryone', 'except_user_ids': <int>[]},
      'active_period': 86400,
      'is_posted_to_chat_page': true,
      'protect_content': false,
    });
    return r['@type'] == 'error' ? (r['message'] ?? 'ERROR').toString() : null;
  }

  // ───────────── profile (like Telegram) ─────────────

  int? userIdOf(Conversation c) {
    final id = _chatId(c);
    final type = id == null ? null : svc.chats[id]?['type'] as Map?;
    return type?['@type'] == 'chatTypePrivate' ? (type!['user_id'] as num).toInt() : null;
  }

  /// (bio, phone, username)
  Future<(String, String, String)> profileInfo(Conversation c) async {
    final uid = userIdOf(c);
    if (uid == null) return ('', '', '');
    final full = await svc.query({'@type': 'getUserFullInfo', 'user_id': uid});
    final bio = ((full['bio'] as Map?)?['text'] ?? '').toString();
    final u = svc.users[uid] ?? {};
    final phone = (u['phone_number'] ?? '').toString();
    final names = ((u['usernames'] as Map?)?['active_usernames'] as List?) ?? [];
    return (bio, phone.isEmpty ? '' : '+$phone', names.isEmpty ? '' : '@${names.first}');
  }

  /// Profile photos: (big photo file id, profile video file id or null).
  Future<List<(int, int?)>> profilePhotos(Conversation c) async {
    final uid = userIdOf(c);
    if (uid == null) return [];
    final r = await svc.query({'@type': 'getUserProfilePhotos', 'user_id': uid, 'offset': 0, 'limit': 20});
    final out = <(int, int?)>[];
    for (final p in (r['photos'] as List? ?? [])) {
      final sizes = ((p as Map)['sizes'] as List?) ?? [];
      if (sizes.isEmpty) continue;
      final big = (((sizes.last as Map)['photo'] as Map)['id'] as num).toInt();
      final anim = ((p['animation'] as Map?)?['file'] as Map?)?['id'] as int?;
      out.add((big, anim));
    }
    return out;
  }

  @override
  void markRead(Conversation c) {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready) return;
    if (store.settings.ghostTg) return; // ghost mode: read without "seen"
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
  void delete(Conversation c, Message m, {bool forEveryone = true}) {
    final x = _ids(m);
    if (x == null || !svc.ready) return;
    svc.send({'@type': 'deleteMessages', 'chat_id': x.$1, 'message_ids': [x.$2], 'revoke': forEveryone});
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

  /// Pin / mute / archive / unread mirror the same action in Telegram.
  @override
  void setChatFlags(Conversation c, {bool? pinned, bool? muted, bool? archived, bool? unread}) {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready) return;
    if (pinned != null) {
      svc.send({'@type': 'toggleChatIsPinned', 'chat_list': {'@type': 'chatListMain'}, 'chat_id': chatId, 'is_pinned': pinned});
    }
    if (muted != null) {
      svc.send({
        '@type': 'setChatNotificationSettings',
        'chat_id': chatId,
        'notification_settings': {
          '@type': 'chatNotificationSettings',
          'use_default_mute_for': !muted,
          'mute_for': muted ? 2147483647 : 0,
          'use_default_sound': true,
          'use_default_show_preview': true,
          'show_preview': true,
          'use_default_disable_pinned_message_notifications': true,
          'use_default_disable_mention_notifications': true,
        },
      });
    }
    if (archived != null) {
      svc.send({'@type': 'addChatToList', 'chat_id': chatId, 'chat_list': {'@type': archived ? 'chatListArchive' : 'chatListMain'}});
    }
    if (unread != null) {
      svc.send({'@type': 'toggleChatIsMarkedAsUnread', 'chat_id': chatId, 'is_marked_as_unread': unread});
    }
  }

  /// Shows "typing…" to the customer while you type (at most every 4 seconds).
  @override
  void typing(Conversation c) {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready || store.settings.ghostTg) return;
    if (DateTime.now().difference(_lastTyping).inSeconds < 4) return;
    _lastTyping = DateTime.now();
    svc.send({'@type': 'sendChatAction', 'chat_id': chatId, 'action': {'@type': 'chatActionTyping'}});
  }

  @override
  void pin(Conversation c, Message m, bool pinned) {
    final x = _ids(m);
    if (x == null || !svc.ready) return;
    svc.send(pinned
        ? {'@type': 'pinChatMessage', 'chat_id': x.$1, 'message_id': x.$2, 'disable_notification': true, 'only_for_self': false}
        : {'@type': 'unpinChatMessage', 'chat_id': x.$1, 'message_id': x.$2});
  }

  @override
  bool forward(Conversation from, Message m, Conversation to) {
    final x = _ids(m);
    final target = _chatId(to);
    if (x == null || target == null || !svc.ready) return false;
    svc.send({'@type': 'forwardMessages', 'chat_id': target, 'from_chat_id': x.$1, 'message_ids': [x.$2], 'send_copy': false, 'remove_caption': false});
    return true;
  }

  @override
  Future<bool> sendScheduled(Conversation c, String text, DateTime at) async {
    final chatId = _chatId(c);
    if (chatId == null || !svc.ready) return false;
    final r = await svc.query({
      '@type': 'sendMessage',
      'chat_id': chatId,
      'options': {
        '@type': 'messageSendOptions',
        'scheduling_state': {'@type': 'messageSchedulingStateSendAtDate', 'send_date': at.millisecondsSinceEpoch ~/ 1000},
      },
      'input_message_content': {'@type': 'inputMessageText', 'text': {'@type': 'formattedText', 'text': text}},
    });
    return r['@type'] == 'message';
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
    svc.send({'@type': 'openChat', 'chat_id': chatId});
    var from = 0;
    for (var page = 0; page < 3; page++) {
      final r = await svc.query({'@type': 'getChatHistory', 'chat_id': chatId, 'from_message_id': from, 'offset': 0, 'limit': 50, 'only_local': false});
      final list = (r['messages'] as List?) ?? [];
      if (list.isEmpty) break;
      for (final m in list) {
        _add(c, m as Map<String, dynamic>, live: false, notify: false);
      }
      store.liveTick();
      from = ((list.last as Map)['id'] as num).toInt();
    }
  }
}


/// TDLib (1.8.69) photo message: the file sits inside an inputPhoto object.
Map<String, dynamic> tdPhoto(String path, Map<String, dynamic> caption) => {
      '@type': 'inputMessagePhoto',
      'photo': {'@type': 'inputPhoto', 'photo': {'@type': 'inputFileLocal', 'path': path}, 'width': 0, 'height': 0},
      'caption': caption,
    };

/// TDLib (1.8.69) video message: the file sits inside an inputVideo object.
Map<String, dynamic> tdVideo(String path, Map<String, dynamic> caption, {int duration = 0}) => {
      '@type': 'inputMessageVideo',
      'video': {'@type': 'inputVideo', 'video': {'@type': 'inputFileLocal', 'path': path}, 'duration': duration, 'width': 0, 'height': 0, 'supports_streaming': true},
      'caption': caption,
    };


/// One channel post and how it did.
class PostStat {
  const PostStat({required this.id, required this.at, required this.views, required this.forwards, required this.reactions, required this.text, required this.kind, this.album = '0'});
  final int id;
  final DateTime at;
  final int views;
  final int forwards;
  final int reactions;
  final String text;
  final String kind;
  final String album;
}
