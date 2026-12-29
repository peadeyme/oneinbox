import 'prefs.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../screens/splash_screen.dart' show InzoLogoPainter, InzoBrand;
import 'brain.dart';
import 'companion.dart';
import 'jobs.dart' show PlanRun;
import 'pointer_motion.dart';

/// E2 (24-12): the four states you know at a glance: it listens (purple), thinks (dots going
/// round), does something (blue, with how much of it is done), or waits for your yes (green, «؟»).
enum AsstMood {
  off,
  listening,
  thinking,
  doing,
  waiting;

  static AsstMood now() {
    final c = Companion.I;
    if (c.card?.asks ?? false) return waiting;
    if (c.phase == CompanionPhase.thinking) return thinking;
    if (PlanRun.I.value != null || c.job != null || AsstPointer.I.busy) return doing;
    return c.on ? listening : off;
  }

  /// How much of the work is done (null = one thing, no parts).
  static double? progress() {
    final p = PlanRun.I.value;
    if (p != null && p.steps.isNotEmpty) return p.done / p.steps.length;
    final j = Companion.I.job;
    return j != null && j.steps.isNotEmpty ? j.done / j.steps.length : null;
  }

  String label(bool fa) => switch (this) {
        off => '',
        listening => fa ? 'گوش می‌دم' : 'Listening',
        thinking => fa ? 'فکر می‌کنم' : 'Thinking',
        doing => fa ? 'دارم انجام می‌دم' : 'On it',
        waiting => fa ? 'منتظر «آره»ی تو' : 'Waiting for your yes',
      };

