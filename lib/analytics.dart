import 'app_state.dart';
import 'data.dart';

/// Numbers computed from Inzo's own data — no platform API needed.
class Report {
  Report(this.store, {this.days = 30});

  final AppState store;
  final int days;

  DateTime get _from => DateTime.now().subtract(Duration(days: days));

  List<Order> get _revenueOrders => store.orders.where((o) => o.status.isRevenue && o.createdAt.isAfter(_from)).toList();

  int get revenue => _revenueOrders.fold(0, (s, o) => s + o.total);
  int get ordersCount => store.orders.where((o) => o.createdAt.isAfter(_from) && o.status != OrderStatus.canceled).length;
  int get unanswered => store.conversations.where((c) => !c.archived && c.awaitingReply).length;

  /// Average minutes between a customer's message and the first answer.
  double? get avgReplyMinutes {
    var total = 0.0;
    var n = 0;
    for (final c in store.conversations) {
      DateTime? asked;
      for (final m in c.messages) {
        if (m.at.isBefore(_from)) continue;
        if (m.sender == Sender.customer) {
          asked ??= m.at;
        } else if ((m.sender == Sender.me || m.sender == Sender.bot) && asked != null) {
          final d = m.at.difference(asked).inSeconds / 60;
          if (d >= 0 && d < 24 * 60) {
            total += d;
            n++;
          }
          asked = null;
        }
      }
    }
    return n == 0 ? null : total / n;
  }

  /// Share of chatting customers who placed at least one order.
  double get conversion {
    final chatting = store.conversations.map((c) => c.customerId).toSet();
    if (chatting.isEmpty) return 0;
    final buyers = store.orders.where((o) => o.status != OrderStatus.canceled).map((o) => o.customerId).toSet();
    return chatting.where(buyers.contains).length / chatting.length;
  }

  Channel _channelOf(Order o) {
    final convs = store.conversations.where((c) => c.customerId == o.customerId).toList();
    if (convs.isEmpty) return Channel.ig;
    convs.sort((a, b) => b.lastAt.compareTo(a.lastAt));
    return convs.first.channel;
  }

  Map<Channel, int> get revenueByChannel {
    final m = {for (final c in Channel.values) c: 0};
    for (final o in _revenueOrders) {
      final ch = _channelOf(o);
      m[ch] = m[ch]! + o.total;
    }
    return m;
  }

  Map<Channel, int> get chatsByChannel {
    final m = {for (final c in Channel.values) c: 0};
    for (final c in store.conversations) {
      if (c.messages.any((x) => x.at.isAfter(_from))) m[c.channel] = m[c.channel]! + 1;
    }
    return m;
  }

  /// Revenue for each of the last 7 days (oldest first).
  List<int> get last7Days {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return List.generate(7, (i) {
      final day = today.subtract(Duration(days: 6 - i));
      final next = day.add(Duration(days: 1));
      return store.orders
          .where((o) => o.status.isRevenue && !o.createdAt.isBefore(day) && o.createdAt.isBefore(next))
          .fold(0, (s, o) => s + o.total);
    });
  }

  /// Best-selling items by quantity: (name, qty, revenue).
  List<(String, int, int)> topItems(bool fa, {int n = 4}) {
    final qty = <String, int>{};
    final rev = <String, int>{};
    for (final o in _revenueOrders) {
      for (final i in o.items) {
        final k = i.show(fa);
        qty[k] = (qty[k] ?? 0) + i.qty;
        rev[k] = (rev[k] ?? 0) + i.qty * i.price;
      }
    }
    final keys = qty.keys.toList()..sort((a, b) => qty[b]!.compareTo(qty[a]!));
    return [for (final k in keys.take(n)) (k, qty[k]!, rev[k]!)];
  }

  List<(Customer, int)> topCustomers({int n = 3}) {
    final list = [for (final c in store.customers) (c, store.totalSpent(c.id))]..sort((a, b) => b.$2.compareTo(a.$2));
    return list.where((e) => e.$2 > 0).take(n).toList();
  }

  /// Assistant's share of all answers.
  double get botShare {
    var bot = 0, me = 0;
    for (final c in store.conversations) {
      for (final m in c.messages) {
        if (m.at.isBefore(_from)) continue;
        if (m.sender == Sender.bot) bot++;
        if (m.sender == Sender.me) me++;
      }
    }
    return (bot + me) == 0 ? 0 : bot / (bot + me);
  }
}
