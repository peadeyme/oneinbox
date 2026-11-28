import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ogg_opus_player/ogg_opus_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../app_state.dart';
import '../media/voice_engine.dart';
import '../media_widgets.dart' show audioForPlayback, audioForRecording;
import '../screens/chat_screen.dart';
import '../server.dart' show ApiError;
import '../theme.dart';
import '../tools.dart';
import '../widgets.dart';
import 'brain.dart';

/// Inzo's assistant. Hold the bottom bar (or tap ✦ in a chat): a ripple spreads
/// from your finger, the screen behind blurs and sinks a little, and glass cards
/// rise from the bottom — what you said, then the answer. Anything that would
/// change something (sending a message…) waits for your "yes". Tap the blurred
/// area to close. It never wakes up by voice.
class VoiceAssistant {
  VoiceAssistant._();

  static _AssistantOverlayState? _live;

  /// The chat on screen (set by the open chat), so "send him …" knows who.
  static String? chatId;

  static bool get isOpen => _live != null;

  /// [origin]: where the finger is (the ripple starts there). [hold]: it listens
  /// while the finger stays down and answers when it's lifted.
  static Future<void> open(BuildContext context, {Offset? origin, bool hold = false, bool inChat = false}) async {
    if (_live != null) return;
    HapticFeedback.mediumImpact();
    final size = MediaQuery.sizeOf(context);
    await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      opaque: false,
      barrierColor: null,
      transitionDuration: const Duration(milliseconds: 520),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, a, __) => _AssistantOverlay(
        intro: a,
        origin: origin ?? Offset(size.width / 2, size.height - 60),
        hold: hold,
        chatId: inChat ? chatId : null,
      ),
    ));
  }

  /// The finger left the bottom bar: stop listening and answer.
  static void release() => _live?._release();
}

class _Exchange {
  _Exchange(this.asked, this.fa);
  final String asked;
  final bool fa; // the language you spoke
  AsstReply? reply;
  String spoken = ''; // what was (or will be) said out loud
  String? done; // what happened after "yes"
  bool busy = false;
  bool declined = false;
}

class _AssistantOverlay extends StatefulWidget {
  const _AssistantOverlay({required this.intro, required this.origin, required this.hold, this.chatId});

  final Animation<double> intro;
  final Offset origin;
  final bool hold;
  final String? chatId;

  @override
  State<_AssistantOverlay> createState() => _AssistantOverlayState();
}

class _AssistantOverlayState extends State<_AssistantOverlay> with TickerProviderStateMixin {
  late final _ripple = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  final _stt = SpeechToText();
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  bool _sttReady = false;
  String? _locale;
  bool _listening = false;
  bool _typing = false;
  String _heard = '';
  double _level = 0;
  String? _note; // "can't hear Persian on this phone…"
  final _talk = <_Exchange>[];
  bool _holding = false;

  // listening through Inzo's server (works in Persian on every phone)
  OggOpusRecorder? _rec;
  String? _recPath;
  final _recWatch = Stopwatch();
  Timer? _recLimit;
  Timer? _meter;
  bool _thinking = false;
  bool _starting = false; // the recorder is opening
  bool _stopAsap = false; // …and the finger already left

  // how loud you are, read from how fast the recording grows (Opus spends more bytes on voice)
  int _lastSize = 0;
  final _sizes = <(int, int)>[]; // (ms, bytes) over the last second
  int _flat = 0; // ticks without growth (then we just animate)
  bool _sizeWorks = false;
  bool _spoke = false;
  int _quiet = 0;

  // the text while you're still speaking (small pieces sent to the server)
  Timer? _liveTick;
  bool _liveBusy = false;
  bool _liveOff = false;
  int _liveGen = 0;
  int _liveSize = 0;

  // the mascot
  late final _life = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  DateTime? _confusedAt;
  _Exchange? _speakingEx;

  bool get fa => context.isFa;

  /// The language on screen: the one you last spoke in (the app's language before that).
  bool get _uiFa => _talk.isNotEmpty ? _talk.last.fa : context.isFa;
  String _l(String f, String e) => _uiFa ? f : e;

