import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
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
        AutoText(widget.text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: C.ink)),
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
          decoration: squircle(color: C.card, radius: 19, shadows: [BoxShadow(color: const Color(0x26000000), blurRadius: 12, offset: const Offset(0, 3))]),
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

/// The big button under your finger while you hold the mic: a smaller solid circle
/// and four clear glass rings around it, small to big. The rings open one after the
/// other and breathe with your voice ([level], 0–1; a gentle breath when there's none).
/// Sliding toward cancel turns it red and shrinks it; near the lock it shows a lock.
class RecBlob extends StatefulWidget {
  const RecBlob({super.key, required this.cancelPull, required this.locking, this.level, this.core = true, this.locked = false});

  final double cancelPull;
  final bool locking;
  final ValueListenable<double>? level;

  /// Draw the round button in the middle too (held); locked: only the rings (behind the ➤).
  final bool core;

  /// Locked: the same big button, with ➤ (tap = send).
  final bool locked;

  /// The widget's square size; its centre is the button's centre.
  static const box = 200.0;

  @override
  State<RecBlob> createState() => _RecBlobState();
}

/// 13-12 (Pedram): two rings, not four — soft, living blobs (never a perfect circle) of
/// real glass that bend what's under them strongly, much livelier with your voice, and
/// they stay the same when you slide up and lock.
class _RecBlobState extends State<RecBlob> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  final _born = DateTime.now();
  double _smooth = 0;

  static const _gap = [26.0, 60.0];
  static const _breath = [22.0, 38.0];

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
        final age = DateTime.now().difference(_born).inMilliseconds / 1000;
        // your voice: quick to follow (lively), a breath when there's no level
        final raw = widget.level?.value ?? (0.3 + 0.25 * math.sin(age * 3.1));
        _smooth += (raw.clamp(0.0, 1.0) - _smooth) * 0.38;
        final pull = widget.cancelPull.clamp(0.0, 1.0);
        final shrink = 1 - 0.25 * pull;
        final color = Color.lerp(C.accent, C.red, (pull * 1.2 - 0.2).clamp(0.0, 1.0))!;
        double grow(double delay) => Curves.easeOutBack.transform(((age - delay) / 0.36).clamp(0.0, 1.0));
        // 1.6× the 44 mic (13-12), the same held and locked
        const core = 70.0;
        final rings = <Widget>[];
        for (var i = 1; i >= 0; i--) {
          final o = grow(0.06 + i * 0.07);
          if (o <= 0) continue;
          final d = (core + (_gap[i] + _breath[i] * _smooth) * o) * shrink;
          final clip = _SoftBlob(t: age, seed: i + 1.0, level: _smooth);
          rings.add(Center(
            child: SizedBox.square(
              dimension: d,
              child: Opacity(
                opacity: o.clamp(0.0, 1.0) >= 0.999 ? 1 : o.clamp(0.0, 1.0),
                // 13-12 (P2): a soft blurred glow like Telegram's — no hard rim, no lens (it bent the words)
                child: CustomPaint(painter: _GlowPainter(clip, color, i == 0 ? 0.42 : 0.26)),
              ),
            ),
          ));
        }
        return SizedBox.square(
          dimension: RecBlob.box,
          child: Stack(children: [
            ...rings,
            if (widget.core)
              Center(
                child: Transform.scale(
                  scale: widget.locked ? shrink : (0.6 + 0.4 * grow(0)) * shrink,
                  child: Container(
                    width: core,
                    height: core,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        center: const Alignment(0, -0.45),
                        radius: 0.9,
                        colors: [Color.lerp(color, Colors.white, 0.22)!, color, Color.lerp(color, Colors.black, 0.12)!],
                        stops: const [0, 0.62, 1],
                      ),
                      boxShadow: [BoxShadow(color: color.withAlpha(95), blurRadius: 16, offset: const Offset(0, 5))],
                    ),
                    foregroundDecoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withAlpha(60), width: 1)),
                    child: AnimatedSwitcher(
                      duration: Motion.d(160),
                      transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                      child: Icon(
                        widget.locked ? Icons.send_rounded : (widget.locking ? Icons.lock_rounded : (pull > 0.85 ? Icons.delete_outline_rounded : Icons.mic_rounded)),
                        key: ValueKey('${widget.locked}${widget.locking}${pull > 0.85}'),
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }
}

/// A soft, living blob that fills its box: a circle whose edge waves a little,
/// more when you're loud.
class _SoftBlob extends CustomClipper<Path> {
  _SoftBlob({required this.t, required this.seed, required this.level});

  final double t, seed, level;

  Path pathFor(Size size) {
    final c = size.center(Offset.zero);
    final base = size.shortestSide / 2;
    final amp = 0.035 + 0.06 * level;
    final p = Path();
    const steps = 72;
    for (var k = 0; k <= steps; k++) {
      final a = k / steps * 2 * math.pi;
      final r = base * (1 - amp + amp * (0.55 * math.sin(a * 3 + t * 2.3 + seed * 1.7) + 0.45 * math.sin(a * 2 - t * 1.6 + seed * 2.9)));
      final q = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
      k == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
    }
    return p..close();
  }

  @override
  Path getClip(Size size) => pathFor(size);

  @override
  bool shouldReclip(_SoftBlob o) => o.t != t || o.level != level || o.seed != seed;
}

/// A soft glow filling a living blob: brighter inside, fading out at the edge, blurred.
class _GlowPainter extends CustomPainter {
  _GlowPainter(this.blob, this.tint, this.a);

  final _SoftBlob blob;
  final Color tint;
  final double a;

  @override
  void paint(Canvas canvas, Size size) {
    final path = blob.pathFor(size);
    final r = Offset.zero & size;
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(colors: [
          tint.withValues(alpha: a),
          tint.withValues(alpha: a * 0.7),
          tint.withValues(alpha: 0),
        ], stops: const [0, 0.62, 1]).createShader(r)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter o) => true;
}

/// The light on the blob's edge: a bright rim, a highlight on the upper-left, a faint tint lower-right.
class _SoftRimPainter extends CustomPainter {
  _SoftRimPainter(this.blob, this.tint, this.a);

  final _SoftBlob blob;
  final Color tint;
  final double a;

  @override
  void paint(Canvas canvas, Size size) {
    final path = blob.pathFor(size);
    final rect = Offset.zero & size;
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withValues(alpha: 0.9 * a));
    canvas.save();
    canvas.clipPath(path);
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white.withValues(alpha: 0.75 * a), Colors.white.withValues(alpha: 0), tint.withValues(alpha: 0.22 * a)],
        stops: const [0, 0.5, 1],
      ).createShader(rect));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SoftRimPainter o) => true;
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
        final micUp = Curves.easeOutCubic.transform((v / 0.3).clamp(0.0, 1.0));
        final micFall = Curves.easeIn.transform(((v - 0.3) / 0.25).clamp(0.0, 1.0));
        final micY = -26 * micUp + 40 * micFall;
        final micOpacity = v < 0.52 ? 1.0 : 0.0;
        // bin: rises (0.15–0.35), lid open (0.2–0.55), shut (0.55–0.65), shake, slip away (0.8–1)
        final binIn = Curves.easeOutBack.transform(((v - 0.12) / 0.22).clamp(0.0, 1.0));
        final lidOpen = v < 0.55 ? Curves.easeOutCubic.transform(((v - 0.2) / 0.2).clamp(0.0, 1.0)) : 1 - Curves.easeIn.transform(((v - 0.55) / 0.1).clamp(0.0, 1.0));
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


