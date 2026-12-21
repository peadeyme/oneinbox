import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:record/record.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../media_widgets.dart' show waveformFromRecorder;
import 'ogg_opus_writer.dart';
import 'hq_voice_recorder.dart';
import 'server_stt.dart';
import 'shenava_stt.dart';
import 'voice_gate.dart';
import '../server.dart';
import '../ops.dart';

/// Which one is writing.
enum DictEngine { none, shenava, phone, server }

/// Voice typing: words come out while you speak.
/// Persian: the on-phone Shenava model once it's downloaded (best, and nothing leaves
/// the phone), else the phone's own recogniser if it has Persian, else Inzo's server.
/// English: the phone's recogniser, else the server.
///
/// With Shenava or the server, the microphone is ours: everything heard is kept,
/// so «ویس بفرست» can send exactly what was said as a voice message.
class Dictation {
  Dictation._();
  static final I = Dictation._();

  final _s = SpeechToText();
  bool? _inited;
  final _locales = <String, String?>{};

  /// Words heard so far in this go, and how many of them have settled.
  String words = '';
  int stable = 0;
  DictEngine engine = DictEngine.none;

  // The recogniser is one for the whole app; the assistant's voice mode listens to it
  // too. Its listeners are put aside while we type and given back after.
  (SpeechStatusListener?, SpeechErrorListener?)? _saved;

  void _borrow() {
    _saved ??= (_s.statusListener, _s.errorListener);
    _s
      ..statusListener = null
      ..errorListener = null;
  }

  void _giveBack() {
    final v = _saved;
    if (v == null) return;
    _s
      ..statusListener = v.$1
      ..errorListener = v.$2;
    _saved = null;
  }

  Future<bool> _init() async {
    if (_inited != null) return _inited!;
    try {
      _inited = await _s.initialize(onError: (_) {}, onStatus: (_) {});
    } catch (_) {
      _inited = false;
    }
    return _inited!;
  }

  /// The phone's locale id for 'fa' / 'en', or null when it doesn't have one.
  Future<String?> _locale(String lang) async {
    if (_locales.containsKey(lang)) return _locales[lang];
    String? id;
    try {
      final all = await _s.locales();
      final want = lang == 'fa' ? ['fa_IR', 'fa-IR', 'fa'] : ['en_US', 'en-US', 'en_GB', 'en'];
      for (final w in want) {
        final hit = all.where((l) => l.localeId.toLowerCase().replaceAll('-', '_') == w.toLowerCase().replaceAll('-', '_'));
        if (hit.isNotEmpty) {
          id = hit.first.localeId;
          break;
        }
      }
      id ??= all.where((l) => l.localeId.toLowerCase().startsWith(lang)).map((l) => l.localeId).firstOrNull;
    } catch (_) {}
    _locales[lang] = id;
    return id;
  }

  /// The phone's own recogniser knows [lang].
  Future<bool> phoneKnows(String lang) async => await _init() && await _locale(lang) != null;

  /// Whether [lang] can be written live here.
  Future<bool> canLive(String lang) async => (lang == 'fa' && ShenavaStt.I.ready) || ServerStt.I.available || await phoneKnows(lang);

  /// Loads the on-phone model early (a chat was opened).
  void warm(String lang) {
    if (lang == 'fa' && ShenavaStt.I.ready) unawaited(ShenavaStt.I.warm());
  }

  // ───────────── our own microphone ─────────────

  static const _rate = 16000;
  /// Voice quality (20-12): a voice message is recorded at 48 kHz (sent as 48 kHz Opus,
  /// like Telegram); the model still gets 16 kHz (every 3 samples averaged).
  static const _hqRate = 48000;
  BytesBuilder _hq = BytesBuilder(copy: false);
  int _hqAt = 0; // which mic rate this go used
  final _carry = <int>[];
  AudioRecorder? _rec;
  StreamSubscription<Uint8List>? _audio;
  BytesBuilder _all = BytesBuilder(copy: false);
  final _levels = <double>[];

  /// Why the on-phone model wasn't used this go (null: it was, or not Persian).
  String? whyNotPhone;

  /// What was heard can be sent as a voice message.
  bool get hasAudio => engine == DictEngine.shenava || engine == DictEngine.server;

