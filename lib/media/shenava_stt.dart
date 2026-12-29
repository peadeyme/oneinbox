import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'name_bias.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;
import '../ops.dart';

import '../net_type.dart';
import 'persian_text.dart';
import 'tiny_asr.dart';
import 'voice_model.dart';

/// Where the on-phone voice model is.
enum SttModelState { missing, downloading, ready, failed }

/// Persian voice typing on the phone itself, with «Shenava Koochik» — a Persian speech
/// model small enough for a phone (~126 MB) that wrote our shop voices best of the
/// on-phone ones we tried. Nothing leaves the phone and nothing waits for a server:
/// what you've said is read again every ~⅓ s while you talk, so the words come in live.
///
/// The model is fetched once from Inzo's server (config «shenava_url»), on Wi-Fi.
class ShenavaStt {
  ShenavaStt._();
  static final I = ShenavaStt._();

  static const modelFile = 'shenava-koochik-int8.onnx';
  static const tokensFile = 'shenava-tokens.txt';
  static const shenavaMb = 126;

  /// The size of the one this phone gets (or has).
  static int get approxMb => I.tiny || (!I.ready && TinyAsr.wanted) ? TinyAsr.approxMb : shenavaMb;

  /// 29-12: TinyASR does the writing (else Shenava).
  bool tiny = false;

  /// Folder on Inzo's server that holds both files (ends with «/»), from /config.
  static String? base;

  final state = ValueNotifier<SttModelState>(SttModelState.missing);
  /// 0…1 while downloading.
  final progress = ValueNotifier<double>(0);

  /// 26-12: the one bar for everything on its way (this and the assistant's voice); null = nothing.
  final all = ValueNotifier<double?>(null);

  /// What's still to come, in MB.
  static int get leftMb => (I.ready ? 0 : approxMb) + (PhoneVoice.I.wanted ? PhoneVoice.approxMb : 0);

  void _bar(double stt, double voice, bool both) =>
      all.value = both ? (stt * approxMb + voice * PhoneVoice.approxMb) / (approxMb + PhoneVoice.approxMb) : stt;

  /// The assistant's voice, after this one (or alone, when this one was already here).
  Future<void> _voiceToo({required bool wifiOnly, required bool after}) async {
    final v = PhoneVoice.I;
    await v.check();
    if (v.wanted || v.outdated) await v.download(wifiOnly: wifiOnly, onProgress: (f) {
        after ? _bar(1, f, true) : _bar(f, 0, false);
      });
    all.value = null;
  }

  /// Only the voice (Shenava is here already).
  Future<void> voiceOnly({bool wifiOnly = true}) async {
    if (state.value == SttModelState.downloading || PhoneVoice.I.state.value == SttModelState.downloading) return;
    await _voiceToo(wifiOnly: wifiOnly, after: false);
  }

  String? _dir;
  Future<String> _folder() async {
    _dir ??= '${(await getApplicationSupportDirectory()).path}/shenava';
    await Directory(_dir!).create(recursive: true);
    return _dir!;
  }

  bool get ready => state.value == SttModelState.ready;

  /// The model version the panel published (config «shenava_ver»).
  static int serverVersion = 1;

  /// X6: words the model keeps getting wrong, fixed at once (panel › صدا › اصلاح فوری).
  static List<(String, String)> fixes = const [];

  /// Applies [fixes] to whole words of [t].
  static String fix(String t) {
    if (t.isEmpty) return t;
    var out = NameBias.brandText(t);
    for (final (h, f) in fixes) {
      out = out.replaceAllMapped(RegExp('(^|[\\s،,.!؟?])${RegExp.escape(h)}(?=\$|[\\s،,.!؟?])'), (m) => '${m[1]}$f');
    }
    return out;
  }

  /// The version on this phone (0 = none yet), shown in Settings.
  int have = 0;
  int _readVer(String d) {
    final f = File('$d/ver');
    return f.existsSync() ? int.tryParse(f.readAsStringSync().trim()) ?? 1 : 1;
  }

