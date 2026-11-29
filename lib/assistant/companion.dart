import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../app_state.dart';
import '../media/text_scan.dart' show parseReceipt, ReceiptInfo;
import '../media/voice_engine.dart';
import '../media_widgets.dart' show audioForPlayback, audioForRecording, micPermission, resolveMedia;
import '../screens/chat_screen.dart';
import '../screens/orders_screen.dart';
import '../server.dart';
import '../tools.dart';
import 'brain.dart';
import 'smart.dart';

/// What the open chat lets the assistant do with its message box.
class ComposerHook {
  ComposerHook({required this.fill, required this.send, required this.text});

  /// Puts [text] in the box (shown as written by the assistant). Empty clears it.
  final void Function(String text) fill;
  final VoidCallback send;
  final String Function() text;
}

/// The message boxes of the chats that are open, by conversation.
class Composers {
  static final _m = <String, ComposerHook>{};
  static void register(String convId, ComposerHook h) => _m[convId] = h;
  static void unregister(String convId, ComposerHook h) {
    if (_m[convId] == h) _m.remove(convId);
  }

  static ComposerHook? of(String convId) => _m[convId];
}

enum CompanionPhase { off, listening, hearing, thinking, speaking }

/// A small card under the top of the screen: an answer, or a question waiting for "yes".
class CompanionCard {
  CompanionCard({
    required this.title,
    this.sub = '',
    this.items = const [],
    this.yes,
    this.no,
    this.onYes,
    this.onNo,
    this.photo,
    this.fa = true,
  });

  final String title;
  final String sub;
  final List<AsstItem> items;
  final String? yes;
  final String? no;

  /// Does it, and answers with what to say ("sent ✓").
  final Future<String> Function()? onYes;
  final String Function()? onNo;
  final String? photo;
  final bool fa;
  bool busy = false;
  bool done = false;
  bool get asks => onYes != null && !done;
}

/// Inzo's assistant in "companion" mode: once on, it stays out of the way (a
/// little dot at the top) and listens like Siri — it only reacts when you speak,
/// and does what you say right there in the app: opens a chat, types a message
/// (you see it), goes to a tab, registers a receipt. Anything that changes
/// something waits for "yes". It never wakes up by voice: you turn it on
/// (hold the logo or the bottom bar) and off (tap the dot, or say «بسه»).
class Companion extends ChangeNotifier {
  Companion._();
  static final I = Companion._();

  /// The app's navigator (set in main).
  static GlobalKey<NavigatorState>? nav;

  /// Switches the home tab: 'chats' | 'contacts' | 'studio' | 'settings' (set by the home screen).
  static void Function(String where)? goTab;

  /// The chat on screen ("send him …").
  static String? chatId;

  AppState? _store;
  bool on = false;
  CompanionPhase phase = CompanionPhase.off;

  /// How loud you are (0..1), for the little waves.
  double level = 0;
  CompanionCard? card;
  Timer? _cardTimer;

  /// "Hold me to talk" under the logo, shown the first few times.
  bool hint = false;

  // ── where the dot is shown ──
  final _hosts = <Object>{};

  /// The header logo is on screen (then it turns into the dot, and the top pill isn't needed).
  bool get hasHost => _hosts.isNotEmpty;

  void host(Object who, bool visible) {
    final had = hasHost;
    visible ? _hosts.add(who) : _hosts.remove(who);
    if (had != hasHost) notifyListeners();
  }

  void showHint() {
    hint = true;
    notifyListeners();
    Future<void>.delayed(const Duration(seconds: 4), () {
      hint = false;
      notifyListeners();
    });
  }

  bool _lastFa = true;
  String t(String f, String e) => _lastFa ? f : e;

  /// The assistant's language on screen: Persian, unless you last spoke English.
  bool get fa => _lastFa;

  /// The home tab showing (0 = chats, where the logo turns into the dot).
  int homeTab = 0;
  void setHomeTab(int i) {
    if (homeTab == i) return;
    homeTab = i;
    notifyListeners();
  }

