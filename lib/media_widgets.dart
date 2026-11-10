import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ogg_opus_player/ogg_opus_player.dart';
import 'package:open_filex/open_filex.dart';
import 'package:video_player/video_player.dart';

import 'app_state.dart';
import 'channels/telegram.dart';
import 'data.dart';
import 'media.dart';
import 'theme.dart';
import 'widgets.dart';

/// Plays and records through the loud speaker (not the earpiece), like Telegram.
Future<void> setupAudio() async {
  try {
    final s = await AudioSession.instance;
    await s.configure(AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
      avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.defaultToSpeaker | AVAudioSessionCategoryOptions.allowBluetooth,
      avAudioSessionMode: AVAudioSessionMode.defaultMode,
    ));
  } catch (_) {}
}

Future<void> _activateAudio() async {
  try {
    final s = await AudioSession.instance;
    await s.setActive(true);
  } catch (_) {}
}

/// Local file for a message's media, downloading it from Telegram when needed.
Future<String?> resolveMedia(BuildContext context, Message m) async {
  if (m.localPath != null) {
    final p = Media.resolve(m.localPath!);
    if (File(p).existsSync()) return p;
  }
  final a = AppScope.read(context).hub.adapterFor(Channel.tg);
  if (a is TelegramAdapter) return a.mediaPath(m);
  return null;
}

/// Opens a photo full screen, a video in the built-in player, or a file in the system viewer.
Future<void> openMedia(BuildContext context, Message m) async {
  HapticFeedback.selectionClick();
  final fa = context.isFa;
  final p = await resolveMedia(context, m);
  if (!context.mounted) return;
  if (p == null) {
    toast(context, fa ? 'دانلود فایل انجام نشد؛ اتصال اینترنت یا پراکسی رو چک کن' : 'Download failed — check the connection or proxy');
    return;
  }
  if (m.kind == MsgKind.photo || m.kind == MsgKind.sticker) {
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, __, ___) => PhotoViewer(path: p),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  } else if (m.kind == MsgKind.video || m.kind == MsgKind.videoNote) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VideoScreen(path: p)));
  } else {
    final r = await OpenFilex.open(p);
    if (r.type != ResultType.done && context.mounted) {
      toast(context, fa ? 'برنامه‌ای برای باز کردن این فایل نیست' : 'No app can open this file');
    }
  }
}

/// Download progress of a message's file (0..1) while it downloads, null otherwise.
double? _progress(Message m) => TelegramService.I.progressOf(m.fileId);

/// Thin ring that fills while a file downloads.
class DownloadRing extends StatelessWidget {
  const DownloadRing({super.key, required this.message, required this.size, required this.color, required this.child});

  final Message message;
  final double size;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: TelegramService.I.fileTick,
      builder: (context, _, __) {
        final p = message.localPath == null ? _progress(message) : null;
        return Stack(alignment: Alignment.center, children: [
          child,
          if (p != null)
            SizedBox(
              width: size,
              height: size,
              child: CircularProgressIndicator(value: p == 0 ? null : p, strokeWidth: 2.5, color: color, backgroundColor: color.withAlpha(50)),
            ),
        ]);
      },
    );
  }
}

/// Full-screen photo with pinch-to-zoom; swipe down or tap ✕ to close.
class PhotoViewer extends StatelessWidget {
  const PhotoViewer({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0).abs() > 300) Navigator.of(context).pop();
            },
            child: InteractiveViewer(maxScale: 5, child: Center(child: Image.file(File(path)))),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            child: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28)),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: IconButton(onPressed: () => OpenFilex.open(path), icon: const Icon(Icons.ios_share_rounded, color: Colors.white, size: 26)),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Built-in video player (full screen).
class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.path});

  final String path;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  late final VideoPlayerController _c = VideoPlayerController.file(File(widget.path));
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _activateAudio();
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() => _ready = true);
      _c.play();
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Center(
          child: _ready
              ? GestureDetector(
                  onTap: () => v.isPlaying ? _c.pause() : _c.play(),
                  child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c)),
                )
              : const CircularProgressIndicator(color: Colors.white),
        ),
        if (_ready && !v.isPlaying)
          IgnorePointer(
            child: Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
              ),
            ),
          ),
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            child: IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28)),
          ),
        ),
        if (_ready)
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: VideoProgressIndicator(_c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Color(0x55FFFFFF))),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Small blurred preview that Telegram sends with photos and videos.
Widget miniThumb(String? b64, {BoxFit fit = BoxFit.cover}) {
  if (b64 == null || b64.isEmpty) return Container(color: const Color(0xFF2A2A31));
  try {
    return Image.memory(base64Decode(b64), fit: fit, gaplessPlayback: true);
  } catch (_) {
    return Container(color: const Color(0xFF2A2A31));
  }
}

