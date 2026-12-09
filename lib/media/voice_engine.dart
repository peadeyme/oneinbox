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
/// One song in the open chat's list (for the full player).
class QueueTrack {
  const QueueTrack({required this.id, required this.title, this.artist, this.cover, this.seconds = 0});

  final String id;
  final String title;
  final String? artist;
  final String? cover;
  final int seconds;
}

class VoiceEngine extends ChangeNotifier {
  VoiceEngine._() {
    () async {
      try {
        upward = (await SharedPreferences.getInstance()).getBool(_orderKey) ?? true;
        notifyListeners();
      } catch (_) {}
    }();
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
    _player.currentIndexStream.listen(_onIndex);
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

  // Android can push quiet audio louder (the assistant's voice); iPhone ignores it.
  final _loud = AndroidLoudnessEnhancer();
  late final _player = AudioPlayer(audioPipeline: AudioPipeline(androidAudioEffects: [_loud]));
  static bool _opusReady = false;

  /// Loads the Opus library once (to read or write voice messages).
  static Future<void> ensureOpus() async {
    if (_opusReady) return;
    initOpus(await opus_flutter.load());
    _opusReady = true;
  }

  String? currentId; // message id playing (or paused)
  String? currentTitle;
  double speed = 1.0;
  bool loading = false;

  /// Puts the audio session in "playback" mode (bottom speaker) before playing.
  Future<void> Function()? beforePlayback;

  /// The assistant keeps listening while it talks (so you can cut in):
  /// its own voice then plays without leaving recording mode.
  bool keepMic = false;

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

  /// The open chat's music, in play order, and a way to start one of them.
  List<QueueTrack> Function()? playlist;
  Future<void> Function(String id)? playTrack;

  /// Telegram's default: after a song, the one above it (newer → older) plays.
  bool upward = true;
  static const _orderKey = 'inzo_music_upward';

  Future<void> toggleOrder() async {
    upward = !upward;
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setBool(_orderKey, upward);
    } catch (_) {}
  }