  @override
  void initState() {
    super.initState();
    VoiceAssistant._live = this;
    _holding = widget.hold;
    _ripple.forward();
    if (VoiceEngine.I.playing) VoiceEngine.I.pause();
    VoiceEngine.I.addListener(_engine);
    WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  bool _wasTalking = false;

  void _engine() {
    if (!mounted) return;
    final e = VoiceEngine.I;
    final talking = e.currentKind == 'assistant' && e.playing;
    final finished = e.currentKind != 'assistant' && _speakingEx != null;
    if (talking != _wasTalking || finished) {
      _wasTalking = talking;
      setState(() {
        if (finished) _speakingEx = null;
      });
    }
  }

  bool get _speaking => VoiceEngine.I.currentKind == 'assistant' && VoiceEngine.I.playing;

  @override
  void dispose() {
    if (VoiceAssistant._live == this) VoiceAssistant._live = null;
    VoiceEngine.I.removeListener(_engine);
    _recLimit?.cancel();
    _meter?.cancel();
    _liveTick?.cancel();
    final r = _rec;
    _rec = null;
    if (r != null) {
      r.stop().whenComplete(r.dispose);
      audioForPlayback();
    }
    _hush();
    _stt.cancel();
    _ripple.dispose();
    _life.dispose();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ───────────── listening ─────────────

  Future<bool> _prepare() async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(onStatus: _onStatus, onError: (e) {
        if (!mounted) return;
        setState(() {
          _listening = false;
          if (_heard.isEmpty) _note = _l('صدات رو نشنیدم؛ دوباره بگو یا بنویس', 'I didn’t hear you — try again or type');
        });
      });
    } catch (_) {
      _sttReady = false;
    }
    if (!_sttReady) return false;
    try {
      final want = fa ? 'fa' : 'en';
      final all = await _stt.locales();
      final hit = all.where((l) => l.localeId.toLowerCase().startsWith(want)).toList();
      _locale = hit.isEmpty ? null : hit.first.localeId;
    } catch (_) {}
    return true;
  }

