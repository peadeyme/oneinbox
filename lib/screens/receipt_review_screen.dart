import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:inzo_native/inzo_native.dart';

import '../ai/sales_agent.dart';
import '../app_state.dart';
import '../data.dart';
import '../media/text_scan.dart' show parseReceipt;
import '../receipt_check.dart';
import '../settings_kit.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'order_detail_screen.dart';

/// The smart seller's card-to-card orders whose receipt came in: you check your account,
/// then confirm (paid, the customer hears it) or reject (the customer hears why and may send the
/// right one). The AI never confirms money on its own.
class ReceiptReviewScreen extends StatefulWidget {
  const ReceiptReviewScreen({super.key, this.first});

  /// The order to show first (opened from the assistant).
  final String? first;

  @override
  State<ReceiptReviewScreen> createState() => _ReceiptReviewScreenState();
}

class _ReceiptReviewScreenState extends State<ReceiptReviewScreen> {
  final _read = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _readAll());
  }

  /// What came in while Inzo was closed was never read: read it now (on the phone, where it can).
  Future<void> _readAll() async {
    if (!mounted || !InzoNative.canScanText) return;
    final store = context.store;
    for (final o in SalesAgent.toConfirm(store)) {
      if (o.receiptAmount > 0 && o.receiptDate != null || o.receipt.isEmpty || !_read.add(o.id)) continue;
      try {
        if (!File(o.receipt).existsSync()) continue;
        final info = parseReceipt(await InzoNative.recognizeText(o.receipt) ?? const []);
        if (o.receiptAmount == 0) o.receiptAmount = info.amount ?? 0;
        o.receiptDate ??= info.date;
        if (o.receiptCard.isEmpty) o.receiptCard = info.card;
        if (o.payRef.isEmpty) o.payRef = info.tracking ?? '';
        store.touch();
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final list = SalesAgent.toConfirm(store);
    if (widget.first != null) list.sort((a, b) => a.id == widget.first ? -1 : (b.id == widget.first ? 1 : 0));
    final waitingPay = store.orders.where((o) => o.byAi && o.status == OrderStatus.pending && o.payBy != 'cod' && o.receiptAt == null).length;
    return SettingsPage(title: context.tr('رسیدهای منتظر تأیید', 'Receipts to confirm'), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
        child: AutoText(
          context.tr(
              'اینزو نمی‌تونه ببینه پول واقعاً نشسته یا نه (رسید هم می‌تونه جعلی باشه)؛ اول حسابت رو چک کن.${waitingPay > 0 ? ' ${num2(waitingPay, true)} سفارش دیگه هنوز منتظر واریزه.' : ''}',
              'Inzo can’t see whether the money arrived (a receipt can be fake) — check your account first.${waitingPay > 0 ? ' $waitingPay more orders are waiting for payment.' : ''}'),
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
      for (final o in list) _ReceiptCard(o, fa: fa, key: ValueKey(o.id)),
    ]);
  }
}

/// K2 (24-12): the picture beside what it should be, what matches and what doesn't, and one slide
/// to say the money is in (a slide can't happen by accident, so there's no second question).
class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard(this.o, {super.key, required this.fa});

  final Order o;
  final bool fa;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final cust = store.customer(o.customerId);
    final pic = o.receipt.isNotEmpty && File(o.receipt).existsSync();
    final chat = store.conversationsOf(o.customerId).firstOrNull;
    final checks = receiptChecks(store, o);
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: squircle(color: C.card, radius: 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tap(
            onTap: pic
                ? () => Navigator.of(context).push(CupertinoPageRoute<void>(
                    builder: (_) => Scaffold(backgroundColor: Colors.black, appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white), body: InteractiveViewer(child: Center(child: Image.file(File(o.receipt)))))))
                : (chat == null ? null : () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => ChatScreen(conversationId: chat.id)))),
            label: context.tr('عکس رسید', 'Receipt picture'),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: pic
                  ? Image.file(File(o.receipt), width: 118, height: 168, fit: BoxFit.cover, cacheWidth: 360)
                  : Container(
                      width: 118,
                      height: 168,
                      color: C.field,
                      padding: const EdgeInsets.all(8),
                      alignment: Alignment.center,
                      child: AutoText(context.tr('عکس تو چته؛ بزن ببینش', 'It’s in the chat — tap to see'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.6, color: C.sub)),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tap(
                onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => OrderDetailScreen(orderId: o.id))),
                label: context.tr('سفارش', 'Order'),
                child: AutoText('${cust.show(fa)} · #${num2(o.number, fa)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w700, color: C.ink)),
              ),
              const SizedBox(height: 4),
              AutoText(o.isDeposit ? context.tr('باید باشه (بیعانه)', 'Should be (deposit)') : context.tr('باید باشه', 'Should be'), style: TextStyle(fontSize: 13, color: C.sub)),
              FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: AutoText(money(o.due, fa), style: TextStyle(fontSize: 21, height: 1.4, fontWeight: FontWeight.w800, color: C.ink))),
              const SizedBox(height: 4),
              AutoText(o.items.map((i) => '${i.show(fa)} × ${num2(i.qty, fa)}').join(fa ? '، ' : ', '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.text2, height: 1.6)),
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        for (final (ok, text) in checks)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Icon(ok == null ? Icons.remove_circle_outline_rounded : (ok ? Icons.check_circle_rounded : Icons.error_rounded), size: 17, color: ok == null ? C.sub3 : (ok ? C.greenInk : C.red)),
              ),
              const SizedBox(width: 8),
              Expanded(child: AutoText(text, style: TextStyle(fontSize: 14, height: 1.6, fontWeight: ok == false ? FontWeight.w700 : FontWeight.w400, color: ok == false ? C.red : (ok == null ? C.sub : C.ink)))),
            ]),
          ),
        const SizedBox(height: 12),
        if (store.can(Perm.receipts)) ...[
          SlideToConfirm(
            warn: checks.any((x) => x.$1 == false),
            label: checks.any((x) => x.$1 == false) ? context.tr('فرق‌هاش رو دیدم؛ پول نشسته', 'I saw what differs; the money’s in') : context.tr('حسابم رو دیدم، پول نشسته', 'I checked — the money’s in'),
            onDone: () {
              SalesAgent.confirm(store, o);
              toast(context, context.tr('سفارش #${num2(o.number, true)} پرداخت‌شده؛ به مشتری هم گفتم', 'Order #${o.number} is paid; the customer knows'));
            },
          ),
          const SizedBox(height: 6),
          Tap(
            onTap: () async {
              final why = await _askWhy(context, fa);
              if (why == null || !context.mounted) return;
              SalesAgent.reject(store, o, why);
            },
            label: context.tr('رد کردن رسید', 'Reject'),
            child: Container(height: 44, alignment: Alignment.center, child: AutoText(context.tr('پول نیومده یا رسید درست نیست', 'No money, or a wrong receipt'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.red))),
          ),
        ] else
          AutoText(context.tr('تأیید پرداخت با صاحب فروشگاهه', 'The owner confirms payments'), style: TextStyle(fontSize: 13, color: C.sub)),
      ]),
    );
  }
}

