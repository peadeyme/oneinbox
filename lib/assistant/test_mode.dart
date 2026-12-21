import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Test mode (13-12): every sentence said to the assistant is kept on this phone —
/// the exact audio the speech model got (after the near-voice gate) and what it wrote —
/// so Pedram can send a few to find where hearing goes wrong. Nothing leaves the phone
/// unless you share it yourself. The last 30 are kept.
class AsstTest {
  AsstTest._();
  static final I = AsstTest._();

  bool on = false;
  /// W15 (19-12): "show, don't do" — the assistant goes everywhere and opens everything,
  /// but a card's yes (send, call, note, order change…) is not carried out.
  bool dry = false;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      on = p.getBool('asst_test') ?? false;
      dry = p.getBool('asst_dry') ?? false;
    } catch (_) {}
  }

  Future<void> setDry(bool v) async {
    dry = v;
    try {
      await (await SharedPreferences.getInstance()).setBool('asst_dry', v);
    } catch (_) {}
  }

  Future<void> set(bool v) async {
    on = v;
    try {
      await (await SharedPreferences.getInstance()).setBool('asst_test', v);
    } catch (_) {}
  }

  Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/asst_test');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// [pcm]: 16 kHz mono 16-bit, what the model got. [text]: what it wrote.
  Future<void> keep(Uint8List pcm, String text, String engine) async {
    await load();
    if (!on || pcm.length < 3200) return;
    try {
      final d = await _dir();
      final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      await File('${d.path}/$stamp.wav').writeAsBytes(_wav(pcm), flush: true);
      await File('${d.path}/heard.txt').writeAsString('$stamp.wav\t$engine\t$text\n', mode: FileMode.append, flush: true);
      final wavs = d.listSync().whereType<File>().where((f) => f.path.endsWith('.wav')).toList()..sort((a, b) => a.path.compareTo(b.path));
      for (final f in wavs.take((wavs.length - 30).clamp(0, 1000))) {
        f.deleteSync();
      }
    } catch (_) {}
  }

  /// RT7: a line in heard.txt (timings).
  Future<void> note(String line) async {
    if (!on) return;
    try {
      final d = await _dir();
      await File('${d.path}/heard.txt').writeAsString('${DateTime.now().toIso8601String()}\t$line\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  Future<int> count() async {
    try {
      return (await _dir()).listSync().where((f) => f.path.endsWith('.wav')).length;
    } catch (_) {
      return 0;
    }
  }

  /// The share sheet with every kept sentence (audio + the list of what was written).
  Future<void> share(BuildContext context) async {
    final d = await _dir();
    final files = d.listSync().whereType<File>().where((f) => f.path.endsWith('.wav') || f.path.endsWith('.txt')).map((f) => XFile(f.path)).toList();
    if (files.isEmpty) return;
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(files: files, sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size));
  }

  Future<void> clear() async {
    try {
      final d = await _dir();
      for (final f in d.listSync()) {
        f.deleteSync();
      }
    } catch (_) {}
  }

  static Uint8List _wav(Uint8List pcm) {
    final h = ByteData(44);
    void s(int o, String t) {
      for (var i = 0; i < 4; i++) {
        h.setUint8(o + i, t.codeUnitAt(i));
      }
    }

    s(0, 'RIFF');
    h.setUint32(4, 36 + pcm.length, Endian.little);
    s(8, 'WAVE');
    s(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, 1, Endian.little);
    h.setUint32(24, 16000, Endian.little);
    h.setUint32(28, 32000, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    s(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    return Uint8List.fromList([...h.buffer.asUint8List(), ...pcm]);
  }
}
