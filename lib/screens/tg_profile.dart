import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../app_state.dart';
import '../channels/telegram.dart';
import '../data.dart';
import '../media_widgets.dart';
import '../theme.dart';
import '../widgets.dart';

/// Telegram-style profile header: swipe through profile photos (profile videos
/// play by themselves), tap for full screen, then name, last seen, phone, username, bio.
class TgProfileHeader extends StatefulWidget {
  const TgProfileHeader({super.key, required this.conv});

  final Conversation conv;

  @override
  State<TgProfileHeader> createState() => _TgProfileHeaderState();
}

class _TgProfileHeaderState extends State<TgProfileHeader> {
  List<(int, int?)> _photos = [];
  final _paths = <int, String>{};
  (String, String, String) _info = ('', '', '');
  int _page = 0;

  TelegramAdapter? get _tg {
    final a = AppScope.read(context).hub.adapterFor(Channel.tg);
    return a is TelegramAdapter ? a : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final tg = _tg;
    if (tg == null) return;
    try {
      final photos = await tg.profilePhotos(widget.conv);
      final info = await tg.profileInfo(widget.conv);
      if (!mounted) return;
      setState(() {
        _photos = photos;
        _info = info;
      });
      for (final p in photos.take(6)) {
        final path = await TelegramService.I.download(p.$2 ?? p.$1, priority: 10);
        if (path != null && mounted) setState(() => _paths[p.$2 ?? p.$1] = path);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final cust = store.customer(widget.conv.customerId);
    final presence = _tg?.presence(widget.conv, fa) ?? '';
    final w = MediaQuery.sizeOf(context).width;

    Widget media(int i) {
      final p = _photos[i];
      final path = _paths[p.$2 ?? p.$1];
      if (path == null) return Container(color: cust.tintColor, child: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
      if (p.$2 != null) return _LoopVideo(path: path);
      return Image.file(File(path), fit: BoxFit.cover, gaplessPlayback: true);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: w * 0.9,
        child: Stack(fit: StackFit.expand, children: [
          if (_photos.isEmpty)
            Container(
              color: cust.tintColor,
              alignment: Alignment.center,
              child: cust.photoPath != null
                  ? Image.file(File(cust.photoPath!), fit: BoxFit.cover, width: w, height: w * 0.9)
                  : AutoText(cust.show(fa).isEmpty ? '?' : cust.show(fa).characters.first, style: TextStyle(fontSize: 90, fontWeight: FontWeight.w700, color: cust.inkColor)),
            )
          else
            PageView.builder(
              itemCount: _photos.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => GestureDetector(
                onTap: () {
                  final path = _paths[_photos[i].$2 ?? _photos[i].$1];
                  if (path == null) return;
                  HapticFeedback.selectionClick();
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => _photos[i].$2 != null ? VideoScreen(path: path) : PhotoViewer(path: path),
                  ));
                },
                child: media(i),
              ),
            ),
          // Telegram-style page bars on top
          if (_photos.length > 1)
            Positioned(
              top: 8,
              left: 10,
              right: 10,
              child: Row(children: [
                for (var i = 0; i < _photos.length; i++)
                  Expanded(
                    child: Container(
                      height: 3,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(color: i == _page ? Colors.white : const Color(0x66FFFFFF), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
              ]),
            ),
          // name over a soft gradient, like Telegram
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 40, 18, 14),
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x99000000)])),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                AutoText(cust.show(fa), textDirection: dirOf(cust.show(fa)), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700)),
                if (presence.isNotEmpty) AutoText(presence, style: const TextStyle(color: Color(0xDDFFFFFF), fontSize: 14)),
              ]),
            ),
          ),
        ]),
      ),
      if (_info.$1.isNotEmpty || _info.$2.isNotEmpty || _info.$3.isNotEmpty)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          decoration: BoxDecoration(color: C.group, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            if (_info.$2.isNotEmpty) _row(context, _info.$2, context.tr('موبایل', 'mobile'), ltr: true),
            if (_info.$3.isNotEmpty) _row(context, _info.$3, context.tr('یوزرنیم', 'username'), ltr: true),
            if (_info.$1.isNotEmpty) _row(context, _info.$1, context.tr('بیو', 'bio')),
          ]),
        ),
    ]);
  }

  Widget _row(BuildContext context, String value, String label, {bool ltr = false}) => GestureDetector(
        onLongPress: () {
          Clipboard.setData(ClipboardData(text: value));
          HapticFeedback.mediumImpact();
          toast(context, context.tr('کپی شد', 'Copied'));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(value, textDirection: ltr ? TextDirection.ltr : dirOf(value), style: TextStyle(fontSize: 16, color: C.ink)),
            const SizedBox(height: 2),
            AutoText(label, style: TextStyle(fontSize: 12.5, color: C.accent)),
          ]),
        ),
      );
}

/// Silent looping profile video.
class _LoopVideo extends StatefulWidget {
  const _LoopVideo({required this.path});

  final String path;

  @override
  State<_LoopVideo> createState() => _LoopVideoState();
}

class _LoopVideoState extends State<_LoopVideo> {
  late final VideoPlayerController _c = VideoPlayerController.file(File(widget.path));

  @override
  void initState() {
    super.initState();
    _c
      ..setLooping(true)
      ..setVolume(0)
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() {});
        _c.play();
      });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_c.value.isInitialized) return Container(color: Colors.black);
    return FittedBox(fit: BoxFit.cover, child: SizedBox(width: _c.value.size.width, height: _c.value.size.height, child: VideoPlayer(_c)));
  }
}
