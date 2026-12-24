import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/cupertino.dart';

import 'app_state.dart';
import 'data.dart';
import 'media/text_scan.dart' show latinDigits;
import 'widgets.dart' show AutoText, jalaliLabel;

/// A fingerprint of the receipt picture (the same file sent twice gives the same one).
Future<String?> receiptPrint(String? path) async {
  if (path == null) return null;
  try {
    final f = File(path);
    if (!f.existsSync()) return null;
    return sha256.convert(await f.readAsBytes()).toString();
  } catch (_) {
    return null;
  }
}

/// «This receipt was already registered»: returns true only when you checked and still want it.
Future<bool> confirmDuplicateReceipt(BuildContext context, AppState store, Order prev, {required bool sameRef}) async {
  final fa = store.isFa;
  final who = store.customer(prev.customerId).show(fa);
  final when = agoText(prev.paidAt ?? prev.createdAt, fa);
  final ok = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: AutoText(sameRef ? (fa ? 'این کد پیگیری قبلاً ثبت شده' : 'This reference was used before') : (fa ? 'همین عکس رسید قبلاً ثبت شده' : 'This same receipt picture was used before')),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: AutoText(fa
            ? '${sameRef ? 'کد پیگیری ${faDigits(prev.payRef)}' : 'این عکس'} $when برای سفارش #${faDigits('${prev.number}')} $who ثبت شد. ممکنه رسید تکراری یا دست‌کاری‌شده باشه. اینزو نمی‌تونه ببینه پول واقعاً نشسته یا نه؛ قبل از ارسال، حسابت رو چک کن.'
            : '${sameRef ? 'Reference ${prev.payRef}' : 'This picture'} was registered $when for order #${prev.number} ($who). It may be a reused or edited receipt. Inzo can’t see whether money really arrived — check your account before shipping.'),
      ),
      actions: [
        CupertinoDialogAction(isDefaultAction: true, child: AutoText(fa ? 'ثبت نکن' : 'Don’t register'), onPressed: () => Navigator.of(ctx).pop(false)),
        CupertinoDialogAction(isDestructiveAction: true, child: AutoText(fa ? 'چک کردم، ثبت کن' : 'Checked — register'), onPressed: () => Navigator.of(ctx).pop(true)),
      ],
    ),
  );
  return ok == true;
}

/// L12 (24-12): what on the receipt matches the order and what doesn't (null = couldn't be read).
/// It only tells; the money is confirmed by you.
List<(bool?, String)> receiptChecks(AppState store, Order o) {
  final due = o.due;
  final card = latinDigits(store.settings.cardNumber).replaceAll(RegExp(r'\D'), '');
  final last4 = card.length == 16 ? card.substring(12) : '';
  final day = o.receiptDate;
  final from = DateTime(o.createdAt.year, o.createdAt.month, o.createdAt.day).subtract(const Duration(days: 1));
  final seen = o.payRef.isEmpty ? null : store.receiptSeenBefore(ref: o.payRef, orderId: o.id);
  return [
    o.receiptAmount == 0
        ? (null, tl('مبلغ از روی عکس خونده نشد', 'The amount couldn’t be read'))
        : o.receiptAmount == due
            ? (true, tl('مبلغ درسته: ${money(due, true)}', 'The amount matches: ${money(due, false)}'))
            : (false, tl('مبلغ ${money((o.receiptAmount - due).abs(), true)} ${o.receiptAmount < due ? 'کمتره' : 'بیشتره'}', 'The amount is ${money((o.receiptAmount - due).abs(), false)} ${o.receiptAmount < due ? 'short' : 'over'}')),
    day == null
        ? (null, tl('تاریخش خونده نشد', 'The date couldn’t be read'))
        : day.isBefore(from)
            ? (false, tl('تاریخ رسید قبل از این سفارشه: ${jalaliLabel(day)}', 'Paid before this order: ${day.month}/${day.day}'))
            : day.isAfter(DateTime.now().add(const Duration(days: 1)))
                ? (false, tl('تاریخ رسید برای آینده‌ست: ${jalaliLabel(day)}', 'Its date is in the future'))
                : (true, tl('تاریخش درسته: ${jalaliLabel(day)}', 'The date fits: ${day.month}/${day.day}')),
    if (last4.isNotEmpty)
      o.receiptCard.isEmpty
          ? (null, tl('کارت مقصد خونده نشد', 'The card it went to couldn’t be read'))
          : o.receiptCard == last4
              ? (true, tl('به کارت خودت: ${faDigits(last4)}', 'To your card: $last4'))
              : (false, tl('به یه کارت دیگه‌ست: ${faDigits(o.receiptCard)}', 'To another card: ${o.receiptCard}')),
    if (o.payRef.isEmpty)
      (null, tl('کد پیگیری خونده نشد', 'No tracking number was read'))
    else if (seen != null)
      (false, tl('این کد پیگیری روی سفارش #${faDigits('${seen.number}')} هم بوده', 'This tracking number was on order #${seen.number} too'))
    else
      (true, tl('کد پیگیری تکراری نیست: ${faDigits(o.payRef)}', 'The tracking number is new: ${o.payRef}')),
  ];
}
