import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets.dart';

// Pieces of the voice-recording bar in the chat composer (Telegram-style, with
// more life): breathing dot, flowing wave, shimmering "slide to cancel", the
// lock that opens as you slide up, the blob under your finger and the bin.

/// Red dot that softly breathes instead of blinking on/off.
class RecDot extends StatefulWidget {
  const RecDot({super.key, this.size = 10});

  final double size;

  @override
  State<RecDot> createState() => _RecDotState();
}

class _RecDotState extends State<RecDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = Curves.easeInOut.transform(_c.value);
        return SizedBox(
          width: widget.size * 2,
          height: widget.size * 2,
          child: Stack(alignment: Alignment.center, children: [
            Container(
              width: widget.size * (1.2 + 0.8 * t),
              height: widget.size * (1.2 + 0.8 * t),
              decoration: BoxDecoration(shape: BoxShape.circle, color: C.red.withAlpha((70 * (1 - t)).round())),
            ),
            Opacity(
              opacity: 0.55 + 0.45 * (1 - t),
              child: Container(width: widget.size, height: widget.size, decoration: BoxDecoration(color: C.red, shape: BoxShape.circle)),
            ),
          ]),
        );
      },
    );
  }
}

/// Wave that flows while recording: new bars come in from the right and drift left.
/// (The recorder doesn't report the live mic level, so this moves on its own;
/// the real waveform of what you said shows in the preview and the sent message.)
class RecWave extends StatefulWidget {
  const RecWave({super.key, required this.color, this.paused = false});

  final Color color;
  final bool paused;

  @override
  State<RecWave> createState() => _RecWaveState();
}

class _RecWaveState extends State<RecWave> with SingleTickerProviderStateMixin {
  final _rnd = math.Random();
  final _bars = <double>[];
  double _shift = 0;
  double _level = 0.5;
  late final _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (widget.paused || dt <= 0 || dt > 0.2) return;
    _shift += dt * 34; // px per second
    while (_shift >= 5) {
      _shift -= 5;
      // a voice-like envelope: drifts, with syllable bumps and short pauses
      _level += (_rnd.nextDouble() - 0.5) * 0.5;
      _level = _level.clamp(0.12, 1.0);
      final pause = _rnd.nextDouble() < 0.08;
      _bars.add(pause ? 0.08 : (_level * (0.55 + 0.45 * _rnd.nextDouble())).clamp(0.08, 1.0));
      if (_bars.length > 120) _bars.removeAt(0);
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _FlowPainter(_bars, _shift, widget.color), size: Size.infinite);
}

class _FlowPainter extends CustomPainter {
  _FlowPainter(this.bars, this.shift, this.color);

  final List<double> bars;
  final double shift;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 5.0, w = 2.6;
    final n = (size.width / step).ceil() + 1;
    final p = Paint();
    for (var i = 0; i < n && i < bars.length; i++) {
      final v = bars[bars.length - 1 - i];
      final x = size.width - i * step - shift - w;
      if (x < -w) break;
      // fade in at the left edge
      final edge = (x / 28).clamp(0.0, 1.0);
      p.color = color.withAlpha((255 * edge * (i == 0 ? 0.7 : 1)).round());
      final h = 3 + (size.height - 4) * v;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, (size.height - h) / 2, w, h), const Radius.circular(2)), p);
    }
  }

  @override
  bool shouldRepaint(_FlowPainter o) => true;
}

/// "‹ Slide to cancel" with a light sweeping across it; follows the finger and
/// turns red when letting go would cancel.
class SlideToCancel extends StatefulWidget {
  const SlideToCancel({super.key, required this.text, required this.pull});

  final String text;

  /// 0 = finger at rest, 1 = at the cancel point.
  final double pull;

  @override
  State<SlideToCancel> createState() => _SlideToCancelState();
}

class _SlideToCancelState extends State<SlideToCancel> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final near = widget.pull > 0.6;
    final base = Color.lerp(C.sub, C.red, ((widget.pull - 0.5) * 2).clamp(0.0, 1.0))!;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = _c.value;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => LinearGradient(
            colors: [base, near ? base : C.ink, base],
            stops: const [0.0, 0.5, 1.0],
            begin: Alignment(-2.2 + 4.4 * (1 - t), 0),
            end: Alignment(-1.2 + 4.4 * (1 - t), 0),
          ).createShader(r),
          child: child,
        );
      },
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.chevron_left_rounded, size: 21, color: C.ink),
        AutoText(widget.text, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: C.ink)),
      ]),
    );
  }
}

