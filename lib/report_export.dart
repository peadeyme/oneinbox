import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'analytics.dart';
import 'app_state.dart';
import 'books.dart';
import 'data.dart';
import 'media_widgets.dart' show shareFile;
import 'widgets.dart' show toJalali, toast;
import 'xlsx.dart';

String _date(DateTime d) {
  final j = toJalali(d.year, d.month, d.day);
  return '${j.$1}/${j.$2.toString().padLeft(2, '0')}/${j.$3.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// The report as an Excel file (orders, best sellers, stock, summary), handed to the share sheet.
Future<void> exportReport(BuildContext context, AppState store, Report r) async {
  final fa = store.isFa;
  String t(String a, String b) => fa ? a : b;
  final orders = [
    [
      t('شماره', 'No.'), t('تاریخ', 'Date'), t('مشتری', 'Customer'), t('کانال', 'Channel'), t('وضعیت', 'Status'), t('اقلام', 'Items'),
      t('مبلغ کالا', 'Items'), t('ارسال', 'Shipping'), t('تخفیف', 'Discount'), t('مبلغ نهایی', 'Total'), t('گرفته‌شده', 'Received'), t('مانده', 'Still owed'), t('برگشت داده', 'Refunded'), t('هزینه‌ی واقعی ارسال', 'Shipping cost'), t('قیمت خرید', 'Cost'), t('سود کالا', 'Goods profit'),
      t('کد پیگیری پرداخت', 'Payment ref'), t('کد رهگیری', 'Tracking'), t('شهر/آدرس', 'Address'),
    ],
    for (final o in r.periodOrders)
      [
        o.number,
        fa ? _date(o.createdAt) : o.createdAt.toIso8601String().substring(0, 16).replaceAll('T', ' '),
        store.customer(o.customerId).show(fa),
        () {
          final ch = r.channelOfCustomer[o.customerId];
          return ch == null ? '' : (fa ? ch.nameFa : ch.nameEn);
        }(),
        o.status.label(fa),
        o.items.map((i) => '${i.show(fa)} ×${i.qty}').join(' ، '),
        o.itemsTotal,
        o.shipFee,
        o.discount,
        o.total,
        o.got,
        o.left > 0 ? o.left : null,
        o.refunded > 0 ? o.refunded : null,
        o.shipCost > 0 ? o.shipCost : null,
        o.allCost ? o.costTotal : null,
        // only when every item's cost is known: half a profit isn't a profit
        o.allCost && o.status.isRevenue && o.moneyIn.isNotEmpty ? OrderMoney.of([o], DateTime(2000), DateTime(2200)).profit : null,
        o.payRef,
        o.tracking,
        o.shipAddress,
      ],
  ];
  final top = r.topItems(fa, n: 200);
  final sellers = [
    [t('محصول', 'Product'), t('تعداد', 'Qty'), t('فروش', 'Sales')],
    for (final it in top) [it.$1, it.$2, it.$3],
  ];
  final stock = [
    [t('محصول', 'Product'), t('رنگ', 'Color'), t('سایز', 'Size'), t('موجودی', 'In stock'), t('رزرو تا پرداخت', 'Held'), t('قیمت', 'Price'), t('قیمت خرید', 'Cost')],
    for (final p in store.products)
      for (final v in p.variants) [p.name, v.$1, v.$2, p.stockOf(v.$1, v.$2), store.reservedOf(p.id, v.$1, v.$2), p.price, p.cost > 0 ? p.cost : null],
  ];
  String pct(double v) => '${(v * 100).round()}%';
  final summary = [
    [t('مورد', 'Item'), t('مقدار', 'Value')],
    [t('از تاریخ', 'From'), fa ? _date(r.from) : r.from.toIso8601String().substring(0, 10)],
    [t('تا تاریخ', 'To'), fa ? _date(r.to) : r.to.toIso8601String().substring(0, 10)],
    [t('فروش کالا که پولش اومده (تومان)', 'Goods sold and paid (Toman)'), r.revenue],
    [t('کرایه‌ی ارسال گرفته‌شده', 'Shipping received'), r.money.shipIn],
    [t('برگشت پول به مشتری', 'Refunded'), r.money.refunds],
    [t('سود کالا (تومان)', 'Goods profit (Toman)'), r.profit],
    if (r.money.salesNoCost > 0) [t('فروش بدون قیمت خرید (در سود حساب نشده)', 'Sales with no cost price (not in profit)'), r.money.salesNoCost],
    [t('مانده پیش مشتری‌ها (الان)', 'Still owed by customers (now)'), r.stillOwed],
    [t('سفارش پرداخت‌شده', 'Paid orders'), r.paidOrders],
    [t('میانگین هر سفارش', 'Average order'), r.avgOrder],
    [t('سفارش ← پرداخت', 'Order → paid'), pct(r.paidRate)],
    [t('چت ← سفارش', 'Chat → order'), pct(r.conversion)],
    [t('لغو شده', 'Canceled'), r.canceled],
    [t('مشتری تکراری', 'Repeat buyers'), pct(r.repeatShare)],
    [t('پرداخت‌شده، ارسال‌نشده (الان)', 'Paid, not shipped (now)'), r.unshipped],
    for (final ch in Channel.values)
      if (r.revenueByChannel[ch]! > 0) [t('فروش ${ch.nameFa}', '${ch.nameEn} sales'), r.revenueByChannel[ch]!],
  ];
  final bytes = buildXlsx([
    XSheet(t('سفارش‌ها', 'Orders'), orders, widths: [8, 17, 18, 11, 13, 40, 13, 10, 10, 13, 13, 12, 12, 13, 12, 12, 16, 16, 30]),
    XSheet(t('پرفروش‌ها', 'Best sellers'), sellers, widths: [30, 9, 14]),
    XSheet(t('انبار', 'Stock'), stock, widths: [28, 11, 9, 10, 13, 13, 13]),
    XSheet(t('خلاصه', 'Summary'), summary, widths: [40, 18]),
  ], rtl: fa);
  final now = DateTime.now();
  final j = toJalali(now.year, now.month, now.day);
  if (context.mounted) await _share(context, fa, bytes, fa ? 'inzo-report-${j.$1}-${j.$2}-${j.$3}.xlsx' : 'inzo-report-${now.year}-${now.month}-${now.day}.xlsx');
}

Future<void> _share(BuildContext context, bool fa, List<int> bytes, String name) async {
  try {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    if (context.mounted) await shareFile(context, f.path);
  } catch (_) {
    if (context.mounted) toast(context, fa ? 'فایل ساخته نشد' : 'Could not make the file');
  }
}

/// «حساب‌وکتاب» of a stretch of time for the accountant: the sums, every payment, every line written, debts now.
Future<void> exportBooks(BuildContext context, AppState store, Books b, {String? name}) async {
  final fa = store.isFa;
  final bytes = buildXlsx(bookSheets(store, b), rtl: fa);
  final j = JMonth.of(b.from);
  await _share(context, fa, bytes, 'inzo-book-${name ?? '${j.year}-${j.month}-${j.day(b.from)}'}.xlsx');
}

List<XSheet> bookSheets(AppState store, Books b) {
  final fa = store.isFa;
  String t(String a, String e) => fa ? a : e;
  String day(DateTime d) => fa ? _date(d).split(' ').first : d.toIso8601String().substring(0, 10);
  final o = b.order;
  final debts = Debts.of(store.orders, store.book, (id) => store.customer(id).show(fa));
  final pays = <(DateTime, Order, int, String)>[
    for (final x in store.orders) ...[
      for (final (i, (at, n)) in x.moneyIn.indexed)
        if (!at.isBefore(b.from) && at.isBefore(b.to)) (at, x, n, i > 0 || x.firstPay == 0 ? t('بقیه / موقع تحویل', 'Rest / on delivery') : (x.isDeposit ? t('بیعانه', 'Deposit') : t('پرداخت', 'Payment'))),
      for (final r in x.returns)
        if (r.refund > 0 && !r.at.isBefore(b.from) && r.at.isBefore(b.to)) (r.at, x, -r.refund, t('برگشت پول', 'Refund')),
    ],
  ]..sort((x, y) => x.$1.compareTo(y.$1));
  return [
    XSheet(t('خلاصه', 'Summary'), [
      [t('مورد', 'Item'), t('تومان', 'Toman')],
      [t('از', 'From'), day(b.from)],
      [t('تا', 'To'), day(b.to.subtract(const Duration(hours: 1)))],
      [t('فروش کالا (تخفیف و برگشتی کم شده)', 'Goods sold (discounts and refunds off)'), o.sales],
      [t('قیمت خرید کالای فروخته‌شده', 'Cost of goods sold'), o.sales - o.salesNoCost - o.profit],
      [t('فروش بدون قیمت خرید (سودش حساب نشده)', 'Sales with no cost price (profit left out)'), o.salesNoCost],
      [t('کرایه‌ی ارسال از مشتری', 'Shipping from customers'), o.shipIn],
      [t('هزینه‌ی واقعی ارسال', 'Real shipping cost'), o.shipCost],
      [t('درآمد دیگه', 'Other income'), b.otherIn],
      [t('خرج‌ها', 'Expenses'), b.expenses],
      [t('سود', 'Profit'), b.profit],
      ['', null],
      [t('پولی که اومده', 'Money in'), b.cashIn],
      [t('پولی که رفته', 'Money out'), b.cashOut],
      [t('خرید کالا (تو سود حساب نیست)', 'Goods bought (not in profit)'), b.goodsOut],
      [t('برداشت صاحب فروشگاه (تو سود حساب نیست)', 'Taken by the owner (not in profit)'), b.ownOut],
      [t('طلب، الان', 'Owed to the shop, now'), debts.owedSum],
      [t('بدهی، الان', 'The shop owes, now'), debts.oweSum],
    ], widths: [44, 18]),
    XSheet(t('پول سفارش‌ها', 'Order payments'), [
      [t('تاریخ', 'Date'), t('سفارش', 'Order'), t('مشتری', 'Customer'), t('بابت', 'For'), t('مبلغ', 'Amount'), t('کد پیگیری', 'Reference')],
      for (final (at, x, n, w) in pays) [day(at), x.number, store.customer(x.customerId).show(fa), w, n, x.payRef],
    ], widths: [12, 9, 20, 20, 14, 18]),
    XSheet(t('خرج و درآمد', 'Entries'), [
      [t('تاریخ', 'Date'), t('نوع', 'Kind'), t('دسته', 'Category'), t('مبلغ', 'Amount'), t('طرف حساب', 'With'), t('توضیح', 'Note'), t('کالا', 'Goods')],
      for (final (d, e) in b.lines.reversed)
        [
          day(d),
          e.isIn ? t('درآمد', 'Income') : t('خرج', 'Expense'),
          fa ? BookCat.of(e).fa : BookCat.of(e).en,
          e.isIn ? e.amount : -e.amount,
          e.who,
          e.note,
          e.goods.map((g) => '${g.name}${g.color.isEmpty ? '' : ' ${g.color}'}${g.size.isEmpty ? '' : ' ${g.size}'} ×${g.qty} @${g.cost}').join(' ، '),
        ],
    ], widths: [12, 9, 14, 14, 18, 28, 40]),
    XSheet(t('طلب و بدهی', 'Debts'), [
      [t('کی', 'Who'), t('نوع', 'Kind'), t('مانده', 'Left'), t('از', 'Since'), t('موعد', 'Due'), t('بابت', 'For')],
      for (final (l, k) in [(debts.owed, t('طلب', 'Owed to the shop')), (debts.owe, t('بدهی', 'The shop owes'))])
        for (final r in l) [r.who, k, r.left, day(r.since), r.due == null ? '' : day(r.due!), r.order != null ? t('سفارش ${r.order!.number}', 'Order ${r.order!.number}') : (r.entry?.note ?? '')],
    ], widths: [22, 16, 14, 12, 12, 26]),
  ];
}
