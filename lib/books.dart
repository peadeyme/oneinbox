import 'data.dart';
import 'widgets.dart' show toJalali;

/// «حساب‌وکتاب» (29-12): what came in, what went out, who owes whom, and the month's real profit.
///
/// Every number here is from something recorded: an order's payments, a line the shop wrote.
/// Nothing is guessed: what isn't known (an item with no purchase price) is said, not filled in.

/// Kinds of expense and income: (id, Persian, English, counts in profit).
class BookCat {
  const BookCat(this.id, this.fa, this.en, {this.profit = true});
  final String id, fa, en;

  /// Goods bought aren't a loss (they're in stock, and their cost counts when they sell);
  /// the owner's own money in or out isn't the shop's profit.
  final bool profit;

  static const out = [
    BookCat('rent', 'اجاره', 'Rent'),
    BookCat('salary', 'حقوق', 'Salaries'),
    BookCat('ads', 'تبلیغ', 'Ads'),
    BookCat('pack', 'بسته‌بندی', 'Packaging'),
    BookCat('ship', 'پست و پیک', 'Shipping'),
    BookCat('bills', 'قبض و اینترنت', 'Bills'),
    BookCat('tools', 'وسیله و تعمیر', 'Tools'),
    BookCat('fee', 'کارمزد', 'Fees'),
    BookCat('goods', 'خرید کالا', 'Goods', profit: false),
    BookCat('own', 'برداشت خودم', 'Taken by me', profit: false),
    BookCat('other', 'بقیه', 'Other'),
  ];
  static const income = [
    BookCat('other', 'درآمد دیگه', 'Other income'),
    BookCat('capital', 'پول خودم', 'My own money', profit: false),
  ];

  static BookCat of(BookEntry e) => (e.isIn ? income : out).firstWhere((c) => c.id == e.cat, orElse: () => (e.isIn ? income.first : out.last));
}

/// A line of goods bought.
class GoodsLine {
  GoodsLine({required this.pid, required this.name, this.color = '', this.size = '', required this.qty, required this.cost});
  final String pid, name, color, size;
  final int qty;

  /// Price of one.
  final int cost;
  int get sum => qty * cost;

  Map<String, dynamic> toJson() => {'pid': pid, 'name': name, if (color.isNotEmpty) 'c': color, if (size.isNotEmpty) 's': size, 'n': qty, 'cost': cost};
  factory GoodsLine.fromJson(Map<String, dynamic> j) => GoodsLine(
      pid: '${j['pid'] ?? ''}', name: '${j['name'] ?? ''}', color: '${j['c'] ?? ''}', size: '${j['s'] ?? ''}', qty: (j['n'] as num?)?.toInt() ?? 0, cost: (j['cost'] as num?)?.toInt() ?? 0);
}

/// One line of the book: money out, money in, or a debt (theirs to us, ours to them).
class BookEntry {
  BookEntry({required this.id, required this.k, required this.amount, this.cat = 'other', this.note = '', this.who = '', required this.at, this.photo = '', this.by = '', this.monthly = false, this.until, this.due, List<(DateTime, int)>? paid, List<GoodsLine>? goods})
      : paid = paid ?? [],
        goods = goods ?? [];

  final String id;

  /// 'out' | 'in' | 'owed' (someone owes the shop) | 'owe' (the shop owes someone)
  String k;
  int amount;
  String cat, note;

  /// The person or supplier.
  String who;
  DateTime at;

  /// The receipt's photo: a file here, or `blob:<hash>` while it comes from another device.
  String photo;

  /// Who wrote it ('o…' / 'm…').
  String by;

  /// Comes again every month on the same day of the Persian month, until [until].
  bool monthly;
  DateTime? until;

  /// A debt's day.
  DateTime? due;

  /// Parts of a debt that were paid.
  final List<(DateTime, int)> paid;
  final List<GoodsLine> goods;

  bool get isIn => k == 'in';
  bool get isDebt => k == 'owed' || k == 'owe';
  int get paidSum => paid.fold(0, (s, p) => s + p.$2);
  int get left => isDebt ? (amount - paidSum).clamp(0, amount).toInt() : 0;

