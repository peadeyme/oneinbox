import 'dart:io';
import 'dart:ui' as ui;
import 'package:image/image.dart' as img;
import 'package:video_compress/video_compress.dart';

/// Instagram (and WhatsApp) take JPG/PNG photos up to 8MB, MP4/MOV video up
/// to 25MB and AAC/M4A/MP4 audio. This gets a file ready or says why it can't.
class IgMedia {
  static const photoMax = 8 * 1024 * 1024;
  static const otherMax = 25 * 1024 * 1024;

  static String _ext(String p) => p.split('?').first.split('.').last.toLowerCase();

  /// Returns (path to send, error message). Photos that are HEIC/HEIF/WEBP or
  /// too big are re-saved as JPG (max 2048px).
  /// [dm]: a direct message — E10 (21-12): photos go like the Instagram app sends them
  /// (1080 px JPEG), videos at 720p, not the original file (Instagram showed «HD» on ours).
  static Future<(String?, String?)> prepare(String path, {required bool photo, required bool video, required bool audio, bool dm = false}) async {
    final f = File(path);
    if (!await f.exists()) return (null, 'فایل پیدا نشد');
    final size = await f.length();
    final ext = _ext(path);
    if (photo) {
      if (!dm && (ext == 'jpg' || ext == 'jpeg' || ext == 'png') && size <= photoMax) return (path, null);
      final out = await _toJpg(path, max: dm ? 1080 : 2048, quality: dm ? 82 : 88);
      if (out == null) return (null, 'این عکس رو نشد به JPG تبدیل کرد؛ یه عکس JPG یا PNG بفرست.');
      return (out, null);
    }
    if (video) {
      if (!(ext == 'mp4' || ext == 'mov' || ext == 'm4v')) return (null, 'اینستاگرام فقط ویدیوی MP4 یا MOV قبول می‌کنه.');
      var out = path;
      if (dm && (Platform.isAndroid || Platform.isIOS)) {
        try {
          final info = await VideoCompress.compressVideo(path, quality: VideoQuality.Res1280x720Quality, deleteOrigin: false, includeAudio: true);
          final p2 = info?.path;
          if (p2 != null && File(p2).existsSync() && File(p2).lengthSync() < size) out = p2;
        } catch (_) {}
      }
      if (File(out).lengthSync() > otherMax) return (null, 'ویدیو بیشتر از ۲۵ مگه؛ اینستاگرام قبول نمی‌کنه.');
      return (out, null);
    }
    if (audio) {
      if (ext == 'ogg' || ext == 'oga' || ext == 'opus') {
        return (null, 'اینستاگرام صدای OGG رو قبول نمی‌کنه؛ ویس رو از همین‌جا دوباره ضبط کن.');
      }
      if (size > otherMax) return (null, 'فایل صوتی بیشتر از ۲۵ مگه.');
      return (path, null);
    }
    return (null, 'اینستاگرام از طریق API فقط عکس، ویدیو و ویس قبول می‌کنه؛ فایل (PDF، زیپ و…) رو نمی‌شه فرستاد. می‌تونی لینکش رو بفرستی.');
  }

  static Future<String?> _toJpg(String path, {int max = 2048, int quality = 88}) async {
    try {
      final bytes = await File(path).readAsBytes();
      img.Image? im = img.decodeImage(bytes);
      if (im == null) {
        // HEIC: the phone's own decoder (Android 9+, iOS) via the engine
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: max);
        final frame = await codec.getNextFrame();
        final w = frame.image.width, h = frame.image.height;
        final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
        frame.image.dispose();
        if (data == null) return null;
        im = img.Image.fromBytes(width: w, height: h, bytes: data.buffer, numChannels: 4, order: img.ChannelOrder.rgba);
      }
      im = img.bakeOrientation(im);
      if (im.width > max || im.height > max) {
        im = im.width >= im.height ? img.copyResize(im, width: max, interpolation: img.Interpolation.average) : img.copyResize(im, height: max, interpolation: img.Interpolation.average);
      }
      var q = quality;
      var out = img.encodeJpg(im, quality: q);
      while (out.length > photoMax && q > 50) {
        q -= 12;
        out = img.encodeJpg(im, quality: q);
      }
      final dst = '${path.substring(0, path.lastIndexOf('.'))}_ig.jpg';
      await File(dst).writeAsBytes(out);
      return dst;
    } catch (_) {
      return null;
    }
  }
}
