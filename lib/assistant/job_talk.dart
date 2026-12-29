import '../ai/seller_brain.dart' show ProductFinder;

/// A time said out loud: «ساعت ۹ شب»، «فردا ۸ صبح»، «نیم ساعت دیگه»، «امشب»، «شنبه عصر».
class JobTime {
  JobTime._();

  static const _parts = {'صبح': 9, 'ظهر': 13, 'عصر': 18, 'غروب': 19, 'شب': 21, 'امشب': 21, 'بعدازظهر': 16};
  static const _days = {'شنبه': 6, 'یکشنبه': 7, 'یک شنبه': 7, 'دوشنبه': 1, 'دو شنبه': 1, 'سه شنبه': 2, 'سهشنبه': 2, 'چهارشنبه': 3, 'چهار شنبه': 3, 'پنجشنبه': 4, 'پنج شنبه': 4, 'جمعه': 5};

  static DateTime? parse(String said, {DateTime? now}) {
    final n = now ?? DateTime.now();
    // the days before number words turn into digits («سه شنبه» isn't «3 شنبه»)
    final s0 = ProductFinder.norm(said).replaceAll('بعد از ظهر', 'بعدازظهر').replaceAll('نیم ساعت', '30 دقیقه');
    final s = JobNumber.words(s0);
    final rel = RegExp(r'(\d+) (دقیقه|ساعت|روز) (?:دیگه|دیگر|بعد)').firstMatch(s);
    if (rel != null) {
      final v = int.parse(rel[1]!);
      return n.add(switch (rel[2]) { 'دقیقه' => Duration(minutes: v), 'ساعت' => Duration(hours: v), _ => Duration(days: v) });
    }
    var add = 0;
    var day = false;
    if (RegExp(r'(?:^| )پس فردا(?: |$)').hasMatch(s)) {
      add = 2;
      day = true;
    } else if (RegExp(r'(?:^| )فردا(?: |$)').hasMatch(s)) {
      add = 1;
      day = true;
    } else {
      for (final e in _days.entries.toList()..sort((a, b) => b.key.length - a.key.length)) {
        if (RegExp('(?:^| )${e.key}(?: |\$)').hasMatch(s0)) {
          add = (e.value - n.weekday + 7) % 7;
          if (add == 0) add = 7;
          day = true;
          break;
        }
      }
    }
    String? part;
    for (final p in _parts.keys) {
      if (RegExp('(?:^| )$p(?: |\$)').hasMatch(s)) part = p;
    }
    if (RegExp(r'(?:^| )امشب(?: |$)').hasMatch(s) || part == 'شب' && !day) part = 'شب';
    int? h;
    var m = 0;
    final at = RegExp(r'(?:ساعت )(\d{1,2})(?: (?:و )?(نیم|ربع|\d{1,2})(?: دقیقه)?)?(?: |$)').firstMatch(s) ?? RegExp(r'(?:^| )(\d{1,2})(?: و (نیم|ربع))? (?:صبح|ظهر|عصر|غروب|شب|بعدازظهر)(?: |$)').firstMatch(s);
    if (at != null) {
      h = int.parse(at[1]!);
      final x = at[2];
      m = x == 'نیم' ? 30 : (x == 'ربع' ? 15 : (x == null ? 0 : int.parse(x)));
      if (h > 23 || m > 59) return null;
      if (h == 12 && (part == 'شب')) {
        h = 0;
        if (!day) add = 1;
      } else if (h < 12 && part != null && part != 'صبح' && !(part == 'شب' && h < 5)) {
        h += 12;
      } else if (h < 12 && part == null && !day) {
        // «ساعت ۹»: the next 9 there is, morning or evening
        final morning = DateTime(n.year, n.month, n.day, h, m);
        if (!morning.isAfter(n) && DateTime(n.year, n.month, n.day, h + 12, m).isAfter(n)) h += 12;
      }
    } else if (part != null) {
      h = _parts[part];
    }
    if (h == null) return day ? DateTime(n.year, n.month, n.day + add, 9) : null;
    var d = DateTime(n.year, n.month, n.day + add, h, m);
    if (!d.isAfter(n)) d = d.add(const Duration(days: 1));
    return d;
  }
}

/// Numbers said in words: «یک میلیون و دویست»، «نهصد هزار تومن»، «هشتصد و پنجاه».
class JobNumber {
  JobNumber._();
  static const _w = {
    'صفر': 0, 'یک': 1, 'یه': 1, 'دو': 2, 'سه': 3, 'چهار': 4, 'چار': 4, 'پنج': 5, 'شش': 6, 'شیش': 6, 'هفت': 7, 'هشت': 8, 'نه': 9, 'ده': 10, 'یازده': 11, 'دوازده': 12, 'سیزده': 13, 'چهارده': 14, 'پانزده': 15,
    'پونزده': 15, 'شانزده': 16, 'شونزده': 16, 'هفده': 17, 'هیفده': 17, 'هجده': 18, 'هیجده': 18, 'نوزده': 19, 'بیست': 20, 'سی': 30, 'چهل': 40, 'پنجاه': 50, 'شصت': 60, 'هفتاد': 70, 'هشتاد': 80, 'نود': 90,
    'صد': 100, 'یکصد': 100, 'دویست': 200, 'سیصد': 300, 'چهارصد': 400, 'چارصد': 400, 'پانصد': 500, 'پونصد': 500, 'ششصد': 600, 'شیشصد': 600, 'هفتصد': 700, 'هشتصد': 800, 'نهصد': 900,
  };
  static const _scale = {'هزار': 1000, 'میلیون': 1000000, 'ملیون': 1000000, 'میلیارد': 1000000000};

  static bool _num(String x) => _w.containsKey(x) || _scale.containsKey(x) || RegExp(r'^\d+$').hasMatch(x);

  /// Number words written as digits where they are («ساعت نه شب» → «ساعت 9 شب»). «نه» alone at the
  /// start is a no, «یه» and «سی» in other words stay.
  static String words(String s) {
    final w = s.split(' ');
    final out = <String>[];
    for (var i = 0; i < w.length; i++) {
      final x = w[i];
      if (_w.containsKey(x) && x != 'یه' && !(x == 'نه' && i == 0)) {
        var v = _w[x]!;
        while (i + 2 < w.length && w[i + 1] == 'و' && _w.containsKey(w[i + 2]) && _w[w[i + 2]]! < (v % 100 == 0 ? 100 : (v % 10 == 0 ? 10 : 0))) {
          v += _w[w[i + 2]]!;
          i += 2;
        }
        out.add('$v');
      } else {
        out.add(x);
      }
    }
    return out.join(' ');
  }