  /// File on the phone of what's playing (for sharing).
  String? currentPath;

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
    currentPath = oggOrAudioPath;
    notifyListeners();
    if (kind == 'audio') {
      // the album art inside the file is sharp; the channel's preview is tiny
      embeddedArt(oggOrAudioPath).then((art) {
        if (art != null && currentId == id) {
          currentCover = art;
          notifyListeners();
        }
      });
    }
    try {
      final path = oggOrAudioPath.toLowerCase().endsWith('.ogg') || oggOrAudioPath.toLowerCase().endsWith('.oga')
          ? await _toWav(oggOrAudioPath)
          : oggOrAudioPath;
      if (!(kind == 'assistant' && keepMic)) await beforePlayback?.call();
      final src = AudioSource.file(
        path,
        tag: MediaItem(
          id: id,
          title: (title == null || title.isEmpty) ? 'Inzo' : title,
          artist: artist,
          artUri: cover == null ? null : Uri.file(cover),
        ),
      );
      if (kind == 'audio') {
        // music: a small list (previous · this · next) so the lock screen, Control Centre,
        // headphones, speakers and the car show ⏮ ⏭, and the next song starts by itself
        // with no gap; neighbours are downloaded while this one plays
        // ignore: deprecated_member_use
        _list = ConcatenatingAudioSource(children: [src]);
        _listIds = [id];
        await _player.setAudioSource(_list!);
      } else {
        _list = null;
        _listIds = [];
        await _player.setAudioSource(src);
      }
      await _player.setSpeed(kind == 'assistant' ? 1 : speed);
      if (Platform.isAndroid) {
        try {
          await _loud.setTargetGain(kind == 'assistant' ? 8.0 : 0); // dB
          await _loud.setEnabled(kind == 'assistant');
        } catch (_) {}
      }
      // long voices and music continue where you left them
      final saved = (await _resumeMap())[id];
      final total = _player.duration ?? Duration.zero;
      if (saved != null && (kind == 'audio' || total.inSeconds >= 60) && saved < total.inMilliseconds - 5000) {
        await _player.seek(Duration(milliseconds: saved));
      }
      loading = false;
      notifyListeners();
      if (kind == 'audio') unawaited(_fillNeighbours(id));
      await _player.play();
    } catch (e) {
      loading = false;
      currentId = null;
      notifyListeners();
      rethrow;
    }
  }

  // ───────────── music: previous / next everywhere, the next song fetched ahead ─────────────

  // ignore: deprecated_member_use
  ConcatenatingAudioSource? _list;
  List<String> _listIds = [];

  /// Downloads a song of the open chat's list (Telegram), or null when it can't.
  /// Set by the chat; it keeps working after the chat is closed while music plays.
  Future<String?> Function(String id)? fetch;

  bool get hasNextReady => _list != null && (_player.currentIndex ?? 0) + 1 < _listIds.length;
  bool get hasPrevReady => _list != null && (_player.currentIndex ?? 0) > 0;

  Future<AudioSource?> _sourceFor(QueueTrack t) async {
    final p = await fetch?.call(t.id);
    if (p == null) return null;
    final path = p.toLowerCase().endsWith('.ogg') || p.toLowerCase().endsWith('.oga') ? await _toWav(p) : p;
    final art = await embeddedArt(p) ?? t.cover;
    return AudioSource.file(path,
        tag: MediaItem(id: t.id, title: t.title.isEmpty ? 'Inzo' : t.title, artist: t.artist, artUri: art == null ? null : Uri.file(art)));
  }

  /// Puts the songs before and after [id] into the list (downloading them if needed).
  Future<void> _fillNeighbours(String id) async {
    final list = _list;
    final all = playlist?.call() ?? const <QueueTrack>[];
    final i = all.indexWhere((t) => t.id == id);
    if (list == null || i < 0) return;
    if (i + 1 < all.length && !_listIds.contains(all[i + 1].id)) {
      final s = await _sourceFor(all[i + 1]);
      final at = _listIds.indexOf(id);
      if (s != null && identical(list, _list) && at >= 0 && !_listIds.contains(all[i + 1].id)) {
        // ids first: the player reports the new position while inserting
        _listIds.insert(at + 1, all[i + 1].id);
        await list.insert(at + 1, s);
        notifyListeners();
      }
    }
    if (i > 0 && !_listIds.contains(all[i - 1].id)) {
      final s = await _sourceFor(all[i - 1]);
      final at = _listIds.indexOf(id);
      if (s != null && identical(list, _list) && at >= 0 && !_listIds.contains(all[i - 1].id)) {
        _listIds.insert(at, all[i - 1].id);
        await list.insert(at, s);
        notifyListeners();
      }
    }
  }

  /// The list moved on by itself or from the lock screen: what's playing now.
  void _onIndex(int? i) {
    if (_list == null || i == null || i < 0 || i >= _listIds.length) return;
    final id = _listIds[i];
    if (id == currentId) return;
    final prev = currentId;
    if (prev != null) _forget(prev);
    final tag = (_player.sequence != null && i < _player.sequence!.length) ? _player.sequence![i].tag : null;
    currentId = id;
    if (tag is MediaItem) {
      currentTitle = tag.title;
      currentArtist = tag.artist;
      currentCover = tag.artUri?.toFilePath();
    }
    notifyListeners();
    unawaited(_fillNeighbours(id));
  }

  /// ⏭ / ⏮ in the app: the ready neighbour without a gap, else [onNext] / [onPrev] fetch it.
  Future<void> next() async {
    if (hasNextReady) return _player.seekToNext();
    onNext?.call();
  }

  Future<void> previous() async {
    // like every player: a few seconds in, ⏮ goes back to the start
    if (position.inSeconds > 3) return _player.seek(Duration.zero);
    if (hasPrevReady) return _player.seekToPrevious();
    onPrev?.call();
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
    _list = null;
    _listIds = [];
    currentId = null;
    currentTitle = null;
    currentArtist = null;
    currentCover = null;
    currentKind = null;
    currentPath = null;
    notifyListeners();
  }

  // ───────────── album art inside the file (ID3 APIC / MP4 covr) ─────────────

  static final _art = <String, String?>{};

  static Future<String?> embeddedArt(String path) async {
    if (_art.containsKey(path)) return _art[path];
    String? out;
    try {
      final f = File(path);
      final len = await f.length();
      final raf = await f.open();
      try {
        final head = await raf.read(10);
        Uint8List? img;
        if (head.length == 10 && head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
          final size = (head[6] & 0x7f) << 21 | (head[7] & 0x7f) << 14 | (head[8] & 0x7f) << 7 | (head[9] & 0x7f);
          final tag = await raf.read(size.clamp(0, 20 * 1024 * 1024));
          img = _id3Picture(tag, head[3], head[5]);
        } else if (len < 80 * 1024 * 1024) {
          await raf.setPosition(0);
          img = _mp4Cover(await raf.read(len));
        }
        if (img != null && img.length > 512) {
          final png = img[0] == 0x89 && img[1] == 0x50;
          final dir = await getTemporaryDirectory();
          final file = File('${dir.path}/art_${path.hashCode.abs()}.${png ? 'png' : 'jpg'}');
          await file.writeAsBytes(img, flush: true);
          out = file.path;
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}
    _art[path] = out;
    return out;
  }

  static int _be(List<int> b, int o) => b[o] << 24 | b[o + 1] << 16 | b[o + 2] << 8 | b[o + 3];

  static Uint8List? _id3Picture(Uint8List t, int ver, int flags) {
    var i = 0;
    if (flags & 0x40 != 0 && t.length > 4) {
      // extended header
      final n = ver >= 4 ? ((t[0] & 0x7f) << 21 | (t[1] & 0x7f) << 14 | (t[2] & 0x7f) << 7 | (t[3] & 0x7f)) : _be(t, 0) + 4;
      i = n;
    }
    final short = ver <= 2;
    final hdr = short ? 6 : 10;
    while (i + hdr <= t.length) {
      if (t[i] == 0) break; // padding
      final id = String.fromCharCodes(t.sublist(i, i + (short ? 3 : 4)));
      final size = short
          ? (t[i + 3] << 16 | t[i + 4] << 8 | t[i + 5])
          : (ver >= 4 ? ((t[i + 4] & 0x7f) << 21 | (t[i + 5] & 0x7f) << 14 | (t[i + 6] & 0x7f) << 7 | (t[i + 7] & 0x7f)) : _be(t, i + 4));
      final start = i + hdr;
      final end = start + size;
      if (size <= 0 || end > t.length) break;
      if (id == 'APIC' || id == 'PIC') {
        final b = t.sublist(start, end);
        final enc = b[0];
        var p = 1;
        if (id == 'PIC') {
          p += 3; // image format
        } else {
          while (p < b.length && b[p] != 0) {
            p++;
          }
          p++; // mime + its zero
        }
        p++; // picture type
        // description, then the picture
        if (enc == 1 || enc == 2) {
          while (p + 1 < b.length && !(b[p] == 0 && b[p + 1] == 0)) {
            p += 2;
          }
          p += 2;
        } else {
          while (p < b.length && b[p] != 0) {
            p++;
          }
          p++;
        }
        if (p < b.length) return Uint8List.fromList(b.sublist(p));
      }
      i = end;
    }
    return null;
  }

  static Uint8List? _mp4Cover(Uint8List b) {
    // find "covr", then its "data" atom: size(4) 'data'(4) type(4) locale(4) image
    for (var i = 4; i + 24 < b.length; i++) {
      if (b[i] == 0x63 && b[i + 1] == 0x6f && b[i + 2] == 0x76 && b[i + 3] == 0x72) {
        final d = i + 4;
        if (b[d + 4] == 0x64 && b[d + 5] == 0x61 && b[d + 6] == 0x74 && b[d + 7] == 0x61) {
          final size = _be(b, d);
          final s = d + 16;
          final e = d + size;
          if (size > 16 && e <= b.length) return Uint8List.fromList(b.sublist(s, e));
        }
      }
    }
    return null;
  }

  /// Converts a downloaded voice in advance, so tapping play starts instantly.
  Future<void> prepare(String oggPath) async {
    try {
      if (oggPath.toLowerCase().endsWith('.ogg') || oggPath.toLowerCase().endsWith('.oga')) await _toWav(oggPath);
    } catch (_) {}
  }

  /// A Telegram/Bale voice (OGG/Opus) as 16 kHz mono 16-bit PCM, for reading it on
  /// the phone. Opus decodes straight to 16 kHz, so nothing is resampled.
  static Future<Uint8List> pcm16k(String oggPath) async {
    await ensureOpus();
    final packets = _oggPackets(await File(oggPath).readAsBytes());
    if (packets.length < 3) throw StateError('Not an Opus voice message');
    final channels = packets[0].length > 9 ? packets[0][9] : 1;
    final decoder = SimpleOpusDecoder(sampleRate: 16000, channels: channels);
    final pcm = BytesBuilder(copy: false);
    try {
      for (final p in packets.skip(2)) {
        final out = decoder.decode(input: p);
        if (channels == 1) {
          pcm.add(out.buffer.asUint8List(out.offsetInBytes, out.lengthInBytes));
        } else {
          final mono = Int16List(out.length ~/ channels);
          for (var i = 0; i < mono.length; i++) {
            var sum = 0;
            for (var c = 0; c < channels; c++) {
              sum += out[i * channels + c];
            }
            mono[i] = sum ~/ channels;
          }
          pcm.add(mono.buffer.asUint8List());
        }
      }
    } finally {
      decoder.destroy();
    }
    return pcm.takeBytes();
  }

  // ───────────── OGG/Opus → WAV ─────────────

  static final _cache = <String, String>{};

  static Future<String> _toWav(String oggPath) async {
    final hit = _cache[oggPath];
    if (hit != null && File(hit).existsSync()) return hit;
    await ensureOpus();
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
