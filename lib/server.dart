import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'distribution.dart';
import 'media.dart';

/// A refusal from api.inzochat.ir, with the Persian message it sent.
class ApiError implements Exception {
  ApiError(this.status, this.code, String message, [this.data = const {}]) : _raw = message;
  final int status;
  final String code;
  final String _raw;
  /// The rest of the server's answer (e.g. the devices to choose from on 409).
  final Map<String, dynamic> data;

  /// The server writes its messages in Persian; with the app in English, an English line instead.
  String get message {
    if (AppState.current?.isFa ?? true) return _raw;
    if (!RegExp(r'[\u0600-\u06FF]').hasMatch(_raw)) return _raw;
    return _en[code] ??
        switch (status) {
          0 => 'Couldn’t reach Inzo — check your internet',
          401 => 'Please sign in again',
          403 => 'This isn’t available on your account',
          404 => 'Not found',
          413 => 'The file is too big',
          429 => 'Too many tries for today — try again tomorrow',
          >= 500 => 'Something went wrong on our side — try again in a moment',
          _ => 'That didn’t work — try again',
        };
  }

  static const _en = {
    'offline': 'Couldn’t reach Inzo — check your internet',
    'zernio': 'Instagram didn’t answer — try again',
    'meta': 'Instagram didn’t answer — try again',
    'not_yet': 'Not available with the direct Instagram connection yet',
    'unavailable': 'Not available yet — try again later',
    'limit': 'Today’s limit for this is used up — try again tomorrow',
    'off': 'This feature is off for now',
    'tool_failed': 'That didn’t work — try again',
    'too_large': 'The file is too big',
    'gone': 'Instagram no longer gives this file',
    'bad_input': 'Something is missing — try again',
    'bad_url': 'That link isn’t right',
    'empty': 'Nothing came out of it',
    'busy': 'Instagram asked us to wait a moment — trying again shortly',
    'no_model': 'The smart assistant isn’t set up yet',
    'ai_failed': 'The smart assistant didn’t answer — try again',
    'too_many_devices': 'This number is signed in on too many devices — sign one out to continue',
    'expired': 'That took too long — get a new code',
  };

  bool get unauthorized => status == 401;
  bool get offline => status == 0;

  @override
  String toString() => message;
}

/// Talks to api.inzochat.ir. Every request carries the platform, app version,
/// a device id and the phone model so the admin panel can see who uses what.
/// Message contents never leave the phone through here.
class Server {
  Server._();

  static const _tokenKey = 'inzo_session';
  static const _deviceKey = 'inzo_device';

  static SharedPreferences? _prefs;
  static String? _token;
  static String _device = '';
  static String _model = '';

  /// Remote switches from the admin panel (Features page).
  static Map<String, bool> features = {};
  static bool _configLoaded = false;

  static String get platform => Platform.isIOS ? 'ios' : (Platform.isAndroid ? 'android' : (Platform.isWindows ? 'windows' : 'web'));
  static String? get token => _token;
  static bool get hasSession => (_token ?? '').isNotEmpty;

  /// A feature switch; [fallback] is used until /config has answered (or offline).
  static bool on(String key, {bool fallback = true}) => _configLoaded ? (features[key] ?? fallback) : fallback;

