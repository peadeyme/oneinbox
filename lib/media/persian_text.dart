/// Tidies what the voice model wrote, before it's shown:
/// spelled numbers become digits («دو میلیون و نهصد» → «۲٬۹۰۰٬۰۰۰»), «می کنیم» gets its
/// half-space, and anything in a script nobody here speaks (a stray «你好») is dropped.
class PersianText {
  PersianText._();

  static const _u = {'صفر': 0, 'یک': 1, 'دو': 2, 'سه': 3, 'چهار': 4, 'پنج': 5, 'شش': 6, 'شیش': 6, 'هفت': 7, 'هشت': 8, 'نه': 9};
  static const _t = {
    'ده': 10, 'یازده': 11, 'دوازده': 12, 'سیزده': 13, 'چهارده': 14, 'پانزده': 15, 'پونزده': 15, 'شانزده': 16, 'شونزده': 16,
    'هفده': 17, 'هیفده': 17, 'هجده': 18, 'هیجده': 18, 'نوزده': 19,
  };
  static const _ty = {'بیست': 20, 'سی': 30, 'چهل': 40, 'پنجاه': 50, 'شصت': 60, 'هفتاد': 70, 'هشتاد': 80, 'نود': 90};
  static const _h = {
    'صد': 100, 'یکصد': 100, 'دویست': 200, 'سیصد': 300, 'چهارصد': 400, 'پانصد': 500, 'پونصد': 500,
    'ششصد': 600, 'شیشصد': 600, 'هفتصد': 700, 'هشتصد': 800, 'نهصد': 900,
  };
  static const _s = {'هزار': 1000, 'میلیون': 1000000, 'ملیون': 1000000, 'میلیارد': 1000000000};

  /// Alone, these are more often ordinary words («نه» = no, «یک روز», «سی دی»).
  static const _aloneNotNumber = {'یک', 'نه', 'سی', 'ده', 'صد', 'هزار', 'دو'};

  static int? _val(String w) => _u[w] ?? _t[w] ?? _ty[w] ?? _h[w];
  static bool _isNum(String w) => _val(w) != null || _s.containsKey(w);

  static const _fa = '۰۱۲۳۴۵۶۷۸۹';
  static String _faDigits(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('٬');
      b.write(_fa[s.codeUnitAt(i) - 48]);
    }
    return b.toString();
  }

  /// Spoken numbers → Persian digits.
  static String numbers(String text) {
    final ws = text.split(' ');
    final out = <String>[];
    var i = 0;
    while (i < ws.length) {
      if (!_isNum(ws[i])) {
        out.add(ws[i++]);
        continue;
      }
      var j = i, total = 0, cur = 0, n = 0;
      var lastNum = i;
      while (j < ws.length && (_isNum(ws[j]) || (ws[j] == 'و' && j + 1 < ws.length && _isNum(ws[j + 1])))) {
        final w = ws[j];
        // «یک دو سه» is counting, not one number: two number words in a row only
        // when the second is «هزار / میلیون / میلیارد» («دو میلیون»)
        if (j > i && w != 'و' && ws[j - 1] != 'و' && !_s.containsKey(w)) break;
        if (w != 'و') {
          final s = _s[w];
          if (s != null) {
            total += (cur == 0 ? 1 : cur) * s;
            cur = 0;
          } else {
            cur += _val(w)!;
          }
          n++;
          lastNum = j;
        }
        j++;
      }
      if (n == 1 && _aloneNotNumber.contains(ws[i])) {
        out.add(ws[i++]);
        continue;
      }
      out.add(_faDigits(total + cur));
      i = lastNum + 1;
    }
    return out.join(' ');
  }

  static final _keep = RegExp(r'[؀-ۿ‌‏a-zA-Z0-9۰-۹٬،؛؟!?.,:\-]');
  static final _space = RegExp(r'\s+');
  static final _mi = RegExp(r'(^|\s)(ن?می) (?=\S)');
  static final _ha = RegExp(r'(\S) (ها|های|هایی|هام|هات|هاش|هامون|هاتون|هاشون|هاشو|هامو|هاتو|تر|ترین)(?=[\s،,.!؟?]|$)');

  /// Drops words in other scripts (the model's rare hallucinations) and odd symbols.
  static String clean(String text) {
    final words = text.split(_space).where((w) {
      if (w.isEmpty) return false;
      var kept = 0;
      for (final r in w.runes) {
        if (_keep.hasMatch(String.fromCharCode(r))) kept++;
      }
      return kept * 2 > w.runes.length;
    }).map((w) => String.fromCharCodes(w.runes.where((r) => _keep.hasMatch(String.fromCharCode(r)))));
    return words.where((w) => w.isNotEmpty).join(' ');
  }

  static final _latin = RegExp(r'^[A-Za-z.\-]+$');
  static final _persian = RegExp(r'[\u0600-\u06FF]');
  static const _tailNoise = {'you', 'thank', 'thanks', 'bye', 'subtitles', 'subtitle', 'by', 'amara.org', 'watching', 'for', 'the', 'end'};

  /// What speech models invent on silence inside Persian text: a long run-together
  /// English «word» («softaudioaudiosentinel») or a trailing «Thank you».
  static String dropStrays(String text) {
    final ws = text.split(' ').where((w) => w.isNotEmpty).toList();
    if (!ws.any(_persian.hasMatch)) return text;
    ws.removeWhere((w) => _latin.hasMatch(w) && w.length >= 13);
    while (ws.isNotEmpty && _latin.hasMatch(ws.last) && _tailNoise.contains(ws.last.toLowerCase().replaceAll(RegExp(r'[.\-]'), ''))) {
      ws.removeLast();
    }
    return ws.join(' ');
  }

  /// Everything, for Persian voice text.
  static String tidy(String text) {
    var t = dropStrays(clean(text.replaceAll('ي', 'ی').replaceAll('ك', 'ک')));
    t = numbers(t);
    t = t.replaceAllMapped(_mi, (m) => '${m[1]}${m[2]}‌');
    t = t.replaceAllMapped(_ha, (m) => '${m[1]}‌${m[2]}');
    return t.replaceAll(_space, ' ').trim();
  }
}
