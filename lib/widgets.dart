import 'dart:async';
import 'dart:math' as math;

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

/// Round avatar with initial + small channel badge.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.chat, this.size = 50});

  final Chat chat;
  final double size;

  @override
  Widget build(BuildContext context) {
    final name = context.isFa ? chat.nameFa : chat.nameEn;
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
            decoration: BoxDecoration(color: chat.tint, shape: BoxShape.circle),
            child: Text(
              name.substring(0, 1),
              style: TextStyle(color: chat.ink, fontWeight: FontWeight.w800, fontSize: size * 0.38, height: 1.1),
            ),
          ),
          PositionedDirectional(
            bottom: -2,
            end: -4,
            child: Container(
              height: 19,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: chat.channel.color,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Text(
                chat.channel.letter,
                style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800, height: 1),
              ),
            ),
          ),
        ],
      ),
    );
  }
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
