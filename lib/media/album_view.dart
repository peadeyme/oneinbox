import 'dart:io';

import '../widgets.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../media_widgets.dart';
import '../theme.dart';

/// Several photos/videos sent together, laid out like Telegram's album mosaic.
class AlbumView extends StatelessWidget {
  const AlbumView({super.key, required this.items, required this.mine, required this.meta});

  final List<Message> items;
  final bool mine;
  final Widget meta;

  static const double _w = 260;
  static const double _gap = 2;

  /// Rows of item counts: 2 → [2], 3 → [1,2], 4 → [2,2], 5 → [2,3], 6 → [3,3] …
  static List<int> _rows(int n) => switch (n) {
        1 => [1],
        2 => [2],
        3 => [1, 2],
        4 => [2, 2],
        5 => [2, 3],
        6 => [3, 3],
        7 => [1, 3, 3],
        8 => [2, 3, 3],
        9 => [3, 3, 3],
        _ => [2, 2, 3, 3],
      };

  Widget _tile(BuildContext context, Message m) {
    final img = m.localPath != null && File(m.localPath!).existsSync()
        ? Image.file(File(m.localPath!), fit: BoxFit.cover, gaplessPlayback: true)
        : miniThumb(m.thumb);
    return GestureDetector(
      onTap: () => openMedia(context, m, gallery: items),
      child: Stack(fit: StackFit.expand, children: [
        DownloadRing(message: m, size: 36, color: Colors.white, child: img),
        if (m.kind == MsgKind.video)
          Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(color: Color(0x8C000000), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows(items.length.clamp(1, 10));
    var i = 0;
    final caption = items.first.text;
    final hasCaption = caption.isNotEmpty && caption != 'عکس' && caption != 'Photo' && caption != 'ویدیو';
    return Container(
      width: _w,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: mine ? C.accent : C.field,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: _gap),
          SizedBox(
            height: rows[r] == 1 ? 190 : (rows[r] == 2 ? 128 : 86),
            child: Row(children: [
              for (var k = 0; k < rows[r]; k++) ...[
                if (k > 0) const SizedBox(width: _gap),
                if (i < items.length) Expanded(child: _tile(context, items[i++])) else const Spacer(),
              ],
            ]),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Row(children: [
            if (hasCaption)
              Expanded(child: AutoText(caption, style: TextStyle(fontSize: 15, color: mine ? Colors.white : C.ink)))
            else
              const Spacer(),
            meta,
          ]),
        ),
      ]),
    );
  }
}
