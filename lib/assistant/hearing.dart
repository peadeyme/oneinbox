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
    'اول': 1, 'اولی': 1, 'اولین': 1, 'یکمی': 1, 'یکی': 1, 'یک': 1, 'یه': 1,
    'دوم': 2, 'دومی': 2, 'دومین': 2, 'دو': 2,
    'سوم': 3, 'سومی': 3, 'سومین': 3, 'سه': 3,
    'چهارم': 4, 'چهارمی': 4, 'چهار': 4,
    'پنجم': 5, 'پنجمی': 5, 'پنج': 5,
    'ششم': 6, 'ششمی': 6, 'شش': 6,
    'هفتم': 7, 'هفتمی': 7, 'هشتم': 8, 'هشتمی': 8,
    'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5,
  };

  static final _ordRe = RegExp(
      r'^(?:(?:برو|بزن|باز کن)\s+(?:(?:تو|توی|به|رو|روی)\s+)?)?(?:(?:از|توی|تو)\s+(?:همین|این)\s+(?:صفحه|لیست|ها)\s+)?(?:(?:چت|پیوی|پی وی|نفر|ردیف|گزینه|گزینه ی|شماره|شماره ی)\s*)?(\S+?)(?:یو|ی|ه|و)?(?:\s+(?:رو|را|و))?(?:\s+(?:باز کن|بازش کن|بزن|انتخاب کن|open|pick))?$');

  /// 1-based position, or -1 for «آخری»; null when [s] isn't an ordinal.
  static int? ordinal(String s) {
    final t = s.trim();
    if (RegExp(r'^(?:(?:از|توی|تو)\s+(?:همین|این)\s+(?:صفحه|لیست)\s+)?(?:آخری|آخرین|اخری|last one|the last)(?:\s+(?:رو|را))?(?:\s+(?:باز کن|بزن|انتخاب کن))?$').hasMatch(t)) return -1;
    var m = _ordRe.firstMatch(t);
    // an ordinal first and up to two misheard words after it («دومی بسکان»)
    if (m == null) {
      final w = t.split(' ');
      if (w.length >= 2 && w.length <= 3) {
        final first = RegExp(r'^(?:اولی|دومی|سومی|چهارمی|پنجمی|ششمی|اول|دوم|سوم|چهارم|پنجم|ششم|آخری)(?:و|یو)?$').hasMatch(w.first) ? ordinal(w.first) : null;
        if (first != null) return first;
        if (w.length == 3 && const {'چت', 'پیوی', 'نفر', 'ردیف'}.contains(w.first)) {
          final second = ordinal(w[1]);
          if (second != null) return second;
        }
      }
      return null;
    }
    var w = m[1]!;
    final digits = w.replaceAllMapped(RegExp('[۰-۹]'), (d) => '${d[0]!.codeUnitAt(0) - 0x06F0}');
    final n = int.tryParse(digits);
    if (n != null) return n >= 1 && n <= 30 ? n : null;
    if (_words.containsKey(w)) {
      // a bare «یک»/«دو» is a number in a sentence, not a choice: only with «شماره» or «ی»
      if (const {'یک', 'یه', 'یکی', 'دو', 'سه', 'چهار', 'پنج', 'شش'}.contains(w) && !t.contains('شماره') && !t.contains('گزینه')) return null;
      return _words[w];
    }
    if (w.endsWith('ی') && _words.containsKey(w.substring(0, w.length - 1))) return _words[w.substring(0, w.length - 1)];
    return null;
  }
}
