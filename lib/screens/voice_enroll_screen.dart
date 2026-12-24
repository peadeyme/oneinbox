import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../media/dictation.dart';
import '../media/shenava_stt.dart';
import '../media/voice_print.dart';
import '../assistant/companion.dart';
import '../ops.dart';
import '../media_widgets.dart' show audioForPlayback, audioForRecording, micPermission;
import '../server.dart';
import '../settings_kit.dart';
import '../theme.dart';
import '../widgets.dart';

/// V1 + V2 (17-12): «صدای من». Three sentences — different for every person — read once;
/// the assistant learns your voice (kept on this phone only) and from then on acts only on
/// your voice. The three recordings, with what Shenava heard, also go to Inzo's server to
/// make Shenava better (said on this screen, and in the terms on inzo.chat).
class VoiceEnrollScreen extends StatefulWidget {
  const VoiceEnrollScreen({super.key});

  @override
  State<VoiceEnrollScreen> createState() => _VoiceEnrollScreenState();
}

class _VoiceEnrollScreenState extends State<VoiceEnrollScreen> {
  final _lines = VoicePrint.pick();
  final _takes = <Uint8List>[];
  final _embs = <List<double>>[];
  int _at = 0;
  bool _rec = false;
  bool _busy = false;
  String _heard = '';
  double _level = 0;
  String? _msg;

  @override
  void initState() {
    super.initState();
    // 19-12: the assistant can't be listening while you teach it your voice (one mic)
    if (Companion.I.on) {
      Companion.resumeAfterVoice = true;
      unawaited(Companion.I.stop());
    }
    unawaited(VoicePrint.I.fetch());
  }

  @override
  void dispose() {
    // the mic is let go first, then the assistant (if it was on) comes back by itself
    unawaited((_rec ? Dictation.I.cancel() : Future<void>.value()).then((_) => Companion.I.resumeIfPaused()));
    super.dispose();
  }

  /// V2: these recordings help Inzo’s own speech recognition; the person can say no, here.
  bool _share = true;

