import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A control the assistant can press: wraps it and gives it a name
/// ('home:chats', 'tab:ig', 'chat:<id>', 'chat:mic', 'card:yes'…), so the
/// pointer knows where it is on screen.
class AsstTarget extends StatefulWidget {
  const AsstTarget({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  static final _live = <String, _AsstTargetState>{};

  /// Where it is on screen now (null: not on screen).
  static Rect? rectOf(String id) {
    final st = _live[id];
    if (st == null || !st.mounted) return null;
    final box = st.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final at = box.localToGlobal(Offset.zero);
    return at & box.size;
  }

  @override
  State<AsstTarget> createState() => _AsstTargetState();
}

class _AsstTargetState extends State<AsstTarget> {
  @override
  void initState() {
    super.initState();
    AsstTarget._live[widget.id] = this;
  }

  @override
  void didUpdateWidget(AsstTarget old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      if (AsstTarget._live[old.id] == this) AsstTarget._live.remove(old.id);
      AsstTarget._live[widget.id] = this;
    }
  }

  @override
  void dispose() {
    if (AsstTarget._live[widget.id] == this) AsstTarget._live.remove(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The assistant's mouse pointer: shows when the assistant is on, glides to
/// the control it's about to use and presses it (a small click + ripple), so
/// you see what it does. It never acts by itself; it only shows the steps of a
/// command you gave.
class AsstPointer extends ChangeNotifier {
  AsstPointer._();
  static final I = AsstPointer._();

  /// Approved motion (12-12): ~560 ms per move, ease-in-out.
  static const move = Duration(milliseconds: 560);
  static const curve = Cubic(.45, .05, .2, 1);

  bool visible = false;
  Offset pos = Offset.zero;
  int clicks = 0;
  bool pressing = false;

  /// Off = the assistant still does everything, just without the pointer moving.
  bool enabled = true;

  void show(Size screen) {
    if (visible) return;
    pos = Offset(screen.width * 0.62, screen.height * 0.72);
    visible = true;
    notifyListeners();
  }

  void hide() {
    if (!visible) return;
    visible = false;
    pressing = false;
    notifyListeners();
  }

  /// Glides to [id] and presses it. Returns at the press (the app reacts then).
  /// Nothing happens when the pointer is hidden or the control isn't on screen.
  Future<void> tap(String id, {Duration? wait}) async {
    if (!visible || !enabled) return;
    final r = AsstTarget.rectOf(id);
    if (r == null) {
      if (wait != null) {
        // it may appear in a moment (a chat that's opening)
        await Future<void>.delayed(wait);
        final r2 = AsstTarget.rectOf(id);
        if (r2 != null) await _to(r2);
      }
      return;
    }
    await _to(r);
  }

  Future<void> _to(Rect r) async {
    final dest = r.center;
    final far = (dest - pos).distance;
    pos = dest;
    notifyListeners();
    if (far > 4) await Future<void>.delayed(move);
    pressing = true;
    clicks++;
    HapticFeedback.selectionClick();
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 160));
    pressing = false;
    notifyListeners();
  }
}

/// Draws the pointer above every screen (put once, over the navigator).
class AsstPointerLayer extends StatelessWidget {
  const AsstPointerLayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AsstPointer.I,
      builder: (context, _) {
        final p = AsstPointer.I;
        return IgnorePointer(
          child: AnimatedOpacity(
            opacity: p.visible && p.enabled ? 1 : 0,
            duration: const Duration(milliseconds: 220),
            child: Stack(children: [
              AnimatedPositioned(
                duration: AsstPointer.move,
                curve: AsstPointer.curve,
                left: p.pos.dx - 40,
                top: p.pos.dy - 40,
                width: 80,
                height: 80,
                child: Stack(clipBehavior: Clip.none, children: [
                  // ripple where it pressed
                  Positioned.fill(child: _Ripple(key: ValueKey(p.clicks), on: p.clicks > 0)),
                  Positioned(
                    left: 40,
                    top: 40,
                    child: AnimatedScale(
                      scale: p.pressing ? 0.84 : 1,
                      duration: const Duration(milliseconds: 120),
                      alignment: Alignment.topLeft,
                      child: const CustomPaint(size: Size(22, 30), painter: _Arrow()),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class _Ripple extends StatelessWidget {
  const _Ripple({super.key, required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    if (!on) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Center(
        child: Opacity(
          opacity: (1 - v).clamp(0.0, 1.0) * 0.55,
          child: Container(
            width: 18 + 50 * v,
            height: 18 + 50 * v,
            decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF6E56F0).withValues(alpha: 0.35), border: Border.all(color: const Color(0xFF6E56F0), width: 2)),
          ),
        ),
      ),
    );
  }
}

/// A classic arrow pointer: white with a dark outline and a soft shadow; its tip is (0,0).
class _Arrow extends CustomPainter {
  const _Arrow();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 30;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(0, 24 * s)
      ..lineTo(6 * s, 18.5 * s)
      ..lineTo(10 * s, 27.5 * s)
      ..lineTo(14 * s, 25.8 * s)
      ..lineTo(10.2 * s, 17 * s)
      ..lineTo(18 * s, 17 * s)
      ..close();
    canvas.drawShadow(path, Colors.black, 3, false);
    canvas.drawPath(path, Paint()..color = Colors.white);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF1B1A22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, 1.6 * s)
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _Arrow old) => false;
}
