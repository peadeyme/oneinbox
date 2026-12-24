import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../digits.dart';
import '../app_state.dart';
import '../assistant/pointer.dart' show AsstRows, AsstTarget;
import '../data.dart';
import '../team.dart';
import '../theme.dart';
import '../widgets.dart';
import 'home_shell.dart';
import 'order_detail_screen.dart';
import '../store/site.dart';
import '../store/storefront.dart' show ProductImage;
import 'waitlist_screen.dart';

class OrdersScreen extends StatefulWidget {
  OrdersScreen({super.key, this.embedded = false, this.initialFilter});

  final bool embedded;

  /// Opened from a number elsewhere (e.g. the radar's «پرداخت‌نشده»): that list first.
  final OrderStatus? initialFilter;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  late OrderStatus? _filter = widget.initialFilter;
  /// Rows shown so far (more load on demand, so long histories stay fast).
  int _limit = 60;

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
        // E1: the pointer finds an order far down the list too
        child: AsstRows(prefix: 'order:', ids: () => [for (final o in shown.take(_limit)) o.id], child: ListView(padding: EdgeInsets.zero, children: [
          PageTitle(
            widget.embedded ? '' : context.tr('سفارش‌ها', 'Orders'),
            trailing: Tap(
              onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => WaitlistScreen())),
              label: context.tr('لیست انتظار', 'Waitlist'),
              child: Container(
                height: 36,
                padding: EdgeInsets.symmetric(horizontal: 12),
                decoration: squircle(color: C.field, radius: 18),
                child: Row(children: [
                  Icon(Icons.hourglass_top_rounded, size: 17, color: C.text2),
                  SizedBox(width: 6),
                  AutoText('${context.tr('انتظار', 'Waitlist')} ${num2(store.waitlist.where((e) => !e.notified).length, fa)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.text2)),
                ]),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(children: [
              _stat(context.tr('منتظر پرداخت', 'Awaiting payment'), money(pendingSum, fa), C.amberBg, C.amberText),
              SizedBox(width: 10),
              _stat(context.tr('آماده‌ی ارسال', 'Ready to ship'), num2(toShip, fa), C.greenBg, C.greenInk),
            ]),
          ),
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4), children: [
              _chip(null, context.tr('همه', 'All'), all.length, fa),
              for (final s in OrderStatus.values) _chip(s, s.label(fa), all.where((o) => o.status == s).length, fa),
            ]),
          ),
          SizedBox(height: 8),
          if (shown.isEmpty)
            EmptyState(
              icon: Icons.receipt_long_outlined,
              title: context.tr('سفارشی نیست', 'No orders'),
              body: context.tr('سفارش‌ها رو از داخل چت یا پروفایل مشتری ثبت کن.', 'Create orders from a chat or a customer profile.'),
            ),
          if (shown.isNotEmpty)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Appear(
                key: ValueKey(_filter),
                child: GroupCard(children: [for (final o in shown.take(_limit)) OrderRow(order: o)]),
              ),
            ),
          if (shown.length > _limit)
            Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Tap(
                onTap: () => setState(() => _limit += 60),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: squircle(color: C.field, radius: 14),
                  child: AutoText(context.tr('نمایش بیشتر (${num2(shown.length - _limit, true)})', 'Show more (${shown.length - _limit})'),
                      style: TextStyle(fontWeight: FontWeight.w700, color: C.accent)),
                ),
              ),
            ),
          SizedBox(height: GlassTabBar.reserved),
        ])),
      ),
    );
  }

  Widget _chip(OrderStatus? s, String label, int n, bool fa) {
    final on = _filter == s;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4),
      child: Tap(
        scale: 0.96,
        onTap: () => setState(() => _filter = s),
        child: AnimatedContainer(
          duration: Duration(milliseconds: 200),
          padding: EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? C.ink : C.field, borderRadius: BorderRadius.circular(20)),
          child: AutoText('$label  ${num2(n, fa)}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? C.bg : C.sub2)),
        ),
      ),
    );
  }

  Widget _stat(String k, String v, Color bg, Color ink) => Expanded(
        child: Container(
          padding: EdgeInsets.all(14),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AutoText(k, style: TextStyle(fontSize: 12, color: ink)),
            SizedBox(height: 2),
            AutoText(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ink)),
          ]),
        ),
      );
}

