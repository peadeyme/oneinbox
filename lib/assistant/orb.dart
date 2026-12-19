import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../screens/splash_screen.dart' show InzoLogoPainter;
import '../theme.dart';
import 'companion.dart';
import 'pointer.dart';

/// C17/C18 (19-12): the raised round assistant button in the middle of the bottom bar.
///  • off: a clear glass circle with the Inzo ring;
///  • listening: the purple core with five little wave bars, and two soft glass halos around it
///    that grow with your voice and keep changing shape (the same look as the voice recorder);
///  • thinking: a turning ring.
/// Tap: on / off. Hold: turns on (or, in hold-to-talk mode, listens while held).
/// The pointer lives in it: it comes out to work and goes back in when done.
class AssistantOrb extends StatefulWidget {
  const AssistantOrb({super.key});

  static const double size = 64;

  @override
  State<AssistantOrb> createState() => _AssistantOrbState();
}

class _AssistantOrbState extends State<AssistantOrb> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  double _smooth = 0;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  void _tap() {
    final c = Companion.I;
    HapticFeedback.mediumImpact();
    if (c.on) {
      c.stop();
    } else {
      final box = context.findRenderObject() as RenderBox?;
      final at = box == null ? null : box.localToGlobal(box.size.center(Offset.zero));
      c.start(context, from: at);
    }
  }

  void _holdStart() {
    final c = Companion.I;
    if (!c.on) {
      _tap();
    } else {
      c.pttDown();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    final fa = Localizations.localeOf(context).languageCode == 'fa';
    return AnimatedBuilder(
      animation: Listenable.merge([Companion.I, _t]),
      builder: (context, _) {
        final c = Companion.I;
        final on = c.on;
        final listening = on && (c.phase == CompanionPhase.listening || c.phase == CompanionPhase.hearing);
        final thinking = on && c.phase == CompanionPhase.thinking;
        _smooth = _smooth * 0.8 + (listening ? c.level.clamp(0.0, 1.0) : (on ? 0.12 : 0)) * 0.2;
        final time = (_t.lastElapsedDuration?.inMilliseconds ?? 0) / 1000.0;
        return Semantics(
          button: true,
          label: on ? (fa ? 'دستیار روشنه؛ بزن تا خاموش بشه' : 'Assistant on — tap to turn off') : (fa ? 'دستیار؛ بزن تا روشن بشه' : 'Assistant — tap to turn on'),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _tap,
            onLongPressStart: (_) => _holdStart(),
            onLongPressEnd: (_) => Companion.I.pttUp(),
            child: AsstTarget(
              id: 'home:orb',
              child: SizedBox(
                width: AssistantOrb.size,
                height: AssistantOrb.size,
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                  // two soft living glass halos while it's on
                  for (final i in const [1, 0])
                    IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: on ? (i == 0 ? 0.95 : 0.6) : 0,
                        duration: const Duration(milliseconds: 260),
                        child: CustomPaint(
                          size: const Size(AssistantOrb.size, AssistantOrb.size),
                          painter: _BlobPainter(
                            grow: on ? (i == 0 ? 22 : 50) + (i == 0 ? 26 : 44) * _smooth : 0,
                            phase: reduce ? 0 : time * (i == 0 ? 1.7 : -1.3) + i * 2.1,
                            wobble: reduce ? 0 : 0.4 + _smooth,
                            fill: i == 0 ? 0.10 : 0.06,
                          ),
                        ),
                      ),
                    ),
                  // the button itself: clear glass when off, the purple core when on
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    width: AssistantOrb.size,
                    height: AssistantOrb.size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: const Alignment(0, -0.4),
                        colors: on
                            ? const [Color(0xFF8C7AFF), Color(0xFF5A4BDB), Color(0xFF4A3CC4)]
                            : [C.card, C.dark ? const Color(0xFF2A2740) : const Color(0xFFEEEAFE), C.dark ? const Color(0xFF34305A) : const Color(0xFFD6CEFC)],
                        stops: const [0, 0.62, 1],
                      ),
                      border: Border.all(color: Colors.white.withValues(alpha: C.dark ? 0.18 : 0.75), width: 1),
                      boxShadow: [BoxShadow(color: const Color(0xFF5A4BDB).withValues(alpha: on ? 0.38 : 0.22), blurRadius: 22, offset: const Offset(0, 8))],
                    ),
                    child: Center(
                      child: thinking
                          ? SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white, backgroundColor: Colors.white.withValues(alpha: 0.3)))
                          : on
                              ? Row(mainAxisSize: MainAxisSize.min, children: [
                                  for (var i = 0; i < 5; i++) ...[
                                    if (i > 0) const SizedBox(width: 4),
                                    Container(
                                      width: 4,
                                      height: 6 + 20 * const [0.55, 0.85, 1.0, 0.85, 0.55][i] * math.max(0.15, _smooth * (0.7 + 0.3 * math.sin(time * 9 + i))),
                                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2)),
                                    ),
                                  ],
                                ])
                              : CustomPaint(size: const Size(28, 28), painter: InzoLogoPainter(dark: C.dark)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A soft glass blob around the button: not a perfect circle, it keeps changing shape.
class _BlobPainter extends CustomPainter {
  _BlobPainter({required this.grow, required this.phase, required this.wobble, required this.fill});

  final double grow;
  final double phase;
  final double wobble;
  final double fill;

  @override
  void paint(Canvas canvas, Size size) {
    if (grow <= 0) return;
    final c = size.center(Offset.zero);
    final r = size.width / 2 + grow / 2;
    final path = Path();
    const n = 48;
    for (var i = 0; i <= n; i++) {
      final a = i / n * math.pi * 2;
      final k = 1 + 0.06 * wobble * (math.sin(a * 2 + phase) + 0.6 * math.sin(a * 3 - phase * 1.3));
      final p = c + Offset(math.cos(a), math.sin(a)) * r * k;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = const Color(0xFF9682FF).withValues(alpha: fill));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.85)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 0.6),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF281878).withValues(alpha: 0.10)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 10),
    );
  }

  @override
  bool shouldRepaint(_BlobPainter old) => old.grow != grow || old.phase != phase || old.wobble != wobble;
}
