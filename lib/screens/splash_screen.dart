import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../app_state.dart';
import 'home_shell.dart';
import 'language_screen.dart';
import 'onboarding_screen.dart';

/// Brand colors of the Inzo logo.
class InzoBrand {
  static const purple = Color(0xFF4F3BD8);
  static const pink = Color(0xFFF28AB2);
  static const green = Color(0xFF5FD08E);
  static const blue = Color(0xFF6FB3F2);
}

/// Animated entry screen: the ring draws itself, three beads fly in,
/// the logo pulses, then the "inzo" wordmark rises. ~2s, then fades to the inbox.
class SplashScreen extends StatefulWidget {
  SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: 2000));

  // Bead landing moments (fraction of the timeline) for haptics.
  static const _landings = [0.55, 0.625, 0.70];
  int _landed = 0;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (_landed < _landings.length && _c.value >= _landings[_landed]) {
        _landed++;
        HapticFeedback.lightImpact();
      }
    });
    _c.forward().whenComplete(() async {
      await Future<void>.delayed(Duration(milliseconds: 350));
      if (!mounted) return;
      final st = AppScope.read(context).settings;
      final Widget next = !st.langChosen ? const LanguageScreen() : (st.onboarded ? HomeShell() : OnboardingScreen());
      Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
        transitionDuration: Duration(milliseconds: 450),
        pageBuilder: (_, __, ___) => next,
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      ));
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _seg(double begin, double end, Curve curve) =>
      curve.transform(((_c.value - begin) / (end - begin)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.bg,
      body: Center(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            const pop = Cubic(0.2, 1.4, 0.4, 1.0);
            final ring = _seg(0.0, 0.375, Cubic(0.65, 0, 0.35, 1));
            final beads = [
              _seg(0.275, 0.55, pop),
              _seg(0.35, 0.625, pop),
              _seg(0.425, 0.70, pop),
            ];
            final pulse = 1 + 0.06 * math.sin(math.pi * _seg(0.70, 0.95, Curves.easeOut));
            final word = _seg(0.75, 1.0, Cubic(0.2, 0.8, 0.2, 1));
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Transform.scale(
                  scale: pulse,
                  child: CustomPaint(
                    size: Size(140, 140),
                    painter: _LogoPainter(ring: ring, beads: beads),
                  ),
                ),
                SizedBox(height: 14),
                Opacity(
                  opacity: word,
                  child: Transform.translate(
                    offset: Offset(0, 8 * (1 - word)),
                    child: Text(
                      'inzo',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontFamily: 'Poppins',
                        fontWeight: FontWeight.w500,
                        fontSize: 34,
                        letterSpacing: -0.5,
                        color: InzoBrand.purple,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter({required this.ring, required this.beads});

  final double ring;
  final List<double> beads;

  // Geometry in a 120x120 design box (same as the logo files).
  static const _cx = 63.0, _cy = 60.0, _r = 28.0, _stroke = 8.0, _bead = 8.5;
  static const _startDeg = 243.2, _sweepDeg = 233.6;
  static const _beadDeg = [140.0, 180.0, 220.0];
  static const _beadColors = [InzoBrand.pink, InzoBrand.green, InzoBrand.blue];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 120, size.height / 120);

    if (ring > 0) {
      final p = Paint()
        ..color = InzoBrand.purple
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(_cx, _cy), radius: _r),
        _startDeg * math.pi / 180,
        _sweepDeg * ring * math.pi / 180,
        false,
        p,
      );
    }

    for (var i = 0; i < 3; i++) {
      final t = beads[i];
      if (t <= 0) continue;
      final a = _beadDeg[i] * math.pi / 180;
      final center = Offset(_cx + _r * math.cos(a) - 34 * (1 - t), _cy + _r * math.sin(a));
      final scale = (0.3 + 0.7 * t).clamp(0.0, 1.2);
      final paint = Paint()..color = _beadColors[i].withAlpha((255 * t.clamp(0.0, 1.0)).round());
      canvas.drawCircle(center, _bead * scale, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.ring != ring || old.beads != beads;
}

/// Static Inzo logo mark (fully drawn), for headers and small placements.
class InzoMark extends StatelessWidget {
  InzoMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(size, size),
        painter: _LogoPainter(ring: 1, beads: [1, 1, 1]),
      );
}