/// One order line, used in lists.
class OrderRow extends StatelessWidget {
  OrderRow({super.key, required this.order, this.showCustomer = true});

  final Order order;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final cust = store.customer(order.customerId);
    final itemsText = order.items.map((i) => '${i.show(fa)} ×${num2(i.qty, fa)}').join('، ');
    return AsstTarget(id: 'order:${order.id}', child: Tap(
      scale: 0.985,
      onTap: () => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => OrderDetailScreen(orderId: order.id))),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          if (showCustomer) ...[Avatar(customer: cust, size: 40), SizedBox(width: 12)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                AutoText('#${num2(order.number, fa)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                if (showCustomer) ...[
                  SizedBox(width: 6),
                  Expanded(
                    child: AutoText(cust.show(fa), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: C.text2)),
                  ),
                ] else
                  Spacer(),
                Pill(text: order.status.label(fa), bg: order.status.bg, ink: order.status.ink, size: 10.5),
              ]),
              SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: AutoText(itemsText, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: C.sub)),
                ),
                SizedBox(width: 8),
                AutoText(money(order.total, fa), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              ]),
            ]),
          ),
        ]),
      ),
    ));
  }
}

/// New order: pick products from stock (color, size, what's left) or type items by hand.
Future<Order?> showCreateOrderSheet(BuildContext context, String customerId) {
  if (!context.store.can(Perm.orders)) {
    toast(context, context.tr('دسترسی ثبت سفارش نداری', 'You can’t make orders'));
    return Future.value();
  }
  return showModalBottomSheet<Order>(
    context: context,
    isScrollControlled: true,
    backgroundColor: C.card,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (ctx) => _OrderSheet(customerId: customerId),
  );
}

class _Line {
  _Line([this.product]) {
    if (product != null) {
      name.text = product!.name;
      price.text = product!.price > 0 ? '${product!.price}' : '';
      // one color / one size: picked already
      if (product!.colors.length == 1) color = product!.colors.first.name;
      if (product!.sizes.length == 1) size = product!.sizes.first;
    }
  }

  /// Picked from stock (null = typed by hand, stock untouched).
  final SiteProduct? product;
  final name = TextEditingController();
  final price = TextEditingController();
  String color = '';
  String size = '';
  int qty = 1;

  int get priceValue => int.tryParse(price.text) ?? 0;
  bool get variantPicked => product == null || ((product!.colors.isEmpty || color.isNotEmpty) && (product!.sizes.isEmpty || size.isNotEmpty));
  /// What's left of the picked variant (null = not from stock or not picked yet).
  int? get left => product == null || !variantPicked ? null : product!.stockOf(color, size);
  bool get valid => name.text.trim().isNotEmpty && priceValue > 0 && variantPicked && (left == null || left! >= qty);

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

class _OrderSheet extends StatefulWidget {
  _OrderSheet({required this.customerId});

  final String customerId;