  static Future<void> init() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      _token = _prefs!.getString(_tokenKey);
      _device = _prefs!.getString(_deviceKey) ?? '';
      if (_device.isEmpty) {
        final r = Random.secure();
        _device = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
        await _prefs!.setString(_deviceKey, _device);
      }
    } catch (_) {}
    _model = await _deviceModel();
  }

  /// 'iPhone15,2', 'samsung SM-A546E', ... (empty when unknown).
  static Future<String> _deviceModel() async {
    try {
      if (Platform.isIOS) {
        // struct utsname on Darwin: five 256-byte fields; machine is the fifth.
        final uname = DynamicLibrary.process().lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('uname');
        final buf = calloc<Uint8>(5 * 256);
        try {
          if (uname(buf) != 0) return '';
          return (buf + 4 * 256).cast<Utf8>().toDartString();
        } finally {
          calloc.free(buf);
        }
      }
      if (Platform.isAndroid) {
        Future<String> prop(String k) async => ((await Process.run('getprop', [k])).stdout as String).trim();
        final maker = await prop('ro.product.manufacturer');
        final model = await prop('ro.product.model');
        return model.toLowerCase().startsWith(maker.toLowerCase()) ? model : '$maker $model'.trim();
      }
      if (Platform.isWindows) return 'Windows';
    } catch (_) {}
    return '';
  }

  static Future<void> setToken(String? t) async {
    _token = t;
    try {
      _prefs ??= await SharedPreferences.getInstance();
      if (t == null) {
        await _prefs!.remove(_tokenKey);
      } else {
        await _prefs!.setString(_tokenKey, t);
      }
    } catch (_) {}
  }

  static final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..idleTimeout = const Duration(seconds: 20);

  /// Requests that failed for the network since the last good one, by kind of address (for the panel's error list).
  static final _netFails = <String, int>{};

  /// One JSON request. Throws [ApiError] (status 0 = no connection).
  /// A hiccup is tried once more by itself: always when nothing reached the
  /// server, and for reads also when the line dropped half-way.
  static Future<Map<String, dynamic>> call(String method, String path, {Map<String, dynamic>? body, bool auth = true, Duration wait = const Duration(seconds: 20)}) async {
    try {
      final j = await _call(method, path, body: body, auth: auth, wait: wait);
      _reportNetFails();
      return j;
    } on ApiError catch (e) {
      final again = e.code == 'offline' || (e.code == 'network' && method == 'GET');
      if (!again) {
        if (e.status == 0) _netFail(path);
        rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds: 900));
      try {
        final j = await _call(method, path, body: body, auth: auth, wait: wait);
        _reportNetFails();
        return j;
      } on ApiError catch (e2) {
        if (e2.status == 0) _netFail(path);
        rethrow;
      }
    }
  }

  /// When the line first dropped (since the last request that went through).
  static DateTime? _netDownSince;

  static void _netFail(String path) {
    if (path == '/crash') return;
    _netDownSince ??= DateTime.now();
    final key = path.split('?').first.replaceAll(RegExp(r'/\d+'), '/#');
    _netFails[key] = (_netFails[key] ?? 0) + 1;
  }

  /// Back online. A short drop (a tunnel, a lift, a VPN switching) isn't worth a
  /// report: only repeated failures, or a line that was down for over two minutes.
  static void _reportNetFails() {
    final since = _netDownSince;
    _netDownSince = null;
    if (_netFails.isEmpty) return;
    final total = _netFails.values.fold<int>(0, (a, b) => a + b);
    final long = since != null && DateTime.now().difference(since).inSeconds >= 120;
    if (total < 5 && !long) {
      _netFails.clear();
      return;
    }
    final list = _netFails.entries.map((e) => '${e.key} ×${e.value}').join(', ');
    _netFails.clear();
    unawaited(_call('POST', '/crash', body: {'message': 'Network: couldn’t reach the server — $list', 'stack': ''}).then((_) {}, onError: (_) {}));
  }

  static Future<Map<String, dynamic>> _call(String method, String path, {Map<String, dynamic>? body, bool auth = true, Duration wait = const Duration(seconds: 20)}) async {
    var connected = false;
    try {
      final req = await _http.openUrl(method, Uri.parse('${Links.api}$path')).timeout(const Duration(seconds: 15));
      connected = true;
      req.headers
        ..set('Accept', 'application/json')
        ..set('X-Inzo-Platform', platform)
        ..set('X-Inzo-Version', AppInfo.version)
        ..set('X-Inzo-Device', _device)
        ..set('X-Inzo-Model', _model.replaceAll(RegExp(r'[^\x20-\x7E]'), ''));
      if (auth && hasSession) req.headers.set('Authorization', 'Bearer $_token');
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final res = await req.close().timeout(wait);
      final text = await res.transform(utf8.decoder).join().timeout(wait);
      Map<String, dynamic> j = {};
      try {
        final d = jsonDecode(text);
        if (d is Map) j = Map<String, dynamic>.from(d);
      } catch (_) {}
      if (res.statusCode >= 400) {
        throw ApiError(res.statusCode, (j['error'] ?? 'error').toString(), (j['message'] ?? 'خطای سرور؛ کمی بعد دوباره امتحان کن').toString(), j);
      }
      return j;
    } on ApiError {
      rethrow;
    } on TimeoutException {
      if (!connected) throw ApiError(0, 'offline', 'به سرور اینزو وصل نشد؛ اینترنت رو چک کن');
      // connected, but the answer took too long (not the same as no internet)
      throw ApiError(0, 'timeout', 'جواب سرور خیلی طول کشید؛ دوباره امتحان کن');
    } catch (_) {
      if (!connected) throw ApiError(0, 'offline', 'به سرور اینزو وصل نشد؛ اینترنت رو چک کن');
      throw ApiError(0, 'network', 'ارتباط با سرور اینزو وسط کار قطع شد؛ دوباره امتحان کن');
    }
  }

  /// A request whose answer comes piece by piece (server-sent events, «data: {...}» lines).
  /// Each piece is passed on as it arrives; an error from the server is thrown.
  static Stream<Map<String, dynamic>> stream(String path, Map<String, dynamic> body) async* {
    final req = await _http.openUrl('POST', Uri.parse('${Links.api}$path')).timeout(const Duration(seconds: 15));
    req.headers
      ..set('Accept', 'text/event-stream')
      ..set('X-Inzo-Platform', platform)
      ..set('X-Inzo-Version', AppInfo.version)
      ..set('X-Inzo-Device', _device)
      ..set('X-Inzo-Model', _model.replaceAll(RegExp(r'[^\x20-\x7E]'), ''));
    if (hasSession) req.headers.set('Authorization', 'Bearer $_token');
    final bytes = utf8.encode(jsonEncode(body));
    req.headers.contentType = ContentType.json;
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close().timeout(const Duration(seconds: 60));
    if (res.statusCode >= 400) {
      final text = await res.transform(utf8.decoder).join();
      Map<String, dynamic> j = {};
      try {
        j = Map<String, dynamic>.from(jsonDecode(text) as Map);
      } catch (_) {}
      throw ApiError(res.statusCode, (j['error'] ?? 'error').toString(), (j['message'] ?? 'خطای سرور؛ کمی بعد دوباره امتحان کن').toString(), j);
    }
    // a plain JSON answer (an older server, or one that doesn't stream): one piece
    if (!(res.headers.contentType?.mimeType ?? '').contains('event-stream')) {
      final text = await res.transform(utf8.decoder).join();
      final j = Map<String, dynamic>.from(jsonDecode(text) as Map);
      yield {'t': ((j['message'] as Map?)?['content'] ?? '').toString()};
      yield {'done': true};
      return;
    }
    await for (final line in res.transform(utf8.decoder).transform(const LineSplitter()).timeout(const Duration(seconds: 90))) {
      if (!line.startsWith('data:')) continue;
      try {
        final j = Map<String, dynamic>.from(jsonDecode(line.substring(5).trim()) as Map);
        if (j['error'] != null) throw ApiError(502, 'ai_failed', '${j['error']}');
        yield j;
        if (j['done'] == true) return;
      } on ApiError {
        rethrow;
      } catch (_) {}
    }
  }

  /// A JSON request whose answer is a file (e.g. the assistant's voice). Throws [ApiError].
  static Future<List<int>> callBytes(String method, String path, {Map<String, dynamic>? body}) async {
    try {
      final req = await _http.openUrl(method, Uri.parse('${Links.api}$path')).timeout(const Duration(seconds: 15));
      req.headers
        ..set('X-Inzo-Platform', platform)
        ..set('X-Inzo-Version', AppInfo.version)
        ..set('X-Inzo-Device', _device);
      if (hasSession) req.headers.set('Authorization', 'Bearer $_token');
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final res = await req.close().timeout(const Duration(seconds: 45));
      final out = <int>[];
      await for (final c in res.timeout(const Duration(seconds: 45))) {
        out.addAll(c);
      }
      if (res.statusCode >= 400) {
        Map<String, dynamic> j = {};
        try {
          final d = jsonDecode(utf8.decode(out));
          if (d is Map) j = Map<String, dynamic>.from(d);
        } catch (_) {}
        throw ApiError(res.statusCode, (j['error'] ?? 'error').toString(), (j['message'] ?? 'خطای سرور').toString());
      }
      return out;
    } on ApiError {
      rethrow;
    } catch (_) {
      throw ApiError(0, 'offline', 'به سرور اینزو وصل نشد؛ اینترنت رو چک کن');
    }
  }

  /// Uploads one file (multipart field "file"). Throws [ApiError].
  static Future<Map<String, dynamic>> upload(String path, String filePath, {Map<String, String>? fields}) async {
    try {
      final file = File(filePath);
      final name = filePath.split(Platform.pathSeparator).last.replaceAll('"', '');
      final lower = name.toLowerCase();
      final type = lower.endsWith('.png')
          ? 'image/png'
          : (lower.endsWith('.jpg') || lower.endsWith('.jpeg'))
              ? 'image/jpeg'
              : lower.endsWith('.webp')
                  ? 'image/webp'
                  : lower.endsWith('.mp4')
                      ? 'video/mp4'
                      : lower.endsWith('.m4a') || lower.endsWith('.aac')
                          ? 'audio/mp4'
                          : lower.endsWith('.ogg') || lower.endsWith('.oga') || lower.endsWith('.opus')
                              ? 'audio/ogg'
                              : lower.endsWith('.mp3')
                                  ? 'audio/mpeg'
                                  : lower.endsWith('.wav')
                                      ? 'audio/wav'
                                      : 'application/octet-stream';
      final boundary = '----inzo${DateTime.now().microsecondsSinceEpoch}';
      final extra = StringBuffer();
      fields?.forEach((k, v) => extra.write('--$boundary\r\nContent-Disposition: form-data; name="$k"\r\n\r\n$v\r\n'));
      final head = utf8.encode('$extra--$boundary\r\nContent-Disposition: form-data; name="file"; filename="$name"\r\nContent-Type: $type\r\n\r\n');
      final tail = utf8.encode('\r\n--$boundary--\r\n');
      final bytes = await file.readAsBytes();
      final req = await _http.openUrl('POST', Uri.parse('${Links.api}$path')).timeout(const Duration(seconds: 15));
      req.headers
        ..set('Accept', 'application/json')
        ..set('X-Inzo-Platform', platform)
        ..set('X-Inzo-Version', AppInfo.version)
        ..set('X-Inzo-Device', _device)
        ..set(HttpHeaders.contentTypeHeader, 'multipart/form-data; boundary=$boundary');
      if (hasSession) req.headers.set('Authorization', 'Bearer $_token');
      req.contentLength = head.length + bytes.length + tail.length;
      req
        ..add(head)
        ..add(bytes)
        ..add(tail);
      final res = await req.close().timeout(const Duration(minutes: 3));
      final text = await res.transform(utf8.decoder).join();
      Map<String, dynamic> j = {};
      try {
        final d = jsonDecode(text);
        if (d is Map) j = Map<String, dynamic>.from(d);
      } catch (_) {}
      if (res.statusCode >= 400) {
        throw ApiError(res.statusCode, (j['error'] ?? 'error').toString(), (j['message'] ?? 'فایل فرستاده نشد').toString());
      }
      return j;
    } on ApiError {
      rethrow;
    } catch (_) {
      throw ApiError(0, 'offline', 'به سرور اینزو وصل نشد؛ اینترنت رو چک کن');
    }
  }

  /// Downloads a public file once and keeps it on the phone. [key] names the file
  /// when the link itself changes every time (Instagram signs its links).
  static Future<String?> cacheUrl(String url, {String ext = '', String? key, void Function(int done, int total)? onProgress}) async {
    if (!url.startsWith('http')) return null;
    try {
      final root = Media.docs.isNotEmpty ? Media.docs : Directory.systemTemp.path;
      final dir = Directory('$root/inzo_social');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final id = key ?? url;
      final base = '${dir.path}/${id.hashCode.toUnsigned(32).toRadixString(16)}_${id.length}';
      var e = ext;
      if (e.isEmpty) {
        final m = RegExp(r'\.(jpg|jpeg|png|webp|gif|heic|mp4|mov|m4a|mp3|ogg|aac|wav|pdf)(\?|$)', caseSensitive: false).firstMatch(url.split('?').first + '?');
        e = m == null ? '' : '.${m.group(1)!.toLowerCase()}';
      }
      // already here (with whatever ending it got when it was downloaded)
      for (final x in [e, '', '.jpg', '.png', '.webp', '.gif', '.mp4', '.mov', '.m4a', '.mp3', '.ogg', '.aac', '.pdf']) {
        final f = File('$base$x');
        if (f.existsSync() && f.lengthSync() > 0) return f.path;
      }
      final req = await _http.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 15));
      final res = await req.close().timeout(const Duration(minutes: 2));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      if (e.isEmpty) {
        final ct = res.headers.contentType?.mimeType ?? '';
        e = switch (ct) {
          'image/jpeg' => '.jpg',
          'image/png' => '.png',
          'image/webp' => '.webp',
          'image/gif' => '.gif',
          'video/mp4' => '.mp4',
          'video/quicktime' => '.mov',
          'audio/mp4' || 'audio/x-m4a' || 'audio/aac' => '.m4a',
          'audio/mpeg' => '.mp3',
          'audio/ogg' => '.ogg',
          'application/pdf' => '.pdf',
          _ => ct.startsWith('video/') ? '.mp4' : (ct.startsWith('image/') ? '.jpg' : (ct.startsWith('audio/') ? '.m4a' : '')),
        };
      }
      final f = File('$base$e');
      final tmp = File('${f.path}.part');
      if (onProgress == null) {
        await res.pipe(tmp.openWrite());
      } else {
        // bytes as they come (the chat shows "3.1 / 8.4 MB")
        final total = res.contentLength > 0 ? res.contentLength : 0;
        final sink = tmp.openWrite();
        var done = 0;
        var shown = 0;
        try {
          await for (final chunk in res) {
            sink.add(chunk);
            done += chunk.length;
            if (done - shown >= 64 * 1024) {
              shown = done;
              onProgress(done, total);
            }
          }
        } finally {
          await sink.close();
        }
        onProgress(done, total == 0 ? done : total);
      }
      await tmp.rename(f.path);
      return f.path;
    } catch (_) {
      return null;
    }
  }

  // ───────────── config ─────────────

  /// GET /config — prices, switches, notice, minimum version.
  static Future<Map<String, dynamic>?> config() async {
    try {
      final j = await call('GET', '/config', auth: false);
      final f = j['features'];
      if (f is Map) features = f.map((k, v) => MapEntry(k.toString(), v == true));
      _configLoaded = true;
      return j;
    } catch (_) {
      return null;
    }
  }

  // ───────────── crash reports ─────────────

  static final _sentCrashes = <String>{};

  /// Sends an error from the app (at most 10 different ones per run).
  static void reportCrash(Object error, StackTrace? stack) {
    final msg = error.toString().split('\n').first.trim();
    if (msg.isEmpty || _sentCrashes.length >= 10 || !_sentCrashes.add(msg)) return;
    final st = (stack?.toString() ?? '').split('\n').take(40).join('\n');
    unawaited(call('POST', '/crash', body: {'message': msg.length > 480 ? msg.substring(0, 480) : msg, 'stack': st}).then((_) {}, onError: (_) {}));
  }
}