String mmss(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// Telegram's voice waveform: 5-bit samples packed in a byte string.
List<double> decodeWaveform(String? b64, {int bars = 34}) {
  List<int> samples = [];
  if (b64 != null && b64.isNotEmpty) {
    try {
      final bytes = base64Decode(b64);
      final count = bytes.length * 8 ~/ 5;
      for (var i = 0; i < count; i++) {
        final bit = i * 5;
        final byte = bit >> 3;
        final shift = bit & 7;
        var v = bytes[byte] >> shift;
        if (shift > 3 && byte + 1 < bytes.length) v |= bytes[byte + 1] << (8 - shift);
        samples.add(v & 31);
      }
    } catch (_) {
      samples = [];
    }
  }
  if (samples.isEmpty) {
    final rnd = math.Random(7);
    return List.generate(bars, (_) => 0.25 + rnd.nextDouble() * 0.75);
  }
  return List.generate(bars, (i) {
    final from = i * samples.length ~/ bars;
    final to = math.max(from + 1, (i + 1) * samples.length ~/ bars);
    var peak = 0;
    for (var j = from; j < to && j < samples.length; j++) {
      peak = math.max(peak, samples[j]);
    }
    return 0.15 + 0.85 * peak / 31;
  });
}

/// Voice message: play / pause with download progress and a waveform that fills while playing.
class VoiceMessage extends StatefulWidget {
  const VoiceMessage({super.key, required this.message, required this.mine, required this.meta});

  final Message message;
  final bool mine;
  final Widget meta;

  @override
  State<VoiceMessage> createState() => _VoiceMessageState();
}

class _VoiceMessageState extends State<VoiceMessage> {
  OggOpusPlayer? _player;
  bool _loading = false;
  bool _playing = false;
  Timer? _tick;
  double _pos = 0;
  late final List<double> _bars = decodeWaveform(widget.message.waveform);

  @override
  void dispose() {
    _tick?.cancel();
    _player?.dispose();
    super.dispose();
  }

  void _reset() {
    _tick?.cancel();
    _player?.dispose();
    _player = null;
    if (mounted) {
      setState(() {
        _playing = false;
        _pos = 0;
      });
    }
  }

  Future<void> _toggle() async {
    HapticFeedback.selectionClick();
    if (_player != null && _playing) {
      _player!.pause();
      setState(() => _playing = false);
      return;
    }
    if (widget.message.fileId == null && widget.message.localPath == null) {
      toast(context, context.tr('این پیام صوتیِ نمونه‌ی دموئه', 'This is a demo voice message'));
      return;
    }
    if (_player == null) {
      setState(() => _loading = true);
      final p = await resolveMedia(context, widget.message);
      if (!mounted) return;
      setState(() => _loading = false);
      if (p == null) {
        toast(context, context.tr('پیام صوتی دانلود نشد؛ اتصال رو چک کن', 'Could not download the voice message'));
        return;
      }
      await _activateAudio();
      try {
        _player = OggOpusPlayer(p);
      } catch (_) {
        if (mounted) toast(context, context.tr('این پیام صوتی پخش نشد', 'This voice message could not be played'));
        return;
      }
      _player!.state.addListener(() {
        final st = _player?.state.value;
        if (st == PlayerState.ended || st == PlayerState.error) _reset();
      });
    }
    _player!.play();
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (mounted && _player != null) setState(() => _pos = _player!.currentPosition);
    });
    setState(() => _playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.mine;
    final total = widget.message.duration;
    final played = total == 0 ? 0.0 : (_pos / total).clamp(0.0, 1.0);
    final on = mine ? Colors.white : C.accent;
    final off = mine ? const Color(0x80FFFFFF) : C.sub3;
    return Row(children: [
      GestureDetector(
        onTap: _toggle,
        child: DownloadRing(
          message: widget.message,
          size: 44,
          color: mine ? Colors.white : C.accent,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: mine ? Colors.white : C.accent, shape: BoxShape.circle),
            child: _loading && TelegramService.I.progressOf(widget.message.fileId) == null
                ? Padding(padding: const EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2, color: mine ? C.accent : Colors.white))
                : Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: mine ? C.accent : Colors.white, size: 26),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 22,
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              for (var i = 0; i < _bars.length; i++)
                Expanded(
                  child: Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 2.6,
                      height: 3 + 19 * _bars[i],
                      decoration: BoxDecoration(color: i / _bars.length <= played && (_playing || _pos > 0) ? on : off, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 4),
          Row(children: [
            Text(_playing || _pos > 0 ? mmss(_pos.round()) : mmss(total), style: TextStyle(fontSize: 11.5, color: mine ? const Color(0xE6FFFFFF) : C.sub)),
            const Spacer(),
            widget.meta,
          ]),
        ]),
      ),
    ]);
  }
}