/// Lock above the mic: the shackle opens as you slide up, closes when it locks.
class LockPill extends StatefulWidget {
  const LockPill({super.key, required this.progress});

  /// 0 → 1 while sliding up.
  final double progress;

  @override
  State<LockPill> createState() => _LockPillState();
}

class _LockPillState extends State<LockPill> with SingleTickerProviderStateMixin {
  late final _bob = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _bob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.progress.clamp(0.0, 1.0);
    return AnimatedBuilder(
      animation: _bob,
      builder: (_, __) {
        final bob = Curves.easeInOut.transform(_bob.value) * 4 * (1 - p);
        return Container(
          width: 38,
          height: 84 - 30 * p,
          decoration: BoxDecoration(
            color: C.card,
            borderRadius: BorderRadius.circular(19),
            boxShadow: [BoxShadow(color: const Color(0x26000000), blurRadius: 12, offset: const Offset(0, 3))],
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            CustomPaint(size: const Size(18, 22), painter: _LockPainter(open: 1 - p, color: Color.lerp(C.sub, C.accent, p)!)),
            if (p < 0.85)
              Opacity(
                opacity: 1 - p / 0.85,
                child: Transform.translate(
                  offset: Offset(0, -bob),
                  child: Icon(Icons.keyboard_arrow_up_rounded, size: 20, color: C.sub),
                ),
              ),
          ]),
        );
      },
    );
  }
}

class _LockPainter extends CustomPainter {
  _LockPainter({required this.open, required this.color});

  /// 1 = shackle up and open, 0 = closed.
  final double open;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final body = Paint()..color = color;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    final bodyRect = RRect.fromRectAndRadius(Rect.fromLTWH(1, s.height * 0.45, s.width - 2, s.height * 0.55), const Radius.circular(3.5));
    canvas.drawRRect(bodyRect, body);
    final lift = 4 * open;
    final r = s.width * 0.3;
    final cx = s.width / 2;
    final top = s.height * 0.45 - lift;
    final path = Path()
      ..moveTo(cx - r, top)
      ..lineTo(cx - r, top - r * 0.6)
      ..arcToPoint(Offset(cx + r, top - r * 0.6), radius: Radius.circular(r))
      ..lineTo(cx + r, top + (open > 0.3 ? -lift : 0));
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_LockPainter o) => o.open != open || o.color != color;
}

/// The big circle under your finger: an organic blob that keeps moving,
/// shrinks as you slide toward cancel and shows a lock when you're about to lock.
class RecBlob extends StatefulWidget {
  const RecBlob({super.key, required this.cancelPull, required this.locking});

  final double cancelPull;
  final bool locking;

  @override
  State<RecBlob> createState() => _RecBlobState();
}

