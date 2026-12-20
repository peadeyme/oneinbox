import 'dart:io';
import 'dart:typed_data';

import 'package:opus_dart/opus_dart.dart';

import 'voice_engine.dart';

/// Turns the PCM heard while voice typing (16 kHz mono) into an OGG/Opus voice
/// message — the same kind Telegram, Instagram and WhatsApp play — so «ویس بفرست»
/// sends exactly what you just said, without recording again.
class OggOpusWriter {
  OggOpusWriter._();

  static const _preSkip = 312; // in 48 kHz units

  /// Writes [pcm] (PCM16 little-endian, [rate] Hz mono) to [path]. Returns the seconds.
  /// 20-12: voice messages come at 48 kHz and are coded as «audio» (full band, ~50 kbps —
  /// the 16 kHz «voip» coding sounded muffled next to Telegram's).
  static Future<int> write(Uint8List pcm, String path, {int rate = 16000}) async {
    await VoiceEngine.ensureOpus();
    final frame = rate ~/ 50; // 20 ms
    final samples = Int16List.view(pcm.buffer, pcm.offsetInBytes, pcm.lengthInBytes ~/ 2);
    final enc = SimpleOpusEncoder(sampleRate: rate, channels: 1, application: rate >= 48000 ? Application.audio : Application.voip);
    final out = BytesBuilder(copy: false);
    final serial = DateTime.now().microsecondsSinceEpoch & 0x7fffffff;
    var seq = 0;
    try {
      out.add(_page([_head(rate)], granule: 0, serial: serial, seq: seq++, flags: 0x02));
      out.add(_page([_tags()], granule: 0, serial: serial, seq: seq++, flags: 0));
      final packets = <Uint8List>[];
      var granule = 0;
      for (var at = 0; at < samples.length; at += frame) {
        final f = Int16List(frame);
        final n = (samples.length - at).clamp(0, frame);
        f.setRange(0, n, samples, at);
        packets.add(enc.encode(input: f));
        granule += frame * (48000 ~/ rate); // 48 kHz units
        final last = at + frame >= samples.length;
        if (packets.length == 50 || last) {
          out.add(_page(packets, granule: granule, serial: serial, seq: seq++, flags: last ? 0x04 : 0));
          packets.clear();
        }
      }
    } finally {
      enc.destroy();
    }
    await File(path).writeAsBytes(out.toBytes(), flush: true);
    return (samples.length / rate).round();
  }

  static Uint8List _head(int rate) {
    final b = ByteData(19);
    final tag = 'OpusHead'.codeUnits;
    for (var i = 0; i < 8; i++) {
      b.setUint8(i, tag[i]);
    }
    b.setUint8(8, 1); // version
    b.setUint8(9, 1); // channels
    b.setUint16(10, _preSkip, Endian.little);
    b.setUint32(12, rate, Endian.little);
    b.setInt16(16, 0, Endian.little);
    b.setUint8(18, 0);
    return b.buffer.asUint8List();
  }

  static Uint8List _tags() {
    const vendor = 'inzo';
    final b = BytesBuilder();
    b.add('OpusTags'.codeUnits);
    b.add(_u32(vendor.length));
    b.add(vendor.codeUnits);
    b.add(_u32(0));
    return b.toBytes();
  }

  static Uint8List _u32(int v) => (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List();

  static Uint8List _page(List<Uint8List> packets, {required int granule, required int serial, required int seq, required int flags}) {
    final lacing = <int>[];
    for (final p in packets) {
      var n = p.length;
      while (n >= 255) {
        lacing.add(255);
        n -= 255;
      }
      lacing.add(n);
    }
    final bodyLen = packets.fold<int>(0, (s, p) => s + p.length);
    final page = Uint8List(27 + lacing.length + bodyLen);
    final b = ByteData.sublistView(page);
    page.setAll(0, 'OggS'.codeUnits);
    b.setUint8(4, 0);
    b.setUint8(5, flags);
    b.setUint32(6, granule & 0xffffffff, Endian.little);
    b.setUint32(10, granule >> 32, Endian.little);
    b.setUint32(14, serial, Endian.little);
    b.setUint32(18, seq, Endian.little);
    b.setUint32(22, 0, Endian.little);
    b.setUint8(26, lacing.length);
    page.setAll(27, lacing);
    var at = 27 + lacing.length;
    for (final p in packets) {
      page.setAll(at, p);
      at += p.length;
    }
    b.setUint32(22, _crc(page), Endian.little);
    return page;
  }

  static final _table = () {
    final t = Uint32List(256);
    for (var i = 0; i < 256; i++) {
      var r = i << 24;
      for (var j = 0; j < 8; j++) {
        r = (r & 0x80000000) != 0 ? ((r << 1) ^ 0x04c11db7) : (r << 1);
        r &= 0xffffffff;
      }
      t[i] = r;
    }
    return t;
  }();

  static int _crc(Uint8List d) {
    var c = 0;
    for (final x in d) {
      c = ((c << 8) & 0xffffffff) ^ _table[((c >> 24) & 0xff) ^ x];
    }
    return c;
  }
}