  /// The model here is older than the one on the server.
  Future<bool> outdated() async {
    if (tiny) return TinyAsr.wanted && this.have < TinyAsr.version;
    // whoever has Shenava: the smaller, better one comes on Wi-Fi; Shenava stays until that's sure
    if (TinyAsr.wanted) return true;
    final d = await _folder();
    final f = File('$d/ver');
    final have = f.existsSync() ? int.tryParse(f.readAsStringSync().trim()) ?? 1 : 1;
    return have < serverVersion;
  }
  /// The newest version of the model in use (shown in Settings).
  int get newest => tiny ? TinyAsr.version : serverVersion;
  bool get canDownload => base != null;

  /// Looks at what's on the phone (once at start).
  Future<void> check() async {
    if (state.value == SttModelState.downloading) return;
    final d = await _folder();
    final t = await TinyAsr.have();
    final was = tiny;
    tiny = t > 0;
    if (tiny != was && _to != null) await sleep(); // the other one from now on
    if (tiny) {
      have = t;
      state.value = SttModelState.ready;
      return;
    }
    final ok = File('$d/ok').existsSync() && File('$d/$modelFile').existsSync() && File('$d/$tokensFile').existsSync();
    have = ok ? _readVer(d) : 0;
    state.value = ok ? SttModelState.ready : SttModelState.missing;
  }

  /// Fetches the model (a cut download goes on where it stopped). [wifiOnly]: only on Wi-Fi.
  Future<void> download({bool wifiOnly = true}) async {
    if (state.value == SttModelState.downloading || ready || base == null) return;
    if (wifiOnly && !NetType.wifi) return;
    state.value = SttModelState.downloading;
    progress.value = 0;
    Ops.event('stt_dl', k: 'start');
    final d = await _folder();
    await PhoneVoice.I.check();
    final both = PhoneVoice.I.wanted;
    _bar(0, 0, both);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      if (TinyAsr.wanted) {
        await TinyAsr.fetch(client, base!, (f) {
          progress.value = f;
          _bar(f, 0, both);
        });
        tiny = true;
        have = TinyAsr.version;
        progress.value = 1;
        state.value = SttModelState.ready;
        Ops.event('stt_dl', k: 'done', v: 'tiny', num: TinyAsr.approxMb);
        unawaited(warm());
        unawaited(_voiceToo(wifiOnly: wifiOnly, after: true));
        return;
      }
      await _fetch(client, '$base$tokensFile', File('$d/$tokensFile'), null);
      await _fetch(client, '$base$modelFile', File('$d/$modelFile'), (f) {
        progress.value = f;
        _bar(f, 0, both);
      });
      if (File('$d/$modelFile').lengthSync() < 60 * 1024 * 1024) throw const FileSystemException('too small');
      await File('$d/ok').writeAsString(DateTime.now().toIso8601String());
      await File('$d/ver').writeAsString('$serverVersion');
      have = serverVersion;
      progress.value = 1;
      state.value = SttModelState.ready;
      Ops.event('stt_dl', k: 'done', num: File('$d/$modelFile').lengthSync() ~/ 1048576);
      unawaited(warm()); // usable right away, no restart
      // (typing by voice works from here on; the assistant's voice goes on behind it)
      unawaited(_voiceToo(wifiOnly: wifiOnly, after: true));
    } catch (e) {
      all.value = null;
      state.value = SttModelState.failed;
      Ops.event('stt_dl', k: 'fail', v: '$e'.split('\n').first);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _fetch(HttpClient client, String url, File to, void Function(double)? onProgress) => fetch(client, url, to, onProgress);

  /// A file into [to]; a cut one goes on where it stopped. [approx]: its size in MB, for the bar.
  static Future<void> fetch(HttpClient client, String url, File to, void Function(double)? onProgress, {int approx = shenavaMb}) async {
    final part = File('${to.path}.part');
    var have = part.existsSync() ? part.lengthSync() : 0;
    final req = await client.getUrl(Uri.parse(url));
    if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
    final res = await req.close();
    if (res.statusCode == 200) {
      have = 0;
    } else if (res.statusCode != 206) {
      throw HttpException('HTTP ${res.statusCode}');
    }
    final total = have + (res.contentLength > 0 ? res.contentLength : approx * 1024 * 1024);
    final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    var got = have;
    var shown = 0.0;
    await for (final chunk in res) {
      sink.add(chunk);
      got += chunk.length;
      final f = got / total;
      if (onProgress != null && f - shown > 0.005) {
        shown = f;
        onProgress(f.clamp(0.0, 1.0));
      }
    }
    await sink.close();
    await part.rename(to.path);
  }

  bool _tinyComing = false;

  /// TinyASR behind what works now: nothing stops while it comes, and a cut download changes nothing.
  Future<void> _tinyToo() async {
    if (_tinyComing || base == null) return;
    _tinyComing = true;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      Ops.event('stt_dl', k: 'start', v: 'tiny');
      await TinyAsr.fetch(client, base!, (f) => all.value = f);
      if (!_on) await sleep();
      await check();
      Ops.event('stt_dl', k: 'done', v: 'tiny', num: TinyAsr.approxMb);
    } catch (e) {
      Ops.event('stt_dl', k: 'fail', v: 'tiny ${'$e'.split('\n').first}');
    } finally {
      all.value = null;
      _tinyComing = false;
      client.close(force: true);
    }
  }

