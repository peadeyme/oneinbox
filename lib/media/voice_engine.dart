import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:opus_dart/opus_dart.dart';
import 'package:opus_flutter/opus_flutter.dart' as opus_flutter;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Telegram voice messages are OGG/Opus, which the iPhone player can't seek or
/// speed up. We decode them once to WAV on the phone (well under a second for a
/// voice message) and play that with full controls: seek, 1x / 1.5x / 2x.
class VoiceEngine extends ChangeNotifier {
  VoiceEngine._() {
    _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        final finished = currentId;
        if (finished != null) _forget(finished);
        _stopInternal();
        onFinished?.call(finished);
      } else if (!s.playing) {
        _remember();
      }
      notifyListeners();
    });
    _player.positionStream.listen((_) {
      notifyListeners();
      // keep the place in long audio every few seconds (survives closing the app)
      final now = DateTime.now();
      if (now.difference(_lastSave).inSeconds >= 5) {
        _lastSave = now;
        _remember();
      }
    });
  }

  // ───────────── resume where you left off (long voices and music) ─────────────

  static const _resumeKey = 'inzo_resume_v1';
  Map<String, int>? _resume;
  DateTime _lastSave = DateTime.now();

  Future<Map<String, int>> _resumeMap() async {
    final r = _resume;
    if (r != null) return r;
    final m = <String, int>{};
    try {
      final raw = (await SharedPreferences.getInstance()).getStringList(_resumeKey) ?? const [];
      for (final e in raw) {
        final i = e.lastIndexOf('=');
        if (i > 0) m[e.substring(0, i)] = int.tryParse(e.substring(i + 1)) ?? 0;
      }
    } catch (_) {}
    return _resume = m;
  }

  bool get _resumable => currentKind == 'audio' || duration.inSeconds >= 60;

  Future<void> _remember() async {
    final id = currentId;
    // not while a new file is being opened (its position is still 0)
    if (id == null || loading || !_resumable) return;
    final pos = position.inMilliseconds;
    final m = await _resumeMap();
    if (pos < 5000 || pos > duration.inMilliseconds - 5000) {
      m.remove(id);
    } else {
      m[id] = pos;
    }
    await _saveResume(m);
  }

  Future<void> _forget(String id) async {
    final m = await _resumeMap();
    if (m.remove(id) != null) await _saveResume(m);
  }

  Future<void> _saveResume(Map<String, int> m) async {
    // keep the 60 most recent
    while (m.length > 60) {
      m.remove(m.keys.first);
    }
    try {
      await (await SharedPreferences.getInstance()).setStringList(_resumeKey, [for (final e in m.entries) '${e.key}=${e.value}']);
    } catch (_) {}
  }

  /// Saved place in this audio, if any (shown as "continue from 3:12").
  int? resumeAt(String id) => _resume?[id];

  Future<void> seekBy(Duration d) async {
    final total = duration;
    var to = position + d;
    if (to < Duration.zero) to = Duration.zero;
    if (total > Duration.zero && to > total) to = total - const Duration(milliseconds: 300);
    await _player.seek(to);
  }

  static final VoiceEngine I = VoiceEngine._();

  final _player = AudioPlayer();
  static bool _opusReady = false;

  String? currentId; // message id playing (or paused)
  String? currentTitle;
  double speed = 1.0;
  bool loading = false;

  /// Puts the audio session in "playback" mode (bottom speaker) before playing.
  Future<void> Function()? beforePlayback;

  /// Called when a voice finishes (used to play the next one).
  void Function(String? finishedId)? onFinished;

  bool get playing => _player.playing;
  Duration get position => _player.position;
  Duration get duration => _player.duration ?? Duration.zero;

  bool isCurrent(String id) => currentId == id;

  String? currentArtist;
  String? currentCover;
  bool repeat = false;

  /// Previous / next in the chat's queue (set by the open chat).
  void Function()? onPrev;
  void Function()? onNext;

  Future<void> toggleRepeat() async {
    repeat = !repeat;
    await _player.setLoopMode(repeat ? LoopMode.one : LoopMode.off);
    notifyListeners();
  }
  String? currentKind; // 'voice' | 'audio'

  /// Plays a voice message or a music file. Keeps playing in the background and
  /// shows on the lock screen / Control Center (title, artist, cover, controls).
  Future<void> play(String id, String oggOrAudioPath, {String? title, String? artist, String? cover, String kind = 'voice'}) async {
    if (currentId == id) {
      await beforePlayback?.call();
      await _player.play();
      return;
    }
    if (currentId != null) await _remember(); // keep the place in what was playing
    loading = true;
    currentId = id;
    currentTitle = title;
    currentArtist = artist;
    currentCover = cover;
    currentKind = kind;
    notifyListeners();
    try {
      final path = oggOrAudioPath.toLowerCase().endsWith('.ogg') || oggOrAudioPath.toLowerCase().endsWith('.oga')
          ? await _toWav(oggOrAudioPath)
          : oggOrAudioPath;
      await beforePlayback?.call();
      await _player.setAudioSource(AudioSource.file(
        path,
        tag: MediaItem(
          id: id,
          title: (title == null || title.isEmpty) ? 'Inzo' : title,
          artist: artist,
          artUri: cover == null ? null : Uri.file(cover),
        ),
      ));
      await _player.setSpeed(speed);
      // long voices and music continue where you left them
      final saved = (await _resumeMap())[id];
      final total = _player.duration ?? Duration.zero;
      if (saved != null && (kind == 'audio' || total.inSeconds >= 60) && saved < total.inMilliseconds - 5000) {
        await _player.seek(Duration(milliseconds: saved));
      }
      loading = false;
      notifyListeners();
      await _player.play();
    } catch (e) {
      loading = false;
      currentId = null;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> pause() => _player.pause();

  Future<void> seekFraction(double f) async {
    final d = duration;
    if (d == Duration.zero) return;
    await _player.seek(Duration(milliseconds: (d.inMilliseconds * f.clamp(0.0, 1.0)).round()));
  }

  Future<void> cycleSpeed() async {
    speed = speed == 1.0 ? 1.5 : (speed == 1.5 ? 2.0 : 1.0);
    await _player.setSpeed(speed);
    notifyListeners();
  }

  Future<void> stop() async {
    await _remember();
    await _player.stop();
    _stopInternal();
  }

  void _stopInternal() {
    currentId = null;
    currentTitle = null;
    currentArtist = null;
    currentCover = null;
    currentKind = null;
    notifyListeners();
  }

  /// Converts a downloaded voice in advance, so tapping play starts instantly.
  Future<void> prepare(String oggPath) async {
    try {
      if (oggPath.toLowerCase().endsWith('.ogg') || oggPath.toLowerCase().endsWith('.oga')) await _toWav(oggPath);
    } catch (_) {}
  }

  // ───────────── OGG/Opus → WAV ─────────────

  static final _cache = <String, String>{};

  static Future<String> _toWav(String oggPath) async {
    final hit = _cache[oggPath];
    if (hit != null && File(hit).existsSync()) return hit;
    if (!_opusReady) {
      initOpus(await opus_flutter.load());
      _opusReady = true;
    }
    final bytes = await File(oggPath).readAsBytes();
    final packets = _oggPackets(bytes);
    if (packets.length < 3) throw StateError('Not an Opus voice message');
    final channels = packets[0].length > 9 ? packets[0][9] : 1;
    final decoder = SimpleOpusDecoder(sampleRate: 48000, channels: channels);
    final pcm = BytesBuilder(copy: false);
    try {
      for (final p in packets.skip(2)) {
        final out = decoder.decode(input: p);
        pcm.add(out.buffer.asUint8List(out.offsetInBytes, out.lengthInBytes));
      }
    } finally {
      decoder.destroy();
    }
    final data = pcm.takeBytes();
    final dir = await getTemporaryDirectory();
    final out = File('${dir.path}/voice_${oggPath.hashCode.abs()}.wav');
    await out.writeAsBytes(_wav(data, 48000, channels));
    _cache[oggPath] = out.path;
    return out.path;
  }

  /// Splits an OGG stream into its packets.
  static List<Uint8List> _oggPackets(Uint8List b) {
    final packets = <Uint8List>[];
    var current = BytesBuilder(copy: false);
    var i = 0;
    while (i + 27 <= b.length) {
      if (b[i] != 0x4F || b[i + 1] != 0x67 || b[i + 2] != 0x67 || b[i + 3] != 0x53) break; // "OggS"
      final segments = b[i + 26];
      if (i + 27 + segments > b.length) break;
      final table = b.sublist(i + 27, i + 27 + segments);
      var pos = i + 27 + segments;
      for (final len in table) {
        if (pos + len > b.length) break;
        current.add(b.sublist(pos, pos + len));
        pos += len;
        if (len < 255) {
          packets.add(current.takeBytes());
          current = BytesBuilder(copy: false);
        }
      }
      i = pos;
    }
    return packets;
  }

  static Uint8List _wav(Uint8List pcm, int rate, int channels) {
    final h = ByteData(44);
    void str(int o, String s) {
      for (var k = 0; k < s.length; k++) {
        h.setUint8(o + k, s.codeUnitAt(k));
      }
    }

    str(0, 'RIFF');
    h.setUint32(4, 36 + pcm.length, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, channels, Endian.little);
    h.setUint32(24, rate, Endian.little);
    h.setUint32(28, rate * channels * 2, Endian.little);
    h.setUint16(32, channels * 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    return (BytesBuilder(copy: false)
          ..add(h.buffer.asUint8List())
          ..add(pcm))
        .takeBytes();
  }
}
