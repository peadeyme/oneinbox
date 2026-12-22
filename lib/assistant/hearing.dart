import 'memory.dart';

/// Section A (13-12): words the phone often mishears, put right before anything
/// reads them — the common ones for everyone, then what this account taught.
class Hearing {
  Hearing._();

  /// Whole-phrase fixes (on normalised text: ی/ک, half-spaces → spaces, lower case).
  static final List<(RegExp, String)> _common = [
    // «ویس» heard as «وایس»، «بویس»، «ویویس»، «وویس»
    (RegExp(r'(^|\s)(?:وایس|بویس|ویویس|وویس|ویز|وُیس)(?=\s|$)'), r'$1ویس'),
    // «براش» heard as «راش» / «واش» at the start
    (RegExp(r'^(?:راش|واش|براژ)(?=\s)'), 'براش'),
    // «آرشیوش کن» heard as «آرشی کن»، «آر شیر کن»، «شیبش کن»
    (RegExp(r'(^|\s)(?:و\s+)?(?:آرشی|آر شیر|آر شی|شیبش|آرشیو|ارشیو|ارشی)\s*(?:ش)?\s+کن(?=\s|$)'), r'$1آرشیوش کن'),
    // «چت» heard as «چاتع»، «چتع»، «چه» right before a name + «رو باز کن»
    (RegExp(r'(^|\s)(?:چاتع|چتع|چات)(?=\s)'), r'$1چت'),
    // the box's tools
    (RegExp(r'(^|\s)(?:دستمیم|دستمی|رسمیم|رستمی)\s*ترش'), r'$1رسمی ترش'),
    (RegExp(r'(^|\s)(?:سمی|صمی|سیمی)\s*ترش'), r'$1صمیمی ترش'),
    (RegExp(r'(^|\s)بزار(?=\s|$)'), r'$1بذار'),
    (RegExp(r'(^|\s)پی وی(?=\s|$)'), r'$1پیوی'),
    // «پیوی» heard as a Latin letter at the start: «B ایسل رو باز کن»
    (RegExp(r'^(?:b|p|bv|pv|بی وی|بیوی|پی)\s+(?=[\u0600-\u06FF])', caseSensitive: false), 'پیوی '),
    // «چت پنجم» heard as «کت پنجم»، «دکت پنجم»
    (RegExp(r'(^|\s)(?:کت|دکت|چط|کط)(?=\s+\S*(?:اول|دوم|سوم|چهارم|پنجم|ششم|هفتم|هشتم|آخر))'), r'$1چت'),
    // AS8 (21-12): ordinals heard long or doubled: «اولل»، «اوّل»، «عول»، «دووم»، «سووم»
    (RegExp(r'(^|\s)(?:اولل+|اوّل|عول|عوّل|اوول)(ی|یو|و)?(?=\s|$)'), r'$1اول$2'),
    (RegExp(r'(^|\s)(?:دووم|دوّم|دومم)(ی|یو|و)?(?=\s|$)'), r'$1دوم$2'),
    (RegExp(r'(^|\s)(?:سووم|سوّم|سومم)(ی|یو|و)?(?=\s|$)'), r'$1سوم$2'),
    (RegExp(r'(^|\s)(?:چارم|چهارمم)(ی|یو|و)?(?=\s|$)'), r'$1چهارم$2'),
    // «چت اولمیگه» / «چت اولو»: an ordinal glued to the next word
    (RegExp(r'(^|\s)(اول|دوم|سوم|چهارم|پنجم)(رو|و)(?=\s|$)'), r'$1$2 رو'),
    // «دایرکت» heard as «دایرک»، «دیرکت»
    (RegExp(r'(^|\s)(?:دایرک|دیرکت|دایرکتِ)(?=\s)'), r'$1دایرکت'),
  ];