  Future<void> update() async {
    if (TinyAsr.wanted) {
      if (!tiny || have < TinyAsr.version) await _tinyToo();
      return;
    }
    // 16-12: only what changed (a small patch), when the server has one for this step;
    // otherwise (or if anything doesn't add up) the whole model, as before
    if (await _patchUpdate()) return;
    await remove();
    await download(wifiOnly: false);
  }

  /// Applies `shenava-patch-<have>-<new>.bin` to the model already here. The patch says
  /// the exact old and new file (length + SHA-256); both are checked, so a wrong or
  /// half patch never replaces a working model. True: the new model is ready.
  Future<bool> _patchUpdate() async {
    if (base == null || state.value == SttModelState.downloading) return false;
    final d = await _folder();
    final verF = File('$d/ver');
    final have = verF.existsSync() ? int.tryParse(verF.readAsStringSync().trim()) ?? 1 : 1;
    final want = serverVersion;
    final model = File('$d/$modelFile');
    if (want <= have || !model.existsSync()) return false;
    final patch = File('$d/patch-$have-$want.bin');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    state.value = SttModelState.downloading;
    progress.value = 0;
    try {
      // a missing patch (404) is normal: then the whole model
      final head = await (await client.headUrl(Uri.parse('${base}shenava-patch-$have-$want.bin'))).close();
      await head.drain<void>();
      if (head.statusCode != 200) {
        state.value = SttModelState.ready;
        return false;
      }
      Ops.event('stt_dl', k: 'patch', v: '$have-$want');
      await _fetch(client, '${base}shenava-patch-$have-$want.bin', patch, (f) => all.value = progress.value = f * 0.9);
      await sleep(); // the model file is about to change
      final ok = await Isolate.run(() => _applyPatch(model.path, patch.path, '${model.path}.new'));
      if (!ok) throw const FileSystemException('patch does not match');
      await _fetch(client, '$base$tokensFile', File('$d/$tokensFile.new'), null);
      File('${model.path}.new').renameSync(model.path);
      File('$d/$tokensFile.new').renameSync('$d/$tokensFile');
      await verF.writeAsString('$want');
      this.have = want;
      progress.value = 1;
      state.value = SttModelState.ready;
      Ops.event('stt_dl', k: 'patched', num: patch.lengthSync() ~/ 1048576);
      unawaited(warm());
      return true;
    } catch (e) {
      Ops.event('stt_dl', k: 'patch_fail', v: '$e'.split('\n').first);
      for (final f in ['${model.path}.new', '$d/$tokensFile.new']) {
        try {
          File(f).deleteSync();
        } catch (_) {}
      }
      state.value = SttModelState.ready; // the old model still works; the caller fetches the whole one
      return false;
    } finally {
      all.value = null;
      try {
        if (patch.existsSync()) patch.deleteSync();
      } catch (_) {}
      client.close(force: true);
    }
  }

