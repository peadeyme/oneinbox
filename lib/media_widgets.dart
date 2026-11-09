import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ogg_opus_player/ogg_opus_player.dart';
import 'package:open_filex/open_filex.dart';

import 'app_state.dart';
import 'channels/telegram.dart';
import 'data.dart';
import 'media.dart';
import 'theme.dart';
import 'widgets.dart';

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

/// Opens a photo full screen, or a video / file in the system viewer.
Future<void> openMedia(BuildContext context, Message m) async {
  HapticFeedback.selectionClick();
  final fa = context.isFa;
  if (m.localPath == null) toast(context, fa ? 'در حال دانلود…' : 'Downloading…');
  final p = await resolveMedia(context, m);
  if (!context.mounted) return;
  if (p == null) {
    toast(context, fa ? 'فایل باز نشد' : 'Could not open the file');
    return;
  }
  if (m.kind == MsgKind.photo || m.kind == MsgKind.sticker) {
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, __, ___) => PhotoViewer(path: p),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  } else {
    await OpenFilex.open(p);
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
            child: IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: IconButton(
                onPressed: () => OpenFilex.open(path),
                icon: const Icon(Icons.ios_share_rounded, color: Colors.white, size: 26),
              ),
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

/// Play / pause for Telegram voice messages (OGG Opus, like Telegram itself).
class VoicePlayButton extends StatefulWidget {
  const VoicePlayButton({super.key, required this.message, required this.mine});

  final Message message;
  final bool mine;

  @override
  State<VoicePlayButton> createState() => _VoicePlayButtonState();
}

class _VoicePlayButtonState extends State<VoicePlayButton> {
  OggOpusPlayer? _player;
  bool _loading = false;
  bool _playing = false;
  Timer? _tick;
  double _pos = 0;

  @override
  void dispose() {
    _tick?.cancel();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    HapticFeedback.selectionClick();
    if (_player != null && _playing) {
      _player!.pause();
      setState(() => _playing = false);
      return;
    }
    if (_player == null) {
      setState(() => _loading = true);
      final p = await resolveMedia(context, widget.message);
      if (!mounted) return;
      setState(() => _loading = false);
      if (p == null) {
        toast(context, context.tr('پیام صوتی دانلود نشد', 'Could not load the voice message'));
        return;
      }
      _player = OggOpusPlayer(p);
      _player!.state.addListener(() {
        final st = _player?.state.value;
        if (!mounted) return;
        if (st == PlayerState.ended || st == PlayerState.idle) {
          _tick?.cancel();
          _player?.dispose();
          _player = null;
          setState(() {
            _playing = false;
            _pos = 0;
          });
        }
      });
    }
    _player!.play();
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (mounted && _player != null) setState(() => _pos = _player!.currentPosition);
    });
    setState(() => _playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.mine;
    final total = widget.message.duration;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(
        onTap: _toggle,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: mine ? Colors.white : C.accent, shape: BoxShape.circle),
          child: _loading
              ? Padding(padding: const EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2, color: mine ? C.accent : Colors.white))
              : Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: mine ? C.accent : Colors.white, size: 24),
        ),
      ),
      const SizedBox(width: 8),
      Text(
        _playing || _pos > 0 ? mmss(_pos.round()) : mmss(total),
        style: TextStyle(fontSize: 12, color: mine ? const Color(0xE6FFFFFF) : C.sub),
      ),
    ]);
  }
}
