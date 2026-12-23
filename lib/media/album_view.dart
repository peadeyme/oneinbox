import 'dart:io';
import 'dart:math' as math;

import '../widgets.dart';
import 'package:flutter/material.dart';

import '../data.dart';
import '../media.dart';
import '../media_widgets.dart';
import '../theme.dart';

/// Several photos/videos sent together, laid out like Telegram's album mosaic:
/// tiles touch each other (2 px hairline), each row's height follows the
/// photos' real proportions, and with no caption there is no bubble at all —
/// the time sits on the last photo.
class AlbumView extends StatelessWidget {
  const AlbumView({super.key, required this.items, required this.mine, required this.meta});

  final List<Message> items;
  final bool mine;
  final Widget meta;

  static const double _gap = 2;
  static const double _r = 18;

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

  /// width / height, clamped so one odd photo can't wreck the layout.
  static double _ar(Message m) => (m.width > 0 && m.height > 0) ? (m.width / m.height).clamp(0.5, 2.2) : 1.0;

  Widget _tile(BuildContext context, Message m) {
    final path = m.localPath == null ? null : Media.resolve(m.localPath!);
    final here = path != null && File(path).existsSync();
    final cover = m.kind == MsgKind.video ? (m.thumbPath == null ? null : Media.resolve(m.thumbPath!)) : path;
    final img = cover != null && File(cover).existsSync()
        ? Image.file(File(cover), fit: BoxFit.cover, gaplessPlayback: true)
        : miniThumb(m.thumb);
    return GestureDetector(
      onTap: () => openMedia(context, m, gallery: items),
      child: Stack(fit: StackFit.expand, children: [
        Container(color: C.field),
        // SizedBox.expand: the photo fills its tile edge to edge (no frame around it).
        img,
        // G3 (23-12): the same parts as a single photo: ↓, the ring with ✕, the dim layer while
        // it goes up, and a mark (tap = again) when one failed — Telegram and Instagram
        if (m.mine && m.status == -1)
          Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(color: Color(0xCCE5484D), shape: BoxShape.circle),
              child: const Icon(Icons.priority_high_rounded, color: Colors.white),
            ),
          )
        else if (m.mine && m.status == 0)
          UploadOverlay(message: m)
        else if (m.kind == MsgKind.video || !here)
          Center(child: MediaButton(message: m, readyIcon: Icons.play_arrow_rounded, size: 40, onReady: () => openMedia(context, m, gallery: items))),
      ]),
    );
  }

  /// One row: every tile gets the same height, widths follow the proportions.
  Widget _row(BuildContext context, List<Message> row, double w) {
    final sum = row.fold<double>(0, (a, m) => a + _ar(m));
    final h = ((w - _gap * (row.length - 1)) / sum).clamp(80.0, row.length == 1 ? 340.0 : 260.0);
    return SizedBox(
      height: h,
      child: Row(children: [
        for (var k = 0; k < row.length; k++) ...[
          if (k > 0) const SizedBox(width: _gap),
          Expanded(flex: (_ar(row[k]) * 1000).round(), child: _tile(context, row[k])),
        ],
      ]),
    );
  }

  /// Three items with a tall first one: big photo on one side, two stacked on the other.
  Widget _tallFirst(BuildContext context, double w) {
    final h = (w * 0.62 / _ar(items[0])).clamp(220.0, 340.0);
    final half = (h - _gap) / 2;
    return SizedBox(
      height: h,
      child: Row(children: [
        Expanded(flex: 62, child: _tile(context, items[0])),
        const SizedBox(width: _gap),
        Expanded(
          flex: 38,
          child: Column(children: [
            SizedBox(height: half, width: double.infinity, child: _tile(context, items[1])),
            const SizedBox(height: _gap),
            SizedBox(height: half, width: double.infinity, child: _tile(context, items[2])),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.sizeOf(context).width * 0.76, 300.0);
    // the caption can sit on any of the items (Telegram puts it on one of them)
    bool real(String t) => t.isNotEmpty && t != 'عکس' && t != 'Photo' && t != 'ویدیو' && t != 'Video';
    final caption = items.map((m) => m.text).firstWhere(real, orElse: () => '');
    final hasCaption = caption.isNotEmpty;

    final Widget mosaic;
    if (items.length == 3 && _ar(items[0]) < 0.9) {
      mosaic = _tallFirst(context, w);
    } else {
      final rows = _rows(items.length.clamp(1, 10));
      var i = 0;
      final children = <Widget>[];
      for (var r = 0; r < rows.length && i < items.length; r++) {
        final row = items.sublist(i, math.min(i + rows[r], items.length));
        i += row.length;
        if (children.isNotEmpty) children.add(const SizedBox(height: _gap));
        children.add(_row(context, row, w));
      }
      mosaic = Column(mainAxisSize: MainAxisSize.min, children: children);
    }

    final radius = hasCaption
        ? const BorderRadius.vertical(top: Radius.circular(_r))
        : BorderRadius.circular(_r);

    if (!hasCaption) {
      // Like Telegram: no bubble, the time floats on the last photo.
      return SizedBox(
        width: w,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(children: [
            mosaic,
            Positioned(right: 8, bottom: 8, child: meta),
          ]),
        ),
      );
    }

    return Container(
      width: w,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: mine ? C.accent : C.field,
        borderRadius: BorderRadius.circular(_r),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(borderRadius: radius, child: mosaic),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: AutoText(caption, style: TextStyle(fontSize: 15, color: C.ink))),
            const SizedBox(width: 6),
            meta,
          ]),
        ),
      ]),
    );
  }
}
