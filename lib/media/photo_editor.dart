import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../server.dart' show ApiError;
import '../theme.dart';
import '../tools.dart';
import '../widgets.dart';

enum _Tool { crop, draw, text, blur }

class _Stroke {
  _Stroke(this.color, this.width, this.points);
  final Color color;
  final double width;
  final List<Offset> points;
}

class _TextItem {
  _TextItem(this.text, this.color, this.at, {this.size = 28, this.box = false});
  String text;
  Color color;
  Offset at; // 0..1 inside the picture
  double size;
  bool box; // on a solid pill (readable on busy photos)
}

/// Edit a photo, like Telegram: crop (frame + move / zoom inside it), rotate,
/// draw (colours and sizes), text, and blur parts of it (to hide someone's
/// details before sending). Returns the new image path.
class PhotoEditor extends StatefulWidget {
  const PhotoEditor({super.key, required this.path});

  final String path;

  @override
  State<PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<PhotoEditor> {
  final _canvas = GlobalKey();
  final _view = TransformationController();
  _Tool _tool = _Tool.crop;
  double? _ratio; // null = original
  int _turns = 0;
  /// Straighten: −45…45 degrees, set on the ruler under the photo (like Telegram).
  double _tilt = 0;
  bool _mirror = false;
  Color _pen = Colors.white;
  double _width = 6;
  final _strokes = <_Stroke>[];
  final _blur = <_Stroke>[]; // in picture coordinates (move with the photo)
  final _texts = <_TextItem>[];
  final _history = <String>[]; // 'draw' | 'blur' | 'text' — for undo
  bool _saving = false;
  /// The photo being edited (changes after "remove background" / "sharper").
  late String _path = widget.path;
  String? _working; // what the server is doing, shown over the photo
  double? _imgRatio;
  int _imgWidth = 0;

  static const _pens = [Colors.white, Colors.black, Color(0xFFFF3B30), Color(0xFFFF9500), Color(0xFFFFCC00), Color(0xFF34C759), Color(0xFF0A84FF), Color(0xFF8A7BFF)];

  @override
  void initState() {
    super.initState();
    _measure();
  }

  void _measure() {
    final img = Image.file(File(_path)).image;
    img.resolve(const ImageConfiguration()).addListener(ImageStreamListener((info, _) {
      if (mounted) {
        setState(() {
          _imgRatio = info.image.width / info.image.height;
          _imgWidth = info.image.width;
        });
      }
    }));
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  bool get _changed =>
      _path != widget.path ||
      _strokes.isNotEmpty || _blur.isNotEmpty || _texts.isNotEmpty || _turns != 0 || _tilt != 0 || _mirror || _ratio != null || _view.value != Matrix4.identity();

  Future<void> _done() async {
    if (!_changed) {
      Navigator.of(context).pop(widget.path);
      return;
    }
    final onlyServer = _strokes.isEmpty && _blur.isEmpty && _texts.isEmpty && _turns == 0 && _tilt == 0 && !_mirror && _ratio == null && _view.value == Matrix4.identity();
    if (onlyServer) {
      // just the server's result: keep it at its full resolution
      Navigator.of(context).pop(_path);
      return;
    }
    setState(() => _saving = true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      final b = _canvas.currentContext!.findRenderObject() as RenderRepaintBoundary;
      // keep about the photo's own resolution
      final ratio = _imgWidth > 0 ? (_imgWidth / b.size.width).clamp(2.0, 4.0) : 3.0;
      final img = await b.toImage(pixelRatio: ratio);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/edit_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(bytes!.buffer.asUint8List());
      if (mounted) Navigator.of(context).pop(f.path);
    } catch (_) {
      if (mounted) Navigator.of(context).pop(_path);
    }
  }

  /// Remove the background / make the photo sharper, on Inzo's server.
  Future<void> _server(bool removeBg) async {
    if (_working != null) return;
    HapticFeedback.selectionClick();
    setState(() => _working = removeBg ? context.tr('در حال حذف پس‌زمینه…', 'Removing the background…') : context.tr('در حال بهتر کردن کیفیت…', 'Making it sharper…'));
    try {
      final out = removeBg ? await Tools.removeBackground(_path) : await Tools.upscaleImage(_path);
      if (!mounted) return;
      setState(() {
        _path = out;
        _working = null;
      });
      _measure();
      HapticFeedback.lightImpact();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _working = null);
      toast(context, e.message);
    }
  }

  void _undo() {
    if (_history.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      switch (_history.removeLast()) {
        case 'draw':
          if (_strokes.isNotEmpty) _strokes.removeLast();
        case 'blur':
          if (_blur.isNotEmpty) _blur.removeLast();
        case 'text':
          if (_texts.isNotEmpty) _texts.removeLast();
      }
    });
  }

