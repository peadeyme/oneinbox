import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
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

  /// A saved path whose folder moved (iOS changes the app folder on every install):
  /// the same file name in today's photo folder, if it's there.
  static String relocate(String p) {
    if (p.isEmpty || p.startsWith('http') || isRef(p)) return p;
    try {
      if (File(p).existsSync()) return p;
      final d = _dir;
      if (d == null) return p;
      final name = p.split(RegExp(r'[/\\]')).last;
      final here = '$d/$name';
      return File(here).existsSync() ? here : p;
    } catch (_) {
      return p;
    }
  }

  static bool isRef(String x) => x.startsWith('blob:');
  static String shaOfRef(String x) => x.substring(5);

  /// `blob:<sha>` for a photo file on this device; null when the file is gone.
  static String? refOf(String path) {
    // a photo that came from another device keeps the name of the original it is
    // (its bytes are a smaller copy), so it never looks like a new photo
    final name = path.split(RegExp(r'[/\\]')).last;
    final m = RegExp(r'^sync_([0-9a-f]{64})\.jpg$').firstMatch(name);
    if (m != null) {
      if (!File(path).existsSync()) return null;
      _pathOf[m[1]!] = path;
      return 'blob:${m[1]}';
    }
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

  /// Keeps a downloaded photo (opened with the account key, so it's the shop's own); returns its path.
  static Future<String?> save(String sha, List<int> bytes) async {
    final d = _dir;
    if (d == null) return null;
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) || bytes.isEmpty) return null;
    final f = File('$d/sync_$sha.jpg');
    await f.writeAsBytes(bytes, flush: true);
    _pathOf[sha] = f.path;
    wanted.remove(sha);
    return f.path;
  }
}

/// A copy small enough to send (most hosts refuse requests over 1 MB): longest side
/// 1280 px, JPEG, under ~450 KB. Small photos go as they are.
Future<List<int>> shrinkForSync(List<int> bytes) async {
  if (bytes.length <= 450 * 1024) return bytes;
  try {
    return await compute(_shrink, bytes);
  } catch (_) {
    return bytes;
  }
}

List<int> _shrink(List<int> bytes) {
  final im = img.decodeImage(Uint8List.fromList(bytes));
  if (im == null) return bytes;
  final big = im.width > im.height ? im.width : im.height;
  final small = big > 1280 ? (im.width >= im.height ? img.copyResize(im, width: 1280) : img.copyResize(im, height: 1280)) : im;
  var q = 82;
  var out = img.encodeJpg(small, quality: q);
  while (out.length > 450 * 1024 && q > 45) {
    q -= 12;
    out = img.encodeJpg(small, quality: q);
  }
  return out;
}