  /// The audio of the last go (16 kHz 16-bit PCM), after [stop] too.
  Uint8List get heardPcm => _all.toBytes();

  /// Seconds heard so far.
  double get seconds => _all.length / (_rate * 2);

  /// What the microphone did last go (shown in voice-typing settings when it stays silent).
  static String micReport = '';

  /// The assistant: only the closest voice counts (a friend on the phone, the car, the TV
  /// stay out). The phone's own noise and echo cleaning is on, its gain boost off, and a
  /// gate passes sound only well above the room's own level; quiet parts reach the model
  /// as silence. Voice typing and voice messages don't use this.
  bool _near = false;
  double _floor = 0.05;
  int _openFor = 0;
  final _delay = <(Uint8List, double)>[];

  /// 17-12: the speech model that decides what passes (null: not loaded → loudness only).
  VoiceGate? _vg;

  void Function(Uint8List, double) _gate(void Function(Uint8List, double) out) {
    _floor = 0.05;
    _openFor = 0;
    _delay.clear();
    _vg?.reset();
    return (b, l) {
      // speech or not, by the speech model: steady loud noise (a car, a street) stays out,
      // a voice gets through however loud the noise is
      final vg = _vg;
      if (vg != null) {
        if (vg.feed(b)) _openFor = 6;
        final open = _openFor > 0;
        if (_openFor > 0) _openFor--;
        if (open) {
          for (var i = 0; i < _delay.length; i++) {
            _delay[i] = (_delay[i].$1, -1);
          }
        }
        _delay.add((b, open ? -1 : 0));
        while (_delay.length > 6) {
          final (chunk, mark) = _delay.removeAt(0);
          if (mark < 0) {
            out(chunk, ServerStt.level(chunk));
          } else {
            out(Uint8List(chunk.length), 0);
          }
        }
        return;
      }
      // the room's level: falls fast to quiet, rises slowly with steady noise (a car)
      _floor = l < _floor ? _floor * 0.6 + l * 0.4 : _floor + (l - _floor) * 0.004;
      // 13-12: 70% gentler than before (was max(0.24, floor×3.2), open 4, look-back 2):
      // soft word starts/ends reached the model as silence and were misheard
      final gate = math.max(0.072, _floor * 1.66);
      if (l >= gate) _openFor = 8; // stays open a moment after (word ends aren't cut)
      final open = _openFor > 0;
      if (_openFor > 0) _openFor--;
      // a short look-back, so a word's start isn't cut either
      if (open) {
        for (var i = 0; i < _delay.length; i++) {
          _delay[i] = (_delay[i].$1, -1);
        }
      }
      _delay.add((b, open ? -1 : 0));
      while (_delay.length > 4) {
        final (chunk, mark) = _delay.removeAt(0);
        if (mark < 0) {
          out(chunk, ServerStt.level(chunk));
        } else {
          out(Uint8List(chunk.length), 0); // far / background: silence for the model
        }
      }
    };
  }

  /// Bumped by every stop: a recorder still starting when you stop is closed as soon as
  /// it's up (13-12, P1: the mic stayed on after the assistant was turned off).
  int _micGen = 0;

