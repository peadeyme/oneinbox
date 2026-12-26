/// Card numbers and Shebas inside a text — the same rules as the server's lib/shield.php.
/// A team member's message with a card that isn't the shop's never leaves the phone.
class PayGuard {
  PayGuard._();

  static const _bins = {
    '603799', '589210', '627648', '627961', '603770', '628023', '627760', '502908', '627412', '622106', '639194', '627884', '502229', '639347', '639599', '627488', //
    '502910', '621986', '639346', '639607', '636214', '504706', '502806', '502938', '603769', '610433', '991975', '627353', '585983', '589463', '627381', '639370', '636949',
    '505785', '505416', '636795', '628157', '504172', '606373', '507677', '606256', '505801', '505809', '639217', '581874', '505426', '504165', '606737', '585947', '636797', '504193',
  };

  static final _invisible = RegExp('[\uFE0F\u20E3\u200B-\u200F\u202A-\u202E\u2060-\u2069\u00AD\u0640\uFEFF]');
  static final _run = RegExp(r'\d(?:[^\p{L}\d]{0,3}\d){15,}', unicode: true);
  static final _ir = RegExp(r'ir[^a-z0-9]{0,6}$', caseSensitive: false);

  /// Digits of any script (Persian, Arabic, full-width, «styled») → 0-9.
  static String _plain(String t) {
    final b = StringBuffer();
    for (final r in t.runes) {
      final z = r >= 0x1D7CE && r <= 0x1D7FF
          ? (r - 0x1D7CE) % 10
          : const [0x06F0, 0x0660, 0xFF10, 0x0966, 0x09E6].map((x) => r - x).firstWhere((d) => d >= 0 && d < 10, orElse: () => -1);
      b.writeCharCode(z < 0 ? r : 48 + z);
    }
    return b.toString();
  }

  static bool luhn(String d) {
    var sum = 0;
    for (var i = 0; i < d.length; i++) {
      var x = d.codeUnitAt(d.length - 1 - i) - 48;
      if (i.isOdd && (x *= 2) > 9) x -= 9;
      sum += x;
    }
    return sum % 10 == 0;
  }

  /// 24 digits, without «IR».
  static bool sheba(String d) {
    if (d.length != 24) return false;
    var r = 0;
    for (final c in '${d.substring(2)}1827${d.substring(0, 2)}'.codeUnits) {
      r = (r * 10 + c - 48) % 97;
    }
    return r == 1;
  }

  /// '6037…' for a card, 'IR…' for a Sheba, however they're spaced or written.
  static Set<String> numbers(String text) {
    final t = _plain(text.replaceAll(_invisible, ''));
    final out = <String>{};
    for (final m in _run.allMatches(t)) {
      final d = m[0]!.replaceAll(RegExp(r'[^0-9]'), '');
      final ir = _ir.hasMatch(t.substring(0, m.start));
      for (var i = 0; i + 24 <= d.length; i++) {
        final s = d.substring(i, i + 24);
        if (sheba(s) && ((ir && i == 0) || s[2] == '0')) out.add('IR$s');
      }
      for (var i = 0; i + 16 <= d.length; i++) {
        final c = d.substring(i, i + 16);
        if (!luhn(c)) continue;
        if (_bins.contains(c.substring(0, 6)) || (d.length == 16 && '4569'.contains(c[0]))) {
          if (!out.any((o) => o.startsWith('IR') && o.contains(c))) out.add(c);
        }
      }
    }
    return out;
  }

  /// The first card or Sheba in [text] that isn't one of the shop's, or null.
  static String? foreign(String text, {required String card, required String sheba}) {
    if (text.length < 16) return null;
    String only(String v) => _plain(v).replaceAll(RegExp(r'[^0-9]'), '');
    final own = {only(card), 'IR${only(sheba)}'};
    for (final n in numbers(text)) {
      if (!own.contains(n)) return n;
    }
    return null;
  }