  /// Patch format (written by tools/shenava-train/make_patch.py), little-endian:
  /// 'IZP1' · old length u64 · old SHA-256 (32) · new length u64 · new SHA-256 (32) ·
  /// count u32 · count × (offset u64 · length u32 · bytes). The new file = the old one with
  /// those byte ranges replaced (same length; training changes values, not the layout).
  static Future<bool> _applyPatch(String oldPath, String patchPath, String outPath) async {
    final p = File(patchPath).readAsBytesSync();
    final bd = ByteData.sublistView(p);
    if (p.length < 84 || String.fromCharCodes(p.sublist(0, 4)) != 'IZP1') return false;
    final oldLen = bd.getUint64(4, Endian.little);
    final oldSha = p.sublist(12, 44);
    final newLen = bd.getUint64(44, Endian.little);
    final newSha = p.sublist(52, 84);
    final old = File(oldPath);
    if (old.lengthSync() != oldLen || oldLen != newLen) return false;
    if (!_same(await _sha(old), oldSha)) return false;
    old.copySync(outPath);
    final out = File(outPath).openSync(mode: FileMode.append);
    try {
      final count = bd.getUint32(84, Endian.little);
      var at = 88;
      for (var i = 0; i < count; i++) {
        final off = bd.getUint64(at, Endian.little);
        final len = bd.getUint32(at + 8, Endian.little);
        at += 12;
        if (at + len > p.length || off + len > newLen) return false;
        out.setPositionSync(off);
        out.writeFromSync(p, at, at + len);
        at += len;
      }
    } finally {
      out.closeSync();
    }
    if (!_same(await _sha(File(outPath)), newSha)) return false;
    return true;
  }

  static Future<List<int>> _sha(File f) async => (await sha256.bind(f.openRead()).first).bytes;

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> remove() async {
    await sleep();
    await TinyAsr.remove();
    tiny = false;
    final d = await _folder();
    for (final f in [modelFile, tokensFile, '$modelFile.part', '$tokensFile.part', 'ok', 'ver']) {
      try {
        File('$d/$f').deleteSync();
      } catch (_) {}
    }
    have = 0;
    progress.value = 0;
    state.value = SttModelState.missing;
  }

  // ───────────── the model, on its own thread ─────────────

  Isolate? _iso;
  SendPort? _to;
  ReceivePort? _from;
  Future<bool>? _warming;
  final _waiting = <int, Completer<String?>>{};
  int _nextId = 0;
  Timer? _idle;

  /// Loads the model so the first words come at once (opening a chat is a good moment).
  /// Loaded and ready to write right now (no wait).
  bool get warmNow => _to != null;

  Future<bool> warm() {
    _idle?.cancel();
    if (!ready) return Future.value(false);
    if (_to != null) return Future.value(true);
    return _warming ??= _spawn().whenComplete(() => _warming = null);
  }

  Future<bool> _spawn() async {
    final d = await _folder();
    final from = ReceivePort();
    final first = Completer<SendPort?>();
    from.listen((m) {
      if (m is SendPort) {
        first.complete(m);
      } else if (m is List && m.length == 2) {
        _waiting.remove(m[0])?.complete(m[1] as String?);
      } else if (m == 'fail' && !first.isCompleted) {
        first.complete(null);
      }
    });
    final small = tiny;
    try {
      final td = small ? await TinyAsr.folder() : d;
      _iso = await Isolate.spawn(_worker, small ? [from.sendPort, '$td/${TinyAsr.modelFile}', '$td/${TinyAsr.vadFile}', true] : [from.sendPort, '$d/$modelFile', '$d/$tokensFile', false]);
      final to = await first.future.timeout(const Duration(seconds: 30), onTimeout: () => null);
      if (to == null) throw StateError('no model');
      _to = to;
      _from = from;
      return true;
    } catch (_) {
      from.close();
      _iso?.kill();
      _iso = null;
      if (small) {
        // it won't start on this phone: back to Shenava, if it's still here (else it comes with the next check)
        TinyAsr.broken = true;
        Ops.event('stt_dl', k: 'fail', v: 'tiny load');
        await check();
        return ready && await _spawn();
      }
      return false;
    }
  }

