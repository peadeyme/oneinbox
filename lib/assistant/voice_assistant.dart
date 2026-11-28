import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ogg_opus_player/ogg_opus_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../app_state.dart';
import '../media/voice_engine.dart';
import '../media_widgets.dart' show audioForPlayback, audioForRecording, micPermission;
import '../screens/chat_screen.dart';
import '../server.dart' show ApiError;
import '../theme.dart';
import '../tools.dart';
import '../widgets.dart';
import 'brain.dart';
import 'smart.dart';

/// Inzo's assistant. Hold the bottom bar (or tap ✦ in a chat): a ripple spreads
/// from your finger, the screen behind blurs and sinks a little, and glass cards
/// rise from the bottom — what you said, then the answer. Anything that would
/// change something (sending a message…) waits for your "yes". Tap the blurred
/// area to close. It never wakes up by voice.
class VoiceAssistant {
  VoiceAssistant._();

  static _AssistantOverlayState? _live;
  static OverlayEntry? _entry;

  /// The chat on screen (set by the open chat), so "send him …" knows who.
  static String? chatId;

  static bool get isOpen => _live != null || _entry != null;

  /// [origin]: where the finger is (the ripple starts there). [hold]: it listens
  /// while the finger stays down and answers when it's lifted.
  ///
  /// Shown as a layer over the app, not a new page: pushing a page cancels the
  /// finger that is still on the bottom bar, and then letting go was never seen.
  static Future<void> open(BuildContext context, {Offset? origin, bool hold = false, bool inChat = false}) async {
    if (isOpen) return;
    HapticFeedback.mediumImpact();
    final size = MediaQuery.sizeOf(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    late final OverlayEntry e;
    e = OverlayEntry(
      builder: (_) => _AssistantOverlay(
        origin: origin ?? Offset(size.width / 2, size.height - 60),
        hold: hold,
        chatId: inChat ? chatId : null,
        onGone: () {
          if (_entry == e) _entry = null;
          e.remove();
        },
      ),
    );
    _entry = e;
    overlay.insert(e);
  }

  /// The finger left the bottom bar. The assistant keeps listening anyway
  /// (it answers when you stop talking, and closes only when you swipe it down).
  static void release() {}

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
  const _AssistantOverlay({required this.origin, required this.hold, required this.onGone, this.chatId});

  final Offset origin;
  final bool hold;
  final String? chatId;
  final VoidCallback onGone;

  @override
  State<_AssistantOverlay> createState() => _AssistantOverlayState();
}

class _AssistantOverlayState extends State<_AssistantOverlay> with TickerProviderStateMixin, WidgetsBindingObserver {
  late final _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 520), reverseDuration: const Duration(milliseconds: 320));
  bool _closing = false;
  final _stt = SpeechToText();
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();

  bool _sttReady = false;
  String? _faLocale, _enLocale; // the phone's own recogniser, if it knows the language
  bool? _langFa; // you switched the language by hand (فا / EN)
  int _errRuns = 0; // recogniser errors in a row (stop retrying after a few)
  bool _resumeAfterSpeech = false;
  double _drag = 0; // swipe down to close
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

  // the text while you're still speaking (small pieces sent to the server)
  Timer? _liveTick;
  bool _liveBusy = false;
  bool _liveOff = false;
  int _liveGen = 0;
  int _liveSize = 0;
  String _livePrev = '';
  int _liveSame = 0;
  String? _finishWith; // words already heard in full (answer at once)

  // the mascot
  late final _life = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  DateTime? _confusedAt;
  _Exchange? _speakingEx;

  bool get fa => context.isFa;

  /// The language on screen: the one you last spoke in (the app's language before that).
  // Persian unless you switch to EN (or last spoke English), whatever the app's language
  bool get _uiFa => _langFa ?? (_talk.isNotEmpty ? _talk.last.fa : true);
  String _l(String f, String e) => _uiFa ? f : e;

  @override
  void initState() {
    super.initState();
    VoiceAssistant._live = this;
    _holding = false; // never "hold to talk": it's always listening while open
    WidgetsBinding.instance.addObserver(this);
    _intro.forward();
    if (VoiceEngine.I.playing) VoiceEngine.I.pause();
    VoiceEngine.I.addListener(_engine);
    WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
  }

  bool _wasTalking = false;

  /// Android's back button closes the assistant (it's a layer, not a page).
  @override
  Future<bool> didPopRoute() async {
    _close();
    return true;
  }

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
    // done talking: listen again (a conversation, not one question)
    if (_resumeAfterSpeech && e.currentKind != 'assistant') {
      _resumeAfterSpeech = false;
      _resume();
    }
  }

  bool get _speaking => VoiceEngine.I.currentKind == 'assistant' && VoiceEngine.I.playing;

  @override
  void dispose() {
    if (VoiceAssistant._live == this) VoiceAssistant._live = null;
    WidgetsBinding.instance.removeObserver(this);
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
    _intro.dispose();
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
        setState(() => _listening = false);
        // silence or a hiccup: just listen again (a few times in a row at most)
        if (_heard.isEmpty) {
          if (++_errRuns < 4) {
            _resume();
          } else {
            setState(() => _note = _l('روی نقطه بزن تا دوباره گوش بدم', 'Tap the dot and I’ll listen again'));
          }
        }
      });
    } catch (_) {
      _sttReady = false;
    }
    if (!_sttReady) return false;
    try {
      final all = await _stt.locales();
      String? pick(String want) {
        final hit = all.where((l) => l.localeId.toLowerCase().replaceAll('-', '_').startsWith(want)).toList();
        return hit.isEmpty ? null : hit.first.localeId;
      }

      _faLocale = pick('fa');
      _enLocale = pick('en');
    } catch (_) {}
    return true;
  }

  Future<void> _listen() async {
    if (!mounted || _closing || _thinking || _rec != null || _starting) return;
    setState(() {
      _note = null;
      _heard = '';
      _typing = false;
    });
    _hush();
    final ok = await _prepare();
    if (!mounted || _closing) return;
    final loc = _uiFa ? _faLocale : _enLocale;
    if (ok && loc != null) {
      // on the phone: words appear as you say them, and it knows when you've stopped
      HapticFeedback.selectionClick();
      setState(() => _listening = true);
      try {
        await _stt.listen(
          onResult: _onResult,
          localeId: loc,
          listenFor: const Duration(seconds: 60),
          pauseFor: const Duration(milliseconds: 1500),
          onSoundLevelChange: (l) {
            if (mounted) setState(() => _level = ((l + 2) / 12).clamp(0.0, 1.0));
          },
          listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true, listenMode: ListenMode.dictation),
        );
      } catch (_) {
        if (mounted) setState(() => _listening = false);
      }
      return;
    }
    // this phone can't recognise the language: Inzo's server does it
    if (Tools.voiceText) {
      await _recordStart();
      return;
    }
    setState(() {
      _note = _uiFa ? 'تشخیص گفتار فارسی روی این گوشی نیست؛ بنویس' : 'Speech recognition isn’t available on this phone — type instead';
      _typing = true;
    });
    _focus.requestFocus();
  }

  /// Listen again in a moment (after an answer, or after silence).
  void _resume() {
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (!mounted || _closing || _typing || _listening || _thinking || _speaking || _rec != null) return;
      _listen();
    });
  }

  void _onResult(SpeechRecognitionResult r) {
    if (!mounted) return;
    _errRuns = 0;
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
      if (!await micPermission()) throw StateError('mic');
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
      _lastSize = 0;
      _sizes.clear();
      _flat = 0;
      _sizeWorks = false;
      _meter?.cancel();
      _meter = Timer.periodic(const Duration(milliseconds: 110), (_) => _measure());
      _liveGen++;
      _liveSize = 0;
      _livePrev = '';
      _liveSame = 0;
      _liveTick?.cancel();
      if (!_liveOff) _liveTick = Timer.periodic(const Duration(milliseconds: 1400), (_) => _livePiece());
      // when the finger stays down, up to half a minute; after a tap, up to 20 s
      _recLimit?.cancel();
      _recLimit = Timer(Duration(seconds: _holding ? 30 : 20), _recordStop);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _listening = false;
        _note = _l('به میکروفون اجازه بده (تنظیمات گوشی)، یا بنویس', 'Allow the microphone (phone settings), or type');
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
  }

  /// Send what's been recorded so far, to show the words while you're speaking.
  /// When the words stop changing you've finished: after a tap (not holding) it
  /// answers by itself, with the words it already has (no second wait).
  Future<void> _livePiece() async {
    if (_liveBusy || _liveOff || _rec == null || _recPath == null) return;
    final gen = _liveGen;
    try {
      final f = File(_recPath!);
      final size = f.lengthSync();
      if (size < 3000 || size - _liveSize < 1200) return;
      _liveBusy = true;
      _liveSize = size;
      final copy = '${_recPath!}.live.ogg';
      await File(copy).writeAsBytes(await f.readAsBytes(), flush: true);
      // while speaking: in the language you last used (Persian first)
      final raw = await Tools.transcribe('asst_live', copy, language: _uiFa ? 'fa' : 'en', keep: false, live: true);
      if (!mounted || gen != _liveGen || _rec == null) return;
      final text = _usable(raw) ? raw.trim() : '';
      if (text.isEmpty) return;
      final same = _norm(text) == _norm(_livePrev);
      _livePrev = text;
      setState(() => _heard = text);
      if (same) {
        _liveSame++;
      } else {
        _liveSame = 0;
      }
      // the same words twice in a row (~2.5 s of nothing new): you're done
      if (!_holding && _liveSame >= 1 && _recWatch.elapsedMilliseconds > 2500) {
        _finishWith = text;
        _recordStop();
      }
    } on ApiError catch (e) {
      if (e.status == 429 || e.status == 403) _liveOff = true;
    } catch (_) {
    } finally {
      _liveBusy = false;
    }
  }

  static String _norm(String s) => s.replaceAll(RegExp(r'[\s\.,،!؟?]+'), ' ').trim().toLowerCase();

  /// Not an id, a code or empty (the service sometimes answers a piece with a job id).
  static bool _usable(String t) {
    final x = t.trim();
    if (x.length < 2) return false;
    if (RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-').hasMatch(x)) return false;
    if (RegExp(r'^[A-Za-z0-9_\-]{16,}$').hasMatch(x)) return false;
    return true;
  }

  /// Persian, or real English — not Russian, Arabic-looking guesses or Persian written in English letters.
  static bool _faOrEn(String t) {
    if (Tools.isPersian(t)) return true;
    if (RegExp(r'[^\u0000-ɏ\s\d\p{P}\p{S}]', unicode: true).hasMatch(t)) return false; // another script
    final words = t.toLowerCase().split(RegExp(r"[^a-z']+")).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return false;
    final known = words.where(_enWords.contains).length;
    return known / words.length >= 0.4;
  }

  static const _enWords = {
    'a', 'an', 'the', 'is', 'are', 'was', 'were', 'be', 'i', 'you', 'he', 'she', 'it', 'we', 'they', 'me', 'my', 'your', 'him', 'her', 'them', 'their',
    'what', 'who', 'whom', 'which', 'when', 'where', 'why', 'how', 'many', 'much', 'any', 'some', 'all', 'everyone', 'anyone', 'this', 'that', 'these', 'those',
    'to', 'of', 'in', 'on', 'at', 'for', 'from', 'with', 'about', 'since', 'last', 'today', 'yesterday', 'tomorrow', 'week', 'month', 'night', 'now',
    'and', 'or', 'not', 'no', 'yes', 'yeah', 'ok', 'okay', 'please', 'thanks', 'thank', 'hi', 'hello', 'hey', 'good', 'morning', 'evening',
    'do', 'does', 'did', 'can', 'could', 'will', 'would', 'should', 'have', 'has', 'had', 'get', 'got', 'show', 'tell', 'send', 'reply', 'answer', 'list',
    'waiting', 'wait', 'unanswered', 'unread', 'message', 'messages', 'chat', 'chats', 'customer', 'customers', 'order', 'orders', 'sales', 'sell', 'sold',
    'receipt', 'receipts', 'payment', 'price', 'stock', 'product', 'products', 'summary', 'new', 'read', 'open', 'archive', 'there', 'here', 'out', 'up',
  };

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
    final short = _recWatch.elapsedMilliseconds < 700;
    HapticFeedback.selectionClick();
    setState(() {
      _listening = false;
      _level = 0;
      _thinking = !short;
    });
    if (short) {
      _resume();
      return;
    }
    // the words are already here (it stopped because you went quiet): answer now
    final ready = _finishWith;
    _finishWith = null;
    if (ready != null && _faOrEn(ready)) {
      setState(() => _thinking = false);
      _ask(ready);
      return;
    }
    try {
      // any language first; if it isn't Persian or real English, ask again as Persian
      var text = await Tools.transcribe('asst', _recPath!, language: '', keep: false);
      if (!_usable(text) || !_faOrEn(text)) text = await Tools.transcribe('asst', _recPath!, language: 'fa', keep: false);
      if (!mounted) return;
      setState(() => _thinking = false);
      if (!_usable(text)) {
        _resume();
        return;
      }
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
    if (!Tools.speakOn || text.trim().isEmpty) {
      _resume();
      return;
    }
    try {
      final path = await Tools.speak(text, fa: fa);
      if (!mounted || _closing || _listening || _rec != null) return;
      setState(() => _speakingEx = ex);
      _resumeAfterSpeech = true;
      await VoiceEngine.I.play('assistant_${DateTime.now().millisecondsSinceEpoch}', path, title: 'Inzo', kind: 'assistant');
    } catch (_) {
      _resumeAfterSpeech = false;
      _resume();
    }
  }

  void _hush() {
    _resumeAfterSpeech = false;
    final e = VoiceEngine.I;
    if (e.currentKind == 'assistant') e.stop();
    _speakingEx = null;
  }

  /// What's said out loud: the answer's first line only (names stay on the card).
  String _spoken(AsstReply r, bool fa) => r.speech ?? r.say;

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
    setState(() {
      _listening = false;
      _level = 0;
    });
    final said = _heard.trim();
    if (said.isEmpty) {
      _resume();
      return;
    }
    _ask(said);
  }

  // ───────────── answering ─────────────

  static final _yes = RegExp(r'^(آره|اره|بله|باشه|اوکی|بفرست|بفرستش|انجام بده|انجامش بده|ارسال کن|حتما|yes|yeah|ok|okay|send|send it|do it|go ahead)[ .!،,]*$', caseSensitive: false);
  static final _no = RegExp(r'^(نه|نفرست|ولش کن|بیخیال|لغو|کنسل|no|nope|cancel|don.t)[ .!،,]*$', caseSensitive: false);

  void _ask(String text) {
    final store = context.store;
    // a message is waiting for your yes: "بفرست" / "نه" works by voice too
    final pending = _talk.isEmpty ? null : _talk.last;
    if (pending != null && pending.reply?.confirm != null && pending.done == null && !pending.declined && !pending.busy) {
      final t = AssistantBrain.norm(text);
      if (_yes.hasMatch(t)) {
        setState(() => _heard = '');
        _confirm(pending);
        return;
      }
      if (_no.hasMatch(t)) {
        setState(() {
          _heard = '';
          pending.declined = true;
        });
        _say(pending.fa ? 'باشه، نفرستادم' : 'OK, I didn’t send it', pending.fa);
        return;
      }
    }
    // answer in the language you spoke, whatever the app's language is
    final fa = Tools.isPersian(text) ? true : (RegExp(r'[A-Za-z]').hasMatch(text) ? false : context.isFa);
    final local = AssistantBrain(store, chatId: widget.chatId, fa: fa).handle(text);
    // its own rules don't know this one: ask the smart assistant (if it's on)
    if (local.unsure && SmartAssistant.available) {
      _askSmart(text, fa, local);
      return;
    }
    _present(text, fa, local);
  }

  Future<void> _askSmart(String text, bool fa, AsstReply fallback) async {
    final store = context.store;
    setState(() {
      _thinking = true;
      _heard = text;
      _note = null;
      _input.clear();
    });
    final r = await SmartAssistant(store, fa: fa, chatId: widget.chatId).ask(text);
    if (!mounted) return;
    setState(() {
      _thinking = false;
      _heard = '';
    });
    _present(text, fa, r ?? fallback);
  }

  void _present(String text, bool fa, AsstReply reply) {
    final ex = _Exchange(text, fa);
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
    _close();
    if (id == widget.chatId) return;
    nav.push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: id)));
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    _hush();
    _stt.cancel();
    if (_rec != null) {
      final r = _rec!;
      _rec = null;
      _meter?.cancel();
      _liveTick?.cancel();
      _recLimit?.cancel();
      r.stop().whenComplete(r.dispose);
      audioForPlayback();
    }
    _intro.reverse().whenComplete(widget.onGone);
  }

  // ───────────── look ─────────────
  // No boxes: the app stays where it is, a soft purple mist rises from the
  // bottom, the words float on it, and «نقطه» sits at the bottom, listening.
  // It closes only when you swipe it down.

  _Mood get _mood {
    if (_listening) return _Mood.listening;
    if (_thinking) return _Mood.thinking;
    if (_speaking) return _Mood.speaking;
    final c = _confusedAt;
    if (c != null && DateTime.now().difference(c).inMilliseconds < 2600) return _Mood.confused;
    return _Mood.idle;
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final kb = mq.viewInsets.bottom;
    final bottom = (kb > 0 ? kb : mq.padding.bottom) + 14;
    // the words never climb above the mist (with the keyboard up there's
    // little room, so the thread scrolls instead of covering the chat list)
    final controls = 150.0 + (_typing ? 64 : 0);
    final room = size.height - bottom - controls - mq.padding.top - 48;
    final threadMax = math.max(90.0, math.min(size.height * 0.56, room));
    final dark = C.dark;
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0.0, 500.0)),
        onVerticalDragEnd: (d) {
          if (_drag > 90 || (d.primaryVelocity ?? 0) > 700) {
            _close();
          } else {
            setState(() => _drag = 0);
          }
        },
        child: AnimatedBuilder(
          animation: _intro,
          builder: (_, child) {
            final t = Curves.easeOutCubic.transform(_intro.value);
            return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 40 * (1 - t) + _drag), child: child));
          },
          child: Stack(children: [
            // the mist
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: kb > 0 ? size.height : size.height * 0.66,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: dark
                          ? const [Color(0x000E0E11), Color(0xE00E0E11), Color(0xFA14112A), Color(0xFF1B1640)]
                          : const [Color(0x00FFFFFF), Color(0xDBF8F6FF), Color(0xFAF4F1FF), Color(0xFFEEE9FF)],
                      stops: kb > 0 ? const [0, 0.1, 0.5, 1] : const [0, 0.28, 0.6, 1],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: -80,
              right: -80,
              bottom: -150,
              height: 380,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _life,
                  builder: (_, __) => DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(colors: [Color.fromRGBO(140, 121, 255, (dark ? 0.30 : 0.24) + 0.10 * _level), const Color(0x008C79FF)]),
                    ),
                  ),
                ),
              ),
            ),
            // the words and «نقطه»
            Positioned(
              left: 22,
              right: 22,
              bottom: bottom,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: threadMax),
                  child: SingleChildScrollView(controller: _scroll, reverse: true, child: _thread()),
                ),
                const SizedBox(height: 14),
                if (_typing) ...[_typeField(), const SizedBox(height: 12)],
                _nokteButton(),
                const SizedBox(height: 8),
                _hintRow(),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// What was said and answered; the newest is big, older ones small and faint.
  Widget _thread() {
    final live = _listening || _thinking || _heard.isNotEmpty;
    final items = <Widget>[];
    for (var i = 0; i < _talk.length; i++) {
      final ex = _talk[i];
      final big = !live && i == _talk.length - 1;
      items.add(big ? _bigAnswer(ex) : _smallAnswer(ex));
      items.add(SizedBox(height: big ? 0 : 14));
    }
    if (live) items.add(_liveLine());
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: items);
  }

  Widget _liveLine() {
    final text = _heard.isNotEmpty ? _heard : (_thinking ? _l('یه لحظه…', 'One moment…') : _l('دارم گوش می‌دم', 'Listening'));
    final real = _heard.isNotEmpty;
    return AnimatedSwitcher(
      duration: Motion.d(180),
      layoutBuilder: (cur, _) => cur ?? const SizedBox.shrink(),
      child: AutoText(
        text,
        key: ValueKey(real ? 'heard' : text),
        textAlign: TextAlign.center,
        textDirection: dirOf(text),
        maxLines: 5,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: real ? 26 : 15, fontWeight: real ? FontWeight.w700 : FontWeight.w500, color: real ? C.ink : C.sub, height: 1.5),
      ),
    );
  }

  Widget _smallAnswer(_Exchange ex) {
    final r = ex.reply!;
    return Opacity(
      opacity: 0.55,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        AutoText('«${ex.asked}»', textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(ex.asked), style: TextStyle(fontSize: 12.5, color: C.sub)),
        const SizedBox(height: 2),
        AutoText(ex.done ?? r.say, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: dirOf(r.say), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink, height: 1.45)),
      ]),
    );
  }

  Widget _bigAnswer(_Exchange ex) {
    final r = ex.reply!;
    final c = r.confirm;
    final people = r.items.where((i) => i.customer != null).toList();
    final lines = r.items.where((i) => i.customer == null).toList();
    final talking = _speakingEx == ex && _speaking;
    return Dismissible(
      key: ValueKey(ex),
      direction: DismissDirection.horizontal,
      onDismissed: (_) {
        if (_speakingEx == ex) _hush();
        setState(() => _talk.remove(ex));
      },
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
        AutoText('«${ex.asked}»', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: dirOf(ex.asked), style: TextStyle(fontSize: 13.5, color: C.sub)),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () {
            // tap the answer: hear it again / stop it
            if (!Tools.speakOn) return;
            if (talking) {
              _hush();
              _resume();
            } else {
              _say(ex.spoken, ex.fa, ex);
            }
          },
          child: _Typed(r.say, key: ValueKey('say-${identityHashCode(ex)}'), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: C.ink, height: 1.5), center: true),
        ),
        if (people.isNotEmpty) ...[
          const SizedBox(height: 14),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < people.length && i < 12; i++) _personChip(people[i], i),
          ]),
        ],
        if (lines.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final it in lines.take(6))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: AutoText(
                [it.title, if (it.subtitle.isNotEmpty) it.subtitle, if (it.trailing != null) it.trailing!].join(' · '),
                textAlign: TextAlign.center,
                textDirection: dirOf(it.title),
                style: TextStyle(fontSize: 15, color: C.ink.withAlpha(210), height: 1.5),
              ),
            ),
        ],
        if (c != null) ...[const SizedBox(height: 14), _confirmBlock(ex, c)],
        if (c == null) ...[const SizedBox(height: 14), _suggestions(ex)],
      ]),
    );
  }

  Widget _personChip(AsstItem it, int i) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 320 + 80 * i.clamp(0, 6)),
        curve: Curves.easeOutCubic,
        builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: child)),
        child: Tap(
          scale: 0.95,
          onTap: it.convId == null ? null : () => _openChat(it.convId!),
          child: Container(
            height: 40,
            padding: const EdgeInsetsDirectional.fromSTEB(6, 0, 14, 0),
            decoration: BoxDecoration(
              color: C.dark ? const Color(0x1FFFFFFF) : const Color(0xE6FFFFFF),
              borderRadius: BorderRadius.circular(20),
              boxShadow: C.dark ? const [] : const [BoxShadow(color: Color(0x1F5A4BDB), blurRadius: 14, offset: Offset(0, 4))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Avatar(customer: it.customer!, channel: it.channel, size: 28),
              const SizedBox(width: 8),
              AutoText(it.title, maxLines: 1, textDirection: dirOf(it.title), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
            ]),
          ),
        ),
      );

  /// A message waiting for your yes: the text, and «نه» / «بفرست» (or just say it).
  Widget _confirmBlock(_Exchange ex, AsstConfirm c) {
    final fa = ex.fa;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: C.dark ? const Color(0x14FFFFFF) : const Color(0xB3FFFFFF), borderRadius: BorderRadius.circular(22)),
        child: AutoText(c.preview, maxLines: c.recipients.length > 1 ? 16 : 6, overflow: TextOverflow.ellipsis, textAlign: TextAlign.start, textDirection: dirOf(c.preview), style: TextStyle(fontSize: 14.5, color: C.ink, height: 1.6)),
      ),
      const SizedBox(height: 12),
      if (ex.done != null)
        AutoText(ex.done!, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.greenInk))
      else if (ex.declined)
        AutoText(fa ? 'باشه، نفرستادم' : 'OK, not sent', style: TextStyle(fontSize: 14, color: C.sub))
      else ...[
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _pill(fa ? 'نه' : 'No', () {
            HapticFeedback.selectionClick();
            setState(() => ex.declined = true);
            _resume();
          }),
          const SizedBox(width: 10),
          _pill(c.yes ?? (fa ? 'بفرست' : 'Send'), () => _confirm(ex), primary: true, busy: ex.busy),
        ]),
        const SizedBox(height: 6),
        AutoText(fa ? 'یا فقط بگو «بفرست»' : 'or just say “send”', style: TextStyle(fontSize: 12, color: C.sub)),
      ],
    ]);
  }

  Widget _pill(String text, VoidCallback onTap, {bool primary = false, bool busy = false}) => Tap(
        onTap: busy ? null : onTap,
        scale: 0.95,
        child: Container(
          height: 44,
          constraints: const BoxConstraints(minWidth: 96),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: primary ? C.accent : (C.dark ? const Color(0x1FFFFFFF) : const Color(0xE6FFFFFF)), borderRadius: BorderRadius.circular(22)),
          child: busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : AutoText(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: primary ? Colors.white : C.ink)),
        ),
      );

  /// What you might ask next, as plain purple words.
  Widget _suggestions(_Exchange ex) {
    final fa = ex.fa;
    final hasPeople = ex.reply!.items.any((i) => i.customer != null);
    final opts = hasPeople
        ? [fa ? 'به همه‌شون جواب بده' : 'Reply to all of them', fa ? 'فروش امروز' : 'Today’s sales']
        : [fa ? 'کیا منتظرن؟' : 'Who’s waiting?', fa ? 'فروش امروز' : 'Today’s sales'];
    return Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 6, children: [
      for (final o in opts)
        Tap(
          scale: 0.95,
          onTap: () {
            _stt.cancel();
            setState(() => _listening = false);
            _ask(o);
          },
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: AutoText(o, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.accent))),
        ),
    ]);
  }

  /// «نقطه»: tap it to stop the voice and talk, or to finish talking now.
  Widget _nokteButton() => Semantics(
        button: true,
        label: _l('دستیار', 'Assistant'),
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            if (_speaking) {
              _hush();
              _listen();
            } else if (_listening && _heard.isNotEmpty) {
              _release();
              if (_rec == null) {
                _stt.stop();
                Future<void>.delayed(const Duration(milliseconds: 300), _finish);
              }
            } else if (!_listening && !_thinking) {
              _errRuns = 0;
              _listen();
            }
          },
          child: SizedBox(
            width: 120,
            height: 96,
            child: Center(
              child: AnimatedBuilder(
                animation: Listenable.merge([_life, VoiceEngine.I]),
                builder: (_, __) => CustomPaint(size: const Size(72, 72), painter: _Nokte(mood: _mood, level: _level, time: DateTime.now().millisecondsSinceEpoch / 1000.0)),
              ),
            ),
          ),
        ),
      );

  Widget _hintRow() {
    final hint = _note ??
        (_speaking
            ? _l('روی نقطه بزن تا ساکت شه', 'Tap the dot to stop')
            : _listening
                ? _l('حرف بزن، گوشم با توئه', 'Go ahead, I’m listening')
                : _thinking
                    ? _l('دارم فکر می‌کنم…', 'Thinking…')
                    : _l('برای بستن، بکش پایین', 'Swipe down to close'));
    final small = TextStyle(fontSize: 12.5, color: C.sub, fontWeight: FontWeight.w600);
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Tap(
        scale: 0.9,
        onTap: () {
          HapticFeedback.selectionClick();
          if (_typing) {
            setState(() => _typing = false);
            _listen();
          } else {
            _stt.cancel();
            _hush();
            setState(() {
              _listening = false;
              _typing = true;
            });
            _focus.requestFocus();
          }
        },
        child: Padding(padding: const EdgeInsets.all(6), child: AutoText(_typing ? _l('گفتن', 'Speak') : _l('نوشتن', 'Type'), style: small)),
      ),
      const SizedBox(width: 10),
      Flexible(child: AutoText(hint, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: C.sub))),
      const SizedBox(width: 10),
      Tap(
        scale: 0.9,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _langFa = !_uiFa);
          _stt.cancel();
          setState(() => _listening = false);
          _resume();
        },
        child: Padding(padding: const EdgeInsets.all(6), child: AutoText(_uiFa ? 'EN' : 'فا', style: small)),
      ),
    ]);
  }

  Widget _typeField() => Container(
        height: 48,
        padding: const EdgeInsetsDirectional.fromSTEB(18, 0, 6, 0),
        decoration: BoxDecoration(color: C.dark ? const Color(0x1FFFFFFF) : const Color(0xF2FFFFFF), borderRadius: BorderRadius.circular(24)),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _input,
              focusNode: _focus,
              autofocus: true,
              textInputAction: TextInputAction.send,
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) _ask(v.trim());
              },
              style: TextStyle(fontSize: 16, color: C.ink),
              decoration: InputDecoration(border: InputBorder.none, isDense: true, hintText: _l('بنویس… مثلاً «کیا منتظر جوابن؟»', 'Type… e.g. “who’s waiting?”'), hintStyle: TextStyle(color: C.sub)),
            ),
          ),
          Tap(
            scale: 0.9,
            onTap: () {
              final v = _input.text.trim();
              if (v.isNotEmpty) _ask(v);
            },
            child: Container(width: 38, height: 38, decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle), child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20)),
          ),
        ]),
      );
}

