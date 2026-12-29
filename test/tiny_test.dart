import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inzo/media/name_bias.dart';
import 'package:inzo/media/shenava_stt.dart';
import 'package:inzo/media/tiny_asr.dart';

/// 0.89 (29-12): TinyASR behind voice typing: the real library, the real model, a real sentence.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const here = 'build/tinyasr';
  final pcm = File('test/fixtures/fa_fleurs.pcm').readAsBytesSync();
  final ready = File('$here/${TinyAsr.modelFile}').existsSync();
  final skip = ready ? null : 'the library and model are fetched by check.yml';

  Float32List samples() {
    final d = ByteData.sublistView(pcm);
    return Float32List.fromList([for (var i = 0; i + 1 < pcm.length; i += 2) d.getInt16(i, Endian.little) / 32768]);
  }

  test('it reads the sentence, on its own and while being said', () {
    final m = TinyModel.load('$here/${TinyAsr.modelFile}', '$here/${TinyAsr.vadFile}');
    final t = m.read(samples());
    for (final w in ['گزارش', 'تلویزیونی', 'دود سفید', 'کارخانه']) {
      expect(t, contains(w));
    }
    expect(m.read(samples(), quick: true, names: 'اینزو، مریم'), contains('کارخانه'));
    expect(m.read(Float32List(16000)).trim(), isEmpty); // a second of nothing
    for (var i = 0; i < 20; i++) {
      m.read(samples());
    }
    m.free();
  }, skip: skip);

  test('a broken model file gives its reason, never a crash', () {
    final f = File('${Directory.systemTemp.createTempSync().path}/x.tzf')..writeAsBytesSync(Uint8List(5000));
    expect(() => TinyModel.load(f.path, '$here/${TinyAsr.vadFile}'), throwsStateError);
  }, skip: skip);

  test('in the app: a voice message through it; the panel\'s switch puts it aside', () async {
    final dir = Directory.systemTemp.createTempSync();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (c) async => dir.path);
    final d = Directory('${dir.path}/tinyasr')..createSync();
    for (final f in TinyAsr.files) {
      File('$here/$f').copySync('${d.path}/$f');
    }
    final m = ShenavaStt.I;
    await m.check();
    expect([m.tiny, m.ready], [false, false]); // no «ver»: not whole
    File('${d.path}/ver').writeAsStringSync('1');
    await m.check();
    expect([m.tiny, m.ready, m.have], [true, true, 1]);
    final t = await m.transcribePcm(pcm);
    expect(t, contains('کارخانه'));
    expect(t, isNot(endsWith('.')));
    await TinyAsr.configure({'on': false, 'v': 1, 'sizes': {for (final f in TinyAsr.files) f: 200000}});
    await m.check();
    expect([m.tiny, m.ready, TinyAsr.wanted], [false, false, false]);
    await TinyAsr.configure({'on': true, 'v': 2, 'sizes': {for (final f in TinyAsr.files) f: 200000}});
    await m.check();
    expect([m.tiny, await m.outdated()], [true, true]);
    await m.remove();
    expect(File('${d.path}/${TinyAsr.modelFile}').existsSync(), false);
  }, skip: skip);

  group('its marks', () {
    List<String> w(String s, {bool marks = true}) => ShenavaStt.wordsOf(s, marks: marks);
    test('numbers and names are read between them', () {
      expect(w('دسته دو، شماره بیست و سه.'), ['دسته', 'دو،', 'شماره', '۲۳.']);
      expect(w('سلام خوبی؟ آره'), ['سلام', 'خوبی؟', 'آره']);
      NameBias.source = () => ['صبحان احمدی'];
      NameBias.refresh();
      expect(w('پی‌وی سبحان، باز کن').contains('صبحان،'), isTrue);
      NameBias.source = null;
      NameBias.refresh();
    });
    test('the assistant gets words only', () => expect(w('دسته دو، باز کن.', marks: false).join(' '), isNot(matches('[،.]'))));
    test('no full stop at the end of a message', () => expect(ShenavaStt.noDot('سلام، خوبی. مرسی.'), 'سلام، خوبی. مرسی'));
    test('nothing in, nothing out', () => expect(w(' ، . '), isEmpty));
  });
}