  /// Lets the model go after a long while unused (it holds ~200 MB, but loaded it
  /// costs no battery; loading again is what makes the first words slow).
  void _sleepLater() {
    _idle?.cancel();
    _idle = Timer(const Duration(minutes: 20), sleep);
  }

  Future<void> sleep() async {
    _idle?.cancel();
    _to?.send('bye');
    _to = null;
    _from?.close();
    _from = null;
    _iso = null;
    for (final c in _waiting.values) {
      c.complete(null);
    }
    _waiting.clear();
  }

  /// Silence added around every piece read: the model drops a word's last sound when
  /// the audio stops right on it (tested 13-12: «تومنه» → «توم» without, right with).
  static const _padLead = _rate * 15 ~/ 100, _padTail = _rate * 45 ~/ 100;

  Future<String?> _decode(Float32List voice, {bool live = false}) async {
    final to = _to;
    if (to == null) return null;
    final samples = Float32List(voice.length + _padLead + _padTail)..setAll(_padLead, voice);
    final id = _nextId++;
    final c = Completer<String?>();
    _waiting[id] = c;
    to.send([id, TransferableTypedData.fromList([samples]), live, tiny ? NameBias.hints() : '']);
    return c.future;
  }

  // ───────────── a whole voice message ─────────────

  /// The text of a recorded voice (16 kHz mono PCM, 16-bit), on the phone: free and
  /// about as fast as playing it. Long voices are read in pieces cut at the quietest
  /// moment near every ~8 s. Null: the model isn't here or couldn't read it.
  Future<String?> transcribePcm(Uint8List pcm) async {
    if (!ready || !await warm()) return null;
    _idle?.cancel();
    try {
      final n = pcm.length ~/ 2;
      if (n < _rate * 0.4) return '';
      final all = _float(pcm);
      final parts = <String>[];
      var from = 0;
      while (from < n) {
        var to = n;
        if (n - from > _rate * 9) {
          // the quietest 20 ms between 6 and 8.5 s
          final a = from + _rate * 6, b = from + (_rate * 8.5).round();
          var best = b, bestE = double.infinity;
          for (var i = a; i + 320 < b; i += 160) {
            var e = 0.0;
            for (var j = i; j < i + 320; j++) {
              e += all[j] * all[j];
            }
            if (e < bestE) {
              bestE = e;
              best = i + 160;
            }
          }
          to = best;
        }
        final raw = await _decode(Float32List.sublistView(all, from, to));
        if (raw == null) return parts.isEmpty ? null : _words(parts.join(' ')).join(' ');
        final t = _words(raw).join(' ');
        if (t.isNotEmpty) parts.add(t);
        from = to;
      }
      return noDot(parts.join(' ').trim());
    } catch (_) {
      return null;
    } finally {
      _sleepLater();
    }
  }

  // ───────────── live ─────────────
  // A «breath» is what you say until a short pause. While it's open it's read again
  // every ~⅓ s; at the pause it's read once more, whole, and kept.

  static const _rate = 16000;
  static const _bytesPerSec = _rate * 2;
  static const _quietToClose = Duration(milliseconds: 600);

  /// The assistant (13-12): whole sentences — never cut in the middle on a tiny dip
  /// (that split words and the second half was misheard); at the end the whole thing is
  /// read once more in one go. Set before [begin].
  bool sentences = false;
  final BytesBuilder _all = BytesBuilder(copy: false);

