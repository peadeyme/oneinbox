import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../net_type.dart';
import '../ops.dart';
import 'shenava_stt.dart';
import 'voice_reader.dart';
import 'voice_words.dart';

/// The assistant's voice on the phone itself (26-12): tiny-ava v2, one voice («صدای ۲», 28-12), about 43 MB, fetched
/// together with Shenava from Inzo's own server. Nothing of what it says leaves the phone.
///
/// It's loaded only when it's about to speak and let go a few minutes later.
class PhoneVoice {
  PhoneVoice._();
  static final I = PhoneVoice._();

  static const approxMb = 43;
  static const _model = 'inzo-voice.onnx', _tokens = 'inzo-voice.txt', _reading = 'inzo-g2p.bin';

  /// From /config «asst_voice»: which version the server has (0 = none) and each file's size there.
  static int serverVersion = 0;
  static Map<String, int> sizes = const {};

  /// Words the panel says are read wrong (written → said).
  static List<(String, String)> fixes = const [];

  static void configure(Object? v) {
    serverVersion = v is Map ? (v['v'] as num?)?.toInt() ?? 0 : 0;
    sizes = {
      if (v is Map && v['sizes'] is Map)
        for (final e in (v['sizes'] as Map).entries)
          if (e.value is num) '${e.key}': (e.value as num).toInt(),
    };
    fixes = [
      if (v is Map)
        for (final x in (v['fixes'] as List? ?? const []))
          if (x is Map && '${x['h'] ?? ''}'.isNotEmpty) ('${x['h']}', '${x['f'] ?? ''}'),
    ];
  }

  final state = ValueNotifier<SttModelState>(SttModelState.missing);
  bool get ready => state.value == SttModelState.ready;
  bool get canDownload => ShenavaStt.base != null && serverVersion > 0;

  /// Still to be fetched (the shared progress bar counts it).
  bool get wanted => canDownload && !ready;

  String? _dir;
  Future<String> _folder() async {
    _dir ??= '${(await getApplicationSupportDirectory()).path}/asst_voice';
    await Directory(_dir!).create(recursive: true);
    return _dir!;
  }

  int _have = 0;

  Future<void> check() async {
    if (state.value == SttModelState.downloading) return;
    final d = await _folder();
    final ok = File('$d/ok');
    _have = ok.existsSync() ? int.tryParse(ok.readAsStringSync().trim()) ?? 0 : 0;
    final all = [_model, _tokens, _reading].every((f) => File('$d/$f').existsSync());
    state.value = _have > 0 && all ? SttModelState.ready : SttModelState.missing;
  }

  bool get outdated => ready && serverVersion > _have;