class _RecBlobState extends State<RecBlob> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shrink = 1 - 0.28 * widget.cancelPull.clamp(0.0, 1.0);
    final color = Color.lerp(C.accent, C.red, (widget.cancelPull * 1.2 - 0.2).clamp(0.0, 1.0))!;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.3, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutBack,
      builder: (_, grow, __) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = _c.value * 2 * math.pi;
          return SizedBox(
            width: 120,
            height: 120,
            child: Stack(alignment: Alignment.center, children: [
              CustomPaint(size: const Size(120, 120), painter: _BlobPainter(t, color.withAlpha(40), 1.0 * grow * shrink, 5)),
              CustomPaint(size: const Size(120, 120), painter: _BlobPainter(-t * 1.3 + 1, color.withAlpha(70), 0.86 * grow * shrink, 4)),
              Transform.scale(
                scale: grow * shrink,
                child: Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: color, boxShadow: [BoxShadow(color: color.withAlpha(100), blurRadius: 20)]),
                  child: AnimatedSwitcher(
                    duration: Motion.d(180),
                    transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                    child: Icon(
                      widget.locking ? Icons.lock_rounded : (widget.cancelPull > 0.85 ? Icons.delete_outline_rounded : Icons.mic_rounded),
                      key: ValueKey('${widget.locking}${widget.cancelPull > 0.85}'),
                      color: Colors.white,
                      size: 34,
                    ),
                  ),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

class _BlobPainter extends CustomPainter {
  _BlobPainter(this.t, this.color, this.scale, this.lobes);

  final double t;
  final Color color;
  final double scale;
  final int lobes;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final base = size.width * 0.46 * scale;
    final path = Path();
    const steps = 64;
    for (var i = 0; i <= steps; i++) {
      final a = i / steps * 2 * math.pi;
      final r = base * (1 + 0.06 * math.sin(a * lobes + t) + 0.04 * math.sin(a * (lobes - 2) - t * 1.7));
      final p = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BlobPainter o) => o.t != t || o.scale != scale || o.color != color;
}

/// The cancelled recording drops into a bin: the mic jumps up, the lid opens,
/// the mic falls in, the lid shuts and the bin slips away.
class BinDrop extends StatelessWidget {
  const BinDrop({super.key});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1100),
      builder: (_, v, __) {
        // mic: up (0–0.3), fall into the bin (0.3–0.55)
        final micUp = Curves.easeOut.transform((v / 0.3).clamp(0.0, 1.0));
        final micFall = Curves.easeIn.transform(((v - 0.3) / 0.25).clamp(0.0, 1.0));
        final micY = -26 * micUp + 40 * micFall;
        final micOpacity = v < 0.52 ? 1.0 : 0.0;
        // bin: rises (0.15–0.35), lid open (0.2–0.55), shut (0.55–0.65), shake, slip away (0.8–1)
        final binIn = Curves.easeOutBack.transform(((v - 0.12) / 0.22).clamp(0.0, 1.0));
        final lidOpen = v < 0.55 ? Curves.easeOut.transform(((v - 0.2) / 0.2).clamp(0.0, 1.0)) : 1 - Curves.easeIn.transform(((v - 0.55) / 0.1).clamp(0.0, 1.0));
        final shake = v > 0.65 && v < 0.8 ? math.sin((v - 0.65) * 60) * 3 : 0.0;
        final away = Curves.easeIn.transform(((v - 0.8) / 0.2).clamp(0.0, 1.0));
        return SizedBox(
          width: 40,
          height: 44,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            Transform.translate(
              offset: Offset(shake, 30 * (1 - binIn) + 26 * away),
              child: Opacity(
                opacity: (binIn * (1 - away)).clamp(0.0, 1.0),
                child: CustomPaint(size: const Size(20, 24), painter: _BinPainter(lidOpen, C.red)),
              ),
            ),
            Transform.translate(
              offset: Offset(0, micY),
              child: Transform.rotate(
                angle: micFall * 0.8,
                child: Opacity(opacity: micOpacity, child: Icon(Icons.mic_rounded, size: 19, color: C.red)),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _BinPainter extends CustomPainter {
  _BinPainter(this.lid, this.color);

  final double lid;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // can
    final can = Path()
      ..moveTo(s.width * 0.16, s.height * 0.32)
      ..lineTo(s.width * 0.24, s.height * 0.96)
      ..lineTo(s.width * 0.76, s.height * 0.96)
      ..lineTo(s.width * 0.84, s.height * 0.32);
    canvas.drawPath(can, p);
    canvas.drawLine(Offset(s.width * 0.42, s.height * 0.45), Offset(s.width * 0.44, s.height * 0.84), p);
    canvas.drawLine(Offset(s.width * 0.58, s.height * 0.45), Offset(s.width * 0.56, s.height * 0.84), p);
    // lid, hinged on the left
    canvas.save();
    canvas.translate(s.width * 0.06, s.height * 0.24);
    canvas.rotate(-lid * 1.1);
    canvas.drawLine(Offset.zero, Offset(s.width * 0.88, 0), p);
    canvas.drawLine(Offset(s.width * 0.34, 0), Offset(s.width * 0.38, -s.height * 0.1), p);
    canvas.drawLine(Offset(s.width * 0.38, -s.height * 0.1), Offset(s.width * 0.52, -s.height * 0.1), p);
    canvas.drawLine(Offset(s.width * 0.52, -s.height * 0.1), Offset(s.width * 0.56, 0), p);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BinPainter o) => o.lid != lid || o.color != color;
}

/// Waveform of the finished recording with play progress (preview before sending).
class PreviewWave extends StatelessWidget {
  const PreviewWave({super.key, required this.bars, required this.progress, required this.on, required this.off});

  final List<double> bars;
  final double progress;
  final Color on;
  final Color off;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _PreviewPainter(bars, progress, on, off), size: Size.infinite);
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.bars, this.progress, this.on, this.off);

  final List<double> bars;
  final double progress;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final n = bars.length;
    final slot = size.width / n;
    final w = math.min(2.8, slot * 0.62);
    final pOn = Paint()..color = on;
    final pOff = Paint()..color = off;
    for (var i = 0; i < n; i++) {
      final h = 3 + (size.height - 5) * bars[i];
      final x = slot * i + (slot - w) / 2;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, (size.height - h) / 2, w, h), Radius.circular(w)), (i + 0.5) / n <= progress ? pOn : pOff);
    }
  }

  @override
  bool shouldRepaint(_PreviewPainter o) => o.progress != progress || o.bars != bars || o.on != on;
}
