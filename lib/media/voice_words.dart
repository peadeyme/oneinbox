/// The assistant's voice (26-12): a written text → what is said, and the sounds of it.
///
/// Three steps, all plain text work (tested on their own):
///  - [sayable]: numbers, prices, phones, times and Latin words as words; no emoji, no links
///  - [clausesOf]: short pieces, so the first one starts soon
///  - [soundsOf]: the reading model's letters, corrected for spoken Persian, → the voice's numbers
///
/// The list of corrections was made by listening (the project's «inzo-voice-pronunciation» note).

const _ones = ['', 'یک', 'دو', 'سه', 'چهار', 'پنج', 'شیش', 'هفت', 'هشت', 'نه'];
const _teens = ['ده', 'یازده', 'دوازده', 'سیزده', 'چهارده', 'پونزده', 'شونزده', 'هفده', 'هجده', 'نوزده'];
const _tens = ['', 'ده', 'بیست', 'سی', 'چهل', 'پنجاه', 'شصت', 'هفتاد', 'هشتاد', 'نود'];
const _hundreds = ['', 'صد', 'دویست', 'سیصد', 'چهارصد', 'پونصد', 'شیشصد', 'هفتصد', 'هشتصد', 'نهصد'];
const _months = ['', 'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', 'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'];

/// Latin words shops use every day.
const _latin = {
  'instagram': 'اینستاگرام', 'insta': 'اینستا', 'telegram': 'تلگرام', 'whatsapp': 'واتساپ', 'google': 'گوگل', 'youtube': 'یوتیوب', 'inzo': 'اینزو',
  'ok': 'اوکی', 'okay': 'اوکی', 'hi': 'های', 'hello': 'هلو', 'thanks': 'تنکس', 'size': 'سایز', 'id': 'آیدی', 'direct': 'دایرکت', 'dm': 'دایرکت',
  'post': 'پست', 'story': 'استوری', 'reel': 'ریلز', 'reels': 'ریلز', 'link': 'لینک', 'online': 'آنلاین', 'offline': 'آفلاین', 'vip': 'وی آی پی',
  'xs': 'ایکس اسمال', 's': 'اسمال', 'm': 'مدیوم', 'l': 'لارج', 'xl': 'ایکس لارج', 'xxl': 'دو ایکس لارج', '2xl': 'دو ایکس لارج', '3xl': 'سه ایکس لارج', 'free': 'فری',
  'iphone': 'آیفون', 'apple': 'اپل', 'samsung': 'سامسونگ', 'xiaomi': 'شیائومی', 'nike': 'نایک', 'adidas': 'آدیداس', 'zara': 'زارا', 'pro': 'پرو', 'max': 'مکس', 'plus': 'پلاس',
  'sms': 'اس ام اس', 'pdf': 'پی دی اف', 'wifi': 'وای فای', 'wi-fi': 'وای فای', 'vpn': 'وی پی ان', 'usb': 'یو اس بی', 'gb': 'گیگ', 'tb': 'ترا', 'mb': 'مگ', 'cm': 'سانت', 'kg': 'کیلو', 'ai': 'هوش مصنوعی',
};

String _under1000(int n) {
  final parts = <String>[];
  if (n >= 100) parts.add(_hundreds[n ~/ 100]);
  final r = n % 100;
  if (r >= 10 && r < 20) {
    parts.add(_teens[r - 10]);
  } else {
    if (r >= 20) parts.add(_tens[r ~/ 10]);
    if (r % 10 > 0) parts.add(_ones[r % 10]);
  }
  return parts.join(' و ');
}

/// 12300000 → «دوازده میلیون و سیصد هزار».
String numberWords(int n) {
  if (n == 0) return 'صفر';
  if (n < 0) return 'منفی ${numberWords(-n)}';
  const scales = ['', 'هزار', 'میلیون', 'میلیارد', 'هزار میلیارد'];
  final parts = <String>[];
  var rest = n;
  for (var i = 0; rest > 0 && i < scales.length; i++) {
    final x = rest % 1000;
    rest = rest ~/ 1000;
    if (x == 0) continue;
    parts.add(i == 1 && x == 1 ? 'هزار' : '${_under1000(x)} ${scales[i]}'.trim());
  }
  return parts.reversed.join(' و ');
}

