import 'app_state.dart';
import 'data.dart';

/// Numbers computed from Inzo's own data — no platform API needed.
///
/// Everything is worked out once, in one pass over orders and recent messages
/// (old messages are skipped), so the reports page opens without a freeze.
class Report {
  Report(this.store, {this.days = 30}) {
    _compute();
  }

  final AppState store;
  final int days;

  late final int revenue;
  late final int ordersCount;
  late final int unanswered;
  late final double? avgReplyMinutes;
  late final double conversion;
  late final double botShare;
  late final Map<Channel, int> revenueByChannel;
  late final Map<Channel, int> chatsByChannel;
  late final List<int> last7Days;
  /// Sales − purchase price − discounts, over orders whose items have a purchase price.
  late final int profit;
  /// Revenue orders in the period, and how many of them had no purchase price (left out of profit).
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
  late final DateTime from;
  late final Map<String, Channel> channelOfCustomer;
  final _qty = <String, int>{};
  final _rev = <String, int>{};
  final _qtyEn = <String, int>{};
  final _revEn = <String, int>{};

  void _compute() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // 1 = today (since midnight)
    final from = days <= 1 ? today : now.subtract(Duration(days: days));
    this.from = from;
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
      if (ms.isEmpty || ms.last.at.isBefore(from)) continue;
      byCh[c.channel] = byCh[c.channel]! + 1;
      // Messages are in time order: walk back to the first one inside the window.
      var start = ms.length - 1;
      while (start > 0 && !ms[start - 1].at.isBefore(from)) {
        start--;
      }
      DateTime? asked;
      for (var i = start; i < ms.length; i++) {
        final m = ms[i];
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
    var rev = 0, count = 0, prof = 0, paid = 0, noCost = 0, cancel = 0, unship = 0;
    final buyers = <String>{};
    final paidCount = <String, int>{};
    final periodBuyers = <String>{};
    final inPeriod = <Order>[];
    for (final o in store.orders) {
      if (o.status != OrderStatus.canceled) buyers.add(o.customerId);
      if (o.status.isRevenue) paidCount[o.customerId] = (paidCount[o.customerId] ?? 0) + 1;
      if (o.status == OrderStatus.paid && o.tracking.isEmpty) unship++;
      if (!o.createdAt.isAfter(from)) continue;
      inPeriod.add(o);
      if (o.status == OrderStatus.canceled) cancel++;
      if (o.status != OrderStatus.canceled) count++;
      if (!o.status.isRevenue) continue;
      rev += o.total;
      paid++;
      periodBuyers.add(o.customerId);
      if (o.hasCost) {
        prof += o.itemsTotal - o.discount - o.costTotal;
      } else {
        noCost++;
      }
      final ch = channelOf[o.customerId]?.channel ?? Channel.ig;
      revCh[ch] = revCh[ch]! + o.total;
      if (!o.createdAt.isBefore(weekStart)) {
        final idx = DateTime(o.createdAt.year, o.createdAt.month, o.createdAt.day).difference(weekStart).inDays;
        if (idx >= 0 && idx < 7) daily[idx] += o.total;
      }
      for (final i in o.items) {
        _qty[i.name] = (_qty[i.name] ?? 0) + i.qty;
        _rev[i.name] = (_rev[i.name] ?? 0) + i.qty * i.price;
        _qtyEn[i.nameEn] = (_qtyEn[i.nameEn] ?? 0) + i.qty;
        _revEn[i.nameEn] = (_revEn[i.nameEn] ?? 0) + i.qty * i.price;
      }
    }

    revenue = rev;
    ordersCount = count;
    profit = prof;
    paidOrders = paid;
    costMissing = noCost;
    avgOrder = paid == 0 ? 0 : (rev / paid).round();
    paidRate = count == 0 ? 0 : paid / count;
    canceled = cancel;
    repeatShare = periodBuyers.isEmpty ? 0 : periodBuyers.where((id) => (paidCount[id] ?? 0) >= 2).length / periodBuyers.length;
    unshipped = unship;
    replyByChannel = {for (final c in Channel.values) c: replyChN[c]! == 0 ? null : replyCh[c]! / replyChN[c]!};
    inPeriod.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    periodOrders = inPeriod;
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
