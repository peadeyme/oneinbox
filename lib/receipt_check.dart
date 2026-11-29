import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/cupertino.dart';

import 'app_state.dart';
import 'data.dart';
import 'widgets.dart' show AutoText;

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
  final when = ago(prev.paidAt ?? prev.createdAt, fa);
  final ok = await showCupertinoDialog<bool>(
    context: context,
    builder: (ctx) => CupertinoAlertDialog(
      title: AutoText(sameRef ? (fa ? 'این کد پیگیری قبلاً ثبت شده' : 'This reference was used before') : (fa ? 'همین عکس رسید قبلاً ثبت شده' : 'This same receipt picture was used before')),
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: AutoText(fa
            ? '${sameRef ? 'کد پیگیری ${faDigits(prev.payRef)}' : 'این عکس'} $when پیش برای سفارش #${faDigits('${prev.number}')} $who ثبت شد. ممکنه رسید تکراری یا دست‌کاری‌شده باشه. اینزو نمی‌تونه ببینه پول واقعاً نشسته یا نه؛ قبل از ارسال، حسابت رو چک کن.'
            : '${sameRef ? 'Reference ${prev.payRef}' : 'This picture'} was registered $when ago for order #${prev.number} ($who). It may be a reused or edited receipt. Inzo can’t see whether money really arrived — check your account before shipping.'),
      ),
      actions: [
        CupertinoDialogAction(isDefaultAction: true, child: AutoText(fa ? 'ثبت نکن' : 'Don’t register'), onPressed: () => Navigator.of(ctx).pop(false)),
        CupertinoDialogAction(isDestructiveAction: true, child: AutoText(fa ? 'چک کردم، ثبت کن' : 'Checked — register'), onPressed: () => Navigator.of(ctx).pop(true)),
      ],
    ),
  );
  return ok == true;
}