  /// The days it counts on in [from, to): once, or once a month.
  List<DateTime> days(DateTime from, DateTime to, {DateTime? now}) {
    bool inside(DateTime d) => !d.isBefore(from) && d.isBefore(to);
    if (!monthly) return inside(at) ? [at] : const [];
    final n = now ?? DateTime.now();
    final out = <DateTime>[];
    final dayOf = JMonth.of(at).day(at);
    for (var m = JMonth.of(at); m.start.isBefore(to) && !m.start.isAfter(n); m = m.next) {
      final d0 = m.start.add(Duration(days: (dayOf < m.length ? dayOf : m.length) - 1, hours: 12));
      final d = m.start == JMonth.of(at).start ? at : d0;
      if (d.isAfter(n) || (until != null && d.isAfter(until!))) break;
      if (inside(d)) out.add(d);
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'k': k,
        'amount': amount,
        'cat': cat,
        if (note.isNotEmpty) 'note': note,
        if (who.isNotEmpty) 'who': who,
        'at': at.toIso8601String(),
        if (photo.isNotEmpty) 'photo': photo,
        if (by.isNotEmpty) 'by': by,
        if (monthly) 'monthly': true,
        if (until != null) 'until': until!.toIso8601String(),
        if (due != null) 'due': due!.toIso8601String(),
        if (paid.isNotEmpty) 'paid': [for (final p in paid) [p.$1.toIso8601String(), p.$2]],
        if (goods.isNotEmpty) 'goods': goods.map((g) => g.toJson()).toList(),
      };

  factory BookEntry.fromJson(Map<String, dynamic> j) => BookEntry(
        id: '${j['id']}',
        k: '${j['k'] ?? 'out'}',
        amount: (j['amount'] as num?)?.toInt() ?? 0,
        cat: '${j['cat'] ?? 'other'}',
        note: '${j['note'] ?? ''}',
        who: '${j['who'] ?? ''}',
        at: DateTime.tryParse('${j['at']}') ?? DateTime.now(),
        photo: '${j['photo'] ?? ''}',
        by: '${j['by'] ?? ''}',
        monthly: j['monthly'] == true,
        until: DateTime.tryParse('${j['until'] ?? ''}'),
        due: DateTime.tryParse('${j['due'] ?? ''}'),
        paid: [
          for (final x in (j['paid'] as List? ?? const []))
            if (x is List && x.length == 2) (DateTime.tryParse('${x[0]}') ?? DateTime.now(), (x[1] as num).toInt()),
        ],
        goods: [for (final x in (j['goods'] as List? ?? const [])) if (x is Map) GoodsLine.fromJson(Map<String, dynamic>.from(x))],
      );

  BookEntry copy() => BookEntry.fromJson(toJson());
}

/// A month of the Persian calendar.
class JMonth {
  const JMonth(this.start, this.year, this.month);

  factory JMonth.of(DateTime d) {
    final j = toJalali(d.year, d.month, d.day);
    return JMonth(DateTime(d.year, d.month, d.day - j.$3 + 1), j.$1, j.$2);
  }

  final DateTime start;
  final int year, month;

  static const names = ['فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', 'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'];
  String get name => names[month - 1];

  /// The first day after it.
  DateTime get end => next.start;
  JMonth get next => JMonth.of(DateTime(start.year, start.month, start.day + 35));
  JMonth get before => JMonth.of(DateTime(start.year, start.month, start.day - 5));
  int get length => (end.difference(start).inHours / 24).round();
  int day(DateTime d) => toJalali(d.year, d.month, d.day).$3;

  /// Months from this one, 0 = the same.
  int minus(JMonth o) => (year - o.year) * 12 + month - o.month;

  @override
  bool operator ==(Object other) => other is JMonth && other.year == year && other.month == month;
  @override
  int get hashCode => year * 12 + month;
}

/// The orders' money in one stretch of time.
class OrderMoney {
  /// Goods sold for (discounts off, what was given back off); the deposit counts, the rest when it comes.
  int sales = 0;

  /// What customers paid for shipping, and what shipping really cost.
  int shipIn = 0, shipCost = 0;

  /// Orders whose real shipping cost isn't written.
  int shipUnknown = 0;

  /// Sales minus the goods' cost, only over goods whose purchase price is known.
  int profit = 0;

