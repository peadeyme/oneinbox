import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// D4 (20-12) / D14 (21-12, a step darker so the light bubbles stand out): chat wallpapers like Telegram — a soft gradient with a doodle pattern, and
/// your own bubbles take their tint from the chosen wallpaper (customers' stay white).
class ChatWall {
  const ChatWall(this.id, this.fa, this.en, this.light, this.dark, this.mineLight, this.mineDark, this.doodleLight, this.doodleDark);

  final String id;
  final String fa;
  final String en;
  final List<Color> light;
  final List<Color> dark;
  final Color mineLight;
  final Color mineDark;
  final Color doodleLight;
  final Color doodleDark;

  List<Color> get colors => C.dark ? dark : light;
  Color get mine => C.dark ? mineDark : mineLight;
  Color get doodle => C.dark ? doodleDark : doodleLight;

  static const all = [
    ChatWall('lilac', 'یاسی', 'Lilac', [Color(0xFFC8BDF3), Color(0xFFDCC7EA), Color(0xFFBDCBF3)], [Color(0xFF1B1830), Color(0xFF231A2E), Color(0xFF151C30)],
        Color(0xFFEFEAFF), Color(0xFF3A3370), Color(0x3A4A3BC0), Color(0x1AFFFFFF)),
    ChatWall('mint', 'نعنایی', 'Mint', [Color(0xFFAFD69F), Color(0xFFCADFA2), Color(0xFFA3CFB4)], [Color(0xFF142219), Color(0xFF1B2416), Color(0xFF12201E)],
        Color(0xFFE3FAD3), Color(0xFF2E5236), Color(0x3A2F6A2A), Color(0x16FFFFFF)),
    ChatWall('sky', 'آسمونی', 'Sky', [Color(0xFFAFCDEF), Color(0xFFC4D9F2), Color(0xFFA6C3EB)], [Color(0xFF121B28), Color(0xFF16202E), Color(0xFF101826)],
        Color(0xFFE2F0FF), Color(0xFF27456B), Color(0x3A1E5FA5), Color(0x16FFFFFF)),
    ChatWall('peach', 'هلویی', 'Peach', [Color(0xFFF0C2A6), Color(0xFFF0D3B2), Color(0xFFEAB9C3)], [Color(0xFF2A1A16), Color(0xFF2A2018), Color(0xFF28171C)],
        Color(0xFFFFEDE0), Color(0xFF5A3628), Color(0x3AA0501F), Color(0x16FFFFFF)),
    ChatWall('sand', 'کرمی', 'Sand', [Color(0xFFDFCFAD), Color(0xFFE9DABB), Color(0xFFD6C7A3)], [Color(0xFF221F18), Color(0xFF26221A), Color(0xFF1F1C16)],
        Color(0xFFFFF6DE), Color(0xFF4D4430), Color(0x3A7A6330), Color(0x16FFFFFF)),
    ChatWall('plain', 'ساده', 'Plain', [Color(0xFFE9E7EF), Color(0xFFE9E7EF), Color(0xFFE9E7EF)], [Color(0xFF0E0D12), Color(0xFF0E0D12), Color(0xFF0E0D12)],
        Color(0xFFEAE5FF), Color(0xFF332E66), Color(0x105A4BDB), Color(0x08FFFFFF)),
  ];

  static ChatWall of(String id) => all.firstWhere((w) => w.id == id, orElse: () => all.first);
}

/// The wallpaper behind the messages: gradient + doodles, painted once (its own layer).
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({super.key, required this.wall, this.personal = false});
  final ChatWall wall;

  /// Personal mode: the doodles are of life, not of a shop.
  final bool personal;

  @override
  Widget build(BuildContext context) {
    final c = wall.colors;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c, stops: const [0, .55, 1]),
        ),
        child: wall.id == 'plain' ? const SizedBox.expand() : CustomPaint(size: Size.infinite, painter: _Doodles(wall.doodle, personal)),
      ),
    );
  }
}

/// Shop-themed doodles (bag, heart, star, chat, gift, tag, cart, box…) on a loose grid,
/// each turned a little — like Telegram's pattern, quiet enough to read over.
class _Doodles extends CustomPainter {
  _Doodles(this.tint, this.personal);
  final Color tint;
  final bool personal;

  static const _icons = [
    Icons.shopping_bag_outlined, Icons.favorite_border_rounded, Icons.star_border_rounded, Icons.chat_bubble_outline_rounded,
    Icons.card_giftcard_rounded, Icons.local_offer_outlined, Icons.shopping_cart_outlined, Icons.inventory_2_outlined,
    Icons.local_shipping_outlined, Icons.auto_awesome_outlined, Icons.emoji_emotions_outlined, Icons.checkroom_rounded,
    Icons.photo_camera_outlined, Icons.music_note_rounded, Icons.coffee_outlined, Icons.diamond_outlined,
  ];

