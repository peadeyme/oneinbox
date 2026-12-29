import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Persian words → how they're read (26-12): the small two-layer T5 that comes with tiny-ava, run
/// here in plain Dart, so the app needs no second engine for it. The file (inzo-g2p.bin) is made by
/// tools/voice/export_models.py; tools/voice/reader.cjs is the same code, checked against the
/// original on 81 sentences (78 the same letter for letter; the other three sound the same).
///
/// It works a letter at a time, about half a second for a sentence: run it off the screen's thread.
class VoiceReader {
  VoiceReader(Uint8List file) {
    final d = ByteData.sublistView(file);
    if (file.length < 1000 || ascii.decode(file.sublist(0, 4), allowInvalid: true) != 'IZG1') throw const FormatException('not a reading model');
    final count = d.getUint32(4, Endian.little);
    var at = 8;
    for (var i = 0; i < count; i++) {
      final rows = d.getUint32(at, Endian.little), cols = d.getUint32(at + 4, Endian.little);
      final scale = d.getFloat32(at + 8, Endian.little), zero = d.getFloat32(at + 12, Endian.little);
      at += 16;
      final n = rows * cols;
      final w = Float32List(n);
      if (scale == 0) {
        for (var k = 0; k < n; k++) {
          w[k] = d.getFloat32(at + 4 * k, Endian.little);
        }
        at += 4 * n;
      } else {
        for (var k = 0; k < n; k++) {
          w[k] = (file[at + k] - zero) * scale;
        }
        at += n;
      }
      at += (4 - at % 4) % 4;
      _p.add(_Table(rows, cols, w));
    }
    if (_p.length != 53) throw const FormatException('not a reading model');
  }

  static const _d = 512, _heads = 6, _k = 64;
  final _p = <_Table>[];

  // ── small pieces ──

  /// x · table
  static Float32List _mul(Float32List x, _Table m) {
    final c = m.cols ~/ 4;
    final out = Float32x4List(c);
    final v = m.wide;
    var at = 0, i = 0;
    // four rows at a time: the sum is taken from memory and put back a quarter as often
    for (; i + 3 < m.rows; i += 4) {
      final a = Float32x4.splat(x[i]), b = Float32x4.splat(x[i + 1]), d = Float32x4.splat(x[i + 2]), e = Float32x4.splat(x[i + 3]);
      final r1 = at + c, r2 = r1 + c, r3 = r2 + c;
      for (var j = 0; j < c; j++) {
        out[j] = out[j] + (a * v[at + j] + b * v[r1 + j]) + (d * v[r2 + j] + e * v[r3 + j]);
      }
      at = r3 + c;
    }
    for (; i < m.rows; i++) {
      final k = Float32x4.splat(x[i]);
      for (var j = 0; j < c; j++) {
        out[j] = out[j] + k * v[at + j];
      }
      at += c;
    }
    return out.buffer.asFloat32List();
  }

  static Float32List _norm(Float32List x, _Table m) {
    var s = 0.0;
    for (var i = 0; i < _d; i++) {
      s += x[i] * x[i];
    }
    final k = 1 / math.sqrt(s / _d + 1e-6);
    final o = Float32List(_d);
    for (var i = 0; i < _d; i++) {
      o[i] = x[i] * k * m.w[i];
    }
    return o;
  }

  static void _add(Float32List x, Float32List o) {
    for (var i = 0; i < _d; i++) {
      x[i] += o[i];
    }
  }

  static double _even(double x) {
    final f = x.floorToDouble(), r = x - f;
    if (r < 0.5) return f;
    if (r > 0.5) return f + 1;
    return f % 2 == 0 ? f : f + 1;
  }

  /// The model was made with its numbers rounded to 256 steps on the way; the same rounding reads the same.
  static List<Float32List> _round(List<Float32List> xs, [List<double>? range]) {
    final r = range ?? [0.0, 0.0];
    for (final x in xs) {
      for (var i = 0; i < x.length; i++) {
        if (x[i] < r[0]) r[0] = x[i];
        if (x[i] > r[1]) r[1] = x[i];
      }
    }
    final s = (r[1] - r[0]) / 255;
    if (s == 0) return xs;
    final z = _even(-r[0] / s).clamp(0.0, 255.0);
    for (final x in xs) {
      for (var i = 0; i < x.length; i++) {
        x[i] = ((_even(x[i] / s) + z).clamp(0.0, 255.0) - z) * s;
      }
    }
    return xs;
  }

  static double _tanh(double x) {
    if (x > 9) return 1;
    if (x < -9) return -1;
    final e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }

  void _forward(List<Float32List> xs, int p, [List<double>? r1, List<double>? r2]) {
    final n = _round([for (final x in xs) _norm(x, _p[p])], r1);
    final a = <Float32List>[];
    for (final x in n) {
      final h = _mul(x, _p[p + 1]), g = _mul(x, _p[p + 2]);
      for (var i = 0; i < _d; i++) {
        final v = h[i];
        h[i] = 0.5 * v * (1 + _tanh(0.7978845608 * (v + 0.044715 * v * v * v))) * g[i];
      }
      a.add(h);
    }
    _round(a, r2);
    for (var t = 0; t < xs.length; t++) {
      _add(xs[t], _mul(a[t], _p[p + 3]));
    }
  }

