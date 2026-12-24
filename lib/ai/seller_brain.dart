import 'dart:convert';
import 'dart:math';

import 'seller_rules.g.dart';

/// What the smart seller knows and how it's kept honest (24-12). The server has the same three
/// parts in PHP (server/inzo/lib/seller_brain.php), and both read the same rules file (K8);
/// server/tests/fixtures/seller_cases.json is checked against both.
///  • [SellerRules]: how it talks, its actions, the words it knows
///  • [ProductFinder]: which products fit what the customer says, out of all of them (L1, L2)
///  • [ReplyGuard]: every price and promise in an answer must be in the shop's own data (L13)
class SellerRules {
  SellerRules._();

  static final Map<String, dynamic> _j = Map<String, dynamic>.from(jsonDecode(sellerRulesJson) as Map);

  static String s(String k) => '${_j[k] ?? ''}';
  static Map<String, dynamic> m(String k) => Map<String, dynamic>.from(_j[k] as Map);
  static List<String> l(String k) => [for (final x in (_j[k] as List)) '$x'];

  static final yes = l('yes').toSet();
  static final soft = l('soft').toSet();
  static final Map<String, RegExp> _re = {for (final e in m('re').entries) e.key: RegExp('${e.value}', caseSensitive: false)};
  static RegExp re(String k) => _re[k]!;

  /// The whole instruction, from the parts both sides fill in.
  static String prompt({
    required String store,
    required String channel,
    required int maxOff,
    required String tone,
    String style = '',
    required bool greeted,
    required bool pair,
    bool paired = false,
    required List<String> actions,
    required String products,
    String details = '',
    String more = '',
    String ships = '',
    String facts = '',
    String answers = '',
    String about = '',
    String state = '',
    required String talk,
    String fix = '',
  }) {
    final off = m('off')[maxOff > 0 ? 'yes' : 'no'].toString().replaceAll('{maxOff}', '$maxOff');
    final greet = m('greet')[greeted ? 'later' : 'first'].toString();
    var n = 0;
    String fa(int x) => '$x'.replaceAllMapped(RegExp(r'\d'), (d) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(d[0]!)]);
    final rules = [
      for (final r in l('rules')) '${fa(++n)}. ${r.replaceAll('{off}', off).replaceAll('{greet}', greet)}',
      if (pair) '${fa(++n)}. ${s(paired ? 'paired' : 'pair')}',
      if (style.trim().isNotEmpty) '${fa(++n)}. لحن همین فروشگاه: ${style.trim()}',
    ];
    final acts = m('actions');
    return [
      s('intro').replaceAll('{store}', store).replaceAll('{channel}', channel).replaceAll('{tone}', m('tones')[tone == 'formal' ? 'formal' : 'warm'].toString()),
      'قانون‌ها:',
      ...rules,
      '',
      'محصولات (شناسه | اسم | قیمت | موجودی | عکس):',
      products.isEmpty ? '(هنوز محصولی ثبت نشده)' : products,
      if (more.isNotEmpty) more,
      if (details.isNotEmpty) '\nتوضیح کامل محصول‌هایی که الان حرفشونه:\n$details',
      if (ships.isNotEmpty) '\nروش‌های ارسال: $ships',
      if (facts.isNotEmpty) '\nاطلاعات فروشگاه: $facts',
      if (answers.isNotEmpty) '\nجواب‌های فروشگاه (خود فروشنده گفته):\n$answers',
      if (about.isNotEmpty) '\nاین مشتری: $about',
      if (state.isNotEmpty) '\nوضعیت همین مشتری: $state',
      '\nگفتگو:',
      talk,
      '',
      if (fix.isNotEmpty) '$fix\n',
      ...l('format'),
      for (final a in actions) acts[a].toString(),
    ].join('\n');
  }
}

/// A product as the finder sees it.
class FindItem {
  const FindItem({required this.id, required this.name, this.category = '', this.colors = const [], this.sizes = const [], this.description = '', this.price = 0, this.inStock = true});
  final String id, name, category, description;
  final List<String> colors, sizes;
  final int price;
  final bool inStock;
}

class ProductFinder {
  ProductFinder._();

  static final _stop = SellerRules.l('stop').map(norm).toSet();
  static final List<Set<String>> _syn = [
    for (final g in (SellerRules._j['syn'] as List)) {for (final w in (g as List)) stem(norm('$w'))},
  ];