  Future<void> _tap() async {
    final fa = context.isFa;
    if (_busy) return;
    if (!ShenavaStt.I.ready) {
      setState(() => _msg = fa ? 'اول «تایپ صوتی روی گوشی» رو دانلود کن (تنظیمات › تایپ صوتی).' : 'First download on-phone voice typing (Settings › Voice typing).');
      return;
    }
    if (!_rec) {
      if (!await micPermission()) return;
      await audioForRecording();
      final ok = await Dictation.I.start('fa', onWords: (t) {
        if (mounted) setState(() => _heard = t);
      }, onLevel: (l) {
        if (mounted) setState(() => _level = l);
      });
      if (!ok || !Dictation.I.hasAudio) {
        await Dictation.I.cancel();
        await audioForPlayback();
        if (!mounted) return;
        setState(() => _msg = fa ? 'میکروفون شروع نشد؛ یه بار دیگه بزن.' : 'The mic didn’t start; tap again.');
        return;
      }
      setState(() {
        _rec = true;
        _heard = '';
        _msg = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _rec = false;
    });
    final heard = await Dictation.I.stop();
    final pcm = Dictation.I.heardPcm;
    await audioForPlayback();
    if (!mounted) return;
    if (pcm.length < 16000 * 2) {
      setState(() {
        _busy = false;
        _msg = fa ? 'خیلی کوتاه بود؛ کل جمله رو بخون.' : 'Too short — read the whole sentence.';
      });
      return;
    }
    // X7: the voice is learnt from each sentence right away — if this one can't be used,
    // say why and read the same sentence again (nothing read before is lost)
    if (VoicePrint.I.state.value != 'ready') await VoicePrint.I.fetch();
    final e = await VoicePrint.I.embed(pcm);
    if (!mounted) return;
    if (e == null) {
      final why = VoicePrint.I.lastError;
      Ops.event('voiceprint', k: 'take_fail', v: why);
      setState(() {
        _busy = false;
        _msg = switch (why) {
          'bad_file' => fa ? 'فایل مدل صدا روی گوشی خراب بود و دانلود دوباره نشد؛ اینترنت رو چک کن و همین جمله رو دوباره بخون.' : 'The voice model file was damaged and couldn’t be fetched again; check the internet and read this sentence again.',
          'no_model' => fa ? 'مدل شناخت صدا هنوز دانلود نشده؛ اینترنت رو چک کن و همین جمله رو دوباره بخون.' : 'The voice model isn’t downloaded yet; check the internet and read this sentence again.',
          'short' => fa ? 'صدای کافی نشنیدم؛ همین جمله رو کمی بلندتر و کامل بخون.' : 'Not enough voice; read this sentence again, a bit louder.',
          _ => fa ? 'این یکی درست ضبط نشد؛ همین جمله رو دوباره بخون.\n(کد برای پشتیبانی: $why)' : 'That one didn’t record well; read this sentence again.\n(code for support: $why)',
        };
      });
      return;
    }
    _embs.add(e);
    _takes.add(pcm);
    if (_share) unawaited(_send(pcm, _lines[_at], heard));
    _msg = null;
    _at++;
    if (_at < _lines.length) {
      setState(() {
        _busy = false;
        _heard = '';
      });
      return;
    }
    // all three: keep the voice (saved before this screen closes)
    final ok = await VoicePrint.I.enrollFrom(_embs);
    Ops.event('voiceprint', k: ok ? 'enrolled' : 'save_fail');
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      toast(context, fa ? 'صدات رو یاد گرفتم؛ از این به بعد فقط به صدای خودت گوش می‌دم.' : 'Got your voice — from now on I only listen to you.');
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _msg = fa ? 'ذخیره نشد؛ یه بار دیگه آخرین جمله رو بخون.' : 'Couldn’t save; read the last sentence again.';
        _at = _lines.length - 1;
        if (_embs.isNotEmpty) _embs.removeLast();
        if (_takes.isNotEmpty) _takes.removeLast();
      });
    }
  }

  /// V2: the recording + the sentence + what Shenava heard → Inzo's server (training data).
  Future<void> _send(Uint8List pcm, String expected, String heard) async {
    try {
      final d = (await getTemporaryDirectory()).path;
      final f = File('$d/enroll_${DateTime.now().millisecondsSinceEpoch}.wav');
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
      await f.writeAsBytes([...h.buffer.asUint8List(), ...pcm], flush: true);
      await Server.upload('/assistant/voice-sample', f.path, fields: {'expected': expected, 'heard': heard});
      try {
        f.deleteSync();
      } catch (_) {}
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final dir = fa ? TextDirection.rtl : TextDirection.ltr;
    final done = _at >= _lines.length;
    return Scaffold(
      appBar: AppBar(title: Text(fa ? 'صدای من' : 'My voice')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Text(
              fa
                  ? 'این ۳ جمله رو بخون تا دستیار صدات رو بشناسه. بعد از این فقط به صدای خودت عمل می‌کنه؛ صدای بقیه، رادیو یا ماشین رو نادیده می‌گیره.'
                  : 'Read these 3 sentences so the assistant knows your voice. After that it acts only on your voice — other people, the radio or the car are ignored.',
              textDirection: dir,
              style: TextStyle(fontSize: 15, height: 1.6, color: C.text2),
            ),
            const SizedBox(height: 18),
            for (var i = 0; i < _lines.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: i == _at ? C.accent.withValues(alpha: 0.10) : C.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: i == _at ? C.accent : C.line),
                ),
                child: Row(textDirection: dir, children: [
                  Icon(i < _at ? Icons.check_circle_rounded : Icons.record_voice_over_rounded, color: i < _at ? const Color(0xFF22A06B) : (i == _at ? C.accent : C.sub), size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_lines[i], textDirection: TextDirection.rtl, style: TextStyle(fontSize: 17, fontWeight: i == _at ? FontWeight.w700 : FontWeight.w500, height: 1.5))),
                ]),
              ),
            if (_rec && _heard.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_heard, textDirection: TextDirection.rtl, style: TextStyle(fontSize: 14, color: C.sub)),
              ),
            if (_msg != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_msg!, textDirection: dir, style: const TextStyle(fontSize: 14, color: Color(0xFFC2342E))),
              ),
            const SizedBox(height: 22),
            if (!done)
              Center(
                child: GestureDetector(
                  onTap: _tap,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: 84 + (_rec ? _level * 22 : 0),
                    height: 84 + (_rec ? _level * 22 : 0),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: _rec ? const Color(0xFFE5484D) : C.accent),
                    child: _busy
                        ? const Padding(padding: EdgeInsets.all(28), child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                        : Icon(_rec ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 38),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Center(
              child: Text(
                _rec ? (fa ? 'بخون، بعد بزن تا تموم بشه' : 'Read it, then tap to finish') : (fa ? 'بزن و جمله‌ی ${_at + 1} رو بخون' : 'Tap and read sentence ${_at + 1}'),
                style: TextStyle(fontSize: 14, color: C.text2),
              ),
            ),
            const SizedBox(height: 26),
            // V2: said plainly where the user records
            Text(
              fa
                  ? 'صدات فقط روی همین گوشی شناخته می‌شه. اگه گزینه‌ی پایین روشن باشه، این ۳ ضبط و متنشون برای بهتر شدن تشخیص گفتار اینزو (شنوا) به سرور اینزو فرستاده می‌شن؛ هر وقت خواستی از «فقط صدای من» پاکشون کن.'
                  : 'Your voice is recognised on this phone only. With the switch below on, these 3 recordings and their text go to Inzo’s server to improve Inzo’s speech recognition (Shenava); delete them any time in “Only my voice”.',
              textDirection: dir,
              style: TextStyle(fontSize: 12, height: 1.6, color: C.sub),
            ),
            Row(children: [
              Switch.adaptive(value: _share, onChanged: _rec || _busy ? null : (v) => setState(() => _share = v)),
              const SizedBox(width: 8),
              Expanded(child: Text(fa ? 'ضبط‌هام به بهتر شدن اینزو کمک کنه' : 'Let my recordings help improve Inzo', textDirection: dir, style: TextStyle(fontSize: 14, color: C.ink))),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Settings row: «صدای من» — learnt or not, and «only my voice» on/off.
class VoicePrintTile extends StatelessWidget {
  const VoicePrintTile({super.key});

  @override
  Widget build(BuildContext context) {
    final fa = context.isFa;
    final v = VoicePrint.I;
    return STile(
      icon: Icons.record_voice_over_rounded,
      color: const Color(0xFF7C69F0),
      title: fa ? 'فقط صدای من' : 'Only my voice',
      value: !v.enrolled ? (fa ? 'یاد بده (۳ جمله)' : 'Teach it (3 sentences)') : (v.on ? (fa ? 'روشن' : 'On') : (fa ? 'خاموش' : 'Off')),
      onTap: () async {
        if (!v.enrolled) {
          await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const VoiceEnrollScreen()));
          (context as Element).markNeedsBuild();
          return;
        }
        final a = await showModalBottomSheet<String>(
          context: context,
          builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(title: Text(v.on ? (fa ? 'خاموشش کن' : 'Turn off') : (fa ? 'روشنش کن' : 'Turn on')), onTap: () => Navigator.of(c).pop('toggle')),
              ListTile(title: Text(fa ? 'دوباره یاد بده' : 'Teach again'), onTap: () => Navigator.of(c).pop('again')),
              ListTile(title: Text(fa ? 'ضبط‌هام رو از سرور اینزو پاک کن' : 'Delete my recordings from Inzo’s server'), onTap: () => Navigator.of(c).pop('wipe')),
              ListTile(title: Text(fa ? 'صدام رو فراموش کن' : 'Forget my voice', style: TextStyle(color: C.red)), onTap: () => Navigator.of(c).pop('forget')),
            ]),
          ),
        );
        if (!context.mounted) return;
        if (a == 'toggle') await v.setOn(!v.on);
        if (a == 'forget') {
          await v.forget();
          await v.setOn(false);
        }
        if (a == 'wipe' || a == 'forget') {
          try {
            await Server.call('DELETE', '/assistant/voice-sample');
            if (context.mounted) toast(context, fa ? 'پاک شد' : 'Deleted');
          } catch (_) {
            if (context.mounted) toast(context, fa ? 'به سرور نرسید؛ دوباره امتحان کن' : 'Couldn’t reach the server; try again');
          }
        }
        if (a == 'again' && context.mounted) await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const VoiceEnrollScreen()));
        if (context.mounted) (context as Element).markNeedsBuild();
      },
    );
  }
}
