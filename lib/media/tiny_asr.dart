import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';

import 'shenava_stt.dart';

/// The second on-phone Persian model (29-12): «TinyASR» (Apache-2.0), a third of Shenava's size and
/// closer on our shop voices (3.5% of words wrong against 8.5%, measured in the cloud, not on a phone).
/// It does the same work behind [ShenavaStt]; the panel can send every phone back to Shenava.
class TinyAsr {
  TinyAsr._();

  static const modelFile = 'tiny-fa.tzf', vadFile = 'tiny-vad.onnx';
  static const files = [vadFile, modelFile];
  static const approxMb = 40;

  /// From /config: the version and size of each file on the server; null = not there.
  static Map<String, int>? sizes;
  static int version = 1;

  /// The panel's switch. Remembered on the phone (a start with no internet obeys it too).
  static bool on = true;

  /// It didn't load here: Shenava for the rest of this run.
  static bool broken = false;

  static bool? _lib;

  /// The library is in this build of the app.
  static bool get supported => _lib ??= _open() != null;

  /// Worth fetching: allowed, on the server, and this phone can run it.
  static bool get wanted => on && !broken && sizes != null && supported;

  static String? _dir;
  static Future<String> folder() async {
    _dir ??= '${(await getApplicationSupportDirectory()).path}/tinyasr';
    await Directory(_dir!).create(recursive: true);
    return _dir!;
  }

  static Future<void> configure(Object? c) async {
    if (c is! Map) {
      sizes = null; // an older server, or the files aren't there: what's on the phone stays
      return;
    }
    on = c['on'] != false;
    version = (c['v'] as num?)?.toInt() ?? 1;
    final s = c['sizes'];
    sizes = s is Map ? {for (final e in s.entries) '${e.key}': (e.value as num).toInt()} : null;
    if (sizes != null && !files.every((f) => (sizes![f] ?? 0) > 100000)) sizes = null;
    try {
      final off = File('${await folder()}/off');
      if (on) {
        if (off.existsSync()) off.deleteSync();
      } else {
        off.writeAsStringSync('1');
      }
    } catch (_) {}
  }

  /// The version that's whole on this phone and may be used; 0 = none.
  static Future<int> have() async {
    if (broken || !supported) return 0;
    try {
      final d = await folder();
      if (File('$d/off').existsSync()) return 0;
      final ver = File('$d/ver');
      if (!ver.existsSync() || files.any((f) => !File('$d/$f').existsSync())) return 0;
      return int.tryParse(ver.readAsStringSync().trim()) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Both files, each the size the server says (a cut one is never used).
  static Future<void> fetch(HttpClient client, String base, void Function(double) onProgress) async {
    final d = await folder();
    final want = sizes!, v = version;
    final ver = File('$d/ver');
    for (final f in files) {
      final to = File('$d/$f.new');
      await ShenavaStt.fetch(client, '$base$f?v=$v', to, f == modelFile ? onProgress : null, approx: approxMb);
      if (to.lengthSync() != want[f]) {
        to.deleteSync();
        throw FileSystemException('size of $f');
      }
    }
    if (ver.existsSync()) ver.deleteSync();
    for (final f in files) {
      File('$d/$f.new').renameSync('$d/$f');
    }
    ver.writeAsStringSync('$v');
  }

  static Future<void> remove() async {
    final d = await folder();
    for (final f in ['ver', for (final f in files) ...[f, '$f.new', '$f.new.part']]) {
      try {
        File('$d/$f').deleteSync();
      } catch (_) {}
    }
  }

  static DynamicLibrary? _open() {
    for (final p in [
      if (Platform.isIOS) 'tinyasr.framework/tinyasr',
      if (Platform.isAndroid) 'libtinyasr.so',
      if (Platform.isWindows) 'tinyasr.dll',
      if (Platform.isLinux) 'build/tinyasr/libtinyasr.so', // the tests
    ]) {
      try {
        return DynamicLibrary.open(p);
      } catch (_) {}
    }
    return null;
  }
}

typedef _LoadC = Pointer<Void> Function(Pointer<Uint8>, Size, Pointer<Uint8>, Size, Pointer<Utf8>, Size);
typedef _LoadD = Pointer<Void> Function(Pointer<Uint8>, int, Pointer<Uint8>, int, Pointer<Utf8>, int);
typedef _LoadFileC = Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Size);
typedef _LoadFileD = Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, int);
typedef _NewC = Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Uint32, Pointer<Utf8>, Size);
typedef _NewD = Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, int, Pointer<Utf8>, int);
typedef _CtxC = Void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Float);
typedef _CtxD = void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, double);
typedef _PushC = Void Function(Pointer<Void>, Pointer<Float>, Size);
typedef _PushD = void Function(Pointer<Void>, Pointer<Float>, int);
typedef _NextC = Pointer<Utf8> Function(Pointer<Void>);
typedef _VoidC = Void Function(Pointer<Void>);
typedef _VoidD = void Function(Pointer<Void>);
typedef _ThreadsC = Void Function(Pointer<Void>, Uint32);
typedef _ThreadsD = void Function(Pointer<Void>, int);

