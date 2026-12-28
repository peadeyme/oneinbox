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

  void _sleepLater() {
    _idle?.cancel();
    _idle = Timer(const Duration(minutes: 4), sleep);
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

  /// One piece (from [pieces]) → a sound file. Null: it couldn't.
  Future<String?> say(String piece, {double speed = 1}) async {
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

  /// 24 kHz, 16-bit, mono.
  static Uint8List wav(Float32List samples, int rate) {
    var peak = 0.0;
    for (final x in samples) {
      if (x.abs() > peak) peak = x.abs();
    }
    // the model speaks quietly: up to a normal loudness, never past the top
    final k = peak <= 0 ? 1.0 : math.min(0.95 / peak, 2.2);
    final n = samples.length;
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
      b.setInt16(44 + i * 2, (samples[i] * k * 32767).round().clamp(-32768, 32767).toInt(), Endian.little);
    }
    return b.buffer.asUint8List();
  }
}

/// The voice's own thread: loads both models once, then says every piece it's sent.
void _voiceWorker(List<Object?> args) {
  final out = args[0] as SendPort;
  final sherpa.OfflineTts tts;
  final VoiceReader reader;
  try {
    sherpa.initBindings();
    reader = VoiceReader(File(args[3] as String).readAsBytesSync());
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
      final sounds = soundsOf(m[1] as String, reader.read);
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