/// This build's version, as the server and the admin panel see it.
class AppInfo {
  // keep in step with pubspec.yaml (update checks compare against this)
  static const version = '0.82.1';

  /// '0.9' < '0.21' (compares number by number).
  static bool olderThan(String other) {
    final a = version.split('.').map((x) => int.tryParse(x) ?? 0).toList();
    final b = other.split('.').map((x) => int.tryParse(x) ?? 0).toList();
    for (var i = 0; i < max(a.length, b.length); i++) {
      final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
      if (x != y) return x < y;
    }
    return false;
  }
}

/// A message from the Inzo team (admin panel › Messages).
class InboxNote {
  InboxNote({required this.id, required this.title, required this.body, this.link, required this.at, this.seen = false});

  final int id;
  final String title;
  final String body;
  final String? link;
  final DateTime at;
  bool seen;

  factory InboxNote.fromJson(Map<String, dynamic> j) => InboxNote(
        id: (j['id'] as num?)?.toInt() ?? 0,
        title: (j['title'] ?? '').toString(),
        body: (j['body'] ?? '').toString(),
        link: (j['link'] as String?)?.trim().isEmpty ?? true ? null : (j['link'] as String).trim(),
        at: DateTime.tryParse('${j['at']}')?.toLocal() ?? DateTime.now(),
        seen: j['seen'] == true,
      );
}
