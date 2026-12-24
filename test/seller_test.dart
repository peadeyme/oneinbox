import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inzo/ai/sales_agent.dart';
import 'package:inzo/ai/seller_brain.dart';
import 'package:inzo/ai/seller_rules.g.dart';

/// The app's half of the smart seller, on the same cases as the server's
/// (server/tests/fixtures/seller_cases.json; the server's run is server/tests/customers.php).
void main() {
  final cases = jsonDecode(File('server/tests/fixtures/seller_cases.json').readAsStringSync()) as Map<String, dynamic>;
  List<List<dynamic>> rows(String k) => [for (final x in cases[k] as List) x as List<dynamic>];

  test('one rules file for app and server (K8)', () {
    expect(jsonDecode(sellerRulesJson), jsonDecode(File('server/inzo/lib/seller_rules.json').readAsStringSync()), reason: 'run python3 tool/gen_seller_rules.py');
  });

  final items = [
    for (final p in (cases['products'] as List).cast<Map<String, dynamic>>())
      FindItem(id: p['id'] as String, name: p['name'] as String, category: p['category'] as String, colors: (p['colors'] as List).cast<String>(), sizes: (p['sizes'] as List).cast<String>(), description: p['description'] as String, price: p['price'] as int, inStock: p['inStock'] as bool),
  ];

  test('the product they mean (L1)', () {
    for (final c in rows('find')) {
      final r = ProductFinder.rank(items, [(c[0] as String, 1.0)]);
      expect(r.isEmpty ? null : r.first.$1.id, c[1], reason: '${c[0]}');
    }
    for (final c in rows('budget')) {
      expect(ProductFinder.budget(c[0] as String), c[1], reason: '${c[0]}');
    }
  });

  test('a shop with many products: the right one is there, not all of them', () {
    final many = [for (var i = 0; i < 300; i++) FindItem(id: 'P$i', name: 'کالای $i', category: 'متفرقه', price: 1000), const FindItem(id: 'P300', name: 'کلاه بافت', category: 'کلاه', price: 420000, description: 'پشم')];
    final p = ProductFinder.pick(many, [('کلاه بافت دارین؟', 1.0)]);
    expect(p.about.first.id, 'P300');
    expect(p.list.length, lessThan(30));
    expect(p.more, contains('301'));
  });

  test('nothing the shop never said (L13)', () {
    final g = cases['guard'] as Map<String, dynamic>, f = g['facts'] as Map<String, dynamic>;
    final facts = GuardFacts(prices: (f['prices'] as List).cast<int>(), ships: (f['ships'] as List).cast<int>(), maxOff: f['maxOff'] as int, freeOver: f['freeOver'] as int, text: f['text'] as String);
    for (final t in (g['good'] as List).cast<String>()) {
      expect(ReplyGuard.check(t, facts), isEmpty, reason: t);
    }
    for (final t in (g['bad'] as List).cast<String>()) {
      expect(ReplyGuard.check(t, facts), isNotEmpty, reason: t);
    }
    expect(ReplyGuard.strip('قیمتش ۹۹۰ هزار تومنه. سایز ۳۸ موجوده.', facts), 'سایز ۳۸ موجوده.');
  });

  test('yes, a person, where is my order', () {
    for (final t in (cases['yes'] as List).cast<String>()) {
      expect(SalesAgent.isYes(t), isTrue, reason: t);
    }
    for (final t in (cases['notYes'] as List).cast<String>()) {
      expect(SalesAgent.isYes(t), isFalse, reason: t);
    }
    for (final t in (cases['person'] as List).cast<String>()) {
      expect(SalesAgent.wantsPerson(t), isTrue, reason: t);
    }
    for (final t in (cases['notPerson'] as List).cast<String>()) {
      expect(SalesAgent.wantsPerson(t), isFalse, reason: t);
    }
    bool where(String t) => SellerRules.re('where').hasMatch(ProductFinder.digits(t).replaceAll('\u200c', ' '));
    for (final t in (cases['where'] as List).cast<String>()) {
      expect(where(t), isTrue, reason: t);
    }
    for (final t in (cases['notWhere'] as List).cast<String>()) {
      expect(where(t), isFalse, reason: t);
    }
  });

  test('it only remembers size, colour, taste and what they wait for (L3)', () {
    for (final c in rows('memory')) {
      expect(SellerMemory.clean(c[0]), Map<String, String>.from(c[1] as Map), reason: '${c[0]}');
    }
  });

  test('what an answer came from', () {
    final x = SalesAgent.parseExtra('{"reply":"سلام","action":null,"used":["P3","F1"],"remember":{"size":"38","phone":"0912"}}');
    expect(x.used, ['P3', 'F1']);
    expect(x.memory, {'size': '38'});
  });
}
