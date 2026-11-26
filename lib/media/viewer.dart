import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:video_player/video_player.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../media.dart';
import '../media_widgets.dart';
import '../theme.dart';
import '../widgets.dart';
import 'photo_editor.dart';
import 'text_scan.dart';
import 'voice_engine.dart';

/// Telegram-style media viewer for a whole chat: swipe between photos and videos,
/// double-tap to zoom, swipe down to close, sender / time / caption on top,
/// and a toolbar: forward, edit & draw, scan text, share, save, show in chat.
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
  bool _pip = false; // Android: shrunk into the floating window
  Timer? _pipWatch;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _pipWatch?.cancel();
    _pages.dispose();
    super.dispose();
  }

  Message get _m => widget.items[_index];

  String? get _path {
    final p = _m.localPath;
    if (p == null) return null;
    final r = Media.resolve(p);
    return File(r).existsSync() ? r : null;
  }

  bool get _isVideo => _m.kind == MsgKind.video || _m.kind == MsgKind.videoNote;

  /// "Yesterday · 14:05 · 3/12" (just the time for today).
  String _whenLabel(bool fa) {
    final clock = hhmm(_m.at.hour * 60 + _m.at.minute, fa);
    final day = listTime(_m.at, fa);
    final when = day == clock ? clock : '$day · $clock';
    if (widget.items.length < 2) return when;
    final n = '${_index + 1}/${widget.items.length}';
    return '$when  ·  ${fa ? faDigits(n) : n}';
  }

  void _close() {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop();
  }

  Future<void> _edit() async {
    final p = _path;
    if (p == null) return;
    final out = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => PhotoEditor(path: p)));
    if (out == null || out == p || !mounted) return;
    final send = MediaActions.sendPhoto;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.card,
      shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.file(File(out), height: 180, fit: BoxFit.cover)),
            const SizedBox(height: 14),
            if (send != null) ...[
              PrimaryButton(label: context.tr('ارسال در همین گفتگو', 'Send in this chat'), icon: Icons.send_rounded, onTap: () => Navigator.of(ctx).pop('send')),
              const SizedBox(height: 8),
            ],
            PrimaryButton(label: context.tr('ذخیره در گالری', 'Save to Photos'), icon: Icons.download_rounded, color: const Color(0xFF3A3A44), onTap: () => Navigator.of(ctx).pop('save')),
            const SizedBox(height: 8),
            PrimaryButton(label: context.tr('اشتراک‌گذاری', 'Share'), icon: Icons.ios_share_rounded, color: const Color(0xFF6B6B76), onTap: () => Navigator.of(ctx).pop('share')),
          ]),
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'send':
        send?.call(out);
        HapticFeedback.lightImpact();
        Navigator.of(context).pop();
      case 'save':
        await saveToGallery(context, out, video: false);
      case 'share':
        await shareFile(context, out);
    }
  }

  Future<void> _pipNow() async {
    final p = _path;
    if (p == null) return;
    HapticFeedback.selectionClick();
    if (Platform.isIOS) {
      // the system player: picture-in-picture, AirPlay, keeps playing after you leave
      final pos = _VideoPlayerViewState.current?._c.value.position ?? Duration.zero;
      _VideoPlayerViewState.current?._c.pause();
      await InzoNative.playInSystemPlayer(p, position: pos, speed: _VideoPlayerViewState.current?._speed ?? 1);
      return;
    }
    final size = _VideoPlayerViewState.current?._c.value.size ?? const Size(16, 9);
    setState(() => _pip = true);
    final ok = await InzoNative.enterPip(size.width.round().clamp(1, 4000), size.height.round().clamp(1, 4000));
    if (!ok) {
      if (mounted) setState(() => _pip = false);
      return;
    }
    _pipWatch?.cancel();
    _pipWatch = Timer.periodic(const Duration(milliseconds: 800), (_) async {
      if (!await InzoNative.inPip()) {
        _pipWatch?.cancel();
        if (mounted) setState(() => _pip = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final fade = (1 - (_drag.abs() / 400)).clamp(0.0, 1.0);
    final caption = _m.caption;
    final showUi = _chrome && _drag == 0 && !_pip;
    final path = _path;
    final actions = <(IconData, String, VoidCallback)>[
      if (MediaActions.forward != null) (Icons.shortcut_rounded, context.tr('فوروارد', 'Forward'), () {
        final m = _m;
        Navigator.of(context).pop();
        MediaActions.forward!(m);
      }),
      if (!_isVideo && path != null) (Icons.brush_rounded, context.tr('ویرایش', 'Edit'), _edit),
      if (!_isVideo && path != null && InzoNative.canScanText) (Icons.document_scanner_rounded, context.tr('متن', 'Text'), () => showTextScan(context, path)),
      if (_isVideo && path != null && (Platform.isIOS || Platform.isAndroid)) (Icons.picture_in_picture_alt_rounded, context.tr('شناور', 'PiP'), _pipNow),
      if (path != null) (Icons.ios_share_rounded, context.tr('اشتراک', 'Share'), () => shareFile(context, path)),
      if (path != null) (Icons.download_rounded, context.tr('ذخیره', 'Save'), () => saveToGallery(context, path, video: _isVideo)),
    ];
    return Scaffold(
      backgroundColor: Colors.black.withAlpha((255 * fade).round()),
      body: GestureDetector(
        onVerticalDragUpdate: _zoomed || _pip ? null : (d) => setState(() => _drag += d.delta.dy),
        onVerticalDragEnd: _zoomed || _pip
            ? null
            : (d) {
                if (_drag.abs() > 120 || (d.primaryVelocity ?? 0).abs() > 900) {
                  _close();
                } else {
                  setState(() => _drag = 0);
                }
              },
        child: Stack(children: [
          Transform.translate(
            offset: Offset(0, _drag),
            child: Transform.scale(
              scale: 1 - (_drag.abs() / 2400).clamp(0.0, 0.12),
              child: PageView.builder(
                controller: _pages,
                physics: _zoomed || _pip ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
                itemCount: widget.items.length,
                onPageChanged: (i) => setState(() {
                  _index = i;
                  _zoomed = false;
                }),
                itemBuilder: (_, i) {
                  final m = widget.items[i];
                  return m.kind == MsgKind.video || m.kind == MsgKind.videoNote
                      ? _VideoPage(message: m, active: i == _index, onTap: () => setState(() => _chrome = !_chrome), chrome: _chrome && !_pip)
                      : _PhotoPage(message: m, onTap: () => setState(() => _chrome = !_chrome), onZoom: (z) => setState(() => _zoomed = z));
                },
              ),
            ),
          ),
          // top bar: close · sender + time · show in chat
          AnimatedOpacity(
            opacity: showUi ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !showUi,
              child: Container(
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000)])),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 2, 4, 14),
                    child: Row(children: [
                      _RoundBtn(icon: Icons.close_rounded, label: context.tr('بستن', 'Close'), onTap: _close),
                      Expanded(
                        child: Column(children: [
                          AutoText(widget.senderOf?.call(_m) ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15.5)),
                          AutoText(_whenLabel(fa), style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                        ]),
                      ),
                      if (MediaActions.showInChat != null)
                        _RoundBtn(
                          icon: Icons.chat_bubble_outline_rounded,
                          label: context.tr('نمایش در گفتگو', 'Show in chat'),
                          onTap: () {
                            final m = _m;
                            Navigator.of(context).pop();
                            MediaActions.showInChat!(m);
                          },
                        )
                      else
                        const SizedBox(width: 44),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          // bottom: caption + toolbar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedOpacity(
              opacity: showUi ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: IgnorePointer(
                ignoring: !showUi,
                child: Container(
                  decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xB3000000), Color(0x00000000)])),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(12, 28, 12, _isVideo ? 76 : 6),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (caption.isNotEmpty && !_isVideo)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                            child: AutoText(caption, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.45)),
                          ),
                        if (actions.isNotEmpty)
                          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                            for (final a in actions) _ToolBtn(icon: a.$1, label: a.$2, onTap: a.$3),
                          ]),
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

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        scale: 0.88,
        label: label,
        child: SizedBox(width: 44, height: 44, child: Center(child: Icon(icon, color: Colors.white, size: 25))),
      );
}

