import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import 'package:flutter/widgets.dart' show NavigatorState;

import '../app_state.dart';
import '../books.dart';
import '../data.dart';
import '../store/site.dart';
import 'did.dart';
import 'hearing.dart';
import 'jobs.dart' show AsstJobs;
import 'memory.dart';
import 'pointer.dart';
import 'test_mode.dart';
import 'understand.dart';

/// One row in an answer card: a chat, an order or a product.
class AsstItem {
  const AsstItem({required this.title, this.subtitle = '', this.customer, this.channel, this.convId, this.trailing});

  final String title;
  final String subtitle;
  final Customer? customer;
  final Channel? channel;

  /// Tapping the row opens this chat.
  final String? convId;
  final String? trailing;
}

/// Something that changes things (a message to send…): shown first, done only after "yes".
class AsstConfirm {
  AsstConfirm({required this.title, required this.preview, required this.recipients, required this.run, this.yes, this.convIds = const []});

  /// The chats it sends to (R4: helpers fly to their rows when you say yes).
  final List<String> convIds;

  final String title;
  final String preview;
  final List<String> recipients;
  final String? yes;
  final Future<String> Function() run;
}

/// Text the assistant types into a chat's message box (you see it, then say «بفرست»).
class AsstCompose {
  // AS7 (21-12): the command words never stay in the message. [exact] (22-12, AU6): the message
  // was already cut from the sentence word for word — nothing in it is touched
  AsstCompose(this.convId, String text, {this.exact = false}) : text = exact ? text.trim() : AssistantBrain.cleanCompose(text);
  final bool exact;
  final String convId;
  final String text;
}

/// «رسید فلانی رو ثبت کن (و ازش تشکر کن)»: the photo, the order, and whether to thank them.
class AsstReceipt {
  const AsstReceipt({required this.convId, required this.photoId, required this.orderId, required this.thank});
  final String convId;
  final String photoId;
  final String orderId;
  final bool thank;
}

/// Record a voice for a chat (sent by itself after 2 s of quiet), or forward a voice there.
class AsstVoice {
  const AsstVoice(this.convId, {this.fromConv, this.fromMsg});
  final String convId;
  final String? fromConv;
  final String? fromMsg;
  bool get forward => fromMsg != null;
}

class AsstReply {
  AsstReply(this.say, {this.items = const [], this.confirm, this.openConv, this.speech, this.unsure = false, this.compose, this.receipt, this.goTo, this.voice, this.press, this.scroll, this.rewrite, this.back = false, this.presses = const [], this.askOff = false, this.ptt, this.playVoice, this.stopPlay = false, this.toggle, this.tool, this.note = '', this.chips = const [], this.open, this.copy = '', this.studio = false});

  /// C12 (24-12): a job's answer: more under the line, next steps to tap (what it says, what it
  /// means), a page to open, the text «کپی» copies, and whether it belongs in Studio › دستیار.
  final String note;
  final List<(String, String)> chips;
  final void Function(NavigatorState nav)? open;
  final String copy;
  final bool studio;

  /// The next steps of what was just done after your «آره».
  static List<(String, String)> after = const [];

  /// One of the open chat's own tools, straight away: 'tools' | 'invoice' | 'order' | 'payment' |
  /// 'address'. (F1, 22-12: it used to look for the word on screen — and found its own bar.)
  final String? tool;

  /// The second job of the sentence («… و بنویس سلام»), done after this one (22-12, AU7).
  String? next;

  /// G7: a name was looked for and nobody is called that.
  bool notFound = false;

  /// E1 (24-12): the row to press first, if its list is on screen ('order:<id>').
  String? target;


  /// A switch or checkbox on screen by its label, and the state wanted (null = flip) — R1.
  final (String, bool?)? toggle;

  /// Play this voice message (its id) — «ویس آخرشو پخش کن».
  final String? playVoice;
  /// Stop what's playing.
  final bool stopPlay;

  /// Press these on screen one after another («فاکتور بزن» = پیوست → فاکتور).
  final List<String> presses;
  /// «بس کن» on its own: ask «خاموش بشم؟» (never a guess).
  final bool askOff;
  /// Listen only while the pointer is held (true) / always (false).
  final bool? ptt;

  /// Press what's on screen with this label (a button, a row, a Settings page…).
  /// You said yes to a risky press (delete, publish, sign out…).
  bool sure = false;
  final String? press;
  /// 'down' | 'up' | 'top' | 'end'.
  final String? scroll;
  /// The message box's own tools: 'shorter' | 'formal' | 'friendly' | 'better' | 'en' | 'fa'.
  final String? rewrite;
  /// Go back one screen.
  final bool back;

  /// Record (or forward) a voice for a chat.
  final AsstVoice? voice;

  /// Type this into a chat (opened first).
  final AsstCompose? compose;

  /// Register a receipt (read the amount, ask, then do it).
  final AsstReceipt? receipt;

  /// Go to a part of the app: 'chats', 'contacts', 'studio', 'settings', 'orders'.
  final String? goTo;

  /// Not understood (the mascot tilts its head).
  final bool unsure;

  /// One short line on top of the card.
  final String say;

  /// What the assistant says out loud (defaults to [say]).
  final String? speech;
  final List<AsstItem> items;
  final AsstConfirm? confirm;

  /// Open this chat right away.
  final String? openConv;
}

/// Inzo's assistant: understands short Persian / English commands about the
/// inbox, orders and products, on the phone (nothing is sent anywhere to be
/// understood). Anything that changes something comes back as a [AsstConfirm].
class AssistantBrain {
  AssistantBrain(this.store, {this.chatId, bool? fa}) : fa = fa ?? store.isFa;

  final AppState store;

  /// Answer in this language: the one you spoke (not the app's).
  final bool fa;

  /// The chat on screen, if the assistant was opened inside one ("this person").
  final String? chatId;

  /// The chats of the last list shown, for "send them all …" and «دومی».
  static List<String> _lastList = [];
  static List<String> get lastList => _lastList;
  static set lastList(List<String> v) {
    _lastList = v;
    lastListAt = DateTime.now();
  }

  static DateTime lastListAt = DateTime(2000);

  /// The words that led to the last «کدوم؟» (learnt when you pick one).
  static String lastChoiceWords = '';

  /// What the last answer offered ("want the list?"), so a plain "yes" works.
  static String? offer;

  /// «ویس بگیر» outside a chat: the next answer names the chat.
  static bool get pendingVoice => _pendingVoice && DateTime.now().difference(_pendingVoiceAt).inSeconds < 25;
  static set pendingVoice(bool v) {
    _pendingVoice = v;
    _pendingVoiceAt = DateTime.now();
  }

  static bool _pendingVoice = false;
  static DateTime _pendingVoiceAt = DateTime(2000);

  /// X1: «براش بنویس» with nothing after it — the next words are the message for this chat.
  static String? pendingWrite;

  /// The chats offered by the last «کدوم؟», for «اولی / دومی / آخری».
  static List<String> lastChoices = [];
  static DateTime _choicesAt = DateTime(2000);

  /// «کدوم؟» about these chats (from the smart model too): «اولی / دو / آخری» picks one.
  static void choose(List<String> ids, String words) {
    lastChoices = ids;
    _choicesAt = DateTime.now();
    lastChoiceWords = words;
  }

  String t(String f, String e) => fa ? f : e;

  // ───────────── text helpers ─────────────

