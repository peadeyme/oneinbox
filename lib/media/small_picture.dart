import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

/// A picture made small (base64), for the AI to look at: big enough to tell products apart, never
/// the original. Null when it can't be opened.
Future<String?> smallPicture(String path, {int max = 900}) async {
  try {
    final bytes = await File(path).readAsBytes();
    final buf = await ui.ImmutableBuffer.fromUint8List(bytes);
    final d = await ui.ImageDescriptor.encoded(buf);
    final wide = d.width >= d.height;
    final codec = await d.instantiateCodec(targetWidth: wide && d.width > max ? max : null, targetHeight: !wide && d.height > max ? max : null);
    final frame = await codec.getNextFrame();
    final out = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    d.dispose();
    buf.dispose();
    if (out == null || out.lengthInBytes > 3 * 1024 * 1024) return null;
    return base64Encode(out.buffer.asUint8List());
  } catch (_) {
    return null;
  }
}