class _ToolBtn extends StatelessWidget {
  const _ToolBtn({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        scale: 0.86,
        label: label,
        child: SizedBox(
          width: 58,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.white, size: 24),
            const SizedBox(height: 4),
            AutoText(label, maxLines: 1, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
      );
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

/// Full video player: centre play / pause with ±10 s, double-tap the sides to
/// skip, time played / left, scrubbing, 1x / 1.5x / 2x, mute; controls hide by themselves.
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
  /// The video on screen (for picture-in-picture).
  static _VideoPlayerViewState? current;

  late final VideoPlayerController _c = VideoPlayerController.file(File(widget.path));
  double _speed = 1;
  bool _muted = false;
  Timer? _hide;
  bool _controls = true;
  int _skipFlash = 0; // -1 back, 1 forward (the little "10" bubble after a double tap)
  Timer? _skipTimer;

  @override
  void initState() {
    super.initState();
    if (widget.active) current = this;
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
    if (widget.active) current = this;
    if (!widget.active && _c.value.isPlaying) _c.pause();
  }

  @override
  void dispose() {
    if (current == this) current = null;
    _hide?.cancel();
    _skipTimer?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _autoHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _c.value.isPlaying) setState(() => _controls = false);
    });
  }

  void _skip(int seconds) {
    HapticFeedback.selectionClick();
    final v = _c.value;
    var to = v.position + Duration(seconds: seconds);
    if (to < Duration.zero) to = Duration.zero;
    if (to > v.duration) to = v.duration;
    _c.seekTo(to);
    _skipTimer?.cancel();
    setState(() => _skipFlash = seconds < 0 ? -1 : 1);
    _skipTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _skipFlash = 0);
    });
    _autoHide();
  }

  String _t(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget _circle(IconData icon, double size, VoidCallback onTap, {double box = 52}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: box,
          height: box,
          decoration: const BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle),
          child: Icon(icon, color: Colors.white, size: size),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final v = _c.value;
    if (!v.isInitialized) return const Center(child: CircularProgressIndicator(color: Colors.white));
    final show = _controls && widget.chrome;
    final total = v.duration.inMilliseconds;
    final pos = v.position.inMilliseconds.clamp(0, total == 0 ? 1 : total);
    final ui = show || !v.isPlaying;
    return LayoutBuilder(builder: (context, box) {
      return GestureDetector(
        onTap: () {
          setState(() => _controls = !_controls);
          widget.onTap();
          _autoHide();
        },
        // double-tap the left / right third to go back / forward 10 seconds
        onDoubleTapDown: (d) {
          final x = d.localPosition.dx / box.maxWidth;
          if (x < 0.36) _skip(-10);
          if (x > 0.64) _skip(10);
        },
        onDoubleTap: () {},
        child: Stack(alignment: Alignment.center, children: [
          Center(child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c))),
          if (_skipFlash != 0)
            Align(
              alignment: _skipFlash < 0 ? const Alignment(-0.72, 0) : const Alignment(0.72, 0),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.7, end: 1),
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                builder: (_, s, child) => Transform.scale(scale: s, child: child),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: const Color(0x80000000), borderRadius: BorderRadius.circular(22)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_skipFlash < 0 ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded, color: Colors.white, size: 22),
                    const SizedBox(width: 4),
                    const Text('10', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          AnimatedOpacity(
            opacity: ui ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !ui,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _circle(Icons.replay_10_rounded, 28, () => _skip(-10)),
                  const SizedBox(width: 26),
                  _circle(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, 42, () {
                    HapticFeedback.selectionClick();
                    v.isPlaying ? _c.pause() : _c.play();
                    _autoHide();
                  }, box: 70),
                  const SizedBox(width: 26),
                  _circle(Icons.forward_10_rounded, 28, () => _skip(10)),
                ]),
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
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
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
    });
  }
}

