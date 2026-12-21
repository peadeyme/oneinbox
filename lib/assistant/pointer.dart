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

import '../screens/splash_screen.dart' show InzoLogoPainter;
import 'brain.dart';
import 'companion.dart';
import 'stage.dart';

/// A control the assistant can press: wraps it and gives it a name
/// ('home:chats', 'tab:ig', 'chat:<id>', 'chat:mic', 'card:yes'…), so the
/// pointer knows where it is on screen.
class AsstTarget extends StatefulWidget {
  const AsstTarget({super.key, required this.id, required this.child});
  final String id;
  final Widget child;

  /// 19-12: every copy of a target (the same chat row lives in «همه» and in a hidden tab,
  /// or in a list under the page on top) — the one you can see is used, never a hidden one.
  static final _all = <String, List<_AsstTargetState>>{};
  static final _live = _LiveView();

  static bool _seen(_AsstTargetState st) {
    if (!st.mounted) return false;
    if (!TickerMode.of(st.context)) return false; // an off-screen tab / page
    final route = ModalRoute.of(st.context);
    if (route != null && !route.isCurrent) return false; // under the page on top
    return true;
  }

  static _AsstTargetState? _pick(String id) {
    final list = _all[id];
    if (list == null || list.isEmpty) return null;
    for (final st in list.reversed) {
      if (_seen(st)) return st;
    }
    return list.last.mounted ? list.last : null;
  }

  /// Where it is on screen now (null: not built, or not inside the screen).
  static Rect? rectOf(String id, {bool onScreen = true}) {
    final st = _pick(id);
    if (st == null || !st.mounted) return null;
    if (onScreen && !_seen(st)) return null;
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
    (AsstTarget._all[widget.id] ??= []).add(this);
  }

