import 'dart:math' as math;
import 'dart:ui' show Offset;

/// How the assistant's pointer moves (26-12): one movement that never starts over. It keeps the speed
/// it has when the place it's going to changes, so it doesn't stop, jump or shake; it speeds up and
/// slows down softly and doesn't run past. Nothing here draws, so it's tested on its own.
class PointerMotion {
  Offset pos = Offset.zero, _lead = Offset.zero, _v = Offset.zero, _goal = Offset.zero;

  bool get still => (pos - _goal).distance < 0.3 && _v.distance < 6;
  double get speed => _v.distance;
  double get vx => _v.dx;

  /// Put somewhere at once (it was shown, dragged, or motion is off).
  void place(Offset at) {
    pos = _lead = _goal = at;
    _v = Offset.zero;
  }

  /// One frame. [pace]: how quick (about 8 / pace seconds to arrive).
  void step(Offset goal, double dt, double pace) {
    final far = goal - _goal;
    _goal = goal;
    // setting off from rest: a slight bend, always to the same side
    final way = goal - pos;
    if (far.distance > 24 && _v.distance < 40 && way.distance > 40) {
      final side = Offset(way.dy, -way.dx) / way.distance * (way.dx < 0 ? -1.0 : 1.0);
      _lead = pos + side * (way.distance * 0.12).clamp(0.0, 34.0).toDouble();
    }
    final n = math.max(1, (dt / 0.004).ceil());
    final h = dt / n;
    for (var i = 0; i < n; i++) {
      _lead += (goal - _lead) * (1 - math.exp(-pace * h));
      _v += ((_lead - pos) * (pace * pace) - _v * (2 * pace)) * h;
      pos += _v * h;
    }
    if (still) {
      pos = _lead = goal;
      _v = Offset.zero;
    }
  }
}

/// A number that follows another softly: quick up, slow down.
class SoftValue {
  SoftValue(this.up, this.down, [this.value = 0]);
  final double up, down;
  double value;

  void step(double to, double dt) {
    value += (to - value) * (1 - math.exp(-dt / (to > value ? up : down)));
    if ((to - value).abs() < 0.004) value = to;
  }

  /// The microphone's loudness as the pointer shows it: small noise is nothing.
  static double heard(double level) => ((level - 0.2) / 0.8).clamp(0.0, 1.0).toDouble();
}

/// The logo turning while it thinks: it picks up speed softly, and when the thinking ends it goes on
/// to a whole turn and stops there, never back in one frame.
class SoftSpin {
  double angle = 0, _v = 0;
  double? _to;

  void step(bool on, double dt) {
    if (on) {
      _to = null;
      _v += (4 - _v) * (1 - math.exp(-dt / 0.22));
      angle += _v * dt;
      return;
    }
    if (angle == 0) return;
    const w = 8.0, full = 2 * math.pi;
    if (_to == null) {
      _to = (angle / full).ceil() * full;
      // too close to stop without running past: one more turn
      if (_to! - angle < _v / w) _to = _to! + full;
    }
    final n = math.max(1, (dt / 0.004).ceil()), h = dt / n;
    for (var i = 0; i < n; i++) {
      _v += ((_to! - angle) * w * w - _v * 2 * w) * h;
      angle += _v * h;
    }
    if ((_to! - angle).abs() < 0.01 && _v.abs() < 0.08) {
      angle = 0;
      _v = 0;
      _to = null;
    }
  }
}