/// Full-screen player for music and voice messages: big cover (blurred behind),
/// scrubbing, ±15 s, previous / play / next, speed, repeat, stop.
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
        final voice = e.currentKind != 'audio';
        final total = e.duration.inMilliseconds;
        final pos = e.position.inMilliseconds.clamp(0, total == 0 ? 1 : total);
        final left = e.duration > e.position ? e.duration - e.position : Duration.zero;
        final title = e.currentTitle ?? (voice ? context.tr('پیام صوتی', 'Voice message') : '—');
        Widget art() => Container(
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(28)),
                gradient: LinearGradient(
                  colors: voice ? const [Color(0xFF7FCDF8), Color(0xFF5A4BDB)] : const [Color(0xFF6E5FE6), Color(0xFFF28AB2)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shadows: const [BoxShadow(color: Color(0x40000000), blurRadius: 40, offset: Offset(0, 18))],
              ),
              child: cover != null
                  ? Image.file(File(cover), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.music_note_rounded, color: Colors.white, size: 90))
                  : Icon(voice ? Icons.mic_rounded : Icons.music_note_rounded, color: Colors.white, size: 96),
            );
        return Scaffold(
          backgroundColor: C.bg,
          body: Stack(children: [
            if (cover != null)
              Positioned.fill(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 60, sigmaY: 60),
                  child: Opacity(opacity: C.dark ? 0.35 : 0.28, child: Image.file(File(cover), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())),
                ),
              ),
            SafeArea(
              child: GestureDetector(
                onVerticalDragEnd: (d) {
                  if ((d.primaryVelocity ?? 0) > 500) Navigator.of(context).pop();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 26),
                  child: Column(children: [
                    const SizedBox(height: 8),
                    Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3))),
                    Row(children: [
                      IconButton(onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.keyboard_arrow_down_rounded, color: C.ink, size: 32)),
                      const Spacer(),
                      IconButton(
                        tooltip: context.tr('توقف', 'Stop'),
                        onPressed: () {
                          e.stop();
                          Navigator.of(context).pop();
                        },
                        icon: Icon(Icons.stop_circle_outlined, color: C.sub, size: 26),
                      ),
                    ]),
                    const Spacer(),
                    AnimatedScale(
                      scale: e.playing ? 1 : 0.88,
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutBack,
                      child: AspectRatio(aspectRatio: 1, child: art()),
                    ),
                    const Spacer(),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AutoText(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: C.ink)),
                    ),
                    const SizedBox(height: 2),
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
                          AutoText(_t(e.position), style: TextStyle(fontSize: 12, color: C.sub, fontFeatures: const [FontFeature.tabularFigures()])),
                          const Spacer(),
                          AutoText('-${_t(left)}', style: TextStyle(fontSize: 12, color: C.sub, fontFeatures: const [FontFeature.tabularFigures()])),
                        ]),
                        const SizedBox(height: 10),
                        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                          Tap(
                            onTap: e.cycleSpeed,
                            child: Container(
                              width: 46,
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              decoration: BoxDecoration(color: e.speed == 1.0 ? Colors.transparent : C.accentSoft, borderRadius: BorderRadius.circular(10)),
                              child: Text(e.speed == 1.0 ? '1x' : (e.speed == 1.5 ? '1.5x' : '2x'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: e.speed == 1.0 ? C.text2 : C.accent)),
                            ),
                          ),
                          if (voice || e.onPrev == null)
                            IconButton(iconSize: 34, onPressed: () => e.seekBy(const Duration(seconds: -15)), icon: Icon(Icons.replay_rounded, color: C.ink))
                          else
                            IconButton(iconSize: 44, onPressed: () => e.onPrev!(), icon: Icon(Icons.skip_previous_rounded, color: C.ink)),
                          Tap(
                            scale: 0.9,
                            onTap: () => e.playing ? e.pause() : e.play(e.currentId ?? '', ''),
                            child: Container(
                              width: 78,
                              height: 78,
                              decoration: BoxDecoration(color: C.ink, shape: BoxShape.circle),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                                child: Icon(e.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(e.playing), color: C.bg, size: 46),
                              ),
                            ),
                          ),
                          if (voice || e.onNext == null)
                            IconButton(iconSize: 34, onPressed: () => e.seekBy(const Duration(seconds: 15)), icon: Transform.flip(flipX: true, child: Icon(Icons.replay_rounded, color: C.ink)))
                          else
                            IconButton(iconSize: 44, onPressed: () => e.onNext!(), icon: Icon(Icons.skip_next_rounded, color: C.ink)),
                          Tap(
                            onTap: e.toggleRepeat,
                            child: SizedBox(width: 46, child: Icon(Icons.repeat_one_rounded, color: e.repeat ? C.accent : C.sub3, size: 25)),
                          ),
                        ]),
                      ]),
                    ),
                    const SizedBox(height: 40),
                  ]),
                ),
              ),
            ),
          ]),
        );
      },
    );
  }
}
