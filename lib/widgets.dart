import 'ui/glass.dart';
import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'app_state.dart';
import 'data.dart';
import 'theme.dart';

/// Pressable wrapper: scales down on touch (like native iOS buttons) + light haptic.
class Tap extends StatefulWidget {
  Tap({super.key, required this.child, this.onTap, this.onLongPress, this.scale = 0.95, this.haptic = true, this.label});

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;
  final String? label;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.onTap != null || widget.onLongPress != null;
    return Semantics(
      button: true,
      label: widget.label,
      // on a computer: the hand cursor over anything clickable, right-click = long press
      child: MouseRegion(
        cursor: live ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTap: widget.onLongPress,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) HapticFeedback.selectionClick();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: Duration(milliseconds: 120),
          curve: kEase,
          child: widget.child,
        ),
      ),
      ),
    );
  }
}

/// Fades + slides its child in after an optional delay.
class Appear extends StatefulWidget {
  Appear({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = 10,
    this.duration = const Duration(milliseconds: 420),
    this.curve,
  });

  final Widget child;
  final Duration delay;
  final double offset;
  final Duration duration;
  /// D12: e.g. a springy curve for a message that just came in.
  final Curve? curve;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: widget.curve ?? kEase);
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (context, child) {
        final v = _a.value;
        return Opacity(
          opacity: (v * 1.6).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.offset * (1 - v)),
            child: Transform.scale(scale: 0.97 + 0.03 * v, child: child),
          ),
        );
      },
    );
  }
}

/// Telegram's avatar colours: a soft top-to-bottom gradient per person.
const _avatarGradients = <List<Color>>[
  [Color(0xFFFF8A73), Color(0xFFF2596D)], // red
  [Color(0xFFFFC97A), Color(0xFFF7A35C)], // orange
  [Color(0xFFA99CFF), Color(0xFF7765F0)], // violet
  [Color(0xFF9FDC85), Color(0xFF55C46E)], // green
  [Color(0xFF6FE3D3), Color(0xFF2EBCAE)], // cyan
  [Color(0xFF7FCDF8), Color(0xFF3A9DEB)], // blue
  [Color(0xFFE2A7F2), Color(0xFFC976E6)], // pink
];

List<Color> avatarGradient(String key) {
  var h = 0;
  for (final r in key.runes) {
    h = (h * 31 + r) & 0x7fffffff;
  }
  return _avatarGradients[h % _avatarGradients.length];
}

/// "AB" for Latin names (first + last), one letter for Persian names (they'd join up).
String initialsOf(String name) {
  // "_.hadi" / "@shop" → letters only (punctuation would show as "-" or "_")
  bool letter(String c) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(c);
  final words = name.trim().split(RegExp(r'[\s._\-@]+')).where((w) => w.characters.any(letter)).toList();
  if (words.isEmpty) return '?';
  String firstOf(String w) => w.characters.firstWhere(letter, orElse: () => '?').toUpperCase();
  final first = firstOf(words.first);
  if (dirOf(name) == TextDirection.rtl || words.length < 2 || !name.trim().contains(' ')) return first;
  final second = firstOf(words.last);
  return RegExp(r'[A-Za-z0-9]').hasMatch(second) ? '$first$second' : first;
}

/// Round avatar: photo, or colourful gradient initials; optional channel badge.
class Avatar extends StatelessWidget {
  Avatar({super.key, required this.customer, this.channel, this.size = 50});

  final Customer customer;
  final Channel? channel;
  final double size;

  Widget _initials(String name) {
    final text = initialsOf(name);
    return AutoText(
      text,
      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: size * (text.length > 1 ? 0.36 : 0.42), height: 1.1, letterSpacing: -0.3),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = customer.show(context.isFa);
    final ch = channel;
    final saved = customer.special == 'saved';
    final colors = saved ? const [Color(0xFF7FCDF8), Color(0xFF3A9DEB)] : avatarGradient(customer.id);
    final photo = !saved && customer.photoPath != null;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
            ),
            child: saved
                ? Icon(Icons.bookmark_rounded, color: Colors.white, size: size * 0.48)
                : photo
                    ? Image.file(
                        File(customer.photoPath!),
                        width: size,
                        height: size,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        // Decode at display size (not the full photo) — much less memory and jank in long lists.
                        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
                        errorBuilder: (_, __, ___) => _initials(name),
                      )
                    : _initials(name),
          ),
          if (customer.online && !saved)
            PositionedDirectional(
              top: size * 0.01,
              end: size * 0.01,
              child: Container(
                width: size * 0.27,
                height: size * 0.27,
                decoration: BoxDecoration(color: const Color(0xFF34C759), shape: BoxShape.circle, border: Border.all(color: C.bg, width: size * 0.05)),
              ),
            ),
          if (ch != null && !saved)
            PositionedDirectional(
              bottom: -1,
              end: -1,
              // 0.75: a little bigger (≈20 on a 48 avatar), still grey
              child: ChannelBadge(channel: ch, size: (size * 0.42).clamp(16.0, 24.0)),
            ),
        ],
      ),
    );
  }
}

/// Small round channel badge with the real logo and a ring, like Telegram's.
class ChannelBadge extends StatelessWidget {
  ChannelBadge({super.key, required this.channel, this.border = true, this.size = 19});

  final Channel channel;
  final bool border;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ring = border ? (size * 0.11).clamp(1.5, 2.5) : 0.0;
    final inner = size - ring * 2;
    final tg = channel == Channel.tg;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(ring),
      decoration: BoxDecoration(color: C.canvas, shape: BoxShape.circle),
      child: Container(
        width: inner,
        height: inner,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: C.card, shape: BoxShape.circle, border: Border.all(color: C.edge, width: 0.8)),
        // a quiet grey mark of the app (the names and photos carry the colour, not the badges)
        child: BrandIcon(channel: channel, size: inner * (tg ? 0.72 : 0.6), color: C.sub),
      ),
    );
  }
}

/// Rounded label on a tinted background.
class Pill extends StatelessWidget {
  Pill({super.key, required this.text, required this.bg, required this.ink, this.size = 11});