/// A number that's only digits (a phone, a card, a tracking code), in small groups.
String digitWords(String d) {
  final groups = <String>[];
  if (d.length == 11 && d.startsWith('0')) {
    groups.add(d.substring(0, 4));
    groups.add(d.substring(4, 7));
    groups.add(d.substring(7, 9));
    groups.add(d.substring(9));
  } else {
    for (var i = 0; i < d.length; i += 2) {
      groups.add(d.substring(i, i + 2 > d.length ? d.length : i + 2));
    }
  }
  final out = <String>[];
  for (final g in groups) {
    var zeros = 0;
    while (zeros < g.length && g[zeros] == '0') {
      zeros++;
    }
    final words = <String>[for (var i = 0; i < zeros; i++) 'صفر'];
    if (zeros < g.length) words.add(numberWords(int.parse(g.substring(zeros))));
    out.add(words.join(' '));
  }
  return out.join('، ');
}

String plainDigits(String s) {
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final u = s.codeUnitAt(i);
    if (u >= 0x06F0 && u <= 0x06F9) {
      b.write('${u - 0x06F0}');
    } else if (u >= 0x0660 && u <= 0x0669) {
      b.write('${u - 0x0660}');
    } else {
      b.write(s[i]);
    }
  }
  return b.toString();
}

/// [text] as it is said. [fixes]: words the panel says are read wrong (written → said).
String sayable(String text, [List<(String, String)> fixes = const []]) {
  var s = plainDigits(text.replaceAll('ي', 'ی').replaceAll('ك', 'ک').replaceAll(RegExp(r'[\u200e\u200f\u2066-\u2069\ufeff\u0640]'), ''));
  // the reading model knows only these letters («حتماً» → «حتما»; a zir or zebar stays)
  s = s.replaceAll(RegExp(r'[\u064b-\u064d\u0652-\u065f\u0670]'), '').replaceAll(RegExp(r'[أإٱ]'), 'ا').replaceAll(RegExp(r'[ةۀ]'), 'ه');
  for (final (h, f) in fixes) {
    s = s.replaceAllMapped(RegExp('(^|[^\\u0600-\\u06FF\\u200cA-Za-z])${RegExp.escape(h)}(?![\\u0600-\\u06FF\\u200cA-Za-z])'), (m) => '${m[1]}$f');
  }
  s = s.replaceAll(RegExp(r'https?://\S+|www\.\S+'), ' یه لینک ');
  s = s.replaceAll(RegExp(r'[A-Za-z0-9_.+-]+@[A-Za-z0-9-]+\.[A-Za-z0-9.]+'), ' یه ایمیل ');
  s = s.replaceAllMapped(RegExp(r'@([A-Za-z0-9_.]+)'), (m) => ' آیدی ${m[1]} ');
  // 1,250,000
  s = s.replaceAll(RegExp(r'(?<=\d)[,٬،](?=\d{3}(?!\d))'), '');
  // a phone, written any way
  s = s.replaceAllMapped(RegExp(r'(?<!\d)(?:\+98|0098|0)[ -]?9\d{2}[ -]?\d{3}[ -]?\d{2}[ -]?\d{2}(?!\d)'), (m) {
    final d = m[0]!.replaceAll(RegExp(r'\D'), '');
    return ' ${digitWords('0${d.substring(d.length - 10)}')} ';
  });
  // a card in fours
  s = s.replaceAllMapped(RegExp(r'(?<!\d)\d{4}([ -])\d{4}\1\d{4}\1\d{4}(?!\d)'), (m) => ' ${digitWords(m[0]!.replaceAll(RegExp(r'\D'), ''))} ');
  // 1405/10/5
  s = s.replaceAllMapped(RegExp(r'(?<!\d)(1[34]\d\d)[/-](\d{1,2})[/-](\d{1,2})(?!\d)'), (m) {
    final mo = int.parse(m[2]!), d = int.parse(m[3]!);
    return mo < 1 || mo > 12 || d < 1 || d > 31 ? m[0]! : ' ${numberWords(d)} ${_months[mo]} ${numberWords(int.parse(m[1]!))} ';
  });
  // 14:30
  s = s.replaceAllMapped(RegExp(r'(?<!\d)(\d{1,2}):(\d{2})(?!\d)'), (m) {
    final h = int.parse(m[1]!), mi = int.parse(m[2]!);
    if (h > 24 || mi > 59) return m[0]!;
    return ' ${numberWords(h)}${mi == 0 ? '' : (mi == 30 ? ' و نیم' : ' و ${numberWords(mi)} دقیقه')} ';
  });
  s = s.replaceAll(RegExp(r'(?<=\d)\s*[%٪]'), ' درصد ');
  s = s.replaceAllMapped(RegExp(r'(?<!\d)(\d{1,9})[./٫](\d{1,3})(?!\d)'), (m) => ' ${numberWords(int.parse(m[1]!))}${m[2] == '5' ? ' و نیم' : ' ممیز ${digitsOrNumber(m[2]!)}'} ');
  s = s.replaceAllMapped(RegExp(r'#\s*(?=\d)'), (m) => ' شماره ');
  s = s.replaceAllMapped(RegExp(r'\d+'), (m) => ' ${digitsOrNumber(m[0]!)} ');
  s = s.replaceAllMapped(RegExp(r"[A-Za-z][A-Za-z'-]*"), (m) => ' ${_latin[m[0]!.toLowerCase()] ?? m[0]!} ');
  s = s.replaceAll('×', ' در ').replaceAll('·', '، ').replaceAll('|', '، ').replaceAll('\n', '. ');
  // only what can be said, and the marks a voice follows
  s = s.replaceAll(RegExp(r"[^\u0600-\u06FFA-Za-z\u200c\s.,!?؟،؛;:…—'-]"), ' ');
  s = s.replaceAll(RegExp(r'[\u06D4-\u06ED\u0610-\u061A]'), ' ');
  s = s.replaceAll('تومان', 'تومن');
  s = s.replaceAll(RegExp(r'\s*-+\s*'), ' ');
  s = s.replaceAll(RegExp(r'\s+(?=[.,!?؟،؛;:…])'), '');
  // «. .» «، .» left by an emoji or a line of its own
  s = s.replaceAllMapped(RegExp(r'([.,!?؟،؛;:…])(?:\s*[.,!?؟،؛;:…])+'), (m) => m[1]!);
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.replaceFirst(RegExp(r'^[.,!?؟،؛;:…\s]+'), '');
}