  Future<void> _listen() async {
    if (!mounted) return;
    setState(() {
      _note = null;
      _heard = '';
      _typing = false;
    });
    _hush();
    if (Tools.voiceText) {
      await _recordStart();
      return;
    }
    final ok = await _prepare();
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _note = _l('برای گوش دادن، به میکروفون و تشخیص گفتار اجازه بده؛ یا بنویس', 'Allow the microphone and speech recognition — or type');
        _typing = true;
      });
      _focus.requestFocus();
      return;
    }
    if (_locale == null && fa) {
      setState(() {
        _note = 'تشخیص گفتار فارسی روی این گوشی فعال نیست؛ بنویس (یا از تنظیمات گوشی، زبان دیکته رو اضافه کن)';
        _typing = true;
      });
      _focus.requestFocus();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _listening = true);
    _ripple.repeat();
    try {
      await _stt.listen(
        onResult: _onResult,
        localeId: _locale,
        listenFor: const Duration(seconds: 40),
        pauseFor: Duration(seconds: _holding ? 8 : 2),
        onSoundLevelChange: (l) {
          if (mounted) setState(() => _level = ((l + 2) / 12).clamp(0.0, 1.0));
        },
        listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true, listenMode: ListenMode.dictation),
      );
    } catch (_) {
      if (mounted) setState(() => _listening = false);
    }
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted) return;
    setState(() => _heard = r.recognizedWords);
    if (r.finalResult) _finish();
  }

  void _onStatus(String s) {
    if (!mounted) return;
    if ((s == 'done' || s == 'notListening') && _listening) {
      // the recogniser stopped by itself (silence): answer what was heard
      Future<void>.delayed(const Duration(milliseconds: 250), _finish);
    }
  }

  // ── recording for the server (any language, it figures out which) ──

  Future<void> _recordStart() async {
    if (_rec != null || _starting) return;
    _starting = true;
    _stopAsap = false;
    try {
      if (VoiceEngine.I.playing) await VoiceEngine.I.pause();
      await audioForRecording();
      final dir = await getTemporaryDirectory();
      _recPath = '${dir.path}/asst_${DateTime.now().millisecondsSinceEpoch}.ogg';
      if (!mounted) return;
      _rec = OggOpusRecorder(_recPath!);
      _rec!.start();
      _recWatch
        ..reset()
        ..start();
      HapticFeedback.mediumImpact();
      setState(() {
        _listening = true;
        _heard = '';
      });
      _ripple.repeat();
      _lastSize = 0;
      _sizes.clear();
      _flat = 0;
      _sizeWorks = false;
      _spoke = false;
      _quiet = 0;
      _meter?.cancel();
      _meter = Timer.periodic(const Duration(milliseconds: 110), (_) => _measure());
      _liveGen++;
      _liveSize = 0;
      _liveTick?.cancel();
      if (!_liveOff) _liveTick = Timer.periodic(const Duration(milliseconds: 1400), (_) => _livePiece());
      // when the finger stays down, up to half a minute; after a tap, up to 20 s
      _recLimit?.cancel();
      _recLimit = Timer(Duration(seconds: _holding ? 30 : 20), _recordStop);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _note = _l('میکروفون در دسترس نیست؛ بنویس', 'The microphone isn’t available — type instead');
        _typing = true;
      });
      _focus.requestFocus();
    } finally {
      _starting = false;
    }
    // the finger left while the recorder was opening
    if (_stopAsap && _rec != null) {
      _stopAsap = false;
      _recordStop();
    }
  }

  /// Loudness from how fast the file grows over the last second (Opus spends far
  /// more bytes on a voice than on silence). If it doesn't grow until the end, a gentle pulse.
  void _measure() {
    if (!mounted || _rec == null || _recPath == null) return;
    var size = 0;
    try {
      size = File(_recPath!).lengthSync();
    } catch (_) {}
    final now = _recWatch.elapsedMilliseconds;
    _sizes.add((now, size));
    while (_sizes.length > 2 && now - _sizes.first.$1 > 1200) {
      _sizes.removeAt(0);
    }
    if (size > _lastSize) {
      _sizeWorks = true;
      _flat = 0;
    } else {
      _flat++;
    }
    _lastSize = size;
    double lvl;
    double? rate; // bytes a second
    final span = now - _sizes.first.$1;
    if (_sizeWorks && _flat < 14 && span >= 500) {
      rate = (size - _sizes.first.$2) * 1000 / span;
      lvl = ((rate - 900) / 2600).clamp(0.0, 1.0);
    } else {
      final t = DateTime.now().millisecondsSinceEpoch / 1000;
      lvl = 0.25 + 0.3 * (0.5 + 0.5 * math.sin(t * 7)) + 0.15 * (0.5 + 0.5 * math.sin(t * 13.3));
    }
    setState(() => _level = _level * 0.5 + lvl * 0.5);
    // after a tap (not holding): stop by itself once you've spoken and gone quiet for ~1.8 s
    if (rate != null && !_holding) {
      if (rate > 2200) {
        _spoke = true;
        _quiet = 0;
      } else if (_spoke && rate < 1300 && ++_quiet >= 16) {
        _recordStop();
      }
    }
  }

  /// Send what's been recorded so far, to show the words while you're speaking.
  Future<void> _livePiece() async {
    if (_liveBusy || _liveOff || _rec == null || _recPath == null) return;
    final gen = _liveGen;
    try {
      final f = File(_recPath!);
      final size = f.lengthSync();
      if (size < 3000 || size - _liveSize < 1500) return;
      _liveBusy = true;
      _liveSize = size;
      final copy = '${_recPath!}.live.ogg';
      await File(copy).writeAsBytes(await f.readAsBytes(), flush: true);
      final text = await Tools.transcribe('asst_live', copy, language: '', keep: false, live: true);
      if (!mounted || gen != _liveGen || _rec == null) return;
      setState(() => _heard = text);
    } on ApiError catch (e) {
      if (e.status == 429 || e.status == 403) _liveOff = true;
    } catch (_) {
    } finally {
      _liveBusy = false;
    }
  }

  Future<void> _recordStop() async {
    final r = _rec;
    if (r == null) {
      if (_starting) _stopAsap = true;
      return;
    }
    _rec = null;
    _liveGen++;
    _recLimit?.cancel();
    _meter?.cancel();
    _liveTick?.cancel();
    _recWatch.stop();
    try {
      await r.stop();
    } catch (_) {}
    r.dispose();
    await audioForPlayback();
    if (!mounted) return;
    _ripple.stop();
    _ripple.animateTo(1, duration: const Duration(milliseconds: 500));
    final short = _recWatch.elapsedMilliseconds < 700;
    HapticFeedback.selectionClick();
    setState(() {
      _listening = false;
      _level = 0;
      _thinking = !short;
      if (short) _note = _l('چیزی نشنیدم؛ میکروفون رو نگه دار و بگو', 'I didn’t hear anything — hold the mic and speak');
    });
    if (short) return;
    try {
      final text = await Tools.transcribe('asst', _recPath!, language: '', keep: false);
      if (!mounted) return;
      setState(() => _thinking = false);
      _ask(text);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _thinking = false;
        _heard = '';
        _note = e.status == 0 ? e.message : _l('متوجه نشدم؛ دوباره بگو یا بنویس', 'I didn’t catch that — try again or type');
      });
    }
  }

  // ── speaking the answer ──

  Future<void> _say(String text, bool fa, [_Exchange? ex]) async {
    if (!Tools.speakOn || text.trim().isEmpty) return;
    try {
      final path = await Tools.speak(text, fa: fa);
      if (!mounted || _listening || _rec != null) return;
      setState(() => _speakingEx = ex);
      await VoiceEngine.I.play('assistant_${DateTime.now().millisecondsSinceEpoch}', path, title: 'Inzo', kind: 'assistant');
    } catch (_) {}
  }

  void _hush() {
    final e = VoiceEngine.I;
    if (e.currentKind == 'assistant') e.stop();
    _speakingEx = null;
  }

  String _spoken(AsstReply r, bool fa) {
    if (r.speech != null) return r.speech!;
    if (r.confirm != null) return r.say;
    final names = r.items.where((i) => i.customer != null).map((i) => i.title).toSet().take(3).toList();
    if (names.isEmpty) return r.say;
    final more = r.items.length > names.length;
    return fa ? '${r.say}: ${names.join('، ')}${more ? ' و بقیه' : ''}.' : '${r.say}: ${names.join(', ')}${more ? ', and more' : ''}.';
  }

  void _release() {
    _holding = false;
    if (_rec != null || _starting) {
      _recordStop();
      return;
    }
    if (_listening) {
      _stt.stop();
      Future<void>.delayed(const Duration(milliseconds: 700), _finish);
    }
  }

  void _finish() {
    if (!mounted || !_listening) return;
    _ripple.stop();
    _ripple.animateTo(1, duration: const Duration(milliseconds: 500));
    setState(() {
      _listening = false;
      _level = 0;
    });
    final said = _heard.trim();
    if (said.isEmpty) {
      setState(() => _note ??= _l('چیزی نشنیدم؛ دوباره بگو یا بنویس', 'I didn’t catch anything — try again or type'));
      return;
    }
    _ask(said);
  }

  // ───────────── answering ─────────────

  void _ask(String text) {
    final store = context.store;
    // answer in the language you spoke, whatever the app's language is
    final fa = Tools.isPersian(text) ? true : (RegExp(r'[A-Za-z]').hasMatch(text) ? false : context.isFa);
    final ex = _Exchange(text, fa);
    final reply = AssistantBrain(store, chatId: widget.chatId, fa: fa).handle(text);
    ex.reply = reply;
    ex.spoken = _spoken(reply, fa);
    HapticFeedback.lightImpact();
    setState(() {
      _talk.add(ex);
      if (_talk.length > 3) _talk.removeAt(0);
      _heard = '';
      _note = null;
      _input.clear();
      _confusedAt = reply.unsure ? DateTime.now() : null;
    });
    if (reply.openConv != null) _openChat(reply.openConv!);
    _say(ex.spoken, fa, ex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: Motion.d(300), curve: kEase);
    });
  }

  Future<void> _confirm(_Exchange ex) async {
    final c = ex.reply?.confirm;
    if (c == null || ex.busy) return;
    HapticFeedback.mediumImpact();
    setState(() => ex.busy = true);
    String done;
    try {
      done = await c.run();
    } catch (_) {
      done = ex.fa ? 'انجام نشد؛ دوباره امتحان کن' : 'That didn’t work — try again';
    }
    if (!mounted) return;
    setState(() {
      ex.busy = false;
      ex.done = done;
      ex.spoken = done;
    });
    _say(done, ex.fa, ex);
  }

  void _openChat(String id) {
    final nav = Navigator.of(context, rootNavigator: true);
    nav.pop();
    if (id == widget.chatId) return;
    nav.push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: id)));
  }

  void _close() {
    _hush();
    _stt.cancel();
    Navigator.of(context, rootNavigator: true).maybePop();
  }

  // ───────────── look ─────────────

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final kb = mq.viewInsets.bottom;
    final bottom = kb > 0 ? kb + 10 : mq.padding.bottom + (widget.chatId != null ? 18 : 86);
    return Material(
      type: MaterialType.transparency,
      child: Stack(children: [
        // the app behind: blurred, dimmed, sinking a little — tap it to close
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
            child: AnimatedBuilder(
              animation: widget.intro,
              builder: (_, __) {
                final t = Curves.easeOutCubic.transform(widget.intro.value);
                final s = 1 - 0.06 * t;
                final cx = size.width / 2, cy = size.height / 2;
                final m = Matrix4.translationValues(cx, cy, 0).multiplied(Matrix4.diagonal3Values(s, s, 1)).multiplied(Matrix4.translationValues(-cx, -cy, 0));
                return BackdropFilter(
                  filter: ImageFilter.compose(outer: ImageFilter.blur(sigmaX: 22 * t, sigmaY: 22 * t), inner: ImageFilter.matrix(m.storage)),
                  child: ColoredBox(color: Color.fromRGBO(0, 0, 0, (C.dark ? 0.38 : 0.22) * t)),
                );
              },
            ),
          ),
        ),
        // water ripple from the finger
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _ripple,
              builder: (_, __) => CustomPaint(painter: _Ripple(center: widget.origin, t: _ripple.value, level: _level, dark: C.dark, live: _listening)),
            ),
          ),
        ),
        // the cards, rising from the bottom
        Positioned(
          left: 12,
          right: 12,
          bottom: bottom,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.height * 0.68 - (kb > 0 ? kb * 0.5 : 0)),
            child: SingleChildScrollView(
              controller: _scroll,
              reverse: false,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < _talk.length; i++) _rise(i * 60, _answerCard(_talk[i])),
                _rise(0, _voiceCard()),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _rise(int delayMs, Widget child) => TweenAnimationBuilder<double>(
        key: child.key,
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 460 + delayMs),
        curve: Curves.easeOutBack,
        builder: (_, v, c) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(0, 40 * (1 - v)), child: c)),
        child: child,
      );

  _Mood get _mood {
    if (_listening) return _Mood.listening;
    if (_thinking) return _Mood.thinking;
    if (_speaking) return _Mood.speaking;
    final c = _confusedAt;
    if (c != null && DateTime.now().difference(c).inMilliseconds < 2600) return _Mood.confused;
    return _Mood.idle;
  }

  /// Nokte (the mascot), what you're saying (live), the mic and the keyboard.
  Widget _voiceCard() {
    final live = _listening;
    final hint = _thinking
        ? (_heard.isNotEmpty ? _heard : _l('یه لحظه…', 'One moment…'))
        : live
            ? (_heard.isNotEmpty ? _heard : (_holding ? _l('دارم گوش می‌دم… ول کنی، جواب می‌دم', 'Listening… let go and I’ll answer') : _l('دارم گوش می‌دم…', 'Listening…')))
            : (_note ?? _l('چی کار کنم برات؟ میکروفون رو نگه دار و بگو', 'What can I do for you? Hold the mic and speak'));
    final strong = (live || _thinking) && _heard.isNotEmpty;
    return _Glass(
      key: const ValueKey('voice'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            AnimatedBuilder(
              animation: Listenable.merge([_life, VoiceEngine.I]),
              builder: (_, __) => CustomPaint(
                size: const Size(54, 54),
                painter: _Nokte(mood: _mood, level: _level, time: DateTime.now().millisecondsSinceEpoch / 1000.0),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _typing
                  ? TextField(
                      controller: _input,
                      focusNode: _focus,
                      autofocus: true,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (v) {
                        if (v.trim().isNotEmpty) _ask(v.trim());
                      },
                      style: TextStyle(fontSize: 16.5, color: C.ink),
                      decoration: InputDecoration(border: InputBorder.none, isDense: true, hintText: _l('بنویس… مثلاً «کیا منتظر جوابن؟»', 'Type… e.g. “who’s waiting?”'), hintStyle: TextStyle(color: C.sub)),
                    )
                  : AnimatedSwitcher(
                      duration: Motion.d(220),
                      // only the new line is shown (no two lines on top of each other)
                      layoutBuilder: (cur, _) => cur ?? const SizedBox.shrink(),
                      transitionBuilder: (c, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: kEase)), child: c),
                      ),
                      child: Align(
                        key: ValueKey(strong ? 'heard' : hint),
                        alignment: AlignmentDirectional.centerStart,
                        child: AutoText(
                          hint,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          textDirection: dirOf(hint),
                          style: TextStyle(
                            fontSize: strong ? 18.5 : 16,
                            fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
                            color: _note != null && !live && !_thinking ? C.sub : C.ink,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _round(
              _typing ? Icons.mic_rounded : Icons.keyboard_rounded,
              () {
                HapticFeedback.selectionClick();
                if (_typing) {
                  setState(() => _typing = false);
                  _listen();
                } else {
                  _stt.cancel();
                  if (_rec != null) {
                    final r = _rec!;
                    _rec = null;
                    _meter?.cancel();
                    _liveTick?.cancel();
                    _recLimit?.cancel();
                    r.stop().whenComplete(r.dispose);
                    audioForPlayback();
                    _ripple.stop();
                  }
                  setState(() {
                    _listening = false;
                    _level = 0;
                    _typing = true;
                  });
                  _focus.requestFocus();
                }
              },
              label: _typing ? _l('گفتن', 'Speak') : _l('نوشتن', 'Type'),
            ),
            const Spacer(),
            if (_typing)
              _round(Icons.arrow_upward_rounded, () {
                final v = _input.text.trim();
                if (v.isNotEmpty) _ask(v);
              }, filled: true, label: _l('بپرس', 'Ask'))
            else
              _micButton(live),
          ]),
        ]),
      ),
    );
  }

  /// Hold it to talk (let go to answer), or tap to start and tap again to finish.
  Widget _micButton(bool live) {
    final busy = _thinking;
    final label = busy ? _l('صبر کن', 'Wait') : (live ? _l('تمام', 'Done') : _l('نگه دار و بگو', 'Hold to talk'));
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: busy
          ? null
          : () {
              HapticFeedback.selectionClick();
              if (_listening) {
                _release();
              } else {
                _holding = false;
                _listen();
              }
            },
      onLongPressStart: busy
          ? null
          : (_) {
              if (_listening) return;
              _holding = true;
              _listen();
            },
      onLongPressEnd: (_) {
        if (_holding) _release();
      },
      onLongPressCancel: () {
        if (_holding) _release();
      },
      child: Semantics(
        button: true,
        label: label,
        child: AnimatedContainer(
          duration: Motion.d(180),
          curve: kEase,
          height: 46,
          padding: EdgeInsets.symmetric(horizontal: live ? 14 : 16),
          decoration: BoxDecoration(
            color: live ? const Color(0xFFE5484D) : C.ink,
            borderRadius: BorderRadius.circular(23),
            boxShadow: live ? [BoxShadow(color: const Color(0x55E5484D), blurRadius: 10 + 14 * _level, spreadRadius: 1 + 3 * _level)] : const [],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (busy)
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.bg))
            else
              Icon(live ? Icons.stop_rounded : Icons.mic_rounded, size: 21, color: live ? Colors.white : C.bg),
            const SizedBox(width: 6),
            AutoText(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: live ? Colors.white : C.bg)),
          ]),
        ),
      ),
    );
  }

  Widget _round(IconData icon, VoidCallback onTap, {bool filled = false, required String label}) => Tap(
        onTap: onTap,
        label: label,
        scale: 0.88,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: filled ? C.ink : C.ink.withAlpha(18), shape: BoxShape.circle),
          child: Icon(icon, size: 21, color: filled ? C.bg : C.ink),
        ),
      );

  /// What you asked, the answer, and — for actions — the yes / no.
  Widget _answerCard(_Exchange ex) {
    final r = ex.reply!;
    final c = r.confirm;
    final talking = _speakingEx == ex && _speaking;
    return Dismissible(
      key: ValueKey(ex),
      direction: DismissDirection.horizontal,
      onDismissed: (_) {
        if (_speakingEx == ex) _hush();
        setState(() => _talk.remove(ex));
      },
      child: Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _Glass(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AutoText('«${ex.asked}»', maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: dirOf(ex.asked), style: TextStyle(fontSize: 12.5, color: C.sub)),
                  const SizedBox(height: 4),
                  _Typed(r.say, key: ValueKey('say-${identityHashCode(ex)}'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink, height: 1.35)),
                ]),
              ),
              if (Tools.speakOn && ex.spoken.isNotEmpty)
                Tap(
                  scale: 0.85,
                  label: talking ? (ex.fa ? 'ساکت' : 'Stop') : (ex.fa ? 'دوباره بگو' : 'Say it again'),
                  onTap: () {
                    if (talking) {
                      _hush();
                      setState(() {});
                    } else {
                      _say(ex.spoken, ex.fa, ex);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(talking ? Icons.stop_circle_rounded : Icons.volume_up_rounded, size: 22, color: talking ? C.accent : C.sub),
                  ),
                ),
            ]),
            if (r.items.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (var i = 0; i < r.items.length; i++)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 260 + 70 * i.clamp(0, 8)),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 10 * (1 - v)), child: c)),
                  child: _itemRow(r.items[i]),
                ),
            ],
            if (c != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: C.ink.withAlpha(12), borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AutoText(c.preview, maxLines: 6, overflow: TextOverflow.ellipsis, textDirection: dirOf(c.preview), style: TextStyle(fontSize: 14.5, color: C.ink, height: 1.45)),
                  if (c.recipients.length > 1) ...[
                    const SizedBox(height: 8),
                    AutoText(
                      '${ex.fa ? 'به' : 'To'}: ${c.recipients.take(6).join(ex.fa ? '، ' : ', ')}${c.recipients.length > 6 ? (ex.fa ? ' و ${faDigits('${c.recipients.length - 6}')} نفر دیگه' : ' +${c.recipients.length - 6}') : ''}',
                      style: TextStyle(fontSize: 12.5, color: C.sub),
                    ),
                  ],
                ]),
              ),
              const SizedBox(height: 10),
              if (ex.done != null)
                Row(children: [
                  Icon(Icons.check_circle_rounded, color: C.greenInk, size: 20),
                  const SizedBox(width: 6),
                  Expanded(child: AutoText(ex.done!, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.ink))),
                ])
              else if (ex.declined)
                AutoText(ex.fa ? 'باشه، کاری نکردم' : 'OK, nothing was done', style: TextStyle(fontSize: 14, color: C.sub))
              else
                Row(children: [
                  Expanded(
                    child: _pill(ex.fa ? 'نه' : 'No', () {
                      HapticFeedback.selectionClick();
                      setState(() => ex.declined = true);
                    }),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: _pill(c.yes ?? (ex.fa ? 'انجام بده' : 'Do it'), () => _confirm(ex), primary: true, busy: ex.busy)),
                ]),
            ],
          ]),
        ),
      ),
    ),
    );
  }

  Widget _pill(String text, VoidCallback onTap, {bool primary = false, bool busy = false}) => Tap(
        onTap: busy ? null : onTap,
        scale: 0.95,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: primary ? C.ink : C.ink.withAlpha(16), borderRadius: BorderRadius.circular(22)),
          child: busy
              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.bg))
              : AutoText(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: primary ? C.bg : C.ink)),
        ),
      );

  Widget _itemRow(AsstItem it) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        if (it.customer != null) ...[Avatar(customer: it.customer!, channel: it.channel, size: 36), const SizedBox(width: 10)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            AutoText(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(it.title), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.ink)),
            if (it.subtitle.isNotEmpty)
              AutoText(it.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(it.subtitle), style: TextStyle(fontSize: 12.5, color: C.sub)),
          ]),
        ),
        if (it.trailing != null) ...[
          const SizedBox(width: 8),
          AutoText(it.trailing!, style: TextStyle(fontSize: 12.5, color: C.sub, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
        if (it.convId != null) ...[const SizedBox(width: 4), Icon(Icons.chevron_right_rounded, size: 18, color: C.sub3)],
      ]),
    );
    if (it.convId == null) return row;
    return Tap(scale: 0.98, onTap: () => _openChat(it.convId!), child: row);
  }
}