  Color get ink => switch (this) {
        doing => const Color(0xFF2F6FED),
        waiting => const Color(0xFF1E7A4E),
        _ => const Color(0xFF6E56F0),
      };
}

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

  /// The place kept for the pointer [id], if it's on the page showing (also right under the
  /// phone's clock, where [rectOf] doesn't look).
  static Rect? restRect(String id) {
    final st = _pick(id);
    if (st == null || !_seen(st)) return null;
    final box = st.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.width < 20) return null;
    return box.localToGlobal(Offset.zero) & box.size;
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
    if (_live[id] == null) await _far(id);
    final st = _live[id];
    if (st == null || !st.mounted) return;
    try {
      await Scrollable.ensureVisible(st.context, alignment: 0.45, duration: const Duration(milliseconds: 420), curve: Curves.easeInOutCubic);
    } catch (_) {}
  }

  /// E1 (24-12): a row far down a lazy list isn't built yet. The list says its order ([AsstRows]),
  /// so it's scrolled to where the row should be, step by step, until the row is there.
  static Future<void> _far(String id) async {
    final rows = _AsstRowsState._for(id);
    if (rows == null) return;
    final prefix = rows.widget.prefix;
    final ids = rows.widget.ids();
    final want = ids.indexOf(id.substring(prefix.length));
    if (want < 0) return;
    for (var n = 0; n < 6 && _live[id] == null; n++) {
      // the rows that are built now, with their place in the list
      final seen = <(int, Rect, _AsstTargetState)>[];
      for (final k in _live.keys.where((k) => k.startsWith(prefix)).toList()) {
        final st = _pick(k), i = ids.indexOf(k.substring(prefix.length));
        if (st == null || i < 0 || !_seen(st)) continue;
        final box = st.context.findRenderObject();
        if (box is RenderBox && box.attached && box.hasSize) seen.add((i, box.localToGlobal(Offset.zero) & box.size, st));
      }
      if (seen.isEmpty) return;
      seen.sort((a, b) => a.$1.compareTo(b.$1));
      final a = seen.first, b = seen.last;
      final each = a.$1 == b.$1 ? a.$2.height : (b.$2.top - a.$2.top) / (b.$1 - a.$1);
      final pos = Scrollable.maybeOf(a.$3.context, axis: Axis.vertical)?.position;
      if (pos == null || !pos.hasContentDimensions || each <= 0) return;
      final near = want < a.$1 ? a : b;
      final to = (pos.pixels + (want - near.$1) * each).clamp(pos.minScrollExtent, pos.maxScrollExtent).toDouble();
      if ((to - pos.pixels).abs() < 1) return;
      if (AsstPointer.calmMotion) {
        pos.jumpTo(to);
      } else {
        await pos.animateTo(to, duration: const Duration(milliseconds: 380), curve: Curves.easeInOutCubic);
      }
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  /// Lights a row for a moment, so you see which one it picked.
  static void flash(String id) => _live[id]?._flash();

  /// E9 (24-12): the row or button itself goes in a little when the pointer presses it.
  static void sink(String id) => _live[id]?._sink();

  /// A ✓ on the row for a moment (several chats at once: you see which ones are done).
  static void tick(String id) => _live[id]?._tick();

  /// The corner radius it's really drawn with, for the outline (null: not known).
  static double? radiusOf(String id) {
    final ro = _pick(id)?.context.findRenderObject();
    return ro is RenderBox && ro.attached && ro.hasSize ? AsstShape.of(ro) : null;
  }

  @override
  State<AsstTarget> createState() => _AsstTargetState();
}

class _AsstTargetState extends State<AsstTarget> {
  bool _lit = false, _in = false, _ok = false;

  void _for(int ms, void Function(bool on) f) {
    if (!mounted) return;
    setState(() => f(true));
    Future<void>.delayed(Duration(milliseconds: ms), () {
      if (mounted) setState(() => f(false));
    });
  }

  void _flash() => _for(650, (v) => _lit = v);
  void _sink() => _for(130, (v) => _in = v);
  void _tick() => _for(2600, (v) => _ok = v);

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
  Widget build(BuildContext context) {
    final body = AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      foregroundDecoration: BoxDecoration(color: _lit ? const Color(0x267C69F0) : const Color(0x007C69F0), borderRadius: BorderRadius.circular(14)),
      child: AnimatedScale(
        scale: _in ? 0.975 : 1,
        duration: Duration(milliseconds: AsstPointer.calmMotion ? 0 : 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
    // (always the same tree, so nothing inside loses its state when the ✓ comes and goes)
    return Stack(fit: StackFit.passthrough, clipBehavior: Clip.none, children: [
      body,
      Positioned(
        right: 14,
        bottom: 9,
        child: IgnorePointer(
          child: AnimatedScale(
            scale: _ok ? 1 : 0.3,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: _ok ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF1E7A4E)),
                child: const ExcludeSemantics(child: Icon(Icons.check_rounded, size: 15, color: Colors.white)),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// E9 (24-12): the corner radius a control is really drawn with, read from what draws it, so the
/// outline has its shape (a pill gets a pill, a card a card).
class AsstShape {
  static double? of(RenderBox box) {
    final size = box.size;
    double? found;
    bool same(RenderBox b) => (b.size.width - size.width).abs() < 5 && (b.size.height - size.height).abs() < 5;
    double? corner(BorderRadiusGeometry? r, Size s) => r?.resolve(TextDirection.ltr).topLeft.x.clamp(0.0, s.shortestSide / 2).toDouble();
    double? shape(ShapeBorder? b, Size s) => switch (b) {
          RoundedRectangleBorder x => corner(x.borderRadius, s),
          RoundedSuperellipseBorder x => corner(x.borderRadius, s),
          ContinuousRectangleBorder x => corner(x.borderRadius, s),
          StadiumBorder _ => s.shortestSide / 2,
          CircleBorder _ => s.shortestSide / 2,
          _ => null,
        };
    void walk(RenderObject o, int depth) {
      if (found != null || depth > 14) return;
      if (o is RenderBox && o.hasSize && !same(o)) return; // smaller: a part of it, not its shape
      double? v;
      if (o is RenderDecoratedBox) {
        final d = o.decoration;
        if (d is BoxDecoration && (d.color != null || d.gradient != null || d.border != null)) v = d.shape == BoxShape.circle ? o.size.shortestSide / 2 : corner(d.borderRadius, o.size);
        if (d is ShapeDecoration) v = shape(d.shape, o.size);
      } else if (o is RenderClipRRect) {
        v = corner(o.borderRadius, o.size);
      } else if (o is RenderClipOval) {
        v = o.size.shortestSide / 2;
      }
      if (v != null && v > 0) {
        found = v;
        return;
      }
      o.visitChildren((c) => walk(c, depth + 1));
    }

    try {
      walk(box, 0);
    } catch (_) {}
    return found;
  }

  /// The same for what's under [at] (pressed by its label), if it fills [r].
  static double? at(Offset at, Rect r) {
    for (final b in _under(at, r)) {
      final v = of(b);
      if (v != null) return v;
    }
    return null;
  }

  /// What's drawn at [at] and fills [r]: found once, its place is then read from it every frame.
  static RenderBox? boxAt(Offset at, Rect r) => _under(at, r).firstOrNull;

  static List<RenderBox> _under(Offset at, Rect r) {
    final out = <RenderBox>[];
    try {
      final view = RendererBinding.instance.renderViews.first.flutterView;
      final res = HitTestResult();
      RendererBinding.instance.hitTestInView(res, at, view.viewId);
      for (final e in res.path) {
        final t = e.target;
        if (t is! RenderBox || !t.attached || !t.hasSize) continue;
        if ((t.size.width - r.width).abs() > 5 || (t.size.height - r.height).abs() > 5) continue;
        out.add(t);
      }
    } catch (_) {}
    return out;
  }

  /// When it isn't known: round for small square buttons, a card's corners otherwise.
  static double guess(Rect r) => r.width < 64 && (r.width - r.height).abs() < 10 ? r.shortestSide / 2 : math.min(14, r.shortestSide / 2);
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

  bool pressing = false;
  /// When it last pressed (the squish plays out over ~0.26 s, 16-12).
  DateTime pressedAt = DateTime(2000);

  /// A green ✓ for a moment after it did something.
  bool done = false;
  DateTime doneAt = DateTime(2000);
  Timer? _doneT;

  /// A step is under way (your own tap now cancels it).
  bool _moving = false;
  bool _cancelled = false;

  /// P4 (23-12): which movement is the current one. A new one (or «بسه») ends the one before it,
  /// so two never pull the pointer about, and the older one never presses.
  int _mv = 0;

  /// The last movement ended without getting there (the thing moved away): nothing was pressed.
  bool missed = false;

  /// E9 (24-12): switched off: it's still drawn while it goes back into the logo.
  bool leaving = false;
  Timer? _leaveT;
  DateTime leftAt = DateTime(2000);
  bool get drawn => visible || leaving;

  /// «۲ از ۳» beside it while it goes through several.
  (int, int)? count;

  /// Its outline's corner radius (the control's own).
  double radius = 14;

  /// P1 (23-12): «بسه», or a tap on the pointer: the step under way ends here and presses nothing.
  void cancel() {
    _mv++;
    _cancelled = true;
    _moving = false;
    highlight = null;
    count = null;
    if (visible) target = pos;
    // it hadn't set off yet: still at its own place
    if (visible && (pos - home).distance < 30) {
      resting = true;
      target = home;
    }
    notifyListeners();
  }

  /// Room the bottom bar takes (the pointer rests just above its right end).
  static const barSpace = 104.0;

  /// The keyboard's height now (the layer keeps it current).
  double keyboard = 0;

  /// Resting: beside the bottom bar (over no content), always above the keyboard.
  bool resting = true;

  /// Where it rests (22-12, F11): only in a place kept for it — the logo on the chat list, its
  /// own spot in a chat's header — never over a button, a text or the message box.
  Offset get home => _kept?.center ?? dock;

  /// 29-12: while it sits on the chat list's logo only one of the two is drawn: this one. The real
  /// logo under it stays unseen, so nothing shows double; the moment it leaves, the real one is there.
  static final onLogo = ValueNotifier<bool>(false);
  static bool get _homeLogo => AsstTarget.restRect('hdr:asst') == null && _kept != null;

  static Rect? get _kept => AsstTarget.restRect('hdr:asst') ?? (Companion.I.homeTab == 0 && Companion.chatId == null ? AsstTarget.restRect('home:logo') : null);

  /// It has no place of its own on this page: a small whole circle inside the screen (24-12; it
  /// used to sit half outside the edge). Where you dragged it, or the emptiest place at the side.
  bool get docked => _kept == null;
  Offset get dock {
    final low = _screen.height - (keyboard > 0 ? keyboard + 40 : barSpace + 30);
    final y = AsstPrefs.dockY == null ? (_free ?? low) : AsstPrefs.dockY! * _screen.height;
    return Offset(AsstPrefs.dockLeft ? 38 : _screen.width - 38, y.clamp(110.0, math.max(110.0, low)).toDouble());
  }

  double? _free;

  /// Looks for the emptiest place along the side, from the bottom up (called when a page settles).
  void findFree() {
    _free = null;
    if (!visible || !docked || AsstPrefs.dockY != null) return;
    final low = _screen.height - (keyboard > 0 ? keyboard + 40 : barSpace + 30);
    var best = double.infinity;
    for (var i = 0; i < 5; i++) {
      final y = low - i * 74;
      if (y < 160) break;
      final o = AsstScreen.covered(Rect.fromCenter(center: Offset(_screen.width - 38, y), width: 50, height: 50)) + i * 40;
      if (o < best - 1) {
        best = o;
        _free = y;
      }
    }
  }

  /// You moved it: it stays there on every page without a place of its own.
  void dragTo(Offset at) {
    AsstPrefs.dockLeft = at.dx < _screen.width / 2;
    AsstPrefs.dockY = (at.dy / math.max(1, _screen.height)).clamp(0.1, 0.9).toDouble();
    unawaited(AsstPrefs.save());
    target = home;
    notifyListeners();
  }

  /// What it's about to press, outlined a moment before it goes (v2).
  Rect? highlight;

  /// The start effect (24-12): one short wave out of the logo. (Not a light over the whole screen.)
  int sweeps = 0;
  DateTime bornAt = DateTime(2000);

  /// Turns on: the logo itself wakes up. On a page without the logo it grows out of [from] (the
  /// bar you held) and goes to its place.
  void show(Size screen, {Offset? from}) {
    _screen = screen;
    if (visible) return;
    _leaveT?.cancel();
    leaving = false;
    visible = true;
    pos = _kept != null || from == null ? home : from;
    resting = true;
    target = home;
    bornAt = DateTime.now();
    sweeps++;
    // a pleasant double tap you feel, then the wave
    AsstPrefs.bump();
    Future<void>.delayed(const Duration(milliseconds: 110), AsstPrefs.tick);
    notifyListeners();
  }

  void setScreen(Size s, double kb) {
    if (s == _screen && kb == keyboard) return;
    _screen = s;
    keyboard = kb;
    if (resting && visible) target = home;
  }

  /// Turns off: it goes back into the logo from wherever it is, the wave closes, gone.
  void hide() {
    if (!visible) return;
    final back = home;
    visible = false;
    pressing = false;
    done = false;
    highlight = null;
    count = null;
    _mv++;
    _moving = false;
    _cancelled = true;
    if (!calmMotion) {
      leaving = true;
      resting = true;
      target = back;
      leftAt = DateTime.now();
      _leaveT?.cancel();
      _leaveT = Timer(const Duration(milliseconds: 1050), () {
        leaving = false;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void ok() {
    if (!visible) return;
    done = true;
    doneAt = DateTime.now();
    _doneT?.cancel();
    _doneT = Timer(const Duration(milliseconds: 1500), () {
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
        findFree();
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
  bool get touchedNow => DateTime.now().difference(stoppedByTouchAt).inMilliseconds < 1500;

  /// A tap on it: a step under way stops; otherwise it turns off (with «برگردون»).
  void tapped() {
    AsstPrefs.tick();
    final c = Companion.I;
    if (_moving || c.job != null || c.phase == CompanionPhase.thinking) {
      c.stopAll();
      return;
    }
    c.askOff();
  }

  /// Glides to [id] (the list scrolls to it first) and presses it.
  /// False: you touched the screen meanwhile (don't do that step), or it isn't there.
  Future<bool> tap(String id, {Duration? wait}) async {
    if (!visible) return true;
    missed = false;
    final from = _mv;
    var r = AsstTarget.rectOf(id);
    if (r == null) {
      await AsstTarget.reveal(id);
      r = AsstTarget.rectOf(id);
    }
    if (r == null && wait != null) {
      await Future<void>.delayed(wait);
      r = AsstTarget.rectOf(id);
    }
    if (from != _mv) return false; // «بسه» while the list was scrolling
    if (r == null) return true; // not on screen: do the step without the glide
    // you see where it's going first, then it goes
    radius = AsstTarget.radiusOf(id) ?? AsstShape.guess(r);
    highlight = r;
    _arrow();
    final me = ++_mv;
    await Future<void>.delayed(const Duration(milliseconds: 130));
    if (me != _mv) return false; // stopped meanwhile
    // follows the control while it's still moving (a list settling, a tab sliding)
    return _to(() => spot(AsstTarget.rectOf(id, onScreen: false) ?? r!), sink: () => AsstTarget.sink(id));
  }

  /// Where the tip stands on something it presses: beside the text of a wide row, not on it.
  static Offset spot(Rect r) => r.width > 200 && r.height < 130 ? Offset(r.left + r.width * 0.74, r.top + r.height * 0.64) : r.center;

  /// Glides to what's on screen with this label and taps it for real (like your finger).
  /// False: not found, or you touched the screen meanwhile.
  Future<bool> press(String label) async {
    if (!visible) return false;
    final r = AsstScreen.find(label);
    if (r == null) return false;
    missed = false;
    // beside the words of a wide row, unless another button is there
    final beside = AsstScreen.onlyThisAt(label, spot(r));
    final on = beside ? spot(r) : r.center;
    radius = AsstShape.at(on, r) ?? AsstShape.guess(r);
    final box = AsstShape.boxAt(on, r);
    highlight = r;
    _arrow();
    final me = ++_mv;
    await Future<void>.delayed(const Duration(milliseconds: 130));
    if (me != _mv) return false;
    // found once; from here only its place is read (looking for it again every few milliseconds
    // made the movement stumble)
    var last = r, looked = DateTime.now();
    final ok = await _to(() {
      if (box != null && box.attached && box.hasSize) {
        last = box.localToGlobal(Offset.zero) & box.size;
      } else if (DateTime.now().difference(looked).inMilliseconds > 250) {
        looked = DateTime.now();
        last = AsstScreen.find(label) ?? last;
      }
      return beside ? spot(last) : last.center;
    });
    if (ok) await AsstScreen.tapAt(target);
    return ok;
  }

  /// Where the tip is pressing: under it, so its own touch area isn't in the way.
  bool get busy => _moving || pressing;

  static bool get calmMotion => WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;

  /// E9 (24-12): several chats: one pointer, row by row, «۲ از ۳», a ✓ on each. (It used to split
  /// into coloured helpers, and you couldn't tell which one was done.)
  Future<void> rows(List<String> ids) async {
    if (!visible || ids.isEmpty) return;
    final list = [for (final id in ids) if (AsstTarget.rectOf(id) != null) id].take(6).toList();
    if (list.isEmpty) return;
    for (var i = 0; i < list.length; i++) {
      count = (i + 1, list.length);
      notifyListeners();
      final r = AsstTarget.rectOf(list[i]);
      if (r == null) continue;
      if (!await _to(() => spot(AsstTarget.rectOf(list[i], onScreen: false) ?? r), sink: () => AsstTarget.sink(list[i]))) break;
      AsstTarget.tick(list[i]);
      await Future<void>.delayed(const Duration(milliseconds: 90));
    }
    count = null;
    notifyListeners();
    rest();
  }

  /// One thing at a time: first it becomes the arrow where it is, then it goes.
  void _arrow() {
    resting = false;
    target = pos;
    notifyListeners();
  }

  /// Outlines [r], glides there and shows a press (the caller does the real tap).
  Future<bool> pressAt(Rect r) async {
    radius = AsstShape.at(r.center, r) ?? AsstShape.guess(r);
    highlight = r;
    _arrow();
    missed = false;
    final me = ++_mv;
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (me != _mv) return false;
    return _to(() => r.center);
  }

  /// R9 (16-12): leans toward a row while you're still talking (no outline, no press).
  /// The finished sentence takes over; a wrong guess just goes back with [rest].
  bool lean(String id) {
    if (!visible || _moving) return false;
    final r = AsstTarget.rectOf(id);
    if (r == null) return false;
    resting = false;
    target = spot(r);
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
    radius = AsstTarget.radiusOf(id) ?? AsstShape.guess(r);
    highlight = r;
    notifyListeners();
    return _to(() => spot(AsstTarget.rectOf(id, onScreen: false) ?? r!), press: false);
  }

  /// «کدوم؟» (R7): pauses on each choice's row for a moment, the row lit, then back home.
  Future<void> tour(List<String> ids) async {
    if (!visible || calmMotion) return;
    for (final id in ids.take(4)) {
      final r = AsstTarget.rectOf(id);
      if (r == null) continue;
      AsstTarget.flash(id);
      radius = AsstTarget.radiusOf(id) ?? AsstShape.guess(r);
      highlight = r;
      notifyListeners();
      if (!await _to(() => spot(AsstTarget.rectOf(id, onScreen: false) ?? r), press: false)) break;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    highlight = null;
    notifyListeners();
    rest();
  }

  Future<bool> _to(Offset Function() where, {bool press = true, VoidCallback? sink}) async {
    final me = ++_mv;
    _moving = true;
    _cancelled = false;
    // straight from its place (no outline first): the arrow first, then it goes
    if (resting && !calmMotion) {
      _arrow();
      await Future<void>.delayed(const Duration(milliseconds: 130));
      if (me != _mv) return false;
    }
    resting = false;
    target = where();
    notifyListeners();
    // the spring follows the live position; press once the tip is on it
    final t0 = DateTime.now();
    var there = false;
    while (DateTime.now().difference(t0).inMilliseconds < 2600) {
      await Future<void>.delayed(const Duration(milliseconds: 8));
      if (me != _mv || _cancelled || !visible) break;
      final d = where();
      if ((d - target).distance > 0.5) target = d;
      // close enough to press (no waiting for the last pixels)
      if ((pos - target).distance < 2.5) {
        there = true;
        break;
      }
    }
    // a newer movement (or «بسه») took over: it looks after the pointer now
    if (me != _mv) return false;
    final stopped = _cancelled || !visible;
    // P2 (23-12): it used to jump there and press after 1.2 s; not there = nothing is pressed
    final go = !stopped && there;
    missed = !stopped && !there;
    if (press || !go) {
      highlight = null;
    } else {
      // P6: only pointing: the outline goes by itself after a moment
      final h = highlight;
      Timer(const Duration(milliseconds: 1200), () {
        if (highlight == h) {
          highlight = null;
          notifyListeners();
        }
      });
    }
    if (go && press) {
      pressing = true;
      pressedAt = DateTime.now();
      sink?.call();
      AsstPrefs.tick();
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 85));
      pressing = false;
      notifyListeners();
    }
    if (me != _mv) return false;
    _moving = false;
    _cancelled = false;
    return go;
  }

  /// Small taps you feel while it writes (like typing).
  static void typeTick() => AsstPrefs.tick();
}

/// Draws the pointer above every screen (put once, over the navigator).
class AsstPointerLayer extends StatefulWidget {
  const AsstPointerLayer({super.key});

  @override
  State<AsstPointerLayer> createState() => _AsstPointerLayerState();
}

class _AsstPointerLayerState extends State<AsstPointerLayer> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_frame);
  Timer? _look;
  Duration _last = Duration.zero;
  double _t = 0;

  @override
  void initState() {
    super.initState();
    AsstPointer.I.addListener(_changed);
    Companion.I.addListener(_changed);
    PlanRun.I.addListener(_changed);
    _changed();
  }

  AsstMood _mood = AsstMood.off;
  bool _says = false;
  Timer? _saysT;

  /// The state's name, beside the pointer for a moment when it changes (quick answers don't flash it).
  void _moodCheck() {
    final m = AsstMood.now();
    if (m == _mood) return;
    _mood = m;
    _saysT?.cancel();
    _says = false;
    if (m == AsstMood.off) return;
    _saysT = Timer(Duration(milliseconds: m == AsstMood.waiting || m == AsstMood.listening ? 60 : 380), () {
      if (!mounted || _mood != m) return;
      setState(() => _says = true);
      _saysT = Timer(Duration(milliseconds: m == AsstMood.listening ? 1500 : 3500), () {
        if (mounted) setState(() => _says = false);
      });
    });
  }

  // 26-12: one calm way of moving (PointerMotion): it keeps its speed when the goal changes. And it
  // only redraws while something moves (it used to redraw sixty times a second
  // all the time it was on: battery and heat).
  final _move = PointerMotion();
  double _tilt = 0;

  /// L1: 1 = the Inzo logo (resting at its home), 0 = the arrow (working); one turns into the other.
  double _logo = 1;

  /// Your voice in the ring: up softly, down slowly, nothing for small noise or while it works.
  final _voice = SoftValue(0.12, 0.4);
  /// The ring itself, the three dots and its round place come and go softly.
  final _ear = SoftValue(0.14, 0.12);
  final _think = SoftValue(0.12, 0.14);
  final _dock = SoftValue(0.12, 0.12);
  final _spin = SoftSpin();
  bool _fresh = true;
  DateTime _follow = DateTime(2000);

  DateTime _heardAt = DateTime(2000);

  void _cover(bool on) {
    if (AsstPointer.onLogo.value != on) WidgetsBinding.instance.addPostFrameCallback((_) => AsstPointer.onLogo.value = on && mounted);
  }

  bool get _thinking => Companion.I.phase == CompanionPhase.thinking;
  bool get _listening => Companion.I.phase == CompanionPhase.listening || Companion.I.phase == CompanionPhase.hearing;

  static int _since(DateTime t) => DateTime.now().difference(t).inMilliseconds;

  void _changed() {
    final p = AsstPointer.I;
    _moodCheck();
    if (!p.drawn) {
      if (_ticker.isActive) _ticker.stop();
      _look?.cancel();
      _look = null;
      _logo = 1;
      _spin.angle = 0;
      _fresh = true;
      _voice.value = _ear.value = _think.value = _dock.value = 0;
      _cover(false);
      if (mounted) setState(() {});
      return;
    }
    // a page opening or closing moves its place: follow it for a moment, then look now and then
    _follow = DateTime.now().add(const Duration(milliseconds: 700));
    _look ??= Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (p.visible && p.resting && (p.target - p.home).distance > 1) _wake();
    });
    _wake();
  }

  void _wake() {
    if (!mounted) return;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _move.place(AsstPointer.I.pos);
      if (_fresh) _dock.value = AsstPointer.I.docked ? 1 : 0;
      _fresh = false;
      _ticker.start();
    }
    setState(() {});
  }

  void _frame(Duration now) {
    final dt = _last == Duration.zero ? 1 / 60 : ((now - _last).inMicroseconds / 1e6).clamp(0.0, 1 / 20).toDouble();
    _last = now;
    _t += dt;
    final p = AsstPointer.I;
    if (p.resting && p.visible && DateTime.now().isBefore(_follow)) {
      final home = p.home, by = (home - p.target).distance;
      // sitting in its place and the place moved a little (the title beside it changed): it's part of
      // the page, it moves with it at once instead of trailing after
      if (by > 0 && by < 60 && _logo == 1 && !p.docked && (p.pos - p.target).distance < 1) {
        p.pos = home;
        _move.place(home);
      }
      p.target = home;
    }
    if (AsstPointer.calmMotion) {
      _move.place(p.target);
    } else {
      // it was put somewhere (dragged, turned on)
      if ((p.pos - _move.pos).distance > 0.01) _move.place(p.pos);
      _move.step(p.target, dt, const [10.5, 15.5, 22.0][AsstPrefs.speed]);
    }
    p.pos = _move.pos;
    // leans a little toward where it goes
    _tilt += ((_move.still ? 0.0 : (_move.vx / 1600).clamp(-0.18, 0.18)) - _tilt) * (1 - math.exp(-dt / 0.09));
    if (_tilt.abs() < 0.002) _tilt = 0;
    // logo at home, arrow the moment it has work
    final atHome = p.resting && !p.pressing && (p.pos - p.target).distance < 60;
    final want = atHome ? 1.0 : 0.0;
    _logo = AsstPointer.calmMotion ? want : (_logo + (want > _logo ? 1 : -1) * dt / 0.24).clamp(0.0, 1.0).toDouble();
    if ((_logo - want).abs() < 0.03) _logo = want;
    // between two turns of listening there's a short gap: the ring doesn't blink for it
    if (_listening) _heardAt = DateTime.now();
    final hears = _listening || (Companion.I.on && !_thinking && Companion.I.phase != CompanionPhase.speaking && _since(_heardAt) < 600);
    final ear = hears && !p.leaving && !p.busy && p.resting ? 1.0 : 0.0;
    final heard = ear == 0 ? 0.0 : SoftValue.heard(Companion.I.level);
    final think = _thinking ? 1.0 : 0.0, dock = p.docked ? 1.0 : 0.0;
    _voice.step(heard, dt);
    _ear.step(ear, dt);
    _think.step(think, dt);
    _dock.step(dock, dt);
    if (AsstPointer.calmMotion) {
      _dock.value = dock;
      _ear.value = ear;
      _think.value = think;
    } else {
      _spin.step(_thinking && _logo > 0.9, dt);
    }
    _cover(p.visible && !p.leaving && AsstPointer._homeLogo && _logo == 1 && (p.pos - p.home).distance < 1.5 && _since(p.bornAt) > 640);
    // nothing moves any more: rest
    final still = hears == _listening && _move.still &&
        _tilt == 0 &&
        _logo == want &&
        _voice.value == heard &&
        _ear.value == ear &&
        _think.value == think &&
        _dock.value == dock &&
        _spin.angle == 0 &&
        !_thinking &&
        !p.leaving &&
        !p.pressing &&
        !p.done &&
        _since(p.pressedAt) > 320 &&
        _since(p.doneAt) > 1800 &&
        _since(p.bornAt) > 1000 &&
        DateTime.now().isAfter(_follow);
    if (still) _ticker.stop();
    setState(() {});
  }

  @override
  void dispose() {
    AsstPointer.I.removeListener(_changed);
    Companion.I.removeListener(_changed);
    PlanRun.I.removeListener(_changed);
    _saysT?.cancel();
    _look?.cancel();
    AsstPointer.onLogo.value = false;
    _ticker.dispose();
    super.dispose();
  }

  Rect? _hl;
  double _hlR = 14;

  @override
  Widget build(BuildContext context) {
    final p = AsstPointer.I;
    final mq = MediaQuery.of(context);
    p.setScreen(mq.size, mq.viewInsets.bottom);
    if (!p.drawn) {
      _hl = null;
      return const SizedBox.shrink();
    }
    final c = Companion.I;
    final calm = AsstPointer.calmMotion;
    final at = p.pos;
    if (p.highlight != null) {
      _hl = p.highlight;
      _hlR = p.radius;
    }
    // the wave: out of the logo when it wakes up, back into it when it goes
    final born = (_since(p.bornAt) / 760).clamp(0.0, 1.0).toDouble();
    final gone = p.leaving ? ((_since(p.leftAt) - 520) / 420).clamp(0.0, 1.0).toDouble() : 0.0;
    final (double, double)? wave = calm
        ? null
        : p.leaving
            ? (gone > 0 && gone < 1 ? (18 + 92 * (1 - Curves.easeInOutCubic.transform(gone)), 0.5 * gone) : null)
            : (born < 1 ? (18 + 140 * Curves.easeOutCubic.transform(born), 0.5 * (1 - born)) : null);
    final wakes = calm ? 1.0 : 1 + 0.2 * math.sin(math.pi * (_since(p.bornAt) / 420).clamp(0.0, 1.0));
    // a small round place of its own on pages without the logo
    final dock = _dock.value * _logo;
    final n = p.count;
    final fa = c.fa;

    return AsstOwn(child: Stack(clipBehavior: Clip.none, children: [
      if (wave != null)
        Positioned(
          left: at.dx - wave.$1,
          top: at.dy - wave.$1,
          width: wave.$1 * 2,
          height: wave.$1 * 2,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF6E56F0).withValues(alpha: 0.10 * wave.$2),
                border: Border.all(color: const Color(0xFF6E56F0).withValues(alpha: wave.$2.clamp(0.0, 1.0)), width: 2),
              ),
            ),
          ),
        ),
      // what it's about to press, outlined first in its own shape; it fades when it's done
      if (_hl != null)
        Positioned.fromRect(
          rect: _hl!.inflate(3),
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: p.highlight == null ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_hlR + 3),
                  border: Border.all(color: const Color(0xFF6E56F0), width: 2),
                  color: const Color(0x146E56F0),
                ),
              ),
            ),
          ),
        ),
      // E2: what it's doing, in a word, beside it (never takes a touch)
      if (n == null && p.docked)
        Positioned(
          top: at.dy - 16,
          left: at.dx < mq.size.width / 2 ? at.dx + 30 : null,
          right: at.dx < mq.size.width / 2 ? null : mq.size.width - at.dx + 30,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _says && _mood != AsstMood.off ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Container(
                height: 32,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: _mood.ink, borderRadius: BorderRadius.circular(16)),
                child: Text(_mood.label(fa),
                    textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                    style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white, decoration: TextDecoration.none)),
              ),
            ),
          ),
        ),
      // «۲ از ۳»
      if (n != null)
        Positioned(
          left: (at.dx - 92).clamp(8.0, math.max(8.0, mq.size.width - 90)).toDouble(),
          top: at.dy + 16,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: const Color(0xF21B1730), borderRadius: BorderRadius.circular(14)),
              child: Text(fa ? '${_fa(n.$1)} از ${_fa(n.$2)}' : '${n.$1} of ${n.$2}',
                  textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white, decoration: TextDecoration.none)),
            ),
          ),
        ),
      // the pointer itself (the only part that takes a touch)
      Positioned(
        left: at.dx - 24,
        top: at.dy - 24,
        width: 48,
        height: 48,
        // while it's moving or pressing, its own touch area steps aside (the tap goes under it)
        child: IgnorePointer(
          ignoring: p.busy || p.leaving,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: p.tapped,
            // hold-to-talk mode: listens while held
            onLongPressStart: (_) => Companion.I.pttDown(),
            onLongPressEnd: (_) => Companion.I.pttUp(),
            onPanUpdate: p.docked ? (d) => p.dragTo(d.globalPosition) : null,
            // (one steady size until its work ends: it used to grow and shrink with your voice)
            child: Transform.scale(
              scale: wakes,
              child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                  if (dock > 0.01)
                    Opacity(
                      opacity: dock.clamp(0.0, 1.0),
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2A2834) : Colors.white,
                          boxShadow: const [BoxShadow(color: Color(0x331E1450), blurRadius: 12, offset: Offset(0, 3))],
                        ),
                      ),
                    ),
                  Transform.rotate(
                    angle: (1 - _logo) * _tilt,
                    child: CustomPaint(
                      size: const Size(48, 48),
                      painter: _PointerPainter(
                        level: _voice.value,
                        ear: _ear.value,
                        think: _think.value,
                        spin: calm ? 0 : _spin.angle,
                        mood: _mood,
                        progress: AsstMood.progress(),
                        press: calm ? (p.pressing ? 1 : 0) : math.sin(math.pi * (_since(p.pressedAt) / 240).clamp(0.0, 1.0)),
                        logo: _logo,
                        turn: calm ? 0 : _t,
                        done: p.done ? (_since(p.doneAt) / 1500).clamp(0.0, 1.0).toDouble() : null,
                        dark: Theme.of(context).brightness == Brightness.dark,
                        inChat: Companion.chatId != null,
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    ]));
  }

  static String _fa(int n) => '$n'.replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);
}