  /// Test mode: the exact audio the model got, kept so it can be sent to Inzo.
  Uint8List lastAudio = Uint8List(0);

  /// What has been said so far in this sentence (16 kHz, 16-bit).
  Uint8List get audioNow => _all.toBytes();
  /// Past this, a short dip in the voice (between words) is enough to close the breath,
  /// so what's read again stays a few seconds long — quick to read, cool phone.
  static const _softBreath = 4.0;
  static const _shortQuiet = Duration(milliseconds: 160);
  static const _maxBreath = 8;

  /// The room's noise level (0–1, learnt while listening) and the level a voice must pass.
  double _floor = 0.02;
  double get _gate => math.max(0.05, _floor * 2.2 + 0.03);
  /// How loud the room is now (0–1), for the listening ring.
  double get roomNoise => _floor;

  void Function(String text, int stable)? _onWords;
  final _done = <String>[];
  /// The open breath: words that stopped changing, and the latest reading.
  List<String> _locked = const [];
  List<String> _shown = const [];
  final _recent = <List<String>>[];
  BytesBuilder _breath = BytesBuilder(copy: false);
  int _readLen = 0;
  bool _spoke = false;
  DateTime? _quietSince;
  bool _busy = false;
  int _breathNo = 0;
  Future<void> _chain = Future.value();
  Timer? _tick;
  bool _on = false;
  /// How long the last reading took: when the phone is slow, it reads less often
  /// (otherwise readings pile up and the words fall further and further behind).
  Duration _took = Duration.zero;
  DateTime _lastRead = DateTime.fromMillisecondsSinceEpoch(0);

  String get text => [..._done, ..._shown].join(' ').trim();
  int get _stable => [..._done.expand((d) => d.split(' ').where((w) => w.isNotEmpty))].length + _locked.length;

  /// Ready to listen (the caller feeds the microphone into [feed]).
  int _speedSent = 0;

  Future<bool> begin({required void Function(String text, int stable) onWords}) async {
    _speedSent = 0;
    if (!await warm()) return false;
    _idle?.cancel();
    _onWords = onWords;
    _done.clear();
    _locked = const [];
    _shown = const [];
    _recent.clear();
    _breath = BytesBuilder(copy: false);
    _all.clear();
    _readLen = 0;
    _spoke = false;
    _quietSince = null;
    _busy = false;
    _chain = Future.value();
    _on = true;
    _took = Duration.zero;
    _tick = Timer.periodic(const Duration(milliseconds: 110), (_) => _peek());
    return true;
  }

  void feed(Uint8List pcm, double level) {
    if (!_on) return;
    _breath.add(pcm);
    if (sentences && _all.length < _bytesPerSec * 20) _all.add(pcm);
    final now = DateTime.now();
    // 16-12: the room's own noise (TV, fan, people talking further away) is learnt as it
    // goes; only a voice clearly above it counts as speech, so the breath closes when YOU
    // stop — before, steady noise kept it open for 15 s and its words got mixed in.
    if (level < _floor * 1.6 + 0.02) {
      _floor += (level - _floor) * (level < _floor ? 0.08 : 0.02);
    } else if (!_spoke && level > _gate) {
      _floor += (level - _floor) * 0.004; // a long loud stretch slowly becomes «the room»
    }
    if (level > _gate) {
      _spoke = true;
      _quietSince = null;
    } else if (_spoke) {
      _quietSince ??= now;
    }
    final secs = _breath.length / _bytesPerSec;
    final quiet = _quietSince == null ? Duration.zero : now.difference(_quietSince!);
    final soft = sentences ? 7.0 : _softBreath;
    // a command is short: past 9 s it's the room, not you
    final max = sentences ? 9 : _maxBreath;
    final paused = (quiet >= _quietToClose && secs > 1.0) || (quiet >= _shortQuiet && secs >= soft);
    if (paused || secs >= max) _close();
  }

  void _say() => _onWords?.call(text, _stable);

