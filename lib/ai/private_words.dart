/// Passwords, login codes, e-mails, cards and long numbers, found in a text (26-12). Nothing here
/// touches the screen or the network, so it's tested on its own; server/inzo/lib/seller.php has the
/// same rules (`secrets_hide`) for the smart seller on the server.
class PrivateWords {
  /// A word that says a password or a code is near («قرمز» isn't «رمز»).
  static final word = RegExp(
      r'(?<!\p{L})(?:رمز(?!\s?ارز)|پس\s?وو?رد|گذر\s?واژه|کلمه\s?(?:ی\s)?عبور|کد\s*(?:ورود|تای[یی]د|تأیید|تائید|فعال\s?سازی|یک\s?بار|یکبار|پیامک|دو\s?مرحله)|سی\s?وی\s?وی)'
      r'|\b(?:password|passwd|passcode|pass|pwd|otp|pin|cvv2?|2fa)\b|\b(?:verification|login|security|confirmation)\s+code\b',
      caseSensitive: false,
      unicode: true);

  static final _sheba = RegExp(r'IR\s?[0-9۰-۹]{2}[0-9۰-۹\s]{20,}', caseSensitive: false);
  static final _mail = RegExp(r'[A-Za-z0-9_.+-]+@[A-Za-z0-9_-]+\.[A-Za-z0-9_.]*[A-Za-z0-9]');
  static final _digits = RegExp(r'[0-9۰-۹٠-٩][0-9۰-۹٠-٩\s\-]{6,}[0-9۰-۹٠-٩]');
  static final _after = RegExp(r'\b(?:password|passcode|pass|pwd|pin|otp|code)\b(\s*(?:is|:|=)\s*)(\S+)', caseSensitive: false);
  static final _digit = RegExp(r'[0-9۰-۹٠-٩]');
  static final _latin = RegExp(r'[A-Za-z]');
  static final _persian = RegExp(r'[\u0600-\u06FF]');
  static final _known = RegExp(
      r'^(?:apple|appleid|icloud|google|gmail|yahoo|instagram|telegram|whatsapp|facebook|twitter|email|mail|user|username|password|passwd|passcode|pass|code|login|account|wifi|wi-fi|iphone|android|windows|verification|security|confirmation|admin|inzo)[:=،,.]?$',
      caseSensitive: false);

  /// «iPhone15ProMax»: a model's name, not a password.
  static final _model = RegExp(r'^[A-Za-z]{3,}\d{1,3}[A-Za-z]*$');

  static bool about(String s) => word.hasMatch(s);

  /// [s] with every private part given to [put] (its kind and the words) and replaced by what it
  /// returns. [after]: a message just before spoke of a password, so a short one may be it.
  static String each(String s, String Function(String kind, String raw) put, {bool after = false}) {
    var t = s
        .replaceAllMapped(_sheba, (m) {
          final raw = m[0]!.trimRight();
          return '${put('شبا', raw)}${m[0]!.substring(raw.length)}';
        })
        .replaceAllMapped(_mail, (m) => put('ایمیل', m[0]!));
    var near = after && t.trim().split(RegExp(r'\s+')).length <= 3;
    t = t.split('\n').map((line) {
      final here = word.hasMatch(line);
      final secret = here || near;
      // «رمز:» alone, and the password on the next line
      near = here || (near && line.trim().isEmpty);
      final fa = _persian.hasMatch(line);
      var l = line;
      if (secret) {
        l = l.replaceAllMapped(_after, (m) => m[2]!.contains(RegExp(r'[⟦\[]')) ? m[0]! : '${m[0]!.substring(0, m[0]!.length - m[2]!.length)}${put('رمز', m[2]!)}');
      }
      return l.replaceAllMapped(RegExp(r'\S+'), (m) {
        final w = m[0]!;
        if (w.contains(RegExp(r'[⟦⟧\[\]]'))) return w;
        // the marks around it stay
        final core = w.replaceAll(RegExp(r'^[«"“(:=]+|[»"”)،,.؛;:!؟?]+$'), '');
        if (core.isEmpty) return w;
        final hide = secret ? _digit.hasMatch(core) || (_latin.hasMatch(core) && core.length >= 4 && (fa || !here) && !_known.hasMatch(core)) : looks(core);
        return hide ? w.replaceFirst(core, put('رمز', core)) : w;
      });
    }).join('\n');
    return t.replaceAllMapped(_digits, (m) => m[0]!.replaceAll(RegExp(r'[\s\-]'), '').length >= 10 ? put('شماره', m[0]!) : m[0]!);
  }

  /// A word that looks like a password by itself: small and capital letters with digits, or with a sign.
  static bool looks(String w) =>
      w.length >= 8 &&
      w.length <= 40 &&
      !w.contains('/') &&
      !w.contains('://') &&
      !RegExp(r'^[@#]').hasMatch(w) &&
      RegExp(r'^[\x21-\x7E]+$').hasMatch(w) &&
      _digit.hasMatch(w) &&
      _latin.hasMatch(w) &&
      ((RegExp(r'[a-z]').hasMatch(w) && RegExp(r'[A-Z]').hasMatch(w) && !_model.hasMatch(w)) || RegExp(r'[!@#$%^&*]').hasMatch(w));

