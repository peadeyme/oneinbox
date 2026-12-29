import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inzo/media/voice_model.dart';
import 'package:inzo/media/voice_words.dart';

void main() {
  group('its voice', () {
    test('fades in and out, and is never past the top', () {
      final x = Float32List.fromList([for (var i = 0; i < 24000; i++) i.isEven ? 0.3 : -0.3]);
      final d = ByteData.sublistView(PhoneVoice.wav(x, 24000));
      expect(d.getInt16(44, Endian.little).abs(), lessThan(400));
      expect(d.getInt16(d.lengthInBytes - 2, Endian.little).abs(), lessThan(400));
      expect(d.getInt16(44 + 24000, Endian.little).abs(), inInclusiveRange(28000, 31200));
    });

    test('only fixed answers are kept, nothing with a name or a number', () {
      expect(PhoneVoice.fixed.keys, contains('باشه'));
      for (final x in PhoneVoice.fixed.keys) {
        expect(RegExp(r'\d|[۰-۹]').hasMatch(x), isFalse, reason: x);
      }
      expect(PhoneVoice.fixed.containsKey('چت سارا رو باز کردم'), isFalse);
    });

    test('one switch to playing, no second loudness', () {
      final e = File('lib/media/voice_engine.dart').readAsStringSync();
      expect(e, isNot(contains('LoudnessEnhancer')));
      expect(File('lib/assistant/companion.dart').readAsStringSync(), contains("kind: 'assistant', ready: true"));
    });

    test('nothing is joined where people don\'t join it', () {
      expect(spokenReading('مانتوی کرم رنگ سایز چهل', 'mAnto-ye kerem-e rang-e sAyz-e Cehel'), 'mAnto-ye kerem rang sAyz Cehel');
      expect(spokenReading('سایز رو بگو', 'sAyz-e ro begu'), 'sAyz ro begu');
      expect(spokenReading('قیمت مانتو', 'qeymat-e mAnto'), 'qeymat-e mAnto');
    });
  });
}