  // ───────────── on / off ─────────────

  Future<void> start(BuildContext context) async {
    if (on) return;
    _store = AppScope.read(context);
    _lastFa = true;
    on = true;
    phase = CompanionPhase.listening;
    card = null;
    HapticFeedback.mediumImpact();
    notifyListeners();
    if (VoiceEngine.I.playing) await VoiceEngine.I.pause();
    VoiceEngine.I.removeListener(_engine);
    VoiceEngine.I.addListener(_engine);
    if (!await micPermission()) {
      _show(CompanionCard(title: 'به میکروفون اجازه بده (تنظیمات گوشی)'), seconds: 5);
      stop();
      return;
    }
    await _earsOn();
  }

  Future<void> stop() async {
    if (!on) return;
    on = false;
    phase = CompanionPhase.off;
    level = 0;
    _gen++;
    await _earsOff();
    _hush();
    VoiceEngine.I.removeListener(_engine);
    HapticFeedback.lightImpact();
    notifyListeners();
  }

  /// Tap on the dot (or «بسه»): asks first.
  void askOff() {
    if (!on) return;
    _show(CompanionCard(
      title: t('دستیار خاموش بشه؟', 'Turn the assistant off?'),
      yes: t('خاموش کن', 'Turn off'),
      no: t('نه', 'No'),
      fa: _lastFa,
      onYes: () async {
        Future<void>.delayed(const Duration(milliseconds: 250), stop);
        return '';
      },
      onNo: () => '',
    ));
  }

  // ───────────── the card ─────────────

  void _show(CompanionCard? c, {int seconds = 0}) {
    _cardTimer?.cancel();
    card = c;
    notifyListeners();
    if (c != null && seconds > 0) {
      _cardTimer = Timer(Duration(seconds: seconds), () {
        if (card == c) {
          card = null;
          notifyListeners();
        }
      });
    }
  }

  void closeCard() => _show(null);

  /// The card's "yes" (button or voice).
  Future<void> yes() async {
    final c = card;
    if (c == null || !c.asks || c.busy) return;
    HapticFeedback.mediumImpact();
    c.busy = true;
    notifyListeners();
    String said;
    try {
      said = await c.onYes!();
    } catch (_) {
      said = t('انجام نشد؛ دوباره امتحان کن', 'That didn’t work — try again');
    }
    c.busy = false;
    if (said.isEmpty) {
      _show(null);
      return;
    }
    final done = CompanionCard(title: said, fa: c.fa)..done = true;
    _show(done, seconds: 3);
    _say(said, c.fa);
  }

  void no() {
    final c = card;
    if (c == null || !c.asks) return;
    final said = c.onNo?.call() ?? '';
    _show(null);
    if (said.isNotEmpty) _say(said, c.fa);
  }

  // ───────────── ears ─────────────

  final _stt = SpeechToText();
  bool _sttReady = false;
  String? _faLocale;
  int _errRuns = 0;
  int _gen = 0; // bumped on stop / pause, so late callbacks are ignored

  /// The phone's own recogniser when it knows Persian (and the admin didn't
  /// switch listening to the server); otherwise Inzo's server.
  bool get _device => _faLocale != null && !Server.on('asst_server_stt', fallback: false);

  Future<void> _prepare() async {
    if (_sttReady) return;
    try {
      _sttReady = await _stt.initialize(onStatus: _onStatus, onError: (_) => _deviceAgain(error: true));
      if (_sttReady) {
        final all = await _stt.locales();
        final fa = all.where((l) => l.localeId.toLowerCase().replaceAll('-', '_').startsWith('fa')).toList();
        _faLocale = fa.isEmpty ? null : fa.first.localeId;
      }
    } catch (_) {
      _sttReady = false;
    }
  }

