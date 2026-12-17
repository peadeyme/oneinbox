import 'dart:io';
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
            threshold: 0.5,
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

  /// Whether speech is going on, after this [pcm] (16-bit little-endian).
  bool feed(Uint8List pcm) {
    final bd = ByteData.sublistView(pcm);
    for (var i = 0; i + 1 < pcm.length; i += 2) {
      _buf.add(bd.getInt16(i, Endian.little) / 32768.0);
    }
    // the model wants windows of 512 samples (32 ms)
    while (_buf.length >= 512) {
      _vad.acceptWaveform(Float32List.fromList(_buf.sublist(0, 512)));
      _buf.removeRange(0, 512);
      _speech = _vad.isDetected();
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