/// 0912…, a tracking code or a card isn't a quantity.
String digitsOrNumber(String d) => d.length > 9 || (d.length > 1 && d.startsWith('0')) ? digitWords(d) : numberWords(int.parse(d));

/// Pieces of at most about [max] letters, cut where a voice would breathe.
List<String> clausesOf(String text, {int max = 90}) {
  final out = <String>[];
  bool says(String x) => RegExp(r'[\u0600-\u06FFA-Za-z]').hasMatch(x);
  void put(String x) {
    var t = x.trim();
    while (t.length > max) {
      var cut = -1;
      for (final w in ['، ', '؛ ', ': ', ' که ', ' و ', ' ولی ', ' ']) {
        final i = t.lastIndexOf(w, max);
        if (i > max ~/ 3) {
          cut = i + (w.length == 2 ? 1 : 0);
          break;
        }
      }
      if (cut < 0) cut = max;
      final a = t.substring(0, cut).trim();
      if (says(a)) out.add(a);
      t = t.substring(cut).trim();
    }
    if (says(t)) out.add(t);
  }

  for (final m in RegExp(r'[^.!?؟…]+[.!?؟…]*').allMatches(text)) {
    put(m[0]!);
  }
  return out;
}

// ───────────── the sounds ─────────────

/// The voice's own table; a sound's number is its place here.
const voiceSymbols = [
  '<pad>', '<bos>', '<eos>', '<sp>', '<unk>', //
  ',', '.', '?', '!', ';', ':', '"', "'", '(', ')', '—', '…',
  'p', 'b', 't', 'd', 'k', 'ɡ', 'f', 'v', 'θ', 'ð', 's', 'z', 'ʃ', 'ʒ', 'h',
  'm', 'n', 'ŋ', 'l', 'ɹ', 'j', 'w', 'tʃ', 'dʒ', 'ɾ', 'ʔ', 'q', 'x', 'r',
  'ə', 'ɐ', 'ɚ', 'ᵻ', 'ɪ', 'i', 'iː', 'ɛ', 'æ', 'ʌ', 'ɑː', 'ɔ', 'ɔː', 'ʊ', 'uː', 'ɜː',
  'eɪ', 'aɪ', 'ɔɪ', 'oʊ', 'aʊ', 'iə', 'oː',
  'ɑːɹ', 'ɔːɹ', 'oːɹ', 'ɪɹ', 'ɛɹ', 'ʊɹ', 'aɪɚ', 'aɪə', 'əl', 'n̩',
  'a', 'e', 'o', 'u', 'ɑ',
];

