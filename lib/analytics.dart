import 'app_state.dart';
import 'books.dart';
import 'data.dart';

/// Numbers computed from Inzo's own data — no platform API needed.
///
/// Everything is worked out once, in one pass over orders and recent messages
/// (old messages are skipped), so the reports page opens without a freeze.
class Report {
  Report(this.store, {this.days = 30, this.start, this.end}) {
    _compute();
  }

  /// A stretch of its own (a Persian month, days you picked) in place of the last [days].
  final DateTime? start, end;

  final AppState store;
  final int days;

  /// Goods sold for, as the money came (A1–A6, 29-12): a deposit counts, the rest when it's in;
  /// discounts and what was given back are off; shipping is on its own.
  late final int revenue;

  /// The orders' money in this time: shipping, refunds, what has no purchase price.
  late final OrderMoney money;

  /// Still to come from customers now (deposits' rest, cash on delivery).
  late final int stillOwed;
  late final int ordersCount;
  late final int unanswered;
  late final double? avgReplyMinutes;
  late final double conversion;
  late final double botShare;
  late final Map<Channel, int> revenueByChannel;
  late final Map<Channel, int> chatsByChannel;
  late final List<int> last7Days;
  /// Sales − purchase price − discounts, over the goods whose purchase price is known.
  late final int profit;
  /// Orders first paid in the period, and how many of them have a thing with no purchase price.
  late final int paidOrders;
  late final int costMissing;
  late final int avgOrder;
  /// Orders (not canceled) that got paid.
  late final double paidRate;
  late final int canceled;
  /// Buyers in the period who had bought before too.
  late final double repeatShare;
  /// Paid and still not shipped (right now).
  late final int unshipped;
  late final Map<Channel, double?> replyByChannel;
  /// The period's orders, oldest first (for the Excel file).
  late final List<Order> periodOrders;
  late final DateTime from, to;
  late final Map<String, Channel> channelOfCustomer;
  final _qty = <String, int>{};
  final _rev = <String, int>{};
  final _qtyEn = <String, int>{};
  final _revEn = <String, int>{};

  void _compute() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // 1 = today (since midnight)
    final from = start ?? (days <= 1 ? today : now.subtract(Duration(days: days)));
    final to = end ?? now.add(const Duration(minutes: 1));
    this.from = from;
    this.to = to;
    final weekStart = today.subtract(const Duration(days: 6));

    // Latest channel per customer (one pass over conversations).
    final channelOf = <String, Conversation>{};
    final chatting = <String>{};
    final byCh = {for (final c in Channel.values) c: 0};
    var unans = 0;
    var replyTotal = 0.0, replyN = 0, bot = 0, me = 0;
    final replyCh = {for (final c in Channel.values) c: 0.0};
    final replyChN = {for (final c in Channel.values) c: 0};

    for (final c in store.conversations) {
      chatting.add(c.customerId);
      final prev = channelOf[c.customerId];
      if (prev == null || c.lastAt.isAfter(prev.lastAt)) channelOf[c.customerId] = c;
      if (!c.archived && c.awaitingReply) unans++;

      final ms = c.messages;
      if (ms.isEmpty || ms.last.at.isBefore(from) || !ms.first.at.isBefore(to)) continue;
      byCh[c.channel] = byCh[c.channel]! + 1;
      // Messages are in time order: walk back to the first one inside the window.
      var start = ms.length - 1;
      while (start > 0 && !ms[start - 1].at.isBefore(from)) {
        start--;
      }
      DateTime? asked;
      for (var i = start; i < ms.length; i++) {
        final m = ms[i];
        if (!m.at.isBefore(to)) break;
        if (m.sender == Sender.customer) {
          asked ??= m.at;
        } else if (m.sender == Sender.me || m.sender == Sender.bot) {
          if (m.sender == Sender.bot) bot++;
          if (m.sender == Sender.me) me++;
          if (asked != null) {
            final d = m.at.difference(asked).inSeconds / 60;
            if (d >= 0 && d < 24 * 60) {
              replyTotal += d;
              replyN++;
              replyCh[c.channel] = replyCh[c.channel]! + d;
              replyChN[c.channel] = replyChN[c.channel]! + 1;
            }
            asked = null;
          }
        }
      }
    }

