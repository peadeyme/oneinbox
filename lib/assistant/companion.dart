import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:inzo_native/inzo_native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app_state.dart';
import '../data.dart';
import '../media/dictation.dart';
import '../media/shenava_stt.dart';
import '../media/voice_model.dart';
import '../media/voice_print.dart';
import '../ops.dart';
import '../receipt_check.dart';
import '../media.dart';
import '../media/text_scan.dart' show parseReceipt, ReceiptInfo;
import '../media/voice_engine.dart';
import '../media_widgets.dart' show audioForPlayback, audioForRecording, micPermission, resolveMedia, resolveMediaWith;
import '../screens/chat_screen.dart';
import '../screens/orders_screen.dart';
import '../screens/customer_detail_screen.dart';
import '../screens/order_detail_screen.dart';
import '../screens/today_screen.dart';
import '../screens/receipt_review_screen.dart';
import '../screens/voice_enroll_screen.dart';
import '../server.dart';
import '../tools.dart';
import 'brain.dart';
import 'did.dart';
import 'row_marks.dart';
import 'hearing.dart';
import 'help_screen.dart';
import 'misses.dart';
import 'test_mode.dart';
import 'memory.dart';
import 'pointer.dart';
import 'read_aloud.dart';
import 'prefs.dart';
import 'smart.dart';
import 'job_talk.dart';
import 'jobs.dart';
import 'studio_jobs.dart' show CaptionDraft;
import '../ai/seller_brain.dart' show FindItem, ProductFinder;

/// What the open chat lets the assistant do with its message box.
class ComposerHook {
  ComposerHook({required this.fill, required this.send, required this.text, this.record, this.rewrite, this.tool});

  /// Opens one of the chat's tools ('tools' | 'invoice' | 'order' | 'payment' | 'address' |
  /// 'summary'). Null = opened; a text = why it can't be here.
  final Future<String?> Function(String id)? tool;

  /// The box's own tools by name: 'shorter' | 'formal' | 'friendly' | 'better' | 'en' | 'fa'.
  final Future<void> Function(String how)? rewrite;

  /// Records a voice for this chat; it's sent after 2 s of quiet (or the send button).
  /// Completes true when sent, false when cancelled.
  final Future<bool> Function()? record;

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

/// NX2 (22-12): a sentence with more than one job, shown as steps that get ticked.
class AsstJob {
  AsstJob(this.steps);

