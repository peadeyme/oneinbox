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

/// Bottom sheet where the shop owner types the order items themselves.
Future<Order?> showCreateOrderSheet(BuildContext context, String customerId) {
  return showModalBottomSheet<Order>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => _OrderSheet(customerId: customerId),
  );
}

class _Line {
  final name = TextEditingController();
  final price = TextEditingController();
  int qty = 1;

  int get priceValue => int.tryParse(price.text) ?? 0;
  bool get valid => name.text.trim().isNotEmpty && priceValue > 0;

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

class _OrderSheet extends StatefulWidget {
  const _OrderSheet({required this.customerId});

  final String customerId;

  @override
  State<_OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends State<_OrderSheet> {
  final _lines = <_Line>[_Line()];

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final total = _lines.fold<int>(0, (s, l) => s + l.priceValue * l.qty);
    final ok = _lines.any((l) => l.valid);
    final name = store.customer(widget.customerId).show(fa);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 10),
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: const Color(0xFFDCDCE3), borderRadius: BorderRadius.circular(3)))),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Text(context.tr('سفارش جدید · $name', 'New order · $name'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), children: [
                for (var i = 0; i < _lines.length; i++) _lineEditor(i, fa),
                Tap(
                  scale: 0.98,
                  onTap: () => setState(() => _lines.add(_Line())),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                    child: Row(children: [
                      const Icon(Icons.add_circle_outline_rounded, color: C.accent, size: 22),
                      const SizedBox(width: 8),
                      Text(context.tr('افزودن قلم', 'Add item'), style: const TextStyle(color: C.accent, fontWeight: FontWeight.w600, fontSize: 15)),
                    ]),
                  ),
                ),
              ]),
            ),
            const Divider(height: 1, color: C.line),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Row(children: [
                Text(context.tr('جمع کل', 'Total'), style: const TextStyle(fontSize: 15, color: C.sub2)),
                const Spacer(),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(money(total, fa), key: ValueKey(total), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: AnimatedOpacity(
                opacity: ok ? 1 : 0.4,
                duration: const Duration(milliseconds: 200),
                child: PrimaryButton(
                  label: context.tr('ثبت سفارش', 'Create order'),
                  icon: Icons.check_rounded,
                  onTap: () {
                    if (!ok) return;
                    HapticFeedback.mediumImpact();
                    final items = [
                      for (final l in _lines.where((l) => l.valid))
                        OrderItem(productId: '', name: l.name.text.trim(), nameEn: l.name.text.trim(), price: l.priceValue, qty: l.qty),
                    ];
                    Navigator.of(context).pop(store.createOrder(widget.customerId, items));
                  },
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _lineEditor(int i, bool fa) {
    final l = _lines[i];
    InputDecoration deco(String hint) => InputDecoration(
          isCollapsed: true,
          border: InputBorder.none,
          hintText: hint,
          hintStyle: const TextStyle(color: C.sub, fontSize: 15),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
      decoration: BoxDecoration(color: const Color(0xFFF6F6F9), borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: l.name,
              autofocus: i == _lines.length - 1 && i > 0,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
              decoration: deco(context.tr('نام محصول، مثلاً «کتونی مشکی سایز ۴۲»', 'Item, e.g. "Black sneaker size 42"')),
            ),
          ),
          if (_lines.length > 1)
            Tap(
              onTap: () {
                final removed = _lines.removeAt(i);
                setState(() {});
                WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
              },
              label: context.tr('حذف', 'Remove'),
              child: const SizedBox(width: 36, height: 30, child: Icon(Icons.close_rounded, size: 18, color: C.sub)),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(11)),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: l.price,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                    decoration: deco(context.tr('قیمت واحد', 'Unit price')),
                  ),
                ),
                Text(context.tr('تومان', 'Toman'), style: const TextStyle(fontSize: 12.5, color: C.sub)),
              ]),
            ),
          ),
          const SizedBox(width: 10),
          _qtyBtn(Icons.remove_rounded, l.qty > 1, () => setState(() => l.qty--)),
          SizedBox(width: 30, child: Text(num2(l.qty, fa), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          _qtyBtn(Icons.add_rounded, true, () {
            HapticFeedback.selectionClick();
            setState(() => l.qty++);
          }),
        ]),
      ]),
    );
  }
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
