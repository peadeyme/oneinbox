/// Item 25 (16-12): the shop's own names win when they *sound* the same.
///
/// Shenava can't be biased toward words while it decodes here (sherpa-onnx gives hotwords only to
/// transducer models; ours is CTC and the app only gets the text back). So the bias is done on
/// the text: a heard word that sounds exactly like one of the shop's names — same letters once
/// Persian sound-alikes are folded (س/ص/ث، ز/ذ/ض/ظ، ت/ط، ه/ح، غ/ق، ا/ع) — is written the way the
/// name is written: «سبحان» → «صبحان» when صبحان is a customer, «ایسل» → «آیسل».
/// Only Persian-script names, only words of 3+ sounds, never a very common word.
class NameBias {
  NameBias._();

  /// Where the names come from (the app sets it: customers, chats, products, the shop).
  static Iterable<String> Function()? source;

  static Map<String, String>? _byKey;
  static DateTime _at = DateTime(2000);

  /// Words never changed, even if a name sounds the same (they're far more likely meant).
  static const _common = {
    'سلام', 'ممنون', 'مرسی', 'باشه', 'آره', 'اره', 'نه', 'بله', 'خیر', 'چطور', 'چند', 'چقدر', 'قیمت', 'سفارش', 'ارسال', 'پیام', 'فردا', 'امروز',
    'دیروز', 'ساعت', 'روز', 'شب', 'صبح', 'عصر', 'ظهر', 'تومن', 'تومان', 'هزار', 'میلیون', 'موجود', 'سایز', 'رنگ', 'آدرس', 'شماره', 'کارت',
    'حساب', 'پست', 'پیک', 'تیپاکس', 'عکس', 'ویدیو', 'ویس', 'صدا', 'سوال', 'جواب', 'حالا', 'الان', 'بعد', 'قبل', 'خیلی', 'کم', 'زیاد', 'همه',
    'هیچ', 'چیز', 'کار', 'خوب', 'بد', 'عالی', 'دست', 'سر', 'سال', 'ماه', 'هفته', 'صد', 'سیصد', 'هفتصد', 'سی', 'سه', 'شصت', 'حتما', 'حتماً',
    'اصلا', 'اصلاً', 'تا', 'با', 'از', 'به', 'که', 'این', 'اون', 'آن', 'هم', 'یا', 'اگه', 'اگر', 'ولی', 'برای', 'رو', 'را',
  };

  /// 26-12: the app's own name is always known. These are what «اینزو» was heard as; none of them is
  /// a word of its own. («این زو» and «این رو» in two pieces: only the first; the second is Persian.)
  static const brand = 'اینزو';
  static const _brandHeard = {'اینزا', 'اینزه', 'اینزوو', 'اینذو', 'اینضو', 'اینظو', 'انزو', 'اینزؤ', 'ینزو', 'عینزو', 'اینزوه', 'ایینزو', 'این‌زو', 'این‌زا'};
  static final _brandTwo = RegExp(r'(^|\s)(?:این|عین|ین) (?:زو|زا|ذو|ضو|زوو)(?=\s|$)');

  /// «اینزا رو باز کن» → «اینزو رو باز کن».
  static String brandText(String t) =>
      t.replaceAllMapped(_brandTwo, (m) => '${m[1]}$brand').split(' ').map((w) => _brandHeard.contains(w) ? brand : w).join(' ');

  static List<String> _brandIn(List<String> words) => brandText(words.join(' ')).split(' ');

  static String key(String w) {
    var s = w.trim().replaceAll('ي', 'ی').replaceAll('ك', 'ک').replaceAll('آ', 'ا').replaceAll('‌', '');
    const fold = {'ص': 'س', 'ث': 'س', 'ذ': 'ز', 'ض': 'ز', 'ظ': 'ز', 'ط': 'ت', 'ح': 'ه', 'ق': 'غ', 'ع': 'ا', 'ؤ': 'و', 'ئ': 'ی', 'ة': 'ه', 'أ': 'ا', 'إ': 'ا'};
    final b = StringBuffer();
    for (final ch in s.split('')) {
      b.write(fold[ch] ?? ch);
    }
    // a doubled sound is one sound
    return b.toString().replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
  }

  static final _fa = RegExp(r'^[؀-ۿ‌]+$');

  static Map<String, String> _names() {
    final now = DateTime.now();
    if (_byKey != null && now.difference(_at).inSeconds < 60) return _byKey!;
    final m = <String, String>{};
    final clash = <String>{};
    for (final full in source?.call() ?? const <String>[]) {
      for (final w in full.split(RegExp(r'[\s_.\-]+'))) {
        if (!_fa.hasMatch(w) || _common.contains(w)) continue;
        final k = key(w);
        if (k.length < 3) continue;
        // two names that sound the same but are written differently: don't guess between them
        if (m.containsKey(k) && m[k] != w) clash.add(k);
        m[k] = w;
      }
    }
    for (final k in clash) {
      m.remove(k);
    }
    _byKey = m;
    _at = now;
    return m;
  }

  /// The heard words, with the shop's names written their way.
  static List<String> apply(List<String> heard) {
    if (heard.isEmpty) return heard;
    final words = _brandIn(heard);
    if (source == null) return words;
    final names = _names();
    if (names.isEmpty) return words;
    var changed = false;
    final out = [
      for (final w in words)
        () {
          if (w.length < 3 || _common.contains(w) || !_fa.hasMatch(w)) return w;
          final n = names[key(w)];
          if (n == null || n == w) return w;
          changed = true;
          return n;
        }(),
    ];
    return changed ? out : words;
  }

  /// Names TinyASR is told it may hear (its own way of leaning toward a word; a few dozen, no more).
  static String hints() => {brand, ..._names().values}.take(40).join('، ');

  /// Forget the cached names (e.g. after a new customer).
  static void refresh() => _byKey = null;
}
