import '../ui/glass.dart';
import '../theme.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'brain.dart';
import 'companion.dart';

/// A control the assistant can press: wraps it and gives it a name
/// ('home:chats', 'tab:ig', 'chat:<id>', 'chat:mic', 'card:yes'…), so the
/// pointer knows where it is on screen.
class AsstTarget extends StatefulWidget {
  const AsstTarget({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  static final _live = <String, _AsstTargetState>{};

  /// Where it is on screen now (null: not built, or not inside the screen).
  static Rect? rectOf(String id, {bool onScreen = true}) {
    final st = _live[id];
    if (st == null || !st.mounted) return null;
    final box = st.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final r = box.localToGlobal(Offset.zero) & box.size;
    if (onScreen) {
      final mq = MediaQueryData.fromView(View.of(st.context));
      // not under the bottom bar or the keyboard (a row half under the bar is scrolled clear first)
      final bottom = mq.size.height - math.max(mq.viewInsets.bottom + 8, AsstPointer.barSpace);
      if (r.center.dy < 60 || r.center.dy > bottom) return null;
    }
    return r;
  }

  /// The targets whose id starts with [prefix] that are on screen now, top to bottom
  /// («سومی» on the chat list).
  static List<String> visibleIds(String prefix) {
    final out = <(String, double)>[];
    for (final id in _live.keys) {
      if (!id.startsWith(prefix)) continue;
      final r = rectOf(id);
      if (r != null) out.add((id, r.top));
    }
    out.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final x in out) x.$1];
  }

  /// Brings a control inside a list onto the screen (the list scrolls to it).
  static Future<void> reveal(String id) async {
    final st = _live[id];
    if (st == null || !st.mounted) return;
    try {
      await Scrollable.ensureVisible(st.context, alignment: 0.45, duration: const Duration(milliseconds: 420), curve: Curves.easeInOutCubic);
    } catch (_) {}
  }

  /// Lights a row for a moment, so you see which one it picked.
  static void flash(String id) => _live[id]?._flash();

  @override
  State<AsstTarget> createState() => _AsstTargetState();
}

class _AsstTargetState extends State<AsstTarget> {
  bool _lit = false;

  void _flash() {
    if (!mounted) return;
    setState(() => _lit = true);
    Future<void>.delayed(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _lit = false);
    });
  }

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
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        foregroundDecoration: BoxDecoration(color: _lit ? const Color(0x267C69F0) : const Color(0x007C69F0), borderRadius: BorderRadius.circular(14)),
        child: widget.child,
      );
}

/// The assistant's pointer: a small rounded arrow (tip up and to the right)
/// that floats while the assistant is on, glides like on water to the control
/// it's about to use and presses it. Its rings say what the assistant is doing
/// (no pill at the top). Tap it to turn the assistant off. Everything under it
/// keeps working: your own taps go to the app (and stop a step it was doing).
class AsstPointer extends ChangeNotifier {
  AsstPointer._();
  static final I = AsstPointer._();

  bool visible = false;

  /// Where it's heading (the spring follows it in the layer).
  Offset target = Offset.zero;
  /// Where it is now (written by the layer every frame).
  Offset pos = Offset.zero;
  Size _screen = Size.zero;

  int clicks = 0;
  Offset clickAt = Offset.zero;
  bool pressing = false;

  /// What you said / what it did, in a small bubble by the pointer.
  String? bubble;
  bool bubbleMine = true;
  Timer? _bubbleT;

  /// A green ✓ for a moment after it did something.
  bool done = false;
  Timer? _doneT;

  /// «دستیار خاموش بشه؟» next to it (after you tap it).
  bool asking = false;

  /// A step is under way (your own tap now cancels it).
  bool _moving = false;
  bool _cancelled = false;

  /// Room the bottom bar takes (the pointer rests just above its right end).
  static const barSpace = 104.0;

  /// The keyboard's height now (the layer keeps it current).
  double keyboard = 0;

  /// Resting: beside the bottom bar (over no content), always above the keyboard.
  bool resting = true;
  Offset get home => Offset(_screen.width - 26, keyboard > 0 ? _screen.height - keyboard - 64 : _screen.height - barSpace + 8);

  /// The start effect: a faint glow sweeps the screen bottom → top once.
  int sweeps = 0;