  Future<void> _editText([_TextItem? item]) async {
    final ctrl = TextEditingController(text: item?.text ?? '');
    final res = await showDialog<String>(
      context: context,
      barrierColor: const Color(0xB3000000),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
            controller: ctrl,
            autofocus: true,
            maxLines: 4,
            minLines: 1,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: item?.color ?? _pen),
            cursorColor: Colors.white,
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: hintOf(context.tr('متن رو بنویس', 'Type something')),
              hintStyle: const TextStyle(color: Colors.white54, fontSize: 24),
            ),
          )),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (item != null)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('\u0000delete'),
                child: AutoText(context.tr('حذف', 'Delete'), style: const TextStyle(color: Color(0xFFFF6B6B))),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text),
              child: AutoText(context.tr('تمام', 'Done'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ]),
        ]),
      ),
    );
    ctrl.dispose();
    if (res == null || !mounted) return;
    setState(() {
      if (item == null) {
        if (res.trim().isEmpty) return;
        _texts.add(_TextItem(res.trim(), _pen, const Offset(0.5, 0.45)));
        _history.add('text');
      } else if (res == '\u0000delete' || res.trim().isEmpty) {
        _texts.remove(item);
      } else {
        item.text = res.trim();
      }
    });
  }

  Widget _chip(String label, double? r) {
    final on = _ratio == r;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _ratio = r;
          _view.value = Matrix4.identity();
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(color: on ? Colors.white : const Color(0xFF2A2A31), borderRadius: BorderRadius.circular(16)),
        child: AutoText(label, style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
      ),
    );
  }

  Widget _toolButton(_Tool t, IconData icon, String label) {
    final on = _tool == t;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _tool = t);
          if (t == _Tool.text && _texts.isEmpty) _editText();
        },
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 44,
            height: 32,
            decoration: BoxDecoration(color: on ? const Color(0xFF8A7BFF) : Colors.transparent, borderRadius: BorderRadius.circular(16)),
            child: Icon(icon, color: Colors.white, size: 21),
          ),
          const SizedBox(height: 3),
          AutoText(label, style: TextStyle(color: on ? Colors.white : Colors.white60, fontSize: 12, fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
        ]),
      ),
    );
  }

  Widget _serverButton(IconData icon, String label, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 44, height: 32, child: Icon(icon, color: const Color(0xFFB9AEFF), size: 21)),
            const SizedBox(height: 3),
            AutoText(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
          ]),
        ),
      );

  Widget _colors() => SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final c in _pens)
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _pen = c);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: _pen == c ? 32 : 28,
                height: _pen == c ? 32 : 28,
                margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: _pen == c ? Colors.white : const Color(0x55FFFFFF), width: 2.5)),
              ),
            ),
        ]),
      );

  Widget _panel() {
    switch (_tool) {
      case _Tool.crop:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          TiltRuler(
            value: _tilt,
            onChanged: (v) => setState(() => _tilt = v),
          ),
          const SizedBox(height: 6),
          SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), children: [
            _chip(context.tr('اصلی', 'Original'), null),
            _chip('1:1', 1),
            _chip('4:5', 4 / 5),
            _chip('3:4', 3 / 4),
            _chip('9:16', 9 / 16),
            _chip('16:9', 16 / 9),
          ]),
        ),
        ]);
      case _Tool.draw:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          _colors(),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final w in [3.0, 6.0, 12.0])
              GestureDetector(
                onTap: () => setState(() => _width = w),
                child: Container(
                  width: 44,
                  height: 32,
                  alignment: Alignment.center,
                  child: Container(width: w + 6, height: w + 6, decoration: BoxDecoration(color: _width == w ? Colors.white : Colors.white38, shape: BoxShape.circle)),
                ),
              ),
          ]),
        ]);
      case _Tool.text:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          _colors(),
          TextButton.icon(
            onPressed: () => _editText(),
            icon: const Icon(Icons.add_rounded, color: Colors.white),
            label: AutoText(context.tr('متن جدید', 'New text'), style: const TextStyle(color: Colors.white)),
          ),
        ]);
      case _Tool.blur:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: AutoText(context.tr('روی قسمتی که باید محو بشه بکش', 'Paint over what should be hidden'), style: const TextStyle(color: Colors.white70, fontSize: 13)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = _imgRatio ?? 1;
    final shown = _turns.isOdd ? 1 / base : base;
    final ratio = _ratio ?? shown;
    // straightened photos are zoomed just enough that no empty corner shows
    final rad = _tilt * math.pi / 180;
    final r = ratio <= 0 ? 1.0 : ratio;
    final cover = math.cos(rad.abs()) + math.sin(rad.abs()) * math.max(r, 1 / r);
    Widget photo() => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..rotateZ(rad)
            ..scale(_mirror ? -cover : cover, cover, 1),
          child: RotatedBox(quarterTurns: _turns, child: Image.file(File(_path), key: ValueKey(_path), fit: BoxFit.cover)),
        );
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        SafeArea(
        child: Column(children: [
          Row(children: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: AutoText(context.tr('انصراف', 'Cancel'), style: const TextStyle(color: Colors.white, fontSize: 16))),
            const Spacer(),
            if (_tool == _Tool.crop)
              IconButton(
                tooltip: context.tr('چرخش', 'Rotate'),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _turns = (_turns + 1) % 4;
                    _view.value = Matrix4.identity();
                    _blur.clear();
                  });
                },
                icon: const Icon(Icons.rotate_90_degrees_ccw_rounded, color: Colors.white),
              ),
            if (_tool == _Tool.crop)
              IconButton(
                tooltip: context.tr('آینه', 'Mirror'),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() => _mirror = !_mirror);
                },
                icon: Icon(Icons.flip_rounded, color: _mirror ? const Color(0xFF8A7BFF) : Colors.white),
              ),
            if (_tool == _Tool.crop && (_tilt != 0 || _mirror || _turns != 0 || _ratio != null))
              TextButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _tilt = 0;
                    _mirror = false;
                    _turns = 0;
                    _ratio = null;
                    _view.value = Matrix4.identity();
                  });
                },
                child: AutoText(context.tr('بازنشانی', 'Reset'), style: const TextStyle(color: Colors.white70, fontSize: 14)),
              ),
            AnimatedOpacity(
              opacity: _history.isEmpty ? 0.3 : 1,
              duration: const Duration(milliseconds: 160),
              child: IconButton(onPressed: _undo, icon: const Icon(Icons.undo_rounded, color: Colors.white)),
            ),
            TextButton(
              onPressed: _saving ? null : _done,
              child: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF8A7BFF)))
                  : AutoText(context.tr('تمام', 'Done'), style: const TextStyle(color: Color(0xFF8A7BFF), fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ]),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: ratio,
                child: LayoutBuilder(builder: (context, box) {
                  final size = Size(box.maxWidth, box.maxHeight);
                  return RepaintBoundary(
                    key: _canvas,
                    child: ClipRect(
                      child: Stack(fit: StackFit.expand, children: [
                        InteractiveViewer(
                          transformationController: _view,
                          panEnabled: _tool == _Tool.crop,
                          scaleEnabled: _tool == _Tool.crop,
                          minScale: 1,
                          maxScale: 6,
                          child: Stack(fit: StackFit.expand, children: [
                            photo(),
                            if (_blur.isNotEmpty)
                              ClipPath(
                                clipper: _BlurClip(_blur),
                                child: ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16, tileMode: TileMode.clamp), child: photo()),
                              ),
                          ]),
                        ),
                        // drawing and blur brush (blur is kept in picture coordinates)
                        IgnorePointer(
                          ignoring: _tool != _Tool.draw && _tool != _Tool.blur,
                          child: GestureDetector(
                            onPanStart: (d) => setState(() {
                              if (_tool == _Tool.draw) {
                                _strokes.add(_Stroke(_pen, _width, [d.localPosition]));
                                _history.add('draw');
                              } else {
                                final scale = _view.value.getMaxScaleOnAxis();
                                _blur.add(_Stroke(Colors.black, 30 / scale, [_view.toScene(d.localPosition)]));
                                _history.add('blur');
                              }
                            }),
                            onPanUpdate: (d) => setState(() {
                              if (_tool == _Tool.draw) {
                                _strokes.last.points.add(d.localPosition);
                              } else if (_blur.isNotEmpty) {
                                _blur.last.points.add(_view.toScene(d.localPosition));
                              }
                            }),
                            child: CustomPaint(painter: _Ink(_strokes), size: Size.infinite),
                          ),
                        ),
                        for (final t in _texts)
                          Positioned(
                            left: t.at.dx * size.width,
                            top: t.at.dy * size.height,
                            child: FractionalTranslation(
                              translation: const Offset(-0.5, -0.5),
                              child: GestureDetector(
                                onTap: () => _editText(t),
                                onPanUpdate: (d) => setState(() {
                                  t.at = Offset(
                                    (t.at.dx + d.delta.dx / size.width).clamp(0.02, 0.98),
                                    (t.at.dy + d.delta.dy / size.height).clamp(0.02, 0.98),
                                  );
                                }),
                                onLongPress: () => setState(() => t.box = !t.box),
                                child: Container(
                                  constraints: BoxConstraints(maxWidth: size.width * 0.9),
                                  padding: EdgeInsets.symmetric(horizontal: t.box ? 12 : 2, vertical: t.box ? 6 : 0),
                                  decoration: t.box ? BoxDecoration(color: t.color == Colors.white ? Colors.black : Colors.white, borderRadius: BorderRadius.circular(12)) : null,
                                  child: Text(
                                    t.text,
                                    textAlign: TextAlign.center,
                                    textDirection: dirOf(t.text),
                                    style: TextStyle(
                                      color: t.color,
                                      fontSize: t.size,
                                      fontWeight: FontWeight.w800,
                                      height: 1.25,
                                      shadows: t.box ? null : const [Shadow(color: Color(0x88000000), blurRadius: 6)],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(height: 6),
          AnimatedSize(duration: const Duration(milliseconds: 200), curve: kEase, child: _panel()),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(children: [
              _toolButton(_Tool.crop, Icons.crop_rounded, context.tr('برش', 'Crop')),
              _toolButton(_Tool.draw, Icons.brush_rounded, context.tr('طراحی', 'Draw')),
              _toolButton(_Tool.text, Icons.text_fields_rounded, context.tr('متن', 'Text')),
              _toolButton(_Tool.blur, Icons.blur_on_rounded, context.tr('محو', 'Blur')),
              if (Tools.removeBg) _serverButton(Icons.auto_fix_high_rounded, context.tr('بدون پس‌زمینه', 'No background'), () => _server(true)),
              if (Tools.upscale) _serverButton(Icons.hd_rounded, context.tr('کیفیت بهتر', 'Sharper'), () => _server(false)),
            ]),
          ),
          if (_tool == _Tool.text && _texts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: AutoText(context.tr('بکش تا جابه‌جا بشه · بزن تا ویرایش بشه · نگه دار برای پس‌زمینه', 'Drag to move · tap to edit · hold for a background'),
                  style: const TextStyle(color: Colors.white38, fontSize: 12)),
            ),
        ]),
      ),
        // the server is working on the photo
        if (_working != null)
          Positioned.fill(
            child: ColoredBox(
              color: const Color(0xB3000000),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFB9AEFF))),
                  const SizedBox(height: 14),
                  AutoText(_working!, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  AutoText(context.tr('ممکنه تا نیم دقیقه طول بکشه', 'This can take up to half a minute'), style: const TextStyle(color: Colors.white60, fontSize: 13)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}

/// The painted blur area: thick round brush strokes.
class _BlurClip extends CustomClipper<Path> {
  _BlurClip(this.strokes);

  final List<_Stroke> strokes;

  @override
  Path getClip(Size size) {
    final path = Path();
    for (final s in strokes) {
      final r = s.width;
      Offset? prev;
      for (final p in s.points) {
        if (prev != null) {
          final d = (p - prev).distance;
          final steps = math.max(1, (d / (r * 0.5)).ceil());
          for (var i = 1; i <= steps; i++) {
            final q = Offset.lerp(prev, p, i / steps)!;
            path.addOval(Rect.fromCircle(center: q, radius: r));
          }
        } else {
          path.addOval(Rect.fromCircle(center: p, radius: r));
        }
        prev = p;
      }
    }
    return path;
  }

  @override
  bool shouldReclip(_BlurClip old) => true;
}

class _Ink extends CustomPainter {
  _Ink(this.strokes);

  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final p = Paint()
        ..color = s.color
        ..strokeWidth = s.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path();
      for (var i = 0; i < s.points.length; i++) {
        i == 0 ? path.moveTo(s.points[i].dx, s.points[i].dy) : path.lineTo(s.points[i].dx, s.points[i].dy);
      }
      if (s.points.length == 1) path.lineTo(s.points[0].dx + 0.1, s.points[0].dy);
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_Ink old) => true;
}


/// Telegram's straighten ruler: slide it to tilt the photo (−45…45°); it clicks
/// at zero and shows the angle above.
class TiltRuler extends StatefulWidget {
  const TiltRuler({super.key, required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<TiltRuler> createState() => _TiltRulerState();
}

class _TiltRulerState extends State<TiltRuler> {
  static const _pxPerDeg = 7.0;

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    final label = v == 0 ? '0°' : '${v > 0 ? '' : '−'}${v.abs().toStringAsFixed(v.abs() < 10 ? 1 : 0)}°';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) {
        final rtl = Directionality.of(context) == TextDirection.rtl;
        var next = (v - (rtl ? -d.delta.dx : d.delta.dx) / _pxPerDeg).clamp(-45.0, 45.0);
        // a gentle snap to straight
        if (next.abs() < 0.6) next = 0;
        if ((next == 0) != (v == 0)) HapticFeedback.selectionClick();
        if (next.round() != v.round() && next.round() % 5 == 0) HapticFeedback.selectionClick();
        widget.onChanged(next);
      },
      onDoubleTap: () {
        HapticFeedback.selectionClick();
        widget.onChanged(0);
      },
      child: SizedBox(
        height: 54,
        child: Column(children: [
          Text(label, textDirection: TextDirection.ltr, style: TextStyle(color: v == 0 ? Colors.white60 : Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Expanded(child: CustomPaint(painter: _RulerPainter(v, _pxPerDeg), size: Size.infinite)),
        ]),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter(this.value, this.pxPerDeg);

  final double value;
  final double pxPerDeg;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.width / 2;
    final tick = Paint()..strokeCap = StrokeCap.round;
    for (var d = -45; d <= 45; d++) {
      final x = mid + (d - value) * pxPerDeg;
      if (x < 0 || x > size.width) continue;
      final fade = (1 - ((x - mid).abs() / mid)).clamp(0.15, 1.0);
      final major = d % 5 == 0;
      tick
        ..color = Colors.white.withAlpha(((major ? 200 : 110) * fade).round())
        ..strokeWidth = major ? 1.6 : 1;
      final h = major ? 14.0 : 8.0;
      canvas.drawLine(Offset(x, (size.height - h) / 2), Offset(x, (size.height + h) / 2), tick);
    }
    // the centre needle
    canvas.drawLine(Offset(mid, 0), Offset(mid, size.height),
        Paint()
          ..color = const Color(0xFF8A7BFF)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_RulerPainter old) => old.value != value;
}
