import 'brain.dart';
import 'hearing.dart';

/// «براش بنویس …» / «به علی بگو …»: who it's for and the message, word for word.
class WriteCmd {
  const WriteCmd({this.to, required this.text, required this.cut});

  /// The words that named someone («علی», «نفر دوم»); null = the chat on screen.
  final String? to;

  /// The message exactly as it was said (never read as a command). Empty: ask what to write.
  final String text;

  /// Where the message starts in what was heard (the command is before it).
  final int cut;
}

/// 22-12 (AU1–AU7): a sentence is taken apart BEFORE anything in it is done:
///  1. a message to write is cut off first — nothing in it is ever a command;
///  2. two jobs in one sentence become two steps;
///  3. small talk around a command is dropped.
/// Only looks at words: no store, no side effects.
class Understand {
  Understand._();

  static final _tokRe = RegExp('[^\\s\u200c\u200f\u200e،,.!؟?«»":؛]+');

  /// The words of [raw] (normalised) and where each starts.
  static List<(String, int)> words(String raw) => [
        for (final m in _tokRe.allMatches(raw))
          if (AssistantBrain.norm(m[0]!).isNotEmpty) (AssistantBrain.norm(m[0]!), m.start),
      ];

  static const _lead =
      r'(?:(?:خب|خوب|حالا|بعد|بعدش|پس|ببین|لطفا|بیا|الان|اوکی|باشه|مرسی|سلام|دستیار|اینزو|یه لحظه|بی زحمت|و)\s+){0,4}';
  static const _hereWord =
      r'(?:براش|برا ش|راش|واش|براژ|ش|هش|بهش|به ش|واسش|واسه ش|واسه اش|براشون|بهشون|برای این مشتری|برای این|به این مشتری|به این|واسه این|برای همین|به همین)';
  static const _verb = r'(?:بنویس|بنویسش|بنویسید|بنویسین|بنویسم|تایپ کن|پیام بده|پیام بنویس|پیام بفرست|جواب بده|جواب بنویس|خبر بده|بگو|بگین|بگید|بگوش)';
  static const _writeVerb = r'(?:بنویس|بنویسش|بنویسید|بنویسین|تایپ کن|تایپش کن|جواب بده|جواب بنویس)';
  static const _to = r'(?:به|برای|واسه)';
  static const _end = r'(?:\s+که)?(?=\s|$)';