  /// Turns on; it rises from [from] (the bar or the logo you held) to its corner.
  void show(Size screen, {Offset? from}) {
    _screen = screen;
    if (visible) return;
    pos = from ?? Offset(screen.width / 2, screen.height - 40);
    resting = true;
    target = home;
    visible = true;
    asking = false;
    sweeps++;
    // a pleasant double tap you feel, then the glow and the pointer
    HapticFeedback.mediumImpact();
    Future<void>.delayed(const Duration(milliseconds: 110), HapticFeedback.lightImpact);
    notifyListeners();
  }

  void setScreen(Size s, double kb) {
    if (s == _screen && kb == keyboard) return;
    _screen = s;
    keyboard = kb;
    if (resting && visible) target = home;
  }

  void hide() {
    if (!visible) return;
    visible = false;
    pressing = false;
    asking = false;
    bubble = null;
    notifyListeners();
  }

  /// What was heard (the bubble can be tapped to fix it), and which engine heard it.
  String? heard;
  String note = '';

  void say(String text, {bool mine = true, int seconds = 3, String? heard, String note = ''}) {
    if (!visible || text.trim().isEmpty) return;
    bubble = text.trim();
    bubbleMine = mine;
    this.heard = mine ? heard : null;
    this.note = mine ? note : '';
    _bubbleT?.cancel();
    _bubbleT = Timer(Duration(seconds: seconds), () {
      bubble = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void ok() {
    if (!visible) return;
    done = true;
    _doneT?.cancel();
    _doneT = Timer(const Duration(milliseconds: 1400), () {
      done = false;
      notifyListeners();
    });
    notifyListeners();
  }

  /// Back to its corner (after a step).
  void rest() {
    if (!visible) return;
    Timer(const Duration(milliseconds: 900), () {
      if (visible && !_moving) {
        resting = true;
        target = home;
        notifyListeners();
      }
    });
  }

  /// Any touch on the screen while a step runs: that step stops.
  void userTouched(Offset at) {
    if (_moving && (at - pos).distance > 30) _cancelled = true;
  }

  void tapped() {
    HapticFeedback.selectionClick();
    asking = !asking;
    notifyListeners();
  }

  void closeAsk() {
    asking = false;
    notifyListeners();
  }

  /// Glides to [id] (the list scrolls to it first) and presses it.
  /// False: you touched the screen meanwhile (don't do that step), or it isn't there.
  Future<bool> tap(String id, {Duration? wait}) async {
    if (!visible) return true;
    var r = AsstTarget.rectOf(id);
    if (r == null) {
      await AsstTarget.reveal(id);
      r = AsstTarget.rectOf(id);
    }
    if (r == null && wait != null) {
      await Future<void>.delayed(wait);
      r = AsstTarget.rectOf(id);
    }
    if (r == null) return true; // not on screen: do the step without the glide
    AsstTarget.flash(id);
    // follows the control while it's still moving (a list settling, a tab sliding)
    return _to(() => AsstTarget.rectOf(id, onScreen: false)?.center ?? r!.center);
  }

  /// Glides to what's on screen with this label and taps it for real (like your finger).
  /// False: not found, or you touched the screen meanwhile.
  Future<bool> press(String label) async {
    if (!visible) return false;
    final r = AsstScreen.find(label);
    if (r == null) return false;
    final ok = await _to(() => AsstScreen.find(label)?.center ?? r.center);
    if (ok) await AsstScreen.tapAt(pos);
    return ok;
  }

  /// Where the tip is pressing: under it, so its own touch area isn't in the way.
  bool get busy => _moving || pressing;

  Future<bool> _to(Offset Function() where) async {
    _moving = true;
    _cancelled = false;
    asking = false;
    resting = false;
    target = where();
    notifyListeners();
    // the spring follows the live position; press once the tip is on it
    final t0 = DateTime.now();
    while (DateTime.now().difference(t0).inMilliseconds < 1400) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (_cancelled || !visible) break;
      final d = where();
      if ((d - target).distance > 0.5) target = d;
      if ((pos - target).distance < 2.5) break;
    }
    final go = !_cancelled && visible;
    if (go) {
      pos = target; // exactly on it
      pressing = true;
      clicks++;
      clickAt = target;
      HapticFeedback.selectionClick();
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      pressing = false;
      notifyListeners();
    }
    _moving = false;
    _cancelled = false;
    return go;
  }

  /// Small taps you feel while it writes (like typing).
  static void typeTick() => HapticFeedback.selectionClick();
}

/// Draws the pointer above every screen (put once, over the navigator).
class AsstPointerLayer extends StatefulWidget {
  const AsstPointerLayer({super.key});

  @override
  State<AsstPointerLayer> createState() => _AsstPointerLayerState();
}

class _AsstPointerLayerState extends State<AsstPointerLayer> with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_frame);
  late final AnimationController _ring = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late final AnimationController _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  int _swept = 0;
  Duration _last = Duration.zero;
  Offset _vel = Offset.zero;
  double _t = 0;

