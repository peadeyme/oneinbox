import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../tools.dart';

/// Voice typing through Inzo's server, for phones whose own recogniser has no Persian
/// (iPhone): while you speak, what you've said in this breath goes to the server every
/// ~1.2 s and comes back as text, so the words appear in short steps. A pause closes
/// the breath (it's sent once more, its text kept) and the next one starts.
class ServerStt {
  ServerStt._();
  static final I = ServerStt._();

  static const _rate = 16000;
  static const _bytesPerSec = _rate * 2;
  static const _every = Duration(milliseconds: 1200);
  static const _quietToClose = Duration(milliseconds: 700);
  static const _maxBreath = 12; // seconds; longer is closed anyway

  /// The server can write voice (admin › features).
  bool get available => Tools.voiceText;

  AudioRecorder? _rec;
  StreamSubscription<Uint8List>? _audio;
  Timer? _tick;
  String _lang = 'fa';
  void Function(String text)? _onWords;

  /// Text of the closed breaths, and of the open one so far.
  final _done = <String>[];
  String _open = '';
  BytesBuilder _breath = BytesBuilder(copy: false);
  int _sentLen = 0;
  bool _spoke = false;
  DateTime? _quietSince;
  Future<void> _chain = Future.value();
  bool _busy = false;
  int _breathNo = 0;
  String? _dir;
  int _n = 0;

  String get text => [..._done, if (_open.isNotEmpty) _open].join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<bool> start(String lang, {required void Function(String text) onWords, void Function(double level)? onLevel}) async {
    if (_rec != null || !available) return false;
    _lang = lang;
    _onWords = onWords;
    _done.clear();
    _open = '';
    _breath = BytesBuilder(copy: false);
    _sentLen = 0;
    _spoke = false;
    _quietSince = null;
    _chain = Future.value();
    _busy = false;
    try {
      _dir ??= (await getTemporaryDirectory()).path;
      final rec = AudioRecorder();
      if (!await rec.hasPermission()) return false;
      final stream = await rec.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: _rate, numChannels: 1));
      _rec = rec;
      _audio = stream.listen((b) {
        _breath.add(b);
        final l = level(b);
        onLevel?.call(l);
        _watchQuiet(l);
      });
      _tick = Timer.periodic(_every, (_) => _peek());
      return true;
    } catch (_) {
      await cancel();
      return false;
    }
  }

  void _watchQuiet(double l) {
    final now = DateTime.now();
    if (l > 0.08) {
      _spoke = true;
      _quietSince = null;
    } else if (_spoke) {
      _quietSince ??= now;
    }
    final secs = _breath.length / _bytesPerSec;
    final paused = _quietSince != null && now.difference(_quietSince!) >= _quietToClose && secs > 1.2;
    if (paused || secs >= _maxBreath) _close();
  }

  /// Every ~1.2 s: what's been said in this breath so far (skipped while one is on its way).
  void _peek() {
    if (_busy || _rec == null || !_spoke) return;
    final len = _breath.length;
    if (len - _sentLen < _bytesPerSec * 0.4 || len < _bytesPerSec * 0.6) return;
    _sentLen = len;
    final pcm = _breath.toBytes();
    final no = _breathNo;
    _busy = true;
    _send(pcm).then((t) {
      _busy = false;
      // the breath may have closed meanwhile: its text is kept there, not here
      if (t != null && _rec != null && no == _breathNo) {
        _open = t;
        _onWords?.call(text);
      }
    });
  }

  /// A pause: this breath is sent whole once more and kept.
  void _close() {
    final pcm = _breath.takeBytes();
    _breathNo++;
    _breath = BytesBuilder(copy: false);
    _sentLen = 0;
    _spoke = false;
    _quietSince = null;
    if (pcm.length < _bytesPerSec * 0.5) return;
    final slot = _done.length;
    _done.add(_open); // its live text until the final one is back
    _open = '';
    _chain = _chain.then((_) async {
      final t = await _send(pcm);
      if (t != null && slot < _done.length) _done[slot] = t;
      _onWords?.call(text);
    });
  }

  Future<String?> _send(Uint8List pcm) async {
    final path = '$_dir/live_${DateTime.now().millisecondsSinceEpoch}_${_n++}.wav';
    try {
      await File(path).writeAsBytes(_wav(pcm), flush: true);
      final t = await Tools.transcribe('live', path, language: _lang, keep: false, live: true);
      return t.trim();
    } catch (_) {
      return null;
    } finally {
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
  }

  /// Let go: the last breath is written and everything said comes back.
  Future<String> stop() async {
    _tick?.cancel();
    _tick = null;
    await _audio?.cancel();
    _audio = null;
    final rec = _rec;
    _rec = null;
    try {
      await rec?.stop();
      rec?.dispose();
    } catch (_) {}
    _spoke = true;
    _close();
    try {
      await _chain.timeout(const Duration(seconds: 12));
    } catch (_) {}
    final t = text;
    _onWords = null;
    return t;
  }

  Future<void> cancel() async {
    _tick?.cancel();
    _tick = null;
    await _audio?.cancel();
    _audio = null;
    final rec = _rec;
    _rec = null;
    _onWords = null;
    try {
      await rec?.stop();
      rec?.dispose();
    } catch (_) {}
    _done.clear();
    _open = '';
  }

  /// Loudness of a PCM16 chunk, 0…1.
  static double level(Uint8List b) {
    if (b.length < 4) return 0;
    final d = ByteData.sublistView(b);
    final n = b.length ~/ 2;
    var sum = 0.0;
    var c = 0;
    for (var i = 0; i < n; i += 4) {
      final v = d.getInt16(i * 2, Endian.little) / 32768;
      sum += v * v;
      c++;
    }
    return (math.sqrt(sum / c) * 6).clamp(0.0, 1.0);
  }

  static Uint8List _wav(Uint8List pcm) {
    final h = ByteData(44);
    void s(int o, String t) {
      for (var i = 0; i < 4; i++) {
        h.setUint8(o + i, t.codeUnitAt(i));
      }
    }

    s(0, 'RIFF');
    h.setUint32(4, 36 + pcm.length, Endian.little);
    s(8, 'WAVE');
    s(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, 1, Endian.little);
    h.setUint32(24, _rate, Endian.little);
    h.setUint32(28, _bytesPerSec, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    s(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    return (BytesBuilder()
          ..add(h.buffer.asUint8List())
          ..add(pcm))
        .toBytes();
  }
}