  final String text;
  final Color bg;
  final Color ink;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: AutoText(text, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: ink)),
      );
}

/// Grouped settings-style card.
class GroupCard extends StatelessWidget {
  GroupCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: squircle(color: C.group, radius: 22),
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1) Divider(height: 1, thickness: 1, color: C.chip),
          ],
        ]),
      );
}

class SectionLabel extends StatelessWidget {
  SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.only(start: 6, bottom: 8, top: 18),
        child: AutoText(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.sub)),
      );
}

/// Simple screen title row used by the tab pages.
class PageTitle extends StatelessWidget {
  PageTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.fromSTEB(20, 16, 12, 8),
        child: Row(children: [
          Expanded(child: AutoText(text, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Header row for pushed screens: back chevron + title.
class BackHeader extends StatelessWidget {
  BackHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.fromSTEB(6, 8, 12, 6),
        child: Row(children: [
          Tap(
            onTap: () => Navigator.of(context).maybePop(),
            label: context.tr('بازگشت', 'Back'),
            child: SizedBox(width: 44, height: 44, child: Center(child: BackChevron())),
          ),
          Expanded(
            child: AutoText(title,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

class EmptyState extends StatelessWidget {
  EmptyState({super.key, required this.icon, required this.title, required this.body, this.action, this.onAction});

  final IconData icon;
  final String title;
  final String body;
  /// AP1 (21-12): an optional next step.
  final String? action;
  final VoidCallback? onAction;

  // AP1 (21-12): the icon sits in a soft tinted circle with a faint ring, and the
  // whole thing rises in gently — empty screens no longer look broken
  @override
  Widget build(BuildContext context) => Appear(
        offset: 14,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 40, vertical: 56),
          child: Column(children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [C.accent.withAlpha(C.dark ? 60 : 40), C.accent.withAlpha(C.dark ? 20 : 12)]),
                border: Border.all(color: C.accent.withAlpha(C.dark ? 50 : 30), width: 1.2),
              ),
              child: Icon(icon, size: 36, color: C.accent.withAlpha(C.dark ? 230 : 200)),
            ),
            SizedBox(height: 16),
            AutoText(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            SizedBox(height: 6),
            AutoText(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: C.sub, height: 1.6)),
            if (action != null && onAction != null) ...[
              SizedBox(height: 18),
              Tap(
                onTap: onAction!,
                scale: 0.96,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                  decoration: BoxDecoration(color: C.accentSoft, borderRadius: BorderRadius.circular(22)),
                  child: AutoText(action!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.accent)),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// Primary purple button.
class PrimaryButton extends StatelessWidget {
  PrimaryButton({super.key, required this.label, required this.onTap, this.icon, this.color});

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? C.accentFill;
    // light buttons (e.g. the ink colour in dark mode) get dark text, so it never disappears
    final fg = bg.computeLuminance() > 0.55 ? const Color(0xFF111114) : Colors.white;
    return Tap(
      onTap: onTap,
      scale: 0.97,
      child: Container(
        height: 50,
        decoration: squircle(color: bg, radius: 16),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) ...[Icon(icon, color: fg, size: 19), SizedBox(width: 8)],
          AutoText(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15)),
        ]),
      ),
    );
  }
}

/// The sample shop only shows things: anything that would send, pay, connect or change the
/// account says so instead (0.50). True = stop here.
bool demoBlocked(BuildContext context) {
  if (!context.store.isDemo) return false;
  toast(context, context.tr('توی نمونه فقط نمایشه — برای استفاده‌ی واقعی با شماره‌ت وارد شو', 'This is only a preview — sign in with your number to use it for real'));
  return true;
}

/// A screen the sample shop can't use (connecting an app, paying…).
class DemoBlockedPage extends StatelessWidget {
  const DemoBlockedPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.lock_outline_rounded, size: 40, color: C.sub3),
              const SizedBox(height: 14),
              AutoText(context.tr('توی نمونه فقط نمایشه', 'This is only a preview'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: C.ink)),
              const SizedBox(height: 6),
              AutoText(context.tr('برای وصل کردن برنامه‌ها، خرید و فرستادن پیام با شماره‌ت وارد شو.', 'Sign in with your number to connect apps, buy and send messages.'),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: C.sub, height: 1.6)),
              const SizedBox(height: 18),
              PrimaryButton(label: context.tr('ورود با شماره', 'Sign in'), onTap: () {
                final store = context.store;
                Navigator.of(context).popUntil((r) => r.isFirst);
                store.exitDemo();
              }),
            ]),
          ),
        ),
      );
}

/// A small pill near the top (not a wide bar over the input and the mic); gone in ~1.6 s.
OverlayEntry? _toastEntry;

void toast(BuildContext context, String text) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastEntry?.remove();
  late OverlayEntry e;
  e = OverlayEntry(builder: (ctx) => _ToastPill(text: text, onDone: () {
        if (_toastEntry == e) _toastEntry = null;
        if (e.mounted) e.remove();
      }));
  _toastEntry = e;
  overlay.insert(e);
}

class _ToastPill extends StatefulWidget {
  const _ToastPill({required this.text, required this.onDone});
  final String text;
  final VoidCallback onDone;

  @override
  State<_ToastPill> createState() => _ToastPillState();
}