/// The model itself, for one isolate.
class TinyModel {
  TinyModel._(this._l, this._m)
      : _new = _l.lookupFunction<_NewC, _NewD>('tinyasr_file_new'),
        _ctx = _l.lookupFunction<_CtxC, _CtxD>('tinyasr_file_set_context'),
        _push = _l.lookupFunction<_PushC, _PushD>('tinyasr_file_push'),
        _finish = _l.lookupFunction<_VoidC, _VoidD>('tinyasr_file_finish'),
        _next = _l.lookupFunction<_NextC, _NextC>('tinyasr_file_next'),
        _free = _l.lookupFunction<_VoidC, _VoidD>('tinyasr_file_free');

  final DynamicLibrary _l;
  final Pointer<Void> _m;
  final _NewD _new;
  final _CtxD _ctx;
  final _PushD _push;
  final _VoidD _finish, _free;
  final _NextC _next;

  /// Throws with the library's own reason when it can't be used.
  static TinyModel load(String model, String vad, {int threads = 2}) {
    final l = TinyAsr._open();
    if (l == null) throw StateError('no library');
    return using((a) {
      final err = a<Uint8>(512).cast<Utf8>();
      final Pointer<Void> m;
      if (Platform.isWindows) {
        // a user name in Persian is in the path: read here, given as bytes
        Pointer<Uint8> put(Uint8List b) => a<Uint8>(b.length)..asTypedList(b.length).setAll(0, b);
        final x = File(model).readAsBytesSync(), y = File(vad).readAsBytesSync();
        m = l.lookupFunction<_LoadC, _LoadD>('tinyasr_load')(put(x), x.length, put(y), y.length, err, 512);
      } else {
        m = l.lookupFunction<_LoadFileC, _LoadFileD>('tinyasr_load_file')(model.toNativeUtf8(allocator: a), vad.toNativeUtf8(allocator: a), err, 512);
      }
      if (m == nullptr) throw StateError(err.toDartString());
      l.lookupFunction<_ThreadsC, _ThreadsD>('tinyasr_set_threads')(m, threads); // more: barely faster, hotter
      return TinyModel._(l, m);
    });
  }

  /// 16 kHz samples → text. [names]: words of this shop it may expect. [quick]: while still speaking.
  String read(Float32List samples, {String names = '', bool quick = false}) => using((a) {
        final err = a<Uint8>(512).cast<Utf8>();
        final f = _new(_m, 'fa'.toNativeUtf8(allocator: a), quick ? 1 : 0, err, 512);
        if (f == nullptr) throw StateError(err.toDartString());
        try {
          if (names.isNotEmpty) _ctx(f, nullptr, names.toNativeUtf8(allocator: a), nullptr, 0);
          final p = a<Float>(samples.length)..asTypedList(samples.length).setAll(0, samples);
          _push(f, p, samples.length);
          _finish(f);
          final out = <String>[];
          for (var s = _next(f); s != nullptr; s = _next(f)) {
            for (final w in jsonDecode(s.toDartString()) as List) {
              final t = '${(w as Map)['text']}'.trim();
              if (t.isNotEmpty) out.add(t);
            }
          }
          return out.join(' ');
        } finally {
          _free(f);
        }
      });

  void free() => _l.lookupFunction<_VoidC, _VoidD>('tinyasr_free')(_m);
}
