import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../printing/print_docs.dart' show ShopMark;
import '../theme.dart';
import '../widgets.dart';

/// Picks a photo and lets the owner place it (drag, zoom) inside the logo frame.
/// The result is the shop's one logo: profile picture in Settings, invoices, labels.
Future<void> changeShopLogo(BuildContext context) async {
  final store = context.store;
  try {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 95, maxWidth: 2000);
    if (f == null || !context.mounted) return;
    final out = await Navigator.of(context).push<String>(CupertinoPageRoute(fullscreenDialog: true, builder: (_) => _LogoCropper(path: f.path)));
    if (out != null) store.updateSettings((x) => x.shopLogo = out);
  } catch (_) {}
}

/// The logo with a «change» row: same in the shop profile and in setup.
class ShopLogoTile extends StatelessWidget {
  const ShopLogoTile({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final s = store.settings;
    return Tap(
      onTap: () => changeShopLogo(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          ShopMark(s: s, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(context.tr('لوگوی فروشگاه', 'Shop logo'), style: TextStyle(fontSize: 15, color: C.ink)),
              AutoText(context.tr('عکس پروفایل، فاکتور و برچسب', 'Profile picture, invoices and labels'), style: TextStyle(fontSize: 12.5, color: C.sub)),
            ]),
          ),
          if (s.shopLogo.isNotEmpty)
            Tap(
              onTap: () => store.updateSettings((x) => x.shopLogo = ''),
              child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.delete_outline_rounded, color: C.sub, size: 20)),
            ),
          AutoText(s.shopLogo.isEmpty ? context.tr('انتخاب', 'Choose') : context.tr('عوض کن', 'Change'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _LogoCropper extends StatefulWidget {
  const _LogoCropper({required this.path});
  final String path;

  @override
  State<_LogoCropper> createState() => _LogoCropperState();
}

class _LogoCropperState extends State<_LogoCropper> {
  final _shot = GlobalKey();
  final _tc = TransformationController();
  double _zoom = 1;
  bool _busy = false;
  static const _box = 300.0;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      final z = _tc.value.getMaxScaleOnAxis();
      if ((z - _zoom).abs() > 0.01) setState(() => _zoom = z);
    });
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  /// Zoom from the slider, around the middle of the frame.
  void _setZoom(double z) {
    final cur = _tc.value.getMaxScaleOnAxis();
    final f = z / cur;
    const c = _box / 2;
    _tc.value = Matrix4.identity()
      ..translate(c, c)
      ..scale(f, f)
      ..translate(-c, -c)
      ..multiply(_tc.value);
  }

  Future<void> _done() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final b = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final im = await b.toImage(pixelRatio: 1024 / _box);
      final png = await im.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/store');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final f = File('${dir.path}/logo_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(png!.buffer.asUint8List(), flush: true);
      if (mounted) Navigator.of(context).pop(f.path);
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, context.tr('ذخیره نشد؛ دوباره امتحان کن', 'Couldn’t save — try again'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: AutoText(context.tr('جای لوگو رو تنظیم کن', 'Position your logo'), style: const TextStyle(color: Colors.white, fontSize: 17)),
        actions: [
          _busy
              ? const Padding(padding: EdgeInsets.all(16), child: CupertinoActivityIndicator(color: Colors.white))
              : TextButton(onPressed: _done, child: AutoText(context.tr('تموم', 'Done'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16))),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: Center(
            child: Stack(alignment: Alignment.center, children: [
              RepaintBoundary(
                key: _shot,
                child: SizedBox(
                  width: _box,
                  height: _box,
                  child: ClipRect(
                    child: ColoredBox(
                      color: Colors.white,
                      child: InteractiveViewer(
                        transformationController: _tc,
                        minScale: 0.3,
                        maxScale: 6,
                        boundaryMargin: const EdgeInsets.all(_box),
                        child: SizedBox(width: _box, height: _box, child: Image.file(File(widget.path), fit: BoxFit.contain)),
                      ),
                    ),
                  ),
                ),
              ),
              // where it's cut on the profile (rounded square)
              IgnorePointer(
                child: Container(
                  width: _box,
                  height: _box,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(_box * 0.28),
                    border: Border.all(color: Colors.white.withAlpha(200), width: 2),
                  ),
                ),
              ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 30),
          child: Row(children: [
            const Icon(Icons.photo_size_select_small_rounded, color: Colors.white70, size: 20),
            Expanded(
              child: Slider(
                value: _zoom.clamp(0.3, 6),
                min: 0.3,
                max: 6,
                activeColor: C.accent,
                onChanged: _setZoom,
              ),
            ),
            const Icon(Icons.photo_size_select_large_rounded, color: Colors.white70, size: 20),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: AutoText(context.tr('با دو انگشت (یا اسلایدر) بزرگ و کوچیک کن و بکشش تا جای درست بشینه.', 'Pinch (or use the slider) to resize and drag it into place.'),
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
        ),
      ]),
    );
  }
}