class _ToastPillState extends State<_ToastPill> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 200))..forward();

  @override
  void initState() {
    super.initState();
    final ms = (1400 + widget.text.length * 18).clamp(1400, 3200);
    Future<void>.delayed(Duration(milliseconds: ms), () async {
      if (!mounted) return;
      await _a.reverse();
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // C40 (19-12): low on the screen, above the keyboard / box / bottom bar — never over a
    // chat's name or the page's title
    final mq = MediaQuery.of(context);
    final bottom = math.max(mq.viewInsets.bottom, mq.padding.bottom) + 96;
    final curve = CurvedAnimation(parent: _a, curve: Curves.easeOutCubic);
    return Positioned(
      bottom: bottom,
      left: 24,
      right: 24,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: curve,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(curve),
            child: Center(
              child: Material(
                color: Colors.transparent,
                // liquid glass (0.65)
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: GlassBox(
                    radius: 20,
                    bend: GlassBend.text,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: AutoText(widget.text, textAlign: TextAlign.center, style: TextStyle(color: C.ink, fontSize: 14, fontWeight: FontWeight.w700, height: 1.45)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// iOS-style switch drawn by hand (smooth + RTL aware).
class OiSwitch extends StatelessWidget {
  OiSwitch({super.key, required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Duration(milliseconds: 260),
      width: 48,
      height: 29,
      padding: EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: value ? C.accent : C.sub3,
        borderRadius: BorderRadius.circular(16),
      ),
      child: AnimatedAlign(
        duration: Duration(milliseconds: 320),
        curve: kEase,
        alignment: value ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          width: 23,
          height: 23,
          decoration: BoxDecoration(
            color: C.card,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Color(0x38000000), blurRadius: 3, offset: Offset(0, 1))],
          ),
        ),
      ),
    );
  }
}

/// Back chevron that points the right way in RTL and LTR.
class BackChevron extends StatelessWidget {
  BackChevron({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Transform.flip(
      flipX: rtl,
      child: CustomPaint(size: Size(22, 22), painter: _ChevronPainter(color ?? C.ink)),
    );
  }
}

class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(w * 0.64, h * 0.2)
      ..lineTo(w * 0.34, h * 0.5)
      ..lineTo(w * 0.64, h * 0.8);
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.color != color;
}

/// Three bouncing dots (typing indicator).
class TypingDots extends StatefulWidget {
  TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (i) {
          final phase = (_c.value - i * 0.14) % 1.0;
          final v = phase < 0.4 ? math.sin(phase / 0.4 * math.pi) : 0.0;
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: 2),
            child: Transform.translate(
              offset: Offset(0, -4 * v),
              child: Opacity(
                opacity: 0.35 + 0.65 * v,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: C.sub, shape: BoxShape.circle),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Bar that grows from the start edge (RTL aware).
class GrowBar extends StatelessWidget {
  GrowBar({super.key, required this.color, this.height = 3, this.delay = 0, this.ms = 900});

  final Color color;
  final double height;
  final int delay;
  final int ms;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: ms + delay),
      curve: Interval(delay / (ms + delay), 1, curve: kEase),
      builder: (context, v, _) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: v,
          child: Container(height: height, color: color),
        ),
      ),
    );
  }
}


// ─────────────────────────── Long-press menu ───────────────────────────

class MenuAction {
  MenuAction({required this.icon, required this.label, required this.onTap, this.destructive = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;
}

Rect? rectOf(GlobalKey key) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  // 22-12 (F17): held rows and bubbles are shrunk a little under the finger — the place is taken
  // from the middle with the real size, so the lifted copy starts exactly where it was
  final mid = box.localToGlobal(box.size.center(Offset.zero));
  return Rect.fromCenter(center: mid, width: box.size.width, height: box.size.height);
}

/// The menu card used by both the message menu and the chat peek.
/// D11 (20-12): keep holding after a long-press and slide — the row (or reaction) under
/// your finger lights up with a small tick; lift = do it. The chat feeds the finger here.
class MenuDrag {
  static final pos = ValueNotifier<Offset?>(null);
  static VoidCallback? _release;
  static bool _moved = false;

  static void start() {
    _moved = false;
    pos.value = null;
  }

  static void move(Offset global) {
    _moved = true;
    pos.value = global;
  }

  /// The finger lifted: picks what's under it (only if it moved — a plain long-press leaves
  /// the menu open, like Telegram).
  static void release() {
    final r = _release;
    if (_moved && r != null) r();
    pos.value = null;
    _moved = false;
  }
}

class _MenuCard extends StatefulWidget {
  _MenuCard({super.key, required this.actions, required this.onPick, this.maxHeight = 600});

  final List<MenuAction> actions;
  final void Function(MenuAction a) onPick;
  final double maxHeight;

  static const rowH = 44.0;
  static double heightOf(List<MenuAction> a) {
    final gaps = a.any((x) => x.destructive) && a.any((x) => !x.destructive) ? 8.0 : 0.0;
    return a.length * rowH + gaps;
  }

  @override
  State<_MenuCard> createState() => _MenuCardState();
}

class _MenuCardState extends State<_MenuCard> {
  late final _keys = [for (final _ in widget.actions) GlobalKey()];
  int? _hot;

  @override
  void initState() {
    super.initState();
    MenuDrag.pos.addListener(_onDrag);
  }

  @override
  void dispose() {
    MenuDrag.pos.removeListener(_onDrag);
    super.dispose();
  }

  void _onDrag() {
    final p = MenuDrag.pos.value;
    int? hot;
    if (p != null) {
      for (var i = 0; i < _keys.length; i++) {
        final r = rectOf(_keys[i]);
        if (r != null && r.inflate(1).contains(p)) {
          hot = i;
          break;
        }
      }
    }
    if (hot != _hot) {
      if (hot != null) HapticFeedback.selectionClick();
      setState(() => _hot = hot);
    }
  }

  /// The row under the finger when it lifts (null = none).
  MenuAction? get hot => _hot == null ? null : widget.actions[_hot!];

  @override
  Widget build(BuildContext context) {
    final a = widget.actions;
    final rows = <Widget>[];
    for (var i = 0; i < a.length; i++) {
      // the deleting rows sit apart, after a thicker gap (Telegram)
      if (i > 0 && a[i].destructive && !a[i - 1].destructive) {
        rows.add(Container(height: 8, color: C.ink.withAlpha(C.dark ? 30 : 14)));
      } else if (i > 0) {
        rows.add(Divider(height: 0.5, thickness: 0.5, color: C.line2));
      }
      rows.add(KeyedSubtree(
        key: _keys[i],
        child: _MenuRow(action: a[i], hot: _hot == i, onTap: () => widget.onPick(a[i])),
      ));
    }
    // liquid glass (0.65): the chat bends behind the menu
    return SizedBox(
      width: 250,
      child: GlassBox(
        radius: 20,
        bend: GlassBend.text,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.maxHeight),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(mainAxisSize: MainAxisSize.min, children: rows),
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatefulWidget {
  _MenuRow({required this.action, required this.onTap, this.hot = false});

  final MenuAction action;
  final VoidCallback onTap;
  final bool hot;

  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.action.destructive ? C.red : C.ink;
    final lit = _down || widget.hot;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        height: _MenuCard.rowH,
        color: lit ? C.ink.withAlpha(C.dark ? 34 : 20) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Icon(widget.action.icon, size: 21, color: color),
          const SizedBox(width: 14),
          Expanded(child: AutoText(widget.action.label, maxLines: 1, style: TextStyle(fontSize: 16, color: color))),
        ]),
      ),
    );
  }
}