  static String hide(String s, {bool after = false}) => each(s, (kind, _) => '[$kind]', after: after);

  /// For a text that comes back: the private parts become ⟦1⟧, ⟦2⟧… and [back] puts them in again.
  static (String, List<String>) wrap(String s) {
    final kept = <String>[];
    final t = each(s, (_, raw) {
      kept.add(raw);
      return '⟦${kept.length}⟧';
    });
    return (t, kept);
  }

  /// Null when one of them was lost or said twice.
  static String? back(String s, List<String> kept) {
    final seen = <int>{};
    var bad = false;
    final t = s.replaceAllMapped(RegExp(r'⟦\s*([0-9۰-۹]+)\s*⟧'), (m) {
      final n = int.tryParse(latin(m[1]!)) ?? 0;
      if (n < 1 || n > kept.length || !seen.add(n)) {
        bad = true;
        return '';
      }
      return kept[n - 1];
    });
    return bad || seen.length != kept.length || t.contains(RegExp('[⟦⟧]')) ? null : t;
  }

  static String latin(String s) => s.split('').map((c) {
        final u = c.codeUnitAt(0);
        if (u >= 0x06F0 && u <= 0x06F9) return '${u - 0x06F0}';
        if (u >= 0x0660 && u <= 0x0669) return '${u - 0x0660}';
        return c;
      }).join();
}

/// Is this the answer that was asked for, or the model saying it won't? (26-12: a refusal once landed
/// in the message box, one tap away from the customer.)
class AiAnswer {
  static final _asModel = RegExp(r'(?:به\s?عنوان|من)\s+(?:یک|یه)?\s*(?:هوش مصنوعی|مدل زبانی|مدل هوش)|\bas an ai\b|\blanguage model\b|\bi[’' "'" r']?m (?:just )?an ai\b', caseSensitive: false);
  static final _cannot = RegExp(
      r'نمی[\s\u200c]?(?:تونم|توانم|تونیم|توانیم)|قادر (?:به .{0,30})?نیستم|مجاز نیستم|معذورم|امکان.{0,25}(?:وجود ندار|نیست)|انجام(?:ش)? نمی[\s\u200c]?(?:دم|دهم)',
      caseSensitive: false);
  static final _what = RegExp(
      r'درخواست|بازنویسی|این متن|محتوا|حساس|محرمانه|اطلاعات شخصی|(?:اپل|apple).{0,3}(?:آیدی|ایدی|id)|رمز|پسورد|کمک(?:ت|تون|تان)? (?:کنم|کنیم)|دستورالعمل|سیاست',
      caseSensitive: false);
  static final _en = RegExp(
      r'\b(?:can[’' "'" r']?t|cannot|unable to|won[’' "'" r']?t|not able to)\b.{0,70}\b(?:request|assist|help (?:you )?with|rewrite|sensitive|credentials?|passwords?|personal information|content)\b',
      caseSensitive: false);

  static bool refused(String out) {
    final t = out.trim();
    if (t.isEmpty) return true;
    return _asModel.hasMatch(t) || (_cannot.hasMatch(t) && _what.hasMatch(t)) || _en.hasMatch(t.replaceAll('\n', ' '));
  }

  static String _plain(String s) => PrivateWords.latin(s).replaceAll(RegExp(r'[٬,](?=\d{3})'), '');

  /// The rewritten text, clean, or null when it isn't one: a refusal, an answer to the text, or
  /// something much longer or with other numbers.
  static String? rewritten(String draft, String out) {
    var t = out.trim().replaceAll(RegExp(r'^<{2,3}\s*|\s*>{2,3}$'), '').trim();
    // «متن بازنویسی‌شده:» and the like, on its own in front
    t = t.replaceFirst(RegExp(r'^(?:متن|پیام|نسخه‌ی|نسخه)\s+(?:بازنویسی|اصلاح|ویرایش|مرتب|کوتاه|رسمی)[^\n:]{0,20}[:：]\s*'), '');
    if (!RegExp(r'^["«“]').hasMatch(draft.trim())) t = t.replaceAll(RegExp(r'^["«“]+|["»”]+$'), '').trim();
    if (t.isEmpty) return null;
    if (refused(t) && !refused(draft)) return null;
    final d = draft.trim();
    if (t.length > d.length * 2.5 && t.length > d.length + 80) return null;
    // a question that came back without its question mark was answered
    if (RegExp(r'[?؟]\s*$').hasMatch(d) && !t.contains(RegExp('[?؟]'))) return null;
    // prices, codes and order numbers stay as they were
    final a = _plain(d), b = _plain(t);
    for (final m in RegExp(r'\d{3,}').allMatches(a)) {
      if (!b.contains(m[0]!)) return null;
    }
    if (!RegExp(r'هزار|میلیون|میلیارد|صد|thousand|million|hundred|\dk\b', caseSensitive: false).hasMatch(d)) {
      for (final m in RegExp(r'\d{3,}').allMatches(b)) {
        if (!a.contains(m[0]!)) return null;
      }
    }
    return t;
  }
}