  /// Fetches the three files; a cut one goes on from where it stopped. [onProgress]: 0…1.
  Future<bool> download({bool wifiOnly = true, void Function(double)? onProgress}) async {
    final base = ShenavaStt.base;
    if (base == null || serverVersion == 0 || state.value == SttModelState.downloading) return false;
    if (ready && !outdated) return true;
    if (wifiOnly && !NetType.wifi) return false;
    final d = await _folder();
    final version = serverVersion;
    final again = ready;
    if (again) await sleep();
    state.value = SttModelState.downloading;
    Ops.event('voice_dl', k: 'start');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      if (again) File('$d/ok').deleteSync();
      var done = 0;
      const parts = [(_tokens, 1), (_reading, 9), (_model, 35)]; // about their share of the whole
      for (final (f, share) in parts) {
        final to = File('$d/$f');
        final size = sizes[f] ?? 0;
        // here already, whole, from a try that stopped later
        if (again || !to.existsSync() || (size > 0 && to.lengthSync() != size)) {
          await ShenavaStt.fetch(client, '$base$f?v=$version', to, (x) => onProgress?.call((done + share * x) / 45), approx: share);
        }
        if (size > 0 && to.lengthSync() != size) {
          to.deleteSync();
          throw const FileSystemException('not whole');
        }
        done += share;
        onProgress?.call(done / 45);
      }
      await File('$d/ok').writeAsString('$version');
      _have = version;
      state.value = SttModelState.ready;
      Ops.event('voice_dl', k: 'done');
      return true;
    } catch (e) {
      state.value = SttModelState.failed;
      Ops.event('voice_dl', k: 'fail', v: '$e'.split('\n').first);
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> remove() async {
    await sleep();
    final d = await _folder();
    for (final f in ['ok', _model, _tokens, _reading, '$_model.part', '$_tokens.part', '$_reading.part']) {
      try {
        File('$d/$f').deleteSync();
      } catch (_) {}
    }
    try {
      for (final f in Directory(d).listSync().whereType<File>()) {
        if (f.path.split(Platform.pathSeparator).last.startsWith('said_')) f.deleteSync();
      }
    } catch (_) {}
    _have = 0;
    state.value = SttModelState.missing;
  }

  // ───────────── speaking, on its own thread ─────────────

  Isolate? _iso;
  SendPort? _to;
  ReceivePort? _from;
  Future<bool>? _warming;
  final _waiting = <int, Completer<String?>>{};
  int _next = 0;
  Timer? _idle;

  Future<bool> warm() {
    _idle?.cancel();
    if (!ready) return Future.value(false);
    if (_to != null) {
      _sleepLater();
      return Future.value(true);
    }
    return _warming ??= _spawn().whenComplete(() => _warming = null);
  }

  Future<bool> _spawn() async {
    final d = await _folder();
    final from = ReceivePort();
    final first = Completer<SendPort?>();
    from.listen((m) {
      if (m is SendPort) {
        if (!first.isCompleted) first.complete(m);
      } else if (m is List && m.length == 2) {
        _waiting.remove(m[0])?.complete(m[1] as String?);
      } else if (m == 'fail' && !first.isCompleted) {
        first.complete(null);
      }
    });
    try {
      _iso = await Isolate.spawn(_voiceWorker, [from.sendPort, '$d/$_model', '$d/$_tokens', '$d/$_reading']);
      final to = await first.future.timeout(const Duration(seconds: 30), onTimeout: () => null);
      if (to == null) throw StateError('no voice');
      _to = to;
      _from = from;
      _sleepLater();
      return true;
    } catch (_) {
      from.close();
      _iso?.kill();
      _iso = null;
      return false;
    }
  }

  /// It's wanted for a while yet (your half hour of voice): kept ready, so an answer doesn't wait for it to load.
  static bool Function()? keepReady;

  void _sleepLater() {
    _idle?.cancel();
    _idle = Timer(const Duration(minutes: 4), () => (keepReady?.call() ?? false) ? _sleepLater() : sleep());
  }

  Future<void> sleep() async {
    _idle?.cancel();
    _to?.send('bye');
    _to = null;
    _from?.close();
    _from = null;
    _iso = null;
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _waiting.clear();
  }

  /// The pieces [text] is said in, one after another.
  static List<String> pieces(String text) => clausesOf(sayable(text, fixes));

  /// The model has more speakers; Inzo's assistant is always this one («صدای ۲»).
  static const speaker = 2;

  // ───────────── what it says over and over ─────────────

  /// Fixed answers, the same for everyone: made once and kept, so they start at once. Nothing with a
  /// name, a number or a customer's words is ever kept.
  static const common = [
    'باشه', 'انجام شد', 'نوشتم؛ بفرستم؟', 'بفرستم؟', 'فرستادم', 'محصولش رو پیدا نکردم؛ اسمش رو کامل‌تر بگو', 'کدوم چت؟ اسمش رو بگو', 'چی بنویسم؟ متنش رو بگو', 'چی بنویسم؟', //
    'پیداش نکردم؛ اسمش رو یه بار دیگه بگو', 'پیام خوانده‌نشده‌ای نداری', 'پخشش می‌کنم', 'ویسی اینجا نیست', 'همه‌شون رو خوندم', 'نفهمیدم؛ یه جور دیگه بگو', 'موجودی همه‌ی محصول‌ها خوبه',
    'صدام تا نیم ساعت فعاله', 'خواهش می‌کنم! کار دیگه‌ای هست؟', 'تو این چت ویسی نیست', 'برای کی بفرستم؟ اسمش رو بگو', 'برای کدوم چت؟', 'اینم کارهای امروز', 'اینم رسیدها؛ تأیید با خودته',
    'این یکی رو هنوز بلد نیستم.', 'اول بگو پیام رو بخونم', 'الان نتونستم جواب بدم؛ یه بار دیگه بپرس', 'سفارش باز یا ارسال‌نشده‌ای نداری', 'خونده‌نشده‌ای نیست', 'باشه؛ همیشه گوش می‌دم', 'چیزی نشنیدم؛ دوباره بگو یا بنویس.',
  ];

  /// The pieces of [common] (as they're really said) → their number.
  static Map<String, int>? _fixed;
  static List<(String, String)>? _fixedFor;
  static Map<String, int> get fixed {
    if (_fixed == null || !identical(_fixedFor, fixes)) {
      final all = {for (final x in common) ...pieces(x)}.toList();
      _fixed = {for (var i = 0; i < all.length; i++) all[i]: i};
      _fixedFor = fixes;
    }
    return _fixed!;
  }

  /// Where a fixed piece is kept: another model, another speed or another correction is another file.
  Future<File?> _keptFile(String piece, double speed) async {
    if (!fixed.containsKey(piece)) return null;
    var h = 0x811c9dc5;
    for (final c in '$piece|$speed|$_have|$speaker'.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return File('${await _folder()}/said_${h.toRadixString(16)}.wav');
  }

  bool _making = false;

  /// Makes the fixed answers that aren't there yet, one after another, while it has nothing else to say.
  Future<void> makeCommon({double speed = 1}) async {
    if (_making || !ready) return;
    _making = true;
    try {
      final want = <String>{};
      for (final x in fixed.keys.toList()) {
        final f = await _keptFile(x, speed);
        if (f == null) continue;
        want.add(f.path);
        if (f.existsSync()) continue;
        if (!(keepReady?.call() ?? false)) return; // your half hour is over: the rest another time
        while (_waiting.isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        if (await say(x, speed: speed) == null) return;
      }
      // the ones of an older model or correction
      if (speed == 1) {
        for (final f in Directory(await _folder()).listSync().whereType<File>()) {
          final n = f.path.split(Platform.pathSeparator).last;
          if (n.startsWith('said_') && !want.any((x) => x.endsWith(n))) f.deleteSync();
        }
      }
    } catch (_) {
    } finally {
      _making = false;
    }
  }

  /// One piece (from [pieces]) → a sound file. Null: it couldn't.
  Future<String?> say(String piece, {double speed = 1}) async {
    if (!ready) return null;
    final kept = await _keptFile(piece, speed);
    if (kept != null && kept.existsSync()) return kept.path;
    final path = await _make(piece, speed);
    if (path == null || kept == null) return path;
    try {
      await File(path).copy('${kept.path}.new');
      await File('${kept.path}.new').rename(kept.path);
    } catch (_) {}
    return path;
  }

  Future<String?> _make(String piece, double speed) async {
    if (!await warm()) return null;
    final to = _to;
    if (to == null) return null;
    final id = _next++;
    final c = Completer<String?>();
    _waiting[id] = c;
    final dir = await getTemporaryDirectory();
    to.send([id, piece, speaker, speed, '${dir.path}/asst_say_${id % 24}_${DateTime.now().millisecondsSinceEpoch}.wav']);
    final path = await c.future.timeout(const Duration(seconds: 20), onTimeout: () => null);
    _waiting.remove(id);
    _sleepLater();
    return path;
  }

  /// Takes the sound files it made off the phone again (called when it stops talking).
  static Future<void> tidy() async {
    try {
      final dir = await getTemporaryDirectory();
      final old = DateTime.now().subtract(const Duration(minutes: 10));
      for (final f in dir.listSync().whereType<File>()) {
        if (f.path.split(Platform.pathSeparator).last.startsWith('asst_say_') && f.lastModifiedSync().isBefore(old)) f.deleteSync();
      }
    } catch (_) {}
  }

  /// The speaker needs a moment to wake up after listening: this much quiet first, so the first word is whole.
  static const leadMs = 220;

  /// [path] with [leadMs] of quiet in front (only the first piece of an answer needs it).
  static Future<String> withLead(String path) async {
    try {
      final b = await File(path).readAsBytes();
      if (b.length < 44) return path;
      final d = ByteData.sublistView(b);
      final add = d.getUint32(24, Endian.little) * leadMs ~/ 1000 * 2;
      final out = Uint8List(b.length + add)
        ..setRange(0, 44, b)
        ..setRange(44 + add, b.length + add, b, 44);
      ByteData.sublistView(out)
        ..setUint32(4, 36 + b.length - 44 + add, Endian.little)
        ..setUint32(40, b.length - 44 + add, Endian.little);
      final dir = await getTemporaryDirectory();
      final to = File('${dir.path}/asst_say_first_${DateTime.now().microsecondsSinceEpoch}.wav');
      await to.writeAsBytes(out);
      return to.path;
    } catch (_) {
      return path;
    }
  }

  /// 24 kHz, 16-bit, mono.
  static Uint8List wav(Float32List samples, int rate) {
    var peak = 0.0;
    for (final x in samples) {
      if (x.abs() > peak) peak = x.abs();
    }
    // the model speaks quietly: up to a normal loudness, never past the top (the only place it's made louder)
    final k = peak <= 0 ? 1.0 : math.min(0.95 / peak, 3.0);
    final n = samples.length;
    // in and out softly, no click
    final soft = math.min(rate ~/ 125, n ~/ 2);
    double edge(int i) => soft == 0 ? 1 : math.min(1, math.min((i + 1) / soft, (n - i) / soft));
    final b = ByteData(44 + n * 2);
    void tag(int at, String s) {
      for (var i = 0; i < 4; i++) {
        b.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    tag(0, 'RIFF');
    b.setUint32(4, 36 + n * 2, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little);
    b.setUint16(22, 1, Endian.little);
    b.setUint32(24, rate, Endian.little);
    b.setUint32(28, rate * 2, Endian.little);
    b.setUint16(32, 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    b.setUint32(40, n * 2, Endian.little);
    for (var i = 0; i < n; i++) {
      b.setInt16(44 + i * 2, (samples[i] * k * edge(i) * 32767).round().clamp(-32768, 32767).toInt(), Endian.little);
    }
    return b.buffer.asUint8List();
  }
}

/// The voice's own thread: loads both models once, then says every piece it's sent.
void _voiceWorker(List<Object?> args) {
  final out = args[0] as SendPort;
  final sherpa.OfflineTts tts;
  final VoiceReader reader;
  final String Function(String) how;
  try {
    sherpa.initBindings();
    reader = VoiceReader(File(args[3] as String).readAsBytesSync());
    final read = <String, String>{}; // what it read a moment ago (in memory only)
    how = (x) {
      if (read.length > 200) read.clear();
      return read[x] ??= reader.read(x);
    };
    tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
      model: sherpa.OfflineTtsModelConfig(
        vits: sherpa.OfflineTtsVitsModelConfig(model: args[1] as String, tokens: args[2] as String),
        numThreads: 2,
        debug: false,
      ),
      silenceScale: 1,
    ));
  } catch (_) {
    out.send('fail');
    return;
  }
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  inbox.listen((m) {
    if (m == 'bye') {
      tts.free();
      inbox.close();
      Isolate.exit();
    }
    if (m is! List || m.length != 5) return;
    String? path;
    try {
      final sounds = soundsOf(m[1] as String, how);
      if (sounds.isNotEmpty) {
        // each sound is one made-up letter for the engine (tools/voice/export_models.py)
        final a = tts.generateWithConfig(
          text: '',
          config: sherpa.OfflineTtsGenerationConfig(sid: m[2] as int, speed: m[3] as double, silenceScale: 1, phonemeCodepoints: [
            [for (final s in sounds) 0xE000 + 16 + s],
          ]),
        );
        if (a.samples.isNotEmpty) {
          File(m[4] as String).writeAsBytesSync(PhoneVoice.wav(a.samples, a.sampleRate));
          path = m[4] as String;
        }
      }
    } catch (_) {}
    out.send([m[0], path]);
  });
}