  // the open chat, by «براش / بهش …»
  static final _a = RegExp('^$_lead$_hereWord(?:\\s+(?:یه|یک))?(?:\\s+(?:پیام|جواب))?\\s+$_verb$_end');
  static final _aSend = RegExp('^$_lead$_hereWord\\s+بفرست(?=\\s+(?!ویس|وویس|صدا|عکس|فیلم|فایل|فاکتور|لینک|آدرس|محصول|سفارش))$_end');
  static final _b = RegExp('^$_lead(?:$_writeVerb|پیام بده|بگو)\\s+$_hereWord$_end');
  static final _c = RegExp('^$_lead(?:(?:یه|یک)\\s+)?(?:پیام|جواب)\\s+$_hereWord\\s+(?:بده|بفرست|بنویس)(?:\\s+و)?(?:\\s+(?:بگو|بنویس))?$_end');
  static final _c2 = RegExp('^$_lead(?:(?:یه|یک)\\s+)?(?:پیام|جواب)\\s+(?:بده|بفرست|بنویس)\\s+$_hereWord(?:\\s+و)?(?:\\s+(?:بگو|بنویس))?$_end');
  static final _d = RegExp('^$_lead(?:براشبنویس|بنویسبراش|براشبگو|بهشبگو|(?:جوابش|جوابشو|جوابش رو)\\s+(?:بده|بنویس)(?:\\s+(?:و\\s+)?(?:بگو|بنویس))?|(?:(?:براش|بهش)\\s+)?(?:اینو|این رو|اینا رو|تو کادر|توی کادر|اینجا|در جوابش|تو جوابش)\\s+(?:براش\\s+|بهش\\s+)?(?:بنویس|بگو)|(?:(?:یه|یک)\\s+)?(?:بهش\\s+)?پیام\\s+بده\\s+(?:و\\s+)?(?:بگو|بنویس))$_end');
  static final _e = RegExp('^$_lead$_writeVerb$_end');
  // someone by name or place
  static final _f = RegExp('^$_lead$_to\\s+(\\S+(?:\\s+\\S+){0,4}?)\\s+(?:(?:(?:یه|یک)\\s+)?(?:پیام\\s+)?|اینو\\s+)$_verb$_end');
  static final _i = RegExp('^$_lead(?:(?:یه|یک)\\s+)?پیام\\s+$_to\\s+(\\S+(?:\\s+\\S+){0,3}?)\\s+(?:بده|بفرست|بنویس)(?:\\s+و)?(?:\\s+(?:بگو|بنویس))?$_end');
  static final _j = RegExp('^$_lead(?:(?:تو|توی)\\s+)?(?:چت|پیوی|دایرکت)\\s+(\\S+(?:\\s+\\S+){0,2}?)\\s+$_writeVerb$_end');
  static final _i2 = RegExp('^$_lead(?:(?:یه|یک)\\s+)?پیام\\s+(?:بده|بفرست|بنویس)\\s+$_to\\s+(\\S+(?:\\s+\\S+){0,3}?)\\s+(?:و\\s+)?(?:بگو|بنویس)$_end');
  static final _g = RegExp('^$_lead(\\S+(?:\\s+\\S+){0,2}?)\\s+(?:رو|را)\\s+بگو$_end');
  static final _h = RegExp('^$_lead(?:$_writeVerb|پیام بده|بگو)\\s+$_to\\s+');

  static final _everyone = RegExp(r'^(?:همه|همه شون|همشون|همه ی .+|همه .+|اینا|اونا|همه اینا)$');

  /// The message in [raw], or null when it isn't «write / tell …».
  /// [known]: do these words name someone (a chat, «نفر دوم»)? [inChat]: a chat is open.
  static WriteCmd? write(String raw, {required bool Function(String name) known, required bool inChat}) {
    final w = words(raw);
    if (w.isEmpty) return null;
    final t = w.map((x) => x.$1).join(' ');
    WriteCmd cut(int end, String? to) {
      // [end] is in [t]: the number of whole words before it
      final n = end >= t.length ? w.length : t.substring(0, end).trim().split(' ').where((x) => x.isNotEmpty).length;
      final at = n >= w.length ? raw.length : w[n].$2;
      return WriteCmd(to: to, text: raw.substring(at).trim(), cut: at);
    }

    for (final re in [_d, _a, _c, _c2, _b, _aSend]) {
      final m = re.firstMatch(t);
      if (m != null) return cut(m.end, null);
    }
    for (final re in [_i, _i2, _f]) {
      final m = re.firstMatch(t);
      if (m != null && !_everyone.hasMatch(m[1]!)) return cut(m.end, m[1]);
    }
    final j = _j.firstMatch(t);
    if (j != null && !j[1]!.contains('باز') && known(j[1]!)) return cut(j.end, j[1]);
    final g = _g.firstMatch(t);
    if (g != null && known(g[1]!)) return cut(g.end, g[1]);
    // «بنویس به علی فردا می‌فرستم» — on the list only (in a chat those words are the message)
    final h = _h.firstMatch(t);
    if (h != null && !inChat) {
      final rest = t.substring(h.end).split(' ');
      for (var n = 1; n <= 3 && n <= rest.length; n++) {
        if (!known(rest.take(n).join(' '))) continue;
        // the family name too («به علی رضایی …»)
        while (n < rest.length && n < 3 && known(rest[n])) {
          n++;
        }
        final name = rest.take(n).join(' ');
        return cut(h.end + name.length, name);
      }
    }
    final e = _e.firstMatch(t);
    if (e != null) return cut(e.end, null);
    return null;
  }

  // ───────── two jobs in one sentence ─────────