/// A frosted card.
class _Glass extends StatelessWidget {
  const _Glass({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(26);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [BoxShadow(color: Color(C.dark ? 0x66000000 : 0x2215151C), blurRadius: 30, offset: const Offset(0, 12))],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              color: C.dark ? const Color(0xB31E1E24) : const Color(0xCCFFFFFF),
              border: Border.all(color: C.dark ? const Color(0x22FFFFFF) : const Color(0x99FFFFFF)),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The answer appears letter by letter (fast), like it's being said.
class _Typed extends StatelessWidget {
  const _Typed(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final n = text.characters.length;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: (n * 22).clamp(250, 1400)),
      builder: (_, v, __) {
        final shown = text.characters.take((n * v).ceil()).toString();
        return Stack(children: [
          // the full text (invisible) keeps the card from jumping in height
          Opacity(opacity: 0, child: AutoText(text, textDirection: dirOf(text), style: style)),
          AutoText(shown, textDirection: dirOf(text), style: style),
        ]);
      },
    );
  }
}

enum _Mood { idle, listening, thinking, speaking, confused }

/// «نقطه» — Inzo's purple blob with the red unread dot. Bounces with your voice,
/// looks around while thinking, moves its mouth while talking, tilts its head
/// when it didn't understand.
class _Nokte extends CustomPainter {
  _Nokte({required this.mood, required this.level, required this.time});