/// While you hold the mic and the on-phone model writes: a solid field above the
/// recording bar (Telegram's «Listening…», nicer). A small wave on its start side
/// moves with your voice; before any word, «دارم گوش می‌دم…» with a blinking caret;
/// words fade in, the newest in purple until the next one comes.
class LiveWordsField extends StatefulWidget {
  const LiveWordsField({super.key, required this.words, required this.level});

  final ValueListenable<String> words;
  final ValueListenable<double> level;

  @override
  State<LiveWordsField> createState() => _LiveWordsFieldState();
}

/// 13-12: the words while you record, in their own panel sitting right on top of the
/// message box and touching it (like Telegram). A purple glow passes across it every
/// 2 s; when it's full it follows the newest line (scroll up by hand to read back).
class _LiveWordsFieldState extends State<LiveWordsField> with TickerProviderStateMixin {
  late final _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat();
  late final _sweep = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  final _scroll = ScrollController();
  bool _follow = true;

  @override
  void initState() {
    super.initState();
    widget.words.addListener(_onWords);
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      _follow = p.pixels >= p.maxScrollExtent - 6;
    });
  }

  void _onWords() {
    if (!_follow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 160), curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    widget.words.removeListener(_onWords);
    _blink.dispose();
    _sweep.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) => Align(alignment: Alignment.bottomCenter, heightFactor: v.clamp(0.0, 1.0), child: child),
      child: Stack(children: [
        // the glow passing across, every 2 s
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _sweep,
              builder: (_, __) {
                final x = Curves.easeInOut.transform(_sweep.value) * 2.6 - 1.3;
                final o = math.sin(_sweep.value * math.pi);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(x - 0.7, 0),
                      end: Alignment(x + 0.7, 0),
                      colors: [
                        const Color(0x006E56F0),
                        const Color(0xFF6E56F0).withValues(alpha: 0.20 * o),
                        const Color(0xFF9B88FF).withValues(alpha: 0.32 * o),
                        const Color(0xFF6E56F0).withValues(alpha: 0.20 * o),
                        const Color(0x006E56F0),
                      ],
                      stops: const [0, 0.35, 0.5, 0.65, 1],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: ConstrainedBox(
              // three lines at most, then it scrolls (following the newest words)
              constraints: const BoxConstraints(maxHeight: 76),
              child: SingleChildScrollView(
                controller: _scroll,
                child: ValueListenableBuilder<String>(
                  valueListenable: widget.words,
                  builder: (_, w, __) {
                    final t = w.trim();
                    final cut = t.lastIndexOf(' ');
                    final settled = cut < 0 ? '' : t.substring(0, cut + 1);
                    final newest = cut < 0 ? t : t.substring(cut + 1);
                    final caret = AnimatedBuilder(
                      animation: _blink,
                      builder: (_, __) => Opacity(
                        opacity: _blink.value < 0.5 ? 1 : 0,
                        child: Container(width: 2, height: 18, margin: const EdgeInsetsDirectional.only(start: 2), decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(2))),
                      ),
                    );
                    return Text.rich(
                      TextSpan(children: [
                        if (t.isEmpty) TextSpan(text: context.tr('دارم گوش می‌دم…', 'Listening…'), style: TextStyle(color: C.sub2)),
                        if (settled.isNotEmpty) TextSpan(text: settled, style: TextStyle(color: C.ink)),
                        if (newest.isNotEmpty) TextSpan(text: newest, style: TextStyle(color: C.accent)),
                        WidgetSpan(alignment: PlaceholderAlignment.middle, child: caret),
                      ]),
                      textDirection: t.isEmpty ? (context.isFa ? TextDirection.rtl : TextDirection.ltr) : dirOf(t),
                      style: const TextStyle(fontSize: 16, height: 1.6),
                    );
                  },
                ),
              ),
            ),
            ),
            const SizedBox(width: 8),
            // Telegram's small «•••» chip: it's still writing (tap the words: they go into the box)
            Tooltip(
              message: context.tr('بزن رو متن: بره تو کادر', 'Tap the words: they go into the box'),
              child: Container(
                width: 34,
                height: 26,
                decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(14)),
                child: AnimatedBuilder(
                  animation: _blink,
                  builder: (_, __) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (var k = 0; k < 3; k++)
                      Container(
                        width: 4.5,
                        height: 4.5,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: 0.45 + 0.55 * (((_blink.value * 3 - k) % 3) < 1 ? 1 : 0)),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}