/// The arrow (tip at the centre of its box, pointing up-right), the logo it turns into, and what
/// says how it's doing: one ring while it listens, three dots going round while it thinks, a ✓.
class _PointerPainter extends CustomPainter {
  _PointerPainter({this.mood = AsstMood.off, this.progress, required this.level, required this.ear, required this.think, required this.spin, required this.press, required this.logo, required this.turn, this.done, this.dark = false, this.inChat = false});

  final AsstMood mood;
  final double? progress;
  final double level, press;

  /// 0 → 1: the ring while it listens, the dots while it thinks; [spin]: how far the logo has turned.
  final double ear, think, spin;

  /// 1 = the Inzo logo (at rest), 0 = the arrow; between: the ring closes into the arrow.
  final double logo;

  /// Time, for what goes round while it thinks.
  final double turn;

  /// 0 → 1 while the ✓ is drawn and goes again.
  final double? done;
  final bool dark, inChat;

  @override
  void paint(Canvas canvas, Size size) {
    final tip = size.center(Offset.zero);
    const purple = Color(0xFF6E56F0);
    if (mood == AsstMood.waiting) {
      final ring = Paint()
        ..color = mood.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4;
      canvas.drawCircle(tip, 23, ring);
      canvas.drawCircle(tip + const Offset(17, -17), 8.5, Paint()..color = mood.ink);
      final q = TextPainter(text: const TextSpan(text: '؟', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)), textDirection: TextDirection.rtl)..layout();
      q.paint(canvas, tip + Offset(17 - q.width / 2, -17 - q.height / 2));
      q.dispose();
    } else if (mood == AsstMood.doing && progress != null) {
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.6;
      canvas.drawCircle(tip, 23, ring..color = mood.ink.withValues(alpha: 0.2));
      canvas.drawArc(Rect.fromCircle(center: tip, radius: 23), -math.pi / 2, 2 * math.pi * progress!.clamp(0.04, 1.0), false, ring..color = mood.ink);
    }
    if (ear > 0.01 && mood != AsstMood.waiting) {
      // one size: your voice makes it stronger or fainter, never bigger or smaller
      final r = 18 + 2 * ear;
      canvas.drawCircle(tip, r, Paint()..color = purple.withValues(alpha: (0.08 + 0.10 * level) * ear));
      canvas.drawCircle(
          tip,
          r,
          Paint()
            ..color = purple.withValues(alpha: (0.40 + 0.35 * level) * ear)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6);
    }
    final dots = think * (1 - logo);
    if (dots > 0.01) {
      for (var k = 0; k < 3; k++) {
        final a = turn * 4.6 + k * 2 * math.pi / 3;
        canvas.drawCircle(tip + Offset(math.cos(a), math.sin(a)) * 21, 2.7 - k * 0.4, Paint()..color = purple.withValues(alpha: (1 - k * 0.22) * dots));
      }
    }
    if (logo > 0.99) {
      canvas.save();
      canvas.translate(tip.dx, tip.dy);
      canvas.rotate(spin);
      canvas.translate(-15, -15);
      InzoLogoPainter(dark: dark, beads: const [1, 1, 1]).paint(canvas, const Size(30, 30));
      canvas.restore();
      _check(canvas, tip + const Offset(14, 13));
      return;
    }
    if (logo > 0) {
      // on its way: the ring closes onto its own start while the arrow opens out of it
      // (the beads gather into the middle with it, and a turn it was making goes on)
      final e = Curves.easeInOut.transform(logo);
      canvas.save();
      canvas.translate(tip.dx, tip.dy);
      canvas.rotate(spin);
      canvas.translate(-tip.dx, -tip.dy);
      const deg = [201.0, 219.8, 243.8], bead = [7.5, 10.5, 13.5];
      final beads = dark ? const [Color(0xFFC9C0FF), Color(0xFFA99BFF), InzoBrand.coral] : const [InzoBrand.lilac, InzoBrand.violet, InzoBrand.coral];
      for (var i = 0; i < 3; i++) {
        final a = deg[i] * math.pi / 180;
        canvas.drawCircle(tip + Offset(math.cos(a), math.sin(a)) * (9.9 * e), bead[i] * 0.15 * e, Paint()..color = beads[i]);
      }
      canvas.drawArc(
          Rect.fromCircle(center: tip, radius: 9.9 * (0.45 + 0.55 * e)),
          -math.pi / 2,
          math.pi * 1.5 * e,
          false,
          Paint()
            ..color = (dark ? const Color(0xFF9B88FF) : const Color(0xFF4F3BD8))
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 3.9 * (0.5 + 0.5 * e));
      canvas.restore();
    }
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    final b = Curves.easeOutCubic.transform(1 - logo) * (1 - 0.14 * press);
    canvas.scale(b, b);
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(.5, -.2, 1, .3, .8, .8)
      ..lineTo(-6.1, 18.9)
      ..cubicTo(-6.3, 19.5, -7.2, 19.5, -7.4, 18.9)
      ..lineTo(-10, 11.8)
      ..cubicTo(-10.1, 11.5, -10.3, 11.3, -10.6, 11.2)
      ..lineTo(-17.7, 8.6)
      ..cubicTo(-18.3, 8.4, -18.3, 7.5, -17.7, 7.3)
      ..close();
    canvas.drawShadow(path, const Color(0xFF3B2AAE), 4, true);
    canvas.drawPath(
      path,
      Paint()..shader = LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: _tones()).createShader(const Rect.fromLTWH(-18, 0, 18, 20)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    // the coral dot of the logo, kept on the arrow
    canvas.drawCircle(const Offset(-6.6, 9.2), 2.1, Paint()..color = const Color(0xFFFF7A59));
    canvas.restore();
    _check(canvas, tip + const Offset(-20, 19));
  }

