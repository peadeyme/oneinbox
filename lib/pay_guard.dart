import 'digits.dart';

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
    final t = latinDigits(text.replaceAll(_invisible, ''));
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
    String only(String v) => latinDigits(v).replaceAll(RegExp(r'[^0-9]'), '');
    final own = {only(card), 'IR${only(sheba)}'};
    for (final n in numbers(text)) {
      if (!own.contains(n)) return n;
    }
    return null;
  }

  static String tail(String n, bool fa) => '${n.startsWith('IR') ? (fa ? 'شبا' : 'IBAN') : (fa ? 'کارت' : 'card')} •••• ${n.substring(n.length - 4)}';
}