  Future<bool> _mic(void Function(Uint8List pcm, double level) onPcm, {bool plain = false, bool gated = false}) async {
    if (_near && !gated) onPcm = _gate(onPcm);
    final gen = _micGen;
    try {
      final rec = AudioRecorder();
      if (!await rec.hasPermission()) {
        micReport = 'no permission';
        return false;
      }
      // with Bluetooth earphones or a car on, still the phone's own microphone (17-12: in
      // the car the assistant heard nothing — the retry below used the system's choice,
      // the car's hands-free mic). [plain]: fewer effects, used when the first try hands
      // us only silence — still the phone's own mic.
      final own = await _builtInMic(rec);
      // the assistant needs only 16 kHz; voice typing / voice messages record 48 kHz
      final micRate = _near ? _rate : _hqRate;
      final stream = await rec.startStream(plain
          ? RecordConfig(
              encoder: AudioEncoder.pcm16bits,
              sampleRate: micRate,
              numChannels: 1,
              device: own,
              iosConfig: const IosRecordConfig(categoryOptions: [IosAudioCategoryOption.defaultToSpeaker, IosAudioCategoryOption.allowBluetoothA2DP]),
              androidConfig: const AndroidRecordConfig(manageBluetooth: false),
            )
          : RecordConfig(
              device: own,
              encoder: AudioEncoder.pcm16bits,
              sampleRate: micRate,
              numChannels: 1,
              // the assistant: the phone cleans noise and echo and doesn't boost far voices
              // E7: on iPhone any of these switches on call-style voice processing, which
              // narrows and smears a voice message; the level is evened afterwards instead
              autoGain: !_near && !Platform.isIOS,
              echoCancel: _near,
              // 13-12: the phone's own noise cleaning smeared the words (the model hears
              // plain audio better); the near-voice gate keeps far voices out
              noiseSuppress: false,
              iosConfig: const IosRecordConfig(categoryOptions: [IosAudioCategoryOption.defaultToSpeaker, IosAudioCategoryOption.allowBluetoothA2DP]),
              // V3: the source made for speech recognisers (several mics together on many
              // phones, no heavy processing that smears words)
              androidConfig: const AndroidRecordConfig(manageBluetooth: false, audioSource: AndroidAudioSource.voiceRecognition),
            ));
      if (gen != _micGen) {
        // stopped while it was starting: close it now
        try {
          await rec.stop();
          rec.dispose();
        } catch (_) {}
        return false;
      }
      if (!plain) {
        // a microphone that only gives zeros (another recorder held it, or the
        // audio route was wrong): start it once more the plain way
        Future<void>.delayed(const Duration(milliseconds: 1600), () async {
          if (_rec != rec || gen != _micGen) return;
          final got = _all.length;
          final loud = _levels.fold<double>(0, (a, b) => b > a ? b : a);
          micReport = 'bytes $got · peak ${loud.toStringAsFixed(3)}';
          if (got > 0 && loud > 0.002) return;
          await _micOff();
          micReport += ' → retry plain';
          await _mic(onPcm, plain: true, gated: true);
        });
      }
      _rec = rec;
      _all = BytesBuilder(copy: false);
      _hq = BytesBuilder(copy: false);
      _hqAt = micRate;
      _carry.clear();
      _levels.clear();
      _audio = stream.listen((raw) {
        var b = raw;
        if (micRate == _hqRate) {
          _hq.add(raw);
          b = _down3(raw);
          if (b.isEmpty) return;
        }
        _all.add(b);
        final l = ServerStt.level(b);
        _levels.add(l);
        onPcm(b, l);
      });
      return true;
    } catch (_) {
      await _micOff();
      return false;
    }
  }

  /// 48 kHz → 24 kHz (every 2 samples averaged).
  static Uint8List _half(Uint8List raw) {
    final bd = ByteData.sublistView(raw);
    final n = raw.length ~/ 4;
    final out = ByteData(n * 2);
    for (var k = 0; k < n; k++) {
      out.setInt16(k * 2, (bd.getInt16(k * 4, Endian.little) + bd.getInt16(k * 4 + 2, Endian.little)) ~/ 2, Endian.little);
    }
    return out.buffer.asUint8List();
  }

  /// 48 kHz → 16 kHz: every 3 samples averaged (a simple low-pass), leftovers kept for next.
  Uint8List _down3(Uint8List raw) {
    final bd = ByteData.sublistView(raw);
    for (var i = 0; i + 1 < raw.length; i += 2) {
      _carry.add(bd.getInt16(i, Endian.little));
    }
    final n = _carry.length ~/ 3;
    final out = ByteData(n * 2);
    for (var k = 0; k < n; k++) {
      final v = (_carry[3 * k] + _carry[3 * k + 1] + _carry[3 * k + 2]) ~/ 3;
      out.setInt16(k * 2, v, Endian.little);
    }
    _carry.removeRange(0, n * 3);
    return out.buffer.asUint8List();
  }

