import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../ai/sales_agent.dart';
import '../app_state.dart';
import '../data.dart';
import '../settings_kit.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';
import 'order_detail_screen.dart';

/// The smart seller's card-to-card orders whose receipt came in: you check your account,
/// then confirm (paid, the customer hears it) or reject (the customer hears why and may send the
/// right one). The AI never confirms money on its own.
class ReceiptReviewScreen extends StatelessWidget {
  const ReceiptReviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final list = SalesAgent.toConfirm(store);
    final waitingPay = store.orders.where((o) => o.byAi && o.status == OrderStatus.pending && o.payBy != 'cod' && o.receiptAt == null).length;
    return SettingsPage(title: context.tr('رسیدهای منتظر تأیید', 'Receipts to confirm'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
        child: AutoText(
          context.tr(
              'این سفارش‌ها رو فروشنده‌ی هوشمند ثبت کرده و مشتری رسید کارت‌به‌کارت فرستاده. اینزو نمی‌تونه ببینه پول واقعاً نشسته یا نه؛ اول حسابت رو چک کن، بعد تأیید یا رد کن.${waitingPay > 0 ? '\n${num2(waitingPay, true)} سفارش دیگه هنوز رسید نفرستادن.' : ''}',
              'The smart seller placed these orders and the customer sent a card-to-card receipt. Inzo can’t see whether money arrived — check your account first, then confirm or reject.${waitingPay > 0 ? '\n$waitingPay more orders have no receipt yet.' : ''}'),
          style: TextStyle(fontSize: 13, color: C.sub, height: 1.6),
        ),
      ),
      if (list.isEmpty)
        SGroup(children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Center(child: AutoText(context.tr('رسیدی منتظر تأیید نیست 🌱', 'No receipts waiting 🌱'), style: TextStyle(fontSize: 14, color: C.sub))),
          ),
        ]),
      for (final o in list) _ReceiptCard(o, fa: fa),
    ]);
  }
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard(this.o, {required this.fa});

  final Order o;
  final bool fa;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final cust = store.customer(o.customerId);
    final diff = o.receiptAmount > 0 && o.receiptAmount != o.due;
    final pic = o.receipt.isNotEmpty && File(o.receipt).existsSync();
    return SGroup(children: [
      Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tap(
            onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => OrderDetailScreen(orderId: o.id))),
            child: Row(children: [
              Expanded(
                child: AutoText('${cust.show(fa)} · #${num2(o.number, fa)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: C.ink)),
              ),
              AutoText(o.isDeposit ? context.tr('بیعانه ${money(o.due, true)}', 'Deposit ${money(o.due, false)}') : money(o.total, fa), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
            ]),
          ),
          const SizedBox(height: 6),
          AutoText(o.items.map((i) => '${i.show(fa)} × ${num2(i.qty, fa)}').join(fa ? '، ' : ', '), style: TextStyle(fontSize: 13, color: C.text2, height: 1.5)),
          const SizedBox(height: 6),
          AutoText(
            o.receiptAmount > 0
                ? context.tr('مبلغ روی رسید: ${money(o.receiptAmount, true)}', 'On the receipt: ${money(o.receiptAmount, false)}')
                : context.tr('مبلغ از روی عکس خونده نشد — خودت ببین', 'Couldn’t read the amount — look yourself'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: diff ? C.red : C.sub),
          ),
          if (diff)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: AutoText(context.tr('⚠️ با مبلغی که باید می‌اومد یکی نیست', '⚠️ Doesn’t match what was due'), style: TextStyle(fontSize: 13, color: C.red)),
            ),
          if (o.payRef.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: AutoText(context.tr('کد پیگیری: ${faDigits(o.payRef)}', 'Reference: ${o.payRef}'), style: TextStyle(fontSize: 13, color: C.sub)),
            ),
          if (pic) ...[
            const SizedBox(height: 10),
            Tap(
              onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                  builder: (_) => Scaffold(backgroundColor: Colors.black, appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white), body: InteractiveViewer(child: Center(child: Image.file(File(o.receipt))))))),
              child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(o.receipt), height: 160, fit: BoxFit.cover, width: double.infinity)),
            ),
          ],
          const SizedBox(height: 12),
          if (store.can(Perm.receipts))
            Row(children: [
              Expanded(
                child: _Btn(context.tr('رد', 'Reject'), C.red, C.chip, () async {
                  final why = await _askWhy(context, fa);
                  if (why == null || !context.mounted) return;
                  SalesAgent.reject(store, o, why);
                }),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: _Btn(context.tr('پول نشسته، تأیید', 'Money’s in — confirm'), Colors.white, C.accent, () async {
                  final ok = await showCupertinoDialog<bool>(
                    context: context,
                    builder: (ctx) => CupertinoAlertDialog(
                      title: AutoText(context.tr('حسابت رو چک کردی؟', 'Checked your account?')),
                      content: AutoText(context.tr('با تأیید، سفارش «پرداخت‌شده» می‌شه و به مشتری خبر داده می‌شه.', 'Confirming marks it paid and tells the customer.')),
                      actions: [
                        CupertinoDialogAction(child: AutoText(context.tr('نه هنوز', 'Not yet')), onPressed: () => Navigator.of(ctx).pop(false)),
                        CupertinoDialogAction(isDefaultAction: true, child: AutoText(context.tr('آره، تأیید', 'Yes, confirm')), onPressed: () => Navigator.of(ctx).pop(true)),
                      ],
                    ),
                  );
                  if (ok == true) SalesAgent.confirm(store, o);
                }),
              ),
            ])
          else
            AutoText(context.tr('تأیید پرداخت با صاحب فروشگاهه', 'The owner confirms payments'), style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
      ),
    ]);
  }
}

class _Btn extends StatelessWidget {
  const _Btn(this.label, this.ink, this.bg, this.onTap);
  final String label;
  final Color ink;
  final Color bg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
        onTap: onTap,
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          child: AutoText(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ink)),
        ),
      );
}

Future<String?> _askWhy(BuildContext context, bool fa) async {
  final opts = fa
      ? ['پول به حساب نرسیده', 'مبلغ کمتره', 'رسید مال این سفارش نیست', 'بدون دلیل']
      : ['Money didn’t arrive', 'Amount is short', 'Not this order’s receipt', 'No reason'];
  return showCupertinoModalPopup<String>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: AutoText(fa ? 'چرا رد می‌کنی؟ (به مشتری گفته می‌شه)' : 'Why? (the customer is told)'),
      actions: [
        for (var i = 0; i < opts.length; i++)
          CupertinoActionSheetAction(onPressed: () => Navigator.of(ctx).pop(i == opts.length - 1 ? '' : opts[i]), child: AutoText(opts[i])),
      ],
      cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(ctx).pop(), child: AutoText(fa ? 'انصراف' : 'Cancel')),
    ),
  );
}
