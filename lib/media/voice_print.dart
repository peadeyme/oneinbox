import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'shenava_stt.dart';

/// V1 (17-12): «only your voice». A small speaker model (3D-Speaker CAM++, Apache-2.0,
/// 8.6 MB int8, from Inzo's server next to Shenava) turns a voice into 192 numbers; the
/// numbers of your 3 enrolment sentences are kept on this phone only. The assistant then
/// acts only on sentences that sound like you — a passenger, the radio, a customer in the
/// shop are ignored. Measured on our 7 recorded speakers (17-12): at 0.42, 98% of your own
/// sentences pass and ~98% of other people's are stopped.
class VoicePrint {
  VoicePrint._();
  static final I = VoicePrint._();

  static const modelFile = 'speaker-campplus-int8.onnx';
  static const threshold = 0.42;
  /// The exact file on Inzo's server (checked 19-12); a copy that doesn't match is fetched again.
  static const modelSha = '62dfbefa875d73ab1e6fc47e126e1775d90f63e018ca566f3d17619e128e2cf8';

  final state = ValueNotifier<String>('none'); // none · downloading · ready · error
  List<double>? _me;
  bool on = true;
  sherpa.SpeakerEmbeddingExtractor? _ex;
  bool _bound = false;

  bool get enrolled => _me != null;