/// Telegram-style long-press: the pressed widget lifts out of the page,
/// the page blurs, reactions appear above and the menu unfolds below.
Future<void> showAnchoredMenu(
  BuildContext context, {
  required Rect origin,
  required Widget child,
  required bool alignRight,
  List<String>? reactions,
  String? currentReaction,
  void Function(String emoji)? onReact,
  required List<MenuAction> actions,
}) {
  HapticFeedback.mediumImpact();
  MenuAction? picked;
  String? pickedEmoji;
  // D11: slide from the long-press onto a row / a reaction, lift to pick it
  final cardKey = GlobalKey<_MenuCardState>();
  final emojiKeys = [for (final _ in reactions ?? const <String>[]) GlobalKey()];
  final hotEmoji = ValueNotifier<int?>(null);
  VoidCallback? closer;
  void onDrag() {
    final p = MenuDrag.pos.value;
    int? h;
    if (p != null) {
      for (var i = 0; i < emojiKeys.length; i++) {
        final r = rectOf(emojiKeys[i]);
        if (r != null && r.inflate(4).contains(p)) h = i;
      }
    }
    if (h != hotEmoji.value) {
      if (h != null) HapticFeedback.selectionClick();
      hotEmoji.value = h;
    }
  }
  MenuDrag.pos.addListener(onDrag);
  MenuDrag._release = () {
    final e = hotEmoji.value;
    final a = cardKey.currentState?.hot;
    if (e != null && reactions != null) {
      pickedEmoji = reactions[e];
    } else if (a != null) {
      picked = a;
    } else {
      return;
    }
    HapticFeedback.lightImpact();
    closer?.call();
  };
  // D11 fix (21-12): an overlay, not a route — pushing a route cancels the finger that's
  // still down, so the slide onto a row never arrived
  final route = showOverlayMenu(context, const Duration(milliseconds: 380), (ctx, anim, closeIt) {
      final mq = MediaQuery.of(ctx);
      final size = mq.size;
      final safeTop = mq.padding.top + 8;
      final safeBottom = size.height - mq.padding.bottom - 8;
      const gap = 8.0;
      closer = closeIt;
      final reactH = reactions != null ? 54.0 : 0.0;
      final menuH = math.min(_MenuCard.heightOf(actions), size.height * 0.52);
      final maxChildH = (safeBottom - safeTop - reactH - menuH - gap * 2).clamp(80.0, 2000.0);
      final childH = origin.height.clamp(0.0, maxChildH);
      final lo = safeTop + reactH + gap;
      final hi = safeBottom - menuH - gap - childH;
      var top = origin.top;
      if (top > hi) top = hi;
      if (top < lo) top = lo;

      final enter = anim.status == AnimationStatus.reverse
          ? Curves.easeInCubic.transform(anim.value)
          : Cubic(0.2, 1.12, 0.35, 1).transform(anim.value);
      final fade = Curves.easeOutCubic.transform(anim.value);
      final childTop = origin.top + (top - origin.top) * enter;
      // F17: starts from the size it has under your finger and goes back to its own — in its own
      // place (it grew past the edge and slid ~6 px before)
      final lift = 0.955 + 0.045 * fade;

      Positioned side({required double y, required Widget w}) => alignRight
          ? Positioned(top: y, right: (size.width - origin.right).clamp(8.0, size.width), child: w)
          : Positioned(top: y, left: origin.left.clamp(8.0, size.width), child: w);

      void close() => closeIt();

      return Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: close,
              // D11: the chat behind blurs (Telegram), the message stays sharp on top
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14 * fade, sigmaY: 14 * fade),
                child: Container(color: Color.fromRGBO(23, 23, 28, 0.18 * fade)),
              ),
            ),
          ),
          // The lifted widget.
          Positioned(
            top: childTop,
            left: origin.left,
            width: origin.width,
            height: childH,
            child: IgnorePointer(
              child: Transform.scale(
                scale: lift,
                // Tall messages (albums, long photos) shrink to fit instead of
                // being cut off, like Telegram.
                child: FittedBox(
                  fit: BoxFit.contain,
                  alignment: alignRight ? Alignment.topRight : Alignment.topLeft,
                  child: SizedBox(width: origin.width, height: origin.height, child: child),
                ),
              ),
            ),
          ),
          if (reactions != null && onReact != null)
            side(
              y: childTop - reactH - gap + 4,
              w: Opacity(
                opacity: fade.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: 0.6 + 0.4 * enter,
                  alignment: alignRight ? Alignment.bottomRight : Alignment.bottomLeft,
                  child: SizedBox(
                    height: reactH - 4,
                    child: GlassBox(
                    radius: 28,
                    bend: GlassBend.clear,
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < reactions.length; i++)
                        Builder(builder: (_) {
                          final st = Interval((0.12 + i * 0.07).clamp(0.0, 0.9), 1, curve: Curves.easeOutBack).transform(anim.value);
                          final e = reactions[i];
                          return GestureDetector(
                            key: emojiKeys[i],
                            onTap: () {
                              pickedEmoji = e;
                              close();
                            },
                            child: ValueListenableBuilder<int?>(
                              valueListenable: hotEmoji,
                              builder: (_, hot, child) => AnimatedScale(
                                scale: hot == i ? 1.35 : 1,
                                duration: const Duration(milliseconds: 160),
                                curve: Curves.easeOutBack,
                                child: child,
                              ),
                              child: Transform.scale(
                              scale: st.clamp(0.0, 1.4),
                              child: Container(
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: e == currentReaction ? C.accentSoft : Colors.transparent, shape: BoxShape.circle),
                                child: AutoText(e, style: TextStyle(fontSize: 25)),
                              ),
                            ),
                            ),
                          );
                        }),
                    ]),
                  ),
                  ),
                ),
              ),
            ),
          side(
            y: childTop + childH * lift + gap,
            w: Opacity(
              opacity: fade.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.5 + 0.5 * enter,
                alignment: alignRight ? Alignment.topRight : Alignment.topLeft,
                child: _MenuCard(
                  key: cardKey,
                  actions: actions,
                  maxHeight: menuH,
                  onPick: (a) {
                    picked = a;
                    close();
                  },
                ),
              ),
            ),
          ),
        ]),
      );
  });
  return route.then((_) {
    MenuDrag.pos.removeListener(onDrag);
    MenuDrag._release = null;
    hotEmoji.dispose();
    final e = pickedEmoji;
    if (e != null && onReact != null) onReact(e);
    picked?.onTap();
  });
}