  /// Digit groups of a text, in order («6037 99» is one; a word between two of them parts them).
  static List<String> _pieces(String text) =>
      [for (final m in RegExp(r'\d(?:[^\p{L}\d]{0,3}\d)*', unicode: true).allMatches(_plain(text.replaceAll(_invisible, '')))) m[0]!.replaceAll(RegExp(r'[^0-9]'), '')];

  /// 26-12: cards and Shebas that appear only when these texts' digits are put side by side
  /// (a number sent in several messages). Same rules as the server's lib/holds.php.
  static Set<String> inPieces(List<String> texts) {
    final p = [for (final t in texts) ..._pieces(t)];
    final out = <String>{};
    for (var i = 0; i < p.length; i++) {
      var d = '';
      for (var j = i; j < p.length && d.length < 24; j++) {
        d += p[j];
        if (d.length == 24 && d[2] == '0' && PayGuard.sheba(d)) out.add('IR$d');
      }
    }
    final all = p.join();
    for (var i = 0; i + 16 <= all.length; i++) {
      final c = all.substring(i, i + 16);
      if (_bins.contains(c.substring(0, 6)) && luhn(c) && !out.any((o) => o.contains(c))) out.add(c);
    }
    return out;
  }

  static Set<String> _own(String card, String sheba) {
    String only(String v) => _plain(v).replaceAll(RegExp(r'[^0-9]'), '');
    return {only(card), 'IR${only(sheba)}'};
  }

  static String? foreignInPieces(List<String> texts, {required String card, required String sheba}) {
    final own = _own(card, sheba);
    for (final n in inPieces(texts)) {
      if (!own.contains(n)) return n;
    }
    return null;
  }

  /// The shop's own card or Sheba is in it (a digit or two may have been misread).
  static bool hasOwn(String text, {required String card, required String sheba}) {
    final all = _pieces(text).join();
    for (final o in _own(card, sheba)) {
      final d = o.replaceAll('IR', '');
      if (d.length < 16) continue;
      for (var i = 0; i + d.length <= all.length; i++) {
        var off = 0;
        for (var k = 0; k < d.length && off <= 2; k++) {
          if (all.codeUnitAt(i + k) != d.codeUnitAt(k)) off++;
        }
        if (off <= 2) return true;
      }
    }
    return false;
  }

  /// Something that is written like a card or a Sheba, but isn't a valid one (a digit misread, or
  /// changed on purpose). Post codes, tracking numbers, phones and barcodes don't count.
  static bool looksLike(String text, {required String card, required String sheba}) {
    if (hasOwn(text, card: card, sheba: sheba)) return false;
    final t = _plain(text.replaceAll(_invisible, ''));
    // four by four, the way it stands on a card (the last or first group may miss a digit)
    if (RegExp(r'(?<!\d)\d{4}[^\p{L}\d]{1,3}\d{4}[^\p{L}\d]{1,3}\d{4}[^\p{L}\d]{1,3}\d{3,4}(?![\d])', unicode: true).hasMatch(t)) return true;
    if (RegExp(r'\bir[^a-z0-9]{0,4}(?:\d[^\p{L}\d]{0,3}){16,}', caseSensitive: false, unicode: true).hasMatch(t)) return true;
    // a known bank's first six digits, and about as long as a card
    for (final d in _pieces(text)) {
      if (d.length >= 14 && d.length <= 18 && _bins.any(d.startsWith)) return true;
    }
    return RegExp('شماره ?کارت|شبا', unicode: true).hasMatch(text) && _pieces(text).any((d) => d.length >= 12 && !d.startsWith('0'));
  }