  static const _tail = {'لطفا', 'دیگه', 'مرسی', 'ممنون', 'ببینم', 'ببینیم', 'برام', 'زود', 'الان', 'جان', 'عزیزم', 'داداش', 'خب', 'رو', 'سریع', 'بی', 'زحمت'};

  static final _openThen = RegExp(r'^(.+?\s(?:باز کن|بازش کن))\s+(?:(?:و|بعد|بعدش|سپس)\s+)*(.+)$');
  static final _tabThen = RegExp(r'^((?:برو\s+)?(?:تو\s+|توی\s+)?(?:تب\s+)?(?:اینستاگرام|اینستا|تلگرام|روبیکا|بله|ایتا|همه))\s+(?:(?:و|بعد|بعدش|سپس)\s+)*(.+)$');
  static final _andWrite = RegExp('^(.{3,}?)\\s+(?:و|بعد|بعدش|سپس)\\s+((?:$_hereWord\\s+)?(?:بنویس|بگو|پیام بده)\\s+.+)\$');
  static final _step = RegExp(
      '^(?:$_lead)(?:$_hereWord\\s|$_writeVerb|بگو|(?:یه\\s+)?ویس|ببین|چی گفته|چی نوشته|(?:یه\\s+)?فاکتور|سفارش|آدرس|لینک|عکس|یادداشت|برچسب|یادم|آرشیو|برو|بزن|برگرد|چت|پیوی|دایرکت|رسمی|صمیمی|کوتاه|بهترش|$_to\\s)');

  /// What [raw] says after its first job, or null (one job, or no command at all).
  /// → (the first job, the rest). The rest is [raw]'s own words.
  static (String, String)? steps(String raw) {
    final w = words(raw);
    if (w.length < 4) return null;
    final t = w.map((x) => x.$1).join(' ');
    (String, String) at(String first, String rest) {
      final k = rest.split(' ').length;
      return (first, raw.substring(w[w.length - k].$2).trim());
    }

    final o = _openThen.firstMatch(t);
    if (o != null && !RegExp(r'^(?:باز کن|بازش کن)').hasMatch(t) && (_step.hasMatch(o[2]!) || Hearing.ordinal(o[2]!) != null)) return at(o[1]!, o[2]!);
    final tb = _tabThen.firstMatch(t);
    if (tb != null && (tb[1]!.contains('برو') || tb[1]!.contains('تب')) && (Hearing.ordinal(tb[2]!) != null || _strict.hasMatch(tb[2]!))) return at(tb[1]!, tb[2]!);
    final aw = _andWrite.firstMatch(t);
    if (aw != null && RegExp(r'(?:کن|بزن|بگیر|بده|برو .+)$').hasMatch(aw[1]!)) return at(aw[1]!, aw[2]!);
    return null;
  }

  /// «در رو باز کن مهمون اومد»: «باز کن» in the middle of talk — not for the assistant.
  static bool talkAfterOpen(String s) {
    if (RegExp(r'^(?:باز کن|بازش کن)').hasMatch(s)) return false;
    final m = RegExp(r'\s(?:باز کن|بازش کن)\s+(.+)$').firstMatch(s);
    if (m == null) return false;
    return !m[1]!.split(' ').every(_tail.contains);
  }

  // ───────── talk around one command ─────────

  static final _leadTalk = RegExp(
      r'^(?:(?:سلام|سلامم|خوبی|خوبین|خوب|خب|حالا|بعد|پس|ببین|لطفا|بی زحمت|عزیزم|داداش|مرسی|ممنون|چطوری|چطورین|خوش اومدی|خوش آمدی|خوش اومدین|یه لحظه|یه دقیقه|صبر کن|الان|آره|اره|نه بابا|اوکی|باشه|دستیار|اینزو|هی|چه خبر|قربونت|بفرمایید|بشین|خواهش میکنم)\s+)+');