/// Long-press a chat in the list: a scrollable preview of the conversation
/// grows out of the row (without marking it read) with actions below.
Future<void> showChatPeek(
  BuildContext context, {
  required Rect origin,
  required Widget header,
  required Widget body,
  required VoidCallback onOpen,
  required List<MenuAction> actions,
}) {
  HapticFeedback.mediumImpact();
  MenuAction? picked;
  var open = false;
  final peekCard = GlobalKey<_MenuCardState>();
  VoidCallback? peekClose;
  MenuDrag._release = () {
    final a = peekCard.currentState?.hot;
    if (a == null) return;
    picked = a;
    HapticFeedback.lightImpact();
    peekClose?.call();
  };
  // an overlay (not a route) so a long-press can keep sliding onto the actions
  final route = showOverlayMenu(context, const Duration(milliseconds: 420), (ctx, anim, closeIt) {
      final mq = MediaQuery.of(ctx);
      final size = mq.size;
      final menuH = actions.length * 46.5;
      final top = mq.padding.top + 10;
      final bottomLimit = size.height - mq.padding.bottom - 12 - menuH - 10;
      var bottom = top + size.height * 0.56;
      if (bottom > bottomLimit) bottom = bottomLimit;
      if (bottom < top + 160) bottom = top + 160;
      final target = Rect.fromLTRB(12, top, size.width - 12, bottom);
      final t = anim.status == AnimationStatus.reverse
          ? Curves.easeInCubic.transform(anim.value)
          : Cubic(0.2, 1.08, 0.35, 1).transform(anim.value);
      final fade = Curves.easeOutCubic.transform(anim.value);
      final r = Rect.lerp(origin, target, t)!;
      peekClose = closeIt;
      void close() => closeIt();

      return Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: close,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20 * fade, sigmaY: 20 * fade),
                child: Container(color: Color.fromRGBO(23, 23, 28, 0.25 * fade)),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: r,
            child: GestureDetector(
              onTap: () {
                open = true;
                close();
              },
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: C.card,
                  borderRadius: BorderRadius.circular(8 + 18 * t.clamp(0.0, 1.0)),
                  boxShadow: [BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.18 * fade), blurRadius: 40, offset: Offset(0, 16))],
                ),
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minWidth: target.width,
                  maxWidth: target.width,
                  minHeight: target.height,
                  maxHeight: target.height,
                  child: Opacity(
                    opacity: Interval(0.25, 1).transform(anim.value).clamp(0.0, 1.0),
                    child: Column(children: [
                      header,
                      Divider(height: 1, color: C.line),
                      Expanded(child: body),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: r.bottom + 10,
            right: 12,
            child: Opacity(
              opacity: fade.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.5 + 0.5 * t,
                alignment: Alignment.topRight,
                child: _MenuCard(
                  key: peekCard,
                  actions: actions,
                  onPick: (a) {
                    picked = a;
                    close();
                  },
                ),
              ),
            ),
          ),
        ]),
      );
  });
  return route.then((_) {
    MenuDrag._release = null;
    if (open) onOpen();
    picked?.onTap();
  });
}

// ─────────────────────────── Swipe to reply ───────────────────────────

/// Drag a message to the left to reply, like Telegram.
class SwipeToReply extends StatefulWidget {
  SwipeToReply({super.key, required this.child, required this.onReply});

  final Widget child;
  final VoidCallback onReply;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> with SingleTickerProviderStateMixin {
  static const _trigger = 56.0;
  late final AnimationController _back = AnimationController(vsync: this, duration: Duration(milliseconds: 260))
    ..addListener(() => setState(() => _dx = _from * (1 - Curves.easeOutBack.transform(_back.value))));
  double _dx = 0; // logical offset towards the start edge (positive)
  double _from = 0;
  bool _armed = false;

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = (_dx / _trigger).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _back.stop(),
      onHorizontalDragUpdate: (d) {
        final delta = -d.delta.dx; // swipe to the left, like Telegram
        setState(() => _dx = (_dx + delta * (_dx > _trigger ? 0.35 : 1)).clamp(0.0, 90.0));
        if (!_armed && _dx >= _trigger) {
          _armed = true;
          HapticFeedback.lightImpact();
        } else if (_armed && _dx < _trigger) {
          _armed = false;
        }
      },
      onHorizontalDragEnd: (_) {
        if (_armed) widget.onReply();
        _armed = false;
        _from = _dx;
        _back.forward(from: 0);
      },
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        Positioned(
          right: 4,
          child: Opacity(
            opacity: p,
            child: Transform.scale(
              scale: 0.6 + 0.4 * p,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: _armed ? C.accent : C.field, shape: BoxShape.circle),
                child: Icon(Icons.reply_rounded, size: 18, color: _armed ? Colors.white : C.sub),
              ),
            ),
          ),
        ),
        Transform.translate(offset: Offset(-_dx, 0), child: widget.child),
      ]),
    );
  }
}