  void _peek() {
    if (_busy || !_on || !_spoke) return;
    final now = DateTime.now();
    // every ~⅓ s, or twice the time a reading takes when the phone is slower than that
    // RT1 (21-12): a bit sooner on fast phones (¼ s)
    final gap = Duration(milliseconds: (_took.inMilliseconds * 2).clamp(250, 1500));
    if (now.difference(_lastRead) < gap) return;
    final len = _breath.length;
    if (len - _readLen < _bytesPerSec * 0.16 || len < _bytesPerSec * 0.45) return;
    _readLen = len;
    _lastRead = now;
    final no = _breathNo;
    _busy = true;
    final sw = Stopwatch()..start();
    _decode(_float(_breath.toBytes()), live: true).then((raw) {
      _busy = false;
      _took = sw.elapsed;
      if (raw == null || !_on || no != _breathNo) return;
      _take(_words(raw));
    });
  }

  /// A new reading of the open breath. Words that read the same three times in a row
  /// are kept as they are; the text never gets shorter while you talk.
  void _take(List<String> now) {
    if (now.length < _shown.length - 1) return;
    final merged = [..._locked, ...now.skip(_locked.length)];
    _recent.add(merged);
    if (_recent.length > 3) _recent.removeAt(0);
    if (_recent.length == 3) {
      var same = 0;
      final a = _recent[0], b = _recent[1], c = _recent[2];
      while (same < a.length && same < b.length && same < c.length && _bare(a[same]) == _bare(b[same]) && _bare(b[same]) == _bare(c[same])) {
        same++;
      }
      // the last word may still be half-said
      same = (same >= merged.length ? merged.length - 1 : same).clamp(_locked.length, merged.length);
      _locked = merged.take(same).toList();
    }
    _shown = merged;
    _say();
  }

  void _close() {
    final pcm = _breath.takeBytes();
    _breathNo++;
    _breath = BytesBuilder(copy: false);
    _readLen = 0;
    _spoke = false;
    _quietSince = null;
    _recent.clear();
    final live = _shown.join(' ');
    _locked = const [];
    _shown = const [];
    if (pcm.length < _bytesPerSec * 0.4) {
      if (live.isNotEmpty) _done.add(live);
      return;
    }
    final slot = _done.length;
    _done.add(live);
    _chain = _chain.then((_) async {
      final sw = Stopwatch()..start();
      final raw = await _decode(_float(pcm));
      // how long this phone takes for this much voice (panel: slow / hot phones); a few per go
      if (raw != null && _speedSent < 3) {
        _speedSent++;
        Ops.event('stt_speed', v: '${pcm.length * 1000 ~/ _bytesPerSec}', num: sw.elapsedMilliseconds);
      }
      if (raw != null && slot < _done.length) {
        final t = _words(raw).join(' ');
        if (t.isNotEmpty) _done[slot] = t;
      }
      _say();
    });
  }

  Future<String> stop() async {
    _tick?.cancel();
    _tick = null;
    // a quiet voice (far from the phone, low mic) may never pass the "speaking" mark:
    // whatever was heard is still read once at the end instead of being dropped
    if (_spoke || _breath.length >= _bytesPerSec * 0.8) {
      _close();
    } else if (_shown.isNotEmpty) {
      _done.add(_shown.join(' '));
      _shown = const [];
    }
    _on = false;
    try {
      await _chain.timeout(const Duration(seconds: 8));
    } catch (_) {}
    var t = _done.where((d) => d.isNotEmpty).join(' ').trim();
    if (sentences) {
      // the whole sentence, read once in one go (better than joined pieces)
      final all = _all.takeBytes();
      lastAudio = all;
      if (all.length >= _bytesPerSec * 0.4 && all.length <= _bytesPerSec * 16) {
        try {
          final raw = await _decode(_float(all)).timeout(const Duration(seconds: 6));
          final w = raw == null ? '' : _words(raw).join(' ');
          if (w.isNotEmpty) t = w;
        } catch (_) {}
      }
    }
    _onWords = null;
    _sleepLater();
    return noDot(t);
  }