  @override
  void initState() {
    super.initState();
    AsstPointer.I.addListener(_changed);
    Companion.I.addListener(_changed);
    _changed();
  }

  void _changed() {
    final p = AsstPointer.I;
    if (p.sweeps != _swept) {
      _swept = p.sweeps;
      _sweep.forward(from: 0);
    }
    if (p.visible && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
      _ring.repeat();
    } else if (!p.visible && _ticker.isActive) {
      _ticker.stop();
      _ring.stop();
    }
    if (mounted) setState(() {});
  }

  /// A soft spring (like floating on water): no jumps, a gentle settle, and it
  /// follows a new target mid-way without a kink.
  void _frame(Duration now) {
    final dt = _last == Duration.zero ? 1 / 60 : ((now - _last).inMicroseconds / 1e6).clamp(0.0, 1 / 20);
    _last = now;
    _t += dt;
    final p = AsstPointer.I;
    const k = 95.0; // stiffness
    const d = 17.5; // damping (just under critical: a tiny, calm overshoot)
    final acc = (p.target - p.pos) * k - _vel * d;
    _vel += acc * dt;
    p.pos += _vel * dt;
    setState(() {});
  }

  @override
  void dispose() {
    AsstPointer.I.removeListener(_changed);
    Companion.I.removeListener(_changed);
    _ticker.dispose();
    _ring.dispose();
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = AsstPointer.I;
    final mq = MediaQuery.of(context);
    p.setScreen(mq.size, mq.viewInsets.bottom);
    if (!p.visible) return const SizedBox.shrink();
    final c = Companion.I;
    final resting = (p.pos - p.target).distance < 2 && _vel.distance < 4;
    // floating in place: a slow, small drift
    final bob = resting ? Offset(math.sin(_t * 1.3) * 1.2, math.cos(_t * 1.1) * 1.6) : Offset.zero;
    final at = p.pos + bob;
    final listening = c.phase == CompanionPhase.listening || c.phase == CompanionPhase.hearing;
    final thinking = c.phase == CompanionPhase.thinking;
    final fa = c.fa;
    final size = MediaQuery.sizeOf(context);
    // bubbles open to the left of the tip (the tip points right), kept on screen;
    // near the top they go under the pointer (never over the header)
    double bubbleLeft(double w) => (at.dx - w + 10).clamp(10.0, size.width - w - 10);
    final under = at.dy < 230;

    return Stack(clipBehavior: Clip.none, children: [
      // the start: a very faint glow sweeping the whole screen, bottom → top, once
      AnimatedBuilder(
        animation: _sweep,
        builder: (_, __) {
          final v = _sweep.value;
          if (v == 0 || v == 1) return const SizedBox.shrink();
          final y = size.height * (1.15 - 1.5 * Curves.easeInOutCubic.transform(v));
          final a = math.sin(v * math.pi);
          return Positioned(
            left: 0,
            right: 0,
            top: y - size.height * 0.35,
            height: size.height * 0.7,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      const Color(0x006E56F0),
                      const Color(0xFF6E56F0).withValues(alpha: 0.13 * a),
                      const Color(0xFF9B88FF).withValues(alpha: 0.17 * a),
                      const Color(0xFF6E56F0).withValues(alpha: 0.13 * a),
                      const Color(0x006E56F0),
                    ],
                    stops: const [0, 0.38, 0.5, 0.62, 1],
                  ),
                ),
              ),
            ),
          );
        },
      ),
      // ripple where it pressed
      if (p.clicks > 0)
        Positioned(
          left: p.clickAt.dx - 30,
          top: p.clickAt.dy - 30,
          width: 60,
          height: 60,
          child: IgnorePointer(child: _Ripple(key: ValueKey(p.clicks))),
        ),
      // what you said / what it did
      if (p.bubble != null)
        Positioned(
          left: bubbleLeft(math.min(250, size.width - 40)),
          top: under ? at.dy + 26 : at.dy - 58,
          child: IgnorePointer(
            ignoring: p.heard == null,
            child: GestureDetector(
            onTap: p.heard == null ? null : () => Companion.I.fixHeard(p.heard!),
            child: _Pop(
              key: ValueKey(p.bubble),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: math.min(250, size.width - 40)),
                // liquid glass (0.65): what's behind bends, so it never mixes with the words
                child: GlassBox(
                  radius: 16,
                  bend: GlassBend.text,
                  padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (p.heard != null)
                      Text(fa ? 'شنیدم${p.note} · بزن تا درستش کنی' : 'Heard${p.note} · tap to fix',
                          textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10.5, height: 1.4, color: C.sub, decoration: TextDecoration.none, fontWeight: FontWeight.w600)),
                    Text(p.bubble!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                        style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5, height: 1.5, color: p.bubbleMine ? C.ink : const Color(0xFF4A36C8), decoration: TextDecoration.none, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
            ),
          ),
        ),
      // tap the pointer: turn the assistant off?
      if (p.asking)
        Positioned(
          left: bubbleLeft(214),
          top: under ? at.dy + 26 : at.dy - 104,
          child: _Pop(child: _OffAsk(fa: fa)),
        ),
      // the pointer itself (the only part that takes a touch)
      Positioned(
        left: at.dx - 22,
        top: at.dy - 22,
        width: 44,
        height: 44,
        // while it's moving or pressing, its own touch area steps aside (the tap goes under it)
        child: IgnorePointer(
          ignoring: p.busy,
          child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: p.tapped,
          // hold-to-talk mode: listens while held
          onLongPressStart: (_) => Companion.I.pttDown(),
          onLongPressEnd: (_) => Companion.I.pttUp(),
          child: AnimatedOpacity(
            // resting: a little faded
            opacity: p.resting && p.bubble == null && !listening ? 0.8 : 1,
            duration: const Duration(milliseconds: 300),
            child: AnimatedBuilder(
            animation: _ring,
            builder: (_, __) => CustomPaint(
              painter: _PointerPainter(
                ring: _ring.value,
                level: c.level,
                listening: listening,
                thinking: thinking,
                pressed: p.pressing,
                done: p.done,
              ),
            ),
          ),
          ),
        ),
        ),
      ),
    ]);
  }
}