/// Official brand glyph of a channel (Simple Icons, CC0), tinted.
class BrandIcon extends StatelessWidget {
  BrandIcon({super.key, required this.channel, this.size = 20, this.color});

  final Channel channel;
  final double size;
  final Color? color;

  static String? asset(Channel c) => switch (c) {
        Channel.ig => 'assets/brands/instagram.svg',
        Channel.wa => 'assets/brands/whatsapp.svg',
        Channel.tg => 'assets/brands/telegram.svg',
        _ => null,
      };

  /// Iranian messengers: a clean lettered badge in the channel's colour (no copied logos).
  static String _glyph(Channel c) => switch (c) {
        Channel.bl => 'ب',
        Channel.rb => 'ر',
        Channel.et => 'ا',
        _ => c.letter,
      };

  @override
  Widget build(BuildContext context) {
    final a = asset(channel);
    if (a == null && color != null) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(child: AutoText(_glyph(channel), style: TextStyle(color: color, fontSize: size * 0.82, fontWeight: FontWeight.w800, height: 1.1, fontFamily: 'Vazirmatn'))),
      );
    }
    if (a == null) {
      return Semantics(
        label: context.isFa ? channel.nameFa : channel.nameEn,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color ?? channel.color, borderRadius: BorderRadius.circular(size * 0.3)),
          child: AutoText(_glyph(channel), style: TextStyle(color: Colors.white, fontSize: size * 0.58, fontWeight: FontWeight.w800, height: 1.15, fontFamily: 'Vazirmatn')),
        ),
      );
    }
    return _svg(context, a!);
  }

  Widget _svg(BuildContext context, String a) => SvgPicture.asset(
        a,
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(color ?? channel.color, BlendMode.srcIn),
        semanticsLabel: context.isFa ? channel.nameFa : channel.nameEn,
      );
}


/// Text boxes write the app's language way (Persian from the right) even though the
/// layout stays left to right; boxes for links, numbers and usernames set LTR themselves.
/// A box's hint, one space in from the edge in Persian: the caret stood on its first letter.
String hintOf(String s) => fieldDir() == TextDirection.rtl ? '\u00A0$s' : s;

TextDirection fieldDir() => (AppState.current?.isFa ?? true) ? TextDirection.rtl : TextDirection.ltr;

/// Direction of a piece of text from its first strong letter, so English names
/// in a Persian UI get their "…" on the correct side (and vice versa).
TextDirection dirOf(String s) {
  var latinDigit = false;
  for (final r in s.runes) {
    if (r == 0x200F) return TextDirection.rtl; // said outright (a Persian line that begins with a Latin name)
    if (r >= 0x06F0 && r <= 0x06F9) return TextDirection.rtl; // Persian digits
    if ((r >= 0x0600 && r <= 0x06FF) || (r >= 0xFB50 && r <= 0xFDFF) || (r >= 0xFE70 && r <= 0xFEFF)) return TextDirection.rtl;
    if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) return TextDirection.ltr;
    if (r >= 0x30 && r <= 0x39) latinDigit = true;
  }
  // No letters at all: "0 / 50", "12:30" read left to right; anything else keeps RTL.
  return latinDigit ? TextDirection.ltr : TextDirection.rtl;
}

/// Direction for a one-line preview: any Persian/Arabic letter makes it right-to-left
/// (so "@shop سلام" reads naturally); otherwise left-to-right.
TextDirection previewDir(String s) {
  for (final r in s.runes) {
    if ((r >= 0x0600 && r <= 0x06FF) || (r >= 0xFB50 && r <= 0xFDFF) || (r >= 0xFE70 && r <= 0xFEFF)) return TextDirection.rtl;
  }
  for (final r in s.runes) {
    if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) return TextDirection.ltr;
  }
  return TextDirection.rtl;
}

/// Grey placeholder row shown while chats are loading.
class SkeletonRow extends StatefulWidget {
  const SkeletonRow({super.key});

  @override
  State<SkeletonRow> createState() => _SkeletonRowState();
}

class _SkeletonRowState extends State<SkeletonRow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final col = Color.lerp(C.field, C.line2, _c.value)!;
        Widget bar(double w, double h) => Container(width: w, height: h, decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(6)));
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
          child: Row(children: [
            Container(width: 46, height: 46, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                bar(130, 13),
                const SizedBox(height: 9),
                bar(200, 11),
              ]),
            ),
          ]),
        );
      },
    );
  }
}


/// Text that works inside a left-to-right layout in any language: Persian runs
/// keep their right-to-left shaping and punctuation, and line up with the layout
/// (left) unless an alignment is given.

/// A middle dot «·» next to Persian digits reads like a zero («۲ · ۷» → «۲۰۷»): in text
/// with Persian digits the separator becomes a dash.
/// Any Persian line gets «–» (not only ones with Persian digits), so rows read the same.
String faSep(String s) => s.contains('·') && s.contains(_faText) ? s.replaceAll(' · ', ' – ').replaceAll('·', '–') : s;
final _faText = RegExp('[\u0600-\u06FF]');

// ── mixed Persian / English text, like Instagram and Telegram ──
const lri = '\u2066', fsi = '\u2068', pdi = '\u2069';
final _numRun = RegExp(r'\+?[0-9۰-۹](?:[0-9۰-۹]|[ \-](?=[0-9۰-۹])){6,}');

/// Phone and card numbers written in groups («+98 990 493 0196») stay in order inside
/// right-to-left text instead of coming out as «0196 493 990 98+».
String keepNumbers(String s) {
  if (!s.contains(RegExp('[ \\-]'))) return s;
  return s.replaceAllMapped(_numRun, (m) => m[0]!.contains(RegExp(r'[ \-]')) ? '$lri${m[0]}$pdi' : m[0]!);
}

/// Each line keeps its own direction (from its first letter): a Persian line and an English
/// line in one message both read right. Only text with lines that differ is touched.
String linesOwnDir(String s) {
  if (!s.contains('\n')) return s;
  final lines = s.split('\n');
  final dirs = lines.where((l) => l.trim().isNotEmpty).map(dirOf).toSet();
  if (dirs.length < 2) return s;
  return lines.map((l) => l.isEmpty ? l : '$fsi$l$pdi').join('\n');
}

