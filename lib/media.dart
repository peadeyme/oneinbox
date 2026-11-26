import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Photos you send or keep in the media library are copied into the app's
/// own folder, so they survive after the system clears temporary files.
class Media {
  static String _docs = '';

  static Future<void> init() async {
    try {
      _docs = (await getApplicationDocumentsDirectory()).path;
    } catch (_) {}
  }

  /// iOS moves the app folder on updates — re-point stored paths to the current one.
  static String resolve(String path) {
    if (File(path).existsSync() || _docs.isEmpty) return path;
    final name = path.split('/').last;
    // Instagram / WhatsApp media lives in its own sub-folder
    if (path.contains('/inzo_social/')) return '$_docs/inzo_social/$name';
    return '$_docs/$name';
  }

  /// The app's documents folder ('' before [init]).
  static String get docs => _docs;

  static Future<String?> pick({bool camera = false}) async {
    try {
      final x = await ImagePicker().pickImage(source: camera ? ImageSource.camera : ImageSource.gallery, imageQuality: 85, maxWidth: 2000);
      if (x == null) return null;
      if (_docs.isEmpty) return x.path;
      final name = 'inzo_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final f = await File(x.path).copy('$_docs/$name');
      return f.path;
    } catch (_) {
      return null;
    }
  }

  static int sizeOf(Iterable<String> paths) {
    var total = 0;
    for (final p in paths) {
      try {
        final f = File(resolve(p));
        if (f.existsSync()) total += f.lengthSync();
      } catch (_) {}
    }
    return total;
  }
}

String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