  final _Mood mood;
  final double level;
  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final c = Offset(w / 2, w * 0.54);
    final t = time;
    canvas.save();
    // whole-body motion
    double scale = 1 + 0.025 * math.sin(t * 2.2);
    double lift = 0;
    double tilt = 0;
    switch (mood) {
      case _Mood.listening:
        scale = 1 + 0.12 * level;
        lift = -w * 0.06 * level;
      case _Mood.thinking:
        lift = -w * 0.02 * math.sin(t * 3).abs();
      case _Mood.speaking:
        lift = -w * 0.025 * (0.5 + 0.5 * math.sin(t * 9));
      case _Mood.confused:
        tilt = -0.22;
      case _Mood.idle:
        lift = -w * 0.015 * (0.5 + 0.5 * math.sin(t * 2.2));
    }
    canvas.translate(c.dx, c.dy + lift);
    canvas.rotate(tilt);
    canvas.scale(scale, scale * (1 - 0.04 * math.sin(t * 4.4)));

    // body: a soft, slightly wobbly blob
    final r = w * 0.40;
    final body = Path();
    const n = 40;
    for (var i = 0; i <= n; i++) {
      final a = i / n * 2 * math.pi;
      final wob = 1 + 0.035 * math.sin(3 * a + t * 2.6) + (mood == _Mood.listening ? 0.05 * level * math.sin(5 * a - t * 9) : 0);
      final p = Offset(math.cos(a) * r * wob, math.sin(a) * r * wob * 0.94);
      if (i == 0) {
        body.moveTo(p.dx, p.dy);
      } else {
        body.lineTo(p.dx, p.dy);
      }
    }
    body.close();
    canvas.drawShadow(body, const Color(0xFF5A4BDB), 4, false);
    canvas.drawPath(
      body,
      Paint()..shader = const RadialGradient(center: Alignment(-0.35, -0.45), radius: 1.1, colors: [Color(0xFFA394FF), Color(0xFF6A55F0), Color(0xFF4B36C9)], stops: [0, 0.55, 1]).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );
    // shine
    canvas.drawOval(Rect.fromCenter(center: Offset(-r * 0.38, -r * 0.48), width: r * 0.42, height: r * 0.22), Paint()..color = const Color(0x55FFFFFF));

