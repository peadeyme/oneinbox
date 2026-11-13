import 'dart:async';
import '../widgets.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:video_player/video_player.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../media.dart';
import '../media_widgets.dart';
import '../theme.dart';
import 'voice_engine.dart';

/// Telegram-style media viewer for a whole chat: swipe between photos and videos,
/// double-tap to zoom, swipe down to close, sender / time / caption on top.
class MediaGallery extends StatefulWidget {
  const MediaGallery({super.key, required this.items, required this.initial, this.senderOf});

  final List<Message> items;
  final int initial;
  final String Function(Message m)? senderOf;

  @override
  State<MediaGallery> createState() => _MediaGalleryState();
}

class _MediaGalleryState extends State<MediaGallery> {
  late final PageController _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  bool _chrome = true;
  bool _zoomed = false;
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Message get _m => widget.items[_index];

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final fade = (1 - (_drag.abs() / 400)).clamp(0.0, 1.0);
    final caption = _m.text;
    final showCaption = caption.isNotEmpty && caption != 'عکس' && caption != 'Photo' && caption != 'ویدیو' && caption != 'Video';
    return Scaffold(
      backgroundColor: Colors.black.withAlpha((255 * fade).round()),
      body: GestureDetector(
        onVerticalDragUpdate: _zoomed ? null : (d) => setState(() => _drag += d.delta.dy),
        onVerticalDragEnd: _zoomed
            ? null
            : (d) {
                if (_drag.abs() > 120 || (d.primaryVelocity ?? 0).abs() > 900) {
                  Navigator.of(context).pop();
                } else {
                  setState(() => _drag = 0);
                }
              },
        child: Stack(children: [
          Transform.translate(
            offset: Offset(0, _drag),
            child: PageView.builder(
              controller: _pages,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
              itemCount: widget.items.length,
              onPageChanged: (i) => setState(() {
                _index = i;
                _zoomed = false;
              }),
              itemBuilder: (_, i) {
                final m = widget.items[i];
                return m.kind == MsgKind.video || m.kind == MsgKind.videoNote
                    ? _VideoPage(message: m, active: i == _index, onTap: () => setState(() => _chrome = !_chrome), chrome: _chrome)
                    : _PhotoPage(message: m, onTap: () => setState(() => _chrome = !_chrome), onZoom: (z) => setState(() => _zoomed = z));
              },
            ),
          ),
          // top bar: close · sender + time · counter
          AnimatedOpacity(
            opacity: _chrome && _drag == 0 ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !_chrome,
              child: Container(
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000)])),
                child: SafeArea(
                  bottom: false,
                  child: Row(children: [
                    IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
                    Expanded(
                      child: Column(children: [
                        AutoText(widget.senderOf?.call(_m) ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15.5)),
                        AutoText('${ago(_m.at, fa)} · ${hhmm(_m.at.hour * 60 + _m.at.minute, fa)}', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                      ]),
                    ),
                    SizedBox(
                      width: 48,
                      child: AutoText('${_index + 1}/${widget.items.length}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          // bottom: caption + share
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedOpacity(
              opacity: _chrome && _drag == 0 ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: !_chrome,
                child: Container(
                  decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0x99000000), Color(0x00000000)])),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 8, 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Expanded(
                          child: showCaption && _m.kind != MsgKind.video
                              ? AutoText(caption, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.45))
                              : const SizedBox(),
                        ),
                        if (_m.kind != MsgKind.video)
                          IconButton(
                            onPressed: () {
                              final p = _m.localPath;
                              if (p != null) OpenFilex.open(Media.resolve(p));
                            },
                            icon: const Icon(Icons.ios_share_rounded, color: Colors.white),
                          ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Waits for a message's file (downloading it if needed) and shows progress meanwhile.
class _Local extends StatefulWidget {
  const _Local({required this.message, required this.builder});

  final Message message;
  final Widget Function(String path) builder;

  @override
  State<_Local> createState() => _LocalState();
}

class _LocalState extends State<_Local> {
  String? _path;

  @override
  void initState() {
    super.initState();
    final p = widget.message.localPath;
    if (p != null && File(Media.resolve(p)).existsSync()) {
      _path = Media.resolve(p);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final r = await resolveMedia(context, widget.message);
        if (mounted && r != null) setState(() => _path = r);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_path != null) return widget.builder(_path!);
    return Stack(alignment: Alignment.center, children: [
      Positioned.fill(child: miniThumb(widget.message.thumb, fit: BoxFit.contain)),
      ValueListenableBuilder<int>(
        valueListenable: TelegramService.I.fileTick,
        builder: (_, __, ___) {
          final p = TelegramService.I.progressOf(widget.message.fileId);
          return SizedBox(width: 54, height: 54, child: CircularProgressIndicator(value: p == null || p == 0 ? null : p, strokeWidth: 3, color: Colors.white));
        },
      ),
    ]);
  }
}

class _PhotoPage extends StatefulWidget {
  const _PhotoPage({required this.message, required this.onTap, required this.onZoom});

  final Message message;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoom;

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> with SingleTickerProviderStateMixin {
  final _t = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
  Animation<Matrix4>? _tween;
  TapDownDetails? _down;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      if (_tween != null) _t.value = _tween!.value;
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    _t.dispose();
    super.dispose();
  }

  void _doubleTap() {
    final zoomed = _t.value.getMaxScaleOnAxis() > 1.01;
    final p = _down?.localPosition ?? Offset.zero;
    final end = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translate(-p.dx * 1.5, -p.dy * 1.5)
          ..scale(2.5));
    _tween = Matrix4Tween(begin: _t.value, end: end).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
    widget.onZoom(!zoomed);
    HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    return _Local(
      message: widget.message,
      builder: (path) => GestureDetector(
        onTap: widget.onTap,
        onDoubleTapDown: (d) => _down = d,
        onDoubleTap: _doubleTap,
        child: InteractiveViewer(
          transformationController: _t,
          maxScale: 5,
          onInteractionEnd: (_) => widget.onZoom(_t.value.getMaxScaleOnAxis() > 1.01),
          child: Center(
            child: Hero(
              tag: 'media-${widget.message.id}',
              child: Image.file(File(path), fit: BoxFit.contain, gaplessPlayback: true),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full video player: centre play / pause, time played / left, scrubbing,
/// 1x / 1.5x / 2x, mute, controls that hide by themselves.
class _VideoPage extends StatelessWidget {
  const _VideoPage({required this.message, required this.active, required this.onTap, required this.chrome});

  final Message message;
  final bool active;
  final VoidCallback onTap;
  final bool chrome;

  @override
  Widget build(BuildContext context) {
    return _Local(message: message, builder: (path) => _VideoPlayerView(path: path, active: active, onTap: onTap, chrome: chrome));
  }
}

class _VideoPlayerView extends StatefulWidget {
  const _VideoPlayerView({required this.path, required this.active, required this.onTap, required this.chrome});

  final String path;
  final bool active;
  final VoidCallback onTap;
  final bool chrome;

  @override
  State<_VideoPlayerView> createState() => _VideoPlayerViewState();
}

class _VideoPlayerViewState extends State<_VideoPlayerView> {
  late final VideoPlayerController _c = VideoPlayerController.file(File(widget.path));
  double _speed = 1;
  bool _muted = false;
  Timer? _hide;
  bool _controls = true;

  @override
  void initState() {
    super.initState();
    if (VoiceEngine.I.playing) VoiceEngine.I.pause();
    audioForPlayback();
    _c.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      if (widget.active) {
        _c.play();
        _autoHide();
      }
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(_VideoPlayerView old) {
    super.didUpdateWidget(old);
    if (!widget.active && _c.value.isPlaying) _c.pause();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _autoHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _c.value.isPlaying) setState(() => _controls = false);
    });
  }

  String _t(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    if (!v.isInitialized) return const Center(child: CircularProgressIndicator(color: Colors.white));
    final show = _controls && widget.chrome;
    final total = v.duration.inMilliseconds;
    final pos = v.position.inMilliseconds.clamp(0, total == 0 ? 1 : total);
    return GestureDetector(
      onTap: () {
        setState(() => _controls = !_controls);
        widget.onTap();
        _autoHide();
      },
      child: Stack(alignment: Alignment.center, children: [
        Center(child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c))),
        AnimatedOpacity(
          opacity: show || !v.isPlaying ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              v.isPlaying ? _c.pause() : _c.play();
              _autoHide();
            },
            child: Container(
              width: 68,
              height: 68,
              decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle),
              child: Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 42),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AnimatedOpacity(
            opacity: show ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !show,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                          activeTrackColor: Colors.white,
                          inactiveTrackColor: const Color(0x55FFFFFF),
                          thumbColor: Colors.white,
                        ),
                        child: Slider(
                          value: pos.toDouble(),
                          max: (total == 0 ? 1 : total).toDouble(),
                          onChanged: (x) {
                            _c.seekTo(Duration(milliseconds: x.round()));
                            _autoHide();
                          },
                        ),
                      ),
                      Row(children: [
                        AutoText(_t(v.position), style: const TextStyle(color: Colors.white, fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()])),
                        const Spacer(),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _muted = !_muted);
                            _c.setVolume(_muted ? 0 : 1);
                          },
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white, size: 22)),
                        ),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _speed = _speed == 1 ? 1.5 : (_speed == 1.5 ? 2 : 1);
                            _c.setPlaybackSpeed(_speed);
                            setState(() {});
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(border: Border.all(color: Colors.white70), borderRadius: BorderRadius.circular(8)),
                            child: AutoText(_speed == 1 ? '1x' : (_speed == 1.5 ? '1.5x' : '2x'), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        AutoText('-${_t(v.duration - v.position)}', style: const TextStyle(color: Colors.white, fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()])),
                      ]),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Full-screen music player (like Apple Music): big cover, title, artist,
/// scrubbing, previous / play / next, speed and repeat.
class MusicPlayerScreen extends StatelessWidget {
  const MusicPlayerScreen({super.key});

  String _t(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: VoiceEngine.I,
      builder: (context, _) {
        final e = VoiceEngine.I;
        final cover = e.currentCover;
        final total = e.duration.inMilliseconds;
        final pos = e.position.inMilliseconds.clamp(0, total == 0 ? 1 : total);
        return Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 26),
              child: Column(children: [
                const SizedBox(height: 8),
                Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: IconButton(onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.keyboard_arrow_down_rounded, color: C.ink, size: 30)),
                ),
                const Spacer(),
                AnimatedScale(
                  scale: e.playing ? 1 : 0.86,
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutBack,
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: const LinearGradient(colors: [Color(0xFF4F3BD8), Color(0xFFF28AB2)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 30, offset: Offset(0, 14))],
                      ),
                      child: cover != null
                          ? Image.file(File(cover), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.music_note_rounded, color: Colors.white, size: 90))
                          : const Icon(Icons.music_note_rounded, color: Colors.white, size: 90),
                    ),
                  ),
                ),
                const Spacer(),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AutoText(e.currentTitle ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: C.ink)),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AutoText(e.currentArtist ?? '', maxLines: 1, style: TextStyle(fontSize: 16, color: C.sub)),
                ),
                const SizedBox(height: 14),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        activeTrackColor: C.ink,
                        inactiveTrackColor: C.line2,
                        thumbColor: C.ink,
                      ),
                      child: Slider(value: pos.toDouble(), max: (total == 0 ? 1 : total).toDouble(), onChanged: (x) => e.seekFraction(total == 0 ? 0 : x / total)),
                    ),
                    Row(children: [
                      AutoText(_t(e.position), style: TextStyle(fontSize: 12, color: C.sub)),
                      const Spacer(),
                      AutoText('-${_t(e.duration - e.position)}', style: TextStyle(fontSize: 12, color: C.sub)),
                    ]),
                    const SizedBox(height: 14),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                      GestureDetector(
                        onTap: e.cycleSpeed,
                        child: AutoText(e.speed == 1.0 ? '1x' : (e.speed == 1.5 ? '1.5x' : '2x'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.text2)),
                      ),
                      IconButton(iconSize: 44, onPressed: e.onPrev == null ? null : () => e.onPrev!(), icon: Icon(Icons.skip_previous_rounded, color: C.ink)),
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          e.playing ? e.pause() : e.play(e.currentId ?? '', '');
                        },
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(color: C.ink, shape: BoxShape.circle),
                          child: Icon(e.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: C.bg, size: 44),
                        ),
                      ),
                      IconButton(iconSize: 44, onPressed: e.onNext == null ? null : () => e.onNext!(), icon: Icon(Icons.skip_next_rounded, color: C.ink)),
                      GestureDetector(
                        onTap: e.toggleRepeat,
                        child: Icon(Icons.repeat_one_rounded, color: e.repeat ? C.accent : C.sub3, size: 24),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(height: 36),
              ]),
            ),
          ),
        );
      },
    );
  }
}
