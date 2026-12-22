import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../theme.dart';

class _TextItem {
  _TextItem(this.text);

  String text;
  Offset offset = Offset.zero;
  double scale = 1;
  Color color = Colors.white;
  bool filled = false;
}

/// Story editor: one photo, text you can drag / pinch to resize, colours,
/// and an optional link. Returns (edited image path, link).
class StoryEditor extends StatefulWidget {
  const StoryEditor({super.key, required this.path});

  final String path;

  @override
  State<StoryEditor> createState() => _StoryEditorState();
}

class _StoryEditorState extends State<StoryEditor> {
  final _canvas = GlobalKey();
  final _items = <_TextItem>[];
  _TextItem? _active;
  String _link = '';
  double _startScale = 1;
  bool _saving = false;

  static const _colors = [Colors.white, Colors.black, Color(0xFF4F3BD8), Color(0xFFFF2D73), Color(0xFFFFCC00), Color(0xFF30C15A), Color(0xFF0A84FF)];

  Future<String?> _ask(String title, String initial, {bool ltr = false}) async {
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.card,
        title: AutoText(title, style: TextStyle(color: C.ink, fontSize: 17)),
        content: Directionality(textDirection: ltr ? TextDirection.ltr : fieldDir(), child: TextField(
          controller: c,
          autofocus: true,
          maxLines: ltr ? 1 : 4,
          minLines: 1,
          textDirection: ltr ? TextDirection.ltr : fieldDir(),
          style: TextStyle(color: C.ink),
          decoration: InputDecoration(hintText: hintOf(ltr ? 'https://' : null)),
        )),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: AutoText(context.tr('انصراف', 'Cancel'))),
          TextButton(onPressed: () => Navigator.of(ctx).pop(c.text), child: AutoText(context.tr('تأیید', 'Done'))),
        ],
      ),
    );
    return r;
  }

  Future<void> _addText() async {
    final t = await _ask(context.tr('متن روی استوری', 'Story text'), '');
    if (t == null || t.trim().isEmpty || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() {
      final it = _TextItem(t.trim());
      _items.add(it);
      _active = it;
    });
  }

  Future<void> _done() async {
    setState(() {
      _active = null;
      _saving = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      final boundary = _canvas.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 3);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/story_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(bytes!.buffer.asUint8List());
      if (mounted) Navigator.of(context).pop((f.path, _link.trim()));
    } catch (_) {
      if (mounted) Navigator.of(context).pop((widget.path, _link.trim()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(children: [
          Row(children: [
            IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
            const Spacer(),
            IconButton(onPressed: _addText, tooltip: context.tr('متن', 'Text'), icon: const Icon(Icons.text_fields_rounded, color: Colors.white)),
            IconButton(
              onPressed: () async {
                final l = await _ask(context.tr('لینک استوری', 'Story link'), _link, ltr: true);
                if (l != null && mounted) setState(() => _link = l);
              },
              tooltip: context.tr('لینک', 'Link'),
              icon: Icon(Icons.link_rounded, color: _link.isEmpty ? Colors.white : const Color(0xFF8A7BFF)),
            ),
          ]),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: RepaintBoundary(
                    key: _canvas,
                    child: LayoutBuilder(builder: (context, box) {
                      return Stack(fit: StackFit.expand, children: [
                        Image.file(File(widget.path), fit: BoxFit.cover),
                        for (final it in _items)
                          Positioned(
                            left: box.maxWidth / 2 + it.offset.dx - 140,
                            top: box.maxHeight / 2 + it.offset.dy - 30,
                            width: 280,
                            child: GestureDetector(
                              onTap: () => setState(() => _active = it),
                              onDoubleTap: () async {
                                final t = await _ask(context.tr('ویرایش متن', 'Edit text'), it.text);
                                if (t != null && mounted) setState(() => t.trim().isEmpty ? _items.remove(it) : it.text = t.trim());
                              },
                              onScaleStart: (_) {
                                _active = it;
                                _startScale = it.scale;
                              },
                              onScaleUpdate: (d) => setState(() {
                                it.offset += d.focalPointDelta;
                                it.scale = (_startScale * d.scale).clamp(0.5, 4.0);
                              }),
                              child: Transform.scale(
                                scale: it.scale,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: it.filled ? it.color : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      border: _active == it && !_saving ? Border.all(color: const Color(0x99FFFFFF)) : null,
                                    ),
                                    child: AutoText(
                                      it.text,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.w800,
                                        color: it.filled ? (it.color == Colors.white ? Colors.black : Colors.white) : it.color,
                                        shadows: it.filled ? null : const [Shadow(color: Color(0x88000000), blurRadius: 8)],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (_link.isNotEmpty)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: box.maxHeight * 0.12,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  const Icon(Icons.link_rounded, size: 18, color: Color(0xFF4F3BD8)),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: AutoText(Uri.tryParse(_link)?.host.isNotEmpty == true ? Uri.parse(_link).host : _link,
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF4F3BD8), fontWeight: FontWeight.w700)),
                                  ),
                                ]),
                              ),
                            ),
                          ),
                      ]);
                    }),
                  ),
                ),
              ),
            ),
          ),
          if (_active != null)
            SizedBox(
              height: 54,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), children: [
                GestureDetector(
                  onTap: () => setState(() => _active!.filled = !_active!.filled),
                  child: Container(
                    width: 38,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(color: const Color(0xFF2A2A31), borderRadius: BorderRadius.circular(10)),
                    child: Icon(_active!.filled ? Icons.format_color_fill_rounded : Icons.format_color_text_rounded, color: Colors.white, size: 20),
                  ),
                ),
                for (final c in _colors)
                  GestureDetector(
                    onTap: () => setState(() => _active!.color = c),
                    child: Container(
                      width: 34,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: _active!.color == c ? Colors.white : const Color(0x55FFFFFF), width: 2.5)),
                    ),
                  ),
                GestureDetector(
                  onTap: () => setState(() {
                    _items.remove(_active);
                    _active = null;
                  }),
                  child: Container(
                    width: 38,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(color: const Color(0xFF2A2A31), borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
                  ),
                ),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Row(children: [
              Expanded(
                child: AutoText(
                  context.tr('متن رو بکش، با دو انگشت بزرگ و کوچیکش کن، دو بار بزن تا ویرایش بشه', 'Drag text, pinch to resize, double-tap to edit'),
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: _saving ? null : _done,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  alignment: Alignment.center,
                  decoration: squircle(color: C.accent, radius: 22),
                  child: AutoText(context.tr('تمام', 'Done'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