class AutoText extends StatelessWidget {
  const AutoText(this.data, {super.key, this.style, this.maxLines, this.overflow, this.textAlign, this.textDirection, this.softWrap});

  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) {
    final ambient = Directionality.of(context);
    return Text(
      keepNumbers(faSep(data)),
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      textDirection: textDirection ?? dirOf(data),
      textAlign: textAlign ?? (ambient == TextDirection.ltr ? TextAlign.left : TextAlign.right),
    );
  }
}


/// "۱۹ آبان" — Persian (Jalali) calendar date for Persian UI.
String jalaliLabel(DateTime d, {bool withYear = false}) {
  final j = toJalali(d.year, d.month, d.day);
  const months = ['فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', 'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'];
  final s = '${j.$3} ${months[j.$2 - 1]}${withYear ? ' ${j.$1}' : ''}';
  return faDigits(s);
}

/// A day and a clock, in the reader's own calendar: «۳ دی، ۱۰:۰۰» / "December 24, 10:00".
String dayClock(DateTime t, bool fa) {
  final now = DateTime.now();
  final y = t.year != now.year;
  final day = fa ? jalaliLabel(t, withYear: y) : englishDayLabel(t, withYear: y);
  return '$day${fa ? '،' : ','} ${hhmm(t.hour * 60 + t.minute, fa)}';
}

/// "November 10" — like Telegram.
String englishDayLabel(DateTime d, {bool withYear = false}) {
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return '${months[d.month - 1]} ${d.day}${withYear ? ', ${d.year}' : ''}';
}

/// Gregorian → Jalali (Solar Hijri), the standard arithmetic algorithm.
(int, int, int) toJalali(int gy, int gm, int gd) {
  const gdm = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
  final gy2 = gm > 2 ? gy + 1 : gy;
  var days = 355666 + (365 * gy) + ((gy2 + 3) ~/ 4) - ((gy2 + 99) ~/ 100) + ((gy2 + 399) ~/ 400) + gd + gdm[gm - 1];
  var jy = -1595 + (33 * (days ~/ 12053));
  days %= 12053;
  jy += 4 * (days ~/ 1461);
  days %= 1461;
  if (days > 365) {
    jy += (days - 1) ~/ 365;
    days = (days - 1) % 365;
  }
  final jm = days < 186 ? 1 + days ~/ 31 : 7 + (days - 186) ~/ 30;
  final jd = 1 + (days < 186 ? days % 31 : (days - 186) % 30);
  return (jy, jm, jd);
}

/// Time in chat lists, like Telegram: clock today, weekday this week, date before that.
String listTime(DateTime t, bool fa) {
  if (t.year < 2001) return '';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff <= 0) return hhmm(t.hour * 60 + t.minute, fa);
  if (diff < 7) {
    const fw = ['دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنجشنبه', 'جمعه', 'شنبه', 'یکشنبه'];
    const ew = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return fa ? fw[t.weekday - 1] : ew[t.weekday - 1];
  }
  if (fa) {
    final j = toJalali(t.year, t.month, t.day);
    final jn = toJalali(now.year, now.month, now.day);
    return j.$1 == jn.$1 ? jalaliLabel(t) : faDigits('${j.$1 % 100}/${j.$2}/${j.$3}');
  }
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return t.year == now.year ? '${m[t.month - 1]} ${t.day}' : '${t.month}/${t.day}/${t.year % 100}';
}

/// Exact unread count on badges ("1,284"), never a capped "999+".
String countText(int n, bool fa) {
  final s = n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return fa ? faDigits(s).replaceAll(',', '٬') : s;
}

/// Compact round unread badge: a circle for one digit, a pill that grows with more.
class UnreadBadge extends StatelessWidget {
  const UnreadBadge({super.key, required this.count, this.muted = false, this.size = 20, this.ring, this.color});

  final int count;
  final bool muted;
  final double size;
  final Color? ring;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final text = countText(count, context.isFa);
    final r = ring;
    // E8 (21-12): every new count pops the badge with a small spring
    return TweenAnimationBuilder<double>(
      key: ValueKey('ub-$count'),
      tween: Tween(begin: 0.6, end: 1),
      duration: const Duration(milliseconds: 600),
      curve: Curves.elasticOut,
      builder: (_, s, c) => Transform.scale(scale: s, child: c),
      child: AnimatedContainer(
      duration: Motion.d(200),
      curve: kEase,
      constraints: BoxConstraints(minWidth: size),
      height: size + (r == null ? 0 : 3),
      padding: EdgeInsets.symmetric(horizontal: text.length > 1 ? size * 0.3 : 0),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: muted ? C.mutedBadge : (color ?? C.accent),
        borderRadius: BorderRadius.circular(size),
        border: r == null ? null : Border.all(color: r, width: 1.5),
      ),
      child: Text(
        text,
        textDirection: TextDirection.ltr,
        style: TextStyle(color: Colors.white, fontSize: size * 0.62, fontWeight: FontWeight.w600, height: 1.05, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    ),
    );
  }
}


OverlayEntry? _hintEntry;

/// A small, quiet hint pill near the bottom (e.g. "press back again to exit").
/// Fades in and out by itself; never covers anything important.
void showHint(BuildContext context, String text, {Duration duration = const Duration(milliseconds: 1900)}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _hintEntry?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => Positioned(
      left: 0,
      right: 0,
      bottom: MediaQuery.of(ctx).padding.bottom + 96,
      child: IgnorePointer(
        child: Center(
          child: _HintPill(text: text, duration: duration, onDone: () {
            if (_hintEntry == entry) {
              entry.remove();
              _hintEntry = null;
            }
          }),
        ),
      ),
    ),
  );
  _hintEntry = entry;
  overlay.insert(entry);
}

class _HintPill extends StatefulWidget {
  const _HintPill({required this.text, required this.duration, required this.onDone});

  final String text;
  final Duration duration;
  final VoidCallback onDone;

