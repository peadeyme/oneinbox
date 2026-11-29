import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'analytics.dart';
import 'app_state.dart';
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
      t('مبلغ کالا', 'Items'), t('ارسال', 'Shipping'), t('تخفیف', 'Discount'), t('مبلغ نهایی', 'Total'), t('قیمت خرید', 'Cost'), t('سود', 'Profit'),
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
        o.hasCost ? o.costTotal : null,
        o.hasCost && o.status.isRevenue ? o.itemsTotal - o.discount - o.costTotal : null,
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
    [t('فروش (تومان)', 'Sales (Toman)'), r.revenue],
    [t('سود تقریبی (تومان)', 'Approx. profit (Toman)'), r.profit],
    if (r.costMissing > 0) [t('سفارش بدون قیمت خرید (در سود حساب نشده)', 'Orders with no cost price (not in profit)'), r.costMissing],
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
    XSheet(t('سفارش‌ها', 'Orders'), orders, widths: [8, 17, 18, 11, 13, 40, 13, 10, 10, 13, 12, 12, 16, 16, 30]),
    XSheet(t('پرفروش‌ها', 'Best sellers'), sellers, widths: [30, 9, 14]),
    XSheet(t('انبار', 'Stock'), stock, widths: [28, 11, 9, 10, 13, 13, 13]),
    XSheet(t('خلاصه', 'Summary'), summary, widths: [40, 18]),
  ], rtl: fa);
  try {
    final dir = await getTemporaryDirectory();
    final now = DateTime.now();
    final j = toJalali(now.year, now.month, now.day);
    final name = fa ? 'inzo-report-${j.$1}-${j.$2}-${j.$3}.xlsx' : 'inzo-report-${now.year}-${now.month}-${now.day}.xlsx';
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    if (context.mounted) await shareFile(context, f.path);
  } catch (_) {
    if (context.mounted) toast(context, fa ? 'فایل ساخته نشد' : 'Could not make the file');
  }
}