class _OffAsk extends StatelessWidget {
  const _OffAsk({required this.fa});
  final bool fa;

  @override
  Widget build(BuildContext context) {
    Widget btn(String t, Color bg, Color ink, VoidCallback onTap) => Expanded(
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
              child: Text(t, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: ink, decoration: TextDecoration.none)),
            ),
          ),
        );
    return Directionality(
      textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
      child: SizedBox(
        width: 214,
        child: GlassBox(
        radius: 20,
        bend: GlassBend.text,
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(fa ? 'دستیار خاموش بشه؟' : 'Turn the assistant off?',
              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14.5, fontWeight: FontWeight.w700, decoration: TextDecoration.none, color: Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xFF17151C))),
          const SizedBox(height: 10),
          Row(children: [
            btn(fa ? 'خاموش کن' : 'Turn off', const Color(0xFFE5484D), Colors.white, () {
              AsstPointer.I.closeAsk();
              Companion.I.stop();
            }),
            const SizedBox(width: 8),
            btn(fa ? 'نه' : 'No', const Color(0x145B45D6), const Color(0xFF5B45D6), AsstPointer.I.closeAsk),
          ]),
        ]),
      ),
      ),
    );
  }
}

class _Pop extends StatelessWidget {
  const _Pop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutBack,
        builder: (_, v, ch) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.scale(scale: 0.85 + 0.15 * v, child: ch)),
        child: child,
      );
}

class _Ripple extends StatelessWidget {
  const _Ripple({super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => Center(
          child: Opacity(
            opacity: (1 - v) * 0.6,
            child: Container(
              width: 14 + 44 * v,
              height: 14 + 44 * v,
              decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0x2E6E56F0), border: Border.all(color: const Color(0xFF6E56F0), width: 1.6)),
            ),
          ),
        ),
      );
}