    // eyes
    final blink = (t % 3.7) < 0.13 && mood != _Mood.thinking ? 0.12 : 1.0;
    double look = 0, lookY = 0;
    if (mood == _Mood.thinking) {
      look = math.sin(t * 2.4) * r * 0.08;
      lookY = -r * 0.06;
    } else if (mood == _Mood.listening) {
      lookY = -r * 0.03;
    }
    for (final sx in [-1.0, 1.0]) {
      final e = Offset(sx * r * 0.34, -r * 0.08);
      canvas.drawOval(Rect.fromCenter(center: e, width: r * 0.36, height: r * 0.44 * blink), Paint()..color = Colors.white);
      if (blink > 0.5) {
        canvas.drawCircle(e + Offset(look, lookY + r * 0.03), r * 0.105, Paint()..color = const Color(0xFF1C1733));
        canvas.drawCircle(e + Offset(look - r * 0.04, lookY - r * 0.02), r * 0.035, Paint()..color = Colors.white);
      }
    }

    // mouth
    final m = Offset(0, r * 0.36);
    final ink = Paint()
      ..color = const Color(0xFF1C1733)
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.075
      ..strokeCap = StrokeCap.round;
    switch (mood) {
      case _Mood.speaking:
        final open = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(t * 17) * math.sin(t * 6.3)).abs();
        canvas.drawOval(Rect.fromCenter(center: m, width: r * 0.34, height: r * 0.30 * open), Paint()..color = const Color(0xFF1C1733));
      case _Mood.listening:
        canvas.drawOval(Rect.fromCenter(center: m, width: r * 0.2, height: r * (0.12 + 0.16 * level)), Paint()..color = const Color(0xFF1C1733));
      case _Mood.thinking:
        canvas.drawLine(m + Offset(-r * 0.12, 0), m + Offset(r * 0.12, r * 0.02), ink);
      case _Mood.confused:
        final z = Path()..moveTo(m.dx - r * 0.18, m.dy);
        for (var i = 1; i <= 4; i++) {
          z.lineTo(m.dx - r * 0.18 + i * r * 0.09, m.dy + (i.isOdd ? -r * 0.05 : r * 0.05));
        }
        canvas.drawPath(z, ink);
      case _Mood.idle:
        canvas.drawArc(Rect.fromCenter(center: m - Offset(0, r * 0.08), width: r * 0.36, height: r * 0.26), 0.25, math.pi - 0.5, false, ink);
    }
    canvas.restore();