  static String digits(String s) => s.replaceAllMapped(RegExp('[۰-۹٠-٩]'), (m) {
        final i = '۰۱۲۳۴۵۶۷۸۹'.indexOf(m[0]!);
        return '${i >= 0 ? i : '٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!)}';
      });

  static String norm(String s) => digits(s)
      .toLowerCase()
      .replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '')
      .replaceAll(RegExp('[ي]'), 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll(RegExp('[ةۀ]'), 'ه')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static const _ends = ['هاتون', 'هایی', 'های', 'ها', 'تون', 'شون', 'مون', 'ای', 'ی'];
  static String stem(String w) {
    for (final e in _ends) {
      if (w.endsWith(e) && w.length - e.length >= 3) return w.substring(0, w.length - e.length);
    }
    return w;
  }

  static List<String> tokens(String s) =>
      [for (final w in norm(s).split(' ')) if (w.isNotEmpty && !_stop.contains(w) && (w.length > 1 || RegExp(r'\d').hasMatch(w))) stem(w)];

  static int _lev(String a, String b) {
    if ((a.length - b.length).abs() > 1) return 9;
    var prev = [for (var i = 0; i <= b.length; i++) i];
    for (var i = 1; i <= a.length; i++) {
      final cur = [i];
      for (var j = 1; j <= b.length; j++) {
        cur.add(min(min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)));
      }
      prev = cur;
    }
    return prev[b.length];
  }

  static double match(String a, String b) {
    if (a == b) return 1;
    final n = min(a.length, b.length);
    if (RegExp(r'^\d+$').hasMatch(a) || RegExp(r'^\d+$').hasMatch(b)) return 0;
    if (n >= 3 && (a.startsWith(b) || b.startsWith(a))) return 0.75;
    for (final g in _syn) {
      if (g.contains(a) && g.contains(b)) return 0.7;
    }
    if (n >= 4 && _lev(a, b) <= 1) return 0.6;
    return 0;
  }

  static double _best(String t, Iterable<String> words) {
    var v = 0.0;
    for (final w in words) {
      v = max(v, match(t, w));
      if (v == 1) break;
    }
    return v;
  }

  /// «زیر ۵۰۰» / «تا یه میلیون» → the most they want to pay (0 = not said).
  static int budget(String s) {
    final m = RegExp(r'(?:زیر|کمتر از|حداکثر|تا|under|below)\s*(\d+)\s*(هزار|میلیون|ملیون|k|m)?').firstMatch(norm(s).replaceAll(RegExp(r'(?<=\d) (?=\d{3}(?!\d))'), ''));
    if (m == null) return 0;
    final n = int.tryParse(m[1]!) ?? 0;
    final u = m[2] ?? '';
    final v = u.startsWith('م') || u == 'm' ? n * 1000000 : (u.isNotEmpty || n < 10000 ? n * 1000 : n);
    return v < 10000 ? 0 : v;
  }

  /// [said]: what was said, newest first, each with its weight. → the fitting ones, best first.
  static List<(FindItem, double)> rank(List<FindItem> all, List<(String, double)> said) {
    final q = <(String, double)>[];
    var top = 0;
    for (final (t, w) in said) {
      for (final k in tokens(t)) {
        if (!q.any((x) => x.$1 == k)) q.add((k, w));
      }
      if (top == 0) top = budget(t);
    }
    final out = <(FindItem, double, int)>[];
    for (var i = 0; i < all.length; i++) {
      final p = all[i];
      final name = tokens(p.name), cat = tokens(p.category), desc = tokens(p.description).toSet();
      final colors = [for (final c in p.colors) ...tokens(c)], sizes = [for (final z in p.sizes) norm(z)];
      var s = 0.0;
      for (final (t, w) in q) {
        final v = [5 * _best(t, name), 3 * _best(t, cat), 2.5 * _best(t, colors), sizes.contains(t) ? 2.0 : 0.0, desc.contains(t) ? 1.0 : 0.0].reduce(max);
        s += w * v;
      }
      if (s <= 0 && top == 0) continue;
      if (top > 0) s += p.price > 0 && p.price <= top ? 2 : -4;
      if (s <= 0) continue;
      out.add((p, s + (p.inStock ? 0.2 : 0), i));
    }
    out.sort((a, b) => a.$2 != b.$2 ? b.$2.compareTo(a.$2) : a.$3 - b.$3);
    return [for (final x in out) (x.$1, x.$2)];
  }

  /// What the model gets: the list ([list]), the ones being talked about with everything about
  /// them ([about]), and a line about the rest of the shop when it isn't all of it.
  static ({List<FindItem> list, List<FindItem> about, String more}) pick(List<FindItem> all, List<(String, double)> said, {Set<String> keep = const {}}) {
    final r = rank(all, said);
    final best = r.isEmpty ? 0.0 : r.first.$2;
    final about = [for (final x in r) if (x.$2 >= max(1.5, best * 0.45)) x.$1].take(4).toList();
    for (final p in all) {
      if (keep.contains(p.id) && !about.any((x) => x.id == p.id)) about.insert(0, p);
    }
    if (all.length <= 40) return (list: all, about: about.take(5).toList(), more: '');
    final ids = <String>{for (final p in about) p.id, for (final x in r.take(24)) x.$1.id};
    for (final p in all) {
      if (ids.length >= 24) break;
      if (r.length < 8 && p.inStock) ids.add(p.id);
    }
    final cats = <String, int>{};
    for (final p in all) {
      if (p.category.trim().isNotEmpty) cats[p.category.trim()] = (cats[p.category.trim()] ?? 0) + 1;
    }
    final c = cats.entries.toList()..sort((a, b) => b.value - a.value);
    return (
      list: [for (final p in all) if (ids.contains(p.id)) p],
      about: about.take(5).toList(),
      more: '(این‌ها نزدیک‌ترین‌هان. فروشگاه ${all.length} محصول داره${c.isEmpty ? '' : '؛ دسته‌ها: ${[for (final e in c.take(12)) '${e.key} (${e.value})'].join('، ')}'}.)',
    );
  }
}