/// The answer appears letter by letter (fast), like it's being said.
class _Typed extends StatelessWidget {
  const _Typed(this.text, {super.key, required this.style, this.center = false});

  final String text;
  final TextStyle style;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final n = text.characters.length;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: (n * 22).clamp(250, 1400)),
      builder: (_, v, __) {
        final shown = text.characters.take((n * v).ceil()).toString();
        final align = center ? TextAlign.center : null;
        return Stack(alignment: Alignment.topCenter, children: [
          // the full text (invisible) keeps it from jumping in height
          Opacity(opacity: 0, child: AutoText(text, textAlign: align, textDirection: dirOf(text), style: style)),
          AutoText(shown, textAlign: align, textDirection: dirOf(text), style: style),
        ]);
      },
    );
  }
}

enum _Mood { idle, listening, thinking, speaking, confused }

/// «نقطه», simple: a purple circle with two small eyes and the red unread dot.
/// No mouth, nothing cartoonish — it breathes, grows a little with your voice,
/// glances aside while thinking, pulses softly while talking, and tilts when it
/// didn't understand.
class _Nokte extends CustomPainter {
  _Nokte({required this.mood, required this.level, required this.time});

  final _Mood mood;
  final double level;
  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final t = time;
    final c = Offset(w / 2, w / 2);
    final r = w * 0.40;
    var scale = 1 + 0.03 * math.sin(t * 2 * math.pi / 2.8); // slow breathing
    var tilt = 0.0;
    switch (mood) {
      case _Mood.listening:
        scale = 1 + 0.10 * level;
      case _Mood.speaking:
        scale = 1 + 0.04 * (0.5 + 0.5 * math.sin(t * 8));
      case _Mood.confused:
        tilt = -0.18;
      case _Mood.thinking:
      case _Mood.idle:
        break;
    }
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(tilt);
    canvas.scale(scale);
    // soft halo while listening
    if (mood == _Mood.listening) {
      canvas.drawCircle(Offset.zero, r * (1.12 + 0.18 * level), Paint()..color = const Color(0xFF6A55F0).withValues(alpha: 0.10 + 0.18 * level));
    }
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()..shader = const LinearGradient(begin: Alignment(-0.4, -1), end: Alignment(0.4, 1), colors: [Color(0xFF8C79FF), Color(0xFF5A4BDB)]).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );
    // eyes: two small rounded bars that blink now and then
    final blink = (t % 3.6) < 0.14 ? 0.15 : 1.0;
    var look = 0.0;
    if (mood == _Mood.thinking) look = math.sin(t * 2.2) * r * 0.16;
    final eyeW = r * 0.15, eyeH = r * 0.26 * blink;
    final eye = Paint()..color = Colors.white;
    for (final sx in [-1.0, 1.0]) {
      final e = Offset(sx * r * 0.22 + look, -r * 0.04);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: e, width: eyeW, height: eyeH), Radius.circular(eyeW / 2)), eye);
    }
    canvas.restore();
    // the red dot, like the unread badge
    final dot = Offset(w * 0.20, w * 0.18);
    canvas.drawCircle(dot, w * 0.11, Paint()..color = Colors.white);
    canvas.drawCircle(dot, w * 0.08, Paint()..color = const Color(0xFFE5484D));
  }

  @override
  bool shouldRepaint(_Nokte old) => true;
}
