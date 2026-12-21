import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'companion.dart';

/// AS1 (21-12): «stage» mode — while the assistant is on, the app eases back a little
/// (rounded, a coloured halo round it) like a stage the assistant works on. Each step the
/// pointer does: a quick smooth zoom toward that spot, the press, and straight back.
/// Your own touch brings the screen back to normal at once; 1.5 s without a touch and it
/// eases back again. Off with «کاهش حرکت» and while the keyboard is open.
class AsstStage extends ChangeNotifier {
  AsstStage._();
  static final I = AsstStage._();

  bool _touched = false;
  Timer? _idle;
  Offset? zoomAt; // global point, while a step zooms toward it
  Timer? _zoomTimer;

  bool get calm => WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;

  /// Back (staged) now: the assistant is on and you aren't touching the screen.
  bool get staged => (Platform.isAndroid || Platform.isIOS) && Companion.I.on && !_touched && !calm;

  /// The assistant's own synthetic tap is going on (not your finger).
  bool selfTap = false;

  /// Your finger touched the screen (not the assistant's own taps).
  void touched() {
    if (!Companion.I.on || selfTap) return;
    final was = staged;
    _touched = true;
    _idle?.cancel();
    _idle = Timer(const Duration(milliseconds: 1500), () {
      _touched = false;
      if (Companion.I.on && !calm) HapticFeedback.lightImpact();
      notifyListeners();
    });
    if (was) notifyListeners();
  }

  /// The pointer reached [at] and is about to press: zoom toward it, then back.
  Future<void> zoom(Offset at) async {
    if (!staged) return;
    zoomAt = at;
    HapticFeedback.selectionClick();
    notifyListeners();
    _zoomTimer?.cancel();
    _zoomTimer = Timer(const Duration(milliseconds: 560), () {
      zoomAt = null;
      notifyListeners();
    });
    // the press happens once the zoom has arrived
    await Future<void>.delayed(const Duration(milliseconds: 360));
  }

  bool _wasOn = false;

  /// The assistant turned on/off (called by the view on every change).
  void _sync() {
    final on = Companion.I.on;
    if (on != _wasOn) {
      _wasOn = on;
      _touched = false;
      if (on && !calm) HapticFeedback.mediumImpact();
    }
  }
}

/// Wraps the app's screens: plays the stage's moves (from wherever the screen is now, so
/// a new move never jumps).
class AsstStageView extends StatefulWidget {
  const AsstStageView({super.key, required this.child});
  final Widget child;

  @override
  State<AsstStageView> createState() => _AsstStageViewState();
}

class _AsstStageViewState extends State<AsstStageView> with TickerProviderStateMixin, WidgetsBindingObserver {
  // current and target: scale, dx, dy (around the screen's centre)
  double _s = 1, _dx = 0, _dy = 0;
  double _fs = 1, _fdx = 0, _fdy = 0;
  double _ts = 1, _tdx = 0, _tdy = 0;
  bool _spring = true;
  late final AnimationController _c = AnimationController(vsync: this)..addListener(_tick);
  late final AnimationController _halo = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  double _glow = 0;

  static const _back = 0.9;
  static const _zoom = 1.14;

  @override
  void initState() {
    super.initState();
    Companion.I.addListener(_update);
    AsstStage.I.addListener(_update);
    WidgetsBinding.instance.addObserver(this);
  }

  // the keyboard opened/closed: no stage while typing
  @override
  void didChangeMetrics() => WidgetsBinding.instance.addPostFrameCallback((_) => _update());

  @override
  void dispose() {
    Companion.I.removeListener(_update);
    AsstStage.I.removeListener(_update);
    WidgetsBinding.instance.removeObserver(this);
    _c.dispose();
    _halo.dispose();
    super.dispose();
  }

  void _tick() {
    final p = _c.value;
    // zooms: easeOutCubic (smooth, quick, no overshoot); the stage move: a soft spring
    final e = _spring ? 1 + 2.2 * math.pow(p - 1, 3) + 1.2 * math.pow(p - 1, 2) : 1 - math.pow(1 - p, 3).toDouble();
    setState(() {
      _s = _fs + (_ts - _fs) * e;
      _dx = _fdx + (_tdx - _fdx) * e;
      _dy = _fdy + (_tdy - _fdy) * e;
    });
  }

  void _update() {
    if (!mounted) return;
    AsstStage.I._sync();
    final st = AsstStage.I;
    final kb = MediaQuery.viewInsetsOf(context).bottom > 0;
    final staged = st.staged && !kb;
    var ts = staged ? _back : 1.0, tdx = 0.0, tdy = 0.0;
    final z = st.zoomAt;
    if (z != null && staged) {
      // keep the spot where it is on screen while zooming toward it
      final size = MediaQuery.sizeOf(context);
      final c = Offset(size.width / 2, size.height / 2);
      final p = c + (z - c - Offset(_dx, _dy)) / _s; // the spot in the unscaled screen
      tdx = (p.dx - c.dx) * (_back - _zoom);
      tdy = (p.dy - c.dy) * (_back - _zoom);
      ts = _zoom;
    }
    final glow = Companion.I.on && !st.calm ? 1.0 : 0.0;
    final glowChanged = glow != _glow;
    if (glowChanged) {
      _glow = glow;
      glow > 0 ? _halo.repeat() : _halo.stop();
    }
    if (ts == _ts && tdx == _tdx && tdy == _tdy) {
      // Companion also ticks with the voice level: rebuild only when something changed
      if (glowChanged) setState(() {});
      return;
    }
    _fs = _s;
    _fdx = _dx;
    _fdy = _dy;
    _ts = ts;
    _tdx = tdx;
    _tdy = tdy;
    final zoomMove = z != null || (_fs > 1.0 && ts == _back);
    _spring = !zoomMove;
    _c.duration = Duration(milliseconds: zoomMove ? (z != null ? 360 : 420) : 620);
    _c.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final r = ((1 - _s).abs() / (1 - _back)).clamp(0.0, 1.0) * 40;
    final staged = _s < 0.999 || _s > 1.001;
    Widget content = widget.child;
    if (staged) {
      content = ClipRRect(borderRadius: BorderRadius.circular(r), child: content);
    }
    return ColoredBox(
      color: staged ? const Color(0xFF0F0D18) : Colors.transparent,
      child: Stack(fit: StackFit.expand, children: [
        Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..translateByDouble(_dx, _dy, 0, 1)
            ..scaleByDouble(_s, _s, 1, 1),
          child: content,
        ),
        // the halo round the screen while the assistant is on
        if (_glow > 0)
          IgnorePointer(
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..translateByDouble(_dx, _dy, 0, 1)
                ..scaleByDouble(_s, _s, 1, 1),
              child: AnimatedBuilder(
                animation: _halo,
                builder: (_, __) {
                  final t = _halo.value;
                  const cols = [Color(0xFF7E68FF), Color(0xFFFF78C8), Color(0xFF6EAAFF), Color(0xFF7E68FF)];
                  final i = (t * 3).floor().clamp(0, 2);
                  final c = Color.lerp(cols[i], cols[i + 1], t * 3 - i)!;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(r),
                      border: Border.all(color: c.withAlpha(150), width: 2),
                      boxShadow: [BoxShadow(color: c.withAlpha(staged ? 110 : 70), blurRadius: 24, spreadRadius: staged ? 2 : -6)],
                    ),
                  );
                },
              ),
            ),
          ),
      ]),
    );
  }
}