const _sound = {
  'a': 'a', 'A': 'ɑ', 'e': 'e', 'o': 'o', 'i': 'i', 'u': 'u', 'p': 'p', 'b': 'b', 't': 't', 'd': 'd', 'k': 'k', 'g': 'ɡ', 'q': 'q', '?': 'ʔ',
  'f': 'f', 'v': 'v', 's': 's', 'z': 'z', 'S': 'ʃ', 'Z': 'ʒ', ';': 'ʒ', 'x': 'x', 'h': 'h', 'C': 'tʃ', 'j': 'dʒ', 'm': 'm', 'n': 'n', 'l': 'l', 'r': 'r', 'y': 'j',
};

/// Read wrong by the model, said right here.
const _words = {
  'بهت': 'behet', 'باهاش': 'bAhAS', 'باهات': 'bAhAt', 'زحمت': 'zahmat', 'صدام': 'sedAm', 'صدات': 'sedAt', 'صداتو': 'sedAto', 'صداش': 'sedAS', //
  'اینزو': '?inzo', 'اینزوام': '?inzo?am', 'میشه': 'miSe', 'نمیشه': 'nemiSe', 'دایرکت': 'dAyrekt', 'دایرکتش': 'dAyrekteS', 'موجودیش': 'mojudiS', 'رهگیریش': 'rahgiriS',
  'جوابن': 'javAban', 'مرسی': 'mersi', 'سلام': 'salAm', 'صبح': 'sob', 'دوازده': 'davAzda', 'یازده': 'yAzda', 'سیزده': 'sizda', 'چهارده': 'CAhArda', 'اولیش': '?avvaliS',
  'شیش': 'SiS', 'شیشصد': 'SiSsad', 'پونصد': 'punsad', 'پونزده': 'punzda', 'شونزده': 'Sunzda', 'هفده': 'hivda', 'هجده': 'hijda', 'نوزده': 'nuzda',
};
const _keepS = {'آتش', 'کفش', 'نقش', 'بخش', 'پخش', 'درفش'};
const _ownT = {'دست', 'پیام', 'سفارش', 'پول', 'آدرس', 'رسید', 'کد', 'فاکتور', 'جنس', 'پست', 'کارت', 'حساب', 'اسم', 'عکس', 'ویس', 'محصول', 'مشکل', 'سوال', 'جواب', 'وقت', 'خودت'};
const _beforeInzo = {'دستیار', 'سایت', 'ربات', 'پشتیبانی', 'برنامه', 'اپ', 'تیم', 'پنل', 'پیج', 'اپلیکیشن', 'تلگرام', 'چت', 'حساب', 'اشتراک', 'فروشنده'};

/// Words nothing is joined to: «مانتو رو», «سایز موجوده», «پیام داری».
final _apart = RegExp(r'^(?:رو|را|هم|که|یا|اگه|اگر|ولی|اما|چون|تا|از|به|با|تو|توی|برای|واسه|و|نه|بله|آره|نیست|هست|شد|شده|کرد|کرده|کن|کنم|بزن|بگو|بنویس|بفرست|دارم|داری|داره|داریم|دارید|دارین|ندارم|نداری|نداره|نداریم|ندارید|موجوده|موجود|نوشته|نوشت|گفته|گفت|فرستاد|فرستاده|می\u200c.+|نمی\u200c.+|میشه|نمیشه|میاد|میره|یه|یک|دو|سه|چهار|پنج|شش|هفت|هشت|نه|ده|بیست|سی|چهل|پنجاه|شصت|هفتاد|هشتاد|نود|صد|دویست|سیصد|هزار)$');
const _colors = {'کرم', 'مشکی', 'سفید', 'قرمز', 'آبی', 'سبز', 'صورتی', 'طوسی', 'زرد', 'بنفش', 'سرمه‌ای', 'قهوه‌ای', 'نارنجی', 'یاسی', 'زرشکی', 'نقره‌ای', 'طلایی'};

