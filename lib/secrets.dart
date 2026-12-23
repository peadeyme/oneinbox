import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the keys live: the phone's own safe — iPhone Keychain, Android Keystore, Windows
/// DPAPI — not the app's ordinary settings file. The session token, the shop's sync key and
/// the lock of Telegram's database are kept here.
///
/// If a phone's safe doesn't work, a key stays in the app's private settings as before
/// (nobody is signed out because of it).
class Secrets {
  Secrets._();

  static final _mem = <String, String?>{};
  static bool? _safe;

  /// The safe answers and gives back what was put in it.
  static Future<bool> get works async {
    if (_safe != null) return _safe!;
    try {
      final probe = '${DateTime.now().microsecondsSinceEpoch}';
      await _put('probe', probe);
      _safe = await _take('probe') == probe;
      if (_safe!) await _put('probe', null);
    } catch (_) {
      _safe = false;
    }
    return _safe!;
  }

  static Future<String?> read(String key) async {
    if (_mem.containsKey(key)) return _mem[key];
    final prefs = await SharedPreferences.getInstance();
    final plain = prefs.getString(key);
    if (await works) {
      // iPhone keeps the Keychain after the app is deleted: a fresh install starts empty
      if (prefs.getBool('safe_on') != true) {
        if (plain == null) await _tryPut(key, null);
        for (final k in _known) {
          if (k != key && prefs.getString(k) == null) await _tryPut(k, null);
        }
        await prefs.setBool('safe_on', true);
      }
      if (plain != null) {
        // from an older version: moved into the safe, and out of the settings once it's really there
        if (await _tryPut(key, plain)) await prefs.remove(key);
        return _mem[key] = plain;
      }
      try {
        return _mem[key] = await _take(key);
      } catch (_) {}
    }
    return _mem[key] = plain;
  }

  /// Returns whether it's in the safe (false: in the app's private settings).
  static Future<bool> write(String key, String? value) async {
    _mem[key] = value;
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(key);
      if (await works) await _tryPut(key, null);
      return true;
    }
    if (await works) {
      await prefs.setBool('safe_on', true);
      if (await _tryPut(key, value)) {
        await prefs.remove(key);
        return true;
      }
    }
    await prefs.setString(key, value);
    return false;
  }

  static const _known = ['inzo_session', 'sync.key', 'sync.parked', 'td_key'];

  /// The account was deleted and the settings wiped: its keys go too (Telegram's database keeps its lock).
  static Future<void> forgetAccount() async {
    for (final k in _known) {
      if (k != 'td_key') await write(k, null);
    }
    await (await SharedPreferences.getInstance()).setBool('safe_on', true);
  }

  static Future<bool> _tryPut(String key, String? value) async {
    try {
      await _put(key, value);
      return value == null || await _take(key) == value;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _put(String key, String? value) async {
    if (Platform.isIOS || Platform.isAndroid) return InzoNative.secretSet(key, value);
    if (Platform.isWindows) {
      final prefs = await SharedPreferences.getInstance();
      if (value == null) {
        await prefs.remove('dp_$key');
      } else {
        await prefs.setString('dp_$key', base64.encode(_dpapi(utf8.encode(value), true)));
      }
      return;
    }
    throw UnsupportedError('no safe here');
  }

  static Future<String?> _take(String key) async {
    if (Platform.isIOS || Platform.isAndroid) return InzoNative.secretGet(key);
    if (Platform.isWindows) {
      final v = (await SharedPreferences.getInstance()).getString('dp_$key');
      return v == null ? null : utf8.decode(_dpapi(base64.decode(v), false));
    }
    throw UnsupportedError('no safe here');
  }

  /// Windows: locked to this Windows user (crypt32's CryptProtectData).
  static Uint8List _dpapi(List<int> bytes, bool lock) {
    final fn = DynamicLibrary.open('crypt32.dll').lookupFunction<
        Int32 Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Uint32, Pointer<_Blob>),
        int Function(Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>)>(lock ? 'CryptProtectData' : 'CryptUnprotectData');
    final free = DynamicLibrary.open('kernel32.dll').lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>('LocalFree');
    final src = calloc<Uint8>(bytes.length), a = calloc<_Blob>(), b = calloc<_Blob>();
    try {
      src.asTypedList(bytes.length).setAll(0, bytes);
      a.ref
        ..len = bytes.length
        ..data = src;
      // 1 = never show a window
      if (fn(a, nullptr, nullptr, nullptr, nullptr, 1, b) == 0) throw StateError('dpapi');
      final out = Uint8List.fromList(b.ref.data.asTypedList(b.ref.len));
      free(b.ref.data.cast());
      return out;
    } finally {
      calloc.free(src);
      calloc.free(a);
      calloc.free(b);
    }
  }
}

final class _Blob extends Struct {
  @Uint32()
  external int len;
  external Pointer<Uint8> data;
}