  /// The phone's own microphone among the inputs (null: none named so → the default,
  /// which is the phone's own unless a headset grabbed it).
  static Future<InputDevice?> _builtInMic(AudioRecorder rec) async {
    try {
      final all = await rec.listInputDevices();
      if (all.length < 2) return null;
      bool bt(InputDevice d) => RegExp(r'bluetooth|sco|hfp|headset|car|airpods|buds', caseSensitive: false).hasMatch('$d');
      for (final d in all) {
        if ('$d'.contains('builtIn') && !bt(d)) return d;
      }
      for (final d in all) {
        if (RegExp(r'built.?in|iphone mic|phone mic|^mic', caseSensitive: false).hasMatch(d.label) && !bt(d)) return d;
      }
    } catch (_) {}
    return null;
  }

  /// W1 (17-12): what was heard as a WAV voice (Instagram and WhatsApp take WAV, not OGG),
  /// so their voices keep the live words too.
  Future<(int, String?)> saveVoiceWav(String path) async {
    await _micOff();
    // voice quality: 24 kHz from the 48 kHz recording (Instagram's 25 MB ≈ 8 minutes)
    final hq = _hqAt == _hqRate ? _hq.toBytes() : null;
    final wavRate = hq != null && hq.isNotEmpty ? 24000 : _rate;
    final pcm = hq != null && hq.isNotEmpty ? _half(HqVoiceRecorder.normalise(hq)) : _all.toBytes();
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
    h.setUint32(24, wavRate, Endian.little);
    h.setUint32(28, wavRate * 2, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    s(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    final f = File(path).openSync(mode: FileMode.write);
    f.writeFromSync(h.buffer.asUint8List());
    f.writeFromSync(pcm);
    f.closeSync();
    final secs = (pcm.length / (wavRate * 2)).round();
    String? wave;
    if (_levels.isNotEmpty) {
      final n = _levels.length;
      final bars = List<int>.generate(n < 100 ? n : 100, (i) {
        final m = _levels[(i * n / (n < 100 ? n : 100)).floor()];
        return (m * 31).round().clamp(0, 31);
      });
      wave = waveformFromRecorder(bars);
    }
    return (secs, wave);
  }

  Future<void> _micOff() async {
    _micGen++;
    await _audio?.cancel();
    _audio = null;
    final rec = _rec;
    _rec = null;
    try {
      await rec?.stop();
      rec?.dispose();
    } catch (_) {}
  }

  /// Writes what was heard as a voice message at [path]: (seconds, waveform).
  Future<(int, String?)> saveVoice(String path) async {
    await _micOff();
    // voice quality (20-12): the 48 kHz recording → 48 kHz Opus (~50 kbps, like Telegram);
    // the old 16 kHz «voip» Opus sounded muffled
    final hq = _hqAt == _hqRate ? _hq.toBytes() : null;
    final secs = hq != null && hq.isNotEmpty
        ? await OggOpusWriter.write(HqVoiceRecorder.normalise(hq), path, rate: _hqRate)
        : await OggOpusWriter.write(_all.toBytes(), path);
    String? wave;
    if (_levels.isNotEmpty) {
      final n = _levels.length;
      final bars = List<int>.generate(n < 100 ? n : 100, (i) {
        final from = i * n ~/ (n < 100 ? n : 100), to = ((i + 1) * n ~/ (n < 100 ? n : 100)).clamp(from + 1, n);
        var m = 0.0;
        for (var j = from; j < to; j++) {
          if (_levels[j] > m) m = _levels[j];
        }
        return (m * 31).round().clamp(0, 31);
      });
      wave = waveformFromRecorder(bars);
    }
    return (secs, wave);
  }

  // ───────────── a go ─────────────

  /// Starts listening. [onWords] gets the whole text so far each time it changes
  /// ([stable] says how many words have settled); [onLevel] 0…1 for the wave.
  /// False: nothing here can write [lang] live.
  Future<bool> start(String lang, {required void Function(String text) onWords, void Function(double level)? onLevel, void Function()? onDone, Duration pause = const Duration(seconds: 6), bool near = false}) async {
    _near = near;
    if (near) _vg ??= await VoiceGate.open();
    words = '';
    stable = 0;
    engine = DictEngine.none;

    // nobody says when you stopped talking: quiet for [pause] after speech = done
    DateTime? spoke, quietFrom;
    void level(double l) {
      onLevel?.call(l);
      final now = DateTime.now();
      if (l > 0.1) {
        spoke ??= now;
        quietFrom = null;
      } else if (spoke != null) {
        quietFrom ??= now;
        if (now.difference(quietFrom!) >= pause) onDone?.call();
      }
    }

    void got(String t, int s) {
      words = t;
      stable = s;
      onWords(t);
    }

    whyNotPhone = null;
    if (lang == 'fa') {
      final m = ShenavaStt.I;
      // just installed / just downloaded: look at the disk again rather than trust a stale "missing"
      if (!m.ready) await m.check();
      if (m.ready) {
        // the assistant: whole sentences, read once more at the end
        m.sentences = _near;
        // the model is here: never quietly go to the server; try a few times first
        for (var i = 0; i < 3; i++) {
          if (await m.begin(onWords: got)) {
            if (await _mic((b, l) {
              m.feed(b, l);
              level(l);
            })) {
              engine = DictEngine.shenava;
              _count(lang);
              return true;
            }
            await m.cancel();
            whyNotPhone = 'mic';
          } else {
            whyNotPhone = 'model';
          }
          await Future<void>.delayed(Duration(milliseconds: 250 * (i + 1)));
        }
        Server.reportCrash('voice typing: on-phone model ready but fell back ($whyNotPhone)', null);
      } else {
        whyNotPhone = m.state.value == SttModelState.downloading ? 'downloading' : 'no-model';
      }
    }
    if (await phoneKnows(lang)) {
      final id = await _locale(lang);
      if (id != null) {
        _borrow();
        try {
          await _s.listen(
            localeId: id,
            listenFor: const Duration(minutes: 2),
            pauseFor: pause,
            onResult: (SpeechRecognitionResult r) {
              got(r.recognizedWords, r.finalResult ? r.recognizedWords.split(' ').length : 0);
              if (r.finalResult) onDone?.call();
            },
            onSoundLevelChange: onLevel == null ? null : (db) => onLevel(((db + 2) / 12).clamp(0.0, 1.0)),
            listenOptions: SpeechListenOptions(partialResults: true, listenMode: ListenMode.dictation, cancelOnError: true),
          );
          engine = DictEngine.phone;
          _count(lang);
          return true;
        } catch (_) {
          _giveBack();
        }
      }
    }
    if (ServerStt.I.available && await ServerStt.I.begin(lang, onWords: got)) {
      if (await _mic((b, l) {
        ServerStt.I.feed(b, l);
        level(l);
      })) {
        engine = DictEngine.server;
        _count(lang);
        return true;
      }
      await ServerStt.I.cancel();
    }
    Ops.event('stt', k: 'none', v: whyNotPhone ?? '');
    return false;
  }

  /// Panel › صدا: which engine wrote, and why not the phone's own model.
  void _count(String lang) => Ops.event('stt', k: engine.name, v: engine == DictEngine.shenava ? '' : (lang == 'fa' ? whyNotPhone ?? '' : 'en'));

  /// Stops and gives the final words. The audio stays until the next go ([saveVoice]).
  Future<String> stop() async {
    final e = engine;
    switch (e) {
      case DictEngine.shenava:
        await _micOff();
        words = await ShenavaStt.I.stop();
      case DictEngine.server:
        await _micOff();
        words = await ServerStt.I.stop();
      case DictEngine.phone:
        try {
          await _s.stop();
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 350));
        _giveBack();
      case DictEngine.none:
        break;
    }
    return words = ShenavaStt.fix(words.trim());
  }

  /// Stops listening but keeps the audio (for «ویس بفرست»).
  Future<void> pauseForVoice() async {
    await _micOff();
    if (engine == DictEngine.shenava) await ShenavaStt.I.cancel();
    if (engine == DictEngine.server) await ServerStt.I.cancel();
  }

  Future<void> cancel() async {
    final e = engine;
    engine = DictEngine.none;
    words = '';
    stable = 0;
    await _micOff();
    _all = BytesBuilder(copy: false);
    _levels.clear();
    switch (e) {
      case DictEngine.shenava:
        await ShenavaStt.I.cancel();
      case DictEngine.server:
        await ServerStt.I.cancel();
      case DictEngine.phone:
        try {
          await _s.cancel();
        } catch (_) {}
        _giveBack();
      case DictEngine.none:
        break;
    }
  }
}