  /// Sales of goods with no purchase price: not in [profit], and said so.
  int salesNoCost = 0;
  int itemsNoCost = 0;

  /// The money itself.
  int cashIn = 0, refunds = 0;

  /// Orders that got their first payment in this time.
  final List<Order> orders = [];

  /// Payments one by one: (when, order, goods part).
  final List<(DateTime, Order, int)> parts = [];

  static OrderMoney of(Iterable<Order> all, DateTime from, DateTime to) {
    bool inside(DateTime d) => !d.isBefore(from) && d.isBefore(to);
    final m = OrderMoney();
    for (final o in all) {
      final pays = o.moneyIn;
      if (pays.isEmpty) continue;
      final goodsNet = (o.itemsTotal - o.discount).clamp(0, o.itemsTotal).toInt();
      final known = o.items.where((i) => i.cost > 0).fold(0, (s, i) => s + i.price * i.qty);
      final share = o.itemsTotal == 0 ? 0.0 : known / o.itemsTotal;
      final cost = o.costTotal;
      var had = 0;
      double goodsOf(int sum) => (sum < goodsNet ? sum : goodsNet).toDouble();
      for (final (i, (at, n)) in pays.indexed) {
        // what comes first is for the goods; shipping is the last of it
        final g = (goodsOf(had + n) - goodsOf(had)).round();
        had += n;
        if (!inside(at)) continue;
        m.cashIn += n;
        m.sales += g;
        m.shipIn += n - g;
        m.profit += (g * share - (goodsNet == 0 ? (i == 0 ? cost : 0) : cost * g / goodsNet)).round();
        m.salesNoCost += (g * (1 - share)).round();
        m.parts.add((at, o, g));
        if (i == 0) {
          m.orders.add(o);
          m.itemsNoCost += o.items.where((x) => x.cost <= 0).fold(0, (s, x) => s + x.qty);
          if (o.shipCost > 0) {
            m.shipCost += o.shipCost;
          } else if (o.shipFee > 0 || o.shipMethod.isNotEmpty) {
            m.shipUnknown++;
          }
        }
      }
      final got = o.got;
      final g = goodsOf(got).round();
      final paidPart = goodsNet == 0 ? 1.0 : g / goodsNet;
      for (final r in o.returns) {
        if (inside(r.at)) m.refunds += r.refund;
      }
      if (o.status == OrderStatus.canceled) {
        // the sale is undone on the day it was canceled; what the shop keeps by agreement stays a sale
        final kept = o.returns.isNotEmpty && o.returns.last.over ? (got - o.refunded).clamp(0, got) : 0;
        if (o.canceledAt != null && inside(o.canceledAt!)) {
          m.sales -= g;
          m.shipIn -= got - g;
          m.profit -= (g * share - cost * paidPart).round();
          m.salesNoCost -= (g * (1 - share)).round();
          m.parts.add((o.canceledAt!, o, -g));
        }
        if (kept > 0 && inside(o.returns.last.at)) {
          m.sales += kept.toInt();
          m.profit += kept.toInt();
        }
        continue;
      }
      var back = 0;
      for (final r in o.returns) {
        final before = back;
        back += r.refund;
        if (!inside(r.at)) continue;
        // a refund takes back the goods' price first
        final gb = ((back < g ? back : g) - (before < g ? before : g)).toInt();
        m.sales -= gb;
        m.shipIn -= r.refund - gb;
        m.profit -= (gb * share).round();
        m.salesNoCost -= (gb * (1 - share)).round();
        if (gb != 0) m.parts.add((r.at, o, -gb));
        if (r.restocked) {
          for (final (i, n) in r.items) {
            if (i >= 0 && i < o.items.length) m.profit += (o.items[i].cost * n * paidPart).round();
          }
        }
      }
    }
    return m;
  }
}

/// The whole book over one stretch of time.
class Books {
  Books._(this.from, this.to, this.order);

  final DateTime from, to;
  final OrderMoney order;

  /// Lines of the book in this time, newest first: (when, entry). A monthly one comes once per month.
  final List<(DateTime, BookEntry)> lines = [];

  /// Expenses by kind (goods bought and money the owner took are here too; see [BookCat.profit]).
  final Map<String, int> outBy = {};
  int expenses = 0, otherIn = 0;