/// The arrow (tip at the centre of the 44×44 box, pointing up-right) and its rings.
class _PointerPainter extends CustomPainter {
  _PointerPainter({required this.ring, required this.level, required this.listening, required this.thinking, required this.pressed, required this.done});
  final double ring, level;
  final bool listening, thinking, pressed, done;

  @override
  void paint(Canvas canvas, Size size) {
    final tip = size.center(Offset.zero);
    const purple = Color(0xFF6E56F0);
    // listening: two soft waves from the tip, a little bigger when you speak
    if (listening) {
      for (final ph in [ring, (ring + 0.5) % 1]) {
        final r = 6 + 16 * ph + 6 * level;
        canvas.drawCircle(tip, r, Paint()..color = purple.withValues(alpha: 0.32 * (1 - ph)));
      }
    }
    // thinking: a short arc going round
    if (thinking) {
      final rect = Rect.fromCircle(center: tip, radius: 15);
      canvas.drawArc(rect, ring * math.pi * 2, math.pi * 0.6, false,
          Paint()
            ..color = purple
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round);
    }
    // the arrow: 18 px, rounded, Inzo purple, white edge, soft glow
    final s = pressed ? 0.8 : 1.0;
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.scale(s);
    final u = 18 / 24;
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(.5 * u, -.2 * u, 1 * u, .3 * u, .8 * u, .8 * u)
      ..lineTo(-6.1 * u, 18.9 * u)
      ..cubicTo(-6.3 * u, 19.5 * u, -7.2 * u, 19.5 * u, -7.4 * u, 18.9 * u)
      ..lineTo(-10 * u, 11.8 * u)
      ..cubicTo(-10.1 * u, 11.5 * u, -10.3 * u, 11.3 * u, -10.6 * u, 11.2 * u)
      ..lineTo(-17.7 * u, 8.6 * u)
      ..cubicTo(-18.3 * u, 8.4 * u, -18.3 * u, 7.5 * u, -17.7 * u, 7.3 * u)
      ..close();
    canvas.drawShadow(path, const Color(0xFF3B2AAE), 4, true);
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF9B88FF), Color(0xFF5B45D6)])
            .createShader(Rect.fromLTWH(-14, 0, 14, 15)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
    if (done) {
      final c = tip + const Offset(-16, 15);
      canvas.drawCircle(c, 7.5, Paint()..color = Colors.white);
      canvas.drawCircle(c, 6, Paint()..color = const Color(0xFF22A06B));
      final ck = Path()
        ..moveTo(c.dx - 2.8, c.dy)
        ..lineTo(c.dx - .7, c.dy + 2.1)
        ..lineTo(c.dx + 3, c.dy - 2);
      canvas.drawPath(
          ck,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.7
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
    }
  }

  @override
  bool shouldRepaint(covariant _PointerPainter o) => true;
}

/// What's on the screen right now, read from the labels Flutter keeps for every
/// button, row and field (the same ones screen readers use). Lets the assistant
/// press anything you could press — a Settings page, «ذخیره», «رسمی‌تر» — and scroll.
class AsstScreen {
  static SemanticsHandle? _handle;

  /// Keeps the labels up to date while the assistant is on.
  static void on() => _handle ??= SemanticsBinding.instance.ensureSemantics();
  static void off() {
    _handle?.dispose();
    _handle = null;
  }

  static List<_Node> _nodes() {
    final out = <_Node>[];
    for (final rv in RendererBinding.instance.renderViews) {
      final root = rv.owner?.semanticsOwner?.rootSemanticsNode;
      if (root == null) continue;
      // the root works in physical pixels: back to logical ones
      final dpr = rv.flutterView.devicePixelRatio;
      void walk(SemanticsNode n, Matrix4 m) {
        final mm = n.transform == null ? m : (m.clone()..multiply(n.transform!));
        if (!n.isInvisible && !n.isMergedIntoParent) {
          final d = n.getSemanticsData();
          final label = [d.label, d.value, d.tooltip].where((x) => x.trim().isNotEmpty).join(' ').trim();
          final r = MatrixUtils.transformRect(mm, n.rect);
          final rect = Rect.fromLTRB(r.left / dpr, r.top / dpr, r.right / dpr, r.bottom / dpr);
          if (!rect.isEmpty) out.add(_Node(n.id, rv.owner!.semanticsOwner!, label, rect, d.hasAction(SemanticsAction.tap), d));
        }
        n.visitChildren((c) {
          walk(c, mm);
          return true;
        });
      }

      walk(root, Matrix4.identity());
    }
    return out;
  }

