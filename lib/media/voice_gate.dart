import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// 17-12 (noise first): «is someone speaking right now?» by a small speech model
/// (Silero VAD, 0.6 MB, MIT, in the app), not by loudness. A car, a fan, a street or
/// a TV's hum is loud but isn't speech, so it no longer holds the assistant open or
/// gets mixed into what it heard; your voice gets through even when the car is loud.
/// Fed 16 kHz 16-bit mono PCM; [speech] says whether the last bit was speech.
class VoiceGate {
  VoiceGate._(this._vad);

  final sherpa.VoiceActivityDetector _vad;
  final _buf = <double>[];

  static String? _model;
  static bool _bound = false;

  /// Null when the model can't be loaded here (the loudness gate stays then).
  static Future<VoiceGate?> open() async {
    try {
      if (!_bound) {
        sherpa.initBindings();
        _bound = true;
      }
      _model ??= await _copy();
      final vad = sherpa.VoiceActivityDetector(
        config: sherpa.VadModelConfig(
          sileroVad: sherpa.SileroVadModelConfig(
            model: _model!,
            threshold: 0.65, // 19-12: stricter again (the room was getting mixed in)
            // short pauses inside a sentence stay «speech»; a real stop is caught fast
            minSilenceDuration: 0.3,
            minSpeechDuration: 0.12,
            windowSize: 512,
            maxSpeechDuration: 20,
          ),
          numThreads: 1,
          debug: false,
        ),
        bufferSizeInSeconds: 30,
      );
      return VoiceGate._(vad);
    } catch (_) {
      return null;
    }
  }

  static Future<String> _copy() async {
    final dir = await getApplicationSupportDirectory();
    final f = File('${dir.path}/silero_vad.onnx');
    if (!f.existsSync() || f.lengthSync() < 100000) {
      final b = await rootBundle.load('assets/vad/silero_vad.onnx');
      await f.writeAsBytes(b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes), flush: true);
    }
    return f.path;
  }

  bool _speech = false;
  double _floor = 0;

  /// Whether speech is going on, after this [pcm] (16-bit little-endian).
  bool feed(Uint8List pcm) {
    final bd = ByteData.sublistView(pcm);
    for (var i = 0; i + 1 < pcm.length; i += 2) {
      _buf.add(bd.getInt16(i, Endian.little) / 32768.0);
    }
    // the model wants windows of 512 samples (32 ms)
    while (_buf.length >= 512) {
      final win = _buf.sublist(0, 512);
      _vad.acceptWaveform(Float32List.fromList(win));
      _buf.removeRange(0, 512);
      // X5 (19-12): the closest voice only — speech counts when it's clearly louder than
      // the room's own level (learnt while nobody speaks), so a voice across the shop or
      // from the radio doesn't open the gate
      var e = 0.0;
      for (final x in win) {
        e += x * x;
      }
      final rms = math.sqrt(e / win.length);
      final vad = _vad.isDetected();
      if (!vad) _floor = _floor == 0 ? rms : _floor * 0.97 + rms * 0.03;
      // 19-12 (Pedram: «صدای بیرون رو قاطی می‌کنه»): to start, a voice must be clearly near
      // (2.5× the room and loud enough to be someone holding the phone); once started it
      // stays open through softer syllables, so your own sentence isn't cut
      final open = rms > math.max(_floor * 2.5 + 0.006, 0.012);
      final keep = rms > _floor * 1.4 + 0.003;
      _speech = vad && (_floor == 0 ? rms > 0.012 : (_speech ? keep : open));
      // finished segments aren't needed (we pass the audio on ourselves)
      while (!_vad.isEmpty()) {
        _vad.pop();
      }
    }
    return _speech;
  }

  /// A fresh go (nothing of the last one carried over).
  void reset() {
    _buf.clear();
    _speech = false;
    try {
      _vad.reset();
    } catch (_) {}
  }

  void close() {
    try {
      _vad.free();
    } catch (_) {}
  }
}