/// What the answer may say: the numbers and words of the shop's own data.
class GuardFacts {
  const GuardFacts({required this.prices, this.ships = const [], this.totals = const [], this.maxOff = 0, this.freeOver = 0, this.text = ''});

  /// Prices of the products it saw, delivery prices, and what this customer's order comes to.
  final List<int> prices, ships, totals;
  final int maxOff, freeOver;

  /// Everything the shop wrote: facts, delivery times, the descriptions of those products, its answers.
  final String text;
}

class ReplyGuard {
  ReplyGuard._();

  static String _plain(String s) => ProductFinder.digits(s)
      .replaceAll('\u200c', ' ')
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll(RegExp(r'(?<=\d)[,٬،](?=\d{3})'), '')
      .replaceAll(RegExp(r'(?<=\d)[.٫/](?=\d)'), '.')
      .replaceAll(RegExp(r'\s+'), ' ');

  static final _money = RegExp(r'(\d+(?:\.\d+)?)\s*(میلیون|ملیون|هزار)?(?:\s*و\s*(\d+)\s*هزار)?\s*(تومان|تومن|ت(?![\u0600-\u06FF])|ریال)?');

  /// Every amount of money in [t]: each as the values it could mean («۸۵۰ تومن» = 850 or 850,000).
  static List<List<int>> amounts(String t) {
    final out = <List<int>>[];
    for (final m in _money.allMatches(_plain(t))) {
      final unit = m[2] ?? '', cur = m[4] ?? '';
      final n = double.parse(m[1]!);
      if (unit.isEmpty && cur.isEmpty) {
        // a bare number: only big ones are money (sizes, codes and phones aren't)
        if (m[1]!.contains('.') || n < 10000 || n > 999999999 || m[1]!.startsWith('0') || n % 500 != 0) continue;
        out.add([n.round()]);
        continue;
      }
      if (unit == 'هزار' && cur.isEmpty && n < 10) continue; // «هزار بار»
      var v = n * (unit.startsWith('م') ? 1000000 : unit.isEmpty ? 1 : 1000);
      if (m[3] != null) v += int.parse(m[3]!) * 1000;
      if (cur == 'ریال') v /= 10;
      out.add([v.round(), if (unit.isEmpty && cur != 'ریال' && n < 10000) (n * 1000).round()]);
    }
    return out;
  }