  static String _norm(String s) => s
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll('‌', ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  /// The labels you can press now (for the smart assistant), top to bottom.
  static List<String> labels({int max = 60}) {
    final seen = <String>{};
    final out = <String>[];
    final nodes = _nodes().where((n) => n.tap && n.label.isNotEmpty).toList()..sort((a, b) => a.rect.top.compareTo(b.rect.top));
    for (final n in nodes) {
      final l = n.label.replaceAll('\n', ' ');
      if (l.length > 60 || !seen.add(l)) continue;
      out.add(l);
      if (out.length >= max) break;
    }
    return out;
  }

  static const _glue = {'و', 'ها', 'های', 'رو', 'را', 'به', 'از', 'the', 'and', 'of'};
  static String _stem(String w) => w.replaceAll(RegExp(r'(ها|های|هاى)$'), '');

  static double _score(String q, String l) {
    if (l == q) return 1;
    if (l.startsWith(q) || l.contains(' $q') || q.contains(l) && l.length >= 3) return 0.8 - (l.length - q.length).abs() / 200;
    final words = q.split(' ').where((w) => w.length > 1 && !_glue.contains(w)).map(_stem).where((w) => w.length > 1).toList();
    if (words.isEmpty) return 0;
    final lw = l.split(' ').where((w) => w.length > 1 && !_glue.contains(w)).map(_stem).toList();
    // every word said, in any order, close to a word of the label («اعلان‌ها و صداها» ≈ «صدا و اعلان‌ها»)
    var sum = 0.0;
    for (final w in words) {
      var best = 0.0;
      for (final x in lw) {
        final v = w == x ? 1.0 : AssistantBrain.like(w, x);
        if (v > best) best = v;
      }
      sum += best;
    }
    final avg = sum / words.length;
    if (avg >= 0.8 && lw.length <= words.length + 2) return 0.86;
    return 0.6 * avg;
  }

  /// The pressable thing on screen that best matches [what], with how well (0..1).
  static (String label, double score, Rect rect)? best(String what) {
    final q = _norm(what);
    if (q.isEmpty) return null;
    _Node? top;
    var score = 0.0;
    for (final n in _nodes()) {
      if (!n.tap || n.label.isEmpty) continue;
      final l = _norm(n.label);
      if (l.isEmpty) continue;
      final sc = _score(q, l);
      if (sc > score) {
        score = sc;
        top = n;
      }
    }
    return top == null ? null : (top.label, score, top.rect);
  }

  /// The pressable thing that best matches [what] («تیم فروش», «ذخیره»…), or null.
  static Rect? find(String what) {
    final b = best(what);
    return b != null && b.$2 >= 0.5 ? b.$3 : null;
  }

  /// Scrolls the biggest list on screen: 'down' | 'up' | 'top' | 'end'.
  static bool scroll(String dir) {
    _Node? list;
    for (final n in _nodes()) {
      final d = n.data;
      if (!(d.hasAction(SemanticsAction.scrollUp) || d.hasAction(SemanticsAction.scrollDown))) continue;
      if (list == null || n.rect.height * n.rect.width > list.rect.height * list.rect.width) list = n;
    }
    if (list == null) return false;
    // «پایین» = see what's further down = the content moves up
    final action = dir == 'up' || dir == 'top' ? SemanticsAction.scrollDown : SemanticsAction.scrollUp;
    final times = dir == 'top' || dir == 'end' ? 12 : 1;
    for (var i = 0; i < times; i++) {
      list.owner.performAction(list.id, action);
    }
    return true;
  }

  /// A real tap at [at] (what your finger would do there).
  static Future<void> tapAt(Offset at) async {
    final b = GestureBinding.instance;
    final id = 900 + DateTime.now().millisecondsSinceEpoch % 1000;
    b.handlePointerEvent(PointerDownEvent(pointer: id, position: at, kind: PointerDeviceKind.touch));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    b.handlePointerEvent(PointerUpEvent(pointer: id, position: at, kind: PointerDeviceKind.touch));
  }
}

class _Node {
  _Node(this.id, this.owner, this.label, this.rect, this.tap, this.data);
  final int id;
  final SemanticsOwner owner;
  final String label;
  final Rect rect;
  final bool tap;
  final SemanticsData data;
}
