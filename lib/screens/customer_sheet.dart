import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'customer_detail_screen.dart';
import 'order_detail_screen.dart';

/// Tap the name at the top of a chat: who this customer is, without leaving the chat —
/// what they bought, what they still owe, their tags and your note.
Future<void> showCustomerSheet(BuildContext context, Customer cust) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => _CustomerSheet(cust: cust),
    );

class _CustomerSheet extends StatelessWidget {
  const _CustomerSheet({required this.cust});
  final Customer cust;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final me = store.settings.personal;
    final tags = shownTags(cust.tags, me);
    final orders = me ? <Order>[] : [...store.ordersOf(cust.id)]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final owed = orders.where((o) => o.status == OrderStatus.pending).fold<int>(0, (s, o) => s + o.total);
    final spent = store.totalSpent(cust.id);
    Widget stat(String k, String v, {Color? ink}) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
            decoration: squircle(color: C.group, radius: 14),
            child: Column(children: [
              AutoText(v, maxLines: 1, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ink ?? C.ink)),
              const SizedBox(height: 2),
              AutoText(k, style: TextStyle(fontSize: 12, color: C.sub)),
            ]),
          ),
        );
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 14),
            Row(children: [
              Avatar(customer: cust, size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AutoText(cust.show(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
                  const SizedBox(height: 4),
                  Row(children: [
                    for (final ch in store.channelsOf(cust.id)) ...[ChannelBadge(channel: ch, border: false), const SizedBox(width: 4)],
                  ]),
                ]),
              ),
            ]),
            if (!me) const SizedBox(height: 14),
            if (!me) Row(children: [
              stat(context.tr('سفارش', 'Orders'), num2(orders.length, fa)),
              const SizedBox(width: 8),
              stat(context.tr('خرید', 'Spent'), spent == 0 ? num2(0, fa) : moneyShort(spent, fa)),
              const SizedBox(width: 8),
              stat(context.tr('بدهی', 'Owes'), owed == 0 ? num2(0, fa) : moneyShort(owed, fa), ink: owed > 0 ? C.amberText : null),
            ]),
            if (tags.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in tags) Pill(text: tagLabel(t, fa), bg: C.accentSoft, ink: C.accent, size: 12),
              ]),
            ],
            if (cust.note.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: squircle(color: C.amberBg, radius: 14),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.sticky_note_2_rounded, size: 16, color: C.amberText),
                  const SizedBox(width: 8),
                  Expanded(child: AutoText(cust.note, style: TextStyle(fontSize: 14, color: C.amberText, height: 1.6))),
                ]),
              ),
            ],
            if (orders.isNotEmpty) ...[
              const SizedBox(height: 14),
              AutoText(context.tr('آخرین سفارش‌ها', 'Recent orders'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.sub)),
              const SizedBox(height: 6),
              for (final o in orders.take(3))
                Tap(
                  scale: 0.98,
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(CupertinoPageRoute(builder: (_) => OrderDetailScreen(orderId: o.id)));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(children: [
                      AutoText('#${fa ? faDigits('${o.number}') : o.number}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink)),
                      const SizedBox(width: 10),
                      Expanded(child: AutoText(money(o.total, fa), style: TextStyle(fontSize: 14, color: C.text2))),
                      Pill(text: o.status.label(fa), bg: o.status.bg, ink: o.status.ink, size: 11),
                    ]),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            PrimaryButton(
              label: context.tr('پروفایل کامل', 'Full profile'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(CupertinoPageRoute(builder: (_) => CustomerDetailScreen(customerId: cust.id)));
              },
            ),
          ]),
        ),
      ),
    );
  }
}
