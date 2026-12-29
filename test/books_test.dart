import 'package:flutter_test/flutter_test.dart';
import 'package:inzo/analytics.dart';
import 'package:inzo/app_state.dart';
import 'package:inzo/assistant/job_talk.dart';
import 'package:inzo/assistant/jobs.dart';
import 'package:inzo/books.dart';
import 'package:inzo/data.dart';
import 'package:inzo/report_export.dart';
import 'package:inzo/store/site.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 0.89 (29-12): the shop's money. Every number here is worked out by hand.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Dey 1405 starts on 22 December 2026, Bahman on 21 January 2027
  final dey = JMonth.of(DateTime(2027, 1, 5)), bahman = dey.next;
  DateTime d(int day, [int h = 12]) => DateTime(2027, 1, day, h);
  var no = 0;
  Order order(List<OrderItem> items, {OrderStatus st = OrderStatus.paid, DateTime? paid, int ship = 0, int off = 0, int now = 0, String by = '', DateTime? made}) => Order(
      id: 'o${++no}', number: no, customerId: 'c1', items: items, status: st, createdAt: made ?? d(2), paidAt: paid ?? (st == OrderStatus.pending ? null : d(3)), shipFee: ship, discount: off)
    ..dueNow = now
    ..payBy = by;
  OrderItem it(int price, {int cost = 0, int n = 1, String pid = 'p1'}) => OrderItem(productId: pid, name: 'مانتو', nameEn: 'Coat', price: price, qty: n, cost: cost);
  OrderMoney month(List<Order> l, [JMonth? m]) => OrderMoney.of(l, (m ?? dey).start, (m ?? dey).end);

  group('the Persian month', () {
    test('starts and ends on the right days', () {
      expect([dey.name, dey.year, dey.start, dey.end, dey.length], ['دی', 1405, DateTime(2026, 12, 22), DateTime(2027, 1, 21), 30]);
      expect(bahman.before, dey);
      var m = JMonth.of(DateTime(2026, 3, 21));
      expect([m.month, m.year, m.length], [1, 1405, 31]);
      var days = 0;
      for (var i = 0; i < 12; i++) {
        days += m.length;
        m = m.next;
      }
      expect([days, m.month, m.year], [365, 1, 1406]);
    });
  });

  group('A1–A2: only money that came', () {
    test('a deposit counts as a deposit, the rest on its own day', () {
      final o = order([it(1000000, cost: 600000)], now: 300000);
      expect([o.got, o.left, month([o]).sales], [300000, 700000, 300000]);
      // three tenths of the profit so far
      expect(month([o]).profit, 120000);
      o.restAt = DateTime(2027, 1, 25);
      expect([o.got, o.left], [1000000, 0]);
      expect([month([o]).sales, month([o]).profit], [300000, 120000]);
      expect([month([o], bahman).sales, month([o], bahman).profit], [700000, 280000]);
    });
    test('cash on delivery is nothing until it\'s in', () {
      final o = order([it(500000)], st: OrderStatus.delivered, by: 'cod');
      expect([o.got, o.left, month([o]).sales], [0, 500000, 0]);
      o.restAt = d(9);
      expect([o.got, o.left, month([o]).sales], [500000, 0, 500000]);
    });
    test('an order from before the book is taken as it was', () {
      final o = order([it(500000)], st: OrderStatus.delivered, by: 'cod', paid: DateTime(2026, 12, 10), made: DateTime(2026, 12, 9));
      expect([o.got, o.left], [500000, 0]);
    });
    test('waiting for payment is nothing', () => expect(order([it(1000)], st: OrderStatus.pending).got, 0));
  });

  group('A3–A5: profit, its day, shipping', () {
    test('the day is the day it was paid, not made', () {
      final o = order([it(1000)], made: DateTime(2027, 1, 19), paid: DateTime(2027, 1, 22));
      expect([month([o]).sales, month([o], bahman).sales], [0, 1000]);
    });
    test('shipping isn\'t sales', () {
      final o = order([it(1000000, cost: 700000)], ship: 80000)..shipCost = 65000;
      final m = month([o]);
      expect([m.sales, m.shipIn, m.shipCost, m.profit, m.cashIn], [1000000, 80000, 65000, 300000, 1080000]);
      expect(Books.of([o], const [], dey.start, dey.end).profit, 315000);
    });
    test('half the items without a cost: their sales are named, never counted as profit', () {
      final o = order([it(1000000, cost: 600000), it(1000000)], off: 200000);
      final m = month([o]);
      expect(m.sales, 1800000);
      expect(m.salesNoCost, 900000);
      expect(m.profit, 300000); // 900,000 − 600,000
      expect([o.hasCost, o.allCost, m.itemsNoCost], [true, false, 1]);
    });
    test('a discount comes off the profit', () => expect(month([order([it(1000000, cost: 600000)], off: 100000)]).profit, 300000));
  });

  group('A6: canceled and given back', () {
    test('a paid order canceled next month is undone next month', () {
      final o = order([it(1000000, cost: 600000)], ship: 50000, st: OrderStatus.canceled)..canceledAt = DateTime(2027, 1, 23);
      expect([month([o]).sales, month([o]).profit], [1000000, 400000]);
      expect([month([o], bahman).sales, month([o], bahman).profit, month([o], bahman).shipIn], [-1000000, -400000, -50000]);
      expect([o.left, o.toGiveBack], [0, 1050000]);
      o.returns = [OrderReturn(at: DateTime(2027, 1, 24), refund: 1050000)];
      expect([o.toGiveBack, month([o], bahman).refunds, month([o], bahman).sales], [0, 1050000, -1000000]);
    });
    test('one of two comes back: its price, its cost, the rest stays', () {
      final o = order([it(500000, cost: 300000, n: 2)]);
      o.returns = [OrderReturn(at: d(10), refund: 500000, items: [(0, 1)], restocked: true)];
      final m = month([o]);
      expect([m.sales, m.profit, o.left, o.toGiveBack, o.received], [500000, 200000, 0, 0, 500000]);
      // broken: its cost is lost
      o.returns = [OrderReturn(at: d(10), refund: 500000, items: [(0, 1)])];
      expect(month([o]).profit, -100000);
    });
    test('back but not refunded yet: owed to the customer', () {
      final o = order([it(500000, n: 2)])..returns = [OrderReturn(at: d(10), items: [(0, 1)], restocked: true, over: false)];
      expect([o.toGiveBack, o.left], [500000, 0]);
    });
    test('it comes back from the saved file as it was', () {
      final o = order([it(500000, n: 2)], now: 100000)
        ..restAt = d(9)
        ..shipCost = 40000
        ..returns = [OrderReturn(at: d(10), refund: 1000, items: [(0, 1)], restocked: true, over: false, by: 'm3')];
      final r = Order.fromJson(o.toJson());
      expect(r.toJson(), o.toJson());
      expect([r.restAt, r.shipCost, r.returns.first.items, r.returns.first.over], [d(9), 40000, [(0, 1)], false]);
    });
  });

  group('the book', () {
    BookEntry e(int amount, {String k = 'out', String cat = 'rent', DateTime? at, bool monthly = false}) => BookEntry(id: 'b${++no}', k: k, amount: amount, cat: cat, at: at ?? d(5), monthly: monthly);

    test('the month\'s real profit', () {
      final o = order([it(5000000, cost: 3000000)]);
      final b = Books.of([o], [e(500000), e(200000, cat: 'ads'), e(3000000, cat: 'goods'), e(400000, cat: 'own'), e(100000, k: 'in', cat: 'other'), e(900000, k: 'in', cat: 'capital')], dey.start, dey.end);
      expect(b.profit, 2000000 - 700000 + 100000);
      expect([b.expenses, b.goodsOut, b.ownOut, b.ownIn], [700000, 3000000, 400000, 900000]);
      expect(b.cash, 5000000 + 100000 + 900000 - 700000 - 3000000 - 400000);
    });
    test('rent comes every month, not before it began, not in the future', () {
      final r = e(1000, at: DateTime(2026, 11, 20), monthly: true); // 29 Aban
      final now = DateTime(2027, 1, 25);
      expect(r.days(DateTime(2026, 1, 1), DateTime(2028, 1, 1), now: now).length, 3); // Aban, Azar, Dey; Bahman's 29th isn't here yet
      expect(Books.of(const [], [r], dey.start, dey.end, now: now).expenses, 1000);
      r.until = DateTime(2026, 12, 25);
      expect(r.days(DateTime(2026, 1, 1), DateTime(2028, 1, 1), now: now).length, 2);
    });
    test('the 31st in a month of thirty is its last day', () {
      final r = e(1000, at: DateTime(2026, 4, 20, 9), monthly: true); // 31 Farvardin
      final l = r.days(DateTime(2026, 9, 23), DateTime(2026, 11, 22), now: DateTime(2027, 1, 1));
      expect([for (final x in l) JMonth.of(x).day(x)], [30, 30]);
    });
    test('a debt isn\'t an expense; what was paid of it moved money', () {
      final x = e(1000000, k: 'owe', cat: 'goods')..paid.add((d(8), 400000));
      final b = Books.of(const [], [x], dey.start, dey.end);
      expect([x.left, b.profit, b.debtOut, b.cash], [600000, 0, 400000, -400000]);
      final o = order([it(1000000)], now: 300000);
      final z = Debts.of([o], [x], (_) => 'سارا');
      expect([z.owedSum, z.oweSum, z.owed.first.who], [700000, 600000, 'سارا']);
    });
    test('the average cost', () {
      expect(Books.averageCost(10, 100000, 10, 200000), 150000);
      expect(Books.averageCost(0, 100000, 5, 200000), 200000);
      expect(Books.averageCost(5, 0, 5, 200000), 200000);
      expect(Books.averageCost(5, 100000, 5, 0), 100000);
    });
  });

  group('in the app', () {
    AppState shop() {
      final st = AppState();
      st.looseProducts = [SiteProduct(id: 'p1', name: 'مانتو', price: 1000000)];
      st.setStock(st.looseProducts.first, '', '', 5);
      return st;
    }

    test('goods in: stock, average cost, what was paid and what\'s owed', () {
      final st = shop();
      final p = st.productById('p1')!..cost = 400000;
      final before = p.totalStock;
      st.goodsIn([GoodsLine(pid: 'p1', name: 'مانتو', qty: before, cost: 600000)], supplier: 'تولیدی', paid: 1000000);
      expect([p.totalStock, p.cost], [before * 2, 500000]);
      expect([for (final e in st.book) (e.k, e.amount)], [('out', 1000000), ('owe', before * 600000 - 1000000)]);
      st.payDebt(st.book.last, 99999999);
      expect(st.book.last.left, 0);
    });
    test('a cost written later counts for what was sold before, and only there', () {
      final st = shop();
      st.orders = [order([it(1000000)]), order([it(1000000, cost: 1)])];
      expect(st.costsMissing().first.$2, 1);
      st.productById('p1')!.cost = 700000;
      expect(st.fillCosts(st.productById('p1')!), 1);
      expect([st.orders[0].items.first.cost, st.orders[1].items.first.cost], [700000, 1]);
      expect(st.costsMissing(), isEmpty);
    });
    test('canceling after a return doesn\'t put it in stock twice', () {
      final st = shop();
      final p = st.productById('p1')!;
      final n = p.totalStock;
      final o = st.createOrder('c1', [it(1000000, n: 2)]);
      st.settings.orderNotify = false;
      st.setOrderStatus(o, OrderStatus.paid);
      expect(p.totalStock, n - 2);
      st.addReturn(o, OrderReturn(at: DateTime.now(), refund: 1000000, items: [(0, 1)], restocked: true));
      expect(p.totalStock, n - 1);
      st.setOrderStatus(o, OrderStatus.canceled);
      expect(p.totalStock, n);
    });
    test('back to waiting: the payment is forgotten; cod «paid» is its money', () {
      final st = shop()..settings.orderNotify = false;
      final o = st.createOrder('c1', [it(1000000)]);
      st.setOrderStatus(o, OrderStatus.paid);
      st.setOrderStatus(o, OrderStatus.pending);
      expect([o.paidAt, o.got], [null, 0]);
      final c = st.createOrder('c1', [it(1000000)])..payBy = 'cod';
      st.setOrderStatus(c, OrderStatus.shipped);
      expect(c.got, 0);
      st.setOrderStatus(c, OrderStatus.paid);
      expect(c.got, 1000000);
    });
    test('the report says the same as the book, and the Excel file opens', () {
      final st = shop();
      final now = DateTime.now();
      st.orders = [
        Order(id: 'a', number: 1, customerId: 'c1', items: [it(1000000, cost: 600000)], status: OrderStatus.paid, createdAt: now.subtract(const Duration(days: 40)), paidAt: now, shipFee: 50000),
        Order(id: 'b', number: 2, customerId: 'c1', items: [it(1000000)], status: OrderStatus.paid, createdAt: now, paidAt: now)..dueNow = 200000,
        Order(id: 'c', number: 3, customerId: 'c1', items: [it(9000000)], createdAt: now),
      ];
      final r = Report(st, days: 1);
      expect([r.revenue, r.profit, r.money.shipIn, r.stillOwed, r.costMissing, r.paidOrders], [1200000, 400000, 50000, 800000, 1, 2]);
      expect(r.last7Days.last, 1200000);
      expect(st.totalSpent('c1'), 1250000);
      final b = Books.of(st.orders, st.book, JMonth.of(now).start, JMonth.of(now).end);
      expect(b.order.sales, 1200000);
      final sheets = bookSheets(st, b);
      expect(sheets.length, 4);
      expect(sheets[1].rows.length, 3);
    });
    test('synced and saved whole', () {
      final st = shop();
      st.saveBook(BookEntry(id: 'b1', k: 'owe', amount: 10, cat: 'goods', who: 'علی', at: d(3), due: d(9), paid: [(d(4), 3)], goods: [GoodsLine(pid: 'p1', name: 'x', qty: 1, cost: 10)]));
      final j = st.syncSnapshot()['book|b1']!;
      final other = AppState()..applySynced('book', 'b1', j);
      expect(other.book.single.toJson(), st.book.single.toJson());
      other.applySynced('book', 'b1', null);
      expect(other.book, isEmpty);
    });
  });

  group('told to the assistant', () {
    JobHit? a(String s) => JobTalk.one(s);
    test('what it hears', () {
      expect(a('۵۰۰ هزار تومن اجاره دادم'), isNotNull);
      final h = a('۵۰۰ هزار تومن اجاره دادم')!;
      expect([h.$1, h.$2['amount'], h.$2['cat']], ['book_add', 500000, 'rent']);
      expect(a('۵۰۰ تومن اجاره دادم')!.$2['amount'], 500000);
      final t = a('یک میلیون و دویست هزار تومن خرج تبلیغ شد')!;
      expect([t.$2['amount'], t.$2['cat']], [1200000, 'ads']);
      final s = a('هزینه‌ی پست سفارش مریم ۴۵ هزار تومن شد')!;
      expect([s.$1, s.$2['who'], s.$2['amount']], ['order_ship_cost', 'مریم', 45000]);
      expect(a('ماه پیش چقدر خرج داشتم؟')!.$2['back'], 1);
      expect(a('به علی ۵۰۰ هزار تومن دادم')?.$1, isNot('book_add'));
    });
    test('it writes only after «آره», and takes it back', () async {
      final st = AppState();
      final o = await AsstJobs.run(st, 'book_add', {'amount': 500000, 'cat': 'rent'}, fa: true);
      expect(st.book, isEmpty);
      final done = await o.ask!.run();
      expect(st.book.single.amount, 500000);
      done.undo!();
      expect(st.book, isEmpty);
    });
    test('that a customer\'s money came stays by hand', () => expect(AsstJobs.byId('money_ok')!.needs, JobNeeds.hand));
  });
}
