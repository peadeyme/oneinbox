import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import '../widgets.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../app_state.dart';
import 'home_shell.dart';
import 'language_screen.dart';
import 'onboarding_screen.dart';

/// Brand colors of the Inzo logo (A+).
class InzoBrand {
  static const purple = Color(0xFF4F3BD8);
  static const violet = Color(0xFF7C69F0);
  static const lilac = Color(0xFFB3A8FF);
  static const coral = Color(0xFFFF7A59);
  // kept for older screens
  static const pink = coral;
  static const green = violet;
  static const blue = lilac;
}

/// Entry animation (≈2.6 s): the ring swings in and draws itself, three beads fly
/// in from three directions with a springy landing, the coral bead sends out a
/// ripple, the mark breathes, the letters rise one by one, then the tagline.
class SplashScreen extends StatefulWidget {
  SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Duration(milliseconds: 2600));

  // Bead landing moments (fraction of the timeline) for haptics.
  static const _landings = [0.30, 0.36, 0.42];
  int _landed = 0;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (_landed < _landings.length && _c.value >= _landings[_landed]) {
        _landed == 2 ? HapticFeedback.mediumImpact() : HapticFeedback.lightImpact();
        _landed++;
      }
    });
    if (Motion.reduced || MediaQueryData.fromView(WidgetsBinding.instance.platformDispatcher.views.first).disableAnimations) {
      _c.value = 1;
      Future<void>.delayed(Duration(milliseconds: 500), _go);
    } else {
      _c.forward().whenComplete(() => Future<void>.delayed(Duration(milliseconds: 150), _go));
    }
  }

  void _go() {
    if (!mounted) return;
    final st = AppScope.read(context).settings;
    final Widget next = !st.langChosen ? const LanguageScreen() : (st.onboarded ? HomeShell() : OnboardingScreen());
    Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: Duration(milliseconds: 380),
      pageBuilder: (_, __, ___) => next,
      transitionsBuilder: (_, a, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
      ),
    ));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _seg(double begin, double end, Curve curve) => curve.transform(((_c.value - begin) / (end - begin)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    // The launch screen (shown by the phone before Inzo starts) is the ring alone,
    // at this exact size and position — so the animation continues it seamlessly.
    const mark = 102.0;
    return Scaffold(
      backgroundColor: C.bg,
      body: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          const spring = Cubic(0.3, 1.45, 0.5, 1.0);
          final beads = [_seg(0.10, 0.30, spring), _seg(0.16, 0.36, spring), _seg(0.22, 0.42, spring)];
          final ripple = _seg(0.42, 0.70, Curves.easeOut);
          final breath = 1 + 0.07 * math.sin(math.pi * _seg(0.44, 0.60, Curves.easeInOut));
          final turn = 0.06 * math.sin(math.pi * _seg(0.0, 0.40, Curves.easeInOut)); // a small swing as the beads arrive
          final leave = _seg(0.90, 1.0, Curves.easeIn);
          final size = MediaQuery.sizeOf(context);
          final cy = size.height / 2;
          return Stack(children: [
            Positioned(
              left: 0,
              right: 0,
              top: cy - mark / 2 - 24 * leave,
              child: Center(
                child: Opacity(
                  opacity: 1 - leave, // gone before the app fades in (no ghost behind the chats)
                  child: Transform.rotate(
                    angle: turn,
                    child: Transform.scale(
                      scale: breath,
                      child: CustomPaint(size: Size(mark, mark), painter: InzoLogoPainter(ring: 1, beads: beads, ripple: ripple, dark: C.dark)),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: cy + mark / 2 + 14 - 24 * leave,
              child: Opacity(
                opacity: 1 - leave, // gone before the app fades in (no ghost behind the chats)
                child: Column(children: [
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < 4; i++)
                        Builder(builder: (context) {
                          final t = _seg(0.46 + i * 0.035, 0.62 + i * 0.035, Cubic(0.2, 0.8, 0.2, 1));
                          return Opacity(
                            opacity: t,
                            child: Transform.translate(
                              offset: Offset(0, 18 * (1 - t)),
                              child: ImageFiltered(
                                imageFilter: ImageFilter.blur(sigmaX: 6 * (1 - t), sigmaY: 6 * (1 - t)),
                                child: Text('inzo'[i], style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w600, fontSize: 34, letterSpacing: -1, height: 1.1, color: C.ink)),
                              ),
                            ),
                          );
                        }),
                    ]),
                  ),
                  SizedBox(height: 6),
                  Opacity(
                    opacity: _seg(0.66, 0.80, Curves.easeOut),
                    child: Text('All your conversations. One zone.',
                        textDirection: TextDirection.ltr, style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w500, fontSize: 13, color: C.sub)),
                  ),
                ]),
              ),
            ),
            // "from PEDICODE" — the same picture the launch screen shows, in the same place
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.paddingOf(context).bottom,
              child: Opacity(opacity: 1 - leave, child: Center(child: Image.asset(C.dark ? 'assets/icon/branding-dark.png' : 'assets/icon/branding.png', width: 200, height: 50))),
            ),
          ]);
        },
      ),
    );
  }
}