/// Round video message that plays inside its circle, like Telegram.
class VideoNoteMessage extends StatefulWidget {
  const VideoNoteMessage({super.key, required this.message, required this.timeLabel});

  final Message message;
  final String timeLabel;

  @override
  State<VideoNoteMessage> createState() => _VideoNoteMessageState();
}

class _VideoNoteMessageState extends State<VideoNoteMessage> {
  VideoPlayerController? _c;
  bool _loading = false;

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    HapticFeedback.selectionClick();
    final c = _c;
    if (c != null) {
      c.value.isPlaying ? c.pause() : c.play();
      setState(() {});
      return;
    }
    setState(() => _loading = true);
    final p = await resolveMedia(context, widget.message);
    if (!mounted) return;
    if (p == null) {
      setState(() => _loading = false);
      toast(context, context.tr('ویدیو مسیج دانلود نشد؛ اتصال رو چک کن', 'Could not download the video message'));
      return;
    }
    await _activateAudio();
    final ctrl = VideoPlayerController.file(File(p));
    try {
      await ctrl.initialize();
    } catch (_) {
      ctrl.dispose();
      if (mounted) {
        setState(() => _loading = false);
        toast(context, context.tr('این ویدیو پخش نشد', 'This video could not be played'));
      }
      return;
    }
    ctrl.addListener(() {
      if (!mounted) return;
      final v = ctrl.value;
      if (v.isInitialized && !v.isPlaying && v.position >= v.duration && v.duration > Duration.zero) {
        ctrl.seekTo(Duration.zero);
      }
      setState(() {});
    });
    setState(() {
      _c = ctrl;
      _loading = false;
    });
    ctrl.play();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final v = c?.value;
    final playing = v?.isPlaying ?? false;
    final progress = (v == null || v.duration.inMilliseconds == 0) ? 0.0 : v.position.inMilliseconds / v.duration.inMilliseconds;
    return GestureDetector(
      onTap: _tap,
      child: SizedBox(
        width: 210,
        height: 210,
        child: Stack(alignment: Alignment.center, children: [
          ClipOval(
            child: SizedBox(
              width: 200,
              height: 200,
              child: c != null && v!.isInitialized
                  ? FittedBox(fit: BoxFit.cover, child: SizedBox(width: v.size.width, height: v.size.height, child: VideoPlayer(c)))
                  : miniThumb(widget.message.thumb),
            ),
          ),
          if (c != null)
            SizedBox(
              width: 208,
              height: 208,
              child: CircularProgressIndicator(value: progress.clamp(0.0, 1.0), strokeWidth: 3, color: Colors.white, backgroundColor: const Color(0x33FFFFFF)),
            )
          else
            DownloadRing(
              message: widget.message,
              size: 56,
              color: Colors.white,
              child: Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle),
                child: _loading && TelegramService.I.progressOf(widget.message.fileId) == null
                    ? const Padding(padding: EdgeInsets.all(15), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
              ),
            ),
          if (c != null && !playing)
            Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 32),
            ),
          Positioned(
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: const Color(0x8C000000), borderRadius: BorderRadius.circular(10)),
              child: Text(
                c != null ? mmss(v!.position.inSeconds) : '${mmss(widget.message.duration)} · ${widget.timeLabel}',
                style: const TextStyle(fontSize: 11, color: Colors.white),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