  Future<void> cancel() async {
    _tick?.cancel();
    _tick = null;
    _on = false;
    _all.clear();
    _onWords = null;
    _done.clear();
    _shown = const [];
    _locked = const [];
    _sleepLater();
  }

  static final _marks = RegExp(r'[،؛؟!.,?:…]+(?=\s|$)');
  static String _bare(String w) => w.replaceAll(_marks, '');

  /// A message isn't ended with a full stop.
  static String noDot(String t) => t.replaceAll(RegExp(r'[.،:]+$'), '');

  List<String> _words(String raw) => wordsOf(raw, marks: !sentences);

  /// What the model wrote → words. TinyASR writes «،» and «؟» too: numbers and names are read between
  /// them, and they stay on their word ([marks]) or go (the assistant: it listens for words).
  static List<String> wordsOf(String raw, {bool marks = true}) {
    final out = <String>[];
    void piece(String s, String mark) {
      final t = PersianText.tidy(s);
      // item 25: the shop's own names, written their way when they sound the same
      final w = t.isEmpty ? const <String>[] : NameBias.apply(t.split(' '));
      if (w.isEmpty) return;
      final m = !marks ? '' : (mark.contains(RegExp('[؟?]')) ? '؟' : (mark.contains('!') ? '!' : (mark.contains(RegExp('[،,؛]')) ? '،' : (mark == '.' ? '.' : ''))));
      out.addAll([...w.take(w.length - 1), '${w.last}$m']);
    }

    var at = 0;
    for (final m in _marks.allMatches(raw)) {
      piece(raw.substring(at, m.start), m[0]!);
      at = m.end;
    }
    piece(raw.substring(at), '');
    return out;
  }

  static Float32List _float(Uint8List pcm) {
    final d = ByteData.sublistView(pcm);
    final n = pcm.length ~/ 2;
    final f = Float32List(n);
    for (var i = 0; i < n; i++) {
      f[i] = d.getInt16(i * 2, Endian.little) / 32768;
    }
    return f;
  }
}

/// The model's own thread: loads it once, then reads every piece of audio it's sent.
void _worker(List<Object?> args) {
  final out = args[0] as SendPort;
  if (args[3] == true) return _tinyWorker(out, args[1] as String, args[2] as String);
  sherpa.OfflineRecognizer rec;
  try {
    sherpa.initBindings();
    rec = sherpa.OfflineRecognizer(sherpa.OfflineRecognizerConfig(
      model: sherpa.OfflineModelConfig(
        nemoCtc: sherpa.OfflineNemoEncDecCtcModelConfig(model: args[1] as String),
        tokens: args[2] as String,
        numThreads: 2, // more threads: barely faster, much hotter
        debug: false,
      ),
    ));
  } catch (_) {
    out.send('fail');
    return;
  }
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  inbox.listen((m) {
    if (m == 'bye') {
      rec.free();
      inbox.close();
      Isolate.exit();
    }
    if (m is List && m.length == 4) {
      String? text;
      try {
        final samples = (m[1] as TransferableTypedData).materialize().asFloat32List();
        final s = rec.createStream();
        s.acceptWaveform(samples: samples, sampleRate: 16000);
        rec.decode(s);
        text = rec.getResult(s).text;
        s.free();
      } catch (_) {}
      out.send([m[0], text]);
    }
  });
}

/// The same for TinyASR.
void _tinyWorker(SendPort out, String model, String vad) {
  final TinyModel rec;
  try {
    rec = TinyModel.load(model, vad);
  } catch (_) {
    out.send('fail');
    return;
  }
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  inbox.listen((m) {
    if (m == 'bye') {
      rec.free();
      inbox.close();
      Isolate.exit();
    }
    if (m is List && m.length == 4) {
      String? text;
      try {
        text = rec.read((m[1] as TransferableTypedData).materialize().asFloat32List(), quick: m[2] == true, names: m[3] as String);
      } catch (_) {}
      out.send([m[0], text]);
    }
  });
}