    // the red unread dot (stays put while the body moves, like a badge)
    final dot = Offset(w * 0.80, w * 0.20 + lift * 0.6);
    final pulse = mood == _Mood.thinking ? 1 + 0.18 * (0.5 + 0.5 * math.sin(t * 6)) : 1.0;
    canvas.drawCircle(dot, w * 0.105 * pulse, Paint()..color = Colors.white);
    canvas.drawCircle(dot, w * 0.075 * pulse, Paint()..color = const Color(0xFFE5484D));
  }

  @override
  bool shouldRepaint(_Nokte old) => true;
}

/// Water rings spreading from the finger; while listening they keep coming,
/// a little stronger when you speak louder. No coloured glow.
class _Ripple extends CustomPainter {
  _Ripple({required this.center, required this.t, required this.level, required this.dark, required this.live});

  final Offset center;
  final double t;
  final double level;
  final bool dark;
  final bool live;

  @override
  void paint(Canvas canvas, Size size) {
    final maxR = math.sqrt(size.width * size.width + size.height * size.height) * (live ? 0.55 : 0.9);
    for (var k = 0; k < 3; k++) {
      var p = (t - k * 0.22);
      if (live) p = p % 1.0;
      if (p <= 0 || p >= 1) continue;
      final e = Curves.easeOutCubic.transform(p);
      final r = 18 + e * maxR * (1 + level * 0.15);
      final a = (1 - p) * (live ? 0.22 + level * 0.18 : 0.30);
      final base = dark ? const Color(0xFFFFFFFF) : const Color(0xFFFFFFFF);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 + 6 * (1 - p)
          ..color = base.withValues(alpha: a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(colors: [base.withValues(alpha: 0), base.withValues(alpha: a * 0.35)], stops: const [0.75, 1]).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_Ripple old) => old.t != t || old.level != level || old.live != live;
}