  /// [s] is already normalised (AssistantBrain.norm).
  static String fix(String s) {
    var out = s;
    for (final (re, to) in _common) {
      out = out.replaceAllMapped(re, (m) {
        var r = to;
        for (var i = 1; i <= m.groupCount; i++) {
          r = r.replaceAll('\$$i', m[i] ?? '');
        }
        return r;
      });
    }
    out = AsstMemory.I.fixHeard(out);
    return out.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  // ───────── ordinals: «اولی، سومی، آخری، شماره ۳، از همین صفحه دومی» ─────────

  static const _words = {
    'اول': 1, 'اولی': 1, 'اولین': 1, 'یکمی': 1, 'یکم': 1, 'یک': 1, 'یه': 1,
    'دوم': 2, 'دومی': 2, 'دومین': 2, 'دو': 2,
    'سوم': 3, 'سومی': 3, 'سومین': 3, 'سه': 3,
    'چهارم': 4, 'چهارمی': 4, 'چهارمین': 4, 'چهار': 4,
    'پنجم': 5, 'پنجمی': 5, 'پنجمین': 5, 'پنج': 5,
    'ششم': 6, 'ششمی': 6, 'ششمین': 6, 'شش': 6, 'شیش': 6, 'شیشم': 6, 'شیشمی': 6,
    'هفتم': 7, 'هفتمی': 7, 'هفتمین': 7, 'هفت': 7, 'هشتم': 8, 'هشتمی': 8, 'هشتمین': 8, 'هشت': 8,
    'نهم': 9, 'نهمی': 9, 'دهم': 10, 'دهمی': 10,
    'بالایی': 1, 'پایینی': -1, 'آخر': -1, 'آخری': -1, 'آخرین': -1, 'اخر': -1, 'اخری': -1, 'اخرین': -1,
    'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5, 'last': -1,
  };

  /// Numbers that are only a place in a list next to «شماره / گزینه / ردیف» (or when a choice is waiting).
  static const _bare = {'یک', 'یه', 'دو', 'سه', 'چهار', 'پنج', 'شش', 'شیش', 'هفت', 'هشت'};

  /// What may stand around a place without changing it.
  static const _around = {
    'برو', 'بزن', 'باز', 'کن', 'بازش', 'تو', 'توی', 'به', 'رو', 'روی', 'را', 'از', 'همین', 'این', 'اون', 'اونو', 'صفحه', 'لیست', 'ها', 'ی', 'و', 'یو',
    'چت', 'پیوی', 'پی', 'وی', 'نفر', 'ردیف', 'گزینه', 'شماره', 'پیام', 'گفتگو', 'دایرکت', 'انتخاب', 'بیار', 'لطفا', 'میشه', 'میتونی', 'کنی', 'کنید', 'کنین', 'کنم', 'برام', 'سراغ', 'همون', 'نشونم', 'نشون', 'بده', 'میخوام', 'ببینم', 'سمت', 'open', 'pick', 'the', 'one', 'chat',
  };
  static const _chatWords = {'چت', 'پیوی', 'نفر', 'ردیف', 'گزینه', 'شماره', 'پیام', 'گفتگو', 'دایرکت', 'chat'};

  /// One word as a place in a list: «سومی» → 3, «آخری» → -1, «۴» → 4.
  static int? place(String word) {
    final digits = word.replaceAllMapped(RegExp('[۰-۹]'), (d) => '${d[0]!.codeUnitAt(0) - 0x06F0}');
    final n = int.tryParse(digits);
    if (n != null) return n >= 1 && n <= 30 ? n : null;
    if (_words.containsKey(word)) return _words[word];
    // «پنجمو»، «دومیو»، «اولیه» (= رو / ه glued on)
    for (final end in const ['یو', 'و', 'ه', 'ی']) {
      if (word.length > end.length + 2 && word.endsWith(end)) {
        final base = word.substring(0, word.length - end.length);
        if (_words.containsKey(base) && !_bare.contains(base)) return _words[base];
      }
    }
    return null;
  }

  /// 1-based position, or -1 for «آخری»; null when [s] isn't about a place in a list.
  /// [bare]: a plain «دو» counts too (a choice is waiting).
  static int? ordinal(String s, {bool bare = false}) {
    final all = s.trim().replaceFirst(RegExp(r'\s+از\s+بالا(?=\s|$)'), '').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (all.isEmpty || all.length > 9) return null;
    final rest = [for (final w in all) if (!_around.contains(w)) w];
    if (rest.isEmpty || rest.length > 2) return null;
    final n = place(rest.first);
    if (n == null) return null;
    final w = rest.first;
    final named = all.any(_chatWords.contains);
    final numbered = all.any(const {'شماره', 'گزینه', 'ردیف', 'نفر'}.contains);
    final opens = all.any(const {'باز', 'بزن', 'بازش', 'برو', 'انتخاب', 'open', 'بیار', 'نشون', 'نشونم', 'ببینم'}.contains);
    if (_bare.contains(w)) {
      if (!numbered && !(bare && rest.length == 1 && all.length <= 3)) return null;
    } else if (const {'یکم', 'آخر', 'اخر', 'last'}.contains(w)) {
      if (!named) return null; // «یکم صبر کن», «آخر هفته»
    } else if (const {'اول', 'دوم', 'سوم', 'چهارم', 'پنجم', 'ششم', 'هفتم', 'هشتم'}.contains(w) && !named && !opens && all.length > 1) {
      return null;
    } else if (const {'بالایی', 'پایینی'}.contains(w) && !named && !opens) {
      return null;
    } else if (w.endsWith('ین') && !named) {
      return null; // «اولین باره…»
    } else if (int.tryParse(w.replaceAllMapped(RegExp('[۰-۹]'), (d) => '${d[0]!.codeUnitAt(0) - 0x06F0}')) != null && !named && !opens && all.length > 1) {
      return null;
    }
    // one misheard word after it («دومی بسکان», «چت دوم بسکان»): only for a clear place
    if (rest.length == 2) {
      if (all.length > 4 || rest[1].length < 3 || !(w.endsWith('ی') || named)) return null;
      if (all.indexOf(rest[1]) < all.indexOf(w)) return null;
    }
    return n;
  }
}