  /// What's in [reply] that the shop never said (empty = fine).
  static List<String> check(String reply, GuardFacts f) {
    final bad = <String>[];
    final ok = <int>{...f.ships, ...f.totals, if (f.freeOver > 0) f.freeOver};
    for (final p in f.prices) {
      for (var k = 1; k <= 5; k++) {
        ok.add(p * k);
      }
      for (final s in f.ships) {
        ok.add(p + s);
      }
    }
    final said = [for (final a in amounts(f.text)) ...a].toSet();
    for (final a in amounts(reply)) {
      if (!a.any((v) => ok.contains(v) || said.contains(v))) bad.add('مبلغ ${a.last}');
    }
    final t = _plain(reply), facts = _plain(f.text);
    for (final m in RegExp(r'(\d+(?:\.\d+)?)\s*(?:٪|%|درصد)').allMatches(t)) {
      final n = double.parse(m[1]!);
      final off = RegExp(r'تخفیف|off', caseSensitive: false).hasMatch(t);
      final there = RegExp('(?<!\\d)${RegExp.escape(m[1]!)}\\s*(?:٪|%|درصد)').hasMatch(facts);
      if (off ? n > f.maxOff && !there : !there) bad.add('${m[1]}٪');
    }
    // «۲ روزه می‌رسه»: only a time the shop gave
    for (final m in RegExp(r'(\d+)\s*(?:تا\s*(\d+)\s*)?(روز|ساعت|هفته)').allMatches(t)) {
      final n = m[2] ?? m[1]!;
      if (!RegExp('(?<!\\d)$n\\s*(?:روز|ساعت|هفته)|(?<!\\d)$n\\s*تا').hasMatch(facts)) bad.add('زمان «${m[0]}»');
    }
    for (final x in (SellerRules._j['promise'] as List)) {
      if (!RegExp('${x['re']}', caseSensitive: false).hasMatch(t)) continue;
      final words = [for (final w in (x['ok'] as List)) '$w'];
      if (x['why'] == 'ارسال رایگان' && f.freeOver > 0) continue;
      if (!words.any(facts.contains)) bad.add('${x['why']}');
    }
    if (RegExp(r'(?<!\d)\d{4}[ \-]?\d{4}[ \-]?\d{4}[ \-]?\d{4}(?!\d)').hasMatch(t)) bad.add('شماره کارت');
    return bad.toSet().toList();
  }

  /// [reply] without the sentences that say what the shop never did.
  static String strip(String reply, GuardFacts f) {
    final parts = reply.split(RegExp(r'(?<=[.!؟?\n])\s*'));
    return parts.where((p) => p.trim().isNotEmpty && check(p, f).isEmpty).join(' ').trim();
  }

  /// Told to the model when it has to write its answer again.
  static String retry(List<String> bad) =>
      'جواب قبلی‌ت رد شد، چون این‌ها تو اطلاعات فروشگاه نیست: ${bad.join('، ')}. دوباره جواب بده، بدون هیچ عدد یا قولی که بالا نیومده.';
}

/// L3 (24-12): what the seller remembers of a customer: only what they said themselves about
/// size, colour, taste and what they're waiting for. Nothing else is ever kept.
class SellerMemory {
  static const keys = {'size': 'سایز', 'color': 'رنگ', 'taste': 'سلیقه', 'waiting': 'منتظر'};
  static const keysEn = {'size': 'Size', 'color': 'Colour', 'taste': 'Taste', 'waiting': 'Waiting for'};

  static final _private = RegExp(r'\d{5,}|@|بیمار|باردار|حامله|سرطان|دیابت|قرص|دارو|طلاق|مجرد|متأهل|مذهب|خیابان|کوچه|پلاک|آدرس|حقوق|قرض|بدهی');

  /// What the model said to remember → what may be kept.
  static Map<String, String> clean(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    for (final k in keys.keys) {
      final v = '${raw[k] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (v.isEmpty || v == 'null' || v.length > 40 || _private.hasMatch(ProductFinder.digits(v))) continue;
      out[k] = v;
    }
    // L9: the matching product it already offered (once per purchase); not shown among what it remembers
    final p = '${raw['paired'] ?? ''}';
    if (RegExp(r'^P\d{1,5}$').hasMatch(p)) out['paired'] = p;
    return out;
  }

  static String line(Map<String, String> m, {String bought = ''}) =>
      [for (final e in keys.entries) if ((m[e.key] ?? '').isNotEmpty) '${e.value}: ${m[e.key]}', if (bought.isNotEmpty) 'قبلاً خریده: $bought'].join(' · ');
}