  static const _life = [
    Icons.cake_outlined, Icons.favorite_border_rounded, Icons.star_border_rounded, Icons.chat_bubble_outline_rounded,
    Icons.card_giftcard_rounded, Icons.flight_outlined, Icons.pets_outlined, Icons.menu_book_outlined,
    Icons.wb_sunny_outlined, Icons.auto_awesome_outlined, Icons.emoji_emotions_outlined, Icons.headphones_outlined,
    Icons.photo_camera_outlined, Icons.music_note_rounded, Icons.coffee_outlined, Icons.directions_bike_outlined,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final icons = personal ? _life : _icons;
    final rnd = math.Random(7);
    const step = 62.0;
    var row = 0;
    for (var y = -10.0; y < size.height + step; y += step * .86, row++) {
      for (var x = (row.isEven ? 8.0 : 8 + step / 2); x < size.width + step; x += step) {
        final ic = icons[rnd.nextInt(icons.length)];
        final s = 20 + rnd.nextDouble() * 9;
        final tp = TextPainter(
          text: TextSpan(text: String.fromCharCode(ic.codePoint), style: TextStyle(fontFamily: ic.fontFamily, package: ic.fontPackage, fontSize: s, color: tint)),
          textDirection: TextDirection.ltr,
        )..layout();
        canvas.save();
        canvas.translate(x + rnd.nextDouble() * 12, y + rnd.nextDouble() * 12);
        canvas.rotate((rnd.nextDouble() - .5) * .9);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_Doodles old) => old.tint != tint || old.personal != personal;
}

/// The bubble shape with Telegram's little tail on the last bubble of a run.
class BubbleShape extends ShapeBorder {
  const BubbleShape({required this.mine, required this.tail, this.r = 18, this.side = BorderSide.none});

  final bool mine;
  final bool tail;
  final double r;
  final BorderSide side;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  Path _path(Rect b) {
    final p = Path();
    final rr = math.min(r, b.height / 2);
    // D6: in a run the sender-side bottom corner is small (Telegram), the last one has the tail
    final small = tail ? 4.0 : math.min(6.0, rr);
    // corners: mine → the bottom-right one carries the tail; theirs → bottom-left
    final tl = rr, tr = rr;
    final br = mine ? small : rr, bl = mine ? rr : small;
    p.moveTo(b.left + tl, b.top);
    p.lineTo(b.right - tr, b.top);
    p.arcToPoint(Offset(b.right, b.top + tr), radius: Radius.circular(tr));
    if (mine && tail) {
      p.lineTo(b.right, b.bottom - 10);
      // the tail curls out to the right and back under the bubble
      p.quadraticBezierTo(b.right + 1, b.bottom - 2, b.right + 6, b.bottom);
      p.quadraticBezierTo(b.right - 2, b.bottom + 1, b.right - 10, b.bottom);
    } else {
      p.lineTo(b.right, b.bottom - br);
      p.arcToPoint(Offset(b.right - br, b.bottom), radius: Radius.circular(br));
    }
    if (!mine && tail) {
      p.lineTo(b.left + 10, b.bottom);
      p.quadraticBezierTo(b.left + 2, b.bottom + 1, b.left - 6, b.bottom);
      p.quadraticBezierTo(b.left - 1, b.bottom - 2, b.left, b.bottom - 10);
    } else {
      p.lineTo(b.left + bl, b.bottom);
      p.arcToPoint(Offset(b.left, b.bottom - bl), radius: Radius.circular(bl));
    }
    p.lineTo(b.left, b.top + tl);
    p.arcToPoint(Offset(b.left + tl, b.top), radius: Radius.circular(tl));
    p.close();
    return p;
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect.deflate(side.width));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none || side.width == 0) return;
    canvas.drawPath(_path(rect.deflate(side.width / 2)), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) => BubbleShape(mine: mine, tail: tail, r: r * t, side: side.scale(t));
}

/// A bubble's decoration: its colour, a hairline for customers' bubbles, a soft shadow on
/// a wallpaper, the tail when it's the last of a run.
Decoration bubbleDeco({required bool mine, required bool tail, required Color color, bool line = false}) => ShapeDecoration(
      color: color,
      shape: BubbleShape(mine: mine, tail: tail, side: line ? BorderSide(color: C.edge, width: .8) : BorderSide.none),
      shadows: C.dark ? null : const [BoxShadow(color: Color(0x14000000), blurRadius: 1.5, offset: Offset(0, 1))],
    );
