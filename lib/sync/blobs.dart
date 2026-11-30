import 'dart:io';

import 'package:crypto/crypto.dart' as hashes;
import 'package:path_provider/path_provider.dart';

/// Product photos between devices. On the wire a photo is `blob:<sha256 of the file>`;
/// on each device it's a file. A photo that hasn't arrived yet stays `blob:…` in the
/// product (shown as an empty tile) until it's downloaded, so a device never sends a
/// product without the photos another device added.
class SyncBlobs {
  static String? _dir;

  /// path → (size, modified, sha): the hash of a file is worked out once.
  static final _shaOf = <String, (int, int, String)>{};

  /// sha → a file on this device with exactly those bytes.
  static final _pathOf = <String, String>{};

  /// Photos another device added that this one still has to fetch.
  static final wanted = <String>{};

  static Future<void> init() async {
    if (_dir != null) return;
    try {
      final d = Directory('${(await getApplicationDocumentsDirectory()).path}/store');
      if (!d.existsSync()) d.createSync(recursive: true);
      _dir = d.path;
    } catch (_) {}
  }

  static bool isRef(String x) => x.startsWith('blob:');
  static String shaOfRef(String x) => x.substring(5);

  /// `blob:<sha>` for a photo file on this device; null when the file is gone.
  static String? refOf(String path) {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final st = f.statSync();
      final m = st.modified.millisecondsSinceEpoch;
      final c = _shaOf[path];
      if (c != null && c.$1 == st.size && c.$2 == m) return 'blob:${c.$3}';
      final sha = hashes.sha256.convert(f.readAsBytesSync()).toString();
      _shaOf[path] = (st.size, m, sha);
      _pathOf[sha] = path;
      return 'blob:$sha';
    } catch (_) {
      return null;
    }
  }

  /// The file for a photo, if it's on this device.
  static String? localFor(String sha) {
    final p = _pathOf[sha];
    if (p != null && File(p).existsSync()) return p;
    final d = _dir;
    if (d == null) return null;
    final f = File('$d/sync_$sha.jpg');
    if (f.existsSync()) {
      _pathOf[sha] = f.path;
      return f.path;
    }
    return null;
  }

  /// Keeps a downloaded photo; returns its path.
  static Future<String?> save(String sha, List<int> bytes) async {
    final d = _dir;
    if (d == null) return null;
    // only what really is that photo
    if (hashes.sha256.convert(bytes).toString() != sha) return null;
    final f = File('$d/sync_$sha.jpg');
    await f.writeAsBytes(bytes, flush: true);
    _pathOf[sha] = f.path;
    wanted.remove(sha);
    return f.path;
  }
}
