import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chat_screen.dart';

class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  late final TextEditingController _tracking;

  Order _order(AppState s) => s.orders.firstWhere((o) => o.id == widget.orderId);

  @override
  void initState() {
    super.initState();
    _tracking = TextEditingController(text: _order(AppScope.read(context)).tracking);
  }

  @override
  void dispose() {
    _tracking.dispose();
    super.dispose();
  }

  void _sendToCustomer(Order o, MsgKind kind) {
    final store = context.store;
    final convs = store.conversationsOf(o.customerId);
    if (convs.isEmpty) return;
    final c = convs.first;
    final no = num2(o.number, true);
    if (kind == MsgKind.invoice) {
      store.send(c, 'فاکتور سفارش #$no', textEn: 'Invoice for order #${o.number}', kind: MsgKind.invoice, amount: o.total, orderId: o.id);
    } else {
      store.send(c, 'سفارش #$no ارسال شد 📦 کد رهگیری پست: ${faDigits(o.tracking)}',
          textEn: 'Order #${o.number} has shipped 📦 Tracking code: ${o.tracking}');
    }
    HapticFeedback.mediumImpact();
    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => ChatScreen(conversationId: c.id)));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final o = _order(store);
    final cust = store.customer(o.customerId);
    const flow = [OrderStatus.pending, OrderStatus.paid, OrderStatus.shipped, OrderStatus.delivered];
    final step = flow.indexOf(o.status);

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          BackHeader(title: '${context.tr('سفارش', 'Order')} #${num2(o.number, fa)}'),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              Row(children: [
                Avatar(customer: cust, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(cust.show(fa), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(ago(o.createdAt, fa), style: const TextStyle(fontSize: 12.5, color: C.sub)),
                  ]),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Pill(key: ValueKey(o.status), text: o.status.label(fa), bg: o.status.bg, ink: o.status.ink, size: 12),
                ),
              ]),

              if (o.status != OrderStatus.canceled) ...[
                const SizedBox(height: 18),
                Row(children: [
                  for (var i = 0; i < flow.length; i++) ...[
                    Expanded(
                      child: Column(children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 350),
                          curve: kEase,
                          height: 5,
                          decoration: BoxDecoration(color: i <= step ? C.accent : C.pulseTrack, borderRadius: BorderRadius.circular(3)),
                        ),
                        const SizedBox(height: 6),
                        Text(flow[i].label(fa),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: i <= step ? C.accent : C.sub)),
                      ]),
                    ),
                    if (i < flow.length - 1) const SizedBox(width: 6),
                  ],
                ]),
              ],

              SectionLabel(context.tr('اقلام', 'Items')),
              GroupCard(children: [
                for (final it in o.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      Expanded(child: Text(it.show(fa), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                      Text('×${num2(it.qty, fa)}', style: const TextStyle(fontSize: 13, color: C.sub)),
                      const SizedBox(width: 12),
                      Text(money(it.price * it.qty, fa), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  child: Row(children: [
                    Text(context.tr('جمع کل', 'Total'), style: const TextStyle(fontSize: 14, color: C.sub2)),
                    const Spacer(),
                    Text(money(o.total, fa), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ]),

              SectionLabel(context.tr('ارسال', 'Shipping')),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFF6F6F9), borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  const Icon(Icons.local_shipping_outlined, size: 20, color: C.sub),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _tracking,
                      keyboardType: TextInputType.number,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: context.tr('کد رهگیری پست / تیپاکس', 'Post / courier tracking code'),
                        hintStyle: const TextStyle(color: C.sub, fontSize: 13.5),
                      ),
                    ),
                  ),
                  Tap(
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      store.setTracking(o, _tracking.text);
                      toast(context, context.tr('کد رهگیری ذخیره شد', 'Tracking code saved'));
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(context.tr('ذخیره', 'Save'), style: const TextStyle(fontWeight: FontWeight.w800, color: C.accent)),
                    ),
                  ),
                ]),
              ),

              SectionLabel(context.tr('تغییر وضعیت', 'Change status')),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in OrderStatus.values)
                  Tap(
                    scale: 0.96,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      store.setOrderStatus(o, s);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: o.status == s ? s.bg : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: o.status == s ? s.ink.withAlpha(90) : C.line),
                      ),
                      child: Text(s.label(fa), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: o.status == s ? s.ink : C.sub2)),
                    ),
                  ),
              ]),

              const SizedBox(height: 22),
              PrimaryButton(
                label: context.tr('ارسال فاکتور برای مشتری', 'Send invoice to customer'),
                icon: Icons.request_quote_outlined,
                onTap: () => _sendToCustomer(o, MsgKind.invoice),
              ),
              if (o.tracking.isNotEmpty) ...[
                const SizedBox(height: 10),
                PrimaryButton(
                  label: context.tr('ارسال کد رهگیری برای مشتری', 'Send tracking code to customer'),
                  icon: Icons.local_shipping_outlined,
                  color: C.ink,
                  onTap: () => _sendToCustomer(o, MsgKind.text),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