  Future<void> _earsOn() async {
    if (!on || phase == CompanionPhase.thinking || phase == CompanionPhase.speaking) return;
    phase = CompanionPhase.listening;
    level = 0;
    notifyListeners();
    await _prepare();
    if (!on) return;
    if (_device) {
      await _deviceListen();
    } else {
      await _captureListen();
    }
  }

  Future<void> _earsOff() async {
    _gen++;
    _vad?.cancel();
    _vad = null;
    if (_capturing) {
      _capturing = false;
      await InzoNative.capStop();
    }
    try {
      await _stt.cancel();
    } catch (_) {}
  }

  // ── the phone's recogniser: restarts quietly after silence ──

  DateTime? _lastWords;
  String _words = '';

  Future<void> _deviceListen() async {
    final gen = _gen;
    _words = '';
    try {
      await _stt.listen(
        onResult: (r) => _onDeviceResult(r, gen),
        localeId: _faLocale,
        listenFor: const Duration(seconds: 50),
        pauseFor: const Duration(milliseconds: 1100),
        onSoundLevelChange: (l) {
          if (gen != _gen) return;
          level = ((l + 2) / 12).clamp(0.0, 1.0);
          notifyListeners();
        },
        listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: true, listenMode: ListenMode.dictation),
      );
    } catch (_) {
      _deviceAgain(error: true);
    }
  }

  void _onDeviceResult(SpeechRecognitionResult r, int gen) {
    if (gen != _gen || !on) return;
    final w = r.recognizedWords.trim();
    if (w.isNotEmpty && w != _words) {
      _words = w;
      _lastWords = DateTime.now();
      _errRuns = 0;
      if (phase != CompanionPhase.hearing) {
        phase = CompanionPhase.hearing;
        notifyListeners();
      }
    }
    if (r.finalResult && w.isNotEmpty) {
      final hearMs = _lastWords == null ? 0 : DateTime.now().difference(_lastWords!).inMilliseconds;
      _gen++;
      _stt.cancel();
      _heard(w, 'device', hearMs);
    }
  }

  void _onStatus(String s) {
    if (!on || !_device) return;
    if (s == 'done' || s == 'notListening') {
      if (phase == CompanionPhase.listening || (phase == CompanionPhase.hearing && _words.isEmpty)) _deviceAgain();
    }
  }

  /// Silence (or a hiccup): listen again, without a sound or a flicker.
  void _deviceAgain({bool error = false}) {
    if (!on || phase == CompanionPhase.thinking || phase == CompanionPhase.speaking) return;
    if (error) _errRuns++;
    final wait = _errRuns > 4 ? 2500 : 300;
    final gen = ++_gen;
    Future<void>.delayed(Duration(milliseconds: wait), () {
      if (gen != _gen || !on) return;
      if (phase == CompanionPhase.hearing) phase = CompanionPhase.listening;
      _deviceListen();
    });
  }

  // ── Inzo's server: record, and send only what you said (only when you speak) ──

  Timer? _vad;
  bool _capturing = false;
  String? _capPath;
  DateTime _capAt = DateTime.now();
  double _floor = -50; // the room's own noise
  int _loud = 0, _quiet = 0;
  DateTime? _speechAt, _speechEnd;

  Future<void> _captureListen() async {
    final gen = _gen;
    await audioForRecording();
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/asst_${DateTime.now().millisecondsSinceEpoch}.m4a';
    if (gen != _gen || !on) return;
    final ok = await InzoNative.capStart(path);
    if (!ok) {
      _show(CompanionCard(title: t('میکروفون در دسترس نیست', 'The microphone isn’t available')), seconds: 5);
      stop();
      return;
    }
    _capturing = true;
    _capPath = path;
    _capAt = DateTime.now();
    _loud = 0;
    _quiet = 0;
    _speechAt = null;
    _speechEnd = null;
    _vad?.cancel();
    _vad = Timer.periodic(const Duration(milliseconds: 70), (_) => _tick(gen));
  }

  bool _ticking = false;

  Future<void> _tick(int gen) async {
    if (_ticking || gen != _gen || !_capturing) return;
    _ticking = true;
    try {
      final db = await InzoNative.capLevel();
      if (gen != _gen || !_capturing) return;
      final now = DateTime.now();
      // the room's noise: follows quiet moments quickly, loud ones slowly
      if (_speechAt == null) _floor = db < _floor ? _floor * 0.7 + db * 0.3 : _floor + (db - _floor) * 0.01;
      _floor = _floor.clamp(-75.0, -28.0);
      final thr = (_floor + 13).clamp(-50.0, -18.0);
      level = ((db - _floor) / 28).clamp(0.0, 1.0);
      if (db > thr) {
        _loud++;
        _quiet = 0;
        if (_speechAt == null && _loud >= 3) {
          _speechAt = now.subtract(const Duration(milliseconds: 210));
          phase = CompanionPhase.hearing;
        }
      } else {
        _loud = 0;
        if (_speechAt != null) {
          _quiet++;
          _speechEnd ??= now;
          if (_quiet * 70 >= 900) {
            _endCapture(gen);
            return;
          }
        }
      }
      if (db > thr) _speechEnd = null;
      // nothing said for a while: start a fresh (small) recording
      if (_speechAt == null && now.difference(_capAt).inSeconds > 25) {
        _vad?.cancel();
        _capturing = false;
        await InzoNative.capStop();
        _deleteQuietly(_capPath);
        if (gen == _gen && on) _captureListen();
        return;
      }
      // a very long sentence: answer it anyway
      if (_speechAt != null && now.difference(_speechAt!).inSeconds > 20) {
        _endCapture(gen);
        return;
      }
      notifyListeners();
    } finally {
      _ticking = false;
    }
  }

  Future<void> _endCapture(int gen) async {
    _vad?.cancel();
    _vad = null;
    _capturing = false;
    await InzoNative.capStop();
    final path = _capPath;
    final spoke = _speechAt == null ? 0 : (_speechEnd ?? DateTime.now()).difference(_speechAt!).inMilliseconds;
    final end = _speechEnd ?? DateTime.now();
    if (gen != _gen || !on) return;
    level = 0;
    if (path == null || spoke < 350) {
      _deleteQuietly(path);
      _captureListen(); // a cough, a click: keep listening
      return;
    }
    phase = CompanionPhase.thinking;
    notifyListeners();
    await audioForPlayback();
    try {
      var text = await Tools.transcribe('asst', path, language: '', keep: false);
      if (!_usable(text) || !_faOrEn(text)) text = await Tools.transcribe('asst', path, language: 'fa', keep: false);
      _deleteQuietly(path);
      if (gen != _gen || !on) return;
      if (!_usable(text)) {
        phase = CompanionPhase.listening;
        _earsOn();
        return;
      }
      _heard(text.trim(), 'server', DateTime.now().difference(end).inMilliseconds);
    } catch (_) {
      _deleteQuietly(path);
      if (gen != _gen || !on) return;
      phase = CompanionPhase.listening;
      _show(CompanionCard(title: t('صدا به متن نشد؛ دوباره بگو', 'Couldn’t hear that — say it again')), seconds: 3);
      _earsOn();
    }
  }

  static void _deleteQuietly(String? p) {
    if (p == null) return;
    try {
      File(p).deleteSync();
    } catch (_) {}
  }

  /// Not an id, a code or empty (the service sometimes answers with a job id).
  static bool _usable(String t) {
    final x = t.trim();
    if (x.length < 2) return false;
    if (RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-').hasMatch(x)) return false;
    if (RegExp(r'^[A-Za-z0-9_\-]{16,}$').hasMatch(x)) return false;
    return true;
  }

  /// Persian, or real English (not another script or Persian in English letters).
  static bool _faOrEn(String t) {
    if (Tools.isPersian(t)) return true;
    if (RegExp(r'[^\u0000-ɏ\s\d\p{P}\p{S}]', unicode: true).hasMatch(t)) return false;
    final words = t.toLowerCase().split(RegExp(r"[^a-z']+")).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return false;
    const en = {
      'a', 'the', 'is', 'are', 'i', 'you', 'he', 'she', 'it', 'we', 'they', 'me', 'my', 'your', 'him', 'her', 'them', 'what', 'who', 'how', 'many',
      'to', 'of', 'in', 'on', 'for', 'from', 'with', 'and', 'or', 'not', 'no', 'yes', 'ok', 'please', 'thanks', 'hi', 'hello', 'do', 'can', 'show',
      'tell', 'send', 'open', 'write', 'go', 'chat', 'chats', 'message', 'messages', 'order', 'orders', 'sales', 'today', 'waiting', 'unread', 'receipt',
    };
    return words.where(en.contains).length / words.length >= 0.4;
  }

  // ───────────── answering ─────────────

  static final _yesRe = RegExp(r'^(آره|اره|بله|باشه|اوکی|بفرست|بفرستش|انجام بده|انجامش بده|ارسال کن|ثبت کن|ثبتش کن|حتما|خاموش کن|yes|yeah|ok|okay|send|send it|do it|go ahead)( .{0,10})?$', caseSensitive: false);
  static final _noRe = RegExp(r'^(نه|نفرست|ولش کن|بیخیال|لغو|کنسل|no|nope|cancel|don.t)( .{0,10})?$', caseSensitive: false);
  static final _offRe = RegExp(r'^(بسه|خاموش شو|برو بخواب|خداحافظ|دیگه کاری ندارم|stop listening|goodbye|bye)[ .!]*$', caseSensitive: false);

  int _turn = 0;

  Future<void> _heard(String text, String how, int hearMs) async {
    final store = _store;
    if (store == null || !on) return;
    final turn = ++_turn;
    final t0 = DateTime.now();
    phase = CompanionPhase.thinking;
    level = 0;
    notifyListeners();
    final s = AssistantBrain.norm(text);
    final fa = !RegExp(r'[A-Za-z]').hasMatch(text) || Tools.isPersian(text);
    _lastFa = fa;
    // a question is waiting: «آره» / «نه» / «بفرست»
    if (card?.asks == true) {
      if (_yesRe.hasMatch(s)) {
        phase = CompanionPhase.listening;
        await yes();
        _resumeSoon();
        return;
      }
      if (_noRe.hasMatch(s)) {
        phase = CompanionPhase.listening;
        no();
        _resumeSoon();
        return;
      }
    }
    if (_offRe.hasMatch(s)) {
      phase = CompanionPhase.listening;
      askOff();
      _say(t('خاموش بشم؟', 'Turn off?'), fa);
      return;
    }
    var reply = AssistantBrain(store, chatId: chatId, fa: fa).handle(text);
    var answer = 'local';
    if (reply.unsure && SmartAssistant.available) {
      answer = 'smart';
      try {
        reply = await SmartAssistant(store, fa: fa, chatId: chatId).ask(text).timeout(const Duration(seconds: 18)) ??
            AsstReply(t('الان نتونستم جواب بدم؛ یه بار دیگه بپرس', 'I couldn’t answer just now — ask once more'), unsure: true);
      } catch (_) {
        reply = AsstReply(t('الان نتونستم جواب بدم؛ یه بار دیگه بپرس', 'I couldn’t answer just now — ask once more'), unsure: true);
      }
    }
    if (turn != _turn || !on) return;
    if (reply.compose != null || reply.openConv != null || reply.goTo != null || reply.receipt != null || reply.confirm != null) answer = 'action';
    final thinkMs = DateTime.now().difference(t0).inMilliseconds;
    final voiceMs = await _present(reply, fa);
    _timing(how, answer, hearMs, thinkMs, voiceMs);
  }

  /// Does what the answer says, shows a card, and says it. → ms until the voice started.
  Future<int> _present(AsstReply r, bool fa) async {
    final store = _store!;
    if (r.goTo != null) _go(r.goTo!);
    if (r.openConv != null) openChat(r.openConv!);
    if (r.receipt != null) {
      await _receipt(r.receipt!, fa);
      return 0;
    }
    if (r.compose != null) {
      final cv = r.compose!;
      openChat(cv.convId);
      await Future<void>.delayed(const Duration(milliseconds: 420));
      Composers.of(cv.convId)?.fill(cv.text);
      _show(CompanionCard(
        title: r.say,
        sub: cv.text,
        yes: t('بفرست', 'Send'),
        no: t('نه', 'No'),
        fa: fa,
        onYes: () async {
          final c = store.conversation(cv.convId);
          if (c == null) return t('این گفتگو پیدا نشد', 'That chat is gone');
          final hook = Composers.of(cv.convId);
          if (hook != null && hook.text().trim().isNotEmpty) {
            hook.send();
          } else {
            store.send(c, cv.text);
          }
          return t('فرستادم ✓', 'Sent ✓');
        },
        onNo: () {
          Composers.of(cv.convId)?.fill('');
          return t('باشه، نفرستادم', 'OK, not sent');
        },
      ));
    } else if (r.confirm != null) {
      final c = r.confirm!;
      _show(CompanionCard(
        title: r.say,
        sub: c.preview,
        yes: c.yes ?? t('آره', 'Yes'),
        no: t('نه', 'No'),
        fa: fa,
        onYes: c.run,
        onNo: () => t('باشه', 'OK'),
      ));
    } else if (r.items.isNotEmpty) {
      _show(CompanionCard(title: r.say, items: r.items.take(8).toList(), fa: fa), seconds: 12);
    } else {
      _show(CompanionCard(title: r.say, fa: fa), seconds: 5);
    }
    return _say(r.speech ?? r.say, fa);
  }

  void _go(String where) {
    final n = nav?.currentState;
    if (n == null) return;
    if (where == 'orders') {
      n.push(CupertinoPageRoute<void>(builder: (_) => OrdersScreen()));
      return;
    }
    n.popUntil((r) => r.isFirst);
    goTab?.call(where);
  }

  void openChat(String id) {
    if (chatId == id) return;
    nav?.currentState?.push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: id)));
  }

  /// Reads the receipt photo (on the phone), then asks.
  Future<void> _receipt(AsstReceipt job, bool fa) async {
    final store = _store!;
    final c = store.conversation(job.convId);
    final photo = c?.messages.where((m) => m.id == job.photoId).firstOrNull;
    final order = store.orders.where((o) => o.id == job.orderId).firstOrNull;
    if (c == null || photo == null || order == null) {
      _show(CompanionCard(title: t('رسید پیدا نشد', 'Receipt not found'), fa: fa), seconds: 4);
      _resumeSoon();
      return;
    }
    final cust = store.customer(c.customerId);
    _show(CompanionCard(title: t('دارم رسید ${cust.show(true)} رو می‌خونم…', 'Reading ${cust.show(false)}’s receipt…'), fa: fa));
    String? path;
    var info = const ReceiptInfo();
    try {
      final ctx = nav?.currentContext;
      if (ctx != null) path = await resolveMedia(ctx, photo);
      if (path != null) info = parseReceipt(await InzoNative.recognizeText(path) ?? const []);
    } catch (_) {}
    if (!on) return;
    final amount = info.amount ?? order.total;
    final differs = info.amount != null && info.amount != order.total;
    final title = t('رسید ${cust.show(true)} · ${money(amount, true)}', '${cust.show(false)}’s receipt · ${money(amount, false)}');
    final sub = [
      t('برای سفارش #${order.number} ثبتش کنم${job.thank ? ' و ازش تشکر کنم' : ''}؟', 'Register it for order #${order.number}${job.thank ? ' and thank them' : ''}?'),
      if (differs) t('مبلغ رسید با سفارش (${money(order.total, true)}) فرق داره', 'Differs from the order (${money(order.total, false)})'),
      if (info.amount == null) t('مبلغ از روی عکس خونده نشد؛ مبلغ سفارش ثبت می‌شه', 'Couldn’t read the amount; the order total is used'),
    ].join('\n');
    _show(CompanionCard(
      title: title,
      sub: sub,
      photo: path,
      yes: t('آره، ثبت کن', 'Yes, register'),
      no: t('نه', 'No'),
      fa: fa,
      onYes: () async {
        store.registerReceipt(c, photo, amount, order, ref: info.tracking);
        if (job.thank) {
          store.send(c, fa ? 'ممنون ${cust.first(true)} جان، رسیدت ثبت شد 🌸' : 'Thanks ${cust.first(false)}, your receipt is registered 🌸');
        }
        return job.thank ? t('رسید ثبت شد و تشکر کردم ✓', 'Registered and thanked ✓') : t('رسید ثبت شد ✓', 'Receipt registered ✓');
      },
      onNo: () => t('باشه، ثبت نکردم', 'OK, not registered'),
    ));
    await _say(t('رسید ${cust.first(true)}، ${money(amount, true)}. ثبتش کنم؟', '${cust.first(false)}’s receipt, ${money(amount, false)}. Register it?'), fa);
  }

  // ───────────── voice ─────────────

  bool _talking = false;
  bool _started = false;
  Timer? _talkLimit;

  /// Says [text] (ears off while it talks). → ms until the voice started (0 if silent).
  Future<int> _say(String text, bool fa) async {
    final clean = text.replaceAll(RegExp(r'[✓✔︎🌸]'), '').trim();
    if (!on) return 0;
    if (!Tools.speakOn || clean.isEmpty) {
      _resumeSoon();
      return 0;
    }
    final t0 = DateTime.now();
    _talking = true; // from now until the voice ends, the ears stay off
    _started = false;
    await _earsOff();
    phase = CompanionPhase.speaking;
    notifyListeners();
    try {
      final path = await Tools.speak(clean, fa: fa);
      if (!on) return 0;
      await audioForPlayback();
      final ms = DateTime.now().difference(t0).inMilliseconds;
      _talkLimit?.cancel();
      _talkLimit = Timer(const Duration(seconds: 40), _doneTalking);
      // play() finishes when the voice has ended: then listen again
      VoiceEngine.I.play('assistant_${DateTime.now().millisecondsSinceEpoch}', path, title: 'Inzo', kind: 'assistant').then((_) {
        if (_talking) _doneTalking();
      }, onError: (Object _) {
        if (_talking) _doneTalking();
      });
      _started = true;
      return ms;
    } catch (_) {
      _doneTalking();
      return 0;
    }
  }

  /// Something else started playing (a voice message): stop waiting for ours.
  void _engine() {
    if (!_talking || !_started) return;
    final e = VoiceEngine.I;
    if (e.currentKind != null && e.currentKind != 'assistant') _doneTalking();
  }

  void _doneTalking() {
    _talkLimit?.cancel();
    _talking = false;
    _started = false;
    if (!on) return;
    phase = CompanionPhase.listening;
    notifyListeners();
    _resumeSoon();
  }

  void _hush() {
    _talkLimit?.cancel();
    _talking = false;
    if (VoiceEngine.I.currentKind == 'assistant') VoiceEngine.I.stop();
  }

  void _resumeSoon() {
    if (!on || _talking) return;
    phase = CompanionPhase.listening;
    notifyListeners();
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      if (on && !_talking && phase == CompanionPhase.listening && !_capturing) _earsOn();
    });
  }

  // ───────────── timings (the AI page shows them) ─────────────

  void _timing(String hear, String answer, int hearMs, int thinkMs, int voiceMs) {
    Server.call('POST', '/assistant/turn', body: {
      'platform': Server.platform,
      'hear': hear,
      'answer': answer,
      'hear_ms': hearMs,
      'think_ms': thinkMs,
      'voice_ms': voiceMs,
      'total_ms': hearMs + thinkMs + voiceMs,
    }).catchError((Object _) => <String, dynamic>{});
  }
}
