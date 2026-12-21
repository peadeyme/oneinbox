import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:record/record.dart';

import 'ogg_opus_writer.dart';

/// E7 (21-12): voice messages as clear as Telegram's. The old recorder (ogg_opus_player)
/// recorded narrow-band 16 kHz speech; this one takes the phone's microphone at 48 kHz with
/// none of the call-style processing (that processing narrows and smears the voice), evens
/// the loudness at the end, and writes 48 kHz Opus («audio» coding, ~50 kbps) — or, for
/// Instagram / WhatsApp, 48 kHz AAC at 128 kbps. Same calls as the old recorders
/// (start · stop · getWaveformData · dispose).
class HqVoiceRecorder {
  HqVoiceRecorder(this.path);

  final String path;
  static const _rate = 48000;
  final _rec = AudioRecorder();
  final _pcm = BytesBuilder(copy: false);
  final _bars = <int>[];
  StreamSubscription<Uint8List>? _sub;
  StreamSubscription<Amplitude>? _amp;
  bool get _aac => path.toLowerCase().endsWith('.m4a');

  Future<void> start() async {
    if (_aac) {
      await _rec.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 128000,
          sampleRate: _rate,
          numChannels: 1,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
          iosConfig: IosRecordConfig(categoryOptions: [IosAudioCategoryOption.defaultToSpeaker, IosAudioCategoryOption.allowBluetoothA2DP]),
          androidConfig: AndroidRecordConfig(manageBluetooth: false),
        ),
        path: path,
      );
      _amp = _rec.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((a) {
        final db = a.current.isFinite ? a.current.clamp(-60.0, 0.0) : -60.0;
        _bars.add(((db + 60) / 60 * 31).round());
      });
      return;
    }
    final stream = await _rec.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: _rate,
      numChannels: 1,
      autoGain: false,
      echoCancel: false,
      noiseSuppress: false,
      iosConfig: IosRecordConfig(categoryOptions: [IosAudioCategoryOption.defaultToSpeaker, IosAudioCategoryOption.allowBluetoothA2DP]),
      androidConfig: AndroidRecordConfig(manageBluetooth: false),
    ));
    var acc = 0.0, n = 0;
    _sub = stream.listen((b) {
      _pcm.add(b);
      final bd = ByteData.sublistView(b);
      for (var i = 0; i + 1 < b.length; i += 2) {
        final v = bd.getInt16(i, Endian.little) / 32768.0;
        acc += v * v;
        n++;
        // a bar every 100 ms
        if (n >= _rate ~/ 10) {
          final rms = math.sqrt(acc / n);
          final db = rms <= 0 ? -60.0 : (20 * math.log(rms) / math.ln10).clamp(-60.0, 0.0);
          _bars.add(((db + 60) / 60 * 31).round());
          acc = 0;
          n = 0;
        }
      }
    });
  }

  Future<void> stop() async {
    await _amp?.cancel();
    _amp = null;
    try {
      await _rec.stop();
    } catch (_) {}
    await _sub?.cancel();
    _sub = null;
    if (_aac) return;
    final pcm = _normalise(_pcm.takeBytes());
    if (pcm.isEmpty) return;
    await OggOpusWriter.write(pcm, path, rate: _rate);
  }

  /// Evens the loudness: the loudest part goes to about -1 dB (at most 4× louder), so a
  /// quiet voice isn't faint — nothing that would clip.
  static Uint8List normalise(Uint8List raw) => _normalise(raw);

  static Uint8List _normalise(Uint8List raw) {
    if (raw.length < 4) return raw;
    final s = Int16List.view(raw.buffer, raw.offsetInBytes, raw.lengthInBytes ~/ 2);
    var peak = 1;
    for (final v in s) {
      final a = v.abs();
      if (a > peak) peak = a;
    }
    final gain = math.min(4.0, 29000 / peak);
    if (gain <= 1.05) return raw;
    final out = Int16List(s.length);
    for (var i = 0; i < s.length; i++) {
      out[i] = (s[i] * gain).round().clamp(-32768, 32767);
    }
    return out.buffer.asUint8List();
  }

  Future<List<int>> getWaveformData() async => List<int>.of(_bars);

  void dispose() {
    _amp?.cancel();
    _sub?.cancel();
    _rec.dispose();
    // nothing to delete: the file is the message
    if (!File(path).existsSync()) return;
  }
}
