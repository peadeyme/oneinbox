import 'dart:async';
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
  Timer? _fakeLevel;
  bool _thinking = false;

  bool get fa => context.isFa;

  @override
  void initState() {
    super.initState();
    VoiceAssistant._live = this;
    _holding = widget.hold;
    _ripple.forward();
    if (VoiceEngine.I.playing) VoiceEngine.I.pause();
    WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  @override
  void dispose() {
    if (VoiceAssistant._live == this) VoiceAssistant._live = null;
    _recLimit?.cancel();
    _fakeLevel?.cancel();
    final r = _rec;
    _rec = null;
    if (r != null) {
      r.stop().whenComplete(r.dispose);
      audioForPlayback();
    }
    _hush();
    _stt.cancel();
    _ripple.dispose();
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
          if (_heard.isEmpty) _note = context.tr('صدات رو نشنیدم؛ دوباره بگو یا بنویس', 'I didn’t hear you — try again or type');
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
        _note = context.tr('برای گوش دادن، به میکروفون و تشخیص گفتار اجازه بده؛ یا بنویس', 'Allow the microphone and speech recognition — or type');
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
      HapticFeedback.selectionClick();
      setState(() => _listening = true);
      _ripple.repeat();
      _fakeLevel?.cancel();
      _fakeLevel = Timer.periodic(const Duration(milliseconds: 90), (_) {
        if (!mounted) return;
        final t = DateTime.now().millisecondsSinceEpoch / 1000;
        setState(() => _level = 0.25 + 0.3 * (0.5 + 0.5 * math.sin(t * 7)) + 0.15 * (0.5 + 0.5 * math.sin(t * 13.3)));
      });
      // when the finger stays down, up to half a minute; after a tap, up to 20 s
      _recLimit?.cancel();
      _recLimit = Timer(Duration(seconds: _holding ? 30 : 20), _recordStop);
      // lifted before the recorder was ready
      if (!_holding && widget.hold) _recordStop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _note = context.tr('میکروفون در دسترس نیست؛ بنویس', 'The microphone isn’t available — type instead');
        _typing = true;
      });
      _focus.requestFocus();
    }
  }

  Future<void> _recordStop() async {
    final r = _rec;
    _rec = null;
    _recLimit?.cancel();
    _fakeLevel?.cancel();
    if (r == null) return;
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
    setState(() {
      _listening = false;
      _level = 0;
      _thinking = !short;
      if (short) _note = context.tr('چیزی نشنیدم؛ نگه دار و بگو', 'I didn’t hear anything — hold and speak');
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
        _note = e.status == 0 ? e.message : context.tr('متوجه نشدم؛ دوباره بگو یا بنویس', 'I didn’t catch that — try again or type');
      });
    }
  }

  // ── speaking the answer ──

  Future<void> _say(String text, bool fa) async {
    if (!Tools.speakOn || text.trim().isEmpty) return;
    try {
      final path = await Tools.speak(text, fa: fa);
      if (!mounted || _listening || _rec != null) return;
      await VoiceEngine.I.play('assistant_${DateTime.now().millisecondsSinceEpoch}', path, title: 'Inzo', kind: 'assistant');
    } catch (_) {}
  }

  void _hush() {
    final e = VoiceEngine.I;
    if (e.currentKind == 'assistant') e.stop();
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
    if (_rec != null) {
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
      setState(() => _note ??= context.tr('چیزی نشنیدم؛ دوباره بگو یا بنویس', 'I didn’t catch anything — try again or type'));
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
    HapticFeedback.lightImpact();
    setState(() {
      _talk.add(ex);
      if (_talk.length > 3) _talk.removeAt(0);
      _heard = '';
      _input.clear();
    });
    if (reply.openConv != null) _openChat(reply.openConv!);
    _say(_spoken(reply, fa), fa);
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
      done = context.tr('انجام نشد؛ دوباره امتحان کن', 'That didn’t work — try again');
    }
    if (!mounted) return;
    setState(() {
      ex.busy = false;
      ex.done = done;
    });
    _say(done, ex.fa);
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

  /// What you're saying (live), with the mic and the keyboard.
  Widget _voiceCard() {
    final live = _listening;
    final hint = _thinking
        ? context.tr('یه لحظه…', 'One moment…')
        : live
            ? (_heard.isEmpty ? (_rec != null && !_holding ? context.tr('بگو، بعد بزن تمام', 'Speak, then tap done') : context.tr('دارم گوش می‌دم…', 'Listening…')) : _heard)
            : (_note ?? context.tr('چی کار کنم برات؟ فارسی یا انگلیسی بگو', 'What can I do for you? Speak Persian or English'));
    return _Glass(
      key: const ValueKey('voice'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!_typing)
            AnimatedSwitcher(
              duration: Motion.d(200),
              child: AutoText(
                hint,
                key: ValueKey(hint.length > 40 ? 'long' : hint),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textDirection: dirOf(hint),
                style: TextStyle(fontSize: live && _heard.isNotEmpty ? 19 : 16.5, fontWeight: live && _heard.isNotEmpty ? FontWeight.w600 : FontWeight.w500, color: _note != null && !live ? C.sub : C.ink, height: 1.4),
              ),
            )
          else
            TextField(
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
              decoration: InputDecoration(border: InputBorder.none, isDense: true, hintText: context.tr('بنویس… مثلاً «کیا منتظر جوابن؟»', 'Type… e.g. “who’s waiting?”'), hintStyle: TextStyle(color: C.sub)),
            ),
          const SizedBox(height: 8),
          Row(children: [
            _Wave(level: _level, live: live),
            const Spacer(),
            _round(
              _typing ? Icons.mic_rounded : Icons.keyboard_rounded,
              () {
                HapticFeedback.selectionClick();
                if (_typing) {
                  _listen();
                } else {
                  _stt.cancel();
                  setState(() {
                    _listening = false;
                    _typing = true;
                  });
                  _focus.requestFocus();
                }
              },
              label: _typing ? context.tr('گفتن', 'Speak') : context.tr('نوشتن', 'Type'),
            ),
            const SizedBox(width: 8),
            if (_typing)
              _round(Icons.arrow_upward_rounded, () {
                final v = _input.text.trim();
                if (v.isNotEmpty) _ask(v);
              }, filled: true, label: context.tr('بپرس', 'Ask'))
            else
              _round(live ? Icons.stop_rounded : (_thinking ? Icons.hourglass_top_rounded : Icons.mic_rounded), () {
                if (_thinking) return;
                if (live) {
                  _release();
                } else {
                  _listen();
                }
              }, filled: true, label: live ? context.tr('تمام', 'Done') : context.tr('دوباره بگو', 'Speak again')),
          ]),
        ]),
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
    return Padding(
      key: ValueKey(ex),
      padding: const EdgeInsets.only(bottom: 10),
      child: _Glass(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AutoText('«${ex.asked}»', maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: dirOf(ex.asked), style: TextStyle(fontSize: 12.5, color: C.sub)),
            const SizedBox(height: 4),
            AutoText(r.say, textDirection: dirOf(r.say), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink, height: 1.35)),
            if (r.items.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final it in r.items) _itemRow(it),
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

/// Little bars that move with your voice.
class _Wave extends StatelessWidget {
  const _Wave({required this.level, required this.live});

  final double level;
  final bool live;

  @override
  Widget build(BuildContext context) {
    const n = 5;
    return SizedBox(
      height: 22,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < n; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            width: 3.5,
            height: live ? 6 + 16 * level * (0.5 + 0.5 * math.sin(i * 1.7 + level * 9).abs()) : 5,
            decoration: BoxDecoration(color: live ? C.ink : C.sub3, borderRadius: BorderRadius.circular(2)),
          ),
      ]),
    );
  }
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