  /// Money that moved but isn't profit: goods, the owner's own, debts paid and got back.
  int goodsOut = 0, ownOut = 0, ownIn = 0, debtOut = 0, debtIn = 0;

  /// Real profit: goods' profit + what's left of shipping + other income − expenses.
  int get profit => order.profit + (order.shipIn - order.shipCost) + otherIn - expenses;

  int get cashIn => order.cashIn + otherIn + ownIn + debtIn;
  int get cashOut => order.refunds + order.shipCost + expenses + goodsOut + ownOut + debtOut;

  /// What stayed, from what's written here.
  int get cash => cashIn - cashOut;

  /// Goods sold for since [from] (what came in, by the same rule as the reports).
  static int sold(Iterable<Order> orders, DateTime from, [DateTime? to]) => OrderMoney.of(orders, from, to ?? DateTime.now().add(const Duration(minutes: 1))).sales;

  bool get empty => order.parts.isEmpty && lines.isEmpty;

  static Books of(Iterable<Order> orders, Iterable<BookEntry> book, DateTime from, DateTime to, {DateTime? now}) {
    final b = Books._(from, to, OrderMoney.of(orders, from, to));
    for (final e in book) {
      if (e.isDebt) {
        for (final (at, n) in e.paid) {
          if (at.isBefore(from) || !at.isBefore(to)) continue;
          e.k == 'owe' ? b.debtOut += n : b.debtIn += n;
        }
        continue;
      }
      for (final d in e.days(from, to, now: now)) {
        b.lines.add((d, e));
        final c = BookCat.of(e);
        if (e.isIn) {
          c.profit ? b.otherIn += e.amount : b.ownIn += e.amount;
          continue;
        }
        b.outBy[c.id] = (b.outBy[c.id] ?? 0) + e.amount;
        if (c.profit) {
          b.expenses += e.amount;
        } else if (c.id == 'goods') {
          b.goodsOut += e.amount;
        } else {
          b.ownOut += e.amount;
        }
      }
    }
    b.lines.sort((x, y) => y.$1.compareTo(x.$1));
    return b;
  }

  /// The average cost of one after buying [n] more at [cost]: what's in stock keeps its price's weight.
  static int averageCost(int inStock, int was, int n, int cost) {
    if (n <= 0 || cost <= 0) return was;
    if (inStock <= 0 || was <= 0) return cost;
    return ((inStock * was + n * cost) / (inStock + n)).round();
  }
}

/// Who owes whom: from the book's debts and from the orders themselves.
class Debts {
  Debts(this.owed, this.owe);

  /// (who, how much, its day, the entry or the order).
  final List<DebtRow> owed, owe;
  int get owedSum => owed.fold(0, (s, d) => s + d.left);
  int get oweSum => owe.fold(0, (s, d) => s + d.left);

  /// Its day has come (or passed).
  List<DebtRow> due(DateTime now) =>
      [...owed, ...owe].where((d) => d.due != null && !d.due!.isAfter(DateTime(now.year, now.month, now.day, 23, 59))).toList();

  static Debts of(Iterable<Order> orders, Iterable<BookEntry> book, String Function(String customerId) name) {
    final a = <DebtRow>[], b = <DebtRow>[];
    for (final o in orders) {
      if (o.left > 0) a.add(DebtRow(name(o.customerId), o.left, o.paidAt ?? o.createdAt, order: o));
      if (o.toGiveBack > 0) b.add(DebtRow(name(o.customerId), o.toGiveBack, o.canceledAt ?? o.createdAt, order: o));
    }
    for (final e in book) {
      if (e.left > 0) (e.k == 'owed' ? a : b).add(DebtRow(e.who.isEmpty ? e.note : e.who, e.left, e.at, entry: e, due: e.due));
    }
    int by(DebtRow x, DebtRow y) => (x.due ?? x.since).compareTo(y.due ?? y.since);
    return Debts(a..sort(by), b..sort(by));
  }
}

class DebtRow {
  DebtRow(this.who, this.left, this.since, {this.order, this.entry, this.due});
  final String who;
  final int left;
  final DateTime since;
  final DateTime? due;
  final Order? order;
  final BookEntry? entry;
}
