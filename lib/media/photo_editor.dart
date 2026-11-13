import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';

/// Edit a photo before sending: crop (pick a frame, then pinch / drag the photo
/// inside it), rotate, and draw. Returns the new image path.
class PhotoEditor extends StatefulWidget {
  const PhotoEditor({super.key, required this.path});

  final String path;

  @override
  State<PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<PhotoEditor> {
  final _canvas = GlobalKey();
  final _view = TransformationController();
  double? _ratio; // null = original
  int _turns = 0;
  bool _draw = false;
  Color _pen = Colors.white;
  final _strokes = <(Color, List<Offset>)>[];
  bool _saving = false;
  double? _imgRatio;

  static const _pens = [Colors.white, Colors.black, Color(0xFFFF3B30), Color(0xFFFFCC00), Color(0xFF34C759), Color(0xFF0A84FF), Color(0xFF4F3BD8)];

  @override
  void initState() {
    super.initState();
    final img = Image.file(File(widget.path)).image;
    img.resolve(const ImageConfiguration()).addListener(ImageStreamListener((info, _) {
      if (mounted) setState(() => _imgRatio = info.image.width / info.image.height);
    }));
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    setState(() => _saving = true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      final b = _canvas.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 3);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/edit_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(bytes!.buffer.asUint8List());
      if (mounted) Navigator.of(context).pop(f.path);
    } catch (_) {
      if (mounted) Navigator.of(context).pop(widget.path);
    }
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
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: on ? Colors.white : const Color(0xFF2A2A31), borderRadius: BorderRadius.circular(14)),
        child: AutoText(label, style: TextStyle(color: on ? Colors.black : Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = _imgRatio ?? 1;
    final shown = _turns.isOdd ? 1 / base : base;
    final ratio = _ratio ?? shown;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(children: [
          Row(children: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: AutoText(context.tr('انصراف', 'Cancel'), style: const TextStyle(color: Colors.white))),
            const Spacer(),
            IconButton(
              tooltip: context.tr('چرخش', 'Rotate'),
              onPressed: () => setState(() {
                _turns = (_turns + 1) % 4;
                _view.value = Matrix4.identity();
              }),
              icon: const Icon(Icons.rotate_90_degrees_ccw_rounded, color: Colors.white),
            ),
            IconButton(
              tooltip: context.tr('طراحی', 'Draw'),
              onPressed: () => setState(() => _draw = !_draw),
              icon: Icon(Icons.brush_rounded, color: _draw ? const Color(0xFF8A7BFF) : Colors.white),
            ),
            if (_strokes.isNotEmpty)
              IconButton(onPressed: () => setState(() => _strokes.removeLast()), icon: const Icon(Icons.undo_rounded, color: Colors.white)),
            TextButton(
              onPressed: _saving ? null : _done,
              child: AutoText(context.tr('تمام', 'Done'), style: const TextStyle(color: Color(0xFF8A7BFF), fontWeight: FontWeight.w700)),
            ),
          ]),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: ratio,
                child: RepaintBoundary(
                  key: _canvas,
                  child: ClipRect(
                    child: Stack(fit: StackFit.expand, children: [
                      InteractiveViewer(
                        transformationController: _view,
                        panEnabled: !_draw,
                        scaleEnabled: !_draw,
                        minScale: 1,
                        maxScale: 6,
                        child: RotatedBox(quarterTurns: _turns, child: Image.file(File(widget.path), fit: BoxFit.cover)),
                      ),
                      IgnorePointer(
                        ignoring: !_draw,
                        child: GestureDetector(
                          onPanStart: (d) => setState(() => _strokes.add((_pen, [d.localPosition]))),
                          onPanUpdate: (d) => setState(() => _strokes.last.$2.add(d.localPosition)),
                          child: CustomPaint(painter: _Ink(_strokes), size: Size.infinite),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 50,
            child: _draw
                ? ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), children: [
                    for (final c in _pens)
                      GestureDetector(
                        onTap: () => setState(() => _pen = c),
                        child: Container(
                          width: 32,
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: _pen == c ? Colors.white : const Color(0x55FFFFFF), width: 2.5)),
                        ),
                      ),
                  ])
                : ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), children: [
                    _chip(context.tr('اصلی', 'Original'), null),
                    _chip('1:1', 1),
                    _chip('4:5', 4 / 5),
                    _chip('9:16', 9 / 16),
                    _chip('16:9', 16 / 9),
                  ]),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AutoText(
              _draw ? context.tr('روی عکس بکش', 'Draw on the photo') : context.tr('کادر رو انتخاب کن، عکس رو داخلش جابه‌جا و بزرگ کن', 'Pick a frame, then move and zoom the photo inside it'),
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Ink extends CustomPainter {
  _Ink(this.strokes);

  final List<(Color, List<Offset>)> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final p = Paint()
        ..color = s.$1
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path();
      for (var i = 0; i < s.$2.length; i++) {
        i == 0 ? path.moveTo(s.$2[i].dx, s.$2[i].dy) : path.lineTo(s.$2[i].dx, s.$2[i].dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_Ink old) => true;
}