  static const _word = {
    'صفر': 0, 'یک': 1, 'یه': 1, 'دو': 2, 'سه': 3, 'چهار': 4, 'چار': 4, 'پنج': 5, 'پنچ': 5, 'شش': 6, 'شیش': 6, 'هفت': 7, 'هشت': 8, 'نه': 9, 'ده': 10, 'یازده': 11, 'دوازده': 12,
    'سیزده': 13, 'چهارده': 14, 'چارده': 14, 'پانزده': 15, 'پونزده': 15, 'شانزده': 16, 'شونزده': 16, 'هفده': 17, 'هیفده': 17, 'هجده': 18, 'هیجده': 18, 'هژده': 18, 'نوزده': 19,
    'بیست': 20, 'سی': 30, 'چهل': 40, 'پنجاه': 50, 'شصت': 60, 'شست': 60, 'هفتاد': 70, 'هشتاد': 80, 'نود': 90, 'صد': 100, 'یکصد': 100, 'دویست': 200, 'سیصد': 300, 'چهارصد': 400,
    'چارصد': 400, 'پانصد': 500, 'پونصد': 500, 'ششصد': 600, 'شیشصد': 600, 'هفتصد': 700, 'هشتصد': 800, 'نهصد': 900,
  };

  /// Said between two parts of a number; they don't part it.
  static const _filler = {'و', 'بعد', 'بعدش', 'فاصله', 'خط', 'تیره', 'خب', 'دیگه', 'سپس'};

  /// Numbers said out loud, as digits side by side, the way people read a card:
  /// «شصت و سی و هفت، نود و نه» → «60 37 99».
  static String spoken(String text) {
    final ws = _plain(text.replaceAll('\u200c', ' ').replaceAll(RegExp('[ي]'), 'ی').replaceAll(RegExp('[ك]'), 'ک'))
        .replaceAll(RegExp(r'(?<=\d)[٬,](?=\d)'), '')
        .replaceAll(RegExp(r'[،,.؛:!؟?()«»\-–_\n]'), ' ')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList();
    final out = <String>[];
    int? cur;
    var and = false, zeros = 0;
    var held = <String>[]; // fillers since the last number: dropped if a number follows
    void flush() {
      if (cur != null) out.add('${'0' * zeros}$cur');
      cur = null;
      zeros = 0;
    }

    for (var i = 0; i < ws.length; i++) {
      final w = ws[i];
      final digits = RegExp(r'^\d+$').hasMatch(w);
      // «دو تا صفر» → 00
      if (_word.containsKey(w) && _word[w]! >= 2 && _word[w]! <= 4 && i + 2 < ws.length && ws[i + 1] == 'تا' && (_word[ws[i + 2]] ?? 10) < 10) {
        flush();
        out.add('${_word[ws[i + 2]]}' * _word[w]!);
        i += 2;
        held = [];
        and = false;
        continue;
      }
      if (w == 'هزار' && cur != null && cur! < 1000 && cur! > 0) {
        cur = cur! * 1000;
        and = false;
        continue;
      }
      final v = _word[w];
      if (v != null || digits) {
        held = [];
        if (digits && (w.length > 3 || w.startsWith('0') || !and)) {
          flush();
          out.add(w);
        } else {
          final x = v ?? int.parse(w);
          final c = cur;
          final joins = and && c != null && c > 0 && x > 0 && x < (c % 1000 == 0 ? 1000 : (c % 100 == 0 ? 100 : (c % 10 == 0 ? 10 : 0)));
          if (joins) {
            cur = c + x;
          } else {
            flush();
            cur = x;
          }
        }
        and = false;
        continue;
      }
      if (_filler.contains(w) && (cur != null || (out.isNotEmpty && RegExp(r'^\d+$').hasMatch(out.last)))) {
        and = w == 'و';
        held.add(w);
        if (w != 'و') flush();
        continue;
      }
      flush();
      out.addAll(held);
      held = [];
      and = false;
      out.add(w);
    }
    flush();
    return out.join(' ');
  }

  static String tail(String n, bool fa) => '${n.startsWith('IR') ? (fa ? 'شبا' : 'IBAN') : (fa ? 'کارت' : 'card')} •••• ${n.substring(n.length - 4)}';
}