  /// X7: why the last [embed] gave nothing (shown on the enrolment screen and reported).
  String lastError = '';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('voiceprint');
    if (s != null) {
      try {
        _me = (jsonDecode(s) as List).map((e) => (e as num).toDouble()).toList();
      } catch (_) {}
    }
    on = p.getBool('voiceprint_on') ?? true;
    if (await _file().then((f) => f.existsSync() && f.lengthSync() > 1000000)) state.value = 'ready';
  }

  Future<void> setOn(bool v) async {
    on = v;
    (await SharedPreferences.getInstance()).setBool('voiceprint_on', v);
  }

  Future<void> forget() async {
    _me = null;
    (await SharedPreferences.getInstance()).remove('voiceprint');
  }

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/$modelFile');

  /// Gets the model from Inzo's server (same place as Shenava). True: ready.
  Future<bool> fetch() async {
    final f = await _file();
    if (f.existsSync() && f.lengthSync() > 1000000) {
      state.value = 'ready';
      return true;
    }
    final base = ShenavaStt.base;
    if (base == null) return false;
    state.value = 'downloading';
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final r = await (await c.getUrl(Uri.parse('$base$modelFile'))).close();
      if (r.statusCode != 200) throw HttpException('${r.statusCode}');
      final tmp = File('${f.path}.part');
      await r.pipe(tmp.openWrite());
      if (tmp.lengthSync() < 1000000) throw const FileSystemException('short');
      if (!await _good(tmp)) {
        tmp.deleteSync();
        throw const FileSystemException('sha');
      }
      tmp.renameSync(f.path);
      state.value = 'ready';
      return true;
    } catch (_) {
      state.value = 'error';
      return false;
    } finally {
      c.close(force: true);
    }
  }

  Future<bool> _good(File f) async {
    try {
      return crypto.sha256.convert(await f.readAsBytes()).toString() == modelSha;
    } catch (_) {
      return false;
    }
  }

  sherpa.SpeakerEmbeddingExtractor? _make(String path) {
    try {
      if (!_bound) {
        sherpa.initBindings();
        _bound = true;
      }
      return sherpa.SpeakerEmbeddingExtractor(config: sherpa.SpeakerEmbeddingExtractorConfig(model: path, numThreads: 1, debug: false));
    } catch (e) {
      lastError = 'extractor: $e'.split('\n').first;
      if (lastError.length > 120) lastError = lastError.substring(0, 120);
      return null;
    }
  }

  Future<sherpa.SpeakerEmbeddingExtractor?> _extractor() async {
    if (_ex != null) return _ex;
    var f = await _file();
    if (!f.existsSync()) return null;
    lastError = '';
    _ex = _make(f.path);
    if (_ex != null) return _ex;
    // 19-12 (iPhone: «extractor»): a damaged or old copy on the phone → fetch it again once
    if (!await _good(f)) {
      try {
        f.deleteSync();
      } catch (_) {}
      state.value = 'none';
      if (!await fetch()) {
        lastError = 'bad_file';
        return null;
      }
      f = await _file();
      _ex = _make(f.path);
    }
    return _ex;
  }

  /// 16 kHz 16-bit PCM → the voice's numbers (length 1), or null. Silent stretches (the
  /// assistant's gate leaves zeros between words) are taken out first.
  Future<List<double>?> embed(Uint8List pcm) async {
    lastError = '';
    final ex = await _extractor();
    if (ex == null) {
      if (lastError.isEmpty) lastError = state.value == 'ready' ? 'extractor' : 'no_model';
      return null;
    }
    final bd = ByteData.sublistView(pcm);
    final s = <double>[];
    var zeros = 0;
    for (var i = 0; i + 1 < pcm.length; i += 2) {
      final v = bd.getInt16(i, Endian.little);
      if (v == 0) {
        zeros++;
        if (zeros > 800) continue; // longer than 50 ms of exact silence: skip
      } else {
        zeros = 0;
      }
      s.add(v / 32768.0);
    }
    if (s.length < 16000 * 0.6) {
      lastError = 'short';
      return null; // too little voice to tell
    }
    final st = ex.createStream();
    try {
      st.acceptWaveform(samples: Float32List.fromList(s), sampleRate: 16000);
      st.inputFinished();
      if (!ex.isReady(st)) {
        lastError = 'not_ready';
        return null;
      }
      final e = ex.compute(st);
      var n = 0.0;
      for (final x in e) {
        n += x * x;
      }
      n = math.sqrt(n) + 1e-9;
      return [for (final x in e) x / n];
    } catch (e) {
      lastError = 'compute: $e'.split('\n').first;
      return null;
    } finally {
      st.free();
    }
  }

  /// Keeps the average of the enrolment sentences as «you».
  Future<bool> enroll(List<Uint8List> takes) async {
    final es = <List<double>>[];
    for (final t in takes) {
      final e = await embed(t);
      if (e != null) es.add(e);
    }
    return enrollFrom(es);
  }

  /// X7: the screen embeds each sentence as soon as it's read (a bad take is read again at
  /// once); this keeps their average as «you» and saves it.
  Future<bool> enrollFrom(List<List<double>> es) async {
    if (es.length < 2) return false;
    final avg = List<double>.filled(es.first.length, 0);
    for (final e in es) {
      for (var i = 0; i < avg.length; i++) {
        avg[i] += e[i] / es.length;
      }
    }
    var n = 0.0;
    for (final x in avg) {
      n += x * x;
    }
    n = math.sqrt(n) + 1e-9;
    _me = [for (final x in avg) x / n];
    final p = await SharedPreferences.getInstance();
    final ok = await p.setString('voiceprint', jsonEncode(_me));
    on = true;
    await p.setBool('voiceprint_on', true);
    return ok;
  }

  /// True: sounds like you; false: someone else; null: can't tell (too short / no model) —
  /// then the assistant goes on as before.
  Future<bool?> isMine(Uint8List pcm) async {
    final me = _me;
    if (me == null || !on) return null;
    final e = await embed(pcm);
    if (e == null || e.length != me.length) return null;
    var d = 0.0;
    for (var i = 0; i < e.length; i++) {
      d += e[i] * me[i];
    }
    lastScore = d;
    // X6: when it's clearly you, the voice it keeps moves a little toward how you sound now
    // (another room, a cold, the car) — saved every few times
    if (d >= 0.6) {
      final m = [for (var i = 0; i < me.length; i++) me[i] * 0.97 + e[i] * 0.03];
      var n = 0.0;
      for (final x in m) {
        n += x * x;
      }
      n = math.sqrt(n) + 1e-9;
      _me = [for (final x in m) x / n];
      if (++_learnt % 5 == 0) unawaited(SharedPreferences.getInstance().then((p) => p.setString('voiceprint', jsonEncode(_me))));
    }
    return d >= threshold;
  }

  double _score(List<double> e) {
    final me = _me!;
    var d = 0.0;
    for (var i = 0; i < e.length; i++) {
      d += e[i] * me[i];
    }
    return d;
  }

  /// G7 (23-12): how much the last 1.5 s sounds like you (null: can't tell).
  Future<double?> tailScore(Uint8List pcm) async {
    const n = 48000; // 1.5 s
    if (_me == null || pcm.length < n) return null;
    final from = (pcm.length - n) & ~1;
    final e = await embed(Uint8List.fromList(Uint8List.sublistView(pcm, from)));
    return e == null || e.length != _me!.length ? null : _score(e);
  }

  /// G7: the pieces of a mixed sentence (you + a song, a customer…) that sound like you, joined;
  /// null = no clear difference (use it as it is) or nothing of yours in it. Short pieces score
  /// lower than whole sentences, so one piece must be clearly you and the rest close to it.
  Future<Uint8List?> onlyMine(Uint8List pcm) async {
    if (_me == null) return null;
    const win = 38400, hop = 16000; // 1.2 s, every 0.5 s
    final at = <(int, double)>[];
    for (var i = 0; i + win <= pcm.length && at.length < 24; i += hop) {
      final e = await embed(Uint8List.fromList(Uint8List.sublistView(pcm, i, i + win)));
      if (e != null && e.length == _me!.length) at.add((i, _score(e)));
    }
    if (at.length < 3) return null;
    final best = at.map((x) => x.$2).reduce(math.max);
    final low = at.map((x) => x.$2).reduce(math.min);
    if (best < 0.45 || low > 0.25) return null;
    final keep = <(int, int)>[];
    for (final (i, s) in at) {
      if (s < math.max(0.3, best - 0.2)) continue;
      if (keep.isNotEmpty && i <= keep.last.$2) {
        keep.last = (keep.last.$1, i + win);
      } else {
        keep.add((i, i + win));
      }
    }
    final out = BytesBuilder(copy: false);
    for (final (a, b) in keep) {
      out.add(Uint8List.fromList(Uint8List.sublistView(pcm, a, b)));
    }
    return out.takeBytes();
  }

  int _learnt = 0;

  double lastScore = 0;

  /// The enrolment sentences: everyday Inzo commands, numbers and prices, and the sounds
  /// Persian speech models find hard. Never anyone's real name. Three are picked at random.
  static const pool = [
    'چت سوم رو باز کن و بنویس فردا ارسال میشه',
    'به آخری بگو سفارشت آماده‌ست',
    'تیک رسید رو بزن و برگرد',
    'هزینه‌ی ارسال پنجاه و پنج هزار تومنه',
    'سایز سی و هشت و چهل موجوده',
    'برو تب اینستا و پیام‌های خونده‌نشده رو نشون بده',
    'امروز چندتا سفارش داشتیم',
    'رنگ مشکی و سرمه‌ای تموم شده',
    'قیمتش دویست و هشتاد هزار تومنه',
    'به دومی بگو کد رهگیری رو فرستادم',
    'یه ویس بگیر و براش بفرست',
    'پیوی اولی رو باز کن',
    'ساعت یازده و نیم بفرستش',
    'شماره کارت رو براش بفرست',
    'موجودی شلوار جین رو چک کن',
    'تخفیف ده درصد براش بزن',
    'آدرس رو یه بار دیگه بفرست',
    'سفارش‌های دیروز رو نشونم بده',
    'به همه‌ی منتظرها بگو تا عصر جواب میدم',
    'عکس محصول جدید رو بفرست',
    'دستیار خاموش شو',
    'برو تنظیمات و حالت تاریک رو روشن کن',
    'پست جدید رو توی کانال و اینستا منتشر کن',
    'ارسال با پست پیشتاز سه روز طول میکشه',
    'چهارصد و هفتاد و پنج هزار تومن واریز شده',
    'از همین صفحه ششمی رو باز کن',
    'جواب این پیام رو رسمی‌تر بنویس',
    'لیست مشتری‌های امروز رو بخون',
    'رسیدهای امروز رو یکی یکی نشونم بده',
    'برای فردا صبح یادم بنداز',
    'این ویس رو برای سومی بفرست',
    'فاکتور سفارش رو بفرست',
    'پیام‌های تلگرام رو خونده کن',
    'محصول تموم شده رو از سایت بردار',
    'هفتصد و پنجاه هزار تومن با ارسال رایگان',
    'آخرین ویس رو پخش کن',
    'قیمت تیشرت سفید چنده',
    'سفارش رو تایید کن و ممنون از خریدت رو بنویس',
    'مانتو کرم سایز مدیوم موجود نیست',
    'برو چت قبلی',
  ];

  /// Three different sentences for this person (random each time).
  static List<String> pick() {
    final r = math.Random();
    final l = List<String>.of(pool)..shuffle(r);
    return l.take(3).toList();
  }
}