/// The model's reading of [text], corrected word by word.
String spokenReading(String text, String read) {
  final w = text.trim().split(RegExp(r'\s+')), p = read.trim().split(RegExp(r'\s+'));
  if (w.length != p.length) return read; // not word for word: its own reading stays
  final out = <String>[];
  final notPersian = RegExp(r'[^\u0600-\u06FF\u200c]');
  for (var i = 0; i < w.length; i++) {
    final t = w[i].replaceAll(notPersian, '');
    final x = p[i].replaceAll('sh', 'S').replaceAll('kh', 'x').replaceAll('ch', 'C');
    var ez = RegExp(r'-(?:ye|e)$').firstMatch(x)?[0] ?? '';
    final s = x.substring(0, x.length - ez.length);
    final next = i + 1 < w.length ? w[i + 1].replaceAll(notPersian, '') : '';
    // «قیمت مانتو چنده»: nothing joins the word before the question
    if (RegExp(r'^(?:چنده|چیه|کجاست|کیه|چقدره|چطوره)$').hasMatch(next)) ez = '';
    // nor one before «رو / هم / موجوده / چهل», nor «کرم» in «کرم رنگ» and «رنگ» in «رنگ سایز»
    if (_apart.hasMatch(next) || (next == 'رنگ' && _colors.contains(t)) || (t == 'رنگ' && next == 'سایز')) ez = '';
    var y = '$s$ez';
    if (t == 'و' && i > 0 && i < w.length - 1) {
      final q = out.last.replaceAll(RegExp(r'-(?:ye|e)$'), '');
      out[out.length - 1] = q + (q.endsWith('i') ? 'yo' : (RegExp(r'[aAeou]$').hasMatch(q) ? 'vo' : 'o'));
      continue;
    }
    if (_beforeInzo.contains(t) && next.startsWith('اینزو') && ez.isEmpty) {
      y = s + (RegExp(r'[aAeoiu]$').hasMatch(s) ? '-ye' : '-e');
    } else if (_words[t] != null) {
      y = '${_words[t]}${t == 'سلام' || t == 'مرسی' || t == 'زحمت' ? '' : ez}';
    } else if (t.endsWith('ه\u200cش')) {
      y = s.replaceFirst(RegExp(r'eS$'), 'aS') + ez;
    } else if (t.endsWith('ه\u200cت')) {
      y = s.replaceFirst(RegExp(r'et$'), 'at') + ez;
    } else if (t.endsWith('ش') && t.length > 3 && !_keepS.contains(t) && RegExp(r'[^aAeoiu]aS$').hasMatch(s)) {
      y = s.replaceFirst(RegExp(r'aS$'), 'eS') + ez;
    } else if (t.endsWith('ت') && _ownT.contains(t.substring(0, t.length - 1)) && RegExp(r'[^aAeoiu](?:at|t)$').hasMatch(s)) {
      y = s.replaceFirst(RegExp(r'a?t$'), 'et');
    }
    out.add(y);
  }
  return out.join(' ');
}

/// One word of the reading → its sounds, with the last vowel stressed.
List<(String, int)> _persianWord(String raw) {
  final m = RegExp(r'^(.+?)-(ye|e)$').firstMatch(raw);
  var stem = (m == null ? raw : m[1]!).replaceAll('-', '');
  if (RegExp(r'^\?[aAeoiu]').hasMatch(stem)) stem = stem.substring(1);
  final out = <(String, int)>[];
  for (var i = 0; i < stem.length; i++) {
    if (stem.startsWith('zh', i)) {
      out.add(('ʒ', 0));
      i++;
      continue;
    }
    final x = _sound[stem[i]];
    if (x != null) out.add((x, 0));
  }
  for (var i = out.length - 1; i >= 0; i--) {
    if (voiceSymbols.indexOf(out[i].$1) >= 46) {
      out[i] = (out[i].$1, 1);
      break;
    }
  }
  if (m != null) {
    if (m[2] == 'ye') out.add(('j', 0));
    out.add(('e', 2));
  }
  return out;
}

