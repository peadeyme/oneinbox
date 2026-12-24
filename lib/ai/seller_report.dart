import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../data.dart';
import 'sales_agent.dart';

/// What the seller did, kept on this phone for its report (24-12, K1 / K5): when, which chat, and
/// why. No words of the customer, only what the shop is told anyway.
class SellerLog {
  SellerLog._();
  static const _k = 'seller_log_v1';
  static List<Map<String, dynamic>> items = [];
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final l = jsonDecode((await SharedPreferences.getInstance()).getString(_k) ?? '[]') as List;
      items = [...l.whereType<Map>().map((e) => Map<String, dynamic>.from(e)), ...items];
    } catch (_) {}
  }

  static void add(String kind, {String conv = '', int amount = 0, String why = ''}) {
    items.add({'k': kind, 'c': conv, 'n': amount, 'w': why.length > 160 ? why.substring(0, 160) : why, 'at': DateTime.now().millisecondsSinceEpoch});
    load().then((_) async {
      final from = DateTime.now().subtract(const Duration(days: 60)).millisecondsSinceEpoch;
      items = items.where((x) => (x['at'] as num? ?? 0) >= from).toList();
      if (items.length > 800) items = items.sublist(items.length - 800);
      await (await SharedPreferences.getInstance()).setString(_k, jsonEncode(items));
    }).ignore();
  }

  static List<Map<String, dynamic>> since(DateTime t, [String? kind]) => [for (final x in items) if ((x['at'] as num? ?? 0) >= t.millisecondsSinceEpoch && (kind == null || x['k'] == kind)) x];
}

/// The seller's numbers for a span of days, from the shop's own orders and chats.
class SellerReport {
  SellerReport({required this.days, required this.chats, required this.sold, required this.amount, required this.waiting, required this.open, required this.asks, required this.lost, required this.wanted, required this.unanswered, required this.handed});

  final int days;

  /// People it answered.
  final int chats;

  /// Orders it took that are paid (or paid on delivery).
  final List<Order> sold;
  final int amount;

  /// Receipts for you, open sales, questions only you can answer.
  final int waiting, open, asks;

  /// Who didn't buy, and why (reason → how many).
  final List<(String, int)> lost;

  /// What customers asked for and the shop doesn't have (thing → how many people).
  final List<(String, int)> wanted;

  /// Questions it couldn't answer in this time.
  final List<String> unanswered;

  /// Chats it gave you.
  final int handed;

  /// Of the people it talked to, how many bought (percent; null = nobody talked).
  int? get rate => chats == 0 ? null : (sold.length * 100 / chats).round().clamp(0, 100).toInt();

  static SellerReport of(AppState store, {int days = 1, DateTime? now}) {
    final n = now ?? DateTime.now();
    final from = days <= 1 ? DateTime(n.year, n.month, n.day) : n.subtract(Duration(days: days));
    bool inside(DateTime t) => !t.isBefore(from);
    final chats = store.conversations.where((c) => c.messages.any((m) => m.sender == Sender.bot && inside(m.at) && m.by != 'auto')).length;
    final mine = store.orders.where((o) => o.byAi).toList();
    final sold = mine.where((o) => (o.status.isRevenue || o.payBy == 'cod' && o.status != OrderStatus.canceled) && inside(o.paidAt ?? o.createdAt)).toList();
    List<(String, int)> count(Iterable<String> l) {
      final m = <String, int>{};
      for (final x in l) {
        if (x.trim().isNotEmpty) m[x.trim()] = (m[x.trim()] ?? 0) + 1;
      }
      final e = m.entries.toList()..sort((a, b) => b.value - a.value);
      return [for (final x in e) (x.key, x.value)];
    }

    return SellerReport(
      days: days,
      chats: chats,
      sold: sold,
      amount: sold.fold(0, (x, o) => x + o.total),
      waiting: SalesAgent.toConfirm(store).length,
      open: SalesAgent.openSales(store).length,
      asks: store.settings.sellerAsks.length,
      lost: count([for (final x in SellerLog.since(from, 'gaveup')) '${x['w']}']).take(5).toList(),
      wanted: count([for (final w in store.waitlist) if (inside(w.at)) w.item]).take(5).toList(),
      unanswered: {for (final x in SellerLog.since(from, 'ask')) '${x['w']}'}.where((x) => x.isNotEmpty).take(8).toList(),
      handed: SellerLog.since(from, 'handoff').length,
    );
  }
}

/// K9 (24-12): is the seller ready? Four things a sale needs, and one it's better with.
class SellerReady {
  SellerReady(this.steps);

  /// (which, done, how much of the score).
  final List<(String, bool, int)> steps;

  int get score => steps.fold(0, (x, s) => x + (s.$2 ? s.$3 : 0));
  bool get can => steps.where((s) => s.$1 == 'products' || s.$1 == 'card').every((s) => s.$2);

  static SellerReady of(AppState store) {
    final s = store.settings;
    final sells = store.products.where((p) => p.active && p.price > 0).toList();
    final inPersonOnly = sells.isNotEmpty && sells.every((p) => p.pickup) && s.salesInPerson == 'cod';
    return SellerReady([
      ('products', sells.where((p) => p.inStock).isNotEmpty, 35),
      ('details', sells.isNotEmpty && sells.where((p) => p.description.trim().length >= 20).length * 2 >= sells.length, 10),
      ('card', inPersonOnly || s.cardNumber.replaceAll(RegExp(r'\D'), '').length == 16 || RegExp(r'[۰-۹]').allMatches(s.cardNumber).length == 16, 25),
      ('ship', s.shipMethods.isNotEmpty, 15),
      ('answers', s.sellerAnswers.length >= 3 || s.bizAbout.trim().length >= 60, 15),
    ]);
  }
}
