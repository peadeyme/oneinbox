import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../widgets.dart';
import 'package:lottie/lottie.dart';

import '../channels/telegram.dart';
import '../data.dart';

/// Telegram sticker: static (WebP), animated (TGS, played with Lottie) or video
/// (WebM — the iPhone can't play it, so its still frame is shown).
class StickerView extends StatefulWidget {
  const StickerView({super.key, required this.message});

  final Message message;

  @override
  State<StickerView> createState() => _StickerViewState();
}

class _StickerViewState extends State<StickerView> {
  LottieComposition? _anim;
  bool _failed = false;

  Message get m => widget.message;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    // Download what we need if it isn't on the phone yet.
    if (m.localPath == null || !File(m.localPath!).existsSync()) {
      final id = m.stickerFormat == 'webm' ? m.thumbFileId : m.fileId;
      if (id == null) return;
      final p = await TelegramService.I.download(id, priority: 6);
      if (p == null) {
        if (mounted) setState(() => _failed = true);
        return;
      }
      m.localPath = p;
    }
    if (m.stickerFormat == 'tgs') {
      try {
        final raw = await File(m.localPath!).readAsBytes();
        final json = gzip.decode(raw);
        final comp = await LottieComposition.fromBytes(Uint8List.fromList(json));
        if (mounted) setState(() => _anim = comp);
      } catch (_) {
        if (mounted) setState(() => _failed = true);
      }
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final emoji = Center(child: AutoText(m.text.isEmpty ? '🙂' : m.text, style: const TextStyle(fontSize: 64)));
    if (_failed) return emoji;
    if (m.stickerFormat == 'tgs') {
      return _anim == null ? emoji : Lottie(composition: _anim, repeat: true, fit: BoxFit.contain);
    }
    final p = m.localPath;
    if (p == null || !File(p).existsSync()) return emoji;
    return Image.file(File(p), fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, __, ___) => emoji);
  }
}
