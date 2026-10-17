import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home_shell.dart';
import 'order_detail_screen.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  OrderStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final all = store.sortedOrders;
    final shown = all.where((o) => _filter == null || o.status == _filter).toList();
    final pendingSum = all.where((o) => o.status == OrderStatus.pending).fold<int>(0, (s, o) => s + o.total);
    final toShip = all.where((o) => o.status == OrderStatus.paid).length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(padding: EdgeInsets.zero, children: [
          PageTitle(context.tr('سفارش‌ها', 'Orders')),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(children: [
              _stat(context.tr('منتظر پرداخت', 'Awaiting payment'), money(pendingSum, fa), C.amberBg, C.amberText),
              const SizedBox(width: 10),
              _stat(context.tr('آماده‌ی ارسال', 'Ready to ship'), num2(toShip, fa), C.greenBg, C.greenInk),
            ]),
          ),
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), children: [
              _chip(null, context.tr('همه', 'All'), all.length, fa),
              for (final s in OrderStatus.values) _chip(s, s.label(fa), all.where((o) => o.status == s).length, fa),
            ]),
          ),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            EmptyState(
              icon: Icons.receipt_long_outlined,
              title: context.tr('سفارشی نیست', 'No orders'),
              body: context.tr('سفارش‌ها رو از داخل چت یا پروفایل مشتری ثبت کن.', 'Create orders from a chat or a customer profile.'),
            ),
          if (shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Appear(
                key: ValueKey(_filter),
                child: GroupCard(children: [for (final o in shown) OrderRow(order: o)]),
              ),
            ),
          const SizedBox(height: GlassTabBar.reserved),
        ]),
      ),
    );
  }

  Widget _chip(OrderStatus? s, String label, int n, bool fa) {
    final on = _filter == s;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tap(
        scale: 0.96,
        onTap: () => setState(() => _filter = s),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? C.ink : C.field, borderRadius: BorderRadius.circular(20)),
          child: Text('$label  ${num2(n, fa)}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? Colors.white : C.sub2)),
        ),
      ),
    );
  }

  Widget _stat(String k, String v, Color bg, Color ink) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: TextStyle(fontSize: 12, color: ink)),
            const SizedBox(height: 2),
            Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ink)),
          ]),
        ),
      );
}

/// One order line, used in lists.
class OrderRow extends StatelessWidget {
  const OrderRow({super.key, required this.order, this.showCustomer = true});

  final Order order;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final cust = store.customer(order.customerId);
    final itemsText = order.items.map((i) => '${i.show(fa)} ×${num2(i.qty, fa)}').join('، ');
    return Tap(
      scale: 0.985,
      onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => OrderDetailScreen(orderId: order.id))),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          if (showCustomer) ...[Avatar(customer: cust, size: 40), const SizedBox(width: 12)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('#${num2(order.number, fa)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                if (showCustomer) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(cust.show(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, color: C.text2)),
                  ),
                ] else
                  const Spacer(),
                Pill(text: order.status.label(fa), bg: order.status.bg, ink: order.status.ink, size: 10.5),
              ]),
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: Text(itemsText, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: C.sub)),
                ),
                const SizedBox(width: 8),
                Text(money(order.total, fa), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Bottom sheet to build an order from the product catalog.
Future<Order?> showCreateOrderSheet(BuildContext context, String customerId) {
  final store = AppScope.read(context);
  final cart = <Product, int>{};
  return showModalBottomSheet<Order>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        final fa = store.isFa;
        final total = cart.entries.fold<int>(0, (s, e) => s + e.key.price * e.value);
        final count = cart.values.fold<int>(0, (s, v) => s + v);
        String tr(String a, String b) => fa ? a : b;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('سفارش جدید برای ${store.customer(customerId).show(true)}', 'New order for ${store.customer(customerId).show(false)}'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              for (final p in store.products)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(color: const Color(0xFFF2F2F5), borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.inventory_2_outlined, color: C.sub, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.show(fa), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                        Text(
                          p.stock > 0 ? '${money(p.price, fa)} · ${tr('موجودی', 'stock')} ${num2(p.stock, fa)}' : tr('ناموجود', 'Sold out'),
                          style: TextStyle(fontSize: 12, color: p.stock > 0 ? C.sub : const Color(0xFFB54747)),
                        ),
                      ]),
                    ),
                    _qtyBtn(Icons.remove_rounded, (cart[p] ?? 0) > 0, () {
                      setSheet(() => cart[p] = (cart[p] ?? 0) - 1);
                    }),
                    SizedBox(
                      width: 30,
                      child: Text(num2(cart[p] ?? 0, fa), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                    _qtyBtn(Icons.add_rounded, (cart[p] ?? 0) < p.stock, () {
                      HapticFeedback.selectionClick();
                      setSheet(() => cart[p] = (cart[p] ?? 0) + 1);
                    }),
                  ]),
                ),
              const SizedBox(height: 12),
              Row(children: [
                Text(tr('جمع', 'Total'), style: const TextStyle(fontSize: 14, color: C.sub2)),
                const Spacer(),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(money(total, fa), key: ValueKey(total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ),
              ]),
              const SizedBox(height: 12),
              AnimatedOpacity(
                opacity: count > 0 ? 1 : 0.4,
                duration: const Duration(milliseconds: 200),
                child: PrimaryButton(
                  label: tr('ثبت سفارش', 'Create order'),
                  icon: Icons.check_rounded,
                  onTap: () {
                    if (count == 0) return;
                    HapticFeedback.mediumImpact();
                    Navigator.of(ctx).pop(store.createOrder(customerId, cart));
                  },
                ),
              ),
            ]),
          ),
        );
      },
    ),
  );
}

Widget _qtyBtn(IconData icon, bool enabled, VoidCallback onTap) => Tap(
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 34,
        height: 34,
        decoration: BoxDecoration(color: enabled ? C.accentSoft : const Color(0xFFF2F2F5), shape: BoxShape.circle),
        child: Icon(icon, size: 18, color: enabled ? C.accent : const Color(0xFFB9B9C4)),
      ),
    );
