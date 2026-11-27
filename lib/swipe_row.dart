import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'widgets.dart';

/// One button behind a chat row.
class SwipeAct {
  const SwipeAct({required this.icon, required this.label, required this.color, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
}

/// Telegram-style swipe on a chat row: drag to reveal [actions]; a long drag
/// runs the first one (the button at the edge). Only the drag toward the row's
/// end side is taken, so swiping to the next tab still works everywhere.
class ChatSwipe extends StatefulWidget {
  const ChatSwipe({super.key, required this.child, required this.actions, this.enabled = true});

  final Widget child;

  /// From the screen edge inward. The first one also runs on a full swipe.
  final List<SwipeAct> actions;
  final bool enabled;

  @override
  State<ChatSwipe> createState() => _ChatSwipeState();
}

class _ChatSwipeState extends State<ChatSwipe> with SingleTickerProviderStateMixin {
  static const _btnW = 76.0;

  /// Only one row stays open at a time.
  static _ChatSwipeState? _openRow;

  late final _c = AnimationController.unbounded(vsync: this);
  double _width = 360;
  bool _full = false;
  bool _rtl = false;

  double get _openW => _btnW * widget.actions.length;
  /// The full-swipe action needs a long, deliberate drag (almost across the row),
  /// so a normal swipe only reveals the buttons and nothing gets archived by accident.
  double get _fullAt => _width * 0.8;
  double get _sign => _rtl ? -1 : 1;

  @override
  void dispose() {
    if (_openRow == this) _openRow = null;
    _c.dispose();
    super.dispose();
  }

  bool _allow(double dx) => widget.enabled && widget.actions.isNotEmpty && (_c.value > 0.5 || dx * _sign > 0);

  void _start() {
    if (_openRow != null && _openRow != this) _openRow!.close();
    _c.stop();
  }

  void _update(double dx) {
    var v = _c.value + dx * _sign;
    if (v < 0) v = 0;
    // a little resistance past the buttons, then free again toward a full swipe
    if (v > _width * 0.92) v = _width * 0.92;
    _c.value = v;
    final full = v >= _fullAt;
    if (full != _full) {
      HapticFeedback.mediumImpact();
      setState(() => _full = full);
    }
  }

  void _end(double vx) {
    final v = vx * _sign;
    // a fast fling never runs the action by itself: it just opens the buttons
    if (_full && v.abs() < 1600) {
      final act = widget.actions.first;
      _animate(_width, then: () {
        act.onTap();
        _snap(0);
      });
      return;
    }
    if (_full) setState(() => _full = false);
    if ((_c.value > _openW * 0.45 && v > -300) || v > 700) {
      _snap(_openW);
      _openRow = this;
    } else {
      _snap(0);
    }
  }

  void _snap(double to) {
    final sim = SpringSimulation(const SpringDescription(mass: 1, stiffness: 520, damping: 40), _c.value, to, 0);
    _c.animateWith(sim).whenComplete(() {
      if (to == 0 && mounted && _full) setState(() => _full = false);
    });
    if (to == 0 && _openRow == this) _openRow = null;
  }

  void _animate(double to, {VoidCallback? then}) {
    _c.animateTo(to, duration: Motion.d(160), curve: Curves.easeOut).whenComplete(() => then?.call());
  }

  void close() => _snap(0);

  @override
  Widget build(BuildContext context) {
    _rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(builder: (context, box) {
      _width = box.maxWidth.isFinite ? box.maxWidth : 360;
      return RawGestureDetector(
        gestures: {
          _DirDrag: GestureRecognizerFactoryWithHandlers<_DirDrag>(
            () => _DirDrag(),
            (r) => r
              ..allow = _allow
              ..onStart = _start
              ..onUpdate = _update
              ..onEnd = _end,
          ),
        },
        child: AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (context, child) {
            final v = _c.value;
            return Stack(children: [
              if (v > 0)
                PositionedDirectional(
                  start: 0,
                  top: 0,
                  bottom: 0,
                  width: v,
                  child: _buttons(v),
                ),
              Transform.translate(
                offset: Offset(v * _sign, 0),
                child: v > 0.5
                    ? Stack(children: [
                        child!,
                        // tapping the shifted row closes it instead of opening the chat
                        Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: close)),
                      ])
                    : child!,
              ),
            ]);
          },
        ),
      );
    });
  }

  Widget _buttons(double v) {
    final n = widget.actions.length;
    return ClipRect(
      child: Row(children: [
        for (var i = 0; i < n; i++)
          AnimatedContainer(
            duration: Motion.d(180),
            curve: Curves.easeOutCubic,
            // in a full swipe the edge button takes the whole width
            width: _full ? (i == 0 ? v : 0) : v / n,
            color: widget.actions[i].color,
            child: _full && i != 0 ? null : _button(widget.actions[i], _full ? _btnW : v / n),
          ),
      ]),
    );
  }

  Widget _button(SwipeAct a, double w) {
    final t = (w / _btnW).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        a.onTap();
        close();
      },
      child: Align(
        alignment: _full ? AlignmentDirectional.centerEnd : Alignment.center,
        child: SizedBox(
          width: _btnW,
          child: Opacity(
            opacity: t,
            child: Transform.scale(
              scale: 0.6 + 0.4 * t,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(a.icon, color: Colors.white, size: 25),
                const SizedBox(height: 4),
                AutoText(a.label, maxLines: 1, overflow: TextOverflow.fade, softWrap: false, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal drag that only claims the gesture in an allowed direction; otherwise
/// it steps aside so the page swipe (tabs) or the list scroll gets it.
class _DirDrag extends OneSequenceGestureRecognizer {
  bool Function(double dx) allow = (_) => false;
  VoidCallback? onStart;
  void Function(double dx)? onUpdate;
  void Function(double vx)? onEnd;

  Offset _origin = Offset.zero;
  bool _decided = false;
  bool _won = false;
  int? _pointer;
  VelocityTracker? _vt;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _origin = event.position;
    _decided = false;
    _won = false;
    _vt = VelocityTracker.withKind(event.kind)..addPosition(event.timeStamp, event.position);
    startTrackingPointer(event.pointer, event.transform);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      _vt?.addPosition(event.timeStamp, event.position);
      if (!_decided) {
        final d = event.position - _origin;
        if (d.distance > kTouchSlop) {
          _decided = true;
          if (d.dx.abs() > d.dy.abs() * 1.3 && allow(d.dx)) {
            resolve(GestureDisposition.accepted);
          } else {
            resolve(GestureDisposition.rejected);
            stopTrackingPointer(event.pointer);
          }
        }
      } else if (_won) {
        onUpdate?.call(event.delta.dx);
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (_won) onEnd?.call(_vt?.getVelocity().pixelsPerSecond.dx ?? 0);
      _won = false;
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (_won) return;
    _won = true;
    onStart?.call();
  }

  @override
  void rejectGesture(int pointer) {
    if (_won) onEnd?.call(0);
    _won = false;
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    _decided = false;
  }

  @override
  String get debugDescription => 'chat swipe';
}
