import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

import '../theme.dart' show Motion;

/// AP3 / AU11 (22-12): the app's one set of springs — everything that moves uses one of these.
class Springs {
  Springs._();

  /// Pages, sheets, cards: settles without a visible bounce.
  static const Curve soft = _SpringCurve(stiffness: 220, damping: 27);

  /// Rows, bubbles, things that follow a tap: quick, a hair of overshoot.
  static const Curve quick = _SpringCurve(stiffness: 320, damping: 27);

  /// Badges, ticks, numbers: a small pop.
  static const Curve pop = _SpringCurve(stiffness: 420, damping: 22);
}

class _SpringCurve extends Curve {
  const _SpringCurve({required this.stiffness, required this.damping});

  final double stiffness;
  final double damping;

  @override
  double transformInternal(double t) {
    // the whole spring plays in 0.62 s of its own time, squeezed into the animation's length
    final sim = SpringSimulation(SpringDescription(mass: 1, stiffness: stiffness, damping: damping), 0, 1, 0);
    const len = 0.62;
    final v = sim.x(t * len);
    // lands exactly on 1
    return v + (1 - sim.x(len)) * t;
  }
}

/// NX8 (22-12): the customer's photo grows into their page (a circle opening from the photo).
/// Going back by swipe is the usual page slide.
class RevealRoute<T> extends CupertinoPageRoute<T> {
  RevealRoute({required super.builder, required this.from});

  final Rect from;

  @override
  Duration get transitionDuration => Motion.d(460);

  @override
  Duration get reverseTransitionDuration => Motion.d(340);

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final swipe = popGestureInProgress;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, page) => ClipPath(
        clipBehavior: swipe || animation.isCompleted ? Clip.none : Clip.antiAlias,
        clipper: _Circle(from, Curves.easeInOutCubic.transform(animation.value.clamp(0.0, 1.0))),
        child: page,
      ),
      child: super.buildTransitions(context, swipe ? animation : kAlwaysCompleteAnimation, secondaryAnimation, child),
    );
  }
}

class _Circle extends CustomClipper<Path> {
  const _Circle(this.from, this.t);

  final Rect from;
  final double t;

  @override
  Path getClip(Size size) {
    final c = from.center;
    final far = [Offset.zero, Offset(size.width, 0), Offset(0, size.height), Offset(size.width, size.height)].map((p) => (p - c).distance).reduce((a, b) => a > b ? a : b);
    final r0 = from.shortestSide / 2;
    return Path()..addOval(Rect.fromCircle(center: c, radius: r0 + (far - r0) * t));
  }

  @override
  bool shouldReclip(_Circle old) => old.t != t || old.from != from;
}

/// NX6 (22-12): where the message box was when you pressed send.
class SendFly {
  SendFly._();

  static Rect? box;
  static DateTime at = DateTime(2000);

  static void from(Rect? r) {
    box = r;
    at = DateTime.now();
  }

  static bool get fresh => box != null && DateTime.now().difference(at).inMilliseconds < 700;
}

/// A bubble that leaves the message box and flies to its place; the ones above make room for it.
class FlyFromBox extends StatefulWidget {
  const FlyFromBox({super.key, required this.child});

  final Widget child;

  @override
  State<FlyFromBox> createState() => _FlyFromBoxState();
}

class _FlyFromBoxState extends State<FlyFromBox> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.d(420));
  late final _a = CurvedAnimation(parent: _c, curve: Springs.quick);
  late final _room = CurvedAnimation(parent: _c, curve: const Interval(0, 0.6, curve: Curves.easeOutCubic));
  final Rect? _box = SendFly.box;
  Offset? _delta;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final r = context.findRenderObject();
      final box = _box;
      if (r is RenderBox && r.hasSize && box != null) {
        final bottom = r.localToGlobal(Offset(0, r.size.height)).dy;
        // straight up out of the box, a little toward the sending side
        _delta = Offset(-26, (box.bottom - bottom).clamp(0.0, 160.0));
      } else {
        _delta = const Offset(0, 26);
      }
      setState(() {});
      _c.forward();
    });
  }

  @override
  void dispose() {
    _a.dispose();
    _room.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final d = _delta;
          return Align(
            alignment: Alignment.bottomCenter,
            heightFactor: d == null ? 0.01 : _room.value.clamp(0.01, 1.0),
            child: Opacity(
              opacity: d == null ? 0 : (0.35 + _c.value * 2).clamp(0.0, 1.0),
              child: Transform.translate(offset: d == null ? Offset.zero : d * (1 - _a.value), child: child),
            ),
          );
        },
      );
}

/// NX6 (22-12): the chat list's rows move to their new places when the order changes
/// (a chat you just answered climbs to the top) instead of jumping.
class RowOrder {
  final _last = <String, int>{};
  final _delta = <String, int>{};
  DateTime _at = DateTime(2000);
  int epoch = 0;

  /// Called with the rows as they'll be shown now.
  void update(List<String> ids) {
    if (_last.isNotEmpty) {
      final moved = <String, int>{};
      for (var i = 0; i < ids.length && i < 40; i++) {
        final was = _last[ids[i]];
        if (was != null && was != i) moved[ids[i]] = was - i;
      }
      // a real reorder of what was there (not a filter, a search or hundreds arriving)
      if (moved.isNotEmpty && (ids.length - _last.length).abs() <= 1) {
        epoch++;
        _at = DateTime.now();
        _delta
          ..clear()
          ..addAll(moved);
      }
    }
    _last.clear();
    for (var i = 0; i < ids.length && i < 60; i++) {
      _last[ids[i]] = i;
    }
  }

  int moveOf(String id) => DateTime.now().difference(_at).inMilliseconds < 350 ? (_delta[id] ?? 0) : 0;
}

class RowMove extends StatefulWidget {
  const RowMove({super.key, required this.order, required this.id, required this.height, required this.child});

  final RowOrder order;
  final String id;
  final double height;
  final Widget child;

  @override
  State<RowMove> createState() => _RowMoveState();
}

class _RowMoveState extends State<RowMove> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.d(420), value: 1);
  late final _a = CurvedAnimation(parent: _c, curve: Springs.quick);
  int _seen = -1;
  int _by = 0;

  void _check() {
    if (_seen == widget.order.epoch) return;
    _seen = widget.order.epoch;
    final m = widget.order.moveOf(widget.id);
    if (m == 0) return;
    _by = m;
    _c.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(RowMove old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      _seen = -1;
      _c.value = 1;
    }
    _check();
  }

  @override
  void dispose() {
    _a.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          if (_c.isCompleted) return child!;
          final v = _a.value;
          // the one that climbed comes up into the gap; the others slide one place
          final climbed = _by.abs() > 1;
          final dy = climbed ? 22.0 : _by * widget.height;
          return Transform.translate(
            offset: Offset(0, dy * (1 - v)),
            child: climbed ? Opacity(opacity: (_c.value * 1.8).clamp(0.0, 1.0), child: Transform.scale(scale: 0.965 + 0.035 * v, child: child)) : child,
          );
        },
      );
}