  /// Comes with a small pop, its line is drawn, and it goes the same way.
  void _check(Canvas canvas, Offset c) {
    final d = done;
    if (d == null) return;
    final inn = Curves.easeOutBack.transform((d / 0.14).clamp(0.0, 1.0));
    final out = ((d - 0.88) / 0.12).clamp(0.0, 1.0);
    final k = inn * (1 - out);
    if (k <= 0.01) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(k, k);
    canvas.drawCircle(Offset.zero, 9, Paint()..color = Colors.white);
    canvas.drawCircle(Offset.zero, 7.5, Paint()..color = const Color(0xFF1E7A4E));
    final line = Path()
      ..moveTo(-3.4, .2)
      ..lineTo(-.9, 2.7)
      ..lineTo(3.6, -2.4);
    final m = line.computeMetrics().first;
    canvas.drawPath(
        m.extractPath(0, m.length * ((d - 0.06) / 0.16).clamp(0.0, 1.0)),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    canvas.restore();
  }

  List<Color> _tones() {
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

  /// What marks the assistant's own drawing over the app ([AsstOwn]).
  static const ownId = 'inzo-assistant';

  /// A tap of its own is going down: [AsstOwn] lets it through to the app.
  static bool tapping = false;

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
        final d = n.getSemanticsData();
        // F1: its own capsule, cards and pointer aren't things to press
        if (d.identifier == ownId) return;
        if (!n.isInvisible && !n.isMergedIntoParent) {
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

  /// How much of [r] lies over things you can press or read (0 = empty). Rows as wide as the
  /// page count less: a list has nothing else.
  static double covered(Rect r) {
    var sum = 0.0;
    for (final n in _nodes()) {
      if (n.label.isEmpty && !n.tap) continue;
      if (n.rect.height > 400) continue; // a whole page
      final x = n.rect.intersect(r);
      if (x.width <= 0 || x.height <= 0) continue;
      sum += x.width * x.height * (n.rect.width > 300 ? 0.25 : 1);
    }
    return sum;
  }

  /// Only the thing called [what] can be pressed at [at] (no small button of its own there).
  static bool onlyThisAt(String what, Offset at) {
    final b = best(what);
    if (b == null || !b.$3.contains(at)) return false;
    final area = b.$3.width * b.$3.height;
    return !_nodes().any((n) => n.tap && n.label != b.$1 && n.rect.contains(at) && n.rect.width * n.rect.height < area);
  }

  /// P5 (23-12): what can't be taken back, or is about money: never pressed by voice without a yes.
  static bool risky(String label) {
    final l = _norm(label);
    const words = {'حذف', 'پاک', 'خروج', 'لغو', 'انتشار', 'منتشر', 'بازپرداخت', 'delete', 'remove', 'erase', 'publish', 'refund', 'unsubscribe'};
    return l.split(' ').any(words.contains) || RegExp(r'قطع اتصال|پول نشسته|تا?یید پرداخت|پرداخت شد|خرید پکیج|sign out|log ?out|disconnect|mark(?:ed)? (?:as )?paid|buy package').hasMatch(l);
  }

  /// Everything pressable and its state in one line, to see whether a press changed anything.
  static String look() => labels(max: 80, states: true).join('|');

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
    tapping = true;
    try {
      b.handlePointerEvent(PointerDownEvent(pointer: id, position: at, kind: PointerDeviceKind.touch));
    } finally {
      tapping = false;
    }
    await Future<void>.delayed(const Duration(milliseconds: 60));
    b.handlePointerEvent(PointerUpEvent(pointer: id, position: at, kind: PointerDeviceKind.touch));
  }
}

/// Everything the assistant draws over the app: its own taps go through it, and it never
/// finds a label in here (F1: «براش فاکتور بفرست» pressed the bar that had just written it).
class AsstOwn extends StatelessWidget {
  const AsstOwn({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: AsstScreen.ownId,
        container: true,
        explicitChildNodes: true,
        child: _Through(child: child),
      );
}

class _Through extends SingleChildRenderObjectWidget {
  const _Through({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderThrough();
}

class _RenderThrough extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => !AsstScreen.tapping && super.hitTest(result, position: position);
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
/// Says the order of the rows of a long list, so the pointer can go to one that isn't built yet
/// ([AsstTarget] ids: [prefix] + the row's id).
class AsstRows extends StatefulWidget {
  const AsstRows({super.key, required this.prefix, required this.ids, required this.child});
  final String prefix;
  final List<String> Function() ids;
  final Widget child;

  @override
  State<AsstRows> createState() => _AsstRowsState();
}

class _AsstRowsState extends State<AsstRows> {
  static final _all = <_AsstRowsState>[];

  /// The list showing now that has this row.
  static _AsstRowsState? _for(String id) {
    for (final s in _all.reversed) {
      if (!s.mounted || !id.startsWith(s.widget.prefix) || !TickerMode.of(s.context)) continue;
      final route = ModalRoute.of(s.context);
      if (route != null && !route.isCurrent) continue;
      if (s.widget.ids().contains(id.substring(s.widget.prefix.length))) return s;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _all.add(this);
  }

  @override
  void dispose() {
    _all.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _LiveView {
  _AsstTargetState? operator [](String id) => AsstTarget._pick(id);
  Iterable<String> get keys => AsstTarget._all.keys;
}