const _enLetters = {
  'a': 'eɪ', 'b': 'b iː', 'c': 's iː', 'd': 'd iː', 'e': 'iː', 'f': 'ɛ f', 'g': 'dʒ iː', 'h': 'eɪ tʃ', 'i': 'aɪ', 'j': 'dʒ eɪ', 'k': 'k eɪ', 'l': 'ɛ l', 'm': 'ɛ m', //
  'n': 'ɛ n', 'o': 'oʊ', 'p': 'p iː', 'q': 'k j uː', 'r': 'ɑːɹ', 's': 'ɛ s', 't': 't iː', 'u': 'j uː', 'v': 'v iː', 'w': 'd ʌ b əl j uː', 'x': 'ɛ k s', 'y': 'w aɪ', 'z': 'z iː',
};
const _enPairs = {
  'tion': 'ʃ ə n', 'ch': 'tʃ', 'sh': 'ʃ', 'th': 'θ', 'ph': 'f', 'ng': 'ŋ', 'ee': 'iː', 'ea': 'iː', 'oo': 'uː', 'ou': 'aʊ', 'ow': 'aʊ', 'ai': 'eɪ', 'ay': 'eɪ', 'ck': 'k', //
  'a': 'æ', 'b': 'b', 'c': 'k', 'd': 'd', 'e': 'ɛ', 'f': 'f', 'g': 'ɡ', 'h': 'h', 'i': 'ɪ', 'j': 'dʒ', 'k': 'k', 'l': 'l', 'm': 'm', 'n': 'n', 'o': 'ɑː', 'p': 'p', 'q': 'k',
  'r': 'ɹ', 's': 's', 't': 't', 'u': 'ʌ', 'v': 'v', 'w': 'w', 'x': 'k s', 'y': 'j', 'z': 'z',
};

/// A Latin word (a name, a brand), by simple rules; short ones without a vowel by their letters.
List<(String, int)> _latinWord(String w) {
  final low = w.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  if (low.isEmpty) return const [];
  final parts = <String>[];
  if (low.length <= 4 && !RegExp(r'[aeiouy]').hasMatch(low)) {
    for (var i = 0; i < low.length; i++) {
      parts.add(_enLetters[low[i]]!);
    }
  } else {
    var i = 0;
    while (i < low.length) {
      var took = 0;
      for (final n in [4, 2, 1]) {
        if (i + n > low.length) continue;
        final x = _enPairs[low.substring(i, i + n)];
        if (x == null) continue;
        parts.add(x);
        took = n;
        break;
      }
      i += took == 0 ? 1 : took;
    }
  }
  final out = <(String, int)>[for (final x in parts.join(' ').split(' ')) (x, 0)];
  for (var i = 0; i < out.length; i++) {
    if (voiceSymbols.indexOf(out[i].$1) >= 46) {
      out[i] = (out[i].$1, 1);
      break;
    }
  }
  return out;
}

const _marks = {'،': ',', ',': ',', '.': '.', '؟': '?', '?': '?', '!': '!', '؛': ';', ';': ';', ':': ':', '…': '…', '—': '—'};

/// The numbers the voice is given for one clause: a sound's place in [voiceSymbols] + 84 × its stress.
/// [read] is the reading model (Persian words → its letters). Empty = nothing to say in it.
List<int> soundsOf(String clause, String Function(String persian) read) {
  var c = clause.trim();
  if (c.isEmpty) return const [];
  if (_marks[c[c.length - 1]] == null) c = '$c.';
  final out = <int>[1];
  var last = '<bos>';
  var spoke = false;
  void word(List<(String, int)> l) {
    if (l.isEmpty) return;
    if (voiceSymbols.indexOf(last) >= 17) out.add(3);
    for (final (s, stress) in l) {
      final id = voiceSymbols.indexOf(s);
      if (id < 0) continue;
      out.add(id + 84 * stress);
      last = s;
      spoke = true;
    }
  }

  // Persian and Latin words in turn, between the marks
  for (final m in RegExp(r"[،,.؟?!؛;:…—]|[^،,.؟?!؛;:…—]+").allMatches(c)) {
    final part = m[0]!.trim();
    if (part.isEmpty) continue;
    final mark = _marks[part];
    if (mark != null) {
      if (last != mark) out.add(voiceSymbols.indexOf(mark));
      last = mark;
      continue;
    }
    for (final x in RegExp(r"[A-Za-z][A-Za-z' ]*|[^A-Za-z]+").allMatches(part)) {
      final span = x[0]!.trim();
      if (span.isEmpty) continue;
      if (RegExp(r'[A-Za-z]').hasMatch(span)) {
        for (final w in span.split(' ')) {
          word(_latinWord(w));
        }
      } else if (RegExp(r'[\u0600-\u06FF]').hasMatch(span)) {
        for (final w in spokenReading(span, read(span)).split(' ')) {
          word(_persianWord(w));
        }
      }
    }
  }
  if (!spoke) return const [];
  out.add(2);
  return out;
}