    final revCh = {for (final c in Channel.values) c: 0};
    final daily = List<int>.filled(7, 0);
    var count = 0, paidOf = 0, cancel = 0, unship = 0, owed = 0;
    final buyers = <String>{};
    final paidCount = <String, int>{};
    final periodBuyers = <String>{};
    final inPeriod = <Order>{};
    for (final o in store.orders) {
      if (o.status != OrderStatus.canceled) buyers.add(o.customerId);
      if (o.status.isRevenue) paidCount[o.customerId] = (paidCount[o.customerId] ?? 0) + 1;
      if (o.status == OrderStatus.paid && o.tracking.isEmpty) unship++;
      owed += o.left;
      if (o.createdAt.isBefore(from) || !o.createdAt.isBefore(to)) continue;
      inPeriod.add(o);
      if (o.status == OrderStatus.canceled) cancel++;
      if (o.status != OrderStatus.canceled) count++;
      if (o.status.isRevenue) paidOf++;
    }

    final m = money = OrderMoney.of(store.orders, from, to);
    for (final (_, o, g) in m.parts) {
      final ch = channelOf[o.customerId]?.channel ?? Channel.ig;
      revCh[ch] = revCh[ch]! + g;
      inPeriod.add(o);
    }
    var goods = 0;
    for (final o in m.orders) {
      if (o.status == OrderStatus.canceled) continue;
      periodBuyers.add(o.customerId);
      goods += (o.itemsTotal - o.discount).clamp(0, o.itemsTotal).toInt();
      for (final (n, i) in o.items.indexed) {
        final q = i.qty - o.returnedQty(n);
        if (q <= 0) continue;
        _qty[i.name] = (_qty[i.name] ?? 0) + q;
        _rev[i.name] = (_rev[i.name] ?? 0) + q * i.price;
        _qtyEn[i.nameEn] = (_qtyEn[i.nameEn] ?? 0) + q;
        _revEn[i.nameEn] = (_revEn[i.nameEn] ?? 0) + q * i.price;
      }
    }
    // the seven days are always the last seven
    for (final (at, _, g) in OrderMoney.of(store.orders, weekStart, today.add(const Duration(days: 1))).parts) {
      final idx = (DateTime(at.year, at.month, at.day).difference(weekStart).inHours / 24).round();
      if (idx >= 0 && idx < 7) daily[idx] += g;
    }

    final sold = m.orders.where((o) => o.status != OrderStatus.canceled).toList();
    revenue = m.sales;
    stillOwed = owed;
    ordersCount = count;
    profit = m.profit;
    paidOrders = sold.length;
    costMissing = sold.where((o) => !o.allCost).length;
    avgOrder = sold.isEmpty ? 0 : (goods / sold.length).round();
    paidRate = count == 0 ? 0 : paidOf / count;
    canceled = cancel;
    repeatShare = periodBuyers.isEmpty ? 0 : periodBuyers.where((id) => (paidCount[id] ?? 0) >= 2).length / periodBuyers.length;
    unshipped = unship;
    replyByChannel = {for (final c in Channel.values) c: replyChN[c]! == 0 ? null : replyCh[c]! / replyChN[c]!};
    periodOrders = inPeriod.toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    channelOfCustomer = {for (final e in channelOf.entries) e.key: e.value.channel};
    unanswered = unans;
    avgReplyMinutes = replyN == 0 ? null : replyTotal / replyN;
    conversion = chatting.isEmpty ? 0 : chatting.where(buyers.contains).length / chatting.length;
    botShare = (bot + me) == 0 ? 0 : bot / (bot + me);
    revenueByChannel = revCh;
    chatsByChannel = byCh;
    last7Days = daily;
  }

  /// Best-selling items by quantity: (name, qty, revenue).
  List<(String, int, int)> topItems(bool fa, {int n = 4}) {
    final qty = fa ? _qty : _qtyEn;
    final rev = fa ? _rev : _revEn;
    final keys = qty.keys.toList()..sort((a, b) => qty[b]!.compareTo(qty[a]!));
    return [for (final k in keys.take(n)) (k, qty[k]!, rev[k]!)];
  }

  List<(Customer, int)> topCustomers({int n = 3}) {
    final list = <(Customer, int)>[];
    for (final c in store.customers) {
      final spent = store.totalSpent(c.id);
      if (spent > 0) list.add((c, spent));
    }
    list.sort((a, b) => b.$2.compareTo(a.$2));
    return list.take(n).toList();
  }
}