/// Slide the knob to the end to say yes (K2). With a screen reader it's an ordinary button.
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({super.key, required this.label, required this.onDone, this.warn = false});

  /// Something on the receipt doesn't match: amber, not green.
  final bool warn;

  final String label;
  final VoidCallback onDone;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm> with SingleTickerProviderStateMixin {
  late final AnimationController _x = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  bool _done = false;

  @override
  void dispose() {
    _x.dispose();
    super.dispose();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    HapticFeedback.heavyImpact();
    _x.animateTo(1, duration: const Duration(milliseconds: 120)).whenComplete(widget.onDone);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.label,
        onTap: _finish,
        excludeSemantics: true,
        child: LayoutBuilder(builder: (context, box) {
          const h = 54.0;
          final room = box.maxWidth - h;
          // always left to right, like a phone's own slider
          return GestureDetector(
            onHorizontalDragUpdate: _done ? null : (d) => _x.value += d.delta.dx / room,
            onHorizontalDragEnd: _done ? null : (_) => _x.value > 0.86 ? _finish() : _x.animateBack(0, curve: Curves.easeOutCubic),
            child: AnimatedBuilder(
              animation: _x,
              builder: (_, __) => Container(
                height: h,
                decoration: BoxDecoration(color: Color.lerp(widget.warn ? C.amberBg : C.greenBg, widget.warn ? C.amberText : C.greenInk, _x.value * 0.9), borderRadius: BorderRadius.circular(h / 2)),
                child: Stack(alignment: Alignment.center, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(h + 4, 0, 14, 0),
                    child: Opacity(opacity: (1 - _x.value * 1.6).clamp(0.0, 1.0), child: FittedBox(fit: BoxFit.scaleDown, child: AutoText(widget.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: widget.warn ? C.amberText : C.greenInk)))),
                  ),
                  Positioned(
                    left: 4 + room * _x.value.clamp(0.0, 1.0),
                    top: 4,
                    child: Container(
                      width: h - 8,
                      height: h - 8,
                      decoration: BoxDecoration(color: widget.warn ? C.amberText : C.greenInk, shape: BoxShape.circle),
                      child: Icon(_x.value > 0.86 ? Icons.check_rounded : Icons.keyboard_double_arrow_right_rounded, color: C.dark ? const Color(0xFF0E0E11) : Colors.white, size: 24),
                    ),
                  ),
                ]),
              ),
            ),
          );
        }),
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