  /// A phrase that is only an amount: → toman. «۹۰۰» stays 900 (the caller knows the product).
  static int? money(String phrase) {
    var s = ProductFinder.norm(phrase.replaceAll(RegExp(r'(?<=[\d۰-۹])[,٬،.](?=[\d۰-۹]{3})'), '')).replaceAll(RegExp(r'(?: |^)(?:تومان|تومن|تمن|ت|به|رو|را)(?= |$)'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(RegExp(r' و نیم$'), ' ونیم').replaceAll(' ونیم میلیون', ' ونیم').replaceAll('نیم میلیون', '500 هزار');
    final half = s.endsWith(' ونیم');
    if (half) s = s.substring(0, s.length - 5).trim();
    // «۱٫۲ میلیون» comes as «1 2 میلیون»
    s = s.replaceAllMapped(RegExp(r'^(\d) (\d) میلیون$'), (m) => '${m[1]}${m[2]}00 هزار');
    final w = s.split(' ').where((x) => x.isNotEmpty).toList();
    if (w.isEmpty) return null;
    var total = 0, cur = 0, last = 0;
    var any = false;
    for (final x in w) {
      if (x == 'و') continue;
      if (!_num(x)) return null;
      any = true;
      if (_scale.containsKey(x)) {
        last = _scale[x]!;
        total += (cur == 0 ? 1 : cur) * last;
        cur = 0;
      } else {
        cur += _w[x] ?? int.parse(x);
      }
    }
    if (!any) return null;
    // «یک میلیون و دویست» = 1,200,000 · «یک میلیون و نیم» = 1,500,000
    if (cur > 0 && last >= 1000000 && cur < 1000) cur *= last ~/ 1000;
    if (half) cur += last >= 1000 ? last ~/ 2 : 0;
    final v = total + cur;
    return v > 0 ? v : null;
  }
}

/// What was said around it (D3): the last job, whether a caption is fresh, the open chat.
class JobTalkCtx {
  const JobTalkCtx({this.product = _no, this.lastJob = '', this.captionFresh = false, this.inChat = false, this.sent = false, this.now});
  final bool Function(String name) product;
  final String lastJob;
  final bool captionFresh, inChat, sent;
  final DateTime? now;
  static bool _no(String _) => false;
}

typedef JobHit = (String, Map<String, dynamic>);

/// The assistant's own ear for the job table (C12): what you say → which job, with what. It runs on
/// the phone, before the smart model, and only answers when it's sure (null = not mine).
class JobTalk {
  JobTalk._();

  /// «job:product_price:product=…;price=…»: what a button means.
  static JobHit? command(String text) {
    if (!text.startsWith('job:')) return null;
    final i = text.indexOf(':', 4);
    final id = i < 0 ? text.substring(4) : text.substring(4, i);
    final a = <String, dynamic>{};
    if (i > 0) {
      for (final kv in text.substring(i + 1).split(';')) {
        final e = kv.indexOf('=');
        if (e <= 0) continue;
        final k = kv.substring(0, e), v = kv.substring(e + 1);
        a[k] = v == 'true' ? true : (v == 'false' ? false : (RegExp(r'^-?\d{1,12}$').hasMatch(v) && !const {'who', 'code', 'product', 'word', 'size'}.contains(k) ? int.parse(v) : v));
      }
    }
    return (id, a);
  }

  /// Several jobs in a sentence (two or more, and every part is one) or null.
  static List<JobHit>? plan(String raw, JobTalkCtx ctx) {
    final parts = [
      for (final p in raw.split(RegExp(r'\s*[،,؛;]\s*(?:و\s+|بعدش?\s+|سپس\s+)?|\s+(?:و\s+بعدش?|بعدش|سپس|و)\s+(?=\S)')))
        if (p.trim().isNotEmpty) p.trim()
    ];
    if (parts.length < 2 || parts.length > 6) return null;
    final out = <JobHit>[];
    var c = ctx;
    DateTime? at;
    for (final p in parts) {
      var h = one(p, c);
      // «دایرکت هوشمندش رو هم روشن کن» after a post = for that post
      if (out.any((x) => x.$1 == 'post_new' || x.$1 == 'caption_use' || x.$1 == 'caption') && _smartDm.hasMatch(ProductFinder.norm(p)) && (h == null || h.$1 == 'dm_off' && h.$2['on'] == true || h.$1 == 'dm_post')) {
        h = ('dm_next', {..._dmArgs(p), if (at != null) 'from': at.toIso8601String()});
      }
      if (h == null) return null;
      final t = DateTime.tryParse('${h.$2['at'] ?? ''}');
      if (t != null) at = t;
      out.add(h);
      c = JobTalkCtx(product: ctx.product, lastJob: h.$1, captionFresh: ctx.captionFresh || h.$1 == 'caption', inChat: ctx.inChat && !h.$1.startsWith('caption'), sent: ctx.sent, now: ctx.now);
    }
    // the same job twice in a row is one thing said with «و» in it
    return out.length >= 2 && out.map((x) => x.$1).toSet().length >= 2 ? out : null;
  }

  static final _smartDm = RegExp(r'(?:دایرکت|دیرکت|داریکت)(?: ?های?)? ?(?:هوشمند|خودکار|اتوماتیک)|اتو ?دایرکت|smart dm|auto dm');
  static const _go = r'(?:باز کن|بازش کن|نشون بده|نشونم بده|نشون|بیار|ببینم|open|show)';
  static const _ro = r'(?: رو| را| و)?';

  static String _x(RegExpMatch m, String g) => (m.namedGroup(g) ?? '').trim();
  static String _cut(String s) => s.replaceAll(RegExp(r'^(?:این|اون|محصول|برای|واسه) (?=\S)'), '').replaceAll(RegExp(r' (?:رو|را|هم)$'), '').trim();

  /// What comes after a word in the sentence as it was said (texts are kept word for word).
  static String _after(String raw, RegExp re) {
    final m = re.firstMatch(raw);
    return m == null ? '' : raw.substring(m.end).replaceAll(RegExp(r'^[\s:،,«"]+|[»"\s]+$'), '').trim();
  }

  static Map<String, dynamic> _dmArgs(String raw) {
    final s = ProductFinder.norm(raw);
    final w = RegExp(r'(?:^| )(?:کلمه ی?|کلمه|کلمش|هر کی|هرکی|کی) (?:(?:نوشت|بنویسه|گفت|بگه|کامنت (?:کرد|گذاشت|کنه|بذاره)) )?(?:کلمه ی? )?([^\s]+)').firstMatch(s);
    final word = w == null ? '' : w[1]!;
    final text = _after(raw, RegExp(r'(?:متنش(?: این باشه)?|(?:براش|بهش|دایرکتش?)\s+(?:بفرست|بگو|بنویس))\s*[:،]?\s*'));
    return {
      if (word.isNotEmpty && !RegExp(r'^(?:کامنت|نوشت|گفت|که|رو|برای)$').hasMatch(word)) 'word': RegExp(r'^(?:هرچی|هرچیزی|هر)$').hasMatch(word) ? '*' : word,
      if (RegExp(r'هر کامنت|هر چی|همه ی? ?کامنت').hasMatch(s)) 'word': '*',
      if (text.length > 1) 'text': text,
      // «پست» is said for a reel too, so only «ریلز» narrows it
      if (s.contains('ریلز')) 'kind': 'reel',
    };
  }

  static JobHit? parse(String raw, [JobTalkCtx ctx = const JobTalkCtx()]) => command(raw) ?? one(raw, ctx);

  static JobHit? one(String raw, [JobTalkCtx ctx = const JobTalkCtx()]) {
    raw = raw.replaceAll(RegExp(r'(?<=[\d۰-۹])[,٬،](?=[\d۰-۹]{3}(?![\d۰-۹]))'), '');
    var s = ProductFinder.norm(raw);
    // a message to somebody is never a job, whatever its words are
    if (RegExp(r'^(?:براش|بهش|بهشون|براشون|بنویس|بگو|پیام بده|جواب بده|به .+ (?:بگو|بگین|بنویس|پیام بده|بپرس|جواب بده))(?: |$)').hasMatch(s)) return null;
    s = s.replaceAll(RegExp(r'^(?:لطفا|بی زحمت|میشه|می شه|خب|الان|حالا|دستیار|اینزو|please|بیا) '), '').replaceAll(RegExp(r' (?:لطفا|مرسی|ممنون|please)$'), '').trim();
    s = s.replaceAllMapped(RegExp(r'(پیج|پست|کارت|حساب|اکانت|رمز|محصول|سفارش|چت|کپشن)مو (?=\S)'), (m) => '${m[1]}م رو ').replaceAll('بزار', 'بذار');
    if (s.length < 3) return null;
    return _seller(s, raw, ctx) ?? _studio(s, raw, ctx) ?? _page(s, raw, ctx) ?? _orders(s, raw, ctx) ?? _shop(s, ctx) ?? _products(s, raw, ctx) ?? _rest(s, raw, ctx);
  }

  // ───── the smart seller ─────
  static JobHit? _seller(String s, String raw, JobTalkCtx ctx) {
    RegExpMatch? m;
    if ((m = RegExp('^(?:برو )?(?:تو |توی |به )?مرکز فروش$_ro(?: $_go)?\$').firstMatch(s)) != null) return ('seller_center', {});
    if (RegExp(r'به فروشنده(?: هوشمند)? یاد بده').hasMatch(s)) {
      final f = _after(raw, RegExp(r'یاد\s+بده(?:\s+که)?'));
      return ('seller_teach', {'fact': f, 'question': ''});
    }
    m = RegExp(r'^(?:فروشنده|ربات فروش|فروشنده هوشمند)(?: هوشمند)?(?: رو| را)?(?: (?:تا|برای|واسه) (?<t>.+?))? (?:رو )?(?<v>خاموش|روشن|متوقف|فعال|غیرفعال|غیر فعال)(?: کن| بشه| باشه|ش کن)?(?: تا (?<t2>.+))?$').firstMatch(s) ??
        RegExp(r'^(?<v>خاموش|روشن) کن فروشنده(?: هوشمند)?(?: رو| را)?(?: تا (?<t>.+))?$').firstMatch(s);
    if (m != null) {
      final on = const {'روشن', 'فعال'}.contains(m.namedGroup('v'));
      var t = m.groupNames.contains('t') ? _x(m, 't') : '';
      if (t.isEmpty && m.groupNames.contains('t2')) t = _x(m, 't2');
      DateTime? until;
      if (t.isNotEmpty) {
        final d = RegExp(r'^(\d+|یک|یه|دو|سه|چهار|پنج|شش) ساعت$').hasMatch(JobNumber.words(t).replaceAll('یه', '1'));
        until = JobTime.parse(d ? '${t.replaceAll('یه', 'یک')} دیگه' : t, now: ctx.now);
      }
      return ('seller_on', {'on': on, if (!on && until != null) 'until': until.toIso8601String()});
    }
    if (RegExp(r'(?:به )?(?:هیچ ?کس|هیچکی|هیچ کی|کسی|هیچ مشتری ای?) (?:دیگه )?تخفیف (?:نده|ندین|ندی)|^(?:دیگه )?تخفیف نده$').hasMatch(s)) return ('seller_discount', {'percent': 0});
    m = RegExp(r'(?:تا|حداکثر|نهایت) (?<n>\d+)(?: درصد|٪)? (?:بیشتر )?تخفیف (?:بده|بدی|بدین|بدیم)').firstMatch(JobNumber.words(s));
    if (m != null) return ('seller_discount', {'percent': int.parse(m.namedGroup('n')!)});
    if (RegExp(r'^فروشنده(?: هوشمند)?.*(?:چی|چیا|چقدر|چند تا|چندتا|چیکار).*(?:فروخت|کرد|سفارش)').hasMatch(s) || RegExp(r'(?:کارنامه|گزارش) (?:ی )?فروشنده').hasMatch(s)) {
      return ('seller_report', {'week': RegExp(r'هفته').hasMatch(s)});
    }
    m = RegExp(r'^(?:چت |گفتگوی? )?(?<w>.+?)?(?:^| )(?:رو |را )?خودم (?:می ?گیرم|جواب (?:می ?دم|میدم)|ادامه (?:می ?دم|میدم)|جوابش رو (?:می ?دم|میدم))$').firstMatch(s);
    if (m != null && (RegExp(r'^چت |^گفتگو|^این|^اینو').hasMatch(s) || ctx.inChat)) return ('chat_mine', {'who': _who(_x(m, 'w'))});
    m = RegExp(r'^(?:چت |گفتگوی? )?(?<w>.+?)(?: رو| را)? (?:بسپار|بسپر|بده)(?:ش)? (?:به|دست) فروشنده(?: هوشمند)?$').firstMatch(s) ??
        RegExp(r'^(?:بسپارش|بدش) (?:به|دست) فروشنده(?: هوشمند)?$').firstMatch(s);
    if (m != null) return ('chat_seller', {'who': m.groupNames.contains('w') ? _who(_x(m, 'w')) : ''});
    return null;
  }

  static String _who(String w) => RegExp(r'^(?:این|اینو|این چت|چت|همین|همین چت)$').hasMatch(w.trim()) ? '' : _cut(w);

  // ───── the Studio ─────
  static JobHit? _studio(String s, String raw, JobTalkCtx ctx) {
    RegExpMatch? m;
    if (_smartDm.hasMatch(s)) return null;
    final cap = RegExp(r'کپشن|caption').hasMatch(s);
    if (cap || (ctx.captionFresh && RegExp(r'^(?:کپشن|caption|post_new|dm_)').hasMatch(ctx.lastJob) && !ctx.inChat)) {
      final how = _how(s);
      final fresh = RegExp(r'(?:بنویس|بساز|write)').hasMatch(s) && !RegExp(r'دوباره|از نو|یکی دیگه').hasMatch(s);
      if (how != null && !fresh) return ('caption_change', {'how': how});
      if (RegExp(r'(?:بذار|بذارش|بذارشون|استفاده کن).*(?:رو|روی|تو|توی|برای) (?:پست|ریلز)').hasMatch(s) || RegExp(r'^بذارش (?:رو|روی) پست').hasMatch(s)) {
        final at = JobTime.parse(raw, now: ctx.now);
        return ('caption_use', {if (at != null) 'at': at.toIso8601String()});
      }
      if (cap && !ctx.captionFresh && how != null && !fresh) return ('caption_change', {'how': how});
    }
    if (cap && RegExp(r'بنویس|بساز|بده|درست کن|می ?خوام|write').hasMatch(s)) {
      if (RegExp(r'(?:از روی?|از رو|با|برای) (?:این |یه )?عکس').hasMatch(s)) return ('caption', {'about': '', 'photo': 'pick'});
      m = RegExp(r'(?:برای|واسه|درباره ی?|راجع به|در مورد) (?<a>.+?)(?: (?:رو )?(?:بنویس|بساز|بده|درست کن|می ?خوام).*)?$').firstMatch(s);
      final a = m == null ? '' : _cut(_x(m, 'a').replaceAll(RegExp(r'^(?:پست(?:م)?|ریلز(?:م)?|پیج(?:م)?|من|اینستاگرام)$'), ''));
      return ('caption', {'about': a, if (_how(s) != null) 'how': _how(s)});
    }
    if (RegExp(r'سناریو|سناریوی|فیلم ?نامه|reel script').hasMatch(s) && RegExp(r'بنویس|بساز|بده|write|می ?خوام').hasMatch(s)) {
      m = RegExp(r'(?:برای|واسه|درباره ی?|راجع به) (?<a>.+?)(?: (?:رو )?(?:بنویس|بساز|بده).*)?$').firstMatch(s);
      return ('reel_script', {'about': m == null ? '' : _cut(_x(m, 'a').replaceAll(RegExp(r'^(?:ریلز(?:م)?|پیج(?:م)?)$'), ''))});
    }
    if (RegExp(r'برنامه ?(?:ی )?(?:محتوا ?(?:ی )?|پست ?(?:های? )?)?(?:این |ی این )?هفته').hasMatch(s) && RegExp(r'بچین|بساز|بده|بریز|بنویس|چیه|نشون|plan').hasMatch(s)) return ('week_plan', {});
    m = RegExp(r'(?:برای|واسه) (?<d>(?:یک |دو |سه |چهار |پنج )?شنبه|یکشنبه|دوشنبه|سهشنبه|چهارشنبه|پنجشنبه|جمعه|فردا|امروز) .*ایده').firstMatch(s);
    if (m != null) return ('week_idea', {'day': _x(m, 'd')});
    if (RegExp(r'(?:چی|چیا|چه پست ?هایی|کدوم پست ?ها)(?: رو)? زمان ?بندی|پست ?های زمان ?بندی|زمان ?بندی ?شده ?ها').hasMatch(s)) return ('scheduled', {});
    if (RegExp(r'(?:پس ?زمینه|بک ?گراند).*(?:بردار|حذف|پاک)').hasMatch(s)) return ('photo_tool', {'what': 'bg'});
    if (RegExp(r'(?:کیفیت|وضوح).*(?:عکس|تصویر)|(?:عکس|تصویر).*(?:کیفیت|باکیفیت|واضح)').hasMatch(s) && RegExp(r'بهتر|بالا|واضح|زیاد|باکیفیت').hasMatch(s)) return ('photo_tool', {'what': 'sharp'});
    if (RegExp(r'(?:متن|نوشته).*(?:عکس|تصویر).*(?:دربیار|در بیار|بخون|بنویس|بده)').hasMatch(s)) return ('photo_tool', {'what': 'scan'});
    if (!ctx.inChat && RegExp(r'(?:ویس|صدا).*(?:به متن|متنش)|متن(?: این)? ویس').hasMatch(s)) return ('photo_tool', {'what': 'voice'});
    if (RegExp(r'^(?:یه |یک )?(?:متن رو|متنی رو|اینو|این رو) ترجمه کن$').hasMatch(s) && !ctx.inChat) return ('photo_tool', {'what': 'translate'});
    if (RegExp(r'متن.*(?:به صدا|با صدا بخون|صدا کن)').hasMatch(s)) return ('photo_tool', {'what': 'speak'});
    // C7: a scheduled post at another time («بنداز برای فردا»: the same hour, another day)
    if (!ctx.inChat && RegExp(r'^(?:(?:اون |این )?(?:پست|ریلز|استوری)(?: زمان ?بندی ?شده)?(?: رو)? .{0,40}(?:بنداز|بندازش|ببر|ببرش|بذارش|عوض کن)|(?:بنداز|بندازش|ببرش|بنداز عقب|زمانش رو) .{0,30})(?: .{0,30})?$').hasMatch(s) &&
        RegExp(r'بنداز|ببر|زمانش|زمان ?بندی ?شده').hasMatch(s)) {
      final at = JobTime.parse(raw, now: ctx.now);
      if (at != null) return ('post_move', {'at': at.toIso8601String(), if (!RegExp(r'ساعت|صبح|ظهر|عصر|غروب|شب(?: |$)|دقیقه').hasMatch(s)) 'day': 'yes'});
    }
    // a new post, now or at a time
    final kind = s.contains('ریلز') ? 'reel' : (s.contains('استوری') ? 'story' : (RegExp(r'(?:^| )پست').hasMatch(s) ? 'post' : ''));
    if (kind.isNotEmpty && RegExp(r'^(?:یه |یک |این )?(?:پست|ریلز|استوری)(?: جدید| تازه)?(?: رو)?(?: .{0,30})? (?:بذار|بذارم|آپلود کن|اپلود کن|بساز|منتشر کن|زمان ?بندی کن)$').hasMatch(s)) {
      final at = JobTime.parse(raw, now: ctx.now);
      return ('post_new', {'kind': kind, if (at != null) 'at': at.toIso8601String(), if (s.contains('تلگرام')) 'tg': 'yes'});
    }
    if (!ctx.inChat && RegExp(r'^(?:اینو|این رو|اون رو|اونو|کپشن رو)? ?(?:.{0,30} )?(?:بذارش|بذار|منتشرش کن|منتشر کن|زمان ?بندیش کن|زمان ?بندی کن)$').hasMatch(s)) {
      final at = JobTime.parse(raw, now: ctx.now);
      if (at != null) return ('post_new', {'at': at.toIso8601String(), if (s.contains('تلگرام')) 'tg': 'yes'});
    }
    return null;
  }

  static String? _how(String s) {
    if (RegExp(r'قیمت(?:ش)?(?: رو)?(?: از کپشن)? (?:بردار|حذف|پاک|نباشه|نذار)').hasMatch(s) || RegExp(r'بدون قیمت').hasMatch(s)) return 'noprice';
    if (RegExp(r'هشتگ ?(?:ها|هاش|هاشو|اش)?(?: رو)?(?: از کپشن)? (?:بردار|حذف|پاک|نباشه|نذار)|بدون هشتگ').hasMatch(s)) return 'notags';
    if (RegExp(r'صمیمی|خودمونی|گرم ?تر').hasMatch(s)) return 'warm';
    if (RegExp(r'رسمی|جدی(?!د)').hasMatch(s)) return 'formal';
    if (RegExp(r'کوتاه|خلاصه').hasMatch(s)) return 'short';
    if (RegExp(r'بلند ?تر|طولانی|کامل ?تر').hasMatch(s)) return 'long';
    if (RegExp(r'فروش ?(?:نده|نده تر|بیشتر)|بفروشه|جذاب').hasMatch(s)) return 'sell';
    if (RegExp(r'یکی دیگه|دوباره بنویس|از نو|عوضش کن').hasMatch(s) && s.contains('کپشن')) return 'again';
    return null;
  }

  // ───── the page ─────
  static JobHit? _page(String s, String raw, JobTalkCtx ctx) {
    if (_smartDm.hasMatch(s) || (RegExp(r'(?:این|اون) (?:پست )?نبود').hasMatch(s) && s.contains('دایرکت'))) {
      if (RegExp(r'(?:این|اون) (?:پست )?نبود|پست اشتباه').hasMatch(s)) return ('dm_wrong', {});
      if (RegExp(r'آمار|امار|چند نفر|چقدر').hasMatch(s)) return ('dm_stats', {});
      final off = RegExp(r'خاموش|قطع|غیر ?فعال|متوقف').hasMatch(s);
      final last = RegExp(r'(?:اخرین|آخرین) (?:پست|ریلز)').hasMatch(s);
      if (off) return ('dm_off', {'on': false, 'which': last ? 'last' : 'all'});
      final from = JobTime.parse(raw, now: ctx.now);
      if (!last && RegExp(r'بعدی|جدید|تازه|(?:امشب|شب|فردا|بعدا|عصر|صبح).*(?:می ?ذارم|می ?گذارم|بذارم|میاد|منتشر)|می ?خوام (?:بذارم|منتشر)|که (?:می ?ذارم|بذارم)').hasMatch(s)) {
        // «شب» is from six on; «ساعت ۹» has half an hour before it, so a post that's a bit early counts
        final clock = RegExp(r'\d').hasMatch(JobNumber.words(s));
        var f = from?.subtract(clock ? const Duration(minutes: 30) : const Duration(hours: 3));
        if (f != null && f.isBefore(ctx.now ?? DateTime.now())) f = null;
        return ('dm_next', {..._dmArgs(raw), if (f != null) 'from': f.toIso8601String()});
      }
      if (last || RegExp(r'(?:پست|ریلز)').hasMatch(s) && RegExp(r'بذار|بساز|فعال|روشن|وصل').hasMatch(s)) {
        final m = RegExp(r'(?:پست|ریلز) (?<w>.+?) دایرکت').firstMatch(s) ?? RegExp(r'(?:برای|واسه|روی?) (?:پست|ریلز) (?<w>.+?)$').firstMatch(s);
        final which = last ? 'last' : (s.contains('دیروز') ? 'yesterday' : (m == null ? (s.contains('ریلز') ? 'reel' : 'last') : _cut(_x(m, 'w').replaceAll(RegExp(r' ?(?:دایرکت.*|بذار|بساز)$'), ''))));
        return ('dm_post', {..._dmArgs(raw), 'which': which.isEmpty ? 'last' : which});
      }
      if (RegExp(r'روشن|فعال').hasMatch(s)) return ('dm_off', {'on': true, 'which': 'all'});
      return null;
    }
    if (RegExp(r'چند نفر دایرکت (?:گرفت|رفت)').hasMatch(s)) return ('dm_stats', {});
    final page = RegExp(r'(?:^| )(?:پیج|پیجم|پیجمون|صفحه اینستا|اینستا(?:گرام)?م)(?: |$)').hasMatch(s);
    if (page && RegExp(r'نسبت به|مقایسه|(?:از )?ماه (?:پیش|قبل)|بهتر شده|رشد کرده').hasMatch(s)) return ('page_change', {});
    if (page && RegExp(r'انالیز|آنالیز|تحلیل|بررسی|چطوره|چطور بوده|وضعیت|analy').hasMatch(s)) return ('page_report', {});
    if (RegExp(r'بهترین (?:پست|ریلز)|(?:کدوم|چه) (?:پست|ریلز).*(?:بهتر|بیشتر|گرفت)').hasMatch(s) && !RegExp(r'ساعت|زمان|وقت').hasMatch(s)) return ('page_best', {});
    if (RegExp(r'^(?:کی|چه ساعتی|چه وقتی|چه موقع|کدوم ساعت).*(?:پست|ریلز).*(?:بذارم|بهتره|منتشر)|بهترین (?:ساعت|زمان|وقت).*(?:پست|ریلز|پیج|انتشار)').hasMatch(s)) return ('page_time', {});
    if (s.contains('کامنت') || s.contains('comment')) {
      if (RegExp(r'حذف|پاک|مخفی|پنهان').hasMatch(s)) return ('comment_hide', {});
      if (RegExp(r'جواب (?:بده|بدیم|بدی)|جوابشون رو بده|بی ?جواب|reply|answer').hasMatch(s)) return ('comments_answer', {});
      if (RegExp(r'قیمت').hasMatch(s)) return ('comments_price', {});
    }
    if (RegExp(r'^(?:کی|کیا|چه کسی|چه کسایی|چند نفر) (?:تو |توی )?(?:پیج |کامنت ?ها )?(?:قیمت|قیمتش)(?: رو)? (?:پرسید|خواست|می ?خوا)').hasMatch(s)) return ('comments_price', {});
    if (RegExp(r'خوش ?ا?آ?مد').hasMatch(s) && RegExp(r'اینستا|پیج|دایرکت').hasMatch(s)) return ('page_welcome', {});
    return null;
  }

  // ───── orders ─────
  static final _notOne = RegExp(r'^(?:ها|های|هام|هامو|ام|جدید|تازه|ثبت|امروز|دیروز|این|دیشب|پرداخت|باز|بزن|بگیر|بده|بنویس|هفته|ماه|منتظر|نشده|شده|چند|کی|چیه)(?: |$)');

  static JobHit? _orders(String s, String raw, JobTalkCtx ctx) {
    RegExpMatch? m;
    if (RegExp(r'^(?:پول|واریزی?|پرداخت|رسید) .+ (?:رسید|اومد|امد|تایید|ثبت)').hasMatch(s) && RegExp(r'تایید|ثبت|پول .+ (?:رسید|اومد|امد)').hasMatch(s)) {
      m = RegExp(r'^(?:پول|واریزی?|پرداخت|رسید) (?<w>.+?)(?: رو| را)? (?:رسید|اومد|امد|تایید|ثبت)').firstMatch(s);
      return ('money_ok', {'who': m == null ? '' : _cut(_x(m, 'w'))});
    }
    final o = s.replaceFirst(RegExp(r'^سفارش(?:ه)? (?:شماره ی? ?)?'), 'سفارش ');
    m = RegExp(r'^کد رهگیری (?:سفارش )?(?<w>.+?)(?: رو| را)? (?:بزن |بنویس |ثبت کن |هست |اینه )?(?<c>\d[\d ]{4,})$').firstMatch(s);
    if (m != null) return ('order_sent', {'who': _cut(_x(m, 'w')), 'code': _x(m, 'c').replaceAll(' ', '')});
    if (!o.startsWith('سفارش ')) return null;
    final rest = o.substring(6).trim();
    if (_notOne.hasMatch(rest)) return null;
    m = RegExp(r'^سفارش (?<w>.+?)(?: رو| را)? (?:بزن |بکن )?(?:ارسال شد(?:ه)?|ارسالش کن|فرستادم|فرستاده شد(?:ه)?|پست شد(?:ه)?|رو فرستادم)(?: بزن)?(?: (?:با )?(?:کد)?(?: ?رهگیری)?(?:ش)? ?(?<c>\d[\d ]{3,}))?$').firstMatch(o);
    if (m != null) return ('order_sent', {'who': _cut(_x(m, 'w')), 'code': _x(m, 'c').replaceAll(' ', '')});
    m = RegExp(r'^سفارش (?<w>.+?)(?: رو| را)? (?:بزن )?(?:تحویل (?:داده )?شد(?:ه)?|رسید دستش|به دستش رسید)$').firstMatch(o);
    if (m != null) return ('order_delivered', {'who': _cut(_x(m, 'w'))});
    m = RegExp(r'^سفارش (?<w>.+?)(?: رو| را)? (?:لغو|کنسل)(?:ش)? کن$').firstMatch(o);
    if (m != null) return ('order_cancel', {'who': _cut(_x(m, 'w'))});
    m = RegExp('^سفارش (?<w>.+?)$_ro $_go\$').firstMatch(o);
    if (m != null) return ('order_open', {'who': _cut(_x(m, 'w'))});
    return null;
  }

  // ───── questions about the shop ─────
  static const _bookCats = [
    ('rent', r'اجاره|کرایه (?:مغازه|دفتر|انبار)'),
    ('salary', r'حقوق|دستمزد'),
    ('ads', r'تبلیغ|پروموت|بلاگر|اینفلوئنسر'),
    ('pack', r'بسته بندی|کارتن|پاکت|جعبه|نایلون'),
    ('ship', r'پست|پیک|تیپاکس|چاپار|باربری'),
    ('bills', r'قبض|اینترنت|برق|گاز|تلفن|شارژ'),
    ('fee', r'کارمزد'),
    ('goods', r'خرید (?:کالا|جنس|پارچه|بار)|(?:جنس|پارچه|بار) خرید'),
  ];

  /// The amount in a sentence («… پونصد هزار تومن …»): (toman, where it starts, where it ends).
  /// «۵۰۰ تومن» of an expense is said for five hundred thousand.
  static (int, int, int)? _amount(String s) {
    final w = s.split(' ');
    final e = w.indexWhere((x) => const {'تومن', 'تومان', 'تمن'}.contains(x));
    if (e <= 0) return null;
    var b = e;
    while (b > 0 && (JobNumber._num(w[b - 1]) || const {'و', 'نیم', 'ونیم'}.contains(w[b - 1]))) {
      b--;
    }
    while (b < e && w[b] == 'و') {
      b++;
    }
    if (b == e) return null;
    final v = JobNumber.money(w.sublist(b, e).join(' '));
    return v == null ? null : (v < 1000 ? v * 1000 : v, b, e);
  }

  static JobHit? _book(String s) {
    if (RegExp(r'^(?:کی|کیا|چه کسی|چه کسایی|کیها) .*بدهکار|^(?:طلب|بدهی|بدهکاری)(?: ?(?:ها|هام|هامو|هاش|م|مو))?(?:$| (?:رو|چقدر|چنده|نشون|باز|لیست))|^به کی(?:ا)? بدهکار').hasMatch(s)) return ('book_debts', {});
    if (RegExp(r'(?:سود|خرج|هزینه|درامد|درآمد)').hasMatch(s) && RegExp(r'چقدر|چقد|چنده|چطور|بگو').hasMatch(s) && RegExp(r'ماه').hasMatch(s) && !s.startsWith('چرا')) {
      return ('book_month', {'back': RegExp(r'ماه (?:پیش|قبل|گذشته)').hasMatch(s) ? 1 : 0});
    }
    final m = _amount(s);
    if (m == null) return null;
    final (v, b, e) = m;
    final w = s.split(' ');
    final ship = RegExp(r'^هزینه ?ی? (?:پست|ارسال|پیک|تیپاکس|چاپار) سفارش (.+)$').firstMatch(w.sublist(0, b).join(' '));
    if (ship != null && RegExp(r'^(?:شد|بود|شده)?$').hasMatch(w.sublist(e + 1).join(' '))) return ('order_ship_cost', {'who': _cut(ship[1]!), 'amount': v});
    final rest = [...w.sublist(0, b), ...w.sublist(e + 1)].join(' ').trim();
    if (!RegExp(r'(?:دادم|خرج کردم|خرج شد|هزینه کردم|هزینه شد|پرداخت کردم|خریدم|شد)$').hasMatch(rest)) return null;
    final cat = _bookCats.where((c) => RegExp('(?:^| )(?:${c.$2})').hasMatch(rest)).map((c) => c.$1).firstOrNull;
    if (cat == null && !RegExp(r'خرج|هزینه').hasMatch(rest)) return null;
    final note = rest.replaceAll(RegExp(r'(?:^| )(?:خرج|هزینه|بابت|برای|بابته|پول|رو|را)(?= |$)|(?:دادم|کردم|شد|پرداخت|خریدم)$'), ' ').replaceAll(RegExp(r'(?:^| )(?:خرج|هزینه|پرداخت)(?= |$)'), ' ').replaceAll(RegExp(r' +'), ' ').trim();
    return ('book_add', {'amount': v, 'cat': cat ?? 'other', if (note.isNotEmpty) 'note': note});
  }

  static JobHit? _shop(String s, JobTalkCtx ctx) {
    final k = _book(s);
    if (k != null) return k;
    if (RegExp(r'^چرا .*فروش').hasMatch(s) || RegExp(r'فروش.*(?:چرا|دلیل).*(?:کم|زیاد|پایین|افت|بیشتر|بالا)').hasMatch(s)) return ('sales_why', {'month': s.contains('ماه')});
    if (RegExp(r'(?:کدوم|چه) (?:محصول|جنس|کالا|مدل).*(?:نیارم|نخرم|نیاریم|شارژ نکنم|فروش نمی ?ره|نمی ?فروشه|نفروخته|نرفته)|چی (?:رو )?(?:دیگه )?نیارم').hasMatch(s)) return ('product_drop', {});
    if (RegExp(r'پر ?فروش|(?:چی|کدوم محصول) (?:رو )?(?:از همه )?بیشتر (?:فروخت|فروش)').hasMatch(s)) return ('product_top', {});
    return null;
  }

  // ───── products ─────
  static JobHit? _products(String s, String raw, JobTalkCtx ctx) {
    RegExpMatch? m;
    if (RegExp(r'کد تخفیف|discount code').hasMatch(s) && RegExp(r'بساز|درست کن|بزن|make').hasMatch(s)) {
      final w = JobNumber.words(s);
      final p = RegExp(r'(\d+) ?(?:درصدی|درصد|٪)').firstMatch(w) ?? RegExp(r'(\d+)').firstMatch(w);
      final code = RegExp(r'(?:به )?(?:اسم|نام)\s+([A-Za-z0-9]+)').firstMatch(raw)?[1] ?? '';
      final d = RegExp(r'(\d+) روزه?').firstMatch(w);
      return ('discount_make', {if (p != null) 'percent': int.parse(p[1]!), 'code': code, if (d != null) 'days': int.parse(d[1]!)});
    }
    m = RegExp('^محصول (?<p>.+?)$_ro (?:حذف|پاک)(?:ش)? کن\$').firstMatch(s);
    if (m != null) return ('product_delete', {'product': _cut(_x(m, 'p'))});
    m = RegExp('^(?:محصول|صفحه ی? ?محصول) (?<p>.+?)$_ro $_go\$').firstMatch(s);
    if (m != null) return ('product_open', {'product': _cut(_x(m, 'p'))});

    // prices
    m = RegExp(r'^قیمت(?:ش|شون)(?: رو| را)? (?:بکن|بذار|کن|عوض کن به|عوض کن بذار) (?<n>.+)$').firstMatch(s) ?? RegExp(r'^قیمت(?:ش|شون)(?: رو| را)? (?<n>.+?) (?:بکن|بذار|کن)$').firstMatch(s);
    if (m != null) {
      final v = JobNumber.money(_x(m, 'n'));
      if (v != null) return ('product_price', {'product': '', 'price': v});
    }
    m = RegExp(r'^قیمت (?:محصول )?(?<p>.+?)(?: رو| را)? (?:بکن|بذار|عوض کن به|عوض کن بذار|برسون به|بشه|شد|کن) (?<n>.+)$').firstMatch(s) ??
        RegExp(r'^قیمت (?:محصول )?(?<p>.+?) (?:رو|را) (?<n>.+?) (?:بکن|بذار|کن|بشه)$').firstMatch(s);
    if (m != null) {
      final v = JobNumber.money(_x(m, 'n'));
      if (v != null) return ('product_price', {'product': _cut(_x(m, 'p')), 'price': v});
    }
    m = RegExp(r'^(?<p>.+?) (?:رو|را) (?:بکن|بذار) (?<n>.+)$').firstMatch(s);
    if (m != null) {
      final v = JobNumber.money(_x(m, 'n'));
      if (v != null && (v >= 10000 || RegExp(r'توم[اه]?ن|هزار|میلیون').hasMatch(s)) && ctx.product(_x(m, 'p'))) return ('product_price', {'product': _cut(_x(m, 'p')), 'price': v});
    }

    // stock
    final z = RegExp(r'(?:^| )سایز (?<z>\S+)').firstMatch(s);
    final size = z == null ? '' : z.namedGroup('z')!;
    String name(String x) => _cut(x.replaceAll(RegExp(r'(?:^| )(?:سایز \S+|رنگ|موجودی|از|ی)(?= |$)'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim());
    m = RegExp(r'^(?<p>.+?)(?: دیگه)? (?:تموم|تمام) شد(?:ه)?$|^(?<q>.+?) (?:ناموجود(?: شد| کن)?|موجود نیست|دیگه نداریم)$').firstMatch(s);
    if (m != null) {
      final p = name(_x(m, 'p').isEmpty ? _x(m, 'q') : _x(m, 'p'));
      if (p.isEmpty ? size.isNotEmpty : ctx.product(p)) return ('product_stock', {'product': p, 'size': size, 'n': 0});
    }
    final w = JobNumber.words(s);
    m = RegExp(r'^موجودی(?:ش)?(?: (?<p>.+?))?(?: رو| را)? (?:بکن|بذار|کن|شد|شده|بشه) (?<n>\d+)(?: تا| عدد)?$').firstMatch(w) ?? RegExp(r'^موجودی(?:ش)?(?: (?<p>.+?))? (?:رو|را) (?<n>\d+)(?: تا| عدد)? (?:بکن|بذار|کن)$').firstMatch(w);
    if (m != null) return ('product_stock', {'product': name(_x(m, 'p')), 'size': size, 'n': int.parse(m.namedGroup('n')!)});
    m = RegExp(r'^(?<n>\d+)(?: تا| عدد) (?:به (?:موجودی )?)?(?<p>.+?)(?: رو| را)? (?:اضافه کن|اضافه شد|اومد|رسید)$').firstMatch(w);
    if (m != null && ctx.product(name(_x(m, 'p')))) return ('product_stock', {'product': name(_x(m, 'p')), 'size': size, 'add': int.parse(m.namedGroup('n')!)});

    // sell it or not
    m = RegExp(r'^(?:دیگه )?(?<p>.+?)(?: رو| را)? (?:دیگه )?(?:نفروش|نفروشید|نفروشیم)$').firstMatch(s) ?? RegExp(r'^فروش (?<p>.+?)(?: رو| را)? (?:ببند|متوقف کن|قطع کن)$').firstMatch(s);
    if (m != null) return ('product_active', {'product': _cut(_x(m, 'p').replaceAll(RegExp(r'^دیگه '), '')), 'on': false});
    m = RegExp(r'^(?<p>.+?)(?: رو| را)? (?:دوباره )(?:بفروش|بفروشیم)$').firstMatch(s) ?? RegExp(r'^فروش (?<p>.+?)(?: رو| را)? (?:باز کن|شروع کن)$').firstMatch(s);
    if (m != null && ctx.product(_x(m, 'p'))) return ('product_active', {'product': _cut(_x(m, 'p')), 'on': true});

    // what's there
    m = RegExp(r'^(?<p>.+?) (?:چی|چه (?:رنگی|سایزی|رنگ ?هایی|سایز ?هایی)|چند ?تا|چقدر|چند)(?: (?:داریم|دارم|موجوده|موجود داریم|مونده|هست|موجودی داره))?$').firstMatch(s) ??
        RegExp(r'^قیمت (?<p>.+?) (?:چنده|چقدره|چقدر|چنده الان)$').firstMatch(s) ??
        RegExp(r'^(?:از )?(?<p>.+?) (?:داریم|موجوده|موجود داریم)$').firstMatch(s);
    if (m != null && ctx.product(_x(m, 'p'))) return ('product_find', {'query': _cut(_x(m, 'p'))});
    return null;
  }

  // ───── the rest ─────
  static JobHit? _rest(String s, String raw, JobTalkCtx ctx) {
    RegExpMatch? m;
    m = RegExp(r'^(?:همون|همین|همونو|همینو)(?: پیام(?:و)?)?(?: رو| را)? (?:برای|واسه|به) (?<w>.+?)(?: هم)? بفرست$').firstMatch(s) ?? RegExp(r'^(?:برای|واسه|به) (?<w>.+?) هم (?:همون|همین)(?: رو| را|و)? بفرست$').firstMatch(s);
    if (m != null && ctx.sent) return ('chat_same', {'who': _cut(_x(m, 'w'))});
    m = RegExp(r'^(?:چت|گفتگوی?) (?<w>.+?)(?: رو| را)? (?:حذف|پاک)(?:ش)? کن$').firstMatch(s);
    if (m != null) return ('chat_delete', {'who': _who(_x(m, 'w'))});
    m = RegExp('^(?:پروفایل|پرونده ی?|مشخصات) (?<w>.+?)$_ro $_go\$').firstMatch(s);
    if (m != null) return ('customer_note', {'who': _cut(_x(m, 'w'))});
    if (RegExp(r'^(?:لیست انتظار|لیست خبرم کن).*').hasMatch(s) && RegExp(_go).hasMatch(s)) return ('waitlist', {});
    if (RegExp(r'^(?:پیام همگانی|کمپین)').hasMatch(s) && RegExp('$_go|بساز|بفرست').hasMatch(s)) return ('campaign', {});
    if (RegExp(r'شماره کارت(?: فروشگاه|م|مون)?(?: رو| را)?(?: .*)? (?:عوض|تغییر|ثبت|وارد|بنویس)').hasMatch(s) && !RegExp(r'براش|بفرست').hasMatch(s)) return ('app_card', {});
    if (RegExp(r'(?:حساب|اکانت)(?:م|مو|مون)?(?: رو| را)? (?:حذف|پاک) کن|رمز(?:م|مو)?(?: رو| را)? (?:عوض|تغییر)|(?:عضو|ادمین|کارمند).*(?:اضافه|حذف) کن').hasMatch(s)) return ('app_account', {});
    return null;
  }

  /// «نه، اون یکی».
  static bool other(String raw) => RegExp(r'^(?:نه )?(?:اون یکی|یکی دیگه|بعدیش|اون یکی دیگه|the other one)(?: رو)?(?: بگو)?$').hasMatch(ProductFinder.norm(raw));
}