  /// A command that stands on its own, whatever was said before it.
  static final _strict = RegExp(
      r'^(?:(?:چت|پیوی|دایرکت)\s+\S+(?:\s+\S+){0,3}\s+(?:باز کن|بازش کن)|برو\s+(?:(?:تو|توی|به|روی)\s+)?(?:تب\s+)?(?:اینستاگرام|اینستا|تلگرام|تنظیمات|همه|استودیو|مخاطبین|رادار|سفارش ها|سفارشا|چت ها|گفتگوها|(?:چت|پیوی)\s+\S+(?:\s+\S+)?)|(?:اولی|دومی|سومی|چهارمی|پنجمی|آخری)\s+(?:رو\s+)?(?:باز کن|بزن))$');

  /// [s] (normalised) without the talk in front of its command, and without «لطفا / مرسی» after it.
  static String core(String s) {
    // «میشه چت اول رو باز کنی», «چت اول رو برام باز کن» → «چت اول رو باز کن»
    var x = s
        .replaceFirst(RegExp(r'^(?:میشه|می شه|میتونی|می تونی|میخوام|می خوام)\s+(?=.+\s(?:کنی|کنید|کنم|ببینم|بیاری|بزنی|بگیرم)$)'), '')
        .replaceFirst(RegExp(r'\sباز (?:کنی|کنید|کنین|کنم)$'), ' باز کن')
        .replaceFirst(RegExp(r'\s(?:برام|واسم)(?=\s(?:باز کن|بیار|نشون بده|بزن)$)'), '');
    final m = _leadTalk.firstMatch(x);
    if (m != null) {
      final rest = x.substring(m.end).trim();
      // «سلام خوبی» on its own stays what it is; «آره …» may be an answer
      if (rest.split(' ').length >= 2 || Hearing.ordinal(rest) != null) x = rest;
    }
    final w = x.split(' ');
    for (var i = 1; i < w.length - 1; i++) {
      final tail = w.sublist(i).join(' ');
      if (_strict.hasMatch(tail) && !_strict.hasMatch(x) && Hearing.ordinal(x) == null && !RegExp(r'^(?:برو|باز کن)').hasMatch(x)) {
        x = tail;
        break;
      }
    }
    var ws = x.split(' ');
    while (ws.length > 2 && const {'لطفا', 'دیگه', 'مرسی', 'ممنون', 'عزیزم', 'داداش', 'سریع'}.contains(ws.last) && RegExp(r'(?:کن|بزن|بده|برو)$').hasMatch(ws[ws.length - 2])) {
      ws = ws.sublist(0, ws.length - 1);
    }
    return ws.join(' ');
  }

  /// NX3: what was heard as (words, is it the message / the place) — the two are shown in two colours.
  static List<(String, bool)> paint(String raw, {required bool Function(String name) known, required bool inChat}) {
    final w = write(raw, known: known, inChat: inChat);
    if (w != null && w.text.isNotEmpty) return [(raw.substring(0, w.cut), false), (raw.substring(w.cut), true)];
    final st = steps(raw);
    if (st != null) {
      final at = raw.length - st.$2.length;
      return [(raw.substring(0, at), false), ...paint(raw.substring(at), known: known, inChat: true)];
    }
    for (final (word, start) in words(raw)) {
      if (Hearing.place(word) != null && Hearing.ordinal(core(AssistantBrain.norm(raw))) != null) {
        final m = _tokRe.matchAsPrefix(raw, start)!;
        return [(raw.substring(0, start), false), (raw.substring(start, m.end), true), (raw.substring(m.end), false)];
      }
    }
    return [(raw, false)];
  }

  /// The end of [raw] that says [said] (normalised), with its own letters and punctuation.
  static String tailOf(String raw, String said) {
    final w = words(raw), k = said.split(' ').where((x) => x.isNotEmpty).length;
    if (k == 0 || k > w.length) return said;
    final got = w.sublist(w.length - k).map((x) => x.$1).join(' ');
    if (got != said.replaceAll(':', '').replaceAll(RegExp(r'\s+'), ' ').trim()) return said;
    return raw.substring(w[w.length - k].$2).trim();
  }
}