  @override
  void didUpdateWidget(AsstTarget old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      AsstTarget._all[old.id]?.remove(this);
      (AsstTarget._all[widget.id] ??= []).add(this);
    }
  }

  @override
  void dispose() {
    final l = AsstTarget._all[widget.id];
    l?.remove(this);
    if (l != null && l.isEmpty) AsstTarget._all.remove(widget.id);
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
  /// When it last pressed (the squish plays out over ~0.26 s, 16-12).
  DateTime pressedAt = DateTime(2000);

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

  /// Where it rests (13-12, v2): in a chat, above the box on the left; on lists, by the
  /// right edge just above the tab bar; with the keyboard up, just above it on the left.
  Offset get home {
    if (keyboard > 0) return Offset(34, _screen.height - keyboard - 70);
    // L1 (16-12): at rest it IS the Inzo logo — in the chat list, the logo's own place by
    // «inzo»; in a chat, just under the name capsule
    if (Companion.chatId != null) {
      final r = AsstTarget.rectOf('hdr:capsule');
      if (r != null) return Offset(r.center.dx, r.bottom + 22);
      return Offset(34, _screen.height - 118);
    }
    // C18 (19-12): on the main pages it lives in the round assistant button in the middle of
    // the bottom bar — it comes out of it to work and goes back into it when done
    final orb = AsstTarget.rectOf('home:orb');
    if (orb != null) return orb.center;
    final l = Companion.I.homeTab == 0 ? AsstTarget.rectOf('home:logo') : null;
    if (l != null) return l.center;
    // lists: in the free strip right of the tab bar, over no row (13-12, O6)
    return Offset(_screen.width - 14, _screen.height - barSpace + 28);
  }

  /// C18: resting inside the middle button (hidden there; the button shows it's listening).
  bool get inOrb {
    if (!resting || keyboard > 0 || Companion.chatId != null) return false;
    final orb = AsstTarget.rectOf('home:orb');
    return orb != null && (pos - orb.center).distance < 10 && bubble == null;
  }

  /// What it's about to press, outlined a moment before it goes (v2).
  Rect? highlight;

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
    Timer(const Duration(milliseconds: 650), () {
      if (visible && !_moving) {
        resting = true;
        target = home;
        notifyListeners();
      }
    });
  }

  /// Any touch on the screen while a step runs: that step stops.
  void userTouched(Offset at) {
    if (_moving && (at - pos).distance > 30) {
      _cancelled = true;
      stoppedByTouchAt = DateTime.now();
    }
  }

  /// R10 (17-12): when your finger last stopped it mid-way («ادامه بده» goes on).
  DateTime stoppedByTouchAt = DateTime(2000);

  DateTime _lastTap = DateTime(2000);

  void tapped() {
    // Y4: a double tap stops everything
    final now = DateTime.now();
    if (now.difference(_lastTap).inMilliseconds < 380) {
      _lastTap = DateTime(2000);
      asking = false;
      Companion.I.stopAll();
      return;
    }
    _lastTap = now;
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
    // you see where it's going first, then it goes
    highlight = r;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 110));
    // follows the control while it's still moving (a list settling, a tab sliding)
    final ok = await _to(() => AsstTarget.rectOf(id, onScreen: false)?.center ?? r!.center);
    // AS1: a quick zoom toward the spot before the press (stage mode)
    if (ok) await AsstStage.I.zoom(pos);
    return ok;
  }

  /// Glides to what's on screen with this label and taps it for real (like your finger).
  /// False: not found, or you touched the screen meanwhile.
  Future<bool> press(String label) async {
    if (!visible) return false;
    final r = AsstScreen.find(label);
    if (r == null) return false;
    highlight = r;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 110));
    final ok = await _to(() => AsstScreen.find(label)?.center ?? r.center);
    if (ok) await AsstStage.I.zoom(pos);
    if (ok) await AsstScreen.tapAt(pos);
    return ok;
  }

  /// Where the tip is pressing: under it, so its own touch area isn't in the way.
  bool get busy => _moving || pressing;

  // ── helpers (R4, 15-12): for a moment a few small pointers split off and work together
  // (one types, one waits on «ارسال», three go to three chats), then join it again. Only
  // for real multi-step work; with «کاهش حرکت» (reduce motion) they don't appear.
  final ghosts = <AsstGhost>[];
  int ghostGen = 0;

  static bool get calmMotion => WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;

  /// Splits off one small pointer per place and sends each there (≈ 0.4 s).
  Future<void> split(List<Rect> to) async {
    if (!visible || to.isEmpty || calmMotion) return;
    ghosts
      ..clear()
      ..addAll([for (var i = 0; i < to.length && i < 4; i++) AsstGhost(pos, to[i].center, i)]);
    ghostGen++;
    HapticFeedback.selectionClick();
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 420));
  }

  /// Helper [i] presses where it stands (a ripple and a little squish).
  Future<void> ghostPress(int i) async {
    if (i >= ghosts.length) return;
    final g = ghosts[i];
    g.pressing = true;
    clicks++;
    clickAt = g.to;
    HapticFeedback.selectionClick();
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 130));
    g.pressing = false;
    notifyListeners();
  }

  /// The helpers fly back into the pointer and are gone.
  Future<void> merge() async {
    if (ghosts.isEmpty) return;
    for (final g in ghosts) {
      g.back = true;
    }
    ghostGen++;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 340));
    ghosts.clear();
    notifyListeners();
  }

  /// Outlines [r], glides there and shows a press (the caller does the real tap).
  Future<bool> pressAt(Rect r) async {
    highlight = r;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    return _to(() => r.center);
  }

  /// R9 (16-12): leans toward a row while you're still talking (no outline, no press).
  /// The finished sentence takes over; a wrong guess just goes back with [rest].
  bool lean(String id) {
    if (!visible || _moving) return false;
    final r = AsstTarget.rectOf(id);
    if (r == null) return false;
    resting = false;
    target = r.center;
    notifyListeners();
    return true;
  }

  /// Glides to a row and outlines it without pressing (shows which one it means).
  Future<bool> point(String id) async {
    if (!visible) return true;
    var r = AsstTarget.rectOf(id);
    if (r == null) {
      await AsstTarget.reveal(id);
      r = AsstTarget.rectOf(id);
    }
    if (r == null) return true;
    AsstTarget.flash(id);
    highlight = r;
    notifyListeners();
    return _to(() => AsstTarget.rectOf(id, onScreen: false)?.center ?? r!.center, press: false);
  }

  /// «کدوم؟» (R7): pauses on each choice's row for a moment, the row lit, then back home.
  Future<void> tour(List<String> ids) async {
    if (!visible || calmMotion) return;
    for (final id in ids.take(4)) {
      final r = AsstTarget.rectOf(id);
      if (r == null) continue;
      AsstTarget.flash(id);
      highlight = r;
      notifyListeners();
      if (!await _to(() => AsstTarget.rectOf(id, onScreen: false)?.center ?? r.center, press: false)) break;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    highlight = null;
    notifyListeners();
    rest();
  }

  Future<bool> _to(Offset Function() where, {bool press = true}) async {
    _moving = true;
    _cancelled = false;
    asking = false;
    resting = false;
    target = where();
    notifyListeners();
    // the spring follows the live position; press once the tip is on it
    final t0 = DateTime.now();
    while (DateTime.now().difference(t0).inMilliseconds < 1200) {
      await Future<void>.delayed(const Duration(milliseconds: 8));
      if (_cancelled || !visible) break;
      final d = where();
      if ((d - target).distance > 0.5) target = d;
      // close enough to press: the tip lands while the overshoot settles (16-12: no waiting for the last pixels)
      if ((pos - target).distance < 6) break;
    }
    final go = !_cancelled && visible;
    if (press) highlight = null;
    if (go && press) {
      pos = target; // exactly on it
      pressing = true;
      clicks++;
      clickAt = target;
      pressedAt = DateTime.now();
      HapticFeedback.selectionClick();
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 85));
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

/// A small helper pointer (R4).
class AsstGhost {
  AsstGhost(this.from, this.to, this.n) : born = DateTime.now();
  final Offset from;
  final Offset to;
  final int n;
  final DateTime born;
  bool pressing = false;
  bool back = false;
  DateTime? backAt;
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
      _goal = p.pos;
      _g = 1;
      _glide(p.target, true);
      _ticker.start();
      _ring.repeat();
    } else if (!p.visible && _ticker.isActive) {
      _ticker.stop();
      _ring.stop();
    }
    // opened or left a chat: its resting spot changes
    if (p.visible && p.resting && (p.target - p.home).distance > 1) p.target = p.home;
    if (mounted) setState(() {});
  }

  // v2 motion: a short curved glide (a slight arc, a small overshoot at the end),
  // 320–620 ms by distance; resting moves are slower and calm. Follows a moving target.
  Offset _from = Offset.zero, _goal = Offset.zero, _bend = Offset.zero;
  double _g = 1, _gDur = 0.4;
  bool _calm = true;
  final _trail = <Offset>[];
  double _tilt = 0;
  final _rnd = math.Random();
  /// Speed (px/s) smoothed: the arrow stretches a little along where it flies.
  double _speed = 0, _dirA = 0;
  /// L1: 1 = the Inzo logo (resting at its home), 0 = the arrow (working); eased between.
  double _logo = 1;

  void _glide(Offset to, bool calm) {
    final p = AsstPointer.I;
    _from = p.pos;
    _goal = to;
    _calm = calm;
    final dist = (to - _from).distance;
    // 16-12 (Codex/Sky feel, a bit quicker): 0.22–0.42 s by distance; resting moves calmer
    _gDur = calm ? 0.5 : (0.22 + (dist / 700).clamp(0.0, 1.0) * 0.2);
    // a playful arc to one side, never the same twice (≈ 18–30% of the way)
    final dir = to - _from;
    final n = dist < 1 ? Offset.zero : Offset(-dir.dy, dir.dx) / dist;
    final side = _rnd.nextBool() ? 1.0 : -1.0;
    _bend = n * (dist * (0.18 + _rnd.nextDouble() * 0.12)).clamp(0.0, 90.0) * side;
    _g = 0;
  }

  static double _back(double t) {
    const s = 1.25;
    final x = t - 1;
    return x * x * ((s + 1) * x + s) + 1;
  }

  void _frame(Duration now) {
    final dt = _last == Duration.zero ? 1 / 60 : ((now - _last).inMicroseconds / 1e6).clamp(0.0, 1 / 20);
    _last = now;
    _t += dt;
    final p = AsstPointer.I;
    final before = p.pos;
    // a new place to go (or the target moved a lot): start a fresh glide from here
    if ((p.target - _goal).distance > 24 && _g >= 0) {
      _glide(p.target, p.resting);
    } else if ((p.target - _goal).distance > 0.5) {
      _goal = p.target; // small moves (a list settling): keep the same glide, new end
    }
    if (_g < 1) {
      _g = (_g + dt / _gDur).clamp(0.0, 1.0);
      final e = _calm ? Curves.easeInOutCubic.transform(_g) : _back(_g);
      final lin = Offset.lerp(_from, _goal, e)!;
      // the arc: most bow in the middle, none at the ends
      final bow = math.sin(math.pi * _g.clamp(0.0, 1.0));
      p.pos = lin + _bend * bow;
    } else {
      p.pos = _goal;
    }
    _vel = (p.pos - before) / (dt == 0 ? 1 / 60 : dt);
    // leans a little toward where it goes
    final want = _g < 1 && !_calm ? (_vel.dx / 700).clamp(-0.5, 0.5) : 0.0;
    _tilt += (want - _tilt) * 0.22;
    final sp = _vel.distance;
    _speed += (sp - _speed) * 0.3;
    if (sp > 40) _dirA = math.atan2(_vel.dy, _vel.dx);
    // logo at home, arrow the moment it has work (it changes as it sets off, and back on arrival)
    final atHome = p.resting && p.keyboard == 0 && !p.asking && !p.pressing && (p.pos - p.home).distance < 18;
    final wantLogo = atHome ? 1.0 : 0.0;
    _logo += (wantLogo - _logo) * (wantLogo > _logo ? 0.14 : 0.3);
    if ((_logo - wantLogo).abs() < 0.01) _logo = wantLogo;
    // a faint trail while gliding
    if (_g < 1 && !_calm) {
      _trail.insert(0, p.pos);
      if (_trail.length > 7) _trail.removeLast();
    } else if (_trail.isNotEmpty) {
      _trail.removeLast();
    }
    setState(() {});
  }

  /// The press: squashes down and springs back over ~0.26 s (0 = none, 1 = deepest).
  static double _squish(DateTime at) {
    final t = DateTime.now().difference(at).inMilliseconds / 260;
    if (t < 0 || t >= 1) return 0;
    return math.sin(t * math.pi) * (1 - t * 0.35);
  }

  /// One helper: where it is now (a short arc out, a short arc back to the pointer).
  Widget _ghost(AsstGhost g, Offset home) {
    final now = DateTime.now();
    double out = (now.difference(g.born).inMilliseconds / 380).clamp(0.0, 1.0);
    Offset at;
    double fade = 1;
    if (g.back) {
      g.backAt ??= now;
      final b = (now.difference(g.backAt!).inMilliseconds / 300).clamp(0.0, 1.0);
      at = Offset.lerp(g.to, home, Curves.easeInCubic.transform(b))!;
      fade = 1 - b;
    } else {
      final e = _back(out);
      final dir = g.to - g.from;
      final d = dir.distance;
      final n = d < 1 ? Offset.zero : Offset(-dir.dy, dir.dx) / d;
      at = Offset.lerp(g.from, g.to, e)! + n * (d * 0.15).clamp(0.0, 50.0) * math.sin(math.pi * out) * (g.n.isEven ? 1 : -1);
    }
    return Positioned(
      left: at.dx - 18,
      top: at.dy - 18,
      width: 36,
      height: 36,
      child: IgnorePointer(
        child: Opacity(
          opacity: (0.92 * fade).clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 0.8,
            child: CustomPaint(
              painter: _PointerPainter(
                ring: 0,
                level: 0,
                listening: false,
                thinking: false,
                pressed: g.pressing,
                done: false,
                dark: Theme.of(context).brightness == Brightness.dark,
                inChat: Companion.chatId != null,
                helper: g.n + 1,
              ),
            ),
          ),
        ),
      ),
    );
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
    final resting = _g >= 1 && (p.pos - p.target).distance < 2;
    // floating in place: a slow, gentle bob
    final bob = resting ? Offset(math.sin(_t * 1.1) * 1.0, math.sin(_t * 1.6) * 2.2) * (1 - _logo) : Offset.zero;
    final at = p.pos + bob;
    final listening = c.phase == CompanionPhase.listening || c.phase == CompanionPhase.hearing;
    final thinking = c.phase == CompanionPhase.thinking;
    final fa = c.fa;
    final size = MediaQuery.sizeOf(context);
    // bubbles open to the left of the tip (the tip points right), kept on screen;
    // near the top they go under the pointer (never over the header)
    double bubbleLeft(double w) => (at.dx - w + 10).clamp(10.0, size.width - w - 10);
    // what you say sits ABOVE the pointer (under it only right at the top)
    final under = at.dy < 150;
    final calmOff = AsstPointer.calmMotion;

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
      // what it's about to press, outlined first
      if (p.highlight != null)
        Positioned.fromRect(
          rect: p.highlight!.inflate(3),
          child: IgnorePointer(
            child: _Pop(
              key: ValueKey(p.highlight),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF6E56F0), width: 2),
                  color: const Color(0x146E56F0),
                ),
              ),
            ),
          ),
        ),
      // a faint trail behind the glide
      for (var i = 1; i < _trail.length; i++)
        Positioned(
          left: _trail[i].dx - 4,
          top: _trail[i].dy - 4,
          child: IgnorePointer(
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF7C66F5).withValues(alpha: 0.18 * (1 - i / _trail.length))),
            ),
          ),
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
        // 16-12: as wide as its words (a short «برو تب اینستا» was a 250-px box); it still opens
        // to the left of the tip and stays on screen
        Positioned(
          right: (size.width - at.dx - 10).clamp(10.0, math.max(10.0, size.width - 130)),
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
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: fa ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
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
      // inside a chat: a small tag saying which (everything you say is about it, until «برگرد»)
      if (c.chatName != null && p.bubble == null && !p.asking && resting)
        Positioned(
          left: (at.dx - 10).clamp(8.0, size.width - 168),
          top: at.dy + 24,
          child: IgnorePointer(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: GlassBox(
                radius: 10,
                bend: GlassBend.text,
                shadow: false,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Text(c.chatName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10.5, fontWeight: FontWeight.w700, color: C.sub, decoration: TextDecoration.none)),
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
      // the helpers (R4): fly out on an arc, wait or press, then fly back in
      for (final g in p.ghosts) _ghost(g, at),
      // the pointer itself (the only part that takes a touch)
      Positioned(
        left: at.dx - 22,
        top: at.dy - 22,
        width: 44,
        height: 44,
        // while it's moving or pressing, its own touch area steps aside (the tap goes under it)
        child: IgnorePointer(
          ignoring: p.busy || p.inOrb,
          child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: p.tapped,
          // hold-to-talk mode: listens while held
          onLongPressStart: (_) => Companion.I.pttDown(),
          onLongPressEnd: (_) => Companion.I.pttUp(),
          child: AnimatedOpacity(
            // resting: a little smaller and faded, out of the way
            opacity: p.inOrb ? 0 : (_logo < 0.5 && resting && p.resting && p.bubble == null && !listening ? 0.85 : 1),
            duration: const Duration(milliseconds: 300),
            child: AnimatedScale(
            scale: p.inOrb ? 0.3 : (_logo < 0.5 && resting && p.resting && !listening && !thinking ? 0.88 : 1),
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            child: Transform.rotate(
            // waiting for the answer: a small wiggle, so you see it's working (R3)
            angle: (1 - _logo) * (_tilt + (thinking ? math.sin(_t * 7) * 0.22 : 0)),
            child: AnimatedBuilder(
            animation: _ring,
            builder: (_, __) => CustomPaint(
              painter: _PointerPainter(
                ring: _ring.value,
                level: c.level,
                listening: listening,
                thinking: thinking,
                pressed: p.pressing,
                stretch: calmOff ? 0 : (_speed / 4000).clamp(0.0, 0.22),
                stretchAngle: _dirA - (_tilt + (thinking ? math.sin(_t * 7) * 0.22 : 0)),
                squish: calmOff ? 0 : _squish(p.pressedAt),
                breathe: thinking && !calmOff ? math.sin(_t * 6) * 0.06 : 0,
                logo: _logo,
                spin: thinking && !calmOff ? _t * 4 : 0,
                beat: calmOff ? 0 : _t,
                done: p.done,
                dark: Theme.of(context).brightness == Brightness.dark,
                inChat: Companion.chatId != null,
              ),
            ),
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
  _PointerPainter({required this.ring, required this.level, required this.listening, required this.thinking, required this.pressed, required this.done, this.dark = false, this.inChat = false, this.helper = 0, this.stretch = 0, this.stretchAngle = 0, this.squish = 0, this.breathe = 0, this.logo = 0, this.spin = 0, this.beat = 0});
  final double ring, level;
  /// L1: 1 = drawn as the Inzo logo (at rest), 0 = the arrow; [spin] turns the logo while it
  /// thinks; [beat] (time) moves its three beads with your voice while it listens.
  final double logo, spin, beat;
  /// 16-12 (Codex/Sky feel): stretched along its flight, squashed when it presses,
  /// breathing a little while it thinks.
  final double stretch, stretchAngle, squish, breathe;
  final bool listening, thinking, pressed, done;
  /// Its colour follows what's behind it (R3): brighter over a dark screen, a little deeper
  /// over a chat's light background; helpers are each a shade apart.
  final bool dark, inChat;
  final int helper;

  @override
  void paint(Canvas canvas, Size size) {
    final tip = size.center(Offset.zero);
    const purple = Color(0xFF6E56F0);
    // listening: two soft waves from the tip, a little bigger when you speak
    if (listening) {
      canvas.drawCircle(tip, 13 + 9 * level, Paint()..color = purple.withValues(alpha: 0.14 + 0.16 * level));
      for (final ph in [ring, (ring + 0.5) % 1]) {
        final r = 8 + 18 * ph + 8 * level;
        canvas.drawCircle(tip, r, Paint()..color = purple.withValues(alpha: 0.26 * (1 - ph)));
      }
    }
    // L1: the logo (alone at rest, crossing with the arrow while it changes)
    if (logo > 0.01) {
      canvas.save();
      canvas.translate(tip.dx, tip.dy);
      canvas.rotate(-(1 - logo) * 2.1 + spin);
      final k = 0.3 + 0.7 * logo;
      canvas.scale(k, k);
      canvas.translate(-15, -15);
      final live = listening ? (0.25 + 0.75 * level) : 0.0;
      final beads = [
        1 + 0.28 * live * math.sin(beat * 9.0),
        1 + 0.32 * live * math.sin(beat * 10.5 + 1.2),
        1 + 0.26 * live * math.sin(beat * 8.2 + 2.4),
      ];
      canvas.saveLayer(const Rect.fromLTWH(-10, -10, 50, 50), Paint()..color = Color.fromRGBO(0, 0, 0, logo.clamp(0.0, 1.0)));
      InzoLogoPainter(dark: dark, beads: beads).paint(canvas, const Size(30, 30));
      canvas.restore();
      canvas.restore();
      if (logo > 0.99) {
        if (done) _tick(canvas, tip + const Offset(-13, 12));
        return;
      }
    }
    // thinking: a short arc going round
    // thinking: three dots going round it
    if (thinking && logo < 0.5) {
      for (var k = 0; k < 3; k++) {
        final a = ring * math.pi * 2 + k * 2 * math.pi / 3;
        canvas.drawCircle(tip + Offset(math.cos(a), math.sin(a)) * 16, 2.6 - k * 0.4, Paint()..color = purple.withValues(alpha: 1 - k * 0.22));
      }
    }
    // the arrow: 18 px, rounded, Inzo purple, white edge, soft glow
    // pressing: a little squish
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    if (stretch > 0.005) {
      canvas.rotate(stretchAngle);
      canvas.scale(1 + stretch, 1 - stretch * 0.45);
      canvas.rotate(-stretchAngle);
    }
    final sq = squish > 0 ? squish : (pressed ? 0.6 : 0.0);
    final b = (1 + breathe) * (1 - 0.7 * logo);
    canvas.scale((1 + sq * 0.16) * b, (1 - sq * 0.26) * b);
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
        ..shader = LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: _tones())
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
    // the coral dot of the logo, kept on the arrow
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.scale(1 - 0.7 * logo, 1 - 0.7 * logo);
    canvas.drawCircle(const Offset(-6.6, 9.2), 2.0, Paint()..color = const Color(0xFFFF7A59));
    canvas.restore();
    if (done) _tick(canvas, tip + const Offset(-16, 15));
  }

  void _tick(Canvas canvas, Offset c) {
    {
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

  List<Color> _tones() {
    if (helper > 0) {
      const h = [
        [Color(0xFFB3A6FF), Color(0xFF7C66F5)],
        [Color(0xFFA0C4FF), Color(0xFF5B7FE0)],
        [Color(0xFFE0A6FF), Color(0xFF9B55D6)],
        [Color(0xFFA6E8D4), Color(0xFF3FA88C)],
      ];
      return h[(helper - 1) % h.length];
    }
    if (dark) return const [Color(0xFFC3B6FF), Color(0xFF7C66F5)];
    if (inChat) return const [Color(0xFF8E7AF8), Color(0xFF4A36C8)];
    return const [Color(0xFF9B88FF), Color(0xFF5B45D6)];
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

  /// X2 (19-12): buttons that are only an icon have no words for the assistant — their icon
  /// gives them a name («جستجو»، «میکروفون»، «بیشتر»…), so «دکمه‌ی X رو بزن» works on them too.
  static final Map<int, String> _iconNames = {
    Icons.search_rounded.codePoint: 'جستجو', Icons.search.codePoint: 'جستجو',
    Icons.mic_rounded.codePoint: 'میکروفون ویس', Icons.mic.codePoint: 'میکروفون ویس', Icons.mic_none_rounded.codePoint: 'میکروفون ویس',
    Icons.send_rounded.codePoint: 'فرستادن ارسال', Icons.send.codePoint: 'فرستادن ارسال',
    Icons.attach_file_rounded.codePoint: 'پیوست', Icons.attach_file.codePoint: 'پیوست', Icons.add_circle_outline_rounded.codePoint: 'پیوست اضافه',
    Icons.more_vert_rounded.codePoint: 'بیشتر منو', Icons.more_vert.codePoint: 'بیشتر منو', Icons.more_horiz_rounded.codePoint: 'بیشتر منو', Icons.more_horiz.codePoint: 'بیشتر منو',
    Icons.close_rounded.codePoint: 'بستن', Icons.close.codePoint: 'بستن',
    Icons.arrow_back_rounded.codePoint: 'برگشت', Icons.arrow_back_ios_new_rounded.codePoint: 'برگشت', Icons.arrow_back.codePoint: 'برگشت', Icons.arrow_forward_ios_rounded.codePoint: 'برگشت',
    Icons.call_rounded.codePoint: 'تماس زنگ', Icons.call.codePoint: 'تماس زنگ', Icons.phone_rounded.codePoint: 'تماس زنگ',
    Icons.camera_alt_rounded.codePoint: 'دوربین', Icons.photo_camera_rounded.codePoint: 'دوربین',
    Icons.photo_rounded.codePoint: 'عکس گالری', Icons.image_rounded.codePoint: 'عکس گالری',
    Icons.settings_rounded.codePoint: 'تنظیمات', Icons.settings.codePoint: 'تنظیمات',
    Icons.add_rounded.codePoint: 'اضافه جدید', Icons.add.codePoint: 'اضافه جدید',
    Icons.delete_rounded.codePoint: 'حذف', Icons.delete_outline_rounded.codePoint: 'حذف',
    Icons.edit_rounded.codePoint: 'ویرایش', Icons.edit.codePoint: 'ویرایش',
    Icons.share_rounded.codePoint: 'اشتراک', Icons.ios_share_rounded.codePoint: 'اشتراک',
    Icons.copy_rounded.codePoint: 'کپی', Icons.content_copy_rounded.codePoint: 'کپی',
    Icons.filter_list_rounded.codePoint: 'فیلتر', Icons.tune_rounded.codePoint: 'فیلتر تنظیم',
    Icons.emoji_emotions_outlined.codePoint: 'ایموجی', Icons.sentiment_satisfied_alt_rounded.codePoint: 'ایموجی',
    Icons.reply_rounded.codePoint: 'ریپلای جواب', Icons.forward_rounded.codePoint: 'فوروارد',
    Icons.push_pin_rounded.codePoint: 'سنجاق', Icons.archive_rounded.codePoint: 'آرشیو',
    Icons.notifications_rounded.codePoint: 'اعلان', Icons.person_rounded.codePoint: 'پروفایل',
    Icons.play_arrow_rounded.codePoint: 'پخش', Icons.pause_rounded.codePoint: 'توقف مکث',
    Icons.refresh_rounded.codePoint: 'تازه کردن', Icons.check_rounded.codePoint: 'تایید',
    Icons.auto_awesome_rounded.codePoint: 'هوش مصنوعی ai', Icons.receipt_long_rounded.codePoint: 'فاکتور رسید',
    Icons.shopping_bag_rounded.codePoint: 'سفارش', Icons.location_on_rounded.codePoint: 'آدرس',
  };

  static List<(Rect, String)> _iconSpots() {
    final out = <(Rect, String)>[];
    void visit(Element e) {
      final w = e.widget;
      if (w is Icon && w.icon != null) {
        final name = _iconNames[w.icon!.codePoint];
        final ro = e.renderObject;
        if (name != null && ro is RenderBox && ro.attached && ro.hasSize) {
          final o = ro.localToGlobal(Offset.zero);
          out.add((o & ro.size, name));
        }
      }
      e.visitChildren(visit);
    }
    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
    return out;
  }

  static List<_Node> _nodes() {
    final out = <_Node>[];
    final icons = _iconSpots();
    for (final rv in RendererBinding.instance.renderViews) {
      final root = rv.owner?.semanticsOwner?.rootSemanticsNode;
      if (root == null) continue;
      // the root works in physical pixels: back to logical ones
      final dpr = rv.flutterView.devicePixelRatio;
      void walk(SemanticsNode n, Matrix4 m) {
        final mm = n.transform == null ? m : (m.clone()..multiply(n.transform!));
        if (!n.isInvisible && !n.isMergedIntoParent) {
          final d = n.getSemanticsData();
          var label = [d.label, d.value, d.tooltip].where((x) => x.trim().isNotEmpty).join(' ').trim();
          final r = MatrixUtils.transformRect(mm, n.rect);
          final rect = Rect.fromLTRB(r.left / dpr, r.top / dpr, r.right / dpr, r.bottom / dpr);
          // X2: an icon-only button gets its icon's name
          if (label.isEmpty && d.hasAction(SemanticsAction.tap) && rect.width < 90 && rect.height < 90) {
            for (final (ir, name) in icons) {
              if (rect.contains(ir.center)) {
                label = name;
                break;
              }
            }
          }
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

  /// What kind of control and its state, for the model (R1): «[روشن]», «[تیک خورده]».
  static String _state(_Node n) {
    final d = n.data;
    // ignore: deprecated_member_use
    if (d.hasFlag(SemanticsFlag.hasToggledState)) return d.hasFlag(SemanticsFlag.isToggled) ? ' [سوییچ روشن]' : ' [سوییچ خاموش]';
    // ignore: deprecated_member_use
    if (d.hasFlag(SemanticsFlag.hasCheckedState)) return d.hasFlag(SemanticsFlag.isChecked) ? ' [تیک خورده]' : ' [بدون تیک]';
    // ignore: deprecated_member_use
    if (d.hasFlag(SemanticsFlag.isTextField)) return ' [کادر متن]';
    return '';
  }

  /// The labels you can press now (for the smart assistant), top to bottom, with a switch's
  /// or a checkbox's state (R1, 15-12).
  static List<String> labels({int max = 60, bool states = false}) {
    final seen = <String>{};
    final out = <String>[];
    final nodes = _nodes().where((n) => n.tap && n.label.isNotEmpty).toList()..sort((a, b) => a.rect.top.compareTo(b.rect.top));
    for (final n in nodes) {
      final l = n.label.replaceAll('\n', ' ') + (states ? _state(n) : '');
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

  /// «X رو روشن کن / خاموش کن / تیکشو بزن / بردار» (R1): the switch or checkbox on screen
  /// that best matches [what]. → 'done' | 'already' | null (none here). [on] null = flip it.
  static Future<String?> setSwitch(String what, bool? on) async {
    final q = _norm(what);
    _Node? top;
    var score = 0.0;
    for (final n in _nodes()) {
      final d = n.data;
      // ignore: deprecated_member_use
      final sw = d.hasFlag(SemanticsFlag.hasToggledState) || d.hasFlag(SemanticsFlag.hasCheckedState);
      if (!sw || n.label.isEmpty) continue;
      final sc = q.isEmpty ? 0.5 : _score(q, _norm(n.label));
      if (sc > score) {
        score = sc;
        top = n;
      }
    }
    if (top == null || score < 0.5) return null;
    final d = top.data;
    // ignore: deprecated_member_use
    final now = d.hasFlag(SemanticsFlag.isToggled) || d.hasFlag(SemanticsFlag.isChecked);
    if (on != null && now == on) return 'already';
    final r = top.rect;
    final p = AsstPointer.I;
    if (p.visible && !await p.pressAt(r)) return null;
    if (d.hasAction(SemanticsAction.tap)) {
      top.owner.performAction(top.id, SemanticsAction.tap);
    } else {
      await tapAt(r.center);
    }
    return 'done';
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
    AsstStage.I.selfTap = true;
    try {
      b.handlePointerEvent(PointerDownEvent(pointer: id, position: at, kind: PointerDeviceKind.touch));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      b.handlePointerEvent(PointerUpEvent(pointer: id, position: at, kind: PointerDeviceKind.touch));
    } finally {
      AsstStage.I.selfTap = false;
    }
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

/// Read-only view over [AsstTarget._all]: `_live[id]` is the copy you can see.
class _LiveView {
  _AsstTargetState? operator [](String id) => AsstTarget._pick(id);
  Iterable<String> get keys => AsstTarget._all.keys;
}
