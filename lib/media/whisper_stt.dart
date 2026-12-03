import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:whisper_ggml/whisper_ggml.dart';

import '../net_type.dart';

/// Where the on-phone voice model is.
enum SttModelState { missing, downloading, ready, failed }

/// Voice typing on the phone itself, for phones whose own recogniser can't write
/// Persian (iPhone): OpenAI's Whisper (the «small» model, compressed) runs on the
/// phone — the words come in while you speak, nothing leaves the phone, no waiting
/// for a server. The model (~190 MB) is fetched once on Wi-Fi after install.
class WhisperStt {
  WhisperStt._();
  static final I = WhisperStt._();

  static const fileName = 'ggml-small-q5_1.bin';
  static const approxMb = 190;
  /// The model's address; the server can point it to a closer copy (config «stt_model_url»).
  static String url = 'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$fileName';

  final state = ValueNotifier<SttModelState>(SttModelState.missing);
  /// 0…1 while downloading.
  final progress = ValueNotifier<double>(0);

  String? _dir;
  Future<String> _path() async {
    _dir ??= '${(await getApplicationSupportDirectory()).path}/stt';
    await Directory(_dir!).create(recursive: true);
    return '$_dir/$fileName';
  }

  /// Looks at what's on the phone (call once at start).
  Future<void> check() async {
    if (state.value == SttModelState.downloading) return;
    final p = await _path();
    state.value = File('$p.ok').existsSync() && File(p).existsSync() ? SttModelState.ready : SttModelState.missing;
  }

  bool get ready => state.value == SttModelState.ready;

  /// Fetches the model (resumes a cut download). [wifiOnly]: waits for Wi-Fi.
  Future<void> download({bool wifiOnly = true}) async {
    if (state.value == SttModelState.downloading || ready) return;
    if (wifiOnly && !NetType.wifi) return;
    state.value = SttModelState.downloading;
    final p = await _path();
    final part = File('$p.part');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      var have = part.existsSync() ? part.lengthSync() : 0;
      final req = await client.getUrl(Uri.parse(url));
      if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
      final res = await req.close();
      if (res.statusCode == 200) {
        have = 0; // the server sent it all again
      } else if (res.statusCode != 206) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      final total = have + (res.contentLength > 0 ? res.contentLength : approxMb * 1024 * 1024);
      final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var got = have;
      var shown = 0.0;
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        final f = got / total;
        if (f - shown > 0.005) {
          shown = f;
          progress.value = f.clamp(0.0, 1.0);
        }
      }
      await sink.close();
      if (part.lengthSync() < 100 * 1024 * 1024) throw const FileSystemException('too small');
      await part.rename(p);
      await File('$p.ok').writeAsString(DateTime.now().toIso8601String());
      progress.value = 1;
      state.value = SttModelState.ready;
    } catch (_) {
      state.value = SttModelState.failed;
    } finally {
      client.close(force: true);
    }
  }

  /// Fetch it again (a newer copy).
  Future<void> update() async {
    await remove();
    await download(wifiOnly: false);
  }

  Future<void> remove() async {
    final p = await _path();
    for (final f in [p, '$p.ok', '$p.part']) {
      try {
        File(f).deleteSync();
      } catch (_) {}
    }
    progress.value = 0;
    state.value = SttModelState.missing;
  }

  // ───────────── live ─────────────

  AudioRecorder? _rec;
  WhisperLiveSession? _session;
  StreamSubscription<Uint8List>? _audio;
  StreamSubscription<String>? _partials;
  String _words = '';

  /// Starts listening. False: the model isn't here or the mic can't start.
  Future<bool> start(String lang, {required void Function(String text) onWords, void Function(double level)? onLevel}) async {
    if (!ready || _session != null) return false;
    _words = '';
    try {
      final rec = AudioRecorder();
      if (!await rec.hasPermission()) return false;
      final session = await startWhisperLiveSession(
        modelPath: await _path(),
        lang: lang,
        keepModelLoaded: true, // the next go starts at once
        threads: math.max(2, math.min(4, Platform.numberOfProcessors - 2)),
        initialPrompt: lang == 'fa' ? 'سلام، بله موجوده. قیمتش چنده؟ ارسال فردا انجام می‌شه.' : null,
      );
      final stream = await rec.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1));
      _rec = rec;
      _session = session;
      _partials = session.partials.listen((t) {
        _words = _clean(t);
        onWords(_words);
      }, onError: (_) {});
      _audio = stream.listen((b) {
        session.feed(b);
        if (onLevel != null) onLevel(_level(b));
      });
      return true;
    } catch (_) {
      await cancel();
      return false;
    }
  }

  Future<String> stop() async {
    final rec = _rec, s = _session;
    _rec = null;
    _session = null;
    await _audio?.cancel();
    _audio = null;
    try {
      await rec?.stop();
      rec?.dispose();
    } catch (_) {}
    var t = _words;
    try {
      if (s != null) t = _clean(await s.stop().timeout(const Duration(seconds: 8), onTimeout: () => _words));
    } catch (_) {}
    await _partials?.cancel();
    _partials = null;
    return t.trim();
  }

  Future<void> cancel() async {
    await stop();
    _words = '';
  }

  /// Whisper writes «[music]», «(laughs)» for non-speech: not words.
  static String _clean(String t) => t.replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Loudness of a PCM16 chunk, 0…1.
  static double _level(Uint8List b) {
    if (b.length < 2) return 0;
    final d = ByteData.sublistView(b);
    var sum = 0.0;
    final n = b.length ~/ 2;
    for (var i = 0; i < n; i += 4) {
      final v = d.getInt16(i * 2, Endian.little) / 32768;
      sum += v * v;
    }
    final rms = math.sqrt(sum / (n / 4));
    return (rms * 6).clamp(0.0, 1.0);
  }
}