  final List<String> steps;
  int done = 0;
  bool failed = false;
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
    this.speak = '',
    this.composeConv,
    this.composeText = '',
    this.undo = false,
    this.tones = false,
    this.log = const [],
    this.pick = false,
    this.chips = const [],
    this.copy = '',
  });

  /// Next steps to tap (what it says, what it means), and the text «کپی» copies.
  final List<(String, String)> chips;
  final String copy;

  /// F6: «کدوم؟» — its choices carry the numbers you say.
  final bool pick;

  /// NX5: what was done, each with «برگردون».
  final List<AsstDid> log;

  /// X8 (19-12): the draft in the box can be changed from the card (بهترش کن، صمیمی‌تر…) before it goes.
  final bool tones;
  /// The tone last asked for (its chip shows picked).
  String? tone;

  /// A message waiting to be sent into this chat (R6: «نه، بنویس …» changes it).
  final String? composeConv;
  final String composeText;
  /// «برگردون» takes the message just sent back (R5).
  final bool undo;

  /// What to say out loud for it (when it isn't the title).
  final String speak;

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
  static String? _chatId;
  static String? get chatId => _chatId;

  /// Opening or leaving a chat closes a «کدوم؟» card (13-12, O4) and moves the pointer's rest.
  static set chatId(String? v) {
    if (v == _chatId) return;
    _chatId = v;
    // «کدوم؟» answered with a finger on the row: those words mean this chat from now on
    if (v != null && RowMarks.I.value.choosing && AssistantBrain.lastChoices.contains(v) && AssistantBrain.lastChoiceWords.isNotEmpty) {
      AsstMemory.I.learnName(AssistantBrain.lastChoiceWords, v);
    }
    RowMarks.clear();
    scheduleMicrotask(() {
      final c = I.card;
      if (c != null && !c.asks) I.card = null;
      AssistantBrain.lastChoices = [];
      I.notifyListeners();
    });
  }

  /// Picks a messenger's tab in the chats list ('tg', 'ig'…). Set by the inbox.
  static void Function(String channelId)? inboxTab;

  /// Opens the assistant's chat page (Studio → Assistant, keyboard up). Set by the home screen.
  static VoidCallback? openAssistant;

  AppState? _store;

  /// The chat everything you say now is about (shown small by the pointer).
  String? get chatName {
    final st = _store, id = chatId;
    if (st == null || id == null) return null;
    final c = st.conversation(id);
    return c == null ? null : st.customer(c.customerId).show(fa);
  }
  bool on = false;
  CompanionPhase phase = CompanionPhase.off;

  /// How loud you are (0..1), for the little waves.
  double level = 0;
  CompanionCard? card;
  Timer? _cardTimer;

  // ── what you say, in one dark bar at the bottom: live, then command / message in two colours (NX3) ──
  String said = '';
  List<(String, bool)> saidParts = const [];
  String saidNote = '';
  Timer? _saidT;

  /// The capsule shows an answer of its own (not what you said): with a ✓ when it did something.
  bool saidInfo = false, saidDone = false;

  /// A short answer in the capsule.
  void tell(String text, {int ms = 3500, bool done = false}) {
    if (!on || text.trim().isEmpty) return;
    _showSaid(text.trim(), const [], ms: ms);
    saidInfo = true;
    saidDone = done;
    if (done) AsstPointer.I.ok();
  }

  /// F10: the job is done — what you said goes after a beat, it doesn't sit there.
  void _saidOver(String text) {
    if (said != text || saidInfo) return;
    _saidT?.cancel();
    _saidT = Timer(const Duration(milliseconds: 900), () {
      if (said == text) clearSaid();
    });
  }

  void _showSaid(String text, List<(String, bool)> parts, {String note = '', int ms = 2600}) {
    saidInfo = saidDone = false;
    said = text;
    saidParts = parts;
    saidNote = note;
    _saidT?.cancel();
    _saidT = Timer(Duration(milliseconds: ms), clearSaid);
    notifyListeners();
  }

  void clearSaid() {
    _saidT?.cancel();
    if (said.isEmpty) return;
    said = '';
    saidParts = const [];
    notifyListeners();
  }

  /// NX2: the steps of a sentence with more than one job.
  AsstJob? job;
  Timer? _jobT;

  void _endJob({int ms = 2200}) {
    final j = job;
    _jobT?.cancel();
    if (j == null) return;
    _jobT = Timer(Duration(milliseconds: ms), () {
      if (job == j) {
        job = null;
        notifyListeners();
      }
    });
  }

  /// A second job kept while «کدوم؟» waits for your answer.
  (String, DateTime)? _held2;

  // ── NX1: the rows' numbers while you talk (or right after it turns on) ──
  Timer? _marksT;
  DateTime _numbersUntil = DateTime(2000);
  DateTime _choiceUntil = DateTime(2000);

  void _marks() {
    if (RowMarks.I.value.choosing) {
      if (DateTime.now().isAfter(_choiceUntil) || AssistantBrain.lastChoices.isEmpty) RowMarks.clear();
      return;
    }
    final list = on && _chatId == null && homeTab == 0 && !(nav?.currentState?.canPop() ?? true);
    // F9: only while you talk, and they stay a moment after (500 ms made them blink with every breath)
    if (list && phase == CompanionPhase.hearing && card == null) _numbersUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    if (!list || card != null || DateTime.now().isAfter(_numbersUntil)) {
      RowMarks.clear();
      return;
    }
    final ids = AsstTarget.visibleIds('chat:');
    RowMarks.set({for (var i = 0; i < ids.length; i++) ids[i].substring(5): i + 1});
  }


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

  // the app goes to the background: the microphone is let go at once (13-12, P1)
  late final _life = AppLifecycleListener(
    onHide: () {
      if (on) unawaited(holdEars());
    },
    onShow: () {
      if (on) releaseEars();
    },
  );

  /// Hold-to-talk: the first sentence right after turning on is heard without holding.
  bool _firstTurn = false;

  /// 19-12: turned off only so the voice page could use the mic → on again when it closes.
  static bool resumeAfterVoice = false;

  Future<void> resumeIfPaused() async {
    if (!resumeAfterVoice) return;
    resumeAfterVoice = false;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final ctx = nav?.currentContext;
    if (ctx != null && ctx.mounted && !on) await start(ctx);
  }

  Future<void> start(BuildContext context, {Offset? from}) async {
    _life; // listening from the first start
    _firstTurn = true;
    if (ptt) _pttHeld = true;
    if (on) return;
    _store = AppScope.read(context);
    _lastFa = true;
    on = true;
    phase = CompanionPhase.listening;
    card = null;
    _watch?.cancel();
    _stuckSince = null;
    _watch = Timer.periodic(const Duration(seconds: 2), (_) => _watchdog());
    _numbersUntil = DateTime(2000);
    offUntil = null;
    _marksT?.cancel();
    _marksT = Timer.periodic(const Duration(milliseconds: 160), (_) => _marks());
    AsstPointer.I.show(MediaQuery.sizeOf(context), from: from);
    AsstScreen.on();
    // the screen doesn't dim or lock while the assistant is on
    unawaited(WakelockPlus.enable().catchError((_) {}));
    // this account's names and habits (the first time: a full look at the chats, once)
    unawaited(AsstMemory.I.load(_store!));
    await loadPtt();
    await AsstPrefs.load();
    // the half hour with its voice isn't over yet: ready to speak
    if (speaks) unawaited(PhoneVoice.I.warm());
    _aliveAt = DateTime.now();
    _noisy = 0;
    _noisyTold = false;
    // the on-phone model isn't there yet: get it now (Wi-Fi or mobile data), the server listens meanwhile
    unawaited(_store!.ensureSttModel());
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
    // Z16: once, if it doesn't know your voice yet — teach it now (3 sentences)?
    try {
      final p = await SharedPreferences.getInstance();
      if (!VoicePrint.I.enrolled && p.getBool('vp_offered') != true && ShenavaStt.I.ready) {
        await p.setBool('vp_offered', true);
        final fa = _store!.isFa;
        card = CompanionCard(
          title: fa ? 'صدات رو یادم بده؟' : 'Teach me your voice?',
          sub: fa ? 'سه جمله بخونی، بعد فقط به صدای خودت گوش می‌دم (نه ماشین و مغازه)' : 'Read three sentences and I’ll listen only to you',
          yes: fa ? 'بریم' : 'Go',
          no: fa ? 'بعداً' : 'Later',
          fa: fa,
          onYes: () async {
            // 19-12: the assistant lets go of the mic first, or the enrolment can't record
            final n = nav?.currentState;
            unawaited(Future<void>.delayed(const Duration(milliseconds: 50), () async {
              await stop();
              resumeAfterVoice = true;
              await Future<void>.delayed(const Duration(milliseconds: 400));
              n?.push(CupertinoPageRoute<void>(builder: (_) => const VoiceEnrollScreen()));
            }));
            return '';
          },
        );
        notifyListeners();
      }
    } catch (_) {}
    // a suggestion only (never acts by itself): who's been waiting long
    final st = _store!;
    final long = st.sortedConversations
        .where((c) => c.isPrivate && c.kind != 'saved' && !c.personal && st.customer(c.customerId).special == null && st.needsYou(c) && DateTime.now().difference(c.lastAt).inHours >= 2)
        .toList();
    if (long.isNotEmpty) AssistantBrain.lastList = long.map((c) => c.id).toList();
    // P12 (23-12): nothing comes over the page at the start — «کیا منتظرن؟» tells you when you ask
    await _earsOn();
  }

  /// P11: the last time it was really used (your words, a job, a question open).
  DateTime _aliveAt = DateTime.now();

  /// G7: how often lately someone else's voice (or music) was heard, and the one hint about it.
  int _noisy = 0;
  bool _noisyTold = false;

  // 19-12 (video: at the end it heard nothing / did nothing until closed): nobody is
  // listening, nothing is talking or waiting on you for a while → it listens again
  Timer? _watch;
  DateTime? _stuckSince;

  void _watchdog() {
    if (!on) {
      _watch?.cancel();
      return;
    }
    final asking = card?.asks ?? false;
    // P11: nobody talked to it for a while → off by itself (with «برگردون» for a moment)
    if (asking || _talking || dictating || _held || _pttHeld || job != null || AsstPointer.I.busy || phase == CompanionPhase.thinking) _aliveAt = DateTime.now();
    if (AsstPrefs.idle > 0 && DateTime.now().difference(_aliveAt).inSeconds >= AsstPrefs.idle * 60) {
      askOff();
      return;
    }
    final idle = !_talking && !_phoneListening && !_stt.isListening && !_capturing && !_capStarting && !_held && !dictating &&
        !(ptt && !_pttHeld) && !asking && !AsstPointer.I.busy;
    if (!idle) {
      _stuckSince = null;
      return;
    }
    _stuckSince ??= DateTime.now();
    final wait = phase == CompanionPhase.thinking ? 20 : 5;
    if (DateTime.now().difference(_stuckSince!).inSeconds < wait) return;
    _stuckSince = null;
    Ops.event('asst', k: 'watchdog', v: phase.name);
    phase = CompanionPhase.listening;
    notifyListeners();
    unawaited(_earsOn());
  }

  Future<void> stop() async {
    if (!on) return;
    on = false;
    _watch?.cancel();
    _watch = null;
    phase = CompanionPhase.off;
    _marksT?.cancel();
    RowMarks.clear();
    job = null;
    _held2 = null;
    said = '';
    // C7: its cards go with it
    _composeWatch?.cancel();
    card = null;
    folded = false;
    ReadAloud.I.clear();
    _pace = 1;
    AsstPointer.I.hide();
    AsstScreen.off();
    unawaited(WakelockPlus.disable().catchError((_) {}));
    _held = false;
    level = 0;
    _gen++;
    await _earsOff();
    // a recorder that was still starting is closed too, a moment later (13-12, P1)
    // and once more a little later (19-12: a recorder that took longer to start)
    for (final ms in const [700, 2000]) {
      unawaited(Future<void>.delayed(Duration(milliseconds: ms), () async {
        if (!on) {
          await Dictation.I.cancel();
          if (_capturing) {
            _capturing = false;
            await InzoNative.capStop();
          }
        }
      }));
    }
    _hush();
    VoiceEngine.I.keepMic = false;
    VoiceEngine.I.removeListener(_engine);
    await audioForPlayback();
    HapticFeedback.lightImpact();
    notifyListeners();
  }

  /// Tap on the dot: while it talks, it stops and listens; otherwise asks to turn off.
  void tapDot() {
    if (!on) return;
    if (_talking) {
      HapticFeedback.selectionClick();
      _cutIn();
      return;
    }
    askOff();
  }

  /// F15 (22-12): «خاموش شو» or a tap on the logo: off at once — no question — with «برگردون»
  /// for five seconds.
  DateTime? offUntil;
  Timer? _offT;

  void askOff() {
    if (!on) return;
    unawaited(stop());
    offUntil = DateTime.now().add(const Duration(seconds: 5));
    _offT?.cancel();
    _offT = Timer(const Duration(seconds: 5), () {
      offUntil = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void backOn() {
    offUntil = null;
    final ctx = nav?.currentContext;
    if (ctx != null) unawaited(start(ctx));
  }

  /// Sheets and menus open now (the capsule goes to the top so it never covers them).
  int sheets = 0;
  void sheet(int d) {
    sheets = (sheets + d).clamp(0, 99);
    if (on) scheduleMicrotask(notifyListeners);
  }

  // ───────────── the card ─────────────

  // ───────────── C1–C10 (19-12): the «بفرستم؟» card's life ─────────────
  Timer? _composeWatch;
  /// C2: you tapped the box — the card folded into a small «بفرستم؟» pill above the keyboard.
  bool folded = false;

  /// The message box of [convId] got the keyboard: you took over, the card folds away.
  void composerFocused(String convId) {
    final c = card;
    if (c == null || c.composeConv != convId || !c.asks || folded) return;
    folded = true;
    notifyListeners();
  }

  /// The pill was tapped: the card again.
  void unfold() {
    if (!folded) return;
    folded = false;
    notifyListeners();
  }

  /// Closes the «بفرستم؟» card when it no longer makes sense: you sent it yourself (C1), left the
  /// chat (C5), emptied the box (C6) or turned the assistant off (C7).
  void _watchCompose(CompanionCard c) {
    _composeWatch?.cancel();
    final id = c.composeConv;
    if (id == null) return;
    final conv = _store?.conversation(id);
    final mine0 = conv?.messages.where((m) => m.sender == Sender.me).length ?? 0;
    var seenHook = Composers.of(id) != null;
    _composeWatch = Timer.periodic(const Duration(milliseconds: 300), (t) {
      if (card != c) {
        t.cancel();
        return;
      }
      final hook = Composers.of(id);
      seenHook = seenHook || hook != null;
      final cv = _store?.conversation(id);
      final sentByHand = !c.busy && (cv?.messages.where((m) => m.sender == Sender.me).length ?? 0) > mine0;
      final left = seenHook && (hook == null || (_chatId != null && _chatId != id));
      final emptied = hook != null && hook.text().trim().isEmpty && !c.busy;
      if (sentByHand || left || emptied || !on) {
        t.cancel();
        folded = false;
        card = null;
        job = null;
        notifyListeners();
      }
    });
  }

  void _show(CompanionCard? c, {int seconds = 0}) {
    _cardTimer?.cancel();
    if (c?.composeConv == null || c != card) folded = false;
    if (c != null && c.composeConv != null && c.asks) _watchCompose(c);
    if (c != null && !c.asks && c.items.isEmpty && c.log.isEmpty && c.chips.isEmpty && c.copy.isEmpty && c.sub.length < 140) {
      // U7: one place for everything it says — the capsule, with a ✓ when it did something
      tell(c.sub.isEmpty ? c.title : '${c.title}\n${c.sub}', ms: 1000 * (seconds > 0 ? seconds.clamp(2, 6) : 4), done: c.done);
      if (card != null) {
        card = null;
        notifyListeners();
      }
      return;
    }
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
    final logged = AsstLog.items.length;
    try {
      await AsstTest.I.load();
      said = AsstTest.I.dry
          ? t('حالت نمایشی: «${c.title}» انجام نشد (فقط نشون دادم)', 'Show-only mode: “${c.title}” wasn’t done')
          : await c.onYes!();
    } catch (_) {
      said = t('انجام نشد؛ دوباره امتحان کن', 'That didn’t work — try again');
    }
    c.busy = false;
    if (said.isEmpty) {
      _show(null);
      return;
    }
    // the next steps of it («کپشنش رو هم بنویس»)
    final after = AsstReply.after;
    AsstReply.after = const [];
    if (after.isNotEmpty) {
      _show(CompanionCard(title: said, fa: c.fa, chips: after)..done = true, seconds: 10);
      return;
    }
    // NX5: something that can be taken back → the list with «برگردون»
    if (AsstLog.items.length > logged) {
      showLog(c.fa);
      return;
    }
    final done = CompanionCard(title: said, fa: c.fa)..done = true;
    _show(done, seconds: 3);
    _say(said, c.fa);
  }

  /// NX5: «این کارها رو انجام دادم», the last few minutes, each with «برگردون».
  void showLog(bool fa) {
    final l = AsstLog.recent();
    if (l.isEmpty) {
      _show(CompanionCard(title: fa ? 'همین الان کاری نکردم' : 'Nothing just now', fa: fa), seconds: 3);
      return;
    }
    _show(CompanionCard(title: l.length == 1 ? (fa ? 'انجام شد' : 'Done') : (fa ? 'این کارها رو انجام دادم' : 'What I did'), fa: fa, log: l), seconds: 8);
  }

  void undoDid(AsstDid d) {
    if (!AsstLog.revert(d)) return;
    HapticFeedback.mediumImpact();
    AsstMisses.I.report(heard: AssistantBrain.norm(_lastCommand), fixed: null, kind: 'undo', fa: _lastFa);
    final c = card;
    if (c != null && c.log.isNotEmpty) {
      _cardTimer?.cancel();
      _cardTimer = Timer(const Duration(seconds: 4), () {
        if (card == c) {
          card = null;
          notifyListeners();
        }
      });
    }
    notifyListeners();
  }

  void no() {
    final c = card;
    if (c == null || !c.asks) return;
    job = null;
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
        // the recogniser is shared (voice typing may have set it up first): these are ours
        _stt
          ..statusListener = _onStatus
          ..errorListener = (_) => _deviceAgain(error: true);
        final all = await _stt.locales();
        final fa = all.where((l) => l.localeId.toLowerCase().replaceAll('-', '_').startsWith('fa')).toList();
        _faLocale = fa.isEmpty ? null : fa.first.localeId;
      }
    } catch (_) {
      _sttReady = false;
    }
  }

  /// While a chat records a voice for you, the assistant doesn't listen.
  bool _held = false;
  Future<void> holdEars() async {
    _held = true;
    await _earsOff();
  }

  void releaseEars() {
    _held = false;
    _resumeSoon();
  }

  // ── hold to talk (13-12): only while the pointer is held (noisy places) ──
  static bool ptt = false;
  bool _pttHeld = false;
  Timer? _pttOff;

  static Future<void> loadPtt() async {
    try {
      ptt = (await SharedPreferences.getInstance()).getBool('asst_ptt') ?? false; // always listening by default; hold-to-talk only if you turn it on
    } catch (_) {}
  }

  Future<void> setPtt(bool v) async {
    ptt = v;
    try {
      await (await SharedPreferences.getInstance()).setBool('asst_ptt', v);
    } catch (_) {}
    if (v) {
      await _earsOff();
    } else {
      _resumeSoon();
    }
    notifyListeners();
  }

  /// The pointer is held: listen (hold-to-talk mode).
  void pttDown() {
    if (!on || !ptt) return;
    _pttOff?.cancel();
    _pttHeld = true;
    HapticFeedback.mediumImpact();
    _resumeSoon();
  }

  /// Let go: what was said is finished, then the ears close.
  void pttUp() {
    if (!ptt) return;
    _pttOff?.cancel();
    _pttOff = Timer(const Duration(milliseconds: 1400), () {
      _pttHeld = false;
      if (on && ptt && phase == CompanionPhase.listening) _earsOff();
    });
  }

  Future<void> _earsOn() async {
    if (!on || _held || phase == CompanionPhase.thinking || phase == CompanionPhase.speaking) return;
    if (ptt && !_pttHeld) return;
    phase = CompanionPhase.listening;
    level = 0;
    notifyListeners();
    await _prepare();
    if (!on) return;
    if (_onPhone) {
      await _phoneModelListen();
    } else if (_device) {
      await _deviceListen();
    } else {
      await _captureListen();
    }
  }

  // ── the on-phone Persian model (Shenava): words come in live, nothing is uploaded ──

  /// Persian, no phone recogniser, and the on-phone model is downloaded.
  bool get _onPhone => ((_store ?? AppState.current)?.sttLang ?? 'fa') == 'fa' && ShenavaStt.I.ready && !Server.on('asst_server_stt', fallback: false);

  bool _phoneListening = false;
  /// What's being heard right now (shown under the assistant while you talk).
  String heardSoFar = '';

  Future<void> _phoneModelListen() async {
    if (_phoneListening) return;
    _phoneListening = true;
    final gen = _gen;
    var done = false;
    heardSoFar = '';
    // an early guess from the last turn that wasn't used: no trace of it
    if (_spec != null) {
      SmartAssistant.restore(_spec!.$3);
      _spec = null;
    }
    final ok = await Dictation.I.start(
      'fa',
      near: true, // only the closest voice (not a friend on the phone, the car, the TV)
      pause: const Duration(milliseconds: 800), // a short pause = you finished (a conversation, not dictation)
      onWords: (t) {
        if (gen != _gen || !on) return;
        if (t != heardSoFar) _changedAt = DateTime.now();
        heardSoFar = t;
        if (t.isNotEmpty && (phase == CompanionPhase.listening || phase == CompanionPhase.thinking)) phase = CompanionPhase.hearing;
        _early(t);
        notifyListeners();
      },
      onLevel: (l) {
        if (gen != _gen || !on) return;
        level = l;
        notifyListeners();
      },
      onDone: () => done = true,
    );
    if (!ok || gen != _gen || !on) {
      _phoneListening = false;
      if (ok) await Dictation.I.cancel();
      if (!ok && gen == _gen && on) await _captureListen(); // the model couldn't start: the server way, this time
      return;
    }
    _mineNow = null;
    var tailBusy = false, wasMe = false;
    var others = 0;
    var tailAt = DateTime.now();
    final t0 = DateTime.now();
    while (on && gen == _gen && !done) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      // nothing said for a while: start fresh (keeps what's held in memory small)
      if (heardSoFar.isEmpty && DateTime.now().difference(t0).inSeconds > 30) break;
      // a very long «sentence» is mostly the room: answer what's there (16-12: 40 → 12 s)
      if (heardSoFar.isNotEmpty && DateTime.now().difference(t0).inSeconds > 12) break;
      // V4 (16-12): a whole command («چت سوم رو باز کن») that stayed the same for a moment is
      // finished — no waiting for silence (and the room after it doesn't get mixed in)
      if (_mineNow == null && heardSoFar.isNotEmpty && VoicePrint.I.enrolled && VoicePrint.I.on && ShenavaStt.I.audioNow.length > 38400) unawaited(_soundsLikeMe(gen));
      // G7: with your voice taught, the sentence ends when YOU stop — music or the shop going on
      // in the background doesn't hold it open
      if (heardSoFar.isNotEmpty && VoicePrint.I.enrolled && VoicePrint.I.on && DateTime.now().difference(t0).inMilliseconds > 2600 && !tailBusy && DateTime.now().difference(tailAt).inMilliseconds > 700) {
        tailBusy = true;
        tailAt = DateTime.now();
        unawaited(VoicePrint.I.tailScore(ShenavaStt.I.audioNow).then((x) {
          tailBusy = false;
          if (x == null) return;
          if (x >= 0.4) {
            wasMe = true;
            others = 0;
          } else if (x < 0.22) {
            others++;
          } else {
            others = 0;
          }
        }, onError: (_) {
          tailBusy = false;
        }));
      }
      if (wasMe && others >= 2) break;
      if (complete(heardSoFar) && DateTime.now().difference(_changedAt).inMilliseconds > 300) break;
      // R11 (17-12): a question for the smart model that stopped for a moment: ask it now, while
      // the pause runs out — when what you said doesn't change, the answer is already on its way
      if (heardSoFar.isNotEmpty && DateTime.now().difference(_changedAt).inMilliseconds > 380) _speculate(heardSoFar);
    }
    if (gen != _gen || !on) {
      _phoneListening = false;
      await Dictation.I.cancel();
      return;
    }
    final end = DateTime.now();
    var text = done || heardSoFar.isNotEmpty ? await Dictation.I.stop() : '';
    if (!done && heardSoFar.isEmpty) await Dictation.I.cancel();
    _phoneListening = false;
    heardSoFar = '';
    if (gen != _gen || !on) return;
    if (!_usable(text)) {
      // a cough, a click, or silence: keep listening
      phase = _smartBusy ? CompanionPhase.thinking : CompanionPhase.listening;
      notifyListeners();
      if (_acting) {
        _listenWhileActing();
      } else {
        unawaited(_phoneModelListen());
      }
      return;
    }
    // V1 (17-12): only your voice — someone else (a passenger, the radio) is ignored quietly
    if (VoicePrint.I.enrolled && VoicePrint.I.on) {
      final pcm = ShenavaStt.I.lastAudio;
      var mine = await VoicePrint.I.isMine(pcm);
      if (gen != _gen || !on) return;
      // G7 (23-12): a song and you in one sentence: only the pieces that sound like you count
      if (pcm.length > 32000 * 2.4 && VoicePrint.I.lastScore < 0.55) {
        final only = await VoicePrint.I.onlyMine(pcm);
        if (gen != _gen || !on) return;
        if (only != null) {
          final again = await ShenavaStt.I.transcribePcm(only);
          if (gen != _gen || !on) return;
          if (again != null && _usable(again)) {
            text = again;
            mine = true;
          }
        }
      }
      // can't tell whose it was: only a clear command is done
      if (mine == null && !complete(text) && !_sureNow(text) && card?.asks != true) mine = false;
      if (mine == false) {
        _noisy++;
        if (_noisy >= 4 && !_noisyTold && !ptt) {
          _noisyTold = true;
          tell(t('دور و برت شلوغه؛ نگهم دار و حرف بزن', 'It’s noisy — hold me while you talk'), ms: 4000);
        }
        // X6: how often it says «not you» (with the score) — the panel shows if the line is too strict
        Ops.event('voiceprint', k: 'reject', num: (VoicePrint.I.lastScore * 100).round());
        // F8: someone else's words: nothing on screen, nothing said
        phase = CompanionPhase.listening;
        notifyListeners();
        if (_acting) {
          _listenWhileActing();
        } else {
          unawaited(_phoneModelListen());
        }
        return;
      }
    }
    _aliveAt = DateTime.now();
    unawaited(AsstTest.I.keep(ShenavaStt.I.lastAudio, text.trim(), 'shenava'));
    _heard(text.trim(), 'phone', DateTime.now().difference(end).inMilliseconds);
  }

  DateTime _changedAt = DateTime(2000);

  /// F8 (22-12): with your voice taught, words show only once they sound like you — the radio
  /// or a customer was written on screen first and then called «not your voice».
  bool? _mineNow;
  String get liveText => VoicePrint.I.enrolled && VoicePrint.I.on && _mineNow != true ? '' : heardSoFar.trim();

  Future<void> _soundsLikeMe(int gen) async {
    _mineNow = false; // asked once per sentence
    try {
      final ok = await VoicePrint.I.isMine(ShenavaStt.I.audioNow);
      if (gen != _gen || !on || !_phoneListening) return;
      _mineNow = ok != false;
      notifyListeners();
    } catch (_) {}
  }

  /// V4 / RT2 (21-12, more endings): a command that is whole as it stands (it ends with what to do, and nothing in it
  /// asks for more words — no «بنویس / بگو / پیام بده …» whose text may go on).
  static bool complete(String said) {
    final s = AssistantBrain.norm(said);
    if (s.split(' ').length < 3) return false;
    if (RegExp(r'(^|\s)(بنویس|بگو|پیام بده|بپرس|جواب بده|که)(\s|$)').hasMatch(s)) return false;
    return RegExp(r'(?:باز کن|بازش کن|رو بزن|را بزن|تیک بزن|بفرستش|برگرد|دربیا|ببندش|پخشش کن|پخش کن|قطعش کن|روشن کن|خاموش کن|خاموش شو|بخونش|ثبتش کن|پاکش کن|تایید کن|انتخاب کن|نشون بده|نشونم بده|رو ببینم|بیار بالا|آرشیوش کن|سنجاقش کن|بی‌صداش کن|بیصداش کن|خوندمش|بزن رو)$').hasMatch(s);
  }

  /// R11: the early question to the smart model (normalised words, the answer, the history
  /// before it, Persian?) — used only if the final words are the same.
  (String, Future<(AsstReply, String)>, (List<Map<String, dynamic>>, DateTime), bool)? _spec;

  void _speculate(String soFar) {
    final store = _store;
    if (store == null || !SmartAssistant.available) return;
    final n = AssistantBrain.norm(soFar);
    if (_spec?.$1 == n || n.split(' ').length < 4 || complete(soFar) || notForMe(soFar)) return;
    // only what the phone's own rules can't do (those are instant anyway)
    if (!AssistantBrain(store, chatId: chatId, fa: true).peek(soFar).unsure) return;
    if (JobTalk.one(soFar) != null) return;
    if (_spec != null) SmartAssistant.restore(_spec!.$3);
    final before = SmartAssistant.snapshot();
    final f = think(store, soFar, true, guess: true);
    f.ignore();
    _spec = (n, f, before, true);
  }

  /// R9 (16-12): the pointer starts toward the chat you're naming before you finish.
  String? _leaning, _maybe;
  void _early(String soFar) {
    final store = _store;
    if (store == null || soFar.isEmpty || AsstPointer.calmMotion) return;
    final id = AssistantBrain(store, chatId: chatId, fa: true).earlyChat(soFar);
    // only a guess that stayed the same while you went on: it used to set off again at every word
    if (id != _maybe) {
      _maybe = id;
      return;
    }
    if (id == null || id == _leaning) return;
    if (AsstPointer.I.lean('chat:$id')) _leaning = id;
  }

  Future<void> _earsOff() async {
    _gen++;
    if (_phoneListening) {
      _phoneListening = false;
      heardSoFar = '';
      await Dictation.I.cancel();
    }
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
  bool _capStarting = false;
  double _echo = -60; // its own voice coming back from the speaker
  int _barge = 0;
  DateTime? _talkStarted;
  String? _capPath;
  DateTime _capAt = DateTime.now();
  double _floor = -50; // the room's own noise
  int _loud = 0, _quiet = 0;
  DateTime? _speechAt, _speechEnd;

  Future<void> _captureListen() async {
    if (_capturing || _capStarting) return;
    _capStarting = true;
    final gen = _gen;
    var ok = false;
    var path = '';
    try {
      await audioForRecording();
      final dir = await getTemporaryDirectory();
      path = '${dir.path}/asst_${DateTime.now().millisecondsSinceEpoch}.m4a';
      if (gen != _gen || !on) return;
      ok = await InzoNative.capStart(path);
    } finally {
      _capStarting = false;
    }
    // 19-12 (mic stayed on after closing): turned off while the mic was starting → close it now
    if (ok && (gen != _gen || !on)) {
      await InzoNative.capStop();
      return;
    }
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
      // while it talks: only a voice clearly louder than its own (coming back
      // from the speaker) cuts in — then it stops and listens to you
      if (_talking && _talkStarted != null) {
        final since = now.difference(_talkStarted!).inMilliseconds;
        _echo = since < 500 ? (db > _echo ? db : _echo * 0.9 + db * 0.1) : _echo * 0.92 + db * 0.08;
        final thr = (_echo + 12).clamp(-30.0, -6.0);
        _barge = since > 600 && db > thr ? _barge + 1 : 0;
        if (_barge >= 5) {
          _barge = 0;
          _cutIn(at: now.subtract(const Duration(milliseconds: 350)));
        }
        return;
      }
      // the room's noise: follows quiet moments quickly, loud ones slowly
      if (_speechAt == null) _floor = db < _floor ? _floor * 0.7 + db * 0.3 : _floor + (db - _floor) * 0.01;
      _floor = _floor.clamp(-75.0, -28.0);
      final thr = (_floor + 15).clamp(-48.0, -16.0); // 16-12: a bit further above the room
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
          if (_quiet * 70 >= 700) {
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
      // a very long «sentence» is mostly the room: answer what's there after 10 s (16-12)
      if (_speechAt != null && now.difference(_speechAt!).inSeconds > 10) {
        _endCapture(gen);
        return;
      }
      notifyListeners();
    } finally {
      _ticking = false;
    }
  }

  /// Throws away what's been recorded and starts again ([speaking]: you're already talking).
  Future<void> _restartCapture({bool speaking = false}) async {
    _vad?.cancel();
    _vad = null;
    if (_capturing) {
      _capturing = false;
      await InzoNative.capStop();
      _deleteQuietly(_capPath);
    }
    if (!on) return;
    await _captureListen();
    if (speaking && _capturing) {
      _speechAt = DateTime.now();
      _speechEnd = null;
      _loud = 3;
      _quiet = 0;
      phase = CompanionPhase.hearing;
      notifyListeners();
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
    _captureListen(); // keep listening while it thinks (a new question replaces this one)
    if (path == null || spoke < 350) {
      _deleteQuietly(path); // a cough, a click
      return;
    }
    phase = CompanionPhase.thinking;
    notifyListeners();
    try {
      // heard as the work language (never «guess the language»: short clips then come back Arabic or Urdu)
      final lang = (_store ?? AppState.current)?.sttLang ?? 'fa';
      var text = await Tools.transcribe('asst', path, language: lang, keep: false);
      if (!_usable(text) || !_faOrEn(text)) text = await Tools.transcribe('asst', path, language: lang == 'fa' ? 'en' : 'fa', keep: false);
      _deleteQuietly(path);
      if (!on) return;
      if (!_usable(text)) {
        if (phase == CompanionPhase.thinking) phase = CompanionPhase.listening;
        notifyListeners();
        return;
      }
      _heard(text.trim(), 'server', DateTime.now().difference(end).inMilliseconds);
    } catch (_) {
      _deleteQuietly(path);
      if (!on) return;
      phase = CompanionPhase.listening;
      _show(CompanionCard(title: t('صدا به متن نشد؛ دوباره بگو', 'Couldn’t hear that — say it again')), seconds: 3);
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
    // Arabic / Urdu letters Persian doesn't use: the wrong language came back
    if (RegExp(r'[ةٹڈڑںےۓ]').hasMatch(t)) return false;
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

  static final _yesRe = RegExp(r'^(آره|اره|بله|باشه|اوکی|تایید|تأیید|تاییده|بفرست|بفرستش|انجام بده|انجامش بده|ارسال کن|ثبت کن|ثبتش کن|حتما|خاموش کن|yes|yeah|ok|okay|send|send it|do it|go ahead)( .{0,10})?$', caseSensitive: false);
  static final _noRe = RegExp(r'^(نه|نفرست|ولش کن|بیخیال|لغو|کنسل|صبر کن|no|nope|cancel|don.t)( .{0,10})?$', caseSensitive: false);
  static final _offRe = RegExp(r'^(بسه|خاموش شو|برو بخواب|خداحافظ|دیگه کاری ندارم|stop listening|goodbye|bye)[ .!]*$', caseSensitive: false);

  int _turn = 0;

  String _lastHeard = '';
  DateTime _lastHeardAt = DateTime(2000);

  // for «دوباره» and «نه، منظورم … بود»
  String _lastCommand = '';
  DateTime _lastDoneAt = DateTime(2000);
  String? _lastOpenedConv;
  String _lastTarget = '';
  String? _learnNameFrom;

  /// AS5 (22-12): a command that came as text (Siri / the Action button): the same path as speech.
  Future<void> command(String text) async {
    if (!on || text.trim().isEmpty) return;
    await _heard(text.trim(), 'typed', 0);
  }

  /// Tap «what I heard» by the pointer: fix it with the keyboard — it runs, and is learnt.
  Future<void> fixHeard(String heard) async {
    final ctx = nav?.currentContext;
    if (ctx == null || !on) return;
    final fa = _lastFa;
    final ctl = TextEditingController(text: heard);
    await holdEars();
    final typed = await showDialog<String>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: Text(fa ? 'درستش کن' : 'Fix it', textDirection: fa ? TextDirection.rtl : TextDirection.ltr),
        content: Material(
          type: MaterialType.transparency,
          child: TextField(
            controller: ctl,
            autofocus: true,
            textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
            decoration: InputDecoration(hintText: fa ? 'چی گفتی؟' : 'What did you say?'),
            onSubmitted: (v) => Navigator.of(c).pop(v),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: Text(fa ? 'ولش کن' : 'Cancel')),
          TextButton(onPressed: () => Navigator.of(c).pop(ctl.text), child: Text(fa ? 'انجام بده' : 'Do it')),
        ],
      ),
    );
    releaseEars();
    final t2 = typed?.trim() ?? '';
    if (t2.isEmpty || t2 == heard.trim()) return;
    final h = AssistantBrain.norm(heard), m = AssistantBrain.norm(t2);
    AsstMemory.I.learnFix(Hearing.fix(h) == h ? h : h, m);
    AsstMisses.I.report(heard: h, fixed: m, kind: 'fix', fa: fa);
    // undo a wrong chat it opened for those words
    if (_lastOpenedConv != null && DateTime.now().difference(_lastDoneAt).inSeconds < 60) {
      final n = nav?.currentState;
      if (n != null && n.canPop()) n.pop();
      _learnNameFrom = h;
    }
    _lastHeard = '';
    await _heard(t2, 'typed', 0);
  }

  Future<void> _heard(String text, String how, int hearMs) async {
    _aliveAt = DateTime.now();
    text = ShenavaStt.fix(text); // X6: the panel's word fixes, right away
    if (RegExp(r'^(?:بسه|وایسا|وایستا|صبر کن|نکن|ولش کن|stop|wait)[.!؟?]*$').hasMatch(text.trim()) && (card != null || phase == CompanionPhase.thinking || _acting || job != null || AsstPointer.I.busy)) {
      stopAll();
      return;
    }
    // G6: heard in the middle of a job
    if (_acting) {
      final next = _afterRe.firstMatch(text.trim())?[1];
      if (next != null) {
        _after = next.trim();
        tell(t('باشه، بعد از این', 'OK, after this'), ms: 1800);
        _listenWhileActing();
        return;
      }
      if (!_sureNow(text)) {
        // never dropped without a word (unless it wasn't for me)
        if (!notForMe(text) && text.trim().split(' ').length > 1) tell(t('وسط کارم؛ بگو «بسه» یا «بعدش …»', 'In the middle of it — say “stop” or “then …”'), ms: 2200);
        _listenWhileActing();
        return;
      }
      // a clear new command takes over: the old movement ends first
      _actTurn = -1;
      _after = null;
      AsstPointer.I.cancel();
      job = null;
    }
    // RT5 (22-12): you spoke while it was still thinking — a real command takes over, talk doesn't
    if (_smartBusy) {
      if (!_sureNow(text)) {
        phase = CompanionPhase.thinking;
        notifyListeners();
        _listenWhileThinking();
        return;
      }
      _smartBusy = false;
    }
    if (_firstTurn) {
      _firstTurn = false;
      if (ptt) _pttHeld = false; // from now on: hold the pointer to talk
    }
    final store = _store;
    if (store == null || !on) return;
    // the same words twice in a row (the recogniser sent them again): once is enough
    final now = DateTime.now();
    if (text.trim() == _lastHeard && now.difference(_lastHeardAt).inMilliseconds < 2500) return;
    _lastHeard = text.trim();
    _lastHeardAt = now;
    // F5: «کدوم؟» (or any card that isn't a yes / no) goes the moment you say something else;
    // «نه / ولش کن» only closes it
    if (card != null && !card!.asks || RowMarks.I.value.choosing) {
      final s0 = AssistantBrain.norm(text);
      if (card != null && !card!.asks) {
        _cardTimer?.cancel();
        card = null;
      }
      if (_noRe.hasMatch(s0) && s0.split(' ').length <= 3) {
        AssistantBrain.lastChoices = [];
        _held2 = null;
        RowMarks.clear();
        clearSaid();
        phase = CompanionPhase.listening;
        notifyListeners();
        AsstPointer.I.rest();
        _resumeSoon();
        return;
      }
    }
    final turn = ++_turn;
    final t0 = DateTime.now();
    final leaned = _leaning;
    _leaning = _maybe = null;
    phase = CompanionPhase.thinking;
    level = 0;
    notifyListeners();
    var s = AssistantBrain.norm(text);
    final fa = !RegExp(r'[A-Za-z]').hasMatch(text) || Tools.isPersian(text);
    _lastFa = fa;
    // 26-12: its voice («صداتو فعال کن»، «ساکت شو») and reading aloud («بلند بخون»، «بعدی»)
    final about = VoiceAsk.of(text, reading: ReadAloud.I.active, voiceOn: speaks);
    if (about != null && (card?.asks != true || about == VoiceAsk.on || about == VoiceAsk.off)) {
      _showSaid(text, AssistantBrain(store, chatId: chatId, fa: fa).paint(text));
      await _aboutVoice(about, text, fa, store);
      return;
    }
    // «دستم بنده، چند نفر منتظرن؟»: the rest is the question, and the answer is said
    final question = VoiceAsk.rest(text);
    if (question != null) {
      await AsstPrefs.talk(true);
      text = question;
      s = AssistantBrain.norm(text);
    }
    // R10 (17-12): your finger stopped it mid-way → «ادامه بده» does that command again
    if (RegExp(r'^(?:ادامه بده|ادامه|ادامه‌ش بده|ادامش بده|برو جلو|continue|go on)$').hasMatch(s) &&
        _lastCommand.isNotEmpty && DateTime.now().difference(AsstPointer.I.stoppedByTouchAt).inSeconds < 90) {
      text = _lastCommand;
      s = AssistantBrain.norm(text);
    }
    // «دوباره» / «یه بار دیگه»: the last command again
    if (RegExp(r'^(?:دوباره|یه بار دیگه|یک بار دیگه|دوباره انجام بده|again|once more)$').hasMatch(s) && _lastCommand.isNotEmpty) {
      text = _lastCommand;
      s = AssistantBrain.norm(text);
    }
    // «نه، منظورم X بود»: undo what it just did, do X, and remember it
    var meant = RegExp(r'^(?:نه\s+)?(?:منظورم|منظور من|گفتم)\s+(.+?)(?:\s+(?:بود|بودش|ه|است|رو))?$').firstMatch(s);
    // V7 (16-12): «نه، مریم» / «نه مریم رو» right after it opened the wrong chat
    if (meant == null && _lastOpenedConv != null && DateTime.now().difference(_lastDoneAt).inSeconds < 30) {
      final m2 = RegExp(r'^نه\s+(.+?)(?:\s+(?:بود|رو|را))?$').firstMatch(s);
      if (m2 != null && !RegExp(r'^(?:نه|بفرست|نفرست|خاموش|ممنون|مرسی|ولش|بیخیال)').hasMatch(m2[1]!) && m2[1]!.split(' ').length <= 4) meant = m2;
    }
    if (meant != null && _lastCommand.isNotEmpty && DateTime.now().difference(_lastDoneAt).inSeconds < 60) {
      final x = meant[1]!.trim();
      final prev = AssistantBrain.norm(_lastCommand);
      if (_lastOpenedConv != null) {
        // it opened the wrong chat: back, then the one you meant (and those words mean it now)
        final n = nav?.currentState;
        if (n != null && n.canPop()) n.pop();
        AsstMisses.I.report(heard: prev, fixed: x, kind: 'name', fa: fa);
        text = RegExp(r'(باز کن|برو|پیوی|چت|دایرکت)').hasMatch(x) ? x : '$x رو باز کن';
        _learnNameFrom = prev;
      } else {
        // a whole command misheard: the words you meant replace it
        final fixed = prev.replaceFirst(RegExp(RegExp.escape(_lastTarget.isEmpty ? prev : _lastTarget)), x);
        AsstMemory.I.learnFix(prev, fixed);
        AsstMisses.I.report(heard: prev, fixed: fixed, kind: 'fix', fa: fa);
        text = fixed;
      }
      s = AssistantBrain.norm(text);
    }
    // what you said, by the pointer (tap it to fix it with the keyboard); not the phone's own
    // model? say which one heard it
    final how2 = how == 'device' ? (fa ? ' · تشخیص گوشی' : ' · phone') : how == 'server' ? (fa ? ' · سرور' : ' · server') : '';
    _showSaid(text, AssistantBrain(store, chatId: chatId, fa: fa).paint(text), note: how2);
    if (RowMarks.I.value.choosing) RowMarks.clear();
    // a question is waiting: «آره» / «نه» / «بفرست»
    if (card?.asks == true) {
      // R6: a correction to the message waiting («نه، بنویس …») changes it in place
      if (card!.composeConv != null && await _fixCompose(s, fa)) {
        phase = CompanionPhase.listening;
        _resumeSoon();
        return;
      }
      // «برگردون» on the «فرستادم ✓» card takes the message back (R5)
      final undoWord = card!.undo && RegExp(r'^(برگردون|برگردونش|پس بگیر|پسش بگیر|پاکش کن|undo|take it back)').hasMatch(s);
      if (_yesRe.hasMatch(s) || undoWord) {
        phase = CompanionPhase.listening;
        // a spoken yes: the pointer presses the card's button, so you see what happened
        await AsstPointer.I.tap('card:yes');
        await yes();
        AsstPointer.I.rest();
        _resumeSoon();
        return;
      }
      if (_noRe.hasMatch(s)) {
        phase = CompanionPhase.listening;
        await AsstPointer.I.tap('card:no');
        no();
        AsstPointer.I.rest();
        _resumeSoon();
        return;
      }
    }
    // C9 (19-12): «بفرست» with no card up, but a draft in the open chat's box → «بفرستم؟»
    if (card?.asks != true && _chatId != null && RegExp(r'^(بفرست|بفرستش|ارسال کن|ارسالش کن|send|send it)( .{0,10})?$', caseSensitive: false).hasMatch(s)) {
      final draft = Composers.of(_chatId!)?.text().trim() ?? '';
      final st = _store;
      if (draft.isNotEmpty && st != null) {
        phase = CompanionPhase.listening;
        _show(_composeCard(st, _chatId!, draft, t('بفرستم؟', 'Send it?'), fa, inChat: true));
        _say(t('بفرستم؟', 'Send it?'), fa);
        _resumeSoon();
        return;
      }
    }
    if (_offRe.hasMatch(s)) {
      askOff();
      return;
    }
    // NX5: «چی کار کردی؟» shows it, «برگردون» takes the last one back
    if (RegExp(r'^(?:چی ?کار(?:ا|ها)? کردی|چیکار کردی|چه کارایی کردی|what did you do)$').hasMatch(s)) {
      phase = CompanionPhase.listening;
      showLog(fa);
      _resumeSoon();
      return;
    }
    if (RegExp(r'^(?:برگردون|برگردونش|برش گردون|پسش بگیر|undo|take it back)$').hasMatch(s) && AsstLog.lastUndoable != null) {
      phase = CompanionPhase.listening;
      undoDid(AsstLog.lastUndoable!);
      showLog(fa);
      _resumeSoon();
      return;
    }
    final spec = _spec;
    _spec = null;
    final (reply, answer) = spec != null && spec.$1 == AssistantBrain.norm(text) && spec.$4 == fa
        ? await spec.$2
        : await () {
            if (spec != null) SmartAssistant.restore(spec.$3);
            return think(store, text, fa, onSmart: _listenWhileThinking);
          }();
    if (turn == _turn) _smartBusy = false;
    if (turn != _turn || !on) return;
    // Y1: not for me — keep listening, say nothing
    if (answer == 'ignored') {
      phase = CompanionPhase.listening;
      notifyListeners();
      _resumeSoon();
      return;
    }
    _lastCommand = text;
    _lastDoneAt = DateTime.now();
    _lastOpenedConv = reply.openConv;
    // R9: it leaned toward another chat while you talked — that guess goes back
    if (leaned != null && reply.openConv != leaned && reply.compose == null) AsstPointer.I.rest();
    _lastTarget = '';
    if (reply.openConv != null && _learnNameFrom != null) {
      AsstMemory.I.learnName(_learnNameFrom!, reply.openConv!);
    }
    _learnNameFrom = null;
    if (reply.unsure) AsstMisses.I.report(heard: s, kind: 'unsure', fa: fa);
    final thinkMs = DateTime.now().difference(t0).inMilliseconds;
    // a second job waits for the answer to «کدوم؟»
    if (reply.next != null && reply.items.isNotEmpty && reply.openConv == null) {
      _held2 = (reply.next!, DateTime.now());
      reply.next = null;
    } else if (reply.openConv != null && reply.next == null && _held2 != null) {
      if (DateTime.now().difference(_held2!.$2).inSeconds < 25) reply.next = _held2!.$1;
      _held2 = null;
    }
    // G6 (23-12): it goes on listening while the pointer works («بسه», a new command, «بعدش …»)
    _actTurn = turn;
    _listenWhileActing();
    final logged = AsstLog.items.length;
    final voiceMs = reply.next != null ? await _chain(reply, fa) : await _present(reply, fa);
    if (turn == _turn) _actTurn = -1;
    if (AsstLog.items.length > logged && turn == _turn && on && !(card?.asks ?? false)) showLog(fa);
    if (turn == _turn) _saidOver(text);
    timing(how, answer, hearMs, thinkMs, voiceMs);
    // «بعدش …» said meanwhile: now
    final q = _after;
    _after = null;
    if (q != null && turn == _turn && on && !(card?.asks ?? false)) await _heard(q, 'phone', 0);
  }

  /// The turn whose job the pointer is doing now; any newer turn ends that by itself.
  int _actTurn = -1;
  bool get _acting => _actTurn == _turn;
  String? _after;
  static final _afterRe = RegExp(r'^(?:بعدش|بعد|بعدم|بعد هم|بعد از این|بعد از اون|then|after that)\s+(?:هم\s+)?(.{3,})$', caseSensitive: false);

  void _listenWhileActing() {
    if (!on || _held || !_onPhone || ptt) return;
    final turn = _turn;
    Future<void>.delayed(const Duration(milliseconds: 150), () {
      if (on && _acting && !_talking && !_held && turn == _turn && !_phoneListening) unawaited(_phoneModelListen());
    });
  }

  /// The answer to [text]: the phone's own rules first, the smart assistant for
  /// the rest. → (answer, 'local' | 'smart' | 'action').
  static Future<(AsstReply, String)> think(AppState store, String text, bool fa, {bool voice = true, bool guess = false, void Function()? onSmart, void Function(String soFar)? onPiece}) async {
    // C12 (24-12): the job table first: products, orders, the seller, the Studio, the page. These
    // need no AI to be understood, so they're quick and never guessed.
    final job = guess ? null : await _job(store, text, fa, onSmart: onSmart);
    if (job != null && !job.$2) return (job.$1, 'action');
    var reply = AssistantBrain(store, chatId: chatId, fa: fa).handle(text);
    // it was a job, but what it named isn't there, and nothing else fits: say that
    if (job != null && reply.unsure) return (job.$1, 'action');
    var answer = 'local';
    // G7: a name it doesn't know and no command in it: a lyric or talk in the room — not a word
    if (voice && reply.notFound && !text.split(' ').any(AssistantBrain.commandWords.contains)) return (AsstReply('', speech: '', unsure: true), 'ignored');
    // Y1 (19-12): talk that isn't for the assistant (the car, the shop, someone on the phone)
    // never reaches the smart model: long, no command word, nobody named, not a question to me
    if (reply.unsure && voice && notForMe(text)) {
      Ops.event('asst', k: 'not_for_me', num: text.split(' ').length);
      return (AsstReply('', speech: '', unsure: true), 'ignored');
    }
    if (reply.unsure && SmartAssistant.available) {
      answer = 'smart';
      onSmart?.call();
      final sorry = AsstReply(fa ? 'الان نتونستم جواب بدم؛ یه بار دیگه بپرس' : 'I couldn’t answer just now — ask once more', unsure: true);
      try {
        reply = await SmartAssistant(store, fa: fa, chatId: chatId, voice: voice).ask(text, onPiece: onPiece).timeout(Duration(seconds: voice ? 35 : 70)) ?? sorry;
      } catch (_) {
        reply = sorry;
      }
    }
    // one short line, never a paragraph (13-12): the smart model's answers are cut to their first sentence
    if (answer == 'smart' && reply.items.isEmpty && reply.confirm == null && reply.compose == null && reply.note.isEmpty && reply.chips.isEmpty && reply.open == null && reply.copy.isEmpty) {
      final one = _oneLine(reply.say);
      if (one != reply.say) reply = AsstReply(one, speech: one, unsure: reply.unsure, openConv: reply.openConv, goTo: reply.goTo, press: reply.press, scroll: reply.scroll, rewrite: reply.rewrite, back: reply.back, voice: reply.voice, receipt: reply.receipt);
    }
    if (RegExp('منظورت(?:ون|ان)').hasMatch(reply.say)) reply = AsstReply(fa ? 'نفهمیدم؛ یه جور دیگه بگو' : 'I didn’t get that — say it another way', unsure: true);
    if (reply.tool != null || reply.compose != null || reply.openConv != null || reply.goTo != null || reply.receipt != null || reply.confirm != null || reply.voice != null || reply.press != null || reply.scroll != null || reply.rewrite != null || reply.back || reply.presses.isNotEmpty || reply.askOff || reply.ptt != null || reply.playVoice != null || reply.stopPlay || reply.toggle != null) answer = 'action';
    return (reply, answer);
  }

  /// The job table's answer to [text], and whether it couldn't be done (null = not one of its jobs).
  static Future<(AsstReply, bool)?> _job(AppState store, String text, bool fa, {void Function()? onSmart}) async {
    final ctx = JobTalkCtx(
      product: (n) {
        if (store.settings.personal) return false;
        final r = ProductFinder.rank([for (final p in store.products) FindItem(id: p.id, name: p.name, category: p.category, colors: [for (final c in p.colors) c.name])], [(n, 1.0)]);
        return r.isNotEmpty && r.first.$2 >= 3;
      },
      lastJob: JobMemory.last?.$1 ?? '',
      captionFresh: CaptionDraft.fresh,
      inChat: chatId != null,
      sent: JobMemory.lastSent.isNotEmpty,
    );
    final cmd = JobTalk.command(text) ?? (JobTalk.other(text) ? JobMemory.other() : null);
    final steps = cmd == null ? JobTalk.plan(text, ctx) : null;
    final one = cmd ?? (steps == null ? JobTalk.one(text, ctx) : null);
    if (steps == null && one == null) return null;
    onSmart?.call();
    final o = steps != null ? await AsstJobs.plan(store, steps, fa: fa, chatId: chatId) : await AsstJobs.run(store, one!.$1, one.$2, fa: fa, chatId: chatId);
    final area = one == null ? '' : (AsstJobs.byId(one.$1)?.area ?? '');
    return (AsstJobs.reply(store, o, fa: fa, area: area), o.bad && cmd == null && o.chips.isEmpty && o.open == null);
  }

  /// A next step tapped on a card.
  Future<void> chip(String cmd) async {
    final st = _store;
    if (st == null) return;
    HapticFeedback.selectionClick();
    if (!cmd.startsWith('job:')) {
      _show(null);
      if (on) return command(cmd);
    }
    final fa = _lastFa;
    final turn = _turn;
    card?.busy = true;
    phase = CompanionPhase.thinking;
    notifyListeners();
    final (r, _) = await think(st, cmd, fa);
    if (turn != _turn) return;
    phase = on ? CompanionPhase.listening : CompanionPhase.off;
    _show(null);
    final c = await act(r, fa);
    if (c != null) _show(c, seconds: c.asks ? 0 : (c.chips.isNotEmpty || c.sub.length > 140 ? 20 : 5));
    notifyListeners();
  }

  /// Set by the Studio's assistant page: a long answer (a caption, a report) asked for by voice is
  /// put there, where it can be read, copied and changed.
  static void Function(String asked, AsstReply reply, CompanionCard card)? inStudio;

  static String _oneLine(String t) {
    var x = t.trim().replaceAll('\n', ' ');
    final m = RegExp(r'^(.+?[.!؟?])(\s|$)').firstMatch(x);
    if (m != null) x = m[1]!;
    if (x.length > 70) x = '${x.substring(0, 68).trimRight()}…';
    return x;
  }

  // ── RT5: it keeps listening while the smart model thinks ──
  bool _smartBusy = false;

  /// Is this a command the phone understands by itself (so it may replace the one being thought about)?
  bool _sureNow(String text) {
    final st = _store;
    return st != null && !AssistantBrain(st, chatId: chatId, fa: true).peek(text).unsure;
  }

  void _listenWhileThinking() {
    _smartBusy = true;
    if (!on || _held || !_onPhone || (ptt && !_pttHeld)) return;
    final turn = _turn;
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      if (on && _smartBusy && turn == _turn && !_phoneListening) unawaited(_phoneModelListen());
    });
  }

  // ── NX2 / AU7 (22-12): more than one job in a sentence ──

  String _stepName(AsstReply r, String cmd) {
    final st = _store;
    if (r.openConv != null && st != null) {
      final c = st.conversation(r.openConv!);
      if (c != null) return t('باز کردن چت ${st.customer(c.customerId).show(true)}', 'Open ${st.customer(c.customerId).show(false)}’s chat');
    }
    if (r.compose != null) return t('نوشتن: ${r.compose!.text}', 'Write: ${r.compose!.text}');
    if (r.voice != null) return t('ضبط ویس', 'Record a voice');
    if (r.presses.isNotEmpty) return r.presses.last;
    return cmd;
  }

  /// Does the first job, then the next…, ticking each; a message still waits for your «بفرست».
  Future<int> _chain(AsstReply first, bool fa) async {
    final st = _store;
    if (st == null) return 0;
    final turn = _turn;
    var cur = first;
    var cmd = _lastCommand;
    if (first.next != null && cmd.endsWith(first.next!)) cmd = cmd.substring(0, cmd.length - first.next!.length).trim();
    final j = AsstJob([]);
    void add(AsstReply r, String c) {
      j.steps.add(_stepName(r, c));
      if (r.compose != null) j.steps.add(t('ارسال، با اجازه‌ی تو', 'Send, when you say so'));
    }

    add(first, cmd);
    final next = AssistantBrain(st, chatId: first.openConv ?? chatId, fa: fa).peek(first.next!);
    add(next, first.next!);
    job = j;
    _jobT?.cancel();
    notifyListeners();
    for (var i = 0; i < 4; i++) {
      final c = await act(cur, fa);
      if (turn != _turn || !on) return 0;
      var ok = true;
      if (cur.openConv != null) {
        final t0 = DateTime.now();
        while (chatId != cur.openConv && DateTime.now().difference(t0).inMilliseconds < 2500) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
        ok = chatId == cur.openConv;
        // the page finishes sliding in before anything is pressed in it
        if (ok) await Future<void>.delayed(const Duration(milliseconds: 420));
      } else if (cur.goTo != null || cur.presses.isNotEmpty || cur.press != null) {
        ok = c == null || c.asks;
        await Future<void>.delayed(const Duration(milliseconds: 650));
      }
      if (turn != _turn || !on) return 0;
      if (c != null) _show(c, seconds: c.asks ? 0 : 5);
      if (!ok) {
        j.failed = true;
        _endJob(ms: 3500);
        break;
      }
      j.done++;
      notifyListeners();
      // a question is up (send it? call?): your answer finishes the job
      if (c != null && c.asks) break;
      final n = cur.next;
      if (n == null) {
        _endJob();
        break;
      }
      cmd = n;
      cur = (await think(st, n, fa)).$1;
      if (turn != _turn || !on) return 0;
      if (cur.unsure) {
        j.failed = true;
        _show(CompanionCard(title: t('«$n» رو نفهمیدم؛ یه بار دیگه بگو', 'I didn’t get “$n” — say it again'), fa: fa), seconds: 4);
        _endJob(ms: 3500);
        break;
      }
      if (cur.next != null) {
        // the preview of this step only knew its first half
        add(AssistantBrain(st, chatId: cur.openConv ?? chatId, fa: fa).peek(cur.next!), cur.next!);
        notifyListeners();
      }
    }
    _resumeSoon();
    return 0;
  }

  /// Does what the answer says, shows a card, and says it. → ms until the voice started.
  Future<int> _present(AsstReply r, bool fa) async {
    final turn = _turn;
    final c = await act(r, fa);
    if (turn != _turn || !on) return 0;
    if (c != null) _show(c, seconds: c.asks ? 0 : (c.chips.isNotEmpty || c.sub.length > 140 ? 20 : (c.items.isNotEmpty ? 6 : 4)));
    final say = r.receipt != null && c != null && c.asks ? c.speak : (r.speech ?? r.say);
    return _say(say, fa);
  }

  /// Does what an answer asks for (go to a tab, open a chat, type in its box,
  /// read a receipt) and gives the card to show: an answer, or a question for "yes".
  Future<CompanionCard?> act(AsstReply r, bool fa, {AppState? store}) async {
    final st = store ?? _store;
    if (st == null) return null;
    _lastFa = fa;
    if (r.open != null && r.confirm == null) {
      if (r.target != null && !await AsstPointer.I.tap(r.target!)) return null; // you touched the screen: not opened
      final n = nav?.currentState;
      if (n != null) r.open!(n);
      AsstPointer.I.rest();
      if (r.say.isEmpty || r.say == 'باشه' || r.say == 'OK') return null;
      return CompanionCard(title: r.say, sub: r.note, chips: r.chips, fa: fa);
    }
    if (r.stopPlay) {
      await VoiceEngine.I.stop();
      return null;
    }
    if (r.playVoice != null) {
      final c = chatId == null ? null : st.conversation(chatId!);
      final m = c?.messages.where((x) => x.id == r.playVoice).firstOrNull;
      if (m == null) return CompanionCard(title: t('ویسی اینجا نیست', 'No voice here'), fa: fa);
      final p = await resolveMediaWith(st, m);
      if (p == null) return CompanionCard(title: t('ویس دانلود نشد', 'Couldn’t get the voice'), fa: fa);
      // the assistant's own ears pause while it plays (it would hear the voice)
      await holdEars();
      await VoiceEngine.I.play(m.id, p);
      unawaited(Future<void>.delayed(Duration(seconds: (m.duration > 0 ? m.duration : 3) + 1), releaseEars));
      return null;
    }
    if (r.askOff) {
      askOff();
      return null;
    }
    if (r.ptt != null) {
      await setPtt(r.ptt!);
      return CompanionCard(title: r.say, fa: fa);
    }
    if (r.tool != null) {
      final hook = chatId == null ? null : Composers.of(chatId!);
      if (hook?.tool == null) return CompanionCard(title: t('اول چتش رو باز کن', 'Open the chat first'), fa: fa);
      final why = await hook!.tool!(r.tool!);
      return why == null ? null : CompanionCard(title: why, fa: fa);
    }
    final turn = _turn;
    // P5: money, delete, publish, sign out: it goes there and waits for your yes
    final risk = [...r.presses, if (r.press != null) r.press!].map((x) => AsstScreen.best(x)?.$1 ?? x).where(AsstScreen.risky).firstOrNull;
    if (risk != null && !r.sure) {
      return CompanionCard(
        title: t('«$risk» رو بزنم؟', 'Press “$risk”?'),
        sub: t('شاید برگشت نداشته باشه', 'It may not be undoable'),
        yes: t('آره، بزن', 'Yes, press it'),
        no: t('نه', 'No'),
        fa: fa,
        onYes: () async {
          r.sure = true;
          final c = await act(r, fa, store: st);
          return c?.title ?? '';
        },
        onNo: () => t('باشه، نزدم', 'OK, I didn’t'),
      );
    }
    if (r.presses.isNotEmpty) {
      // «عکس بفرست»: پیوست → فاکتور, each pressed where you'd press it
      for (var i = 0; i < r.presses.length; i++) {
        if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 450));
        if (turn != _turn) return null; // «بسه»
        if (!await AsstPointer.I.press(r.presses[i])) {
          if (turn != _turn || AsstPointer.I.touchedNow) return null;
          return CompanionCard(title: t('«${r.presses[i]}» رو اینجا پیدا نکردم', 'I can’t see “${r.presses[i]}” here'), fa: fa);
        }
      }
      AsstPointer.I.ok();
      AsstPointer.I.rest();
      return null;
    }
    if (r.goTo == 'asst_help') {
      nav?.currentState?.push(CupertinoPageRoute<void>(builder: (_) => const AssistantHelpScreen()));
      return null;
    }
    if (r.goTo != null) {
      await _go(r.goTo!);
      // a button inside the page it just opened: wait for the page to be built
      if (r.press != null) await Future<void>.delayed(const Duration(milliseconds: 450));
    }
    if (r.openConv != null) {
      // the list scrolls to the row, it lights, the pointer presses it (your own tap meanwhile stops it)
      if (!await AsstPointer.I.tap('chat:${r.openConv!}')) {
        return AsstPointer.I.missed ? CompanionCard(title: t('لیست جابه‌جا شد و نزدمش؛ یه بار دیگه بگو', 'The list moved, so I didn’t press — say it again'), fa: fa) : null;
      }
      if (turn != _turn) return null;
      AsstMemory.I.opened(_lastHeard, r.openConv!);
      openChat(r.openConv!);
      // P3: ✓ only once the chat is really open
      final t0 = DateTime.now();
      while (chatId != r.openConv && DateTime.now().difference(t0).inMilliseconds < 2500) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (turn != _turn) return null;
      if (chatId != r.openConv) {
        AsstPointer.I.rest();
        return CompanionCard(title: t('چت باز نشد؛ یه بار دیگه بگو', 'The chat didn’t open — say it again'), fa: fa);
      }
      AsstPointer.I.ok();
      AsstPointer.I.rest();
    }
    if (r.receipt != null) return _receipt(st, r.receipt!, fa);
    if (r.back) {
      final n = nav?.currentState;
      if (n != null && n.canPop()) {
        await AsstPointer.I.press(fa ? 'برگشت' : 'Back');
        if (n.canPop()) n.pop();
      }
      AsstPointer.I.rest();
      return null;
    }
    if (r.scroll != null) {
      final ok = AsstScreen.scroll(r.scroll!);
      if (!ok) return CompanionCard(title: t('اینجا چیزی برای اسکرول نیست', 'Nothing to scroll here'), fa: fa);
      return null;
    }
    if (r.toggle != null) {
      final (what, want) = r.toggle!;
      final res = await AsstScreen.setSwitch(what, want);
      if (res == null) return CompanionCard(title: t('«$what» رو اینجا پیدا نکردم', 'I can’t see “$what” here'), fa: fa);
      if (res == 'already') return CompanionCard(title: want == false ? t('از قبل خاموشه', 'It’s already off') : t('از قبل روشنه', 'It’s already on'), fa: fa);
      AsstPointer.I.ok();
      AsstPointer.I.rest();
      return null;
    }
    if (r.press != null) {
      // anything on screen, by its label — pressed for real, where the tip is
      final before = AsstScreen.look();
      if (await AsstPointer.I.press(r.press!)) {
        // P3: ✓ only when something on the screen really changed
        for (var i = 0; i < 12 && AsstScreen.look() == before; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        if (turn == _turn && AsstScreen.look() != before) AsstPointer.I.ok();
        AsstPointer.I.rest();
        return null;
      }
      if (turn != _turn || AsstPointer.I.touchedNow) return null;
      if (AsstPointer.I.missed) return CompanionCard(title: t('صفحه جابه‌جا شد و نزدمش؛ یه بار دیگه بگو', 'The page moved, so I didn’t press — say it again'), fa: fa);
      return CompanionCard(title: t('«${r.press}» رو اینجا پیدا نکردم', 'I can’t see “${r.press}” here'), fa: fa);
    }
    if (r.rewrite != null) {
      final id = chatId;
      final hook = id == null ? null : Composers.of(id);
      if (hook?.rewrite == null) return CompanionCard(title: t('اول یه چت باز کن و یه چیزی بنویس', 'Open a chat and write something first'), fa: fa);
      if (hook!.text().trim().isEmpty && r.rewrite != 'ai') return CompanionCard(title: t('کادر خالیه؛ اول بگو چی بنویسم', 'The box is empty — tell me what to write'), fa: fa);
      await AsstPointer.I.tap('chat:input');
      await hook.rewrite!(r.rewrite!);
      AsstPointer.I.ok();
      AsstPointer.I.rest();
      // X8: a rewritten draft still waits for «بفرست»
      if (r.rewrite != 'ai' && hook.text().trim().isNotEmpty) {
        return _composeCard(st, id!, hook.text(), _toneSaid(r.rewrite!, fa), fa, inChat: true)..tone = r.rewrite;
      }
      return null;
    }
    if (r.voice != null && !r.voice!.forward) {
      final v = r.voice!;
      openChat(v.convId);
      await AsstPointer.I.tap('chat:mic', wait: const Duration(milliseconds: 520));
      final hook = Composers.of(v.convId);
      if (hook?.record == null) return CompanionCard(title: t('ضبط اینجا نشد؛ دکمه‌ی میکروفون رو نگه دار', 'Couldn’t record here — hold the mic button'), fa: fa);
      // the assistant's own ears pause while you record (the mic is the chat's now)
      await holdEars();
      unawaited(hook!.record!().then((sent) {
        releaseEars();
        _show(CompanionCard(title: sent ? t('ویس رفت ✓', 'Voice sent ✓') : t('ویس فرستاده نشد', 'Voice not sent'), fa: fa), seconds: 3);
      }));
      return CompanionCard(title: r.say, fa: fa);
    }
    if (r.compose != null) {
      final cv = r.compose!;
      final conv = st.conversation(cv.convId);
      if (conv == null) return CompanionCard(title: t('این گفتگو پیدا نشد', 'That chat is gone'), fa: fa);
      // R2: on the chat list nothing opens — the pointer shows the row, the card sends from here
      if (chatId == null) {
        await AsstPointer.I.point('chat:${cv.convId}');
        return _composeCard(st, cv.convId, cv.text, r.say, fa, inChat: false);
      }
      openChat(cv.convId);
      await Future<void>.delayed(const Duration(milliseconds: 380));
      // the pointer goes to the message box, then the words appear in it; a helper waits on «ارسال» (R4)
      if (!await AsstPointer.I.tap('chat:input', wait: const Duration(milliseconds: 300)) || turn != _turn) return null;
      // X8 (19-12): only the message goes in the box (never «ش بنويس…»), and nothing is sent until you say «بفرست»
      final text = cv.text;
      await _typeInto(cv.convId, text);
      return _composeCard(st, cv.convId, text, r.say, fa, inChat: true);
    }
    if (r.confirm != null) {
      final c = r.confirm!;
      // what it heard, on the card itself: a wrong word is seen before anything is sent (13-12)
      final heard = _lastHeard.isNotEmpty && DateTime.now().difference(_lastHeardAt).inSeconds < 60 ? '${t('شنیدم', 'Heard')}: «$_lastHeard»\n\n' : '';
      return CompanionCard(
          title: r.say,
          sub: '$heard${c.preview}',
          chips: r.chips,
          yes: c.yes ?? t('آره', 'Yes'),
          no: t('نه', 'No'),
          fa: fa,
          onYes: () async {
            final said = await c.run();
            // E9 (24-12): several chats on the list → the pointer goes row by row, «۲ از ۳», a ✓ on each
            // (they're on their way already: the ✓ is true)
            if (chatId == null && c.convIds.length > 1) unawaited(AsstPointer.I.rows([for (final id in c.convIds) 'chat:$id']));
            return said;
          },
          onNo: () => t('باشه', 'OK'));
    }
    // NX4 (22-12): the ones it could be are all on screen → they light up where they are, with
    // ۱ / ۲, and the rest step back; say the number or tap the row (no card over the list)
    if (on && chatId == null && r.items.length > 1 && r.items.length <= 3 && r.items.every((i) => i.convId != null && AsstTarget.rectOf('chat:${i.convId}') != null)) {
      final ids = [for (final i in r.items) i.convId!];
      final order = AsstTarget.visibleIds('chat:').map((x) => x.substring(5)).where(ids.contains).toList();
      AssistantBrain.choose(order, AssistantBrain.lastChoiceWords);
      _choiceUntil = DateTime.now().add(const Duration(seconds: 8));
      RowMarks.set({for (var i = 0; i < order.length; i++) order[i]: i + 1}, choosing: true);
      HapticFeedback.selectionClick();
      final nums = [for (var i = 1; i <= order.length; i++) fa ? const ['یک', 'دو', 'سه'][i - 1] : '$i'];
      _showSaid(t('کدوم؟ ${nums.join(' یا ')}', 'Which one? ${nums.join(' or ')}'), const [], ms: 6000);
      return null;
    }
    // «کدوم؟» (R7): the pointer pauses on each of the first choices' rows so you see which is which
    if (chatId == null && r.items.length > 1 && r.items.length <= 4 && r.items.every((i) => i.convId != null)) {
      unawaited(AsstPointer.I.tour([for (final i in r.items) 'chat:${i.convId}']));
    }
    // F12: you're looking at the result — no words over it
    if (r.items.isEmpty && (r.openConv != null || r.goTo != null)) return null;
    if (r.note.isNotEmpty || r.chips.isNotEmpty || r.copy.isNotEmpty) {
      final c = CompanionCard(title: r.say, sub: r.note, items: r.items.take(8).toList(), chips: r.chips, copy: r.copy, fa: fa);
      // C1: a caption, a report, a script asked for by voice: it opens in Studio › دستیار
      if (store == null && r.studio && r.note.length > 140 && inStudio != null) {
        inStudio!(_lastHeard, r, c);
        return CompanionCard(title: t('آماده‌ست؛ تو استودیو گذاشتمش', 'Ready — it’s in the Studio'), fa: fa);
      }
      return c;
    }
    return CompanionCard(title: r.say, items: r.items.take(8).toList(), fa: fa, pick: r.items.length > 1 && r.items.every((i) => i.convId != null && AssistantBrain.lastChoices.contains(i.convId)));
  }

  /// The card for a message waiting to go (from the list, or typed into an open chat).
  CompanionCard _composeCard(AppState st, String convId, String text, String say, bool fa, {required bool inChat}) {
    final who = st.conversation(convId);
    final name = who == null ? '' : st.customer(who.customerId).show(fa);
    return CompanionCard(
      title: inChat ? say : t('به $name:', 'To $name:'),
      sub: inChat ? '' : text,
      yes: t('بفرست', 'Send'),
      no: t('بستن', 'Close'),
      fa: fa,
      composeConv: convId,
      composeText: text,
      tones: inChat,
      onYes: () async {
        // what's in the box now (it may have been rewritten or edited by hand)
        final now = Composers.of(convId)?.text().trim() ?? '';
        await _sendCompose(st, convId, now.isNotEmpty ? now : text, fa);
        return '';
      },
      onNo: () {
        // X8: closing keeps your draft in the box
        return inChat ? t('متن توی کادر موند', 'The draft stays in the box') : t('باشه، نفرستادم', 'OK, not sent');
      },
    );
  }

  /// X8: a tone chip on the «بفرستم؟» card — the box is rewritten, the card stays (nothing is sent).
  Future<void> retone(String kind) async {
    final c = card;
    final id = c?.composeConv;
    final st = _store;
    if (c == null || id == null || st == null || c.busy) return;
    final hook = Composers.of(id);
    if (hook?.rewrite == null) return;
    c.busy = true;
    notifyListeners();
    try {
      await hook!.rewrite!(kind);
    } catch (_) {}
    c.busy = false;
    if (card != c) return;
    final fa = c.fa;
    card = _composeCard(st, id, hook!.text(), _toneSaid(kind, fa), fa, inChat: true)..tone = kind;
    _watchCompose(card!);
    notifyListeners();
  }

  String _toneSaid(String kind, bool fa) => switch (kind) {
        'better' => t('بهترش کردم؛ بفرستم؟', 'Improved — send it?'),
        'friendly' => t('صمیمی‌ترش کردم؛ بفرستم؟', 'Warmer — send it?'),
        'formal' => t('رسمی‌ترش کردم؛ بفرستم؟', 'More formal — send it?'),
        'shorter' => t('کوتاه‌ترش کردم؛ بفرستم؟', 'Shorter — send it?'),
        _ => t('نوشتم؛ بفرستم؟', 'Written — send it?'),
      };

  /// Sends it (the helper on «ارسال» presses), then offers «برگردون» where the messenger allows.
  Future<void> _sendCompose(AppState st, String convId, String text, bool fa) async {
    final c = st.conversation(convId);
    if (c == null) return;
    JobMemory.sent(text);
    if (chatId == convId) await AsstPointer.I.tap('chat:mic');
    final hook = Composers.of(convId);
    if (hook != null && hook.text().trim().isNotEmpty) {
      hook.send();
    } else {
      st.send(c, text);
    }
    // NX2: the last step
    if (job != null) {
      job!.done = job!.steps.length;
      _endJob();
    }
    final heard = _lastHeard;
    final sent = c.messages.lastWhere((m) => m.sender == Sender.me, orElse: () => Message(id: '', sender: Sender.me, kind: MsgKind.text, text: '', at: DateTime(2000)));
    // shown a moment later (after the card that asked has closed)
    Timer(const Duration(milliseconds: 60), () {
      if (sent.id.isNotEmpty) {
        final name = st.customer(c.customerId).show(fa);
        AsstLog.add(t('پیام به $name', 'Message to $name'), undo: _canUnsend(st, c) ? () => st.deleteMessage(c, sent, forEveryone: true, undo: true) : null);
      }
      if (sent.id.isEmpty || !_canUnsend(st, c)) {
        _show(CompanionCard(title: t('فرستادم ✓', 'Sent ✓'), fa: fa)..done = true, seconds: 3);
        return;
      }
      _show(
          CompanionCard(
            title: t('فرستادم ✓', 'Sent ✓'),
            yes: t('برگردون', 'Undo'),
            no: t('باشه', 'OK'),
            fa: fa,
            undo: true,
            onYes: () async {
              if (!c.messages.contains(sent)) return t('دیگه نیست', 'Already gone');
              final d = AsstLog.items.lastOrNull;
              d != null && d.canUndo ? AsstLog.revert(d) : st.deleteMessage(c, sent, forEveryone: true, undo: true);
              // R8: taking it back means it got something wrong — a miss (only with your OK to share)
              AsstMisses.I.report(heard: heard, fixed: null, kind: 'undo', fa: fa);
              return t('برگردوندم ↩', 'Taken back ↩');
            },
            onNo: () => '',
          ),
          seconds: 6);
    });
  }

  /// Telegram lets a message be taken back for both sides; Instagram and the bots don't here.
  bool _canUnsend(AppState st, Conversation c) => c.channel == Channel.tg && st.hub.adapterFor(c.channel).isLive;

  /// The words came from what you just said (not written by the model).
  bool _dictated(String text) {
    if (_lastHeard.isEmpty || DateTime.now().difference(_lastHeardAt).inSeconds > 60) return false;
    final heard = AssistantBrain.norm(_lastHeard);
    final w = AssistantBrain.norm(text).split(' ').where((x) => x.length > 1).toList();
    if (w.length < 2) return false;
    return w.where((x) => heard.contains(x)).length / w.length >= 0.8;
  }

  /// R6: «نه، بنویس فردا ساعت ۱۱» / «به جای ۱۰ بنویس ۱۱» while a message waits → changed in place.
  static final _fixTextRe = RegExp(r'^(?:نه\s*[،,]?\s*)?(?:به ?جاش\s+)?(?:بنویس|عوضش کن(?: به)?|بکنش|درستش کن(?: به)?)\s+(.+)$');
  static final _swapRe = RegExp(r'^(?:نه\s*[،,]?\s*)?به ?جا(?:ی|ی ?)\s*(.+?)\s+بنویس\s+(.+)$');

  Future<bool> _fixCompose(String s, bool fa) async {
    final c = card;
    if (c == null || c.composeConv == null || !c.asks) return false;
    String? next;
    final sw = _swapRe.firstMatch(s);
    if (sw != null) {
      final from = sw.group(1)!.trim();
      final to = sw.group(2)!.trim();
      final cur = c.composeText;
      final i = AssistantBrain.norm(cur).indexOf(AssistantBrain.norm(from));
      if (cur.contains(from)) {
        next = cur.replaceFirst(from, to);
      } else if (i >= 0) {
        next = '$cur ($to)';
      }
    } else {
      final m = _fixTextRe.firstMatch(s);
      if (m != null) next = m.group(1)!.trim();
    }
    if (next == null || next.isEmpty) return false;
    final conv = c.composeConv!;
    final inChat = chatId == conv;
    if (inChat) await _typeInto(conv, next);
    _show(_composeCard(_store!, conv, next, c.title, fa, inChat: inChat));
    return true;
  }

  /// Writes into a chat's box letter by letter, with small taps you feel (like typing).
  Future<void> _typeInto(String convId, String text) async {
    final hook = Composers.of(convId);
    if (hook == null) return;
    final turn = _turn;
    final chars = text.characters.toList();
    // long texts go faster: about a second and a half at most
    final step = (1500 / chars.length.clamp(1, 1000)).clamp(8, 26).round();
    for (var i = 1; i <= chars.length; i++) {
      if (!on) break;
      if (turn != _turn) {
        hook.fill(''); // «بسه» while it writes: no half sentence stays in the box
        return;
      }
      hook.fill(chars.take(i).join());
      if (i % 2 == 0) AsstPointer.typeTick();
      await Future<void>.delayed(Duration(milliseconds: step));
    }
    hook.fill(text);
  }

  Future<void> _go(String where) async {
    final n = nav?.currentState;
    if (n == null) return;
    // personal mode: no page of the shop opens, whatever asked for it
    if ((_store?.settings.personal ?? false) && AssistantBrain.shopReply(AsstReply('', goTo: where))) return;
    // «برو تب اینستا»: the chats, then that messenger's tab (the pointer shows both taps)
    if (where.startsWith('chats:')) {
      final ch = where.substring(6);
      // E4 (21-12): only tap «گفتگوها» first when you aren't already there
      final already = homeTab == 0 && !n.canPop();
      n.popUntil((r) => r.isFirst);
      if (!already) {
        if (!await AsstPointer.I.tap('home:chats')) return;
        goTab?.call('chats');
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      if (!await AsstPointer.I.tap('tab:$ch')) return;
      inboxTab?.call(ch);
      AsstPointer.I.rest();
      return;
    }
    // Z3 / Z11: a page by id — an order, or a customer's card (orders, notes, total spent)
    if (where.startsWith('page:order:')) {
      if (!await AsstPointer.I.tap('order:${where.substring(11)}')) return;
      n.push(CupertinoPageRoute<void>(builder: (_) => OrderDetailScreen(orderId: where.substring(11))));
      AsstPointer.I.rest();
      return;
    }
    if (where.startsWith('page:customer:')) {
      final p = where.substring(14).split(':');
      n.push(CupertinoPageRoute<void>(builder: (_) => CustomerDetailScreen(customerId: p.first, conversationId: p.length > 1 ? p[1] : null)));
      AsstPointer.I.rest();
      return;
    }
    if (where == 'orders:paid') {
      n.push(CupertinoPageRoute<void>(builder: (_) => OrdersScreen(initialFilter: OrderStatus.paid)));
      AsstPointer.I.rest();
      return;
    }
    if (where == 'receipts') {
      n.popUntil((r) => r.isFirst);
      n.push(CupertinoPageRoute<void>(builder: (_) => const ReceiptReviewScreen()));
      AsstPointer.I.rest();
      return;
    }
    if (where == 'radar') {
      n.popUntil((r) => r.isFirst);
      n.push(CupertinoPageRoute<void>(builder: (_) => const TodayScreen()));
      AsstPointer.I.rest();
      return;
    }
    // E4: no tap when that tab is already the one showing (and nothing is on top)
    final tabIx = const {'chats': 0, 'contacts': 1, 'studio': 2, 'settings': 3}[where];
    if (!(tabIx != null && tabIx == homeTab && !n.canPop())) {
      if (!await AsstPointer.I.tap('home:$where')) return;
    }
    AsstPointer.I.rest();
    if (where == 'orders') {
      n.push(CupertinoPageRoute<void>(builder: (_) => OrdersScreen()));
      return;
    }
    n.popUntil((r) => r.isFirst);
    goTab?.call(where);
  }

  /// The chat the assistant is opening (a chat opened any other way is yours: a correction, maybe).
  static String? openingByMe;

  void openChat(String id) {
    if (chatId == id) return;
    openingByMe = id;
    final n = nav?.currentState;
    if (n == null) return;
    final route = CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: id));
    // from another chat: this one takes its place (back goes to the list, not chat → chat)
    if (chatId != null) {
      n.pushReplacement(route);
    } else {
      n.push(route);
    }
  }

  /// Reads the receipt photo (on the phone), then asks.
  Future<CompanionCard> _receipt(AppState store, AsstReceipt job, bool fa) async {
    final c = store.conversation(job.convId);
    final photo = c?.messages.where((m) => m.id == job.photoId).firstOrNull;
    final order = store.orders.where((o) => o.id == job.orderId).firstOrNull;
    if (c == null || photo == null || order == null) return CompanionCard(title: t('رسید پیدا نشد', 'Receipt not found'), fa: fa);
    final cust = store.customer(c.customerId);
    String? path;
    var info = const ReceiptInfo();
    try {
      final ctx = nav?.currentContext;
      if (ctx != null) path = await resolveMedia(ctx, photo);
      if (path != null) info = parseReceipt(await InzoNative.recognizeText(path) ?? const []);
    } catch (_) {}
    final amount = info.amount ?? order.total;
    final differs = info.amount != null && info.amount != order.total;
    final fp = await receiptPrint(path);
    final prev = store.receiptSeenBefore(ref: info.tracking, print: fp, orderId: order.id);
    if (prev != null) {
      // never registered by voice: the seller checks it in the chat
      return CompanionCard(
        title: t('این رسید قبلاً ثبت شده', 'This receipt was used before'),
        sub: t('همین رسید برای سفارش #${prev.number} ${store.customer(prev.customerId).show(true)} ثبت شده بود. ممکنه تکراری یا دست‌کاری‌شده باشه؛ حسابت رو چک کن و اگه درسته از توی چت ثبتش کن.',
            'The same receipt was registered for order #${prev.number} (${store.customer(prev.customerId).show(false)}). It may be reused or edited — check your account, and register it from the chat if it’s right.'),
        photo: path,
        speak: t('این رسید قبلاً ثبت شده؛ ثبتش نکردم.', 'This receipt was used before; I didn’t register it.'),
        fa: fa,
      );
    }
    final sub = [
      t('برای سفارش #${order.number}. حسابت رو ببین و خودت تأییدش کن.', 'For order #${order.number}. Check your account and confirm it yourself.'),
      if (differs) t('مبلغ رسید با سفارش (${money(order.total, true)}) فرق داره', 'Differs from the order (${money(order.total, false)})'),
      if (info.amount == null) t('مبلغ از روی عکس خونده نشد', 'Couldn’t read the amount from the photo'),
    ].join('\n');
    return CompanionCard(
      title: t('رسید ${cust.show(true)} · ${money(amount, true)}', '${cust.show(false)}’s receipt · ${money(amount, false)}'),
      sub: sub,
      photo: path,
      speak: t('رسید ${cust.first(true)}، ${money(amount, true)}. بازش کنم؟', '${cust.first(false)}’s receipt, ${money(amount, false)}. Open it?'),
      yes: t('بازش کن', 'Open it'),
      no: t('نه', 'No'),
      fa: fa,
      // C12 (24-12): «پول رسید» is only ever said by hand: it opens the receipt, you check your
      // account and press it yourself
      onYes: () async {
        if (path != null) order.receipt = path;
        order.receiptAmount = info.amount ?? 0;
        order.receiptDate = info.date;
        order.receiptCard = info.card;
        order.receiptAt ??= photo.at;
        if ((info.tracking ?? '').isNotEmpty && order.payRef.isEmpty) order.payRef = info.tracking!;
        nav?.currentState?.push(CupertinoPageRoute<void>(builder: (_) => ReceiptReviewScreen(first: order.id)));
        return '';
      },
      onNo: () => t('باشه', 'OK'),
    );
  }

  // ───────────── voice ─────────────

  bool _talking = false;
  bool _started = false;
  Timer? _talkLimit;

  /// What's said out loud: the first sentence, short (the card has the rest).
  static String spoken(String text) {
    var x = text.replaceAll(RegExp(r'[✓✔︎🌸•]'), '').replaceAll('\n', '. ').trim();
    final m = RegExp(r'^.+?[.!?؟؛](\s|$)').firstMatch(x);
    if (m != null && m.end >= 12) x = m.group(0)!.trim();
    if (x.length > 110) {
      final cut = x.lastIndexOf(' ', 110);
      x = '${x.substring(0, cut > 40 ? cut : 110)}…';
    }
    return x;
  }

  /// Says [text]. With the server's ears it keeps listening (you can cut in);
  /// with the phone's recogniser the ears rest while it talks.
  /// → ms until the voice started (0 if silent).
  /// Its voice is on (for half an hour from when you asked, 26-12); otherwise it only shows.
  static bool get speaks => AsstPrefs.talks;

  /// The voice on the phone (Persian), or the server's until that one is here.
  static bool canSpeak(bool fa) => (fa && PhoneVoice.I.ready) || Tools.speakOn;

  /// «آروم‌تر» / «تندتر», until the assistant is turned off.
  double _pace = 1;

  /// «صداتو فعال کن», «ساکت شو», «بلند بخون», «بعدی»…
  Future<void> _aboutVoice(VoiceAsk ask, String text, bool fa, AppState store) async {
    final r = ReadAloud.I;
    phase = CompanionPhase.listening;
    notifyListeners();
    Future<void> line(String title) async {
      _show(CompanionCard(title: title, fa: fa), seconds: 4);
      await _say(title, fa);
    }

    Future<void> item(ReadItem? x, {bool whole = false}) async {
      if (x == null) {
        r.clear();
        await line(t('همه‌شون رو خوندم', 'That was all of them'));
        return;
      }
      _lastOpenedConv = null;
      final n = r.list.length;
      final conv = store.conversation(x.convId);
      _show(
          CompanionCard(
              title: conv == null ? t('دارم می‌خونم', 'Reading') : store.customer(conv.customerId).show(fa),
              sub: n > 1 ? t('پیام ${faDigits('${r.at + 1}')} از ${faDigits('$n')} · بگو «بعدی»، «دوباره» یا «بسه»', '${r.at + 1} of $n · say “next”, “again” or “stop”') : t('بگو «دوباره» یا «بسه»', 'Say “again” or “stop”'),
              fa: fa),
          seconds: 12);
      final end = x.hides && !whole ? '' : (r.more ? t('. بعدی رو بخونم؟', '. The next one?') : '');
      await _say('${whole ? x.whole : x.text}$end', fa, whole: true);
    }

    switch (ask) {
      case VoiceAsk.off:
        _hush();
        r.clear();
        await AsstPrefs.talk(false);
        _show(CompanionCard(title: t('باشه، ساکتم', 'OK, I’m quiet'), fa: fa), seconds: 3);
        _resumeSoon();
        return;
      case VoiceAsk.enough:
        _hush();
        r.clear();
        _show(null);
        _resumeSoon();
        return;
      case VoiceAsk.on || VoiceAsk.read:
        await AsstPrefs.talk(true);
        if (!canSpeak(fa)) {
          unawaited(store.ensureSttModel());
          _show(
              CompanionCard(
                  title: t('صدام هنوز روی گوشیت نیومده', 'My voice isn’t on your phone yet'),
                  sub: PhoneVoice.I.canDownload || PhoneVoice.I.state.value == SttModelState.downloading ? t('دارم می‌گیرمش؛ چند دقیقه دیگه بگو', 'I’m getting it — ask again in a few minutes') : '',
                  fa: fa),
              seconds: 5);
          _resumeSoon();
          return;
        }
        if (ask == VoiceAsk.on) {
          await line(t('صدام تا نیم ساعت فعاله', 'My voice is on for half an hour'));
          return;
        }
        // whose messages: someone you named, the open chat, or everything unread
        final s = AssistantBrain.norm(text);
        final who = RegExp(r'پیام(?:ای| ?های)?\s+(\S+(?: \S+){0,2}?)\s+(?:رو|را)').firstMatch(s)?[1] ?? '';
        final all = RegExp(r'(?:پیاما|پیامام|پیام ?ها|پیام ?هام|همه|جدید|نخونده|خونده نشده|messages)').hasMatch(s);
        final named = who.isEmpty || RegExp(r'^(?:آخر|اخر|جدید|نخونده|همه|من|این|اون)').hasMatch(who) ? null : AssistantBrain(store, chatId: chatId, fa: fa).named(who);
        final here = chatId == null ? null : store.conversation(chatId!);
        r.start(ReadAloud.of(store, chat: named ?? (all ? null : here), fa: fa));
        if (r.list.isEmpty) {
          await line(named != null || (!all && here != null) ? t('این‌جا پیامی ازش نیست', 'There’s no message from them here') : t('پیام نخونده‌ای نداری', 'You have no unread messages'));
          return;
        }
        await item(r.now);
      case VoiceAsk.next:
        await item(r.next());
      case VoiceAsk.again:
        await item(r.now);
      case VoiceAsk.secret:
        if (r.active) {
          await item(r.now, whole: true);
        } else {
          await line(t('اول بگو پیام رو بخونم', 'Ask me to read the message first'));
        }
      case VoiceAsk.slower || VoiceAsk.faster:
        _pace = (_pace * (ask == VoiceAsk.slower ? 0.85 : 1.15)).clamp(0.6, 1.4).toDouble();
        if (r.active) {
          await item(r.now);
        } else {
          await line(ask == VoiceAsk.slower ? t('باشه، آروم‌تر می‌گم', 'OK, slower') : t('باشه، تندتر می‌گم', 'OK, faster'));
        }
    }
  }

  /// [whole]: messages read out, all of them (an ordinary answer is one short sentence).
  Future<int> _say(String text, bool fa, {bool whole = false}) async {
    final clean = whole ? text.trim() : spoken(ReadAloud.mask(text, fa));
    if (!on) return 0;
    if ((!speaks && !whole) || !canSpeak(fa) || clean.isEmpty) {
      _resumeSoon();
      return 0;
    }
    final t0 = DateTime.now();
    final turn = _turn;
    _hush();
    _talking = true;
    _started = false;
    // the server way keeps listening while it talks (you can cut in); the on-phone model
    // listens only after it's done, so it never writes down its own voice
    final keepMic = !_device && !_onPhone;
    if (!keepMic) await _earsOff();
    phase = CompanionPhase.speaking;
    notifyListeners();
    try {
      // a long answer starts talking after its first sentence is ready; the rest is made
      // meanwhile and follows on (not all of it waiting for the whole voice)
      final own = fa && PhoneVoice.I.ready ? PhoneVoice.pieces(clean) : const <String>[];
      final parts = own.isEmpty ? _pieces(clean) : own;
      final made = <Future<String>>[];
      // two pieces ahead of what's being said, not the whole of a long message at once
      Future<String> part(int i) {
        while (made.length <= i && made.length < parts.length) {
          final f = _voice(parts[made.length], fa);
          f.then((_) {}, onError: (Object _) {});
          made.add(f);
        }
        return made[i];
      }

      if (parts.length > 1) part(1).ignore();
      final path = await part(0);
      if (!on || !_talking) return 0;
      if (turn != _turn) {
        // you asked something new meanwhile: this answer isn't said
        _talking = false;
        return 0;
      }
      VoiceEngine.I.keepMic = keepMic;
      if (!keepMic) await audioForPlayback();
      final ms = DateTime.now().difference(t0).inMilliseconds;
      _talkLimit?.cancel();
      _talkLimit = Timer(Duration(seconds: 40 + (clean.length / 7 / _pace).round()), _doneTalking);
      _echo = -60;
      _barge = 0;
      _talkStarted = DateTime.now();
      // play() finishes when the voice has ended: then listen again
      final me = _talkStarted;
      Future<void> next(String p, int i) async {
        try {
          if (i + 1 < parts.length) part(math.min(i + 2, parts.length - 1)).ignore();
          await VoiceEngine.I.play('assistant_${DateTime.now().millisecondsSinceEpoch}', p, title: 'Inzo', kind: 'assistant');
          if (i + 1 < parts.length && _talking && _talkStarted == me && turn == _turn) {
            final q = await part(i + 1);
            // A6 (19-12): awaited, so a failure in a later part is caught here too (it used to
            // escape and leave the assistant stuck «talking»)
            if (_talking && _talkStarted == me && turn == _turn) {
              await next(q, i + 1);
              return;
            }
          }
        } catch (_) {}
        if (_talking && _talkStarted == me) _doneTalking();
      }

      unawaited(next(path, 0));
      _started = true;
      return ms;
    } catch (_) {
      _doneTalking();
      return 0;
    }
  }

  /// An answer cut at sentence ends into up to three pieces (the first short, so it starts soon).
  static List<String> _pieces(String text) {
    if (text.length < 120) return [text];
    final sentences = RegExp(r'[^.!?؟…\n]+[.!?؟…\n]*').allMatches(text).map((m) => m[0]!.trim()).where((x) => x.isNotEmpty).toList();
    if (sentences.length < 2) return [text];
    final out = <String>[sentences.first];
    final rest = sentences.skip(1).join(' ');
    if (rest.length > 260) {
      final mid = rest.length ~/ 2;
      final cut = rest.indexOf(RegExp(r'[.!?؟…]\s'), mid);
      if (cut > 0 && cut < rest.length - 20) {
        out..add(rest.substring(0, cut + 1).trim())..add(rest.substring(cut + 1).trim());
        return out;
      }
    }
    out.add(rest);
    return out;
  }

  /// Short, common lines are made once and kept on the phone («فرستادم ✓», «باشه»…).
  Future<String> _voice(String text, bool fa) async {
    // on the phone itself (26-12); the server only while that one isn't here or couldn't
    if (fa && PhoneVoice.I.ready) {
      final p = await PhoneVoice.I.say(text, voice: AsstPrefs.voice, speed: _pace);
      if (p != null) return p;
      if (!Tools.speakOn) throw StateError('no voice');
    }
    if (text.length > 40) return Tools.speak(text, fa: fa, voice: AsstPrefs.voice);
    final dir = Directory('${Media.docs.isNotEmpty ? Media.docs : (await getTemporaryDirectory()).path}/asst_voice');
    final f = File('${dir.path}/${fa ? 'fa' : 'en'}${AsstPrefs.voice}_${text.hashCode.toUnsigned(32).toRadixString(16)}_${text.length}.mp3');
    if (f.existsSync() && f.lengthSync() > 500) return f.path;
    final made = await Tools.speak(text, fa: fa, voice: AsstPrefs.voice);
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      await File(made).copy(f.path);
    } catch (_) {}
    return made;
  }

  /// E6: the voice just picked, in a few words.
  Future<void> sample() async {
    try {
      final fa = AppState.current?.isFa ?? true;
      final p = await _voice(fa ? 'سلام، من دستیار اینزوام.' : 'Hi, I’m Inzo’s assistant', fa);
      await audioForPlayback();
      await VoiceEngine.I.play('sample_${AsstPrefs.voice}_${DateTime.now().millisecondsSinceEpoch}', p, title: 'Inzo', kind: 'assistant');
    } catch (_) {}
  }

  /// Y1: does [text] sound like people talking around the phone rather than to me?
  static bool notForMe(String text) {
    final w = AssistantBrain.norm(text).split(' ').where((x) => x.isNotEmpty).toList();
    if (w.length < 9) return false;
    final cmd = w.any((x) => AssistantBrain.commandWords.contains(x)) ||
        RegExp(r'(بنویس|بفرست|باز کن|نشون بده|بگو|بخون|چند|چقدر|کیه|کجا|چیه|دستیار|اینزو|کن$|کنم|بزن)').hasMatch(text);
    return !cmd;
  }

  /// Y4 (19-12): two quick taps on the pointer, or «بسه/وایسا»: everything it was doing stops —
  /// a card waiting, a step on its way, its voice — and it goes back to listening.
  void stopAll() {
    _hush();
    ReadAloud.I.clear();
    _turn++;
    AsstPointer.I.cancel();
    _smartBusy = false;
    _actTurn = -1;
    _after = null;
    job = null;
    PlanRun.stop();
    _held2 = null;
    RowMarks.clear();
    clearSaid();
    card = null;
    offUntil = null;
    AsstPointer.I.stoppedByTouchAt = DateTime.now();
    AsstPointer.I.rest();
    HapticFeedback.mediumImpact();
    if (on) {
      phase = CompanionPhase.listening;
      tell(t('نگه داشتم', 'Stopped'), ms: 1500);
      _resumeSoon();
    }
    notifyListeners();
  }

  /// You started talking over it: it stops and listens.
  void _cutIn({DateTime? at}) {
    _hush();
    if (!on) return;
    HapticFeedback.selectionClick();
    _turn++; // whatever it was about to do next is dropped
    if (_capturing) {
      // a fresh recording from here (the old one has its own voice in it)
      _restartCapture(speaking: true);
      phase = CompanionPhase.hearing;
    } else {
      phase = CompanionPhase.listening;
      _resumeSoon();
    }
    notifyListeners();
  }

  /// Something else started playing (a voice message): stop waiting for ours.
  void _engine() {
    if (!_talking || !_started) return;
    final e = VoiceEngine.I;
    if (e.currentKind != null && e.currentKind != 'assistant') _doneTalking();
  }

  void _doneTalking() {
    unawaited(PhoneVoice.tidy());
    _talkLimit?.cancel();
    _talking = false;
    _started = false;
    _talkStarted = null;
    if (!on) return;
    // the recording heard its voice too: start a clean one for your next words
    if (_capturing && _speechAt == null) _restartCapture();
    if (phase == CompanionPhase.speaking) phase = CompanionPhase.listening;
    notifyListeners();
    _resumeSoon();
  }

  void _hush() {
    _talkLimit?.cancel();
    _talking = false;
    _talkStarted = null;
    if (VoiceEngine.I.currentKind == 'assistant') VoiceEngine.I.stop();
  }

  void _resumeSoon() {
    if (!on || _talking) return;
    if (phase != CompanionPhase.hearing) phase = CompanionPhase.listening;
    notifyListeners();
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      if (on && !_talking && !_capturing && !_capStarting) _earsOn();
    });
  }

  // ───────────── one question from the chat page (mic button) ─────────────

  bool dictating = false;

  /// Records until you stop talking (or 15 s), then gives the words. Null: nothing heard.
  Future<String?> listenOnce({void Function(double level)? onLevel, void Function()? onWriting, void Function(String soFar)? onWords}) async {
    if (on || dictating) return null;
    if (!await micPermission()) return null;
    dictating = true;
    // The phone writes the language itself: words appear while you speak and are ready
    // the moment you stop (no upload, no waiting for the server).
    final liveLang = (_store ?? AppState.current)?.sttLang ?? 'fa';
    if (await Dictation.I.canLive(liveLang)) {
      var done = false;
      final ok = await Dictation.I.start(liveLang, pause: const Duration(milliseconds: 1400), onWords: (t) => onWords?.call(t), onLevel: onLevel, onDone: () => done = true);
      if (ok) {
        final t0 = DateTime.now();
        while (dictating && !done && DateTime.now().difference(t0).inSeconds < 15) {
          await Future<void>.delayed(const Duration(milliseconds: 80));
        }
        final text = await Dictation.I.stop();
        dictating = false;
        return _usable(text) ? text : null;
      }
    }
    final path = '${(await getTemporaryDirectory()).path}/ask_${DateTime.now().millisecondsSinceEpoch}.m4a';
    try {
      await audioForRecording();
      if (!await InzoNative.capStart(path)) return null;
      var floor = -50.0;
      DateTime? spoke, quietFrom, lastLoud;
      var loud = 0;
      final t0 = DateTime.now();
      while (dictating) {
        await Future<void>.delayed(const Duration(milliseconds: 70));
        final db = await InzoNative.capLevel();
        final now = DateTime.now();
        if (spoke == null) floor = (db < floor ? floor * 0.7 + db * 0.3 : floor + (db - floor) * 0.01).clamp(-75.0, -28.0);
        final thr = (floor + 13).clamp(-50.0, -18.0);
        onLevel?.call(((db - floor) / 28).clamp(0.0, 1.0));
        if (db > thr) {
          loud++;
          quietFrom = null;
          lastLoud = now;
          if (spoke == null && loud >= 3) spoke = now;
        } else {
          loud = 0;
          if (spoke != null) {
            quietFrom ??= now;
            if (now.difference(quietFrom).inMilliseconds >= 1100) break;
          }
        }
        if (spoke == null && now.difference(t0).inSeconds >= 7) break; // nothing said
        if (now.difference(t0).inSeconds >= 15) break;
      }
      await InzoNative.capStop();
      await audioForPlayback();
      // under half a second of voice: nothing worth sending (it'd come back as some other language)
      if (spoke == null || (lastLoud ?? spoke).difference(spoke).inMilliseconds < 400) return null;
      onWriting?.call();
      final lang = (_store ?? AppState.current)?.sttLang ?? 'fa';
      var text = (await Tools.transcribe('ask', path, language: lang, keep: false)).trim();
      if (!_usable(text) || !_faOrEn(text)) {
        text = (await Tools.transcribe('ask', path, language: lang, keep: false)).trim();
      }
      return _usable(text) && _faOrEn(text) ? text : null;
    } catch (_) {
      await InzoNative.capStop();
      await audioForPlayback();
      return null;
    } finally {
      dictating = false;
      _deleteQuietly(path);
    }
  }

  /// The chat page's stop button.
  void stopDictating() => dictating = false;

  // ───────────── timings (the AI page shows them) ─────────────

  void timing(String hear, String answer, int hearMs, int thinkMs, int voiceMs) {
    // RT7 (21-12): in test mode, each command's timing shows on the phone too (and is kept
    // with the test recordings) — to see which step is slow
    if (AsstTest.I.on) {
      String sec(int ms) => (ms / 1000).toStringAsFixed(1);
      final how = answer == 'local' ? 'گوشی' : (answer == 'smart' ? 'مدل' : answer);
      final line = 'شنیدن ${sec(hearMs)} · فهمیدن ${sec(thinkMs)} ($how) · انجام ${sec(voiceMs)} = ${sec(hearMs + thinkMs + voiceMs)} ث';
      Future<void>.delayed(const Duration(milliseconds: 2600), () => tell('⏱ $line', ms: 4000));
      unawaited(AsstTest.I.note('timing\t$hear\t$answer\t$hearMs\t$thinkMs\t$voiceMs'));
    }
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