/// The Inzo mark (A+): a ring open at the top-left, three beads entering it
/// (lilac → violet → coral). Below ~28 px it switches to the simple version:
/// ring + the coral bead only.
class InzoLogoPainter extends CustomPainter {
  InzoLogoPainter({this.ring = 1, this.beads = const [1, 1, 1], this.ripple = 0, this.dark = false, this.mono, this.fill = 0});

  final double ring;
  final List<double> beads;
  final double ripple;
  final bool dark;
  final Color? mono;

  /// 0..1: the open part of the ring closes (holding the logo for the assistant).
  final double fill;

  // geometry in a 200×200 box
  static const _r = 66.0;
  static const _beadDeg = [201.0, 219.8, 243.8];
  static const _beadR = [7.5, 10.5, 13.5];
  static const _from = [Offset(-90, 70), Offset(-110, -30), Offset(-40, -110)];

  @override
  void paint(Canvas canvas, Size size) {
    final small = size.width < 28;
    canvas.save();
    canvas.scale(size.width / 200, size.height / 200);
    const center = Offset(100, 100);
    final ringColor = mono ?? (dark ? InzoBrand.violet : InzoBrand.purple);
    final beadColors = mono != null
        ? [mono!, mono!, mono!]
        : (dark ? [Color(0xFFC9C0FF), Color(0xFFA99BFF), InzoBrand.coral] : [InzoBrand.lilac, InzoBrand.violet, InzoBrand.coral]);
    if (ring > 0) {
      final p = Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = small ? 28 : 26
        ..strokeCap = StrokeCap.round;
      // from the top (270°) clockwise for 270°, leaving the top-left open
      canvas.drawArc(Rect.fromCircle(center: center, radius: _r), 270 * math.pi / 180, 270 * ring * math.pi / 180, false, p);
      if (fill > 0) {
        canvas.drawArc(Rect.fromCircle(center: center, radius: _r), math.pi, math.pi / 2 * fill.clamp(0.0, 1.0), false, p..color = mono ?? InzoBrand.violet);
      }
    }
    if (small) {
      final a = 225 * math.pi / 180;
      canvas.drawCircle(center + Offset(_r * math.cos(a), _r * math.sin(a)), 15 * beads.last.clamp(0.0, 1.2) * (1 - fill), Paint()..color = beadColors[2]);
      canvas.restore();
      return;
    }
    if (ripple > 0 && ripple < 1 && mono == null) {
      final a = _beadDeg[2] * math.pi / 180;
      canvas.drawCircle(
        center + Offset(_r * math.cos(a), _r * math.sin(a)),
        _beadR[2] * (1 + 2.2 * ripple),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = InzoBrand.coral.withAlpha((230 * (1 - ripple)).round()),
      );
    }
    for (var i = 0; i < 3; i++) {
      final t = beads[i];
      final fade = 1 - 0.85 * fill.clamp(0.0, 1.0); // the beads melt into the closing ring
      if (t <= 0) continue;
      final a = _beadDeg[i] * math.pi / 180;
      final land = center + Offset(_r * math.cos(a), _r * math.sin(a));
      final travel = (1 - t.clamp(0.0, 1.0));
      final pos = land + _from[i] * travel;
      final paint = Paint()..color = beadColors[i].withAlpha((255 * t.clamp(0.0, 1.0) * fade).round());
      canvas.drawCircle(pos, _beadR[i] * (0.2 + 0.8 * t), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(InzoLogoPainter old) => old.fill != fill ||
      old.ring != ring || old.beads != beads || old.ripple != ripple || old.dark != dark || old.mono != mono;
}

/// Static Inzo mark for headers, onboarding and so on.
class InzoMark extends StatelessWidget {
  InzoMark({super.key, this.size = 32, this.mono});

  final double size;
  final Color? mono;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size, size), painter: InzoLogoPainter(dark: C.dark, mono: mono));
}