  @override
  State<_OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends State<_OrderSheet> {
  final _lines = <_Line>[];
  final _search = TextEditingController();
  final _ship = TextEditingController();
  final _off = TextEditingController();
  String _code = '';
  bool _extras = false;
  /// Courier from Settings → Shipping ('' = none); its fee follows the order total
  /// (free above the shop's threshold) until you type a fee yourself.
  String _via = '';
  bool _shipTyped = false;

  @override
  void initState() {
    super.initState();
    final store = AppScope.read(context);
    // no products yet: a line to type by hand, like before
    if (store.products.isEmpty) _lines.add(_Line());
    final m = store.settings.shipMethods;
    if (m.isNotEmpty) _via = m.any((e) => e.id == store.settings.carrier) ? store.settings.carrier : m.first.id;
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _search.dispose();
    _ship.dispose();
    _off.dispose();
    super.dispose();
  }

  int get _itemsTotal => _lines.fold<int>(0, (s, l) => s + l.priceValue * l.qty);
  int get _shipFee => _via.isNotEmpty && !_shipTyped ? AppScope.read(context).shipFeeFor(_via, _itemsTotal) : (int.tryParse(_ship.text) ?? 0);
  int get _discount => (int.tryParse(_off.text) ?? 0).clamp(0, _itemsTotal + _shipFee).toInt();

  void _pick(SiteProduct p) {
    HapticFeedback.selectionClick();
    setState(() {
      _lines.add(_Line(p));
      _search.clear();
    });
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final fa = store.isFa;
    final total = (_itemsTotal + _shipFee - _discount).clamp(0, 1 << 40).toInt();
    final ok = _lines.isNotEmpty && _lines.every((l) => l.valid || (l.product == null && l.name.text.trim().isEmpty));
    final usable = _lines.any((l) => l.valid);
    final name = store.customer(widget.customerId).show(fa);
    final products = store.products;
    final q = _search.text.trim().toLowerCase();
    // every product shows (photo, price, stock), in stock first; typing only narrows it
    final found = products.where((p) => p.active && (q.isEmpty || p.name.toLowerCase().contains(q) || p.category.toLowerCase().contains(q))).toList()
      ..sort((a, b) => (b.totalStock > 0 ? 1 : 0).compareTo(a.totalStock > 0 ? 1 : 0));
    final holds = _lines.any((l) => l.product != null);
    final codes = (store.site?.discounts ?? const <DiscountCode>[]).where((d) => d.usable).toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(height: 10),
            Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)))),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: AutoText(context.tr('سفارش جدید · $name', 'New order · $name'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, padding: EdgeInsets.fromLTRB(16, 4, 16, 4), children: [
                if (products.isNotEmpty) ...[
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: squircle(color: C.field, radius: 14),
                    child: Row(children: [
                      Icon(Icons.search_rounded, color: C.sub, size: 20),
                      SizedBox(width: 8),
                      Expanded(
                        child: Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(fontSize: 15),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            border: InputBorder.none,
                            hintText: hintOf(context.tr('بزن روی محصول، یا اسمش رو بنویس', 'Tap a product, or type its name')),
                            hintStyle: TextStyle(color: C.sub, fontSize: 15),
                          ),
                        )),
                      ),
                    ]),
                  ),
                  if (found.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: SizedBox(
                        height: 168,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: found.length,
                          separatorBuilder: (c, i) => SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final p = found[i];
                            final n = _lines.where((l) => l.product?.id == p.id).length;
                            return Tap(
                              scale: 0.96,
                              onTap: p.totalStock > 0 ? () => _pick(p) : null,
                              child: Opacity(
                                opacity: p.totalStock > 0 ? 1 : 0.45,
                                child: Container(
                                  width: 112,
                                  padding: EdgeInsets.all(6),
                                  decoration: squircle(color: n > 0 ? C.accentSoft : C.group, radius: 16),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Stack(children: [
                                      SizedBox(width: 100, height: 92, child: ProductImage(product: p, tone: C.field, radius: 12, width: 240)),
                                      if (n > 0)
                                        Positioned(
                                          top: 4,
                                          right: 4,
                                          child: Container(
                                            width: 22,
                                            height: 22,
                                            decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle),
                                            child: Icon(Icons.check_rounded, size: 15, color: Colors.white),
                                          ),
                                        ),
                                    ]),
                                    SizedBox(height: 5),
                                    AutoText(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                    AutoText(money(p.price, fa), maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.ink)),
                                    AutoText(p.totalStock > 0 ? context.tr('${num2(p.totalStock, true)} عدد', '${p.totalStock} left') : context.tr('تموم', 'Sold out'),
                                        maxLines: 1, style: TextStyle(fontSize: 12, color: p.totalStock > 0 ? C.sub : C.red)),
                                  ]),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  if (q.isNotEmpty && found.isEmpty)
                    Padding(
                      padding: EdgeInsets.fromLTRB(4, 10, 4, 0),
                      child: AutoText(context.tr('محصولی با این اسم نیست؛ پایین «محصول دیگه» رو بزن و دستی بنویس.', 'No product by that name — tap «Other item» below to type it.'),
                          style: TextStyle(fontSize: 13, color: C.sub)),
                    ),
                  SizedBox(height: 10),
                ],
                for (var i = 0; i < _lines.length; i++) _lineEditor(i, fa),
                Tap(
                  scale: 0.98,
                  onTap: () => setState(() => _lines.add(_Line())),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    child: Row(children: [
                      Icon(Icons.add_circle_outline_rounded, color: C.accent, size: 22),
                      SizedBox(width: 8),
                      AutoText(products.isEmpty ? context.tr('افزودن قلم', 'Add item') : context.tr('محصول دیگه (دستی)', 'Other item (typed)'),
                          style: TextStyle(color: C.accent, fontWeight: FontWeight.w600, fontSize: 15)),
                      Spacer(),
                      if (!_extras)
                        Tap(
                          onTap: () => setState(() => _extras = true),
                          child: AutoText(store.settings.shipMethods.isEmpty ? context.tr('ارسال و تخفیف', 'Shipping & discount') : context.tr('تخفیف', 'Discount'), style: TextStyle(color: C.accent, fontWeight: FontWeight.w600, fontSize: 14)),
                        ),
                    ]),
                  ),
                ),
                if (store.settings.shipMethods.isNotEmpty) ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 2, 4, 6),
                    child: AutoText(context.tr('ارسال با', 'Ship with'), style: TextStyle(fontSize: 13, color: C.sub)),
                  ),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final m in store.settings.shipMethods)
                      _chip(
                        store.carrierName(m.id, fa),
                        on: _via == m.id,
                        note: () {
                          final f = store.shipFeeFor(m.id, _itemsTotal);
                          return f == 0 ? context.tr('رایگان', 'free') : moneyShort(f, fa);
                        }(),
                        onTap: () => setState(() {
                          _via = _via == m.id ? '' : m.id;
                          _shipTyped = false;
                          _ship.clear();
                        }),
                      ),
                  ]),
                  if (store.settings.freeShipOver > 0 && _itemsTotal > 0 && _itemsTotal < store.settings.freeShipOver)
                    Padding(
                      padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
                      child: AutoText(
                        context.tr('${moneyShort(store.settings.freeShipOver - _itemsTotal, true)} دیگه خرید کنه، ارسالش رایگان می‌شه', '${moneyShort(store.settings.freeShipOver - _itemsTotal, false)} more and shipping is free'),
                        style: TextStyle(fontSize: 12, color: C.greenInk),
                      ),
                    ),
                  SizedBox(height: 8),
                ],
                if (_extras) ...[
                  _moneyRow(_ship, _via.isEmpty ? context.tr('هزینه‌ی ارسال', 'Shipping') : context.tr('هزینه‌ی ارسال (دستی)', 'Shipping (by hand)'), onTyped: () => _shipTyped = _ship.text.isNotEmpty),
                  SizedBox(height: 8),
                  _moneyRow(_off, _code.isEmpty ? context.tr('تخفیف', 'Discount') : context.tr('تخفیف $_code', 'Discount $_code'), onTyped: () => _code = ''),
                  if (codes.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final d in codes)
                          Tap(
                            onTap: () => setState(() {
                              _code = d.code;
                              final v = d.percent > 0 ? (_itemsTotal * d.percent / 100).round() : d.amount;
                              _off.text = '$v';
                            }),
                            child: Container(
                              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(color: _code == d.code ? C.accentSoft : C.chip, borderRadius: BorderRadius.circular(10)),
                              child: AutoText(d.percent > 0 ? '${d.code} · ${num2(d.percent, fa)}٪' : '${d.code} · ${moneyShort(d.amount, fa)}',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _code == d.code ? C.accent : C.text2)),
                            ),
                          ),
                      ]),
                    ),
                  SizedBox(height: 6),
                ],
              ]),
            ),
            Divider(height: 1, color: C.line),
            if (_shipFee > 0 || _discount > 0)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: AutoText(
                  [
                    context.tr('کالا ${money(_itemsTotal, true)}', 'Items ${money(_itemsTotal, false)}'),
                    if (_shipFee > 0) context.tr('ارسال ${money(_shipFee, true)}', 'shipping ${money(_shipFee, false)}'),
                    if (_discount > 0) context.tr('تخفیف −${money(_discount, true)}', 'discount −${money(_discount, false)}'),
                  ].join(' · '),
                  style: TextStyle(fontSize: 13, color: C.sub),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 10, 20, 8),
              child: Row(children: [
                AutoText(context.tr('مبلغ نهایی', 'Total'), style: TextStyle(fontSize: 15, color: C.sub2)),
                Spacer(),
                AnimatedSwitcher(
                  duration: Duration(milliseconds: 200),
                  child: AutoText(money(total, fa), key: ValueKey(total), style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
            if (holds)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: AutoText(
                  context.tr('کالاهای انبار با ثبت سفارش کنار گذاشته می‌شن تا پرداخت کنه؛ لغو بشه، برمی‌گردن به موجودی.', 'Stocked items are held when you create the order; if it is canceled they go back to stock.'),
                  style: TextStyle(fontSize: 12, color: C.sub, height: 1.5),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: AnimatedOpacity(
                opacity: ok && usable ? 1 : 0.4,
                duration: Duration(milliseconds: 200),
                child: PrimaryButton(
                  label: context.tr('ثبت سفارش', 'Create order'),
                  icon: Icons.check_rounded,
                  onTap: () {
                    if (!ok || !usable) return;
                    HapticFeedback.mediumImpact();
                    final items = [
                      for (final l in _lines.where((l) => l.valid))
                        OrderItem(
                          productId: l.product?.id ?? '',
                          name: l.name.text.trim(),
                          nameEn: l.name.text.trim(),
                          price: l.priceValue,
                          qty: l.qty,
                          color: l.color,
                          size: l.size,
                          cost: l.product?.cost ?? 0,
                        ),
                    ];
                    Navigator.of(context).pop(store.createOrder(widget.customerId, items, shipFee: _shipFee, discount: _discount, discountCode: _code, shipMethod: _via));
                  },
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _moneyRow(TextEditingController c, String label, {VoidCallback? onTyped}) => Container(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: squircle(color: C.group, radius: 14),
        child: Row(children: [
          AutoText(label, style: TextStyle(fontSize: 15, color: C.sub2)),
          SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: c,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.end,
              inputFormatters: [const NumberInput()],
              onChanged: (_) => setState(() => onTyped?.call()),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              decoration: InputDecoration(isCollapsed: true, border: InputBorder.none, hintText: '0', hintStyle: TextStyle(color: C.sub3)),
            ),
          ),
          SizedBox(width: 6),
          AutoText(context.tr('تومان', 'Toman'), style: TextStyle(fontSize: 13, color: C.sub)),
        ]),
      );

  Widget _chip(String text, {required bool on, bool off = false, String? note, Color? dot, required VoidCallback onTap}) => Tap(
        onTap: off ? null : onTap,
        child: AnimatedContainer(
          duration: Duration(milliseconds: 160),
          padding: EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: on ? C.accentSoft : C.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? C.accent : C.line2, width: on ? 1.4 : 1),
          ),
          child: Opacity(
            opacity: off ? 0.4 : 1,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (dot != null) ...[
                Container(width: 12, height: 12, decoration: BoxDecoration(color: dot, shape: BoxShape.circle, border: Border.all(color: C.line2))),
                SizedBox(width: 6),
              ],
              AutoText(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on ? C.accent : C.ink)),
              if (note != null) ...[
                SizedBox(width: 5),
                AutoText(note, style: TextStyle(fontSize: 12, color: off ? C.sub : (note.contains('!') ? C.amberText : C.sub))),
              ],
            ]),
          ),
        ),
      );

  Widget _lineEditor(int i, bool fa) {
    final l = _lines[i];
    final p = l.product;
    InputDecoration deco(String hint) => InputDecoration(
          isCollapsed: true,
          border: InputBorder.none,
          hintText: hintOf(hint),
          hintStyle: TextStyle(color: C.sub, fontSize: 15),
        );
    final left = l.left;
    String? note(int n) => n <= 0 ? context.tr('تموم', 'out') : (n == 1 ? context.tr('آخری!', 'last!') : context.tr('${num2(n, true)} تا', '$n'));
    return Container(
      margin: EdgeInsets.only(bottom: 10),
      padding: EdgeInsets.fromLTRB(14, 12, 8, 10),
      decoration: squircle(color: C.group, radius: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: p != null
                ? AutoText(p.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))
                : Directionality(textDirection: fieldDir(), child: TextField(textDirection: fieldDir(),
                    controller: l.name,
                    autofocus: i == _lines.length - 1 && i > 0,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    decoration: deco(context.tr('نام محصول، مثلاً «کتونی مشکی سایز ۴۲»', 'Item, e.g. "Black sneaker size 42"')),
                  )),
          ),
          if (_lines.length > 1 || p != null)
            Tap(
              onTap: () {
                final removed = _lines.removeAt(i);
                setState(() {});
                WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
              },
              label: context.tr('حذف', 'Remove'),
              child: SizedBox(width: 36, height: 30, child: Icon(Icons.close_rounded, size: 18, color: C.sub)),
            ),
        ]),
        if (p != null && p.colors.length > 1) ...[
          SizedBox(height: 10),
          AutoText(context.tr('رنگ', 'Color'), style: TextStyle(fontSize: 13, color: C.sub)),
          SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in p.colors)
              _chip(c.name, on: l.color == c.name, dot: Color(c.argb), off: p.variants.where((v) => v.$1 == c.name).every((v) => p.stockOf(v.$1, v.$2) <= 0), onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  l.color = c.name;
                  l.qty = 1;
                });
              }),
          ]),
        ],
        if (p != null && p.sizes.length > 1) ...[
          SizedBox(height: 10),
          AutoText(context.tr('سایز', 'Size'), style: TextStyle(fontSize: 13, color: C.sub)),
          SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final z in p.sizes)
              () {
                // with colors, sizes show what's left in the picked color
                final n = p.colors.isEmpty || l.color.isNotEmpty ? p.stockOf(p.colors.isEmpty ? '' : l.color, z) : null;
                return _chip(fa ? faDigits(z) : z, on: l.size == z, note: n == null ? null : note(n), off: n != null && n <= 0, onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    l.size = z;
                    l.qty = 1;
                  });
                });
              }(),
          ]),
        ],
        if (p != null && !l.variantPicked)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: AutoText(context.tr('رنگ و سایز رو انتخاب کن', 'Pick the color and size'), style: TextStyle(fontSize: 13, color: C.amberText)),
          ),
        SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: squircle(color: C.card, radius: 11),
              child: Row(textDirection: fieldDir(), children: [
                Expanded(
                  child: Directionality(textDirection: fieldDir(), child: TextField(
                    controller: l.price,
                    textAlign: fieldDir() == TextDirection.rtl ? TextAlign.right : TextAlign.start,
                    keyboardType: TextInputType.number,
                    textDirection: TextDirection.ltr,
                    inputFormatters: [const NumberInput()],
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    decoration: deco(context.tr('قیمت واحد', 'Unit price')),
                  )),
                ),
                AutoText(context.tr('تومان', 'Toman'), style: TextStyle(fontSize: 13, color: C.sub)),
              ]),
            ),
          ),
          SizedBox(width: 10),
          _qtyBtn(Icons.remove_rounded, l.qty > 1, () => setState(() => l.qty--)),
          SizedBox(width: 30, child: AutoText(num2(l.qty, fa), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
          _qtyBtn(Icons.add_rounded, left == null || l.qty < left, () {
            HapticFeedback.selectionClick();
            setState(() => l.qty++);
          }),
        ]),
        if (left != null && left < l.qty)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: AutoText(
              left <= 0 ? context.tr('این مدل توی انبار تموم شده', 'This one is out of stock') : context.tr('فقط ${num2(left, true)} تا موجوده', 'Only $left left'),
              style: TextStyle(fontSize: 13, color: C.red),
            ),
          ),
      ]),
    );
  }
}

Widget _qtyBtn(IconData icon, bool enabled, VoidCallback onTap) => Tap(
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: Duration(milliseconds: 160),
        width: 34,
        height: 34,
        decoration: BoxDecoration(color: enabled ? C.accentSoft : C.field, shape: BoxShape.circle),
        child: Icon(icon, size: 18, color: enabled ? C.accent : C.sub3),
      ),
    );
