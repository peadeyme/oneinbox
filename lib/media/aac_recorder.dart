import 'dart:async';

import 'package:record/record.dart';

/// A voice note in AAC (.m4a) — for Instagram and WhatsApp, which don't take
/// Telegram's OGG/Opus. Same calls as the OGG recorder the chat uses
/// (start · stop · getWaveformData · dispose).
class AacVoiceRecorder {
  AacVoiceRecorder(this.path);

  final String path;
  final _rec = AudioRecorder();
  final _bars = <int>[];
  StreamSubscription<Amplitude>? _amp;

  Future<void> start() async {
    await _rec.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1),
      path: path,
    );
    // loudness 10 times a second → 0…31 bars for the bubble, like Telegram's
    _amp = _rec.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((a) {
      final db = a.current.isFinite ? a.current.clamp(-60.0, 0.0) : -60.0;
      _bars.add(((db + 60) / 60 * 31).round());
    });
  }

  Future<void> stop() async {
    await _amp?.cancel();
    _amp = null;
    try {
      await _rec.stop();
    } catch (_) {}
  }

  Future<List<int>> getWaveformData() async => List<int>.of(_bars);

  void dispose() {
    _amp?.cancel();
    _rec.dispose();
  }
}