  @override
  State<_HintPill> createState() => _HintPillState();
}

class _HintPillState extends State<_HintPill> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 200));
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _t = Timer(widget.duration, () async {
      if (!mounted) return;
      await _c.reverse();
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: _c, curve: Curves.easeOutCubic),
      child: ScaleTransition(
        scale: Tween(begin: 0.92, end: 1.0).animate(CurvedAnimation(parent: _c, curve: kEase)),
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: C.dark ? const Color(0xF23A3A43) : const Color(0xE617171C),
              borderRadius: BorderRadius.circular(18),
            ),
            child: AutoText(widget.text, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
          ),
        ),
      ),
    );
  }
}

/// A floating piece of "liquid glass": blurred and slightly more colourful
/// background, a light rim that catches the light on top, a soft shadow.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({super.key, required this.child, required this.height, required this.radius});

  final Widget child;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: height, child: GlassBox(radius: radius, bend: GlassBend.clear, child: child));
}


/// On a computer: Enter sends, Shift+Enter starts a new line. On phones the
/// keyboard's own Enter stays a new line (sending is the button).
class EnterToSend extends StatelessWidget {
  const EnterToSend({super.key, required this.onSend, required this.child});

  final VoidCallback onSend;
  final Widget child;

  static bool get desktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  Widget build(BuildContext context) {
    if (!desktop) return child;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): onSend,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): onSend,
      },
      child: child,
    );
  }
}


/// D11 fix (21-12): shows a menu in the root overlay with its own animation (forward on
/// open, reverse on close). Unlike a route it doesn't cancel the finger that opened it, so
/// a long-press can slide straight onto a row. Android back closes it.
Future<void> showOverlayMenu(BuildContext context, Duration duration, Widget Function(BuildContext ctx, Animation<double> anim, VoidCallback close) builder) {
  final done = Completer<void>();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _OverlayMenuHost(
      duration: duration,
      builder: builder,
      onGone: () {
        entry.remove();
        if (!done.isCompleted) done.complete();
      },
    ),
  );
  Overlay.of(context, rootOverlay: true).insert(entry);
  return done.future;
}

class _OverlayMenuHost extends StatefulWidget {
  const _OverlayMenuHost({required this.duration, required this.builder, required this.onGone});
  final Duration duration;
  final Widget Function(BuildContext ctx, Animation<double> anim, VoidCallback close) builder;
  final VoidCallback onGone;

  @override
  State<_OverlayMenuHost> createState() => _OverlayMenuHostState();
}

class _OverlayMenuHostState extends State<_OverlayMenuHost> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration)..forward();
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    _c.reverse().whenComplete(widget.onGone);
  }

  @override
  Future<bool> didPopRoute() async {
    _close();
    return true;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (ctx, _) => widget.builder(ctx, _c, _close));
}

/// E8 (21-12): a reaction's little burst — the emoji pops at [at] and a few sparks fly out.
void showReactBurst(BuildContext context, Offset at, String emoji) {
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry e;
  e = OverlayEntry(builder: (_) => _Burst(at: at, emoji: emoji, onDone: () => e.remove()));
  overlay.insert(e);
}

class _Burst extends StatefulWidget {
  const _Burst({required this.at, required this.emoji, required this.onDone});
  final Offset at;
  final String emoji;
  final VoidCallback onDone;

  @override
  State<_Burst> createState() => _BurstState();
}

class _BurstState extends State<_Burst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 760))..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) {
            final t = _c.value;
            final pop = Curves.elasticOut.transform((t * 1.6).clamp(0.0, 1.0));
            final fade = t < 0.7 ? 1.0 : (1 - (t - 0.7) / 0.3);
            const cols = [Color(0xFFFF5C8A), Color(0xFFFFB347), Color(0xFF9F8CFF)];
            return Stack(children: [
              for (var i = 0; i < 9; i++)
                Positioned(
                  left: widget.at.dx + math.cos(i / 9 * math.pi * 2) * 46 * Curves.easeOutCubic.transform(t) - 4,
                  top: widget.at.dy + math.sin(i / 9 * math.pi * 2) * 46 * Curves.easeOutCubic.transform(t) - 4,
                  child: Opacity(
                    opacity: (1 - t).clamp(0.0, 1.0),
                    child: Container(width: 7.0 - (i % 3), height: 7.0 - (i % 3), decoration: BoxDecoration(color: cols[i % 3], shape: BoxShape.circle)),
                  ),
                ),
              Positioned(
                left: widget.at.dx - 22,
                top: widget.at.dy - 26 - 20 * t,
                child: Opacity(opacity: fade.clamp(0.0, 1.0), child: Transform.scale(scale: 0.3 + 1.0 * pop, child: Text(widget.emoji, style: const TextStyle(fontSize: 36)))),
              ),
            ]);
          },
        ),
      );
}

/// E16 (21-12): the hold has a feel — under a still finger the child sinks a little (to 0.95
/// over the long-press time); let go or start scrolling and it springs back. The long-press
/// menu then lifts it forward.
class PressSink extends StatefulWidget {
  const PressSink({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<PressSink> createState() => _PressSinkState();
}

class _PressSinkState extends State<PressSink> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), reverseDuration: const Duration(milliseconds: 320));
  Offset? _down;
  Timer? _start;

  @override
  void dispose() {
    _start?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _release() {
    _start?.cancel();
    _down = null;
    if (_c.value > 0) _c.animateBack(0, curve: Curves.elasticOut, duration: const Duration(milliseconds: 600));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      onPointerDown: (e) {
        _down = e.position;
        _start?.cancel();
        // a short wait so a scroll doesn't make every bubble wobble
        _start = Timer(const Duration(milliseconds: 90), () {
          if (_down != null && mounted) _c.animateTo(1, curve: Curves.easeOutCubic);
        });
      },
      onPointerMove: (e) {
        if (_down != null && (e.position - _down!).distance > 8) _release();
      },
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, c) => Transform.scale(scale: 1 - 0.05 * _c.value, child: c),
        child: widget.child,
      ),
    );
  }
}
