import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'data.dart';
import 'theme.dart';

/// Pressable wrapper: scales down on touch (like native iOS buttons) + light haptic.
class Tap extends StatefulWidget {
  const Tap({super.key, required this.child, this.onTap, this.scale = 0.95, this.haptic = true, this.label});

  final Widget child;
  final VoidCallback? onTap;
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
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) HapticFeedback.selectionClick();
                widget.onTap!();
              },
        child: AnimatedScale(
          scale: _down ? widget.scale : 1,
          duration: const Duration(milliseconds: 140),
          curve: kEase,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Fades + slides its child in after an optional delay.
class Appear extends StatefulWidget {
  const Appear({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = 10,
    this.duration = const Duration(milliseconds: 420),
  });

  final Widget child;
  final Duration delay;
  final double offset;
  final Duration duration;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: kEase);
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
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.offset * (1 - v)),
            child: Transform.scale(scale: 0.97 + 0.03 * v, child: child),
          ),
        );
      },
    );
  }
}

/// Round avatar with initial + optional small channel badge.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.customer, this.channel, this.size = 50});

  final Customer customer;
  final Channel? channel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = customer.show(context.isFa);
    final ch = channel;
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
            decoration: BoxDecoration(color: customer.tintColor, shape: BoxShape.circle),
            child: Text(
              name.isEmpty ? '?' : name.substring(0, 1),
              style: TextStyle(color: customer.inkColor, fontWeight: FontWeight.w800, fontSize: size * 0.38, height: 1.1),
            ),
          ),
          if (ch != null)
            PositionedDirectional(
              bottom: -2,
              end: -4,
              child: ChannelBadge(channel: ch),
            ),
        ],
      ),
    );
  }
}

/// Small colored IG / WA / TG badge.
class ChannelBadge extends StatelessWidget {
  const ChannelBadge({super.key, required this.channel, this.border = true});

  final Channel channel;
  final bool border;

  @override
  Widget build(BuildContext context) => Container(
        height: 19,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: channel.color,
          borderRadius: BorderRadius.circular(10),
          border: border ? Border.all(color: Colors.white, width: 2) : null,
        ),
        child: Text(
          channel.letter,
          style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800, height: 1),
        ),
      );
}

/// Rounded label on a tinted background.
class Pill extends StatelessWidget {
  const Pill({super.key, required this.text, required this.bg, required this.ink, this.size = 11});

  final String text;
  final Color bg;
  final Color ink;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: ink)),
      );
}

/// Grouped settings-style card.
class GroupCard extends StatelessWidget {
  const GroupCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: const Color(0xFFF6F6F9), borderRadius: BorderRadius.circular(18)),
        child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1) const Divider(height: 1, thickness: 1, color: Color(0xFFECECF0)),
          ],
        ]),
      );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 6, bottom: 8, top: 18),
        child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.sub)),
      );
}

/// Simple screen title row used by the tab pages.
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 12, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Header row for pushed screens: back chevron + title.
class BackHeader extends StatelessWidget {
  const BackHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(6, 8, 12, 6),
        child: Row(children: [
          Tap(
            onTap: () => Navigator.of(context).maybePop(),
            label: context.tr('بازگشت', 'Back'),
            child: const SizedBox(width: 44, height: 44, child: Center(child: BackChevron())),
          ),
          Expanded(
            child: Text(title,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 60),
        child: Column(children: [
          Icon(icon, size: 40, color: const Color(0xFFB9B9C4)),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: C.sub, height: 1.6)),
        ]),
      );
}

/// Primary purple button.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onTap, this.icon, this.color = C.accent});

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        scale: 0.97,
        child: Container(
          height: 50,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(15)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[Icon(icon, color: Colors.white, size: 19), const SizedBox(width: 8)],
            Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
          ]),
        ),
      );
}

void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      duration: const Duration(milliseconds: 1800),
    ));
}

/// iOS-style switch drawn by hand (smooth + RTL aware).
class OiSwitch extends StatelessWidget {
  const OiSwitch({super.key, required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      width: 48,
      height: 29,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: value ? C.accent : const Color(0xFFD4D4DC),
        borderRadius: BorderRadius.circular(15),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 300),
        curve: kEase,
        alignment: value ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          width: 23,
          height: 23,
          decoration: const BoxDecoration(
            color: Colors.white,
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
  const BackChevron({super.key, this.color = C.ink});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Transform.flip(
      flipX: rtl,
      child: CustomPaint(size: const Size(22, 22), painter: _ChevronPainter(color)),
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
  const TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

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
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Transform.translate(
              offset: Offset(0, -4 * v),
              child: Opacity(
                opacity: 0.35 + 0.65 * v,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(color: C.sub, shape: BoxShape.circle),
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
  const GrowBar({super.key, required this.color, this.height = 3, this.delay = 0, this.ms = 900});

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
  const MenuAction({required this.icon, required this.label, required this.onTap, this.destructive = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;
}

Rect? rectOf(GlobalKey key) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The menu card used by both the message menu and the chat peek.
class _MenuCard extends StatelessWidget {
  const _MenuCard({required this.actions, required this.onPick});

  final List<MenuAction> actions;
  final void Function(MenuAction a) onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xF7FFFFFF),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x2A000000), blurRadius: 32, offset: Offset(0, 12))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < actions.length; i++) ...[
          _MenuRow(action: actions[i], onTap: () => onPick(actions[i])),
          if (i < actions.length - 1) const Divider(height: 0.5, thickness: 0.5, color: Color(0xFFE3E3E9)),
        ],
      ]),
    );
  }
}