  static String norm(String s) => s
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll('‌', ' ')
      .replaceAll(RegExp(r'[،,.!؟?«»"]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();

  static bool _any(String s, List<String> words) => words.any((w) => s.contains(w));

  /// How alike two names are (0..1): contains, then shared letters in order.
  static double like(String a, String b) {
    a = norm(a);
    b = norm(b);
    if (a.isEmpty || b.isEmpty) return 0;
    if (a == b) return 1;
    // one name inside the other counts only when the shorter is a real part of it
    // («ن» is inside every name starting with ن — that opened the wrong chat)
    final short = a.length < b.length ? a : b, long = a.length < b.length ? b : a;
    if (short.length >= 3 && long.contains(short)) return 0.6 + 0.3 * (short.length / long.length);
    final d = _lev(a, b);
    return 1 - d / (a.length > b.length ? a.length : b.length);
  }

  /// How alike two names sound, across Persian and Latin letters («سبحان محسنی»
  /// ≈ «SOBHAN MOHSENI», «sobhan_zeynalii»): their consonants, word by word.
  static double sounds(String a, String b) {
    final x = _skel(a), y = _skel(b);
    if (x.isEmpty || y.isEmpty) return 0;
    var total = 0.0;
    for (final w in y) {
      var best = 0.0;
      for (final v in x) {
        final d = _lev(v, w);
        final sc = 1 - d / (v.length > w.length ? v.length : w.length);
        if (sc > best) best = sc;
      }
      total += best;
    }
    final words = total / y.length * 0.95; // a little below an exact match
    // joined, too: «اجر فروش» ≈ «AjorForoush», «sobhan__zeynalii» ≈ «سبحان زینلی»
    final jx = x.join(), jy = y.join();
    if (jx.length < 3 || jy.length < 3) return words;
    final joined = (1 - _lev(jx, jy) / (jx.length > jy.length ? jx.length : jy.length)) * 0.93;
    return joined > words ? joined : words;
  }

  /// Every word of [name] sounds like some word of [sentence] (Persian ⇄ Latin).
  static bool soundsIn(String name, String sentence) {
    final n = _skel(name);
    if (n.isEmpty || n.join().length < 2) return false;
    // the sentence word by word, command words out: «کن», «کنی», «بزن»… are never a name
    // (16-12: «canan» → 'kn' = «کن», so every «… چک کن» opened canan's chat)
    final words = <(String, String)>[];
    for (final w in norm(sentence).split(' ')) {
      if (w.isEmpty || commandWords.contains(w)) continue;
      for (final k in _skel(w)) {
        words.add((w, k));
      }
    }
    if (words.isEmpty) return false;
    for (final a in n) {
      final ok = a.length <= 2
          // a two-letter sound («kn», «sn», «nm») is too common: only the same sound, from a real word
          ? words.any((p) => p.$2 == a && p.$1.length >= 3)
          : words.any((p) => 1 - _lev(a, p.$2) / (a.length > p.$2.length ? a.length : p.$2.length) >= 0.75);
      if (!ok) return false;
    }
    return true;
  }

  /// Verbs and little words of commands: never part of a person's name when matching by sound.
  static const commandWords = {
    'کن', 'کنی', 'کنه', 'کنم', 'کنید', 'کنین', 'کنن', 'بکن', 'بکنی', 'بکنه', 'بکنید', 'کنش', 'بزن', 'بزنی', 'بزنه', 'زدن', 'بده', 'بدی', 'بدین', 'بدید',
    'بگو', 'بگی', 'بگه', 'ببین', 'ببینم', 'بفرست', 'بفرستی', 'برو', 'بری', 'باز', 'بازش', 'بسته', 'ببند', 'بنویس', 'بخون', 'بخونی', 'بشنو', 'چک', 'نشون',
    'رو', 'را', 'به', 'که', 'و', 'یه', 'یک', 'این', 'اون', 'اینو', 'اونو', 'از', 'با', 'تا', 'هم', 'هست', 'نیست', 'چی', 'کی', 'کجا', 'چرا',
    'پیام', 'پیاما', 'پیامها', 'پیامارو', 'چت', 'پیوی', 'دایرکت', 'گفتگو', 'سفارش', 'سفارشا', 'رسید', 'تیک', 'روشن', 'خاموش', 'دوباره', 'لطفا', 'مرسی',
    // 16-12: «چت سوم» opened hesam1 («سوم» ≈ 'sm'): places in a list are never names either
    'اول', 'اولی', 'دوم', 'دومی', 'سوم', 'سومی', 'چهارم', 'چهارمی', 'پنجم', 'پنجمی', 'ششم', 'ششمی', 'هفتم', 'هشتم', 'آخر', 'آخری', 'اخر', 'اخری',
    'آخرین', 'بعدی', 'قبلی', 'بالایی', 'پایینی', 'تب', 'اینستا', 'تلگرام', 'صفحه', 'لیست', 'شماره', 'نفر', 'ردیف',
    // 16-12: «ویس بگیر» opened bagheri («بگیر» ≈ 'bgr'): voice words never names either
    'ویس', 'ویسی', 'ویسش', 'صدا', 'صوتی', 'بگیر', 'بگیرم', 'بگیری', 'بگیره', 'ضبط', 'ضبطش', 'بفرسته', 'بفرستم',
    'براش', 'برای', 'واسه', 'واسش', 'بهش', 'ازش', 'عکس', 'فیلم', 'ویدیو', 'فایل', 'پخش', 'گوش', 'بزار', 'بذار',
  };

  static const _faLat = {
    'ب': 'b', 'پ': 'p', 'ت': 't', 'ث': 's', 'ج': 'j', 'چ': 'ch', 'ح': 'h', 'خ': 'kh', 'د': 'd', 'ذ': 'z', 'ر': 'r', 'ز': 'z', 'ژ': 'zh', 'س': 's',
    'ش': 'sh', 'ص': 's', 'ض': 'z', 'ط': 't', 'ظ': 'z', 'غ': 'gh', 'ف': 'f', 'ق': 'gh', 'ک': 'k', 'گ': 'g', 'ل': 'l', 'م': 'm', 'ن': 'n', 'ه': 'h',
    // 13-12: vowels are vowels (they used to become spaces and names fell apart: «ماهک» → 'hk')
    'ا': 'a', 'آ': 'a', 'أ': 'a', 'إ': 'a', 'ی': 'y', 'ئ': 'y', 'ع': '', 'ء': '', 'ؤ': '', 'ة': 'h',
  };

  static final _faRe = RegExp('[\u0600-\u06FF]');

  /// Words as consonants in Latin letters — how a name SOUNDS, whatever it's written in:
  /// «ماهکو» ≈ «Maahak» ('mk'), «پیدی» ≈ «peadey» ('pd'), «اجر فروش» ≈ «AjorForoush».
  /// Vowels and h dropped (often not heard), double letters once, و is a vowel inside a
  /// word, and the spoken «رو» glued on («ماهکو» = «ماهک رو») is taken off.
  static List<String> skel(String s) => _skel(s);

  static List<String> _skel(String s) {
    final out = <String>[];
    for (var w in norm(s).split(RegExp(r'[\s_.\-@0-9۰-۹]+'))) {
      if (w.isEmpty) continue;
      final fa = _faRe.hasMatch(w);
      if (fa && w.length > 3 && w.endsWith('و') && !w.endsWith('وو')) w = w.substring(0, w.length - 1);
      final b = StringBuffer();
      for (var i = 0; i < w.length; i++) {
        final c = w[i];
        if (c == 'و') {
          if (i == 0) b.write('v');
          continue;
        }
        b.write(_faLat[c] ?? c);
      }
      var x = b.toString().replaceAll('q', 'gh').replaceAll('ph', 'f').replaceAll('ck', 'k').replaceAll(RegExp(r'c(?!h)'), 'k').replaceAll('x', 'ks');
      if (!fa) x = x.replaceAll(RegExp(r'(?<=[aeiou])w|w$'), '').replaceAll('w', 'v');
      x = x.replaceAll(RegExp(r'[^a-z]'), '').replaceAll(RegExp(r'[aeiouyh]'), '').replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
      if (x.length >= 2) out.add(x);
    }
    return out;
  }

  static int _lev(String a, String b) {
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        final x = prev[j] + 1, y = cur[j - 1] + 1, z = prev[j - 1] + cost;
        cur[j] = x < y ? (x < z ? x : z) : (y < z ? y : z);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  /// "since last night" / "today" / "this week"… → the start of that time.
  DateTime? _since(String s) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_any(s, ['دیشب', 'last night'])) return today.subtract(const Duration(hours: 6));
    if (_any(s, ['دیروز', 'yesterday'])) return today.subtract(const Duration(days: 1));
    if (_any(s, ['امروز', 'today'])) return today;
    if (_any(s, ['این هفته', 'هفته', 'week'])) return today.subtract(Duration(days: (today.weekday + 1) % 7));
    if (_any(s, ['این ماه', 'ماه', 'month'])) return today.subtract(const Duration(days: 30));
    return null;
  }

  String _when(DateTime? since) {
    if (since == null) return '';
    final now = DateTime.now();
    final h = now.difference(since).inHours;
    if (h <= 30 && since.hour == 18) return t(' از دیشب', ' since last night');
    if (since.day == now.day && since.month == now.month) return t(' امروز', ' today');
    if (h <= 48) return t(' از دیروز', ' since yesterday');
    if (h <= 24 * 7) return t(' این هفته', ' this week');
    return t(' این ماه', ' this month');
  }

  Conversation? get _chat => chatId == null ? null : store.conversation(chatId!);

  AsstItem _row(Conversation c, {String? sub}) {
    final cust = store.customer(c.customerId);
    final last = c.messages.isEmpty ? null : c.messages.last;
    return AsstItem(
      title: cust.show(fa),
      subtitle: sub ?? (last == null ? '' : last.text.replaceAll('\n', ' ')),
      customer: cust,
      channel: c.channel,
      convId: c.id,
      trailing: last == null ? null : _time(last.at),
    );
  }

  String _time(DateTime at) {
    final now = DateTime.now();
    final m = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final s = now.difference(at).inHours < 24 && at.day == now.day ? m : '${at.month}/${at.day} $m';
    return fa ? faDigits(s) : s;
  }

  String _n(int n) => fa ? faDigits('$n') : '$n';

  // ───────────── understanding ─────────────

  /// "سلام، خوبی؟ … کیا منتظرن؟" → the answer, with a short hello in front.
  /// 0.88.2: personal mode has no orders, receipts or payments: said once, nothing opens.
  AsstReply get _bizOnly => AsstReply(AsstJobs.notHere(fa));

  bool get _me => store.settings.personal;

  static bool shopReply(AsstReply r) =>
      const {'orders', 'orders:paid', 'receipts', 'chats:unpaid', 'chats:mine'}.contains(r.goTo) ||
      (r.goTo ?? '').startsWith('page:order:') ||
      (r.goTo == 'studio' && r.press == 'پیج من') ||
      const {'invoice', 'order', 'payment'}.contains(r.tool) ||
      r.receipt != null;

  AsstReply _handle(String raw) {
    final r = _handle0(raw);
    return _me && shopReply(r) ? _bizOnly : r;
  }

  AsstReply handle(String raw) {
    // AU7: two jobs in one sentence → the first now, the rest right after it
    if (pendingWrite == null) {
      final two = Understand.write(raw, known: _knows, inChat: _chat != null) == null ? Understand.steps(raw) : null;
      if (two != null) {
        final first = _handle(two.$1);
        if (first.unsure) return _handle(raw);
        first.next = two.$2;
        return first;
      }
    }
    return _handle(raw);
  }

  /// AU2 (22-12): what [handle] WOULD answer — nothing is changed, kept, learnt or asked by it
  /// (for guesses made while you're still talking).
  AsstReply peek(String raw) {
    final keep = (_lastList, lastListAt, lastChoiceWords, offer, _pendingVoice, _pendingVoiceAt, pendingWrite, lastChoices, _choicesAt);
    _dry = true;
    try {
      return handle(raw);
    } finally {
      _dry = false;
      _lastList = keep.$1;
      lastListAt = keep.$2;
      lastChoiceWords = keep.$3;
      offer = keep.$4;
      _pendingVoice = keep.$5;
      _pendingVoiceAt = keep.$6;
      pendingWrite = keep.$7;
      lastChoices = keep.$8;
      _choicesAt = keep.$9;
    }
  }

  bool _dry = false;

  void _learn(String words, String convId) {
    if (!_dry && words.isNotEmpty) AsstMemory.I.learnName(words, convId);
  }

  /// Do these words name someone (a customer, or a place in the list)?
  bool _knows(String name) => Hearing.ordinal(name) != null || _named(name, sure: true) != null;

  /// NX3: the heard words as command / message, for the bubble.
  List<(String, bool)> paint(String raw) => Understand.paint(raw, known: _knows, inChat: _chat != null);

  // the usual questions, however they're said («جوابشونو ندادم»، «چند تا پیام مونده»…)
  static final _waitingRe = RegExp(r'(جواب\S*\s*(رو |را )?(ن(ی)?دادم|ندادی|نداده|ندادن|نگرفت)|بی ?جواب|منتظر|پیام\S* (مونده|مانده)|مونده (که|تا)? ?جواب|جواب میخوان|(?:کیا|چند ?نفر) پیام دادن|کی پیام داده|unanswered|waiting|needs (me|you|a reply)|not replied|haven.t replied)');
  static final _unreadRe = RegExp(r'(نخونده|نخوانده|خونده نشده|خوانده نشده|نخوندم|پیام\S* جدید|چند ?تا پیام|unread|new messages)');

  /// «باز کن» is often heard as «بس کن» / «واز کن» / «باس کن» (after a name it's never «stop»).
  /// «بسکان»، «واکن»… → «باز کن» (for tests too).
  static String fixOpen(String s) => _fixOpen(s);

  static String _fixOpen(String s) => s
      .replaceAll(RegExp(r'(?<=\S)\s+(?:بسکان|بسکن|باسکن|بازکن|وازکن|واکن|بازکون|بسکون)$'), ' باز کن')
      .replaceAllMapped(RegExp(r'(\S)\s+(?:بس|باس|واز|باز|بز|پاز|وا)\s*(?:کن|کون|کنید|کنین|کان)$'), (m) => '${m[1]} باز کن');

  /// AS6 (21-12): talk to someone and a command in one breath — «سلام سلام خوبی خوش اومدی،
  /// خب چت اول رو باز کن». The pieces (split at «،», «خب», «خوب», «حالا», «بعد», «پس») that are
  /// greetings / chat with people are dropped; the last piece that is a command is kept.
  static final _chit = RegExp(r'(سلام|خوبی|خوبین|خوش اومدی|خوش آمدی|خوش اومدین|چطوری|چه خبر|مرسی|ممنون|قربونت|عزیزم|بیا تو|بفرمایید|بشین|hello|hi|how are you)');
  static final _cmdLike = RegExp(r'(باز کن|بازش کن|برو|بنویس|بگو|بفرست|بزن|نشون بده|ویس|چت|پیوی|تب|رادار|اینستا|تلگرام|برگرد|دربیا|بخون|پخش|ثبت|آرشیو|سنجاق|منتظر|اولی|دومی|سومی|آخری)');
  static String commandPart(String s) {
    final parts = s.split(RegExp(r'\s*[،,.!؟?]\s*|\s+(?=(?:خب|خوب|حالا|بعد|پس)\s)')).map((p) => p.replaceFirst(RegExp(r'^(?:خب|خوب|حالا|بعد|پس)\s+'), '').trim()).where((p) => p.isNotEmpty).toList();
    if (parts.length < 2) return s;
    final cmdIx = parts.lastIndexWhere((p) => _cmdLike.hasMatch(p));
    if (cmdIx <= 0) return s;
    // only when what comes before is talk (not part of the command, e.g. a message to write)
    final before = parts.sublist(0, cmdIx);
    if (!before.every((p) => _chit.hasMatch(p) && !_cmdLike.hasMatch(p))) return s;
    return parts.sublist(cmdIx).join(' ');
  }

  static const _apps = r'اینستاگرامی?|اینستا|انستا|تلگرام|تلگرم|واتس ?اپ|بله|ایتا|روبیکا|instagram|insta|telegram|whatsapp';
  static final _appTabRe = RegExp('^(?:برو\\s+)?(?:(?:تو|توی|به|روی|سراغ)\\s+)?(?:چت|چتا|چتای|چت ?ها|چت ?های|پیوی ?ها|پیوی ?های|گفتگو ?ها|گفتگو ?های|دایرکت|دایرکت ?ها|دایرکت ?های|پیام ?ها|پیام ?های|تب|لیست)\\s+($_apps)(?:\\s+(?:رو|را))?(?:\\s+(?:باز کن|بازش کن|نشون بده|نشونم بده|بیار|ببینم))?\$');
  static final _helloRe = RegExp(r'(?:^|\s)(?:سلام|درود|خوبی|خوبین|چطوری|مرسی|ممنون|ممنونم|لطفا|عزیزم|جان)(?=\s|$)');

  /// Words for parts of the app: never looked up as a customer's name (F2).
  static const _appWords = {
    'ابزار', 'ابزارها', 'ابزار ها', 'ابزارا', 'پیوست', 'پیوست ها', 'منو', 'منوی', 'تنظیمات', 'جستجو', 'سرچ', 'فیلتر', 'فیلترها', 'گالری', 'دوربین', 'ایموجی', 'میکروفون', 'کیبورد',
    'فاکتور', 'پرداخت', 'آدرس', 'سفارش', 'خلاصه', 'هوش مصنوعی', 'پروفایل', 'مشخصات',
  };

  AsstReply _handle0(String raw) {
    // AU1 (22-12): a message to write is cut off first — nothing in it is ever read as a command
    final w = _write(raw);
    if (w != null) return w;
    // AU3: small talk around the command is dropped (on the raw words: «،» still there)
    var s = Understand.core(_fixOpen(Hearing.fix(norm(commandPart(raw)))));
    // «در رو باز کن مهمون اومد» isn't for me
    if (Understand.talkAfterOpen(s)) return _unsure();
    final place = _bareNames[s] ?? _bareNames[s.replaceFirst(RegExp(r'^(?:لیست|همه)\s+'), '').replaceFirst(RegExp(r'\s+(?:رو|را)?\s*(?:نشون بده|نشونم بده|بیار|ببینم|باز کن)$'), '')];
    if (place != null) return AsstReply(t('باشه', 'OK'), goTo: place);
    // F3 (22-12): «چت اینستا»، «چت‌های اینستا رو باز کن» = that messenger's tab, never a person
    final appTab = _appTabRe.firstMatch(s);
    if (appTab != null) {
      final id = _messenger(appTab[1]!);
      if (id != null) return AsstReply(t('اینم ${Channel.byId(id).nameFa}', 'Here’s ${Channel.byId(id).nameEn}'), goTo: 'chats:$id');
    }
    // F4: «سلام برگرد»، «وی برگرد سلام» — the command counts, the hello around it doesn't
    if (s.split(' ').length <= 5) {
      final bare = s.replaceAll(_helloRe, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (bare != s && RegExp(r'^(?:\S{1,3}\s+)?(?:برگرد|برگرد عقب|عقب|برو عقب|بیا بیرون|برو بالا|برو پایین|برگردون)$').hasMatch(bare)) {
        s = bare.replaceFirst(RegExp(r'^\S{1,3}\s+(?=برگرد|عقب|بیا|برو)'), '');
      }
    }
    // Z (19-12): about the open chat's customer, or one you name («علی چندتا سفارش داشته»)
    final cust = _customerCmd(raw, s);
    if (cust != null) return cust;
    // «همین پی نیما بشیری تو اینستاگرام» = open that chat (13-12, O1) — never a send
    final same = RegExp(r'^(?:همین|همون|اینم|این)\s+((?:پیوی|پی وی|پی|چت|دایرکت)\s+.+)$').firstMatch(s);
    if (same != null) {
      s = same[1]!.replaceFirst(RegExp(r'^پی\s+'), 'پیوی ');
      if (!RegExp(r'(?:باز کن|بازش کن|برو|open)$').hasMatch(s)) s = '$s رو باز کن';
    }
    if (s.isEmpty) return AsstReply(t('چیزی نشنیدم؛ دوباره بگو یا بنویس.', 'I didn’t catch that — say it again or type it.'));
    final offered = offer;
    offer = null;
    if (offered == 'waiting' &&
        (RegExp(r'^(آره|اره|آرره|بله|آری|اوکی|باشه|بگو|حتما|لطفا|yes|yeah|yep|sure|ok|okay|please)( .{0,30})?$').hasMatch(s) ||
            (s.split(' ').length <= 9 && _any(s, ['کیا', 'کیه', 'کی ان', 'کی هستن', 'اسماشون', 'اسمشون', 'اسم ها', 'لیست', 'نشون بده', 'نشونم بده', 'بخون', 'who', 'list', 'show', 'names'])))) {
      return _unanswered('');
    }

    // «آره» right after «منظورت X بود؟»
    if (lastChoices.length == 1 && DateTime.now().difference(_choicesAt).inSeconds < 25 &&
        RegExp(r'^(?:آره|اره|بله|آری|اوهوم|همون|همونه|درسته|yes|yeah|yep)( .{0,12})?$').hasMatch(s)) {
      final id = lastChoices.first;
      final c = store.conversation(id);
      if (c != null) {
        _learn(lastChoiceWords, id);
        lastChoices = [];
        return AsstReply(t('چت ${store.customer(c.customerId).show(true)} رو باز کردم', 'Opened ${store.customer(c.customerId).show(false)}’s chat'), openConv: c.id);
      }
    }
    if (lastChoices.length == 1 && RegExp(r'^(?:نه|نخیر|no|nope)$').hasMatch(s)) {
      lastChoices = [];
      return AsstReply(t('باشه؛ اسمش رو یه بار دیگه بگو', 'OK — say the name once more'));
    }
    // «بس کن» / «بسه» on its own: never a guess — ask (a «باز کن» always has what to open)
    if (RegExp(r'^(?:بس|بسه|بس کن|باس کن|بس کنید|بس دیگه)$').hasMatch(s)) {
      // one tap (or «خاموش شو») turns it off; a misheard «باز کن» must not
      return AsstReply(t('چی رو باز کنم؟ برای خاموش شدن بگو «خاموش شو»', 'Open what? To turn me off say “stop listening”'));
    }
    // listen only while the pointer is held / always
    if (_any(s, ['وقتی نگه داشتم', 'وقتی نگه دارم', 'نگه دارم گوش', 'نگهش دارم گوش', 'push to talk', 'hold to talk'])) {
      return AsstReply(t('باشه؛ فقط وقتی نشانگر رو نگه داری گوش می‌دم', 'OK — I’ll listen only while you hold the pointer'), ptt: true);
    }
    if (_any(s, ['همیشه گوش بده', 'همیشه گوش کن', 'always listen'])) {
      return AsstReply(t('باشه؛ همیشه گوش می‌دم', 'OK — always listening'), ptt: false);
    }
    // «اولی»، «سومی»، «آخری»، «شماره ۲»، «تو این صفحه پیوی سوم رو باز کن»
    final choosing = lastChoices.isNotEmpty && DateTime.now().difference(_choicesAt).inSeconds < 25;
    final ord = Hearing.ordinal(s, bare: choosing || _chat == null);
    if (ord != null) {
      final r = _ordinal(ord, screen: RegExp(r'صفحه|^(?:چت|پیوی|نفر|ردیف)\s').hasMatch(s));
      if (r != null) return r;
      // AS8 (21-12): an ordinal never goes on to name matching («کدوم؟» / «not found»)
      final pos = ord == -1 ? t('آخری', 'the last one') : (fa ? 'شماره‌ی ${faDigits('$ord')}' : 'number $ord');
      return AsstReply(t('$pos رو تو این صفحه پیدا نکردم؛ برو تو لیست چت‌ها و دوباره بگو', 'I can’t see $pos on this screen — go to the chat list and say it again'));
    }
    // «دربیا»، «برو صفحه اصلی»: out of the chat, to the start
    if (RegExp(r'^(?:دربیا|در بیا|بیا بیرون|برو بیرون|برو صفحه اصلی|صفحه اصلی|برو خونه|برو اول برنامه|go home|home)$').hasMatch(s)) {
      return AsstReply(t('باشه', 'OK'), goTo: 'chats');
    }
    // voices in the open chat: «ویس آخرشو پخش کن»، «قطعش کن»
    if (_chat != null && _chat!.messages.isNotEmpty && RegExp(r'(?<![\u0600-\u06FF])(?:ویس|صدا|پیام صوتی)\S*\s*(?:آخر|اخر|قبلی)').hasMatch(s) && RegExp(r'(?:پخش|باز|گوش|بذار|پلی|play)').hasMatch(s)) {
      final v = _chat!.messages.lastWhere((m) => m.kind == MsgKind.voice && !m.mine, orElse: () => _chat!.messages.lastWhere((m) => m.kind == MsgKind.voice, orElse: () => _chat!.messages.last));
      if (v.kind == MsgKind.voice) return AsstReply(t('پخشش می‌کنم', 'Playing it'), playVoice: v.id);
      return AsstReply(t('ویسی اینجا نیست', 'No voice here'));
    }
    if (RegExp(r'^(?:قطعش کن|قطع کن|استپ|بسش کن|نگهش دار|stop)$').hasMatch(s)) return AsstReply('', stopPlay: true);
    // «همون رو باز کن»، «اون چت»: the last chat it opened
    if (RegExp(r'^(?:همون|همین|اون|اونو|همونو)(?:\s+(?:چت|پیوی|یکی))?(?:\s+(?:رو|را))?\s*(?:باز کن|بازش کن|برو توش)$').hasMatch(s)) {
      final last = AsstMemory.I.lastOpened ?? (_lastList.isEmpty ? null : _lastList.first);
      final c = last == null ? null : store.conversation(last);
      if (c != null) return AsstReply(t('اینم ${store.customer(c.customerId).show(true)}', 'Here’s ${store.customer(c.customerId).show(false)}'), openConv: c.id);
      return AsstReply(t('کدوم چت؟ اسمش رو بگو', 'Which chat? Say the name'));
    }
    // in a chat: the box's tools by name («فاکتور بزن»، «آدرس بفرست»، «یه عکس بفرست»)
    if (_chat != null && (!_asks(s) || s.contains('خلاصه'))) {
      final tool = _chatTool(s);
      if (tool != null) return tool;
    }

    // ── voice messages: «ویس بگیر»، «براش ویس بفرست»، «این ویس رو برای علی بفرست» ──
    final waitingVoice = pendingVoice;
    pendingVoice = false;
    final voice = _voiceCmd(s, waitingVoice);
    if (voice != null) return voice;

    // «بعدی» / «اونیکی»: the next chat in the last list I showed
    final step = RegExp(r'^(?:برو\s+)?(?:(?:چت|نفر|پیوی)\s+)?(بعدی|اونیکی|اون یکی|قبلی|next one|next|previous)(?:\s+(?:چت|نفر))?(?:\s+(?:رو|را))?(?:\s+(?:باز کن|بزن))?$|^(?:چت|نفر|پیوی)\s+(بعد|قبل)$').firstMatch(s);
    if (step != null) {
      final back = RegExp('قبل|previous').hasMatch(step[1] ?? step[2]!);
      final ids = _lastList.isNotEmpty ? _lastList : _onScreen();
      final here = chatId ?? AsstMemory.I.lastOpened;
      final at = here == null ? -1 : ids.indexOf(here);
      final to = back ? at - 1 : at + 1;
      final nc = to < 0 || to >= ids.length ? null : store.conversation(ids[to]);
      if (nc == null) return AsstReply(back ? t('این اولیش بود', 'That was the first one') : t('این آخریش بود', 'That was the last one'));
      return AsstReply(t('اینم ${store.customer(nc.customerId).show(fa)}', 'Here’s ${store.customer(nc.customerId).show(fa)}'), openConv: nc.id);
    }
    // «همه‌ی خونده‌نشده‌های اینستا رو خونده کن»
    if (_any(s, ['خونده کن', 'خوانده کن', 'خونده بزن', 'mark as read', 'mark read']) && _any(s, ['همه', 'all'])) {
      final ms = _messenger(s);
      final list = store.conversations.where((c) => c.unread > 0 && !c.archived && (ms == null || c.channel.id == ms)).toList();
      if (list.isEmpty) return AsstReply(t('خونده‌نشده‌ای نیست', 'Nothing unread'));
      final where = ms == null ? '' : t(' ${Channel.byId(ms).nameFa}', ' on ${Channel.byId(ms).nameEn}');
      return AsstReply(
        t('${_n(list.length)} چت$where رو خونده کنم؟', 'Mark ${list.length} chats$where as read?'),
        confirm: AsstConfirm(
          title: t('خونده کردن ${_n(list.length)} چت', 'Mark ${list.length} chats read'),
          preview: list.take(12).map((c) => store.customer(c.customerId).show(fa)).join(fa ? '، ' : ', '),
          recipients: const [],
          yes: t('خونده کن', 'Mark read'),
          run: () async {
            for (final c in list) {
              store.markRead(c);
            }
            return t('خونده شد ✓', 'Done ✓');
          },
        ),
      );
    }

    // «اسکرول کن پایین»، «برو بالا»، «برو آخرش»
    if (_any(s, ['اسکرول', 'بکش پایین', 'بکش بالا', 'برو پایین', 'برو بالا', 'برو اول', 'برو آخر', 'برو ته', 'scroll'])) {
      final dir = _any(s, ['اول', 'top']) ? 'top' : _any(s, ['آخر', 'ته ', 'end', 'bottom']) ? 'end' : _any(s, ['بالا', 'up']) ? 'up' : 'down';
      return AsstReply('', scroll: dir);
    }
    // «برگرد»، «برگرد عقب»
    if (RegExp(r'^(برگرد|برگرد عقب|عقب|برو عقب|بیا بیرون|back|go back)( .{0,12})?$').hasMatch(s) && !_any(s, ['تب', 'اینستا', 'تلگرام', 'همه'])) {
      return AsstReply('', back: true);
    }
    // X3 (19-12): «اسلش ای آی»، «/ai»، «هوش مصنوعی رو بزن» in a chat → the box's /ai, as if tapped
    if (_chat != null && RegExp(r'(?:^|\s)(?:/ai|اسلش\s*(?:ای\s*آی|ai|ایآی|اِی\s*آی|ای‌آی)|اسلش)(?:\s|$)|^(?:ای\s*آی|هوش مصنوعی)\s*(?:رو|را)?\s*(?:بزن|بیار|باز کن)$').hasMatch(s)) {
      return AsstReply(t('باشه', 'OK'), rewrite: 'ai');
    }
    // the box's tools: «رسمی‌ترش کن»، «صمیمی‌ترش کن»، «کوتاه‌ترش کن»، «بهترش کن»، «ترجمه‌ش کن»
    final rw = _any(s, ['رسمی']) ? 'formal'
        : _any(s, ['صمیمی', 'خودمونی', 'دوستانه']) ? 'friendly'
        : _any(s, ['کوتاه']) ? 'shorter'
        : _any(s, ['بهترش', 'بهتر بنویس', 'بهتر کن', 'مرتبش', 'درستش کن', 'مودب']) ? 'better'
        : _any(s, ['انگلیسی کن', 'به انگلیسی']) ? 'en'
        : _any(s, ['فارسی کن', 'به فارسی']) ? 'fa'
        : null;
    if (rw != null && _any(s, ['بنویس', 'کن', 'بکن', 'بشه', 'کنش', 'make', 'rewrite']) && s.split(' ').length <= 5) {
      return AsstReply(t('باشه', 'OK'), rewrite: rw);
    }

    // ── things that change something (asked first, done after "yes") ──
    final go = _goTo(s);
    if (go != null) return go;
    final rec = _registerReceipt(s);
    if (rec != null) return rec;
    final all = _sendToAll(raw, s);
    if (all != null) return all;
    final product = _productHere(s);
    if (product != null) return product;
    if (_chat != null && _any(s, ['آرشیو', 'archive'])) return _archiveHere();

    if (_any(s, ['کمک', 'راهنما', 'چی بلدی', 'چیکار میتونی', 'چی میتونم بگم', 'چی می تونم بگم', 'چی بگم', 'چه کارایی', 'help', 'what can you do'])) return _help();
    // a command we don't have by name: press it on screen by its label («بزن روی ذخیره»، «تیم فروش رو باز کن»)
    // a person: «چت علی رو باز کن»، «پیوی ماک»، «علی چی گفته»
    // something on screen with that name wins over a person's name («برو تو قسمت چت» → «چت‌ها»)
    // Z9 (19-12): receipts — it shows them; YOU confirm (money is never marked paid by the assistant)
    if (RegExp(r'رسید(?:ها|ای|\s*ها)?(?:ش)?\s*(?:رو|را)?\s*(?:نشون بده|نشونم بده|تأیید|تایید|ببینم|باز کن|چک کن)|پرداختش اومد|کارت به کارت(?:ها)?\s*(?:رو)?\s*(?:نشون|ببینم)').hasMatch(s)) {
      return AsstReply(t('اینم رسیدها؛ تأیید با خودته', 'Here are the receipts — you confirm'), goTo: 'receipts');
    }
    final sw = _switch(s);
    if (sw != null) return sw;
    final onScreen = _screenFirst(s);
    if (onScreen != null) return onScreen;
    final who0 = _person(s);
    if (who0 != null) return who0;
    final press = _pressLabel(raw, s);
    if (press != null) return press;
    // ── questions (only when it is one: «چقدر فروختیم؟»، «کیا منتظرن؟» — never from one word in a command) ──
    if (RegExp(r'سفارش\S*(?:\s+(?:ها|های|هام))?\s+(?:ارسال نشده|نفرستاده|باز|باقی مونده)').hasMatch(s)) return _orders(s);
    if (!_asks(s)) {
      final chat0 = _smallTalk(s);
      if (chat0 != null) return chat0;
      // F7: a couple of words with an app's name in them, the verb misheard («بروشنت اینستا»):
      // that tab — at worst you see a list, never a send
      final app = s.split(' ').length <= 3 && !_cmdWord.hasMatch(s) ? _messenger(s) : null;
      if (app != null && RegExp('(?:^|\\s)(?:$_apps)\$').hasMatch(s)) {
        return AsstReply(t('اینم ${Channel.byId(app).nameFa}', 'Here’s ${Channel.byId(app).nameEn}'), goTo: 'chats:$app');
      }
      return _unsure();
    }
    if (_any(s, ['رسید', 'فیش', 'واریز', 'کارت به کارت', 'receipt', 'payment proof'])) return _receipts(s);
    if (_any(s, ['فروش', 'فروخت', 'درآمد', 'sales', 'revenue', 'earned'])) return _sales(s);
    if (_any(s, ['سفارش', 'order'])) return _orders(s);
    if (_any(s, ['موجودی', 'تموم شده', 'چی تموم', 'ناموجود', 'stock', 'out of'])) return _stock(s);
    if (_any(s, ['قیمت', 'price', 'چنده'])) return _price(s);
    // «چرا جواب ندادی؟» is about me, not about customers
    if (_any(s, ['چرا', 'why']) && _any(s, ['جواب نداد', 'جواب ندادی', 'didn’t answer', "didn't answer", 'no answer'])) return _unsure();
    // X4: «لیست کامل رو نشون بده»، «همه‌شون رو نشون بده»، «رادار» → the Radar
    if (RegExp(r'(لیست کامل|کل لیست|همه ?ش(?:ون)? ?(?:رو|را)? (?:نشون|بیار)|بقیه ?ش(?:ون)? ?(?:رو)? ?نشون|رادار|radar|کار ?های? امروز|full list|show all)').hasMatch(s)) {
      return AsstReply(t('اینم کارهای امروز', 'Here are today’s jobs'), goTo: 'radar');
    }
    if (_waitingRe.hasMatch(s)) return _unanswered(s);
    if (_unreadRe.hasMatch(s)) return _unread();
    // hello / thanks (before names, so "حالت" isn't taken for someone)
    final chat = _smallTalk(s);
    if (chat != null) return chat;
    final who = _person(s);
    if (who != null) return who;
    if (_any(s, ['امروز', 'today', 'خلاصه', 'summary', 'چه خبر', 'چخبر', 'چه خبرا', 'what’s new', "what's new"])) return _today();
    return _unsure();
  }

  /// The chat the n-th row means: the «کدوم؟» card while it's showing (or just now), then
  /// a list it just showed, else the rows on this screen. [screen]: «از همین صفحه» — the rows.
  String? _nth(int n, {bool screen = false}) {
    final now = DateTime.now();
    List<String> ids = const [];
    var fromChoices = false;
    if (!screen && lastChoices.isNotEmpty && now.difference(_choicesAt).inSeconds < 25) {
      ids = lastChoices;
      fromChoices = true;
    } else if (!screen && _lastList.isNotEmpty && now.difference(lastListAt).inSeconds < 45) {
      ids = _lastList;
    } else {
      ids = _onScreen();
      if (ids.isEmpty && !screen) ids = _lastList;
    }
    if (ids.isEmpty) return null;
    final i = n == -1 ? ids.length - 1 : n - 1;
    if (i < 0 || i >= ids.length) return null;
    // you picked from «کدوم؟»: those words mean this chat from now on
    if (fromChoices) _learn(lastChoiceWords, ids[i]);
    lastChoices = [];
    return ids[i];
  }

  /// The chats on screen now, top to bottom.
  List<String> _onScreen() => [
        for (final id in AsstTarget.visibleIds('chat:'))
          if (store.conversation(id.substring(5)) != null) id.substring(5),
      ];

  AsstReply? _ordinal(int n, {bool screen = false}) {
    final id = _nth(n, screen: screen);
    if (id == null) return null;
    final c = store.conversation(id);
    if (c == null) return null;
    return AsstReply(t('اینم ${store.customer(c.customerId).show(true)}', 'Here’s ${store.customer(c.customerId).show(false)}'), openConv: c.id);
  }

  /// The box's tools in an open chat, by name: pressed like your finger would.
  // ── Z: the customer ──
  static final _zOrders = RegExp(r'(چند ?تا سفارش|چندتا خرید|چند بار خرید|چقدر خرید|جمع خرید|کی آخرین (?:بار )?خرید|آخرین بار کی خرید|how many orders|how much .*bought)');
  static final _zCall = RegExp(r'(زنگ بزن|زنگ بزنم|تماس بگیر|بهش زنگ|شماره ?ش(?:و|رو)? بگیر|^call\b)');
  static final _zLastOrder = RegExp(r'(سفارش آخر|آخرین سفارش|last order)');
  static final _zAllOrders = RegExp(r'(سفارش ?ها ?ش|سفارشاش|سفارش هاش|his orders|her orders)');
  static final _zStatus = RegExp(r'(وضعیت سفارش|سفارش ?ش کجاست|سفارش ?ش رسیده|سفارش ?ش ارسال شده|order status)');
  static final _zTrackSend = RegExp(r'(کد رهگیری ?ش?(?: رو| را)? بفرست|رهگیری ?ش?(?: رو)? براش بفرست|send (?:the )?tracking)');
  static final _zAddress = RegExp(r'(آدرس ?ش(?: چیه| کجاست| رو بگو| رو بخون)|آدرس ?ش$|what.s (?:his|her) address)');
  static final _zPhone = RegExp(r'(شماره ?ش(?: چیه| رو بگو| رو بخون)|شماره تلفن ?ش|(?:his|her) (?:phone|number))');
  static final _zProfile = RegExp(r'(پروفایل ?ش|مشخصات ?ش|اطلاعات ?ش|صفحه ?ش(?: رو)? باز|profile)');
  static final _zNote = RegExp(r'^(?:یه )?یادداشت (?:بذار|بنویس|کن)\s*(?:که|:)?\s*(.+)$');
  static final _zTag = RegExp(r'^(?:برچسب|تگ|لیبل)\s+(.+?)\s+(?:بزن|بذار|اضافه کن)$|^(.+?)\s+(?:رو )?(?:برچسب|تگ) (?:بزن|کن)$');
  static final _zRemind = RegExp(r'(یادم بنداز|یادآوری کن|یادآوری بذار|remind me)');
  static final _zLastMsg = RegExp(r'(پیام آخر ?ش(?: رو| را)? بخون|آخرین پیام ?ش(?: رو)? بخون|پیام ?ش(?: رو)? بخون|^(?:ببین )?(?:چی گفته|چی نوشته|چی میگه)$|read (?:the|his|her) last message)');

  AsstReply? _customerCmd(String raw, String s) {
    final any = _zOrders.hasMatch(s) || _zCall.hasMatch(s) || _zLastOrder.hasMatch(s) || _zAllOrders.hasMatch(s) || _zStatus.hasMatch(s) ||
        _zTrackSend.hasMatch(s) || _zAddress.hasMatch(s) || _zPhone.hasMatch(s) || _zProfile.hasMatch(s) || _zNote.hasMatch(s) ||
        _zTag.hasMatch(s) || _zRemind.hasMatch(s) || _zLastMsg.hasMatch(s);
    if (!any) return _money(s);
    // the open chat, unless someone else is named
    Conversation? c = _chat;
    if (c == null || RegExp(r'(?:^|\s)(?:به|برای|واسه|سفارش|پروفایل|آدرس|شماره)\s+(?!ش\b)\S{3,}').hasMatch(s) && !_any(s, ['آخر', 'رهگیری'])) {
      c = _named(s) ?? c;
    }
    if (c == null) return null;
    final cu = store.customer(c.customerId);
    if (cu.special != null) return null;
    final who = cu.show(fa);
    if (_me && (_zOrders.hasMatch(s) || _zLastOrder.hasMatch(s) || _zAllOrders.hasMatch(s) || _zTrackSend.hasMatch(s) || _zStatus.hasMatch(s))) return _bizOnly;
    final orders = _me ? <Order>[] : store.ordersOf(cu.id)..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final live = orders.where((o) => o.status != OrderStatus.canceled).toList();
    // Z1 how many / how much
    if (_zOrders.hasMatch(s)) {
      if (live.isEmpty) return AsstReply(t('$who هنوز سفارشی نداشته', '$who has no orders yet'));
      final sum = live.fold<int>(0, (a, o) => a + o.total);
      final last = live.first.createdAt;
      final days = DateTime.now().difference(last).inDays;
      return AsstReply(
        t('$who ${_n(live.length)} سفارش داشته، جمعاً ${money(sum, true)}؛ آخرینش ${days == 0 ? 'امروز' : '${_n(days)} روز پیش'}',
            '$who has ${live.length} order${live.length == 1 ? '' : 's'}, ${money(sum, false)} in all; the last ${days == 0 ? 'today' : '$days days ago'}'),
        items: [for (final o in live.take(4)) AsstItem(title: '#${_n(o.number)} · ${o.status.label(fa)}', subtitle: money(o.total, fa))],
      );
    }
    // Z2 call
    if (_zCall.hasMatch(s)) {
      final ph = cu.phone.trim().isNotEmpty ? cu.phone.trim() : (live.isNotEmpty ? live.first.shipPhone.trim() : '');
      if (ph.isEmpty) return AsstReply(t('شماره‌ی $who رو ندارم؛ می‌خوای ازش بپرسم؟ بگو «شماره‌اش رو بخواه»', 'I don’t have $who’s number — say “ask for the number” and I’ll ask'));
      return AsstReply(t('به $who زنگ بزنم؟', 'Call $who?'),
          confirm: AsstConfirm(title: who, preview: ph, recipients: [who], yes: t('زنگ بزن', 'Call'), run: () async {
            await launchUrl(Uri.parse('tel:${ph.replaceAll(RegExp(r'[^\d+]'), '')}'));
            return t('دارم می‌گیرم…', 'Calling…');
          }));
    }
    // Z3 last order / all orders / profile
    if (_zLastOrder.hasMatch(s)) {
      if (orders.isEmpty) return AsstReply(t('$who هنوز سفارشی نداشته', '$who has no orders yet'));
      final o = orders.first;
      return AsstReply(t('سفارش آخر $who: #${_n(o.number)} · ${o.status.label(true)} · ${money(o.total, true)}', '$who’s last order: #${o.number} · ${o.status.label(false)} · ${money(o.total, false)}'),
          goTo: 'page:order:${o.id}');
    }
    if (_zAllOrders.hasMatch(s) || _zProfile.hasMatch(s)) {
      return AsstReply(t('اینم $who', 'Here’s $who'), goTo: 'page:customer:${cu.id}:${c.id}');
    }
    // Z4 status / tracking
    if (_zTrackSend.hasMatch(s)) {
      final o = orders.where((o) => o.tracking.trim().isNotEmpty).firstOrNull;
      if (o == null) return AsstReply(t('هنوز کد رهگیری‌ای برای $who ثبت نشده', 'No tracking code saved for $who yet'));
      return AsstReply(t('نوشتم؛ بفرستم؟', 'Written — send it?'),
          compose: AsstCompose(c.id, t('کد رهگیری سفارش #${_n(o.number)}: ${o.tracking}', 'Tracking code for order #${o.number}: ${o.tracking}')));
    }
    if (_zStatus.hasMatch(s)) {
      if (orders.isEmpty) return AsstReply(t('$who سفارشی نداره', '$who has no orders'));
      final o = orders.first;
      return AsstReply(t('سفارش #${_n(o.number)} $who: ${o.status.label(true)}${o.tracking.isNotEmpty ? '؛ کد رهگیری ${o.tracking}' : ''}',
          '$who’s order #${o.number}: ${o.status.label(false)}${o.tracking.isNotEmpty ? ' — tracking ${o.tracking}' : ''}'));
    }
    // Z5 address / phone (read; sending goes through a normal «بفرست» with a confirm)
    if (_zAddress.hasMatch(s)) {
      final a = cu.address.trim().isNotEmpty ? cu.address.trim() : (orders.isNotEmpty ? orders.first.shipAddress.trim() : '');
      return AsstReply(a.isEmpty ? t('آدرس $who ثبت نشده', 'No address saved for $who') : t('آدرس $who: $a', '$who’s address: $a'));
    }
    if (_zPhone.hasMatch(s)) {
      final ph = cu.phone.trim().isNotEmpty ? cu.phone.trim() : (orders.isNotEmpty ? orders.first.shipPhone.trim() : '');
      return AsstReply(ph.isEmpty ? t('شماره‌ی $who ثبت نشده', 'No number saved for $who') : t('شماره‌ی $who: ${fa ? faDigits(ph) : ph}', '$who’s number: $ph'));
    }
    // Z10 note / tag / reminder
    final nm = _zNote.firstMatch(s);
    if (nm != null) {
      final text = nm.group(1)!.trim();
      return AsstReply(t('برای $who یادداشت بذارم: «$text»؟', 'Add a note for $who: “$text”?'),
          confirm: AsstConfirm(title: who, preview: text, recipients: const [], yes: t('بذار', 'Add'), run: () async {
            final was = cu.note;
            store.setNote(cu, cu.note.trim().isEmpty ? text : '${cu.note.trim()}\n$text');
            AsstLog.add(t('یادداشت برای $who', 'Note for $who'), undo: () => store.setNote(cu, was));
            return t('یادداشت شد ✓', 'Noted ✓');
          }));
    }
    final tg = _zTag.firstMatch(s);
    if (tg != null) {
      final tag = (tg.group(1) ?? tg.group(2) ?? '').trim();
      if (tag.isEmpty || tag.split(' ').length > 3) return null;
      if (_dry) return AsstReply('…');
      if (AsstTest.I.dry) return AsstReply(t('حالت نمایشی: برچسب «$tag» زده نشد', 'Show-only: tag not added'));
      if (!cu.tags.contains(tag)) {
        store.addTag(cu, tag);
        AsstLog.add(t('برچسب «$tag» به $who', 'Tag “$tag” on $who'), undo: () => store.removeTag(cu, tag));
      }
      return AsstReply(t('برچسب «$tag» رو به $who زدم ✓', 'Tagged $who “$tag” ✓'));
    }
    if (_zRemind.hasMatch(s)) {
      final at = _when2(s);
      if (at == null) return AsstReply(t('کی یادت بندازم؟ مثلاً «فردا ساعت ۱۰» یا «دو ساعت دیگه»', 'When? e.g. “tomorrow at 10” or “in two hours”'));
      final m = RegExp(r'(?:که|بهش بگم|بنویسم)\s+(.+)$').firstMatch(s);
      final text = m == null ? '' : m.group(1)!.trim();
      if (_dry) return AsstReply('…');
      if (AsstTest.I.dry) return AsstReply(t('حالت نمایشی: یادآوری ثبت نشد', 'Show-only: reminder not set'));
      final rc = c, was = c.followUp, wasText = store.followNotes[c.id] ?? '';
      store.remind(c, at, text);
      AsstLog.add(t('یادآوری برای $who', 'Reminder about $who'), undo: () => was == null ? store.unremind(rc) : store.remind(rc, was, wasText));
      final h = '${at.hour}:${at.minute.toString().padLeft(2, '0')}';
      final day = at.day == DateTime.now().day ? t('امروز', 'today') : t('فردا', 'tomorrow');
      return AsstReply(t('باشه؛ $day ساعت ${_n(at.hour)}:${fa ? faDigits(at.minute.toString().padLeft(2, '0')) : at.minute.toString().padLeft(2, '0')} برای $who یادت می‌ندازم', 'OK — I’ll remind you about $who $day at $h'));
    }
    // Z14 the last thing they said
    if (_zLastMsg.hasMatch(s)) {
      final m = c.messages.lastWhere((m) => !m.mine && m.sender != Sender.system && !m.service, orElse: () => Message(id: '', sender: Sender.system, kind: MsgKind.text, text: '', at: DateTime(2000)));
      if (m.id.isEmpty) return AsstReply(t('$who هنوز پیامی نداده', '$who hasn’t written yet'));
      final txt = m.kind == MsgKind.text ? m.text : (m.kind == MsgKind.voice ? t('یه ویس فرستاده', 'sent a voice message') : t('یه فایل فرستاده', 'sent a file'));
      return AsstReply(t('$who نوشته: $txt', '$who wrote: $txt'));
    }
    return null;
  }

  // Z8 (22-12): «تخفیف ۱۰ درصد بده»، «۵۰ هزار تومن تخفیف بده»، «ارسالش رو رایگان کن» on the open
  // chat's unpaid order — asked first, with the new total
  static final _offRe = RegExp(r'(?:تخفیف\s+(\S+)\s*(درصد|٪|%|هزار|تومن|تومان)|(\S+)\s*(درصد|٪|%|هزار(?:\s*(?:تومن|تومان))?|تومن|تومان)\s+تخفیف)');
  static final _freeShipRe = RegExp(r'ارسال(?:ش|شو|ش رو)?\s*(?:رو\s*)?(?:رایگان|مجانی)\s*(?:کن|بزن|حساب کن)');
  static const _numWords = {'پنج': 5, 'ده': 10, 'پونزده': 15, 'پانزده': 15, 'بیست': 20, 'سی': 30, 'چهل': 40, 'پنجاه': 50, 'صد': 100, 'دویست': 200, 'سیصد': 300, 'پونصد': 500, 'پانصد': 500};

  AsstReply? _money(String s) {
    final c = _chat;
    if (c == null || _me) return null;
    final free = _freeShipRe.hasMatch(s);
    final m = free ? null : _offRe.firstMatch(s);
    if (!free && (m == null || !RegExp(r'(?:بده|بزن|کن|حساب کن)$').hasMatch(s))) return null;
    final cu = store.customer(c.customerId);
    final who = cu.show(fa);
    final open = store.ordersOf(cu.id).where((o) => o.status == OrderStatus.pending).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (open.isEmpty) return AsstReply(t('$who سفارش پرداخت‌نشده‌ای نداره؛ اول براش سفارش بساز', '$who has no unpaid order — make one first'));
    final o = open.first;
    var off = o.discount, ship = o.shipFee;
    String what;
    if (free) {
      if (ship == 0) return AsstReply(t('ارسال این سفارش همین الان هم رایگانه', 'Shipping is already free on this order'));
      ship = 0;
      what = t('ارسال رایگان', 'Free shipping');
    } else {
      final word = m![1] ?? m[3]!, unit = m[2] ?? m[4]!;
      final n = int.tryParse(word.replaceAllMapped(RegExp('[۰-۹]'), (d) => '${d[0]!.codeUnitAt(0) - 0x06F0}').replaceAll(RegExp('[,٬]'), '')) ?? _numWords[word];
      if (n == null || n <= 0) return AsstReply(t('چقدر تخفیف؟ مثلاً «۱۰ درصد»', 'How much? e.g. “10 percent”'));
      final pct = RegExp('درصد|٪|%').hasMatch(unit);
      if (pct && n > 100) return AsstReply(t('درصد تخفیف از ۱۰۰ بیشتر نمی‌شه', 'That’s over 100 %'));
      off = pct ? o.itemsTotal * n ~/ 100 : (unit.contains('هزار') ? n * 1000 : n);
      if (off > o.itemsTotal) return AsstReply(t('تخفیف از مبلغ سفارش (${money(o.itemsTotal, true)}) بیشتره', 'More than the order (${money(o.itemsTotal, false)})'));
      what = pct ? t('${_n(n)}٪ تخفیف (${money(off, true)})', '$n% off (${money(off, false)})') : t('${money(off, true)} تخفیف', '${money(off, false)} off');
    }
    final total = o.itemsTotal + ship - off;
    return AsstReply(
      t('$what روی سفارش #${_n(o.number)}؟', '$what on order #${o.number}?'),
      confirm: AsstConfirm(
        title: who,
        preview: t('جمع: ${money(o.total, true)} ← ${money(total, true)}', 'Total: ${money(o.total, false)} → ${money(total, false)}'),
        recipients: const [],
        yes: t('اعمال کن', 'Apply'),
        run: () async {
          final offWas = o.discount, shipWas = o.shipFee;
          store.setOrderMoney(o, discount: off, shipFee: ship);
          AsstLog.add(t('$what · سفارش #${_n(o.number)}', '$what · order #${o.number}'), undo: () => store.setOrderMoney(o, discount: offWas, shipFee: shipWas));
          return t('اعمال شد ✓ جمع جدید ${money(o.total, true)}', 'Done ✓ new total ${money(o.total, false)}');
        },
      ),
    );
  }

  /// «فردا ساعت ۱۰»، «ساعت ۵»، «دو ساعت دیگه»، «نیم ساعت دیگه»، «۲۰ دقیقه دیگه» → when.
  DateTime? _when2(String s) {
    final now = DateTime.now();
    const words = {'یک': 1, 'یه': 1, 'دو': 2, 'سه': 3, 'چهار': 4, 'پنج': 5, 'شش': 6, 'هفت': 7, 'هشت': 8, 'نه': 9, 'ده': 10};
    int? num(String w) => int.tryParse(w) ?? words[w];
    if (RegExp(r'نیم ?ساعت دیگه').hasMatch(s)) return now.add(const Duration(minutes: 30));
    final rel = RegExp(r'(\S+)\s+(ساعت|دقیقه|روز)\s+دیگه').firstMatch(s);
    if (rel != null) {
      final n = num(rel.group(1)!);
      if (n != null) return now.add(rel.group(2) == 'ساعت' ? Duration(hours: n) : rel.group(2) == 'دقیقه' ? Duration(minutes: n) : Duration(days: n));
    }
    final at = RegExp(r'ساعت\s+(\S+?)(?:\s*(?:و|:)\s*(\S+))?(?:\s|$)').firstMatch(s);
    if (at != null) {
      var h = num(at.group(1)!);
      if (h == null) return null;
      final mi = at.group(2) == null ? 0 : (at.group(2) == 'نیم' ? 30 : num(at.group(2)!) ?? 0);
      if (_any(s, ['عصر', 'شب', 'بعدازظهر', 'بعد از ظهر']) && h < 12) h += 12;
      var d = DateTime(now.year, now.month, now.day, h, mi);
      if (_any(s, ['فردا', 'tomorrow'])) {
        d = d.add(const Duration(days: 1));
      } else if (d.isBefore(now)) {
        d = h < 12 && now.hour < 12 + h ? d.add(const Duration(hours: 12)) : d.add(const Duration(days: 1));
      }
      return d;
    }
    if (_any(s, ['فردا', 'tomorrow'])) return DateTime(now.year, now.month, now.day + 1, 10);
    return null;
  }

  AsstReply? _chatTool(String s) {
    final attach = fa ? 'پیوست' : 'Attach';
    String? item, tool;
    if (RegExp(r'^(?:یه\s+)?خلاصه(?:\s*ی|\s*ای)?(?:\s+از)?(?:\s+(?:این|همین))?\s+(?:چت|گفتگو|حرف ?ها\S*|پیام ?ها\S*)(?:\s*(?:رو|را))?(?:\s*(?:بگو|بده|بنویس|بیار|نشون بده|کن))?$|^(?:این (?:چت|گفتگو)\s*(?:رو|را)?\s*)?خلاصه(?: ?ش| ?ش رو| ?شو)? (?:کن|بگو|بده)$').hasMatch(s)) return AsstReply(t('باشه', 'OK'), tool: 'summary');
    if (RegExp(r'^(?:منوی?\s+|لیست\s+)?ابزار(?: ?ها|ا|های? چت)?(?:\s*(?:رو|را))?(?:\s*(?:باز کن|بازش کن|بیار|نشون بده|بزن|ببینم))?$').hasMatch(s.replaceFirst(RegExp(r'^نه\s+'), ''))) return AsstReply(t('باشه', 'OK'), tool: 'tools');
    if (RegExp(r'فاکتور(?:ش|شو|ش رو)?\s*(?:رو\s*)?(?:براش|واسش)?\s*(?:بزن|بفرست|بده|صادر|درست|بساز)|^فاکتور$').hasMatch(s)) {
      tool = 'invoice';
    } else if (RegExp(r'(?:سفارش(?:ش|شو|ش رو)?\s*(?:رو\s*)?(?:ثبت|بزن|بساز|درست)|ثبت سفارش)').hasMatch(s)) {
      tool = 'order';
    } else if (RegExp(r'(?:لینک پرداخت|درخواست پرداخت|پرداخت\s*(?:بفرست|بده|بگیر))').hasMatch(s)) {
      tool = 'payment';
    } else if (RegExp(r'آدرس(?:ش|شو|ش رو)?\s*(?:رو\s*)?(?:ازش)?\s*(?:بفرست|بگیر|بده|بخواه|بپرس)').hasMatch(s)) {
      tool = 'address';
    } else if (RegExp(r'(?:عکس|گالری)\s*(?:بفرست|بذار|انتخاب)').hasMatch(s)) {
      item = t('کتابخانه', 'Library');
    } else if (RegExp(r'فایل\s*(?:بفرست|بذار)').hasMatch(s)) {
      item = t('فایل', 'File');
    } else if (RegExp(r'(?:دوربین|عکس بگیر)').hasMatch(s)) {
      item = t('دوربین', 'Camera');
    }
    if (item != null) return AsstReply(t('باشه', 'OK'), presses: [attach, item]);
    if (tool != null) return AsstReply(t('باشه', 'OK'), tool: tool);
    if (RegExp(r'^(?:جستجو|سرچ|بگرد)(?:\s+کن)?(?:\s+تو(?:ی)? (?:این )?چت)?$').hasMatch(s)) return AsstReply('', press: t('جستجو', 'Search'));
    return null;
  }

  static final _openRe = RegExp(r'^(?:برو تو(?:ی)?|برو به|بزن رو(?:ی)?|کلیک کن رو(?:ی)?|باز کن)\s+(.+)$|^(.+?)\s+(?:رو|را)\s+(?:باز کن|بازش کن|بزن|انتخاب کن)$|^(.+?)\s+(?:باز کن|رو بزن)$');

  /// «برو تو قسمت چت»، «تنظیمات رو باز کن»: a thing on screen by that name (sure enough), pressed.
  AsstReply? _screenFirst(String s) {
    final m = _openRe.firstMatch(s);
    if (m == null) return null;
    var what = (m.group(1) ?? m.group(2) ?? m.group(3) ?? '').trim();
    what = what
        .replaceAll(RegExp(r'^(?:قسمت|بخش|صفحه|صفحه ی|تب|منوی|منو|دکمه|دکمه ی|گزینه|گزینه ی)\s+'), '')
        .replaceAll(RegExp(r'\s+(?:رو|را)$'), '')
        .trim();
    if (what.isEmpty || what.split(' ').length > 5) return null;
    if (_appWords.contains(what)) return AsstReply(t('باشه', 'OK'), press: what);
    final b = AsstScreen.best(what);
    if (b != null && b.$2 >= 0.78) return AsstReply(t('باشه', 'OK'), press: b.$1);
    // 19-12 (video: «دستیار رو باز کن» → «کدوم؟» with customers): the app's own sections
    // by name, even when they aren't on this screen — never a person's name
    final place = _places[what.replaceAll('‌', ' ')];
    if (place != null) return AsstReply(t('باشه', 'OK'), goTo: place.$1, press: place.$2);
    return null;
  }

  /// AU9 (22-12): the app's own places by name alone («رادار», «تنظیمات رو نشون بده»): at once.
  static const _bareNames = <String, String>{
    'رادار': 'radar', 'امروز': 'radar', 'کارهای امروز': 'radar', 'کار های امروز': 'radar', 'کارای امروز': 'radar', 'تنظیمات': 'settings', 'استودیو': 'studio', 'مخاطبین': 'contacts', 'مخاطبا': 'contacts',
    'سفارش ها': 'orders', 'سفارشا': 'orders', 'سفارشام': 'orders', 'سفارشامو': 'orders', 'سفارش هام': 'orders', 'چت ها': 'chats', 'گفتگوها': 'chats', 'گفتگو ها': 'chats',
    'اینستا': 'chats:ig', 'اینستاگرام': 'chats:ig', 'تلگرام': 'chats:tg',
  };

  /// Section name → (home tab, the button inside it to press, if any).
  static const _places = <String, (String, String?)>{
    'دستیار': ('studio', 'دستیار'),
    'دستیار هوشمند': ('studio', 'دستیار'),
    'پیج من': ('studio', 'پیج من'),
    'انتشار': ('studio', 'انتشار'),
    'استودیو': ('studio', null),
    'تنظیمات': ('settings', null),
    'مخاطبین': ('contacts', null),
    'مخاطبا': ('contacts', null),
    'سفارش ها': ('orders', null),
    'سفارشا': ('orders', null),
    'رادار': ('radar', null),
    'امروز': ('radar', null),
    'کارهای امروز': ('radar', null),
    'کار های امروز': ('radar', null),
    'چت ها': ('chats', null),
    'گفتگو ها': ('chats', null),
  };

  static final _onOffRe = RegExp(r'^(.+?)\s+(?:رو|را|و)?\s*(روشن|خاموش|فعال|غیرفعال|غیر فعال)\s*(?:کن|بکن|بشه|شه)$');
  static final _tickRe = RegExp(r'^تیک\s*(?:ِ|ی)?\s*(.+?)\s+(?:رو|را)?\s*(بزن|بردار)$|^(.+?)\s+(?:رو|را)\s+تیک\s*(بزن|بردار)$');

  /// «حالت شب رو روشن کن»، «تیک ارسال رایگان رو بزن» (R1): a switch or checkbox on screen.
  AsstReply? _switch(String s) {
    final m = _onOffRe.firstMatch(s);
    if (m != null) {
      final what = m.group(1)!.replaceAll(RegExp(r'^(?:گزینه|گزینه ی|سوییچ|دکمه)\s+'), '').trim();
      if (what.isEmpty || what.split(' ').length > 5) return null;
      final on = !RegExp(r'خاموش|غیر').hasMatch(m.group(2)!);
      return AsstReply(t('باشه', 'OK'), toggle: (what, on));
    }
    final k = _tickRe.firstMatch(s);
    if (k != null) {
      final what = (k.group(1) ?? k.group(3) ?? '').trim();
      if (what.isEmpty || what.split(' ').length > 5) return null;
      return AsstReply(t('باشه', 'OK'), toggle: (what, (k.group(2) ?? k.group(4)) == 'بزن'));
    }
    return null;
  }

  static final _cmdWord = RegExp(r'(بفرست|بنویس|بگو|پیام|ویس|زنگ|حذف|پاک|قطع|خارج|پست|استوری|وصل|send|write|delete)');

  /// Is this a question (or a «show me»), not a command?
  bool _asks(String s) =>
      s.contains('؟') ||
      s.contains('?') ||
      _any(s, ['چی تموم', 'چقدر', 'چند', 'کیا', 'کی ', 'کدوم', 'چی شد', 'چه خبر', 'چخبر', 'نشون بده', 'نشونم بده', 'بگو ببینم', 'لیست', 'خلاصه', 'گزارش', 'how much', 'how many', 'who', 'which', 'show me', 'list', 'summary', 'report']) ||
      RegExp(r'^(فروش|سفارش|رسید|موجودی|منتظر|جواب نداده|نخونده)\S*( امروز| دیروز| این هفته)?$').hasMatch(s) ||
      _waitingRe.hasMatch(s) && s.split(' ').length <= 5;

  /// Words that mean «press it»: «بزن روی X»، «X رو بزن»، «X رو باز کن» (when X isn't a chat or a tab).
  static final _pressRe = RegExp(r'^(?:بزن رو(?:ی)?|کلیک کن رو(?:ی)?|برو تو(?:ی)?|برو به|باز کن)\s+(.+?)$|^(.+?)\s+(?:رو|را)\s+(?:بزن|باز کن|بازش کن|انتخاب کن|کلیک کن|لمس کن)$');

  AsstReply? _pressLabel(String raw, String s) {
    final m = _pressRe.firstMatch(s);
    if (m == null) return null;
    final what = (m.group(1) ?? m.group(2) ?? '').trim();
    if (what.isEmpty || what.split(' ').length > 5) return null;
    return AsstReply(t('باشه', 'OK'), press: what);
  }

  /// Hello / how are you / thanks / who are you — a short, friendly answer
  /// (plus who's waiting, since that's what you'd want to know next).
  AsstReply? _smallTalk(String s) {
    if (s.split(' ').length > 7) return null;
    final greet = _any(s, ['سلام', 'درود', 'صبح بخیر', 'عصر بخیر', 'شب بخیر']) || RegExp(r'^(hi|hello|hey|good (morning|afternoon|evening))\b').hasMatch(s);
    final how = _any(s, ['چطوری', 'چطوره', 'خوبی', 'حالت', 'چه طوری', 'how are you', 'how is it going', 'how’s it going', "how's it going"]);
    final thanks = _any(s, ['مرسی', 'ممنون', 'دمت گرم', 'قربونت', 'thanks', 'thank you']);
    final who = _any(s, ['کی هستی', 'تو کی', 'اسمت', 'who are you', 'your name']);
    if (!(greet || how || thanks || who)) return null;
    if (who) {
      if (_me) return AsstReply(t('من دستیار اینزوام. پیام‌هات رو پیدا می‌کنم، چت‌ها رو باز می‌کنم و هر چی بگی برات می‌نویسم.', 'I’m Inzo’s assistant. I find your messages, open your chats and write what you say.'));
      return AsstReply(t('من دستیار اینزوام. پیام‌ها، رسیدها و فروشت رو پیدا می‌کنم و از طرفت به مشتری‌ها جواب می‌دم.', 'I’m Inzo’s assistant. I find your messages, receipts and sales, and reply to customers for you.'));
    }
    if (thanks && !greet && !how) return AsstReply(t('خواهش می‌کنم! کار دیگه‌ای هست؟', 'You’re welcome! Anything else?'));
    // a short hello — no report tacked on (that felt random)
    return AsstReply(how ? t('سلام! خوبم، مرسی. بگو چی کار کنم', 'Hi! I’m good — what should I do?') : t('سلام! بگو چی کار کنم', 'Hi! What should I do?'));
  }

  /// Not understood: say so in one line, with a few things to try.
  AsstReply _unsure() {
    final h = _help();
    return AsstReply(
      t('این یکی رو هنوز بلد نیستم. مثلاً بپرس:', 'I can’t do that one yet. Try:'),
      speech: t('این یکی رو هنوز بلد نیستم.', 'I can’t do that one yet.'),
      items: h.items.take(3).toList(),
      unsure: true,
    );
  }

  // ── reports ──

  AsstReply _unanswered(String s) {
    final since = _since(s);
    final list = store.sortedConversations.where((c) {
      if (c.archived || c.muted || !c.isPrivate || c.kind == 'saved') return false;
      final last = c.messages.isEmpty ? null : c.messages.lastWhere((m) => m.sender != Sender.system && !m.service, orElse: () => c.messages.last);
      if (last == null || last.mine) return false;
      if (since != null) return !last.at.isBefore(since);
      return store.needsYou(c);
    }).toList();
    lastList = list.map((c) => c.id).toList();
    if (list.isEmpty) return AsstReply(t('هیچ پیامی${_when(since)} بی‌جواب نمونده ✓', 'Nothing${_when(since)} is waiting for a reply ✓'));
    // X4 (19-12): the whole list is on the Radar — opened there, not 4 rows on a card
    return AsstReply(
      t('${_n(list.length)} نفر${_when(since)} منتظر جوابن؛ همه‌شون تو «امروز»ن', '${list.length} ${list.length == 1 ? 'person is' : 'people are'} waiting for a reply${_when(since)} — all of them here'),
      goTo: 'radar',
    );
  }

  AsstReply _unread() {
    final list = store.sortedConversations.where((c) => !c.archived && !c.muted && c.isPrivate && c.unread > 0).toList();
    lastList = list.map((c) => c.id).toList();
    if (list.isEmpty) return AsstReply(t('پیام خوانده‌نشده‌ای نداری ✓', 'No unread messages ✓'));
    final total = list.fold<int>(0, (a, c) => a + c.unread);
    return AsstReply(t('${_n(total)} پیام خوانده‌نشده از ${_n(list.length)} نفر', '$total unread from ${list.length} ${list.length == 1 ? 'person' : 'people'}'),
        items: [for (final c in list.take(12)) _row(c)]);
  }

  AsstReply _receipts(String s) {
    if (_me) return _bizOnly;
    final since = _since(s) ?? DateTime.now().subtract(const Duration(days: 2));
    final rows = <AsstItem>[];
    final ids = <String>[];
    for (final c in store.sortedConversations) {
      if (c.archived || !c.isPrivate) continue;
      final pics = c.messages.where((m) => m.sender == Sender.customer && m.kind == MsgKind.photo && !m.at.isBefore(since)).toList();
      if (pics.isEmpty) continue;
      ids.add(c.id);
      rows.add(_row(c, sub: t('${_n(pics.length)} عکس فرستاده · ${_time(pics.last.at)}', '${pics.length} photo${pics.length == 1 ? '' : 's'} · ${_time(pics.last.at)}')));
    }
    lastList = ids;
    if (rows.isEmpty) return AsstReply(t('کسی${_when(since)} عکس یا رسیدی نفرستاده', 'Nobody sent a photo or receipt${_when(since)}'));
    return AsstReply(t('${_n(rows.length)} نفر${_when(since)} عکس فرستادن (احتمالاً رسید)', '${rows.length} ${rows.length == 1 ? 'person' : 'people'} sent photos${_when(since)} (likely receipts)'),
        items: rows.take(12).toList());
  }

  AsstReply _sales(String s) {
    if (_me) return _bizOnly;
    final since = _since(s) ?? DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    final list = store.orders.where((o) => o.status != OrderStatus.canceled && !o.createdAt.isBefore(since)).toList();
    final sum = Books.sold(store.orders, since);
    final open = list.where((o) => o.status == OrderStatus.pending).length;
    final label = _when(since).trim();
    if (list.isEmpty && sum == 0) return AsstReply(t('${label.isEmpty ? 'امروز' : label} سفارشی ثبت نشده', 'No orders ${label.isEmpty ? 'today' : label}'));
    return AsstReply(
      t('فروش ${label.isEmpty ? 'امروز' : label}: ${money(sum, true)} از ${_n(list.length)} سفارش', 'Sales ${label.isEmpty ? 'today' : label}: ${money(sum, false)} from ${list.length} order${list.length == 1 ? '' : 's'}') +
          (open == 0 ? '' : t('؛ ${_n(open)} تاش هنوز پرداخت نشده', '; $open not paid yet')),
      items: [
        for (final o in list.take(10))
          AsstItem(
            title: '#${_n(o.number)} · ${store.customer(o.customerId).show(fa)}',
            subtitle: o.items.map((i) => i.show(fa)).join(t('، ', ', ')),
            customer: store.customer(o.customerId),
            trailing: money(o.total, fa),
          ),
      ],
    );
  }

  AsstReply _orders(String s) {
    final open = store.orders.where((o) => o.status == OrderStatus.pending || o.status == OrderStatus.paid).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (_any(s, ['فروش', 'sales'])) return _sales(s);
    if (open.isEmpty) return AsstReply(t('سفارش باز یا ارسال‌نشده‌ای نداری ✓', 'No open or unshipped orders ✓'));
    // Z12: more than a card holds → the orders screen, paid (ready to ship) first
    if (open.length > 4) return AsstReply(t('${_n(open.length)} سفارش هنوز ارسال نشده؛ اینم لیستشون', '${open.length} orders not shipped yet — here they are'), goTo: 'orders:paid');
    return AsstReply(
      t('${_n(open.length)} سفارش هنوز ارسال نشده', '${open.length} order${open.length == 1 ? '' : 's'} not shipped yet'),
      items: [
        for (final o in open.take(12))
          AsstItem(
            title: '#${_n(o.number)} · ${store.customer(o.customerId).show(fa)}',
            subtitle: '${o.status.label(fa)} · ${o.items.map((i) => i.show(fa)).join(t('، ', ', '))}',
            customer: store.customer(o.customerId),
            trailing: money(o.total, fa),
          ),
      ],
    );
  }

  List<SiteProduct> get _products => store.products.where((p) => p.active).toList();

  SiteProduct? _findProduct(String s) {
    SiteProduct? best;
    var score = 0.0;
    for (final p in _products) {
      final words = norm(p.name).split(' ').where((w) => w.length > 1);
      var sc = s.contains(norm(p.name)) ? 1.0 : 0.0;
      for (final w in words) {
        if (s.contains(w)) sc += 0.4;
      }
      if (sc > score) {
        score = sc;
        best = p;
      }
    }
    return score >= 0.4 ? best : null;
  }

  AsstReply _stock(String s) {
    if (_me) return _bizOnly;
    if (_products.isEmpty) return AsstReply(t('هنوز محصولی تو فروشگاهت ثبت نکردی', 'You haven’t added any products yet'));
    final one = _findProduct(s);
    if (one != null) {
      return AsstReply(t('موجودی «${one.name}»: ${_n(one.totalStock)}', '“${one.name}” stock: ${one.totalStock}'),
          items: [for (final v in one.variants) if (v.$1.isNotEmpty || v.$2.isNotEmpty) AsstItem(title: [v.$1, v.$2].where((x) => x.isNotEmpty).join(' · '), trailing: _n(one.stockOf(v.$1, v.$2)))]);
    }
    final low = _products.where((p) => p.totalStock <= 2).toList()..sort((a, b) => a.totalStock.compareTo(b.totalStock));
    if (low.isEmpty) return AsstReply(t('موجودی همه‌ی محصول‌ها خوبه ✓', 'Every product is well stocked ✓'));
    return AsstReply(t('${_n(low.length)} محصول تموم شده یا رو به اتمامه', '${low.length} product${low.length == 1 ? ' is' : 's are'} out or nearly out'),
        items: [for (final p in low.take(12)) AsstItem(title: p.name, subtitle: money(p.price, fa), trailing: p.totalStock == 0 ? t('تموم', 'Out') : _n(p.totalStock))]);
  }

  AsstReply _price(String s) {
    if (_me) return _bizOnly;
    final p = _findProduct(s);
    if (p == null) return AsstReply(t('محصولش رو پیدا نکردم؛ اسمش رو کامل‌تر بگو', 'I couldn’t find that product — say its name more fully'));
    return AsstReply(t('قیمت «${p.name}»: ${money(p.price, true)}', '“${p.name}”: ${money(p.price, false)}'),
        items: [AsstItem(title: p.name, subtitle: t('موجودی ${_n(p.totalStock)}', 'Stock ${p.totalStock}'), trailing: money(p.price, fa))]);
  }

  /// "Sara's messages", "open the chat with Ali", "what did Reza say".
  AsstReply? _person(String s0) {
    // on the list, a full name by itself («علی رضایی») = that chat
    if (_chat == null) {
      for (final c in store.sortedConversations.take(400)) {
        if (!c.isPrivate || c.kind == 'saved') continue;
        final cu = store.customer(c.customerId);
        if (cu.special == null && s0.length >= 4 && s0.contains(' ') && {norm(cu.name), norm(cu.nameEn)}.contains(s0)) {
          return AsstReply(t('چت ${cu.show(true)} رو باز کردم', 'Opened ${cu.show(false)}’s chat'), openConv: c.id);
        }
      }
    }
    // «… تو اینستاگرام / توی تلگرام»: only that messenger, and those words aren't part of the name
    final only = _messenger(s0);
    final s = s0.replaceAll(RegExp(r'\s*(?:تو|توی|در|از|on|in)\s+(?:اینستاگرام|اینستا|انستا|تلگرام|تلگرم|واتس اپ|واتساپ|بله|ایتا|روبیکا|instagram|insta|telegram|whatsapp)'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final asks = _any(s, ['پیام', 'چت', 'گفتگو', 'چی گفته', 'چی نوشته', 'برو', 'باز کن', 'بازش کن', 'پیوی', 'پی وی', 'دایرکت', 'بیار', 'پیدا کن', 'message', 'chat', 'open', 'what did', 'said']);
    if (!asks) return null;
    // what was learnt for this account first (the words you use for someone, your corrections)
    final memId = AsstMemory.I.chatFor(s);
    Conversation? best = memId == null ? null : store.conversation(memId);
    var score = best == null ? 0.0 : 2.0;
    if (best != null && only != null && best.channel.id != only) {
      best = null;
      score = 0;
    }
    for (final c in store.sortedConversations.take(400)) {
      if (c.kind == 'saved') continue; // your own Saved Messages: its name is made of everyday words
      if (only != null && c.channel.id != only) continue;
      final cust = store.customer(c.customerId);
      if (cust.special != null) continue;
      for (final name in {cust.name, cust.nameEn, if (cust.handle != null) cust.handle!}) {
        final n = norm(name);
        if (n.length < 2 || _common.contains(n)) continue;
        var sc = _hasWord(s, n) ? 1.0 : 0.0;
        if (sc == 0) {
          for (final w in n.split(' ')) {
            if (w.length > 2 && !_common.contains(w) && _hasWord(s, w)) sc = sc < 0.7 ? 0.7 : sc;
          }
        }
        // said in Persian, written in Latin («نیلوفر سلیمیان» ≈ «niloofar salimian»)
        if (sc == 0 && n.length >= 3 && soundsIn(name, s)) sc = 0.65;
        if (sc > 0) sc += AsstMemory.I.opens(c.id).clamp(0, 20) / 1000; // a tie goes to who you open most
        if (sc > score) {
          score = sc;
          best = c;
        }
      }
    }
    // «چت علی اینستا» while Ali writes on Telegram: the person counts, not a list of strangers
    if (best == null && only != null) {
      final bare = s.replaceAll(RegExp('(?:^|\\s)(?:$_apps)(?=\\s|\$)'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final r = bare.isEmpty || _messenger(bare) != null ? null : _person(bare);
      if (r != null) return r;
    }
    final opening = _any(s, ['باز کن', 'بازش کن', 'برو پیش', 'برو سراغ', 'برو تو', 'برو توی', 'برو به چت', 'چت ', 'پیوی', 'پی وی', 'دایرکت', 'open']);
    if (best == null && opening) {
      // nothing matched word for word: the closest names (written or as they sound), best first
      final phrase = s
          .replaceAll(RegExp(r'(رو|را)?\s*(باز کن|بازش کن|بیار بالا|بیار|نشون بده|نشونم بده|ببینم|برو پیش|برو سراغ|برو تو|برو توی|برو به|چت|پیوی|پی وی|دایرکت|گفتگو|open|chat)'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (phrase.length >= 2) {
        final ranked = <(Conversation, double)>[];
        final sure = <String>{}; // alike enough by itself (not only because it's on screen)
        for (final c in store.sortedConversations.take(400)) {
          if (c.kind == 'saved' || !c.isPrivate) continue;
          if (only != null && c.channel.id != only) continue;
          final cu = store.customer(c.customerId);
          if (cu.special != null) continue;
          var sc = 0.0;
          for (final n in {cu.name, cu.nameEn, if (cu.handle != null) cu.handle!}) {
            if (norm(n).length < 3) continue;
            // AU8: a name of one or two consonants («ژاله» → 'zl') says too little to go by sound
            final short = _skel(phrase).join().length < 3;
            final snd = sounds(n, phrase);
            final v = [like(n, phrase), short && snd < 0.9 ? 0.0 : snd, like(n.split(' ').first, phrase)].reduce((a, b) => a > b ? a : b);
            if (v > sc) sc = v;
          }
          if (sc >= 0.72) sure.add(c.id);
          // on screen now: that's very likely the one you mean (13-12)
          if (AsstTarget.rectOf('chat:${c.id}') != null) sc += 0.12;
          if (sc >= 0.55) ranked.add((c, sc + AsstMemory.I.opens(c.id).clamp(0, 20) / 1000));
        }
        ranked.sort((a, b) => b.$2.compareTo(a.$2));
        // only the close ones (never a list of strangers)
        if (ranked.isNotEmpty) ranked.removeWhere((r) => r.$2 < ranked.first.$2 - 0.15);
        if (ranked.isNotEmpty && sure.contains(ranked.first.$1.id) && (ranked.length == 1 || ranked.first.$2 - ranked[1].$2 >= 0.08)) {
          best = ranked.first.$1;
        } else if (ranked.isNotEmpty) {
          // a few close ones: show them (tap one, or say its name again)
          lastChoices = [for (final r in ranked.take(3)) r.$1.id];
          _choicesAt = DateTime.now();
          lastChoiceWords = phrase;
          // only one: «منظورت X بود؟» (13-12, O3), «آره» opens it
          if (ranked.length == 1) {
            final only1 = ranked.first.$1;
            final nm = store.customer(only1.customerId).show(fa);
            return AsstReply(
              t('منظورت «$nm» بود؟ بگو «آره» یا بزن روش', 'Did you mean “$nm”? Say “yes” or tap it'),
              items: [AsstItem(title: nm, subtitle: fa ? only1.channel.nameFa : only1.channel.nameEn, customer: store.customer(only1.customerId), channel: only1.channel, convId: only1.id)],
            );
          }
          return AsstReply(
            t('کدوم؟ بگو «اولی، دومی…» یا بزن روش', 'Which one? Say “first, second…” or tap it'),
            items: [
              for (final r in ranked.take(3))
                AsstItem(title: store.customer(r.$1.customerId).show(fa), subtitle: fa ? r.$1.channel.nameFa : r.$1.channel.nameEn, customer: store.customer(r.$1.customerId), channel: r.$1.channel, convId: r.$1.id),
            ],
          );
        } else {
          // never a stranger: ask once, short
          return AsstReply(t('«$phrase»؟ پیداش نکردم — اسمش رو یه بار دیگه بگو یا بزن روش', '“$phrase”? Not found — say the name again or tap it'))..notFound = true;
        }
      }
    }
    if (best == null) return null;
    final c = best;
    final cust = store.customer(c.customerId);
    // «چت علی رو باز کن» / «برو تو چت علی»: open it (the assistant stays on)
    if (_any(s, ['باز کن', 'بازش کن', 'بیار', 'رو ببینم', 'رو نشون', 'رو پیدا کن', 'برو صفحه', 'برو چت', 'برو پیش', 'برو سراغ', 'برو تو', 'برو توی', 'برو به چت', 'پیوی', 'پی وی', 'دایرکت', 'open']) || s.startsWith('چت ')) {
      return AsstReply(t('چت ${cust.show(true)} رو باز کردم', 'Opened ${cust.show(false)}’s chat'), openConv: c.id);
    }
    final msgs = c.messages.where((m) => m.sender != Sender.system).toList();
    final tail = msgs.length > 4 ? msgs.sublist(msgs.length - 4) : msgs;
    lastList = [c.id];
    return AsstReply(
      t('آخرین پیام‌ها با ${cust.show(true)}', 'Latest with ${cust.show(false)}'),
      items: [
        for (final m in tail)
          AsstItem(
            title: m.mine ? t('تو', 'You') : cust.show(fa),
            subtitle: m.text.replaceAll('\n', ' '),
            customer: m.mine ? null : cust,
            convId: c.id,
            trailing: _time(m.at),
          ),
      ],
    );
  }

  AsstReply _today() {
    final (incoming, bot, waiting) = store.todayStats();
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    if (_me) {
      return AsstReply(
        t('امروز تا الان', 'Today so far'),
        speech: t('امروز ${_n(incoming)} پیام برات اومده و ${_n(waiting)} نفر منتظر جوابتن.', 'Today: $incoming messages, $waiting waiting for you.'),
        items: [
          AsstItem(title: t('پیام‌های رسیده', 'Messages received'), trailing: _n(incoming)),
          AsstItem(title: t('منتظر تو', 'Waiting for you'), trailing: _n(waiting)),
        ],
      );
    }
    final orders = store.orders.where((o) => o.status != OrderStatus.canceled && !o.createdAt.isBefore(day)).toList();
    final sum = Books.sold(store.orders, day);
    return AsstReply(
      t('امروز تا الان', 'Today so far'),
      speech: t('امروز ${_n(incoming)} پیام از مشتری‌ها اومده، ${_n(waiting)} نفر منتظر تو هستن، و ${_n(orders.length)} سفارش داشتی.',
          'Today: $incoming customer messages, $waiting waiting for you, and ${orders.length} orders.'),
      items: [
        AsstItem(title: t('پیام مشتری‌ها', 'Customer messages'), trailing: _n(incoming)),
        AsstItem(title: t('جواب خودکار', 'Answered automatically'), trailing: _n(bot)),
        AsstItem(title: t('منتظر تو', 'Waiting for you'), trailing: _n(waiting)),
        AsstItem(title: t('فروش', 'Sales'), subtitle: t('${_n(orders.length)} سفارش', '${orders.length} orders'), trailing: money(sum, fa)),
      ],
    );
  }

  /// Words that are in names but also in every sentence («پیام‌های ذخیره‌شده», «پشتیبانی»…).
  static const _common = {
    'پیام', 'پیامها', 'پیام ها', 'های', 'ها', 'چت', 'گفتگو', 'مشتری', 'ذخیره', 'شده', 'saved', 'messages', 'message', 'chat', 'support',
    'پشتیبانی', 'فروشگاه', 'shop', 'store', 'new', 'جدید', 'آقا', 'خانم', 'admin', 'ادمین', 'the', 'and', 'my', 'من', 'تو', 'رو', 'به', 'برای',
  };

  /// [w] as a whole word in [s] (so «علی» isn't found inside «عالی»).
  static bool _hasWord(String s, String w) => RegExp('(^|\\s)${RegExp.escape(w)}(\\s|\$|رو|ه|و)').hasMatch(s);

  /// The chat whose person is named in [s] (whole words; never Saved Messages).
  /// [sure]: only a name really said (a whole word, or the same sound) — not a rough guess.
  /// The chat this name is surely about (null = nobody, or not sure).
  Conversation? named(String name) => _named(norm(name), sure: true);

  Conversation? _named(String s, {bool sure = false}) {
    Conversation? best;
    var score = 0.0;
    // V5 (16-12): what's on the screen now comes first, and a guess by sound alone is only
    // trusted for a chat you can see (a misheard word never opens someone from far down)
    final seen = {for (final id in AsstTarget.visibleIds('chat:')) id.substring(5)};
    for (final c in store.sortedConversations.take(400)) {
      if (c.kind == 'saved' || !c.isPrivate) continue;
      final cust = store.customer(c.customerId);
      if (cust.special != null) continue;
      for (final name in {cust.name, cust.nameEn, if (cust.handle != null) cust.handle!}) {
        final n = norm(name);
        if (n.length < 2 || _common.contains(n)) continue;
        var sc = _hasWord(s, n) ? 1.0 : 0.0;
        if (sc == 0) {
          for (final w in n.split(' ')) {
            if (w.length > 2 && !_common.contains(w) && _hasWord(s, w)) sc = 0.7;
          }
        }
        if (sc == 0 && soundsIn(name, s)) sc = seen.isEmpty || seen.contains(c.id) ? 0.6 : 0.4; // said in Persian, written in Latin (or the other way)
        if (sc > 0 && seen.contains(c.id)) sc += 0.15;
        if (sc > score) {
          score = sc;
          best = c;
        }
      }
    }
    return score < (sure ? 0.6 : 0.5) ? null : best;
  }

  /// R9 (16-12): while you're still talking — the chat a half-said command is clearly about
  /// («پیوی سبحان…», «به سبحان بگو…»), so the pointer can start toward it. Null when unsure;
  /// nothing is pressed from this, the finished sentence decides.
  String? earlyChat(String said) {
    final s = norm(said);
    if (s.split(' ').length < 2) return null;
    // a place in the list («چت سوم…») or a tab is never a person
    if (RegExp(r'(^|\s)(اول|دوم|سوم|چهارم|پنجم|ششم|آخر|اخر|تب)(ی|ین)?(\s|$)').hasMatch(s)) return null;
    if (!RegExp(r'(^|\s)(پیوی|پی وی|دایرکت|چت|باز|به|برو)(\s|$)').hasMatch(s)) return null;
    final c = _named(s);
    return c?.id;
  }

  // «برو سفارش‌ها» / «برو تنظیمات»…
  /// A messenger named in what was said ('tg', 'ig'…), or null.
  String? _messenger(String s) => _any(s, ['تلگرام', 'تلگرم', 'تلگراف', 'تلگ', 'telegram']) ? 'tg'
      : _any(s, ['اینستا', 'انستا', 'اینستاگرم', 'استا', 'دایرکت', 'instagram', 'insta']) ? 'ig'
      : _any(s, ['واتس', 'whatsapp']) ? 'wa'
      : _any(s, ['بله', 'bale']) && !_any(s, ['بله بفرست']) ? 'bl'
      : _any(s, ['ایتا', 'eitaa']) ? 'et'
      : _any(s, ['روبیکا', 'rubika']) ? 'rb'
      : null;

  AsstReply? _goTo(String s) {
    // «برو تب اینستا» / «برو تلگرام» / «تب اینستا»: the chats, that messenger's tab
    // («تب» is often heard as طب / طبی / تپ / مبی)
    final ms = _messenger(s);
    final onlyDirect = ms == 'ig' && !RegExp(r'(?:اینستا|انستا|استا|insta)').hasMatch(s);
    if (onlyDirect && _named(s) != null) return null; // «دایرکت سارا باز کن» is a chat
    final tabWord = RegExp(r'(^|\s)(تب|تبه|تبِ|طب|طبی|تپ|تپه|مبی|تاب|tab)(\s|$)').hasMatch(s);
    final goWord = RegExp(r'(^|\s)(برو|بریم|بره|برم)(\s|$)').hasMatch(s);
    // the inbox's own tabs: همه، منتظر تو، چت‌های من، پرداخت‌نشده
    final inboxTab = _any(s, ['همه', 'all']) ? 'all'
        : _any(s, ['منتظر تو', 'منتظر من', 'منتظرم', 'waiting']) ? 'waiting'
        : _any(s, ['چت های من', 'چتهای من', 'چت‌های من', 'مال من', 'my chats']) ? 'mine'
        : _any(s, ['پرداخت نشده', 'پرداخت‌نشده', 'unpaid']) ? 'unpaid'
        : null;
    if (inboxTab != null && (tabWord || goWord) && ms == null && s.split(' ').length <= 5) {
      return AsstReply(t('باشه', 'OK'), goTo: 'chats:$inboxTab');
    }
    if (tabWord && ms == null && s.split(' ').length <= 4) return AsstReply(t('کدوم تب؟ مثلاً «همه»، «اینستا» یا «تلگرام»', 'Which tab? e.g. “All”, “Instagram” or “Telegram”'));
    if (!goWord && !tabWord && !_any(s, ['باز کن', 'go to', 'open ']) && !(ms != null && s.split(' ').length <= 6 && _any(s, ['نشون بده', 'نشونم بده', 'بزن', 'بیار']))) return null;
    if (ms != null && (tabWord || s.split(' ').length <= 4 || RegExp(r'^پیام').hasMatch(s))) {
      final ch = Channel.byId(ms);
      return AsstReply(t('اینم ${ch.nameFa}', 'Here’s ${ch.nameEn}'), goTo: 'chats:$ms');
    }
    if (_named(s) != null) return null; // «برو تو چت علی» is a chat
    final where = _any(s, ['سفارش', 'order']) ? 'orders'
        : _any(s, ['مخاطب', 'contact']) ? 'contacts'
        : _any(s, ['استودیو', 'studio']) ? 'studio'
        : _any(s, ['تنظیمات', 'settings']) ? 'settings'
        : _any(s, ['چت ها', 'چتها', 'گفتگو', 'صندوق', 'chats', 'inbox']) ? 'chats'
        : null;
    if (where == null) return null;
    final label = {'orders': t('سفارش‌ها', 'orders'), 'contacts': t('مخاطبین', 'contacts'), 'studio': t('استودیو', 'studio'), 'settings': t('تنظیمات', 'settings'), 'chats': t('چت‌ها', 'chats')}[where]!;
    return AsstReply(t('اینم $label', 'Here are your $label'), goTo: where);
  }

  // E15 (21-12): whole words only — «بنویس» ends in «ویس» and was taken for «ویس بگیر»
  static final _voiceRe = RegExp(r'(?<![\u0600-\u06FFA-Za-z])(ویس|وویس|بویس|صدا|پیام صوتی|voice)', caseSensitive: false);
  static final _voiceDo = RegExp(r'(?<![\u0600-\u06FFA-Za-z])(بگیر|بدم|بده|بگیرم|ضبط|بفرست|بفرستم|بگم|record|send)(?![\u0600-\u06FF])', caseSensitive: false);

  /// Chats a name points to (several when the same person is on two messengers),
  /// narrowed by a messenger named in the same sentence.
  List<Conversation> _chatsNamed(String s) {
    final best = _named(s);
    if (best == null) return const [];
    final me = norm(store.customer(best.customerId).name);
    final ms = _messenger(s);
    final out = <Conversation>[];
    for (final c in store.sortedConversations.take(400)) {
      if (c.kind == 'saved' || !c.isPrivate) continue;
      if (c.id != best.id && norm(store.customer(c.customerId).name) != me) continue;
      if (ms != null && c.channel.id != ms) continue;
      out.add(c);
    }
    return out;
  }

  AsstReply? _voiceCmd(String s, bool waiting) {
    // the answer to «برای کدوم چت؟»
    // (AU8: only an answer — a few words with no other command in them)
    if (waiting && !_voiceRe.hasMatch(s) && (s.split(' ').length > 6 || RegExp(r'(?:باز کن|بنویس|بگو|برو|بزن|نشون بده|برگرد|چند|چقدر|کیا)').hasMatch(s))) return null;
    if (waiting && !_voiceRe.hasMatch(s)) {
      if (_any(s, ['هیچی', 'بیخیال', 'لغو', 'نه', 'cancel'])) return AsstReply(t('باشه', 'OK'));
      return _voiceFor(_chatsNamed(s), s);
    }
    if (!_voiceRe.hasMatch(s) || !_voiceDo.hasMatch(s)) return null;
    // «این ویس رو برای علی بفرست»: forward the voice in the open chat
    if (_any(s, ['این ویس', 'همین ویس', 'این پیام صوتی', 'this voice']) && _chat != null) {
      final from = _chat!;
      final v = from.messages.lastWhere((m) => m.kind == MsgKind.voice, orElse: () => Message(id: '', sender: Sender.system, kind: MsgKind.text, text: '', at: DateTime(2000)));
      if (v.id.isEmpty) return AsstReply(t('تو این چت ویسی نیست', 'There’s no voice in this chat'));
      final to = _chatsNamed(s).where((c) => c.id != from.id).toList();
      if (to.isEmpty) return AsstReply(t('برای کی بفرستم؟ اسمش رو بگو', 'Who to? Say their name'));
      if (to.length > 1) return _pickChat(to);
      final who = store.customer(to.first.customerId).show(fa);
      return AsstReply(
        t('این ویس رو برای $who (${fa ? to.first.channel.nameFa : to.first.channel.nameEn}) بفرستم؟', 'Forward this voice to $who (${to.first.channel.nameEn})?'),
        confirm: AsstConfirm(
          title: who,
          preview: t('ویس ${mmss(v.duration)}', 'Voice ${mmss(v.duration)}'),
          recipients: [who],
          yes: t('بفرست', 'Send'),
          run: () async {
            store.forwardMessage(from, v, to.first);
            return t('فرستادم ✓', 'Sent ✓');
          },
        ),
      );
    }
    // X1 (19-12): a chat is open (by hand or by me) — «ویس بگیر» / «براش ویس بفرست» is for it,
    // unless another person is named with «به/برای/واسه X»
    final other = RegExp(r'(?:به|برای|واسه)\s+(?!ش\b|اون\b|همین\b)(\S+)').firstMatch(s);
    final named = other == null && _chat != null ? <Conversation>[] : _chatsNamed(s);
    if (named.isNotEmpty) return _voiceFor(named, s);
    if (_chat != null) return _voiceFor([_chat!], s);
    pendingVoice = true;
    return AsstReply(t('برای کدوم چت؟', 'Which chat?'));
  }

  static String mmss(int secs) => '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';

  AsstReply _pickChat(List<Conversation> cs) {
    pendingVoice = true;
    return AsstReply(
      t('چندتا پیدا شد؛ بگو کدوم (مثلاً «تلگرام» یا «اینستا»)', 'Found a few — say which (e.g. “Telegram” or “Instagram”)'),
      items: [
        for (final c in cs.take(6))
          AsstItem(title: store.customer(c.customerId).show(fa), subtitle: fa ? c.channel.nameFa : c.channel.nameEn, customer: store.customer(c.customerId), channel: c.channel, convId: c.id),
      ],
    );
  }

  AsstReply _voiceFor(List<Conversation> cs, String s) {
    if (cs.isEmpty) {
      pendingVoice = true;
      return AsstReply(t('پیداش نکردم؛ اسمش رو یه بار دیگه بگو', 'I couldn’t find them — say the name again'));
    }
    if (cs.length > 1) return _pickChat(cs);
    final c = cs.first;
    final who = store.customer(c.customerId).show(fa);
    return AsstReply(
      t('بگو، ضبط می‌کنم برای $who؛ ۲ ثانیه ساکت بمونی خودش می‌ره', 'Go ahead, recording for $who — 2 s of quiet sends it'),
      speech: '',
      voice: AsstVoice(c.id),
    );
  }

  /// «براش بنویس …», «به علی بگو …», «به سومی بگو …», «به سارا و علی بگو …»: the message goes in
  /// word for word; it's never sent by this.
  AsstReply? _write(String raw) {
    final heard = AsstMemory.I.fixHeard(norm(raw));
    var said = raw;
    var w = Understand.write(said, known: _knows, inChat: _chat != null);
    if (w == null && heard != norm(raw)) {
      // your own corrections of what's heard («بندیس» → «بنویس»)
      said = heard;
      w = Understand.write(said, known: _knows, inChat: _chat != null);
    }
    // X1: the words after «براش بنویس» → «چی بنویسم؟»
    final waitingFor = pendingWrite;
    pendingWrite = null;
    if (waitingFor != null && store.conversation(waitingFor) != null && (w == null || w.to == null)) {
      final s = norm(raw);
      if (RegExp(r'^(?:بیخیال|بی خیال|لغو|هیچی|ولش کن|cancel)').hasMatch(s)) return AsstReply(t('باشه', 'OK'));
      final text = w == null ? raw.trim() : w.text;
      if (text.isNotEmpty) {
        if (_describes(norm(text))) return _unsure();
        return AsstReply(t('نوشتم؛ بفرستم؟', 'Written — send it?'), compose: AsstCompose(waitingFor, text, exact: true));
      }
    }
    if (w == null) return null;
    var to = <Conversation>[];
    if (w.to == null) {
      if (_chat == null) {
        if (w.text.isEmpty && w.cut >= raw.trim().length && norm(raw).split(' ').length > 3) return null;
        return AsstReply(t('تو کدوم چت بنویسم؟ اول بگو «چت فلانی رو باز کن»', 'Which chat? Say “open X’s chat” first'));
      }
      to = [_chat!];
    } else {
      // «به سارا و علی بگو …»
      final names = w.to!.split(RegExp(r'\s+و\s+'));
      for (final n in names) {
        final name = n.replaceFirst(RegExp(r'^(?:پیوی|چت|دایرکت)\s+'), '');
        final o = Hearing.ordinal(name);
        final id = o == null ? null : _nth(o, screen: true);
        final c = o == null ? _named(n) : (id == null ? null : store.conversation(id));
        // someone I don't know («به مامان بگو …»): not a command for me, and never read as one
        if (c == null) return _unsure();
        if (!to.contains(c)) to.add(c);
      }
    }
    if (w.text.isEmpty) {
      if (to.length > 1) return _unsure();
      if (!_dry) pendingWrite = to.first.id;
      return AsstReply(t('چی بنویسم؟', 'What should I write?'));
    }
    if (_describes(norm(w.text))) return _unsure(); // «یه متن تشکر» → the smart assistant writes it
    if (to.length == 1) return AsstReply(t('نوشتم؛ بفرستم؟', 'Written — send it?'), compose: AsstCompose(to.first.id, w.text, exact: true));
    final text = w.text;
    final names = [for (final c in to) store.customer(c.customerId).show(fa)];
    return AsstReply(
      t('برای ${names.join(' و ')} بفرستم؟', 'Send to ${names.join(' and ')}?'),
      confirm: AsstConfirm(
        title: names.join(fa ? '، ' : ', '),
        preview: text,
        recipients: names,
        convIds: [for (final c in to) c.id],
        yes: t('بفرست', 'Send'),
        run: () async {
          for (final c in to) {
            store.send(c, text);
          }
          return t('برای ${_n(to.length)} نفر فرستاده شد ✓', 'Sent to ${to.length} ✓');
        },
      ),
    );
  }

  /// X8 (19-12): the message only — the command heard in front of it is taken off
  /// («ش بنویس سلام…»، «براش بنویس که…»، «بنویس:»).
  /// AS7 (21-12): any order and any split of the command at the start — «براش بنویس»,
  /// «بنویس براش», «برا ش بنویس», «ش بنویس», «بهش بگو که», «براشبنویس», «بنویس:» — comes off,
  /// as long as some message is left after it.
  /// AU6 (22-12): only a whole command form comes off — «بفرست برام عکسشو» or «بگو ببینم…» is a message.
  static String cleanCompose(String t) {
    final w = Understand.write(t, known: (_) => false, inChat: true);
    return w != null && w.to == null && w.text.isNotEmpty ? w.text : t.trim();
  }

  /// «یه متن تشکر», «یه پیام مناسب»: asks for a text rather than giving it.
  /// (AU6: «یه لحظه صبر کن» or «یه رنگ دیگه هم داریم» is the message itself.)
  static bool _describes(String s) => RegExp(
          r'^(?:(?:یه|یک|یدونه|یه دونه|a|an|some)\s+(?:\S+\s+)?(?:متن|پیام|جواب|چیز|چیزی|توضیح|تبریک|تشکر|عذرخواهی|معذرت|پاسخ|جمله|کپشن|شعر|message|reply|text|answer|note)(?=\s|$)|(?:متن|پیام|جواب)\s+(?:تشکر|مناسب|خوب|رسمی|صمیمی|کوتاه|تبریک|عذرخواهی|معذرت|خوش ?آمد|پیگیری|یادآوری|مودبانه|محترمانه)(?=\s|$))')
      .hasMatch(s.trim());

  // «رسیدی که مریم فرستاد رو ثبت کن و ازش تشکر کن»
  AsstReply? _registerReceipt(String s) {
    if (!_any(s, ['رسید', 'فیش', 'receipt']) || !_any(s, ['ثبت', 'تایید', 'تأیید', 'register', 'confirm'])) return null;
    final c = _named(s) ?? _chat;
    if (c == null) return AsstReply(t('رسید کی رو ثبت کنم؟ اسمش رو بگو', 'Whose receipt? Say their name'));
    final cust = store.customer(c.customerId);
    final photo = c.messages.reversed.take(60).where((m) => m.sender == Sender.customer && m.kind == MsgKind.photo && !m.paid).firstOrNull;
    if (photo == null) return AsstReply(t('${cust.show(true)} عکس رسیدی نفرستاده', '${cust.show(false)} hasn’t sent a receipt photo'));
    final open = store.ordersOf(c.customerId).where((o) => o.status == OrderStatus.pending).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (open.isEmpty) {
      return AsstReply(t('${cust.show(true)} سفارش منتظر پرداخت نداره؛ اول براش سفارش بساز', '${cust.show(false)} has no order awaiting payment — make one first'), openConv: c.id);
    }
    final thank = _any(s, ['تشکر', 'ممنون', 'مرسی', 'thank']);
    return AsstReply(t('رسید ${cust.show(true)}', '${cust.show(false)}’s receipt'),
        receipt: AsstReceipt(convId: c.id, photoId: photo.id, orderId: open.first.id, thank: thank));
  }

  AsstReply _help() => AsstReply(
        t('مثلاً اینا رو بپرس:', 'Try asking:'),
        goTo: 'asst_help',
        items: [
          AsstItem(title: t('«کیا منتظر جوابن؟»', '“Who’s waiting for a reply?”')),
          if (_me) ...[
            AsstItem(title: t('«چت علی رو باز کن»', '“Open Ali’s chat”')),
            AsstItem(title: t('«به سارا بگو یه کم دیر می‌رسم»', '“Tell Sara I’ll be a bit late”')),
            AsstItem(title: t('«فردا یادم بنداز به رضا پیام بدم»', '“Remind me tomorrow to message Reza”')),
          ] else ...[
            AsstItem(title: t('«از دیشب کی رسید فرستاده؟»', '“Who sent a receipt since last night?”')),
            AsstItem(title: t('«فروش این هفته چقدره؟»', '“How much did I sell this week?”')),
            AsstItem(title: t('«به همشون بگو سفارشتون فردا ارسال می‌شه»', '“Tell them all their order ships tomorrow”')),
          ],
          if (_chat != null && !_me) AsstItem(title: t('«مانتو مشکی رو براش بفرست»', '“Send him the black coat”')),
        ],
      );

  // ── actions (always confirmed) ──

  static final _toAll = RegExp(r'(?:به\s*)?(?:همه\s*شون|همشون|همه(?:\s*ی)?\s+(?:منتظر\S*|مشتری\S*|اینا)(?:\s+ها)?|همه|اینا|اونا)\s*(?:بگو|بنویس|پیام بده|بفرست)\s*(?:که\s*)?(.+)$');
  static final _toAllEn = RegExp(r'^(?:tell|message|send|text)\s+(?:them|everyone|all of them|all)\s*(?:that\s+)?(.+)$');

  // «برای همشون ایموجی تشکر بفرست»: the verb at the end
  static final _toAllLast = RegExp(r'^(?:به|برای|واسه)\s*(?:همه\s*شون|همشون|همه ی اینا|همه ی منتظرا|همه|اینا|اونا)\s+(.+?)\s+(?:رو\s+|را\s+)?(?:بفرست|بنویس|بگو|بزن|ارسال کن)$');

  /// «ایموجی تشکر», «یه قلب», «تشکر کن»: what that is as a message.
  static String? _meant(String s) {
    final x = s.trim();
    final emoji = _any(x, ['ایموجی', 'اموجی', 'استیکر', 'emoji']);
    final short = x.split(' ').length <= 3;
    if (_any(x, ['قلب', 'heart']) && (emoji || short)) return '❤️';
    if (_any(x, ['گل', 'flower']) && (emoji || short)) return '🌹';
    if (_any(x, ['لبخند', 'خنده', 'smile']) && (emoji || short)) return '😊';
    if (_any(x, ['تشکر', 'ممنون', 'مرسی', 'thank'])) return emoji ? '🙏' : (short ? 'ممنون از همراهیتون 🙏' : null);
    if (emoji) return '🙏';
    return null;
  }

  AsstReply? _sendToAll(String raw, String s) {
    final last = _toAllLast.firstMatch(s);
    final m = last ?? _toAll.firstMatch(s) ?? _toAllEn.firstMatch(s);
    if (m == null) return null;
    final said = m.group(1)!.trim();
    final meant = _meant(said);
    // «یه پیام مناسب», «جواب سوالاشون» → each one needs their own text: the smart assistant
    if (meant == null && (_describes(said) || _any(said, ['جواب', 'مناسب', 'answer', 'reply']))) return _unsure();
    final text = meant ?? _keepCase(raw, said);
    var convs = lastList.map(store.conversation).whereType<Conversation>().toList();
    // no list shown yet: «همه» = the people waiting for you
    if (convs.isEmpty) convs = store.sortedConversations.where(store.needsYou).take(30).toList();
    if (convs.isEmpty) return AsstReply(t('الان کسی منتظر جواب نیست؛ بگو به کیا بفرستم.', 'No one’s waiting right now — tell me who to send it to.'));
    final names = [for (final c in convs) store.customer(c.customerId).show(fa)];
    return AsstReply(
      t('اینو برای ${_n(convs.length)} نفر بفرستم؟', 'Send this to ${convs.length} ${convs.length == 1 ? 'person' : 'people'}?'),
      confirm: AsstConfirm(
        title: t('پیام به ${_n(convs.length)} نفر', 'Message to ${convs.length}'),
        preview: _personal(text, store.customer(convs.first.customerId).greet(fa)),
        recipients: names,
        yes: t('بفرست', 'Send'),
        run: () async {
          for (final c in convs) {
            store.send(c, _personal(text, store.customer(c.customerId).greet(fa)));
          }
          return t('برای ${_n(convs.length)} نفر فرستاده شد ✓', 'Sent to ${convs.length} ✓');
        },
      ),
    );
  }

  AsstReply? _productHere(String s) {
    final c = _chat;
    if (c == null || _me) return null;
    if (!_any(s, ['بفرست', 'send']) || _any(s, ['بگو', 'بنویس', 'tell'])) return null;
    final p = _findProduct(s);
    if (p == null) {
      if (_any(s, ['محصول', 'product'])) return AsstReply(t('محصولش رو پیدا نکردم؛ اسمش رو کامل‌تر بگو', 'I couldn’t find that product — say its name more fully'));
      return null;
    }
    final name = store.customer(c.customerId).show(fa);
    final link = store.site == null ? '' : 'https://${store.site!.address}/p/${p.id}';
    final text = [p.name, money(p.price, fa), if (p.description.trim().isNotEmpty) p.description.trim(), if (link.isNotEmpty) link].join('\n');
    return AsstReply(
      t('«${p.name}» رو برای $name بفرستم؟', 'Send “${p.name}” to $name?'),
      confirm: AsstConfirm(
        title: p.name,
        preview: text,
        recipients: [name],
        yes: t('بفرست', 'Send'),
        run: () async {
          final photo = p.images.where((x) => File(x).existsSync()).firstOrNull;
          if (photo != null) store.sendPhoto(c, photo);
          store.send(c, text);
          return t('محصول فرستاده شد ✓', 'Product sent ✓');
        },
      ),
    );
  }

  AsstReply _archiveHere() {
    final c = _chat!;
    final name = store.customer(c.customerId).show(fa);
    return AsstReply(
      t('گفتگو با $name آرشیو بشه؟', 'Archive the chat with $name?'),
      confirm: AsstConfirm(
        title: name,
        preview: t('آرشیو گفتگو', 'Archive chat'),
        recipients: [name],
        yes: t('آرشیو کن', 'Archive'),
        run: () async {
          if (!c.archived) {
            store.toggleArchive(c);
            AsstLog.add(t('آرشیو چت $name', 'Archived $name'), undo: () {
              if (c.archived) store.toggleArchive(c);
            });
          }
          return t('آرشیو شد ✓', 'Archived ✓');
        },
      ),
    );
  }

  /// "سلام، …" → "سلام سارا، …" so each one feels written for them.
  String _personal(String text, String firstName) {
    final m = RegExp(r'^(سلام|درود|hi|hello|hey)\b[,،]?\s*', caseSensitive: false).firstMatch(text);
    if (m == null || firstName.trim().isEmpty) return text;
    return '${m.group(1)} $firstName${fa ? '،' : ','} ${text.substring(m.end)}'.trim();
  }

  /// The words as spoken (norm() lowercased them and dropped punctuation).
  static String _keepCase(String raw, String normed) => Understand.tailOf(raw, normed);
}
