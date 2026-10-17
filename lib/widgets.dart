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

/// iOS-style context menu: blurred background, optional preview and reactions.
Future<void> showActionMenu(
  BuildContext context, {
  Widget? preview,
  List<String>? reactions,
  String? currentReaction,
  void Function(String emoji)? onReact,
  required List<MenuAction> actions,
}) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, a, b) => const SizedBox.shrink(),
    transitionBuilder: (ctx, anim, _, __) {
      final t = CurvedAnimation(parent: anim, curve: kEase).value;
      void close() => Navigator.of(ctx).pop();
      return Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: close,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16 * t, sigmaY: 16 * t),
                child: Container(color: Color.fromRGBO(23, 23, 28, 0.16 * t)),
              ),
            ),
          ),
          Center(
            child: Opacity(
              opacity: t.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.92 + 0.08 * t,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (reactions != null && onReact != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(30),
                          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 24, offset: Offset(0, 8))],
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          for (final e in reactions)
                            Tap(
                              onTap: () {
                                close();
                                onReact(e);
                              },
                              child: Container(
                                width: 42,
                                height: 42,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: e == currentReaction ? C.accentSoft : Colors.transparent,
                                  shape: BoxShape.circle,
                                ),
                                child: Text(e, style: const TextStyle(fontSize: 24)),
                              ),
                            ),
                        ]),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (preview != null) ...[
                      ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: IgnorePointer(child: preview)),
                      const SizedBox(height: 10),
                    ],
                    Container(
                      width: 250,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 30, offset: Offset(0, 10))],
                      ),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          Tap(
                            scale: 0.98,
                            onTap: () {
                              close();
                              actions[i].onTap();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                              child: Row(children: [
                                Expanded(
                                  child: Text(actions[i].label,
                                      style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w500,
                                          color: actions[i].destructive ? const Color(0xFFD93A3A) : C.ink)),
                                ),
                                Icon(actions[i].icon, size: 20, color: actions[i].destructive ? const Color(0xFFD93A3A) : C.ink),
                              ]),
                            ),
                          ),
                          if (i < actions.length - 1) const Divider(height: 1, thickness: 0.5, color: Color(0xFFE6E6EC)),
                        ],
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      );
    },
  );
}

// ─────────────────────────── Swipe to reply ───────────────────────────

/// Drag a message sideways (towards the start edge) to reply, like Telegram.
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
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final p = (_dx / _trigger).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _back.stop(),
      onHorizontalDragUpdate: (d) {
        final delta = rtl ? d.delta.dx : -d.delta.dx; // towards start edge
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
        PositionedDirectional(
          end: 4,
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
        Transform.translate(offset: Offset(rtl ? _dx : -_dx, 0), child: widget.child),
      ]),
    );
  }
}