  static Float32List _attend(Float32List q, List<Float32List> ks, List<Float32List> vs, double Function(int head, int at)? bias) {
    final n = ks.length;
    final o = Float32List(_heads * _k);
    final s = Float64List(n);
    for (var h = 0; h < _heads; h++) {
      final a = h * _k, b = a + _k;
      var top = double.negativeInfinity;
      for (var t = 0; t < n; t++) {
        final k = ks[t];
        var d = bias == null ? 0.0 : bias(h, t);
        for (var i = a; i < b; i++) {
          d += q[i] * k[i];
        }
        s[t] = d;
        if (d > top) top = d;
      }
      var sum = 0.0;
      for (var t = 0; t < n; t++) {
        s[t] = math.exp(s[t] - top);
        sum += s[t];
      }
      for (var t = 0; t < n; t++) {
        final w = s[t] / sum;
        if (w < 1e-9) continue;
        final v = vs[t];
        for (var i = a; i < b; i++) {
          o[i] += w * v[i];
        }
      }
    }
    return o;
  }

  Float32List _letter(_Table m, int id) => Float32List.fromList(Float32List.sublistView(m.w, id * _d, id * _d + _d));

  /// How far apart two letters are, as the model counts it.
  static int _both(int d) {
    final a = d.abs(), r = d > 0 ? 16 : 0;
    return r + (a < 8 ? a : math.min(15, 8 + (math.log(a / 8) / math.log(16) * 8).truncate()));
  }

  static int _back(int d) => d < 16 ? d : math.min(31, 16 + (math.log(d / 16) / math.log(8) * 16).truncate());

  /// «سلام خوبی» → «salAm xubi»
  String read(String text, {int max = 256}) {
    final ids = [for (final b in utf8.encode(text)) b + 3, 1];
    final n = ids.length;
    final xs = [for (final i in ids) _letter(_p[0], i)];
    final rel = _p[1].w;
    var p = 2;
    for (var l = 0; l < 2; l++) {
      final a = _round([for (final x in xs) _norm(x, _p[p])]);
      final q = [for (final x in a) _mul(x, _p[p + 1])];
      final k = [for (final x in a) _mul(x, _p[p + 2])];
      final v = [for (final x in a) _mul(x, _p[p + 3])];
      final o = _round([for (var t = 0; t < n; t++) _attend(q[t], k, v, (h, j) => rel[_both(j - t) * _heads + h])]);
      for (var t = 0; t < n; t++) {
        _add(xs[t], _mul(o[t], _p[p + 4]));
      }
      _forward(xs, p + 5);
      p += 9;
    }
    final heard = _round([for (final x in xs) _norm(x, _p[p])]);
    p++;
    final letters = _p[p], rel2 = _p[p + 1].w;
    p += 2;
    final layers = [
      for (var l = 0; l < 2; l++)
        _Layer(p + 14 * l, [for (final x in heard) _mul(x, _p[p + 14 * l + 7])], [for (final x in heard) _mul(x, _p[p + 14 * l + 8])]),
    ];
    final last = [0.0, 0.0];
    final out = <int>[];
    var id = 0;
    for (var step = 0; step < max; step++) {
      final x = _letter(letters, id);
      for (final l in layers) {
        final q = l.p;
        var a = _round([_norm(x, _p[q])], l.r[0]).first;
        l.k.add(_mul(a, _p[q + 2]));
        l.v.add(_mul(a, _p[q + 3]));
        _add(x, _mul(_round([_attend(_mul(a, _p[q + 1]), l.k, l.v, (h, j) => rel2[_back(step - j) * _heads + h])], l.r[1]).first, _p[q + 4]));
        a = _round([_norm(x, _p[q + 5])], l.r[2]).first;
        _add(x, _mul(_round([_attend(_mul(a, _p[q + 6]), l.hk, l.hv, null)], l.r[3]).first, _p[q + 9]));
        _forward([x], q + 10, l.r[4], l.r[5]);
      }
      final g = _mul(_round([_norm(x, _p[p + 28])], last).first, _p[p + 29]);
      id = 0;
      for (var i = 1; i < g.length; i++) {
        if (g[i] > g[id]) id = i;
      }
      if (id == 1) break;
      if (id >= 3 && id <= 258) out.add(id - 3);
    }
    return utf8.decode(out, allowMalformed: true).trim();
  }
}

class _Table {
  _Table(this.rows, this.cols, this.w);
  final int rows, cols;
  final Float32List w;
  late final Float32x4List wide = w.buffer.asFloat32x4List();
}

class _Layer {
  _Layer(this.p, this.hk, this.hv);
  final int p;
  final List<Float32List> hk, hv;
  final k = <Float32List>[], v = <Float32List>[];
  final r = [for (var i = 0; i < 6; i++) [0.0, 0.0]];
}