class _MenuRow extends StatefulWidget {
  const _MenuRow({required this.action, required this.onTap});

  final MenuAction action;
  final VoidCallback onTap;

  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.action.destructive ? const Color(0xFFE5484D) : C.ink;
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
        duration: const Duration(milliseconds: 120),
        color: _down ? const Color(0xFFEDEDF2) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(children: [
          Icon(widget.action.icon, size: 21, color: color),
          const SizedBox(width: 14),
          Expanded(child: Text(widget.action.label, style: TextStyle(fontSize: 16, color: color))),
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
  final route = showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (ctx, a, b) => const SizedBox.shrink(),
    transitionBuilder: (ctx, anim, _, __) {
      final mq = MediaQuery.of(ctx);
      final size = mq.size;
      final safeTop = mq.padding.top + 8;
      final safeBottom = size.height - mq.padding.bottom - 8;
      const gap = 8.0;
      final reactH = reactions != null ? 54.0 : 0.0;
      final menuH = actions.length * 46.5;
      final maxChildH = (safeBottom - safeTop - reactH - menuH - gap * 2).clamp(80.0, 2000.0);
      final childH = origin.height.clamp(0.0, maxChildH);
      final lo = safeTop + reactH + gap;
      final hi = safeBottom - menuH - gap - childH;
      var top = origin.top;
      if (top > hi) top = hi;
      if (top < lo) top = lo;

      final enter = anim.status == AnimationStatus.reverse
          ? Curves.easeInCubic.transform(anim.value)
          : const Cubic(0.2, 1.12, 0.35, 1).transform(anim.value);
      final fade = Curves.easeOut.transform(anim.value);
      final childTop = origin.top + (top - origin.top) * enter;
      final lift = 1 + 0.025 * fade;

      Positioned side({required double y, required Widget w}) => alignRight
          ? Positioned(top: y, right: (size.width - origin.right).clamp(8.0, size.width), child: w)
          : Positioned(top: y, left: origin.left.clamp(8.0, size.width), child: w);

      void close() => Navigator.of(ctx).pop();

      return Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: close,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18 * fade, sigmaY: 18 * fade),
                child: Container(color: Color.fromRGBO(23, 23, 28, 0.22 * fade)),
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
                alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: 0,
                    maxHeight: double.infinity,
                    child: SizedBox(width: origin.width, child: child),
                  ),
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
                  child: Container(
                    height: reactH - 4,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 24, offset: Offset(0, 8))],
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < reactions.length; i++)
                        Builder(builder: (_) {
                          final st = Interval((0.12 + i * 0.07).clamp(0.0, 0.9), 1, curve: Curves.easeOutBack).transform(anim.value);
                          final e = reactions[i];
                          return GestureDetector(
                            onTap: () {
                              pickedEmoji = e;
                              close();
                            },
                            child: Transform.scale(
                              scale: st.clamp(0.0, 1.4),
                              child: Container(
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: e == currentReaction ? C.accentSoft : Colors.transparent, shape: BoxShape.circle),
                                child: Text(e, style: const TextStyle(fontSize: 25)),
                              ),
                            ),
                          );
                        }),
                    ]),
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
    },
  );
  return route.then((_) {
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
  final route = showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'peek',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, a, b) => const SizedBox.shrink(),
    transitionBuilder: (ctx, anim, _, __) {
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
          : const Cubic(0.2, 1.08, 0.35, 1).transform(anim.value);
      final fade = Curves.easeOut.transform(anim.value);
      final r = Rect.lerp(origin, target, t)!;
      void close() => Navigator.of(ctx).pop();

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
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8 + 18 * t.clamp(0.0, 1.0)),
                  boxShadow: [BoxShadow(color: Color.fromRGBO(0, 0, 0, 0.18 * fade), blurRadius: 40, offset: const Offset(0, 16))],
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
                      const Divider(height: 1, color: C.line),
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
    },
  );
  return route.then((_) {
    if (open) onOpen();
    picked?.onTap();
  });
}

// ─────────────────────────── Swipe to reply ───────────────────────────

/// Drag a message to the left to reply, like Telegram.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({super.key, required this.child, required this.onReply});

  final Widget child;
  final VoidCallback onReply;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> with SingleTickerProviderStateMixin {
  static const _trigger = 56.0;
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))
    ..addListener(() => setState(() => _dx = _from * (1 - Curves.easeOut.transform(_back.value))));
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
